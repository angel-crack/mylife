"""People and the money that goes between you.

A debt is either owed to you ("owedToMe": you paid for something, a friend
owes you a share) or owed by you ("iOwe"). It can come from a transaction (a
fraction of a purchase) or be typed in. Payments are recorded against it, each
optionally linked to the transaction that carried the money (a transfer in,
a cash entry). A payment from a person can be spread over their open debts,
oldest first.
"""

import uuid
from datetime import UTC, datetime
from typing import Literal

from fastapi import APIRouter, HTTPException, Request, Response, status
from pydantic import BaseModel, Field
from pymongo import ReturnDocument

from ..auth import CurrentPrincipal

people_router = APIRouter(prefix="/v1/people", tags=["debts"])
router = APIRouter(prefix="/v1/debts", tags=["debts"])

Direction = Literal["owedToMe", "iOwe"]


# MARK: People


class PersonIn(BaseModel):
    name: str = Field(min_length=1, max_length=60)
    emoji: str | None = Field(default=None, max_length=8)
    color: str = Field(default="blue", max_length=20)


class PersonPatch(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=60)
    emoji: str | None = Field(default=None, max_length=8)
    color: str | None = Field(default=None, max_length=20)


class PersonOut(BaseModel):
    id: str
    name: str
    emoji: str | None = None
    color: str = "blue"
    createdAt: datetime


def _person(doc: dict) -> PersonOut:
    return PersonOut(id=doc["_id"], **{k: doc.get(k) for k in ("name", "emoji", "color", "createdAt") if doc.get(k) is not None})


async def _check_person(db, owner: str, person_id: str) -> None:
    if await db.people.count_documents({"_id": person_id, "ownerSub": owner}, limit=1) == 0:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, detail="Unknown person")


async def _check_transaction(db, owner: str, tx_id: str | None) -> None:
    if tx_id and await db.transactions.count_documents({"_id": tx_id, "ownerSub": owner, "deletedAt": None}, limit=1) == 0:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, detail="Unknown transaction")


@people_router.get("", response_model=list[PersonOut])
async def list_people(principal: CurrentPrincipal, request: Request) -> list[PersonOut]:
    cursor = request.app.state.db.people.find({"ownerSub": principal.sub}).sort("name", 1)
    return [_person(d) async for d in cursor]


@people_router.post("", response_model=PersonOut, status_code=status.HTTP_201_CREATED)
async def create_person(data: PersonIn, principal: CurrentPrincipal, request: Request) -> PersonOut:
    doc = {"_id": str(uuid.uuid4()), "ownerSub": principal.sub, **data.model_dump(), "name": data.name.strip(), "createdAt": datetime.now(UTC)}
    await request.app.state.db.people.insert_one(doc)
    return _person(doc)


@people_router.patch("/{person_id}", response_model=PersonOut)
async def update_person(person_id: str, patch: PersonPatch, principal: CurrentPrincipal, request: Request) -> PersonOut:
    changes = patch.model_dump(exclude_unset=True, exclude_none=True)
    if not changes:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, detail="Nothing to change")
    doc = await request.app.state.db.people.find_one_and_update(
        {"_id": person_id, "ownerSub": principal.sub}, {"$set": changes}, return_document=ReturnDocument.AFTER
    )
    if doc is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Person not found")
    return _person(doc)


