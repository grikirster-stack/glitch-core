extends ScenarioBase
## Телефон: у своей постройки плашка над хотбаром — кнопка «Забрать», а хвостом — что сделает
## кнопка [E] и что с постройкой сейчас. Плейтест башни на телефоне (декабрь 2026): у копилки,
## кормушки, верстака, прилавка и почты плашка говорила только «Забрать: …» — что [E] кладёт
## рыбки, открывает заказы или что верстаку не хватает руды, было не узнать.
##  * хозяйство и логика на лучах: плашка — «Забрать: Имя · хвост», хвост — подсказка постройки
##    без слов мыши («ПКМ — повернуть» на телефоне нет);
##  * экран лёжа (16:9 и 20:9): нарисовано «Забрать · хвост» — имя постройки видно и так;
##  * экран стоя и узкая щель: «Забрать: Имя», в совсем узкой — «Забрать»; «…» нет нигде;
##  * плашка остаётся кнопкой: тап по ней забирает постройку — и тогда, когда прицел героя
##    (место прошлого касания) остался на пустой клетке рядом;
##  * занятая делом постройка (покупатель у прилавка) и чужая — подсказка, а не кнопка.

## Постройки, у которых плашка телефона — кнопка «Забрать» с хвостом (Player: копилка, рабочее
## место, прилавок и почта, логика на лучах, ящик червя, ящик заказа). Новая постройка — дописать сюда.
const KINDS: Array = ["Pail", "Basket", "Cart", "Bench", "Rod", "Guard", "Stall", "Mail", "WormFeeder", "WormBurrow",
		"RequestBox", "OrderBox", "Barrel", "Ember", "ColorGlass", "Shutter", "Lever", "Button", "Plate", "Sensor", "SignalLamp",
		"Piano", "Launcher", "Latch", "Delay", "Blinker", "Dispenser", "Neuron", "Oven", "Counter", "Lumber",
		"Clockwork", "Dynamite", "AtomBomb", "Screen", "Statue"]
## Экраны телефона: холст, масштаб интерфейса, во сколько раз крупнее кнопки (TouchControls
## растит их до 10 мм: на телефоне 6,5″ это 1,1, на маленьком — 1,2–1,3), имя, виден ли хвост.
const SCREENS: Array = [[Vector2(1280, 720), 1.0, 1.0, "лёжа 16:9", true], [Vector2(1600, 720), 1.0, 1.1, "лёжа 20:9", true],
		[Vector2(1600, 720), 1.0, 1.3, "лёжа 20:9, маленький телефон", true],
		[Vector2(1280, 720), 1.0, 1.3, "лёжа 16:9, маленький телефон", false], [Vector2(1280, 2844), 2.5, 1.0, "стоя", false]]

var tc: TouchControls = null
var hud: HUD = null
var _k0: float = 0.0
var _cell: Vector2i = Vector2i.ZERO


func run() -> void:
	tc = get_tree().get_first_node_in_group("touch_controls")
	hud = UI.hud
	if tc == null or hud == null:
		ok("есть сенсорное управление и HUD", false)
		finish()
		return
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	Game.farm.clear()
	tc.set_enabled(true)
	clear_input()
	# Окно проверки — 64×64 px: по нему кнопки вышли бы в 1,6 раза крупнее и плашке не осталось
	# бы места. Ставим кнопки телефона 16:9 обычного размера.
	_k0 = tc.force_k
	tc.force_k = 1.0
	tc._relayout()
	hud._lay_sig = -1
	_empty_paws()
	var base: int = stand_in_corridor(3)
	_cell = Vector2i(World.beacon_cell.x + 6, base - 1)
	await wait(0.3)
	await _all_kinds()
	_all_states()
	await _button_and_busy()
	_fit_rules()
	remove_machine(_cell)
	_stand_near(_cell)
	_throw_hints()
	_potions()
	_hand_use()
	_cleanup()
	finish()


func _stand_near(cell: Vector2i) -> void:
	player.global_position = Vector2(float((cell.x - 1) * World.TILE) + 8.0, float((cell.y + 1) * World.TILE) - 11.0)
	player.vel = Vector2.ZERO
	tc.build_mode = false
	tc.aim_cell = TouchControls.NO_CELL
	select_empty_slot()
	if player.camera != null:
		player.camera.reset_smoothing()
		player.camera.global_position = player.global_position
		player.camera.force_update_scroll()


