# the real rounds from the csv files, and everything that explodes
import csv
import json
import math
import random

import pytest

from compare import almost_same

from armoursim import blast, damage
from armoursim.designer import design_ammo, design_problems, full_design
from armoursim.fillers import fillers, game_data
from armoursim.make_game_rounds import game_text, game_value, read_rounds
from armoursim.tanks import build_tank

rounds = {shell["id"]: shell for shell in read_rounds()}
built = {name: build_tank(name) for name in ["t34", "t26", "t72", "tiger1", "sherman"]}

def make(name, **changes):
    return design_ammo(full_design({**rounds[name], **changes}))

# fire at everyone in the tank from one direction
def shoot(ammo, tank, d, count=30):
    crew = built[tank]["crew"]
    results = []
    for i in range(count):
        d = damage.normalized(d)
        o = damage.add(crew[i % len(crew)]["center"], d, -9000)
        results.append(damage.shoot_tank(ammo, built[tank], o, d, 300, random.Random(i)))
    return results

def test_game_file_is_up_to_date():
    saved = json.loads((game_data / "rounds.json").read_text(encoding="utf-8"))
    assert almost_same(saved, json.loads(game_text())), "run python -m armoursim.make_game_rounds"

def test_every_row_is_in_the_game():
    with open(game_data / "rounds.csv", encoding="utf-8-sig") as f:
        assert {row["ammo_id"] for row in csv.DictReader(f)} == set(rounds)
    with open(game_data / "fillers.csv", encoding="utf-8-sig") as f:
        assert {row["explosive_id"] for row in csv.DictReader(f)} == set(fillers)
    assert len({shell["name"] for shell in rounds.values()}) == len(rounds)

def test_rounds_are_possible():
    for shell in rounds.values():
        assert not design_problems(full_design(shell)), shell["name"]
        assert "filler_kg" in shell or shell["type"] not in ["HE", "HESH"]

# the free values are chosen so that the published penetration comes out
def test_published_penetration():
    ratios = []
    for shell in rounds.values():
        ammo = design_ammo(full_design(shell))
        ratios += [game_value(ammo, metres, angle) / mm for metres, mm, angle in shell["published"]]
    assert len(ratios) > 250
    assert sum(abs(r - 1) < 0.1 for r in ratios) > 0.85 * len(ratios)
    assert all(0.65 < r < 1.45 for r in ratios)

def test_blast_formulas():
    # 1 kg of TNT at 1 m gives about 1 MPa
    assert blast.shock_pressure(1, 1000) == pytest.approx(1054, abs=1)
    # twice as far with 8 times more explosive is the same
    assert blast.shock_pressure(8, 2000) == pytest.approx(blast.shock_pressure(1, 1000))
    # pieces of a 155 mm shell: usually about 1000 m/s and about 2000 of them
    burst = make("us_155_t7_m107")["burst"]
    assert 850 < blast.piece_speed(burst) < 1250
    assert 1500 < burst["case_kg"] / blast.piece_mass(burst, 155) < 2800
    # a small charge in a thick AP shell makes slow and heavy ones
    small = make("de_88_kwk36_pzgr39")["burst"]
    assert blast.piece_speed(small) < 250
    assert blast.piece_mass(small, 88) > blast.piece_mass(burst, 155)

def test_filled_shell_explodes_inside():
    for r in shoot(make("de_88_kwk36_pzgr39"), "sherman", [0, 0, 1]):
        if r["perforated"]:
            assert r["burst"] and r["burst"]["inside"]
    empty = shoot(make("de_88_kwk36_pzgr39", filler_kg=0), "sherman", [0, 0, 1])
    assert not any(r["burst"] for r in empty)

def test_sensitive_filling_goes_off_too_early():
    ammo = make("de_88_kwk36_pzgr39", filler="petn", waxed=False)
    assert ammo["burst"]["early"]
    assert not any(r["burst"]["inside"] for r in shoot(ammo, "sherman", [0, 0, 1]) if r["burst"])

def test_he_needs_thin_armour():
    he = make("su_76_zis3_of350")
    results = shoot(he, "t26", [0, 0, 1])
    assert all(r["perforated"] for r in results if "Turret" in r["plate"])
    # the wheels are in front of the lower side, so it explodes too early there
    assert not any(r["perforated"] for r in results if "low" in r["plate"])
    assert not any(r["perforated"] for r in shoot(he, "tiger1", [0, 0, 1]))
    # a big one breaks the track
    assert not any(r["can_move"] for r in shoot(make("su_122_a19_of471"), "t34", [0, 0, 1]))

def test_hesh_needs_one_solid_plate():
    hesh = make("uk_105_l35")
    assert any(r["spalled"] for r in shoot(hesh, "tiger1", [0, 0, 1]))
    assert not any(r["spalled"] or r["perforated"] for r in shoot(hesh, "t72", [-1, 0, 0]))

def test_more_explosive_is_worse():
    last = 0
    for kg in [0.05, 0.2, 1, 4]:
        assert blast.blast_wound(kg, 800) >= last
        last = blast.blast_wound(kg, 800)
    assert last == 3 and math.isclose(blast.blast_depth(8), 44)
