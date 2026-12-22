extends "res://tools/scenarios/inventory_text_fit.gd"
## Язык игры, этап Л1в (docs/adr/0013-localization.md): окно «Рюкзак и крафт» по-английски.
##  * по-русски ответы рюкзака (InvOps) прежние, и в конце, снова по-русски, — те же строки;
##  * ответы рюкзака по-английски: скрафтить, забрать всё, сложить всё, полный рюкзак и полный
##    сундук, переложить стопку, запертая ячейка; имена вещей в них — английские;
##  * разделы рецептов (CraftCats) по-английски: имя и что в разделе;
##  * ящик червя и ящик заказа отвечают в окне по-английски, и окно узнаёт удачу по началу
##    ответа: «The worm brings…», «Order…» — зелёным, отказ — жёлтым, как по-русски;
##  * окно на четырёх экранах (монитор 16:9 и 4:3, телефон лёжа, экран стоя) — у тайника, без
##    сундука, у ящика червя и у ящика заказа, с наведением на рецепты, ячейки и ряды ящиков:
##    каждая подпись в своей рамке, подписи не налезают друг на друга, кириллицы нет — кроме
##    имени тайника (имена мест переведут вместе с летописью).

const EN: String = "en"
## Грузы ряда «что носить» (WormPets.CARGO): уголь, медная руда, железная руда — ей нужен
## каменный зуб.
const ASK_COAL: int = 0
const ASK_COPPER: int = 1
const ASK_IRON: int = 5

## Вещь из хотбара героя: «скрафчено — в хотбаре» (NONE — хотбар пуст).
var _hot_id: int = IDs.I.NONE
var _bx: int = 0
var _row: int = 0
## Имя тайника: единственная кириллица, которую окну можно показать.
var _cache_name: String = ""
var _cyrillic: PackedStringArray = PackedStringArray()


func run() -> void:
	panel = UI.panel
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	for s in player.inv.slots.slice(0, player.inv.hotbar_size):
		if not (s as ItemStack).is_empty():
			_hot_id = (s as ItemStack).id
			break
	var ru: Dictionary = _answers()
	_russian(ru)
	Tr.set_language(EN, false)
	_english(ru, _answers())
	_cats()
	var base: int = stand_in_corridor(4)
	_row = base - 1
	_bx = World.beacon_cell.x
	await wait(0.3)
	var ask_box: RequestBox = put_machine("RequestBox", Vector2i(_bx + 5, _row), 0) as RequestBox
	var order_box: OrderBox = put_machine("OrderBox", Vector2i(_bx + 6, _row), 0) as OrderBox
	await _ask_window(ask_box)
	await _order_window(order_box)
	await _screens(ask_box, order_box)
	Tr.set_language(Tr.SOURCE, false)
	var back: Dictionary = _answers()
	ok("снова по-русски — ответы рюкзака те же, что в начале", back == ru, _diff(ru, back))
	panel.open_chest(player, ask_box)
	ok("и окно снова русское: «ЯЩИК ЧЕРВЯ»", panel._chest_title == "ЯЩИК ЧЕРВЯ", panel._chest_title)
	panel.close()
	for dx in [5, 6]:
		remove_machine(Vector2i(_bx + dx, _row))
	player.invuln = 0.0
	clear_input()
	finish()


# ------------------------------------------------------------------ ОТВЕТЫ РЮКЗАКА

