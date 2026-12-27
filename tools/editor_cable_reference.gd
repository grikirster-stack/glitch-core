extends SceneTree
## Канатка мастерской. Начальная линия из трёх опор попадает в сохранение,
## в набросок — только первый пролёт. Между командами мир не тикает.

const OUTPUT := "res://engine/target/editor_cable.bin"
const WIDTH := 64
const HEIGHT := 28
const A := Vector2i(43, 12)
const B := Vector2i(51, 12)
const C := Vector2i(60, 12)

var _world: Node
var _ed: Node2D
var _save: GDScript
var _palette: GDScript
var _sketches: GDScript
var _album: Array = []
var _steps: Array = []
var _notes: Array = []
var _drops: Array
var _ok := true


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	TranslationServer.set_locale("ru")
	var game := root.get_node("Game")
	game.creative = true
	game.scenario_mode = true
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	_world = root.get_node("World")
	_world.blind = true
	_world.biome = "meadow"
	_world.generate(31337)
	game.voyage.reset()
	game.voyage.home_seed = _world.world_seed
	_save = load("res://scripts/core/save.gd")
	_palette = load("res://scripts/core/editor_palette.gd")
	_sketches = load("res://scripts/core/sketches.gd")
	if not _prepare():
		printerr("Не удалось подготовить канатку и набросок")
		quit(1)
		return
	var hero: Node2D = load("res://scripts/entities/player.gd").new()
	scene.add_child(hero)
	hero.set_physics_process(false)
	hero.global_position = _world.spawn_point
	for i in hero.inv.slots.size():
		hero.inv.slots[i] = ItemStack.new()
	hero.inv.slots[hero.inv.selected] = ItemStack.new(IDs.I.STONE, 1)
	game.player = hero
	_drops = _save._item_nodes()
	var data := {"seed": _world.world_seed, "save": _save.encode(_save.gather()),
			"width": WIDTH, "height": HEIGHT, "sketches": _album}
	var old_cache: Array = _sketches._cache
	var old_path: String = _sketches._cache_path
	_sketches._cache_path = _sketches.path()
	_sketches._cache = _album
	_ed = load("res://scripts/world/map_editor.gd").new()
	_ed._fill_quick([])
	game.editing = true
	hero.set_editing(true)
	_ed.active = true
	game.connect("notification", _hear)
	_play(hero)
	game.disconnect("notification", _hear)
	_ed.active = false
	game.editing = false
	game.player = null
	_ed.free()
	hero.free()
	_sketches._cache = old_cache
	_sketches._cache_path = old_path
	if not _ok:
		printerr("Не удалось проверить автосвязь, гондолы и историю канатки")
		quit(1)
		return
	data["steps"] = _steps
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(data))
	var ok := file.get_error() == OK
	file.close()
	quit(0 if ok else 1)


func _prepare() -> bool:
	# Стена отделяет готовую линию от той, что соберём кистью.
	for y in HEIGHT:
		_world.set_tile(35, y, IDs.T.STONE)
	for x in 35:
		_world.set_tile(x, 20, IDs.T.STONE)
	for x in range(42, 62):
		_world.set_tile(x, 13, IDs.T.STONE)
	var base := load("res://scripts/machines/machine_base.gd")
	for c in [A, B, C]:
		if not base.place_machine("Pylon", c):
			return false
	var cw: Node2D = _world.cableway
	cw.link(A, B)
	cw.link(B, C)
	if cw.add_cabin(A) != "":
		return false
	var s: Dictionary = _sketches.capture(Rect2i(42, 10, 11, 4))
	if s.is_empty() or s["ropes"].size() != 1 or s["cabins"].size() != 1:
		return false
	s["id"] = 101
	s["title"] = "Первый пролёт"
	s["made"] = 1800000000
	_album.append(s)
	return true


