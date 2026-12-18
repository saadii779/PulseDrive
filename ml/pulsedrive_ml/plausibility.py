"""Readings no working sensor can produce, kept out of every model.

The rules live in ml/reading_rules.json, shared with the app (which shows the same
marks in its readings check). A coolant sensor with an open wire reports exactly
-40 °C; averaged into a window, that one reading would teach the baseline a wrong
normal. Fuel trims and MAP have no rule: extreme values there are real fault
evidence.
"""
from __future__ import annotations

import json
from pathlib import Path

import numpy as np
import pandas as pd

RULES_PATH = Path(__file__).resolve().parents[1] / "reading_rules.json"
MIN_STEP_S = 0.1


def load_rules(path: str | Path | None = None) -> dict[str, dict]:
    data = json.loads(Path(path or RULES_PATH).read_text(encoding="utf-8"))
    return data["rules"]


def _rejects(values: pd.Series, rule: dict) -> pd.Series:
    out = pd.Series(False, index=values.index)
    for sentinel in rule.get("sentinels", []):
        out |= np.isclose(values, sentinel, atol=1e-6)
    if "min" in rule:
        out |= values < rule["min"]
    if "max" in rule:
        out |= values > rule["max"]
    if "allowed" in rule:
        allowed = np.array(rule["allowed"], dtype=float)
        out |= ~values.apply(lambda v: bool(np.isclose(v, allowed, atol=1e-6).any()))
    return out


def _spikes(times: pd.Series, values: pd.Series, limit: float) -> pd.Series:
    """A reading whose step in and step out both exceed the limit per second, in
    opposite directions. The first and last readings have one neighbour only."""
    secs = times.diff().dt.total_seconds().clip(lower=MIN_STEP_S)
    rate_in = values.diff() / secs
    rate_out = rate_in.shift(-1)
    return ((rate_in.abs() > limit) & (rate_out.abs() > limit)
            & (np.sign(rate_in) != np.sign(rate_out))).fillna(False)


def mark(samples: pd.DataFrame, rules: dict[str, dict] | None = None) -> pd.Series:
    """True for each valid reading that breaks a rule. Other rows are never marked."""
    rules = load_rules() if rules is None else rules
    out = pd.Series(False, index=samples.index)
    valid = samples[(samples["quality"] == "valid") & samples["value"].notna()]
    for name, rows in valid.groupby("name"):
        rule = rules.get(name)
        if rule is None:
            continue
        values = rows["value"].astype(float)
        bad = _rejects(values, rule)
        out.loc[bad[bad].index] = True
        if "max_step_per_s" in rule:
            good = rows[~bad].sort_values("time")
            spikes = _spikes(good["time"], good["value"].astype(float),
                             float(rule["max_step_per_s"]))
            out.loc[spikes[spikes].index] = True
    return out


def counts(samples: pd.DataFrame, rules: dict[str, dict] | None = None) -> dict[str, int]:
    marked = mark(samples, rules)
    return {str(k): int(v) for k, v in samples.loc[marked, "name"].value_counts().items()}
