extends "res://tools/toy_reference.gd"
## Эталон ADR-037: заводной котик (ADR-008). В каждом крае — комната с пультами: на двух ярусах с уступами, ямами, дверями и
## лужами и на земле внизу. У пультов сундуки, постройки, которые берут груз, плитки, датчики и ворота, а сверху мигают
## огоньки. Раз в секунду в окнах что-то меняют: собирают и правят ленту, пускают котика и зовут его на место, показывают ему
## вещь, — а кто-то копает у него под лапами и подкладывает мячик. Герой тем временем бегает рядом и крутит пульты.
## В engine/target/clockwork.bin — то же, что в toy.bin, и ещё после каждого кадра пульты в числах и слова о задачках, а раз в
## секунду — рисунок каждого пульта. То же самое повторяет engine/examples/verify_clockwork.rs.
##
##     python3 -B tools/ci_tool.py res://tools/clockwork_reference.gd --quit-after 2

const DESK_OUTPUT := "res://engine/target/clockwork.bin"
## Из чего собирают ленты. Блоки в каждом куске сходятся.
const PHRASES: Array[String] = ["шаг", "шаг шаг", "шаг шаг шаг", "кругом", "жди", "вверх", "вниз", "возьми", "положи", "покрась",
	"поставь", "копай", "рой", "пни", "пока шаг конец", "пока покрась шаг конец", "если вверх иначе шаг конец", "пока конец",
	"если копай конец шаг", "если кругом иначе покрась шаг конец", "поставь вверх", "копай шаг", "рой рой", "возьми кругом",
	"положи кругом", "если кругом конец"]
## Блоки и груз для сундуков.
const GOODS: Array[int] = [IDs.I.STONE, IDs.I.GLASS, IDs.I.SAND, IDs.I.CLAY, IDs.I.SNOW, IDs.I.LOG, IDs.I.COAL, IDs.I.COPPER_ORE,
	IDs.I.CRYSTAL, IDs.I.SPORE_FIBER, IDs.I.APPLE, IDs.I.FLOUR, IDs.I.EGG, IDs.I.MILK, IDs.I.CHERRY, IDs.I.BALL]
## Что берёт у котика груз.
const TAKERS: Array[String] = ["Chest", "Chest", "Burner", "Ember", "Press", "Oven", "WormFeeder", "OrderBox", "RequestBox"]
const FLOOR: Array[int] = [IDs.T.STONE, IDs.T.STONE, IDs.T.DIRT, IDs.T.SAND, IDs.T.PLANKS, IDs.T.BEDROCK, IDs.T.COAL_ORE]
const SNAGS: Array[int] = [IDs.T.STONE, IDs.T.GLASS, IDs.T.DOOR, IDs.T.DOOR_OPEN, IDs.T.LIGHT_DOOR, IDs.T.WATER, IDs.T.SNOW_HALF,
	IDs.T.LEAVES]
const TASK_WORDS: Array[String] = ["Задачка котика решена", "Остальные задачки", "Все задачки решены"]
## Рисунок пульта берёт у него эти поля.
const LOOKS: Array[String] = ["cell", "dir", "tape", "state", "why", "cur", "at_home", "cat", "face", "hold_id", "hold_n", "want_id",
	"paint", "_reps", "_from", "_slide", "_t", "_stood"]
const SWAPS := {
	"machine_base": {"func refresh_plate() -> void:": "func refresh_plate() -> void:\n\treturn"},
	"clockwork_console": {
		"if state == St.FAIL and PixelCanvas.can_draw():": "if false:",
		"2.0 if UI.touch_on else 1.0": "2.0 if phone else 1.0",
		"var _t: float = 0.0": "var _t: float = 0.0\nvar phone := false",
	},
}

var Console: GDScript
var Tasks: GDScript
var Recorder: GDScript
var _tr: GDScript
## Пульт, чьи draw_* идут в запись: он рисует вместо настоящего.
var _twin: GDScript
var _counts: Array[PackedFloat64Array] = []
var _tasks: Array[String] = []
var _solved: Array[String] = []


