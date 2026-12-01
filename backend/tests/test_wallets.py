"""Wallets and putting transactions in a wallet by hand."""

from tests.test_api import ME, MONGO_URI, OTHER, client, ingest, pytestmark  # noqa: F401
from tests.test_parsers import OCCIDENTE_PURCHASE


def wallet(client, name="Occidente", kind="bank", sources=None, headers=ME):
    r = client.post("/v1/wallets", json={"name": name, "kind": kind, "sources": sources or []}, headers=headers)
    assert r.status_code == 201, r.text
    return r.json()


def test_wallet_crud(client):
    w = wallet(client, sources=[{"field": "institution", "value": "Banco de Occidente"}, {"field": "instrumentLast4", "value": "4960"}])
    assert [s["field"] for s in w["sources"]] == ["institution", "instrumentLast4"]
    r = client.patch(f"/v1/wallets/{w['id']}", json={"name": "Occi", "sources": []}, headers=ME)
    assert r.json()["name"] == "Occi" and r.json()["sources"] == []
    assert client.get("/v1/wallets", headers=OTHER).json() == []
    assert client.post("/v1/wallets", json={"name": "x", "sources": [{"field": "body", "value": "x"}]}, headers=ME).status_code == 422
    assert client.delete(f"/v1/wallets/{w['id']}", headers=OTHER).status_code == 404
    assert client.delete(f"/v1/wallets/{w['id']}", headers=ME).status_code == 204


def test_cash_entry_and_moving_a_transaction(client):
    cash = wallet(client, "Efectivo", "cash")
    other = wallet(client, "Occidente")
    t = client.post("/v1/transactions", json={"amountMinor": 500_000, "description": "Taxi", "walletId": cash["id"]}, headers=ME).json()
    assert t["walletId"] == cash["id"]
    assert client.post("/v1/transactions", json={"amountMinor": 1, "description": "x", "walletId": "nope"}, headers=ME).status_code == 422
    b = ingest(client, OCCIDENTE_PURCHASE).json()["transaction"]
    assert b["walletId"] is None  # matched by sources in the app
    assert client.patch(f"/v1/transactions/{b['id']}", json={"walletId": other["id"]}, headers=ME).json()["walletId"] == other["id"]
    # Deleting the wallet sends its hand-placed transactions back to source matching.
    client.delete(f"/v1/wallets/{other['id']}", headers=ME)
    assert {x["id"]: x.get("walletId") for x in client.get("/v1/transactions", headers=ME).json()}[b["id"]] is None
    assert client.patch(f"/v1/transactions/{b['id']}", json={"walletId": None}, headers=ME).json()["walletId"] is None
