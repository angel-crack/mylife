"""Wallets: where money lives (a bank, a card, cash).

A bank wallet lists its sources — the bank the parser detects, a card/account
ending, or the number that sends the SMS — and a transaction belongs to the
first wallet whose sources match it. A transaction can also be put in a
wallet by hand (`walletId` on the transaction wins over sources). Entries made
by hand go to a cash wallet.

Which wallet a transaction is in is worked out by the app from these sources;
the server stores the wallets and explicit `walletId`s.
"""

import uuid
from datetime import UTC, datetime
from typing import Literal

from fastapi import APIRouter, HTTPException, Request, Response, status
from pydantic import BaseModel, Field

from ..auth import CurrentPrincipal

router = APIRouter(prefix="/v1/wallets", tags=["wallets"])

SourceField = Literal["institution", "instrumentLast4", "sender"]


class WalletSource(BaseModel):
    field: SourceField
    value: str = Field(min_length=1, max_length=80)


class WalletIn(BaseModel):
    name: str = Field(min_length=1, max_length=40)
    kind: Literal["bank", "cash"] = "bank"
    icon: str = Field(default="building.columns.fill", max_length=60)
    color: str = Field(default="blue", max_length=20)
    sources: list[WalletSource] = Field(default_factory=list, max_length=20)


class WalletPatch(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=40)
    kind: Literal["bank", "cash"] | None = None
    icon: str | None = Field(default=None, max_length=60)
    color: str | None = Field(default=None, max_length=20)
    sources: list[WalletSource] | None = Field(default=None, max_length=20)


class WalletOut(BaseModel):
    id: str
    name: str
    kind: str
    icon: str
    color: str
    sources: list[WalletSource]
    createdAt: datetime


def _out(doc: dict) -> WalletOut:
    return WalletOut(id=doc["_id"], **{k: doc[k] for k in ("name", "kind", "icon", "color", "sources", "createdAt")})


@router.get("", response_model=list[WalletOut])
async def list_wallets(principal: CurrentPrincipal, request: Request) -> list[WalletOut]:
    cursor = request.app.state.db.wallets.find({"ownerSub": principal.sub}).sort([("kind", 1), ("createdAt", 1)])
    return [_out(d) async for d in cursor]


@router.post("", response_model=WalletOut, status_code=status.HTTP_201_CREATED)
async def create_wallet(data: WalletIn, principal: CurrentPrincipal, request: Request) -> WalletOut:
    now = datetime.now(UTC)
    doc = {"_id": str(uuid.uuid4()), "ownerSub": principal.sub, **data.model_dump(), "name": data.name.strip(), "createdAt": now, "updatedAt": now}
    await request.app.state.db.wallets.insert_one(doc)
    return _out(doc)


@router.patch("/{wallet_id}", response_model=WalletOut)
async def update_wallet(wallet_id: str, patch: WalletPatch, principal: CurrentPrincipal, request: Request) -> WalletOut:
    changes = patch.model_dump(exclude_unset=True, exclude_none=True)
    if not changes:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, detail="Nothing to change")
    doc = await request.app.state.db.wallets.find_one_and_update(
        {"_id": wallet_id, "ownerSub": principal.sub}, {"$set": {**changes, "updatedAt": datetime.now(UTC)}}, return_document=True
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
    return Response(status_code=status.HTTP_204_NO_CONTENT)


async def check_wallet(request: Request, owner_sub: str, wallet_id: str | None) -> None:
    if wallet_id and await request.app.state.db.wallets.count_documents({"_id": wallet_id, "ownerSub": owner_sub}, limit=1) == 0:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, detail="Unknown wallet")
