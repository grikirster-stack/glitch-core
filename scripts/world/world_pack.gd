class_name WorldPack
extends RefCounted
## Свой мир сервера (docs/world-packs.md): один JSON-файл описывает карту — рельеф,
## богатство руд, растения, погоду и небо, свои блоки (до 8), рецепты, постройки
## «ASCII-рисунком», жителей с их заданиями, главы журнала и правила (длина суток,
## гравитация, прыжок, урон от падения, опасность ночи, какие мобы есть, стартовый набор).
##
## Файл пишет человек или ЛЛМ (tools/worldsmith): проверка — `--pack-check=файл`
## (ошибки и предупреждения по-русски, сводка мира и картинка-превью), сервер —
## `--server --world=файл`. Клиенты получают тот же текст в приветствии сети и строят
## тот же мир; сейв хранит текст, загрузка применяет его снова.
##
## Без файла всё как раньше: data пустой, геттеры отдают значения по умолчанию.

const FORMAT: String = "glitch-world/1"
## Текст файла длиннее — отказ (по сети он идёт в приветствии).
const MAX_BYTES: int = 48000
const MAX_STRUCT_W: int = 48
const MAX_STRUCT_H: int = 40
const MAX_STRUCTURES: int = 12
## Постройки-машины в рисунке постройки: в legend символ — не блок, а описание
## {"item": "EMBER", "dir": 0, "state": {…}}. В разобранной legend такой символ — число
## MACHINE_BASE − номер описания в списке machines постройки.
const MACHINE_BASE: int = -10
## Клеток с машинами в одной постройке и ключей состояния у одной машины — не больше.
const MAX_STRUCT_MACHINES: int = 48
const MAX_MACHINE_STATE: int = 8
## Какие машины можно рисовать в постройке: логика на лучах, заводной котик и мелочи без
## хозяйства. Сундук — по-прежнему слово "chest" (у него содержимое).
const MACHINES_OK: Array = ["Ember", "ColorGlass", "Shutter", "Lever", "Button", "Plate", "Sensor", "SignalLamp",
		"Piano", "Launcher", "Latch", "Delay", "Blinker", "Dispenser", "Clockwork", "Mirror", "Prism", "Mixer",
		"Counter", "CatBed", "Barrel", "Screen", "Goal", "Hoop", "Oven", "Cauldron", "FlowerLamp"]
## Мячи, которые сосед выкладывает на площадку своей постройки (structures.ball).
const BALLS_OK: Array = ["BALL", "BASKETBALL"]
## Строк в запасе хранителя (keeper.stock): в его сундуке 24 места, остальные — под то, что он
## добудет и что принесут.
const KEEPER_STOCK: int = 22
const MAX_RECIPES: int = 16
const MAX_INTRO: int = 6
## Все края игры (Biomes.ORDER): у каждого мира сервера может быть свой.
const BIOMES_OK: Array = ["meadow", "snow", "mushroom", "city", "mountains", "hell", "forest", "bones"]
const WEATHER_OK: Array = ["auto", "none", "snow", "spores"]
const WHERE_OK: Array = ["none", "surface", "ground", "cave", "deep"]
const PLANT_KINDS: Array = ["sakura", "apple", "bush", "palm", "spruce", "mushroom", "rubber", "wheat", "nest", "cow",
		"boletus"]
const MOBS: Array = ["ninja", "worm", "birds", "giant"]
## Хранитель (раздел keeper): сколько фраз на случай, областей и клеток в них он держит.
const KEEPER_PHRASES: int = 6
const KEEPER_AREAS: int = 8
const KEEPER_AREA_CELLS: int = 4000
## Случаи, на которые у хранителя есть фразы (KeeperRules.DEFAULT_PHRASES — умолчания). Номер
## случая идёт по сети: только дописывать в конец.
## idea — он придумал постройку сам (голова, этап К3г): названия у неё в игре нет.
## dig — блоки кончились, идёт добывать их сам. mine — порода в его шахте кончилась, открывает
## новую рядом. sow — засевает гелем пустоты своих шахт.
## «farm» — с декабря 2026 (Ф4, ничья ферма): у прежней сборки номера нет, она покажет фразу «sow».
const KEEPER_CASES: Array = ["hello", "fix", "tidy", "done", "wait", "patch", "new", "fuel", "idea", "dig", "mine",
		"sow", "farm"]
## Нашивок на грудке (keeper.patches) — не больше: он вышивает их одну за другой.
const KEEPER_PATCHES: int = 12
## Во фразе хранителя — имя того, к кому он обращается (KeeperRules.fill), и название того, что
## он строит (случай new). Других вставок нет.
const KEEPER_NICK: String = "{nick}"
const KEEPER_THING: String = "{thing}"
## Голова соседа (ADR-009, этап К3г): знаков в его характере (keeper.prompt), площадок для
## своих построек (keeper.sites) и блоков, из которых он их строит (keeper.palette), — не больше.
const KEEPER_PROMPT: int = 600
const KEEPER_SITES: int = 6
const KEEPER_PALETTE: int = 10
## Строк в билете порта (keeper.port.ticket) — не больше: список должен помещаться на доске.
const PORT_TICKET_LINES: int = 6

## Применённый мир ({} — обычный).
static var data: Dictionary = {}
## Текст применённого файла (сеть, сейв).
static var text: String = ""
## Свой блок: ключ → номер слота.
static var _slots: Dictionary = {}
## Почему не прочитался файл (read_file).
static var last_error: String = ""
## Путь файла (--world=): процессы биомов вселенной получают тот же.
static var path: String = ""
## Мастерская (ADR-011, Game.creative): опасности выключены поверх правил файла — ночи без
## теней, мобов нет, усталости и урона от падения нет. Ставит Game вместе со своим флагом.
static var peaceful: bool = false


static func active() -> bool:
	return not data.is_empty()


# ------------------------------------------------------------------ ПО УМОЛЧАНИЮ

static func defaults() -> Dictionary:
	return {
		"format": FORMAT, "id": "", "title": "", "author": "", "description": "",
		"lore": {"intro": [], "chapters": []},
		"world": {"biome": "meadow", "height": 44, "hills": 1.0, "caves": 1.0, "tunnels": 4,
				"lava": 1.0, "trees": 1.0, "lakes": 1.0,
				"ores": {"coal": 1.0, "copper": 1.0, "iron": 1.0, "crystal": 1.0, "scrap": 1.0, "sulfur": 1.0},
				"plants": {"density": 1.0, "kinds": []},
				"weather": "auto", "sky": {}, "seed": -1},
		"rules": {"day_length": 1.0, "night_danger": 1.0, "phantoms": true,
				"mobs": {"ninja": true, "worm": true, "birds": true, "giant": true},
				"fall_damage": 1.0, "gravity": 1.0, "jump": 1.0, "regrow": 1.0, "fatigue": 1.0,
				"gifts": true, "starter_kit": null, "starter_extra": []},
		"blocks": [], "recipes": [], "npcs": [], "structures": [],
		# Хранитель мира (docs/adr/0009-living-universe.md): {} — хранителя нет.
		"keeper": {},
		# Перфокарты хозяина мира (docs/clockwork.md): [{name, tape, by}] — первые в «Картах
		# этого мира» у пульта заводного котика.
		"cards": [],
	}


# ------------------------------------------------------------------ ГЕТТЕРЫ (без файла — 1.0)

static func _num(sect: String, key: String, def: float) -> float:
	if data.is_empty():
		return def
	return float((data.get(sect, {}) as Dictionary).get(key, def))


static func gravity() -> float:
	return _num("rules", "gravity", 1.0)


static func jump() -> float:
	return _num("rules", "jump", 1.0)


