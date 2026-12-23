import random

import pytest

from armoursim import damage, rays
from armoursim.designer import design_ammo, full_design, steel_penetration
from armoursim.damage import plate_layers
from armoursim.heat import make_jet
from armoursim.make_game_tanks import game_data, game_files
from armoursim.simulator import make_ammo, make_plate, make_rod, make_warhead, simulate
from armoursim.tanks import build_tank, build_test_stand, human, is_crossed, is_stuck, steel_weight, tanks, tanks_file

built = {name: build_tank(name) for name in tanks}
ammo = {s["name"]: design_ammo(full_design(s)) for s in tanks_file["shells"]}

def shoot(tank, shell, o, d, count=40, range_m=100):
    return [damage.shoot_tank(ammo[shell], built[tank], o, d, range_m, random.Random(i)) for i in range(count)]

def share(results, key):
    return sum(1 for r in results if r[key]) / len(results)

@pytest.mark.parametrize("name", tanks)
def test_tank_is_complete(name):
    tank = built[name]
    kinds = [part["kind"] for part in tank["parts"]]
    for kind in ["engine", "gears", "fuel", "ammo", "electronics", "gun", "track", "wheel"]:
        assert kind in kinds
    assert len(tank["crew"]) >= 2
    assert any("river" in person["role"] for person in tank["crew"])
    # normal tanks are between a fifth and three quarters armour
    assert 0.2 < steel_weight(tank) / tanks[name]["weight_t"] < 0.72

@pytest.mark.parametrize("name", tanks)
def test_everything_is_inside(name):
    tank = built[name]
    for person in tank["crew"]:
        assert not is_stuck(tank, person), person["role"]
    for part in tank["parts"]:
        if part["outside"] or part["kind"] == "gun":
            continue
        c = part["center"]
        # there has to be armour on every side
        for d in [[1, 0, 0], [-1, 0, 0], [0, 1, 0], [0, -1, 0], [0, 0, 1], [0, 0, -1]]:
            assert any(f[2] == "plate" for f in rays.trace(tank, c, d)), part["name"]
        for x in [-0.45, 0.45]:
            for z in [-0.45, 0.45]:
                corner = [c[0] + part["size"][0] * x, c[1], c[2] + part["size"][2] * z]
                assert not is_crossed(tank, c, corner), part["name"]

def test_no_holes_in_the_armour():
    # shots at the middle of every tank have to meet armour
    rng = random.Random(1)
    for name, tank in built.items():
        for person in tank["crew"]:
            target = person["center"]
            d = rays.normalized([rng.gauss(0, 1), rng.gauss(0, 0.3), rng.gauss(0, 1)])
            found = rays.trace(tank, rays.add(target, d, -12000), d)
            before = [f for f in found if f[0] < 12000 and f[2] == "plate"]
            assert before, f"{name} {person['role']}"

def test_organs_are_inside_the_body():
    for pose in ["standing", "sitting"]:
        person = build_test_stand(pose)["crew"][0]
        body = [s for s in person["shapes"] if not s["organ"]]
        assert len(person["shapes"]) - len(body) >= 20
        for organ in person["shapes"]:
            if not organ["organ"]:
                continue
            middle = organ["center"] if organ["type"] == "round" else [(a + b) / 2 for a, b in zip(organ["a"], organ["b"])]
            inside = False
            for shape in body:
                hit = rays.hit_shape(shape, middle, [0.0, 0.0, 1.0])
                inside = inside or (hit is not None and hit[0] <= 0 <= hit[1])
            assert inside, organ["name"]

def test_shapes():
    assert rays.hit_box([0, 0, 0], [2, 2, 2], [-5, 0, 0], [1, 0, 0]) == [4, 6]
    assert rays.hit_box([0, 0, 0], [2, 2, 2], [-5, 3, 0], [1, 0, 0]) is None
    assert rays.hit_ball([0, 0, 0], 1, [-5, 0, 0], [1, 0, 0]) == [4, 6]
    assert rays.hit_tube([0, 0, -1], [0, 0, 1], 1, [-5, 0, 0], [1, 0, 0]) == pytest.approx([4, 6])
    assert rays.hit_tube([0, 0, -1], [0, 0, 1], 1, [0, 0, -5], [0, 0, 1]) == pytest.approx([4, 6])
    egg = {"type": "round", "center": [0, 0, 0], "size": [2, 1, 1], "tilt": 90.0}
    assert rays.hit_shape(egg, [0, -5, 0], [0, 1, 0]) == pytest.approx([3, 7])

