extends "res://tools/sparks_reference.gd"
## Эталон атомного взрыва на экране для ядра на Rust (ADR-037): фронт волны, гриб, брызги, крошка и летящие
## блоки из scripts/ui/world_fx.gd, а с ними искры, дым и звуки, которые приходят вместе с фронтом. Кромки и
## блоки здесь случайные: какими их снимает мир, сверяет crater_reference.gd. Проверяет
## engine/examples/verify_atom.rs.
##
##   python3 -B tools/engine_check.py atom

const ATOM_OUTPUT := "res://engine/target/atom.bin"
const CASES := 10
const LIVES := 305
## Картинки блоков. Без картинки блок рисуется своим цветом.
const LOOKS := 5
const NO_LOOK := 255
const RADII: Array[int] = [Balance.BOMB_WIDE_RADIUS, Balance.BOMB_NET_RADIUS, Balance.BOMB_RADIUS]
const TORN: Array[int] = [IDs.T.STONE, IDs.T.SANDSTONE, IDs.T.DIRT, IDs.T.GRASS, IDs.T.MOSS, IDs.T.SAND]
const NAMES: Array[String] = ["atom_rumble", "bird_splash"]

const ATOM_HELPERS := """
var _calm := false
var _ear := Vector2.ZERO
var _looks: Array[Texture2D] = []
var _heard: Array = []
var _blobs: Array = []


func _hear(name: String, at: Vector2, volume: float, pitch: float = 1.0) -> void:
	_heard.append([name, at, volume, pitch])


## Веер треугольников одним контуром: первой в каждом треугольнике стоит середина.
func _blob(fan: PackedVector2Array, ink: Color) -> void:
	var rim := PackedVector2Array()
	for i in range(1, fan.size(), 3):
		rim.append(fan[i])
	_blobs.append([rim, ink])


func _flush() -> void:
	for blob: Array in _blobs:
		Pen.pen.draw_blob(blob[0], blob[1])
	_blobs.clear()


func _box(box: Rect2, ink: Color) -> void:
	Pen.pen.draw_blob(PackedVector2Array([box.position, Vector2(box.end.x, box.position.y), box.end,
			Vector2(box.position.x, box.end.y)]), ink)
"""


func _run() -> void:
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	canvas = Recorder.new()
	Recorder.pen = canvas
	rng.seed = SEED
	var swaps := SWAPS.duplicate()
	swaps.merge({
		"var _spark_part: float = 0.0": "var _spark_part: float = 0.0\n" + ATOM_HELPERS,
		"GlitchFx.calm": "_calm",
		"camera.get_screen_center_position() if camera != null else at": "_ear",
		'Sfx.play_at("atom_rumble"': '_hear("atom_rumble"',
		'Sfx.play_at("bird_splash"': '_hear("bird_splash"',
		"_atom_node.draw_rect(": "_box(",
		"_atom_node.draw_": "Pen.pen.draw_",
		"DB.atlas_texture": "_looks[atlas.x]",
		"Vector2(atlas) * tile": "Vector2.ZERO",
		"	_atom_points.append_array(fan)": "	_blob(fan, ink)",
		"_add_fan(_atom_points, _atom_inks, _disc_fan, center, radius, ink)":
			"_blob(Transform2D(Vector2(radius, 0.0), Vector2(0.0, radius), center) * _disc_fan, ink)",
		"	if _atom_points.is_empty():\n\t\treturn\n": "	_flush()\n",
		"RenderingServer.canvas_item_add_triangle_array(_atom_node.get_canvas_item(), PackedInt32Array(), _atom_points, _atom_inks)":
			"pass",
	})
	fx = Recorder.open_node("res://scripts/ui/world_fx.gd", swaps).new()
	fx._dice.seed = SEED
	for i in LOOKS:
		var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
		for y in 16:
			for x in 16:
				image.set_pixel(x, y, Color(rng.randf(), rng.randf(), rng.randf(), 1.0 if rng.randi_range(0, 3) else 0.0))
		fx._looks.append(ImageTexture.create_from_image(image))
		canvas._number(fx._looks[i])
	root.get_node("World").vents.clear()
	canvas.out.put_16(CASES)
	for i in CASES:
		_atom(i)
	fx.free()
	var ok: bool = canvas.save(ATOM_OUTPUT)
	print("Атомный взрыв на экране — %d взрывов по %d кадров" % [CASES, LIVES])
	quit(0 if ok else 1)


