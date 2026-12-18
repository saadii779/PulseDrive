"""Checks the driving states the app showed during trips (app 0.6 and later).

Parity: the laptop rebuilds each trip's 5-second windows and states from the raw
readings and compares them with the `state` events the app saved. They use the same
windows and rules, so anything short of 100% is a bug in one of the two.

Labels: a passenger can mark the shown state Correct or Wrong (`label` events,
value `shown=<state>;actual=<state>`). That measures how well the rules themselves
describe real driving, which parity cannot.
"""
from __future__ import annotations

import pandas as pd

from .context import driving_state
from .io import Recording
from .windows import build_windows

MAX_LISTED = 5


def _events(rec: Recording, kind: str) -> pd.DataFrame:
    events = rec.events
    if events is None or events.empty:
        return pd.DataFrame(columns=["time", "type", "value"])
    return events[events["type"] == kind]


def parity(recs: list[Recording]) -> dict:
    """How many windows got the same state on the phone and on the laptop."""
    trips = compared = matching = 0
    mismatches: list[tuple] = []
    for rec in recs:
        shown = _events(rec, "state").dropna(subset=["value"])
        if shown.empty:
            continue
        trips += 1
        windows = build_windows(rec)
        if windows.empty:
            continue
        windows = windows.assign(state=driving_state(windows)).sort_values("start")
        shown = (shown.rename(columns={"time": "start", "value": "app"})[["start", "app"]]
                 .sort_values("start"))
        # The app saves a state when it changes; each window carries the last one.
        both = pd.merge_asof(windows[["start", "state"]], shown, on="start",
                             direction="backward").dropna(subset=["app"])
        compared += len(both)
        same = both["app"] == both["state"]
        matching += int(same.sum())
        for row in both[~same].itertuples():
            if len(mismatches) < MAX_LISTED:
                mismatches.append((rec.trip_id, row.start, row.app, row.state))
    return {"trips": trips, "windows": compared, "matching": matching,
            "mismatches": mismatches}


def _parse(value) -> tuple[str, str] | None:
    parts = dict(kv.split("=", 1) for kv in str(value or "").split(";") if "=" in kv)
    if not parts.get("shown") or not parts.get("actual"):
        return None
    return parts["shown"], parts["actual"]


def labels(recs: list[Recording]) -> dict:
    """The passenger's checks: overall, per state shown, and what was confused."""
    checked = correct = 0
    by_shown: dict[str, list[int]] = {}
    confusions: dict[tuple[str, str], int] = {}
    for rec in recs:
        for value in _events(rec, "label")["value"]:
            pair = _parse(value)
            if pair is None:
                continue
            shown, actual = pair
            right = shown == actual
            checked += 1
            correct += right
            tally = by_shown.setdefault(shown, [0, 0])
            tally[0] += 1
            tally[1] += right
            if not right:
                confusions[pair] = confusions.get(pair, 0) + 1
    return {"checked": checked, "correct": correct, "by_shown": by_shown,
            "confusions": confusions}


def describe(par: dict, lab: dict) -> str:
    """One line for `check`."""
    if par["trips"] == 0 and lab["checked"] == 0:
        return "Driving state: no recorded states (trips from before app 0.6, or other apps)"
    share = f"{100 * par['matching'] / par['windows']:.0f}%" if par["windows"] else "–"
    line = (f"Driving state: app matches training on {par['matching']} of {par['windows']} "
            f"windows ({share}) in {par['trips']} trip{'s' if par['trips'] != 1 else ''}")
    if lab["checked"]:
        line += (f"; passenger checks: {lab['checked']}, correct {lab['correct']} "
                 f"({100 * lab['correct'] / lab['checked']:.0f}%)")
    else:
        line += "; no passenger checks"
    return line


LABELS = {"engineOff": "Engine off", "idling": "Idling", "decelerating": "Braking",
          "aggressiveAcceleration": "Hard acceleration", "accelerating": "Accelerating",
          "heavyLoad": "Heavy load", "highwayCruising": "Highway",
          "cityCruising": "City", "insufficient": "Not enough data"}


def _name(state: str) -> str:
    return LABELS.get(state, state)


def report_lines(par: dict, lab: dict) -> list[str]:
    """Section 8 of the training report (without its heading)."""
    if par["trips"] == 0 and lab["checked"] == 0:
        return ["No driving states were recorded in these files. The app saves them from "
                "version 0.6; older trips and other apps' files have none.", ""]
    lines = []
    if par["windows"]:
        share = 100 * par["matching"] / par["windows"]
        lines.append(f"**Phone vs laptop:** the same state on {par['matching']} of "
                     f"{par['windows']} windows ({share:.0f}%) in {par['trips']} trip(s). "
                     "Both use the same 5-second windows and rules, so anything below 100% "
                     "is a bug to report, not a driving question.")
        if par["mismatches"]:
            lines += ["", "| Trip | Window start (UTC) | Phone | Laptop |",
                      "|---|---|---|---|"]
            lines += [f"| {trip} | {at:%H:%M:%S} | {_name(app)} | {_name(laptop)} |"
                      for trip, at, app, laptop in par["mismatches"]]
    lines.append("")
    if lab["checked"]:
        lines += [f"**Passenger checks:** {lab['checked']}, of which {lab['correct']} correct "
                  f"({100 * lab['correct'] / lab['checked']:.0f}%). This is how well the "
                  "rules describe real driving.", "",
                  "| Shown | Checked | Correct | Share |", "|---|---|---|---|"]
        for state, (n, ok) in sorted(lab["by_shown"].items(), key=lambda kv: -kv[1][0]):
            lines.append(f"| {_name(state)} | {n} | {ok} | {100 * ok / n:.0f}% |")
        if lab["confusions"]:
            lines += ["", "Wrong calls: " + "; ".join(
                f"{_name(s)} shown, actually {_name(a)}: {n}"
                for (s, a), n in sorted(lab["confusions"].items(), key=lambda kv: -kv[1]))
                + "."]
        if lab["checked"] < 30:
            lines += ["", f"Only {lab['checked']} checks: too few to judge the rules. Aim "
                      "for 30 or more, spread over idling, city, highway and braking."]
    else:
        lines.append("No passenger checks yet. During a trip, a passenger can tap Correct "
                     "or Wrong on the Live screen.")
    lines.append("")
    return lines
