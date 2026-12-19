extends ScenarioBase
## Мастерская — режим «креатив» (docs/adr/0011-workshop.md, этап М1).
##  * меню: сессия новой мастерской и сессия из занятого слота; слот — названное сохранение;
##  * каталог: в окне рюкзака вместо рецептов — все вещи игры по разделам и «Сырьё»; клик по
##    строке — стопка в рюкзаке, ничего не потрачено; полный рюкзак — на землю ничего не сыплется;
##  * ничего не грозит: урон, падение с высоты, тени, мобы, усталость;
##  * профиль цел: рыбок не дают и не берут, навыки не учат;
##  * карточки заданий молчат, строка смены называет режим;
##  * сохранение помнит режим; обычная игра после мастерской — снова обычная;
##  * пять экранов: восемь значков разделов стоят в окне и друг на друга не лежат, новые
##    подписи не обрезаны.

## Холст и способ управления: [px холста, палец, подпись].
const SCREENS: Array = [[Vector2(1280, 720), false, "монитор 16:9"], [Vector2(1280, 960), false, "монитор 4:3"],
		[Vector2(1600, 720), true, "телефон лёжа 20:9"], [Vector2(1280, 720), true, "телефон лёжа 16:9"],
		[Vector2(1280, 2844), true, "экран стоя"]]
const SLOT: String = "creative_test"

var panel: InventoryPanel = null


func run() -> void:
	panel = UI.panel
	player.invuln = 0.0
	_empty_bag()
	_menu()
	Game.creative = true
	await _catalog()
	await _safe()
	_profile()
	_hud()
	await _screens()
	await _save_load()
	Game.creative = false
	panel._cache_size = -1
	panel.close()
	_empty_bag()
	clear_input()
	finish()


func _frame() -> void:
	panel.queue_redraw()
	await runner.get_tree().process_frame
	await runner.get_tree().process_frame


func _empty_bag() -> void:
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	player.inv.selected = 0


# ------------------------------------------------------------------ МЕНЮ И СЛОТЫ

func _menu() -> void:
	ok("слот мастерской — названное сохранение «Мастерская 2»", Creative.slot(2) == Save.title_slot("Мастерская 2")
			and Creative.slot(2).begins_with(Save.NAMED_PREFIX) and Creative.title(2) == "Мастерская 2", Creative.slot(2))
	var fresh: Dictionary = MainMenu.workshop_session(2, {})
	ok("пустой слот — новая мастерская: одиночная игра, случайный мир, номер слота",
			String(fresh.get("mode", "")) == "single" and int(fresh.get("seed", 0)) == -1 and int(fresh.get("creative", 0)) == 2
			and not fresh.has("load"), str(fresh))
	var kept: Dictionary = MainMenu.workshop_session(3, {"slot": Creative.slot(3), "seed": 777, "ok": true})
	ok("занятый слот — продолжить: мир из файла", String(kept.get("load", "")) == Creative.slot(3)
			and int(kept.get("seed", 0)) == 777 and int(kept.get("creative", 0)) == 3, str(kept))
	# Занятый слот называет край и номер мира (#1523): их можно повторить в новой мастерской.
	ok("строка слота: пустой — «новая», занятый — край и номер мира", MainMenu.workshop_row_text(1, {}).contains("Мастерская 1 — новая")
			and MainMenu.workshop_row_text(1, {"time": 0, "seed": 4242, "biome": "snow"}) == "Мастерская 1 · Снег · мир № 4242"
			and MainMenu.workshop_row_text(1, {"time": 0, "seed": 7}) == "Мастерская 1 · Мурград · мир № 7",
			MainMenu.workshop_row_text(1, {"time": 0, "seed": 4242, "biome": "snow"}))
	ok("обычная игра — не мастерская", not Game.creative and not WorldPack.peaceful)


# ------------------------------------------------------------------ КАТАЛОГ

