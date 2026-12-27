extends SceneTree
## Постройки лагеря в мастерской (ADR-011, § 6). Записи самих построек
## снимаем до мазков и после каждого шага, включая наполнение между откатами.

const OUTPUT := "res://engine/target/editor_camp.bin"
const SEED := 31337

var _world: Node
var _ed: Node2D
var _save: GDScript
var _chest: Vector2i
var _bed: Vector2i
var _cache: Vector2i
var _steps: Array = []
var _drops: Array
var _ok := true


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var game := root.get_node("Game")
	game.creative = true
	TranslationServer.set_locale("ru")
	_save = load("res://scripts/core/save.gd")
	_world = root.get_node("World")
	_world.blind = true
	_world.biome = "meadow"
	_world.generate(SEED)
	if not _camp():
		printerr("Не удалось подготовить сундук лагеря, лежанку и тайник руины")
		quit(1)
		return
	var data := _machines()
	data["seed"] = SEED
	_drops = _save._item_nodes()
	_ed = load("res://scripts/world/map_editor.gd").new()
	_ed._fill_quick([])  # первая кисть — камень, размер 1
	game.editing = true
	_ed.active = true
	_play()
	_ed.active = false
	game.editing = false
	_ed.free()
	if not _ok or _world.camp_chest_cell != _chest or _state(_cache) != data["cache"]:
		printerr("Не удалось восстановить лагерь без добычи и сохранить тайник")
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
	print("Лагерь в мастерской — %d шагов в %s" % [_steps.size(), OUTPUT])
	quit(0 if ok else 1)


func _camp() -> bool:
	_chest = _world.camp_chest_cell
	if _world.ruin_caches.is_empty() or not _world.machines.has(_chest):
		return false
	_cache = _world.ruin_caches[0]["cell"]
	if not _world.machines.has(_cache) or not _world.machines[_cache].permanent:
		return false
	# В обычном лагере есть сундук. Рядом ставим лежанку и проверяем,
	# что редактор снимет даже такую, которую в игре разобрать нельзя.
	_bed = _world.beacon_cell + Vector2i.RIGHT
	var base := load("res://scripts/machines/machine_base.gd")
	if not base.place_machine("CatBed", _bed):
		return false
	_world.machines[_bed].permanent = true
	return true


func _state(cell: Vector2i) -> Dictionary:
	var machine: Node = _world.machines.get(cell)
	return machine.save_state() if machine != null else {}


func _machines() -> Dictionary:
	return {"chest": _state(_chest), "bed": _state(_bed), "cache": _state(_cache)}


func _play() -> void:
	_step(["finish"])
	_erase(_cache)
	_step(["finish"])
	# Отмена недоведённого мазка не создаёт шага истории.
	_erase(_chest)
	_step(["cancel"])
	_erase(_bed)
	_step(["cancel"])
	_erase(_chest)
	_step(["finish"])
	_step(["undo"])
	# Меняются и прежняя стопка, и пустая ячейка. Повтор запомнит обе.
	_step(["put", IDs.I.COAL, 5])
	_step(["put", IDs.I.STONE, 7])
	_step(["redo"])
	_step(["undo"])
	# Отказ на тайнике не должен стереть возможность повтора.
	_erase(_cache)
	_step(["finish"])
	_step(["redo"])
	_step(["undo"])
	_erase(_bed)
	_step(["finish"])
	_step(["undo"])
	_step(["redo"])
	_step(["undo"])
	# Два нажатия до отпускания — один шаг с обеими постройками.
	_erase(_bed)
	_erase(_chest)
	_step(["finish"])
	_step(["undo"])
	_step(["put", IDs.I.STONE, 2])
	_step(["redo"])
	_step(["undo"])


func _erase(cell: Vector2i) -> void:
	_step(["to", cell.x, cell.y])


func _step(op: Array) -> void:
	var denied := ""
	match op[0]:
		"to":
			var before: String = _ed._stroke.get("denied", "")
			_ed._stroke_to(Vector2i(op[1], op[2]), true, true)
			var after: String = _ed._stroke.get("denied", "")
			denied = after if before != after else ""
		"finish":
			_ed._finish_stroke()
		"cancel":
			_ed._cancel_stroke()
		"undo":
			_ed.undo()
		"redo":
			_ed.redo()
		"put":
			var chest: Node = _world.machines.get(_chest)
			if chest == null or chest.receive_item(op[1], op[2]) != 0:
				_ok = false
	var drops: Array = _save._item_nodes()
	if drops != _drops:
		_ok = false
	var frame := _machines()
	frame.merge({"op": op, "camp": _world.camp_chest_cell, "drops": drops.size(), "denied": denied,
			"undo": _ed._undo.size(), "redo": _ed._redo.size(), "strokes": _ed.strokes, "erased": _ed.erased})
	_steps.append(frame)
