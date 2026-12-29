extends "res://tools/play_reference.gd"
## Эталон ADR-037: терминалы и журнал. Сначала — всё, что написала Первая семёрка: главы, письма,
## записки, названия мест и подарки терминалов для многих пар «сид дома и сид края». Потом комната в
## каждом крае, как в tools/play_reference.gd, но в ней стоят терминалы: котик держит E то до конца, то
## чуть-чуть, а под лапы падают шкатулки теней, и открывается сундук небесного тайника. Журнал в начале
## где-то пуст, где-то почти собран.
## В engine/target/terminal.bin — тексты, файлы, ввод и что вышло после каждого кадра. То же самое
## повторяет engine/examples/verify_terminal.rs.
##
##     python3 -B tools/ci_tool.py res://tools/terminal_reference.gd --quit-after 2

const TERMINAL_OUTPUT := "res://engine/target/terminal.bin"
const PAIRS := 60
## На этих языках тексты пишутся ещё раз для первых пар: перевод называет тех же котиков и места.
const LANGUAGES: Array[String] = ["en", "tr"]
const TRANSLATED := 12
## Кто говорит о терминалах, журнале и записках.
const TELLERS: Array[String] = ["_read_terminal", "_announce_terminal", "read_chapter", "complete_task", "open_black_box"]
const DESKS := 16

var _lore: Node
var _tech: Node
var _tr: GDScript
var _letters: GDScript
var _marks: GDScript
var _texts: Array = []
## Сколько ещё кадров держать E.
var _press := 0
## Записи этой секунды: что случилось в её начале, что сказала игра и сколько уже продержали E.
var _acts: Array = []
var _heard: Array = []
var _words: Array = []
var _holds := PackedFloat64Array()


func _run() -> void:
	_seconds = 18
	_prepare()
	_lore = root.get_node("Lore")
	_tech = root.get_node("Tech")
	_tr = load("res://scripts/core/tr.gd")
	_letters = load("res://scripts/core/seven_letters.gd")
	_marks = load("res://scripts/world/letter_marks.gd")
	_lore.quiet = true
	var start := Time.get_ticks_msec()
	_texts = _tales()
	print("Тексты для %d пар сидов — %d мс" % [PAIRS, Time.get_ticks_msec() - start])
	_game.connect("notification", _hear)   # так же зовут и метод узла, через точку не подключиться
	_play_rooms(TERMINAL_OUTPUT, "Терминалы")


func _finish(path: String, data: Dictionary) -> void:
	super(path, data.merged({"tales": _texts}))


func _hear(text: String, _color: Color) -> void:
	# О новой вещи рассказывает клиент.
	if get_stack().any(func(call: Dictionary) -> bool: return call["function"] == "_say_find"):
		return
	for call: Dictionary in get_stack():
		var wreck: bool = String(call["source"]).get_file() == "world.gd" and call["function"] == "_process"
		if call["function"] in TELLERS or wreck:
			_heard.append(text)
			return


# ------------------------------------------------------------------ ТЕКСТЫ

func _tales() -> Array:
	var out: Array = []
	var seed_before: int = _world.world_seed
	_rng.seed = 39
	for i in PAIRS:
		var home: int = SEEDS[i] if i < SEEDS.size() else [_rng.randi_range(1, 99999), (_rng.randi() << 32) | _rng.randi()][i % 2]
		var land: int = home if i % 4 == 0 else [_rng.randi_range(1, 99999), (_rng.randi() << 32) | _rng.randi()][i / 2 % 2]
		_world.world_seed = land
		_lore._build(home, land)
		var lines: Array = []
		var sheets: Array = []
		for k: int in _lore.chapter_count():
			lines.append_array([_lore.chapter_title(k), _lore.chapter(k), _lore.chapter_author(k)["name"], _lore.chapter_place(k),
					_lore.terminal_place(k)])
			sheets.append_array(_marks.chapter_sheets(k))
		for k: int in _letters.LANDS.size():
			lines.append(_lore.letter_title(k))
			lines.append_array(range(_letters.PARTS).map(func(part: int) -> String: return _lore.letter_part(k, part)))
			lines.append_array([_lore.letter_sign(k), _lore.letter_twin(k), _lore.letter_hint(k)])
		var notes: Array = []
		for k in 12:
			var luck := RandomNumberGenerator.new()
			luck.seed = _rng.randi() if k % 2 == 0 else -_rng.randi()
			notes.append([luck.seed, _lore.note(luck)])
		out.append({"home": home, "land": land, "lines": lines, "sheets": sheets, "notes": notes,
				"gifts": range(_lore.chapter_count()).map(func(k: int) -> Array: return _world.terminal_gift(k))})
	_translate(out)
	_world.world_seed = seed_before
	return out


