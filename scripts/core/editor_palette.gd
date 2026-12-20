class_name EditorPalette
extends RefCounted
## Палитра редактора карты (docs/adr/0011-workshop.md, этап М5): чем рисуют в мастерской.
## Кисть — словарь {kind, id}: блок мира (TILE, id — IDs.T) или вещь, которую ставят
## (ITEM, id — IDs.I): постройка, обшивка, гондола, семечко. Блоки мира идут своим списком,
## а не предметами: руду, воду, лаву, коренную породу и ствол свечника в игре в лапу не
## взять, а карту без них не нарисовать. Вещи берутся из каталога мастерской
## (Creative.catalog) — новая постройка попадает в палитру сама, в раздел своего рецепта.

const TILE: String = "tile"
const ITEM: String = "item"
## Семечко дерева с ДНК строителя (#955): дерево из редактора карты берёт ДНК того, кто рисует
## карту, — его нашивку и окрас, и подпись «посадил котик …». Обычное семечко (ITEM) сажает
## дерево без ДНК: карта — заготовка мира, и выбирает строитель.
const SEED_DNA: String = "seed_dna"
## Метка карты — не блок и не вещь: её видит только редактор. START — блок «старт»: где он
## стоит, там котик начинает игру на этой карте (World.start_cell). На карте он один.
## WORKER — «Котик-работник» (#1526): тап по рабочему месту сажает на него работника хозяина
## мастерской — в игре его дал бы расколдованный ниндзя, а в мастерской ниндзя нет; тап по месту с
## работником — отпускает его.
const MARK: String = "mark"
const START: int = 1
const WORKER: int = 2
## Набросок (#1659): кусок карты из альбома «Наброски» (Sketches); id — номер наброска в альбоме.
## Кисть-набросок ставит его целиком: клик — встал, как был. id 0 — значок вкладки.
const SKETCH: String = "sketch"

## Вкладка «Земля»: порода и всё, что растёт и течёт само.
const GROUND: Array[int] = [IDs.T.STONE, IDs.T.DIRT, IDs.T.GRASS, IDs.T.MOSS, IDs.T.SAND, IDs.T.SANDSTONE,
		IDs.T.SNOW, IDs.T.SNOW_RAMP_R, IDs.T.SNOW_RAMP_L, IDs.T.SNOW_HALF, IDs.T.ICE, IDs.T.MUSH_CAP,
		IDs.T.TREE, IDs.T.LEAVES, IDs.T.WATER, IDs.T.LAVA, IDs.T.BEDROCK]
## Вкладка «Руда»: ресурсы — их же сеет сеятель.
const ORES: Array[int] = [IDs.T.COAL_ORE, IDs.T.COPPER_ORE, IDs.T.IRON_ORE, IDs.T.CRYSTAL_ORE,
		IDs.T.SULFUR_ORE, IDs.T.SCRAP_ORE]
## Вкладка «Блоки»: из чего строят. Свои блоки мира (файл мира) дописываются сюда же.
## Блоки двора у Большого дерева (ADR-012) — в конце: дерево с домиком рисуют и на своей карте.
const BLOCKS: Array[int] = [IDs.T.LOG, IDs.T.GLASS, IDs.T.ROOM_PANEL, IDs.T.DOOR, IDs.T.STEEL_WALL, IDs.T.OBSIDIAN,
		IDs.T.ATOM_GLASS,
		IDs.T.LIGHT_CRYSTAL, IDs.T.RUBBER, IDs.T.COPPER_BLOCK, IDs.T.IRON_BLOCK, IDs.T.CRYSTAL_BLOCK,
		IDs.T.STEEL, IDs.T.PANEL, IDs.T.LIGHT_DOOR, IDs.T.VENT_GRATE,
		IDs.T.PLANKS, IDs.T.ROOF, IDs.T.BARK, IDs.T.FOLIAGE, IDs.T.GARLAND]
## Порода, в которую сеятель сеет ресурс: камень, глина, песок и песчаник. Трава, снег и
## всё построенное остаются как были.
const HOSTS: Array[int] = [IDs.T.STONE, IDs.T.DIRT, IDs.T.SAND, IDs.T.SANDSTONE]
## Во что превращается ресурс, который сеятель убирает (правая кнопка).
const HOST_BACK: int = IDs.T.STONE

## Вкладки по порядку: id, имя, что внутри и кисть-значок. Разделы построек — те же, что у
## рецептов в рюкзаке (CraftCats): ребёнок ищет рычаг там же, где привык.
const TAB_GROUND: String = "ground"
const TAB_ORE: String = "ore"
const TAB_BLOCKS: String = "blocks"
const TAB_PLANTS: String = "plants"
const TAB_CAT: String = "cat"   ## + номер раздела CraftCats: «cat1» — «Основа»
const TAB_SKETCHES: String = "sketches"