func _atom(number: int) -> void:
	var radius := RADII[number % RADII.size()]
	var center := _cell() + Vector2i(80, 40)
	var at := Vector2(center * 16) + Vector2(8.0, 8.0)
	fx._calm = number % 4 == 3
	fx._ear = at + Vector2(rng.randf_range(-900.0, 900.0), rng.randf_range(-300.0, 300.0)) * float(number % 3) * 0.5
	fx._view = Rect2(at - VIEW * 0.5 + Vector2(rng.randi_range(-400, 400), rng.randi_range(-200, 200)), VIEW)
	canvas.out.put_u8(int(fx._calm))
	_put_cell(center)
	canvas.out.put_u16(radius)
	canvas.out.put_u16(load("res://scripts/world/blast.gd").depth(radius))
	_put_point(fx._ear)
	_put_point(fx._view.position)
	var scenery := _scenery(center, radius)
	canvas.out.put_u8(int(scenery["sky"]))
	fx.chips.clear()
	fx.steams.clear()
	fx.spawn_blast(at, (float(radius) + 0.5) * 16.0, true, scenery)
	for frame in LIVES:
		fx._heard.clear()
		fx._advance_effects(1.0 / 60.0)
		canvas.out.put_u8(fx._heard.size())
		for sound: Array in fx._heard:
			canvas.out.put_u8(NAMES.find(sound[0]))
			_put_point(sound[1])
			canvas.out.put_float(sound[2])
			canvas.out.put_float(sound[3])
		if frame % DRAW_EVERY == 0:
			fx._draw()
			fx._on_atom_draw()
			canvas.end_list()
	canvas.out.put_u8(int(fx.blasts.is_empty()))


## Кромка по столбцам и летящие блоки, как их отдаёт capture_atom_ground.
func _scenery(center: Vector2i, radius: int) -> Dictionary:
	var ground: Array[Dictionary] = []
	var profile: Array[Dictionary] = []
	var step := maxi(1, ceili(radius / 18.0))
	var columns := range(-radius, radius + 1, step)
	var y := rng.randi_range(-6, 6)
	canvas.out.put_16(columns.size())
	for dx: int in columns:
		y += [-1, 0, 0, 0, 1, 3][rng.randi_range(0, 5)]
		var kinds: int = [0, 1, 1, 1, 2, 3][rng.randi_range(0, 5)]
		canvas.out.put_u8(kinds)
		var first := {}
		for kind in [1, 2]:
			if not kinds & kind:
				continue
			var wet: bool = kind == 2
			var cell := center + Vector2i(dx, y + rng.randi_range(-1, 1))
			var sample := {
				"pos": Vector2(cell * 16) + Vector2(8.0, rng.randi_range(0, 16)),
				"arc": lerpf(0.055, 1.18, absf(dx) / radius),
				"wet": wet,
				"changed": not wet and rng.randi_range(0, 1) == 1,
				"atlas": Vector2i(-1 if wet else rng.randi_range(-1, LOOKS - 1), 0),
				"seed": rng.randi_range(0, 99) * 0.01,
				"side": -1.0 if cell.x < center.x else 1.0,
			}
			_put_cell(cell)
			_put_point(sample["pos"])
			canvas.out.put_double(sample["arc"])
			canvas.out.put_u8(int(sample["changed"]))
			canvas.out.put_u8(sample["atlas"].x if sample["atlas"].x >= 0 else NO_LOOK)
			canvas.out.put_double(sample["seed"])
			ground.append(sample)
			if first.is_empty() or rng.randi_range(0, 1) == 0:
				first = sample
		canvas.out.put_u8(int(not first.is_empty() and first["wet"]))
		profile.append(first)
	var rocks: Array[Dictionary] = []
	var flying := rng.randi_range(0, 80)
	canvas.out.put_16(flying)
	for i in flying:
		var from := center + Vector2i(rng.randi_range(-20, 20), rng.randi_range(-6, 12))
		var to := center + Vector2i(rng.randi_range(-60, 60), rng.randi_range(-10, 10))
		var tile: int = TORN[rng.randi_range(0, TORN.size() - 1)]
		var look := rng.randi_range(-1, LOOKS - 1)
		var rock := {
			"from": Vector2(from * 16) + Vector2(8.0, 8.0),
			"to": Vector2(to * 16) + Vector2(8.0, 8.0),
			"arc": rng.randf_range(0.055, 1.18),
			"atlas": Vector2i(look, 0),
			"color": root.get_node("DB").tile_color(tile),
			"seed": rng.randi_range(0, 112) / 113.0,
		}
		_put_cell(from)
		_put_cell(to)
		canvas.out.put_u8(tile)
		canvas.out.put_u8(look if look >= 0 else NO_LOOK)
		canvas.out.put_double(rock["arc"])
		canvas.out.put_double(rock["seed"])
		rocks.append(rock)
	return {"ground": ground, "profile": profile, "rocks": rocks, "sky": rng.randi_range(0, 3) > 0}
