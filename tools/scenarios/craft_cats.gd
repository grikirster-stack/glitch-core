extends ScenarioBase
## Разделы списка рецептов в окне «Рюкзак и крафт» (CraftCats). Владелец, декабрь 2026: «список
## крафта очень длинный, надо сделать категории, чтоб иметь быстрый доступ».
##  * каждый рецепт записан в раздел; у раздела — имя, пояснение и значок из него самого;
##  * сундук показан и в «Хозяйстве» (CraftCats.ALSO): там он первой строкой, в «Основе» — тоже,
##    в «Всё» — один раз; раздела ALSO не создаёт (значки встают по своим рецептам — порог ниже);
##  * рецептов мало — разделов нет, окно как было;
##  * рецептов больше CATS_FROM — над списком значки: «Всё» и разделы, где есть рецепты;
##    предметы попадают в руки по одному — разделы встают ровно на этом пороге;
##  * клик по значку — в списке рецепты раздела, с начала; шапка и подпись называют раздел;
##    подсказка значка — имя и сколько рецептов; рецепт из раздела делается кликом;
##  * подсветка рецепта из другого раздела (карточка «Сделай …») возвращает «Всё»; окно помнит
##    раздел, пока игра открыта;
##  * пять экранов, с сундуком и без: значки в окне и не лежат на кнопках, ячейках, строках и
##    чужих подписях, свои подписи в рамках; на ПК и на телефоне лёжа строк в списке столько
##    же, сколько без разделов, полоса над списком стоит ровно одну; тап выбирает раздел;
##    на ПК длинная строка обратной связи («Не хватает: … — как добыть») не обрезана и не
##    ложится на подписи под списком;
##  * телефон лёжа с открытым сундуком: полоса встаёт, только пока списку остаётся две
##    строки, — иначе в списке все рецепты, а раздел окно помнит.

## Холст и способ управления: [px холста, палец, подпись].
const SCREENS: Array = [[Vector2(1280, 720), false, "монитор 16:9"], [Vector2(1280, 960), false, "монитор 4:3"],
		[Vector2(1600, 720), true, "телефон лёжа 20:9"], [Vector2(1280, 720), true, "телефон лёжа 16:9"],
		[Vector2(1280, 2844), true, "экран стоя"]]

var panel: InventoryPanel = null
var _per: Dictionary = {}


func run() -> void:
	panel = UI.panel
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	_tables()
	await _few()
	_unlock_all()
	await _on_desk()
	await _screens()
	panel.close()
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	await wait(0.1)
	finish()


func _frame() -> void:
	panel.queue_redraw()
	await runner.get_tree().process_frame
	await runner.get_tree().process_frame


# ------------------------------------------------------------------ ТАБЛИЦЫ

func _tables() -> void:
	var stray: Array = []
	for r in DB.recipes:
		var out: int = int(r["out"])
		if not CraftCats.known(out):
			stray.append(DB.item_name(out))
		_per[CraftCats.of(out)] = int(_per.get(CraftCats.of(out), 0)) + 1
	ok("каждый рецепт записан в раздел (CraftCats.OF)", stray.is_empty(), ", ".join(PackedStringArray(stray)))
	# Рецепт, показанный ещё в одном разделе (CraftCats.ALSO), в том разделе тоже считается.
	var also_bad: Array = []
	for id in CraftCats.ALSO:
		for c in CraftCats.ALSO[id]:
			if int(c) == CraftCats.of(int(id)) or DB.find_recipe_for(int(id)).is_empty():
				also_bad.append(DB.item_name(int(id)))
			_per[int(c)] = int(_per.get(int(c), 0)) + 1
	ok("сундук — своим разделом в «Основе», показан и в «Хозяйстве»; в ALSO нет своего раздела и вещей без рецепта",
			CraftCats.of(IDs.I.CHEST) == CraftCats.BASE and CraftCats.in_cat(IDs.I.CHEST, CraftCats.FARM)
			and CraftCats.in_cat(IDs.I.CHEST, CraftCats.BASE) and not CraftCats.in_cat(IDs.I.CHEST, CraftCats.BEAMS)
			and also_bad.is_empty(), ", ".join(PackedStringArray(also_bad)))
	var ghost: Array = []
	for id in CraftCats.OF:
		if DB.find_recipe_for(int(id)).is_empty():
			ghost.append(DB.item_name(int(id)))
	ok("в таблице разделов нет предметов без рецепта", ghost.is_empty(), ", ".join(PackedStringArray(ghost)))
	var bad: Array = []
	for c in range(1, CraftCats.COUNT):
		if int(_per.get(c, 0)) < 2 or CraftCats.of(int(CraftCats.ICONS[c])) != c or not CraftCats.known(int(CraftCats.ICONS[c])) \
				or String(CraftCats.NAMES[c]) == "" or String(CraftCats.ABOUT[c]) == "":
			bad.append(String(CraftCats.NAMES[c]))
	ok("у каждого раздела — имя, пояснение, значок из него самого и хотя бы два рецепта", bad.is_empty()
			and CraftCats.NAMES.size() == CraftCats.COUNT and CraftCats.ABOUT.size() == CraftCats.COUNT
			and CraftCats.ICONS.size() == CraftCats.COUNT, ", ".join(PackedStringArray(bad)))