func _catalog() -> void:
	ok("мастерская включена: правила мира без опасностей", Game.creative and WorldPack.peaceful)
	player.inv.add(IDs.I.STONE, 5)
	panel._cache_size = -1
	panel.open(player)
	await _frame()
	var rows: Array = panel._recipes("hand")
	var by_id: Dictionary = {}
	var twice: Array = []
	for r in rows:
		if by_id.has(int(r["out"])):
			twice.append(DB.item_name(int(r["out"])))
		by_id[int(r["out"])] = r
	var missing: Array = []
	var extra: Array = []
	for id in DB.item_defs.keys():
		var want: bool = not DB.item_legacy(int(id)) and not Balance.rented(int(id)) and int(id) != IDs.I.LOOT_BAG \
				and int(id) != IDs.I.NONE
		if want and not by_id.has(int(id)):
			missing.append(DB.item_name(int(id)))
		if not want and by_id.has(int(id)):
			extra.append(DB.item_name(int(id)))
	ok("в окне рюкзака — каталог: каждая вещь игры по разу, без снятых, прокатных и служебных",
			rows.size() > DB.recipes.size() and twice.is_empty() and missing.is_empty() and extra.is_empty(),
			"строк %d; нет: %s; лишние: %s; дважды: %s" % [rows.size(), ", ".join(PackedStringArray(missing.slice(0, 5))),
			", ".join(PackedStringArray(extra.slice(0, 5))), ", ".join(PackedStringArray(twice.slice(0, 5)))])
	ok("в каталоге и то, что делают лапками (сундук), и сырьё (уголь, железная руда)", by_id.has(IDs.I.CHEST)
			and by_id.has(IDs.I.COAL) and by_id.has(IDs.I.IRON_ORE) and by_id.has(IDs.I.RAINBOW_CORE))
	var cats: Array = panel.cat_list()
	ok("разделы каталога: «Всё», шесть разделов рецептов и «Сырьё»", cats == [CraftCats.ALL, CraftCats.BASE, CraftCats.BEAMS,
			CraftCats.LOGIC, CraftCats.FARM, CraftCats.WORM, CraftCats.RESORT, CraftCats.RAW], str(cats))
	# Клик по первой строке: стопка в рюкзаке, камень не потрачен.
	var first: Dictionary = panel.listed()[0]
	panel.scroll = 0
	panel._click(panel._recipe_row_rect(0).get_center(), false)
	var got: int = player.inv.count_of(int(first["out"]))
	ok("клик по строке — стопка в рюкзаке, ничего не потрачено", got == int(first["amount"]) and got == Creative.batch(int(first["out"]))
			and player.inv.count_of(IDs.I.STONE) == 5 and panel.last_feedback.begins_with("В рюкзаке: "),
			"%s ×%d; «%s»" % [DB.item_name(int(first["out"])), got, panel.last_feedback])
	# Раздел «Сырьё»: только то, чего нет в рецептах; уголь берётся стопкой.
	panel._click(panel._cat_rect(cats.find(CraftCats.RAW)).get_center(), false)
	var raw: Array = panel.listed()
	var only_raw: bool = not raw.is_empty()
	var coal_at: int = -1
	for k in raw.size():
		if not DB.find_recipe_for(int(raw[k]["out"])).is_empty():
			only_raw = false
		if int(raw[k]["out"]) == IDs.I.COAL:
			coal_at = k
	panel.scroll = clampi(coal_at, 0, panel._max_scroll())
	await _frame()
	panel._click(panel._recipe_row_rect(coal_at - panel.scroll).get_center(), false)
	ok("раздел «Сырьё» — только то, что лапками не делают; уголь берётся стопкой", panel.cat == CraftCats.RAW and only_raw
			and coal_at >= 0 and player.inv.count_of(IDs.I.COAL) == Creative.batch(IDs.I.COAL),
			"строк %d, угля %d" % [raw.size(), player.inv.count_of(IDs.I.COAL)])
	# Полный рюкзак: вещей в мастерской сколько угодно — под ноги ничего не сыплется.
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new(IDs.I.STONE, DB.item_max_stack(IDs.I.STONE))
	var lying: int = _items_around()
	panel._click(panel._recipe_row_rect(0).get_center(), false)
	ok("рюкзак полон — окно говорит об этом, под ноги ничего не падает", panel.last_feedback.begins_with("Рюкзак полон")
			and _items_around() == lying, panel.last_feedback)
	_empty_bag()
	panel.set_cat(CraftCats.ALL)
	panel.close()


func _items_around() -> int:
	var n: int = 0
	for host in [get_tree().current_scene, World]:
		for c in host.get_children():
			if c is ItemEntity and not c.is_queued_for_deletion():
				n += 1
	return n


# ------------------------------------------------------------------ НИЧЕГО НЕ ГРОЗИТ

