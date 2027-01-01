"""What the chat may look up: read-only questions about your own movements.

The phone sends the plan's figures with each question (it works them out, so the
chat says the same as the screen). These tools are for the detail behind them.
Claude gets dates, names, amounts and categories; never the bank's message, and
long numbers (accounts, phones) are masked.
"""

import re
from collections import defaultdict
from datetime import UTC, date, datetime, time, timedelta
from typing import Any
from zoneinfo import ZoneInfo

from . import duplicates
from .parsers import normalize as _plain

MAX_ROWS = 50
MAX_GROUPS = 40

_FILTERS: dict[str, Any] = {
    "from": {"type": "string", "description": "First day, YYYY-MM-DD"},
    "to": {"type": "string", "description": "Last day, included, YYYY-MM-DD"},
    "direction": {"type": "string", "enum": ["out", "in"], "description": "out = money spent, in = money received"},
    "category": {"type": "string", "description": "Exact category name, or 'none' for movements without one"},
    "text": {"type": "string", "description": "Part of the merchant's or person's name, or of the note"},
}

TOOLS: list[dict] = [
    {
        "name": "search_movements",
        "description": f"Lists movements, newest first (at most {MAX_ROWS}), with the count and totals of all that match. Use it to see what is behind a figure.",
        "input_schema": {
            "type": "object",
            "properties": {
                **_FILTERS,
                "min_amount": {"type": "integer", "description": "In pesos"},
                "max_amount": {"type": "integer", "description": "In pesos"},
                "largest_first": {"type": "boolean"},
            },
            "required": ["from", "to"],
            "additionalProperties": False,
        },
    },
    {
        "name": "totals",
        "description": "Adds movements up by category, merchant or calendar month. Always use it for sums; never add up a list yourself. "
        "Moves between the user's own accounts and excluded movements are left out. 'net_spent' is out minus in (what the app shows as spent: "
        "money back from friends and refunds taken off); 'fixed' is the part of 'out' that pays a fixed expense.",
        "input_schema": {
            "type": "object",
            "properties": {"group_by": {"type": "string", "enum": ["category", "merchant", "month"]}, **_FILTERS},
            "required": ["group_by", "from", "to"],
            "additionalProperties": False,
        },
    },
]


class BadInput(ValueError):
    """Goes back to Claude as a tool error, so it can correct the call."""


def normalize(text: str) -> str:
    """"Día a día" matches "dia a dia"."""
    return _plain(text).lower()


def mask(text: str | None) -> str | None:
    """Account and phone numbers keep only their last 4 digits."""
    return re.sub(r"\d{6,}", lambda m: "•••" + m.group()[-4:], text) if text else text


def _title(doc: dict) -> str:
    return mask(doc.get("merchantAlias") or doc.get("merchant")) or {
        "transfer_out": "Transfer sent", "transfer_in": "Transfer received", "income": "Payment received",
    }.get(doc.get("kind") or "", "Unknown")


def _day(value: Any, name: str) -> date:
    try:
        return date.fromisoformat(value)
    except (TypeError, ValueError):
        raise BadInput(f"'{name}' must be a date like 2026-12-31") from None


async def _matching(db, owner: str, tz: ZoneInfo, args: dict) -> tuple[list[dict], dict[str, str]]:
    first, last = _day(args.get("from"), "from"), _day(args.get("to"), "to")
    if last < first:
        raise BadInput("'to' is before 'from'")
    rng = {"$gte": datetime.combine(first, time(), tz).astimezone(UTC), "$lt": datetime.combine(last + timedelta(days=1), time(), tz).astimezone(UTC)}
    query: dict = {"ownerSub": owner, **duplicates.ACTIVE, "$or": [{"occurredAt": rng}, {"occurredAt": None, "receivedAt": rng}]}
    names = {c["_id"]: c["name"] async for c in db.categories.find({"ownerSub": owner})}
    if wanted := args.get("category"):
        if normalize(wanted) == "none":
            query["categoryId"] = None
        else:
            ids = [i for i, n in names.items() if normalize(n) == normalize(wanted)]
            if not ids:
                raise BadInput(f"No category called {wanted!r}. They are: {', '.join(sorted(names.values()))}")
            query["categoryId"] = {"$in": ids}
    if direction := args.get("direction"):
        if direction not in ("out", "in"):
            raise BadInput("'direction' must be out or in")
        # A movement without a direction counts as spent, like in the app.
        query["direction"] = "in" if direction == "in" else {"$ne": "in"}
    needle = normalize(args.get("text") or "")
    docs = [d async for d in db.transactions.find(query)]
    if needle:
        docs = [d for d in docs if needle in normalize(" ".join(filter(None, (d.get("merchantAlias"), d.get("merchant"), d.get("note")))))]
    return docs, names