# ------------------------------------------------------------------ ПОРОГ

func _few() -> void:
	# В руках ещё ничего не было — в списке только рецепты без условий. (В обычной игре
	# стартовый набор открывает 13 рецептов: разделы там видны с первой минуты.)
	player.inv.seen_items.clear()
	panel._cache_size = -1
	panel.open(player)
	await _frame()
	var all: Array = panel._recipes("hand")
	ok("пока рецептов не больше %d — разделов нет, список как был" % InventoryPanel.CATS_FROM,
			all.size() <= InventoryPanel.CATS_FROM and not panel.cats_on() and panel.cat_list().is_empty()
			and is_zero_approx(panel._cat_band()) and panel.listed() == all and panel.cat == CraftCats.ALL,
			"рецептов %d: %s" % [all.size(), ", ".join(PackedStringArray(all.map(func(r): return DB.item_name(int(r["out"])))))])
	# Предметы попадают в руки по одному: разделы встают над списком ровно тогда, когда
	# рецептов стало больше порога (и они не в одном разделе), и больше не пропадают.
	var first: int = -1
	var wrong: Array = []
	for r in DB.recipes:
		var ids: Array = [int(r["out"])]
		ids.append_array(r["in"].keys())
		for id in ids:
			if not player.inv.mark_seen(int(id)):
				continue
			var now: Array = panel._recipes("hand")
			var parts: Dictionary = {}
			for q in now:
				parts[CraftCats.of(int(q["out"]))] = true
			var on: bool = panel.cats_on()
			if on != (now.size() > InventoryPanel.CATS_FROM and parts.size() >= 2) or (on and panel.cat_list().size() != parts.size() + 1):
				wrong.append("%d рецептов в %d разделах — значков %d" % [now.size(), parts.size(), panel.cat_list().size()])
			if on and first < 0:
				first = now.size()
	UI.hud.clear_notes()
	ok("разделы встают над списком, когда рецептов стало больше %d, — по значку на раздел с рецептами" % InventoryPanel.CATS_FROM,
			wrong.is_empty() and first > InventoryPanel.CATS_FROM,
			"впервые при %d рецептах; %s" % [first, "; ".join(PackedStringArray(wrong.slice(0, 3)))])
	panel.close()


func _unlock_all() -> void:
	for r in DB.recipes:
		player.inv.mark_seen(int(r["out"]))
		for id in r["in"].keys():
			player.inv.mark_seen(int(id))
	for i in Game.blueprint_total():
		Game.give_next_blueprint()
	panel._cache_size = -1
	UI.hud.clear_notes()


## Сколько строк было бы в списке без разделов (кадр со своим списком строк разделов не рисует).
func _plain_rows() -> int:
	panel._shot_rows = panel._recipes("hand")
	var n: int = panel.recipe_rows()
	panel._shot_rows = null
	return n


# ------------------------------------------------------------------ ПК

