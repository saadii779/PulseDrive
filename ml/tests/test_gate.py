from datetime import datetime, timedelta, timezone

from pulsedrive_ml.gate import gate_trips
from synth import make_trip

START = datetime(2026, 12, 1, 4, tzinfo=timezone.utc)


def trip(i, **kw):
    return make_trip(START + timedelta(hours=i), kw.pop("minutes", 3), seed=i, **kw)


def test_gate_reasons():
    healthy = trip(0)
    mil = trip(1, scan={"mil_on": "1", "dtc_count": "1", "stored_codes": "P0133",
                        "pending_codes": "none"})
    codes = trip(2, scan={"mil_on": "0", "dtc_count": "1", "stored_codes": "P0420",
                          "pending_codes": "none"})
    pending = trip(6, scan={"mil_on": "0", "dtc_count": "0", "stored_codes": "none",
                            "pending_codes": "P0480"})
    tagged = trip(3, tag="test")
    short = trip(4, minutes=0.5)
    unchecked = trip(5, scan={})
    unchecked.meta.update({"mil_on": "", "scan_utc": ""})
    result = gate_trips([healthy, mil, codes, pending, tagged, short, unchecked])
    assert [r.trip_id for r in result.accepted] == [healthy.trip_id]
    assert result.rejected == {
        mil.trip_id: "mil_on",
        codes.trip_id: "stored_codes",
        pending.trip_id: "pending_codes",
        tagged.trip_id: "tag:test",
        short.trip_id: "short",
        unchecked.trip_id: "unchecked",
    }


def test_gate_allow_unchecked():
    unchecked = trip(0, scan={})
    unchecked.meta.update({"mil_on": "", "scan_utc": ""})
    result = gate_trips([unchecked], allow_unchecked=True)
    assert len(result.accepted) == 1


def test_gate_known_fault_tag():
    result = gate_trips([trip(0, tag="known_fault")])
    assert list(result.rejected.values()) == ["tag:known_fault"]
