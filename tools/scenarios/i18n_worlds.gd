extends ScenarioBase
## Язык игры, «Миры» (docs/adr/0013-localization.md): текст файлов наших миров (worlds/*.json)
## идёт к игроку по каталогу — его собирает tools/i18n/extract.py, переводит тот, кто показывает
## (WorldPack.shown).
##  * каталог: каждая строка для игрока в каждом файле мира — название, свои блоки, перфокарты,
##    постройки, имя и фразы соседа, вступление, главы, жители — на всех языках игры переведена
##    и без кириллицы;
##  * мир с соседом («Заводной двор») по-английски: подсказка и строка таблички, «это табличка»,
##    облачко с ником и с названием постройки, строка чата, страница «Мир», хроника (сосед и новая
##    постройка), главы журнала, название мира в углу экрана, вступление, перфокарты;
##  * мир с жителями и своими блоками («Звёздный сад»): имена и реплики жителей, свои блоки, главы;
##  * ключи остаются русскими: имя соседа (хроника, «не слушать»), название постройки (устав);
##    текст, которого в каталоге нет, — как написан;
##  * снова по-русски — те же строки, что в начале.

const EN: String = "en"
const DIR: String = "res://worlds/"
const KEEPER_WORLD: String = "res://worlds/clockwork_yard.json"
const NPC_WORLD: String = "res://worlds/star_garden.json"

var _seed0: int = 0
var _nick0: String = ""
var _post: KeeperPost = null
var _notes: PackedStringArray = PackedStringArray()


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	_nick0 = String(player.nick)
	var plain_hash: int = hash(World.tiles)
	var day0: int = Game.day_number
	var chat0: int = NetChat.solo_setting
	NetChat.solo_setting = ChatRules.Mode.PHRASES
	player.nick = "Kira"
	Game.notification.connect(_on_note)
	_catalog()
	ok("файл мира с соседом применён", WorldPack.apply_text(FileAccess.get_file_as_string(KEEPER_WORLD)) == ""
			and WorldPack.has_keeper())
	_make()
	await wait(0.4)
	_post = World.keeper_post()
	if _post == null:
		ok("табличка соседа стоит", false)
	else:
		_keeper_world()
	ok("файл мира с жителями применён", WorldPack.apply_text(FileAccess.get_file_as_string(NPC_WORLD)) == ""
			and not Village.overrides.is_empty())
	_npc_world()
	_foreign()
	Game.notification.disconnect(_on_note)
	NetChat.solo_setting = chat0
	player.nick = _nick0
	WorldPack.clear()
	_make()
	Game.day_number = day0
	ok("файл мира снят — обычный мир", not WorldPack.active() and hash(World.tiles) == plain_hash)
	clear_input()
	finish()


func _make() -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.biome = WorldPack.biome() if WorldPack.active() else Biomes.MEADOW
	World.generate(pack_seed(_seed0))
	Game.reset_run()
	Threat.reset()
	Game.tasks_total = World.terminals.size()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO


# ------------------------------------------------------------------ КАТАЛОГ

## Каждая строка для игрока из каждого файла мира — в каталоге каждого языка.
func _catalog() -> void:
	var files: PackedStringArray = PackedStringArray()
	for fn in DirAccess.get_files_at(DIR):
		if String(fn).ends_with(".json"):
			files.append(String(fn))
	files.sort()
	var texts: Dictionary = {}
	var broken: PackedStringArray = PackedStringArray()
	for fn in files:
		var res: Dictionary = WorldPack.parse(FileAccess.get_file_as_string(DIR + fn))
		if not bool(res["ok"]):
			broken.append("%s: %s" % [fn, ", ".join(PackedStringArray(res["errors"]))])
			continue
		for line in _strings(res["pack"]):
			if has_cyrillic(String(line)):
				texts[String(line)] = fn
	ok("файлы наших миров разобраны: %d, строк для игрока в них %d" % [files.size(), texts.size()],
			broken.is_empty() and files.size() >= 6 and texts.size() >= 150, " | ".join(broken))
	var langs: PackedStringArray = PackedStringArray()
	var bad: PackedStringArray = PackedStringArray()
	for lang in Tr.languages():
		if String(lang) == Tr.SOURCE:
			continue
		langs.append(String(lang))
		Tr.set_language(String(lang), false)
		for line in texts:
			var said: String = WorldPack.shown(String(line))
			if said == String(line) or has_cyrillic(said):
				bad.append("%s, %s: «%s»" % [lang, texts[line], String(line).left(50)])
	Tr.set_language(Tr.SOURCE, false)
	ok("текст миров переведён на все языки (%s) — без кириллицы" % ", ".join(langs), bad.is_empty() and langs.size() >= 5,
			"не переведено %d: %s" % [bad.size(), " | ".join(bad.slice(0, 5))])


