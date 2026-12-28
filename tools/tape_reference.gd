extends SceneTree
## Эталон ADR-037: лента заводного котика без него самого (scripts/machines/clockwork_console.gd). Разбор блоков, правка из
## окна, слова о программе, запись в файл, перфокарты (scripts/world/clockwork_cards.gd) и задачки
## (scripts/core/clockwork_tasks.gd). Ленты случайные: и те, что собрало бы окно, и те, в которых блоки не сходятся.
## В engine/target/tape.bin — ленты и ответы игры, а то же самое на Rust считает engine/examples/verify_tape.rs. Как котик
## по лентам ходит, сверяет tools/clockwork_reference.gd.
##
##     python3 -B tools/ci_tool.py res://tools/tape_reference.gd --quit-after 2

const OUTPUT := "res://engine/target/tape.bin"
const TAPES := 1200
const EDITS := 60
const CARDS := 800
const RUNS := 1500
const NAMES: Array[String] = ["", "Мурка", "  Рыжик  ", "Котик с очень длинным именем и хвостом", "Tom 7", "«Ниточка»"]
## Чем портят код карты по дороге к другу.
const LETTERS := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_+/=!Я "
const STATS: Array[String] = ["moves", "ups", "carried", "paints", "places", "digs", "rounds", "whiles", "if_yes", "if_no"]

var Console: GDScript
var Cards: GDScript
var Tasks: GDScript
var _rng := RandomNumberGenerator.new()
var _world: Node
var _desk: Node2D
var _panel: Control


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_rng.seed = 31337
	_world = root.get_node("World")
	_world.biome = "meadow"   # от края зависят имена вещей
	Console = load("res://scripts/machines/clockwork_console.gd")
	Cards = load("res://scripts/world/clockwork_cards.gd")
	Tasks = load("res://scripts/core/clockwork_tasks.gd")
	Tasks.in_scenario = true
	_desk = Console.new()
	_panel = load("res://scripts/ui/clockwork_panel.gd").new()
	_panel.console = _desk
	var tapes := range(TAPES).map(func(_i: int) -> Dictionary: return _ask())
	var edits := range(EDITS).map(func(_i: int) -> Array: return _edit())
	var cards := _shuffle()
	var runs := range(RUNS).map(func(_i: int) -> Array: return _judge())
	var data := {"tapes": tapes, "edits": edits, "cards": cards, "runs": runs, "notes": _notes()}
	_panel.console = null
	_panel.free()
	_desk.free()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	file.store_buffer(var_to_bytes(data))
	print("Лента заводного котика — лент %d, правок %d, карт %d, пусков %d" % [TAPES, EDITS * 40, CARDS, RUNS])
	quit(0 if file.get_error() == OK else 1)


# ------------------------------------------------------------------ ЛЕНТЫ

## Клетки ленты: из окна, какие попало или из окна, а потом одну подменили.
func _cells() -> Array:
	_desk.clear_tape()
	for i in _rng.randi_range(0, 12):
		_desk.add_cmd(_rng.randi_range(0, 16), _rng.randi_range(1, 17))
	for i in _desk.tape_len():
		_desk.set_num(i, _rng.randi_range(2, 9))
	var cells: Array = Array(_desk.tape.slice(0, _desk.tape_len()))
	match _rng.randi_range(0, 3):
		0:
			cells = range(_rng.randi_range(0, 18)).map(func(_i: int) -> int: return _rng.randi_range(-3, 260))
		1:
			if not cells.is_empty():
				cells[_rng.randi_range(0, cells.size() - 1)] = _rng.randi_range(0, 255)
	return cells


## Запись пульта, какой её оставил бы файл: программа идёт, встала или стоит, котик где-то в стороне и с грузом.
func _record(cells: Array) -> Dictionary:
	var count: int = cells.filter(func(cell: int) -> bool: return Console.cell_byte(cell) != 0).size()
	var phase := _rng.randi_range(0, 3) if count > 0 else 0
	var record := {"tape": cells, "run": phase, "slow": _rng.randi_range(0, 1) == 1, "steps": _rng.randi_range(0, 300),
			"left": _rng.randf_range(0.0, 1.5), "at_home": _rng.randi_range(0, 1) == 1, "pc": _rng.randi_range(0, 20)}
	record["why"] = _rng.randi_range(1, 25) if phase == 3 else 0
	record["cur"] = _rng.randi_range(0, 17) if phase in [1, 3] else -1
	if phase in [1, 3]:
		record["reps"] = range(count).map(func(_i: int) -> int: return _rng.randi_range(0, 11))
	if not record["at_home"]:
		record["cat"] = Vector2i(_rng.randi_range(-12, 12), _rng.randi_range(-12, 12))
		record["face"] = [-1, 1][_rng.randi_range(0, 1)]
	if _rng.randi_range(0, 2) == 0:
		record["hold"] = [_rng.randi_range(1, 230), _rng.randi_range(0, 6)]
		record["hold_from"] = Vector2i(_rng.randi_range(0, _world.W - 1), _rng.randi_range(0, _world.H - 1))
	if _rng.randi_range(0, 2) == 0:
		record["want"] = _rng.randi_range(0, 210)
	if _rng.randi_range(0, 2) == 0:
		record["paint"] = range(_rng.randi_range(0, 9)).map(func(_i: int) -> int: return _rng.randi_range(-14, 14))
	return record


