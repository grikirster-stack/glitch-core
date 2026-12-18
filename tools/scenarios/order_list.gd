extends ScenarioBase
## Вещь заказа — из списка, без вещи в лапе (ADR-007, § 3.8; #1362).
##  * пустая лапа, тап по пустой ячейке ряда «что держать» — поверх окна ящика список вещей (окно
##    образца): что герой держал в лапах (рюкзак помнит), что умеет делать лапками, что лежит в
##    ящике; «убрать заказ» в нём нет; окно ящика под списком открыто, ввод забирает список;
##  * выбрал стекло — заказ стекла на 10, список закрылся, ячейка выбрана, окно ящика говорит
##    «Заказ: стекло × 10»;
##  * второй тап по выбранной ячейке — тот же список: первая клетка «убрать заказ», стекло в
##    рамке; выбрал уголь — заказ сменился; «убрать заказ» — заказ снят;
##  * Esc, E и «назад» телефона закрывают только список — окно ящика остаётся; закрыли окно
##    ящика — список закрылся сам; с углём в лапе тап по ячейке ставит его сразу, как раньше;
##  * хост: команда окна клиента «вещь из списка» (OrderBox.list_act) ставит заказ в свою ячейку,
##    номер вещи больше 255 укладывается в команду целиком; вещь, которой герой не знает, — отказ;
##  * четыре экрана: окно списка на холсте, кнопки и клетки внутри, видно не меньше двух строк.
## Клиент по сети — в mp_order_box.

const SCREENS: Array = [[Vector2(1280, 720), false, "монитор 16:9"], [Vector2(1280, 960), false, "монитор 4:3"],
		[Vector2(1600, 720), true, "телефон лёжа"], [Vector2(1280, 2844), true, "экран стоя"]]

var _row: int = 0
var _bx: int = 0
var _seen0: Dictionary = {}
var _box: OrderBox = null


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_row = stand_in_corridor(1) - 1
	_bx = World.beacon_cell.x
	Game.farm.clear()
	_seen0 = player.inv.seen_items.duplicate()
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	# Рюкзак помнит: стекло и уголь герой держал в лапах.
	player.inv.mark_seen(IDs.I.GLASS)
	player.inv.mark_seen(IDs.I.COAL)
	player.inv.changed.emit()
	_box = put_machine("OrderBox", Vector2i(_bx + 3, _row), 0) as OrderBox
	_box.owner_uid = WormPets.uid_of(player)
	Inventory.stack_into(_box.slots, IDs.I.CLAY, 2)   # глина лежит в самом ящике
	await wait(0.3)
	await _pick_empty()
	await _change_and_drop()
	await _list_keys()
	_host_cmd()
	await _screens()
	_cleanup()
	finish()


## Клавиша настоящим событием — нажать и отпустить (UI._mute_e ждёт, пока E отпустят).
func _key_tap(code: int) -> void:
	key_event(code)
	await wait(0.1)
	var up: InputEventKey = InputEventKey.new()
	up.keycode = code
	up.pressed = false
	Input.parse_input_event(up)
	await wait(0.05)


## Пролистать список, пока клетка i не встанет на экран, и нажать на неё; false — не нашлась.
func _press_item(list: SamplePanel, id: int) -> bool:
	var i: int = list.choices().find(id)
	if i < 0:
		return false
	list.scroll = 0
	while not list.cell_rect(i).has_area() and list.scroll < list.max_scroll():
		list.scroll_by(1)
	if not list.cell_rect(i).has_area():
		return false
	list.click(list.cell_rect(i).get_center())
	return true


func _open_box() -> InventoryPanel:
	var panel: InventoryPanel = UI.panel
	panel.open_chest(player, _box)
	panel._sync()
	return panel


# ------------------------------------------------------------------ ПУСТАЯ ЯЧЕЙКА

