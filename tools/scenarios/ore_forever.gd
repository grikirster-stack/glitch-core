extends ScenarioBase
## Долгая игра: руда не кончается (ADR-005 § 6.4; запрос «чтобы ресурс сам появлялся на
## карте, а игра не кончалась от того, что всё собрали»).
##  * скорость отрастания растёт с нехваткой (World.regrow_want), но не быстрее её самой;
##  * разведанная порода зарастает, когда герои далеко; рядом с героем — нет; туман — всегда;
##  * жилу выкопали целиком — в глубине закладываются новые, на своей глубине, и растут;
##  * половину угля выкопали — двенадцать рассветов возвращают больше, чем давала ровная
##    скорость в 1 % за рассвет.


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.2)
	_rate()
	_abandoned()
	_new_veins()
	_recovery()
	finish()


func _rate() -> void:
	var floor_n: int = ceili(Balance.ORE_REGROW_RATE * 1000.0)
	ok("руды хватает — расти нечему", World.regrow_want(1000, 1000) == 0)
	ok("малая нехватка — возвращается вся, не больше", World.regrow_want(1000, 995) == 5)
	ok("наименьшая скорость — %d %% переписи за рассвет" % roundi(Balance.ORE_REGROW_RATE * 100.0),
			World.regrow_want(1000, 900) == floor_n, str(World.regrow_want(1000, 900)))
	var half: int = World.regrow_want(1000, 500)
	var empty: int = World.regrow_want(1000, 0)
	ok("чем больше выкопано, тем быстрее растёт", half == ceili(Balance.ORE_REGROW_DEFICIT * 500.0)
			and half > floor_n and empty > half, "половина — %d, пусто — %d за рассвет" % [half, empty])


## Разведанная порода у жилы: рядом с героем не растёт, вдали от героев — растёт.
func _abandoned() -> void:
	var spot: Vector2i = _stone_by_ore(IDs.T.COAL_ORE)
	ok("нашёлся камень у угольной жилы", spot.x >= 0, str(spot))
	if spot.x < 0:
		return
	var idx: int = spot.y * World.W + spot.x
	var near: Array[Vector2i] = [spot + Vector2i(6, 0)]
	var far: Array[Vector2i] = [spot + Vector2i(Balance.ORE_REGROW_HERO_GAP + 5, 0)]
	ok("в тумане руда растёт и рядом с героем", _in_pool(spot, near), "туман %d" % World.explored[idx])
	World.reveal_around(spot, 3)
	ok("место разведано", World.explored[idx] != 0)
	ok("в разведанном месте рядом с героем руда не растёт", not _in_pool(spot, near))
	ok("герои дальше %d клеток — заброшенное место зарастает" % Balance.ORE_REGROW_HERO_GAP, _in_pool(spot, far))
	var heroes: Array[Vector2i] = World._regrow_heroes()
	ok("рассвет знает, где герой", heroes.size() == 1 and heroes[0] == World.world_to_cell(player.global_position))


## Жилу выкопали целиком: новые закладываются в глубине и растут дальше сами.
func _new_veins() -> void:
	var tid: int = IDs.T.CRYSTAL_ORE
	for i in World.tiles.size():
		if World.tiles[i] == tid:
			World.tiles[i] = IDs.T.STONE
	ok("кристаллов в мире не осталось", World.ore_count(tid) == 0)
	var added: Dictionary = World.regrow_ores(1)
	var cells: Array[Vector2i] = _cells_of(tid)
	var deep: bool = true
	for c in cells:
		var top: int = World.surface[c.x]
		if float(c.y - top) / float(World.H - top) < float(World.REGROW_DEPTH[tid]) - 0.01 \
				or c.y - top <= Balance.ORE_REGROW_MIN_DEPTH:
			deep = false
	ok("рассвет заложил новые жилы: %d клеток" % Balance.ORE_REGROW_SEEDS, int(added.get(tid, 0)) == Balance.ORE_REGROW_SEEDS
			and cells.size() == Balance.ORE_REGROW_SEEDS, "добавлено %d" % int(added.get(tid, 0)))
	ok("на глубине кристаллов, не мельче", deep, str(cells))
	World.regrow_ores(2)
	World.regrow_ores(3)
	ok("новые жилы растут дальше", World.ore_count(tid) > Balance.ORE_REGROW_SEEDS * 2,
			"кристаллов %d" % World.ore_count(tid))


## Половину угля выкопали: мир возвращает его быстрее прежних 1 % за рассвет.
func _recovery() -> void:
	var tid: int = IDs.T.COAL_ORE
	var initial: int = int(World.ore_initial.get(str(tid), 0))
	var k: int = 0
	for i in World.tiles.size():
		if World.tiles[i] == tid:
			k += 1
			if k % 2 == 0:
				World.tiles[i] = IDs.T.STONE
	var low: int = World.ore_count(tid)
	var dawns: int = 12
	var t0: int = Time.get_ticks_msec()
	for d in range(10, 10 + dawns):
		World.regrow_ores(d)
	var back: int = World.ore_count(tid) - low
	print("  [замер] уголь: перепись %d, осталось %d, за %d рассветов вернулось %d (%d мс)" % [
			initial, low, dawns, back, Time.get_ticks_msec() - t0])
	ok("за %d рассветов вернулось больше, чем при ровном 1 %%" % dawns,
			back > ceili(Balance.ORE_REGROW_RATE * float(initial)) * dawns * 3 / 2,
			"вернулось %d, ровная скорость дала бы %d" % [back, ceili(Balance.ORE_REGROW_RATE * float(initial)) * dawns])
	ok("и не больше, чем было", World.ore_count(tid) <= initial, "%d из %d" % [World.ore_count(tid), initial])


# ------------------------------------------------------------------ ПОДСОБНОЕ

## Камень в тумане рядом с рудой tid, глубже порога отрастания, вдали от героя.
func _stone_by_ore(tid: int) -> Vector2i:
	var hero: Vector2i = World.world_to_cell(player.global_position)
	for y in range(40, World.H - 6):
		for x in range(8, World.W - 8):
			if absi(x - hero.x) < 100 or World.get_tile(x, y) != IDs.T.STONE:
				continue
			if y - int(World.surface[x]) <= Balance.ORE_REGROW_MIN_DEPTH or World.explored[y * World.W + x] != 0:
				continue
			if World.get_tile(x + 1, y) == tid:
				return Vector2i(x, y)
	return Vector2i(-1, -1)


## Попадает ли клетка в список мест, где этим рассветом может вырасти уголь.
func _in_pool(c: Vector2i, heroes: Array[Vector2i]) -> bool:
	var pool: Array[int] = []
	World._regrow_scan(IDs.T.COAL_ORE, c.y, c.y + 1, pool, heroes)
	return pool.has(c.y * World.W + c.x)


func _cells_of(tid: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for i in World.tiles.size():
		if World.tiles[i] == tid:
			out.append(Vector2i(i % World.W, int(i / World.W)))
	return out
