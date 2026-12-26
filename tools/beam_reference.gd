extends SceneTree
## Эталон ADR-037: лучи света и логика на них. Настоящие Beams и постройки игры стоят на случайных
## полях, каждый шаг что-то меняется и идёт время. Выгрузку читает engine/examples/verify_beam.rs.

const OUTPUT := "res://engine/target/beam.bin"
const SEEDS := [31337, 4242, 12345]
const FIELDS := 30
const STEPS := 60
const SIZE := Vector2i(34, 20)
## Кадр накопителя, с.
const FRAME := 0.05

## Чего на поле больше: источники и оптика, потом логика и приёмники.
const KINDS := ["Burner", "Burner", "Burner", "Collector", "Ember", "Ember", "Ember", "Mirror", "Mirror", "Mirror",
	"Mirror", "Prism", "Mixer", "Mixer", "ColorGlass", "Shutter", "Shutter", "Lever", "Blinker", "Delay", "Latch",
	"Counter", "Neuron", "Accumulator", "SignalLamp", "Pharos", "SporeBed", "Chest"]
const POSITIONS := {"Burner": 8, "Mirror": 8, "Shutter": 2, "Delay": 6}
const FLAMES := [0, 1, 1, 2, 4, 7]

var _world: Node
var _machines: GDScript
var _beams: RefCounted
var _rng := RandomNumberGenerator.new()
var _corner := Vector2i.ZERO
var _weak_segments := 0
## Рисунок лучей: его правила лежат в WorldFX.
var _fx: Node2D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# Постройки обращаются к автозагрузкам: в режиме --script они есть только сейчас.
	_world = root.get_node("World")
	_machines = load("res://scripts/machines/machine_base.gd")
	_fx = load("res://scripts/ui/world_fx.gd").new()
	root.get_node("Game").time_of_day = 0.5
	var fields: Array = []
	for seed_value in SEEDS:
		_rng.seed = seed_value
		for number in FIELDS:
			fields.append(_field(number))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes({"solid": _world._solid_tbl, "lanterns": _lanterns(),
			"glyphs": _glyphs(), "fields": fields}))
	var ok := file.get_error() == OK and _weak_segments == 0
	file.close()
	if _weak_segments > 0:
		printerr("Сила отрезка бывает не единицей: ", _weak_segments)
	_fx.free()
	print("Лучи — %d полей по %d шагов в %s" % [fields.size(), STEPS, OUTPUT])
	quit(0 if ok else 1)


## Одно поле: клетки, постройки и то, что получилось после каждого шага.
func _field(number: int) -> Dictionary:
	# Каждое четвёртое поле — у края мира.
	var room := Vector2i(_world.W, _world.H) - SIZE
	_corner = Vector2i(_rng.randi_range(0, room.x), _rng.randi_range(0, room.y))
	if number % 4 == 0:
		_corner = room * Vector2i(_rng.randi_range(0, 1), _rng.randi_range(0, 1))
	var tiles := PackedByteArray()
	tiles.resize(_world.W * _world.H)
	_world.tiles = tiles
	_world.machines = {}
	_beams = load("res://scripts/world/beams.gd").new()
	_world.beams = _beams
	_world._light_doors_reset()
	var rock := PackedInt32Array()
	for i in _rng.randi_range(0, 90):
		rock.append_array([_somewhere(), _some_tile()])
	for i in _rng.randi_range(0, 8):
		rock.append_array(_garland())
	for i in range(0, rock.size(), 2):
		_world.tiles[rock[i]] = rock[i + 1]
	var placed: Array = []
	for i in _rng.randi_range(5, 70):
		var at := _somewhere()
		if _world.tiles[at] == IDs.T.AIR and not _world.machines.has(_cell(at)):
			placed.append(_place(at))
	for cell in _world.machines:
		if _rng.randf() < 0.25:
			rock.append_array(_shut_corner(cell))
	var steps: Array = []
	var time := _rng.randf_range(0.0, 500.0)
	for i in STEPS:
		var action := _act() if i > 0 else []
		time += _rng.randf_range(0.0, 0.3) if _rng.randf() < 0.95 else _rng.randf_range(-0.3, 6.0)
		_beams.clock(time)
		if _beams.dirty:
			_beams.rebuild()
			_world.update_light_doors()
			# Дверь меняет клетки, и коллекторы над ней и под ней пересчитали небо. Здесь оно задано полем.
			for m in _world.machines.values():
				if m.kind == "Collector":
					m.sky_open = m.get_meta("sky")
		steps.append(_result(action, time))
		for m in _world.machines.values():
			if m.kind == "Accumulator":
				m._process(FRAME)
	for m in _world.machines.values():
		m.free()
	_world.machines = {}
	return {"rock": rock, "placed": placed, "steps": steps}


