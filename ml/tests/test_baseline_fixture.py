"""The phone is tested against this file, so it must match the present pipeline."""
import json

import numpy as np
from make_baseline_fixture import FIXTURE, build


def _same(a, b, path=""):
    if isinstance(a, dict):
        assert a.keys() == b.keys(), path
        for key in a:
            _same(a[key], b[key], f"{path}/{key}")
    elif isinstance(a, list):
        assert len(a) == len(b), path
        for i, (x, y) in enumerate(zip(a, b)):
            _same(x, y, f"{path}/{i}")
    elif isinstance(a, float) and isinstance(b, (int, float)):
        assert np.isclose(a, b, atol=1e-6, rtol=1e-6), f"{path}: {a} != {b}"
    else:
        assert a == b, path


def test_fixture_is_current():
    _same(json.loads(json.dumps(build())), json.loads(FIXTURE.read_text(encoding="utf-8")))
