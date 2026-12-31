"""Turns a bank notification (SMS or email body) into a transaction.

Each bank has explicit patterns built from real messages (see tests/test_parsers.py).
Text is normalized first (accents removed, whitespace collapsed) so "realizó" and
"realizo" match the same pattern. A message no pattern recognizes is still stored,
unparsed, so it can be reviewed and a new pattern added later.
"""

import re
import unicodedata
from dataclasses import dataclass
from datetime import datetime
from typing import Callable, Literal

from .amounts import local_datetime, parse_amount_minor

Kind = Literal["purchase", "payment", "transfer_out", "transfer_in", "income"]
InstrumentType = Literal["debit_card", "credit_card", "account"]


@dataclass(frozen=True)
class ParsedTransaction:
    parser: str  # e.g. "bancolombia.purchase"
    institution: str
    kind: Kind
    amount_minor: int | None  # always positive; None when the bank doesn't say (entered by hand later)
    currency: str
    merchant: str | None
    instrument_type: InstrumentType
    instrument_last4: str | None
    counterparty_account: str | None
    occurred_at: datetime | None  # None: use when the message arrived

    @property
    def direction(self) -> Literal["out", "in"]:
        return "in" if self.kind in ("transfer_in", "income") else "out"


def normalize(text: str) -> str:
    stripped = "".join(c for c in unicodedata.normalize("NFKD", text) if not unicodedata.combining(c))
    return re.sub(r"\s+", " ", stripped).strip()


# Building blocks shared by the patterns.
AMOUNT = r"\$\s?(?P<amount>\d[\d.,]*\d|\d)"
DATE = r"(?P<date>\d{1,4}[/-]\d{1,2}[/-]\d{2,4})"
TIME = r"(?P<time>\d{1,2}:\d{2}(?::\d{2})?)"


@dataclass(frozen=True)
class Pattern:
    name: str
    institution: str
    kind: Kind
    regex: re.Pattern[str]
    instrument: Callable[[re.Match[str]], InstrumentType]
    # When the date/time isn't in `date` + `time` groups (see occidente.credencial_purchase).
    when: Callable[[re.Match[str], str], datetime | None] | None = None
    # Which named group holds the other side's account or key, if any.
    counterparty_group: str | None = "counterparty"


def _compact_when(m: re.Match[str], tz: str) -> datetime:
    """"a las 93012del 20261112": time is HHMMSS without leading zeros, date is YYYYMMDD."""
    hms = m.group("hms").zfill(6)
    ymd = m.group("ymd")
    return local_datetime(f"{ymd[:4]}/{ymd[4:6]}/{ymd[6:]}", f"{hms[:2]}:{hms[2:4]}:{hms[4:]}", tz)


def _card_type(m: re.Match[str]) -> InstrumentType:
    return "credit_card" if re.match(r"T\.?\s?Cr", m.group("instr"), re.I) else "debit_card"


