class_name KeeperHead
extends RefCounted
## Голова соседа — сторона мира (docs/adr/0009-living-universe.md, этап К3г).
##
## Лапы (KeeperPost) чинят и строят по эталону. Что строить нового, решает голова — служба на
## сервере (tools/server/keeper_head.py), которая зовёт модель. Мир и служба по сети не
## говорят: канал один — папка созвездия (Links), как у миров между собой.
##
##   <папка созвездия>/keepers/<имя мира>/ask.json   — просьба мира: «придумай постройку»
##   <папка созвездия>/keepers/<имя мира>/plan.json  — ответ службы: рисунок постройки
##   <папка созвездия>/keepers/<имя мира>/log.jsonl  — что с этим стало (читает взрослый)
##
## В просьбе — характер соседа (keeper.prompt), размер площадки, блоки, из которых можно
## строить, и сколько их у него есть, примеры его построек и названия прежних. Ников, чата и
## своего текста игроков в просьбе нет. Ответ — рисунок в формате построек файла мира: строки
## и legend «символ → блок». Мир проверяет его сам (check): блоки только из списка мира и не
## больше, чем у него есть, размер — не больше площадки, ничего не висит в воздухе. Не
## подошёл — сосед просит заново и пишет, что не так.
##
## Текст из ответа (название, строка дневника) в игру не идёт: он остаётся в журнале на
## сервере. Игрок видит только блоки.
##
## Площадка (keeper.sites) — его клетки: всё, что на ней не по рисунку, он убирает в сундук.
## Место площадки ищется по клеткам мира, а не по рельефу генератора: мир из сохранения давно
## перестроен. Узлов тут нет: ходит, носит и ставит KeeperPost.

const VERSION: int = 1
const SITE_DEF: Vector2i = Vector2i(16, 10)
const SITE_MIN: Vector2i = Vector2i(6, 4)
const SITE_MAX: Vector2i = Vector2i(24, 16)
## Блоков в своей постройке — не меньше: два блока — не постройка.
const BLOCKS_MIN: int = 6
const NAME_MAX: int = 24
const NOTE_MAX: int = 120
## Названий прежних построек в просьбе — не больше: по ним голова не повторяется.
const BUILT_MAX: int = 16
## Примеров его построек из файла мира в просьбе — не больше.
const EXAMPLES_MAX: int = 2
## Площадка не встаёт ближе стольких колонок к посту и постройкам файла, а к порту — PORT_GAP.
const SITE_GAP: int = 2
const PORT_GAP: int = 5
## Яму под площадкой он подсыпает землёй не глубже стольких клеток.
const FILL_DEPTH: int = 4
const FILL_TILE: int = IDs.T.DIRT
## Пол площадки ищется вниз от этой высоты над рельефом генератора: остров в небе над
## площадкой полом не считается.
const FLOOR_FROM: int = 18
## Пол площадки не дальше стольких клеток по высоте от рельефа генератора: выше — это чья-то
## насыпь или крыша, ниже — чей-то карьер.
const FLOOR_DRIFT: int = 6
## Место под площадку ищется не только там, где названо в уставе, но и рядом: до стольких
## колонок в обе стороны — чтобы обойти дерево или чужой сундук.
const SITE_SLIDE: int = 8
## Сам ищет на поляне у поста. Не уходит вниз на лыжную трассу и не строит на крышах.
const AUTO_RADIUS: int = 96
## Растение такой высоты (в клетках) и выше — дерево: на площадке его крона смешалась бы с
## постройкой. Кусты, колоски и гнёзда ниже — они не мешают.
const TREE_H: int = 4
## Блоки, которых в природе нет: их кто-то поставил. Площадку с такими блоками он не занимает —
## это чья-то постройка, а не его клетки.
const MADE: Array = [IDs.T.LOG, IDs.T.STEEL, IDs.T.GLASS, IDs.T.COPPER_BLOCK, IDs.T.IRON_BLOCK, IDs.T.CRYSTAL_BLOCK,
		IDs.T.STEEL_WALL, IDs.T.AIRLOCK, IDs.T.AIRLOCK_OPEN, IDs.T.VENT_GRATE, IDs.T.ROOM_PANEL, IDs.T.DOOR,
		IDs.T.DOOR_OPEN, IDs.T.LIGHT_DOOR, IDs.T.LIGHT_DOOR_OPEN, IDs.T.SNOW_RAMP_R, IDs.T.SNOW_RAMP_L,
		IDs.T.SNOW_HALF, IDs.T.RUBBER]

