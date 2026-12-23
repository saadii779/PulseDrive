"""Which trips may teach the baseline what "normal" is.

A trip recorded while the car already had a fault must never become part of the
baseline: then the fault would look normal and never be flagged.
"""
from __future__ import annotations

from dataclasses import dataclass, field

from .io import Recording


@dataclass
class GateResult:
    accepted: list[Recording] = field(default_factory=list)
    rejected: dict[str, str] = field(default_factory=dict)


def _reason(rec: Recording, allow_unchecked: bool, min_minutes: float) -> str | None:
    times = rec.samples["time"]
    minutes = (times.max() - times.min()).total_seconds() / 60 if len(times) else 0
    if minutes < min_minutes:
        return "short"
    tag = rec.meta.get("tag", "normal") or "normal"
    if tag in ("test", "known_fault"):
        return f"tag:{tag}"
    mil = rec.meta.get("mil_on", "")
    if mil == "1":
        return "mil_on"
    stored = rec.meta.get("stored_codes", "")
    if stored not in ("", "none"):
        return "stored_codes"
    if rec.meta.get("pending_codes", "") not in ("", "none"):
        return "pending_codes"
    if mil == "" and not allow_unchecked:
        return "unchecked"
    return None


def gate_trips(recs: list[Recording], allow_unchecked: bool = False,
               min_minutes: float = 1.0) -> GateResult:
    result = GateResult()
    for rec in recs:
        reason = _reason(rec, allow_unchecked, min_minutes)
        if reason is None:
            result.accepted.append(rec)
        else:
            result.rejected[rec.trip_id] = reason
    return result
