extends ScenarioBase
## Шахты соседа (docs/adr/0009-living-universe.md, § 21; задача #908): порода под постом
## кончается — рядом открывается новая шахта.
##  * шахт пять: первая под постом, следующие — вплотную к ней, по очереди справа и слева; у
##    каждой колонки свой потолок — первый твёрдый блок от ряда над шахтой; колонки новых шахт
##    под лагерем закрыты, первая шахта — нет;
##  * камень под постом выкопан — сосед не ждёт и не просит: идёт в соседнюю шахту, говорит об
##    этом, хроника мира это помнит; во второй раз в ту же шахту идёт без объявления;
##  * порода кончилась посреди ходки — в следующую шахту он идёт отдельной ходкой, колонки под
##    лагерем обходит;
##  * сохранение помнит, до какой шахты он дошёл;
##  * чего он не копает, даже если другого камня нет: потолок колонки (дно ямы, выкопанной с
##    поверхности), пол под постройкой игрока и породу под лагерем — ждёт и просит камень;
##  * камень нашёлся в следующей шахте — копает дальше.

const FILE: String = "res://worlds/keeper_glade.json"
const SLOT: String = "keeper_mine_test"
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
	_layout()
	await _next_mine()
	await _mid_trip()
	await _saving()
	await _guards()
	_restore(plain_hash)
	clear_input()
	finish()


# ------------------------------------------------------------------ ГДЕ ШАХТЫ

func _layout() -> void:
	var at: Vector2i = _post.cell
	var r0: Rect2i = KeeperRules.mine_rect(at)
	var rects: Array = []
	for k in KeeperRules.MINES_MAX:
		rects.append(KeeperRules.mine_rect(at, k))
	var same: bool = true
	for r in rects:
		same = same and (r as Rect2i).position.y == r0.position.y and (r as Rect2i).size == r0.size
	ok("шахт пять: первая под постом, следующие — вплотную к ней, по очереди справа и слева; шестой нет",
			KeeperRules.MINES_MAX == 5 and rects[0] == r0 and r0.position == at + Vector2i(-KeeperRules.MINE_W / 2, 2)
			and r0.size.x == KeeperRules.MINE_W and same and (rects[1] as Rect2i).position.x == r0.end.x
			and (rects[2] as Rect2i).end.x == r0.position.x and (rects[3] as Rect2i).position.x == (rects[1] as Rect2i).end.x
			and (rects[4] as Rect2i).end.x == (rects[2] as Rect2i).position.x
			and KeeperRules.mine_rect(at, KeeperRules.MINES_MAX).size == Vector2i.ZERO
			and KeeperRules.mine_rect(at, -1).size == Vector2i.ZERO, str(rects))
	ok("чья клетка: под постом — первая шахта, дальше — по счёту, над шахтами и в стороне — ничья",
			KeeperRules.mine_of(at, r0.position) == 0 and KeeperRules.mine_of(at, (rects[3] as Rect2i).end - Vector2i.ONE) == 3
			and KeeperRules.mine_of(at, (rects[4] as Rect2i).position) == 4 and KeeperRules.mine_of(at, at) == -1
			and KeeperRules.mine_of(at, Vector2i((rects[3] as Rect2i).end.x, r0.position.y)) == -1)
	# Потолок: у каждой открытой колонки над первым рядом, который он копает, стоит твёрдый блок.
	var open_cols: int = 0
	var roofless: Array = []
	for k in KeeperRules.MINES_MAX:
		var r: Rect2i = rects[k]
		for x in range(r.position.x, r.end.x):
			var top: int = KeeperRules.mine_top(at, k, x)
			if top >= r.end.y:
				continue
			open_cols += 1
			if top < r.position.y or not DB.tile_solid(World.get_tile(x, top - 1)):
				roofless.append(Vector2i(x, top))
	var floor_ok: bool = true
	for x in range(r0.position.x, r0.end.x):
		if DB.tile_solid(World.get_tile(x, r0.position.y - 1)):
			floor_ok = floor_ok and KeeperRules.mine_top(at, 0, x) == r0.position.y
	ok("у каждой колонки шахты свой потолок — твёрдый блок над первым рядом, который он копает; под постом это пол",
			open_cols > KeeperRules.MINE_W and roofless.is_empty() and floor_ok
			and KeeperRules.mine_top(at, 0, r0.position.x - 1) == r0.end.y,
			"открытых колонок %d, без потолка %s" % [open_cols, str(roofless)])
	# Лагерь: новая шахта под ним закрыта, первая — нет (пост мог встать у самого лагеря).
	var camp_x: int = World.W / 2 + 22
	var near: Vector2i = Vector2i(camp_x, World._keeper_floor(camp_x))
	var left: Rect2i = KeeperRules.mine_rect(near, 2)
	var closed: bool = true
	for x in range(left.position.x, left.end.x):
		closed = closed and KeeperRules.mine_top(near, 2, x) == left.end.y
	ok("колонки новой шахты под лагерем закрыты, а первая шахта там копается",
			left.end.x <= World.W / 2 + 20 and closed and KeeperRules.mine_cell(near, IDs.I.STONE, {}).x >= World.W / 2 + 19
			and KeeperRules.mine_top(near, 0, near.x - 3) < left.end.y,
			"левая шахта %s, камень %s" % [str(left), str(KeeperRules.mine_cell(near, IDs.I.STONE, {}))])


