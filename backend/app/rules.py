"""Categorization rules: "when a transaction looks like this, put it in that category".

A rule has one or more conditions that must all match. Comparisons ignore case,
accents and repeated spaces, so "Jota y P Groumet" equals "JOTA Y P GROUMET".
Rules are checked in `priority` order (lowest first; new rules go on top) and the
first match wins. A category chosen by hand is never overwritten by a rule.
"""

from typing import Literal

from pymongo.asynchronous.database import AsyncDatabase

from .parsers import normalize

# Transaction fields a condition can look at.
Field = Literal["merchant", "body", "sender", "institution", "kind", "direction", "counterpartyAccount", "instrumentLast4"]
Op = Literal["equals", "contains", "startsWith"]
FIELDS: tuple[str, ...] = Field.__args__  # type: ignore[attr-defined]


def _norm(value: object) -> str:
    return normalize(str(value)).lower() if value is not None else ""


def condition_matches(cond: dict, tx: dict) -> bool:
    actual = _norm(tx.get(cond["field"]))
    expected = _norm(cond["value"])
    if not expected:
        return False
    match cond["op"]:
        case "equals":
            return actual == expected
        case "contains":
            return expected in actual
        case "startsWith":
            return actual.startswith(expected)
    return False


def rule_matches(rule: dict, tx: dict) -> bool:
    conds = rule.get("conditions") or []
    return bool(conds) and all(condition_matches(c, tx) for c in conds)


def rule_changes(rule: dict) -> dict:
    """What applying `rule` sets on a transaction."""
    changes: dict = {"categoryId": rule["categoryId"], "ruleId": rule["_id"], "categorySource": "rule"}
    if rule.get("merchantAlias"):
        changes["merchantAlias"] = rule["merchantAlias"]
    if rule.get("excluded") is not None:
        changes["excluded"] = rule["excluded"]
    return changes


async def owner_rules(db: AsyncDatabase, owner_sub: str) -> list[dict]:
    return [r async for r in db.rules.find({"ownerSub": owner_sub}).sort([("priority", 1), ("createdAt", 1)])]


async def categorize(db: AsyncDatabase, owner_sub: str, tx: dict) -> dict:
    """Changes from the first matching rule (empty if none). Used when a message arrives."""
    for rule in await owner_rules(db, owner_sub):
        if rule_matches(rule, tx):
            return rule_changes(rule)
    return {}


def _can_recategorize(tx: dict) -> bool:
    return tx.get("categorySource") != "manual"


async def count_matching(db: AsyncDatabase, owner_sub: str, conditions: list[dict]) -> tuple[int, int]:
    """(transactions matching, of which a rule may still change: not categorized by hand)."""
    rule = {"conditions": conditions}
    total = changeable = 0
    async for tx in db.transactions.find({"ownerSub": owner_sub}):
        if rule_matches(rule, tx):
            total += 1
            changeable += _can_recategorize(tx)
    return total, changeable


async def apply_to_existing(db: AsyncDatabase, owner_sub: str, rule: dict) -> int:
    """Applies `rule` to stored transactions it matches, except hand-categorized ones."""
    ids = [tx["_id"] async for tx in db.transactions.find({"ownerSub": owner_sub}) if rule_matches(rule, tx) and _can_recategorize(tx)]
    if not ids:
        return 0
    result = await db.transactions.update_many({"_id": {"$in": ids}, "ownerSub": owner_sub}, {"$set": rule_changes(rule)})
    return result.modified_count
