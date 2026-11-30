"""End-to-end API checks against a real MongoDB.

Runs when TEST_MONGO_URI is set, e.g.
TEST_MONGO_URI="mongodb://localhost:27018/?directConnection=true"; skipped otherwise.
Each test uses a throwaway database and dev auth (X-Dev-User header).
"""

import os
import uuid

import pytest
from fastapi.testclient import TestClient
from pymongo import MongoClient

from tests.test_parsers import BANCOLOMBIA_PURCHASE, BANCOLOMBIA_TRANSFER, OCCIDENTE_PURCHASE

MONGO_URI = os.environ.get("TEST_MONGO_URI")
pytestmark = pytest.mark.skipif(not MONGO_URI, reason="set TEST_MONGO_URI to run API tests against MongoDB")

ME = {"X-Dev-User": "me@example.com"}
OTHER = {"X-Dev-User": "other@example.com"}


@pytest.fixture
def client(monkeypatch):
    db_name = f"mylife_test_{uuid.uuid4().hex[:8]}"
    for k, v in {
        "ENVIRONMENT": "test",
        "AUTH_MODE": "dev",
        "MONGO_URI": MONGO_URI,
        "MONGO_DB": db_name,
        "ALLOWED_EMAILS": "me@example.com,other@example.com",
    }.items():
        monkeypatch.setenv(k, v)
    from app.config import get_settings
    from app.main import create_app

    get_settings.cache_clear()
    with TestClient(create_app()) as c:
        yield c
    get_settings.cache_clear()
    MongoClient(MONGO_URI).drop_database(db_name)


def ingest(client, body, headers=ME, source="sms"):
    return client.post("/v1/transactions/ingest", json={"source": source, "body": body, "sender": "87400"}, headers=headers)


def test_health(client):
    assert client.get("/health").json() == {"ok": True}


def test_ingest_parses_and_stores(client):
    r = ingest(client, BANCOLOMBIA_PURCHASE)
    assert r.status_code == 201
    t = r.json()["transaction"]
    assert r.json()["duplicate"] is False
    assert t["parsed"] is True and t["amountMinor"] == 504_900 and t["merchant"] == "STO 066 JARDIN DEL R"
    assert t["occurredAt"].startswith("2026-11-29T23:05:00")  # 18:05 Bogotá in UTC
    listed = client.get("/v1/transactions", headers=ME).json()
    assert [x["id"] for x in listed] == [t["id"]]


def test_same_message_twice_is_stored_once(client):
    first = ingest(client, BANCOLOMBIA_PURCHASE).json()["transaction"]
    again = ingest(client, BANCOLOMBIA_PURCHASE + "  ")  # whitespace differences don't count
    assert again.status_code == 200 and again.json()["duplicate"] is True
    assert again.json()["transaction"]["id"] == first["id"]


def test_same_charge_by_email_is_a_duplicate(client):
    ingest(client, OCCIDENTE_PURCHASE)
    email = "Estimado cliente: Ud realizó una compra en JOTA Y P GROUMET por $96.000,00 T. Credencial *4960, 2026/11/29, 02:58."
    r = ingest(client, email, source="email")
    assert r.json()["duplicate"] is True
    assert len(client.get("/v1/transactions", headers=ME).json()) == 1


def test_same_sender_same_amount_twice_is_two_charges(client):
    a = "Ud realizo una compra en CAFE UNO por $9.000.T. Credencial *4960, 2026/11/29, 08:00."
    b = "Ud realizo una compra en CAFE DOS por $9.000.T. Credencial *4960, 2026/11/29, 08:04."
    assert ingest(client, a).json()["duplicate"] is False
    assert ingest(client, b).json()["duplicate"] is False
    assert len(client.get("/v1/transactions", headers=ME).json()) == 2


def test_same_charge_from_another_number_is_a_duplicate(client):
    ingest(client, OCCIDENTE_PURCHASE)  # sender 87400 in ingest()
    other = "Banco de Occidente informa que realizaste Compra en JOTA Y P GROUMET por $96000 el 29/11/2026 a las 02:55 desde Tarjeta Credito terminada en #4960."
    r = client.post("/v1/transactions/ingest", json={"source": "sms", "body": other, "sender": "85224"}, headers=ME)
    assert r.json()["duplicate"] is True


def test_unparsed_message_is_kept_for_review(client):
    r = ingest(client, "Bancolombia: Recibiste un pago de NOMINA por $3.000.000 en tu cuenta *3153")
    assert r.status_code == 201
    assert r.json()["transaction"]["parsed"] is False


def test_codes_and_notices_are_ignored_not_stored(client):
    r = ingest(client, "Bancolombia: Tu clave dinamica es 482193")
    assert r.status_code == 200 and r.json()["ignored"] == "verification code" and r.json()["transaction"] is None
    r = ingest(client, "Has ingresado de manera exitosa a tu app de Banco de Occidente, si tienes inquietudes comunicate")
    assert r.json()["ignored"] == "not a transaction"
    assert client.get("/v1/transactions", headers=ME).json() == []


def test_people_only_see_their_own(client):
    t = ingest(client, BANCOLOMBIA_TRANSFER).json()["transaction"]
    assert client.get("/v1/transactions", headers=OTHER).json() == []
    assert client.patch(f"/v1/transactions/{t['id']}", json={"excluded": True}, headers=OTHER).status_code == 404
    assert client.delete(f"/v1/transactions/{t['id']}", headers=OTHER).status_code == 404


def test_patch_and_delete(client):
    t = ingest(client, BANCOLOMBIA_TRANSFER).json()["transaction"]
    r = client.patch(f"/v1/transactions/{t['id']}", json={"excluded": True, "category": "Savings"}, headers=ME)
    assert r.json()["excluded"] is True and r.json()["category"] == "Savings"
    assert client.delete(f"/v1/transactions/{t['id']}", headers=ME).status_code == 204
    assert client.get("/v1/transactions", headers=ME).json() == []


def test_date_range_filter(client):
    ingest(client, BANCOLOMBIA_PURCHASE)  # 2026-11-29 23:05 UTC
    assert len(client.get("/v1/transactions", params={"from": "2026-11-29T00:00:00Z"}, headers=ME).json()) == 1
    assert client.get("/v1/transactions", params={"from": "2026-11-30T00:00:00Z"}, headers=ME).json() == []


def test_not_allowed_account(client):
    r = ingest(client, BANCOLOMBIA_PURCHASE, headers={"X-Dev-User": "stranger@example.com"})
    assert r.status_code == 403
    assert r.json()["detail"] == "stranger@example.com isn't allowed to use MyLife."
