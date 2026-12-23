# Physics models

Code: `ml/armoursim`. Tests: `cd ml && .venv/bin/python -m pytest`.
Refit the shell model: `cd ml && .venv/bin/python -m armoursim.calibrate`.

```python
from armoursim import estimate, get_shell, make_ammo, make_plate, simulate

m62 = make_ammo(792, 76.2, 7.0, get_shell("M62"))
estimate(m62, [make_plate(80)], range_m=500, slope_deg=30)   # chance of getting through
simulate(m62, [make_plate(80)], range_m=500, slope_deg=30)   # one shot, with fragments
```

## The game screens

```bash
godot --path game
```

- **Draw shell:** draw one half of the outline, it is mirrored and spun into a 3D model.
- **Draw armour:** draw plates from the side. The shot comes from the left.
- **Fire:** choose where and from what angle to hit. **Slow motion** shows the shot 5, 10, 20 or 30 times slower. Pressing it after a shot shows the same shot again.
- **Design with numbers:** the same thing with sliders instead of drawing.
- **Tanks:** 72 tanks from 1917 to today with crew, ammo, fuel, engine and electronics inside. Click on the tank to aim; the shot comes from where you look. The **Armour** slider makes the armour see-through. Click on a crew member's name to see them up close with their organs. The last two entries in the tank menu are a dummy behind a steel plate. See [Tanks](#tanks).
- **Fast mode:** no 3D, pixel pictures, 30 frames per second, and fewer shots for the chances (at most 100 instead of 300, for tanks 60 instead of 150). Every tank has a 2D picture instead of the 3D model, from the front, side, rear or above. From the side it is cut open in the middle, so you can see how thick the armour is. Drag to move it. The physics is the same.

Drawings, designs and settings are saved in Godot's user folder. The ready-made ones are in `shared/drawings.json` and `shared/designs.json`, with copies in `game/data`.

Test the screens with:

```bash
godot --headless --path game --script res://tests/test_drawing.gd
```

```bash
godot --headless --path game --script res://tests/test_screen.gd
```

```bash
godot --headless --path game --script res://tests/test_tanks.gd
```

### From a drawing to a shot

The maths is in `shapes.py` and `shapes.gd`. Later parts cover earlier ones, and `empty` cuts a hole.

- **Weight:** the shell is cut into 80 slices and every slice is a set of rings.
- **Kind of shell:** a copper part plus explosive is HEAT. Otherwise the densest hard part (armour steel, tungsten or uranium, at least 15 % of the weight) goes through the armour. If it is 6 or more times longer than wide it is a long rod, if it isn't steel it is a tungsten-core shell, and a softer heavy metal in front of steel makes it a capped shell.
- **Nose:** a longer nose gives less drag. Two real shells set the curve; the value for a flat nose is rough. The nose does **not** change how well it goes through armour.
- **HEAT:** only the width of the copper cone and its distance to the tip count, not its angle or thickness.
- **Armour:** the middle of the shot is followed through the drawing. Every layer gets its own thickness and angle, measured where the shot goes in.

Not included: plate edges and holes smaller than the shell, thickness that changes across the width of the shell, weaker hollow shells (there is a warning), and exploding filler.

### Where the numbers for shells come from

| Part of a design | Where it comes from |
|---|---|
| Weight of steel shells and tungsten cores | Solid shape with a normal pointed nose. Within 5 % of the real weights of the 76, 88 and 90 mm shells |
| Weight of HEAT shells | One average density, chosen to give about 10 kg at 105 mm |
| HEAT jet | The tested laboratory charge made bigger or smaller with the cone. Its 81.3 mm cone width is from general knowledge, but it fits the spacing of the test distances. `build_quality` is a **guess** for normal factory shells |
| Windshield | Drag of the 88 mm shell with one, and of the M79 without one |
| Rod drag and sabot weight | Typical values |
| "Faster than any real tank gun" | Rule of thumb from the energy of real guns compared to their calibre |

