extends SceneTree
## «Рука» мастерской. По два нажатия у каждого рабочего места, без хода мира.
## В рюкзаке выбраны образцы и корм, а Player.edit_use даёт постройке пустую лапу.

const OUTPUT := "res://engine/target/editor_workplaces.bin"
const KINDS := ["Basket", "Cart", "Rod", "Bench", "Guard", "Lumber"]
const SLOTS := {"Bench": 0, "Cart": 1, "Rod": 2}

var _hero: Node2D
var _sfx: Node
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
	var places := _build(world, game.day_number)
	if places.is_empty():
		quit(1)
		return
	_hero = load("res://scripts/entities/player.gd").new()
	scene.add_child(_hero)
	_hero.set_physics_process(false)
	_hero.global_position = world.spawn_point
	_hero.nick = "Рыжик"
	game.player = _hero
	for i in _hero.inv.slots.size():
		_hero.inv.slots[i] = ItemStack.new()
	_hero.inv.slots[0] = ItemStack.new(IDs.I.GLASS, 3)
	_hero.inv.slots[1] = ItemStack.new(IDs.I.STONE, 3)
	_hero.inv.slots[2] = ItemStack.new(IDs.I.APPLE, 2)
	_hero.inv.slots[4] = ItemStack.new(IDs.I.CHEST, 1)
	var save: GDScript = load("res://scripts/core/save.gd")
	var data := {"seed": world.world_seed, "save": save.encode(save.gather())}
	game.editing = true
	_hero.set_editing(true)
	_sfx = root.get_node("Sfx")
	var camera := Camera2D.new()
	scene.add_child(camera)
	camera.global_position = world.cell_to_world(Vector2i(32, 15))
	camera.make_current()
	camera.force_update_scroll()
	game.connect("notification", _hear)
	var ok := _play(places)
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


func _build(world: Node, day: int) -> Array[Node]:
	var places: Array[Node] = []
	var base := load("res://scripts/machines/machine_base.gd")
	# В верхнем ряду места свободны, в нижнем работают свои котики.
	# Последняя корзина чужая: статус виден, погладить работника нельзя.
	for i: int in KINDS.size() * 2 + 1:
		var col := i % KINDS.size()
		var kind: String = KINDS[col]
		var foreign := i == KINDS.size() * 2
		var hired := i >= KINDS.size()
		var c := Vector2i(10 + 9 * col, 22 if hired else 8)
		if foreign:
			c = Vector2i(10, 15)
		if not base.place_machine(kind, c):
			printerr("Не удалось поставить ", kind, " в ", c)
			return []
		var m: Node = world.machines[c]
		var row := {"owner_uid": 47 if foreign else 0, "owner_nick": "Соня" if foreign else "Рыжик"}
		if hired:
			row["worker"] = {"name": i - KINDS.size(), "paid": day, "day": day,
					"moved": col + 1, "skill": col % 3}
			if kind == "Cart":
				row["only"] = IDs.I.STONE
			elif kind == "Bench":
				row["sample"] = IDs.I.MIRROR
		m.load_state(row)
		if kind == "Rod" and hired:
			# У свободной удочки сухо. У рыбака есть кого кормить яблоком.
			for x in range(1, 4):
				for y in range(1, 4):
					world.set_fluid(c + Vector2i(x, y), world.FLUID_MAX)
			var fishery := load("res://scripts/world/fishery.gd")
			m._look()
			if fishery.add(m.body(), 2) != 2:
				printerr("Не удалось заселить пруд у ", c)
				return []
			m._look()
		places.append(m)
	return places


func _hear(text: String, _color: Color) -> void:
	_notes.append(text)


func _play(places: Array[Node]) -> bool:
	var bag: Array = _hero.save_state()["inv"]
	for m in places:
		var slot: int = SLOTS.get(m.kind, 3)
		var initial: Dictionary = m.save_state()
		for _click in 2:
			_hero.inv.selected = slot
			_hero._edit_tick()
			_notes = []
			# Раздельные щелчки: Sfx глушит повтор той же ноты в течение 90 мс.
			_sfx._last_ms.clear()
			var pos: int = _sfx._pos_next
			var local: int = _sfx._next
			var used: bool = _hero.edit_use(m.cell)
			var sounds: Array = []
			if _sfx._pos_next != pos:
				sounds.append(_sound(_sfx._pos_pool[pos]))
			if _sfx._next != local:
				sounds.append(_sound(_sfx._pool[local]))
			if not used or _notes.is_empty() or sounds.size() != (2 if m._pet_t > 0.0 else 1):
				printerr("Нет ответа рабочего места ", m.kind, " в ", m.cell)
				return false
			var hero: Dictionary = _hero.save_state()
			var state: Dictionary = m.save_state()
			if _hero.inv.hand != null or hero["selected"] != slot or hero["inv"] != bag or state != initial:
				printerr("Изменились вещи или рабочее место ", m.kind, " в ", m.cell)
				return false
			_steps.append({"cell": m.cell, "kind": m.kind, "selected": slot, "used": used,
					"state": state, "inv": hero["inv"], "notes": _notes, "sounds": sounds,
					"status": m.status_line(), "joy": m._pet_t, "duty": m.state,
					"why": m.why, "sample": m.sample_now()})
	return true


func _sound(voice: Node) -> Array:
	return [_sfx.sounds.find_key(voice.stream), voice.volume_db, voice.pitch_scale]
