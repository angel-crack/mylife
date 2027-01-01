"""The chat about your money. Claude is a small local server that plays back answers,
so the real SDK runs and what it sends can be checked."""

import json
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from types import SimpleNamespace

import anthropic
import pytest

from tests.test_api import ME, OTHER, client, pytestmark  # noqa: F401


def say(text, stop="end_turn"):
    return [{"type": "text", "text": text}], stop


def use(name, **args):
    return [{"type": "tool_use", "id": f"toolu_{name}", "name": name, "input": args}], "tool_use"


def sse(blocks, stop, model):
    usage = {"input_tokens": 1000, "output_tokens": 1, "cache_read_input_tokens": 0, "cache_creation_input_tokens": 0}
    events = [{"type": "message_start", "message": {"id": "msg_1", "type": "message", "role": "assistant", "model": model, "content": [],
                                                     "stop_reason": None, "stop_sequence": None, "usage": usage}}]
    for i, b in enumerate(blocks):
        if b["type"] == "text":
            start, delta = {"type": "text", "text": ""}, {"type": "text_delta", "text": b["text"]}
        else:
            start, delta = {**b, "input": {}}, {"type": "input_json_delta", "partial_json": json.dumps(b["input"])}
        events += [{"type": "content_block_start", "index": i, "content_block": start},
                   {"type": "content_block_delta", "index": i, "delta": delta}, {"type": "content_block_stop", "index": i}]
    events += [{"type": "message_delta", "delta": {"stop_reason": stop, "stop_sequence": None}, "usage": {"output_tokens": 200}}, {"type": "message_stop"}]
    return "".join(f"event: {e['type']}\ndata: {json.dumps(e)}\n\n" for e in events).encode()


@pytest.fixture
def claude(monkeypatch):
    """`claude.script`: what it answers, in order (an int is an HTTP error). `claude.seen`: the requests."""
    state = SimpleNamespace(script=[], seen=[], gate=threading.Event())
    state.gate.set()

    class Handler(BaseHTTPRequestHandler):
        def do_POST(self):
            body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            state.seen.append(body)
            state.gate.wait(10)
            step = state.script.pop(0)
            if isinstance(step, int):
                code, kind, out = step, "application/json", json.dumps({"type": "error", "error": {"type": "x", "message": "x"}}).encode()
            else:
                code, kind, out = 200, "text/event-stream", sse(*step, body["model"])
            self.send_response(code)
            self.send_header("Content-Type", kind)
            self.send_header("Content-Length", str(len(out)))
            self.end_headers()
            self.wfile.write(out)

        def log_message(self, *args):
            pass

    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    from app.routers import chat

    monkeypatch.setattr(chat, "_client", lambda key: anthropic.AsyncAnthropic(api_key=key, base_url=f"http://127.0.0.1:{server.server_port}", max_retries=0))
    monkeypatch.setenv("ANTHROPIC_API_KEY", "test")
    yield state
    server.shutdown()


@pytest.fixture
def chat(claude, client):  # noqa: F811  (the key must be set before the app starts)
    client.claude = claude
    return client


def ask(c, text="¿Me alcanza?", headers=ME, **extra):
    r = c.post("/v1/chat", json={"text": text, **extra}, headers=headers)
    assert r.status_code == 202, r.text
    return wait(c, r.json()["id"], headers)


def wait(c, id_, headers=ME):
    for _ in range(200):
        m = c.get(f"/v1/chat/{id_}", headers=headers).json()
        if m["status"] != "working":
            return m
        time.sleep(0.02)
    raise AssertionError("still working")


def spend(c, amount, what, day, category=None, direction="out", **extra):
    r = c.post("/v1/transactions", json={"amountMinor": amount * 100, "description": what, "direction": direction, "categoryId": category,
                                         "occurredAt": f"{day}T12:00:00-05:00", **extra}, headers=ME)
    assert r.status_code == 201, r.text
    return r.json()


def category(c, name, headers=ME):
    r = c.post("/v1/categories", json={"name": name, "icon": "cart", "color": "blue"}, headers=headers)
    assert r.status_code == 201, r.text
    return r.json()["id"]


def results(claude, i=-1):
    return [(json.loads(b["content"]) if not b.get("is_error") else b["content"]) for b in claude.seen[i]["messages"][-1]["content"]]


