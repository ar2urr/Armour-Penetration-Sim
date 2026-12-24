# builds every tank and saves it for godot, so the game doesn't need the building code
# run from ml/ with: python -m armoursim.make_game_tanks   (run it again after changing tanks.json or human.json)
import json
from pathlib import Path

from .make_game_rounds import simple_shells
from .tanks import build_tank, build_test_stand, steel_weight, tanks, tanks_file

game_data = Path(__file__).resolve().parents[2] / "game/data"

# file name -> text, everything that has to be in game/data
def game_files():
    files = {}
    rows = []
    built = [build_tank(name) for name in tanks] + [build_test_stand("standing"), build_test_stand("sitting")]
    for tank in built:
        spec = tanks.get(tank["id"], {})
        kept = {key: value for key, value in tank.items() if key not in ["room", "edges", "steeper"]}
        kept["diesel"] = spec.get("diesel", False)
        files[f"tanks/{tank['id']}.json"] = json.dumps(kept, separators=(",", ":")) + "\n"
        rows.append({"id": tank["id"], "name": tank["name"], "nation": spec.get("nation", ""), "year": spec.get("year", 0),
                     "era": spec.get("era", "Test stands"), "weight_t": spec.get("weight_t", 0), "note": spec.get("note", ""),
                     "armour_t": round(steel_weight(tank), 1)})
    files["tanks.json"] = json.dumps({"shells": simple_shells(tanks_file["shells"]), "tanks": rows}, indent=1) + "\n"
    return files

if __name__ == "__main__":
    (game_data / "tanks").mkdir(exist_ok=True)
    for name, text in game_files().items():
        (game_data / name).write_text(text)
