extends ScenarioBase
## Язык игры, этап Л4а (docs/adr/0013-localization.md): испанский каталог.
##  * испанский — в списке языков и называет себя сам («Español»); пока перевод не вычитал
##    человек, он не помечен готовым и испанскому телефону сам не включается;
##  * каталог на месте: переведено больше половины строк английского каталога (перевод
##    догоняет код, ADR-013 § 3.6 — новая строка сначала выходит по-русски), и в испанских
##    строках нет кириллицы, кроме имён подстановок вроде {имя};
##  * заметки о предметах — в тех же пределах длины, что русские (шапка item_notes.gd):
##    «что это», «где взять», жилы, шаги «как пользоваться» и «как добыть» под входом рецепта;
##  * по-испански «Назад» — «Atrás», слово по числу — по правилам языка (один — «viaje»,
##    0, 2, 5, 21 — «viajes»), дробь — с запятой, имя в кавычках — «ёлочками»;
##  * слова клавиатуры в испанских строках телефон меняет так же, как в русских: каждая пара
##    замен, левая часть которой есть в русской строке, есть и в её испанском переводе, а после
##    замены её там уже нет;
##  * короткие строки телефона с глаголом действия — с испанским глаголом (по нему плашка
##    отличает «что нажать» от описания), подсказку дуги ядра плашка узнаёт по испанскому слову;
##  * снова по-русски — строки прежние.

const ES: String = "es"
const FORMS: Array = ["рейс", "рейса", "рейсов"]
const PLACEHOLDER: String = "\\{[^{}]*\\}"
## Ключ строки с контекстом в списке каталога: «контекст␄строка».
const CTX: String = "\u0004"

## Строка «Кто есть кто» в журнале (как в i18n_lore): кличка с позывным, промежуток, роль.
const ROW_NAME_W: float = 174.0
const ROW_W: float = 260.0
const ROW_GAP: float = 8.0

var hud: HUD = null
var _bad: PackedStringArray = PackedStringArray()


func run() -> void:
	hud = UI.hud
	ok("есть HUD", hud != null)
	if hud == null:
		finish()
		return
	_listed()
	var actions: PackedStringArray = _action_lines()
	Tr.set_language(ES, false)
	_basics()
	_names()
	_catalog()
	_notes()
	_touch(actions)
	Tr.set_language(Tr.SOURCE, false)
	ok("снова по-русски — строки прежние", Tr.language() == Tr.SOURCE and tr("Назад") == "Назад"
			and Tr.n(5, FORMS) == "рейсов" and Tr.decimal("1.5") == "1,5", tr("Назад"))
	finish()


func _listed() -> void:
	ok("испанский — в списке языков и называет себя сам", Tr.languages().has(ES) and Tr.name_of(ES) == "Español",
			str(Tr.languages()))
	ok("испанскому телефону — испанский, только когда перевод помечен готовым; до того — как всем",
			Tr.default_for(ES) == (ES if Tr.ready(ES) else Tr.default_for("de")), Tr.default_for(ES))


## Короткие строки телефона, в которых по-русски есть глагол действия (HUD.ACTION_WORDS).
func _action_lines() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for key in HUD.TOUCH_HINTS:
		var line: String = String(HUD.TOUCH_HINTS[key])
		if line != "" and hud._touch_has_action(line):
			out.append(line)
	for line in HUD.INTRO_LINES:
		if hud._touch_has_action(String(line)):
			out.append(String(line))
	return out


func _basics() -> void:
	ok("язык переключён на испанский", Tr.language() == ES and TranslationServer.get_locale() == ES, Tr.language())
	ok("«Назад» — «Atrás»", tr("Назад") == "Atrás" and Tr.s("Назад") == "Atrás", tr("Назад"))
	var words: Array = []
	for n in [1, 0, 2, 5, 21, 101]:
		words.append(Tr.n(n, FORMS))
	ok("слово по числу — по испанским правилам: один «viaje», остальное «viajes»",
			words == ["viaje", "viajes", "viajes", "viajes", "viajes", "viajes"], str(words))
	ok("дробь — с запятой, имя — в «ёлочках»", Tr.decimal("1.5") == "1,5" and Tr.quote("Murgrad") == "«Murgrad»",
			"%s / %s" % [Tr.decimal("1.5"), Tr.quote("Murgrad")])
	var pair: String = Tr.f("{a} и {b}", {"a": "Canelo", "b": "Menta"})
	ok("строка с подстановками по именам переведена и собрана", pair == "Canelo y Menta", pair)


