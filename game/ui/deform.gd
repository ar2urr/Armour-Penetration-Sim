# bends and cracks the armour in the picture where it is hit
# this is only for looks, it uses the results of the simulator but doesn't change them
# everything is in pixels, center is on the line of fire and direction is where the shot goes
extends Object

# how far the front and the back of a layer move, reached goes from 0 to 1 while the shot goes in
# settle goes from 0 to 1 after the hit, then springy materials like rubber go back
static func bend_size(details, thickness, radius, reached, settle):
	var front = 0.0
	var back = 0.0
	var dish = 0.0
	if details["breakage"] == "bends and tears":
		front = 0.45
		back = 0.9
		# thin plates bend as a whole
		dish = 0.8 * max(0.0, 1 - thickness / (4 * radius))
	elif details["breakage"] == "splits into layers":
		front = 0.15
		back = 1.1
		dish = 0.5 * max(0.0, 1 - thickness / (4 * radius))
	elif details["breakage"] == "crumbles":
		# loose ground is thrown out at the front
		front = 0.7
	elif details["breakage"] == "cracks":
		front = 0.1
		back = 0.25
	# soft materials get squeezed more, steel is about 9 %
	var size = radius * clamp(details["compression_percent"] / 9, 0.6, 1.8)
	size *= 1 - settle * clamp(details["elastic_stretch_percent"] / 25, 0.0, 0.9)
	return {"front": front * size * smoothstep(0.0, 0.35, reached), "back": back * size * smoothstep(0.3, 1.0, reached),
			"dish": dish * size * smoothstep(0.0, 0.8, reached)}

# layers that touch each other hold each other in place, so only the outside can bend
static func hold(size, touches_front, touches_back):
	if touches_front:
		size["front"] = 0.0
	if touches_back:
		size["back"] = 0.0
	if touches_front or touches_back:
		size["dish"] = 0.0

# where a line next to the line of fire goes through the edge of the shape, closest to expected
static func edge_at(shape, center, direction, offset, expected):
	var side = direction.orthogonal()
	var best = expected
	var best_distance = INF
	for i in range(shape.size()):
		var a = shape[i - 1] - center
		var b = shape[i] - center
		var a_offset = a.dot(side)
		var b_offset = b.dot(side)
		if (a_offset > offset) == (b_offset > offset):
			continue
		var p = a.lerp(b, (offset - a_offset) / (b_offset - a_offset)).dot(direction)
		if abs(p - expected) < best_distance:
			best_distance = abs(p - expected)
			best = p
	return best

# how much the edge moves along the shot for every pixel to the side, 0 is straight on
static func edge_slope(shape, center, direction, radius, position):
	var a = edge_at(shape, center, direction, -radius, position)
	var b = edge_at(shape, center, direction, radius, position)
	return clamp((b - a) / (2 * radius), -4.0, 4.0)

# extra corners near the hit, because a straight edge can't bend
static func add_corners(shape, center, side, reach, step):
	var result = PackedVector2Array()
	for i in range(shape.size()):
		var a = shape[i - 1]
		var b = shape[i]
		var from = (a - center).dot(side)
		var to = (b - center).dot(side)
		result.append(a)
		if abs(to - from) < step:
			continue
		var offset = -reach
		if to < from:
			offset = reach
		while abs(offset) <= reach + 0.01:
			var share = (offset - from) / (to - from)
			if share > 0.001 and share < 0.999:
				result.append(a.lerp(b, share))
			offset += step if to > from else -step
	return result

# how far the shell is on its way in, part goes from 0 to 1
# the soft cap or body in front (gap) gets crushed quickly, then the hole is made
static func way_in(start, end, gap, part):
	if gap <= 0:
		return lerp(start, end, part)
	if part < 0.25:
		return start - gap * (1 - part / 0.25)
	return lerp(start, end, (part - 0.25) / 0.75)

# --- the hole ---

# how wide the shell is at every distance behind its tip, as points (distance, radius)
# edge is the outside of the shell as the same kind of points
# the hole never gets narrower again, so neither does this
static func make_profile(edge, length):
	var profile = PackedVector2Array()
	var widest = 0.0
	for i in range(41):
		# more points near the tip, where the shape changes the most
		var distance = length * pow(i / 40.0, 2)
		for j in range(1, edge.size()):
			var a = edge[j - 1]
			var b = edge[j]
			if a.x > b.x:
				a = edge[j]
				b = edge[j - 1]
			if distance < a.x - 0.001 or distance > b.x + 0.001:
				continue
			if b.x - a.x < 0.001:
				widest = max(widest, a.y, b.y)
			else:
				widest = max(widest, lerp(a.y, b.y, clamp((distance - a.x) / (b.x - a.x), 0.0, 1.0)))
		profile.append(Vector2(distance, widest))
	return profile

# round tip, for rods that got squashed and for the jet of a HEAT shell
static func round_profile(radius, length):
	var profile = PackedVector2Array()
	for i in range(13):
		var share = i / 12.0
		profile.append(Vector2(length * (1 - cos(share * PI / 2)), radius * sin(share * PI / 2)))
	return profile

static func radius_at(profile, distance):
	if distance <= 0:
		return 0.0
	for i in range(1, profile.size()):
		if distance < profile[i].x:
			var part = (distance - profile[i - 1].x) / (profile[i].x - profile[i - 1].x)
			return lerp(profile[i - 1].y, profile[i].y, part)
	return profile[-1].y