def test_answers_with_the_phones_figures(chat):
    chat.claude.script = [say("Sí: te quedan **$5.100.000**.")]
    m = ask(chat, context={"plan": {"left": 5_100_000}})
    assert (m["status"], m["answer"], m["question"]) == ("done", "Sí: te quedan **$5.100.000**.", "¿Me alcanza?")
    sent = chat.claude.seen[0]
    assert '"left":5100000' in sent["messages"][-1]["content"] and "Spanish" in sent["messages"][-1]["content"]
    assert sent["model"] == "claude-sonnet-5-6" and sent["fallbacks"] == "default"
    h = chat.get("/v1/chat", headers=ME).json()
    assert h["enabled"] and len(h["messages"]) == 1
    assert h["monthUsd"] == pytest.approx(0.004)  # 1000 in, 200 out
    assert chat.get("/v1/chat", headers=OTHER).json()["messages"] == []
    assert chat.get(f"/v1/chat/{m['id']}", headers=OTHER).status_code == 404


def test_looks_up_movements_and_remembers_the_conversation(chat):
    food = category(chat, "Mercado")
    spend(chat, 80_000, "Jumbo", "2026-12-10", food)
    spend(chat, 20_000, "Jumbo", "2026-12-31", food)
    spend(chat, 50_000, "Taxi", "2026-12-12")
    spend(chat, 999_000, "Jumbo", "2027-01-01", food)  # the day after
    chat.claude.script = [use("totals", group_by="category", **{"from": "2026-12-01", "to": "2026-12-31"}), say("En mercado."), say("Ya te dije.")]
    assert ask(chat, "¿En qué gasto más?")["answer"] == "En mercado."
    out = results(chat.claude)[0]
    assert out["groups"][0] == {"category": "Mercado", "count": 2, "totals": {"COP": {"out": 100_000, "in": 0, "net_spent": 100_000, "fixed": 0}}}
    assert out["totals"] == {"COP": {"out": 150_000, "in": 0, "net_spent": 150_000, "fixed": 0}}
    ask(chat, "¿Seguro?")
    assert [x["content"] for x in chat.claude.seen[-1]["messages"][:2]] == ["¿En qué gasto más?", "En mercado."]
    # Figures are sent with the question, never kept.
    assert "<figures>" not in json.dumps(chat.get("/v1/chat", headers=ME).json())


def test_search_masks_numbers_and_never_sends_the_bank_message(chat):
    spend(chat, 30_000, "Transfer 3001234567", "2026-12-10")
    t = spend(chat, 70_000, "Cena", "2026-12-11")
    chat.patch(f"/v1/transactions/{t['id']}", json={"note": "cuenta 12345678901", "excluded": True}, headers=ME)
    chat.claude.script = [use("search_movements", largest_first=True, **{"from": "2026-12-01", "to": "2026-12-31"}), say("Listo.")]
    ask(chat)
    out = results(chat.claude)[0]
    assert [(m["name"], m["amount"]) for m in out["movements"]] == [("Cena", 70_000), ("Transfer •••4567", 30_000)]
    assert out["movements"][0]["note"] == "cuenta •••8901" and out["movements"][0]["excluded"] is True
    assert out["totals"] == {"COP": {"out": 30_000, "in": 0, "net_spent": 30_000, "fixed": 0}}  # excluded ones don't add up
    assert "body" not in json.dumps(out) and "3001234567" not in json.dumps(chat.claude.seen)


def test_totals_take_refunds_off_and_tell_fixed_expenses_apart(chat):
    fun = category(chat, "Tenis")
    spend(chat, 300_000, "Cancha", "2026-12-10", fun)
    spend(chat, 200_000, "Amigo", "2026-12-10", fun, direction="in")
    rent = chat.post("/v1/fixed-expenses", json={"name": "Clases", "amountMinor": 8_000_000, "categoryId": fun}, headers=ME)
    assert rent.status_code == 201, rent.text
    t = spend(chat, 80_000, "Clases", "2026-12-11", fun)
    assert chat.patch(f"/v1/transactions/{t['id']}", json={"fixedExpenseId": rent.json()["id"]}, headers=ME).status_code == 200
    chat.claude.script = [use("totals", group_by="category", **{"from": "2026-12-01", "to": "2026-12-31"}), say("Listo.")]
    ask(chat)
    assert results(chat.claude)[0]["totals"] == {"COP": {"out": 380_000, "in": 200_000, "net_spent": 180_000, "fixed": 80_000}}


def test_only_your_own_movements(chat):
    spend(chat, 10_000, "Mío", "2026-12-10")
    chat.claude.script = [use("search_movements", **{"from": "2026-01-01", "to": "2026-12-31"}), say("Nada.")]
    ask(chat, headers=OTHER)
    assert results(chat.claude)[0]["found"] == 0


def test_a_wrong_lookup_is_explained_to_claude(chat):
    category(chat, "Mercado")
    chat.claude.script = [use("totals", group_by="category", category="Comida", **{"from": "2026-12-01", "to": "2026-12-31"}), say("Perdón.")]
    assert ask(chat)["status"] == "done"
    assert "Mercado" in results(chat.claude)[0]


