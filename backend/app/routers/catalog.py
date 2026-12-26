"""What other apps can use from Dawn, described by itself.

    GET /v1/catalog        what there is: each dataset with its description, fields and parameters
    GET /v1/catalog/{id}   the data itself: {"items": [...]}, or {"item": {...}} for a single record

Same contract in every Negentropix Systems app (docs/catalog.md in x4-flasher), so eink can
browse and use any of them without knowing it. The texts are in Spanish: they are read there.
Field types: text, number, money (in units of the currency, not cents), percent (0-100), minutes, date, datetime, boolean.

Only totals and short facts. Never in it: the bank messages themselves, card or account
numbers, and notes.
"""

import calendar
from collections.abc import Awaitable, Callable
from dataclasses import dataclass, field
from datetime import UTC, date, datetime, time, timedelta
from typing import Any
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from fastapi import APIRouter, HTTPException, Request, status

from .. import duplicates
from ..auth import CurrentPrincipal, Principal
from .reading import DEFAULT_TZ, daily, habits_today

router = APIRouter(prefix="/v1", tags=["catalog"])

APP = {"id": "mylife", "name": "Dawn", "description": "Tu dinero, tus hábitos y tu lectura."}
WALLET_KIND = {"debit": "Cuenta", "credit": "Tarjeta de crédito", "cash": "Efectivo"}


Param = dict[str, Any]
LIMIT: Param = {"key": "limit", "label": "Cuántos", "type": "number", "default": 10, "min": 1, "max": 50}


@dataclass
class Dataset:
    id: str
    name: str
    group: str
    description: str
    fields: list[dict]
    run: Callable[["Ctx"], Awaitable[Any]]
    shape: str = "list"  # "list" answers {"items": [...]}, "record" answers {"item": {...}}
    params: list[Param] = field(default_factory=list)


DATASETS: dict[str, Dataset] = {}


def F(key: str, label: str, type_: str = "text", description: str = "") -> dict:
    return {"key": key, "label": label, "type": type_, "description": description}


def dataset(id_: str, name: str, group: str, description: str, fields: list[dict], **extra: Any):
    def add(run):
        DATASETS[id_] = Dataset(id_, name, group, description, fields, run, **extra)
        return run
    return add


def clean_params(params: list[Param], raw: Any) -> dict[str, Any]:
    """Known parameters only; anything missing or out of range falls back to what the catalog says."""
    out = {}
    for p in params:
        value = raw.get(p["key"])
        if p["type"] == "number":
            try:
                out[p["key"]] = min(max(int(value), p["min"]), p["max"])
            except (TypeError, ValueError):
                out[p["key"]] = p["default"]
        else:
            out[p["key"]] = value if value in [o["value"] for o in p["options"]] else p["default"]
    return out


@dataclass
class Ctx:
    request: Request
    principal: Principal
    now: datetime  # in the caller's time zone
    params: dict[str, Any]

    @property
    def db(self) -> Any:
        return self.request.app.state.db

    @property
    def owner(self) -> str:
        return self.principal.sub

    @property
    def tz(self) -> ZoneInfo:
        return self.now.tzinfo  # type: ignore[return-value]

    @property
    def today(self) -> date:
        return self.now.date()

    async def find(self, collection: str, query: dict | None = None) -> list[dict]:
        return [d async for d in self.db[collection].find({"ownerSub": self.owner, **(query or {})})]

    async def transactions(self, since: datetime | None = None) -> list[dict]:
        """With an amount, newest first."""
        query: dict = {**duplicates.ACTIVE, "amountMinor": {"$ne": None}}
        if since:
            query["$or"] = [{"occurredAt": {"$gte": since}}, {"occurredAt": None, "receivedAt": {"$gte": since}}]
        return sorted(await self.find("transactions", query), key=when, reverse=True)


# ---------------------------------------------------------------- money, as the iPhone app counts it


def when(t: dict) -> datetime:
    d = t.get("occurredAt") or t["receivedAt"]
    return d if d.tzinfo else d.replace(tzinfo=UTC)


