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
##  * четыре экрана (монитор 16:9 и 4:3, телефон лёжа, экран стоя): кнопки шапки, сетка и
##    карточка — внутри окна и не налезают друг на друга; карточка КАЖДОГО предмета влезает
##    целиком — и найденного (самая длинная), и ненайденного.

## Холст и способ управления: [px холста, палец, подпись] — как в inventory_text_fit.
const SCREENS: Array = [[Vector2(1280, 720), false, "монитор 16:9"], [Vector2(1280, 960), false, "монитор 4:3"],
		[Vector2(1600, 720), true, "телефон лёжа"], [Vector2(1280, 2844), true, "экран стоя"]]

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
	var stone: String = _card_text(IDs.I.STONE)
	ok("камень: копай, и для чего нужен", stone.contains("Копай: камень") and stone.contains("НУЖЕН ДЛЯ")
			and stone.contains("Горелка") and stone.contains("и ещё"), stone)
	var door: String = _card_text(IDs.I.DOOR)
	ok("дверь: открытый рецепт назван составом", door.contains("Сделай лапками: бревно ×3"), door)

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


## Четыре экрана: геометрия страницы и карточки всех предметов.
func _screens(all: Array) -> void:
	var touch0: bool = UI.touch_on
	var seen_keep: Dictionary = player.inv.seen_items.duplicate()
	var fails: Array = []
	var scrolled: bool = false
	for screen in SCREENS:
		UI.touch_on = bool(screen[1])
		UI.force_canvas = screen[0]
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
		# Карточка каждого предмета влезает целиком: ненайденного и найденного.
		for pass_seen in [false, true]:
			player.inv.seen_items = {}
			if pass_seen:
				for id in all:
					player.inv.seen_items[int(id)] = true
			for id in all:
				journal.finds_sel = int(id)
				if not bool(journal.find_card(int(id))["fits"]):
					fails.append("%s: карточка «%s» (%s) не влезла" % [label, DB.item_name(int(id)),
							"найден" if pass_seen else "не найден"])
		player.inv.seen_items = seen_keep.duplicate()
	UI.force_canvas = Vector2.ZERO
	UI.touch_on = touch0
	journal.open()
	journal.show_page(JournalPanel.PAGE_FINDS)
	await wait(0.1)
	ok("четыре экрана: шапка, сетка и карточка в окне и врозь; карточка каждого предмета влезает",
			fails.is_empty(), "; ".join(PackedStringArray(fails.slice(0, 5))))
	ok("на телефоне сетка листается", scrolled)


## Карточка предмета одним текстом: имя и строки.
func _card_text(id: int) -> String:
	var parts: PackedStringArray = []
	for l in journal.find_lines(id):
		parts.append(String(l[0]))
	return "\n".join(parts)
