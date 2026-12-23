# how every tank looks: paint, wheels, hatches, boxes and so on. Only for looks, a shell doesn't notice any of it
# tank_details.gd turns this into shapes
extends RefCounted

# colours that are used more than once
const OLIVE = Color("66683f")
const GREEN = Color("4f6340")
const SAND = Color("b19a6a")
const GREY = Color("565c62")
const YELLOW = Color("ab9560")
const BRITISH = Color("5d5c3d")
const NATO = Color("56684b")
const NATO_BROWN = Color("5a4334")
const NATO_BLACK = Color("26282a")
const RED_BROWN = Color("6b4632")

# what a tank has when nothing else is written below
# paint     main colour
# camo      [kind, colour, colour, size of the spots in m], kinds: spots, soft (sprayed), stripes, pixels, angles
# wheel     dish, holes, spokes, steel or roller, overlap: every second wheel is further outside
# rollers   small wheels under the upper part of the track, without them the track hangs on the big wheels
# springs   what holds the wheels: vvss (Sherman), leaf, arms or none
# mantlet   how the armour around the gun looks: plate, round, bell or boot (only cloth)
# barrel    plain, step or sleeve. muzzle: double, single, slots, cross
# cupola    drum, low, dome or none. loader: round, square or none
# gun_on_top  heavy, light, remote or none
# deck      over the engine: louvres, fans, mesh, big_fans
# exhaust   muffler, pipes, upright, left, grille or none
# rack      behind the turret: bin, basket or none
# boxes     on the track guards, left and right
# extra     things that only few tanks have, see tank_details.gd
const NORMAL = {
	"paint": OLIVE, "camo": null, "wheel": "dish", "overlap": false, "rollers": 3, "springs": "none", "guards": true,
	"mantlet": "plate", "barrel": "plain", "muzzle": "double", "cupola": "low", "loader": "round", "gun_on_top": "none",
	"deck": "louvres", "exhaust": "muffler", "rack": "none", "boxes": [1, 1], "lamps": 2, "smoke": 0, "antennas": 1,
	"rivets": false, "tools": true, "cable": false, "log": false, "rails": false, "spare": "none", "mark": "", "extra": []}

const WW1 = {"rivets": true, "wheel": "roller", "rollers": 0, "cupola": "none", "loader": "none", "boxes": [0, 0], "lamps": 0, "antennas": 0,
	"tools": false, "guards": false, "exhaust": "none"}
const SOVIET = {"paint": GREEN, "lamps": 1, "exhaust": "pipes", "deck": "mesh", "rails": true, "cable": true}
const GERMAN = {"paint": YELLOW, "camo": ["soft", Color("5f6b41"), Color("6e4a34"), 1.1], "cupola": "drum", "barrel": "step", "cable": true, "mark": "cross", "deck": "fans"}
const AMERICAN = {"paint": OLIVE, "springs": "vvss", "wheel": "spokes", "rollers": 0, "mantlet": "round", "gun_on_top": "heavy", "mark": "star", "exhaust": "grille", "boxes": [0, 0]}
const ENGLISH = {"paint": BRITISH, "loader": "square", "rack": "bin", "mark": ""}
const JAPANESE = {"paint": Color("7d7148"), "camo": ["spots", Color("4d5a36"), Color("5e3f2c"), 1.0], "rivets": true, "springs": "leaf", "cupola": "drum", "mark": "sun"}
# soviet tanks after the war
const FLAT = {"paint": Color("56653f"), "lamps": 1, "rollers": 0, "wheel": "spokes", "mantlet": "boot", "barrel": "plain", "cupola": "low", "gun_on_top": "heavy",
	"deck": "mesh", "exhaust": "left", "boxes": [3, 2], "log": true, "rails": true, "cable": true, "spare": "none", "extra": ["board"]}
const NEW = {"paint": NATO, "rollers": 0, "mantlet": "plate", "barrel": "sleeve", "gun_on_top": "light", "smoke": 4, "antennas": 2, "deck": "big_fans",
	"exhaust": "grille", "rack": "basket", "boxes": [0, 0], "cable": true, "loader": "round"}