## Сценарии: папка обмена и имя мира без созвездия ("" — по созвездию).
static var test_dir: String = ""
static var test_id: String = ""


# ------------------------------------------------------------------ ПАПКА ОБМЕНА

## Папка обмена этого мира со службой головы ("" — головы нет: мир не в созвездии).
static func dir() -> String:
	if test_dir != "":
		return Links.norm_dir(test_dir) + "keepers/%s/" % (test_id if test_id != "" else "test")
	if not Links.active():
		return ""
	return Links.dir + "keepers/%s/" % Links.id


## Имя этого мира в просьбе.
static func world_id() -> String:
	if test_dir != "":
		return test_id if test_id != "" else "test"
	return Links.id


## Работает ли голова у соседа с уставом keeper: есть папка обмена, площадки и блоки.
static func on(keeper: Dictionary) -> bool:
	return dir() != "" and site_count(keeper) > 0 \
			and not (keeper.get("palette", []) as Array).is_empty()


## Путь ОС для make_dir_recursive_absolute и rename_absolute (user:// они не понимают).
static func _os(path: String) -> String:
	return ProjectSettings.globalize_path(path) if path.begins_with("user://") or path.begins_with("res://") else path


## Записать файл целиком: сначала рядом, потом переименовать — служба не прочтёт половину.
static func _write(path: String, text: String) -> bool:
	DirAccess.make_dir_recursive_absolute(_os(path.get_base_dir()))
	var tmp: String = path + ".tmp"
	var f: FileAccess = FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.close()
	if DirAccess.rename_absolute(_os(tmp), _os(path)) == OK:
		return true
	# Переименовать не вышло (файл занят читателем) — пишем прямо: читатель кривой файл пропустит.
	DirAccess.remove_absolute(_os(tmp))
	var direct: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if direct == null:
		return false
	direct.store_string(text)
	direct.close()
	return true


## Положить просьбу. false — папка не пишется.
static func write_ask(ask: Dictionary) -> bool:
	var folder: String = dir()
	return folder != "" and _write(folder + "ask.json", JSON.stringify(ask, "\t"))


## Ответ службы ({} — ответа нет или он не читается).
static func read_plan() -> Dictionary:
	var folder: String = dir()
	if folder == "" or not FileAccess.file_exists(folder + "plan.json"):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(folder + "plan.json"))
	return parsed if parsed is Dictionary else {}


## Строка журнала мира: что он попросил, что получил и что с этим стало.
static func journal(event: Dictionary) -> void:
	var folder: String = dir()
	if folder == "":
		return
	DirAccess.make_dir_recursive_absolute(_os(folder))
	var path: String = folder + "log.jsonl"
	var f: FileAccess = FileAccess.open(path, FileAccess.READ_WRITE) if FileAccess.file_exists(path) \
			else FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	var line: Dictionary = {"t": int(Time.get_unix_time_from_system()), "day": Game.day_number}
	line.merge(event)
	f.store_line(JSON.stringify(line))
	f.close()


# ------------------------------------------------------------------ БЛОКИ

## Ключ блока для файла и просьбы: "STONE", "custom:<ключ своего блока>" ("" — нет такого).
static func tile_key(tile: int) -> String:
	if tile >= IDs.T.CUSTOM_0 and tile <= IDs.T.CUSTOM_7:
		var blocks: Array = WorldPack.data.get("blocks", []) if WorldPack.active() else []
		var slot: int = tile - IDs.T.CUSTOM_0
		return "custom:%s" % String(blocks[slot]["key"]) if slot < blocks.size() else ""
	return String(IDs.T.keys()[tile]) if tile > IDs.T.AIR and tile < IDs.T.size() else ""


