extends ScenarioBase
## Котолёт (docs/rocket.md, этап 1): склад → груз → котолёт → все на борт → кнопка →
## отсчёт → полёт → мир «Снег» → обратно в Мурград. Шов ввода, где его видит игрок.
##  * доска склада стоит, сундук рядом — склад; список груза для «Снега»;
##  * груз в сундуке — «Груз готов!», окно склада по E, кнопка «Построить котолёт»;
##  * груз ушёл из сундука, котолёт собрался на ровной площадке рядом;
##  * бак полон, а на сигнал отзовётся кто-то новый — карточка сперва на минуту зовёт к ядру, потом — на борт;
##  * E у дверцы — кабина, на борту 1 из 1; красная кнопка — отсчёт; ещё раз — стоп;
##  * выскочил из кабины во время отсчёта — отсчёт отменён;
##  * отсчёт до нуля — полёт; мир сменился на «Снег» (свой сид), рюкзак тот же,
##    котолёт стоит у лагеря, Мурград записан в свой слот;
##  * сохранение и загрузка в «Снеге» — биом и котолёт на месте;
##  * обратный рейс — Мурград из слота: доска склада там же, где оставили; ниндзя, ночная птица
##    и звёздочка остались в «Снеге».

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
	var hud: HUD = UI.hud
	hud._compute_tracker()
	ok("новый мир: 4 из 6 брёвен и дерево для склада", hud.card_text == "Собери брёвна для склада"
			and hud.card_have == 4 and hud.card_need == 6 and hud.card_at.is_finite(), hud.card_text)
	var island_tree: Plant = World._sky_plant
	var harvestable: Plant = v._nearest_log_plant(island_tree.global_position) if is_instance_valid(island_tree) else null
	ok("у звёздочёта указатель ведёт к дереву, которое можно срубить", harvestable != null and not harvestable.no_chop)
	var tree := v._nearest_log_plant(player.global_position)
	# Яблоня двора ближе всех к лагерю, но рубить её карточка не зовёт: с неё яблочко Пушку
	# (ADR-012, плейтест двора на телефоне).
	ok("карточка ведёт к дереву, а не к яблоне двора", tree != null and World.yard_apple != null
			and tree != World.yard_apple and World.yard_apple.alive,
			"дерево %s, яблоня двора %s" % [str(tree.kind) if tree != null else "—",
			str(World.yard_apple.alive) if World.yard_apple != null else "нет"])
	if tree != null:
		player.global_position = tree.reach_point()
		hud._compute_tracker()
		ok("у ствола карточка учит рубить", hud.card_text == "Зажми левую кнопку мыши на стволе", hud.card_text)
		var was_touch := UI.touch_on
		UI.touch_on = true
		hud._compute_tracker()
		ok("на телефоне видны режим и жест", hud.card_text == "«Копать» — держи палец на стволе", hud.card_text)
		UI.touch_on = was_touch
		aim(tree.hit_rect().get_center())
		press_mouse(MOUSE_BUTTON_LEFT)
		ok("удержание на стволе срубило дерево", await wait_until(func() -> bool: return not tree.alive, 4.0))
		release_mouse(MOUSE_BUTTON_LEFT)
	ok("срубили дерево и подобрали брёвна", await wait_until(func() -> bool:
		return hud.card_text == "Сделай доску склада", 4.0), hud.card_text)
	var click := InputEventMouseButton.new()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_LEFT
	hud._card_hit.gui_input.emit(click)
	ok("нажатие на цель открыло рецепт доски", UI.panel.visible and UI.panel._flash_rec == DB.find_recipe_for(IDs.I.STORAGE))
	UI.panel._craft(DB.find_recipe_for(IDs.I.STORAGE))
	UI.panel.close()
	hud._compute_tracker()
	ok("сделали доску: теперь её можно поставить", hud.card_text == "Поставь доску склада", hud.card_text)
	# --- Склад
	var spot: Vector2i = _flat_cell()
	ok("ровное место для склада", spot.x >= 0, str(spot))
	stand_at_cell(spot + Vector2i.LEFT * 2)
	for i in player.inv.slots.size():
		if player.inv.slots[i].id == IDs.I.STORAGE:
			player.inv.selected = i
			break
	player._do_place(spot)
	ok("доска склада поставлена", World.machines.get(spot) is StorageBoard and player.inv.count_of(IDs.I.STORAGE) == 0)
	v._recount()
	hud._compute_tracker()
	ok("у доски без сундука сначала нужен сундук", hud.card_text == "Сделай сундук", hud.card_text)
	ok("сундук рядом поставлен", MachineBase.place_machine("Chest", spot + Vector2i(1, 0)))
	var chest: Chest = World.machines.get(spot + Vector2i(1, 0)) as Chest
	await wait(0.4)
	ok("доска считает склад", v.board_cell == spot, str(v.board_cell))
	ok("летим по умолчанию в «Снег»", v.target_biome() == Biomes.SNOW, v.target_biome())
	ok("список груза для «Снега» не пустой", v.cargo_need.size() >= 5, str(v.cargo_need))
	ok("груз ещё не собран", not v.cargo_ready)
	ok("груза в рюкзаке мало — карточка собирает его, а не ведёт к доске",
			String(v.card().get("text", "")).begins_with("Собери груз · "), str(v.card()))
	player.inv.add(IDs.I.LOG, 40)
	hud._compute_tracker()
	ok("брёвен хватает — HUD ведёт к общему складу", hud.card_text == "Неси груз на склад"
			and hud.card_at == World.cell_to_world(spot), hud.card_text)
	player.inv.remove_id(IDs.I.LOG, 40)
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
	ok("груз собран — «Груз готов!»", v.cargo_ready and note_has("Груз готов"), _last_note())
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
	_signal_first(v)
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
	ok("полёт закончился — посадка", landed and note_has("Посадка"), _last_note())
	ok("доски склада в новом мире нет", v.board_cell.x < 0)
	hud._compute_tracker()
	# Прилетел с припасами — карточка сразу зовёт к тому, кому их хватает; иначе — брёвна Бабушке.
	var ask: Dictionary = v._village_ask()
	var ask_name: String = DB.item_name(int(ask["item"]))
	var snow_card: String = "Отнеси жителям · %s ×%d" % [ask_name, ask["left"]] if ask["ready"] \
			else "Собери припасы · %s" % ask_name
	ok("после посадки — поручения для следующего мира", hud.card_text == snow_card and hud.card_at.is_finite()
			and hud.card_need == (Biomes.TASKS_TO_OPEN if ask["ready"] else int(ask["left"])),
			hud.card_text)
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
	var near: Vector2 = player.global_position + Vector2(120.0, -80.0)
	var met: Array[Node2D] = [NinjaCat.create(near, 1), Bird.create(near, 2), Shuriken.create(near, Vector2.RIGHT, null)]
	for foe in met:
		World.add_world_node(foe)
	ok("перелёт в Мурград", v.travel(Biomes.MEADOW))
	ok("кого встретили в «Снеге», тот там и остался", met.all(func(foe: Node2D) -> bool: return not foe.is_inside_tree()))
	ok("Мурград из слота: сид дома", World.world_seed == home and World.biome == Biomes.MEADOW)
	var board = World.machines.get(spot)
	ok("доска склада там же, где оставили", board is StorageBoard)
	ok("рюкзак всё тот же", player.inv.count_of(IDs.I.LAMP) == marker)
	_universe_rules(v)
	_done()