static func fall_damage() -> float:
	return 0.0 if peaceful else _num("rules", "fall_damage", 1.0)


## Усталость (Balance.FATIGUE_*): 0 — котики не устают, 2 — устают вдвое быстрее.
static func fatigue() -> float:
	return 0.0 if peaceful else _num("rules", "fatigue", 1.0)


static func day_length() -> float:
	return _num("rules", "day_length", 1.0)


static func night_danger() -> float:
	if peaceful or (not data.is_empty() and not bool(data["rules"]["phantoms"])):
		return 0.0
	return _num("rules", "night_danger", 1.0)


## Спокойные ночи: ни теней, ни ниндзя, ни большой птицы. Красный отсчёт «НОЧЬ ЧЕРЕЗ» в таком мире
## пугал бы зря («Космосклон», «Резиновый лес», «Заводной двор»).
static func calm_nights() -> bool:
	return night_danger() <= 0.0 and not mob_on("ninja") and not mob_on("birds")


static func regrow() -> float:
	return _num("rules", "regrow", 1.0)


## Подарки рассвета (Perks, docs/adr/0021-dawn-gift.md): false — в этом мире их нет
## (паркур, головоломка, «честный» сервер). Без файла и без ключа — есть.
static func gifts() -> bool:
	return data.is_empty() or bool((data.get("rules", {}) as Dictionary).get("gifts", true))


static func mob_on(kind: String) -> bool:
	if peaceful:
		return false
	if data.is_empty():
		return true
	var mobs: Dictionary = (data.get("rules", {}) as Dictionary).get("mobs", {})
	return bool(mobs.get(kind, true))


static func gen(key: String, def: float) -> float:
	return _num("world", key, def)


static func ore(kind: String) -> float:
	if data.is_empty():
		return 1.0
	return float((data["world"]["ores"] as Dictionary).get(kind, 1.0))


## Базовый биом мира файла ("" — нет файла).
static func biome() -> String:
	return String(data["world"]["biome"]) if not data.is_empty() else ""


## Можно ли миру из сохранения жить дальше по другому файлу мира. old_text — файл, по
## которому мир строился (копия лежит в сохранении; "" — обычный мир без файла), new_text —
## файл, с которым запущен сервер. "" — можно, иначе причина словами.
## Мир остаётся тем же, только если генератор строит его так же: край и рельеф (раздел world,
## кроме сида) и свои блоки (blocks) — прежние. Правила, тексты, жители, рецепты, постройки и
## хранитель с портом меняться могут: так в живой мир дописывают соседа.
static func upgrade_blocker(old_text: String, new_text: String) -> String:
	if new_text == "":
		return "файла мира нет"
	var fresh: Dictionary = parse(new_text)
	if not bool(fresh["ok"]):
		return "в файле мира ошибки"
	var was: Dictionary = defaults()
	if old_text != "":
		var old: Dictionary = parse(old_text)
		if not bool(old["ok"]):
			return "копия файла мира в сохранении не читается"
		was = old["pack"]
	var now: Dictionary = fresh["pack"]
	var land_was: Dictionary = (was["world"] as Dictionary).duplicate(true)
	var land_now: Dictionary = (now["world"] as Dictionary).duplicate(true)
	land_was.erase("seed")
	land_now.erase("seed")
	if var_to_str(land_was) != var_to_str(land_now):
		return "край или рельеф другие (раздел world)"
	if var_to_str(was["blocks"]) != var_to_str(now["blocks"]):
		return "свои блоки другие (раздел blocks)"
	return ""


## Сид генератора из файла мира (world.seed); −1 — не задан (сид случайный или из --seed=).
static func world_seed() -> int:
	return int(data["world"].get("seed", -1)) if not data.is_empty() else -1


## Погода: "snow", "spores", "none" или "" — по биому.
static func weather() -> String:
	if data.is_empty():
		return ""
	var w: String = String(data["world"]["weather"])
	return "" if w == "auto" else w


## Небо файла: {day: [верх, горизонт], dusk, night, far: [дальний, ближний]} или {}.
static func sky() -> Dictionary:
	return data["world"]["sky"] if not data.is_empty() else {}


## Растения генератора: виды (пусто — по биому) и множитель числа.
static func plant_kinds() -> Array:
	return data["world"]["plants"]["kinds"] if not data.is_empty() else []


static func plant_density() -> float:
	return float(data["world"]["plants"]["density"]) if not data.is_empty() else 1.0


static func intro() -> Array:
	return data["lore"]["intro"] if not data.is_empty() else []


## Своя глава журнала i: {title, text} или {}.
static func chapter(i: int) -> Dictionary:
	if data.is_empty():
		return {}
	var ch: Array = data["lore"]["chapters"]
	return ch[i] if i >= 0 and i < ch.size() else {}


static func title() -> String:
	return String(data.get("title", "")) if not data.is_empty() else ""


## Текст файла мира на языке игрока (ADR-013, «Миры»). Строки наших миров лежат в каталоге — их
## собирает tools/i18n/extract.py из worlds/*.json; строка чужого файла мира, которой в каталоге
## нет, остаётся как написана. Файл мира сервер шлёт клиенту как есть, и переводит тот, кто
## показывает. Ключи — название постройки в уставе, сохранении и хронике, имя соседа в хронике,
## «не слушать» и карточке созвездия — остаются русскими: ими сравнивают, а не показывают.
static func shown(text: String) -> String:
	return Tr.s(text) if text != "" else ""


## Название мира на языке игрока.
static func shown_title() -> String:
	return shown(title())


# ------------------------------------------------------------------ КЛЮЧИ ПРЕДМЕТОВ И БЛОКОВ

## Предмет по ключу файла: "STONE", "APPLE", "custom:<ключ своего блока>". −1 — нет такого.
static func item_id(key: String, slots = null) -> int:
	var sl: Dictionary = slots if slots != null else _slots
	var k: String = key.strip_edges()
	if k.begins_with("custom:"):
		var s: int = int(sl.get(k.substr(7), -1))
		return IDs.I.CUSTOM_0 + s if s >= 0 else -1
	var i: int = IDs.I.keys().find(k.to_upper())
	if i <= 0 or (i >= IDs.I.CUSTOM_0 and i <= IDs.I.CUSTOM_7):
		return -1
	if DB.item_legacy(i):
		return -1
	return i


## Блок по ключу: "STONE", "GLASS", "custom:<ключ>"; "air" — воздух. −1 — нет такого.
static func tile_id(key: String, slots = null) -> int:
	var sl: Dictionary = slots if slots != null else _slots
	var k: String = key.strip_edges()
	if k.to_lower() == "air":
		return IDs.T.AIR
	if k.begins_with("custom:"):
		var s: int = int(sl.get(k.substr(7), -1))
		return IDs.T.CUSTOM_0 + s if s >= 0 else -1
	var i: int = IDs.T.keys().find(k.to_upper())
	if i < 0 or (i >= IDs.T.CUSTOM_0 and i <= IDs.T.CUSTOM_7):
		return -1
	if i in [IDs.T.BEDROCK, IDs.T.RELAY_CORE, IDs.T.AIRLOCK, IDs.T.AIRLOCK_OPEN]:
		return -1
	return i


# ------------------------------------------------------------------ РАЗБОР И ПРОВЕРКА

