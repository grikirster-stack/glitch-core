extends ScenarioBase
## Образец верстака и тележки — из списка в окне (ADR-007, этап 0; #1309).
##  * E у своего верстака, когда в лапе не годный образец (камень), открывает окно образца, а
##    не говорит строку: «без образца» первым, дальше только то, что герой умеет делать лапками
##    (стекло есть, вещи с закрытым рецептом нет); окно забирает ввод у мира;
##  * нажал на стекло — образец стекло, внизу сказано, что нужно мастеру; «без образца» —
##    образец снят, мастер ждёт; E и Esc закрывают окно; E со стеклом в лапе окна не
##    открывает — ставит образец сразу, как раньше;
##  * тележка: «всё подряд», вещи из сундука за ней и из рюкзака; выбрал уголь — возит только
##    уголь; «всё подряд» — снова всё;
##  * прокрутка: колесо, кнопка ▼ и ↓ доводят список до конца — последняя вещь видна и
##    выбирается — встаёт в очередь образцов вторым номером; палец, который листает, вещь не
##    выбирает, короткий тап — выбирает: стекло из очереди уходит, ещё тап — снова в ней;
##  * четыре экрана (монитор 16:9 и 4:3, телефон лёжа, экран стоя): окно на холсте, кнопки и
##    клетки внутри окна, клетки не налезают на колонку прокрутки, видно не меньше двух строк;
##  * чужой верстак окна не открывает (E говорит, чем занят); отошёл — окно закрылось само.

const SCREENS: Array = [[Vector2(1280, 720), false, "монитор 16:9"], [Vector2(1280, 960), false, "монитор 4:3"],
		[Vector2(1600, 720), true, "телефон лёжа"], [Vector2(1280, 2844), true, "экран стоя"]]

var _row: int = 0
var _bx: int = 0
var _uid: int = 0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_row = stand_in_corridor(1) - 1
	_bx = World.beacon_cell.x
	_uid = WormPets.uid_of(player)
	Game.farm.clear()
	player.inv.mark_seen(IDs.I.SAND)   # песок видели — рецепт стекла открыт
	await wait(0.3)
	await _bench_window()
	await _bench_quick()
	await _cart_window()
	await _scrolling()
	await _screens()
	await _foreign_and_far()
	UI.sample.close()
	clear_input()
	finish()


func _place(kind: String, dx: int, d: int = 0) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), d)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	return m


## Вещь id в лапу (ячейка 0 хотбара); IDs.I.NONE — пустая лапа.
func _hold(id: int) -> void:
	player.inv.slots[0] = ItemStack.new(id, 3) if id != IDs.I.NONE else ItemStack.new()
	player.inv.selected = 0
	player.inv.changed.emit()


## E по постройке m так, как жмёт игрок: курсор на ней, клавиша — шов героя.
func _press_e(m: Node2D) -> void:
	aim(m.global_position)
	await wait(0.15)
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	await wait(0.2)


## Клавиша настоящим событием — нажать и отпустить: E, зажатая навсегда, глушила бы E героя в
## следующих сценариях того же прогона (UI._mute_e ждёт, пока её отпустят).
func _key_tap(code: int) -> void:
	key_event(code)
	await wait(0.1)
	var up: InputEventKey = InputEventKey.new()
	up.keycode = code
	up.pressed = false
	Input.parse_input_event(up)
	await wait(0.05)


## Пролистать окно, пока клетка i не встанет на экран; true — встала.
func _reveal(panel: SamplePanel, i: int) -> bool:
	panel.scroll = 0
	while not panel.cell_rect(i).has_area() and panel.scroll < panel.max_scroll():
		panel.scroll_by(1)
	return panel.cell_rect(i).has_area()


# ------------------------------------------------------------------ ВЕРСТАК

