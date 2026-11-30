"""Amounts and dates as Colombian banks write them in notifications."""

import re
from datetime import date, datetime, time
from zoneinfo import ZoneInfo


def parse_amount_minor(text: str) -> int:
    """Amount in minor units (cents) from "$5.049,00", "$121,802.00", "$96.000", "20000".

    Banks mix both conventions, even within one bank. The last separator decides:
    followed by 1–2 digits it is the decimal mark, followed by 3 it groups thousands.
    """
    s = text.strip().lstrip("$").strip()
    if not re.fullmatch(r"\d[\d.,]*", s) or not s[-1].isdigit():
        raise ValueError(f"Not an amount: {text!r}")
    last = max(s.rfind("."), s.rfind(","))
    if last == -1:
        return int(s) * 100
    tail = s[last + 1 :]
    if len(tail) in (1, 2):
        whole = re.sub(r"[.,]", "", s[:last]) or "0"
        return int(whole) * 100 + int(tail.ljust(2, "0"))
    if len(tail) == 3:
        return int(re.sub(r"[.,]", "", s)) * 100
    raise ValueError(f"Ambiguous amount: {text!r}")


def parse_date(text: str) -> date:
    """"29/11/2026", "29/11/26" (day first) or "2026/11/29" (year first); "-" works too."""
    parts = re.split(r"[/-]", text.strip())
    if len(parts) != 3 or not all(p.isdigit() for p in parts):
        raise ValueError(f"Not a date: {text!r}")
    if len(parts[0]) == 4:
        y, m, d = (int(p) for p in parts)
    else:
        d, m, y = (int(p) for p in parts)
        if y < 100:
            y += 2000
    return date(y, m, d)


def parse_time(text: str) -> time:
    parts = [int(p) for p in text.strip().split(":")]
    return time(*parts)


def local_datetime(day: str, clock: str, tz: str) -> datetime:
    return datetime.combine(parse_date(day), parse_time(clock), tzinfo=ZoneInfo(tz))
