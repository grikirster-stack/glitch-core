extends "res://tools/play_reference.gd"
## Эталон ADR-037: котик и канатка. В каждом крае — комната с линиями: лифты в шахтах, канаты между
## площадками и опорами в воздухе, луч в одну из опор. Котик садится в гондолы, выходит на
## остановках, выпрыгивает на ходу, падает в шахту, зовёт гондолу к опоре, ставит и снимает опоры,
## натягивает канаты, вешает и забирает гондолы, а гондолы ходят.
## В engine/target/cable.bin — файлы, ввод и что вышло после каждого кадра. То же самое повторяет
## engine/examples/verify_cable.rs.
##
##     python3 -B tools/ci_tool.py res://tools/cable_reference.gd --quit-after 2

const CABLE_OUTPUT := "res://engine/target/cable.bin"
## Что котик затевает на земле и в гондоле. Затея длится от четверти секунды до трёх секунд.
const PLANS: Array[String] = ["board", "board", "board", "call", "call", "call", "rope", "rope", "raise", "hang", "hang", "hang",
	"take", "take", "hold", "walk"]
const RIDES: Array[String] = ["wait", "wait", "wait", "leave", "leap"]
## Начало того, что игра говорит о канатке, и номер `Lift` ядра.
const WORDS: Dictionary[String, int] = {
	"Ты в гондоле": 1,
	"Гондола едет — ": 2,
	"Гондола едет к этой опоре": 3,
	"К опоре не идёт канат": 4,
	"Гондолу вешают у опоры с канатом: две опоры и трос": 4,
	"На этом канате нет гондолы": 5,
	"Канат натянут": 6,
	"Рядом нет второй опоры": 7,
	"Опора стоит. Поставь вторую": 7,
	"Эти опоры уже связаны": 8,
	"К опоре уже идут два каната": 9,
	"Опоры уже на одном канате": 10,
	"Далеко: канат": 11,
	"Гондоле не пройти": 12,
	"Опора рядом есть": 13,
	"Гондола на канате": 14,
	"Гондолу вешают у опоры с канатом: наведи": 15,
	"Далеко": 16,
	"На этом канате уже есть гондола": 17,
}
const LIFT := 100
const ROPED := 6

var _plan := ""
var _plan_left := 0
## К опоре котик на этот раз не подходит, а тянется с места.
var _still := false
var _pylons: GDScript
## Комната в пикселях мира. Котик из неё не выходит: на курорте за ней своя канатка и свой прокат.
var _room := Rect2()
var _built := 0


func _run() -> void:
	_prepare()
	_pylons = load("res://scripts/machines/pylon.gd")
	_game.connect("notification", _hear)
	_play_rooms(CABLE_OUTPUT, "Котик и канатка")


func _hear(text: String, _color: Color) -> void:
	for start: String in WORDS:
		if not text.begins_with(start):
			continue
		# «Далеко» говорят и лапы, когда до клетки не достать.
		if text == "Далеко" and _aim.distance_to(_hero.global_position) > _hero.REACH:
			return
		_told = LIFT + WORDS[start] + (LIFT * text.to_int() if WORDS[start] == ROPED else 0)
		return


# ------------------------------------------------------------------ КОМНАТА

func _build_room(seed_value: int, biome: String, _garden: bool) -> PackedByteArray:
	super(seed_value, biome, true)
	for i in _hero.inv.slots.size():
		_hero.inv.slots[i] = ItemStack.new()
	# Троса то много, то ни одного: тогда новая опора стоит без каната.
	var row: Array[int] = [IDs.I.PYLON, IDs.I.CABLE, IDs.I.GONDOLA, IDs.I.NONE, IDs.I.STONE]
	for i in row.size():
		if row[i] != IDs.I.NONE and (row[i] != IDs.I.CABLE or _rng.randi_range(0, 3) > 0):
			_hero.inv.slots[i] = ItemStack.new(row[i], _rng.randi_range(5, 30))
	return _save.encode(_save.gather())


## Земля с холмами, а над ней пять-шесть станций: на земле, на площадке, на краю башни с шахтой
## и просто в воздухе. Соседние связаны канатом, если гондола под ним пройдёт. В одной из комнат
## станция сперва одна.
func _furnish(room: Rect2i, _circuit: int) -> void:
	_room = Rect2(room.position * 16, room.size * 16)
	var top := room.end.y - 3
	for x in range(room.position.x, room.end.x):
		if _rng.randi_range(0, 4) == 0:
			top = clampi(top + _rng.randi_range(-1, 1), room.end.y - 5, room.end.y - 2)
		for y in range(top, room.end.y):
			_world.set_tile(x, y, IDs.T.STONE)
	_built += 1
	var stations: Array[Vector2i] = []
	var x := room.position.x + _rng.randi_range(2, 4)
	while x < room.end.x - 4 and (_built != 4 or stations.is_empty()):
		stations.append_array(_station(room, x))
		x += _rng.randi_range(6, 14)
	var cable: Node2D = _world.cableway
	for i in stations.size() - 1:
		if _rng.randi_range(0, 4) > 0 and cable.can_link(stations[i], stations[i + 1]) == "":
			cable.link(stations[i], stations[i + 1])
	for c in stations:
		if _rng.randi_range(0, 3) == 0:
			cable.add_cabin(c)
	for i in 3:
		_light(room, stations[_rng.randi_range(0, stations.size() - 1)])


