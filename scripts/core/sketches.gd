class_name Sketches
extends RefCounted
## Наброски мастерской (docs/adr/0011-workshop.md, «Наброски», #1659). Владелец, 20.12.2026:
## «скопировать выбранную область и прихранить в наброски: автор нарисовал домик и хочет его
## расклонировать — копирует в книжку, называет, потом вытаскивает и ставит где угодно».
##
## Набросок — кусок карты из рамки области: блоки, вода, фон, постройки с поворотом,
## настройками и содержимым, деревья. Альбом живёт в своём файле рядом с профилем
## (user://sketches.cfg; в тестовом прогоне — файл процесса, TestEnv) — из карты в карту.
## Ставит набросок редактор карты (MapEditor.place_sketch): кисть из вкладки «Наброски»
## палитры (EditorPalette.sketch).
##
## Набросок — словарь:
##   id      — число, не меняется (кисть в быстром ряду мастерской помнит его);
##   title   — имя, которое дал автор;
##   w, h    — размер, клеток;
##   tiles, fluid, sheath — по байту на клетку, ряд за рядом сверху вниз; в файле — сжато
##             и в base64 (pack / unpack); в памяти — PackedByteArray;
##   machines — состояния построек (MachineBase.save_state), клетка — от левого верхнего угла;
##   ropes   — канаты канатки, у которых обе опоры в наброске: [dx, dy, dx, dy] опор;
##   cabins  — гондолы на этих канатах: [dx, dy] опоры, у которой гондола стоит (без груза);
##   plants  — [dx, dy клетки земли от левого верхнего угла, вид, ДНК, подпись];
##   made    — когда сделан, unix-время.
## Чего в наброске нет: блок «старт» (он на карте один), терминалы (у них запись лора), тайники
## руин и пост соседа (их держит мир), работник на рабочем месте (живой котик — место встаёт
## свободным), коровки и всё, что не сажают семечком.

const PATH: String = "user://sketches.cfg"
const VERSION: int = 1
## Сколько набросков держит альбом.
const MAX: int = 40
## Клеток в одном наброске — не больше, чем в рамке области (MapEditor.AREA_MAX).
const MAX_CELLS: int = 12000
const TITLE_MAX: int = 40
## Ключи состояния постройки, которые в набросок не идут: неразборность, «держит сосед» и
## «поворачивать можно» — дело мира и главы, работник, носильщик и продавец — живые котики, хозяин —
## тот, кто поставит.
const DROP_KEYS: Array[String] = ["permanent", "kept", "turn_free", "worker", "carrier", "seller", "by", "raid_stopped",
		"bird_splash"]
## Ключи состояния постройки с клеткой мира: в наброске они — от левого верхнего угла рамки, а
## клетка вне рамки — NO_CELL. hold_from — сундук, куда заводной котик вернёт груз по «на место».
const CELL_KEYS: Array[String] = ["hold_from"]
const NO_CELL: Vector2i = Vector2i(-1, -1)
## Сундук, из которого кормушка червей берёт лакомство: [x, y, день] (WormFeeder.src). В наброске —
## тоже от угла рамки; сундук вне рамки — записи нет, кормушка найдёт другой.
const SUPPLY_KEY: String = "src"
## Зеркало направления постройки: 0 вправо ↔ 2 влево, вниз и вверх — как были, диагонали —
## на другую сторону (Beams.DIR: 4 вправо-вниз ↔ 5 влево-вниз, 6 влево-вверх ↔ 7 вправо-вверх).
const MIRROR_DIR: Array[int] = [2, 1, 0, 3, 5, 4, 7, 6]
## В поле dir у этих построек не сторона, а настройка: режим датчика, нота, основание счёта, время,
## груз ящика, вид проката. Зеркало её не трогает.
const DIR_IS_SETTING: Array[String] = ["Sensor", "Piano", "Counter", "Delay", "Blinker", "RequestBox", "SkiRental"]
## Положения идут парами 2k ↔ 2k + 1: световое зеркало «/» ↔ «\», ворота, кольцо и пульт заводного
## котика — вправо ↔ влево.
const DIR_IN_PAIRS: Array[String] = ["Mirror", "Goal", "Hoop", "Clockwork"]
## У этих построек dir — сторона, куда они светят, выдают или везут.
const LOOKS_ASIDE: Array[String] = ["Ember", "Burner", "Collector", "Accumulator", "Mixer", "Neuron", "Prism",
		"Dispenser", "Cart"]
