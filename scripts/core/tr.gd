class_name Tr
extends RefCounted
## Перевод строк игры (docs/adr/0013-localization.md).
##
## Русский — исходный язык: строки лежат в коде как есть. Перевод — файл i18n/<язык>.po,
## ключом в нём служит сама русская строка. Нет перевода — игра показывает русскую.
##
##   Tr.s("Играть")                                   строка там, где нет узла (static func, RefCounted);
##                                                    в узле то же делает tr("Играть")
##   Tr.s("Назад", "кнопка")                          одинаковые строки с разным смыслом — по контексту
##   Tr.f("Схема «{title}»: встало {n}.", {...})      две подстановки и больше — с именами: переводчик
##                                                    переставит их сам
##   Tr.n(n, ["блок", "блока", "блоков"])             слово по числу — по правилам языка
##   Tr.cap(tr("удочка"))                             первая буква заглавная (не capitalize())
##   Tr.lower(tr("Удочка")), Tr.upper(…)              строчными и заглавными по правилам языка:
##                                                    не to_lower() и to_upper() (турецкое İ/ı)
##   p.tell(Tr.pack("Падение с высоты %d клеток", [h]))  строку с подстановкой покажет другой — сток
##                                                    (Game.notify), герой клиента: переводит
##                                                    получатель (Tr.shown), этап Л3б
##
## Надписи Label и Button движок переводит сам, если строка есть в каталоге. Каталог из кода
## собирает tools/i18n/extract.py; он же в CI следит, чтобы новые строки не шли мимо перевода.
##
## Языки перечислены в i18n/languages.json: код → {name — как язык называет себя сам, ready —
## перевод закончен, decimal — знак дроби в числах: «.» или «,», quotes — кавычки языка:
## открывающая и закрывающая}. Незаконченный язык можно выбрать в настройках, но сам он не
## включается.
## От автозагрузок класс не зависит: его зовёт Boot в _init и инструменты под --script.
##
## Запасной язык проекта — русский (project.godot, internationalization/locale/fallback):
## движок, не найдя перевода строки, ищет её в запасном языке. С запасным английским
## русский игрок увидел бы английскую игру; с русским — строка остаётся такой, как в коде.

## Исходный язык: его строки и есть ключи каталога.
const SOURCE: String = "ru"
## Кавычки исходного языка и языка, у которого в languages.json нет поля quotes.
const QUOTES_SOURCE: String = "«»"
const QUOTES_OTHER: String = "“”"
const SOURCE_NAME: String = "Русский"   # i18n: нет — язык называет себя сам
const DIR: String = "res://i18n/"
const LANGUAGES_FILE: String = "res://i18n/languages.json"
## Языки телефона, для которых исходный русский — свой: остальным при первом запуске
## предлагается готовый перевод.
const SOURCE_LOCALES: PackedStringArray = ["ru", "be", "kk", "uk"]
## Языки с двумя парами i: i — İ и ı — I (турецкий, азербайджанский). String.to_upper и
## to_lower их не знают: «istek» → «ISTEK», «Işık» → «işık» вместо «İSTEK» и «ışık». Регистр
## показанного текста меняют Tr.upper, Tr.lower и Tr.cap.
const DOTTED_I: PackedStringArray = ["tr", "az"]

## Языки, у которых есть перевод: код → {name, ready, decimal, quotes}. Сам каталог читается,
## когда язык понадобился (catalog).
static var _known: Dictionary = {}
static var _catalogs: Dictionary = {}   ## прочитанные каталоги: код → Translation
static var _booted: bool = false
static var _language: String = SOURCE


# ------------------------------------------------------------------ ЗАПУСК И ЯЗЫК

## Узнать, какие переводы есть, и включить язык игрока. Зовёт Boot раньше всех остальных
## автозагрузок. Проверки (--test, --scenario, инструменты под --script) всегда идут на исходном
## языке: они сверяют русские строки. Другой язык — флагом --lang=en.
static func boot() -> void:
	if _booted:
		return
	_booted = true
	var listed = _read_json(LANGUAGES_FILE)
	if listed is Dictionary:
		for code in listed:
			var info = listed[code]
			var path: String = DIR + String(code) + ".po"
			if not (info is Dictionary) or String(code) == SOURCE or not ResourceLoader.exists(path):
				continue
			_known[String(code)] = {"name": String(info.get("name", code)), "ready": bool(info.get("ready", false)),
					"decimal": String(info.get("decimal", ".")), "quotes": String(info.get("quotes", QUOTES_OTHER))}
	set_language(_start_language(), false)