PATTERNS: list[Pattern] = [
    # Bancolombia: Compraste $5.049,00 en STO 066 JARDIN DEL R con tu T.Deb *8032, el 29/11/2026 a las 18:05.
    Pattern(
        "bancolombia.purchase",
        "Bancolombia",
        "purchase",
        re.compile(
            rf"Compraste {AMOUNT} en (?P<merchant>.+?) con tu (?P<instr>T\.? ?(?:Deb|Cred?)\w*\.?) ?\*(?P<last4>\d+),? el {DATE} (?:a las )?{TIME}",
            re.I,
        ),
        _card_type,
    ),
    # Bancolombia: Pagaste $121,802.00 a FIDUCIARIA BANCOLOMBIA S A SOC desde tu producto 3153 el 29/11/2026 10:31:51.
    Pattern(
        "bancolombia.payment",
        "Bancolombia",
        "payment",
        re.compile(
            rf"Pagaste {AMOUNT} a (?P<merchant>.+?) desde tu (?:producto|cuenta) \*?(?P<last4>\d+),? el {DATE} (?:a las )?{TIME}",
            re.I,
        ),
        lambda m: "account",
    ),
    # Bancolombia: Transferiste $20,000.00 desde tu cuenta *3153 a la cuenta *3011310532 el 29/11/26 a las 13:58.
    Pattern(
        "bancolombia.transfer_out",
        "Bancolombia",
        "transfer_out",
        re.compile(
            rf"Transferiste {AMOUNT} desde tu cuenta \*?(?P<last4>\d+) a la cuenta \*?(?P<counterparty>\d+),? el {DATE} (?:a las )?{TIME}",
            re.I,
        ),
        lambda m: "account",
    ),
    # Ud realizo una compra en JOTA Y P GROUMET por $96.000.T. Credencial *4960, 2026/11/29, 02:54. Bco. Occidente ...
    Pattern(
        "occidente.purchase",
        "Banco de Occidente",
        "purchase",
        re.compile(
            rf"realizo una compra en (?P<merchant>.+?) por {AMOUNT}\.? ?T\.? ?(?P<instr>Credencial|Debito|Deb\w*) \*(?P<last4>\d+),? {DATE},? {TIME}",
            re.I,
        ),
        lambda m: "debit_card" if m.group("instr").lower().startswith("deb") else "credit_card",
    ),
    # Bancolombia: NAME, transferiste $50,000.00 a la llave KEY desde tu cuenta *3153 a NAME el 12/11/26 a las 10:15. Con Bre-b…
    Pattern(
        "bancolombia.transfer_key_out",
        "Bancolombia",
        "transfer_out",
        re.compile(
            rf"transferiste {AMOUNT} a la llave (?P<counterparty>\S+) desde tu cuenta \*?(?P<last4>\d+) a (?P<merchant>.+?) el {DATE} (?:a las )?{TIME}",
            re.I,
        ),
        lambda m: "account",
    ),
    # Bancolombia: NAME, recibiste una transferencia de NAME por $50,000.00 en tu cuenta *3153 conectada a la llave KEY el 12/11/26 a las 10:15.
    Pattern(
        "bancolombia.transfer_in",
        "Bancolombia",
        "transfer_in",
        re.compile(
            rf"recibiste una transferencia de (?P<merchant>.+?) por {AMOUNT} en tu cuenta \*?(?P<last4>\d+)(?: conectada a la llave \S+)? el {DATE} (?:a las )?{TIME}",
            re.I,
        ),
        lambda m: "account",
        counterparty_group=None,
    ),
    # Bancolombia: Transferiste $80,000.00 por Boton Bancolombia a MERCHANT desde producto *3153. 12/11/2026 10:15:30
    Pattern(
        "bancolombia.button_payment",
        "Bancolombia",
        "payment",
        re.compile(
            rf"Transferiste {AMOUNT} por Boton Bancolombia a (?P<merchant>.+?) desde producto \*?(?P<last4>\d+)\.? {DATE} (?:a las )?{TIME}",
            re.I,
        ),
        lambda m: "account",
    ),
    # Banco de Occidente informa que realizaste Compra en MERCHANT por $25000 el 12/11/2026 a las 10:15 desde Tarjeta Credito terminada en #4960.
    Pattern(
        "occidente.card_purchase",
        "Banco de Occidente",
        "purchase",
        re.compile(
            rf"realizaste Compra en (?P<merchant>.+?) por {AMOUNT} el {DATE} (?:a las )?{TIME} desde Tarjeta (?P<instr>Credito|Debito) terminada en #?(?P<last4>\d+)",
            re.I,
        ),
        lambda m: "debit_card" if m.group("instr").lower().startswith("deb") else "credit_card",
    ),
    # Banco Occidente informa que realizo Compra por $45,000.00 en MERCHANTcon la T Credencial #4960, a las 93012del 20261112.
    Pattern(
        "occidente.credencial_purchase",
        "Banco de Occidente",
        "purchase",
        re.compile(
            rf"realizo Compra por {AMOUNT} en (?P<merchant>.+?) ?con la T\.? ?(?P<instr>Credencial|Debito\w*) #?\*?(?P<last4>\d+),? a las (?P<hms>\d{{3,6}}) ?del (?P<ymd>\d{{8}})",
            re.I,
        ),
        lambda m: "debit_card" if m.group("instr").lower().startswith("deb") else "credit_card",
        when=_compact_when,
    ),
    # Bancolombia: Recibiste una transferencia por $50,000 de NAME en tu cuenta **3153, el 16/12/2026 a las 12:41.
    # (Sent without a key: the amount comes before the name.)
    Pattern(
        "bancolombia.transfer_received",
        "Bancolombia",
        "transfer_in",
        re.compile(
            rf"recibiste una transferencia por {AMOUNT} de (?P<merchant>.+?) en tu cuenta \**(?P<last4>\d+),? el {DATE} (?:a las )?{TIME}",
            re.I,
        ),
        lambda m: "account",
        counterparty_group=None,
    ),
    # Bancolombia: Recibiste un pago por $9,999,999.99 de CAPGEMINI CAPGE a tu cuenta AHORROS, el 08:15 a las 28/11/2026.
    # (Bancolombia really writes the time after "el" and the date after "a las".)
    Pattern(
        "bancolombia.payment_received",
        "Bancolombia",
        "income",
        re.compile(
            rf"Recibiste un pago (?:de \w+ )?por {AMOUNT} de (?P<merchant>.+?) a tu cuenta \w+,? el {TIME} a las {DATE}",
            re.I,
        ),
        lambda m: "account",
    ),
    # Bancolombia informa que la transferencia internacional fue depositada en tu cuenta de manera exitosa.
    # No amount and no date in the message: the amount is entered by hand in the app.
    Pattern(
        "bancolombia.international_in",
        "Bancolombia",
        "transfer_in",
        re.compile(r"transferencia internacional fue depositada en tu cuenta", re.I),
        lambda m: "account",
        when=lambda m, tz: None,
        counterparty_group=None,
    ),
    # Bancolombia: Recibiste una consignacion por $600,000 desde el corresponsal BARRIO X en MONTERIA, el 30/11/26 14:05.
    Pattern(
        "bancolombia.deposit",
        "Bancolombia",
        "transfer_in",
        re.compile(
            rf"Recibiste una consignacion por {AMOUNT}(?: desde (?:el )?(?:corresponsal )?(?P<merchant>.+?)(?: en [^,]+)?)?,? el {DATE} (?:a las )?{TIME}",
            re.I,
        ),
        lambda m: "account",
        counterparty_group=None,
    ),
]