## Блоки, из которых он строит своё: ключ → тайл (keeper.palette применённого мира).
static func palette(keeper: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key in keeper.get("palette", []):
		var tile: int = WorldPack.tile_id(String(key))
		if tile > IDs.T.AIR:
			out[String(key)] = tile
	return out


## Размер площадки устава.
static func site_size(keeper: Dictionary) -> Vector2i:
	var s = keeper.get("site", null)
	if s is Array and s.size() == 2:
		return Vector2i(clampi(int(s[0]), SITE_MIN.x, SITE_MAX.x), clampi(int(s[1]), SITE_MIN.y, SITE_MAX.y))
	return SITE_DEF


# ------------------------------------------------------------------ ПЛОЩАДКИ

## У выбранных на месте площадок тоже есть постоянные номера. Координаты хранятся в
## постройке или в ожидающей ответа просьбе, в устав их не записываем.
static func site_count(keeper: Dictionary) -> int:
	return int(keeper.get("auto_sites", (keeper.get("sites", []) as Array).size()))

## Где встанет площадка номер i: колонки — по уставу (shift — на сколько колонок в сторону),
## пол — по клеткам мира (середина из высот колонок: чужая башенка на площадке пол не
## поднимет). Пустой прямоугольник — негде.
static func site_rect(keeper: Dictionary, i: int, shift: int = 0) -> Rect2i:
	var sites: Array = keeper.get("sites", [])
	if i < 0 or i >= sites.size():
		return Rect2i()
	var size: Vector2i = site_size(keeper)
	var x0: int = World.W / 2 + int(sites[i]) + shift - size.x / 2
	if x0 < 3 or x0 + size.x > World.W - 3:
		return Rect2i()
	var floors: Array = []
	for x in range(x0, x0 + size.x):
		var y: int = floor_at(x)
		if y < 0:
			return Rect2i()
		floors.append(y)
	floors.sort()
	var ground: int = int(floors[floors.size() / 2])
	var rect: Rect2i = Rect2i(x0, ground - size.y + 1, size.x, size.y)
	if rect.position.y < 2 or rect.end.y > World.H - 4:
		return Rect2i()
	return rect


## Место для площадки номер i: там, где названо в уставе, а занято — рядом, до SITE_SLIDE
## колонок в сторону (сначала ближние). Сначала ищется место без деревьев; не нашлось — годится
## и с деревом: оно останется стоять среди постройки. {rect, why}: rect пустой — места нет,
## why — что мешает на названном месте ("" — ничего).
static func site_place(keeper: Dictionary, i: int, post_cell: Vector2i, skip: Array = []) -> Dictionary:
	if keeper.has("auto_sites"):
		var found: Rect2i = _auto_site(keeper, post_cell, skip)
		return {"rect": found, "why": "" if found.has_area() else "нет свободной поляны у поста"}
	var first: String = site_problem(site_rect(keeper, i), post_cell, skip)
	for trees_ok in [false, true]:
		for d in SITE_SLIDE + 1:
			for shift in ([0] if d == 0 else [d, -d]):
				var rect: Rect2i = site_rect(keeper, i, shift)
				if site_problem(rect, post_cell, skip, trees_ok) == "":
					return {"rect": rect, "why": first}
	return {"rect": Rect2i(), "why": first}


## Ищем по живым клеткам от поста в обе стороны. Сосед выбирает ровное место,
## где ему не придётся разбирать блоки или подсыпать землю под рисунок.
static func _auto_site(keeper: Dictionary, post_cell: Vector2i, skip: Array) -> Rect2i:
	var size: Vector2i = site_size(keeper)
	for d in range(1, AUTO_RADIUS + 1):
		for x in [post_cell.x - d, post_cell.x + d]:
			var left: int = x - size.x / 2
			if left < 3 or left + size.x > World.W - 3:
				continue
			var floor_y: int = floor_at(x)
			if floor_y < size.y + 1 or absi(floor_y - post_cell.y) > FLOOR_DRIFT:
				continue
			var rect := Rect2i(left, floor_y - size.y + 1, size.x, size.y)
			if auto_free(keeper, rect, post_cell, skip):
				return rect
	return Rect2i()


## Пока служба думает, на выбранном месте мог появиться дом или новая канатка.
static func auto_free(keeper: Dictionary, rect: Rect2i, post_cell: Vector2i, skip: Array) -> bool:
	if rect.size != site_size(keeper) or rect.position.y < 2 or rect.end.y > World.H - 4 \
			or rect.position.x < 3 or rect.end.x > World.W - 3 \
			or absi(rect.get_center().x - post_cell.x) > AUTO_RADIUS \
			or absi(rect.end.y - 1 - post_cell.y) > FLOOR_DRIFT:
		return false
	for x in range(rect.position.x, rect.end.x):
		if World.get_tile(x, rect.end.y) not in [IDs.T.SNOW, IDs.T.GRASS, IDs.T.DIRT, IDs.T.STONE]:
			return false
		for y in range(rect.position.y, rect.end.y):
			if World.get_tile(x, y) != IDs.T.AIR or World.sheath_at(Vector2i(x, y)) != World.SHEATH_NONE:
				return false
	if site_problem(rect, post_cell, skip) != "":
		return false
	var near: Rect2i = rect.grow(SITE_GAP)
	for area in keeper.get("areas", []):
		var r: Array = area["rect"]
		if near.intersects(Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3]))):
			return false
	# Кабинка идёт между полами двух опор. Оставляем свободной всю полосу до каната.
	if World.cableway != null:
		for a in World.cableway.links:
			for b in World.cableway.linked(a):
				var span := Rect2i(a, Vector2i.ONE).merge(Rect2i(b, Vector2i.ONE))
				if near.intersects(span.grow_side(SIDE_TOP, ceili(Cableway.ATTACH / World.TILE))):
					return false
	return true


