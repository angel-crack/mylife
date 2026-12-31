"""Wallets: where money lives (a debit account, a credit card, cash).

A bank wallet lists its sources — the bank the parser detects, a card/account
ending, or the number that sends the SMS — and a transaction belongs to the
first wallet whose sources match it. A transaction can also be put in a
wallet by hand (`walletId` on the transaction wins over sources). Entries made
by hand go to a cash wallet.

Which wallet a transaction is in is worked out by the app from these sources;
the server stores the wallets and explicit `walletId`s.

Balances work from a check-in: you say how much there is right now (for a
credit card, how much credit is available) and the app adds and subtracts every
movement after it. The next check-in records how far reality was from what was
expected; on a credit card that difference is the interest and fees charged.

A credit card can also keep its interest rate, its monthly fees and what the
last statement said. With those the app estimates the next payment.
"""

import uuid
from datetime import UTC, date, datetime
from typing import Literal

from fastapi import APIRouter, HTTPException, Request, Response, status
from pydantic import BaseModel, Field, field_validator
from pymongo import ReturnDocument

from ..auth import CurrentPrincipal

router = APIRouter(prefix="/v1/wallets", tags=["wallets"])

SourceField = Literal["institution", "instrumentLast4", "sender"]
Kind = Literal["debit", "credit", "cash"]


def _kind(value):
    # Wallets made before types existed were "bank": a debit account.
    return "debit" if value == "bank" else value


class WalletSource(BaseModel):
    field: SourceField
    value: str = Field(min_length=1, max_length=80)


class Balance(BaseModel):
    """How much there was at `at` (available credit, for a credit card)."""
    amountMinor: int
    at: datetime


class Statement(BaseModel):
    """What a credit card statement says, copied from it."""
    # The last day it covers, and the day to pay by.
    cutoff: date
    due: date | None = None
    paymentMinor: int = Field(ge=0)
    # Purchases paid in installments: what's left after this payment, and how much of it is charged each month.
    deferredMinor: int = Field(default=0, ge=0)
    installmentsMinor: int = Field(default=0, ge=0)


class WalletIn(BaseModel):
    name: str = Field(min_length=1, max_length=40)
    kind: Kind = "debit"
    icon: str = Field(default="building.columns.fill", max_length=60)
    color: str = Field(default="blue", max_length=20)
    sources: list[WalletSource] = Field(default_factory=list, max_length=20)
    # Credit cards only.
    creditLimitMinor: int | None = Field(default=None, gt=0)
    cutoffDay: int | None = Field(default=None, ge=1, le=31)
    dueDay: int | None = Field(default=None, ge=1, le=31)
    interestRate: float | None = Field(default=None, ge=0, le=100)
    monthlyFeesMinor: int | None = Field(default=None, ge=0)
    statement: Statement | None = None

    _legacy = field_validator("kind", mode="before")(_kind)


class WalletPatch(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=40)
    kind: Kind | None = None
    icon: str | None = Field(default=None, max_length=60)
    color: str | None = Field(default=None, max_length=20)
    sources: list[WalletSource] | None = Field(default=None, max_length=20)
    # null clears these.
    creditLimitMinor: int | None = Field(default=None, gt=0)
    cutoffDay: int | None = Field(default=None, ge=1, le=31)
    dueDay: int | None = Field(default=None, ge=1, le=31)
    interestRate: float | None = Field(default=None, ge=0, le=100)
    monthlyFeesMinor: int | None = Field(default=None, ge=0)
    statement: Statement | None = None

    _legacy = field_validator("kind", mode="before")(_kind)


class WalletOut(BaseModel):
    id: str
    name: str
    kind: str
    icon: str
    color: str
    sources: list[WalletSource]
    creditLimitMinor: int | None = None
    cutoffDay: int | None = None
    dueDay: int | None = None
    # Effective annual rate, in percent (29.12).
    interestRate: float | None = None
    monthlyFeesMinor: int | None = None
    statement: Statement | None = None
    balance: Balance | None = None
    createdAt: datetime


CLEARABLE = ("creditLimitMinor", "cutoffDay", "dueDay", "interestRate", "monthlyFeesMinor", "statement")


def _stored(fields: dict) -> dict:
    """MongoDB has no plain dates: the statement's are kept as "YYYY-MM-DD"."""
    if fields.get("statement"):
        fields["statement"] = {k: v.isoformat() if isinstance(v, date) else v for k, v in fields["statement"].items()}
    return fields


def _out(doc: dict) -> WalletOut:
    fields = {k: doc.get(k) for k in WalletOut.model_fields if k != "id"}
    fields["kind"] = _kind(doc["kind"])
    return WalletOut(id=doc["_id"], **fields)


@router.get("", response_model=list[WalletOut])
async def list_wallets(principal: CurrentPrincipal, request: Request) -> list[WalletOut]:
    cursor = request.app.state.db.wallets.find({"ownerSub": principal.sub}).sort([("createdAt", 1)])
    order = {"debit": 0, "credit": 1, "cash": 2}
    return sorted([_out(d) async for d in cursor], key=lambda w: order.get(w.kind, 3))


@router.post("", response_model=WalletOut, status_code=status.HTTP_201_CREATED)
async def create_wallet(data: WalletIn, principal: CurrentPrincipal, request: Request) -> WalletOut:
    now = datetime.now(UTC)
    doc = {"_id": str(uuid.uuid4()), "ownerSub": principal.sub, **_stored(data.model_dump()), "name": data.name.strip(), "createdAt": now, "updatedAt": now}
    await request.app.state.db.wallets.insert_one(doc)
    return _out(doc)