def test_fragments():
    # usual test fragments: 1.1 g against 6.35 mm and 13.4 g against 12.7 mm
    assert damage.fragment_depth(0.0011, 950) == pytest.approx(6.35, rel=0.15)
    assert damage.fragment_depth(0.0134, 850) == pytest.approx(12.7, rel=0.15)
    # heavy and fast ones go further in the body, slow ones don't get in
    person = build_test_stand("standing")["crew"][0]
    o = [1000.0, person["center"][1] + 385, 0.0]
    hurt = [{}, {}, {}]
    left = [damage.wound(person, hurt[i], m, v, o, [-1.0, 0.0, 0.0], 0.0) for i, (m, v) in enumerate([(0.001, 60), (0.001, 130), (0.05, 1500)])]
    assert hurt[0] == {}
    assert 0 < len(hurt[1]) < len(hurt[2])
    assert left[1] == 0 and left[2] > 0

def test_known_fights():
    front = [-1.0, 0.0, 0.0]
    side = [0.0, 0.0, 1.0]
    # the Sherman could not get through the front of a Tiger from far away, but the Tiger could
    assert share(shoot("tiger1", "75 mm APC (Sherman)", [9000, 1400, 300], front, range_m=1000), "perforated") < 0.1
    assert share(shoot("sherman", "88 mm APC (Tiger I)", [9000, 1500, 300], front, range_m=1000), "perforated") > 0.8
    # the T-34 had to get to the side
    assert share(shoot("tiger1", "76 mm AP (T-34)", [0, 1400, -9000], side), "perforated") > 0.8
    # old HEAT against new composite armour
    assert share(shoot("m1a2", "RPG-7 HEAT", [9000, 2000, 800], front), "perforated") == 0
    assert share(shoot("t55", "105 mm HEAT", [9000, 1100, 300], front), "perforated") > 0.9

def test_ammo_doors():
    # ammo behind doors burns without killing the crew
    results = shoot("m1a2", "RPG-7 HEAT", [-9000, 2050, 300], [1.0, 0.0, 0.0])
    assert share(results, "ammo_burned") > 0.5
    assert share(results, "exploded") == 0
    results = shoot("t72", "105 mm HEAT", [250, 650, -9000], [0.0, 0.0, 1.0])
    assert share(results, "exploded") > 0.5

def test_thicker_plate_protects_more():
    hurt = []
    for mm in [10.0, 100.0, 300.0]:
        tank = build_test_stand("standing", mm)
        results = [damage.shoot_tank(ammo["75 mm APC (Sherman)"], tank, [5000, 1300, 350], [-1.0, 0.0, 0.0], 0, random.Random(i)) for i in range(20)]
        hurt.append(sum(r["perforated"] for r in results))
    assert hurt[0] == 20 and hurt[2] == 0

def test_shells_are_believable():
    known = {"75 mm APC (Sherman)": 105, "88 mm APC (Tiger I)": 165, "RPG-7 HEAT": 400, "57 mm 6-pounder AP": 50,
             "115 mm steel rod (T-62)": 270, "120 mm uranium rod": 680}
    for name, mm in known.items():
        assert steel_penetration(ammo[name]) == pytest.approx(mm, rel=0.2)

# --- firing at the same tank again ---

def test_same_hole_again():
    # 45 mm shells don't get through the front of a Tiger, but they dig deeper at the same place
    shot = [ammo["45 mm AP"], built["tiger1"], [9000, 1500, 300], [-1.0, 0.0, 0.0], 100]
    rng = random.Random(3)
    first = damage.shoot_tank(*shot, rng)
    assert not first["perforated"] and first["holes"]
    result = first
    shares = []
    for i in range(12):
        result = damage.shoot_tank(*shot, rng, damage.tank_state(result))
        shares.append(result["holes"][-1]["share"])
        if result["perforated"]:
            break
    assert result["perforated"] and shares == sorted(shares)
    # somewhere else the armour is still as good as before
    shot[2] = [9000, 1500, 700]
    assert damage.shoot_tank(*shot, rng, damage.tank_state(result))["worth_mm"] == pytest.approx(damage.shoot_tank(*shot, rng)["worth_mm"])

