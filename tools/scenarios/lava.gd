extends ScenarioBase
## Лава (хотелка ребёнка: «лава должна течь, но быть вязкой, чем вода»):
##  * лава стекает вниз в пустоту;
##  * вбок растекается густо — недалеко, объём не пропадает;
##  * вода рядом — лава застывает камнем;
##  * в лаве котик идёт медленно.


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	# Каменная коробка 11×9 в глубине, под ней — камень; сверху две клетки лавы.
	var cx: int = World.W / 2 + 60
	var top: int = World.surface[cx] + 30
	for x in range(cx - 6, cx + 7):
		for y in range(top - 1, top + 10):
			var edge: bool = x == cx - 6 or x == cx + 6 or y == top - 1 or y == top + 9
			World.set_tile(x, y, IDs.T.STONE if edge else IDs.T.AIR)
	World.set_tile(cx, top, IDs.T.LAVA)
	World.set_tile(cx + 1, top, IDs.T.LAVA)
	var vol0: int = _volume(cx, top)
	await wait(4.0)
	ok("лава стекла на дно", World.get_tile(cx, top + 8) == IDs.T.LAVA or World.get_tile(cx + 1, top + 8) == IDs.T.LAVA,
			"дно: %d %d" % [World.get_tile(cx, top + 8), World.get_tile(cx + 1, top + 8)])
	ok("вверху лавы не осталось", World.get_tile(cx, top) == IDs.T.AIR and World.get_tile(cx + 1, top) == IDs.T.AIR)
	var width: int = 0
	for x in range(cx - 5, cx + 6):
		if World.get_tile(x, top + 8) == IDs.T.LAVA:
			width += 1
	ok("вязкая: растеклась недалеко (≤ 6 клеток)", width >= 2 and width <= 6, "%d клеток" % width)
	ok("объём лавы не пропал", _volume(cx, top) == vol0, "%d → %d" % [vol0, _volume(cx, top)])
	ok("лава течёт медленнее воды", World.LAVA_STEP >= 5.0 * World.FLUID_STEP)
	# Котик в лаве — медленно.
	var lc: Vector2i = Vector2i(-1, -1)
	for x in range(cx - 5, cx + 6):
		if World.get_tile(x, top + 8) == IDs.T.LAVA:
			lc = Vector2i(x, top + 8)
			break
	if lc.x >= 0:
		World.set_tile(lc.x, top + 7, IDs.T.AIR)
		player.global_position = World.cell_to_world(lc)
		player.vel = Vector2.ZERO
		var x0: float = player.global_position.x
		hold(KEY_D if lc.x < cx else KEY_A)
		await wait(0.5)
		release_all()
		var dist: float = absf(player.global_position.x - x0)
		ok("в лаве котик еле идёт", dist < Player.SPEED * 0.5 * 0.6, "%.0f px за 0,5 с" % dist)
	# Вода к лаве — камень.
	var lava_cell: Vector2i = Vector2i(-1, -1)
	for x in range(cx - 5, cx + 6):
		if World.get_tile(x, top + 8) == IDs.T.LAVA:
			lava_cell = Vector2i(x, top + 8)
	if lava_cell.x >= 0:
		World.set_tile(lava_cell.x, lava_cell.y - 1, IDs.T.WATER)
		await wait(1.0)
		ok("вода на лаву — лава застыла камнем", World.get_tile(lava_cell.x, lava_cell.y) == IDs.T.STONE,
				"тайл %d" % World.get_tile(lava_cell.x, lava_cell.y))
	clear_input()
	finish()


func _volume(cx: int, top: int) -> int:
	var sum: int = 0
	for x in range(cx - 6, cx + 7):
		for y in range(top - 1, top + 10):
			sum += World.lava_level(Vector2i(x, y))
	return sum
