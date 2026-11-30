"""Transactions reported from bank notifications (iOS Shortcut → App Intent → here)."""

from datetime import UTC, datetime
from typing import Annotated, Literal

from fastapi import APIRouter, Depends, HTTPException, Query, Request, Response, status
from pydantic import BaseModel, Field
from pymongo import ReturnDocument

from ..auth import CurrentPrincipal
from ..config import Settings, get_settings
from ..ingest import store_message
from ..rules import conditions_match
from .rules import Condition

router = APIRouter(prefix="/v1/transactions", tags=["transactions"])


class IngestIn(BaseModel):
    source: Literal["sms", "email", "manual"]
    body: str = Field(min_length=1, max_length=4000)
    sender: str | None = Field(default=None, max_length=200)
    receivedAt: datetime | None = None


class TransactionPatch(BaseModel):
    # A category picked by hand (null clears it). Rules never override a hand-picked one.
    categoryId: str | None = None
    merchantAlias: str | None = Field(default=None, max_length=120)
    note: str | None = Field(default=None, max_length=1000)
    # Excluded from spending totals (e.g. a transfer between your own accounts).
    excluded: bool | None = None
    # For messages without an amount (or a wrong one): entered by hand.
    amountMinor: int | None = Field(default=None, gt=0)
    direction: Literal["out", "in"] | None = None
    occurredAt: datetime | None = None


class TransactionOut(BaseModel):
    id: str
    source: str
    sender: str | None
    body: str
    receivedAt: datetime
    parsed: bool
    parser: str | None = None
    institution: str | None = None
    kind: str | None = None
    direction: str | None = None
    amountMinor: int | None = None
    currency: str | None = None
    merchant: str | None = None
    merchantAlias: str | None = None
    instrumentType: str | None = None
    instrumentLast4: str | None = None
    counterpartyAccount: str | None = None
    occurredAt: datetime | None = None
    needsAmount: bool = False
    categoryId: str | None = None
    ruleId: str | None = None
    categorySource: str | None = None  # "rule" or "manual"
    note: str | None = None
    excluded: bool = False
    createdAt: datetime


class IngestOut(BaseModel):
    duplicate: bool
    # Set when the message was not stored: "verification code" or "not a transaction".
    ignored: str | None = None
    transaction: TransactionOut | None


def _out(doc: dict) -> TransactionOut:
    return TransactionOut(id=doc["_id"], **{k: v for k, v in doc.items() if k in TransactionOut.model_fields and k != "id"})


@router.post("/ingest", response_model=IngestOut, status_code=status.HTTP_201_CREATED)
async def ingest(
    payload: IngestIn,
    principal: CurrentPrincipal,
    request: Request,
    response: Response,
    settings: Annotated[Settings, Depends(get_settings)],
) -> IngestOut:
    outcome, doc, reason = await store_message(
        request.app.state.db,
        principal.sub,
        source=payload.source,
        body=payload.body,
        sender=payload.sender,
        received_at=payload.receivedAt,
        settings=settings,
    )
    if outcome == "ignored":
        # 200, not an error: the Shortcut also fires on codes and login notices from the same sender.
        response.status_code = status.HTTP_200_OK
        return IngestOut(duplicate=False, ignored=reason, transaction=None)
    if outcome == "duplicate":
        response.status_code = status.HTTP_200_OK
    return IngestOut(duplicate=outcome == "duplicate", transaction=_out(doc))


@router.get("", response_model=list[TransactionOut])
async def list_transactions(
    principal: CurrentPrincipal,
    request: Request,
    from_: Annotated[datetime | None, Query(alias="from")] = None,
    to: datetime | None = None,
    limit: Annotated[int, Query(ge=1, le=1000)] = 200,
) -> list[TransactionOut]:
    query: dict = {"ownerSub": principal.sub}
    if from_ or to:
        # Unparsed messages have no occurredAt: fall back to when they arrived.
        rng = {k: v for k, v in (("$gte", from_), ("$lt", to)) if v is not None}
        query["$or"] = [{"occurredAt": rng}, {"occurredAt": None, "receivedAt": rng}]
    cursor = request.app.state.db.transactions.find(query).sort([("occurredAt", -1), ("receivedAt", -1)]).limit(limit)
    return [_out(d) async for d in cursor]


class SearchIn(BaseModel):
    conditions: list[Condition] = Field(default_factory=list, max_length=8)
    match: Literal["all", "any"] = "all"
    uncategorizedOnly: bool = False
    # Optional range on when it happened (or arrived, for messages without a date).
    from_: datetime | None = Field(default=None, alias="from")
    to: datetime | None = None
    limit: int = Field(default=500, ge=1, le=2000)


