extends RefCounted
## Справочник предметов из данных игры: строки таблицы docs/blocks.md и сверка «у каждого
## предмета есть описание и источник» (автотест «Данные»). Одни и те же функции зовут
## tools/item_guide.gd (пишет документ) и tools/test_runner.gd (сверяет документ с игрой):
## справочник не может тихо устареть, как прежняя таблица от ноября 2026 — в ней не было
## тридцати новых предметов, а фонарь назывался по-старому.
##
## Грузится через load(): здесь имена автозагрузок (DB, World), в --script они известны
## только после старта дерева.

## Метки, между которыми лежат таблицы в docs/blocks.md: предметы, блоки и разделы крафта.
const BEGIN: String = "<!-- items:begin -->"
const END: String = "<!-- items:end -->"
const BLOCKS_BEGIN: String = "<!-- blocks:begin -->"
const BLOCKS_END: String = "<!-- blocks:end -->"
const CRAFTS_BEGIN: String = "<!-- crafts:begin -->"
const CRAFTS_END: String = "<!-- crafts:end -->"
const DOC: String = "res://docs/blocks.md"

## Где блок встречается — то, чего в данных нет.
const BLOCK_WHERE: Dictionary = {
	IDs.T.LEAVES: "только старые сохранения (деревья теперь — растения)",
	IDs.T.TREE: "только старые сохранения (деревья теперь — растения)",
	IDs.T.WATER: "озёра, море",
	IDs.T.LAVA: "глубина",
	IDs.T.BEDROCK: "дно мира",
	IDs.T.STEEL: "лагерь, старые мастерские",
	IDs.T.PANEL: "старые мастерские",
	IDs.T.TERMINAL: "старые мастерские",
	IDs.T.COPPER_BLOCK: "только старые сохранения",
	IDs.T.IRON_BLOCK: "только старые сохранения",
	IDs.T.CRYSTAL_BLOCK: "только старые сохранения",
	IDs.T.AIRLOCK: "только старые сохранения",
	IDs.T.AIRLOCK_OPEN: "только старые сохранения",
	IDs.T.RELAY_CORE: "лагерь",
	IDs.T.ICE: "Снег",
	IDs.T.MUSH_CAP: "Грибной лес",
	IDs.T.SNOW: "Снег",
	IDs.T.SNOW_RAMP_R: "Снег: горка вправо (шейпер)",
	IDs.T.SNOW_RAMP_L: "Снег: горка влево (шейпер)",
	IDs.T.SNOW_HALF: "Снег: полублок (шейпер)",
	IDs.T.RUBBER: "ставит игрок: батут, дно шахты, стены",
	IDs.T.SULFUR_ORE: "самая глубина, у лавы",
	IDs.T.BARK: "ствол Большого дерева над лагерем",
	IDs.T.FOLIAGE: "крона Большого дерева",
	IDs.T.PLANKS: "домик и настил на Большом дереве; ставит игрок",
	IDs.T.ROOF: "крыша домика на Большом дереве; ставит игрок",
	IDs.T.GARLAND: "фонарики в кроне Большого дерева; ставит игрок",
	IDs.T.GEL: "шахта соседа: он сеет гель там, где копал, — в нём прорастает прежняя порода",
	IDs.T.SANDSTONE: "Костяной край: слои столовых гор под травой; дома деревни там же",
	IDs.T.FOSSIL: "Костяной край: в обрывах уступов и в пещерах",
	IDs.T.OBSIDIAN: "Адский край: корка у лавы — берега лавовых морей, стенки лавы в глубине; край воронки атомной бомбы; ставит игрок",
	IDs.T.ATOM_GLASS: "нижний край следа атомной бомбы; ставит игрок",
}

## Действующие предметы по порядку id: без снятых (legacy) и «своих блоков» мира.
static func live_items() -> Array:
	var out: Array = []
	for id in DB.item_defs.keys():
		var i: int = int(id)
		if i == IDs.I.NONE or DB.item_legacy(i) or (i >= IDs.I.CUSTOM_0 and i <= IDs.I.CUSTOM_7):
			continue
		out.append(i)
	out.sort()
	return out


## Рецепт предмета ({} — не делается).
static func recipe_of(id: int) -> Dictionary:
	return ItemNotes.recipe_of(id)


## «2 медная руда + 1 стекло → 1».
static func recipe_text(r: Dictionary) -> String:
	var ins: PackedStringArray = []
	for k in r["in"].keys():
		ins.append("%d %s" % [int(r["in"][k]), DB.item_name(int(k)).to_lower()])
	return "%s → %d" % [" + ".join(ins), int(r["amount"])]


