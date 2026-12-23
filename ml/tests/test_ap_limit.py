import csv
import math
import statistics

import pytest

from armoursim.ap_limit import (
    extrapolated, get_shell, make_shell, model, penetration, penetration_interval,
    perforation_probability, shatter_probability, v50,
)

# 88 mm PzGr 39, this shell is not in the data the model was fitted on
pzgr39 = make_shell("APC", 88, 10.2)
decay = 1.2384e-4  # per metre, see test_full_calibre.py

@pytest.mark.parametrize("obliquity, range_m, published", [
    (0, 100, 162), (0, 500, 151), (0, 1000, 138), (0, 2000, 116),
    (30, 100, 132), (30, 500, 110), (30, 1000, 99), (30, 1500, 91), (30, 2000, 83),
])
def test_gun_the_model_never_saw(obliquity, range_m, published):
    v = 780 * math.exp(-decay * range_m)
    assert penetration(pzgr39, v, obliquity) == pytest.approx(published, rel=0.15)

def test_matches_the_firing_data():
    from armoursim.calibrate import data_path
    broken_values = {"S": 1, "BS": 0.75, "B": 0.5, "IS": 0.5, "IB": 0.25}
    errors = []
    with open(data_path) as f:
        for r in csv.DictReader(f):
            pred = v50(get_shell(r["shot"]), float(r["t_in"]) * 25.4, float(r["obl_deg"]),
                       float(r["bhn"]), r["armour"] == "cast", broken_values.get(r["breakup"], 0))
            errors.append(abs(pred / (float(r["v50_fps"]) * 0.3048) - 1))
    assert len(errors) == 287
    assert statistics.median(errors) < 0.05
    assert model["cv_median_abs_error"] < 0.05

@pytest.mark.parametrize("name", ["T33", "M82", "M304"])
def test_v50_goes_up_with_thickness_and_slope(name):
    shell = get_shell(name)
    td_min, td_max = model["range"]["td"][shell["type"]]
    for td in [td_min, (td_min + td_max) / 2, td_max]:
        speeds = [v50(shell, td * shell["diameter_mm"], a) for a in range(0, 81, 5)]
        assert speeds == sorted(speeds)
    for a in [0, 30, 60, 70]:
        speeds = [v50(shell, t, a) for t in range(20, 200, 10)]
        assert speeds == sorted(speeds)

def test_penetration_is_the_reverse_of_v50():
    shell = get_shell("M62")
    pen = penetration(shell, 700, 30)
    assert v50(shell, pen, 30) == pytest.approx(700, rel=1e-6)
    low, high = penetration_interval(shell, 700, 30)
    assert low < pen < high

def test_cast_is_weaker():
    shell = get_shell("M82")
    assert v50(shell, 100, cast=True) < v50(shell, 100)

def test_probability():
    shell = get_shell("M82")
    # at V50 a whole shell has a 50% chance, shattering can only make it lower
    assert 0.2 < perforation_probability(shell, v50(shell, 100), 100) <= 0.5
    assert perforation_probability(shell, 1200, 100) > 0.99

def test_shattering():
    t33 = get_shell("T33")
    assert v50(t33, 127, 0, broken=1) > 1.2 * v50(t33, 127, 0)
    # the cap should protect the shell
    p_ap = shatter_probability(make_shell("AP", 90, 10.9), 800, 100, 30)
    p_apc = shatter_probability(make_shell("APC", 90, 10.9), 800, 100, 30)
    assert p_apc < p_ap

def test_extrapolated():
    shell = get_shell("M82")
    assert not extrapolated(shell, 100, 30, 260)
    assert extrapolated(shell, 10, 30, 260)
    assert extrapolated(shell, 100, 75, 260)
