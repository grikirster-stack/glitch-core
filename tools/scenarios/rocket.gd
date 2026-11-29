extends ScenarioBase
## Котолёт (docs/rocket.md, этап 1): склад → груз → котолёт → все на борт → кнопка →
## отсчёт → полёт → мир «Снег» → обратно в Мурград. Шов ввода, где его видит игрок.
##  * доска склада стоит, сундук рядом — склад; список груза для «Снега»;
##  * груз в сундуке — «Груз готов!», окно склада по E, кнопка «Построить котолёт»;
##  * груз ушёл из сундука, котолёт собрался на ровной площадке рядом;
##  * E у дверцы — кабина, на борту 1 из 1; красная кнопка — отсчёт; ещё раз — стоп;
##  * выскочил из кабины во время отсчёта — отсчёт отменён;
##  * отсчёт до нуля — полёт; мир сменился на «Снег» (свой сид), рюкзак тот же,
##    котолёт стоит у лагеря, Мурград записан в свой слот;
##  * сохранение и загрузка в «Снеге» — биом и котолёт на месте;
##  * обратный рейс — Мурград из слота: доска склада там же, где оставили.

const SLOT: String = "rocket_scn"

var _slot0: String = ""


func run() -> void:
	player.invuln = 1.0e9
	_slot0 = Save.slot
	Save.slot = SLOT
	await wait(0.3)
	var v: Voyage = Game.voyage
	ok("котолёт: узел есть, биом — Мурград", v != null and v.biome == Biomes.MEADOW and World.biome == Biomes.MEADOW)
	if v == null:
		_done()
		return
	var home: int = World.world_seed
	# --- Склад
	var spot: Vector2i = _flat_cell()
	ok("ровное место для склада", spot.x >= 0, str(spot))
	ok("доска склада поставлена", MachineBase.place_machine("Storage", spot))
	ok("сундук рядом поставлен", MachineBase.place_machine("Chest", spot + Vector2i(1, 0)))
	var chest: Chest = World.machines.get(spot + Vector2i(1, 0)) as Chest
	await wait(0.4)
	ok("доска считает склад", v.board_cell == spot, str(v.board_cell))
	ok("летим по умолчанию в «Снег»", v.target_biome() == Biomes.SNOW, v.target_biome())
	ok("список груза для «Снега» не пустой", v.cargo_need.size() >= 5, str(v.cargo_need))
	ok("груз ещё не собран", not v.cargo_ready)
	ok("карточка — нести груз", String(v.card().get("text", "")) == "Неси груз на склад", str(v.card()))
	# Сундук дальше радиуса склад не считает.
	var far_chest: Chest = null
	for dx in range(Voyage.STORE_RADIUS + 2, Voyage.STORE_RADIUS + 12):
		var far: Vector2i = Vector2i(spot.x + dx, World.surface[spot.x + dx] - 1)
		if MachineBase.place_machine("Chest", far):
			far_chest = World.machines.get(far) as Chest
			break
	if far_chest != null:
		for id in v.cargo_need:
			far_chest.receive_item(int(id), int(v.cargo_need[id]))
	await wait(0.4)
	ok("сундук дальше %d клеток — не склад" % Voyage.STORE_RADIUS, not v.cargo_ready and far_chest != null)
	if far_chest != null:
		far_chest.dismantle()
	# Груз в сундук склада.
	var marker: int = player.inv.count_of(IDs.I.LAMP)
	for id in v.cargo_need:
		chest.receive_item(int(id), int(v.cargo_need[id]) + 1)
	await wait(0.4)
	ok("груз собран — «Груз готов!»", v.cargo_ready and _note_has("Груз готов"), _last_note())
	# --- Окно склада по E
	player.global_position = World.cell_to_world(spot) + Vector2(-20.0, 0.0)
	player.vel = Vector2.ZERO
	aim(World.cell_to_world(spot))
	await wait(0.2)
	ok("цель E — доска склада", String(player.interact_target().get("kind", "")) == Player.ET_STORAGE,
			str(player.interact_target().get("kind", "")))
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	await wait(0.2)
	ok("E у доски — окно склада", UI.storage.visible)
	UI.storage.click(UI.storage.build_rect().get_center())
	await wait(0.3)
	ok("«Построить котолёт» — котолёт на площадке", v.rocket_cell.x >= 0 and v.rocket != null, str(v.rocket_cell))
	ok("окно склада закрылось", not UI.storage.visible)
	ok("груз ушёл из сундука (остался запас по 1)", _chest_total(chest) == v.cargo_need.size(),
			"%d" % _chest_total(chest))
	ok("площадка рядом со складом", v.rocket_cell.x >= 0 and absi(v.rocket_cell.x - spot.x) <= Voyage.PAD_SEARCH)
	ok("котолёт собирается (сборка < 1)", v.rocket_build < 1.0)
	await wait_until(func() -> bool: return v.rocket_build >= 1.0, Voyage.BUILD_TIME + 2.0)
	ok("котолёт собран", v.rocket_build >= 1.0)
	ok("в трюме груз для «Снега»", v.is_loaded() and v.loaded_for == Biomes.SNOW)
	await _fuel_and_fort(v)
	ok("карточка — садись", String(v.card().get("text", "")) == "Садись в котолёт", str(v.card()))
	# --- На борт
	player.global_position = v.rocket.door_pos() + Vector2(0.0, 4.0)
	player.vel = Vector2.ZERO
	await wait(0.2)
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	await wait(0.2)
	ok("E у дверцы — в кабине", player.house is Rocket and player.house.interior is RocketCabin)
	await wait(0.4)
	ok("на борту 1 из 1", v.aboard_n == 1 and v.alive_n == 1, "%d/%d" % [v.aboard_n, v.alive_n])
	var cab: RocketCabin = player.house.interior if player.house != null else null
	if cab == null:
		_done()
		return
	var button: Dictionary = {}
	for it in cab.items:
		if String(it["kind"]) == "button":
			button = it
	await _walk_to(cab.item_pos(button))
	ok("у кнопки подсказка — летим в «Снег»", UI.hud.hint_text.contains("красная кнопка"), UI.hud.hint_text)
	await _tap_e()
	ok("красная кнопка — отсчёт пошёл", v.countdown > 0.0, "%.1f «%s»" % [v.countdown, _last_note()])
	await wait(0.6)
	await _tap_e()
	ok("ещё раз — стоп", v.countdown < 0.0)
	await _tap_e()
	ok("снова — отсчёт", v.countdown > 0.0)
	# Выскочить: отсчёт отменён.
	await _walk_to(cab.door_spawn())
	await _tap_e()
	await wait(0.4)
	ok("выскочил — отсчёт отменён", v.countdown < 0.0 and player.house == null, "%.1f" % v.countdown)
	# Снова в кабину — и до нуля.
	player.global_position = v.rocket.door_pos() + Vector2(0.0, 4.0)
	await wait(0.1)
	await _tap_e()
	cab = player.house.interior if player.house != null else null
	await _walk_to(cab.item_pos(button))
	await _tap_e()
	ok("отсчёт снова пошёл", v.countdown > 0.0)
	var t0: float = now()
	var flew: bool = await wait_until(func() -> bool: return v.flight >= 0.0, Voyage.COUNTDOWN + 2.0)
	ok("отсчёт до нуля — полёт", flew, "%.1f с" % (now() - t0))
	ok("экран полёта виден", UI.flight.visible and UI.flight.in_flight())
	var swapped: bool = await wait_until(func() -> bool: return v.biome == Biomes.SNOW, Voyage.SWAP_AT + 2.0)
	ok("мир сменился — «Снег»", swapped and World.biome == Biomes.SNOW)
	ok("у «Снега» свой сид", World.world_seed == Biomes.world_seed(home, Biomes.SNOW) and World.world_seed != home,
			"%d" % World.world_seed)
	ok("рюкзак летит с героем", player.inv.count_of(IDs.I.LAMP) == marker, "%d → %d" % [marker, player.inv.count_of(IDs.I.LAMP)])
	ok("Мурград записан в свой слот", Save.exists(v.park_slot(Biomes.MEADOW)))
	ok("слоты миров не видны в «Загрузить»", not Save.slots().has(v.park_slot(Biomes.MEADOW)))
	ok("котолёт стоит у лагеря нового мира", v.rocket_cell.x >= 0 and v.rocket != null and v.rocket_build >= 1.0)
	ok("герой у дверцы котолёта", player.house == null and v.rocket != null
			and player.global_position.distance_to(v.rocket.door_pos()) < 40.0)
	ok("«Снег» в списке открытых", v.visited.has(Biomes.SNOW))
	var landed: bool = await wait_until(func() -> bool: return v.flight < 0.0, Voyage.FLIGHT_TIME)
	ok("полёт закончился — посадка", landed and _note_has("Посадка"), _last_note())
	ok("доски склада в новом мире нет", v.board_cell.x < 0)
	# --- Сохранение и загрузка в «Снеге»
	ok("сохранение в «Снеге»", Save.save_game(SLOT))
	World.biome = Biomes.MEADOW
	ok("загрузка в «Снег»", Save.load_game(SLOT), Save.last_error)
	ok("после загрузки — «Снег» и котолёт", World.biome == Biomes.SNOW and v.biome == Biomes.SNOW
			and v.rocket_cell.x >= 0 and v.visited.has(Biomes.MEADOW))
	# --- Обратно: маршрут открыт — четверть груза; Мурград из слота.
	ok("в Мурград маршрут открыт", v.can_fly_to(Biomes.MEADOW))
	var back_need: Dictionary = Biomes.cargo(Biomes.MEADOW, true)
	var full_need: Dictionary = Biomes.cargo_full(Biomes.MEADOW)
	ok("обратный рейс — четверть груза", int(back_need[IDs.I.STONE]) * 4 >= int(full_need[IDs.I.STONE])
			and int(back_need[IDs.I.STONE]) < int(full_need[IDs.I.STONE]))
	ok("перелёт в Мурград", v.travel(Biomes.MEADOW))
	ok("Мурград из слота: сид дома", World.world_seed == home and World.biome == Biomes.MEADOW)
	var board = World.machines.get(spot)
	ok("доска склада там же, где оставили", board is StorageBoard)
	ok("рюкзак всё тот же", player.inv.count_of(IDs.I.LAMP) == marker)
	_done()


