extends ScenarioBase
## Язык игры, этап Л1д (docs/adr/0013-localization.md): HUD по-английски.
##  * таблицы HUD — подсказки у вещей и построек, их короткие строки телефона, подсказка
##    управления, вводные строки телефона, «Новый цвет!» — русские ключи: по-английски у каждой
##    строки есть перевод без кириллицы;
##  * верхняя строка суток, отсчёт до ночи, клавиши подсказки управления, шаги обучения, строка
##    этапа на телефоне, «что дальше» после налёта, подсказка дуги ядра — по-английски;
##  * карточка «Сейчас»: шаги свободной игры и «Хозяйства» по-английски, не длиннее шести слов;
##    «Сделай …» по-прежнему открывает рецепт;
##  * плашка у сундука и своей постройки по-английски — на ПК и на телефоне, где она кнопка
##    «Pick up»: с этого слова начинается каждая строка кнопки, по нему плашку узнаёт раскладка;
##  * разбор плашки телефона работает и с переведённой строкой: короткая строка из таблицы,
##    призрак схемы, топливо горелки, дуга ядра, доска склада, слова мыши, глагол действия;
##  * снова по-русски — те же строки, что сверяют остальные сценарии.

const EN: String = "en"

var hud: HUD = null
var tc: TouchControls = null
var _bad: PackedStringArray = PackedStringArray()


func run() -> void:
	hud = UI.hud
	tc = get_tree().get_first_node_in_group("touch_controls")
	if hud == null or tc == null:
		ok("есть HUD и сенсорное управление", false)
		finish()
		return
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	clear_input()
	var base: int = stand_in_corridor(3)
	var cell: Vector2i = Vector2i(World.beacon_cell.x + 6, base - 1)
	var ru: Dictionary = _snapshot()
	ok("по-русски строки HUD прежние: кнопка «Забрать», клавиша «ПРОБЕЛ», сутки, карточка рецепта",
			String(ru["pick"]) == "Забрать: Рычаг" and String(ru["caps"]).contains("ПРОБЕЛ")
			and String(ru["day"]).contains("День") and String(ru["card"]) == "Сделай горелку"
			and String(ru["action"]) == "Рецепт", str(ru))
	Tr.set_language(EN, false)
	_tables()
	_lines()
	_cards()
	await _plate(cell)
	_touch_rules()
	Tr.set_language(Tr.SOURCE, false)
	var back: Dictionary = _snapshot()
	ok("снова по-русски — строки HUD те же, что в начале", back == ru, str(back))
	UI.touch_on = false
	tc.set_enabled(false)
	finish()


## Строки HUD для сверки «по-русски — как было»: всё собрано так, как его покажут.
func _snapshot() -> Dictionary:
	var out: Dictionary = {}
	out["day"] = hud.day_label()
	out["caps"] = str(HUD._shown_caps())
	out["tutorial"] = hud.tutorial_line(HUD.Tut.DIG, 1, 0)
	out["pick"] = hud._touch_hint(tr(HUD.HINT_PICKUP) % tr(DB.item_name(IDs.I.LEVER)))
	out["place"] = hud._touch_hint(tr(HUD.HINT_PLACE))
	hud._set_card("Сделай горелку", 0, 1, IDs.I.BURNER, Vector2.INF)
	out["card"] = hud.card_text
	out["action"] = hud._guide_card_action()
	return out


## Строка по-английски: перевод есть, кириллицы нет.
func _english(what: String, ru: String) -> String:
	var shown: String = tr(ru)
	if shown == ru or has_cyrillic(shown):
		_bad.append("%s: «%s» → «%s»" % [what, ru, shown])
	return shown


## Все русские строки значения таблицы (строка, массив, словарь) — по-английски.
func _check_value(where: String, value) -> int:
	if value is String:
		if not has_cyrillic(value):
			return 0
		_english(where, value)
		return 1
	var n: int = 0
	if value is Array:
		for v in value:
			n += _check_value(where, v)
	elif value is Dictionary:
		for k in value:
			n += _check_value(where, value[k])
	return n


# ------------------------------------------------------------------ ТАБЛИЦЫ

