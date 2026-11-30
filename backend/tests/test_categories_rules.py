"""Categories, rules and hand edits, end to end against MongoDB (see test_api.py)."""

from tests.test_api import ME, MONGO_URI, OTHER, client, ingest, pytestmark  # noqa: F401  (fixture + skip marker)
from tests.test_parsers import BANCOLOMBIA_PURCHASE, OCCIDENTE_PURCHASE

PAYROLL = ("Bancolombia: Recibiste un pago por $4,321,000.50 de EMPRESA EJEMPLO SAS a tu cuenta AHORROS, el 08:15 a las 28/11/2026. "
           "¿Tienes dudas? Encuentranos aqui:6045109095. Estamos cerca")
INTERNATIONAL = "Bancolombia informa que la transferencia internacional fue depositada en tu cuenta de manera exitosa. Inquietudes al 018000931987."


def category(client, name="Food & Dining", **extra):
    r = client.post("/v1/categories", json={"name": name, "icon": "fork.knife", "color": "orange", **extra}, headers=ME)
    assert r.status_code == 201, r.text
    return r.json()


def test_category_crud_and_unique_names(client):
    c = category(client)
    assert client.post("/v1/categories", json={"name": "food & dining"}, headers=ME).status_code == 409
    r = client.patch(f"/v1/categories/{c['id']}", json={"name": "Restaurants", "color": "red"}, headers=ME)
    assert r.json()["name"] == "Restaurants" and r.json()["color"] == "red"
    assert client.get("/v1/categories", headers=OTHER).json() == []
    assert client.delete(f"/v1/categories/{c['id']}", headers=OTHER).status_code == 404
    assert client.delete(f"/v1/categories/{c['id']}", headers=ME).status_code == 204


def test_suggested_categories_are_added_once(client):
    first = client.post("/v1/categories/suggested", headers=ME).json()
    again = client.post("/v1/categories/suggested", headers=ME).json()
    assert len(first) == len(again) >= 10
    assert {c["kind"] for c in first} == {"expense", "income"}


def test_rule_categorizes_next_message_and_existing_ones(client):
    food = category(client)
    old = ingest(client, OCCIDENTE_PURCHASE).json()["transaction"]
    conds = [{"field": "merchant", "op": "equals", "value": "jota y p groumet"}]  # case-insensitive
    assert client.post("/v1/rules/preview", json={"conditions": conds}, headers=ME).json() == {"matching": 1, "changeable": 1}
    r = client.post("/v1/rules", json={"categoryId": food["id"], "conditions": conds, "merchantAlias": "Jota y P", "applyToExisting": True}, headers=ME)
    assert r.status_code == 201 and r.json()["applied"] == 1
    rule_id = r.json()["id"]
    listed = {t["id"]: t for t in client.get("/v1/transactions", headers=ME).json()}
    assert listed[old["id"]]["categoryId"] == food["id"] and listed[old["id"]]["categorySource"] == "rule"
    assert listed[old["id"]]["merchantAlias"] == "Jota y P"

    # The next message from the same merchant is categorized on arrival.
    new = ingest(client, "Ud realizo una compra en JOTA Y P GROUMET por $12.000.T. Credencial *4960, 2026/11/30, 13:00.").json()["transaction"]
    assert new["categoryId"] == food["id"] and new["ruleId"] == rule_id


def test_hand_picked_category_wins_over_rules(client):
    food, shopping = category(client), category(client, "Shopping")
    t = ingest(client, BANCOLOMBIA_PURCHASE).json()["transaction"]
    r = client.patch(f"/v1/transactions/{t['id']}", json={"categoryId": shopping["id"]}, headers=ME)
    assert r.json()["categorySource"] == "manual"
    conds = [{"field": "institution", "op": "equals", "value": "Bancolombia"}]
    assert client.post("/v1/rules/preview", json={"conditions": conds}, headers=ME).json() == {"matching": 1, "changeable": 0}
    r = client.post("/v1/rules", json={"categoryId": food["id"], "conditions": conds, "applyToExisting": True}, headers=ME)
    assert r.json()["applied"] == 0
    assert client.get("/v1/transactions", headers=ME).json()[0]["categoryId"] == shopping["id"]


