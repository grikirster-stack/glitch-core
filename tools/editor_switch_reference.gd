extends SceneTree
## «Рука» мастерской. Предмет выбран в рюкзаке, но Player.edit_use
## даёт постройке пустую лапу. Между нажатиями мир и лучи не тикают.

const OUTPUT := "res://engine/target/editor_switch.bin"
const MACHINES := [
	{"kind": "Accumulator", "dir": 3, "stored": 37.5, "color": 5, "mode": 0},
	{"kind": "Accumulator", "dir": 1, "mode": 1},
	{"kind": "Mirror", "dir": 7, "hp": 1.0},
	{"kind": "Shutter", "dir": 1, "mode": 1},
	{"kind": "Latch", "on": true, "color": 6, "out_dir": 5},
	{"kind": "Ember", "dir": 2, "color": 4, "coal": 2, "burn_left": 17.25},
	{"kind": "ColorGlass", "filter": 3},
	{"kind": "Counter", "dir": 0, "value": 9},
	{"kind": "Counter", "dir": 1, "value": 1},
	{"kind": "Counter", "dir": 2, "value": 7},
	{"kind": "Counter", "dir": 3, "value": 15},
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
	var machines: Array[Node] = []
	var base := load("res://scripts/machines/machine_base.gd")
	for i in MACHINES.size():
		var c := Vector2i(10 + 2 * i, 9)
		var row: Dictionary = MACHINES[i]
		if not base.place_machine(row["kind"], c):
			printerr("Не удалось поставить ", row["kind"], " в ", c)
			quit(1)
			return
		var m: Node = world.machines[c]
		m.load_state(row)
		# У двоичного счётчика перед сохранением ещё горит перенос.
		if m.kind == "Counter" and m.dir == 1:
			m.count_one(6, 5, 0)
		machines.append(m)
	_hero = load("res://scripts/entities/player.gd").new()
	scene.add_child(_hero)
	_hero.set_physics_process(false)
	_hero.global_position = world.spawn_point
	game.player = _hero
	for i in _hero.inv.slots.size():
		_hero.inv.slots[i] = ItemStack.new()
	_hero.inv.slots[0] = ItemStack.new(IDs.I.COAL, 4)
	_hero.inv.slots[1] = ItemStack.new(IDs.I.STONE, 3)
	_hero.inv.slots[2] = ItemStack.new(IDs.I.SCRAP, 2)
	var save: GDScript = load("res://scripts/core/save.gd")
	var data := {"seed": world.world_seed, "save": save.encode(save.gather())}
	game.editing = true
	_hero.set_editing(true)
	# Камера над постройками, чтобы Sfx слышал щелчок и вдали от героя.
	_sfx = root.get_node("Sfx")
	var camera := Camera2D.new()
	scene.add_child(camera)
	camera.global_position = world.cell_to_world(Vector2i(20, 9))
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


func _hear(text: String, _color: Color) -> void:
	_notes.append(text)


func _play(machines: Array[Node]) -> bool:
	var bag: Array = _hero.save_state()["inv"]
	for m in machines:
		# Полный круг цветов с возвратом к исходному и ещё один щелчок.
		var count := 7 if m.kind == "ColorGlass" else 4
		for i in count:
			var slot: int = i % 4
			_hero.inv.selected = slot
			_hero._edit_tick()
			if m.kind == "Accumulator":
				# Отдельные нажатия, а не удержание E в соседних физических кадрах.
				m._interact_frame = Engine.get_physics_frames() - 2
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
			if not used or _hero.inv.hand != null or hero["selected"] != slot or hero["inv"] != bag:
				printerr("Не сработала пустая лапа в ", m.kind, ", ячейка ", slot)
				return false
			if sounds.size() != 2:
				printerr("Не услышали переключатель и ответ героя в ", m.kind)
				return false
			_steps.append({"cell": m.cell, "kind": m.kind, "selected": slot, "used": used,
					"state": m.save_state(), "inv": hero["inv"], "notes": _notes, "sounds": sounds,
					"emitting": m.kind == "Accumulator" and m.emitting(),
					"carry": m.kind == "Counter" and m.carry})
	return true


func _sound(voice: Node) -> Array:
	return [_sfx.sounds.find_key(voice.stream), voice.volume_db, voice.pitch_scale]
