class_name Blast
extends RefCounted
## Взрыв (docs/adr/0035-blast.md, #1527): динамит и атомная бомба — постройки с фитилём
## (Dynamite, AtomBomb), а здесь — что взрыв делает с миром. Детская игра: взрыв никого не
## ранит и не ломает постройки, а цена заряда выше любой выгоды от находок.
##
##   * Динамит выбивает мягкие блоки и роняет предмет с каждой Balance.DYNAMITE_DROP_EVERY-й клетки.
##     Атомный заряд вырывает сухую породу и укладывает её по краям; земля и песок
##     уплотняются, местами остаются карманы лавы. Предметов нет.
##   * Не трогает (guard_cells, breaks): постройки и клетку под каждой, землю под растениями и
##     могилками, чертёж соседа по миру, фундаменты (World.protected_rects), воду и лаву.
##   * След бомбы (aftermath): кольцо вокруг области оплавляется — песок в стекло, внизу атомное
##     стекло, в породе жилы кристалла глитча и обсидиан. Что чем станет, решает хэш клетки.
##   * Где нельзя (refusal_pack): у домов котиков, у Большого дерева, а на выделенном сервере —
##     у чужих построек (NetLapse). Там фитиль не загорается и заряд не ставится.
##   * Волна (wave): героев рядом подбрасывает, и они приземляются мягко; тени разбегаются.
##
## Считает тот, кто считает мир (хост, одиночная): клетки и предметы уходят клиентам обычным
## путём (дельты клеток, ItemEntity), вспышка и толчок своему герою — событием Fx.BLAST.

## Порода, в которой от жара растут кристаллы и плавится обсидиан.
const HOSTS: Array[int] = [IDs.T.STONE, IDs.T.SANDSTONE, IDs.T.DIRT]
## Руды и стройматериалы не становятся трофеями, даже если попали на нижний край.
const MELTABLE: Array[int] = [IDs.T.STONE, IDs.T.SANDSTONE, IDs.T.DIRT, IDs.T.GRASS, IDs.T.MOSS, IDs.T.SAND]
## Соль хэша клетки: порядок находок и выпавших предметов не совпадает с другими хэшами мира.
const SALT: int = 0x424C5354   # «BLST»
## Бит «атомная» в аргументе события Fx.BLAST; младшие семь бит — радиус в клетках.
const FX_ATOMIC: int = 128
const NOTE_COLOR: Color = Color(1.0, 0.75, 0.55)
const ADJACENT: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
## Крепкое, что всё же осыпается, если повисло над проломом: это порода, а не постройка.
## Панели, сталь, двери базы и коренная порода висят, как висели.
const LOOSE_HARD: Array[int] = [IDs.T.CRYSTAL_ORE, IDs.T.OBSIDIAN]
## Срез неба: меньше стольких открытых столбцов подряд — это шахта, а не воронка.
const SKY_RUN: int = 4
## Клиент считает срез неба через столько секунд после события взрыва.
const SKY_DELAYS: Array[float] = [1.0, 3.0]
## Столько клеток тумана широкая волна снимает за кадр после взрыва.
const REVEAL_STEP: int = 900
## На столько клеток над рельефом ищем воздух для завала (он не выше семи блоков).
const BANK_SKY: int = 9
## На сколько рядов вверх искать место воде, если воронку засыпало целиком (_pour_up).
const BOMB_POUR_ROWS: int = 40
## Сколько клеток воздуха просматривает вода поднятого пруда, ища дно (_return_pond), и куда течёт.
const BOMB_POUR_CELLS: int = 2400
const POUR_WAYS: Array[Vector2i] = [Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]

## Последний взрыв — что вышло (detonate): сценарии и ревизия.
static var last: Dictionary = {}
## Сколько взрывов было с запуска (сценарии).
static var count: int = 0
## Размах последнего пролома по столбцам: столбец → (верхняя строка, нижняя строка).
static var _spans: Dictionary[int, Vector2i] = {}
## Что волна перемешивает (_shock_mix): природная порода и мягкие руды. Крепкое (жилы кристалла,
## обсидиан), постройки и блоки игроков стоят на месте.
## Трава и мох стоят: зелёный верх в глубине выглядел бы ошибкой (уплотнённые — уже камень и мешаются).
const MIXABLE: Array[int] = [IDs.T.STONE, IDs.T.SANDSTONE, IDs.T.DIRT, IDs.T.SAND,
		IDs.T.COAL_ORE, IDs.T.COPPER_ORE, IDs.T.IRON_ORE, IDs.T.SULFUR_ORE, IDs.T.SCRAP_ORE, IDs.T.FOSSIL]
## Природное, кроме MIXABLE: рядом с ним пустоту пещеры мешать можно. Рядом со всем остальным
## (доски, стекло, двери, панели — блоки игрока и построек) клетки стоят.
const NATURAL: Array[int] = [IDs.T.AIR, IDs.T.GRASS, IDs.T.MOSS, IDs.T.CRYSTAL_ORE, IDs.T.OBSIDIAN,
		IDs.T.ATOM_GLASS, IDs.T.BEDROCK, IDs.T.TREE, IDs.T.LEAVES]
## Столбики породы под клетками под охраной в последнем проломе (_pedestals). Осыпь их не
## трогает: над пещерной щелью столбик осел бы на клетку, а клетка под охраной осталась бы
## висеть над ним (сид 31337, куст над пещерой).
static var _pedestal: Dictionary = {}
## Сколько блоков последнего пролома не уместилось в завал и спрессовано о дно.
static var _pressed: int = 0
## Пустота, которую уже вынула чаша этого взрыва (_bowl): пролом берёт остаток общего предела
## rock_cap. Вне detonate — ноль.
static var _void_spent: int = 0
## Снимок воды и тел на время плана взрыва (_scan_begin). Пустая область — снимка нет.
static var _scan_box: Rect2i = Rect2i()
static var _scan_inner: Rect2i = Rect2i()
static var _scan_wet: Dictionary = {}
static var _scan_damp: Dictionary = {}
## Клетки с водой (без лавы): под ней пролом оставляет породу (_pedestals).
static var _scan_water: Dictionary = {}
static var _scan_bodies: Array[Rect2] = []
## Дворы ярмарки и защищённые дома в рамке снимка (обычно пусто: заряд у домов не горит). Клетка
## вне них не спрашивает World.is_protected: тот на каждую клетку перебирает все дворы мира.
static var _scan_fences: Array[Rect2i] = []


# ------------------------------------------------------------------ КРУГ И КОЛЬЦО

## Большой заряд — для своего свободного мира, средний — для свободной игры на сервере,
## малый — для глав кампании.
static func bomb_radius() -> int:
	if Game.mission != null:
		return Balance.BOMB_RADIUS
	return Balance.BOMB_NET_RADIUS if Net.is_online() else Balance.BOMB_WIDE_RADIUS


## Ядро пролома, предел оторванных блоков и карманов лавы для волны радиуса r.
static func rock_core(r: int) -> int:
	if r == Balance.BOMB_WIDE_RADIUS:
		return Balance.BOMB_WIDE_ROCK_CORE
	return Balance.BOMB_NET_ROCK_CORE if r >= Balance.BOMB_NET_RADIUS else mini(r, Balance.BOMB_ROCK_CORE)


static func rock_cap(r: int) -> int:
	if r == Balance.BOMB_WIDE_RADIUS:
		return Balance.BOMB_WIDE_ROCKFALL
	return Balance.BOMB_NET_ROCKFALL if r >= Balance.BOMB_NET_RADIUS else Balance.BOMB_ROCKFALL


static func bowl_depth(r: int) -> int:
	if r == Balance.BOMB_WIDE_RADIUS:
		return Balance.BOMB_BOWL_DEPTH
	return Balance.BOMB_NET_BOWL_DEPTH if r >= Balance.BOMB_NET_RADIUS else 0


## На сколько клеток (в среднем по лучу) волна сдвигает породу наружу.
static func mix_shift(r: int) -> int:
	if r == Balance.BOMB_WIDE_RADIUS:
		return Balance.BOMB_MIX_SHIFT
	return Balance.BOMB_NET_MIX_SHIFT if r >= Balance.BOMB_NET_RADIUS else 0


static func lava_cap(r: int) -> int:
	if r == Balance.BOMB_WIDE_RADIUS:
		return Balance.BOMB_WIDE_LAVA
	return Balance.BOMB_NET_LAVA if r >= Balance.BOMB_NET_RADIUS else Balance.BOMB_LAVA


static func depth(r: int) -> int:
	return Balance.BOMB_WIDE_DEPTH if r == Balance.BOMB_WIDE_RADIUS else r


## Круг без шипов по осям; широкую область сплющиваем по вертикали.
static func offsets(r: int) -> Array[Vector2i]:
	return _offsets(r, depth(r))


## Посчитать заранее то, что зависит только от радиуса (лучи перемешивания): пока горит фитиль,
## а не в кадре детонации.
static func warm(r: int) -> void:
	if mix_shift(r) > 0:
		_mix_rays(r)


