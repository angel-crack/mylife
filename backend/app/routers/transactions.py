"""Transactions reported from bank notifications (iOS Shortcut → App Intent → here)."""

from datetime import UTC, datetime
from typing import Annotated, Literal

from fastapi import APIRouter, Depends, HTTPException, Query, Request, Response, status
from pydantic import BaseModel, Field
from pymongo import ReturnDocument

from ..auth import CurrentPrincipal
from ..config import Settings, get_settings
from ..ingest import store_message

router = APIRouter(prefix="/v1/transactions", tags=["transactions"])


class IngestIn(BaseModel):
    source: Literal["sms", "email", "manual"]
    body: str = Field(min_length=1, max_length=4000)
    sender: str | None = Field(default=None, max_length=200)
    receivedAt: datetime | None = None


class TransactionPatch(BaseModel):
    category: str | None = Field(default=None, max_length=60)
    merchantAlias: str | None = Field(default=None, max_length=120)
    note: str | None = Field(default=None, max_length=1000)
    # Excluded from spending totals (e.g. a transfer between your own accounts).
    excluded: bool | None = None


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
    category: str | None = None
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


@router.patch("/{transaction_id}", response_model=TransactionOut)
async def update_transaction(transaction_id: str, patch: TransactionPatch, principal: CurrentPrincipal, request: Request) -> TransactionOut:
    changes = patch.model_dump(exclude_unset=True)
    if not changes:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, detail="Nothing to change")
    doc = await request.app.state.db.transactions.find_one_and_update(
        {"_id": transaction_id, "ownerSub": principal.sub},
        {"$set": {**changes, "updatedAt": datetime.now(UTC)}},
        return_document=ReturnDocument.AFTER,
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
