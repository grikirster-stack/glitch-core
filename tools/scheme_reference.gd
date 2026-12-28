extends "res://tools/work_reference.gd"
## Эталон ADR-037: тетрадь схем (scripts/ui/scheme_book.gd) и призрак постройки (scripts/world/ghost_plan.gd). Сначала
## страницы и то, как каждая поворачивается. Потом дворы из tools/work_reference.gd: котик ставит призрак то к своей
## удочке или верстаку, то на свободное место, продолжает начатое и жмёт правую кнопку на клетках призрака — на
## свободных, занятых, готовых и далёких, а блоков в рюкзаке то хватает, то нет. Раз в секунду он запоминает схему из
## того, что стоит вокруг. В конце каждая схема встаёт целиком в мастерской.
## То же самое повторяет engine/examples/verify_scheme.rs.
##
##     python3 -B tools/ci_tool.py res://tools/scheme_reference.gd --quit-after 2

const SCHEME_OUTPUT := "res://engine/target/scheme.bin"
## Сколько страниц котик примеряет в начале каждой секунды.
const TRIES := 5
## Сколько блоков логики со своими настройками стоит во дворе.
const LOGIC := 40

var _plans: GDScript
var _notebook: Control
var _clicks := 0
var _spot := {}
var _ghosts: Array = []
var _pages: Array = []


func _run() -> void:
	_seconds = 10
	_prepare()
	_open_farm()
	_open_notebook()
	_play_rooms(SCHEME_OUTPUT, "Тетрадь схем")


func _open_notebook() -> void:
	# Блоки, которые уже стоят, призрак здесь гасит на первом своём кадре: ядро делает так же, а в игре это случается
	# чуть раньше, прямо в кнопке. Экрана нет, и салют запоминает инструмент.
	_plans = _rewrite("res://scripts/world/ghost_plan.gd", [
		["g._entry = _entry_of(s, anchor)", "g._entry = _entry_of(s, anchor)\n\tg._is_new = true"],
		["func _check() -> void:", WAITS],
		['if bool(e["done"]) and need.has(int(e["item"])):', 'if (bool(e["done"]) or _stands(e)) and need.has(int(e["item"])):'],
		["if UI.fireworks != null and is_instance_valid(UI.fireworks):", "if true:"],
		["UI.fireworks.burst(at, randi() & 0xFF)", 'Engine.get_meta("bursts").append(at)'],
		["## Сколько клеток ещё ждут блока.", STANDS + "## Сколько клеток ещё ждут блока."],
	])
	Engine.set_meta("bursts", [])
	_notebook = root.get_node("UI").schemes
	for s: Dictionary in _notebook.PAGES:
		var turns: Array = range(4).map(func(how: int) -> Array:
			var turned: Dictionary = _plans.turned(s, how)
			return [] if turned.is_empty() else [turned["cells"], turned["beams"]])
		_pages.append([s["title"], s["line"], s["steps"], bool(s.get("quest", false)), turns])


const WAITS := """var _is_new := false


func _check() -> void:
	if _is_new:
		_is_new = false
		return"""
const STANDS := """static func _stands(e: Dictionary) -> bool:
	if TILE_ITEMS.has(int(e["item"])):
		return (TILE_ITEMS[int(e["item"])] as Array).has(World.get_tile(e["c"].x, e["c"].y))
	var m = World.machines.get(e["c"])
	return m != null and String(m.kind) == String(e["kind"])


"""


## Слова тетради, призрака и котика, которому призрак ведёт лапу, — тоже слова ядра.
func _hear(text: String, color: Color) -> void:
	if get_stack().any(func(call: Dictionary) -> bool:
		return String(call["source"]).get_file() in ["ghost_plan.gd", "scheme_book.gd"] or call["function"] == "_ghost_step"):
		_heard.append(text)
	else:
		super(text, color)


func _finish(path: String, data: Dictionary) -> void:
	super(path, data.merged({"pages": _pages, "workshops": _workshops()}))


# ------------------------------------------------------------------ ДВОР

func _build_room(seed_value: int, biome: String, garden: bool) -> PackedByteArray:
	_plans.stop()
	return super(seed_value, biome, garden)


func _furnish(room: Rect2i, circuit: int) -> void:
	super(room, circuit)
	var signs: int = load("res://scripts/machines/light_screen.gd").CHARS.length()
	for i in LOGIC:
		_build(CIRCUIT[_rng.randi_range(0, CIRCUIT.size() - 1)], _free())
	for i in 3:
		var screen := _place("Screen", _free())
		if screen != null:
			screen.set_dots(screen.glyph(_rng.randi_range(0, signs - 1)))
			screen.set_color(_rng.randi_range(1, 7))
			screen.set_abc(_rng.randi_range(0, 1))
		var console := _place("Clockwork", _free())
		if console != null and i > 0:
			console.set_tape(console.STARTERS[_rng.randi_range(0, console.STARTERS.size() - 1)])


