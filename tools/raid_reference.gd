extends "res://tools/phantom_reference.gd"
## Эталон ADR-037: налёт теней на базу. Дома, дворы, шахты и норы — карты сценария raid_house, а к ним
## случайные дворы: на них у RaidGround спрашивают, где тень выйдет, где встанет, если всё закрыто, и
## какой дорогой пойдёт. Потом на тех же картах идут налёты: одни файлы записаны в предупреждение,
## другие — когда тень уже идёт или грызёт. Котик то рядом и отбивается, то далеко, двери открываются и
## закрываются, тень пугают, под ноги ей сыплются блоки, постройку уносят.
## В engine/target/raid.bin — ответы RaidGround и то же, что в phantom.bin, а после каждого кадра ещё
## налёт, метка базы и слова игры. То же самое повторяет engine/examples/verify_raid.rs.
##
##     python3 -B tools/ci_tool.py res://tools/raid_reference.gd --quit-after 2

const RAID_OUTPUT := "res://engine/target/raid.bin"
const YARDS := 90
const DOORS: Array[int] = [IDs.T.DOOR, IDs.T.DOOR_OPEN, IDs.T.LIGHT_DOOR, IDs.T.LIGHT_DOOR_OPEN, IDs.T.AIRLOCK, IDs.T.AIRLOCK_OPEN]
const WALLS: Array[int] = [IDs.T.PLANKS, IDs.T.ROOM_PANEL, IDs.T.STONE]
## Что о налёте помнит игра и что — ночь.
const GAME: Array[String] = ["base_mark", "base_mark_set", "base_mark_pending", "base_mark_wave", "raid_active", "raid_phase",
	"raid_number", "raid_target", "raid_reward_id", "raid_remain", "raid_checked", "raid_damage", "raid_note"]
const NIGHT: Array[String] = ["raid_entrance", "raid_unit", "last_raid_day", "raid_side", "raid_section", "raid_section_t"]

## Сценарий, чьи карты и стройку берёт инструмент.
var _house: Node
var _notes: Array[String] = []


func _run() -> void:
	_prepare()
	_house = load("res://tools/scenarios/raid_house.gd").new()
	_nights = 16
	_length = 28
	var ways := _scout()
	_spend_nights(RAID_OUTPUT, "Налёты", 11000, {"ways": ways})
	_house.free()


func _hear(text: String, color: Color) -> void:
	super(text, color)
	if text.begins_with("Налёт с ") or text == _threat.RAID_GNAW_LINE:
		_notes.append(text)


# ------------------------------------------------------------------ КАРТЫ

## Карты сценария. Точка — воздух, # — стена, D и d — дверь, C — сундук, B — грядка, = — земля.
func _maps() -> Array:
	var open: Array[String] = _house._swap(_house.HOUSE, "D", "d")
	return [_house.HOUSE, open, _house.FENCE, _house.PORCH, _house.PIT, _house.HOLLOW, _house.LOW_HOLE, _house.ROOF_HOLE,
			_house.HOUSE_AND_YARD, _house.YARD_BED, _house._ledges(3), _house._well("."), _house._maze(), _house.BURROW,
			_house._swap(_house.PANTRY, "D", "d"), _house.YARD, _house.HIGH_HOLE, _house._cliff(), _house._shaft("..", "      "),
			_house._shaft("##", "      "), _house._over_cave(_house._well(".")), _house._well("#"), _house.PANTRY]


## Поставить карту на чистую землю. Прежнюю мир уже забыл.
func _raise(rows: Array, wall: int) -> void:
	_house._saved.clear()
	_house._rooms.clear()
	_house._doors.clear()
	_house._goods.clear()
	_game.base_mark_set = false
	_house._build(rows, wall)


## Что RaidGround отвечает о каждой карте. Клетки карты — подряд: где и что.
func _scout() -> Dictionary:
	_rng.seed = 10900
	_generate(SEEDS[0], "meadow")
	var maps := _maps()
	var yards: Array = []
	var file: PackedByteArray = _save.encode(_save.gather())
	for i in maps.size() + YARDS:
		var goal := Vector2i.ZERO
		if i < maps.size():
			_raise(maps[i], WALLS[i % 3])
			goal = _house._goods[0]
		else:
			goal = _scatter()
		var cells := PackedInt32Array()
		for c: Vector2i in _house._saved:
			cells.append_array([c.x, c.y, _world.get_tile_v(c)])
		yards.append({"cells": cells, "asks": _ask(goal)})
		_house._clear()
	return {"file": file, "yards": yards}