def test_it_has_to_answer_in_the_end(chat):
    loop = use("search_movements", **{"from": "2026-12-01", "to": "2026-12-31"})
    chat.claude.script = [loop] * 6 + [say("Hasta aquí.")]
    assert ask(chat)["answer"] == "Hasta aquí."
    assert chat.claude.seen[-1]["tool_choice"] == {"type": "none"}


@pytest.mark.parametrize("step,error", [(401, "setup"), (402, "setup"), (429, "busy"), (529, "busy"), (400, "error"), (say("", "refusal"), "refused"), (say(""), "error")])
def test_failures_are_told_apart(chat, step, error):
    chat.claude.script = [step]
    m = ask(chat)
    assert (m["status"], m["error"], m["answer"]) == ("failed", error, "")
    chat.claude.script = [say("Ahora sí.")]  # and it can be asked again
    assert ask(chat)["status"] == "done"


def test_one_question_at_a_time_and_clearing(chat):
    chat.claude.gate.clear()
    chat.claude.script = [say("Ya.")]
    first = chat.post("/v1/chat", json={"text": "uno"}, headers=ME).json()
    assert first["status"] == "working" and first["step"] == "thinking"
    assert chat.post("/v1/chat", json={"text": "dos"}, headers=ME).status_code == 409
    chat.claude.gate.set()
    assert wait(chat, first["id"])["answer"] == "Ya."
    assert chat.delete("/v1/chat", headers=ME).status_code == 204
    h = chat.get("/v1/chat", headers=ME).json()
    assert h["messages"] == [] and h["monthUsd"] > 0


def test_limits_and_bad_input(chat):
    from app.config import get_settings

    settings = get_settings()
    settings.ai_daily_questions = 1
    chat.claude.script = [say("Uno.")]
    ask(chat)
    assert "Today" in chat.post("/v1/chat", json={"text": "x"}, headers=ME).json()["detail"]
    settings.ai_daily_questions, settings.ai_monthly_usd = 60, 0.0001
    assert "month" in chat.post("/v1/chat", json={"text": "x"}, headers=ME).json()["detail"]
    settings.ai_monthly_usd = 5
    for bad in ({"text": "  "}, {"text": "x", "tz": "Nowhere/City"}, {"text": "x", "context": {"a": "b" * 60_001}}):
        assert chat.post("/v1/chat", json=bad, headers=ME).status_code == 422


def test_off_without_a_key(client):  # noqa: F811
    assert client.get("/v1/chat", headers=ME).json()["enabled"] is False
    assert client.post("/v1/chat", json={"text": "hola"}, headers=ME).status_code == 503


def test_haiku_has_no_fallback_and_an_unknown_model_costs_the_most(chat):
    from app.config import get_settings
    from app.routers.chat import cost

    get_settings().ai_chat_model = "claude-haiku-5-5"
    chat.claude.script = [say("Bien.")]
    ask(chat)
    assert "fallbacks" not in chat.claude.seen[0]
    assert chat.get("/v1/chat", headers=ME).json()["monthUsd"] == pytest.approx(0.0002)
    used = SimpleNamespace(input_tokens=15_000, output_tokens=1_500, cache_read_input_tokens=0, cache_creation_input_tokens=0)
    assert cost("claude-opus-5-6", used) == pytest.approx(0.09)
    assert cost("something-new", used) == cost("claude-opus-5-6", used)


def propose(*changes):
    return use("propose_changes", changes=list(changes))


def proposed(c, *changes, text="Hazlo", headers=ME):
    c.claude.script = [propose(*changes), say("Listo para aplicar.")]
    m = ask(c, text, headers=headers, actions=True)
    assert m["status"] == "done", m
    return m