## Этап 2: крепость растёт от башни; ядро у котолёта с дугами — заправка «последней
## ночью»: ночь, отряд у котолёта; бак полон — можно лететь.
func _fuel_and_fort(v: Voyage) -> void:
	ok("без топлива кнопка не стартует", v.launch_block().begins_with("Бак пуст"), v.launch_block())
	ok("карточка — ядро у котолёта", String(v.card().get("text", "")) == "Поставь ядро у котолёта", str(v.card()))
	await wait(1.2)
	var f0: int = v.fort
	var tx: int = v.rocket_cell.x + 5
	var ground: int = World.surface[tx]
	for dy in range(1, 7):
		World.set_tile(tx, ground - dy, IDs.T.STONE)
	await wait(1.3)
	ok("башня из 6 блоков: крепость +16", v.fort >= f0 + 16, "%d → %d" % [f0, v.fort])
	ok("уровень крепости — с именем", Voyage.level_name(v.fort_level) != "", v.fort_text())
	var cc: Vector2i = Vector2i(-1, -1)
	for dx in [-4, -5, -6, 4, 6, 7]:
		var c: Vector2i = Vector2i(v.rocket_cell.x + dx, World.surface[v.rocket_cell.x + dx] - 1)
		if MachineBase.place_machine("RainbowCore", c):
			cc = c
			break
	ok("Радужное ядро у котолёта", cc.x >= 0 and Game.core_cell == cc, str(cc))
	Game.time_of_day = 0.3
	Game.core_arcs = Game.CORE_ARCS_FULL
	var started: bool = await wait_until(func() -> bool: return v.fueling, 2.0)
	ok("семь дуг — заправка пошла", started)
	ok("последняя ночь: стемнело", Game.is_night())
	ok("отряд Глюка у котолёта", get_tree().get_nodes_in_group("ninja").size() + get_tree().get_nodes_in_group("phantom").size() > 0)
	ok("уведомление о последней ночи", _note_has("Последняя ночь"), _last_note())
	ok("карточка — защищай котолёт", String(v.card().get("text", "")) == "Защищай котолёт!", str(v.card()))
	v.fuel = 0.995
	var full: bool = await wait_until(func() -> bool: return v.fuel >= 1.0 and not v.fueling, 3.0)
	ok("бак полон", full and _note_has("Бак полон"), _last_note())
	for g in ["ninja", "phantom", "cat_mob", "shuriken"]:
		for n in get_tree().get_nodes_in_group(g):
			n.queue_free()
	Game.time_of_day = 0.3