## Двор, какого сценарий не придумает: комнаты, стволы, полки и двери где попало.
func _scatter() -> Vector2i:
	var left: int = _world.beacon_cell.x - 180
	var land: int = _world.surface[left + 30]
	var area := Rect2i(left, land - 14, 64, 48)
	for x in range(area.position.x, area.end.x):
		for y in range(area.position.y, area.end.y):
			_house._put(Vector2i(x, y), IDs.T.AIR if y < land else IDs.T.DIRT)
	var inside := func(size: Vector2i) -> Rect2i:
		return Rect2i(area.position + Vector2i(_rng.randi_range(0, area.size.x - size.x), _rng.randi_range(0, area.size.y - size.y)), size)
	for i in _rng.randi_range(3, 16):
		_carve(inside.call(Vector2i(_rng.randi_range(2, 12), _rng.randi_range(1, 6))), IDs.T.AIR)
	for i in _rng.randi_range(0, 6):
		_carve(inside.call(Vector2i(_rng.randi_range(1, 2), _rng.randi_range(6, 34))), IDs.T.AIR)
	for i in _rng.randi_range(2, 18):
		_carve(inside.call(Vector2i(_rng.randi_range(1, 9), 1)), WALLS[_rng.randi_range(0, 2)])
	for i in _rng.randi_range(0, 9):
		_carve(inside.call(Vector2i(1, _rng.randi_range(1, 5))), WALLS[_rng.randi_range(0, 2)])
	for i in _rng.randi_range(0, 7):
		_carve(inside.call(Vector2i(1, _rng.randi_range(1, 2))), DOORS[_rng.randi_range(0, 5)])
	return _air(area)


func _carve(area: Rect2i, tile: int) -> void:
	for x in range(area.position.x, area.end.x):
		for y in range(area.position.y, area.end.y):
			_house._put(Vector2i(x, y), tile)


## Свободная клетка: почти всегда с полом.
func _air(area: Rect2i) -> Vector2i:
	for attempt in 2000:
		var c := area.position + Vector2i(_rng.randi_range(0, area.size.x - 1), _rng.randi_range(0, area.size.y - 1))
		if not _world.is_phantom_solid_cell(c) and (attempt > 1500 or _rng.randi_range(0, 9) == 0
				or _world.is_phantom_solid_cell(c + Vector2i.DOWN)):
			return c
	return area.position


## Вопросы одному RaidGround подряд: что он запомнил, влияет на следующие ответы.
func _ask(goal: Vector2i) -> Array:
	var ground: RefCounted = load("res://scripts/world/raid_ground.gd").new()
	var near := Rect2i(goal - Vector2i(34, 26), Vector2i(69, 50))
	var asks: Array = []
	var last := Vector2i(-1, -1)
	for i in 7:
		var target := goal if i < 5 else _air(near)
		var checked: Vector2i = [Vector2i(-1, -1), last, _air(near)][_rng.randi_range(0, 2)]
		var from: Vector2i = [last, _air(near), _air(near) + Vector2i(0, -_rng.randi_range(0, 12))][_rng.randi_range(0, 2)]
		last = ground.entrance(target, checked)
		asks.append([target, checked, from, last, ground.again(from, target, checked), ground.at_wall(target, checked),
				ground.route(from, target) if from.x >= 0 else []])
	return asks


# ------------------------------------------------------------------ НОЧЬ

func _build_base(seed_value: int, biome: String, number: int) -> PackedByteArray:
	_generate(seed_value, biome)
	_game.day_number = 3 + number
	_raise(_maps()[number], WALLS[_rng.randi_range(0, 2)])
	var goods: Array = _house._goods
	_game.base_mark = goods[-1]   # у грядки метки не бывает, а сундук на карте последний
	for cell: Vector2i in goods:
		var m: Node = _world.machines[cell]
		if m.kind == "Chest":
			m.owner_uid = 0
	var home: Vector2i = goods[0]
	_place_hero(_perch(home, 9) if number % 3 > 0 else _world.beacon_cell)
	_announce(number)
	_notes.clear()
	return _save.encode(_save.gather())


## Место рядом с постройкой, где котик встанет.
func _perch(home: Vector2i, reach: int) -> Vector2i:
	for attempt in 400:
		var c := home + Vector2i(_rng.randi_range(-reach, reach), _rng.randi_range(-4, 4))
		if _stands(c):
			return c
	return home