## Каталог языка code; null — перевода нет. Читается один раз, когда язык понадобился: пять
## каталогов разом — секунда запуска, а играют на одном языке (по-русски — ни на одном из пяти).
static func catalog(code: String) -> Translation:
	if not _known.has(code):
		return null
	if not _catalogs.has(code):
		var po: Translation = load(DIR + code + ".po") as Translation
		if po != null:
			TranslationServer.add_translation(po)
		_catalogs[code] = po
	return _catalogs[code]


static func _start_language() -> String:
	for arg in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if arg.begins_with("--lang="):
			return arg.substr(7)
	# Проверки сверяют русские строки. Выделенный сервер тоже говорит на исходном языке: его
	# слова уходят игрокам с разными языками, и переводит их тот, кто показывает.
	if TestEnv.active() or DataMove.dedicated_server(OS.get_cmdline_user_args()):
		return SOURCE
	var saved: String = Profile.read_language()
	if saved != "":
		return saved
	# Профиль уже есть, а настройки языка в нём нет: человек играл по-русски — так и оставляем.
	if FileAccess.file_exists(Profile.default_path()):
		return SOURCE
	# Новый игрок: язык телефона. Выбор запоминаем сразу — со второго запуска профиль уже
	# есть, и без записи игра решила бы, что человек играл по-русски.
	var picked: String = default_for(OS.get_locale_language())
	Profile.write_language(picked)
	return picked


## Язык для нового игрока с языком телефона os_language: русский — своим, остальным —
## первый готовый перевод (английский), а пока готовых нет — русский.
static func default_for(os_language: String) -> String:
	if SOURCE_LOCALES.has(os_language):
		return SOURCE
	if bool(_known.get(os_language, {}).get("ready", false)):
		return os_language
	if bool(_known.get("en", {}).get("ready", false)):
		return "en"
	return SOURCE


## Языки, которые можно выбрать: исходный и те, у которых есть файл перевода.
static func languages() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray([SOURCE])
	for code in _known:
		out.append(String(code))
	return out


static func language() -> String:
	return _language


## Как язык называет себя сам: «Русский», «English».
static func name_of(code: String) -> String:
	return SOURCE_NAME if code == SOURCE else String(_known.get(code, {}).get("name", code))


## Перевод языка закончен (исходный — всегда).
static func ready(code: String) -> bool:
	return code == SOURCE or bool(_known.get(code, {}).get("ready", false))


## Включить язык code; незнакомый — исходный. save — запомнить в профиле.
static func set_language(code: String, save: bool = true) -> void:
	_language = code if catalog(code) != null else SOURCE
	TranslationServer.set_locale(_language)
	if save:
		Profile.write_language(_language)


## Следующий язык по кругу (кнопка «Язык» в настройках).
static func next_language() -> String:
	var list: PackedStringArray = languages()
	return list[(list.find(_language) + 1) % list.size()]


# ------------------------------------------------------------------ СТРОКИ

## Строка на языке игрока. context разводит одинаковые строки с разным смыслом.
static func s(text: String, context: String = "") -> String:
	return String(TranslationServer.translate(text, context))


## Строка с подстановками по именам: Tr.f("{who} нашёл {what}.", {"who": nick, "what": item}).
static func f(template: String, args: Dictionary, context: String = "") -> String:
	return String(TranslationServer.translate(template, context)).format(args)


## Слово по числу: Tr.n(3, ["блок", "блока", "блоков"]) → «блока». forms — три русские
## формы: для одного, для двух — четырёх, для пяти и больше. В переводе запись каталога —
## пара «блок» / «блоков», формы — по правилам языка.
static func n(count: int, forms) -> String:
	if _language != SOURCE:
		return String(TranslationServer.translate_plural(String(forms[0]), String(forms[2]), count))
	return n_source(count, forms)


