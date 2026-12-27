extends SceneTree
## Эталон следов и искр для ядра на Rust (ADR-037): крошка, кольца, взмахи, молнии, взрывы, пар,
## решётки вентиляций, купола маяков, кольцо и столб Радужного ядра и след кота из scripts/ui/world_fx.gd,
## а с ними и сам кот из scripts/entities/rainbow_cat.gd, рык (trex_roar.gd), чих (mix_sneeze.gd), склянка в
## полёте (water_flask.gd) и мячик всех цветов (toy_ball.gd). События случайные, следы живут кадр за кадром. Сверяет
## engine/examples/verify_sparks.rs.
##
##   python3 -B tools/engine_check.py sparks

const SEED := 31337
const OUTPUT := "res://engine/target/sparks.bin"
const FRAMES := 2000
## Рисунок сверяется не в каждом кадре: движение следов и так накапливает любую ошибку.
const DRAW_EVERY := 7
const VENTS := 24
const LAMPS := 6
const VIEW := Vector2(640, 360)
const CORNER := Vector2i(180, 60)
const AREA := Vector2i(44, 26)
## Коды событий, их читает проверка.
enum {CHIP, RING, SLASH, BOLT, BREATH, BLAST, BURST, ROAR, SNEEZE}
## Раз в столько кадров событий столько, что старые следы не помещаются в свои пределы.
const STORM := 400


class Lamp:
	extends Node2D
	var dome_up := true


class Core:
	extends Node2D
	var kind := "RainbowCore"


