extends ScenarioBase
## Язык игры, этап Л1а (docs/adr/0013-localization.md): пауза, «Управление» и «Навыки котика»
## по-английски.
##  * по-русски пауза такая же, как была: пункты, заголовок, статус;
##  * язык меняют в меню, а пауза живёт всю игру: постоянные надписи кнопок остаются русскими
##    ключами, и движок сам показывает их перевод; надписи с подстановками пауза собирает
##    заново при каждом открытии;
##  * по-английски на страницах паузы — пункты, предупреждение о выходе, «Сохранить как…»,
##    «Управление», «Навыки котика» — нет ни одной русской надписи;
##  * английские надписи влезают: колонка паузы не шире русской, справка компьютера
##    видна без прокрутки, строка справки не выше русской, строка навыка — не длиннее двух строк;
##  * все таблицы справки — компьютер, колесо-зум, телефон, «ступеньки: кнопкой», мастерская,
##    редактор карты — переведены целиком, строк столько же;
##  * кнопки телефона подписаны на языке игрока и влезают в круг, а справка зовёт их теми же
##    словами, что написаны на кнопках; награда и рюкзак называют тот же путь в навыки во всех языках;
##  * «Управление» и «Навыки котика» влезают в экран целиком на пяти экранах — монитор 16:9 и
##    4:3, телефон лёжа 16:9 и 20:9, телефон стоя — на обоих языках (холст подставляется через
##    UI.force_canvas);
##  * причина «сохранить нельзя» показана на языке игрока, а ключ причины остаётся русским;
##    имя жителя переводится, имя, которое дал хозяин своего мира, — нет;
##  * в конце язык снова русский, и пауза — русская.

const EN: String = "en"
## Свой профиль навыков: чистый, какие бы навыки ни купили сценарии до этого.
const TMP: String = "user://i18n_pause_skills.cfg"
## Кнопки телефона, которые справка называет в кавычках: подпись строки → подписи кнопок.
const NAMED: Array = [
	["«прыжок»", ["прыжок"]],
	["«бег»", ["бег"]],
	["«копать» и «строить»", ["копать", "строить"]],
	["«забрать»", ["забрать"]],
	["«рюкзак» и «журнал»", ["рюкзак", "журнал"]],
	["«импульс»", ["импульс"]],
	["«меню»", ["меню"]],
	["«полёт» и «время»", ["полёт", "время"]],
]

## Экраны: холст, «Размер интерфейса», палец ли, подпись.
const SCREENS: Array = [[Vector2(1280, 720), 1.0, false, "монитор 16:9"], [Vector2(1280, 960), 1.0, false, "монитор 4:3"],
		[Vector2(1280, 720), 2.0, true, "телефон лёжа 16:9"], [Vector2(1600, 720), 2.5, true, "телефон лёжа 20:9"],
		[Vector2(1280, 2844), 2.5, true, "телефон стоя"]]

var _pm: PauseMenu = null
## Ширина колонки пунктов по-русски, px: английская не должна быть шире.
var _ru_width: float = 0.0


func run() -> void:
	player.invuln = 1.0e9
	_pm = UI.pause
	ok("пауза создана", _pm != null and not _pm.visible)
	if _pm == null:
		finish()
		return
	var wheel0: bool = Profile.read_wheel_zoom()
	var step0: bool = Profile.read_auto_step()
	var names0: Dictionary = Village.overrides.duplicate(true)
	await _russian()
	Tr.set_language(EN, false)
	await _items()
	await _confirm_and_save_as()
	await _controls()
	_tables()
	await _skills()
	await _phone()
	_skill_hints()
	_key_strings()
	await _screens()
	# --- Назад, на русский: пауза та же, что была собрана до смены языка.
	Tr.set_language(Tr.SOURCE, false)
	Profile.write_wheel_zoom(wheel0)
	Profile.write_auto_step(step0)
	Village.overrides = names0
	scene.hardcore = false
	_pm.open()
	await get_tree().process_frame
	ok("в конце язык снова исходный, и пауза — русская", Tr.language() == Tr.SOURCE and _pm.title_label.text == "ПАУЗА"
			and _pm.continue_button.atr(_pm.continue_button.text) == "Продолжить"
			and _pm.exit_button.atr(_pm.exit_button.text) == PauseMenu.T_SAVE_EXIT,
			"%s | %s" % [_pm.title_label.text, _pm.exit_button.atr(_pm.exit_button.text)])
	_pm.close()
	get_tree().paused = false
	clear_input()
	finish()


