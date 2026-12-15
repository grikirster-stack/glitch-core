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
##
## Надписи Label и Button движок переводит сам, если строка есть в каталоге. Каталог из кода
## собирает tools/i18n/extract.py; он же в CI следит, чтобы новые строки не шли мимо перевода.
##
## Языки перечислены в i18n/languages.json: код → {name — как язык называет себя сам, ready —
## перевод закончен, decimal — знак дроби в числах: «.» или «,»}. Незаконченный язык можно
## выбрать в настройках, но сам он не включается.
## От автозагрузок класс не зависит: его зовёт Boot в _init и инструменты под --script.
##
## Запасной язык проекта — русский (project.godot, internationalization/locale/fallback):
## движок, не найдя перевода строки, ищет её в запасном языке. С запасным английским
## русский игрок увидел бы английскую игру; с русским — строка остаётся такой, как в коде.

## Исходный язык: его строки и есть ключи каталога.
const SOURCE: String = "ru"
const SOURCE_NAME: String = "Русский"   # i18n: нет — язык называет себя сам
const DIR: String = "res://i18n/"
const LANGUAGES_FILE: String = "res://i18n/languages.json"
## Языки телефона, для которых исходный русский — свой: остальным при первом запуске
## предлагается готовый перевод.
const SOURCE_LOCALES: PackedStringArray = ["ru", "be", "kk", "uk"]

## Переводы, найденные при запуске: код → {name, ready}.
static var _known: Dictionary = {}
static var _booted: bool = false
static var _language: String = SOURCE


# ------------------------------------------------------------------ ЗАПУСК И ЯЗЫК

## Прочитать переводы и включить язык игрока. Зовёт Boot раньше всех остальных автозагрузок.
## Проверки (--test, --scenario, инструменты под --script) всегда идут на исходном языке:
## они сверяют русские строки. Другой язык — флагом --lang=en.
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
			var po = load(path)
			if po is Translation:
				TranslationServer.add_translation(po)
				_known[String(code)] = {"name": String(info.get("name", code)), "ready": bool(info.get("ready", false)),
						"decimal": String(info.get("decimal", "."))}
	set_language(_start_language(), false)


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
	_language = code if code == SOURCE or _known.has(code) else SOURCE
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


## Первая буква — заглавная, остальное как есть: «удочка» → «Удочка», «fishing rod» →
## «Fishing rod». String.capitalize() делает заглавным каждое слово («Fishing Rod»).
static func cap(text: String) -> String:
	return text.left(1).to_upper() + text.substr(1)


## Число с дробью так, как его пишут на языке игрока: «1,25» по-русски, «1.25» по-английски.
## text — число, записанное с точкой. Знак дроби языка — поле decimal в languages.json (нет
## поля — точка); у исходного языка — запятая.
static func decimal(text: String) -> String:
	var mark: String = "," if _language == SOURCE else String(_known.get(_language, {}).get("decimal", "."))
	return text.replace(".", mark)


static func _read_json(path: String):
	if not FileAccess.file_exists(path):
		return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))
