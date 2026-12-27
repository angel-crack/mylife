"""Transactions reported from bank notifications (iOS Shortcut → App Intent → here)."""

import uuid
from datetime import UTC, datetime, timedelta
from typing import Annotated, Literal

from fastapi import APIRouter, Depends, HTTPException, Query, Request, Response, status
from pydantic import BaseModel, Field
from pymongo import ReturnDocument

from ..auth import CurrentPrincipal
from ..config import Settings, get_settings
from .. import duplicates
from ..ingest import store_message
from ..rules import categorize
from ..rules import conditions_match
from .rules import Condition
from .wallets import check_wallet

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
    # Only for entries made by hand (cash): what it was.
    description: str | None = Field(default=None, min_length=1, max_length=120)
    # Pays this fixed expense (null unlinks).
    fixedExpenseId: str | None = None
    # Paid with what this project saved (null unlinks). It can't also pay a fixed expense.
    projectId: str | None = None
    # Put in this wallet by hand (null: back to matching by sources).
    walletId: str | None = None
    # Money moved to (or, for money in, from) another of your wallets: a card
    # payment, an ATM withdrawal into cash. Null unlinks. Not spending.
    transferWalletId: str | None = None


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
    # The fixed expense this transaction pays (set by a rule or by hand).
    fixedExpenseId: str | None = None
    # The project it was paid from (or, for money back, returned to).
    projectId: str | None = None
    # Wallet chosen by hand (otherwise the app matches it by the wallets' sources).
    walletId: str | None = None
    # The other wallet when this moves money between your own wallets.
    transferWalletId: str | None = None
    # Possible duplicates share a dupGroup while dupStatus is "suspected".
    dupGroup: str | None = None
    dupStatus: str | None = None
    mergedInto: str | None = None
    deletedAt: datetime | None = None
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
    # "restored" (a deleted message that arrived again) answers like a new one.
    return IngestOut(duplicate=outcome == "duplicate", transaction=_out(doc))


@router.get("", response_model=list[TransactionOut])
async def list_transactions(
    principal: CurrentPrincipal,
    request: Request,
    from_: Annotated[datetime | None, Query(alias="from")] = None,
    to: datetime | None = None,
    inProject: bool = False,
    limit: Annotated[int, Query(ge=1, le=5000)] = 200,
) -> list[TransactionOut]:
    query: dict = {"ownerSub": principal.sub, **duplicates.ACTIVE}
    if from_ or to:
        # Unparsed messages have no occurredAt: fall back to when they arrived.
        rng = {k: v for k, v in (("$gte", from_), ("$lt", to)) if v is not None}
        query["$or"] = [{"occurredAt": rng}, {"occurredAt": None, "receivedAt": rng}]
    if inProject:
        query["projectId"] = {"$type": "string"}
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
    query: dict = {"ownerSub": principal.sub, **duplicates.ACTIVE}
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
    result = await db.transactions.update_many({"_id": {"$in": data.ids}, "ownerSub": principal.sub, **duplicates.ACTIVE}, update)
    return BulkOut(updated=result.modified_count)


class ManualIn(BaseModel):
    """A movement entered by hand (cash, or anything without a bank message)."""
    amountMinor: int = Field(gt=0)
    direction: Literal["out", "in"] = "out"
    description: str = Field(min_length=1, max_length=120)
    occurredAt: datetime | None = None
    categoryId: str | None = None
    note: str | None = Field(default=None, max_length=1000)
    currency: str | None = Field(default=None, min_length=3, max_length=3)
    # Which cash wallet it came out of / went into.
    walletId: str | None = None


def _manual_kind(direction: str) -> str:
    return "income" if direction == "in" else "purchase"


async def _is_manual(db, owner_sub: str, tx_id: str) -> bool:
    return await db.transactions.count_documents({"_id": tx_id, "ownerSub": owner_sub, "source": "manual"}, limit=1) > 0


