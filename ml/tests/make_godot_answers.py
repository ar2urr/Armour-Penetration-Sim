# save answers from the python code so the godot tests can check they get the same
# run from ml/ with: python -m tests.make_godot_answers   (run it again after calibrate.py)
import json
import random
from pathlib import Path

from armoursim import (
    get_shell, make_ammo, make_jet, make_layer, make_plate, make_rod, make_special, make_warhead, materials, simulate,
)
from armoursim import damage, designer, shapes
from armoursim.ap_limit import extrapolated, model, penetration, penetration_interval, perforation_probability, shatter_probability, v50
from armoursim.flight import impact_at, impact_obliquity
from armoursim.full_calibre import ricochet_probability
from armoursim.heat import BRL_PRECISION, heat_penetration
from armoursim.long_rod import min_velocity, perforation_limit, working_length
from armoursim.rod_erosion import erode
from armoursim.make_game_rounds import read_rounds, simple_shells
from armoursim.tanks import build_tank, tanks_file

simple = simple_shells(tanks_file["shells"])

answers_path = Path(__file__).resolve().parents[2] / "game/tests/python_answers.json"

# python and godot have different random numbers, so write down every number that was used
# and the godot test plays them back in the same order
class RecordingRng:
    def __init__(self, seed):
        self.rng = random.Random(seed)
        self.numbers = []

    def save(self, number):
        self.numbers.append(number)
        return number

    def random(self):
        return self.save(self.rng.random())

    def gauss(self, mean, sd):
        return self.save(self.rng.gauss(mean, sd))

    def uniform(self, low, high):
        return self.save(self.rng.uniform(low, high))

def shell_answers():
    answers = []
    for name in model["shells"]:
        shell = get_shell(name)
        for angle in [0, 20, 45, 65, 80]:
            for td in [0.4, 0.9, 1.6, 3]:
                for bhn, cast in [(260, False), (350, True), (450, False)]:
                    t = td * shell["diameter_mm"]
                    answers.append({
                        "inputs": [name, t, angle, bhn, cast],
                        "v50": v50(shell, t, angle, bhn, cast, 0.5),
                        "shatter": shatter_probability(shell, 800, t, angle, bhn),
                        "chance": perforation_probability(shell, 800, t, angle, bhn, cast),
                        "extrapolated": extrapolated(shell, t, angle, bhn),
                    })
    return answers

def function_answers():
    shell = get_shell("M62")
    answers = {"penetration": penetration(shell, 800, 30), "interval": penetration_interval(shell, 800, 30)}
    answers["flight"] = [impact_at(800, r, 88, 10.2, 0.56) for r in [0, 100, 1500, 3000]]
    answers["obliquity"] = [impact_obliquity(s, a, 1) for s in [0, 40, 70] for a in [0, 30, 100]]
    answers["heat"] = [heat_penetration(BRL_PRECISION, z) for z in range(0, 3000, 50)]
    answers["ricochet"] = [ricochet_probability(a) for a in range(0, 90, 5)]
    answers["rods"] = []
    for material in ["tungsten", "du", "steel"]:
        answers["rods"].append(min_velocity(material, 17500, 260, 500))
        for angle in [0, 60, 75]:
            answers["rods"].append(perforation_limit(material, 600, 25, 17500, 1600, 300, angle, rod_bhn=500))
    answers["working_length"] = working_length(500, 25, 60, 10)
    path = erode(600, 1600, 4.8e9, thickness_mm=300)
    answers["erosion"] = [path[50], path[-1]]
    return answers

# every ready made shell against every ready made armour, and each shell changed into the other types
def design_answers():
    answers = []
    for name in designer.designs["shells"]:
        for type in ["AP", "APC", "HVAP", "rod", "heat"]:
            shell = {**designer.full_design(designer.designs["shells"][name]), "type": type}
            ammo = designer.design_ammo(shell)
            answers.append({
                "shell": shell,
                "masses": list(designer.shell_masses(shell)),
                "problems": designer.design_problems(shell),
                "warnings": designer.design_warnings(shell),
                "speed": designer.normal_speed(shell),
                "ammo": ammo,
                "steel": designer.steel_penetration(ammo, 1000),
            })
    armours = []
    for armour in designer.designs["armours"].values():
        armours.append({"armour": armour, "layers": designer.design_layers(armour), "weight": designer.armour_weight(armour)})
    return {"shells": answers, "armours": armours}

# ready made drawings, fired from different directions
def drawing_answers():
    shells = []
    shots = []
    for drawing in shapes.drawings["shells"].values():
        info = shapes.inspect_shell(drawing)
        ammo = shapes.drawn_ammo(drawing, info)
        shells.append({"drawing": drawing, "info": info, "ammo": ammo})
        for armour in shapes.drawings["armours"].values():
            for up, side in [(0, 0), (-10, 35), (25, 0)]:
                layers = shapes.drawn_layers(armour, [0, armour["aim_y"]], up, side)
                rng = RecordingRng(5)
                result = simulate(ammo, layers, 300, rng=rng)
                shots.append({"armour": armour, "up": up, "side": side, "ammo": ammo, "layers": layers,
                              "numbers": rng.numbers, "result": result})
    return {"shells": shells, "shots": shots}