def _when(doc: dict) -> datetime:
    return doc.get("occurredAt") or doc["receivedAt"]


def _counts(doc: dict) -> bool:
    return doc.get("amountMinor") is not None and not doc.get("excluded") and not doc.get("transferWalletId")


def _pesos(minor: int) -> int:
    return round(minor / 100)


def _sums(docs: list[dict]) -> dict[str, dict[str, int]]:
    """{"COP": {"out": …, "in": …, "net_spent": …, "fixed": …}}: currencies are never mixed."""
    out: dict[str, dict[str, int]] = defaultdict(lambda: {"out": 0, "in": 0, "net_spent": 0, "fixed": 0})
    for d in docs:
        sums, got = out[d.get("currency") or "COP"], d.get("direction") == "in"
        sums["in" if got else "out"] += d["amountMinor"]
        sums["net_spent"] += -d["amountMinor"] if got else d["amountMinor"]
        if not got and d.get("fixedExpenseId") and not d.get("projectId"):
            sums["fixed"] += d["amountMinor"]
    return {cur: {k: _pesos(v) for k, v in s.items()} for cur, s in out.items()}


async def search_movements(db, owner: str, tz: ZoneInfo, args: dict) -> dict:
    docs, names = await _matching(db, owner, tz, args)
    low, high = args.get("min_amount"), args.get("max_amount")
    if low is not None:
        docs = [d for d in docs if (d.get("amountMinor") or 0) >= int(low) * 100]
    if high is not None:
        docs = [d for d in docs if d.get("amountMinor") is not None and d["amountMinor"] <= int(high) * 100]
    docs.sort(key=(lambda d: d.get("amountMinor") or 0) if args.get("largest_first") else _when, reverse=True)
    rows = []
    for d in docs[:MAX_ROWS]:
        row = {"id": d["_id"][:8], "date": _when(d).astimezone(tz).date().isoformat(), "name": _title(d), "direction": "in" if d.get("direction") == "in" else "out",
               "amount": _pesos(d["amountMinor"]) if d.get("amountMinor") is not None else None, "category": names.get(d.get("categoryId"))}
        if (d.get("currency") or "COP") != "COP":
            row["currency"] = d["currency"]
        if d.get("fixedExpenseId"):
            row["fixed_expense"] = True
        if d.get("transferWalletId"):
            row["between_own_accounts"] = True
        if d.get("excluded"):
            row["excluded"] = True
        if d.get("note"):
            row["note"] = mask(d["note"])[:200]
        rows.append(row)
    return {"found": len(docs), "shown": len(rows), "totals": _sums([d for d in docs if _counts(d)]), "movements": rows}


async def totals(db, owner: str, tz: ZoneInfo, args: dict) -> dict:
    by = args.get("group_by")
    if by not in ("category", "merchant", "month"):
        raise BadInput("'group_by' must be category, merchant or month")
    docs, names = await _matching(db, owner, tz, args)
    counted = [d for d in docs if _counts(d)]
    groups: dict[str, list[dict]] = defaultdict(list)
    for d in counted:
        key = {"category": lambda: names.get(d.get("categoryId"), "(none)"), "merchant": lambda: _title(d),
               "month": lambda: _when(d).astimezone(tz).strftime("%Y-%m")}[by]()
        groups[key].append(d)
    rows = [{by: k, "count": len(v), "totals": _sums(v)} for k, v in groups.items()]
    rows.sort(key=(lambda r: r["month"]) if by == "month" else (lambda r: -max(t["out"] + t["in"] for t in r["totals"].values())))
    return {"groups": rows[:MAX_GROUPS], "groups_found": len(rows), "totals": _sums(counted),
            "without_amount": sum(1 for d in docs if d.get("amountMinor") is None)}


RUN = {"search_movements": search_movements, "totals": totals}