var rng := RandomNumberGenerator.new()
var fx: Node2D
var canvas
var Roar: GDScript
var Sneeze: GDScript
## Смеси зелий. По имени класса сюда нельзя: ему нужен `World`, а инструмент собирают раньше автозагрузок.
var Mix: GDScript
## Рык и чих, пока их видно.
var shouts: Array[Node2D] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	canvas = Recorder.new()
	Recorder.pen = canvas
	rng.seed = SEED
	fx = Recorder.open_node("res://scripts/ui/world_fx.gd", SWAPS).new()
	var cat: Node2D = Recorder.open_node("res://scripts/entities/rainbow_cat.gd", {
		"live = self": "pass",
		"func _paint(c: CanvasItem)": "func _paint(c)",
		"func _box(cv: CanvasItem": "func _box(cv",
	}).new()
	fx._dice.seed = SEED
	# Слово над головой ядро пишет своими буквами.
	Roar = Recorder.open_node("res://scripts/entities/trex_roar.gd", {
		"	draw_string_outline(font, at, _word, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, Color(C_EDGE, alpha))\n": "",
	})
	Sneeze = Recorder.open_node("res://scripts/entities/mix_sneeze.gd", {
		"	draw_string_outline(font, at, _word, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, 4, Color(C_EDGE[kind], alpha))\n": "",
		"randf_range(": "dice.randf_range(",
		"randi_range(": "dice.randi_range(",
		"randi() %": "dice.randi() %",
		"var _puffs: Array = []": "var _puffs: Array = []\nvar dice: RandomNumberGenerator",
	})
	Mix = load("res://scripts/entities/potion_mix.gd")
	var flask: Node2D = Recorder.open_node("res://scripts/entities/water_flask.gd").new()
	var potions: Array = [0] + load("res://scripts/core/brew.gd").FLASK_POTIONS
	var ball: Node2D = Recorder.open_node("res://scripts/entities/toy_ball.gd", {
		"draw_polyline(arc, C_SEAM, 1.0)": "for k in arc.size() - 1:\n\t\t\tPen.pen.draw_line(arc[k], arc[k + 1], C_SEAM, 1.0)",
	}).new()
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	world.vents.clear()
	world.vents_sealed.clear()
	canvas.out.put_16(VENTS)
	for i in VENTS:
		var cell := _cell()
		world.vents.append(cell)
		if i % 4 == 0:
			world.vents_sealed[cell] = 60.0
		_put_cell(cell)
		canvas.out.put_u8(int(world.is_vent_sealed(cell)))
	canvas.out.put_16(LAMPS)
	for i in LAMPS:
		var lamp := Lamp.new()
		root.add_child(lamp)
		var cell := _cell()
		lamp.global_position = world.cell_to_world(cell)
		lamp.dome_up = i % 3 != 0
		world.pharos_dome.append(lamp)
		_put_cell(cell)
		canvas.out.put_u8(int(lamp.dome_up))
	var core := Core.new()
	root.add_child(core)
	game.core_cell = _cell()
	world.machines[game.core_cell] = core
	_put_cell(game.core_cell)
	var spot: Vector2 = world.cell_to_world(game.core_cell)
	canvas.out.put_16(FRAMES)
	for frame in FRAMES:
		# То день, то сумерки: в сумерках вентиляции курятся.
		game.time_of_day = 0.65 if frame % 900 < 500 else 0.4
		canvas.out.put_u8(int(game.is_dusk()))
		var view := Vector2(CORNER * 16) + Vector2(rng.randi_range(-200, 200), rng.randi_range(-120, 120))
		fx._view = Rect2(view, VIEW)
		_put_point(view)
		_events(rng.randi_range(0, 3) if frame % STORM else 400)
		# Дуги горят то все, то как придётся, а сигнал держат в своём ритме.
		game.core_arcs = 0x3F if frame % 300 < 170 else frame % 0x40
		game.relay_active = frame % 220 < 90
		fx._now = frame / 60.0
		canvas.out.put_u8(game.core_arcs)
		canvas.out.put_u8(int(game.relay_active))
		canvas.out.put_double(fx._now)
		# Кот летит, замирает и поворачивает. След за ним — точка раз в три кадра, а порой кота нет.
		canvas.out.put_u8(int(frame % 3 == 0 and frame % 500 < 420))
		if frame % 3 == 0 and frame % 500 < 420:
			var way := Vector2.from_angle(rng.randf_range(0.0, TAU)) if frame % 4 else Vector2(rng.randi_range(-1, 1), 0.0)
			spot += way * rng.randf_range(0.0, 20.0)
			_put_point(spot)
			fx.cat_trail(spot)
		cat.facing = 1 if frame % 90 < 40 else -1
		cat.tail_phase = frame / 60.0
		fx._dusk_steam(1.0 / 60.0, null)
		fx._advance_effects(1.0 / 60.0)
		for shout in shouts:
			shout._process(1.0 / 60.0)
		shouts = shouts.filter(func(shout: Node2D) -> bool: return not shout.is_queued_for_deletion())
		if frame % DRAW_EVERY == 0:
			for shout in shouts:
				canvas.draw_set_transform(shout.position)
				shout._draw()
			canvas.draw_set_transform(Vector2.ZERO)
			fx._draw()
			fx._on_trail_draw()
			cat._paint(canvas)
			canvas.end_list()
			flask._spin = frame * 0.2
			flask.potion = potions[frame % potions.size()]
			flask._draw()
			canvas.end_list()
			# Сначала все пары цветов нашивки, потом баскетбольный.
			var number := frame / DRAW_EVERY
			ball._spin = frame * 0.2
			ball.paint = number & 0xFF
			ball.basket = number > 0xFF
			ball._draw()
			canvas.end_list()
	for lamp: Node in world.pharos_dome:
		lamp.free()
	world.pharos_dome.clear()
	world.machines.clear()
	for node: Node in shouts + [core, cat, flask, ball, fx]:
		node.free()
	var ok: bool = canvas.save(OUTPUT)
	print("Следы и искры — %d кадров, рисунков %d" % [FRAMES, ceili(float(FRAMES) / DRAW_EVERY)])
	quit(0 if ok else 1)


## Код рисунка, которого у записи нет.
const _HELPERS := """
var _dice := RandomNumberGenerator.new()
var _view := Rect2()
var _now := 0.0


func _border(rect: Rect2, color: Color) -> void:
	var at := rect.position - Vector2(0.5, 0.5)
	var size := rect.size
	Pen.pen.draw_rect(Rect2(at, Vector2(size.x + 1.0, 1.0)), color)
	Pen.pen.draw_rect(Rect2(at + Vector2(0.0, size.y), Vector2(size.x + 1.0, 1.0)), color)
	Pen.pen.draw_rect(Rect2(at + Vector2(0.0, 1.0), Vector2(1.0, size.y - 1.0)), color)
	Pen.pen.draw_rect(Rect2(at + Vector2(size.x, 1.0), Vector2(1.0, size.y - 1.0)), color)


func _polyline(points: PackedVector2Array, color: Color, width: float) -> void:
	for i in points.size() - 1:
		Pen.pen.draw_line(points[i], points[i + 1], color, width)
"""

