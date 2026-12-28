extends "res://tools/play_reference.gd"
## Эталон ADR-037: карточка каждой вещи в «Находках» журнала. В каждом крае — свой котик: он уже что-то
## находил, читал чертежи, помогал жителям и варил зелья. О каждой вещи спрашиваем настоящую страницу
## журнала. В engine/target/finds.bin — файлы миров и строки карточек, а то же самое на Rust считает
## engine/examples/verify_finds.rs.
##
##     python3 -B tools/ci_tool.py res://tools/finds_reference.gd --quit-after 2

const FINDS_OUTPUT := "res://engine/target/finds.bin"
## Котиков в каждом крае.
const CATS := 3


func _run() -> void:
	_prepare()
	var journal: GDScript = load("res://scripts/ui/journal_panel.gd")
	var page: Control = journal.new()
	var ui: Node = root.get_node("UI")
	var notes: GDScript = load("res://scripts/core/item_notes.gd")
	var cases: Array = []
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	for i in biomes.size() * CATS:
		_rng.seed = 900 + i
		var file := _grow_up(SEEDS[i % SEEDS.size()], biomes[i % biomes.size()])
		if not _open(file):
			return
		ui.player = _hero
		var case := {"file": file, "book": _open_book(), "album": _open_album(), "solved": _open_tasks(i), "cards": []}
		for id: int in notes.collection():
			var lines: Array = page.find_lines(id).map(func(line: Array) -> Array: return [line[0], _tone(journal, line)])
			case["cards"].append([id, page._find_place(id), lines])
		cases.append(case)
	page.free()
	print("Карточки находок — %d котиков по %d вещей" % [cases.size(), notes.collection().size()])
	_finish(FINDS_OUTPUT, {"cats": cases})


## Птичий альбом этого котика: у первого он полон, у остальных какой придётся. Настоящий лежит в профиле.
func _open_album() -> int:
	var Album: GDScript = load("res://scripts/core/bird_album.gd")
	Album.forget()
	Album._load()
	Album._known = {}
	var lands: Array = Album.lands()
	var mask := 0
	for i in lands.size():
		if _hero.inv.seen_items.size() % 5 == 0 or _rng.randi_range(0, 1) == 0:
			Album._known[lands[i]] = true
			mask |= 1 << i
	return mask


## Какие задачки заводного котика уже решены: у второго котика все, у остальных какие придётся. Настоящие лежат
## в профиле. Ответ — маска, бит на задачку.
func _open_tasks(number: int) -> int:
	var Tasks: GDScript = load("res://scripts/core/clockwork_tasks.gd")
	Tasks.forget()
	Tasks._load()
	Tasks._known = {}
	var keys: Array = Tasks.keys()
	for key: String in keys:
		if number == 1 or _rng.randi_range(0, 1) == 0:
			Tasks._known[key] = true
	return Tasks.mask_of(Tasks._known.keys())


## О чём строка — номер `FindTone` ядра, а у полоски значков — 6. Цвет имени нигде больше не повторяется,
## поэтому он же и «собрано всё».
func _tone(journal: GDScript, line: Array) -> int:
	if line.size() > 3:
		return 6
	var colors: Array = [Color(0.92, 0.93, 0.95), Color(0.62, 0.65, 0.72), journal.C_HEAD, journal.C_HOWTO, Color(0.8, 0.84, 0.9),
			journal.C_GOLD]
	var tone := colors.find(line[1])
	return tone if tone >= 0 else 4   # чего нет в гербарии, подкрашено цветом луча


## Новый котик этого края и то, что он уже знает.
func _grow_up(seed_value: int, biome: String) -> PackedByteArray:
	_save._clear_world_nodes()
	_world.biome = biome
	_world.generate(seed_value)
	_game.voyage.reset()
	_game.voyage.home_seed = seed_value if biome == "meadow" else SEEDS[_rng.randi_range(0, 2)]
	_game.brew_state = _rng.randi_range(0, 3)
	_game.village = [[0, 0], [_rng.randi_range(0, 1), 0]]
	var share: float = [0.0, 0.4, 1.0][_rng.randi_range(0, 2)]
	_game.blueprints = PackedStringArray(Array(_game.blueprint_order()).filter(func(_name: String) -> bool:
		return _rng.randf() < share))
	for slot in _hero.inv.slots.size():
		_hero.inv.slots[slot] = ItemStack.new()
	share = [0.0, 0.1, 0.5, 0.9, 1.0][_rng.randi_range(0, 4)]
	_hero.inv.seen_items = {}
	for id in range(1, root.get_node("DB").item_defs.size()):
		if _rng.randf() < share:
			_hero.inv.seen_items[id] = true
	return _save.encode(_save.gather())
