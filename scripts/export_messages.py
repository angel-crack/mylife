#!/usr/bin/env python3 -I
"""Export past SMS/iMessages from one sender out of the Mac's Messages database.

Messages synced through iCloud live in ~/Library/Messages/chat.db (needs Full Disk
Access for the app running this). Output is JSON Lines for backend/app/import_messages.py.

    # which senders look like banks (counts only, Nov 2026)
    scripts/export_messages.py --list-senders --since 2026-11-01 --until 2026-11-30
    # export one sender
    scripts/export_messages.py --sender 87400 --since 2026-11-01 --until 2026-11-30 > nov.jsonl

The database is opened read-only. Nothing is sent anywhere by this script.
"""

import argparse
import json
import sqlite3
import sys
from datetime import UTC, datetime, timedelta
from pathlib import Path
from zoneinfo import ZoneInfo

DB = Path.home() / "Library/Messages/chat.db"
APPLE_EPOCH = datetime(2001, 1, 1, tzinfo=UTC)
BANK_WORDS = ("bancolombia", "occidente", "compraste", "pagaste", "transferiste", "compra", "recibiste")


def apple_ns(dt: datetime) -> int:
    return int((dt - APPLE_EPOCH).total_seconds() * 1_000_000_000)


def from_apple(value: int) -> datetime:
    # Newer databases store nanoseconds, very old ones seconds.
    seconds = value / 1_000_000_000 if value > 10_000_000_000 else value
    return APPLE_EPOCH + timedelta(seconds=seconds)


def text_from_attributed_body(blob: bytes | None) -> str | None:
    """Recent macOS keeps the text only inside `attributedBody` (an NSAttributedString typedstream)."""
    if not blob:
        return None
    i = blob.find(b"NSString")
    if i == -1:
        return None
    i += len(b"NSString") + 5  # class info bytes, then the length
    length = blob[i]
    i += 1
    if length == 0x81:  # 2-byte little-endian length
        length = int.from_bytes(blob[i : i + 2], "little")
        i += 2
    elif length == 0x82:  # 4-byte length
        length = int.from_bytes(blob[i : i + 4], "little")
        i += 4
    return blob[i : i + length].decode("utf-8", errors="replace")


def rows(con: sqlite3.Connection, since: datetime, until: datetime, sender: str | None):
    sql = """
        SELECT m.text, m.attributedBody, m.date, h.id
        FROM message m JOIN handle h ON h.ROWID = m.handle_id
        WHERE m.is_from_me = 0 AND m.date >= ? AND m.date < ?
    """
    params: list = [apple_ns(since), apple_ns(until)]
    if sender:
        sql += " AND h.id = ?"
        params.append(sender)
    sql += " ORDER BY m.date"
    for text, attributed, date, handle in con.execute(sql, params):
        body = text or text_from_attributed_body(attributed)
        if body and body.strip():
            yield body.strip(), from_apple(date), handle


def main() -> None:
    ap = argparse.ArgumentParser(description="Export bank notifications from Messages")
    ap.add_argument("--since", required=True, help="first day, YYYY-MM-DD (local time)")
    ap.add_argument("--until", required=True, help="last day, inclusive, YYYY-MM-DD (local time)")
    ap.add_argument("--sender", help="handle exactly as Messages stores it, e.g. 87400 or +57…")
    ap.add_argument("--list-senders", action="store_true", help="show senders whose messages look like bank notifications")
    ap.add_argument("--tz", default="America/Bogota")
    args = ap.parse_args()

    tz = ZoneInfo(args.tz)
    since = datetime.fromisoformat(args.since).replace(tzinfo=tz)
    until = datetime.fromisoformat(args.until).replace(tzinfo=tz) + timedelta(days=1)

    try:
        con = sqlite3.connect(f"file:{DB}?mode=ro", uri=True)
        con.execute("SELECT 1 FROM message LIMIT 1")
    except sqlite3.Error as e:
        sys.exit(f"Can't open {DB} ({e}). Give Full Disk Access to the app running this script.")

    if args.list_senders:
        counts: dict[str, list[int]] = {}
        for body, _, handle in rows(con, since, until, None):
            looks_bank = any(w in body.lower() for w in BANK_WORDS)
            c = counts.setdefault(handle, [0, 0])
            c[0] += 1
            c[1] += looks_bank
        banks = sorted(((h, n, b) for h, (n, b) in counts.items() if b), key=lambda x: -x[2])
        print(f"{'sender':<20} {'messages':>8} {'bank-like':>9}")
        for h, n, b in banks:
            print(f"{h:<20} {n:>8} {b:>9}")
        return

    if not args.sender:
        sys.exit("Pass --sender (see --list-senders) or --list-senders")
    n = 0
    for body, at, handle in rows(con, since, until, args.sender):
        print(json.dumps({"body": body, "receivedAt": at.isoformat().replace("+00:00", "Z"), "sender": handle, "source": "sms"}, ensure_ascii=False))
        n += 1
    print(f"exported {n} messages from {args.sender}", file=sys.stderr)


if __name__ == "__main__":
    main()