def parse(body: str, *, timezone: str, currency: str) -> ParsedTransaction | None:
    text = normalize(body)
    for p in PATTERNS:
        m = p.regex.search(text)
        if not m:
            continue
        groups = m.groupdict()
        merchant = groups.get("merchant")
        return ParsedTransaction(
            parser=p.name,
            institution=p.institution,
            kind=p.kind,
            amount_minor=parse_amount_minor(groups["amount"]) if groups.get("amount") else None,
            currency=currency,
            merchant=(merchant.strip(" .,") or None) if merchant else None,
            instrument_type=p.instrument(m),
            instrument_last4=groups.get("last4"),
            counterparty_account=groups.get(p.counterparty_group) if p.counterparty_group else None,
            occurred_at=p.when(m, timezone) if p.when else local_datetime(m.group("date"), m.group("time"), timezone),
        )
    return None


_CODE_WORDS = re.compile(r"\b(clave|codigo|otp|token|contrasena|password)\b", re.I)


def looks_like_secret(body: str) -> bool:
    """Verification-code messages must never be stored, even if a Shortcut sends one."""
    return bool(_CODE_WORDS.search(normalize(body)))


# Bank messages that are not money moving: app logins, declined purchases.
_NOT_TRANSACTIONS = re.compile(
    r"(fue rechazada|has ingresado de manera exitosa|ingresaste a tu app|inicio de sesion)", re.I
)


# Marketing from the same senders: links, sign-up and terms wording. Only checked on
# messages no parser recognized, so a real transaction is never dropped.
_PROMOTION = re.compile(
    r"(https?://|www\.|inscribete|aplican tyc|terminos y condiciones|cashback|beneficio exclusivo|aprovecha|promocion|descuento)",
    re.I,
)


def ignore_reason(body: str) -> str | None:
    """Why an unparsed message should not be stored at all, or None to keep it for review."""
    text = normalize(body)
    if looks_like_secret(body):
        return "verification code"
    if _NOT_TRANSACTIONS.search(text):
        return "not a transaction"
    if _PROMOTION.search(text):
        return "promotion"
    return None