## Разобрать и проверить текст файла. {ok, pack, errors, warnings}: pack — нормализованный
## (числа в пределах, ключи — в id), errors — почему нельзя, warnings — что поправлено.
static func parse(src: String) -> Dictionary:
	var errors: Array = []
	var warns: Array = []
	if src.to_utf8_buffer().size() > MAX_BYTES:
		errors.append("файл больше %d байт" % MAX_BYTES)
		return {"ok": false, "pack": {}, "errors": errors, "warnings": warns}
	var j: JSON = JSON.new()
	if j.parse(src) != OK:
		errors.append("JSON: строка %d: %s" % [j.get_error_line(), j.get_error_message()])
		return {"ok": false, "pack": {}, "errors": errors, "warnings": warns}
	if not (j.data is Dictionary):
		errors.append("корень файла — не объект {}")
		return {"ok": false, "pack": {}, "errors": errors, "warnings": warns}
	var src_d: Dictionary = j.data
	var p: Dictionary = defaults()
	if String(src_d.get("format", "")) != FORMAT:
		warns.append("format: ждали «%s»" % FORMAT)
	for k in src_d.keys():
		if not p.has(k):
			warns.append("неизвестный раздел «%s» — пропущен" % k)
	for k in ["id", "title", "author", "description"]:
		p[k] = _str(src_d.get(k, ""), 80 if k != "description" else 400)
	if String(p["id"]) == "":
		p["id"] = _slug(String(p["title"]))
	if String(p["title"]) == "":
		errors.append("нужно название мира: title")
	_parse_lore(src_d.get("lore", {}), p, warns)
	_parse_world(src_d.get("world", {}), p, warns)
	_parse_blocks(src_d.get("blocks", []), p, errors, warns)
	var slots: Dictionary = {}
	for k in (p["blocks"] as Array).size():
		slots[String(p["blocks"][k]["key"])] = k
	_parse_rules(src_d.get("rules", {}), p, slots, errors, warns)
	_parse_recipes(src_d.get("recipes", []), p, slots, errors, warns)
	_parse_npcs(src_d.get("npcs", []), p, slots, errors)
	_parse_structures(src_d.get("structures", []), p, slots, errors, warns)
	_parse_keeper(src_d.get("keeper", null), p, slots, errors, warns)
	_parse_cards(src_d.get("cards", []), p, errors)
	return {"ok": errors.is_empty(), "pack": p, "errors": errors, "warnings": warns}


## Перфокарты хозяина мира: [{"name": "Лестница", "tape": "повтори 6 если вверх иначе шаг
## конец конец"}, …]. Лента — словами, как у пульта в постройке; автор карты — сосед мира, а
## нет соседа — автор файла.
static func _parse_cards(v, p: Dictionary, errors: Array) -> void:
	var out: Array = []
	var by: String = String((p.get("keeper", {}) as Dictionary).get("name", ""))
	if by == "":
		by = String(p.get("author", ""))
	for e in _arr(v):
		var where: String = "cards[%d]" % out.size()
		if out.size() >= ClockworkCards.PACK_MAX:
			errors.append("cards: карт больше %d" % ClockworkCards.PACK_MAX)
			break
		if not (e is Dictionary) or not ((e as Dictionary).get("tape", null) is String):
			errors.append("%s: карта — {\"name\": название, \"tape\": \"шаг шаг кругом\"}" % where)
			continue
		var name: String = _str((e as Dictionary).get("name", ""), ClockworkCards.NAME_MAX)
		if name == "":
			errors.append("%s: у карты нет названия (name)" % where)
			continue
		var read: Array = ClockworkConsole.words_to_tape(String(e["tape"]))
		var cells: Array = read[0]
		if String(read[1]) != "":
			errors.append("%s «%s» — лента: нет команды «%s» (есть: %s)" % [where, name, String(read[1]),
					ClockworkConsole.words_text()])
			continue
		if cells.is_empty() or cells.size() > Balance.CLOCKWORK_TAPE:
			errors.append("%s «%s» — лента: клеток %d, а нужно от 1 до %d" % [where, name, cells.size(), Balance.CLOCKWORK_TAPE])
			continue
		var blocks: Dictionary = ClockworkConsole.parse(PackedByteArray(cells))
		if int(blocks["why"]) != ClockworkConsole.Why.NONE:
			errors.append("%s «%s» — лента: %s (клетка %d)" % [where, name, ClockworkConsole.WHY_TEXT[int(blocks["why"])],
					int(blocks["at"]) + 1])
			continue
		out.append({"tape": cells, "by": by.left(ClockworkCards.BY_MAX), "name": name})
	p["cards"] = out


static func _parse_lore(v, p: Dictionary, warns: Array) -> void:
	if not (v is Dictionary):
		return
	var intro: Array = []
	for s in _arr(v.get("intro", [])):
		if intro.size() >= MAX_INTRO:
			warns.append("lore.intro: больше %d строк — лишние пропущены" % MAX_INTRO)
			break
		intro.append(_str(s, 160))
	p["lore"]["intro"] = intro
	var chs: Array = []
	for c in _arr(v.get("chapters", [])):
		if chs.size() >= 9:
			warns.append("lore.chapters: глав журнала 9 — лишние пропущены")
			break
		if c is Dictionary:
			chs.append({"title": _str(c.get("title", ""), 40), "text": _str(c.get("text", ""), 700)})
	p["lore"]["chapters"] = chs


static func _parse_world(v, p: Dictionary, warns: Array) -> void:
	if not (v is Dictionary):
		return
	var w: Dictionary = p["world"]
	var b: String = String(v.get("biome", "meadow"))
	if not BIOMES_OK.has(b):
		warns.append("world.biome «%s»: можно %s — взят meadow" % [b, ", ".join(BIOMES_OK)])
		b = "meadow"
	w["biome"] = b
	w["height"] = int(_clamp(v, "height", 44.0, 24.0, 90.0, warns, "world"))
	for k in [["hills", 0.0, 3.0], ["caves", 0.0, 2.0], ["lava", 0.0, 2.0], ["trees", 0.0, 3.0], ["lakes", 0.0, 3.0]]:
		w[k[0]] = _clamp(v, k[0], 1.0, k[1], k[2], warns, "world")
	w["tunnels"] = int(_clamp(v, "tunnels", 4.0, 0.0, 8.0, warns, "world"))
	var ores = v.get("ores", {})
	if ores is Dictionary:
		for k2 in w["ores"].keys():
			w["ores"][k2] = _clamp(ores, k2, 1.0, 0.0, 3.0, warns, "world.ores")
	var pl = v.get("plants", {})
	if pl is Dictionary:
		w["plants"]["density"] = _clamp(pl, "density", 1.0, 0.0, 3.0, warns, "world.plants")
		var kinds: Array = []
		for kk in _arr(pl.get("kinds", [])):
			if PLANT_KINDS.has(String(kk)):
				kinds.append(String(kk))
			else:
				warns.append("world.plants.kinds: «%s» — нет такого (есть %s)" % [kk, ", ".join(PLANT_KINDS)])
		w["plants"]["kinds"] = kinds
	var we: String = String(v.get("weather", "auto"))
	w["weather"] = we if WEATHER_OK.has(we) else "auto"
	# Сид генератора: автор подобрал его под свои постройки (деревня встаёт по сиду и может
	# занять их место — `--pack-check` покажет «сдвинута»). Флаг --seed= главнее.
	if v.has("seed"):
		var sd = v["seed"]
		if (sd is int or sd is float) and float(sd) >= 0.0 and float(sd) <= 2147483647.0 and is_equal_approx(float(sd), roundf(float(sd))):
			w["seed"] = int(sd)
		else:
			warns.append("world.seed: нужно целое число 0…2147483647 — сид будет случайным")
	var sky = v.get("sky", {})
	if sky is Dictionary and not sky.is_empty():
		var out: Dictionary = {}
		for ph in ["day", "dusk", "night", "far"]:
			var pair: Array = _arr(sky.get(ph, []))
			if pair.size() == 2 and _is_color(pair[0]) and _is_color(pair[1]):
				out[ph] = [Color(String(pair[0])), Color(String(pair[1]))]
			elif sky.has(ph):
				warns.append("world.sky.%s: нужно два цвета \"#RRGGBB\"" % ph)
		if out.has("day") and out.has("dusk") and out.has("night"):
			if not out.has("far"):
				out["far"] = [(out["day"][0] as Color).lerp(out["day"][1], 0.5), (out["day"][0] as Color).darkened(0.15)]
			w["sky"] = out
		else:
			warns.append("world.sky: нужны day, dusk и night — небо по биому")