def units(minor: int) -> float | int:
    return minor // 100 if minor % 100 == 0 else minor / 100


def is_spending(t: dict) -> bool:
    return t.get("direction") != "in" and not t.get("transferWalletId") and not t.get("excluded")


def wallet_for(t: dict, wallets: list[dict]) -> str | None:
    """Chosen by hand, else cash for manual entries, else the wallet whose sources match best
    (a card or an SMS sender beats a whole bank)."""
    if t.get("walletId") in {w["_id"] for w in wallets}:
        return t["walletId"]
    if t.get("source") == "manual":
        return next((w["_id"] for w in wallets if w.get("kind") == "cash"), None)
    best, best_id = 0, None
    for w in wallets:
        for src in w.get("sources") or [] if w.get("kind") != "cash" else []:
            value, mine = str(src.get("value") or ""), str(t.get(src.get("field")) or "")
            if src.get("field") == "instrumentLast4":
                score = 2 if mine and mine.endswith(value[-4:]) else 0
            elif src.get("field") == "sender":
                score = 2 if mine == value else 0
            else:
                score = 1 if mine and mine.casefold() == value.casefold() else 0
            if score > best:
                best, best_id = score, w["_id"]
    return best_id


def balance(w: dict, wallets: list[dict], txs: list[dict]) -> int | None:
    """The last check-in plus every movement after it (available credit, for a credit card)."""
    if not w.get("balance"):
        return None
    at, total = w["balance"]["at"], w["balance"]["amountMinor"]
    at = at if at.tzinfo else at.replace(tzinfo=UTC)
    for t in txs:
        here, other = wallet_for(t, wallets), t.get("transferWalletId")
        if when(t) <= at or here == other:
            continue
        signed = t["amountMinor"] if t.get("direction") == "in" else -t["amountMinor"]
        total += signed if here == w["_id"] else -signed if other == w["_id"] else 0
    return total


async def period(c: Ctx) -> tuple[datetime, datetime]:
    """The budget period of today: from `startDay` (or a moved cut) to the next one."""
    prefs = await c.db.moneySettings.find_one({"_id": c.owner}) or {}

    def cut(offset: int) -> datetime:
        y, m = divmod(c.today.year * 12 + c.today.month - 1 + offset, 12)
        moved = (prefs.get("overrides") or {}).get(f"{y:04d}-{m + 1:02d}")
        d = date.fromisoformat(moved) if moved else date(y, m + 1, min(prefs.get("startDay", 1), calendar.monthrange(y, m + 1)[1]))
        return datetime.combine(d, time(), c.tz)

    cuts = [cut(o) for o in range(-2, 4)]
    return next(((a, b) for a, b in zip(cuts, cuts[1:], strict=False) if a <= c.now < b), (cut(0), cut(1)))


# ---------------------------------------------------------------- datasets


@dataset("balances", "Saldos", "Dinero", "Cuánto hay ahora en cada billetera, según tu último ajuste y los movimientos desde entonces. En las tarjetas es el cupo disponible.", [
    F("name", "Billetera"), F("balance", "Saldo", "money"), F("kind", "Tipo", description="Cuenta, tarjeta de crédito o efectivo"),
    F("limit", "Cupo total", "money", "Solo en tarjetas"), F("dueDay", "Día de pago", "number", "Solo en tarjetas"),
])
async def balances(c: Ctx) -> list[dict]:
    wallets = sorted(await c.find("wallets"), key=lambda w: w["createdAt"])
    since = [w["balance"]["at"] for w in wallets if w.get("balance")]
    txs = await c.transactions(min(since)) if since else []
    out = []
    for w in wallets:
        kind = "debit" if w.get("kind") == "bank" else w.get("kind")
        total = balance(w, wallets, txs)
        out.append({"name": w["name"], "balance": None if total is None else units(total), "kind": WALLET_KIND.get(kind),
                    "limit": units(w["creditLimitMinor"]) if w.get("creditLimitMinor") else None, "dueDay": w.get("dueDay")})
    return out