## Блоки мира, из которых предмет выкапывается (ItemNotes.dug_from — те же строки в журнале).
static func dug_from(id: int) -> Array:
	return ItemNotes.dug_from(id)


## Откуда предмет берётся: список коротких строк. Пусто — взять его негде.
static func sources(id: int) -> Array:
	var out: Array = []
	var dug: Array = dug_from(id)
	if not dug.is_empty():
		out.append("копка: %s" % ", ".join(dug).to_lower())
	var r: Dictionary = recipe_of(id)
	if not r.is_empty():
		var bp: bool = Game.blueprint_name(id) != ""
		out.append("лапками%s: %s" % [" (по чертежу)" if bp else "", recipe_text(r)])
	var note: String = ItemNotes.source(id)
	if note != "":
		out.append(note)
	var givers: PackedStringArray = []
	for npc in Village.NPCS:
		for rw in npc.get("rewards", []):
			if int(rw[0]) == id and not givers.has(String(npc["name"])):
				givers.append(String(npc["name"]))
	if not givers.is_empty():
		out.append("награда: %s" % ", ".join(givers))
	for role in World.RUIN_LOOT.keys():
		var hit: bool = false
		for e in World.RUIN_LOOT[role]:
			hit = hit or int(e[0]) == id
		if hit:
			out.append("тайники мастерских")
			break
	return out


## Куда предмет идёт: рецепты, задания жителей, груз котолёта, еда, топливо.
static func uses(id: int) -> Array:
	var out: Array = []
	var made: PackedStringArray = []
	for r in DB.recipes:
		if r["in"].has(id) and not made.has(DB.item_name(int(r["out"])).to_lower()):
			made.append(DB.item_name(int(r["out"])).to_lower())
	if not made.is_empty():
		made.sort()
		out.append("делают: %s" % ", ".join(made))
	var asks: PackedStringArray = []
	for npc in Village.NPCS:
		for q in npc.get("quests", []):
			if int(q[0]) == id and not asks.has(String(npc["name"])):
				asks.append(String(npc["name"]))
	# Первое задание бабушки в своём краю (Village.BIOME_FIRST): кости — только в Костяном краю.
	for b in Village.BIOME_FIRST.keys():
		var first: Dictionary = Village.BIOME_FIRST[b]
		if first.has("q") and int(first["q"][0]) == id:
			asks.append("%s (%s)" % [String(Village.NPCS[0]["name"]), Biomes.name_of(String(b))])
	if not asks.is_empty():
		out.append("просят: %s" % ", ".join(asks))
	# Лакомство червя края — только краёв котолёта: червь задуманных Дюн в игре ещё не живёт.
	var treats: PackedStringArray = []
	for b in Biomes.ORDER:
		var worm: Dictionary = BiomeStyle.worm(String(b))
		if int(worm.get("treat", IDs.I.NONE)) == id and not treats.has(String(worm["name"])):
			treats.append(String(worm["name"]))
	if not treats.is_empty():
		out.append("лакомство: %s" % ", ".join(treats))
	var cargo: PackedStringArray = []
	for b in Biomes.ORDER:
		var need: Dictionary = Biomes.cargo_full(b)
		if need.has(id):
			cargo.append("%s ×%d" % [Biomes.name_of(b), int(need[id])])
	if not cargo.is_empty():
		out.append("груз котолёта: %s" % ", ".join(cargo))
	if DB.item_food(id) > 0.0:
		out.append("еда: +%d здоровья" % int(DB.item_food(id)))
	if Balance.FUEL.has(id):
		out.append("топливо горелки: %d с" % int(Balance.FUEL[id]))
	return out


## Как предмет ставится: блок, постройка, фон — или "" (в руке).
static func placing(id: int) -> String:
	var place: String = DB.item_place(id)
	if place.begins_with("tile:"):
		return "блок"
	if place.begins_with("machine:"):
		return "постройка"
	if place.begins_with("sheath:"):
		return "фон"
	if place.begins_with("gondola:"):
		return "на канат"
	return ""