## Имя наброска, которое альбом даёт сам: «Набросок 3».
const AUTO_TITLE: String = "Набросок %d"   # i18n: таблица

## Альбом в памяти: читается один раз на путь (тестовый прогон меняет путь), пишут add, rename,
## remove — сразу в файл.
static var _cache: Array = []
static var _cache_path: String = ""
## Картинка наброска по id — палитра и рамка вставки (thumb).
static var _thumbs: Dictionary = {}
## Сколько раз альбом менялся (палитра перерисовывает вкладку).
static var version: int = 0


static func path() -> String:
	return TestEnv.file(PATH) if TestEnv.active() else PATH


## Все наброски альбома по порядку: сначала старые.
static func all() -> Array:
	var p: String = path()
	if _cache_path != p:
		_cache_path = p
		_cache = _read(p)
		_thumbs.clear()
		version += 1
	return _cache


## Набросок по id ({} — такого нет).
static func find(id: int) -> Dictionary:
	for s in all():
		if int(s["id"]) == id:
			return s
	return {}


## Последний набросок альбома ({} — альбом пуст).
static func last() -> Dictionary:
	var list: Array = all()
	return list[list.size() - 1] if not list.is_empty() else {}


## Положить набросок в альбом. Альбом полон — самый старый уходит. Возвращает id.
static func add(s: Dictionary) -> int:
	var list: Array = all()
	var c: Dictionary = s.duplicate()
	c["id"] = _new_id()
	c["title"] = clean_title(String(c.get("title", "")), next_title())
	c["made"] = int(Time.get_unix_time_from_system())
	list.append(c)
	while list.size() > MAX:
		_thumbs.erase(int(list[0]["id"]))
		list.remove_at(0)
	_write()
	return int(c["id"])


## Переименовать. Пустое имя — прежнее остаётся. true — имя сменилось.
static func rename(id: int, title: String) -> bool:
	var s: Dictionary = find(id)
	if s.is_empty():
		return false
	var t: String = clean_title(title, String(s["title"]))
	if t == String(s["title"]):
		return false
	s["title"] = t
	_write()
	return true


## Убрать набросок из альбома. true — был и убран.
static func remove(id: int) -> bool:
	var list: Array = all()
	for i in list.size():
		if int(list[i]["id"]) == id:
			list.remove_at(i)
			_thumbs.erase(id)
			_write()
			return true
	return false


## Очистить альбом (сценарии: после себя).
static func clear() -> void:
	all().clear()
	_thumbs.clear()
	_write()


## Имя для нового наброска: «Набросок N» — N на единицу больше числа набросков в альбоме и
## самого большого номера такого имени (после удаления имя не повторится).
static func next_title() -> String:
	var n: int = all().size()
	var re: RegEx = RegEx.new()
	re.compile("(\\d+)$")
	for s in all():
		var t: String = String(s["title"])
		var m: RegExMatch = re.search(t)
		if m != null and (t == AUTO_TITLE % int(m.get_string(1)) or t == Tr.s(AUTO_TITLE) % int(m.get_string(1))):
			n = maxi(n, int(m.get_string(1)))
	return Tr.s(AUTO_TITLE) % (n + 1)


## Имя без лишнего: одна строка, не длиннее TITLE_MAX; пусто — fallback.
static func clean_title(t: String, fallback: String) -> String:
	var s: String = t.replace("\n", " ").replace("\r", " ").replace("\t", " ").strip_edges()
	while s.contains("  "):
		s = s.replace("  ", " ")
	s = s.left(TITLE_MAX).strip_edges()
	return s if s != "" else fallback


static func _new_id() -> int:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.randomize()
	var id: int = rng.randi_range(1, 0x7FFFFFFF)
	while not find(id).is_empty():
		id = rng.randi_range(1, 0x7FFFFFFF)
	return id


# ------------------------------------------------------------------ СНЯТЬ С КАРТЫ