static func _parse_blocks(v, p: Dictionary, errors: Array, warns: Array) -> void:
	var out: Array = []
	for b in _arr(v):
		if out.size() >= DB.CUSTOM_SLOTS:
			warns.append("blocks: своих блоков не больше %d — лишние пропущены" % DB.CUSTOM_SLOTS)
			break
		if not (b is Dictionary):
			continue
		var key: String = _slug(String(b.get("key", "")))
		if key == "":
			errors.append("blocks[%d]: нужен key (латиница, цифры, _)" % out.size())
			continue
		var cols: Array = []
		for c in _arr(b.get("colors", [])):
			if _is_color(c):
				cols.append(Color(String(c)))
		if cols.is_empty():
			errors.append("blocks «%s»: colors — 1–3 цвета \"#RRGGBB\" (основа, тень, блик)" % key)
			continue
		if cols.size() < 2:
			cols.append((cols[0] as Color).darkened(0.3))
		if cols.size() < 3:
			cols.append((cols[0] as Color).lightened(0.3))
		var pat: String = String(b.get("pattern", "plain"))
		if not DB.CUSTOM_PATTERNS.has(pat):
			warns.append("blocks «%s»: pattern «%s» — нет такого (есть %s), взят plain" % [key, pat, ", ".join(DB.CUSTOM_PATTERNS)])
			pat = "plain"
		var g = b.get("gen", {})
		var where: String = String(g.get("where", "none")) if g is Dictionary else "none"
		if not WHERE_OK.has(where):
			warns.append("blocks «%s»: gen.where «%s» — можно %s" % [key, where, ", ".join(WHERE_OK)])
			where = "none"
		out.append({"key": key, "name": _str(b.get("name", key), 32), "colors": cols.slice(0, 3), "pattern": pat,
				"hard": _clamp(b, "hard", 1.0, 0.2, 6.0, warns, "blocks." + key),
				"light": _clamp(b, "light", 0.0, 0.0, 1.0, warns, "blocks." + key),
				"solid": bool(b.get("solid", true)), "bouncy": bool(b.get("bouncy", false)),
				"slippery": bool(b.get("slippery", false)),
				"gen": {"where": where, "chance": _clamp(g if g is Dictionary else {}, "chance", 0.02, 0.0, 0.3, warns, "blocks." + key)}})
	p["blocks"] = out


static func _parse_rules(v, p: Dictionary, slots: Dictionary, errors: Array, warns: Array) -> void:
	if not (v is Dictionary):
		return
	var r: Dictionary = p["rules"]
	for k in [["day_length", 0.25, 4.0], ["night_danger", 0.0, 3.0], ["fall_damage", 0.0, 3.0],
			["gravity", 0.3, 2.0], ["jump", 0.5, 2.0], ["regrow", 0.25, 4.0], ["fatigue", 0.0, 3.0]]:
		r[k[0]] = _clamp(v, k[0], 1.0, k[1], k[2], warns, "rules")
	r["phantoms"] = bool(v.get("phantoms", true))
	r["gifts"] = bool(v.get("gifts", true))
	var mobs = v.get("mobs", {})
	if mobs is Dictionary:
		for m in MOBS:
			r["mobs"][m] = bool(mobs.get(m, true))
	if v.has("starter_kit"):
		r["starter_kit"] = _items(v["starter_kit"], slots, errors, "rules.starter_kit", 12)
	r["starter_extra"] = _items(v.get("starter_extra", []), slots, errors, "rules.starter_extra", 8)


static func _parse_recipes(v, p: Dictionary, slots: Dictionary, errors: Array, warns: Array) -> void:
	var out: Array = []
	for r in _arr(v):
		if out.size() >= MAX_RECIPES:
			warns.append("recipes: не больше %d — лишние пропущены" % MAX_RECIPES)
			break
		if not (r is Dictionary):
			continue
		var oid: int = item_id(String(r.get("out", "")), slots)
		if oid < 0:
			errors.append("recipes: out «%s» — нет такого предмета" % r.get("out", ""))
			continue
		var ins: Dictionary = {}
		for pair in _items(r.get("in", []), slots, errors, "recipes «%s».in" % r.get("out", ""), 4):
			ins[int(pair[0])] = int(ins.get(int(pair[0]), 0)) + int(pair[1])
		if ins.is_empty():
			errors.append("recipes «%s»: in — список [[\"ПРЕДМЕТ\", сколько], …]" % r.get("out", ""))
			continue
		out.append({"out": oid, "amount": clampi(int(r.get("count", 1)), 1, 99), "in": ins})
	p["recipes"] = out


static func _parse_npcs(v, p: Dictionary, slots: Dictionary, errors: Array) -> void:
	var out: Array = []
	for n in _arr(v):
		if not (n is Dictionary):
			continue
		var i: int = int(n.get("i", -1))
		if i < 0 or i >= Village.NPCS.size():
			errors.append("npcs: i — номер жителя 0..%d" % (Village.NPCS.size() - 1))
			continue
		var o: Dictionary = {"i": i}
		for k in ["name", "role", "hello", "thanks"]:
			if n.has(k):
				o[k] = _str(n[k], 28 if k == "name" else 160)
		if n.has("quests"):
			var q: Array = _items(n["quests"], slots, errors, "npcs[%d].quests" % i, 6)
			if not q.is_empty():
				o["quests"] = q
		if n.has("rewards"):
			var rw: Array = _items(n["rewards"], slots, errors, "npcs[%d].rewards" % i, 6)
			if not rw.is_empty():
				o["rewards"] = rw
		var look = n.get("look", null)
		if look is Array and look.size() == 4:
			o["look"] = [clampi(int(look[0]), 0, 15), clampi(int(look[1]), 4, 7), clampi(int(look[2]), 0, 4),
					clampi(int(look[3]), 0, 3)]
		out.append(o)
	p["npcs"] = out