@dataset("spending", "Gastos del periodo", "Dinero", "Lo gastado y lo recibido en el periodo de presupuesto actual, sin contar los traslados entre tus cuentas.", [
    F("spent", "Gastado", "money"), F("income", "Recibido", "money"), F("today", "Gastado hoy", "money"), F("count", "Número de gastos", "number"),
    F("from", "Desde", "date"), F("to", "Hasta", "date"), F("daysLeft", "Días que quedan", "number"),
], shape="record")
async def spending(c: Ctx) -> dict:
    lo, hi = await period(c)
    txs = [t for t in await c.transactions(lo) if when(t) < hi]
    spent = [t for t in txs if is_spending(t)]
    income = [t for t in txs if t.get("direction") == "in" and not t.get("transferWalletId") and not t.get("excluded")]
    total = lambda ts: units(sum(t["amountMinor"] for t in ts))  # noqa: E731
    return {"spent": total(spent), "income": total(income), "today": total([t for t in spent if when(t).astimezone(c.tz).date() == c.today]), "count": len(spent),
            "from": lo.date().isoformat(), "to": (hi.date() - timedelta(days=1)).isoformat(), "daysLeft": (hi.date() - c.today).days}


@dataset("spending-categories", "Gastos por categoría", "Dinero", "En qué se ha ido el dinero en el periodo actual, de mayor a menor.", [
    F("category", "Categoría"), F("amount", "Gastado", "money"), F("percent", "Parte del total", "percent"), F("count", "Número de gastos", "number"),
], params=[LIMIT])
async def spending_categories(c: Ctx) -> list[dict]:
    lo, hi = await period(c)
    names = {x["_id"]: x["name"] for x in await c.find("categories")}
    groups: dict[str, list[int]] = {}
    for t in await c.transactions(lo):
        if when(t) < hi and is_spending(t):
            groups.setdefault(names.get(t.get("categoryId"), "Sin categoría"), []).append(t["amountMinor"])
    total = sum(map(sum, groups.values()))
    ranked = sorted(groups.items(), key=lambda g: -sum(g[1]))[: c.params["limit"]]
    return [{"category": name, "amount": units(sum(a)), "percent": round(100 * sum(a) / total) if total else 0, "count": len(a)} for name, a in ranked]


@dataset("transactions", "Últimos movimientos", "Dinero", "Lo último que entró o salió. Los gastos van en negativo.", [
    F("merchant", "Comercio"), F("amount", "Valor", "money"), F("category", "Categoría"), F("wallet", "Billetera"), F("date", "Fecha", "datetime"),
    F("transfer", "Entre tus cuentas", "boolean"),
], params=[LIMIT])
async def transactions(c: Ctx) -> list[dict]:
    wallets = await c.find("wallets")
    names = {x["_id"]: x["name"] for x in wallets + await c.find("categories")}
    return [{
        "merchant": t.get("merchantAlias") or t.get("merchant") or ("Ingreso" if t.get("direction") == "in" else "Movimiento"),
        "amount": units(t["amountMinor"] if t.get("direction") == "in" else -t["amountMinor"]), "category": names.get(t.get("categoryId")),
        "wallet": names.get(wallet_for(t, wallets)), "date": when(t).astimezone(c.tz).isoformat(timespec="seconds"), "transfer": bool(t.get("transferWalletId")),
    } for t in (await c.transactions())[: c.params["limit"]]]


@dataset("fixed-expenses", "Gastos fijos", "Dinero", "Lo que pagas cada periodo y si ya está pagado en el actual.", [
    F("name", "Gasto"), F("amount", "Valor", "money"), F("dueDay", "Día de pago", "number"), F("paid", "Pagado", "boolean"),
])
async def fixed_expenses(c: Ctx) -> list[dict]:
    lo, hi = await period(c)
    paid = {t.get("fixedExpenseId") for t in await c.transactions(lo) if when(t) < hi}
    found = sorted(await c.find("fixedExpenses", {"active": True}), key=lambda f: (f.get("dueDay") or 99, f["name"]))
    return [{"name": f["name"], "amount": units(f["amountMinor"]), "dueDay": f.get("dueDay"), "paid": f["_id"] in paid} for f in found]


