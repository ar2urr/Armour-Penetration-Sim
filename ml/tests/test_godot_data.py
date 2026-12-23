from pathlib import Path

root = Path(__file__).resolve().parents[2]

# godot has its own copy of the data, so check nobody changed only one of them
def test_godot_has_the_same_data():
    for name in ["ap_model.json", "drag_tables.json", "materials.json", "designs.json", "drawings.json"]:
        assert (root / "shared" / name).read_text() == (root / "game/data" / name).read_text()
