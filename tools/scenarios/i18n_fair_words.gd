extends ScenarioBase
## Слова ярмарки — одни на всех экранах (#1516, i18n/glossary.md «ярмарка»). Вычитка 137 строк
## ярмарки на шести языках нашла две ошибки и разнобой:
##  * итог вражды «Мир» шёл общей строкой со вкладкой журнала «Мир»: «World · wins 1–0», «Mundo»,
##    «Dunia», «Dünya» — у итога свой контекст, и он не равен названию вкладки;
##  * дело «Почта» шло общей строкой с домом из дневника лагеря: «Post Office», «Kantor Pos» —
##    у дела свой контекст, и это то же слово, что в строке «пруд +2, прилавок +1, почта +3»;
##  * вражда — одно слово языка (feud, duelo, duel, düello), а не duel, rivalry, disputa, permusuhan;
##  * флажок вражды — то же слово, что у флажков в журнале, а не pennant, banderín, panji, flama;
##  * дело ярмарки — не trade (это кнопка обмена), не specialty и не keahlian (это навык);
##  * налёт на копилку — asalto, saque, serbuan, а не слово налёта теней и не penjarahan;
##  * по-индонезийски ярмарка — bazar, а не pekan raya; место в таблице по-испански — не «puesto»,
##    которым назван прилавок.

const LANGS: Array = ["en", "es", "pt", "id", "tr"]
const CTX: String = "\u0004"
## Старые слова, которых в строках с «вражд» быть не должно.
const FEUD_OLD: Dictionary = {"en": ["duel", "rivalry"], "es": ["rivalidad", "disputa"], "pt": ["rivalidade", "disputa"],
		"id": ["persaingan", "permusuhan"], "tr": ["rekabet", "husumet"]}
## Слово флажка в строках журнала («Флажки · 3»).
const FLAG: Dictionary = {"en": "flag", "es": "bandera", "pt": "bandeira", "id": "bendera", "tr": "bayra"}
## Строки, где названо дело ярмарки, и слова, которыми его называть нельзя.
const LANE_LINES: Array = [
	"Для бонуса нужно покрыть зарплаты. Проверь другие дела или расходы.",
	"Место — по среднему за три смены. С каждого дела в зачёт идут до %d рыбок. После зарплат каждая из них даёт %d очка. Бонус выбранного дела: +%d за выручку от %d рыбок при положительном зачёте.",
	"При равных очках решит бонус дела «%s», если у соперника останется прежнее дело и бонус.",
	"Бонус +%d даёт только выбранное дело, а сегодня рыбки идут с дела «%s» — выбери его на завтра.",
	"Вражда · очки %d–%d · победы %d–%d. Выбери дело на завтра в журнале.",
	"Пока тебя не было — налёт · %s · из копилки унесено %d. Идёт вражда — выбери дело на завтра в журнале хозяйства.",
]
const LANE_OLD: Dictionary = {"en": ["trade", "focus", "specialt"], "es": ["especialidad"], "pt": ["especialidade"],
		"id": ["usaha", "keahlian"], "tr": ["uzmanl"]}
## Налёт на копилку: строки ярмарки и слова, которых в них быть не должно (налёт теней и случайные).
const RAID_LINES: Array = [
	"Разрешить налёты", "Запретить налёты", "Налёты включатся после сыгранного рассвета.",
	"Двор участника работает, пока сервер открыт. Налёты выключены: их можно разрешить отдельно.",
	"Передышка после налёта: копилки под защитой до конца полной смены.",
	"Для налёта нужна своя копилка со свободным местом.", "налёт −%d",
	"Запрет действует сразу и не завершает вражду. Оплаченный сторож защищает копилку.",
]
const RAID_OLD: Dictionary = {"en": [], "es": ["incursi", "saqueo"], "pt": ["incurs", "atac"], "id": ["penjarah", "menjarah"], "tr": []}


