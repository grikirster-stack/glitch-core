extends ScenarioBase
## Ящик запроса: что носить, выбирают в окне ящика, из ряда «что носить» под ячейками с
## грузом (владелец, декабрь 2026: «надо не класть в него, а выбирать, что принести, из
## того, что доступно: ячейки, куда складывается, и внизу — ячейки, где выбирают вид ресурса»).
##  * новый ящик носит уголь; в окне под ячейками — ряд из всех видов груза червя;
##  * тап по ячейке ряда выбирает груз; по выбранному, но не выделенному — выделяет его, по
##    выделенному — снимает; последний снять нельзя;
##  * у каждого груза своё число «держать» (стенд завода, находка 3, #1393): «−» и «+» меняют
##    число выделенного груза, подпись ряда называет его; червь считает по числу своего груза;
##    числа пишутся в сохранение (старый файл с одним числом — оно у всех) и идут по сети;
##    датчик «ЯЩИК» — полон, когда донесено столько каждого груза;
##  * груз, на который червю не хватает снаряжения, под замком: не выбирается, окно говорит,
##    что для него нужно;
##  * выбрано несколько — червь носит их по очереди, рейс за рейсом; полный груз пропускает;
##  * поворот ящика (ПКМ) по-прежнему ставит один следующий образец;
##  * набор грузов пишется в сохранение и идёт по сети; файл без набора читается как один образец;
##  * ряд влезает в окно на всех четырёх экранах и не налезает на ячейки, кнопки и рюкзак;
##  * на мониторе нижний ряд рюкзака стоит над строкой дуг — и у сундука, и у ящика запроса
##    (с рядом «что носить» рюкзак на экране 16:9 наезжал на неё).

const SCREENS: Array = [[Vector2(1280, 720), false, "монитор 16:9"], [Vector2(1280, 960), false, "монитор 4:3"],
		[Vector2(1600, 720), true, "телефон лёжа"], [Vector2(1280, 2844), true, "экран стоя"]]
## Мониторы для проверки нижнего ряда рюкзака: от узкого до сверхширокого.
const DESK_SCREENS: Array = [Vector2(1280, 720), Vector2(1366, 768), Vector2(1600, 900), Vector2(1920, 1080),
		Vector2(2560, 1080), Vector2(1280, 960), Vector2(1280, 1024)]

