# makes the meshes for the tanks: wheels, tracks, gun barrels, round turrets and all simple shapes
# many shapes are put together into one mesh, that is much faster to draw. Lengths in m
extends RefCounted

# --- one mesh from many shapes ---

var points = PackedVector3Array()
var normals = PackedVector3Array()
var colors = PackedColorArray()

# shape is [points, normals], see below
func add(shape, place, color):
	points.append_array(place * shape[0])
	# stretched shapes need this or the light is wrong
	normals.append_array(Transform3D(place.basis.inverse().transposed(), Vector3.ZERO) * shape[1])
	var more = PackedColorArray()
	more.resize(shape[0].size())
	more.fill(color)
	colors.append_array(more)

func commit(mesh = null):
	mesh = mesh if mesh != null else ArrayMesh.new()
	if points.is_empty():
		return mesh
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

# the list from tank_details.gd, only the ones that belong there
static func from_details(details, where):
	var all = new()
	var small = Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3.ZERO)
	for shape in details:
		if shape["where"] != where:
			continue
		if shape.has("mesh"):
			all.add(simple(shape["mesh"]), small * shape["place"], shape["color"])
		else:
			all.add(plate(shape["points"], shape["thick"]), small, shape["color"])
	return all.commit()

# --- simple shapes ---

static var made = {}

# all are 1 wide, long or have a radius of 1
static func simple(name):
	if made.has(name):
		return made[name]
	var shape
	if name == "box":
		shape = plate(PackedVector3Array([Vector3(-0.5, 0.5, -0.5), Vector3(0.5, 0.5, -0.5), Vector3(0.5, 0.5, 0.5), Vector3(-0.5, 0.5, 0.5)]), Vector3(0, -1, 0))
	elif name == "ball":
		var rows = []
		for i in range(7):
			var a = PI * i / 6 - PI / 2
			rows.append([cos(a), sin(a)])
		shape = turned(rows, 14, true)
	elif name == "rivet":
		shape = turned([[1.0, 0.0], [0.7, 1.0], [0.0, 1.0]], 6)
	else:
		var end = float(name.split(":")[1])
		shape = turned([[0.0, -0.5], [1.0, -0.5], [end, 0.5], [0.0, 0.5]], 18)
	made[name] = shape
	return shape

static func triangle(shape, a, b, c, na, nb, nc):
	# clockwise when you look at the outside
	if (b - a).cross(c - a).dot(na + nb + nc) > 0:
		shape[0].append_array([a, c, b])
		shape[1].append_array([na, nc, nb])
	else:
		shape[0].append_array([a, b, c])
		shape[1].append_array([na, nb, nc])

# flat sheet: the corners and how thick it is
static func plate(corners, thick):
	var shape = [PackedVector3Array(), PackedVector3Array()]
	var middle = Vector3.ZERO
	for p in corners:
		middle += p / corners.size()
	var n = Vector3.ZERO
	for i in range(corners.size()):
		n += (corners[i - 1] - middle).cross(corners[i] - middle)
	n = n.normalized() * (-1 if n.dot(thick) > 0 else 1)
	for i in range(corners.size()):
		var a = corners[i - 1]
		var b = corners[i]
		if a.distance_to(b) < 1e-5:
			continue
		triangle(shape, middle, a, b, n, n, n)
		triangle(shape, middle + thick, a + thick, b + thick, -n, -n, -n)
		var side = (b - a).cross(thick).normalized()
		if side.dot((a + b) / 2 - middle) < 0:
			side = -side
		triangle(shape, a, b, b + thick, side, side, side)
		triangle(shape, a, b + thick, a + thick, side, side, side)
	return shape

# turned like on a lathe around the y axis, rows are [radius, height] from the bottom to the top
static func turned(rows, count, smooth = false):
	var shape = [PackedVector3Array(), PackedVector3Array()]
	for i in range(1, rows.size()):
		var a = Vector2(rows[i - 1][0], rows[i - 1][1])
		var b = Vector2(rows[i][0], rows[i][1])
		var flat = Vector2(b.y - a.y, a.x - b.x).normalized()
		var na = a.normalized() if smooth else flat
		var nb = b.normalized() if smooth else flat
		for j in range(count):
			var u = Vector3(cos(TAU * j / count), 0, sin(TAU * j / count))
			var v = Vector3(cos(TAU * (j + 1) / count), 0, sin(TAU * (j + 1) / count))
			var up = Vector3.UP
			if a.x > 1e-5:
				triangle(shape, u * a.x + up * a.y, v * a.x + up * a.y, v * b.x + up * b.y, u * na.x + up * na.y, v * na.x + up * na.y, v * nb.x + up * nb.y)
			if b.x > 1e-5:
				triangle(shape, u * a.x + up * a.y, v * b.x + up * b.y, u * b.x + up * b.y, u * na.x + up * na.y, v * nb.x + up * nb.y, u * nb.x + up * nb.y)
	return shape

