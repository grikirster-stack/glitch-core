extends ScenarioBase
## Язык игры, этап Л4 (docs/adr/0013-localization.md): переводы, кроме английского, — испанский
## (Л4а), португальский (Бразилия, Л4б), индонезийский (Л4в), турецкий (Л4г). Английский
## проверяют свои сценарии Л1–Л3. У каждого языка из LANGS:
##  * он в списке языков и называет себя сам («Español», «Bahasa Indonesia»); пока перевод не
##    вычитал человек, он не помечен готовым и телефону с этим языком сам не включается;
##  * каталог на месте: переведено больше половины строк английского каталога (перевод догоняет
##    код, ADR-013 § 3.6 — новая строка сначала выходит по-русски), и в переводах нет кириллицы,
##    кроме имён подстановок вроде {имя}, и чужих кавычек: у каждого языка свои, как у Tr.quote
##    (i18n/glossary.md) — по-испански «…», по-португальски, индонезийски и турецки “…”;
##  * заметки о предметах — в тех же пределах длины, что русские (шапка item_notes.gd):
##    «что это», «где взять», жилы, шаги «как пользоваться» и «как добыть» под входом рецепта;
##  * длинное встаёт на своё место, как английское в сценариях Л1–Л3: название вещи в клетке
##    образца пульта — не больше ClockworkPanel.PICK_LABEL_LINES строк в трёх раскладках;
##    «Брошено: … ×64» и «За дверь: … ×64» — в строку рюкзака на телефоне стоя; глава дневника
##    на сорока сидах — от 120 до 420 знаков (влезает в журнал);
##  * «Назад», слово по числу (по правилу языка: по-португальски 0 и 1 — одна форма,
##    по-индонезийски форма одна на все числа), дробь с запятой, кавычки языка вокруг имени,
##    строка с подстановками по именам;
##  * регистр букв — по правилам языка (Tr.upper, Tr.lower, Tr.cap): по-турецки «i» — «İ»,
##    «ı» — «I», и название вещи посреди строки игры («ışık zinciri» в подсказке опоры) строчными
##    без чужой «i»;
##  * клички, позывные и фамилии в каждом списке не повторяются, строка журнала «Кто есть кто»
##    с самой широкой кличкой, позывным и ролью влезает;
##  * слова клавиатуры телефон меняет так же, как в русских строках: каждая пара замен, левая
##    часть которой есть в русской строке, есть и в переводе, а после замены её там уже нет;
##  * короткие строки телефона с глаголом действия — с глаголом языка (по нему плашка отличает
##    «что нажать» от описания), подсказку дуги ядра плашка узнаёт по слову языка;
##  * снова по-русски — строки прежние.

const FORMS: Array = ["рейс", "рейса", "рейсов"]
## Числа для слова по числу — и что должно выйти на каждом языке.
const COUNTS: Array = [1, 0, 2, 5, 21, 101]
const PLACEHOLDER: String = "\\{[^{}]*\\}"
## Ключ строки с контекстом в списке каталога: «контекст␄строка».
const CTX: String = "\u0004"
## Языки этапа Л4 и чего от каждого ждём: как называет себя, «Назад», слово по числу для COUNTS,
## «Murgrad» в кавычках языка, две клички и как их сложит строка «{a} и {b}».
const LANGS: Dictionary = {
	"es": {"name": "Español", "back": "Atrás", "forms": ["viaje", "viajes", "viajes", "viajes", "viajes", "viajes"],
			"quoted": "«Murgrad»", "pair": ["Canelo", "Menta", "Canelo y Menta"]},
	"pt": {"name": "Português (Brasil)", "back": "Voltar",
			"forms": ["viagem", "viagem", "viagens", "viagens", "viagens", "viagens"],
			"quoted": "“Murgrad”", "pair": ["Canela", "Hortelã", "Canela e Hortelã"]},
	"id": {"name": "Bahasa Indonesia", "back": "Kembali",
			"forms": ["perjalanan", "perjalanan", "perjalanan", "perjalanan", "perjalanan", "perjalanan"],
			"quoted": "“Murgrad”", "pair": ["Oren", "Mint", "Oren dan Mint"]},
	"tr": {"name": "Türkçe", "back": "Geri", "forms": ["sefer", "sefer", "sefer", "sefer", "sefer", "sefer"],
			"quoted": "“Murgrad”", "pair": ["Sarman", "Nane", "Sarman ve Nane"]},
}
## Регистр букв: слово с обеими «i» и что из него делают Tr.upper, Tr.lower и Tr.cap — у
## языков Tr.DOTTED_I (турецкий) и у остальных.
const CASE_WORD: String = "istek ışık"
const CASE_DOTTED: Array = ["İSTEK IŞIK", "istek ışık", "İstek ışık"]
const CASE_PLAIN: Array = ["ISTEK IŞIK", "istek işik", "Istek ışık"]

