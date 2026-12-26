extends "res://tools/siege_reference.gd"
## Эталон ADR-037: кабина котолёта, отсчёт и перелёт. На базе из tools/siege_reference.gd стоит собранный
## котолёт. Котик входит в кабину и выходит, ходит, прыгает и трогает вещи, а у корпуса бродят тени.
## На третьей секунде котолёт заправлен и загружен, котик жмёт красную кнопку, иногда останавливает
## отсчёт или выскакивает наружу и улетает — в каждый край по разу. Из трёх потом летит обратно:
## прежний край ждёт в записи.
## В engine/target/cabin.bin — то же, что в phantom.bin, и после каждого кадра ещё котик в гостях,
## подсказка у вещи, отсчёт, полёт и слова игры. То же самое повторяет engine/examples/verify_cabin.rs.
##
##     python3 -B tools/ci_tool.py res://tools/cabin_reference.gd --quit-after 2

const CABIN_OUTPUT := "res://engine/target/cabin.bin"
## Начало того, что говорит котолёт. Остальное скажут другие системы.
const WORDS: Array[String] = ["Ремни пристёгнуты", "Бак", "Трюм пуст", "Летим", "Отсчёт", "Посадка!", "Над котолётом", "В Снегу",
	"В Грибном", "В Городе", "В Горах", "В Адском", "В Ёлочном", "В Костяном"]
## Столбцы кабины: дверь, кресла, бак и кнопка. Карта в игре открывает вид телескопа, в ядре его ещё нет.
const DOOR := 2
const THINGS: Array[int] = [4, 5, 6, 7, 9, 10]
const BUTTON := 10
const MAP := 8
## Столько клеток двора в каждую сторону от котолёта не застраивают.
const YARD := 7
## На этих секундах котолёт заправлен и загружен: в другой край и обратно.
const COURSE := 3
const RETURN := 26
## Номер края, куда летят из каждого края по порядку Biomes.ORDER.
const LANDS: Array[int] = [1, 4, 0, 6, 2, 7, 3, 5]

var _home := ""
var _away := ""
var _second := 0
var _calls := 0
var _number := 0
## Куда идёт котик: столбец кабины, 0 — к дверце снаружи. -1 — никуда.
var _goal := -1
var _spot := 0.0
var _rest := 0
var _tap := 0
## Сколько раз он ещё передумает во время отсчёта.
var _whims := 0


func _run() -> void:
	_prepare()
	_voyage = _game.voyage
	_game.add_child(_voyage)   # сама игра повесит его на себя только в конце кадра
	_spend_nights(CABIN_OUTPUT, "Кабина и перелёт", 9000)
	_forget_lands()
	_save.remove(_voyage.main_slot())
	_game.remove_child(_voyage)


## Края, которые ждут в записи после прошлого перелёта.
func _forget_lands() -> void:
	for biome: String in load("res://scripts/world/biomes.gd").ORDER:
		_save.remove(_voyage.park_slot(biome))


func _hear(text: String, color: Color) -> void:
	for head in WORDS:
		if text.begins_with(head):
			_notes.append(text)
			return
	super(text, color)


# ------------------------------------------------------------------ ДВОР

func _build_base(seed_value: int, biome: String, number: int) -> PackedByteArray:
	_forget_lands()
	super(seed_value, biome, number)
	_number = number
	_length = 48 if number % 3 == 0 else 28
	_home = biome
	_away = load("res://scripts/world/biomes.gd").ORDER[LANDS[number]]
	_second = 0
	_calls = 0
	_goal = -1
	_rest = 0
	_tap = 0
	_whims = 0 if number % 4 == 3 else 1
	# С лугов котик летит впервые, а остальные края уже видел.
	_voyage.visited = PackedStringArray(["meadow", biome, _away] if number > 0 else [biome])
	# Двор у корпуса ровный: котик не должен застревать по дороге к дверце.
	var pad: Vector2i = _voyage.rocket_cell
	for x in range(pad.x - YARD, pad.x + YARD + 1):
		for y in pad.y + 1:
			if _world.get_tile(x, y) != IDs.T.AIR and not _world.machines.has(Vector2i(x, y)):
				_world.set_tile(x, y, IDs.T.AIR)
	_voyage.rocket_build = [1.0, 0.99, 1.0][number % 3]
	_voyage.fuel = [0.3, 1.0, 0.71][number % 3]
	_hero.global_position = _world.cell_to_world(_voyage.rocket_cell) + Vector2(_rng.randf_range(-40.0, 40.0), -4.0)
	return _save.encode(_save.gather())


