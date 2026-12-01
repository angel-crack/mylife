"""People, debts, splitting a purchase and payments back."""

from tests.test_api import ME, MONGO_URI, OTHER, client, ingest, pytestmark  # noqa: F401
from tests.test_parsers import BANCOLOMBIA_PURCHASE, BANCOLOMBIA_TRANSFER


def person(client, name, headers=ME):
    r = client.post("/v1/people", json={"name": name}, headers=headers)
    assert r.status_code == 201, r.text
    return r.json()


def test_people_crud(client):
    juan = person(client, "Juan")
    assert client.patch(f"/v1/people/{juan['id']}", json={"emoji": "🧔"}, headers=ME).json()["emoji"] == "🧔"
    assert client.get("/v1/people", headers=OTHER).json() == []
    client.post("/v1/debts", json={"personId": juan["id"], "direction": "iOwe", "description": "Lunch", "amountMinor": 100}, headers=ME)
    assert client.delete(f"/v1/people/{juan['id']}", headers=ME).status_code == 204
    assert client.get("/v1/debts", headers=ME).json() == []


def test_split_and_settle_oldest_first(client):
    juan, ana = person(client, "Juan"), person(client, "Ana")
    purchase = ingest(client, BANCOLOMBIA_PURCHASE).json()["transaction"]  # 504.900
    debts = client.post("/v1/debts/split", json={
        "transactionId": purchase["id"], "description": "Mercado",
        "shares": [{"personId": juan["id"], "amountMinor": 168_300}, {"personId": ana["id"], "amountMinor": 168_300}],
    }, headers=ME).json()
    assert [d["remainingMinor"] for d in debts] == [168_300, 168_300]
    assert debts[0]["at"] == purchase["occurredAt"]
    later = client.post("/v1/debts", json={"personId": juan["id"], "direction": "owedToMe", "description": "Taxi",
                                           "amountMinor": 20_000, "at": "2030-01-01T00:00:00Z"}, headers=ME).json()
    # Juan sends a transfer that covers the purchase share and part of the taxi.
    transfer = ingest(client, BANCOLOMBIA_TRANSFER).json()["transaction"]
    r = client.post(f"/v1/people/{juan['id']}/settle", json={"direction": "owedToMe", "amountMinor": 178_300, "transactionId": transfer["id"]}, headers=ME).json()
    assert [(d["description"], d["remainingMinor"], d["settled"]) for d in r["debts"]] == [("Mercado", 0, True), ("Taxi", 10_000, False)]
    assert r["leftoverMinor"] == 0
    over = client.post(f"/v1/people/{juan['id']}/settle", json={"direction": "owedToMe", "amountMinor": 15_000}, headers=ME).json()
    assert over["leftoverMinor"] == 5_000
    # Removing a payment opens the debt again.
    taxi = next(d for d in client.get("/v1/debts", headers=ME).json() if d["id"] == later["id"])
    assert taxi["settled"]
    taxi = client.delete(f"/v1/debts/{taxi['id']}/payments/{taxi['payments'][-1]['id']}", headers=ME).json()
    assert taxi["remainingMinor"] == 10_000
    assert client.post(f"/v1/debts/{taxi['id']}/payments", json={"amountMinor": 10_000}, headers=ME).json()["settled"]
    assert client.post(f"/v1/people/{juan['id']}/settle", json={"direction": "owedToMe", "amountMinor": 1}, headers=OTHER).status_code == 422


def test_debt_validation_and_edit(client):
    juan = person(client, "Juan")
    bad = {"personId": "nope", "direction": "iOwe", "description": "x", "amountMinor": 1}
    assert client.post("/v1/debts", json=bad, headers=ME).status_code == 422
    assert client.post("/v1/debts", json={**bad, "personId": juan["id"], "transactionId": "nope"}, headers=ME).status_code == 422
    d = client.post("/v1/debts", json={**bad, "personId": juan["id"], "note": "hi"}, headers=ME).json()
    d = client.patch(f"/v1/debts/{d['id']}", json={"amountMinor": 5_000, "note": None}, headers=ME).json()
    assert d["amountMinor"] == 5_000 and d["note"] is None
    assert client.delete(f"/v1/debts/{d['id']}", headers=OTHER).status_code == 404
    assert client.delete(f"/v1/debts/{d['id']}", headers=ME).status_code == 204