# the space the shell went through, from the tip (nose) to back, both are distances along the line of fire
static func tunnel(profile, center, direction, nose, back, extra = 0.0):
	var side = direction.orthogonal()
	var top = PackedVector2Array()
	var bottom = PackedVector2Array()
	for p in profile:
		if nose - p.x <= back:
			break
		var middle = center + direction * (nose + extra - p.x)
		var radius = p.y + extra if p.y > 0 else 0.0
		top.append(middle + side * radius)
		if radius > 0:
			bottom.append(middle - side * radius)
	var last = radius_at(profile, nose - back) + extra
	top.append(center + direction * back + side * last)
	bottom.append(center + direction * back - side * last)
	bottom.reverse()
	top.append_array(bottom)
	return top

# a broken shell: cut its shape into pieces that fit together
# they stay together inside of the armour and only fly apart after free_from
# broken goes from 0 (still whole) to 1
static func break_up(shape, center, direction, nose, length, radius, free_from, broken):
	var side = direction.orthogonal()
	var luck = RandomNumberGenerator.new()
	# same seed every time, so the pieces don't jump around
	luck.seed = 4
	var columns = clampi(roundi(length / radius), 3, 9)
	var rows = 3
	var corners = []
	for i in range(columns + 1):
		var row = []
		for j in range(rows + 1):
			var along = length * (i + luck.randf_range(-0.3, 0.3)) / columns
			var up = radius * (2.0 * (j + luck.randf_range(-0.3, 0.3)) / rows - 1)
			# the outer corners have to be outside of the shell
			if i == 0:
				along = -radius
			if i == columns:
				along = length + radius
			if j == 0 or j == rows:
				up = 2 * radius * (-1 if j == 0 else 1)
			row.append(center + direction * (nose - along) + side * up)
		corners.append(row)
	var pieces = []
	for i in range(columns):
		for j in range(rows):
			var cell = PackedVector2Array([corners[i][j], corners[i + 1][j], corners[i + 1][j + 1], corners[i][j + 1]])
			var turn = luck.randf_range(-1.5, 1.5)
			var bright = luck.randf()
			for piece in Geometry2D.intersect_polygons(shape, cell):
				var middle = Vector2.ZERO
				for p in piece:
					middle += p / piece.size()
				var free = clamp(((middle - center).dot(direction) - free_from) / length, 0.0, 1.5)
				# a bit smaller, so you see the cracks between the pieces
				var move = Transform2D(turn * free, middle + side * (middle - center).dot(side) * 1.5 * free)
				var points = PackedVector2Array()
				for p in piece:
					points.append(move * ((p - middle) * lerp(1.0, 0.93, broken)))
				pieces.append({"points": points, "bright": bright * broken})
	return pieces

# --- bending ---

# the new shape of a part, start and end are where the shot goes in and out of it
# entry and exit are how wide the shell is at the front and at the back of the part right now
static func bend(shape, center, direction, start, end, radius, size, entry, exit):
	if size["front"] + size["back"] + size["dish"] < 0.3:
		return shape
	var side = direction.orthogonal()
	var front_slope = edge_slope(shape, center, direction, radius, start)
	var back_slope = edge_slope(shape, center, direction, radius, end)
	# armour bends straight out of the plate, not along the shot
	var front_way = (direction - side * front_slope).normalized()
	var back_way = (direction - side * back_slope).normalized()
	var result = PackedVector2Array()
	for p in add_corners(shape, center, side, 7 * radius, 0.3 * radius):
		var offset = (p - center).dot(side)
		var along = (p - center).dot(direction)
		var from_front = abs(along - start - front_slope * offset)
		var from_back = abs(along - end - back_slope * offset)
		var wide = size["dish"] * exp(-pow(offset / (3 * radius), 2))
		if min(from_front, from_back) < 0.45 * (end - start):
			if from_front < from_back:
				# the edge only comes up where the shell already is
				var lip = exp(-pow(max(0.0, abs(offset) - entry) / (0.8 * radius), 2)) * entry / radius
				p += front_way * (wide - size["front"] * lip)
			else:
				var lip = exp(-pow(max(0.0, abs(offset) - exit) / radius, 2))
				p += back_way * (wide + size["back"] * lip)
		result.append(p)
	# if it went wrong the old shape is better than nothing
	return shape if Geometry2D.triangulate_polygon(result).is_empty() else result

# lines that show how the material broke, only the pieces inside of the shape
static func cracks(shape, center, direction, start, end, radius, reached, details):
	var lines = []
	var side = direction.orthogonal()
	# the same cracks every frame
	var luck = RandomNumberGenerator.new()
	luck.seed = 7
	if details["breakage"] == "splits into layers":
		# gaps between the layers, they are longer near the back
		var slope = edge_slope(shape, center, direction, radius, start)
		for i in range(1, 6):
			var share = i / 6.0
			if share > reached:
				break
			var length = radius * (1.5 + 3 * share) * reached
			var middle = center + direction * lerp(start, end, share)
			var along = side + direction * slope
			lines.append(PackedVector2Array([middle - along * length, middle + along * length]))
	elif details["breakage"] in ["shatters", "cracks"]:
		var count = 14 if details["breakage"] == "shatters" else 7
		for i in range(count):
			var from = lerp(start, end, luck.randf() * reached)
			var way = 1 if i % 2 == 0 else -1
			var p = center + direction * from + side * way * radius * 0.9
			var turn = direction.rotated(way * luck.randf_range(0.5, 1.7) * sign(direction.cross(side)))
			var line = PackedVector2Array([p])
			for j in range(4):
				p += turn.rotated(luck.randf_range(-0.5, 0.5)) * radius * luck.randf_range(0.5, 1.1) * reached
				line.append(p)
			lines.append(line)
	var result = []
	for line in lines:
		result.append_array(Geometry2D.intersect_polyline_with_polygon(line, shape))
	return result