# --- wheels ---

# the outside of the wheel looks along y. The first surface is rubber or bare metal, the second is painted
static func wheel(kind, r, width):
	var h = width / 2
	var rubber = new()
	var paint = new()
	var here = Transform3D.IDENTITY
	var white = Color.WHITE
	var at = func(angle, far, height, size): return Transform3D(Basis(Vector3.UP, -angle) * Basis.from_scale(size), Vector3(cos(angle) * far, height, sin(angle) * far))
	var edge = 0.94 if kind in ["steel", "drive", "guide"] else 0.8
	if kind == "roller":
		edge = 0.72
	var ring = paint if kind in ["steel", "drive"] else rubber
	ring.add(turned([[r * edge, -h], [r * 0.97, -h], [r, -h + r * 0.04], [r, h - r * 0.04], [r * 0.97, h], [r * edge, h]], 28), here, white)
	paint.add(turned([[0.0, -h * 0.7], [r * edge, -h * 0.7]], 20), here, white)
	var bolts = 0
	var deep = min(h * 0.55, 0.075)
	if kind == "drive":
		paint.add(turned([[r * edge, h], [r * 0.72, h], [r * 0.62, h - deep], [r * 0.4, h - deep], [r * 0.34, h + 0.01], [r * 0.2, h + 0.03], [0.0, h + 0.03]], 28), here, white)
		var teeth = int(TAU * r / 0.15)
		for i in range(teeth):
			for side in [-0.6, 0.75]:
				rubber.add(simple("box"), at.call(TAU * i / teeth, r + 0.02, h * side, Vector3(0.07, 0.03, 0.05)), white)
		for i in range(8):
			rubber.add(simple("tube:1.00"), at.call(TAU * i / 8, r * 0.52, h - deep, Vector3(r * 0.075, 0.012, r * 0.075)), white)
		bolts = 10
	elif kind == "guide" or kind == "spokes":
		# open between the spokes
		var count = 6 if kind == "guide" else 5
		rubber.add(turned([[r * edge, h - deep * 1.5], [0.0, h - deep * 1.5]], 24), here, white)
		paint.add(turned([[r * edge, h - 0.004], [r * (edge - 0.14), h - 0.004], [r * (edge - 0.17), h - deep * 1.5]], 28), here, white)
		for i in range(count):
			var angle = TAU * (i + 0.5) / count
			paint.add(simple("box"), at.call(angle, r * 0.48, h - deep * 0.9, Vector3(r * 0.6, deep * 1.3, r * 0.2)), white)
			paint.add(simple("box"), at.call(angle, r * 0.46, h - deep * 0.2, Vector3(r * 0.5, deep * 0.5, r * 0.06)), white)
		paint.add(turned([[r * 0.32, h - deep * 1.5], [r * 0.3, h], [r * 0.2, h + 0.025], [0.0, h + 0.025]], 18), here, white)
		bolts = 6
	elif kind == "holes":
		paint.add(turned([[r * edge, h - 0.005], [r * 0.74, h - 0.005], [r * 0.7, h - deep * 0.7], [r * 0.36, h - deep * 0.5], [r * 0.3, h], [r * 0.2, h + 0.03], [0.0, h + 0.03]], 28), here, white)
		for i in range(8):
			var angle = TAU * (i + 0.5) / 8
			rubber.add(simple("tube:1.00"), at.call(angle, r * 0.54, h - deep * 0.58, Vector3(r * 0.085, 0.016, r * 0.085)), white)
			paint.add(simple("box"), at.call(TAU * i / 8, r * 0.54, h - deep * 0.45, Vector3(r * 0.36, deep * 0.5, 0.018)), white)
		bolts = 8
	elif kind == "steel":
		paint.add(turned([[r * edge, h - 0.01], [r * 0.8, h - deep], [r * 0.4, h - deep], [r * 0.34, h], [r * 0.2, h + 0.03], [0.0, h + 0.03]], 28), here, white)
		for i in range(8):
			paint.add(simple("box"), at.call(TAU * i / 8, r * 0.6, h - deep * 0.7, Vector3(r * 0.5, deep * 0.8, 0.022)), white)
		bolts = 8
	elif kind == "roller":
		paint.add(turned([[r * edge, h - 0.008], [r * 0.4, h - 0.025], [r * 0.34, h + 0.01], [0.0, h + 0.01]], 16), here, white)
	else:
		# pressed steel, deeper in the middle
		paint.add(turned([[r * edge, h - 0.006], [r * 0.73, h - 0.006], [r * 0.6, h - deep], [r * 0.38, h - deep * 1.1], [r * 0.32, h - 0.004], [r * 0.22, h + 0.03], [0.0, h + 0.03]], 28), here, white)
		for i in range(10):
			rubber.add(simple("rivet"), at.call(TAU * i / 10, r * 0.67, h - deep * 0.55, Vector3(r * 0.022, 0.014, r * 0.022)), white)
		bolts = 8
	for i in range(bolts):
		paint.add(simple("rivet"), at.call(TAU * i / bolts, r * 0.26, h + 0.008, Vector3(r * 0.028, 0.022, r * 0.028)), white)
	return paint.commit(rubber.commit())

