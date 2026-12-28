extends SceneTree
## Сбор с одного ростка в обычной игре. Между нажатиями мир не тикает:
## уже выпавшие вещи не успевают вернуться в рюкзак.

const OUTPUT := "res://engine/target/light_harvest.bin"
const CELL := Vector2i(20, 9)

var _hero: Node2D
var _bud: Node
var _save: GDScript
var _herbarium: GDScript
var _notes: Array = []
var _steps: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	TranslationServer.set_locale("ru")
	var game := root.get_node("Game")
	game.scenario_mode = true
	game.creative = false
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	var world := root.get_node("World")
	world.blind = true
	world.biome = "meadow"
	world.generate(31337)
	world.set_tile(CELL.x, CELL.y + 1, IDs.T.GRASS)
	var base := load("res://scripts/machines/machine_base.gd")
	if not base.place_machine("LightBud", CELL):
		printerr("Не удалось поставить росток света")
		quit(1)
		return
	_bud = world.machines[CELL]
	_save = load("res://scripts/core/save.gd")
	_herbarium = load("res://scripts/core/herbarium.gd")
	_hero = load("res://scripts/entities/player.gd").new()
	scene.add_child(_hero)
	_hero.set_physics_process(false)
	_hero.global_position = world.cell_to_world(CELL + Vector2i.LEFT)
	game.player = _hero
	_hero.inv.set_open(_hero.inv.size)
	_hero.inv.selected = 0
	for i in _hero.inv.size:
		_hero.inv.slots[i] = ItemStack.new()
	_hero.inv.seen_items.clear()
	game.connect("notification", _hear)
	var ok := _play()
	game.disconnect("notification", _hear)
	game.player = null
	_hero.free()
	if not ok:
		printerr("Не удалось проверить сбор лепестков после шага ", _steps.size())
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes({"steps": _steps}))
	ok = file.get_error() == OK
	file.close()
	quit(0 if ok else 1)


func _play() -> bool:
	# Три красных, затем шесть в двух стопках. При третьем сборе нитка уже вшита.
	if not _pick(1):
		return false
	_hero.inv.slots[0] = ItemStack.new(IDs.I.PETAL_R, 2)
	_hero.inv.slots[1] = ItemStack.new(IDs.I.PETAL_R, 1)
	if not _pick(1) or not _pick(1, 1):
		return false
	for color in range(2, 8):
		if not _pick(color):
			return false

	# Когда все три радужных упали, восьмого цветка в гербарии ещё нет.
	var db := root.get_node("DB")
	for i in _hero.inv.size:
		_hero.inv.slots[i] = ItemStack.new(IDs.I.STONE, db.item_max_stack(IDs.I.STONE))
	_hero.inv.mark_seen(IDs.I.STONE)
	if _seen() != 127 or not _pick(8) or _seen() != 127:
		return false
	# Одно место: лепестки войдут, подарок за гербарий упадёт. Затем 6/9, 9/9 и с ниткой.
	_hero.inv.slots[0] = ItemStack.new()
	for threads in [0, 0, 0, 128]:
		if not _pick(8, threads) or _seen() != 255:
			return false
	# Из трёх красных поместится только один.
	_hero.inv.slots[0] = ItemStack.new(IDs.I.PETAL_R, db.item_max_stack(IDs.I.PETAL_R) - 1)
	return _pick(1)


func _seen() -> int:
	var mask := 0
	for color in range(1, 9):
		if _hero.inv.has_seen(_herbarium.petal(color)):
			mask |= 1 << (color - 1)
	return mask


func _hear(text: String, _color: Color) -> void:
	_notes.append(text)


func _pick(color: int, threads: int = 0) -> bool:
	_bud.load_state({"grow": 1.0, "bloom": color, "seen": true})
	_hero.threads = threads
	var before: Array = _hero.save_state()["inv"]
	var seen := _seen()
	var lying: Array = _save._item_nodes()
	_notes = []
	_bud.interact(_hero)
	if _notes.is_empty() or _bud.bloom != 0:
		return false
	var drops: Array = []
	for e: Node2D in _save._item_nodes():
		if not lying.has(e):
			drops.append([e.item_id, e.count])
	_steps.append({"color": color, "threads": threads, "before": before, "seen": seen,
			"after": _hero.save_state()["inv"], "notes": _notes.duplicate(), "drops": drops})
	return true
