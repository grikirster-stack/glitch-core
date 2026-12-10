class_name KeeperRules
extends RefCounted
## Правила хранителя мира (docs/adr/0009-living-universe.md, этап К1 «лапы»): что он держит
## и что в мире не так. Устав — раздел keeper файла мира (WorldPack._parse_keeper): постройки
## файла и области, которые хранитель держит такими, какими они должны быть.
##
## Эталон — словарь «клетка → тайл». Его собирают из рисунков построек (то же, что ставит
## генератор) и из снимков областей (какими хранитель застал их в первый раз). Поломка —
## клетка, где мир не совпал с эталоном: блока нет, блок не тот или стоит лишний.
##
## Чего хранитель не трогает: клетки вне эталона (всё остальное в мире — игроков), постройки
## игроков на его клетках (машины), жидкости. Трава, земля и мох для него — одно и то же:
## трава растёт и вытаптывается сама.
##
## Узлов тут нет: ходит, носит и ставит KeeperPost.

## Что говорит хранитель, если устав молчит: случай → фразы. «{nick}» — имя того, к кому он
## обращается (fill). В игре он не называет себя хранителем: для игроков он — сосед, такой же
## котик с ником, который тут живёт (ADR-009 § 5).
const DEFAULT_PHRASES: Dictionary = {
	"hello": ["Привет, {nick}! Я тут живу.", "Заходи. Сломаешь что-нибудь — не беда, починю."],
	"fix": ["Опять разобрали. Чиню.", "Сейчас верну, как было."],
	"tidy": ["А это тут откуда? Уберу в сундук.", "Лишнее сложу в свой сундук — заберёшь, если твоё."],
	"done": ["Вот, как новое.", "Порядок."],
	"wait": ["Блоки кончились — жду подвоза.", "Положишь блоков в мой сундук — починю быстрее."],
	"patch": ["Смотри, {nick}, какую нашивку я вышил!", "Нашивка готова! Свою можно вышить в ателье — оно в главном меню."],
}
## Тайлы «земли»: друг друга заменяют без починки.
const SOIL: Array = [IDs.T.GRASS, IDs.T.DIRT, IDs.T.MOSS]

## Предмет, которым ставят тайл: тайл → id предмета. Считается один раз.
static var _item_of: Dictionary = {}
static var _item_of_for: int = -1


## Фразы хранителя на случай: из устава, а нет — по умолчанию.
static func phrases(keeper: Dictionary, case: String) -> Array:
	var own: Array = (keeper.get("phrases", {}) as Dictionary).get(case, [])
	return own if not own.is_empty() else DEFAULT_PHRASES.get(case, [])


## Фраза с именем того, к кому он обращается, на месте «{nick}». Обращаться не к кому — «{nick}»
## уходит вместе с запятой рядом: «Привет, {nick}! Заходи» → «Привет! Заходи».
static func fill(text: String, nick: String) -> String:
	var mark: String = WorldPack.KEEPER_NICK
	if not text.contains(mark):
		return text
	if nick != "":
		return text.replace(mark, nick)
	var out: String = text
	for cut in [", " + mark, mark + ", ", " " + mark, mark + " ", mark]:
		out = out.replace(cut, "")
	out = out.strip_edges()
	return out.substr(0, 1).to_upper() + out.substr(1)


## Нашивки хранителя (keeper.patches): холсты Atelier.CELLS клеток по порядку устава.
static func patches(keeper: Dictionary) -> Array:
	var out: Array = []
	for s in keeper.get("patches", []):
		var cells: PackedByteArray = Atelier.decode(String(s))
		if Atelier.used(cells) > 0:
			out.append(cells)
	return out


## Рисунок, вышитый не до конца: первые done клеток холста drawing (ряд за рядом, как шьют).
static func patch_cells(drawing: PackedByteArray, done: int) -> PackedByteArray:
	var out: PackedByteArray = Atelier.blank()
	if drawing.size() != Atelier.CELLS:
		return out
	var n: int = 0
	for i in Atelier.CELLS:
		if int(drawing[i]) == 0:
			continue
		if n >= done:
			break
		out[i] = drawing[i]
		n += 1
	return out


## Вид хранителя для Avatar (Profile.Look) из четырёх чисел устава.
static func look(keeper: Dictionary) -> int:
	var parts: Array = keeper.get("look", [0, 4, 2, 0])
	return Profile.Look.pack(PackedInt32Array([int(parts[0]), int(parts[1]), int(parts[2]), int(parts[3])]))