# ------------------------------------------------------------------ ПО-РУССКИ

func _russian() -> void:
	_pm.open()
	await get_tree().process_frame
	var texts: Array = []
	for b in [_pm.continue_button, _pm.save_button, _pm.save_as_button, _pm.controls_button, _pm.exit_button, _pm.quit_button]:
		texts.append((b as Button).atr((b as Button).text))
	ok("по-русски пауза — как была: заголовок и пункты", _pm.title_label.text == "ПАУЗА"
			and texts == ["Продолжить", "Сохранить", "Сохранить как…", "Управление", "Сохранить и выйти в меню", "Выход из игры"],
			"%s | %s" % [_pm.title_label.text, str(texts)])
	_ru_width = _pm._items.get_combined_minimum_size().x
	ok("колонка пунктов по-русски помещается в экран", _ru_width >= PauseMenu.COL_W and _ru_width <= _pm.root.size.x - 2.0 * PauseMenu.PLATE_PAD,
			"%.0f px" % _ru_width)
	_pm.close()


# ------------------------------------------------------------------ ПУНКТЫ

func _items() -> void:
	ok("язык переключён на английский, пауза та же — собрана до смены языка", Tr.language() == EN and is_instance_valid(_pm))
	_pm.open()
	await get_tree().process_frame
	ok("постоянные надписи — русские ключи, а показывает их движок по-английски",
			_pm.continue_button.text == "Продолжить" and _pm.continue_button.atr(_pm.continue_button.text) == "Continue"
			and _pm.save_button.atr(_pm.save_button.text) == "Save" and _pm.quit_button.atr(_pm.quit_button.text) == "Quit game"
			and _pm.exit_button.atr(_pm.exit_button.text) == "Save and exit to menu",
			"%s → %s" % [_pm.continue_button.text, _pm.continue_button.atr(_pm.continue_button.text)])
	ok("надписи с подстановками пауза собрала заново — уже по-английски", _pm.title_label.text == "PAUSE"
			and _pm.skills_button.text == "Kitty skills (fish: %d)" % Profile.read_fish(Skills.profile_path),
			"%s | %s" % [_pm.title_label.text, _pm.skills_button.text])
	var left: PackedStringArray = _russian_shown(_pm.root)
	ok("английская пауза, пункты: русских надписей нет", left.is_empty(), "%d: %s" % [left.size(), " | ".join(left.slice(0, 6))])
	ok("английские пункты влезают: колонка паузы не шире русской", _pm._items.get_combined_minimum_size().x <= _ru_width + 0.5,
			"%.0f px, по-русски %.0f" % [_pm._items.get_combined_minimum_size().x, _ru_width])
	_pm.close()
	# Хардкор: сохранить нельзя — причина в подсказке и на кнопке, выход — через предупреждение.
	scene.hardcore = true
	_pm.open()
	await get_tree().process_frame
	ok("причина «сохранить нельзя» — на языке игрока: в подсказке и в подсказке кнопки",
			_pm.hint_label.text.contains("Can't save: hardcore — no saves.") and _pm.save_button.disabled
			and _pm.save_button.tooltip_text == "hardcore — no saves"
			and _pm.exit_button.atr(_pm.exit_button.text) == "Exit to menu", "%s | %s" % [_pm.hint_label.text, _pm.save_button.tooltip_text])
	left = _russian_shown(_pm.root)
	ok("английская пауза, хардкор: русских надписей нет", left.is_empty(), "%d: %s" % [left.size(), " | ".join(left.slice(0, 6))])


# ------------------------------------------------------------------ ПРЕДУПРЕЖДЕНИЕ И «СОХРАНИТЬ КАК»

