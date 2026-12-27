extends SceneTree
## Кисть семян в мастерской (ADR-011, § 6). Снимаем состояние даже стёртых
## растений в памяти редактора — в файле игры у них уже не будет подписи.

const OUTPUT := "res://engine/target/editor_plants.bin"
const SEED := 31337
const X := 330
const Y := 20

var _game: Node
var _world: Node
var _ed: Node2D
var _palette: GDScript
var _first: int
var _steps: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_game = root.get_node("Game")
	_game.creative = true
	TranslationServer.set_locale("ru")
	_world = root.get_node("World")
	_world.blind = true
	_world.biome = "meadow"
	_world.generate(SEED)
	_first = _world.plants.size()
	var hero: Node2D = load("res://scripts/entities/player.gd").new()
	hero.nick = "Рыжик"
	hero.look = 3
	hero.set_chest(Atelier.guide_cells(0))
	_game.player = hero
	var dna := Dna.with_coat(hero.dna, Avatar.resolve(hero.look, Profile.Look.COLOR))
	var data := {"seed": SEED, "nick": hero.nick, "dna": dna}
	_palette = load("res://scripts/core/editor_palette.gd")
	_ed = load("res://scripts/world/map_editor.gd").new()
	_ed._fill_quick([])
	_game.editing = true
	_ed.active = true
	var played := _play()
	_ed.active = false
	_game.editing = false
	_game.player = null
	_ed.free()
	hero.free()
	if not played or dna == Dna.NONE:
		printerr("Не удалось посадить рощу и дерево с ДНК")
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
	print("Посадки в мастерской — %d шагов в %s" % [_steps.size(), OUTPUT])
	quit(0 if ok else 1)


func _play() -> bool:
	# Грядка над лагерем. За краем мира, в блоке, без почвы и в сундуке.
	for col in range(X, X + 14):
		_step(["tile", col, Y + 1, IDs.T.GRASS])
	_tap(-1, Y)
	_tap(X, Y + 1)
	_tap(X - 1, Y)
	var chest: Vector2i = _world.camp_chest_cell
	_tap(chest.x, chest.y)
	_tap(X, Y, IDs.I.SEED_PALM)
	# Кисть 9 × 9 всё равно сажает по линии, через клетку. Пропуски
	# при движении беззвучны, отдельное нажатие объясняет отказ.
	_step(["to", X, Y, IDs.I.SEED_APPLE, false, 9, false, true])
	_step(["to", X + 6, Y, IDs.I.SEED_APPLE, false, 9, false, false])
	_step(["finish"])
	if _world.plants.size() != _first + 4:
		return false
	_tap(X, Y)
	_tap(X + 1, Y)
	_step(["fruit", 0, 2])
	_step(["undo"])
	_step(["redo"])
	# Ластик видит две клетки ствола. При повторном стирании запоминает
	# столько яблок, сколько осталось после отмены. Отказ не сбивает повтор.
	_tap(X, Y - 2, IDs.I.SEED_APPLE, true)
	_tap(X, Y - 1, IDs.I.SEED_APPLE, true)
	_step(["undo"])
	_step(["fruit", 0, 1])
	_tap(X, Y)
	_step(["redo"])
	_step(["undo"])
	if _game.flora[_first] != 1:
		return false
	# Колоски вплотную к деревьям, кисть движется справа налево.
	_step(["to", X + 5, Y, IDs.I.WHEAT, false, 3, false, true])
	_step(["to", X + 1, Y, IDs.I.WHEAT, false, 3, false, false])
	_step(["cancel"])
	# Низкий потолок мешает дереву, кусту хватает места. На три клетки
	# выше растёт второй ярус в том же столбце.
	_step(["tile", X + 8, Y - 2, IDs.T.MOSS])
	_tap(X + 8, Y, IDs.I.SEED_SPRUCE)
	_tap(X + 8, Y, IDs.I.SEED_BUSH)
	_tap(X + 8, Y - 3, IDs.I.SPORE)
	_step(["tile", X + 13, Y + 1, IDs.T.SAND])
	_tap(X + 13, Y, IDs.I.SEED_PALM)
	# Подписанную сакуру заслоняет блок. Снятие блока и стирание дерева
	# остаются двумя разными шагами. Отмена нового мазка оставляет повтор.
	_step(["tile", X + 10, Y + 1, IDs.T.DIRT])
	_step(["to", X + 10, Y, IDs.I.SEED_SAKURA, true, 5, false, true])
	_step(["finish"])
	var tree: Node2D = _world.plants.back()
	if tree.dna == 0 or tree.by != _game.player.nick:
		return false
	_step(["tile", X + 10, Y, IDs.T.GLASS])
	_tap(X + 10, Y, IDs.I.SEED_APPLE, true)
	_tap(X + 10, Y, IDs.I.SEED_APPLE, true)
	_step(["undo"])
	_step(["to", X + 10, Y, IDs.I.SEED_APPLE, false, 1, true, true])
	_step(["cancel"])
	_step(["redo"])
	_step(["undo"])
	# Пересадка на то же место. После двух отмен в списке остаются оба
	# номера, а у ствола ластик проверяет последнее растение, уже стёртое.
	_tap(X + 10, Y, IDs.I.SEED_APPLE, true)
	_tap(X + 10, Y, IDs.I.SEED_RUBBER)
	_step(["undo"])
	_step(["undo"])
	_tap(X + 10, Y, IDs.I.SEED_APPLE, true)
	return tree.alive


func _tap(x: int, y: int, item := IDs.I.SEED_APPLE, erase := false) -> void:
	_step(["to", x, y, item, false, 1, erase, true])
	_step(["finish"])


func _step(op: Array) -> void:
	var denied := ""
	match op[0]:
		"tile":
			_world.set_tile(op[1], op[2], op[3])
		"to":
			_ed.pick(_palette.seed_dna(op[3]) if op[4] else _palette.item(op[3]))
			_ed.sizes[_ed.tool] = op[5]
			var before: String = _ed._stroke.get("denied", "")
			_ed._stroke_to(Vector2i(op[1], op[2]), op[6], op[7])
			var after: String = _ed._stroke.get("denied", "")
			denied = after if before != after else ""
		"fruit":
			_game.flora[_first + op[1]] = op[2]
		"finish":
			_ed._finish_stroke()
		"cancel":
			_ed._cancel_stroke()
		"undo":
			_ed.undo()
		"redo":
			_ed.redo()
	var plants: Array = []
	for i in range(_first, _world.plants.size()):
		var p: Node2D = _world.plants[i]
		var g: Vector2i = _world.world_to_cell(p.home_pos)
		plants.append([p.kind, g.x, g.y, p.born, p.alive, _game.flora[i], p.dna, p.by])
	_steps.append({"op": op, "plants": plants, "denied": denied, "undo": _ed._undo.size(),
			"redo": _ed._redo.size(), "strokes": _ed.strokes, "painted": _ed.painted, "erased": _ed.erased})
