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
	"new": ["Придумал новую штуку: «{thing}». Сейчас соберу!", "{nick}, смотри — строю «{thing}»."],
	"fuel": ["Подкину уголька в огоньки: ночью без угля они гаснут.", "Огоньку нужен уголь — несу."],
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


## Фраза с именем того, к кому он обращается, на месте «{nick}» и с названием того, что он
## строит, на месте «{thing}». Обращаться не к кому — «{nick}» уходит вместе с запятой рядом:
## «Привет, {nick}! Заходи» → «Привет! Заходи». Названия нет — «новую штуку».
static func fill(text: String, nick: String, thing: String = "") -> String:
	var out: String = text
	var what: String = WorldPack.KEEPER_THING
	if out.contains(what):
		if thing != "":
			out = out.replace(what, thing)
		else:
			out = out.replace("«" + what + "»", "новую штуку").replace(what, "новую штуку")
	var mark: String = WorldPack.KEEPER_NICK
	if not out.contains(mark):
		return out
	if nick != "":
		return out.replace(mark, nick)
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


## Эталон построек файла мира, которые держит хранитель: клетка → тайл (число) или машина
## (словарь WorldPack._machine_spec: вид, предмет, поворот, состояние). Постройка, которую
## генератор не поставил (некуда, не влезла), в эталон не идёт. Сундуки постройки и клетки
## «не трогать» — не его забота. Постройки «на вырост» (keeper.library) входят в эталон по
## одной: первые lib_n из списка — те, за которые он уже взялся.
static func structures_blueprint(keeper: Dictionary, lib_n: int = 0) -> Dictionary:
	var out: Dictionary = {}
	if not WorldPack.active():
		return out
	var keeps: Array = keeper.get("keeps", [])
	var library: Array = keeper.get("library", [])
	var defs: Array = WorldPack.data["structures"]
	for i in mini(defs.size(), World.pack_structures.size()):
		var nm: String = String(defs[i]["name"])
		if not keeps.is_empty() and not keeps.has(nm):
			continue
		if library.find(nm) >= lib_n:
			continue   # её время ещё не пришло: на месте — пустая площадка
		_structure_into(out, i)
	return out


## Клетки постройки файла мира с именем nm — как в эталоне. Пусто — такой постройки нет или
## она не встала.
static func structure_cells(nm: String) -> Dictionary:
	var out: Dictionary = {}
	if not WorldPack.active():
		return out
	var defs: Array = WorldPack.data["structures"]
	for i in mini(defs.size(), World.pack_structures.size()):
		if String(defs[i]["name"]) == nm:
			_structure_into(out, i)
	return out


## Дописать в эталон out клетки постройки номер i файла мира (по её рисунку и месту в мире).
static func _structure_into(out: Dictionary, i: int) -> void:
	var rec: Dictionary = World.pack_structures[i]
	if not bool(rec["ok"]):
		return
	var def: Dictionary = WorldPack.data["structures"][i]
	var origin: Vector2i = (rec["rect"] as Rect2i).position
	var legend: Dictionary = def["legend"]
	var specs: Array = def.get("machines", [])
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
			elif want <= WorldPack.MACHINE_BASE:
				out[origin + Vector2i(cx, ry)] = specs[WorldPack.MACHINE_BASE - want]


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


## Что не так в клетке: {} — всё в порядке или не его дело; иначе {cell, want, have} и, если
## в клетке должна стоять машина, mach — её описание. want — тайл, которым клетка должна
## стать (у машины — воздух: она встаёт в пустую клетку); have — тайл, что там сейчас.
##   * клетка блока: блока нет, блок не тот или стоит лишний; постройку игрока на своей
##     клетке он не трогает;
##   * клетка машины: машины нет (в клетке пусто или чужой блок) — поставить (fix = "put");
##     стоит та же машина, но повёрнута или настроена иначе — настроить (fix = "set"); в
##     огоньке кончился запас угля — подкинуть (fix = "fuel"); стоит другая машина — это
##     постройка игрока, не трогает.
static func fault_at(cell: Vector2i, want) -> Dictionary:
	var have: int = World.get_tile_v(cell)
	if want is Dictionary:
		var m = World.machines.get(cell)
		if m != null and is_instance_valid(m):
			if String(m.kind) != String(want["kind"]):
				return {}
			if not machine_ok(m, want):
				return {"cell": cell, "want": IDs.T.AIR, "have": IDs.T.AIR, "mach": want, "fix": "set"}
			if wants_fuel(m):
				return {"cell": cell, "want": IDs.T.AIR, "have": IDs.T.AIR, "mach": want, "fix": "fuel"}
			return {}
		if DB.is_liquid(have):
			return {}
		return {"cell": cell, "want": IDs.T.AIR, "have": have, "mach": want, "fix": "put"}
	if same(int(want), have) or DB.is_liquid(have):
		return {}
	# Постройка игрока на его клетке: не трогает.
	if World.machines.has(cell):
		return {}
	return {"cell": cell, "want": int(want), "have": have}


## В порядке ли машина эталона: поворот и настройки — как в файле мира. Заводной котик не
## стоит в отказе («не могу: стена») и, когда не едет, стоит у пульта, как поставили: увели
## (пуск из окна посреди ленты, «стоп» на полпути) — его надо вернуть. Отсюда правило для
## лент в файле мира: лента кончается там, где началась, — у пульта и лицом в ту же сторону.
## Два отказа — не поломка: «сундук пуст» и «нет такой вещи» у пульта. Так курьер ждёт
## груза.
static func machine_ok(m: MachineBase, spec: Dictionary) -> bool:
	if not World.pack_machine_same(m, spec):
		return false
	if m is ClockworkConsole:
		var console: ClockworkConsole = m as ClockworkConsole
		var at_post: bool = console.where() == console.home() and console.facing() == console.home_face()
		# Курьер у пустого сундука (или у сундука без его груза) стоит у пульта и ждёт: это не
		# поломка, чинить нечего.
		var waits: bool = at_post and (int(console.why) == ClockworkConsole.Why.EMPTY
				or int(console.why) == ClockworkConsole.Why.NO_SUCH)
		if int(console.state) == ClockworkConsole.St.FAIL and not waits:
			return false
		if int(console.state) != ClockworkConsole.St.RUN and not at_post:
			return false
	return true


## Огоньку его постройки пора подкинуть угля: запас в топке кончился (днём под небом он горит
## от солнца, ночью — от угля; один уголь горит Balance.EMBER_COAL_SECONDS).
static func wants_fuel(m: MachineBase) -> bool:
	return m is Ember and int((m as Ember).coal) <= 0


## Поломки эталона, ближние к клетке from — первыми; не больше max_n.
static func faults(blueprint: Dictionary, from: Vector2i, max_n: int) -> Array:
	var out: Array = []
	for cell in blueprint:
		var f: Dictionary = fault_at(cell, blueprint[cell])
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
	var item: int = item_for(want) if want != IDs.T.AIR else IDs.I.NONE
	if fault.has("mach"):
		match String(fault.get("fix", "")):
			"put":
				item = int((fault["mach"] as Dictionary)["item"])   # машину ставит из сундука, как блок
			"fuel":
				item = IDs.I.COAL
	return {"item": item, "find": find}
