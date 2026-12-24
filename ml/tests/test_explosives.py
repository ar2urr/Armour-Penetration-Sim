# the real rounds from the csv files, and everything that explodes
import csv
import json
import math
import random

import pytest

from compare import almost_same

from armoursim import blast, damage
from armoursim.designer import design_ammo, design_problems, full_design
from armoursim.fillers import fillers, filling_temperature, game_data, hit_hardness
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
    hits = [r for r in shoot(ammo, "sherman", [0, 0, 1]) if r["burst"]]
    assert hits and all(not r["burst"]["inside"] and r["burst"]["why"] == "impact" for r in hits)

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

# the same weight of a stronger filling makes a bigger explosion
def test_strength_order_for_the_same_mass():
    kg = 0.2
    order = ["ammonium_nitrate", "tnt", "composition_b", "rdx", "hmx"]
    last = 0
    for name in order:
        ammo = make("de_88_kwk36_pzgr39", filler=name, filler_kg=kg, waxed=True)
        assert ammo["burst"]["tnt_kg"] == pytest.approx(kg * fillers[name]["tnt"])
        assert ammo["burst"]["tnt_kg"] > last
        last = ammo["burst"]["tnt_kg"]
    weak = make("de_88_kwk36_pzgr39", filler="tnt", filler_kg=kg, waxed=True)["burst"]["tnt_kg"]
    strong = make("de_88_kwk36_pzgr39", filler="rdx", filler_kg=kg, waxed=True)["burst"]["tnt_kg"]
    assert blast.blast_depth(strong) > blast.blast_depth(weak)
    assert blast.shock_pressure(strong, 1000) > blast.shock_pressure(weak, 1000)
    assert blast.blast_wound(strong, 800) >= blast.blast_wound(weak, 800)

# a gentle hit does not set off what a violent one does, and a sensitive filling needs less
def test_impact_depends_on_the_hit_and_the_filling():
    petn = make("de_88_kwk36_pzgr39", filler="petn", waxed=False, velocity=280)
    tnt = make("de_88_kwk36_pzgr39", filler="tnt", waxed=False, velocity=280)
    gentle_petn = shoot(petn, "sherman", [0, 0, 1], 8)
    gentle_tnt = shoot(tnt, "sherman", [0, 0, 1], 8)
    assert not any(r["burst"] and r["burst"].get("why") == "impact" for r in gentle_petn)
    assert not any(r["burst"] and r["burst"].get("why") == "impact" for r in gentle_tnt)
    hard_petn = shoot(make("de_88_kwk36_pzgr39", filler="petn", waxed=False), "sherman", [0, 0, 1], 8)
    hard_tnt = shoot(make("de_88_kwk36_pzgr39", filler="tnt", waxed=False), "sherman", [0, 0, 1], 8)
    assert any(r["burst"] and r["burst"]["why"] == "impact" and not r["burst"]["inside"] for r in hard_petn)
    assert not any(r["burst"] and r["burst"].get("why") == "impact" for r in hard_tnt)
    # wax still keeps a sensitive real filling from going off on the armour
    waxed = shoot(make("de_88_kwk36_pzgr39"), "sherman", [0, 0, 1], 8)
    assert not any(r["burst"] and r["burst"].get("why") == "impact" for r in waxed)
    assert fillers["petn"]["impact_speed"] < fillers["tnt"]["impact_speed"] < fillers["explosive_d"]["impact_speed"]
    assert hit_hardness(800, 80, 88) > hit_hardness(400, 80, 88)
    assert hit_hardness(800, 80, 88) > hit_hardness(800, 10, 88)

# the filling has its own temperature, and goes off when that reaches the published figure
def test_temperature_threshold():
    assert filling_temperature(300) < fillers["edna"]["explosion_c"]
    assert filling_temperature(1000) >= fillers["edna"]["explosion_c"]
    assert filling_temperature(1000) < fillers["tnt"]["explosion_c"]
    assert filling_temperature(1000) < fillers["amatol"]["explosion_c"]
    cool = shoot(make("de_88_kwk36_pzgr39", filler="ednatol_55_45", waxed=False, velocity=500), "sherman", [0, 0, 1], 8)
    assert not any(r["burst"] and r["burst"].get("why") == "heat" for r in cool)
    hot = shoot(make("de_88_kwk36_pzgr39", filler="ednatol_55_45", waxed=False, velocity=920), "sherman", [0, 0, 1], 8)
    assert any(r["burst"] and r["burst"]["why"] == "heat" and not r["burst"]["inside"] for r in hot)
    # heat alone does not set ammonium nitrate off
    assert fillers["ammonium_nitrate"]["no_heat"] and fillers["ammonium_nitrate"]["explosion_c"] is None
    an = shoot(make("de_88_kwk36_pzgr39", filler="ammonium_nitrate", waxed=False, velocity=920), "sherman", [0, 0, 1], 8)
    assert not any(r["burst"] and r["burst"].get("why") == "heat" for r in an)

# missing figures are filled in and marked, never shown as published
def test_fallback_for_missing_data():
    assert "impact" in fillers["picric_acid"]["guessed"]
    assert "temperature" in fillers["picric_acid"]["guessed"]
    assert fillers["picric_acid"]["explosion_c"] == 475
    assert "impact" not in fillers["tnt"]["guessed"]
    assert "temperature" not in fillers["tnt"]["guessed"]
    assert fillers["tnt"]["explosion_c"] == 475
    assert fillers["petn"]["impact"] == 43
    # a real round whose filling has no figures still uses the fallback and can be fired
    ammo = make("uk_40_2pdr_ap_shell")
    assert ammo["burst"]["explosion_c"] == 475

# real fuzed AP shells keep their filling through the armour and burst inside
def test_real_fuzed_ap_still_bursts_inside():
    for name in ["de_88_kwk36_pzgr39", "us_75_m3_m61", "su_76_zis3_br350a", "uk_40_2pdr_ap_shell"]:
        ammo = make(name)
        hits = [r for r in shoot(ammo, "sherman", [0, 0, 1], 12) if r["perforated"]]
        assert hits, name
        assert all(r["burst"] and r["burst"]["inside"] and r["burst"]["why"] == "fuze" for r in hits), name
    assert make("de_88_kwk36_pzgr39")["burst"]["waxed"]

# a fire heats stored ammo until TNT's published temperature
def test_fire_heats_stored_ammo():
    from armoursim.fillers import heat_ammo, stored_c
    ammo_c = 20.0
    for i in range(8):
        ammo_c = heat_ammo(ammo_c)
    assert ammo_c >= stored_c
    ammo = make("de_88_kwk36_pzgr39", filler_kg=0)
    tank = built["sherman"]
    d = damage.normalized([0, 0, 1])
    o = damage.add(tank["crew"][0]["center"], d, -9000)
    before = damage.tank_state(damage.shoot_tank(ammo, tank, o, d, 300, random.Random(1)))
    before["fire"] = True
    before["ammo_c"] = 470.0
    last = damage.shoot_tank(ammo, tank, o, d, 300, random.Random(2), before)
    assert last["ammo_c"] >= stored_c and last["exploded"]
