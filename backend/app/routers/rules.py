"""Categorization rules (see app/rules.py for how they match)."""

import uuid
from datetime import UTC, datetime

from fastapi import APIRouter, HTTPException, Request, Response, status
from pydantic import BaseModel, Field, model_validator

from ..auth import CurrentPrincipal
from ..rules import Field as RuleField
from ..rules import Op, apply_to_existing, count_matching

router = APIRouter(prefix="/v1/rules", tags=["rules"])


class Condition(BaseModel):
    field: RuleField
    op: Op = "equals"
    value: str = Field(min_length=1, max_length=200)

    @model_validator(mode="after")
    def _op_fits_field(self) -> "Condition":
        numeric = self.op in ("greaterThan", "lessThan")
        if self.field == "amount" and self.op not in ("equals", "greaterThan", "lessThan"):
            raise ValueError("amount supports equals, greaterThan and lessThan")
        if numeric and self.field != "amount":
            raise ValueError("greaterThan and lessThan only apply to amount")
        return self


class RuleIn(BaseModel):
    name: str | None = Field(default=None, max_length=80)
    categoryId: str
    conditions: list[Condition] = Field(min_length=1, max_length=5)
    merchantAlias: str | None = Field(default=None, max_length=120)
    excluded: bool | None = None
    # Transactions this rule catches pay this fixed expense.
    fixedExpenseId: str | None = None
    # Also categorize matching transactions already stored (hand-picked categories are kept).
    applyToExisting: bool = False


class RulePatch(BaseModel):
    name: str | None = Field(default=None, max_length=80)
    categoryId: str | None = None
    conditions: list[Condition] | None = Field(default=None, min_length=1, max_length=5)
    merchantAlias: str | None = Field(default=None, max_length=120)
    excluded: bool | None = None
    # Transactions this rule catches pay this fixed expense.
    fixedExpenseId: str | None = None
    applyToExisting: bool = False


class RuleOut(BaseModel):
    id: str
    name: str | None
    categoryId: str
    conditions: list[Condition]
    merchantAlias: str | None = None
    excluded: bool | None = None
    fixedExpenseId: str | None = None
    priority: int
    createdAt: datetime
    applied: int | None = None  # how many stored transactions were updated by this request


class PreviewIn(BaseModel):
    conditions: list[Condition] = Field(min_length=1, max_length=5)


class PreviewOut(BaseModel):
    matching: int
    changeable: int  # matching minus those whose category was picked by hand


def _out(doc: dict, applied: int | None = None) -> RuleOut:
    return RuleOut(
        id=doc["_id"], name=doc.get("name"), categoryId=doc["categoryId"], conditions=doc["conditions"],
        merchantAlias=doc.get("merchantAlias"), excluded=doc.get("excluded"), fixedExpenseId=doc.get("fixedExpenseId"), priority=doc["priority"],
        createdAt=doc["createdAt"], applied=applied,
    )


async def _check_fixed(request: Request, owner_sub: str, fixed_id: str | None) -> None:
    if fixed_id and await request.app.state.db.fixedExpenses.count_documents({"_id": fixed_id, "ownerSub": owner_sub}, limit=1) == 0:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, detail="Unknown fixed expense")


async def _check_category(request: Request, owner_sub: str, category_id: str) -> None:
    if await request.app.state.db.categories.count_documents({"_id": category_id, "ownerSub": owner_sub}, limit=1) == 0:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, detail="Unknown category")


@router.get("", response_model=list[RuleOut])
async def list_rules(principal: CurrentPrincipal, request: Request) -> list[RuleOut]:
    cursor = request.app.state.db.rules.find({"ownerSub": principal.sub}).sort([("priority", 1), ("createdAt", 1)])
    return [_out(d) async for d in cursor]


@router.post("/preview", response_model=PreviewOut)
async def preview(data: PreviewIn, principal: CurrentPrincipal, request: Request) -> PreviewOut:
    matching, changeable = await count_matching(request.app.state.db, principal.sub, [c.model_dump() for c in data.conditions])
    return PreviewOut(matching=matching, changeable=changeable)


@router.post("", response_model=RuleOut, status_code=status.HTTP_201_CREATED)
async def create_rule(data: RuleIn, principal: CurrentPrincipal, request: Request) -> RuleOut:
    db = request.app.state.db
    await _check_category(request, principal.sub, data.categoryId)
    await _check_fixed(request, principal.sub, data.fixedExpenseId)
    # New rules go on top: they are usually more specific than older ones.
    top = await db.rules.find_one({"ownerSub": principal.sub}, sort=[("priority", 1)])
    now = datetime.now(UTC)
    doc = {
        "_id": str(uuid.uuid4()),
        "ownerSub": principal.sub,
        "name": data.name,
        "categoryId": data.categoryId,
        "conditions": [c.model_dump() for c in data.conditions],
        "merchantAlias": data.merchantAlias or None,
        "excluded": data.excluded,
        "fixedExpenseId": data.fixedExpenseId,
        "priority": (top["priority"] - 1) if top else 0,
        "createdAt": now,
        "updatedAt": now,
    }
    await db.rules.insert_one(doc)
    applied = await apply_to_existing(db, principal.sub, doc) if data.applyToExisting else None
    return _out(doc, applied)


@router.patch("/{rule_id}", response_model=RuleOut)
async def update_rule(rule_id: str, patch: RulePatch, principal: CurrentPrincipal, request: Request) -> RuleOut:
    db = request.app.state.db
    changes = patch.model_dump(exclude_unset=True, exclude={"applyToExisting"})
    if "categoryId" in changes:
        await _check_category(request, principal.sub, changes["categoryId"])
    if "fixedExpenseId" in changes:
        await _check_fixed(request, principal.sub, changes["fixedExpenseId"])
    if "conditions" in changes:
        changes["conditions"] = [c.model_dump() for c in patch.conditions or []]
    doc = await db.rules.find_one_and_update(
        {"_id": rule_id, "ownerSub": principal.sub},
        {"$set": {**changes, "updatedAt": datetime.now(UTC)}},
        return_document=True,
    )
    if doc is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Rule not found")
    applied = await apply_to_existing(db, principal.sub, doc) if patch.applyToExisting else None
    return _out(doc, applied)


@router.delete("/{rule_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_rule(rule_id: str, principal: CurrentPrincipal, request: Request) -> Response:
    """Deletes the rule. Transactions it categorized keep their category."""
    result = await request.app.state.db.rules.delete_one({"_id": rule_id, "ownerSub": principal.sub})
    if result.deleted_count == 0:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Rule not found")
    return Response(status_code=status.HTTP_204_NO_CONTENT)
