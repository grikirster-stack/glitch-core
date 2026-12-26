extends ScenarioBase
## Язык игры, этап Л2в (docs/adr/0013-localization.md): лор по-английски — дневник Первой
## семёрки, записки шкатулок теней, добрые слова передышки, эпилог победы.
##  * таблицы лора — русские ключи: по-русски котики, места и тексты те же, что были;
##  * у каждого шаблона свой английский шаблон: при любом роде автора, героя и котика с двойником
##    и при любом числе {n} он разворачивается целиком — без кириллицы и без «{…}»; слово по числу:
##    «1 hour», «5 hours», «1 day», «5 days»;
##  * на нескольких сидах по-английски: клички, фамилии и позывные латиницей и разные, роль в
##    словаре котика — прежний русский ключ; это те же котики, что по-русски (тот же род, тот же
##    котик с двойником, те же авторы глав и хозяева руин); места, девять глав, двадцать шесть
##    записок, добрые слова и эпилог — без кириллицы и «{…}»; глава не длиннее, чем влезает в журнал;
##  * смена языка пересобирает лор с тем же сидом: глава по-английски, снова по-русски — та же;
##  * уведомление «Журнал: глава …» по-английски, на телефоне «(J)» названо кнопкой;
##  * строка котика в журнале («Кличка “Позывной”» слева, роль справа) влезает в свои 260 точек.

const EN: String = "en"
## Сиды проверки: сид мира прогона добавляется сам.
const SEEDS: Array = [1, 777, 2026, 4242, 31337, 123456]
## Сколько сидов прогнать на длину глав (lore_test гоняет сто сидов по-русски).
const LENGTH_SEEDS: int = 40
## Длина главы: меньше — недописана, больше — не влезает в журнал (как в tools/lore_test.gd).
const MIN_CHAPTER_LEN: int = 120
const MAX_CHAPTER_LEN: int = 420
## Строка списка «Кто есть кто» (JournalPanel._draw_crew): кличка с позывным — в 174 точки,
## вся строка с ролью справа — в 260.
const ROW_NAME_W: float = 174.0
const ROW_W: float = 260.0
const ROW_GAP: float = 8.0
## Подстановки для разворота шаблонов: все имена, которые знает Lore._make_ctx и места.
const SAMPLE: Dictionary = {
	"имя": "Barsik", "имя_р": "Barsik", "имя_д": "Barsik", "имя_в": "Barsik", "имя_т": "Barsik",
	"фамилия": "Purrkins", "роль": "miner", "Роль": "Miner", "позывной": "Spark",
	"тот": "Murka", "тот_р": "Murka", "тот_д": "Murka", "тот_в": "Murka", "тот_т": "Murka",
	"автор": "Dunya", "автор_роль": "leader", "автор_позывной": "Comet",
	"место": "Old Camp", "тоннель": "Den 3-B", "пустошь": "Glass Hollow", "руда": "coal", "руда_р": "coal",
}
const STATS: Dictionary = {"days": 5, "kills": 21, "deaths": 2, "time": 2700.0, "sends": 2}

var hud: HUD = null
var _bad: PackedStringArray = PackedStringArray()


func run() -> void:
	await wait(0.2)
	hud = UI.hud
	player.invuln = 1.0e9
	var quiet0: bool = Lore.quiet
	Lore.quiet = true
	var seeds: Array = SEEDS.duplicate()
	if not seeds.has(World.world_seed):
		seeds.append(World.world_seed)
	var ru: Dictionary = {}
	for s in seeds:
		ru[s] = _snapshot(int(s))
	_russian_same(ru)
	Tr.set_language(EN, false)
	_templates()
	_plurals()
	for s in seeds:
		_english_seed(int(s), ru[s])
	_lengths()
	_switch_rebuilds()
	_journal_notice()
	_note_follows_language()
	_crew_rows()
	Tr.set_language(Tr.SOURCE, false)
	_back_to_russian(ru)
	Lore.generate(World.world_seed)
	Lore.quiet = quiet0
	finish()


# ------------------------------------------------------------------ СНИМОК ЛОРА