@people_router.delete("/{person_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_person(person_id: str, principal: CurrentPrincipal, request: Request) -> Response:
    """Deletes the person and their debts."""
    db = request.app.state.db
    result = await db.people.delete_one({"_id": person_id, "ownerSub": principal.sub})
    if result.deleted_count == 0:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Person not found")
    await db.debts.delete_many({"ownerSub": principal.sub, "personId": person_id})
    return Response(status_code=status.HTTP_204_NO_CONTENT)


# MARK: Debts


class PaymentIn(BaseModel):
    amountMinor: int = Field(gt=0)
    transactionId: str | None = None
    at: datetime | None = None
    note: str | None = Field(default=None, max_length=200)


class PaymentOut(BaseModel):
    id: str
    amountMinor: int
    transactionId: str | None = None
    at: datetime
    note: str | None = None


class DebtIn(BaseModel):
    personId: str
    direction: Direction
    description: str = Field(min_length=1, max_length=120)
    amountMinor: int = Field(gt=0)
    # The purchase this is a share of (optional).
    transactionId: str | None = None
    at: datetime | None = None
    note: str | None = Field(default=None, max_length=500)


class DebtPatch(BaseModel):
    personId: str | None = None
    description: str | None = Field(default=None, min_length=1, max_length=120)
    amountMinor: int | None = Field(default=None, gt=0)
    note: str | None = Field(default=None, max_length=500)
    at: datetime | None = None


class DebtOut(BaseModel):
    id: str
    personId: str
    direction: str
    description: str
    amountMinor: int
    transactionId: str | None = None
    at: datetime
    note: str | None = None
    payments: list[PaymentOut]
    paidMinor: int
    remainingMinor: int
    settled: bool
    createdAt: datetime


def _debt(doc: dict) -> DebtOut:
    payments = [PaymentOut(**p) for p in doc.get("payments", [])]
    paid = sum(p.amountMinor for p in payments)
    remaining = max(doc["amountMinor"] - paid, 0)
    return DebtOut(
        id=doc["_id"], personId=doc["personId"], direction=doc["direction"], description=doc["description"],
        amountMinor=doc["amountMinor"], transactionId=doc.get("transactionId"), at=doc["at"], note=doc.get("note"),
        payments=payments, paidMinor=paid, remainingMinor=remaining, settled=remaining == 0, createdAt=doc["createdAt"],
    )


async def _mark_repayment(db, owner: str, tx_id: str | None, direction: str) -> None:
    """Money paid back to you isn't income: leave it out of the totals."""
    if tx_id and direction == "owedToMe":
        await db.transactions.update_one({"_id": tx_id, "ownerSub": owner, "direction": "in"}, {"$set": {"excluded": True}})


@router.get("", response_model=list[DebtOut])
async def list_debts(principal: CurrentPrincipal, request: Request) -> list[DebtOut]:
    cursor = request.app.state.db.debts.find({"ownerSub": principal.sub}).sort("at", -1)
    return [_debt(d) async for d in cursor]


@router.post("", response_model=DebtOut, status_code=status.HTTP_201_CREATED)
async def create_debt(data: DebtIn, principal: CurrentPrincipal, request: Request) -> DebtOut:
    db = request.app.state.db
    await _check_person(db, principal.sub, data.personId)
    await _check_transaction(db, principal.sub, data.transactionId)
    now = datetime.now(UTC)
    doc = {
        "_id": str(uuid.uuid4()), "ownerSub": principal.sub, **data.model_dump(), "description": data.description.strip(),
        "at": (data.at or now).astimezone(UTC), "payments": [], "createdAt": now,
    }
    await db.debts.insert_one(doc)
    return _debt(doc)


class SplitShare(BaseModel):
    personId: str
    amountMinor: int = Field(gt=0)


class SplitIn(BaseModel):
    """One purchase, shares owed by several people (or a share you owe several)."""
    transactionId: str
    direction: Direction = "owedToMe"
    description: str = Field(min_length=1, max_length=120)
    shares: list[SplitShare] = Field(min_length=1, max_length=30)


@router.post("/split", response_model=list[DebtOut], status_code=status.HTTP_201_CREATED)
async def split(data: SplitIn, principal: CurrentPrincipal, request: Request) -> list[DebtOut]:
    db = request.app.state.db
    tx = await db.transactions.find_one({"_id": data.transactionId, "ownerSub": principal.sub, "deletedAt": None})
    if tx is None:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, detail="Unknown transaction")
    for share in data.shares:
        await _check_person(db, principal.sub, share.personId)
    now = datetime.now(UTC)
    at = tx.get("occurredAt") or tx.get("receivedAt") or now
    docs = [{
        "_id": str(uuid.uuid4()), "ownerSub": principal.sub, "personId": s.personId, "direction": data.direction,
        "description": data.description.strip(), "amountMinor": s.amountMinor, "transactionId": data.transactionId,
        "at": at, "note": None, "payments": [], "createdAt": now,
    } for s in data.shares]
    await db.debts.insert_many(docs)
    return [_debt(d) for d in docs]


