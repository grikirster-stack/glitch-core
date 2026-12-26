extends ScenarioBase
## «Находки» — страница журнала (J): все предметы, что уже побывали в рюкзаке, со строкой
## «что это и зачем», «где взять» и «нужен для» (ItemNotes). Ненайденное — тёмный силуэт,
## «???» и только подсказка, где искать.
##
##  * вкладка «Находки» в шапке журнала открывает страницу, «Дневник» — возвращает;
##  * счёт «найдено N из M» — по рюкзаку героя; новая находка прибавляет его;
##  * карточка найденного: имя, описание, где взять, для чего нужен; ненайденного — «???»
##    без имени и описания, но с подсказкой; закрытый рецепт состава не называет;
##  * тап по клетке выбирает предмет; на телефоне сетка листается, show_page(id) докручивает
##    её до предмета;
##  * у вещей, которым одной строки мало (ядро, горелка, червь, рабочие места), в карточке
##    найденного — шаги «как пользоваться» (ItemNotes.howto); у ненайденного их нет;
##  * четыре экрана (монитор 16:9 и 4:3, телефон лёжа, экран стоя): кнопки шапки, сетка и
##    карточка — внутри окна и не налезают друг на друга; карточка КАЖДОГО предмета читается
##    целиком — и найденного (самая длинная), и ненайденного: влезает или листается до конца.

## Холст и способ управления: [px холста, палец, подпись] — как в inventory_text_fit. Четвёртое
## поле — «Размер интерфейса» (без него — как в профиле): на телефоне лёжа с крупным
## интерфейсом карточке остаётся 362 × 314 px, и вещи с шагами «как пользоваться» в неё не
## влезают — там карточка листается.
const SCREENS: Array = [[Vector2(1280, 720), false, "монитор 16:9"], [Vector2(1280, 960), false, "монитор 4:3"],
		[Vector2(1600, 720), true, "телефон лёжа"], [Vector2(1280, 2844), true, "экран стоя"],
		[Vector2(1600, 720), true, "телефон лёжа, интерфейс ×2", 2.0]]

var journal: JournalPanel = null


func run() -> void:
	await wait(0.3)
	journal = UI.journal
	journal.show_page(JournalPanel.PAGE_DIARY)   # журнал помнит страницу прошлого сценария
	var all: Array = ItemNotes.collection()
	ok("в находках все действующие предметы, кроме мешка", all.size() >= 80 and not all.has(IDs.I.LOOT_BAG)
			and all.has(IDs.I.LAMP) and all.has(IDs.I.FISH_PAIL), "предметов %d" % all.size())

	key_event(KEY_J)
	await wait(0.4)
	ok("журнал открыт на дневнике", journal.visible and journal.page == JournalPanel.PAGE_DIARY)
	journal._click(journal.tab_rect(JournalPanel.PAGE_FINDS).get_center())
	ok("вкладка «Находки» открывает страницу", journal.page == JournalPanel.PAGE_FINDS)

	# Счёт — по рюкзаку: стартовый набор уже «найден».
	var seen0: int = 0
	for id in all:
		if player.inv.has_seen(int(id)):
			seen0 += 1
	ok("счёт находок — по рюкзаку героя, набор уже найден", journal.finds_count() == seen0 and seen0 >= 5
			and journal.find_seen(IDs.I.LAMP), "найдено %d" % journal.finds_count())

	# Ненайденное: «???», без имени и описания, но с подсказкой.
	var hidden: int = IDs.I.COCONUT
	ok("кокос ещё не найден", not journal.find_seen(hidden))
	var unknown: String = _card_text(hidden)
	ok("ненайденное — «???» без имени и описания, с подсказкой где искать", unknown.begins_with("???")
			and not unknown.contains(DB.item_name(hidden)) and not unknown.contains(ItemNotes.about(hidden))
			and unknown.contains("ГДЕ ВЗЯТЬ") and unknown.contains("Потряси пальму"), unknown)
	var locked: String = _card_text(IDs.I.PHAROS)
	ok("закрытый рецепт состава не называет: «по чертежу»", locked.contains("по чертежу")
			and not locked.contains("железный слиток"), locked)

	# Новая находка: счёт растёт, карточка называет предмет.
	player.inv.add(hidden, 2)
	await wait(0.1)
	var known: String = _card_text(hidden)
	ok("нашёл кокос — счёт вырос, карточка: имя, что это, где взять", journal.finds_count() == seen0 + 1
			and known.begins_with(DB.item_name(hidden)) and known.contains(ItemNotes.about(hidden))
			and known.contains("Потряси пальму"), known)
	for id in [IDs.I.STONE, IDs.I.LOG, IDs.I.DOOR]:
		player.inv.add(id, 1)   # в наших мирах набор новичка свой
	await wait(0.1)
	var stone: String = _card_text(IDs.I.STONE)
	ok("камень: копай, и для чего нужен", stone.contains("Копай: камень") and stone.contains("НУЖЕН ДЛЯ")
			and stone.contains("Горелка") and stone.contains("и ещё"), stone)
	var door: String = _card_text(IDs.I.DOOR)
	ok("дверь: открытый рецепт назван составом", door.contains("Сделай лапками: бревно ×3"), door)

	# Шаги «как пользоваться»: у найденного — под описанием, у ненайденного их нет.
	player.inv.add(IDs.I.BURNER, 1)
	await wait(0.1)
	var burner: String = _card_text(IDs.I.BURNER)
	var steps: PackedStringArray = ItemNotes.howto(IDs.I.BURNER)
	ok("горелка найдена: в карточке шаги «как пользоваться» с числами из баланса", journal.find_seen(IDs.I.BURNER)
			and steps.size() >= 3 and burner.contains(JournalPanel.HOWTO_HEAD) and burner.contains("1. " + steps[0])
			and burner.contains("%d штук" % Burner.FUEL_MAX) and not burner.contains("{")
			and burner.find(JournalPanel.HOWTO_HEAD) < burner.find("ГДЕ ВЗЯТЬ"), burner)
	ok("нора червя ещё не найдена: шагов в карточке нет", not journal.find_seen(IDs.I.WORM_BURROW)
			and not _card_text(IDs.I.WORM_BURROW).contains(JournalPanel.HOWTO_HEAD))
	ok("у лампы шагов нет: ей хватает одной строки", not ItemNotes.has_howto(IDs.I.LAMP)
			and not _card_text(IDs.I.LAMP).contains(JournalPanel.HOWTO_HEAD))

	# Тап по клетке выбирает предмет.
	var k: int = all.find(IDs.I.LAMP)
	journal._click(journal.find_rect(k).get_center())
	ok("тап по клетке выбирает предмет", journal.finds_sel == IDs.I.LAMP and journal.find_shown() == IDs.I.LAMP)

	await _screens(all)

	journal._click(journal.tab_rect(JournalPanel.PAGE_DIARY).get_center())
	ok("вкладка «Дневник» возвращает дневник", journal.page == JournalPanel.PAGE_DIARY)
	key_event(KEY_J)
	await wait(0.3)
	ok("J закрыл журнал", not journal.visible)
	finish()