## Всё, что лор показывает игроку по сиду, — на нынешнем языке.
func _snapshot(p_seed: int) -> Dictionary:
	Lore.generate(p_seed)
	var crew: Array = []
	for c in Lore.crew:
		crew.append((c as Dictionary).duplicate())
	var chapters: Array = []
	var titles: Array = []
	var authors: Array = []
	for i in Lore.chapter_count():
		chapters.append(Lore.chapter(i))
		titles.append(Lore.chapter_title(i))
		authors.append(int(Lore.chapter_author(i).get("idx", -1)))
	var places: Array = [Lore.place_name("crystal", 0), Lore.place_name("base", 0), Lore.place_name("base", 1)]
	var owners: Array = []
	for i in Lore.RUIN_COUNT:
		places.append(Lore.place_name("ruin", i))
		owners.append(int(Lore.ruin_owner(i)["idx"]))
	var tunnels: Array = []
	for i in Lore.TUNNEL_COUNT:
		tunnels.append(Lore.place_name("tunnel", i))
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = p_seed
	var notes: Array = []
	for i in Lore.fragment_count():
		notes.append(Lore.fragment_at(i, rng))
	var letters: Array = []
	for land in SevenLetters.LANDS.size():
		letters.append_array([Lore.letter_title(land), Lore.letter_sign(land), Lore.letter_hint(land)])
		for part in SevenLetters.PARTS:
			letters.append(Lore.letter_part(land, part))
		if Lore.letter_twin(land) != "":
			letters.append(Lore.letter_twin(land))
	var kind: Array = []
	for i in 10:
		kind.append(Lore.epitaph())
	return {
		"crew": crew, "impostor": int(Lore.impostor["idx"]), "chapters": chapters, "titles": titles,
		"authors": authors, "places": places, "owners": owners, "tunnels": tunnels, "notes": notes,
		"kind": kind, "epilogue": Lore.epilogue(STATS), "letters": letters,
	}


## Строка без кириллицы и без несъеденных подстановок — иначе в список провалов.
func _clean(what: String, text: String) -> void:
	if text == "" or has_cyrillic(text) or text.contains("{") or text.contains("}") or text.contains("|"):
		_bad.append("%s: «%s»" % [what, text])


# ------------------------------------------------------------------ ПО-РУССКИ

func _russian_same(ru: Dictionary) -> void:
	var snap: Dictionary = ru[SEEDS[0]]
	var crew_ok: bool = true
	for i in snap["crew"].size():
		var c: Dictionary = snap["crew"][i]
		if String(c["role"]) != String(Lore.ROLES[i]) or not has_cyrillic(String(c["name"])) \
				or String(c["name_r"]) == String(c["name"]):
			crew_ok = false
	ok("по-русски котики прежние: роли — ключи, клички склоняются (%s, у %s)" % [
			String(snap["crew"][0]["full"]), String(snap["crew"][0]["name_r"])], crew_ok)
	var texts_ok: bool = true
	for t in snap["chapters"] + snap["notes"] + snap["kind"] + snap["letters"]:
		if not has_cyrillic(String(t)) or String(t).contains("{"):
			texts_ok = false
	ok("по-русски главы, записки, письма и добрые слова русские, подстановки съедены", texts_ok
			and String(snap["titles"][0]) == "Первая лежанка" and String(snap["places"][0]).contains(" "))


# ------------------------------------------------------------------ ШАБЛОНЫ

## Все шаблоны лора и их английские шаблоны: при каждом роде и числе — целая строка.
func _templates() -> void:
	var all: Array = []
	for chap in Lore.CHAPTERS:
		for v in chap["variants"]:
			all.append_array(v)
	all.append_array(Lore.FRAGMENTS)
	all.append_array(Lore.EPITAPHS)
	all.append_array(Lore.EPILOGUE_A)
	all.append_array(Lore.EPILOGUE_B)
	all.append_array(Lore.EPILOGUE_C)
	all.append_array(Lore.EPILOGUE_STATS.values())
	for letter in SevenLetters.TEXTS:
		all.append_array(letter)
	all.append_array([SevenLetters.SIGN, SevenLetters.SIGN_DOUBLE, SevenLetters.HINT])
	_bad = PackedStringArray()
	var untranslated: PackedStringArray = PackedStringArray()
	var renders: int = 0
	for tpl in all:
		var en: String = Tr.s(String(tpl))
		if en == String(tpl):
			untranslated.append(String(tpl).left(40))
			continue
		for ga in ["m", "f"]:
			for gs in ["m", "f"]:
				for gi in ["m", "f"]:
					for n in [1, 5]:
						var vars: Dictionary = SAMPLE.duplicate()
						vars["_ga"] = ga
						vars["_gs"] = gs
						vars["_gi"] = gi
						vars["n"] = n
						_clean(String(tpl).left(30), Lore.render(en, vars))
						renders += 1
	ok("у каждого из %d шаблонов лора есть английский шаблон" % all.size(), untranslated.is_empty(),
			" | ".join(untranslated.slice(0, 5)))
	ok("английские шаблоны при любом роде и числе (%d разворотов) — целые строки" % renders,
			_bad.is_empty() and renders >= all.size() * 16, " | ".join(_bad.slice(0, 4)))
	var he: String = Lore.render(Tr.s(String(Lore.CHAPTERS[0]["variants"][1][1])), SAMPLE.merged({"_gs": "m"}))
	var she: String = Lore.render(Tr.s(String(Lore.CHAPTERS[0]["variants"][1][1])), SAMPLE.merged({"_gs": "f"}))
	ok("род героя — в английском слове: «%s»" % she, he.contains(" he ") and she.contains(" she "), he)