## Клетка, на которой стоят в колонке x: над первым твёрдым блоком, если идти вниз от
## FLOOR_FROM клеток над рельефом генератора (−1 — колонка пустая). Рельеф — только подсказка,
## откуда смотреть: мир из сохранения перекопан. Колонка застроена выше — пол на её крыше.
static func floor_at(x: int) -> int:
	var from: int = 3
	if x >= 0 and x < World.surface.size():
		from = maxi(3, int(World.surface[x]) - FLOOR_FROM)
	if DB.tile_solid(World.get_tile(x, from)):
		return World._keeper_floor(x)
	for y in range(from, World.H - 3):
		if DB.tile_solid(World.get_tile(x, y)):
			return y - 1
	return -1


## Почему площадку сейчас занять нельзя ("" — можно): лагерь, деревня, постройки файла, пост,
## порт, вода, чья-то машина или блоки, которых в природе нет (MADE), — это чья-то постройка;
## пол не там, где его оставил генератор, — тут насыпали или копали; дерево (trees_ok — дерево
## не помеха). skip — прямоугольники других его площадок.
static func site_problem(rect: Rect2i, post_cell: Vector2i, skip: Array = [], trees_ok: bool = false) -> String:
	if rect.size.x <= 0:
		return "не помещается в мире"
	for zone in World._pack_keepout():
		if rect.position.x < int(zone.y) and rect.end.x > int(zone.x):
			return "тут лагерь или деревня"
	for s in World.pack_structures:
		if bool(s["ok"]):
			var r: Rect2i = s["rect"]
			if rect.position.x < r.end.x + SITE_GAP and rect.end.x > r.position.x - SITE_GAP:
				return "тут постройка «%s»" % String(s["name"])
	var near: Rect2i = rect.grow(SITE_GAP)
	if near.has_point(post_cell) or near.has_point(post_cell + Vector2i(1, 0)):
		return "тут его пост"
	if World.port_cell.x >= 0:
		var port: Rect2i = KeeperPost.port_rect()
		if rect.position.x < port.end.x + PORT_GAP and rect.end.x > port.position.x - PORT_GAP:
			return "тут порт"
	for other in skip:
		var o: Rect2i = other
		if rect.position.x < o.end.x + SITE_GAP and rect.end.x > o.position.x - SITE_GAP:
			return "тут другая его площадка"
	# Пол площадки — там же, где его оставил генератор: иначе это чья-то насыпь, крыша или яма.
	var relief: Array = []
	for x in range(rect.position.x, rect.end.x):
		if x < World.surface.size():
			relief.append(int(World.surface[x]))
	relief.sort()
	if not relief.is_empty() and absi(rect.end.y - int(relief[relief.size() / 2])) > FLOOR_DRIFT:
		return "тут всё перестроено"
	if not trees_ok and tree_in(rect):
		return "тут растёт дерево"
	# Клетки площадки и ряд пола под ней: вода, чужие машины и блоки, которых в природе нет.
	for y in range(rect.position.y, rect.end.y + 1):
		for x in range(rect.position.x, rect.end.x):
			var t: int = World.get_tile(x, y)
			if DB.is_liquid(t):
				return "тут вода"
			if World.machines.has(Vector2i(x, y)) or MADE.has(t):
				return "тут чья-то постройка"
	return ""