## Одна или две опоры в этом столбце.
func _station(room: Rect2i, x: int) -> Array[Vector2i]:
	var ground := room.position.y
	while not _world.is_solid_cell(Vector2i(x, ground)):
		ground += 1
	var kind := _rng.randi_range(0, 4)
	var high := _rng.randi_range(room.position.y + 4, ground - 5)
	var spots: Array[Vector2i] = []
	if kind == 0:
		spots = [Vector2i(x, ground - 1)]
	elif kind == 1:
		for dx in range(-_rng.randi_range(0, 2), _rng.randi_range(1, 3)):
			_world.set_tile(x + dx, high + 1, IDs.T.LOG)
		spots = [Vector2i(x, high)]
	elif kind == 2:
		spots = [Vector2i(x, high)]
	else:
		# Лифт: башня слева или справа от шахты, и гондола наверху вровень с её крышей.
		var side := [-1, 1][_rng.randi_range(0, 1)] as int
		for y in range(high + 1, ground - (2 if kind == 3 else 0)):
			for k in range(1, 3):
				_world.set_tile(x + side * k, y, IDs.T.STONE)
		spots = [Vector2i(x, ground - 1), Vector2i(x, high)]
		if _rng.randi_range(0, 1) == 0:
			spots.reverse()
	return spots.filter(func(c: Vector2i) -> bool: return _pylons.room_ok(c) and _machines.place_machine("Pylon", c))


## Огонёк, который светит в опору, иногда через рычаг.
func _light(room: Rect2i, c: Vector2i) -> void:
	var side := [-1, 1][_rng.randi_range(0, 1)] as int
	var ember := c + Vector2i(side * 4, 0)
	if not room.has_point(ember) or not _machines.place_machine("Ember", ember):
		return
	var fire: Node2D = _world.machines[ember]
	fire.dir = 2 if side > 0 else 0
	fire._on_turned()
	fire.add_coal(4)
	var lever := c + Vector2i(side * 2, 0)
	if _rng.randi_range(0, 1) == 0 and _machines.place_machine("Lever", lever):
		_world.machines[lever].set_on(_rng.randi_range(0, 1) == 0)


func _plant_room(_room: Rect2i, _gap: int) -> void:
	pass


# ------------------------------------------------------------------ ИГРА

## Иногда котик оказывается у гондолы, над шахтой или у опоры: пешком он дошёл бы не скоро.
func _call_shades() -> Array:
	if _hero.riding >= 0 or not _hero.on_ground or _rng.randi_range(0, 4) == 0:
		return []
	var spots: Array[Vector2] = []
	for cab: Dictionary in _world.cableway.cabins:
		var floor_at: Vector2 = _world.cableway.cabin_floor(cab)
		spots.append_array([floor_at + Vector2(_rng.randf_range(-20.0, 20.0), -11.5), floor_at + Vector2(0.0, -44.0)])
	for m: Node2D in _world.machines.values():
		if m.kind == "Pylon":
			spots.append(m.global_position + Vector2(_rng.randf_range(-39.0, 39.0), -3.5))
	spots = spots.filter(func(at: Vector2) -> bool:
		return _room.has_point(at) and not _world.rect_solid_hero(Rect2(at - Vector2(6.0, 11.0), Vector2(12.0, 22.0))))
	if spots.is_empty():
		return []
	var at: Vector2 = spots[_rng.randi_range(0, spots.size() - 1)]
	_hero.global_position = at
	_hero.vel = Vector2.ZERO
	return ["stand", at]


## Ближайшая к котику гондола, пустой ответ — их нет.
func _nearest_cabin() -> Dictionary:
	var best: Dictionary = {}
	for cab: Dictionary in _world.cableway.cabins:
		if best.is_empty() or _far(cab) < _far(best):
			best = cab
	return best


func _far(cab: Dictionary) -> float:
	return _world.cableway.seat(cab).distance_to(_hero.global_position)


func _nearest_pylon() -> Node2D:
	var best: Node2D = null
	for m: Node2D in _world.machines.values():
		if m.kind == "Pylon" and (best == null or m.global_position.distance_to(_hero.global_position)
				< best.global_position.distance_to(_hero.global_position)):
			best = m
	return best