func _pick_empty() -> void:
	var panel: InventoryPanel = _open_box()
	await wait(0.1)
	var list: SamplePanel = UI.sample
	panel._click(panel._order_rect(0).get_center(), false)
	ok("пустая лапа, пустая ячейка — поверх окна ящика список вещей, окно ящика открыто", list.over_panel()
			and list.order_box == _box and list.order_row == 0 and panel.visible and panel.chest == _box and UI.blocking(),
			"список %s, окно %s" % [str(list.visible), str(panel.visible)])
	var choices: Array = list.choices()
	var hand: int = IDs.I.NONE
	for r in DB.recipes:
		if String(r.get("station", "hand")) == "hand" and DB.recipe_unlocked(r, player) and OrderBox.can_order(int(r["out"])):
			hand = int(r["out"])
			break
	ok("в списке — что держал (стекло, уголь), что умеешь делать лапками и что лежит в ящике (глина); «убрать заказ» нет",
			choices.has(IDs.I.GLASS) and choices.has(IDs.I.COAL) and choices.has(IDs.I.CLAY)
			and (hand == IDs.I.NONE or choices.has(hand)) and not choices.has(IDs.I.NONE), "%d вещей" % choices.size())
	var unknown: int = _unknown_item(choices)
	ok("вещи, которой герой не держал и не умеет делать, в списке нет", unknown == IDs.I.NONE or not choices.has(unknown),
			DB.item_name(unknown))
	ok("заголовок и строка внизу — про ящик заказа", list.title() == "ЯЩИК ЗАКАЗА — что держать"
			and list.now_line() == "Ячейка пуста: выбери вещь — закажется 10, число поменяешь «−» и «+»."
			and list.status_line() == "В этом ящике пока нет заказов.", "%s | %s" % [list.now_line(), list.status_line()])
	ok("нажал на стекло — заказ стекла на 10, список закрылся, окно ящика осталось и говорит, что заказано",
			_press_item(list, IDs.I.GLASS) and _box.target(IDs.I.GLASS) == OrderBox.DEFAULT_COUNT and not list.visible
			and panel.visible and panel._order_sel == 0 and panel.last_feedback.begins_with("Заказ: стекло × 10"),
			panel.last_feedback)
	# С вещью в лапе — как раньше: тап по пустой ячейке ставит её сразу, список не открывается.
	player.inv.slots[0] = ItemStack.new(IDs.I.COAL, 4)
	player.inv.changed.emit()
	panel._sync()
	panel._click(panel._inv_slot_rect(0).get_center(), false)
	panel._click(panel._order_rect(1).get_center(), false)
	ok("уголь в лапе — тап по пустой ячейке ставит его сразу, без списка", _box.target(IDs.I.COAL) == OrderBox.DEFAULT_COUNT
			and not list.visible and panel.held.id == IDs.I.COAL, panel.last_feedback)
	panel._click(panel._inv_slot_rect(0).get_center(), false)
	player.inv.slots[0] = ItemStack.new()
	player.inv.changed.emit()
	_box.drop_order(1)


# ------------------------------------------------------------------ СМЕНИТЬ И УБРАТЬ

func _change_and_drop() -> void:
	var panel: InventoryPanel = UI.panel
	var list: SamplePanel = UI.sample
	panel._order_sel = 2
	panel._click(panel._order_rect(0).get_center(), false)
	ok("тап по ячейке с заказом — она выбрана, окно говорит, сколько лежит; списка нет", panel._order_sel == 0
			and not list.visible and panel.last_feedback.begins_with("Стекло: есть 0 из 10"), panel.last_feedback)
	var tip: String = _tip_text(panel._order_tooltip(0))
	ok("подсказка выбранной ячейки: тап — сменить вещь или убрать заказ", tip.contains("сменить вещь или убрать заказ"), tip)
	panel._click(panel._order_rect(0).get_center(), false)
	var choices: Array = list.choices()
	ok("второй тап по выбранной ячейке — список: первая клетка «убрать заказ», стекло в рамке", list.over_panel()
			and not choices.is_empty() and int(choices[0]) == IDs.I.NONE and list.label_of(IDs.I.NONE) == "убрать заказ"
			and list._now() == IDs.I.GLASS and list.status_line() == "Заказано: стекло 0/10.", list.status_line())
	ok("выбрал уголь — в ячейке уголь на 10, стекла в заказах нет", _press_item(list, IDs.I.COAL)
			and _box.target(IDs.I.COAL) == OrderBox.DEFAULT_COUNT and _box.target(IDs.I.GLASS) == 0 and _box.row_of(IDs.I.COAL) == 0
			and not list.visible, panel.last_feedback)
	panel._click(panel._order_rect(0).get_center(), false)
	ok("«убрать заказ» — заказ снят, окно ящика говорит какой", list.over_panel() and _press_item(list, IDs.I.NONE)
			and _box.order_count() == 0 and panel.last_feedback == "Заказ снят: уголь.", panel.last_feedback)