var _base: int = 0
var _row: int = 0
var _bx: int = 0


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_base = stand_in_corridor(4)
	_row = _base - 1
	_bx = World.beacon_cell.x
	await wait(0.3)
	var box: RequestBox = put_machine("RequestBox", Vector2i(_bx + 5, _row), 0) as RequestBox
	var n: int = WormPets.CARGO.size()
	ok("новый ящик носит уголь: в наборе один груз", box.wanted() == IDs.I.COAL and box.ask_count() == 1 and box.asked(0)
			and box.ask_ids() == [IDs.I.COAL])
	ok("подсказка у ящика зовёт выбрать груз в окне", box.chest_hint() == "[E] — выбрать груз · уголь"
			and box.touch_hint().contains("выбери груз в окне"), box.chest_hint())

	# Окно ящика: ряд «что носить» под ячейками.
	var panel: InventoryPanel = UI.panel
	panel.open_chest(player, box)
	await wait(0.2)
	var seen: int = 0
	for k in n:
		if panel._ask_rect(k).has_area():
			seen += 1
	ok("в окне ящика — ряд из всех видов груза червя", panel.visible and panel._asks_on() and seen == n, "%d из %d" % [seen, n])
	ok("кнопки метки базы у ящика на ПК нет: на её месте ряд", not panel._mark_rect().has_area())
	panel._click(panel._ask_rect(1).get_center(), false)
	ok("клик по медной руде — червь носит уголь и медную руду", box.asked(0) and box.asked(1) and box.ask_count() == 2
			and panel.last_feedback.begins_with("Червь носит: уголь, медная руда"), panel.last_feedback)
	panel._click(panel._ask_rect(5).get_center(), false)
	ok("железная руда без каменного зуба под замком: не выбирается, окно говорит почему", not box.asked(5)
			and box.gear_missing_for(5) == 1 and panel.last_feedback.contains("каменный зуб"), panel.last_feedback)
	var tip: String = _tip_text(panel._ask_tooltip(5))
	ok("подсказка ячейки под замком — что нужно и где это надеть", tip.contains("каменный зуб") and tip.contains("E у норы"), tip)
	# Своё число у каждого груза: выделена медная руда (её только что выбрали) — «+» меняет её число.
	ok("выбранный груз выделен: подпись ряда называет его", panel.ask_focus() == 1)
	panel._click(panel._num_rect(1).get_center(), false)
	ok("«+» — держать медной руды до 10, угля — по-прежнему без предела", box.keep_of(1) == 10 and box.keep_of(0) == 0
			and panel.last_feedback.begins_with("Червь носит: медная руда — пока в ящике меньше 10"), panel.last_feedback)
	panel._click(panel._ask_rect(0).get_center(), false)
	ok("клик по выбранному, но не выделенному углю — выделен, не снят: «−» и «+» теперь про него", box.asked(0)
			and panel.ask_focus() == 0 and panel.last_feedback.begins_with("Уголь: держать без предела"), panel.last_feedback)
	panel._click(panel._num_rect(1).get_center(), false)
	panel._click(panel._num_rect(1).get_center(), false)
	ok("«+» дважды — угля до 20, медной руды — по-прежнему до 10", box.keep_of(0) == 20 and box.keep_of(1) == 10,
			"%d / %d" % [box.keep_of(0), box.keep_of(1)])
	var row_tip: String = _tip_text(panel._ask_tooltip(1))
	ok("подсказка невыделенного груза — его число и что даст тап", row_tip.contains("Держать: до 10") and row_tip.contains("выделить"),
			row_tip)
	ok("червь считает по числу своего груза", box.load_under_keep(IDs.I.COAL, 6) == 6 and box.load_under_keep(IDs.I.COPPER_ORE, 6) == 6
			and box.load_under_keep(IDs.I.STONE, 6) == 6)
	box.put(IDs.I.COPPER_ORE, 6)
	ok("медной руды 6 при числе 10 — места на целый груз нет, а угля 0 при числе 20 — есть",
			box.load_under_keep(IDs.I.COPPER_ORE, 6) == 0 and box.load_under_keep(IDs.I.COAL, 6) == 6)
	Stall.chest_take(box, IDs.I.COPPER_ORE, 6)
	panel._click(panel._ask_rect(0).get_center(), false)
	ok("клик по выделенному углю — снят; следующим идёт медная руда", not box.asked(0) and box.ask_count() == 1
			and box.wanted() == IDs.I.COPPER_ORE, DB.item_name(box.wanted()))
	panel._click(panel._ask_rect(1).get_center(), false)
	ok("последний груз снять нельзя: что-то червь носить должен", box.asked(1) and box.ask_count() == 1
			and panel.last_feedback.contains("Что-то червь носить должен"), panel.last_feedback)
	panel._click(panel._ask_rect(1).get_center(), true)
	ok("правая кнопка по ряду ничего не меняет", box.ask_count() == 1 and box.asked(1))
	await _screens(panel, box)
	await _desk_bottom(panel, box)
	panel.close()

	# Червь носит выбранное по очереди.
	var burrow: WormBurrow = put_machine("WormBurrow", Vector2i(_bx + 7, _row), 0) as WormBurrow
	var feeder: WormFeeder = put_machine("WormFeeder", Vector2i(_bx + 8, _row), 0) as WormFeeder
	burrow.adopt(player, 3)
	for k in 6:
		feeder.receive_item(IDs.I.APPLE, 1)
	box.toggle_ask(0)
	ok("выбраны уголь и медная руда; очередь начинается с медной", box.ask_ids() == [IDs.I.COPPER_ORE, IDs.I.COAL], str(box.ask_ids()))
	var got: Array = []
	for trip in 3:
		burrow._try_leave()
		got.append(burrow.cargo_id)
		burrow._come_back()
	ok("три рейса: медная руда, уголь, медная руда — по очереди", got == [IDs.I.COPPER_ORE, IDs.I.COAL, IDs.I.COPPER_ORE]
			and chest_count(box, IDs.I.COAL) == burrow.load_of(IDs.I.COAL, false)
			and chest_count(box, IDs.I.COPPER_ORE) == 2 * burrow.load_of(IDs.I.COPPER_ORE, false), str(got))
	ok("этикетка ящика — груз следующего рейса", box.wanted() == IDs.I.COAL, DB.item_name(box.wanted()))
	ok("подсказка считает набор: «и ещё 1»", box.chest_hint() == "[E] — выбрать груз · уголь и ещё 1", box.chest_hint())
	# Набор: уголь и железная руда; зуба нет — червь носит то, что ему по зубам, и не встаёт.
	box.asks = (1 << 0) | (1 << 5)
	box.dir = 5
	burrow._try_leave()
	ok("в наборе груз не по зубам — червь не ждёт, а несёт другой из набора", burrow.cargo_id == IDs.I.COAL
			and burrow.state == WormBurrow.St.AWAY and box.missing_gear() == 0, DB.item_name(burrow.cargo_id))
	burrow._come_back()
	box.asks = 1 << 5
	box.dir = 5
	burrow._try_leave()
	ok("в наборе только груз не по зубам — ждёт снаряжения и говорит хозяину", burrow.state == WormBurrow.St.WAIT
			and burrow.why == WormBurrow.Why.NO_GEAR and box.missing_gear() == 1 and note_has("каменный зуб")
			and box.chest_hint().begins_with("Нужен каменный зуб"), box.chest_hint())

	# Поворот — один следующий образец, как раньше.
	box.asks = (1 << 0) | (1 << 1)
	box.dir = 0
	box.turn()
	ok("поворот ящика ставит один следующий образец", box.ask_count() == 1 and box.wanted() == IDs.I.COPPER_ORE and box.asked(1))

	# Сохранение и сеть.
	box.asks = (1 << 1) | (1 << 2) | (1 << 4)
	box.dir = 2
	var twin: RequestBox = RequestBox.new()
	twin.load_state(box.save_state())
	ok("набор грузов пишется в сохранение", twin.asks == box.asks and twin.dir == 2 and twin.wanted() == IDs.I.STONE)
	var old: Dictionary = box.save_state()
	old.erase("asks")
	twin.load_state(old)
	ok("файл до набора грузов: набор — один образец, что стоял", twin.ask_count() == 1 and twin.wanted() == IDs.I.STONE)
	var far: RequestBox = RequestBox.new()
	var used: int = far.apply_net_state(box.net_state())
	ok("набор и текущий груз доходят до клиента записью сети", used == box.net_state().size() and far.asks == box.asks
			and far.dir == box.dir)
	# Числа по грузам: в сохранение и по сети; старый файл с одним числом — оно у всех.
	box.keep = 0
	box.keeps[1] = 20
	box.keeps[2] = 60
	twin.load_state(box.save_state())
	var kept_net: RequestBox = RequestBox.new()
	kept_net.apply_net_state(box.net_state())
	ok("числа по грузам пишутся в сохранение и доходят до клиента", twin.keeps == box.keeps and kept_net.keeps == box.keeps,
			"%s / %s" % [str(twin.keeps), str(kept_net.keeps)])
	var single: Dictionary = box.save_state()
	single.erase("keeps")
	single["keep"] = 40
	twin.load_state(single)
	var all40: bool = true
	for v in twin.keeps:
		all40 = all40 and v == 40
	ok("файл до чисел по грузам: одно число — у всех грузов", all40, str(twin.keeps))
	ok("команда окна от клиента — число своего груза", Tr.shown(box.net_cmd(player, RequestBox.ACT_KEEP, RequestBox.keep_arg(2, true)))
			.contains("меньше 80") and box.keeps[2] == 80 and box.keeps[1] == 20)
	# Датчик «ЯЩИК»: у каждого выбранного груза есть число — полон, когда донесено столько каждого.
	_empty_box(box)
	box.asks = (1 << 1) | (1 << 2)
	ok("датчик: камня и медной руды нет — ящик не полон", not BeamSensor.full_box(box))
	box.put(IDs.I.COPPER_ORE, 20)
	box.put(IDs.I.STONE, 80)
	ok("датчик: медной руды 20 из 20, камня 80 из 80 — полон", BeamSensor.full_box(box))
	box.keeps[2] = 0
	ok("датчик: у камня нет предела — ящик полон, только когда нет пустой ячейки", not BeamSensor.full_box(box))
	_empty_box(box)
	kept_net.free()
	ok("команда окна от клиента — тот же выбор", Tr.shown(box.net_cmd(player, RequestBox.ACT_ASK, 0)).begins_with("Червь носит")
			and box.asked(0))
	twin.free()
	far.free()
	for dx in [5, 7, 8]:
		remove_machine(Vector2i(_bx + dx, _row))
	player.invuln = 0.0
	clear_input()
	finish()