func _call_shades() -> Array:
	super()
	_ghosts = []
	for i in TRIES:
		_acts.append(_begin(_some_page()))
		_acts.append(_give_up())
		if _rng.randi_range(0, 2) == 0:
			_come(_free())
	if _plans.active == null or _rng.randi_range(0, 9) == 0:
		_acts.append(_begin(_small_page()))
	_pack()
	for e: Dictionary in _plans.active.cells:
		if not e["done"] and _rng.randi_range(0, 3) == 0:
			_clear(e)
	var spot := _pending()
	if not spot.is_empty() and _rng.randi_range(0, 3) == 0 and _empty(spot["c"]):
		_world.set_tile(spot["c"].x, spot["c"].y, IDs.T.STONE)
		_acts.append(["tile", spot["c"].x, spot["c"].y, IDs.T.STONE])
	for attempt in 12 if not spot.is_empty() else 0:
		if _come(spot["c"] + Vector2i(_rng.randi_range(-4, 4), _rng.randi_range(-1, 3))):
			break
	_acts.append(_remember(_free() + Vector2i(_rng.randi_range(-6, 6), _rng.randi_range(-3, 3))))
	_ears.take()
	_heard = []
	return []


## «Запомнить мою схему»: блоки логики вокруг этой клетки.
func _remember(c: Vector2i) -> Array:
	var nick: String = ["Мурзик", ""][_rng.randi_range(0, 1)]
	return ["remember", c.x, c.y, nick, _plans.capture(c, nick)]


func _some_page() -> int:
	return _rng.randi_range(0, _pages.size() - 1)


## Схема, которую котик успеет собрать.
func _small_page() -> int:
	while true:
		var page := _some_page()
		if _notebook.PAGES[page]["cells"].size() <= _rng.randi_range(4, 12):
			return page
	return 0


## Кнопка «Построить по схеме».
func _begin(page: int) -> Array:
	var tip := _tip(page)
	return ["scheme", page, tip, _press("build", page), _cells()]


## Строка страницы о том, чего схеме не хватает и где это взять.
func _tip(page: int) -> String:
	var ui: Node = root.get_node("UI")
	ui.player = _hero
	var tip: String = _notebook.lack_how(_notebook.PAGES[page])
	ui.player = null
	return tip


func _give_up() -> Array:
	return ["unscheme", _press("stop", 0)]


func _press(button: String, page: int) -> Array:
	var ui: Node = root.get_node("UI")
	ui.player = _hero
	_heard = []
	_notebook.page = page
	_notebook.press(button)
	ui.player = null
	return _heard.duplicate()


## Клетки призрака: где, какая вещь, положение и режим.
func _cells() -> PackedInt64Array:
	var out := PackedInt64Array()
	for e: Dictionary in _plans.active.cells:
		out.append_array([e["c"].x, e["c"].y, e["item"], e["dir"], e["mode"]])
	return out


## Клетка призрака, которая ещё ждёт блока.
func _pending() -> Dictionary:
	var waits: Array = _plans.active.cells.filter(func(e: Dictionary) -> bool: return not e["done"])
	return waits[_rng.randi_range(0, waits.size() - 1)] if not waits.is_empty() else {}


## Блоки, которых схеме не хватает, — в рюкзак: в быстрый ряд, поглубже, а какие-то забыты.
func _pack() -> void:
	for e: Dictionary in _plans.active.cells:
		if e["done"] or _hero.inv.count_of(e["item"]) > 0 or _rng.randi_range(0, 3) == 0:
			continue
		var slot := _rng.randi_range(0, 27)
		var count := _rng.randi_range(1, 9)
		_hero.inv.slots[slot] = ItemStack.new(e["item"], count)
		_acts.append(["bag", slot, e["item"], count])


## Освободить клетку, если в ней порода или чужая постройка.
func _clear(spot: Dictionary) -> void:
	var c: Vector2i = spot["c"]
	if not _yard.has_point(c) or not _plans.active._blocked(spot):
		return
	if _world.machines.has(c):
		var number: int = _world.machines.values().find(_world.machines[c])
		_acts.append(["break", number, _break(_world.machines[c])])
	else:
		_world.set_tile(c.x, c.y, IDs.T.AIR)
		_acts.append(["tile", c.x, c.y, IDs.T.AIR])