func _tables() -> void:
	_bad = PackedStringArray()
	var consts: Dictionary = (load("res://scripts/ui/hud.gd") as Script).get_script_constant_map()
	var count: int = 0
	for name in consts:
		count += _check_value(String(name), consts[name])
	ok("по-английски у каждой строки таблиц HUD (%d) — подсказки, телефон, управление, «Новый цвет!» — перевод без кириллицы" % count,
			_bad.is_empty() and count > 200, "%d: %s" % [_bad.size(), " | ".join(_bad.slice(0, 5))])
	# Кнопка «Забрать» телефона: по слову кнопки её узнаёт раскладка (значок, тап — забор).
	var pick: String = hud._pick_word()
	var wrong: PackedStringArray = PackedStringArray()
	var lines: Array = [tr(HUD.PICK_NAMED), tr("Забрать прокат · ")]
	for name in consts:
		var v = consts[name]
		if v is String and String(v).begins_with("Забрать"):
			lines.append(tr(String(v)))
	for line in lines:
		if not String(line).begins_with(pick):
			wrong.append(String(line))
	ok("кнопка «Забрать» на плашке телефона — «%s»: с него начинается каждая её строка (%d)" % [pick, lines.size()],
			pick == "Pick up" and wrong.is_empty() and lines.size() >= 10, " | ".join(wrong))


# ------------------------------------------------------------------ СТРОКИ HUD

func _lines() -> void:
	var day: String = hud.day_label()
	ok("верхняя строка суток — «%s»" % day, day == "Day %d" % Game.day_number and not has_cyrillic(day))
	hud.night_countdown = 40
	var pc_night: String = hud._countdown_label()
	UI.touch_on = true
	var touch_night: String = hud._countdown_label()
	UI.touch_on = false
	ok("отсчёт до ночи — «%s», на телефоне «%s»" % [pc_night, touch_night],
			pc_night == "NIGHT IN 40 s" and touch_night == "NIGHT 40 s")
	var caps: String = str(HUD._shown_caps())
	ok("подсказка управления: клавиши и подписи по-английски", caps.contains("SPACE") and caps.contains("jump")
			and caps.contains("next item") and not has_cyrillic(caps), caps)
	_bad = PackedStringArray()
	for touch in [false, true]:
		UI.touch_on = touch
		for step in [HUD.Tut.DIG, HUD.Tut.CRAFT, HUD.Tut.PLACE, HUD.Tut.TERMINAL]:
			for bagged in [false, true]:
				var line: String = hud.tutorial_line(step, 2, 1, bagged)
				if line == "" or has_cyrillic(line):
					_bad.append(line)
	UI.touch_on = false
	ok("шаги обучения на ПК и телефоне — по-английски", _bad.is_empty(), " | ".join(_bad))
	# Строка этапа на телефоне, «что дальше» после налёта.
	_bad = PackedStringArray()
	var stage0: int = Game.objective_stage
	for st in range(1, Game.OBJECTIVE_STAGES + 1):
		Game.objective_stage = st
		var help: String = hud._touch_stage_help()
		if help == "" or has_cyrillic(help) or not hud._touch_has_action(help):
			_bad.append(help)
	Game.objective_stage = stage0
	var damage0: String = Game.raid_damage
	for damage in ["section", "device", ""]:
		Game.raid_damage = damage
		var next: String = hud._raid_next_line()
		if next == "" or has_cyrillic(next):
			_bad.append(next)
	Game.raid_damage = damage0
	ok("строка этапа на телефоне (с глаголом действия) и «что дальше» после налёта — по-английски", _bad.is_empty(),
			" | ".join(_bad))
	var arc: String = Game.core_arc_hint()
	ok("подсказка дуги ядра — «%s»" % arc, arc != "" and HUD.is_core_arc_hint(arc) and not has_cyrillic(arc))
	ok("цвет луча топлива — по-английски: уголь даёт «%s»" % HUD._fuel_beam(IDs.I.COAL), HUD._fuel_beam(IDs.I.COAL) == "red")


# ------------------------------------------------------------------ КАРТОЧКА