## Строка «Кто есть кто» в журнале (как в i18n_lore): кличка с позывным, промежуток, роль.
const ROW_NAME_W: float = 174.0
const ROW_W: float = 260.0
const ROW_GAP: float = 8.0
## Строка рюкзака на телефоне стоя (InvOps.drop_text, как в i18n_items): окно 520 px без полей.
const FEEDBACK_W: float = 488.0
## Главы дневника: на скольких сидах и в каких пределах длины (как в i18n_lore и lore_test).
const LENGTH_SEEDS: int = 40
const MIN_CHAPTER_LEN: int = 120
const MAX_CHAPTER_LEN: int = 420

var hud: HUD = null
var _bad: PackedStringArray = PackedStringArray()
## Язык, который сейчас проверяем, и его имя для сообщений.
var _lang: String = ""
var _name: String = ""


func run() -> void:
	hud = UI.hud
	ok("есть HUD", hud != null)
	if hud == null:
		finish()
		return
	var actions: PackedStringArray = _action_lines()
	for code in LANGS:
		_lang = String(code)
		_name = String(LANGS[code]["name"])
		_listed()
		Tr.set_language(_lang, false)
		_basics()
		_names()
		_catalog()
		_notes()
		_fit()
		_touch(actions)
		Tr.set_language(Tr.SOURCE, false)
	ok("снова по-русски — строки прежние", Tr.language() == Tr.SOURCE and tr("Назад") == "Назад"
			and Tr.n(5, FORMS) == "рейсов" and Tr.decimal("1.5") == "1,5" and Tr.upper("ёлка") == "ЁЛКА"
			and Tr.lower("ЁЛКА") == "ёлка" and Tr.cap("ёлка") == "Ёлка", tr("Назад"))
	finish()


func _listed() -> void:
	ok("%s — в списке языков и называет себя сам" % _name, Tr.languages().has(_lang) and Tr.name_of(_lang) == _name,
			str(Tr.languages()))
	ok("%s: телефону с этим языком — он, только когда перевод помечен готовым; до того — как всем" % _name,
			Tr.default_for(_lang) == (_lang if Tr.ready(_lang) else Tr.default_for("de")), Tr.default_for(_lang))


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
	var want: Dictionary = LANGS[_lang]
	ok("язык переключён: %s" % _name, Tr.language() == _lang and TranslationServer.get_locale() == _lang, Tr.language())
	ok("%s: «Назад» — «%s»" % [_name, want["back"]], tr("Назад") == String(want["back"]) and Tr.s("Назад") == String(want["back"]),
			tr("Назад"))
	var words: Array = []
	for n in COUNTS:
		words.append(Tr.n(n, FORMS))
	ok("%s: слово по числу — по правилу языка (1, 0, 2, 5, 21, 101 — %s)" % [_name, str(want["forms"])],
			words == want["forms"], str(words))
	ok("%s: дробь — с запятой, имя — в кавычках языка" % _name,
			Tr.decimal("1.5") == "1,5" and Tr.quote("Murgrad") == String(want["quoted"]),
			"%s / %s" % [Tr.decimal("1.5"), Tr.quote("Murgrad")])
	var pair: Array = want["pair"]
	var said: String = Tr.f("{a} и {b}", {"a": pair[0], "b": pair[1]})
	ok("%s: строка с подстановками по именам переведена и собрана" % _name, said == String(pair[2]), said)
	_case()


## Регистр букв по правилам языка: Tr.upper, Tr.lower, Tr.cap — и название вещи в подсказке
## опоры канатки (Cableway.cargo_brief) строчными так же, как Tr.lower.
func _case() -> void:
	var dotted: bool = Tr.DOTTED_I.has(_lang)
	var want: Array = CASE_DOTTED if dotted else CASE_PLAIN
	var got: Array = [Tr.upper(CASE_WORD), Tr.lower(Tr.upper(CASE_WORD)), Tr.cap(CASE_WORD)]
	ok("%s: регистр букв по правилам языка — %s" % [_name, " / ".join(want)], got == want, " / ".join(got))
	var item: String = Tr.s(DB.item_name(IDs.I.GARLAND))
	var hint: String = Pylon.hint_cargo(Cableway.cargo_brief({"cargo": [[IDs.I.GARLAND, 3, -1]]}))
	ok("%s: название вещи посреди строки — строчными по правилам языка: «%s»" % [_name, hint],
			hint.contains(Tr.lower(item) + " ×3") and not has_cyrillic(hint)
			and (not dotted or not (hint.contains("i̇") or hint.contains("işık"))), hint)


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
	ok("%s: клички, позывные и фамилии в каждом списке не повторяются" % _name, _bad.is_empty(), " | ".join(_bad))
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
	ok("%s: строка журнала влезает: «%s» — %d точек из %d, с ролью «%s» — %d из %d" % [_name, widest,
			roundi(name_w), roundi(ROW_NAME_W), role, roundi(name_w + ROW_GAP + role_w), roundi(ROW_W)],
			name_w <= ROW_NAME_W and name_w + ROW_GAP + role_w <= ROW_W)


