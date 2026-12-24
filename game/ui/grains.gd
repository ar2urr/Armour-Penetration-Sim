# draws thousands of small grains that move and glow, see grains.gdshaderinc for how they move
# all numbers are in one texture and 256 grains are drawn together, that is about 10 times faster than one by one
extends Node2D

# the same order as in grains.gdshaderinc
enum {STEEL, PART, CREW, SHELL, AMMO, FUEL, ROD, JET, BODY}
# what happens to it when the ammo explodes: it stays where it is, breaks off, or flies away with the turret
enum {STAYS, LOOSE, TURRET}
const BLOCK = 256
const WIDTH = 1024

var layers = []
var luck = RandomNumberGenerator.new()
# two for every grain: x, y, group * 1024 + kind * 64 + size, luck and then its colour and one more number
var numbers = PackedColorArray()
# how many grains there are
var count = 0

func _init():
	var mesh = block_mesh()
	# the second one is only the light around the hot grains
	for shader in [preload("res://ui/grains.gdshader"), preload("res://ui/glow.gdshader")]:
		var node = MultiMeshInstance2D.new()
		node.multimesh = MultiMesh.new()
		node.multimesh.transform_format = MultiMesh.TRANSFORM_2D
		node.multimesh.mesh = mesh
		node.material = ShaderMaterial.new()
		node.material.shader = shader
		# the grains move in the shader, so godot doesn't know where they are
		RenderingServer.canvas_item_set_custom_rect(node.get_canvas_item(), true, Rect2(-1e5, -1e5, 2e5, 2e5))
		add_child(node)
		layers.append(node)

static func block_mesh():
	var corners = PackedVector2Array()
	var order = PackedInt32Array()
	for i in range(BLOCK):
		corners.append_array([Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)])
		for j in [0, 1, 2, 0, 2, 3]:
			order.append(i * 4 + j)
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = corners
	arrays[Mesh.ARRAY_INDEX] = order
	var mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func set_glow(on):
	layers[1].visible = on

func clear():
	luck.seed = 5
	numbers = PackedColorArray()
	finish()

func add(x, y, grain_size, kind, color, more, shade = 0.12, group = STAYS):
	var bright = 1 - shade / 2 + shade * luck.randf()
	numbers.append(Color(x, y, group * 1024 + kind * 64 + min(grain_size * 1.25, 60.0), luck.randf()))
	numbers.append(Color(color.r * bright, color.g * bright, color.b * bright, more))

# give everything to the graphics card
func finish():
	count = numbers.size() / 2
	var blocks = ceili(count / float(BLOCK))
	if blocks > 0:
		var rows = ceili(blocks * BLOCK * 2 / float(WIDTH))
		# the rest stays zero, these grains have no size
		var all = numbers.duplicate()
		all.resize(rows * WIDTH)
		for i in range(numbers.size(), all.size()):
			all[i] = Color(0, 0, 0, 0)
		var image = Image.create_from_data(WIDTH, rows, false, Image.FORMAT_RGBAF, all.to_byte_array())
		set_value("grain_data", ImageTexture.create_from_image(image))
	for node in layers:
		node.multimesh.instance_count = blocks
		for i in range(blocks):
			node.multimesh.set_instance_transform_2d(i, Transform2D.IDENTITY)

func set_value(key, value):
	for node in layers:
		node.material.set_shader_parameter(key, value)
