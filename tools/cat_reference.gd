extends SceneTree
## Эталон рисунка котика для ядра на Rust (ADR-037): что рисует Avatar.draw на всех окрасах,
## головах, одёжке и рюкзаках в случайных позах, и куда ложится тень GroundShadow.
## Сверяет engine/examples/verify_cat.rs.
##
##   python3 -B tools/ci_tool.py res://tools/cat_reference.gd --quit-after 2
##
## Без экрана вызовы холста не прочесть. Поэтому берём настоящий код рисунка и подставляем
## вместо холста запись: в исходнике снимается только тип параметра canvas.

const SEED := 31337
const OUTPUT := "res://engine/target/cat.bin"
const HEADS := 4
const SHADOWS := 6000

var file: FileAccess
var rng := RandomNumberGenerator.new()
var rects := StreamPeerBuffer.new()
var count := 0


## Запоминает вызовы вместо CanvasItem.
class Recorder:
	var tool: SceneTree

	func draw_rect(rect: Rect2, color: Color, filled := true, width := -1.0, antialiased := false) -> void:
		assert(filled and width < 0.0 and not antialiased)
		tool.keep(rect, color)

	func to_local(point: Vector2) -> Vector2:
		return point


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	quit(0 if _write() else 1)


func _write() -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	file = FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		return false
	var canvas := Recorder.new()
	canvas.tool = self
	var cats := _cats(canvas)
	var shadows := _shadows(canvas)
	var ok := file.get_error() == OK
	file.close()
	print("Котики — %d рисунков, %d теней" % [cats, shadows])
	return ok


## Код рисунка с холстом без типа.
func _opened(path: String) -> GDScript:
	var source := FileAccess.get_file_as_string(path)
	var script := GDScript.new()
	script.source_code = source.replace("canvas: CanvasItem", "canvas").replace("canvas: Node2D", "canvas") \
			.replace("class_name ", "# ")
	var error := script.reload()
	assert(error == OK, "Не собрался %s" % path)
	return script


func keep(rect: Rect2, color: Color) -> void:
	for value in [rect.position.x, rect.position.y, rect.size.x, rect.size.y, color.r, color.g, color.b, color.a]:
		rects.put_float(value)
	count += 1


func _flush() -> void:
	file.store_16(count)
	file.store_buffer(rects.data_array)
	rects.clear()
	count = 0


func _cats(canvas: Recorder) -> int:
	var avatar := _opened("res://scripts/core/avatar.gd")
	var style: GDScript = load("res://scripts/world/biome_style.gd")
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	rng.seed = SEED
	var looks: Array[int] = []
	for coat in 16:
		for head in HEADS:
			for wear in 5:
				for pack in 4:
					looks.append(coat | (head + 4) << 4 | wear << 8 | pack << 12)
	# Номера шлемов скафандра и вариантов из будущих версий.
	for i in 600:
		looks.append(rng.randi_range(0, 0xFFFF))
	file.store_16(looks.size())
	for look in looks:
		var facing := 1 if rng.randf() < 0.5 else -1
		var walk := rng.randf_range(0.0, 200.0)
		var breath := rng.randf_range(0.0, 200.0)
		var speed: float = [0.0, rng.randf_range(0.0, 0.4), rng.randf_range(0.3, 1.6)][rng.randi_range(0, 2)]
		var air := rng.randf() < 0.2
		var work := rng.randf() < 0.2
		var crouch := rng.randf() < 0.2
		var hurt: float = rng.randf() if rng.randf() < 0.2 else 0.0
		var tint := Color(rng.randf(), rng.randf(), rng.randf())
		var share: float = rng.randf() if rng.randf() < 0.2 else 0.0
		var impostor := rng.randi_range(-6, 1)
		var biome := rng.randi_range(-3, biomes.size() - 1)
		var apron := rng.randf() < 0.15
		var apron_color := Color(rng.randf(), rng.randf(), rng.randf())

		file.store_16(look)
		file.store_8(1 if facing > 0 else 0)
		for value in [walk, breath, speed, hurt, share]:
			file.store_double(value)
		for flag in [air, work, crouch, apron]:
			file.store_8(int(flag))
		for color: Color in [tint, apron_color]:
			for part in [color.r, color.g, color.b]:
				file.store_float(part)
		file.store_8(maxi(impostor, -1) + 1)
		file.store_8(maxi(biome, -1) + 1)

		var outfit: Dictionary = style.outfit(biomes[biome]).duplicate() if biome >= 0 else {}
		if apron:
			outfit["body"] = "apron"
			outfit["apron"] = apron_color
		var state := {"shadow": false, "flash": hurt, "breath": breath, "outfit": outfit}
		if share > 0.0:
			state["tint"] = tint
			state["tint_k"] = share
		if impostor >= 0:
			state["impostor"] = true
			state["lit"] = impostor == 1
		var lay: Dictionary = avatar.layout(look, facing, walk, breath, speed, air, work)
		if crouch:
			lay = lay.duplicate()
			avatar.squash(lay)
		avatar.draw(canvas, lay, look, state)
		_flush()
	return looks.size()


func _shadows(canvas: Recorder) -> int:
	var world: Node = root.get_node("World")
	var shadow := _opened("res://scripts/core/ground_shadow.gd")
	world.blind = true
	world.biome = "snow"
	world._generate_terrain(SEED)
	rng.seed = SEED
	# Горки, полублоки и карнизы у самой поверхности.
	var shapes := [IDs.T.SNOW_RAMP_R, IDs.T.SNOW_RAMP_L, IDs.T.SNOW_HALF, IDs.T.STONE, IDs.T.AIR, IDs.T.LEAVES]
	for x in world.W:
		for y in range(world.surface[x] - 5, world.surface[x] + 2):
			if rng.randf() < 0.2:
				world.tiles[y * world.W + x] = shapes[rng.randi_range(0, shapes.size() - 1)]
	file.store_buffer(world.tiles)
	file.store_16(SHADOWS)
	for i in SHADOWS:
		var x := rng.randf_range(-8.0, world.W * 16.0 + 8.0)
		var ground: int = world.surface[clampi(int(x / 16.0), 0, world.W - 1)]
		var feet := Vector2(x, ground * 16.0 + rng.randf_range(-150.0, 30.0))
		if rng.randf() < 0.4:
			feet.y = roundf(feet.y / 16.0) * 16.0
		var grounded := rng.randf() < 0.4
		var width: float = [14.0, 14.0, 24.0, 7.0, 40.0][rng.randi_range(0, 4)]
		file.store_float(feet.x)
		file.store_float(feet.y)
		file.store_8(int(grounded))
		file.store_float(width)
		shadow.draw(canvas, feet, grounded, width)
		_flush()
	return SHADOWS