def test_proposals_wait_for_you_and_change_nothing(chat):
    food = category(chat, "Domicilios")
    m = proposed(chat, {"type": "set_budget", "category": "domicilios", "amount": 400_000}, {"type": "set_income", "amount": 9_000_000},
                 {"type": "create_project", "name": "Viaje", "target": 3_000_000, "due": "2027-07-01"})
    assert m["actions"] == [
        {"type": "set_budget", "status": "proposed", "categoryId": food, "categoryName": "Domicilios", "amountMinor": 40_000_000},
        {"type": "set_income", "status": "proposed", "amountMinor": 900_000_000},
        {"type": "create_project", "status": "proposed", "name": "Viaje", "targetMinor": 300_000_000, "startMinor": 0, "dueDate": "2027-07-01"}]
    assert chat.get("/v1/money/plan", headers=ME).json()["budgets"] == [] and chat.get("/v1/projects", headers=ME).json() == []
    url = f"/v1/chat/{m['id']}/actions"
    assert chat.post(f"{url}/0", json={"status": "applying"}, headers=ME).json()["actions"][0]["status"] == "applying"
    assert chat.post(f"{url}/0", json={"status": "applied"}, headers=ME).status_code == 200
    assert chat.post(f"{url}/0", json={"status": "proposed"}, headers=ME).status_code == 409
    assert chat.post(f"{url}/1", json={"status": "dismissed"}, headers=ME).status_code == 200
    assert chat.post(f"{url}/1", json={"status": "applied"}, headers=OTHER).status_code == 404
    assert chat.post(f"{url}/7", json={"status": "applied"}, headers=ME).status_code == 404
    chat.claude.script = [say("Bien.")]  # the next answer knows what was done with them
    ask(chat, "¿Y ahora?", actions=True)
    sent = chat.claude.seen[-1]["messages"][-1]["content"]
    assert '"status": "applied", "categoryName": "Domicilios", "amount": 400000' in sent and '"dismissed"' in sent and '"not applied yet"' in sent


def test_changes_to_what_already_exists(chat):
    fun = category(chat, "Ocio")
    p = chat.post("/v1/projects", json={"name": "Moto", "targetMinor": 100, "setAside": {"2027-01": 1}}, headers=ME).json()["id"]
    f = chat.post("/v1/fixed-expenses", json={"name": "Gimnasio", "amountMinor": 100}, headers=ME).json()["id"]
    t = spend(chat, 20_000, "Cine 300123456", "2026-12-10")
    m = proposed(chat, {"type": "change_project", "name": "moto", "set_aside": 0, "only_this_period": True}, {"type": "save_fixed_expense", "name": "gimnasio", "amount": 90_000, "due_day": 5},
                 {"type": "save_fixed_expense", "name": "Arriendo", "amount": 1_000_000, "category": "Ocio"}, {"type": "set_category", "movements": [t["id"][:8]], "category": "Ocio"},
                 {"type": "add_movement", "description": "Taxi", "amount": 15_000, "day": "2026-12-30"})
    a = m["actions"]
    assert (a[0]["projectId"], a[0]["setAsideMinor"], a[0]["onlyThisPeriod"]) == (p, 0, True)
    assert (a[1]["fixedExpenseId"], a[1]["amountMinor"], a[1]["dueDay"]) == (f, 9_000_000, 5)
    assert "fixedExpenseId" not in a[2] and a[2]["categoryId"] == fun
    assert a[3]["transactionIds"] == [t["id"]] and a[3]["movements"] == [{"day": "2026-12-10", "name": "Cine •••3456", "amountMinor": 2_000_000, "currency": "COP"}]
    assert a[4]["at"] == "2026-12-30T12:00:00-05:00" and a[4]["direction"] == "out"
    assert chat.get("/v1/transactions", headers=ME).json()[0]["categoryId"] is None


@pytest.mark.parametrize("change,why", [
    ({"type": "set_budget", "category": "Nada", "amount": 1}, "Ocio"),
    ({"type": "set_budget", "category": "Ocio", "amount": -1}, "greater"),
    ({"type": "create_project", "name": "X", "target": 10}, "set_aside or due"),
    ({"type": "change_project", "name": "X", "target": 10}, "No open project"),
    ({"type": "save_fixed_expense", "name": "X"}, "needs an amount"),
    ({"type": "set_category", "movements": ["00000000"], "category": "Ocio"}, "No movement"),
    ({"type": "add_movement", "description": "X", "amount": 1, "day": "2999-01-01"}, "hasn't come"),
    ({"type": "delete_everything"}, "set_budget"),
])
def test_wrong_proposals_go_back_to_claude(chat, change, why):
    category(chat, "Ocio")
    assert proposed(chat, change)["actions"] == []
    assert why in results(chat.claude)[0]


def test_nobody_elses_things_and_only_apps_with_cards(chat):
    category(chat, "Ocio")
    t = spend(chat, 20_000, "Cine", "2026-12-10")
    category(chat, "Ocio", headers=OTHER)
    assert proposed(chat, {"type": "set_category", "movements": [t["id"]], "category": "Ocio"}, headers=OTHER)["actions"] == []
    chat.claude.script = [propose({"type": "set_income", "amount": 5}), say("No puedo.")]
    assert ask(chat)["actions"] == []
    sent = chat.claude.seen[-2]
    assert "propose_changes" not in [x["name"] for x in sent["tools"]] and "only read" in sent["system"]
