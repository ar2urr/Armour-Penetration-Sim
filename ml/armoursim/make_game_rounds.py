# turns the real rounds from game/data/rounds.csv into shells for the game
# run from ml/ with: python -m armoursim.make_game_rounds   (run it again after changing one of the csv files)
import csv
import json
import math
import re
import statistics

from .ap_limit import penetration
from .designer import core_density, design_ammo, full_design, rod_densities, shell_volume, steel_penetration
from .fillers import fillers, game_data, number
from .flight import impact_at
from .long_rod import min_velocity, perforation_limit

ranges = {"pen_0m_mm": 0, "pen_100m_mm": 100, "pen_500m_mm": 500, "pen_1000m_mm": 1000, "pen_2000m_mm": 2000}

# penetration that is only in the notes of the file: [metres, mm of plate, angle]
from_notes = {
    "de_75_kwk40_hl38b": [0, 87, 0], "de_762_pak36r_hl38c": [0, 115, 0], "us_37_m3_m74": [457, 36, 0],
    "su_100_d10_3bm8": [1900, 290, 0], "uk_105_l28a1": [914, 120, 60], "us_105_m392a1": [820, 127, 60],
    "us_105_m774": [1000, 189, 60], "il_105_m111": [2000, 150, 60], "us_105_m456": [0, 175, 60],
    "su_125_2a46_3bk12": [0, 220, 60], "su_125_2a46_3bk18": [0, 260, 60], "su_125_2a46_3bk29": [0, 300, 60],
    "su_125_2a46_3bk31": [0, 350, 60], "su_125_2a46_9m119": [0, 350, 60],
    "su_30_2a42_3ubr8": [1500, 25, 60], "be_30_2a42_m929": [1000, 50, 60],
}
# muzzle velocity (m/s) that the file doesn't have
# note: usual values for these rounds, not from the file
typical_velocity = {
    "de_88_kwk36_sprgr": 820, "de_88_kwk43_sprgr43": 750, "de_50_pak38_ap": 835, "de_50_pak38_apc": 823,
    "de_50_pak38_apcr": 1180, "su_45_53k_aphe": 760, "su_45_53k_apbc_he": 760, "su_45_53k_apcr": 1070,
    "su_100_t12_kastet": 400, "su_125_2a46_9m119": 400, "jp_47_type1_he": 830, "cz_47_kpuv_ap": 775,
    "su_rpg7_pg7vl": 250, "su_rpg7_pg7vr": 200, "ru_rpg7_og7v": 150, "us_106_m346a1": 498, "se_106_3a": 570,
    "us_tow_bgm71d": 330, "us_javelin": 150, "ch_20_hs404_apt": 830,
}
# core weight (kg), calculated from the size of the core with the shape of the 88 and 50 mm ones
typical_core = {"de_37_pak36_pzgr40": 0.151, "de_762_pak36r_pzgr40": 0.957}
# weight (kg) of the warhead, the same one as on the Panzerfaust 30
typical_mass = {"de_pf_60": 2.9, "de_pf_100": 2.9}
# length and width (mm), and what the rod is made of when the notes don't say it
known_rods = {"us_120_m829": [627, 27]}
steel_rods = ["su_125_2a46_3bm9"]
uranium_rods = ["su_125_2a46_3bm32", "su_125_2a46_3bm46"]
# cores of tungsten carbide
core_kinds = ["APCR", "APCNR", "APDS"]

# find x where the function gets to 0, it has to go down when x goes up
def solve(function, low, high):
    for i in range(50):
        mid = (low + high) / 2
        if function(mid) > 0:
            low = mid
        else:
            high = mid
    return (low + high) / 2

# what kind of shell it is in the game
def game_type(row):
    kind = row["type"]
    if "HEAT" in kind or "ATGM" in kind:
        return "heat"
    if kind.startswith("HESH"):
        return "HESH"
    if kind == "HE" or kind.startswith("HE ("):
        return "HE"
    if kind.startswith("APFSDS"):
        return "rod"
    if kind.split()[0] in core_kinds:
        return "HVAP"
    # a cap is only on APC and APCBC, the others are one piece of steel
    return "APC" if kind.startswith("APC") else "AP"

# only plain AP shells have a blunt nose without a windshield
def has_windshield(row):
    return row["type"] not in ["AP", "APHE"]

# [metres, mm of plate, angle] for every published value
def published(row):
    found = re.match(r"(30|60) deg", row["penetration_angle"])
    angle = int(found.group(1)) if found else 0
    values = [[metres, float(row[key]), angle] for key, metres in ranges.items() if row[key]]
    if not values and row["ammo_id"] in from_notes:
        values = [from_notes[row["ammo_id"]]]
    return values