On the number screen the nose shape can't be changed. In the pictures, sizes and hole depth come from the simulator, but how deep a stopped shell sits is approximate and the bounce is only for looks. So is the bending of the armour (`game/ui/deform.gd`): the way it breaks, how much it was squeezed and how springy it is come from the simulator, but the size of the bulge is my choice. It doesn't change the results. The hole is cut with the shape of the shell, so real holes that are wider than the shell are not shown.

Steel shells are drawn in a brass colour when fired, because they would be invisible inside steel armour.

## Godot version

`game/solver` is the same code in GDScript, with the same file and function names.

```gdscript
const ApLimit = preload("res://solver/ap_limit.gd")
const Simulator = preload("res://solver/simulator.gd")

var m62 = Simulator.make_ammo(792, 76.2, 7.0, ApLimit.get_shell("M62"))
var result = Simulator.simulate(m62, [Simulator.make_plate(80)], 500, 30)
```

Godot can only read files inside `game/`, so `game/data` has a copy of `shared/`. `calibrate.py` writes both.

After changing the physics or refitting, change both versions and compare them (the first command runs from `ml/`, the second from the repo root):

```bash
.venv/bin/python -m tests.make_godot_answers
```

```bash
godot --headless --path game --script res://tests/test_solver.gd
```

Differences from Python:

- Bad inputs print an error and return a safe value, because GDScript has no exceptions.
- The older checks (`drag.py` and the DeMarre formula) are not ported, as the game doesn't use them.
- `rays.gd` uses Godot's `Vector3`, which has fewer digits, so shots that only just touch something can end differently. Those are left out of the comparison.
- Tanks are built by Python only. Godot reads the finished ones from `game/data/tanks`.
- One shot at a tank takes about 1-30 ms, because up to 120 fragments are followed.
- One shot takes about 1-5 ms for shells and HEAT and about 10 ms per layer for long rods, so don't run `estimate` for rods during play.

## How far to trust each part

