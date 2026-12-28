extends SceneTree
## Сбор с грядки и пресса в мастерской. Первая пара целиком помещается
## в рюкзак, вторая — частично, третья целиком выпадает в мир.

const OUTPUT := "res://engine/target/editor_output.bin"
const MACHINES := [
	{"kind": "SporeBed", "dir": 2, "tray": 1, "grow": 3.0, "made": 7},
	{"kind": "Press", "dir": 1, "out_buf": 4, "batch": 2, "queued": 0, "job": 2.0, "made": 4, "pushed": 12},
	{"kind": "SporeBed", "dir": 3, "tray": 4, "grow": 6.0, "made": 11},
	{"kind": "Press", "dir": 3, "out_buf": 8, "batch": 2, "queued": 1, "job": 3.5, "made": 5, "pushed": 12},
	{"kind": "SporeBed", "dir": 1, "tray": 3, "grow": 9.0, "made": 8},
	{"kind": "Press", "dir": 2, "out_buf": 4, "batch": 2, "queued": 1, "job": 7.5, "made": 3, "pushed": 8},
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
		var c := Vector2i(10 + 3 * i, 9)
		var row: Dictionary = MACHINES[i]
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
	var db := root.get_node("DB")
	for i in _hero.inv.slots.size():
		_hero.inv.slots[i] = ItemStack.new(IDs.I.STONE, db.item_max_stack(IDs.I.STONE))
	_hero.inv.slots[0] = ItemStack.new(IDs.I.SPORE_FIBER, db.item_max_stack(IDs.I.SPORE_FIBER) - 3)
	_hero.inv.slots[1] = ItemStack.new(IDs.I.PANEL, db.item_max_stack(IDs.I.PANEL) - 5)
	for id in _hero.inv.held_ids():
		_hero.inv.mark_seen(id)
	_hero.inv.selected = 0  # Пустому прессу волокно из выбранной ячейки не отдаём.
	_save = load("res://scripts/core/save.gd")
	_sfx = root.get_node("Sfx")
	_before = _save._item_nodes()
	var data := {"seed": world.world_seed, "save": _save.encode(_save.gather())}
	game.editing = true
	_hero.set_editing(true)
	game.connect("notification", _hear)
	var ok := _play(machines)
	game.disconnect("notification", _hear)
	game.editing = false
	game.player = null
	_hero.free()
	if not ok:
		printerr("Не удалось проверить выдачу продукции, шаг ", _steps.size())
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
	for m in machines:
		for attempt in 2:
			_hero._edit_tick()
			_notes = []
			var voice: int = _sfx._next
			var used: bool = _hero.edit_use(m.cell)
			var sounds: Array = []
			if voice != _sfx._next:
				var p: AudioStreamPlayer = _sfx._pool[voice]
				sounds.append([_sfx.sounds.find_key(p.stream), p.volume_db, p.pitch_scale])
			if used != (attempt == 0) or sounds.size() != int(used) or _hero.inv.hand != null:
				return false
			var hero: Dictionary = _hero.save_state()
			_steps.append({"cell": m.cell, "kind": m.kind, "selected": hero["selected"],
					"used": used, "state": m.save_state(), "inv": hero["inv"],
					"notes": _notes, "sounds": sounds, "drops": _drops()})
	return _drops().size() == 4


func _drops() -> Array:
	# Накопительно с начала проверки. До первого тика важна точка выдачи,
	# скорость случайного подброса в ItemEntity._ready не сравниваем.
	var out: Array = []
	for e: Node2D in _save._item_nodes():
		if not _before.has(e):
			out.append([e.item_id, e.count, e.global_position])
	return out