func _plurals() -> void:
	var one: String = Lore.render("{n} {#hour|hours|hours}", {"n": 1})
	var five: String = Lore.render("{n} {#hour|hours|hours}", {"n": 5})
	var day1: String = Lore.epilogue({"days": 1})
	var day5: String = Lore.epilogue({"days": 5})
	ok("слово по числу по-английски: «%s», «%s»" % [one, five], one == "1 hour" and five == "5 hours"
			and day1.contains("You held out for 1 day.") and day5.contains("You held out for 5 days."),
			day1.get_slice("\n", 3) + " / " + day5.get_slice("\n", 3))


# ------------------------------------------------------------------ СИДЫ

func _english_seed(p_seed: int, ru: Dictionary) -> void:
	var en: Dictionary = _snapshot(p_seed)
	_bad = PackedStringArray()
	# Те же котики: род, роль-ключ, котик с двойником; кличка и позывной — перевод русских.
	var same: bool = int(en["impostor"]) == int(ru["impostor"]) and en["authors"] == ru["authors"] \
			and en["owners"] == ru["owners"]
	var names: Dictionary = {}
	var signs: Dictionary = {}
	for i in en["crew"].size():
		var c: Dictionary = en["crew"][i]
		var r: Dictionary = ru["crew"][i]
		if c["gender"] != r["gender"] or String(c["role"]) != String(r["role"]) \
				or String(c["name"]) != Tr.s(String(r["name"])) or String(c["callsign"]) != Tr.s(String(r["callsign"])):
			same = false
		for key in ["name", "name_r", "name_t", "surname", "surname_gen", "callsign", "full"]:
			_clean("%s.%s" % [i, key], String(c[key]))
		names[String(c["name"])] = true
		signs[String(c["callsign"])] = true
	ok("сид %d по-английски — те же котики: %s (%s), котик с двойником — %s" % [p_seed,
			String(en["crew"][0]["full"]), String(ru["crew"][0]["full"]), String(en["crew"][int(en["impostor"])]["name"])],
			same and names.size() == 7 and signs.size() == 7)
	var tunnels: Dictionary = {}
	for t in en["tunnels"]:
		tunnels[String(t)] = true
		_clean("тоннель", String(t))
	for p in en["places"]:
		_clean("место", String(p))
	for i in en["chapters"].size():
		_clean("глава %d" % (i + 1), String(en["chapters"][i]))
		_clean("название %d" % (i + 1), String(en["titles"][i]))
	for t in en["notes"] + en["kind"]:
		_clean("записка", String(t))
	for t in en["letters"]:
		_clean("письмо", String(t))
	for row in String(en["epilogue"]).split("\n"):
		_clean("эпилог", row)
	ok("сид %d: места, 9 глав, 26 записок, 7 писем, добрые слова и эпилог по-английски («%s»)" % [p_seed,
			String(en["places"][3])], _bad.is_empty() and tunnels.size() == Lore.TUNNEL_COUNT
			and String(en["epilogue"]).split("\n").size() == 5, " | ".join(_bad.slice(0, 4)))


## Длина глав по-английски на многих сидах — как у русских: влезает в журнал. Кусочек письма — на листок.
func _lengths() -> void:
	var short_w: int = 100000
	var long_w: int = 0
	var bad_seed: int = -1
	var long_piece: int = 0
	for k in LENGTH_SEEDS:
		Lore.generate(1000 + k * 7919)
		for land in SevenLetters.LANDS.size():
			for part in SevenLetters.PARTS:
				long_piece = maxi(long_piece, Lore.letter_part(land, part).length())
		for i in Lore.chapter_count():
			var n: int = Lore.chapter(i).length()
			short_w = mini(short_w, n)
			long_w = maxi(long_w, n)
			if n < MIN_CHAPTER_LEN or n > MAX_CHAPTER_LEN:
				bad_seed = 1000 + k * 7919
	ok("глава по-английски от %d до %d знаков на %d сидах (в журнал влезает %d)" % [short_w, long_w,
			LENGTH_SEEDS, MAX_CHAPTER_LEN], bad_seed < 0, "" if bad_seed < 0 else "сид %d" % bad_seed)
	ok("кусочек письма по-английски не длиннее %d знаков" % SevenLetters.MAX_LEN, long_piece <= SevenLetters.MAX_LEN,
			"до %d" % long_piece)


