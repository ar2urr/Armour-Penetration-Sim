# the explosives from game/data/fillers.csv
import csv
import math
from pathlib import Path

game_data = Path(__file__).resolve().parents[2] / "game/data"

# for the ones where the file has no strength at all (compared to TNT)
# note: typical values for these mixtures, not from the file
typical_strength = {"octol_70_30": 1.5, "hbx": 1.17, "hbx_1": 1.17, "minol_2": 1.2, "hta_3": 1.5, "okfol": 1.6}

def number(text):
    return float(text) if text else None

# id -> {"name", "tnt": how strong compared to TNT, "gurney": how fast it throws pieces (m/s),
#        "sensitive": goes off too early when the shell hits armour, "use", "guessed": what the file doesn't have}
def read_fillers():
    fillers = {}
    with open(game_data / "fillers.csv", encoding="utf-8-sig") as f:
        for row in csv.DictReader(f):
            guessed = []
            tnt = number(row["tnt_equivalence"])
            gurney = number(row["gurney_velocity_m_s"])
            speed = number(row["detonation_velocity_m_s"])
            if tnt is None:
                guessed.append("strength")
                # energy goes with the speed squared
                tnt = typical_strength.get(row["explosive_id"]) or (gurney / 2440) ** 2
            if gurney is None:
                guessed.append("speed of the pieces")
                # usual rule: a bit more than a third of the detonation speed
                gurney = speed / 2.97 if speed else 2440 * math.sqrt(tnt)
            fillers[row["explosive_id"]] = {
                "name": "TNT" if row["explosive_id"] == "tnt" else row["name"], "tnt": round(tnt, 3), "gurney": round(gurney), "use": row["typical_use"],
                "sensitive": row["relative_sensitivity"] == "high", "guessed": guessed}
    return fillers

fillers = read_fillers()
