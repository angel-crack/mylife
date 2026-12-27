"""Money settings (budget periods), the plan (income and budgets) and fixed expenses.

Periods: by default each runs from `startDay` of a month to the day before
`startDay` of the next. Any single cut can be moved: `overrides["2026-12"]`
is the date the period that nominally starts in December 2026 really starts,
so moving it shortens November's period and lengthens December's.

Fixed expenses: things you pay every period (rent, internet…). A period counts
one as paid when a transaction in it carries its `fixedExpenseId`, set by a
rule linked to the expense or by hand.
"""

import re
import uuid
from datetime import UTC, date, datetime

from fastapi import APIRouter, HTTPException, Request, Response, status
from pydantic import BaseModel, Field, field_validator

from ..auth import CurrentPrincipal

router = APIRouter(prefix="/v1/money", tags=["money"])

_MONTH = re.compile(r"^\d{4}-(0[1-9]|1[0-2])$")


class MoneySettings(BaseModel):
    startDay: int = Field(default=1, ge=1, le=28)
    # "YYYY-MM" (the month a period nominally starts in) → its real start date.
    overrides: dict[str, date] = Field(default_factory=dict)

    @field_validator("overrides")
    @classmethod
    def _keys(cls, v: dict[str, date]) -> dict[str, date]:
        for key in v:
            if not _MONTH.match(key):
                raise ValueError(f"Bad period key {key!r}; expected YYYY-MM")
        return v


@router.get("/settings", response_model=MoneySettings)
async def get_settings(principal: CurrentPrincipal, request: Request) -> MoneySettings:
    doc = await request.app.state.db.moneySettings.find_one({"_id": principal.sub})
    if doc is None:
        return MoneySettings()
    return MoneySettings(startDay=doc.get("startDay", 1), overrides={k: date.fromisoformat(v) for k, v in (doc.get("overrides") or {}).items()})


@router.put("/settings", response_model=MoneySettings)
async def put_settings(data: MoneySettings, principal: CurrentPrincipal, request: Request) -> MoneySettings:
    await request.app.state.db.moneySettings.update_one(
        {"_id": principal.sub},
        {"$set": {"startDay": data.startDay, "overrides": {k: v.isoformat() for k, v in data.overrides.items()}, "updatedAt": datetime.now(UTC)}},
        upsert=True,
    )
    return data


# MARK: Plan


class Budget(BaseModel):
    categoryId: str
    amountMinor: int = Field(gt=0)


class MoneyPlan(BaseModel):
    """What you intend to spend each period. The app works out what's left from it and the transactions."""

    # What you count on earning per period; null = the app estimates it from past periods.
    incomeMinor: int | None = Field(default=None, gt=0)
    # Pay that arrives this many days before a period starts belongs to that period (paid early before a holiday).
    earlyDays: int = Field(default=4, ge=0, le=10)
    budgets: list[Budget] = Field(default_factory=list, max_length=100)

    @field_validator("budgets")
    @classmethod
    def _once(cls, v: list[Budget]) -> list[Budget]:
        if len({b.categoryId for b in v}) != len(v):
            raise ValueError("A category can only have one budget")
        return v


@router.get("/plan", response_model=MoneyPlan)
async def get_plan(principal: CurrentPrincipal, request: Request) -> MoneyPlan:
    doc = await request.app.state.db.moneyPlans.find_one({"_id": principal.sub})
    return MoneyPlan(**{k: doc[k] for k in MoneyPlan.model_fields if k in doc}) if doc else MoneyPlan()


@router.put("/plan", response_model=MoneyPlan)
async def put_plan(data: MoneyPlan, principal: CurrentPrincipal, request: Request) -> MoneyPlan:
    db = request.app.state.db
    ids = [b.categoryId for b in data.budgets]
    if await db.categories.count_documents({"_id": {"$in": ids}, "ownerSub": principal.sub}) != len(ids):
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, detail="Unknown category")
    await db.moneyPlans.update_one({"_id": principal.sub}, {"$set": {**data.model_dump(), "updatedAt": datetime.now(UTC)}}, upsert=True)
    return data


