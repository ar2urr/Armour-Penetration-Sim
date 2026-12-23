import math
import random

import pytest

from armoursim import drag_decay_per_m, perforation_limit
from armoursim.aftermath import debris, fragment_energy, residual_velocity
from armoursim.flight import drag_coefficient, impact_at, impact_obliquity
from armoursim.heat import BRL_PRECISION, heat_penetration
from armoursim.rod_erosion import erode, resistance_for_depth

# distance and depth in cm, read off figure 1 of DTIC ADA106198
@pytest.mark.parametrize("distance_cm, depth_cm", [(10, 27), (26, 41), (51, 48), (76, 48), (109, 44), (135, 39.5)])
def test_heat_matches_the_measurements(distance_cm, depth_cm):
    assert heat_penetration(BRL_PRECISION, distance_cm * 10) / 10 == pytest.approx(depth_cm, rel=0.10)

def test_heat_has_no_jumps():
    depths = [heat_penetration(BRL_PRECISION, z) for z in range(3000)]
    assert depths[0] == 0
    for i in range(1, len(depths)):
        assert abs(depths[i] - depths[i-1]) < 5

def test_drag_of_the_m79():
    # the handbook has K_D = 0.229 at 2600 ft/s with form factor 1.05, and Cd = 8/pi * K_D
    assert 1.05 * drag_coefficient(792.5 / 340.3) == pytest.approx(0.229 * 8 / math.pi, rel=0.04)

def test_flight_without_air_is_a_parabola():
    hit = impact_at(800, 2000, 88, 10.2, air_density=0.0)
    assert hit["velocity"] == pytest.approx(800, abs=1e-3)
    assert hit["fall_angle_deg"] == pytest.approx(hit["elevation_deg"], abs=1e-3)
    assert math.sin(math.radians(2 * hit["elevation_deg"])) == pytest.approx(9.80665 * 2000 / 800**2, rel=1e-3)

def test_flight_agrees_with_the_88mm_table():
    # one form factor has to work for all ranges
    k = drag_decay_per_m(0.339, 88, 10.2)
    for r in [500, 1000, 2000, 3000]:
        assert impact_at(780, r, 88, 10.2, 0.56)["velocity"] == pytest.approx(780 * math.exp(-k * r), rel=0.02)

def test_obliquity():
    assert impact_obliquity(60) == pytest.approx(60)
    assert impact_obliquity(0, 30) == pytest.approx(30)
    # a falling shell hits a sloped plate more directly
    assert impact_obliquity(60, 0, 5) == pytest.approx(55)
    assert impact_obliquity(45, 45) == pytest.approx(60)

@pytest.mark.parametrize("length, velocity", [(300, 1400), (600, 1600), (750, 1800)])
def test_rod_erosion_agrees_with_lanz_odermatt(length, velocity):
    limit = perforation_limit("tungsten", length, 25, 17500, velocity, 260)
    resistance = resistance_for_depth(limit, length, velocity)
    assert erode(length, velocity, resistance)[-1]["depth_mm"] == pytest.approx(limit, rel=0.01)
    # usually 4-5 GPa for armour steel
    assert 3.5e9 < resistance < 6.5e9

def test_rod_gets_shorter_and_slower():
    path = erode(600, 1600, 4.8e9, thickness_mm=300)
    assert path[-1]["depth_mm"] == pytest.approx(300)
    for i in range(1, len(path)):
        assert path[i]["length_mm"] < path[i-1]["length_mm"]
        assert path[i]["velocity"] <= path[i-1]["velocity"]

def test_residual_velocity():
    assert residual_velocity(700, 700) == 0
    assert residual_velocity(1000, 600) == pytest.approx(800)
    assert residual_velocity(1000, 600, 2, 2) == pytest.approx(400)

def test_debris_energy_and_speed():
    for seed in range(20):
        fragments = debris(random.Random(seed), 88, 100, 500, 2e5)
        assert len(fragments) > 0
        assert sum(fragment_energy(f) for f in fragments) <= 2e5 * (1 + 1e-9)
        assert max(f["velocity"] for f in fragments) <= 500
    assert debris(random.Random(0), 88, 100, 0, 1e5) == []