## Таблица справочника: строки Markdown между метками BEGIN и END.
static func table() -> String:
	var rows: PackedStringArray = []
	rows.append("| | Предмет | Что это и зачем | Ставится | Откуда | Куда идёт | Стопка |")
	rows.append("|---|---|---|---|---|---|---|")
	for id in live_items():
		rows.append("| <img src=\"%s\" width=\"32\" alt=\"\"> | %s | %s | %s | %s | %s | %d |" % [icon_path(id).trim_prefix("docs/"),
				DB.item_name(id), ItemNotes.about(id), placing(id),
				"; ".join(PackedStringArray(sources(id))), "; ".join(PackedStringArray(uses(id))),
				DB.item_max_stack(id)])
	return "\n".join(rows)


## Картинка предмета для справочника: docs/img/items/<ключ IDs.I строчными>.png. Их пишет
## tools/gallery_dump.gd (с окном и флагом --items-only — иконки построек выходят настоящими).
static func icon_path(id: int) -> String:
	var k: int = IDs.I.values().find(id)
	return "docs/img/items/%s.png" % (String(IDs.I.keys()[k]).to_lower() if k >= 0 else "none")


## Число с запятой: «1,4».
static func _num(v: float, digits: int = 1) -> String:
	return (("%." + str(digits) + "f") % v).replace(".", ",")


## Таблица блоков мира: копка рукой, проход, что даёт, свет, где встречается. Без воздуха
## и «своих блоков» мира сервера.
static func blocks_table() -> String:
	var rows: PackedStringArray = []
	rows.append("| Блок | Копка, с | Проход | Даёт | Свет | Где |")
	rows.append("|---|---|---|---|---|---|")
	for tid in range(1, IDs.TILE_COUNT):
		if tid >= IDs.T.CUSTOM_0 and tid <= IDs.T.CUSTOM_7:
			continue
		var d: Dictionary = DB.tile_def(tid)
		var hard: float = float(d.get("hard", 0.0))
		var drop: int = int(d.get("drop", 0))
		var light: float = float(d.get("light", 0.0))
		rows.append("| %s | %s | %s | %s | %s | %s |" % [
				String(d.get("name", "?")),
				"—" if DB.is_liquid(tid) or hard >= 100.0 else _num(hard),
				"нет" if bool(d.get("solid", false)) else "да",
				DB.item_name(drop) if drop != IDs.I.NONE else "—",
				_num(light, 1 if is_equal_approx(light * 10.0, roundf(light * 10.0)) else 2) if light > 0.0 else "",
				String(BLOCK_WHERE.get(tid, ""))])
	return "\n".join(rows)


## Таблица разделов крафта (CraftCats): значок, имя, что в разделе и его рецепты — в том же
## порядке, в каком они стоят в окне «Рюкзак и крафт».
static func crafts_table() -> String:
	var rows: PackedStringArray = []
	rows.append("| | Раздел | Что в нём | Рецептов | Рецепты |")
	rows.append("|---|---|---|---|---|")
	for c in range(1, CraftCats.COUNT):
		var made: PackedStringArray = []
		for r in DB.recipes:
			if CraftCats.in_cat(int(r["out"]), c):
				made.append(DB.item_name(int(r["out"])).to_lower())
		rows.append("| <img src=\"%s\" width=\"32\" alt=\"\"> | %s | %s | %d | %s |" % [
				icon_path(int(CraftCats.ICONS[c])).trim_prefix("docs/"), String(CraftCats.NAMES[c]),
				String(CraftCats.ABOUT[c]), made.size(), ", ".join(made)])
	return "\n".join(rows)


## Таблица, которая сейчас лежит в документе между метками ("" — меток нет). Переводы
## строк — как в игре.
static func table_in_doc(begin: String = BEGIN, end: String = END) -> String:
	if not FileAccess.file_exists(DOC):
		return ""
	var text: String = FileAccess.get_file_as_string(DOC).replace("\r\n", "\n")
	var a: int = text.find(begin)
	var b: int = text.find(end)
	if a < 0 or b < a:
		return ""
	return text.substr(a + begin.length(), b - a - begin.length()).strip_edges()


## Документ со всеми таблицами из игры ("" — в тексте нет меток).
static func rebuilt(text: String) -> String:
	var nl: String = "\r\n" if text.contains("\r\n") else "\n"
	var out: String = text
	for part in [[BEGIN, END, table()], [BLOCKS_BEGIN, BLOCKS_END, blocks_table()],
			[CRAFTS_BEGIN, CRAFTS_END, crafts_table()]]:
		var a: int = out.find(String(part[0]))
		var b: int = out.find(String(part[1]))
		if a < 0 or b < a:
			return ""
		out = out.substr(0, a + String(part[0]).length()) + nl + String(part[2]).replace("\n", nl) + nl + out.substr(b)
	return out