@dataset("debts", "Deudas", "Dinero", "Quién te debe y a quién le debes, persona por persona. En positivo, te deben.", [
    F("person", "Persona"), F("net", "Saldo", "money"), F("owedToMe", "Te debe", "money"), F("iOwe", "Le debes", "money"),
])
async def debts(c: Ctx) -> list[dict]:
    names = {p["_id"]: p["name"] for p in await c.find("people")}
    sums: dict[str, list[int]] = {}
    for d in await c.find("debts"):
        left = max(d["amountMinor"] - sum(p["amountMinor"] for p in d.get("payments") or []), 0)
        if left:
            sums.setdefault(d["personId"], [0, 0])[0 if d["direction"] == "owedToMe" else 1] += left
    ranked = sorted(sums.items(), key=lambda x: -abs(x[1][0] - x[1][1]))
    return [{"person": names.get(p, "Alguien"), "net": units(a - b), "owedToMe": units(a), "iOwe": units(b)} for p, (a, b) in ranked]


@dataset("habits", "Hábitos de hoy", "Hábitos", "Cada hábito con lo que llevas hoy, tu meta y tu racha.", [
    F("name", "Hábito"), F("percent", "Avance", "percent"), F("value", "Hoy", "number"), F("target", "Meta", "number"), F("unit", "Unidad"),
    F("done", "Cumplido", "boolean"), F("streak", "Racha en días", "number"),
])
async def habits(c: Ctx) -> list[dict]:
    found = await habits_today(c.principal, c.request, c.tz.key)
    # For something to quit the target is a ceiling: no progress to show, only done or not.
    return [{"name": h["name"], "percent": (100 if h["done"] else 0) if h["direction"] == "quit" else min(round(100 * h["value"] / h["target"]), 100) if h["target"] else 0,
             "value": h["value"], "target": h["target"], "unit": h["unit"], "done": h["done"], "streak": h["streak"]} for h in found]


@dataset("reading", "Lectura por día", "Lectura", "Minutos y páginas leídos en tu lector cada día, desde el más reciente. Solo salen los días en que leíste.", [
    F("date", "Día", "date"), F("minutes", "Tiempo", "minutes"), F("pages", "Páginas", "number"), F("sessions", "Sesiones", "number"),
], params=[{"key": "days", "label": "Días", "type": "number", "default": 7, "min": 1, "max": 60}])
async def reading(c: Ctx) -> list[dict]:
    return (await daily(c.principal, c.request, c.tz.key, c.today - timedelta(days=c.params["days"] - 1), c.today))[::-1]


# ---------------------------------------------------------------- routes


@router.get("/catalog")
async def catalog(_: CurrentPrincipal) -> dict:
    return {
        "v": 1, "app": APP,
        "datasets": [{"id": d.id, "name": d.name, "group": d.group, "description": d.description, "shape": d.shape,
                      "path": f"/v1/catalog/{d.id}", "fields": d.fields, "params": d.params} for d in DATASETS.values()],
    }


@router.get("/catalog/{dataset_id}")
async def catalog_data(dataset_id: str, principal: CurrentPrincipal, request: Request) -> dict:
    d = DATASETS.get(dataset_id)
    if d is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Unknown dataset")
    try:
        tz = ZoneInfo(request.query_params.get("tz") or DEFAULT_TZ)
    except (ZoneInfoNotFoundError, ValueError):
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, detail="Unknown time zone") from None
    now = datetime.now(tz)
    data = await d.run(Ctx(request, principal, now, clean_params(d.params, request.query_params)))
    return {"id": d.id, "updatedAt": now.isoformat(timespec="seconds"), "items" if d.shape == "list" else "item": data}
