# Alekseevskii-Tate model: the rod gets shorter and slower as it goes through the plate
# Lanz-Odermatt decides how deep it goes, this gives the length and speed that are left
import math

ROD_STRENGTH = 1.3e9  # Pa, tungsten, from Lanz & Odermatt (1992)

# speed of the bottom of the hole, from the pressure balance
# 0.5*rho_p*(v-u)^2 + strength = 0.5*rho_t*u^2 + resistance
def hole_velocity(v, rod_density, target_density, rod_strength, resistance):
    if 0.5 * rod_density * v*v + rod_strength <= resistance:
        return 0.0  # rod can't push into the plate any more
    if 0.5 * target_density * v*v + resistance <= rod_strength:
        return v  # rod doesn't erode
    # solve the quadratic a*u^2 + b*u + c = 0
    a = 0.5 * (rod_density - target_density)
    b = -rod_density * v
    c = 0.5 * rod_density * v*v + rod_strength - resistance
    if abs(a) < 1e-9:
        return -c / b
    return (-b - math.sqrt(b*b - 4*a*c)) / (2*a)

# step through the plate until the rod stops, is used up or comes out of the back
def erode(length_mm, velocity, resistance, rod_density=17500.0, target_density=7850.0,
          rod_strength=ROD_STRENGTH, thickness_mm=math.inf, steps=400):
    length = length_mm / 1000
    v = velocity
    depth = 0.0
    time = 0.0
    thickness = thickness_mm / 1000
    dt = length / velocity / steps * 2
    path = [{"depth_mm": 0.0, "length_mm": length_mm, "velocity": velocity, "time_us": 0.0}]
    for i in range(50 * steps - 1):
        # stop when the rod is used up or it reached the back of the plate
        if length <= 1e-3 * length_mm / 1000 or thickness - depth < 1e-9:
            break
        u = hole_velocity(v, rod_density, target_density, rod_strength, resistance)
        if u <= 0:
            break
        if u >= v:
            slowdown = (0.5 * target_density * v*v + resistance) / (rod_density * length)
        else:
            slowdown = rod_strength / (rod_density * length)
        # make the last step shorter so it ends exactly at the back of the plate
        step = dt
        if depth + u * step > thickness:
            step = (thickness - depth) / u
        depth += u * step
        length = max(length - (v - u) * step, 0.0)
        v = max(v - slowdown * step, 0.0)
        time += step
        path.append({"depth_mm": depth * 1000, "length_mm": length * 1000, "velocity": v, "time_us": time * 1e6})
        if v == 0 or length == 0:
            break
    return path

# find the plate resistance (Pa) where the rod goes exactly depth_mm deep
# deeper than wanted -> needs more resistance, so keep halving the range
def resistance_for_depth(depth_mm, length_mm, velocity, rod_density=17500.0, target_density=7850.0,
                         rod_strength=ROD_STRENGTH):
    low = 0.0
    high = 0.5 * rod_density * velocity**2 + rod_strength
    for i in range(20):
        mid = (low + high) / 2
        path = erode(length_mm, velocity, mid, rod_density, target_density, rod_strength)
        if path[-1]["depth_mm"] > depth_mm:
            low = mid
        else:
            high = mid
    return (low + high) / 2
