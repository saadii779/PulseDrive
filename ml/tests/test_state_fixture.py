import json

from make_state_fixture import FIXTURE, build


def test_state_fixture_is_current():
    assert json.loads(FIXTURE.read_text(encoding="utf-8")) == json.loads(json.dumps(build()))


def test_state_fixture_covers_every_case():
    states = {w["state"] for w in build()["windows"]}
    assert {"idling", "aggressiveAcceleration", "accelerating", "highwayCruising",
            "heavyLoad", "decelerating", "cityCruising", "insufficient"} <= states
