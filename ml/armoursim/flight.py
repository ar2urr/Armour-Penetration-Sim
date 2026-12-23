# shell flight with gravity and drag that depends on the mach number
import json
import math
from pathlib import Path

with open(Path(__file__).resolve().parents[2] / "shared/drag_tables.json") as f:
    drag_tables = json.load(f)

GRAVITY = 9.80665

# look up the drag in the G1 or G7 table, straight line between the points
def drag_coefficient(mach, table="G1"):
    machs = drag_tables[table]["mach"]
    cds = drag_tables[table]["cd"]
    if mach >= machs[-1]:
        return cds[-1]
    i = 1
    while machs[i] <= mach:
        i += 1
    part = (mach - machs[i-1]) / (machs[i] - machs[i-1])
    return cds[i-1] + part * (cds[i] - cds[i-1])

# how height, vx, vy and time change for each metre forward
def flight_change(state, k, table, sound_speed):
    height, vx, vy, time = state
    v = math.hypot(vx, vy)
    drag = k * drag_coefficient(v / sound_speed, table) * v
    return [vy / vx, -drag, -drag * vy / vx - GRAVITY / vx, 1 / vx]

def add_step(state, change, step):
    return [s + step * c for s, c in zip(state, change)]

# fly the shell to range_m in steps of about 25 m (runge-kutta 4)
def fly(velocity, elevation, range_m, k, table, sound_speed):
    state = [0.0, velocity * math.cos(elevation), velocity * math.sin(elevation), 0.0]
    n_steps = max(1, math.ceil(range_m / 25))
    step = range_m / n_steps
    for i in range(n_steps):
        k1 = flight_change(state, k, table, sound_speed)
        k2 = flight_change(add_step(state, k1, step/2), k, table, sound_speed)
        k3 = flight_change(add_step(state, k2, step/2), k, table, sound_speed)
        k4 = flight_change(add_step(state, k3, step), k, table, sound_speed)
        # weighted average of the 4 slopes
        change = [(a + 2*b + 2*c + d) / 6 for a, b, c, d in zip(k1, k2, k3, k4)]
        state = add_step(state, change, step)
    return state

# aim at a target on the same level as the gun and return how the shell arrives
# note: this is for direct fire, not for artillery
def impact_at(muzzle_velocity, range_m, diameter_mm, mass_kg, form_factor=1.0, table="G1",
              air_density=1.225, sound_speed=340.3):
    if range_m < 0 or muzzle_velocity <= 0:
        raise ValueError("range can't be negative and velocity must be positive")
    if range_m == 0:
        return {"velocity": muzzle_velocity, "fall_angle_deg": 0.0, "time_s": 0.0, "elevation_deg": 0.0}
    k = air_density * form_factor * math.pi * (diameter_mm / 1000) ** 2 / 8 / mass_kg
    # aim, see how much it misses by and correct the elevation
    elevation = 0.0
    for i in range(8):
        miss = fly(muzzle_velocity, elevation, range_m, k, table, sound_speed)[0]
        if abs(miss) < 1e-4:
            break
        elevation -= miss / range_m
    height, vx, vy, time = fly(muzzle_velocity, elevation, range_m, k, table, sound_speed)
    return {
        "velocity": math.hypot(vx, vy),
        "fall_angle_deg": math.degrees(math.atan2(-vy, vx)),
        "time_s": time,
        "elevation_deg": math.degrees(elevation),
    }

# angle between the shell and the plate normal
# plate_slope_deg = how far the plate leans back, side_angle_deg = how far the target is turned
def impact_obliquity(plate_slope_deg, side_angle_deg=0.0, fall_angle_deg=0.0):
    slope = math.radians(plate_slope_deg)
    side = math.radians(side_angle_deg)
    fall = math.radians(fall_angle_deg)
    c = math.cos(fall) * math.cos(slope) * math.cos(side) + math.sin(fall) * math.sin(slope)
    return math.degrees(math.acos(max(-1.0, min(1.0, c))))
