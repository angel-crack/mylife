"""Reading on an e-reader, and habits for other apps.

Reading sessions come from the e-reader through eink.negentropix.app (which
relays them with the person's MyLife connection). Each has an id from the
reader, so a retried upload is stored once. They fill the automatic habit
"negentropix.reading" (minutes read per day).

Habits themselves live on the iPhone; the app uploads their definitions and
recent days (PUT /v1/habits) so others (the e-reader's hub and sleep screen)
can show today's habits (GET /v1/habits/today). The reading habit's value is
computed here from the sessions, so it is current even before the iPhone syncs.
"""

from datetime import UTC, date, datetime, time, timedelta
from typing import Literal
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from fastapi import APIRouter, HTTPException, Query, Request, status
from pydantic import BaseModel, Field
from pymongo import UpdateOne
from pymongo.errors import BulkWriteError

from ..auth import CurrentPrincipal

reading_router = APIRouter(prefix="/v1/reading", tags=["reading"])
habits_router = APIRouter(prefix="/v1/habits", tags=["habits"])

READING_TEMPLATE = "negentropix.reading"
DEFAULT_TZ = "America/Bogota"
DEFAULT_READING_GOAL = 30
STREAK_DAYS = 120
HISTORY_DAYS = 30  # the days other apps draw, as in the app's own grid


def _zone(name: str | None) -> ZoneInfo:
    try:
        return ZoneInfo(name or DEFAULT_TZ)
    except (ZoneInfoNotFoundError, ValueError):
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, detail="Unknown time zone") from None


# --- pure helpers (tested without a database) ---------------------------------------------

