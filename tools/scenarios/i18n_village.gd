extends ScenarioBase
## Язык игры, этап Л2п (docs/adr/0013-localization.md): Мурград по-английски — домики, жители,
## таблички.
##  * домики жителей: что говорит каждая вещь по E (миска, книжка, кресло со сказкой, наковальня,
##    пульт Зелёнчика, карта, глобус, часы…), подсказки у двери и вещей — без кириллицы;
##  * жители: приветствие с заданием, «чему учу» знакомого жителя, «спасибо» с наградой и новым
##    заданием — без кириллицы, имя жителя — на языке игрока;
##  * таблички «Murgrad →» по дороге к деревне и подсказки к ним — поставленные по-английски;
##  * причины «тут не посадить» — ключи: их переводит тот, кто показывает;
##  * снова по-русски — те же строки, что в начале (книжку на полке выбирает случай — её не сверяем);
##  * Л3ж: реплики жителей, Звездочёта и садовницы хост собирает ключами (Tr.pack) — одни и те же
##    на любом языке хоста; герой клиента читает их на своём: по-английски без кириллицы.

const EN: String = "en"
## Вещи, которые по E не говорят, а делают: ложатся спать, открывают окно, покупают, дают рыбки.
const SKIP: Array = ["bed", "telescope", "secret"]


func run() -> void:
	player.invuln = 1.0e9
	var ru: Array = _texts()
	var signs_ru: PackedStringArray = _signs()
	Tr.set_language(EN, false)
	var en: Array = _texts()
	var signs: PackedStringArray = _signs()
	Tr.set_language(Tr.SOURCE, false)
	var back: Array = _texts()
	ok("по-русски жители прежние: «%s»" % _first(ru, "talk"), _first(ru, "talk").begins_with("Мур-р, внучек! Ядро опять глючит"))
	var bad: PackedStringArray = PackedStringArray()
	for t in en:
		if has_cyrillic(String(t[1])):
			bad.append("%s: «%s»" % [t[0], t[1]])
	ok("Мурград по-английски: строк %d, без кириллицы" % en.size(), bad.is_empty() and en.size() >= 30, " | ".join(bad.slice(0, 6)))
	var items: PackedStringArray = _all(en, "item")
	ok("вещи в домиках: %d строк, «%s»" % [items.size(), items[0] if not items.is_empty() else ""], items.size() >= 12
			and _all(en, "hint").has("[E] — leave the house"), " | ".join(items.slice(0, 6)))
	var talk: PackedStringArray = _all(en, "talk")
	ok("жители: «%s»" % talk[0], talk[0].begins_with("Purr, little one! The Core is glitching again")
			and talk[0].contains("Bring: ") and _all(en, "skill")[0].begins_with("Meow! I also teach the skill")
			and _all(en, "reward")[0].contains("New task — Bring: "), " | ".join(talk.slice(0, 3)))
	ok("имя жителя — на языке игрока: «%s»" % _first(en, "name"), _first(en, "name") == "Granny Purr")
	var sign_bad: PackedStringArray = PackedStringArray()
	for s in signs:
		if has_cyrillic(s):
			sign_bad.append(s)
	ok("таблички к деревне по-английски: %d, «%s»" % [signs.size(), signs[0] if not signs.is_empty() else ""],
			not signs.is_empty() and sign_bad.is_empty() and (signs[0].begins_with("Murgrad") or signs[0].begins_with("← Murgrad")
			or signs[0].begins_with("↑") or signs[0].begins_with("↓")), " | ".join(sign_bad.slice(0, 4)))
	ok("по-русски таблички прежние: «%s»" % (signs_ru[0] if not signs_ru.is_empty() else ""),
			not signs_ru.is_empty() and signs_ru[0] == "Мурград →" and signs_ru[1].begins_with("До Мурграда ещё "))
	ok("причина «тут не посадить» — по-английски у того, кто показывает: «%s»" % _first(en, "plant"),
			_first(en, "plant") == "Plant in an empty square above the ground")
	ok("снова по-русски — те же строки", back == ru, "%d → %d строк" % [ru.size(), back.size()])
	_replies()
	finish()


## Л3ж: реплику жителя собирает хост, а читает герой клиента — каждый на своём языке.
func _replies() -> void:
	var host_ru: Array = _packs()
	var read_ru: PackedStringArray = _read(host_ru)
	Tr.set_language(EN, false)
	var host_en: Array = _packs()
	var read_en: PackedStringArray = _read(host_ru)
	Tr.set_language(Tr.SOURCE, false)
	var same: bool = host_en.size() == host_ru.size()
	for k in mini(host_en.size(), host_ru.size()):
		same = same and String(host_en[k][1]) == String(host_ru[k][1])
	ok("хост собирает реплики одинаково на любом своём языке: %d" % host_ru.size(), same and host_ru.size() >= 14)
	var bad: PackedStringArray = PackedStringArray()
	for k in read_en.size():
		if has_cyrillic(read_en[k]) or read_en[k] == "":
			bad.append("%s: «%s»" % [host_ru[k][0], read_en[k]])
	ok("реплики хоста по-русски герой клиента читает по-английски: «%s»" % (read_en[0] if not read_en.is_empty() else ""),
			bad.is_empty() and read_en[0].begins_with("Purr, little one!") and read_en[1].begins_with("Granny Purr: Purr, little one!"),
			" | ".join(bad.slice(0, 4)))
	ok("по-русски реплики прежние: «%s»" % (read_ru[0] if not read_ru.is_empty() else ""),
			not read_ru.is_empty() and read_ru[0].begins_with("Мур-р, внучек! Ядро опять глючит")
			and read_ru[1].begins_with("Бабушка Мурлыка: Мур-р, внучек!"))