func _ask() -> Dictionary:
	var record := _record(_cells())
	_desk.load_state(record)
	var count: int = _desk.tape_len()
	var p: Dictionary = Console.parse(_desk.tape)
	var saved: Dictionary = _desk.save_state()
	for key: String in _common():
		saved.erase(key)
	_panel.caret = _rng.randi_range(0, count)
	return {
		"record": record,
		"saved": saved,
		"text": _desk.tape_text(),
		"flaw": [p["why"], p["at"]],
		"blocks": range(count).map(func(i: int) -> Array:
			return [p["head"][i], p["parent"][i], p["close"][i], p["mid"][i], p["depth"][i]]),
		"loops": range(count).map(func(i: int) -> Array: return _desk.rep_heads(i)),
		"rounds": range(count).map(func(i: int) -> int: return _desk.reps_shown(i) if _desk.reps_at(i) > 0 else -1),
		"bound": range(count).map(func(i: int) -> Array: return _desk.erase_list(i)),
		"adds": range(24).map(func(_i: int) -> Array:
			var at := _rng.randi_range(0, count)
			var cmd := _rng.randi_range(1, 17)
			return [at, cmd, _desk.can_add(at, cmd)]),
		"caret": _panel.caret,
		"words": [_desk.status_text(), _desk.logic_hint(), _panel.status_line(),
				_desk.refusal_text() if _desk.state == Console.St.FAIL else ""],
	}


## Поля записи, которые есть у каждой постройки: их сверяют другие.
func _common() -> Array:
	var plain: Node2D = load("res://scripts/machines/machine_base.gd").new()
	var keys: Array = plain.save_state().keys()
	plain.free()
	return keys


## Сорок правок подряд: команда окна, что она ответила и какой стала лента.
func _edit() -> Array:
	_desk.clear_tape()
	return range(40).map(func(_i: int) -> Array:
		var at := _rng.randi_range(0, _desk.tape_len())
		var what := _rng.randi_range(0, 9)
		var number := _rng.randi_range(1, 17)
		var said := ""
		if what < 7:
			said = _desk.add_cmd(at, number)
		elif what == 7:
			said = str(_desk.erase_cmd(at))
		elif what == 8:
			said = str(_desk.set_num(at, number))
		elif _rng.randi_range(0, 3) == 0:
			_desk.clear_tape()
		else:
			what = -1
		return [what, at, number, said, _desk.tape_text()])


# ------------------------------------------------------------------ ПЕРФОКАРТЫ

## Карты ложатся в список по одной, а другу уходят кодом, который по дороге могли испортить.
func _shuffle() -> Array:
	var list: Array = []
	return range(CARDS).map(func(_i: int) -> Dictionary:
		var saved := {"tape": _cells(), "by": NAMES[_rng.randi_range(0, 5)], "name": NAMES[_rng.randi_range(0, 5)]}
		match _rng.randi_range(0, 9):
			0:
				saved["tape"] = PackedByteArray(saved["tape"].map(func(cell: int) -> int: return cell & 255))
			1:
				saved["tape"] = saved["tape"].map(func(cell: int) -> float: return float(cell))
			2:
				saved.erase(["tape", "by", "name"][_rng.randi_range(0, 2)])
			3:
				if not list.is_empty():
					saved["tape"] = list[_rng.randi_range(0, list.size() - 1)]["tape"].duplicate()
		var card: Dictionary = Cards.clean(saved)
		var most := _rng.randi_range(1, 12)
		var place: int = Cards.put(list, saved, most)
		var letter := _spoil(Cards.encode(saved))
		var read: Dictionary = Cards.decode(letter)
		return {"saved": saved, "card": card, "title": Cards.title(card, 7), "text": Cards.text(card), "code": Cards.encode(saved),
				"most": most, "place": place, "list": list.duplicate(true), "letter": letter, "read": read,
				"error": Cards.last_error})


## Код в письме: целый, без начала, оборванный, с лишними буквами или вовсе другие слова.
func _spoil(code: String) -> String:
	var letter := "Лови карту %s — котик пойдёт сам" % code
	match _rng.randi_range(0, 6):
		0:
			letter = code
		1:
			letter = code.substr(_rng.randi_range(0, 12))
		2:
			letter = code.substr(0, _rng.randi_range(0, code.length()))
		3:
			letter = Cards.PREFIX
			for i in _rng.randi_range(0, 46):
				letter += LETTERS[_rng.randi_range(0, LETTERS.length() - 1)]
		4:
			letter = code + "%s и ещё" % ["-", "A", "=", "_9", " "][_rng.randi_range(0, 4)]
		5:
			letter = Cards.PREFIX + Marshalls.raw_to_base64(PackedByteArray(_cells().map(func(cell: int) -> int: return cell & 255)))
	return letter


# ------------------------------------------------------------------ ЗАДАЧКИ

## Счёт пуска и какие задачки он решает.
func _judge() -> Array:
	var stats := {"cmds": _rng.randi_range(0, 7), "back": _rng.randi_range(0, 1) == 1, "beam": _rng.randi_range(0, 1) == 1}
	for key: String in STATS:
		if _rng.randi_range(0, 2) > 0:
			stats[key] = _rng.randi_range(1, 6)
	return [stats, Tasks.mask_of(Tasks.solved_by(stats))]


## Задачки решают одну за другой и по нескольку сразу: что об этом говорят.
func _notes() -> Array:
	var out: Array = []
	for number in 40:
		Tasks.forget()
		Tasks._load()
		Tasks._known = {}
		for step in 12:
			var mask := _rng.randi_range(0, (1 << 13) - 1) & _rng.randi_range(0, (1 << 13) - 1)
			out.append([step, mask, Tasks.note_keys(Tasks.keys_of(mask))])
	return out