## Слово по числу по правилам исходного языка на любом языке игрока — для ключей, которые
## пишутся в файлы и уходят по сети («Схема на 7 блоков» в тетради схем). Показ — Tr.n.
static func n_source(count: int, forms) -> String:
	var m100: int = absi(count) % 100
	var m10: int = absi(count) % 10
	if m10 == 1 and m100 != 11:
		return String(forms[0])
	if m10 >= 2 and m10 <= 4 and (m100 < 12 or m100 > 14):
		return String(forms[1])
	return String(forms[2])


## Заглавными по правилам языка игрока: «НОВЫЙ ЦВЕТ», по-турецки «istek» → «İSTEK».
static func upper(text: String) -> String:
	if DOTTED_I.has(_language):
		text = text.replace("i", "İ")
	return text.to_upper()


## Строчными по правилам языка игрока: название вещи посреди фразы. По-турецки «Işık» →
## «ışık», «İstek» → «istek».
static func lower(text: String) -> String:
	if DOTTED_I.has(_language):
		text = text.replace("I", "ı").replace("İ", "i")
	return text.to_lower()


## Первая буква — заглавная, остальное как есть: «удочка» → «Удочка», «fishing rod» →
## «Fishing rod». String.capitalize() делает заглавным каждое слово («Fishing Rod»).
static func cap(text: String) -> String:
	return upper(text.left(1)) + text.substr(1)


## Число с дробью так, как его пишут на языке игрока: «1,25» по-русски, «1.25» по-английски.
## text — число, записанное с точкой. Знак дроби языка — поле decimal в languages.json (нет
## поля — точка); у исходного языка — запятая.
static func decimal(text: String) -> String:
	var mark: String = "," if _language == SOURCE else String(_known.get(_language, {}).get("decimal", "."))
	return text.replace(".", mark)


## Имя в кавычках языка игрока: «Ветерок» по-русски, “Breeze” по-английски. Для того, что
## в каталоге не лежит: имена, названия миров и сохранений. В строке каталога кавычки ставит
## переводчик сам.
static func quote(text: String) -> String:
	var pair: String = QUOTES_SOURCE if _language == SOURCE else String(_known.get(_language, {}).get("quotes", QUOTES_OTHER))
	if pair.length() != 2:
		pair = QUOTES_OTHER
	return pair.left(1) + text + pair.right(1)


# ------------------------------------------------------------------ СТРОКА ДЛЯ ДРУГОГО (Л3б)

## Строку с подстановкой часто собирают не там, где её покажут: хост — для героя клиента,
## постройка — для стока Game.notify. Собранную целиком её нет в каталоге, и перевести её
## получателю нечем. Tr.pack кладёт в строку шаблон и подстановки как есть, а переводит их тот,
## кто показывает (shown): шаблон — по своему каталогу, подстановки — по их виду:
##   число                     — как есть;
##   строка                    — как есть: ник, название мира из файла;
##   Tr.word("уголь")          — слово каталога: его переведёт получатель;
##   Tr.word("Уголь", true)    — то же со строчной буквы: «ещё уголь», «ещё coal»;
##   Tr.word("корзина", false, true) — с заглавной: «Корзина: …», «Basket: …»;
##   Tr.after_dash("Чинит постройки…") — фраза каталога, которой продолжают другую: «Хлам — чинит…»;
##   Tr.quoted("Беседка")      — название в кавычках языка получателя: «Беседка», “Gazebo”;
##   Tr.plural(n, [3 формы])   — слово по числу на языке получателя;
##   Tr.pack(…)                — вложенная строка с подстановкой;
##   Tr.join([…])              — несколько таких через запятую: «+5 здоровья, −10 усталости».
## Подстановки — списком для %s и %d или словарём для {имени} (две и больше — с именами,
## как в Tr.f). Упакованная строка годится только для стока: Label её не покажет.
## Внутри — JSON за знаком PACKED: кодек сети его не замечает (строка как строка), а сеть
## по-прежнему несёт одну строку.
const PACKED: String = "\u0001"
const WORD: String = "\u0002"
const PLURAL: String = "\u0003"
const LOWER: String = "\u0004"
const CAPITAL: String = "\u0005"
const TAIL: String = "\u0007"
const QUOTED: String = "\u0008"
## Сколько вложенных строк разбирает shown: дальше — шаблон как есть (страховка от кривой записи).
## Самая глубокая строка игры — итог рассвета почты: строки через пробел (Tr.join) → «Ракета
## улетела: …» → заказы через запятую → «кому — что» → «Миру «…»» и «Бревно × 30» — шесть уровней.
const PACK_DEPTH: int = 8
## Знак записки Первой семёрки (Lore.note): за ним — чем её собрать заново. Собранную фразу
## каталог не переведёт, поэтому записку читает Lore.read — на языке того, кто смотрит.
const NOTE: String = "\u0006"
static var note_reader: Callable = Callable()   ## Lore.read: Tr сам о лоре не знает


