extends SceneTree
## Вещи на земле для ядра на Rust (ADR-037): настоящие ItemEntity падают, лежат кучками и летят в лапы.
##
## В engine/target/drops.bin — карты и кадры: где герой, что выпало, что он выбросил, какие клетки
## поменялись, и отпечаток всех вещей и рюкзака после кадра. Раз в SNAPSHOT кадров вещи записаны
## целиком: по ним engine/examples/verify_drops.rs называет вещь, с которой началось расхождение.
## Герой не ходит, а летит сквозь клетки: походка сверена отдельно.

const OUTPUT := "res://engine/target/drops.bin"
const MAPS := 16
const TICKS := 1500
const SNAPSHOT := 50
const DT := 1.0 / 60.0
const POOL: Array[int] = [IDs.I.STONE, IDs.I.STONE, IDs.I.COAL, IDs.I.LOG, IDs.I.CLAY, IDs.I.SEED_APPLE]

var _world: Node
var _track: RefCounted   # engine/tools/track.gd
var _ops: GDScript
var _drop: GDScript
var _hero: Node2D
var _way := Vector2.ZERO
var _thrown_from := 0   # ячейка, из которой герой бросил вещь последней
var _rng := RandomNumberGenerator.new()
var _file: FileAccess
var _taken := 0
var _kept := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_world = root.get_node("World")
	_track = load("res://engine/tools/track.gd").new(_world, _rng)
	_ops = load("res://scripts/net/inv_ops.gd")
	_drop = load("res://scripts/entities/item_entity.gd")
	_world.blind = true
	_world.generate(31337)
	_world.machines.clear()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	_file = FileAccess.open(OUTPUT, FileAccess.WRITE)
	if _file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	for value: int in [MAPS, TICKS, SNAPSHOT]:
		_file.store_32(value)
	for map in MAPS:
		_rng.seed = 31337 + map
		_play(map)
	_file.close()
	print("Вещи на земле — %d карт по %d кадров: подобрано %d, осталось ждать %d" % [MAPS, TICKS, _taken, _kept])
	quit(0)


func _play(map: int) -> void:
	var tiles: PackedByteArray = _track.build(11)
	# Вода и лава двигают клетки сами, а здесь пол меняет только герой.
	for i in tiles.size():
		if tiles[i] == IDs.T.WATER or tiles[i] == IDs.T.LAVA:
			tiles[i] = IDs.T.AIR
	_world.tiles = tiles
	_world._init_fluid_from_tiles()
	_world._init_lava_from_tiles()
	_file.store_buffer(tiles)
	_hero = load("res://scripts/entities/player.gd").new()
	root.add_child(_hero)
	_hero.set_physics_process(false)
	_hero.add_to_group("player")   # по этой группе вещи находят героя
	root.get_node("Game").player = _hero
	_hero.global_position = _world.cell_to_world(_track.start())
	_hero.perks = Perks.B_MAGNET if map % 2 == 1 else 0
	# Рюкзак то просторный, то почти полный: лишнее остаётся ждать на земле.
	_hero.inv.set_open(18)
	for i in _hero.inv.slots.size():
		var full: bool = map % 4 >= 2 and i < 17
		_hero.inv.slots[i] = ItemStack.new(IDs.I.LOG if full else IDs.I.NONE, 99 if full else 0)
	_file.store_double(Perks.magnet_k(_hero.perks))
	_file.store_16(_hero.inv.hotbar_size)
	_file.store_16(_hero.inv.open)
	_file.store_buffer(_bag())
	for tick in TICKS:
		_walk()
		_dig()
		var fresh := _spawn(tick)
		_frame(fresh)
		if tick % SNAPSHOT == SNAPSHOT - 1:
			var data := _things()
			_file.store_32(data.size())
			_file.store_buffer(data)
	for thing: Node2D in _items():
		_kept += int(not thing.despawn)
		thing.free()
	_hero.free()


## Герой плавно летает над землёй, то ближе к вещам, то дальше.
func _walk() -> void:
	if _rng.randi_range(0, 50) == 0:
		var ground: float = _world.cell_to_world(_top(int(_hero.global_position.x / 16.0))).y - 30.0
		_way = Vector2(_rng.randf_range(-3.0, 3.5), clampf((ground - _hero.global_position.y) / 50.0, -3.0, 3.0))
		if _rng.randi_range(0, 2) == 0:
			_way = Vector2.ZERO
	_hero.global_position += _way
	_hero.global_position.x = clampf(_hero.global_position.x, 40.0, _world.W * 16.0 - 40.0)
	_hero.facing = 1 if _rng.randi_range(0, 1) == 0 else -1
	_vector(_hero.global_position)
	_file.store_8(int(_hero.facing > 0))


