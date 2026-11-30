"""Transactions reported from bank notifications (iOS Shortcut → App Intent → here)."""

import hashlib
import uuid
from datetime import UTC, datetime, timedelta
from typing import Annotated, Literal

from fastapi import APIRouter, Depends, HTTPException, Query, Request, Response, status
from pydantic import BaseModel, Field
from pymongo import ReturnDocument
from pymongo.errors import DuplicateKeyError

from ..auth import CurrentPrincipal
from ..config import Settings, get_settings
from ..parsers import normalize, looks_like_secret, parse

router = APIRouter(prefix="/v1/transactions", tags=["transactions"])

# An SMS and an email for the same charge arrive minutes apart with different wording.
DUPLICATE_WINDOW = timedelta(minutes=10)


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
    transaction: TransactionOut


def _out(doc: dict) -> TransactionOut:
    return TransactionOut(id=doc["_id"], **{k: v for k, v in doc.items() if k in TransactionOut.model_fields and k != "id"})


def _body_hash(body: str) -> str:
    return hashlib.sha256(normalize(body).lower().encode()).hexdigest()


@router.post("/ingest", response_model=IngestOut, status_code=status.HTTP_201_CREATED)
async def ingest(
    payload: IngestIn,
    principal: CurrentPrincipal,
    request: Request,
    response: Response,
    settings: Annotated[Settings, Depends(get_settings)],
) -> IngestOut:
    db = request.app.state.db
    now = datetime.now(UTC)
    parsed = parse(payload.body, timezone=settings.default_timezone, currency=settings.default_currency)
    if parsed is None and looks_like_secret(payload.body):
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, detail="Looks like a verification code; not stored")

    body_hash = _body_hash(payload.body)
    existing = await db.transactions.find_one({"ownerSub": principal.sub, "bodyHash": body_hash})
    if existing is None and parsed is not None:
        # Same charge reported through another channel (SMS + email).
        query: dict = {
            "ownerSub": principal.sub,
            "parsed": True,
            "amountMinor": parsed.amount_minor,
            "direction": parsed.direction,
            "occurredAt": {"$gte": parsed.occurred_at - DUPLICATE_WINDOW, "$lte": parsed.occurred_at + DUPLICATE_WINDOW},
        }
        if parsed.instrument_last4:
            query["instrumentLast4"] = parsed.instrument_last4
        existing = await db.transactions.find_one(query)
    if existing is not None:
        response.status_code = status.HTTP_200_OK
        return IngestOut(duplicate=True, transaction=_out(existing))

    doc: dict = {
        "_id": str(uuid.uuid4()),
        "ownerSub": principal.sub,
        "source": payload.source,
        "sender": payload.sender,
        "body": payload.body,
        "bodyHash": body_hash,
        "receivedAt": payload.receivedAt or now,
        "parsed": parsed is not None,
        "excluded": False,
        "createdAt": now,
    }
    if parsed is not None:
        doc.update(
            parser=parsed.parser,
            institution=parsed.institution,
            kind=parsed.kind,
            direction=parsed.direction,
            amountMinor=parsed.amount_minor,
            currency=parsed.currency,
            merchant=parsed.merchant,
            instrumentType=parsed.instrument_type,
            instrumentLast4=parsed.instrument_last4,
            counterpartyAccount=parsed.counterparty_account,
            occurredAt=parsed.occurred_at.astimezone(UTC),
        )
    try:
        await db.transactions.insert_one(doc)
    except DuplicateKeyError:
        # Two identical requests raced (two API processes): return the stored one.
        existing = await db.transactions.find_one({"ownerSub": principal.sub, "bodyHash": body_hash})
        response.status_code = status.HTTP_200_OK
        return IngestOut(duplicate=True, transaction=_out(existing))
    return IngestOut(duplicate=False, transaction=_out(doc))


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