## Набросок из клеток рамки r (World): блоки, вода, фон, постройки, деревья. Тайник руин и пост
## соседа не берутся — их держит мир; сундук лагеря становится обычным сундуком. {} — рамка
## пустая или больше MAX_CELLS.
static func capture(r: Rect2i) -> Dictionary:
	var rect: Rect2i = r.intersection(Rect2i(0, 0, World.W, World.H))
	if not rect.has_area() or rect.get_area() > MAX_CELLS:
		return {}
	var w: int = rect.size.x
	var h: int = rect.size.y
	var tiles: PackedByteArray = PackedByteArray()
	var fluid: PackedByteArray = PackedByteArray()
	var sheath: PackedByteArray = PackedByteArray()
	tiles.resize(w * h)
	fluid.resize(w * h)
	sheath.resize(w * h)
	var filled: int = 0
	for y in h:
		for x in w:
			var c: Vector2i = rect.position + Vector2i(x, y)
			var i: int = y * w + x
			var t: int = World.get_tile(c.x, c.y)
			# Терминал — запись лора мира, а не блок: в набросок не идёт.
			if World.terminals.has(c) or t < 0 or t > 255:
				t = IDs.T.AIR
			tiles[i] = t
			fluid[i] = clampi(World.fluid_level(c), 0, 255) if t == IDs.T.AIR or t == IDs.T.WATER else 0
			sheath[i] = clampi(World.sheath_at(c), 0, 255)
			if t != IDs.T.AIR or fluid[i] > 0 or sheath[i] != World.SHEATH_NONE:
				filled += 1
	var machines: Array = []
	var taken: Dictionary = {}
	for c in World.machines:
		if not rect.has_point(c):
			continue
		var m = World.machines[c]
		if m == null or not is_instance_valid(m) or m.is_queued_for_deletion() or not m.has_method("save_state"):
			continue
		if m is KeeperPost or (bool(m.permanent) and c != World.camp_chest_cell and not (m is CatBed)):
			continue   # тайник руин и пост соседа — часть мира
		var st: Dictionary = (m.save_state() as Dictionary).duplicate(true)
		for k in DROP_KEYS:
			st.erase(k)
		for k in CELL_KEYS:
			var at: Variant = st.get(k)
			if at is Vector2i:
				st[k] = (at as Vector2i) - rect.position if rect.has_point(at) else NO_CELL
		var from: Variant = st.get(SUPPLY_KEY)
		if from is Array and (from as Array).size() >= 3:
			var chest: Vector2i = Vector2i(int(from[0]), int(from[1]))
			if rect.has_point(chest):
				st[SUPPLY_KEY] = [chest.x - rect.position.x, chest.y - rect.position.y, int(from[2])]
			else:
				st.erase(SUPPLY_KEY)
		st["cell"] = c - rect.position
		machines.append(st)
		taken[c] = true
		filled += 1
	# Канатка: канат — если обе его опоры в наброске; гондола на таком канате — у ближней станции.
	var ropes: Array = []
	var cabins: Array = []
	var cw: Cableway = World.cableway
	if cw != null:
		for a in cw.links:
			for b in cw.links[a]:
				var ca: Vector2i = a
				var cb: Vector2i = b
				if ca.y * World.W + ca.x < cb.y * World.W + cb.x and taken.has(ca) and taken.has(cb):
					ropes.append([ca.x - rect.position.x, ca.y - rect.position.y, cb.x - rect.position.x, cb.y - rect.position.y])
		for cab in cw.cabins:
			var stop: Vector2i = cab["a"] if float(cab["f"]) < 0.5 else cab["b"]
			if taken.has(cab["a"]) and taken.has(cab["b"]):
				cabins.append([stop.x - rect.position.x, stop.y - rect.position.y])
	var plants: Array = []
	for p in World.plants:
		if not is_instance_valid(p) or not (p as Plant).alive:
			continue
		var pl: Plant = p
		if not _seedable(pl.kind):
			continue
		# Растение стоит на земле: его клетка — земля, ствол — над ней. В наброске оно, если ствол
		# в рамке.
		var g: Vector2i = World.world_to_cell(pl.global_position)
		if not rect.has_point(g + Vector2i(0, -1)):
			continue
		plants.append([g.x - rect.position.x, g.y - rect.position.y, pl.kind, int(pl.dna), String(pl.by)])
		filled += 1
	if filled == 0:
		return {}
	return {"v": VERSION, "title": "", "w": w, "h": h, "tiles": tiles, "fluid": fluid, "sheath": sheath,
			"machines": machines, "ropes": ropes, "cabins": cabins, "plants": plants}


## Клетки мира в состоянии постройки st (CELL_KEYS, SUPPLY_KEY) — от угла рамки at, как перед
## вставкой.
static func cells_to_world(st: Dictionary, at: Vector2i) -> void:
	for k in CELL_KEYS:
		var c: Variant = st.get(k)
		if c is Vector2i and (c as Vector2i).x >= 0:
			st[k] = at + (c as Vector2i)
	var from: Variant = st.get(SUPPLY_KEY)
	if from is Array and (from as Array).size() >= 3:
		st[SUPPLY_KEY] = [at.x + int(from[0]), at.y + int(from[1]), int(from[2])]


