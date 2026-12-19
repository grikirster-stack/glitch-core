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
	"hello": ["Привет, {nick}! Я тут живу.", "Заходи. Сломаешь что-нибудь — не беда, починю."],   # i18n: таблица
	"fix": ["Опять разобрали. Чиню.", "Сейчас верну, как было."],   # i18n: таблица
	"tidy": ["А это тут откуда? Уберу в сундук.", "Лишнее сложу в свой сундук — заберёшь, если твоё."],   # i18n: таблица
	"done": ["Вот, как новое.", "Порядок."],   # i18n: таблица
	"wait": ["Блоков не хватает, а таких мне самому не добыть.", "Положишь блоков в мой сундук — починю."],   # i18n: таблица
	"patch": ["Смотри, {nick}, какую нашивку я вышил!", "Нашивка готова! Свою можно вышить в ателье — оно в главном меню."],   # i18n: таблица
	"new": ["Придумал новую штуку: «{thing}». Сейчас соберу!", "{nick}, смотри — строю «{thing}»."],   # i18n: таблица
	"fuel": ["Подкину уголька в огоньки: ночью без угля они гаснут.", "Огоньку нужен уголь — несу."],   # i18n: таблица
	"idea": ["Придумал кое-что новое. Сейчас соберу!", "{nick}, смотри, что я придумал! Строю."],   # i18n: таблица
	"dig": ["Блоки кончились. Схожу добуду сам.", "Нужны блоки — пойду копать."],   # i18n: таблица
	"mine": ["В старой шахте такой породы больше нет. Копаю новую рядом.",   # i18n: таблица
			"В шахте пусто — открываю соседнюю."],   # i18n: таблица
	"sow": ["Посею гель там, где копал: в нём снова прорастёт порода.",   # i18n: таблица
			"Пустая шахта зарастает гелем — будет камень на потом."],   # i18n: таблица
	# Ничья ферма (ADR-018 § 3.5, Ф4): блоки берёт из сундука хозяйства, которое давно стало общим.
	"farm": ["Хозяина той фермы давно нет, она теперь общая. Возьму блоки из её сундука.",   # i18n: таблица
			"В ничьем сундуке есть то, что мне нужно. Схожу заберу."],   # i18n: таблица
}
## Тайлы «земли»: друг друга заменяют без починки.
const SOIL: Array = [IDs.T.GRASS, IDs.T.DIRT, IDs.T.MOSS]

## Шахта соседа — откуда он сам берёт камень, глину, уголь и руду: порода под его постом.
## Столько колонок (пост — посередине), под потолком в MINE_ROOF клеток (пол под постом
## остаётся целым), на столько рядов вглубь. Порода в ней настоящая и кончается — тогда он
## открывает новую шахту рядом: такую же, вплотную к прежним, по очереди справа и слева от
## первой (mine_side). Шахт не больше MINES_MAX: кончились все — блоки приносят игроки.
const MINE_W: int = 7
const MINE_ROOF: int = 1
const MINE_DEPTH: int = 40
const MINES_MAX: int = 5
## За деревом он ходит не дальше стольких клеток от поста.
const TREE_REACH: int = 60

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
	# Фразы по умолчанию, помеченные для перевода, идут на языке игрока; фразы файла мира — как есть.
	var out: String = Tr.s(text)
	var what: String = WorldPack.KEEPER_THING
	if out.contains(what):
		if thing != "":
			out = out.replace(what, thing)
		else:
			var unnamed: String = Tr.s("новую штуку")
			out = out.replace("«" + what + "»", unnamed).replace(what, unnamed)
	var mark: String = WorldPack.KEEPER_NICK
	if not out.contains(mark):
		return out
	if nick != "":
		return out.replace(mark, nick)
	for cut in [", " + mark, mark + ", ", " " + mark, mark + " ", mark]:
		out = out.replace(cut, "")
	out = out.strip_edges()
	return Tr.cap(out)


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


## Чего стоит ему поставить тайл: предмет-блок из сундука. У блока без своего предмета
## (железный блок, песчаник) и у земли — то, что с такого блока падает, когда его ломают:
## ломать его постройку ради вещей незачем — из воздуха он ничего не берёт. Даром ставится
## только то, с чего ничего не падает (IDs.I.NONE).
static func cost_item(tile: int) -> int:
	if tile == IDs.T.AIR:
		return IDs.I.NONE
	var item: int = item_for(tile)
	return item if item != IDs.I.NONE else DB.tile_drop(tile)


