"""Storing one bank notification: parse, refuse codes, dedupe, insert.

Shared by POST /v1/transactions/ingest and the one-off importer
(python -m app.import_messages), so both behave exactly the same.
"""

import hashlib
import uuid
from datetime import UTC, datetime, timedelta
from typing import Literal

from pymongo.asynchronous.database import AsyncDatabase
from pymongo.errors import DuplicateKeyError

from .config import Settings
from .parsers import ignore_reason, normalize, parse
from .duplicates import flag_suspected
from .rules import categorize

# An SMS and an email for the same charge arrive minutes apart with different wording.
DUPLICATE_WINDOW = timedelta(minutes=10)

Outcome = Literal["created", "duplicate", "ignored"]


def body_hash(body: str) -> str:
    return hashlib.sha256(normalize(body).lower().encode()).hexdigest()


async def store_message(
    db: AsyncDatabase,
    owner_sub: str,
    *,
    source: str,
    body: str,
    sender: str | None,
    received_at: datetime | None,
    settings: Settings,
) -> tuple[Outcome, dict | None, str | None]:
    """Returns (outcome, stored document, reason it was ignored)."""
    now = datetime.now(UTC)
    parsed = parse(body, timezone=settings.default_timezone, currency=settings.default_currency)
    if parsed is None and (reason := ignore_reason(body)):
        return "ignored", None, reason

    h = body_hash(body)
    existing = await db.transactions.find_one({"ownerSub": owner_sub, "bodyHash": h})
    if existing is None and parsed is not None and parsed.amount_minor is not None and parsed.occurred_at is not None:
        # Same charge reported through another channel (SMS + email, or a bank that
        # notifies from two numbers). The same sender twice with different text is
        # two real charges (two coffees in ten minutes), so it never counts.
        query: dict = {
            "ownerSub": owner_sub,
            "$or": [{"sender": {"$ne": sender}}, {"source": {"$ne": source}}],
            "parsed": True,
            "amountMinor": parsed.amount_minor,
            "direction": parsed.direction,
            "occurredAt": {"$gte": parsed.occurred_at - DUPLICATE_WINDOW, "$lte": parsed.occurred_at + DUPLICATE_WINDOW},
        }
        if parsed.instrument_last4:
            query["instrumentLast4"] = parsed.instrument_last4
        existing = await db.transactions.find_one(query)
    if existing is not None:
        return "duplicate", existing, None

    doc: dict = {
        "_id": str(uuid.uuid4()),
        "ownerSub": owner_sub,
        "source": source,
        "sender": sender,
        "body": body,
        "bodyHash": h,
        "receivedAt": received_at or now,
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
            occurredAt=(parsed.occurred_at or received_at or now).astimezone(UTC),
        )
        # A message without an amount (international transfer) needs one entered by hand.
        doc["needsAmount"] = parsed.amount_minor is None
    doc.update(await categorize(db, owner_sub, doc))
    try:
        await db.transactions.insert_one(doc)
    except DuplicateKeyError:
        # Two identical requests raced: return the stored one.
        return "duplicate", await db.transactions.find_one({"ownerSub": owner_sub, "bodyHash": h}), None
    await flag_suspected(db, doc, settings.duplicate_suspect_seconds)
    return "created", doc, None
