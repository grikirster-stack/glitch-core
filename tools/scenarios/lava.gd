extends ScenarioBase
## Лава (хотелка ребёнка: «лава должна течь, но быть вязкой, чем вода»):
##  * лава стекает вниз в пустоту;
##  * вбок растекается густо — недалеко, объём не пропадает;
##  * вода рядом — лава застывает камнем;
##  * в лаве котик идёт медленно;
##  * лава жжёт порциями — Balance.LAVA_BITE раз в Balance.LAVA_BITE_GAP, первая сразу (#971);
##  * в Адском краю лагерь стоит в стороне от лавовых морей.

## Сколько раз игра сказала «Горячо!».
var _hot: int = 0
## Котик за время замера вышел из клетки лавы.
var _left: bool = false
## Площадка лагеря: стальной настил на столько клеток в обе стороны от центра и вентиляция
## у его края (World._place_base).
const CAMP_HALF: int = 13


func run() -> void:
	Game.notification.connect(_on_note)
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
		ok("ступил в лаву — подсказка «Горячо!»", _hot == 1, "подсказок %d" % _hot)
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
	await _burn(cx, top)
	await _hell_camp()
	Game.notification.disconnect(_on_note)
	clear_input()
	finish()


## Лава жжёт порциями (#971): Balance.LAVA_BITE здоровья раз в Balance.LAVA_BITE_GAP секунд,
## первая — сразу. Считаем «укусы» по здоровью котика за шесть секунд в лаве: восстановление
## (плюс к здоровью раз в шесть секунд) счёту не мешает.
func _burn(cx: int, top: int) -> void:
	# Ванна в одну клетку под сводом коробки: камень снизу и с боков — лава никуда не течёт.
	var tub: Vector2i = Vector2i(cx - 4, top + 2)
	World.set_tile(tub.x, tub.y + 1, IDs.T.STONE)
	World.set_tile(tub.x - 1, tub.y, IDs.T.STONE)
	World.set_tile(tub.x + 1, tub.y, IDs.T.STONE)
	World.set_tile(tub.x, tub.y, IDs.T.LAVA)
	# Берег — каменная полка в стороне от ванны.
	var shore: Vector2i = Vector2i(cx + 3, top + 2)
	World.set_tile(shore.x, shore.y + 1, IDs.T.STONE)
	stand_at_cell(shore)
	player.hp = player.max_hp()
	player.invuln = 0.0
	await wait(1.0)
	stand_at_cell(tub)
	var first: Array[float] = await _bites(0.15)
	ok("ступил в лаву — жжёт сразу", first.size() == 1 and is_equal_approx(first[0], Balance.LAVA_BITE), "%s" % [first])
	# Шесть секунд в лаве: сколько раз обожгло и на сколько.
	stand_at_cell(shore)
	await wait(Balance.LAVA_BITE_GAP + 0.6)
	player.hp = player.max_hp()
	var hp0: float = player.hp
	stand_at_cell(tub)
	_left = false
	var bites: Array[float] = await _bites(6.0)
	var stayed: bool = not _left
	var burnt: float = 0.0
	var even: bool = true
	for b in bites:
		burnt += b
		if not is_equal_approx(b, Balance.LAVA_BITE):
			even = false
	var want: int = int(round(6.0 / Balance.LAVA_BITE_GAP))
	print("  [лава] за 6 с: обожгло %d раз, всего на %.1f здоровья (%.1f в секунду); здоровье %.1f → %.1f" % [
			bites.size(), burnt, burnt / 6.0, hp0, player.hp])
	ok("котик все шесть секунд простоял в лаве", stayed)
	ok("лава жжёт порциями по Balance.LAVA_BITE", even and not bites.is_empty(), "%s" % [bites])
	ok("раз в Balance.LAVA_BITE_GAP: за 6 с — около %d раз" % want, absi(bites.size() - want) <= 1, "%d" % bites.size())
	ok("стоять в лаве нельзя: за 6 с уходит больше трети здоровья, но котик жив",
			burnt > player.max_hp() / 3.0 and not player.dead, "%.1f из %.1f" % [burnt, player.max_hp()])
	ok("подсказка не повторяется чаще, чем раз в Balance.LAVA_WARN_GAP", _hot == 1, "подсказок %d" % _hot)
	# Выбрался — больше не жжёт.
	stand_at_cell(shore)
	await wait(0.2)
	hp0 = player.hp
	await wait(1.5)
	ok("выбрался на берег — лава не жжёт", player.hp >= hp0, "%.1f → %.1f" % [hp0, player.hp])
	player.hp = player.max_hp()
	player.invuln = 1.0e9