## Быстрый ряд новой мастерской: с чего обычно начинают карту.
const QUICK_START: Array = [[TILE, IDs.T.STONE], [TILE, IDs.T.DIRT], [TILE, IDs.T.GRASS], [TILE, IDs.T.SAND],
		[TILE, IDs.T.COAL_ORE], [TILE, IDs.T.WATER], [TILE, IDs.T.LIGHT_CRYSTAL], [TILE, IDs.T.ROOM_PANEL],
		[ITEM, IDs.I.CHEST]]

static var _tile_tex: Dictionary = {}
static var _tex_atlas: Texture2D = null
static var _start_tex: Texture2D = null
static var _worker_tex: Texture2D = null
static var _book_tex: Texture2D = null


static func tile(id: int) -> Dictionary:
	return {"kind": TILE, "id": id}


static func item(id: int) -> Dictionary:
	return {"kind": ITEM, "id": id}


## Кисть «семечко id — с ДНК строителя».
static func seed_dna(id: int) -> Dictionary:
	return {"kind": SEED_DNA, "id": id}


static func is_dna_seed(b: Dictionary) -> bool:
	return String(b.get("kind", "")) == SEED_DNA


## Кисть «Старт».
static func start() -> Dictionary:
	return {"kind": MARK, "id": START}


static func is_start(b: Dictionary) -> bool:
	return String(b.get("kind", "")) == MARK and int(b.get("id", 0)) == START


## Кисть «Котик-работник».
static func worker() -> Dictionary:
	return {"kind": MARK, "id": WORKER}


static func is_worker(b: Dictionary) -> bool:
	return String(b.get("kind", "")) == MARK and int(b.get("id", 0)) == WORKER


## Кисть «набросок id» (#1659).
static func sketch(id: int) -> Dictionary:
	return {"kind": SKETCH, "id": id}


static func is_sketch(b: Dictionary) -> bool:
	return String(b.get("kind", "")) == SKETCH


static func is_tile(b: Dictionary) -> bool:
	return String(b.get("kind", "")) == TILE


static func is_item(b: Dictionary) -> bool:
	return String(b.get("kind", "")) == ITEM


static func same(a: Dictionary, b: Dictionary) -> bool:
	return String(a.get("kind", "")) == String(b.get("kind", "")) and int(a.get("id", -1)) == int(b.get("id", -2))


## Кисть из записи сохранения [kind, id] ({} — запись не годится или вещь больше не ставится).
static func from_pair(v) -> Dictionary:
	if not (v is Array) or (v as Array).size() < 2:
		return {}
	var b: Dictionary = {"kind": String(v[0]), "id": int(v[1])}
	return b if valid(b) else {}


static func to_pair(b: Dictionary) -> Array:
	return [String(b.get("kind", "")), int(b.get("id", 0))] if not b.is_empty() else []


## Кистью можно рисовать: блок мира есть, вещь ставится.
static func valid(b: Dictionary) -> bool:
	if is_tile(b):
		var t: int = int(b["id"])
		return t != IDs.T.AIR and DB.tile_defs.has(t)
	if is_item(b):
		return placeable(int(b["id"]))
	if is_dna_seed(b):
		var kind: String = World.seed_kind(int(b["id"]))
		return placeable(int(b["id"])) and kind != "" and Plant.takes_dna(kind)
	if is_sketch(b):
		return int(b.get("id", 0)) > 0 and not Sketches.find(int(b["id"])).is_empty()
	return is_start(b) or is_worker(b)


## Вещь, которую редактор ставит: постройка, обшивка, гондола или семечко. Блоки, которые
## в игре ставят предметом (камень, стекло, дверь), в палитре — блоки мира.
static func placeable(id: int) -> bool:
	if not Creative.listed(id):
		return false
	var place: String = DB.item_place(id)
	return place.begins_with("machine:") or place.begins_with("sheath:") or place.begins_with("gondola:") \
			or World.seed_kind(id) != ""


static func is_seed(b: Dictionary) -> bool:
	return (is_item(b) or is_dna_seed(b)) and World.seed_kind(int(b["id"])) != ""


static func is_sheath(b: Dictionary) -> bool:
	return is_item(b) and DB.item_place(int(b["id"])).begins_with("sheath:")


## Код фона клетки, который кладёт кисть-фон: обшивка — 1, дощатая стенка — 2, дупло — 3.
static func sheath_code(b: Dictionary) -> int:
	return maxi(World.SHEATH_BACK, int(DB.item_place(int(b["id"])).substr(7))) if is_sheath(b) else World.SHEATH_NONE


static func is_machine(b: Dictionary) -> bool:
	return is_item(b) and DB.item_place(int(b["id"])).begins_with("machine:")