# ------------------------------------------------------------------ ДОБЫЧА: ШАХТА И ДЕРЕВЬЯ

## На сколько шахт шахта номер k сдвинута от первой: 0, +1, −1, +2, −2 — новые шахты встают
## вплотную к прежним, по очереди справа и слева.
static func mine_side(k: int) -> int:
	return (k + 1) / 2 * (1 if k % 2 == 1 else -1)


## Клетки шахты номер k соседа с постом в клетке post: 0 — под постом, дальше — рядом (пустой
## прямоугольник — копать негде или такой шахты нет).
static func mine_rect(post: Vector2i, k: int = 0) -> Rect2i:
	var top: int = post.y + 1 + MINE_ROOF
	var rows: int = mini(MINE_DEPTH, World.H - 4 - top)
	if rows <= 0 or k < 0 or k >= MINES_MAX:
		return Rect2i()
	return Rect2i(post.x - MINE_W / 2 + mine_side(k) * MINE_W, top, MINE_W, rows) \
			.intersection(Rect2i(3, 0, World.W - 6, World.H))


## В какой из его шахт лежит клетка c (−1 — ни в какой).
static func mine_of(post: Vector2i, c: Vector2i) -> int:
	for k in MINES_MAX:
		if mine_rect(post, k).has_point(c):
			return k
	return -1


## С какого ряда он копает колонку x шахты номер k (rect.end.y — колонка закрыта). Над этим
## рядом — потолок: первый твёрдый блок колонки, если идти вниз от ряда над шахтой. Потолок он
## не трогает никогда, поэтому ямы с поверхности не будет и там, где земля ниже поста, а пол под
## постом цел. Колонки новых шахт под лагерем и деревней закрыты: там копают не его лапы.
static func mine_top(post: Vector2i, k: int, x: int) -> int:
	var rect: Rect2i = mine_rect(post, k)
	if x < rect.position.x or x >= rect.end.x:
		return rect.end.y
	if k > 0:
		for z in World._pack_keepout():
			if x >= int(z.x) and x < int(z.y):
				return rect.end.y
	for y in range(rect.position.y - 1, rect.end.y):
		if DB.tile_solid(World.get_tile(x, y)):
			return y + 1
	return rect.end.y


## Можно ли ему выкопать клетку c: порода или руда, с которой что-то падает; не его эталон
## (bp), не чья-то постройка (блоки, которых в природе нет, и машины), не пол под чьей-то
## машиной и не у воды или лавы. Где клетка лежит, тут не проверяется (mine_top).
static func minable(c: Vector2i, bp: Dictionary) -> bool:
	var t: int = World.get_tile_v(c)
	if not DB.tile_solid(t) or DB.tile_drop(t) == IDs.I.NONE:
		return false
	if bp.has(c) or World.machines.has(c) or KeeperHead.MADE.has(t) or World.machines.has(c + Vector2i.UP):
		return false
	for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		if DB.is_liquid(World.get_tile_v(c + d)):
			return false
	return true


## Тайлы, из которых в шахте выходит предмет item (тайл → true): твёрдая порода и руда. Блоков,
## которых в природе нет, тут нет — резину и стекло в шахте искать незачем.
static func _yields(item: int) -> Dictionary:
	var out: Dictionary = {}
	if item == IDs.I.NONE:
		return out
	for t in range(1, IDs.TILE_COUNT):
		if DB.tile_drop(t) == item and DB.tile_solid(t) and not KeeperHead.MADE.has(t):
			out[t] = true
	return out


## Клетки шахты номер k, из которых выйдет предмет item, — ряд за рядом от потолка, не больше
## limit штук. Сначала сверяется сам тайл (байт мира), и только у подходящих — остальные правила.
static func _mine_cells(post: Vector2i, k: int, yields: Dictionary, bp: Dictionary, limit: int) -> Array:
	var out: Array = []
	var rect: Rect2i = mine_rect(post, k)
	if rect.size.x <= 0 or yields.is_empty():
		return out
	var tops: PackedInt32Array = PackedInt32Array()
	var first: int = rect.end.y
	for x in range(rect.position.x, rect.end.x):
		tops.append(mine_top(post, k, x))
		first = mini(first, tops[tops.size() - 1])
	for y in range(first, rect.end.y):
		var row: int = y * World.W
		for i in rect.size.x:
			if y < tops[i] or not yields.has(World.tiles[row + rect.position.x + i]):
				continue
			var c: Vector2i = Vector2i(rect.position.x + i, y)
			if minable(c, bp):
				out.append(c)
				if out.size() >= limit:
					return out
	return out