## Этап 2: крепость растёт от башни; ядро у котолёта с дугами — заправка «последней
## ночью»: ночь, отряд у котолёта; бак полон — можно лететь.
func _fuel_and_fort(v: Voyage) -> void:
	ok("без топлива кнопка не стартует", Tr.shown(v.launch_block()).begins_with("Бак пуст"), Tr.shown(v.launch_block()))
	# Ядро с начала игры лежит в сундуке лагеря: карточка ведёт к нему (#1501).
	ok("карточка — ядро у котолёта: взять из сундука лагеря", String(v.card().get("text", "")) == "Возьми ядро из сундука", str(v.card()))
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
	var core: RainbowCore = World.machines.get(cc) as RainbowCore
	if core == null:
		return
	await wait(0.35)
	# Горелки у котика нет: карточка — о ней, а не «Зажги красную дугу» (ArcGoal, сценарий arc_steps).
	var arc_card: Dictionary = v.card()
	ok("карточка у ядра — что сделать ради дуги, счёт дуг на месте", String(arc_card.get("text", "")) == String(ArcGoal.step(player,
			Game.core_next_arc()).get("text", "?")) and String(arc_card.get("title", "")).begins_with("Котолёт"), str(arc_card))
	for color in [Beams.R, Beams.G, Beams.B, Beams.Y, Beams.C, Beams.W]:
		core.beam_receive(color)
	await wait(0.35)
	ok("пять цветных дуг и белый луч: до заправки ещё одна дуга",
			v.arcs_have == 5 and v.arcs_need == 6 and not v.fueling)
	core.beam_receive(Beams.M)
	var started: bool = await wait_until(func() -> bool: return v.fueling, 2.0)
	ok("шесть доступных дуг — заправка пошла", started and v.arcs_have == 6)
	ok("последняя ночь: стемнело", Game.is_night())
	ok("тени и ниндзя у котолёта", get_tree().get_nodes_in_group("ninja").size() + get_tree().get_nodes_in_group("phantom").size() > 0)
	ok("уведомление о последней ночи", note_has("Последняя ночь"), _last_note())
	ok("карточка — защищай котолёт", String(v.card().get("text", "")) == "Защищай котолёт!", str(v.card()))
	v.fuel = 0.995
	var full: bool = await wait_until(func() -> bool: return v.fuel >= 1.0 and not v.fueling, 3.0)
	ok("бак полон", full and note_has("Бак полон"), _last_note())
	for g in ["ninja", "phantom", "cat_mob", "shuriken"]:
		for n in get_tree().get_nodes_in_group(g):
			n.queue_free()
	Game.time_of_day = 0.3