func _bench_window() -> void:
	var bench: WorkBench = _place("Bench", 4) as WorkBench
	_place("Chest", 5)
	await wait(0.2)
	var panel: SamplePanel = UI.sample
	_hold(IDs.I.STONE)
	ok("камень в лапе — не образец: E его не поставит", bench != null and not bench.quick_sample(player))
	UI.hud.notes = []
	await _press_e(bench)
	ok("E у своего верстака без годной вещи в лапе — окно образца, а не строка", panel.visible and panel.place == bench
			and not note_has("Образец"), "окно %s" % str(panel.visible))
	ok("окно забирает ввод у мира", UI.blocking())
	var list: Array = panel.choices()
	ok("первая клетка — «без образца», стекло в списке", not list.is_empty() and int(list[0]) == IDs.I.NONE
			and list.has(IDs.I.GLASS), "%d вещей" % list.size())
	var all_hand: bool = true
	for id in list:
		if int(id) != IDs.I.NONE and WorkBench.recipe_for(int(id), player).is_empty():
			all_hand = false
	var locked: int = IDs.I.NONE
	for r in DB.recipes:
		if String(r.get("station", "hand")) == "hand" and not DB.recipe_unlocked(r, player):
			locked = int(r["out"])
			break
	ok("в списке только то, что герой умеет делать лапками; закрытого рецепта нет", all_hand
			and (locked == IDs.I.NONE or not list.has(locked)), DB.item_name(locked))
	ok("строка внизу: образца нет", panel.now_line() == "Образца нет: мастер ждёт. Выбери, что ему делать.", panel.now_line())
	var gi: int = list.find(IDs.I.GLASS)
	ok("клетка стекла на экране", _reveal(panel, gi))
	panel.click(panel.cell_rect(gi).get_center())
	ok("нажал на стекло — образец стекло, внизу сказано, что нужно мастеру", bench.sample == IDs.I.GLASS
			and panel.note.contains("песок × 2"), panel.note)
	ok("строка «сейчас» — стекло из песка", panel.now_line() == "Сейчас: стекло — из: песок × 2", panel.now_line())
	_reveal(panel, 0)
	panel.click(panel.cell_rect(0).get_center())
	ok("«без образца» — образец снят, мастер ждёт", bench.sample == IDs.I.NONE and panel.note.contains("Образец снят"),
			panel.note)
	panel.click(panel.cell_rect(0).get_center())
	ok("«без образца» ещё раз — «и так нет»", bench.sample == IDs.I.NONE and panel.note.contains("и так нет"), panel.note)
	await _key_tap(KEY_E)
	ok("E закрывает окно", not panel.visible and not UI.blocking())
	await wait(0.2)
	await _press_e(bench)
	ok("E снова открывает окно", panel.visible)
	await _key_tap(KEY_ESCAPE)
	ok("Esc закрывает окно", not panel.visible)


func _bench_quick() -> void:
	var bench: WorkBench = World.machines.get(Vector2i(_bx + 4, _row)) as WorkBench
	var panel: SamplePanel = UI.sample
	await wait(0.3)
	_hold(IDs.I.GLASS)
	UI.hud.notes = []
	await _press_e(bench)
	ok("E со стеклом в лапе окна не открывает — образец сразу, как раньше", not panel.visible
			and bench.sample == IDs.I.GLASS and note_has("Образец — Стекло"), "окно %s, образец %d" % [str(panel.visible), bench.sample])
	await wait(0.2)
	await _press_e(bench)
	ok("то же стекло в лапе — уже образец: E открывает окно, стекло в рамке", panel.visible
			and panel.choices().find(bench.sample) >= 0 and bench.sample == IDs.I.GLASS)
	panel.close()


# ------------------------------------------------------------------ ТЕЛЕЖКА

func _cart_window() -> void:
	# Сундук за тележкой (слева), тележка носом вправо, сундук впереди.
	var src: Chest = _place("Chest", 10) as Chest
	var cart: WorkCart = _place("Cart", 11, 0) as WorkCart
	_place("Chest", 13)
	src.receive_item(IDs.I.COAL, 5)
	src.receive_item(IDs.I.LOG, 4)
	stand_at_cell(Vector2i(_bx + 12, _row))
	await wait(0.3)
	var panel: SamplePanel = UI.sample
	_hold(IDs.I.STONE)
	await _press_e(cart)
	ok("E у своей тележки с камнем в лапе (его нет в сундуке) — окно груза", panel.visible and panel.place == cart)
	var list: Array = panel.choices()
	ok("«всё подряд», уголь и брёвна из сундука, камень из рюкзака", not list.is_empty() and int(list[0]) == IDs.I.NONE
			and list.find(IDs.I.COAL) == 1 and list.find(IDs.I.LOG) == 2 and list.has(IDs.I.STONE), str(list))
	ok("строка внизу: возит всё подряд", panel.now_line() == "Сейчас тележка возит всё подряд.", panel.now_line())
	panel.click(panel.cell_rect(list.find(IDs.I.COAL)).get_center())
	ok("выбрал уголь — тележка возит только уголь", cart.only == IDs.I.COAL and panel.note.contains("возит только: уголь"),
			panel.note)
	panel.click(panel.cell_rect(list.find(IDs.I.COAL)).get_center())
	ok("уголь ещё раз — «и так возит только уголь», образец тот же", cart.only == IDs.I.COAL and panel.note.contains("и так"),
			panel.note)
	panel.click(panel.cell_rect(0).get_center())
	ok("«всё подряд» — снова всё", cart.only == IDs.I.NONE and panel.note.contains("снова возит всё подряд"), panel.note)
	panel.close()