## Стоит ли на площадке или вплотную к ней дерево (растение высотой от TREE_H клеток).
static func tree_in(rect: Rect2i) -> bool:
	for p in World.plants:
		if not is_instance_valid(p):
			continue
		var kind: Dictionary = Plant.KINDS.get(String(p.kind), {})
		if int(kind.get("h", 0)) < TREE_H:
			continue
		var x: int = floori((p as Node2D).global_position.x / float(World.TILE))
		var half: int = (int(kind.get("w", 2)) + 1) / 2
		if x + half >= rect.position.x and x - half < rect.end.x:
			return true
	return false


## Колонки площадки, под которыми яма: [[x, глубина], …] — столько клеток вниз от пола он
## подсыплет землёй. Считается один раз, когда площадка занята.
static func site_fill(rect: Rect2i) -> Array:
	var out: Array = []
	for x in range(rect.position.x, rect.end.x):
		var depth: int = 0
		while depth < FILL_DEPTH and rect.end.y + depth < World.H - 3 \
				and not DB.tile_solid(World.get_tile(x, rect.end.y + depth)):
			depth += 1
		if depth > 0:
			out.append([x, depth])
	return out


# ------------------------------------------------------------------ ПРОВЕРКА ПЛАНА

## Проверить рисунок постройки из ответа головы. {ok, error, name, rows, legend, note, blocks}:
## rows — строки одной ширины («.» — воздух, справа дополнены им же), legend — «символ → ключ
## блока». Правила:
##   * строк и символов в строке — не больше площадки;
##   * блоки — только из keeper.palette; символ без legend — ошибка;
##   * нижняя строка не пустая, и каждый блок связан с ней через соседей (в том числе по
##     углу): ничего не висит в воздухе;
##   * блоков — не меньше BLOCKS_MIN.
##   * блоков каждого вида — не больше, чем у него есть (have: ключ → штук; −1 и нет ключа —
##     сколько угодно): из воздуха он не строит.
## Название и строка дневника в игру не идут: они только чистятся от лишнего.
static func check(plan: Dictionary, keeper: Dictionary, have: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"ok": false, "error": "", "name": "", "rows": [], "legend": {}, "note": "", "blocks": 0}
	var size: Vector2i = site_size(keeper)
	var raw_rows = plan.get("rows", null)
	var raw_legend = plan.get("legend", null)
	if not (raw_rows is Array) or (raw_rows as Array).is_empty():
		out["error"] = "rows: нужен список строк рисунка"
		return out
	if not (raw_legend is Dictionary):
		out["error"] = "legend: нужен объект «символ → блок»"
		return out
	if (raw_rows as Array).size() > size.y:
		out["error"] = "строк %d — на площадке помещается %d" % [(raw_rows as Array).size(), size.y]
		return out
	var width: int = 0
	var rows: Array = []
	for r in raw_rows:
		if not (r is String):
			out["error"] = "rows: строка рисунка — текст"
			return out
		# Пробел — тот же воздух; воздух в конце строки ничего не значит: модель часто дописывает
		# лишнюю точку, и из-за неё рисунок был бы «шире площадки».
		var row: String = String(r).replace(" ", ".").rstrip(".")
		width = maxi(width, row.length())
		rows.append(row)
	if width > size.x:
		out["error"] = "в строке %d символов — на площадке помещается %d" % [width, size.x]
		return out
	var allowed: Dictionary = palette(keeper)
	var legend: Dictionary = {}
	for ch in (raw_legend as Dictionary).keys():
		var sym: String = String(ch)
		var key: String = String(raw_legend[ch]).strip_edges() if raw_legend[ch] is String else ""
		if sym.length() != 1 or sym == "." or sym == " ":
			out["error"] = "legend: «%s» — нужен один символ, не точка и не пробел" % sym
			return out
		var found: String = ""
		for known in allowed:
			if String(known).to_lower() == key.to_lower():
				found = String(known)
		if found == "":
			out["error"] = "legend: «%s» — такого блока в списке нет (есть: %s)" % [key, ", ".join(PackedStringArray(allowed.keys()))]
			return out
		legend[sym] = found
	var blocks: Dictionary = {}
	var unknown: Dictionary = {}
	var used: Dictionary = {}
	for y in rows.size():
		rows[y] = String(rows[y]).rpad(width, ".")
		for x in width:
			var c: String = String(rows[y])[x]
			if c == ".":
				continue
			if not legend.has(c):
				unknown[c] = true
			else:
				used[legend[c]] = int(used.get(legend[c], 0)) + 1
			blocks[Vector2i(x, y)] = true
	if not unknown.is_empty():
		out["error"] = "символы без legend: %s" % "".join(PackedStringArray(unknown.keys()))
		return out
	for key in used:
		var limit: int = int(have.get(key, -1))
		if limit >= 0 and int(used[key]) > limit:
			out["error"] = "блока %s в рисунке %d, а есть только %d — рисуй из того, что есть" % [String(key), int(used[key]), limit]
			return out
	if blocks.size() < BLOCKS_MIN:
		out["error"] = "блоков %d — нужно не меньше %d" % [blocks.size(), BLOCKS_MIN]
		return out
	var hanging: int = _hanging(blocks, rows.size() - 1)
	if hanging < 0:
		out["error"] = "нижняя строка пустая: постройка должна стоять на земле"
		return out
	if hanging > 0:
		out["error"] = "висит в воздухе блоков: %d — каждый блок должен держаться за соседний или за землю" % hanging
		return out
	out["ok"] = true
	out["rows"] = rows
	out["legend"] = legend
	out["blocks"] = blocks.size()
	out["name"] = clean_text(plan.get("name", ""), NAME_MAX)
	out["note"] = clean_text(plan.get("note", ""), NOTE_MAX)
	return out