def reading_days(sessions: list[dict], tz: ZoneInfo) -> dict[date, dict]:
    """{local day: {minutes, pages, sessions}}; a session counts on the day it started."""
    out: dict[date, dict] = {}
    for s in sessions:
        d = datetime.fromtimestamp(int(s["start"]), tz).date()
        day = out.setdefault(d, {"seconds": 0, "pages": 0, "sessions": 0})
        day["seconds"] += int(s.get("secs") or 0)
        day["pages"] += int(s.get("pages") or 0)
        day["sessions"] += 1
    return {d: {"minutes": v["seconds"] // 60, "pages": v["pages"], "sessions": v["sessions"]} for d, v in out.items()}


def is_done(kind: str, direction: str, value: float, target: float) -> bool:
    if kind == "boolean":
        return value >= 1
    return value >= target if direction != "quit" else value <= target


def streak(values: dict[date, float], today: date, kind: str, direction: str, target: float) -> int:
    """Days in a row done, up to today (or yesterday while today isn't done yet)."""
    def done(d: date) -> bool:
        return d in values and is_done(kind, direction, values[d], target)

    d = today if done(today) else today - timedelta(days=1)
    n = 0
    while done(d) and n < STREAK_DAYS:
        n += 1
        d -= timedelta(days=1)
    return n


def habit_today(h: dict, today: date, reading: dict[date, dict] | None) -> dict:
    kind, direction = h.get("kind", "boolean"), h.get("direction", "build")
    link = h.get("autoLink") or {}
    target = float(h.get("target") or 1)
    values = {date.fromisoformat(d["date"]): float(d["value"]) for d in h.get("days") or []}
    if link.get("templateId") == READING_TEMPLATE:
        target = float((link.get("settings") or {}).get("minutes") or h.get("target") or DEFAULT_READING_GOAL)
        if reading is not None:
            values = {d: float(v["minutes"]) for d, v in reading.items()}
    value = values.get(today, 0.0)
    return {
        "id": h["id"], "name": h.get("name", ""), "kind": kind, "direction": direction, "target": target,
        "unit": h.get("unit") or "", "templateId": link.get("templateId"), "value": value,
        "done": today in values and is_done(kind, direction, value, target),
        "streak": streak(values, today, kind, direction, target),
        "history": [{"date": d.isoformat(), "value": v, "done": is_done(kind, direction, v, target)}
                    for d, v in sorted(values.items()) if today - timedelta(days=HISTORY_DAYS) < d <= today],
    }


# --- reading -----------------------------------------------------------------------------------

class SessionIn(BaseModel):
    id: str = Field(min_length=8, max_length=40, pattern=r"^[A-Za-z0-9_-]+$")
    doc: str = Field(default="", max_length=64)
    title: str = Field(default="", max_length=200)
    author: str = Field(default="", max_length=120)
    start: int = Field(gt=1_600_000_000, lt=4_000_000_000)
    end: int = Field(gt=1_600_000_000, lt=4_000_000_000)
    secs: int = Field(ge=0, le=24 * 3600)
    pages: int = Field(default=0, ge=0, le=100_000)
    startBp: int = Field(default=0, ge=0, le=10_000)
    endBp: int = Field(default=0, ge=0, le=10_000)


class SessionsIn(BaseModel):
    sessions: list[SessionIn] = Field(max_length=500)


@reading_router.post("/sessions")
async def add_sessions(body: SessionsIn, principal: CurrentPrincipal, request: Request) -> dict:
    """Stores new sessions; ids already stored are skipped (retries are harmless)."""
    now = datetime.now(UTC)
    docs = [{**s.model_dump(), "ownerSub": principal.sub, "createdAt": now} for s in body.sessions if s.end >= s.start]
    stored = 0
    if docs:
        try:
            stored = len((await request.app.state.db.readingSessions.insert_many(docs, ordered=False)).inserted_ids)
        except BulkWriteError as exc:
            errors = exc.details.get("writeErrors", [])
            if any(e.get("code") != 11000 for e in errors):
                raise
            stored = exc.details.get("nInserted", 0)
    return {"received": len(body.sessions), "stored": stored}


async def _sessions(request: Request, owner: str, lo: datetime, hi: datetime) -> list[dict]:
    cursor = request.app.state.db.readingSessions.find(
        {"ownerSub": owner, "start": {"$gte": int(lo.timestamp()), "$lt": int(hi.timestamp())}}, {"start": 1, "secs": 1, "pages": 1})
    return [s async for s in cursor]


@reading_router.get("/daily")
async def daily(principal: CurrentPrincipal, request: Request, tz: str = DEFAULT_TZ,
                from_: date | None = Query(None, alias="from"), to: date | None = None) -> list[dict]:
    """Minutes and pages read per local day (only days with reading), oldest first.
    Default range: the last 31 days up to today."""
    zone = _zone(tz)
    today = datetime.now(zone).date()
    to = to or today
    from_ = from_ or to - timedelta(days=30)
    if from_ > to or (to - from_).days > 400:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, detail="Bad date range")
    lo = datetime.combine(from_, time(), zone)
    hi = datetime.combine(to + timedelta(days=1), time(), zone)
    days = reading_days(await _sessions(request, principal.sub, lo, hi), zone)
    return [{"date": d.isoformat(), **v} for d, v in sorted(days.items())]


# --- habits ------------------------------------------------------------------------------------

class HabitDay(BaseModel):
    date: date
    value: float


class AutoLinkIn(BaseModel):
    templateId: str = Field(max_length=80)
    settings: dict[str, float] = Field(default_factory=dict)


class HabitIn(BaseModel):
    id: str = Field(min_length=1, max_length=64)
    name: str = Field(min_length=1, max_length=80)
    kind: Literal["boolean", "metric"] = "boolean"
    target: float = Field(default=1, ge=0)
    unit: str = Field(default="", max_length=20)
    direction: Literal["build", "quit"] = "build"
    autoLink: AutoLinkIn | None = None
    days: list[HabitDay] = Field(default_factory=list, max_length=400)


class HabitsIn(BaseModel):
    habits: list[HabitIn] = Field(max_length=200)


@habits_router.put("")
async def put_habits(body: HabitsIn, principal: CurrentPrincipal, request: Request) -> dict:
    """The iPhone's habits as they are now: replaces what was stored."""
    db = request.app.state.db
    now = datetime.now(UTC)
    ops = []
    for h in body.habits:
        doc = h.model_dump(mode="json")
        doc["days"] = sorted(doc["days"], key=lambda d: d["date"])[-120:]
        ops.append(UpdateOne({"ownerSub": principal.sub, "id": h.id}, {"$set": {**doc, "ownerSub": principal.sub, "updatedAt": now}}, upsert=True))
    if ops:
        await db.habits.bulk_write(ops, ordered=False)
    removed = await db.habits.delete_many({"ownerSub": principal.sub, "id": {"$nin": [h.id for h in body.habits]}})
    return {"habits": len(body.habits), "removed": removed.deleted_count}


class DayValueIn(BaseModel):
    value: float = Field(ge=0)


@habits_router.put("/{habit_id}/days/{day}")
async def put_habit_day(habit_id: str, day: date, body: DayValueIn, principal: CurrentPrincipal, request: Request) -> dict:
    """One day's value of one habit (a tap on the iPhone widget), without the whole upload."""
    db = request.app.state.db
    doc = await db.habits.find_one({"ownerSub": principal.sub, "id": habit_id}, {"days": 1})
    if doc is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Habit not found")
    key = day.isoformat()
    days = [d for d in doc.get("days", []) if d.get("date") != key] + [{"date": key, "value": body.value}]
    days = sorted(days, key=lambda d: d["date"])[-120:]
    await db.habits.update_one({"_id": doc["_id"]}, {"$set": {"days": days, "updatedAt": datetime.now(UTC)}})
    return {"id": habit_id, "date": key, "value": body.value}


@habits_router.get("/today")
async def habits_today(principal: CurrentPrincipal, request: Request, tz: str = DEFAULT_TZ) -> list[dict]:
    """Each habit's value for today vs its target, with its streak (reading from the sessions)."""
    zone = _zone(tz)
    today = datetime.now(zone).date()
    habits = [h async for h in request.app.state.db.habits.find({"ownerSub": principal.sub}, {"_id": 0})]
    reading = None
    if any((h.get("autoLink") or {}).get("templateId") == READING_TEMPLATE for h in habits):
        lo = datetime.combine(today - timedelta(days=STREAK_DAYS + 1), time(), zone)
        hi = datetime.combine(today + timedelta(days=1), time(), zone)
        reading = reading_days(await _sessions(request, principal.sub, lo, hi), zone)
    return [habit_today(h, today, reading) for h in habits]
