"""Parsers against real notification texts (card and account numbers as received)."""

from datetime import datetime
from zoneinfo import ZoneInfo

import pytest

from app.parsers import looks_like_secret, parse
from app.parsers.amounts import parse_amount_minor, parse_date

BOG = ZoneInfo("America/Bogota")

BANCOLOMBIA_PURCHASE = (
    "Bancolombia: Compraste $5.049,00 en STO 066 JARDIN DEL R con tu T.Deb *8032, el 29/11/2026 a las 18:05. "
    "Si tienes dudas, encuentranos aqui: 6045109095 o 018000931987. Estamos cerca."
)
BANCOLOMBIA_PAYMENT = (
    "Bancolombia: Pagaste $121,802.00 a FIDUCIARIA BANCOLOMBIA S A SOC desde tu producto 3153 el 29/11/2026 10:31:51. "
    "¿Dudas? Llamanos al 6045109095. Estamos cerca"
)
BANCOLOMBIA_TRANSFER = (
    "Bancolombia: Transferiste $20,000.00 desde tu cuenta *3153 a la cuenta *3011310532 el 29/11/26 a las 13:58. "
    "¿Dudas? Llamanos al 018000931987. Estamos cerca."
)
OCCIDENTE_PURCHASE = (
    "Ud realizo una compra en JOTA Y P GROUMET por $96.000.T. Credencial *4960, 2026/11/29, 02:54. "
    "Bco. Occidente Linea de Servicio (601)3902058"
)


def p(body: str):
    return parse(body, timezone="America/Bogota", currency="COP")


def test_bancolombia_purchase():
    t = p(BANCOLOMBIA_PURCHASE)
    assert t.parser == "bancolombia.purchase"
    assert t.kind == "purchase" and t.direction == "out"
    assert t.amount_minor == 5_049_00
    assert t.merchant == "STO 066 JARDIN DEL R"
    assert (t.instrument_type, t.instrument_last4) == ("debit_card", "8032")
    assert t.occurred_at == datetime(2026, 11, 29, 18, 5, tzinfo=BOG)


def test_bancolombia_payment():
    t = p(BANCOLOMBIA_PAYMENT)
    assert t.parser == "bancolombia.payment"
    assert t.amount_minor == 121_802_00
    assert t.merchant == "FIDUCIARIA BANCOLOMBIA S A SOC"
    assert (t.instrument_type, t.instrument_last4) == ("account", "3153")
    assert t.occurred_at == datetime(2026, 11, 29, 10, 31, 51, tzinfo=BOG)


def test_bancolombia_transfer_out():
    t = p(BANCOLOMBIA_TRANSFER)
    assert t.parser == "bancolombia.transfer_out"
    assert t.kind == "transfer_out" and t.direction == "out"
    assert t.amount_minor == 20_000_00
    assert t.merchant is None
    assert t.instrument_last4 == "3153"
    assert t.counterparty_account == "3011310532"
    assert t.occurred_at == datetime(2026, 11, 29, 13, 58, tzinfo=BOG)  # two-digit year


def test_occidente_purchase():
    t = p(OCCIDENTE_PURCHASE)
    assert t.parser == "occidente.purchase"
    assert t.institution == "Banco de Occidente"
    assert t.amount_minor == 96_000_00  # "$96.000." — the trailing dot ends the sentence
    assert t.merchant == "JOTA Y P GROUMET"
    assert (t.instrument_type, t.instrument_last4) == ("credit_card", "4960")
    assert t.occurred_at == datetime(2026, 11, 29, 2, 54, tzinfo=BOG)  # year-first date


def test_accents_and_line_breaks_do_not_matter():
    body = "Ud realizó una compra en\nJOTA Y P GROUMET por $96.000.T. Credencial *4960, 2026/11/29, 02:54."
    assert p(body).amount_minor == 96_000_00


def test_unknown_message_is_not_parsed():
    assert p("Bancolombia: Tu factura de EPM vence mañana.") is None


@pytest.mark.parametrize(
    ("text", "minor"),
    [
        ("$5.049,00", 504_900),
        ("$121,802.00", 12_180_200),
        ("$96.000", 9_600_000),
        ("$20,000.00", 2_000_000),
        ("$1.234.567,89", 123_456_789),
        ("$1,234,567", 123_456_700),
        ("$15000", 1_500_000),
        ("$12,5", 1_250),
    ],
)
def test_amounts(text, minor):
    assert parse_amount_minor(text) == minor


def test_dates():
    assert parse_date("29/11/2026") == parse_date("29/11/26") == parse_date("2026/11/29")


def test_verification_codes_are_detected():
    assert looks_like_secret("Bancolombia: Tu clave dinamica es 123456. No la compartas.")
    assert looks_like_secret("Tu código de verificación es 4821")
    assert not looks_like_secret(BANCOLOMBIA_PURCHASE)