## Раз в секунду, и три раза подряд: мир у котолёта меняется сам.
func _order() -> Array:
	_second = _calls / 3
	_calls += 1
	var part := (_calls - 1) % 3
	var pad: Vector2i = _voyage.rocket_cell
	if part == 0:
		print(_number, " ", _second, " ", _voyage.launch_block(), " | ", _voyage.countdown, " ", _voyage.flight, " ", _hero.house != null, " ", _goal, " ", _hero.global_position, " ", _spot, " ", _voyage.rocket.door_pos() if _voyage.rocket != null else null, " ", _hero.rocket_entry(), " ", _hero.interact_target().get("kind", ""), " ", _hero._ui_blocking())
	if pad.x < 0:
		return []
	if _second == COURSE or (_second == RETURN and _number % 3 == 0):
		match part:
			0:
				return _fill(Rect2i(pad.x - 1, maxi(0, pad.y - 18), 3, 12), IDs.T.AIR)
			1:
				_voyage.fuel = 1.0
				return ["fuel", 1.0]
			_:
				_voyage.pick_target(_hero, _home if _second == RETURN else _away)
				_voyage.loaded_for = _voyage.target_biome()
				return ["load", _voyage.loaded_for]
	if _voyage.countdown >= 0.0 or _voyage.flight >= 0.0:
		return []
	match _rng.randi_range(0, 11):
		0, 1:
			return [] if get_nodes_in_group("phantom").size() > 5 else _beckon(Vector2i(16, 8))
		2:
			# Подкопали: котолёт съезжает, а кабина вместе с ним.
			return _fill(Rect2i(pad.x - 1, pad.y + 1, 3, 1), IDs.T.AIR)
		3:
			var far: int = (YARD + _rng.randi_range(1, 7)) * [-1, 1][_rng.randi_range(0, 1)]
			return _fill(Rect2i(pad.x + far, pad.y - 3, 1, 4), IDs.T.STONE)
		4, 5:
			# Над самым носом: взлететь нельзя, пока не уберут.
			if _second < COURSE or (_second < RETURN and _voyage.flights > _number):
				return _fill(Rect2i(pad.x, maxi(0, pad.y - 9), 1, 1), IDs.T.STONE)
	return []


# ------------------------------------------------------------------ КОТИК

func _prowl() -> void:
	_hero._void_e_prev = true   # E мимо вещей открыла бы рюкзак
	_held[KEY_E] = _tap > 0 and _is_at_hand()
	_tap -= 1
	_held[KEY_SPACE] = _rng.randi_range(0, 50) == 0 or (_held[KEY_SPACE] and _rng.randi_range(0, 9) > 0)
	_held[KEY_S] = _rng.randi_range(0, 70) == 0
	_aim = _hero.global_position + Vector2(_rng.randf_range(-60.0, 60.0), _rng.randf_range(-60.0, 60.0))
	_hero.test_input["mouse"] = _aim
	_rest -= 1
	if _rest > 0:
		_walk(0.0)
		return
	if _goal < 0:
		_choose()
	var gap := _spot - _hero.global_position.x
	_walk(gap)
	if absf(gap) <= 3.0:
		_goal = -1
		_rest = _rng.randi_range(4, 50)
		_tap = _rng.randi_range(1, 9)
		_rest += _tap


## E достанется котолёту и за этот шаг: у карты и у других вещей она открыла бы окно.
func _is_at_hand() -> bool:
	if _hero.house != null:
		return absf(_hero.global_position.x - _hero.house.interior.global_position.x - (MAP + 0.5) * 16.0) > 14.0
	return _hero.rocket_entry() != null and _voyage.rocket.door_pos().distance_to(_hero.global_position) < 13.0


func _walk(gap: float) -> void:
	_held[KEY_A] = gap < -3.0
	_held[KEY_D] = gap > 3.0
	_held[KEY_SHIFT] = absf(gap) > 60.0 and _number % 2 == 0
	if absf(gap) > 3.0 and absf(_hero.vel.x) < 1.0 and _hero.house == null:
		_held[KEY_SPACE] = _rng.randi_range(0, 3) > 0   # упёрся в стену


func _choose() -> void:
	if _voyage.rocket == null:
		_goal = -1
		_spot = _hero.global_position.x
		return
	if _hero.house == null:
		_goal = 0
		_spot = _voyage.rocket.door_pos().x + _rng.randf_range(-19.0, 19.0)
		return
	var counts: bool = _voyage.countdown >= 0.0
	var ready: bool = _voyage.launch_block() == ""
	if counts and _whims > 0 and _voyage.countdown < 8.0:
		_whims -= 1
		_goal = [BUTTON, DOOR][_number % 2]
	elif counts:
		_goal = [4, 5, 6, 9][_rng.randi_range(0, 3)]
	elif ready and _voyage.flight < 0.0:
		_goal = BUTTON
	elif _rng.randi_range(0, 4) == 0:
		_goal = DOOR
	else:
		_goal = THINGS[_rng.randi_range(0, THINGS.size() - 1)]
	var cabin: Node2D = _hero.house.interior
	_spot = cabin.global_position.x + clampf((_goal + 0.5) * 16.0 + _rng.randf_range(-9.0, 9.0), 24.0, 168.0)


## Котик в гостях, отсчёт, полёт и что котолёт сказал.
func _extra() -> Array:
	var cabin: Node2D = _hero.house.interior if _hero.house != null else null
	var aim: Vector2i = _hero.building_cell
	_hero.building_cell = Vector2i(-1, -1)   # никуда не показывают: E у дверцы или у сундука рядом
	var out: Array = [_world.biome, _world.world_seed, _voyage.rocket_cell, _voyage.rocket_build, _voyage.fuel, _voyage.loaded_for,
			_voyage.countdown, _voyage.flight, _voyage.flights, ",".join(_voyage.visited), _voyage.target_biome(),
			_hero.air, _hero.invuln, _hero.on_ground, _hero.facing, cabin != null,
			_hero.rocket_entry() != null if cabin == null else false,
			cabin.hint_at(_hero.global_position) if cabin != null else "", _game.time_of_day, _game.day_number,
			_game.game_time, "\n".join(_notes)]
	_notes.clear()
	_hero.building_cell = aim
	return out