## Реплики, которые хост шлёт герою клиента: [что, строка ключами]. Имя в уведомлении — как в
## Player.net_talk; Звездочёт и садовница — те же функции, что у Game.
func _packs() -> Array:
	var out: Array = []
	for i in Village.NPCS.size():
		var said: String = String(Village.talk(Village.fresh_state(), i, Inventory.new())["say"])
		out.append(["talk", said])
		out.append(["note", Village.note_pack(i, said)])
	var known: Array = Village.fresh_state()
	known[1] = [1, 0]
	out.append(["skill", String(Village.talk(known, 1, Inventory.new())["say"])])
	var q: Dictionary = Village.quest(0, 0)
	if int(q["need"]) > 1:
		var part: Inventory = Inventory.new()
		part.add(int(q["item"]), int(q["need"]) - 1)
		out.append(["thanks", String(Village.talk(Village.fresh_state(), 0, part)["say"])])
	var full: Inventory = Inventory.new()
	full.add(int(q["item"]), int(q["need"]))
	out.append(["reward", String(Village.talk(Village.fresh_state(), 0, full)["say"])])
	out.append(["gift", Village.gift_line(IDs.I.LIGHT_BUD)])
	var lock: Array = [Game.LOCK_QUEST_OFFER, Game.lock_done_pack(2, 1)]
	for why in [CodeLock.NO_DOOR, CodeLock.CLOSED, CodeLock.NO_KEYS, CodeLock.ONE_KEY]:
		lock.append(CodeLock.hint_key(why))
	for line in lock:
		out.append(["lock", String(line)])
		# Ключ Звездочёта в уведомлении «Имя: реплика» — тоже на языке читающего (Tr.part).
		out.append(["lock note", Village.note_pack(Village.STARGAZER, String(line))])
	out.append(["brew", Game.brew_hint_pack()])
	out.append(["brew note", Village.note_pack(Village.GARDENER, Game.brew_hint_pack())])
	return out


## Что увидит читающий: облачко и уведомление переводят реплику так (Tr.shown).
func _read(packs: Array) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for t in packs:
		out.append(Tr.shown(String(t[1])))
	return out


## Строки домиков и жителей: [что, текст].
func _texts() -> Array:
	var out: Array = []
	for i in Village.NPCS.size():
		var h: VillageHouse = World.house_of(i)
		if h == null:
			continue
		var it: HouseInterior = h.open_interior()
		for x in it.items:
			var kind: String = String(x["kind"])
			if SKIP.has(kind) or CityShop.sells(kind):
				continue
			it._talk_i = 0
			var said: String = it.interact(x, player)
			if said != "" and kind != "shelf":
				out.append(["item", said])
			out.append(["hint", it.hint_at(it.item_pos(x))])
		out.append(["hint", it.hint_at(it.door_spawn())])
		h.close_interior()
	for i in Village.NPCS.size():
		var st: Array = Village.fresh_state()
		out.append(["talk", Tr.shown(String(Village.talk(st, i, Inventory.new())["say"]))])
	var known: Array = Village.fresh_state()
	known[1] = [1, 0]
	out.append(["skill", Tr.shown(String(Village.talk(known, 1, Inventory.new())["say"]))])
	var done: Array = Village.fresh_state()
	var q: Dictionary = Village.quest(0, 0)
	var inv: Inventory = Inventory.new()
	inv.add(int(q["item"]), int(q["need"]))
	out.append(["reward", Tr.shown(String(Village.talk(done, 0, inv)["say"]))])
	out.append(["name", Village.shown_name(0)])
	out.append(["plant", Tr.s(World.plant_denial("apple", Vector2i(World.W / 2, World.H - 3)))])
	return out


## Таблички по дороге к деревне на языке игры: надпись и подсказка. Деревню на время отодвигаем
## подальше от лагеря (у этого сида она в двух шагах — табличек нет), ставим таблички и убираем их.
func _signs() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var keep: Vector2i = World.village_cell
	var before: int = World.village_signs.size()
	World.village_cell = Vector2i(World.W / 2 + 200, keep.y)
	World._place_village_signs()
	for k in range(before, World.village_signs.size()):
		var sign = World.village_signs[k]
		out.append(String(sign.title))
		out.append(String(sign.notice))
		sign.queue_free()
	World.village_signs.resize(before)
	World.village_cell = keep
	return out


func _first(texts: Array, kind: String) -> String:
	for t in texts:
		if String(t[0]) == kind:
			return String(t[1])
	return ""


func _all(texts: Array, kind: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for t in texts:
		if String(t[0]) == kind:
			out.append(String(t[1]))
	return out