class SearchOut(BaseModel):
    total: int  # all matches; `transactions` is capped at `limit`
    transactions: list[TransactionOut]


@router.post("/search", response_model=SearchOut)
async def search(data: SearchIn, principal: CurrentPrincipal, request: Request) -> SearchOut:
    """Filters with the same matching as rules (case/accent-insensitive), plus AND/OR."""
    query: dict = {"ownerSub": principal.sub}
    if data.uncategorizedOnly:
        query["categoryId"] = None
    if data.from_ or data.to:
        rng = {k: v for k, v in (("$gte", data.from_), ("$lt", data.to)) if v is not None}
        query["$or"] = [{"occurredAt": rng}, {"occurredAt": None, "receivedAt": rng}]
    conds = [c.model_dump() for c in data.conditions]
    cursor = request.app.state.db.transactions.find(query).sort([("occurredAt", -1), ("receivedAt", -1)])
    found = [d async for d in cursor if conditions_match(conds, d, data.match)]
    return SearchOut(total=len(found), transactions=[_out(d) for d in found[: data.limit]])


class BulkIn(BaseModel):
    ids: list[str] = Field(min_length=1, max_length=2000)
    # Same meaning as in PATCH: an id sets a hand-picked category, null clears it.
    categoryId: str | None = None
    excluded: bool | None = None


class BulkOut(BaseModel):
    updated: int


@router.post("/bulk", response_model=BulkOut)
async def bulk_update(data: BulkIn, principal: CurrentPrincipal, request: Request) -> BulkOut:
    db = request.app.state.db
    fields = data.model_fields_set - {"ids"}
    if not fields:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, detail="Nothing to change")
    update: dict = {"$set": {"updatedAt": datetime.now(UTC)}}
    if "categoryId" in fields:
        if data.categoryId is None:
            update["$unset"] = {"categoryId": "", "ruleId": "", "categorySource": ""}
        else:
            if await db.categories.count_documents({"_id": data.categoryId, "ownerSub": principal.sub}, limit=1) == 0:
                raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, detail="Unknown category")
            update["$set"].update(categoryId=data.categoryId, categorySource="manual")
            update["$unset"] = {"ruleId": ""}
    if "excluded" in fields and data.excluded is not None:
        update["$set"]["excluded"] = data.excluded
    result = await db.transactions.update_many({"_id": {"$in": data.ids}, "ownerSub": principal.sub}, update)
    return BulkOut(updated=result.modified_count)


@router.patch("/{transaction_id}", response_model=TransactionOut)
async def update_transaction(transaction_id: str, patch: TransactionPatch, principal: CurrentPrincipal, request: Request) -> TransactionOut:
    db = request.app.state.db
    changes = patch.model_dump(exclude_unset=True)
    if not changes:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, detail="Nothing to change")
    update: dict = {"$set": {"updatedAt": datetime.now(UTC)}}
    if "categoryId" in changes:
        category_id = changes.pop("categoryId")
        if category_id is None:
            update["$unset"] = {"categoryId": "", "ruleId": "", "categorySource": ""}
        else:
            if await db.categories.count_documents({"_id": category_id, "ownerSub": principal.sub}, limit=1) == 0:
                raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, detail="Unknown category")
            update["$set"].update(categoryId=category_id, categorySource="manual")
            update["$unset"] = {"ruleId": ""}
    for key in ("amountMinor", "direction", "occurredAt"):
        if changes.get(key) is None:
            changes.pop(key, None)  # these can be set, not cleared
    if "amountMinor" in changes:
        update["$set"]["needsAmount"] = False
    if "occurredAt" in changes:
        changes["occurredAt"] = changes["occurredAt"].astimezone(UTC)
    update["$set"].update(changes)
    doc = await db.transactions.find_one_and_update(
        {"_id": transaction_id, "ownerSub": principal.sub}, update, return_document=ReturnDocument.AFTER
    )
    if doc is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Transaction not found")
    return _out(doc)


@router.delete("/{transaction_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_transaction(transaction_id: str, principal: CurrentPrincipal, request: Request) -> Response:
    result = await request.app.state.db.transactions.delete_one({"_id": transaction_id, "ownerSub": principal.sub})
    if result.deleted_count == 0:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Transaction not found")
    return Response(status_code=status.HTTP_204_NO_CONTENT)