static func _parse_structures(v, p: Dictionary, slots: Dictionary, errors: Array, warns: Array) -> void:
	var out: Array = []
	for s in _arr(v):
		if out.size() >= MAX_STRUCTURES:
			warns.append("structures: не больше %d — лишние пропущены" % MAX_STRUCTURES)
			break
		if not (s is Dictionary):
			continue
		var nm: String = _str(s.get("name", "постройка %d" % (out.size() + 1)), 40)
		var rows: Array = []
		for r in _arr(s.get("rows", [])):
			rows.append(String(r))
		if rows.is_empty() or rows.size() > MAX_STRUCT_H:
			errors.append("structures «%s»: rows — 1..%d строк" % [nm, MAX_STRUCT_H])
			continue
		var wmax: int = 0
		for r2 in rows:
			wmax = maxi(wmax, String(r2).length())
		if wmax > MAX_STRUCT_W:
			errors.append("structures «%s»: строка длиннее %d символов" % [nm, MAX_STRUCT_W])
			continue
		var legend: Dictionary = {}
		var machines: Array = []
		var lg = s.get("legend", {})
		if lg is Dictionary:
			for ch in lg.keys():
				if String(ch).length() != 1:
					errors.append("structures «%s»: в legend ключ «%s» — один символ" % [nm, ch])
					continue
				if lg[ch] is Dictionary:
					# Машина: огонёк, плитка, пульт заводного котика… (MACHINES_OK).
					var spec: Dictionary = _machine_spec(lg[ch], slots, errors, "structures «%s»: legend «%s»" % [nm, ch])
					if not spec.is_empty():
						legend[String(ch)] = MACHINE_BASE - machines.size()
						machines.append(spec)
					continue
				var val: String = String(lg[ch])
				if val == "keep":
					legend[String(ch)] = -2
				elif val == "chest":
					legend[String(ch)] = -3
				else:
					var tid: int = tile_id(val, slots)
					if tid < 0:
						errors.append("structures «%s»: legend «%s» = «%s» — нет такого блока" % [nm, ch, val])
						continue
					legend[String(ch)] = tid
		# Символы без легенды: пробел — «не трогать», точка — воздух.
		var unknown: Dictionary = {}
		for r3 in rows:
			for c in String(r3):
				if not legend.has(c) and c != " " and c != ".":
					unknown[c] = true
		if not unknown.is_empty():
			errors.append("structures «%s»: символы без legend: %s" % [nm, "".join(PackedStringArray(unknown.keys()))])
			continue
		var machine_cells: int = 0
		for r4 in rows:
			for c2 in String(r4):
				if int(legend.get(c2, 0)) <= MACHINE_BASE:
					machine_cells += 1
		if machine_cells > MAX_STRUCT_MACHINES:
			errors.append("structures «%s»: машин в рисунке %d — не больше %d" % [nm, machine_cells, MAX_STRUCT_MACHINES])
			continue
		var place: String = String(s.get("place", "ground"))
		if not ["ground", "sky", "underground"].has(place):
			warns.append("structures «%s»: place «%s» — можно ground, sky, underground" % [nm, place])
			place = "ground"
		var ball: int = IDs.I.NONE
		if s.has("ball"):
			if BALLS_OK.has(s["ball"]):
				ball = item_id(String(s["ball"]), slots)
			else:
				errors.append("structures «%s»: ball — мяч площадки: %s" % [nm, ", ".join(PackedStringArray(BALLS_OK))])
		out.append({"name": nm, "x": clampi(int(s.get("x", 40)), -300, 300), "place": place, "ball": ball,
				"depth": clampi(int(s.get("depth", 12)), 0, 60),
				"ground": clampi(int(s.get("ground", 0)), 0, 160), "rows": rows, "legend": legend,
				"machines": machines,
				"chest": _items(s.get("chest", []), slots, errors, "structures «%s».chest" % nm, 8)})
	p["structures"] = out


## Описание машины в legend постройки: {"item": ключ предмета-постройки, "dir": 0..7,
## "state": {ключ: значение}} → {kind, item, dir, state}; {} — описание кривое (ошибка в errors).
##   dir — «поворот» машины: у огонька — куда светит (0 — вправо, 1 — вниз, 2 — влево, 3 —
##   вверх), у мигалки и задержки — номер такта, у пианино — нота, у пульта — сторона котика;
##   state — те же ключи, что машина пишет в сохранение (color у огонька, filter у стекла,
##   on у рычага, mode у заслонки, tape, slow и want у пульта): значения проверяет сама
##   машина, как при загрузке мира. Ленту пульта можно писать словами: "шаг шаг кругом жди";
##   образец груза (want) — ключом предмета: "COAL". Пульту без want записывается «образца
##   нет»: игрок показал котику соседа свой образец — сосед его снимет.
static func _machine_spec(v: Dictionary, slots: Dictionary, errors: Array, where: String) -> Dictionary:
	var key: String = String(v.get("item", ""))
	var id: int = item_id(key, slots)
	var place: String = DB.item_place(id) if id >= 0 else ""
	var kind: String = place.substr(8) if place.begins_with("machine:") else ""
	if kind == "" or not MACHINES_OK.has(kind):
		errors.append("%s — «%s» нельзя нарисовать в постройке (можно предметы: %s)" % [where, key, ", ".join(PackedStringArray(machine_keys()))])
		return {}
	var state: Dictionary = {}
	var raw = v.get("state", {})
	if raw is Dictionary:
		for k in raw.keys():
			var name: String = String(k)
			var val = raw[k]
			if state.size() >= MAX_MACHINE_STATE or not name.is_valid_identifier() or name.begins_with("_") \
					or ["kind", "cell", "permanent", "hp", "max_hp"].has(name):
				errors.append("%s — ключ состояния «%s» не годится" % [where, name])
				return {}
			if name == "tape" and val is String:
				# Лента словами: «возьми шаг шаг положи», блоки — «повтори 3 шаг конец».
				var read: Array = ClockworkConsole.words_to_tape(String(val))
				var cells: Array = read[0]
				if String(read[1]) != "":
					errors.append("%s — лента: нет команды «%s» (есть: %s)" % [where, String(read[1]),
							ClockworkConsole.words_text()])
					return {}
				if cells.size() > Balance.CLOCKWORK_TAPE:
					errors.append("%s — лента: %d клеток, а помещается %d" % [where, cells.size(), Balance.CLOCKWORK_TAPE])
					return {}
				# Блоки должны сходиться: иначе котик ленту не поймёт и не тронется с места.
				var blocks: Dictionary = ClockworkConsole.parse(PackedByteArray(cells))
				if int(blocks["why"]) != ClockworkConsole.Why.NONE:
					errors.append("%s — лента: %s (клетка %d)" % [where, ClockworkConsole.WHY_TEXT[int(blocks["why"])],
							int(blocks["at"]) + 1])
					return {}
				val = cells
			if name == "want" and val is String:
				# Образец груза пульта — ключом предмета, как в остальном файле.
				var want: int = item_id(String(val), slots)
				if want < 0 or not ClockworkConsole.can_want(want):
					errors.append("%s — образец груза: нет предмета «%s»" % [where, String(val)])
					return {}
				val = want
			if val is Array:
				var nums: Array = []
				for x in val:
					if not (x is int or x is float) or nums.size() >= 32:
						errors.append("%s — «%s»: список — до 32 чисел" % [where, name])
						return {}
					nums.append(int(x))
				state[name] = nums
			elif val is bool or val is int:
				state[name] = val
			elif val is float:
				state[name] = int(val) if is_equal_approx(val, roundf(val)) else val
			elif val is String:
				state[name] = String(val).substr(0, 64)
			else:
				errors.append("%s — «%s»: значение — число, да/нет, строка или список чисел" % [where, name])
				return {}
	elif raw != null:
		errors.append("%s — state: нужен объект {ключ: значение}" % where)
		return {}
	if kind == "Clockwork" and not state.has("want"):
		state["want"] = IDs.I.NONE
	return {"kind": kind, "item": id, "dir": clampi(int(v.get("dir", 0)), 0, 7), "state": state}


## Ключи предметов, которые можно нарисовать машиной в постройке (справка, сообщения).
static func machine_keys() -> Array:
	var out: Array = []
	for id in DB.item_defs.keys():
		var place: String = DB.item_place(int(id))
		if place.begins_with("machine:") and MACHINES_OK.has(place.substr(8)):
			out.append(IDs.I.keys()[int(id)])
	return out