@router.post("", response_model=TransactionOut, status_code=status.HTTP_201_CREATED)
async def create_manual(
    data: ManualIn, principal: CurrentPrincipal, request: Request, settings: Annotated[Settings, Depends(get_settings)]
) -> TransactionOut:
    db = request.app.state.db
    now = datetime.now(UTC)
    tx_id = str(uuid.uuid4())
    description = data.description.strip()
    doc: dict = {
        "_id": tx_id,
        "ownerSub": principal.sub,
        "source": "manual",
        "sender": None,
        "body": description,
        "bodyHash": f"manual:{tx_id}",  # never collides with a message
        "receivedAt": now,
        "parsed": True,
        "parser": "manual",
        "institution": "Cash",
        "kind": _manual_kind(data.direction),
        "direction": data.direction,
        "amountMinor": data.amountMinor,
        "currency": (data.currency or settings.default_currency).upper(),
        "merchant": description,
        "instrumentType": "cash",
        "occurredAt": (data.occurredAt or now).astimezone(UTC),
        "needsAmount": False,
        "excluded": False,
        "note": data.note,
        "createdAt": now,
    }
    await check_wallet(request, principal.sub, data.walletId)
    if data.walletId:
        doc["walletId"] = data.walletId
    if data.categoryId:
        if await db.categories.count_documents({"_id": data.categoryId, "ownerSub": principal.sub}, limit=1) == 0:
            raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, detail="Unknown category")
        doc.update(categoryId=data.categoryId, categorySource="manual")
    else:
        doc.update(await categorize(db, principal.sub, doc))
    await db.transactions.insert_one(doc)
    return _out(doc)


class DuplicateGroup(BaseModel):
    group: str
    transactions: list[TransactionOut]


@router.get("/deleted", response_model=list[TransactionOut])
async def recently_deleted(
    principal: CurrentPrincipal, request: Request, days: Annotated[int, Query(ge=1, le=365)] = 30
) -> list[TransactionOut]:
    """Deleted by you in the last `days` (not merged duplicates or hidden ads), newest first."""
    since = datetime.now(UTC) - timedelta(days=days)
    cursor = request.app.state.db.transactions.find({
        "ownerSub": principal.sub, "deletedAt": {"$gte": since}, "mergedInto": None, "ignoredReason": None,
    }).sort("deletedAt", -1)
    return [_out(d) async for d in cursor]


@router.get("/duplicates", response_model=list[DuplicateGroup])
async def list_duplicates(principal: CurrentPrincipal, request: Request) -> list[DuplicateGroup]:
    cursor = request.app.state.db.transactions.find(
        {"ownerSub": principal.sub, "dupStatus": "suspected", **duplicates.ACTIVE}
    ).sort("receivedAt", -1)
    groups: dict[str, list[TransactionOut]] = {}
    async for d in cursor:
        groups.setdefault(d["dupGroup"], []).append(_out(d))
    return [DuplicateGroup(group=g, transactions=sorted(txs, key=lambda t: t.receivedAt)) for g, txs in groups.items() if len(txs) > 1]


class ScanOut(BaseModel):
    groups: int


@router.post("/duplicates/scan", response_model=ScanOut)
async def scan_duplicates(principal: CurrentPrincipal, request: Request, settings: Annotated[Settings, Depends(get_settings)]) -> ScanOut:
    """Looks for possible duplicates among what's already stored (e.g. imported months)."""
    return ScanOut(groups=await duplicates.scan(request.app.state.db, principal.sub, settings.duplicate_suspect_seconds))


class ResolveIn(BaseModel):
    # The one to keep (others are merged into it), or null for "not duplicates".
    keepId: str | None


class ResolveOut(BaseModel):
    removed: int


