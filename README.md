# Armour Penetration Sim

A sandbox made with Godot where you fire shells at tanks and see what happens inside. Pick one of 72 tanks from 1917 to 2023, choose a shell and click where it should hit. The game works out if the shell gets through, where the fragments fly, and which parts and crew members they hit.

![An 88 mm shell goes through the turret of a T-34. The armour is open around the hit, and the window below shows the tank cut open along the shot.](docs/images/t34_shot.png)

This is alpha 0.0.1. The game works, but expect bugs and rough numbers in some places.

## Start the game

You need [Godot 4.8](https://godotengine.org/download). There is no finished version to download yet, so get the code first:

```bash
git clone https://github.com/ar2urr/Armour-Penetration-Sim.git
```

```bash
godot --path Armour-Penetration-Sim/game
```

If your computer doesn't know the `godot` command, open Godot, import `game/project.godot` and press F5. So far the game has only been tested on macOS.

If it runs slowly, turn on **Fast mode** at the top right. It replaces the 3D tanks with 2D pictures. The physics stays the same, but the chances are worked out from fewer shots.

## What you can do

- Fire simple shells or one of 167 real rounds at a tank. The shot comes from where you look, so turn the tank first.
- Look at a tank from the outside, or use X-ray to see the crew, ammo, fuel and engine.
- Pause a shot, slow it down up to 30 times or drag the slider to any moment.
- Keep firing at the same tank with **Multiple shots**. Holes, broken parts and wounds stay until you repair it.
- Draw your own shell and armour, or set them up with sliders, and test them against each other. There are 61 materials, from armour steel to ice and plywood.

### Arcade shield for custom designs

**Filler** in Draw shell and Draw armour lets you pick from 58 catalogue names. Design with numbers has the same choices on the shell and on each layer. Select **No filler** to clear a choice. Existing designs retain their selections.

- **Pulse**, **Echo** and **Ripple** send one, two or three pulses into a 100-point shield. Each choice has its own timing or amplitude. Different shell choices combine and repeated copies count once.
- **Guard** on a plate blocks up to the displayed number of points the first time a shot touches it. A plate uses a single charge even when it appears twice along the same path. Untouched guards stay ready. With only guards equipped, the shield receives a plain pulse.
- Fire again to wear down the shield. **Reset** restores all points and charges. Changing the armour layout starts a fresh shield. Moving the aim, changing the shell or replaying a shot keeps the score. In Tanks, select **The shell you drew** and use **Multiple shots** to keep shield damage. **Repair** restores it.
- The small graph shows the incoming spring motion. The arc at the hit bends according to how much gets past the guards. The gold cursor tracks replay time. Chance trials do not count as shots.

The shield is a fictional game. Catalogue IDs assign stable patterns independently of any measured properties. A damped spring runs on a 240 Hz replay clock. Its peak displacement sets the points before guards. These points have no physical units and never change the normal penetration or damage report.

| Key | What it does |
|---|---|
| F | Fire |
| T | Restart the shot |
| P | Pause |
| M | Single or multiple shots |
| R | Repair the tank |
| X | Normal or X-ray |
| C | Show or hide the cutaway |
| 1-5 | Look from another side |
| F1 | Help for the screen you are on |

M, R, X, C and 1-5 only work on the **Tanks** screen. R only does something with multiple shots.

## How real is it?

Steel shells against steel armour are the best-tested part. That model is fitted to 287 US Army firing limits, with a typical error of about 4 % on tests it hadn't seen. Long rods use a published equation. HEAT jets were compared with measurements of one laboratory charge and were within 10 % for six of the seven distances.

Other parts are estimates or guesses:

- The composite armour of modern tanks is secret, so those values are estimates.
- Fires, explosions and who can still fight are guesses, chosen to be believable.
- The real rounds and most of the simple shells are adjusted to match their published penetration. They don't prove that the physics is right.
- Reactive armour works once at every place. How much it adds comes from published estimates. Active protection systems don't stop anything.
- Shells that hit at more than 70° usually bounce off. That rule comes from War Thunder, not from firing tests.
- 71 of the 167 real rounds have a weight, speed or other value that is estimated. The game shows which.
- Camouflage, hatches, boxes and other details on the tanks are only for looks. A shell doesn't notice them.

[docs/physics-models.md](docs/physics-models.md) explains every model, how far to trust it and where the numbers come from.

## Use the physics in Python

The physics was written in Python first and then rewritten in GDScript for the game. You don't need Python to play. To use it, run these from the `ml` folder (Python 3.10 or newer):

```bash
python3 -m venv .venv
```

```bash
.venv/bin/pip install pytest numpy
```

This example asks how likely a 76 mm M62 shell is to get through 80 mm of steel, sloped 30°, at 500 m. The answer is about 97 %.

```python
from armoursim import estimate, get_shell, make_ammo, make_plate

m62 = make_ammo(792, 76.2, 7.0, get_shell("M62"))   # speed in m/s, calibre in mm, weight in kg
print(estimate(m62, [make_plate(80)], range_m=500, slope_deg=30))
```

## Tests

From the `ml` folder:

```bash
.venv/bin/python -m pytest
```

From the main folder, the tests for the game:

```bash
godot --headless --path game --script res://tests/test_solver.gd
```

```bash
godot --headless --path game --script res://tests/test_tanks.gd
```

```bash
godot --headless --path game --script res://tests/test_drawing.gd
```

```bash
godot --headless --path game --script res://tests/test_screen.gd
godot --headless --path game --script res://tests/test_filler_fx.gd
godot --headless --path game --script res://tests/test_arcade_shield.gd
```

GitHub runs all of these for every pull request and every push to `main`.

`test_solver.gd` checks that Godot and Python give the same answers. If you change the physics, change both versions. The [docs](docs/physics-models.md#godot-version) explain how.

## Folders

| Folder | What is inside |
|---|---|
| `game` | The Godot game. `solver` is the physics, `ui` the screens |
| `ml` | The Python physics, the code that fits it to the firing tests, and the test data |
| `shared` | Tanks, materials and shells that both versions use |
| `docs` | How the physics works |

## Licence

MIT, see [LICENSE](LICENSE).