## Главы, письма и записки первых пар на других языках: `lines_en`, `notes_en` и так далее.
func _translate(out: Array) -> void:
	for code: String in LANGUAGES:
		_tr.set_language(code, false)
		for i in TRANSLATED:
			var pair: Dictionary = out[i]
			_world.world_seed = int(pair["land"])
			_lore._build(int(pair["home"]), int(pair["land"]))
			var lines: Array = []
			for k: int in _lore.chapter_count():
				lines.append_array([_lore.chapter_title(k), _lore.chapter(k), _lore.chapter_place(k), _lore.terminal_place(k)])
			for k: int in _letters.LANDS.size():
				lines.append(_lore.letter_title(k))
				lines.append_array(range(_letters.PARTS).map(func(part: int) -> String: return _lore.letter_part(k, part)))
				lines.append_array([_lore.letter_sign(k), _lore.letter_twin(k), _lore.letter_hint(k)])
			pair["lines_" + code] = lines
			pair["notes_" + code] = pair["notes"].map(func(note: Array) -> String: return _lore.read(String(note[1])))
	_tr.set_language(_tr.SOURCE, false)


# ------------------------------------------------------------------ КОМНАТА

func _build_room(seed_value: int, biome: String, _garden: bool) -> PackedByteArray:
	_tech.reset()
	super(seed_value, biome, true)
	_game.time_of_day = _rng.randf_range(0.1, 0.5)
	_game.objective_stage = 6   # о целях свободной игры молчим: их сверяет now_reference.gd
	_game.tasks_done = _rng.randi_range(0, 5)
	_game.tasks_total = _game.tasks_done + _world.terminals.size()
	var share: float = [0.0, 0.5, 0.9, 1.0][_rng.randi_range(0, 3)]
	_game.blueprints = PackedStringArray(Array(_game.blueprint_order()).filter(func(_name: String) -> bool:
		return _rng.randf() < share))
	_game.voyage.visited = PackedStringArray([["meadow", biome], ["meadow", biome], [biome]][_rng.randi_range(0, 2)])
	var known: float = [0.0, 0.4, 0.8, 0.95, 1.0][_rng.randi_range(0, 4)]
	for page: int in _letters.page_total():
		if _rng.randf() < known:
			_tech.read_chapters.append(page)
	_tech.read_chapters.shuffle()
	for i in _rng.randi_range(0, 3):
		var luck := RandomNumberGenerator.new()
		luck.seed = _rng.randi()
		_tech.fragments.append(_lore.note(luck) if i > 0 else _lore.fragment(luck))   # раньше записки лежали без чисел
	# Обломок в небе молчит: о нём скажет клиент.
	_world.sky_cache["wreck"].announced = true
	_world.sky_cache["wreck"].opened = _rng.randi_range(0, 3) == 0
	for i in _hero.inv.slots.size():
		if _rng.randi_range(0, 9) == 0:
			_hero.inv.slots[i] = ItemStack.new(IDs.I.CRYSTAL, _rng.randi_range(95, 99))
	_press = 0
	return _save.encode(_save.gather())