@router.post("/duplicates/{group}/resolve", response_model=ResolveOut)
async def resolve_duplicates(group: str, data: ResolveIn, principal: CurrentPrincipal, request: Request) -> ResolveOut:
    try:
        removed = await duplicates.resolve(request.app.state.db, principal.sub, group, data.keepId)
    except ValueError as exc:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, detail=str(exc)) from None
    return ResolveOut(removed=removed)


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
    if "fixedExpenseId" in changes:
        fixed_id = changes.pop("fixedExpenseId")
        if fixed_id is None:
            update.setdefault("$unset", {})["fixedExpenseId"] = ""
        else:
            if await db.fixedExpenses.count_documents({"_id": fixed_id, "ownerSub": principal.sub}, limit=1) == 0:
                raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, detail="Unknown fixed expense")
            update["$set"]["fixedExpenseId"] = fixed_id
            if not changes.get("projectId"):
                changes["projectId"] = None
    if "projectId" in changes:
        project_id = changes.pop("projectId")
        if project_id is None:
            update.setdefault("$unset", {})["projectId"] = ""
        else:
            if await db.projects.count_documents({"_id": project_id, "ownerSub": principal.sub}, limit=1) == 0:
                raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, detail="Unknown project")
            update["$set"].pop("fixedExpenseId", None)
            update["$set"]["projectId"] = project_id
            update.setdefault("$unset", {})["fixedExpenseId"] = ""
    if "walletId" in changes:
        wallet_id = changes.pop("walletId")
        if wallet_id is None:
            update.setdefault("$unset", {})["walletId"] = ""
        else:
            await check_wallet(request, principal.sub, wallet_id)
            update["$set"]["walletId"] = wallet_id
    if "transferWalletId" in changes:
        target = changes.pop("transferWalletId")
        if target is None:
            update.setdefault("$unset", {})["transferWalletId"] = ""
            update["$set"].setdefault("excluded", False)
        else:
            await check_wallet(request, principal.sub, target)
            # Moving your own money isn't spending (the card purchases already were).
            update["$set"].update(transferWalletId=target, excluded=True)
    for key in ("amountMinor", "direction", "occurredAt"):
        if changes.get(key) is None:
            changes.pop(key, None)  # these can be set, not cleared
    if "amountMinor" in changes:
        update["$set"]["needsAmount"] = False
    if "occurredAt" in changes:
        changes["occurredAt"] = changes["occurredAt"].astimezone(UTC)
    if "direction" in changes:
        changes["kind"] = _manual_kind(changes["direction"]) if await _is_manual(db, principal.sub, transaction_id) else None
        if changes["kind"] is None:
            changes.pop("kind")
    if (description := changes.pop("description", None)) is not None:
        if not await _is_manual(db, principal.sub, transaction_id):
            raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, detail="Only entries made by hand have a description; use merchantAlias")
        changes.update(merchant=description.strip(), body=description.strip())
    update["$set"].update(changes)
    doc = await db.transactions.find_one_and_update(
        {"_id": transaction_id, "ownerSub": principal.sub, **duplicates.ACTIVE}, update, return_document=ReturnDocument.AFTER
    )
    if doc is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Transaction not found")
    return _out(doc)


@router.delete("/{transaction_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_transaction(transaction_id: str, principal: CurrentPrincipal, request: Request) -> Response:
    """Hides it (restorable with POST /{id}/restore); the same message can't come back."""
    db = request.app.state.db
    now = datetime.now(UTC)
    doc = await db.transactions.find_one_and_update(
        {"_id": transaction_id, "ownerSub": principal.sub, **duplicates.ACTIVE},
        {"$set": {"deletedAt": now, "updatedAt": now}, "$unset": {"dupStatus": ""}},
    )
    if doc is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Transaction not found")
    await duplicates._settle_group(db, principal.sub, doc.get("dupGroup"))
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.post("/{transaction_id}/restore", response_model=TransactionOut)
async def restore_transaction(transaction_id: str, principal: CurrentPrincipal, request: Request) -> TransactionOut:
    doc = await duplicates.restore(request.app.state.db, principal.sub, transaction_id)
    if doc is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Nothing to restore")
    return _out(doc)


class MergeIn(BaseModel):
    intoId: str


class MergeOut(BaseModel):
    kept: TransactionOut
    removed: TransactionOut


@router.post("/{transaction_id}/merge", response_model=MergeOut)
async def merge_transaction(transaction_id: str, data: MergeIn, principal: CurrentPrincipal, request: Request) -> MergeOut:
    """Drag-and-drop: `transaction_id` disappears into `intoId` (undo with /restore)."""
    result = await duplicates.merge(request.app.state.db, principal.sub, transaction_id, data.intoId)
    if result is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Both transactions must exist and be different")
    kept, removed = result
    return MergeOut(kept=_out(kept), removed=_out(removed))