def test_newest_rule_wins_and_delete_category_cleans_up(client):
    food, other = category(client), category(client, "Other")
    broad = [{"field": "institution", "op": "equals", "value": "Banco de Occidente"}]
    narrow = [{"field": "merchant", "op": "contains", "value": "groumet"}]
    client.post("/v1/rules", json={"categoryId": other["id"], "conditions": broad}, headers=ME)
    client.post("/v1/rules", json={"categoryId": food["id"], "conditions": narrow}, headers=ME)
    t = ingest(client, OCCIDENTE_PURCHASE).json()["transaction"]
    assert t["categoryId"] == food["id"]  # the newer, more specific rule is on top
    assert client.delete(f"/v1/categories/{food['id']}", headers=ME).status_code == 204
    assert len(client.get("/v1/rules", headers=ME).json()) == 1
    assert client.get("/v1/transactions", headers=ME).json()[0].get("categoryId") is None


def test_rule_needs_an_owned_category(client):
    r = client.post("/v1/rules", json={"categoryId": "nope", "conditions": [{"field": "merchant", "value": "x"}]}, headers=ME)
    assert r.status_code == 422


def test_payroll_is_income(client):
    t = ingest(client, PAYROLL).json()["transaction"]
    assert t["parser"] == "bancolombia.payment_received" and t["kind"] == "income" and t["direction"] == "in"
    assert t["amountMinor"] == 432_100_050 and t["merchant"] == "EMPRESA EJEMPLO SAS"
    assert t["occurredAt"].startswith("2026-11-28T13:15:00")


def test_international_transfer_needs_amount_typed_by_hand(client):
    t = ingest(client, INTERNATIONAL).json()["transaction"]
    assert t["parsed"] is True and t["needsAmount"] is True and t["amountMinor"] is None and t["direction"] == "in"
    r = client.patch(f"/v1/transactions/{t['id']}", json={"amountMinor": 250_000_000}, headers=ME)
    assert r.json()["amountMinor"] == 250_000_000 and r.json()["needsAmount"] is False
    # A second deposit notice is a separate transfer, not a duplicate (no amount to compare).
    assert ingest(client, INTERNATIONAL + " ").json()["duplicate"] is True  # same text → same message
    assert ingest(client, INTERNATIONAL.replace("exitosa", "exitosa hoy")).json()["duplicate"] is False


def test_clear_category(client):
    food = category(client)
    t = ingest(client, BANCOLOMBIA_PURCHASE).json()["transaction"]
    client.patch(f"/v1/transactions/{t['id']}", json={"categoryId": food["id"]}, headers=ME)
    r = client.patch(f"/v1/transactions/{t['id']}", json={"categoryId": None}, headers=ME)
    assert r.json()["categoryId"] is None and r.json()["categorySource"] is None


def test_reparse_fills_in_old_unrecognized_messages(client):
    from app.config import get_settings
    from app.reparse import reparse

    food = category(client, "Salary", kind="income")
    client.post("/v1/rules", json={"categoryId": food["id"], "conditions": [{"field": "merchant", "value": "EMPRESA EJEMPLO SAS"}]}, headers=ME)
    t = ingest(client, PAYROLL).json()["transaction"]
    db = client.app.state.db
    # Pretend it arrived before the payroll parser existed.
    client.portal.call(_mark_unparsed, db, t["id"])
    counts = client.portal.call(reparse, db, get_settings())
    assert counts == {"bancolombia.payment_received": 1}
    again = client.get("/v1/transactions", headers=ME).json()[0]
    assert again["parsed"] is True and again["amountMinor"] == 432_100_050 and again["categoryId"] == food["id"]


