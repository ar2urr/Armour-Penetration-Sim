import math
import random

import pytest

from armoursim import make_plate, simulate
from armoursim.designer import design_ammo, designs, full_design, steel_penetration
from armoursim.shapes import crossings, cut_parts, drawings, drawn_ammo, drawn_layers, inspect_shell, nose_drag

def box(material, x1, x2, y1, y2):
    return {"material": material, "points": [[x1, y1], [x1, y2], [x2, y2], [x2, y1]]}

def shell(*parts, velocity=800):
    return {"velocity": velocity, "gun_mm": 120, "build_quality": 85, "parts": list(parts)}

def test_line_through_a_box():
    hits = crossings(box("glass", 10, 30, -5, 5)["points"], [0, 0], [1, 0])
    assert [hit["distance"] for hit in hits] == pytest.approx([10, 30])
    assert hits[0]["cos"] == pytest.approx(1)

def test_later_parts_are_on_top():
    parts = [box("glass", 0, 100, -5, 5), box("empty", 40, 60, -5, 5)]
    pieces = cut_parts(parts, [0, 0], [1, 0])
    assert [(p["part"], p["start"], p["end"]) for p in pieces] == [(0, 0, 40), (1, 40, 60), (0, 60, 100)]

def test_weight_of_simple_shapes():
    # cylinder, then a cone
    info = inspect_shell(shell(box("armour_steel", 0, 200, 0, 40)))
    assert info["mass_kg"] == pytest.approx(7850 * math.pi * 0.04**2 * 0.2)
    cone = {"material": "armour_steel", "points": [[0, 0], [0, 40], [240, 0]]}
    assert inspect_shell(shell(cone))["mass_kg"] == pytest.approx(7850 * math.pi * 0.04**2 * 0.24 / 3, rel=0.001)
    # a pipe
    pipe = shell(box("armour_steel", 0, 200, 0, 40), box("empty", 0, 200, 0, 20))
    assert inspect_shell(pipe)["mass_kg"] == pytest.approx(7850 * math.pi * (0.04**2 - 0.02**2) * 0.2)

@pytest.mark.parametrize("name, kind, mass", [
    ("Solid steel shell (AP)", "AP", 6.8), ("Shell with a cap (APC)", "APC", 7.0),
    ("Tungsten core (HVAP)", "HVAP", 7.6), ("Long rod", "rod", 4.9), ("Shaped charge (HEAT)", "heat", 10.2)])
def test_ready_made_shells(name, kind, mass):
    info = inspect_shell(drawings["shells"][name])
    assert info["kind"] == kind
    assert info["problems"] == [] and info["warnings"] == []
    assert info["mass_kg"] == pytest.approx(mass, rel=0.15)
    ammo = drawn_ammo(drawings["shells"][name], info)
    assert steel_penetration(ammo) > 80

def test_drawn_shell_is_the_same_as_a_designed_one():
    drawn = drawings["shells"]["Solid steel shell (AP)"]
    a = steel_penetration(drawn_ammo(drawn, inspect_shell(drawn)))
    designed = full_design({"type": "AP", "calibre_mm": 76.2, "velocity": 792, "length_calibres": 2.98})
    assert a == pytest.approx(steel_penetration(design_ammo(designed)), rel=0.02)

def test_bad_shells():
    assert inspect_shell(shell())["problems"]
    assert inspect_shell(shell(box("rubber", 0, 200, 0, 40)))["problems"]
    assert inspect_shell(shell(box("armour_steel", 0, 200, 0, 40), box("empty", -9, 209, 0, 50)))["problems"]
    backwards = shell(box("explosive", 0, 200, 0, 40), {"material": "copper", "points": [[100, 0], [100, 40], [200, 0]]})
    assert inspect_shell(backwards)["problems"]

def test_longer_nose_has_less_drag():
    values = [nose_drag(n / 10) for n in range(40)]
    assert values == sorted(values, reverse=True)

@pytest.mark.parametrize("name", list(drawings["shells"]))
@pytest.mark.parametrize("slope", [0, 30, 55])
def test_leaning_plate_is_the_same_as_a_slope(name, slope):
    drawn = drawings["shells"][name]
    ammo = drawn_ammo(drawn, inspect_shell(drawn))
    a = math.radians(slope)
    # 60 mm plate that leans back
    points = [[-900 * math.sin(a), -900 * math.cos(a)], [900 * math.sin(a), 900 * math.cos(a)]]
    points += [[points[1][0] + 60 / math.cos(a), points[1][1]], [points[0][0] + 60 / math.cos(a), points[0][1]]]
    layers = drawn_layers({"parts": [{"material": "armour_steel", "points": points}]}, [0, 10])
    assert layers[0]["thickness_mm"] == pytest.approx(60)
    assert layers[0]["angle"] == pytest.approx(slope, abs=1e-4)
    got = simulate(ammo, layers, rng=random.Random(2))
    expected = simulate(ammo, [make_plate(60)], slope_deg=slope, rng=random.Random(2))
    for key in ["perforated", "shattered", "ricochet"]:
        assert got[key] == expected[key]
    assert got["residual_velocity"] == pytest.approx(expected["residual_velocity"], rel=1e-3)

def test_turned_target():
    # 30 degrees sideways on a flat plate, and 45 + 45 on a leaning one
    plate = {"parts": [box("armour_steel", 0, 80, -300, 300)]}
    layer = drawn_layers(plate, [0, 0], 0, 30)[0]
    assert layer["angle"] == pytest.approx(30)
    assert layer["thickness_mm"] == pytest.approx(80)
    leaning = {"parts": [{"material": "armour_steel", "points": [[-300, -300], [300, 300], [400, 300], [-200, -300]]}]}
    assert drawn_layers(leaning, [0, 0], 0, 45)[0]["angle"] == pytest.approx(60)

def test_aim_matters():
    bunker = drawings["armours"]["Bunker with a slit"]
    assert len(drawn_layers(bunker, [0, -150])) == 1
    assert drawn_layers(bunker, [0, 140]) == []
    turret = drawings["armours"]["Round cast turret"]
    low = drawn_layers(turret, [0, 0])[0]
    high = drawn_layers(turret, [0, 350])[0]
    assert high["angle"] > low["angle"] + 30

def test_gap_between_layers():
    layers = drawn_layers(drawings["armours"]["Spaced armour"], [0, 250])
    assert [layer["thickness_mm"] for layer in layers] == pytest.approx([20, 60], rel=0.01)
    # 350 mm from front to front, minus the first plate
    assert layers[0]["gap_behind_mm"] == pytest.approx((350 - 20 / math.cos(math.radians(30))) * math.cos(math.radians(30)), rel=0.01)