## Котолёт готов, шесть дуг горят, а письмо уже сложено (глава 4 истории): ядро улетевшие оставят, поэтому
## карточка сперва на минуту зовёт послать сигнал — и снова «Садись в котолёт».
func _signal_first(v: Voyage) -> void:
	var chapters: Array = Tech.read_chapters.duplicate()
	RollCall.staged = true
	Tech.read_chapters = [SevenLetters.page(0, 0), SevenLetters.page(0, 1), SevenLetters.page(0, 2)]
	FarmGoal.reset()
	var soon: Dictionary = v.card()
	Game.game_time += FarmGoal.EARLY_WAIT + 1.0
	var call: Dictionary = v.card()
	Game.game_time += FarmGoal.EARLY_SEC + 1.0
	var after: Dictionary = v.card()
	ok("котолёт готов, а отзовётся кто-то новый — на минуту карточка зовёт послать сигнал", String(soon["text"]) == "Садись в котолёт"
			and String(call["text"]) == "Пошли сигнал" and call["at"] == World.cell_to_world(Game.core_cell)
			and String(after["text"]) == "Садись в котолёт", "%s → %s → %s" % [soon["text"], call["text"], after["text"]])
	Game.game_time += FarmGoal.EARLY_WAIT + 1.0
	ok("не хочет — второй раз за день не отвлекаем", String(v.card()["text"]) == "Садись в котолёт", str(v.card()))
	Tech.read_chapters = chapters
	FarmGoal.reset()
	RollCall.staged = false


