extends "res://tools/phantom_reference.gd"
## Эталон ADR-037: мир дня (scripts/core/daily_world.gd и scripts/world/daily_task.gd, ADR-023). Сначала календарь:
## номер, название, край и задание каждого дня за четыре года, у дней вразброс и у чисел, которые на дату только
## похожи. Потом сами миры: какие задания в них выполнимы, какое досталось и что мир отвечает, когда посажено
## семечко, рассеяна тень или котик спустился под землю. То же самое повторяет engine/examples/verify_daily.rs.
##
##     python3 -B tools/ci_tool.py res://tools/daily_reference.gd --quit-after 2

const DAILY_OUTPUT := "res://engine/target/daily.bin"
## С 13 декабря 2026 года, секунды Unix, и столько дней подряд.
const FIRST := 1797120000
const DAY := 86400
const IN_ROW := 1500
## Дни вразброс с 2000 по 9999 год и просто числа.
const FAR := 1500
const YEARS: Array[int] = [946684800, 253402300799]
const NUMBERS := 4000
const WORLDS := 27
const EVENTS := 160
const TALLIES: Array[String] = ["nights_survived", "stats_ore", "stats_kills"]
const BURST := "at + Vector2(0.0, -64.0), number()"

var _calendar: GDScript
var _tasks: GDScript
var _said: Array[String] = []


func _run() -> void:
	_calendar = load("res://scripts/core/daily_world.gd")
	_prepare()
	# Экрана здесь нет, и вспышки салюта запоминает инструмент.
	_tasks = _rewrite("res://scripts/world/daily_task.gd", [
		["if UI.fireworks != null and is_instance_valid(UI.fireworks):", "if true:"],
		["UI.fireworks.burst(%s)" % BURST, 'Engine.get_meta("bursts").append([%s])' % BURST],
	])
	_game.connect("notification", _hear)
	_rng.seed = 23
	var days: Array = []
	for i in IN_ROW:
		days.append(_day(FIRST + i * DAY + _rng.randi_range(0, DAY - 1)))
	for i in FAR:
		days.append(_day(YEARS[0] + int(_rng.randf() * (YEARS[1] - YEARS[0]))))
	var numbers := PackedInt64Array()
	for i in NUMBERS:
		numbers.append(_like_a_date() if i % 2 == 0 else _rng.randi_range(-2, 99999999))
	var known: Array = Array(numbers).map(func(n: int) -> bool: return not _calendar.date_of(n).is_empty())
	var worlds: Array = []
	var done := {}
	for i in WORLDS:
		# Дни подряд, а в конце — субботы остальных краёв.
		var after: int = i if i < 21 else 27 + (i - 21) * 7
		var world := _world_of_day(Time.get_date_dict_from_unix_time(FIRST + after * DAY))
		if world.is_empty():
			return
		worlds.append(world)
		done[world["key"]] = done.get(world["key"], 0) + int(_game.daily_done)
	print("Мир дня — %d дней, %d чисел, %d миров по %d событий, выполнено: %s" % [days.size(), numbers.size(), WORLDS, EVENTS,
			done])
	_finish(DAILY_OUTPUT, {"days": days, "numbers": numbers, "known": known, "worlds": worlds})


func _hear(text: String, _color: Color) -> void:
	_said.append(text)


# ------------------------------------------------------------------ КАЛЕНДАРЬ

func _day(clock: int) -> Array:
	var date := Time.get_date_dict_from_unix_time(clock)
	var n: int = _calendar.number(date)
	return [clock, n, _calendar.number(_calendar.day_before(date)), _calendar.krai_of(n), _calendar.task_of(n)["key"],
			_calendar.label(date), _calendar.title(date)]


## Число вроде 20270229: год, месяц и день, но, бывает, таких нет.
func _like_a_date() -> int:
	return _rng.randi_range(1998, 2032) * 10000 + _rng.randi_range(0, 13) * 100 + _rng.randi_range(0, 32)


# ------------------------------------------------------------------ МИРЫ

## Мир дня строится так же, как его начинает меню (main.gd).
func _world_of_day(date: Dictionary) -> Dictionary:
	var n: int = _calendar.number(date)
	var session: Dictionary = _calendar.krai_session({"mode": "single", "seed": n, "daily": n})
	_save._clear_world_nodes()
	_world.biome = session.get("krai", "meadow")
	_world.generate(int(session["seed"]))
	_game.voyage.reset()
	_game.voyage.home_seed = n
	_threat.reset()
	_game.day_number = 1
	_game.time_of_day = 0.1
	_game.daily_key = ""
	_game.daily_have = 0
	_game.daily_done = false
	for tally in TALLIES:
		_game.set(tally, 0)
	_save.title = _calendar.title(date)
	var file: PackedByteArray = _save.encode(_save.gather())
	if not _open(file):
		return {}
	_tasks._mur_seed = -1
	Engine.set_meta("bursts", [])
	var can: Array = _calendar.TASKS.map(func(task: Dictionary) -> bool: return _tasks.possible(task["key"]))
	var key: String = _tasks.task()["key"]
	var hello: Array = [_calendar.greeting(n)]
	if _calendar.krai_of(n) != "":
		hello.append(_calendar.krai_line(_world.biome))
	hello.append(_tasks.line())
	_said.clear()
	var events: Array = []
	for i in EVENTS:
		var event := _event(key)
		events.append([event, _tasks.line(), _tasks.done(), "\n".join(_said), Engine.get_meta("bursts").duplicate()])
		_said.clear()
		Engine.get_meta("bursts").clear()
	return {"number": n, "seed": _world.world_seed, "biome": _world.biome, "file": file, "can": can, "key": key,
			"hello": hello, "events": events, "game": _game.save_state()}


func _event(key: String) -> Array:
	match _rng.randi_range(0, 7):
		0, 1:
			var tasks: Array = _calendar.TASKS
			var what: String = key if _rng.randi_range(0, 9) == 0 else tasks[_rng.randi_range(0, tasks.size() - 1)]["key"]
			_tasks.note(what)
			return ["note", what]
		2:
			var tally := TALLIES[_rng.randi_range(0, TALLIES.size() - 1)]
			_game.set(tally, _game.get(tally) + _rng.randi_range(0, 4))
			return ["tally", tally, _game.get(tally)]
		3, 4:
			var x := _rng.randi_range(0, _world.W - 1)
			var most: int = 90 if _rng.randi_range(0, 2) == 0 else 40
			var at: Vector2 = Vector2(x * 16.0, (_world.surface[x] + _rng.randi_range(-8, most)) * 16.0) + Vector2(5.0, 5.0)
			var inside: bool = _rng.randi_range(0, 4) == 0 and not _world.village_houses.is_empty()
			_hero.global_position = at
			_hero.house = _world.village_houses[0] if inside else null
			return ["move", at, inside]
	_tasks.check()
	return ["check"]