## Каталог на месте и без кириллицы в переводах (кроме имён подстановок).
func _catalog() -> void:
	var catalog: Translation = TranslationServer.get_translation_object(_lang)
	var en: Translation = TranslationServer.get_translation_object("en")
	ok("%s: каталог загружен" % _name, catalog != null and catalog.locale == _lang)
	if catalog == null:
		return
	# Перевод догоняет код (ADR-013, § 3.6): новая строка сначала выходит по-русски, и PR со
	# строкой перевода не ждёт. Здесь — что каталог на месте и не отстал больше чем наполовину;
	# сколько строк ждут перевода, видно в сообщении.
	_bad = PackedStringArray()
	var en_count: int = en.get_message_count() if en != null else 0
	if en != null:
		for key in en.get_message_list():
			if _message(catalog, key) == "":
				_bad.append(key.replace(CTX, " / "))
	ok("%s: каталог на месте — переведено %d из %d строк, ждут перевода %d" % [_name, en_count - _bad.size(), en_count,
			_bad.size()], en != null and _bad.size() * 2 <= en_count, " | ".join(_bad.slice(0, 6)))
	var names: RegEx = RegEx.create_from_string(PLACEHOLDER)
	_bad = PackedStringArray()
	for text in catalog.get_translated_message_list():
		if has_cyrillic(names.sub(String(text), "", true)):
			_bad.append(String(text))
	ok("%s: в переводах нет кириллицы, кроме имён подстановок" % _name, _bad.is_empty(), " | ".join(_bad.slice(0, 6)))
	# Кавычки — языка (i18n/glossary.md), те же, что ставит Tr.quote: по-испански ёлочки,
	# по-португальски, по-индонезийски и по-турецки — лапки. Чужие в переводе — недосмотр.
	var own: String = Tr.quote("")
	var foreign: String = "“" if own.begins_with("«") else "«"
	_bad = PackedStringArray()
	for text in catalog.get_translated_message_list():
		if String(text).contains(foreign):
			_bad.append(String(text))
	ok("%s: кавычки языка — %s, без «%s»" % [_name, own, foreign], _bad.is_empty(), " | ".join(_bad.slice(0, 6)))


## Заметки о предметах: перевод без кириллицы и точки в конце, не длиннее, чем позволено русским
## (ItemNotes.ABOUT_MAX, SOURCE_MAX, HOWTO_MAX): строка «Имя — текст» встаёт в оповещение
## телефона, «как добыть» — под вход рецепта.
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
	ok("%s: заметки о предметах (%d) — не длиннее русских пределов: «что это» %d, «где взять» и «как добыть» %d, шаг %d знаков" % [
			_name, count, ItemNotes.ABOUT_MAX, ItemNotes.SOURCE_MAX, ItemNotes.HOWTO_MAX], _bad.is_empty() and count > 300,
			"%d: %s" % [_bad.size(), " | ".join(_bad.slice(0, 6))])