# ------------------------------------------------------------------ ПОРОДА КОНЧИЛАСЬ

func _next_mine() -> void:
	var at: Vector2i = _post.cell
	var r1: Rect2i = KeeperRules.mine_rect(at, 1)
	var bp: Dictionary = _post.blueprint()
	var first: Vector2i = KeeperRules.mine_cell(at, IDs.I.STONE, bp)
	var wiped: int = _wipe(0)
	var next: Vector2i = KeeperRules.mine_cell(at, IDs.I.STONE, bp)
	ok("камень под постом выкопан весь — ближний теперь в соседней шахте, справа", wiped > 0
			and KeeperRules.mine_of(at, first) == 0 and KeeperRules.mine_of(at, next) == 1 and _post.mines == 1,
			"выкопано %d, был %s, стал %s" % [wiped, str(first), str(next)])
	_empty(IDs.I.STONE)
	var floor_a: Vector2i = _rect(0).position + Vector2i(4, 5)
	var dug0: int = _post.dug
	World.set_tile(floor_a.x, floor_a.y, IDs.T.AIR)
	var went: bool = await wait_until(_digging, 8.0)
	var said: String = _post.say_text
	var spot: Vector2i = at + _post.trip_cells
	ok("пол беседки пробит, камня нет ни в сундуке, ни под постом: сосед не ждёт и не просит — идёт в новую шахту и говорит об этом",
			went and r1.has_point(spot) and _post.mines == 2 and KeeperRules.phrases(WorldPack.keeper(), "mine").has(said)
			and _post.asks.is_empty() and _post.status_line().contains("копает в своей шахте"),
			"«%s», клетка %s, шахта %s, шахт %d" % [said, str(spot), str(r1), _post.mines])
	var rec: Dictionary = Chronicle.list[Chronicle.list.size() - 1] if not Chronicle.list.is_empty() else {}
	var told: String = Chronicle.body(rec, "Попрыгун")
	ok("хроника мира помнит новую шахту", _event(rec, "mine") == ["mine", "", "", 2]
			and told.contains("Порода в шахте соседа кончилась — открыта новая рядом, уже 2-я"), told)
	var fixed: bool = await wait_until(func() -> bool: return World.get_tile_v(floor_a) == IDs.T.STONE, 60.0)
	var home: bool = await wait_until(_calm, WAIT)
	ok("накопал в новой шахте и починил пол: выкопана одна клетка, земля над ней цела", fixed and home
			and _post.dug == dug0 + 1 and World.get_tile_v(spot) == IDs.T.AIR
			and DB.tile_solid(World.get_tile(spot.x, r1.position.y - 1)) and _chest_count(IDs.I.STONE) == 0,
			"выкопано %d, над шахтой %s" % [_post.dug - dug0, DB.tile_name(World.get_tile(spot.x, r1.position.y - 1))])
	# Во второй раз шахта уже открыта: обычное «пойду копать», в хронике записи не прибавилось.
	var floor_b: Vector2i = _rect(0).position + Vector2i(5, 5)
	World.set_tile(floor_b.x, floor_b.y, IDs.T.AIR)
	went = await wait_until(_digging, 8.0)
	said = _post.say_text
	spot = at + _post.trip_cells
	ok("во второй раз — в ту же шахту и без объявления", went and r1.has_point(spot) and _post.mines == 2
			and KeeperRules.phrases(WorldPack.keeper(), "dig").has(said), "«%s», клетка %s" % [said, str(spot)])
	fixed = await wait_until(func() -> bool: return World.get_tile_v(floor_b) == IDs.T.STONE, 60.0)
	home = await wait_until(_calm, WAIT)
	ok("пол снова цел", fixed and home and _post.dug == dug0 + 2, "выкопано %d" % (_post.dug - dug0))


