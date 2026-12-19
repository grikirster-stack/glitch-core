extends ScenarioBase
## Мастерская, этап М4 (docs/adr/0011-workshop.md): холсты и «Играть на этой карте».
##  * холст «ровная площадка» — файл мира без ошибок и предупреждений; мир на нём ровный, без
##    пещер и руды, леса впятеро меньше, лагерь и Мурград на месте; обычный мир после него —
##    снова с холмами;
##  * сессия новой мастерской несёт холст, сессия занятого слота — нет (мир уже есть);
##  * пауза: в мастерской на месте «Навыков котика» — «Играть на этой карте», в игре — наоборот;
##  * «Играть на этой карте»: мастерская остаётся в своём слоте как была (режим, рюкзак, часы),
##    игра идёт дальше в сохранении «Моя карта» — обычная: смена первая, утро, рюкзак стартовый,
##    полёта и остановленных часов нет, постройки на месте; вторая карта — «Моя карта 2»;
##    из обычной игры кнопка ничего не делает.

const WORKSHOP: int = 3

var _slot0: String = ""
var _title0: String = ""


func run() -> void:
	player.invuln = 1.0e9
	clear_input()
	_slot0 = Save.slot
	_title0 = Save.title
	_canvas_text()
	_sessions()
	await _flat_world()
	_pause_button()
	await _play_map()
	Save.slot = _slot0
	Save.title = _title0
	Game.creative = false
	clear_input()
	finish()


# ------------------------------------------------------------------ ХОЛСТ

func _canvas_text() -> void:
	var r: Dictionary = WorldPack.parse(Creative.canvas_text("flat"))
	ok("холст «ровная площадка» — файл мира без ошибок и предупреждений", bool(r.get("ok", false))
			and (r.get("errors", []) as Array).is_empty() and (r.get("warnings", []) as Array).is_empty()
			and Creative.canvas_text("world") == "", "%s %s" % [str(r.get("errors", [])), str(r.get("warnings", []))])
	ok("холсты листаются по кругу, у каждого есть имя и пояснение", Creative.next_canvas("world") == "flat"
			and Creative.next_canvas("flat") == "world" and Creative.CANVAS_NAMES.size() == Creative.CANVASES.size()
			and Creative.CANVAS_ABOUT.size() == Creative.CANVASES.size())