func _confirm_and_save_as() -> void:
	_pm.exit_button.pressed.emit()
	await get_tree().process_frame
	ok("предупреждение о выходе — целой английской фразой, причина в скобках", _pm.confirm_box.visible
			and _pm.confirm_label.text == "The game is not saved (hardcore — no saves). Exit to the menu?", _pm.confirm_label.text)
	var left: PackedStringArray = _russian_shown(_pm.root)
	ok("английская пауза, предупреждение: русских надписей нет, кнопки влезают", left.is_empty()
			and _pm.confirm_box.get_combined_minimum_size().x <= _ru_width + 0.5,
			"%d: %s | %.0f px" % [left.size(), " | ".join(left.slice(0, 6)), _pm.confirm_box.get_combined_minimum_size().x])
	_pm.back()
	_pm.close()
	scene.hardcore = false
	_pm.open()
	_pm.show_save_as()
	await get_tree().process_frame
	ok("«Сохранить как…»: заголовок, текст-заглушка поля и подсказка — по-английски", _pm.name_box.visible
			and _pm.title_label.atr(_pm.title_label.text) == "SAVE AS"
			and _pm.name_edit.placeholder_text == "Name: up to %d letters" % Save.TITLE_MAX
			and not has_cyrillic(_pm.name_hint.atr(_pm.name_hint.text)),
			"%s | %s | %s" % [_pm.title_label.atr(_pm.title_label.text), _pm.name_edit.placeholder_text, _pm.name_hint.atr(_pm.name_hint.text)])
	left = _russian_shown(_pm.root)
	ok("английская пауза, «Сохранить как…»: русских надписей нет", left.is_empty(), "%d: %s" % [left.size(), " | ".join(left.slice(0, 6))])
	_pm.back()


# ------------------------------------------------------------------ «УПРАВЛЕНИЕ»

func _controls() -> void:
	if Profile.read_wheel_zoom():
		Profile.write_wheel_zoom(false)
	_pm.show_controls()
	await get_tree().process_frame
	await get_tree().process_frame
	ok("«Управление» по-английски: заголовок, зачин и все строки компьютера", _pm.controls_box.visible
			and _pm.title_label.atr(_pm.title_label.text) == "CONTROLS" and _pm.control_rows.size() == ControlsHelp.DESK.size()
			and _pm.controls_lead.text == Tr.s(ControlsHelp.LEAD_DESK) and _pm.controls_lead.text.begins_with("Like in Minecraft"),
			"%s | %s | строк %d" % [_pm.title_label.atr(_pm.title_label.text), _pm.controls_lead.text, _pm.control_rows.size()])
	var left: PackedStringArray = _russian_shown(_pm.root)
	ok("английская справка компьютера: русских надписей нет", left.is_empty(), "%d: %s" % [left.size(), " | ".join(left.slice(0, 6))])
	var grid_h: float = _pm.controls_grid.size.y
	var window_h: float = _pm.controls_scroll.size.y
	var page: Vector2 = _pm.controls_box.get_combined_minimum_size()
	ok("английская справка компьютера видна без прокрутки и помещается в экран", _pm.controls_two_columns()
			and grid_h > 100.0 and grid_h <= window_h + 1.0 and page.x <= _pm.root.size.x and page.y <= _pm.root.size.y - 60.0,
			"таблица %.0f px, окно %.0f px, страница %s" % [grid_h, window_h, str(page)])
	ok("кнопка под справкой — целой надписью: «Mouse wheel: items»", _pm.controls_wheel.is_visible_in_tree()
			and _pm.controls_wheel.text == "Mouse wheel: items", _pm.controls_wheel.text)
	_pm.controls_wheel.pressed.emit()
	await get_tree().process_frame
	var keys: String = ""
	for row in _pm.control_rows:
		keys += (row[0] as Label).text + " | "
	ok("«Mouse wheel: zoom»: строки про колесо поменялись — и тоже по-английски", _pm.controls_wheel.text == "Mouse wheel: zoom"
			and keys.contains(Tr.s(ControlsHelp.WHEEL_ITEMS_ALT)) and keys.contains("Mouse wheel,  +  −")
			and not has_cyrillic(keys), keys)
	_pm.controls_wheel.pressed.emit()
	await get_tree().process_frame
	_pm.back()