func _mid_trip() -> void:
	var at: Vector2i = _post.cell
	var r2: Rect2i = KeeperRules.mine_rect(at, 2)
	var bp: Dictionary = _post.blueprint()
	# В правой шахте остался один камень, а пробиты два блока пола.
	var last: Vector2i = KeeperRules.mine_cell(at, IDs.I.STONE, bp)
	_wipe(1, [last])
	_empty(IDs.I.STONE)
	var holes: Array = [_rect(0).position + Vector2i(2, 5), _rect(0).position + Vector2i(6, 5)]
	var dug0: int = _post.dug
	var trips0: int = _post.trips
	for c in holes:
		World.set_tile((c as Vector2i).x, (c as Vector2i).y, IDs.T.AIR)
	var third: bool = await wait_until(func() -> bool: return _post.mines == 3, 60.0)
	var spot: Vector2i = at + _post.trip_cells
	ok("камень кончился посреди ходки: из правой шахты он принёс один, а в левую пошёл отдельной ходкой — мимо колонок под лагерем",
			third and KeeperRules.mine_of(at, last) == 1 and World.get_tile_v(last) == IDs.T.AIR and _post.dug == dug0 + 1
			and r2.has_point(spot) and spot.x >= World.W / 2 + 20 and _post.trips >= trips0 + 3
			and KeeperRules.phrases(WorldPack.keeper(), "mine").has(_post.say_text),
			"выкопано %d, ходок %d, клетка %s, «%s»" % [_post.dug - dug0, _post.trips - trips0, str(spot), _post.say_text])
	var fixed: bool = await wait_until(func() -> bool:
		return World.get_tile_v(holes[0]) == IDs.T.STONE and World.get_tile_v(holes[1]) == IDs.T.STONE, 90.0)
	var home: bool = await wait_until(_calm, WAIT)
	ok("оба блока пола на месте", fixed and home and _post.dug == dug0 + 2, "выкопано %d" % (_post.dug - dug0))


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func _saving() -> void:
	var rec: Dictionary = _post.save_state()
	ok("сохранение записано: в записи таблички — до какой шахты он дошёл", int(rec.get("mines", 0)) == 3
			and Save.save_game(SLOT), str(rec.get("mines")))
	_post.mines = 1
	ok("загрузка вернула мир", Save.load_game(SLOT))
	await wait(0.3)
	_post = World.keeper_post()
	ok("после загрузки он помнит свои шахты", _post != null and _post.mines == 3,
			"шахт %d" % (_post.mines if _post != null else -1))
	Save.remove(SLOT)


# ------------------------------------------------------------------ ЧЕГО ОН НЕ КОПАЕТ