## Вселенная на своём сервере (этап 4): герой во вселенной один (#779). Здесь — правила без
## сети; как они работают между процессами — в сетевом сценарии mp_universe.
func _universe_rules(v: Voyage) -> void:
	var name_was: String = Universe.uname
	Universe.uname = "rocketscn%d" % OS.get_process_id()
	Universe.wipe()
	var unknown: bool = Universe.place_of(77) == ""
	Universe.set_place(77, Biomes.SNOW)
	Universe.set_place(78, "nowhere")
	Universe.set_place(0, Biomes.SNOW)
	ok("вселенная: где герой — отметка в общей папке; чужой биом и нулевой ключ — «не знаем»", unknown
			and Universe.place_of(77) == Biomes.SNOW and Universe.place_of(78) == "" and Universe.place_of(0) == "",
			Universe.place_of(77))
	ok("вселенная: вне сервера вселенной героя никуда не отправляют", not Universe.active() and Universe.elsewhere(77) == "")
	Universe.set_place(77, Biomes.MEADOW)
	ok("вселенная: герой вернулся — отметка переписана", Universe.place_of(77) == Biomes.MEADOW)
	var flown: Dictionary = Universe.stub({"nick": "Аня", "look": 5, "state": {"inv": [[1, 2]], "pos": Vector2.ONE},
			"stats": {"deaths": 2}, "dead": true, "away": {"at": 5}}, Biomes.SNOW)
	ok("вселенная: об улетевшем остаётся запись без рюкзака и места — ник, вид, счёт, отметка ухода и куда улетел",
			not flown.has("state") and String(flown.get("flown", "")) == Biomes.SNOW and String(flown.get("nick", "")) == "Аня"
			and int(flown.get("look", 0)) == 5 and flown.get("stats") == {"deaths": 2} and flown.get("dead") == false
			and flown.get("away") == {"at": 5} and not Universe.stub({}, Biomes.SNOW).has("away"), str(flown))
	ok("вселенная: дом поднимает хозяин сервера — процесс биома его не будит",
			Universe.ensure_running(Biomes.MEADOW, 31337, "Игра") == -1 and Universe.spawned.is_empty())
	ok("вселенная: биом, который подняли ради летящего, не засыпает, пока тот не вошёл; после гостя — по сроку сна",
			Universe.sleep_limit(5.0, false) == Universe.ARRIVAL_WAIT and Universe.sleep_limit(5.0, true) == 5.0
			and Universe.sleep_limit(Universe.SLEEP_AFTER, false) == Universe.SLEEP_AFTER
			and Universe.ARRIVAL_WAIT >= float(Voyage.HOP_TRIES) * 6.5)
	Universe.wipe()
	Universe.uname = name_was
	# Экран полёта в пути к серверу биома: мир у клиента ещё прежний (Мурград), а летит он уже туда.
	var hop_was: Dictionary = v._hop
	v._hop = {"to": Biomes.SNOW, "after": false}
	ok("рейс во вселенной: в пути экран полёта называет биом назначения, а не мир отлёта",
			v.flight_line(Voyage.SWAP_AT) == "Летим в «Снег»…", v.flight_line(Voyage.SWAP_AT))
	v._hop = {"to": Biomes.SNOW, "after": true}
	var why: String = "Твой котик в мире «Снег» — летим к нему…"
	ok("вошёл в мир напрямую, а герой живёт в другом биоме: экран полёта весь путь говорит, куда и почему летим",
			v.flight_line(Voyage.SWAP_AT) == why and v.flight_line(Voyage.FLIGHT_TIME + 30.0) == why, v.flight_line(Voyage.SWAP_AT))
	v._hop = hop_was
	ok("обычный полёт: строка прежняя", v.flight_line(0.5) == "Летим в «%s»…" % Biomes.name_of(v.target_biome()),
			v.flight_line(0.5))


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


func _last_note() -> String:
	if UI.hud.notes.is_empty():
		return ""
	return String(UI.hud.notes.back().get("text", ""))