# one piece of the track, y looks at the wheels
static func link(long, width, pads):
	var all = new()
	var white = Color.WHITE
	var put = func(place, size): all.add(simple("box"), Transform3D(Basis.from_scale(size), place), white)
	put.call(Vector3.ZERO, Vector3(long * 0.8, 0.03, width * 0.96))
	if pads:
		# rubber blocks
		for side in [-1, 1]:
			put.call(Vector3(0, -0.022, side * width * 0.24), Vector3(long * 0.72, 0.034, width * 0.42))
	else:
		put.call(Vector3(-long * 0.2, -0.022, 0), Vector3(long * 0.14, 0.03, width))
		put.call(Vector3(long * 0.22, -0.022, 0), Vector3(long * 0.14, 0.03, width * 0.7))
	for side in [-1, 1]:
		# the pins at both ends
		put.call(Vector3(long * 0.46, 0, side * width * 0.3), Vector3(long * 0.24, 0.036, width * 0.22))
	# the horn that keeps it on the wheels
	put.call(Vector3(0, 0.05, 0), Vector3(long * 0.35, 0.075, 0.035))
	return all.commit()

# --- guns ---

# the barrel goes along y from 0 to its length
static func barrel(kind, d, long):
	var rows
	var r = max(d * 0.85, 0.014)
	if d < 0.02:
		# machine gun with a thick jacket
		rows = [[0.0, 0.0], [0.034, 0.0], [0.034, long * 0.6], [0.018, long * 0.62], [0.018, long]]
	elif kind == "step":
		rows = [[0.0, 0.0], [r * 1.5, 0.0], [r * 1.45, long * 0.16], [r * 1.18, long * 0.17], [r * 1.14, long * 0.46], [r * 0.95, long * 0.47], [r * 0.86, long]]
	elif kind == "sleeve":
		# a sleeve against heat, held together by rings
		rows = [[0.0, 0.0], [r * 1.12, 0.0]]
		for share in [0.2, 0.44, 0.7, 0.93]:
			for row in [[1.08, -0.05], [1.18, -0.045], [1.18, 0.045], [1.05, 0.05]]:
				rows.append([r * row[0], long * share + row[1]])
		rows.append([r * 0.95, long - d * 0.3])
	else:
		rows = [[0.0, 0.0], [r * 1.35, 0.0], [r * 1.25, long * 0.12], [r * 1.08, long * 0.35], [r * 0.9, long * 0.75], [r * 0.86, long - d * 1.3], [r * 1.02, long - d * 1.2], [r * 1.02, long]]
	rows.append([rows[-1][0], long])
	rows.append([d * 0.45, long])
	return turned(rows, 20)