func _sessions() -> void:
	var flat: Dictionary = MainMenu.workshop_session(2, {}, "flat")
	var plain: Dictionary = MainMenu.workshop_session(2, {}, "world")
	var kept: Dictionary = MainMenu.workshop_session(2, {"slot": Creative.slot(2), "seed": 5, "ok": true}, "flat")
	ok("сессия новой мастерской несёт холст; у обычного мира и у занятого слота ключа нет",
			String(flat.get("canvas", "")) == "flat" and int(flat.get("creative", 0)) == 2 and not flat.has("load")
			and not plain.has("canvas") and not kept.has("canvas") and String(kept.get("load", "")) == Creative.slot(2),
			"%s | %s | %s" % [str(flat), str(plain), str(kept)])
	# Край и номер мира новой карты (#1523): новая мастерская начинается в выбранном краю, мир из
	# файла — в своём (край придёт из файла), Мурграду ключ не нужен.
	var snow: Dictionary = MainMenu.workshop_session(2, {}, "world", Biomes.SNOW, 4242)
	var bones_kept: Dictionary = MainMenu.workshop_session(2, {"slot": Creative.slot(2), "seed": 5, "ok": true}, "world",
			Biomes.BONES, 7)
	var meadow: Dictionary = MainMenu.workshop_session(2, {}, "world", Biomes.MEADOW, 12)
	var play_snow: Dictionary = {"mode": "single", "seed": 9, "biome": Biomes.SNOW}
	ok("новая мастерская: край и номер в сессии, main.gd начинает мир в этом краю; занятый слот, Мурград и обычная игра — нет",
			Creative.start_biome(snow) == Biomes.SNOW and int(snow.get("seed", 0)) == 4242
			and Creative.start_biome(bones_kept) == "" and int(bones_kept.get("seed", 0)) == 5 and not bones_kept.has("biome")
			and Creative.start_biome(meadow) == "" and not meadow.has("biome") and int(meadow.get("seed", 0)) == 12
			and Creative.start_biome(play_snow) == "",
			"%s | %s | %s" % [str(snow), str(bones_kept), str(meadow)])
	var numbers: Dictionary = {}
	for k in 40:
		numbers[Creative.random_seed()] = true
	var in_range: bool = true
	for n in numbers:
		in_range = in_range and int(n) >= 1 and int(n) <= Creative.SEED_MAX
	ok("номер мира: случайный — до пяти цифр и разный; из поля — число как есть, слово — свой номер, пусто — случайный",
			in_range and numbers.size() >= 30 and Creative.seed_from(" 4242 ") == 4242 and Creative.seed_from("котик") >= 0
			and Creative.seed_from("котик") == Creative.seed_from("котик") and Creative.seed_from("") >= 1,
			"%d разных" % numbers.size())
	var flat_snow: Dictionary = WorldPack.parse(Creative.canvas_text("flat", Biomes.SNOW))
	var flat_pack: Dictionary = flat_snow.get("pack", {})
	ok("ровная площадка выбранного края: файл мира без ошибок, край — Снег", bool(flat_snow.get("ok", false))
			and String((flat_pack.get("world", {}) as Dictionary).get("biome", "")) == Biomes.SNOW
			and (flat_snow.get("warnings", []) as Array).is_empty(), str(flat_snow.get("warnings", [])))
	ok("край по кругу: все восемь краёв и снова Мурград", Creative.next_biome(Biomes.MEADOW) == Biomes.SNOW
			and Creative.next_biome(Biomes.BONES) == Biomes.MEADOW and Creative.next_biome("нет такого") == Biomes.SNOW)


## Перепись мира: разных высот поверхности, пустых клеток в породе, клеток руды и растений
## (деревья в этой игре — растения, а не клетки).
func _census() -> Dictionary:
	var heights: Dictionary = {}
	for x in World.W:
		heights[World.surface[x]] = true
	var air: int = 0
	var ore: int = 0
	for x in World.W:
		for y in range(World.surface[x] + 7, World.H - 4):
			var t: int = World.get_tile(x, y)
			if t == IDs.T.AIR:
				air += 1
			elif t == IDs.T.COAL_ORE or t == IDs.T.COPPER_ORE or t == IDs.T.IRON_ORE:
				ore += 1
	# Лес — сакуры, яблони, пальмы, ёлки и грибы-великаны. Каучук, колоски и гнёзда у лагеря
	# растут по сюжету и от густоты леса не зависят.
	var trees: int = 0
	for p in World.plants:
		if is_instance_valid(p) and (p as Plant).alive and ["sakura", "apple", "palm", "spruce", "mushroom"].has((p as Plant).kind):
			trees += 1
	return {"heights": heights.size(), "air": air, "ore": ore, "trees": trees}


