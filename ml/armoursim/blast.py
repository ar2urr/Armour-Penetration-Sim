# what an explosion does: pressure, pieces of the shell and pieces of the armour
import math

# mm between an explosion and things on the outside that it breaks, for 1 kg of TNT
# note: guesses, 1 kg next to a track breaks it
break_reach = {"track": 600.0, "wheel": 500.0, "gun": 300.0, "fuel": 700.0, "electronics": 1200.0}
# free space (m^3) for a target without a "volume_m3", like the test stands
# note: a guess, the tanks have their own value from free_volume() in tanks.py
room_volume = 8.0
# pressure (kPa) that wounds, wounds badly and kills or knocks out
# a short shock wave needs much more than pressure that stays in the closed tank
shock_limits = [100.0, 500.0, 1000.0]
room_limits = [100.0, 200.0, 400.0]

# steel (mm) that an explosion right on top of it breaks through
# note: a guess, it gives about 20 mm for an 88 mm HE shell and 40 mm for a 155 mm one
def blast_depth(tnt_kg):
    return 22.0 * tnt_kg ** (1 / 3)

# steel (mm) where a squashed charge (HESH) still breaks pieces off the back
# published values are about 1.3 calibres
def squash_depth(calibre_mm):
    return 1.3 * calibre_mm

# highest pressure (kPa) of the shock wave in open air (Sadovsky's formula)
def shock_pressure(tnt_kg, distance_mm):
    z = max(distance_mm / 1000, 0.05) / tnt_kg ** (1 / 3)
    return 84 / z + 270 / z**2 + 700 / z**3

# pressure (kPa) of the hot gas that can't get out of a closed room
def room_pressure(tnt_kg, volume_m3=room_volume):
    return 2250 * (tnt_kg / volume_m3) ** 0.72

# 0 fine, 1 wounded, 2 badly wounded, 3 out of action
def blast_wound(tnt_kg, distance_mm, volume_m3=room_volume):
    shock = shock_pressure(tnt_kg, distance_mm)
    room = room_pressure(tnt_kg, volume_m3)
    return max(sum(1 for limit in shock_limits if shock >= limit), sum(1 for limit in room_limits if room >= limit))

# speed (m/s) of the pieces of a shell (Gurney equation for a tube)
def piece_speed(burst):
    share = burst["filler_kg"] / burst["case_kg"]
    return burst["gurney"] * math.sqrt(share / (1 + share / 2))

# average weight (kg) of the pieces: thick walls break into bigger ones (Mott)
# set so that a 155 mm shell breaks into about 2000 pieces
def piece_mass(burst, calibre_mm):
    hole = burst["filler_kg"] / 1600
    wall = calibre_mm / 2 * (1 - math.sqrt(hole / (hole + burst["case_kg"] / 7850)))
    return 3.2e-6 * wall ** (5 / 3) * calibre_mm ** (2 / 3)

# pieces of a shell that goes off while it still flies forward, they go everywhere
def shell_pieces(rng, burst, calibre_mm, velocity, most=80):
    average = piece_mass(burst, calibre_mm)
    speed = piece_speed(burst)
    pieces = []
    for i in range(int(min(most, max(10, burst["case_kg"] / average)))):
        # Mott distribution, but nothing heavier than a third of the shell
        mass = min(average / 2 * math.log(1 - rng.random()) ** 2, burst["case_kg"] / 3)
        forward = rng.uniform(-1, 1)
        around = rng.uniform(0, 360)
        own = speed * rng.uniform(0.7, 1.0)
        along = own * forward + velocity
        side = own * math.sqrt(1 - forward * forward)
        pieces.append({"mass_kg": mass, "velocity": math.hypot(along, side),
                       "angle_deg": math.degrees(math.atan2(side, along)), "azimuth_deg": around})
    return pieces