func _done() -> void:
	clear_input()
	if Game.voyage != null:
		for b in Biomes.ORDER:
			Save.remove(Game.voyage.park_slot(b))
	Save.remove(SLOT)
	Save.slot = _slot0
	finish()


## Ровное место на поверхности у лагеря: клетка над землёй, справа тоже земля.
func _flat_cell() -> Vector2i:
	var bx: int = World.beacon_cell.x
	for dx in range(20, 120):
		for side in [1, -1]:
			var x: int = bx + side * dx
			var g: int = World.surface[x]
			var flat: bool = true
			for c in range(x - 3, x + 8):
				if World.surface[clampi(c, 0, World.W - 1)] != g:
					flat = false
					break
			if not flat:
				continue
			var ok_air: bool = true
			for c in range(x - 3, x + 8):
				for dy in range(1, 10):
					if World.get_tile(c, g - dy) != IDs.T.AIR or World.machines.has(Vector2i(c, g - dy)):
						ok_air = false
			if ok_air and World.is_solid_cell(Vector2i(x, g)):
				return Vector2i(x, g - 1)
	return Vector2i(-1, -1)


func _chest_total(ch: Chest) -> int:
	var n: int = 0
	for s in ch.slots:
		n += s.count
	return n


func _tap_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.15)


## Дойти по кабине до точки (A/D), не дальше 2 с.
func _walk_to(target: Vector2) -> void:
	var t0: float = now()
	while now() - t0 < 2.5 and absf(player.global_position.x - target.x) > 4.0:
		var right: bool = target.x > player.global_position.x
		release(KEY_A if right else KEY_D)
		hold(KEY_D if right else KEY_A)
		await wait(0.03)
	release(KEY_A)
	release(KEY_D)
	await wait(0.25)


func _note_has(part: String) -> bool:
	for n in UI.hud.notes:
		if String(n.get("text", "")).contains(part):
			return true
	return false


func _last_note() -> String:
	if UI.hud.notes.is_empty():
		return ""
	return String(UI.hud.notes.back().get("text", ""))
