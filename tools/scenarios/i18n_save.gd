extends ScenarioBase
## Язык игры, этап Л2и (docs/adr/0013-localization.md): сохранение и загрузка по-английски.
##  * F5 в своём слоте — «Game saved (F9 — load).»; первое F9 спрашивает «Load the save? …»,
##    загрузка — «Game loaded: day N.»; F9 без сохранения — «Can't load: there is no save.»;
##  * причины — ключи, переводит тот, кто показывает: не файл сохранения, не файл мира,
##    название не годится;
##  * меню «Загрузить»: строка битого файла — «… can't be read: the file is damaged»;
##  * мир, который увела новая игра, зовётся на языке игрока — «Previous world», и строка
##    «Your previous world is safe: …»;
##  * имя файла мира для друга — «world_<номер мира>_day_<смена>.mursave»;
##  * снова по-русски — те же строки, что в начале.
## Слоты — свои: сохранение игрока не трогаем.

const EN: String = "en"
const SLOT: String = "i18n_save"
const EMPTY_SLOT: String = "i18n_save_none"

var _notes: PackedStringArray = PackedStringArray()
var _bad: PackedStringArray = PackedStringArray()


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	var slot0: String = Save.slot
	Game.notification.connect(_on_note)
	var ru: Dictionary = await _lines()
	ok("по-русски строки прежние: «%s», «%s»" % [ru.get("F5/сохранено"), ru.get("прежний мир/название")],
			String(ru.get("F5/сохранено", "")) == "Забег сохранён (F9 — загрузить)."
			and String(ru.get("прежний мир/название", "")).begins_with("Прежний мир")
			and String(ru.get("файл для друга", "")).begins_with("мир_"))
	Tr.set_language(EN, false)
	var en: Dictionary = await _lines()
	_check(ru, en)
	Tr.set_language(Tr.SOURCE, false)
	var back: Dictionary = await _lines()
	ok("снова по-русски — строки те же", back == ru, _diff(ru, back))
	Game.notification.disconnect(_on_note)
	Save.slot = slot0
	finish()


## Все строки этапа. Ключ — «что/случай».
func _lines() -> Dictionary:
	var out: Dictionary = {}
	# F9 без сохранения.
	Save.slot = EMPTY_SLOT
	Save.delete_world(EMPTY_SLOT)
	_notes.clear()
	UI.quick_load()
	out["F9/нет сохранения"] = _last_note()
	# F5, вопрос F9 и загрузка — в своём слоте.
	Save.slot = SLOT
	Save.delete_world(SLOT)
	_notes.clear()
	UI.quick_save()
	out["F5/сохранено"] = _last_note()
	UI._f9_at = -1000000
	_notes.clear()
	UI._f9_pressed()
	out["F9/спрашивает"] = _last_note()
	UI._f9_at = -1000000
	_notes.clear()
	UI.quick_load()
	out["F9/загружено"] = _last_note()
	await wait(0.2)
	out["файл для друга"] = Save.bundle_file_name(SLOT)
	out["файл для друга, копия смены"] = Save.bundle_file_name(SLOT, 3)
	# Мир, который увела новая игра: название — на языке игрока.
	var kept: String = Save.keep_previous(SLOT)
	out["прежний мир/название"] = Save.slot_title(kept)
	Save.kept_title = Save.slot_title(kept)
	_notes.clear()
	UI._tell_kept()
	out["прежний мир/строка"] = _last_note()
	Save.delete_world(kept)
	# Причины: ключи, переводит тот, кто показывает.
	var err0: String = Save.last_error
	Save.decode(PackedByteArray([1, 2, 3]))
	out["причина/не сохранение"] = tr(Save.last_error)
	Save.last_error = err0
	out["причина/не файл мира"] = tr(String(Save.unpack_bundle(PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0]))["error"]))
	out["причина/принять файл"] = tr(String(Save.import_bundle(PackedByteArray([1, 2, 3]))["error"]))
	out["причина/пустое название"] = tr(Save.title_error(""))
	out["причина/одни значки"] = tr(Save.title_error("!!!"))
	# Меню «Загрузить»: строка битого файла.
	out["меню/битый файл"] = MainMenu.save_row_text({"slot": SLOT, "ok": false, "error": "файл повреждён", "time": 0})
	out["Мурград пришёл"] = tr(Save.NOTE_VILLAGE_CAME)
	out["рассвет"] = tr(UI.DAWN_SAVED)
	Save.delete_world(SLOT)
	return out


## По-английски каждая строка — без кириллицы и не та, что по-русски.
func _check(ru: Dictionary, en: Dictionary) -> void:
	_bad = PackedStringArray()
	for key in en:
		var line: String = String(en[key])
		if line == "" or has_cyrillic(line) or line == String(ru.get(key, "")):
			_bad.append("%s: «%s»" % [key, line])
	ok("сохранение и загрузка (%d строк) — по-английски, без кириллицы" % en.size(), _bad.is_empty() and en.size() >= 15,
			" | ".join(_bad.slice(0, 6)))
	ok("F5 и F9: «%s», «%s»" % [en.get("F5/сохранено"), en.get("F9/нет сохранения")],
			String(en.get("F5/сохранено", "")) == "Game saved (F9 — load)."
			and String(en.get("F9/нет сохранения", "")) == "Can't load: there is no save."
			and String(en.get("F9/спрашивает", "")).begins_with("Load the save?")
			and String(en.get("F9/загружено", "")).begins_with("Game loaded: day "))
	ok("причины: «%s», «%s»" % [en.get("причина/не файл мира"), en.get("меню/битый файл")],
			String(en.get("причина/не сохранение", "")) == "this isn't a save file"
			and String(en.get("причина/не файл мира", "")) == "this isn't a world file"
			and String(en.get("причина/пустое название", "")) == "enter a name"
			and String(en.get("меню/битый файл", "")).ends_with("can't be read: the file is damaged"))
	ok("прежний мир и файл для друга: «%s», «%s»" % [en.get("прежний мир/строка"), en.get("файл для друга")],
			String(en.get("прежний мир/название", "")).begins_with("Previous world")
			and String(en.get("прежний мир/строка", "")).begins_with("Your previous world is safe: “Previous world")
			and String(en.get("файл для друга", "")).begins_with("world_")
			and String(en.get("файл для друга", "")).ends_with("_day_%d.%s" % [Game.day_number, Save.BUNDLE_EXT])
			and String(en.get("файл для друга, копия смены", "")).ends_with("_day_3.%s" % Save.BUNDLE_EXT))


func _on_note(note: String, _color: Color) -> void:
	_notes.append(note)


func _last_note() -> String:
	return _notes[_notes.size() - 1] if not _notes.is_empty() else ""


## Ключи, где строки разошлись (для сообщения о провале).
func _diff(a: Dictionary, b: Dictionary) -> String:
	var out: PackedStringArray = PackedStringArray()
	for key in a:
		if a[key] != b.get(key):
			out.append("%s: «%s» → «%s»" % [key, a[key], b.get(key)])
	return " | ".join(out.slice(0, 4))