## Хранитель мира — устав (docs/adr/0009-living-universe.md, docs/world-packs.md): котик,
## который держит постройки файла и названные области в порядке. Раздела нет — хранителя нет.
##   name — имя; look — [окрас, голова, одёжка, за спиной], как у жителей;
##   x — где его пост: сдвиг от центра мира (нет — у первой его постройки); at — точная
##   клетка поста [x, y] для мира из сохранения;
##   keeps — имена построек structures, которые он держит (пусто — все);
##   areas — области мира, которые он держит такими, какими застал: [{name, rect: [x, y, w, h]}];
##   pace — блоков в секунду; carry — блоков за ходку;
##   stock — стартовый запас его сундука: выдаётся один раз (и ещё раз, когда вырос номер
##   запаса kit); бесплатного подвоза нет — остальное он добывает сам;
##   phrases — что он говорит: hello, fix, tidy, done, wait;
##   port — порт котолётов, который он держит (_parse_port);
##   prompt, sites, site, palette, rest — что он строит сам (_parse_head).
static func _parse_keeper(v, p: Dictionary, slots: Dictionary, errors: Array, warns: Array) -> void:
	p["keeper"] = {}
	if v == null:
		return
	if not (v is Dictionary):
		errors.append("keeper: нужен объект {}")
		return
	var nm: String = _str(v.get("name", ""), 24)
	if nm == "":
		errors.append("keeper: нужно имя хранителя — name")
		return
	var k: Dictionary = {"name": nm, "look": [0, 4, 2, 0], "x": null, "keeps": [], "areas": [],
			"pace": _clamp(v, "pace", 1.0, 0.25, 4.0, warns, "keeper"),
			"carry": int(_clamp(v, "carry", 8.0, 1.0, 24.0, warns, "keeper")),
			"stock": _keeper_stock(v.get("stock", []), slots, errors),
			"kit": int(_clamp(v, "kit", 0.0, 0.0, 99.0, warns, "keeper")), "phrases": {}}
	if v.has("supply"):
		warns.append("keeper.supply больше не работает: бесплатного подвоза нет — блоки сосед добывает сам или ждёт, пока их принесут; уберите ключ")
	var look = v.get("look", null)
	if look is Array and look.size() == 4:
		k["look"] = [clampi(int(look[0]), 0, 15), clampi(int(look[1]), 4, 7), clampi(int(look[2]), 0, 4),
				clampi(int(look[3]), 0, 3)]
	elif look != null:
		warns.append("keeper.look: нужно четыре числа [окрас, голова, одёжка, за спиной] — взят вид по умолчанию")
	if v.has("x"):
		k["x"] = int(_clamp(v, "x", 0.0, -300.0, 300.0, warns, "keeper"))
	# Точная клетка поста — для мира, который живёт в сохранении: рельеф там уже не от сида.
	var at = v.get("at", null)
	if at is Array and at.size() == 2:
		k["at"] = [maxi(0, int(at[0])), maxi(0, int(at[1]))]
	elif at != null:
		warns.append("keeper.at: нужна клетка [x, y] — пропущено")
	# Постройки, которые он держит: только те, что есть в этом же файле.
	var known: Array = []
	for s in p["structures"]:
		known.append(String(s["name"]))
	for raw in _arr(v.get("keeps", [])):
		var key: String = _str(raw, 40)
		if not known.has(key):
			errors.append("keeper.keeps: «%s» — нет такой постройки в structures (есть: %s)" % [key,
					", ".join(PackedStringArray(known)) if not known.is_empty() else "ни одной"])
		elif not (k["keeps"] as Array).has(key):
			(k["keeps"] as Array).append(key)
	# Области: прямоугольники в клетках мира, которые он держит такими, какими застал.
	var cells: int = 0
	for a in _arr(v.get("areas", [])):
		if (k["areas"] as Array).size() >= KEEPER_AREAS:
			warns.append("keeper.areas: не больше %d — лишние пропущены" % KEEPER_AREAS)
			break
		var r = a.get("rect", null) if a is Dictionary else null
		if not (r is Array) or r.size() != 4:
			errors.append("keeper.areas: область — {\"name\": …, \"rect\": [x, y, ширина, высота]}")
			continue
		var an: String = _str(a.get("name", "область %d" % ((k["areas"] as Array).size() + 1)), 40)
		var rect: Rect2i = Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3]))
		if rect.size.x < 1 or rect.size.y < 1 or rect.position.x < 0 or rect.position.y < 0:
			errors.append("keeper.areas «%s»: клетки и размеры — не меньше нуля, ширина и высота — от 1" % an)
			continue
		cells += rect.get_area()
		if cells > KEEPER_AREA_CELLS:
			errors.append("keeper.areas: в областях больше %d клеток — хранителю столько не удержать" % KEEPER_AREA_CELLS)
			break
		(k["areas"] as Array).append({"name": an, "rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y]})
	# Библиотека «на вырост» (ADR-009 § 5): постройки файла, которых в мире сначала нет, — он
	# соберёт их сам, по блоку, одну за другой: следующую — через library_days смен после того,
	# как закончил предыдущую. Их он держит всегда.
	k["library"] = []
	for raw in _arr(v.get("library", [])):
		var lib_key: String = _str(raw, 40)
		if not known.has(lib_key):
			errors.append("keeper.library: «%s» — нет такой постройки в structures (есть: %s)" % [lib_key,
					", ".join(PackedStringArray(known)) if not known.is_empty() else "ни одной"])
		elif not (k["library"] as Array).has(lib_key):
			(k["library"] as Array).append(lib_key)
			if not (k["keeps"] as Array).is_empty() and not (k["keeps"] as Array).has(lib_key):
				(k["keeps"] as Array).append(lib_key)
	k["library_days"] = int(_clamp(v, "library_days", 3.0, 1.0, 30.0, warns, "keeper"))
	k["port"] = _parse_port(v.get("port", null), slots, errors, warns)
	k["patches"] = _parse_patches(v, nm, errors, warns)
	_parse_head(v, k, p, slots, errors, warns)
	if (k["keeps"] as Array).is_empty() and (k["areas"] as Array).is_empty() and known.is_empty() \
			and (k["port"] as Dictionary).is_empty():
		warns.append("keeper: держать нечего — в файле нет ни построек (structures), ни областей (keeper.areas), ни порта (keeper.port)")
	# Фразы: только строки, не длиннее облачка; чего нет — скажет словами по умолчанию.
	var ph = v.get("phrases", {})
	if ph is Dictionary:
		for case in ph.keys():
			if not KEEPER_CASES.has(String(case)):
				warns.append("keeper.phrases: «%s» — нет такого случая (есть: %s)" % [case, ", ".join(PackedStringArray(KEEPER_CASES))])
				continue
			var lines: Array = []
			for line in _arr(ph[case]):
				var s2: String = _str(line, 90)
				if s2 != "" and lines.size() < KEEPER_PHRASES:
					lines.append(s2)
					var rest: String = s2.replace(KEEPER_NICK, "").replace(KEEPER_THING, "")
					if rest.contains("{") or rest.contains("}"):
						warns.append("keeper.phrases.%s: во фразе «%s» из вставок работают только %s — имя того, к кому он обращается, — и %s — что он строит"
								% [case, s2, KEEPER_NICK, KEEPER_THING])
			if not lines.is_empty():
				(k["phrases"] as Dictionary)[String(case)] = lines
	p["keeper"] = k


## Стартовый запас сундука хранителя: [["ПРЕДМЕТ", n], …] → [[id, n], …]. Кроме обычных
## предметов годится блок, у которого своего предмета в игре больше нет, но он падает с тайла
## (железный и медный блоки): такими блоками хранитель чинит свои постройки.
static func _keeper_stock(v, slots: Dictionary, errors: Array) -> Array:
	var out: Array = []
	for e in _arr(v):
		if not (e is Array) or e.size() != 2:
			errors.append("keeper.stock: элемент — [\"ПРЕДМЕТ\", сколько]")
			continue
		if out.size() >= KEEPER_STOCK:
			errors.append("keeper.stock: не больше %d строк" % KEEPER_STOCK)
			break
		var key: String = String(e[0])
		var id: int = item_id(key, slots)
		if id < 0:
			var raw: int = IDs.I.keys().find(key.strip_edges().to_upper())
			for t in IDs.T.size():
				if raw > 0 and DB.tile_drop(t) == raw:
					id = raw
		if id < 0:
			errors.append("keeper.stock: «%s» — нет такого предмета" % key)
			continue
		out.append([id, clampi(int(e[1]), 1, 999)])
	return out


## Голова соседа (ADR-009, этап К3г, KeeperHead): что он строит сам, когда чинить нечего.
##   prompt — его характер и что он любит строить: читает только служба головы на сервере,
##   в игре этого текста нет;
##   sites — его площадки: колонки от центра мира (как x у построек), середина площадки;
##   site — [ширина, высота] площадки; palette — блоки, из которых он строит своё (нет ключа —
##   блоки его построек structures); rest — минут отдыха между своими постройками.
##   auto_sites — сколько мест выбрать самому вместо заданных колонок.
## Площадок нет — своего он не строит.
static func _parse_head(v: Dictionary, k: Dictionary, p: Dictionary, slots: Dictionary, errors: Array, warns: Array) -> void:
	var prompt: String = String(v.get("prompt", "")).strip_edges() if v.get("prompt", "") is String else ""
	if v.has("prompt") and not (v["prompt"] is String):
		errors.append("keeper.prompt: нужен текст — кто он и что любит строить")
	if prompt.length() > KEEPER_PROMPT:
		warns.append("keeper.prompt: длиннее %d знаков — обрезан" % KEEPER_PROMPT)
		prompt = prompt.substr(0, KEEPER_PROMPT)
	k["prompt"] = prompt
	k["rest"] = _clamp(v, "rest", 10.0, 2.0, 240.0, warns, "keeper")
	var size: Vector2i = KeeperHead.SITE_DEF
	var raw_size = v.get("site", null)
	if raw_size is Array and raw_size.size() == 2 and (raw_size[0] is int or raw_size[0] is float) \
			and (raw_size[1] is int or raw_size[1] is float):
		size = Vector2i(clampi(int(raw_size[0]), KeeperHead.SITE_MIN.x, KeeperHead.SITE_MAX.x),
				clampi(int(raw_size[1]), KeeperHead.SITE_MIN.y, KeeperHead.SITE_MAX.y))
		if size != Vector2i(int(raw_size[0]), int(raw_size[1])):
			warns.append("keeper.site: площадка — от %d×%d до %d×%d, взято %d×%d" % [KeeperHead.SITE_MIN.x,
					KeeperHead.SITE_MIN.y, KeeperHead.SITE_MAX.x, KeeperHead.SITE_MAX.y, size.x, size.y])
	elif raw_size != null:
		warns.append("keeper.site: нужно [ширина, высота] — взято %d×%d" % [size.x, size.y])
	k["site"] = [size.x, size.y]
	# Блоки для своих построек: что названо, а не названо — блоки его построек файла.
	var palette: Array = []
	if v.has("palette"):
		for raw in _arr(v["palette"]):
			if palette.size() >= KEEPER_PALETTE:
				warns.append("keeper.palette: не больше %d блоков — лишние пропущены" % KEEPER_PALETTE)
				break
			var key: String = String(raw).strip_edges()
			var tid: int = tile_id(key, slots)
			if tid <= IDs.T.AIR or DB.is_liquid(tid):
				errors.append("keeper.palette: «%s» — нет такого блока (жидкости и воздух не годятся)" % key)
				continue
			var canon: String = key if key.begins_with("custom:") else key.to_upper()
			if not palette.has(canon):
				palette.append(canon)
	else:
		var keeps: Array = k["keeps"]
		for s in p["structures"]:
			if not keeps.is_empty() and not keeps.has(String(s["name"])):
				continue
			for ch in (s["legend"] as Dictionary):
				var t: int = int(s["legend"][ch])
				if t <= IDs.T.AIR or DB.is_liquid(t) or palette.size() >= KEEPER_PALETTE:
					continue
				var name: String = String(IDs.T.keys()[t])
				if t >= IDs.T.CUSTOM_0 and t <= IDs.T.CUSTOM_7:
					name = "custom:%s" % String(p["blocks"][t - IDs.T.CUSTOM_0]["key"])
				if not palette.has(name):
					palette.append(name)
	k["palette"] = palette
	var sites: Array = []
	if v.has("sites") and not (v["sites"] is Array):
		errors.append("keeper.sites: нужен список колонок от центра мира — [100, 120]")
	for raw in _arr(v.get("sites", [])):
		if sites.size() >= KEEPER_SITES:
			warns.append("keeper.sites: не больше %d площадок — лишние пропущены" % KEEPER_SITES)
			break
		if not (raw is int or raw is float):
			errors.append("keeper.sites: площадка — число, колонка от центра мира (как x у построек)")
			continue
		var x: int = clampi(int(raw), -300, 300)
		var clash: bool = false
		for other in sites:
			if absi(int(other) - x) < size.x + KeeperHead.SITE_GAP:
				clash = true
		if clash:
			errors.append("keeper.sites: площадка %d наезжает на соседнюю — между серединами нужно не меньше %d колонок" % [
					x, size.x + KeeperHead.SITE_GAP])
			continue
		sites.append(x)
	k["sites"] = sites
	if v.has("auto_sites"):
		var count = v["auto_sites"]
		if v.has("sites"):
			errors.append("keeper: задайте либо sites, либо auto_sites")
		elif not (count is int or count is float) or count != int(count) or count < 1 or count > KEEPER_SITES:
			errors.append("keeper.auto_sites: нужно целое число от 1 до %d" % KEEPER_SITES)
		else:
			k["auto_sites"] = int(count)
	if KeeperHead.site_count(k) > 0 and palette.is_empty():
		errors.append("keeper.sites: строить не из чего — назовите блоки в keeper.palette")
	if KeeperHead.site_count(k) > 0 and prompt == "":
		warns.append("keeper.prompt пуст: свои постройки он будет придумывать без характера")


## Нашивки хранителя (keeper.patches): рисунки на грудке, которые он вышивает один за другим —
## теми же нитками и на том же холсте, что игрок в ателье (Atelier). Запись — имя готовой схемы
## ателье («сердечко», «звезда»…) или свой рисунок: Atelier.H рядов по Atelier.W знаков, точка —
## пусто, иначе цифра палитры 1…f. Ключа нет — все схемы ателье, начиная со «своей» (по имени
## хранителя: у разных хранителей первая нашивка разная); [] — без нашивки. Возвращает записи
## рисунков (Atelier.encode).
static func _parse_patches(v: Dictionary, keeper_name: String, errors: Array, warns: Array) -> Array:
	var out: Array = []
	if not v.has("patches"):
		var first: int = absi(hash(keeper_name)) % Atelier.guide_count()
		for i in Atelier.guide_count():
			out.append(Atelier.encode(Atelier.guide_cells((first + i) % Atelier.guide_count())))
		return out
	var names: PackedStringArray = PackedStringArray()
	for i in Atelier.guide_count():
		names.append(Atelier.guide_name(i))
	var no: int = 0
	for raw in _arr(v["patches"]):
		no += 1
		if out.size() >= KEEPER_PATCHES:
			warns.append("keeper.patches: не больше %d — лишние пропущены" % KEEPER_PATCHES)
			break
		var cells: PackedByteArray = Atelier.blank()
		if raw is String:
			var at: int = names.find(String(raw).strip_edges().to_lower())
			if at < 0:
				errors.append("keeper.patches: «%s» — нет такой схемы ателье (есть: %s)" % [raw, ", ".join(names)])
				continue
			cells = Atelier.guide_cells(at)
		elif raw is Array:
			var bad: String = ""
			if raw.size() != Atelier.H:
				bad = "нужно %d рядов" % Atelier.H
			for y in (Atelier.H if bad == "" else 0):
				var row: String = String(raw[y])
				if row.length() != Atelier.W:
					bad = "в ряду %d нужно %d знаков" % [y + 1, Atelier.W]
					break
				for x in Atelier.W:
					var ch: String = row[x].to_lower()
					var n: int = Atelier.HEX.find(ch)
					if ch != "." and n < 1:
						bad = "знак «%s» в ряду %d: точка — пусто, цвет — цифра 1…f" % [row[x], y + 1]
						break
					if n > 0:
						cells[y * Atelier.W + x] = n
				if bad != "":
					break
			if bad != "":
				errors.append("keeper.patches: рисунок %d — %s" % [no, bad])
				continue
		else:
			errors.append("keeper.patches: запись — имя схемы ателье или рисунок из %d рядов по %d знаков" % [Atelier.H, Atelier.W])
			continue
		if Atelier.used(cells) == 0:
			warns.append("keeper.patches: пустой рисунок пропущен")
			continue
		out.append(Atelier.encode(cells))
	return out


## Порт котолётов (keeper.port, ADR-009 § 8): площадка, на которой котолёт уже стоит.
##   x — колонка от центра мира (как у построек) или at — точная клетка котолёта [x, y] для
##   мира, который живёт в сохранении; board — точная клетка доски склада (сундук — справа);
##   ticket — билет рейса [["ПРЕДМЕТ", n], …]: нет ключа — четверть обычного груза, [] — даром.
## {} — порта нет.
static func _parse_port(v, slots: Dictionary, errors: Array, warns: Array) -> Dictionary:
	if v == null:
		return {}
	if not (v is Dictionary):
		errors.append("keeper.port: нужен объект {}")
		return {}
	var port: Dictionary = {"x": null, "ticket": null}
	if v.has("x"):
		port["x"] = int(_clamp(v, "x", 0.0, -300.0, 300.0, warns, "keeper.port"))
	for key in ["at", "board"]:
		var cell = v.get(key, null)
		if cell is Array and cell.size() == 2:
			port[key] = [maxi(0, int(cell[0])), maxi(0, int(cell[1]))]
		elif cell != null:
			warns.append("keeper.port.%s: нужна клетка [x, y] — пропущено" % key)
	if v.has("ticket"):
		if v["ticket"] is Array:
			port["ticket"] = _items(v["ticket"], slots, errors, "keeper.port.ticket", PORT_TICKET_LINES)
		else:
			errors.append("keeper.port.ticket: нужен список [[\"ПРЕДМЕТ\", сколько], …] (пустой — рейс бесплатный)")
	for key in v.keys():
		if not ["x", "at", "board", "ticket"].has(String(key)):
			warns.append("keeper.port: неизвестный ключ «%s» — пропущен" % key)
	return port


## Порт применённого мира ({} — порта нет).
static func port() -> Dictionary:
	return keeper().get("port", {}) if has_keeper() else {}


## Есть ли у применённого мира хранитель.
static func has_keeper() -> bool:
	return not data.is_empty() and not (data.get("keeper", {}) as Dictionary).is_empty()


## Устав хранителя применённого мира ({} — хранителя нет).
static func keeper() -> Dictionary:
	return data.get("keeper", {}) if not data.is_empty() else {}


## Перфокарты хозяина применённого мира ([] — их нет или мир обычный).
static func cards() -> Array:
	return data.get("cards", []) if not data.is_empty() else []


## [["ПРЕДМЕТ", n], …] → [[id, n], …]; ошибки — в errors.
static func _items(v, slots: Dictionary, errors: Array, where: String, max_n: int) -> Array:
	var out: Array = []
	for e in _arr(v):
		if not (e is Array) or e.size() != 2:
			errors.append("%s: элемент — [\"ПРЕДМЕТ\", сколько]" % where)
			continue
		var id: int = item_id(String(e[0]), slots)
		if id < 0:
			errors.append("%s: «%s» — нет такого предмета" % [where, e[0]])
			continue
		out.append([id, clampi(int(e[1]), 1, 999)])
		if out.size() >= max_n:
			break
	return out


static func _clamp(d, key: String, def: float, lo: float, hi: float, warns: Array, where: String) -> float:
	if not (d is Dictionary) or not d.has(key):
		return def
	var x = d[key]
	if typeof(x) != TYPE_FLOAT and typeof(x) != TYPE_INT:
		warns.append("%s.%s: нужно число" % [where, key])
		return def
	var f: float = float(x)
	if f < lo or f > hi:
		warns.append("%s.%s = %s: можно %s..%s — поправлено" % [where, key, str(x), str(lo), str(hi)])
	return clampf(f, lo, hi)


static func _arr(v) -> Array:
	return v if v is Array else []


static func _str(v, n: int) -> String:
	return String(v).strip_edges().substr(0, n) if v != null else ""


static func _is_color(v) -> bool:
	var s: String = String(v)
	return s.begins_with("#") and (s.length() == 7 or s.length() == 9) and s.substr(1).is_valid_hex_number()


static func _slug(s: String) -> String:
	var out: String = ""
	for c in s.to_lower():
		var u: int = c.unicode_at(0)
		if (u >= 0x61 and u <= 0x7A) or (u >= 0x30 and u <= 0x39) or c == "_":
			out += c
		elif c == " " or c == "-":
			out += "_"
	return out.substr(0, 32)


# ------------------------------------------------------------------ ПРИМЕНИТЬ / СНЯТЬ

## Применить текст файла. "" — применён; иначе текст первой ошибки.
static func apply_text(src: String) -> String:
	if src.strip_edges() == "":
		clear()
		return ""
	if src == text and active():
		return ""
	var r: Dictionary = parse(src)
	if not bool(r["ok"]):
		return String(r["errors"][0])
	apply(r["pack"], src)
	return ""


static func apply(p: Dictionary, src: String) -> void:
	data = p
	text = src
	Biomes.own_plants = plant_kinds()
	_slots.clear()
	for k in (p["blocks"] as Array).size():
		_slots[String(p["blocks"][k]["key"])] = k
	DB.apply_world_pack(p["blocks"], p["recipes"])
	var ov: Dictionary = {}
	for n in p["npcs"]:
		ov[int(n["i"])] = n
	Village.overrides = ov
	World.refresh_tile_tables()


static func clear() -> void:
	if data.is_empty():
		return
	data = {}
	text = ""
	Biomes.own_plants = []
	_slots.clear()
	DB.reset_world_pack()
	Village.overrides = {}
	World.refresh_tile_tables()


## Читать файл с диска (res://, user:// или путь ОС). "" при ошибке — почему, в last_error.
static func read_file(path: String) -> String:
	last_error = ""
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		last_error = "не открыть «%s»: %s" % [path, error_string(FileAccess.get_open_error())]
		return ""
	var s: String = f.get_as_text()
	f.close()
	return s


# ------------------------------------------------------------------ СЕТЬ

## Текст файла для приветствия: gzip + base64 ("" — без файла).
static func wire() -> String:
	return encode_wire(text)


static func encode_wire(src: String) -> String:
	if src == "":
		return ""
	return Marshalls.raw_to_base64(src.to_utf8_buffer().compress(FileAccess.COMPRESSION_GZIP))


static func from_wire(s: String) -> String:
	if s == "":
		return ""
	var raw: PackedByteArray = Marshalls.base64_to_raw(s)
	# Не decompress_dynamic: байт после конца потока крутил бы его вечно, а приветствие прислал чужой сервер.
	var out: PackedByteArray = raw.decompress(MAX_BYTES * 2, FileAccess.COMPRESSION_GZIP)
	return out.get_string_from_utf8()
