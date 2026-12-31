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


# Formats found in November's notifications (names, keys and amounts invented).

def test_bancolombia_transfer_to_key():
    t = p("Bancolombia: Pedro, transferiste $50,000.00 a la llave 3001234567 desde tu cuenta *3153 a Maria Perez el 12/11/26 a las 10:15. "
          "Con Bre-b es de una y gratis. Dudas al 018000931987.")
    assert t.parser == "bancolombia.transfer_key_out" and t.direction == "out"
    assert t.amount_minor == 50_000_00 and t.merchant == "Maria Perez"
    assert t.counterparty_account == "3001234567" and t.instrument_last4 == "3153"
    assert t.occurred_at == datetime(2026, 11, 12, 10, 15, tzinfo=BOG)


def test_bancolombia_transfer_received():
    t = p("Bancolombia: Pedro, recibiste una transferencia de Juan Gomez por $120,000.00 en tu cuenta *3153 conectada a la llave @pedro "
          "el 13/11/26 a las 08:01. Con llaves es de una y gratis.")
    assert t.parser == "bancolombia.transfer_in" and t.kind == "transfer_in" and t.direction == "in"
    assert t.amount_minor == 120_000_00 and t.merchant == "Juan Gomez" and t.counterparty_account is None


def test_bancolombia_transfer_received_without_a_key():
    t = p("Bancolombia: Recibiste una transferencia por $115,000 de PEDRO EJEMPLO en tu cuenta **3153, el 16/12/2026 a las 12:41. "
          "Si tienes dudas, hablemos: 018000931987. Siempre a tu lado.")
    assert t.parser == "bancolombia.transfer_received" and t.kind == "transfer_in" and t.direction == "in"
    assert t.amount_minor == 115_000_00 and t.merchant == "PEDRO EJEMPLO" and t.instrument_last4 == "3153"
    assert t.occurred_at == datetime(2026, 12, 16, 12, 41, tzinfo=BOG)


def test_bancolombia_button_payment():
    t = p("Bancolombia: Transferiste $80,000.00 por Boton Bancolombia a TIENDA EJEMPLO SAS desde producto *3153. 14/11/2026 19:20:05 ¿Dudas? 018000931987.")
    assert t.parser == "bancolombia.button_payment" and t.kind == "payment"
    assert t.merchant == "TIENDA EJEMPLO SAS" and t.occurred_at == datetime(2026, 11, 14, 19, 20, 5, tzinfo=BOG)


def test_occidente_card_purchase():
    t = p("Banco de Occidente informa que realizaste Compra en CAFE EJEMPLO por $25000 el 15/11/2026 a las 07:45 desde Tarjeta Credito "
          "terminada en #4960. Si NO Reconoces el movimiento, llama a la linea 018000514652")
    assert t.parser == "occidente.card_purchase" and t.instrument_type == "credit_card"
    assert t.amount_minor == 25_000_00 and t.merchant == "CAFE EJEMPLO" and t.instrument_last4 == "4960"


@pytest.mark.parametrize(("hms", "expected"), [("143012", (14, 30, 12)), ("93012", (9, 30, 12)), ("4512", (0, 45, 12))])
def test_occidente_credencial_compact_time(hms, expected):
    t = p(f"Banco Occidente informa que realizo Compra por $45,000.00 en SUPERMERCADO MAYORcon la T Credencial #4960, a las {hms}del 20261116. Linea de servicio")
    assert t.parser == "occidente.credencial_purchase"
    assert t.amount_minor == 45_000_00 and t.merchant == "SUPERMERCADO MAYOR" and t.instrument_last4 == "4960"
    assert t.occurred_at == datetime(2026, 11, 16, *expected, tzinfo=BOG)


def test_not_transactions_are_ignored():
    from app.parsers import ignore_reason

    assert ignore_reason("Bancolombia: Ups! Tu compra con Tarjeta Debito *8032 de $ 50.000 fue rechazada por saldo insuficiente.") == "not a transaction"
    assert ignore_reason("Has ingresado de manera exitosa a tu app de Banco de Occidente") == "not a transaction"
    assert ignore_reason("Bancolombia: Tu clave dinamica es 123456") == "verification code"
    assert ignore_reason(BANCOLOMBIA_PURCHASE) is None


def test_bancolombia_deposit():
    t = p("Bancolombia: Recibiste una consignacion por $600,000 desde el corresponsal BARRIO EL DORADO 12 en MONTERIA, el 30/11/26 14:05. "
          "Si tienes dudas, llamanos: 018000931987. A tu lado siempre.")
    assert t.parser == "bancolombia.deposit" and t.direction == "in"
    assert t.amount_minor == 600_000_00 and t.merchant == "BARRIO EL DORADO 12"
    assert t.occurred_at == datetime(2026, 11, 30, 14, 5, tzinfo=BOG)


def test_promotions_are_ignored_but_never_real_transactions():
    from app.parsers import ignore_reason

    ad = ("Banco de Occidente: Porque tu mascota merece lo mejor. Inscribete al Club y recibe 5% de cashback. "
          "Aprovecha este beneficio exclusivo! Inscribete aqui: https://example.com/x Aplican TyC: https://example.com/y")
    assert ignore_reason(ad) == "promotion"
    assert ignore_reason("Bancolombia: Tu factura vence manana") is None  # unknown, kept for review
    # A recognized transaction is stored even if it happened to mention a promotion.
    assert p(BANCOLOMBIA_PURCHASE + " Aprovecha tu descuento en www.example.com") is not None
