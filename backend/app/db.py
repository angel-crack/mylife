"""MongoDB connection and indexes (PyMongo's native async client)."""

import asyncio
import logging

from pymongo import ASCENDING, DESCENDING, AsyncMongoClient
from pymongo.asynchronous.database import AsyncDatabase
from pymongo.errors import PyMongoError

log = logging.getLogger(__name__)


async def connect(uri: str, db_name: str, attempts: int = 10) -> tuple[AsyncMongoClient, AsyncDatabase]:
    """Connects and pings, retrying for a few seconds (containers may start in any order)."""
    client: AsyncMongoClient = AsyncMongoClient(uri, serverSelectionTimeoutMS=3000, tz_aware=True)
    for attempt in range(1, attempts + 1):
        try:
            await client[db_name].command("ping")
            break
        except PyMongoError as exc:
            if attempt == attempts:
                raise
            log.warning("MongoDB not ready (%s), retrying %d/%d", exc.__class__.__name__, attempt, attempts)
            await asyncio.sleep(1.5)
    return client, client[db_name]


async def ensure_indexes(db: AsyncDatabase) -> None:
    """Idempotent: safe to run on every start (the API runs 2 processes)."""
    # The same message sent twice (Shortcut retried, automation fired twice) is stored once.
    await db.transactions.create_index([("ownerSub", ASCENDING), ("bodyHash", ASCENDING)], unique=True, name="owner_body_unique")
    await db.transactions.create_index([("ownerSub", ASCENDING), ("occurredAt", DESCENDING)], name="owner_occurred")
    await db.categories.create_index([("ownerSub", ASCENDING), ("nameKey", ASCENDING)], unique=True, name="owner_name_unique")
    await db.rules.create_index([("ownerSub", ASCENDING), ("priority", ASCENDING)], name="owner_priority")
    await db.walletAdjustments.create_index([("ownerSub", ASCENDING), ("walletId", ASCENDING), ("at", DESCENDING)], name="owner_wallet_at")
    await db.debts.create_index([("ownerSub", ASCENDING), ("personId", ASCENDING), ("at", ASCENDING)], name="owner_person_at")
    # Reading sessions from the e-reader: the reader's id makes retried uploads harmless.
    await db.readingSessions.create_index([("ownerSub", ASCENDING), ("id", ASCENDING)], unique=True, name="owner_id_unique")
    await db.readingSessions.create_index([("ownerSub", ASCENDING), ("start", ASCENDING)], name="owner_start")
    # The chat is kept 90 days.
    await db.chatMessages.create_index([("ownerSub", ASCENDING), ("createdAt", DESCENDING)], name="owner_created")
    await db.chatMessages.create_index([("createdAt", ASCENDING)], expireAfterSeconds=90 * 86_400, name="created_ttl")
    await db.habits.create_index([("ownerSub", ASCENDING), ("id", ASCENDING)], unique=True, name="owner_id_unique")
