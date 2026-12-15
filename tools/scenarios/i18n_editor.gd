extends ScenarioBase
## Язык игры, этап Л2д (docs/adr/0013-localization.md): мастерская по-английски — редактор
## карты, панель, вводные строки.
##  * по-русски названия инструментов, подсказки и строка состояния прежние;
##  * по-английски: инструменты, подсказки при выборе на ПК и телефоне, густота сеятеля,
##    подсказки кнопок панели — без кириллицы и не длиннее русских ленты (HUD.NOTE_LONG);
##  * вводные строки мастерской, редактора и «Играть» — по-английски, на телефоне — короткие;
##  * в открытом редакторе строка состояния и ответы (сеятель, пустая кисть, область, рука) —
##    по-английски, имя схемы у курсора — как в тетради;
##  * название карты и причина «не вышло» — по-английски;
##  * снова по-русски — как было.

const EN: String = "en"
const WORKSHOP: int = 3
## Строка ленты телефона в мастерской: не длиннее 30 знаков (Creative.INTRO_TOUCH).
const TOUCH_NOTE: int = 30

var ed: MapEditor = null
var _bad: PackedStringArray = PackedStringArray()
var _notes: PackedStringArray = PackedStringArray()


func run() -> void:
	player.invuln = 1.0e9
	clear_input()
	ed = scene.get("map_editor")
	var slot0: String = Save.slot
	var title0: String = Save.title
	ok("по-русски инструменты и подсказки прежние: «%s»" % MapEditor.TOOL_ABOUT[0],
			tr(MapEditor.TOOL_NAMES[0]) == "Кисть" and tr(MapEditor.TOOL_ABOUT[0]).begins_with("Кисть: левая кнопка")
			and Tr.s(Creative.MAP_TITLE) == "Моя карта")
	Game.notification.connect(_on_note)
	Tr.set_language(EN, false)
	_tables()
	if ed != null:
		await _editor()
	Tr.set_language(Tr.SOURCE, false)
	if ed != null:
		ok("снова по-русски — строка состояния прежняя: «%s»" % UI.editor.status_line(),
				UI.editor.status_line().begins_with("Кисть") or UI.editor.status_line().begins_with("Схема")
				or UI.editor.status_line().begins_with("Сеятель") or UI.editor.status_line().begins_with("Рука"))
		ed.test_input = {}
		ed.close()
	Game.notification.disconnect(_on_note)
	Game.creative = false
	Save.slot = slot0
	Save.title = title0
	clear_input()
	finish()


func _on_note(text: String, _color: Color) -> void:
	_notes.append(text)


## Строка без кириллицы — иначе в список провалов.
func _english(what: String, text: String) -> void:
	if text == "" or has_cyrillic(text):
		_bad.append("%s: «%s»" % [what, text])


# ------------------------------------------------------------------ ТАБЛИЦЫ