@router.patch("/{debt_id}", response_model=DebtOut)
async def update_debt(debt_id: str, patch: DebtPatch, principal: CurrentPrincipal, request: Request) -> DebtOut:
    db = request.app.state.db
    sent = patch.model_dump(exclude_unset=True)
    changes = {k: v for k, v in sent.items() if v is not None}
    unset = {"note": ""} if "note" in sent and sent["note"] is None else {}
    if not changes and not unset:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, detail="Nothing to change")
    if "personId" in changes:
        await _check_person(db, principal.sub, changes["personId"])
    if "at" in changes:
        changes["at"] = changes["at"].astimezone(UTC)
    update: dict = {"$set": changes} if changes else {}
    if unset:
        update["$unset"] = unset
    doc = await db.debts.find_one_and_update({"_id": debt_id, "ownerSub": principal.sub}, update, return_document=ReturnDocument.AFTER)
    if doc is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Debt not found")
    return _debt(doc)


@router.delete("/{debt_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_debt(debt_id: str, principal: CurrentPrincipal, request: Request) -> Response:
    result = await request.app.state.db.debts.delete_one({"_id": debt_id, "ownerSub": principal.sub})
    if result.deleted_count == 0:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Debt not found")
    return Response(status_code=status.HTTP_204_NO_CONTENT)


def _payment(data: PaymentIn, amount: int) -> dict:
    return {
        "id": str(uuid.uuid4()), "amountMinor": amount, "transactionId": data.transactionId,
        "at": (data.at or datetime.now(UTC)).astimezone(UTC), "note": data.note,
    }


@router.post("/{debt_id}/payments", response_model=DebtOut)
async def add_payment(debt_id: str, data: PaymentIn, principal: CurrentPrincipal, request: Request) -> DebtOut:
    db = request.app.state.db
    await _check_transaction(db, principal.sub, data.transactionId)
    doc = await db.debts.find_one_and_update(
        {"_id": debt_id, "ownerSub": principal.sub}, {"$push": {"payments": _payment(data, data.amountMinor)}},
        return_document=ReturnDocument.AFTER,
    )
    if doc is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Debt not found")
    await _mark_repayment(db, principal.sub, data.transactionId, doc["direction"])
    return _debt(doc)


@router.delete("/{debt_id}/payments/{payment_id}", response_model=DebtOut)
async def remove_payment(debt_id: str, payment_id: str, principal: CurrentPrincipal, request: Request) -> DebtOut:
    doc = await request.app.state.db.debts.find_one_and_update(
        {"_id": debt_id, "ownerSub": principal.sub}, {"$pull": {"payments": {"id": payment_id}}}, return_document=ReturnDocument.AFTER
    )
    if doc is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Debt not found")
    return _debt(doc)


class SettleIn(PaymentIn):
    direction: Direction


class SettleOut(BaseModel):
    debts: list[DebtOut]
    # What didn't fit in any open debt (paid more than owed).
    leftoverMinor: int


@people_router.post("/{person_id}/settle", response_model=SettleOut)
async def settle(person_id: str, data: SettleIn, principal: CurrentPrincipal, request: Request) -> SettleOut:
    """One payment from (or to) a person spread over their open debts, oldest first."""
    db = request.app.state.db
    await _check_person(db, principal.sub, person_id)
    await _check_transaction(db, principal.sub, data.transactionId)
    left = data.amountMinor
    touched = []
    cursor = db.debts.find({"ownerSub": principal.sub, "personId": person_id, "direction": data.direction}).sort("at", 1)
    async for doc in cursor:
        if left <= 0:
            break
        remaining = _debt(doc).remainingMinor
        if remaining <= 0:
            continue
        take = min(left, remaining)
        updated = await db.debts.find_one_and_update(
            {"_id": doc["_id"]}, {"$push": {"payments": _payment(data, take)}}, return_document=ReturnDocument.AFTER
        )
        touched.append(_debt(updated))
        left -= take
    if touched:
        await _mark_repayment(db, principal.sub, data.transactionId, data.direction)
    return SettleOut(debts=touched, leftoverMinor=left)