static func name_of(b: Dictionary) -> String:
	if is_tile(b):
		return Tr.s(DB.tile_name(int(b["id"])))
	if is_item(b):
		return Tr.s(DB.item_name(int(b["id"])))
	if is_dna_seed(b):
		return Tr.s("%s — с твоей ДНК") % Tr.s(DB.item_name(int(b["id"])))
	if is_start(b):
		return Tr.s("Старт")
	if is_worker(b):
		return Tr.s("Котик-работник")
	if is_sketch(b):
		var s: Dictionary = Sketches.find(int(b.get("id", 0)))
		return Tr.s("Набросок «%s»") % String(s["title"]) if not s.is_empty() else Tr.s("Наброски")
	return "—"


## Картинка кисти: блок — как он выглядит в мире, вещь — её иконка из рюкзака.
static func icon_of(b: Dictionary) -> Texture2D:
	if is_item(b) or is_dna_seed(b):
		return DB.item_texture(int(b["id"]))
	if is_start(b):
		return start_icon()
	if is_worker(b):
		return worker_icon()
	if is_sketch(b):
		if int(b.get("id", 0)) <= 0:
			return book_icon()
		return Sketches.thumb(Sketches.find(int(b["id"])))
	if not is_tile(b):
		return null
	if _tex_atlas != DB.atlas_texture:   # атлас перерисован (свои блоки мира) — иконки заново
		_tex_atlas = DB.atlas_texture
		_tile_tex.clear()
	var id: int = int(b["id"])
	if not _tile_tex.has(id):
		_tile_tex[id] = ImageTexture.create_from_image(DB.block_icon(id))
	return _tile_tex[id]


## Значок блока «старт»: флажок на древке — 16 × 16, как у блоков.
static func start_icon() -> Texture2D:
	if _start_tex != null:
		return _start_tex
	var img: Image = Image.create(16, 16, false, Image.FORMAT_RGBA8)
	var pole: Color = Color("#E8E2D0")
	var flag: Color = Color("#FF5A52")
	for y in range(1, 15):
		img.set_pixel(4, y, pole)
		img.set_pixel(5, y, pole.darkened(0.3))
	for y in range(2, 9):
		# Флажок сужается к хвосту: треугольник с вырезом.
		var reach: int = 13 - absi(y - 5)
		for x in range(6, reach):
			img.set_pixel(x, y, flag if y < 6 else flag.darkened(0.2))
	for x in range(2, 9):
		img.set_pixel(x, 15, Color("#6A4A36"))
	_start_tex = ImageTexture.create_from_image(img)
	return _start_tex


## Значок кисти «Котик-работник»: мордочка котика над фартуком — 16 × 16, как у блоков.
static func worker_icon() -> Texture2D:
	if _worker_tex != null:
		return _worker_tex
	var img: Image = Image.create(16, 16, false, Image.FORMAT_RGBA8)
	var dark: Color = Color("#2A1E24")
	var fur: Color = Color("#F0D9B0")
	var apron: Color = Color("#4FB07A")
	# Ушки, голова и плечи — кромкой, внутри — шёрстка.
	for r in [Rect2i(3, 1, 3, 3), Rect2i(10, 1, 3, 3), Rect2i(2, 3, 12, 8), Rect2i(3, 11, 10, 5)]:
		img.fill_rect(r, dark)
	for r in [Rect2i(4, 2, 1, 2), Rect2i(11, 2, 1, 2), Rect2i(3, 4, 10, 6)]:
		img.fill_rect(r, fur)
	# Глаза, нос, фартук с карманом.
	img.fill_rect(Rect2i(5, 6, 2, 2), dark)
	img.fill_rect(Rect2i(9, 6, 2, 2), dark)
	img.set_pixel(7, 8, Color("#F2A6B4"))
	img.set_pixel(8, 8, Color("#F2A6B4"))
	img.fill_rect(Rect2i(4, 12, 8, 4), apron)
	img.fill_rect(Rect2i(6, 13, 4, 2), apron.darkened(0.25))
	_worker_tex = ImageTexture.create_from_image(img)
	return _worker_tex


## Значок вкладки «Наброски»: альбом с домиком на обложке — 16 × 16, как у блоков.
static func book_icon() -> Texture2D:
	if _book_tex != null:
		return _book_tex
	var img: Image = Image.create(16, 16, false, Image.FORMAT_RGBA8)
	var cover: Color = Color("#C98A4B")
	var page: Color = Color("#F4EBD6")
	var ink: Color = Color("#3A2A22")
	img.fill_rect(Rect2i(2, 1, 13, 14), ink)
	img.fill_rect(Rect2i(3, 2, 11, 12), cover)
	img.fill_rect(Rect2i(5, 3, 8, 10), page)
	# Пружина альбома слева и домик на странице: стены, крыша, дверь.
	for y in [3, 6, 9, 12]:
		img.fill_rect(Rect2i(1, y, 3, 1), ink)
	img.fill_rect(Rect2i(7, 8, 5, 4), Color("#7FA0D8"))
	for k in 4:
		img.fill_rect(Rect2i(6 + k, 7 - k, 7 - 2 * k, 1), Color("#D8504A"))
	img.fill_rect(Rect2i(9, 10, 1, 2), ink)
	_book_tex = ImageTexture.create_from_image(img)
	return _book_tex