## Все таблицы справки — без паузы: переведены целиком, строк столько же, строки не длиннее.
func _tables() -> void:
	var font: Font = _pm.controls_lead.get_theme_font("font")
	var size: int = int(UI.FONT["small"])
	var bad: PackedStringArray = PackedStringArray()
	var tall: PackedStringArray = PackedStringArray()
	var count: int = 0
	for touch in [false, true]:
		for mode in ["", "wheel", "step", "creative", "editor"]:
			var en: Array = ControlsHelp.rows(touch, mode == "wheel", mode != "step", mode == "creative", mode == "editor")
			Tr.set_language(Tr.SOURCE, false)
			var ru: Array = ControlsHelp.rows(touch, mode == "wheel", mode != "step", mode == "creative", mode == "editor")
			Tr.set_language(EN, false)
			if en.size() != ru.size():
				bad.append("%s %s: строк %d, по-русски %d" % ["телефон" if touch else "ПК", mode, en.size(), ru.size()])
				continue
			for i in en.size():
				count += 1
				for k in 2:
					var text: String = String(en[i][k])
					var width: float = PauseMenu.CTRL_KEY_W if k == 0 else PauseMenu.CTRL_TEXT_W
					if text == "" or has_cyrillic(text):
						bad.append("«%s»" % text)
					if text_lines(font, text, width, size) > text_lines(font, String(ru[i][k]), width, size):
						tall.append("«%s»: строк %d, по-русски «%s» — %d" % [text, text_lines(font, text, width, size), String(ru[i][k]),
								text_lines(font, String(ru[i][k]), width, size)])
	ok("все таблицы справки переведены целиком: %d строк на ПК и телефоне, с колесом-зумом, ступеньками кнопкой, в мастерской и в редакторе" % count,
			bad.is_empty() and count > 150, "%d: %s" % [bad.size(), " | ".join(bad.slice(0, 6))])
	ok("английская строка справки не выше русской — ни подпись, ни пояснение",
			tall.is_empty(), "%d: %s" % [tall.size(), " | ".join(tall.slice(0, 4))])
	var leads: Array = [ControlsHelp.lead(false), ControlsHelp.lead(true), ControlsHelp.lead(false, true)]
	ok("зачины страницы — по-английски", not has_cyrillic(" ".join(PackedStringArray(leads)))
			and String(leads[2]).begins_with("Map editor"), str(leads))


# ------------------------------------------------------------------ «НАВЫКИ КОТИКА»

func _skills() -> void:
	var path: String = TestEnv.file(TMP)
	DirAccess.remove_absolute(path)
	Skills.profile_path = path
	_pm.show_skills()
	await get_tree().process_frame
	await get_tree().process_frame
	var left: PackedStringArray = _russian_shown(_pm.root)
	ok("«Навыки котика» по-английски: русских надписей нет", _pm.skills_box.visible
			and _pm.title_label.atr(_pm.title_label.text) == "KITTY SKILLS" and left.is_empty(),
			"%d: %s" % [left.size(), " | ".join(left.slice(0, 6))])
	var first: Dictionary = _pm.skill_rows[0]
	ok("строка навыка: название, учитель и что даёт — по-английски", (first["name"] as Label).text.begins_with("Sharp Claws")
			and (first["line"] as Label).text == "Ginger the Blacksmith: digging 15% faster"
			and (first["buy"] as Button).text == "20 fish", "%s | %s | %s" % [(first["name"] as Label).text,
			(first["line"] as Label).text, (first["buy"] as Button).text])
	var font: Font = (first["line"] as Label).get_theme_font("font")
	var size: int = int(UI.FONT["small"])
	var width: float = (first["line"] as Label).custom_minimum_size.x
	var tall: PackedStringArray = PackedStringArray()
	for s in Skills.LIST:
		var id: String = String(s["id"])
		for lv in Skills.MAX_LEVEL:
			var line: String = "%s: %s" % [Village.shown_name(int(s["teacher"])), Skills.step_text(id, lv)]
			if has_cyrillic(line) or text_lines(font, line, width, size) > 2:
				tall.append("«%s» — строк %d" % [line, text_lines(font, line, width, size)])
		if has_cyrillic(Skills.name_of(id)) or has_cyrillic(Skills.effect_text(id, Skills.MAX_LEVEL)):
			tall.append("«%s» — «%s»" % [Skills.name_of(id), Skills.effect_text(id, Skills.MAX_LEVEL)])
	ok("восемь навыков на каждом уровне: строка по-английски и не длиннее двух строк", tall.is_empty() and Skills.LIST.size() == 8,
			"%d: %s" % [tall.size(), " | ".join(tall.slice(0, 4))])
	ok("шаг навыка со стрелкой: «digging 15 → 30% faster»", Skills.step_text(Skills.DIG, 1) == "digging 15 → 30% faster"
			and Skills.effect_text(Skills.HP, 2) == "health +30", "%s | %s" % [Skills.step_text(Skills.DIG, 1), Skills.effect_text(Skills.HP, 2)])
	ok("почему навык не выучить — тоже по-английски", Skills.buy("fly") == "There is no such skill"
			and Skills.buy(Skills.DIG) == "Not enough fish: you have 0, you need 20", "%s | %s" % [Skills.buy("fly"), Skills.buy(Skills.DIG)])
	_pm.back()
	_pm.close()
	Skills.profile_path = ""
	DirAccess.remove_absolute(path)