func _on_desk() -> void:
	panel.open(player)
	await _frame()
	var all: Array = panel._recipes("hand")
	var cats: Array = panel.cat_list()
	# «Расколдунчик» открыт только заколдованному (ADR-029 § 24): его строк здесь нет.
	var open_to_cat: int = DB.recipes.size() - PotionMix.CURES.size()
	ok("рецептов больше десяти — над списком разделы: «Всё» и все шесть", all.size() == open_to_cat and panel.cats_on()
			and cats == [CraftCats.ALL, CraftCats.BASE, CraftCats.BEAMS, CraftCats.LOGIC, CraftCats.FARM, CraftCats.WORM,
			CraftCats.RESORT] and panel.listed() == all, "рецептов %d, разделов %d" % [all.size(), cats.size()])
	ok("на ПК разделы строк у списка не отнимают", panel.lay() == InventoryPanel.Lay.DESK and panel.recipe_rows() == _plain_rows()
			and panel._cat_rect(0).end.y <= panel._recipe_row_rect(0).position.y, "строк %d" % panel.recipe_rows())
	# Клик по значку раздела.
	panel.scroll = 5
	var k: int = cats.find(CraftCats.FARM)
	panel._click(panel._cat_rect(k).get_center(), false)
	var farm: Array = panel.listed()
	var only: bool = true
	for r in farm:
		if not CraftCats.in_cat(int(r["out"]), CraftCats.FARM):
			only = false
	ok("клик по значку «Хозяйство» — в списке только его рецепты, с начала", panel.cat == CraftCats.FARM and panel.scroll == 0
			and only and farm.size() == int(_per[CraftCats.FARM]) and farm.size() < all.size()
			and panel._max_scroll() == maxi(0, farm.size() - panel.recipe_rows()), "рецептов %d" % farm.size())
	# Сундук: хозяйству без него некуда класть и неоткуда брать — в «Хозяйстве» он первой строкой.
	var chest_rec: Dictionary = DB.find_recipe_for(IDs.I.CHEST)
	var farm_at: int = farm.find(chest_rec)
	panel.set_cat(CraftCats.BASE)
	var in_base: bool = panel.listed().has(chest_rec)
	panel.set_cat(CraftCats.ALL)
	var once: int = panel.listed().count(chest_rec)
	panel._click(panel._cat_rect(k).get_center(), false)
	ok("сундук — первой строкой «Хозяйства», есть и в «Основе», в «Всё» — один раз", farm_at == 0 and in_base and once == 1
			and panel.cat == CraftCats.FARM and panel.scroll == 0 and panel.listed() == farm,
			"в «Хозяйстве» строкой %d, в «Основе» %s, в «Всё» %d раз" % [farm_at, str(in_base), once])
	# Подсказка значка под мышью: имя и сколько рецептов; подпись у значков говорит то же.
	panel.mouse_pos = panel._cat_rect(k).get_center()
	var tip: Array = panel._tooltip_for(panel._hover_target())
	var n: int = farm.size()
	ok("подсказка значка — имя раздела и сколько в нём рецептов", tip.size() == 2
			and String(tip[0]["t"]) == "Хозяйство: %d %s" % [n, Lore._plural(n, PackedStringArray(["рецепт", "рецепта", "рецептов"]))]
			and String(tip[1]["t"]) == String(CraftCats.ABOUT[CraftCats.FARM]), str(tip))
	panel.text_audit = []
	await _frame()
	var said: Array = []
	for e in panel.text_audit:
		said.append(String(e["full"]))
	panel.text_audit = null
	ok("шапка списка и подпись у значков называют раздел", said.has("РЕЦЕПТЫ · Хозяйство") and said.has("Хозяйство · %d" % n)
			and said.has("Всё"), str(said.filter(func(s): return String(s).contains("Хозяйство") or String(s).begins_with("РЕЦЕПТЫ"))))
	panel.mouse_pos = Vector2(-1, -1)
	# Рецепт из раздела делается кликом по его строке.
	player.inv.add(IDs.I.COPPER_INGOT, 2)
	var row: int = farm.find(DB.find_recipe_for(IDs.I.BUCKET))
	panel.scroll = clampi(row, 0, panel._max_scroll())
	panel._click(panel._recipe_row_rect(row - panel.scroll).get_center(), false)
	await wait(0.2)
	ok("рецепт из раздела делается кликом по его строке", row >= 0 and player.inv.count_of(IDs.I.BUCKET) == 1
			and player.inv.count_of(IDs.I.COPPER_INGOT) == 0, "вёдер %d" % player.inv.count_of(IDs.I.BUCKET))
	# Карточка «Сделай …» подсвечивает рецепт из другого раздела: показываем все.
	panel.focus_recipe(IDs.I.LENS)
	var at: int = panel.listed().find(DB.find_recipe_for(IDs.I.LENS))
	ok("подсветка рецепта из другого раздела возвращает «Всё», строка на экране", panel.cat == CraftCats.ALL and at >= panel.scroll
			and at < panel.scroll + panel.recipe_rows(), "строка %d, прокрутка %d" % [at, panel.scroll])
	# Рецепт выбранного раздела подсвечивается на месте: раздел остаётся.
	panel.set_cat(CraftCats.BEAMS)
	panel.focus_recipe(IDs.I.LENS)
	ok("рецепт своего раздела подсвечивается, не меняя раздела", panel.cat == CraftCats.BEAMS
			and panel.listed().has(DB.find_recipe_for(IDs.I.LENS)))
	# Закрыл и открыл рюкзак — раздел тот же.
	panel.set_cat(CraftCats.LOGIC)
	panel.close()
	panel.open(player)
	await _frame()
	ok("окно помнит выбранный раздел", panel.cat == CraftCats.LOGIC and panel.listed().size() == int(_per[CraftCats.LOGIC]))
	panel.set_cat(CraftCats.ALL)
	await _arrow_keys(cats)