func _flat_world() -> void:
	var sd: int = World.world_seed
	var normal: Dictionary = _census()
	# Мастерская в Снегу (#1523): main.gd ставит край до постройки мира — мир снежный, а строка
	# ленты редактора называет край и номер.
	World.biome = Biomes.SNOW
	regen_world(4242)
	await wait(0.2)
	# Снежный мир узнаём по лесу: в Снегу растут ёлочки, сакур и яблонь луга там нет.
	var firs: int = 0
	var meadow_trees: int = 0
	for p in World.plants:
		if not is_instance_valid(p) or not (p as Plant).alive:
			continue
		if (p as Plant).kind == "spruce":
			firs += 1
		elif ["sakura", "apple"].has((p as Plant).kind):
			meadow_trees += 1
	var line: String = Creative.world_line()
	ok("мир мастерской в Снегу: край — Снег, растут ёлочки, лента называет край и номер",
			World.world_seed == 4242 and World.biome == Biomes.SNOW and firs > 0 and line == "Край: Снег · мир № 4242",
			"ёлочек %d, деревьев луга %d; «%s»" % [firs, meadow_trees, line])
	World.biome = Biomes.MEADOW
	regen_world(sd)
	await wait(0.2)
	var err: String = WorldPack.apply_text(Creative.canvas_text("flat"))
	regen_world(sd)
	await wait(0.2)
	var flat: Dictionary = _census()
	# Леса почти нет: на холсте остаются деревья у лагеря и в Мурграде (около пяти). В обычном
	# мире деревьев не меньше World.TREES_MIN (22): на сиде, где их ровно столько, «впятеро
	# меньше» не выходило бы — сравниваем вчетверо.
	ok("ровная площадка: поверхность ровная, пещер и руды нет, леса почти нет — а лагерь и Мурград на месте",
			err == "" and int(flat["heights"]) <= 3 and int(flat["ore"]) == 0 and int(flat["air"]) * 10 < int(normal["air"])
			and int(flat["trees"]) * 4 <= int(normal["trees"]) and World.beacon_cell.x > 0 and World.village_cell.x >= 0,
			"обычный %s, ровный %s" % [str(normal), str(flat)])
	WorldPack.clear()
	regen_world(sd)
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	await wait(0.3)
	var back: Dictionary = _census()
	ok("обычный мир после холста — снова с холмами, пещерами и рудой", not WorldPack.active() and back == normal,
			"было %s, стало %s" % [str(normal), str(back)])


# ------------------------------------------------------------------ ПАУЗА

func _pause_button() -> void:
	var pm: PauseMenu = UI.pause
	pm.refresh()
	var plain: bool = pm.skills_button.visible and not pm.play_map_button.visible
	Game.creative = true
	pm.refresh()
	var shop: bool = pm.play_map_button.visible and not pm.skills_button.visible and not pm.play_map_button.disabled
	Game.creative = false
	pm.refresh()
	ok("пауза: в мастерской на месте «Навыков котика» — «Играть на этой карте», в игре — наоборот", plain and shop
			and pm.play_map_button.get_parent() == pm.skills_button.get_parent()
			and pm.play_map_button.text == "Играть на этой карте")


# ------------------------------------------------------------------ «ИГРАТЬ НА ЭТОЙ КАРТЕ»

func _wipe_slots() -> void:
	for s in [Creative.slot(WORKSHOP), Save.title_slot(Creative.MAP_TITLE), Save.title_slot("%s 2" % Creative.MAP_TITLE)]:
		for b in Save.park_biomes(s):
			Save.remove("%s@%s" % [s, b])
		Save.remove(s)
		SaveHistory.clear(s)