## Ряд фонариков. Изредка такой длинный, что огоньки бегут по нему не до конца.
func _garland() -> PackedInt32Array:
	var start := _cell(_somewhere())
	var length := _rng.randi_range(1, 16)
	if _rng.randf() < 0.05:
		start.x = maxi(start.x - 90, 0)
		length = 120
	var row := PackedInt32Array()
	for x in range(start.x, mini(start.x + length, _world.W)):
		row.append_array([start.y * _world.W + x, IDs.T.GARLAND])
	return row


## Две стены у угла постройки: наискосок луч к ней не пройдёт.
func _shut_corner(cell: Vector2i) -> PackedInt32Array:
	var walls := PackedInt32Array()
	for side in [Vector2i([-1, 1][_rng.randi_range(0, 1)], 0), Vector2i(0, [-1, 1][_rng.randi_range(0, 1)])]:
		var wall: Vector2i = cell + side
		if _world.in_bounds(wall.x, wall.y) and not _world.machines.has(wall):
			walls.append_array([wall.y * _world.W + wall.x, IDs.T.STONE])
			_world.tiles[walls[-2]] = IDs.T.STONE
	return walls


func _somewhere() -> int:
	return (_corner.y + _rng.randi_range(0, SIZE.y - 1)) * _world.W + _corner.x + _rng.randi_range(0, SIZE.x - 1)


func _cell(index: int) -> Vector2i:
	return Vector2i(index % _world.W, index / _world.W)


func _some_tile() -> int:
	return [IDs.T.STONE, IDs.T.STONE, IDs.T.GLASS, IDs.T.WATER, IDs.T.LIGHT_DOOR, IDs.T.LIGHT_DOOR_OPEN,
			IDs.T.DOOR, IDs.T.GARLAND, IDs.T.GARLAND][_rng.randi_range(0, 8)]


## Поставить случайную постройку. Возвращает её запись: клетка, вид, положение и настройки.
func _place(at: int) -> Array:
	var kind: String = KINDS[_rng.randi_range(0, KINDS.size() - 1)]
	var m: Node = _machines.create(kind)
	m.kind = kind
	m.cell = _cell(at)
	var turns: bool = m.can_turn
	m.dir = _rng.randi_range(0, int(POSITIONS.get(kind, 4)) - 1) if turns else 0
	var setup := PackedInt32Array()
	match kind:
		"Burner":
			setup = [FLAMES[_rng.randi_range(0, FLAMES.size() - 1)]]
			_set_flame(m, setup[0])
		"Collector":
			setup = [_rng.randi_range(0, 1)]
			m.sky_open = setup[0] == 1
			m.set_meta("sky", m.sky_open)
		"Ember":
			setup = [1 << _rng.randi_range(0, 2), _rng.randi_range(0, 1)]
			m.color = setup[0]
			m.sunny = setup[1] == 1
		"Mirror":
			setup = [int(_rng.randf() < 0.3)]
			m.half = setup[0] == 1
		"ColorGlass":
			setup = [m.FILTERS[_rng.randi_range(0, 5)]]
			m.filter = setup[0]
		"Shutter":
			setup = [_rng.randi_range(0, 1)]
			m.mode = setup[0]
		"Lever":
			setup = [_rng.randi_range(0, 1)]
			m.on = setup[0] == 1
		"Neuron":
			for side in 4:
				setup.append(_rng.randi_range(m.W_MIN, m.W_MAX))
			setup.append(_rng.randi_range(-2, 5))
			m.weights = setup.slice(0, 4)
			m.threshold = setup[4]
		"Accumulator":
			var color: int = [0, 1, 2, 4, 7][_rng.randi_range(0, 4)]
			setup = [_rng.randi_range(1, 119) if color != 0 else 0, color, _rng.randi_range(0, 1)]
			m.stored = float(setup[0])
			m.color = color
			m.mode = setup[2]
	_world.machines[m.cell] = m
	_beams.note_machines()
	return [at, kind, m.dir, setup]


