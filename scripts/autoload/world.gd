extends "res://scripts/autoload/world_light.gd"
## Мир: тайловая сетка, процедурная генерация, физика тайлов, реестр построек.
## Размеры поля W и H, номер мира world_seed и край biome — в лёгкой части (world_light.gd):
## её одной хватает меню.

const SEA_LEVEL: int = 52
const TILE: int = 16

const TREE_CHANCE: float = 0.10      # шанс дерева на колонку (до учёта зазора)
const TREE_MIN_GAP: int = 6          # минимум колонок между соседними стволами

const FLUID_MAX: int = 8             # сколько порций воды помещается в клетке
const FLUID_STEP: float = 0.05       # период шага симуляции воды, сек
const FLUID_VISIBLE: int = 2         # с какого уровня вода видна: 1 порция — плёнка, тайл AIR
## Замкнутая яма (#45, #70): вода растекается по ровному дну, только если
## ряд над этим дном упирается в стенки с обеих сторон, а пол под рядом
## не обрывается. Стенку ищем вдоль всей площадки до первого разрыва в полу —
## шире FLUID_GAP клеток без опоры подряд. Разрыв значит «площадка кончилась»:
## это ровная земля у обрыва, а не яма, и вода стоит на месте. Ямка уже или
## равная FLUID_GAP — это ямка в дне: яму она не открывает, вода стекает в неё.
## Замер (сценарии fluid и fluid_pools, #70): ямы 12–48 клеток наполняются
## целиком, на ровной площадке без ям плёнки нет (0 клеток), вода из ямы
## уходит в шахту шириной 2. Доля колонок поверхности «в яме» при FLUID_GAP
## 0 / 1 / 2 / 3 / 4 — 41–46 / 47–50 / 54–57 / 60–61 / 66–67 % (у прежнего
## ряда с лимитом 16 было 85–91 %). 2 — шахта, которую копает игрок
## (1–2 клетки), ещё ямка в дне; шире — уже обрыв.
const FLUID_GAP: int = 2
## Жёсткий предел поиска стенки, клеток в каждую сторону: дальше — «не яма»,
## даже если пол не обрывается. Яма шире предела наполняется не целиком.
## Замер (fluid_pools): в яме 48 клеток за шаг воды просматривается не больше
## ~2300 клеток (~0.7 мс при 300 нс на клетку), на озере 25×4 — не больше
## ~230, как и при прежнем ряде в 16 клеток: разрыв в полу обрывает поиск
## раньше предела. 64 — вчетверо больше прежнего ряда в 16 клеток.
const FLUID_SCAN: int = 64

const LIGHT_CHUNK: int = 8            # размер чанка пространственного хэша света (клетки)
const LIGHT_MIN: float = 0.05         # минимальный свет тайла, дающий источник
const LIGHT_BASE_RADIUS: float = 46.0 # базовый радиус свечения тайла
const LIGHT_RADIUS_PER_POWER: float = 60.0
const LIGHT_CHUNKS_X: int = (W + LIGHT_CHUNK - 1) / LIGHT_CHUNK  # чанков по ширине
const LIGHT_CHUNKS_Y: int = (H + LIGHT_CHUNK - 1) / LIGHT_CHUNK  # чанков по высоте

var tiles: PackedByteArray = PackedByteArray()
var surface: PackedInt32Array = PackedInt32Array()
## Срез задней стены (ADR-035): столбцы, которые атомный взрыв открыл небу. Значение — строка,
## ниже которой стена рисуется снова. Сам рельеф (surface) не меняется: от него идут границы
## биомов, глубина червя и место рождения теней. Пусто — стена под рельефом, как всегда.
var sky_cut: Dictionary[int, int] = {}
signal relief_changed
var tilemap: TileMapLayer = null
## Декор-слой флоры (ADR-003 V2): только картинка, из сида и тайлов (scripts/world/decor.gd).
var decor: TileMapLayer = null
## Уплотнение меняет данные сразу, а недорогие визуальные правки догоняют волной.
const BLAST_PAINT_BUDGET_US: int = 2300
const BLAST_PAINT_LIMIT: int = 192
var _blast_paint: PackedInt32Array = PackedInt32Array()
## Не раньше какого времени (с, по часам покраски _paint_clock) красить клетку очереди: атомная
## волна перекрашивает карту кольцом вслед за фронтом (sweep_blast_paint). Ноль — сразу.
var _blast_paint_at: PackedFloat64Array = PackedFloat64Array()
## Часы покраски — игровое время (сумма delta), как у эффекта волны: по настоящим часам кольцо
## отставало от фронта, когда кадры идут быстрее (сценарии в CI) или медленнее (слабый телефон).
var _paint_clock: float = 0.0
var _blast_paint_head: int = 0
## Клетки взрыва, отложенные до sweep_blast_paint (apply_blast_cells с paint_now = false).
var _blast_deferred: PackedInt32Array = PackedInt32Array()
## Метка «клетка уже ждёт в _blast_deferred», по байту на клетку мира.
var _blast_marked: PackedByteArray = PackedByteArray()
var _blast_decor: Dictionary[int, Vector2i] = {}
var blast_paint_peak_us: int = 0

var terminals: Array[Vector2i] = []
## Какую главу журнала выдаёт терминал: клетка -> номер главы (0..8). Терминалы
## базы — главы 0–1, терминал i-й руины — глава Lore.BASE_TERMINALS + i (#29).
var terminal_chapters: Dictionary = {}
var vents: Array[Vector2i] = []
## Клетка лагеря высадки (центр площадки). Ядро сюда больше не ставится тайлом:
## оно лежит в сундуке лагеря и ставится игроком куда угодно (#175).
var beacon_cell: Vector2i = Vector2i.ZERO
## Сундук лагеря: кирка нет, светокристаллы, уголь и стартовое ядро.
var camp_chest_cell: Vector2i = Vector2i(-1, -1)
var spawn_point: Vector2 = Vector2.ZERO
## Блок «старт» редактора карты (docs/adr/0011-workshop.md, § 6): клетка, где котик начинает
## игру на этой карте. NO_START — блока нет: котик начинает у лагеря (camp_spawn).
const NO_START: Vector2i = Vector2i(-1, -1)
var start_cell: Vector2i = NO_START
## Где котик начинает без блока «старт»: место у лагеря, которое выбрал генератор.
var camp_spawn: Vector2 = Vector2.ZERO
var lights: Array[Dictionary] = []
var machines: Dictionary = {}       # Vector2i -> Node (машина)
## Канатка (docs/ski.md, пакет 2): канаты между опорами и гондолы.
var cableway: Cableway = null

## Лучи света (ADR-005, #164). Перестраиваются в _process, не чаще раза в кадр.
var beams: Beams = Beams.new()
## Ручки света луча: клетка → источник World.add_light_source. Снимаются целиком
## при перестроении, чтобы погасшие клетки не продолжали светить.
var _beam_lights: Dictionary = {}
var astar: AStarGrid2D = null
var gen_stats: Dictionary = {}     # замеры последней генерации мира

# --- Реестр источников света -------------------------------------------------
# _light_cells: Vector2i клетка -> источник света, даваемый тайлом.
# _light_chunks: индекс чанка -> Array источников света внутри чанка.
# _light_flat: индекс чанка -> PackedFloat32Array (x, y, r², power) — зеркало
# чанка для быстрого light_at: в горячем цикле словари не трогаем.
# Чанки хранятся в обычных массивах, а не в словаре: индекс считается
# арифметикой, без хеширования Vector2i.
# Реестр нужен, чтобы обновлять свет точечно, а не пересобирать весь мир.
var _light_cells: Dictionary = {}
var _light_chunks: Array = []
var _light_flat: Array = []
var _light_max_radius: float = 0.0  # максимальный радиус источника в мире
var _light_reach: int = 1           # на сколько чанков в сторону достаёт этот радиус
var _tile_light_pow: PackedFloat32Array = PackedFloat32Array()  # свет тайла по id
var _atlas_cache: Array = []          # id тайла -> координаты в атласе
var _trees: int = 0

# --- Вода ---------------------------------------------------------------------
# fluid: уровень воды в клетке, 0..FLUID_MAX. Ноль — клетка сухая.
# Уровень нужен, чтобы отличать «в клетке стоит вода» от «в клетке её полно»:
# без уровней вода не умеет растекаться ровным слоем и не может заполнить
# яму снизу вверх.
var fluid: PackedByteArray = PackedByteArray()
## Рисунок воды (#1542), а не ещё один запас: высота в пикселях и изменённые
## отрезки строк. Из уровней заново строятся и у гостя, и при загрузке.
var _water_px: PackedByteArray = PackedByteArray()
var _water_rows: Dictionary = {}
# Лава (хотелка ребёнка: «лава должна течь, но быть вязкой»): уровни 0..LAVA_MAX,
# шаг раз в LAVA_STEP (вода — 0,05 с). Вниз стекает сразу, вбок — по одной порции и
# только при перепаде ≥ 2: растекается на 2–3 клетки и густо стоит. Вода рядом —
# лава застывает камнем. Считает хост; клиенты видят тайлы. В сохранение уровни не
# пишутся: после загрузки каждая клетка лавы — полная.
const LAVA_MAX: int = 4
const LAVA_STEP: float = 0.3
var lava: PackedByteArray = PackedByteArray()
var _lava_queue: PackedInt32Array = PackedInt32Array()
var _lava_queued: PackedByteArray = PackedByteArray()
var _lava_timer: float = 0.0
var lava_ticks: int = 0
var _fluid_queue: PackedInt32Array = PackedInt32Array()  # клетки на пересчёт
var _fluid_queued: PackedByteArray = PackedByteArray()   # флаг «уже в очереди»
var _fluid_timer: float = 0.0
# Замеры воды (сценарий fluid, замеры в PR): сколько стоит симуляция.
var fluid_ticks: int = 0        # шагов симуляции с непустой очередью
var fluid_steps: int = 0        # пересчётов клеток (вызовов _fluid_step_cell)
var fluid_scan_cells: int = 0   # клеток, просмотренных сканированием вбок
var fluid_tick_us: int = 0      # суммарное время шагов, мкс
var fluid_tick_us_max: int = 0  # самый дорогой шаг, мкс
var fluid_scan_tick_max: int = 0  # больше всего клеток сканирования за один шаг (#70)


func _ready() -> void:
	blind = DisplayServer.get_name() == "headless" and DataMove.dedicated_server(OS.get_cmdline_user_args())
	_build_tileset()
	_build_tile_light_table()
	_build_atlas_cache()
	_build_defense_tables()
	_reset_light_chunks()
	_reset_fluid()


## Свойства тайлов поменялись (свои блоки мира сервера, WorldPack): таблицы твёрдости,
## света и открытых сторон — заново. Атлас DB обновлён на месте: тайлсет тот же.
func refresh_tile_tables() -> void:
	_build_tile_light_table()
	_build_atlas_cache()
	_build_defense_tables()


## Порог шума для жилы при множителе богатства m (WorldPack): m = 1 — base,
## больше — порог ниже (жил больше), m = 0 — порог выше любого шума (жил нет).
static func ore_threshold(base: float, m: float, k: float = 0.07) -> float:
	if m <= 0.0:
		return 2.0
	return base + (1.0 - m) * k


## Кэш света тайлов по id — чтобы не лезть в словарь DB в горячих циклах.
func _build_tile_light_table() -> void:
	_tile_light_pow.resize(IDs.TILE_COUNT)
	for id in range(IDs.TILE_COUNT):
		_tile_light_pow[id] = DB.tile_light(id)


## Кэш координат атласа по id тайла: поиск в словаре на каждой клетке дорогой.
## _atlas_cache — «лицо» тайла, _atlas_var — все варианты (ADR-003 V1).
func _build_atlas_cache() -> void:
	_atlas_cache.clear()
	for id in range(IDs.TILE_COUNT):
		_atlas_cache.append(DB.atlas_of_tile.get(id, Vector2i(-1, -1)))
	_atlas_var = DB.atlas_var
	_open_tbl.resize(IDs.TILE_COUNT)
	for id in range(IDs.TILE_COUNT):
		_open_tbl[id] = 0 if DB.tile_solid(id) else 1


## Выделенный сервер без окна (--server под --headless): клетки мира рисовать некому. Тайлы
## атласа не заводим и слои тайлов не заполняем — мир живёт в массиве tiles, слой его только
## показывает. Тайлов в атласе тысячи, а движок заводит их по одному и на каждый заново
## сортирует весь список (TileSetAtlasSource.create_tile): на старте службы это до полутора секунд
## из двадцати, которые даёт ей автообновление (tools/server/autoupdate.py, #960). Сервер с
## окном и игра рисуют, как рисовали.
var blind: bool = false

## Игра тайлов не ждёт: их заводит рабочий поток, пока грузится остальное. Источник, который ещё
## набирается, в тайлсете не стоит — слои о нём не знают; готовый встаёт целиком (_attach_tiles).
## Мир, который построили раньше, его дождётся (_sync_all).
var _tiles_src: TileSetAtlasSource = null
var _tiles_task: int = -1          ## задача WorkerThreadPool; -1 — источник на месте
var _tiles_stop: bool = false      ## игру закрывают, пока тайлы ещё заводятся


func _build_tileset() -> void:
	var ts: TileSet = TileSet.new()
	ts.tile_size = Vector2i(TILE, TILE)
	_tiles_src = TileSetAtlasSource.new()
	# Картинку с полями движок собирает по списку тайлов в основном потоке: включаем готовому.
	_tiles_src.use_texture_padding = false
	_tiles_src.texture = DB.atlas_texture
	_tiles_src.texture_region_size = Vector2i(TILE, TILE)
	if not blind:
		_tiles_task = WorkerThreadPool.add_task(_fill_tiles.bind(_tiles_src, DB.atlas_cells.duplicate()), true)
	tilemap = TileMapLayer.new()
	tilemap.name = "Tiles"
	tilemap.tile_set = ts
	add_child(tilemap)
	if blind:
		_attach_tiles()   # пустой: рисовать им нечего
	decor = preload("res://scripts/world/decor.gd").new()   # ADR-003 V2: декор-слой флоры
	add_child(decor)
	cableway = Cableway.new()
	cableway.name = "Cableway"
	add_child(cableway)
	_build_sheath_layer(ts)


## Рабочий поток. Список клеток у него свой: перерисовка атласа собирает DB.atlas_cells заново.
## Клетки — по порядку движка (столбцами): список, который он сортирует после каждого тайла, всегда
## уже готов, и семь тысяч тайлов заводятся за 0,4 с вместо 1,4.
func _fill_tiles(src: TileSetAtlasSource, cells: Array) -> void:
	cells.sort()
	for ac in cells:
		if _tiles_stop:
			return
		src.create_tile(ac)
	_attach_tiles.call_deferred()


## Источник с тайлами — в тайлсет: набрался сам или понадобился уже сейчас (тогда ждём).
func _attach_tiles() -> void:
	if _tiles_src == null:
		return
	if _tiles_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_tiles_task)
		_tiles_task = -1
	_tiles_src.use_texture_padding = true
	tilemap.tile_set.add_source(_tiles_src, 0)
	_tiles_src = null


func _exit_tree() -> void:
	if _tiles_task >= 0:   # закрыли раньше, чем тайлы набрались: поток бросает список на полпути
		_tiles_stop = true
		WorkerThreadPool.wait_for_task_completion(_tiles_task)
		_tiles_task = -1


# ------------------------------------------------------------ ГЕНЕРАЦИЯ

func generate(p_seed: int) -> void:
	var t_start: int = Time.get_ticks_usec()
	var rng := _generate_terrain(p_seed)
	_finish_generation(rng, t_start)


## Шаги 1–7. До руин и выравнивания лагеря сравниваем с Rust исходный рельеф,
## клетки и места деревьев. Дальше расходуем ту же последовательность ГСЧ.
func _generate_terrain(p_seed: int) -> RandomNumberGenerator:
	Blast.drop()   # взрыв прошлого мира досчитывать негде
	_blast_paint.clear()
	_blast_paint_at.clear()
	_blast_deferred.clear()
	_blast_marked = PackedByteArray()
	_blast_paint_head = 0
	_blast_decor.clear()
	blast_paint_peak_us = 0
	BirdSplash.clear_world()
	world_seed = p_seed
	# Пушок прошлого мира уходит сам (сверяется с World.yard_neighbour): пока новый мир
	# строится, клетки на месте прошлого двора не зовут его строку «ушёл» (#1471).
	yard_neighbour = null
	_light_doors_reset()
	if cableway != null:
		cableway.reset()
	Village.biome = biome   # котики в шарфиках и задания — до постройки деревни
	if _tile_light_pow.size() < IDs.TILE_COUNT:
		_build_tile_light_table()
	if _atlas_cache.size() < IDs.TILE_COUNT:
		_build_atlas_cache()
	if _psolid_tbl.size() < IDs.TILE_COUNT:
		_build_defense_tables()
	for m in machines.values():
		if is_instance_valid(m):
			# Снять с дерева сразу: queue_free оставляет _process до конца кадра,
			# и сундук прошлого сценария тикает в клетке нового накопителя
			# (сид 4242, шард 2/3). free() нельзя — свет ещё держит ссылку.
			var parent: Node = m.get_parent()
			if parent != null:
				parent.remove_child(m)
			m.queue_free()
	machines.clear()

	tiles = PackedByteArray()
	tiles.resize(W * H)
	tiles.fill(0)
	surface = PackedInt32Array()
	surface.resize(W)
	sky_cut.clear()
	terminals.clear()
	terminal_chapters.clear()
	vents.clear()
	machines.clear()

	lights.clear()
	_light_cells.clear()
	_beam_lights.clear()
	if beams != null:
		beams.cells.clear()
		beams.strong_cells.clear()
		beams.lit_doors.clear()
		beams.segments.clear()
		# Подпись прошлого мира совпадает с пустой картой. Без сброса rebuild
		# новой главы видит «ту же» подпись и не записывает луч (#215).
		beams._sig = 0
		# Словарь машин уже пуст, а плоская карта занятости — нет: иначе луч
		# нового забега упирается в клетки построек прошлого мира.
		beams.note_machines()
		beams.mark_dirty()
	_reset_light_chunks()
	_light_max_radius = 0.0
	_light_reach = 1
	_trees = 0
	tree_spots.clear()
	_defense_reset()
	# Тайлмап — узел автозагрузки: он переживает смену сцены, а _sync_all рисует только
	# занятые клетки. Без очистки в воздухе нового мира висели блоки прошлого: после игры на
	# сервере в «Снегу» в своём мире оставались склоны курорта (их видно, но их нет).
	if tilemap:
		tilemap.clear()
	# Обшивка — слой прошлого мира. Без сброса новая глава рисует чужой фон.
	if sheath.size() != W * H:
		sheath.resize(W * H)
	sheath.fill(SHEATH_NONE)
	if sheathmap:
		sheathmap.clear()
	if backmap:
		backmap.clear()

	graves.clear()   # могилки — у каждого мира свои
	_rebuild_graves()
	fountain_flowers = 0

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = world_seed

	var n_height: FastNoiseLite = _noise(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.0065, 4, world_seed)
	var n_hill: FastNoiseLite = _noise(FastNoiseLite.TYPE_SIMPLEX, 0.021, 2, world_seed + 11)
	var n_c1: FastNoiseLite = _noise(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.042, 3, world_seed + 23)
	var n_c2: FastNoiseLite = _noise(FastNoiseLite.TYPE_SIMPLEX, 0.075, 2, world_seed + 37)
	var n_crystal: FastNoiseLite = _noise(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.0085, 2, world_seed + 51)

	# --- 1. Высота поверхности -------------------------------------------------
	# Свой мир сервера (WorldPack): средняя высота и холмистость (без файла — 44 и 1).
	# Биом (Горы — высокие и крутые, Город — ровный) — Biomes.GEN; файл мира сверху.
	var base_h: float = WorldPack.gen("height", float(Biomes.gen(biome, "height", 44.0)))
	var hills: float = WorldPack.gen("hills", float(Biomes.gen(biome, "hills", 1.0)))
	var peaks: int = int(Biomes.gen(biome, "peaks", -1))
	for x in range(W):
		var h: float = base_h + n_height.get_noise_1d(float(x)) * 15.0 * hills
		h += n_hill.get_noise_1d(float(x)) * 5.0 * hills
		surface[x] = clampi(int(round(h)), 16, H - 20)
	# Костяной край (#1263): поверхность уступами — столовые горы ступенями по terraces клеток
	# (уступ в три клетки котик берёт прыжком).
	var terr: int = int(Biomes.gen(biome, "terraces", 0))
	if terr > 1:
		for x in range(W):
			surface[x] = clampi(int(round(float(surface[x]) / float(terr))) * terr, 16, H - 20)
	# Горы: голая скала — выше линии вершин и не меньше PEAKS_BARE верхних рядов рельефа. На сиде
	# 7331 весь рельеф ниже линии (самая высокая трава — в ряду 35, линия — 30), и скалы не было.
	if peaks > 0:
		var highest: int = H
		for x in range(W):
			highest = mini(highest, surface[x])
		peaks = maxi(peaks, highest + PEAKS_BARE)

	# --- 2. Заливка породы -----------------------------------------------------
	# Костяной край: под травой — песчаник пластами (видно в обрывах уступов), а не глина.
	var band: int = int(Biomes.gen(biome, "sandstone", 0))
	for x in range(W):
		var top: int = surface[x]
		var crystal_biome: bool = n_crystal.get_noise_1d(float(x)) > 0.34
		var rock_top: bool = top < peaks   # Горы: выше линии вершин — голая скала
		for y in range(top, H):
			var t: int = IDs.T.STONE
			if rock_top and y <= top + 3:
				t = IDs.T.STONE
			elif y == top:
				t = IDs.T.GRASS
			elif band > 0 and y <= top + band:
				t = IDs.T.SANDSTONE
			elif y <= top + 3:
				t = IDs.T.DIRT
			elif y >= H - 3:
				t = IDs.T.BEDROCK
			elif y == H - 4:
				t = IDs.T.SCRAP_ORE
			if crystal_biome and y > top + 2 and rng.randf() < 0.05 * WorldPack.ore("crystal"):
				t = IDs.T.CRYSTAL_ORE
			tiles[y * W + x] = t
		# Песок у воды
		if top > SEA_LEVEL - 1:
			for y in range(maxi(top - 1, SEA_LEVEL - 3), mini(top + 4, H)):
				if tiles[y * W + x] == IDs.T.STONE or tiles[y * W + x] == IDs.T.DIRT:
					tiles[y * W + x] = IDs.T.SAND

	# --- 3. Пещеры ------------------------------------------------------------
	var caves: float = WorldPack.gen("caves", float(Biomes.gen(biome, "caves", 1.0)))
	var c_thr1: float = 0.40 + (1.0 - caves) * 0.25
	var c_thr2: float = 0.55 + (1.0 - caves) * 0.20
	for x in range(W):
		if caves <= 0.0:
			break
		var top: int = surface[x]
		for y in range(top + 4, H - 3):
			var fy: float = float(y) * 1.55
			var v1: float = n_c1.get_noise_2d(float(x), fy)
			var v2: float = n_c2.get_noise_2d(float(x) * 1.3, fy * 1.1)
			if v1 > c_thr1 or v2 > c_thr2:
				tiles[y * W + x] = IDs.T.AIR

	# --- 4. Норизонтальные тоннели (удобно строить базу) ----------------------
	var tunnels: int = int(WorldPack.gen("tunnels", 4.0))
	for t in tunnels:
		var base_y: float = 92.0 + float(t) * 16.0 + rng.randf_range(-6.0, 6.0)
		var freq: float = rng.randf_range(0.018, 0.032)
		var phase: float = rng.randf_range(0.0, 10.0)
		for x in range(W):
			var ty: int = int(base_y + sin(float(x) * freq + phase) * 9.0)
			for dy in range(-2, 3):
				var y: int = ty + dy
				if y > surface[x] + 5 and y < H - 4:
					tiles[y * W + x] = IDs.T.AIR

	# --- 5. Жилы руд ----------------------------------------------------------
	var n_coal: FastNoiseLite = _noise(FastNoiseLite.TYPE_SIMPLEX, 0.13, 2, world_seed + 71)
	var n_copper: FastNoiseLite = _noise(FastNoiseLite.TYPE_SIMPLEX, 0.15, 2, world_seed + 83)
	var n_iron: FastNoiseLite = _noise(FastNoiseLite.TYPE_SIMPLEX, 0.16, 2, world_seed + 97)
	var n_crys: FastNoiseLite = _noise(FastNoiseLite.TYPE_SIMPLEX, 0.14, 2, world_seed + 109)
	var n_scrap: FastNoiseLite = _noise(FastNoiseLite.TYPE_SIMPLEX, 0.11, 2, world_seed + 131)
	# Сера (docs/rubber.md): свой шум, глубже всех руд. Берёт только камень, что остался после
	# остальных жил, — прежние жилы на том же сиде стоят, где стояли.
	var n_sulfur: FastNoiseLite = _noise(FastNoiseLite.TYPE_SIMPLEX, 0.15, 2, world_seed + 163)
	# Богатство руд мира сервера: множитель 1 — пороги как были, 0 — руды нет.
	# Биом тоже богаче или беднее рудой (Горы — железом, Адский край — углём и кристаллом).
	var t_coal: float = ore_threshold(0.60, WorldPack.ore("coal") * Biomes.ore(biome, "coal"))
	var t_scrap: float = ore_threshold(0.66, WorldPack.ore("scrap") * Biomes.ore(biome, "scrap"))
	var t_copper: float = ore_threshold(0.63, WorldPack.ore("copper") * Biomes.ore(biome, "copper"))
	var t_iron: float = ore_threshold(0.66, WorldPack.ore("iron") * Biomes.ore(biome, "iron"))
	var t_crys: float = ore_threshold(0.70, WorldPack.ore("crystal") * Biomes.ore(biome, "crystal"))
	var t_sulfur: float = ore_threshold(SULFUR_NOISE, WorldPack.ore("sulfur") * Biomes.ore(biome, "sulfur"))

	for x in range(W):
		var top: int = surface[x]
		for y in range(top + 2, H - 3):
			var idx: int = y * W + x
			if tiles[idx] != IDs.T.STONE and tiles[idx] != IDs.T.DIRT and tiles[idx] != IDs.T.SAND:
				continue
			var depth: float = float(y - top) / float(H - top)
			var v: float = n_coal.get_noise_2d(float(x), float(y))
			if v > t_coal and depth > 0.03:
				tiles[idx] = IDs.T.COAL_ORE
				continue
			v = n_scrap.get_noise_2d(float(x), float(y))
			if v > t_scrap and depth < 0.35:
				tiles[idx] = IDs.T.SCRAP_ORE
				continue
			v = n_copper.get_noise_2d(float(x), float(y))
			if v > t_copper and depth > 0.06:
				tiles[idx] = IDs.T.COPPER_ORE
				continue
			v = n_iron.get_noise_2d(float(x), float(y))
			if v > t_iron and depth > 0.22:
				tiles[idx] = IDs.T.IRON_ORE
				continue
			v = n_crys.get_noise_2d(float(x), float(y))
			if v > t_crys and depth > 0.45:
				tiles[idx] = IDs.T.CRYSTAL_ORE
				continue
			v = n_sulfur.get_noise_2d(float(x), float(y))
			if v > t_sulfur and depth > float(REGROW_DEPTH[IDs.T.SULFUR_ORE]) and tiles[idx] == IDs.T.STONE:
				tiles[idx] = IDs.T.SULFUR_ORE

	# --- 5b. Песчаные карманы: песок для стекла не только у далёких озёр (ревизия
	# баланса, docs/economy.md § 7 «Песок для стекла»). Своё ГСЧ — мир не сдвигается.
	_place_sand_pockets()
	# --- 5c. Глиняные пласты на глубине — дорожки Большого червя (#418).
	_place_worm_clay()
	# --- 5d. Костяной край (#1263): окаменелые кости в обрывах и пещерах. Своё ГСЧ.
	if float(Biomes.gen(biome, "fossils", 0.0)) > 0.0:
		_place_fossils(float(Biomes.gen(biome, "fossils", 0.0)))

	# --- 6. Вода и лава -------------------------------------------------------
	# Адский край: моря — лавовые.
	var sea: int = IDs.T.LAVA if bool(Biomes.gen(biome, "lava_sea", false)) else IDs.T.WATER
	for x in range(W):
		var top: int = surface[x]
		if top > SEA_LEVEL:
			for y in range(SEA_LEVEL, top):
				if tiles[y * W + x] == IDs.T.AIR:
					tiles[y * W + x] = sea
	var n_lava: FastNoiseLite = _noise(FastNoiseLite.TYPE_SIMPLEX, 0.06, 2, world_seed + 149)
	var t_lava: float = ore_threshold(0.55, WorldPack.gen("lava", float(Biomes.gen(biome, "lava", 1.0))), 0.15)
	for x in range(W):
		for y in range(126, H - 3):
			var idx: int = y * W + x
			if tiles[idx] == IDs.T.AIR and n_lava.get_noise_2d(float(x), float(y)) > t_lava:
				tiles[idx] = IDs.T.LAVA

	# --- 6b. Адский край (#1286): у лавы — корка обсидиана. Без ГСЧ мира.
	if float(Biomes.gen(biome, "obsidian", 0.0)) > 0.0:
		_place_obsidian(float(Biomes.gen(biome, "obsidian", 0.0)))

	# --- 7. Деревья, трава, камни --------------------------------------------
	# Сначала деревья: крона занимает место над поверхностью, иначе мох и кристаллы
	# выросли бы сквозь неё.
	# Деревья не жмутся друг к другу: между соседними стволами держим
	# минимальный зазор, иначе лес превращается в сплошную стену.
	var last_tree_x: int = -TREE_MIN_GAP
	# Снежный мир и грибной лес: вместо свечников — ёлочки и гигантские грибы (_place_plants).
	var own_trees: bool = not Biomes.native_trees(biome)
	for x in range(2, W - 2):
		# Вокруг базы деревьев нет: площадку всё равно выровняют и вычистят.
		if absi(x - W / 2) <= 18 or own_trees:
			continue
		var top: int = surface[x]
		if get_tile(x, top) != IDs.T.GRASS:
			continue
		if x - last_tree_x < TREE_MIN_GAP:
			continue
		if rng.randf() < TREE_CHANCE * WorldPack.gen("trees", float(Biomes.gen(biome, "trees", 1.0))):
			# Свечников из тайлов больше нет (отзыв: «старые деревья не вписываются —
			# оставляем только новые»): место запоминаем, там вырастет сакура или
			# яблоня (_place_plants). ГСЧ тратится как прежде — мир не сдвигается.
			_tree_spot(x, top, rng)
			last_tree_x = x
	# Трава и светящиеся кристаллы — только в пустые клетки над поверхностью.
	for x in range(2, W - 2):
		var top: int = surface[x]
		if get_tile(x, top) != IDs.T.GRASS:
			continue
		if get_tile(x, top - 1) != IDs.T.AIR:
			continue
		var r: float = rng.randf()
		# В Ёлочном лесу (#1245) кочек мха вдвое больше: подстилка под елями.
		var moss_k: float = 0.09 if biome == Biomes.FOREST else 0.045
		if r < moss_k and biome != Biomes.SNOW and biome != Biomes.HELL and biome != Biomes.BONES:
			set_tile_raw(x, top - 1, IDs.T.MOSS)
		# r < 0.060 — раньше светокристалл на лугу. Теперь светильник один — фонарь, а
		# фонари в поле не растут: бросок оставлен, чтобы мир на том же сиде не сдвинулся.

	return rng


## Шаги 8–10: руины, лагерь, вентиляция. На вентиляции кончается общее ГСЧ мира — дальше у каждого
## шага своё. Этот мир, до деревни и озёр, сверяется с Rust (tools/world_reference.gd, ADR-037).
func _place_stations(rng: RandomNumberGenerator) -> void:
	# --- 8. Руины станции -----------------------------------------------------
	# Большинство под землёй: прогулка по траве не снимает главы и тайники.
	# База (шаг 9) и небесный тайник (шаг 11) не трогаются.
	_clear_ruin_caches()
	_ruin_hollow = _sky_hollow()
	var ruins: int = 7
	for i in ruins:
		var rx: int = int((float(i) + 0.5) / float(ruins) * float(W)) + rng.randi_range(-18, 18)
		rx = clampi(rx, 12, W - 20)
		if absi(rx - W / 2) < 34:
			rx = clampi(rx + 44, 12, W - 20)
		_place_ruin(rx, rng, i)

	# --- 9. База (релей) ------------------------------------------------------
	var bx: int = W / 2
	_flatten(bx, 17)
	_place_base(bx)

	# --- 10. Вентиляция -------------------------------------------------------
	_place_vents(rng)


func _finish_generation(rng: RandomNumberGenerator, t_start: int) -> void:
	var bx: int = W / 2
	_place_stations(rng)

	# --- 10a. Мурград — деревня котиков (docs/cats.md). После вентиляций и без
	# ГСЧ мира: места вентиляций и остальной мир не сдвигаются.
	_place_village()
	# --- 10a+. Город котиков: кварталы у площадки котолёта и до Мурграда, пекарня, ратуша.
	_place_city()
	# --- 10a'. Озёра-оазисы с песчаными берегами (своё ГСЧ): воды больше, на берегах
	# растут пальмы, в воде — живность. В Адском краю оазисов нет — там лава.
	_place_lakes()
	# --- 10a''. Снежный мир: море и озёра сверху замёрзли — лёд.
	if biome == "snow":
		_freeze_water()
	# --- 10a''+. Снежный край: готовый горнолыжный курорт котиков (без ГСЧ мира).
	ski_resort = {}
	if is_instance_valid(ski_posts):
		ski_posts.queue_free()
	ski_posts = null
	if biome == "snow" and not WorldPack.active():
		_place_ski_resort()
	# --- 10a'''. Свой мир сервера: свои блоки в породе и на поверхности, постройки.
	keeper_cell = Vector2i(-1, -1)   # хранитель есть только у мира с уставом
	port_cell = Vector2i(-1, -1)     # и порт котолётов — тоже
	port_board = Vector2i(-1, -1)
	if WorldPack.active():
		_place_pack_blocks()
		_place_pack_structures()
		_place_keeper()
		_place_port(true)
	# --- 10a'''+. Двор у Большого дерева (ADR-012): над лагерем. После деревни и построек
	# мира (их выравнивание чистит небо над собой), до дороги в Мурград, растений и лиан.
	_place_yard(bx)
	# --- 10a''''. Дорога в спрятанный Мурград: лианы на остров и колодец в пещеру — по
	# готовой земле (озёра и постройки мира уже стоят), до растений и лиан.
	_place_village_way()
	# --- 10a'''''. Костяной край (#1263, этап 2): пещера со скелетом мурозавра — подальше от
	# лагеря, деревни, руин и озёр, до растений и лиан. Своё ГСЧ.
	_place_murosaur()
	# --- 10a'''''+. Вулкан Адского края (Volcano): до потоков обсидиана, растений и табличек.
	if is_instance_valid(volcano):
		volcano.queue_free()
	volcano = Volcano.place()
	# --- 10a''''''. Адский край (#1286): застывшие потоки лавы — по готовой земле, мимо лагеря и
	# деревни, до растений (на обсидиане они не растут).
	if float(Biomes.gen(biome, "obsidian", 0.0)) > 0.0:
		_place_obsidian_flows()
	# --- 10a'''''''. Горы (#1297): друзы кристаллов на самых высоких вершинах — мимо лагеря и
	# деревни, до растений. Без ГСЧ: вершины — по готовой земле.
	_place_peak_crystals(int(Biomes.gen(biome, "peak_crystals", 0)))
	# --- 10a''''''''. Песок у лагеря (#1615): Мурград и улицы Города срезают карманы шага 8 —
	# досыпаем, если на стекло для заданий не хватает. Своё ГСЧ; где хватает — мир прежний.
	_top_up_sand()
	# --- 10b. Сакуры, яблони и цветочные кусты — свой ГСЧ, тайлы не трогают.
	_place_plants()
	# --- 10c. Лианы — с потолков пещер и из-под крон; по ним лазают.
	_place_lianas()
	# --- 10d. Таблички «Мурград →» от лагеря — по готовой траве (озёра уже вырыты).
	_place_village_signs()
	_place_volcano_sign()
	# --- 10e. Горы (#1297): козы-котики-альпинисты у вершин — рисунок у каждого игрока свой.
	_place_goats(int(Biomes.gen(biome, "goats", 0)))

	# --- 11. Страховка: ничего не должно висеть в воздухе --------------------
	_fix_floating_trees()
	_settle_vents()

	# --- 11. Небесный тайник (#60): после деревьев, на своём ГСЧ -----------
	_place_sky_cache()
	# --- 11+. Городская канатка — по готовому небу, с мачтами и табличками.
	if _build_city_cable():
		_city_cable_decor()

	# --- 11a. Вода и лава: уровни по готовому миру ---------------------------
	_init_fluid_from_tiles()
	_init_lava_from_tiles()

	# --- 12. Визуализация, свет, поиск пути ----------------------------------
	var t_sync: int = Time.get_ticks_usec()
	_build_biome_rows()
	_sync_all()
	var t_lights: int = Time.get_ticks_usec()
	_rebuild_lights()
	var t_astar: int = Time.get_ticks_usec()
	_build_astar()
	var t_end: int = Time.get_ticks_usec()
	spawn_point = Vector2(float((bx - 4) * TILE) + TILE * 0.5, float(surface[bx] * TILE) - 12.0)
	camp_spawn = spawn_point
	start_cell = NO_START
	_reset_explored()   # туман войны (#59): закрыто всё, кроме старта
	_census_ores()      # бесконечная игра (#174): цель отрастания — эта перепись

	gen_stats = {
		"gen_ms": float(t_end - t_start) / 1000.0,
		"astar_ms": float(t_end - t_astar) / 1000.0,
		"sync_ms": float(t_lights - t_sync) / 1000.0,
		"lights_ms": float(t_astar - t_lights) / 1000.0,
		"lights_count": lights.size(),
		"trees": _trees,
	}
	print("[Мир] генерация: gen=%.0f мс astar=%.0f мс sync=%.0f мс свет=%.0f мс источников=%d деревьев=%d"
			% [gen_stats["gen_ms"], gen_stats["astar_ms"], gen_stats["sync_ms"],
			gen_stats["lights_ms"], gen_stats["lights_count"], gen_stats["trees"]])


## Сетка поиска пути для фантомов. Строится один раз, точечно обновляется при копке.
func _build_astar() -> void:
	astar = AStarGrid2D.new()
	astar.region = Rect2i(0, 0, W, H)
	astar.cell_size = Vector2(TILE, TILE)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	astar.update()
	# Локальная таблица твёрдости: раз в клетку вместо обращения к словарю DB.
	# Прямой вызов метода быстрее, чем вызов через Callable.
	# Для фантомов шлюз — стена всегда, даже открытый (#31): таблица phantom_solid.
	var solid_tbl: PackedByteArray = _psolid_tbl
	var grid: AStarGrid2D = astar
	for y in range(H):
		var row: int = y * W
		for x in range(W):
			if solid_tbl[tiles[row + x]] != 0:
				grid.set_point_solid(Vector2i(x, y), true)


func _update_astar(x: int, y: int) -> void:
	if astar == null:
		return
	if x < 0 or y < 0 or x >= W or y >= H:
		return
	astar.set_point_solid(Vector2i(x, y), _psolid_tbl[tiles[y * W + x]] != 0)


## Кэшированная таблица свойств тайлов — быстрее словарных запросов в DB.
func _tile_flag_table(want_solid: bool) -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	out.resize(IDs.TILE_COUNT)
	for id in range(IDs.TILE_COUNT):
		if want_solid:
			out[id] = 1 if DB.tile_solid(id) else 0
		else:
			out[id] = 1 if DB.tile_light(id) > LIGHT_MIN else 0
	return out


func _noise(type: int, freq: float, octaves: int, s: int) -> FastNoiseLite:
	var n: FastNoiseLite = FastNoiseLite.new()
	n.noise_type = type
	n.seed = s
	n.frequency = freq
	n.fractal_octaves = octaves
	n.fractal_lacunarity = 2.0
	n.fractal_gain = 0.5
	return n


# ------------------------------------------------------------ ДЕРЕВЬЯ

## Ставит дерево: высокий узкий ствол и круглая крона.
##
## Форма: ствол в одну клетку шириной и высотой 5–8 брёвен, сверху крона из
## листвы шириной 3 или 5 клеток. Ствол узкий — мимо дерева можно пройти;
## крона начинается высоко — под ней тоже можно пройти.
##
## Листва нависает над землёй: для дерева это нормально. Связана она всегда:
## каждый лист стоит на бревне, на другом листе или рядом с ними, а по цепочке —
## со стволом, стоящим на земле (см. _fix_floating_trees и floating_tree_cells).
##
## ADR-003 V2: это «Свечник» — ствол рисуется стеблем, каждый ряд кроны — шляпкой
## с просветом (DB._flora_tile), стебель в просветах — декор-слой. Расстановка
## клеток и расход ГСЧ не меняются: мир того же сида не сдвигается.
## Песчаные карманы под травой у лагеря: SAND_POCKETS линз песка 5–8 × 3–4 клетки на
## глубине 4–14, в 24–110 колонках от лагеря по обе стороны. Только вместо камня и
## земли — руда, пещеры и вода не трогаются.
const SAND_SALT: int = 0x53414E44   # «SAND»
const SAND_POCKETS: int = 6


func _place_sand_pockets() -> void:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = int(world_seed) ^ SAND_SALT
	for k in SAND_POCKETS:
		var side: int = 1 if k % 2 == 0 else -1
		var cx: int = W / 2 + side * r.randi_range(24, 110)
		var top: int = surface[clampi(cx, 0, W - 1)]
		var cy: int = top + r.randi_range(4, 14)
		var hw: int = r.randi_range(3, 4)
		var hh: int = r.randi_range(1, 2)
		for y in range(cy - hh, cy + hh + 1):
			for x in range(cx - hw, cx + hw + 1):
				if x < 1 or x >= W - 1 or y >= H - 3:
					continue
				var fx: float = float(x - cx) / float(hw)
				var fy: float = float(y - cy) / float(hh + 0.5)
				if fx * fx + fy * fy > 1.0 or y <= surface[x] + 2:
					continue
				var idx: int = y * W + x
				# Песчаник — только в Костяном краю (Biomes.GEN sandstone): там песок и лежит в нём.
				if tiles[idx] == IDs.T.STONE or tiles[idx] == IDs.T.DIRT or tiles[idx] == IDs.T.SANDSTONE:
					tiles[idx] = IDs.T.SAND


## Песок у лагеря (#1615). Карманы шага 8 ставятся раньше деревни и города, и Мурград с
## выравниванием улиц срезают их на своей стороне. В Городе застроены обе стороны лагеря: на
## сиде 2024 в 200 колонках от лагеря осталось 43 клетки песка, а стекольные задания трёх
## жителей и поручение ратуши просят 64. Песка в SAND_NEAR_COLS колонках от лагеря меньше
## SAND_NEAR_MIN — досыпаем такие же линзы (своё ГСЧ) в 24–150 колонках от лагеря, мимо
## Мурграда, фундаментов, руин и терминалов, только вместо камня, земли и песчаника. Где песка хватает,
## ГСЧ не тратится и мир того же сида прежний. Свой мир сервера — как задумал автор файла.
const SAND_NEAR_MIN: int = 64
const SAND_NEAR_COLS: int = 200
const SAND_TOPUP_SALT: int = 0x544F5055   # «TOPU»
const SAND_TOPUP_TRIES: int = 80
## Песок под рукой (#1615): в SAND_CLOSE_COLS колонках от лагеря — не меньше SAND_CLOSE_MIN
## клеток, на первое стекольное задание жителя (десять стёкол). 64 клетки в 200 колонках могут
## лечь у края: на сиде 1001 деревня Костяного края съела три западных кармана, восточные
## остались в 84–105 колонках, и ближе 80 колонок песка не было вовсе (ревизия экономики,
## «Песок для стекла»: до 20-й клетки — 268 колонок при цели 120). Окно — то же, что «руда у
## лагеря» в ревизии (tools/economy_dump.gd: ±80 колонок). Не хватает — досыпаем линзы в 24–75
## колонках, своим ГСЧ; где хватает, мир того же сида прежний.
const SAND_CLOSE_MIN: int = 20
const SAND_CLOSE_COLS: int = 80
const SAND_CLOSE_SALT: int = 0x434C4F53   # «CLOS»
## Клетки песка, которые досыпал _top_up_sand в этом мире (сценарий sand_near_camp).
var sand_added: Array[Vector2i] = []


## Клеток песка в cols колонках от лагеря (вся глубина): по умолчанию — SAND_NEAR_COLS.
func sand_near_camp(cols: int = SAND_NEAR_COLS) -> int:
	var cx: int = W / 2
	var n: int = 0
	for x in range(maxi(0, cx - cols), mini(W, cx + cols)):
		for y in H:
			if tiles[y * W + x] == IDs.T.SAND:
				n += 1
	return n


func _top_up_sand() -> void:
	sand_added.clear()
	if WorldPack.active():
		return
	var have: int = sand_near_camp()
	if have < SAND_NEAR_MIN:
		_sand_lenses(SAND_TOPUP_SALT, SAND_NEAR_COLS, have, SAND_NEAR_MIN, 150)
	var close: int = sand_near_camp(SAND_CLOSE_COLS)
	if close < SAND_CLOSE_MIN:
		_sand_lenses(SAND_CLOSE_SALT, SAND_CLOSE_COLS, close, SAND_CLOSE_MIN, SAND_CLOSE_COLS - 5)


## Досыпать линзы песка в 24–reach колонках от лагеря (своё ГСЧ salt), пока в cols колонках
## не наберётся need клеток (have — сколько уже есть). Песком становятся камень, земля и
## песчаник — как в карманах шага 5b; что легло, пишется в sand_added.
func _sand_lenses(salt: int, cols: int, have: int, need: int, reach: int) -> void:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = int(world_seed) ^ salt
	var cx: int = W / 2
	for attempt in SAND_TOPUP_TRIES:
		if have >= need:
			break
		var side: int = 1 if r.randf() < 0.5 else -1
		var px: int = cx + side * r.randi_range(24, reach)
		var dy: int = r.randi_range(4, 14)
		var hw: int = r.randi_range(3, 4)
		var hh: int = r.randi_range(1, 2)
		if px - hw < 1 or px + hw >= W - 1:
			continue
		var py: int = surface[px] + dy
		if not _sand_spot_free(px, py, hw, hh):
			continue
		for y in range(py - hh, py + hh + 1):
			for x in range(px - hw, px + hw + 1):
				var fx: float = float(x - px) / float(hw)
				var fy: float = float(y - py) / float(hh + 0.5)
				if fx * fx + fy * fy > 1.0 or y <= surface[x] + 2 or y >= H - 3:
					continue
				var t: int = get_tile(x, y)
				if t == IDs.T.STONE or t == IDs.T.DIRT or t == IDs.T.SANDSTONE:
					set_tile_raw(x, y, IDs.T.SAND)
					sand_added.append(Vector2i(x, y))
					if absi(x - cx) < cols:
						have += 1


## Линза песка (px, py, полуширина hw, полувысота hh) никому не мешает: не у лагеря, не под
## Мурградом, не рядом с фундаментом, руиной, терминалом и скелетом мурозавра.
func _sand_spot_free(px: int, py: int, hw: int, hh: int) -> bool:
	if absi(px - W / 2) < 20 + hw:
		return false
	if village_cell.x >= 0 and px + hw > village_cell.x - VILLAGE_HALF - 3 and px - hw < village_cell.x + VILLAGE_HALF + 4:
		return false
	var box: Rect2i = Rect2i(px - hw - 2, py - hh - 2, 2 * hw + 5, 2 * hh + 5)
	for pr in protected_rects:
		if box.intersects(pr):
			return false
	if murosaur_rect.size != Vector2i.ZERO and box.grow(4).intersects(murosaur_rect):
		return false
	for rc in ruin_caches:
		if absi(int(rc.get("cx", -9999)) - px) < int(rc.get("half", 6)) + hw + 4:
			return false
	for t in terminals:
		if box.grow(4).has_point(t):
			return false
	return true


## Обсидиан Адского края (#1286): порода, которой касается лава (сбоку, сверху или снизу), с долей
## share застыла чёрной коркой — берега и дно лавовых морей, стенки лавовых озёр в глубине.
## Какая клетка застыла — решает хэш клетки и сида, а не ГСЧ: остальной мир не сдвигается и
## порядок обхода не важен. Ещё OBSIDIAN_FLOWS застывших потоков (_place_obsidian_flows) — полос
## чёрного стекла по земле и чуть под ней: за обсидианом для Бабушки не надо лезть к самой лаве.
const OBSIDIAN_SALT: int = 0x4F425349   # «OBSI»
const OBSIDIAN_FLOWS: int = 10
## Потоки — в стольких столбцах от лагеря (от и до); первые два — не дальше OBSIDIAN_NEAR.
const OBSIDIAN_FROM: int = 26
const OBSIDIAN_NEAR: int = 90
const OBSIDIAN_TO: int = 220


func _place_obsidian(share: float) -> void:
	var cut: int = int(round(clampf(share, 0.0, 1.0) * 1000.0))
	var marks: Dictionary = {}
	for y in range(1, H - 4):
		for x in range(1, W - 1):
			if tiles[y * W + x] != IDs.T.LAVA:
				continue
			for d in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
				var c: Vector2i = Vector2i(x + d.x, y + d.y)
				if marks.has(c):
					continue
				var t: int = tiles[c.y * W + c.x]
				if t != IDs.T.STONE and t != IDs.T.DIRT and t != IDs.T.GRASS and t != IDs.T.SAND:
					continue
				marks[c] = true
				if posmod(hash(Vector3i(c.x, c.y, int(world_seed) ^ OBSIDIAN_SALT)), 1000) < cut:
					tiles[c.y * W + c.x] = IDs.T.OBSIDIAN


## Застывшие потоки лавы: полоса 6–12 столбцов вдоль земли, в 1–2 клетки толщиной, от самой травы
## (видно сверху) до трёх клеток под ней. Только вместо земли, травы и камня; мимо площадки лагеря
## и деревни. Первые два — в OBSIDIAN_FROM–OBSIDIAN_NEAR столбцах от лагеря. Своё ГСЧ.
func _place_obsidian_flows() -> void:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = int(world_seed) ^ OBSIDIAN_SALT
	var placed: int = 0
	var tries: int = 0
	while placed < OBSIDIAN_FLOWS and tries < OBSIDIAN_FLOWS * 8:
		tries += 1
		var side: int = 1 if r.randi() % 2 == 0 else -1
		var dist: int = r.randi_range(OBSIDIAN_FROM, OBSIDIAN_NEAR if placed < 2 else OBSIDIAN_TO)
		var length: int = r.randi_range(6, 12)
		var dy: int = r.randi_range(0, 3)
		var thick: int = r.randi_range(1, 2)
		var x0: int = W / 2 + side * dist
		var lo: int = mini(x0, x0 + side * (length - 1))
		var hi: int = maxi(x0, x0 + side * (length - 1))
		if lo < 2 or hi >= W - 2:
			continue
		if village_cell.x >= 0 and hi > village_cell.x - VILLAGE_HALF - 4 and lo < village_cell.x + VILLAGE_HALF + 4:
			continue
		for x in range(lo, hi + 1):
			for j in thick:
				var y: int = surface[x] + dy + j
				if y >= H - 4:
					continue
				var t: int = tiles[y * W + x]
				if t == IDs.T.GRASS or t == IDs.T.DIRT or t == IDs.T.STONE:
					tiles[y * W + x] = IDs.T.OBSIDIAN
		placed += 1


## Друзы кристаллов на вершинах Гор (#1297, хотелка детей «добыть кристаллы на вершине»): на n
## самых высоких вершинах (столбец не ниже соседей в ±PEAK_SPAN, вершины не ближе PEAK_GAP друг к
## другу) — кристаллы глитча в макушке скалы и шпилем над ней: видно издалека, ночью светятся.
## Мимо лагеря и деревни. Вершины — по готовой земле, без ГСЧ: мир не сдвигается.
const PEAK_SPAN: int = 8
const PEAK_GAP: int = 30
## Горы: сколько верхних рядов рельефа — голая скала, даже если рельеф ниже линии вершин
## (Biomes.GEN peaks).
const PEAKS_BARE: int = 6
## Вершины с друзами (клетка макушки скалы) — у них живут козы-котики.
var peak_cells: Array[Vector2i] = []


func _place_peak_crystals(n: int) -> void:
	peak_cells.clear()
	if n <= 0 or WorldPack.active():
		return
	var cands: Array = []
	for x in range(PEAK_SPAN + 4, W - PEAK_SPAN - 4):
		if absi(x - W / 2) < 30:
			continue
		if village_cell.x >= 0 and absi(x - village_cell.x) < VILLAGE_HALF + 8:
			continue
		var s: int = surface[x]
		var top: bool = true
		for k in range(x - PEAK_SPAN, x + PEAK_SPAN + 1):
			if surface[k] < s:
				top = false
				break
		if top and DB.tile_solid(get_tile(x, s)):
			cands.append(x)
	cands.sort_custom(func(a: int, b: int) -> bool:
		return surface[a] < surface[b] or (surface[a] == surface[b] and a < b))
	for x in cands:
		if peak_cells.size() >= n:
			break
		var far: bool = true
		for p in peak_cells:
			far = far and absi(p.x - x) >= PEAK_GAP
		if not far:
			continue
		var s: int = surface[x]
		peak_cells.append(Vector2i(x, s))
		# Макушка скалы — друза кристаллов в два ряда, над ней — шпиль в клетку.
		var side: int = 1 if posmod(x, 2) == 0 else -1
		for c in [Vector2i(x, s), Vector2i(x - 1, s), Vector2i(x + 1, s), Vector2i(x, s + 1), Vector2i(x + side, s + 1)]:
			if _well_rock(get_tile(c.x, c.y)):
				set_tile_raw(c.x, c.y, IDs.T.CRYSTAL_ORE)
		# Шпиль — и на месте кочки мха: кочка твёрдая и лежит на клетку выше surface, а без шпиля
		# вершину с друзой не видно издалека (сид 4096: у одной из четырёх вершин шпиля не было).
		var above: int = get_tile(x, s - 1)
		if above == IDs.T.AIR or above == IDs.T.MOSS:
			set_tile_raw(x, s - 1, IDs.T.CRYSTAL_ORE)


## Козы-котики-альпинисты у вершин Гор (#1297): по одной-две у каждой вершины с друзой. Узел
## живности (MountainGoats) — у каждого игрока свой, как рыбки озёр.
var mountain_goats: MountainGoats = null


func _place_goats(n: int) -> void:
	if is_instance_valid(mountain_goats):
		mountain_goats.queue_free()
	mountain_goats = null
	if n <= 0 or peak_cells.is_empty():
		return
	var goats: MountainGoats = MountainGoats.new()
	add_world_node(goats)
	mountain_goats = goats
	goats.populate(n, int(world_seed))


## Окаменелые кости Костяного края (#1263, docs/bones.md): FOSSIL_COUNT × k костей — косточки
## вдоль и наискось, с шишками на концах, и рёбра дугой — в песчанике, камне и глине от трёх
## клеток под травой и глубже (FOSSIL_DEPTH). Мелкие видны в обрывах уступов, глубокие — в
## пещерах. Лагерь не трогаем. Свой ГСЧ — остальной мир не сдвигается.
const FOSSIL_SALT: int = 0x464F5353   # «FOSS»
const FOSSIL_COUNT: int = 70
const FOSSIL_DEPTH: Vector2i = Vector2i(2, 34)
## Доля уступов, из стенки которых торчит кость.
const FOSSIL_CLIFF: float = 0.5


func _place_fossils(k: float) -> void:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = int(world_seed) ^ FOSSIL_SALT
	var want: int = int(round(float(FOSSIL_COUNT) * k))
	for n in want:
		var x: int = r.randi_range(8, W - 14)
		if absi(x - W / 2) <= 18:
			continue
		var y: int = surface[x] + r.randi_range(FOSSIL_DEPTH.x, FOSSIL_DEPTH.y)
		var cells: Array = []
		if r.randf() < 0.65:
			# Косточка: стержень 3–5 клеток вдоль или наискось, на концах — шишки.
			var len_b: int = r.randi_range(3, 5)
			var dy: int = r.randi_range(-1, 1)
			for s in len_b:
				cells.append(Vector2i(x + s, y + (s * dy) / 2))
			cells.append(Vector2i(x, y - 1))
			cells.append(Vector2i(x + len_b - 1, y + ((len_b - 1) * dy) / 2 + 1))
		else:
			# Рёбра: три дуги рядом — от позвоночника вниз.
			for rib in 3:
				var rx: int = x + rib * 2
				cells.append(Vector2i(rx, y))
				cells.append(Vector2i(rx + 1, y + 1))
				cells.append(Vector2i(rx + 1, y + 2))
			for s in 6:
				cells.append(Vector2i(x + s, y - 1))
		_fossil_cells(cells)
	# Кости в обрывах уступов: у каждого второго уступа кость торчит прямо из стенки — видно с
	# тропы, копать не надо искать.
	for x in range(8, W - 9):
		if absi(x - W / 2) <= 18:
			continue
		var d: int = surface[x + 1] - surface[x]
		if absi(d) < 3 or r.randf() > FOSSIL_CLIFF * k:
			continue
		# Стенка — у верхнего столбца: справа ниже — стенка в x, слева ниже — в x + 1.
		var wall_x: int = x if d > 0 else x + 1
		var into: int = -1 if d > 0 else 1
		var wy: int = surface[wall_x] + r.randi_range(1, 2)
		_fossil_cells([Vector2i(wall_x, wy), Vector2i(wall_x + into, wy), Vector2i(wall_x + 2 * into, wy),
				Vector2i(wall_x + 2 * into, wy - 1)])


## Вулкан Адского края (null — в этом мире его нет).
var volcano: Volcano = null


## Табличка «Вулкан →» у площадки лагеря: гора за краем экрана, а с неё начинается край.
func _place_volcano_sign() -> void:
	if volcano == null:
		return
	var dir: int = 1 if volcano.cx > W / 2 else -1
	# Со стороны деревни первая табличка «Мурград →» стоит в 24 столбцах: встаём поодаль.
	var beside: bool = village_cell.x >= 0 and (village_cell.x > W / 2) == (dir > 0)
	var x: int = W / 2 + dir * (32 if beside else 21)
	var before: int = village_signs.size()
	_village_sign_at(x, Tr.s("Вулкан →") if dir > 0 else Tr.s("← Вулкан"),
			Tr.s("Впереди вулкан! Гора гудит — жди извержения: падают горячие камни, а в них обсидиан и сера"))
	if village_signs.size() > before:
		volcano.sign_node = village_signs[-1] as Node2D


## Скелет мурозавра (#1263, этап 2, docs/bones.md): пещера под уступами Костяного края, в ней —
## скелет древнего кота-великана (Murosaur), над ней из земли торчат его рёбра-примета. От рёбер
## вниз до потолка пещеры — цепочка окаменелых позвонков: копай вдоль костей. У стен — два
## старых фонаря раскопщиков. Пол пещеры не копается (protected_rects): скелет не повиснет в
## воздухе, и Большой червь его не подроет. Пещера — подальше от лагеря, деревни, руин, озёр и
## вентиляций, без воды и лавы рядом. Своё ГСЧ — остальной мир не сдвигается. В своём мире
## сервера (WorldPack) мурозавра нет: там свои постройки.
const MURO_SALT: int = 0x4D55524F   # «MURO»
const MURO_W: int = 28
const MURO_H: int = 9
## Потолок пещеры — на столько клеток ниже самой низкой земли над ней (от и до).
const MURO_DEPTH: Vector2i = Vector2i(7, 11)
## От лагеря до середины пещеры, колонок (от и до).
const MURO_FROM: int = 64
const MURO_TO: int = 250
## Пещера мурозавра в клетках (пусто — в этом мире её нет), рисунки (скелет, рёбра) и где на
## земле стоят рёбра-примета (px мира; Vector2.INF — нигде).
var murosaur_rect: Rect2i = Rect2i()
var murosaur_nodes: Array = []
var murosaur_mark_at: Vector2 = Vector2.INF


func _place_murosaur() -> void:
	for n in murosaur_nodes:
		if is_instance_valid(n):
			(n as Node).queue_free()
	murosaur_nodes.clear()
	murosaur_rect = Rect2i()
	murosaur_mark_at = Vector2.INF
	if not bool(Biomes.gen(biome, "murosaur", false)) or WorldPack.active():
		return
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = int(world_seed) ^ MURO_SALT
	for attempt in 80:
		var side: int = 1 if r.randi() % 2 == 0 else -1
		var cx: int = W / 2 + side * r.randi_range(MURO_FROM, MURO_TO)
		var ceil_dy: int = r.randi_range(MURO_DEPTH.x, MURO_DEPTH.y)
		var x0: int = cx - MURO_W / 2
		var x1: int = x0 + MURO_W - 1
		if x0 < 10 or x1 > W - 11:
			continue
		if village_cell.x >= 0 and absi(cx - village_cell.x) < VILLAGE_HALF + MURO_W / 2 + 12:
			continue
		var low: int = 0   # самая низкая земля над пещерой (наибольший y)
		for x in range(x0 - 2, x1 + 3):
			low = maxi(low, surface[x])
		var ceil_y: int = low + ceil_dy
		var floor_y: int = ceil_y + MURO_H - 1
		if floor_y > H - 14:
			continue
		if not _murosaur_spot_free(x0, x1, ceil_y, floor_y):
			continue
		_carve_murosaur(x0, cx, ceil_y, floor_y)
		return


## Свободно ли место под пещеру: ни руин, ни озёр, ни вентиляций, ни воды и лавы рядом.
func _murosaur_spot_free(x0: int, x1: int, ceil_y: int, floor_y: int) -> bool:
	var cx: int = (x0 + x1) / 2
	# Руина — комната в несколько рядов над полом: мешает, только если стоит рядом и на той же
	# глубине (глубокие руины лежат под пещерой, мелкие — над ней).
	for rc in ruin_caches:
		var near: bool = absi(int(rc.get("cx", -9999)) - cx) < int(rc.get("half", 6)) + MURO_W / 2 + 6
		var ruin_floor: int = int(rc.get("floor", -9999))
		if near and ruin_floor > ceil_y - 12 and ruin_floor - 8 < floor_y + 6:
			return false
	for l in lakes:
		if x1 + 8 > int(l[0]) and x0 - 8 < int(l[0]) + int(l[1]):
			return false
	for v in vents:
		if v.x > x0 - 6 and v.x < x1 + 6 and v.y > ceil_y - 8 and v.y < floor_y + 8:
			return false
	for x in range(x0 - 3, x1 + 4):
		for y in range(ceil_y - 3, floor_y + 4):
			var t: int = get_tile(x, y)
			if t == IDs.T.WATER or t == IDs.T.LAVA:
				return false
	return true


func _carve_murosaur(x0: int, cx: int, ceil_y: int, floor_y: int) -> void:
	murosaur_rect = Rect2i(x0, ceil_y, MURO_W, MURO_H)
	# Свод пещеры к краям ниже, пол ровный; под полом — песчаник.
	for i in MURO_W:
		var x: int = x0 + i
		for y in range(_murosaur_top(x0, x, floor_y), floor_y + 1):
			set_tile_raw(x, y, IDs.T.AIR)
		for y in range(floor_y + 1, floor_y + 3):
			if not DB.tile_solid(get_tile(x, y)):
				set_tile_raw(x, y, IDs.T.SANDSTONE)
	protected_rects.append(Rect2i(x0, floor_y + 1, MURO_W, 2))
	# Старые фонари раскопщиков у стен.
	set_tile_raw(x0 + 1, floor_y, IDs.T.LIGHT_CRYSTAL)
	set_tile_raw(x0 + MURO_W - 2, floor_y, IDs.T.LIGHT_CRYSTAL)
	# Рёбра-примета — над пещерой, где земля ровнее всего (уступы по три клетки: на ступеньке
	# рёбра ушли бы в землю по макушку); стоят на самой низкой земле под ними.
	var mx: int = murosaur_mark_x(x0)
	var ground: int = 0
	for x in range(mx - 4, mx + 5):
		ground = maxi(ground, surface[x])
	# Позвонки от рёбер до свода — столбиком: копай вдоль костей, придёшь в пещеру.
	for y in range(surface[mx] + 2, _murosaur_top(x0, mx, floor_y)):
		var t: int = get_tile(mx, y)
		if _well_rock(t) and t != IDs.T.GRASS and t != IDs.T.MOSS:
			set_tile_raw(mx, y, IDs.T.FOSSIL)
	var bones: Murosaur = Murosaur.create(Vector2(float(cx * TILE), float((floor_y + 1) * TILE)), Murosaur.Part.SKELETON)
	var mark: Murosaur = Murosaur.create(Vector2(float(mx * TILE), float(ground * TILE)), Murosaur.Part.MARK)
	add_world_node(bones)
	add_world_node(mark)
	murosaur_nodes = [bones, mark]
	murosaur_mark_at = mark.position


## Столбец рёбер-приметы над пещерой, что начинается в x0: где земля ровнее всего (меньше всего
## разница высот в ±4 столбцах), из равных — ближе к середине.
func murosaur_mark_x(x0: int) -> int:
	var cx: int = x0 + MURO_W / 2
	var best: int = cx
	var best_cost: int = 1 << 30
	for x in range(x0 + 5, x0 + MURO_W - 5):
		var lo: int = H
		var hi: int = 0
		for k in range(x - 4, x + 5):
			lo = mini(lo, surface[k])
			hi = maxi(hi, surface[k])
		var cost: int = (hi - lo) * 100 + absi(x - cx)
		if cost < best_cost:
			best_cost = cost
			best = x
	return best


## Верхний ряд воздуха пещеры над столбцом x (свод к краям ниже).
func _murosaur_top(x0: int, x: int, floor_y: int) -> int:
	var t: float = (float(x - x0) + 0.5) / float(MURO_W)
	return floor_y - clampi(int(round(float(MURO_H) * (0.7 + 0.3 * sin(PI * t)))), 3, MURO_H) + 1


## Середина пола пещеры мурозавра в px мира (Vector2.INF — пещеры нет): куда смотрит кадр и
## откуда летит салют находки.
func murosaur_spot() -> Vector2:
	if murosaur_rect.size.x <= 0:
		return Vector2.INF
	return Vector2(float((murosaur_rect.position.x + MURO_W / 2) * TILE), float(murosaur_rect.end.y * TILE))


## Окаменелость в клетках cells — только в песчанике, камне и глине (пещеры и руда не трогаются).
func _fossil_cells(cells: Array) -> void:
	for c in cells:
		if not in_bounds(c.x, c.y) or c.y >= H - 4:
			continue
		var idx: int = c.y * W + c.x
		var t: int = tiles[idx]
		if t == IDs.T.SANDSTONE or t == IDs.T.STONE or t == IDs.T.DIRT:
			tiles[idx] = IDs.T.FOSSIL


## Глиняные пласты на глубине (#418): мягкая «червивая» глина, по которой ползает
## Большой червь. Раньше мягкая порода лежала только в 3 клетках под травой, а червь
## появляется глубже WORM_DEPTH: шахта героя шла сквозь сплошной камень, и червь,
## появившись в замкнутой пещерке, до героя не добирался (замер: 0 из 22 шахт на лугу).
## Теперь CLAY_DEPTHS — извилистые пласты толщиной 2–3 клетки, идут вдоль рельефа на
## своей глубине под поверхностью, с разрывами. Любая шахта глубже WORM_DEPTH уже
## пересекла пласт — червь приползает по нему. Только вместо камня: руда, пещеры, вода
## и песок не трогаются. Свой шум и ГСЧ — остальной мир не сдвигается. Каменному червю
## (Горы — грызёт камень) пласты не нужны.
const CLAY_SALT: int = 0x434C4159   # «CLAY»
## Средняя глубина пластов под поверхностью, клеток (первый — чуть выше WORM_DEPTH).
const CLAY_DEPTHS: Array[int] = [23, 35, 48, 62]
## Порог шума разрыва пласта: выше — разрыв (около пятой части длины).
const CLAY_GAP: float = 0.42


func _place_worm_clay() -> void:
	if (BiomeStyle.worm(biome).get("digs", []) as Array).has(IDs.T.STONE):
		return
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = int(world_seed) ^ CLAY_SALT
	var n_gap: FastNoiseLite = _noise(FastNoiseLite.TYPE_SIMPLEX, 0.05, 2, int(world_seed) ^ CLAY_SALT)
	for k in CLAY_DEPTHS.size():
		var base: float = float(CLAY_DEPTHS[k]) + r.randf_range(-1.5, 1.5)
		var freq: float = r.randf_range(0.035, 0.06)
		var phase: float = r.randf_range(0.0, TAU)
		var amp: float = r.randf_range(2.0, 3.5)
		for x in range(1, W - 1):
			if n_gap.get_noise_2d(float(x), float(k) * 97.0) > CLAY_GAP:
				continue
			var wave: float = sin(float(x) * freq + phase)
			var mid: int = surface[x] + int(round(base + wave * amp))
			var thick: int = 3 if sin(float(x) * freq * 2.7 + phase * 1.3) > 0.2 else 2
			for y in range(mid, mid + thick):
				if y >= H - 5:
					break
				var idx: int = y * W + x
				if tiles[idx] == IDs.T.STONE:
					tiles[idx] = IDs.T.DIRT


## Места бывших свечников: столбцы, где дерево выросло бы (те же проверки и тот же
## расход ГСЧ, что у _place_tree). Там _place_plants сажает новые деревья.
var tree_spots: Array[int] = []


func _tree_spot(x: int, ground: int, rng: RandomNumberGenerator) -> void:
	if not DB.tile_solid(get_tile(x, ground)) or get_tile(x, ground - 1) != IDs.T.AIR:
		return
	var crown_w: int = rng.randi_range(1, 2)
	for c in range(x - crown_w, x + crown_w + 1):
		if c < 1 or c >= W - 1:
			return
		if absi(surface[c] - ground) > 1:
			return
	rng.randi_range(5, 8)   # высота ствола — как у _place_tree
	tree_spots.append(x)


## Клетки, которые висят в воздухе: стволы без грунта под ними и листва, не
## связанная с землёй. Пусто — значит всё дерево держится на земле.
##
## Связность, а не «под каждой клеткой что-то твёрдое»: ствол TREE не твёрдый
## (сквозь него проходят), и клетка ствола опирается на клетку ствола ниже,
## а не на землю напрямую.
func floating_tree_cells() -> Array:
	var bad: Array = []
	var attached: Dictionary = {}
	var roots: Array[Vector2i] = []
	# Деревья растут над поверхностью: глубже смотреть незачем.
	var max_top: int = 0
	for x in range(W):
		max_top = maxi(max_top, surface[x])
	var limit: int = mini(max_top + 14, H - 1)
	for x in range(W):
		for y in range(limit):
			if get_tile(x, y) != IDs.T.TREE:
				continue
			if not DB.tile_solid(get_tile(x, y + 1)):
				continue # ствол не стоит на грунте — это не корень
			attached[Vector2i(x, y)] = true
			roots.append(Vector2i(x, y))
	# Обход в ширину: от стволов по стволам и листве.
	var queue: Array[Vector2i] = roots.duplicate()
	while not queue.is_empty():
		var c: Vector2i = queue.pop_back()
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if attached.has(n):
				continue
			var t: int = get_tile(n.x, n.y)
			if t != IDs.T.TREE and t != IDs.T.LEAVES:
				continue
			attached[n] = true
			queue.append(n)
	# Всё, что осталось непривязанным, — висящие стволы и листва.
	for x in range(W):
		for y in range(limit):
			var t: int = get_tile(x, y)
			if t != IDs.T.TREE and t != IDs.T.LEAVES:
				continue
			if not attached.has(Vector2i(x, y)):
				bad.append(Vector2i(x, y))
	return bad


## Страховка после расстановки построек: убирает стволы и листву, не связанные
## с землёй. Крона, нависающая над землёй, остаётся на месте.
func _fix_floating_trees() -> void:
	for c in floating_tree_cells():
		set_tile_raw(c.x, c.y, IDs.T.AIR)


## Убирает то, что повисло после того, как игрок сломал часть дерева.
##
## Считает связность в окрестности скола: ствол и крона, которые больше не
## связаны с землёй, исчезают. Смотрим только рядом с местом раскола —
## перебирать весь мир на каждый скол слишком дорого.
## Возвращает, что упало: [[клетка, тайл], …] — герой роняет из стеблей брёвна
## (отзыв ребёнка: «срубил низ — дерево пропало, а брёвна не дало»).
func fix_floating_near(cell: Vector2i) -> Array:
	var x0: int = maxi(cell.x - 10, 0)
	var x1: int = mini(cell.x + 10, W - 1)
	var y0: int = maxi(cell.y - 18, 0)
	var y1: int = mini(cell.y + 2, H - 1)
	var attached: Dictionary = {}
	var fallen: Array = []
	var roots: Array[Vector2i] = []
	for x in range(x0, x1 + 1):
		for y in range(y0, y1 + 1):
			var t: int = get_tile(x, y)
			if t != IDs.T.TREE and t != IDs.T.LEAVES:
				continue
			if DB.tile_solid(get_tile(x, y + 1)):
				attached[Vector2i(x, y)] = true
				roots.append(Vector2i(x, y))
	var queue: Array[Vector2i] = roots.duplicate()
	while not queue.is_empty():
		var c: Vector2i = queue.pop_back()
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if n.x < x0 or n.x > x1 or n.y < y0 or n.y > y1:
				continue
			if attached.has(n):
				continue
			var t: int = get_tile(n.x, n.y)
			if t != IDs.T.TREE and t != IDs.T.LEAVES:
				continue
			attached[n] = true
			queue.append(n)
	for x in range(x0, x1 + 1):
		for y in range(y0, y1 + 1):
			var t: int = get_tile(x, y)
			if t != IDs.T.TREE and t != IDs.T.LEAVES:
				continue
			if not attached.has(Vector2i(x, y)):
				fallen.append([Vector2i(x, y), t])
				set_tile(x, y, IDs.T.AIR)
	return fallen


func _flatten(cx: int, half: int, floor_y: int = -1) -> void:
	## Расчищает площадку под базу: ровный грунт и открытое небо над ней.
	## floor_y >= 0 — пол на этой высоте (долина в горах), иначе — по самой высокой клетке.
	var base: int = H
	for x in range(cx - half, cx + half + 1):
		if x < 0 or x >= W:
			continue
		base = mini(base, surface[x])
	if floor_y >= 0:
		base = floor_y
	for x in range(cx - half, cx + half + 1):
		if x < 0 or x >= W:
			continue
		var old: int = surface[x]
		surface[x] = base
		for y in range(0, base):
			set_tile_raw(x, y, IDs.T.AIR)
		var fill_to: int = base + 16 if floor_y < 0 else maxi(base + 16, old + 1)
		for y in range(base, mini(H, fill_to)):
			if y == base:
				set_tile_raw(x, y, IDs.T.GRASS)
			elif y <= base + 3:
				set_tile_raw(x, y, IDs.T.DIRT)
			else:
				set_tile_raw(x, y, IDs.T.STONE)


## Погребённые руины. Комната вырезается в породе: пол, стены, потолок, воздух
## внутри. Глубина — свой ГСЧ от сида и номера руины (поток мира не сдвигается).
## Первые две — мелко (не шахта на 40 клеток), остальные глубже и не на одной
## горизонтали. Ход — в соседнюю пещеру или короткий карман от вертикальной
## трещины, не лестница от травы.
const RUIN_ROOM_H: int = 5             # воздух внутри: герой (22 px) встаёт, над ним ещё клетка
const RUIN_SHALLOW: int = 2            # сколько руин оставить в мелкой пещере
const RUIN_MIN_COVER: int = 9          # пол руины ниже самой низкой травы над ней: терминал в 8, порода над потолком ≥ 3
const RUIN_DEPTH_SALT: int = 0x42555259  # «BURY»


func _place_ruin(cx: int, rng: RandomNumberGenerator, index: int = 0) -> void:
	var half: int = rng.randi_range(3, 6)
	# ГСЧ мира зовётся столько же раз, сколько на поверхностной руине: высота
	# каждой стены и четыре кучи хлама. Иначе остальной мир съедет.
	for x in range(cx - half, cx + half + 1):
		rng.randi_range(1, 3)
	var scrap_dx: Array[int] = []
	for i in 4:
		scrap_dx.append(rng.randi_range(-half, half))
	var spot: Dictionary = _ruin_bury_spot(cx, half, index)
	var base: int = int(spot["floor"])
	var door: int = int(spot["door"])
	_carve_ruin_room(cx, half, base)
	_link_ruin(cx, half, base, door, int(spot["link_x"]), int(spot["link_y"]))
	_plug_ruin_pits(cx, half, base)
	# Нижний ряд (base - 1): терминал у правого края, лампа в центре, окна.
	# Их колонки стены обходят: раньше стены заполняли весь ряд, и окна, лампа
	# и терминал руины не ставились ни на одном сиде (#29).
	var tx: int = mini(cx + half - 1, W - 2)
	var low: Dictionary = {tx: IDs.T.TERMINAL}
	if not low.has(cx):
		low[cx] = IDs.T.LIGHT_CRYSTAL
	for i in 3:
		var wx: int = cx - half + 1 + i * 2
		if wx > cx - half and wx < cx + half and not low.has(wx):
			low[wx] = IDs.T.GLASS
	for x in low.keys():
		set_tile_raw(int(x), base - 1, int(low[x]))
	# Терминал (задание, глава журнала руины) ставится всегда; над ним — проход.
	set_tile_raw(tx, base - 1, IDs.T.TERMINAL)
	for y in range(base - 3, base - 1):
		if DB.tile_solid(get_tile(tx, y)):
			set_tile_raw(tx, y, IDs.T.AIR)
	terminals.append(Vector2i(tx, base - 1))
	terminal_chapters[Vector2i(tx, base - 1)] = Lore.BASE_TERMINALS + ruin_caches.size()
	# Хлам — на полу комнаты, не в породе. Смещения — из ГСЧ мира (см. выше).
	for i in 4:
		var sx: int = clampi(cx + scrap_dx[i], cx - half + 1, cx + half - 1)
		if get_tile(sx, base - 1) == IDs.T.AIR and get_tile(sx, base - 1) != IDs.T.TERMINAL:
			set_tile_raw(sx, base - 1, IDs.T.SCRAP_ORE)
	# Тайник и табличка (ADR-001 § 4.9, #35) — внутри комнаты.
	_place_ruin_cache(ruin_caches.size(), cx, base, half)


## Ложбина под небесным Мурградом, какой её выроет _build_village_island: колонки x–y и ряд
## новой травы z; (-1, -1, -1) — острова в этом мире не будет. Считается до руин (#1566): место
## острова — свой ГСЧ по готовому рельефу, а лагерь, руины и вентиляции, что встают между шагом
## руин и деревней, рельеф под островом не меняют (кандидаты — не ближе 57 колонок к лагерю).
var _ruin_hollow: Vector3i = Vector3i(-1, -1, -1)


func _sky_hollow() -> Vector3i:
	if village_skip or _pick_village_mode() != V_SKY:
		return Vector3i(-1, -1, -1)
	var s: Vector2i = _village_sky_site()
	if s.x < 0:
		return Vector3i(-1, -1, -1)
	return Vector3i(s.x - VILLAGE_HALF - 2, s.x + VILLAGE_HALF + 2,
			s.y + VILLAGE_ISLAND_DEPTH + VILLAGE_ISLAND_BELLY + VILLAGE_ISLAND_GAP)


## Станция под колонками xa–xb, которой новая трава в ряду top оставит меньше RUIN_MIN_COVER
## (#1566). Спрашивают те, кто режет землю после руин, — озёра и курорт: такое место они
## пропускают. Раньше чаша озера и площадка курорта проходили по потолку станции.
func _ruin_under(xa: int, xb: int, top: int) -> bool:
	for rc in ruin_caches:
		var rx: int = int(rc.get("cx", -999))
		var half: int = int(rc.get("half", 0))
		if rx + half + 1 >= xa and rx - half - 1 <= xb and int(rc.get("floor", H)) < top + RUIN_MIN_COVER:
			return true
	return false


## Пол и дверь комнаты. floor — ряд стали; door — -1 слева, +1 справа.
## link_x/link_y — воздух естественной полости, куда выходит карман (0 — нет).
func _ruin_bury_spot(cx: int, half: int, index: int) -> Dictionary:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = (world_seed ^ RUIN_DEPTH_SALT) + index * 7919
	var top: int = surface[clampi(cx, 0, W - 1)]
	var shallow: bool = index < RUIN_SHALLOW
	var lo: int = 8 if shallow else 22
	var hi: int = 18 if shallow else 62
	var want: int = top + r.randi_range(lo, hi) + (index % 5) * (2 if shallow else 4)
	# Земля над комнатой не ровная: мерить от самой низкой травы над всей шириной, иначе
	# на склоне терминал оказывался в 5 клетках от травы, над станцией — одна клетка
	# породы (сид 1). Пол — не выше RUIN_MIN_COVER от неё.
	var low_top: int = top
	for x in range(cx - half - 1, cx + half + 2):
		var xx: int = clampi(x, 0, W - 1)
		low_top = maxi(low_top, surface[xx])
		# Небесный Мурград (#1566): под островом ложбина срежет землю до ряда _ruin_hollow.z —
		# крышу меряем от него. Раньше ложбина проходила по комнате: потолок под травой, в
		# комнате земля, а в Горах станция стиралась целиком вместе с терминалом.
		if xx >= _ruin_hollow.x and xx <= _ruin_hollow.y:
			low_top = maxi(low_top, _ruin_hollow.z)
	var floor_y: int = clampi(maxi(want, low_top + RUIN_MIN_COVER), top + 7, H - 8)
	# Не одна горизонталь: соседние руины разводим по глубине.
	if index > 0 and ruin_caches.size() > 0:
		var prev: int = int(ruin_caches[ruin_caches.size() - 1].get("floor", floor_y))
		if absi(floor_y - prev) < 6:
			floor_y = clampi(floor_y + (8 if floor_y <= prev else -8), low_top + RUIN_MIN_COVER, H - 8)
	var door: int = -1 if r.randf() < 0.5 else 1
	var link: Vector2i = _ruin_pick_link(cx, half, floor_y, door)
	# Мелкая руина, чей ход выходит на траву, опускается, пока полость не
	# перестанет быть лестницей с луга. Глубже H-8 не лезем.
	var drop: int = 0
	while link.x >= 0 and _link_would_reach_sky(cx, half, floor_y, door, link) and drop < 6:
		drop += 1
		floor_y = mini(floor_y + 8, H - 8)
		link = _ruin_pick_link(cx, half, floor_y, door)
	if link.x < 0 and drop > 0:
		floor_y = mini(floor_y, H - 8)
	return {"floor": floor_y, "door": door, "link_x": link.x, "link_y": link.y}


func _ruin_pick_link(cx: int, half: int, floor_y: int, door: int) -> Vector2i:
	var link: Vector2i = _ruin_nearby_air(cx, half, floor_y, door)
	if link.x >= 0:
		return link
	return _ruin_nearby_air(cx, half, floor_y, -door)


## Пробный карман (на копии не режем мир): вышел бы он на траву.
func _link_would_reach_sky(cx: int, half: int, floor_y: int, door: int, link: Vector2i) -> bool:
	var door_x: int = cx + door * half
	var door_y: int = floor_y - 2
	var x: int = door_x
	var step: int = 1 if link.x >= door_x else -1
	var span: int = absi(link.x - door_x)
	for i in span + 1:
		var y: int = door_y if span == 0 else door_y + (link.y - door_y) * i / span
		if x < 1 or x >= W - 1:
			break
		if y <= surface[x] + 3:
			return true
		# Уже открытый воздух рядом с травой — карман в него вольётся.
		if get_tile(x, y) == IDs.T.AIR and y <= surface[x] + 5:
			return true
		x += step
	return false


## Ближайший воздух пещеры или тоннеля сбоку от комнаты, не у поверхности.
func _ruin_nearby_air(cx: int, half: int, floor_y: int, door: int) -> Vector2i:
	var edge: int = cx + door * (half + 1)
	var x0: int = edge + door
	var x1: int = edge + door * 28
	var step: int = 1 if door > 0 else -1
	var best: Vector2i = Vector2i(-1, -1)
	var best_d: int = 999
	var x: int = x0
	while x != x1 + step:
		if x < 2 or x >= W - 2:
			x += step
			continue
		for dy in range(-8, 9):
			var y: int = floor_y - 2 + dy
			if y <= surface[x] + 4 or y >= H - 5:
				continue
			if get_tile(x, y) != IDs.T.AIR:
				continue
			var d: int = absi(x - edge) + absi(y - (floor_y - 2))
			if d < best_d:
				best_d = d
				best = Vector2i(x, y)
		x += step
	return best


## Комната в породе: стальной пол, панельные стены и потолок, воздух внутри.
func _carve_ruin_room(cx: int, half: int, floor_y: int) -> void:
	var y0: int = floor_y - RUIN_ROOM_H
	var y1: int = floor_y
	for x in range(cx - half - 1, cx + half + 2):
		if x < 1 or x >= W - 1:
			continue
		for y in range(y0 - 1, y1 + 2):
			if y < 1 or y >= H - 2:
				continue
			var edge: bool = x == cx - half - 1 or x == cx + half + 1 or y == y0 - 1 or y == y1 + 1
			var shell: bool = x == cx - half or x == cx + half or y == y0 or y == y1
			if edge:
				if get_tile(x, y) == IDs.T.AIR or get_tile(x, y) == IDs.T.WATER or get_tile(x, y) == IDs.T.LAVA:
					set_tile_raw(x, y, IDs.T.STONE)
			elif shell:
				set_tile_raw(x, y, IDs.T.STEEL if y == y1 else IDs.T.PANEL)
			else:
				set_tile_raw(x, y, IDs.T.AIR)
	# Над комнатой — порода, не дыра до травы.
	for x in range(cx - half, cx + half + 1):
		if x < 1 or x >= W - 1:
			continue
		var cap: int = y0 - 1
		if cap > surface[x] + 1 and not DB.tile_solid(get_tile(x, cap)):
			set_tile_raw(x, cap, IDs.T.STONE)


## Ход из двери: в найденную полость или короткий тупик от вертикальной трещины.
## Не колодец от поверхности — сверху остаётся порода. Карман всегда доходит
## до воздуха снаружи комнаты: иначе станция замурована.
func _link_ruin(cx: int, half: int, floor_y: int, door: int, link_x: int, link_y: int) -> void:
	var door_x: int = cx + door * half
	var door_y: int = floor_y - 2
	var outside: int = door_x + door * 2
	var saved: Dictionary = {}
	if link_x >= 0:
		saved = _snapshot_rect(mini(door_x, link_x) - 2, mini(door_y, link_y) - 10,
				maxi(door_x + door, link_x) + 2, maxi(door_y, link_y) + 3)
	_cut_ruin_door(door_x, floor_y, door)
	if link_x >= 0:
		_carve_pocket(outside, door_y, link_x, link_y)
		if not _link_reaches_sky(door_x, door_y):
			return
		# Ход вышел к траве — породу кладём обратно. Раньше с ней закладывалась и дверь: в каждой четвёртой
		# мастерской ход из трещины упирался в глухую стену.
		_restore_rect(saved)
		_cut_ruin_door(door_x, floor_y, door)
	# Трещина в стороне от двери: 2 клетки шириной, вниз на 10 и вверх,
	# пока до травы не останется 6 клеток. Игрок находит её в пещере, не на лугу.
	var shaft_x: int = clampi(door_x + door * 6, 2, W - 3)
	var y_hi: int = mini(floor_y + 16, H - 6)
	var y_lo: int = surface[shaft_x] + 6
	for y in range(y_lo, y_hi + 1):
		for dx in [0, 1]:
			var x: int = clampi(shaft_x + dx, 1, W - 2)
			if y <= surface[x] + 3:
				continue
			set_tile_raw(x, y, IDs.T.AIR)
			if get_tile(x, y + 1) == IDs.T.LAVA:
				set_tile_raw(x, y + 1, IDs.T.STONE)
	_carve_pocket(outside, door_y, shaft_x, door_y)


## Дверь мастерской и клетка оболочки снаружи неё: иначе карман упирается в панель.
func _cut_ruin_door(door_x: int, floor_y: int, door: int) -> void:
	for x in [door_x, door_x + door]:
		set_tile_raw(x, floor_y - 2, IDs.T.AIR)
		set_tile_raw(x, floor_y - 3, IDs.T.AIR)
		set_tile_raw(x, floor_y, IDs.T.STEEL)


## Над руиной (её колонки и клетка за стеной) — не колодец с травы прямо к потолку:
## воронка из-под дёрна, что доходит до комнаты ближе 6 клеток, засыпается камнем, —
## остаётся ямка в 2 клетки. Далёкие ходы (нора разведчика, пещеры) не трогаем.
func _plug_ruin_pits(cx: int, half: int, floor_y: int) -> void:
	var ceil_y: int = floor_y - RUIN_ROOM_H
	for x in range(cx - half - 1, cx + half + 2):
		if x < 1 or x >= W - 1:
			continue
		var top: int = surface[x]
		var run: int = 0
		for y in range(top + 1, floor_y - 1):
			if get_tile(x, y) == IDs.T.AIR:
				run += 1
			else:
				break
		if run < 5 or top + run < ceil_y - 6:
			continue
		for y in range(top + 3, mini(top + 1 + run, ceil_y - 1)):
			set_tile_raw(x, y, IDs.T.STONE)


func _snapshot_rect(x0: int, y0: int, x1: int, y1: int) -> Dictionary:
	var out: Dictionary = {}
	for x in range(maxi(0, x0), mini(W - 1, x1) + 1):
		for y in range(maxi(0, y0), mini(H - 1, y1) + 1):
			out[Vector2i(x, y)] = get_tile(x, y)
	return out


func _restore_rect(saved: Dictionary) -> void:
	for c in saved:
		set_tile_raw(c.x, c.y, int(saved[c]))


## Из двери по воздуху можно выйти на траву — карман слишком щедрый.
func _link_reaches_sky(door_x: int, door_y: int) -> bool:
	var seen: Dictionary = {}
	var q: Array[Vector2i] = [Vector2i(door_x, door_y)]
	var n: int = 0
	while not q.is_empty() and n < 600:
		n += 1
		var c: Vector2i = q.pop_back()
		if seen.has(c):
			continue
		seen[c] = true
		if c.x < 1 or c.x >= W - 1 or c.y < 1 or c.y >= H - 2:
			continue
		if get_tile(c.x, c.y) != IDs.T.AIR and c != Vector2i(door_x, door_y):
			continue
		if c.y <= surface[c.x] + 1:
			return true
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			q.append(c + d)
	return false


## Короткий боковой карман от x0 до x1: воздух высотой 2, пол под ним.
## Идёт по горизонтали, не вертикалью до травы. Конечная клетка тоже воздух.
func _carve_pocket(x0: int, y0: int, x1: int, y1: int) -> void:
	var step: int = 1 if x1 >= x0 else -1
	var span: int = absi(x1 - x0)
	var x: int = x0
	for i in span + 1:
		if x < 1 or x >= W - 1:
			break
		var y: int = y0 if span == 0 else y0 + (y1 - y0) * i / span
		# Не выше двери и не ближе 4 клеток к траве: иначе карман — колодец.
		y = clampi(y, surface[x] + 4, y0 + 1)
		if y <= surface[x] + 3:
			break
		set_tile_raw(x, y, IDs.T.AIR)
		set_tile_raw(x, y - 1, IDs.T.AIR)
		if get_tile(x, y + 1) == IDs.T.LAVA or get_tile(x, y + 1) == IDs.T.WATER:
			set_tile_raw(x, y + 1, IDs.T.STONE)
		elif not DB.tile_solid(get_tile(x, y + 1)) and get_tile(x, y + 1) != IDs.T.AIR:
			set_tile_raw(x, y + 1, IDs.T.STONE)
		if x == x1:
			break
		x += step


# ------------------------------------------------------------ ТАЙНИКИ РУИН
# В каждой руине — сундук хозяина руины (Lore.ruin_owner) с 3–6 предметами
# по его роли и табличка с именем места (Lore.place_name("ruin", i)).
# Содержимое считается своим ГСЧ от сида мира и номера руины: поток случайных
# чисел генерации мира не сдвигается, остальной мир остаётся прежним.

const RUIN_CACHE_MIN: int = 3          # минимум разных предметов в тайнике
const RUIN_CACHE_MAX: int = 6          # максимум разных предметов в тайнике
const RUIN_CACHE_SALT: int = 0x52554E53  # «RUNS»: свой поток случайных чисел
## Что хозяин мастерской хранил у себя: роль котика Первой семёрки (Lore.ROLES) →
## [[предмет, мин, макс], ...]. В пуле
## не меньше RUIN_CACHE_MAX позиций, чтобы тайник набирался без повторов.
## Фабрика снята (#170): в тайниках слитки, стекло, уголь, кристаллы и свет.
# i18n: нет — ключи ролей лора (Lore.ROLES): по ним выбирается тайник, игрок их не видит
const RUIN_LOOT: Dictionary = {
	"вожак": [[IDs.I.CRYSTAL, 2, 4], [IDs.I.GLASS, 2, 4], [IDs.I.IRON_INGOT, 3, 6],
			[IDs.I.COPPER_INGOT, 2, 4], [IDs.I.LAMP, 1, 3], [IDs.I.COLLECTOR, 1, 1]],
	"мастер": [[IDs.I.COPPER_INGOT, 4, 8], [IDs.I.IRON_INGOT, 4, 8], [IDs.I.COAL, 4, 8],
			[IDs.I.GLASS, 2, 6], [IDs.I.BURNER, 1, 1], [IDs.I.CHEST, 1, 1]],
	"лекарь": [[IDs.I.SCRAP, 4, 10], [IDs.I.GLASS, 3, 6], [IDs.I.SAND, 4, 8],
			[IDs.I.LAMP, 1, 2], [IDs.I.CRYSTAL, 1, 3], [IDs.I.COAL, 2, 4]],
	"рудокоп": [[IDs.I.COPPER_ORE, 6, 12], [IDs.I.IRON_ORE, 6, 12], [IDs.I.CRYSTAL, 2, 5],
			[IDs.I.COAL, 6, 12], [IDs.I.STONE, 6, 12], [IDs.I.IRON_INGOT, 2, 4]],
	"звонарь": [[IDs.I.COPPER_INGOT, 3, 6], [IDs.I.CRYSTAL, 2, 5], [IDs.I.GLASS, 2, 4],
			[IDs.I.IRON_INGOT, 2, 4], [IDs.I.PHAROS, 1, 1], [IDs.I.COLLECTOR, 1, 1]],
	"летун": [[IDs.I.COAL, 8, 16], [IDs.I.CRYSTAL, 1, 2], [IDs.I.IRON_INGOT, 3, 6],
			[IDs.I.GLASS, 2, 4], [IDs.I.BURNER, 1, 1], [IDs.I.LAMP, 1, 3]],
	"фонарщик": [[IDs.I.IRON_INGOT, 3, 6], [IDs.I.COPPER_INGOT, 3, 6], [IDs.I.GLASS, 2, 6],
			[IDs.I.CHEST, 1, 2], [IDs.I.COAL, 4, 8], [IDs.I.STONE, 4, 8]],
}

## Редкая находка тайника: элитры с шансом Balance.ELYTRA_RUIN_CHANCE на каждый
## тайник. Свой поток случайных чисел (сид мира и номер руины): основной набор
## тайника и остальной мир от броска не сдвигаются.
const RUIN_RARE_SALT: int = 0x454C5954  # «ELYT»
const RUIN_RARE: Array = [IDs.I.ELYTRA]

## Тайники текущего мира, по одному на руину, в порядке генерации:
## {index, cell, chest, sign, sign_cell, name, role, owner}.
var ruin_caches: Array = []
var ruin_cache_ms: float = 0.0         # сколько генерация тайников добавила к gen_ms


## Табличка у руины: столбик с дощечкой. Имя места проступает при подходе героя,
## при первом подходе оно же приходит подсказкой в HUD (Game.notify).
class RuinSign extends Node2D:
	const SHOW_DIST: float = 160.0     # 10 клеток: руина шире 13 клеток, тайник — у середины
	var title: String = ""
	## Подсказка при первом подходе ("" — «Руина: «title»»): у деревни и пекарни своя.
	var notice: String = ""
	var alpha: float = 0.0
	var announced: bool = false

	func _process(delta: float) -> void:
		var near: bool = UI.eye().distance_to(global_position) < SHOW_DIST   # герой или камера редактора
		var a: float = move_toward(alpha, 1.0 if near else 0.0, delta * 3.0)
		if a != alpha:
			alpha = a
			queue_redraw()
		# В главе кампании лента — у главы (#1483): «Курорт — в 78 шагах» и «До Мурграда ещё 100
		# шагов» уводили от её шага. Название над табличкой видно и там; строка — в свободной игре.
		# В редакторе карты строк нет: мимо таблички пролетает камера, а не котик.
		if near and not announced and not Game.in_mission() and not Game.editing:
			announced = true
			Game.notify(notice if notice != "" else Tr.s("Руина: «%s»") % title, Color(1.0, 0.92, 0.7))

	func _draw() -> void:
		draw_rect(Rect2(-1.0, -3.0, 2.0, 11.0), Color(0.35, 0.33, 0.30))
		draw_rect(Rect2(-7.0, -9.0, 14.0, 7.0), Color(0.55, 0.52, 0.45))
		draw_rect(Rect2(-6.0, -8.0, 12.0, 1.0), Color(0.25, 0.24, 0.22))
		draw_rect(Rect2(-6.0, -5.0, 9.0, 1.0), Color(0.25, 0.24, 0.22))
		if alpha <= 0.01:
			return
		var font: Font = ThemeDB.fallback_font
		var w: float = font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
		draw_string(font, Vector2(-w * 0.5, -12.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 8,
				Color(1.0, 0.95, 0.75, alpha))


## Убирает тайники и таблички прошлого мира (сундуки уходят вместе с machines).
func _clear_ruin_caches() -> void:
	for c in ruin_caches:
		if is_instance_valid(c["sign"]):
			c["sign"].queue_free()
	ruin_caches.clear()
	ruin_cache_ms = 0.0


## Подарок терминала главы chapter: [[предмет, число], ...], 2–3 вида из
## Balance.TERMINAL_GIFT_POOL. Роль места (вожак, мастер, … — как у тайника
## руины) выбирает, какие виды; на базе роли нет — берутся ключи BASE_GIFT_KEYS.
## Зависит только от сида мира и номера главы: тот же терминал — тот же подарок.
func terminal_gift(chapter: int) -> Array:
	var role: String = _terminal_gift_role(chapter)
	var pool: Array = Balance.TERMINAL_GIFT_POOL.duplicate()
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = int(world_seed) ^ 0x47494654 ^ (chapter * 7919) ^ (role.hash() & 0xFFFF)
	var n: int = mini(r.randi_range(Balance.TERMINAL_GIFT_MIN, Balance.TERMINAL_GIFT_MAX), pool.size())
	# Роль сдвигает пул: у каждой — свой «любимый» первый предмет, дальше по кругу.
	var shift: int = posmod(role.hash(), pool.size())
	var rotated: Array = []
	for k in pool.size():
		rotated.append(pool[(k + shift) % pool.size()])
	# Фишер — Йейтс на своём ГСЧ, но первые два места роли трогаем реже: мешаем хвост.
	for k in range(rotated.size() - 1, 1, -1):
		var j: int = r.randi_range(1, k)
		var tmp = rotated[k]
		rotated[k] = rotated[j]
		rotated[j] = tmp
	var out: Array = []
	for k in n:
		var e: Array = rotated[k]
		out.append([int(e[0]), r.randi_range(int(e[1]), int(e[2]))])
	return out


## Ключи подарка двух терминалов лагеря. От строки зависит только hash() — какие
## предметы из пула выпадут; слова прежние, чтобы подарки лагеря в мире кампании
## (сид 31337) остались теми же. Игрок их не видит.
const BASE_GIFT_KEYS: Array = ["капитан", "инженер"]   # i18n: нет — ключ для hash()


## Роль места терминала главы: руина — роль хозяина, база — по номеру главы.
func _terminal_gift_role(chapter: int) -> String:
	if chapter >= Lore.BASE_TERMINALS:
		var owner: Dictionary = Lore.ruin_owner(chapter - Lore.BASE_TERMINALS)
		var role: String = String(owner.get("role", ""))
		if role != "":
			return role
	return String(BASE_GIFT_KEYS[posmod(chapter, 2)])


## Содержимое тайника i-й руины: [[предмет, число], ...], 3–6 разных предметов
## из пула роли хозяина. Зависит только от сида мира, номера руины и роли.
func ruin_cache_loot(i: int, role: String) -> Array:
	var pool: Array = (RUIN_LOOT[role] if RUIN_LOOT.has(role) else RUIN_LOOT["фонарщик"]).duplicate()   # i18n: нет — ключ роли
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = (world_seed ^ RUIN_CACHE_SALT) + i * 7919
	var n: int = mini(r.randi_range(RUIN_CACHE_MIN, RUIN_CACHE_MAX), pool.size())
	# Фишер — Йейтс на своём ГСЧ: Array.shuffle() берёт глобальный.
	for k in range(pool.size() - 1, 0, -1):
		var j: int = r.randi_range(0, k)
		var tmp = pool[k]
		pool[k] = pool[j]
		pool[j] = tmp
	var out: Array = []
	for k in n:
		var e: Array = pool[k]
		out.append([int(e[0]), r.randi_range(int(e[1]), int(e[2]))])
	if ruin_rare_roll(world_seed, i):
		out.append([IDs.I.ELYTRA, 1])
	return out


## Лежат ли в тайнике i-й руины мира seed элитры (шанс ELYTRA_RUIN_CHANCE).
static func ruin_rare_roll(seed: int, i: int) -> bool:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = (seed ^ RUIN_RARE_SALT) + i * 104729
	return r.randf() < Balance.ELYTRA_RUIN_CHANCE


## Сундук хозяина — на полу комнаты у середины, табличка — внутри, у левой стены.
## Не на крыше: над погребённой руиной порода, и табличка там оказалась бы в камне.
func _place_ruin_cache(i: int, cx: int, base: int, half: int) -> void:
	var t0: int = Time.get_ticks_usec()
	var owner: Dictionary = Lore.ruin_owner(i)
	var role: String = String(owner.get("role", ""))
	# Сундук — у середины, но не вплотную к терминалу (правый край комнаты).
	# Иначе в узкой руине единственная стоянка попадает в радиус E терминала.
	var cell: Vector2i = Vector2i(-1, -1)
	for dx in [-1, -2, 0, 1, -3, 2, 3]:
		cell = _ruin_floor_cell(cx + int(dx), base)
		if cell.x >= 0 and absi(cell.x - (cx + half - 1)) >= 2:
			break
		cell = Vector2i(-1, -1)
	if cell.x < 0:
		cell = Vector2i(cx, base - 1)
		set_tile_raw(cell.x, cell.y, IDs.T.AIR)
	var chest: Chest = null
	if MachineBase.place_machine("Chest", cell):
		chest = machines[cell]
		chest.permanent = true   # тайник руины: разобрать нельзя
		for e in ruin_cache_loot(i, role):
			chest.receive_item(int(e[0]), int(e[1]))
	var sign_cell: Vector2i = _ruin_floor_cell(cx - half + 1, base)
	if sign_cell.x < 0 or sign_cell == cell:
		sign_cell = _ruin_floor_cell(cx - half + 2, base)
	if sign_cell.x < 0:
		sign_cell = cell + Vector2i(-1, 0)
	var sign: RuinSign = RuinSign.new()
	sign.title = Lore.place_name("ruin", i)
	sign.z_index = 2
	sign.position = cell_to_world(sign_cell)
	add_world_node(sign)
	_clear_ruin_stand(cell, base)
	ruin_caches.append({
		"index": i, "cell": cell, "chest": chest, "sign": sign, "sign_cell": sign_cell,
		"name": sign.title, "role": role, "owner": String(owner.get("full", "")),
		"floor": base, "cx": cx, "half": half,
	})
	ruin_cache_ms += float(Time.get_ticks_usec() - t0) / 1000.0


## Сид дома узнали уже после постройки мира (Voyage.home_seed: загрузка, кадр хоста). Котики Первой
## семёрки — от него: таблички мастерских и названия тайников пишутся заново. Хозяева и содержимое — от
## сида края, их это не трогает.
func rename_ruins() -> void:
	for rc in ruin_caches:
		rc["name"] = Lore.place_name("ruin", int(rc["index"]))
		rc["owner"] = String(Lore.ruin_owner(int(rc["index"])).get("full", ""))
		if is_instance_valid(rc["sign"]):
			rc["sign"].title = rc["name"]
			rc["sign"].queue_redraw()


## Клетки у сундука, где герой встаёт: воздух на две клетки вверх, не терминал.
## В узкой руине (half 3) одна клетка попадает в радиус E терминала, и сундук
## не открыть. Чистим обе стороны, чтобы встать можно было не у терминала.
func _clear_ruin_stand(cell: Vector2i, base: int) -> void:
	var cleared: int = 0
	for dx in [-1, 1, -2, 2, -3, 3]:
		var x: int = cell.x + dx
		if x < 1 or x >= W - 1:
			continue
		if get_tile(x, base - 1) == IDs.T.TERMINAL:
			continue
		var floor_t: int = get_tile(x, base)
		if floor_t != IDs.T.STEEL and floor_t != IDs.T.PANEL and floor_t != IDs.T.AIR:
			continue
		if floor_t != IDs.T.STEEL:
			set_tile_raw(x, base, IDs.T.STEEL)
		set_tile_raw(x, base - 1, IDs.T.AIR)
		set_tile_raw(x, base - 2, IDs.T.AIR)
		cleared += 1
		if cleared >= 2:
			return


## Пол комнаты: воздух прямо над сталью ряда base.
func _ruin_floor_cell(x: int, base: int) -> Vector2i:
	if get_tile(x, base - 1) == IDs.T.AIR and DB.tile_solid(get_tile(x, base)):
		return Vector2i(x, base - 1)
	return Vector2i(-1, -1)


# ------------------------------------------------------------ НЕБЕСНЫЙ ТАЙНИК
# Высоко над рельефом висит небесный чердак Первой семёрки (#60) — кусочек их старой
# воздушной почты: стальной пол, днище и корма из панелей, круглое окошко, сундук с
# редким грузом (Balance.SKY_LOOT) и шкатулка с запиской (Lore.fragment). Допрыгнуть нельзя —
# только достроиться лестницей из блоков (блоки ставятся прямо в воздух).
# Всё считается своим ГСЧ от сида мира: поток случайных чисел генерации мира не
# сдвигается, остальной мир остаётся прежним. Издалека обломок — тёмный силуэт
# на фоне неба; на миникарте его нет (она рисует только рельеф World.surface).
#
# Форма (x0 — нос, открыт: туда приходит лестница; x1 — корма):
#        . . . . . . . P P P P      fy-3  обрывок крыши и корма
#        . . . . . . . . . . G      fy-2  G — иллюминатор
#        . . . r . . . . c . P      fy-1  r — самописец, c — сундук
#        S S S S S S S S S S S      fy    пол
#        . . P P P P P P P . .      fy+1  днище
#        . . . . P P P . . . .      fy+2
# и, с шансом SKY_DEBRIS_CHANCE, малый обломок обшивки справа, выше пола.

const SKY_SALT: int = 0x534B5946       # «SKYF»: свой поток случайных чисел
# i18n: таблица — название тайника переводит его вывеска (_sky_cache)
const SKY_PLACES: Array = ["Небесный чердак", "Облачная кладовая", "Смотровая вышка", "Воздушная почта"]

## Тайник текущего мира (пусто — обломок не поместился): {cell, chest, wreck,
## x0, x1, floor_y, bottom, ground, clearance, debris, name, fragment}.
var sky_cache: Dictionary = {}
## Клетки обломков (тайлы и сундук): проверки «мир вне тайника не сдвинулся».
var sky_cells: Array[Vector2i] = []
var sky_cache_ms: float = 0.0          # сколько тайник добавил к gen_ms


## Обломок: тёмный силуэт издалека, при подходе проступает; самописец с именем
## отсека; при первом открытии сундука обрывок журнала уходит в Tech.fragments.
class SkyWreck extends Node2D:
	var cells: Array[Vector2i] = []
	var bounds: Rect2 = Rect2()        # мировые координаты обломков
	var recorder: Vector2 = Vector2.ZERO
	var chest = null
	var title: String = ""
	var fragment: String = ""
	var haze: float = Balance.SKY_HAZE_ALPHA
	var announced: bool = false
	var opened: bool = false

	func _process(delta: float) -> void:
		var eye: Vector2 = UI.eye()   # герой, а в редакторе карты — середина экрана
		var near: bool = false
		if eye.is_finite():
			var q: Vector2 = eye.clamp(bounds.position, bounds.end)
			near = q.distance_to(eye) < Balance.SKY_REVEAL_TILES * World.TILE
		var a: float = move_toward(haze, 0.0 if near else Balance.SKY_HAZE_ALPHA, delta * 2.0)
		if a != haze:
			haze = a
			queue_redraw()
		if near and not announced:
			announced = true
			Game.notify(Tr.s("Небесный тайник: %s") % title, Color(0.8, 0.9, 1.0))
		if not opened and chest != null and is_instance_valid(chest) \
				and UI.panel != null and UI.panel.visible and UI.panel.chest == chest:
			opened = true
			if Tech.add_fragment(fragment):
				Game.notify("Шкатулка: внутри записка для дневника (J).", Color(1.0, 0.85, 0.5))

	func _draw() -> void:
		var t: float = float(World.TILE)
		var lit: float = 1.0 - haze / Balance.SKY_HAZE_ALPHA
		var dark: Color = Color(0.04, 0.05, 0.09)
		draw_rect(Rect2(recorder + Vector2(-5.0, 2.0), Vector2(10.0, 6.0)),
				Color(0.85, 0.42, 0.12).lerp(dark, 1.0 - lit))
		draw_rect(Rect2(recorder + Vector2(-5.0, 4.0), Vector2(10.0, 1.0)), Color(0.20, 0.10, 0.05))
		for c in cells:
			draw_rect(Rect2(Vector2(c) * t - position, Vector2(t, t)), Color(dark, haze))
		if lit <= 0.01:
			return
		var font: Font = ThemeDB.fallback_font
		var w: float = font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
		draw_string(font, recorder + Vector2(-w * 0.5, -6.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 8,
				Color(0.8, 0.9, 1.0, lit))


## Линза в сундуке тайника. Уже есть — не дублируем. Нет места — вытесняем
## первый слот: гарантированный предмет важнее случайного груза.
func _ensure_lens(chest: Chest) -> void:
	if chest == null:
		return
	for s in chest.slots:
		if not s.is_empty() and s.id == IDs.I.LENS:
			return
	for s in chest.slots:
		if s.is_empty():
			s.id = IDs.I.LENS
			s.count = 1
			return
	chest.slots[0].id = IDs.I.LENS
	chest.slots[0].count = 1


func _clear_sky_cache() -> void:
	var wreck = sky_cache.get("wreck")
	if wreck != null and is_instance_valid(wreck):
		wreck.queue_free()
	sky_cache = {}
	sky_cells.clear()
	sky_cache_ms = 0.0


## Мир из файла, а сундука небесного тайника в нём нет там, где обломок вешает нынешний
## генератор. Сундук неразборный — значит, при записи обломок висел в другом месте (вырос
## город, стал другим рельеф). Его клетки и сундук пришли из файла и остаются, а силуэт с
## самописцем убираем: под ними пусто. true — убран.
func drop_lost_sky_cache() -> bool:
	if sky_cache.is_empty() or machines.get(sky_cache.get("cell", Vector2i(-1, -1))) is Chest:
		return false
	_clear_sky_cache()
	return true


## Верх рельефа в колонках x0..x1: самая высокая непустая клетка (с деревьями
## и руинами). Клетки обломков не считаются — функция годится и после постройки.
func sky_ground(x0: int, x1: int) -> int:
	var top: int = H - 1
	for x in range(maxi(x0, 0), mini(x1, W - 1) + 1):
		for y in range(0, top):
			if tiles[y * W + x] != IDs.T.AIR and not sky_cells.has(Vector2i(x, y)):
				top = y
				break
	return top


## Где и какой обломок висит: зависит только от сида мира и рельефа под ним.
## {} — нигде не поместился (на трёх сидах CI такого нет — проверяет автотест).
func sky_plan() -> Dictionary:
	var r: RandomNumberGenerator = _sky_rng(0)
	var debris: bool = r.randf() < Balance.SKY_DEBRIS_CHANCE
	var w: int = r.randi_range(9, 11)
	var span: int = w + (6 if debris else 1)    # колонок от носа до края обломков
	var want: int = r.randi_range(Balance.SKY_CLEARANCE_MIN, Balance.SKY_CLEARANCE_MAX)
	# TRANSLATORS: название небесного тайника: «Небесный чердак» + «Первой семёрки» (родительный падеж)
	var title: String = "%s %s" % [Tr.s(SKY_PLACES[r.randi() % SKY_PLACES.size()]), Tr.s(Lore.CREW_NAME_GEN)]
	var dx: int = r.randi_range(3, 4)
	var dy: int = r.randi_range(1, 3)
	for _k in Balance.SKY_TRIES:
		var x0: int = r.randi_range(Balance.SKY_EDGE_GAP, W - 9 - span)
		if absi(x0 + w / 2 - W / 2) < Balance.SKY_BASE_GAP:
			continue
		# Мурград на острове в небе — обломок рядом с ним не вешаем.
		if village_mode == V_SKY and village_cell.x >= 0 \
				and absi(x0 + span / 2 - village_cell.x) < VILLAGE_HALF + span + 8:
			continue
		# Город котиков: дома — рисунки в четыре этажа, а над крышами ходит канатка. Обломок
		# висит за городом, а не в чьей-нибудь мансарде, и не в коридоре канатки.
		if city_span.x >= 0 and x0 + span + 1 >= city_span.x - 4 and x0 - 2 <= city_span.y + 4:
			continue
		if _over_city_cable(x0 - 2, x0 + span + 1):
			continue
		var ground: int = sky_ground(x0 - 2, x0 + span + 1)
		# Днище — ground - clearance - 1, пол — на 2 выше, верх обломков — на 4 выше пола.
		var fit: int = ground - 7 - Balance.SKY_TOP_MARGIN
		if fit < Balance.SKY_CLEARANCE_MIN:
			continue
		var clearance: int = mini(want, fit)
		var bottom: int = ground - clearance - 1
		return {"x0": x0, "x1": x0 + w - 1, "floor_y": bottom - 2, "bottom": bottom,
				"ground": ground, "clearance": clearance, "debris": debris,
				"debris_x": x0 + w - 1 + dx, "debris_y": bottom - 2 - dy, "name": title}
	return {}


## Груз тайника: [[предмет, число], ...], SKY_CACHE_MIN..MAX разных предметов
## из Balance.SKY_LOOT. Свой поток (1): раскладка обломка на груз не влияет.
func sky_cache_loot() -> Array:
	var pool: Array = Balance.SKY_LOOT.keys()
	var r: RandomNumberGenerator = _sky_rng(1)
	var n: int = mini(r.randi_range(Balance.SKY_CACHE_MIN, Balance.SKY_CACHE_MAX), pool.size())
	for k in range(pool.size() - 1, 0, -1):
		var j: int = r.randi_range(0, k)
		var tmp = pool[k]
		pool[k] = pool[j]
		pool[j] = tmp
	var out: Array = []
	for k in n:
		var span: Array = Balance.SKY_LOOT[pool[k]]
		out.append([int(pool[k]), r.randi_range(int(span[0]), int(span[1]))])
	return out


## Записка в шкатулке небесного чердака: свой поток (2), тот же сид — тот же текст.
func sky_fragment() -> String:
	return Lore.note(_sky_rng(2))


## ГСЧ тайника: сид мира, соль и номер потока перемешаны через hash() — у соседних
## сидов первые числа PCG почти одинаковы (на трёх сидах CI малый обломок
## не выпадал ни разу при шансе 50 %).
func _sky_rng(stream: int) -> RandomNumberGenerator:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = hash([world_seed, SKY_SALT, stream])
	return r


func _sky_set(x: int, y: int, id: int) -> void:
	if get_tile(x, y) == IDs.T.AIR:
		set_tile_raw(x, y, id)
		sky_cells.append(Vector2i(x, y))


func _place_sky_cache() -> void:
	var t0: int = Time.get_ticks_usec()
	_clear_sky_cache()
	var plan: Dictionary = sky_plan()
	if plan.is_empty():
		push_warning("[Мир] небесный тайник не поместился (сид %d)" % world_seed)
		return
	var x0: int = int(plan["x0"])
	var x1: int = int(plan["x1"])
	var fy: int = int(plan["floor_y"])
	for x in range(x0, x1 + 1):
		_sky_set(x, fy, IDs.T.STEEL)
	for x in range(x0 + 2, x1 - 1):
		_sky_set(x, fy + 1, IDs.T.PANEL)
	for x in range(x0 + 4, x1 - 3):
		_sky_set(x, fy + 2, IDs.T.PANEL)
	_sky_set(x1, fy - 1, IDs.T.PANEL)
	_sky_set(x1, fy - 2, IDs.T.GLASS)
	for x in range(x1 - 3, x1 + 1):
		_sky_set(x, fy - 3, IDs.T.PANEL)
	if plan["debris"]:
		var ddx: int = int(plan["debris_x"])
		var ddy: int = int(plan["debris_y"])
		for x in range(ddx, ddx + 3):
			_sky_set(x, ddy, IDs.T.PANEL)
		_sky_set(ddx + 1, ddy - 1, IDs.T.GLASS)
	var cell: Vector2i = Vector2i(x1 - 2, fy - 1)
	var chest: Chest = null
	if MachineBase.place_machine("Chest", cell):
		chest = machines[cell]
		chest.permanent = true   # тайник обломков: разобрать нельзя
		sky_cells.append(cell)
		for e in sky_cache_loot():
			chest.receive_item(int(e[0]), int(e[1]))
		# Линза всегда в тайнике (#172): лестница в небо без неё не зачем.
		# Первый слот — её, даже если случайный груз занял сундук целиком.
		_ensure_lens(chest)
	var wreck: SkyWreck = SkyWreck.new()
	var lo: Vector2i = Vector2i(x0, fy - 3)
	var hi: Vector2i = Vector2i(x0, fy + 2)
	for c in sky_cells:
		lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
		hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.y))
	wreck.position = Vector2(lo * TILE)
	wreck.bounds = Rect2(Vector2(lo * TILE), Vector2((hi - lo + Vector2i.ONE) * TILE))
	wreck.cells = sky_cells.duplicate()
	wreck.recorder = cell_to_world(Vector2i(x0 + 3, fy - 1)) - wreck.position
	wreck.chest = chest
	wreck.title = String(plan["name"])
	wreck.fragment = sky_fragment()
	wreck.z_index = 4                  # над тайлами и сундуком, под героем
	add_world_node(wreck)
	sky_cache = plan.duplicate()
	sky_cache["cell"] = cell
	sky_cache["chest"] = chest
	sky_cache["wreck"] = wreck
	sky_cache["fragment"] = wreck.fragment
	sky_cache_ms = float(Time.get_ticks_usec() - t0) / 1000.0


func _place_base(cx: int) -> void:
	## Открытая станция на расчищенной площадке: стальной пол, панели, лампы, терминалы.
	## Ядро — предмет в сундуке лагеря, не тайл в центре (ADR-005 § 6.3, #175).
	var base: int = surface[cx]
	# Пол платформы
	for x in range(cx - 12, cx + 13):
		set_tile_raw(x, base, IDs.T.STEEL)
		set_tile_raw(x, base + 1, IDs.T.STEEL)
	# Центр лагеря пуст: сюда встанет ядро, если игрок его поставит.
	beacon_cell = Vector2i(cx, base - 1)
	set_tile_raw(cx, base - 1, IDs.T.AIR)
	_place_camp_chest(cx, base)
	# Терминалы
	for i in 2:
		var tx: int = cx - 6 + i * 12
		set_tile_raw(tx, base - 1, IDs.T.TERMINAL)
		terminals.append(Vector2i(tx, base - 1))
		terminal_chapters[Vector2i(tx, base - 1)] = i
	# Лампы по кругу
	for lx in [cx - 11, cx - 3, cx + 3, cx + 11]:
		set_tile_raw(int(lx), base - 1, IDs.T.LIGHT_CRYSTAL)
	# Декоративные панели между постройками
	for px in [cx - 9, cx - 5, cx - 2, cx + 2, cx + 5, cx + 9]:
		set_tile_raw(int(px), base - 1, IDs.T.PANEL)
	# Вентиляция у базы
	vents.append(Vector2i(cx - 13, base - 1))


# ------------------------------------------------------------ ДВОР У БОЛЬШОГО ДЕРЕВА (ADR-012)
## Большое дерево с домиком над лагерем (docs/home-yard.md): рисунок и числа — HomeYard.

## Мир главы кампании дерево не ставит: у лагеря стоит площадка главы. Флаг ставит main.gd.
var yard_skip: bool = false
## С макушки уже смотрели: карта открывается один раз за заход в мир.
var _yard_viewed: bool = false
## Двор по рисунку (yard_stands, #1471): его спрашивают каждый кадр сосед, колокольчик,
## указатель и лиана — рисунок пересчитывается не чаще, чем раз в столько кадров, и сразу,
## когда меняется его клетка (set_tile).
const YARD_RECOUNT_FRAMES: int = 30
var _yard_known: bool = false
var _yard_count_frame: int = -YARD_RECOUNT_FRAMES
## Клетки рисунка (индексы y * W + x) и его рамка — для лагеря _yard_cells_at.
var _yard_cells: PackedInt32Array = PackedInt32Array()
var _yard_cells_at: Vector2i = Vector2i(-1, -1)
var _yard_rect: Rect2i = Rect2i()
## Номер лианы у ствола в World.lianas (−1 — лианы ещё не расставлены).
var _yard_liana: int = -1


## Ставит ли этот мир двор: луг, без файла мира и без главы кампании.
func yard_wanted() -> bool:
	return not yard_skip and biome == Biomes.MEADOW and not WorldPack.active()


## Дерево стоит — двор есть в этом мире. Клетки дерева — обычные клетки мира: в файле,
## записанном до двора, их нет, а игрок может их разобрать или выстроить в стволе свою комнату.
## Поэтому всё, что не клетка (Пушок-сосед, колокольчик, указатель, лиана у ствола, вид с
## макушки, мягкая листва, показ в начале игры), сверяется с этим — и не зависит от того,
## ставил ли дерево генератор этого запуска. Кора стоит в трёх клетках посреди ствола — сразу
## да. Иначе дерево узнаётся по рисунку (yard_share): по трём клеткам выходило, что комната
## в стволе рушит дерево, — и Пушок пропадал без слова (запись прогона, #1471). По рисунку —
## только там, где двор ставится (yard_wanted): дома Города котиков из досок и черепицы
## двором не считаются.
func yard_stands() -> bool:
	if tiles.size() != W * H:
		return false
	var trunk: bool = true
	for h in HomeYard.STAND_H:
		if get_tile_v(HomeYard.at(beacon_cell, 0, int(h))) != IDs.T.BARK:
			trunk = false
			break
	if trunk:
		_yard_known = true
		return true
	var frame: int = Engine.get_process_frames()
	if frame - _yard_count_frame >= YARD_RECOUNT_FRAMES or frame < _yard_count_frame:
		_yard_count_frame = frame
		_yard_known = yard_wanted() and yard_share() >= HomeYard.KEEP
	return _yard_known


## Двор по рисунку пересчитать при следующем вопросе, не дожидаясь YARD_RECOUNT_FRAMES.
func yard_recount() -> void:
	_yard_count_frame = -YARD_RECOUNT_FRAMES


## Доля клеток рисунка дерева (HomeYard.ROWS), где сейчас стоит клетка двора
## (HomeYard.YARD_TILES): кора, листва, доски, черепица, гирлянда, стекло. Своё из тех же
## блоков — комната в стволе, достроенный домик — тоже дерево.
func yard_share() -> float:
	yard_area()
	if _yard_cells.is_empty() or tiles.size() != W * H:
		return 0.0
	var kept: int = 0
	for idx in _yard_cells:
		if HomeYard.YARD_TILES.has(int(tiles[idx])):
			kept += 1
	return float(kept) / float(_yard_cells.size())


## Рамка рисунка дерева в клетках — там, где двор ставится (yard_wanted); иначе пустая. Клетки
## рисунка для yard_share считаются здесь же, заново — когда лагерь переехал (новый мир, файл).
func yard_area() -> Rect2i:
	if _yard_cells_at != beacon_cell:
		_yard_cells_at = beacon_cell
		_yard_cells = HomeYard.drawing_cells(beacon_cell, W, H)
		_yard_rect = HomeYard.rect(beacon_cell) if yard_wanted() else Rect2i()
	return _yard_rect


## Клетку рисунка дерева сняли или поставили (set_tile, у хоста и у клиента): двор
## пересчитывается сразу. Дерево перестало узнаваться — Пушок прощается строкой; узналось
## снова — строка, что вернулся (#1471): молча сосед не пропадает и не появляется.
func _yard_cell_changed() -> void:
	var was: bool = _yard_known
	yard_recount()
	var now: bool = yard_stands()
	if was != now and is_instance_valid(yard_neighbour):
		yard_neighbour.moved_out(not now)


## Клетка под Большим деревом: упал сюда — не ушибся (опавшая листва). Пока дерево стоит.
## c — клетка под лапами. Мягко на настиле лагеря, на ветках и крышах, а в вырытой под деревом
## шахте (глубже HomeYard.SOFT_DEPTH клеток под настилом) листвы нет.
func yard_soft(c: Vector2i) -> bool:
	var x: int = c.x - beacon_cell.x
	if x < HomeYard.SOFT_X.x or x > HomeYard.SOFT_X.y or c.x < 0 or c.x >= W:
		return false
	return c.y <= surface[c.x] + HomeYard.SOFT_DEPTH and yard_stands()


## Дерево встаёт над площадкой лагеря: она уже ровная (_flatten), небо над ней пусто. Землю
## двор не трогает вовсе — на том же сиде мир вне клеток дерева прежний, а вещи лагеря
## (панели, лампы, терминалы, сундук) стоят, где стояли: ствол начинается с шестой клетки, под
## ним — арка с тёмной корой фоном.
func _place_yard(bx: int) -> void:
	_yard_viewed = false
	# Двор по рисунку (#1471) — заново для нового мира: лагерь, край и флаг главы могли смениться.
	_yard_cells_at = Vector2i(-1, -1)
	_yard_known = false
	yard_recount()
	# Пушок-сосед и колокольчик (этап Д3б) — узлы прошлого мира уходят сами (они сверяются с
	# World.yard_neighbour и yard_bell), новые встают только при дворе.
	yard_neighbour = null
	yard_bell = null
	yard_signpost = null
	if not yard_wanted():
		return
	var camp: Vector2i = Vector2i(bx, surface[bx] - 1)
	if camp.y - HomeYard.height() + 1 < 2:
		return
	for r in HomeYard.height():
		var row: String = HomeYard.ROWS[r]
		for i in row.length():
			var ch: String = row[i]
			if ch == " ":
				continue
			var c: Vector2i = HomeYard.cell(camp, i, r)
			if not in_bounds(c.x, c.y):
				continue
			var back: int = HomeYard.back_of(ch)
			if back != SHEATH_NONE:
				# Фон: клетка остаётся, какой была, — воздух или вещь лагеря (панель у входа в
				# арку). В домик и под ствол можно ставить своё.
				set_sheath(c, back)
				if ch == "C" and MachineBase.place_machine("Chest", c):
					var chest: Chest = machines[c]
					for e in HomeYard.GIFTS:
						chest.receive_item(int(e[0]), int(e[1]))
				continue
			if DB.tile_solid(get_tile(c.x, c.y)):
				continue   # клетку лагеря дерево не закрашивает
			set_tile_raw(c.x, c.y, HomeYard.tile_of(ch))
	_place_yard_toys(camp)
	# Пушок-сосед на крыльце домика и колокольчик в арке (этап Д3б): узлы, не клетки — мир
	# на том же сиде прежний.
	yard_neighbour = YardNeighbour.create(HomeYard.neighbour_pos(camp))
	add_world_node(yard_neighbour)
	yard_bell = YardBell.create(HomeYard.bell_pos(camp))
	add_world_node(yard_bell)
	# Указатель (этап Д4): Мурград и озеро уже на своих местах — дощечки смотрят туда.
	yard_signpost = YardSignpost.create(HomeYard.signpost_pos(camp))
	add_world_node(yard_signpost)
	# Дерево только что встало: клетки, которые генератор ставит после, строку «вернулся» не зовут.
	_yard_known = yard_stands()


## Яблоня двора (этап Д3а): последняя в списке растений, стоит, пока стоит двор (null — её нет).
var yard_apple: Plant = null
## Пушок-сосед на крыльце и колокольчик в арке (этап Д3б); null — двора в этом мире нет.
var yard_neighbour: YardNeighbour = null
var yard_bell: YardBell = null
## Указатель двора (этап Д4): «Мурград» и «Озеро»; null — двора нет.
var yard_signpost: YardSignpost = null


## Занятия первой минуты (ADR-012, этап Д3а): батут и лужа с рыбкой — клетки площадки лагеря
## слева от ядра (HomeYard.toy_cells); землю за площадкой двор не трогает. Лужа — последняя
## запись World.lakes, со своим пределом рыбы: рыбок в ней видно (WaterLife), ловятся лапкой из
## её запаса (Fishery). Озёра мира к этому шагу уже вырыты, живность в них заселена — заселяем
## заново тем же ГСЧ: у озёр она прежняя, а в луже прибавилась рыбка. Яблоню ставит
## _place_plants — последней в списке растений.
func _place_yard_toys(camp: Vector2i) -> void:
	var toys: Dictionary = HomeYard.toy_cells(camp)
	for c in toys:
		set_tile_raw(c.x, c.y, int(toys[c]))
	lakes.append(HomeYard.pond_lake(camp))
	if not is_instance_valid(water_life):
		water_life = WaterLife.new()
		add_world_node(water_life)
	water_life.populate(int(world_seed) ^ LAKE_SALT)


## Герой в клетке c: с макушки Большого дерева карта открывается далеко — полосой над
## землёй в обе стороны. true — открылось (один раз за заход в мир).
func yard_view(c: Vector2i) -> bool:
	if _yard_viewed or explored.is_empty() or not HomeYard.top_rect(beacon_cell).has_point(c) \
			or not yard_stands():
		return false
	_yard_viewed = true
	var mid: int = beacon_cell.x
	var sky: int = maxi(1, beacon_cell.y - HomeYard.height() - HomeYard.VIEW_SKY)
	var list: Array = []
	for x in range(maxi(1, mid - HomeYard.VIEW_HALF), mini(W - 1, mid + HomeYard.VIEW_HALF + 1)):
		var row_to: int = mini(H - 1, surface[x] + HomeYard.VIEW_GROUND + 1)
		for y in range(sky, row_to):
			if explored[y * W + x] == 0:
				list.append(Vector2i(x, y))
	return reveal_cells(list) > 0


## Двор, лагерь и луг вокруг, клетки: столбцы span (от и до, от лагеря), от неба над кроной
## до травы (там, где она ниже всего) и пары клеток под ней. Пустая — дерева нет.
func yard_home_rect(span: Vector2i) -> Rect2i:
	if not yard_stands():
		return Rect2i()
	var x0: int = maxi(0, beacon_cell.x + span.x)
	var x1: int = mini(W - 1, beacon_cell.x + span.y)
	var top: int = maxi(0, HomeYard.rect(beacon_cell).position.y - HomeYard.OPEN_SKY)
	var bottom: int = beacon_cell.y
	for x in range(x0, x1 + 1):
		bottom = maxi(bottom, surface[x])
	bottom = mini(H - 1, bottom + HomeYard.OPEN_GROUND)
	return Rect2i(x0, top, x1 - x0 + 1, bottom - top + 1)


## Рамка двора и лагеря в px мира: исследованное внутри неё туман не затемняет (FogLayer) —
## дом на виду всегда, даже когда герой отошёл.
func yard_lit_rect() -> Rect2:
	var r: Rect2i = yard_home_rect(HomeYard.LIT_X)
	if not r.has_area():
		r = city_rect(city_span)   # Город котиков: улицы на виду, как двор у дерева
	return Rect2(float(r.position.x * TILE), float(r.position.y * TILE), float(r.size.x * TILE), float(r.size.y * TILE))


## Клетки двора, открытые с самого начала: дерево с домиком и небо над лагерем видны сразу, а
## не проступают из тумана пятном вокруг героя. По столбцам HomeYard.OPEN_X: от неба над кроной
## до пары клеток под травой — пещеры под двором остаются закрытыми.
func _yard_reveal() -> void:
	var r: Rect2i = yard_home_rect(HomeYard.OPEN_X)
	if not r.has_area():
		return
	var list: Array = []
	for x in range(r.position.x, r.end.x):
		for y in range(r.position.y, mini(r.end.y, surface[x] + HomeYard.OPEN_GROUND + 1)):
			list.append(Vector2i(x, y))
	reveal_cells(list)


## Центр Города котиков открыт с самой посадки: ратуша с часами, пекарня и ближние кварталы
## видны сразу, а не проступают из тумана пятном вокруг героя. По столбцам — CITY_OPEN в обе
## стороны от лагеря и от точки, куда смотрит общий план после посадки (city_view), в
## пределах города; от неба над крышами до пары клеток под улицей.
func _city_reveal() -> void:
	var view: Vector2 = city_view()
	var vx: int = world_to_cell(view).x if view.is_finite() else W / 2
	var r: Rect2i = city_rect(Vector2i(mini(W / 2, vx) - CITY_OPEN, maxi(W / 2, vx) + CITY_OPEN))
	if not r.has_area():
		return
	var list: Array = []
	for x in range(r.position.x, r.end.x):
		for y in range(r.position.y, mini(r.end.y, surface[x] + 3)):
			list.append(Vector2i(x, y))
	reveal_cells(list)


# ------------------------------------------------------------ МОГИЛКИ (Graves)

## Могилки этого мира: записи Graves (сохранение, снимок входа, Msg.GRAVES).
var graves: Array = []
var _grave_nodes: Array = []
## При каком счёте смен твёрдости (solid_rev) смотрели, держит ли земля могилки; −1 — список
## сменился, смотреть заново.
var _grave_rev: int = -1


## Поставить могилку (тот, кто считает урон). Старые сверх Graves.MAX уходят.
func add_grave(rec: Dictionary) -> void:
	if rec.is_empty():
		return
	graves.append(rec)
	while graves.size() > Graves.MAX:
		graves.pop_front()
	_rebuild_graves()
	send_graves()


## Могилки для файла мира: та, что в лапах, пишется на прежнем месте — после загрузки (и
## перезапуска сервера) её никто не несёт.
func _graves_to_save() -> Array:
	var out: Array = graves.duplicate(true)
	for g in out:
		(g as Dictionary).erase("lift")
	return out


## Заменить список (загрузка, снимок, сеть).
func set_graves(list: Array) -> void:
	graves.clear()
	for v in list:
		var r: Dictionary = Graves.sanitize(v)
		if not r.is_empty():
			graves.append(r)
	_rebuild_graves()


## Положить цветок на могилку i. false — уже полна цветов.
func grave_flower(i: int) -> bool:
	if i < 0 or i >= graves.size() or int(graves[i]["flowers"]) >= Graves.MAX_FLOWERS:
		return false
	graves[i]["flowers"] = int(graves[i]["flowers"]) + 1
	_rebuild_graves()
	send_graves()
	return true


## Могилка, которую несёт герой с ником nick (−1 — никакую). Перенос — Graves, #1528.
func grave_carried(nick: String) -> int:
	for i in graves.size():
		if String(graves[i].get("lift", "")) == nick:
			return i
	return -1


## Герой с ником nick взял могилку i в лапы (хост).
func grave_lift(i: int, nick: String) -> void:
	if i < 0 or i >= graves.size() or nick == "":
		return
	graves[i]["lift"] = nick
	_rebuild_graves()
	send_graves()


## Могилка i встала в клетку c (хост): вид и надпись — по новому месту.
func grave_put(i: int, c: Vector2i) -> void:
	if i < 0 or i >= graves.size():
		return
	Graves.move_to(graves[i], c)
	_rebuild_graves()
	send_graves()


## Герой с ником nick упал или ушёл из игры с могилкой в лапах: она встаёт у точки pos, а
## поставить там некуда — остаётся на прежнем месте (хост).
func grave_drop(nick: String, pos: Vector2) -> void:
	var i: int = grave_carried(nick)
	if i < 0:
		return
	var c: Vector2i = Graves.ground_at(world_to_cell(pos))
	if c.x < 0:
		graves[i].erase("lift")
		_rebuild_graves()
		send_graves()
		return
	grave_put(i, c)


## Могилку rec нести некому — героя с таким ником в игре нет (сменил ник посреди игры): она
## снова стоит на своём месте (хост). Зовёт сама могилка (Grave._follow).
func grave_orphan(rec: Dictionary) -> void:
	for i in graves.size():
		if is_same(graves[i], rec):
			graves[i].erase("lift")
			_rebuild_graves()
			send_graves()
			return


## Ближайшая могилка в reach от pos (−1 — нет). Могилка в лапах — не в счёт. Расстояние — до
## середины клетки могилки, а не до её основания: середина героя на 11 px выше лап, и котик
## на ступеньку выше, вплотную к могилке, был от основания в 31 px — E по ней не доставала
## (сценарий graves, сид 6006).
func grave_near(pos: Vector2, reach: float) -> int:
	var best: int = -1
	var best_d: float = reach
	for i in _grave_nodes.size():
		var n = _grave_nodes[i]
		if not is_instance_valid(n) or (i < graves.size() and graves[i].has("lift")):
			continue
		var d: float = ((n as Node2D).global_position + Vector2(0.0, -float(TILE) * 0.5)).distance_to(pos)
		if d < best_d:
			best_d = d
			best = i
	return best


func grave_node(i: int) -> Node2D:
	return _grave_nodes[i] if i >= 0 and i < _grave_nodes.size() and is_instance_valid(_grave_nodes[i]) else null


func send_graves() -> void:
	if Net.is_host():
		Net.send(NetCodec.Msg.GRAVES, var_to_bytes(graves))


## Землю под могилкой выкопали — она опускается на дно ямы (тот, кто считает мир): раньше камень
## с надписью так и висел над ямой. Вид и надпись — по новому месту, как при переносе
## (grave_put). Мир не менялся — смотреть незачем; после загрузки смотрим один раз: в старом
## файле могилка могла повиснуть.
func _graves_fall() -> void:
	if _grave_rev == solid_rev:
		return
	_grave_rev = solid_rev
	if graves.is_empty() or not Net.is_authority():
		return
	var fell: bool = false
	for rec in graves:
		if rec.has("lift"):
			continue   # в лапах: её место — где поставят
		var at: Vector2i = Vector2i(int(rec["x"]), int(rec["y"]))
		var down: Vector2i = Graves.fall_to(at)
		if down != at:
			Graves.move_to(rec, down)
			fell = true
	if fell:
		_rebuild_graves()
		send_graves()


func _rebuild_graves() -> void:
	_grave_rev = -1
	var was: Dictionary = {}   # seed могилки → где она стояла: ушла ниже — падает на глазах
	for n in _grave_nodes:
		if is_instance_valid(n):
			if not n.rec.has("lift"):
				was[int(n.rec.get("seed", 0))] = n.global_position
			n.queue_free()
	_grave_nodes.clear()
	for r in graves:
		var g: Grave = Grave.create(r)
		g.fall_from(was.get(int(r["seed"]), g.position))
		add_world_node(g)
		_grave_nodes.append(g)


# ------------------------------------------------------------ СВОЙ МИР СЕРВЕРА (WorldPack)

## Поставленные постройки файла мира: [{name, rect: Rect2i, ok}] (сводка, сценарии).
var pack_structures: Array = []
## Клетка поста хранителя мира ((−1, −1) — хранителя нет): её ищут сценарии и сводка.
var keeper_cell: Vector2i = Vector2i(-1, -1)


## Свои блоки файла в породе и на поверхности: gen.where — surface (на траве, как кочки),
## ground (пятна поверх земли), cave (жилы на средней глубине), deep (жилы у лавы).
func _place_pack_blocks() -> void:
	var blocks: Array = WorldPack.data["blocks"]
	for k in blocks.size():
		var g: Dictionary = blocks[k]["gen"]
		var where: String = String(g["where"])
		var chance: float = float(g["chance"])
		if where == "none" or chance <= 0.0:
			continue
		var tid: int = IDs.T.CUSTOM_0 + k
		var r: RandomNumberGenerator = RandomNumberGenerator.new()
		r.seed = world_seed ^ (0x5B10C + k * 7919)
		var nz: FastNoiseLite = _noise(FastNoiseLite.TYPE_SIMPLEX, 0.14, 2, world_seed + 211 + k * 13)
		var thr: float = 0.78 - chance * 1.6
		for x in range(4, W - 4):
			if absi(x - W / 2) <= 22:
				continue
			var top: int = surface[x]
			match where:
				"surface":
					if get_tile(x, top) in [IDs.T.GRASS, IDs.T.SAND] and get_tile(x, top - 1) == IDs.T.AIR \
							and r.randf() < chance:
						set_tile_raw(x, top - 1, tid)
				"ground":
					if get_tile(x, top) in [IDs.T.GRASS, IDs.T.SAND, IDs.T.DIRT] and nz.get_noise_1d(float(x)) > thr:
						set_tile_raw(x, top, tid)
				_:
					var d0: float = 0.10 if where == "cave" else 0.50
					var d1: float = 0.50 if where == "cave" else 1.00
					for y in range(top + 3, H - 3):
						var depth: float = float(y - top) / float(H - top)
						if depth < d0 or depth > d1 or get_tile(x, y) != IDs.T.STONE:
							continue
						if nz.get_noise_2d(float(x), float(y)) > thr:
							set_tile_raw(x, y, tid)


## Насколько земля, названная автором постройки (ground), может расходиться с генератором.
const PACK_GROUND_OFF := 10


## Куда постройки файла не встают: лагерь и деревня — отрезки колонок [x0, x1).
func _pack_keepout() -> Array:
	var out: Array = [Vector2i(W / 2 - 20, W / 2 + 20)]
	if village_cell.x >= 0:
		out.append(Vector2i(village_cell.x - VILLAGE_HALF - 3, village_cell.x + VILLAGE_HALF + 4))
	return out


## Постройки файла: ASCII-рисунок построчно сверху вниз. Символ — блок из legend;
## пробел — не трогать, точка — воздух. x — сдвиг середины от центра мира (лагеря);
## place: ground — нижняя строка стоит на выровненной земле, sky — висит depth клеток
## над землёй, underground — верх на depth клеток под землёй (комната в породе).
func _place_pack_structures() -> void:
	pack_structures.clear()
	var keeper: Dictionary = WorldPack.keeper()
	var keeps: Array = keeper.get("keeps", [])
	var library: Array = keeper.get("library", [])
	for s in WorldPack.data["structures"]:
		var rows: Array = s["rows"]
		var hgt: int = rows.size()
		var wdt: int = 0
		for row in rows:
			wdt = maxi(wdt, String(row).length())
		var x0: int = W / 2 + int(s["x"]) - wdt / 2
		var rec: Dictionary = {"name": String(s["name"]), "rect": Rect2i(x0, 0, wdt, hgt), "ok": false, "why": ""}
		pack_structures.append(rec)
		# Лагерь, деревню и уже поставленные постройки не трогаем: постройка отъезжает
		# к ближнему свободному месту (деревня стоит по сиду — автор её места не знает).
		var keep: Array = _pack_keepout()
		var want: int = x0
		x0 = -1
		for d in W:
			for cand in [want + d, want - d]:
				if x0 < 0 and cand >= 3 and cand + wdt <= W - 3 and _pack_free(keep, cand, wdt):
					x0 = cand
			if x0 >= 0:
				break
		if x0 < 0:
			rec["why"] = "некуда поставить"   # i18n: нет — отчёт автору файла мира (--pack-check)
			continue
		if x0 != want:
			rec["why"] = "сдвинута на %d от лагеря, деревни или другой постройки" % (x0 - want)   # i18n: нет — отчёт автору
		rec["rect"] = Rect2i(x0, 0, wdt, hgt)
		# Автор назвал высоту земли сам (ground): мир из прежней записи помнит свою землю, а
		# генератор новой версии насыпал бы её иначе — и постройка повисла бы в воздухе.
		# Мир с другим сидом такой высоты не знает: там верим генератору (PACK_GROUND_OFF).
		var gy: int = surface[x0 + wdt / 2]
		if int(s.get("ground", 0)) > 0 and absi(int(s["ground"]) - gy) <= PACK_GROUND_OFF:
			gy = int(s["ground"])
		var bottom: int = gy - 1
		match String(s["place"]):
			"ground":
				# Выровнять землю под постройкой: ниже — подсыпать, выше — срыть.
				for x in range(x0, x0 + wdt):
					for y in range(mini(surface[x], gy), maxi(surface[x], gy) + 1):
						set_tile_raw(x, y, IDs.T.AIR if y < gy else (IDs.T.GRASS if y == gy else IDs.T.DIRT))
					surface[x] = gy
			"sky":
				bottom = gy - 1 - int(s["depth"])
			"underground":
				bottom = gy + int(s["depth"]) + hgt - 1
		var top_y: int = bottom - hgt + 1
		if top_y < 2 or bottom > H - 5:
			rec["why"] = "по высоте не влезает"   # i18n: нет — отчёт автору
			continue
		rec["rect"] = Rect2i(x0, top_y, wdt, hgt)
		var legend: Dictionary = s["legend"]
		var specs: Array = s.get("machines", [])
		# Постройка «на вырост» (keeper.library): в мире сначала только ровная площадка и её
		# сундуки — рисунок по блоку соберёт хранитель, когда придёт её время.
		var later: bool = library.has(String(s["name"]))
		rec["later"] = later
		# Машины постройки, которую держит хранитель, — часть мира: забрать нельзя, крутить и
		# настраивать можно (он вернёт, как было).
		var kept: bool = not keeper.is_empty() and (keeps.is_empty() or keeps.has(String(s["name"])))
		var chests: Array[Vector2i] = []
		var machs: Array = []
		for ry in hgt:
			var row2: String = String(rows[ry])
			for cx in row2.length():
				var ch: String = row2[cx]
				var cell: Vector2i = Vector2i(x0 + cx, top_y + ry)
				if ch == " ":
					continue
				if ch == ".":
					set_tile_raw(cell.x, cell.y, IDs.T.AIR)
					continue
				var v: int = int(legend.get(ch, -2))
				if v == -2:
					continue
				if v == -3:
					set_tile_raw(cell.x, cell.y, IDs.T.AIR)
					chests.append(cell)
					continue
				if later:
					set_tile_raw(cell.x, cell.y, IDs.T.AIR)
					continue
				if v <= WorldPack.MACHINE_BASE:
					set_tile_raw(cell.x, cell.y, IDs.T.AIR)
					machs.append([cell, specs[WorldPack.MACHINE_BASE - v]])
					continue
				set_tile_raw(cell.x, cell.y, v)
		for c in chests:
			if MachineBase.place_machine("Chest", c):
				var chest: Chest = machines[c]
				for e in s["chest"]:
					chest.receive_item(int(e[0]), int(e[1]))
		for e2 in machs:
			pack_machine_put(e2[0], e2[1], kept)
		rec["ok"] = true


## Поставить машину из рисунка постройки файла мира (WorldPack._machine_spec): клетка должна
## быть пустой; машина встаёт и получает поворот и состояние описания. Зовут генератор и
## хранитель — он чинит и строит теми же руками (KeeperPost). false — не встала.
func pack_machine_put(c: Vector2i, spec: Dictionary, kept: bool = false) -> bool:
	if machines.has(c) or get_tile_v(c) != IDs.T.AIR:
		return false
	if not MachineBase.place_machine(String(spec["kind"]), c):
		return false
	var m: MachineBase = machines[c]
	if kept:
		m.permanent = true
		m.turn_free = true
		m.kept = true
	pack_machine_apply(m, spec)
	return true


## Повернуть и настроить машину по описанию из файла мира: поворот и ключи состояния — те же,
## что машина пишет в сохранение, значения она проверяет сама (load_state). Заводной котик
## после этого стоит у пульта: лента начнётся с первой клетки.
func pack_machine_apply(m: MachineBase, spec: Dictionary) -> void:
	var d: Dictionary = m.save_state()
	d["dir"] = int(spec.get("dir", 0))
	var state: Dictionary = spec.get("state", {})
	for k in state:
		d[k] = state[k]
	m.load_state(d)
	if m.has_method("go_home"):
		m.call("go_home")
	if beams != null:
		beams.mark_dirty()
	m.queue_redraw()


## Что в машине постройки меняют игрой: точки экрана (рисуй и пиши поверх). С этим машина встаёт,
## но назад сосед его не возвращает.
const PACK_PLAY_KEYS: Array = ["dots"]


## Та ли машина стоит, что описана в файле мира: вид, поворот и названные ключи состояния.
## Остальное (горит ли лампа, где сейчас заводной котик) — её жизнь, а не настройка.
static func pack_machine_same(m: MachineBase, spec: Dictionary) -> bool:
	if m == null or not is_instance_valid(m) or String(m.kind) != String(spec.get("kind", "")):
		return false
	var steps: int = m.turn_steps if m.turn_steps > 1 else 4
	if posmod(m.dir, steps) != posmod(int(spec.get("dir", 0)), steps):
		return false
	var state: Dictionary = spec.get("state", {})
	if state.is_empty():
		return true
	var have: Dictionary = m.save_state()
	for k in state:
		if not PACK_PLAY_KEYS.has(k) and not _same_setting(have.get(k), state[k]):
			return false
	return true


static func _same_setting(a, b) -> bool:
	if b is Array:
		if not (a is Array or a is PackedByteArray or a is PackedInt32Array) or a.size() != (b as Array).size():
			return false
		for i in (b as Array).size():
			if int(a[i]) != int(b[i]):
				return false
		return true
	if b is bool:
		return a is bool and bool(a) == bool(b)
	if b is int or b is float:
		return (a is int or a is float) and is_equal_approx(float(a), float(b))
	return a is String and String(a) == String(b)


## Хранитель мира (устав — раздел keeper файла, docs/adr/0009-living-universe.md): его пост
## и сундук рядом. Пост — машина KeeperPost: она и ведёт котика-хранителя. Устава нет —
## ничего не ставится. Место: keeper.at — точная клетка (для миров, которые живут в
## сохранении), keeper.x — колонка от центра мира, иначе — у первой его постройки.
func _place_keeper() -> void:
	keeper_cell = Vector2i(-1, -1)
	var k: Dictionary = WorldPack.keeper()
	if k.is_empty():
		return
	var post: Vector2i = _keeper_spot(k)
	if post.x < 0 or not MachineBase.place_machine("KeeperPost", post):
		print("МИР: хранителю негде встать — задайте keeper.x (колонка от центра мира) или keeper.at (клетка)")
		return
	keeper_cell = post
	var box: Vector2i = post + Vector2i(1, 0)
	if MachineBase.place_machine("Chest", box):
		var chest: Chest = machines[box]
		chest.permanent = true
		# Стартовый запас — один раз: дальше блоки он добывает сам (KeeperPost._gather).
		for e in k.get("stock", []):
			Inventory.stack_into(chest.slots, int(e[0]), int(e[1]))
		(machines[post] as KeeperPost).kit_n = int(k.get("kit", 0))


## Мир пришёл из сохранения, в котором хранителя ещё не было (устав дописали в файл мира
## позже), — поставить пост сейчас. Пост на месте — ничего не делает. Зовёт хост после
## загрузки. true — пост в мире есть.
func ensure_keeper() -> bool:
	if WorldPack.keeper().is_empty():
		return false
	for c in machines:
		if machines[c] is KeeperPost:
			keeper_cell = c
			return true
	_place_keeper()
	return keeper_cell.x >= 0


## Где встать посту хранителя: две свободные клетки рядом на одном полу (пост и сундук).
## Ищет по тайлам мира, а не по рельефу генерации: мир из сохранения давно перестроен. Ищет по всей
## ширине, как и место постройкам: деревня бывает вплотную к ним, и ближе 90 клеток всё занято —
## в пределах 80 «Резиновый лес» оставался без хранителя в двух мирах из 24.
func _keeper_spot(k: Dictionary) -> Vector2i:
	var at = k.get("at")
	var want: int = W / 2 + 26
	var row: int = -1
	if at is Array and at.size() == 2:
		want = int(at[0])
		row = int(at[1])
	elif k.get("x") != null:
		want = W / 2 + int(k["x"])
	else:
		var keeps: Array = k.get("keeps", [])
		for s in pack_structures:
			if bool(s["ok"]) and (keeps.is_empty() or keeps.has(String(s["name"]))):
				want = (s["rect"] as Rect2i).position.x - 4
				break
	var keep: Array = _pack_keepout() if row < 0 else []
	for d in W:
		for x in [want - d, want + d]:
			if x < 4 or x + 1 > W - 4 or (row < 0 and not _pack_free(keep, x - 1, 4)):
				continue
			var y: int = row if row >= 0 else _keeper_floor(x)
			if y < 3 or y > H - 4:
				continue
			var post: Vector2i = Vector2i(x, y)
			var box: Vector2i = Vector2i(x + 1, y)
			if get_tile_v(post) == IDs.T.AIR and get_tile_v(box) == IDs.T.AIR and not machines.has(post) \
					and not machines.has(box) and DB.tile_solid(get_tile(x, y + 1)) and DB.tile_solid(get_tile(x + 1, y + 1)):
				return post
	return Vector2i(-1, -1)


## Клетка над верхним твёрдым блоком колонки x (−1 — колонка пустая).
func _keeper_floor(x: int) -> int:
	for y in range(3, H - 3):
		if DB.tile_solid(get_tile(x, y)):
			return y - 1
	return -1


## Пост хранителя этого мира (null — хранителя нет).
func keeper_post() -> KeeperPost:
	# Сначала живая ли: `as` над удалённой машиной в выпускной сборке — вылет игры (#1516).
	var m = machines.get(keeper_cell)
	return m if is_instance_valid(m) and m is KeeperPost else null


## Сцена игры закрыта (main.gd): её постройки и растения удалены вместе с ней, а World и UI живут и в
## меню. Ссылок на удалённое не держим: HUD спрашивал пост хранителя и за закрытой игрой — телефон
## вылетал (#1516).
func forget_scene() -> void:
	machines.clear()
	plants.clear()
	keeper_cell = Vector2i(-1, -1)


# ------------------------------------------------------------------ ПОРТ КОТОЛЁТОВ
## Порт (keeper.port файла мира, docs/adr/0009-living-universe.md § 8): площадка из плит
## мастерской (как пол лагеря), на которой котолёт уже стоит, а рядом — доска склада и сундук
## для билета. Котолёт ставит Voyage (ensure_port), площадку держит хранитель
## (KeeperPost.blueprint): плита — не товар, её он кладёт без запаса.

## Клетка котолёта порта — над серединой площадки ((-1, -1) — порта нет).
var port_cell: Vector2i = Vector2i(-1, -1)
## Клетка доски порта ((-1, -1) — доске негде встать: летать можно только даром).
var port_board: Vector2i = Vector2i(-1, -1)
## Колонок площадки слева и справа от клетки котолёта: слева — доска, сундук и проход.
const PORT_LEFT: int = 5
const PORT_RIGHT: int = 3
## Неба над площадкой расчищаем столько клеток выше носа (Voyage.SKY_NEED и запас).
const PORT_SKY: int = 14
## Из чего площадка: плита мастерской — пол лагеря. Не копается в руки и не кладётся из рюкзака.
const PORT_FLOOR: int = IDs.T.STEEL


## Поставить порт. fresh — мир только что построен генератором: землю под площадкой можно
## выровнять. Иначе мир пришёл из сохранения и давно перестроен: ровнять нельзя — порт встаёт
## только на свободное место (или точно в keeper.port.at) и трогает три клетки под котолётом.
func _place_port(fresh: bool) -> void:
	port_cell = Vector2i(-1, -1)
	port_board = Vector2i(-1, -1)
	var p: Dictionary = WorldPack.port()
	if p.is_empty():
		return
	var cell: Vector2i = _port_spot(p, fresh)
	if cell.x < 0:
		print("МИР: порту котолётов негде встать — задайте keeper.port.at (клетка котолёта)")
		return
	_port_pad(cell, fresh)
	port_cell = cell
	var desk: Vector2i = _port_desk(p, cell)
	if desk.x < 0 or not MachineBase.place_machine("Storage", desk):
		print("МИР: доске порта негде встать рядом с котолётом — задайте keeper.port.board")
		return
	var board: StorageBoard = machines[desk]
	board.permanent = true
	board.port = cell
	port_board = desk
	if MachineBase.place_machine("Chest", desk + Vector2i(1, 0)):
		(machines[desk + Vector2i(1, 0)] as Chest).permanent = true


## Мир пришёл из сохранения: порт узнаём по его доске; доски нет (порт дописали в файл мира
## позже) — ставим сейчас, ничего не ровняя. Зовёт хост после загрузки. true — порт есть.
func ensure_port() -> bool:
	port_cell = Vector2i(-1, -1)
	port_board = Vector2i(-1, -1)
	if WorldPack.port().is_empty():
		return false
	for c in machines:
		var m = machines[c]
		if m is StorageBoard and is_instance_valid(m) and (m as StorageBoard).port.x >= 0:
			port_board = c
			port_cell = (m as StorageBoard).port
			return true
	_place_port(false)
	return port_cell.x >= 0


## Клетка котолёта порта: keeper.port.at — точно; иначе колонка keeper.port.x от центра мира
## (нет — правее поста хранителя), сдвинутая к ближнему свободному месту.
func _port_spot(p: Dictionary, fresh: bool) -> Vector2i:
	var at = p.get("at")
	if at is Array and at.size() == 2:
		return Vector2i(clampi(int(at[0]), 4, W - 5), clampi(int(at[1]), Rocket.H_TILES + 2, H - 4))
	var want: int = W / 2 + 40
	if p.get("x") != null:
		want = W / 2 + int(p["x"])
	elif keeper_cell.x >= 0:
		want = keeper_cell.x + PORT_LEFT + 8
	var keep: Array = _pack_keepout()
	var span: int = PORT_LEFT + PORT_RIGHT + 1
	# Ищем по всему миру, как постройки файла: деревня стоит по сиду и бывает шире сотни
	# колонок — вместе с лагерем и постройками она закрывала всё вокруг keeper.port.x (#1143).
	for d in W:
		for cx in [want + d, want - d]:
			var x0: int = cx - PORT_LEFT
			if x0 < 4 or x0 + span > W - 4 or not _pack_free(keep, x0, span):
				continue
			# Не на посту хранителя и не на его сундуке.
			if keeper_cell.x >= 0 and keeper_cell.x + 1 >= x0 - 1 and keeper_cell.x <= x0 + span:
				continue
			var y: int = _keeper_floor(cx)
			if y < Rocket.H_TILES + PORT_SKY or y > H - 5 or _port_wet(x0, span, y):
				continue
			if not fresh and not _port_clear(Vector2i(cx, y)):
				continue
			return Vector2i(cx, y)
	return Vector2i(-1, -1)


## Вода или лава на площадке — порт туда не встаёт.
func _port_wet(x0: int, span: int, y: int) -> bool:
	for x in range(x0, x0 + span):
		for yy in [y, y + 1]:
			if DB.is_liquid(get_tile(x, yy)):
				return true
	return false


## Свободно ли место под котолёт в перестроенном мире: твёрдый пол в три клетки, над ним
## воздух на высоту котолёта и ни одной постройки игрока.
func _port_clear(c: Vector2i) -> bool:
	for dx in [-1, 0, 1]:
		if not DB.tile_solid(get_tile(c.x + dx, c.y + 1)):
			return false
		for dy in range(0, Rocket.H_TILES + 1):
			var at: Vector2i = Vector2i(c.x + dx, c.y - dy)
			if get_tile_v(at) != IDs.T.AIR or machines.has(at):
				return false
	return true


## Площадка под котолётом. Новый мир: девять колонок выровнены, верх — плиты, небо над
## ними чисто. Перестроенный мир: только три клетки пола под котолётом и место корпуса.
func _port_pad(c: Vector2i, fresh: bool) -> void:
	var gy: int = c.y + 1
	if not fresh:
		for dx in [-1, 0, 1]:
			if not DB.tile_solid(get_tile(c.x + dx, gy)):
				set_tile(c.x + dx, gy, PORT_FLOOR)
			for dy in range(0, Rocket.H_TILES + 1):
				var at: Vector2i = Vector2i(c.x + dx, c.y - dy)
				if at.y >= 0 and get_tile_v(at) != IDs.T.AIR and not machines.has(at):
					set_tile(at.x, at.y, IDs.T.AIR)
		return
	for x in range(c.x - PORT_LEFT, c.x + PORT_RIGHT + 1):
		for y in range(maxi(2, gy - Rocket.H_TILES - PORT_SKY), gy):
			if get_tile(x, y) != IDs.T.AIR:
				set_tile_raw(x, y, IDs.T.AIR)
		set_tile_raw(x, gy, PORT_FLOOR)
		# Под площадкой пусто (склон, пещера у поверхности) — подсыпать до твёрдого.
		var y2: int = gy + 1
		while y2 < H - 3 and not DB.tile_solid(get_tile(x, y2)) and y2 < gy + 12:
			set_tile_raw(x, y2, IDs.T.DIRT)
			y2 += 1
		if x < surface.size():
			surface[x] = gy


## Где встать доске порта (сундук — справа от неё): keeper.port.board — точно; иначе слева от
## котолёта, а занято — справа. Две свободные клетки на твёрдом полу.
func _port_desk(p: Dictionary, c: Vector2i) -> Vector2i:
	var b = p.get("board")
	if b is Array and b.size() == 2:
		var exact: Vector2i = Vector2i(int(b[0]), int(b[1]))
		return exact if _desk_free(exact) else Vector2i(-1, -1)
	for off in [-4, -5, 3, 4, -6, 5, -7, 6]:
		for dy in [0, -1, 1, -2, 2]:
			var desk: Vector2i = Vector2i(c.x + off, c.y + dy)
			if _desk_free(desk):
				return desk
	return Vector2i(-1, -1)


func _desk_free(desk: Vector2i) -> bool:
	if desk.x < 3 or desk.x + 1 > W - 4 or desk.y < 3 or desk.y > H - 4:
		return false
	for dx in [0, 1]:
		var at: Vector2i = desk + Vector2i(dx, 0)
		if get_tile_v(at) != IDs.T.AIR or machines.has(at) or not DB.tile_solid(get_tile(at.x, at.y + 1)):
			return false
	return true


func _pack_free(keep: Array, x0: int, wdt: int) -> bool:
	for z in keep:
		if x0 < int(z.y) and x0 + wdt > int(z.x):
			return false
	for s in pack_structures:
		if bool(s["ok"]):
			var r: Rect2i = s["rect"]
			if x0 < r.end.x + 2 and x0 + wdt > r.position.x - 2:
				return false
	return true


## Сундук лагеря высадки: левый край площадки. Справа от центра — коридор
## сценариев (bx+1…bx+17): сундук там сносился бы вместе с полом и ронял ядро
## под ноги. Терминал базы — cx+6, его E сундук не перехватывает. Внутри —
## стартовый набор и Радужное ядро (ADR-005 § 6.3). Разобрать нельзя.
func _place_camp_chest(cx: int, base: int) -> void:
	var cell: Vector2i = Vector2i(cx - 10, base - 1)
	if get_tile(cell.x, cell.y) != IDs.T.AIR:
		set_tile_raw(cell.x, cell.y, IDs.T.AIR)
	if not MachineBase.place_machine("Chest", cell):
		return
	var chest: Chest = machines[cell]
	chest.permanent = true
	chest.receive_item(IDs.I.LAMP, 3)
	chest.receive_item(IDs.I.COAL, 8)
	chest.receive_item(IDs.I.RAINBOW_CORE, 1)
	camp_chest_cell = cell


# ------------------------------------------------------------ ВОДА

## Обнуляет состояние воды: мир сухой, очередь пересчёта пуста.
func _reset_fluid() -> void:
	fluid = PackedByteArray()
	fluid.resize(W * H)
	fluid.fill(0)
	_water_px.resize(W * H)
	_water_px.fill(0)
	_water_rows.clear()
	_fluid_queued = PackedByteArray()
	_fluid_queued.resize(W * H)
	_fluid_queued.fill(0)
	_fluid_queue = PackedInt32Array()
	_fluid_timer = 0.0
	fluid_ticks = 0
	fluid_steps = 0
	fluid_scan_cells = 0
	fluid_tick_us = 0
	fluid_tick_us_max = 0
	fluid_scan_tick_max = 0


## Заливает уровни воды по готовому миру: каждая клетка с водой полная.
## Клетки, под которыми пустота (вода висит в воздухе), помечаем на пересчёт —
## они должны стечь вниз.
func _init_fluid_from_tiles() -> void:
	_reset_fluid()
	for y in range(H):
		var row: int = y * W
		for x in range(W):
			if tiles[row + x] != IDs.T.WATER:
				continue
			fluid[row + x] = FLUID_MAX
			_water_px[row + x] = TILE
			var below: int = get_tile(x, y + 1)
			if below != IDs.T.WATER and not DB.tile_solid(below):
				_fluid_mark(row + x)


## Уровень воды в клетке (0 — сухо).
func fluid_level(c: Vector2i) -> int:
	if c.x < 0 or c.x >= W or c.y < 0 or c.y >= H:
		return 0
	return int(fluid[c.y * W + c.x])


## Наливает в клетку ровно lvl порций воды (0 — осушить). Клетка должна быть
## проходимой для воды (воздух или вода). Для сценариев и будущих вёдер/насосов.
func set_fluid(c: Vector2i, lvl: int) -> void:
	if c.x < 0 or c.x >= W or c.y < 0 or c.y >= H:
		return
	var idx: int = c.y * W + c.x
	var t: int = tiles[idx]
	if t != IDs.T.AIR and t != IDs.T.WATER:
		return
	fluid[idx] = clampi(lvl, 0, FLUID_MAX)
	_set_fluid_cell(c.x, c.y)
	_fluid_mark(idx)
	_fluid_mark_cell(c.x - 1, c.y)
	_fluid_mark_cell(c.x + 1, c.y)
	_fluid_mark_cell(c.x, c.y - 1)
	_fluid_mark_cell(c.x, c.y + 1)


## Убрать всю воду из клеток cells одним ходом, очередь пересчёта не будится: атомная волна
## поднимает пруд и тут же кладёт воду на дно воронки через set_fluid (Blast._lift_pond).
func lift_fluid(cells: Dictionary[Vector2i, int]) -> void:
	for c: Vector2i in cells:
		fluid[c.y * W + c.x] = 0
		_set_fluid_cell(c.x, c.y)


## Зачерпнуть ведром: забрать amount порций воды из клетки c и соседних с ней по воде (не
## дальше FLUID_SCOOP_CELLS клеток заливки). Воды рядом меньше — не берём ничего. Возвращает,
## сколько взято (0 или amount). Считает хост.
const FLUID_SCOOP_CELLS: int = 24


func scoop_fluid(c: Vector2i, amount: int) -> int:
	if not in_bounds(c.x, c.y) or fluid[c.y * W + c.x] <= 0 or amount <= 0:
		return 0
	var order: Array[Vector2i] = [c]
	var seen: Dictionary = {c: true}
	var head: int = 0
	var have: int = 0
	while head < order.size() and order.size() <= FLUID_SCOOP_CELLS:
		var at: Vector2i = order[head]
		head += 1
		have += int(fluid[at.y * W + at.x])
		for d in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
			var n: Vector2i = at + d
			if seen.has(n) or not in_bounds(n.x, n.y) or fluid[n.y * W + n.x] <= 0:
				continue
			seen[n] = true
			order.append(n)
	if have < amount:
		return 0
	# Ведро черпает с поверхности: сначала верхние клетки, из равных — ближние к курсору.
	order.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		if a.y != b.y:
			return a.y < b.y
		return absi(a.x - c.x) < absi(b.x - c.x))
	var left: int = amount
	for at in order:
		if left <= 0:
			break
		var i: int = at.y * W + at.x
		var take: int = mini(left, int(fluid[i]))
		if take <= 0:
			continue
		fluid[i] = int(fluid[i]) - take
		left -= take
		_set_fluid_cell(at.x, at.y)
		_fluid_mark(i)
		for d in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
			_fluid_mark_cell(at.x + d.x, at.y + d.y)
	return amount


## Вылить ведро: amount порций воды в клетку c (воздух или вода); что не влезло — расходится
## по соседним клеткам. Возвращает, сколько вылито. Считает хост.
func pour_fluid(c: Vector2i, amount: int) -> int:
	if not in_bounds(c.x, c.y) or amount <= 0:
		return 0
	var i: int = c.y * W + c.x
	if not _fluid_open(tiles[i]) or machines.has(c):
		return 0
	var add: int = mini(amount, FLUID_MAX - int(fluid[i]))
	if add > 0:
		fluid[i] = int(fluid[i]) + add
		_set_fluid_cell(c.x, c.y)
		_fluid_mark(i)
		for d in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
			_fluid_mark_cell(c.x + d.x, c.y + d.y)
	if amount - add > 0:
		_displace_fluid(c.x, c.y, amount - add)
	_quench_poured(c)   # вылили на лаву — она отвечает сразу (#1035)
	return amount


## Ставит клетку в очередь на пересчёт воды.
func _fluid_mark(idx: int) -> void:
	if idx < 0 or idx >= fluid.size():
		return
	if _fluid_queued[idx] != 0:
		return
	_fluid_queued[idx] = 1
	_fluid_queue.append(idx)


## Ставит клетку в очередь на пересчёт воды (по координатам).
func _fluid_mark_cell(x: int, y: int) -> void:
	if x < 0 or x >= W or y < 0 or y >= H:
		return
	_fluid_mark(y * W + x)


func _process(delta: float) -> void:
	if Blast.busy():
		return   # взрыв считается по кадрам: пруд поднят, рельеф на полпути — воду и краску не трогаем
	_paint_clock += delta
	_tick_blast_paint()
	_graves_fall()    # могилки над выкопанной ямой: работа только при смене твёрдости клеток
	_explore_tick()   # туман войны (#59): работа только при смене клетки героя
	_defense_tick(delta)   # оборона (#31): шлюзы и решётки, раз в 0.1 с
	_beams_tick()     # луч (#164): не чаще раза в кадр, только если мир изменился
	_lava_timer += delta
	if _lava_timer >= LAVA_STEP:
		_lava_timer = 0.0
		_lava_tick()
	_fluid_timer += delta
	if _fluid_timer < FLUID_STEP:
		_flush_water_rows()
		return
	_fluid_timer = 0.0
	_fluid_tick()


## Шаг симуляции воды: пересчитывает клетки, которые изменились или рядом с
## которыми что-то изменилось. Очередь обычно пуста — вода стоит смирно,
## пока игрок не выкопает яму.
func _fluid_tick() -> void:
	# СЕТЬ (ADR-002, D5): вода считается только на хосте.
	if not Net.is_authority() or _fluid_queue.is_empty():
		_flush_water_rows()
		return
	var t0: int = Time.get_ticks_usec()
	var scan0: int = fluid_scan_cells
	var batch: PackedInt32Array = _fluid_queue
	_fluid_queue = PackedInt32Array()
	var moved: PackedInt32Array = PackedInt32Array()
	var leveled: Dictionary = {}
	for i in batch.size():
		var idx: int = batch[i]
		_fluid_queued[idx] = 0
		# Стенки нужны луже на суше, но не воде на воде (#1542).
		if idx + W < fluid.size() and fluid[idx] >= FLUID_VISIBLE and _fluid_supported(idx + W):
			_level_surface(idx, leveled, moved)
		if idx >= W and fluid[idx] > 0 and fluid[idx] < FLUID_MAX and _fluid_open(tiles[idx - W]):
			_drain_film(idx, moved)
		if _fluid_step_cell(idx):
			moved.append(idx)
	fluid_steps += batch.size()
	# Изменилась клетка — пересчитать и её, и соседей: вода могла прийти
	# или уйти, и их уровни теперь другие.
	for i in moved.size():
		var idx: int = moved[i]
		_fluid_mark(idx)
		var x: int = idx % W
		var y: int = int(idx / W)
		_fluid_mark_cell(x - 1, y)
		_fluid_mark_cell(x + 1, y)
		_fluid_mark_cell(x, y - 1)
		_fluid_mark_cell(x, y + 1)
	_flush_water_rows()
	var dt: int = Time.get_ticks_usec() - t0
	fluid_ticks += 1
	fluid_tick_us += dt
	fluid_tick_us_max = maxi(fluid_tick_us_max, dt)
	fluid_scan_tick_max = maxi(fluid_scan_tick_max, fluid_scan_cells - scan0)


## Над сплошной водой у всех столбцов общий напор. Разливаем верхний слой
## до берегов, даже если стенок над ними уже нет. Не выходим на сухую землю
## и не перескакиваем через блок. Обрабатываем полосу один раз за такт.
func _level_surface(idx: int, leveled: Dictionary, moved: PackedInt32Array) -> void:
	var x: int = idx % W
	if leveled.has(idx) or not _surface_drop(idx, x, 1):
		return
	var first: int = idx
	var end: int = idx + 1
	while first > idx - x and _on_surface(first - 1):
		first -= 1
	while end < idx - x + W and _on_surface(end):
		end += 1
	var total: int = 0
	var low: int = FLUID_MAX
	var high: int = 0
	for i in range(first, end):
		leveled[i] = true
		total += fluid[i]
		low = mini(low, fluid[i])
		high = maxi(high, fluid[i])
	fluid_scan_cells += end - first
	if high - low <= 1:
		return   # неделимый остаток не гоняем туда-сюда
	var share: int = total / (end - first)
	var extra: int = total % (end - first)
	var carry: int = (end - first) / 2
	for i in range(first, end):
		# Остаток распределяем через равные интервалы, без уклона к левому берегу.
		carry += extra
		var next: int = share
		if carry >= end - first:
			carry -= end - first
			next += 1
		if fluid[i] != next:
			fluid[i] = next
			_set_fluid_cell(i % W, i / W)
			moved.append(i)


func _surface_drop(i: int, x: int, step: int) -> bool:
	return (x > 0 and fluid[i - 1] + step <= fluid[i] and _over_water(i - 1)) \
			or (x + 1 < W and fluid[i + 1] + step <= fluid[i] and _over_water(i + 1))


func _over_water(i: int) -> bool:
	return fluid[i + W] == FLUID_MAX and _fluid_open(tiles[i])


## Вытесненное над поставленным вровень с водой блоком тоже делим, но
## только пока оно там есть: через сухой островок связи уже нет.
func _on_surface(i: int) -> bool:
	return _over_water(i) or (fluid[i] > 0 and not _fluid_open(tiles[i + W]))


## Ведро забрало часть воды или на дне убрали блок. До возникшей низины
## стекает даже тонкая плёнка у другого берега, но только по полной воде.
func _drain_film(idx: int, moved: PackedInt32Array) -> void:
	var row: int = idx - idx % W - W
	for d in [-1, 1]:
		var i: int = idx - W + d
		while i >= row and i < row + W and _over_water(i):
			fluid_scan_cells += 1
			if fluid[i] == 1:
				fluid[i] = 0
				fluid[idx] += 1
				_set_fluid_cell(i % W, i / W)
				_set_fluid_cell(idx % W, idx / W)
				moved.append(i)
				moved.append(idx)
				if fluid[idx] == FLUID_MAX:
					return
			i += d


## Один шаг воды в клетке: сначала вниз, потом в стороны.
## Возвращает true, если уровень в клетке изменился.
##
## Вниз вода падает целиком, если под ней место. В стороны — по одной порции:
##   * к обрыву: под соседом есть куда стечь (пусто или неполная вода), а сам
##     сосед ниже нас. Сосед тут же стечёт вниз — туда-обратно не бывает;
##   * по ровному — только внутри ямы: в этом ряду слева и справа стоят
##     стенки, а пол до них не обрывается (см. _fluid_scan_side). Иначе озеро
##     растечётся тонкой плёнкой по всей ровной земле вокруг себя. В яме вода отдаёт соседу, который
##     ниже на две порции, или ниже на одну, если за ним есть клетка ещё
##     ниже: так дно заливается ровно (разброс не больше порции), а не лесенкой.
## Одна порция — плёнка, её не видно; по ровному она стоит на месте и
## сползает, только если в той же яме есть куда стечь вниз.
## На сухую клетку твёрдого дна лужа шагает, только если её воды хватит на
## видимый слой и после шага (см. _fluid_may_spread, #147): малая порция в
## широкой яме стоит компактной видимой лужей, а не плёнкой по всему дну.
func _fluid_step_cell(idx: int) -> bool:
	var lvl: int = fluid[idx]
	if lvl <= 0:
		return false
	var x: int = idx % W
	var y: int = int(idx / W)
	# --- вниз ---
	if y + 1 < H:
		var below: int = idx + W
		if _fluid_open(tiles[below]):
			var space: int = FLUID_MAX - fluid[below]
			if space > 0:
				var give: int = mini(lvl, space)
				fluid[idx] = lvl - give
				fluid[below] = fluid[below] + give
				_set_fluid_cell(x, y)
				_set_fluid_cell(x, y + 1)
				return true
	# --- вбок ---
	# Растекается только вода, стоящая на опоре (твёрдое или полная вода):
	# та, под которой есть место, утекает вниз (см. выше).
	if y + 1 >= H or not _fluid_supported(idx + W):
		return false
	# Уровни соседей; -1 — туда вода не течёт (стенка, постройка, край мира).
	var nl: int = fluid[idx - 1] if x > 0 and _fluid_open(tiles[idx - 1]) else -1
	var nr: int = fluid[idx + 1] if x + 1 < W and _fluid_open(tiles[idx + 1]) else -1
	var lower_l: bool = nl >= 0 and lvl > nl
	var lower_r: bool = nr >= 0 and lvl > nr
	# К обрыву.
	if lower_l and not _fluid_supported(idx - 1 + W):
		_fluid_move_side(idx, idx - 1, x, x - 1, y)
		return true
	if lower_r and not _fluid_supported(idx + 1 + W):
		_fluid_move_side(idx, idx + 1, x, x + 1, y)
		return true
	# По ровному: сосед ниже, и мы в яме. Плёнка (1 порция) по ровному
	# течёт, только если в этой яме дальше есть ямка в дне — стечь туда.
	if not (lower_l or lower_r):
		return false
	var sl: int = _fluid_scan_side(x, y, -1, nl, lvl - 2)
	if sl < 0:
		return false
	var sr: int = _fluid_scan_side(x, y, 1, nr, lvl - 2)
	if sr < 0:
		return false
	var go_l: bool = lower_l and (lvl >= nl + 2 or sl >= 1) and _fluid_may_spread(idx, idx - 1, nl, sl)
	var go_r: bool = lower_r and (lvl >= nr + 2 or sr >= 1) and _fluid_may_spread(idx, idx + 1, nr, sr)
	if go_l and not (go_r and lvl >= nr + 2 and lvl < nl + 2):
		_fluid_move_side(idx, idx - 1, x, x - 1, y)
		return true
	if go_r:
		_fluid_move_side(idx, idx + 1, x, x + 1, y)
		return true
	return false


## Можно ли луже по ровному дну ямы шагнуть из клетки idx в соседнюю n
## (уровень nlvl, итог сканирования в ту сторону — s). Ограничивает растекание
## количество воды, а не ширина ямы (#147):
##   * в мокрую клетку и к ямке в дне (s == 2) — всегда: внутри лужи вода
##     выравнивается, а к самой низкой точке впадины стекает даже плёнка;
##   * на сухую клетку над водой (полная вода — пол) — всегда: тонкий слой на
##     поверхности озера сливается с ним и выглядит ровной гладью;
##   * на сухую клетку твёрдого дна — только если воды в луже (связный ряд
##     мокрых клеток вокруг idx) хватит на видимый слой и после шага:
##     объём ≥ FLUID_VISIBLE × (длина + 1). Иначе лужа стоит компактно, а не
##     растекается плёнкой по 1 порции. Воды достаточно — лужа шагает дальше
##     и наполняет яму любой ширины до FLUID_SCAN.
func _fluid_may_spread(idx: int, n: int, nlvl: int, s: int) -> bool:
	if nlvl > 0 or s == 2:
		return true
	if _fluid_open(tiles[n + W]):
		return true
	var vol: int = fluid[idx]
	var cells: int = 1
	for d in [-1, 1]:
		var i: int = idx
		var cx: int = idx % W
		for k in FLUID_SCAN:
			i += d
			cx += d
			if cx < 0 or cx >= W:
				break
			fluid_scan_cells += 1
			if fluid[i] == 0 or not _fluid_open(tiles[i]):
				break
			vol += fluid[i]
			cells += 1
	return vol >= FLUID_VISIBLE * (cells + 1)


## Перелить одну порцию вбок: из клетки idx в соседнюю n.
func _fluid_move_side(idx: int, n: int, x: int, nx: int, y: int) -> void:
	fluid[idx] = fluid[idx] - 1
	fluid[n] = fluid[n] + 1
	_set_fluid_cell(x, y)
	_set_fluid_cell(nx, y)


## Может ли вода стоять в клетке с таким тайлом (воздух или вода).
func _fluid_open(t: int) -> bool:
	return t == IDs.T.AIR or t == IDs.T.WATER


## Держит ли клетка воду над собой: твёрдое, постройка или полная вода.
func _fluid_supported(i: int) -> bool:
	return not _fluid_open(tiles[i]) or fluid[i] >= FLUID_MAX


## Просматривает ряд y от клетки x в сторону d — ищет стенку ямы.
## Стенка — любая клетка, куда вода не течёт, или край мира. Под рядом смотрим
## пол: клетка без опоры (пусто или неполная вода) — дыра в полу. Узкая дыра
## (не шире FLUID_GAP) — ямка в дне: яму она не открывает, вода стечёт в неё.
## Широкая — разрыв: площадка кончилась, это не яма (#70).
## Возвращает:
##   -1 — до стенки разрыв в полу или стенки нет ближе FLUID_SCAN клеток:
##        это ровная земля, а не яма;
##    2 — стенка есть, и за соседом (уровень nlvl) по ровному или под горку
##        лежит ямка в дне — самая низкая точка, вода стекает туда (#147);
##    1 — стенка есть, и за соседом по ровному или под горку лежит клетка
##        не выше low — воде есть куда «скатиться»;
##    0 — стенка есть, а ниже ничего нет.
func _fluid_scan_side(x: int, y: int, d: int, nlvl: int, low: int) -> int:
	if y + 1 >= H:
		return 0   # нижний ряд мира: под ним бедрок, пол сплошной
	var row: int = y * W
	var cx: int = x
	var state: int = 0  # 0 — ищем низину, 1 — нашли клетку не выше low, 2 — путь закрыт горкой, 3 — нашли ямку
	var gap: int = 0    # клеток подряд без опоры под рядом
	for k in FLUID_SCAN:
		cx += d
		if cx < 0 or cx >= W:
			return _fluid_scan_result(state)
		fluid_scan_cells += 1
		var i: int = row + cx
		var t: int = tiles[i]
		if t != IDs.T.AIR and t != IDs.T.WATER:
			return _fluid_scan_result(state)
		var bt: int = tiles[i + W]
		var hole: bool = (bt == IDs.T.AIR or bt == IDs.T.WATER) and fluid[i + W] < FLUID_MAX
		if hole:
			gap += 1
			if gap > FLUID_GAP:
				return -1
		else:
			gap = 0
		if k > 0 and (state == 0 or state == 1):
			# Низину нашли — смотрим дальше, нет ли за ней ямки (пока не горка).
			var f: int = fluid[i]
			if hole:
				state = 3
			elif f <= low:
				state = 1
			elif f > nlvl:
				state = 2 if state == 0 else 4   # 4 — низина есть, к ямке не пройти
	return -1


## Итог _fluid_scan_side по состоянию поиска низины.
func _fluid_scan_result(state: int) -> int:
	match state:
		3:
			return 2
		1, 4:
			return 1
	return 0


## Заперт ли ряд y вокруг клетки x стенками с обеих сторон — стоит ли вода
## в яме, а не на ровной земле (см. _fluid_scan_side).
func _fluid_bounded(x: int, y: int) -> bool:
	return _fluid_scan_side(x, y, -1, 0, -1) >= 0 and _fluid_scan_side(x, y, 1, 0, -1) >= 0


## Сколько клеток ждут пересчёта воды (0 — вода успокоилась).
func fluid_pending() -> int:
	return _fluid_queue.size()


## Обновляет тайл и картинку клетки по текущему уровню воды.
# ------------------------------------------------------------ ЛАВА
func _init_lava_from_tiles() -> void:
	lava = PackedByteArray()
	lava.resize(W * H)
	lava.fill(0)
	_lava_queued = PackedByteArray()
	_lava_queued.resize(W * H)
	_lava_queued.fill(0)
	_lava_queue = PackedInt32Array()
	for i in tiles.size():
		if tiles[i] == IDs.T.LAVA:
			lava[i] = LAVA_MAX


func _lava_mark(idx: int) -> void:
	if idx < 0 or idx >= _lava_queued.size() or _lava_queued[idx] != 0:
		return
	_lava_queued[idx] = 1
	_lava_queue.append(idx)


## Клетка и соседи — в очередь лавы (только те, где лава есть).
func _lava_mark_around(x: int, y: int) -> void:
	if lava.size() != W * H:
		return
	for d in [Vector2i.ZERO, Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
		var c: Vector2i = Vector2i(x, y) + d
		if c.x < 0 or c.x >= W or c.y < 0 or c.y >= H:
			continue
		var i: int = c.y * W + c.x
		if tiles[i] == IDs.T.LAVA:
			_lava_mark(i)


# --- Пар у лавы (#967, п. 4; docs/adr/0001-core-loop.md, § 4.11): лава стала твёрдой
# клеткой — над ней клубы пара и «пш-ш». Клетку у клиента меняет тот же set_tile, что у хоста
# (net_apply_tiles), поэтому пар видят все, а новых сообщений в сети нет.
## Сколько клеток лавы стало твёрдыми; сколько из них шипели вслух — рядом с камерой и не
## сверх пачки; у скольких звук в самом деле запущен (сценарии).
var lava_hisses: int = 0
var lava_hiss_heard: int = 0
var lava_hiss_sounds: int = 0
## Море лавы, остывающее разом, не шипит сотней голосов: за LAVA_HISS_FRAMES кадров физики
## (0,15 с) вслух шипят и парят не больше LAVA_HISS_BURST клеток, остальные твердеют молча.
## Счёт идёт по кадрам, а не по времени игры: в мастерской время стоит, а лава шипит.
const LAVA_HISS_FRAMES: int = 9
const LAVA_HISS_BURST: int = 3
var _hiss_from: int = -1000000
var _hiss_n: int = 0


func lava_hiss(c: Vector2i) -> void:
	lava_hisses += 1
	var at: Vector2 = cell_to_world(c)
	# Серверу без окна и далеко от камеры шипеть некому: ни пара, ни звука; в пачку такая
	# клетка не идёт — дальнее море не глушит блок, поставленный в лаву под лапами.
	if Net.no_view or not Sfx.in_earshot(at):
		return
	var now: int = Engine.get_physics_frames()
	if now - _hiss_from >= LAVA_HISS_FRAMES:
		_hiss_from = now
		_hiss_n = 0
	_hiss_n += 1
	if _hiss_n > LAVA_HISS_BURST:
		return
	lava_hiss_heard += 1
	UI.spawn_lava_steam(c)
	# «Пш-ш»: тон чуть гуляет — две клетки подряд не шипят одинаково. Чаще, чем раз в
	# Sfx.GAP_MS, голос не тратится.
	if Sfx.play_at("lava_hiss", at, -6.0, randf_range(0.9, 1.12)):
		lava_hiss_sounds += 1


func lava_level(c: Vector2i) -> int:
	if c.x < 0 or c.x >= W or c.y < 0 or c.y >= H or lava.size() != W * H:
		return 0
	return int(lava[c.y * W + c.x])


## Редактор карты: в клетке c с лавой — ровно lvl порций (отмена возвращает и неполную лаву).
func set_lava_level(c: Vector2i, lvl: int) -> void:
	if not in_bounds(c.x, c.y) or lava.size() != W * H or get_tile(c.x, c.y) != IDs.T.LAVA:
		return
	var idx: int = c.y * W + c.x
	lava[idx] = clampi(lvl, 1, LAVA_MAX)
	_lava_mark(idx)


## Сколько порций воды ушло паром, остужая лаву (сценарии).
var water_boiled: int = 0
## Дальше стольких клеток лавы от места встречи вода не достаёт.
const QUENCH_SCAN: int = 48


## Вода в клетке wc встретила лаву в клетке lc (#1035; ADR-001, § 4.11): лава застывает
## камнем — по клетке на каждые Balance.LAVA_QUENCH_WATER порций воды, — а эта вода уходит
## паром. Вода растекается по лаве: сначала застывает ряд клетки lc (ближние раньше), потом
## то, что ниже. Лавы меньше, чем хватило бы воды, — лишняя вода остаётся; меньше видимого
## слоя не остаётся — последние капли испаряются тоже. Прежде вода оставалась целой, и одним
## ведром мостили лавовое море любой ширины. Считает хост.
func _quench(lc: Vector2i, wc: Vector2i) -> void:
	var can: int = 1
	var have: int = 0
	var wi: int = wc.y * W + wc.x
	if fluid.size() == W * H and in_bounds(wc.x, wc.y):
		have = int(fluid[wi])
		can = maxi(1, have / maxi(1, Balance.LAVA_QUENCH_WATER))
	# Лава, связная с клеткой встречи: обход в ширину, не дальше QUENCH_SCAN клеток.
	var found: Array[Vector2i] = [lc]
	var seen: Dictionary = {lc: true}
	var head: int = 0
	while head < found.size() and found.size() < QUENCH_SCAN:
		var at: Vector2i = found[head]
		head += 1
		for d in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = at + d
			if seen.has(n) or get_tile(n.x, n.y) != IDs.T.LAVA:
				continue
			seen[n] = true
			found.append(n)
	found.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var ay: int = absi(a.y - lc.y)
		var by: int = absi(b.y - lc.y)
		if ay != by:
			return ay < by
		var ax: int = absi(a.x - lc.x)
		var bx: int = absi(b.x - lc.x)
		if ax != bx:
			return ax < bx
		return a.x < b.x)
	var cells: int = mini(can, found.size())
	if have > 0:
		var used: int = mini(have, cells * Balance.LAVA_QUENCH_WATER)
		if have - used < FLUID_VISIBLE:
			used = have
		fluid[wi] = have - used
		water_boiled += used
		_set_fluid_cell(wc.x, wc.y)
		_fluid_mark(wi)
		for d in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
			_fluid_mark_cell(wc.x + d.x, wc.y + d.y)
	for k in cells:
		var c: Vector2i = found[k]
		lava[c.y * W + c.x] = 0
		set_tile(c.x, c.y, IDs.T.STONE)


## Вода только что налита в клетку c (ведро): лава рядом отвечает сразу, а не через шаг лавы —
## пока вода не растеклась, её хватает на положенное число клеток. Считает хост.
func _quench_poured(c: Vector2i) -> void:
	if not Net.is_authority() or lava.size() != W * H or get_tile(c.x, c.y) != IDs.T.WATER:
		return
	for d in [Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1)]:
		var n: Vector2i = c + d
		if get_tile(n.x, n.y) == IDs.T.LAVA and get_tile(c.x, c.y) == IDs.T.WATER:
			_quench(n, c)


func _lava_tick() -> void:
	if not Net.is_authority() or _lava_queue.is_empty():
		return
	lava_ticks += 1
	var batch: PackedInt32Array = _lava_queue
	_lava_queue = PackedInt32Array()
	for i in batch.size():
		_lava_queued[batch[i]] = 0
	for i in batch.size():
		_lava_step(batch[i])


func _lava_step(idx: int) -> void:
	if tiles[idx] != IDs.T.LAVA or lava[idx] == 0:
		return
	var x: int = idx % W
	var y: int = idx / W
	# Вода рядом — лава остывает и становится камнем, а вода уходит паром (#1035).
	for d in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
		if get_tile(x + d.x, y + d.y) == IDs.T.WATER:
			_quench(Vector2i(x, y), Vector2i(x + d.x, y + d.y))
			return
	var level: int = int(lava[idx])
	# Вниз — сколько влезет.
	if y + 1 < H:
		var bi: int = idx + W
		var b: int = tiles[bi]
		if b == IDs.T.AIR or (b == IDs.T.LAVA and int(lava[bi]) < LAVA_MAX):
			var have: int = int(lava[bi]) if b == IDs.T.LAVA else 0
			var mv: int = mini(level, LAVA_MAX - have)
			lava[bi] = have + mv
			level -= mv
			lava[idx] = level
			if b != IDs.T.LAVA:
				set_tile(x, y + 1, IDs.T.LAVA)
			else:
				_lava_mark(bi)
			if level == 0:
				set_tile(x, y, IDs.T.AIR)
				return
			_lava_mark(idx)
	# Вбок — вязко: по одной порции и только с перепадом ≥ 2.
	if level < 2:
		return
	var order: Array = [-1, 1] if lava_ticks % 2 == 0 else [1, -1]
	for d in order:
		if level < 2:
			break
		var nx: int = x + int(d)
		if nx < 0 or nx >= W:
			continue
		var ni: int = idx + int(d)
		var t: int = tiles[ni]
		if t != IDs.T.AIR and t != IDs.T.LAVA:
			continue
		var nl: int = int(lava[ni]) if t == IDs.T.LAVA else 0
		if nl > level - 2:
			continue
		lava[ni] = nl + 1
		level -= 1
		lava[idx] = level
		if t != IDs.T.LAVA:
			set_tile(nx, y, IDs.T.LAVA)
		else:
			_lava_mark(ni)
		_lava_mark(idx)


## Редактор карты: в клетку сейчас прибудет вытесненная вода (MapEditor._note_pushed) — мазок
## запоминает, сколько её там было. Пусто — никто не слушает.
var fluid_pushed: Callable = Callable()


## Вытеснить amount порций воды из клетки (x, y): обходом по связанной воде — сначала
## вверх — доливаем неполные клетки, а у поверхности наливаем в пустые. Объём воды
## сохраняется; уходит он, только если вокруг совсем некуда (сплошной камень).
func _displace_fluid(x: int, y: int, amount: int) -> void:
	var queue: Array[Vector2i] = [Vector2i(x, y)]
	var seen: Dictionary = {Vector2i(x, y): true}
	var guard: int = 0
	while not queue.is_empty() and amount > 0 and guard < 6000:
		guard += 1
		var c: Vector2i = queue.pop_front()
		for d in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
			var n: Vector2i = c + d
			if amount <= 0 or seen.has(n) or not in_bounds(n.x, n.y):
				continue
			seen[n] = true
			var ni: int = n.y * W + n.x
			var t: int = tiles[ni]
			if t != IDs.T.WATER and t != IDs.T.AIR:
				continue
			var room: int = FLUID_MAX - int(fluid[ni])
			if room > 0:
				var add: int = mini(room, amount)
				if fluid_pushed.is_valid():
					fluid_pushed.call(n)
				fluid[ni] = int(fluid[ni]) + add
				amount -= add
				_set_fluid_cell(n.x, n.y)
				_fluid_mark(ni)
			# Дальше идём только по воде: по сухому воздуху вода не прыгает.
			if t == IDs.T.WATER:
				queue.append(n)


func _set_fluid_cell(x: int, y: int) -> void:
	var idx: int = y * W + x
	_water_dirty(x, y)   # уровень поменялся, даже если тайл остался WATER
	if _net_track:   # СЕТЬ (ADR-002): уровень клетки — в батч хоста
		_net_mark_fluid(idx)
	# Одна порция физически остаётся воздухом; общую кромку рисуем отдельно.
	var id: int = IDs.T.WATER if fluid[idx] >= FLUID_VISIBLE else IDs.T.AIR
	var old: int = tiles[idx]
	if old == id:
		return
	tiles[idx] = id
	_lava_mark_around(x, y)   # вода пришла к лаве — лава застынет
	if tilemap:
		_set_cell_visual(x, y, id, old)


## В течение шага одна клетка может и принять, и отдать воду. Считаем
## кромку один раз по итогу, не при каждом переливе.
func _water_dirty(x: int, y: int) -> void:
	if blind:
		return
	var span: Vector2i = _water_rows.get(y, Vector2i(x, x))
	_water_rows[y] = Vector2i(mini(x, span.x), maxi(x, span.y))


## В спокойном ряду порции делятся с остатком. Общую высоту округляем один
## раз на всю гладь, а не каждый столбец отдельно. На суше одиночная плёнка
## невидима. Во время падения или перепада рисуем настоящий уровень клетки.
func _flush_water_rows() -> void:
	if _water_rows.is_empty():
		return
	for y in _water_rows:
		var span: Vector2i = _water_rows[y]
		var row: int = y * W
		var first: int = row + span.x
		var end: int = row + span.y + 1
		while first > row and fluid[first - 1] > 0:
			first -= 1
		while end < row + W and fluid[end] > 0:
			end += 1
		var i: int = first
		while i < end:
			if fluid[i] == 0 and _water_px[i] == 0:
				i += 1
				continue
			var start: int = i
			var high: int = fluid[i]
			var low: int = high
			var total: int = high
			i += 1
			if high > 0:
				while i < end and fluid[i] > 0:
					low = mini(low, fluid[i])
					high = maxi(high, fluid[i])
					total += fluid[i]
					i += 1
			var flat: int = roundi(float(TILE * total) / float(FLUID_MAX * (i - start)))
			for j in range(start, i):
				var px: int = 0
				if high - low <= 1 and high >= FLUID_VISIBLE:
					px = flat
				elif fluid[j] >= FLUID_VISIBLE:
					px = fluid[j] * TILE / FLUID_MAX
				if _water_px[j] == px:
					continue
				_water_px[j] = px
				# Сменились высота блика и глубины под ним, вплоть до предела палитры.
				var below: int = j
				for depth in DB.WATER_DEPTH + 1:
					if below >= _water_px.size() or (depth > 0 and _water_px[below] == 0):
						break
					if _fluid_open(tiles[below]):
						_draw_water_cell(below)
					below += W
	_water_rows.clear()


## Напор у низа клетки — высота непрерывного столба над этой точкой.
## Под потолком нет светлого блика. Цвет насыщается на глубине WATER_DEPTH.
func _water_variant(i: int) -> int:
	var height: int = _water_px[i]
	for d in DB.WATER_DEPTH:
		i -= W
		if i < 0 or _water_px[i] == 0:
			if d == 0 and i >= 0 and height == TILE and DB.tile_solid(tiles[i]):
				return TILE + 2
			break
		height += _water_px[i]
	return height


func _draw_water_cell(i: int) -> void:
	var at: Vector2i = Vector2i(-1, -1)
	if _water_px[i] > 0:
		at = _atlas_var[IDs.T.WATER * DB.VARIANTS + _water_variant(i)]
	tilemap.set_cell(Vector2i(i % W, i / W), 0, at)


# ------------------------------------------------------------ ДОСТУП К ТАЙЛАМ

func in_bounds(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < W and y < H


func get_tile(x: int, y: int) -> int:
	if x < 0 or x >= W:
		return IDs.T.BEDROCK
	if y < 0:
		return IDs.T.AIR
	if y >= H:
		return IDs.T.BEDROCK
	return tiles[y * W + x]


func get_tile_v(c: Vector2i) -> int:
	return get_tile(c.x, c.y)


func set_tile_raw(x: int, y: int, id: int) -> void:
	if x < 0 or x >= W or y < 0 or y >= H:
		return
	tiles[y * W + x] = id


# ------------------------------------------------------------ ОТРАСТАНИЕ РУДЫ (#174, ADR-005 § 6.4)
## Планета живая: каждый рассвет камень рядом с жилой становится той же рудой — пока
## клеток не станет столько, сколько было после генерации (ore_initial). Хлам не растёт.
## На глазах у игрока ничего не прорастает: руда растёт в тумане (explored == 0) и в
## заброшенных местах — разведанных, но там, откуда все герои дальше
## ORE_REGROW_HERO_GAP клеток. Глубже ORE_REGROW_MIN_DEPTH.
##
## Долгая игра (сервер на сорок игроков, недели): чем больше руды выкопано, тем быстрее
## она возвращается (ORE_REGROW_DEFICIT от нехватки, не меньше ORE_REGROW_RATE от
## переписи) — добыча и отрастание сходятся к равновесию, а не к пустой карте. Жилу
## выкопали целиком — рядом с ней расти нечему: тогда в глубине закладываются новые
## жилы (до ORE_REGROW_SEEDS клеток за рассвет на руду), на своей глубине.
## Выбор клеток детерминирован от world_seed + день при тех же героях и той же переписи.

## Начальная перепись: id тайла руды → клеток после генерации. Хлам не входит.
var ore_initial: Dictionary = {}
## Сколько рассветов отрастание уже отработало (load не вызывает его повторно).
var ore_regrow_dawns: int = 0

const REGROW_ORES: Array[int] = [IDs.T.COAL_ORE, IDs.T.COPPER_ORE, IDs.T.IRON_ORE, IDs.T.CRYSTAL_ORE,
		IDs.T.SULFUR_ORE]
const _REGROW_DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
## С какой доли глубины (от поверхности до дна) руда встречается — как при генерации:
## новая жила закладывается не мельче.
const REGROW_DEPTH: Dictionary = {IDs.T.COAL_ORE: 0.03, IDs.T.COPPER_ORE: 0.06, IDs.T.IRON_ORE: 0.22,
		IDs.T.CRYSTAL_ORE: 0.45, IDs.T.SULFUR_ORE: 0.55}
## Порог шума серной жилы при генерации (как 0.70 у кристалла: меньше — серы больше).
const SULFUR_NOISE: float = 0.66
## Сколько случайных клеток пробовать на одну новую жилу.
const REGROW_SEED_TRIES: int = 60


## Перепись руды по готовому миру. Зовётся в конце generate(); load_state её не трогает.
func _census_ores() -> void:
	_regrow_job = {}
	_rest_wait = {}
	_rest_added = {}
	_rest_done = false
	ore_initial.clear()
	ore_regrow_dawns = 0
	for tid in REGROW_ORES:
		ore_initial[str(tid)] = 0
	if tiles.size() != W * H:
		return
	for i in tiles.size():
		var key: String = str(tiles[i])
		if ore_initial.has(key):
			ore_initial[key] = int(ore_initial[key]) + 1


## Клеток руды tid сейчас.
func ore_count(tid: int) -> int:
	if tiles.size() != W * H:
		return 0
	return tiles.count(tid)


## Сколько клеток руды вернуть за рассвет: доля нехватки, но не меньше доли переписи —
## и не больше самой нехватки.
static func regrow_want(initial: int, have: int) -> int:
	var deficit: int = maxi(0, initial - have)
	var want: int = ceili(maxf(Balance.ORE_REGROW_RATE * float(initial), Balance.ORE_REGROW_DEFICIT * float(deficit)))
	return mini(want, deficit)


## То же за times рассветов подряд: каждый следующий считает от того, что уже выросло.
static func regrow_want_many(initial: int, have: int, times: int) -> int:
	var total: int = 0
	for k in maxi(0, times):
		var w: int = regrow_want(initial, have + total)
		if w <= 0:
			break
		total += w
	return total


## Клетки героев сейчас — рядом с ними руда не растёт (на глазах ничего не прорастает).
func _regrow_heroes() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var heroes: Array = Game.players if not Game.players.is_empty() else [Game.local_player]
	for p in heroes:
		if p != null and is_instance_valid(p):
			out.append(world_to_cell((p as Node2D).global_position))
	return out


## Клетку (x, y) сейчас никто не видит: туман — или разведано, но все герои далеко.
func _regrow_unseen(idx: int, x: int, y: int, heroes: Array[Vector2i]) -> bool:
	if explored[idx] == 0:
		return true
	var gap: int = Balance.ORE_REGROW_HERO_GAP
	for h in heroes:
		if absi(h.x - x) < gap and absi(h.y - y) < gap:
			return false
	return true


## Рассвет: вернуть руду (regrow_want). Возвращает, сколько клеток добавлено по каждой
## руде (id → n). То же, что работа рассвета по кадрам (tick_dawn_regrow), одним вызовом.
func regrow_ores(day: int) -> Dictionary:
	var added: Dictionary = {}
	if tiles.size() != W * H or explored.size() != W * H or surface.size() != W:
		return added
	if ore_initial.is_empty():
		_census_ores()
	ore_regrow_dawns += 1
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = int(world_seed) + day * 100003
	var heroes: Array[Vector2i] = _regrow_heroes()
	for tid in REGROW_ORES:
		var pool: Array[int] = []
		_regrow_scan(tid, 0, H - 3, pool, heroes)
		added[tid] = _regrow_apply(tid, pool, rng, heroes)
	return added


# ------------------------------------------------------------ РАССВЕТ В ИГРЕ (docs/cats.md)
# Отрастание руды раньше вызывали только сценарии: в игре мир не восстанавливался.
# Теперь рассвет (Game) запускает его по кусочку — сканировать весь мир за кадр
# дорого, — и сажает деревья на лугах вдали от героев.

## Работа рассвета: {day, rng, ore_i, row, pool, heroes}; пусто — нет работы.
var _regrow_job: Dictionary = {}
## Рядов мира за кадр при поиске мест для руды (весь мир — ≈ 30 кадров на руду, ≈ 2 с).
const REGROW_ROWS_PER_FRAME: int = 6


## Рассвет смены day: руда отрастёт за несколько кадров, деревья — сразу.
func start_dawn_regrow(day: int) -> void:
	if tiles.size() != W * H or explored.size() != W * H or surface.size() != W:
		return
	if ore_initial.is_empty():
		_census_ores()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = int(world_seed) + day * 100003
	_regrow_job = {"day": day, "rng": rng, "ore_i": 0, "row": 0, "pool": [] as Array[int],
			"heroes": _regrow_heroes()}
	regrow_trees(day)
	regrow_wheat(day)


## Кадр работы рассвета (зовёт Game у хоста). Тот же итог, что regrow_ores(day):
## тот же ГСЧ, та же очередь руд, те же места героев (на начало рассвета).
func tick_dawn_regrow() -> void:
	if _regrow_job.is_empty():
		return
	var job: Dictionary = _regrow_job
	var tid: int = REGROW_ORES[int(job["ore_i"])]
	var y0: int = int(job["row"])
	var y1: int = mini(H - 3, y0 + REGROW_ROWS_PER_FRAME)
	var pool: Array[int] = job["pool"]
	var heroes: Array[Vector2i] = job["heroes"]
	_regrow_scan(tid, y0, y1, pool, heroes)
	job["row"] = y1
	if y1 < H - 3:
		return
	# Работа отдыха (Away) растит руду сразу за несколько рассветов и помнит, сколько выросло.
	var times: int = int(job.get("times", 1))
	var took: int = _regrow_apply(tid, pool, job["rng"], heroes, times)
	if job.has("times"):
		_rest_added[tid] = took
	job["ore_i"] = int(job["ore_i"]) + 1
	job["row"] = 0
	job["pool"] = [] as Array[int]
	if int(job["ore_i"]) >= REGROW_ORES.size():
		ore_regrow_dawns += times
		_regrow_job = {}
		if job.has("times"):
			_rest_done = true
		_rest_start()   # отдых ждал, пока кончится обычный рассвет


## Работа рассвета ещё идёт (сценарии ждут её конца).
func dawn_regrow_busy() -> bool:
	return not _regrow_job.is_empty()


# --- Пока игрока не было (Away, docs/come-back.md): руда отрастает за пропущенные рассветы.
## Отдых ждёт своей очереди (идёт работа обычного рассвета): {times, key}; пусто — не ждёт.
var _rest_wait: Dictionary = {}
## Что выросло за отдых (руда → клеток); _rest_done — работа кончилась, итог ещё не забрали.
var _rest_added: Dictionary = {}
var _rest_done: bool = false


## Руды в мире меньше, чем было при создании: есть чему отрастать.
func ore_missing() -> bool:
	if tiles.size() != W * H or ore_initial.is_empty():
		return false
	for tid in REGROW_ORES:
		if ore_count(tid) < int(ore_initial.get(str(tid), 0)):
			return true
	return false


## Игрока не было dawns рассветов: руда отрастает за все разом — одной работой по кусочку,
## как обычный рассвет (ключ ГСЧ — key). false — отрастать нечему.
func queue_rest_regrow(dawns: int, key: int) -> bool:
	_rest_wait = {}
	_rest_added = {}
	_rest_done = false
	if dawns <= 0 or not ore_missing():
		return false
	_rest_wait = {"times": dawns, "key": key}
	if _regrow_job.is_empty():
		_rest_start()
	return true


func _rest_start() -> void:
	if _rest_wait.is_empty():
		return
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = int(world_seed) + int(_rest_wait["key"]) * 100003
	_regrow_job = {"day": int(_rest_wait["key"]), "rng": rng, "ore_i": 0, "row": 0, "pool": [] as Array[int],
			"heroes": _regrow_heroes(), "times": int(_rest_wait["times"])}
	_rest_wait = {}


## Итог отдыха, когда работа кончилась: руда → сколько клеток выросло. Отдаётся один раз;
## пока работа идёт (или её не было) — пусто.
func take_rest_regrow() -> Dictionary:
	if not _rest_done:
		return {}
	_rest_done = false
	var out: Dictionary = _rest_added
	_rest_added = {}
	return out


## Ряды y0..y1 мира: камень рядом с рудой tid, которого сейчас никто не видит, — в pool.
func _regrow_scan(tid: int, y0: int, y1: int, pool: Array[int], heroes: Array[Vector2i]) -> void:
	var min_d: int = Balance.ORE_REGROW_MIN_DEPTH
	for y in range(y0, y1):
		var row: int = y * W
		for x in range(W):
			var idx: int = row + x
			if tiles[idx] != IDs.T.STONE:
				continue
			if y - surface[x] <= min_d:
				continue
			for d in _REGROW_DIRS:
				var nx: int = x + d.x
				var ny: int = y + d.y
				if nx < 0 or ny < 0 or nx >= W or ny >= H:
					continue
				if tiles[ny * W + nx] == tid:
					if _regrow_unseen(idx, x, y, heroes):
						pool.append(idx)
					break


## Сколько руды tid вернуть и куда: сначала рядом с жилами (pool), чего не хватило —
## новыми жилами в глубине. Возвращает число новых клеток.
func _regrow_apply(tid: int, pool: Array[int], rng: RandomNumberGenerator, heroes: Array[Vector2i], times: int = 1) -> int:
	var n: int = regrow_want_many(int(ore_initial.get(str(tid), 0)), ore_count(tid), times)
	if n <= 0:
		return 0
	_regrow_shuffle(pool, rng)
	var take: int = mini(n, pool.size())
	for k in take:
		var idx: int = pool[k]
		set_tile(idx % W, int(idx / W), tid)
	var seeds: int = mini(n - take, Balance.ORE_REGROW_SEEDS * maxi(1, times))
	for s in seeds:
		var at: int = _regrow_seed_cell(tid, rng, heroes)
		if at < 0:
			break
		set_tile(at % W, int(at / W), tid)
		take += 1
	return take


## Место для новой жилы руды tid: случайный камень на её глубине, которого никто не
## видит. −1 — не нашлось за REGROW_SEED_TRIES проб.
func _regrow_seed_cell(tid: int, rng: RandomNumberGenerator, heroes: Array[Vector2i]) -> int:
	var from: float = float(REGROW_DEPTH.get(tid, 0.03))
	for attempt in REGROW_SEED_TRIES:
		var x: int = rng.randi_range(2, W - 3)
		var top: int = surface[x]
		var y_min: int = maxi(top + Balance.ORE_REGROW_MIN_DEPTH + 1, top + int(ceil(from * float(H - top))))
		if y_min >= H - 4:
			continue
		var y: int = rng.randi_range(y_min, H - 4)
		var idx: int = y * W + x
		if tiles[idx] == IDs.T.STONE and _regrow_unseen(idx, x, y, heroes):
			return idx
	return -1


## Деревья на лугах: до Balance.TREE_REGROW_PER_DAWN ростков за рассвет — новые деревья
## (сакура и яблоня, в Снегу ёлочка, в грибном лесу гриб), на нетронутой траве, не
## ближе TREE_MIN_GAP к другому растению, вдали от героев, базы и Мурграда. Росток
## растёт сам (Plant.growth). Возвращает, сколько посажено.
func regrow_trees(day: int) -> int:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = int(world_seed) ^ 0x54524545 ^ (day * 7919)
	var heroes: Array = []
	for p in Game.players:
		if p != null and is_instance_valid(p):
			heroes.append(world_to_cell(p.global_position).x)
	if heroes.is_empty() and Game.local_player != null and is_instance_valid(Game.local_player):
		heroes.append(world_to_cell(Game.local_player.global_position).x)
	var grown: int = 0
	for attempt in 80:
		if grown >= Balance.TREE_REGROW_PER_DAWN:
			break
		var x: int = rng.randi_range(3, W - 4)
		var ground: int = surface[x]
		if get_tile(x, ground) != IDs.T.GRASS or absi(x - W / 2) <= 20:
			continue
		if village_cell.x >= 0 and absi(x - village_cell.x) <= VILLAGE_HALF + 2:
			continue
		var near_hero: bool = false
		for hx in heroes:
			if absi(int(hx) - x) < Balance.TREE_REGROW_HERO_GAP:
				near_hero = true
				break
		if near_hero:
			continue
		var crowded: bool = false
		for p in plants:
			# Колоски и гнёзда пыхтунов низкие: дереву рядом с ними не тесно (ближе трёх
			# клеток не даст посадить plant_denial).
			if is_instance_valid(p) and (p as Plant).alive and not Plant.is_low((p as Plant).kind) \
					and absi(world_to_cell((p as Plant).global_position).x - x) < TREE_MIN_GAP:
				crowded = true
				break
		if crowded:
			continue
		var kind: String = Biomes.tree_swap(biome)
		if kind == "":
			# Сакура, яблоня — и изредка каучуковое дерево: в мирах старше резины оно
			# приходит и так (docs/rubber.md). Бросок один, как прежде.
			var roll: float = rng.randf()
			kind = "sakura" if roll < 0.45 else ("apple" if roll < 0.9 else "rubber")
		if plant_denial(kind, Vector2i(x, ground - 1)) != "":
			continue
		add_planted(kind, x, ground, Game.game_time)
		Game.note_planted()
		grown += 1
	return grown


## Фишер–Йейтс от ГСЧ рассветa: тот же сид и день — тот же порядок.
func _regrow_shuffle(pool: Array[int], rng: RandomNumberGenerator) -> void:
	for i in range(pool.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: int = pool[i]
		pool[i] = pool[j]
		pool[j] = tmp


## Ставит тайл и обновляет мир.
func set_tile(x: int, y: int, id: int) -> void:
	if x < 0 or x >= W or y < 0 or y >= H:
		return
	var idx: int = y * W + x
	var old: int = tiles[idx]
	tiles[idx] = id
	if lava.size() == W * H:
		if id == IDs.T.LAVA:
			if lava[idx] == 0:
				lava[idx] = LAVA_MAX
		else:
			lava[idx] = 0
		_lava_mark_around(x, y)
	# Лава стала твёрдой клеткой — остыла от воды или в неё поставили блок: пар и «пш-ш».
	if old == IDs.T.LAVA and DB.tile_solid(id):
		lava_hiss(Vector2i(x, y))
	var pushed: int = 0
	if fluid.size() == W * H:
		if id == IDs.T.WATER:
			if fluid[idx] < FLUID_VISIBLE:
				fluid[idx] = FLUID_MAX
		else:
			# Блок в воду — вода не исчезает, а вытесняется к поверхности (отзыв
			# ребёнка: «замостил блоками — и озеро пропало»). Считает хост.
			if DB.tile_solid(id) and Net.is_authority():
				pushed = int(fluid[idx])
			fluid[idx] = 0
	if pushed > 0:
		_displace_fluid(x, y, pushed)
	if id == IDs.T.WATER or old == IDs.T.WATER or _water_px[idx] != 0:
		_water_dirty(x, y)
	# Вода рядом с изменившейся клеткой могла потечь или притечь.
	_fluid_mark_cell(x, y)
	_fluid_mark_cell(x - 1, y)
	_fluid_mark_cell(x + 1, y)
	_fluid_mark_cell(x, y - 1)
	_fluid_mark_cell(x, y + 1)
	# Клетка открылась — сюда стечёт и вода с края ямки: она стоит наискосок сверху.
	if _fluid_open(id):
		_fluid_mark_cell(x - 1, y - 1)
		_fluid_mark_cell(x + 1, y - 1)
	if tilemap:
		_set_cell_visual(x, y, id, old)
	# Стройка в небе (выше рельефа генерации): миникарта дорисует её по этому списку.
	# Только смена твёрдости: вода, текущая над рельефом, список не забивает.
	if old != id and x < surface.size() and y < surface[x] and sky_changes.size() < SKY_CHANGES_MAX \
			and DB.tile_solid(old) != DB.tile_solid(id):
		sky_changes.append(idx)
	# Клетка стала твёрдой или перестала ею быть: всё, что течёт по клеткам (зоны копилок,
	# FishPail.zone), считает заново.
	if old != id and DB.tile_solid(old) != DB.tile_solid(id):
		solid_rev += 1
	_update_astar(x, y)
	_update_lights_around(x, y)
	_defense_on_set_tile(Vector2i(x, y), id)
	if beams != null and old != id:
		beams.mark_dirty()
	# Обшивка — фон, не стена. Смена тайла её не сносит: луч и коллизия её не читают.
	# Коллектор кэширует «пусто до неба» раз в 0,5 с. Столбец изменился — сразу.
	if old != id:
		_note_collector_column(x)
		# Клетка рисунка Большого дерева (#1471): двор — сразу заново; ушёл или вернулся Пушок —
		# строкой.
		if yard_area().has_point(Vector2i(x, y)):
			_yard_cell_changed()
	if _net_track:   # СЕТЬ (ADR-002): клетка — в батч хоста
		_net_mark_tile(idx)


## Атомная волна меняет карту одним ходом. Только пролом и завал меняют коллизии;
## замена породы не будит жидкости. Новая лава появляется в защищённых сухих лунках.
## paint_now = false: картинка клеток ждёт sweep_blast_paint — атомная волна перекрашивает их
## кольцом от центра вслед за фронтом, а не строками сверху вниз. Данные мира меняются сразу.
func apply_blast_cells(changes: Dictionary[Vector2i, int], paint_now: bool = true) -> void:
	if changes.is_empty():
		return
	var finished: PackedByteArray = tiles.duplicate()
	var light_changes: Array[Vector2i] = []
	var moved_edges: Array[Vector2i] = []
	var lava_cells: Array[Vector2i] = []
	var cooled: Array[Vector2i] = []
	var collector_columns: Dictionary = {}
	var paints: bool = tilemap != null and not blind
	var yard: Rect2i = yard_area()
	var touched_yard: bool = false
	var has_lava: bool = lava.size() == W * H
	# Отложенные клетки взрыва метим: клетка с соседями попадала в очередь до пяти раз.
	if paints and not paint_now and _blast_marked.size() != W * H:
		_blast_marked.resize(W * H)
	for c: Vector2i in changes:
		var idx: int = c.y * W + c.x
		var before: int = finished[idx]
		var after: int = changes[c]
		finished[idx] = after
		var moved: bool = _solid_tbl[before] != _solid_tbl[after]
		if moved:
			moved_edges.append(c)
			collector_columns[c.x] = true
			if c.x < surface.size() and c.y < surface[c.x] and sky_changes.size() < SKY_CHANGES_MAX:
				sky_changes.append(idx)
		if has_lava:
			if after == IDs.T.LAVA:
				lava[idx] = LAVA_MAX
				lava_cells.append(c)
			elif before == IDs.T.LAVA:
				# Лава застыла (атомная волна): уровень лавы снимаем, соседняя лава течёт по-новому.
				lava[idx] = 0
				cooled.append(c)
		if _tile_light_pow[before] != _tile_light_pow[after]:
			light_changes.append(c)
		if _net_track:
			_net_mark_tile(idx)
		if paints:
			if paint_now:
				_paint_now(idx)
			elif _blast_marked[idx] == 0:
				_blast_marked[idx] = 1
				_blast_deferred.append(idx)
			if moved:
				if after == IDs.T.AIR and paint_now:
					tilemap.erase_cell(c)
				for d: Vector2i in Blast.ADJACENT:
					var x: int = c.x + d.x
					var y: int = c.y + d.y
					if x < 0 or y < 0 or x >= W or y >= H:
						continue
					var edge: int = y * W + x
					if paint_now:
						_paint_now(edge)
					elif _blast_marked[edge] == 0:
						_blast_marked[edge] = 1
						_blast_deferred.append(edge)
			var span: Vector2i = _blast_decor.get(c.x, Vector2i(c.y, c.y))
			if c.y <= span.x or c.y >= span.y:
				_blast_decor[c.x] = Vector2i(mini(c.y, span.x), maxi(c.y, span.y))
		touched_yard = touched_yard or yard.has_point(c)
	tiles = finished
	if not moved_edges.is_empty():
		solid_rev += moved_edges.size()
		for c: Vector2i in moved_edges:
			_update_astar(c.x, c.y)
	if not collector_columns.is_empty():
		for m in machines.values():
			if is_instance_valid(m) and collector_columns.has(m.cell.x) and m.has_method("note_column"):
				m.note_column(m.cell.x)
	for c: Vector2i in lava_cells:
		_lava_mark_around(c.x, c.y)
	for c: Vector2i in cooled:
		_lava_mark_around(c.x, c.y)
	for c in light_changes:
		_update_lights_around(c.x, c.y)
	if beams != null:
		beams.mark_dirty()
	if touched_yard:
		_yard_cell_changed()


func _paint_now(idx: int) -> void:
	_blast_paint.append(idx)
	_blast_paint_at.append(0.0)


## Отложенные клетки взрыва — в очередь покраски по удалённости от center: клетка на
## нормированном расстоянии d (эллипс rx × ry) красится через lerp(0.055, life, d) с — тогда же,
## когда до неё доходит фронт волны (WorldFX._atom_arrival).
func sweep_blast_paint(center: Vector2i, rx: int, ry: int, life: float) -> void:
	if _blast_deferred.is_empty():
		return
	var keys := PackedInt64Array()
	keys.resize(_blast_deferred.size())
	var aspect: float = float(maxi(ry, 1)) / float(maxi(rx, 1))
	for i in _blast_deferred.size():
		var idx: int = _blast_deferred[i]
		_blast_marked[idx] = 0
		var d := Vector2(float(idx % W - center.x), float(idx / W - center.y) / aspect)
		keys[i] = (mini(int(d.length() / float(maxi(rx, 1)) * 1000000.0), 2000000) << 32) | idx
	keys.sort()
	var now: float = _paint_clock
	for key in keys:
		_blast_paint.append(key & 0xFFFFFFFF)
		_blast_paint_at.append(now + lerpf(0.055, life, minf(float(key >> 32) / 1000000.0, 1.0)))
	_blast_deferred.clear()


func blast_paint_pending() -> int:
	return _blast_paint.size() - _blast_paint_head + _blast_decor.size()


func _tick_blast_paint() -> void:
	if blast_paint_pending() == 0:
		return
	var t0: int = Time.get_ticks_usec()
	var now: float = _paint_clock
	var until: int = mini(_blast_paint.size(), _blast_paint_head + BLAST_PAINT_LIMIT)
	while _blast_paint_head < until and _blast_paint_at[_blast_paint_head] <= now:
		var idx: int = _blast_paint[_blast_paint_head]
		_blast_paint_head += 1
		# Тайл берём текущий, а не из взрыва: его уже могли выкопать или заменить.
		if _water_px[idx] == 0:
			if tiles[idx] == IDs.T.AIR:
				tilemap.erase_cell(Vector2i(idx % W, idx / W))
			else:
				_refresh_cell(idx % W, idx / W)
		if Time.get_ticks_usec() - t0 >= BLAST_PAINT_BUDGET_US:
			break
	if _blast_paint_head == _blast_paint.size():
		_blast_paint.clear()
		_blast_paint_at.clear()
		_blast_paint_head = 0
		for x: int in _blast_decor.keys():
			if Time.get_ticks_usec() - t0 >= BLAST_PAINT_BUDGET_US:
				break
			var span: Vector2i = _blast_decor[x]
			_blast_decor.erase(x)
			if decor != null:
				decor.on_column_cells(x, span.x, span.y)
	blast_paint_peak_us = maxi(blast_paint_peak_us, Time.get_ticks_usec() - t0)


func _note_collector_column(x: int) -> void:
	for m in machines.values():
		if is_instance_valid(m) and m.cell.x == x and m.has_method("note_column"):
			m.note_column(x)


func is_solid_cell(c: Vector2i) -> bool:
	return DB.tile_solid(get_tile_v(c))


func is_solid_at(p: Vector2) -> bool:
	return is_solid_cell(world_to_cell(p))


## Первая твёрдая клетка на отрезке from → to (мировые px), считая конечную; стартовая
## клетка не проверяется — луч выходит из неё. Обход по клеткам (DDA): каждая клетка, в которую
## отрезок заходит, проверяется по порядку, и за клетку цели луч не уходит. Ровно через угол
## сетки: щель между двумя твёрдыми клетками закрыта (кроме самой цели за углом: тап по клетке
## наискосок копает её), а одна твёрдая сбоку луч не останавливает — он её только касается.
## Жидкости и воздух — пусто.
## machines_block — машины тоже твёрдые (копка; трассировка видимости фантомов и маяка
## их не считает). diggable — для копки: проходимый, но ломаемый тайл (ствол, ветка)
## тоже преграда; видимости он не мешает. Нет такой — (-1, -1). Единая трассировка:
## копка мышью, тач, маяк, фантомы.
func first_solid_on_ray(from: Vector2, to: Vector2, machines_block: bool = true, diggable: bool = false) -> Vector2i:
	var c: Vector2i = world_to_cell(from)
	var b: Vector2i = world_to_cell(to)
	# Сколько границ клеток осталось пересечь по x и по y: ноль и ноль — луч в клетке цели.
	var left_x: int = absi(b.x - c.x)
	var left_y: int = absi(b.y - c.y)
	var d: Vector2 = (to - from) / float(TILE)
	var sx: int = 1 if d.x > 0.0 else -1
	var sy: int = 1 if d.y > 0.0 else -1
	# Доля отрезка до ближайшей границы по каждой оси и между соседними границами.
	var tx: float = INF
	var ty: float = INF
	var dtx: float = INF
	var dty: float = INF
	if left_x > 0:
		tx = (float(c.x + (1 if sx > 0 else 0)) - from.x / float(TILE)) / d.x
		dtx = absf(1.0 / d.x)
	if left_y > 0:
		ty = (float(c.y + (1 if sy > 0 else 0)) - from.y / float(TILE)) / d.y
		dty = absf(1.0 / d.y)
	while left_x > 0 or left_y > 0:
		var corner: bool = left_x > 0 and left_y > 0 and is_equal_approx(tx, ty)
		if corner and left_x + left_y > 2:
			var gap: Vector2i = _solid_hit(Vector2i(c.x + sx, c.y), machines_block, diggable)
			if gap.x >= 0 and _solid_hit(Vector2i(c.x, c.y + sy), machines_block, diggable).x >= 0:
				return gap
		# Куда шагать, решаем один раз, до сдвига tx: иначе шаг по x и шаг по y сливаются в один,
		# клетка между ними остаётся непроверенной, а луч уходит за цель.
		var go_x: bool = corner or left_y == 0 or (left_x > 0 and tx < ty)
		var go_y: bool = corner or not go_x
		if go_x:
			c.x += sx
			tx += dtx
			left_x -= 1
		if go_y:
			c.y += sy
			ty += dty
			left_y -= 1
		var hit: Vector2i = _solid_hit(c, machines_block, diggable)
		if hit.x >= 0:
			return hit
	return Vector2i(-1, -1)


func _solid_hit(c: Vector2i, machines_block: bool, diggable: bool = false) -> Vector2i:
	var tid: int = tiles[c.y * W + c.x] if c.x >= 0 and c.x < W and c.y >= 0 and c.y < H else get_tile(c.x, c.y)
	if _solid_tbl[tid] != 0 or (machines_block and machines.has(c)):
		return c
	# Копка: проходимый, но ломаемый тайл (ствол, ветка) тоже преграда на луче.
	if diggable and tid != IDs.T.AIR and not DB.is_liquid(tid) and DB.tile_hard(tid) <= 100.0:
		return c
	return Vector2i(-1, -1)


func world_to_cell(p: Vector2) -> Vector2i:
	return Vector2i(int(floor(p.x / TILE)), int(floor(p.y / TILE)))


func cell_to_world(c: Vector2i) -> Vector2:
	return Vector2(float(c.x * TILE) + TILE * 0.5, float(c.y * TILE) + TILE * 0.5)


func cell_rect(c: Vector2i) -> Rect2:
	return Rect2(Vector2(c.x * TILE, c.y * TILE), Vector2(TILE, TILE))


# ------------------------------------------------------------ ФИЗИКА ТАЙЛОВ

## phantom — проверка для фантома: открытый шлюз для него тоже стена (#31).
func rect_solid(r: Rect2, phantom: bool = false) -> bool:
	var x0: int = int(floor(r.position.x / TILE))
	var x1: int = int(floor((r.position.x + r.size.x - 0.01) / TILE))
	var y0: int = int(floor(r.position.y / TILE))
	var y1: int = int(floor((r.position.y + r.size.y - 0.01) / TILE))
	var tbl: PackedByteArray = _psolid_tbl if phantom else _solid_tbl
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			if tbl[get_tile(x, y)] != 0:
				return true
	return false


## Перемещение AABB по сетке с раздельным разрешением по осям.
## phantom — тело фантома: шлюз для него непроходим и открытым (#31).
func move_body(pos: Vector2, motion: Vector2, size: Vector2, phantom: bool = false) -> Dictionary:
	var half: Vector2 = size * 0.5
	var p: Vector2 = pos
	var hit_x: bool = false
	var hit_y: bool = false
	var on_ground: bool = false

	if motion.x != 0.0:
		p.x += motion.x
		var test: Rect2 = Rect2(p - half, size)
		if rect_solid(test, phantom):
			hit_x = true
			if motion.x > 0.0:
				p.x = floor((p.x + half.x) / TILE) * TILE - half.x - 0.01
			else:
				p.x = (floor((p.x - half.x) / TILE) + 1) * TILE + half.x + 0.01
	if motion.y != 0.0:
		p.y += motion.y
		var test2: Rect2 = Rect2(p - half, size)
		if rect_solid(test2, phantom):
			hit_y = true
			if motion.y > 0.0:
				p.y = floor((p.y + half.y) / TILE) * TILE - half.y - 0.01
				on_ground = true
			else:
				p.y = (floor((p.y - half.y) / TILE) + 1) * TILE + half.y + 0.01
	return {"position": p, "hit_x": hit_x, "hit_y": hit_y, "on_ground": on_ground}


## Резина вплотную к телу (центр pos, размер size) со стороны side: (0, 1) — под ним,
## (0, −1) — над ним, (±1, 0) — сбоку. Хоть одна клетка вдоль этой грани резиновая —
## предмет, котик-моб и звёздочка от неё отскакивают (docs/rubber.md).
func rubber_touch(pos: Vector2, size: Vector2, side: Vector2i) -> bool:
	var half: Vector2 = size * 0.5
	for k in [-0.8, 0.0, 0.8]:
		var p: Vector2 = pos
		if side.y != 0:
			p += Vector2(half.x * k, float(side.y) * (half.y + 2.0))
		else:
			p += Vector2(float(side.x) * (half.x + 2.0), half.y * k)
		if DB.tile_rubber(get_tile_v(world_to_cell(p))):
			return true
	return false


# ------------------------------------------------------------ СНЕЖНЫЕ ГОРКИ (docs/ski.md)
# Горки ◢ ◣ и полублок — твёрдые клетки для луча, воды, мобов и A*, а герой ходит по их
# настоящей поверхности: въезжает на горку, скатывается с неё, шагает на полублок без
# прыжка и не подпрыгивает «ступеньками» на спуске. Нет горок рядом — та же move_body.

## На сколько px герой сам шагает вверх, стоя на земле: полублок — да, целая клетка — нет.
const SLOPE_STEP: float = 8.0
## Шагов деления пополам при поиске точки касания (точность — доли пикселя).
const SLOPE_BISECT: int = 10


## Форма снега в клетке (DB.SLOPE_*), 0 — обычная.
func slope_at(c: Vector2i) -> int:
	return _slope_tbl[get_tile_v(c)]


## Клетка твёрдая для героя целиком (горки и полублок — нет: у них своя форма, slope_at).
func is_hero_solid_cell(c: Vector2i) -> bool:
	return _hero_solid_tbl[get_tile_v(c)] != 0


## Прямоугольник упирается во что-то твёрдое для героя: целые клетки — как rect_solid,
## горки и полублок — по их треугольнику (полосе) внутри клетки.
func rect_solid_hero(r: Rect2) -> bool:
	return _rect_solid_by(r, _hero_solid_tbl)


## То же для ящерицы-песчанки (ADR-029 § 22): песок и песчаник ей не стена.
func rect_solid_lizard(r: Rect2) -> bool:
	return _rect_solid_by(r, _lizard_solid_tbl)


## Ближайшее к pos место, где тело size не в блоках, не в постройке и не в воде с лавой: клетка,
## ближняя по кругу, и лучше с полом под лапами. Героя, который оказался внутри блоков, ставят сюда.
## Свободного нет в radius клетках — pos.
func free_spot(pos: Vector2, size: Vector2, radius: int = 48) -> Vector2:
	var from: Vector2i = world_to_cell(pos)
	var air: Vector2 = Vector2.INF
	for r in range(0, radius + 1):
		var best: Vector2 = Vector2.INF
		for dy in range(-r, r + 1):
			var edge: bool = absi(dy) == r
			for dx in range(-r, r + 1, 1 if edge or r == 0 else 2 * r):
				var c: Vector2i = from + Vector2i(dx, dy)
				if not in_bounds(c.x, c.y) or is_hero_solid_cell(c) or machines.has(c) \
						or fluid_level(c) > 0 or get_tile_v(c) == IDs.T.LAVA:
					continue
				var at: Vector2 = Vector2(cell_to_world(c).x, float((c.y + 1) * TILE) - size.y * 0.5 - 1.0)
				if rect_solid_hero(Rect2(at - size * 0.5, size)):
					continue
				if not is_hero_solid_cell(c + Vector2i(0, 1)):
					if air == Vector2.INF:
						air = at
				elif best == Vector2.INF or at.distance_squared_to(pos) < best.distance_squared_to(pos):
					best = at
		if best != Vector2.INF:
			return best
	return air if air != Vector2.INF else pos


## Место появления, где котик точно не в блоках: у своего лагеря могли построить что угодно.
func safe_spawn() -> Vector2:
	if rect_solid_hero(Rect2(spawn_point - Player.SIZE * 0.5, Player.SIZE)):
		return free_spot(spawn_point, Player.SIZE)
	return spawn_point


func _rect_solid_by(r: Rect2, solid_tbl: PackedByteArray) -> bool:
	var x0: int = int(floor(r.position.x / TILE))
	var x1: int = int(floor((r.position.x + r.size.x - 0.01) / TILE))
	var y0: int = int(floor(r.position.y / TILE))
	var y1: int = int(floor((r.position.y + r.size.y - 0.01) / TILE))
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var t: int = get_tile(x, y)
			if solid_tbl[t] != 0:
				return true
			var k: int = _slope_tbl[t]
			if k == 0:
				continue
			var cx0: float = float(x * TILE)
			var a: float = maxf(r.position.x, cx0) - cx0
			var b: float = minf(r.end.x, cx0 + TILE) - cx0
			var h: float = maxf(DB.slope_height(k, a), DB.slope_height(k, b))
			if r.end.y > float((y + 1) * TILE) - h + 0.01:
				return true
	return false


func _hero_blocked(p: Vector2, size: Vector2) -> bool:
	return rect_solid_hero(Rect2(p - size * 0.5, size))


# ------------------------------------------------------------ ПЕСЧАНКА (ADR-029 § 22)
## Сквозь что плывёт ящерица-песчанка: песок и песчаник.
const SAND_TILES: Array = [IDs.T.SAND, IDs.T.SANDSTONE]


## Клетка — песок или песчаник.
func is_sand_cell(c: Vector2i) -> bool:
	return SAND_TILES.has(get_tile_v(c))


## Прямоугольник задевает хоть одну клетку песка или песчаника (край в край — не задевает).
func rect_in_sand(r: Rect2) -> bool:
	var x0: int = int(floor(r.position.x / TILE))
	var x1: int = int(floor((r.position.x + r.size.x - 0.01) / TILE))
	var y0: int = int(floor(r.position.y / TILE))
	var y1: int = int(floor((r.position.y + r.size.y - 0.01) / TILE))
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			if SAND_TILES.has(get_tile(x, y)):
				return true
	return false


## Ход тела ящерицы в песке: как move_body, но песок и песчаник — не стена (rect_solid_lizard).
func move_lizard(pos: Vector2, motion: Vector2, size: Vector2) -> Dictionary:
	var half: Vector2 = size * 0.5
	var p: Vector2 = pos
	var hit_x: bool = false
	var hit_y: bool = false
	var on_ground: bool = false
	if motion.x != 0.0:
		p.x += motion.x
		if rect_solid_lizard(Rect2(p - half, size)):
			hit_x = true
			if motion.x > 0.0:
				p.x = floor((p.x + half.x) / TILE) * TILE - half.x - 0.01
			else:
				p.x = (floor((p.x - half.x) / TILE) + 1) * TILE + half.x + 0.01
	if motion.y != 0.0:
		p.y += motion.y
		if rect_solid_lizard(Rect2(p - half, size)):
			hit_y = true
			if motion.y > 0.0:
				p.y = floor((p.y + half.y) / TILE) * TILE - half.y - 0.01
				on_ground = true
			else:
				p.y = (floor((p.y - half.y) / TILE) + 1) * TILE + half.y + 0.01
	return {"position": p, "hit_x": hit_x, "hit_y": hit_y, "on_ground": on_ground}


## Есть ли снежные формы рядом с телом и его ходом (с запасом в клетку на шаг и прилипание).
func _slopes_near(pos: Vector2, motion: Vector2, size: Vector2) -> bool:
	var half: Vector2 = size * 0.5
	var lo: Vector2 = Vector2(minf(pos.x, pos.x + motion.x), minf(pos.y, pos.y + motion.y)) - half
	var hi: Vector2 = Vector2(maxf(pos.x, pos.x + motion.x), maxf(pos.y, pos.y + motion.y)) + half
	var x0: int = int(floor(lo.x / TILE)) - 1
	var x1: int = int(floor(hi.x / TILE)) + 1
	var y0: int = int(floor(lo.y / TILE)) - 1
	var y1: int = int(floor(hi.y / TILE)) + 1
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			if _slope_tbl[get_tile(x, y)] != 0:
				return true
	return false


## Ход героя (свой, прокси, сон): как move_body, но горки — по поверхности. grounded —
## стоял на земле до хода: тогда он сам шагает вверх до SLOPE_STEP px (на горку, на
## полублок) и прилипает к спуску, а не слетает с него. Без горок рядом — move_body.
## Уступы домов (ADR-026): ledge_from — с какой высоты герой пришёл, INF — уступов для этого
## хода нет (полёт, планирование); ledge_skip — где и с какой высоты он спрыгивает «вниз»;
## ledge_follow — стоял на скате: идёт по нему, не отрываясь. Встал на уступ — в ответе
## "ledge": true, "slope" (уступ наклонный), "slope_k" (уклон под лапами по модулю),
## "slope_dy" (он же со знаком: больше нуля — скат опускается вправо), "slope_snow" (на
## скате снег: санки едут, #1010) и "ledge_top" (самая высокая точка уступа).
func move_hero(pos: Vector2, motion: Vector2, size: Vector2, grounded: bool = false,
		ledge_from: float = INF, ledge_skip: Vector2 = LEDGE_NO_SKIP, ledge_follow: bool = false) -> Dictionary:
	return ledge_land(pos, motion, size, _move_hero_tiles(pos, motion, size, grounded), grounded, ledge_from, ledge_skip,
			ledge_follow)


## Уступы домов после хода по клеткам мира: тело шло из pos на motion, клетки ответили res
## (move_body или ход героя). Прошло ступнями через уступ или идёт по скату — встаёт на него.
## Так ходит герой (move_hero) и котики, которые знают уступы, — ниндзя клана Крыш (CatMob).
## Что значат ledge_from, ledge_skip и ledge_follow и что добавляется в ответ — у move_hero.
func ledge_land(pos: Vector2, motion: Vector2, size: Vector2, res: Dictionary, grounded: bool = false,
		ledge_from: float = INF, ledge_skip: Vector2 = LEDGE_NO_SKIP, ledge_follow: bool = false) -> Dictionary:
	if ledge_from == INF or motion.y < 0.0 or village_houses.is_empty():
		return res
	var half: Vector2 = size * 0.5
	var p: Vector2 = res["position"]
	var feet_from: float = pos.y + half.y
	var feet_to: float = p.y + half.y
	if feet_to < feet_from - 0.001:
		return res   # клетки подняли героя (шаг на горку): уступ тут ни при чём
	var hit: Dictionary = {}
	if ledge_follow and grounded:
		# Идёт по скату: поднимается и опускается вместе с ним, не отрываясь.
		hit = ledge_along(feet_from, p.x, half.x, maxf(LEDGE_STEP, absf(motion.x) * 2.0 + 2.0))
	if hit.is_empty():
		# Держит «вверх» и уже в воздухе — цепляется за уступ, до которого чуть не допрыгнул.
		var mantle: float = LEDGE_MANTLE if ledge_from == -INF and not grounded else 0.0
		hit = ledge_between(feet_from, feet_to, pos.x, p.x, half.x, ledge_from, ledge_skip, mantle)
	if hit.is_empty():
		return res
	var stand: Vector2 = Vector2(p.x, float(hit["y"]) - half.y - 0.01)
	if absf(stand.y - p.y) > 0.001 and _hero_blocked(stand, size):
		return res   # на уступе стоит блок мира: встать некуда
	res["position"] = stand
	res["hit_y"] = true
	res["on_ground"] = true
	res["ledge"] = true
	res["slope"] = bool(hit["sloped"])
	res["slope_k"] = float(hit["k"])
	res["slope_dy"] = float(hit["dy"])
	res["slope_snow"] = bool(hit["snowy"]) and bool(hit["sloped"])
	res["ledge_top"] = float(hit["top"])
	res["ledge_house"] = hit["house"]
	return res


# ------------------------------------------------------------ УСТУПЫ ДОМОВ (ADR-026)
# Подоконники, навесы, карнизы, балкончики, трубы и скаты крыш держат героя
# (VillageHouse.ledges). Уступ — ломаная в мировых px: ровная полка или наклонный скат. Это
# не клетки мира: снизу сквозь уступ проходят, сверху на него встают. Держат героя и мячик
# (ToyBall: на скате он катится вниз); вещи, тени и луч уступов не замечают. В сохранение и в
# сеть ничего не идёт: уступы считаются из домов, дома — из номера мира.

## Тело шире уступа на столько px с каждой стороны ещё стоит на нём: край лапы — не опора.
const LEDGE_INSET: float = 2.0
## Ступни ниже верха уступа не больше чем на столько px — герой ещё стоит на нём (запас на
## округление и на кадр, когда скорость падения только набирается).
const LEDGE_GRIP: float = 0.5
## Герой держит «вверх» и не достал до верха уступа не больше стольких px — подтягивается
## на него. Прыжок котика — 49 px, этаж дома — 48: без запаса до следующего карниза
## оставался бы один пиксель.
const LEDGE_MANTLE: float = 6.0
## Герой идёт по скату: за ход поднимается или опускается вслед за ним не больше чем на
## столько px. Столько же — ступенька на стыке двух крыш: с ската пристройки на скат дома.
const LEDGE_STEP: float = 14.0
## «Герой ни с чего не спрыгивает» для move_hero и ledge_between.
const LEDGE_NO_SKIP: Vector2 = Vector2(0.0, -INF)


## Высота уступа line под телом: середина тела — x, полуширина — half. За краем уступа —
## высота края, пока тело стоит на нём хотя бы лапой. INF — тело не над уступом.
static func ledge_y(line: PackedVector2Array, x: float, half: float) -> float:
	var reach: float = half - LEDGE_INSET
	if x + reach < line[0].x or x - reach > line[line.size() - 1].x:
		return INF
	return VillageHouse.line_y(line, x)


## Уступ наклонный: по нему идут вверх и вниз (скат, навес крыльца, купол).
static func ledge_sloped(line: PackedVector2Array) -> bool:
	for i in range(1, line.size()):
		if absf(line[i].y - line[0].y) > 0.01:
			return true
	return false


## Что герой узнаёт об уступе, на который встал: высота под лапами, самая высокая точка,
## наклонный ли он, уклон под лапами (k — по модулю, dy — со знаком: куда скат опускается),
## чей это дом и лежит ли на уступе снег (snowy — VillageHouse.ledge_snowy: санки едут).
static func _ledge_hit(line: PackedVector2Array, y: float, x: float, house: VillageHouse,
		snowy: bool = false) -> Dictionary:
	return {"y": y, "top": VillageHouse.line_top(line), "sloped": ledge_sloped(line),
			"k": VillageHouse.line_slope(line, x), "dy": VillageHouse.line_dy(line, x), "house": house,
			"snowy": snowy}


## Верхний уступ, через который за этот ход прошли ступни героя: они опустились с feet_from
## до feet_to (мировые px), середина тела прошла от x_from до x_to, полуширина тела — half.
## from — с какой высоты герой пришёл: уступ ловит его, только если лежит не выше
## (y ≥ from − 1); −INF — ловит любой (герой держит «вверх» или падает с неба). skip — где
## (x) и с какой высоты (y) герой спрыгивает: уступ, который там был у него под лапами или
## выше, пропускаем. mantle — на сколько px ниже верха уступа ступни ещё цепляются за него
## (герой подтягивается). Пусто — опоры нет; иначе — как в _ledge_hit.
func ledge_between(feet_from: float, feet_to: float, x_from: float, x_to: float, half: float,
		from: float = -INF, skip: Vector2 = LEDGE_NO_SKIP, mantle: float = 0.0) -> Dictionary:
	var best: float = INF
	var best_line: PackedVector2Array = PackedVector2Array()
	var best_house: VillageHouse = null
	var best_i: int = -1
	var reach: float = half - LEDGE_INSET
	for h in village_houses:
		if not is_instance_valid(h):
			continue
		var house: VillageHouse = h
		var span: Vector2 = house.ledge_span()
		if x_to + reach < span.x or x_to - reach > span.y:
			continue
		var lines: Array = house.ledges()
		for i in lines.size():
			var line: PackedVector2Array = lines[i]
			var y: float = ledge_y(line, x_to, half)
			if y >= best or y > feet_to + 0.01:
				continue   # не над уступом, уступ ниже найденного или до него ещё не долетел
			# До хода герой был на уступе или над ним: скат над головой не ловит.
			if feet_from > VillageHouse.line_y(line, x_from) + LEDGE_GRIP + mantle:
				continue
			if y < from - 1.0 or ledge_y(line, skip.x, half) <= skip.y:
				continue
			best = y
			best_line = line
			best_house = house
			best_i = i
	if best == INF:
		return {}
	return _ledge_hit(best_line, best, x_to, best_house, best_house.ledge_snowy(best_i))


## Уступ, по которому герой идёт дальше: стоял на скате ступнями на высоте feet, середина
## тела теперь в x. Скат под ним не дальше step px по высоте — герой на нём; кончился — на
## другом скате, а нет его — на ровном уступе в тех же пределах. Из нескольких — верхний.
## Пусто — идти не по чему: дальше падение (ledge_between).
func ledge_along(feet: float, x: float, half: float, step: float) -> Dictionary:
	var best: float = INF
	var best_line: PackedVector2Array = PackedVector2Array()
	var best_house: VillageHouse = null
	var best_sloped: bool = false
	var best_i: int = -1
	var reach: float = half - LEDGE_INSET
	for h in village_houses:
		if not is_instance_valid(h):
			continue
		var house: VillageHouse = h
		var span: Vector2 = house.ledge_span()
		if x + reach < span.x or x - reach > span.y:
			continue
		var lines: Array = house.ledges()
		for i in lines.size():
			var line: PackedVector2Array = lines[i]
			var y: float = ledge_y(line, x, half)
			if y < feet - step or y > feet + step:
				continue
			var sloped: bool = ledge_sloped(line)
			if best_sloped and not sloped:
				continue
			if sloped == best_sloped and y >= best:
				continue
			best = y
			best_line = line
			best_house = house
			best_sloped = sloped
			best_i = i
	if best == INF:
		return {}
	return _ledge_hit(best_line, best, x, best_house, best_house.ledge_snowy(best_i))


## Есть ли уступ прямо над героем — не выше reach px над ступнями feet и над телом x0…x1:
## по нему подсказка зовёт запрыгнуть.
func ledge_above(feet: float, x0: float, x1: float, reach: float) -> bool:
	var x: float = (x0 + x1) * 0.5
	var half: float = (x1 - x0) * 0.5
	for h in village_houses:
		if not is_instance_valid(h):
			continue
		var house: VillageHouse = h
		var span: Vector2 = house.ledge_span()
		if x1 < span.x or x0 > span.y:
			continue
		for l in house.ledges():
			var y: float = ledge_y(l, x, half)
			if y < feet - 1.0 and y >= feet - reach:
				return true
	return false


## Ближайший по высоте уступ под телом в точке x (полуширина half): не дальше reach px от
## ступней feet вверх или вниз. INF — такого нет. Сюда встаёт ниндзя дымовым шагом.
func ledge_near(feet: float, x: float, half: float, reach: float) -> float:
	var best: float = INF
	for h in village_houses:
		if not is_instance_valid(h):
			continue
		for l in (h as VillageHouse).ledges():
			var y: float = ledge_y(l, x, half)
			if y != INF and absf(y - feet) <= reach and (best == INF or absf(y - feet) < absf(best - feet)):
				best = y
	return best


## Верхний уступ под точкой x (тело полуширины half) не выше ступней feet — куда герой
## встанет, упав отсюда. INF — под ним уступов нет. Для сценариев и кадров.
func ledge_below(feet: float, x: float, half: float) -> float:
	var best: float = INF
	for h in village_houses:
		if not is_instance_valid(h):
			continue
		for l in (h as VillageHouse).ledges():
			var y: float = ledge_y(l, x, half)
			if y >= feet - LEDGE_GRIP and y < best:
				best = y
	return best


## Ход героя по клеткам мира — без уступов домов (их добавляет move_hero).
func _move_hero_tiles(pos: Vector2, motion: Vector2, size: Vector2, grounded: bool = false) -> Dictionary:
	if _slope_tbl.is_empty() or not _slopes_near(pos, motion, size):
		return move_body(pos, motion, size)
	var p: Vector2 = pos
	var hit_x: bool = false
	var hit_y: bool = false
	var on_ground: bool = false
	var stepped: bool = false
	# Тело уже в горке (её поставили рядом, сеть подвинула) — выталкиваем вверх.
	if _hero_blocked(p, size):
		for k in range(1, TILE + 1):
			if not _hero_blocked(p - Vector2(0.0, float(k)), size):
				p.y -= float(k)
				break
	if motion.x != 0.0:
		var nx: Vector2 = p + Vector2(motion.x, 0.0)
		if not _hero_blocked(nx, size):
			p = nx
		else:
			var cap: float = maxf(SLOPE_STEP, absf(motion.x) + 1.0)
			if grounded and not _hero_blocked(nx - Vector2(0.0, cap), size) \
					and not _hero_blocked(p - Vector2(0.0, cap), size):
				# Шаг вверх: самый маленький подъём, на котором тело проходит.
				var lo: float = 0.0
				var hi: float = cap
				for i in SLOPE_BISECT:
					var mid: float = (lo + hi) * 0.5
					if _hero_blocked(nx - Vector2(0.0, mid), size):
						lo = mid
					else:
						hi = mid
				p = nx - Vector2(0.0, hi)
				stepped = true
			else:
				hit_x = true
				p = _hero_touch(p, motion.x, 0.0, size)
	if motion.y != 0.0:
		var ny: Vector2 = p + Vector2(0.0, motion.y)
		if not _hero_blocked(ny, size):
			p = ny
		else:
			hit_y = true
			on_ground = motion.y > 0.0
			p = _hero_touch(p, 0.0, motion.y, size)
	# Прилипнуть к спуску: шёл по земле и не прыгал — съезжаем по горке, а не скачем.
	if grounded and not on_ground and not stepped and motion.y >= 0.0:
		var snap: float = maxf(SLOPE_STEP, absf(motion.x) + 2.0)
		if _hero_blocked(p + Vector2(0.0, snap), size):
			p = _hero_touch(p, 0.0, snap, size)
			hit_y = true
			on_ground = true
	return {"position": p, "hit_x": hit_x, "hit_y": hit_y, "on_ground": on_ground}


## Докуда тело доходит из p на (dx, dy), пока не упрётся: деление пополам, SLOPE_BISECT шагов. Отдаёт
## ровно то положение, которое проверило. Раньше его считали заново, и последний знак уводил тело на
## 0,0005 px в стенку: в каждом седьмом разбеге к стенке у горки котик вяз в ней — не лез вверх, не
## прыгал и «стоял» в воздухе, пока его не уведут в сторону.
func _hero_touch(p: Vector2, dx: float, dy: float, size: Vector2) -> Vector2:
	var clear: Vector2 = p
	var lo: float = 0.0
	var hi: float = 1.0
	for i in SLOPE_BISECT:
		var mid: float = (lo + hi) * 0.5
		var at: Vector2 = p + Vector2(dx * mid, dy * mid)
		if _hero_blocked(at, size):
			hi = mid
		else:
			lo = mid
			clear = at
	return clear


## Наклон под ногами героя: -1 — горка спускается влево (◢), 1 — вправо (◣), 0 — ровно.
## foot — точка середины ступней (низ тела) в мировых px.
func slope_down_dir(foot: Vector2) -> int:
	for dy in [2.0, 7.0]:
		var k: int = slope_at(world_to_cell(foot + Vector2(0.0, dy)))
		if k == DB.SLOPE_R:
			return -1
		if k == DB.SLOPE_L:
			return 1
		if k == DB.SLOPE_HALF or _hero_solid_tbl[get_tile_v(world_to_cell(foot + Vector2(0.0, dy)))] != 0:
			return 0
	return 0


## На сколько px ниже ступней поверхность горки под серединой тела (тело стоит на горке
## углом коробки): рисунок героя опускают на столько, и лапы стоят на снегу.
func slope_sink(foot: Vector2) -> float:
	for dy in [1.0, 7.0]:
		var c: Vector2i = world_to_cell(foot + Vector2(0.0, dy))
		var k: int = slope_at(c)
		if k == DB.SLOPE_R or k == DB.SLOPE_L:
			var surf: float = float((c.y + 1) * TILE) - DB.slope_height(k, foot.x - float(c.x * TILE))
			return clampf(surf - foot.y, 0.0, 8.0)
		if k != 0 or _hero_solid_tbl[get_tile_v(c)] != 0:
			return 0.0
	return 0.0


# ------------------------------------------------------------ ОБОРОНА (#31, #170)
# Стальная стена и решётка вентиляции. Шлюз снят (ADR-005 § 4.1): тайлы
# AIRLOCK остаются в enum, но не открываются и при загрузке становятся камнем.
#   * Флаги тайлов — упакованные таблицы по id: _solid_tbl (стена для тел),
#     _psolid_tbl (phantom_solid: стена для фантомов и A*), _dig_tbl (dig:
#     копатель роет — флаг dig в DB и твёрдость не выше BURROWER_DIG_MAX_HARD).
#   * Решётка — тайл VENT_GRATE на клетке вентиляции; vents_sealed: клетка → HP.
#     Threat не спавнит из запечатанных. Копатель рядом грызёт решётку:
#     GRATE_HP за GRATE_BREAK_TIME секунд (damage_grate — для любого урона).
#   * Свет машин — публичные add_light_source/remove_light_source.

## Выстрел маяка под красным (#167): откуда, куда и цвет дуги — для FX.
signal pharos_fired(from: Vector2, to: Vector2, color: Color)
## Маяки под синим, голубым и пурпурным. Список ведёт сам Pharos (#168).
## Клиент собирает свой из реплицированного цвета — explored по сети не едет.
var pharos_blue: Array = []
var pharos_dome: Array = []
var pharos_lure: Array = []
## Решётку сломали — вентиляция снова открыта.
signal grate_broken(cell: Vector2i)

## Шлюзы мира: клетка → true. Заполняется в set_tile.
var airlocks: Dictionary = {}
## Запечатанные вентиляции: клетка решётки → её HP.
var vents_sealed: Dictionary = {}

var _solid_tbl: PackedByteArray = PackedByteArray()
## Снежные формы (docs/ski.md): форма по id (DB.SLOPE_*) и «твёрдое для героя» без них.
var _slope_tbl: PackedByteArray = PackedByteArray()
var _hero_solid_tbl: PackedByteArray = PackedByteArray()
## Ящерица-песчанка (ADR-029 § 22): «твёрдое для героя» без песка и песчаника — сквозь них она плывёт.
var _lizard_solid_tbl: PackedByteArray = PackedByteArray()
var _psolid_tbl: PackedByteArray = PackedByteArray()
var _dig_tbl: PackedByteArray = PackedByteArray()
var _defense_t: float = 0.0
## Источники света от машин (переживают _rebuild_lights).
var _extra_lights: Array = []
## Дальнобойные источники (радиус больше чанка): отдельно от чанков.
var _big_lights: Array = []
var _big_flat: PackedFloat32Array = PackedFloat32Array()
var _big_rect: Rect2 = Rect2()      ## рамка кругов дальнобойных источников


func _build_defense_tables() -> void:
	_solid_tbl.resize(IDs.TILE_COUNT)
	_psolid_tbl.resize(IDs.TILE_COUNT)
	_dig_tbl.resize(IDs.TILE_COUNT)
	_slope_tbl.resize(IDs.TILE_COUNT)
	_hero_solid_tbl.resize(IDs.TILE_COUNT)
	_lizard_solid_tbl.resize(IDs.TILE_COUNT)
	for id in range(IDs.TILE_COUNT):
		var solid: bool = DB.tile_solid(id)
		_solid_tbl[id] = 1 if solid else 0
		_slope_tbl[id] = DB.tile_slope(id)
		_hero_solid_tbl[id] = 1 if solid and _slope_tbl[id] == 0 else 0
		_lizard_solid_tbl[id] = 0 if SAND_TILES.has(id) else _hero_solid_tbl[id]
		_psolid_tbl[id] = 1 if solid or id == IDs.T.AIRLOCK or id == IDs.T.AIRLOCK_OPEN else 0
		_dig_tbl[id] = 1 if DB.tile_diggable(id) and DB.tile_hard(id) <= Balance.BURROWER_DIG_MAX_HARD else 0


func _defense_reset() -> void:
	airlocks.clear()
	vents_sealed.clear()
	_extra_lights.clear()
	_big_lights.clear()
	_big_flat = PackedFloat32Array()
	_defense_t = 0.0


## Стена ли клетка для фантома (шлюз — всегда).
func is_phantom_solid_cell(c: Vector2i) -> bool:
	return _psolid_tbl[get_tile_v(c)] != 0


## То же по номеру тайла: таблица для тех, кто за кадр спрашивает тысячи клеток (RaidGround).
func phantom_walls() -> PackedByteArray:
	return _psolid_tbl


## Роет ли копатель тайл с таким id.
func is_diggable(id: int) -> bool:
	return id >= 0 and id < _dig_tbl.size() and _dig_tbl[id] != 0


func is_vent_sealed(c: Vector2i) -> bool:
	return vents_sealed.has(c)


## Можно ли поставить тайл id в клетку: решётка — только на вентиляцию.
func tile_place_ok(c: Vector2i, id: int) -> bool:
	if id == IDs.T.VENT_GRATE:
		return vents.has(c)
	return true


# ------------------------------------------------------------ ОБШИВКА (#312, ADR-006 § 3.1)
## Фон пристройки: отдельный слой, не тайл. Коллизии и луч её не читают —
## клетка воздуха с обшивкой остаётся проходом. В сохранение и снимок LAN
## попадают только ненулевые клетки (4 байта на клетку: x, y, код).

const SHEATH_NONE: int = 0
const SHEATH_BACK: int = 1
## Дощатая стенка (двор у Большого дерева, ADR-012): задняя стена домика. Рисуется своим
## слоем и своей картинкой — у слоя обшивки комнат общий зелёный оттенок.
const SHEATH_PLANK: int = 2
## Дупло: тёмная кора изнутри — фон арки под стволом Большого дерева.
const SHEATH_HOLLOW: int = 3

var sheath: PackedByteArray = PackedByteArray()
var sheathmap: TileMapLayer = null
## Слой фонов со своим рисунком (коды от SHEATH_PLANK); клетка его атласа — код − SHEATH_PLANK.
var backmap: TileMapLayer = null
const BACK_SOURCE: int = 1
var _sheath_atlas: Vector2i = Vector2i(-1, -1)


func _build_sheath_layer(ts: TileSet) -> void:
	sheathmap = TileMapLayer.new()
	sheathmap.name = "Sheath"
	sheathmap.tile_set = ts
	sheathmap.z_index = -1
	add_child(sheathmap)
	_sheath_atlas = DB.atlas_of_tile[IDs.T.ROOM_PANEL] if IDs.T.ROOM_PANEL < DB.atlas_of_tile.size() else Vector2i(0, 0)
	sheath.resize(W * H)
	sheath.fill(SHEATH_NONE)
	# Полупрозрачный фон: сквозь него виден луч, стеной слой не становится.
	sheathmap.modulate = Color(0.55, 0.72, 0.48, 0.55)
	# Фоны со своим рисунком — отдельный источник того же набора тайлов и отдельный слой.
	var back_src: TileSetAtlasSource = TileSetAtlasSource.new()
	back_src.texture = DB.back_texture()
	back_src.texture_region_size = Vector2i(TILE, TILE)
	for k in (0 if blind else DB.BACK_CODES.size()):
		back_src.create_tile(Vector2i(k, 0))
	ts.add_source(back_src, BACK_SOURCE)
	backmap = TileMapLayer.new()
	backmap.name = "Back"
	backmap.tile_set = ts
	backmap.z_index = -1
	add_child(backmap)


func sheath_at(c: Vector2i) -> int:
	if sheath.size() != W * H or not in_bounds(c.x, c.y):
		return SHEATH_NONE
	return sheath[c.y * W + c.x]


## Поставить или снять обшивку. false — клетка вне мира. Луч не помечается:
## фон на пути луча его не меняет.
func set_sheath(c: Vector2i, code: int) -> bool:
	if sheath.size() != W * H:
		sheath.resize(W * H)
		sheath.fill(SHEATH_NONE)
	if not in_bounds(c.x, c.y):
		return false
	var idx: int = c.y * W + c.x
	var next: int = code if code > 0 else SHEATH_NONE
	if sheath[idx] == next:
		return true
	sheath[idx] = next
	_paint_sheath_cell(c, next)
	return true


func _paint_sheath_cell(c: Vector2i, code: int) -> void:
	if sheathmap == null or blind:
		return
	if code == SHEATH_BACK:
		sheathmap.set_cell(c, 0, _sheath_atlas)
	else:
		sheathmap.set_cell(c, 0, Vector2i(-1, -1))
	if backmap == null:
		return
	var k: int = DB.BACK_CODES.find(code)
	if k >= 0:
		backmap.set_cell(c, BACK_SOURCE, Vector2i(k, 0))
	else:
		backmap.erase_cell(c)


## Предмет, которым ставят фон с этим кодом (и который он отдаёт, когда его сняли).
func sheath_item(code: int) -> int:
	match code:
		SHEATH_PLANK:
			return IDs.I.PLANK_WALL
		SHEATH_HOLLOW:
			return IDs.I.BARK_HOLLOW
	return IDs.I.SHEATH


## Компактная запись: x u16 LE, y u16 LE, код u8, выравнивание. Мир 640×180 —
## байта на x не хватает (300 обрезалось до 44).
func sheath_save() -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	if sheath.size() != W * H:
		return out
	for y in H:
		var row: int = y * W
		for x in W:
			var code: int = sheath[row + x]
			if code == SHEATH_NONE:
				continue
			out.append(x & 0xFF)
			out.append((x >> 8) & 0xFF)
			out.append(y & 0xFF)
			out.append((y >> 8) & 0xFF)
			out.append(code)
			out.append(0)
	return out


## Пустой буфер и файл без поля — слой пуст. Клетка вне мира пропускается.
## wide=false — сейв версии 2: x и y по байту. Новый шаг (6) из тех байтов
## не читаем: 300 стало бы фантомом на x=44.
func sheath_load(raw, wide: bool = true) -> void:
	if sheath.size() != W * H:
		sheath.resize(W * H)
	sheath.fill(SHEATH_NONE)
	if sheathmap:
		sheathmap.clear()
	if backmap:
		backmap.clear()
	if not (raw is PackedByteArray) or raw.is_empty():
		return
	if wide:
		var n: int = raw.size() - (raw.size() % 6)
		for i in range(0, n, 6):
			var x: int = raw[i] | (raw[i + 1] << 8)
			var y: int = raw[i + 2] | (raw[i + 3] << 8)
			if not in_bounds(x, y):
				continue
			set_sheath(Vector2i(x, y), raw[i + 4])
	else:
		var n_old: int = raw.size() - (raw.size() % 4)
		for i in range(0, n_old, 4):
			var x_old: int = raw[i]
			var y_old: int = raw[i + 1]
			if not in_bounds(x_old, y_old):
				continue
			set_sheath(Vector2i(x_old, y_old), raw[i + 2])



## Вентиляции в пещерах: VENTS_RANDOM штук на полу пещер (воздух над твёрдым),
## не ближе VENT_MIN_GAP клеток друг к другу и к вентиляции базы. Раньше
## бралась случайная клетка без поиска пола — она попадала в «воздух над полом»
## редко, и на сиде 31337 выходила одна вентиляция на весь мир.
func _place_vents(rng: RandomNumberGenerator) -> void:
	var placed: int = 0
	for attempt in Balance.VENTS_RANDOM * 40:
		if placed >= Balance.VENTS_RANDOM:
			break
		var vx: int = rng.randi_range(8, W - 8)
		var vy: int = rng.randi_range(surface[vx] + 6, H - 12)
		if get_tile(vx, vy) != IDs.T.AIR:
			continue
		# Опускаемся на пол пещеры.
		while vy < H - 5 and get_tile(vx, vy + 1) == IDs.T.AIR:
			vy += 1
		if get_tile(vx, vy) != IDs.T.AIR or not DB.tile_solid(get_tile(vx, vy + 1)):
			continue
		var c: Vector2i = Vector2i(vx, vy)
		var crowded: bool = false
		for v in vents:
			if absi(v.x - c.x) < Balance.VENT_MIN_GAP and absi(v.y - c.y) < Balance.VENT_MIN_GAP:
				crowded = true
				break
		if crowded:
			continue
		vents.append(c)
		placed += 1


## Вентиляции после всех шагов генерации. Озёра-оазисы, деревня, двор и дорога в Мурград
## строятся поверх готовых пещер, без ГСЧ мира, и могли засыпать вентиляцию или вынуть пол
## из-под неё: на сиде 68512905 озеро легло на пещеру, и вентиляция осталась в песке под водой
## (тени из неё выходили в песок; `--test` на таком сиде падал — один мир из 150). Висящую
## опускаем на пол, как при расстановке; засыпанную или залитую убираем. ГСЧ мира не трогаем:
## остальные миры на тех же сидах не сдвигаются.
func _settle_vents() -> void:
	var kept: Array[Vector2i] = []
	for v in vents:
		var c: Vector2i = v
		if get_tile_v(c) != IDs.T.AIR:
			continue
		while c.y < H - 5 and get_tile(c.x, c.y + 1) == IDs.T.AIR:
			c.y += 1
		if not DB.tile_solid(get_tile(c.x, c.y + 1)) or kept.has(c):
			continue
		kept.append(c)
	# Тот же массив, а не новый: снимок сохранения держит его по ссылке (Array(vents)).
	vents.clear()
	vents.append_array(kept)


## Крюк set_tile: реестры шлюзов и решёток.
func _defense_on_set_tile(c: Vector2i, id: int) -> void:
	if id == IDs.T.AIRLOCK or id == IDs.T.AIRLOCK_OPEN:
		if not airlocks.has(c):
			airlocks[c] = true
	elif not airlocks.is_empty():
		airlocks.erase(c)
	if id == IDs.T.VENT_GRATE:
		if not vents_sealed.has(c):
			vents_sealed[c] = Balance.GRATE_HP
	elif not vents_sealed.is_empty():
		vents_sealed.erase(c)


func _defense_tick(delta: float) -> void:
	if not Net.is_authority():   # СЕТЬ (ADR-002): решётки — на хосте, тайлы приходят батчем
		return
	if vents_sealed.is_empty():
		_defense_t = 0.0
		return
	_defense_t += delta
	if _defense_t < 0.25:
		return
	var dt: float = _defense_t
	_defense_t = 0.0
	var burrowers: PackedVector2Array = PackedVector2Array()
	for p in get_tree().get_nodes_in_group("phantom"):
		if not is_instance_valid(p) or not bool(p.get("alive")):
			continue
		if String(p.get("kind")) == "burrower":
			burrowers.append(p.global_position)
	if not burrowers.is_empty():
		_gnaw_grates(burrowers, dt)


## Открыть/закрыть шлюз: только тайл и картинка. A* не трогаем — для фантомов
## шлюз стена в любом состоянии; вода в шлюз не течёт ни так, ни так.
func _set_airlock(c: Vector2i, open: bool) -> void:
	var idx: int = c.y * W + c.x
	var id: int = IDs.T.AIRLOCK_OPEN if open else IDs.T.AIRLOCK
	if tiles[idx] == id:
		return
	tiles[idx] = id
	if _net_track:   # СЕТЬ (ADR-002): клетка — в батч хоста
		_net_mark_tile(idx)
	if tilemap:
		_set_cell_visual(c.x, c.y, id)
	Sfx.play_at("place", cell_to_world(c), -18.0, 0.7 if open else 0.55)


## Копатели рядом с решётками грызут их.
func _gnaw_grates(burrowers: PackedVector2Array, dt: float) -> void:
	var r2: float = Balance.GRATE_REACH_PX * Balance.GRATE_REACH_PX
	var dps: float = Balance.GRATE_HP / Balance.GRATE_BREAK_TIME
	for c in vents_sealed.keys():
		var cp: Vector2 = cell_to_world(c)
		for q in burrowers:
			if cp.distance_squared_to(q) <= r2:
				damage_grate(c, dps * dt)
				break


## Урон решётке. true — решётка сломана (вентиляция снова открыта).
func damage_grate(c: Vector2i, amount: float) -> bool:
	if not vents_sealed.has(c):
		return false
	var hp: float = float(vents_sealed[c]) - amount
	if hp > 0.0:
		vents_sealed[c] = hp
		return false
	set_tile(c.x, c.y, IDs.T.AIR)
	UI.spawn_chip(c, DB.tile_color(IDs.T.VENT_GRATE))
	Sfx.play_at("break", cell_to_world(c), -8.0, 0.7)
	grate_broken.emit(c)
	return true


## Луч (#164): перестроить карту, если мир или горелка изменились, и зажечь
## клетки луча. Не чаще раза в кадр. Клиент считает сам — состояния машин
## уже пришли от хоста, трассировка детерминирована.
func _beams_tick() -> void:
	if beams == null:
		return
	# Дверь на луче ждёт, пока герой выйдет из проёма, — пробуем закрыть снова.
	if _light_door_wait > 0.0:
		_light_door_wait -= get_process_delta_time()
		if _light_door_wait <= 0.0:
			update_light_doors()
	# Такт логики (память и время, docs/logic.md): защёлка, задержка, мигалка.
	beams.clock(Game.game_time)
	if not beams.dirty:
		return
	var before: int = beams.changed
	beams.rebuild()
	if beams.changed != before:
		_apply_beam_lights()
	update_light_doors()
	# Сообщение смотрит на набор обрывов, не на changed: первый обрыв тоже говорят.
	_note_beam_breaks()


# ------------------------------------------------ ДВЕРЬ НА ЛУЧЕ (docs/logic.md)
## Открытые лучом клетки дверей (индекс y * W + x). Считает хост: клиентам двери
## едут обычными дельтами тайлов.
var _light_open: Dictionary = {}
## После генерации и загрузки открытые двери надо найти в тайлах заново.
var _light_scan: bool = true
## Кто-то стоит в проёме — закрыть позже, с.
var _light_door_wait: float = 0.0
const LIGHT_DOOR_RETRY: float = 0.25


func _light_doors_reset() -> void:
	_light_open.clear()
	_light_scan = true
	_light_door_wait = 0.0


## После перестроения луча: створки, в которые бьёт луч, — открыть целиком (все
## связные клетки двери, до LIGHT_DOOR_GROUP_MAX), остальные открытые — закрыть.
## Если в проёме стоит герой, фантом или моб — не захлопываем, ждём.
func update_light_doors() -> void:
	if beams == null or not Net.is_authority() or tiles.size() != W * H:
		return
	if _light_scan:
		_light_scan = false
		_light_open.clear()
		var from: int = 0
		while true:
			var at: int = tiles.find(IDs.T.LIGHT_DOOR_OPEN, from)
			if at < 0:
				break
			_light_open[at] = true
			from = at + 1
	var want: Dictionary = {}
	for k in beams.lit_doors.keys():
		if want.has(int(k)):
			continue
		for j in light_door_group(int(k)):
			want[j] = true
	for idx in want.keys():
		if tiles[idx] == IDs.T.LIGHT_DOOR:
			set_tile(idx % W, idx / W, IDs.T.LIGHT_DOOR_OPEN)
			_door_sound(cell_to_world(Vector2i(idx % W, idx / W)), 1.5)
			# Ворота (ADR-038) — за реальное открытие своим лучом, один раз на источник.
			if is_instance_valid(Game.star_echo):
				for source in beams.lit_doors.get(idx, []):
					Game.star_echo.worked(source, 6)
		_light_open[idx] = true
	var waiting: bool = false
	for idx in _light_open.keys():
		if want.has(idx):
			continue
		if tiles[idx] != IDs.T.LIGHT_DOOR_OPEN:
			_light_open.erase(idx)
			continue
		var c: Vector2i = Vector2i(idx % W, idx / W)
		if _body_in_cell(c):
			waiting = true
			continue
		set_tile(c.x, c.y, IDs.T.LIGHT_DOOR)
		_door_sound(cell_to_world(c), 0.8)
		_light_open.erase(idx)
	_light_door_wait = LIGHT_DOOR_RETRY if waiting else 0.0


## Створку считает хост: её звук слышат и герои рядом по сети.
func _door_sound(at: Vector2, pitch: float) -> void:
	Sfx.play_at("place", at, -14.0, pitch)
	if Net.is_host():
		NetPlayers.send_sound(at, "place", -14.0, pitch)


## Связные клетки двери на луче (закрытые и открытые) вокруг idx, не больше группы.
func light_door_group(idx: int) -> Array[int]:
	var out: Array[int] = []
	var seen: Dictionary = {idx: true}
	var q: Array[int] = [idx]
	while not q.is_empty() and out.size() < Balance.LIGHT_DOOR_GROUP_MAX:
		var i: int = q.pop_front()
		var t: int = tiles[i]
		if t != IDs.T.LIGHT_DOOR and t != IDs.T.LIGHT_DOOR_OPEN:
			continue
		out.append(i)
		var x: int = i % W
		var y: int = i / W
		for o in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
			var nx: int = x + o.x
			var ny: int = y + o.y
			if nx < 0 or ny < 0 or nx >= W or ny >= H:
				continue
			var ni: int = ny * W + nx
			if not seen.has(ni):
				seen[ni] = true
				q.append(ni)
	return out


## В клетке стоит герой, фантом или котик-моб: дверь не захлопывать.
func _body_in_cell(c: Vector2i) -> bool:
	var r: Rect2 = Rect2(Vector2(c * TILE), Vector2(TILE, TILE)).grow(-1.0)
	var heroes: Array = Game.players if not Game.players.is_empty() else [Game.local_player]
	for h in heroes:
		if h != null and is_instance_valid(h) and not bool(h.get("dead")):
			var hp: Vector2 = (h as Node2D).global_position
			if Rect2(hp - Vector2(6.0, 11.0), Vector2(12.0, 22.0)).intersects(r):
				return true
	for group in ["phantom", "cat_mob"]:
		for n in get_tree().get_nodes_in_group(group):
			if is_instance_valid(n) and Rect2((n as Node2D).global_position - Vector2(6.0, 8.0),
					Vector2(12.0, 16.0)).intersects(r):
				return true
	return false


## Свет луча: на каждую клетку — источник 20 px. Белый ярче. Старые ручки
## снимаются целиком: погасшая клетка не должна продолжать светить.
func _apply_beam_lights() -> void:
	for c in _beam_lights.keys():
		remove_light_source(_beam_lights[c])
	_beam_lights.clear()
	# Только «сильные» лучи: тонкий луч огонька (docs/logic.md) не светит и фантомов не гонит.
	for c in beams.strong_cells.keys():
		var mask: int = int(beams.strong_cells[c])
		if mask == 0:
			continue
		var power: float = Balance.BEAM_LIGHT_WHITE if mask == Beams.W else Balance.BEAM_LIGHT
		_beam_lights[c] = add_light_source(cell_to_world(c), Balance.BEAM_LIGHT_RADIUS, power)


## Подпись набора обрывов. Сообщение — только когда набор сменился, не каждый кадр.
var _beam_break_sig: int = 0


## Короткое сообщение, если луч упёрся в стену или не дотянулся.
## Рядом с обрывом приёмник (маяк, сирена, ядро) — говорим, что он теряет свет.
func _note_beam_breaks() -> void:
	if beams == null:
		return
	var sig: int = _beam_break_signature()
	if sig == _beam_break_sig:
		return
	_beam_break_sig = sig
	if beams.break_points.is_empty():
		return
	var wall: bool = false
	var budget: bool = false
	var sink: String = ""
	for p in beams.break_points:
		if not MachineBase.said_near(cell_to_world(p["cell"])):
			continue   # общий мир: луч соседа упёрся в стену у него, а не у тебя
		var near: String = _beam_sink_near(p["cell"])
		if str(p.get("reason", "")) == "wall":
			if near == "" and _beam_through_water(p["cell"]):
				continue   # светили в воду: стены там нет, луч кончился на дне
			wall = true
		else:
			budget = true
		if sink == "":
			sink = near
	var text: String = ""
	var color: Color = Color(1.0, 0.78, 0.45)
	if wall:
		text = Tr.s("Луч упёрся в стену")
		if sink != "":
			text = Tr.s("Луч упёрся в стену. %s теряет свет") % sink
	elif budget:
		text = Tr.s("Свет не дотянулся")
		color = Color(0.45, 0.9, 0.85)
		if sink != "":
			text = Tr.s("Свет не дотянулся. %s теряет свет") % sink
	# Крутишь зеркало — луч упирается в стену на каждом щелчке: одну и ту же строку
	# не повторяем чаще раза в BEAM_NOTE_GAP секунд, иначе она вытесняет из ленты всё остальное.
	var now: float = Time.get_ticks_msec() * 0.001
	if text != "" and (text != _beam_note_text or now - _beam_note_at > BEAM_NOTE_GAP):
		_beam_note_text = text
		_beam_note_at = now
		Game.notify(text, color)


const BEAM_NOTE_GAP: float = 12.0
var _beam_note_text: String = ""
var _beam_note_at: float = -100.0


func _beam_break_signature() -> int:
	var h: int = beams.break_points.size() * 53
	for p in beams.break_points:
		var c: Vector2i = p["cell"]
		h = (h * 33) ^ (c.x * 73856093) ^ (c.y * 19349663) ^ int(p["color"])
		h ^= 1 if str(p["reason"]) == "budget" else 2
	return h


## Луч пришёл в эту клетку по воде.
func _beam_through_water(cell: Vector2i) -> bool:
	for d: Vector2i in Beams.DIR:
		if beams.cells.has(cell - d) and DB.is_liquid(get_tile_v(cell - d)):
			return true
	return false


## Приёмник в клетке обрыва или в соседней: он и есть тот, кто теряет свет.
func _beam_sink_near(cell: Vector2i) -> String:
	for d in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var m = machines.get(cell + d)
		if m == null or not is_instance_valid(m):
			continue
		if not m.has_method("beam_receive"):
			continue
		var kind: String = str(m.get("kind"))
		if kind == "Pharos":
			return Tr.s("Маяк")
		if kind == "Siren":
			return Tr.s("Сирена")
		if kind == "RainbowCore":
			return Tr.s("Ядро")
		return Tr.s("Приёмник")
	return ""


## Источник света от машины (прожектор). Возвращает ручку для remove_light_source.
## Радиус больше чанка — в отдельный короткий список, чтобы light_at во всём
## мире не начал просматривать 5×5 чанков вместо 3×3.
func add_light_source(pos: Vector2, radius: float, power: float) -> Dictionary:
	var entry: Dictionary = {"pos": pos, "radius": radius, "power": power}
	_extra_lights.append(entry)
	_light_attach(entry)
	return entry


## Убрать источник, выданный add_light_source. Чужая/старая ручка — без ошибок.
func remove_light_source(entry: Dictionary) -> void:
	if entry.is_empty():
		return
	var known: bool = false
	for i in range(_extra_lights.size()):
		if is_same(_extra_lights[i], entry):
			_extra_lights.remove_at(i)
			known = true
			break
	if not known:
		return   # ручка прошлого мира: generate() уже всё сбросил
	for i in range(lights.size()):
		if is_same(lights[i], entry):
			lights.remove_at(i)
			break
	for i in range(_big_lights.size()):
		if is_same(_big_lights[i], entry):
			_big_lights.remove_at(i)
			_rebuild_big_flat()
			return
	_light_unregister(entry, world_to_cell(entry["pos"]))


func _light_attach(entry: Dictionary) -> void:
	lights.append(entry)
	if float(entry["radius"]) > float(TILE * LIGHT_CHUNK):
		_big_lights.append(entry)
		_rebuild_big_flat()
	else:
		_light_register(entry, world_to_cell(entry["pos"]))


func _rebuild_big_flat() -> void:
	var f: PackedFloat32Array = PackedFloat32Array()
	for i in range(_big_lights.size()):
		var e: Dictionary = _big_lights[i]
		var p: Vector2 = e["pos"]
		var r: float = float(e["radius"])
		var box: Rect2 = Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0)
		_big_rect = box if i == 0 else _big_rect.merge(box)
		f.push_back(p.x)
		f.push_back(p.y)
		f.push_back(r * r)
		f.push_back(float(e["power"]))
	_big_flat = f


## После полной пересборки света — вернуть источники машин.
func _relight_sources() -> void:
	_big_lights.clear()
	_big_flat = PackedFloat32Array()
	for e in _extra_lights:
		_light_attach(e)


# ------------------------------------------------------------ СВЕТ

## Индекс чанка в массивах реестра. LIGHT_CHUNK == 8, поэтому деление — сдвиг на 3.
static func _chunk_index(cell: Vector2i) -> int:
	return (cell.y >> 3) * LIGHT_CHUNKS_X + (cell.x >> 3)


## Пересоздаёт пустые чанки реестра света.
func _reset_light_chunks() -> void:
	_light_chunks.clear()
	_light_flat.clear()
	for i in range(LIGHT_CHUNKS_X * LIGHT_CHUNKS_Y):
		_light_chunks.append([] as Array[Dictionary])
		_light_flat.append(PackedFloat32Array())


## Кладёт источник в чанк хэша.
func _light_register(entry: Dictionary, cell: Vector2i) -> void:
	var idx: int = _chunk_index(cell)
	var bucket: Array = _light_chunks[idx]
	bucket.append(entry)
	# Числовое зеркало чанка: x, y, r², power. В light_at словари не трогаем.
	var flat: PackedFloat32Array = _light_flat[idx]
	var pos: Vector2 = entry["pos"]
	var r: float = float(entry["radius"])
	flat.push_back(pos.x)
	flat.push_back(pos.y)
	flat.push_back(r * r)
	flat.push_back(float(entry["power"]))
	_light_flat[idx] = flat
	if r > _light_max_radius:
		_light_max_radius = r
		_light_reach = maxi(1, int(ceil(r / float(TILE * LIGHT_CHUNK))))


## Убирает источник из чанка хэша.
func _light_unregister(entry: Dictionary, cell: Vector2i) -> void:
	var idx: int = _chunk_index(cell)
	var bucket: Array = _light_chunks[idx]
	var at: int = -1
	for i in range(bucket.size()):
		if is_same(bucket[i], entry):
			at = i
			break
	if at < 0:
		return
	bucket.remove_at(at)
	var flat: PackedFloat32Array = _light_flat[idx]
	if flat.size() >= (at + 1) * 4:
		for k in range(4):
			flat.remove_at(at * 4)
		_light_flat[idx] = flat


## Добавляет источник света от тайла (светящиеся руды, кристаллы, лава).
func _light_add_tile(cell: Vector2i, power: float) -> void:
	var entry: Dictionary = {
		"pos": cell_to_world(cell),
		"radius": LIGHT_BASE_RADIUS + power * LIGHT_RADIUS_PER_POWER,
		"power": power,
	}
	lights.append(entry)
	_light_cells[cell] = entry
	_light_register(entry, cell)


## Убирает источник света от тайла.
func _light_remove_tile(cell: Vector2i) -> void:
	if not _light_cells.has(cell):
		return
	var entry: Dictionary = _light_cells[cell]
	# Ищем по ссылке, а не по значению: сравнение словарей по содержимому дорогое.
	for i in range(lights.size()):
		if is_same(lights[i], entry):
			lights.remove_at(i)
			break
	_light_unregister(entry, cell)
	_light_cells.erase(cell)


## Статический источник (вентиляция, терминал, релей) — не привязан к тайлу.
func _light_add_static(cell: Vector2i, radius: float, power: float) -> void:
	var entry: Dictionary = {
		"pos": cell_to_world(cell),
		"radius": radius,
		"power": power,
	}
	lights.append(entry)
	_light_register(entry, cell)


## Полная пересборка реестра света. Дёргается только при генерации мира и sync_all().
func _rebuild_lights() -> void:
	lights.clear()
	_light_cells.clear()
	_reset_light_chunks()
	_light_max_radius = 0.0
	_light_reach = 1
	var light_tbl: PackedByteArray = _tile_flag_table(false)
	for y in range(H):
		var row: int = y * W
		for x in range(W):
			var id: int = tiles[row + x]
			if light_tbl[id] != 0:
				_light_add_tile(Vector2i(x, y), _tile_light_pow[id])
	for v in vents:
		_light_add_static(v, 26.0, 0.35)
	for c in terminals:
		_light_add_static(c, 40.0, 0.4)
	# Свет лагеря — от светокристаллов. Ядро светит само, когда его поставят.
	_relight_sources()


## Точечное обновление света вокруг изменённой клетки.
## Меняется только источник в самой клетке — никакого перебора всего мира.
func _update_lights_around(x: int, y: int) -> void:
	var cell: Vector2i = Vector2i(x, y)
	var old_power: float = 0.0
	if _light_cells.has(cell):
		old_power = float(_light_cells[cell]["power"])
	var new_power: float = _tile_light_pow[tiles[y * W + x]]
	if old_power == new_power:
		return
	_light_remove_tile(cell)
	if new_power > LIGHT_MIN:
		_light_add_tile(cell, new_power)


## Суммарный свет в клетке: складываем источники из соседних чанков хэша.
## Ходим по числовому зеркалу чанка — без словарей в горячем цикле.
func light_at(c: Vector2i) -> float:
	var total: float = 0.0
	var cp: Vector2 = cell_to_world(c)
	var cx: int = c.x >> 3
	var cy: int = c.y >> 3
	var reach: int = _light_reach
	for y in range(cy - reach, cy + reach + 1):
		if y < 0 or y >= LIGHT_CHUNKS_Y:
			continue
		var row: int = y * LIGHT_CHUNKS_X
		for x in range(cx - reach, cx + reach + 1):
			if x < 0 or x >= LIGHT_CHUNKS_X:
				continue
			var flat: PackedFloat32Array = _light_flat[row + x]
			var n: int = flat.size() / 4
			for i in range(n):
				var o: int = i * 4
				var ddx: float = cp.x - flat[o]
				var ddy: float = cp.y - flat[o + 1]
				if ddx * ddx + ddy * ddy < flat[o + 2]:
					total += flat[o + 3]
	# Дальнобойные источники (прожекторы, #31) — отдельным коротким списком:
	# в чанки их не кладём, чтобы не раздувать _light_reach для всего мира.
	# Рамка всех дальнобойных источников: вдали от прожекторов список не смотрим.
	if _big_flat.is_empty() or not _big_rect.has_point(cp):
		return total
	var big: PackedFloat32Array = _big_flat
	for i in range(big.size() / 4):
		var o: int = i * 4
		var ddx: float = cp.x - big[o]
		var ddy: float = cp.y - big[o + 1]
		if ddx * ddx + ddy * ddy < big[o + 2]:
			total += big[o + 3]
	return total


## Сколько из light_at(c) дают тайлы вида tid — например, лава Огненному червю: своё
## свечение лавы он светом не считает (GiantWorm.scary_light).
func tile_light_near(c: Vector2i, tid: int) -> float:
	if tid < 0 or tid >= _tile_light_pow.size() or _tile_light_pow[tid] <= LIGHT_MIN:
		return 0.0
	var power: float = _tile_light_pow[tid]
	var radius: float = LIGHT_BASE_RADIUS + power * LIGHT_RADIUS_PER_POWER
	var reach: int = int(ceil(radius / float(TILE)))
	var cp: Vector2 = cell_to_world(c)
	var total: float = 0.0
	for y in range(maxi(c.y - reach, 0), mini(c.y + reach, H - 1) + 1):
		for x in range(maxi(c.x - reach, 0), mini(c.x + reach, W - 1) + 1):
			if tiles[y * W + x] != tid:
				continue
			var entry = _light_cells.get(Vector2i(x, y))
			if entry == null:
				continue
			if cp.distance_squared_to(entry["pos"]) < float(entry["radius"]) * float(entry["radius"]):
				total += float(entry["power"])
	return total


## Источники света, чей радиус пересекает прямоугольник (в мировых координатах).
## Нужен для отсечения света вне камеры.
func get_lights_near(rect: Rect2) -> Array:
	var out: Array = []
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return out
	var reach: float = _light_max_radius
	var span: float = float(TILE * LIGHT_CHUNK)
	var x0: int = maxi(int(floor((rect.position.x - reach) / span)), 0)
	var x1: int = mini(int(floor((rect.end.x + reach) / span)), LIGHT_CHUNKS_X - 1)
	var y0: int = maxi(int(floor((rect.position.y - reach) / span)), 0)
	var y1: int = mini(int(floor((rect.end.y + reach) / span)), LIGHT_CHUNKS_Y - 1)
	for cy in range(y0, y1 + 1):
		var row: int = cy * LIGHT_CHUNKS_X
		for cx in range(x0, x1 + 1):
			var bucket: Array = _light_chunks[row + cx]
			for l in bucket:
				var p: Vector2 = l["pos"]
				var r: float = float(l["radius"])
				var dx: float = maxf(maxf(rect.position.x - p.x, p.x - rect.end.x), 0.0)
				var dy: float = maxf(maxf(rect.position.y - p.y, p.y - rect.end.y), 0.0)
				if dx * dx + dy * dy <= r * r:
					out.append(l)
	for l in _big_lights:
		var p: Vector2 = l["pos"]
		var r: float = float(l["radius"])
		var dx: float = maxf(maxf(rect.position.x - p.x, p.x - rect.end.x), 0.0)
		var dy: float = maxf(maxf(rect.position.y - p.y, p.y - rect.end.y), 0.0)
		if dx * dx + dy * dy <= r * r:
			out.append(l)
	return out


# ------------------------------------------------------------ СИНХРОНИЗАЦИЯ

## old — что стояло в клетке до правки (-1 — неизвестно): соседей, чья маска
## от правки не меняется (вода сменила воздух у стены), не перерисовываем.
func _set_cell_visual(x: int, y: int, id: int, old: int = -1) -> void:
	if not blind:   # выделенный сервер без окна клетки не рисует: некому смотреть
		# Уровень на границе 1/2 может сменить тайл, но не высоту общей кромки.
		if id == IDs.T.AIR and _water_px[y * W + x] > 0 and fluid[y * W + x] > 0:
			_draw_water_cell(y * W + x)
		elif id == IDs.T.AIR:
			tilemap.set_cell(Vector2i(x, y), 0, Vector2i(-1, -1))
		else:
			tilemap.set_cell(Vector2i(x, y), 0, _atlas_var[id * DB.VARIANTS + _cell_variant(x, y, id)])
		# ADR-003 V1: у четырёх соседей могла смениться маска открытых сторон.
		_refresh_cell(x, y - 1, old, id)
		_refresh_cell(x + 1, y, old, id)
		_refresh_cell(x, y + 1, old, id)
		_refresh_cell(x - 1, y, old, id)
	if decor:
		decor.on_cell(x, y)   # ADR-003 V2: декор столбца зависит от этой клетки


func _sync_all() -> void:
	if not tilemap:
		return
	if _bio_mid.size() != W:
		_build_biome_rows()
	if blind:
		# Выделенный сервер без окна клетки не рисует; декор сбрасываем, как всегда.
		if decor:
			decor.reset()
		return
	_attach_tiles()   # мир строят сразу после запуска: тайлы могли ещё не набраться
	# Пустые клетки пропускаем: тайлмап после очистки и так пуст.
	_flush_water_rows()
	# Вариант клетки (ADR-003 V1) считается здесь же, без вызовов на клетку:
	# маска открытых сторон, биом по глубине колонки, фактура по хэшу.
	var nv: int = DB.VARIANTS
	var av: Array = _atlas_var
	var op: PackedByteArray = _open_tbl
	var ta: int = DB.TEX_ALTS
	var am: int = DB.TEX_ALTS - 1      # фактур — степень двойки
	var mid: PackedInt32Array = _bio_mid
	var deep: PackedInt32Array = _bio_deep
	var surf: PackedByteArray = _bio_col   # поверхность по колонкам: снег, мицелий, мостовая города
	for y in range(H):
		var row: int = y * W
		# Края мира — общим путём (соседи за краем), середина — без проверок границ.
		var inner: bool = y > 0 and y < H - 1
		for x in range(W):
			var i: int = row + x
			var id: int = tiles[i]
			if _water_px[i] > 0:
				_draw_water_cell(i)
				continue
			if id == IDs.T.AIR:
				continue
			# Листва и гирлянда считают стороны по-своему (_side_open) — тоже общим путём.
			if not inner or x == 0 or x == W - 1 or id == IDs.T.FOLIAGE or id == IDs.T.GARLAND:
				tilemap.set_cell(Vector2i(x, y), 0, av[id * nv + _cell_variant(x, y, id)])
				continue
			var m: int = 0
			var n: int = tiles[i - W]
			if n != id and op[n] != 0:
				m = 1
			n = tiles[i + 1]
			if n != id and op[n] != 0:
				m |= 2
			n = tiles[i + W]
			if n != id and op[n] != 0:
				m |= 4
			n = tiles[i - 1]
			if n != id and op[n] != 0:
				m |= 8
			var bio: int = 2 if y >= deep[x] else (1 if y >= mid[x] else surf[x])
			var alt: int = ((x * 374761393 + y * 668265263) >> 15) & am
			tilemap.set_cell(Vector2i(x, y), 0, av[id * nv + (((bio * ta + alt) << 4) | m)])
	if decor:
		decor.reset()   # ADR-003 V2: декор флоры соберётся по тем же тайлам


# --- ADR-003 V1 (#103): вариант тайла в атласе -------------------------------
# Клетка атласа = тайл × биом по глубине × фактура (одна из DB.TEX_ALTS, по хэшу клетки) ×
# маска открытых сторон (1 верх, 2 право, 4 низ, 8 лево; сторона открыта, если
# сосед не твёрдый и не тот же тайл). Всё считается локально из тайлов и рельефа:
# в сохранение и в сеть по-прежнему идёт только id тайла (ADR-003 § 8).
# Глубины смены биомов — ADR-003 § 10 п. 3: средние пещеры с 25 % глубины
# колонки (как железо), глубина у лавы — с 55 % (кристаллы, лава).

const BIO_MID_DEPTH: float = 0.25
const BIO_DEEP_DEPTH: float = 0.55

var _atlas_var: Array = []                              # id * DB.VARIANTS + вариант -> клетка атласа
var _open_tbl: PackedByteArray = PackedByteArray()      # 1 — тайл не твёрдый: сторона к нему открыта
var _bio_mid: PackedInt32Array = PackedInt32Array()     # с какой строки колонки начинаются средние пещеры
var _bio_deep: PackedInt32Array = PackedInt32Array()    # с какой строки — глубина у лавы


## Границы биомов по колонкам: от рельефа, с неровной «ступенькой» ±1–2 клетки
## (пары колонок), чтобы граница не была линейкой. Зовётся после генерации и загрузки.
func _build_biome_rows() -> void:
	_bio_surface = Biomes.atlas_surface(biome)
	Village.biome = biome
	# Поверхность по колонкам: в Городе котиков улицы вымощены (city_span), вокруг — луг.
	_bio_col.resize(W)
	_bio_col.fill(_bio_surface)
	if city_span.x >= 0:
		for x in range(city_span.x, city_span.y + 1):
			_bio_col[x] = DB.BIO_PAVED
	_bio_mid.resize(W)
	_bio_deep.resize(W)
	for x in W:
		var top: int = surface[x] if surface.size() == W else SEA_LEVEL
		var span: float = float(H - top)
		var h: int = ((x >> 1) * 2654435761) >> 13
		_bio_mid[x] = top + int(span * BIO_MID_DEPTH) + (h & 3) - 1
		_bio_deep[x] = top + int(span * BIO_DEEP_DEPTH) + ((h >> 3) & 3) - 1


## Биом клетки: 0 поверхность, 1 средние пещеры, 2 глубина у лавы.
func biome_at(x: int, y: int) -> int:
	if _bio_mid.size() != W or x < 0 or x >= W:
		return 0
	return 2 if y >= _bio_deep[x] else (1 if y >= _bio_mid[x] else 0)


## Атласный «биом» поверхности (Biomes.atlas_surface): 0 — луг, 3 — снег, 4 — мицелий.
var _bio_surface: int = 0
## Он же по колонкам: у мостовой Города котиков свой (DB.BIO_PAVED), вокруг города — луг.
var _bio_col: PackedByteArray = PackedByteArray()


## Открыта ли сторона клетки с тайлом id к соседу n: от этого — кромка клетки в атласе.
## Листва и гирлянда — одна крона (ADR-012): друг к другу кромок не рисуют. Гирлянда смотрит
## только на листву: рядом её нет (в домике, под веткой, в воздухе) — все стороны открыты, и
## фонарик рисуется без листьев вокруг.
func _side_open(id: int, n: int) -> bool:
	if id == IDs.T.GARLAND:
		return n != IDs.T.FOLIAGE and n != IDs.T.GARLAND
	if id == IDs.T.FOLIAGE and n == IDs.T.GARLAND:
		return false
	return n != id and _open_tbl[n] != 0


func _cell_variant(x: int, y: int, id: int) -> int:
	if id == IDs.T.WATER:
		return _water_variant(y * W + x)
	var m: int = 0
	if id == IDs.T.FOLIAGE or id == IDs.T.GARLAND:
		m = (1 if _side_open(id, get_tile(x, y - 1)) else 0) | (2 if _side_open(id, get_tile(x + 1, y)) else 0) \
				| (4 if _side_open(id, get_tile(x, y + 1)) else 0) | (8 if _side_open(id, get_tile(x - 1, y)) else 0)
	else:
		var n: int = get_tile(x, y - 1)
		if n != id and _open_tbl[n] != 0:
			m = 1
		n = get_tile(x + 1, y)
		if n != id and _open_tbl[n] != 0:
			m |= 2
		n = get_tile(x, y + 1)
		if n != id and _open_tbl[n] != 0:
			m |= 4
		n = get_tile(x - 1, y)
		if n != id and _open_tbl[n] != 0:
			m |= 8
	var alt: int = ((x * 374761393 + y * 668265263) >> 15) & (DB.TEX_ALTS - 1)
	var bio: int = biome_at(x, y)
	if bio == 0:
		bio = _bio_col[x] if x >= 0 and x < _bio_col.size() else _bio_surface
	return DB.variant_index(bio, alt, m)


## Клетка атласа, которая должна стоять в (x, y) при текущих тайлах (тесты сверяют тайлмап).
func cell_atlas(x: int, y: int) -> Vector2i:
	_flush_water_rows()
	var id: int = get_tile(x, y)
	if id == IDs.T.AIR and in_bounds(x, y) and _water_px[y * W + x] > 0:
		id = IDs.T.WATER   # доля общей кромки: для физики здесь всего одна порция
	if id == IDs.T.AIR or not in_bounds(x, y):
		return Vector2i(-1, -1)
	return _atlas_var[id * DB.VARIANTS + _cell_variant(x, y, id)]


## Фактура летящего блока: старый материал приходит от хоста, даже если клетка уже пустая.
func blast_rock_atlas(c: Vector2i, material: int) -> Vector2i:
	return _atlas_var[material * DB.VARIANTS + _cell_variant(c.x, c.y, material)]


## Пересчёт варианта соседней клетки после правки рядом (воздух не трогаем — он пуст).
## was/now — тайл правленой клетки до и после: если сторона к ней у соседа как была
## открыта (или закрыта), так и осталась, перерисовывать нечего.
func _refresh_cell(x: int, y: int, was: int = -1, now: int = -1) -> void:
	if blind or not in_bounds(x, y):
		return
	var id: int = tiles[y * W + x]
	if id == IDs.T.AIR:
		return
	if was >= 0 and now >= 0 and _side_open(id, was) == _side_open(id, now):
		return
	tilemap.set_cell(Vector2i(x, y), 0, _atlas_var[id * DB.VARIANTS + _cell_variant(x, y, id)])


## Добавляет объект в мир (текущая сцена, иначе — сам World).
func add_world_node(n: Node) -> void:
	var host: Node = get_tree().current_scene
	if host == null:
		host = self
	host.add_child(n)


# ------------------------------------------------------------ ТУМАН ВОЙНЫ (#59)
## Битовая карта исследования: байт на клетку (0 — не видели, 1 — видели),
## одно поле для сохранения (#37). Открывается кругом вокруг героя (радиусы —
## Balance.FOG_*) и только при смене его клетки: стоя на месте, туман не стоит
## ничего. Слои тумана (мир — FogLayer, миникарта — HUD) карту не перебирают:
## они слушают explored_changed и пересчитывают только открытый прямоугольник.

## Открылись новые клетки; rect — их охватывающий прямоугольник, сами клетки
## (индексы y * W + x) — в explore_new, пока идёт рассылка сигнала.
signal explored_changed(rect: Rect2i)
## Карта заменена (новый мир или загрузка #37) — слоям пора пересобраться по ней.
signal explored_reset

var explored: PackedByteArray = PackedByteArray()
## Клетки выше рельефа генерации (World.surface), сменившиеся с прошлого кадра
## миникарты: постройки в небе. HUD разбирает и очищает список; переполнится —
## HUD пересоберёт небо целиком.
var sky_changes: PackedInt32Array = PackedInt32Array()
const SKY_CHANGES_MAX: int = 4096
## Сколько раз клетка мира стала твёрдой или перестала ею быть (set_tile). По этому счёту
## зоны копилок, которые текут по клеткам и упираются в стены, знают, что пора считать заново.
var solid_rev: int = 0
var explore_new: PackedInt32Array = PackedInt32Array()
var explore_cells: int = 0          ## сколько клеток открыто всего
# Замеры (сценарий fog_reveal): вызовы открытия, время на них, самый дорогой.
var explore_calls: int = 0
var explore_us: int = 0
var explore_us_max: int = 0
var _explore_cell: Vector2i = Vector2i(-9999, -9999)


## Новая карта: всё закрыто, кроме круга вокруг точки старта.
func _reset_explored() -> void:
	explored.resize(W * H)
	explored.fill(0)
	explore_cells = 0
	_explore_cell = Vector2i(-9999, -9999)
	explored_reset.emit()
	var c: Vector2i = world_to_cell(spawn_point)
	reveal_around(c, explore_radius_at(c))
	_yard_reveal()
	_city_reveal()


## Радиус обзора в клетке: на поверхности (и над ней) шире, под землёй уже.
func explore_radius_at(c: Vector2i) -> int:
	var x: int = clampi(c.x, 0, W - 1)
	if surface.is_empty() or c.y <= surface[x] + Balance.FOG_SURFACE_DEPTH:
		return Balance.FOG_RADIUS_SURFACE
	return Balance.FOG_RADIUS


## Радиус обзора героя p в клетке c: с подарком «Ночные глаза» (Perks) под землёй он шире.
## На поверхности и так видно далеко — там подарок ничего не добавляет.
func explore_radius_of(p, c: Vector2i) -> int:
	var r: int = explore_radius_at(c)
	if r != Balance.FOG_RADIUS or p == null or not is_instance_valid(p):
		return r
	var mask = p.get("perks")
	return r + Perks.sight(int(mask) if mask != null else 0)


func is_explored(c: Vector2i) -> bool:
	if c.x < 0 or c.y < 0 or c.x >= W or c.y >= H or explored.is_empty():
		return false
	return explored[c.y * W + c.x] != 0


## Открывает круг радиусом r клеток вокруг c. Возвращает число новых клеток.
## Закрытые клетки ряда ищет нативный find по срезу ряда, поэтому цикл скрипта
## идёт только по новым клеткам: ходьба по исследованному почти бесплатна,
## шаг в новое — пропорционален краю круга, а не его площади.
func reveal_around(c: Vector2i, r: int) -> int:
	if explored.is_empty():
		return 0
	var t0: int = Time.get_ticks_usec()
	explore_new.clear()
	var x_lo: int = W
	var x_hi: int = -1
	var y_lo: int = H
	var y_hi: int = -1
	var rr: float = (float(r) + 0.5) * (float(r) + 0.5)
	for y in range(maxi(0, c.y - r), mini(H - 1, c.y + r) + 1):
		var dy: int = y - c.y
		var hw: int = int(sqrt(rr - float(dy * dy)))
		var x0: int = maxi(0, c.x - hw)
		var x1: int = mini(W - 1, c.x + hw)
		if x1 < x0:
			continue
		var row: int = y * W + x0
		var seg: PackedByteArray = explored.slice(row, row + x1 - x0 + 1)
		var i: int = seg.find(0)
		if i < 0:
			continue
		y_lo = mini(y_lo, y)
		y_hi = y
		x_lo = mini(x_lo, x0 + i)
		while i >= 0:
			explored[row + i] = 1
			explore_new.append(row + i)
			x_hi = maxi(x_hi, x0 + i)
			i = seg.find(0, i + 1)
	var opened: int = explore_new.size()
	explore_calls += 1
	if opened > 0:
		explore_cells += opened
		explored_changed.emit(Rect2i(x_lo, y_lo, x_hi - x_lo + 1, y_hi - y_lo + 1))
	var us: int = Time.get_ticks_usec() - t0
	explore_us += us
	explore_us_max = maxi(explore_us_max, us)
	return opened


# --- Фонарик-светлячок (#1229, docs/cats.md): луч из лапы героя вперёд.
## Клетка, взгляд и «есть луч» своего героя на прошлом открытии луча (beam_tick).
var _beam_key: Vector3i = Vector3i(-9999, -9999, 0)


## Луч фонарика героя p: {"cell": клетка героя, "dir": куда светит}. Пусто — луча нет: в лапе не
## фонарик или герой наверху (там обзор и так шире луча).
func flashlight_beam(p) -> Dictionary:
	if p == null or not is_instance_valid(p) or not p.has_method("holds_flashlight") or not bool(p.call("holds_flashlight")):
		return {}
	var c: Vector2i = world_to_cell(p.global_position)
	if explore_radius_at(c) != Balance.FOG_RADIUS:
		return {}
	return {"cell": c, "dir": Vector2(1.0 if int(p.get("facing")) >= 0 else -1.0, 0.0)}


## Открыть луч героя p, если с прошлого раза (key) сменились клетка или взгляд. Возвращает новый
## ключ: его хранит тот, кто зовёт (свой герой — World, товарищи — NetWorld).
func beam_tick(p, c: Vector2i, key: Vector3i) -> Vector3i:
	var beam: Dictionary = flashlight_beam(p)
	if beam.is_empty():
		return Vector3i(-9999, -9999, 0)
	var now: Vector3i = Vector3i(c.x, c.y, int((beam["dir"] as Vector2).x))
	if now != key:
		reveal_cone(c, beam["dir"])
	return now


## Открывает конус от клетки c в сторону dir: не дальше Balance.FLASHLIGHT_REACH клеток, в полуугле
## FLASHLIGHT_HALF_ANGLE. Как и круг (reveal_around), сквозь камень. Возвращает число новых клеток.
func reveal_cone(c: Vector2i, dir: Vector2) -> int:
	if explored.is_empty():
		return 0
	var t0: int = Time.get_ticks_usec()
	explore_new.clear()
	var r: int = Balance.FLASHLIGHT_REACH
	var rr: float = (float(r) + 0.5) * (float(r) + 0.5)
	var cos_h: float = cos(deg_to_rad(Balance.FLASHLIGHT_HALF_ANGLE))
	var along: Vector2 = dir.normalized()
	var lo: Vector2i = Vector2i(W, H)
	var hi: Vector2i = Vector2i(-1, -1)
	for y in range(maxi(0, c.y - r), mini(H - 1, c.y + r) + 1):
		for x in range(maxi(0, c.x - r), mini(W - 1, c.x + r) + 1):
			var d: Vector2 = Vector2(float(x - c.x), float(y - c.y))
			var d2: float = d.length_squared()
			if d2 > rr or (d2 > 0.0 and d.dot(along) / sqrt(d2) < cos_h):
				continue
			var i: int = y * W + x
			if explored[i] != 0:
				continue
			explored[i] = 1
			explore_new.append(i)
			lo = Vector2i(mini(lo.x, x), mini(lo.y, y))
			hi = Vector2i(maxi(hi.x, x), maxi(hi.y, y))
	var opened: int = explore_new.size()
	explore_calls += 1
	if opened > 0:
		explore_cells += opened
		explored_changed.emit(Rect2i(lo, hi - lo + Vector2i.ONE))
	var us: int = Time.get_ticks_usec() - t0
	explore_us += us
	explore_us_max = maxi(explore_us_max, us)
	return opened


## Открывает готовый список клеток (белый маяк, #168). Не круг: только те,
## что передал маяк. Возвращает число новых. Сигнал и explore_new — как у круга,
## чтобы туман и миникарта пересчитали только открытый прямоугольник.
func reveal_cells(list: Array) -> int:
	if explored.is_empty() or list.is_empty():
		return 0
	var t0: int = Time.get_ticks_usec()
	explore_new.clear()
	var x_lo: int = W
	var x_hi: int = -1
	var y_lo: int = H
	var y_hi: int = -1
	for c in list:
		if not (c is Vector2i):
			continue
		var cell: Vector2i = c
		if cell.x < 0 or cell.y < 0 or cell.x >= W or cell.y >= H:
			continue
		var idx: int = cell.y * W + cell.x
		if explored[idx] != 0:
			continue
		explored[idx] = 1
		explore_new.append(idx)
		x_lo = mini(x_lo, cell.x)
		x_hi = maxi(x_hi, cell.x)
		y_lo = mini(y_lo, cell.y)
		y_hi = maxi(y_hi, cell.y)
	var opened: int = explore_new.size()
	explore_calls += 1
	if opened > 0:
		explore_cells += opened
		explored_changed.emit(Rect2i(x_lo, y_lo, x_hi - x_lo + 1, y_hi - y_lo + 1))
	var us: int = Time.get_ticks_usec() - t0
	explore_us += us
	explore_us_max = maxi(explore_us_max, us)
	return opened


## Множитель скорости фантома в точке. 1 — мороза нет. Синий маяк в
## PHAROS_BLUE_RADIUS клетках (Чебышёв) даёт PHAROS_BLUE_SLOW. Несколько
## маяков не складываются: холоднее 0.5 не бывает.
func slow_factor_at(pos: Vector2) -> float:
	var factor: float = 1.0
	if not pharos_blue.is_empty():
		var c: Vector2i = world_to_cell(pos)
		for m in pharos_blue:
			if not is_instance_valid(m):
				continue
			var r: int = int(m.blue_radius()) if m.has_method("blue_radius") else Balance.PHAROS_BLUE_RADIUS
			var mc: Vector2i = m.cell
			if maxi(absi(c.x - mc.x), absi(c.y - mc.y)) <= r:
				factor = Balance.PHAROS_BLUE_SLOW
				break
	return factor


## Купол, который накрывает клетку постройки, или null. Голубой маяк в
## PHAROS_DOME_RADIUS клетках (манхэттен), и только пока купол не погашен.
func dome_at(cell: Vector2i):
	for m in pharos_dome:
		if not is_instance_valid(m):
			continue
		if not bool(m.get("dome_up")):
			continue
		var r: int = int(m.dome_radius()) if m.has_method("dome_radius") else Balance.PHAROS_DOME_RADIUS
		var mc: Vector2i = m.cell
		if absi(cell.x - mc.x) + absi(cell.y - mc.y) <= r:
			return m
	return null


## Ближайший пурпурный маяк в радиусе, или null. Рой и тень идут к нему,
## а не к горелкам (ADR-005 § 5).
func lure_at(pos: Vector2, radius: float):
	var best = null
	var best_d: float = INF
	for m in pharos_lure:
		if not is_instance_valid(m):
			continue
		# Линза зовёт на 2 клетки дальше своего маяка, не чужого.
		var reach: float = radius
		if m.has_method("lure_px"):
			reach = float(m.lure_px())
		var d: float = pos.distance_to(m.global_position)
		if d >= reach or d >= best_d:
			continue
		best_d = d
		best = m
	return best


## Каждый кадр — одно сравнение клетки героя; круг открываем только при смене клетки.
func _explore_tick() -> void:
	var p = Game.player
	if p == null or not is_instance_valid(p) or explored.is_empty():
		return
	var c: Vector2i = world_to_cell(p.global_position)
	_beam_key = beam_tick(p, c, _beam_key)
	if c == _explore_cell:
		return
	_explore_cell = c
	reveal_around(c, explore_radius_of(p, c))
	# Макушка Большого дерева (ADR-012): с неё видно далеко.
	if yard_view(c):
		Game.notify("С макушки видно далеко — карта открылась!", Color(0.75, 1.0, 0.7))


# ------------------------------------------------------------ СОХРАНЕНИЕ (#37)
## Сетка мира для Save (scripts/core/save.gd): тайлы, уровни воды с очередью
## пересчёта, карта исследования и списки, которые меняются по ходу забега
## (прочитанные терминалы уходят из terminals). Постройки пишет Save сам —
## через MachineBase.save_state(). Сжимает файл целиком Save.

## Сколько клеток поменяла последняя загрузка (замер).
var load_changed_cells: int = 0

## С какой строки в столбце x рисуется задняя стена: под рельефом или под срезом взрыва.
func wall_top(x: int) -> int:
	var top: int = surface[x] if x >= 0 and x < surface.size() else SEA_LEVEL
	return maxi(top, int(sky_cut.get(x, 0)))


## Открыть небу столбцы воронки: rows — столбец → новая строка начала стены. Срез только
## опускает стену; столбец, где стена уже ниже, не трогаем.
func cut_sky(rows: Dictionary[int, int]) -> int:
	var changed: int = 0
	for x: int in rows:
		if x >= 0 and x < W and rows[x] > wall_top(x) and rows[x] < H:
			sky_cut[x] = rows[x]
			changed += 1
	if changed > 0:
		relief_changed.emit()
	return changed


## Срез стены для файла: пары «столбец, строка» по возрастанию столбца.
func _sky_cut_rows() -> PackedInt32Array:
	var out := PackedInt32Array()
	var columns: Array = sky_cut.keys()
	columns.sort()
	for x: int in columns:
		out.append(x)
		out.append(sky_cut[x])
	return out


func save_state() -> Dictionary:
	var signs: Array = []
	for c in ruin_caches:
		signs.append(is_instance_valid(c["sign"]) and bool(c["sign"].announced))
	return {
		"w": W, "h": H,
		# Где стоит деревня (docs/hidden_village.md): на траве, в небе или в пещере. По сиду
		# это место считает генератор, а он от версии к версии меняется — файл помнит сам.
		"village_mode": village_mode,
		# Дорога в спрятанный Мурград уже проложена в клетках этого мира (VILLAGE_WAY).
		"village_way": VILLAGE_WAY,
		# Проходы под курортом уже открыты в клетках этого мира (SKI_ARCHES).
		"ski_arches": SKI_ARCHES,
		# Раскладка Города котиков в клетках этого мира (CITY_LAYOUT; 0 — города нет).
		"city": CITY_LAYOUT if city_span.x >= 0 else 0,
		"tiles": tiles.duplicate(),
		"fluid": fluid.duplicate(),
		"fluid_queue": _fluid_queue.duplicate(),
		"fluid_timer": _fluid_timer,
		"explored": explored.duplicate(),
		"surface": surface.duplicate(),
		"sky_cut": _sky_cut_rows(),
		"terminals": Array(terminals),
		"terminal_chapters": terminal_chapters.duplicate(),
		"vents": Array(vents),
		"beacon_cell": beacon_cell,
		"camp_chest_cell": camp_chest_cell,
		"spawn_point": spawn_point,
		"start_cell": start_cell,
		"camp_spawn": camp_spawn,
		"ruin_signs": signs,
		# Оборона (#31): шлюзы и решётки с их HP (реестры, которые ведёт set_tile).
		"airlocks": airlocks.keys(),
		"vents_sealed": vents_sealed.duplicate(),
		# Небесный тайник (#60): подходили ли к обломку, открыт ли сундук (обрывок выдан).
		"sky": _sky_save(),
		# Отрастание (#174): цель — перепись этого мира, а не пересчёт по уже изменённым тайлам.
		"ore_initial": ore_initial.duplicate(),
		"ore_regrow_dawns": ore_regrow_dawns,
		# Обшивка (#312): только ненулевые клетки. Старый файл поля не имеет — пусто.
		"sheath": sheath_save(),
		# Могилки героев (Graves): старый файл — без них.
		"graves": _graves_to_save(),
		# Фонтан желаний: цветы в чаше. Старый файл — пусто.
		"fountain_flowers": fountain_flowers,
		# Канатка: канаты и гондолы. Старый файл — пусто.
		"cable": cableway.state_dict() if cableway != null else {},
	}


func _sky_save() -> Dictionary:
	var wreck = sky_cache.get("wreck")
	if wreck == null or not is_instance_valid(wreck):
		return {}
	return {"announced": bool(wreck.announced), "opened": bool(wreck.opened)}


## Положить сетку из файла поверх мира того же сида: тайлмап, свет и сетка пути
## правятся в отличающихся клетках, слои тумана пересобираются по explored_reset.
## false — размеры не сходятся.
func load_state(d: Dictionary) -> bool:
	var n: int = W * H
	var t: PackedByteArray = d.get("tiles", PackedByteArray())
	var f: PackedByteArray = d.get("fluid", PackedByteArray())
	var e: PackedByteArray = d.get("explored", PackedByteArray())
	if int(d.get("w", 0)) != W or int(d.get("h", 0)) != H or t.size() != n or f.size() != n \
			or e.size() != n:
		return false
	BirdSplash.clear_world()
	# Тайлмап, сетка пути и свет уже соответствуют текущим тайлам (мир того же
	# сида или только что сгенерирован) — правим только отличающиеся клетки.
	# Ряды сравниваются нативно: цикл скрипта идёт лишь по изменённым рядам.
	var old: PackedByteArray = tiles
	tiles = t.duplicate()
	_light_doors_reset()
	load_changed_cells = 0
	for y in H:
		var row: int = y * W
		if old.slice(row, row + W) == tiles.slice(row, row + W):
			continue
		for x in W:
			if old[row + x] == tiles[row + x]:
				continue
			load_changed_cells += 1
			if tilemap:
				_set_cell_visual(x, y, tiles[row + x])
			_update_astar(x, y)
			_update_lights_around(x, y)
	if not blind and fluid != f:
		for y in H:
			var row: int = y * W
			if fluid.slice(row, row + W) != f.slice(row, row + W):
				_water_rows[y] = Vector2i(0, W - 1)
	fluid = f.duplicate()
	_flush_water_rows()
	_init_lava_from_tiles()
	explored = e.duplicate()
	# Срез стены: в старом файле ключа нет — стена под рельефом. Слой неба пересоберёт
	# рельеф по explored_reset в конце загрузки.
	sky_cut.clear()
	var cut: PackedInt32Array = d.get("sky_cut", PackedInt32Array())
	for i in range(0, cut.size() - 1, 2):
		if cut[i] >= 0 and cut[i] < W and cut[i + 1] > 0 and cut[i + 1] < H:
			sky_cut[cut[i]] = cut[i + 1]
	var s: PackedInt32Array = d.get("surface", PackedInt32Array())
	if s.size() == W and s != surface:
		surface = s.duplicate()
		# ADR-003 V1: границы биомов идут от рельефа — пересчитать и перерисовать.
		_build_biome_rows()
		if tilemap:
			_sync_all()
	# Очередь воды — как была: вода продолжит течь с того же шага.
	_fluid_queued.resize(n)
	_fluid_queued.fill(0)
	_fluid_queue = PackedInt32Array()
	for idx in PackedInt32Array(d.get("fluid_queue", PackedInt32Array())):
		_fluid_mark(idx)
	# В старом мире горб мог уснуть с пустой очередью. Будим только настоящий
	# перепад над водой; очередь уже текущей воды и плёнку не трогаем.
	if Net.is_authority() and _fluid_queue.is_empty():
		var wet: int = tiles.find(IDs.T.WATER)
		while wet >= 0 and wet + W < n:
			if _fluid_supported(wet + W) and _surface_drop(wet, wet % W, 2):
				_fluid_mark(wet)
			wet = tiles.find(IDs.T.WATER, wet + 1)
	_fluid_timer = float(d.get("fluid_timer", 0.0))
	terminals.clear()
	for c in d.get("terminals", []):
		terminals.append(c)
	terminal_chapters = Dictionary(d.get("terminal_chapters", terminal_chapters)).duplicate()
	vents.clear()
	for v in d.get("vents", []):
		vents.append(v)
	beacon_cell = d.get("beacon_cell", beacon_cell)
	# Клетки дерева пришли из файла (#1471): двор по рисунку — заново, без строки «ушёл».
	_yard_cells_at = Vector2i(-1, -1)
	yard_recount()
	_yard_known = yard_stands()
	camp_chest_cell = d.get("camp_chest_cell", camp_chest_cell)
	spawn_point = d.get("spawn_point", spawn_point)
	# Блок «старт»: в файле без него котик начинает там же, где начинал, — у лагеря.
	start_cell = d.get("start_cell", NO_START)
	camp_spawn = d.get("camp_spawn", spawn_point)
	var signs: Array = d.get("ruin_signs", [])
	for i in mini(signs.size(), ruin_caches.size()):
		if is_instance_valid(ruin_caches[i]["sign"]):
			ruin_caches[i]["sign"].announced = bool(signs[i])
	airlocks.clear()
	for c in d.get("airlocks", []):
		airlocks[c] = true
	vents_sealed.clear()
	var vs = d.get("vents_sealed", {})
	if vs is Dictionary:
		for c in vs.keys():
			vents_sealed[c] = vs[c]
	var sky = d.get("sky", {})
	var wreck = sky_cache.get("wreck")
	if sky is Dictionary and not sky.is_empty() and wreck != null and is_instance_valid(wreck):
		wreck.announced = bool(sky.get("announced", false))
		wreck.opened = bool(sky.get("opened", false))
	explore_cells = explored.count(1)
	_explore_cell = Vector2i(-9999, -9999)
	if is_instance_valid(volcano):
		volcano.reset()
	explored_reset.emit()
	var oi: Dictionary = d.get("ore_initial", {})
	if oi is Dictionary and not oi.is_empty():
		# Перепись только что созданного мира того же сида: сколько каждой руды кладёт
		# генератор сейчас.
		var fresh: Dictionary = ore_initial.duplicate()
		ore_initial.clear()
		for k in oi.keys():
			ore_initial[str(k)] = int(oi[k])
		# Руды, которой в файле ещё не было (сера — в мирах старше резины): цель отрастания —
		# нынешняя норма генератора. Жилы проступят сами, по нескольку клеток за рассвет.
		for tid in REGROW_ORES:
			if not ore_initial.has(str(tid)):
				ore_initial[str(tid)] = int(fresh.get(str(tid), 0))
	elif ore_initial.is_empty():
		_census_ores()
	ore_regrow_dawns = int(d.get("ore_regrow_dawns", ore_regrow_dawns))
	sheath_load(d.get("sheath", PackedByteArray()), int(d.get("sheath_wide", 1)) != 0)
	if cableway != null:
		cableway.set_state(d.get("cable", {}) if d.get("cable", {}) is Dictionary else {})
	set_graves(d.get("graves", []) if d.get("graves", []) is Array else [])
	fountain_flowers = clampi(int(d.get("fountain_flowers", 0)), 0, VillageFountain.MAX_FLOWERS)
	var ff: VillageFountain = fountain()
	if ff != null:
		ff.flowers = fountain_flowers
	return true


# ------------------------------------------------------------ СЕТЬ (ADR-002, MP-C #88)
## Мир по сети (scripts/net/net_world.gd, § 4.2.1, D5). На хосте крюки set_tile,
## _set_airlock и _set_fluid_cell отмечают клетку «грязной» (флаг + список, без
## повторов); NetWorld раз в сетевой такт забирает списки и шлёт текущие значения
## батчем. Уровень воды отмечается и правкой тайла: set_tile сам меняет fluid.
## У клиента клетки ставятся net_apply_* — вода и оборона у него не считаются
## (Net.is_authority() в _fluid_tick и _defense_tick). В одиночной игре и у клиента
## _net_track = false: крюк — одно сравнение, поведение прежнее.

var _net_track: bool = false
var _net_tile_flag: PackedByteArray = PackedByteArray()
var _net_fluid_flag: PackedByteArray = PackedByteArray()
var _net_tiles: PackedInt32Array = PackedInt32Array()
var _net_fluid: PackedInt32Array = PackedInt32Array()


## Хост: включить/выключить учёт изменённых клеток (списки очищаются).
func net_track(on: bool) -> void:
	_net_track = on
	_net_tile_flag.resize(W * H)
	_net_tile_flag.fill(0)
	_net_fluid_flag.resize(W * H)
	_net_fluid_flag.fill(0)
	_net_tiles = PackedInt32Array()
	_net_fluid = PackedInt32Array()


func _net_mark_tile(idx: int) -> void:
	if _net_tile_flag[idx] == 0:
		_net_tile_flag[idx] = 1
		_net_tiles.append(idx)
	_net_mark_fluid(idx)


func _net_mark_fluid(idx: int) -> void:
	if _net_fluid_flag[idx] == 0:
		_net_fluid_flag[idx] = 1
		_net_fluid.append(idx)


## Хост: забрать изменённые с прошлого раза клетки {tiles, fluid} (индексы y·W + x).
func net_take_dirty() -> Dictionary:
	var t: PackedInt32Array = _net_tiles
	var f: PackedInt32Array = _net_fluid
	_net_tiles = PackedInt32Array()
	_net_fluid = PackedInt32Array()
	for i in t:
		_net_tile_flag[i] = 0
	for i in f:
		_net_fluid_flag[i] = 0
	return {"tiles": t, "fluid": f}


## Клиент: тайлы из батча хоста. Шлюз открывается/закрывается своим путём (картинка
## и звук, без пересчёта пути и света) — как у хоста. Терминал прочли — хост вычеркнул его сам, а сюда приходит
## только клетка: без нас он оставался бы непрочитанным до нового снимка, и E, миникарта и карточка звали бы к нему.
func net_apply_tiles(idx: PackedInt32Array, val: PackedByteArray) -> void:
	var n: int = W * H
	for k in idx.size():
		var i: int = idx[k]
		if i < 0 or i >= n:
			continue
		var id: int = val[k]
		var old: int = tiles[i]
		if old == id or id >= IDs.TILE_COUNT:
			continue
		var x: int = i % W
		var y: int = int(i / W)
		var lock_old: bool = old == IDs.T.AIRLOCK or old == IDs.T.AIRLOCK_OPEN
		var lock_new: bool = id == IDs.T.AIRLOCK or id == IDs.T.AIRLOCK_OPEN
		if lock_old and lock_new:
			_set_airlock(Vector2i(x, y), id == IDs.T.AIRLOCK_OPEN)
		else:
			if old == IDs.T.TERMINAL:
				terminals.erase(Vector2i(x, y))
			set_tile(x, y, id)


## Клиент: уровни воды из батча хоста. Тайл воды/воздуха выводится из уровня тем же
## правилом, что у хоста (_set_fluid_cell), и только в клетке, куда вода течёт.
func net_apply_fluid(idx: PackedInt32Array, val: PackedByteArray) -> void:
	var n: int = W * H
	for k in idx.size():
		var i: int = idx[k]
		if i < 0 or i >= n:
			continue
		fluid[i] = mini(int(val[k]), FLUID_MAX)
		if _fluid_open(tiles[i]):
			_set_fluid_cell(i % W, int(i / W))
	_flush_water_rows()


# ------------------------------------------------------------ СЕТЬ: ШЛЮЗЫ (ADR-002, MP-F #92)
## С товарищами шлюз открывается любому герою (живому) — по тому же
## правилу, что update_airlocks: герой в проёме — открыт; герой ближе
## AIRLOCK_OPEN_DIST_TILES и фантомов у шлюза нет — открыт. Один герой — прежний путь.


# ------------------------------------------------------------ МУРГРАД (docs/cats.md)
# Деревня котиков: пять домиков по рисунку ребёнка (VillageHouse — фасады, мимо
# них ходят, внутрь — по E у двери), нора разведчика под деревней и обсерватория
# звездочёта на летучем островке с лианой. У домиков — жители (VillageCat).
# Место — ровнее всего среди кандидатов слева и справа от базы, подальше от мелких
# руин и вентиляций; площадка выравнивается так же, как под базу.

## Полуширина площадки деревни, клеток.
const VILLAGE_HALF: int = 50
## Домики на улице — стили VillageHouse.STYLES слева направо. Сами дома собирает
## VillageHouse.generate() по сиду мира: ширина участка у каждого своя.
const VILLAGE_STREET: Array[int] = [0, 1, 2, 3, 4]
## Улица: от и до (клетки от центра), минимальный участок дома и зазор между ними.
const VILLAGE_STREET_X: Vector2i = Vector2i(-34, 38)
const VILLAGE_LOT_MIN: int = 9
const VILLAGE_LOT_MAX: int = 18
const VILLAGE_SALT: int = 0x6D757267
## Нора разведчика: стиль, комната под деревней — сдвиг, глубина пола, ширина.
const VILLAGE_BURROW: Array = [5, 44, 14, 12]
## Небесный островок звездочёта: стиль, левый край, высота над полом, ширина.
## Обсерватория — на участке VILLAGE_SKY_DOME слева, справа — котик и свечник с лианой.
const VILLAGE_SKY: Array = [6, -50, 21, 12]
const VILLAGE_SKY_DOME: int = 9
## Кандидаты центра деревни: сдвиг от базы, клеток.
const VILLAGE_OFFSETS: Array[int] = [80, -80, 100, -100, 124, -124, 150, -150, 176, -176]

## Центр деревни (клетка пола; x = -1 — деревни в этом мире нет).
var village_cell: Vector2i = Vector2i(-1, -1)

# ------------------------------------------------ СПРЯТАННЫЙ МУРГРАД (docs/hidden_village.md)
## Отзыв: «деревню прятать по всей карте… на небе или под землёй глубоко, чтоб искать
## было интересно, а не просто пройтись по земле». Где стоит — по сиду мира и краю.
const V_SURFACE: int = 0
const V_SKY: int = 1
const V_DEEP: int = 2
const VILLAGE_MODE_SALT: int = 0x48494445   # «HIDE»
## Шансы [трава, небо, глубина] по краю. Город котиков — на виду.
const VILLAGE_MODE_ODDS: Dictionary = {
	"meadow": [0.4, 0.3, 0.3], "snow": [0.25, 0.25, 0.5], "mushroom": [0.3, 0.3, 0.4],
	"mountains": [0.2, 0.5, 0.3], "hell": [0.2, 0.5, 0.3], "city": [1.0, 0.0, 0.0],
	"forest": [0.5, 0.2, 0.3],   # Ёлочный лес: деревня чаще в чаще, на траве
	"bones": [0.3, 0.2, 0.5],   # Костяной край: чаще в пещере — с древними костями
}
## Спрятанная деревня — подальше от лагеря: с лагеря не видно.
const VILLAGE_HIDE_OFFSETS: Array[int] = [110, -110, 125, -125, 140, -140, 155, -155, 170, -170,
		185, -185, 200, -200, 215, -215, 230, -230, 245, -245]
## Остров: пол над самой высокой травой под ним; толщина; нора в толще; звездочёт выше.
const VILLAGE_SKY_LIFT: int = 18
const VILLAGE_SKY_TOP: int = 20
const VILLAGE_ISLAND_DEPTH: int = 11
const VILLAGE_ISLAND_GAP: int = 6
const VILLAGE_ISLAND_BELLY: int = 5
const VILLAGE_ISLAND_BURROW: int = 9
const VILLAGE_SKY_STAR: int = 13
## Пещера: пол под самой низкой травой над ней (пробуем глубины по очереди: руины и
## вентиляции не задеваем); высота свода (двухэтажный дом с крышей).
const VILLAGE_DEEP_TRIES: Array[int] = [36, 44, 52, 60, 30, 68]
## Сдвиги пещеры от мест-кандидатов, клеток: сначала все кандидаты как есть (где место было,
## пещера там же), потом со сдвигом в обе стороны. Без сдвигов руины и вентиляции закрывали
## все места в каждом восьмом мире луга, и деревня, которой выпала глубина, молча вставала
## на траву (сид 777).
const VILLAGE_DEEP_SHIFTS: Array[int] = [0, 24, -24, 48, -48]
## Нигде не вышло и так — те же места на глубинах между VILLAGE_DEEP_TRIES через столько клеток.
const VILLAGE_DEEP_STEP: int = 2
const VILLAGE_CAVE_H: int = 16
## Таблички «Мурград →» по траве от лагеря: шаг, клеток.
const VILLAGE_SIGN_STEP: int = 36
## Где деревня (V_*). Принудительно — village_force (−1 — по сиду): раннер сценариев
## ставит V_SURFACE старым сценариям деревни, hidden_village проверяет все три.
var village_mode: int = V_SURFACE
var village_force: int = -1
## Мир без деревни: загрузка сравнивает его с обычным, чтобы узнать клетки Мурграда и
## достроить его в мире, записанном до появления деревни (Save._fit_village).
var village_skip: bool = false
## Доля клеток улицы, где в сетке тайлов твёрдый пол и свободно над ним, — с неё деревня
## «стоит на своём месте» (village_fits).
const VILLAGE_FIT: float = 0.6


## Клетки генератора — поверх мира из файла: idx — номера клеток (y * W + x), val — их тайлы,
## grass — высота травы по столбцам от того же генератора. Так в мир, записанный до
## появления Мурграда, достраивается деревня. Клетки с постройками игрока не трогаем.
## Возвращает, сколько клеток изменилось.
func stamp_cells(idx: PackedInt32Array, val: PackedByteArray, grass: PackedInt32Array, keep_built: bool = false) -> int:
	var changed: int = 0
	var columns: Dictionary = {}
	for k in idx.size():
		var i: int = idx[k]
		var c: Vector2i = Vector2i(i % W, i / W)
		columns[c.x] = true
		if machines.has(c) or tiles[i] == val[k]:
			continue
		# keep_built: то, что поставил игрок (блоки, стены, двери, фонари), остаётся на месте.
		if keep_built and not _wild_tile(tiles[i]):
			continue
		set_tile(c.x, c.y, val[k])
		changed += 1
	if grass.size() == W and surface.size() == W:
		for x in columns.keys():
			surface[int(x)] = grass[int(x)]
	return changed


## Тайл — природа (воздух, порода, трава, дерево, вода), а не постройка: такие клетки
## генератор вправе заменить, когда достраивает мир из файла прежней версии.
func _wild_tile(t: int) -> bool:
	match t:
		IDs.T.AIR, IDs.T.STONE, IDs.T.DIRT, IDs.T.GRASS, IDs.T.SAND, IDs.T.SANDSTONE, IDs.T.MOSS, \
				IDs.T.TREE, IDs.T.LEAVES, IDs.T.WATER, IDs.T.COPPER_ORE, IDs.T.IRON_ORE, IDs.T.COAL_ORE, \
				IDs.T.CRYSTAL_ORE, IDs.T.SCRAP_ORE, IDs.T.SULFUR_ORE, IDs.T.GEL, IDs.T.FOSSIL, IDs.T.OBSIDIAN:
			return true
	return false


## Таблички руин — туда, где руины стоят в этом мире. Место таблички и сундука тайника считает
## генератор, а сами руины приходят клетками из файла: в старом мире часть руин стоит не там,
## где их ставит новая версия, и таблички оказывались в породе. Руину узнаём по терминалу с её
## главой журнала (terminal_chapters из файла): табличка — на полу комнаты левее терминала,
## тайник — постоянный сундук рядом. Руины с такой главой нет — табличка прячется.
## Возвращает, сколько табличек переставлено.
func refit_ruin_signs() -> int:
	var moved: int = 0
	for rc in ruin_caches:
		var sign = rc.get("sign")
		var sign_lost: bool = is_instance_valid(sign) and is_solid_cell(rc["sign_cell"])
		var chest_lost: bool = not (machines.get(rc["cell"]) is Chest)
		if not sign_lost and not chest_lost:
			continue
		var term: Vector2i = Vector2i(-1, -1)
		for tc in terminal_chapters.keys():
			if int(terminal_chapters[tc]) == Lore.BASE_TERMINALS + int(rc["index"]):
				term = tc
				break
		if term.x < 0 or get_tile_v(term) != IDs.T.TERMINAL:
			if sign_lost:
				(sign as Node2D).visible = false
			continue
		# Тайник — постоянный сундук в комнате руины, рядом с её терминалом.
		if chest_lost:
			for dx in range(-14, 15):
				var m = machines.get(Vector2i(term.x + dx, term.y))
				if m is Chest and bool((m as Chest).permanent):
					rc["cell"] = (m as Chest).cell
					rc["chest"] = m
					moved += 1
					break
		if not sign_lost:
			continue
		var spot: Vector2i = Vector2i(-1, -1)
		for dx in range(1, 14):
			var c: Vector2i = Vector2i(term.x - dx, term.y)
			if is_solid_cell(c):
				# Обломок на полу (над ним воздух) — табличка встаёт на него; порода в две клетки
				# высотой — стена комнаты. Обломок у самого терминала прятал табличку (#1143).
				c += Vector2i(0, -1)
				if is_solid_cell(c):
					break   # стена комнаты
			if is_solid_cell(c + Vector2i(0, 1)) and not machines.has(c):
				spot = c
		if spot.x < 0:
			(sign as Node2D).visible = false
			continue
		rc["sign_cell"] = spot
		(sign as Node2D).position = cell_to_world(spot)
		(sign as Node2D).visible = true
		rc["floor"] = term.y + 1
		moved += 1
	return moved


## Таблички «Мурград →» — на землю этого мира: их ставят по высоте травы генератора, а в
## старом мире столбец бывает другим. Табличка в породе или в воздухе съезжает по своему
## столбцу к ближайшему месту, где под ней твёрдо; не нашлось — прячется.
func refit_village_signs() -> int:
	var moved: int = 0
	for sg in village_signs:
		if not is_instance_valid(sg):
			continue
		var c: Vector2i = world_to_cell((sg as Node2D).global_position)
		if not is_solid_cell(c) and is_solid_cell(c + Vector2i(0, 1)):
			continue
		var spot: Vector2i = Vector2i(-1, -1)
		for k in range(1, 20):
			for dy in [k, -k]:
				var t: Vector2i = Vector2i(c.x, c.y + int(dy))
				if spot.x < 0 and t.y > 1 and t.y < H - 1 and not is_solid_cell(t) and is_solid_cell(t + Vector2i(0, 1)) \
						and get_tile_v(t) == IDs.T.AIR:
					spot = t
		if spot.x < 0:
			(sg as Node2D).visible = false
			continue
		(sg as Node2D).position = cell_to_world(spot)
		moved += 1
	return moved


## Стоит ли деревня этого мира там, где её ждёт сетка тайлов t (W × H): под улицей твёрдый
## пол, над ним свободно на рост котика. Загрузка сверяет так сохранение без записи о месте
## деревни: до декабря 2026 Мурград всегда стоял на траве, а теперь по сиду бывает в небе и в
## пещере — и дома с жителями вставали в толщу породы старого мира (Save.apply).
func village_fits(t: PackedByteArray) -> bool:
	if village_cell.x < 0 or t.size() != W * H or village_cell.y < 2 or village_cell.y >= H:
		return true
	var good: int = 0
	var all: int = 0
	for x in range(village_cell.x + VILLAGE_STREET_X.x, village_cell.x + VILLAGE_STREET_X.y + 1):
		if x < 0 or x >= W:
			continue
		all += 1
		if DB.tile_solid(t[village_cell.y * W + x]) and not DB.tile_solid(t[(village_cell.y - 1) * W + x]) \
				and not DB.tile_solid(t[(village_cell.y - 2) * W + x]):
			good += 1
	return all == 0 or float(good) / float(all) >= VILLAGE_FIT
## Левый край пола небесного островка звездочёта.
var star_island: Vector2i = Vector2i(-1, -1)
## Таблички-указатели к деревне (RuinSign), от лагеря к деревне.
var village_signs: Array = []
## Фундамент Мурграда: клетки, которые не копаются (Rect2i в клетках) — пол улицы,
## пол норы, островок. Иначе подкопал — домик и котик висят в воздухе (отзыв ребёнка).
var protected_rects: Array[Rect2i] = []
## Жители текущего мира (VillageCat), по номеру в Village.NPCS.
var village_npcs: Array = []
## Домики (VillageHouse) текущего мира.
var village_houses: Array = []
## Фонари и фонтан Мурграда (рисунки детей).
var village_decor: Array = []
## Фонтан желаний (VillageFountain): сколько цветов плавает в чаше (сохранение и снимок).
var fountain_flowers: int = 0
## Лианы Мурграда (Vector3i как World.lianas): к небесному островку и корешки под ним.
## _place_lianas дописывает их в общий список после диких.
var village_lianas: Array = []
var _village_sign: Node2D = null


func _clear_village() -> void:
	for n in village_npcs + village_houses + village_decor:
		if is_instance_valid(n):
			n.queue_free()
	village_npcs.clear()
	village_houses.clear()
	village_decor.clear()
	village_lianas.clear()
	village_way_trees.clear()
	_village_way_lianas.clear()
	village_well = Vector3i(-1, -1, -1)
	village_burrow = Rect2i()
	_burrow_liana = -1
	protected_rects.clear()
	if is_instance_valid(_village_sign):
		_village_sign.queue_free()
	_village_sign = null
	for s in village_signs:
		if is_instance_valid(s):
			s.queue_free()
	village_signs.clear()
	village_cell = Vector2i(-1, -1)
	star_island = Vector2i(-1, -1)
	village_mode = V_SURFACE


func _place_village() -> void:
	_clear_village()
	_village_floor = -1
	if village_skip:
		return
	village_mode = _pick_village_mode()
	var cx: int = -1
	var floor_y: int = -1
	# Спрятанный Мурград (docs/hidden_village.md): остров в небе или пещера глубоко.
	# Не нашлось места — на ступень проще: небо → глубина → трава.
	if village_mode == V_SKY:
		var s: Vector2i = _village_sky_site()
		if s.x >= 0:
			cx = s.x
			floor_y = s.y
			_build_village_island(cx, floor_y)
		else:
			village_mode = V_DEEP
	if village_mode == V_DEEP and cx < 0:
		var d: Vector2i = _village_deep_site()
		if d.x >= 0:
			cx = d.x
			floor_y = d.y
			_carve_village_cave(cx, floor_y)
		else:
			village_mode = V_SURFACE
	if village_mode == V_SURFACE:
		cx = _village_site()
		if cx < 0:
			cx = _village_valley(false)
		if cx < 0:
			cx = _village_valley(true)
		if cx < 0:
			return
		# Деревья у края площадки — целиком: выравнивание срезало бы им пол-кроны.
		for x in range(cx - VILLAGE_HALF - 3, cx + VILLAGE_HALF + 4):
			_remove_tree_at(x)
		_flatten(cx, VILLAGE_HALF, _village_floor)
		floor_y = surface[cx]
	village_cell = Vector2i(cx, floor_y)
	# Пол улицы и два ряда под ним (колодец к норе — справа, за улицей).
	protected_rects.append(Rect2i(cx - VILLAGE_HALF, floor_y, 2 * VILLAGE_HALF - 8, 3))
	var homes: Dictionary = {}   # житель → точка, где он стоит
	_place_street(cx, floor_y, homes)
	# Нора разведчика: комната в породе, к ней колодец у края деревни (вниз —
	# прыжком, вверх — присосками по стене колодца).
	var bx: int = cx + int(VILLAGE_BURROW[1])
	# На острове нора — в толще острова, не под ним в воздухе.
	var bfloor: int = floor_y + (VILLAGE_ISLAND_BURROW if village_mode == V_SKY else int(VILLAGE_BURROW[2]))
	var bw: int = int(VILLAGE_BURROW[3])
	for x in range(bx - bw, bx + 1):
		for y in range(bfloor - 6, bfloor):
			set_tile_raw(x, y, IDs.T.AIR)
		set_tile_raw(x, bfloor, IDs.T.STONE)
	for y in range(floor_y, bfloor):
		set_tile_raw(bx, y, IDs.T.AIR)
		set_tile_raw(bx - 1, y, IDs.T.AIR)
	set_tile_raw(bx - bw + 1, bfloor - 1, IDs.T.LIGHT_CRYSTAL)
	protected_rects.append(Rect2i(bx - bw, bfloor, bw - 1, 3))
	village_burrow = Rect2i(bx - bw, bfloor, bw + 1, 1)
	var burrow: VillageHouse = _village_house_at(int(VILLAGE_BURROW[0]), Vector2i(bx - bw + 2, bfloor), 12)
	homes[burrow.owner_index()] = Vector2i(bx - bw + 10, bfloor)
	# Крышка колодца на уровне улицы — уступ норы: по ней ходят, «вниз» — в нору (#1424).
	burrow.well_lid = Rect2(float((bx - 1) * TILE), float(floor_y * TILE), float(2 * TILE), VillageHouse.LID_TH)
	burrow._ledges_stale = true
	# Небесный островок звездочёта — летучий остров, а не плита в воздухе (плейтест:
	# «звездочёт висит в воздухе»): дёрн и земля сверху, снизу каменный конус, на
	# кончике — светокристалл, на нём островок и парит (ночью светится). На правом
	# краю — свечник, его шляпка нависает над обрывом, и с неё до самой площади
	# свисает лиана: W — лезть, наверху шаг влево — и ты на островке. Свечник и
	# лиана не твёрдые — проходишь насквозь. Под островком — корешки.
	var sx: int = cx + int(VILLAGE_SKY[1])
	var sw: int = int(VILLAGE_SKY[3])
	# Под островком звездочёта — пол деревни; у пещеры — трава над ней (звездочёт
	# смотрит на звёзды, а не в потолок пещеры): лиана тогда свисает до травы.
	var below: int = floor_y
	if village_mode == V_DEEP:
		below = H
		for x in range(sx, sx + sw + 4):
			below = mini(below, surface[clampi(x, 0, W - 1)])
	var sy: int = maxi(3, below - (int(VILLAGE_SKY[2]) if village_mode != V_SKY else VILLAGE_SKY_STAR))
	star_island = Vector2i(sx, sy)
	for x in range(sx, sx + sw + 3):
		for y in range(sy - 12, sy):
			set_tile_raw(x, y, IDs.T.AIR)
	for x in range(sx, sx + sw):
		set_tile_raw(x, sy, IDs.T.GRASS)
		set_tile_raw(x, sy + 1, IDs.T.DIRT)
	var depth: int = _sky_island_underside(sx, sy, sw)
	protected_rects.append(Rect2i(sx, sy, sw, 2 + depth))
	# На правом краю — сакура (растение, _place_plants): крона нависает над обрывом.
	var tx: int = sx + sw - 1
	village_lianas.clear()
	# Лиана с края кроны до пола площади (держится за сакуру, World.liana_len); у
	# пещеры — до травы над ней.
	var liana_to: int = floor_y if village_mode != V_DEEP else surface[clampi(tx + 2, 0, W - 1)]
	village_lianas.append(Vector3i(tx + 2, sy - 4, liana_to - sy + 4))
	# Корешки под островком: короткие, за них тоже можно ухватиться.
	village_lianas.append(Vector3i(sx + 1, sy + 3, 3))
	village_lianas.append(Vector3i(sx + sw - 2, sy + 3, 2))
	var dome: VillageHouse = _village_house_at(int(VILLAGE_SKY[0]), Vector2i(sx + 1, sy), VILLAGE_SKY_DOME)
	homes[dome.owner_index()] = Vector2i(sx + sw - 2, sy)
	for i in Village.count():
		var home: Vector2i = homes.get(i, Vector2i(cx, floor_y))
		var at: Vector2 = Vector2(float(home.x * TILE) + TILE * 0.5, float(home.y * TILE) - 11.0)
		var cat: VillageCat = VillageCat.create(i, at)
		add_world_node(cat)
		village_npcs.append(cat)
	# Площадь под небесным островком — фонтан с крылатой кошкой (рисунок детей).
	var fountain: VillageFountain = VillageFountain.new()
	fountain.position = Vector2(float((cx - 48) * TILE), float(floor_y * TILE))
	fountain.flowers = fountain_flowers
	add_world_node(fountain)
	village_decor.append(fountain)
	var sign: RuinSign = RuinSign.new()
	sign.title = Tr.s("Мурград")
	sign.notice = Tr.s("Деревня котиков «Мурград»")
	sign.z_index = 2
	sign.position = cell_to_world(Vector2i(cx + 48, floor_y - 1))
	add_world_node(sign)
	_village_sign = sign
	# Лиана в нору разведчика: с кроны сакуры у таблички — по колодцу до пола норы. Раньше в
	# нору только прыгали (четырнадцать клеток, −48 здоровья), а назад лезли присосками.
	_burrow_liana = village_lianas.size()
	village_lianas.append(Vector3i(bx, floor_y - VILLAGE_WAY_TOP, bfloor - floor_y + VILLAGE_WAY_TOP))



## Где этот мир прячет деревню: принудительно (village_force), кампания и свой мир
## сервера — на траве (их главы и постройки ставятся у деревни), иначе — по сиду и краю.
func _pick_village_mode() -> int:
	if village_force >= 0:
		return village_force
	if world_seed == 31337 or WorldPack.active():   # Campaign.SEED: главы кампании — на траве
		return V_SURFACE
	var odds: Array = VILLAGE_MODE_ODDS.get(biome, [1.0, 0.0, 0.0])
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = int(world_seed) ^ VILLAGE_MODE_SALT
	var roll: float = r.randf()
	var acc: float = 0.0
	for k in odds.size():
		acc += float(odds[k])
		if roll < acc:
			return k
	return V_SURFACE


## Кандидаты центра спрятанной деревни: дальние сдвиги от лагеря в порядке по сиду.
func _village_hide_candidates() -> Array[int]:
	var out: Array[int] = []
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = int(world_seed) ^ (VILLAGE_MODE_SALT + 1)
	var offs: Array = VILLAGE_HIDE_OFFSETS.duplicate()
	for k in range(offs.size() - 1, 0, -1):
		var j: int = r.randi_range(0, k)
		var t = offs[k]
		offs[k] = offs[j]
		offs[j] = t
	for off in offs:
		var cx: int = W / 2 + int(off)
		if cx - VILLAGE_HALF - 4 >= 4 and cx + VILLAGE_HALF + 4 <= W - 5:
			out.append(cx)
	return out


## Остров в небе: пол на VILLAGE_SKY_LIFT выше самой высокой травы под ним (но не
## выше VILLAGE_SKY_TOP: над ним ещё островок звездочёта). Где трава выше — под
## островом ложбина (_build_village_island). Из кандидатов — где земля ниже всего.
## Vector2i(центр, пол) или (-1, -1).
func _village_sky_site() -> Vector2i:
	var best: Vector2i = Vector2i(-1, -1)
	var best_lo: int = -1
	for cx in _village_hide_candidates():
		var lo: int = H
		var hi: int = 0
		for x in range(cx - VILLAGE_HALF - 3, cx + VILLAGE_HALF + 4):
			lo = mini(lo, surface[x])
			hi = maxi(hi, surface[x])
		if hi > SEA_LEVEL + 4:
			continue   # под островом море — лиане не на что опереться
		if lo > best_lo:
			best_lo = lo
			best = Vector2i(cx, maxi(VILLAGE_SKY_TOP, lo - VILLAGE_SKY_LIFT))
	return best


## Пещера глубоко: пол на VILLAGE_DEEP… ниже самой низкой травы, выше лавы. Пещера с
## норой не задевает руины и вентиляции (из вентиляции лезут фантомы — не в деревню):
## глубина подбирается из VILLAGE_DEEP_TRIES. Мешают ей на местах кандидатов — те же места
## со сдвигом VILLAGE_DEEP_SHIFTS. (-1, -1) — места нет.
func _village_deep_site() -> Vector2i:
	var near: int = W
	for off in VILLAGE_HIDE_OFFSETS:
		near = mini(near, absi(int(off)))
	# Глубины VILLAGE_DEEP_TRIES, потом — все от первой до последней через VILLAGE_DEEP_STEP.
	var fine: Array[int] = []
	for deep in range(VILLAGE_DEEP_TRIES.min(), VILLAGE_DEEP_TRIES.max() + 1, VILLAGE_DEEP_STEP):
		if not VILLAGE_DEEP_TRIES.has(deep):
			fine.append(deep)
	for depths in [VILLAGE_DEEP_TRIES, fine]:
		for shift in VILLAGE_DEEP_SHIFTS:
			for c0 in _village_hide_candidates():
				var cx: int = c0 + int(shift)
				# Сдвинутая пещера — тоже не ближе к лагерю, чем самый близкий кандидат, и в мире.
				if shift != 0 and (absi(cx - W / 2) < near or cx - VILLAGE_HALF - 4 < 4 or cx + VILLAGE_HALF + 4 > W - 5):
					continue
				var floor_y: int = _village_deep_floor(cx, depths)
				if floor_y >= 0:
					return Vector2i(cx, floor_y)
	return Vector2i(-1, -1)


## Пол пещеры с серединой cx: первая глубина из depths, где пещера с норой выше лавы и не
## задевает руины и вентиляции (−1 — такой нет).
func _village_deep_floor(cx: int, depths: Array) -> int:
	var hi: int = 0
	for x in range(cx - VILLAGE_HALF - 3, cx + VILLAGE_HALF + 4):
		hi = maxi(hi, surface[x])
	for deep in depths:
		var floor_y: int = hi + int(deep)
		var bottom: int = floor_y + int(VILLAGE_BURROW[2]) + 4
		if bottom >= 124:
			continue
		var top: int = floor_y - VILLAGE_CAVE_H - 4
		var blocked: bool = false
		for rc in ruin_caches:
			var rf: int = int(rc.get("floor", -999))
			if absi(int(rc.get("cx", -999)) - cx) <= VILLAGE_HALF + 12 and rf >= top - 1 \
					and rf - RUIN_ROOM_H - 2 <= bottom:
				blocked = true
				break
		for v in vents:
			if not blocked and absi(v.x - cx) <= VILLAGE_HALF + 4 and v.y >= top - 3 and v.y <= bottom + 3:
				blocked = true
		if not blocked:
			return floor_y
	return -1


## Летучий остров деревни: дёрн, земля, каменная толща (в ней — нора разведчика), к
## краям тоньше; снизу светокристаллы — остров видно с земли и ночью.
func _build_village_island(cx: int, floor_y: int) -> void:
	var x0: int = cx - VILLAGE_HALF - 2
	var x1: int = cx + VILLAGE_HALF + 2
	for x in range(x0, x1 + 1):
		for y in range(maxi(1, floor_y - VILLAGE_CAVE_H - 4), floor_y):
			set_tile_raw(x, y, IDs.T.AIR)
		var edge: int = mini(x - x0, x1 - x)
		var depth: int = VILLAGE_ISLAND_DEPTH if edge >= 6 else maxi(2, VILLAGE_ISLAND_DEPTH - (6 - edge) * 2)
		# Снизу — каменное брюшко к середине: летучий остров, а не плита.
		var u: float = float(x - cx) / float(VILLAGE_HALF + 2)
		depth += int(round(VILLAGE_ISLAND_BELLY * maxf(0.0, 1.0 - u * u)))
		# Ложбина под островом: земля не ближе VILLAGE_ISLAND_GAP к его днищу — будто
		# остров поднялся из неё. Новая трава и глина сверху, руда и пещеры глубже целы.
		var ground: int = floor_y + VILLAGE_ISLAND_DEPTH + VILLAGE_ISLAND_BELLY + VILLAGE_ISLAND_GAP
		if surface[x] < ground:
			for y in range(surface[x], ground):
				set_tile_raw(x, y, IDs.T.AIR)
			set_tile_raw(x, ground, IDs.T.GRASS)
			for y in range(ground + 1, ground + 4):
				if get_tile(x, y) == IDs.T.AIR or get_tile(x, y) == IDs.T.STONE:
					set_tile_raw(x, y, IDs.T.DIRT)
			surface[x] = ground
		for k in depth:
			var t: int = IDs.T.STONE
			if k == 0:
				t = IDs.T.GRASS
			elif k <= 3:
				t = IDs.T.DIRT
			set_tile_raw(x, floor_y + k, t)
		if edge >= 3 and (x - x0) % 9 == 4:
			set_tile_raw(x, floor_y + depth, IDs.T.LIGHT_CRYSTAL)
	protected_rects.append(Rect2i(x0, floor_y, x1 - x0 + 1, VILLAGE_ISLAND_DEPTH + VILLAGE_ISLAND_BELLY))


# ------------------------------------------------------------------ ДОРОГА В СПРЯТАННЫЙ МУРГРАД

## Какую дорогу в спрятанный Мурград знает файл мира (docs/hidden_village.md): 0 — до
## декабря 2026 (лианы под брюхом острова; в пещеру — только копать), 1 — лианы с сакур у
## краёв острова и колодец с лианой в пещеру.
const VILLAGE_WAY: int = 1
## Лиана дороги начинается на столько клеток выше земли, на которой растёт её сакура:
## наверху шаг вбок — и котик стоит на траве, а не висит под краем.
const VILLAGE_WAY_TOP: int = 4
## Колодец в пещеру: сдвиги его столбца от середины деревни. Всё это свободные места улицы:
## слева от первого домика и у левого конца пещеры (туда же в других мирах спускается лиана
## звездочёта), справа от последнего домика. Первыми пробуем те, что со стороны лагеря.
const VILLAGE_WELL_LEFT: Array[int] = [-37, -35, -39, -51, -50]
const VILLAGE_WELL_RIGHT: Array[int] = [40, 41, 39, 42]
## Правый конец пещеры — в последнюю очередь: оттуда к домам идут мимо колодца норы.
const VILLAGE_WELL_LAST: Array[int] = [51, 50]
## Кочки лишайника у устья колодца — на столько клеток в обе стороны — генератор убирает.
## Кочка там — ступенька перед обрывом: на телефоне котик на неё сам не запрыгивает
## (Player._step_safe: за ступенькой колодец), а с компьютера шаг в колодец становится
## прыжком. Сид 2025: кочка стояла между последней табличкой и колодцем.
const VILLAGE_WELL_CLEAR: int = 2
## Стрелка к Мурграду (way_to): столько клеток до лианы — уже показывает вдоль неё; столько клеток
## под травой над самой пещерой — герой в своём раскопе, и к колодцу его не зовём.
const VILLAGE_WAY_NEAR: int = 1
const VILLAGE_WAY_STEP: int = 2   # на столько клеток выше пола острова лезут, чтобы шагнуть с лианы
const VILLAGE_WAY_DUG: int = 8
## Сакуры дороги: клетка земли под стволом. С их крон свисают лианы (_place_lianas); сажает
## их _place_plants — последними, чтобы номера остальных растений не съезжали.
var village_way_trees: Array[Vector2i] = []
## Колодец в пещеру Мурграда: столбец, верхняя и нижняя клетка воздуха. x < 0 — колодца нет.
var village_well: Vector3i = Vector3i(-1, -1, -1)
## Лианы дороги: [номер в village_lianas, номер сакуры в village_way_trees].
var _village_way_lianas: Array = []
var _way_plants: Array = []
## Пол норы разведчика (ряд клеток под комнатой и колодцем) и лиана в неё: номер в
## village_lianas и сакура у таблички «Мурград», с кроны которой она свисает.
var village_burrow: Rect2i = Rect2i()
var _burrow_liana: int = -1
var _burrow_plant: Plant = null


## Дорога в спрятанный Мурград. До декабря 2026 лианы острова висели под его брюхом: котик
## долезал до каменного днища — и всё, наверх пути не было; а в пещеру вёл только раскоп, из
## которого падаешь со свода на шестнадцать клеток, и обратно не выбраться (плейтест новичка
## на телефоне). Теперь у каждого края острова растёт сакура, и с её кроны за краем свисает
## лиана до травы; в пещеру ведёт колодец с такой же лианой. Ставим после озёр и построек
## мира: земля под лианой и порода над пещерой уже готовы.
func _place_village_way() -> void:
	village_way_trees.clear()
	_village_way_lianas.clear()
	village_well = Vector3i(-1, -1, -1)
	if village_cell.x < 0:
		return
	match village_mode:
		V_SKY:
			_village_island_lianas(village_cell.x, village_cell.y)
		V_DEEP:
			_village_deep_well(village_cell.x, village_cell.y)


## Лианы с краёв острова до травы: W — лезть наверх (отзыв: искать интересно, а не обидно —
## кто нашёл остров, тот на него заберётся и без элитр). Лиана висит сразу за краем, а не под
## островом: наверху шаг к острову — и котик на траве.
func _village_island_lianas(cx: int, floor_y: int) -> void:
	for side in [-1, 1]:
		var edge: int = cx + int(side) * (VILLAGE_HALF + 2)
		var x: int = edge + int(side)
		if x < 4 or x >= W - 4:
			continue
		for tx in range(x - 3, x + 4):
			_remove_tree_at(tx)
		var top: int = floor_y - VILLAGE_WAY_TOP
		var ground: int = top
		while ground < H - 1 and get_tile(x, ground) == IDs.T.AIR:
			ground += 1
		# Гора у края выше острова — лиана не нужна, да и вешать её некуда.
		if ground - top < VILLAGE_WAY_TOP + 3:
			continue
		_village_way_lianas.append([village_lianas.size(), village_way_trees.size()])
		village_lianas.append(Vector3i(x, top, ground - top))
		village_way_trees.append(Vector2i(edge, floor_y))


## Колодец в пещеру деревни: столбец воздуха от травы до улицы и лиана по нему. Колодец
## открыт — его видно у последней таблички; упал в него — внизу мягкий мох (village_soft).
func _village_deep_well(cx: int, floor_y: int) -> void:
	var to_camp: int = 1 if cx < W / 2 else -1
	var offsets: Array = VILLAGE_WELL_RIGHT + VILLAGE_WELL_LEFT if to_camp > 0 else VILLAGE_WELL_LEFT + VILLAGE_WELL_RIGHT
	offsets = offsets + VILLAGE_WELL_LAST
	# Лиана звездочёта свисает с его островка до травы: если колодец под ней — она же и
	# уходит под землю, отдельная сакура не нужна.
	var star_x: int = (village_lianas[0] as Vector3i).x if not village_lianas.is_empty() else -1
	for off in offsets:
		var x: int = cx + int(off)
		if not _well_fits(x, floor_y):
			continue
		var tree: int = 0
		if x != star_x:
			tree = _well_tree_side(x, to_camp)
			if tree == 0:
				continue
		var top: int = surface[x]
		for tx in range(x - 3, x + 4):
			_remove_tree_at(tx)
		for y in range(top, floor_y):
			set_tile_raw(x, y, IDs.T.AIR)
		_clear_well_moss(x)
		village_well = Vector3i(x, top, floor_y - 1)
		if tree == 0:
			var star: Vector3i = village_lianas[0]
			village_lianas[0] = Vector3i(star.x, star.y, floor_y - star.y)
			return
		var ground: int = mini(top, surface[x + tree])
		_village_way_lianas.append([village_lianas.size(), village_way_trees.size()])
		village_lianas.append(Vector3i(x, ground - VILLAGE_WAY_TOP, floor_y - ground + VILLAGE_WAY_TOP))
		village_way_trees.append(Vector2i(x + tree, surface[x + tree]))
		return


## Кочки лишайника на траве у устья колодца в столбце x (VILLAGE_WELL_CLEAR): шаг в колодец —
## шаг, а не прыжок.
func _clear_well_moss(x: int) -> void:
	for tx in range(x - VILLAGE_WELL_CLEAR, x + VILLAGE_WELL_CLEAR + 1):
		var g: int = surface[tx]
		if get_tile(tx, g - 1) == IDs.T.MOSS:
			set_tile_raw(tx, g - 1, IDs.T.AIR)


## Порода мира, сквозь которую можно пробить колодец: ни построек руин, ни вентиляций.
func _well_rock(t: int) -> bool:
	return t == IDs.T.STONE or t == IDs.T.DIRT or t == IDs.T.GRASS or t == IDs.T.SAND or t == IDs.T.SANDSTONE \
			or t == IDs.T.MOSS or t == IDs.T.COPPER_ORE or t == IDs.T.IRON_ORE or t == IDs.T.CRYSTAL_ORE \
			or t == IDs.T.COAL_ORE or t == IDs.T.SCRAP_ORE or t == IDs.T.SULFUR_ORE or t == IDs.T.FOSSIL \
			or t == IDs.T.OBSIDIAN


## Годится ли столбец x под колодец: сверху земля под открытым небом, до улицы — порода мира
## или пещерный воздух (ни руин, ни фундамента), воды и лавы нет ни в столбце, ни рядом с
## ним — иначе они стекли бы в деревню. Внизу — свободное место улицы.
func _well_fits(x: int, floor_y: int) -> bool:
	if x < 6 or x >= W - 6:
		return false
	var top: int = surface[x]
	if top < 4 or top >= floor_y - VILLAGE_CAVE_H or not _well_rock(get_tile(x, top)):
		return false
	if not is_solid_cell(Vector2i(x, floor_y)) or get_tile(x, floor_y - 1) != IDs.T.AIR \
			or get_tile(x, floor_y - 2) != IDs.T.AIR:
		return false
	for y in range(top - 3, floor_y):
		for dx in range(-2, 3):
			var t: int = get_tile(x + dx, y)
			if t == IDs.T.WATER or t == IDs.T.LAVA or t == IDs.T.VENT_GRATE:
				return false
		var own: int = get_tile(x, y)
		if y < top:
			# Над колодцем — небо: дерево уберём, а навес постройки оставим в покое.
			if own != IDs.T.AIR and own != IDs.T.TREE and own != IDs.T.LEAVES:
				return false
		elif is_protected(Vector2i(x, y)) or not (own == IDs.T.AIR or own == IDs.T.LIGHT_CRYSTAL or _well_rock(own)):
			return false
	return true


## С какой стороны от колодца посадить сакуру: земля рядом ровная и под открытым небом.
## Лучше — дальше от лагеря: табличка тогда встаёт перед колодцем, а дерево за ним.
## 0 — негде.
func _well_tree_side(x: int, to_camp: int) -> int:
	for side in [-to_camp, to_camp]:
		var tx: int = x + int(side)
		var g: int = surface[tx]
		if absi(g - surface[x]) <= 1 and get_tile(tx, g - 1) == IDs.T.AIR and _well_rock(get_tile(tx, g)):
			return int(side)
	return 0


## Мягкий мох Мурграда: упал на него — не ушибся. Это улица деревни в пещере (туда
## спускаются по колодцу или копают сверху и падают со свода) и пол норы разведчика в любой
## деревне (в нору ведёт колодец в четырнадцать клеток) — наказывать за это незачем.
func village_soft(c: Vector2i) -> bool:
	if village_cell.x < 0:
		return false
	if village_burrow.has_point(c):
		return true
	return village_mode == V_DEEP and c.y == village_cell.y and absi(c.x - village_cell.x) <= VILLAGE_HALF + 2


## Дорога в спрятанный Мурград для стрелок (карточка «Сейчас»): откуда и докуда лезть. По прямой
## к жителю стрелка вела котика под остров, где подъёма нет («Снег», сид 4242: единственная
## ближняя лиана — в семидесяти клетках от того места, куда она показывала).
## Клетка c — в самом Мурграде: на острове или над ним, в пещере или в её норе.
func _in_hidden_village(c: Vector2i) -> bool:
	if village_cell.x < 0 or absi(c.x - village_cell.x) > VILLAGE_HALF + 2:
		return false
	match village_mode:
		V_SKY:
			return c.y <= village_cell.y + VILLAGE_ISLAND_DEPTH
		V_DEEP:
			return c.y >= village_cell.y - VILLAGE_CAVE_H and c.y <= village_cell.y + int(VILLAGE_BURROW[2])
	return false


## Подъёмы и спуски к спрятанному Мурграду: [столбец, верхняя клетка, нижняя клетка]. У острова —
## лиана с каждого края; гора вровень с краем — туда просто заходят. У пещеры — колодец.
func village_ways() -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	if village_cell.x < 0:
		return out
	if village_mode == V_DEEP:
		if village_well.x >= 0:
			out.append(Vector3i(village_well.x, village_well.y - 1, village_well.z))
	elif village_mode == V_SKY:
		for side in [-1, 1]:
			var x: int = village_cell.x + int(side) * (VILLAGE_HALF + 3)
			var found: bool = false
			for pair in _village_way_lianas:
				var l: Vector3i = village_lianas[int(pair[0])]
				if l.x == x:
					out.append(Vector3i(x, village_cell.y - 1 - VILLAGE_WAY_STEP, l.y + l.z - 1))
					found = true
			if not found and x >= 4 and x < W - 4:
				out.append(Vector3i(x, village_cell.y - 1, village_cell.y - 1))
	return out


## Куда идти из клетки from к клетке to, если между ними — дорога в спрятанный Мурград: к лиане
## или колодцу, а у них — вверх или вниз. Дорога не нужна — сама to.
func way_to(from: Vector2i, to: Vector2i) -> Vector2i:
	var way: Vector3i = _way_between(from, to)
	if way.x < 0:
		# Котик на лиане у края острова, цель — на земле: вниз вдоль неё. Стрелка прямо к дереву или
		# жиле вела с обрыва («Снег», сид 4242: восемнадцать клеток, −72 здоровья).
		var foot: Vector2i = way_down(from) if to.y > from.y and not _in_hidden_village(to) else to
		return foot if foot.x >= 0 else to
	var up: bool = way_up(from)
	var near: Vector2i = Vector2i(way.x, way.z if up else way.y)
	var far: Vector2i = Vector2i(way.x, way.y if up else way.z)
	# Котик под лианой, в шахте: до её низа ещё лезть. Раньше стрелка перескакивала на верх острова,
	# стоило в забое пройти под лианой («Снег», сид 4242: восемнадцать клеток ниже неё).
	if up and from.y > way.z + VILLAGE_WAY_NEAR:
		return near
	return far if absi(from.x - way.x) <= VILLAGE_WAY_NEAR else near


## Дорога из клетки from (way_to) ведёт вверх: на остров — или из пещеры. По высоте цели этого не
## узнать: у края острова герой на лиане вровень с жителем, и стрелка на двух последних клетках
## показывала вниз («Снег», сид 4242).
func way_up(from: Vector2i) -> bool:
	return _in_hidden_village(from) == (village_mode == V_DEEP)


## Котик под землёй, а дорога в деревню на острове начинается наверху: лианы рядом нет, «вверх по
## лиане» говорить рано (Voyage._way_words).
func way_from_mine(from: Vector2i) -> bool:
	return village_mode == V_SKY and not _in_hidden_village(from) \
			and from.y > surface[clampi(from.x, 0, W - 1)] + VILLAGE_WAY_STEP


## Котик на острове Мурграда или на лиане с него: низ ближней лианы — там земля, где можно копать
## (OreGoal). Не там или с острова сходят прямо на гору — (−1, −1).
func way_down(from: Vector2i) -> Vector2i:
	var none: Vector2i = Vector2i(-1, -1)
	if village_mode != V_SKY or village_cell.x < 0:
		return none
	var best: Vector3i = Vector3i(-1, -1, -1)
	for way in village_ways():
		if best.x < 0 or absi(from.x - way.x) < absi(from.x - best.x):
			best = way
	if best.x < 0 or best.y == best.z:
		return none
	var hung: bool = absi(from.x - best.x) <= VILLAGE_WAY_NEAR and from.y < best.z - VILLAGE_WAY_STEP
	return Vector2i(best.x, best.z) if hung or _in_hidden_village(from) else none


## Шагов от from до to с заходом к лиане или колодцу.
func way_steps(from: Vector2i, to: Vector2i) -> int:
	var way: Vector3i = _way_between(from, to)
	if way.x < 0:
		return absi(from.x - to.x) + absi(from.y - to.y)
	return absi(from.x - way.x) + absi(from.y - to.y) + absi(way.x - to.x)


## Подъём, по которому идти из from в to (village_ways), или x = −1 — дорога прямая.
func _way_between(from: Vector2i, to: Vector2i) -> Vector3i:
	var none: Vector3i = Vector3i(-1, -1, -1)
	if village_cell.x < 0 or village_mode == V_SURFACE or _in_hidden_village(from) == _in_hidden_village(to):
		return none
	var out: Vector2i = to if _in_hidden_village(from) else from   # тот конец, что снаружи
	if village_mode == V_SKY:
		# Снаружи уже вровень с островом (на горе) — идти прямо; на лиане — ещё чуть выше: с клетки
		# вровень с полом шаг вбок упирается в край.
		var hung: bool = absi(absi(out.x - village_cell.x) - VILLAGE_HALF - 3) <= VILLAGE_WAY_NEAR
		if out.y < village_cell.y - (VILLAGE_WAY_STEP if hung else 0):
			return none
	elif out.y > surface[clampi(out.x, 0, W - 1)] + VILLAGE_WAY_DUG and absi(out.x - village_cell.x) <= VILLAGE_HALF \
			and absi(out.x - village_well.x) > VILLAGE_WAY_NEAR:
		return none   # свой раскоп над пещерой: прокопаться ближе, чем возвращаться к колодцу
	var best: Vector3i = none
	var best_d: int = 1 << 30
	for way in village_ways():
		var d: int = absi(from.x - way.x) + absi(way.x - to.x)
		if d < best_d:
			best_d = d
			best = way
	if best.y == best.z and absi(from.x - best.x) <= VILLAGE_WAY_NEAR:
		return none   # гора вровень с островом: здесь уже просто заходят
	return best


## Загрузка файла, записанного до дороги (VILLAGE_WAY): колодец в пещеру пробиваем в мире
## из файла. Сакуры и лианы ставит генератор, а клетки мира пришли из файла — в них колодца
## нет. Клетки с постройками игрока не трогаем. Сколько клеток изменилось.
func refit_village_way() -> int:
	if village_well.x < 0:
		return 0
	var changed: int = 0
	for y in range(village_well.y, village_well.z + 1):
		var c: Vector2i = Vector2i(village_well.x, y)
		if machines.has(c) or get_tile_v(c) == IDs.T.AIR or is_protected(c):
			continue
		set_tile(c.x, c.y, IDs.T.AIR)
		changed += 1
	return changed


## Пещера деревни: свод высотой VILLAGE_CAVE_H, каменная оболочка (вода и лава снаружи
## не протекут), пол — лишайник, на своде — фонари через каждые 8 клеток.
func _carve_village_cave(cx: int, floor_y: int) -> void:
	var x0: int = cx - VILLAGE_HALF - 2
	var x1: int = cx + VILLAGE_HALF + 2
	var top: int = floor_y - VILLAGE_CAVE_H
	for x in range(x0 - 3, x1 + 4):
		for y in range(top - 3, floor_y + 4):
			if x < 1 or x >= W - 1 or y < 1 or y >= H - 3:
				continue
			var t: int = get_tile(x, y)
			if t == IDs.T.WATER or t == IDs.T.LAVA:
				set_tile_raw(x, y, IDs.T.STONE)
	for x in range(x0, x1 + 1):
		# Свод неровный: к краям ниже, как у настоящей пещеры.
		var edge: int = mini(x - x0, x1 - x)
		var roof: int = top + maxi(0, 4 - edge / 2)
		for y in range(roof, floor_y):
			set_tile_raw(x, y, IDs.T.AIR)
		set_tile_raw(x, floor_y, IDs.T.GRASS)
		for y in range(floor_y + 1, floor_y + 4):
			set_tile_raw(x, y, IDs.T.DIRT)
		if edge >= 4 and (x - x0) % 8 == 4:
			set_tile_raw(x, roof, IDs.T.LIGHT_CRYSTAL)
	protected_rects.append(Rect2i(x0, floor_y, x1 - x0 + 1, 3))


## Таблички «Мурград →» по траве от лагеря к деревне через VILLAGE_SIGN_STEP клеток.
## У спрятанной последняя стоит у дороги (_place_village_way): перед лианой на остров —
## «↑ в небе!», перед колодцем в пещеру — «↓ глубоко!». Колодцу места не нашлось — над
## пещерой: «копай вниз». Не в воде и не на крыше постройки.
func _place_village_signs() -> void:
	if village_cell.x < 0:
		return
	var dir: int = 1 if village_cell.x > W / 2 else -1
	var arrow: String = Tr.s("Мурград →") if dir > 0 else Tr.s("← Мурград")
	# Куда ведут таблички: к самой деревне или к началу дороги в спрятанную.
	var goal: int = village_way_sign_x()
	var hidden: bool = village_mode != V_SURFACE
	var x: int = W / 2 + dir * 24
	while (goal - x) * dir > (VILLAGE_SIGN_STEP / 3 if hidden else VILLAGE_HALF + 6):
		var steps: int = absi(goal - x)
		_village_sign_at(x, arrow, Tr.s("До Мурграда ещё %d %s — по табличкам") % [steps,
				Lore._plural(steps, PackedStringArray(["шаг", "шага", "шагов"]))])
		x += dir * VILLAGE_SIGN_STEP
	match village_mode:
		V_SKY:
			_village_sign_at(goal, Tr.s("↑ Мурград в небе!"), Tr.s("Мурград — на острове в небе! Лезь вверх по лиане")
					if not _village_way_lianas.is_empty() else Tr.s("Мурград — на острове в небе! Ищи дорогу наверх"))
		V_DEEP:
			if village_well.x >= 0:
				_village_sign_at(goal, Tr.s("↓ Мурград глубоко!"), Tr.s("Мурград — глубоко под землёй. Лезь вниз по лиане!"))
			else:
				_village_sign_at(goal, Tr.s("↓ Мурград глубоко!"), Tr.s("Мурград — глубоко под землёй. Копай вниз прямо здесь!"))


## Столбец последней таблички: у деревни на траве — её середина; у острова — перед лианой
## со стороны лагеря; у пещеры — перед колодцем (нет колодца — над серединой пещеры).
func village_way_sign_x() -> int:
	if village_cell.x < 0:
		return -1
	var dir: int = 1 if village_cell.x > W / 2 else -1
	match village_mode:
		V_SKY:
			# Ближний к лагерю край острова; лиана — сразу за ним, табличка — ещё в двух клетках.
			var edge: int = village_cell.x - dir * (VILLAGE_HALF + 2)
			for pair in _village_way_lianas:
				var l: Vector3i = village_lianas[int(pair[0])]
				if l.x == edge - dir:
					return l.x - dir * 2
			return village_cell.x - dir * (VILLAGE_HALF - 4)
		V_DEEP:
			if village_well.x >= 0:
				return village_well.x - dir * 2
	return village_cell.x


func _village_sign_at(x: int, title: String, notice: String) -> void:
	for dx in [0, 1, -1, 2, -2, 3, -3, 4, -4]:
		var cx: int = clampi(x + int(dx), 2, W - 3)
		var g: int = surface[cx]
		if get_tile(cx, g - 1) != IDs.T.AIR or get_tile(cx, g) == IDs.T.WATER or not is_solid_cell(Vector2i(cx, g)):
			continue
		var sign: RuinSign = RuinSign.new()
		sign.title = title
		sign.notice = notice
		sign.z_index = 2
		sign.position = cell_to_world(Vector2i(cx, g - 1))
		add_world_node(sign)
		village_signs.append(sign)
		return

# ------------------------------------------------------------ ГОРОД КОТИКОВ (docs/city.md)
## Город котиков (Biomes.CITY): кварталы городских домов в несколько этажей стоят стена к
## стене по обе стороны площадки котолёта и сплошь от неё до Мурграда, а за Мурградом —
## ещё квартал: деревня оказывается старой частью города. Между кварталами — переулок с
## фонарём, в части переулков растёт дерево. Первый дом у площадки со стороны деревни —
## пекарня с вывеской (печь: вишнёвый пирог, HouseInterior.bake), по другую сторону площадки
## — ратуша с башней и часами. Каждый квартал стоит на ровной площадке; улица вымощена
## (city_span, DB.BIO_PAVED). Своё ГСЧ — остальной мир не сдвигается. Вода — мимо; глубже
## прежней травы город землю не трогает: пещеры, руины и вентиляции под ним целы.
const CITY_SALT: int = 0x43495459   # «CITY»
## Версия раскладки города в сохранении (save_state "city"). Мир, записанный с меньшей,
## при загрузке получает нынешний город поверх своих клеток (Save.apply, city_cells).
## 1 — домики одной линией в сторону от деревни (до декабря 2026), 2 — кварталы у площадки,
## 3 — канатка над крышами (CITY_STREETS — с какой раскладки улицы уже нынешние).
const CITY_LAYOUT: int = 3
const CITY_STREETS: int = 2
## Площадь лагеря: полуширина, клеток. От её краёв начинаются кварталы.
const CITY_SQUARE: int = 20
## Город не подходит к краю мира ближе этого.
const CITY_EDGE: int = 24
## Домов в квартале (от и до) и ширина переулка между кварталами, клеток.
const CITY_BLOCK: Vector2i = Vector2i(2, 4)
const CITY_ALLEY: int = 3
## Сквер: первый переулок по обе стороны площади, клеток. В нём фонарь, колоски, дерево и
## гнездо пыхтунов.
const CITY_GARDEN: int = 9
## Сколько домов самое меньшее встаёт за площадкой (в сторону от деревни) и за Мурградом.
const CITY_WING_MIN: Vector2i = Vector2i(5, 3)
var bakery: VillageHouse = null
## Ратуша с часами у площадки котолёта (null — города нет).
var town_hall: VillageHouse = null
## Колонки города от и до включительно (x = −1 — города нет): здесь улица вымощена.
var city_span: Vector2i = Vector2i(-1, -1)
## Участки домов города: x — левая колонка, y — колонка за правым краем. Растения мира на
## участки не встают (_place_plants).
var city_lots: Array[Vector2i] = []
## Деревья в переулках города: клетка земли под стволом. Сажает _place_plants.
var city_trees: Array[Vector2i] = []
## Растения скверов у площади: вид → клетки земли. Колоски и гнёзда сажает
## _place_pie_plants, каучуковые деревья — _place_rubber_trees (первыми, у лагеря).
var city_spots: Dictionary = {"wheat": [], "nest": [], "rubber": []}
## Колонки фонарных столбов в переулках: опоры канатки встают мимо них.
var _city_posts: Array[int] = []
## Колонки, которые город выровнял под улицу (1 — да): по ним загрузка достраивает город
## в мире, записанном прежней версией (city_cells).
var _city_cols: PackedByteArray = PackedByteArray()
## Сколько клеток над улицей город держит свободными (самый высокий дом — ратуша с башней).
const CITY_CLEAR_UP: int = 24
## Небо над городом, клеток над улицей: оно открыто и не затемняется вместе с улицами —
## иначе над крышами висела бы тёмная полоса тумана (city_rect).
const CITY_SKY: int = 46


## Сколько клеток от лагеря в обе стороны город открыт с самого начала (_city_reveal): общий
## план после посадки (ViewZoom.MIN) показывает около сорока клеток в каждую сторону.
const CITY_OPEN: int = 48


## Город в колонках span (от и до; обрезается по городу), клетки: от неба над крышами
## (CITY_SKY над самой высокой улицей) до пары клеток под самой низкой. Пусто — города
## нет. В этой рамке исследованное туман не затемняет (yard_lit_rect): город на виду.
func city_rect(span: Vector2i) -> Rect2i:
	if city_span.x < 0 or surface.size() != W:
		return Rect2i()
	var x0: int = maxi(span.x, city_span.x)
	var x1: int = mini(span.y, city_span.y)
	if x1 < x0:
		return Rect2i()
	var top: int = H
	var bottom: int = 0
	for x in range(x0, x1 + 1):
		top = mini(top, surface[x])
		bottom = maxi(bottom, surface[x])
	top = maxi(0, top - CITY_SKY)
	bottom = mini(H - 1, bottom + 2)
	return Rect2i(x0, top, x1 - x0 + 1, bottom - top + 1)


## Куда смотрит камера, показывая город после посадки (Voyage._city_intro), px мира: середина
## между ратушей и пекарней, над улицей. Vector2.INF — города нет.
func city_view() -> Vector2:
	if not is_instance_valid(town_hall) or not is_instance_valid(bakery):
		return Vector2.INF
	var a: float = town_hall.floor_left.x + town_hall.wall_w() * 0.5
	var b: float = bakery.floor_left.x + bakery.wall_w() * 0.5
	return Vector2(roundf((a + b) * 0.5), float((surface[W / 2] - 8) * TILE))


## Колонка x лежит в городе: улица здесь вымощена, трава и её флора не растут.
func is_paved(x: int) -> bool:
	return city_span.x >= 0 and x >= city_span.x and x <= city_span.y


## В колонке x стоит дом города (участок): растения мира сюда не встают.
func city_built(x: int) -> bool:
	for lot in city_lots:
		if x >= lot.x and x < lot.y:
			return true
	return false


func _place_city() -> void:
	bakery = null
	town_hall = null
	city_span = Vector2i(-1, -1)
	city_lots.clear()
	city_trees.clear()
	city_spots = {"wheat": [], "nest": [], "rubber": []}
	city_cable = {}
	_city_posts.clear()
	_city_cols.resize(W)
	_city_cols.fill(0)
	var want: int = int(Biomes.gen(biome, "houses", 0))
	if want <= 0:
		return
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = int(world_seed) ^ CITY_SALT
	var bx: int = W / 2
	var sq_floor: int = surface[bx]
	# Площадь: площадка лагеря уже ровная (_flatten), края доводим до той же высоты.
	_city_level(bx - CITY_SQUARE, bx - 17, sq_floor)
	_city_level(bx + 18, bx + CITY_SQUARE + 1, sq_floor)
	var span: Vector2i = Vector2i(bx - CITY_SQUARE, bx + CITY_SQUARE)
	var left_start: int = bx - CITY_SQUARE - 1    # первая клетка улицы слева от площади
	var right_start: int = bx + CITY_SQUARE + 1   # и справа
	var vx: int = village_cell.x
	var cable_dir: int = 1
	var cable_home: bool = false
	if vx < 0:
		# Деревни нет (мир для сверки при загрузке): кварталы по обе стороны площади.
		_city_run(r, right_start, 1, W - CITY_EDGE - right_start, (want + 1) / 2, ["bakery"], sq_floor, -1, true)
		_city_run(r, left_start, -1, left_start - CITY_EDGE + 1, want / 2, ["hall"], sq_floor, -1, true)
	else:
		var v0: int = vx - VILLAGE_HALF - 1   # первая клетка улицы слева от Мурграда
		var v1: int = vx + VILLAGE_HALF + 1   # и справа
		var v_floor: int = village_cell.y
		var side: int = 1 if vx >= bx else -1
		# 1. От площади до Мурграда — сплошь. Пекарня — первой, у самой площадки.
		var mid_from: int = right_start if side > 0 else left_start
		var mid_room: int = v0 - right_start + 1 if side > 0 else left_start - v1 + 1
		var mid: int = _city_run(r, mid_from, side, mid_room, -1, ["bakery"], sq_floor, v_floor, true)
		# Канатка — к Мурграду, если до него есть улица в несколько кварталов; иначе — в
		# другую сторону, над кварталами за площадью.
		cable_home = mid >= CITY_BLOCK.y
		cable_dir = side if cable_home else -side
		# 2. За площадью, в сторону от деревни: ратуша с часами и кварталы за ней.
		var rest: int = maxi(want - mid, CITY_WING_MIN.x + CITY_WING_MIN.y)
		var far_want: int = maxi(CITY_WING_MIN.x, (rest * 3 + 2) / 5)
		var far_from: int = left_start if side > 0 else right_start
		var far_room: int = left_start - CITY_EDGE + 1 if side > 0 else W - CITY_EDGE - right_start
		var first: Array = ["hall"] if bakery != null else ["bakery", "hall"]
		_city_run(r, far_from, -side, far_room, far_want, first, sq_floor, -1, true)
		# 3. За Мурградом: деревня — старая часть города, а не его край.
		var out_want: int = maxi(CITY_WING_MIN.y, rest - far_want)
		var out_from: int = v1 if side > 0 else v0
		var out_room: int = W - CITY_EDGE - v1 if side > 0 else v0 - CITY_EDGE + 1
		_city_run(r, out_from, side, out_room, out_want, [], v_floor, -1, false)
		span = Vector2i(mini(span.x, v0), maxi(span.y, v1))
	# Город — всё, что выровнено под улицу: кварталы с переулками и скверами.
	for x in W:
		if _city_cols[x] != 0:
			span = Vector2i(mini(span.x, x), maxi(span.y, x))
	city_span = Vector2i(clampi(span.x, 0, W - 1), clampi(span.y, 0, W - 1))
	_city_shops(bx)
	_place_balcony_cats()
	# Канатку ставит конец генерации (по готовому небу), здесь — только её план: небесный
	# тайник обходит коридор линии (sky_plan).
	_plan_city_cable(cable_dir, cable_home)


## Горожане на балкончиках (#1010): у городского дома с балкончиком — с такой вероятностью
## горожанин стоит на одном из них. Жребий — по чертежу дома, а не по ГСЧ города: дома,
## прохожие и фонари не сдвигаются.
const CITY_BALCONY_CHANCE: float = 0.6
const BALCONY_SALT: int = 0x42414C43   # «BALC»


func _place_balcony_cats() -> void:
	for h in village_houses:
		var house: VillageHouse = h
		if not is_instance_valid(house) or not house.townhouse() or house.landmark != "":
			continue
		var spots: Array = house.deco.get("balconies", [])
		if spots.is_empty():
			continue
		var r: RandomNumberGenerator = RandomNumberGenerator.new()
		r.seed = house.signature().hash() ^ BALCONY_SALT
		if r.randf() >= CITY_BALCONY_CHANCE:
			continue
		var br: Rect2 = spots[r.randi_range(0, spots.size() - 1)]
		var cat: CityCat = CityCat.on_balcony(village_decor.size(), int(world_seed), house, br)
		add_world_node(cat)
		village_decor.append(cat)


## Лавки города — по кругу, считая от площади (её середина — колонка bx): банк, рыбная,
## зелёная, игрушек, снова банк… Цвет навеса дом выбирал себе сам, и в городе могло не
## оказаться ни банка, ни рыбной лавки. Что на вывеске, то и внутри (VillageHouse.trade).
func _city_shops(bx: int) -> void:
	var shops: Array = []
	for h in village_houses:
		if is_instance_valid(h) and (h as VillageHouse).townhouse() and (h as VillageHouse).deco.has("shop"):
			shops.append(h)
	shops.sort_custom(func(a: VillageHouse, b: VillageHouse) -> bool:
		var da: float = absf(a.floor_left.x + a.wall_w() * 0.5 - float(bx * TILE))
		var db: float = absf(b.floor_left.x + b.wall_w() * 0.5 - float(bx * TILE))
		return da < db if not is_equal_approx(da, db) else a.floor_left.x < b.floor_left.x)
	for k in shops.size():
		(shops[k] as VillageHouse).set_shop(int(VillageHouse.SHOP_ORDER[k % VillageHouse.SHOP_ORDER.size()]))


## Кварталы одного отрезка улицы. from — первая клетка у начала отрезка, dir — куда растёт
## улица (1 вправо, −1 влево), room — сколько клеток есть, count — сколько домов поставить
## (−1 — сколько влезет). specials — особые дома первыми: "bakery", "hall". anchor — высота
## пола у начала (площадь или Мурград); end_floor — у конца (−1 — конец свободен, пол идёт
## за рельефом не круче ступеньки на квартал). garden — отрезок идёт от площади: первый
## переулок на нём — сквер (CITY_GARDEN). Возвращает, сколько домов встало.
func _city_run(r: RandomNumberGenerator, from: int, dir: int, room: int, count: int, specials: Array,
		anchor: int, end_floor: int, garden: bool) -> int:
	# 1. Дома по порядку от начала отрезка и разбивка на кварталы.
	# Квартал: {"off": сдвиг от начала, "w": ширина, "gap": переулок за ним, "homes": [VillageHouse]}.
	var blocks: Array = []
	var block: Dictionary = {}
	var block_size: int = 0
	var used: int = 0
	var total: int = 0
	var todo: Array = specials.duplicate()
	while count < 0 or total < count:
		var h: VillageHouse = VillageHouse.new()
		var special: String = String(todo[0]) if not todo.is_empty() else ""
		var budget: int = r.randi_range(VillageHouse.TOWN_COLS.x, VillageHouse.TOWN_COLS.y)
		if special == "bakery":
			h.style = VillageHouse.BAKERY_STYLE
			budget = r.randi_range(10, 13)
		else:
			h.style = int(VillageHouse.TOWN_STYLES[r.randi() % VillageHouse.TOWN_STYLES.size()])
			h.landmark = special
		h.generate(r.randi(), budget)
		var fp: Vector2i = h.footprint()
		var w: int = fp.y - fp.x
		if block.is_empty():
			block = {"off": used, "w": 0, "homes": [],
					"gap": CITY_GARDEN if garden and blocks.is_empty() else CITY_ALLEY}
			block_size = r.randi_range(CITY_BLOCK.x, CITY_BLOCK.y)
		if used + w > room:
			h.free()
			break
		if not todo.is_empty():
			todo.remove_at(0)
		(block["homes"] as Array).append(h)
		block["w"] = int(block["w"]) + w
		used += w
		total += 1
		if (block["homes"] as Array).size() >= block_size:
			blocks.append(block)
			used += int(block["gap"])
			block = {}
	if not block.is_empty() and not (block["homes"] as Array).is_empty():
		blocks.append(block)
	# 2. Квартал у воды и всё, что за ним, не строим: город кончается на берегу.
	var keep: int = 0
	for b in blocks:
		var x0: int = from + int(b["off"]) if dir > 0 else from - int(b["off"]) - int(b["w"]) + 1
		var wet: bool = x0 < 2 or x0 + int(b["w"]) > W - 2
		for x in range(maxi(0, x0 - 1), mini(W, x0 + int(b["w"]) + 1)):
			if surface[x] >= SEA_LEVEL - 1:
				wet = true
		if wet:
			break
		keep += 1
	for k in range(keep, blocks.size()):
		for h in (blocks[k]["homes"] as Array):
			(h as VillageHouse).free()
	blocks.resize(keep)
	# 3. Полы кварталов: между площадью и Мурградом — ровным уклоном, иначе — за рельефом.
	var floors: Array[int] = []
	var prev: int = anchor
	for k in blocks.size():
		var b: Dictionary = blocks[k]
		var x0: int = from + int(b["off"]) if dir > 0 else from - int(b["off"]) - int(b["w"]) + 1
		var fl: int
		if end_floor >= 0:
			fl = int(round(lerpf(float(anchor), float(end_floor), float(k + 1) / float(blocks.size() + 1))))
		else:
			var top: int = H
			for x in range(x0, x0 + int(b["w"])):
				top = mini(top, surface[x])
			# Первый квартал — вровень с площадью или Мурградом: от них на улицу без ступеньки.
			fl = anchor if k == 0 else clampi(top, prev - 1, prev + 1)
		floors.append(fl)
		prev = fl
	# 4. Площадки, дома, фонари. Отрезок — клетки от run_lo до run_hi: за него город не
	# выходит (дальше — площадка Мурграда или край мира).
	var run_lo: int = from if dir > 0 else from - room + 1
	var run_hi: int = from + room - 1 if dir > 0 else from
	var built_to: int = from   # первая клетка за последним кварталом и его переулком
	var homes_placed: int = 0
	for k in blocks.size():
		var b: Dictionary = blocks[k]
		var bw: int = int(b["w"])
		var x0: int = from + int(b["off"]) if dir > 0 else from - int(b["off"]) - bw + 1
		var fl: int = floors[k]
		# Переулок за кварталом — на его же высоте: ступенька приходится на начало следующего.
		var gap: int = int(b["gap"])
		var a0: int = x0 + bw if dir > 0 else x0 - gap
		var alley_fits: bool = a0 >= run_lo and a0 + gap - 1 <= run_hi
		_city_level(maxi(run_lo, mini(x0, a0)), mini(run_hi + 1, maxi(x0 + bw, a0 + gap)), fl)
		built_to = a0 + gap if dir > 0 else a0 - 1
		var cur: int = x0 if dir > 0 else x0 + bw   # dir > 0 — левый край следующего дома, иначе — за правым
		for h in (b["homes"] as Array):
			var house: VillageHouse = h
			var fp: Vector2i = house.footprint()
			var w: int = fp.y - fp.x
			var lot: int = cur if dir > 0 else cur - w
			cur += w * dir
			house.place(Vector2(float((lot - fp.x) * TILE), float(fl * TILE)))
			add_world_node(house)
			village_houses.append(house)
			protected_rects.append(Rect2i(lot, fl, w, 2))
			city_lots.append(Vector2i(lot, lot + w))
			homes_placed += 1
			if house.style == VillageHouse.BAKERY_STYLE:
				bakery = house
				var sign: RuinSign = RuinSign.new()
				sign.title = Tr.s("Пекарня")
				sign.notice = Tr.s("Пекарня: печь внутри — мука, яйцо, вишни и уголь в пирог")
				sign.z_index = 2
				sign.position = cell_to_world(Vector2i(lot, fl - 1))
				add_world_node(sign)
				village_decor.append(sign)
			elif house.landmark == "hall":
				town_hall = house
		# Горожанин гуляет вдоль своего квартала и переулка за ним (ровная улица).
		var walker: CityCat = CityCat.create(village_decor.size(), int(world_seed),
				float(maxi(run_lo, mini(x0, a0)) * TILE) + 12.0,
				float(mini(run_hi + 1, maxi(x0 + bw, a0 + gap)) * TILE) - 12.0, float(fl * TILE) - 11.0)
		add_world_node(walker)
		village_decor.append(walker)
		# Фонарь в переулке — обычный фонарь-светильник на кронштейне; через раз — ещё и дерево.
		var lx: int = a0 + (0 if dir > 0 else gap - 1)
		if alley_fits and lx > 2 and lx < W - 3:
			var lamp: VillageLamp = VillageLamp.new()
			lamp.side = dir
			lamp.position = Vector2(float(lx * TILE) + TILE * 0.5, float(fl * TILE))
			var lc: Vector2i = Vector2i(lx + dir, fl - VillageLamp.LANTERN_ROW)
			add_world_node(lamp)
			village_decor.append(lamp)
			_city_posts.append(lx)
			if get_tile_v(lc) == IDs.T.AIR:
				set_tile_raw(lc.x, lc.y, IDs.T.LIGHT_CRYSTAL)
			if gap == CITY_GARDEN:
				# Сквер у площади: колоски, дерево и гнездо пыхтунов — мука, яйцо и сок (или
				# вишни) находятся в первой же прогулке, как на лугах других краёв.
				(city_spots["wheat"] as Array).append(Vector2i(lx + dir * 2, fl))
				(city_spots["nest"] as Array).append(Vector2i(lx + dir * 8, fl))
				if Biomes.rubber_grows(biome):
					(city_spots["rubber"] as Array).append(Vector2i(lx + dir * 5, fl))
				else:
					city_trees.append(Vector2i(lx + dir * 5, fl))
			elif k % 2 == (1 if garden else 0):
				# Дерево — в каждом втором переулке. Первое на отрезке — каучуковое (там, где оно
				# растёт: сок — добыча этого края), дальше — сакуры и яблони: вишни к пирогу.
				if k <= 1 and Biomes.rubber_grows(biome):
					(city_spots["rubber"] as Array).append(Vector2i(lx + dir * 2, fl))
				else:
					city_trees.append(Vector2i(lx + dir * 2, fl))
	# Между последним кварталом и Мурградом остаётся кусок улицы — на высоте деревни.
	if end_floor >= 0:
		if dir > 0 and built_to <= run_hi:
			_city_level(built_to, run_hi + 1, end_floor)
		elif dir < 0 and built_to >= run_lo:
			_city_level(run_lo, built_to + 1, end_floor)
	return homes_placed


## Ровная площадка города: трава на высоте floor_y, выше — небо, ниже — земля до прежней
## травы. Глубже прежней поверхности мир не трогает: пещеры, руины и вентиляции под городом
## остаются, как были. Колонки — от x0 до x1 (x1 не входит).
func _city_level(x0: int, x1: int, floor_y: int) -> void:
	var a: int = maxi(1, x0)
	var b: int = mini(W - 1, x1)
	for x in range(a, b):
		_remove_tree_at(x)
	for x in range(a, b):
		var old: int = surface[x]
		for y in range(0, floor_y):
			if get_tile(x, y) != IDs.T.AIR:
				set_tile_raw(x, y, IDs.T.AIR)
		for y in range(floor_y, mini(H - 1, maxi(old, floor_y) + 1)):
			set_tile_raw(x, y, IDs.T.GRASS if y == floor_y else IDs.T.DIRT)
		# Под новой травой — земля, а не пустота пещеры или вода у самого пола.
		for y in range(floor_y + 1, mini(H - 1, floor_y + 3)):
			var t: int = get_tile(x, y)
			if t == IDs.T.AIR or t == IDs.T.GRASS or t == IDs.T.MOSS or t == IDs.T.WATER:
				set_tile_raw(x, y, IDs.T.DIRT)
		surface[x] = floor_y
		_city_cols[x] = 1


## Клетки города для мира из файла прежней раскладки (CITY_LAYOUT): во всех колонках, что
## город выровнял, — от CITY_CLEAR_UP клеток над улицей до двух под ней, как у генератора.
## Зовётся сразу после генерации, пока клетки мира — клетки генератора. Пусто — города нет.
func city_cells() -> Dictionary:
	if city_span.x < 0 or _city_cols.size() != W:
		return {}
	var idx: PackedInt32Array = PackedInt32Array()
	var val: PackedByteArray = PackedByteArray()
	for x in W:
		if _city_cols[x] == 0:
			continue
		for y in range(maxi(0, surface[x] - CITY_CLEAR_UP), mini(H, surface[x] + 3)):
			idx.append(y * W + x)
			val.append(tiles[y * W + x])
	return {"idx": idx, "val": val, "grass": surface.duplicate()}


## Мир, записанный до кварталов (Save.apply): фонари прежних домиков пришли клетками из файла,
## а столбиков под ними больше нет — нынешний город ставит свои в переулках. Такой фонарь висит
## в воздухе над улицей. Убираем фонарь над травой (до CITY_CLEAR_UP клеток), если он не на
## кронштейне нынешнего столбика (VillageLamp.lantern_cell), за ним нет стенки-фона и все
## четыре соседа — воздух. Фонарь игрока у стены, на блоке или на земле остаётся. Сколько убрано.
func drop_stray_city_lanterns() -> int:
	if surface.size() != W:
		return 0
	var hooks: Dictionary = {}
	for n in village_decor:
		if is_instance_valid(n) and n is VillageLamp:
			hooks[(n as VillageLamp).lantern_cell()] = true
	var dropped: int = 0
	for x in range(1, W - 1):
		for y in range(maxi(1, surface[x] - CITY_CLEAR_UP), surface[x]):
			if tiles[y * W + x] != IDs.T.LIGHT_CRYSTAL:
				continue
			var c: Vector2i = Vector2i(x, y)
			if hooks.has(c) or machines.has(c) or sheath_at(c) != SHEATH_NONE:
				continue
			var alone: bool = true
			for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				if get_tile_v(c + d) != IDs.T.AIR:
					alone = false
					break
			if alone:
				set_tile(x, y, IDs.T.AIR)
				dropped += 1
	return dropped


# ------------------------------------------------------------ ГОРОДСКАЯ КАНАТКА (docs/city.md)
## Канатка Города котиков: одна линия от площади над крышами — до Мурграда, а если он стоит
## вплотную к лагерю, то до окраины. У площади — опора на мостовой, над ней — угол на высоте
## CITY_CABLE_UP; дальше опоры над переулками, не реже чем через CITY_CABLE_SPAN клеток (под
## каждой — мачта-рисунок CityMast), в конце — спуск на мостовую. Рычаг у площади включён,
## огонёк светит в опору: гондола ходит сама — днём от солнца, ночью на угле, как на курорте
## Снега (docs/ski.md). Опоры, рычаг и огонёк — обычные постройки: их можно снять и переставить.
const CITY_CABLE_UP: int = 22
const CITY_CABLE_SPAN: int = 58
## План линии: {"pylons": [клетки опор по порядку от площади], "lever", "ember", "ember_dir",
## "masts": [клетки опор над переулками], "to": "village" | "edge"}. Пусто — канатки нет.
var city_cable: Dictionary = {}


## Колонки от a до b лежат под линией канатки (с запасом в четыре клетки).
func _over_city_cable(a: int, b: int) -> bool:
	if city_cable.is_empty():
		return false
	var pylons: Array = city_cable["pylons"]
	var x0: int = (pylons[0] as Vector2i).x
	var x1: int = (pylons[pylons.size() - 1] as Vector2i).x
	return b >= mini(x0, x1) - 4 and a <= maxi(x0, x1) + 4


## Место опоре или мачте канатки в колонке x: выровненная улица без дома, фонарного столба и
## растения — или самый край площадки Мурграда (три клетки), — а над ней до каната (ряд row)
## пусто: гондоле есть где спуститься.
func _cable_spot(x: int, row: int) -> bool:
	if x < 3 or x > W - 4:
		return false
	var from_village: int = absi(x - village_cell.x) if village_cell.x >= 0 else W
	var village_edge: bool = from_village <= VILLAGE_HALF and from_village >= VILLAGE_HALF - 2
	if not village_edge and (_city_cols[x] == 0 or city_built(x) or _city_posts.has(x)):
		return false
	for t in city_trees:
		if t.x == x:
			return false
	for kind in city_spots:
		for c in city_spots[kind]:
			if (c as Vector2i).x == x:
				return false
	for y in range(row, surface[x]):
		if get_tile(x, y) != IDs.T.AIR:
			return false
	return true


## План линии канатки: dir — в какую сторону от площади она идёт, to_village — до Мурграда
## (иначе — до края города). Места нет — city_cable остаётся пустым.
func _plan_city_cable(dir: int, to_village: bool) -> void:
	city_cable = {}
	if city_span.x < 0:
		return
	var sx: int = W / 2 + dir * (CITY_SQUARE - 2)
	# Канат — на одной высоте над самой высокой улицей города.
	var top: int = H
	for x in range(city_span.x, city_span.y + 1):
		top = mini(top, surface[x])
	var row: int = top - CITY_CABLE_UP
	if row < 4:
		return
	# Конец линии: край площадки Мурграда (или ближайшее к нему свободное место улицы) — либо
	# последний переулок у края города.
	var far: int = village_cell.x - dir * VILLAGE_HALF if to_village else (city_span.y if dir > 0 else city_span.x)
	var ex: int = -1
	for k in 48:
		var x: int = far - dir * k
		if (x - sx) * dir < 24:
			break
		if _cable_spot(x, row):
			ex = x
			break
	if ex < 0:
		return
	# Опоры над переулками: каждая следующая — самая дальняя из тех, до которых хватает каната.
	var xs: Array[int] = [sx]
	var cur: int = sx
	while absi(ex - cur) > CITY_CABLE_SPAN:
		var next: int = cur + dir * CITY_CABLE_SPAN
		for back in CITY_CABLE_SPAN - 16:
			if _cable_spot(cur + dir * (CITY_CABLE_SPAN - back), row):
				next = cur + dir * (CITY_CABLE_SPAN - back)
				break
		xs.append(next)
		cur = next
	# Последняя опора у самого конца линии лишняя, если канат дотягивается и без неё.
	if xs.size() >= 2 and absi(ex - xs[xs.size() - 1]) < 16 and absi(ex - xs[xs.size() - 2]) <= CITY_CABLE_SPAN + 4:
		xs.remove_at(xs.size() - 1)
	xs.append(ex)
	var pylons: Array = [Vector2i(sx, surface[sx] - 1)]
	var masts: Array = []
	for k in xs.size():
		pylons.append(Vector2i(xs[k], row))
		if k > 0 and k < xs.size() - 1:
			masts.append(Vector2i(xs[k], row))
	pylons.append(Vector2i(ex, surface[ex] - 1))
	city_cable = {"pylons": pylons, "lever": Vector2i(sx - dir * 2, surface[sx] - 1),
			"ember": Vector2i(sx - dir * 4, surface[sx] - 1), "ember_dir": 0 if dir > 0 else 2,
			"masts": masts, "to": "village" if to_village else "edge"}


## Поставить канатку по плану city_cable: опоры, канаты, гондолу у площади, рычаг и огонёк.
## false — линии нет: плана нет, клетка занята или под канатом стена.
func _build_city_cable() -> bool:
	if city_cable.is_empty() or cableway == null:
		return false
	var pylons: Array = city_cable["pylons"]
	for c in pylons + [city_cable["lever"], city_cable["ember"]]:
		if machines.has(c) or get_tile_v(c) != IDs.T.AIR:
			return false
	for k in pylons.size() - 1:
		if cableway.path_blocked(pylons[k], pylons[k + 1]) != "":
			return false
	for c in pylons:
		MachineBase.place_machine("Pylon", c)
	for k in pylons.size() - 1:
		cableway.link(pylons[k], pylons[k + 1])
	cableway.add_cabin(pylons[0])
	if MachineBase.place_machine("Lever", city_cable["lever"]):
		(machines[city_cable["lever"]] as Lever).set_on(true)
	if MachineBase.place_machine("Ember", city_cable["ember"]):
		var em: Ember = machines[city_cable["ember"]] as Ember
		em.dir = int(city_cable["ember_dir"])
		em._on_turned()
		em.add_coal(4)
	return true


## Мачты под опорами над переулками, башни лифта на концах линии и таблички у них — рисунки
## города.
func _city_cable_decor() -> void:
	if city_cable.is_empty():
		return
	var pylons: Array = city_cable["pylons"]
	var first: Vector2i = pylons[0]
	var last: Vector2i = pylons[pylons.size() - 1]
	# Угловые опоры над концами линии держит башня лифта: гондола поднимается внутри неё.
	var towers: Array = [pylons[1], pylons[pylons.size() - 2]]
	for c in (city_cable["masts"] as Array) + towers:
		var cell: Vector2i = c
		var mast: CityMast = CityMast.new()
		mast.shaft = towers.has(cell)
		mast.height = float((surface[cell.x] - cell.y - 1) * TILE)
		mast.position = Vector2(float(cell.x * TILE) + TILE * 0.5, float(surface[cell.x] * TILE))
		add_world_node(mast)
		village_decor.append(mast)
	var dir: int = signi(last.x - first.x)
	var where: String = Tr.s("до Мурграда") if String(city_cable["to"]) == "village" else Tr.s("до края города")
	_ski_sign(first.x + dir, surface[first.x + dir], Tr.s("Канатка"),
			Tr.s("Городская канатка: гондола ходит сама над крышами — %s. Сесть — E у гондолы, позвать — E у опоры") % where)
	_ski_sign(last.x - dir, surface[last.x - dir], Tr.s("Канатка"),
			Tr.s("Городская канатка: над крышами — до площади котолёта. Сесть — E у гондолы, позвать — E у опоры"))


## Канатка в мире города из файла, записанного до неё: линия встаёт при загрузке, если её
## место свободно. true — построена.
func ensure_city_cable() -> bool:
	return _build_city_cable()


## Улица Мурграда: участки разной ширины (у кого-то домик-крошка, у кого-то дом с
## пристройкой и садом), дома собраны по сиду мира. Между участками — фонарики.
func _place_street(cx: int, floor_y: int, homes: Dictionary) -> void:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = int(world_seed) ^ VILLAGE_SALT
	var span: int = VILLAGE_STREET_X.y - VILLAGE_STREET_X.x
	var n: int = VILLAGE_STREET.size()
	var lots: Array[int] = []
	for i in n:
		lots.append(VILLAGE_LOT_MIN)
	var pool: int = span - (n - 1) - VILLAGE_LOT_MIN * n
	var guard: int = 0
	while pool > 0 and guard < 200:
		guard += 1
		var k: int = r.randi_range(0, n - 1)
		if lots[k] < VILLAGE_LOT_MAX:
			lots[k] += 1
			pool -= 1
	var houses: Array = []
	var used: int = 0
	for i in n:
		var h: VillageHouse = VillageHouse.new()
		h.style = VILLAGE_STREET[i]
		h.generate(r.randi(), lots[i])
		houses.append(h)
		var fp: Vector2i = h.footprint()
		used += fp.y - fp.x
	# Остаток — в зазоры между участками, поровну с хвостиком.
	var free: int = maxi(0, span - used)
	var gaps: Array[int] = []
	for i in n + 1:
		gaps.append(free / (n + 1))
	for i in free % (n + 1):
		gaps[1 + i % maxi(1, n - 1)] += 1
	var x: int = cx + VILLAGE_STREET_X.x + gaps[0]
	for i in n:
		var h: VillageHouse = houses[i]
		var fp: Vector2i = h.footprint()
		var left: int = x - fp.x
		h.place(Vector2(float(left * TILE), float(floor_y * TILE)))
		add_world_node(h)
		village_houses.append(h)
		var owner: int = h.owner_index()
		if owner >= 0:
			homes[owner] = Vector2i(left + h.npc_col(), floor_y)
		x += fp.y - fp.x
		if i < n - 1:
			# Столбик фонаря по рисунку детей — узор улицы, а сам фонарь на его кронштейне —
			# обычный фонарь-светильник (тайл): светит, его можно забрать и повесить обратно.
			var lx: int = x + gaps[i + 1] / 2
			var lamp: VillageLamp = VillageLamp.new()
			var cell: Vector2i = Vector2i(lx + 1, floor_y - VillageLamp.LANTERN_ROW)
			if is_protected(cell) or get_tile_v(cell) != IDs.T.AIR:
				lamp.side = -1
				cell = Vector2i(lx - 1, floor_y - VillageLamp.LANTERN_ROW)
			lamp.position = Vector2(float(lx * TILE) + TILE * 0.5, float(floor_y * TILE))
			add_world_node(lamp)
			village_decor.append(lamp)
			if get_tile_v(cell) == IDs.T.AIR:
				set_tile_raw(cell.x, cell.y, IDs.T.LIGHT_CRYSTAL)
		x += gaps[i + 1]


## Домик стиля style, левый нижний угол — клетка пола cell, участок budget клеток.
func _village_house_at(style: int, cell: Vector2i, budget: int) -> VillageHouse:
	var h: VillageHouse = VillageHouse.new()
	h.style = style
	h.generate(int(world_seed) ^ (VILLAGE_SALT + style * 7919), budget)
	h.place(Vector2(float(cell.x * TILE), float(cell.y * TILE)))
	add_world_node(h)
	village_houses.append(h)
	return h


## Низ небесного островка: каменный конус под дёрном, по клетке с краю на ряд,
## на кончике — светокристалл. Возвращает глубину конуса в рядах.
func _sky_island_underside(sx: int, sy: int, sw: int) -> int:
	var k: int = 0
	while true:
		var x0: int = sx + 1 + k
		var x1: int = sx + sw - 2 - k
		if x1 - x0 < 1:
			break
		var y: int = sy + 2 + k
		var tip: bool = x1 - x0 <= 2
		for x in range(x0, x1 + 1):
			var t: int = IDs.T.DIRT if k == 0 else IDs.T.STONE
			if tip and absi(2 * x - (x0 + x1)) <= 1:
				t = IDs.T.LIGHT_CRYSTAL
			set_tile_raw(x, y, t)
		k += 1
	return k


## Фонтан желаний Мурграда (null — деревни нет).
func fountain() -> VillageFountain:
	for n in village_decor:
		if n is VillageFountain and is_instance_valid(n):
			return n
	return null


## Фонтан ближе reach px к точке p — середине чаши (null — далеко или нет).
func fountain_near(p: Vector2, reach: float) -> VillageFountain:
	var f: VillageFountain = fountain()
	if f == null or f.pool_center().distance_to(p) > reach:
		return null
	return f


## Событие фонтана (Fx.FOUNTAIN, arg — вид << 4 | цветов в чаше): у всех в сети.
func fountain_event(arg: int) -> void:
	fountain_flowers = clampi(arg & 0x0F, 0, VillageFountain.MAX_FLOWERS)
	var f: VillageFountain = fountain()
	if f != null:
		f.play((arg >> 4) & 0x0F, fountain_flowers)


## Поставить блок «старт» в клетку c: котик начинает игру на этой карте отсюда (и сюда же
## возвращается, пока нет ядра). NO_START — убрать блок: старт снова у лагеря.
func set_start(c: Vector2i) -> void:
	if c == NO_START or not in_bounds(c.x, c.y):
		start_cell = NO_START
		spawn_point = camp_spawn
		return
	start_cell = c
	spawn_point = cell_to_world(c) + Vector2(0.0, -4.0)


## Лежанка (CatBed) ближе reach px к точке p (null — нет). Смотрит клетки рядом, не все машины.
func bed_near(p: Vector2, reach: float) -> Node:
	var c: Vector2i = world_to_cell(p)
	var best: Node = null
	var best_d: float = reach
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var m = machines.get(c + Vector2i(dx, dy))
			if m != null and is_instance_valid(m) and m is CatBed and not m.is_queued_for_deletion():
				var d: float = (m as Node2D).global_position.distance_to(p)
				if d <= best_d:
					best_d = d
					best = m
	return best


## Клетка — фундамент Мурграда (не копается).
func is_protected(c: Vector2i) -> bool:
	if Game.fair.sites.site_at(c) != 0:
		return true
	for r in protected_rects:
		if r.has_point(c):
			return true
	return false


## Дом жителя i (null — нет).
func house_of(i: int) -> VillageHouse:
	for h in village_houses:
		if is_instance_valid(h) and (h as VillageHouse).owner_index() == i:
			return h
	return null


## Домик, чья карта может накрывать точку p: герой в гостях ходит по ней в мировых px
## (HouseInterior.may_cover). Из подходящих — тот, чья дверь ближе. null — домика рядом нет.
func house_around(p: Vector2) -> VillageHouse:
	var best: VillageHouse = null
	var best_d: float = INF
	for h in village_houses:
		if not is_instance_valid(h):
			continue
		var door: Vector2 = (h as VillageHouse).door_pos()
		var d: float = door.distance_squared_to(p)
		if d < best_d and HouseInterior.may_cover(door, p, HouseInterior.reach_up(h)):
			best_d = d
			best = h
	return best


## Дверь домика ближе reach px к точке p (null — нет).
func house_door_near(p: Vector2, reach: float) -> VillageHouse:
	for h in village_houses:
		if is_instance_valid(h) and (h as VillageHouse).door_pos().distance_to(p) < reach:
			return h
	return null


## Дерево со стволом в столбце x — целиком: ствол вверх от земли и крона вокруг верха.
func _remove_tree_at(x: int) -> void:
	if x < 0 or x >= W:
		return
	var y: int = surface[x] - 1
	if get_tile(x, y) != IDs.T.TREE:
		return
	while y > 0 and get_tile(x, y) == IDs.T.TREE:
		set_tile_raw(x, y, IDs.T.AIR)
		y -= 1
	var top: int = y + 1
	for cy in range(top - 5, top + 2):
		for c in range(x - 3, x + 4):
			if get_tile(c, cy) == IDs.T.LEAVES:
				set_tile_raw(c, cy, IDs.T.AIR)


## Центр площадки: из кандидатов — с наименьшим перепадом высот, без воды, не над
## мелкой руиной и не над вентиляцией (выравнивание и нора засыпали бы их). -1 — места нет.
func _village_site() -> int:
	var best: int = -1
	var best_rough: int = 1 << 30
	for off in VILLAGE_OFFSETS:
		var cx: int = W / 2 + off
		if cx - VILLAGE_HALF < 4 or cx + VILLAGE_HALF > W - 5:
			continue
		var lo: int = H
		var hi: int = 0
		for x in range(cx - VILLAGE_HALF, cx + VILLAGE_HALF + 1):
			lo = mini(lo, surface[x])
			hi = maxi(hi, surface[x])
		if hi > SEA_LEVEL or lo - int(VILLAGE_SKY[2]) - 12 < 2:
			continue
		var blocked: bool = false
		for rc in ruin_caches:
			if absi(int(rc.get("cx", -999)) - cx) <= VILLAGE_HALF + 8 \
					and int(rc.get("floor", 999)) <= lo + int(VILLAGE_BURROW[2]) + 8:
				blocked = true
				break
		for v in vents:
			if absi(v.x - cx) <= VILLAGE_HALF + 2 and v.y <= lo + int(VILLAGE_BURROW[2]) + 4:
				blocked = true
				break
		if blocked:
			continue
		if hi - lo < best_rough:
			best_rough = hi - lo
			best = cx
	return best


## Пол деревни-долины (_village_valley) или -1 — обычное выравнивание по верху.
var _village_floor: int = -1


## Горы (Biomes.GEN peaks): вершины выше небесного островка — ровного места нет ни у
## одного кандидата. Тогда деревня — в долине: площадка срезается вниз до средней
## высоты (не ниже, чем нужно островку над ней), по краям — скальные стены долины.
## Руины — как в _village_site. Вода: сначала (wet_ok = false) — ни одной колонки ниже
## уровня моря. Не нашлось и так — где таких колонок меньше всего: пол долины выше моря,
## выравнивание засыпает их землёй. Без этого на сиде 7331 у каждого кандидата в Горах и
## Костяном краю две-три колонки были на клетку ниже моря — деревни не было вовсе, а
## поручения края вели к её жителям. -1 — и так места нет.
func _village_valley(wet_ok: bool) -> int:
	var best: int = -1
	var best_rough: int = 1 << 30
	var sky_floor: int = int(VILLAGE_SKY[2]) + 14
	for off in VILLAGE_OFFSETS:
		var cx: int = W / 2 + off
		if cx - VILLAGE_HALF < 4 or cx + VILLAGE_HALF > W - 5:
			continue
		var lo: int = H
		var hi: int = 0
		var sum: int = 0
		var wet: int = 0
		for x in range(cx - VILLAGE_HALF, cx + VILLAGE_HALF + 1):
			lo = mini(lo, surface[x])
			hi = maxi(hi, surface[x])
			sum += surface[x]
			if surface[x] > SEA_LEVEL:
				wet += 1
		if wet > 0 and not wet_ok:
			continue
		var floor_y: int = clampi(int(round(float(sum) / float(2 * VILLAGE_HALF + 1))), sky_floor, SEA_LEVEL - 1)
		var blocked: bool = false
		for rc in ruin_caches:
			if absi(int(rc.get("cx", -999)) - cx) <= VILLAGE_HALF + 8 \
					and int(rc.get("floor", 999)) <= floor_y + int(VILLAGE_BURROW[2]) + 8:
				blocked = true
				break
		for v in vents:
			if absi(v.x - cx) <= VILLAGE_HALF + 2 and v.y <= floor_y + int(VILLAGE_BURROW[2]) + 4:
				blocked = true
				break
		if blocked:
			continue
		# Сначала меньше колонок ниже моря, потом — ровнее (без воды wet везде 0).
		var rough: int = wet * H + hi - lo
		if rough < best_rough:
			best_rough = rough
			best = cx
			_village_floor = floor_y
	return best


# ------------------------------------------------------------ ПЛОДОВЫЕ РАСТЕНИЯ (docs/cats.md)
# Сакуры (рисунок ребёнка), яблони и цветочные кусты — фон, не стены: у деревни и
# по лугам мира. Места — свой ГСЧ от сида: у всех в сети те же растения в том же
# порядке; что на них висит — Game.flora.

## Растения текущего мира (Plant), номер — индекс в Game.flora.
var plants: Array = []
const PLANT_SALT: int = 0x504C4E54   # «PLNT»
## Сколько растений по лугам (кроме деревенских), не ближе этого друг к другу.
const PLANTS_WILD: int = 24
const PALMS_MAX: int = 6
const PLANT_GAP: int = 9


func _clear_plants() -> void:
	_sky_plant = null
	_burrow_plant = null
	_way_plants.clear()
	for p in plants:
		if is_instance_valid(p):
			p.queue_free()
	plants.clear()


func _place_plants() -> void:
	_clear_plants()
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = int(world_seed) ^ PLANT_SALT
	var taken: Array[int] = []
	# У деревни: сакура у таблички, яблоня и куст у околицы, а в садиках домов —
	# свои кусты и деревья (VillageHouse.garden_plants()).
	if village_cell.x >= 0:
		# Куст — не под лианой к небесному островку (cx − 37): там E — «лезть», а не цветы.
		for e in [["sakura", 46], ["apple", -44], ["bush", -41]]:
			var x: int = village_cell.x + int(e[1])
			var near: Plant = _add_plant(String(e[0]), x, village_cell.y)
			taken.append(x)
			if _burrow_plant == null:
				# Сакура у таблички держит лиану в нору разведчика: её не рубят.
				_burrow_plant = near
				near.no_chop = true
		# Небесный островок звездочёта: на краю — сакура, с её кроны до площади свисает
		# лиана (раньше — свечник из тайлов). Её не рубят: иначе к звездочёту не залезть.
		var sky_x: int = star_island.x + int(VILLAGE_SKY[3]) - 1
		_sky_plant = _add_plant("sakura", sky_x, star_island.y)
		_sky_plant.no_chop = true
		for h in village_houses:
			if not is_instance_valid(h):
				continue
			var left: int = int(round((h as VillageHouse).floor_left.x / float(TILE)))
			var ground: int = int(round((h as VillageHouse).floor_left.y / float(TILE)))
			for gp in (h as VillageHouse).garden_plants():
				var gx: int = left + int(gp[1])
				_add_plant(String(gp[0]), gx, ground)
				taken.append(gx)
	# Город котиков: в переулках — сакуры и яблони (вишни к пирогу растут прямо в городе). На
	# мостовую дикие растения не встают (is_paved): их место — за городом.
	for k in city_trees.size():
		var tc: Vector2i = city_trees[k]
		_add_plant("sakura" if k % 2 == 0 else "apple", tc.x, tc.y)
		taken.append(tc.x)
	var kinds: Array = Biomes.plant_kinds(biome)
	if not WorldPack.plant_kinds().is_empty():
		kinds = WorldPack.plant_kinds()   # свой мир сервера: свои виды растений
	var wild: int = int(round(float(PLANTS_WILD) * WorldPack.plant_density()))
	var tries: int = 0
	while plants.size() < wild + 4 and tries < 400:
		tries += 1
		var x: int = r.randi_range(6, W - 7)
		var ground: int = surface[x]
		if absi(x - W / 2) <= 26 or is_paved(x):
			continue
		if village_cell.x >= 0 and absi(x - village_cell.x) <= VILLAGE_HALF + 4:
			continue
		if get_tile(x, ground) != IDs.T.GRASS or ground > SEA_LEVEL:
			continue
		var ok_spot: bool = true
		for t in taken:
			if absi(t - x) < PLANT_GAP:
				ok_spot = false
				break
		if not ok_spot:
			continue
		for c in range(x - 2, x + 3):
			if absi(surface[c] - ground) > 1 or get_tile(c, surface[c] - 1) == IDs.T.TREE:
				ok_spot = false
				break
		if not ok_spot:
			continue
		var wild_kind: String = String(kinds[r.randi_range(0, kinds.size() - 1)])
		if Plant.is_low(wild_kind) and get_tile(x, ground - 1) != IDs.T.AIR:
			continue   # низкое растение (боровики) кочка мха накрыла бы целиком
		_add_plant(wild_kind, x, ground)
		taken.append(x)
	var own_kinds: Array = WorldPack.plant_kinds()
	if Biomes.native_trees(biome) and (own_kinds.is_empty() or own_kinds.has("palm")):
		_place_palms(r, taken)
	if Biomes.native_trees(biome) and own_kinds.is_empty():
		_place_spot_trees(taken)
	# Сакуры дороги в спрятанный Мурград (_place_village_way) — последними: номера остальных
	# растений мира остаются прежними. Их не рубят: они держат лианы.
	for c in village_way_trees:
		var way: Plant = _add_plant("sakura", c.x, c.y)
		way.no_chop = true
		_way_plants.append(way)
		taken.append(c.x)
	# Каучуковые деревья (docs/rubber.md) — самыми последними: номера всех прежних растений
	# остаются теми же. Где они растут — Biomes.rubber_grows (там же сок и резину просят у
	# прилавка).
	if Biomes.rubber_grows(biome):
		_place_rubber_trees(taken)
	# Колоски и гнёзда пыхтунов (docs/cats.md, «Пирог своими лапами») — после каучуковых
	# деревьев: номера всех прежних растений остаются теми же. Растут в каждом краю — пирог
	# пекут везде; в свой мир сервера с собственным списком растений идут, только если в нём
	# названы.
	for kind in PIE_PLANTS:
		if own_kinds.is_empty() or own_kinds.has(String(kind)):
			_place_pie_plants(String(kind), taken)
	# Коровки-котики (#1216, docs/cats.md) — за колосками и гнёздами, по тем же правилам места:
	# пасутся на лугах каждого края; в свой мир сервера со своим списком растений идут, только
	# если он их называет. Досаженные деревья встают после них — в самом конце и не вплотную.
	if own_kinds.is_empty() or own_kinds.has("cow"):
		_place_pie_plants("cow", taken, COW_PLANTS)
	# Ёлочный лес (#1245, docs/forest.md): боровики и частокол елей по всему краю. За коровками:
	# номера всех прежних растений остаются теми же. Боровики — раньше елей: ели встают через
	# 4–6 столбцов, и грибу (не ближе трёх к стволу) между ними места бы не осталось; так ели
	# обступают грибные места.
	if (biome == Biomes.FOREST and own_kinds.is_empty()) or own_kinds.has("boletus"):
		_place_pie_plants("boletus", taken, FOREST_MUSHROOMS)
	if biome == Biomes.FOREST and own_kinds.is_empty():
		_place_forest(taken)
	# Досадить деревья до нижней границы (#925) — самыми последними: номера всех прежних
	# растений остаются теми же. В свой мир сервера с собственным списком растений не идут.
	if own_kinds.is_empty():
		_fill_trees(taken)
	# Яблоня двора у Большого дерева (ADR-012, этап Д3а) — после всех: номера прежних растений
	# остаются теми же. Встаёт на ровной траве площадки лагеря, со спелыми яблоками; в мире без
	# двора (глава, другой край, свой мир сервера) её нет, а в файле, записанном до двора, она
	# не встаёт (apply_plant_specs).
	yard_apple = null
	if yard_stands():
		yard_apple = _add_plant("apple", beacon_cell.x + HomeYard.APPLE_X, beacon_cell.y + 1)
		yard_apple.late = true


## Сколько сакур, яблонь и пальм в мире самое меньшее. Обычно их 21–30, но на части сидов рельеф
## оставляет мало ровной травы — выходило 16–18 (#925): меньше плодов, брёвен и лакомств для
## червя. С «Миром дня» (ADR-023) такой мир в неудачный день достаётся сразу всем. В краю, где
## деревьев меньше по замыслу (город) или так велел свой мир сервера, граница ниже во столько же.
## Тем же правилом — ёлочки в «Снегу», грибы в грибном лесу, ёлочки в горах (#1516): там граница не
## действовала, и ёлочек выходило 12–20 на мир, а брёвен до котолёта нужно на дюжину деревьев.
const TREES_MIN: int = 22
const TREE_FILL_SALT: int = 0x54524D4E   # «TRMN»


## Деревья мира, что дают плоды и брёвна: сакуры, яблони и пальмы (растущие).
func fruit_trees() -> int:
	var n: int = 0
	for p in plants:
		if is_instance_valid(p) and (p as Plant).alive and String((p as Plant).kind) in ["sakura", "apple", "palm"]:
			n += 1
	return n


## Деревья, что держат границу TREES_MIN: в краях со своим деревом (Biomes.tree_swap) — это дерево,
## и только то, что можно срубить; в остальных — fruit_trees().
func grove_trees() -> int:
	var own: String = Biomes.tree_swap(biome)
	if own == "":
		return fruit_trees()
	var n: int = 0
	for p in plants:
		if is_instance_valid(p) and (p as Plant).alive and (p as Plant).kind == own and not (p as Plant).no_chop:
			n += 1
	return n


## Досадить сакуры и яблони (или своё дерево края), если деревьев вышло меньше TREES_MIN: на ровной траве, по тем же
## правилам места, что у каучуковых деревьев (_wild_tree_spot). Сажает то, чего меньше. Свой ГСЧ:
## остальной мир на том же сиде не сдвигается. Деревья помечены late — в мире из сохранения
## старше этой правки они встают, только если их место не застроено (apply_plant_specs).
## Ровной травы может не хватить и так (горы, море на полмира) — тогда деревьев меньше границы.
func _fill_trees(taken: Array[int]) -> void:
	var k: float = minf(1.0, float(WorldPack.gen("trees", float(Biomes.gen(biome, "trees", 1.0))))) \
			* minf(1.0, WorldPack.plant_density())
	var want: int = int(round(float(TREES_MIN) * maxf(0.0, k)))
	var kinds: Dictionary = {"sakura": 0, "apple": 0}
	for p in plants:
		if is_instance_valid(p) and kinds.has(String((p as Plant).kind)):
			kinds[String((p as Plant).kind)] = int(kinds[String((p as Plant).kind)]) + 1
	var n: int = grove_trees()
	if n >= want:
		return
	var own: String = Biomes.tree_swap(biome)
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = int(world_seed) ^ TREE_FILL_SALT
	# Столбцы мира в случайном порядке — и по всем, а не наугад: в тесном мире годных мест
	# единицы, и случайные пробы их не находили. Сначала с обычным зазором между растениями;
	# не хватило — с зазором, с каким деревья отрастают на лугах сами (TREE_MIN_GAP).
	var columns: Array = range(6, W - 6)
	for i in range(columns.size() - 1, 0, -1):
		var j: int = r.randi_range(0, i)
		var swap: int = columns[i]
		columns[i] = columns[j]
		columns[j] = swap
	if own != "":
		columns.sort_custom(func(a: int, b: int) -> bool: return absi(a - W / 2) < absi(b - W / 2))
	for gap in [PLANT_GAP, TREE_MIN_GAP]:
		for x in columns:
			if n >= want:
				return
			if not _wild_tree_spot(int(x), taken, int(gap)):
				continue
			var kind: String = own
			if own == "":
				kind = "apple" if int(kinds["apple"]) <= int(kinds["sakura"]) else "sakura"
				kinds[kind] = int(kinds[kind]) + 1
			var tree: Plant = _add_plant(kind, int(x), surface[int(x)])
			tree.late = true
			taken.append(int(x))
			n += 1


## Колоски и гнёзда пыхтунов на лугах мира: сколько их (count), соль своего ГСЧ (остальной
## мир на том же сиде не сдвигается) и в скольких клетках от лагеря стоят первые два — по
## одному с каждой стороны (near, от и до): мука и яйцо находятся в первой же прогулке.
const PIE_PLANTS: Dictionary = {
	"wheat": {"count": 8, "salt": 0x57484554, "near": Vector2i(27, 75)},   # «WHET»
	"nest": {"count": 5, "salt": 0x4E455354, "near": Vector2i(30, 105)},   # «NEST»
}
## Колоски и гнёзда низкие и растут под боком у других растений: не ближе PIE_PLANT_GAP клеток
## к стволу или кусту (ближе нельзя и сажать — plant_denial) и, пока такие места есть, не
## дальше PIE_PLANT_SNUG. Дереву там всё равно не вырасти (TREE_MIN_GAP), поэтому новые
## растения почти не отнимают места у ростков, которые сажает рассвет (regrow_trees).
const PIE_PLANT_GAP: int = 3
const PIE_PLANT_SNUG: int = 5
## В полосе у лагеря (near) места нет — с этой стороны там Мурград на траве, вода, лава или
## голый камень: первое растение встаёт на ближайшем годном месте за полосой, не дальше
## стольких клеток (сид 5150: в Адском и Костяном краю ни одной коровки у лагеря). Так же —
## первые каучуковые деревья (RUBBER_NEAR, сид 8888).
const PIE_PLANT_FAR: int = 60
## Коровки-котики (#1216): три на мир, первые две — по одной с каждой стороны от лагеря.
const COW_PLANTS: Dictionary = {"count": 3, "salt": 0x434F5753, "near": Vector2i(32, 110)}   # «COWS»
## Боровики Ёлочного леса (#1245): грибные места под елями, первые два — недалеко от лагеря, по
## одному с каждой стороны (ближе 27 клеток низкие растения не встают: _pie_plant_spot). Деревня
## закрыла одну сторону целиком — оба с другой (swap, _place_pie_plants).
const FOREST_MUSHROOMS: Dictionary = {"count": 14, "salt": 0x424F4C45, "near": Vector2i(27, 60), "swap": true}   # «BOLE»
## Частокол елей (#1245): шаг между стволами — от и до столбцов; у лагеря — площадка базы
## (±13 клеток), ели встают сразу за ней и видны с посадки.
const FOREST_STEP: Vector2i = Vector2i(4, 6)
const FOREST_CAMP: int = 15
const FOREST_SALT: int = 0x46525354   # «FRST»


## Ёлочный лес: ели по всей ровной траве края через FOREST_STEP столбцов — мимо двора, Мурграда,
## мостовой и воды, не ближе трёх столбцов к другому стволу. Свой ГСЧ: остальной мир на том
## же сиде не сдвигается. Ель встаёт и на склоне в клетку — лес не только на ровном.
func _place_forest(taken: Array[int]) -> void:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = int(world_seed) ^ FOREST_SALT
	var x: int = 6 + r.randi_range(0, FOREST_STEP.y)
	while x < W - 7:
		if _forest_spot(x, taken):
			# late — как деревья, досаженные до нижней границы: стоят в конце списка растений.
			var fir: Plant = _add_plant("spruce", x, surface[x])
			fir.late = true
			taken.append(x)
			x += r.randi_range(FOREST_STEP.x, FOREST_STEP.y)
		else:
			x += 1


## Годится ли столбец x под ель частокола: трава не у двора, не в Мурграде и не на мостовой,
## не ниже моря, соседние столбцы — не круче клетки, над землёй есть место стволу.
func _forest_spot(x: int, taken: Array[int]) -> bool:
	if x < 6 or x > W - 7 or absi(x - W / 2) <= FOREST_CAMP or is_paved(x):
		return false
	if village_cell.x >= 0 and absi(x - village_cell.x) <= VILLAGE_HALF + 4:
		return false
	var ground: int = surface[x]
	if get_tile(x, ground) != IDs.T.GRASS or ground > SEA_LEVEL:
		return false
	for t in taken:
		if absi(t - x) < 3:
			return false
	for c in range(x - 1, x + 2):
		if absi(surface[c] - ground) > 1 or get_tile(c, surface[c] - 1) != IDs.T.AIR:
			return false
	return _plant_room(Vector2i(x, ground))


## Низкие растения вида kind по правилам колосков и гнёзд; spec — их число, соль и где первые
## (пусто — из PIE_PLANTS).
func _place_pie_plants(kind: String, taken: Array[int], spec: Dictionary = {}) -> void:
	if spec.is_empty():
		spec = PIE_PLANTS[kind]
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = int(world_seed) ^ int(spec["salt"])
	var near: Vector2i = spec["near"]
	var n: int = 0
	# Город котиков: у лагеря — улицы, и первые колоски и гнёзда растут в скверах у площади.
	for c in city_spots.get(kind, []):
		_add_plant(kind, (c as Vector2i).x, (c as Vector2i).y)
		taken.append((c as Vector2i).x)
		n += 1
	var in_gardens: bool = n > 0
	# Первые два — у лагеря, по одному с каждой стороны: сначала под боком у растений,
	# потом — где придётся.
	var lost: int = 0   # сторона, где места не нашлось вовсе (−1 или 1); 0 — нашлось с обеих
	for side in [-1, 1]:
		if in_gardens:
			break
		var put: bool = false
		for snug in [true, false]:
			for attempt in 80:
				var x: int = W / 2 + side * r.randi_range(near.x, near.y)
				if _pie_plant_spot(x, taken, snug):
					_add_plant(kind, x, surface[x])
					taken.append(x)
					n += 1
					put = true
					break
			if put:
				break
		# В полосе места нет — ближайшее годное за ней (PIE_PLANT_FAR), без ГСЧ: мир, где
		# полоса нашлась, остаётся прежним.
		if not put:
			for d in range(near.y + 1, near.y + PIE_PLANT_FAR + 1):
				var x3: int = W / 2 + side * d
				if _pie_plant_spot(x3, taken, false):
					_add_plant(kind, x3, surface[x3])
					taken.append(x3)
					n += 1
					put = true
					break
		if not put:
			lost = side
	# С одной стороны места нет и за полосой: там деревня на всю полосу (лес на сиде 1001:
	# деревня в 80 колонках закрывает 26–134 колонки, ближайший боровик с той стороны — в 158).
	# Растениям со spec["swap"] (боровики: Бабушке нужно восемь грибов, а грибное место даёт
	# два) второе место у лагеря — с другой стороны, ближайшее годное от начала полосы, без
	# ГСЧ. Мир, где места нашлись с обеих сторон, остаётся прежним; колоски, гнёзда и коровки
	# так не переносятся — их миры не меняются.
	if lost != 0 and bool(spec.get("swap", false)):
		for d in range(near.x, near.y + PIE_PLANT_FAR + 1):
			var x4: int = W / 2 - lost * d
			if _pie_plant_spot(x4, taken, false):
				_add_plant(kind, x4, surface[x4])
				taken.append(x4)
				n += 1
				break
	for snug in [true, false]:
		var tries: int = 0
		while n < int(spec["count"]) and tries < 400:
			tries += 1
			var x2: int = r.randi_range(6, W - 7)
			if _pie_plant_spot(x2, taken, snug):
				_add_plant(kind, x2, surface[x2])
				taken.append(x2)
				n += 1


## Годится ли столбец x под колоски или гнездо: ровная трава под открытым небом, не у воды,
## мимо базы и Мурграда, не теснее PIE_PLANT_GAP к другим растениям (taken — их столбцы).
## snug — только под боком у растения: не дальше PIE_PLANT_SNUG от ближайшего.
func _pie_plant_spot(x: int, taken: Array[int], snug: bool = false) -> bool:
	if x < 6 or x > W - 7 or absi(x - W / 2) <= 26:
		return false
	if village_cell.x >= 0 and absi(x - village_cell.x) <= VILLAGE_HALF + 4:
		return false
	if is_paved(x):
		return false   # Город котиков: на мостовой не растут; их место — скверы и луг за городом
	var ground: int = surface[x]
	if get_tile(x, ground) != IDs.T.GRASS or ground > SEA_LEVEL:
		return false
	var nearest: int = W
	for t in taken:
		nearest = mini(nearest, absi(t - x))
	if nearest < PIE_PLANT_GAP or (snug and nearest > PIE_PLANT_SNUG):
		return false
	for c in range(x - 1, x + 2):
		if absi(surface[c] - ground) > 1 or get_tile(c, surface[c] - 1) != IDs.T.AIR:
			return false
	return _small_plant_room(Vector2i(x, ground))


## Над клеткой земли ground есть место низкому растению: две пустые клетки и ни одной
## постройки в них (деревьям нужно четыре — _plant_room).
func _small_plant_room(ground: Vector2i) -> bool:
	var soil: int = get_tile(ground.x, ground.y)
	if soil != IDs.T.GRASS and soil != IDs.T.DIRT and soil != IDs.T.MOSS:
		return false
	for dy in range(1, 3):
		var c: Vector2i = Vector2i(ground.x, ground.y - dy)
		if get_tile_v(c) != IDs.T.AIR or machines.has(c):
			return false
	return true


## Колоски возвращаются на луга. Их можно срезать под корень и смолоть все до одного — и муки
## в мире больше не будет. Поэтому рассвет, когда куртинок осталось меньше WHEAT_KEEP, сажает
## одну новую: на траве под открытым небом, вдали от героев; росток вырастет сам. Гнёзда
## пыхтунов не рубят — им это не нужно. Возвращает, сколько посажено.
const WHEAT_KEEP: int = 4


func regrow_wheat(day: int) -> int:
	var own_kinds: Array = WorldPack.plant_kinds()
	if not own_kinds.is_empty() and not own_kinds.has("wheat"):
		return 0
	var taken: Array[int] = []
	var wheat: int = 0
	for p in plants:
		if not is_instance_valid(p) or not (p as Plant).alive:
			continue
		taken.append(world_to_cell((p as Plant).global_position).x)
		if (p as Plant).kind == "wheat":
			wheat += 1
	if wheat >= WHEAT_KEEP:
		return 0
	var heroes: Array = []
	for h in Game.players:
		if h != null and is_instance_valid(h):
			heroes.append(world_to_cell(h.global_position).x)
	if heroes.is_empty() and Game.local_player != null and is_instance_valid(Game.local_player):
		heroes.append(world_to_cell(Game.local_player.global_position).x)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = int(world_seed) ^ int(PIE_PLANTS["wheat"]["salt"]) ^ (day * 7919)
	for attempt in 80:
		var x: int = rng.randi_range(6, W - 7)
		if not _pie_plant_spot(x, taken):
			continue
		var near_hero: bool = false
		for hx in heroes:
			if absi(int(hx) - x) < Balance.TREE_REGROW_HERO_GAP:
				near_hero = true
				break
		if near_hero or plant_denial("wheat", Vector2i(x, surface[x] - 1)) != "":
			continue
		add_planted("wheat", x, surface[x], Game.game_time)
		Game.note_planted()
		return 1
	return 0


## Сакура на островке звездочёта (держит лиану; null — деревни нет).
var _sky_plant: Plant = null
const SPOT_TREE_SALT: int = 0x54525350   # «TRSP»
## Сколько новых деревьев встаёт на местах бывших свечников.
const SPOT_TREES_MAX: int = 22


## Сакуры и яблони на местах бывших свечников (tree_spots): лес из новых деревьев
## там же, где был старый, — не теснее PLANT_GAP, мимо базы, Мурграда и озёр.
func _place_spot_trees(taken: Array[int]) -> void:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = int(world_seed) ^ SPOT_TREE_SALT
	var n: int = 0
	for x in tree_spots:
		if n >= SPOT_TREES_MAX:
			return
		var ground: int = surface[x]
		if absi(x - W / 2) <= 26 or get_tile(x, ground) != IDs.T.GRASS or ground > SEA_LEVEL or is_paved(x):
			continue
		if village_cell.x >= 0 and absi(x - village_cell.x) <= VILLAGE_HALF + 4:
			continue
		var ok_spot: bool = true
		for t in taken:
			if absi(t - x) < PLANT_GAP:
				ok_spot = false
				break
		if not ok_spot:
			continue
		for c in range(x - 2, x + 3):
			if absi(surface[c] - ground) > 1 or get_tile(c, surface[c] - 1) != IDs.T.AIR:
				ok_spot = false
				break
		if not ok_spot:
			continue
		_add_plant("sakura" if r.randf() < 0.55 else "apple", x, ground)
		taken.append(x)
		n += 1


const RUBBER_TREE_SALT: int = 0x52554252   # «RUBR»
## Каучуковых деревьев на лугах мира. Первые два — недалеко от лагеря, по одному с каждой
## стороны (от RUBBER_NEAR.x до RUBBER_NEAR.y клеток): сок находится в первой же прогулке.
const RUBBER_TREES: int = 6
const RUBBER_NEAR: Vector2i = Vector2i(30, 95)


## Каучуковые деревья: на ровной траве, не теснее PLANT_GAP к другим растениям, мимо базы,
## Мурграда и озёр. Свой ГСЧ: остальной мир на том же сиде не сдвигается.
func _place_rubber_trees(taken: Array[int]) -> void:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = int(world_seed) ^ RUBBER_TREE_SALT
	var n: int = 0
	# Город котиков: у лагеря — улицы, и первые деревья растут в скверах у площади.
	for c in city_spots["rubber"]:
		_add_plant("rubber", (c as Vector2i).x, (c as Vector2i).y)
		taken.append((c as Vector2i).x)
		n += 1
	var in_gardens: bool = n > 0
	for side in [-1, 1]:
		if in_gardens:
			break
		var put: bool = false
		for attempt in 80:
			var x: int = W / 2 + side * r.randi_range(RUBBER_NEAR.x, RUBBER_NEAR.y)
			if _wild_tree_spot(x, taken):
				_add_plant("rubber", x, surface[x])
				taken.append(x)
				n += 1
				put = true
				break
		# В полосе места нет (Мурград, вода) — ближайшее годное за ней, как у первых колосков и
		# коровок (PIE_PLANT_FAR); без ГСЧ (сид 8888: у лагеря ни одного каучукового дерева).
		if not put:
			for d in range(RUBBER_NEAR.y + 1, RUBBER_NEAR.y + PIE_PLANT_FAR + 1):
				var x3: int = W / 2 + side * d
				if _wild_tree_spot(x3, taken):
					_add_plant("rubber", x3, surface[x3])
					taken.append(x3)
					n += 1
					break
	# Ни с одной стороны у лагеря места не нашлось: с одной — Мурград, с другой луг засажен через
	# каждые 10 столбцов (сид 8128). Тогда одно дерево — на ближайшем месте с зазором, с каким
	# деревья отрастают на лугах сами (TREE_MIN_GAP), как досадка деревьев (_fill_trees). Без ГСЧ;
	# миры, где у лагеря каучук уже есть, не меняются.
	if not in_gardens and n == 0:
		for d in range(RUBBER_NEAR.x, RUBBER_NEAR.y + PIE_PLANT_FAR + 1):
			for side in [-1, 1]:
				var x4: int = W / 2 + side * d
				if n == 0 and _wild_tree_spot(x4, taken, TREE_MIN_GAP):
					_add_plant("rubber", x4, surface[x4])
					taken.append(x4)
					n += 1
			if n > 0:
				break
	var tries: int = 0
	while n < RUBBER_TREES and tries < 400:
		tries += 1
		var x2: int = r.randi_range(6, W - 7)
		if _wild_tree_spot(x2, taken):
			_add_plant("rubber", x2, surface[x2])
			taken.append(x2)
			n += 1


## Годится ли столбец x под дикое дерево (каучуковое и досаженное до нижней границы): ровная
## трава не у лагеря, не в Мурграде и не на мостовой, не теснее gap столбцов к другим
## растениям, над землёй есть место стволу.
func _wild_tree_spot(x: int, taken: Array[int], gap: int = PLANT_GAP) -> bool:
	if x < 6 or x > W - 7 or absi(x - W / 2) <= 26 or is_paved(x):
		return false
	if village_cell.x >= 0 and absi(x - village_cell.x) <= VILLAGE_HALF + 4:
		return false
	var ground: int = surface[x]
	if get_tile(x, ground) != IDs.T.GRASS or ground > SEA_LEVEL:
		return false
	for t in taken:
		if absi(t - x) < gap:
			return false
	for c in range(x - 2, x + 3):
		if absi(surface[c] - ground) > 1 or get_tile(c, surface[c] - 1) != IDs.T.AIR:
			return false
	return _plant_room(Vector2i(x, ground))


## Над клеткой земли ground есть место дереву: трава или глина под стволом, четыре пустые
## клетки над ней и ни одной постройки в них.
func _plant_room(ground: Vector2i) -> bool:
	var soil: int = get_tile(ground.x, ground.y)
	if soil != IDs.T.GRASS and soil != IDs.T.DIRT and soil != IDs.T.MOSS:
		return false
	for dy in range(1, 5):
		var c: Vector2i = Vector2i(ground.x, ground.y - dy)
		if get_tile_v(c) != IDs.T.AIR or machines.has(c):
			return false
	return true


## Пальмы — на песке у воды (берега озёр), до PALMS_MAX штук, не теснее PLANT_GAP.
func _place_palms(r: RandomNumberGenerator, taken: Array[int]) -> void:
	var palms: int = 0
	for x in range(8, W - 9):
		if palms >= PALMS_MAX:
			return
		var ground: int = surface[x]
		if get_tile(x, ground) != IDs.T.SAND or ground > SEA_LEVEL or absi(x - W / 2) <= 26:
			continue
		if village_cell.x >= 0 and absi(x - village_cell.x) <= VILLAGE_HALF + 4:
			continue
		var near_water: bool = false
		for c in range(x - 10, x + 11):
			if c >= 0 and c < W and get_tile(c, surface[c]) == IDs.T.WATER or (c >= 0 and c < W
					and get_tile(c, surface[c] - 1) == IDs.T.WATER):
				near_water = true
				break
		if not near_water:
			continue
		var ok_spot: bool = true
		for t in taken:
			if absi(t - x) < PLANT_GAP:
				ok_spot = false
				break
		for c in range(x - 1, x + 2):
			if absi(surface[c] - ground) > 1 or get_tile(c, ground - 1) != IDs.T.AIR:
				ok_spot = false
		if not ok_spot or r.randf() > 0.75:
			continue
		_add_plant("palm", x, ground)
		taken.append(x)
		palms += 1


# ------------------------------------------------------------ ОЗЁРА
## Озёра на поверхности: [левый край, ширина, уровень воды, глубина]. Вода вровень с
## самой низкой землёй участка, дно и стенки — песок (вода не утекает в пещеры),
## по бокам песчаные пляжи. Подальше от базы, деревни и мелких руин.
var lakes: Array = []
const LAKE_SALT: int = 0x4C616B65
const LAKES_MAX: int = 3
## Самая глубокая чаша озера, клеток воды (под ней ещё два ряда песка).
const LAKE_DEPTH_MAX: int = 5
## Рыбки и рачки озёр (WaterLife; у каждого игрока свои).
var water_life: WaterLife = null


func _place_lakes() -> void:
	lakes.clear()
	if is_instance_valid(water_life):
		water_life.queue_free()
	water_life = null
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = int(world_seed) ^ LAKE_SALT
	var tries: int = 0
	var lakes_max: int = int(round(float(LAKES_MAX) * WorldPack.gen("lakes", 1.0)))
	# Адский край: вместо озёр лава. Раньше функцию там не звали, и после перелёта с Луга в крае
	# оставались записи и рыбки прежних озёр.
	if bool(Biomes.gen(biome, "lava_sea", false)):
		lakes_max = 0
	while lakes.size() < lakes_max and tries < 60 * maxi(1, lakes_max / LAKES_MAX):
		tries += 1
		var w: int = r.randi_range(14, 22)
		var x0: int = r.randi_range(16, W - 16 - w)
		var x1: int = x0 + w
		if x1 + 6 > W / 2 - 40 and x0 - 6 < W / 2 + 40:
			continue
		if village_cell.x >= 0 and x1 + 6 > village_cell.x - VILLAGE_HALF - 12 \
				and x0 - 6 < village_cell.x + VILLAGE_HALF + 12:
			continue
		# Город котиков: озёра — за городом, а не под домами и не поперёк улицы.
		if city_span.x >= 0 and x1 + 6 > city_span.x and x0 - 6 < city_span.y:
			continue
		var clash: bool = false
		for l in lakes:
			if x1 + 24 > int(l[0]) and x0 - 24 < int(l[0]) + int(l[1]):
				clash = true
		for rc in ruin_caches:
			if absi(int(rc.get("cx", -999)) - (x0 + x1) / 2) < w and int(rc.get("floor", 999)) < surface[x0] + 14:
				clash = true
		if clash:
			continue
		var lo: int = H
		var hi: int = 0
		for x in range(x0 - 4, x1 + 5):
			lo = mini(lo, surface[x])
			hi = maxi(hi, surface[x])
		if hi - lo > 4 or hi > H - 40:
			continue
		# Станция под пляжем или чашей (#1566): проверка выше меряет от середины озера и от травы у
		# его края — узкое озеро у края станции и глубокая чаша проходили по её потолку. Пляж
		# срезает землю до уровня воды hi, дно чаши — до LAKE_DEPTH_MAX ниже.
		if _ruin_under(x0 - 4, x1 + 3, hi) or _ruin_under(x0 - 1, x1, hi + LAKE_DEPTH_MAX):
			continue
		# Рядом уже есть вода (лужа или подземный карман) — раскопка пляжа её распечатает,
		# и она потечёт сама по себе. Такое место пропускаем.
		var wet: bool = false
		for x in range(x0 - 8, x1 + 9):
			for y in range(lo - 8, hi + 10):
				if get_tile(x, y) == IDs.T.WATER:
					wet = true
		if wet:
			continue
		var depth: int = r.randi_range(3, LAKE_DEPTH_MAX)
		_carve_lake(x0, w, hi, depth)
		lakes.append([x0, w, hi, depth])
	# Живность нужна и миру без озёр: в своём пруду видно рыбок (WaterLife, «Свой пруд»).
	var life: WaterLife = WaterLife.new()
	add_world_node(life)
	life.populate(int(world_seed) ^ LAKE_SALT)
	water_life = life


func _carve_lake(x0: int, w: int, level: int, depth: int) -> void:
	# Пляжи и сам участок — вровень с уровнем воды; деревья — целиком прочь.
	for x in range(x0 - 4, x0 + w + 4):
		_remove_tree_at(x)
		for y in range(0, level):
			if get_tile(x, y) != IDs.T.AIR and y >= surface[x] - 1:
				set_tile_raw(x, y, IDs.T.AIR)
		surface[x] = level
		set_tile_raw(x, level, IDs.T.SAND)
		set_tile_raw(x, level + 1, IDs.T.SAND)
	# Чаша: глубже к середине; вода от уровня вниз, под ней и по бокам — песок.
	for i in w:
		var x: int = x0 + i
		var t: float = (float(i) + 0.5) / float(w)
		var d: int = maxi(1, int(round(float(depth) * sin(PI * t))))
		for k in d:
			set_tile_raw(x, level + k, IDs.T.WATER)
		for k in 2:
			set_tile_raw(x, level + d + k, IDs.T.SAND)
	for i in range(-1, w + 1):
		var x2: int = x0 + i
		for y in range(level, level + depth + 3):
			if get_tile(x2, y) == IDs.T.WATER:
				continue
			var by_water: bool = get_tile(x2 - 1, y) == IDs.T.WATER or get_tile(x2 + 1, y) == IDs.T.WATER \
					or get_tile(x2, y - 1) == IDs.T.WATER
			if by_water and not DB.tile_solid(get_tile(x2, y)):
				set_tile_raw(x2, y, IDs.T.SAND)


## Снежный мир: верхний ряд воды на поверхности — лёд (под ним вода и живность).
func _freeze_water() -> void:
	for x in W:
		for y in range(maxi(0, SEA_LEVEL - 12), H - 4):
			var t: int = get_tile(x, y)
			if t == IDs.T.WATER:
				if get_tile(x, y - 1) == IDs.T.AIR:
					set_tile_raw(x, y, IDs.T.ICE)
				break
			if DB.tile_solid(t):
				break


# ------------------------------------------------------------ ГОРНОЛЫЖНЫЙ КУРОРТ
## Снежный край (docs/ski.md): готовый курорт котиков — найти, покататься и построить
## рядом свой. Та же схема, что в ролике про курорт, только вместо котлована —
## посадочный склон ◣: на лыжах и доске сядешь мягко, санки и перелёт — больно.
## Место — по рельефу, без ГСЧ (мир не сдвигается): подальше от Мурграда, с другой
## стороны от лагеря, где меньше всего копать и подсыпать. Высота — от пола gy.
##   x0      нижняя станция (опора) и табличка; x0+3 — прокат;
##   x0+1…7  площадка старта (ряд gy−16) на столбе x0+7; у её края — верхняя станция,
##           огонёк x0+4 светит через рычаг x0+2 в опору: рычаг включён — гондола
##           ходит сама (днём огонёк горит от солнца, ночью — на угле);
##   x0+8…17 склон ◣ на опорах x0+12 и x0+16; выкат x0+18…24 (снег) на опоре x0+20;
##           трамплин ◢◢ (x0+24, x0+25) на опоре x0+25; край — x0+26;
##   x0+45…49 посадочный склон ◣ (пять клеток до земли), за ним — ровный снег и табло;
##   x0+58   лифт: опоры внизу и вверху, башня x0+59. Канат над всем курортом.
##   Внизу каждого столба — проход (SKI_POSTS, SKI_ARCH): дорога по земле идёт под курортом.
const SKI_WIDTH: int = 62          # от x0−1 до x0+60
const SKI_TOP: int = 16            # площадка старта — на столько выше пола
## Столбы от пола до верха, x от x0. Раньше стояли до самой земли, и пешком курорт было не пройти:
## стрелка поручения вела сквозь стену, а влезешь по столбу старта — упрёшься головой в площадку.
const SKI_POSTS: Array[int] = [7, 12, 16, 20, 25, 59]
const SKI_ARCH: int = 3            # высота прохода; верх держат стальные стойки (SkiPosts), сквозь них ходят
## Номер переделки в файле мира: меньше — проходы пробиваем при загрузке (refit_ski_arches).
const SKI_ARCHES: int = 1
var ski_posts: SkiPosts = null     # рисунок стоек
var ski_resort: Dictionary = {}    # {"x0", "gy", "rect", "pylons": [A, B, C, D]} — нет курорта: {}


func _place_ski_resort() -> void:
	ski_resort = {}
	var site: Vector2i = _ski_site()
	if site.x < 0:
		return
	var x0: int = site.x
	var gy: int = site.y
	# Площадка: ровный снежный пол gy, над ним до верха постройки — воздух.
	for x in range(x0 - 1, x0 + SKI_WIDTH - 1):
		var old: int = surface[x]
		for y in range(gy - SKI_TOP - 6, gy):
			set_tile_raw(x, y, IDs.T.AIR)
		for y in range(gy, maxi(gy + 4, old + 1)):
			set_tile_raw(x, y, IDs.T.SNOW if y == gy else (IDs.T.DIRT if y <= gy + 3 else IDs.T.STONE))
		surface[x] = gy
	for i in range(tree_spots.size() - 1, -1, -1):
		if tree_spots[i] >= x0 - 3 and tree_spots[i] <= x0 + SKI_WIDTH + 1:
			tree_spots.remove_at(i)
	var top: int = gy - SKI_TOP
	# Стартовая башня и площадка.
	for y in range(top + 1, gy):
		set_tile_raw(x0 + 7, y, IDs.T.STONE)
	for x in range(x0 + 1, x0 + 8):
		set_tile_raw(x, top, IDs.T.STONE)
	# Склон ◣, опоры под ним, выкат и трамплин.
	for k in 10:
		set_tile_raw(x0 + 8 + k, top + k, IDs.T.SNOW_RAMP_L)
	for e in [[12, top + 5], [16, top + 9], [20, gy - 5], [25, gy - 7]]:
		for y in range(int(e[1]), gy):
			set_tile_raw(x0 + int(e[0]), y, IDs.T.STONE)
	for x in range(x0 + 18, x0 + 25):
		set_tile_raw(x, gy - 6, IDs.T.SNOW)
	set_tile_raw(x0 + 24, gy - 7, IDs.T.SNOW_RAMP_R)
	set_tile_raw(x0 + 25, gy - 8, IDs.T.SNOW_RAMP_R)
	# Посадочный склон: горка ◣ и снег под ней до пола.
	for k in 5:
		var lx: int = x0 + 45 + k
		set_tile_raw(lx, gy - 5 + k, IDs.T.SNOW_RAMP_L)
		for y in range(gy - 4 + k, gy):
			set_tile_raw(lx, y, IDs.T.SNOW)
	# Башня лифта (верх — на две клетки ниже станции: там остановки нет, это угол).
	for y in range(top + 2, gy):
		set_tile_raw(x0 + 59, y, IDs.T.STONE)
	# Проходы внизу столбов и стойки в них.
	for x in SKI_POSTS:
		for y in range(gy - SKI_ARCH, gy):
			set_tile_raw(x0 + x, y, IDs.T.AIR)
	ski_posts = SkiPosts.new()
	ski_posts.setup(x0, gy)
	add_world_node(ski_posts)
	# Канатка: перрон — старт (остановка) — над трамплином — лифт — дно.
	var pa: Vector2i = Vector2i(x0, gy - 1)
	var pb: Vector2i = Vector2i(x0, top - 1)
	var pc: Vector2i = Vector2i(x0 + 58, top - 1)
	var pd: Vector2i = Vector2i(x0 + 58, gy - 1)
	for c in [pa, pb, pc, pd]:
		MachineBase.place_machine("Pylon", c)
	if cableway != null:
		cableway.link(pa, pb)
		cableway.link(pb, pc)
		cableway.link(pc, pd)
		cableway.add_cabin(pd)
	MachineBase.place_machine("SkiRental", Vector2i(x0 + 3, gy - 1))
	MachineBase.place_machine("Scoreboard", Vector2i(x0 + 53, gy - 1))
	if MachineBase.place_machine("Lever", Vector2i(x0 + 2, top - 1)):
		(machines[Vector2i(x0 + 2, top - 1)] as Lever).set_on(true)
	if MachineBase.place_machine("Ember", Vector2i(x0 + 4, top - 1)):
		var em: Ember = machines[Vector2i(x0 + 4, top - 1)] as Ember
		em.dir = 2
		em._on_turned()
		em.add_coal(4)
	_ski_sign(x0 - 2, gy, Tr.s("Горнолыжный курорт"),
			Tr.s("Курорт котиков! Прокат — санки, лыжи, доска за рыбок. Гондола наверх — E у опоры. Садись на склон по ходу — мягко"))
	var side: int = signi(x0 - W / 2)
	_ski_sign(W / 2 + side * 22, surface[W / 2 + side * 22], Tr.s("Курорт →") if side > 0 else Tr.s("← Курорт"),
			Tr.s("Горнолыжный курорт — в %d шагах: склон, трамплин и канатка") % absi(x0 - W / 2))
	ski_resort = {"x0": x0, "gy": gy, "rect": Rect2i(x0 - 1, top - 4, SKI_WIDTH, SKI_TOP + 5),
			"pylons": [pa, pb, pc, pd]}


## Загрузка файла, записанного до проходов (SKI_ARCHES): открываем их в мире из файла. Только
## столбы, которые стоят как построены; где игрок перестроил — не трогаем. Сколько клеток изменилось.
func refit_ski_arches() -> int:
	if ski_resort.is_empty():
		return 0
	var changed: int = 0
	for x in SKI_POSTS:
		var px: int = int(ski_resort["x0"]) + x
		var gy: int = int(ski_resort["gy"])
		var whole: bool = true
		for y in range(gy - SKI_ARCH - 1, gy):
			whole = whole and get_tile(px, y) == IDs.T.STONE
		if not whole:
			continue
		for y in range(gy - SKI_ARCH, gy):
			set_tile(px, y, IDs.T.AIR)
			changed += 1
	return changed


## Место курорта: (x0, пол) или (−1, −1). С другой стороны лагеря от Мурграда, не
## ближе 40 клеток к лагерю, мимо озёр и построек; меньше всего земляных работ.
func _ski_site() -> Vector2i:
	var side: int = -1 if village_cell.x > W / 2 else 1
	var best: Vector2i = Vector2i(-1, -1)
	var best_cost: int = 1 << 30
	for pass_i in 2:
		for d in range(40, W / 2 - SKI_WIDTH - 4):
			var x0: int = W / 2 + side * d if side > 0 else W / 2 - d - SKI_WIDTH
			if x0 < 4 or x0 + SKI_WIDTH > W - 4:
				continue
			if not _ski_free(x0 - 3, x0 + SKI_WIDTH + 2):
				continue
			var hs: Array = []
			for x in range(x0 - 1, x0 + SKI_WIDTH - 1):
				hs.append(surface[x])
			hs.sort()
			var gy: int = int(hs[hs.size() / 2])
			if gy > SEA_LEVEL - 2 or gy - SKI_TOP - 8 < 2 or gy + 8 > H - 6:
				continue
			# Станция под площадкой (#1566): её пол срезал бы потолок комнаты.
			if _ruin_under(x0 - 1, x0 + SKI_WIDTH - 2, gy):
				continue
			var cost: int = 0
			for h in hs:
				cost += absi(int(h) - gy)
			cost += d / 8   # при равной работе — ближе к лагерю: найти легче
			if cost < best_cost:
				best_cost = cost
				best = Vector2i(x0, gy)
		if best.x >= 0:
			return best
		side = -side   # с той стороны места нет — по другую, за Мурградом
	return best


func _ski_free(a: int, b: int) -> bool:
	for z in _pack_keepout():
		if a < int(z.y) + 12 and b > int(z.x) - 12:
			return false
	for l in lakes:
		if a < int(l[0]) + int(l[1]) + 6 and b > int(l[0]) - 6:
			return false
	for x in range(maxi(0, a), mini(W, b)):
		for y in range(maxi(0, surface[x] - 8), mini(H, surface[x] + 2)):
			var t: int = get_tile(x, y)
			if t == IDs.T.WATER or t == IDs.T.ICE or t == IDs.T.LAVA:
				return false
	return true


func _ski_sign(x: int, g: int, title: String, notice: String) -> void:
	var cx: int = clampi(x, 2, W - 3)
	if get_tile(cx, g - 1) != IDs.T.AIR:
		return
	var sign: RuinSign = RuinSign.new()
	sign.title = title
	sign.notice = notice
	sign.z_index = 2
	sign.position = cell_to_world(Vector2i(cx, g - 1))
	add_world_node(sign)
	village_signs.append(sign)


# ------------------------------------------------------------ ЛИАНЫ
## Лианы: Vector3i(x, верхняя клетка, длина). Висят с потолков пещер у поверхности и
## из-под крон; лазают по ним W/S. Выкопали опору или застроили твёрдым — лиана короче или
## пропала (liana_len считает по тайлам, отдельного состояния нет — и по сети тоже). Сквозь
## проходные клетки (листва, открытая дверь, вода) лиана висит дальше.
var lianas: Array = []
var _liana_cells: Dictionary = {}
## Лианы, что свисают с кроны растения (номер лианы → Plant): держатся, пока оно живо.
var _liana_anchor: Dictionary = {}
var _liana_layer: Node2D = null
const LIANA_SALT: int = 0x4C69616E
const LIANAS_MAX: int = 140


func _place_lianas() -> void:
	lianas.clear()
	_liana_cells.clear()
	if is_instance_valid(_liana_layer):
		_liana_layer.queue_free()
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = int(world_seed) ^ LIANA_SALT
	for x in range(6, W - 6):
		if lianas.size() >= LIANAS_MAX:
			break
		if absi(x - W / 2) <= 26:
			continue
		if village_cell.x >= 0 and absi(x - village_cell.x) <= VILLAGE_HALF + 2:
			continue
		var y: int = maxi(1, surface[x] - 12)
		var y_end: int = mini(H - 10, surface[x] + 45)
		while y < y_end:
			var above: int = get_tile(x, y - 1)
			var hang: bool = above == IDs.T.LEAVES or (DB.tile_solid(above) and y > surface[x])
			if get_tile(x, y) == IDs.T.AIR and hang and not _liana_cells.has(Vector2i(x - 1, y)):
				var air: int = 0
				while air < 9 and get_tile(x, y + air) == IDs.T.AIR:
					air += 1
				var chance: float = 0.3 if above == IDs.T.LEAVES else 0.06
				if air >= 3 and r.randf() < chance:
					var ln: int = mini(r.randi_range(2, 4) if above == IDs.T.LEAVES else r.randi_range(3, 7), air - 1)
					lianas.append(Vector3i(x, y, ln))
					for k in ln:
						_liana_cells[Vector2i(x, y + k)] = lianas.size() - 1
					y += air
					continue
			y += 1
	# Лианы Мурграда (к небесному островку и дорога в спрятанную деревню) — после диких:
	# порядок диких не меняется. Первая свисает с кроны сакуры на островке, лианы дороги — с
	# крон своих сакур: держатся за растение, не за тайл.
	_liana_anchor.clear()
	var first: int = lianas.size()
	for vi in village_lianas.size():
		var l3: Vector3i = village_lianas[vi]
		lianas.append(l3)
		if vi == 0 and _sky_plant != null:
			_liana_anchor[lianas.size() - 1] = _sky_plant
		elif vi == _burrow_liana and _burrow_plant != null:
			_liana_anchor[lianas.size() - 1] = _burrow_plant
		for k in l3.z:
			_liana_cells[Vector2i(l3.x, l3.y + k)] = lianas.size() - 1
	for pair in _village_way_lianas:
		var tree: int = int(pair[1])
		if tree < _way_plants.size() and is_instance_valid(_way_plants[tree]):
			_liana_anchor[first + int(pair[0])] = _way_plants[tree]
	# Лиана двора — самой последней (номера прежних не меняются): у ствола Большого дерева,
	# от макушки до настила лагеря. В списке она есть всегда, а висит, только пока дерево
	# стоит (liana_len): в мире без дерева и в файле, записанном до двора, её нет.
	var yt: Vector2i = HomeYard.at(beacon_cell, HomeYard.SHAFT_X, HomeYard.LIANA_TOP)
	_yard_liana = lianas.size()
	lianas.append(Vector3i(yt.x, yt.y, HomeYard.LIANA_TOP + 1))
	for k in HomeYard.LIANA_TOP + 1:
		var yc: Vector2i = Vector2i(yt.x, yt.y + k)
		if not _liana_cells.has(yc):
			_liana_cells[yc] = _yard_liana
	var layer: LianaLayer = LianaLayer.new()
	add_world_node(layer)
	_liana_layer = layer


## Сколько клеток лианы i висит сейчас (0 — опору выкопали).
## Лиана-дорога Мурграда держится за своё дерево (_liana_anchor) и висит на всю длину: блок,
## поставленный у неё на пути, её не обрезает — в его клетке лианы просто нет (liana_runs).
## Раньше доска в кроне сакуры у таблички обрезала лиану в нору разведчика целиком, и нора
## становилась ловушкой на четырнадцать клеток (отзыв владельца, декабрь 2026).
func liana_len(i: int) -> int:
	if i < 0 or i >= lianas.size():
		return 0
	if i == _yard_liana and not yard_stands():
		return 0
	var l: Vector3i = lianas[i]
	var anchor = _liana_anchor.get(i)
	if anchor != null:
		if not is_instance_valid(anchor) or not bool(anchor.alive):
			return 0
		return l.z
	else:
		var above: int = get_tile(l.x, l.y - 1)
		if above != IDs.T.LEAVES and above != IDs.T.FOLIAGE and not DB.tile_solid(above):
			return 0
	# Лиана проходит сквозь всё, сквозь что проходит котик: воздух, листву, шляпку и стебель
	# свечника (их и забрать нельзя), открытую дверь, решётку, воду. Кончается на первой твёрдой
	# клетке. Раньше она кончалась на первой не пустой: вниз котик сквозь шляпку проходил, а
	# вверх лианы уже не было (отзыв владельца, декабрь 2026).
	var n: int = 0
	while n < l.z and _liana_open(l.x, l.y + n):
		n += 1
	return n


## Клетка, где лиана есть: проходима для котика.
func _liana_open(x: int, y: int) -> bool:
	var t: int = get_tile(x, y)
	return t == IDs.T.AIR or (t >= 0 and t < _open_tbl.size() and _open_tbl[t] != 0)


## Видимые куски лианы i: (сдвиг от верха, сколько клеток). У дикой — один кусок, у лианы-дороги
## куски между блоками, поставленными у неё на пути.
func liana_runs(i: int) -> Array[Vector2i]:
	var runs: Array[Vector2i] = []
	var n: int = liana_len(i)
	if n <= 0:
		return runs
	if _liana_anchor.get(i) == null:
		runs.append(Vector2i(0, n))
		return runs
	var l: Vector3i = lianas[i]
	var from: int = -1
	for k in n + 1:
		var open: bool = k < n and _liana_open(l.x, l.y + k)
		if open and from < 0:
			from = k
		elif not open and from >= 0:
			runs.append(Vector2i(from, k - from))
			from = -1
	return runs


## В точке p (мировые px) висит лиана — за неё можно держаться.
func liana_at(p: Vector2) -> bool:
	var c: Vector2i = world_to_cell(p)
	var i: int = int(_liana_cells.get(c, -1))
	if i < 0:
		return false
	return c.y - (lianas[i] as Vector3i).y < liana_len(i) and _liana_open(c.x, c.y)


## Самая широкая рамка растения (Plant.HIT) от ствола в сторону, px, с запасом.
const PLANT_HIT_REACH: float = 72.0

## Растение под точкой мира (ЛКМ — срубить); null — нет. Кроны соседей заходят друг
## на друга (и куст под кроной) — берём то, чей ствол ближе к точке по горизонтали.
func plant_at(point: Vector2) -> Plant:
	var best: Plant = null
	var best_d: float = INF
	for p in plants:
		if not is_instance_valid(p):
			continue
		# Дальше PLANT_HIT_REACH по горизонтали рамка растения точку не накрывает: дешёвый
		# отсев до hit_rect. Перебор идёт каждый кадр у каждого героя с зажатой ЛКМ.
		var d: float = absf((p as Plant).global_position.x - point.x)
		if d > PLANT_HIT_REACH or not (p as Plant).alive or not (p as Plant).hit_rect().has_point(point):
			continue
		if d < best_d:
			best_d = d
			best = p
	return best


## Вид растения из семечка ("" — не семечко).
func seed_kind(item_id: int) -> String:
	return String(Plant.SEED_KIND.get(item_id, ""))


## Посадить семечко kind в клетку cell (над землёй): почему нельзя ("" — можно).
## tier > 0 — «слишком близко» считается и по высоте: растение на другом ярусе, дальше tier
## клеток вверх или вниз, не мешает (рамка редактора карты сажает рощу на островке над лесом). По
## умолчанию — как было: ближе трёх клеток по горизонтали нельзя на любой высоте.
func plant_denial(kind: String, cell: Vector2i, tier: int = 0) -> String:
	var why: String = _soil_denial(kind, cell, 3)
	if why != "":
		return why
	for p in plants:
		if not is_instance_valid(p) or not (p as Plant).alive:
			continue
		var pc: Vector2i = world_to_cell((p as Plant).global_position)
		if absi(pc.x - cell.x) < 3 and (tier <= 0 or absi(pc.y - cell.y - 1) < tier):
			return "Слишком близко к другому растению"   # i18n: таблица
	return _fountain_denial(cell)


## Ярусы грядок: растение, чья земля выше или ниже на столько клеток, — на другом ярусе и не мешает.
const SEED_TIER: int = 3


## Посадить семечко лапами или кистью редактора: почему нельзя ("" — можно). Так можно теснее, чем
## сажают рассвет и рамка редактора (plant_denial): «растения нельзя сажать рядом друг с другом» — жалоба ребёнка, декабрь 2026.
##  * колоски и куст (Plant.is_short) — вплотную к любому растению; места над ними — один ряд, и
##    грядку под землёй можно строить в несколько ярусов;
##  * дерево — через клетку от другого дерева: кроны сходятся рощей, а стволы видно по отдельности;
##    над ростком — три пустые клетки, как раньше;
##  * гнездо, коровка и грибница (Plant.is_fixed) шире клетки — от них тоже через клетку.
func seed_denial(kind: String, cell: Vector2i) -> String:
	var short: bool = Plant.is_short(kind)
	var why: String = _soil_denial(kind, cell, 1 if short else 3)
	if why != "":
		return why
	for p in plants:
		if not is_instance_valid(p) or not (p as Plant).alive:
			continue
		var pc: Vector2i = world_to_cell((p as Plant).global_position)
		var dx: int = absi(pc.x - cell.x)
		if dx > 1 or absi(pc.y - cell.y - 1) >= SEED_TIER:
			continue
		if dx == 0:
			return "Тут уже растёт — посади рядом"   # i18n: таблица
		if Plant.is_fixed((p as Plant).kind):
			return "Слишком близко к другому растению"   # i18n: таблица
		if not short and not Plant.is_short((p as Plant).kind):
			return "Дереву тесно: оставь клетку до соседнего дерева"   # i18n: таблица
	return _fountain_denial(cell)


## Почва и место над ростком: cell пустая, под ней — земля вида kind, над ней — room пустых клеток.
func _soil_denial(kind: String, cell: Vector2i, room: int) -> String:
	if not in_bounds(cell.x, cell.y) or get_tile_v(cell) != IDs.T.AIR:
		return "Сажают в пустую клетку над землёй"   # i18n: таблица — причину переводит тот, кто её показывает (сток героя, лента редактора)
	var soil: int = get_tile(cell.x, cell.y + 1)
	var want: String = String(Plant.info(kind).get("soil", "grass"))
	if want == "sand" and soil != IDs.T.SAND:
		return "Пальма растёт только на песке"   # i18n: таблица
	if want == "grass" and soil != IDs.T.GRASS and soil != IDs.T.DIRT and soil != IDs.T.MOSS:
		return "Сажают на траву или землю"   # i18n: таблица
	for c in range(cell.y - room, cell.y):
		if get_tile(cell.x, c) != IDs.T.AIR:
			return "Над ростком нужно место"   # i18n: таблица
	return ""


## Фонтан Мурграда стоит на траве узлом, не тайлами: в чаше дерево не сажаем.
func _fountain_denial(cell: Vector2i) -> String:
	var fn: VillageFountain = fountain()
	if fn != null:
		var at: Vector2 = cell_to_world(cell)
		if absf(at.x - fn.global_position.x) < VillageFountain.W * 0.5 + TILE \
				and absf(at.y - fn.global_position.y) < 3.0 * TILE:
			return "Тут фонтан — посади в стороне"   # i18n: таблица
	return ""


## Посаженное растение (born — Game.game_time): в конец списка, номера не съезжают.
## dna — ДНК посадившего (Dna; 0 — её нет): дерево растёт по ней. by — его ник ("" — сажал
## не котик: рассвет, редактор карты): табличка у растения. И то и другое — только у деревьев
## и куста (Plant.takes_dna): колоски — урожай, их не подписывают.
func add_planted(kind: String, x: int, ground: int, born: float, dna: int = 0, by: String = "") -> Plant:
	_add_plant(kind, x, ground)
	var p: Plant = plants[plants.size() - 1]
	p.born = born
	p.dna = dna if Plant.takes_dna(p.kind) else 0
	p.by = Plant.clean_by(by) if Plant.takes_dna(p.kind) else ""
	return p


## Растения мира для сети и сохранения: [вид, x, y земли, born, растёт] по номерам. У дерева
## с ДНК посадившего (Plant.dna) — шестое поле, она сама; у остальных его нет: список уходит
## клиентам целиком при каждой перемене, и лишнее поле у сотен деревьев — лишний трафик.
## У дерева и куста, которые посадил котик (Plant.by), — седьмое поле, его ник; шестое при
## этом есть всегда (ДНК или 0). Срубленному подпись ни к чему — в его записи ника нет.
## У коровки, которую сдвинула волна, шестое поле — словарь с клеткой приземления.
func plant_specs() -> Array:
	var out: Array = []
	for p in plants:
		if not is_instance_valid(p):
			out.append(["", 0, 0, -1.0, false])
			continue
		# Клетка генератора остаётся ключом при переезде коровки.
		var c: Vector2i = world_to_cell((p as Plant).home_pos)
		var row: Array = [(p as Plant).kind, c.x, c.y, (p as Plant).born, (p as Plant).alive]
		var by: String = (p as Plant).by if (p as Plant).alive else ""
		if (p as Plant).dna != 0 or by != "":
			row.append((p as Plant).dna)
		if by != "":
			row.append(by)
		if (p as Plant).kind == "cow" and (p as Plant).cow_blast_landing.x >= 0:
			var cell: Vector2i = (p as Plant).cow_blast_landing
			row.append({"hop": [cell.x, cell.y]})
		out.append(row)
	return out


## Применить список растений (клиент — с хоста, загрузка — из сохранения): новые —
## дописать, срубленные — убрать, посаженные — время посадки.
##
## Растение из списка узнаём по виду и клетке, а не только по номеру: список растений мира от
## версии к версии растёт (сакуры дороги в Мурград, декабрь 2026), и в старом файле под их
## номерами записаны деревья, посаженные игроком. По одному номеру посаженное дерево пропало
## бы, а сакура дороги стала бы ростком. Запись о растении, которого генератор тут больше не
## ставит, пропускаем; посаженное игроком (born ≥ 0) — дописываем в конец.
func apply_plant_specs(specs: Array, animate_cows: bool = false) -> void:
	var at_cell: Dictionary = {}
	for i in plants.size():
		if is_instance_valid(plants[i]):
			var key: Vector2i = world_to_cell((plants[i] as Plant).home_pos)
			if not at_cell.has(key):
				at_cell[key] = []
			(at_cell[key] as Array).append(i)
	var taken: Dictionary = {}
	for i in specs.size():
		var s = specs[i]
		if not (s is Array) or (s as Array).size() < 5:
			continue
		var kind: String = String(s[0])
		var cell: Vector2i = Vector2i(int(s[1]), int(s[2]))
		var found: int = -1
		if i < plants.size() and not taken.has(i) and _plant_is(plants[i], kind, cell):
			found = i
		else:
			for j in at_cell.get(cell, []):
				if not taken.has(j) and _plant_is(plants[int(j)], kind, cell):
					found = int(j)
					break
		var born: float = spec_born(float(s[3]))
		if found < 0:
			# Не из генератора: росток игрока (born ≥ 0) или дерево, посаженное взрослым
			# (Plant.BORN_GROWN). Запись −1 — дерево генератора, которого тут больше нет.
			var planted: bool = born >= 0.0 or is_equal_approx(born, Plant.BORN_GROWN)
			if not planted or not Plant.KINDS.has(kind):
				continue
			_add_plant(kind, cell.x, cell.y)
			found = plants.size() - 1
		taken[found] = true
		var p = plants[found]
		if not is_instance_valid(p):
			continue
		(p as Plant).born = born
		(p as Plant).alive = bool(s[4])
		if kind == "cow":
			var hop: Variant = (s[5] as Dictionary).get("hop") if (s as Array).size() > 5 and s[5] is Dictionary else null
			if hop is Array and (hop as Array).size() == 2 and _is_spec_coordinate(hop[0]) and _is_spec_coordinate(hop[1]):
				(p as Plant).set_cow_landing(Vector2i(int(hop[0]), int(hop[1])), animate_cows)
			elif not animate_cows:
				(p as Plant).reset_cow_landing()
		# ДНК посадившего — шестым полем; чужую запись (не ДНК) не принимаем.
		(p as Plant).dna = Dna.clean(int(s[5])) if (s as Array).size() > 5 and Plant.takes_dna(kind) else 0
		# Ник посадившего — седьмым; что не ник, то пусто. Список приходит при каждой перемене в
		# мире, а ник проверяет фильтр слов — прежний ник заново не проверяем.
		var by = s[6] if (s as Array).size() > 6 and Plant.takes_dna(kind) else ""
		if not (by is String) or String(by) != (p as Plant).by:
			(p as Plant).by = Plant.clean_by(by)
	# Каучуковое дерево, которого в списке нет, появилось в генераторе позже файла (мир
	# старше резины): оно встаёт, только если его место герой не застроил и не срыл. То же —
	# колоски и гнёзда пыхтунов (Plant.LATE_KINDS): им хватает двух свободных клеток.
	for i in plants.size():
		var q = plants[i]
		if taken.has(i) or not is_instance_valid(q) or (q as Plant).born >= 0.0 \
				or not (Plant.LATE_KINDS.has((q as Plant).kind) or (q as Plant).late):
			continue
		var at: Vector2i = world_to_cell((q as Plant).home_pos)
		var room: bool = _plant_room(at) if (q as Plant).kind == "rubber" or (q as Plant).late else _small_plant_room(at)
		# Яблоня двора у Большого дерева (ADR-012, этап Д3а) — только при дворе: в файле,
		# записанном до него, клеток дерева нет.
		if q == yard_apple and not yard_stands():
			room = false
		if not room:
			(q as Plant).alive = false


## Время посадки из записи о растении: ноль и больше — посажено тогда-то, −1 — дерево
## генератора, Plant.BORN_GROWN — посажено взрослым. Другого минуса быть не должно, но он есть
## в файлах версий 0.68.0–0.69.0: «пока тебя не было» сдвигало время посадки назад на время
## отдыха, и у дерева, посаженного в первые минуты игры, оно уходило ниже нуля. Такая запись —
## посаженное дерево, которое давно выросло: читаем её как «посажено взрослым», иначе дерево
## игрока пропало бы при загрузке.
static func spec_born(born: float) -> float:
	if born >= 0.0 or is_equal_approx(born, -1.0) or is_equal_approx(born, Plant.BORN_GROWN):
		return born
	return Plant.BORN_GROWN


## JSON сохранения читает числа как float; ничего кроме чисел не принимаем.
static func _is_spec_coordinate(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value))


func _plant_is(p, kind: String, cell: Vector2i) -> bool:
	return is_instance_valid(p) and (p as Plant).kind == kind and world_to_cell((p as Plant).home_pos) == cell


## Что вырастет в этом краю: где есть своё дерево, сакур, яблонь и пальм не бывает — вместо них ёлочки,
## гигантские грибы или пальмы (у деревни, в садиках и из семечка в лапе тоже).
func native_kind(kind: String) -> String:
	var own: String = Biomes.tree_swap(biome)
	if own != "" and kind in ["sakura", "apple", "palm"] and not WorldPack.plant_kinds().has(kind):
		return own
	return kind


func _add_plant(kind: String, x: int, ground: int) -> Plant:
	kind = native_kind(kind)
	var base: Vector2 = Vector2(float(x * TILE) + TILE * 0.5, float(ground * TILE))
	var p: Plant = Plant.create(kind, plants.size(), base)
	add_world_node(p)
	plants.append(p)
	return p


## Растение, до которого E достаёт из точки pos (null — нет). Срубленные — мимо.
func plant_near(pos: Vector2, reach: float) -> Plant:
	var best: Plant = null
	var best_d: float = reach
	for p in plants:
		if not is_instance_valid(p) or not (p as Plant).alive:
			continue
		var d: float = (p as Plant).reach_point().distance_to(pos)
		if d < best_d:
			best_d = d
			best = p
	return best