| Part | Level | Evidence |
|---|---|---|
| AP / APC / tungsten-core limits, slope, hardness, cast plate | **Validated** | 287 US ballistic limits; about 4 % median error on held-out rows. German 88 mm, not in the data, within 8 % |
| Long rods, tungsten | **Validated** | Published equation (3.3 % scatter); within 8 % of a separate 1992 fit |
| HEAT against standoff | **Validated** for one charge | Within 10 % of six measured points out to 135 cm; 16 % too deep at 178 cm |
| Drag and gravity | **Validated** in part | Measured M79 drag coefficient within 4 %; 88 mm velocity decay within 2 % |
| Shot-to-shot scatter | Data-based | 4.2 % in V50, estimated from the report's standard errors |
| Shatter chance and cost | Data-based, rough | Breakup notes in the same report. See the limits below |
| Rod length and speed in the plate | Literature | Alekseevskii-Tate, tied to the long-rod equation |
| Long rods, DU and steel | Literature | Published coefficients, not cross-checked |
| Speed after perforation | Literature | Recht-Ipson energy balance, not checked against firings |
| Fragments behind armour | **Plausible** | Energy is conserved; count, size and cone are assumptions |
| Spaced armour | **Plausible** | Chains the models above. Losing the cap at the first plate is assumed |
| Composite and reactive armour | **Plausible** | You supply the equivalent thickness; nothing is predicted |
| Other materials | Mixed | See [Materials](#materials) |
| Flawed or face-hardened plate | **Plausible** | Only a `quality` multiplier |
| Ricochet angles | **Game data** | War Thunder values. They only label shots that have already failed |
| HEAT scatter | **Assumed** | 10 % |
| Tank sizes and weights | Literature | Compared with published figures, see [Tanks](#tanks) |
| Tank armour until about 1965 | Approximate | Usual published thicknesses and angles, simplified to flat plates |
| Composite armour of newer tanks | **Estimates** | The real values are secret |
| Places of crew, ammo, fuel and electronics | **Plausible** | Typical places for each kind of tank, not measured from drawings |
| How far fragments go through steel and people | Rough | Fits two usual test fragments within 15 %; drag of a steel ball in gelatin |
| Fire, explosions, broken parts, who can still fight | **Assumed** | Guesses, chosen to be believable |

## Shell model

`ln(V50 √(m/d³))` is linear in ln(t/d), slope, hardness, casting and breakup, with separate thickness and slope terms for AP, APC and tungsten-core shells and a small offset per shell design. It is fitted by Bayesian linear regression, repeated while trusting rows with big errors less. The error bars are approximate: about a quarter narrower than full sampling gives. `shared/ap_model.json` holds the means and 100 random draws, so the game needs no Python.

What the data shows:

- V50 grows as thickness to the power 0.89 (AP), 0.81 (APC) and 0.64 (tungsten core), close to the Army's own 0.85, 0.78 and 0.65.
- Cast armour has a V50 about 5 % below rolled.
- Very hard plate (above about 350 BHN) gets weaker again.
- Slope raises V50 **more** for thin plate than for thick plate, relative to calibre. This is the opposite of the common "overmatch" rule of thumb.

Limits of the fit:

- Tested range: 0-70°, 200-400 BHN, and the t/d range stored in the JSON. The simulator adds a warning outside it.
- Limits recorded only as "highest partial" or "lowest complete" were left out, as was one illegible value.
- The Army criterion counts light through the plate as a perforation, so results are slightly generous compared with criteria that need the shell to pass through.
- Shatter is averaged over many shell batches. Real single-batch shatter gaps were sharper than the shallow dip this model gives.
- Shell masses and core sizes for M79, T33, M93 and M304 are from published sources. The others are nominal values; each shell's offset absorbs the error.

## Materials

```python
from armoursim import make_layer
layers = [make_layer("fibreglass", 50, gap_behind_mm=100), make_layer("titanium_6al4v", 40), make_plate(40)]
simulate(m62, layers)["layers"]   # what happened to each material
```

`shared/materials.json` has 60 materials:

- **Metals:** `armour_steel`, `mild_steel`, `stainless_steel_304`, `cast_iron`, `aluminium_2024`, `aluminium_5083`, `aluminium_6061`, `aluminium_7039`, `aluminium_7075`, `titanium`, `titanium_6al4v`, `magnesium_az31b`, `beryllium`, `copper`, `brass`, `nickel`, `zinc`, `tin`, `lead`, `molybdenum`, `tantalum`, `tungsten_alloy`, `depleted_uranium`, `silver`, `gold`
- **Ceramics and glass:** `alumina`, `silicon_carbide`, `boron_carbide`, `titanium_diboride`, `tungsten_carbide`, `glass`
- **Plastics and rubber:** `polycarbonate`, `plexiglas`, `nylon`, `polyethylene`, `teflon`, `polystyrene`, `pvc`, `polyurethane`, `epoxy`, `rubber`
- **Composites:** `fibreglass`, `aramid_kevlar`, `polyethylene_fibre`, `carbon_fibre`, `phenolic_resin`
- **Concrete, rock, ground, ice and wood:** `concrete`, `reinforced_concrete`, `high_strength_concrete`, `granite`, `basalt`, `limestone`, `sandstone`, `volcanic_tuff`, `sand`, `dry_soil`, `wet_clay`, `frozen_soil`, `ice`, `plywood`

### How each kind of layer stops a shot

| Layer | Shells | Long rods | HEAT |
|---|---|---|---|
| Metals, plastics, composites | Changed to mm of armour steel with Tate's (1986) hole-opening pressure, plus the effort of pushing heavy or soft material aside | Same erosion model as steel, with the material's own density and resistance | Density law |
| Glass and ceramics | A fixed factor: glass from tests, ceramics a **guess**. Hard ceramics always break the shell | Resistance from published rod tests on alumina; the others are read from ranges | Density law |
| Concrete | Forrestal et al. (1993), with the NDRC formula for the back of the wall breaking out | As above | Density law |
| Rock, soil, ice, wood | Young's equations (Sandia, 1997) | As above | Density law |

### What `result["layers"]` says about each layer

| Value | Meaning | Trust |
|---|---|---|
| `shock_pressure_gpa`, `compression_percent` | Highest pressure and squeeze right after the hit | Good for the 34 materials with `"shock_data": "measured"`; approximate for the other 26 |
| `hole_pressure_gpa` | Pressure at the bottom of the hole while it gets deeper | Approximate |
| `shock_temperature_c`, `after_shock_temperature_c` | Temperature while squeezed, and once the pressure is gone | Reasonable for shells. Under a HEAT jet the squeezed temperature is probably too high |
| `hole_temperature_c`, `melted_percent`, `heat_effect` | Thin skin around the hole, not the whole plate. Some materials soften, burn or break down instead of melting | Rough |
| `stiffness_gpa`, `elastic_stretch_percent`, `elastic_limit_gpa`, `springs_back` | How springy it is, and whether this hit was soft enough to spring back | Handbook values |
| `breakage` | bends and tears, cracks, shatters, splits into layers, or crumbles | Rough; the limits between them are my choice |
| `fragment_size_mm`, `broken_radius_mm`, `back_breaks_off` | Piece size (Grady 1988), damaged area, and whether the back face flies off | Rough, not checked against tests |

These values describe the damage. They do not weaken the plate for the next shot.

### Compared with tests

| Test | Result |
|---|---|
| 5083 aluminium, .30 and .50 AP bullets | Typical error in V50 within 15 %, worst 30 %. A twelfth row was left out because its scanned value looks misread (51 % off) |
| 76 mm AP into concrete | Speed needed within 15 % on all 12 shots read off the graph |
| Titanium against tungsten rods | Weight saving over steel within 15 % at 1500 and 2000 m/s |
| THOR fragments, 1961-63 | Magnesium, 2024 aluminium, polycarbonate, plexiglas, glass and fibreglass inside the tested range |
| THOR fragments, copper, lead, cast iron, titanium | **Poor match**: the tests change a lot with thickness, the model hardly does |
| Lead melting | Within 15 % of the 25.6 GPa where melted lead was found |
| HEAT through 2-4 ft of soil | **Not matched**: real jets lost less in deep soil than the density law says, so soil is too protective here |

Strength, toughness, heat and stiffness values are typical handbook figures entered from general knowledge, not copied from one source. Real alloys, concretes and soils vary a lot. Shock data marked `estimated` is also from general knowledge or borrowed from a similar material.

Not included: burning after the hit, vaporised material, ceramic tile size and backing, fibre direction, and shells or rods tumbling. Because of the last one, depths in soil and very soft materials are upper limits.

## Tanks

`shared/tanks.json` has a short description of every tank: hull, turret, gun, crew, and where the fuel and ammo are. `tanks.py` turns it into plates, parts and people and makes sure everything fits inside. `shared/human.json` is the person: body, 19 organs and bones, and the legs for sitting and standing.

After changing one of these files, build the tanks for the game again (from `ml/`), and also run `tests.make_godot_answers`:

```bash
.venv/bin/python -m armoursim.make_game_tanks
```

What happens in a shot (`damage.py`):

1. A straight line finds the plates, tracks and other things outside, in order. They go to `simulate()` as layers.
2. If the shell gets through, what is left of it flies on inside. Everything in its way slows it down.
3. Up to 120 of the biggest fragments fly their own way until armour or something heavy stops them.
4. In a person, a fragment slows down like in ballistic gelatin and hurts every organ it still reaches. Below 65 m/s it doesn't get through skin.
5. Ammo can explode and fuel can burn. Ammo behind blow-out doors burns without hurting the crew. Fire extinguishers can stop a fire.
6. The tank can move if a driver, the engine, the gears and the tracks still work. It can fire if the gun and someone who can aim are fine.

How good the numbers are:

- Length and width are within 3.5 % of the published figures for 67 of the 71 tanks that were compared. The others are mostly other versions of the same tank. Heights are to the turret roof, so tanks with a high cupola look lower than in most tables.
- As a check on the armour, all of it together should weigh a believable share of the tank. It is between about 20 % and 70 % for all of them, and about half for most medium and heavy tanks.
- Plate thicknesses were compared with the [War Thunder wiki](https://wiki.warthunder.com/ground) for the tanks with plain steel armour: 200 of 249 were within 15 % (or 3 mm). After that the S35, IS-3, T-55, M48 and Chieftain were changed, but only where another source or the way the plate was measured agreed. The rest are often other versions of the same tank, or curved armour that has no single thickness. Angles and turret shapes are simplified and were not checked. Curved armour is made of flat plates.
- The upper front of the T-64A (80 mm steel, 105 mm glass fibre, 20 mm steel), T-72A (60, 105, 50) and T-80B (60, 105, 45) is shot through layer by layer. This gives 11-14 % less protection than published: T-64A 295 mm against rods and 395 mm against HEAT (published 330 and 450), T-72A 320 and 420 mm (published 360-400 and 490). The T-80B layers come from a forum post and have nothing to compare with.
- Other composite armour is given as the steel it is worth, from the front or the side. For tanks that normally have reactive armour it is counted in, but it never gets used up.

## Not modelled

Yaw, plate edges and weld seams, repeated hits, long rods against moving or reactive plates, explosive filler, HEAT fuze failure at steep angles, and wind. For tanks: turrets that turn, fragments when the shell doesn't get through, second fragments from things inside, pressure and burns, and active protection systems (they are shown, but don't stop anything).

## Sources

- Shell data: Bell & Hulbert (1958), [DTIC AD0301343](https://archive.org/details/DTIC_AD0301343), table 3, transcribed by eye to `ml/data/processed/ballistic_limits.csv` with page numbers.
- 88 mm tables: Bird & Livingston (2001) and others, quoted by [Wikipedia](https://en.wikipedia.org/wiki/8.8_cm_KwK_36).
- Long rods: W. Odermatt, [equation](https://www.longrods.ch/perfeq.php), [working length](https://www.longrods.ch/wlength.php), [Lanz & Odermatt 1992](https://www.longrods.ch/down.php). `P` is line-of-sight thickness; multiply by cos θ for plate thickness.
- HEAT: [DTIC ADA106198](https://archive.org/details/DTIC_ADA106198). Test points read off figure 1.
- Shell weights and drag factors: [Handbook of Ballistic and Engineering Data for Ammunition, vol. 2](https://archive.org/details/HandbookOfBallisticAndEngineeringDataForAmmunitionVol2).
- Tungsten cores: [M304 discussion](https://community.battlefront.com/topic/1107-data-on-90mm-hvap-tungsten-core/); sources differ by 1-3 mm on core diameter.
- Aluminium: [DTIC AD0309708](https://archive.org/details/DTIC_AD0309708). Fragments: THOR, [AD0322781](https://archive.org/details/DTIC_AD0322781) (metals) and [AD0336461](https://archive.org/details/DTIC_AD0336461) (non-metals).
- Titanium: [Gooch, US Army Research Laboratory](https://cdn.ymaws.com/titanium.org/resource/resmgr/2005_2009_papers/Gooch_Final_2007.pdf); figures taken from search summaries, not the full paper.
- Concrete: [Forrestal et al. (1993)](https://www.osti.gov/biblio/6721599). Soil, rock and ice: [Young, SAND97-2426](https://www.osti.gov/biblio/562498). HEAT through soil: [DTIC AD0012951](https://archive.org/details/DTIC_AD0012951).
- Shock data: [LASL Shock Hugoniot Data](https://archive.org/details/LASL_Shock_Hugoniot_Data), read from the scan by a script.
- Drag tables: G1 and G7 from the [ballistics-engine](https://docs.rs/crate/ballistics-engine/0.32.0) package.
- Tank sizes, weights, crews and engines: the fact boxes of the Wikipedia articles about each tank, read in December 2026.
- Armour thicknesses to compare with: [War Thunder wiki](https://wiki.warthunder.com/ground), read in December 2026. It is a game, so it is not proof on its own.
- T-64A and T-72A armour layers and strength: [Tankograd, T-72 part 2](https://thesovietarmourblog.blogspot.com/2017/12/t-72-part-2.html). T-80B layers: [War Thunder forum](https://forum.warthunder.com/t/making-russian-tank-protection-more-realistic/14125).
- 76 mm against the Panther: [DTIC AD1045347](https://archive.org/details/DTIC_AD1045347).

`full_calibre.py` and `drag.py` are the earlier, simpler models. They remain as independent checks and for the ricochet label.