## Котик — в эту клетку, если он в неё влезет.
func _come(c: Vector2i) -> bool:
	var at: Vector2 = _world.cell_to_world(c) + Vector2(0.0, -3.5)
	if not _yard.has_point(c) or _world.rect_solid_hero(Rect2(at - Vector2(6.0, 11.0), Vector2(12.0, 22.0))):
		return false
	_hero.global_position = at
	_hero.vel = Vector2.ZERO
	_acts.append(["stand", at])
	return true


## Правая кнопка на клетках призрака: короткие нажатия, долгие и протяжка через соседние клетки.
func _decide() -> void:
	super()
	_held[KEY_E] = false   # что делает E во дворе, сверяет work_reference.gd
	# Кадры физики здесь стоят, а по ним котик узнаёт, держали ли кнопку на прошлом кадре.
	var now := Engine.get_physics_frames()
	_hero._ghost_frame = now - (1 if _hero._ghost_frame == now else 2)
	if _plans.active == null:
		return
	_clicks -= 1
	if _clicks <= 0:
		_clicks = _rng.randi_range(6, 20)
		_spot = _pending() if _rng.randi_range(0, 4) > 0 else {}
		if _spot.is_empty():
			_spot = _plans.active.cells[_rng.randi_range(0, _plans.active.cells.size() - 1)]
		_drag = Vector2(_rng.randf_range(-2.0, 2.0), 0.0) if _rng.randi_range(0, 5) == 0 else Vector2.ZERO
		_aim = _world.cell_to_world(_spot["c"]) + Vector2(_rng.randf_range(-7.0, 7.0), _rng.randf_range(-7.0, 7.0))
	_aim += _drag
	_held[KEY_X] = _held[KEY_X] and _clicks % 7 == 0
	_buttons[MOUSE_BUTTON_LEFT] = false
	_buttons[MOUSE_BUTTON_RIGHT] = _clicks % 12 < 5
	_hero.test_input["mouse"] = _aim


func _whole_frame() -> Array:
	var fresh := super()
	var ghost: Node2D = _plans.active
	if ghost != null:
		ghost._process(FRAME)
		if ghost.is_queued_for_deletion():
			ghost.free()
	return fresh


## Что с призраком: какие клетки готовы, сколько секунд он гаснет, где вспыхнул салют и что в лапе.
func _note_frame() -> void:
	super()
	var out := PackedFloat64Array([_hero.inv.selected])
	if _plans.active != null:
		for e: Dictionary in _plans.active.cells:
			out.append(float(e["done"]))
		out.append(_plans.active._done_t)
	for at: Vector2 in Engine.get_meta("bursts"):
		out.append_array([at.x, at.y])
	Engine.get_meta("bursts").clear()
	_ghosts.append(out)


## Работников здесь нет, и о них не спрашиваем.
func _noted() -> Dictionary:
	return {"acts": _acts, "said": _words, "ghosts": _ghosts}


func _staff() -> void:
	pass


# ------------------------------------------------------------------ МАСТЕРСКАЯ

## Каждая схема целиком: где стоял котик, что сказала тетрадь, какие блоки встали и как они настроены.
func _workshops() -> Dictionary:
	_plans.stop()
	_rng.seed = 77
	_save._clear_world_nodes()
	_world.biome = "meadow"
	_world.generate(SEEDS[0])
	_game.voyage.reset()
	_game.creative = true
	_game.time_of_day = 0.3
	var file: PackedByteArray = _save.encode(_save.gather())
	if not _open(file):
		return {}
	var pages: Array = []
	for page in _pages.size():
		_hero.global_position = _world.cell_to_world(_ground())
		_hero.facing = [-1, 1][_rng.randi_range(0, 1)]
		var said := _press("build", page)
		var built: Array = []
		for e: Dictionary in _plans.active.cells:
			var m = _world.machines.get(e["c"])
			built.append([e["c"], e["item"], _plans._stands(e), _plans.dir_of(m) if m != null else -1,
					_plans.mode_of(m) if m != null else -1, m.coal if m != null and m.kind == "Ember" else -1])
		pages.append([page, _hero.global_position, _hero.facing, said, built])
		_plans.stop()
	_game.creative = false
	return {"file": file, "pages": pages}


func _ground() -> Vector2i:
	while true:
		var x := _rng.randi_range(30, _world.W - 30)
		var c := Vector2i(x, _world.surface[x] - 1)
		if _stands(c):
			return c
	return Vector2i.ZERO