const TANKS = {
	# --- first world war ---
	"mark_iv": [WW1, {"paint": Color("6b5b40"), "extra": ["beam_rails"]}],
	"whippet": [WW1, {"paint": Color("6b5b40"), "extra": ["mud_chutes"], "exhaust": "side"}],
	"renault_ft": [WW1, {"paint": Color("8a7a4c"), "camo": ["spots", Color("4d6040"), Color("5c4030"), 1.0], "cupola": "dome", "rollers": 5, "exhaust": "side", "extra": ["tail", "visor_box"], "springs": "leaf"}],
	"schneider": [WW1, {"paint": Color("80805a"), "camo": ["spots", Color("a08a55"), Color("56503a"), 1.3], "extra": ["prow", "roof_box", "tail"]}],
	"saint_chamond": [WW1, {"paint": Color("7d8468"), "camo": ["spots", Color("a08c58"), Color("4f5d42"), 1.4], "extra": ["round_cabs", "roof_box"]}],
	"a7v": [WW1, {"paint": Color("8b8468"), "camo": ["spots", Color("5a6a48"), Color("7a4a34"), 1.5], "mark": "cross", "cupola": "none", "deck": "none", "extra": ["ball_guns", "side_doors"]}],
	# --- between the wars ---
	"t26": [SOVIET, {"rivets": true, "springs": "leaf", "wheel": "roller", "rollers": 4, "exhaust": "muffler", "boxes": [1, 1], "extra": ["frame_antenna"]}],
	"bt7": [SOVIET, {"wheel": "holes", "rollers": 0, "boxes": [1, 1], "extra": ["rear_bin"], "rails": false, "exhaust": "pipes", "rivets": true}],
	"t28": [SOVIET, {"wheel": "roller", "rollers": 4, "extra": ["frame_antenna", "side_guard"], "boxes": [1, 1], "exhaust": "pipes"}],
	"char_b1": [{}, {"paint": Color("5b6b4c"), "camo": ["spots", Color("6f5a3c"), Color("8a7c50"), 1.6], "cupola": "dome", "loader": "none", "wheel": "roller", "rollers": 0, "rivets": true, "guards": false, "boxes": [0, 0], "lamps": 1, "extra": ["side_doors", "chain", "visor_box"], "exhaust": "none", "cable": true}],
	"r35": [{}, {"paint": Color("5b6b4c"), "camo": ["spots", Color("6f5a3c"), Color("8a7c50"), 1.1], "cupola": "dome", "loader": "none", "wheel": "dish", "springs": "leaf", "extra": ["tail", "visor_box"], "exhaust": "side", "lamps": 1, "boxes": [0, 1], "rollers": 3}],
	"s35": [{}, {"paint": Color("5b6b4c"), "camo": ["spots", Color("8a7c50"), Color("6f5a3c"), 1.3], "cupola": "dome", "loader": "none", "wheel": "roller", "springs": "none", "extra": ["side_guard", "visor_box"], "lamps": 1, "boxes": [0, 1], "rollers": 2}],
	"pz2": [GERMAN, {"paint": GREY, "camo": null, "springs": "leaf", "rollers": 4, "mantlet": "round", "barrel": "plain", "extra": ["visor_plate"], "loader": "none", "deck": "louvres"}],
	"pz38t": [GERMAN, {"paint": GREY, "camo": null, "springs": "leaf", "wheel": "dish", "rollers": 2, "rivets": true, "barrel": "plain", "extra": ["visor_plate", "bow_gun"], "deck": "louvres"}],
	# --- second world war ---
	"pz3": [GERMAN, {"paint": GREY, "camo": null, "mantlet": "round", "rollers": 3, "rack": "bin", "spare": "front", "extra": ["visor_plate", "bow_gun"], "deck": "louvres"}],
	"pz4": [GERMAN, {"mantlet": "round", "springs": "leaf", "rollers": 4, "rack": "bin", "spare": "front", "extra": ["visor_plate", "bow_gun"], "deck": "louvres"}],
	"stug3": [GERMAN, {"mantlet": "bell", "rollers": 3, "loader": "square", "spare": "front", "gun_on_top": "shield", "extra": ["visor_plate"], "deck": "louvres"}],
	"panther": [GERMAN, {"mantlet": "round", "overlap": true, "rollers": 0, "exhaust": "upright", "lamps": 1, "spare": "sides", "extra": ["bow_gun", "rear_boxes", "hull_hatches"], "boxes": [0, 0]}],
	"tiger1": [GERMAN, {"camo": ["soft", Color("6e5b3c"), Color("5f6b41"), 1.3], "overlap": true, "rollers": 0, "exhaust": "shields", "rack": "bin", "spare": "turret", "smoke": 3, "extra": ["visor_plate", "bow_gun", "hull_hatches"], "boxes": [0, 0]}],
	"tiger2": [GERMAN, {"mantlet": "bell", "overlap": true, "wheel": "steel", "rollers": 0, "exhaust": "upright", "lamps": 1, "spare": "turret", "extra": ["bow_gun", "hull_hatches"], "boxes": [0, 0]}],
	"t34": [SOVIET, {"wheel": "holes", "rollers": 0, "mantlet": "round", "cupola": "none", "loader": "big", "extra": ["driver_hatch", "bow_gun", "side_tanks"], "boxes": [1, 0]}],
	"t34_85": [SOVIET, {"wheel": "holes", "rollers": 0, "mantlet": "bell", "cupola": "drum", "extra": ["driver_hatch", "bow_gun", "side_tanks", "roof_fans"], "boxes": [1, 0]}],
	"kv1": [SOVIET, {"wheel": "steel", "rollers": 3, "mantlet": "round", "cupola": "none", "extra": ["driver_visor", "bow_gun", "side_tanks"], "boxes": [1, 1]}],
	"is2": [SOVIET, {"wheel": "steel", "rollers": 3, "mantlet": "round", "cupola": "drum", "gun_on_top": "heavy", "extra": ["driver_visor", "side_tanks"], "boxes": [0, 0]}],
	"is3": [SOVIET, {"wheel": "steel", "rollers": 3, "mantlet": "bell", "cupola": "none", "loader": "big", "gun_on_top": "heavy", "extra": ["side_tanks"], "boxes": [0, 0]}],
	"m3_stuart": [AMERICAN, {"rivets": true, "rollers": 3, "cupola": "drum", "mantlet": "round", "gun_on_top": "light", "extra": ["bow_gun", "visor_plate"], "boxes": [1, 1]}],
	"m3_lee": [AMERICAN, {"rivets": true, "cupola": "drum", "mantlet": "round", "gun_on_top": "none", "extra": ["side_doors", "bow_gun"]}],
	"sherman": [AMERICAN, {"spare": "front", "extra": ["bow_gun", "hull_hatches", "nose", "lifting"]}],
	"firefly": [AMERICAN, {"paint": BRITISH, "spare": "front", "muzzle": "double", "rack": "armour_box", "gun_on_top": "heavy", "extra": ["hull_hatches", "nose", "lifting"], "mark": "star"}],
	"chaffee": [AMERICAN, {"springs": "arms", "wheel": "dish", "rollers": 3, "extra": ["bow_gun", "hull_hatches", "lifting"], "boxes": [1, 1]}],
	"pershing": [AMERICAN, {"springs": "arms", "wheel": "dish", "rollers": 5, "muzzle": "double", "extra": ["bow_gun", "hull_hatches", "lifting"], "boxes": [3, 3]}],
	"matilda2": [ENGLISH, {"paint": Color("c0b088"), "camo": ["angles", Color("8b9ba0"), Color("4d565c"), 1.5], "wheel": "roller", "rollers": 0, "mantlet": "round", "cupola": "drum", "extra": ["mud_chutes_skirt", "nose_boxes"], "rack": "none", "smoke": 2}],
	"valentine": [ENGLISH, {"paint": Color("a8946a"), "wheel": "dish", "rollers": 3, "rivets": true, "springs": "leaf", "mantlet": "round", "rack": "none"}],
	"crusader": [ENGLISH, {"paint": Color("b39c6e"), "camo": ["angles", Color("6e6a4e"), Color("b39c6e"), 1.8], "wheel": "holes", "rollers": 0, "rivets": true, "mantlet": "round", "boxes": [1, 1]}],
	"cromwell": [ENGLISH, {"wheel": "holes", "rollers": 0, "rivets": true, "mantlet": "boot", "extra": ["big_bolts", "bow_gun"], "boxes": [1, 1], "mark": "star"}],
	"churchill": [ENGLISH, {"wheel": "roller", "rollers": 0, "mantlet": "boot", "extra": ["side_doors", "air_boxes", "bow_gun", "visor_plate"], "boxes": [0, 0], "cable": true}],
	"comet": [ENGLISH, {"wheel": "holes", "rollers": 4, "mantlet": "round", "extra": ["bow_gun"], "boxes": [1, 1], "mark": "star"}],
	"ha_go": [JAPANESE, {"rollers": 2, "cupola": "dome", "loader": "none", "extra": ["bow_gun", "round_hull"], "boxes": [0, 0], "lamps": 1, "exhaust": "side"}],
	"chi_ha": [JAPANESE, {"rollers": 3, "extra": ["bow_gun", "ring_antenna"], "boxes": [1, 0], "lamps": 1, "exhaust": "side"}],
	"m13_40": [{}, {"paint": SAND, "camo": ["spots", Color("6e7046"), Color("a07048"), 0.7], "rivets": true, "springs": "leaf", "wheel": "roller", "rollers": 3, "mantlet": "round", "cupola": "none", "extra": ["side_doors"], "exhaust": "side"}],
	# --- cold war ---
	"t55": [FLAT, {}],
	"t62": [FLAT, {"extra": ["board", "shell_hatch"]}],
	"t64": [FLAT, {"wheel": "steel", "rollers": 4, "smoke": 5, "extra": ["board", "gills", "snorkel"], "exhaust": "grille", "barrel": "sleeve"}],
	"t72": [FLAT, {"wheel": "holes", "rollers": 3, "smoke": 6, "extra": ["board", "snorkel"], "barrel": "sleeve"}],
	"t80": [FLAT, {"camo": ["spots", Color("7d7048"), Color("2e3029"), 1.7], "wheel": "dish", "rollers": 4, "smoke": 4, "extra": ["board", "snorkel", "turbine"], "exhaust": "none", "barrel": "sleeve"}],
	"pt76": [FLAT, {"wheel": "holes", "gun_on_top": "none", "muzzle": "slots", "loader": "none", "cupola": "wide", "boxes": [0, 0], "exhaust": "side", "extra": ["wave_board", "water_jets"], "log": false}],
	"m48": [AMERICAN, {"springs": "arms", "wheel": "dish", "rollers": 5, "muzzle": "cross", "cupola": "gun", "gun_on_top": "none", "rack": "basket", "boxes": [3, 3], "extra": ["lifting", "searchlight"], "mark": "star"}],
	"m60": [AMERICAN, {"camo": ["spots", Color("8a7d55"), Color("2c2d28"), 1.6], "springs": "arms", "wheel": "dish", "rollers": 3, "cupola": "gun", "gun_on_top": "none", "rack": "basket", "boxes": [3, 3], "extra": ["lifting", "searchlight"], "mark": ""}],
	"centurion": [ENGLISH, {"paint": Color("55593a"), "wheel": "dish", "rollers": 5, "rack": "basket", "smoke": 6, "gun_on_top": "light", "extra": ["turret_bins"], "boxes": [3, 3], "cable": true}],
	"chieftain": [ENGLISH, {"paint": Color("4e5a38"), "camo": ["stripes", Color("24251f"), Color("24251f"), 1.6], "wheel": "dish", "rollers": 3, "rack": "basket", "smoke": 6, "gun_on_top": "light", "mantlet": "boot", "barrel": "sleeve", "extra": ["turret_bins"], "boxes": [3, 3], "cable": true}],
	"leopard1": [NEW, {"paint": Color("565a40"), "rollers": 4, "mantlet": "round", "barrel": "plain", "mark": "cross", "deck": "louvres", "exhaust": "side_grilles", "wheel": "dish"}],
	"amx13": [{}, {"paint": Color("56603f"), "wheel": "dish", "rollers": 3, "mantlet": "boot", "muzzle": "single", "cupola": "drum", "extra": ["swinging", "spare_wheels"], "exhaust": "side", "boxes": [2, 2], "smoke": 2}],
	"amx30": [NEW, {"paint": Color("505c3e"), "rollers": 5, "mantlet": "round", "cupola": "drum", "deck": "louvres", "smoke": 2, "boxes": [2, 2], "extra": ["searchlight"], "wheel": "dish"}],
	"strv103": [NEW, {"paint": Color("4d5b3c"), "camo": ["angles", Color("6f6a45"), Color("2c3026"), 1.7], "rollers": 2, "smoke": 0, "cupola": "drum", "loader": "square", "mantlet": "boot", "barrel": "plain", "deck": "none", "exhaust": "none", "rack": "none", "extra": ["fence", "cans", "gun_box", "blade"], "guards": true}],
	"type74": [NEW, {"paint": Color("5a5f3c"), "camo": ["spots", Color("6d4f36"), Color("6d4f36"), 1.8], "mantlet": "round", "barrel": "plain", "gun_on_top": "heavy", "smoke": 3, "deck": "louvres", "extra": ["searchlight"], "boxes": [2, 2], "wheel": "dish", "mark": "sun"}],
	"leopard2a4": [NEW, {"rollers": 4, "paint": Color("5b6048"), "smoke": 8, "mark": "cross", "extra": ["heavy_skirts"]}],
	"challenger1": [NEW, {"paint": Color("4e5a38"), "camo": ["stripes", Color("24251f"), Color("24251f"), 1.7], "mantlet": "boot", "smoke": 5, "rollers": 2, "deck": "louvres", "extra": ["rear_drums", "turret_bins"]}],
	# --- modern ---
	"t90": [FLAT, {"camo": ["spots", Color("8f7f52"), Color("2b2d28"), 1.7], "wheel": "holes", "rollers": 3, "smoke": 6, "extra": ["shtora", "wedge_blocks", "front_blocks", "skirt_blocks", "snorkel"], "gun_on_top": "remote", "barrel": "sleeve"}],
	"t14": [NEW, {"paint": Color("4c5a3b"), "wheel": "dish", "rollers": 4, "mantlet": "boot", "gun_on_top": "remote", "cupola": "none", "loader": "none", "smoke": 0, "deck": "louvres", "exhaust": "side_grilles", "extra": ["launch_tubes", "heavy_skirts", "rear_cage", "hull_hatches"], "rack": "none"}],
	"m1a2": [NEW, {"paint": SAND, "deck": "louvres", "smoke": 6, "gun_on_top": "heavy", "rollers": 2, "exhaust": "turbine", "extra": ["heavy_skirts", "blow_out", "second_gun"], "mantlet": "box"}],
	"leopard2a6": [NEW, {"camo": ["spots", NATO_BROWN, NATO_BLACK, 1.8], "rollers": 4, "smoke": 8, "mark": "cross", "extra": ["heavy_skirts", "arrow"], "mantlet": "box"}],
	"challenger2": [NEW, {"paint": Color("a8966c"), "smoke": 5, "rollers": 2, "mantlet": "boot", "deck": "louvres", "extra": ["rear_drums", "turret_bins", "heavy_skirts"]}],
	"leclerc": [NEW, {"camo": ["spots", NATO_BROWN, NATO_BLACK, 1.8], "rollers": 3, "smoke": 7, "extra": ["heavy_skirts", "rear_drums", "turret_bins"], "mantlet": "box", "deck": "louvres"}],
	"merkava4": [NEW, {"paint": Color("938b72"), "rollers": 4, "smoke": 3, "mantlet": "boot", "deck": "front", "exhaust": "right_grille", "extra": ["chains", "rear_door", "trophy", "heavy_skirts"], "gun_on_top": "light", "loader": "none"}],
	"k2": [NEW, {"paint": Color("55633f"), "camo": ["spots", Color("5e4534"), NATO_BLACK, 1.5], "rollers": 3, "smoke": 6, "extra": ["heavy_skirts", "blow_out", "turret_blocks"], "mantlet": "box", "gun_on_top": "heavy"}],
	"type90": [NEW, {"paint": Color("5a5f3c"), "camo": ["spots", Color("6d4f36"), Color("6d4f36"), 1.9], "rollers": 3, "smoke": 4, "extra": ["heavy_skirts"], "gun_on_top": "heavy", "mantlet": "box", "mark": "sun"}],
	"type10": [NEW, {"paint": Color("5a5f3c"), "camo": ["spots", Color("6d4f36"), Color("6d4f36"), 1.9], "rollers": 3, "smoke": 4, "extra": ["heavy_skirts", "turret_bins"], "gun_on_top": "heavy", "mantlet": "box", "mark": "sun"}],
	"type99": [NEW, {"paint": Color("8a8a5c"), "camo": ["pixels", Color("4f5f3e"), Color("5b4a36"), 1.3], "rollers": 4, "smoke": 5, "wheel": "dish", "mantlet": "boot", "gun_on_top": "heavy", "extra": ["arrow", "front_blocks", "heavy_skirts", "rear_drums", "laser"], "deck": "louvres", "mark": ""}],
	"ariete": [NEW, {"camo": ["spots", NATO_BROWN, NATO_BLACK, 1.8], "rollers": 4, "smoke": 4, "extra": ["heavy_skirts"], "mantlet": "box"}],
	"arjun": [NEW, {"paint": Color("a08d5e"), "camo": ["spots", Color("5d6a42"), Color("5d6a42"), 1.9], "rollers": 4, "smoke": 6, "extra": ["heavy_skirts", "turret_bins"], "gun_on_top": "heavy", "mantlet": "box"}],
	"altay": [NEW, {"paint": Color("9a8f6a"), "camo": ["spots", Color("6b5a40"), Color("5d6348"), 1.9], "rollers": 3, "smoke": 8, "extra": ["heavy_skirts", "turret_bins", "blow_out"], "mantlet": "box", "gun_on_top": "remote"}],
	"t84": [FLAT, {"camo": ["pixels", Color("8b8c70"), Color("39432f"), 1.3], "wheel": "dish", "rollers": 4, "smoke": 6, "extra": ["shtora", "turret_blocks", "front_blocks", "skirt_blocks"], "gun_on_top": "remote", "barrel": "sleeve", "log": false}],
}

static func get_look(tank):
	var look = NORMAL.duplicate()
	for more in TANKS.get(tank.get("id", ""), []):
		look.merge(more, true)
	return look