func _cards() -> void:
	_bad = PackedStringArray()
	var keys: Array = ["Поставь горелку", "Накопай руды", "Переживи ночь", "Зажги шесть дуг", "Запусти ядро",
			"Держись у ядра", "Прочитай терминал", "Смени день", "Поставь Радужное ядро", "Возьми ядро из сундука"]
	# Шаги к первой горящей горелке и к дугам ядра — как их выдаёт Game.
	for state in [[false, true, 0, 0, 0], [false, false, 1, 0, 0], [false, false, 0, 4, 2], [false, false, 0, 1, 0],
			[false, false, 0, 4, 0]]:
		keys.append(String(Game.burner_step_for(state[0], state[1], state[2], state[3], state[4])["text"]))
	for state in [[0, 0x3F, false, 0, 0, 0, 0], [1, 0x3F, false, 0, 0, 0, 0], [1, 0x3F, false, 0, 0, 1, 0],
			[3, 0x3F, false, 0, 0, 1, 0], [3, 0x3F, true, 0, 0, 1, 0], [3, 0x3F, true, 1, 0, 1, 0],
			[11, 0x3F, true, 1, 0, 1, 0], [11, 0x3F, true, 1, 0, 1, 1], [15, 0x3F, true, 1, 0, 1, 1], [31, 0x3F, true, 1, 0, 1, 1]]:
		var step: Dictionary = Game.arc_step_for(state[0], state[1], state[2], state[3], state[4], state[5], state[6])
		if not step.is_empty():
			keys.append(String(step["text"]))
	var recipes: int = 0
	for key in keys:
		hud._set_card(String(key), 0, 1, IDs.I.BURNER, Vector2.INF)
		var shown: String = hud.card_text
		var recipe: bool = String(key).begins_with("Сделай")
		if recipe:
			recipes += 1
		if shown != tr(String(key)) or shown == String(key) or has_cyrillic(shown) or shown.split(" ").size() > HUD.CARD_WORDS \
				or hud._card_recipe != recipe or hud._guide_card_action() != ("Recipe" if recipe else "Show"):
			_bad.append("«%s» → «%s»" % [key, shown])
	ok("карточка свободной игры (%d шагов) по-английски, не длиннее %d слов; «Сделай …» (%d) открывает рецепт" % [
			keys.size(), HUD.CARD_WORDS, recipes], _bad.is_empty() and recipes >= 2, " | ".join(_bad))
	# Шаги «Хозяйства»: карточка — из ключа, плашка — уже на языке игрока.
	_bad = PackedStringArray()
	var damage0: String = Game.raid_damage
	for step in [1, 2, 3, 4, 5, 6, 7, 9]:
		Game.raid_damage = "device" if step == 9 else damage0
		hud._fill_guide(step)
		hud._set_card(hud.guide_line, 0, 1, IDs.I.PANEL, Vector2.INF)
		if has_cyrillic(hud.card_text) or has_cyrillic(hud.guide_plate) or (step != 4 and hud.card_text == ""):
			_bad.append("%d: «%s» · «%s»" % [step, hud.card_text, hud.guide_plate])
	Game.raid_damage = damage0
	ok("шаги «Хозяйства»: карточка и плашка — по-английски", _bad.is_empty(), " | ".join(_bad))


# ------------------------------------------------------------------ ПЛАШКА

func _plate(cell: Vector2i) -> void:
	var chest: Chest = put_machine("Chest", cell, 0) as Chest
	if chest == null:
		ok("сундук поставлен", false)
		return
	if chest.has_method("stamp"):
		chest.call("stamp", player)
	chest.receive_item(IDs.I.STONE, 1)
	stand_at_cell(cell + Vector2i(-1, 0))
	select_empty_slot()
	aim(World.cell_to_world(cell))
	hud._hint_t = 0.0
	await wait(0.4)
	ok("у сундука с вещами плашка — «%s»" % hud.hint_text, hud.hint_text == "[E] — open the chest"
			and hud.plate_text() == hud.hint_text)
	_empty(chest)
	hud._hint_t = 0.0
	await wait(0.4)
	ok("у пустого сундука — «%s»" % hud.hint_text, hud.hint_text == "[E] — open the chest · [X] — pick up")
	# Телефон: плашка — кнопка «Pick up» с хвостом про кнопку [E].
	tc.set_enabled(true)
	UI.touch_on = true
	hud._hint_t = 0.0
	hud._lay_sig = -1
	await wait(0.4)
	var scale0: float = UI.ui_scale
	var k0: float = tc.force_k
	tc.force_k = 1.0
	var wide: String = _shown_on(Vector2(1280, 720), 1.0)
	var pick_wide: bool = bool(hud._lay.get("hint_pick", false))
	var tall: String = _shown_on(Vector2(1280, 2844), 2.5)
	var pick_tall: bool = bool(hud._lay.get("hint_pick", false))
	tc.force_k = k0
	_restore_screen(scale0)
	ok("телефон: у пустого сундука плашка — кнопка «%s»: лёжа «%s», стоя «%s»" % [hud.plate_text(), wide, tall],
			hud.plate_text() == "Pick up chest · [E] — open" and hud._plate_is_pickup() and wide == hud.plate_text()
			and pick_wide and pick_tall and tall.begins_with("Pick up") and not tall.contains("…"))
	# Своя постройка: «[X] — pick up: Lever» на ПК, «Pick up: Lever» на телефоне, в узкой щели — «Pick up».
	var lever: MachineBase = put_machine("Lever", cell + Vector2i(3, 0), 0)
	if lever == null:
		ok("рычаг поставлен", false)
		return
	if lever.has_method("stamp"):
		lever.call("stamp", player)
	UI.touch_on = false
	var line: String = hud._pickup_line(lever)
	UI.touch_on = true
	var short: String = hud._touch_hint(line)
	var fs: int = 14
	var narrow: String = hud._touch_plate_fit(short + " · [E] — switch", fs, hud._tw("Pick up", fs) + 6.0)
	ok("своя постройка: «%s» → на телефоне «%s», в узкой щели «%s»" % [line, short, narrow],
			line == "[X] — pick up: Lever" and short == "Pick up: Lever" and narrow == "Pick up")


