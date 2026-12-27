"""Projects and the transactions paid from them."""

from tests.test_api import ME, OTHER, client, pytestmark  # noqa: F401

TRIP = {"name": "Trip", "targetMinor": 300_000_000, "startMinor": 0, "dueDate": "2027-06-24", "setAside": {"2026-12": 30_000_000},
        "costs": [{"name": "Flights", "amountMinor": 110_000_000}], "endedIn": None}


def make(client, **extra):
    r = client.post("/v1/projects", json={**TRIP, **extra}, headers=ME)
    assert r.status_code == 201, r.text
    return r.json()


def spend(client, **extra):
    return client.post("/v1/transactions", json={"amountMinor": 5_000_000, "description": "Hostel", **extra}, headers=ME).json()


def test_project_crud_and_per_person(client):
    p = make(client, name="  Trip ")
    assert {k: p[k] for k in TRIP} == TRIP
    changed = {**TRIP, "name": "Cartagena", "dueDate": None, "setAside": {"2026-12": 0, "2027-01": 30_000_000}, "endedIn": "2027-02"}
    r = client.put(f"/v1/projects/{p['id']}", json=changed, headers=ME)
    assert {k: r.json()[k] for k in changed} == changed
    assert [x["name"] for x in client.get("/v1/projects", headers=ME).json()] == ["Cartagena"]
    assert client.get("/v1/projects", headers=OTHER).json() == []
    assert client.put(f"/v1/projects/{p['id']}", json=changed, headers=OTHER).status_code == 404
    assert client.delete(f"/v1/projects/{p['id']}", headers=OTHER).status_code == 404
    assert client.delete(f"/v1/projects/{p['id']}", headers=ME).status_code == 204


def test_project_rejects_bad_data(client):
    for bad in ({"name": " "}, {"targetMinor": 0}, {"startMinor": -1}, {"setAside": {}}, {"setAside": {"2026-13": 1}}, {"setAside": {"2026-12": -1}},
                {"endedIn": "soon"}, {"costs": [{"name": "Flights", "amountMinor": 0}]}):
        assert client.post("/v1/projects", json={**TRIP, **bad}, headers=ME).status_code == 422, bad


def test_linking_transactions(client):
    p, t = make(client), spend(client)
    spend(client)
    url = f"/v1/transactions/{t['id']}"
    assert client.patch(url, json={"projectId": "nope"}, headers=ME).status_code == 422
    assert client.patch(url, json={"projectId": p["id"]}, headers=ME).json()["projectId"] == p["id"]
    assert [x["id"] for x in client.get("/v1/transactions?inProject=true", headers=ME).json()] == [t["id"]]
    assert client.patch(url, json={"projectId": None}, headers=ME).json()["projectId"] is None
    assert client.get("/v1/transactions?inProject=true", headers=ME).json() == []


def test_a_transaction_pays_a_project_or_a_fixed_expense_not_both(client):
    p, t = make(client), spend(client)
    fixed = client.post("/v1/fixed-expenses", json={"name": "Rent", "amountMinor": 100}, headers=ME).json()
    url = f"/v1/transactions/{t['id']}"
    links = lambda r: (r.json()["projectId"], r.json()["fixedExpenseId"])  # noqa: E731
    assert links(client.patch(url, json={"fixedExpenseId": fixed["id"]}, headers=ME)) == (None, fixed["id"])
    assert links(client.patch(url, json={"projectId": p["id"]}, headers=ME)) == (p["id"], None)
    assert links(client.patch(url, json={"fixedExpenseId": fixed["id"]}, headers=ME)) == (None, fixed["id"])
    assert links(client.patch(url, json={"fixedExpenseId": fixed["id"], "projectId": p["id"]}, headers=ME)) == (p["id"], None)


def test_someone_elses_project_cannot_be_used(client):
    theirs = client.post("/v1/projects", json=TRIP, headers=OTHER).json()
    t = spend(client)
    assert client.patch(f"/v1/transactions/{t['id']}", json={"projectId": theirs["id"]}, headers=ME).status_code == 422


def test_deleting_a_project_keeps_its_transactions(client):
    p, t = make(client), spend(client)
    client.patch(f"/v1/transactions/{t['id']}", json={"projectId": p["id"]}, headers=ME)
    client.delete(f"/v1/projects/{p['id']}", headers=ME)
    (kept,) = client.get("/v1/transactions", headers=ME).json()
    assert kept["id"] == t["id"] and kept["projectId"] is None


def test_merging_duplicates_keeps_the_project(client):
    p, a, b = make(client), spend(client), spend(client)
    client.patch(f"/v1/transactions/{a['id']}", json={"projectId": p["id"]}, headers=ME)
    r = client.post(f"/v1/transactions/{a['id']}/merge", json={"intoId": b["id"]}, headers=ME)
    assert r.json()["kept"]["projectId"] == p["id"]