## Клавиши окна (плейтест хозяйства, декабрь 2026: разделы переключались только кликом): PgDn и
## PgUp — соседний раздел по кругу; ↑ с верхнего рецепта — к значку выбранного раздела, → по значкам
## — следующий раздел сразу, ↓ — его первый рецепт (ADR-032, § 2.10: стрелки ведут рамку); ↓ ↑ —
## выбор рецепта по строке (крафт без мыши), список листается за выбором; героя стрелки в открытом
## рюкзаке не двигают.
func _arrow_keys(cats: Array) -> void:
	var at: Vector2 = player.global_position
	panel._pick_off()
	await _tap(KEY_PAGEDOWN)
	var right: int = panel.cat
	await _tap(KEY_PAGEUP)
	var back: int = panel.cat
	await _tap(KEY_PAGEUP)
	var wrapped: int = panel.cat
	ok("PgDn и PgUp в рюкзаке — соседний раздел, по кругу", right == int(cats[1]) and back == CraftCats.ALL
			and wrapped == int(cats.back()), "%d → %d → %d" % [right, back, wrapped])
	panel.set_cat(CraftCats.ALL)
	await _tap(KEY_UP)
	var chip: bool = String(panel.focus.get("kind", "")) == "cat" and panel.cat == CraftCats.ALL
	await _tap(KEY_RIGHT)
	var moved: int = panel.cat
	await _tap(KEY_DOWN)
	ok("↑ с верхнего рецепта — значок выбранного раздела, → — следующий раздел сразу, ↓ — его первый рецепт",
			chip and moved == int(cats[1]) and String(panel.focus.get("kind", "")) == "recipe" and panel.pick == 0,
			"%s, раздел %d" % [str(panel.focus), moved])
	panel.set_cat(CraftCats.ALL)
	var top: int = panel.pick
	await _tap(KEY_DOWN)
	var down: int = panel.pick
	await _tap(KEY_UP)
	var up: int = panel.pick
	var rows: int = panel.recipe_rows()
	for i in rows:
		await _tap(KEY_DOWN)
	ok("↓ ↑ — выбор рецепта по строке (после смены раздела выбран первый); ниже видимых — список листается за выбором",
			top == 0 and down == 1 and up == 0 and panel.listed().size() > rows and panel.pick == rows
			and panel.scroll == 1, "выбор %d → %d → %d → %d, прокрутка %d" % [top, down, up, panel.pick, panel.scroll])
	panel.scroll = 0
	await wait(0.2)
	# Шаг героя от одного нажатия — около 6 px (168 px/с за два кадра); проверяем по ходу, не по
	# высоте: герой на полу оседает на долю пикселя.
	ok("стрелки в открытом рюкзаке героя не двигают", absf(player.global_position.x - at.x) < 2.0,
			str(player.global_position - at))