async def _mark_unparsed(db, tx_id):
    await db.transactions.update_one({"_id": tx_id}, {"$set": {"parsed": False}, "$unset": {"amountMinor": "", "categoryId": "", "ruleId": "", "categorySource": ""}})


def search(client, conditions, **extra):
    r = client.post("/v1/transactions/search", json={"conditions": conditions, **extra}, headers=ME)
    assert r.status_code == 200, r.text
    return r.json()


def test_search_and_bulk_categorize(client):
    food = category(client)
    a = ingest(client, OCCIDENTE_PURCHASE).json()["transaction"]  # 96.000 JOTA Y P GROUMET
    b = ingest(client, BANCOLOMBIA_PURCHASE).json()["transaction"]  # 5.049 STO 066 JARDIN DEL R
    c = ingest(client, PAYROLL).json()["transaction"]

    assert search(client, [{"field": "text", "op": "contains", "value": "groumet"}])["total"] == 1
    assert search(client, [{"field": "institution", "op": "equals", "value": "bancolombia"}])["total"] == 2
    # OR across fields, AND with an amount range.
    found = search(client, [{"field": "merchant", "op": "contains", "value": "jardin"},
                            {"field": "merchant", "op": "contains", "value": "jota"}], match="any")
    assert {t["id"] for t in found["transactions"]} == {a["id"], b["id"]}
    assert search(client, [{"field": "amount", "op": "greaterThan", "value": "50.000"},
                           {"field": "direction", "op": "equals", "value": "out"}])["total"] == 1
    assert search(client, [{"field": "text", "op": "notContains", "value": "bancolombia"}])["total"] == 1
    assert search(client, [])["total"] == 3  # no filter: everything

    r = client.post("/v1/transactions/bulk", json={"ids": [a["id"], b["id"]], "categoryId": food["id"]}, headers=ME)
    assert r.json() == {"updated": 2}
    assert search(client, [], uncategorizedOnly=True)["transactions"][0]["id"] == c["id"]
    listed = {t["id"]: t for t in client.get("/v1/transactions", headers=ME).json()}
    assert listed[a["id"]]["categorySource"] == "manual"

    # Someone else's ids are not touched; clearing works.
    assert client.post("/v1/transactions/bulk", json={"ids": [a["id"]], "categoryId": None}, headers=OTHER).json() == {"updated": 0}
    assert client.post("/v1/transactions/bulk", json={"ids": [a["id"]], "categoryId": None}, headers=ME).json() == {"updated": 1}


def test_bad_condition_combinations_are_rejected(client):
    r = client.post("/v1/transactions/search", json={"conditions": [{"field": "merchant", "op": "greaterThan", "value": "5"}]}, headers=ME)
    assert r.status_code == 422
    r = client.post("/v1/transactions/search", json={"conditions": [{"field": "amount", "op": "contains", "value": "5"}]}, headers=ME)
    assert r.status_code == 422


def test_reparse_hides_stored_ads(client):
    from app.config import get_settings
    from app.reparse import reparse

    ad = "Banco de Occidente: Inscribete al Club y recibe cashback. Aplican TyC: https://example.com/y"
    client.portal.call(_insert_unparsed, client.app.state.db, ad)
    assert len(client.get("/v1/transactions", headers=ME).json()) == 1
    assert client.portal.call(reparse, client.app.state.db, get_settings()) == {"hidden (promotion)": 1}
    assert client.get("/v1/transactions", headers=ME).json() == []


async def _insert_unparsed(db, body):
    from datetime import UTC, datetime
    now = datetime.now(UTC)
    await db.transactions.insert_one({"_id": "ad1", "ownerSub": "dev|me@example.com", "source": "sms", "sender": None, "body": body,
                                      "bodyHash": "ad1", "receivedAt": now, "parsed": False, "excluded": False, "createdAt": now})
