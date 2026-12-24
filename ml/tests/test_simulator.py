import math
import random

import pytest

from armoursim import (
    estimate, get_shell, make_ammo, make_jet, make_plate, make_rod, make_special, make_warhead, simulate,
)
from armoursim.ap_limit import perforation_probability

m62 = make_ammo(792, 76.2, 7.0, get_shell("M62"))
rod = make_ammo(1650, 40, 4.5, make_rod(600, 25), 1.0, "G7")
heat = make_ammo(900, 105, 10, make_warhead(make_jet(700, 110, 80), 200))

def test_same_seed_same_shot():
    a = simulate(m62, [make_plate(80)], 500, 30, rng=random.Random(7))
    b = simulate(m62, [make_plate(80)], 500, 30, rng=random.Random(7))
    assert a == b

def test_76mm_against_the_panther():
    # Isigny 1944: 76 mm APC failed on the 80 mm / 55 degree front at 200 yards
    assert estimate(m62, [make_plate(80)], 300, range_m=183, slope_deg=55) < 0.05
    # but it should go through the side
    assert estimate(m62, [make_plate(50)], 300, range_m=500, slope_deg=30) > 0.95

@pytest.mark.parametrize("ammo", [m62, rod, heat])
def test_very_thin_and_very_thick_plate(ammo):
    assert estimate(ammo, [make_plate(30)], 30) == 1
    assert estimate(ammo, [make_plate(1500)], 30) == 0

@pytest.mark.parametrize("ammo, t, shots", [(m62, 110, 400), (rod, 540, 40), (heat, 390, 400)])
def test_chance_goes_down_with_thickness(ammo, t, shots):
    p = [estimate(ammo, [make_plate(t * k)], shots) for k in [0.8, 1.0, 1.2]]
    assert p[0] >= p[1] >= p[2]
    assert p[0] > p[2]

def test_simulated_chance_matches_the_formula():
    p = perforation_probability(m62["penetrator"], 792, 135)
    assert estimate(m62, [make_plate(135)], 4000) == pytest.approx(p, abs=0.03)

def test_less_is_left_after_two_plates():
    one = simulate(rod, [make_plate(100)], rng=random.Random(1))
    two = simulate(rod, [make_plate(100, gap_behind_mm=300), make_plate(100)], rng=random.Random(1))
    assert two["perforated"]
    assert two["layers_perforated"] == 2
    assert two["residual_length_mm"] < one["residual_length_mm"] < 600
    assert two["residual_velocity"] < one["residual_velocity"]
    assert len(one["fragments"]) > 0

def test_special_armour():
    # good against HEAT but not against rods
    layers = [make_special(ke_mm=50, ce_mm=600)]
    assert estimate(heat, layers, 30) == 0
    assert estimate(rod, layers, 30) == 1

def test_warnings():
    assert simulate(m62, [make_plate(5)], rng=random.Random(0))["warnings"]
    assert simulate(rod, [make_plate(50)], slope_deg=80, rng=random.Random(0))["warnings"]
    # target is turned away
    assert not simulate(m62, [make_plate(80)], side_angle_deg=120)["perforated"]

def test_no_armour():
    assert simulate(m62, [])["perforated"]

# --- bouncing off ---

def steep_shots(ammo, plate, angle, count=200):
    return [simulate(ammo, [plate], slope_deg=angle, rng=random.Random(i)) for i in range(count)]

def test_steep_ricochet_saves_the_plate():
    # at 74 degrees every shell bounces, also from a plate it would have beaten
    results = steep_shots(m62, make_plate(15), 74)
    assert all(r["ricochet"] and not r["perforated"] for r in results)
    # up to 70 degrees the bounces are already in the firing tests, so nothing changes there
    assert sum(r["perforated"] for r in steep_shots(m62, make_plate(15), 65)) > 190

def test_very_thin_plates_break_instead():
    # 76.2 mm shell and 10 mm of steel: more than 7 times wider
    results = steep_shots(m62, make_plate(10), 74)
    assert not any(r["ricochet"] and r["stopped_share"] == math.cos(math.radians(74)) for r in results)
    assert sum(r["perforated"] for r in results) > 190

def test_rods_and_heat_do_not_bounce():
    for ammo in [rod, heat]:
        assert not any(r["ricochet"] for r in steep_shots(ammo, make_plate(15), 74, 20))

# --- outside of the tested range ---

def test_rods_outside_the_equation():
    for bhn, used in [(100, 150), (600, 500)]:
        result = simulate(rod, [make_plate(100, bhn)], rng=random.Random(1))
        same = simulate(rod, [make_plate(100, used)], rng=random.Random(1))
        assert result["residual_velocity"] == same["residual_velocity"]
        assert any("outside the long-rod equation" in w for w in result["warnings"]) and not same["warnings"]
    short = make_ammo(1650, 40, 4.5, make_rod(80, 25), 1.0, "G7")
    result = simulate(short, [make_plate(10)], rng=random.Random(1))
    assert not result["perforated"] and "too short" in result["warnings"][0]

def test_heat_warns_when_the_fuse_could_fail():
    assert any("fuse" in w for w in simulate(heat, [make_plate(10)], slope_deg=80)["warnings"])
    assert not simulate(heat, [make_plate(10)], slope_deg=70)["warnings"]
