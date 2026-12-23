import random

import pytest

from armoursim import simulate
from armoursim.designer import (
    armour_weight, design_ammo, design_layers, design_problems, design_warnings, designs, full_design,
    muzzle_energy, normal_speed, shell_masses, steel_penetration,
)

shells = {name: full_design(design) for name, design in designs["shells"].items()}

# real weights in kg (penetrator, whole shell)
@pytest.mark.parametrize("name, penetrator, whole", [
    ("76 mm APC (Sherman)", 7.0, 7.0), ("88 mm APC (Tiger)", 10.2, 10.2), ("90 mm AP", 10.91, 10.91),
    ("90 mm tungsten core", 3.63, 7.6), ("105 mm HEAT", 10.2, 10.2)])
def test_weight_against_real_shells(name, penetrator, whole):
    masses = shell_masses(shells[name])
    assert masses[0] == pytest.approx(penetrator, rel=0.05)
    assert masses[1] == pytest.approx(whole, rel=0.10)

@pytest.mark.parametrize("name", list(shells))
def test_ready_made_shells(name):
    shell = shells[name]
    assert design_problems(shell) == []
    assert design_warnings(shell) == []
    ammo = design_ammo(shell)
    assert steel_penetration(ammo) > 80
    for armour in designs["armours"].values():
        result = simulate(ammo, design_layers(armour), 500, armour["slope_deg"], rng=random.Random(1))
        if result["perforated"]:
            assert result["stopped_share"] is None
        else:
            assert 0 <= result["stopped_share"] <= 1

def test_88mm_penetration():
    # the Tiger tables say about 120 mm at 100 m for a 30 degree plate, so straight on has to be more
    assert 120 < steel_penetration(design_ammo(shells["88 mm APC (Tiger)"]), 100) < 190

def test_longer_shell_is_heavier_and_goes_deeper():
    short = {**shells["90 mm AP"], "length_calibres": 2.6}
    long = {**shells["90 mm AP"], "length_calibres": 3.4}
    assert shell_masses(long)[1] > shell_masses(short)[1]
    assert steel_penetration(design_ammo(long)) > steel_penetration(design_ammo(short))
    # but the same gun can't fire it as fast
    assert normal_speed(long) < normal_speed(short)

def test_bigger_cone_goes_deeper():
    small = {**shells["105 mm HEAT"], "cone_mm": 60}
    assert steel_penetration(design_ammo(small)) < steel_penetration(design_ammo(shells["105 mm HEAT"]))

@pytest.mark.parametrize("change", [
    {"type": "rod", "rod_diameter_mm": 100}, {"type": "rod", "rod_length_mm": 100},
    {"type": "heat", "cone_mm": 200}, {"type": "HVAP", "core_diameter_mm": 85},
    {"type": "HVAP", "core_length_calibres": 9}])
def test_impossible_designs(change):
    assert design_problems({**shells["90 mm AP"], **change})

def test_too_fast():
    assert design_warnings({**shells["90 mm AP"], "velocity": 2000})
    assert muzzle_energy(shells["90 mm AP"]) == pytest.approx(3.97e6, rel=0.03)

def test_armour_weight():
    # 80 mm of steel is 628 kg per square metre
    assert armour_weight(designs["armours"]["Flat steel plate"]) == pytest.approx(628)
