extends "res://tools/load_reference.gd"
## Эталон ADR-037: горные козы и странные существа (scripts/entities/mountain_goats.gd и strange_folk.gd). В каждом
## крае котик бродит, оказывается то у вершины, то у гнезда, то посреди неба, заходит в домик, а время суток меняется.
## Земля под лапами козы и пыхтуна пропадает, рядом появляются вода и блоки. Козы от котика скачут, а пыхтуны вылезают
## посмотреть: здесь их ждут недолго. После каждого кадра — козы и существа в числах, раз в несколько кадров — их
## рисунок. То же самое повторяет engine/examples/verify_strange.rs.
##
##     python3 -B tools/ci_tool.py res://tools/strange_reference.gd --quit-after 2

const STRANGE_OUTPUT := "res://engine/target/strange.bin"
const SCENES := 16
const STEPS := 2400
const DRAW_EVERY := 9
const SPAN: Array[float] = [1.0 / 60.0, 1.0 / 60.0, 1.0 / 60.0, 1.0 / 30.0, 1.0 / 144.0]
const BLOCKS: Array[int] = [IDs.T.AIR, IDs.T.AIR, IDs.T.STONE, IDs.T.WATER, IDs.T.GLASS]
const HOURS: Array[float] = [0.1, 0.3, 0.5, 0.3, 0.9]

const FOLK_SWAPS := {
	"static var live: StrangeFolk": "static var live",
	"UI.player": "Game.local_player",
	"Game.scenario_mode or TestEnv.active() or not PixelCanvas.can_draw()": "false",
	"(PixelCanvas.can_draw() and not TestEnv.active()) or not _sitters.is_empty()": "true",
	"PixelCanvas.can_draw()": "true",
	"cv: CanvasItem": "cv",
	"_paint(self, b)": "_paint(Pen.pen, b)",
	"_paint(_under, b, ": "_paint(Pen.pen, b, ",
	# Синус у Vector2.rotated свой, поэтому поворот считаем тем же порядком, что и ядро.
	"dir.rotated(_rng.randf_range(-0.22, 0.22))": "_turned(dir, _rng.randf_range(-0.22, 0.22))",
	"func _dust(b: Being, n: int)": "func _turned(dir: Vector2, by: float) -> Vector2:\n\tvar x := Vector2(cos(by), sin(by))\n"
			+ "\treturn x * dir.x + Vector2(-x.y, x.x) * dir.y\n\n\nfunc _dust(b: Being, n: int)",
}
const GOAT_SWAPS := {
	"UI.player": "Game.local_player",
	"World.mountain_goats != self": "false",
	"Net.no_view": "false",
	"UI.eye().distance_to(p + global_position) > 900.0": "false",
	"Sfx.play_at(": "heard.append([",
	", -10.0, 1.35)": ", -10.0, 1.35])",
	"var hops: int = 0": "var hops: int = 0\nvar heard: Array = []",
}

var _pen: RefCounted
var _folk: Node2D
var _goats: Node2D
## Дом с открытой комнатой: котик в гостях стоит здесь.
var _visit: Node2D


func _run() -> void:
	_prepare()
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	_pen = Recorder.new()
	Recorder.pen = _pen
	var folk: GDScript = Recorder.open_node("res://scripts/entities/strange_folk.gd", FOLK_SWAPS)
	var goats: GDScript = Recorder.open_node("res://scripts/entities/mountain_goats.gd", GOAT_SWAPS)
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	_pen.out.put_u16(SCENES)
	_pen.out.put_u16(STEPS)
	var seen := {}
	for i in SCENES:
		var biome: String = ["mountains", biomes[i / 2 % biomes.size()], "city", biomes[i / 2 % biomes.size()]][i % 4]
		if not _open(_live(SEEDS[i % SEEDS.size()], biome, -1)):
			return
		_pen.out.put_var(_save.encode(_save.gather()))
		_folk = folk.new()
		root.add_child(_folk)
		_folk.set_process(false)
		_folk._rng.seed = 700 + i
		_folk._watch_in = _folk._rng.randf_range(folk.WATCH_FIRST.x, folk.WATCH_FIRST.y)
		_goats = goats.new()
		root.add_child(_goats)
		_goats.set_process(false)
		_goats.populate(5 if biome == "mountains" else 0, int(_world.world_seed))
		_scene(i, seen)
		_folk.free()
		_goats.free()
	var ok: bool = _pen.save(STRANGE_OUTPUT)
	print("Козы и странные существа — %d миров по %d кадров, %s, в %s" % [SCENES, STEPS, seen, STRANGE_OUTPUT])
	quit(0 if ok else 1)


func _scene(number: int, seen: Dictionary) -> void:
	_visit = null
	_hero.house = null
	_game.time_of_day = 0.3
	for frame in STEPS:
		_put_orders(_orders())
		var span: float = SPAN[_rng.randi_range(0, SPAN.size() - 1)]
		_pen.out.put_double(span)
		_folk._process(span)
		_goats._process(span)
		_put_answer(seen)
		if frame % DRAW_EVERY == number % DRAW_EVERY:
			_goats._draw()
			_pen.end_list()
			_folk._paint_under()
			_pen.end_list()
			_folk._draw()
			_pen.end_list()


