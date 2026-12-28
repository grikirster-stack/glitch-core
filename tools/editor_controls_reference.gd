extends SceneTree
## «Рука» мастерской. Сначала щёлкаем с вещами в рюкзаке, в конце —
## по горелке с пустым рюкзаком. Мир и лучи между командами не тикают.

const OUTPUT := "res://engine/target/editor_controls.bin"
const MACHINES := [
	{"kind": "Blinker", "dir": 2},
	{"kind": "Delay", "dir": 4},
	{"kind": "Dispenser", "dir": 3},
	{"kind": "Dispenser", "dir": 1, "gift": true},
	{"kind": "Sensor", "dir": 0, "on": true},
	{"kind": "Lever", "on": true},
	{"kind": "Button"},
	{"kind": "Button", "on": true, "hold_left": 0.25},
	{"kind": "Siren", "charge": Balance.SIREN_RECHARGE, "blasts": 3},
	{"kind": "Siren", "charge": 0.0},
	{"kind": "Siren", "charge": 5.25, "charging": true},
	{"kind": "Pharos", "color": BeamColors.Y},
	{"kind": "Pharos", "color": BeamColors.Y, "lens": true, "lamp_off": true},
	{"kind": "Pharos", "color": BeamColors.R},
	{"kind": "Pharos", "color": 0},
	{"kind": "Burner", "dir": 6, "fuel": [[IDs.I.COPPER_ORE, 3]],
			"color": BeamColors.G, "burn_left": 8.5},
	{"kind": "Burner", "dir": 7, "fuel": [[IDs.I.COAL, 2]], "enabled": false},
]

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
	var rows: Array = MACHINES.duplicate()
	# По одному пианино на ноту. Sfx гасит быстрый повтор одной и той же ноты.
	for i in 8:
		rows.append({"kind": "Piano", "dir": i})
	var machines: Array[Node] = []
	var base := load("res://scripts/machines/machine_base.gd")
	for i in rows.size():
		var c := Vector2i(10 + 2 * i, 9)
		var row: Dictionary = rows[i]
		if not base.place_machine(row["kind"], c):
			printerr("Не удалось поставить ", row["kind"], " в ", c)
			quit(1)
			return
		var m: Node = world.machines[c]
		m.load_state(row)
		machines.append(m)
		# После открытия сохранения движок пересчитает свет. Подадим его
		# настоящими лучами, чтобы сирена и прожекторы остались включены.
		var light := 0
		if m.kind == "Pharos":
			light = m.color
		elif m.kind == "Siren" and m.charging:
			light = BeamColors.R
		if light != 0:
			var lamp := c + Vector2i.UP
			if not base.place_machine("Burner", lamp):
				printerr("Не удалось поставить горелку в ", lamp)
				quit(1)
				return
			world.machines[lamp].load_state({"dir": 1, "color": light, "burn_left": 10.0})
	world.beams.rebuild()
	_hero = load("res://scripts/entities/player.gd").new()
	scene.add_child(_hero)
	_hero.set_physics_process(false)
	_hero.global_position = world.spawn_point
	game.player = _hero
	_clear_bag()
	_hero.inv.slots[0] = ItemStack.new(IDs.I.COAL, 4)
	_hero.inv.slots[1] = ItemStack.new(IDs.I.FLOWER, 3)
	_hero.inv.slots[2] = ItemStack.new(IDs.I.LENS, 2)
	var save: GDScript = load("res://scripts/core/save.gd")
	var data := {"seed": world.world_seed, "save": save.encode(save.gather())}
	game.editing = true
	_hero.set_editing(true)
	_sfx = root.get_node("Sfx")
	var camera := Camera2D.new()
	scene.add_child(camera)
	camera.global_position = world.cell_to_world(Vector2i(34, 9))
	camera.make_current()
	camera.force_update_scroll()
	game.connect("notification", _hear)
	var ok := _play(machines)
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


func _clear_bag() -> void:
	for i in _hero.inv.slots.size():
		_hero.inv.slots[i] = ItemStack.new()


func _hear(text: String, _color: Color) -> void:
	_notes.append(text)


func _play(machines: Array[Node]) -> bool:
	var burner: Node
	for m in machines:
		var slots := [0, 3]
		match m.kind:
			"Blinker", "Delay":
				slots = range(m.turn_steps + 1)
				for i in slots.size():
					slots[i] = i % 4
			"Dispenser": slots = [1, 1, 1, 1, 3]
			"Sensor": slots = [0, 1, 2, 3, 0, 1, 2]
			"Pharos": slots = [2, 3, 2]
			"Piano": slots = [3]
			"Burner":
				slots = [0, 3, 0]
				burner = m
		for slot in slots:
			if not _click(m, slot, false):
				return false
	_clear_bag()
	return _click(burner, 0, true) and _click(burner, 0, true)


func _click(m: Node, slot: int, empty: bool) -> bool:
	_hero.inv.selected = slot
	_hero._edit_tick()
	var bag: Array = _hero.save_state()["inv"]
	# Самостоятельные нажатия E, не удержание в соседних физических кадрах.
	if m.kind == "Burner" or m.kind == "Siren":
		m._interact_frame = Engine.get_physics_frames() - 2
	elif m.kind == "Pharos":
		m._lamp_frame = Engine.get_physics_frames() - 2
	_notes = []
	var pos: int = _sfx._pos_next
	var local: int = _sfx._next
	var used: bool = _hero.edit_use(m.cell)
	var sounds: Array = []
	if _sfx._pos_next != pos:
		sounds.append(_sound(_sfx._pos_pool[pos]))
	if _sfx._next != local:
		sounds.append(_sound(_sfx._pool[local]))
	var hero: Dictionary = _hero.save_state()
	if _hero.inv.hand != null or hero["selected"] != slot or hero["inv"] != bag:
		printerr("Изменился рюкзак в ", m.kind, ", ячейка ", slot)
		return false
	if not used and m.kind != "Pharos":
		printerr("Не сработала пустая лапа в ", m.kind)
		return false
	_steps.append({"cell": m.cell, "kind": m.kind, "selected": slot, "empty": empty,
			"used": used, "state": m.save_state(), "inv": hero["inv"], "notes": _notes,
			"sounds": sounds, "plays": m.plays if m.kind == "Piano" else 0})
	return true


func _sound(voice: Node) -> Array:
	return [_sfx.sounds.find_key(voice.stream), voice.volume_db, voice.pitch_scale]