# MARK: Fixed expenses

fixed_router = APIRouter(prefix="/v1/fixed-expenses", tags=["fixed expenses"])


class FixedExpenseIn(BaseModel):
    name: str = Field(min_length=1, max_length=60)
    amountMinor: int = Field(gt=0)
    categoryId: str | None = None
    dueDay: int | None = Field(default=None, ge=1, le=31)
    active: bool = True


class FixedExpensePatch(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=60)
    amountMinor: int | None = Field(default=None, gt=0)
    categoryId: str | None = None
    dueDay: int | None = Field(default=None, ge=1, le=31)
    active: bool | None = None


class FixedExpenseOut(BaseModel):
    id: str
    name: str
    amountMinor: int
    categoryId: str | None = None
    dueDay: int | None = None
    active: bool
    createdAt: datetime


def _out(doc: dict) -> FixedExpenseOut:
    return FixedExpenseOut(id=doc["_id"], **{k: doc.get(k) for k in ("name", "amountMinor", "categoryId", "dueDay", "active", "createdAt")})


async def _check_category(request: Request, owner: str, category_id: str | None) -> None:
    if category_id and await request.app.state.db.categories.count_documents({"_id": category_id, "ownerSub": owner}, limit=1) == 0:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, detail="Unknown category")


@fixed_router.get("", response_model=list[FixedExpenseOut])
async def list_fixed(principal: CurrentPrincipal, request: Request) -> list[FixedExpenseOut]:
    cursor = request.app.state.db.fixedExpenses.find({"ownerSub": principal.sub}).sort([("dueDay", 1), ("name", 1)])
    return [_out(d) async for d in cursor]


@fixed_router.post("", response_model=FixedExpenseOut, status_code=status.HTTP_201_CREATED)
async def create_fixed(data: FixedExpenseIn, principal: CurrentPrincipal, request: Request) -> FixedExpenseOut:
    await _check_category(request, principal.sub, data.categoryId)
    now = datetime.now(UTC)
    doc = {"_id": str(uuid.uuid4()), "ownerSub": principal.sub, **data.model_dump(), "name": data.name.strip(), "createdAt": now, "updatedAt": now}
    await request.app.state.db.fixedExpenses.insert_one(doc)
    return _out(doc)


@fixed_router.patch("/{fixed_id}", response_model=FixedExpenseOut)
async def update_fixed(fixed_id: str, patch: FixedExpensePatch, principal: CurrentPrincipal, request: Request) -> FixedExpenseOut:
    changes = patch.model_dump(exclude_unset=True)
    if not changes:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, detail="Nothing to change")
    if "categoryId" in changes:
        await _check_category(request, principal.sub, changes["categoryId"])
    doc = await request.app.state.db.fixedExpenses.find_one_and_update(
        {"_id": fixed_id, "ownerSub": principal.sub}, {"$set": {**changes, "updatedAt": datetime.now(UTC)}}, return_document=True
    )
    if doc is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Fixed expense not found")
    return _out(doc)


@fixed_router.delete("/{fixed_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_fixed(fixed_id: str, principal: CurrentPrincipal, request: Request) -> Response:
    """Deletes it; rules and transactions linked to it are unlinked (kept otherwise)."""
    db = request.app.state.db
    result = await db.fixedExpenses.delete_one({"_id": fixed_id, "ownerSub": principal.sub})
    if result.deleted_count == 0:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Fixed expense not found")
    await db.rules.update_many({"ownerSub": principal.sub, "fixedExpenseId": fixed_id}, {"$unset": {"fixedExpenseId": ""}})
    await db.transactions.update_many({"ownerSub": principal.sub, "fixedExpenseId": fixed_id}, {"$unset": {"fixedExpenseId": ""}})
    return Response(status_code=status.HTTP_204_NO_CONTENT)
