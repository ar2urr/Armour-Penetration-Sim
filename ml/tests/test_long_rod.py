import math

import pytest

from armoursim import min_velocity, perforation_limit, working_length

# the older formula from Lanz & Odermatt (1992), eq. 1, fitted to 41 other shots
# returns the plate thickness, its rod length is one diameter shorter
def limit_1992(length, diameter, rod_density, velocity, tensile_mpa, obliquity):
    ld = length / diameter - 1
    a = ld + 3.77 * (1 - math.tanh((ld - 10) / 6.89))
    slope_part = math.cos(math.radians(obliquity)) ** 0.745
    speed_part = math.exp(-25.9 * tensile_mpa * 1e6 / (rod_density * velocity**2))
    return diameter * a * slope_part * math.sqrt(rod_density / 7850) * speed_part

@pytest.mark.parametrize("velocity", [1300, 1500, 1700, 1900])
@pytest.mark.parametrize("obliquity", [30, 60, 70])
@pytest.mark.parametrize("ld", [15, 20, 30])
def test_agrees_with_1992_formula(velocity, obliquity, ld):
    # 810 MPa is about 240 BHN
    new = perforation_limit("tungsten", 25 * ld, 25, 17500, velocity, 240, obliquity)
    new = new * math.cos(math.radians(obliquity))
    old = limit_1992(25 * ld, 25, 17500, velocity, 810, obliquity)
    assert new == pytest.approx(old, rel=0.10)

def test_result_is_line_of_sight():
    flat = perforation_limit("tungsten", 700, 25, 17500, 1600, 260)
    sloped = perforation_limit("tungsten", 700, 25, 17500, 1600, 260, obliquity=60)
    assert sloped > flat
    assert sloped * math.cos(math.radians(60)) < flat

def test_working_length():
    assert working_length(500, 25) == 500
    # a pointed nose has a third of the volume of the cylinder
    assert working_length(500, 25, frustum_length=60) == pytest.approx(460)
    assert working_length(500, 25, 60, 25) == pytest.approx(500)

def test_hardness():
    # harder plate is better, harder steel rod goes deeper
    hard_plate = perforation_limit("tungsten", 700, 25, 17500, 1600, 350)
    soft_plate = perforation_limit("tungsten", 700, 25, 17500, 1600, 250)
    assert hard_plate < soft_plate
    soft_rod = perforation_limit("steel", 300, 25, 7850, 1600, 270, rod_bhn=300)
    hard_rod = perforation_limit("steel", 300, 25, 7850, 1600, 270, rod_bhn=600)
    assert hard_rod > soft_rod

@pytest.mark.parametrize("change", [
    {"working_length": 90},
    {"obliquity": 76},
    {"target_bhn": 140},
    {"target_bhn": 510},
    {"velocity": 900},
    {"material": "steel"},
    {"material": "steel", "rod_bhn": 800},
])
def test_outside_valid_range(change):
    inputs = {"material": "tungsten", "working_length": 700, "diameter": 25, "rod_density": 17500,
              "velocity": 1600, "target_bhn": 260, "obliquity": 0}
    inputs.update(change)
    with pytest.raises(ValueError):
        perforation_limit(**inputs)

def test_min_velocity_still_works():
    v = min_velocity("tungsten", 17500, 260)
    assert perforation_limit("tungsten", 700, 25, 17500, v, 260) > 0