# ------------------------------------------------------------------ ТЕЛЕФОН

func _phone() -> void:
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	ok("сенсорное управление есть", tc != null)
	if tc == null:
		return
	tc.set_enabled(true)
	await get_tree().process_frame
	await get_tree().process_frame
	var font: Font = ThemeDB.fallback_font
	var floor_size: int = int(UI.FONT["small"])
	var caps: Dictionary = {}
	var bad: PackedStringArray = PackedStringArray()
	for b in TouchControls.BUTTONS:
		var cap: String = tc.tr(String(b["cap"]))
		caps[String(b["cap"])] = cap
		var room: float = float(tc.btn_radius.get(String(b["id"]), TouchControls.BTN_R)) * TouchControls.CAP_CHORD
		if has_cyrillic(cap) or font.get_string_size(cap, HORIZONTAL_ALIGNMENT_LEFT, -1, floor_size).x > room:
			bad.append("«%s» — %.0f px из %.0f" % [cap, font.get_string_size(cap, HORIZONTAL_ALIGNMENT_LEFT, -1, floor_size).x, room])
	for word in ["бросить", "строить", "держи", "лететь", "выпить"]:
		caps[word] = tc.tr(word)
		if has_cyrillic(tc.tr(word)):
			bad.append("«%s»" % tc.tr(word))
	# Кнопка E подписана по цели: «action», а у терминала рядом с лагерем — «hold».
	ok("кнопки телефона подписаны по-английски, и подпись влезает в круг", bad.is_empty() and caps.size() >= 19
			and String(caps["прыжок"]) == "jump" and tc.e_caption() in ["action", "hold"],
			"%d: %s | подписей %d, E — «%s»" % [bad.size(), " | ".join(bad.slice(0, 6)), caps.size(), tc.e_caption()])
	var off: PackedStringArray = PackedStringArray()
	for pair in NAMED:
		var label: String = Tr.s(String(pair[0]))
		for word in pair[1]:
			if not label.contains("“%s”" % String(caps.get(String(word), "?"))):
				off.append("%s — нет “%s”" % [label, String(caps.get(String(word), "?"))])
	ok("справка зовёт кнопки телефона теми же словами, что написаны на кнопках", off.is_empty(), " | ".join(off))
	_pm.open()
	_pm.show_controls()
	await get_tree().process_frame
	await get_tree().process_frame
	var left: PackedStringArray = _russian_shown(_pm.root)
	ok("английская справка телефона: все строки, зачин и кнопка «Steps: auto»; русских надписей нет",
			_pm.control_rows.size() == ControlsHelp.TOUCH.size() and _pm.controls_lead.text == Tr.s(ControlsHelp.LEAD_TOUCH)
			and not _pm.controls_wheel.visible and _pm.controls_step.is_visible_in_tree()
			and _pm.controls_step.text == ("Steps: auto" if Profile.read_auto_step() else "Steps: by button") and left.is_empty(),
			"%s | %d: %s" % [_pm.controls_step.text, left.size(), " | ".join(left.slice(0, 6))])
	_pm.close()
	tc.set_enabled(false)
	await get_tree().process_frame