func _guards() -> void:
	if _post == null:
		return
	var at: Vector2i = _post.cell
	var r1: Rect2i = KeeperRules.mine_rect(at, 1)
	var r2: Rect2i = KeeperRules.mine_rect(at, 2)
	var r3: Rect2i = KeeperRules.mine_rect(at, 3)
	# Яма с поверхности в третьей шахте: её каменное дно — потолок колонки.
	var pit_x: int = r3.position.x + 3
	for y in range(r3.position.y - 1, r3.position.y + 3):
		World.set_tile(pit_x, y, IDs.T.AIR)
	var roof: Vector2i = Vector2i(pit_x, r3.position.y + 3)
	World.set_tile(roof.x, roof.y, IDs.T.STONE)
	# Сундук игрока в комнатке посреди правой шахты: камень под ним — его пол.
	var room: Vector2i = r1.position + Vector2i(3, 2)
	World.set_tile(room.x, room.y, IDs.T.AIR)
	var own: Chest = put_machine("Chest", room, 0) as Chest
	var under: Vector2i = room + Vector2i(0, 1)
	World.set_tile(under.x, under.y, IDs.T.STONE)
	# Камень в колонке левой шахты, которая лежит под лагерем.
	var camp: Vector2i = Vector2i(World.W / 2 + 18, r2.position.y + 4)
	World.set_tile(camp.x, camp.y, IDs.T.STONE)
	var keep: Array = [roof, under, camp]
	for k in KeeperRules.MINES_MAX:
		_wipe(k, keep)
	var bp: Dictionary = _post.blueprint()
	ok("потолок колонки с ямой — её дно: копать он начал бы рядом ниже", own != null
			and KeeperRules.mine_top(at, 3, pit_x) == roof.y + 1 and KeeperRules.minable(roof, bp)
			and not KeeperRules.minable(under, bp) and KeeperRules.minable(camp, bp)
			and KeeperRules.mine_top(at, 2, camp.x) == r2.end.y,
			"потолок %d, дно ямы %d" % [KeeperRules.mine_top(at, 3, pit_x), roof.y])
	_empty(IDs.I.STONE)
	var hole: Vector2i = _rect(0).position + Vector2i(3, 5)
	var dug0: int = _post.dug
	World.set_tile(hole.x, hole.y, IDs.T.AIR)
	var waits: bool = await wait_until(func() -> bool: return _post.state == KeeperPost.St.WAIT, 8.0)
	await wait(6.0)
	var asks: Array = _post.asks
	ok("другого камня в шахтах нет, но потолок, пол под сундуком игрока и породу под лагерем он не копает: ждёт и просит камень",
			waits and _post.state == KeeperPost.St.WAIT and _post.dug == dug0 and World.get_tile_v(roof) == IDs.T.STONE
			and World.get_tile_v(under) == IDs.T.STONE and World.get_tile_v(camp) == IDs.T.STONE
			and KeeperRules.mine_cell(at, IDs.I.STONE, bp).x < 0 and asks.size() == 1 and int(asks[0][0]) == IDs.I.STONE
			and _post.logic_hint().contains("ждёт: %s" % DB.item_name(IDs.I.STONE)) and World.get_tile_v(hole) == IDs.T.AIR,
			"просит %s, «%s»" % [str(asks), _post.logic_hint()])
	# Камень нашёлся в третьей шахте, под целым потолком, — он идёт туда.
	var deep: Vector2i = r3.position + Vector2i(1, 6)
	World.set_tile(deep.x, deep.y, IDs.T.STONE)
	var went: bool = await wait_until(_digging, 8.0)
	var spot: Vector2i = at + _post.trip_cells
	var fixed: bool = await wait_until(func() -> bool: return World.get_tile_v(hole) == IDs.T.STONE, 60.0)
	var home: bool = await wait_until(_calm, WAIT)
	ok("камень нашёлся в следующей шахте — выкопал его и починил пол; больше он ничего не ждёт", went and spot == deep
			and fixed and home and _post.mines == 4 and _post.dug == dug0 + 1 and World.get_tile_v(deep) == IDs.T.AIR
			and _post.asks.is_empty() and World.get_tile_v(roof) == IDs.T.STONE and World.get_tile_v(under) == IDs.T.STONE,
			"шахт %d, клетка %s, выкопано %d" % [_post.mines, str(spot), _post.dug - dug0])
	remove_machine(room)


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


func _rect(i: int) -> Rect2i:
	return World.pack_structures[i]["rect"]


func _calm() -> bool:
	return _post.state == KeeperPost.St.HOME and KeeperRules.faults(_post.blueprint(), _post.cell, 1).is_empty()


func _digging() -> bool:
	return _post.job == KeeperPost.Job.DIG and _post.state != KeeperPost.St.HOME


## Выкопать из шахты номер k весь камень (как выкопал бы его сосед за много ходок), кроме
## клеток keep. Сколько клеток выкопано.
func _wipe(k: int, keep: Array = []) -> int:
	var rect: Rect2i = KeeperRules.mine_rect(_post.cell, k)
	var n: int = 0
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			if DB.tile_drop(World.get_tile(x, y)) == IDs.I.STONE and not keep.has(Vector2i(x, y)):
				World.set_tile(x, y, IDs.T.AIR)
				n += 1
	return n


## Убрать из сундука соседа весь предмет id.
func _empty(id: int) -> void:
	for s in _post.chest().slots:
		if not s.is_empty() and s.id == id:
			s.take(s.count)


func _chest_count(id: int) -> int:
	return int(KeeperPost.stock_of(_post.chest()).get(id, 0))


## Событие вида kind в записи хроники ([] — такого нет).
func _event(rec: Dictionary, kind: String) -> Array:
	for e in rec.get("ev", []):
		if String(e[0]) == kind:
			return e
	return []
