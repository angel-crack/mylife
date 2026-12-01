"""Budget period settings and fixed expenses (paid via rules or by hand)."""

from tests.test_api import ME, MONGO_URI, OTHER, client, ingest, pytestmark  # noqa: F401
from tests.test_categories_rules import category

RENT = "Bancolombia: Pagaste $1,200,000.00 a INMOBILIARIA EJEMPLO desde tu producto 3153 el 01/12/2026 09:00:00."


def test_settings_default_and_update(client):
    assert client.get("/v1/money/settings", headers=ME).json() == {"startDay": 1, "overrides": {}}
    body = {"startDay": 25, "overrides": {"2026-12": "2026-11-28"}}
    assert client.put("/v1/money/settings", json=body, headers=ME).json() == body
    assert client.get("/v1/money/settings", headers=ME).json() == body
    assert client.get("/v1/money/settings", headers=OTHER).json()["startDay"] == 1  # per person
    assert client.put("/v1/money/settings", json={"startDay": 31}, headers=ME).status_code == 422
    assert client.put("/v1/money/settings", json={"overrides": {"2026-13": "2026-12-01"}}, headers=ME).status_code == 422


def test_fixed_expense_paid_by_rule(client):
    housing = category(client, "Housing")
    fixed = client.post("/v1/fixed-expenses", json={"name": "Arriendo", "amountMinor": 120_000_000, "categoryId": housing["id"], "dueDay": 1}, headers=ME)
    assert fixed.status_code == 201
    fixed = fixed.json()
    rule = client.post("/v1/rules", json={"categoryId": housing["id"], "fixedExpenseId": fixed["id"],
                                           "conditions": [{"field": "merchant", "op": "contains", "value": "inmobiliaria"}]}, headers=ME)
    assert rule.status_code == 201 and rule.json()["fixedExpenseId"] == fixed["id"]
    t = ingest(client, RENT).json()["transaction"]
    assert t["fixedExpenseId"] == fixed["id"] and t["categoryId"] == housing["id"]


def test_link_by_hand_and_delete_unlinks(client):
    fixed = client.post("/v1/fixed-expenses", json={"name": "Internet", "amountMinor": 9_000_000}, headers=ME).json()
    t = ingest(client, RENT).json()["transaction"]
    r = client.patch(f"/v1/transactions/{t['id']}", json={"fixedExpenseId": fixed["id"]}, headers=ME)
    assert r.json()["fixedExpenseId"] == fixed["id"]
    assert client.patch(f"/v1/transactions/{t['id']}", json={"fixedExpenseId": "nope"}, headers=ME).status_code == 422
    assert client.patch(f"/v1/fixed-expenses/{fixed['id']}", json={"amountMinor": 9_500_000}, headers=ME).json()["amountMinor"] == 9_500_000
    assert client.delete(f"/v1/fixed-expenses/{fixed['id']}", headers=OTHER).status_code == 404
    assert client.delete(f"/v1/fixed-expenses/{fixed['id']}", headers=ME).status_code == 204
    assert client.get("/v1/transactions", headers=ME).json()[0].get("fixedExpenseId") is None
    assert client.get("/v1/fixed-expenses", headers=ME).json() == []


def test_unlink_by_hand(client):
    fixed = client.post("/v1/fixed-expenses", json={"name": "Gym", "amountMinor": 8_900_000}, headers=ME).json()
    t = ingest(client, RENT).json()["transaction"]
    client.patch(f"/v1/transactions/{t['id']}", json={"fixedExpenseId": fixed["id"]}, headers=ME)
    assert client.patch(f"/v1/transactions/{t['id']}", json={"fixedExpenseId": None}, headers=ME).json()["fixedExpenseId"] is None


def test_rule_with_unknown_fixed_expense_is_rejected(client):
    c = category(client)
    r = client.post("/v1/rules", json={"categoryId": c["id"], "fixedExpenseId": "nope", "conditions": [{"field": "merchant", "value": "x"}]}, headers=ME)
    assert r.status_code == 422
