extends ScenarioBase
## Рюкзак и сундук без мыши (docs/adr/0032-gamepad.md, § 2.10; InventoryPanel — рамка клавиш):
##  * крестовина: первое ← — рамка на первой ячейке открытого сундука; дальше — к соседней ячейке
##    по ряду и столбцу, с правого края сетки — к рецептам, с верхнего рецепта ↑ — к значку
##    выбранного раздела; за краем окна рамка стоит;
##  * A на ячейке — как клик: взять стопку, на пустой ячейке — положить; X — половина, со стопкой в
##    лапе — положить одну; Y — переложить стопку из сундука в рюкзак, как Shift+клик;
##  * LB и RB — соседний раздел рецептов; строка под окном — что делают кнопки там, где рамка;
##    подсказка — про вещь под рамкой; стопка в лапе нарисована у рамки;
##  * сдвинули мышь — рамка гаснет, и X снова закрывает сундук, как E;
##  * клавиатура: стрелки и Enter — то же, Shift+Enter — переложить.

var ch: Chest = null
var panel: InventoryPanel = null


func run() -> void:
	player.invuln = 1.0e9
	clear_input()
	GamePad.reset()
	var base: int = stand_in_corridor(1)
	ch = put_machine("Chest", Vector2i(World.beacon_cell.x + 4, base - 1), 0) as Chest
	ok("сундук поставлен", ch != null)
	if ch == null:
		finish()
		return
	panel = UI.panel
	for i in player.inv.size:
		player.inv.slots[i] = ItemStack.new()
	await wait(0.3)
	await _pad()
	await _keyboard()
	_release()
	GamePad.reset()
	player.invuln = 0.0
	finish()


# ------------------------------------------------------------------ ВВОД

func _button(button: int, down: bool) -> void:
	var ev: InputEventJoypadButton = InputEventJoypadButton.new()
	ev.device = 0
	ev.button_index = button
	ev.pressed = down
	ev.pressure = 1.0 if down else 0.0
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _tap(button: int) -> void:
	_button(button, true)
	_button(button, false)


func _key(code: int, down: bool) -> void:
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = down
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _press(code: int) -> void:
	_key(code, true)
	_key(code, false)


func _release() -> void:
	for b in GamePad.BUTTONS:
		_button(int(b), false)
	_key(KEY_SHIFT, false)


## Жать кнопку (или клавишу), пока рамка не встанет на kind; не больше limit раз.
func _until(press: Callable, kind: String, limit: int = 12) -> bool:
	for k in limit:
		if String(panel.focus.get("kind", "")) == kind:
			return true
		press.call()
	return String(panel.focus.get("kind", "")) == kind


func _cell(kind: String, i: int) -> ItemStack:
	return ch.slots[i] if kind == "chest" else player.inv.slots[i]


# ------------------------------------------------------------------ ГЕЙМПАД