## Что в рисунке заменено, чтобы его можно было записать без окна.
const SWAPS := {
	"randf_range(": "_dice.randf_range(",
	# Камеры без окна нет: кадр говорит сверка.
	"get_viewport().get_camera_2d()": "null",
	"if not Game.is_dusk() or cam == null or ": "if not Game.is_dusk() or ",
	"	if cam == null:\n\t\treturn Rect2()\n\tvar vp": "\tif cam == null:\n\t\treturn _view\n\tvar vp",
	# Рамку и ломаную запись не умеет: рисуем их по частям, как видеокарта.
	"Pen.pen.draw_rect(Rect2(p - Vector2(6, 6), Vector2(12, 12)), Color(0.45, 0.55, 0.65, 0.8), false, 1.0)":
		"_border(Rect2(p - Vector2(6, 6), Vector2(12, 12)), Color(0.45, 0.55, 0.65, 0.8))",
	"Pen.pen.draw_rect(box, edge, false, 1.0)": "_border(box, edge)",
	"draw_polyline(": "_polyline(",
	"_add_fan(points, inks, _steam_fan, ": "Pen.pen.draw_circle(",
	"RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), PackedInt32Array(), points, inks)": "pass",
	"var _dusk_acc: float = 0.0": "var _dusk_acc: float = 0.0\n" + _HELPERS,
	"float(Time.get_ticks_msec()) * 0.003": "_now * 3.0",
	"_trail_node.draw_line(": "Pen.pen.draw_line(",
}


func _events(count: int) -> void:
	canvas.out.put_16(count)
	for i in count:
		var kind := rng.randi_range(CHIP, SNEEZE)
		canvas.out.put_u8(kind)
		var cell := _cell()
		var at := Vector2(cell * 16) + Vector2(rng.randf_range(0.0, 16.0), rng.randf_range(0.0, 16.0))
		match kind:
			CHIP, RING:
				var color := Color(rng.randf(), rng.randf(), rng.randf())
				if kind == CHIP:
					_put_cell(cell)
					fx.spawn_chip(cell, color)
				else:
					_put_point(at)
					fx.spawn_ring(at, color)
				_put_color(color)
			SLASH:
				_put_point(at)
				fx.spawn_slash(at)
			BOLT:
				var to := at + Vector2.from_angle(rng.randf_range(0.0, TAU)) * rng.randf_range(1.0, 180.0)
				var color := Color(rng.randf(), rng.randf(), rng.randf())
				_put_point(at)
				_put_point(to)
				_put_color(color)
				fx.spawn_arc(at, to, color)
			BREATH:
				_put_cell(cell)
				fx.spawn_vent_steam(cell)
			BLAST:
				var radius := rng.randf_range(20.0, 90.0)
				_put_point(at)
				canvas.out.put_float(radius)
				fx.spawn_blast(at, radius, false)
			BURST:
				var color := Color(rng.randf(), rng.randf(), rng.randf())
				var push := Vector2(rng.randf_range(-90.0, 90.0), rng.randf_range(-90.0, 0.0))
				_put_point(at)
				_put_color(color)
				_put_point(push)
				fx.spawn_burst(at, color, push)
			ROAR, SNEEZE:
				var shout: Node2D = (Roar if kind == ROAR else Sneeze).new()
				shout.position = at
				shout.side = 1.0 if rng.randi_range(0, 1) == 0 else -1.0
				_put_point(at)
				canvas.out.put_u8(int(shout.side > 0.0))
				if kind == SNEEZE:
					var is_ice := rng.randi_range(0, 1) == 0
					shout.kind = Mix.ICE if is_ice else Mix.FIRE
					shout.dice = fx._dice
					canvas.out.put_u8(int(is_ice))
				shout._ready()
				shouts.append(shout)


func _cell() -> Vector2i:
	return CORNER + Vector2i(rng.randi_range(0, AREA.x), rng.randi_range(0, AREA.y))


func _put_cell(cell: Vector2i) -> void:
	canvas.out.put_u16(cell.x)
	canvas.out.put_u16(cell.y)


func _put_point(at: Vector2) -> void:
	canvas.out.put_float(at.x)
	canvas.out.put_float(at.y)


func _put_color(color: Color) -> void:
	for value: float in [color.r, color.g, color.b, color.a]:
		canvas.out.put_float(value)
