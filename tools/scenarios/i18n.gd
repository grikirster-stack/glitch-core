extends ScenarioBase
## Язык игры, этап Л0 (docs/adr/0013-localization.md): каркас перевода и английское меню.
##  * проверки идут на исходном языке — русском; языков не меньше двух, у английского есть
##    файл перевода и своё имя;
##  * по-русски строка выходит такой, как в коде, слово по числу — по русским правилам;
##  * по-английски строка, у которой есть перевод, выходит переведённой (ровно как в каталоге),
##    строка без перевода остаётся русской — а не пустой и не английской «наугад»;
##  * слово по числу на другом языке — по его правилам; подстановки по именам работают на
##    обоих языках;
##  * уведомление переводит строку, отданную целиком; строку с подстановкой не трогает;
##  * надпись кнопки переводится сама, надпись с выключенным переводом (ник игрока) — нет;
##  * то, что служит ключом, не переводится: имя схемы ателье в файле мира, название
##    сохранения мастерской; рядом — их имена для игрока, на его языке;
##  * новому игроку язык подбирается по языку телефона, незаконченный перевод сам не
##    включается; выбор лежит в профиле и не стирает соседние поля;
##  * английский каталог — в американском написании, как велит глоссарий (neighbor, color, gray);
##    вариант скафандра «без аксессуара» назван не словом чата «Нет»;
##  * незнакомый язык — исходный; в конце язык снова русский.

const TMP: String = "user://i18n_scn.cfg"
## Строка, у которой перевод есть (кнопка «Назад» меню), и строка, которой в каталоге нет.
const KNOWN: String = "Назад"
const UNKNOWN: String = "Эту строку никто не переводил — проверка сценария."
const FORMS: Array = ["блок", "блока", "блоков"]

var _notes: Array = []


func run() -> void:
	var path: String = TestEnv.file(TMP)
	DirAccess.remove_absolute(path)
	_source()
	_english()
	_keys_stay()
	_profile(path)
	Tr.set_language(Tr.SOURCE, false)
	ok("в конце язык снова исходный", Tr.language() == Tr.SOURCE and Tr.s(KNOWN) == KNOWN)
	DirAccess.remove_absolute(path)
	finish()


# ------------------------------------------------------------------ ИСХОДНЫЙ ЯЗЫК

func _source() -> void:
	ok("проверки идут на исходном языке — русском", Tr.language() == Tr.SOURCE and Tr.SOURCE == "ru", Tr.language())
	var list: PackedStringArray = Tr.languages()
	ok("языков не меньше двух: русский первым, английский есть и называет себя сам",
			list.size() >= 2 and list[0] == Tr.SOURCE and list.has("en") and Tr.name_of("en") == "English"
			and Tr.name_of(Tr.SOURCE) == "Русский" and Tr.ready(Tr.SOURCE), str(list))
	ok("по-русски строка выходит такой, как в коде", Tr.s(KNOWN) == KNOWN and tr(KNOWN) == KNOWN and Tr.s(UNKNOWN) == UNKNOWN)
	var words: Array = []
	for n in [1, 2, 4, 5, 11, 12, 14, 21, 22, 25, 101, 111, 0]:
		words.append(Tr.n(n, FORMS))
	ok("слово по числу — по русским правилам", words == ["блок", "блока", "блока", "блоков", "блоков", "блоков",
			"блоков", "блок", "блока", "блоков", "блок", "блоков", "блоков"], str(words))
	ok("сказочник склоняет так же (Lore._plural)", Lore._plural(3, PackedStringArray(["час", "часа", "часов"])) == "часа"
			and Lore._plural(11, PackedStringArray(["час", "часа", "часов"])) == "часов")
	ok("подстановки по именам", Tr.f("{who} нашёл {what}.", {"who": "Пух", "what": "яйцо"}) == "Пух нашёл яйцо.")


# ------------------------------------------------------------------ ДРУГОЙ ЯЗЫК