# mm of plate the game gives for the same shot
def game_value(ammo, metres, angle):
    p = ammo["penetrator"]
    if p["type"] == "heat":
        return steel_penetration(ammo) * math.cos(math.radians(angle))
    v = impact_at(ammo["muzzle_velocity"], metres, ammo["calibre_mm"], ammo["mass_kg"], ammo["form_factor"], ammo["drag_table"])["velocity"]
    if p["type"] == "rod":
        if v < min_velocity(p["material"], p["density"], 260.0, p["bhn"]):
            return 0.0
        return perforation_limit(p["material"], p["length_mm"], p["diameter_mm"], p["density"], v, 260.0, angle, rod_bhn=p["bhn"]) * math.cos(math.radians(angle))
    return penetration(p, v, angle)

# average difference to the published values, 0 is the same and above 0 is too much
def difference(design, values):
    ammo = design_ammo(full_design(design))
    return sum(math.log(max(game_value(ammo, metres, angle), 1e-3) / mm) for metres, mm, angle in values) / len(values)

def rod_design(row, design, values, estimated):
    text = row["name"] + row["notes"]
    name = row["ammo_id"]
    material = "steel" if "steel rod" in text or name in steel_rods else "du" if "DU" in text or "uranium" in text or name in uranium_rods else "tungsten"
    design["rod_material"] = material
    if name in known_rods:
        design["rod_length_mm"], design["rod_diameter_mm"] = known_rods[name]
        return
    # weight of the rod alone
    mass = number(row["penetrator_mass_kg"])
    if mass is None:
        whole = number(row["projectile_mass_kg"])
        mass = whole * (1.0 if "without sabot" in row["mass_basis"] else 0.65) if whole else 4.0
        estimated.append("rod weight")
    def shape(ratio, times=1.0):
        # the pointed tip is a bit lighter than the rest
        width = (times * mass / (rod_densities[material] * math.pi / 4 * (ratio - 1.0))) ** (1 / 3) * 1000
        return {**design, "rod_length_mm": round(ratio * width, 1), "rod_diameter_mm": round(width, 2)}
    # a longer and thinner rod gets through more
    ratio = solve(lambda x: -difference(shape(x), values), 7.0, 30.0) if values else {"steel": 10.0}.get(material, 20.0 if design["calibre_mm"] == 120 else 13.0)
    # when the weight isn't known either it can be changed too
    times = 1.0
    if values and "rod weight" in estimated and abs(difference(shape(ratio), values)) > 0.02:
        times = solve(lambda x: -difference(shape(ratio, x), values), 0.2, 3.0)
    design.update(shape(ratio, times))

def make_round(row, offsets):
    kind = game_type(row)
    name = row["ammo_id"]
    estimated = []
    calibre = number(row["calibre_mm"])
    velocity = number(row["muzzle_velocity_m_s"])
    if velocity is None:
        velocity = typical_velocity[name]
        estimated.append("speed")
    design = {"type": kind, "calibre_mm": calibre, "velocity": velocity, "windshield": has_windshield(row)}
    mass = number(row["projectile_mass_kg"])
    if "complete weapon" in row["mass_basis"]:
        mass = None
    values = published(row)
    if kind != "rod":
        if mass is None:
            # shells of the same kind weigh about the same for their size
            mass = {"HVAP": 8500, "heat": 9000, "HE": 13000, "HESH": 9800}.get(kind, 15500) * (calibre / 1000) ** 3
            if row["type"].startswith("APDS"):
                mass = 5500 * (calibre / 1000) ** 3
            mass = typical_mass.get(name, mass)
            if "complete weapon" in row["mass_basis"]:
                # it can't be heavier than the weapon it is fired from
                mass = min(mass, number(row["projectile_mass_kg"]))
            estimated.append("weight")
        design["mass_kg"] = round(mass, 3)
    if kind == "rod":
        rod_design(row, design, values, estimated)
    elif kind == "heat":
        design["tandem"] = "tandem" in row["type"].lower() or "triple charge" in (row["type"] + row["notes"]).lower()
        design.update({"length_calibres": 3.0, "cone_mm": round(0.85 * calibre, 1), "standoff_mm": round(1.7 * calibre), "build_quality": 45})
        if values:
            fit_shell(design, values)
        else:
            estimated.append("penetration")
    elif kind in ["AP", "APC", "HVAP"]:
        if kind == "HVAP":
            sabot = row["type"].startswith("APDS")
            core = number(row["penetrator_mass_kg"])
            if core is None or sabot:
                core = typical_core.get(name, mass * (0.75 if sabot else 0.5))
                estimated.append("core weight")
            design["core_length_calibres"] = 3.25
            design["core_diameter_mm"] = round((core / core_density / shell_volume(1000, 3.25)) ** (1 / 3) * 1000, 1)
            if sabot:
                design["flight_mm"] = round(1.3 * design["core_diameter_mm"], 1)
        group = kind if kind == "HVAP" else row["country"] + kind
        if values:
            fit_shell(design, values)
            offsets.setdefault(group, []).append(design["offset"])
        elif offsets.get(group):
            design["offset"] = round(statistics.median(offsets[group]), 3)
            estimated.append("penetration")
        else:
            estimated.append("penetration")
    # what is inside
    filler_kg = number(row["filler_mass_kg"])
    if filler_kg is None and (kind in ["HE", "HESH"] or row["type"] == "APHE" or row["type"].endswith("-HE")):
        filler_kg = mass * {"HE": 0.1, "HESH": 0.25}.get(kind, 0.007)
        estimated.append("weight of the explosive")
    if filler_kg and kind not in ["HVAP", "rod"]:
        design["filler_kg"] = round(filler_kg, 4)
        design["filler"] = row["explosive_id"]
        if design["filler"] not in fillers:
            design["filler"] = "tnt"
            estimated.append("kind of explosive")
        if fillers[design["filler"]]["sensitive"] and kind in ["AP", "APC"]:
            design["waxed"] = True
    return design, values, estimated