## Сколько раз и на сколько обожгло котика за secs секунд: смотрим здоровье каждый кадр —
## восстановление (оно возвращает здоровье следующим же кадром) укус не прячет.
func _bites(secs: float) -> Array[float]:
	var found: Array[float] = []
	var prev: float = player.hp
	var t0: float = now()
	while now() - t0 < secs:
		await get_tree().physics_frame
		if player.hp < prev - 0.001:
			found.append(prev - player.hp)
		prev = player.hp
		if World.get_tile_v(World.world_to_cell(player.global_position)) != IDs.T.LAVA:
			_left = true
	return found


func _on_note(text: String, _color: Color) -> void:
	if text.begins_with("Горячо"):
		_hot += 1


## Адский край: моря там лавовые, а лава жжёт всерьёз. Проверяем мир, в который котолёт
## привезёт героя из этого (Biomes.world_seed): на площадке лагеря лавы нет, а моря на дороге
## к Мурграду мостятся камнем, который игрок везёт туда в трюме (Biomes.cargo_full).
func _hell_camp() -> void:
	var home: int = World.world_seed
	var force0: int = World.village_force
	World.village_force = -1   # Мурград — там, где он встанет в настоящей игре
	var look: Dictionary = await _hell_look(Biomes.world_seed(home, Biomes.HELL))
	var stone: int = int(Biomes.cargo_full(Biomes.HELL).get(IDs.I.STONE, 0))
	print("  [адский край] лагерь x=%d, до лавы %d клеток; дорога к Мурграду — до x=%d, лавы на ней %d клеток (самое широкое море — %d), камня в трюме %d" % [
			look["camp"], look["near"], look["goal"], look["way"], look["widest"], stone])
	ok("Адский край: на площадке лагеря лавы нет", int(look["near"]) > CAMP_HALF, "до лавы %d клеток" % look["near"])
	ok("лаву на дороге к Мурграду можно замостить камнем из трюма котолёта", int(look["way"]) <= stone,
			"лавы %d клеток, камня %d" % [look["way"], stone])
	World.village_force = force0
	make_biome(Biomes.MEADOW, home)
	await wait(0.2)


## Мир Адского края по сиду s: где лагерь и сколько клеток от него до ближайшей лавы на
## поверхности; где кончается дорога к Мурграду (последняя табличка: за ней сама деревня,
## лиана на остров или колодец в пещеру) и сколько лавы на поверхности по пути — всего и
## в самом широком море.
func _hell_look(s: int) -> Dictionary:
	make_biome(Biomes.HELL, s)
	await wait(0.2)
	var camp: int = World.world_to_cell(World.spawn_point).x
	var goal: int = World.village_way_sign_x() if World.village_cell.x >= 0 else camp
	var near: int = World.W
	var way: int = 0
	var widest: int = 0
	var run: int = 0
	for x in World.W:
		var hot: bool = _lava_on_top(x)
		if hot:
			near = mini(near, absi(x - camp))
		if hot and x >= mini(camp, goal) and x <= maxi(camp, goal):
			way += 1
			run += 1
			widest = maxi(widest, run)
		else:
			run = 0
	return {"camp": camp, "near": near, "goal": goal, "mode": World.village_mode, "way": way, "widest": widest}


## Сверху в столбце x — лава (море Адского края), а не земля.
func _lava_on_top(x: int) -> bool:
	for y in range(2, World.H - 2):
		var t: int = World.get_tile(x, y)
		if t == IDs.T.LAVA:
			return true
		if World.is_solid_cell(Vector2i(x, y)):
			return false
	return false


func _volume(cx: int, top: int) -> int:
	var sum: int = 0
	for x in range(cx - 6, cx + 7):
		for y in range(top - 1, top + 10):
			sum += World.lava_level(Vector2i(x, y))
	return sum