## Ответы рюкзака на одном и том же наборе: пробный сундук и свежие рюкзаки, рюкзак героя не
## трогаем. Ключ — что делали, значение — строка игроку.
func _answers() -> Dictionary:
	var out: Dictionary = {}
	out["скрафтить"] = InvOps.craft_text(player, IDs.I.COPPER_INGOT, 2)
	out["скрафтить постройку"] = InvOps.craft_text(player, IDs.I.LAMP, 1)
	if _hot_id != IDs.I.NONE:
		out["скрафтить в хотбар"] = InvOps.craft_text(player, _hot_id, 1)
	var bag: Inventory = Inventory.new()
	var box: Chest = Chest.new()
	out["забрать всё у пустого"] = _said(InvOps.take_all(bag, box))
	out["сложить всё, рюкзак пуст"] = _said(InvOps.put_all(bag, box))
	box.receive_item(IDs.I.GLASS, 5)
	box.receive_item(IDs.I.COAL, 7)
	out["забрать всё"] = _said(InvOps.take_all(bag, box))
	# Стекло и уголь легли в хотбар (ячейки 0 и 1), в рюкзак кладём камень.
	bag.slots[bag.hotbar_size] = ItemStack.new(IDs.I.STONE, 30)
	out["сложить всё"] = _said(InvOps.put_all(bag, box))
	box.receive_item(IDs.I.GLASS, 4)
	out["забрать стопку"] = _said(InvOps.quick_from_chest(bag, box, 1))
	out["стопку в сундук"] = _said(InvOps.quick_from_inv(bag, box, 0))
	out["из хотбара в рюкзак"] = _said(InvOps.quick_from_inv(bag, null, 1))
	# Полный рюкзак: забрать некуда.
	var full: Inventory = Inventory.new()
	for i in full.size:
		full.slots[i] = ItemStack.new(IDs.I.SAND, DB.item_max_stack(IDs.I.SAND))
	out["забрать всё в полный рюкзак"] = _said(InvOps.take_all(full, box))
	out["забрать стопку в полный рюкзак"] = _said(InvOps.quick_from_chest(full, box, 0))
	# Полный сундук: сложить некуда.
	var crate: Chest = Chest.new()
	for i in Chest.CAP:
		crate.slots[i] = ItemStack.new(IDs.I.SAND, DB.item_max_stack(IDs.I.SAND))
	bag.slots[bag.hotbar_size] = ItemStack.new(IDs.I.GLASS, 3)
	out["сложить всё в полный сундук"] = _said(InvOps.put_all(bag, crate))
	out["стопку в полный сундук"] = _said(InvOps.quick_from_inv(bag, crate, bag.hotbar_size))
	out["запертая ячейка"] = Tr.s(InvOps.LOCKED_SLOT)
	out["бросить"] = InvOps.drop_text(IDs.I.GLASS, 2)
	box.free()
	crate.free()
	return out


func _said(result: Dictionary) -> String:
	return String(result.get("text", ""))


