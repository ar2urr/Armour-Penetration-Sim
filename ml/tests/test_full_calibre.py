# checks against the 88 mm KwK 36 with PzGr 39 (10.2 kg, 780 m/s) at 0 degrees
# table from Bird & Livingston (2001), p. 61, https://en.wikipedia.org/wiki/8.8_cm_KwK_36
import math

import pytest

from armoursim import demarre_penetration, drag_decay_per_m, ricochet_probability, velocity_at_range

# range (m) -> penetration (mm)
table_88mm = {100: 162, 250: 158, 500: 151, 750: 144, 1000: 138,
              1250: 132, 1500: 126, 2000: 116, 2500: 106, 3000: 97}

# drag from only the first and the last row of the table
decay = 0.7 * math.log(table_88mm[100] / table_88mm[3000]) / 2900

def make_ref(velocity, penetration_mm):
    return {"calibre_mm": 88, "mass_kg": 10.2, "velocity": velocity, "penetration_mm": penetration_mm}

@pytest.mark.parametrize("range_m", [250, 500, 750, 1000, 1250, 1500, 2000, 2500])
def test_ranges_in_between(range_m):
    ref = make_ref(velocity_at_range(780, 100, decay), table_88mm[100])
    pen = demarre_penetration(ref, 88, 10.2, velocity_at_range(780, range_m, decay))
    assert pen == pytest.approx(table_88mm[range_m], rel=0.02)

def test_drag_coefficient_is_realistic():
    cd = decay / drag_decay_per_m(1.0, 88, 10.2)
    assert 0.25 < cd < 0.45

def test_same_shell_and_bigger_shell():
    ref = make_ref(780, 160)
    assert demarre_penetration(ref, 88, 10.2, 780) == pytest.approx(160)
    # twice the size (8x the mass) at the same speed goes twice as deep
    assert demarre_penetration(ref, 176, 81.6, 780) == pytest.approx(320)

def test_slope_reduces_penetration():
    ref = make_ref(780, 160)
    pens = [demarre_penetration(ref, 88, 10.2, 780, a) for a in [0, 30, 60]]
    assert pens == sorted(pens, reverse=True)
    assert demarre_penetration(ref, 88, 10.2, 780, 60, slope_exponent=1) == pytest.approx(80)

def test_ricochet_probability():
    results = [ricochet_probability(a) for a in [0, 48, 55.5, 63, 67, 71, 85]]
    assert results == pytest.approx([0, 0, 0.25, 0.5, 0.75, 1, 1])
    with pytest.raises(ValueError):
        ricochet_probability(50, (60, 50, 70))

def test_bad_inputs():
    ref = make_ref(780, 160)
    with pytest.raises(ValueError):
        demarre_penetration(ref, 0, 10.2, 780)
    with pytest.raises(ValueError):
        demarre_penetration(ref, 88, 10.2, 780, 90)
    with pytest.raises(ValueError):
        velocity_at_range(780, -1, 1e-4)
    with pytest.raises(ValueError):
        drag_decay_per_m(0.3, 88, 0)
