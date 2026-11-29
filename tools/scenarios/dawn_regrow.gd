extends ScenarioBase
## Рассвет восстанавливает мир (docs/cats.md, хотелка «ресурсы появлялись снова»).
## Раньше отрастание руды (#174) звали только сценарии — в игре мир не восстанавливался.
##  * переход ночи в утро (Game.advance_clock) запускает работу рассвета;
##  * руда в тумане отрастает по кусочку — за несколько кадров, а не одним;
##  * итог тот же, что у прежнего regrow_ores (тот же ГСЧ и очередь руд);
##  * на лугах вдали от героя вырастают деревья, у героя — нет.


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.2)
	Game.regrow_in_scenario = true
	# Половину угля мира «выкопали» в тумане — есть что возвращать.
	var removed: int = 0
	for i in World.tiles.size():
		if World.tiles[i] == IDs.T.COAL_ORE and i % 2 == 0 and World.explored[i] == 0:
			World.tiles[i] = IDs.T.STONE
			removed += 1
	var coal0: int = World.ore_count(IDs.T.COAL_ORE)
	var trees0: int = _trunks()
	var hero_x: int = World.world_to_cell(player.global_position).x
	var near0: int = _trunks_near(hero_x, 20)
	var day0: int = Game.day_number
	Game.time_of_day = Balance.NIGHT_END - 0.0005
	var t0: int = Time.get_ticks_usec()
	var frames: int = 0
	# Часы сценария стоят — переводим их сами, как идёт Game._process.
	Game.advance_clock(0.001)
	ok("рассвет наступил", Game.day_number == day0 + 1, "%d → %d" % [day0, Game.day_number])
	ok("работа рассвета запущена", World.dawn_regrow_busy())
	while World.dawn_regrow_busy() and frames < 600:
		await await_frame()
		frames += 1
	var ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	print("  [замер] работа рассвета: %d кадров, %.0f мс всего, угля %d → %d, деревьев %d → %d" % [
			frames, ms, coal0, World.ore_count(IDs.T.COAL_ORE), trees0, _trunks()])
	ok("руда отрастает по кусочку — не одним кадром", frames >= 8, "%d кадров" % frames)
	ok("уголь в тумане отрос", World.ore_count(IDs.T.COAL_ORE) > coal0,
			"%d → %d (убрано %d)" % [coal0, World.ore_count(IDs.T.COAL_ORE), removed])
	ok("на лугах выросли деревья", _trunks() > trees0, "%d → %d" % [trees0, _trunks()])
	ok("у героя дерево не выросло", _trunks_near(hero_x, 20) == near0)
	ok("деревья не висят в воздухе", World.floating_tree_cells().is_empty())
	Game.regrow_in_scenario = false
	finish()


## Стволы у земли (нижняя клетка TREE на твёрдом).
func _trunks() -> int:
	var n: int = 0
	for x in World.W:
		var top: int = World.surface[x]
		if World.get_tile(x, top - 1) == IDs.T.TREE:
			n += 1
	return n


func _trunks_near(cx: int, r: int) -> int:
	var n: int = 0
	for x in range(maxi(0, cx - r), mini(World.W, cx + r + 1)):
		if World.get_tile(x, World.surface[x] - 1) == IDs.T.TREE:
			n += 1
	return n