## Экраны SCREENS: геометрия страницы и карточки всех предметов.
func _screens(all: Array) -> void:
	var touch0: bool = UI.touch_on
	var scale0: float = UI.ui_scale
	var seen_keep: Dictionary = player.inv.seen_items.duplicate()
	var fails: Array = []
	var scrolled: bool = false
	var card_scrolled: int = 0
	for screen in SCREENS:
		UI.touch_on = bool(screen[1])
		UI.force_canvas = screen[0]
		UI.set_ui_scale(float(screen[3]) if (screen as Array).size() > 3 else scale0, false)
		journal.open()
		journal.show_page(JournalPanel.PAGE_FINDS)
		journal.finds_scroll = 0
		journal._lay_key = []
		var label: String = String(screen[2])
		var win: Rect2 = Rect2(journal._panel_pos(), journal._panel_size()).grow(0.5)
		var k: float = journal.scale.x * UI.ui_scale
		if not UI.window_room().grow(1.5).encloses(Rect2(journal._panel_pos() * k, journal._panel_size() * k)):
			fails.append("%s: окно %s (×%.2f) за краем места %s" % [label, str(Rect2(journal._panel_pos(),
					journal._panel_size())), k, str(UI.window_room())])
		# Шапка: вкладки страниц, тетрадь и «✕» — внутри окна и врозь.
		var head: Array = [["находки", journal.tab_rect(JournalPanel.PAGE_FINDS)], ["схемы", journal._schemes_rect()],
				["закрыть", journal._close_rect()], ["дневник", journal.tab_rect(JournalPanel.PAGE_DIARY)],
				["хозяйство", journal.tab_rect(JournalPanel.PAGE_FARM)]]
		for i in head.size():
			if not win.encloses(head[i][1]):
				fails.append("%s: кнопка «%s» за краем окна" % [label, head[i][0]])
			for j in range(i + 1, head.size()):
				if (head[i][1] as Rect2).intersects(head[j][1]):
					fails.append("%s: кнопки «%s» и «%s» налезают" % [label, head[i][0], head[j][0]])
		# Сетка и карточка: внутри окна, под шапкой, не друг на друге.
		var grid: Rect2 = journal._block("grid")
		var card: Rect2 = journal._block("card")
		if not win.encloses(grid) or not win.encloses(card) or grid.intersects(card) \
				or grid.position.y < (head[0][1] as Rect2).end.y or card.size.x < 200.0:
			fails.append("%s: сетка %s и карточка %s" % [label, str(grid), str(card)])
		var shown: int = 0
		for n in all.size():
			var r: Rect2 = journal.find_rect(n)
			if r.has_area():
				shown += 1
				if not grid.grow(0.5).encloses(r) or r.size.x < (40.0 if bool(screen[1]) else 30.0):
					fails.append("%s: клетка %d %s" % [label, n, str(r)])
		if shown + journal._finds_max_scroll() * journal._cols < all.size():
			fails.append("%s: видно %d клеток, остальное не долистать" % [label, shown])
		# Листание: последний предмет докручивается в сетку, первый уходит.
		if journal._finds_max_scroll() > 0:
			scrolled = true
			journal.show_page(JournalPanel.PAGE_FINDS, int(all[all.size() - 1]))
			if not journal.find_rect(all.size() - 1).has_area() or journal.find_rect(0).has_area():
				fails.append("%s: show_page не докрутил сетку до последнего предмета" % label)
			journal._scroll_at(grid.get_center(), -journal._finds_max_scroll())
			if not journal.find_rect(0).has_area():
				fails.append("%s: сетка не листается обратно" % label)
		# Карточка каждого предмета читается целиком: ненайденного и найденного. Длинная
		# (с шагами «как пользоваться») листается: над карточкой — она, над сеткой — сетка.
		for pass_seen in [false, true]:
			player.inv.seen_items = {}
			if pass_seen:
				for id in all:
					player.inv.seen_items[int(id)] = true
			for id in all:
				journal.finds_sel = int(id)
				var laid: Dictionary = journal.find_card(int(id))
				var who: String = "%s: карточка «%s» (%s)" % [label, DB.item_name(int(id)),
						"найден" if pass_seen else "не найден"]
				if not bool(laid["fits"]):
					fails.append("%s не влезла и не листается до конца" % who)
				if int(laid["max"]) <= 0:
					continue
				card_scrolled += 1
				var lines: Array = journal.find_lines(int(id))
				if bool(laid["up"]) or not bool(laid["down"]) or (laid["rows"] as Array).is_empty() \
						or String(laid["rows"][0]["text"]) != String(lines[1][0]):
					fails.append("%s: открыта не с начала" % who)
				var grid_at: int = journal.finds_scroll
				journal._scroll_at(card_rect_center(), int(laid["max"]) + 3)
				var tail: Dictionary = journal.find_card(int(id))
				var last: Array = tail["rows"]
				if bool(tail["down"]) or not bool(tail["up"]) or last.is_empty() \
						or String(last[last.size() - 1]["text"]) != String(lines[lines.size() - 1][0]):
					fails.append("%s: не листается до последней строки" % who)
				if journal.finds_scroll != grid_at:
					fails.append("%s: вместе с карточкой поехала сетка" % who)
				var lh: float = journal._line_h()
				for row in last:
					if float(row["y"]) + float(int(row["rows"]) - 1) * lh > float(tail["note_y"]) - lh + 0.5:
						fails.append("%s: строка налезла на пометку «листай»" % who)
				journal._scroll_at(card_rect_center(), -(int(laid["max"]) + 3))
				if journal.finds_card_scroll != 0:
					fails.append("%s: не листается обратно" % who)
		player.inv.seen_items = seen_keep.duplicate()
	UI.force_canvas = Vector2.ZERO
	UI.touch_on = touch0
	UI.set_ui_scale(scale0, false)
	journal.open()
	journal.show_page(JournalPanel.PAGE_FINDS)
	await wait(0.1)
	ok("пять экранов: шапка, сетка и карточка в окне и врозь; карточка каждого предмета читается целиком",
			fails.is_empty(), "; ".join(PackedStringArray(fails.slice(0, 5))))
	ok("на телефоне сетка листается", scrolled)
	ok("длинная карточка листается сама, сетку не трогая", card_scrolled > 0, "карточек с прокруткой: %d" % card_scrolled)
	# Выбрали другой предмет — карточка снова с начала.
	journal.finds_card_scroll = 2
	journal.finds_sel = IDs.I.LAMP
	journal.find_card(IDs.I.LAMP)
	ok("другой предмет — карточка с начала", journal.finds_card_scroll == 0)


## Середина карточки предмета: туда «крутят колесо», чтобы листать её.
func card_rect_center() -> Vector2:
	return journal._block("card").get_center()


## Карточка предмета одним текстом: имя и строки.
func _card_text(id: int) -> String:
	var parts: PackedStringArray = []
	for l in journal.find_lines(id):
		parts.append(String(l[0]))
	return "\n".join(parts)
