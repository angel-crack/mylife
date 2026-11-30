"""One-off import of past bank notifications for one owner.

Input is JSON Lines on stdin, one message per line:
    {"body": "...", "receivedAt": "2026-11-29T23:05:00Z", "sender": "87400", "source": "sms"}

Runs inside the API container (no Auth0 token needed), using the same parsing,
verification-code filter and dedupe as POST /v1/transactions/ingest:
    docker compose exec -T mylife-api python -m app.import_messages --owner-sub 'auth0|…' < messages.jsonl

Prints only counts (never message text). Safe to run twice: duplicates are skipped.
"""

import argparse
import asyncio
import json
import sys
from collections import Counter
from datetime import datetime

from .config import get_settings
from .db import connect, ensure_indexes
from .ingest import store_message


async def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--owner-sub", required=True, help="Auth0 user id the transactions belong to")
    ap.add_argument("--dry-run", action="store_true", help="read and validate input only")
    args = ap.parse_args()

    settings = get_settings()
    if settings.allowlist_enabled and args.owner_sub not in settings.allowed_sub_set:
        sys.exit("owner-sub is not in ALLOWED_SUBS; refusing to import for someone else")

    messages = [json.loads(line) for line in sys.stdin if line.strip()]
    print(f"read {len(messages)} messages")
    if args.dry_run:
        return

    client, db = await connect(settings.mongo_uri, settings.mongo_db)
    await ensure_indexes(db)
    counts: Counter[str] = Counter()
    parsers: Counter[str] = Counter()
    try:
        for m in messages:
            received = datetime.fromisoformat(m["receivedAt"].replace("Z", "+00:00")) if m.get("receivedAt") else None
            outcome, doc, reason = await store_message(
                db,
                args.owner_sub,
                source=m.get("source", "sms"),
                body=m["body"],
                sender=m.get("sender"),
                received_at=received,
                settings=settings,
            )
            counts[f"ignored ({reason})" if outcome == "ignored" else outcome] += 1
            if outcome == "created" and doc is not None:
                parsers[doc.get("parser") or "unparsed (needs review)"] += 1
    finally:
        await client.close()
    print("result:", dict(counts))
    print("new by parser:", dict(parsers))


if __name__ == "__main__":
    asyncio.run(main())
