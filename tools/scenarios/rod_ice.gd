extends ScenarioBase
## Удочка в снежном краю (docs/workers.md § 4): рыбачат с берега, из лунки. Замер на новых мирах
## 23.12.2026 (#1516): у края озеро мелкое и промёрзло до дна, и удочка на берегу воды не видела —
## у семи озёр из двенадцати нигде.
##  * у каждого озера двух снежных миров, с обеих сторон, на 1–3 клетках от льда удочка находит
##    воду с рыбой, на четвёртой — нет;
##  * поплавок — в лунке на льду, а не под ним; лёд над водой выкопали — на воде;
##  * герой ловит с берега; рыбак ловит и кладёт улов в копилку;
##  * лёд, промёрзший до дна, в счёт не идёт, земля и воздух — идут; дальше ICE_REACH не видно;
##  * запись сети несёт самую дальнюю лунку в обе стороны.

var _seed0: int = 0


func run() -> void:
	_seed0 = World.world_seed
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	player.remove_meta("rod_taught")
	Game.workers_waiting.clear()
	Game.farm.clear()
	_reach()
	for s: int in [_seed0, Biomes.world_seed(_seed0, Biomes.SNOW)]:
		make_biome(Biomes.SNOW, s)
		Game.time_of_day = 0.2
		Fishery.ensure()
		await wait(0.2)
		_banks()
	await _fishing()
	make_biome(Biomes.MEADOW, _seed0)
	Game.workers_waiting.clear()
	Game.farm.clear()
	Game.time_of_day = 0.3
	player.invuln = 0.0
	clear_input()
	finish()


## Удочка героя в клетке c: посмотрела на воду.
func _rod(c: Vector2i) -> WorkRod:
	var rod: WorkRod = put_machine("Rod", c, 0) as WorkRod
	rod.stamp(player)
	rod._look()
	return rod


# ------------------------------------------------------------------ БЕРЕГА ОЗЁР

func _banks() -> void:
	var wild: int = 0
	var dry: Array[String] = []
	var far: Array[String] = []
	var sunk: Array[String] = []
	for i in World.lakes.size():
		if Fishery.is_puddle(i):
			continue
		wild += 1
		var l: Array = World.lakes[i]
		for side in 2:
			for k in range(1, Balance.ROD_REACH + 2):
				var x: int = int(l[0]) - k if side == 0 else int(l[0]) + int(l[1]) - 1 + k
				var c := Vector2i(x, int(l[2]) - 1)
				var rod: WorkRod = _rod(c)
				var fits: bool = rod.water != Vector2i.ZERO and rod.fish_cap == Balance.FISH_LAKE_CAP
				var mark: String = "озеро %d, %s, %d кл." % [i, "слева" if side == 0 else "справа", k]
				if k > Balance.ROD_REACH:
					if rod.water != Vector2i.ZERO:
						far.append(mark)
				elif not fits:
					dry.append(mark)
				elif World.get_tile_v(c + rod.water + Vector2i.UP) == IDs.T.ICE \
						and not is_equal_approx(rod.global_position.y + rod._float_at().y, float(int(l[2]) * World.TILE)):
					sunk.append(mark)
				remove_machine(c)
	ok("снежный мир %d: озёра есть" % World.world_seed, wild > 0, "%d" % wild)
	ok("удочка на берегу любого озера, на 1–%d клетках от льда, видит воду с рыбой" % Balance.ROD_REACH, dry.is_empty(),
			"; ".join(dry))
	ok("дальше %d клеток от льда воды не видно" % Balance.ROD_REACH, far.is_empty(), "; ".join(far))
	ok("поплавок — на льду, в лунке, а не под ним", sunk.is_empty(), "; ".join(sunk))


# ------------------------------------------------------------------ СЧЁТ КЛЕТОК

## Пол коридора: удочка, land клеток земли, ice столбцов сплошного льда, потом вода подо льдом
## (open — открытая). Видна ли она.
func _seen(base: int, dir: int, land: int, ice: int, open: bool = false) -> Vector2i:
	# Середина коридора: по восемь клеток воздуха в обе стороны (stand_in_corridor).
	var at := Vector2i(World.beacon_cell.x + 9, base - 1)
	# Пол цел с обеих сторон: вода прошлого замера осталась бы за спиной.
	for x in range(at.x - 8, at.x + 9):
		for y in range(base, base + 4):
			World.set_fluid(Vector2i(x, y), 0)
			World.set_tile(x, y, IDs.T.STONE)
	for k in range(1, 9):
		var x: int = at.x + dir * k
		if k > land and k <= land + ice:
			World.set_tile(x, base, IDs.T.ICE)
		elif k == land + ice + 1:
			World.set_tile(x, base, IDs.T.AIR if open else IDs.T.ICE)
			World.set_tile(x, base + 1, IDs.T.AIR)
			World.set_fluid(Vector2i(x, base + 1), World.FLUID_MAX)
	var rod: WorkRod = _rod(at)
	var found: Vector2i = rod.water
	# Запись сети: клиент видит ту же лунку.
	var twin: WorkRod = MachineBase.create("Rod") as WorkRod
	twin.apply_net_state(rod.net_state())
	if twin.water != found:
		found = Vector2i(99, 99)
	twin.free()
	remove_machine(at)
	return found