## Что не так с текстами и источниками предметов: список строк, пусто — всё в порядке.
static func problems() -> Array:
	var out: Array = []
	for id in live_items():
		var name: String = DB.item_name(id)
		var about: String = ItemNotes.about(id)
		if about == "":
			out.append("%s: нет описания" % name)
		elif about.length() > ItemNotes.ABOUT_MAX:
			out.append("%s: описание %d знаков (не длиннее %d)" % [name, about.length(), ItemNotes.ABOUT_MAX])
		elif about.ends_with("."):
			out.append("%s: описание с точкой в конце" % name)
		for word in phone_strangers(about):
			out.append("%s: в описании «%s» — на телефоне этого нет" % [name, word])
		if ItemNotes.source(id).length() > ItemNotes.SOURCE_MAX:
			out.append("%s: «где взять» длиннее %d знаков" % [name, ItemNotes.SOURCE_MAX])
		if sources(id).is_empty():
			out.append("%s: взять негде — ни рецепта, ни жилы, ни строки «где взять»" % name)
		if not FileAccess.file_exists("res://" + icon_path(id)):
			out.append("%s: нет картинки %s для справочника — сними её: gallery_dump.gd с окном и --items-only" % [
					name, icon_path(id)])
	for id in ItemNotes.ABOUT.keys():
		if not live_items().has(int(id)):
			out.append("%s: описание у снятого или несуществующего предмета" % DB.item_name(int(id)))
	out.append_array(howto_problems())
	out.append_array(craft_problems())
	return out


## Слова, которых на телефоне нет: кнопки мыши и сама мышь — «мышь», «мышью», «кнопка мыши».
## Мышка-зверёк из мышиного зелья (ADR-029) — «мышка», «мышкой», «мышиное» — не в счёт.
static func phone_strangers(text: String) -> Array:
	var out: Array = []
	for word in ["ЛКМ", "ПКМ", "клик"]:
		if text.contains(word):
			out.append(word)
	var lower: String = text.to_lower()
	var at: int = lower.find("мыш")
	while at >= 0:
		var tail: String = lower.substr(at + 3, 2)
		if not tail.begins_with("к") and not tail.begins_with("ин"):
			out.append("мышь")
			break
		at = lower.find("мыш", at + 3)
	return out


## Что не так с разделами крафта (CraftCats): рецепт без раздела молча осел бы в «Основе»,
## а запись без рецепта — мёртвая строка таблицы.
static func craft_problems() -> Array:
	var out: Array = []
	for r in DB.recipes:
		if not CraftCats.known(int(r["out"])):
			out.append("%s: рецепт не записан в раздел крафта (CraftCats.OF)" % DB.item_name(int(r["out"])))
	for id in CraftCats.OF.keys():
		if DB.find_recipe_for(int(id)).is_empty():
			out.append("%s: записан в раздел крафта, а рецепта нет" % DB.item_name(int(id)))
	return out


## Что не так с шагами «как пользоваться» (ItemNotes.HOWTO): те же правила, что у описаний,
## и ни одной подстановки {…}, для которой в ItemNotes.howto_nums() нет числа.
static func howto_problems() -> Array:
	var out: Array = []
	for id in ItemNotes.HOWTO.keys():
		var name: String = DB.item_name(int(id))
		if not live_items().has(int(id)):
			out.append("%s: шаги «как пользоваться» у снятого или несуществующего предмета" % name)
			continue
		var steps: PackedStringArray = ItemNotes.howto(int(id))
		if steps.is_empty() or steps.size() > ItemNotes.HOWTO_STEPS:
			out.append("%s: шагов «как пользоваться» %d (от 1 до %d)" % [name, steps.size(), ItemNotes.HOWTO_STEPS])
		for step in steps:
			if step.length() > ItemNotes.HOWTO_MAX:
				out.append("%s: шаг %d знаков (не длиннее %d): %s" % [name, step.length(), ItemNotes.HOWTO_MAX, step])
			if step.ends_with("."):
				out.append("%s: шаг с точкой в конце: %s" % [name, step])
			if step.contains("{") or step.contains("}"):
				out.append("%s: в шаге осталась подстановка без числа: %s" % [name, step])
			for word in phone_strangers(step):
				out.append("%s: в шаге «%s» — на телефоне этого нет" % [name, word])
	return out
