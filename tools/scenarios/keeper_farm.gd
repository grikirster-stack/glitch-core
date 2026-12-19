extends ScenarioBase
## Ничья ферма для соседа (ADR-018 § 3.5; решение владельца 19.12.2026, эпик #1516, пункт Ф4):
## соседу мира не хватает блоков — он берёт их из сундука фермы, которая по сроку стала общей,
## раньше, чем ждать игроков. До перехода хозяйства в общее он его не трогает.
##  * камня нет ни в его сундуке, ни в шахтах; сундук хозяина, у которого срок не вышел (хозяина
##    нет в мире), и тайник без хозяина стоят рядом с камнем — он их не трогает: ждёт и просит камень;
##  * ферма стала общей (NetLapse.release) — идёт к её сундуку, говорит об этом, берёт столько,
##    сколько не хватает, несёт домой и чинит; больше ничего не просит; сам сундук стоит на месте,
##    тайник цел;
##  * в карточке мира — «берёт блоки из ничьего сундука»; в записи сети занятие TAKE, а прежняя
##    сборка, которая читает два бита, видит в нём починку.

const FILE: String = "res://worlds/keeper_glade.json"
## uid хозяина фермы: в мире его нет.
const OWNER: int = 424242
const STONES: int = 10
const WAIT: float = 25.0

var _seed0: int = 0
var _post: KeeperPost = null


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	var plain_hash: int = hash(World.tiles)
	var src: String = FileAccess.get_file_as_string(FILE)
	ok("файл мира с соседом применён", WorldPack.apply_text(src) == "" and WorldPack.has_keeper())
	_make()
	await wait(0.4)
	_post = World.keeper_post()
	if _post == null or _post.chest() == null:
		ok("табличка соседа и его сундук стоят", false)
		_restore(plain_hash)
		finish()
		return
	var forced0: bool = NetLapse.forced
	NetLapse.reset()
	NetLapse.forced = true
	await _farm()
	NetLapse.forced = forced0
	NetLapse.reset()
	_restore(plain_hash)
	clear_input()
	finish()