def test_damage_adds_up():
    rng = random.Random(5)
    before = None
    for i in range(6):
        o = [rng.uniform(-1500, 1500), rng.uniform(900, 1900), -9000]
        result = damage.shoot_tank(ammo["75 mm APC (Sherman)"], built["pz4"], o, [0.0, 0.0, 1.0], 100, rng, before)
        if before:
            assert all(new >= old for new, old in zip(result["parts"] + result["crew"], before["parts"] + before["crew"]))
            assert all(set(old) <= set(new) for new, old in zip(result["hurt"], before["hurt"]))
            assert len(result["holes"]) >= len(before["holes"])
        saved = damage.tank_state(result)
        before = saved
    # the next shot doesn't change the saved one
    copy = str(before)
    damage.shoot_tank(ammo["75 mm APC (Sherman)"], built["pz4"], [0, 1000, -9000], [0.0, 0.0, 1.0], 100, rng, before)
    assert str(before) == copy

def test_extinguishers_work_once():
    tank = built["m1a2"]
    count = sum(part["kind"] == "safety" for part in tank["parts"])
    assert count > 0
    result = damage.new_result(tank)
    result["fire"] = True
    damage.judge(tank, result, random.Random(1))
    assert len(result["used"]) == count
    result = damage.new_result(tank, damage.tank_state(result) | {"fire": False})
    result["fire"] = True
    damage.judge(tank, result, random.Random(1), {"fire": False})
    assert result["fire"] and not result["fire_out"]

def test_how_much_is_covered():
    assert damage.covered(0, 40, 40) == 1
    assert damage.covered(80, 40, 40) == 0
    assert damage.covered(0, 40, 20) == pytest.approx(0.25)
    assert damage.covered(0, 5, 10) == 1
    assert 0.3 < damage.covered(40, 40, 40) < 0.45

def test_missing_the_tank():
    r = damage.shoot_tank(ammo["45 mm AP"], built["t26"], [9000, 9000, 0], [-1.0, 0.0, 0.0], 0, random.Random(1))
    assert r["missed"] and damage.verdict(built["t26"], r) == "Missed"

def test_game_files_are_up_to_date():
    for name, text in game_files().items():
        assert (game_data / name).read_text() == text, "run python -m armoursim.make_game_tanks"

# known composite armour is shot through layer by layer, and that should agree with the published strength
def test_layered_armour():
    class Average(random.Random):
        def gauss(self, a, b):
            return a
    for name in ["t64", "t72", "t80"]:
        plate = [p for p in build_tank(name)["plates"] if p["layers"]][0]
        assert abs(sum(row[1] for row in plate["layers"]) - plate["mm"]) < 0.01
        layers = plate_layers(plate, [-1.0, 0.0, 0.0], 260.0)
        assert [layer["thickness_mm"] for layer in layers] == [row[1] for row in plate["layers"]]
        assert plate_layers(plate, [1.0, 0.0, 0.0], 260.0)[0]["thickness_mm"] == layers[-1]["thickness_mm"]

        def gets_through(size, wall, kind):
            if kind == "rod":
                ammo = make_ammo(1500, 120, 4.0, make_rod(size, 24))
            else:
                ammo = make_ammo(1000, 120, 10.0, make_warhead(make_jet(859.05 * size / 500, 114.1 * size / 500), 400))
            return simulate(ammo, wall, rng=Average(1))["perforated"]
        # t64: 330 and 450, t72: 360 to 400 and 490, nothing good was found for the t80
        for kind, published in {"t64": [("rod", 330), ("heat", 450)], "t72": [("rod", 360), ("heat", 490)], "t80": []}[name]:
            # the smallest shot that gets through, and then how much plain steel it gets through
            size = next(s for s in range(100, 2000, 5) if gets_through(s, layers, kind))
            steel = 50
            while True:
                wall = make_plate(steel)
                wall["angle"] = 0.0
                if not gets_through(size, [wall], kind):
                    break
                steel += 5
            print(name, kind, steel, published)
            assert abs(steel - published) < 0.15 * published