## Терминалы на полу, на полках и в толще земли, как после обвала. Глав девять, поэтому часть мест
## рассказывает одно и то же, а у двух главы нет вовсе.
func _furnish(room: Rect2i, circuit: int) -> void:
	super(room, circuit)
	for i in DESKS:
		var c := _inside(room)
		while not _world.is_solid_cell(c + Vector2i.DOWN) and c.y < room.end.y - 1:
			c.y += 1
		if _world.machines.has(c) or _world.terminals.has(c):
			continue
		_world.set_tile(c.x, c.y, IDs.T.TERMINAL)
		_world.terminals.append(c)
		if i < DESKS - 2:
			_world.terminal_chapters[c] = i % 9


# ------------------------------------------------------------------ ИГРА

## Котик оказывается у терминала, под лапы падают шкатулки, открывается сундук в небе.
func _call_shades() -> Array:
	var call := _stand()
	_acts = []
	_words = []
	_holds = PackedFloat64Array()
	_heard = []
	if _rng.randi_range(0, 2) == 0:
		var count := [1, 1, 2][_rng.randi_range(0, 2)] as int
		var at: Vector2 = _hero.global_position + Vector2(_rng.randf_range(-24.0, 24.0), -8.0)
		var box: Node2D = _items.drop(IDs.I.BLACK_BOX, count, at)
		_acts.append(["drop", IDs.I.BLACK_BOX, count, box.global_position, box.vel])
	if _rng.randi_range(0, 9) == 0:
		_acts.append(["attic"])
	return call


## Пока E не держат, котика каждую секунду ставят у другого терминала.
func _stand() -> Array:
	var desks: Array = _world.terminals.filter(func(c: Vector2i) -> bool: return c.y < ROOM.y + 2)
	if desks.is_empty() or _press > 0:
		return []
	for attempt in 12:
		var at: Vector2 = _world.cell_to_world(desks[_rng.randi_range(0, desks.size() - 1)]) \
				+ Vector2(_rng.randf_range(-44.0, 44.0), _rng.randf_range(-20.0, 8.0))
		if not _world.rect_solid_hero(Rect2(at - Vector2(6.0, 11.0), Vector2(12.0, 22.0))):
			_hero.global_position = at
			_hero.vel = Vector2.ZERO
			_press = [4, 60, 136, 150, 150, 150][_rng.randi_range(0, 5)]
			_aim = at + Vector2(_rng.randf_range(-40.0, 40.0), _rng.randf_range(-24.0, 24.0))
			return ["stand", at]
	return []


## У терминала E держат: до конца, дольше или бросают на полдороге. Прицел то на нём, то где придётся.
func _decide() -> void:
	super()
	_press -= 1
	_hero.building_cell = _hero._aim_cell(_aim)
	if _press <= 0 or _hero.interact_target().get("kind", "") != "terminal":
		return
	for key: Key in KEYS + [KEY_X]:
		_held[key] = false
	_held[KEY_A] = _press % 90 < 4
	_buttons[MOUSE_BUTTON_LEFT] = false
	_buttons[MOUSE_BUTTON_RIGHT] = false
	_held[KEY_E] = true
	_aim_left = 2
	_drag = Vector2.ZERO


## Сундук небесного тайника открывают настоящим окном, но видит его один обломок.
func _frame() -> void:
	super()
	if not _acts.any(func(act: Array) -> bool: return act[0] == "attic") or not _words.is_empty():
		return
	var panel: Control = root.get_node("UI").panel
	var wreck: Node2D = _world.sky_cache["wreck"]
	panel.chest = wreck.chest
	panel.visible = true
	wreck._process(FRAME)
	panel.visible = false
	panel.chest = null


func _note_frame() -> void:
	_words.append("\n".join(_heard))
	_heard = []
	_holds.append(_hero.task_progress)


func _noted() -> Dictionary:
	return {"acts": _acts, "said": _words, "holds": _holds}