func _top(x: int) -> Vector2i:
	var at := Vector2i(clampi(x, 0, _world.W - 1), 20)
	while at.y < _world.H - 1 and not _world.is_solid_cell(at):
		at.y += 1
	return at


## Под вещами копают, а сами вещи застраивают и засыпают.
func _dig() -> void:
	var things := _items()
	if things.is_empty() or _rng.randi_range(0, 12) > 0:
		_file.store_8(0)
		return
	var cell: Vector2i = _world.world_to_cell(things[_rng.randi_range(0, things.size() - 1)].global_position)
	cell += [Vector2i.DOWN, Vector2i.DOWN, Vector2i.DOWN, Vector2i.ZERO, Vector2i.LEFT, Vector2i.RIGHT][_rng.randi_range(0, 5)]
	var id: int = IDs.T.AIR if _world.is_solid_cell(cell) else [IDs.T.STONE, IDs.T.RUBBER][_rng.randi_range(0, 1)]
	if not _world.in_bounds(cell.x, cell.y) or cell.y > _world.H - 3:
		_file.store_8(0)
		return
	_world.set_tile(cell.x, cell.y, id)
	_file.store_8(1)
	_file.store_16(cell.x)
	_file.store_16(cell.y)
	_file.store_8(id)


## Новые вещи этого кадра. Скорость и возраст задаём сами: случайный подброс — дело эффектов.
func _spawn(tick: int) -> Array[Node]:
	var before := _world.get_child_count()
	if tick % 7 == 0:
		var id: int = POOL[_rng.randi_range(0, POOL.size() - 1)]
		var at := _hero.global_position + Vector2(_rng.randf_range(-150.0, 150.0), _rng.randf_range(-90.0, 30.0))
		var thing: Node2D = _drop.drop(id, _rng.randi_range(1, 40), at, 77 if _rng.randi_range(0, 1) == 0 else 0)
		thing.vel = Vector2(_rng.randf_range(-240.0, 240.0), _rng.randf_range(-260.0, 200.0))
		# Часть вещей — старые: им скоро рассыпаться.
		if _rng.randi_range(0, 2) == 0:
			thing.age = _rng.randf_range(280.0, 299.0)
		if _rng.randi_range(0, 5) == 0:
			thing.keep()
	if _rng.randi_range(0, 40) == 0:
		_thrown_from = _rng.randi_range(0, 17)
		_ops.drop(_hero, _hero.inv.slots, _thrown_from, _rng.randi_range(1, 60))
	var fresh: Array[Node] = []
	for i in range(before, _world.get_child_count()):
		fresh.append(_world.get_child(i))
	return fresh


func _frame(fresh: Array[Node]) -> void:
	_file.store_8(fresh.size())
	for thing: Node2D in fresh:
		_file.store_16(thing.item_id)
		_file.store_16(thing.count)
		_file.store_64(thing.dna)
		_vector(thing.global_position)
		_vector(thing.vel)
		_file.store_double(thing.age)
		_file.store_double(thing.pickup_delay)
		_file.store_8(int(not thing.despawn) | int(thing.dropped_by != 0) << 1)
		_file.store_8(_thrown_from)
	for thing: Node2D in _items():
		thing._nap = 0   # дремота ждущих кучек берегла время GDScript, в ядре её нет
		thing._physics_process(DT)
	for thing: Node2D in _items(true):
		_taken += int(thing.magnet)
		thing.free()
	_file.store_16(_items().size())
	_file.store_32(hash(_things()))
	_file.store_32(hash(_bag()))


func _items(gone: bool = false) -> Array[Node]:
	return _world.get_children().filter(func(node: Node) -> bool:
		return node.get_script() == _drop and node.is_queued_for_deletion() == gone)


## Вещи по порядку: числа с плавающей точкой — битами, как лежат в игре.
func _things() -> PackedByteArray:
	var out := PackedByteArray()
	for thing: Node2D in _items():
		var row := PackedByteArray()
		row.resize(40)
		row.encode_u32(0, thing.item_id)
		row.encode_u32(4, thing.count)
		row.encode_float(8, thing.global_position.x)
		row.encode_float(12, thing.global_position.y)
		row.encode_float(16, thing.vel.x)
		row.encode_float(20, thing.vel.y)
		row.encode_double(24, thing.age)
		row.encode_u32(32, int(thing.grounded) | int(thing.magnet) << 1 | int(not thing.despawn) << 2 | int(thing.dropped_by != 0) << 3)
		row.encode_u32(36, thing.dna)
		out.append_array(row)
	return out


func _bag() -> PackedByteArray:
	var out := PackedInt32Array()
	for slot: ItemStack in _hero.inv.slots:
		out.append_array([slot.id, slot.count, slot.dna])
	return out.to_byte_array()


func _vector(value: Vector2) -> void:
	_file.store_float(value.x)
	_file.store_float(value.y)