## Нажать и отпустить клавишу — настоящими событиями: так их слышит UI, а клавиша не остаётся
## зажатой для героя.
func _tap(code: int) -> void:
	for pressed in [true, false]:
		var ev: InputEventKey = InputEventKey.new()
		ev.keycode = code
		ev.physical_keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await _frame()


# ------------------------------------------------------------------ ЭКРАНЫ

func _screens() -> void:
	var row: int = stand_in_corridor(1) - 1
	var box: Chest = put_machine("Chest", Vector2i(World.beacon_cell.x + 3, row), 0) as Chest
	var touch0: bool = UI.touch_on
	var fails: Array = []
	var seen: int = 0
	var head: int = 0
	var checked: int = 0
	var toasts: int = 0
	# Пустой рюкзак: рецепт тележки не сделать — строка обратной связи выйдет самой длинной.
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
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
			var plain: int = _plain_rows()
			if panel.recipe_rows() == 0:
				# Телефон лёжа, сундук открыт: под ним нет места и списку. Разделы тут ни при чём.
				if plain > 0:
					fails.append("%s: разделы спрятали список (без них строк %d)" % [label, plain])
				continue
			seen += 1
			var cats: Array = panel.cat_list()
			if cats.size() != CraftCats.COUNT:
				fails.append("%s: разделов %d" % [label, cats.size()])
				continue
			# Строки списка: на ПК и на телефоне лёжа (значки в шапке) их столько же, сколько
			# без разделов; полоса над списком стоит ровно одну строку.
			var lost: int = plain - panel.recipe_rows()
			var in_head: bool = panel._cats_in_head()
			if in_head:
				head += 1
			if lost != (0 if in_head or panel.lay() == InventoryPanel.Lay.DESK else 1):
				fails.append("%s: разделы отняли у списка строк: %d" % [label, lost])
			_geometry(label, with_chest, fails)
			if not with_chest and panel.lay() == InventoryPanel.Lay.DESK:
				toasts += await _toast_clear(label, fails)
			checked += await _texts(label, fails)
			# Тап (клик) по значку выбирает раздел, по «Всё» — возвращает весь список.
			var k: int = cats.find(CraftCats.RESORT)
			panel._click(panel._cat_rect(k).get_center(), false)
			var picked: bool = panel.cat == CraftCats.RESORT and panel.listed().size() == int(_per[CraftCats.RESORT])
			await _frame()
			checked += await _texts(label + ", раздел", fails)
			panel._click(panel._cat_rect(0).get_center(), false)
			if not picked or panel.cat != CraftCats.ALL:
				fails.append("%s: тап по значку раздел не выбрал" % label)
			# У пальца подсказки значка нет: «курсор» остаётся на значке после тапа.
			panel.mouse_pos = panel._cat_rect(k).get_center()
			if UI.touch_on == (String(panel._hover_target().get("kind", "")) == "cat"):
				fails.append("%s: подсказка значка — только под мышью" % label)
			panel.mouse_pos = Vector2(-1, -1)
	ok("пять экранов: значки разделов в окне, не лежат на кнопках, ячейках, строках и подписях, свои подписи в рамках, тап выбирает раздел; длинная строка обратной связи на ПК ни на что не ложится",
			fails.is_empty() and seen >= 8 and head == 2 and toasts == 2, "раскладок %d, в шапке %d, подписей %d, строк обратной связи %d; %s" % [
			seen, head, checked, toasts, "; ".join(PackedStringArray(fails.slice(0, 4)))])
	await _under_chest(box)
	UI.force_canvas = Vector2.ZERO
	UI.touch_on = touch0
	remove_machine(box.cell)