@router.patch("/{wallet_id}", response_model=WalletOut)
async def update_wallet(wallet_id: str, patch: WalletPatch, principal: CurrentPrincipal, request: Request) -> WalletOut:
    sent = _stored(patch.model_dump(exclude_unset=True))
    changes = {k: v for k, v in sent.items() if v is not None}
    cleared = {k: "" for k in CLEARABLE if k in sent and sent[k] is None}
    if not changes and not cleared:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, detail="Nothing to change")
    update: dict = {"$set": {**changes, "updatedAt": datetime.now(UTC)}}
    if cleared:
        update["$unset"] = cleared
    doc = await request.app.state.db.wallets.find_one_and_update(
        {"_id": wallet_id, "ownerSub": principal.sub}, update, return_document=ReturnDocument.AFTER
    )
    if doc is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Wallet not found")
    return _out(doc)


@router.delete("/{wallet_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_wallet(wallet_id: str, principal: CurrentPrincipal, request: Request) -> Response:
    """Deletes the wallet; transactions put in it by hand go back to matching by sources."""
    db = request.app.state.db
    result = await db.wallets.delete_one({"_id": wallet_id, "ownerSub": principal.sub})
    if result.deleted_count == 0:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Wallet not found")
    await db.transactions.update_many({"ownerSub": principal.sub, "walletId": wallet_id}, {"$unset": {"walletId": ""}})
    await db.transactions.update_many({"ownerSub": principal.sub, "transferWalletId": wallet_id}, {"$unset": {"transferWalletId": ""}})
    await db.walletAdjustments.delete_many({"ownerSub": principal.sub, "walletId": wallet_id})
    return Response(status_code=status.HTTP_204_NO_CONTENT)


# MARK: Balance check-ins


class CheckIn(BaseModel):
    amountMinor: int
    at: datetime | None = None
    # What the app expected right before this check-in (null on the first one).
    expectedMinor: int | None = None


class AdjustmentOut(BaseModel):
    id: str
    walletId: str
    at: datetime
    amountMinor: int
    expectedMinor: int | None = None
    # amount − expected: on a credit card a negative difference is interest and fees.
    differenceMinor: int | None = None
    createdAt: datetime


def _adjustment(doc: dict) -> AdjustmentOut:
    return AdjustmentOut(id=doc["_id"], **{k: doc.get(k) for k in AdjustmentOut.model_fields if k != "id"})


@router.post("/{wallet_id}/balance", response_model=WalletOut)
async def check_in(wallet_id: str, data: CheckIn, principal: CurrentPrincipal, request: Request) -> WalletOut:
    """Sets how much there is now; movements after `at` add to it or take from it."""
    db = request.app.state.db
    now = datetime.now(UTC)
    at = (data.at or now).astimezone(UTC)
    current = await db.wallets.find_one({"_id": wallet_id, "ownerSub": principal.sub})
    if current is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Wallet not found")
    difference = None if data.expectedMinor is None else data.amountMinor - data.expectedMinor
    await db.walletAdjustments.insert_one({
        "_id": str(uuid.uuid4()), "ownerSub": principal.sub, "walletId": wallet_id, "at": at,
        "amountMinor": data.amountMinor, "expectedMinor": data.expectedMinor, "differenceMinor": difference,
        "previous": current.get("balance"), "createdAt": now,
    })
    doc = await db.wallets.find_one_and_update(
        {"_id": wallet_id, "ownerSub": principal.sub},
        {"$set": {"balance": {"amountMinor": data.amountMinor, "at": at}, "updatedAt": now}},
        return_document=ReturnDocument.AFTER,
    )
    return _out(doc)


@router.get("/{wallet_id}/adjustments", response_model=list[AdjustmentOut])
async def adjustments(wallet_id: str, principal: CurrentPrincipal, request: Request) -> list[AdjustmentOut]:
    cursor = request.app.state.db.walletAdjustments.find({"ownerSub": principal.sub, "walletId": wallet_id}).sort("at", -1)
    return [_adjustment(d) async for d in cursor]


@router.get("/adjustments/all", response_model=list[AdjustmentOut])
async def all_adjustments(principal: CurrentPrincipal, request: Request) -> list[AdjustmentOut]:
    cursor = request.app.state.db.walletAdjustments.find({"ownerSub": principal.sub}).sort("at", -1)
    return [_adjustment(d) async for d in cursor]


@router.delete("/{wallet_id}/adjustments/{adjustment_id}", response_model=WalletOut)
async def undo_check_in(wallet_id: str, adjustment_id: str, principal: CurrentPrincipal, request: Request) -> WalletOut:
    """Undoes the latest check-in: the balance goes back to the one before it."""
    db = request.app.state.db
    latest = await db.walletAdjustments.find_one({"ownerSub": principal.sub, "walletId": wallet_id}, sort=[("createdAt", -1)])
    if latest is None or latest["_id"] != adjustment_id:
        raise HTTPException(status.HTTP_409_CONFLICT, detail="Only the latest balance update can be undone")
    await db.walletAdjustments.delete_one({"_id": adjustment_id})
    previous = latest.get("previous")
    update = {"$set": {"balance": previous}} if previous else {"$unset": {"balance": ""}}
    doc = await db.wallets.find_one_and_update({"_id": wallet_id, "ownerSub": principal.sub}, update, return_document=ReturnDocument.AFTER)
    if doc is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Wallet not found")
    return _out(doc)


async def check_wallet(request: Request, owner_sub: str, wallet_id: str | None) -> None:
    if wallet_id and await request.app.state.db.wallets.count_documents({"_id": wallet_id, "ownerSub": owner_sub}, limit=1) == 0:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, detail="Unknown wallet")