func _put(kind: String) -> MachineBase:
	var m: MachineBase = put_machine(kind, _cell, 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	return m


## Что нарисовано в плашке на экране canvas (масштаб интерфейса scale, кнопки крупнее в k раз).
func _shown_on(canvas: Vector2, scale: float, k: float = 1.0) -> String:
	UI.ui_scale = scale
	hud.size = canvas / scale
	tc.force_k = k
	tc._layout_team = tc._team_rows()
	tc._layout(canvas)
	hud._lay_sig = -1
	hud.layout_rect("hint")
	return String(hud._lay.get("hint_text", ""))


func _restore_screen(scale0: float) -> void:
	UI.ui_scale = scale0
	hud.size = get_viewport().get_visible_rect().size / scale0
	tc.force_k = 1.0
	tc._relayout()
	hud._lay_sig = -1


func _empty_paws() -> void:
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()


## Плашка на своём месте: не под захватом пальца на стике и кнопках.
func _plate_clear() -> bool:
	var r: Rect2 = hud.layout_rect("hint")
	return r.has_area() and not hud._hits_grab(r, hud._grab_circles())


## Круглая кнопка «забрать» никому не мешает: "" — или на что она легла (кнопка, стик, блок HUD).
func _pick_overlap() -> String:
	if not tc._shown("pick", false):
		return "кнопки нет"
	var c: Vector2 = tc.btn_center["pick"]
	var r: float = float(tc.btn_radius["pick"])
	for id in tc.btn_center:
		if String(id) == "pick" or not tc._shown(String(id), false):
			continue
		if c.distance_to(tc.btn_center[id]) < r + float(tc.btn_radius[id]) - 0.5:
			return String(id)
	if c.distance_to(tc.stick_center) < r + tc.stick_radius - 0.5:
		return "стик"
	# Блоки HUD — в логических px: круг кнопки (с запасом захвата пальца) переводим туда же.
	var k: float = 1.0 / UI.ui_scale
	var grab: Dictionary = {"c": c * k, "r": r * TouchControls.BTN_GRAB * k}
	for key in ["hint", "card", "hotbar", "hp", "map", "notes"]:
		var block: Rect2 = hud.layout_rect(String(key))
		if block.has_area() and hud._hits_grab(block, [grab]):
			return String(key)
	return ""


# ------------------------------------------------------------------ ВСЕ ПОСТРОЙКИ

func _all_kinds() -> void:
	var scale0: float = UI.ui_scale
	var wrong: Array = []
	var no_tail: Array = []
	var cut: Array = []
	var hidden: Dictionary = {}
	var with_tail: Dictionary = {}
	var crowded: Array = []
	var seen: int = 0
	for screen in SCREENS:
		hidden[String(screen[3])] = []
	for kind in KINDS:
		var m: MachineBase = _put(String(kind))
		if m == null:
			wrong.append("%s: не поставить" % kind)
			continue
		_stand_near(_cell)
		await wait(0.45)
		var title: String = DB.item_name(MachineBase.machine_item_id(String(kind)))
		var hint: String = String(m.call("chest_hint")) if m.has_method("chest_hint") else String(m.call("logic_hint"))
		var tail: String = HUD.touch_tail(hint)
		var want: String = "Забрать: " + title + ((" · " + tail) if tail != "" else "")
		var plate: String = hud._plate_text()
		seen += 1
		if plate != want:
			wrong.append("%s: «%s», ждали «%s»" % [kind, plate, want])
		if tail == "":
			no_tail.append("%s («%s»)" % [kind, hint])
		if tail.contains("ПКМ") or tail.contains("ЛКМ") or tail.contains("[X]"):
			wrong.append("%s: в хвосте слова мыши — «%s»" % [kind, tail])
		for screen in SCREENS:
			var shown: String = _shown_on(screen[0], float(screen[1]), float(screen[2]))
			if shown.contains("…") or not shown.begins_with("Забрать") or not _plate_clear():
				cut.append("%s, %s: «%s»" % [kind, screen[3], shown])
			if _pick_overlap() != "":
				crowded.append("%s, %s: %s" % [kind, screen[3], _pick_overlap()])
			elif tail != "" and shown != "Забрать · " + tail:
				(hidden[String(screen[3])] as Array).append("%s: «%s»" % [kind, shown])
			elif tail != "":
				with_tail[String(screen[3])] = int(with_tail.get(String(screen[3]), 0)) + 1
		_restore_screen(scale0)
		remove_machine(_cell)
		await wait(0.05)
	ok("у каждой своей постройки (%d) плашка телефона — «Забрать: Имя · что делает [E]», без слов мыши" % seen,
			wrong.is_empty() and seen == KINDS.size(), " | ".join(PackedStringArray(wrong.slice(0, 4))))
	ok("хвост есть у каждой постройки: подсказка без него — только про мышь", no_tail.is_empty(),
			", ".join(PackedStringArray(no_tail)))
	ok("на пяти экранах плашка не обрезана «…», остаётся кнопкой «Забрать» и не лежит под пальцем на стике и кнопках",
			cut.is_empty(), " | ".join(PackedStringArray(cut.slice(0, 4))))
	ok("на пяти экранах круглая кнопка «забрать» видна и не лежит на кнопках, стике, плашке, цели и хотбаре",
			crowded.is_empty(), " | ".join(PackedStringArray(crowded.slice(0, 4))))
	for screen in SCREENS:
		var lost: Array = hidden[String(screen[3])]
		if bool(screen[4]):
			ok("экран %s: хвост виден у всех — «Забрать · [E] — …»" % screen[3], lost.is_empty(),
					"не влезло у %d: %s" % [lost.size(), " | ".join(PackedStringArray(lost.slice(0, 4)))])
		else:
			print("  ЗАМЕР %s: с хвостом %d из %d, остальные — «Забрать: Имя» или «Забрать»" % [screen[3],
					int(with_tail.get(String(screen[3]), 0)), seen])


# ------------------------------------------------------------------ ВСЕ СОСТОЯНИЯ

## Каждая постройка во всех настройках и состояниях (HintCatalog, тот же список, что сторожит
## плашку ПК): из любой её подсказки на телефоне выходит хвост без слов клавиатуры и мыши, и на
## экране лёжа он виден целиком.
func _all_states() -> void:
	var scale0: float = UI.ui_scale
	var hint0: String = hud.hint_text
	var uid: int = WormPets.uid_of(player)
	var words: Array = []
	var lost: Array = []
	var seen: int = 0
	var widest: float = 0.0
	for kind in KINDS:
		var m: MachineBase = MachineBase.create(String(kind))
		var title: String = DB.item_name(MachineBase.machine_item_id(String(kind)))
		for h in HintCatalog.hints(String(kind), m, uid):
			var tail: String = HUD.touch_tail(String(h))
			if tail == "":
				continue
			seen += 1
			if _desktop_in(tail) != "":
				words.append("%s: «%s» (%s)" % [kind, tail, _desktop_in(tail)])
			widest = maxf(widest, hud._tw("Забрать · " + tail, hud._slot_font()))
			# Плашку собирает HUD из подсказки под прицелом: подставляем её, как у своей постройки.
			hud._set_hint("%s · %s" % [HUD.HINT_PICKUP % title, tail])
			for screen in SCREENS:
				if not bool(screen[4]):
					continue
				var shown: String = _shown_on(screen[0], float(screen[1]), float(screen[2]))
				if shown != "Забрать · " + tail:
					lost.append("%s, %s: «%s» вместо «Забрать · %s»" % [kind, screen[3], shown, tail])
		m.free()
	hud._set_hint(hint0)
	_restore_screen(scale0)
	ok("все состояния построек (%d строк): в хвосте кнопки «Забрать» нет слов клавиатуры и мыши" % seen,
			words.is_empty() and seen > 150, " | ".join(PackedStringArray(words.slice(0, 4))))
	ok("все состояния: на экранах лёжа хвост виден целиком (самый длинный — %d px)" % int(widest), lost.is_empty(),
			"не влезло %d: %s" % [lost.size(), " | ".join(PackedStringArray(lost.slice(0, 4)))])


## Первое слово клавиатуры или мыши в строке ("" — нет).
func _desktop_in(line: String) -> String:
	for word in ["ПКМ", "ЛКМ", "[X]", "пробел", "Пробел", "W —", "S —", "W / S", "A / D", "колес", "Shift", "клавиш"]:
		if line.contains(String(word)):
			return String(word)
	return ""


# ------------------------------------------------------------------ КНОПКА И ЗАНЯТАЯ ПОСТРОЙКА

func _button_and_busy() -> void:
	# Игрок только что касался экрана. До сих пор сценарий экрана не трогал, и на занятой
	# машине к этому месту набегало больше AUTO_HIDE_SEC игрового времени: контролы гасли, и
	# первый тап по плашке только возвращал их, а постройку не забирал (проверка падала через раз).
	tc._show_controls()
	# Копилка: плашка с хвостом — по-прежнему кнопка, тап по ней забирает.
	_empty_paws()
	_put("Pail")
	_stand_near(_cell)
	await wait(0.45)
	var plate: Rect2 = hud.layout_screen_rect("hint")
	var shown: String = String(hud._lay.get("hint_text", ""))
	ok("копилка: плашка — кнопка «Забрать» и говорит, что [E] кладёт рыбки", bool(hud._lay.get("hint_pick", false))
			and hud.pickup_plate_at(plate.get_center()) and shown.begins_with("Забрать · [E] — положить рыбки"), "«%s»" % shown)
	await _tap(3, plate.get_center())
	await get_tree().physics_frame
	var taken: bool = await wait_until(func() -> bool:
		return not World.machines.has(_cell) and player.inv.count_of(IDs.I.FISH_PAIL) == 1, 1.5)
	ok("тап по плашке с хвостом забирает постройку", taken, "в рюкзаке %d" % player.inv.count_of(IDs.I.FISH_PAIL))
	_empty_paws()
	tc.build_mode = false
	# Прошлый тап пальца был по пустой клетке в двух шагах от героя (копал рядом): прицел героя
	# остался на ней. Плашка всё равно говорит о копилке — и тап по ней забирает копилку, а не
	# уходит в пустую клетку. Раньше так и уходил: плашка — кнопка, а тап молчит (#972, #926).
	_put("Pail")
	_stand_near(_cell)
	var bare: Vector2i = _cell + Vector2i(-3, 0)
	player.test_input = {"mouse": World.cell_to_world(bare)}
	await wait(0.45)
	plate = hud.layout_screen_rect("hint")
	ok("прицел героя — на пустой клетке рядом, а плашка всё равно кнопка «Забрать» копилки", player.building_cell == bare
			and not World.machines.has(bare) and World.cell_to_world(bare).distance_to(player.global_position) <= Player.REACH
			and bool(hud._lay.get("hint_pick", false)) and hud.pickup_plate_at(plate.get_center())
			and tc._plate_cell(player) == _cell, "прицел %s, тап заберёт %s" % [str(player.building_cell), str(tc._plate_cell(player))])
	await _tap(6, plate.get_center())
	await get_tree().physics_frame
	var past_bare: bool = await wait_until(func() -> bool:
		return not World.machines.has(_cell) and player.inv.count_of(IDs.I.FISH_PAIL) == 1, 1.5)
	ok("тап по плашке забирает копилку, а не пустую клетку под прицелом", past_bare,
			"в рюкзаке %d" % player.inv.count_of(IDs.I.FISH_PAIL))
	player.test_input = {}
	_empty_paws()
	tc.build_mode = false
	# Строка плашки — два миллиметра под пальцем: тап в зазор над ней — тоже кнопка, а выше — нет.
	_put("Pail")
	_stand_near(_cell)
	await wait(0.45)
	plate = hud.layout_screen_rect("hint")
	var above: Vector2 = Vector2(plate.get_center().x, plate.position.y - 4.0 * UI.ui_scale)
	var far: Vector2 = Vector2(plate.get_center().x, plate.position.y - (HUD.PICK_SLOP + 3.0) * UI.ui_scale)
	ok("зазор над кнопкой «Забрать» ничей: тап туда — тоже она, а выше зазора — уже нет", plate.has_area()
			and not hud.covers_screen(above) and tc.control_at(above) == "" and tc.hotbar_slot_at(above) < 0
			and hud.pickup_plate_near(above) and not hud.pickup_plate_near(far), str(plate))
	await _tap(4, above)
	await get_tree().physics_frame
	var near: bool = await wait_until(func() -> bool:
		return not World.machines.has(_cell) and player.inv.count_of(IDs.I.FISH_PAIL) == 1, 1.5)
	ok("тап на четыре px выше кнопки забирает постройку, а не копает", near, "в рюкзаке %d" % player.inv.count_of(IDs.I.FISH_PAIL))
	_empty_paws()
	tc.build_mode = false
	# Круглая кнопка «забрать» над стиком: её нет, пока рядом нет своей постройки; у постройки
	# она размером с [E], и тап по ней забирает — как клавиша X на компьютере.
	_stand_near(_cell)
	await wait(0.45)
	var spot: Vector2 = tc.btn_center["pick"]
	ok("рядом нет своей постройки — круглой кнопки «забрать» нет, тап туда — не кнопка",
			not tc._shown("pick", false) and tc.control_at(spot) == "", tc.control_at(spot))
	_put("Pail")
	_stand_near(_cell)
	await wait(0.45)
	spot = tc.btn_center["pick"]
	ok("у своей копилки — круглая кнопка «забрать» над стиком, размером с [E]", tc._shown("pick", false)
			and tc.control_at(spot) == "pick" and is_equal_approx(float(tc.btn_radius["pick"]), float(tc.btn_radius["e"]))
			and spot.y < tc.stick_center.y - tc.stick_radius and _pick_overlap() == "", "%s, %s" % [str(spot), _pick_overlap()])
	await _tap(5, spot)
	await get_tree().physics_frame
	var by_button: bool = await wait_until(func() -> bool:
		return not World.machines.has(_cell) and player.inv.count_of(IDs.I.FISH_PAIL) == 1, 1.5)
	ok("тап по круглой кнопке «забрать» вернул копилку в рюкзак и включил стройку", by_button and tc.build_mode,
			"в рюкзаке %d" % player.inv.count_of(IDs.I.FISH_PAIL))
	_empty_paws()
	tc.build_mode = false
	# Прилавок с покупателем занят делом: плашка — заказ, а не кнопка «Забрать».
	var stall: Stall = _put("Stall") as Stall
	_stand_near(_cell)
	await wait(0.7)
	var idle: String = hud._plate_text()
	var c: Dictionary = stall._arrive(IDs.I.IRON_INGOT, 3, 2)
	c["st"] = Stall.Cs.WAIT
	await wait(0.4)
	var busy: String = hud._plate_text()
	ok("прилавок: пустой — «Забрать: Прилавок · …», с покупателем — что он просит, и это не кнопка",
			idle.begins_with("Забрать: %s · " % DB.item_name(IDs.I.STALL))
			and busy == "[E] — просят: %s" % Farm.order_text(IDs.I.IRON_INGOT, 3) and not hud._plate_is_pickup()
			and not tc._shown("pick", false), "«%s» → «%s»" % [idle, busy])
	stall.queue.clear()
	# Чужая копилка: забрать нельзя — подсказка постройки как есть, без «Забрать».
	remove_machine(_cell)
	var alien: FishPail = _put("Pail") as FishPail
	alien.owner_uid = WormPets.uid_of(player) + 7
	_stand_near(_cell)
	await wait(0.45)
	ok("чужая копилка: плашка — не кнопка «Забрать»", not hud._plate_is_pickup() and not hud._plate_text().begins_with("Забрать"),
			"«%s»" % hud._plate_text())
	remove_machine(_cell)
	# Горелка базы и кампании: забрать нельзя — на телефоне «Тап — рубильник», с топливом в лапе
	# «Тап — топка», без «Забрать» и без кнопки «забрать» (#1431). Раньше обещали забор.
	var fixed: MachineBase = _put("Burner")
	fixed.permanent = true
	_stand_near(_cell)
	await wait(0.45)
	var idle_fixed: String = hud._plate_text()
	var idle_pick: bool = hud._plate_is_pickup() or tc._shown("pick", false)
	player.inv.add(IDs.I.COAL, 3)
	for i in player.inv.slots.size():
		if player.inv.slots[i].id == IDs.I.COAL:
			player.inv.selected = i
			break
	await wait(0.45)
	var fuel_fixed: String = hud._plate_text()
	ok("горелка базы: «Тап — рубильник», с углём — «Тап — топка»; кнопки «Забрать» нет",
			idle_fixed == "Тап — рубильник" and fuel_fixed == "Тап — топка" and not idle_pick
			and not hud._plate_is_pickup() and not tc._shown("pick", false),
			"«%s» / «%s»" % [idle_fixed, fuel_fixed])
	player.inv.remove_id(IDs.I.COAL, 3)
	_empty_paws()
	remove_machine(_cell)


# ------------------------------------------------------------------ ПРАВИЛА СЖАТИЯ

func _fit_rules() -> void:
	var fs: int = hud._slot_font()
	var full: String = "Забрать: Копилка · [E] — положить рыбки: 19 из 30, на 3 смены"
	var brief: String = "Забрать · [E] — положить рыбки: 19 из 30, на 3 смены"
	var head: String = "Забрать: Копилка"
	ok("широкая щель: имя постройки уступает место хвосту", hud._touch_plate_fit(full, fs, 2000.0) == brief
			and hud._touch_plate_fit(full, fs, hud._tw(brief, fs) + 1.0) == brief,
			"«%s»" % hud._touch_plate_fit(full, fs, 2000.0))
	ok("щель уже хвоста: «Забрать: Имя», как раньше", hud._touch_plate_fit(full, fs, hud._tw(brief, fs) - 4.0) == head
			and hud._touch_plate_fit(full, fs, hud._tw(head, fs) + 1.0) == head,
			"«%s»" % hud._touch_plate_fit(full, fs, hud._tw(brief, fs) - 4.0))
	ok("совсем узкая щель: «Забрать»", hud._touch_plate_fit(full, fs, hud._tw(head, fs) - 4.0) == "Забрать")
	ok("плашка без хвоста и готовые строки не меняются", hud._touch_plate_fit(head, fs, 2000.0) == head
			and hud._touch_plate_fit(HUD.TOUCH_CHEST_PICKUP, fs, 2000.0) == HUD.TOUCH_CHEST_PICKUP
			and hud._touch_plate_fit(HUD.TOUCH_CHEST_PICKUP, fs, hud._tw("Забрать сундук", fs) + 2.0) == "Забрать сундук")
	_cut_rules(fs)
	ok("хвост — до двух кусков подсказки, слова мыши выпадают",
			HUD.touch_tail("Мигалка: такт 1 с · [E] или ПКМ — другой") == "Мигалка: такт 1 с · [E] — другой"
			and HUD.touch_tail("[E] — выбрать груз · камень · ПКМ — повернуть · ещё") == "[E] — выбрать груз · камень"
			and HUD.touch_tail("ПКМ — повернуть") == "" and HUD.touch_tail("") == "",
			HUD.touch_tail("Мигалка: такт 1 с · [E] или ПКМ — другой"))


## Длинная подсказка на крупном интерфейсе (#1385): целые предложения, если влезают; нет —
## часть фразы до запятой или союза; никогда — обрывок на союзе или предлоге. Раньше плашка
## главы 1 показывала «Залезь на вышку слева от площади или иди» — без «куда».
const ROOF: String = "Залезь на вышку слева от площади или иди направо, к заводи. Хватит одного места."
const ROOF_EN: String = "Climb the tower left of the square, or go right to the creek. One place is enough."


func _cut_rules(fs: int) -> void:
	var first: String = "Залезь на вышку слева от площади или иди направо, к заводи."
	var part: String = "Залезь на вышку слева от площади"
	var old_cut: String = "Залезь на вышку слева от площади или иди"
	ok("длинная подсказка: влезает первое предложение — оно целиком",
			hud._plate_cut(ROOF, fs, hud._tw(first, fs) + 1.0) == first, "«%s»" % hud._plate_cut(ROOF, fs, hud._tw(first, fs) + 1.0))
	var narrow: String = hud._plate_cut(ROOF, fs, hud._tw(old_cut, fs) + 1.0)
	ok("щель уже предложения — часть фразы до «или», а не «…или иди» без «куда»", narrow == part, "«%s»" % narrow)
	var crack: String = "Иди за стрелкой к трещине, к первой ленточке. Нажми E."
	var at_comma: String = hud._plate_cut(crack, fs, hud._tw("Иди за стрелкой к трещине, к первой", fs) + 1.0)
	ok("часть фразы — до запятой, без запятой на конце", at_comma == "Иди за стрелкой к трещине", "«%s»" % at_comma)
	var loose: String = hud._plate_cut("Иди к почте и нажми E у двери", fs, hud._tw("Иди к почте и нажми E у", fs) + 1.0)
	ok("по словам — не кончая предлогом: «Иди к почте и нажми E», а не «…E у» и не «Иди к почте»",
			loose == "Иди к почте и нажми E", "«%s»" % loose)
	# Скобка: кусок не обрывается внутри неё, а начало скобки — граница части фразы (#1395).
	var vine: String = "Лезь по лиане у фонтана (веди джойстик вверх) или почини мост в кладовой. Хватит одного пути."
	var in_paren: String = hud._plate_cut(vine, fs, hud._tw("Лезь по лиане у фонтана (веди джойстик", fs) + 1.0)
	ok("скобка не обрывается: «Лезь по лиане у фонтана», а не «…(веди джойстик»",
			in_paren == "Лезь по лиане у фонтана", "«%s»" % in_paren)
	var whole_paren: String = hud._plate_cut(vine, fs, hud._tw("Лезь по лиане у фонтана (веди джойстик вверх) или", fs) + 1.0)
	ok("скобка влезла целиком — до «или», со скобкой", whole_paren == "Лезь по лиане у фонтана (веди джойстик вверх)",
			"«%s»" % whole_paren)
	# Подсказка из пар «что нажать — что будет» через « · »: не влезла — первая пара целая (#1401).
	var pairs_bad: PackedStringArray = PackedStringArray()
	var pairs_seen: int = 0
	for key in HUD.TOUCH_HINTS:
		var hint: String = String(HUD.TOUCH_HINTS[key])
		if not hint.contains(" · ") or hint.begins_with("Забрать"):
			continue
		var pair: String = hint.split(" · ")[0]
		if not pair.contains(" — "):
			continue
		pairs_seen += 1
		var got: String = hud._touch_plate_fit(hint, fs, hud._tw(pair, fs) + 1.0)
		if got != pair:
			pairs_bad.append("«%s» → «%s»" % [hint, got])
	ok("подсказка из пар (%d): не влезла — первая пара целая, «Джойстик вверх и вниз — лезть»" % pairs_seen,
			pairs_seen >= 4 and pairs_bad.is_empty(), " | ".join(pairs_bad))
	# Первое предложение — описание: на плашке предложение с действием, а не пусто (#1395).
	var granny: String = hud._plate_cut("Бабушка Мурлыка стоит рядом. Подойди к ней и нажми E.", fs,
			hud._tw("Подойди к ней и нажми E.", fs) + 1.0)
	ok("описание первым — на плашке «Подойди к ней и нажми E.»", granny == "Подойди к ней и нажми E.", "«%s»" % granny)
	var lamps: String = hud._plate_cut("Обе лампы горят! Иди за стрелкой к почте и нажми E.", fs,
			hud._tw("Иди за стрелкой к почте и нажми E.", fs) + 1.0)
	ok("«Обе лампы горят!» уступает действию: «Иди за стрелкой к почте и нажми E.»",
			lamps == "Иди за стрелкой к почте и нажми E.", "«%s»" % lamps)
	var lift: String = hud._plate_cut("Маяк стоит на высокой площадке. Поднимись к нему и нажми E.", fs,
			hud._tw("Поднимись к нему", fs) + 1.0)
	ok("и оно не влезло — часть фразы с действием: «Поднимись к нему»", lift == "Поднимись к нему", "«%s»" % lift)
	Tr.set_language("en", false)
	var en_cut: String = hud._plate_cut(ROOF_EN, fs, hud._tw("Climb the tower left of the square, or go", fs) + 1.0)
	var en_full: String = hud._plate_cut(ROOF_EN, fs, hud._tw("Climb the tower left of the square, or go right to the creek.", fs) + 1.0)
	Tr.set_language(Tr.SOURCE, false)
	ok("по-английски так же: «Climb the tower left of the square» и первое предложение целиком",
			en_cut == "Climb the tower left of the square" and en_full == "Climb the tower left of the square, or go right to the creek.",
			"«%s» / «%s»" % [en_cut, en_full])


# ------------------------------------------------------------------ ПРЕДМЕТ В ЛАПЕ

## Подсказки о броске (#830): проверяем не исходную строку, а то, что видно между стиком и
## кнопками. В широком месте нужна вся фраза, при 250 % допустима строка до « · », а в самой
## узкой щели при крупных кнопках — короткая команда «Тап — бросок».
func _throw_hints() -> void:
	var scale0: float = UI.ui_scale
	var lang0: String = Tr.language()
	var items: Array = [[IDs.I.BALL, HUD.TOUCH_THROW_BALL], [IDs.I.BASKETBALL, HUD.TOUCH_THROW_BASKET],
			[IDs.I.NINJA_STAR, HUD.TOUCH_THROW]]
	# Ширина экрана при высоте 720 px, масштаб интерфейса, коэффициент крупных кнопок.
	var screens: Array = [[1600, 1.0, 1.0], [1600, 2.5, 1.0], [1280, 2.5, 1.0],
			[1600, 2.5, 1.1], [1600, 2.5, 1.3], [1280, 2.5, 1.3]]
	var seen: int = 0
	var failed: int = 0
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		var wrong: Array = []
		var brief: String = tr("Тап — бросок")
		for item in items:
			player.inv.slots[0] = ItemStack.new(int(item[0]), 1)
			player.inv.selected = 0
			hud._set_hint(hud._compute_hint(player.global_position))
			var full: String = tr(String(item[1]))
			var action: String = full.get_slice(" · ", 0)
			for screen in screens:
				var canvas: Vector2 = Vector2(float(screen[0]), 720.0)
				var scale: float = float(screen[1])
				var shown: String = _shown_on(canvas, scale, float(screen[2]))
				seen += 1
				var complete: bool = shown == full or (scale > 1.0 and shown == action)
				if canvas.x == 1280.0 and float(screen[2]) > 1.0 and shown == brief:
					complete = true
				if not complete or shown == "" or not _plate_clear() or (lang != Tr.SOURCE and has_cyrillic(shown)):
					wrong.append("%s, %d px, %d %%, кнопки %.1f: «%s»" % [DB.item_name(int(item[0])),
							int(canvas.x), int(scale * 100.0), float(screen[2]), shown])
		failed += wrong.size()
		ok("%s: с мячиком, баскетбольным мячом и звёздочкой на плашке видна команда броска" % lang,
				wrong.is_empty(), "; ".join(PackedStringArray(wrong)))
	print("  [замер] подсказки броска: сочетаний %d, неверных %d" % [seen, failed])
	player.inv.slots[0] = ItemStack.new()
	Tr.set_language(lang0, false)
	_restore_screen(scale0)


## Зелье, перо или склянка в лапе на телефоне при 250 %: строка целиком в щель не влезает — на
## плашке остаётся «Тапни — выпить зелье» («взмахнуть пером», «бросить склянку»), а не подсказка
## цели «Крафт: «рюкзак», тап у базы» (плейтест белки на телефоне: про зелье в лапе — ни слова).
func _potions() -> void:
	var scale0: float = UI.ui_scale
	var drink: String = tr("Тапни — выпить зелье")
	var hands: Array = []
	for id in [IDs.I.MOUSE_POTION, IDs.I.FIRE_POTION, IDs.I.ICE_POTION, IDs.I.MOUNTAIN_POTION, IDs.I.MUSHROOM_POTION,
			IDs.I.CITY_POTION, IDs.I.FOREST_POTION, IDs.I.SAND_POTION]:
		hands.append([int(id), drink])
	# Перо ночной птицы и склянки — те же строки «что нажать · что будет».
	hands.append([IDs.I.FEATHER, tr("Тапни — взмахнуть пером")])
	hands.append([IDs.I.FLASK_WATER, tr("Тапни — бросить склянку")])
	hands.append([IDs.I.FLASK_MOUSE, tr("Тапни — бросить склянку")])
	# Сачок — только 20:9. Звёздочку на обоих экранах и всех языках проверяет _throw_hints.
	hands.append([IDs.I.NET, tr("Тапни птицу — поймать её сачком"), true])
	var wrong: Array = []
	for pair in hands:
		player.inv.slots[0] = ItemStack.new(int(pair[0]), 1)
		player.inv.selected = 0
		hud._set_hint(hud._compute_hint(player.global_position))
		for canvas in ([Vector2(1600, 720)] if pair.size() > 2 else [Vector2(1600, 720), Vector2(1280, 720)]):
			var shown: String = _shown_on(canvas, 2.5)
			if not shown.begins_with(String(pair[1])):
				wrong.append("%s, %dx%d: «%s»" % [DB.item_name(int(pair[0])), int(canvas.x), int(canvas.y), shown])
	player.inv.slots[0] = ItemStack.new()
	_restore_screen(scale0)
	ok("зелье, перо, склянка и сачок в лапе на телефоне при 250 %: на плашке «Тапни — …», а не подсказка цели", wrong.is_empty(),
			"; ".join(PackedStringArray(wrong)))


## Яблоко и семечко в лапе на телефоне: тап по ячейке хотбара включает «строить» — тап по миру
## их ест и сажает (в «копать» он с яблоком ничего не делал, а с семечком копал траву), — и
## плашка говорит, что сделает тап (строки «ПКМ — …» телефон не показывал вовсе).
func _hand_use() -> void:
	var scale0: float = UI.ui_scale
	var wrong: Array = []
	for pair in [[IDs.I.APPLE, tr("Тапни — съесть")], [IDs.I.SEED_APPLE, tr("Тапни по земле — посадить семечко")]]:
		_empty_paws()
		player.inv.slots[2] = ItemStack.new(int(pair[0]), 1)
		player.inv.selected = 0
		tc.build_mode = false
		var at: Vector2 = tc.hotbar_slot_center(2) if tc.has_method("hotbar_slot_center") else hud.hotbar_slot_rect(2).get_center()
		tc._finger_down(7, at)
		tc._finger_up(7)
		var picked: bool = player.inv.selected == 2 and tc.build_mode
		hud._set_hint(hud._compute_hint(player.global_position))
		var shown: String = _shown_on(Vector2(1600, 720), 2.5)
		if not picked or not shown.begins_with(String(pair[1])):
			wrong.append("%s: ячейка %d, «строить» %s, плашка «%s»" % [DB.item_name(int(pair[0])), player.inv.selected,
					str(tc.build_mode), shown])
		_restore_screen(scale0)
	_empty_paws()
	tc.build_mode = false
	ok("телефон: яблоко и семечко из хотбара — тап ест и сажает («строить»), плашка говорит это", wrong.is_empty(),
			"; ".join(PackedStringArray(wrong)))


func _cleanup() -> void:
	if World.machines.has(_cell):
		remove_machine(_cell)
	Game.farm.clear()
	Game.fish_in_scenario = true
	player.invuln = 0.0
	_empty_paws()
	tc.force_k = _k0
	tc._relayout()
	hud._lay_sig = -1
	tc.set_enabled(false)
	clear_input()


var _down: Dictionary = {}


func _touch_at(index: int, pos: Vector2, pressed: bool) -> void:
	var e: InputEventScreenTouch = InputEventScreenTouch.new()
	e.index = index
	e.position = get_viewport().get_final_transform() * pos
	e.pressed = pressed
	Input.parse_input_event(e)


func _tap(index: int, pos: Vector2) -> void:
	_touch_at(index, pos, true)
	await get_tree().physics_frame
	_touch_at(index, pos, false)
