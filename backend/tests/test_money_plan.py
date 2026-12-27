"""The plan: expected income and a budget per category."""

from tests.test_api import ME, OTHER, client, pytestmark  # noqa: F401
from tests.test_categories_rules import category

EMPTY = {"incomeMinor": None, "earlyDays": 4, "budgets": []}


def test_plan_default_update_and_per_person(client):
    assert client.get("/v1/money/plan", headers=ME).json() == EMPTY
    food = category(client, "Food")
    body = {"incomeMinor": 465_000_000, "earlyDays": 3, "budgets": [{"categoryId": food["id"], "amountMinor": 80_000_000}]}
    assert client.put("/v1/money/plan", json=body, headers=ME).json() == body
    assert client.get("/v1/money/plan", headers=ME).json() == body
    assert client.get("/v1/money/plan", headers=OTHER).json() == EMPTY
    # Back to the app's own estimate.
    assert client.put("/v1/money/plan", json={**body, "incomeMinor": None}, headers=ME).json()["incomeMinor"] is None


def test_plan_rejects_bad_budgets(client):
    food = category(client, "Food")
    one = {"categoryId": food["id"], "amountMinor": 100}
    assert client.put("/v1/money/plan", json={"budgets": [one, one]}, headers=ME).status_code == 422
    assert client.put("/v1/money/plan", json={"budgets": [{**one, "amountMinor": 0}]}, headers=ME).status_code == 422
    assert client.put("/v1/money/plan", json={"budgets": [{**one, "categoryId": "nope"}]}, headers=ME).status_code == 422
    assert client.put("/v1/money/plan", json={"budgets": [one]}, headers=OTHER).status_code == 422  # someone else's category
    assert client.get("/v1/money/plan", headers=ME).json() == EMPTY


def test_deleting_a_category_removes_its_budget(client):
    food, fun = category(client, "Food"), category(client, "Fun")
    client.put("/v1/money/plan", json={"budgets": [{"categoryId": c["id"], "amountMinor": 100} for c in (food, fun)]}, headers=ME)
    assert client.delete(f"/v1/categories/{food['id']}", headers=ME).status_code == 204
    assert [b["categoryId"] for b in client.get("/v1/money/plan", headers=ME).json()["budgets"]] == [fun["id"]]