## Что нарисовано в плашке на экране телефона canvas при масштабе интерфейса scale.
func _shown_on(canvas: Vector2, scale: float) -> String:
	UI.ui_scale = scale
	hud.size = canvas / scale
	tc._layout_team = tc._team_rows()
	tc._layout(canvas)
	hud._lay_sig = -1
	hud.layout_rect("hint")
	return String(hud._lay.get("hint_text", ""))


func _restore_screen(scale0: float) -> void:
	UI.ui_scale = scale0
	hud.size = get_viewport().get_visible_rect().size / scale0
	tc._relayout()
	hud._lay_sig = -1


## Вынуть всё из сундука (пустой сундук можно забрать).
func _empty(chest: Chest) -> void:
	for i in chest.slots.size():
		chest.slots[i] = ItemStack.new()


# ------------------------------------------------------------------ РАЗБОР ПЛАШКИ ТЕЛЕФОНА

func _touch_rules() -> void:
	UI.touch_on = true
	var tail: String = tr(HUD.HINT_PICKUP_TAIL)
	var cases: Array = [
		[tr(HUD.HINT_PLACE), tr(HUD.TOUCH_PLACE), "строка из таблицы"],
		[tr(HUD.HINT_GHOST) % "Mirror", "Tap the ghost: Mirror", "призрак схемы"],
		[tr(HUD.HINT_BURNER_SWAP) % "red" + tail, tr(HUD.TOUCH_BURNER_SWAP), "топливо горелки, забор"],
		[tr(HUD.HINT_BURNER_SWAP) % "red", "Tap — swap fuel", "топливо горелки"],
		[Game.core_arc_hint() + tail, tr(HUD.TOUCH_PICKUP_CORE), "дуга ядра"],
		[tr(HUD.HINT_STORAGE) % [1, 3], tr(HUD.TOUCH_STORAGE), "доска склада"],
		# Еда и семечко на телефоне — свои строки (тап по ячейке включает «строить», #1605).
		[tr(HUD.HINT_EAT), tr("Тапни — съесть"), "еда — строка из таблицы"],
		[tr(HUD.HINT_PLANT), tr("Тапни по земле — посадить семечко"), "семечко — строка из таблицы"],
		# Строки со словами мыши без своей строки телефона — пусто (склянку телефон зовёт своей,
		# TOUCH_FLASK_FILL, мимо этого разбора).
		[tr(HUD.HINT_FLASK_FILL), "", "слова мыши — пусто"],
	]
	_bad = PackedStringArray()
	for row in cases:
		var got: String = hud._touch_hint(String(row[0]))
		if got != String(row[1]) or has_cyrillic(got):
			_bad.append("%s: «%s» → «%s», ждали «%s»" % [row[2], row[0], got, row[1]])
	ok("телефон: короткая строка плашки собирается из переведённой подсказки (%d случаев)" % cases.size(),
			_bad.is_empty(), " | ".join(_bad))
	var tail_line: String = HUD.touch_tail("Blinker: 1 s · " + tr("[E] или ПКМ") + " — another · " + tr("ПКМ") + " — turn")
	ok("телефон: хвост постройки — без слов мыши и в переводе: «%s»" % tail_line, tail_line == "Blinker: 1 s · [E] — another")
	ok("телефон: глагол действия узнаётся и в переводе", hud._touch_has_action("Tap the ground to dig")
			and not hud._touch_has_action("Copper ore in stone"))
	UI.touch_on = false
