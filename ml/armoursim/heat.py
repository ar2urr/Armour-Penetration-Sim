# how deep a HEAT jet goes at different standoffs (DiPersio, Simon & Merendino)
# equations and example from Harrison et al. (1981), DTIC ADA106198
import math

# tip_travel = tip speed * break-up time, cutoff_travel = slowest useful speed * break-up time
# virtual_origin = how far behind the cone base the jet seems to start (all in mm)
# the default density is copper
def make_jet(tip_travel, cutoff_travel, virtual_origin=0.0, density=8900.0):
    return {"tip_travel": tip_travel, "cutoff_travel": cutoff_travel,
            "virtual_origin": virtual_origin, "density": density}

# the charge tested in the report (distances there are from the virtual origin)
BRL_PRECISION = make_jet(859.05, 114.1)

# depth (mm) in steel along the jet
def heat_penetration(jet, standoff_mm, target_density=7850.0):
    if standoff_mm < 0:
        raise ValueError("standoff can't be negative")
    x = jet["tip_travel"]
    y = jet["cutoff_travel"]
    z = jet["virtual_origin"] + standoff_mm
    g = math.sqrt(target_density / jet["density"])
    c = (1 + g) * y
    if z <= c * (c / x) ** (1/g):
        # close: done before the jet breaks up
        depth = z * ((x / c) ** (1/g) - 1)
    elif z <= x:
        # the jet breaks up while it is going in
        a = x ** (1 / (1+g)) * z ** (g / (1+g))
        depth = ((1+g) * a - math.sqrt(c * a)) / g - z
    else:
        # far: the jet is already broken up when it arrives
        depth = (x - math.sqrt(y * (x + g*z))) / g
    return max(0.0, depth)
