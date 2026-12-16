extends ScenarioBase
## Язык игры, этап Л2п (docs/adr/0013-localization.md): Мурград по-английски — домики, жители,
## таблички.
##  * домики жителей: что говорит каждая вещь по E (миска, книжка, кресло со сказкой, наковальня,
##    пульт Зелёнчика, карта, глобус, часы…), подсказки у двери и вещей — без кириллицы;
##  * жители: приветствие с заданием, «чему учу» знакомого жителя, «спасибо» с наградой и новым
##    заданием — без кириллицы, имя жителя — на языке игрока;
##  * таблички «Murgrad →» по дороге к деревне и подсказки к ним — поставленные по-английски;
##  * причины «тут не посадить» — ключи: их переводит тот, кто показывает;
##  * снова по-русски — те же строки, что в начале (книжку на полке выбирает случай — её не сверяем).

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
	finish()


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
		out.append(["talk", String(Village.talk(st, i, Inventory.new())["say"])])
	var known: Array = Village.fresh_state()
	known[1] = [1, 0]
	out.append(["skill", String(Village.talk(known, 1, Inventory.new())["say"])])
	var done: Array = Village.fresh_state()
	var q: Dictionary = Village.quest(0, 0)
	var inv: Inventory = Inventory.new()
	inv.add(int(q["item"]), int(q["need"]))
	out.append(["reward", String(Village.talk(done, 0, inv)["say"])])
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