# plays the same numbers again
class PlaybackRng(RecordingRng):
    def __init__(self, numbers):
        self.left = list(numbers)

    def random(self, *_):
        return self.left.pop(0) if self.left else 0.0

    gauss = random
    uniform = random

def what_was_hit(result):
    return [result["parts"], [sorted(hurt) for hurt in result["hurt"]], result["perforated"]]

# the file only keeps 10 digits of every number
def shorter(answers):
    return json.loads(json.dumps(answers), parse_float=lambda x: float(f"{float(x):.10g}"))

# would the result change if the shot was moved by a tiny bit, or just because of the digits that are not saved
def is_close_call(ammo, tank, o, d, numbers, result, before=None):
    ammo, o, d, numbers = shorter([ammo, o, d, numbers])
    for shift in [[0.0, 0.0, 0.0], [0.02, 0.01, -0.02], [-0.02, 0.02, 0.01], [0.01, -0.02, 0.02], [-0.01, -0.02, -0.02]]:
        try:
            other = damage.shoot_tank(ammo, tank, damage.add(o, shift), d, 200, PlaybackRng(numbers), before)
        except ValueError:
            # it went another way, so the saved numbers don't fit any more
            return True
        if what_was_hit(other) != what_was_hit(result):
            return True
    return False

# shots at the crew of some tanks from everywhere, with every shell
def tank_answers():
    answers = []
    rng = random.Random(8)
    names = ["mark_iv", "renault_ft", "a7v", "stug3", "tiger1", "t34", "m3_lee", "t55", "strv103", "t72", "m1a2", "merkava4", "t14"]
    built = {name: build_tank(name) for name in names}
    shots = [[names[i % len(names)], design, False] for i, design in enumerate(simple * 2)]
    # and at armour made of layers, from the front
    built.update({name: build_tank(name) for name in ["t64", "t80"]})
    modern = [design for design in simple if design["type"] in ["rod", "heat"] or design["calibre_mm"] > 85]
    shots += [[name, design, True] for name in ["t64", "t72", "t80"] for design in modern]
    for i, (name, design, front) in enumerate(shots):
        tank = built[name]
        ammo = designer.design_ammo(designer.full_design(design))
        target = rng.choice(tank["crew"])["center"]
        d = damage.normalized([rng.gauss(0, 1), rng.gauss(0, 0.2), rng.gauss(0, 1)])
        if front:
            points = [p for p in tank["plates"] if p["layers"]][0]["points"]
            target = [sum(p[j] for p in points) / len(points) + 7 for j in range(3)]
            d = damage.normalized([-1, rng.uniform(-0.1, 0), rng.uniform(-0.3, 0.3)])
        o = [round(v, 1) for v in damage.add(target, d, -9000)]
        shot_rng = RecordingRng(i)
        result = damage.shoot_tank(ammo, tank, o, d, 200, shot_rng)
        # godot rounds differently, so these can't be compared
        if is_close_call(ammo, tank, o, d, shot_rng.numbers, result):
            continue
        result["hurt"] = [sorted(hurt) for hurt in result["hurt"]]
        # the lines are only for the picture, a few are enough to compare
        result["fragments"] = result["fragments"][:5]
        answers.append({"tank": name, "ammo": ammo, "o": o, "d": d, "numbers": shot_rng.numbers, "result": result,
                        "verdict": damage.verdict(tank, {**result, "hurt": []})})
    return answers + second_answers(built)

# the real rounds, to check that godot makes the same ammo out of them
def round_answers():
    answers = []
    for shell in read_rounds():
        ammo = designer.design_ammo(designer.full_design(shell))
        answers.append({"name": shell["name"], "ammo": ammo, "steel": designer.steel_penetration(ammo, 1000)})
    return answers

# shots with everything that explodes
def explosive_answers():
    answers = []
    rng = random.Random(21)
    names = ["t34", "tiger1", "renault_ft", "t72", "stug3", "mark_iv", "m3_lee", "t55"]
    built = {name: build_tank(name) for name in names}
    rounds = [shell for shell in read_rounds() if "filler_kg" in shell]
    sensitive = [{**shell, "filler": "petn", "waxed": False} for shell in rounds[:3]]
    for i, shell in enumerate(rounds * 2 + sensitive):
        tank = built[names[i % len(names)]]
        ammo = designer.design_ammo(designer.full_design(shell))
        d = damage.normalized([rng.gauss(0, 1), rng.gauss(0, 0.2), rng.gauss(0, 1)])
        o = [round(v, 1) for v in damage.add(rng.choice(tank["crew"])["center"], d, -9000)]
        shot_rng = RecordingRng(1000 + i)
        result = damage.shoot_tank(ammo, tank, o, d, 200, shot_rng)
        if is_close_call(ammo, tank, o, d, shot_rng.numbers, result):
            continue
        answers.append({"tank": tank["id"], "ammo": ammo, "o": o, "d": d, "numbers": shot_rng.numbers, "verdict": damage.verdict(tank, result),
                        "last": result["fragments"][-1] if result["fragments"] else None,
                        "result": {**result, "hurt": [sorted(hurt) for hurt in result["hurt"]], "fragments": result["fragments"][:5]}})
    return answers