## Предмет, которым ставят тайл (IDs.I.NONE — такого нет: природный тайл хранитель
## восстанавливает без запаса). Свои блоки мира — тоже предметы.
static func item_for(tile: int) -> int:
	if _item_of_for != DB.item_defs.size():
		_item_of_for = DB.item_defs.size()
		_item_of.clear()
		for id in DB.item_defs.size():
			var place: String = DB.item_place(id)
			if place.begins_with("tile:") and not DB.item_legacy(id):
				var t: int = int(place.substr(5))
				# Землю ставят и глиной, но сама земля — не товар: её хранитель подсыпает даром.
				if not _item_of.has(t) and not SOIL.has(t):
					_item_of[t] = id
	return int(_item_of.get(tile, IDs.I.NONE))


## Эталон построек файла мира, которые держит хранитель: клетка → тайл. Постройка, которую
## генератор не поставил (некуда, не влезла), в эталон не идёт. Сундуки постройки и клетки
## «не трогать» — не его забота.
static func structures_blueprint(keeper: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	if not WorldPack.active():
		return out
	var keeps: Array = keeper.get("keeps", [])
	var defs: Array = WorldPack.data["structures"]
	for i in mini(defs.size(), World.pack_structures.size()):
		var rec: Dictionary = World.pack_structures[i]
		var def: Dictionary = defs[i]
		if not bool(rec["ok"]) or (not keeps.is_empty() and not keeps.has(String(def["name"]))):
			continue
		var origin: Vector2i = (rec["rect"] as Rect2i).position
		var legend: Dictionary = def["legend"]
		var rows: Array = def["rows"]
		for ry in rows.size():
			var row: String = String(rows[ry])
			for cx in row.length():
				var ch: String = row[cx]
				if ch == " ":
					continue
				var want: int = IDs.T.AIR if ch == "." else int(legend.get(ch, -2))
				if want >= 0:
					out[origin + Vector2i(cx, ry)] = want
	return out


## Снимок области: тайлы клеток прямоугольника построчно — какой хранитель её застал.
static func area_shot(rect: Rect2i) -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	out.resize(rect.get_area())
	var i: int = 0
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			out[i] = World.get_tile(x, y) & 0xFF
			i += 1
	return out


## Дописать в эталон область по её снимку. Снимок чужого размера — область пропущена.
static func add_area(blueprint: Dictionary, rect: Rect2i, shot: PackedByteArray) -> void:
	if shot.size() != rect.get_area():
		return
	var i: int = 0
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var t: int = int(shot[i])
			i += 1
			# Жидкость в снимке — не блок: такую клетку хранитель не держит.
			if not DB.is_liquid(t):
				blueprint[Vector2i(x, y)] = t


## Одно и то же для хранителя: тот же тайл или оба — земля.
static func same(want: int, have: int) -> bool:
	return want == have or (SOIL.has(want) and SOIL.has(have))


## Что не так в клетке: {} — всё в порядке или не его дело; иначе {cell, want, have}.
static func fault_at(cell: Vector2i, want: int) -> Dictionary:
	var have: int = World.get_tile_v(cell)
	if same(want, have) or DB.is_liquid(have):
		return {}
	# Постройка игрока на его клетке: не трогает (этап К1 — только блоки).
	if World.machines.has(cell):
		return {}
	return {"cell": cell, "want": want, "have": have}


## Поломки эталона, ближние к клетке from — первыми; не больше max_n.
static func faults(blueprint: Dictionary, from: Vector2i, max_n: int) -> Array:
	var out: Array = []
	for cell in blueprint:
		var f: Dictionary = fault_at(cell, int(blueprint[cell]))
		if not f.is_empty():
			out.append(f)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var da: int = (a["cell"] as Vector2i).distance_squared_to(from)
		var db: int = (b["cell"] as Vector2i).distance_squared_to(from)
		# Поровну — сверху вниз и слева направо: порядок один у хоста на любом запуске.
		if da != db:
			return da < db
		var ca: Vector2i = a["cell"]
		var cb: Vector2i = b["cell"]
		return ca.y < cb.y if ca.y != cb.y else ca.x < cb.x)
	if out.size() > max_n:
		out.resize(max_n)
	return out


## Что нужно, чтобы починить поломку: {"item": предмет из сундука или NONE, "find": предмет
## снятого чужого блока или NONE}. Природный тайл ставится без запаса.
static func needs(fault: Dictionary) -> Dictionary:
	var want: int = int(fault["want"])
	var have: int = int(fault["have"])
	var find: int = IDs.I.NONE
	if have != IDs.T.AIR:
		find = DB.tile_drop(have)
		if find == IDs.I.NONE:
			find = item_for(have)
	return {"item": item_for(want) if want != IDs.T.AIR else IDs.I.NONE, "find": find}