func _empty_box(box: Chest) -> void:
	for s in box.slots:
		s.take(s.count)


## Подсказка ячейки одной строкой.
func _tip_text(lines: Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for l in lines:
		parts.append(String(l["t"]))
	return " | ".join(parts)


## Мониторы: нижний ряд рюкзака — над строкой дуг, у сундука и у ящика запроса. Окно 16:9
## широкое, но невысокое: ячейки в нём крупные, а под ячейками ящика запроса ещё ряд «что
## носить» — последний ряд рюкзака наезжал на «Дуги 0/6». Теперь шаг ячеек уступает.
func _desk_bottom(panel: InventoryPanel, box: RequestBox) -> void:
	var touch0: bool = UI.touch_on
	var scale0: float = UI.ui_scale
	UI.touch_on = false
	var plain: Chest = put_machine("Chest", Vector2i(_bx + 7, _row), 0) as Chest
	var fails: Array = []
	var steps: Array = []
	# «Размер интерфейса» 100 % и 250 %: с крупным окно на любом экране 16:9 — наименьшей высоты.
	for ui_scale in [1.0, 2.5]:
		UI.set_ui_scale(float(ui_scale), false)
		for canvas in DESK_SCREENS:
			UI.force_canvas = canvas
			var pair: Array = []
			for target in [plain, box]:
				panel.open_chest(player, target)
				panel._sync()
				var label: String = "%d×%d при %d %%, %s" % [int(canvas.x), int(canvas.y), int(float(ui_scale) * 100.0),
						"ящик запроса" if target == box else "сундук"]
				if panel.lay() != InventoryPanel.Lay.DESK:
					fails.append("%s: раскладка не ПК" % label)
					continue
				var last: Rect2 = panel._inv_slot_rect(player.inv.size - 1)
				var goal_top: float = panel._panel_pos().y + panel._goal_y() - float(UI.FONT["small"])
				if last.end.y > goal_top:
					fails.append("%s: нижний ряд рюкзака (до %.0f) наезжает на строку дуг (с %.0f)" % [label, last.end.y, goal_top])
				if panel._cell() < InventoryPanel.INV_SLOT or panel._cell() > InventoryPanel.DESK_CELL_MAX:
					fails.append("%s: шаг ячеек %d" % [label, panel._cell()])
				pair.append(panel._cell())
			steps.append(pair)
	UI.force_canvas = Vector2.ZERO
	UI.set_ui_scale(scale0, false)
	UI.touch_on = touch0
	remove_machine(plain.cell)
	panel.open_chest(player, box)
	panel._sync()
	await wait(0.1)
	ok("мониторы (%d, интерфейс 100 и 250 %%): нижний ряд рюкзака над строкой дуг — у сундука и у ящика запроса"
			% DESK_SCREENS.size(), fails.is_empty(), "; ".join(PackedStringArray(fails.slice(0, 4))))
	# 16:9: у сундука шаг прежний, крупный; у ящика запроса — меньше ровно настолько, чтобы встать.
	ok("экран 16:9: сундук — на прежнем крупном шаге, ящик запроса — чуть мельче", steps.size() == 2 * DESK_SCREENS.size()
			and (steps[0] as Array).size() == 2 and int(steps[0][0]) == InventoryPanel.DESK_CELL_MAX
			and int(steps[0][1]) < int(steps[0][0]) and int(steps[0][1]) >= InventoryPanel.DESK_CELL_MAX - 4,
			"шаги [сундук, ящик] по экранам: %s" % str(steps))


## Четыре экрана: ряд «что носить» в окне и врозь с ячейками ящика, кнопками и рюкзаком.
func _screens(panel: InventoryPanel, box: RequestBox) -> void:
	var touch0: bool = UI.touch_on
	var fails: Array = []
	for screen in SCREENS:
		UI.touch_on = bool(screen[1])
		UI.force_canvas = screen[0]
		panel.open_chest(player, box)
		panel._sync()
		var label: String = String(screen[2])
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
		for k in WormPets.CARGO.size():
			var r: Rect2 = panel._ask_rect(k)
			if not win.encloses(r):
				fails.append("%s: ячейка груза %d за краем окна %s" % [label, k, str(r)])
			if r.size.x < (40.0 if bool(screen[1]) else 28.0):
				fails.append("%s: ячейка груза %d мала: %s" % [label, k, str(r.size)])
			for o in others:
				if (o as Rect2).has_area() and r.intersects(o):
					fails.append("%s: ячейка груза %d налезает на %s" % [label, k, str(o)])
		# Рюкзак и нижние строки окна не уехали за край.
		if panel._inv_end_y() > panel._panel_size().y - 20.0:
			fails.append("%s: рюкзак ниже окна (%.0f при высоте %.0f)" % [label, panel._inv_end_y(), panel._panel_size().y])
	UI.force_canvas = Vector2.ZERO
	UI.touch_on = touch0
	panel.open_chest(player, box)
	panel._sync()
	await wait(0.1)
	ok("четыре экрана: ряд «что носить» в окне и врозь с ячейками, кнопками и рюкзаком", fails.is_empty(),
			"; ".join(PackedStringArray(fails.slice(0, 5))))