func _farm() -> void:
	var at: Vector2i = _post.cell
	for k in KeeperRules.MINES_MAX:
		_wipe(k)
	_empty(IDs.I.STONE)
	# Ферма хозяина и тайник без хозяина — справа от построек соседа, на траве.
	var x0: int = (World.pack_structures[0]["rect"] as Rect2i).end.x + 6
	var farm: Chest = _chest_at(x0)
	var cache: Chest = _chest_at(x0 + 4)
	if farm == null or cache == null:
		ok("сундук фермы и тайник поставлены", false)
		return
	farm.owner_uid = OWNER
	farm.receive_item(IDs.I.STONE, STONES)
	cache.receive_item(IDs.I.STONE, STONES)
	NetLapse.touch(OWNER)   # хозяина видели только что: срок не вышел
	var hole: Vector2i = (World.pack_structures[0]["rect"] as Rect2i).position + Vector2i(3, 5)
	World.set_tile(hole.x, hole.y, IDs.T.AIR)
	var waits: bool = await wait_until(func() -> bool: return _post.state == KeeperPost.St.WAIT, 8.0)
	await wait(6.0)
	var asks: Array = _post.asks
	ok("камня нет нигде, а сундук хозяина со сроком и тайник без хозяина он не трогает: ждёт и просит камень",
			waits and _post.state == KeeperPost.St.WAIT and _post.taken == 0 and _count(farm) == STONES
			and _count(cache) == STONES and asks.size() == 1 and int(asks[0][0]) == IDs.I.STONE
			and World.get_tile_v(hole) == IDs.T.AIR and _post.free_chest_for(IDs.I.STONE) == null,
			"просит %s, взято %d" % [str(asks), _post.taken])
	# Срок вышел: хозяйство стало общим.
	var freed: int = NetLapse.release(OWNER)
	ok("ферма стала общей: сундук ничей, но стоит на месте", freed >= 1 and farm.owner_uid < 0 and NetLapse.is_free(farm)
			and not NetLapse.is_free(cache) and _post.free_chest_for(IDs.I.STONE) == farm, "освобождено %d" % freed)
	var went: bool = await wait_until(func() -> bool:
		return _post.job == KeeperPost.Job.TAKE and _post.state != KeeperPost.St.HOME, 8.0)
	var spot: Vector2i = at + _post.trip_cells
	var said: String = _post.say_text
	var case: int = _post.say_case
	var line: String = _post.now_line()
	var net: PackedByteArray = _post.net_state()
	var fixed: bool = await wait_until(func() -> bool: return World.get_tile_v(hole) == IDs.T.STONE, 60.0)
	var home: bool = await wait_until(_calm, WAIT)
	ok("пошёл к ничьему сундуку и сказал об этом", went and spot == farm.cell
			and case == WorldPack.KEEPER_CASES.find("farm") and said != "",
			"ходка к %s, сундук %s, «%s»" % [str(spot), str(farm.cell), said])
	ok("взял сколько не хватало и починил; больше ничего не просит, тайник цел, сундук фермы на месте",
			fixed and home and _post.taken >= 1 and _count(farm) == STONES - _post.taken and _count(cache) == STONES
			and _post.asks.is_empty() and World.machines.get(farm.cell) == farm,
			"взято %d, в сундуке фермы %d, в тайнике %d" % [_post.taken, _count(farm), _count(cache)])
	ok("в карточке мира — «берёт блоки из ничьего сундука»", line == Tr.s("берёт блоки из ничьего сундука"), line)
	var o: int = MachineBase.NET_BASE_BYTES
	var twin: KeeperPost = MachineBase.create("KeeperPost") as KeeperPost
	var used: int = twin.apply_net_state(net) if twin != null else -1
	ok("в записи сети — занятие TAKE; прежняя сборка читает два бита и видит в нём починку",
			used > 0 and twin.job == KeeperPost.Job.TAKE and ((int(net[o]) >> 3) & 3) == KeeperPost.Job.FIX,
			"занятие %d" % (twin.job if twin != null else -1))
	if twin != null:
		twin.free()
	remove_machine(farm.cell)
	remove_machine(cache.cell)


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _make() -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.biome = WorldPack.biome() if WorldPack.active() else Biomes.MEADOW
	World.generate(pack_seed(_seed0))
	Game.reset_run()
	Threat.reset()
	Game.tasks_total = World.terminals.size()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO


func _restore(plain_hash: int) -> void:
	WorldPack.clear()
	_make()
	ok("файл мира снят — обычный мир без соседа", not WorldPack.active() and hash(World.tiles) == plain_hash
			and World.keeper_post() == null)


## Сундук на траве в столбце x.
func _chest_at(x: int) -> Chest:
	var c: Vector2i = Vector2i(x, int(World.surface[x]) - 1)
	return put_machine("Chest", c, 0) as Chest


func _count(box: Chest) -> int:
	return int(KeeperPost.stock_of(box).get(IDs.I.STONE, 0))


func _calm() -> bool:
	return _post.state == KeeperPost.St.HOME and KeeperRules.faults(_post.blueprint(), _post.cell, 1).is_empty()


## Выкопать из шахты номер k весь камень (как выкопал бы его сосед за много ходок).
func _wipe(k: int) -> void:
	var rect: Rect2i = KeeperRules.mine_rect(_post.cell, k)
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			if DB.tile_drop(World.get_tile(x, y)) == IDs.I.STONE:
				World.set_tile(x, y, IDs.T.AIR)


## Убрать из сундука соседа весь предмет id.
func _empty(id: int) -> void:
	for s in _post.chest().slots:
		if not s.is_empty() and s.id == id:
			s.take(s.count)