func _run() -> void:
	Console = load("res://scripts/machines/clockwork_console.gd")
	Tasks = load("res://scripts/core/clockwork_tasks.gd")
	Recorder = load("res://engine/tools/draw_recorder.gd")
	_tr = load("res://scripts/core/tr.gd")
	Tasks.in_scenario = true
	var family := ["res://scripts/machines/machine_base.gd", "res://scripts/machines/clockwork_console.gd"]
	_twin = Recorder.open_family(family, SWAPS)["clockwork_console"]
	_play_toys(DESK_OUTPUT, "Заводной котик")
	Recorder.pen = null


func _play_rooms(output: String, title: String) -> void:
	_seconds = 24
	super(output, title)


func _hear(text: String, color: Color) -> void:
	super(text, color)
	for start: String in TASK_WORDS:
		if text.begins_with(start):
			_solved.append(text)


## Задачки у каждого котика свои, с самого начала.
func _dress(number: int) -> Dictionary:
	Tasks.forget()
	Tasks._load()
	Tasks._known = {}
	_solved.clear()
	return super(number)


## Соседям с улицы здесь делать нечего.
func _is_street() -> bool:
	return false


func _desks() -> Array:
	return _world.machines.values().filter(func(m: Node2D) -> bool: return m.kind == "Clockwork")


# ------------------------------------------------------------------ КОМНАТА

func _furnish(room: Rect2i, circuit: int) -> void:
	super(room, circuit)
	var left: bool = _rng.randi_range(0, 1) == 0
	var part := Rect2i(room.position.x if left else room.end.x - 30, room.position.y, 30, 7)
	_firs = _firs.filter(func(at: Vector2i) -> bool: return at.x < part.position.x - 1 or at.x > part.end.x)
	_tier(part)
	part.position.y += part.size.y
	_tier(part)
	for i in 2:
		var c := _inside(room)
		while not _world.is_solid_cell(c + Vector2i.DOWN) and c.y < room.end.y - 1:
			c.y += 1
		if _world.get_tile_v(c) == IDs.T.AIR and not _world.machines.has(c):
			_desk(c)


## Ярус: пол с уступами и ямами, стены и двери на нём и два пульта.
func _tier(area: Rect2i) -> void:
	for c: Vector2i in _world.machines.keys():
		if area.has_point(c):
			var m: Node = _world.machines[c]
			_world.machines.erase(c)
			m.free()
	var top := area.end.y - 2
	var tops: Array[int] = []
	for x in range(area.position.x, area.end.x):
		var step: int = [0, 0, 0, 0, 0, 0, -1, 1, -2, 1][_rng.randi_range(0, 9)]
		top = clampi(top + step, area.end.y - 3, area.end.y - 1)
		tops.append(top)
		for y in range(area.position.y, area.end.y):
			_world.set_tile(x, y, IDs.T.AIR if y < top else FLOOR[_rng.randi_range(0, FLOOR.size() - 1)])
	for i in 2:
		var column := 7 + i * 15 + _rng.randi_range(-2, 2)
		_desk(Vector2i(area.position.x + column, tops[column] - 1))
	for i in 4:
		var column := _rng.randi_range(0, area.size.x - 1)
		var c := Vector2i(area.position.x + column, tops[column] - 1)
		if _world.machines.has(c):
			continue
		if _rng.randi_range(0, 2) == 0:
			for y in range(tops[column], area.end.y):
				_world.set_tile(c.x, y, IDs.T.AIR)
		else:
			_world.set_tile(c.x, c.y, SNAGS[_rng.randi_range(0, SNAGS.size() - 1)])