# more shots at tanks that were already hit, close to the first hole
def second_answers(built):
    answers = []
    rng = random.Random(12)
    shells = [design for design in simple if design["calibre_mm"] > 50]
    for i in range(45):
        name = rng.choice(["tiger1", "t34", "t55", "t72", "m1a2", "t64", "stug3"])
        tank = built[name]
        ammo = designer.design_ammo(designer.full_design(rng.choice(shells)))
        d = damage.normalized([rng.gauss(0, 1), rng.gauss(0, 0.2), rng.gauss(0, 1)])
        o = [round(v, 1) for v in damage.add(rng.choice(tank["crew"])["center"], d, -9000)]
        before = None
        for k in range(3):
            shot_rng = RecordingRng(100 * i + k)
            result = damage.shoot_tank(ammo, tank, o, d, 200, shot_rng, before)
            if k > 0 and not is_close_call(ammo, tank, o, d, shot_rng.numbers, result, before):
                answers.append({"tank": name, "ammo": ammo, "o": o, "d": d, "numbers": shot_rng.numbers,
                                "before": {**before, "hurt": [sorted(hurt) for hurt in before["hurt"]]},
                                "result": {**result, "hurt": [sorted(hurt) for hurt in result["hurt"]], "fragments": result["fragments"][:5]},
                                "verdict": damage.verdict(tank, result)})
            before = damage.tank_state(result)
            if result["exploded"]:
                break
            # up to about one shell to the side
            o = [round(v + rng.gauss(0, 25), 1) for v in o]
    return answers

def shot_answers():
    ammo_list = [
        make_ammo(792, 76.2, 7.0, get_shell("M62")),
        make_ammo(850, 90, 10.91, get_shell("T33")),
        make_ammo(1036, 76.2, 4.2, get_shell("M93")),
        make_ammo(1650, 40, 4.5, make_rod(600, 25), 1.0, "G7"),
        make_ammo(1600, 40, 4.5, make_rod(600, 25, 18600, "du"), 1.0, "G7"),
        make_ammo(1700, 40, 4.5, make_rod(300, 25, 7850, "steel", 500), 1.0, "G7"),
        make_ammo(900, 105, 10, make_warhead(make_jet(700, 110, 80), 200)),
    ]
    targets = [
        [make_plate(80)],
        [make_plate(130, 300, True, 0.9)],
        [make_plate(20, gap_behind_mm=300), make_plate(60)],
        [make_special(50, 200, 50), make_plate(60)],
        [make_plate(0), make_plate(50)],
        [],
    ]
    answers = []
    for ammo in ammo_list:
        for layers in targets:
            for slope, side in [(0, 10), (35, 10), (62, 10), (80, 10), (30, 120)]:
                # the rods are slower to run
                for seed in range(1 if ammo["penetrator"]["type"] == "rod" else 2):
                    rng = RecordingRng(seed)
                    result = simulate(ammo, layers, 700, slope, side, rng)
                    answers.append({"ammo": ammo, "layers": layers, "slope": slope, "side": side,
                                    "numbers": rng.numbers, "result": result})
    # every material with a shell, a rod and a HEAT round, and once more behind another plate
    for ammo in [ammo_list[0], ammo_list[3], ammo_list[6]]:
        for name in materials:
            targets = [[make_layer(name, 15)]]
            if ammo == ammo_list[0]:
                targets.append([make_layer("alumina", 5, 50), make_layer(name, 60)])
            for layers in targets:
                rng = RecordingRng(3)
                result = simulate(ammo, layers, 700, 20, 0, rng)
                answers.append({"ammo": ammo, "layers": layers, "slope": 20, "side": 0,
                                "numbers": rng.numbers, "result": result})
    return answers

if __name__ == "__main__":
    shots = shot_answers()
    answers = {"shells": shell_answers(), "functions": function_answers(),
               "designs": design_answers(), "drawings": drawing_answers(), "shots": shots, "tanks": tank_answers(),
               "rounds": round_answers(), "explosives": explosive_answers()}
    # 10 digits is enough and makes the file a lot smaller
    answers = shorter(answers)
    with open(answers_path, "w") as f:
        json.dump(answers, f, separators=(",", ":"))
        f.write("\n")
    through = sum(s["result"]["perforated"] for s in shots)
    print(f"saved {len(answers['shells'])} shell answers, {len(shots)} shots ({through} got through) and {len(answers['tanks'])} shots at tanks")