func _safe() -> void:
	player.hp = player.max_hp()
	var hp0: float = player.hp
	player.damage(40.0, Vector2.ZERO, "lava")
	ok("урон героя в мастерской не берёт", is_equal_approx(player.hp, hp0) and not player.dead, "%.0f → %.0f" % [hp0, player.hp])
	ok("правила: падение без урона, ночь без теней, мобов нет, усталость не копится", is_zero_approx(WorldPack.fall_damage())
			and is_zero_approx(WorldPack.night_danger()) and not WorldPack.mob_on("ninja") and not WorldPack.mob_on("worm")
			and not WorldPack.mob_on("giant") and not WorldPack.mob_on("birds") and is_zero_approx(WorldPack.fatigue())
			and not Game.fatigue_on())
	# Настоящее падение с тридцати клеток над коридором базы.
	var row: int = stand_in_corridor(2)
	var cell: Vector2i = World.world_to_cell(player.global_position)
	for y in range(cell.y - 31, cell.y):
		World.set_tile(cell.x, y, IDs.T.AIR)
	player.global_position = World.cell_to_world(Vector2i(cell.x, cell.y - 30))
	player.vel = Vector2.ZERO
	player.on_ground = false
	await wait(0.1)
	var landed: bool = await wait_until(func() -> bool: return player.on_ground, 6.0)
	ok("упал с тридцати клеток — цел", landed and is_equal_approx(player.hp, hp0) and not player.dead and row > 0,
			"здоровье %.0f" % player.hp)
	# В обычной игре тот же удар бьёт: защита — режим, а не случайность.
	Game.creative = false
	player.invuln = 0.0
	player.damage(10.0, Vector2.ZERO, "test")
	var hurt: bool = player.hp < hp0
	player.hp = hp0
	player.invuln = 0.0
	Game.creative = true
	ok("в обычной игре тот же удар бьёт", hurt)


# ------------------------------------------------------------------ ПРОФИЛЬ

func _profile() -> void:
	var fish_flag: bool = Game.fish_in_scenario
	Game.fish_in_scenario = true
	var fish0: int = Profile.read_fish()
	Game.fish_local(5)
	var same: bool = Profile.read_fish() == fish0
	Game.creative = false
	Game.fish_local(5)
	var paid: bool = Profile.read_fish() == fish0 + 5
	Profile.spend_fish(5)
	Game.creative = true
	UI.hud.clear_notes()
	ok("рыбок мастерская не даёт (а обычная игра — даёт)", same and paid and Profile.read_fish() == fish0,
			"было %d, стало %d" % [fish0, Profile.read_fish()])
	var skills0: int = Profile.read_skills()
	var why: String = Skills.buy("hp", 99)
	ok("навыки в мастерской не учат: профиль цел", why.contains("мастерск") and Profile.read_skills() == skills0
			and Profile.read_fish() == fish0, why)
	Game.fish_in_scenario = fish_flag


# ------------------------------------------------------------------ HUD

func _hud() -> void:
	var hud: HUD = UI.hud
	var far: Vector2 = player.global_position + Vector2(40.0 * float(World.TILE), 0.0)
	var line0: String = hud.guide_line
	var hidden0: bool = Game.help_hidden
	hud._set_card("Собери брёвна для склада", 4, 6, IDs.I.LOG, far)
	ok("карточка задания в мастерской молчит", hud.card_text == "", hud.card_text)
	ok("стрелки к цели у края экрана в мастерской нет", hud.card_at == Vector2.INF and hud.card_icon < 0 and hud.card_need == 0,
			"цель %s, значок %d" % [str(hud.card_at), hud.card_icon])
	# Кнопка «?» зовёт помощь по лагерю: в мастерской её нет, даже когда шаг помощи есть.
	hud.guide_line = "Поставь дверь"
	Game.help_hidden = true
	ok("кнопки помощи «?» в мастерской нет", not hud._workshop_available() and not hud._guide_owns_card())
	ok("строка смены называет режим", hud.day_label().begins_with("Мастерская — "), hud.day_label())
	var long_lines: Array = []
	for touch in [false, true]:
		for line in Creative.intro(touch):
			if String(line).length() > HUD.NOTE_LONG:
				long_lines.append(line)
	ok("вступление мастерской — короткие строки: лента покажет их все разом, без «…»", Creative.intro(false).size() == 4
			and Creative.intro(true).size() == 4 and long_lines.is_empty(), str(long_lines))
	Game.creative = false
	hud._set_card("Собери брёвна для склада", 4, 6, IDs.I.LOG, far)
	var card: bool = hud.card_text != "" and hud.day_label().begins_with("День ") and hud.card_at == far \
			and hud.card_icon == IDs.I.LOG
	hud._set_card("", 0, 0, IDs.I.NONE, Vector2.INF)
	hud.guide_line = line0
	Game.help_hidden = hidden0
	Game.creative = true
	ok("в обычной игре карточка, стрелка к цели и «День N» на месте", card)


