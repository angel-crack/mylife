"""Reading sessions from the e-reader, and habits for other apps."""

from datetime import date, datetime, timedelta
from zoneinfo import ZoneInfo

import pytest

from app.routers.reading import habit_today, is_done, reading_days, streak
from tests.test_api import ME, MONGO_URI, OTHER, client  # noqa: F401

BOG = ZoneInfo("America/Bogota")
needs_mongo = pytest.mark.skipif(not MONGO_URI, reason="set TEST_MONGO_URI to run API tests against MongoDB")


def ts(y, m, d, h=12, mi=0):
    return int(datetime(y, m, d, h, mi, tzinfo=BOG).timestamp())


def test_reading_days_count_on_the_start_day():
    days = reading_days([
        {"start": ts(2026, 12, 5, 8), "secs": 20 * 60 + 30, "pages": 10},
        {"start": ts(2026, 12, 5, 23, 50), "secs": 15 * 60, "pages": 8},
        {"start": ts(2026, 12, 4), "secs": 59},
    ], BOG)
    assert days == {date(2026, 12, 5): {"minutes": 35, "pages": 18, "sessions": 2},
                    date(2026, 12, 4): {"minutes": 0, "pages": 0, "sessions": 1}}


def test_done_and_streak():
    assert is_done("boolean", "build", 1, 1) and not is_done("boolean", "quit", 0, 1)
    assert is_done("metric", "build", 30, 30) and is_done("metric", "quit", 2, 3) and not is_done("metric", "quit", 4, 3)
    vals = {date(2026, 12, 3): 30, date(2026, 12, 4): 45, date(2026, 12, 5): 10}
    assert streak(vals, date(2026, 12, 5), "metric", "build", 30) == 2  # today not reached: up to yesterday
    assert streak(vals, date(2026, 12, 4), "metric", "build", 30) == 2
    assert streak(vals, date(2026, 12, 7), "metric", "build", 30) == 0


def test_habit_today_reading_comes_from_sessions():
    today = date(2026, 12, 5)
    reading_habit = {"id": "h1", "name": "Read 30 min", "kind": "metric", "target": 30, "unit": "min",
                     "autoLink": {"templateId": "negentropix.reading", "settings": {"minutes": 20}},
                     "days": [{"date": "2026-12-05", "value": 3}]}
    reading = {date(2026, 12, 5): {"minutes": 22, "pages": 9, "sessions": 1}, date(2026, 12, 4): {"minutes": 25, "pages": 1, "sessions": 1}}
    got = habit_today(reading_habit, today, reading)
    assert got["value"] == 22 and got["target"] == 20 and got["done"] and got["streak"] == 2
    assert [(h["date"], h["done"]) for h in got["history"]] == [("2026-12-04", True), ("2026-12-05", True)]
    water = {"id": "h2", "name": "Agua", "kind": "metric", "target": 8, "unit": "vasos", "days": [{"date": "2026-12-05", "value": 3}]}
    assert habit_today(water, today, None) | {} == {
        "id": "h2", "name": "Agua", "kind": "metric", "direction": "build", "target": 8.0, "unit": "vasos", "templateId": None,
        "value": 3.0, "done": False, "streak": 0, "history": [{"date": "2026-12-05", "value": 3.0, "done": False}]}
    old = {**water, "days": [{"date": "2026-11-05", "value": 8}, {"date": "2026-11-06", "value": 8}]}
    assert [h["date"] for h in habit_today(old, today, None)["history"]] == ["2026-11-06"]  # 30 days, today included
    meditate = {"id": "h3", "name": "Meditar", "kind": "boolean", "days": []}
    assert habit_today(meditate, today, None)["done"] is False


@needs_mongo
def test_sessions_daily_and_habits(client):
    s = {"id": "aaaaaaaa00000001", "doc": "d" * 32, "title": "Noches blancas", "start": ts(2026, 12, 5, 8), "end": ts(2026, 12, 5, 9),
         "secs": 1800, "pages": 20}
    r = client.post("/v1/reading/sessions", json={"sessions": [s, {**s, "id": "aaaaaaaa00000002", "start": ts(2026, 12, 4), "end": ts(2026, 12, 4, 13)}]}, headers=ME)
    assert r.json() == {"received": 2, "stored": 2}
    assert client.post("/v1/reading/sessions", json={"sessions": [s]}, headers=ME).json()["stored"] == 0  # retried upload
    assert client.post("/v1/reading/sessions", json={"sessions": [{**s, "id": "bad id"}]}, headers=ME).status_code == 422
    daily = client.get("/v1/reading/daily?from=2026-12-01&to=2026-12-06", headers=ME).json()
    assert daily == [{"date": "2026-12-04", "minutes": 30, "pages": 20, "sessions": 1},
                     {"date": "2026-12-05", "minutes": 30, "pages": 20, "sessions": 1}]
    assert client.get("/v1/reading/daily?from=2026-12-01&to=2026-12-06", headers=OTHER).json() == []
    assert client.get("/v1/reading/daily?from=2026-12-06&to=2026-12-01", headers=ME).status_code == 422

    habits = {"habits": [
        {"id": "h1", "name": "Read 30 min", "kind": "metric", "target": 30, "unit": "min",
         "autoLink": {"templateId": "negentropix.reading", "settings": {"minutes": 30}}, "days": []},
        {"id": "h2", "name": "Meditar", "kind": "boolean", "days": [{"date": datetime.now(BOG).date().isoformat(), "value": 1}]},
    ]}
    assert client.put("/v1/habits", json=habits, headers=ME).json() == {"habits": 2, "removed": 0}
    today = client.get("/v1/habits/today", headers=ME).json()
    assert [(h["name"], h["templateId"]) for h in today] == [("Read 30 min", "negentropix.reading"), ("Meditar", None)]
    assert today[1]["done"] is True
    assert client.put("/v1/habits", json={"habits": habits["habits"][:1]}, headers=ME).json()["removed"] == 1
    assert client.get("/v1/habits/today", headers=OTHER).json() == []


@needs_mongo
def test_one_day_from_the_widget(client):
    today = datetime.now(ZoneInfo("America/Bogota")).date()
    water = {"id": "w1", "name": "Water", "kind": "metric", "target": 8, "unit": "glasses",
             "days": [{"date": (today - timedelta(days=1)).isoformat(), "value": 8}, {"date": today.isoformat(), "value": 2}]}
    client.put("/v1/habits", json={"habits": [water]}, headers=ME)
    r = client.put(f"/v1/habits/w1/days/{today.isoformat()}", json={"value": 3}, headers=ME)
    assert r.status_code == 200 and r.json()["value"] == 3
    got = {h["id"]: h for h in client.get("/v1/habits/today", headers=ME).json()}["w1"]
    assert got["value"] == 3
    assert client.put(f"/v1/habits/w1/days/{today.isoformat()}", json={"value": 1}, headers=OTHER).status_code == 404
    assert client.put(f"/v1/habits/nope/days/{today.isoformat()}", json={"value": 1}, headers=ME).status_code == 404
    assert client.put(f"/v1/habits/w1/days/{today.isoformat()}", json={"value": -1}, headers=ME).status_code == 422