func _tables() -> void:
	_bad = PackedStringArray()
	var count: int = 0
	for table in [MapEditor.TOOL_NAMES, MapEditor.TOOL_ABOUT, MapEditor.TOOL_ABOUT_TOUCH, MapEditor.DENSITY_NAMES]:
		for line in table:
			_english("инструмент", tr(String(line)))
			if tr(String(line)).length() > maxi(HUD.NOTE_LONG, String(line).length()):
				_bad.append("длинно: «%s»" % tr(String(line)))
			count += 1
	ok("инструменты редактора, их подсказки на ПК и телефоне, густота (%d) — по-английски" % count,
			_bad.is_empty() and count == 17, " | ".join(_bad.slice(0, 4)))
	_bad = PackedStringArray()
	count = 0
	for touch in [false, true]:
		for lines in [Creative.intro(touch), Creative.editor_intro(touch), Creative.play_intro(touch)]:
			for line in lines:
				var en: String = tr(String(line))
				_english("вводная", en)
				var room: int = maxi(TOUCH_NOTE, String(line).length()) if touch else maxi(HUD.NOTE_LONG, String(line).length())
				if en.length() > room:
					_bad.append("длинно (%d > %d): «%s»" % [en.length(), room, en])
				count += 1
	ok("вводные строки мастерской, редактора и «Играть» (%d) — по-английски и не длиннее, чем помещается" % count,
			_bad.is_empty() and count == 20, " | ".join(_bad.slice(0, 4)))
	_bad = PackedStringArray()
	var panel: EditorPanel = UI.editor
	var ids: Array = EditorPanel.TIPS.keys()
	for i in MapEditor.TOOL_NAMES.size():
		ids.append("tool%d" % i)
	for id in ids:
		_english("подсказка %s" % id, panel.tip_text(String(id)))
	ok("подсказки кнопок панели (%d) — по-английски: «%s»" % [ids.size(), panel.tip_text("tool%d" % MapEditor.Tool.SEED)],
			_bad.is_empty() and panel.tip_text("undo") == "Undo stroke (Ctrl+Z)", " | ".join(_bad))
	ok("название карты и причины «не вышло» — по-английски: «%s»" % Tr.s(Creative.MAP_TITLE),
			Tr.s(Creative.MAP_TITLE) == "My map" and Tr.s("это не мастерская") == "this isn't the workshop")


# ------------------------------------------------------------------ РЕДАКТОР

func _editor() -> void:
	Game.creative = true
	Save.slot = Creative.slot(WORKSHOP)
	Save.title = Creative.title(WORKSHOP)
	stand_in_corridor(4)
	await wait(0.3)
	ed.open()
	await wait(0.3)
	_bad = PackedStringArray()
	_notes = PackedStringArray()
	ed.set_tool(MapEditor.Tool.SEED)
	ed.step_density()
	ed.set_tool(MapEditor.Tool.AREA)
	ed.set_tool(MapEditor.Tool.HAND)
	ed.set_tool(MapEditor.Tool.BRUSH)
	for n in _notes:
		_english("выбор инструмента", n)
	ok("выбор инструмента и густоты — ответы по-английски: «%s»" % (_notes[0] if not _notes.is_empty() else ""),
			_bad.is_empty() and _notes.size() >= 5 and _notes[0].begins_with("Seeder: ") and _notes[0].contains("Now — "),
			" | ".join(_bad.slice(0, 3)))
	var status: String = UI.editor.status_line()
	ok("строка состояния по-английски: «%s»" % status, status.begins_with("Brush ") and not has_cyrillic(status)
			or status.contains("brush is empty"))
	_bad = PackedStringArray()
	var keep: Dictionary = ed.brush()
	ed.quick[ed.quick_sel] = {}
	ed.last_deny = ""
	var c: Vector2i = World.world_to_cell(ed.cam_pos)
	ed.paint_at(c, true)
	_english("пустая кисть", ed.last_deny)
	var empty_brush: String = ed.last_deny
	ed.set_tool(MapEditor.Tool.SEED)
	ed.last_deny = ""
	ed.sow(c)
	_english("пустой сеятель", ed.last_deny)
	ed.set_tool(MapEditor.Tool.BRUSH)
	ed.quick[ed.quick_sel] = keep
	ok("ответы редактора по-английски: «%s»" % empty_brush, _bad.is_empty()
			and empty_brush == "The brush is empty: pick a block in the palette.", " | ".join(_bad))
	_notes = PackedStringArray()
	ed.arm_stamp(SchemeBook.PAGES[0])
	var stamp_note: String = _notes[_notes.size() - 1] if not _notes.is_empty() else ""
	var stamp_status: String = UI.editor.status_line()
	ok("схема у курсора — имя как в тетради: «%s», «%s»" % [stamp_note, stamp_status],
			stamp_note.begins_with("“Auto door”") and stamp_status.begins_with("Blueprint “Auto door”")
			and not has_cyrillic(stamp_note))
	ed.stamp = {}