## Пульт и всё, что рядом: сундук вплотную, приёмники груза, плитка, датчик и ворота поодаль, а над пультом мигает огонёк.
func _desk(c: Vector2i) -> void:
	_build("Clockwork", c)
	if _rng.randi_range(0, 3) > 0:
		_box(c + [Vector2i.LEFT, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN][_rng.randi_range(0, 4)])
	for i in 4:
		var side: int = [-1, 1][i % 2]
		var at := _ground(c + Vector2i(side * _rng.randi_range(2, 7), 0))
		var kind: String = TAKERS[_rng.randi_range(0, TAKERS.size() - 1)]
		if kind == "Chest":
			_box(at)
		else:
			_build(kind, at)
	_build("Plate", _ground(c + Vector2i(_rng.randi_range(-6, 6), 0)))
	_build(TOYS[_rng.randi_range(0, 1)], _ground(c + Vector2i([-6, -5, 5, 6][_rng.randi_range(0, 3)], 0)))
	if _rng.randi_range(0, 2) > 0:
		_build("Ember", c + Vector2i(0, -4))
		_build(["Blinker", "Blinker", "Lever"][_rng.randi_range(0, 2)], c + Vector2i(0, -3))
		var ember: Node = _world.machines.get(c + Vector2i(0, -4))
		if ember != null and ember.kind == "Ember":
			ember.dir = 1
			ember.coal = 8


## Сундук с блоками и грузом, иногда пустой или полный, а рядом датчик «ЯЩИК».
func _box(c: Vector2i) -> void:
	_build("Chest", c)
	var chest: Node = _world.machines.get(c)
	if chest == null or chest.kind != "Chest":
		return
	_fill(chest)
	var at := c + Vector2i.UP
	_build("Sensor", at)
	var sensor: Node = _world.machines.get(at)
	if sensor != null and sensor.kind == "Sensor":
		sensor.dir = [3, 5][_rng.randi_range(0, 1)]


func _fill(chest: Node) -> void:
	var stock := _rng.randi_range(0, 6)
	var full: bool = stock == 0
	for i in chest.slots.size():
		var held: bool = full or stock > 1 and _rng.randi_range(0, 4) == 0
		var id: int = GOODS[_rng.randi_range(0, GOODS.size() - 1)]
		chest.slots[i] = ItemStack.new(id, 99 if full else _rng.randi_range(1, 7)) if held else ItemStack.new()


## Пол под этой клеткой.
func _ground(c: Vector2i) -> Vector2i:
	while _world.is_solid_cell(c):
		c.y -= 1
	for k in 4:
		if _world.is_solid_cell(c + Vector2i.DOWN):
			break
		c.y += 1
	return c


# ------------------------------------------------------------------ ИГРА

func _call_shades() -> Array:
	var call := super()
	var desks := _desks()
	for m: Node2D in desks:
		if _rng.randi_range(0, 2) > 0:
			_order(m)
	for i in 3 if not desks.is_empty() else 0:
		_meddle(desks[_rng.randi_range(0, desks.size() - 1)])
	return call


## Что-то велеть из окна пульта. Котика, который идёт по ленте, чаще не трогают.
func _order(m: Node2D) -> void:
	var busy: bool = m.state == m.St.RUN
	match _rng.randi_range(0, 40 if busy else 14):
		0:
			_ask(m, ["stop"], [[m.ACT_STOP, 0]])
		1, 2:
			_ask(m, ["home"], [[m.ACT_HOME, 0]])
		3:
			var slow := _rng.randi_range(0, 1)
			_ask(m, ["slow", slow], [[m.ACT_SLOW, slow]])
		4, 5:
			_show(m)
		6:
			_edit(m)
			_ask(m, ["run"], [[m.ACT_RUN, 0]])
		7:
			_ask(m, ["run"], [[m.ACT_RUN, 0]])
		_:
			if not busy:
				var cells := _program()
				_ask(m, ["load", _whole(cells)], Console.load_ops(cells))
				_ask(m, ["run"], [[m.ACT_RUN, 0]])


