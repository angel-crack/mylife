"""Changes the chat may propose. Claude never makes them: each one becomes a card in
the app, and it's the phone that saves it, the usual way, when you tap Apply.

Here the names Claude uses are turned into the ids of your own things, so a card
can only point to something that exists and is yours.
"""

import re
from datetime import date, datetime, time
from typing import Annotated, Any, Literal
from zoneinfo import ZoneInfo

from pydantic import BaseModel, ConfigDict, Field, StringConstraints, TypeAdapter, ValidationError

from . import duplicates
from .money_tools import BadInput, _pesos, _title, _when, normalize

MAX_CHANGES = 10
Pesos = Annotated[int, Field(gt=0, le=100_000_000_000)]
PesosOrZero = Annotated[int, Field(ge=0, le=100_000_000_000)]
Name = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=60)]


class _Change(BaseModel):
    model_config = ConfigDict(extra="forbid")


class SetBudget(_Change):
    """The most to spend in a category each period."""

    type: Literal["set_budget"]
    category: Name
    amount: PesosOrZero = Field(description="Per period; 0 removes the budget")


class SetIncome(_Change):
    """The income the plan counts on each period."""

    type: Literal["set_income"]
    amount: Pesos


class CreateProject(_Change):
    """Something to save for."""

    type: Literal["create_project"]
    name: Name
    target: Pesos
    set_aside: PesosOrZero | None = Field(default=None, description="Each period. Leave it out when there is a due date: the app works out what's needed")
    already_saved: PesosOrZero = 0
    due: date | None = None


class ChangeProject(_Change):
    """Only the fields given change."""

    type: Literal["change_project"]
    name: Name = Field(description="Its name now")
    new_name: Name | None = None
    target: Pesos | None = None
    set_aside: PesosOrZero | None = Field(default=None, description="Each period from now on, or only in this one with only_this_period")
    only_this_period: bool = False
    due: date | None = None


class SaveFixedExpense(_Change):
    """Creates a fixed expense, or changes the one with that name."""

    type: Literal["save_fixed_expense"]
    name: Name
    new_name: Name | None = None
    amount: Pesos | None = Field(default=None, description="Per period. Needed for a new one")
    due_day: Annotated[int, Field(ge=1, le=31)] | None = None
    category: Name | None = None
    active: bool | None = Field(default=None, description="false stops counting it")


class SetCategory(_Change):
    """Puts movements in a category."""

    type: Literal["set_category"]
    movements: list[Annotated[str, StringConstraints(pattern=r"^[0-9a-fA-F-]{8,36}$")]] = Field(min_length=1, max_length=50, description="The ids from search_movements")
    category: Name


class AddMovement(_Change):
    """A movement written by hand, like something paid in cash. Never for one the bank already reports."""

    type: Literal["add_movement"]
    description: Name
    amount: Pesos
    direction: Literal["out", "in"] = "out"
    category: Name | None = None
    day: date


Change = Annotated[SetBudget | SetIncome | CreateProject | ChangeProject | SaveFixedExpense | SetCategory | AddMovement, Field(discriminator="type")]


class Proposal(_Change):
    changes: list[Change] = Field(min_length=1, max_length=MAX_CHANGES)


_proposal = TypeAdapter(Proposal)

TOOL: dict = {
    "name": "propose_changes",
    "description": "Shows the person a card for each change, with a button to apply it. Nothing changes until they tap it. Amounts are whole pesos. "
    "Calling it again in the same answer replaces the earlier cards, so send all the changes together.",
    "input_schema": _proposal.json_schema(),
}


def _find(docs: list[dict], name: str) -> dict | None:
    return next((d for d in docs if normalize(d["name"]) == normalize(name)), None)


