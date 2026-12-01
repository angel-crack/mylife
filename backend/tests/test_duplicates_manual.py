"""Possible duplicates, merge/undo, soft delete and entries made by hand."""

from tests.test_api import ME, MONGO_URI, OTHER, client, pytestmark  # noqa: F401  (fixture + skip marker)
from tests.test_categories_rules import category

A = "Ud realizo una compra en CAFE UNO por $9.000.T. Credencial *4960, 2026/11/29, 08:00."
B = "Ud realizo una compra en CAFE UNO S.A.S por $9.000.T. Credencial *4960, 2026/11/29, 08:00."


def send(client, body, at, sender="85722", headers=ME):
    r = client.post("/v1/transactions/ingest", json={"source": "sms", "body": body, "sender": sender, "receivedAt": at}, headers=headers)
    assert r.status_code in (200, 201), r.text
    return r.json()["transaction"]


def listed(client):
    return {t["id"]: t for t in client.get("/v1/transactions", headers=ME).json()}


def test_same_amount_same_sender_within_15s_is_flagged(client):
    a = send(client, A, "2026-11-29T13:00:00Z")
    b = send(client, B, "2026-11-29T13:00:12Z")
    assert b["dupStatus"] == "suspected"
    txs = listed(client)
    assert txs[a["id"]]["dupGroup"] == txs[b["id"]]["dupGroup"] is not None
    groups = client.get("/v1/transactions/duplicates", headers=ME).json()
    assert len(groups) == 1 and [t["id"] for t in groups[0]["transactions"]] == [a["id"], b["id"]]


def test_not_flagged_outside_window_or_other_sender(client):
    send(client, A, "2026-11-29T13:00:00Z")
    assert send(client, B, "2026-11-29T13:00:20Z").get("dupStatus") is None  # 20 s later
    c = "Ud realizo una compra en CAFE TRES por $9.000.T. Credencial *4960, 2026/11/29, 08:00."
    assert send(client, c, "2026-11-29T13:00:05Z", sender="85224").get("dupStatus") is None  # other number
    assert client.get("/v1/transactions/duplicates", headers=ME).json() == []


def test_keep_one_removes_the_other_and_it_cannot_come_back(client):
    food = category(client)
    a = send(client, A, "2026-11-29T13:00:00Z")
    b = send(client, B, "2026-11-29T13:00:03Z")
    client.patch(f"/v1/transactions/{b['id']}", json={"categoryId": food["id"], "note": "desayuno"}, headers=ME)
    group = client.get("/v1/transactions/duplicates", headers=ME).json()[0]["group"]
    assert client.post(f"/v1/transactions/duplicates/{group}/resolve", json={"keepId": a["id"]}, headers=ME).json() == {"removed": 1}
    txs = listed(client)
    assert list(txs) == [a["id"]]
    assert txs[a["id"]]["categoryId"] == food["id"] and txs[a["id"]]["note"] == "desayuno"  # inherited
    assert txs[a["id"]]["dupGroup"] is None
    # The bank re-sends the removed message: still one transaction.
    assert client.post("/v1/transactions/ingest", json={"source": "sms", "body": B, "sender": "85722"}, headers=ME).json()["duplicate"] is True
    assert len(listed(client)) == 1


def test_not_duplicates_keeps_both_and_scan_respects_it(client):
    send(client, A, "2026-11-29T13:00:00Z")
    send(client, B, "2026-11-29T13:00:03Z")
    group = client.get("/v1/transactions/duplicates", headers=ME).json()[0]["group"]
    assert client.post(f"/v1/transactions/duplicates/{group}/resolve", json={"keepId": None}, headers=ME).json() == {"removed": 0}
    assert len(listed(client)) == 2 and client.get("/v1/transactions/duplicates", headers=ME).json() == []
    assert client.post("/v1/transactions/duplicates/scan", headers=ME).json() == {"groups": 0}


def test_scan_finds_pairs_stored_before(client):
    a = send(client, A, "2026-11-29T13:00:00Z")
    b = send(client, B, "2026-11-29T13:00:04Z")
    # Pretend they were imported before suspects existed.
    client.portal.call(_clear_flags, client.app.state.db)
    assert client.get("/v1/transactions/duplicates", headers=ME).json() == []
    assert client.post("/v1/transactions/duplicates/scan", headers=ME).json() == {"groups": 1}
    assert {t["id"] for t in client.get("/v1/transactions/duplicates", headers=ME).json()[0]["transactions"]} == {a["id"], b["id"]}


async def _clear_flags(db):
    await db.transactions.update_many({}, {"$unset": {"dupGroup": "", "dupStatus": ""}})