## Растение, которое сажают семечком: дерево, куст, колоски. Коровку и то, что ставит мир, — нет.
static func _seedable(kind: String) -> bool:
	return Plant.SEED_KIND.values().has(kind) and not Plant.is_fixed(kind)


# ------------------------------------------------------------------ ЗЕРКАЛО

## Есть ли в наброске s постройка вида kind.
static func has_kind(s: Dictionary, kind: String) -> bool:
	for st in s.get("machines", []):
		if String((st as Dictionary).get("kind", "")) == kind:
			return true
	return false


## Направление d постройки вида kind в зеркале.
static func mirror_dir(kind: String, d: int) -> int:
	if DIR_IS_SETTING.has(kind):
		return d
	if DIR_IN_PAIRS.has(kind):
		return d ^ 1
	return MIRROR_DIR[d] if d >= 0 and d < MIRROR_DIR.size() else d


## Куда смотрит постройка из наброска: стрелка у её края в рамке вставки (MapEditor._draw_sketch).
## Пресс — куда выдаёт. ZERO — стороны у постройки нет.
static func look(st: Dictionary) -> Vector2:
	var kind: String = String(st.get("kind", ""))
	var d: int = int(st.get("dir", 0)) & 7
	if LOOKS_ASIDE.has(kind):
		return Vector2(Beams.DIR[d]).normalized()
	if kind == "Press":
		return Vector2(Beams.DIR[(d + 2) & 3])
	if kind != "Mirror" and DIR_IN_PAIRS.has(kind):
		return Vector2.LEFT if d & 1 == 1 else Vector2.RIGHT
	return Vector2.ZERO


## Стекло светового зеркала dir: половина его отрезка от середины клетки, вправо, в долях клетки.
static func glass_of(d: int) -> Vector2:
	var rise: float = 0.17 if (d & 7) >= 4 else 0.4
	return Vector2(0.4, rise if d & 1 == 1 else -rise)


## Блок tid в зеркале: снежная горка смотрит в другую сторону.
static func _mirror_tile(tid: int) -> int:
	if tid == IDs.T.SNOW_RAMP_R:
		return IDs.T.SNOW_RAMP_L
	if tid == IDs.T.SNOW_RAMP_L:
		return IDs.T.SNOW_RAMP_R
	return tid


## Состояние постройки m — в зеркале наброска шириной w: на месте. Кроме направления — всё, что
## запомнило сторону: веса нейрона по граням, луч защёлки, очередь прилавка, котик пульта и его
## краска, клетки CELL_KEYS и сундук кормушки.
static func _mirror_machine(m: Dictionary, w: int) -> void:
	var kind: String = String(m.get("kind", ""))
	var c: Vector2i = m.get("cell", Vector2i.ZERO)
	m["cell"] = Vector2i(w - 1 - c.x, c.y)
	if m.has("dir"):
		m["dir"] = mirror_dir(kind, int(m["dir"]))
	if m.has("out_dir"):
		m["out_dir"] = MIRROR_DIR[int(m["out_dir"]) & 7]
	for k in CELL_KEYS:
		var at: Variant = m.get(k)
		if at is Vector2i and (at as Vector2i).x >= 0:
			m[k] = Vector2i(w - 1 - (at as Vector2i).x, (at as Vector2i).y)
	var from: Variant = m.get(SUPPLY_KEY)
	if from is Array and (from as Array).size() >= 3:
		m[SUPPLY_KEY] = [w - 1 - int(from[0]), int(from[1]), int(from[2])]
	match kind:
		"Neuron":
			var old: Variant = m.get("weights")
			if old is Array and (old as Array).size() == 4:
				var weights: Array = (old as Array).duplicate()
				for side in 4:
					weights[MIRROR_DIR[side]] = old[side]
				m["weights"] = weights
		"Screen":
			var rows: Variant = m.get("dots")
			if rows is Array:
				m["dots"] = LightScreen.mirrored(rows)
		"Stall":
			m["side"] = -int(m.get("side", -1))
		"Clockwork":
			m["face"] = -int(m.get("face", 1))
			var cat: Variant = m.get("cat")
			if cat is Vector2i:
				m["cat"] = Vector2i(-(cat as Vector2i).x, (cat as Vector2i).y)
			var spots: Variant = m.get("paint")
			if spots is Array:
				var paint: Array = (spots as Array).duplicate()
				for i in range(0, paint.size(), 2):
					paint[i] = -int(paint[i])
				m["paint"] = paint


