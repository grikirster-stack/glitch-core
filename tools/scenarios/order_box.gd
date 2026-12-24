extends ScenarioBase
## Хозяйство, этап 8 (docs/workers.md § 3, ADR-007): ящик заказа — у хозяйства появилось слово
## «сколько». Раньше мастер, корзина, тележка и червь работали до упора, пока есть сырьё и место.
##  * рецепт — с рабочими местами, после первого расколдованного котика;
##  * ящик берёт у работников только заказанное и не больше числа; лесенка числа, снятие заказа;
##  * окно: ряд «что держать» из четырёх ячеек, образец — вещь из лапы (остаётся у хозяина)
##    или из списка (пустая лапа — список поверх окна, подробно — order_list), кнопки «−» и «+»;
##    на четырёх экранах ряд и кнопки в окне и ни на что не налезают;
##  * мастер делает ровно под заказ и встаёт: «заказ выполнен», припасы целы; из ящика взяли —
##    доделывает; два мастера на одну вещь — делает один; цепочка через ящик заказа: слитки
##    держатся сами, пока их берёт мастер зеркал;
##  * ночь прерывает работу — припасы возвращаются, обещанное ящику снято;
##  * корзина собирает плод по заказу и встаёт, плоды остаются на дереве;
##  * тележка везёт в ящик заказа не больше числа, набрано — дальше по прямой или встаёт;
##  * червь и число в ящике червя: носит, пока под числом есть место на целый груз; ждёт без
##    знака «?»; число в окне, в сохранении и по сети;
##  * сохранение, запись сети, команды окна от клиента; подсказки и доска хозяйства.

const SCREENS: Array = [[Vector2(1280, 720), false, "монитор 16:9"], [Vector2(1280, 960), false, "монитор 4:3"],
		[Vector2(1600, 720), true, "телефон лёжа"], [Vector2(1280, 2844), true, "экран стоя"]]
const DESK_SCREENS: Array = [Vector2(1280, 720), Vector2(1366, 768), Vector2(1600, 900), Vector2(1920, 1080),
		Vector2(2560, 1080), Vector2(1280, 960), Vector2(1280, 1024)]

var _base: int = 0
var _row: int = 0
var _bx: int = 0
var _uid: int = 0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.2
	_base = stand_in_corridor(1)
	_row = _base - 1
	_bx = World.beacon_cell.x
	_uid = WormPets.uid_of(player)
	Game.farm.clear()
	Game.workers_waiting.clear()
	await wait(0.3)
	_recipe()
	_rules()
	await _window()
	await _bench()
	await _two_masters()
	await _night()
	await _chain()
	await _board_and_hints()
	_wipe([4, 5, 6, 7, 8, 9])
	await _basket()
	_wipe([10, 11, 12, 13])
	await _cart()
	_wipe([4, 5, 6, 7, 8, 9])
	await _worm()
	_wipe([4, 5, 6, 7, 8, 9])
	_net_and_save()
	player.invuln = 0.0
	clear_input()
	finish()


func _place(kind: String, dx: int, d: int = 0) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), d)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	elif m is Chest:
		(m as Chest).owner_uid = _uid
	return m


func _at(dx: int):
	return World.machines.get(Vector2i(_bx + dx, _row))


func _wipe(cols: Array) -> void:
	for dx in cols:
		var m = _at(int(dx))
		if m is Workplace:
			(m as Workplace).worker = 0
		if m != null:
			remove_machine(Vector2i(_bx + int(dx), _row))
	Game.workers_waiting.clear()


func _empty(chest: Chest) -> void:
	for s in chest.slots:
		s.take(s.count)


## Положить в сундук n штук id мимо правил заказа — как кладёт хозяин руками.
func _fill(chest: Chest, id: int, n: int) -> void:
	Inventory.stack_into(chest.slots, id, n)


## Дождаться конца вещи в работе: таймер ходки — к нулю.
func _finish(place: Workplace) -> void:
	place._timer = 0.05
	await wait(0.4)


## Заказ в ячейке row: вещь id, число n — как выставил бы хозяин.
func _order(box: OrderBox, row: int, id: int, n: int) -> void:
	box.want_id[row] = id
	box.want_n[row] = n
	box.queue_redraw()


func _row_of(name: String) -> Dictionary:
	for s in FarmBoard.build(player)["sections"]:
		for r in s["rows"]:
			if String(r["name"]).begins_with(name) or String(r["name"]).ends_with(name):
				return r
	return {}


func _section(title: String) -> Dictionary:
	for s in FarmBoard.build(player)["sections"]:
		if String(s["title"]) == title:
			return s
	return {}


func _row_in(section: Dictionary, name: String) -> Dictionary:
	for r in section.get("rows", []):
		if String(r["name"]) == name:
			return r
	return {}