## Сколько блоков рисунка не связано с нижней строкой bottom (−1 — нижняя строка пустая).
static func _hanging(blocks: Dictionary, bottom: int) -> int:
	var seen: Dictionary = {}
	var todo: Array = []
	for c in blocks:
		if (c as Vector2i).y == bottom:
			seen[c] = true
			todo.append(c)
	if todo.is_empty():
		return -1
	while not todo.is_empty():
		var at: Vector2i = todo.pop_back()
		for dy in [-1, 0, 1]:
			for dx in [-1, 0, 1]:
				var n: Vector2i = at + Vector2i(dx, dy)
				if blocks.has(n) and not seen.has(n):
					seen[n] = true
					todo.append(n)
	return blocks.size() - seen.size()


## Текст из ответа головы для журнала: одна строка без управляющих знаков, не длиннее max_len.
static func clean_text(v, max_len: int) -> String:
	if not (v is String):
		return ""
	var out: String = ""
	for i in String(v).length():
		var c: String = String(v)[i]
		out += " " if c.unicode_at(0) < 0x20 else c
	return out.strip_edges().substr(0, max_len)


# ------------------------------------------------------------------ ЭТАЛОН ПЛОЩАДКИ

## Клетки площадки с постройкой для эталона хранителя: «клетка → тайл». Вся площадка —
## воздух, рисунок стоит на её полу посередине, яма под ней подсыпана. work — запись
## постройки: {rect: [x, y, w, h], rows, legend, fill}. Блок, которого в мире больше нет
## (файл мира сменили), — воздух.
static func cells(work: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var rect: Rect2i = work_rect(work)
	if rect.size.x <= 0:
		return out
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			out[Vector2i(x, y)] = IDs.T.AIR
	var rows: Array = work.get("rows", [])
	var legend: Dictionary = work.get("legend", {})
	var width: int = 0
	for r in rows:
		width = maxi(width, String(r).length())
	var origin: Vector2i = Vector2i(rect.position.x + (rect.size.x - width) / 2, rect.end.y - rows.size())
	for ry in rows.size():
		var row: String = String(rows[ry])
		for cx in row.length():
			var ch: String = row[cx]
			if ch == "." or not legend.has(ch):
				continue
			var tile: int = WorldPack.tile_id(String(legend[ch]))
			var cell: Vector2i = origin + Vector2i(cx, ry)
			if tile > IDs.T.AIR and rect.has_point(cell):
				out[cell] = tile
	for e in work.get("fill", []):
		if e is Array and e.size() == 2:
			for d in int(e[1]):
				out[Vector2i(int(e[0]), rect.end.y + d)] = FILL_TILE
	return out


## Прямоугольник площадки из записи постройки (пустой — запись кривая).
static func work_rect(work: Dictionary) -> Rect2i:
	var r = work.get("rect", null)
	if not (r is Array) or r.size() != 4:
		return Rect2i()
	var rect: Rect2i = Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3]))
	if rect.size.x < 1 or rect.size.y < 1 or rect.size.x > SITE_MAX.x or rect.size.y > SITE_MAX.y \
			or not Rect2i(0, 0, World.W, World.H).encloses(rect):
		return Rect2i()
	return rect


