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
##    словами, что написаны на кнопках;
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
			and not _has_cyrillic(_pm.name_hint.atr(_pm.name_hint.text)),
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
			and not _has_cyrillic(keys), keys)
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
					if text == "" or _has_cyrillic(text):
						bad.append("«%s»" % text)
					if _lines(font, text, width, size) > _lines(font, String(ru[i][k]), width, size):
						tall.append("«%s»: строк %d, по-русски «%s» — %d" % [text, _lines(font, text, width, size), String(ru[i][k]),
								_lines(font, String(ru[i][k]), width, size)])
	ok("все таблицы справки переведены целиком: %d строк на ПК и телефоне, с колесом-зумом, ступеньками кнопкой, в мастерской и в редакторе" % count,
			bad.is_empty() and count > 150, "%d: %s" % [bad.size(), " | ".join(bad.slice(0, 6))])
	ok("английская строка справки не выше русской — ни подпись, ни пояснение",
			tall.is_empty(), "%d: %s" % [tall.size(), " | ".join(tall.slice(0, 4))])
	var leads: Array = [ControlsHelp.lead(false), ControlsHelp.lead(true), ControlsHelp.lead(false, true)]
	ok("зачины страницы — по-английски", not _has_cyrillic(" ".join(PackedStringArray(leads)))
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
			if _has_cyrillic(line) or _lines(font, line, width, size) > 2:
				tall.append("«%s» — строк %d" % [line, _lines(font, line, width, size)])
		if _has_cyrillic(Skills.name_of(id)) or _has_cyrillic(Skills.effect_text(id, Skills.MAX_LEVEL)):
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
		if _has_cyrillic(cap) or font.get_string_size(cap, HORIZONTAL_ALIGNMENT_LEFT, -1, floor_size).x > room:
			bad.append("«%s» — %.0f px из %.0f" % [cap, font.get_string_size(cap, HORIZONTAL_ALIGNMENT_LEFT, -1, floor_size).x, room])
	for word in ["бросить", "строить", "держи", "лететь", "выпить"]:
		caps[word] = tc.tr(word)
		if _has_cyrillic(tc.tr(word)):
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
			if _has_cyrillic(text) and not out.has(text):
				out.append(text)
	for child in node.get_children():
		_russian_shown(child, out)
	return out


func _has_cyrillic(text: String) -> bool:
	for i in text.length():
		var code: int = text.unicode_at(i)
		if code >= 0x0400 and code <= 0x04FF:
			return true
	return false


## Во сколько строк встанет текст в колонку ширины width.
func _lines(font: Font, text: String, width: float, size: int) -> int:
	return maxi(1, int(round(font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, width, size).y / font.get_height(size))))
