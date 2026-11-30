"""Re-read stored unrecognized messages with the current parsers (run after adding one).

    docker compose exec -T mylife-api python -m app.reparse [--dry-run]

Only touches transactions with parsed=false: fills in what the parser finds and
applies the owner's rules; hides ones now known not to be transactions (ads),
unless an amount was typed for them. Prints counts only.
"""

import argparse
import asyncio
from collections import Counter
from datetime import UTC, datetime

from .config import get_settings
from .db import connect
from .parsers import ignore_reason, parse
from .rules import categorize


def parsed_fields(parsed, received_at) -> dict:
    return {
        "parsed": True,
        "parser": parsed.parser,
        "institution": parsed.institution,
        "kind": parsed.kind,
        "direction": parsed.direction,
        "amountMinor": parsed.amount_minor,
        "currency": parsed.currency,
        "merchant": parsed.merchant,
        "instrumentType": parsed.instrument_type,
        "instrumentLast4": parsed.instrument_last4,
        "counterpartyAccount": parsed.counterparty_account,
        "occurredAt": (parsed.occurred_at or received_at).astimezone(UTC),
        "needsAmount": parsed.amount_minor is None,
    }


async def reparse(db, settings, dry_run: bool = False) -> Counter:
    counts: Counter[str] = Counter()
    async for tx in db.transactions.find({"parsed": False, "deletedAt": None}):
        parsed = parse(tx["body"], timezone=settings.default_timezone, currency=settings.default_currency)
        if parsed is None:
            reason = ignore_reason(tx["body"])
            if reason and tx.get("amountMinor") is None:
                # Now known not to be a transaction (e.g. an ad): hide it like a delete (restorable).
                counts[f"hidden ({reason})"] += 1
                if not dry_run:
                    await db.transactions.update_one({"_id": tx["_id"]}, {"$set": {"deletedAt": datetime.now(UTC), "ignoredReason": reason}})
            else:
                counts["still unrecognized"] += 1
            continue
        counts[parsed.parser] += 1
        if dry_run:
            continue
        fields = parsed_fields(parsed, tx["receivedAt"])
        if tx.get("amountMinor") is not None:  # an amount typed by hand wins
            fields.pop("amountMinor"), fields.pop("needsAmount")
        if tx.get("categorySource") != "manual":
            fields.update(await categorize(db, tx["ownerSub"], {**tx, **fields}))
        await db.transactions.update_one({"_id": tx["_id"]}, {"$set": fields})
    return counts


async def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()
    settings = get_settings()
    client, db = await connect(settings.mongo_uri, settings.mongo_db)
    try:
        print(("would update: " if args.dry_run else "updated: ") + str(dict(await reparse(db, settings, args.dry_run))))
    finally:
        await client.close()


if __name__ == "__main__":
    asyncio.run(main())
