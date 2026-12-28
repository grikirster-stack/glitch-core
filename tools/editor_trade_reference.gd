extends SceneTree
## «Рука» мастерской. Один раз до сохранения обновляем прилавок и доску почты
## через _refresh. Между нажатиями мир, очередь и почтовая ракета стоят.

const OUTPUT := "res://engine/target/editor_trade.bin"
const STALL := Vector2i(12, 9)
const MAIL := Vector2i(20, 9)
const POST := Vector2i(28, 9)

var _hero: Node2D
var _sfx: Node
var _farm: Dictionary
var _mail: Dictionary
var _notes: Array = []
var _steps: Array = []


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
	var world := root.get_node("World")
	world.blind = true
	world.biome = "meadow"
	world.generate(31337)
	game.voyage.reset()
	game.voyage.home_seed = world.world_seed
	_hero = load("res://scripts/entities/player.gd").new()
	scene.add_child(_hero)
	_hero.set_physics_process(false)
	_hero.global_position = world.spawn_point
	_hero.nick = "Рыжик"
	game.player = _hero
	for i in _hero.inv.slots.size():
		_hero.inv.slots[i] = ItemStack.new()
	_hero.inv.slots[0] = ItemStack.new(IDs.I.STONE, 3)
	_hero.inv.slots[1] = ItemStack.new(IDs.I.APPLE, 3)
	_hero.inv.slots[2] = ItemStack.new(IDs.I.COAL, 4)
	_hero.inv.slots[5] = ItemStack.new(IDs.I.APPLE, 8)
	if not _build(world, game):
		printerr("Не удалось подготовить очередь или почту")
		quit(1)
		return
	var save: GDScript = load("res://scripts/core/save.gd")
	var data := {"seed": world.world_seed, "save": save.encode(save.gather())}
	# Обновляем очередь и витрину перед нажатием. Табличка хранителя в Rust
	# пока только загружается из карты, её собственные часы стоят.
	for c: Vector2i in [STALL, MAIL]:
		world.machines[c]._process(1.0 / 60.0)
	game.editing = true
	_hero.set_editing(true)
	_sfx = root.get_node("Sfx")
	var camera := Camera2D.new()
	scene.add_child(camera)
	camera.global_position = world.cell_to_world(MAIL)
	camera.make_current()
	camera.force_update_scroll()
	game.connect("notification", _hear)
	var ok := _play(world.machines)
	game.disconnect("notification", _hear)
	game.editing = false
	game.player = null
	_hero.free()
	if not ok:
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
	ok = file.get_error() == OK
	file.close()
	quit(0 if ok else 1)


func _build(world: Node, game: Node) -> bool:
	var base := load("res://scripts/machines/machine_base.gd")
	if not base.place_machine("Stall", STALL) or not base.place_machine("Mail", MAIL) \
			or not base.place_machine("KeeperPost", POST):
		return false
	var stall: Node = world.machines[STALL]
	var pad: Node = world.machines[MAIL]
	var owner := {"owner_uid": 0, "owner_nick": _hero.nick}
	stall.load_state(owner)
	pad.load_state(owner)
	var farm := load("res://scripts/world/farm.gd")
	var mail := load("res://scripts/world/mail.gd")
	_farm = farm.state(0)
	_farm["day"] = game.day_number
	_farm["plan"] = [[IDs.I.COAL, 5, 1], [IDs.I.APPLE, 5, 1]]
	_farm["came"] = 2
	stall._refresh()
	stall._rng.seed = world.world_seed
	for order: Array in _farm["plan"]:
		stall._arrive(order[0], order[1], order[2])
	_mail = mail.state(0)
	_mail["day"] = game.day_number
	_mail["till"] = 7
	_mail["orders"] = [["snow", IDs.I.COAL, 20, 4], ["city", IDs.I.APPLE, 20, 4]]
	pad._refresh()
	return stall.queue.size() == 2 and pad.orders.size() == 2 and pad.till == 7


func _play(machines: Dictionary) -> bool:
	# Первому покупателю не хватает угля. Второй получает яблоки из двух
	# стопок. Остатка хватило бы и на повторную продажу тому же покупателю.
	for slot: int in [0, 5, 2]:
		if not _click(machines[STALL], slot):
			return false
		if _farm["sold"] != 1 or _hero.inv.count_of(IDs.I.APPLE) != 6 or _hero.inv.count_of(IDs.I.COAL) != 4:
			printerr("Ошибка выдачи товара в очереди")
			return false
	# Касса, оба заказа, напоминание о сундуке, вылет и снова первый заказ.
	var bag: Array = _hero.save_state()["inv"]
	for i in 6:
		if not _click(machines[MAIL], i) or _mail["till"] != 0:
			printerr("Не удалось забрать выручку или прочитать почту")
			return false
	# Табличка хранителя принимает нажатие без сообщения.
	for i in 2:
		if not _click(machines[POST], i) or not _notes.is_empty():
			return false
	return _hero.save_state()["inv"] == bag


func _click(m: Node, slot: int) -> bool:
	_hero.inv.selected = slot
	_hero._edit_tick()
	_notes = []
	_sfx._last_ms.clear()
	var pos: int = _sfx._pos_next
	var local: int = _sfx._next
	var used: bool = _hero.edit_use(m.cell)
	var sounds: Array = []
	if _sfx._pos_next != pos:
		sounds.append(_sound(_sfx._pos_pool[pos]))
	if _sfx._next != local:
		sounds.append(_sound(_sfx._pool[local]))
	var hero: Dictionary = _hero.save_state()
	if not used or _hero.inv.hand != null or hero["selected"] != slot or sounds.is_empty():
		printerr("Нет ответа ", m.kind, " в ", m.cell)
		return false
	_steps.append({"cell": m.cell, "kind": m.kind, "selected": slot, "used": used,
			"state": m.save_state(), "inv": hero["inv"], "notes": _notes, "sounds": sounds,
			"sold": _farm["sold"], "hearts": _farm["hearts"], "streak": _farm["streak"],
			"till": _mail["till"]})
	return true


func _hear(text: String, _color: Color) -> void:
	_notes.append(text)


func _sound(voice: Node) -> Array:
	return [_sfx.sounds.find_key(voice.stream), voice.volume_db, voice.pitch_scale]
