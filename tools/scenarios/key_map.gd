extends ScenarioBase
## Переназначение клавиш (docs/adr/0031-key-remap.md, KeyMap; #1406).
##  * по умолчанию клавиши свои; стрелки, Esc, цифры хотбара — как есть;
##  * «Действие» на R: физическая клавиша действия — R, R значит E, а E молчит; подсказка
##    «[E] — открыть» — «[R] — открыть»;
##  * клавиша занята — обмен местами: все действия на разных клавишах;
##  * стрелки, Esc, Enter, Tab, цифры и Ctrl занять нельзя — раскладка прежняя;
##  * профиль хранит только изменённые; чтение возвращает раскладку; мусор и повторы — как было;
##  * справка «Управление» и вводная подсказка HUD — с теми клавишами, что сейчас;
##  * герой и окна — настоящими нажатиями (Input.parse_input_event): «Действие» на R — R жмёт E, а
##    E нет; рюкзак на U — U открывает, I молчит, Tab — как раньше;
##  * пауза → «Управление» → «Клавиши»: строки всех действий, нажал — ждёт, новая клавиша встала и
##    записана; Esc — передумать; нельзя — сказано почему; «Как было» — все по умолчанию.

const USE: int = 6       ## номер «Действия» в KeyMap.CODES
const LEFT: int = 0      ## «Идти влево»
const JUMP: int = 4      ## «Прыжок»
const BAG: int = 11      ## «Рюкзак»


func run() -> void:
	player.invuln = 1.0e9
	KeyMap.reset()
	_logic()
	_profile()
	_labels()
	await _hero_and_windows()
	_page()
	KeyMap.reset()
	KeyMap.save_to()
	player.invuln = 0.0
	finish()


func _logic() -> void:
	ok("по умолчанию клавиши свои: действие — E, рюкзак — I; стрелки и Esc — как есть",
			KeyMap.physical(KEY_E) == KEY_E and KeyMap.logical(KEY_I) == KEY_I and KeyMap.logical(KEY_LEFT) == KEY_LEFT
			and KeyMap.physical(KEY_LEFT) == KEY_LEFT and KeyMap.logical(KEY_ESCAPE) == KEY_ESCAPE and not KeyMap.remapped())
	ok("действия на разных клавишах, у каждого — подпись", KeyMap.CODES.size() == KeyMap.NAMES.size()
			and KeyMap.CODES.size() == KeyMap.IDS.size() and _unique())
	var r: Dictionary = KeyMap.assign(USE, KEY_R)
	ok("«Действие» на R: клавиша действия — R, R значит E, а E молчит; остальные на местах", bool(r["ok"])
			and int(r["swapped"]) == -1 and KeyMap.physical(KEY_E) == KEY_R and KeyMap.logical(KEY_R) == KEY_E
			and KeyMap.logical(KEY_E) == 0 and KeyMap.physical(KEY_A) == KEY_A and KeyMap.logical(KEY_I) == KEY_I)
	ok("подсказка «[E] — открыть» — «[R] — открыть»; без скобок — тоже; чужие скобки — как были",
			KeyMap.relabel("[E] — открыть") == "[R] — открыть" and KeyMap.relabel("E — открыть") == "R — открыть"
			and KeyMap.relabel("[1] и [Esc]") == "[1] и [Esc]", KeyMap.relabel("[E] — открыть"))
	ok("лента называет ту же клавишу, что плашка: «потряси её [E]» — «[R]»",
			HUD.device_words("потряси её [E]") == "потряси её [R]", HUD.device_words("потряси её [E]"))
	var swap: Dictionary = KeyMap.assign(USE, KEY_A)
	ok("«Действие» на A — «Идти влево» встаёт на R, где было действие: обмен местами, все на разных клавишах",
			bool(swap["ok"]) and int(swap["swapped"]) == LEFT and KeyMap.key_of(USE) == KEY_A and KeyMap.key_of(LEFT) == KEY_R
			and KeyMap.logical(KEY_A) == KEY_E and KeyMap.logical(KEY_R) == KEY_A and _unique(),
			"действие %s, влево %s" % [KeyMap.key_name(KeyMap.key_of(USE)), KeyMap.key_name(KeyMap.key_of(LEFT))])
	ok("обмен в подсказке — разом: «[E] и [A]» → «[A] и [R]»", KeyMap.relabel("[E] и [A]") == "[A] и [R]",
			KeyMap.relabel("[E] и [A]"))
	var locked: bool = true
	for code in [KEY_LEFT, KEY_ESCAPE, KEY_ENTER, KEY_TAB, KEY_1, KEY_0, KEY_CTRL, KEY_F5]:
		var no: Dictionary = KeyMap.assign(JUMP, code)
		locked = locked and not bool(no["ok"]) and String(no["why"]) == KeyMap.WHY_LOCKED
	ok("стрелки, Esc, Enter, Tab, цифры, Ctrl и F5 занять нельзя — сказано почему, раскладка прежняя",
			locked and KeyMap.key_of(JUMP) == KEY_SPACE and KeyMap.key_of(USE) == KEY_A)
	KeyMap.reset()
	ok("«Как было» — все клавиши свои", not KeyMap.remapped() and KeyMap.physical(KEY_E) == KEY_E
			and KeyMap.logical(KEY_R) == KEY_R)


