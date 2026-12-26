extends SceneTree
## Эталон ореолов света для ядра на Rust (ADR-037): что рисует WorldFX._draw_glows в случайных
## кадрах готовых миров, где игрок ещё поставил своих ламп. Сверяет engine/examples/verify_glow.rs.
##
##   python3 -B tools/engine_check.py glow

const SEEDS := [31337, 4242]
const FRAMES := 60
const LAMPS := 60
## Светящиеся клетки и шляпки свечников, которых в новых мирах мало или нет.
const CELLS := 600
const KINDS: Array[int] = [IDs.T.LEAVES, IDs.T.LEAVES, IDs.T.LAVA, IDs.T.CRYSTAL_BLOCK, IDs.T.ATOM_GLASS, IDs.T.RELAY_CORE,
	IDs.T.TERMINAL]
const OUTPUT := "res://engine/target/glow.bin"
const VIEWS: Array[Vector2] = [Vector2(640, 360), Vector2(533, 300), Vector2(260, 560), Vector2(1200, 700)]

var _world: Node
var _rng := RandomNumberGenerator.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_world = root.get_node("World")
	_world.blind = true
	var game: Node = root.get_node("Game")
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	var canvas = Recorder.new()
	# Ореолы рисует свой узел, вместо него — запись. Камеры без окна нет, её середина — середина кадра.
	var fx: Node = Recorder.open("res://scripts/ui/world_fx.gd", {
		"var _glow_node: Node2D = null": "var _glow_node = null",
		"cam.get_screen_center_position()": "_middle",
		"## Слой ореолов: свечение": "var _middle := Vector2.ZERO\n\n\n## Слой ореолов: свечение",
	}).new()
	fx._glow_node = canvas
	var camera := Camera2D.new()
	var save: GDScript = load("res://scripts/core/save.gd")
	var lights := 0
	for seed_value: int in SEEDS:
		for biome: String in load("res://scripts/world/biomes.gd").ORDER:
			_rng.seed = hash([seed_value, biome])
			save._clear_world_nodes()
			_world.biome = biome
			_world.generate(seed_value)
			canvas.out.put_32(seed_value)
			var grove := Vector2i.ZERO
			for i in CELLS:
				var cell := Vector2i(_rng.randi_range(0, _world.W - 1), _rng.randi_range(18, _world.H - 1))
				var kind: int = KINDS[_rng.randi_range(0, KINDS.size() - 1)]
				if i < 200:
					# Рощи свечников по сорок шляпок: столько спор в кадр уже не влезает.
					grove = cell.min(Vector2i(_world.W - 8, _world.H - 5)) if i % 40 == 0 else grove
					cell = grove + Vector2i(i % 8, i % 40 / 8)
					kind = IDs.T.LEAVES
				_world.set_tile(cell.x, cell.y, kind)
				canvas.out.put_u16(cell.x)
				canvas.out.put_u16(cell.y)
				canvas.out.put_u8(_world.get_tile(cell.x, cell.y))
			for i in LAMPS:
				var at := Vector2(_rng.randf_range(0.0, _world.W * 16.0), _rng.randf_range(0.0, _world.H * 16.0))
				var radius := _rng.randf_range(8.0, 300.0)
				var power := _rng.randf_range(0.1, 2.0)
				_world.add_light_source(at, radius, power)
				for value: float in [at.x, at.y]:
					canvas.out.put_float(value)
				for value: float in [radius, power]:
					canvas.out.put_double(value)
			for i in FRAMES:
				var size: Vector2 = VIEWS[_rng.randi_range(0, VIEWS.size() - 1)]
				var corner := Vector2(_rng.randf_range(-40.0, _world.W * 16.0 - 100.0), _rng.randf_range(300.0, _world.H * 16.0 - 100.0))
				if i % 2 == 0:
					corner = corner.round()
				var view := Rect2(corner, size)
				game.time_of_day = _rng.randf()
				fx._middle = view.get_center()
				canvas.out.put_double(game.time_of_day)
				for value: float in [corner.x, corner.y, size.x, size.y]:
					canvas.out.put_float(value)
				fx._draw_glows(camera, view)
				lights += fx.glows_drawn
				canvas.end_list()
	fx.free()
	camera.free()
	var ok: bool = canvas.save(OUTPUT)
	print("Ореолы — %d кадров, источников в них %d" % [SEEDS.size() * 8 * FRAMES, lights])
	quit(0 if ok else 1)