## Команда окна словами, чем её выполняет игра, что она ответила последней и куда подпрыгнул груз, который не влез в сундук.
func _ask(m: Node2D, words: Array, ops: Array) -> void:
	var said := ""
	var lying: Array = _save._item_nodes()
	for op: Array in ops:
		said = m.net_cmd(_hero, op[0], op[1])
	var tosses := PackedFloat64Array()
	for e: Node2D in _save._item_nodes():
		if not lying.has(e):
			tosses.append_array([e.vel.x, e.vel.y, e.count])
	_acts.append(["console", m.cell] + words + [_tr.shown(said), tosses])


## Показать котику вещь из рюкзака, а иногда пустую ячейку: чего в рюкзаке нет, того и не покажешь.
func _show(m: Node2D) -> void:
	if _rng.randi_range(0, 3) == 0:
		_ask(m, ["want", IDs.I.NONE], [[m.ACT_WANT, m.WANT_ANY]])
		return
	var slots: Array = _hero.inv.slots
	var slot := _rng.randi_range(10, slots.size() - 1)
	if _rng.randi_range(0, 3) > 0:
		slots[slot] = ItemStack.new(GOODS[_rng.randi_range(0, GOODS.size() - 1)], _rng.randi_range(1, 9))
		_acts.append(["bag", slot, slots[slot].id, slots[slot].count])
	var id: int = slots[slot].id
	if slots[slot].is_empty():
		var known := slots.map(func(stack: ItemStack) -> int: return stack.id)
		id = GOODS.filter(func(thing: int) -> bool: return not known.has(thing)).front()
	_ask(m, ["want", id], [[m.ACT_WANT, slot]])


func _edit(m: Node2D) -> void:
	for i in _rng.randi_range(1, 4):
		var at: int = _rng.randi_range(0, mini(m.tape_len(), 15))
		match _rng.randi_range(0, 9):
			0:
				_ask(m, ["clear"], [[m.ACT_CLEAR, 0]])
			1, 2, 3:
				_ask(m, ["erase", at], [[m.ACT_ERASE, at]])
			4:
				var times := _rng.randi_range(1, 12)
				_ask(m, ["times", at, times], [[m.ACT_NUM, m.insert_arg(at, times)]])
			_:
				var cmd := _rng.randi_range(1, 17)
				_ask(m, ["add", at, cmd], [m.insert_op(at, cmd)])


## Лента из нескольких кусков, иногда повторённых.
func _program() -> Array:
	var cells: Array = []
	while true:
		var words := PHRASES[_rng.randi_range(0, PHRASES.size() - 1)]
		if _rng.randi_range(0, 3) == 0:
			words = "повтори %d %s %s конец" % [_rng.randi_range(2, 9), words, PHRASES[_rng.randi_range(0, 13)]]
		var more: Array = Console.words_to_tape(words)[0]
		if cells.size() + more.size() > Balance.CLOCKWORK_TAPE or not cells.is_empty() and _rng.randi_range(0, 4) == 0:
			break
		cells += more
	return cells


func _whole(cells: Array) -> PackedByteArray:
	var bytes := PackedByteArray(cells)
	bytes.resize(Balance.CLOCKWORK_TAPE)
	return bytes