## Набросок, отражённый слева направо: блоки, фон, постройки (их направление — тоже), канатка и
## деревья. Схема из лучей светит так же, только в другую сторону. Исключение — призма: зелёный у
## неё всегда слева по ходу луча, синий — справа, и в зеркале они меняются местами
## (MapEditor.flip_sketch об этом говорит).
static func mirrored(s: Dictionary) -> Dictionary:
	var w: int = int(s["w"])
	var h: int = int(s["h"])
	var out: Dictionary = s.duplicate()
	for key in ["tiles", "fluid", "sheath"]:
		var src: PackedByteArray = s[key]
		var dst: PackedByteArray = PackedByteArray()
		dst.resize(src.size())
		for y in h:
			for x in w:
				var v: int = src[y * w + (w - 1 - x)]
				dst[y * w + x] = _mirror_tile(v) if key == "tiles" else v
		out[key] = dst
	var machines: Array = []
	for st in s["machines"]:
		var m: Dictionary = (st as Dictionary).duplicate(true)
		_mirror_machine(m, w)
		machines.append(m)
	out["machines"] = machines
	var ropes: Array = []
	for e in s.get("ropes", []):
		ropes.append([w - 1 - int(e[0]), int(e[1]), w - 1 - int(e[2]), int(e[3])])
	out["ropes"] = ropes
	var cabins: Array = []
	for e in s.get("cabins", []):
		cabins.append([w - 1 - int(e[0]), int(e[1])])
	out["cabins"] = cabins
	var plants: Array = []
	for row in s["plants"]:
		var r: Array = (row as Array).duplicate()
		r[0] = w - 1 - int(r[0])
		plants.append(r)
	out["plants"] = plants
	return out


# ------------------------------------------------------------------ ФАЙЛ

static func _read(p: String) -> Array:
	var cfg: ConfigFile = ConfigFile.new()
	if Profile.fetch(cfg, p) != OK:
		return []
	var out: Array = []
	var v: Variant = cfg.get_value("sketches", "list", [])
	if v is Array:
		for raw in v:
			var s: Dictionary = unpack(raw)
			if s.is_empty() or out.size() >= MAX:
				continue
			var dup: bool = false
			for o in out:
				dup = dup or int(o["id"]) == int(s["id"])
			if not dup:
				out.append(s)
	return out


static func _write() -> void:
	var list: Array = []
	for s in all():
		list.append(pack(s))
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value("sketches", "list", list)
	Profile.store(cfg, path())
	version += 1


## Набросок для файла: клетки — сжатые байты в base64.
static func pack(s: Dictionary) -> Dictionary:
	var out: Dictionary = {"v": VERSION, "id": int(s["id"]), "title": String(s["title"]), "w": int(s["w"]),
			"h": int(s["h"]), "machines": s["machines"], "plants": s["plants"], "made": int(s.get("made", 0))}
	# Канатка — только если есть: файл альбома без неё не растёт.
	for key in ["ropes", "cabins"]:
		if not (s.get(key, []) as Array).is_empty():
			out[key] = s[key]
	for key in ["tiles", "fluid", "sheath"]:
		var b: PackedByteArray = s[key]
		out[key] = Marshalls.raw_to_base64(b.compress(FileAccess.COMPRESSION_DEFLATE))
	return out


