"""Possible duplicates, merging and soft deletion.

Banks sometimes send the same notification twice with slightly different text,
so the exact-text check doesn't catch it. Two transactions with the same amount
from the same sender (or the same bank, when the sender is unknown) that arrive
within DUPLICATE_SUSPECT_SECONDS are put in one group marked "suspected"; the
owner decides in the app: keep one (the others are merged into it) or "not
duplicates".

Nothing is hard-deleted: a removed transaction gets `deletedAt` (and
`mergedInto` when merged), disappears from lists and totals, can be restored,
and still blocks the same message from being stored again.
"""

import uuid
from datetime import UTC, datetime, timedelta

from pymongo.asynchronous.database import AsyncDatabase

ACTIVE = {"deletedAt": None}


def _same_issuer(doc: dict) -> dict:
    if doc.get("sender"):
        return {"sender": doc["sender"]}
    if doc.get("institution"):
        return {"institution": doc["institution"]}
    return {"_id": None}  # nothing to compare on: matches nothing


async def flag_suspected(db: AsyncDatabase, doc: dict, window_seconds: int) -> list[str]:
    """Called right after `doc` is stored. Returns the ids now grouped with it."""
    if doc.get("amountMinor") is None or doc.get("source") == "manual":
        return []
    received: datetime = doc["receivedAt"]
    window = timedelta(seconds=window_seconds)
    query = {
        "ownerSub": doc["ownerSub"],
        "_id": {"$ne": doc["_id"]},
        "amountMinor": doc["amountMinor"],
        "source": {"$ne": "manual"},
        "receivedAt": {"$gte": received - window, "$lte": received + window},
        **_same_issuer(doc),
        **ACTIVE,
    }
    matches = [m async for m in db.transactions.find(query)]
    if not matches:
        return []
    group = next((m["dupGroup"] for m in matches if m.get("dupGroup")), None) or str(uuid.uuid4())
    ids = [doc["_id"], *(m["_id"] for m in matches)]
    await db.transactions.update_many(
        {"_id": {"$in": ids}, "ownerSub": doc["ownerSub"]},
        {"$set": {"dupGroup": group, "dupStatus": "suspected"}},
    )
    doc.update(dupGroup=group, dupStatus="suspected")
    return ids


async def scan(db: AsyncDatabase, owner_sub: str, window_seconds: int) -> int:
    """Flags suspected duplicates among stored transactions (dismissed ones stay dismissed).
    Returns how many groups exist afterwards."""
    query = {"ownerSub": owner_sub, "amountMinor": {"$ne": None}, "source": {"$ne": "manual"}, "dupDismissed": {"$ne": True}, **ACTIVE}
    txs = [d async for d in db.transactions.find(query).sort("receivedAt", 1)]
    for i, a in enumerate(txs):
        for b in txs[i + 1:]:
            if (b["receivedAt"] - a["receivedAt"]).total_seconds() > window_seconds:
                break
            if a["amountMinor"] == b["amountMinor"] and _same_issuer(a) == _same_issuer(b) and _same_issuer(a) != {"_id": None}:
                group = a.get("dupGroup") or b.get("dupGroup") or str(uuid.uuid4())
                a["dupGroup"] = b["dupGroup"] = group
                await db.transactions.update_many(
                    {"_id": {"$in": [a["_id"], b["_id"]]}, "ownerSub": owner_sub},
                    {"$set": {"dupGroup": group, "dupStatus": "suspected"}},
                )
    return len(await db.transactions.distinct("dupGroup", {"ownerSub": owner_sub, "dupStatus": "suspected", **ACTIVE}))


async def merge(db: AsyncDatabase, owner_sub: str, remove_id: str, keep_id: str) -> tuple[dict, dict] | None:
    """Removes `remove_id` in favor of `keep_id`. The kept one inherits category,
    note and alias it didn't have. Returns (kept, removed) or None if either is missing."""
    if remove_id == keep_id:
        return None
    keep = await db.transactions.find_one({"_id": keep_id, "ownerSub": owner_sub, **ACTIVE})
    remove = await db.transactions.find_one({"_id": remove_id, "ownerSub": owner_sub, **ACTIVE})
    if keep is None or remove is None:
        return None
    now = datetime.now(UTC)
    inherit = {}
    for key in ("categoryId", "categorySource", "ruleId", "note", "merchantAlias", "projectId"):
        if keep.get(key) is None and remove.get(key) is not None:
            inherit[key] = remove[key]
    await db.transactions.update_one(
        {"_id": remove_id}, {"$set": {"deletedAt": now, "mergedInto": keep_id, "updatedAt": now}, "$unset": {"dupStatus": ""}}
    )
    await db.transactions.update_one({"_id": keep_id}, {"$set": {**inherit, "updatedAt": now}})
    await _settle_group(db, owner_sub, keep.get("dupGroup"))
    return await db.transactions.find_one({"_id": keep_id}), await db.transactions.find_one({"_id": remove_id})


async def resolve(db: AsyncDatabase, owner_sub: str, group: str, keep_id: str | None) -> int:
    """keep_id: merge every other member into it. None: "not duplicates" (keeps all,
    never flagged again by a scan). Returns how many were removed."""
    members = [d async for d in db.transactions.find({"ownerSub": owner_sub, "dupGroup": group, **ACTIVE})]
    if not members:
        return 0
    if keep_id is None:
        await db.transactions.update_many(
            {"ownerSub": owner_sub, "dupGroup": group},
            {"$unset": {"dupGroup": "", "dupStatus": ""}, "$set": {"dupDismissed": True}},
        )
        return 0
    if keep_id not in {m["_id"] for m in members}:
        raise ValueError("keep_id is not in this group")
    removed = 0
    for m in members:
        if m["_id"] != keep_id and await merge(db, owner_sub, m["_id"], keep_id):
            removed += 1
    await db.transactions.update_many({"ownerSub": owner_sub, "dupGroup": group}, {"$unset": {"dupGroup": "", "dupStatus": ""}})
    return removed


async def restore(db: AsyncDatabase, owner_sub: str, tx_id: str) -> dict | None:
    """Undo a delete or merge."""
    doc = await db.transactions.find_one_and_update(
        {"_id": tx_id, "ownerSub": owner_sub, "deletedAt": {"$ne": None}},
        {"$unset": {"deletedAt": "", "mergedInto": ""}, "$set": {"updatedAt": datetime.now(UTC)}},
        return_document=True,
    )
    return doc


async def _settle_group(db: AsyncDatabase, owner_sub: str, group: str | None) -> None:
    """A group with a single active member left isn't a duplicate group anymore."""
    if not group:
        return
    active = await db.transactions.count_documents({"ownerSub": owner_sub, "dupGroup": group, **ACTIVE})
    if active <= 1:
        await db.transactions.update_many({"ownerSub": owner_sub, "dupGroup": group}, {"$unset": {"dupGroup": "", "dupStatus": ""}})