## Налёт в файле: предупреждение, тень у входа или уже в пути.
func _announce(number: int) -> void:
	_game.raid_phase = 0
	_game.raid_active = false
	_game.raid_number = _rng.randi_range(0, 9)
	_game.raid_reward_id = _game.raid_number - _rng.randi_range(0, 1)
	_game.raid_checked = Vector2i(-1, -1)
	if number % 2 == 1:
		_game.raid_checked = _threat._raid_pick()["entrance"]   # отсюда уже приходили
	_threat._raid_begin_warn()
	_game.raid_remain = _rng.randf_range(0.1, 4.0)
	if number % 4 < 2:
		return
	_threat._raid_contact()
	if number % 4 == 2 or _threat.raid_entrance.x < 0:
		_threat._tick_pending(_rng.randf_range(0.0, 1.9))
		return
	_threat._tick_pending(Balance.VENT_TELEGRAPH)
	for p: Node2D in get_nodes_in_group("phantom"):
		var way: Array = load("res://scripts/world/raid_ground.gd").new().route(_threat.raid_entrance, _game.raid_target)
		if p.raid and way.size() > 4:
			p.global_position = _world.cell_to_world(way[_rng.randi_range(0, way.size() / 2)])
			p.hp = _rng.randf_range(10.0, 40.0)
			p.raid_gnaw = _rng.randf_range(0.0, 7.0)


## То же, что ночью у базы, но пореже, и всё у тени налёта и у постройки.
func _order() -> Array:
	var goods: Array = _house._goods.filter(func(c: Vector2i) -> bool: return _world.machines.has(c))
	var raiders: Array = get_nodes_in_group("phantom").filter(func(p: Node2D) -> bool: return p.raid)
	match _rng.randi_range(0, 59):
		0, 1:
			if not _house._doors.is_empty():
				var tile: int = [IDs.T.DOOR, IDs.T.DOOR_OPEN][_rng.randi_range(0, 1)]
				var c: Vector2i = _house._doors[_rng.randi_range(0, _house._doors.size() - 1)]
				_world.set_tile(c.x, c.y, tile)
				return ["tile", c.x, c.y, tile]
		2, 3:
			if not goods.is_empty():
				return _move(_perch(goods[_rng.randi_range(0, goods.size() - 1)], 4))
		4:
			return _move(_world.beacon_cell)
		5:
			if not raiders.is_empty():
				return _spook(get_nodes_in_group("phantom"), raiders[0].global_position + Vector2(_rng.randf_range(-40.0, 40.0), 0.0))
		6, 7:
			if not raiders.is_empty():
				var c: Vector2i = _world.world_to_cell(raiders[0].global_position) + Vector2i(_rng.randi_range(-3, 3), _rng.randi_range(-2, 2))
				var tile: int = [IDs.T.AIR, IDs.T.AIR, IDs.T.DIRT][_rng.randi_range(0, 2)]
				if not _world.machines.has(c):
					_world.set_tile(c.x, c.y, tile)
					return ["tile", c.x, c.y, tile]
		8:
			var chests: Array = goods.filter(func(c: Vector2i) -> bool: return _world.machines[c].kind == "Chest")
			if not chests.is_empty():
				var c: Vector2i = chests[_rng.randi_range(0, chests.size() - 1)]
				if c != _game.base_mark_cell():   # у метки кнопка погасла
					_game.base_mark_move(c, _hero)
					return ["mark", c]
		9:
			return super()
	return []


func _move(at: Vector2i) -> Array:
	_hero.global_position = _world.cell_to_world(at) + Vector2(0.0, -4.0)
	_hero.vel = Vector2.ZERO
	_hero._fall_from = INF
	return ["move", _hero.global_position]


## Котик ещё и уносит постройку: пустой сундук отдаётся сразу.
func _prowl() -> void:
	super()
	_held[KEY_X] = false
	if _rng.randi_range(0, 300) == 0:
		for c: Vector2i in _house._goods:
			if _world.machines.has(c) and _world.cell_to_world(c).distance_to(_hero.global_position) < 70.0:
				_aim = _world.cell_to_world(c)
				_hero.test_input["mouse"] = _aim
				_held[KEY_X] = true


## Налёт глазами файла, строка плашки и что игра сказала. Строку после загрузки экран не помнит, поэтому
## её составляет сама ночь, как для друга по сети.
func _extra() -> Array:
	var night: Dictionary = _threat.save_state()
	var out: Array = []
	for key in GAME:
		out.append(_game.get(key))
	for key in NIGHT:
		out.append(night[key])
	var line := ""
	match _game.raid_phase:
		1, 2:
			line = _threat.RAID_GNAW_LINE if _threat.raid_gnaw_told and _game.raid_phase == 2 else _threat._raid_warning()
		3:
			# Помятое починили или унесли — о налёте ни слова, и решает это экран.
			if not root.get_node("UI").hud._raid_answered():
				line = _threat._raid_result_line(_game.raid_reward_id == _game.raid_number)
	out.append_array([line, "\n".join(_notes)])
	_notes.clear()
	return out
