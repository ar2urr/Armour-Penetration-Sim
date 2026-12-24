import json
import math
from pathlib import Path

import make_godot_answers as answers

from armoursim import damage
from armoursim.tanks import build_tank

root = Path(__file__).resolve().parents[2]
with open(answers.answers_path) as f:
    saved = json.load(f)

# godot has its own copy of the data, so check nobody changed only one of them
def test_godot_has_the_same_data():
    for name in ["ap_model.json", "drag_tables.json", "materials.json", "designs.json", "drawings.json"]:
        assert (root / "shared" / name).read_text() == (root / "game/data" / name).read_text()

def is_close(a, b):
    if isinstance(a, dict):
        return a.keys() == b.keys() and all(is_close(a[key], b[key]) for key in a)
    if isinstance(a, list):
        return len(a) == len(b) and all(is_close(x, y) for x, y in zip(a, b))
    if isinstance(a, float) or isinstance(b, float):
        return math.isclose(a, b, rel_tol=1e-6, abs_tol=1e-6)
    return a == b

# the answers that godot is compared with have to come from the physics of today
def test_answers_are_up_to_date():
    for key, function in [("shells", answers.shell_answers), ("functions", answers.function_answers),
                          ("designs", answers.design_answers), ("drawings", answers.drawing_answers), ("shots", answers.shot_answers)]:
        assert is_close(answers.shorter(function()), saved[key]), "run python -m tests.make_godot_answers"

# the shots at tanks are slow to make, so only play the saved ones again
def test_tank_answers_are_up_to_date():
    built = {}
    for shot in saved["tanks"] + saved["explosives"]:
        tank = built.setdefault(shot["tank"], build_tank(shot["tank"]))
        before = shot.get("before")
        if before:
            before = {**before, "hurt": [{int(number): True for number in hurt} for hurt in before["hurt"]]}
        result = damage.shoot_tank(shot["ammo"], tank, shot["o"], shot["d"], 200, answers.PlaybackRng(shot["numbers"]), before)
        assert damage.verdict(tank, result) == shot["verdict"], "run python -m tests.make_godot_answers"
        for key in ["perforated", "parts", "crew", "worth_mm", "block"]:
            assert is_close(answers.shorter(result[key]), shot["result"][key]), "run python -m tests.make_godot_answers"