func _diff(a: Dictionary, b: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for key in a:
		if String(a[key]) != String(b.get(key, "")):
			parts.append("%s: «%s» → «%s»" % [key, a[key], b.get(key, "")])
	return " | ".join(parts.slice(0, 4))


func _russian(ru: Dictionary) -> void:
	ok("по-русски ответы рюкзака прежние: «Скрафчено», «Забрано из сундука», «Сложено в сундук», «Переложено»",
			Tr.language() == Tr.SOURCE and String(ru["скрафтить"]).begins_with("Скрафчено: Медный слиток ×2")
			and ru["забрать всё"] == "Забрано из сундука: 12 шт."
			and ru["сложить всё"] == "Сложено в сундук: 30 шт. Хотбар не тронут."
			and ru["стопку в сундук"] == "Переложено в сундук: Стекло ×9"
			and ru["из хотбара в рюкзак"] == "Переложено в рюкзак: Уголь ×7"
			and ru["сложить всё, рюкзак пуст"] == "Рюкзак пуст (хотбар «Сложить всё» не трогает).",
			"%s | %s | %s" % [ru["скрафтить"], ru["забрать всё"], ru["стопку в сундук"]])


func _english(ru: Dictionary, en: Dictionary) -> void:
	var bad: PackedStringArray = PackedStringArray()
	for key in ru:
		var shown: String = String(en.get(key, ""))
		if shown == "" or shown == String(ru[key]) or has_cyrillic(shown):
			bad.append("%s: «%s»" % [key, shown])
	ok("по-английски каждый ответ рюкзака (%d) переведён, кириллицы нет" % ru.size(), bad.is_empty() and ru.size() >= 15,
			" | ".join(bad.slice(0, 5)))
	var glass: String = Tr.s(DB.item_name(IDs.I.GLASS))
	ok("ответы по-английски: «Made», «Taken from the chest», «Put in the chest», «Moved to chest», имена вещей английские",
			String(en["скрафтить"]).begins_with("Made: %s ×2" % Tr.s(DB.item_name(IDs.I.COPPER_INGOT)))
			and en["забрать всё"] == "Taken from the chest: 12."
			and en["сложить всё"] == "Put in the chest: 30. Hotbar untouched."
			and en["стопку в сундук"] == "Moved to chest: %s ×9" % glass
			and en["из хотбара в рюкзак"] == "Moved to backpack: %s ×7" % Tr.s(DB.item_name(IDs.I.COAL))
			and String(en["забрать стопку в полный рюкзак"]).contains(Tr.s(DB.item_name(IDs.I.STONE)))
			and glass != DB.item_name(IDs.I.GLASS),
			"%s | %s | %s" % [en["скрафтить"], en["стопку в сундук"], en["забрать стопку в полный рюкзак"]])
	ok("кнопки в ответах названы как на кнопках: «Put all» в ответе пустого рюкзака",
			String(en["сложить всё, рюкзак пуст"]).contains("“%s”" % tr("Сложить всё"))
			and String(en["запертая ячейка"]).contains("“%s”" % Tr.s("Навыки котика")),
			"%s | %s" % [en["сложить всё, рюкзак пуст"], en["запертая ячейка"]])


## Разделы рецептов: имя и что в разделе — по-английски.
func _cats() -> void:
	var bad: PackedStringArray = PackedStringArray()
	var cats: Array = range(CraftCats.COUNT)
	cats.append(CraftCats.RAW)
	for c in cats:
		for shown in [CraftCats.name_of(int(c)), CraftCats.about_of(int(c))]:
			if String(shown) == "" or has_cyrillic(String(shown)):
				bad.append(String(shown))
	ok("разделы рецептов (%d) по-английски: имя и что в разделе" % cats.size(), bad.is_empty()
			and CraftCats.name_of(CraftCats.ALL) == "All", " | ".join(bad.slice(0, 4)))
	Game.creative = true
	var workshop: String = panel._list_title()
	var all_open: String = panel._blueprint_line()
	Game.creative = false
	ok("в мастерской шапка списка и строка чертежей по-английски", workshop == "WORKSHOP" and all_open == "All open"
			and panel._list_title() == "RECIPES" and panel._blueprint_line().begins_with("Blueprints: "),
			"%s | %s | %s" % [workshop, all_open, panel._blueprint_line()])


# ------------------------------------------------------------------ ЯЩИКИ

func _tip(lines: Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for l in lines:
		parts.append(String(l["t"]))
	return " | ".join(parts)


func _ask_window(box: RequestBox) -> void:
	panel.open_chest(player, box)
	await wait(0.2)
	ok("окно ящика червя по-английски: шапка «WORM BOX»", panel._chest_title == "WORM BOX", panel._chest_title)
	panel._click(panel._ask_rect(ASK_COPPER).get_center(), false)
	var coal: String = Tr.s(DB.item_name(IDs.I.COAL)).to_lower()
	var copper: String = Tr.s(DB.item_name(IDs.I.COPPER_ORE)).to_lower()
	ok("выбрать медную руду — «The worm brings: coal, copper ore» зелёным", box.asked(ASK_COPPER)
			and panel.last_feedback.begins_with("The worm brings: %s, %s." % [coal, copper])
			and panel._toast_col == InventoryPanel.C_OK, panel.last_feedback)
	panel._click(panel._ask_rect(ASK_IRON).get_center(), false)
	var tooth: String = Tr.s(WormPets.gear_name(1)).to_lower()
	ok("железная руда без каменного зуба — отказ по-английски, жёлтым", not box.asked(ASK_IRON)
			and panel.last_feedback.contains(tooth) and not has_cyrillic(panel.last_feedback)
			and panel._toast_col == InventoryPanel.C_WARN, panel.last_feedback)
	panel._click(panel._num_rect(1).get_center(), false)
	var keep_up: String = panel.last_feedback
	var keep_col: Color = panel._toast_col
	panel._click(panel._num_rect(0).get_center(), false)
	ok("«+» и «−» у медной руды — «The worm brings: copper ore — while…» и «…no limit» зелёным", box.keep_of(ASK_COPPER) == 0
			and keep_up == "The worm brings: %s — while the box holds fewer than 10. Then it rests." % copper
			and keep_col == InventoryPanel.C_OK
			and panel.last_feedback.begins_with("The worm brings: %s — no limit" % copper) and panel._toast_col == InventoryPanel.C_OK,
			"%s | %s" % [keep_up, panel.last_feedback])
	var tips: String = "%s || %s || %s" % [_tip(panel._ask_tooltip(ASK_IRON)), _tip(panel._ask_tooltip(ASK_COAL)),
			_tip(panel._num_tooltip(true))]
	ok("подсказки ряда «что носить» и кнопок числа — по-английски", not has_cyrillic(tips) and tips.contains(tooth)
			and tips.contains("Copper ore — keep: no limit"), tips)
	ok("ответ хосту гостя узнаётся: команда окна по сети — «The worm brings…»",
			Tr.shown(box.net_cmd(player, RequestBox.ACT_ASK, ASK_COAL)).begins_with(tr(InventoryPanel.OK_ASK))
			and panel._row_good("The worm brings: x.", InventoryPanel.OK_ASK)
			and panel._row_good("Червь носит: уголь.", InventoryPanel.OK_ASK))
	panel.close()


func _order_window(box: OrderBox) -> void:
	player.inv.add(IDs.I.GLASS, 3)
	panel.open_chest(player, box)
	await wait(0.2)
	ok("окно ящика заказа по-английски: шапка «ORDER BOX»", panel._chest_title == "ORDER BOX", panel._chest_title)
	panel._click(panel._num_rect(1).get_center(), false)
	ok("«+» без образца — с чего начать, жёлтым", panel.last_feedback.begins_with("First put an item")
			and panel._toast_col == InventoryPanel.C_WARN, panel.last_feedback)
	var slot: int = slot_of(IDs.I.GLASS)
	panel._click(panel._inv_slot_rect(slot).get_center(), false)
	panel._click(panel._order_rect(0).get_center(), false)
	var glass: String = Tr.s(DB.item_name(IDs.I.GLASS)).to_lower()
	ok("стекло образцом, работников нет — «Order: glass × 10. Nobody is bringing it yet…» зелёным", box.target(IDs.I.GLASS) == 10
			and panel.last_feedback.begins_with("Order: %s × 10. Nobody is bringing it yet: " % glass)
			and panel._toast_col == InventoryPanel.C_OK, panel.last_feedback)
	panel._click(panel._inv_slot_rect(slot).get_center(), false)
	panel._click(panel._num_rect(1).get_center(), false)
	ok("«+» — «Order: glass × 12.»", panel.last_feedback == "Order: %s × 12." % glass, panel.last_feedback)
	var tips: String = "%s || %s || %s" % [_tip(panel._order_tooltip(0)), _tip(panel._order_tooltip(1)),
			_tip(panel._num_tooltip(false))]
	ok("подсказки ряда «что держать» и кнопок числа — по-английски", not has_cyrillic(tips)
			and tips.contains("%s: keep 12" % Tr.s(DB.item_name(IDs.I.GLASS))), tips)
	for k in 20:
		panel._click(panel._num_rect(0).get_center(), false)
		if box.order_count() == 0:
			break
	ok("«−» до конца — «Order removed: glass.» зелёным", box.order_count() == 0
			and panel.last_feedback == "Order removed: %s." % glass and panel._toast_col == InventoryPanel.C_OK,
			panel.last_feedback)
	panel.close()
	player.inv.remove_id(IDs.I.GLASS, player.inv.count_of(IDs.I.GLASS))


# ------------------------------------------------------------------ ОКНО НА ЧЕТЫРЁХ ЭКРАНАХ

func _screens(ask_box: RequestBox, order_box: OrderBox) -> void:
	var best = null
	for c in World.ruin_caches:
		if c["chest"] != null and String(c["name"]).length() > _cache_name.length():
			best = c["chest"]
			_cache_name = String(c["name"])
	ok("есть тайник руины", best != null, "«%s»" % _cache_name)
	if best == null:
		return
	for e in [[IDs.I.IRON_PLATE, 99], [IDs.I.STEEL_PLATE, 7], [IDs.I.COPPER_ORE, 99], [IDs.I.CRYSTAL, 3],
			[IDs.I.IRON_INGOT, 1]]:
		player.inv.add(int(e[0]), int(e[1]))
	Game.give_next_blueprint()
	var touch0: bool = UI.touch_on
	var titles: PackedStringArray = PackedStringArray()
	for screen in SCREENS:
		UI.touch_on = bool(screen[1])
		UI.force_canvas = screen[0]
		for target in [best, null, ask_box, order_box]:
			if target == null:
				panel.open(player)
			else:
				panel.open_chest(player, target)
			panel.scroll = 0
			var what: String = "%s, %s" % [screen[2], _what(target, best, ask_box, order_box)]
			_geometry(what, target != null)
			if not titles.has(panel._chest_title):
				titles.append(panel._chest_title)
			for hover in _box_hovers(target, ask_box, order_box):
				await _audit("%s, мышь %s" % [what, str(hover)], hover)
				_scan(what)
	UI.force_canvas = Vector2.ZERO
	UI.touch_on = touch0
	panel.close()
	ok("по-английски окно на 4 экранах у тайника, без сундука и у ящиков: подписи в своих рамках целиком, без «…», не налезают друг на друга",
			fails.is_empty() and cut == 0, "подписей %d, обрезано с «…» %d; %s" % [checked, cut, "; ".join(fails.slice(0, 4))])
	ok("кириллицы в окне нет — кроме имени тайника", _cyrillic.is_empty(), " | ".join(_cyrillic.slice(0, 6)))
	ok("шапки окна по-английски", titles.has("WORM BOX") and titles.has("ORDER BOX") and titles.has("STASH “%s”" % _cache_name),
			" | ".join(titles))
	print("  обрезано с «…» (разных строк %d): %s" % [cut_texts.size(), " | ".join(cut_texts)])


func _what(target, best, ask_box, order_box) -> String:
	if target == best:
		return "тайник"
	if target == ask_box:
		return "ящик червя"
	if target == order_box:
		return "ящик заказа"
	return "без сундука"


## Куда навести: как в inventory_text_fit, а у ящиков ещё на ряд и на кнопку числа.
func _box_hovers(target, ask_box, order_box) -> Array:
	var out: Array = _hovers(target != null)
	if target == ask_box:
		out.append(panel._ask_rect(ASK_IRON).get_center())
		out.append(panel._num_rect(1).get_center())
	elif target == order_box:
		out.append(panel._order_rect(0).get_center())
		out.append(panel._num_rect(0).get_center())
	return out


## Кириллица в подписях последнего замера: допустимо только имя тайника.
func _scan(what: String) -> void:
	for e in last_entries:
		var shown: String = String(e["full"]) if String(e["full"]) != "" else String(e["text"])
		if _cache_name != "":
			shown = shown.replace(_cache_name, "")
		if has_cyrillic(shown) and String(e["tag"]) != "tip_box":
			var line: String = "%s: «%s»" % [what, shown]
			if _cyrillic.size() < 40 and not _cyrillic.has(line):
				_cyrillic.append(line)