# "8.8 cm KwK 36 L/56" -> "8.8 cm KwK 36"
def gun_title(gun):
    if "105x617" in gun:
        return "105 mm L7, M68 and others"
    return re.sub(r" L/\d+$", "", gun)

def make_name(row):
    name = row["name"]
    calibre = row["calibre_mm"]
    if calibre and not re.search(r"\d (mm|cm)|-pounder|pdr", name):
        name = f"{calibre} mm {name}"
    # the name should say what kind of shell it is
    kind = row["type"].split(" (")[0]
    return name if kind.split("-")[0].split()[0] in name else f"{name} ({kind})"

def read_table():
    with open(game_data / "rounds.csv", encoding="utf-8-sig") as f:
        return list(csv.DictReader(f))

# the simple shells from tanks.json, "like" is the real round they should get through as much as
# note: the ones without "like" have no published values, so they use the formula alone
def simple_shells(shells):
    rows = {row["ammo_id"]: row for row in read_table()}
    made = []
    for shell in shells:
        design = {key: value for key, value in shell.items() if key != "like"}
        design["fitted_to"] = None
        if "like" in shell:
            row = rows[shell["like"]]
            design["fitted_to"] = make_name(row)
            design["published"] = published(row)
            # the drag has to be the same too, or it is only right at one distance
            design["windshield"] = has_windshield(row)
            fit_shell(design, design["published"])
        made.append(design)
    return made

# change the one free value of a shell until it gets through as much as published
def fit_shell(design, values):
    if design["type"] == "heat":
        design["build_quality"] = round(solve(lambda x: -difference({**design, "build_quality": x}, values), 10, 300), 1)
    else:
        design["offset"] = round(solve(lambda x: difference({**design, "offset": x}, values), -1.5, 1.5), 3)

def read_rounds():
    rows = read_table()
    offsets = {}
    made = {}
    # first the ones with a published penetration, the others use what was learned from them
    for row in sorted(rows, key=lambda row: not published(row)):
        made[row["ammo_id"]] = make_round(row, offsets)
    names = [make_name(row) for row in rows]
    groups = {}
    for row, name in zip(rows, names):
        design, values, estimated = made[row["ammo_id"]]
        gun = gun_title(row["gun"])
        if names.count(name) > 1:
            name += ", " + gun
        groups.setdefault(gun, []).append({
            "name": name, "id": row["ammo_id"], "group": gun, "country": row["country"], "kind": row["type"],
            **design, "published": values, "quality": row["data_quality"], "estimated": estimated})
    # the same gun together
    return [shell for group in groups.values() for shell in group]

def game_text():
    lines = [json.dumps(shell, ensure_ascii=False) for shell in read_rounds()]
    return '{"fillers": ' + json.dumps(fillers, ensure_ascii=False, indent=1) + ',\n"rounds": [\n' + ",\n".join(lines) + "\n]}\n"

if __name__ == "__main__":
    (game_data / "rounds.json").write_text(game_text(), encoding="utf-8")