## Набросок из файла — только простые поля и в пределах: битое — {}.
static func unpack(v) -> Dictionary:
	if not (v is Dictionary):
		return {}
	var d: Dictionary = v
	var w: int = int(d.get("w", 0))
	var h: int = int(d.get("h", 0))
	var id: int = int(d.get("id", 0))
	if w <= 0 or h <= 0 or w * h > MAX_CELLS or id <= 0 or int(d.get("v", 0)) > VERSION:
		return {}
	var out: Dictionary = {"v": VERSION, "id": id, "w": w, "h": h, "made": int(d.get("made", 0)),
			"title": clean_title(String(d.get("title", "")), AUTO_TITLE % 1)}
	for key in ["tiles", "fluid", "sheath"]:
		var raw: Variant = d.get(key, "")
		var b: PackedByteArray = PackedByteArray()
		if raw is String:
			var z: PackedByteArray = Marshalls.base64_to_raw(String(raw))
			if not z.is_empty():
				b = z.decompress(w * h, FileAccess.COMPRESSION_DEFLATE)
		if b.size() != w * h:
			return {}
		out[key] = b
	var tiles: PackedByteArray = out["tiles"]
	for i in tiles.size():
		if not DB.tile_defs.has(int(tiles[i])):
			tiles[i] = IDs.T.AIR   # блок из сборки новее этой — пусто
	out["tiles"] = tiles
	var machines: Array = []
	var mv: Variant = d.get("machines", [])
	if mv is Array:
		for st in mv:
			if not (st is Dictionary):
				continue
			var c: Variant = (st as Dictionary).get("cell")
			if not (c is Vector2i) or (c as Vector2i).x < 0 or (c as Vector2i).y < 0 \
					or (c as Vector2i).x >= w or (c as Vector2i).y >= h:
				continue
			if String((st as Dictionary).get("kind", "")) == "":
				continue
			for k in DROP_KEYS:
				(st as Dictionary).erase(k)   # альбом старой сборки помнил продавца и носильщика
			machines.append(st)
	out["machines"] = machines
	# Канаты и гондолы: числа в пределах рамки; кривая запись — без них.
	for key in ["ropes", "cabins"]:
		var rows: Array = []
		var rv: Variant = d.get(key, [])
		var size: int = 4 if key == "ropes" else 2
		if rv is Array:
			for row in rv:
				if not (row is Array) or (row as Array).size() != size:
					continue
				var fits: bool = true
				for k in size:
					var lim: int = w if k % 2 == 0 else h
					fits = fits and int(row[k]) >= 0 and int(row[k]) < lim
				if fits:
					var nums: Array = []
					for k in size:
						nums.append(int(row[k]))
					rows.append(nums)
		out[key] = rows
	var plants: Array = []
	var pv: Variant = d.get("plants", [])
	if pv is Array:
		for row in pv:
			if row is Array and (row as Array).size() >= 3 and _seedable(String(row[2])):
				plants.append([int(row[0]), int(row[1]), String(row[2]), int(row[3]) if row.size() > 3 else 0,
						String(row[4]).left(24) if row.size() > 4 else ""])
	out["plants"] = plants
	return out


# ------------------------------------------------------------------ КАРТИНКА

## Картинка наброска: клетка — точка цвета блока; вода — голубая, фон — тёмный, постройка —
## жёлтая, дерево — зелёное у ствола. Палитра рисует её в ячейке, рамка вставки — над картой.
static func thumb(s: Dictionary) -> Texture2D:
	if s.is_empty():
		return null
	var id: int = int(s["id"])
	if _thumbs.has(id):
		return _thumbs[id]
	var img: Image = image(s)
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	if id > 0:
		_thumbs[id] = tex
	return tex


static func image(s: Dictionary) -> Image:
	var w: int = int(s["w"])
	var h: int = int(s["h"])
	var img: Image = Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var tiles: PackedByteArray = s["tiles"]
	var fluid: PackedByteArray = s["fluid"]
	var sheath: PackedByteArray = s["sheath"]
	var cols: Dictionary = {}
	for y in h:
		for x in w:
			var i: int = y * w + x
			var t: int = tiles[i]
			var c: Color = Color(0, 0, 0, 0)
			if t != IDs.T.AIR and t != IDs.T.WATER:
				if not cols.has(t):
					cols[t] = DB.tile_color(t)
				c = cols[t]
				c.a = 1.0
			elif t == IDs.T.WATER or fluid[i] > 0:
				c = Color(0.35, 0.6, 1.0, 0.85)
			elif sheath[i] != World.SHEATH_NONE:
				c = Color(0.45, 0.36, 0.3, 0.9)
			img.set_pixel(x, y, c)
	for st in s["machines"]:
		var c: Vector2i = (st as Dictionary).get("cell", Vector2i(-1, -1))
		if c.x >= 0 and c.x < w and c.y >= 0 and c.y < h:
			img.set_pixel(c.x, c.y, Color(1.0, 0.85, 0.35))
	for row in s["plants"]:
		var x: int = int(row[0])
		for dy in [1, 2]:
			var y: int = int(row[1]) - dy
			if x >= 0 and x < w and y >= 0 and y < h:
				img.set_pixel(x, y, Color(0.4, 0.85, 0.35))
	return img