# ------------------------------------------------------------------ ПРОКРУТКА

func _scrolling() -> void:
	var bench: WorkBench = World.machines.get(Vector2i(_bx + 4, _row)) as WorkBench
	stand_in_corridor(1)
	var panel: SamplePanel = UI.sample
	# Список длиннее экрана: открыть рецепты всех вещей, что есть у героя под рукой.
	for r in DB.recipes:
		for k in r.get("in", {}).keys():
			player.inv.mark_seen(int(k))
	UI.open_sample(bench)
	await wait(0.4)
	var list: Array = panel.choices()
	var grid: Vector2i = panel.grid_size()
	ok("список длиннее экрана — есть куда листать", panel.max_scroll() > 0,
			"%d вещей, %d × %d" % [list.size(), grid.x, grid.y])
	var last: int = list.size() - 1
	ok("последней вещи на экране пока нет", not panel.cell_rect(last).has_area())
	# Колесо.
	var wheel: InputEventMouseButton = InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	wheel.position = panel.cell_rect(0).get_center()
	panel._gui_input(wheel)
	ok("колесо листает на строку", panel.scroll == 1, str(panel.scroll))
	# Кнопка ▼ до конца.
	var guard: int = 0
	while panel.scroll < panel.max_scroll() and guard < 200:
		panel.press("down")
		guard += 1
	ok("кнопка ▼ доводит до конца — последняя вещь видна", panel.cell_rect(last).has_area() and panel.scroll == panel.max_scroll())
	panel.press("down")
	ok("дальше конца не листается", panel.scroll == panel.max_scroll())
	panel.click(panel.cell_rect(last).get_center())
	ok("последняя вещь выбирается — встала в очередь за стеклом, на клетке номер 2", bench.queue.has(int(list[last]))
			and bench.sample_rank(int(list[last])) == 2 and panel.rank_of(int(list[last])) == 2 and bench.sample == IDs.I.GLASS,
			"%s, очередь %s" % [DB.item_name(int(list[last])), str(bench.queue)])
	# Стрелка вверх — с конца на строку.
	var was: int = panel.scroll
	await _key_tap(KEY_UP)
	ok("↑ — на строку вверх", panel.scroll == was - 1, "%d → %d" % [was, panel.scroll])
	# Палец: ведёт по сетке — листает и не выбирает; короткий тап — выбирает.
	panel.scroll = 0
	var at: Vector2 = panel.cell_rect(1).get_center()
	var sample0: int = bench.sample
	_touch_press(panel, at, true)
	var drag: InputEventScreenDrag = InputEventScreenDrag.new()
	drag.position = at + Vector2(0.0, -(SamplePanel.CELL_H + SamplePanel.GAP) * 1.2)
	drag.relative = Vector2(0.0, -(SamplePanel.CELL_H + SamplePanel.GAP) * 1.2)
	panel._gui_input(drag)
	_touch_press(panel, drag.position, false)
	ok("палец повёл вверх — список пролистан на строку, вещь не выбрана", panel.scroll == 1 and bench.sample == sample0,
			"строка %d, образец %d" % [panel.scroll, bench.sample])
	panel.scroll = 0
	var tap_at: Vector2 = panel.cell_rect(list.find(IDs.I.GLASS) if _reveal(panel, list.find(IDs.I.GLASS)) else 0).get_center()
	_touch_press(panel, tap_at, true)
	_touch_press(panel, tap_at + Vector2(2.0, 1.0), false)
	ok("короткий тап по стеклу — стекло ушло из очереди", not bench.queue.has(IDs.I.GLASS) and bench.queue.size() == 1
			and panel.note.contains("Из очереди убрано: стекло"), "%s | %s" % [str(bench.queue), panel.note])
	_touch_press(panel, tap_at, true)
	_touch_press(panel, tap_at + Vector2(2.0, 1.0), false)
	ok("ещё тап — стекло снова в очереди, вторым", bench.sample_rank(IDs.I.GLASS) == 2 and panel.note.contains("под номером 2"),
			"%s | %s" % [str(bench.queue), panel.note])
	panel.close()