static func _offsets(rx: int, ry: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var x2: int = rx * (rx + 1)
	var y2: int = ry * (ry + 1)
	for dy in range(-ry, ry + 1):
		var row: int = x2 * (y2 - dy * dy)
		var half: int = mini(rx, floori(sqrt(float(row) / float(y2)))) if y2 > 0 else rx
		for dx in range(-half, half + 1):
			out.append(Vector2i(dx, dy))
	return out


static func _inside(dx: int, dy: int, rx: int, ry: int) -> bool:
	if absi(dx) > rx or absi(dy) > ry:
		return false
	var x2: int = rx * (rx + 1)
	var y2: int = ry * (ry + 1)
	return dx * dx * y2 + dy * dy * x2 <= x2 * y2


## Клетки круга взрыва вокруг center.
static func disc(center: Vector2i, r: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for o in offsets(r):
		out.append(center + o)
	return out


## Кольцо в одну клетку вокруг круга: край следа. У радиуса 7 — 48 клеток.
## Идём по строкам большего круга от краёв внутрь до первой клетки меньшего: у широкой
## волны это три с половиной сотни клеток вместо перебора всех семи тысяч. Порядок — как
## у перебора: строки сверху вниз, в строке слева направо.
static func ring(center: Vector2i, r: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var ry: int = depth(r)
	var x2: int = (r + 1) * (r + 2)
	var y2: int = (ry + 1) * (ry + 2)
	for dy in range(-ry - 1, ry + 2):
		var half: int = mini(r + 1, floori(sqrt(float(x2 * (y2 - dy * dy)) / float(y2)))) if y2 > 0 else r + 1
		var inner: int = half
		while inner >= 0 and not _inside(inner, dy, r, ry):
			inner -= 1
		if inner < 0:
			for dx in range(-half, half + 1):
				out.append(center + Vector2i(dx, dy))
			continue
		for dx in range(-half, -inner):
			out.append(center + Vector2i(dx, dy))
		for dx in range(inner + 1, half + 1):
			out.append(center + Vector2i(dx, dy))
	return out


## Хэш клетки для порядка: один и тот же взрыв в одном и том же месте даёт одно и то же.
static func mix(c: Vector2i) -> int:
	return posmod(hash(Vector3i(c.x, c.y, SALT)), 1000003)


# ------------------------------------------------------------------ ЧТО ВЗРЫВ БЕРЁТ

## Берёт ли взрыв блок вида tid: не воздух, не жидкость и мягче плиты мастерской.
static func soft_tile(tid: int) -> bool:
	return tid != IDs.T.AIR and not DB.is_liquid(tid) and DB.tile_hard(tid) < Balance.BLAST_HARD_MAX


## Под защитой ли клетка (двор ярмарки, дом котика): в плане взрыва — по снимку рамки.
static func _fenced(c: Vector2i) -> bool:
	if Game.creative:
		return false
	if not _scan_box.has_point(c):
		return World.is_protected(c)
	for fence: Rect2i in _scan_fences:
		if fence.has_point(c):
			return World.is_protected(c)
	return false


## Клетки, которые взрыв вокруг center не трогает, какой бы блок в них ни стоял (клетка → true):
## опора под каждой постройкой, земля под растениями и могилками, чертёж соседа по миру. reach —
## на сколько клеток от центра смотреть.
static func guard_cells(center: Vector2i, reach: int, down: int = -1) -> Dictionary:
	var height: int = reach if down < 0 else down
	var area := Rect2i(center - Vector2i(reach, height), Vector2i(reach * 2 + 1, height * 2 + 1))
	var out: Dictionary = {}
	for c in World.machines:
		var under: Vector2i = c + Vector2i.DOWN
		if not area.has_point(under):
			continue
		var m = World.machines[c]
		if is_instance_valid(m) and not m.is_queued_for_deletion():
			out[under] = true
	for p in World.plants:
		if not is_instance_valid(p) or not (p as Plant).alive:
			continue
		for at in [(p as Plant).home_pos, (p as Plant).global_position]:
			var g: Vector2i = World.world_to_cell(at)
			if area.has_point(g):
				out[g] = true
	for rec in World.graves:
		if rec.has("lift"):
			continue   # могилку несут в лапах (#1528): она встанет на новом месте
		var under: Vector2i = Vector2i(int(rec.get("x", -9999)), int(rec.get("y", -9999)) + 1)
		if area.has_point(under):
			out[under] = true
	var post: KeeperPost = World.keeper_post()
	if post != null and is_instance_valid(post) and not post.rules().is_empty():
		var plan: Dictionary = post.blueprint()
		for c in plan:
			if area.has_point(c):
				out[c] = true
	return out


## Выбьет ли взрыв клетку c: блок мягкий, клетка в мире, не под охраной (guards) и не фундамент
## (в мастерской карта своя — фундаменты копаются, как лапами).
static func breaks(c: Vector2i, guards: Dictionary) -> bool:
	if not World.in_bounds(c.x, c.y) or guards.has(c):
		return false
	if not soft_tile(World.get_tile_v(c)):
		return false
	return not _fenced(c)


# ------------------------------------------------------------------ ГДЕ НЕЛЬЗЯ

## На сколько клеток от центра заряда радиуса r взрывать нельзя рядом с домами и чужими
## постройками: круг, кольцо следа и запас.
static func keep_out(r: int) -> int:
	return r + 1 + Balance.BLAST_GUARD


## Чья чужая постройка m мешает взрыву игрока uid (0 — не мешает): считает выделенный сервер,
## хозяйство её хозяина ещё не стало общим по сроку, а uid — не он и не его друг хозяйства.
## То же правило, что у разбора чужих построек (NetLapse.dismantle_barred, Ф5).
static func foreign_owner(m, uid: int) -> int:
	if not NetLapse.active() or m == null or not is_instance_valid(m):
		return 0
	var owner: int = NetLapse.builder_of(m)
	if owner <= 0 or not NetLapse.keeps(owner) or NetLapse.may_take(owner, uid):
		return 0
	return owner


## Почему заряд радиуса r в клетке center взрывать нельзя ("" — можно). uid — кто поджигает
## (0 — неизвестно: на выделенном сервере такому мешает любая постройка с хозяином). Tr.pack:
## хост говорит это и герою клиента — переведёт тот, кто прочтёт. В мастерской можно всё.
static func refusal_pack(center: Vector2i, r: int, uid: int) -> String:
	if Game.creative:
		return ""
	var reach: int = keep_out(r)
	var height: int = keep_out(depth(r))
	# Для широкой волны не закрываем глубокую шахту только потому, что высоко над ней город.
	var area := Rect2i(center - Vector2i(reach, height), Vector2i(reach * 2 + 1, height * 2 + 1))
	# Двор соседа по ярмарке: его клетки взрыв не трогает, поэтому запас — одна клетка за кольцом,
	# а не BLAST_GUARD. Взрывать рядом со двором можно, сам двор цел.
	var lot_reach: int = r + 1 + Balance.BLAST_LOT_GUARD
	var lot_height: int = depth(r) + 1 + Balance.BLAST_LOT_GUARD
	var near := Rect2i(center - Vector2i(lot_reach, lot_height), Vector2i(lot_reach * 2 + 1, lot_height * 2 + 1))
	for site in Game.fair.sites.lots.values():
		if Rect2i(site - Vector2i(12, 5), Vector2i(25, 10)).intersects(near):
			return Tr.word("Рядом чужие постройки: здесь взрывать нельзя.")
	for rect in World.protected_rects:
		if (rect as Rect2i).intersects(area):
			return Tr.word("Здесь взрывать нельзя: рядом дома котиков.")
	var yard: Rect2i = World.yard_area()
	if yard.has_area() and World.yard_stands() and yard.intersects(area):
		return Tr.word("У Большого дерева взрывать нельзя: это дом.")
	if not NetLapse.active():
		return ""
	for c in World.machines:
		if not area.has_point(c):
			continue
		var owner: int = foreign_owner(World.machines[c], uid)
		if owner <= 0:
			continue
		var who: String = NetLapse.nick_of(owner)
		if who != "":
			return Tr.pack("Рядом постройки котика %s: здесь взрывать нельзя.", [who])
		return Tr.word("Рядом чужие постройки: здесь взрывать нельзя.")
	return ""


# ------------------------------------------------------------------ ВЗРЫВ

static func _compressed(tid: int) -> int:
	match tid:
		IDs.T.DIRT, IDs.T.GRASS, IDs.T.MOSS:
			return IDs.T.STONE
		IDs.T.SAND:
			return IDs.T.SANDSTONE
	return tid


## За пределами пролома замена твёрдого твёрдым не меняет рельеф и не будит воду.
static func compaction(center: Vector2i, r: int, guards: Dictionary, footprint: Array[Vector2i]) -> Dictionary[Vector2i, int]:
	var changes: Dictionary[Vector2i, int] = {}
	var map: PackedByteArray = World.tiles
	var forbidden: Array[Rect2i] = []
	var box := Rect2i(center - Vector2i(r, depth(r)), Vector2i(2 * r + 1, 2 * depth(r) + 1))
	if not Game.creative:
		for rect: Rect2i in World.protected_rects:
			if rect.intersects(box):
				forbidden.append(rect)
	# Пруды соседей по ярмарке проверяем через тот же реестр, что при обычной копке.
	var fair: bool = not Game.creative and not Game.fair.sites.lots.is_empty()
	# Клеток в широкой волне семь тысяч, меняется из них десятая часть: замену берём из
	# таблицы по номеру тайла, размеры мира — из локальных переменных.
	var dense := PackedByteArray()
	dense.resize(IDs.TILE_COUNT)
	for tid in IDs.TILE_COUNT:
		dense[tid] = _compressed(tid)
	var w: int = World.W
	var h: int = World.H
	var inside: bool = Rect2i(0, 0, w, h).encloses(box)
	for c in footprint:
		if not inside and (c.x < 0 or c.x >= w or c.y < 0 or c.y >= h):
			continue
		var before: int = map[c.y * w + c.x]
		var after: int = dense[before]
		if after == before or guards.has(c):
			continue
		var blocked: bool = false
		for rect: Rect2i in forbidden:
			if rect.has_point(c):
				blocked = true
				break
		if not blocked and (not fair or Game.fair.sites.site_at(c) == 0):
			changes[c] = after
	return changes


static func _dry(c: Vector2i) -> bool:
	if _scan_box.has_point(c):
		return not _scan_wet.has(c)
	return World.fluid_level(c) == 0 and World.lava_level(c) == 0


## Слой вокруг жидких клеток не проламываем. Даже тонкий невидимый слой воды учитывается.
static func _dry_edge(c: Vector2i) -> bool:
	if _scan_inner.has_point(c):
		return not _scan_damp.has(c)
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if not _dry(c + Vector2i(dx, dy)):
				return false
	return true


## Снимок на время плана одного взрыва: где вода и лава, какие клетки с ними соседствуют и где
## стоят тела. Без него каждая проверка кромки спрашивала мир восемнадцать раз, а проверка
## тела перебирала группы узлов на каждую клетку завала: на поверхности это была половина
## кадра детонации. Жидкость и тела за время плана не меняются.
static func _scan_begin(center: Vector2i, r: int) -> void:
	var reach := Vector2i(r + 4, depth(r) + 4)
	var box: Rect2i = Rect2i(center - reach, reach * 2 + Vector2i.ONE).intersection(Rect2i(0, 0, World.W, World.H))
	_scan_wet.clear()
	_scan_damp.clear()
	_scan_water.clear()
	_scan_bodies.clear()
	var fluid: PackedByteArray = World.fluid
	var lava: PackedByteArray = World.lava
	var has_lava: bool = lava.size() == World.W * World.H
	var dry_row := PackedByteArray()
	dry_row.resize(box.size.x)
	for y in range(box.position.y, box.end.y):
		var from: int = y * World.W + box.position.x
		# Сухой ряд сравнивается целиком, без цикла скрипта по клеткам.
		if fluid.slice(from, from + box.size.x) == dry_row and (not has_lava or lava.slice(from, from + box.size.x) == dry_row):
			continue
		for x in box.size.x:
			if fluid[from + x] != 0 or (has_lava and lava[from + x] != 0):
				var wet := Vector2i(box.position.x + x, y)
				_scan_wet[wet] = true
				if fluid[from + x] != 0:
					_scan_water[wet] = true
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						_scan_damp[wet + Vector2i(dx, dy)] = true
	var heroes: Array = Game.players if not Game.players.is_empty() else [Game.local_player]
	for h in heroes:
		if h != null and is_instance_valid(h) and not bool(h.get("dead")):
			_scan_bodies.append(Rect2((h as Node2D).global_position - Vector2(6.0, 11.0), Vector2(12.0, 22.0)))
	for group in ["phantom", "cat_mob"]:
		for n in World.get_tree().get_nodes_in_group(group):
			if is_instance_valid(n):
				_scan_bodies.append(Rect2((n as Node2D).global_position - Vector2(6.0, 8.0), Vector2(12.0, 16.0)))
	_scan_box = box
	_scan_inner = box.grow(-1)
	_scan_fences = _fences(box)


static func _scan_end() -> void:
	_scan_box = Rect2i()
	_scan_inner = Rect2i()
	_scan_wet.clear()
	_scan_damp.clear()
	_scan_water.clear()
	_scan_bodies.clear()


## Стоит ли в клетке герой, тень или котик-моб. В плане взрыва — по снимку, иначе спрашиваем мир.
static func _body(c: Vector2i) -> bool:
	if not _scan_box.has_area():
		return World._body_in_cell(c)
	var cell: Rect2 = Rect2(Vector2(c * World.TILE), Vector2(World.TILE, World.TILE)).grow(-1.0)
	for body: Rect2 in _scan_bodies:
		if body.intersects(cell):
			return true
	return false


## Ищем только воздух своей пещеры/поверхности, не складываем камень за глухой стеной.
## Над землёй — полоса в BANK_SKY клеток: выше завал не поднимается, а обход всего неба
## над волной шириной 159 клеток занимал заметную часть кадра детонации.
static func _blast_air(center: Vector2i, r: int) -> Dictionary:
	if World.get_tile_v(center) != IDs.T.AIR or not _dry(center):
		return {}
	var air: Dictionary = {}
	var height: int = depth(r) + 2
	# Клеток здесь тысячи: обход — по номерам клеток в плоских массивах, словарь — в конце.
	var tiles: PackedByteArray = World.tiles
	var fluid: PackedByteArray = World.fluid
	var lava: PackedByteArray = World.lava
	var surface: PackedInt32Array = World.surface
	var w: int = World.W
	var wet: PackedByteArray = fluid.duplicate() if fluid.size() == tiles.size() else PackedByteArray()
	wet.resize(tiles.size())
	var has_lava: bool = lava.size() == tiles.size()
	# Первая и последняя клетка каждого столбца внутри эллипса (_inside) — один раз на столбец.
	var x2: int = (r + 2) * (r + 3)
	var y2: int = height * (height + 1)
	var left: int = maxi(center.x - r - 2, 0)
	var right: int = mini(center.x + r + 2, w - 1)
	var top := PackedInt32Array()
	var bottom := PackedInt32Array()
	for x in range(left, right + 1):
		var dx: int = x - center.x
		var half: int = height
		while half >= 0 and dx * dx * y2 + half * half * x2 > x2 * y2:
			half -= 1
		top.append(maxi(maxi(center.y - half, surface[x] - BANK_SKY), 0) * w + x)
		bottom.append(mini(center.y + half, World.H - 1) * w + x)
	# Занятое, мокрое и уже найденное — одна метка: клетку берём, только если там 0.
	var start: int = center.y * w + center.x
	wet[start] = 1
	var queue := PackedInt32Array([start])
	var head: int = 0
	while head < queue.size():
		var idx: int = queue[head]
		head += 1
		var col: int = idx % w - left
		for way in 4:
			var at: int = idx - w
			var to: int = col
			if way == 1:
				at = idx + w
			elif way == 2:
				at = idx - 1
				to = col - 1
			elif way == 3:
				at = idx + 1
				to = col + 1
			if to < 0 or to >= top.size() or at < top[to] or at > bottom[to]:
				continue
			if tiles[at] != IDs.T.AIR or wet[at] != 0 or (has_lava and lava[at] != 0):
				continue
			wet[at] = 1
			queue.append(at)
	for idx: int in queue:
		air[Vector2i(idx % w, idx / w)] = true
	return air


static func _landing_open(c: Vector2i, guards: Dictionary) -> bool:
	return not guards.has(c) and not World.machines.has(c) and _dry_edge(c) \
			and not _fenced(c) and not _body(c)


## Завалы остаются на сухих плечах за ядром, не заполняют только что открытый пролом.
## У самой кромки завал низкий и поднимается на блок за столбец: насыпь, а не стенка
## в семь блоков над обрывом (кадры поверхности, сид 31337).
static func _rock_banks(center: Vector2i, core: int, air: Dictionary, guards: Dictionary) -> Array[Array]:
	var banks: Array[Array] = [[], []]
	var tiles: PackedByteArray = World.tiles
	var solid: PackedByteArray = World._solid_tbl
	var w: int = World.W
	var last_row: int = World.H - 1
	# Место в завале: ранг, затем столбец слева направо и строка снизу вверх — одним числом:
	# родная сортировка чисел, без сравнения лямбдой.
	var keys: Array[PackedInt64Array] = [PackedInt64Array(), PackedInt64Array()]
	for c: Vector2i in air:
		if absi(c.x - center.x) < core + 2 or (c.y < last_row and solid[tiles[(c.y + 1) * w + c.x]] == 0) \
				or not _landing_open(c, guards):
			continue
		var dx: int = absi(c.x - center.x) - core - 2
		var side: int = 0 if c.x < center.x else 1
		for lift in range(mini(clampi(6 - dx / 5 + mix(c) % 3, 2, 7), dx + 1 + mix(c) % 2)):
			var at: Vector2i = c + Vector2i.UP * lift
			if not air.has(at) or (lift > 0 and not _landing_open(at, guards)):
				break
			var rank: int = dx * 2 + lift * 5 + absi(c.y - center.y) + mix(c) % 3
			keys[side].append((rank << 32) | (at.x << 16) | (0xFFFF - at.y))
	for side in 2:
		keys[side].sort()
		for key: int in keys[side]:
			banks[side].append(Vector3i((key >> 16) & 0xFFFF, 0xFFFF - (key & 0xFFFF), key >> 32))
	return banks


## При равном расстоянии рыхлая порода отрывается раньше камня. Небольшой разброс по
## клеткам даёт сколы на кромке, но не меняет радиус целыми столбцами.
static func _fracture_rank(c: Vector2i, center: Vector2i, core: int, tid: int) -> int:
	var rank: int = (c - center).length_squared()
	match tid:
		IDs.T.AIR:
			return rank
		IDs.T.STONE:
			rank += 2 * core
		IDs.T.SANDSTONE:
			rank += core
		_:
			rank -= core
	return maxi(0, rank + (mix(c) % 5 - 2) * maxi(1, core / 3))


## Округлый фронт идёт от центра через воздух и отрываемую породу, не перескакивает
## через твёрдую стену. Пока в завале есть место, один блок даёт один блок завала, не предмет.
## Когда места нет (тесная выработка, глухой карман), волна прессует породу о дно пролома:
## из Balance.BOMB_PRESS блоков выходит один уплотнённый (_press). Полость остаётся и там.
static func _rockfall(center: Vector2i, r: int, guards: Dictionary, changes: Dictionary[Vector2i, int]) -> Array[Vector3i]:
	# Взрыв снимок уже сделал; расчёт без взрыва (сценарии) делает свой и убирает его за собой.
	var own: bool = not _scan_box.has_area()
	if own:
		_scan_begin(center, r)
	var moves: Array[Vector3i] = _tear(center, r, guards, changes)
	if own:
		_scan_end()
	return moves


static func _tear(center: Vector2i, r: int, guards: Dictionary, changes: Dictionary[Vector2i, int]) -> Array[Vector3i]:
	var moves: Array[Vector3i] = []
	_pressed = 0
	_spans.clear()
	_pedestal = {}
	var air: Dictionary = _blast_air(center, r)
	if air.is_empty():
		return moves
	var wide: bool = r == Balance.BOMB_WIDE_RADIUS
	var core: int = rock_core(r)
	# Чаша и пролом вынимают пустоту из одного предела: «экскаватор» не растёт от чаши.
	var cap: int = rock_cap(r) - _void_spent
	if cap <= 0:
		return moves
	var slots: Array[Array] = _rock_banks(center, core, air, guards)
	# В узкой пещере уменьшаем само ядро, а не обрезаем круг двумя вертикальными стенами.
	# Малому заряду ядро не уменьшаем: его круг и так уже ширины волны.
	if wide and slots[0].size() + slots[1].size() < cap / 3:
		core = maxi(4, core - 4)
		slots = _rock_banks(center, core, air, guards)
	var limit: int = core * (core + 1)
	var bands: Array[Array] = []
	for rank in range(limit + 1):
		bands.append([])
	bands[0].append(center)
	var filled := [0, 0]
	var seen := {center: true}
	# Соседей у фронта тысячи: тайлы, размеры мира и глубину волны держим под рукой.
	var tiles: PackedByteArray = World.tiles
	var w: int = World.W
	var h: int = World.H
	var ry: int = depth(r)
	var breakable := PackedByteArray()
	breakable.resize(IDs.TILE_COUNT)
	for tid: int in MELTABLE:
		breakable[tid] = 1 if soft_tile(tid) else 0
	var pedestal: Dictionary = _pedestals(center, core, ry, guards)
	_pedestal = pedestal
	var hollow: Dictionary = {}
	var pressed: Array[Vector2i] = []
	for rank in range(limit + 1):
		var head: int = 0
		while head < bands[rank].size():
			var c: Vector2i = bands[rank][head]
			head += 1
			hollow[c] = true
			var tid: int = tiles[c.y * w + c.x]
			if tid != IDs.T.AIR:
				var side: int = 0 if c.x < center.x else 1
				if filled[side] >= slots[side].size():
					side = 1 - side
				changes[c] = IDs.T.AIR
				if filled[side] < slots[side].size():
					var slot: Vector3i = slots[side][filled[side]]
					var to := Vector2i(slot.x, slot.y)
					filled[side] += 1
					changes[to] = _compressed(tid)
					moves.append(Vector3i(c.y * World.W + c.x, to.y * World.W + to.x, tid))
				else:
					pressed.append(c)
				if moves.size() + pressed.size() == cap:
					_settle(center, pressed, hollow, guards, changes, moves)
					return moves
			for offset: Vector2i in ADJACENT:
				var at: Vector2i = c + offset
				if absi(at.x - center.x) >= core + 2 or seen.has(at) or at.x < 0 or at.y < 0 or at.x >= w or at.y >= h \
						or not _inside(at.x - center.x, at.y - center.y, r, ry):
					continue
				seen[at] = true
				var material: int = tiles[at.y * w + at.x]
				var cost: int = _fracture_rank(at, center, core, material)
				if cost > limit:
					continue
				if material == IDs.T.AIR:
					if not _dry(at) or World.machines.has(at):
						continue
				elif breakable[material] == 0 or pedestal.has(at) or guards.has(at) or World.machines.has(at) \
						or _fenced(at) or not _dry_edge(at):
					continue
				bands[maxi(rank, cost)].append(at)
	_settle(center, pressed, hollow, guards, changes, moves)
	return moves


## Ударная волна перемешивает породу во всём круге: по каждому лучу от центра блоки сдвигаются
## наружу на несколько клеток, крайние уходят к самому пролому. Вместе с породой волна мнёт и
## пустоты пещер: под землёй в круге почти один камень (бурый и фиолетовый — это подкраска по
## глубине), и перестановка камня с камнем на глаз не видна — видно, как пещеры и жилы
## вытягиваются лучами. Это перестановка: сколько было каждого блока и пустоты, столько и
## осталось — копать бомбой не выходит, руды не больше. Стоят: пролом, завал, находки, лава,
## всё под охраной, клетки в двух шагах от воды и лавы (стенки водоёма держат воду, как держали),
## небо над землёй, клетки у построек, растений, предметов и героев и у блоков игрока (доски,
## стекло, двери — комнату не засыпает). Сколько клеток поменялось.
static func _shock_mix(center: Vector2i, r: int, guards: Dictionary, changes: Dictionary[Vector2i, int],
		fixed: Array[Dictionary] = []) -> int:
	var shift: int = mix_shift(r)
	if shift <= 0:
		return 0
	var ry: int = depth(r)
	var w: int = World.W
	var tiles: PackedByteArray = World.tiles
	var mixable := PackedByteArray()
	mixable.resize(IDs.TILE_COUNT)
	var dense := PackedByteArray()
	dense.resize(IDs.TILE_COUNT)
	for tid in IDs.TILE_COUNT:
		dense[tid] = _compressed(tid)
	for tid: int in MIXABLE:
		mixable[tid] = 1
	# Маска — в той же нумерации клеток, что и лучи (_mix_rays): одна проверка на клетку.
	var frame := Rect2i(center - Vector2i(r, ry), Vector2i(r * 2 + 1, ry * 2 + 1))
	var span: int = r * 2 + 1
	var blocked: PackedByteArray = _mix_blocked(center, r, frame, guards, changes, fixed)
	# Выше задней стены — небо и вал: там ничего не мешаем.
	for x in span:
		var wall: int = World.wall_top(clampi(center.x - r + x, 0, w - 1)) + 1
		for y in range(0, mini(wall - frame.position.y, ry * 2) + 1):
			blocked[y * span + x] = 1
	var fenced: bool = not Game.creative and not _fences(frame).is_empty()
	# Карта с уже записанным планом: что стоит в клетке сейчас, читаем из массива, без словаря.
	var plan: PackedByteArray = tiles.duplicate()
	for c: Vector2i in changes:
		plan[c.y * w + c.x] = changes[c]
	var first: int = frame.position.y * w + frame.position.x
	var moved: int = 0
	var ray_index: int = 0
	for ray: PackedInt32Array in _mix_rays(r):
		ray_index += 1
		var cells := PackedInt32Array()
		var stuff := PackedByteArray()
		for code: int in ray:
			if blocked[code] != 0:
				continue
			var idx: int = first + code / span * w + code % span
			var was: int = tiles[idx]
			var now: int = plan[idx]
			if was == IDs.T.AIR:
				# Пустота пещеры, не новый пролом.
				if now != IDs.T.AIR:
					continue
			# Порода — нетронутая и уплотнённая. Что стало другим (пролом, находки, лава), стоит.
			elif mixable[was] == 0 or (now != was and now != dense[was]):
				continue
			if fenced and _fenced(Vector2i(idx % w, idx / w)):
				continue
			cells.append(idx)
			stuff.append(now)
		var n: int = cells.size()
		if n < 3:
			continue
		# Сдвиг на луче от 0,45 до 1,35 среднего: соседние лучи разные, жилы рвутся «звездой».
		var k: int = clampi(roundi(float(shift) * (0.45 + 0.009 * float(mix(Vector2i(ray_index - 1, r)) % 101))), 1, n - 1)
		for i in n:
			var took: int = stuff[(i - k + n) % n]
			if took != stuff[i]:
				changes[Vector2i(cells[i] % w, cells[i] / w)] = took
				moved += 1
	return moved


## Лучи круга радиуса r для перемешивания: на каждый луч — клетки круга в его секторе от центра
## к краю, закодированные как (dy + depth) × (2r + 1) + (dx + r). Круг эллиптический (depth(r)
## по вертикали), расстояние и угол меряем в «круглых» координатах. Считаем один раз на радиус.
static var _rays_cache: Dictionary = {}


static func _mix_rays(r: int) -> Array[PackedInt32Array]:
	if _rays_cache.has(r):
		return _rays_cache[r]
	var ry: int = depth(r)
	var aspect: float = float(ry) / float(r)
	var bins: int = maxi(16, roundi(float(r) * Balance.BOMB_MIX_RAYS))
	var span: int = r * 2 + 1
	var keyed: Array[PackedInt64Array] = []
	keyed.resize(bins)
	for o: Vector2i in offsets(r):
		var along := Vector2(float(o.x), float(o.y) / aspect)
		var key: int = int(along.length() / float(r) * 1000000.0)
		var bin: int = int((along.angle() + PI) / TAU * float(bins)) % bins
		keyed[bin].append((key << 32) | ((o.y + ry) * span + o.x + r))
	var rays: Array[PackedInt32Array] = []
	for bin in bins:
		var list: PackedInt64Array = keyed[bin]
		list.sort()
		var ray := PackedInt32Array()
		for v: int in list:
			ray.append(v & 0xFFFFFFFF)
		rays.append(ray)
	_rays_cache[r] = rays
	return rays


## Маска клеток рамки box, которые перемешивание не трогает (1 — стоит): в двух шагах от воды и
## лавы, рядом с блоком не природы (доски, стекло, двери — комната игрока), под охраной, у
## построек, растений, предметов, героев, новых клеток жидкости из плана и всё, что этот взрыв
## уже записал в мир (fixed: чаша, вал, застывшая лава).
static func _mix_blocked(center: Vector2i, r: int, box: Rect2i, guards: Dictionary,
		changes: Dictionary[Vector2i, int], fixed: Array[Dictionary] = []) -> PackedByteArray:
	var bw: int = box.size.x
	var bh: int = box.size.y
	var blocked := PackedByteArray()
	var natural := PackedByteArray()
	natural.resize(IDs.TILE_COUNT)
	for tid: int in MIXABLE:
		natural[tid] = 1
	for tid: int in NATURAL:
		natural[tid] = 1
	# Запас вокруг клетки по её тайлу: порода — нет, не природа — одна клетка, жидкость — две.
	var margin := PackedByteArray()
	margin.resize(IDs.TILE_COUNT)
	for tid in IDs.TILE_COUNT:
		margin[tid] = 2 if DB.is_liquid(tid) else 1 - natural[tid]
	var tiles: PackedByteArray = World.tiles
	var fluid: PackedByteArray = World.fluid
	var lava: PackedByteArray = World.lava
	var has_fluid: bool = fluid.size() == tiles.size()
	var has_lava: bool = lava.size() == tiles.size()
	var w: int = World.W
	var h: int = World.H
	var marks: Array[Vector3i] = []   # (x, y, запас)
	# Край мира не трогаем: там маска закрыта.
	var inside: Rect2i = box.intersection(Rect2i(1, 1, w - 2, h - 2))
	var open_row := PackedByteArray()
	open_row.resize(bw)
	open_row.fill(1)
	for x in range(inside.position.x - box.position.x, inside.end.x - box.position.x):
		open_row[x] = 0
	var shut_row := PackedByteArray()
	shut_row.resize(bw)
	shut_row.fill(1)
	for y in bh:
		var at: int = box.position.y + y
		blocked.append_array(open_row if at >= inside.position.y and at < inside.end.y else shut_row)
	# Вода и лава — с запасом в две клетки; не природа — в одну. Сухой ряд — почти каждый —
	# узнаём сравнением целиком, без цикла по его клеткам.
	var x0: int = maxi(box.position.x - 2, 0)
	var x1: int = mini(box.end.x + 2, w)
	var dry_row := PackedByteArray()
	dry_row.resize(x1 - x0)
	for y in range(maxi(box.position.y - 2, 0), mini(box.end.y + 2, h)):
		var row: int = y * w
		var damp: bool = (has_fluid and fluid.slice(row + x0, row + x1) != dry_row) \
				or (has_lava and lava.slice(row + x0, row + x1) != dry_row)
		for x in range(x0, x1):
			var need: int = margin[tiles[row + x]]
			if damp and ((has_fluid and fluid[row + x] > 0) or (has_lava and lava[row + x] > 0)):
				need = 2
			if need != 0:
				marks.append(Vector3i(x, y, need))
	for c: Vector2i in changes:
		if DB.is_liquid(changes[c]):
			marks.append(Vector3i(c.x, c.y, 2))
	for c: Vector2i in guards:
		marks.append(Vector3i(c.x, c.y, 0))
	# Уже записанное этим взрывом в мир (чаша, вал, застывшая лава): воздух чаши под прежним
	# рельефом — не пещера, блоки вала — не порода; перемешав их, волна ставила столб посреди воронки.
	for part: Dictionary in fixed:
		for c: Vector2i in part:
			marks.append(Vector3i(c.x, c.y, 0))
	for c: Vector2i in _pedestal:
		marks.append(Vector3i(c.x, c.y, 0))
	for c: Vector2i in _mix_keep(center, r):
		marks.append(Vector3i(c.x, c.y, 1))
	for m: Vector3i in marks:
		for y in range(maxi(m.y - m.z, box.position.y), mini(m.y + m.z + 1, box.end.y)):
			var row: int = (y - box.position.y) * bw - box.position.x
			for x in range(maxi(m.x - m.z, box.position.x), mini(m.x + m.z + 1, box.end.x)):
				blocked[row + x] = 1
	return blocked


## Рамки, внутри которых клетки области area могут быть под защитой (World.is_protected): дворы
## ярмарки с мостками и защищённые дома. Пусто — в области защищать нечего.
static func _fences(area: Rect2i) -> Array[Rect2i]:
	var out: Array[Rect2i] = []
	for site: Vector2i in Game.fair.sites.lots.values():
		var lot := Rect2i(site - Vector2i(24, 10), Vector2i(49, 21))
		if lot.intersects(area):
			out.append(lot)
	for rect: Rect2i in World.protected_rects:
		if rect.intersects(area):
			out.append(rect)
	return out


## Где стоят постройки, растения (и коровки), лежащие предметы и тела героев, теней и
## котиков-мобов: рядом с ними перемешивание клеток не трогает (_mix_blocked).
static func _mix_keep(center: Vector2i, r: int) -> Array[Vector2i]:
	var spots: Array[Vector2i] = []
	var area := Rect2i(center - Vector2i(r + 2, depth(r) + 2), Vector2i(r * 2 + 5, depth(r) * 2 + 5))
	for c: Vector2i in World.machines:
		if area.has_point(c):
			spots.append(c)
	for plant in World.plants:
		if not is_instance_valid(plant):
			continue
		for at: Vector2 in [plant.home_pos, plant.global_position]:
			var cell: Vector2i = World.world_to_cell(at)
			if area.has_point(cell):
				spots.append(cell)
	var scene: Node = World.get_tree().current_scene
	if scene != null:
		for node in scene.get_children():
			if node is ItemEntity:
				var cell: Vector2i = World.world_to_cell((node as Node2D).global_position)
				if area.has_point(cell):
					spots.append(cell)
	var bodies: Array[Rect2] = _scan_bodies
	if not _scan_box.has_area():
		bodies = []
		var heroes: Array = Game.players if not Game.players.is_empty() else [Game.local_player]
		var others: Array = World.get_tree().get_nodes_in_group("phantom") + World.get_tree().get_nodes_in_group("cat_mob")
		for n in heroes + others:
			if n != null and is_instance_valid(n):
				bodies.append(Rect2((n as Node2D).global_position - Vector2(6.0, 11.0), Vector2(12.0, 22.0)))
	for body: Rect2 in bodies:
		var from: Vector2i = World.world_to_cell(body.position)
		var to: Vector2i = World.world_to_cell(body.end)
		for y in range(from.y, to.y + 1):
			for x in range(from.x, to.x + 1):
				if area.has_point(Vector2i(x, y)):
					spots.append(Vector2i(x, y))
	return spots


## Последняя осыпь волны. После пролома, чаши, вала и перемешивания в воронке оставались
## одиночные клетки в воздухе (сид 12345: камень под самым зарядом) и столбики шириной в клетку
## на дне чаши и на валу (сид 31337, 4242). Висящая клетка падает на дно своего столбца; верх
## столбика, у которого и сам он, и клетка под ним без соседей по бокам, съезжает на ту сторону,
## где ниже. Блок всегда уходит вниз, поэтому осыпь кончается. Двигается только природная
## порода и то, что положил сам взрыв: доски и стекло игрока, клетки под охраной, постройки и
## мокрое стоят. Сколько блоков сдвинулось.
static func _tidy(center: Vector2i, r: int, guards: Dictionary, changes: Dictionary[Vector2i, int]) -> int:
	var bottom: int = mini(center.y + depth(r) + 4, World.H - 2)
	var w: int = World.W
	# Работаем по копии карты с уже записанным планом: форму проверяем чтением массива, без
	# словаря на каждую клетку.
	var tiles: PackedByteArray = World.tiles
	var virt: PackedByteArray = tiles.duplicate()
	var solid: PackedByteArray = World._solid_tbl
	# Очередь — номера клеток сверху вниз: родная сортировка чисел, без сравнения лямбдой.
	var order := PackedInt64Array()
	for c: Vector2i in changes:
		var idx: int = c.y * w + c.x
		virt[idx] = changes[c]
		if changes[c] != IDs.T.AIR and tiles[idx] != IDs.T.AIR:
			continue
		order.append(idx)
		order.append(idx - w)
		order.append(idx + w)
		order.append(idx - 1)
		order.append(idx + 1)
	order.sort()
	var queue := PackedInt32Array()
	var last_idx: int = -1
	for idx: int in order:
		if idx != last_idx and idx > w and idx < virt.size() - w:
			queue.append(idx)
		last_idx = idx
	var moved: int = 0
	var head: int = 0
	while head < queue.size() and head < 60000:
		var idx: int = queue[head]
		head += 1
		# Сначала дешёвое — форма: у висящей клетки и у верха столбика пусто слева, справа и сверху.
		if solid[virt[idx]] == 0 or solid[virt[idx - 1]] != 0 or solid[virt[idx + 1]] != 0 or solid[virt[idx - w]] != 0:
			continue
		var c := Vector2i(idx % w, idx / w)
		if not _tidy_loose(c, virt[idx], guards, changes):
			continue
		var to := Vector2i(-1, -1)
		if solid[virt[idx + w]] == 0:
			to = _tidy_landing(c.x, c.y + 1, bottom, virt, solid)
		else:
			var below: int = idx + w
			if solid[virt[below - 1]] != 0 or solid[virt[below + 1]] != 0:
				continue
			var west: Vector2i = _tidy_landing(c.x - 1, c.y, bottom, virt, solid)
			var east: Vector2i = _tidy_landing(c.x + 1, c.y, bottom, virt, solid)
			to = west if west.y > east.y or (west.y == east.y and mix(c) % 2 == 0) else east
		if to.y <= c.y or not _landing_open(to, guards):
			continue
		var tid: int = virt[idx]
		var to_idx: int = to.y * w + to.x
		changes[to] = tid
		changes[c] = IDs.T.AIR
		virt[to_idx] = tid
		virt[idx] = IDs.T.AIR
		moved += 1
		for again: int in [idx + w, to_idx, to_idx - 1, to_idx + 1]:
			queue.append(again)
	return moved


## Сдвинет ли последняя осыпь клетку c с блоком tid: природная порода или то, что положил сам
## взрыв. Доски и стекло игрока, клетки под охраной, постройки и мокрое стоят.
static func _tidy_loose(c: Vector2i, tid: int, guards: Dictionary, changes: Dictionary[Vector2i, int]) -> bool:
	if not (soft_tile(tid) or LOOSE_HARD.has(tid)):
		return false
	if not MIXABLE.has(tid) and not MELTABLE.has(tid) and not changes.has(c):
		return false
	return not guards.has(c) and not _pedestal.has(c) and not World.machines.has(c) \
			and not _fenced(c) and _dry_edge(c)


## Куда ляжет блок, падающий в столбце x с высоты from: первая пустая клетка над опорой.
## (−1, −1) — опоры нет до bottom или по пути мокро.
static func _tidy_landing(x: int, from: int, bottom: int, virt: PackedByteArray, solid: PackedByteArray) -> Vector2i:
	if x < 1 or x >= World.W - 1:
		return Vector2i(-1, -1)
	var w: int = World.W
	for y in range(from, bottom + 1):
		if solid[virt[y * w + x]] != 0:
			return Vector2i(-1, -1)
		if not _dry(Vector2i(x, y)):
			return Vector2i(-1, -1)
		if solid[virt[(y + 1) * w + x]] != 0:
			return Vector2i(x, y)
	return Vector2i(-1, -1)


## Растения, чья клетка земли внутри круга волны (Game.blast_plants решает, что валить).
static func _flatten_plants(center: Vector2i, r: int) -> int:
	var ry: int = depth(r)
	var hit: Array[int] = []
	for i in World.plants.size():
		var plant = World.plants[i]
		if not is_instance_valid(plant) or not bool(plant.alive):
			continue
		var cell: Vector2i = World.world_to_cell(plant.home_pos) - center
		if _inside(cell.x, cell.y, r, ry):
			hit.append(i)
	return Game.blast_plants(hit) if not hit.is_empty() else 0


## Лава в ядре волны застывает: ближняя к заряду — обсидианом (в общем пределе обсидиана
## следа, Balance.BOMB_OBSIDIAN), остальная — камнем. Раньше пролом у лавы просто
## останавливался (кромку у жидкости взрыв не трогает), и в Адском краю бомба почти ничего
## не делала. Клетки — в мир до плана пролома, по ним считается всё остальное.
static func _cool_lava(center: Vector2i, r: int, out: Dictionary) -> Dictionary[Vector2i, int]:
	var changes: Dictionary[Vector2i, int] = {}
	var reach: int = rock_core(r) + 2
	var ry: int = depth(r)
	var molten: Array[Vector2i] = []
	for wet: Vector2i in _scan_wet:
		if absi(wet.x - center.x) <= reach and absi(wet.y - center.y) <= mini(reach, ry) \
				and World.get_tile_v(wet) == IDs.T.LAVA and not World.machines.has(wet):
			molten.append(wet)
	molten.sort_custom(_nearer.bind(center))
	for offset: Vector2i in ADJACENT:
		if World.get_tile_v(center + offset) == IDs.T.LAVA:
			# Лава вплотную к заряду: обсидиан — по дальнему краю. Кольцом вокруг заряда он запер бы пролом.
			molten.reverse()
			break
	for c: Vector2i in molten:
		if c == center:
			# Заряд стоял в лаве: его клетка остаётся пустой, с неё начинается пролом.
			changes[c] = IDs.T.AIR
		elif int(out["obsidian"]) < Balance.BOMB_OBSIDIAN:
			changes[c] = IDs.T.OBSIDIAN
			out["obsidian"] = int(out["obsidian"]) + 1
		else:
			changes[c] = IDs.T.STONE
	out["cooled"] = changes.size()
	return changes


## Пруд у заряда на время взрыва «поднимается»: порода под ним рвётся, как на суше, а потом вся
## вода до порции ложится на дно воронки (_return_pond). Без этого заряд в озере не
## отрывал ни блока: пролом начинается с сухой клетки и к воде не подходит. Поднимаем пруд, в
## котором стоит заряд, и пруд в ядре пролома, если у него на берегу нет построек (удочка, бочка).
## Водоём больше BOMB_POND_CELLS клеток не трогаем: его сток — тяжёлый пересчёт воды. Стоят и
## пруды у соседей по ярмарке, у домов и на выделенном сервере — там озёра общие.
## Клетка → порций воды; лёд прямо над водой тает в неё же.
static func _lift_pond(center: Vector2i, r: int) -> Dictionary[Vector2i, int]:
	var out: Dictionary[Vector2i, int] = {}
	if bowl_depth(r) <= 0 or NetLapse.active():
		return out
	var reach: int = rock_core(r) + 2
	var height: int = mini(reach, depth(r))
	var seen: Dictionary = {}
	for dy in range(-height, height + 1):
		for dx in range(-reach, reach + 1):
			var from: Vector2i = center + Vector2i(dx, dy)
			if seen.has(from) or World.fluid_level(from) <= 0:
				continue
			var pond: Dictionary[Vector2i, int] = _pond_at(from, seen)
			if not pond.is_empty() and _pond_free(pond, center):
				out.merge(pond)
	var ice: Dictionary[Vector2i, int] = {}
	for c: Vector2i in out:
		if World.get_tile_v(c + Vector2i.UP) == IDs.T.ICE:
			ice[c + Vector2i.UP] = IDs.T.AIR
	World.lift_fluid(out)
	if not ice.is_empty():
		World.apply_blast_cells(ice, false)
		for c: Vector2i in ice:
			out[c] = World.FLUID_MAX
	return out


## Вся связанная вода от клетки from: клетка → порций. Пусто — водоём больше предела.
static func _pond_at(from: Vector2i, seen: Dictionary) -> Dictionary[Vector2i, int]:
	var pond: Dictionary[Vector2i, int] = {}
	var queue: Array[Vector2i] = [from]
	seen[from] = true
	var head: int = 0
	while head < queue.size():
		var c: Vector2i = queue[head]
		head += 1
		pond[c] = World.fluid_level(c)
		if pond.size() > Balance.BOMB_POND_CELLS:
			return {}
		for offset: Vector2i in ADJACENT:
			var at: Vector2i = c + offset
			if not seen.has(at) and World.fluid_level(at) > 0:
				seen[at] = true
				queue.append(at)
	return pond


static func _pond_free(pond: Dictionary[Vector2i, int], center: Vector2i) -> bool:
	var own: bool = pond.has(center)
	for offset: Vector2i in ADJACENT:
		own = own or pond.has(center + offset)
	for c: Vector2i in pond:
		if Game.fair.sites.site_at(c) != 0 or (not Game.creative and World.is_protected(c)):
			return false
	if own:
		return true
	for m: Vector2i in World.machines:
		for dy in range(-2, 3):
			for dx in range(-3, 4):
				if pond.has(m + Vector2i(dx, dy)):
					return false
	return true


## Вода поднятого пруда ложится сразу на дно воронки — туда, куда стекла бы: вниз и вбок по
## воздуху от прежних клеток. Капать её порциями сотню тактов дорого (до 80 мс на такт в горах),
## а под облаком взрыва стока всё равно не видно. Сколько порций не поместилось.
static func _return_pond(pond: Dictionary[Vector2i, int], center: Vector2i, r: int) -> int:
	if pond.is_empty():
		return 0
	var left: int = 0
	var x0: int = center.x - rock_core(r)
	var x1: int = center.x + rock_core(r)
	for c: Vector2i in pond:
		left += pond[c]
		x0 = mini(x0, c.x)
		x1 = maxi(x1, c.x)
	var room: Dictionary[Vector2i, bool] = {}
	var queue: Array[Vector2i] = []
	var bottom := Vector2i(-1, -1)
	for c: Vector2i in pond:
		if _pours(c):
			room[c] = true
			queue.append(c)
	var head: int = 0
	while head < queue.size():
		var c: Vector2i = queue[head]
		head += 1
		if c.y > bottom.y:
			bottom = c
		if queue.size() >= BOMB_POUR_CELLS:
			continue
		for offset: Vector2i in POUR_WAYS:
			var at: Vector2i = c + offset
			if at.x >= x0 and at.x <= x1 and not room.has(at) and _pours(at):
				room[at] = true
				queue.append(at)
	# Одним водоёмом: от самой низкой клетки, каждый раз — в самую низкую из соседних. Дошла до
	# края — перелилась в соседнюю яму. Две отдельные лужи делили бы рыбу озера (Fishery._body_at).
	var wet: Array[Vector2i] = []
	var edge: Dictionary[Vector2i, bool] = {}
	if bottom.y >= 0:
		edge[bottom] = true
		room.erase(bottom)
	while left > 0 and not edge.is_empty():
		var low := Vector2i(-1, -1)
		for c: Vector2i in edge:
			if c.y > low.y or (c.y == low.y and c.x < low.x):
				low = c
		edge.erase(low)
		var level: int = World.fluid_level(low)
		var add: int = mini(left, World.FLUID_MAX - level)
		World.set_fluid(low, level + add)
		wet.append(low)
		left -= add
		for offset: Vector2i in ADJACENT:
			var at: Vector2i = low + offset
			if room.has(at):
				room.erase(at)
				edge[at] = true
	if left > 0:
		left = _pour_up(center, left)
	Fishery.moved(pond, wet)
	return left


## Пустит ли клетка воду: воздух или вода, без постройки.
static func _pours(c: Vector2i) -> bool:
	if not World.in_bounds(c.x, c.y) or World.machines.has(c):
		return false
	var tid: int = World.get_tile_v(c)
	return tid == IDs.T.AIR or tid == IDs.T.WATER


static func _pour_up(from: Vector2i, portions: int) -> int:
	var left: int = portions
	for lift in BOMB_POUR_ROWS:
		var c: Vector2i = from + Vector2i.UP * lift
		if left <= 0 or not World.in_bounds(c.x, c.y):
			break
		if not _pours(c):
			continue
		var level: int = World.fluid_level(c)
		var add: int = mini(left, World.FLUID_MAX - level)
		if add > 0:
			World.set_fluid(c, level + add)
			left -= add
	return left


## Чаша воронки. Волна, дошедшая до поверхности, выбрасывает верхний грунт из середины круга
## на вал по его краям: глубина в центре bowl_depth, к краю чаши — до нуля, вал — горбом на
## внешней части круга. Грунт не пропадает: из вынутого BOMB_BOWL_RIM_SHARE ложится на вал,
## остальное утрамбовано. Предметы не выпадают, новых пещер нет — меняется только рельеф.
## Не трогаем столбцы, где растение, постройка или могилка, клетки у воды и под охраной.
## Возвращает {"changes": клетки, "moves": перенос (откуда, куда, блок) — для полёта блоков}.
static func _bowl(center: Vector2i, r: int, guards: Dictionary) -> Dictionary:
	var changes: Dictionary[Vector2i, int] = {}
	var moves: Array[Vector3i] = []
	var deep: int = bowl_depth(r)
	var ry: int = depth(r)
	var inner: int = maxi(1, roundi(float(r) * Balance.BOMB_BOWL_INNER))
	_void_spent = 0
	if deep <= 0 or inner >= r:
		return {"changes": changes, "moves": moves}
	# Пустота чаши (вынуто минус легло на вал) — из общего с проломом предела rock_cap; чаше —
	# не больше двух третей, чтобы в середине остался и пролом. На сторону — половина.
	var budget: int = rock_cap(r) * 2 / 3 / 2
	# Столбцы, где вообще есть что беречь: остальные _column_kept не перебирает.
	var kept_columns: Dictionary[int, bool] = {}
	for g: Vector2i in guards:
		kept_columns[g.x] = true
	for m: Vector2i in World.machines:
		kept_columns[m.x] = true
	for side in [-1, 1]:
		var removed: Array[Vector3i] = []
		var dug: Array[int] = []
		for k in range(0 if side > 0 else 1, inner + 1):
			var x: int = center.x + side * k
			var top: int = _ground_top(x, center, ry)
			if top < 0:
				continue
			# Чем дальше поверхность от заряда по вертикали, тем слабее волна её достаёт.
			var reach: float = 1.0 - absf(float(top - center.y)) / float(ry + 1)
			var want: int = roundi(float(deep) * (1.0 - pow(float(k) / float(inner + 1), 2.0)) * sqrt(maxf(reach, 0.0)))
			if want <= 0 or (kept_columns.has(x) and _column_kept(x, top, want, guards)):
				continue
			for i in want:
				var c := Vector2i(x, top + i)
				var tid: int = World.get_tile_v(c)
				if not MELTABLE.has(tid) or not breaks(c, guards) or World.machines.has(c) or not _dry_edge(c):
					break
				removed.append(Vector3i(c.x, c.y, tid))
				dug.append(i)
		if removed.is_empty():
			continue
		# Вал: горб на внешней части круга, выше всего посередине между чашей и краем волны.
		var quota: int = roundi(float(removed.size()) * Balance.BOMB_BOWL_RIM_SHARE)
		var weight_sum: float = 0.0
		for k in range(inner + 1, r + 1):
			weight_sum += sin(PI * float(k - inner) / float(r - inner + 1))
		var stacks: Dictionary[int, Array] = {}
		var tops: Dictionary[int, int] = {}
		var carry: float = 0.0
		for k in range(inner + 1, r + 1):
			var x: int = center.x + side * k
			carry += float(quota) * sin(PI * float(k - inner) / float(r - inner + 1)) / weight_sum
			var height: int = floori(carry)
			carry -= float(height)
			var top: int = _ground_top(x, center, ry)
			if top < 0 or (kept_columns.has(x) and _column_kept(x, top, 1, guards)):
				continue
			tops[x] = top
			stacks[x] = []
			for j in height:
				var c := Vector2i(x, top - 1 - j)
				if World.get_tile_v(c) != IDs.T.AIR or not _landing_open(c, guards):
					break
				stacks[x].append(c)
				tops[x] = c.y
		_settle_rim(stacks, tops, guards)
		var placed: Array[Vector2i] = []
		for k in range(inner + 1, r + 1):
			for c: Vector2i in stacks.get(center.x + side * k, []):
				placed.append(c)
		# Сверх предела пустоты чаша не углубляется: возвращаем самые глубокие её клетки (низ
		# столбца), так столбцы остаются сплошными.
		var excess: int = removed.size() - placed.size() - budget
		var kept: Array[Vector3i] = removed
		if excess > 0:
			# Самые глубокие — первыми, при равной глубине — ближние к заряду.
			var order := PackedInt64Array()
			for i in removed.size():
				order.append(((0xFFFF - dug[i]) << 32) | i)
			order.sort()
			var back: Dictionary = {}
			for i in excess:
				back[order[i] & 0xFFFFFFFF] = true
			kept = []
			for i in removed.size():
				if not back.has(i):
					kept.append(removed[i])
		_void_spent += kept.size() - placed.size()
		for c in kept:
			changes[Vector2i(c.x, c.y)] = IDs.T.AIR
		# Блок вала берёт породу из чаши: ближняя к центру порода летит на ближний склон вала.
		for i in placed.size():
			var source: Vector3i = kept[mini(i * kept.size() / maxi(placed.size(), 1), kept.size() - 1)]
			changes[placed[i]] = source.z
			moves.append(Vector3i(source.y * World.W + source.x, placed[i].y * World.W + placed[i].x, source.z))
	return {"changes": changes, "moves": moves}


## Вал оседает насыпью: блок вала, торчащий над соседним столбцом вала на две клетки и больше,
## съезжает на него. На склоне вал ложился на гребень холма столбиком — «башенкой» в два-три
## блока (сетевая бомба, сид 31337). Двигаются только блоки вала, природный рельеф стоит.
## stacks — столбец → его блоки вала снизу вверх; tops — столбец → верхняя твёрдая строка.
static func _settle_rim(stacks: Dictionary[int, Array], tops: Dictionary[int, int], guards: Dictionary) -> void:
	for _pass in 12:
		var moved: bool = false
		for x: int in stacks:
			var pile: Array = stacks[x]
			if pile.is_empty():
				continue
			for nx in [x - 1, x + 1]:
				if not tops.has(nx) or int(tops[nx]) - int(tops[x]) < 2:
					continue
				var to := Vector2i(nx, int(tops[nx]) - 1)
				if World.get_tile_v(to) != IDs.T.AIR or not _landing_open(to, guards):
					continue
				pile.pop_back()
				tops[x] = int(tops[x]) + 1
				(stacks[nx] as Array).append(to)
				tops[nx] = to.y
				moved = true
				break
		if not moved:
			return


## Верхняя твёрдая клетка столбца x в пределах волны: с запасом над рельефом (там мог лечь вал
## прошлого взрыва) и не ниже вертикального края волны. −1 — поверхность волна не достаёт.
static func _ground_top(x: int, center: Vector2i, ry: int) -> int:
	if x < 1 or x >= World.W - 1:
		return -1
	var from: int = maxi(1, mini(World.surface[x], World.wall_top(x)) - BANK_SKY)
	var tiles: PackedByteArray = World.tiles
	var solid: PackedByteArray = World._solid_tbl
	var w: int = World.W
	for y in range(from, mini(center.y + ry, World.H - 2) + 1):
		if solid[tiles[y * w + x]] != 0:
			return y if absi(y - center.y) <= ry else -1
	return -1


## Столбец, в котором чаша и вал ничего не трогают: растение, постройка или могилка рядом с
## поверхностью (их клетки под охраной) — иначе куст повис бы над чашей или ушёл под вал.
static func _column_kept(x: int, top: int, want: int, guards: Dictionary) -> bool:
	for y in range(top - 12, top + want + 1):
		var c := Vector2i(x, y)
		if guards.has(c) or World.machines.has(c):
			return true
	return false


## Под клеткой под охраной (земля под растением, опора постройки, могилка) пролом оставляет
## столбик породы до своего дна. Сама клетка не двигается: растение узнают по ней сохранение
## и сеть. Без столбика она повисала в небе над воронкой вместе с кустом или сундуком.
## Столбик в одну клетку, с третьей строки вниз — в три. Под водой остаётся вся порода.
static func _pedestals(center: Vector2i, core: int, ry: int, guards: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for g: Vector2i in guards:
		if absi(g.x - center.x) > core + 3 or absi(g.y - center.y) > ry or not World.is_solid_cell(g):
			continue
		for k in range(1, center.y + ry - g.y + 1):
			var half: int = 0 if k < 3 else 1
			for dx in range(-half, half + 1):
				out[Vector2i(g.x + dx, g.y + k)] = true
	# Под водой порода тоже остаётся до дна пролома. Кромку у воды взрыв и так не трогает,
	# но ниже неё вырывал: пруд оставался на корке в одну клетку над воронкой (сид 12345).
	# Лава в ядре застывает раньше (_cool_lava), а под оставшейся лавой столбиков не ставим:
	# в Адском краю они вставали частоколом «лава на сваях». Снимок — только в плане взрыва.
	var floor_row: int = center.y + ry
	for wet: Vector2i in _scan_water:
		if absi(wet.x - center.x) > core + 3 or wet.y >= floor_row:
			continue
		for y in range(wet.y + 1, floor_row + 1):
			out[Vector2i(wet.x, y)] = true
	return out


## После отрыва: спрессовать то, чему нет места в завале, обрушить то, что осталось висеть,
## и запомнить вертикальный размах пролома по столбцам — по нему считается осыпь (_collapse).
static func _settle(center: Vector2i, pressed: Array[Vector2i], hollow: Dictionary, guards: Dictionary,
		changes: Dictionary[Vector2i, int], moves: Array[Vector3i]) -> void:
	_press(center, pressed, hollow, guards, changes, moves)
	_pressed = pressed.size()
	_spans.clear()
	for c: Vector2i in hollow:
		var span: Vector2i = _spans.get(c.x, Vector2i(c.y, c.y))
		_spans[c.x] = Vector2i(mini(span.x, c.y), maxi(span.y, c.y))
	_collapse(guards, changes)


## Над проломом ничего не висит: блоки, которые после взрыва не связаны с остальной землёй
## (жилы, крепкая порода, которые волна обошла), осыпаются на дно своего столбца. Козырёк,
## который держится за склон, остаётся. То, что под охраной (опоры построек, земля под
## растениями и могилками), столбики под ним и крепкие блоки построек не двигаются, даже
## если повисли.
## Сколько блоков упало.
static func _collapse(guards: Dictionary, changes: Dictionary[Vector2i, int]) -> int:
	if _spans.is_empty():
		return 0
	var x0: int = World.W
	var x1: int = -1
	var y0: int = World.H
	var y1: int = -1
	for x: int in _spans:
		x0 = mini(x0, x)
		x1 = maxi(x1, x)
		y0 = mini(y0, mini(_spans[x].x, World.surface[x]))
		y1 = maxi(y1, _spans[x].y)
	var box := Rect2i(Vector2i(maxi(x0 - 1, 0), maxi(y0 - 1, 0)), Vector2i.ZERO)
	box.end = Vector2i(mini(x1 + 1, World.W - 1) + 1, mini(y1 + 1, World.H - 1) + 1)
	# Рамка по уже записанному плану — в плоском массиве: клетка спрашивается по номеру, без
	# словаря. Каёмка в клетку вокруг рамки пустая: обход из неё не выходит.
	var solid: PackedByteArray = World._solid_tbl
	var tiles: PackedByteArray = World.tiles
	var w: int = World.W
	var span: int = box.size.x + 2
	var grid := PackedByteArray()
	grid.resize(span * (box.size.y + 2))
	grid.fill(IDs.T.AIR)
	for y in box.size.y:
		var row: int = (box.position.y + y) * w + box.position.x
		var to_row: int = (y + 1) * span + 1
		for x in box.size.x:
			grid[to_row + x] = tiles[row + x]
	for c: Vector2i in changes:
		if box.has_point(c):
			grid[(c.y - box.position.y + 1) * span + c.x - box.position.x + 1] = changes[c]
	# Что держится: всё твёрдое, связанное с боками и дном рамки вокруг пролома.
	var held := PackedByteArray()
	held.resize(grid.size())
	var queue := PackedInt32Array()
	for y in range(1, box.size.y + 1):
		queue.append(y * span + 1)
		queue.append(y * span + box.size.x)
	for x in range(1, box.size.x + 1):
		queue.append(box.size.y * span + x)
	var head: int = 0
	while head < queue.size():
		var at: int = queue[head]
		head += 1
		if held[at] != 0 or solid[grid[at]] == 0:
			continue
		held[at] = 1
		if held[at - span] == 0:
			queue.append(at - span)
		if held[at + span] == 0:
			queue.append(at + span)
		if held[at - 1] == 0:
			queue.append(at - 1)
		if held[at + 1] == 0:
			queue.append(at + 1)
	var fallen: int = 0
	for x: int in _spans:
		var rest: int = -1
		for y in range(box.end.y - 2, box.position.y - 1, -1):
			var at: int = (y - box.position.y + 1) * span + x - box.position.x + 1
			var tid: int = grid[at]
			var c := Vector2i(x, y)
			if tid == IDs.T.AIR and _dry(c):
				if rest < 0 and solid[grid[at + span]] != 0:
					rest = y
				continue
			var to := Vector2i(x, rest)
			if rest > y and solid[tid] != 0 and (soft_tile(tid) or LOOSE_HARD.has(tid)) \
					and held[at] == 0 and not guards.has(c) and not _pedestal.has(c) and not World.machines.has(c) \
					and not _fenced(c) and _landing_open(to, guards):
				changes[c] = IDs.T.AIR
				changes[to] = tid
				grid[at] = IDs.T.AIR
				grid[(rest - box.position.y + 1) * span + x - box.position.x + 1] = tid
				fallen += 1
				rest -= 1
			else:
				rest = -1
	return fallen


## Блокам без места в завале лететь некуда: волна прессует их о дно пролома. Из каждых
## Balance.BOMB_PRESS оторванных блоков выходит один уплотнённый, он ложится на самое низкое
## свободное место с опорой — так на дне остаётся завал, а над ним полость. hollow — клетки
## пролома, которые после взрыва пусты. Перенос в moves ведёт каждый блок к своему месту в завале.
static func _press(center: Vector2i, pressed: Array[Vector2i], hollow: Dictionary, guards: Dictionary,
		changes: Dictionary[Vector2i, int], moves: Array[Vector3i]) -> void:
	if pressed.is_empty():
		return
	var floors: Dictionary[int, int] = {}
	for c: Vector2i in hollow:
		if DB.tile_solid(_blast_tile(c + Vector2i.DOWN, changes)) and c.y > int(floors.get(c.x, -1)):
			floors[c.x] = c.y
	var want: int = (pressed.size() + Balance.BOMB_PRESS - 1) / Balance.BOMB_PRESS
	var heap: Array[Vector2i] = []
	while heap.size() < want and not floors.is_empty():
		var best := Vector2i(-1, -1)
		for x: int in floors:
			var at := Vector2i(x, floors[x])
			if best.x < 0 or at.y > best.y or (at.y == best.y and _nearer(at, best, center)):
				best = at
		var above: Vector2i = best + Vector2i.UP
		if not _landing_open(best, guards):
			floors.erase(best.x)
			continue
		heap.append(best)
		if hollow.has(above):
			floors[best.x] = above.y
		else:
			floors.erase(best.x)
	for index in pressed.size():
		var from: Vector2i = pressed[index]
		var tid: int = World.get_tile_v(from)
		var to: Vector2i = from
		if not heap.is_empty():
			to = heap[mini(index / Balance.BOMB_PRESS, heap.size() - 1)]
		moves.append(Vector3i(from.y * World.W + from.x, to.y * World.W + to.x, tid))
	# Завал пишем после пустот: место в нём могло само быть оторванным блоком.
	for index in heap.size():
		changes[heap[index]] = _compressed(World.get_tile_v(pressed[mini(index * Balance.BOMB_PRESS, pressed.size() - 1)]))


static func _blast_tile(c: Vector2i, changes: Dictionary[Vector2i, int]) -> int:
	return changes.get(c, World.get_tile_v(c))


## Несколько настоящих клеток лавы из оставшейся породы — только в сухой выемке,
## где снизу и с боков есть стенки. Не разливаем лаву по всей площади волны.
static func _melt_pockets(center: Vector2i, r: int, guards: Dictionary, moves: Array[Vector3i], changes: Dictionary[Vector2i, int]) -> int:
	var limit: int = lava_cap(r)
	var heroes: Array[int] = _hero_columns(center, r)
	var candidates: Array[Vector2i] = []
	for move: Vector3i in moves:
		var below := Vector2i(move.x % World.W, move.x / World.W + 1)
		if below.y >= center.y and _lava_clear(below.x, center.x, heroes) \
				and MELTABLE.has(_blast_tile(below, changes)) and MELTABLE.has(World.get_tile_v(below)):
			candidates.append(below)
	var count_melted: int = 0
	# Отдаём предпочтение дну, которое видно из пролома, а не самой глубокой щели.
	candidates.sort_custom(_nearer.bind(center + Vector2i.DOWN * mini(depth(r), 6)))
	for c: Vector2i in candidates:
		if breaks(c, guards) and _dry_edge(c) and not _body(c + Vector2i.UP) \
				and not DB.tile_solid(_blast_tile(c + Vector2i.UP, changes)) \
				and DB.tile_solid(_blast_tile(c + Vector2i.DOWN, changes)) \
				and DB.tile_solid(_blast_tile(c + Vector2i.LEFT, changes)) \
				and DB.tile_solid(_blast_tile(c + Vector2i.RIGHT, changes)):
			changes[c] = IDs.T.LAVA
			count_melted += 1
			if count_melted == limit:
				break
	return count_melted


## Столбцы у заряда, открытые небу после взрыва: столбец → строка, ниже которой снова стена.
## Считается только по клеткам мира, без памяти о самом взрыве: хост сразу после записи клеток
## и клиент, когда клетки дошли, получают один и тот же срез — протокол для этого не нужен.
##  * Столбец открыт, если под самым рельефом пусто (клочок на самой кромке не в счёт).
##  * Срез идёт вниз, пока пусто и сухо; одинокий блок, висящий над пустотой, небо не закрывает.
##  * Узкая шахта — не воронка: срезаются только полосы от SKY_RUN открытых столбцов (разрыв в
##    один столбец полосу не рвёт).
static func open_sky(center: Vector2i, r: int) -> Dictionary[int, int]:
	var half: int = rock_core(r) + 2
	var floor_row: int = mini(center.y + half + 4, World.H - 2)
	var found: Dictionary[int, int] = {}
	# Ядро пролома — как раньше; дальше, по всей ширине волны, — столбцы, где чаша опустила
	# поверхность: там пуста сама клетка рельефа.
	for x in range(maxi(center.x - r, 0), mini(center.x + r, World.W - 1) + 1):
		var top: int = World.wall_top(x)
		var core: bool = absi(x - center.x) <= half
		if not core and World.get_tile(x, top) != IDs.T.AIR:
			continue
		var bottom: int = floor_row if core else mini(top + bowl_depth(r) + 2, World.H - 2)
		var y: int = top if World.get_tile(x, top) == IDs.T.AIR else top + 1
		var last: int = -1
		while y <= bottom:
			var c := Vector2i(x, y)
			var tid: int = World.get_tile(x, y)
			if tid == IDs.T.AIR and _dry(c):
				last = y
			elif not DB.tile_solid(tid) or World.get_tile(x, y + 1) != IDs.T.AIR \
					or World.is_solid_cell(c + Vector2i.LEFT) or World.is_solid_cell(c + Vector2i.RIGHT):
				break
			y += 1
		if last > top:
			found[x] = last
	var rows: Dictionary[int, int] = {}
	for x: int in found:
		var run: int = 1
		var left: int = x
		while found.has(left - 1) or found.has(left - 2):
			left -= 1 if found.has(left - 1) else 2
			run += 1
		var right: int = x
		while found.has(right + 1) or found.has(right + 2):
			right += 1 if found.has(right + 1) else 2
			run += 1
		if run >= SKY_RUN:
			rows[x] = found[x]
	return rows


## Клиент: срез неба по клеткам, которые уже пришли от хоста (Blast.on_fx ставит таймеры).
static func _cut_sky_here(center: Vector2i, r: int) -> void:
	World.cut_sky(open_sky(center, r))


## Столбцы героев в зоне пролома. Волна роняет героя в новую полость, и лава на его пути
## нарушила бы обещание «подбросит, но не ранит» (сид 12345: герой в трёх клетках от
## заряда падал в свежий карман лавы и терял 15 здоровья).
static func _hero_columns(center: Vector2i, r: int) -> Array[int]:
	var out: Array[int] = []
	var heroes: Array = Game.players if not Game.players.is_empty() else [Game.local_player]
	for h in heroes:
		if h == null or not is_instance_valid(h) or bool(h.get("dead")):
			continue
		var cell: Vector2i = World.world_to_cell((h as Node2D).global_position)
		if absi(cell.x - center.x) <= r + 2 and absi(cell.y - center.y) <= depth(r) + 2:
			out.append(cell.x)
	return out


## Лава встаёт только по другую сторону от заряда, чем герой, и не ближе
## Balance.BOMB_LAVA_CLEAR столбцов к нему: волна толкает героя от центра.
static func _lava_clear(x: int, center_x: int, heroes: Array[int]) -> bool:
	for hero_x: int in heroes:
		if absi(x - hero_x) < Balance.BOMB_LAVA_CLEAR or (x - center_x) * (hero_x - center_x) >= 0:
			return false
	return true


## Траектории для показа: блок вылетает только из клетки, которая после взрыва пуста, и
## летит только туда, где после взрыва твёрдо. Спрессованный на месте блок (его клетку занял
## завал) не летит; не летит и блок, место которого на дне оплавилось в лаву. extra — перенос
## грунта из чаши на вал: он уже в мире и годится весь. Половина траекторий — вал, половина —
## пролом (что не занято одним, отдаём другому).
static func _rock_sample(moves: Array[Vector3i], changes: Dictionary[Vector2i, int], extra: Array[Vector3i] = []) -> Array[Vector3i]:
	var flying: Array[Vector3i] = []
	for move: Vector3i in moves:
		if changes.get(Vector2i(move.x % World.W, move.x / World.W), -1) == IDs.T.AIR \
				and DB.tile_solid(_blast_tile(Vector2i(move.y % World.W, move.y / World.W), changes)):
			flying.append(move)
	# Блок вала, который последняя осыпь (_tidy) сдвинула, не летит: его места больше нет.
	var rim: Array[Vector3i] = []
	for move: Vector3i in extra:
		if DB.tile_solid(_blast_tile(Vector2i(move.y % World.W, move.y / World.W), changes)):
			rim.append(move)
	var limit: int = NetCodec.BLAST_ANIM_LIMIT
	var from_rim: int = mini(rim.size(), maxi(limit / 2, limit - flying.size()))
	var out: Array[Vector3i] = _spread(rim, from_rim)
	out.append_array(_spread(flying, limit - from_rim))
	return out


## n записей списка, взятых равномерно по всему списку.
static func _spread(list: Array[Vector3i], n: int) -> Array[Vector3i]:
	if list.size() <= n:
		return list.duplicate()
	var out: Array[Vector3i] = []
	for index in n:
		out.append(list[index * list.size() / n])
	return out


## Координаты относительно заряда, по байту на ось. Хост присылает точные места,
## иначе клиент может рассчитать другой завал (котик уже сдвинулся, защитный тайл не пришёл).
static func _pack_rocks(center: Vector2i, moves: Array[Vector3i]) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(moves.size() * NetCodec.BLAST_MOVE_BYTES)
	for index in moves.size():
		var move: Vector3i = moves[index]
		var p: int = index * NetCodec.BLAST_MOVE_BYTES
		bytes.encode_s8(p, move.x % World.W - center.x)
		bytes.encode_s8(p + 1, move.x / World.W - center.y)
		bytes.encode_s8(p + 2, move.y % World.W - center.x)
		bytes.encode_s8(p + 3, move.y / World.W - center.y)
		bytes[p + 4] = move.z
	return bytes


static func _unpack_rocks(center: Vector2i, bytes: PackedByteArray) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	for p in range(0, bytes.size(), NetCodec.BLAST_MOVE_BYTES):
		var from := center + Vector2i(bytes.decode_s8(p), bytes.decode_s8(p + 1))
		var to := center + Vector2i(bytes.decode_s8(p + 2), bytes.decode_s8(p + 3))
		var material: int = bytes[p + 4]
		if World.in_bounds(from.x, from.y) and World.in_bounds(to.x, to.y) and MELTABLE.has(material):
			out.append(Vector3i(from.y * World.W + from.x, to.y * World.W + to.x, material))
	return out


## Числа одного взрыва: для записи, сценариев и ревизии.
static func _tally(center: Vector2i, r: int, atomic: bool) -> Dictionary:
	return {"center": center, "radius": r, "atomic": atomic, "broken": 0, "compacted": 0, "dropped": {},
			"glass": 0, "trophy": 0, "crystals": 0, "obsidian": 0, "melted": 0, "chained": 0, "flown": 0,
			"sky_columns": 0, "cooled": 0, "bowl": 0, "rim": 0, "tidied": 0}


## Взорвать заряд после удаления фитиля. Динамит выбивает клетки и даёт предметы;
## бомба переносит камень и оставляет оплавленный след одним ходом хоста. fell — на сколько клеток
## заряд упал перед взрывом (chain_floor): соседей зажигает оттуда, где стоял.
static func detonate(center: Vector2i, r: int, atomic: bool, uid: int = 0, fell: int = 0) -> Dictionary:
	finish()   # снимок плана (_scan_begin) один на всех: недосчитанный взрыв сначала досчитываем
	var out: Dictionary = _tally(center, r, atomic)
	if not Net.is_authority():
		return out
	if atomic:
		var job := AtomJob.new(center, r, uid, out)
		job.fell = fell
		while job.step():
			pass
		return out
	var start: int = Time.get_ticks_usec()
	var guards: Dictionary = guard_cells(center, r + 2, depth(r) + 2)
	var hit: Array[Vector2i] = []
	var was: Dictionary = {}
	for c in disc(center, r):
		if breaks(c, guards):
			if not Game.creative:
				was[c] = World.get_tile_v(c)
			hit.append(c)
	for c in hit:
		World.set_tile(c.x, c.y, IDs.T.AIR)
	out["broken"] = hit.size()
	if not Game.creative:
		out["dropped"] = _drop(center, hit, was)
	World.fix_floating_near(center)
	out["chained"] = _chain(center, r, uid)
	out["terrain_us"] = Time.get_ticks_usec() - start
	out["scenery_us"] = 0
	wave(center, r, false)
	last = out
	count += 1
	return out


## Атомный взрыв, который сейчас считается по шагам (detonate_paced); null — никакой.
static var _job: AtomJob = null


## Взорвать бомбу так, чтобы игра не вставала: вспышка и гром — сразу, а план разрушений считается
## по шагу за кадр. На эти три-четыре кадра часы игры стоят (Game.clock_hold, как у веса удара):
## вода, герой и тени ждут, и мир между шагами не меняется. Где часы не остановить — в сети, в
## ускоренном сценарии — взрыв считается одним кадром, как раньше.
static func detonate_paced(center: Vector2i, r: int, uid: int = 0, fell: int = 0) -> void:
	finish()
	if not Net.is_authority() or Net.no_view or not Game.clock_hold():
		detonate(center, r, true, uid, fell)
		return
	_job = AtomJob.new(center, r, uid, _tally(center, r, true))
	_job.heard = true
	_job.fell = fell
	_sound(World.cell_to_world(center), true)
	World.get_tree().process_frame.connect(_job_part)
	_job_part()


## Взрыв считается прямо сейчас: World в эти кадры не двигает воду и не красит клетки.
static func busy() -> bool:
	return _job != null


## Досчитать начатый взрыв сразу: дальше нужен целый мир (сохранение, второй взрыв).
static func finish() -> void:
	while _job != null:
		_job_part()


## Забыть начатый взрыв: мира, в котором он шёл, больше нет.
static func drop() -> void:
	if _job == null:
		return
	_job = null
	_scan_end()
	if is_instance_valid(UI.world_fx):
		UI.world_fx.atom_spark(Vector2.ZERO, 0.0)
	World.get_tree().process_frame.disconnect(_job_part)
	Game.clock_free()


static func _job_part() -> void:
	var job: AtomJob = _job
	if is_instance_valid(UI.world_fx):
		UI.world_fx.atom_spark(World.cell_to_world(job.center), float(job.stage + 1) / float(AtomJob.STAGES))
	if job.step():
		return
	_job = null
	World.get_tree().process_frame.disconnect(_job_part)
	Game.clock_free()


## План атомного взрыва по шагам. Шаги зависят друг от друга и идут строго по порядку: одним
## ходом (detonate) и по кадрам (detonate_paced) мир получается один и тот же.
class AtomJob extends RefCounted:
	const STAGES: int = 5

	var center: Vector2i
	var r: int = 0
	var uid: int = 0
	var out: Dictionary = {}
	var stage: int = 0
	## Гром этого взрыва уже звучит (detonate_paced).
	var heard: bool = false
	## На сколько клеток бомба упала перед взрывом (chain_floor).
	var fell: int = 0
	var _guards: Dictionary = {}
	var _footprint: Array[Vector2i] = []
	var _pond: Dictionary[Vector2i, int] = {}
	var _cooled: Dictionary[Vector2i, int] = {}
	var _bowl_changes: Dictionary[Vector2i, int] = {}
	var _bowl_moves: Array[Vector3i] = []
	var _cow_hops: Dictionary = {}
	var _changes: Dictionary[Vector2i, int] = {}
	var _moves: Array[Vector3i] = []
	var _rocks: PackedByteArray = PackedByteArray()
	var _scenery: Dictionary = {}
	## Время шагов без съёмки грунта, мкс.
	var _spent: PackedInt32Array = PackedInt32Array()


	func _init(p_center: Vector2i, p_r: int, p_uid: int, p_out: Dictionary) -> void:
		center = p_center
		r = p_r
		uid = p_uid
		out = p_out
		out["scenery_us"] = 0


	## Сделать следующий шаг. true — есть ещё.
	func step() -> bool:
		var start: int = Time.get_ticks_usec()
		var shot0: int = int(out["scenery_us"])
		match stage:
			0: _dig()
			1: _break()
			2: _melt()
			3: _shake()
			4: _commit()
		_spent.append(Time.get_ticks_usec() - start - int(out["scenery_us"]) + shot0)
		stage += 1
		if stage < STAGES:
			return true
		var terrain: int = 0
		for us in _spent:
			terrain += us
		out["terrain_us"] = terrain
		out["steps_us"] = _spent
		out["plan_us"] = terrain - _spent[STAGES - 1]
		_blow()
		return false


	## Чаша с валом. Волна валит растения в своём круге раньше всего: земля под ними больше не
	## под охраной, и чаша с проломом не оставляют под кустом «свечку» породы.
	func _dig() -> void:
		Blast._void_spent = 0
		out["plants"] = Blast._flatten_plants(center, r)
		_guards = Blast.guard_cells(center, r + 2, Blast.depth(r) + 2)
		_footprint = Blast.disc(center, r)
		_pond = Blast._lift_pond(center, r)
		Blast._scan_begin(center, r)
		# Сначала то, что меняет сам рельеф: застывшая лава и чаша с валом. Они ложатся в мир
		# сразу, и пролом, находки и прыжок коровки считаются уже по новой земле.
		_cooled = Blast._cool_lava(center, r, out)
		if not _cooled.is_empty():
			World.apply_blast_cells(_cooled, false)
			Blast._scan_begin(center, r)
		var bowl: Dictionary = Blast._bowl(center, r, _guards)
		_bowl_changes = bowl["changes"]
		_bowl_moves = bowl["moves"]
		if not _bowl_changes.is_empty():
			World.apply_blast_cells(_bowl_changes, false)
			Blast._scan_begin(center, r)
		out["bowl"] = _bowl_changes.size() - _bowl_moves.size()
		out["rim"] = _bowl_moves.size()
		_cow_hops = Blast._plan_cow_hops(World.cell_to_world(center), r, _guards)


	## Пролом с завалом — самый долгий шаг.
	func _break() -> void:
		_changes = Blast.compaction(center, r, _guards, _footprint)
		out["compacted"] = _changes.size()
		_moves = Blast._rockfall(center, r, _guards, _changes)
		out["broken"] = _moves.size()
		out["pressed"] = Blast._pressed
		out["bowl_void"] = Blast._void_spent
		Blast._void_spent = 0


	## Карманы лавы и находки.
	func _melt() -> void:
		# Под водой лава следа застыла бы сразу: карманов в пруду нет.
		if _pond.is_empty():
			out["melted"] = Blast._melt_pockets(center, r, _guards, _moves, _changes)
		Blast.aftermath(center, r, _guards, out, _changes, _moves)


	## Перемешивание вокруг пролома и уборка одиночных клеток.
	func _shake() -> void:
		var start: int = Time.get_ticks_usec()
		var fixed: Array[Dictionary] = [_bowl_changes, _cooled, _pond]
		out["mixed"] = Blast._shock_mix(center, r, _guards, _changes, fixed)
		out["mix_us"] = Time.get_ticks_usec() - start
		out["tidied"] = Blast._tidy(center, r, _guards, _changes)
		out["tidy_us"] = Time.get_ticks_usec() - start - int(out["mix_us"])


	## План — в мир.
	func _commit() -> void:
		var sample: Array[Vector3i] = Blast._rock_sample(_moves, _changes, _bowl_moves)
		out["flown"] = sample.size()
		if Net.is_host():
			_rocks = Blast._pack_rocks(center, sample)
		if not Net.no_view and is_instance_valid(UI.world_fx):
			var sample_start: int = Time.get_ticks_usec()
			_scenery = UI.world_fx.capture_atom_ground(center, r, _changes, sample, _pond)
			out["scenery_us"] = Time.get_ticks_usec() - sample_start
		var commit_start: int = Time.get_ticks_usec()
		World.apply_blast_cells(_changes, false)
		# Карта перекрашивается кольцом от центра вслед за фронтом волны — и чаша, и пролом.
		World.sweep_blast_paint(center, r, Blast.depth(r), WorldFX.ATOM_WAVE_LIFE)
		out["pond"] = _pond.size()
		out["pond_lost"] = Blast._return_pond(_pond, center, r)
		out["commit_us"] = Time.get_ticks_usec() - commit_start
		# Срез неба хост считает по записанным клеткам; клиент — по тем же клеткам, когда они
		# дойдут (on_fx). Вошедшему позже срез приходит в снимке мира.
		out["sky_columns"] = World.cut_sky(Blast.open_sky(center, r))
		Blast._scan_end()
		if r == Balance.BOMB_WIDE_RADIUS:
			# Туман над всей зоной снимаем после взрыва порциями: семь тысяч клеток разом —
			# это около 50 мс, а кадр детонации и так самый тяжёлый.
			# Вторая бомба подряд дописывает свои клетки в ту же очередь.
			Blast._reveal_queue.append_array(_footprint)
			if not World.get_tree().process_frame.is_connected(Blast._reveal_part):
				World.get_tree().process_frame.connect(Blast._reveal_part)
		out["chained"] = Blast._chain(center - Vector2i(0, fell), r, uid)


	## Мир записан: коровки летят, волна расходится.
	func _blow() -> void:
		for cow: Variant in _cow_hops:
			if is_instance_valid(cow):   # пока взрыв считался по кадрам, коровка могла уйти из мира
				(cow as Plant).set_cow_landing(_cow_hops[cow], true)
		out["cows_moved"] = _cow_hops.size()
		if not _cow_hops.is_empty():
			Game.mark_cow_moved()
		Blast.hush()
		Blast.wave(center, r, true, _scenery, _rocks, heard)
		Blast.last = out
		Blast.count += 1


## Клетки широких взрывов, с которых ещё не снят туман.
static var _reveal_queue: Array[Vector2i] = []


## Снять туман с очереди: по REVEAL_STEP клеток за кадр.
static func _reveal_part() -> void:
	World.reveal_cells(_reveal_queue.slice(0, REVEAL_STEP))
	_reveal_queue = _reveal_queue.slice(REVEAL_STEP)
	if _reveal_queue.is_empty():
		World.get_tree().process_frame.disconnect(_reveal_part)


## Что выпало из выбитых клеток динамита: предмет даёт каждая DYNAMITE_DROP_EVERY-я клетка по
## порядку хэша. Одинаковое складывается в стопку — в центре взрыва, на дне ямы.
static func _drop(center: Vector2i, hit: Array[Vector2i], was: Dictionary) -> Dictionary:
	var counts: Dictionary = {}
	var k: int = 0
	for c in by_mix(hit):
		k += 1
		if k % Balance.DYNAMITE_DROP_EVERY != 0:
			continue
		var item: int = DB.tile_drop(int(was[c]))
		if item != IDs.I.NONE:
			counts[item] = int(counts.get(item, 0)) + 1
	var at: Vector2 = World.cell_to_world(center)
	for item in counts:
		ItemEntity.drop(int(item), int(counts[item]), at)
	return counts


## Клетки по порядку хэша (одинаковый хэш — по столбцу и строке): порядок от обхода не зависит.
static func by_mix(list: Array[Vector2i]) -> Array[Vector2i]:
	# Хэш, столбец и строка — одним числом: сравнение лямбдой считало оба хэша на каждой паре.
	var keys := PackedInt64Array()
	for c: Vector2i in list:
		keys.append((mix(c) << 32) | ((c.x + 0x4000) << 16) | (c.y + 0x4000))
	keys.sort()
	var out: Array[Vector2i] = []
	for key: int in keys:
		out.append(Vector2i(((key >> 16) & 0xFFFF) - 0x4000, (key & 0xFFFF) - 0x4000))
	return out


static func _nearer(a: Vector2i, b: Vector2i, to: Vector2i) -> bool:
	var da: int = (a - to).length_squared()
	var db: int = (b - to).length_squared()
	if da != db:
		return da < db
	return a.x < b.x if a.x != b.x else a.y < b.y


## Находки остаются на видимом краю пролома, запасное место — внешнее кольцо.
## Переделываем только оставшуюся породу, не воздух, лаву или опору постройки.
static func aftermath(center: Vector2i, r: int, guards: Dictionary, out: Dictionary,
		changes: Dictionary[Vector2i, int], moves: Array[Vector3i]) -> void:
	var soft: Array[Vector2i] = []
	var exposed: Dictionary = {}
	for move: Vector3i in moves:
		var gap := Vector2i(move.x % World.W, move.x / World.W)
		if DB.tile_solid(_blast_tile(gap, changes)):
			continue   # клетку занял завал: её соседи не на виду
		for offset: Vector2i in [Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var c: Vector2i = gap + offset
			if not exposed.has(c) and _inside(c.x - center.x, c.y - center.y, r + 1, depth(r) + 1) \
					and MELTABLE.has(_blast_tile(c, changes)) and _dry_edge(c) and breaks(c, guards):
				exposed[c] = true
				soft.append(c)
	for c in ring(center, r):
		if not exposed.has(c) and MELTABLE.has(_blast_tile(c, changes)) and breaks(c, guards):
			soft.append(c)
	var bottom: Vector2i = center + Vector2i.DOWN * (depth(r) + 1 if exposed.is_empty() else mini(depth(r), 7))
	# Порядок одним числом: сначала видные из пролома, среди них — ближние ко дну, при равенстве —
	# по столбцу и строке (_nearer). Клетки — порода мира, координаты не отрицательны.
	var keys := PackedInt64Array()
	for c: Vector2i in soft:
		keys.append(((0 if exposed.has(c) else 1) << 60) | ((c - bottom).length_squared() << 32) | (c.x << 16) | c.y)
	keys.sort()
	soft.clear()
	for key: int in keys:
		soft.append(Vector2i((key >> 16) & 0xFFFF, key & 0xFFFF))
	var rock: Array[Vector2i] = []
	var rim: Array[Vector2i] = []
	for c in soft:
		var tid: int = World.get_tile_v(c)
		if int(out["trophy"]) < Balance.BOMB_TROPHIES:
			changes[c] = IDs.T.ATOM_GLASS
			out["trophy"] = int(out["trophy"]) + 1
		elif tid == IDs.T.SAND and int(out["glass"]) < Balance.BOMB_WIDE_GLASS:
			changes[c] = IDs.T.GLASS
			out["glass"] = int(out["glass"]) + 1
		elif HOSTS.has(tid):
			if exposed.has(c):
				rock.append(c)
			else:
				rim.append(c)
	var i: int = 0
	for c in by_mix(rock) + by_mix(rim):
		if i < Balance.BOMB_CRYSTALS:
			changes[c] = IDs.T.CRYSTAL_ORE
			out["crystals"] = int(out["crystals"]) + 1
		elif int(out["obsidian"]) < Balance.BOMB_OBSIDIAN:
			# Предел обсидиана общий со застывшей лавой (_cool_lava).
			changes[c] = IDs.T.OBSIDIAN
			out["obsidian"] = int(out["obsidian"]) + 1
		else:
			break
		i += 1


## Очередь зарядов: кадр последнего взрыва динамита и сколько их в нём было.
static var _turn_frame: int = -1
static var _turn_count: int = 0


## Можно ли догоревшему заряду взорваться в этом кадре. Пока считается атомный взрыв, ждут все;
## динамита за кадр — не больше Balance.DYNAMITE_PER_FRAME. Бомбы разводит во времени hush.
static func take_turn(atomic: bool) -> bool:
	if busy():
		return false
	if atomic:
		return true
	var frame: int = Engine.get_process_frames()
	if frame != _turn_frame:
		_turn_frame = frame
		_turn_count = 0
	if _turn_count >= Balance.DYNAMITE_PER_FRAME:
		return false
	_turn_count += 1
	return true


## Бомба взорвалась: остальные горящие бомбы мира догорят не раньше чем через BLAST_CHAIN_FUSE.
## Раньше бомбы с одинаковым фитилём взрывались в одном кадре: игра вставала, и видна была одна
## вспышка. Паузы 0,4 с держат вспышки реже трёх в секунду.
static func hush() -> void:
	for c in World.machines:
		var bomb: AtomBomb = World.machines[c] as AtomBomb
		if bomb != null and bomb.lit():
			bomb.fuse_left = maxf(bomb.fuse_left, Balance.BLAST_CHAIN_FUSE)


## Каким бомбам склада bombs сгореть в этом взрыве: всем, кроме BLAST_CHAIN_BOMBS. Оставшиеся
## стоят от центра через равные промежутки — склад рвёт землю по всей своей длине.
static func surplus(bombs: Array[Vector2i], center: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if bombs.size() <= Balance.BLAST_CHAIN_BOMBS:
		return out
	bombs.sort_custom(_nearer.bind(center))
	var kept: int = 0
	for i in bombs.size():
		if (i + 1) * Balance.BLAST_CHAIN_BOMBS / bombs.size() > kept:
			kept += 1
		else:
			out.append(bombs[i])
	return out


## Заряды в круге взрыва загораются коротким фитилём (горящие — догорают быстрее): ряд хлопает
## по очереди. Сколько зажглось. Отвечает за них тот же, кто поджёг первый.
static func _chain(center: Vector2i, r: int, uid: int) -> int:
	var n: int = 0
	var bombs: Array[Vector2i] = []
	var ry: int = depth(r)
	for c in World.machines:
		var m = World.machines[c]
		if is_instance_valid(m) and m is Dynamite and not m.is_queued_for_deletion() \
				and _inside(c.x - center.x, c.y - center.y, r, ry):
			if (m as Dynamite).chain(uid):
				n += 1
				if (m as Dynamite).atomic():
					bombs.append(c)
	var extra: Array[Vector2i] = surplus(bombs, center)
	for c in extra:
		(World.machines[c] as Dynamite).burn_up()
	if not extra.is_empty() and World.beams != null:
		World.beams.note_machines()   # раз на весь склад: пересчёт обходит все постройки мира
	return n


## Где рванёт бомба из клетки c, которую зажёг взрыв соседа: она падает на дно его воронки. Иначе
## следующие взрывы приходились бы в пустоту, и склад рыл бы немногим больше одной бомбы.
static func chain_floor(c: Vector2i, r: int, uid: int) -> Vector2i:
	var at: Vector2i = c
	while at.y - c.y < depth(r) and at.y + 1 < World.H and not World.is_solid_cell(at + Vector2i.DOWN):
		at.y += 1
	return at if at == c or refusal_pack(at, r, uid) == "" else c


# ------------------------------------------------------------------ ВОЛНА

static func _plan_cow_hops(at: Vector2, r: int, guards: Dictionary) -> Dictionary:
	var hops: Dictionary = {}
	var reach: float = toss_reach(r)
	for node in World.get_tree().get_nodes_in_group("bird_splash_cow"):
		var cow: Plant = node as Plant
		if not is_instance_valid(cow):
			continue
		var delta: Vector2 = cow.global_position - at
		delta.y *= float(r) / float(depth(r))
		if delta.length_squared() > reach * reach:
			continue
		var landing: Vector2i = cow.plan_blast_landing(at, guards)
		if landing.x >= 0:
			hops[cow] = landing
	return hops


## Взрывная волна: героям рядом — мягкая посадка (тот, кто считает их урон), тени разбегаются,
## всем рядом — вспышка, грохот и толчок своему герою (Fx.BLAST, on_fx у каждого экрана).
## heard — грохот уже звучит (detonate_paced).
static func wave(center: Vector2i, r: int, atomic: bool, scenery: Dictionary = {}, rocks: PackedByteArray = PackedByteArray(),
		heard: bool = false) -> void:
	var at: Vector2 = World.cell_to_world(center)
	var reach: float = toss_reach(r)
	if is_instance_valid(World.volcano):
		World.volcano.on_blast(center, r, atomic)   # взрыв в кратере будит вулкан
	for h in Game.players:
		var hero: Player = h as Player
		if hero != null and is_instance_valid(hero) and _wave_hits(hero.global_position - at, r):
			hero.blast_shield(at, reach)
	var flee: float = float(mini(r, Balance.BOMB_RADIUS) * World.TILE) * Balance.BLAST_FLEE_REACH
	for p in World.get_tree().get_nodes_in_group("phantom"):
		if not is_instance_valid(p) or not bool(p.get("alive")) or not p.has_method("force_flee"):
			continue
		if at.distance_to((p as Node2D).global_position) <= flee:
			p.force_flee(Balance.BLAST_FLEE_TIME, at)
	var arg: int = clampi(r, 0, FX_ATOMIC - 1) | (FX_ATOMIC if atomic else 0)
	if not Net.no_view:
		on_fx(at, arg, scenery)
	if not heard:
		_sound(at, atomic)
	if Net.is_host():
		NetPlayers.send_fx(NetCodec.Fx.BLAST, at, arg, 0, rocks)
		NetPlayers.send_sound(at, "blast", _volume(atomic), _pitch(atomic))


static func _volume(atomic: bool) -> float:
	return 2.0 if atomic else -2.0


static func _pitch(atomic: bool) -> float:
	return 0.62 if atomic else 1.0


static func _sound(at: Vector2, atomic: bool) -> void:
	Sfx.play_at("blast", at, _volume(atomic), _pitch(atomic))


## Докуда волна подбрасывает героя, px от центра.
static func toss_reach(r: int) -> float:
	return (float(r) + 0.5) * float(World.TILE) * Balance.BLAST_TOSS_REACH


static func _wave_hits(delta: Vector2, r: int) -> bool:
	if r != Balance.BOMB_WIDE_RADIUS:
		return true
	delta.y *= float(r) / float(depth(r))
	var reach: float = toss_reach(r)
	return delta.length_squared() <= reach * reach


## Событие Fx.BLAST на этом экране (NetPlayers.play_fx): вспышка в мире и толчок своему герою.
## arg — радиус в клетках и бит FX_ATOMIC.
static func on_fx(at: Vector2, arg: int, scenery: Dictionary = {}, rocks: PackedByteArray = PackedByteArray()) -> void:
	var r: int = arg & (FX_ATOMIC - 1)
	var atomic: bool = (arg & FX_ATOMIC) != 0
	if not Net.is_authority() and is_instance_valid(World.volcano):
		World.volcano.on_blast(World.world_to_cell(at), r, atomic)
	if is_instance_valid(UI.world_fx):
		if scenery.is_empty() and atomic and r > 0:
			# На клиенте событие приходит перед обычной пачкой тайлов в том же канале.
			var c: Vector2i = World.world_to_cell(at)
			var guards: Dictionary = guard_cells(c, r + 2, depth(r) + 2)
			var changes: Dictionary[Vector2i, int] = compaction(c, r, guards, disc(c, r))
			scenery = UI.world_fx.capture_atom_ground(c, r, changes, _unpack_rocks(c, rocks))
		UI.world_fx.spawn_blast(at, (float(r) + 0.5) * float(World.TILE), atomic, scenery)
	if atomic and r > 0 and not Net.is_authority():
		# Клиент: клетки пролома идут следом за событием. Срез неба считаем, когда они на
		# месте; второй раз — на случай задержавшейся пачки (срез только опускает стену).
		var cell: Vector2i = World.world_to_cell(at)
		for delay in SKY_DELAYS:
			World.get_tree().create_timer(delay).timeout.connect(_cut_sky_here.bind(cell, r))
	var hero: Player = Game.player as Player
	if hero != null and is_instance_valid(hero) and atomic:
		# Камера показывает взрыв, даже если волна героя унесла; широкую воронку — с отъездом.
		hero.blast_glance(at, r == Balance.BOMB_WIDE_RADIUS)
	if hero != null and is_instance_valid(hero) and _wave_hits(hero.global_position - at, r):
		hero.blast_toss(at, toss_reach(r), Balance.BOMB_TOSS if atomic else Balance.DYNAMITE_TOSS)


# ------------------------------------------------------------------ РЕВИЗИЯ ЭКОНОМИКИ

## Числа для ревизии (tools/economy_dump.gd → economy_audit.py, § 7 «Взрывы»): сколько клеток в
## кругах и кольце, сколько предметов и находок самое большее и какие блоки взрыв берёт.
static func audit() -> Dictionary:
	var tk: Array = IDs.T.keys()
	var soft: Array = []
	for t in range(1, IDs.TILE_COUNT):
		if soft_tile(t) and int(DB.tile_drop(t)) != IDs.I.NONE:
			soft.append(tk[t])
	return {
		"dynamite_cells": offsets(Balance.DYNAMITE_RADIUS).size(),
		"dynamite_drops": offsets(Balance.DYNAMITE_RADIUS).size() / Balance.DYNAMITE_DROP_EVERY,
		"drop_every": Balance.DYNAMITE_DROP_EVERY,
		"bomb_cells": offsets(Balance.BOMB_NET_RADIUS).size(),
		"bomb_ring": ring(Vector2i.ZERO, Balance.BOMB_NET_RADIUS).size(),
		"bomb_wide_cells": offsets(Balance.BOMB_WIDE_RADIUS).size(),
		"bomb_wide_width": Balance.BOMB_WIDE_RADIUS * 2 + 1,
		"bomb_wide_glass": Balance.BOMB_WIDE_GLASS,
		"bomb_rockfall": Balance.BOMB_NET_ROCKFALL,
		"bomb_wide_rockfall": Balance.BOMB_WIDE_ROCKFALL,
		"bomb_press": Balance.BOMB_PRESS,
		"trophies": Balance.BOMB_TROPHIES,
		"crystals": Balance.BOMB_CRYSTALS,
		"obsidian": Balance.BOMB_OBSIDIAN,
		"hard_max": Balance.BLAST_HARD_MAX,
		"soft_tiles": soft,
		"dynamite": IDs.I.keys()[IDs.I.DYNAMITE],
		"bomb": IDs.I.keys()[IDs.I.ATOM_BOMB],
		"trophy": IDs.I.keys()[IDs.I.ATOM_GLASS],
	}