func run() -> void:
	var language: String = Tr.language()
	for lang in LANGS:
		Tr.set_language(lang, false)
		_words(lang)
	Tr.set_language(language, false)
	ok("по-русски итог вражды и вкладка журнала — одно слово «Мир», дело — «Почта»", Tr.s("Мир", "fair_result") == "Мир"
			and Tr.s("Почта", "farm_mail") == "Почта")
	finish()


func _words(lang: String) -> void:
	var catalog: Translation = TranslationServer.get_translation_object(lang)
	var peace: String = Tr.s("Мир", "fair_result")
	ok("%s: итог вражды «Мир» — не вкладка журнала «Мир»" % lang, peace != "" and peace != Tr.s("Мир") and not has_cyrillic(peace),
			"%s / %s" % [peace, Tr.s("Мир")])
	var mail: String = Tr.s("Почта", "farm_mail")
	var income: String = Tr.s("%s · пруд +%d, прилавок +%d, почта +%d, зарплаты −%d. Остаток: %s.")
	ok("%s: дело «Почта» — то же слово, что в строке выручки" % lang, not has_cyrillic(mail)
			and income.to_lower().contains(mail.to_lower()), "%s / %s" % [mail, income])
	var bad: PackedStringArray = PackedStringArray()
	var flags: PackedStringArray = PackedStringArray()
	var fairs: PackedStringArray = PackedStringArray()
	for key in catalog.get_message_list():
		var source: String = String(key).get_slice(CTX, 1) if String(key).contains(CTX) else String(key)
		var shown: String = _message(catalog, String(key))
		var low: String = shown.to_lower()
		if source.to_lower().contains("вражд"):
			for old in FEUD_OLD[lang]:
				if low.contains(String(old)):
					bad.append(shown)
			if source.to_lower().contains("флаж") and not low.contains(String(FLAG[lang])):
				flags.append(shown)
		if source.contains("раунд") and source.contains("флаж") and not low.contains(String(FLAG[lang])):
			flags.append(shown)
		if lang == "id" and source.to_lower().contains("ярмарк") and low.contains("pekan raya"):
			fairs.append(shown)
	ok("%s: вражда — одно слово, без старых %s" % [lang, str(FEUD_OLD[lang])], bad.is_empty(), " | ".join(bad))
	ok("%s: флажок вражды — «%s», как в журнале" % [lang, FLAG[lang]], flags.is_empty()
			and Tr.s("Флажки · %d").to_lower().contains(String(FLAG[lang])), " | ".join(flags))
	if lang == "id":
		ok("id: ярмарка — bazar, без «pekan raya»", fairs.is_empty() and Tr.s("ЯРМАРКА") == "BAZAR", " | ".join(fairs))
	bad = PackedStringArray()
	for line in LANE_LINES:
		for old in LANE_OLD[lang]:
			if Tr.s(String(line)).to_lower().contains(String(old)):
				bad.append(Tr.s(String(line)))
	ok("%s: дело ярмарки названо одним словом, без %s" % [lang, str(LANE_OLD[lang])], bad.is_empty(), " | ".join(bad))
	bad = PackedStringArray()
	for line in RAID_LINES:
		var raid: String = Tr.s(String(line))
		if has_cyrillic(raid):
			bad.append(raid)
		for old in RAID_OLD[lang]:
			if raid.to_lower().contains(String(old)):
				bad.append(raid)
	ok("%s: налёт на копилку — одним словом, без %s" % [lang, str(RAID_OLD[lang])], bad.is_empty(), " | ".join(bad))
	var rank: String = Tr.s("Место %d · %s").to_lower()
	ok("%s: место в таблице названо не тем словом, что прилавок" % lang, not rank.contains(Tr.s("Прилавок").to_lower()),
			"%s / %s" % [rank, Tr.s("Прилавок")])


## Перевод по ключу из списка каталога (у строки с контекстом ключ — «контекст␄строка»).
func _message(catalog: Translation, key: String) -> String:
	if key.contains(CTX):
		return String(catalog.get_message(key.get_slice(CTX, 1), key.get_slice(CTX, 0)))
	return String(catalog.get_message(key))