func _tip_text(lines: Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for l in lines:
		parts.append(String(l["t"]))
	return " | ".join(parts)


# ------------------------------------------------------------------ КЛАВИШИ

func _list_keys() -> void:
	var panel: InventoryPanel = UI.panel
	var list: SamplePanel = UI.sample
	panel._click(panel._order_rect(1).get_center(), false)
	await _key_tap(KEY_ESCAPE)
	ok("Esc закрывает только список — окно ящика открыто", list.visible == false and panel.visible and panel.chest == _box)
	panel._click(panel._order_rect(1).get_center(), false)
	ok("список снова открыт", list.over_panel())
	await _key_tap(KEY_E)
	ok("E закрывает только список", not list.visible and panel.visible)
	panel._click(panel._order_rect(1).get_center(), false)
	UI.go_back()
	ok("«назад» телефона закрывает только список", not list.visible and panel.visible and panel.chest == _box)
	panel._click(panel._order_rect(1).get_center(), false)
	panel.close()
	await wait(0.1)
	ok("закрыли окно ящика — список закрылся сам", not list.visible and not UI.blocking())
	_open_box()
	await wait(0.1)


# ------------------------------------------------------------------ КОМАНДА КЛИЕНТА НА ХОСТЕ

func _host_cmd() -> void:
	ok("номер вещи больше 255 укладывается в команду целиком", OrderBox.list_act(1, 300) == 33 and OrderBox.list_arg(300) == 44)
	var said: String = Tr.shown(_box.net_cmd(player, OrderBox.list_act(2, IDs.I.GLASS), OrderBox.list_arg(IDs.I.GLASS)))
	ok("команда клиента «стекло из списка в третью ячейку» — заказ в ней", _box.row_of(IDs.I.GLASS) == 2
			and _box.target(IDs.I.GLASS) == OrderBox.DEFAULT_COUNT and said.begins_with("Заказ: стекло × 10"), said)
	var unknown: int = _unknown_item(_box.order_choices(player, 3))
	if unknown != IDs.I.NONE:
		said = Tr.shown(_box.net_cmd(player, OrderBox.list_act(3, unknown), OrderBox.list_arg(unknown)))
		ok("вещь, которой герой не знает, из списка не заказать", _box.target(unknown) == 0
				and said == "Такую вещь заказать нельзя.", said)
	said = Tr.shown(_box.net_cmd(player, OrderBox.list_act(2, IDs.I.NONE), OrderBox.list_arg(IDs.I.NONE)))
	ok("команда «убрать заказ» снимает заказ ячейки", _box.order_count() == 0 and said == "Заказ снят: стекло.", said)


## Настоящая вещь, которую можно заказать, но которой нет в списке choices (IDs.I.NONE — нет такой).
func _unknown_item(choices: Array) -> int:
	var ids: Array = DB.item_defs.keys()
	ids.sort()
	for id in ids:
		if OrderBox.can_order(int(id)) and not choices.has(int(id)) and not player.inv.has_seen(int(id)):
			return int(id)
	return IDs.I.NONE


# ------------------------------------------------------------------ ЭКРАНЫ

func _screens() -> void:
	var list: SamplePanel = UI.sample
	var touch0: bool = UI.touch_on
	var fails: Array = []
	for screen in SCREENS:
		UI.touch_on = bool(screen[1])
		UI.force_canvas = screen[0]
		UI._apply_scale()
		var panel: InventoryPanel = _open_box()
		await wait(0.05)
		panel._click(panel._order_rect(0).get_center(), false)
		await wait(0.05)
		if not list.over_panel():
			fails.append("%s: список не открылся" % screen[2])
			continue
		var label: String = String(screen[2])
		var pr: Rect2 = list.window_rect()
		if not Rect2(Vector2.ZERO, list.size).grow(0.5).encloses(pr):
			fails.append("%s: окно %s вне холста %s" % [label, str(pr), str(list.size)])
		var grid: Vector2i = list.grid_size()
		if grid.y < 2 or grid.x < 3:
			fails.append("%s: сетка %d × %d" % [label, grid.x, grid.y])
		var bs: Dictionary = list.buttons()
		for name in bs:
			if not pr.grow(0.5).encloses(bs[name] as Rect2):
				fails.append("%s: «%s» вне окна" % [label, name])
		list.close()
		panel.close()
	UI.force_canvas = Vector2.ZERO
	UI.touch_on = touch0
	UI._apply_scale()
	ok("четыре экрана: список на холсте, кнопки и клетки в окне, видно ≥ 2 строк", fails.is_empty(),
			"; ".join(fails.slice(0, 4)))


func _cleanup() -> void:
	UI.sample.close()
	UI.panel.close()
	if _box != null and is_instance_valid(_box):
		for s in _box.slots:
			s.take(s.count)
		remove_machine(_box.cell)
	player.inv.seen_items = _seen0
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	player.inv.changed.emit()
	Game.farm.clear()
	player.invuln = 0.0
	clear_input()
