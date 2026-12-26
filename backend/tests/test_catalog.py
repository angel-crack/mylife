"""The catalog other apps (eink) read: what there is, and each dataset."""

from datetime import UTC, datetime, timedelta
from zoneinfo import ZoneInfo

from app.routers.reading import DEFAULT_TZ
from tests.test_api import ME, OTHER, client, ingest, pytestmark  # noqa: F401
from tests.test_parsers import OCCIDENTE_PURCHASE
from tests.test_wallets import wallet

NOW = datetime.now(UTC)


def check_contract(client, prefix, headers):
    """Every dataset answers exactly the fields it announces, and its defaults are valid."""
    cat = client.get(f"{prefix}/catalog", headers=headers).json()
    assert cat["v"] == 1 and cat["datasets"]
    for d in cat["datasets"]:
        assert d["name"] and d["description"] and d["path"] == f"{prefix}/catalog/{d['id']}"
        assert {f["type"] for f in d["fields"]} <= {"text", "number", "money", "percent", "minutes", "date", "datetime", "boolean"}
        r = client.get(d["path"], headers=headers)
        assert r.status_code == 200, (d["id"], r.text)
        for item in r.json()["items"] if d["shape"] == "list" else [r.json()["item"]]:
            assert set(item) == {f["key"] for f in d["fields"]}, d["id"]
    return {d["id"]: d for d in cat["datasets"]}


def test_catalog(client):  # noqa: F811
    def get(id_, headers=ME, **params):
        body = client.get(f"/v1/catalog/{id_}", params=params, headers=headers).json()
        return body.get("items", body.get("item"))

    def post(path, method="post", **body):
        r = getattr(client, method)(path, json=body, headers=ME)
        assert r.status_code < 300, r.text
        return r.json()

    cash, bank = wallet(client, "Efectivo", "cash"), wallet(client, "Banco", "debit")
    food = post("/v1/categories", name="Comida", icon="cart", color="blue", kind="expense")
    post("/v1/transactions", amountMinor=3_000_00, description="Almuerzo", walletId=cash["id"], categoryId=food["id"])
    post("/v1/transactions", amountMinor=1_000_50, description="Bus", walletId=cash["id"])
    move = post("/v1/transactions", amountMinor=2_000_00, description="Al banco", walletId=cash["id"])
    post(f"/v1/transactions/{move['id']}", "patch", transferWalletId=bank["id"])
    post("/v1/fixed-expenses", name="Arriendo", amountMinor=900_000_00, dueDay=5)
    ana = post("/v1/people", name="Ana")
    for direction, amount in (("owedToMe", 50_000_00), ("iOwe", 20_000_00)):
        post("/v1/debts", personId=ana["id"], direction=direction, description="x", amountMinor=amount)
    today = datetime.now(ZoneInfo(DEFAULT_TZ)).date().isoformat()  # the day where the person is, not the machine's
    post("/v1/habits", "put", habits=[{"id": "h1", "name": "Agua", "kind": "metric", "target": 8, "unit": "vasos", "days": [{"date": today, "value": 4}]},
                                      {"id": "h2", "name": "Sin soda", "direction": "quit", "kind": "metric", "target": 0, "days": [{"date": today, "value": 0}]}])
    start = int(NOW.timestamp()) - 7200
    post("/v1/reading/sessions", sessions=[{"id": "aaaaaaaa00000001", "title": "L", "start": start, "end": start + 1900, "secs": 1800, "pages": 20}])

    check_contract(client, "/v1", ME)
    spent = get("spending")
    assert spent["spent"] == 4000.5 and spent["count"] == 2 and spent["today"] == 4000.5  # moving money isn't spending it
    assert [(x["category"], x["percent"]) for x in get("spending-categories")] == [("Comida", 75), ("Sin categoría", 25)]
    assert {x["merchant"]: (x["amount"], x["wallet"], x["transfer"]) for x in get("transactions")}["Al banco"] == (-2000, "Efectivo", True)
    assert get("fixed-expenses") == [{"name": "Arriendo", "amount": 900000, "dueDay": 5, "paid": False}]
    assert get("debts") == [{"person": "Ana", "net": 30000, "owedToMe": 50000, "iOwe": 20000}]
    assert [(h["name"], h["percent"], h["done"]) for h in get("habits")] == [("Agua", 50, False), ("Sin soda", 100, True)]
    assert get("reading")[0]["minutes"] == 30
    assert all(not get(i, OTHER) for i in ("balances", "transactions", "debts", "habits", "reading"))


def test_catalog_balances_follow_the_movements(client):  # noqa: F811
    from app.routers.catalog import balance
    t0 = NOW - timedelta(days=1)
    card = {"_id": "w1", "kind": "debit", "sources": [{"field": "instrumentLast4", "value": "4960"}], "balance": {"amountMinor": 1000, "at": t0}}
    bank = {"_id": "w2", "kind": "debit", "sources": [{"field": "institution", "value": "banco"}], "balance": {"amountMinor": 500, "at": t0}}
    cash = {"_id": "w3", "kind": "cash"}
    tx = lambda **k: {"occurredAt": NOW, "direction": "out", "source": "sms", "institution": "Banco"} | k  # noqa: E731
    txs = [tx(amountMinor=100, instrumentLast4="4960"), tx(amountMinor=30), tx(amountMinor=70, direction="in"),
           tx(amountMinor=9, occurredAt=t0 - timedelta(hours=1)), tx(amountMinor=200, instrumentLast4="4960", transferWalletId="w2")]
    assert [balance(w, [card, bank, cash], txs) for w in (card, bank, cash)] == [700, 740, None]


def test_catalog_hides_the_messages(client):  # noqa: F811
    ingest(client, OCCIDENTE_PURCHASE)
    text = client.get("/v1/catalog/transactions", headers=ME).text
    assert client.get("/v1/catalog/transactions", headers=ME).json()["items"] and "4960" not in text and "87400" not in text
    assert client.get("/v1/catalog").status_code == 401
    assert client.get("/v1/catalog/nada", headers=ME).status_code == 404
    assert client.get("/v1/catalog/habits?tz=Mars", headers=ME).status_code == 422