static func pack(template: String, args = [], context: String = "") -> String:
	var body: Dictionary = {"t": template}
	if context != "":
		body["c"] = context
	if args is Dictionary:
		var named: Dictionary = {}
		for key in args:
			named[String(key)] = _pack_arg(args[key])
		body["k"] = named
	elif args is Array and not (args as Array).is_empty():
		var list: Array = []
		for a in args:
			list.append(_pack_arg(a))
		body["a"] = list
	return PACKED + JSON.stringify(body)


## Слово каталога для Tr.pack: «уголь» → переведёт получатель; lower — со строчной буквы
## (название вещи посреди фразы), capital — с заглавной (Tr.cap: «Корзина: место свободно»).
static func word(text: String, lower: bool = false, capital: bool = false) -> String:
	return WORD + (LOWER if lower else (CAPITAL if capital else "")) + text


## Фраза каталога после тире для Tr.pack: переведёт получатель, и первую букву строчной сделает он же (tail).
static func after_dash(text: String) -> String:
	return WORD + TAIL + text


## Название для Tr.pack в кавычках: и слово каталога, и сами кавычки — на языке получателя (quote).
static func quoted(text: String) -> String:
	return WORD + QUOTED + text


## Продолжение фразы после тире — со строчной, но «E — открыть» остаётся клавишей. Слово в одну букву — не клавиша:
## «В полёте…», «С серой…», а по-английски «A soft metal…».
static func tail(text: String) -> String:
	var second: String = text.substr(1, 1)
	return text if text.begins_with("E ") or second != lower(second) else lower(text.left(1)) + text.substr(1)


## Несколько подстановок одной строкой через sep — каждую переведёт получатель.
static func join(items: Array, sep: String = ", ") -> String:
	var list: Array = []
	for a in items:
		list.append(_pack_arg(a))
	return PACKED + JSON.stringify({"j": list, "s": sep})


## Слово по числу для Tr.pack: формы — три русские, как у Tr.n; выберет их получатель.
static func plural(count: int, forms) -> String:
	return PLURAL + JSON.stringify([count, [String(forms[0]), String(forms[1]), String(forms[2])]])


## Упакована ли строка (Tr.pack, word, plural).
static func packed(text: String) -> bool:
	return text.begins_with(PACKED) or text.begins_with(WORD) or text.begins_with(PLURAL)


## Подстановка для Tr.pack и Tr.join, которую надо перевести, когда в ней то ключ каталога, то
## упакованная строка (ответ постройки, реплика жителя): ключ — словом (Tr.word), упакованная —
## как есть. Простая строка в подстановке остаётся как есть (ник), поэтому ключ без этой обёртки
## получатель не переведёт. Ник и другой текст игрока сюда не передают.
static func part(text: String) -> String:
	return text if text == "" or packed(text) else word(text)


## Строка на языке игрока: упакованную (Tr.pack) — разобрать, остальное — перевести целиком.
## Так её показывает сток Game.notify.
static func shown(text: String) -> String:
	return _shown(text, 0)


static func _shown(text: String, depth: int) -> String:
	if text == "":
		return ""
	if text.begins_with(PACKED):
		var body = _json(text.substr(PACKED.length()))
		return _unpack(body, depth) if body is Dictionary else text.substr(PACKED.length())
	if text.begins_with(WORD):
		var rest: String = text.substr(WORD.length())
		if rest.begins_with(LOWER):
			return lower(s(rest.substr(LOWER.length())))
		if rest.begins_with(CAPITAL):
			return cap(s(rest.substr(CAPITAL.length())))
		if rest.begins_with(TAIL):
			return tail(s(rest.substr(TAIL.length())))
		if rest.begins_with(QUOTED):
			return quote(s(rest.substr(QUOTED.length())))
		return s(rest)
	if text.begins_with(PLURAL):
		var row = _json(text.substr(PLURAL.length()))
		if row is Array and (row as Array).size() == 2 and row[1] is Array and (row[1] as Array).size() == 3:
			return n(int(row[0]), row[1])
		return ""
	return s(text)