## Сколько блоков в рисунке постройки.
static func block_count(rows: Array) -> int:
	var n: int = 0
	for r in rows:
		for c in String(r):
			if c != ".":
				n += 1
	return n


# ------------------------------------------------------------------ ПРОСЬБА

## Просьба к голове: «придумай постройку». seq — номер просьбы, built — названия того, что
## он уже строил, error — почему не подошёл прошлый ответ ("" — это первая просьба), have —
## сколько каких блоков у него есть на эту постройку (ключ → штук; −1 — сколько угодно).
## Игроков в просьбе нет: только их число.
static func ask(keeper: Dictionary, seq: int, built: Array, error: String = "", have: Dictionary = {}) -> Dictionary:
	var size: Vector2i = site_size(keeper)
	var blocks: Array = []
	var allowed: Dictionary = palette(keeper)
	for key in allowed:
		blocks.append({"key": String(key), "name": DB.tile_name(int(allowed[key])), "have": int(have.get(key, -1))})
	var players: int = 0
	for h in Game.players:
		if KeeperPost._alive(h):
			players += 1
	var out: Dictionary = {"v": VERSION, "seq": seq, "t": int(Time.get_unix_time_from_system()), "kind": "build",
			"world": {"id": world_id(), "title": WorldPack.title(), "biome": World.biome, "day": Game.day_number,
					"players": players, "free": free_farms()},
			"keeper": {"name": String(keeper.get("name", "")), "prompt": String(keeper.get("prompt", ""))},
			"site": {"w": size.x, "h": size.y}, "palette": blocks, "examples": examples(keeper),
			"built": built.slice(maxi(0, built.size() - BUILT_MAX))}
	if error != "":
		out["error"] = error
	return out


## Ничьи фермы мира — что осталось от хозяев, которых не было дольше срока (NetLapse, ADR-018,
## этап С2): [{"what": «сундук ×3, копилка», "where": «40 клеток вправо, 6 вверх от поста»,
## "n": построек}], ближние к посту первыми. Ников в списке нет. Пусто — таких ферм нет.
static func free_farms() -> Array:
	var out: Array = []
	if World.keeper_cell.x < 0:
		return out
	for spot in NetLapse.spots(World.keeper_cell):
		out.append({"what": String(spot["what"]), "where": where_text(int(spot["dx"]), int(spot["dy"])), "n": int(spot["n"])})
	return out


## «40 клеток вправо, 6 вверх от поста» — где это от поста соседа.
static func where_text(dx: int, dy: int) -> String:
	var parts: PackedStringArray = PackedStringArray()
	# Строки — голове (модели), не игроку: не переводятся.
	if dx != 0:
		parts.append("%d кл. %s" % [absi(dx), "вправо" if dx > 0 else "влево"])   # i18n: нет
	if dy != 0:
		parts.append("%d кл. %s" % [absi(dy), "вниз" if dy > 0 else "вверх"])   # i18n: нет
	return ", ".join(parts) + " от поста" if not parts.is_empty() else "у самого поста"   # i18n: нет


## Примеры для головы: постройки файла мира, которые он держит, — те, что нарисованы одними
## блоками его списка (без машин, сундуков и «не трогать») и помещаются на площадке.
static func examples(keeper: Dictionary) -> Array:
	var out: Array = []
	if not WorldPack.active():
		return out
	var size: Vector2i = site_size(keeper)
	var allowed: Dictionary = palette(keeper)
	var keeps: Array = keeper.get("keeps", [])
	for s in WorldPack.data["structures"]:
		if out.size() >= EXAMPLES_MAX:
			break
		if not keeps.is_empty() and not keeps.has(String(s["name"])):
			continue
		var rows: Array = s["rows"]
		var legend: Dictionary = {}
		var good: bool = rows.size() <= size.y
		for ch in (s["legend"] as Dictionary):
			var key: String = tile_key(int(s["legend"][ch])) if int(s["legend"][ch]) > IDs.T.AIR else ""
			if key == "" or not allowed.has(key):
				good = false
			legend[String(ch)] = key
		for r in rows:
			if String(r).length() > size.x or String(r).contains(" "):
				good = false
		if good:
			out.append({"name": String(s["name"]), "rows": rows.duplicate(), "legend": legend})
	return out