# ------------------------------------------------------------------ ЭКРАНЫ

func _screens() -> void:
	var row: int = stand_in_corridor(1) - 1
	var box: Chest = put_machine("Chest", Vector2i(World.beacon_cell.x + 3, row), 0) as Chest
	var touch0: bool = UI.touch_on
	var fails: Array = []
	var seen: int = 0
	var labels: int = 0
	_empty_bag()
	for screen in SCREENS:
		UI.touch_on = bool(screen[1])
		UI.force_canvas = screen[0]
		for with_chest in [false, true]:
			var label: String = "%s%s" % [screen[2], ", сундук" if with_chest else ""]
			if with_chest:
				panel.open_chest(player, box)
			else:
				panel.open(player)
			panel.set_cat(CraftCats.ALL)
			await _frame()
			if panel.recipe_rows() == 0 or not panel.cats_on():
				continue   # телефон лёжа с сундуком: под ним нет места списку или полосе
			seen += 1
			var n: int = panel.cat_list().size()
			if n != CraftCats.COUNT + 1:
				fails.append("%s: разделов %d" % [label, n])
				continue
			var win: Rect2 = Rect2(panel._panel_pos(), panel._panel_size()).grow(0.5)
			for k in n:
				var a: Rect2 = panel._cat_rect(k)
				if a.size.x < 30.0 - 0.5 or a.size.y < (44.0 if UI.touch_on else 28.0) - 0.5:
					fails.append("%s: значок %d мал (%s)" % [label, k, str(a.size)])
				if not win.encloses(a):
					fails.append("%s: значок %d за краем окна" % [label, k])
				for j in range(k + 1, n):
					if a.intersection(panel._cat_rect(j)).get_area() > 1.0:
						fails.append("%s: значки %d и %d налезают" % [label, k, j])
				for r in panel.recipe_rows():
					if a.intersection(panel._recipe_row_rect(r)).get_area() > 1.0:
						fails.append("%s: значок %d лежит на строке %d" % [label, k, r])
			# Новые подписи мастерской — целиком.
			panel.mouse_pos = Vector2(-1, -1)
			panel.text_audit = []
			await _frame()
			var entries: Array = panel.text_audit
			panel.text_audit = null
			for e in entries:
				var full: String = String(e["full"])
				if full.begins_with("МАСТЕРСКАЯ") or full == "стопка в рюкзак — даром" or full.begins_with("Всё открыто") \
						or full.contains("стопка твоя") or full.contains("стопка в рюкзак."):
					labels += 1
					if String(e["text"]) != full:
						fails.append("%s: «%s» обрезано до «%s»" % [label, full, e["text"]])
			# Тап по «Сырью» выбирает раздел.
			panel._click(panel._cat_rect(n - 1).get_center(), false)
			if panel.cat != CraftCats.RAW:
				fails.append("%s: тап по значку «Сырьё» раздел не выбрал" % label)
			panel.set_cat(CraftCats.ALL)
	ok("пять экранов: восемь значков разделов в окне, не лежат друг на друге и на строках; подписи мастерской целы",
			fails.is_empty() and seen >= 7 and labels >= seen * 2, "раскладок %d, подписей %d; %s" % [seen, labels,
			"; ".join(PackedStringArray(fails.slice(0, 5)))])
	UI.force_canvas = Vector2.ZERO
	UI.touch_on = touch0
	panel.close()
	remove_machine(box.cell)


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func _save_load() -> void:
	ok("мастерская сохранена", Save.save_game(SLOT), Save.last_error)
	var info: Dictionary = Save.slot_info(SLOT)
	ok("меню видит, что это мастерская, и хосту её не предложит", bool(info.get("creative", false))
			and MainMenu.save_row_text(info).contains("мастерская"), MainMenu.save_row_text(info))
	Game.creative = false
	ok("загрузка вернула режим: мастерская, правила без опасностей", Save.load_game(SLOT) and Game.creative and WorldPack.peaceful)
	await wait(0.2)
	Game.creative = false
	ok("обычная игра сохранена", Save.save_game(SLOT), Save.last_error)
	Game.creative = true
	ok("загрузка обычной игры после мастерской — обычная игра", Save.load_game(SLOT) and not Game.creative and not WorldPack.peaceful
			and not bool(Save.slot_info(SLOT).get("creative", true)))
	await wait(0.2)
	Save.remove(SLOT)
	Game.creative = true
	Game.reset_run()
	ok("новый забег — не мастерская", not Game.creative and not WorldPack.peaceful)