# what sits at the end, y is along the gun. Dark parts are their own colour
static func muzzle(kind, d):
	var all = new()
	var white = Color.WHITE
	var dark = Color(0.04, 0.045, 0.05, 0.0)
	var here = Transform3D.IDENTITY
	if kind == "cross":
		all.add(turned([[0.0, -d], [d * 1.05, -d], [d * 1.05, d * 0.2], [0.0, d * 0.2]], 18), here, white)
		all.add(simple("tube:1.00"), Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0)) * Basis.from_scale(Vector3(d * 1.0, d * 4.6, d * 1.0)), Vector3(0, d * 0.8, 0)), white)
		for side in [-1, 1]:
			all.add(simple("tube:1.00"), Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0)) * Basis.from_scale(Vector3(d * 0.75, 0.01, d * 0.75)), Vector3(0, d * 0.8, side * d * 2.3)), dark)
	elif kind == "slots":
		all.add(turned([[0.0, -d * 2.6], [d * 1.15, -d * 2.6], [d * 1.15, d * 1.4], [d * 0.5, d * 1.4]], 18), here, white)
		for i in range(5):
			all.add(turned([[d * 1.17, d * (i * 0.65 - 2.0)], [d * 1.17, d * (i * 0.65 - 1.75)]], 18), here, dark)
	else:
		# one or two big rings with openings at the sides
		var rows = [[0.0, -d * 1.4], [d * 1.0, -d * 1.4], [d * 1.35, -d * 0.7], [d * 1.35, -d * 0.35], [d * 0.85, -d * 0.3]]
		if kind == "double":
			rows += [[d * 0.85, d * 0.3], [d * 1.3, d * 0.4]]
		else:
			rows += [[d * 0.85, d * 0.6], [d * 1.3, d * 0.7]]
		rows += [[d * 1.35, d * 1.2], [d * 1.2, d * 1.4], [d * 0.5, d * 1.4]]
		all.add(turned(rows, 20), here, white)
		for side in [-1, 1]:
			all.add(simple("box"), Transform3D(Basis.from_scale(Vector3(d * 0.8, d * 0.5, d * 0.1)), Vector3(0, 0, side * d * 0.85)), dark)
	all.add(simple("tube:1.00"), Transform3D(Basis.from_scale(Vector3(d * 0.5, 0.006, d * 0.5)), Vector3(0, d * 1.4, 0)), dark)
	return all.commit()

# --- round turrets ---

# a cast turret is made of flat plates for the solver, but it looks round.
# rings are the same corners at every height from the bottom to the top. Returns [points, normals]
static func cast(rings):
	var count = rings[0].size()
	var finer = 3
	# first more corners around every ring
	var smooth = []
	for ring in rings:
		var line = []
		for i in range(count):
			var a = ring[i - 1]
			var b = ring[i]
			var c = ring[(i + 1) % count]
			var d = ring[(i + 2) % count]
			for j in range(finer):
				line.append(b.cubic_interpolate(c, a, d, j / float(finer)))
		smooth.append(line)
	# then more rings between them, bent outwards a bit
	var rows = []
	for i in range(smooth.size() - 1):
		for step in range(4):
			var line = []
			for j in range(count * finer):
				var b = smooth[i][j]
				var c = smooth[i + 1][j]
				var a = smooth[i - 1][j] if i > 0 else b - (c - b)
				var d = smooth[i + 2][j] if i + 2 < smooth.size() else c + (c - b)
				line.append(b.cubic_interpolate(c, a, d, step / 4.0))
			rows.append(line)
	rows.append(smooth[-1])
	# the edge of the roof is round too
	var middle = Vector3.ZERO
	for p in smooth[-1]:
		middle += p / smooth[-1].size()
	for row in [[0.93, 0.022], [0.8, 0.034], [0.5, 0.04]]:
		rows.append(smooth[-1].map(func(p): return middle.lerp(p, row[0]) + Vector3(0, row[1], 0)))
	middle.y += 0.042
	var width = count * finer
	var ways = []
	for i in range(rows.size()):
		var line = []
		for j in range(width):
			var around = rows[i][(j + 1) % width] - rows[i][j - 1]
			var up = rows[min(i + 1, rows.size() - 1)][j] - rows[max(i - 1, 0)][j]
			var n = around.cross(up).normalized()
			if n.dot(rows[i][j] - middle + Vector3(0, 0.4, 0)) < 0:
				n = -n
			line.append(n)
		ways.append(line)
	var shape = [PackedVector3Array(), PackedVector3Array()]
	for i in range(rows.size() - 1):
		for j in range(width):
			var k = (j + 1) % width
			triangle(shape, rows[i][j], rows[i][k], rows[i + 1][k], ways[i][j], ways[i][k], ways[i + 1][k])
			triangle(shape, rows[i][j], rows[i + 1][k], rows[i + 1][j], ways[i][j], ways[i + 1][k], ways[i + 1][j])
	for j in range(width):
		var k = (j + 1) % width
		triangle(shape, middle, rows[-1][j], rows[-1][k], Vector3.UP, ways[-1][j], ways[-1][k])
	return shape