## Телефон лёжа с открытым сундуком: списку под сундуком места в обрез. Окно всё ниже и
## ниже — полоса разделов встаёт над списком, только пока после неё остаются две строки;
## иначе в списке все рецепты (разделы не прячут сам список), а выбранный раздел окно помнит.
func _under_chest(box: Chest) -> void:
	UI.touch_on = true
	var all: Array = panel._recipes("hand")
	var wrong: Array = []
	var tight: int = -1     ## высота холста, где без разделов под сундуком ровно две строки
	var roomy: int = 0      ## сколько высот, где разделы встали
	var h: int = 900
	while h >= 400:
		UI.force_canvas = Vector2(1600, h)
		panel.open_chest(player, box)
		panel.set_cat(CraftCats.ALL)
		await _frame()
		var plain: int = _plain_rows()
		var rows: int = panel.recipe_rows()
		var on: bool = panel.cats_on()
		if panel.lay() != InventoryPanel.Lay.WIDE:
			wrong.append("высота %d: раскладка не «телефон лёжа»" % h)
		elif plain < 3:
			# Двух строк (или списка вовсе) разделам мало: окно как без них.
			if on or rows != plain or panel.listed() != all or not is_zero_approx(panel._cat_band()):
				wrong.append("высота %d: строк без разделов %d, с ними %d, разделы %s" % [h, plain, rows, "есть" if on else "нет"])
			if plain == 2 and tight < 0:
				tight = h
		else:
			roomy += 1
			if not on or rows != plain - 1 or panel._cats_in_head():
				wrong.append("высота %d: строк без разделов %d, с ними %d, разделы %s" % [h, plain, rows, "есть" if on else "нет"])
		h -= 6
	ok("под сундуком на телефоне лёжа разделы встают, только пока списку остаётся две строки, и стоят ровно одну",
			wrong.is_empty() and tight > 0 and roomy > 0, "высот с разделами %d, две строки без них — при высоте %d; %s" % [roomy,
			tight, "; ".join(PackedStringArray(wrong.slice(0, 3)))])
	if tight < 0:
		return
	# Раздел выбран в рюкзаке, потом открыт сундук в тесном окне: список весь, раздел помнится.
	UI.force_canvas = Vector2(1600, tight)
	panel.open(player)
	panel.set_cat(CraftCats.FARM)
	var farm_n: int = panel.listed().size()
	panel.open_chest(player, box)
	await _frame()
	var whole: bool = not panel.cats_on() and panel.listed() == all and panel.cat_list().is_empty()
	panel.close()
	panel.open(player)
	await _frame()
	ok("тесное окно с сундуком показывает все рецепты, а выбранный раздел окно помнит", whole and farm_n == int(_per[CraftCats.FARM])
			and panel.cats_on() and panel.cat == CraftCats.FARM and panel.listed().size() == farm_n,
			"в «Хозяйстве» %d, раздел после сундука — %s" % [farm_n, String(CraftCats.NAMES[panel.cat])])
	panel.set_cat(CraftCats.ALL)


## ПК: клик по рецепту, который не сделать, пишет внизу окна длинную строку — «Не хватает:
## … Бревно — сруби любое дерево.» Она не обрезана и не ложится на подписи под списком: с
## разделами счёт строк стоял к ней вплотную, и она шла прямо по нему. Возвращает 1, если
## строка была на экране.
func _toast_clear(label: String, fails: Array) -> int:
	panel.mouse_pos = Vector2(-1, -1)
	panel._craft(DB.find_recipe_for(IDs.I.WORK_CART))
	panel.text_audit = []
	await _frame()
	var entries: Array = panel.text_audit
	panel.text_audit = null
	var toast: Dictionary = {}
	for e in entries:
		if String(e["full"]) == panel.last_feedback:
			toast = e
	var said: String = panel.last_feedback
	panel._toast_until = 0
	panel.last_feedback = ""
	if toast.is_empty() or not said.ends_with("Бревно — сруби любое дерево.") or panel.listed().size() <= panel.recipe_rows():
		fails.append("%s: строки обратной связи нет или она не та: «%s»" % [label, said])
		return 0
	if String(toast["text"]) != String(toast["full"]):
		fails.append("%s: строка обратной связи обрезана" % label)
	for e in entries:
		if e != toast and not String(e["tag"]).begins_with("tip") \
				and (toast["rect"] as Rect2).intersection(e["rect"]).get_area() > 2.0:
			fails.append("%s: строка обратной связи легла на «%s»" % [label, e["text"]])
	return 1


