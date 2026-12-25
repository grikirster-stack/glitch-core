extends SceneTree
## Рюкзак и сундук для ядра на Rust (ADR-037): случайные партии настоящими Inventory и InvOps.
##
## Каждая строка engine/target/inventory.bin — одно действие, его ответ и все ячейки после него.
## engine/examples/verify_inventory.rs повторяет действия и сравнивает состояние после каждого.
## Рецепт тратит и кладёт вещи теми же строками, что InvOps.do_craft: сама она просит героя в мире.

const OUTPUT := "res://engine/target/inventory.bin"
const GAMES := 160
const MOVES := 90
## Стопки всех размеров, семечки с памятью и прокатное.
const POOL: Array[int] = [IDs.I.STONE, IDs.I.COAL, IDs.I.LOG, IDs.I.COPPER_INGOT, IDs.I.COPPER_ORE, IDs.I.GLASS,
		IDs.I.SEED_APPLE, IDs.I.SEED_SAKURA, IDs.I.APPLE, IDs.I.BURNER, IDs.I.PHAROS, IDs.I.ELYTRA, IDs.I.RENT_SLED]
const SEEDS: Array[int] = [IDs.I.SEED_APPLE, IDs.I.SEED_SAKURA]
const MEMORY: Array[int] = [0, 0, 7, -1234567890123]

var _rng := RandomNumberGenerator.new()
var _bag: Inventory
var _chest: Node2D
var _ops: GDScript
var _db: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_db = root.get_node("DB")
	_ops = load("res://scripts/net/inv_ops.gd")
	var chest_script: GDScript = load("res://scripts/machines/chest.gd")
	var rows := PackedStringArray()
	for game in GAMES:
		_rng.seed = 31337 + game
		_bag = Inventory.new(36, [6, 10][game % 2])
		_bag.set_open([18, 24, 36, 7][game % 4])
		_chest = chest_script.new()
		rows.append("new\t%d\t%d\t%s" % [_bag.hotbar_size, _chest.slots.size(), _state()])
		for move in MOVES:
			var asked := _move()
			rows.append("%s\t%s" % [asked, _state()])
		_chest.free()
	rows.append("end\t%d" % rows.size())
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_string("\n".join(rows) + "\n")
	file.close()
	print("Рюкзак и сундук — %d партий по %d действий" % [GAMES, MOVES])
	quit(0)


## Одно действие: «имя, аргументы через запятую, ответ игры».
func _move() -> String:
	var size := _bag.size
	var boxes := _chest.slots.size() as int
	var id: int = POOL[_rng.randi_range(0, POOL.size() - 1)]
	var n: int = [1, 2, 5, 17, 60, 250][_rng.randi_range(0, 5)]
	var dna: int = MEMORY[_rng.randi_range(0, 3)] if SEEDS.has(id) else 0
	# Номер за краем игра обязана пережить.
	var at := _rng.randi_range(0, size)
	var to := _rng.randi_range(0, size)
	var box := _rng.randi_range(0, boxes)
	match _rng.randi_range(0, 15):
		0, 1, 2:
			return _said("add", [id, n, dna], _bag.add(id, n, dna))
		3:
			return _said("remove", [id, n], int(_bag.remove_id(id, n)))
		4:
			return _said("take", [at, n], _bag.remove_at(at, n))
		5:
			_bag.swap(at, to)
			return _said("swap", [at, to], 0)
		6, 7, 8:
			var from := _rng.randi_range(0, 1)
			var into := _rng.randi_range(0, 1)
			var i := at if from == 0 else box
			var k := to if into == 0 else _rng.randi_range(0, boxes)
			var swapped := _rng.randi_range(0, 1)
			return _said("move", [from, i, into, k, n, swapped],
					_ops.xfer(_slots(from), i, _slots(into), k, n, swapped == 1))
		9:
			return _said("get", [box], _ops.quick_from_chest(_bag, _chest, box)["n"])
		10:
			return _said("put", [at], _ops.quick_from_inv(_bag, _chest, at)["n"])
		11:
			return _said("quick", [at], _ops.quick_from_inv(_bag, null, at)["n"])
		12:
			return _said("get_all", [], _ops.take_all(_bag, _chest)["n"]) if _rng.randi_range(0, 1) == 0 \
					else _said("put_all", [], _ops.put_all(_bag, _chest)["n"])
		13:
			return _said("crop", [id, n], Inventory.stack_into(_chest.slots, id, n, 0, -1, 0, true))
		14:
			return _craft()
	if _rng.randi_range(0, 1) == 0:
		var open: int = [0, 12, 18, 24, 30, 36, 50][_rng.randi_range(0, 6)]
		_bag.set_open(open)
		return _said("open", [open], _bag.open)
	var bar := _rng.randi_range(0, 12)
	_bag.selected = _rng.randi_range(0, _bag.hotbar_size - 1)
	var picked := _bag.selected
	var spilled := PackedStringArray()
	for stack: ItemStack in _bag.set_hotbar_size(bar):
		spilled.append("%d*%d*%d" % [stack.id, stack.count, stack.dna])
	return _said("hotbar", [picked, bar], " ".join(spilled))


## Чаще — то, на что в рюкзаке хватает вещей, иногда — что попадётся.
func _craft() -> String:
	var ready: Array = range(_db.recipes.size()).filter(_enough)
	var index := _rng.randi_range(0, _db.recipes.size() - 1)
	if not ready.is_empty() and _rng.randi_range(0, 3) > 0:
		index = ready[_rng.randi_range(0, ready.size() - 1)]
	if not _enough(index):
		return _said("craft", [index], "missing")
	var recipe: Dictionary = _db.recipes[index]
	for id: int in recipe["in"]:
		_bag.remove_id(id, int(recipe["in"][id]))
	return _said("craft", [index], _bag.add(int(recipe["out"]), int(recipe["amount"])))


func _enough(index: int) -> bool:
	var needs: Dictionary = _db.recipes[index]["in"]
	return needs.keys().all(func(id: int) -> bool: return _bag.count_of(id) >= int(needs[id]))


func _slots(box: int) -> Array:
	return _bag.slots if box == 0 else _chest.slots


func _said(what: String, arguments: Array, reply: Variant) -> String:
	return "%s\t%s\t%s" % [what, ",".join(arguments.map(str)), str(reply)]


func _state() -> String:
	var seen := _bag.seen_items.keys()
	seen.sort()
	return "%d %d %d %d\t%s\t%s\t%s" % [_bag.hotbar_size, _bag.open, _bag.selected, int(_bag.is_full()),
			",".join(seen.map(str)), _cells(_bag.slots), _cells(_chest.slots)]


func _cells(slots: Array) -> String:
	var out := PackedStringArray()
	for i in slots.size():
		var s: ItemStack = slots[i]
		if s.id != IDs.I.NONE or s.count != 0:
			out.append("%d:%d*%d*%d*%d" % [i, s.id, s.count, s.dna, s.garden_crop])
	return " ".join(out)
