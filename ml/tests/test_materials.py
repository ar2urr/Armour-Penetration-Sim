import random
import statistics

import pytest

from armoursim import (
    estimate, get_shell, make_ammo, make_jet, make_layer, make_plate, make_rod, make_shell, make_warhead,
    materials, simulate,
)
from armoursim.ap_limit import v50
from armoursim.impact import breakage_type, contact_velocity, impact_response, shock_pressure, shock_temperatures
from armoursim.long_rod import perforation_limit
from armoursim.materials import concrete_velocity, ground_velocity, hole_resistance, rod_factor, shell_factor, wall_depth
from armoursim.rod_erosion import erode, resistance_for_depth

m82 = make_ammo(853, 90, 10.94, get_shell("M82"))
rod = make_ammo(1650, 40, 4.5, make_rod(600, 25), 1.0, "G7")
heat = make_ammo(900, 105, 10, make_warhead(make_jet(700, 110, 80), 200))

# --- compared with real tests ---

def test_aluminium_against_ap_bullets():
    # .30 and .50 AP M2 bullets against 5083 (DTIC AD0309708): bullet, inches, angle, V50 in ft/s
    tests = [(30, .522, 0, 1370), (30, .522, 30, 1499), (30, .522, 45, 1731), (30, .522, 60, 2667),
             (30, 1.024, 0, 1995), (30, 1.024, 30, 2222), (30, 1.024, 45, 2754), (30, 1.497, 30, 2668),
             (50, .766, 30, 1367), (50, 1.497, 0, 1915), (50, 1.767, 30, 1969)]
    # only the steel core counts
    cores = {30: make_shell("AP", 6.17, 0.00526), 50: make_shell("AP", 10.87, 0.0259)}
    errors = []
    for bullet, inches, angle, fps in tests:
        v = v50(cores[bullet], inches * 25.4 * shell_factor("aluminium_5083"), angle)
        errors.append(v / (fps * 0.3048) - 1)
    assert abs(statistics.median(errors)) < 0.15
    assert max(abs(e) for e in errors) < 0.35

def test_concrete_against_76mm_ap():
    # 5.9 kg shell into 35.1 MPa concrete, m/s and m, read off figure 2 in Forrestal et al. (1993)
    tests = [(305, .20), (310, .23), (380, .25), (450, .37), (535, .42), (597, .60),
             (612, .50), (705, .66), (712, .61), (735, .70), (768, .74), (803, .75)]
    errors = [concrete_velocity(depth * 1000, 76.2, 5.9, 35.1) / v - 1 for v, depth in tests]
    assert abs(statistics.mean(errors)) < 0.08
    assert max(abs(e) for e in errors) < 0.15

@pytest.mark.parametrize("v, expected", [(1500, 1.76), (2000, 1.44)])
def test_titanium_against_rods(v, expected):
    # how much lighter titanium is than steel for the same protection (Gooch, US Army)
    steel = perforation_limit("tungsten", 100, 10, 17500, v, 270, 0)
    resistance = resistance_for_depth(steel, 100, v) * rod_factor("titanium_6al4v")
    titanium = erode(100, v, resistance, 17500, 4430)[-1]["depth_mm"]
    assert steel * 7850 / (titanium * 4430) == pytest.approx(expected, rel=0.15)

@pytest.mark.parametrize("material, low, high", [
    ("magnesium_az31b", .22, .28), ("aluminium_2024", .40, .48), ("polycarbonate", .01, .07),
    ("plexiglas", .06, .17), ("glass", .09, .23), ("fibreglass", .33, .47)])
def test_factor_against_thor_fragments(material, low, high):
    # mm of steel per mm, from the THOR fragment tests (DTIC AD0322781 and AD0336461)
    assert low <= shell_factor(material) <= high

def test_lead_melts_at_the_right_pressure():
    # melted lead was found after 25.6 GPa
    lead = materials["lead"]
    u = 100
    while shock_temperatures(lead, u)[1] - 273.15 < lead["melt_c"]:
        u += 10
    assert shock_pressure(lead, u) / 1e9 == pytest.approx(25.6, rel=0.15)