## Награда и рюкзак называют две реальные кнопки. Проверяем текст ленты и окна,
## а не только ключи перевода. Рыбки и навыки берём из изолированного профиля сценариев.
func _skill_hints() -> void:
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	if tc == null:
		ok("для проверки подсказки нужна кнопка меню", false)
		return
	var saved_lang: String = Tr.language()
	var saved_touch: bool = tc.enabled
	var saved_allow: bool = Game.fish_in_scenario
	var saved_day: int = Game._skill_hint_day
	var saved_shift: int = Game.shift_fish
	var saved_path: String = Skills.profile_path
	var saved_fish: int = Profile.read_fish()
	var saved_owned: PackedStringArray = Profile.read_owned()
	var saved_skills: int = Profile.read_skills()
	var saved_open: int = player.inv.open
	var saved_bag_note: float = player._bag_note_t
	var saved_feedback: String = UI.panel.last_feedback
	var notes: Array = UI.hud.notes.duplicate(true)
	Skills.profile_path = ""
	Profile.write_skills(0)
	Game.fish_in_scenario = true
	player.inv.set_open(Skills.BAG_BASE)
	tc.set_enabled(true)
	var bag_key: String = ""
	for button in TouchControls.BUTTONS:
		if button["id"] == "inv":
			bag_key = String(button["cap"])
	var price: int = Skills.cheapest_next({})
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		Profile.write_shop(0, saved_owned)
		Game._skill_hint_day = -1
		UI.hud.clear_notes()
		var paid: bool = Game.fish_local(price)
		var note: String = String(UI.hud.notes.back()["text"]) if not UI.hud.notes.is_empty() else ""
		tc._press("inv")
		var panel: InventoryPanel = UI.panel
		panel._skill_at = -1000000
		var spot: Rect2 = panel._skills_rect()
		var shown: String = panel._skills_label(spot)
		var label: String = Skills.menu_label()
		var caption: String = tc.tr(bag_key)
		var quotes: String = "«»" if lang in [Tr.SOURCE, "es"] else "“”"
		var target: String = "%s%s%s → %s%s%s" % [quotes[0], caption, quotes[1], quotes[0], label, quotes[1]]
		var trace: bool = caption != "" and label != "" and note.contains(target) \
				and not note.contains("[K]") and (lang == Tr.SOURCE or not has_cyrillic(note))
		if lang == Tr.SOURCE:
			trace = trace and note.ends_with("Открой «рюкзак» → «Навыки котика».")
		elif lang == EN:
			trace = trace and note.ends_with("Open “backpack” → “Kitty skills”.")
		ok("рыбки → та же кнопка рюкзака и та же кнопка навыков (%s)" % lang,
				paid and panel.visible and spot.has_area() and shown.contains(label) and trace, "%s | %s" % [note, shown])
		panel._click(spot.get_center(), false)
		ok("кнопка открыла страницу навыков (%s)" % lang, _pm.skills_box.is_visible_in_tree())
		_pm.close()
		panel.close()
		_bag_skill_hint(tc, lang, "(%s)" % target)

	tc.set_enabled(false)
	Tr.set_language(EN, false)
	Game._skill_hint_day = -1
	UI.hud.clear_notes()
	var paid: bool = Game.fish_local(1)
	var pc_note: String = String(UI.hud.notes.back()["text"]) if not UI.hud.notes.is_empty() else ""
	ok("на компьютере награда по-прежнему подсказывает клавишу K", paid and pc_note.contains("[K] — kitty skills"), pc_note)
	var next_notes: int = UI.hud.notes.size()
	Game.fish_local(1)
	ok("в ту же смену подсказка о навыке не повторяется", UI.hud.notes.size() == next_notes + 1
			and not String(UI.hud.notes.back()["text"]).contains("[K]"))

	UI.panel.open(player)
	UI.panel.held = ItemStack.new(IDs.I.STONE, 1)
	UI.panel._click_inv(player.inv.open, false)
	ok("на компьютере подсказка закрытой ячейки прежняя",
			UI.panel.last_feedback == Tr.s(InvOps.LOCKED_SLOT), UI.panel.last_feedback)
	UI.panel.held = ItemStack.new()
	UI.panel.close()

	Profile.write_shop(saved_fish, saved_owned)
	Profile.write_skills(saved_skills)
	Skills.profile_path = saved_path
	Game.fish_in_scenario = saved_allow
	Game._skill_hint_day = saved_day
	Game.shift_fish = saved_shift
	player.inv.set_open(saved_open)
	player._bag_note_t = saved_bag_note
	UI.panel.last_feedback = saved_feedback
	UI.hud.notes = notes
	Tr.set_language(saved_lang, false)
	tc.set_enabled(saved_touch)


func _bag_skill_hint(tc: TouchControls, lang: String, target: String) -> void:
	tc._press("inv")
	var panel: InventoryPanel = UI.panel
	panel.held = ItemStack.new(IDs.I.STONE, 1)
	panel._click_inv(player.inv.open, false)
	var locked: String = panel.last_feedback
	ok("закрытая ячейка в рюкзаке называет те же кнопки (%s)" % lang,
			panel.visible and panel.held.count == 1 and locked.contains(target), locked)
	panel.held = ItemStack.new()
	panel.close()

	UI.hud.clear_notes()
	player._bag_note_t = -1.0e9
	player._bag_full_note()
	var full: String = String(UI.hud.notes.back()["text"]) if not UI.hud.notes.is_empty() else ""
	ok("полный рюкзак в ленте называет те же кнопки (%s)" % lang, full.contains(target), full)