## Свои блоки мира (docs/world-packs.md), которые описал файл мира.
static func custom_tiles() -> Array[int]:
	var out: Array[int] = []
	for k in DB.CUSTOM_SLOTS:
		if not DB.item_legacy(IDs.I.CUSTOM_0 + k):
			out.append(IDs.T.CUSTOM_0 + k)
	return out


## Вкладки палитры: [{id, name, about, icon}] — пустые разделы построек не показываем. Имя и
## пояснение — на языке игрока (как у CraftCats.name_of).
static func tabs() -> Array:
	var out: Array = [
		{"id": TAB_GROUND, "name": Tr.s("Земля"), "about": Tr.s("Порода, снег, вода и лава — из чего сделан мир"),
			"icon": tile(IDs.T.GRASS)},
		{"id": TAB_ORE, "name": Tr.s("Руда"), "about": Tr.s("Ресурсы: уголь, медь, железо, кристалл, сера, хлам"),
			"icon": tile(IDs.T.COAL_ORE)},
		{"id": TAB_BLOCKS, "name": Tr.s("Блоки"), "about": Tr.s("Из чего строят: стекло, панели, двери, фонари"),
			"icon": tile(IDs.T.GLASS)},
	]
	for c in range(CraftCats.BASE, CraftCats.COUNT):
		var id: String = "%s%d" % [TAB_CAT, c]
		if brushes(id).is_empty():
			continue
		out.append({"id": id, "name": CraftCats.name_of(c), "about": CraftCats.about_of(c),
				"icon": item(CraftCats.icon_of(c))})
	out.append({"id": TAB_PLANTS, "name": Tr.s("Растения"), "about": Tr.s("Семечки: посадишь — и дерево уже выросло"),
			"icon": item(IDs.I.SEED_APPLE)})
	# Наброски (#1659) — последней: свои кусочки карты. Вкладка есть и пустой — в ней сказано,
	# как туда попасть.
	out.append({"id": TAB_SKETCHES, "name": Tr.s("Наброски"),
			"about": Tr.s("Свои кусочки карты: выдели рамкой и нажми «В наброски»"), "icon": sketch(0)})
	return out


## Кисти вкладки по порядку.
static func brushes(tab: String) -> Array:
	var out: Array = []
	match tab:
		TAB_GROUND:
			for t in GROUND:
				out.append(tile(t))
			# Блок «старт» — последним: где он стоит, там котик начинает игру на карте.
			out.append(start())
		TAB_ORE:
			for t in ORES:
				out.append(tile(t))
		TAB_BLOCKS:
			for t in BLOCKS:
				out.append(tile(t))
			for t in custom_tiles():
				out.append(tile(t))
			for row in Creative.catalog():
				if DB.item_place(int(row["out"])).begins_with("sheath:"):
					out.append(item(int(row["out"])))
		TAB_SKETCHES:
			# Новые — первыми: только что скопированный набросок под рукой.
			var list: Array = Sketches.all()
			for i in range(list.size() - 1, -1, -1):
				out.append(sketch(int(list[i]["id"])))
		TAB_PLANTS:
			# За семечком дерева — оно же с ДНК строителя (у колосков и гнезда ДНК нет).
			for row in Creative.catalog():
				var kind: String = World.seed_kind(int(row["out"]))
				if kind != "":
					out.append(item(int(row["out"])))
					if Plant.takes_dna(kind):
						out.append(seed_dna(int(row["out"])))
		_:
			if not tab.begins_with(TAB_CAT):
				return out
			var cat: int = int(tab.substr(TAB_CAT.length()))
			for row in Creative.catalog():
				var id: int = int(row["out"])
				var place: String = DB.item_place(id)
				if (place.begins_with("machine:") or place.begins_with("gondola:")) and CraftCats.of(id) == cat:
					out.append(item(id))
			# «Котик-работник» — последним в «Хозяйстве»: рядом с рабочими местами, на которые его сажают.
			if cat == CraftCats.FARM:
				out.append(worker())
	return out


## Все кисти палитры подряд (проверки: каждая рисуется).
static func all() -> Array:
	var out: Array = []
	for t in tabs():
		out.append_array(brushes(String(t["id"])))
	return out


## Вкладка, где лежит кисть ("" — её в палитре нет).
static func tab_of(b: Dictionary) -> String:
	for t in tabs():
		for x in brushes(String(t["id"])):
			if same(x, b):
				return String(t["id"])
	return ""