# --- things that always have to be true ---

@pytest.mark.parametrize("name", list(materials))
def test_every_material(name):
    m = materials[name]
    assert m["density"] > 0 and m["strength_gpa"] > 0 and 0 <= m["poisson"] < 0.5
    assert hole_resistance(name) > 0 and rod_factor(name) > 0
    for ammo in [m82, rod, heat]:
        thin = simulate(ammo, [make_layer(name, 5)], rng=random.Random(1))
        assert thin["perforated"]
        assert not simulate(ammo, [make_layer(name, 60000)], rng=random.Random(1))["perforated"]
        layer = thin["layers"][0]
        assert layer["shock_pressure_gpa"] > 0
        assert 0 < layer["compression_percent"] < 100
        assert layer["shock_temperature_c"] >= layer["after_shock_temperature_c"]
        assert 0 <= layer["melted_percent"] <= 100
        assert layer["hole_temperature_c"] >= -10

def test_armour_steel_layer_is_a_normal_plate():
    a = simulate(m82, [make_layer("armour_steel", 80)], 500, 30, rng=random.Random(3))
    assert a == simulate(m82, [make_plate(80)], 500, 30, rng=random.Random(3))

def test_pressure_is_the_same_on_both_sides():
    steel = materials["armour_steel"]
    aluminium = materials["aluminium_2024"]
    u = contact_velocity(aluminium, steel, 1000)
    assert shock_pressure(aluminium, u) == pytest.approx(shock_pressure(steel, 1000 - u), rel=1e-6)
    # same material on both sides -> exactly half the speed
    assert contact_velocity(steel, steel, 1000) == pytest.approx(500, abs=1e-3)

def test_faster_hit_is_hotter():
    slow = impact_response("copper", "armour_steel", 300, 300, 50, 76)
    fast = impact_response("copper", "armour_steel", 1500, 1500, 50, 76)
    for key in ["shock_pressure_gpa", "compression_percent", "shock_temperature_c", "hole_temperature_c"]:
        assert fast[key] > slow[key]

def test_slow_hit_springs_back():
    assert impact_response("armour_steel", "armour_steel", 20, 20, 50, 76)["springs_back"]
    assert not impact_response("armour_steel", "armour_steel", 800, 800, 50, 76)["springs_back"]

def test_how_things_break():
    for name, breakage in [("glass", "shatters"), ("concrete", "shatters"), ("alumina", "shatters"),
                           ("mild_steel", "bends and tears"), ("copper", "bends and tears"),
                           ("polycarbonate", "bends and tears"), ("cast_iron", "cracks"),
                           ("aramid_kevlar", "splits into layers"), ("sand", "crumbles")]:
        assert breakage_type(materials[name]) == breakage

@pytest.mark.parametrize("name", ["concrete", "granite", "wet_clay", "ice", "plywood"])
def test_thicker_walls_are_harder(name):
    last = 0
    for t in [50, 150, 300, 600, 1500, 4000]:
        if "concrete_mpa" in materials[name]:
            v = concrete_velocity(wall_depth(t, 76.2), 76.2, 5.9, materials[name]["concrete_mpa"])
        else:
            v = ground_velocity(t, 76.2, 5.9, name)
        assert v > last
        last = v

def test_ceramic_breaks_the_shell():
    result = simulate(m82, [make_layer("alumina", 30), make_plate(30)], rng=random.Random(0))
    assert result["shattered"]
    assert result["warnings"]

def test_spaced_layers_of_different_materials():
    layers = [make_layer("fibreglass", 50, 100), make_layer("titanium_6al4v", 40), make_plate(40)]
    result = simulate(m82, layers, rng=random.Random(0))
    assert [layer["material"] for layer in result["layers"]] == ["fibreglass", "titanium_6al4v", "armour_steel"]
    assert estimate(m82, layers, 50) == 1

def test_unknown_material():
    with pytest.raises(ValueError):
        make_layer("cheese", 100)
