# see docs/physics-models.md for where the equations and numbers come from
from .ap_limit import get_shell, make_shell
from .drag import drag_decay_per_m, velocity_at_range
from .full_calibre import demarre_penetration, ricochet_probability
from .heat import make_jet
from .long_rod import min_velocity, perforation_limit, working_length
from .materials import materials
from .simulator import (
    estimate, make_ammo, make_layer, make_plate, make_rod, make_special, make_warhead, simulate,
)