func _unique() -> bool:
	var seen: Dictionary = {}
	for i in KeyMap.CODES.size():
		var k: int = KeyMap.key_of(i)
		if seen.has(k) or not KeyMap.assignable(k):
			return false
		seen[k] = true
	return true


func _profile() -> void:
	var path: String = TestEnv.file("user://key_map_scn.cfg")
	DirAccess.remove_absolute(path)
	KeyMap.assign(USE, KEY_R)
	KeyMap.assign(JUMP, KEY_L)
	KeyMap.save_to(path)
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, path)
	var saved: Variant = cfg.get_value("access", "keys", {})
	ok("в профиле — только изменённые: действие на R, прыжок на L", saved is Dictionary
			and (saved as Dictionary).size() == 2 and int(saved.get("use", 0)) == KEY_R and int(saved.get("jump", 0)) == KEY_L,
			str(saved))
	KeyMap.reset()
	KeyMap.load_from(path)
	ok("прочитали — раскладка та же", KeyMap.key_of(USE) == KEY_R and KeyMap.key_of(JUMP) == KEY_L
			and KeyMap.key_of(LEFT) == KEY_A)
	cfg.set_value("access", "keys", {"use": KEY_LEFT, "bag": "U", "nope": KEY_Z, "jump": KEY_L})
	Profile.store(cfg, path)
	KeyMap.load_from(path)
	ok("мусор в профиле — мимо: стрелка, строка и чужое действие не встают, прыжок на L встаёт",
			KeyMap.key_of(USE) == KEY_E and KeyMap.key_of(BAG) == KEY_I and KeyMap.key_of(JUMP) == KEY_L and _unique())
	cfg.set_value("access", "keys", {"use": KEY_R, "jump": KEY_R})
	Profile.store(cfg, path)
	KeyMap.load_from(path)
	ok("две клавиши на одно (файл правили руками) — вся раскладка как было", not KeyMap.remapped())
	DirAccess.remove_absolute(path)


func _labels() -> void:
	KeyMap.assign(JUMP, KEY_L)
	var rows: Array = ControlsHelp.rows(false)
	var jump_row: String = ""
	for row in rows:
		if String(row[1]).begins_with("прыжок"):
			jump_row = String(row[0])
	ok("справка «Управление»: «Пробел или W» при прыжке на L — «L или W»", jump_row == "L или W", jump_row)
	var caps: String = ""
	for row in HUD._shown_caps():
		for it in row:
			if String(it[1]) == "прыжок":
				caps = String(it[0])
	ok("вводная подсказка HUD: «ПРОБЕЛ» — «L»", caps == "L", caps)
	KeyMap.assign(JUMP, KEY_SHIFT)
	ok("подпись клавиш: «Shift», «Пробел»; плашка над рамкой — та клавиша, что сейчас",
			KeyMap.key_name(KEY_SHIFT) == "Shift" and KeyMap.key_name(KEY_SPACE) == "Пробел" and KeyMap.key_of(4) == KEY_SHIFT
			and HUD.cap_text("E") == "E")
	KeyMap.reset()


## Настоящие нажатия: Input.parse_input_event доходит и до Input.is_key_pressed, и до UI._input.
func _press(code: int, down: bool) -> void:
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = down
	Input.parse_input_event(ev)
	# Событие копится до следующего кадра; разбираем сразу — и при паузе дерева тоже.
	Input.flush_buffered_events()


