# the explosives from game/data/fillers.csv
import csv
import math
from pathlib import Path

game_data = Path(__file__).resolve().parents[2] / "game/data"

# for the ones where the file has no strength at all (compared to TNT)
# note: typical values for these mixtures, not from the file
typical_strength = {"octol_70_30": 1.5, "hbx": 1.17, "hbx_1": 1.17, "minol_2": 1.2, "hta_3": 1.5, "okfol": 1.6}

# filling starts at the same 20 C as the armour in impact.py
start_c = 20.0
# steel of the shell, J/kg/K, handbook value
steel_heat = 450.0
# share of the stop that ends up as heat in the filling, through the steel
# note: a guess. the hole temperature in impact.py is the armour skin, not the filling
fill_share = 0.20
# turns the impact test figure into a hit speed (m/s). TNT is 100 in the file
# note: a guess, set so real AP hits stay under TNT and a slow hit stays under PETN
impact_per_pct = 10.5
# when the file has no impact figure, these stand in for the game rating
# note: guesses, not from a test
typical_impact = {"high": 50.0, "medium": 100.0, "low": 130.0}
# stored ammo is treated as TNT when the tank's own filling is not known
# note: a guess
stored_c = 475.0
# a fuel fire is about this hot, and the ammo only gets part of the way there each shot
# note: both numbers are guesses
fire_c = 800.0
fire_share = 0.25

def number(text):
    return float(text) if text else None

# how hard the hit is: faster is harder, and a thicker plate stops the shell harder
# note: the 0.55 and 0.45 are guesses
def hit_hardness(velocity, worth_mm, calibre_mm):
    share = min(1.0, worth_mm / max(calibre_mm, 1.0))
    return velocity * (0.55 + 0.45 * share)

# temperature (C) of the filling after the hit
# the filling is inside the steel, so it only gets a share of the heat from the stop
def filling_temperature(velocity):
    return start_c + fill_share * velocity ** 2 / (2 * steel_heat)

# stored ammo while a fire is burning
def heat_ammo(ammo_c):
    return ammo_c + fire_share * (fire_c - ammo_c)

# id -> strength, how hard a hit it needs, how hot it has to get, and what was guessed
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
            impact = number(row["impact_test_pct_tnt"])
            if impact is None:
                guessed.append("impact")
                rifle = number(row["rifle_bullet_test_pct_explosions"])
                if rifle is not None:
                    # 0 % like TNT, 100 % like a sensitive filling
                    # note: a guess
                    impact = 100.0 - 0.7 * rifle
                else:
                    impact = typical_impact.get(row["relative_sensitivity"], 100.0)
            explosion = number(row["explosion_temperature_c"])
            no_heat = row["explosion_temperature_published"] == "no explosion"
            if explosion is None and not no_heat:
                guessed.append("temperature")
                # note: like TNT, not from the file
                explosion = stored_c
            fillers[row["explosive_id"]] = {
                "name": "TNT" if row["explosive_id"] == "tnt" else row["name"], "tnt": round(tnt, 3), "gurney": round(gurney), "use": row["typical_use"],
                "sensitive": row["relative_sensitivity"] == "high", "guessed": guessed,
                "impact": round(impact, 1), "impact_speed": round(impact_per_pct * impact, 1),
                "explosion_c": None if no_heat else round(explosion, 1), "no_heat": no_heat}
    return fillers

fillers = read_fillers()

# why a filling in an AP shell goes off on the armour, or None if it stays in one piece
# wax keeps a sensitive filling from going off on the hit, the same way real shells did
def fill_why(burst, velocity, worth_mm, calibre_mm):
    if not burst.get("waxed") and hit_hardness(velocity, worth_mm, calibre_mm) >= burst["impact_speed"]:
        return "impact"
    if burst["explosion_c"] is not None and filling_temperature(velocity) >= burst["explosion_c"]:
        return "heat"
    return None