## Строки файла мира, которые видит игрок (те же поля, что WORLD_FIELDS в tools/i18n/extract.py).
func _strings(p: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray([String(p.get("title", ""))])
	for key in ["blocks", "cards", "structures"]:
		for e in p.get(key, []):
			out.append(String((e as Dictionary).get("name", "")))
	var keeper = p.get("keeper", {})
	if keeper is Dictionary and not (keeper as Dictionary).is_empty():
		out.append(String(keeper.get("name", "")))
		var phrases: Dictionary = keeper.get("phrases", {})
		for case in phrases:
			for line in phrases[case]:
				out.append(String(line))
	var lore: Dictionary = p.get("lore", {})
	for line in lore.get("intro", []):
		out.append(String(line))
	for ch in lore.get("chapters", []):
		out.append(String((ch as Dictionary).get("title", "")))
		out.append(String((ch as Dictionary).get("text", "")))
	for n in p.get("npcs", []):
		for key in ["name", "role", "hello", "thanks"]:
			out.append(String((n as Dictionary).get(key, "")))
	return out


# ------------------------------------------------------------------ МИР С СОСЕДОМ

func _keeper_world() -> void:
	var ru: Dictionary = _keeper_lines()
	ok("по-русски — как в файле мира: «%s»" % ru.get("облачко/привет"),
			String(ru.get("табличка/подсказка", "")) == "Винтик. [E] — хроника мира. Блоки — в сундук рядом"
			and String(ru.get("облачко/привет", "")) == "Привет, Kira! Я Винтик. Встань на плитку у пушки — котик сам запустит салют."
			and String(ru.get("облачко/новое", "")).contains("«Шарманка»")
			and String(ru.get("хроника", "")).contains("Винтик — ") and String(ru.get("хроника", "")).contains("«Шарманка»")
			and String(ru.get("угол экрана", "")).begins_with("Заводной двор · "), str(ru))
	Tr.set_language(EN, false)
	var en: Dictionary = _keeper_lines()
	var bad: PackedStringArray = PackedStringArray()
	for key in en:
		var line: String = String(en[key])
		if line == "" or has_cyrillic(line) or line == String(ru.get(key, "")):
			bad.append("%s: «%s»" % [key, line])
	ok("мир с соседом по-английски: строк %d — без кириллицы и не русские" % en.size(), bad.is_empty() and en.size() >= 20,
			" | ".join(bad.slice(0, 6)))
	ok("табличка: «%s»" % en.get("табличка/подсказка"),
			String(en.get("табличка/подсказка", "")) == "Sprocket. [E] — world chronicle. Blocks — into the chest nearby"
			and String(en.get("табличка/строка", "")).begins_with("Sprocket ")
			and String(en.get("табличка/не забрать", "")).contains("Sprocket"),
			"%s | %s" % [en.get("табличка/строка"), en.get("табличка/не забрать")])
	ok("облачко: «%s», «%s»" % [en.get("облачко/привет"), en.get("облачко/новое")],
			String(en.get("облачко/привет", "")) == "Hi, Kira! I'm Sprocket. Step on the plate by the cannon — the kitty will set off the fireworks by itself."
			and String(en.get("облачко/новое", "")).contains("“Barrel Organ”"))
	ok("чат: «%s»" % en.get("чат"), String(en.get("чат", "")).begins_with("Sprocket: Hi, Kira! I'm Sprocket."))
	ok("хроника и страница «Мир»: «%s», «%s»" % [en.get("хроника"), en.get("мир/сосед")],
			String(en.get("хроника", "")).contains("Sprocket — ") and String(en.get("хроника", "")).contains("“Barrel Organ”")
			and String(en.get("мир/сосед", "")).begins_with("Neighbor: Sprocket"))
	ok("мир и журнал: «%s», «%s», глава «%s»" % [en.get("угол экрана"), en.get("вступление/мир"), en.get("глава 1/название")],
			String(en.get("угол экрана", "")).begins_with("Clockwork Yard · ")
			and String(en.get("вступление/мир", "")) == "The world “Clockwork Yard”"
			and String(en.get("глава 1/название", "")) == "How to Build One Like It"
			and String(en.get("карта 0", "")) == "Sentry")
	ok("ключи остались русскими: имя соседа и название постройки", _post.keeper_name() == "Винтик"
			and _post.keeper_shown() == "Sprocket" and (_post.rules().get("library", []) as Array).has("Шарманка"),
			"%s / %s" % [_post.keeper_name(), _post.keeper_shown()])
	Tr.set_language(Tr.SOURCE, false)
	var back: Dictionary = _keeper_lines()
	ok("снова по-русски — те же строки", back == ru, str(back))


func _keeper_lines() -> Dictionary:
	var out: Dictionary = {}
	out["табличка/подсказка"] = _post.logic_hint()
	out["табличка/строка"] = _post.status_line()
	out["табличка/не забрать"] = Tr.shown(_post.pickup_denied_for(player))
	var lib0: int = _post.lib_n
	var say0: int = _post.say_n
	# Облачко: первая фраза случая с ником, потом фраза о постройке библиотеки («{thing}»).
	_post.say_n = 0
	_notes.clear()
	_post._say("hello", player, true, true)
	out["облачко/привет"] = _post.say_text
	out["чат"] = _notes[_notes.size() - 1] if not _notes.is_empty() else ""
	var lib: Array = _post.rules().get("library", [])
	_post.lib_n = lib.find("Шарманка") + 1
	_post.say_n = 0
	_post._say("new", player, false)
	out["облачко/новое"] = _post.say_text
	_post.lib_n = lib0
	_post.say_n = say0
	_post.say_t = 0.0
	var rec: Dictionary = {"a": 3, "b": 3, "who": ["Kira"], "n": {"fix": 2}, "ev": [["lib", "Шарманка", "", 0]]}
	out["хроника"] = Chronicle.body(rec, _post.keeper_name())
	for row in UI.journal.world_card():
		if String(row[0]).contains(_post.keeper_shown()):
			out["мир/сосед"] = String(row[0])
	out["угол экрана"] = UI.hud.day_label()
	out["вступление/мир"] = Tr.s("Мир «%s»") % WorldPack.shown_title()
	var intro: Array = WorldPack.intro()
	for i in intro.size():
		out["вступление/%d" % i] = Tr.shown(String(intro[i]))
	for i in Lore.chapter_count():
		if WorldPack.chapter(i).is_empty():
			continue
		out["глава %d/название" % i] = Lore.chapter_title(i)
		out["глава %d/текст" % i] = Lore.chapter(i)
	var cards: Array = WorldPack.cards()
	for i in cards.size():
		out["карта %d" % i] = ClockworkCards.title(cards[i], i + 1)
	return out


# ------------------------------------------------------------------ МИР С ЖИТЕЛЯМИ

func _npc_world() -> void:
	var ru: Dictionary = _npc_lines()
	Tr.set_language(EN, false)
	var en: Dictionary = _npc_lines()
	var bad: PackedStringArray = PackedStringArray()
	for key in en:
		var line: String = String(en[key])
		if line == "" or has_cyrillic(line) or line == String(ru.get(key, "")):
			bad.append("%s: «%s»" % [key, line])
	ok("мир с жителями по-английски: строк %d — без кириллицы и не русские" % en.size(), bad.is_empty() and en.size() >= 25,
			" | ".join(bad.slice(0, 6)))
	var who: Array = Village.overrides.keys()
	who.sort()
	var first: int = int(who[0]) if not who.is_empty() else 0
	ok("житель: «%s» — «%s»" % [en.get("житель %d/имя" % first), en.get("житель %d/привет" % first)],
			String(ru.get("житель %d/имя" % first, "")) == "Настоятельница Мурлыка"
			and String(en.get("житель %d/имя" % first, "")) == "Abbess Purr"
			and String(en.get("житель %d/привет" % first, "")).begins_with("Hush, kitten… The Mur-Moon is asleep."))
	ok("свой блок и глава: «%s», «%s»" % [en.get("блок 0"), en.get("глава 0/название")],
			String(ru.get("блок 0", "")) == "Розовый кафель" and String(en.get("блок 0", "")) == "Pink tile"
			and String(en.get("глава 0/название", "")) == "The Moon's Lullaby"
			and String(en.get("угол экрана", "")).begins_with("Star Garden · "))
	Tr.set_language(Tr.SOURCE, false)
	var back: Dictionary = _npc_lines()
	ok("снова по-русски — те же строки", back == ru, str(back))


func _npc_lines() -> Dictionary:
	var out: Dictionary = {}
	var state: Array = Village.fresh_state()
	for i in Village.overrides:
		out["житель %d/имя" % int(i)] = Village.shown_name(int(i))
		out["житель %d/привет" % int(i)] = Tr.shown(String(Village.talk(state.duplicate(true), int(i), null)["say"]))
		out["житель %d/спасибо" % int(i)] = Tr.shown(Tr.word(Village.thanks_of(int(i), 0)))
	var blocks: Array = WorldPack.data.get("blocks", [])
	for k in blocks.size():
		out["блок %d" % k] = Tr.s(DB.item_name(IDs.I.CUSTOM_0 + k))
	for i in Lore.chapter_count():
		if WorldPack.chapter(i).is_empty():
			continue
		out["глава %d/название" % i] = Lore.chapter_title(i)
		out["глава %d/текст" % i] = Lore.chapter(i)
	out["угол экрана"] = UI.hud.day_label()
	return out


# ------------------------------------------------------------------ ЧУЖОЙ ТЕКСТ

## Текст, которого в каталоге нет (чужой файл мира), остаётся как написан — на любом языке.
func _foreign() -> void:
	Tr.set_language(EN, false)
	var name: String = "Кот Васька из чужого мира"
	var phrase: String = "Привет, {nick}! Это мой мир, а не ваш."
	var said: String = KeeperRules.fill(phrase, "Kira")
	Tr.set_language(Tr.SOURCE, false)
	ok("чужой текст — как написан: «%s»" % said, WorldPack.shown(name) == name and said == "Привет, Kira! Это мой мир, а не ваш."
			and WorldPack.shown("") == "")


func _on_note(note: String, _color: Color) -> void:
	_notes.append(note)