func _hero_and_windows() -> void:
	await wait(0.2)
	KeyMap.assign(USE, KEY_R)
	_press(KEY_R, true)
	var by_r: bool = player._key(KEY_E)
	_press(KEY_R, false)
	_press(KEY_E, true)
	var by_e: bool = player._key(KEY_E)
	_press(KEY_E, false)
	ok("герой: «Действие» на R — зажатая R жмёт E, а зажатая E — нет", by_r and not by_e)
	KeyMap.reset()
	KeyMap.assign(BAG, KEY_U)
	UI.panel.close()
	await wait(0.1)
	_press(KEY_U, true)
	_press(KEY_U, false)
	await wait(0.1)
	var opened: bool = UI.panel.visible
	UI.panel.close()
	await wait(0.1)
	_press(KEY_I, true)
	_press(KEY_I, false)
	await wait(0.1)
	var by_i: bool = UI.panel.visible
	_press(KEY_TAB, true)
	_press(KEY_TAB, false)
	await wait(0.1)
	var by_tab: bool = UI.panel.visible
	UI.panel.close()
	ok("окна: рюкзак на U — U открывает, I молчит, Tab — как раньше", opened and not by_i and by_tab)
	KeyMap.reset()
	await wait(0.1)


func _page() -> void:   # пауза одиночной игры останавливает дерево: здесь без await
	var pm: PauseMenu = UI.pause
	pm.open()
	pm.show_controls()
	ok("«Управление» на ПК: есть кнопка «Клавиши»", pm.controls_keys.visible)
	ok("«Клавиши»: строки всех действий, на кнопках — их клавиши", pm.show_keys()
			and pm.key_buttons.size() == KeyMap.CODES.size() and (pm.key_buttons[USE] as Button).text == "E"
			and (pm.key_buttons[JUMP] as Button).text == "Пробел")
	pm.wait_key(USE)
	var waiting: bool = (pm.key_buttons[USE] as Button).text == "…" and pm.keys_note.text.contains("Действие рядом")
	_press(KEY_R, true)
	_press(KEY_R, false)
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, Profile.default_path())
	var saved: Variant = cfg.get_value("access", "keys", {})
	ok("нажал на «Действие» — ждёт; нажал R — «Действие» на R, кнопка «R», в профиле записано, игра слушается",
			waiting and KeyMap.key_of(USE) == KEY_R and (pm.key_buttons[USE] as Button).text == "R" and saved is Dictionary
			and int((saved as Dictionary).get("use", 0)) == KEY_R and pm.visible, pm.keys_note.text)
	pm.wait_key(LEFT)
	pm.take_key(KEY_R)
	ok("«Идти влево» на R — «Действие» встаёт на A, сказано обоими", KeyMap.key_of(LEFT) == KEY_R
			and KeyMap.key_of(USE) == KEY_A and pm.keys_note.text.contains("Идти влево") and pm.keys_note.text.contains("Действие рядом"),
			pm.keys_note.text)
	pm.wait_key(JUMP)
	pm.take_key(KEY_ESCAPE)
	ok("Esc — передумать: клавиша прежняя, страница открыта", KeyMap.key_of(JUMP) == KEY_SPACE and pm.keys_box.visible
			and (pm.key_buttons[JUMP] as Button).text == "Пробел")
	pm.wait_key(JUMP)
	pm.take_key(KEY_UP)
	ok("стрелку занять нельзя — сказано почему", KeyMap.key_of(JUMP) == KEY_SPACE
			and pm.keys_note.text == tr(KeyMap.WHY_LOCKED), pm.keys_note.text)
	pm.reset_keys()
	Profile.fetch(cfg, Profile.default_path())
	ok("«Как было» — все клавиши свои, в профиле пусто", not KeyMap.remapped()
			and (cfg.get_value("access", "keys", {}) as Dictionary).is_empty() and (pm.key_buttons[USE] as Button).text == "E")
	pm.back()
	ok("«Назад» — к «Управлению»", pm.controls_box.visible and not pm.keys_box.visible)
	var plate: Control = pm.title_label.get_parent().get_parent() as Control
	pm.show_keys()
	var tall: float = plate.get_combined_minimum_size().y
	ok("страница «Клавиши» не выше колонки паузы (%.0f px)" % PauseMenu.DESIGN_H, tall <= PauseMenu.DESIGN_H,
			"%.0f px" % tall)
	pm.close()