# ------------------------------------------------------------------ ЧТО СЛУЧИЛОСЬ

## Котик идёт или оказывается в другом месте, а клетки рядом меняются.
func _orders() -> Array:
	var orders: Array = []
	var at: Vector2 = _hero.global_position
	match _rng.randi_range(0, 260):
		0, 1, 2:
			at = _some_place()
		3:
			_game.time_of_day = HOURS[_rng.randi_range(0, HOURS.size() - 1)]
			orders.append(["clock", _game.time_of_day])
		4:
			_visit = null if _visit != null else _any_house()
			_hero.house = _visit
			orders.append(["inside", _visit != null])
		5, 6, 7:
			var change := _change_ground()
			if not change.is_empty():
				orders.append(change)
		8:
			_folk._watch_in = 0.0
			orders.append(["hurry"])
		_:
			at += Vector2(_rng.randf_range(-3.0, 3.0), _rng.randf_range(-2.0, 2.0))
	_hero.global_position = at.clamp(Vector2.ZERO, Vector2(_world.W * 16 - 1, _world.H * 16 - 1))
	return orders


func _any_house() -> Node2D:
	var houses: Array = _world.village_houses
	return null if houses.is_empty() else houses[_rng.randi_range(0, houses.size() - 1)]


## У вершины, у гнезда, у гостей и просто на земле, а иногда в небе или под землёй.
func _some_place() -> Vector2:
	var goals: Array = []
	for goat in _goats.goats:
		goals.append(goat["pos"])
	for plant in _world.plants:
		if is_instance_valid(plant) and plant.kind == "nest":
			goals.append(plant.global_position)
	for being in _folk.beings:
		goals.append(being.pos)
	if not goals.is_empty() and _rng.randi_range(0, 2) > 0:
		var goal: Vector2 = goals[_rng.randi_range(0, goals.size() - 1)]
		var far: float = [50.0, 160.0][_rng.randi_range(0, 1)]
		return goal + Vector2(_rng.randf_range(-far, far), _rng.randf_range(-0.4 * far, 10.0))
	var x: int = _rng.randi_range(2, _world.W - 3)
	var y: float = _world.surface[x] * 16.0
	return Vector2(x * 16.0, y + [-12.0, -12.0, -12.0, -400.0, 300.0][_rng.randi_range(0, 4)])


## Клетка под козой, под гостем, у гнезда или рядом с котиком.
func _change_ground() -> Array:
	var spots: Array = [_hero.global_position + Vector2(_rng.randf_range(-220.0, 220.0), _rng.randf_range(0.0, 60.0))]
	for goat in _goats.goats:
		spots.append(goat["pos"])
	for being in _folk.beings:
		spots.append(being.pos)
		spots.append(being.pos)
	var near := Vector2(_rng.randf_range(-20.0, 20.0), _rng.randf_range(-20.0, 20.0))
	var c: Vector2i = _world.world_to_cell(spots[_rng.randi_range(0, spots.size() - 1)] + near)
	var tile: int = BLOCKS[_rng.randi_range(0, BLOCKS.size() - 1)]
	if not _world.in_bounds(c.x, c.y) or _world.machines.has(c):
		return []
	_world.set_tile(c.x, c.y, tile)
	return ["tile", c.x, c.y, tile]


func _put_orders(orders: Array) -> void:
	var out: StreamPeerBuffer = _pen.out
	out.put_double(_hero.global_position.x)
	out.put_double(_hero.global_position.y)
	out.put_u8(orders.size())
	for order: Array in orders:
		out.put_var(order)


# ------------------------------------------------------------------ ОТВЕТ

func _put_answer(seen: Dictionary) -> void:
	var out: StreamPeerBuffer = _pen.out
	out.put_u16(_goats.goats.size())
	for goat: Dictionary in _goats.goats:
		var hop: Dictionary = goat["hop"]
		var to: Vector2 = hop["to"] if not hop.is_empty() else goat["pos"]
		_put_numbers([goat["pos"].x, goat["pos"].y, goat["home"], goat["face"], goat["rest"],
				hop["t"] if not hop.is_empty() else -1.0, to.x, to.y, goat["bleat"], goat["fur"], _goats.goat_pos(goat).y])
	out.put_64(_goats._rng.state)
	out.put_u8(_goats.heard.size())
	seen["блеют"] = seen.get("блеют", 0) + _goats.heard.size()
	_goats.heard.clear()
	out.put_u16(_folk.beings.size())
	for b in _folk.beings:
		_put_numbers([["pyh", "puh", "mak", "roza"].find(b.kind), b.pos.x, b.pos.y, b.vel.y, b.facing, b.out, b.out_to,
				b.air, b.air_to, b.air_rate, b.puff_t, b.lie, b.wob, b.t, b.life, int(b.leaving), int(b.on_ground), int(b.wet)])
		var who: String = b.kind if b.ambient else "сторож"
		seen[who] = seen.get(who, 0) + 1
		if b.lie > 0.0:
			seen["плывёт"] = seen.get("плывёт", 0) + 1
	out.put_64(_folk._rng.state)
	out.put_double(_folk._watch_in)


func _put_numbers(numbers: Array) -> void:
	for number in numbers:
		_pen.out.put_double(number)