## Длинные переводы — на своих местах: название в клетке образца, строка «брошено» и глава.
func _fit() -> void:
	var font: Font = ThemeDB.fallback_font
	var small: int = int(UI.FONT["small"])
	var widths: Array = []
	for lay in [[ClockworkPanel.MIN_DESK, false], [ClockworkPanel.MIN_WIDE, false], [ClockworkPanel.MIN_TALL, true]]:
		var cell: Rect2 = ClockworkPanel.pick_layout(Rect2(Vector2.ZERO, lay[0]), bool(lay[1]), [{"name": "pick:any"}])["pick:any"]
		widths.append(cell.size.x - 6.0)
	var tall: PackedStringArray = PackedStringArray()
	var count: int = 0
	var widest: Array = [0.0, ""]
	for id in DB.item_defs:
		var item: int = int(id)
		if item == IDs.I.NONE or DB.item_legacy(item) or (item >= IDs.I.CUSTOM_0 and item < IDs.I.CUSTOM_0 + DB.CUSTOM_SLOTS):
			continue
		for door in [false, true]:
			var said: String = InvOps.drop_text(item, 64, bool(door))
			var w: float = font.get_string_size(said, HORIZONTAL_ALIGNMENT_LEFT, -1, small).x
			if w > float(widest[0]):
				widest = [w, said]
		if not ClockworkConsole.can_want(item):
			continue
		count += 1
		var label: String = Tr.lower(Tr.s(DB.item_name(item)))
		for width in widths:
			var lines: int = text_lines(font, label, float(width), small)
			if lines > ClockworkPanel.PICK_LABEL_LINES:
				tall.append("«%s» — строк %d при ширине %d" % [label, lines, roundi(float(width))])
	ok("%s: название каждой вещи (%d) встаёт в клетку образца пульта — не больше %d строк в трёх раскладках" % [_name, count,
			ClockworkPanel.PICK_LABEL_LINES], tall.is_empty() and count > 100, " | ".join(tall.slice(0, 6)))
	ok("%s: «Брошено: … ×64» и «За дверь: … ×64» с любым названием входят в строку рюкзака на телефоне стоя" % _name,
			float(widest[0]) <= FEEDBACK_W, "%.0f из %.0f px: «%s»" % [float(widest[0]), FEEDBACK_W, widest[1]])
	var quiet0: bool = Lore.quiet
	Lore.quiet = true
	var short_n: int = 100000
	var long_n: int = 0
	var bad_seed: int = -1
	for k in LENGTH_SEEDS:
		Lore.generate(1000 + k * 7919)
		for i in Lore.chapter_count():
			var n: int = Lore.chapter(i).length()
			short_n = mini(short_n, n)
			long_n = maxi(long_n, n)
			if (n < MIN_CHAPTER_LEN or n > MAX_CHAPTER_LEN) and bad_seed < 0:
				bad_seed = 1000 + k * 7919
	Lore.generate(World.world_seed)
	Lore.quiet = quiet0
	ok("%s: глава дневника от %d до %d знаков на %d сидах (в журнал влезает %d)" % [_name, short_n, long_n, LENGTH_SEEDS,
			MAX_CHAPTER_LEN], bad_seed < 0, "" if bad_seed < 0 else "сид %d" % bad_seed)


func _note_fits(what: String, id: int, shown: String, source: String, limit: int) -> void:
	# Новая заметка, ещё не переведённая, идёт по-русски — в русских пределах (ADR-013, § 3.6).
	var catalog: Translation = TranslationServer.get_translation_object(_lang)
	if catalog != null and String(catalog.get_message(source)) == "":
		return
	if shown == "" or shown == source or has_cyrillic(shown) or shown.length() > limit or shown.ends_with("."):
		_bad.append("%s «%s» (%d): %s" % [what, DB.item_name(id), shown.length(), shown])


## Телефон: слова клавиатуры в переводе, глагол действия, дуга ядра.
func _touch(actions: PackedStringArray) -> void:
	var catalog: Translation = TranslationServer.get_translation_object(_lang)
	if catalog == null:
		return
	var touch0: bool = UI.touch_on
	UI.touch_on = true
	_bad = PackedStringArray()
	var swapped: int = 0
	for key in catalog.get_message_list():
		var text: String = _message(catalog, key)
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
	ok("%s: слова клавиатуры (%d) телефон меняет кнопками, как в русских строках" % [_name, swapped],
			_bad.is_empty() and swapped >= 20, " | ".join(_bad.slice(0, 4)))
	_bad = PackedStringArray()
	for line in actions:
		if not hud._touch_has_action(tr(line)):
			_bad.append("%s → %s" % [line, tr(line)])
	ok("%s: короткие строки телефона с глаголом действия (%d) — с глаголом языка" % [_name, actions.size()],
			actions.size() >= 5 and _bad.is_empty(), " | ".join(_bad.slice(0, 4)))
	var arc: String = Game.core_arc_hint()
	ok("%s: подсказку дуги ядра плашка узнаёт по слову языка: «%s»" % [_name, arc],
			arc != "" and HUD.is_core_arc_hint(arc) and not has_cyrillic(arc), arc)


## Перевод по ключу из списка каталога (у строки с контекстом ключ — «контекст␄строка»).
func _message(catalog: Translation, key: String) -> String:
	if key.contains(CTX):
		return String(catalog.get_message(key.get_slice(CTX, 1), key.get_slice(CTX, 0)))
	return String(catalog.get_message(key))