func _english() -> void:
	Tr.set_language("en", false)
	ok("язык переключён на английский", Tr.language() == "en" and TranslationServer.get_locale() == "en")
	var en: Translation = TranslationServer.get_translation_object("en")
	var want: String = String(en.get_message(KNOWN)) if en != null else ""
	ok("строка с переводом выходит переведённой — ровно как в каталоге",
			want != "" and want != KNOWN and Tr.s(KNOWN) == want and tr(KNOWN) == want, "%s → %s" % [KNOWN, Tr.s(KNOWN)])
	ok("строка без перевода остаётся русской", Tr.s(UNKNOWN) == UNKNOWN and tr(UNKNOWN) == UNKNOWN, Tr.s(UNKNOWN))
	var one: String = Tr.n(1, FORMS)
	var many: String = Tr.n(5, FORMS)
	ok("слово по числу — по правилам языка: один и много",
			one != "" and many != "" and one != many and one != "блок" and Tr.n(2, FORMS) == many and Tr.n(21, FORMS) == many,
			"1 %s, 2 %s, 5 %s, 21 %s" % [one, Tr.n(2, FORMS), many, Tr.n(21, FORMS)])
	ok("подстановки по именам работают и здесь", Tr.f("{who} нашёл {what}.", {"who": "Пух", "what": "яйцо"}) == "Пух нашёл яйцо.")
	# Уведомление: строка целиком — переводится, собранная с подстановкой — приходит готовой.
	_notes.clear()
	Game.notification.connect(_on_note)
	Game.notify(KNOWN)
	Game.notify("%s: %d" % [KNOWN, 3])
	Game.notification.disconnect(_on_note)
	ok("уведомление переводит строку, отданную целиком, а собранную не трогает",
			_notes == [want, "%s: %d" % [KNOWN, 3]], str(_notes))
	# Надписи узлов: кнопка переводит свою сама; надпись с ником — нет.
	var button: Button = Button.new()
	button.text = KNOWN
	add_child(button)
	var nick: Label = Label.new()
	nick.text = KNOWN
	nick.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	add_child(nick)
	ok("кнопка переводит свою надпись сама, надпись с ником игрока — нет",
			button.atr(button.text) == want and nick.atr(nick.text) == KNOWN, "%s / %s" % [button.atr(button.text), nick.atr(nick.text)])
	button.queue_free()
	nick.queue_free()
	var nick_default: String = Profile.default_nick()
	ok("ник нового игрока — на его языке и по правилам ника",
			nick_default != Profile.DEFAULT_NICK and Profile.is_valid_nick(nick_default), nick_default)
	ok("правила ника объясняются на языке игрока", Net.nick_error("a") != "" and not _cyrillic(Net.nick_error("a")), Net.nick_error("a"))
	# Написание американское (i18n/glossary.md): neighbor, color, gray, а не neighbour, colour, grey.
	var british: RegEx = RegEx.create_from_string("(?i)\\b(neighbour|colour|grey|centre|favourite|storey|cancell|travell|honour)")
	var odd: PackedStringArray = PackedStringArray()
	if en != null:
		for line in en.get_translated_message_list():
			if british.search(String(line)) != null:
				odd.append(String(line))
	ok("английский — в американском написании: neighbor, color, gray", odd.is_empty(), " | ".join(odd.slice(0, 5)))
	# Вариант «без фонаря на шлеме» — «Nothing», а не слово чата «No»: строки разные.
	ok("у скафандра вариант без аксессуара назван не словом чата «Нет»", Avatar.variant_name(Profile.Look.ACCESSORY, 2) != Tr.s("Нет")
			and not _cyrillic(Avatar.variant_name(Profile.Look.ACCESSORY, 2)), Avatar.variant_name(Profile.Look.ACCESSORY, 2))


func _on_note(text: String, _color: Color) -> void:
	_notes.append(text)


## То, что служит ключом, не переводится; игроку показывают имя на его языке.
func _keys_stay() -> void:
	ok("имя схемы ателье — ключ файла мира: не переводится; имя для игрока — переводится",
			Atelier.guide_name(0) == String(Atelier.GUIDES[0]["name"]) and Atelier.guide_title(0) != ""
			and not _cyrillic(Atelier.guide_title(0)) and Atelier.guide_title(-1) == "",
			"%s / %s" % [Atelier.guide_name(0), Atelier.guide_title(0)])
	ok("название мастерской — имя сохранения: не переводится; в меню — переводится",
			Creative.title(2) == "Мастерская 2" and Creative.shown_title(2) != Creative.title(2)
			and Creative.shown_title(2).ends_with("2"), "%s / %s" % [Creative.title(2), Creative.shown_title(2)])
	ok("причина отказа сети — код: константа прежняя, показывают её перевод",
			Net.R_FULL == "мест нет" and tr(Net.R_FULL) != Net.R_FULL, tr(Net.R_FULL))
	ok("окрас котика и состояние мира названы на языке игрока",
			not _cyrillic(Avatar.part_name(Profile.DEFAULT_LOOK, Profile.Look.COLOR, 0))
			and not _cyrillic(WorldList.status_line({})) and not _cyrillic(WorldList.status_line({"online": true, "n": 3})),
			"%s / %s" % [Avatar.part_name(Profile.DEFAULT_LOOK, Profile.Look.COLOR, 0), WorldList.status_line({"online": true, "n": 3})])


# ------------------------------------------------------------------ ВЫБОР ЯЗЫКА

func _profile(path: String) -> void:
	var p: Profile = Profile.load_or_create(path)
	p.nick = "Аня"
	p.save_to(path)
	Profile.write_chat(ChatRules.Mode.PHRASES, path)
	ok("в новом профиле языка нет: его подберёт игра", Profile.read_language(path) == "")
	Profile.write_language("en", path)
	p.save_to(path)   # меню пишет свой профиль поверх — язык остаётся
	ok("язык лежит в профиле и не стирает соседние поля, а они — его",
			Profile.read_language(path) == "en" and Profile.load_or_create(path).nick == "Аня"
			and Profile.read_chat(path) == ChatRules.Mode.PHRASES, Profile.read_language(path))
	var english: String = "en" if Tr.ready("en") else Tr.SOURCE
	ok("новому игроку: русский — своим, готовый перевод — остальным, незаконченный сам не включается",
			Tr.default_for("ru") == Tr.SOURCE and Tr.default_for("uk") == Tr.SOURCE and Tr.default_for("kk") == Tr.SOURCE
			and Tr.default_for("en") == english and Tr.default_for("de") == english and Tr.default_for("") == english,
			"en → %s, de → %s" % [Tr.default_for("en"), Tr.default_for("de")])
	Tr.set_language("нет такого", false)
	ok("незнакомый язык — исходный", Tr.language() == Tr.SOURCE)
	var after: String = Tr.next_language()
	ok("«Язык» в настройках листает языки по кругу", after != Tr.SOURCE and Tr.languages().has(after), after)


func _cyrillic(text: String) -> bool:
	for i in text.length():
		var code: int = text.unicode_at(i)
		if code >= 0x0400 and code <= 0x04FF:
			return true
	return false