func _reach() -> void:
	var base: int = stand_in_corridor(1)
	var wrong: Array[String] = []
	# [земли, льда до дна, открыта ли вода, видна ли]
	for row: Array in [[0, 0, false, true], [2, 0, false, true], [3, 0, false, false], [0, 4, false, true], [2, 4, false, true],
			[3, 1, false, false], [0, 6, false, true], [0, 7, false, false], [2, 5, false, false], [2, 0, true, true], [3, 0, true, false]]:
		for dir: int in [1, -1]:
			var got: Vector2i = _seen(base, dir, int(row[0]), int(row[1]), bool(row[2]))
			var want: Vector2i = Vector2i(dir * (int(row[0]) + int(row[1]) + 1), 2) if bool(row[3]) else Vector2i.ZERO
			if got != want:
				wrong.append("земли %d, льда %d, вбок %d: %s вместо %s" % [int(row[0]), int(row[1]), dir, str(got), str(want)])
	ok("лёд до дна в счёт не идёт, земля идёт, дальше %d клеток не видно — и у клиента так же" % WorkRod.ICE_REACH,
			wrong.is_empty(), "; ".join(wrong))


# ------------------------------------------------------------------ РЫБАЛКА С БЕРЕГА

func _fishing() -> void:
	var l: Array = World.lakes[0]
	# Самое дальнее место у берега: три клетки от льда.
	var c := Vector2i(int(l[0]) - Balance.ROD_REACH, int(l[2]) - 1)
	var rod: WorkRod = _rod(c)
	player.global_position = World.cell_to_world(c) + Vector2(-10.0, -3.0)
	player.vel = Vector2.ZERO
	await wait(0.2)
	var fish: int = rod.fish_n
	ok("подсказка зовёт закинуть", rod.logic_hint().begins_with("[E] — закинуть удочку"), rod.logic_hint())
	rod.interact(player)
	ok("заброшена с берега", rod.cast == WorkRod.Cast.CAST)
	rod._cast_t = 0.05
	await wait_until(func() -> bool: return rod.cast == WorkRod.Cast.BITE, 2.0)
	Game.fish_in_scenario = true
	var f0: int = Profile.read_fish()
	rod.interact(player)
	ok("рыбка поймана из лунки, в озере на одну меньше", Profile.read_fish() == f0 + 1 and rod.fish_n == fish - 1,
			"рыбок %d → %d, в озере %d → %d" % [f0, Profile.read_fish(), fish, rod.fish_n])
	Game.fish_in_scenario = false
	# Рыбак и копилка на том же берегу.
	var pail: FishPail = put_machine("Pail", c + Vector2i(-2, 0), 0) as FishPail
	pail.stamp(player)
	Workers.try_hire(player, rod.global_position)
	ok("рыбаку у замёрзшего озера есть дело", rod.worker > 0 and rod.setup_word() == "" and rod.work_why() == Workplace.Why.NONE,
			"«%s», причина %d" % [rod.setup_word(), rod.work_why()])
	await wait_until(func() -> bool: return rod.state == Workplace.St.WORK, 5.0)
	rod._timer = rod._trip * 0.51
	await wait_until(func() -> bool: return rod._carry == 1, 3.0)
	rod._timer = 0.1
	ok("улов рыбака — в копилке", await wait_until(func() -> bool: return pail.fish == 1, 3.0), "в копилке %d" % pail.fish)
	# Прорубь: лёд над водой выкопали — поплавок опускается на воду.
	var hole: Vector2i = c + rod.water + Vector2i.UP
	var top: float = rod._float_at().y
	var was: int = World.get_tile_v(hole)
	World.set_tile(hole.x, hole.y, IDs.T.AIR)
	ok("прорубили лёд — поплавок на воде", was == IDs.T.ICE and is_equal_approx(rod._float_at().y, top + float(World.TILE)),
			"%.0f → %.0f" % [top, rod._float_at().y])
	rod.worker = 0
	pail.fish = 0
	remove_machine(c)
	remove_machine(c + Vector2i(-2, 0))
