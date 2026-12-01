"""Categorization rules: "when a transaction looks like this, put it in that category".

A rule has one or more conditions that must all match. Comparisons ignore case,
accents and repeated spaces, so "Jota y P Groumet" equals "JOTA Y P GROUMET".
Rules are checked in `priority` order (lowest first; new rules go on top) and the
first match wins. A category chosen by hand is never overwritten by a rule.
"""

from typing import Literal

from pymongo.asynchronous.database import AsyncDatabase

from .parsers import normalize
from .parsers.amounts import parse_amount_minor

# Transaction fields a condition can look at. "text" is merchant, alias or message body;
# "amount" compares numerically (value like "50000" or "50.000").
Field = Literal[
    "text", "merchant", "body", "sender", "institution", "kind", "direction", "counterpartyAccount", "instrumentLast4", "amount"
]
Op = Literal["equals", "contains", "notContains", "startsWith", "greaterThan", "lessThan"]
FIELDS: tuple[str, ...] = Field.__args__  # type: ignore[attr-defined]


def _norm(value: object) -> str:
    return normalize(str(value)).lower() if value is not None else ""


def _amount_matches(op: str, value: str, tx: dict) -> bool:
    try:
        expected = parse_amount_minor(value)
    except ValueError:
        return False
    actual = tx.get("amountMinor")
    if actual is None:
        return False
    match op:
        case "equals":
            return actual == expected
        case "greaterThan":
            return actual > expected
        case "lessThan":
            return actual < expected
    return False


def condition_matches(cond: dict, tx: dict) -> bool:
    field, op = cond["field"], cond["op"]
    if field == "amount":
        return _amount_matches(op, cond["value"], tx)
    expected = _norm(cond["value"])
    if not expected:
        return False
    if field == "text":
        actuals = [_norm(tx.get(k)) for k in ("merchant", "merchantAlias", "body")]
    else:
        actuals = [_norm(tx.get(field))]
    match op:
        case "equals":
            return any(a == expected for a in actuals)
        case "contains":
            return any(expected in a for a in actuals)
        case "notContains":
            return all(expected not in a for a in actuals)
        case "startsWith":
            return any(a.startswith(expected) for a in actuals)
    return False  # greaterThan / lessThan only apply to amounts


def conditions_match(conds: list[dict], tx: dict, mode: str = "all") -> bool:
    """`mode` "all" (AND) or "any" (OR). No conditions matches everything."""
    if not conds:
        return True
    check = all if mode == "all" else any
    return check(condition_matches(c, tx) for c in conds)


def rule_matches(rule: dict, tx: dict) -> bool:
    conds = rule.get("conditions") or []
    return bool(conds) and conditions_match(conds, tx, "all")


def rule_changes(rule: dict) -> dict:
    """What applying `rule` sets on a transaction."""
    changes: dict = {"categoryId": rule["categoryId"], "ruleId": rule["_id"], "categorySource": "rule"}
    if rule.get("merchantAlias"):
        changes["merchantAlias"] = rule["merchantAlias"]
    if rule.get("excluded") is not None:
        changes["excluded"] = rule["excluded"]
    if rule.get("fixedExpenseId"):
        # The rule pays a fixed expense: the period it falls in counts it as paid.
        changes["fixedExpenseId"] = rule["fixedExpenseId"]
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
    async for tx in db.transactions.find({"ownerSub": owner_sub, "deletedAt": None}):
        if rule_matches(rule, tx):
            total += 1
            changeable += _can_recategorize(tx)
    return total, changeable


async def apply_to_existing(db: AsyncDatabase, owner_sub: str, rule: dict) -> int:
    """Applies `rule` to stored transactions it matches, except hand-categorized ones."""
    ids = [tx["_id"] async for tx in db.transactions.find({"ownerSub": owner_sub, "deletedAt": None}) if rule_matches(rule, tx) and _can_recategorize(tx)]
    if not ids:
        return 0
    result = await db.transactions.update_many({"_id": {"$in": ids}, "ownerSub": owner_sub}, {"$set": rule_changes(rule)})
    return result.modified_count