func _play(hero: Node2D) -> void:
	var cw: Node2D = _world.cableway
	var p := Vector2i(4, 19)
	var q := Vector2i(12, 19)
	var r := Vector2i(20, 19)
	_step(["open"])
	_click(IDs.I.PYLON, p)
	# Кисть без гондолы зовёт её. Отмена одиночной опоры не должна
	# вернуть эту гондолу в покой на соседней линии.
	_click(IDs.I.PYLON, C)
	_step(["undo"])
	_step(["redo"])
	if int(cw.cabin_on_line(A).get("st", 0)) == 0:
		printerr("Кабина у первой опоры не поехала по вызову к третьей")
		_ok = false
	_click(IDs.I.PYLON, p)
	_click(IDs.I.GONDOLA, p)
	_click(IDs.I.GONDOLA, Vector2i(30, 19))
	# Для q у героя остался трос от первой опоры. Перед r троса уже нет.
	if hero.inv.count_of(IDs.I.CABLE) == 0:
		_ok = false
	_step(["to", IDs.I.PYLON, q, false, true])
	_step(["to", IDs.I.PYLON, q + Vector2i.RIGHT, false, false])
	_step(["finish"])
	if hero.inv.count_of(IDs.I.CABLE) != 0:
		_ok = false
	_click(IDs.I.PYLON, r)
	if not cw.linked(q).has(p) or not cw.linked(q).has(r):
		_ok = false
	_click(IDs.I.PYLON, q)
	# Подвес и снятие в одном мазке меняют только следующий номер.
	_step(["to", IDs.I.GONDOLA, p, false, true])
	_step(["to", IDs.I.GONDOLA, p + Vector2i.UP, true, true])
	_step(["finish"])
	_step(["to", IDs.I.GONDOLA, p + Vector2i.UP, false, true])
	_step(["cancel"])
	# Только гондола, без новых построек. Повторный клик занятой линии.
	_click(IDs.I.GONDOLA, p)
	_step(["undo"])
	_step(["redo"])
	if cw.cabin_on_line(p).is_empty():
		_ok = false
	_click(IDs.I.GONDOLA, q)
	_click(IDs.I.PYLON, p)
	_click(IDs.I.GONDOLA, p + Vector2i.UP, true)
	_step(["undo"])
	_step(["redo"])
	_step(["undo"])
	# Ластик по средней опоре снимает оба каната и кабину.
	_click(IDs.I.PYLON, q, true)
	_step(["undo"])
	_step(["redo"])
	_step(["undo"])
	# Сначала пустое небо, затем замена пролёта с внешней связью
	# и обрезка левой опоры за краем карты.
	var dst := Vector2i(20, 10)
	_step(["paste", 0, dst, false])
	_step(["undo"])
	_step(["redo"])
	_step(["undo"])
	_step(["paste", 0, dst, true])
	_step(["paste", 0, Vector2i(16, 20), true])
	_step(["undo"])
	_step(["redo"])
	_step(["paste", 0, Vector2i(1, 10), false])
	_step(["undo"])
	_step(["redo"])
	# После замены пролёта p осталась одна. Рамка ведёт линию от неё
	# снизу вверх, а следующая вешает кабину у самой верхней опоры.
	_step(["area", IDs.I.PYLON, Vector2i(7, 19), Vector2i(7, 17)])
	_step(["undo"])
	_step(["redo"])
	_step(["area", IDs.I.GONDOLA, Vector2i(7, 16), Vector2i(8, 16)])
	_step(["undo"])
	_step(["redo"])
	if not cw.linked(p).has(Vector2i(7, 19)) or cw.cabin_on_line(p).is_empty():
		printerr("Заливка рамки не собрала линию с гондолой")
		_ok = false


func _click(item: int, cell: Vector2i, erase := false) -> void:
	_step(["to", item, cell, erase, true])
	_step(["finish"])


func _hear(text: String, _color: Color) -> void:
	_notes.append(text)


func _step(op: Array) -> void:
	var n := 0
	var used := false
	var word := ""
	var hint := ""
	_notes = []
	match op[0]:
		"to":
			var c: Vector2i = op[2]
			_ed.pick(_palette.item(op[1]))
			word = _ed.click_word(c)
			var m: Node = _world.machines.get(c)
			if m != null and m.kind == "Pylon":
				hint = m.logic_hint()
			if op[4] and not op[3]:
				used = _ed._brush_use(c)
			if not used:
				_ed._stroke_to(c, op[3], op[4])
		"paste":
			_ed.pick(_palette.sketch(_album[op[1]]["id"]))
			_ed.sketch_flip = op[3]
			_notes.clear()
			n = _ed.place_sketch(op[2])
		"area":
			_ed.pick(_palette.item(op[1]))
			n = _ed.area(op[2], op[3])
		"finish": _ed._finish_stroke()
		"cancel": _ed._cancel_stroke()
		"undo": _ed.undo()
		"redo": _ed.redo()
	var pylons: Array = []
	var tiles := PackedByteArray()
	for y in HEIGHT:
		var i: int = y * _world.W
		tiles.append_array(_world.tiles.slice(i, i + WIDTH))
		for x in WIDTH:
			var m: Node = _world.machines.get(Vector2i(x, y))
			if m != null and m.kind == "Pylon":
				pylons.append(m.save_state())
	if _save._item_nodes() != _drops:
		printerr("После правки канатки выпали вещи на шаге ", _steps.size())
		_ok = false
	_steps.append({"op": op, "n": n, "used": used, "word": word, "hint": hint, "notes": _notes,
			"pylons": pylons, "tiles": tiles, "layout": _world.cableway.layout(),
			"undo": _ed._undo.size(), "redo": _ed._redo.size(), "strokes": _ed.strokes,
			"painted": _ed.painted, "erased": _ed.erased, "placed": _ed.sketches_placed})