# ------------------------------------------------------------------ ЭКРАНЫ

## «Управление» и «Навыки котика» на пяти экранах и двух языках: страница влезает целиком.
func _screens() -> void:
	var scale0: float = UI.ui_scale
	var touch0: bool = UI.touch_on
	var fails: PackedStringArray = PackedStringArray()
	var seen: int = 0
	for screen in SCREENS:
		UI.touch_on = bool(screen[2])
		UI.set_ui_scale(float(screen[1]), false)
		UI.force_canvas = screen[0]
		# Раскладку страницы пауза считает при открытии — на холсте, который уже устоялся.
		for i in 2:
			await get_tree().process_frame
		for lang in [Tr.SOURCE, EN]:
			Tr.set_language(String(lang), false)
			for page in ["controls", "skills"]:
				_pm.open()
				if page == "controls":
					_pm.show_controls()
				else:
					_pm.show_skills()
				for i in 3:
					await get_tree().process_frame
				var plate: Control = _pm.title_label.get_parent().get_parent() as Control
				# Место на экране этого устройства в px страницы: холст, делённый на её коэффициент.
				var room: Vector2 = (screen[0] as Vector2) / _pm.scale.x
				seen += 1
				print("  [замер] %s, %s, %s: страница %s, места %s, коэффициент %.2f" % [screen[3], lang, page, str(plate.size),
						str(room), _pm.scale.x])
				if plate.size.x > room.x + 0.5 or plate.size.y > room.y + 0.5:
					fails.append("%s, %s, %s: страница %s не влезает в %s" % [screen[3], lang, page, str(plate.size), str(room)])
				_pm.close()
				await get_tree().process_frame
	UI.force_canvas = Vector2.ZERO
	UI.set_ui_scale(scale0, false)
	UI.touch_on = touch0
	Tr.set_language(EN, false)
	ok("пять экранов и два языка: «Управление» и «Навыки котика» влезают целиком", fails.is_empty() and seen == 20,
			"%d: %s" % [fails.size(), "; ".join(fails)])


# ------------------------------------------------------------------ КЛЮЧИ

func _key_strings() -> void:
	ok("причина — ключ: в коде она русская, по ней сравнивают; игроку её переводит тот, кто показывает",
			Save.NET_HOST_SAVES == "сохраняет хост" and Tr.s(Save.NET_HOST_SAVES) == "the host saves"
			and Save.save_blocker() == "" and _pm.save_blocked() == "", "%s | «%s»" % [Tr.s(Save.NET_HOST_SAVES), Save.save_blocker()])
	Village.overrides = {}
	var own: String = Village.shown_name(1)
	Village.overrides = {1: {"name": "Кузнец Вася"}}
	ok("имя жителя — на языке игрока; имя, которое дал хозяин своего мира, остаётся как есть",
			own == "Ginger the Blacksmith" and Village.npc_name(1) == "Кузнец Вася" and Village.shown_name(1) == "Кузнец Вася"
			and Village.shown_name(0) == "Granny Purr", "%s | %s | %s" % [own, Village.shown_name(1), Village.shown_name(0)])
	Village.overrides = {}


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Русские надписи, которые сейчас видны под узлом node, — так, как их покажет движок (надпись,
## подсказку и текст-заглушку поля он переводит сам). То, что набрал игрок в поле, — не надпись.
func _russian_shown(node: Node, out: PackedStringArray = PackedStringArray()) -> PackedStringArray:
	if node is Control and (node as Control).is_visible_in_tree():
		var shown: PackedStringArray = PackedStringArray()
		if node is Label or node is Button:
			shown.append(node.atr(String(node.text)))
		if node is LineEdit:
			shown.append(node.atr(String(node.placeholder_text)))
		shown.append(node.atr(String((node as Control).tooltip_text)))
		for text in shown:
			if has_cyrillic(text) and not out.has(text):
				out.append(text)
	for child in node.get_children():
		_russian_shown(child, out)
	return out
