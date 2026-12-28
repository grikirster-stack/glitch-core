extends SceneTree
## «Рука» мастерской. По два нажатия у каждой постройки без тиков мира.
## У последней бочки — третье нажатие, когда пустых вёдер уже нет.

const OUTPUT := "res://engine/target/editor_interact.bin"
const MACHINES := [
	{"kind": "Goal", "dir": 1, "score": 17},
	{"kind": "Hoop", "dir": 1, "score": Balance.HOOP_MAX},
	{"kind": "FlowerLamp"},
	{"kind": "FlowerLamp", "petal": 8},
	{"kind": "Barrel", "water": 0.0},
	{"kind": "LightBud", "grow": 0.375, "share": [0.0, 0.375]},
	{"kind": "LightBud", "grow": 1.0, "bloom": BeamColors.B, "share": [0.0, 0.0, 0.0, 0.0, 1.0]},
	{"kind": "LightBud", "grow": 1.0, "bloom": BeamColors.R, "share": [0.0, 1.0], "harvests": 2, "seen": true},
	{"kind": "LightBud", "grow": 1.0, "bloom": 8, "share": [0.0, 0.25, 0.25, 0.0, 0.5]},
	{"kind": "Barrel", "water": 1.5},
	{"kind": "Barrel", "water": 3.25},
]

var _hero: Node2D
var _save: GDScript
var _sfx: Node
var _before: Array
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
	var base := load("res://scripts/machines/machine_base.gd")
	var machines: Array[Node] = []
	for i in MACHINES.size():
		var c := Vector2i(10 + 5 * i, 9)
		var row: Dictionary = MACHINES[i]
		if row["kind"] == "LightBud":
			world.set_tile(c.x, c.y + 1, IDs.T.DIRT)
		if not base.place_machine(row["kind"], c):
			printerr("Не удалось поставить ", row["kind"], " в ", c)
			quit(1)
			return
		var m: Node = world.machines[c]
		m.load_state(row)
		machines.append(m)
	_hero = load("res://scripts/entities/player.gd").new()
	scene.add_child(_hero)
	_hero.set_physics_process(false)
	_hero.global_position = world.spawn_point
	game.player = _hero
	_pack()
	_save = load("res://scripts/core/save.gd")
	_sfx = root.get_node("Sfx")
	_before = _save._item_nodes()
	var data := {"seed": world.world_seed, "threads": _hero.threads, "save": _save.encode(_save.gather())}
	game.editing = true
	_hero.set_editing(true)
	var camera := Camera2D.new()
	scene.add_child(camera)
	camera.global_position = world.cell_to_world(Vector2i(35, 9))
	camera.make_current()
	camera.force_update_scroll()
	game.connect("notification", _hear)
	var ok := _play(machines)
	game.disconnect("notification", _hear)
	game.editing = false
	game.player = null
	_hero.free()
	if not ok:
		printerr("Не удалось проверить действие, шаг ", _steps.size())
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


func _pack() -> void:
	# Новость гербария и подсказка о нитке остаются, общую строку «Находок» пропускаем.
	_hero.quiet_finds = true
	_hero.threads = 1  # Красная нитка уже вшита, вторая подсказка о ней не нужна.
	var db := root.get_node("DB")
	for i in _hero.inv.slots.size():
		_hero.inv.slots[i] = ItemStack.new(IDs.I.STONE, db.item_max_stack(IDs.I.STONE))
	# Синие лепестки займут последнюю ячейку, красный войдёт один, радужные упадут.
	_hero.inv.slots[0] = ItemStack.new(IDs.I.PETAL_R, db.item_max_stack(IDs.I.PETAL_R) - 1)
	_hero.inv.slots[1] = ItemStack.new(IDs.I.BUCKET, 3)
	_hero.inv.slots[2] = ItemStack.new(IDs.I.BUCKET_WATER, db.item_max_stack(IDs.I.BUCKET_WATER) - 1)
	_hero.inv.slots[3] = ItemStack.new()
	for id in _hero.inv.held_ids():
		_hero.inv.mark_seen(id)
	_hero.inv.selected = 0


func _hear(text: String, _color: Color) -> void:
	_notes.append(text)


func _play(machines: Array[Node]) -> bool:
	for m in machines:
		var before: Dictionary = m.save_state()
		var bag: Array = _hero.save_state()["inv"]
		for _attempt in (3 if m == machines.back() else 2):
			_hero._edit_tick()
			if m.kind == "FlowerLamp":
				# Два отдельных нажатия, не удержание. В слоте выбран красный лепесток.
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
			var state: Dictionary = m.save_state()
			if not used or _hero.inv.hand != null or hero["selected"] != 0 or _notes.is_empty() or sounds.is_empty():
				return false
			if m.kind == "FlowerLamp" and (state != before or hero["inv"] != bag):
				return false
			_steps.append({"cell": m.cell, "kind": m.kind, "selected": hero["selected"],
					"used": used, "state": state, "inv": hero["inv"],
					"notes": _notes, "sounds": sounds, "drops": _drops()})
	# Первое ведро воды вошло в стопку, второе упало, третье заняло ячейку пустых вёдер.
	return _drops().size() == 3 and _hero.inv.count_of(IDs.I.BUCKET) == 0


func _sound(voice: Node) -> Array:
	return [_sfx.sounds.find_key(voice.stream), voice.volume_db, voice.pitch_scale]


func _drops() -> Array:
	var out: Array = []
	for e: Node2D in _save._item_nodes():
		if not _before.has(e):
			out.append([e.item_id, e.count, e.global_position])
	return out