func _set_flame(m: Node, color: int) -> void:
	m.color = color
	m.burn_left = 60.0 if color != 0 else 0.0
	_beams.mark_dirty()


## Случайное действие игрока.
func _act() -> Array:
	var at := _somewhere()
	var cells: Array = _world.machines.keys()
	var m: Node = _world.machines[cells[_rng.randi_range(0, cells.size() - 1)]] if not cells.is_empty() else null
	match _rng.randi_range(0, 9):
		0, 1, 2, 3:
			if m != null and m.can_turn:
				m.turn()
				return ["turn", _index(m), m.turn_steps]
		4, 5:
			if m != null and m.kind == "Lever":
				m.set_on(not m.on)
				return ["lever", _index(m)]
			if m != null and m.kind == "Burner":
				var flame: int = FLAMES[_rng.randi_range(0, FLAMES.size() - 1)]
				_set_flame(m, flame)
				return ["flame", _index(m), flame]
			if m != null and m.kind == "Accumulator":
				m.set_mode(1 - m.mode)
				return ["store", _index(m)]
		6:
			if m != null and cells.size() > 3:
				_world.machines.erase(m.cell)
				var was := _index(m)
				m.free()
				_beams.note_machines()
				return ["remove", was]
		7:
			if _world.tiles[at] == IDs.T.AIR and not _world.machines.has(_cell(at)):
				return ["place", at, _place(at)]
		8:
			if not _world.machines.has(_cell(at)):
				_world.tiles[at] = _some_tile() if _world.tiles[at] == IDs.T.AIR else IDs.T.AIR
				_beams.mark_dirty()
				return ["tile", at, _world.tiles[at]]
	return []


func _index(m: Node) -> int:
	return m.cell.y * _world.W + m.cell.x


## Всё, что видно снаружи после шага: числа подряд, чтобы файл не разрастался.
func _result(action: Array, time: float) -> Dictionary:
	var segments := PackedInt32Array()
	for s in _beams.segments:
		segments.append_array([s["from"].x, s["from"].y, s["to"].x, s["to"].y, s["dir"], s["color"], s["air"],
				int(s.get("faint", false))])
		_weak_segments += int(s["strength"] != 1.0)
	var beads := PackedInt32Array()
	for bead in ColorMarks.beads(_beams.segments, _beams.cells):
		beads.append_array([bead["cell"].x, bead["cell"].y, bead["mask"]])
	var breaks := PackedInt32Array()
	for b in _beams.break_points:
		breaks.append_array([b["cell"].x, b["cell"].y, b["color"], int(b["reason"] == "wall")])
		var reach: Dictionary = b.get("reach", {})
		for dir in 8:
			breaks.append(int(reach.get(dir, -1)))
	var light := PackedInt32Array()
	for c: Vector2i in _beams.cells:
		light.append_array([c.y * _world.W + c.x, _beams.cells[c], _beams.strong_cells.get(c, 0)])
	var doors := PackedInt32Array(_beams.lit_doors.keys())
	doors.sort()
	var open := PackedInt32Array()
	var door: int = _world.tiles.find(IDs.T.LIGHT_DOOR_OPEN)
	while door >= 0:
		open.append(door)
		door = _world.tiles.find(IDs.T.LIGHT_DOOR_OPEN, door + 1)
	var sources: Array = []
	for at in _beams.hit_sources:
		var from := PackedInt32Array([at])
		for m in _beams.hit_sources[at]:
			from.append(_index(m))
		sources.append(from)
	var states: Array = []
	var stored := PackedFloat64Array()
	for m in _world.machines.values():
		states.append(_state(m))
		if m.kind == "Accumulator":
			stored.append(m.stored)
	return {"action": action, "time": time, "changed": _beams.changed, "segments": segments, "breaks": breaks,
			"light": light, "doors": doors, "open": open, "sources": sources, "states": states, "stored": stored,
			"lines": _lines(), "garlands": _garlands(), "beads": beads}