## Рядом с котиком что-то поменялось: блок, вещи в сундуке, рычаг или мячик перед носом.
func _meddle(m: Node2D) -> void:
	var all: Array = _world.machines.values()
	match _rng.randi_range(0, 6):
		0, 1:
			var c: Vector2i = m.cat_cell() + Vector2i(_rng.randi_range(-2, 2), _rng.randi_range(-1, 1))
			if _world.machines.has(c) or not _world.in_bounds(c.x, c.y) or _world.get_tile_v(c) == IDs.T.BEDROCK:
				return
			var id: int = IDs.T.AIR if _world.get_tile_v(c) != IDs.T.AIR else SNAGS[_rng.randi_range(0, SNAGS.size() - 1)]
			_world.set_tile(c.x, c.y, id)
			_acts.append(["tile", c.x, c.y, id])
		2, 3:
			var boxes := all.filter(func(box: Node2D) -> bool:
				return box.kind == "Chest" and box.global_position.distance_to(m.global_position) < 140.0)
			if not boxes.is_empty():
				var chest: Node = boxes[_rng.randi_range(0, boxes.size() - 1)]
				_fill(chest)
				_acts.append(["chest", all.find(chest), chest.slots.map(func(s: ItemStack) -> Array: return [s.id, s.count])])
		4:
			var levers := all.filter(func(lever: Node2D) -> bool: return lever.kind == "Lever")
			if not levers.is_empty():
				var lever: Node = levers[_rng.randi_range(0, levers.size() - 1)]
				lever.set_on(not lever.on)
				_acts.append(["press", all.find(lever)])
		_:
			var balls := _all_balls()
			if balls.is_empty():
				return
			var number := _rng.randi_range(0, balls.size() - 1)
			var feet: Vector2 = m.global_position + m._cat_px()
			var at := feet + Vector2(m.facing() * _rng.randf_range(-4.0, 22.0), _rng.randf_range(-20.0, -4.0))
			balls[number].global_position = at
			balls[number].vel = Vector2.ZERO
			_acts.append(["ball", number, at])


## Герой то и дело оказывается рядом с котиком: поставить блок ему в лапы тот не должен.
func _carry() -> Array:
	var desks := _desks()
	if desks.is_empty() or _rng.randi_range(0, 1) == 0:
		return super()
	var m: Node2D = desks[_rng.randi_range(0, desks.size() - 1)]
	var at: Vector2 = m.global_position + m._cat_px() + Vector2(_rng.randf_range(-40.0, 40.0), _rng.randf_range(-30.0, -4.0))
	if _world.rect_solid_hero(Rect2(at - _hero.body * 0.5, _hero.body)):
		return []
	_hero.global_position = at
	_hero.vel = Vector2.ZERO
	return ["stand", at]


## Правой кнопкой пульт поворачивают, а изредка и забирают в рюкзак.
func _decide() -> void:
	super()
	var desk := _near(_desks(), 110.0)
	if desk != null and _rng.randi_range(0, 20) == 0:
		_aim = desk.global_position
		_hero.test_input["mouse"] = _aim
		_held[KEY_X] = _rng.randi_range(0, 60) == 0


# ------------------------------------------------------------------ ОТВЕТ

func _note_frame() -> void:
	super()
	var row := PackedFloat64Array()
	for m: Node2D in _desks():
		var feet: Vector2 = m._cat_px()
		row.append_array(_console(m) + [feet.x, feet.y, m.facing()])
	_counts.append(row)
	_tasks.append("\n".join(_solved))
	_solved.clear()


func _noted() -> Dictionary:
	var out := super()
	out.merge({"desks": _counts.duplicate(), "tasks": _tasks.duplicate(), "sketch": _sketch()})
	_counts.clear()
	_tasks.clear()
	return out


## Каждый пульт на мониторе и на телефоне. Построек, которые показали котику или дали ему нести, здесь нет: их значки игра
## снимает с экрана.
func _sketch() -> PackedByteArray:
	var canvas: RefCounted = Recorder.new()
	Recorder.pen = canvas
	for m: Node2D in _desks():
		var plain: bool = _is_plain(m.want_id) and _is_plain(m.hold_id)
		canvas.out.put_u8(int(plain))
		if not plain:
			continue
		canvas.out.put_double(m._t)
		var twin: Node2D = _twin.new()
		for field: String in LOOKS:
			twin.set(field, m.get(field))
		for phone: bool in [false, true]:
			twin.phone = phone
			twin._draw()
			canvas.end_list()
		twin.free()
	return canvas.pack()


func _is_plain(id: int) -> bool:
	return id == IDs.I.NONE or not String(root.get_node("DB").item_place(id)).begins_with("machine:")