static func _pack_arg(a):
	if a is int:
		return ["i", a]
	if a is float:
		return ["f", a]
	var text: String = str(a)
	if text.begins_with(PACKED):
		var body = _json(text.substr(PACKED.length()))
		return ["p", body] if body is Dictionary else ["s", text.substr(PACKED.length())]
	if text.begins_with(WORD):
		var rest: String = text.substr(WORD.length())
		if rest.begins_with(LOWER):
			return ["l", rest.substr(LOWER.length())]
		if rest.begins_with(CAPITAL):
			return ["u", rest.substr(CAPITAL.length())]
		if rest.begins_with(TAIL):
			return ["d", rest.substr(TAIL.length())]
		if rest.begins_with(QUOTED):
			return ["q", rest.substr(QUOTED.length())]
		return ["w", rest]
	if text.begins_with(PLURAL):
		var row = _json(text.substr(PLURAL.length()))
		return ["n", row[0], row[1]] if row is Array and (row as Array).size() == 2 else ["s", ""]
	return ["s", text]


static func _unpack(body: Dictionary, depth: int) -> String:
	var joined = body.get("j", null)
	if joined is Array:
		var parts: PackedStringArray = PackedStringArray()
		if depth < PACK_DEPTH:
			for a in joined:
				parts.append(str(_unpack_arg(a, depth + 1)))
		return str(body.get("s", ", ")).join(parts)
	var template: String = str(body.get("t", ""))
	if template == "":
		return ""
	var mine: String = s(template, str(body.get("c", "")))
	if depth >= PACK_DEPTH:
		return mine
	var named = body.get("k", null)
	if named is Dictionary:
		var values: Dictionary = {}
		for key in named:
			values[String(key)] = _unpack_arg(named[key], depth)
		return mine.format(values)
	var list = body.get("a", null)
	if not (list is Array) or (list as Array).is_empty():
		return mine
	var values_list: Array = []
	for a in list:
		values_list.append(_unpack_arg(a, depth))
	# Подстановок столько, сколько мест в переводе (проверка каталога это и стережёт); не
	# сошлось — русский шаблон, а не ошибка формата посреди игры.
	for candidate in [mine, template]:
		if _slots(String(candidate)) == values_list.size():
			return String(candidate) % values_list
	return mine


static func _unpack_arg(a, depth: int):
	if not (a is Array) or (a as Array).size() < 2:
		return ""
	match str(a[0]):
		"i":
			return int(a[1])
		"f":
			return float(a[1])
		"w":
			return s(str(a[1]))
		"l":
			return lower(s(str(a[1])))
		"u":
			return cap(s(str(a[1])))
		"d":
			return tail(s(str(a[1])))
		"q":
			return quote(s(str(a[1])))
		"n":
			if (a as Array).size() >= 3 and a[2] is Array and (a[2] as Array).size() == 3:
				return n(int(a[1]), a[2])
			return ""
		"p":
			return _unpack(a[1], depth + 1) if a[1] is Dictionary else ""
	var text: String = str(a[1])
	return note_reader.call(text) if text.contains(NOTE) and note_reader.is_valid() else text


## Разобрать JSON упакованной строки; кривая запись — null, без ошибки в журнале движка
## (JSON.parse_string о ней кричит, а строку мог испортить кто угодно).
static func _json(text: String):
	var parser: JSON = JSON.new()
	return parser.data if parser.parse(text) == OK else null


## Сколько мест для подстановки в строке формата: %s, %d, %5.1f…; «%%» — не место.
static func _slots(template: String) -> int:
	var count: int = 0
	for m in _SLOT.search_all(template):
		if m.get_string() != "%%":
			count += 1
	return count


static var _SLOT: RegEx = RegEx.create_from_string("%(%|[-+ 0#]*[0-9*]*(\\.[0-9*]+)?[scdoxXfv])")


static func _read_json(path: String):
	if not FileAccess.file_exists(path):
		return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))