## Семь знаков цвета, построчно, включая пустую рамку каждой бусины.
func _glyphs() -> PackedByteArray:
	var out := PackedByteArray()
	for mask in range(1, 8):
		var glyph := ColorMarks.glyph(mask)
		for y in ColorMarks.SIZE:
			for x in ColorMarks.SIZE:
				out.append(int(glyph.has(Vector2i(x, y))))
	return out


## Нитки в работе: клетка левого фонарика и чем горит каждый.
func _garlands() -> Array:
	var out: Array = []
	for left: Vector2i in _beams.garlands.lines:
		var lit: PackedByteArray = _beams.garlands.lines[left]["lit"]
		out.append(PackedInt32Array([left.y * _world.W + left.x]) + PackedInt32Array(Array(lit)))
	return out


## Холст для фонарика: прямоугольники подряд, место и цвет.
class Rects extends RefCounted:
	var list := PackedFloat32Array()

	func draw_rect(rect: Rect2, color: Color) -> void:
		list.append_array([rect.position.x, rect.position.y, rect.size.x, rect.size.y,
				color.r, color.g, color.b, color.a])


## Фонарик в работе, тёмный и всех цветов.
func _lanterns() -> Array:
	var garlands: GDScript = load("res://engine/tools/draw_recorder.gd").open("res://scripts/world/garlands.gd")
	var out: Array = []
	for light in 8:
		var canvas := Rects.new()
		garlands.draw_lantern(canvas, Vector2(48, 32), light)
		out.append(canvas.list)
	return out


## Линии на экране: луч от и до, потом кресты обрывов — где стоят и куда смотрят.
func _lines() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for s in _beams.segments:
		var span: Dictionary = _fx.beam_span(s)
		out.append_array([span["a"].x, span["a"].y, span["b"].x, span["b"].y])
	for b in _beams.break_points:
		var at: Vector2 = _fx.break_mark_at(b["cell"], b["reason"])
		var face: Vector2 = _fx._break_face(b["cell"])
		out.append_array([at.x, at.y, face.x, face.y])
	return out


## Память постройки: что она увидела на прошлом проходе, что на текущем и что решила.
## Сундук и источники света о лучах не помнят ничего.
func _state(m: Node) -> PackedInt32Array:
	match m.kind:
		"Burner":
			return [m.light_stop, m._stop_now]
		"Mixer":
			return [m._held, m.inputs, m._held_budget, m._best_budget]
		"ColorGlass":
			return [m._passed, m._passed_now]
		"Shutter":
			return [m._held, m._ctrl, m._through, m._through_now]
		"Lever":
			return [m._passed, m._passed_now]
		"Blinker":
			return [m.on, m._passed, m._passed_now]
		"Delay":
			return PackedInt32Array([m._in, m._in_now, m.out_code, m._head]) + PackedInt32Array(Array(m._buf))
		"Latch":
			return [m.on, m.color, m.out_dir, m._in, m._in_now, m._prev, m._primed]
		"Counter":
			return [m.value, m._carry_until if m.carry else -1, m.color, m.out_dir, m._in, m._in_now, m._prev, m._primed]
		"Neuron":
			return [m.firing, m._in, m._in_now]
		"Accumulator":
			return [m.color, m._emitting, m._fed_pass, m._fed, m._seen]
		"SignalLamp":
			return [m._beam_color, m._color_now]
		"Pharos":
			return [m.color]
		"SporeBed":
			return [m._mask]
	return []
