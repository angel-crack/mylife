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

Kind = Literal["purchase", "payment", "transfer_out", "transfer_in"]
InstrumentType = Literal["debit_card", "credit_card", "account"]


@dataclass(frozen=True)
class ParsedTransaction:
    parser: str  # e.g. "bancolombia.purchase"
    institution: str
    kind: Kind
    amount_minor: int  # always positive; `direction` says which way money moved
    currency: str
    merchant: str | None
    instrument_type: InstrumentType
    instrument_last4: str | None
    counterparty_account: str | None
    occurred_at: datetime

    @property
    def direction(self) -> Literal["out", "in"]:
        return "in" if self.kind == "transfer_in" else "out"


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
            amount_minor=parse_amount_minor(m.group("amount")),
            currency=currency,
            merchant=merchant.strip(" .,") if merchant else None,
            instrument_type=p.instrument(m),
            instrument_last4=groups.get("last4"),
            counterparty_account=groups.get("counterparty"),
            occurred_at=local_datetime(m.group("date"), m.group("time"), timezone),
        )
    return None


_CODE_WORDS = re.compile(r"\b(clave|codigo|otp|token|contrasena|password)\b", re.I)


def looks_like_secret(body: str) -> bool:
    """Verification-code messages must never be stored, even if a Shortcut sends one."""
    return bool(_CODE_WORDS.search(normalize(body)))