# ------------------------------------------------------------------ СМЕНА ЯЗЫКА

## Язык меняют в настройках на ходу: лор пересобирается с тем же сидом.
func _switch_rebuilds() -> void:
	Tr.set_language(Tr.SOURCE, false)
	Lore.generate(4242)
	var ru_text: String = Lore.chapter(3)
	var ru_author: int = int(Lore.chapter_author(3)["idx"])
	Tr.set_language(EN, false)
	var en_text: String = Lore.chapter(3)
	var en_author: int = int(Lore.chapter_author(3)["idx"])
	Tr.set_language(Tr.SOURCE, false)
	var back: String = Lore.chapter(3)
	Tr.set_language(EN, false)
	ok("смена языка пересобирает лор с тем же сидом: «%s…»" % en_text.left(40),
			not has_cyrillic(en_text) and en_author == ru_author and back == ru_text, back.left(40))


func _journal_notice() -> void:
	Lore.generate(World.world_seed)
	var had: bool = Tech.read_chapters.has(0)
	Tech.read_chapters.erase(0)
	hud.notes.clear()
	Tech.read_chapter(0)
	var text: String = String(hud.notes.back().get("text", "")) if not hud.notes.is_empty() else ""
	var phone: String = HUD.touch_words(text, HUD.TOUCH_NOTE_WORDS)
	ok("уведомление о главе по-английски: «%s», на телефоне — «%s»" % [text, phone],
			text == "Journal: chapter “%s” (J)" % Lore.chapter_title(0) and not phone.contains("(J)")
			and phone.contains("journal") and not has_cyrillic(phone))
	if not had:
		Tech.read_chapters.erase(0)


## Записка, найденная по-русски, читается на нынешнем языке — и у клиента, которому длинная
## запись пришла обрезанной до 255 байт (здесь текст нарочно удлинён).
func _note_follows_language() -> void:
	var broken: PackedStringArray = PackedStringArray()
	for k in 60:
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = 500 + k * 31
		Tr.set_language(Tr.SOURCE, false)
		var kept: String = Lore.note(rng)
		var ru: String = Lore.read(kept)
		var got: Dictionary = NetCodec.decode_tech(NetCodec.encode_tech(NetCodec.TechEv.FRAGMENT, 0, 0, "ы".repeat(200) + kept))   # i18n: нет
		var wire: String = String(got.get("text", ""))
		var same: bool = kept.begins_with(ru + Tr.NOTE) and Lore.read(wire) == ru
		Tr.set_language(EN, false)
		var en: String = Lore.read(wire)
		if not same or has_cyrillic(en) or en != Lore.read(kept) or en.contains(Tr.NOTE):
			broken.append("%s → %s" % [ru, en])
	ok("записка из шкатулки следует за языком, и по сети с обрезкой тоже",
			broken.is_empty(), "" if broken.is_empty() else broken[0])
	ok("записка старого сохранения — как записана", Lore.read("просто текст") == "просто текст")   # i18n: нет


## Строка «Кто есть кто» в журнале: самая широкая кличка с самым широким позывным и ролью.
func _crew_rows() -> void:
	var font: Font = ThemeDB.fallback_font
	var font_size: int = int(UI.FONT["small"])
	var widest: String = ""
	var name_w: float = 0.0
	for nm in Lore.NAMES_M + Lore.NAMES_F:
		for call_sign in Lore.CALLSIGNS:
			var row: String = "%s “%s”" % [Tr.s(String(nm)), Tr.s(String(call_sign))]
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
	ok("строка журнала по-английски влезает: «%s» — %d точек из %d, с ролью «%s» — %d из %d" % [widest,
			roundi(name_w), roundi(ROW_NAME_W), role, roundi(name_w + ROW_GAP + role_w), roundi(ROW_W)],
			name_w <= ROW_NAME_W and name_w + ROW_GAP + role_w <= ROW_W)


# ------------------------------------------------------------------ СНОВА ПО-РУССКИ

func _back_to_russian(ru: Dictionary) -> void:
	var same: bool = true
	for s in ru:
		var again: Dictionary = _snapshot(int(s))
		if again["chapters"] != ru[s]["chapters"] or again["notes"] != ru[s]["notes"] or again["kind"] != ru[s]["kind"] \
				or again["places"] != ru[s]["places"] or again["epilogue"] != ru[s]["epilogue"]:
			same = false
	ok("снова по-русски — лор каждого сида тот же, что в начале", same)