async def resolve(db, owner: str, tz: ZoneInfo, args: Any) -> list[dict]:
    """What the app needs to draw and apply each card. Amounts in cents, like everywhere else."""
    try:
        changes = _proposal.validate_python(args).changes
    except ValidationError as exc:
        raise BadInput("; ".join(f"{'.'.join(map(str, e['loc']))}: {e['msg']}" for e in exc.errors()[:5])) from None

    async def mine(collection: str) -> list[dict]:
        return [d async for d in db[collection].find({"ownerSub": owner})]

    categories, projects, fixed = await mine("categories"), await mine("projects"), await mine("fixedExpenses")

    def category(name: str | None) -> dict:
        if name is None:
            return {}
        if (c := _find(categories, name)) is None:
            raise BadInput(f"No category called {name!r}. They are: {', '.join(sorted(c['name'] for c in categories))}")
        return {"categoryId": c["_id"], "categoryName": c["name"]}

    out = []
    for c in changes:
        a: dict[str, Any] = {"type": c.type, "status": "proposed"}
        if isinstance(c, SetBudget):
            a |= category(c.category) | {"amountMinor": c.amount * 100}
            if next(x for x in categories if x["_id"] == a["categoryId"]).get("kind") == "income":
                raise BadInput("An income category can't have a budget")
        elif isinstance(c, SetIncome):
            a["amountMinor"] = c.amount * 100
        elif isinstance(c, CreateProject):
            if _find([p for p in projects if not p.get("endedIn")], c.name):
                raise BadInput(f"There is already a project called {c.name!r}: use change_project")
            if c.set_aside is None and c.due is None:
                raise BadInput("Give set_aside or due")
            a |= {"name": c.name, "targetMinor": c.target * 100, "startMinor": c.already_saved * 100}
            _money(a, "setAsideMinor", c.set_aside)
            _day(a, c.due)
        elif isinstance(c, ChangeProject):
            p = _find([p for p in projects if not p.get("endedIn")], c.name)
            if p is None:
                raise BadInput(f"No open project called {c.name!r}. They are: {', '.join(p['name'] for p in projects if not p.get('endedIn')) or 'none'}")
            if c.target is not None and p.get("costs"):
                raise BadInput("This project's target is the total of its list of costs: it's changed in the app, in the project")
            a |= {"projectId": p["_id"], "name": p["name"]}
            if c.new_name:
                a["newName"] = c.new_name
            _money(a, "targetMinor", c.target)
            _money(a, "setAsideMinor", c.set_aside)
            if c.set_aside is not None:
                a["onlyThisPeriod"] = c.only_this_period
            _day(a, c.due)
            if len(a) == 4:
                raise BadInput("Say what changes in the project")
        elif isinstance(c, SaveFixedExpense):
            f = _find(fixed, c.name)
            if f is None and c.amount is None:
                raise BadInput(f"No fixed expense called {c.name!r}; a new one needs an amount. They are: {', '.join(f['name'] for f in fixed) or 'none'}")
            a |= {"name": f["name"] if f else c.name} | category(c.category)
            if f:
                a["fixedExpenseId"] = f["_id"]
            if c.new_name:
                a["newName"] = c.new_name
            _money(a, "amountMinor", c.amount)
            if c.due_day is not None:
                a["dueDay"] = c.due_day
            if c.active is not None:
                a["active"] = c.active
            if f and len(a) == 4:
                raise BadInput("Say what changes in the fixed expense")
        elif isinstance(c, SetCategory):
            a |= category(c.category)
            found: dict[str, dict] = {}
            for short in c.movements:
                docs = await db.transactions.find({"ownerSub": owner, **duplicates.ACTIVE, "_id": {"$regex": f"^{re.escape(short)}", "$options": "i"}}).limit(2).to_list()
                if len(docs) != 1:
                    raise BadInput(f"No movement with the id {short!r}: use the ids from search_movements")
                found[docs[0]["_id"]] = docs[0]
            a["transactionIds"] = list(found)
            a["movements"] = [{"day": _when(d).astimezone(tz).date().isoformat(), "name": _title(d), "amountMinor": d.get("amountMinor"), "currency": d.get("currency") or "COP"} for d in found.values()]
        else:
            if c.day > datetime.now(tz).date():
                raise BadInput("The day hasn't come yet")
            a |= {"name": c.description, "amountMinor": c.amount * 100, "direction": c.direction, "at": datetime.combine(c.day, time(12), tz).isoformat()} | category(c.category)
        out.append(a)
    return out


def _money(a: dict, key: str, pesos: int | None) -> None:
    if pesos is not None:
        a[key] = pesos * 100


def _day(a: dict, day: date | None) -> None:
    if day is not None:
        a["dueDate"] = day.isoformat()


def describe(actions: list[dict]) -> list[dict]:
    """For Claude: what was proposed earlier and what the person did with it."""
    rows = []
    for a in actions:
        row = {"type": a["type"], "status": "not applied yet" if a["status"] in ("proposed", "applying") else a["status"]}
        row |= {k: a[k] for k in ("name", "newName", "categoryName", "dueDate", "dueDay") if a.get(k) is not None}
        row |= {k.removesuffix("Minor"): _pesos(a[k]) for k in ("amountMinor", "targetMinor", "setAsideMinor") if a.get(k) is not None}
        if a.get("transactionIds"):
            row["movements"] = len(a["transactionIds"])
        rows.append(row)
    return rows
