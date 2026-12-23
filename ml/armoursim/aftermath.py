# what comes out of the back of the plate
import math

# speed left after the plate (Recht-Ipson energy balance)
# plug_mass_kg is for when a disc of the plate gets pushed out with the shell
def residual_velocity(velocity, limit_velocity, mass_kg=1.0, plug_mass_kg=0.0):
    if velocity <= limit_velocity:
        return 0.0
    return mass_kg / (mass_kg + plug_mass_kg) * math.sqrt(velocity**2 - limit_velocity**2)

# mass (kg) of a disc as wide as the shell, steel if no density is given
def plug_mass(diameter_mm, thickness_mm, density=7850.0):
    return density * math.pi / 4 * (diameter_mm / 1000) ** 2 * thickness_mm / 1000

def fragment_energy(fragment):
    return 0.5 * fragment["mass_kg"] * fragment["velocity"]**2

# make random fragments behind the plate
# note: the sizes and angles here are realistic guesses, they are not fitted to test data
def debris(rng, diameter_mm, thickness_mm, residual_v, max_energy_j, mean_mass_g=5.0,
           cone_deg=25.0, plate_share=0.3, max_fragments=400, density=7850.0):
    if residual_v <= 0 or max_energy_j <= 0:
        return []
    # part of the material from the hole turns into fragments
    total_mass = plate_share * plug_mass(diameter_mm, thickness_mm, density)
    fragments = []
    used_mass = 0.0
    while used_mass < total_mass and len(fragments) < max_fragments:
        # Mott distribution: many small fragments and a few big ones
        mass = mean_mass_g / 1000 / 2 * math.log(1 - rng.random()) ** 2
        mass = min(mass, total_mass - used_mass)
        used_mass += mass
        # fragments further from the middle are slower
        angle = min(abs(rng.gauss(0, cone_deg)), 85.0)
        velocity = residual_v * math.cos(math.radians(angle)) * rng.uniform(0.4, 1.0)
        if mass > 0:
            fragments.append({"mass_kg": mass, "velocity": velocity, "angle_deg": angle,
                              "azimuth_deg": rng.uniform(0, 360)})
    # slow them all down if they have more energy than the shell lost
    energy = sum(fragment_energy(f) for f in fragments)
    if energy > max_energy_j:
        for f in fragments:
            f["velocity"] *= math.sqrt(max_energy_j / energy)
    return fragments