## Касание окна, как его видит Control: нажатие мыши-эмуляции в точке pos.
func _touch_press(panel: SamplePanel, pos: Vector2, down: bool) -> void:
	var ev: InputEventMouseButton = InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = down
	ev.position = pos
	ev.device = InputEvent.DEVICE_ID_EMULATION
	panel._gui_input(ev)


# ------------------------------------------------------------------ ЭКРАНЫ

func _screens() -> void:
	var bench: WorkBench = World.machines.get(Vector2i(_bx + 4, _row)) as WorkBench
	var panel: SamplePanel = UI.sample
	var touch0: bool = UI.touch_on
	var fails: Array = []
	for screen in SCREENS:
		UI.touch_on = bool(screen[1])
		UI.force_canvas = screen[0]
		UI._apply_scale()
		UI.open_sample(bench)
		await wait(0.05)
		_geometry(panel, String(screen[2]), fails)
		panel.scroll = panel.max_scroll()
		var list: Array = panel.choices()
		if not panel.cell_rect(list.size() - 1).has_area():
			fails.append("%s: в конце списка последней вещи не видно" % screen[2])
		panel.close()
	UI.force_canvas = Vector2.ZERO
	UI.touch_on = touch0
	UI._apply_scale()
	ok("четыре экрана: окно на холсте, кнопки и клетки в окне, клетки не налезают на прокрутку, видно ≥ 2 строк",
			fails.is_empty(), "; ".join(fails.slice(0, 4)))


func _geometry(panel: SamplePanel, label: String, fails: Array) -> void:
	var pr: Rect2 = panel.window_rect()
	var canvas: Rect2 = Rect2(Vector2.ZERO, panel.size)
	if not canvas.grow(0.5).encloses(pr):
		fails.append("%s: окно %s вне холста %s" % [label, str(pr), str(panel.size)])
	var grid: Vector2i = panel.grid_size()
	if grid.y < 2 or grid.x < 3:
		fails.append("%s: сетка %d × %d" % [label, grid.x, grid.y])
	var bs: Dictionary = panel.buttons()
	for name in bs:
		var r: Rect2 = bs[name]
		if not pr.grow(0.5).encloses(r):
			fails.append("%s: «%s» вне окна" % [label, name])
		if String(name).begins_with("pick:") and (r.intersects(bs["up"]) or r.intersects(bs["down"])):
			fails.append("%s: клетка %s налезает на прокрутку" % [label, name])
	if UI.touch_on and (bs["up"] as Rect2).size.y < 44.0:
		fails.append("%s: кнопка прокрутки мельче 44 px" % label)


# ------------------------------------------------------------------ ЧУЖОЙ, ДАЛЕКО

func _foreign_and_far() -> void:
	var bench: WorkBench = World.machines.get(Vector2i(_bx + 4, _row)) as WorkBench
	var panel: SamplePanel = UI.sample
	stand_in_corridor(1)
	await wait(0.3)
	bench.owner_uid = _uid + 7
	bench.owner_nick = "Борис"
	_hold(IDs.I.STONE)
	UI.hud.notes = []
	await _press_e(bench)
	ok("чужой верстак окна не открывает — E говорит, чем он занят", not panel.visible and note_has("Верстак"),
			"окно %s" % str(panel.visible))
	var refused: String = Tr.shown(bench.set_sample_by(player, IDs.I.NONE))
	ok("чужому образец из окна не поставить: «Образец выбирает хозяин верстака — Борис»", bench.queue.has(IDs.I.GLASS)
			and refused == "Образец выбирает хозяин верстака — Борис.", refused)
	bench.owner_uid = _uid
	bench.owner_nick = String(player.nick)
	await wait(0.2)
	await _press_e(bench)
	ok("свой снова — окно открыто", panel.visible)
	player.global_position += Vector2(SamplePanel.REACH + 40.0, 0.0)
	await wait(0.2)
	ok("отошёл дальше руки — окно закрылось само", not panel.visible)