func _pad() -> void:
	ch.slots[0] = ItemStack.new(IDs.I.COAL, 20)
	ch.slots[1] = ItemStack.new(IDs.I.STONE, 10)
	UI.open_chest(ch)
	await wait(0.2)
	ok("сундук открыт, рамки нет", panel.visible and panel.chest == ch and not panel.focus_on_cell())
	_tap(JOY_BUTTON_DPAD_LEFT)
	ok("первое ← крестовины — рамка на первой ячейке сундука", panel.focus_on_cell()
			and String(panel.focus["kind"]) == "chest" and int(panel.focus["i"]) == 0, str(panel.focus))
	_tap(JOY_BUTTON_A)
	ok("A на ячейке — взять стопку, как клик", panel.held.id == IDs.I.COAL and panel.held.count == 20
			and ch.slots[0].is_empty(), "в лапе %d ×%d" % [panel.held.id, panel.held.count])
	var down: bool = _until(func() -> void: _tap(JOY_BUTTON_DPAD_DOWN), "inv")
	var at: int = int(panel.focus.get("i", -1))
	_tap(JOY_BUTTON_A)
	var put: ItemStack = _cell("inv", maxi(at, 0))
	ok("↓ — из сундука в рюкзак, A на пустой ячейке — положить", down and panel.held.is_empty()
			and put.id == IDs.I.COAL and put.count == 20, "ячейка %d: %d ×%d" % [at, put.id, put.count])
	_tap(JOY_BUTTON_X)
	var half: bool = panel.held.id == IDs.I.COAL and panel.held.count == 10 and put.count == 10
	_tap(JOY_BUTTON_X)
	var one: bool = panel.held.count == 9 and put.count == 11
	_tap(JOY_BUTTON_A)
	ok("X — половина стопки, со стопкой в лапе X — положить одну, A — остальное", half and one
			and panel.held.is_empty() and put.count == 20, "в ячейке %d" % put.count)
	panel._focus_set({"kind": "inv", "i": at})
	var tip: Dictionary = panel._tip_target()
	ok("подсказка — про вещь под рамкой", bool(tip.get("focus", false)) and String(tip.get("kind", "")) == "inv"
			and not panel._tooltip_for(tip).is_empty(), str(tip))
	var parts: Array = panel._pad_parts()
	ok("строка под окном с геймпадом — кнопки ячейки", GamePad.active and parts.has("A — взять/положить")
			and parts.has("X — половина") and parts.has("Y — переложить"), str(parts))
	# Вверх — к сундуку, до верхнего ряда (выше — ничего, рамка стоит), к левому краю и на одну
	# вправо: там камень.
	var up: bool = _until(func() -> void: _tap(JOY_BUTTON_DPAD_UP), "chest")
	for k in 4:
		_tap(JOY_BUTTON_DPAD_UP)
	for k in 10:
		_tap(JOY_BUTTON_DPAD_LEFT)
	var edge: int = int(panel.focus.get("i", -1))
	_tap(JOY_BUTTON_DPAD_RIGHT)
	var next: int = int(panel.focus.get("i", -1))
	ok("↑ — снова в сундук, выше верхнего ряда рамка стоит; ← до края — первая ячейка, → — соседняя", up
			and String(panel.focus["kind"]) == "chest" and edge == 0 and next == 1, "%d → %d" % [edge, next])
	var stones: int = player.inv.count_of(IDs.I.STONE)
	_tap(JOY_BUTTON_Y)
	ok("Y — переложить стопку в рюкзак, как Shift+клик; окно открыто", panel.visible and ch.slots[1].is_empty()
			and player.inv.count_of(IDs.I.STONE) == stones + 10, "камня %d → %d" % [stones, player.inv.count_of(IDs.I.STONE)])
	var cats: Array = panel.cat_list()
	var cat0: int = panel.cat
	_tap(JOY_BUTTON_RIGHT_SHOULDER)
	var cat1: int = panel.cat
	_tap(JOY_BUTTON_LEFT_SHOULDER)
	ok("RB и LB — соседний раздел рецептов, рамка остаётся на ячейке", cats.size() < 2
			or (cat1 == int(cats[(cats.find(cat0) + 1) % cats.size()]) and panel.cat == cat0 and panel.focus_on_cell()),
			"%d → %d → %d" % [cat0, cat1, panel.cat])
	var right: bool = _until(func() -> void: _tap(JOY_BUTTON_DPAD_RIGHT), "recipe")
	ok("→ с правого края сетки — к рецептам, рамка на строке и подсказка про рецепт", panel.listed().is_empty()
			or (right and not panel.picked_recipe().is_empty()), str(panel.focus))
	if right and panel.cat_list().size() >= 2:
		panel.set_cat(CraftCats.ALL)
		_tap(JOY_BUTTON_DPAD_UP)
		var chip: bool = String(panel.focus.get("kind", "")) == "cat" and panel.cat == CraftCats.ALL
		_tap(JOY_BUTTON_DPAD_RIGHT)
		var moved: int = panel.cat
		_tap(JOY_BUTTON_DPAD_DOWN)
		ok("с верхнего рецепта ↑ — значок выбранного раздела, → — следующий раздел сразу, ↓ — его первый рецепт",
				chip and moved == int(panel.cat_list()[1]) and String(panel.focus.get("kind", "")) == "recipe"
				and panel.pick == 0, "%s, раздел %d" % [str(panel.focus), moved])
		panel.set_cat(CraftCats.ALL)
	# Мышь в деле — рамка гаснет; без рамки на ячейке X — прежний: закрыть сундук, как E.
	panel._focus_set({"kind": "chest", "i": 2})
	var motion: InputEventMouseMotion = InputEventMouseMotion.new()
	motion.position = Vector2(4, 4)
	panel._gui_input(motion)
	var dark: bool = not panel.focus_on_cell()
	_tap(JOY_BUTTON_X)
	ok("сдвинули мышь — рамка гаснет; X тогда закрывает сундук, как E", dark and not panel.visible)
	await wait(0.1)


# ------------------------------------------------------------------ КЛАВИАТУРА

func _keyboard() -> void:
	GamePad.reset()
	for i in player.inv.size:
		player.inv.slots[i] = ItemStack.new()
	for i in Chest.CAP:
		ch.slots[i] = ItemStack.new()
	ch.slots[0] = ItemStack.new(IDs.I.COAL, 6)
	ch.slots[1] = ItemStack.new(IDs.I.STONE, 4)
	UI.open_chest(ch)
	await wait(0.2)
	_press(KEY_LEFT)
	var first: bool = String(panel.focus.get("kind", "")) == "chest" and int(panel.focus.get("i", -1)) == 0
	_press(KEY_ENTER)
	var took: bool = panel.held.id == IDs.I.COAL and panel.held.count == 6
	var down: bool = _until(func() -> void: _press(KEY_DOWN), "inv")
	var at: int = int(panel.focus.get("i", -1))
	_press(KEY_ENTER)
	ok("клавиатура: ← — сундук, Enter — взять, ↓ — рюкзак, Enter — положить", first and took and down
			and panel.held.is_empty() and _cell("inv", maxi(at, 0)).count == 6, "ячейка %d" % at)
	var up: bool = _until(func() -> void: _press(KEY_UP), "chest")
	for k in 4:
		_press(KEY_UP)
	for k in 10:
		_press(KEY_LEFT)
	_press(KEY_RIGHT)
	var on_stone: bool = up and int(panel.focus.get("i", -1)) == 1
	_key(KEY_SHIFT, true)
	_press(KEY_ENTER)
	_key(KEY_SHIFT, false)
	ok("Shift+Enter — переложить стопку в рюкзак", on_stone and ch.slots[1].is_empty()
			and player.inv.count_of(IDs.I.STONE) == 4, str(panel.focus))
	ok("строка под окном без геймпада — Enter и Shift+Enter", panel.focus_on_cell() and not GamePad.active)
	panel.close()
	await wait(0.1)