## Клички, позывные и фамилии в каждом списке не повторяются (по-русски они разные — разными
## остаются и в переводе); строка журнала с самой широкой кличкой, позывным и ролью влезает.
func _names() -> void:
	_bad = PackedStringArray()
	var lists: Dictionary = {"клички лора": Lore.NAMES_M + Lore.NAMES_F, "фамилии": Lore.SURNAMES,
			"позывные": Lore.CALLSIGNS, "покупатели": Farm.NAMES, "работники": Workers.NAMES,
			"черви": WormPets.NAMES}
	for title in lists:
		var seen: Dictionary = {}
		for ru in lists[title]:
			var shown: String = Tr.s(String(ru))
			if seen.has(shown):
				_bad.append("%s: «%s» и «%s» → «%s»" % [title, seen[shown], ru, shown])
			seen[shown] = String(ru)
	ok("клички, позывные и фамилии по-испански в каждом списке не повторяются", _bad.is_empty(), " | ".join(_bad))
	var font: Font = ThemeDB.fallback_font
	var font_size: int = int(UI.FONT["small"])
	var widest: String = ""
	var name_w: float = 0.0
	for nm in Lore.NAMES_M + Lore.NAMES_F:
		for call_sign in Lore.CALLSIGNS:
			var row: String = Tr.s(String(nm)) + " " + Tr.quote(Tr.s(String(call_sign)))
			var w: float = font.get_string_size(row, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
			if w > name_w:
				name_w = w
				widest = row
	var role_w: float = 0.0
	var role: String = ""
	for r in Lore.ROLES:
		var w: float = font.get_string_size(Tr.s(String(r)), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		if w > role_w:
			role_w = w
			role = Tr.s(String(r))
	ok("строка журнала по-испански влезает: «%s» — %d точек из %d, с ролью «%s» — %d из %d" % [widest,
			roundi(name_w), roundi(ROW_NAME_W), role, roundi(name_w + ROW_GAP + role_w), roundi(ROW_W)],
			name_w <= ROW_NAME_W and name_w + ROW_GAP + role_w <= ROW_W)


## Весь каталог: перевод есть у каждой строки, кириллицы в переводах нет (кроме имён подстановок).
func _catalog() -> void:
	var es: Translation = TranslationServer.get_translation_object(ES)
	var en: Translation = TranslationServer.get_translation_object("en")
	ok("испанский каталог загружен", es != null and es.locale == ES)
	if es == null:
		return
	# Перевод догоняет код (ADR-013, § 3.6): новая строка сначала выходит по-русски, и PR со
	# строкой испанского не ждёт. Здесь — что каталог на месте и не отстал больше чем наполовину;
	# сколько строк ждут перевода, видно в сообщении.
	_bad = PackedStringArray()
	var en_count: int = en.get_message_count() if en != null else 0
	if en != null:
		for key in en.get_message_list():
			if _message(es, key) == "":
				_bad.append(key.replace(CTX, " / "))
	ok("испанский каталог на месте: переведено %d из %d строк, ждут перевода %d" % [en_count - _bad.size(), en_count,
			_bad.size()], en != null and _bad.size() * 2 <= en_count, " | ".join(_bad.slice(0, 6)))
	var names: RegEx = RegEx.create_from_string(PLACEHOLDER)
	_bad = PackedStringArray()
	for text in es.get_translated_message_list():
		if has_cyrillic(names.sub(String(text), "", true)):
			_bad.append(String(text))
	ok("в испанских строках нет кириллицы, кроме имён подстановок", _bad.is_empty(), " | ".join(_bad.slice(0, 6)))


## Заметки о предметах по-испански: перевод есть, без кириллицы и точки в конце, не длиннее,
## чем позволено русским (ItemNotes.ABOUT_MAX, SOURCE_MAX, HOWTO_MAX): строка «Имя — текст»
## встаёт в оповещение телефона, «как добыть» — под вход рецепта.
func _notes() -> void:
	_bad = PackedStringArray()
	var count: int = 0
	for id in ItemNotes.ABOUT:
		count += 1
		_note_fits("что это", int(id), ItemNotes.about(int(id)), String(ItemNotes.ABOUT[id]), ItemNotes.ABOUT_MAX)
	for id in ItemNotes.SOURCE:
		count += 1
		_note_fits("где взять", int(id), ItemNotes.source(int(id)), String(ItemNotes.SOURCE[id]), ItemNotes.SOURCE_MAX)
	for id in ItemNotes.VEINS:
		count += 1
		_note_fits("жила", int(id), ItemNotes.how_to_get(int(id)), String(ItemNotes.VEINS[id]), ItemNotes.SOURCE_MAX)
	for id in ItemNotes.HOWTO:
		var steps: PackedStringArray = ItemNotes.howto(int(id))
		for k in steps.size():
			count += 1
			_note_fits("шаг %d" % (k + 1), int(id), steps[k], String(ItemNotes.HOWTO[id][k]), ItemNotes.HOWTO_MAX)
	for r in DB.recipes:
		for k in r["in"].keys():
			var how: String = ItemNotes.how_to_get(int(k))
			var line: String = "как добыть «%s» (%d): %s" % [DB.item_name(int(k)), how.length(), how]
			if how.length() > ItemNotes.SOURCE_MAX and not _bad.has(line):
				_bad.append(line)
	ok("заметки о предметах по-испански (%d) — не длиннее русских пределов: «что это» %d, «где взять» и «как добыть» %d, шаг %d знаков" % [
			count, ItemNotes.ABOUT_MAX, ItemNotes.SOURCE_MAX, ItemNotes.HOWTO_MAX], _bad.is_empty() and count > 300,
			"%d: %s" % [_bad.size(), " | ".join(_bad.slice(0, 6))])


func _note_fits(what: String, id: int, shown: String, source: String, limit: int) -> void:
	# Новая заметка, ещё не переведённая, идёт по-русски — в русских пределах (ADR-013, § 3.6).
	var es: Translation = TranslationServer.get_translation_object(ES)
	if es != null and String(es.get_message(source)) == "":
		return
	if shown == "" or shown == source or has_cyrillic(shown) or shown.length() > limit or shown.ends_with("."):
		_bad.append("%s «%s» (%d): %s" % [what, DB.item_name(id), shown.length(), shown])


## Телефон: слова клавиатуры в испанских строках, глагол действия, дуга ядра.
func _touch(actions: PackedStringArray) -> void:
	var es: Translation = TranslationServer.get_translation_object(ES)
	if es == null:
		return
	var touch0: bool = UI.touch_on
	UI.touch_on = true
	_bad = PackedStringArray()
	var swapped: int = 0
	for key in es.get_message_list():
		var text: String = _message(es, key)
		var msgid: String = key.get_slice(CTX, key.get_slice_count(CTX) - 1)
		for pair in HUD.TOUCH_NOTE_WORDS + HUD.TOUCH_HINT_WORDS:
			if not msgid.contains(String(pair[0])):
				continue
			swapped += 1
			var from: String = tr(String(pair[0]))
			if not text.contains(from):
				_bad.append("«%s» → «%s»" % [msgid, text])
			elif HUD.TOUCH_NOTE_WORDS.has(pair) and not has_cyrillic(text):
				var shown: String = HUD.device_words(text)
				if shown.contains(from) or (String(pair[1]) != "" and not shown.contains(tr(String(pair[1])))):
					_bad.append("«%s» → «%s»" % [text, shown])
	UI.touch_on = touch0
	ok("слова клавиатуры в испанских строках (%d) телефон меняет кнопками, как в русских" % swapped,
			_bad.is_empty() and swapped >= 20, " | ".join(_bad.slice(0, 4)))
	_bad = PackedStringArray()
	for line in actions:
		if not hud._touch_has_action(tr(line)):
			_bad.append("%s → %s" % [line, tr(line)])
	ok("короткие строки телефона с глаголом действия (%d) — с испанским глаголом" % actions.size(),
			actions.size() >= 5 and _bad.is_empty(), " | ".join(_bad.slice(0, 4)))
	var arc: String = Game.core_arc_hint()
	ok("подсказку дуги ядра плашка узнаёт по испанскому слову: «%s»" % arc,
			arc != "" and arc.contains(tr(HUD.CORE_ARC_MARK)) and not has_cyrillic(arc), arc)

## Перевод по ключу из списка каталога (у строки с контекстом ключ — «контекст␄строка»).
func _message(catalog: Translation, key: String) -> String:
	if key.contains(CTX):
		return String(catalog.get_message(key.get_slice(CTX, 1), key.get_slice(CTX, 0)))
	return String(catalog.get_message(key))

