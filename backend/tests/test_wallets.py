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


def test_types_and_credit_fields(client):
    legacy = wallet(client, "Old", "bank")
    assert legacy["kind"] == "debit"
    card = client.post("/v1/wallets", json={"name": "Visa", "kind": "credit", "creditLimitMinor": 1_000_000_00, "cutoffDay": 15, "dueDay": 30}, headers=ME).json()
    assert (card["kind"], card["creditLimitMinor"], card["cutoffDay"], card["dueDay"]) == ("credit", 1_000_000_00, 15, 30)
    r = client.patch(f"/v1/wallets/{card['id']}", json={"dueDay": None, "cutoffDay": 20}, headers=ME).json()
    assert r["dueDay"] is None and r["cutoffDay"] == 20 and r["creditLimitMinor"] == 1_000_000_00
    assert client.post("/v1/wallets", json={"name": "x", "kind": "credit", "cutoffDay": 40}, headers=ME).status_code == 422
    kinds = [w["kind"] for w in client.get("/v1/wallets", headers=ME).json()]
    assert kinds == ["debit", "credit"]


def test_card_keeps_its_interest_and_last_statement(client):
    statement = {"cutoff": "2026-11-15", "due": "2026-12-03", "paymentMinor": 500_000_00, "deferredMinor": 240_000_00, "installmentsMinor": 10_000_00}
    card = client.post("/v1/wallets", json={"name": "Visa", "kind": "credit", "interestRate": 28.5, "monthlyFeesMinor": 30_000_00, "statement": statement}, headers=ME).json()
    assert (card["interestRate"], card["monthlyFeesMinor"], card["statement"]) == (28.5, 30_000_00, statement)
    # Changing something else keeps them; a new statement replaces the old one; null clears it.
    url = f"/v1/wallets/{card['id']}"
    assert client.patch(url, json={"name": "Visa Gold"}, headers=ME).json()["statement"] == statement
    newer = client.patch(url, json={"statement": {"cutoff": "2026-12-15", "paymentMinor": 1}}, headers=ME).json()["statement"]
    assert newer == {"cutoff": "2026-12-15", "due": None, "paymentMinor": 1, "deferredMinor": 0, "installmentsMinor": 0}
    cleared = client.patch(url, json={"statement": None, "interestRate": None}, headers=ME).json()
    assert cleared["statement"] is None and cleared["interestRate"] is None and cleared["monthlyFeesMinor"] == 30_000_00
    assert client.patch(url, json={"interestRate": 130}, headers=ME).status_code == 422
    assert client.patch(url, json={"statement": {"cutoff": "nope", "paymentMinor": 1}}, headers=ME).status_code == 422
    # Wallets saved before this existed simply don't have them.
    assert wallet(client, "Old", "debit")["statement"] is None


def test_balance_check_ins_record_the_difference(client):
    card = wallet(client, "Visa", "credit")
    w = client.post(f"/v1/wallets/{card['id']}/balance", json={"amountMinor": 800_000_00, "at": "2026-11-01T12:00:00Z"}, headers=ME).json()
    assert w["balance"]["amountMinor"] == 800_000_00
    # The app expected 900.000 available after a payment; the bank says 870.000: 30.000 of interest.
    w = client.post(f"/v1/wallets/{card['id']}/balance", json={"amountMinor": 870_000_00, "expectedMinor": 900_000_00}, headers=ME).json()
    assert w["balance"]["amountMinor"] == 870_000_00
    adj = client.get(f"/v1/wallets/{card['id']}/adjustments", headers=ME).json()
    assert [a["differenceMinor"] for a in adj] == [-30_000_00, None]
    assert len(client.get("/v1/wallets/adjustments/all", headers=ME).json()) == 2
    assert client.get("/v1/wallets/adjustments/all", headers=OTHER).json() == []
    # Only the latest can be undone, and it brings the previous balance back.
    assert client.delete(f"/v1/wallets/{card['id']}/adjustments/{adj[1]['id']}", headers=ME).status_code == 409
    w = client.delete(f"/v1/wallets/{card['id']}/adjustments/{adj[0]['id']}", headers=ME).json()
    assert w["balance"]["amountMinor"] == 800_000_00
    w = client.delete(f"/v1/wallets/{card['id']}/adjustments/{adj[1]['id']}", headers=ME).json()
    assert w["balance"] is None
    assert client.post(f"/v1/wallets/{card['id']}/balance", json={"amountMinor": 1}, headers=OTHER).status_code == 404


def test_transfer_between_wallets_is_not_spending(client):
    debit = wallet(client, "Bancolombia")
    card = wallet(client, "Visa", "credit")
    t = ingest(client, OCCIDENTE_PURCHASE).json()["transaction"]
    r = client.patch(f"/v1/transactions/{t['id']}", json={"transferWalletId": card["id"]}, headers=ME).json()
    assert r["transferWalletId"] == card["id"] and r["excluded"] is True
    assert client.patch(f"/v1/transactions/{t['id']}", json={"transferWalletId": "nope"}, headers=ME).status_code == 422
    r = client.patch(f"/v1/transactions/{t['id']}", json={"transferWalletId": None}, headers=ME).json()
    assert r["transferWalletId"] is None and r["excluded"] is False
    client.patch(f"/v1/transactions/{t['id']}", json={"transferWalletId": card["id"]}, headers=ME)
    client.delete(f"/v1/wallets/{card['id']}", headers=ME)
    assert client.get("/v1/transactions", headers=ME).json()[0]["transferWalletId"] is None
    assert debit