func _play_map() -> void:
	_wipe_slots()
	# Как main.gd для «Мастерская 3 — новая».
	Game.creative = true
	Save.slot = Creative.slot(WORKSHOP)
	Save.title = Creative.title(WORKSHOP)
	var floor_row: int = stand_in_corridor(4)
	var row: int = floor_row - 1
	var px: int = World.world_to_cell(player.global_position).x
	var stone: Vector2i = Vector2i(px + 2, row)
	var chest_cell: Vector2i = Vector2i(px + 4, row)
	World.set_tile(stone.x, stone.y, IDs.T.STONE)
	put_machine("Chest", chest_cell, 0)
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	player.inv.add(IDs.I.RAINBOW_CORE, 1)
	player.inv.add(IDs.I.STONE, 50)
	Game.day_number = 7
	Game.set_clock(Creative.CLOCK_NIGHT)
	player.set_flying(true)
	await wait(0.2)
	var title: String = Creative.play_map(player, get_tree().current_scene)
	await wait(0.3)
	ok("«Играть на этой карте»: игра идёт дальше в сохранении «Моя карта»", title == Creative.MAP_TITLE
			and Save.title == title and Save.slot == Save.title_slot(title), "«%s»; %s" % [title, Save.last_error])
	ok("это обычная игра: смена первая, утро, часы идут, полёта и мирных правил нет", not Game.creative
			and not WorldPack.peaceful and Game.day_number == 1 and not Game.is_night()
			and Game.clock_mode == Creative.CLOCK_RUN and not player.flying, "смена %d, %s" % [Game.day_number, Game.phase_name()])
	ok("постройки на месте, рюкзак — стартовый: вещи из мастерской в игру не вынести",
			World.get_tile(stone.x, stone.y) == IDs.T.STONE and World.machines.get(chest_cell) is Chest
			and player.inv.count_of(IDs.I.RAINBOW_CORE) == 0 and player.inv.count_of(IDs.I.STONE) < 50
			and player.inv.count_of(IDs.I.LOG) == Balance.STARTER_LOG,
			"ядер %d, камня %d, брёвен %d" % [player.inv.count_of(IDs.I.RAINBOW_CORE), player.inv.count_of(IDs.I.STONE),
			player.inv.count_of(IDs.I.LOG)])
	var shop: Dictionary = Save.slot_info(Creative.slot(WORKSHOP))
	var game: Dictionary = Save.slot_info(Save.title_slot(title))
	ok("в файлах: мастерская осталась мастерской, «Моя карта» — обычная игра, смена 1 — её можно открыть друзьям",
			bool(shop.get("ok", false)) and bool(shop.get("creative", false)) and bool(game.get("ok", false))
			and not bool(game.get("creative", true)) and int(game.get("day", 0)) == 1
			and MainMenu.save_row_text(game).begins_with("«%s»" % title) and not MainMenu.save_row_text(game).contains("мастерская"),
			MainMenu.save_row_text(game).replace("\n", " | "))
	# Карта нарисована руками: по номеру мира такой же не открыть (ADR-023).
	var game_file: Dictionary = Save.decode(FileAccess.get_file_as_bytes(Save.path_for(Save.title_slot(title))))
	ok("игра на карте помечена «нарисована руками»: журнал номер мира не называет, пометка лежит в файле",
			Game.handmade and UI.journal.world_number() < 0 and bool((game_file.get("game", {}) as Dictionary).get("handmade", false))
			and not bool((Save.decode(FileAccess.get_file_as_bytes(Save.path_for(Creative.slot(WORKSHOP)))).get("game", {}) as Dictionary).get("handmade", true)))
	# Из обычной игры кнопка ничего не делает.
	var again: String = Creative.play_map(player, get_tree().current_scene)
	ok("из обычной игры «Играть на этой карте» ничего не делает", again == "" and Save.title == title
			and not Save.exists(Save.title_slot("%s 2" % Creative.MAP_TITLE)), Save.last_error)
	# Мастерская — как была: режим, рюкзак с ядром, остановленная ночь.
	var loaded: bool = Save.load_game(Creative.slot(WORKSHOP))
	Save.slot = Creative.slot(WORKSHOP)
	Save.title = Creative.title(WORKSHOP)
	await wait(0.3)
	ok("мастерская осталась как была: режим, ядро в рюкзаке, седьмая смена, остановленная ночь", loaded and Game.creative
			and player.inv.count_of(IDs.I.RAINBOW_CORE) == 1 and player.inv.count_of(IDs.I.STONE) == 50
			and Game.day_number == 7 and Game.clock_mode == Creative.CLOCK_NIGHT and Game.is_night(),
			"ядер %d, смена %d" % [player.inv.count_of(IDs.I.RAINBOW_CORE), Game.day_number])
	# Вторая карта из той же мастерской — под своим названием.
	var second: String = Creative.play_map(player, get_tree().current_scene)
	await wait(0.2)
	ok("вторая карта из той же мастерской — «Моя карта 2», первая цела", second == "%s 2" % Creative.MAP_TITLE
			and Save.exists(Save.title_slot(title)) and Save.exists(Save.title_slot(second)) and not Game.creative, second)
	# Уборка.
	remove_machine(chest_cell)
	World.set_tile(stone.x, stone.y, IDs.T.AIR)
	_wipe_slots()
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