def test_drag_merge_and_undo(client):
    a = send(client, A, "2026-11-29T13:00:00Z")
    c = send(client, "Ud realizo una compra en OTRO por $1.000.T. Credencial *4960, 2026/11/29, 09:00.", "2026-11-29T14:00:00Z")
    r = client.post(f"/v1/transactions/{c['id']}/merge", json={"intoId": a["id"]}, headers=ME)
    assert r.status_code == 200 and r.json()["removed"]["mergedInto"] == a["id"]
    assert list(listed(client)) == [a["id"]]
    assert client.post(f"/v1/transactions/{c['id']}/merge", json={"intoId": a["id"]}, headers=ME).status_code == 404  # already gone
    assert client.post(f"/v1/transactions/{c['id']}/restore", headers=ME).status_code == 200
    assert set(listed(client)) == {a["id"], c["id"]}
    assert client.post(f"/v1/transactions/{a['id']}/merge", json={"intoId": a["id"]}, headers=ME).status_code == 404
    assert client.post(f"/v1/transactions/{a['id']}/merge", json={"intoId": c["id"]}, headers=OTHER).status_code == 404


def test_delete_is_soft_and_restorable(client):
    a = send(client, A, "2026-11-29T13:00:00Z")
    assert client.delete(f"/v1/transactions/{a['id']}", headers=ME).status_code == 204
    assert listed(client) == {}
    assert client.post("/v1/transactions/search", json={"conditions": []}, headers=ME).json()["total"] == 0
    assert client.post(f"/v1/transactions/{a['id']}/restore", headers=ME).json()["id"] == a["id"]


def test_manual_cash_entry(client):
    food = category(client)
    r = client.post("/v1/transactions", json={"amountMinor": 1_500_000, "direction": "out", "description": "Almuerzo",
                                              "occurredAt": "2026-11-30T17:30:00Z", "categoryId": food["id"], "note": "efectivo"}, headers=ME)
    assert r.status_code == 201
    t = r.json()
    assert t["source"] == "manual" and t["instrumentType"] == "cash" and t["institution"] == "Cash"
    assert t["merchant"] == "Almuerzo" and t["categorySource"] == "manual" and t["amountMinor"] == 1_500_000
    # Editable: description, amount, direction, date.
    r = client.patch(f"/v1/transactions/{t['id']}", json={"description": "Almuerzo con equipo", "amountMinor": 2_000_000, "direction": "in"}, headers=ME)
    assert r.json()["merchant"] == "Almuerzo con equipo" and r.json()["amountMinor"] == 2_000_000 and r.json()["kind"] == "income"
    # Two identical cash entries are both kept (no message to dedupe on, never "suspected").
    again = client.post("/v1/transactions", json={"amountMinor": 1_500_000, "description": "Almuerzo"}, headers=ME).json()
    assert again.get("dupStatus") is None and len(listed(client)) == 2


def test_manual_entry_uses_rules_when_no_category(client):
    food = category(client)
    client.post("/v1/rules", json={"categoryId": food["id"], "conditions": [{"field": "merchant", "op": "contains", "value": "almuerzo"}]}, headers=ME)
    t = client.post("/v1/transactions", json={"amountMinor": 1_000_000, "description": "Almuerzo"}, headers=ME).json()
    assert t["categoryId"] == food["id"] and t["categorySource"] == "rule"


def test_description_only_for_manual(client):
    a = send(client, A, "2026-11-29T13:00:00Z")
    assert client.patch(f"/v1/transactions/{a['id']}", json={"description": "x"}, headers=ME).status_code == 422


def test_deleted_message_sent_again_is_restored_with_current_rules(client):
    a = send(client, A, "2026-11-29T13:00:00Z")
    assert client.delete(f"/v1/transactions/{a['id']}", headers=ME).status_code == 204
    deleted = client.get("/v1/transactions/deleted", headers=ME).json()
    assert [t["id"] for t in deleted] == [a["id"]]
    food = category(client)
    client.post("/v1/rules", json={"categoryId": food["id"], "conditions": [{"field": "merchant", "op": "contains", "value": "cafe"}]}, headers=ME)
    r = client.post("/v1/transactions/ingest", json={"source": "sms", "body": A, "sender": "85722"}, headers=ME)
    assert r.status_code == 201 and r.json()["duplicate"] is False
    assert r.json()["transaction"]["id"] == a["id"] and r.json()["transaction"]["categoryId"] == food["id"]
    assert list(listed(client)) == [a["id"]]
    assert client.get("/v1/transactions/deleted", headers=ME).json() == []


def test_merged_duplicate_sent_again_stays_out(client):
    a = send(client, A, "2026-11-29T13:00:00Z")
    b = send(client, B, "2026-11-29T13:00:03Z")
    client.post(f"/v1/transactions/{b['id']}/merge", json={"intoId": a["id"]}, headers=ME)
    r = client.post("/v1/transactions/ingest", json={"source": "sms", "body": B, "sender": "85722"}, headers=ME)
    assert r.json()["duplicate"] is True
    assert list(listed(client)) == [a["id"]]
    assert client.get("/v1/transactions/deleted", headers=ME).json() == []  # merged ones aren't "deleted by you"