## Значки разделов: внутри окна, не пересекаются между собой и ни с чем, что нажимается.
func _geometry(label: String, with_chest: bool, fails: Array) -> void:
	var win: Rect2 = Rect2(panel._panel_pos(), panel._panel_size()).grow(0.5)
	var others: Array = []
	for i in player.inv.size:
		if panel._inv_slot_hit(i):
			others.append(["ячейка %d" % i, panel._inv_slot_rect(i)])
	if with_chest:
		for i in Chest.CAP:
			others.append(["сундук %d" % i, panel._chest_slot_rect(i)])
		for pair in [["забрать", panel._take_all_rect()], ["сложить", panel._put_all_rect()],
				["метка", panel._mark_rect()], ["переложить", panel._move_rect()]]:
			if (pair[1] as Rect2).has_area():
				others.append(pair)
	for pair in [["осмотр", panel._inspect_rect()], ["закрыть", panel._close_rect()]]:
		if (pair[1] as Rect2).has_area():
			others.append(pair)
	for r in panel.recipe_rows():
		others.append(["рецепт %d" % r, panel._recipe_row_rect(r)])
	var n: int = panel.cat_list().size()
	for k in n:
		var a: Rect2 = panel._cat_rect(k)
		# Под пальцем значок не уже 30 и не ниже 44 логических px, под мышью — 36 × 28.
		if a.size.x < (30.0 if UI.touch_on else 36.0) - 0.5 or a.size.y < (44.0 if UI.touch_on else 28.0) - 0.5:
			fails.append("%s: значок %d мал (%s)" % [label, k, str(a.size)])
		if not win.encloses(a):
			fails.append("%s: значок %d за краем окна (%s)" % [label, k, str(a)])
		for j in range(k + 1, n):
			if a.intersection(panel._cat_rect(j)).get_area() > 1.0:
				fails.append("%s: значки %d и %d налезают" % [label, k, j])
		for o in others:
			if a.intersection(o[1]).get_area() > 1.0:
				fails.append("%s: значок %d налезает на «%s»" % [label, k, o[0]])


## Подписи разделов — в своих рамках и в окне и не лежат на других подписях. Возвращает, сколько
## подписей проверено.
func _texts(label: String, fails: Array) -> int:
	panel.mouse_pos = Vector2(-1, -1)
	panel.text_audit = []
	await _frame()
	var entries: Array = panel.text_audit
	panel.text_audit = null
	var prect: Rect2 = Rect2(panel._panel_pos(), panel._panel_size()).grow(0.5)
	var mine: Array = []
	var body: Array = []
	for e in entries:
		var tag: String = String(e["tag"])
		if tag == "tip" or tag == "tip_box":
			continue
		body.append(e)
		if tag == "cats":
			mine.append(e)
	if mine.is_empty():
		fails.append("%s: подписей разделов нет" % label)
	for e in mine:
		var r: Rect2 = e["rect"]
		if String(e["text"]) != String(e["full"]):
			fails.append("%s: «%s» обрезано" % [label, e["full"]])
		if not (e["box"] as Rect2).grow(0.5).encloses(r) or not prect.encloses(r):
			fails.append("%s: «%s» вылезает из рамки" % [label, e["text"]])
		for o in body:
			if o != e and r.intersection(o["rect"]).get_area() > 2.0:
				fails.append("%s: «%s» налезает на «%s»" % [label, e["text"], o["text"]])
	# Сами значки не лежат на чужих подписях (шапка списка стоит прямо над полосой).
	for k in panel.cat_list().size():
		for o in body:
			if String(o["tag"]) != "cats" and panel._cat_rect(k).intersection(o["rect"]).get_area() > 2.0:
				fails.append("%s: значок %d лежит на подписи «%s»" % [label, k, o["text"]])
	return mine.size()