func _walk_to(x: float) -> void:
	var gap := x - _hero.global_position.x
	_held[KEY_D] = gap > 5.0
	_held[KEY_A] = gap < -5.0
	_held[KEY_SPACE] = absf(gap) > 5.0 and _rng.randi_range(0, 30) == 0 or _held[KEY_SPACE] and _rng.randi_range(0, 9) > 0


## Правой кнопкой здесь ставят опоры и вешают гондолы: придерживать её незачем.
func _let_go() -> void:
	pass


func _decide() -> void:
	_hero._ride_tip = false   # «Ты в гондоле!» игра говорит один раз, а нам — каждый
	_hero._void_e_prev = true   # E мимо построек открыла бы рюкзак
	_plan_left -= 1
	var fresh := _plan_left <= 0
	if fresh:
		var plans := RIDES if _hero.riding >= 0 else PLANS
		_plan = plans[_rng.randi_range(0, plans.size() - 1)]
		_plan_left = _rng.randi_range(60, 180) if _plan == "wait" else _rng.randi_range(15, 50)
		_still = _rng.randi_range(0, 1) == 0
		_aim = _hero.global_position + Vector2(_rng.randf_range(-5.8, 5.8), _rng.randf_range(-5.8, 5.8)) * 16.0
	for key: Key in KEYS + [KEY_X, KEY_E]:
		if key != KEY_SPACE:
			_held[key] = false
	_buttons[MOUSE_BUTTON_RIGHT] = false
	var pulse: bool = _plan_left % 9 < 2
	var pylon := _nearest_pylon()
	var cab := _nearest_cabin()
	match _plan:
		"board":
			if not cab.is_empty():
				_walk_to(_world.cableway.cabin_floor(cab).x)
				_held[KEY_E] = pulse and _far(cab) < 30.0
		"wait":
			_held[KEY_SPACE] = false
			_held[KEY_D] = _plan_left == 10
			_held[KEY_A] = _plan_left == 30
		"leave":
			_held[KEY_E] = pulse
		"leap":
			_held[KEY_SPACE] = pulse
			_held[KEY_A] = _plan_left % 20 < 5
		"call", "rope", "hold":
			if fresh:
				_hero.inv.selected = {"call": 3 if _rng.randi_range(0, 1) == 0 else 4, "rope": 1, "hold": 3}[_plan]
			if pylon != null:
				_walk_to(_hero.global_position.x if _still else pylon.global_position.x)
				_aim = pylon.global_position
				_held[KEY_E] = pulse or _plan == "hold"
		"raise":
			if fresh:
				_hero.inv.selected = 0
				for attempt in 30:
					var c: Vector2i = _world.world_to_cell(_hero.global_position) + Vector2i(_rng.randi_range(-5, 5), _rng.randi_range(-5, 5))
					_aim = _world.cell_to_world(c)
					if _rng.randi_range(0, 5) == 0 or _pylons.room_ok(c):
						break
			_buttons[MOUSE_BUTTON_RIGHT] = pulse
		"hang":
			if fresh:
				_hero.inv.selected = 2
				var bare: bool = _rng.randi_range(0, 3) > 0
				var near: Array = _world.machines.values().filter(func(m: Node2D) -> bool:
					return m.kind == "Pylon" and m.global_position.distance_to(_hero.global_position) < 120.0 \
							and not (bare and _world.cableway.linked(m.cell).is_empty()) \
							and not (bare and not _world.cableway.cabin_on_line(m.cell).is_empty()))
				if not near.is_empty() and _rng.randi_range(0, 4) > 0:
					_aim = near[_rng.randi_range(0, near.size() - 1)].global_position
					_aim += Vector2(_rng.randi_range(-1, 1), _rng.randi_range(-3, 1)) * 16.0
			_buttons[MOUSE_BUTTON_RIGHT] = pulse
		"take":
			if fresh and pylon != null:
				_aim = pylon.global_position
				if not cab.is_empty() and _rng.randi_range(0, 2) > 0:
					_aim = _world.cableway.cabin_floor(cab) - Vector2(0.0, 18.0)
			_held[KEY_X] = pulse
		"walk":
			_held[KEY_D] = _plan_left % 40 < 25
			_held[KEY_A] = _plan_left % 40 > 30
			_held[KEY_W] = _plan_left % 30 < 12
	_held[KEY_SPACE] = _held[KEY_SPACE] and _plan not in ["wait", "leave"]
	# Кадры физики здесь стоят, а по ним постройки узнают новое нажатие.
	for m: Node2D in _world.machines.values():
		for mark: String in ["_interact_frame", "_lamp_frame"]:
			if mark in m:
				m.set(mark, m.get(mark) - 1)
	_hero.test_input["mouse"] = _aim
