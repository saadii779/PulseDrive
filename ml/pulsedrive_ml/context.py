"""Driving state of each window (idling, city, highway, accelerating...).

Adapted with permission from AutoPulseAI (github.com/Arslan30000/autoPulse-mobile),
ml/driving_context/rules.py (evaluate). The same transparent rules and hysteresis,
applied to 5-second window means instead of live readings.
"""
from __future__ import annotations

import math

import pandas as pd

STATES = ("engineOff", "idling", "decelerating", "aggressiveAcceleration", "accelerating",
          "heavyLoad", "highwayCruising", "cityCruising", "insufficient")


def evaluate(speed: float, rpm: float, load: float, throttle: float, acceleration: float,
             previous: str = "reading") -> str:
    if speed <= (2 if previous == "idling" else 1):
        return "engineOff" if rpm < 200 else "idling"
    if rpm < 200:
        return "insufficient"
    if acceleration <= (-.35 if previous == "decelerating" else -.55):
        return "decelerating"
    if (acceleration >= (1.2 if previous == "aggressiveAcceleration" else 1.5)
            and load >= 60 and throttle >= 25):
        return "aggressiveAcceleration"
    if acceleration >= (.15 if previous == "accelerating" else .25):
        return "accelerating"
    if load >= (72 if previous == "heavyLoad" else 80):
        return "heavyLoad"
    return "highwayCruising" if speed >= (75 if previous == "highwayCruising" else 80) \
        else "cityCruising"


def driving_state(windows: pd.DataFrame) -> pd.Series:
    """One state per window, in window order, with each trip's history as context."""
    def get(row, name):
        value = getattr(row, name, float("nan"))
        return float("nan") if value is None else float(value)

    states = []
    previous_trip = None
    previous = "reading"
    last_speed = last_start = None
    for row in windows.itertuples():
        if row.trip_id != previous_trip:
            previous_trip, previous, last_speed, last_start = row.trip_id, "reading", None, None
        speed, rpm = get(row, "speed"), get(row, "rpm")
        if math.isnan(speed) or math.isnan(rpm):
            states.append("insufficient")
            continue
        load = get(row, "load")
        throttle = get(row, "throttle")
        load = 0.0 if math.isnan(load) else load
        throttle = 0.0 if math.isnan(throttle) else throttle
        acceleration = 0.0
        if last_speed is not None and (row.start - last_start).total_seconds() == 5:
            acceleration = (speed - last_speed) / 3.6 / 5
        state = evaluate(speed, rpm, load, throttle, acceleration, previous)
        states.append(state)
        previous, last_speed, last_start = state, speed, row.start
    return pd.Series(states, index=windows.index, name="state")