## Что лежит в его шахтах: предмет → сколько клеток он может из них выкопать — с потолками и
## запретами, как копал бы сам (сводка мира, PackReport).
static func mine_stock(post: Vector2i, bp: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in MINES_MAX:
		var rect: Rect2i = mine_rect(post, k)
		for x in range(rect.position.x, rect.end.x):
			for y in range(mine_top(post, k, x), rect.end.y):
				var c: Vector2i = Vector2i(x, y)
				if minable(c, bp):
					var item: int = DB.tile_drop(World.get_tile_v(c))
					out[item] = int(out.get(item, 0)) + 1
	return out


## Клетка, из которой выйдет предмет item: в первой по счёту шахте, где такая порода ещё есть,
## — ближняя к потолку ((−1, −1) — нет ни в одной).
static func mine_cell(post: Vector2i, item: int, bp: Dictionary) -> Vector2i:
	var yields: Dictionary = _yields(item)
	for k in MINES_MAX:
		var found: Array = _mine_cells(post, k, yields, bp, 1)
		if not found.is_empty():
			return found[0]
	return Vector2i(-1, -1)


## Сколько предмета item ещё лежит в его шахтах (не больше limit — дальше не считаем).
static func mine_count(post: Vector2i, item: int, bp: Dictionary, limit: int = 999) -> int:
	var n: int = 0
	var yields: Dictionary = _yields(item)
	for k in MINES_MAX:
		n += _mine_cells(post, k, yields, bp, limit - n).size()
		if n >= limit:
			return n
	return n


## Что даёт срубленное растение i кроме семечек и плодов: предмет → сколько (брёвна, шляпки).
static func tree_gives(i: int) -> Dictionary:
	var out: Dictionary = {}
	if i < 0 or i >= World.plants.size() or not is_instance_valid(World.plants[i]):
		return out
	var info: Dictionary = Plant.KINDS.get(String(World.plants[i].kind), {})
	if int(info.get("logs", 0)) > 0:
		out[int(info.get("log_item", IDs.I.LOG))] = int(info["logs"])
	for ex in info.get("extra", []):
		out[int(ex[0])] = int(out.get(int(ex[0]), 0)) + int(ex[1])
	return out


## Ближнее к посту взрослое дерево, с которого выйдет предмет item (−1 — такого нет): не дальше
## TREE_REACH клеток, не в лагере и не в деревне — там деревья не его. Срубленное вырастет снова —
## уже его деревом (KeeperPost._gather_one). Дерево, которое посадил игрок (табличка с чужим ником,
## Plant.by), он не рубит (#955): рубит дикое или своё.
static func tree_for(post: Vector2i, item: int) -> int:
	var best: int = -1
	var best_d: int = TREE_REACH + 1
	var zones: Array = World._pack_keepout()
	var own: String = String(WorldPack.keeper().get("name", "Котик"))   # i18n: нет — имя из устава: сверяется с табличкой
	for i in World.plants.size():
		var p = World.plants[i]
		if not is_instance_valid(p) or not Game.plant_fellable(i) or not bool(p.call("grown")):
			continue
		var by: String = String(p.get("by"))
		if by != "" and by != own:
			continue
		if not tree_gives(i).has(item):
			continue
		var c: Vector2i = World.world_to_cell((p as Node2D).global_position)
		var off: bool = false
		for z in zones:
			if c.x >= int(z.x) and c.x < int(z.y):
				off = true
		var d: int = absi(c.x - post.x)
		if off or d >= best_d or absi(c.y - post.y) > TREE_REACH:
			continue
		best = i
		best_d = d
	return best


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
## снятого чужого блока или NONE}. Даром ставится только блок, с которого ничего не падает
## (cost_item): всё остальное он берёт из сундука, а кончилось — добывает сам.
static func needs(fault: Dictionary) -> Dictionary:
	var want: int = int(fault["want"])
	var have: int = int(fault["have"])
	var find: int = IDs.I.NONE
	if have != IDs.T.AIR:
		find = DB.tile_drop(have)
		if find == IDs.I.NONE:
			find = item_for(have)
	var item: int = cost_item(want)
	if fault.has("mach"):
		match String(fault.get("fix", "")):
			"put":
				item = int((fault["mach"] as Dictionary)["item"])   # машину ставит из сундука, как блок
			"fuel":
				item = IDs.I.COAL
	return {"item": item, "find": find}