func _tip_text(lines: Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for l in lines:
		parts.append(String(l["t"]))
	return " | ".join(parts)


# ------------------------------------------------------------------ РЕЦЕПТ

func _recipe() -> void:
	var r: Dictionary = DB.find_recipe_for(IDs.I.ORDER_BOX)
	var seen: Dictionary = player.inv.seen_items.duplicate()
	player.inv.seen_items.erase(IDs.I.WORK_BASKET)
	player.inv.seen_items.erase(IDs.I.ORDER_BOX)
	ok("рецепт ящика заказа закрыт, пока герой не расколдовал котика", not r.is_empty() and not DB.recipe_unlocked(r, player))
	player.inv.mark_seen(IDs.I.WORK_BASKET)
	ok("с первым расколдованным котиком ящик заказа открыт: 4 бревна и железный слиток, раздел «Хозяйство»",
			DB.recipe_unlocked(r, player) and int(r["in"].get(IDs.I.LOG, 0)) == 4 and int(r["in"].get(IDs.I.IRON_INGOT, 0)) == 1
			and CraftCats.of(IDs.I.ORDER_BOX) == CraftCats.FARM, str(r.get("in")))
	player.inv.seen_items = seen


# ------------------------------------------------------------------ ПРАВИЛА ЯЩИКА

func _rules() -> void:
	var box: OrderBox = _place("OrderBox", 5) as OrderBox
	ok("новый ящик заказа: заказов нет, подсказка зовёт выбрать", box != null and box.order_count() == 0 and not box.done()
			and box.chest_hint() == "[E] — выбрать заказ" and box.touch_hint().contains("выбери в окне"), box.chest_hint())
	ok("без заказа ящик у работников ничего не берёт", box.put(IDs.I.GLASS, 3) == 3 and box.receive_item(IDs.I.GLASS, 3) == 3
			and not Workplace.chest_room(box, IDs.I.GLASS) and Workplace.stow(box, IDs.I.GLASS, 3) == 3 and box.is_empty())
	var said: String = Tr.shown(box.set_order(0, IDs.I.GLASS))
	ok("заказ: стекло × %d — так и сказано" % OrderBox.DEFAULT_COUNT, box.ordered(IDs.I.GLASS)
			and box.target(IDs.I.GLASS) == OrderBox.DEFAULT_COUNT and said.begins_with("Заказ: стекло × %d" % OrderBox.DEFAULT_COUNT)
			and box.wants(IDs.I.GLASS) == OrderBox.DEFAULT_COUNT, said)
	ok("работники кладут не больше числа: из 25 стёкол ящик взял 10", box.put(IDs.I.GLASS, 25) == 15
			and box.have(IDs.I.GLASS) == 10 and box.wants(IDs.I.GLASS) == 0 and box.done()
			and not Workplace.chest_room(box, IDs.I.GLASS))
	ok("незаказанное ящик не берёт и при заказе", box.put(IDs.I.COAL, 1) == 1 and box.have(IDs.I.COAL) == 0)
	ok("хозяин руками кладёт что угодно, а вещь возвращают туда, откуда взяли: лишнее просто лежит",
			Workplace.stow(box, IDs.I.COAL, 2, true) == 0 and box.have(IDs.I.COAL) == 2 and box.done())
	ok("подсказка — что заказано и сколько лежит", box.chest_hint() == "[E] — заказ · стекло 10/10"
			and box.touch_hint() == "[E] — ящик заказа: стекло 10/10", box.chest_hint())
	var up: String = Tr.shown(box.step(0, true))
	var down: String = Tr.shown(box.step(0, false))
	var down2: String = Tr.shown(box.step(0, false))
	ok("число — по лесенке: «+» — 12, «−» — 10 и 8", up == "Заказ: стекло × 12." and down == "Заказ: стекло × 10."
			and down2 == "Заказ: стекло × 8." and box.target(IDs.I.GLASS) == 8, "%s | %s | %s" % [up, down, down2])
	ok("в ящике больше, чем заказано, — заказ набран, лишнее никто не уносит", box.done() and box.wants(IDs.I.GLASS) == 0
			and box.have(IDs.I.GLASS) == 10)
	ok("та же вещь во вторую ячейку — отказ: число меняют в первой", Tr.shown(box.set_order(1, IDs.I.GLASS)).contains("уже заказана")
			and box.order_count() == 1)
	ok("прокатное и снятое заказать нельзя", not OrderBox.can_order(IDs.I.RENT_SLED) and not OrderBox.can_order(IDs.I.NONE)
			and box.set_order(1, IDs.I.RENT_SLED) == "Такую вещь заказать нельзя." and box.order_count() == 1)
	box.set_order(1, IDs.I.COAL)
	ok("второй заказ — уголь; подсказка считает остальные: «+1»", box.order_count() == 2
			and box.chest_hint() == "[E] — заказ · уголь 2/10 +1" and box.first_open() == 1 and box.shown_row() == 1, box.chest_hint())
	box.want_n[1] = OrderBox.MAX_COUNT
	ok("больше %d не заказать" % OrderBox.MAX_COUNT, Tr.shown(box.step(1, true)).contains("не заказать") and box.target(IDs.I.COAL) == OrderBox.MAX_COUNT)
	box.want_n[1] = 1
	var gone: String = Tr.shown(box.step(1, false))
	ok("«−» на единице снимает заказ", gone == "Заказ снят: уголь." and not box.ordered(IDs.I.COAL) and box.order_count() == 1, gone)
	ok("кнопка у пустой ячейки говорит, с чего начать", Tr.shown(box.step(2, true)).contains("образец заказа"))
	# Обещанное мастером: пока вещь в работе, второй за неё не берётся.
	box.want_n[0] = 12
	box.promise(IDs.I.GLASS, 1)
	var held_back: int = box.wants(IDs.I.GLASS)
	box.unpromise(IDs.I.GLASS, 1)
	ok("вещь в работе у мастера в счёт: не хватает двух, одну уже делают — ждут одну", held_back == 1
			and box.wants(IDs.I.GLASS) == 2 and box.room(IDs.I.GLASS) == 2, "%d" % held_back)
	_empty(box)
	_order(box, 0, IDs.I.NONE, 0)


# ------------------------------------------------------------------ ОКНО

func _window() -> void:
	var box: OrderBox = _at(5) as OrderBox
	var panel: InventoryPanel = UI.panel
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	player.inv.slots[0] = ItemStack.new(IDs.I.GLASS, 3)
	player.inv.slots[1] = ItemStack.new(IDs.I.COAL, 5)
	panel.open_chest(player, box)
	await wait(0.2)
	var cells: int = 0
	for k in OrderBox.ROWS:
		if panel._order_rect(k).has_area():
			cells += 1
	ok("окно ящика заказа: под ячейками ряд «что держать» из %d ячеек и кнопки «−» и «+»" % OrderBox.ROWS, panel.visible
			and panel._orders_on() and not panel._asks_on() and cells == OrderBox.ROWS and panel._num_rect(0).has_area()
			and panel._num_rect(1).has_area() and panel._chest_title == "ЯЩИК ЗАКАЗА", "%d ячеек" % cells)
	ok("кнопки метки базы у ящика заказа на ПК нет: на её месте ряд", not panel._mark_rect().has_area())
	panel._click(panel._order_rect(0).get_center(), false)
	ok("пустая лапа, пустая ячейка — поверх окна ящика список вещей (подробно — order_list)", box.order_count() == 0
			and UI.sample.over_panel() and panel.visible, panel.last_feedback)
	UI.sample.close()
	panel._click(panel._num_rect(1).get_center(), false)
	ok("«+» без заказа — то же: сначала образец", box.order_count() == 0 and panel.last_feedback.contains("образец заказа"),
			panel.last_feedback)
	# Стекло из рюкзака — в лапу, лапой — по ячейке ряда.
	panel._click(panel._inv_slot_rect(0).get_center(), false)
	ok("стекло из рюкзака — в лапе", panel.held.id == IDs.I.GLASS and panel.held.count == 3)
	var tip: String = _tip_text(panel._order_tooltip(0))
	ok("подсказка пустой ячейки: положи вещь, она останется у тебя", tip.contains("образец") and tip.contains("останется"), tip)
	panel._click(panel._order_rect(0).get_center(), false)
	ok("клик по ячейке ряда со стеклом в лапе — заказ стекла; стекло осталось в лапе", box.target(IDs.I.GLASS) == OrderBox.DEFAULT_COUNT
			and panel.held.id == IDs.I.GLASS and panel.held.count == 3 and panel.last_feedback.begins_with("Заказ: стекло × 10")
			and box.is_empty(), panel.last_feedback)
	panel._click(panel._inv_slot_rect(0).get_center(), false)
	ok("лапа пуста, стекло снова в рюкзаке", panel.held.is_empty() and player.inv.count_of(IDs.I.GLASS) == 3)
	panel._click(panel._num_rect(1).get_center(), false)
	ok("«+» — держать 12", box.target(IDs.I.GLASS) == 12 and panel.last_feedback == "Заказ: стекло × 12.", panel.last_feedback)
	panel._click(panel._num_rect(0).get_center(), false)
	panel._click(panel._num_rect(0).get_center(), false)
	ok("дважды «−» — держать 8", box.target(IDs.I.GLASS) == 8, "%d" % box.target(IDs.I.GLASS))
	panel._click(panel._num_rect(1).get_center(), true)
	panel._click(panel._order_rect(0).get_center(), true)
	ok("правая кнопка по ряду и кнопкам ничего не меняет", box.target(IDs.I.GLASS) == 8 and box.order_count() == 1)
	# Вторая вещь — во вторую ячейку; число меняется у выбранной.
	panel._click(panel._inv_slot_rect(1).get_center(), false)
	panel._click(panel._order_rect(1).get_center(), false)
	panel._click(panel._inv_slot_rect(1).get_center(), false)
	panel._click(panel._num_rect(1).get_center(), false)
	ok("уголь — во вторую ячейку; «+» меняет число выбранной ячейки, первая не тронута", box.target(IDs.I.COAL) == 12
			and box.target(IDs.I.GLASS) == 8 and panel._order_sel == 1, "уголь %d, стекло %d" % [box.target(IDs.I.COAL), box.target(IDs.I.GLASS)])
	panel._click(panel._order_rect(0).get_center(), false)
	ok("клик пустой лапой по ячейке с заказом выбирает её: окно говорит, сколько лежит", panel._order_sel == 0
			and panel.last_feedback.begins_with("Стекло: есть 0 из 8"), panel.last_feedback)
	tip = _tip_text(panel._order_tooltip(0))
	ok("подсказка ячейки с заказом: сколько лежит и почему не несут (делать и нести некому)", tip.contains("есть 0 из 8")
			and tip.contains("Пока не несут: ящику нужен работник"), tip)
	ok("подсказка кнопок числа называет вещь и число", _tip_text(panel._num_tooltip(true)).contains("Стекло: держать 8"),
			_tip_text(panel._num_tooltip(true)))
	await _screens(panel, box)
	await _desk_bottom(panel, box)
	panel.close()
	_order(box, 1, IDs.I.NONE, 0)
	for i in 2:
		player.inv.slots[i] = ItemStack.new()


## Четыре экрана: ряд «что держать», подпись между ячейками и кнопками и сами кнопки — в окне
## и врозь с ячейками ящика, кнопками и рюкзаком. То же — кнопки числа у ящика червя.
func _screens(panel: InventoryPanel, box: OrderBox) -> void:
	var touch0: bool = UI.touch_on
	var worm_box: RequestBox = put_machine("RequestBox", Vector2i(_bx + 6, _row), 0) as RequestBox
	var fails: Array = []
	for screen in SCREENS:
		for target in [box, worm_box]:
			UI.touch_on = bool(screen[1])
			UI.force_canvas = screen[0]
			panel.open_chest(player, target)
			panel._sync()
			var label: String = "%s, %s" % [String(screen[2]), "ящик заказа" if target == box else "ящик червя"]
			var win: Rect2 = Rect2(panel._panel_pos(), panel._panel_size()).grow(0.5)
			var others: Array = [panel._take_all_rect(), panel._put_all_rect(), panel._move_rect(), panel._mark_rect(),
					panel._inspect_rect(), panel._close_rect()]
			for i in Chest.CAP:
				others.append(panel._chest_slot_rect(i))
			for i in player.inv.size:
				if panel._inv_slot_hit(i):
					others.append(panel._inv_slot_rect(i))
			for row in panel.recipe_rows():
				others.append(panel._recipe_row_rect(row))
			var mine: Array = [panel._num_rect(0), panel._num_rect(1)]
			if target == box:
				mine.append(panel._order_info_rect())
				for k in OrderBox.ROWS:
					mine.append(panel._order_rect(k))
			else:
				for k in WormPets.CARGO.size():
					mine.append(panel._ask_rect(k))
			var least: float = 40.0 if bool(screen[1]) else 28.0
			for i in mine.size():
				var r: Rect2 = mine[i]
				if not r.has_area() or not win.encloses(r):
					fails.append("%s: часть ряда %d за краем окна %s" % [label, i, str(r)])
				if r.size.x < least or r.size.y < least - 4.0:
					fails.append("%s: часть ряда %d мала: %s" % [label, i, str(r.size)])
				for o in others:
					if (o as Rect2).has_area() and r.intersects(o):
						fails.append("%s: часть ряда %d налезает на %s" % [label, i, str(o)])
				for j in range(i + 1, mine.size()):
					if r.intersects(mine[j]):
						fails.append("%s: части ряда %d и %d налезают друг на друга" % [label, i, j])
			if panel._inv_end_y() > panel._panel_size().y - 20.0:
				fails.append("%s: рюкзак ниже окна (%.0f при высоте %.0f)" % [label, panel._inv_end_y(), panel._panel_size().y])
	UI.force_canvas = Vector2.ZERO
	UI.touch_on = touch0
	remove_machine(worm_box.cell)
	panel.open_chest(player, box)
	panel._sync()
	await wait(0.1)
	ok("четыре экрана: ряд, подпись и кнопки числа — в окне и ни на что не налезают (ящик заказа и ящик червя)",
			fails.is_empty(), "; ".join(PackedStringArray(fails.slice(0, 5))))


## Мониторы: нижний ряд рюкзака — над строкой дуг и у ящика заказа.
func _desk_bottom(panel: InventoryPanel, box: OrderBox) -> void:
	var touch0: bool = UI.touch_on
	var scale0: float = UI.ui_scale
	UI.touch_on = false
	var fails: Array = []
	for ui_scale in [1.0, 2.5]:
		UI.set_ui_scale(float(ui_scale), false)
		for canvas in DESK_SCREENS:
			UI.force_canvas = canvas
			panel.open_chest(player, box)
			panel._sync()
			var label: String = "%d×%d при %d %%" % [int(canvas.x), int(canvas.y), int(float(ui_scale) * 100.0)]
			if panel.lay() != InventoryPanel.Lay.DESK:
				fails.append("%s: раскладка не ПК" % label)
				continue
			var last: Rect2 = panel._inv_slot_rect(player.inv.size - 1)
			var goal_top: float = panel._panel_pos().y + panel._goal_y() - float(UI.FONT["small"])
			if last.end.y > goal_top:
				fails.append("%s: нижний ряд рюкзака (до %.0f) наезжает на строку дуг (с %.0f)" % [label, last.end.y, goal_top])
			if panel._num_rect(1).end.x > panel._panel_pos().x + panel._rec_x():
				fails.append("%s: кнопка «+» заходит на колонку рецептов" % label)
	UI.force_canvas = Vector2.ZERO
	UI.set_ui_scale(scale0, false)
	UI.touch_on = touch0
	panel.open_chest(player, box)
	panel._sync()
	await wait(0.1)
	ok("мониторы (%d, интерфейс 100 и 250 %%): у ящика заказа рюкзак над строкой дуг, кнопки числа левее рецептов"
			% DESK_SCREENS.size(), fails.is_empty(), "; ".join(PackedStringArray(fails.slice(0, 4))))


# ------------------------------------------------------------------ МАСТЕР ПОД ЗАКАЗ

func _bench() -> void:
	var box: OrderBox = _at(5) as OrderBox
	var bench: WorkBench = _place("Bench", 8) as WorkBench
	var chest: Chest = _place("Chest", 9) as Chest
	bench.sample = IDs.I.GLASS
	_order(box, 0, IDs.I.GLASS, 3)
	_fill(chest, IDs.I.SAND, 20)
	ok("верстак видит ящик заказа рядом: стекла ждут три", bench.order_left(IDs.I.GLASS) == 3 and bench.order_boxes(IDs.I.GLASS) == [box]
			and bench.order_left(IDs.I.COAL) == -1)
	bench.hire(player, 0)
	for k in 3:
		await wait_until(func() -> bool: return bench.state == Workplace.St.WORK, 4.0)
		await _finish(bench)
	ok("мастер сделал три стекла — они в ящике заказа, а не в сундуке", box.have(IDs.I.GLASS) == 3
			and chest_count(chest, IDs.I.GLASS) == 0 and bench.moved == 3,
			"в ящике %d, в сундуке %d, за смену %d" % [box.have(IDs.I.GLASS), chest_count(chest, IDs.I.GLASS), bench.moved])
	var stood: bool = await wait_until(func() -> bool: return bench.state == Workplace.St.IDLE and bench.why == Workplace.Why.DONE, 4.0)
	ok("заказ набран — мастер встал и говорит: заказ выполнен; песок цел", stood and chest_count(chest, IDs.I.SAND) == 14
			and bench.why_short() == "заказ выполнен" and bench.status_line().contains("заказ выполнен")
			and bench.missing == IDs.I.NONE, "%s | песка %d" % [bench.status_line(), chest_count(chest, IDs.I.SAND)])
	await wait(3.0)
	ok("лишнего мастер не делает: три стекла, песка четырнадцать", box.have(IDs.I.GLASS) == 3 and chest_count(chest, IDs.I.SAND) == 14
			and chest_count(chest, IDs.I.GLASS) == 0 and bench.state == Workplace.St.IDLE)
	ok("подсказка у верстака: мастер ждёт — заказ выполнен", bench.logic_hint() == "[E] — %s ждёт: заказ выполнен" % bench.worker_name(),
			bench.logic_hint())
	var row: Dictionary = _row_of("· верстак")
	ok("доска хозяйства: «ждёт: заказ выполнен» — без знака «?»", String(row.get("text", "")) == "ждёт: заказ выполнен"
			and int(row.get("mark", -1)) == FarmBoard.Mark.IDLE, str(row))
	# Из ящика взяли стекло (покупатель, хозяин) — мастер доделывает.
	Stall.chest_take(box, IDs.I.GLASS, 1)
	var again: bool = await wait_until(func() -> bool: return bench.state == Workplace.St.WORK, 4.0)
	ok("пока вещь в работе, она обещана ящику: больше ничего не ждут", again and box.wants(IDs.I.GLASS) == 0
			and box.room(IDs.I.GLASS) == 1)
	await _finish(bench)
	ok("из ящика взяли стекло — мастер доделал одно", again and box.have(IDs.I.GLASS) == 3 and chest_count(chest, IDs.I.SAND) == 12
			and box.wants(IDs.I.GLASS) == 0, "в ящике %d, песка %d" % [box.have(IDs.I.GLASS), chest_count(chest, IDs.I.SAND)])
	# Замер «до и после»: тот же песок без заказа мастер переводит в стекло весь.
	var with_order: int = bench.moved
	_order(box, 0, IDs.I.NONE, 0)
	var spent: int = 0
	while chest_count(chest, IDs.I.SAND) >= 2 and spent < 12:
		await wait_until(func() -> bool: return bench.state == Workplace.St.WORK, 4.0)
		await _finish(bench)
		spent += 1
	print("  ЗАМЕР лишнее производство: песка 20, заказ 3 стекла — с ящиком заказа сделано %d (и одно взамен взятого), песка осталось 12; без заказа из тех же 12 сделано ещё %d, песка осталось %d" % [
			with_order - 1, bench.moved - with_order, chest_count(chest, IDs.I.SAND)])
	ok("без заказа мастер работает, как раньше: про запас, пока есть песок, — в сундук", bench.moved - with_order == 6
			and chest_count(chest, IDs.I.SAND) == 0 and chest_count(chest, IDs.I.GLASS) == 6 and box.have(IDs.I.GLASS) == 3,
			"сделано %d, в сундуке %d" % [bench.moved - with_order, chest_count(chest, IDs.I.GLASS)])
	_empty(chest)
	_empty(box)
	# Рядом только ящик заказа, а образец в нём не заказан: класть некуда — мастер так и говорит.
	World.machines.erase(chest.cell)
	Stall.chest_take(box, IDs.I.GLASS, box.have(IDs.I.GLASS))
	_fill(box, IDs.I.SAND, 4)
	var stuck: bool = await wait_until(func() -> bool: return bench.state == Workplace.St.IDLE and bench.why == Workplace.Why.CHEST_FULL, 4.0)
	ok("из хранилищ рядом — один ящик заказа, стекло в нём не заказано: «поставь сундук рядом», песок цел", stuck
			and bench.only_order_boxes() and bench.status_line().contains("ящик не берёт — поставь сундук рядом") and bench.why_short() == "ящик не берёт"
			and box.have(IDs.I.SAND) == 4, bench.status_line())
	World.machines[chest.cell] = chest
	_empty(box)


# ------------------------------------------------------------------ ДВА МАСТЕРА — ОДНА ВЕЩЬ

func _two_masters() -> void:
	var box: OrderBox = _at(5) as OrderBox
	var first: WorkBench = _at(8) as WorkBench
	var chest: Chest = _at(9) as Chest
	var second: WorkBench = _place("Bench", 7) as WorkBench
	second.sample = IDs.I.GLASS
	second.hire(player, 3)
	_fill(chest, IDs.I.SAND, 8)
	_order(box, 0, IDs.I.GLASS, 1)
	var one: bool = await wait_until(func() -> bool:
		return first.state == Workplace.St.WORK or second.state == Workplace.St.WORK, 4.0)
	await wait(2.5)
	var working: int = (1 if first.state == Workplace.St.WORK else 0) + (1 if second.state == Workplace.St.WORK else 0)
	var maker: WorkBench = first if first.state == Workplace.St.WORK else second
	var other: WorkBench = second if maker == first else first
	ok("два мастера, в заказе одна вещь — делает один, второй ждёт: заказ выполнен", one and working == 1
			and other.why == Workplace.Why.DONE and chest_count(chest, IDs.I.SAND) == 6,
			"работают %d, песка %d" % [working, chest_count(chest, IDs.I.SAND)])
	await _finish(maker)
	await wait(2.5)
	ok("вещь готова — в ящике одна, вторую никто не начал", box.have(IDs.I.GLASS) == 1 and chest_count(chest, IDs.I.SAND) == 6
			and chest_count(chest, IDs.I.GLASS) == 0 and first.state != Workplace.St.WORK and second.state != Workplace.St.WORK,
			"в ящике %d, песка %d" % [box.have(IDs.I.GLASS), chest_count(chest, IDs.I.SAND)])


# ------------------------------------------------------------------ НОЧЬ ПРЕРЫВАЕТ РАБОТУ

func _night() -> void:
	var box: OrderBox = _at(5) as OrderBox
	var first: WorkBench = _at(8) as WorkBench
	var second: WorkBench = _at(7) as WorkBench
	var chest: Chest = _at(9) as Chest
	second.sample = IDs.I.NONE
	_order(box, 0, IDs.I.GLASS, 2)
	var went: bool = await wait_until(func() -> bool: return first.state == Workplace.St.WORK, 5.0)
	ok("мастер взял песок на второе стекло", went and chest_count(chest, IDs.I.SAND) == 4 and box.wants(IDs.I.GLASS) == 0)
	Game.time_of_day = 0.8
	var asleep: bool = await wait_until(func() -> bool:
		return first.state == Workplace.St.SLEEP and first._taken.is_empty(), 4.0)
	ok("ночь прервала работу: песок вернулся в сундук, обещанное ящику снято", asleep and chest_count(chest, IDs.I.SAND) == 6
			and box.wants(IDs.I.GLASS) == 1 and box.have(IDs.I.GLASS) == 1,
			"песка %d, ждут %d" % [chest_count(chest, IDs.I.SAND), box.wants(IDs.I.GLASS)])
	Game.time_of_day = 0.2
	var awake: bool = await wait_until(func() -> bool: return first.state == Workplace.St.WORK, 5.0)
	await _finish(first)
	ok("утром мастер доделал заказ", awake and box.have(IDs.I.GLASS) == 2 and chest_count(chest, IDs.I.SAND) == 4,
			"в ящике %d, песка %d" % [box.have(IDs.I.GLASS), chest_count(chest, IDs.I.SAND)])
	_empty(chest)
	_empty(box)


# ------------------------------------------------------------------ ЦЕПОЧКА ЧЕРЕЗ ЯЩИК ЗАКАЗА

## Ящик заказа держит запас между этапами: слитки (2) и зеркало (1). Первый мастер плавит
## слитки в ящик и встаёт; второй берёт их оттуда на зеркало — и первый доплавляет.
func _chain() -> void:
	var box: OrderBox = _at(5) as OrderBox
	var smelter: WorkBench = _at(8) as WorkBench
	var mirrors: WorkBench = _at(7) as WorkBench
	var chest: Chest = _at(9) as Chest
	smelter.sample = IDs.I.COPPER_INGOT
	_order(box, 0, IDs.I.COPPER_INGOT, 2)
	_order(box, 1, IDs.I.MIRROR, 1)
	_fill(chest, IDs.I.COPPER_ORE, 8)
	_fill(chest, IDs.I.GLASS, 1)
	for k in 2:
		await wait_until(func() -> bool: return smelter.state == Workplace.St.WORK, 4.0)
		await _finish(smelter)
	var held: bool = await wait_until(func() -> bool: return smelter.why == Workplace.Why.DONE, 4.0)
	ok("первый мастер наплавил два слитка в ящик заказа и встал", held and box.have(IDs.I.COPPER_INGOT) == 2
			and chest_count(chest, IDs.I.COPPER_ORE) == 4, "слитков %d, руды %d" % [box.have(IDs.I.COPPER_INGOT), chest_count(chest, IDs.I.COPPER_ORE)])
	mirrors.sample = IDs.I.MIRROR
	var took: bool = await wait_until(func() -> bool: return mirrors.state == Workplace.St.WORK, 5.0)
	ok("второй мастер взял слитки из ящика заказа и стекло из сундука", took and box.have(IDs.I.COPPER_INGOT) == 0
			and chest_count(chest, IDs.I.GLASS) == 0)
	await _finish(mirrors)
	for k in 2:
		await wait_until(func() -> bool: return smelter.state == Workplace.St.WORK, 4.0)
		await _finish(smelter)
	var settled: bool = await wait_until(func() -> bool:
		return smelter.why == Workplace.Why.DONE and mirrors.why == Workplace.Why.DONE, 5.0)
	ok("зеркало готово, а слитков в ящике снова два: запас между этапами держится сам", settled
			and box.have(IDs.I.MIRROR) == 1 and box.have(IDs.I.COPPER_INGOT) == 2 and chest_count(chest, IDs.I.COPPER_ORE) == 0
			and box.done(), "зеркал %d, слитков %d, руды %d" % [box.have(IDs.I.MIRROR), box.have(IDs.I.COPPER_INGOT),
			chest_count(chest, IDs.I.COPPER_ORE)])


# ------------------------------------------------------------------ ДОСКА И ПОДСКАЗКИ

func _board_and_hints() -> void:
	var box: OrderBox = _at(5) as OrderBox
	var smelter: WorkBench = _at(8) as WorkBench
	var mirrors: WorkBench = _at(7) as WorkBench
	# Свободный верстак с образцом, заказ на который набран: не затор.
	var master: int = mirrors.worker
	var state0: int = mirrors.state
	mirrors.set_process(false)
	mirrors.worker = 0
	mirrors.state = Workplace.St.EMPTY
	var row: Dictionary = _row_of("Верстак")
	ok("свободный верстак, заказ набран: «образец — зеркало; заказ выполнен», без «?»", String(row.get("text", "")) == "образец — зеркало; заказ выполнен"
			and int(row.get("mark", -1)) == FarmBoard.Mark.IDLE and mirrors.logic_hint() == "Верстак: заказ выполнен"
			and mirrors.status_line().contains("Заказ выполнен"), "%s | %s" % [str(row), mirrors.logic_hint()])
	mirrors.worker = master
	mirrors.state = state0
	mirrors.set_process(true)
	# Раздел «Заказы»: строка на каждую заказанную вещь — сколько лежит из скольких.
	var orders: Dictionary = _section("ЗАКАЗЫ")
	var ingot: Dictionary = _row_in(orders, "Медный слиток")
	ok("доска хозяйства: раздел «Заказы» — набранный заказ с зелёным огоньком и счётом", String(orders.get("note", "")) == "набрано 2 из 2"
			and String(ingot.get("text", "")) == "заказ набран" and String(ingot.get("num", "")) == "2 из 2"
			and int(ingot.get("mark", -1)) == FarmBoard.Mark.OK and int(ingot.get("icon", -1)) == IDs.I.COPPER_INGOT, str(orders))
	box.want_n[0] = 5
	ingot = _row_in(_section("ЗАКАЗЫ"), "Медный слиток")
	ok("не хватает — серая рамка без «?»: это дело работников рядом", String(ingot.get("text", "")).begins_with("не хватает 3")
			and int(ingot.get("mark", -1)) == FarmBoard.Mark.IDLE and String(_section("ЗАКАЗЫ").get("note", "")) == "набрано 1 из 2",
			str(ingot))
	await _bottleneck(box, smelter)
	box.want_n[0] = 2
	# Копилки в этой проверке нет — её доска просит; набранный заказ и стоящие мастера — нет.
	var asks: PackedStringArray = PackedStringArray()
	for line in FarmBoard.build(player)["summary"]:
		if String(line[1]) == "ask" and String(line[0]).begins_with("? "):
			asks.append(String(line[0]))
	ok("заторов из-за заказа на доске нет: набранный заказ и стоящие мастера лапы хозяина не просят",
			asks == PackedStringArray(["? Копилки нет"]), str(asks))
	# Цель E у ящика заказа — сундук: E открывает окно.
	player.global_position = World.cell_to_world(Vector2i(_bx + 4, _row))
	player.vel = Vector2.ZERO
	select_empty_slot()
	aim(box.global_position)
	var hinted: bool = false
	for i in 20:
		await get_tree().physics_frame
		if String(UI.hud.hint_text).begins_with("[E] — заказ · "):
			hinted = true
			break
	var tg: Dictionary = player.interact_target()
	ok("цель E у ящика заказа — сундук, подсказка называет заказ", String(tg.get("kind", "")) == Player.ET_CHEST
			and tg.get("node") == box and hinted, "%s «%s»" % [String(tg.get("kind", "")), UI.hud.hint_text])
	aim(player.global_position + Vector2(0.0, -60.0))
	_empty(box)


## Звено цепочки заказа, на котором встало (#1295, ADR-007, этап 4): строка заказа называет его —
## нехватку припаса у мастера, место без работника, «делает мастер», «никто рядом».
func _bottleneck(box: OrderBox, smelter: WorkBench) -> void:
	smelter.set_process(false)
	var keep: Array = [smelter.worker, smelter.state, smelter.why, smelter.missing]
	smelter.missing = IDs.I.COPPER_ORE
	ok("мастеру не хватает руды — строка заказа так и говорит", String(_row_in(_section("ЗАКАЗЫ"), "Медный слиток").get("text", ""))
			== "не хватает 3 — мастеру не хватает: медная руда", str(_row_in(_section("ЗАКАЗЫ"), "Медный слиток")))
	smelter.missing = IDs.I.NONE
	ok("припасы есть, мастер на месте — «делает мастер»", String(_row_in(_section("ЗАКАЗЫ"), "Медный слиток").get("text", ""))
			== "не хватает 3 — делает мастер")
	smelter.worker = 0
	smelter.state = Workplace.St.EMPTY
	ok("у верстака с образцом нет работника — так и сказано", String(_row_in(_section("ЗАКАЗЫ"), "Медный слиток").get("text", ""))
			== "не хватает 3 — верстаку нужен работник")
	smelter.missing = IDs.I.COPPER_ORE
	ok("нехватка припаса важнее работника: сначала самое узкое место", String(_row_in(_section("ЗАКАЗЫ"), "Медный слиток").get("text", ""))
			== "не хватает 3 — мастеру не хватает: медная руда")
	smelter.worker = int(keep[0])
	smelter.state = int(keep[1])
	smelter.why = int(keep[2])
	smelter.missing = int(keep[3])
	smelter.set_process(true)
	# Цветок заказан, а рядом его никто не делает и не везёт: несёт его только работник при ящике
	# (носильщик, ADR-007, этап 2) — а его у ящика нет.
	var k: int = OrderBox.ROWS - 1
	var was: Array = [box.want_id[k], box.want_n[k]]
	box.want_id[k] = IDs.I.FLOWER
	box.want_n[k] = 4
	ok("цветок рядом никто не делает и не везёт, носильщика нет — «ящику нужен работник»",
			String(_row_in(_section("ЗАКАЗЫ"), "Цветок").get("text", "")) == "не хватает 4 — ящику нужен работник",
			str(_row_in(_section("ЗАКАЗЫ"), "Цветок")))
	box.carrier.worker = 1
	ok("носильщик у ящика есть — «несут из сундуков хозяйства»", String(_row_in(_section("ЗАКАЗЫ"), "Цветок").get("text", ""))
			== "не хватает 4 — несут из сундуков хозяйства")
	box.carrier.worker = 0
	box.want_id[k] = int(was[0])
	box.want_n[k] = int(was[1])
	await wait(0.05)


# ------------------------------------------------------------------ КОРЗИНА

func _basket() -> void:
	var box: OrderBox = _place("OrderBox", 11) as OrderBox
	var basket: WorkBasket = _place("Basket", 12) as WorkBasket
	var chest: Chest = _place("Chest", 10) as Chest
	var tree: Plant = World.add_planted("apple", _bx + 14, _base, -1.0)
	Game._ensure_flora()
	var ti: int = World.plants.find(tree)
	for i in Game.flora.size():
		Game.flora[i] = 0
	Game.flora[ti] = 4
	_order(box, 0, IDs.I.APPLE, 2)
	basket.hire(player, 5)
	var got: bool = await wait_until(func() -> bool: return box.have(IDs.I.APPLE) >= 2, Balance.BASKET_EVERY + 5.0)
	var stood: bool = await wait_until(func() -> bool: return basket.state == Workplace.St.IDLE and basket.why == Workplace.Why.DONE, 5.0)
	ok("корзина набрала два яблока по заказу и встала: остальные — на дереве, сундук рядом пуст", got and stood
			and box.have(IDs.I.APPLE) == 2 and int(Game.flora[ti]) == 2 and chest_count(chest, IDs.I.APPLE) == 0
			and basket.why_short() == "заказ выполнен", "в ящике %d, на дереве %d, в сундуке %d, %s" % [box.have(IDs.I.APPLE),
			int(Game.flora[ti]), chest_count(chest, IDs.I.APPLE), basket.status_line()])
	# Заказ сняли — корзина собирает про запас, как раньше: в сундук.
	_order(box, 0, IDs.I.NONE, 0)
	var rest: bool = await wait_until(func() -> bool: return chest_count(chest, IDs.I.APPLE) >= 2, Balance.BASKET_EVERY + 6.0)
	ok("заказ снят — корзина собирает про запас в сундук", rest and int(Game.flora[ti]) == 0,
			"в сундуке %d, на дереве %d" % [chest_count(chest, IDs.I.APPLE), int(Game.flora[ti])])
	await _basket_refused(box, basket, ti)
	basket.worker = 0


## Рядом один ящик заказа (двор ребёнка 24.12.2026). Плод в нём не заказан — рыбку за новую смену
## работник не берёт; ближний плод не заказан, а дальний заказан — корзина идёт к дальнему.
func _basket_refused(box: OrderBox, basket: WorkBasket, near: int) -> void:
	remove_machine(Vector2i(_bx + 10, _row))   # обычный сундук
	basket.set_process(false)
	Game.flora[near] = 4
	_empty(box)
	ok("рядом один ящик, плод в нём не заказан: дела нет, рыбку за смену не берут",
			basket.setup_missing() == Workplace.Why.CHEST_FULL and basket.only_order_boxes(), "причина %d" % basket.setup_missing())
	var bush: Plant = World.add_planted("sakura", _bx + 16, _base, -1.0)
	Game._ensure_flora()
	var bi: int = World.plants.find(bush)
	Game.flora[bi] = 3
	_order(box, 0, int(Game._plant_info(bi)["item"]), 2)
	ok("ближний плод ящик не берёт, а дальний заказан — корзина идёт к дальнему",
			basket.work_why() == Workplace.Why.NONE and basket._ripe_plant() == bi, "%d, причина %d" % [basket._ripe_plant(), basket.work_why()])
	Game.flora[bi] = 0
	_order(box, 0, IDs.I.APPLE, 2)
	ok("плод заказали — дело есть", basket.setup_missing() == Workplace.Why.NONE and basket.work_why() == Workplace.Why.NONE)
	_fill(box, IDs.I.APPLE, 2)
	ok("заказ набран — за смену платят, как раньше", basket.setup_missing() == Workplace.Why.NONE
			and basket.work_why() == Workplace.Why.DONE)
	_empty(box)
	_order(box, 0, IDs.I.NONE, 0)
	basket.set_process(true)


# ------------------------------------------------------------------ ТЕЛЕЖКА

func _cart() -> void:
	var src: Chest = _place("Chest", 4) as Chest
	var cart: WorkCart = _place("Cart", 5, 0) as WorkCart
	var box: OrderBox = _place("OrderBox", 7) as OrderBox
	_fill(src, IDs.I.COAL, 20)
	_fill(src, IDs.I.STONE, 5)
	_order(box, 0, IDs.I.COAL, 6)
	cart.hire(player, 6)
	var first: bool = await wait_until(func() -> bool: return box.have(IDs.I.COAL) == Balance.CART_LOAD, 8.0)
	var second: bool = await wait_until(func() -> bool: return box.have(IDs.I.COAL) == 6, 10.0)
	var stood: bool = await wait_until(func() -> bool: return cart.state == Workplace.St.IDLE and cart.why == Workplace.Why.DONE, 8.0)
	ok("тележка привезла в ящик заказа шесть углей двумя ходками (4 и 2) и встала: заказ выполнен", first and second and stood
			and chest_count(src, IDs.I.COAL) == 14 and cart.moved == 6 and cart.why_short() == "заказ выполнен",
			"в ящике %d, сзади %d, за смену %d, %s" % [box.have(IDs.I.COAL), chest_count(src, IDs.I.COAL), cart.moved, cart.status_line()])
	ok("камень в ящике заказа не заказан — тележка его туда не везёт", box.have(IDs.I.STONE) == 0 and chest_count(src, IDs.I.STONE) == 5)
	# Дальше по прямой — обычный сундук: набранный ящик тележка проезжает.
	var far: Chest = _place("Chest", 9) as Chest
	var past: bool = await wait_until(func() -> bool: return chest_count(far, IDs.I.COAL) + chest_count(far, IDs.I.STONE) >= Balance.CART_LOAD, 12.0)
	ok("за ящиком заказа стоит сундук — тележка везёт остальное в него, ящик не трогает", past and box.have(IDs.I.COAL) == 6
			and box.have(IDs.I.STONE) == 0, "в сундуке углей %d, камня %d" % [chest_count(far, IDs.I.COAL), chest_count(far, IDs.I.STONE)])
	cart.worker = 0


# ------------------------------------------------------------------ ЧЕРВЬ И ЧИСЛО

func _worm() -> void:
	var box: RequestBox = _place("RequestBox", 5) as RequestBox
	var home: WormBurrow = put_machine("WormBurrow", Vector2i(_bx + 7, _row), 0) as WormBurrow
	var feeder: WormFeeder = put_machine("WormFeeder", Vector2i(_bx + 8, _row), 0) as WormFeeder
	home.adopt(player, 3)
	for k in 8:
		feeder.receive_item(IDs.I.APPLE, 1)
	var load: int = home.load_of(IDs.I.COAL, false)
	ok("новый ящик червя носит без предела", box.keep == 0 and box.keep_text() == "без предела"
			and box.load_under_keep(IDs.I.COAL, load) == load)
	var said: String = Tr.shown(box.step_keep(true))
	ok("«+» — держать угля до 10", box.keep == 10 and said.begins_with("Червь носит: уголь — пока в ящике меньше 10")
			and box.keep_text() == "до 10", said)
	var trips: int = 0
	for k in 5:
		home._try_leave()
		if home.state != WormBurrow.St.AWAY:
			break
		home._come_back()
		trips += 1
	ok("червь носит, пока под числом есть место на целый груз (%d): два рейса — и ждёт" % load, trips == 2
			and chest_count(box, IDs.I.COAL) == 2 * load and home.state == WormBurrow.St.WAIT
			and home.why == WormBurrow.Why.ENOUGH, "рейсов %d, угля %d" % [trips, chest_count(box, IDs.I.COAL)])
	ok("ждёт без затора: подсказка и доска говорят, что груза хватает", home.logic_hint() == "[E] — %s ждёт: груза хватает" % home.worm_name()
			and home.status_line().contains("груза в ящике хватает") and int(_row_of("· червь").get("mark", -1)) == FarmBoard.Mark.IDLE,
			"%s | %s" % [home.logic_hint(), str(_row_of("· червь"))])
	Stall.chest_take(box, IDs.I.COAL, load)
	home._try_leave()
	ok("угля убыло на целый груз — червь снова в рейсе", home.state == WormBurrow.St.AWAY and home.cargo_id == IDs.I.COAL)
	home._come_back()
	# Число меньше груза: ящик пуст — несёт, сколько просили.
	_empty(box)
	box.keep = 3
	home._try_leave()
	home._come_back()
	ok("число меньше груза: в пустой ящик червь несёт ровно сколько просили", chest_count(box, IDs.I.COAL) == 3,
			"угля %d" % chest_count(box, IDs.I.COAL))
	home._try_leave()
	ok("и ждёт, пока уголь не разберут", home.state == WormBurrow.St.WAIT and home.why == WormBurrow.Why.ENOUGH)
	# Ящик полон — по-прежнему затор со знаком «?».
	box.keep = 0
	for s in box.slots:
		s.id = IDs.I.STONE
		s.count = DB.item_max_stack(IDs.I.STONE)
	home._try_leave()
	ok("без числа и с полным ящиком — затор, как раньше", home.state == WormBurrow.St.WAIT and home.why == WormBurrow.Why.BOX_FULL
			and int(_row_of("· червь").get("mark", -1)) == FarmBoard.Mark.ASK)
	_empty(box)
	# Окно: кнопки числа и подпись ряда.
	var panel: InventoryPanel = UI.panel
	panel.open_chest(player, box)
	await wait(0.2)
	box.keep = 10
	panel._click(panel._num_rect(1).get_center(), false)
	ok("окно ящика червя: «+» — до 20, так и сказано", box.keep == 20 and panel.last_feedback.contains("меньше 20"),
			panel.last_feedback)
	panel._click(panel._num_rect(0).get_center(), false)
	panel._click(panel._num_rect(0).get_center(), false)
	ok("дважды «−» — снова без предела", box.keep == 0 and panel.last_feedback.contains("без предела"), panel.last_feedback)
	ok("подсказка кнопок объясняет число", _tip_text(panel._num_tooltip(true)).contains("место на целый груз"))
	panel.close()
	# Сохранение и сеть.
	box.keep = 40
	var twin: RequestBox = RequestBox.new()
	twin.load_state(box.save_state())
	var old: Dictionary = box.save_state()
	old.erase("keeps")
	var plain: RequestBox = RequestBox.new()
	plain.load_state(old)
	ok("число пишется в сохранение; файл без него — без предела", twin.keep == 40 and plain.keep == 0)
	var far: RequestBox = RequestBox.new()
	var used: int = far.apply_net_state(box.net_state())
	ok("число доходит до клиента записью сети", used == box.net_state().size() and far.keep == 40 and far.asks == box.asks)
	ok("команда окна от клиента — то же число", Tr.shown(box.net_cmd(player, RequestBox.ACT_KEEP, 1)).contains("меньше 60") and box.keep == 60
			and Tr.shown(box.net_cmd(player, RequestBox.ACT_KEEP, 0)).contains("меньше 40") and box.keep == 40)
	twin.free()
	plain.free()
	far.free()


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ

func _net_and_save() -> void:
	var box: OrderBox = _place("OrderBox", 5) as OrderBox
	_order(box, 0, IDs.I.GLASS, 8)
	_order(box, 2, IDs.I.MIRROR, 2)
	_fill(box, IDs.I.GLASS, 5)
	var twin: OrderBox = OrderBox.new()
	twin.load_state(box.save_state())
	ok("заказы и груз пишутся в сохранение", twin.target(IDs.I.GLASS) == 8 and twin.row_of(IDs.I.MIRROR) == 2
			and twin.target(IDs.I.MIRROR) == 2 and twin.have(IDs.I.GLASS) == 5 and twin.order_count() == 2)
	var bare: Dictionary = box.save_state()
	bare.erase("orders")
	twin.load_state(bare)
	ok("файл без заказов читается: заказов нет, груз на месте", twin.order_count() == 0 and twin.have(IDs.I.GLASS) == 5)
	var broken: Dictionary = box.save_state()
	broken["orders"] = [[0, IDs.I.GLASS, 500], [1, IDs.I.GLASS, 3], [9, IDs.I.COAL, 3], [2, 99999, 3], "мусор"]
	twin.load_state(broken)
	ok("битая запись заказов не роняет загрузку: число в пределах, повторы и мусор отброшены", twin.order_count() == 1
			and twin.target(IDs.I.GLASS) == OrderBox.MAX_COUNT)
	var far: OrderBox = OrderBox.new()
	var wire: PackedByteArray = box.net_state()
	var used: int = far.apply_net_state(wire)
	ok("заказы, «сколько лежит» и носильщик доходят до клиента записью сети (%d Б)" % wire.size(), used == wire.size()
			and wire.size() == MachineBase.NET_BASE_BYTES + 2 + OrderBox.ROWS * OrderBox.NET_ROW + WorkCarrier.NET_CARRIER
			and far.target(IDs.I.GLASS) == 8 and far.row_of(IDs.I.MIRROR) == 2 and far._net_have[0] == 5 and far._net_have[2] == 0,
			"%d из %d" % [used, wire.size()])
	# Команды окна от героя клиента: образец — вещь из его ячейки рюкзака или из самого ящика.
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	player.inv.slots[3] = ItemStack.new(IDs.I.COAL, 2)
	var picked: String = Tr.shown(box.net_cmd(player, OrderBox.ACT_PICK + 1, 3))
	ok("команда клиента: образец из ячейки его рюкзака — заказ угля", picked.begins_with("Заказ: уголь × 10") and box.row_of(IDs.I.COAL) == 1, picked)
	ok("команды «больше» и «меньше» меняют число той же ячейки", Tr.shown(box.net_cmd(player, OrderBox.ACT_MORE + 1, 0)) == "Заказ: уголь × 12."
			and Tr.shown(box.net_cmd(player, OrderBox.ACT_LESS + 1, 0)) == "Заказ: уголь × 10." and box.target(IDs.I.COAL) == 10)
	var from_box: String = Tr.shown(box.net_cmd(player, OrderBox.ACT_PICK + 3, OrderBox.ARG_FROM_BOX | 0))
	ok("образец из ячейки самого ящика: стекло уже заказано — отказ словами", from_box.contains("уже заказана") and box.order_count() == 3, from_box)
	ok("пустая ячейка — не образец", Tr.shown(box.net_cmd(player, OrderBox.ACT_PICK + 3, 7)).contains("В лапе пусто") and box.order_count() == 3)
	ok("свой ящик заказа — на доске хозяйства виден хозяину", box.mine(player))
	# Соседи берут из ящика заказа, как из сундука: покупатель у прилавка и ракета.
	var stall: Stall = _place("Stall", 7) as Stall
	ok("прилавок рядом видит товар в ящике заказа: покупатель возьмёт его сам", stall != null
			and stall.goods(IDs.I.GLASS) == 5 and stall._stores().has(box) and int(stall.stock().get(IDs.I.GLASS, 0)) == 5
			and Workplace.chests_near(stall.cell, true).has(box))
	remove_machine(stall.cell)
	Game.farm.clear()
	twin.free()
	far.free()
	_empty(box)
	player.inv.slots[3] = ItemStack.new()
