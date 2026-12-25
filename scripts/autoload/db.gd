extends Node
## База данных тайлов, предметов, рецептов + процедурная генерация всей графики.
## Внешних ассетов нет: все текстуры рисуются кодом при запуске.
##
## Названия предметов и блоков в таблицах — русские, это ключи: item_name() и tile_name()
## отдают их как есть. Игроку название переводит тот, кто его показывает:
## Tr.s(DB.item_name(id)) (ADR-013). В каталог перевода названия идут сами — по пометке ниже.
# i18n: таблицы _item:0 _add_item_def:1

const TILE_SIZE: int = 16
const ATLAS_COLS: int = 32  # ADR-003 V1: ~1080 клеток вариантов (биом × фактура × маска)

## Дерево: брёвна сакур, яблонь и ёлочек (кора PixelFlora «green») — блок, иконка, дверь.
const WOOD: Color = Color("#A86E44")
const WOOD_D: Color = Color("#7A4A2C")
const WOOD_HI: Color = Color("#C89260")
const WOOD_OUT: Color = Color("#4A2C1E")

var item_defs: Dictionary = {}
var tile_defs: Dictionary = {}
var relay_req: Dictionary = {}
var recipes: Array = []
var item_textures: Dictionary = {}
var atlas_texture: ImageTexture
var glow_texture: ImageTexture
var atlas_of_tile: Dictionary = {}


func _ready() -> void:
	var t0: int = Time.get_ticks_usec()
	_build_tile_defs()
	_build_item_defs()
	_build_recipes()
	_build_atlas()
	_build_glow()
	print("[DB] тайлов=%d предметов=%d рецептов=%d за %.1f мс" % [
			tile_defs.size(), item_defs.size(), recipes.size(),
			float(Time.get_ticks_usec() - t0) / 1000.0])


# ---------------------------------------------------------------- ТАЙЛЫ

## Поля тайла: solid — стена для тел; hard — секунды копки игроком; drop — предмет;
## light — сила свечения; dig — роет ли его копатель (ADR-001 § 4.4): природная
## порода не твёрже Balance.BURROWER_DIG_MAX_HARD — да, всё построенное — нет.
func _build_tile_defs() -> void:
	# i18n: таблица
	tile_defs = {
		IDs.T.AIR: {"solid": false, "hard": 0.0, "drop": 0, "light": 0.0, "name": "Воздух"},
		IDs.T.STONE: {"solid": true, "hard": 1.4, "drop": IDs.I.STONE, "light": 0.0, "name": "Камень", "dig": true},
		# Земля и трава дают глину (её и ставят); хлам — только из жил хлама и руин.
		IDs.T.DIRT: {"solid": true, "hard": 0.5, "drop": IDs.I.CLAY, "light": 0.0, "name": "Глина", "dig": true},
		IDs.T.GRASS: {"solid": true, "hard": 0.6, "drop": IDs.I.CLAY, "light": 0.0, "name": "Лишайник", "dig": true},
		IDs.T.SAND: {"solid": true, "hard": 0.4, "drop": IDs.I.SAND, "light": 0.0, "name": "Песок", "dig": true},
		IDs.T.SANDSTONE: {"solid": true, "hard": 1.2, "drop": IDs.I.STONE, "light": 0.0, "name": "Песчаник", "dig": true},
		IDs.T.LOG: {"solid": true, "hard": 1.0, "drop": IDs.I.LOG, "light": 0.0, "name": "Брёвна", "dig": true},
		# Ствол дерева: выглядит как бревно, но сквозь него можно пройти —
		# лес не должен запирать игрока в клетке между стволами.
		# Отображаемые имена — под мир Мурры (ADR-003, решение #102; котики — docs/cats.md); id прежние.
		IDs.T.TREE: {"solid": false, "hard": 1.0, "drop": IDs.I.LOG, "light": 0.0, "name": "Стебель свечника"},
		IDs.T.LEAVES: {"solid": false, "hard": 0.2, "drop": 0, "light": 0.0, "name": "Шляпка свечника"},
		IDs.T.COPPER_ORE: {"solid": true, "hard": 2.0, "drop": IDs.I.COPPER_ORE, "light": 0.0, "name": "Медная руда"},
		IDs.T.IRON_ORE: {"solid": true, "hard": 2.6, "drop": IDs.I.IRON_ORE, "light": 0.0, "name": "Железная руда"},
		IDs.T.CRYSTAL_ORE: {"solid": true, "hard": 3.4, "drop": IDs.I.CRYSTAL, "light": 0.15, "name": "Кристалл глитча"},
		IDs.T.COAL_ORE: {"solid": true, "hard": 1.8, "drop": IDs.I.COAL, "light": 0.0, "name": "Уголь"},
		IDs.T.SCRAP_ORE: {"solid": true, "hard": 1.0, "drop": IDs.I.SCRAP, "light": 0.0, "name": "Хлам", "dig": true},
		IDs.T.WATER: {"solid": false, "hard": 999.0, "drop": 0, "light": 0.0, "name": "Вода"},
		IDs.T.LAVA: {"solid": false, "hard": 999.0, "drop": 0, "light": 0.4, "name": "Лава"},
		IDs.T.BEDROCK: {"solid": true, "hard": 999.0, "drop": 0, "light": 0.0, "name": "Коренная порода"},
		# Пол и стены старых мастерских Первой семёрки (лагерь, руины): из них ничего не
		# выпадает — имена свои, чтобы не путать со «Стальной стеной» и «Панелью», которые
		# ставит игрок.
		IDs.T.STEEL: {"solid": true, "hard": 3.0, "drop": 0, "light": 0.0, "name": "Плита мастерской"},
		IDs.T.PANEL: {"solid": true, "hard": 3.0, "drop": 0, "light": 0.0, "name": "Стена мастерской"},
		IDs.T.TERMINAL: {"solid": true, "hard": 3.0, "drop": 0, "light": 0.25, "name": "Терминал"},
		IDs.T.GLASS: {"solid": true, "hard": 0.8, "drop": IDs.I.GLASS, "light": 0.0, "name": "Стекло"},
		IDs.T.COPPER_BLOCK: {"solid": true, "hard": 2.4, "drop": IDs.I.COPPER_BLOCK, "light": 0.0, "name": "Медный блок"},
		IDs.T.IRON_BLOCK: {"solid": true, "hard": 2.8, "drop": IDs.I.IRON_BLOCK, "light": 0.0, "name": "Железный блок"},
		IDs.T.CRYSTAL_BLOCK: {"solid": true, "hard": 2.6, "drop": IDs.I.CRYSTAL_BLOCK, "light": 0.2, "name": "Кристальный блок"},
		# Фонарь (бывший светокристалл, id тот же — старые сохранения светят фонарями):
		# ставится в любую свободную клетку, забирается копкой; твёрдый, как фонарь в
		# Майнкрафте, — на нём можно стоять, луч он задерживает (главы «Свет» на этом стоят).
		IDs.T.LIGHT_CRYSTAL: {"solid": true, "hard": 0.6, "drop": IDs.I.LAMP, "light": 1.0, "name": "Фонарь"},
		IDs.T.MOSS: {"solid": true, "hard": 0.6, "drop": IDs.I.CLAY, "light": 0.0, "name": "Лишайниковая кочка", "dig": true},
		IDs.T.RELAY_CORE: {"solid": true, "hard": 999.0, "drop": 0, "light": 0.5, "name": "Радужное ядро"},
		# --- ADR-001 § 4.4: оборона базы. Поведение шлюза и решётки — #31, здесь только данные.
		IDs.T.STEEL_WALL: {"solid": true, "hard": Balance.STEEL_WALL_HARD, "drop": IDs.I.STEEL_WALL, "light": 0.0, "name": "Стальная стена"},
		IDs.T.AIRLOCK: {"solid": true, "hard": 3.0, "drop": IDs.I.AIRLOCK, "light": 0.0, "name": "Шлюз"},
		IDs.T.AIRLOCK_OPEN: {"solid": false, "hard": 3.0, "drop": IDs.I.AIRLOCK, "light": 0.0, "name": "Шлюз (открыт)"},
		IDs.T.VENT_GRATE: {"solid": false, "hard": 1.0, "drop": IDs.I.VENT_GRATE, "light": 0.0, "name": "Решётка вентиляции"},
		# Каркас пристройки (#312). Руинная T.PANEL drop не получает: руины не сыплют панели.
		IDs.T.ROOM_PANEL: {"solid": true, "hard": 3.0, "drop": IDs.I.PANEL, "light": 0.0, "name": "Панель"},
		IDs.T.DOOR: {"solid": true, "hard": 2.0, "drop": IDs.I.DOOR, "light": 0.0, "name": "Дверь"},
		IDs.T.DOOR_OPEN: {"solid": false, "hard": 2.0, "drop": IDs.I.DOOR, "light": 0.0, "name": "Дверь (открыта)"},
		# Биом «Снег» (котолёт): лёд на озёрах и море; по нему скользят.
		IDs.T.ICE: {"solid": true, "hard": 0.8, "drop": IDs.I.ICE, "light": 0.0, "name": "Лёд", "dig": true},
		# Биом «Грибной лес»: шляпка гигантского гриба — прыгучий блок.
		IDs.T.MUSH_CAP: {"solid": true, "hard": 0.6, "drop": IDs.I.MUSH_CAP, "light": 0.0, "name": "Шляпка гриба", "dig": true,
				"bouncy": true},
		# Логика на лучах (docs/logic.md): дверь открывает луч, а не E. Крепче деревянной —
		# кодовый замок не прокопать за пару секунд.
		IDs.T.LIGHT_DOOR: {"solid": true, "hard": 3.0, "drop": IDs.I.LIGHT_DOOR, "light": 0.0, "name": "Дверь на луче"},
		IDs.T.LIGHT_DOOR_OPEN: {"solid": false, "hard": 3.0, "drop": IDs.I.LIGHT_DOOR, "light": 0.0,
				"name": "Дверь на луче (открыта)"},
		# Горнолыжный курорт (docs/ski.md): снег ставится блоком, шейпер лепит из него
		# горки и полублок. Для луча, воды и мобов это целая клетка; герой ходит по самой
		# поверхности горки (World.move_hero, поле slope). Червь их не роет: склон строили долго.
		IDs.T.SNOW: {"solid": true, "hard": 0.35, "drop": IDs.I.SNOW, "light": 0.0, "name": "Снежный блок"},
		IDs.T.SNOW_RAMP_R: {"solid": true, "hard": 0.35, "drop": IDs.I.SNOW, "light": 0.0, "name": "Снежная горка",
				"slope": SLOPE_R},
		IDs.T.SNOW_RAMP_L: {"solid": true, "hard": 0.35, "drop": IDs.I.SNOW, "light": 0.0, "name": "Снежная горка",
				"slope": SLOPE_L},
		IDs.T.SNOW_HALF: {"solid": true, "hard": 0.3, "drop": IDs.I.SNOW, "light": 0.0, "name": "Снежный полублок",
				"slope": SLOPE_HALF},
		# Резина (docs/rubber.md): пружинит сильнее шляпки гриба и смягчает падение — тем лучше,
		# чем толще слой (Balance.RUBBER_*); стена из неё отбрасывает, потолок отбивает вниз.
		IDs.T.RUBBER: {"solid": true, "hard": 0.9, "drop": IDs.I.RUBBER, "light": 0.0, "name": "Резиновый блок",
				"bouncy": true, "rubber": true},
		# Серная жила: жёлтые кристаллы в глубине, у лавы. С соком каучука — резина.
		IDs.T.SULFUR_ORE: {"solid": true, "hard": 2.2, "drop": IDs.I.SULFUR, "light": 0.0, "name": "Серная жила"},
		# Двор у Большого дерева (ADR-012, docs/home-yard.md): из этих блоков генератор собирает
		# дерево с домиком у лагеря. Каждый отдаёт сам себя: разобрал — поставил заново. Копатель
		# их не роет: дом котика — не порода.
		IDs.T.BARK: {"solid": true, "hard": 2.4, "drop": IDs.I.BARK, "light": 0.0, "name": "Кора"},   # i18n: таблица
		IDs.T.FOLIAGE: {"solid": false, "hard": 0.3, "drop": IDs.I.FOLIAGE, "light": 0.0, "name": "Листва"},   # i18n: таблица
		IDs.T.PLANKS: {"solid": true, "hard": 1.0, "drop": IDs.I.PLANKS, "light": 0.0, "name": "Доски"},   # i18n: таблица
		IDs.T.ROOF: {"solid": true, "hard": 1.2, "drop": IDs.I.ROOF, "light": 0.0, "name": "Черепица"},   # i18n: таблица
		IDs.T.GARLAND: {"solid": false, "hard": 0.4, "drop": IDs.I.GARLAND, "light": 0.9, "name": "Гирлянда"},   # i18n: таблица
		# Гель (ADR-009 § 21): сосед сеет его в пустотах своей шахты — в клетках, которые выкопал
		# сам, — и через срок в геле прорастает прежняя порода. Мягкий, чуть светится; с него
		# ничего не падает, и игроку его не поставить: копать его незачем.
		IDs.T.GEL: {"solid": true, "hard": 0.4, "drop": 0, "light": 0.3, "name": "Гель"},   # i18n: таблица
		# Костяной край (#1263, docs/bones.md): кости древних зверей в песчанике и камне — в обрывах
		# столовых гор и в пещерах. Копается, как камень; падает кость.
		IDs.T.FOSSIL: {"solid": true, "hard": 1.8, "drop": IDs.I.BONE, "light": 0.0, "name": "Окаменелая кость"},   # i18n: таблица
		# Адский край (#1286, docs/rocket.md): застывшая лава — корка у лавовых морей и озёр. Чёрное
		# стекло крепче стали: копать долго, а Большой червь и тень-копатель его не берут (нет «dig»).
		IDs.T.OBSIDIAN: {"solid": true, "hard": Balance.OBSIDIAN_HARD, "drop": IDs.I.OBSIDIAN, "light": 0.0, "name": "Обсидиан"},   # i18n: таблица
		# Взрывы (ADR-035, #1527): нижний край следа атомной бомбы оплавляется в зелёное стекло. Светится само,
		# копается и ставится блоком; генератор его не кладёт и червь не роет — это след и трофей.
		IDs.T.ATOM_GLASS: {"solid": true, "hard": Balance.ATOM_GLASS_HARD, "drop": IDs.I.ATOM_GLASS,
				"light": Balance.ATOM_GLASS_LIGHT, "name": "Атомное стекло"},   # i18n: таблица
	}
	tile_defs[IDs.T.ICE]["slippery"] = true
	custom_style.clear()
	for k in CUSTOM_SLOTS:
		tile_defs[IDs.T.CUSTOM_0 + k] = _custom_tile_default(k)
		custom_style.append(_custom_style_default())


# ---------------------------------------------------------------- СВОИ БЛОКИ (мир сервера)
# docs/world-packs.md: восемь слотов своих блоков. Без файла мира они скрыты (как снятые
# предметы фабрики); файл мира даёт имя, цвета, узор и свойства — атлас перерисовывается.

const CUSTOM_SLOTS: int = 8
## Узоры своих блоков (рисует _paint_custom).
const CUSTOM_PATTERNS: Array = ["plain", "bricks", "stone", "planks", "crystal", "metal", "glow",
		"dots", "stripes", "tiles"]
## Вид слотов: {colors: [основа, тень, блик], pattern}.
var custom_style: Array = []


## Имя-заглушка «Свой блок N» игроку не показывают: блок скрыт, пока файл мира не даст ему
## своё имя, — поэтому в перевод оно не идёт.
func _custom_tile_default(k: int) -> Dictionary:
	return {"solid": true, "hard": 1.0, "drop": IDs.I.CUSTOM_0 + k, "light": 0.0,
			"name": "Свой блок %d" % (k + 1), "dig": false, "custom": k}   # i18n: нет


func _custom_style_default() -> Dictionary:
	return {"colors": [Color("#9A92A6"), Color("#6E667A"), Color("#C2BACE")], "pattern": "plain"}


## Отрисовать и включить свои блоки мира. blocks — нормализованные записи WorldPack
## (слот = порядок), recipes — [{out, amount, in}] по id. Атлас обновляется на месте:
## тайлсет мира держит ту же текстуру.
func apply_world_pack(blocks: Array, extra_recipes: Array) -> void:
	_reset_customs()
	for k in mini(blocks.size(), CUSTOM_SLOTS):
		var b: Dictionary = blocks[k]
		var tid: int = IDs.T.CUSTOM_0 + k
		var iid: int = IDs.I.CUSTOM_0 + k
		tile_defs[tid] = {"solid": bool(b["solid"]), "hard": float(b["hard"]), "drop": iid,
				"light": float(b["light"]), "name": String(b["name"]), "dig": false, "custom": k,
				"bouncy": bool(b["bouncy"]), "slippery": bool(b["slippery"])}
		custom_style[k] = {"colors": b["colors"], "pattern": String(b["pattern"])}
		item_defs[iid]["name"] = String(b["name"])
		item_defs[iid]["color"] = b["colors"][0]
		item_defs[iid]["legacy"] = false
	for r in extra_recipes:
		recipes.append({"out": int(r["out"]), "amount": int(r["amount"]), "in": r["in"], "station": "hand",
				"time": 0.0, "name": "", "reveal": "", "pack": true})
	_refresh_custom_art()


## Вернуть свои блоки и рецепты к виду без файла мира.
func reset_world_pack() -> void:
	_reset_customs()
	_refresh_custom_art()


func _reset_customs() -> void:
	custom_style.clear()
	for k in CUSTOM_SLOTS:
		custom_style.append(_custom_style_default())
		tile_defs[IDs.T.CUSTOM_0 + k] = _custom_tile_default(k)
		if item_defs.has(IDs.I.CUSTOM_0 + k):
			item_defs[IDs.I.CUSTOM_0 + k]["name"] = "Свой блок %d" % (k + 1)   # i18n: нет
			item_defs[IDs.I.CUSTOM_0 + k]["legacy"] = true
	recipes = recipes.filter(func(r: Dictionary) -> bool: return not bool(r.get("pack", false)))


func _refresh_custom_art() -> void:
	for k in CUSTOM_SLOTS:
		item_textures.erase(IDs.I.CUSTOM_0 + k)
	if atlas_texture != null:
		_build_atlas()


## Прыгучий блок (шляпка гриба, резина, свои блоки): упал — подбросило.
func tile_bouncy(id: int) -> bool:
	return bool(tile_def(id).get("bouncy", false))


## Резина: прыгучий блок со своими правилами (Balance.RUBBER_*) — слои, стена, потолок.
func tile_rubber(id: int) -> bool:
	return bool(tile_def(id).get("rubber", false))


## Скользкий блок (лёд, свои блоки): разгон и торможение медленнее.
func tile_slippery(id: int) -> bool:
	return bool(tile_def(id).get("slippery", false))


func tile_def(id: int) -> Dictionary:
	return tile_defs.get(id, tile_defs[IDs.T.AIR])


func tile_solid(id: int) -> bool:
	return bool(tile_def(id).get("solid", false))


func tile_hard(id: int) -> float:
	return float(tile_def(id).get("hard", 1.0))


func tile_drop(id: int) -> int:
	# Снежный мир: снег и сугробы сверху дают снег — из него строят горки (docs/ski.md).
	if (id == IDs.T.GRASS or id == IDs.T.MOSS) and World.biome == "snow":
		return IDs.I.SNOW
	return int(tile_def(id).get("drop", 0))


## Форма снежного тайла для героя (docs/ski.md): 0 — обычная клетка, SLOPE_R — горка ◢
## (поверхность поднимается вправо), SLOPE_L — горка ◣, SLOPE_HALF — полублок.
const SLOPE_R: int = 1
const SLOPE_L: int = 2
const SLOPE_HALF: int = 3


func tile_slope(id: int) -> int:
	return int(tile_def(id).get("slope", 0))


## Высота поверхности снежной формы над низом клетки, px, в точке lx ∈ [0, TILE_SIZE].
static func slope_height(kind: int, lx: float) -> float:
	match kind:
		SLOPE_R:
			return clampf(lx, 0.0, float(TILE_SIZE))
		SLOPE_L:
			return clampf(float(TILE_SIZE) - lx, 0.0, float(TILE_SIZE))
		SLOPE_HALF:
			return float(TILE_SIZE) * 0.5
	return float(TILE_SIZE)


## Шейпер: следующая форма снега. Снег и сугробы снежного мира — как снежный блок.
## -1 — это не снег, шейпер его не берёт.
func shape_next(id: int) -> int:
	match id:
		IDs.T.SNOW:
			return IDs.T.SNOW_RAMP_R
		IDs.T.SNOW_RAMP_R:
			return IDs.T.SNOW_RAMP_L
		IDs.T.SNOW_RAMP_L:
			return IDs.T.SNOW_HALF
		IDs.T.SNOW_HALF:
			return IDs.T.SNOW
		IDs.T.GRASS, IDs.T.MOSS:
			if World.biome == "snow":
				return IDs.T.SNOW_RAMP_R
	return -1


## Снежная поверхность — по ней едут санки, лыжи и сноуборд: снежные блоки и горки,
## лёд, а в снежном мире — снег и сугробы.
func tile_snowy(id: int) -> bool:
	match id:
		IDs.T.SNOW, IDs.T.SNOW_RAMP_R, IDs.T.SNOW_RAMP_L, IDs.T.SNOW_HALF, IDs.T.ICE:
			return true
		IDs.T.GRASS, IDs.T.MOSS:
			return World.biome == "snow"
	return false


func tile_light(id: int) -> float:
	return float(tile_def(id).get("light", 0.0))


func tile_name(id: int) -> String:
	var by_biome: Dictionary = BIOME_TILE_NAMES.get(id, {})
	if by_biome.has(World.biome):
		return String(by_biome[World.biome])
	return String(tile_def(id).get("name", "?"))


## Имя природного тайла в мире биома (котолёт): поверхность одна, а выглядит по-разному.
# i18n: таблица
const BIOME_TILE_NAMES: Dictionary = {
	IDs.T.GRASS: {"snow": "Снег", "mushroom": "Мицелий"},
	IDs.T.DIRT: {"snow": "Мёрзлая глина"},
	IDs.T.MOSS: {"snow": "Сугроб", "mushroom": "Кочка мицелия"},
}


## Роет ли копатель этот тайл (ADR-001 § 4.4). Флаг "dig" задаётся явно в tile_defs:
## природная порода — да, построенное (блоки, сталь, стена) — нет.
func tile_diggable(id: int) -> bool:
	return bool(tile_def(id).get("dig", false))


## Базовый цвет тайла — используется для частиц при добыче. Палитра ADR-003 (PAL).
func tile_color(id: int) -> Color:
	match id:
		IDs.T.STONE:
			return PAL["s_base"].lerp(PAL["s_dark"], 0.38)
		IDs.T.DIRT:
			return PAL["s_hi"]
		IDs.T.GRASS, IDs.T.MOSS:
			return PAL["s_top"]
		IDs.T.SAND:
			return PAL["sand"]
		IDs.T.SANDSTONE:
			return PAL["sand_d"]
		IDs.T.LOG:
			return WOOD
		IDs.T.TREE:
			return PAL["fl3"]
		IDs.T.LEAVES:
			return PAL["fl1"]
		IDs.T.COPPER_ORE, IDs.T.COPPER_BLOCK:
			return PAL["copper"]
		IDs.T.IRON_ORE, IDs.T.IRON_BLOCK:
			return PAL["iron"]
		IDs.T.CRYSTAL_ORE, IDs.T.CRYSTAL_BLOCK:
			return PAL["crystal"]
		IDs.T.COAL_ORE:
			return PAL["coal"]
		IDs.T.SCRAP_ORE:
			return PAL["scrap"]
		IDs.T.WATER:
			return PAL["water"]
		IDs.T.LAVA:
			return PAL["lava"]
		IDs.T.BEDROCK:
			return PAL["bed"]
		IDs.T.STEEL:
			return PAL["metal"]
		IDs.T.PANEL, IDs.T.TERMINAL, IDs.T.VENT_GRATE:
			return PAL["metal_d"]
		IDs.T.GLASS:
			return PAL["water_hi"]
		IDs.T.LIGHT_CRYSTAL:
			return LANTERN_COLS["y"]
		IDs.T.RELAY_CORE:
			return PAL["bio"]
		IDs.T.STEEL_WALL:
			return PAL["frame"]
		IDs.T.AIRLOCK, IDs.T.AIRLOCK_OPEN:
			return PAL["hazard"]
		IDs.T.ROOM_PANEL:
			return PAL["metal"]
		IDs.T.DOOR, IDs.T.DOOR_OPEN:
			return PAL["hazard"]
		IDs.T.LIGHT_DOOR, IDs.T.LIGHT_DOOR_OPEN:
			return PAL["bio"]
		IDs.T.ICE:
			return PAL["ice"]
		IDs.T.SNOW, IDs.T.SNOW_RAMP_R, IDs.T.SNOW_RAMP_L, IDs.T.SNOW_HALF:
			return PAL["snow"]
		IDs.T.MUSH_CAP:
			return PAL["cap"]
		IDs.T.RUBBER:
			return PAL["rubber_hi"]
		IDs.T.SULFUR_ORE:
			return PAL["sulfur"]
		IDs.T.FOSSIL:
			return PAL["bone"]
		IDs.T.OBSIDIAN:
			return PAL["obs_facet"]
		IDs.T.ATOM_GLASS:
			return PAL["atom"]
		IDs.T.BARK:
			return YARD_BARK[0]
		IDs.T.FOLIAGE:
			return YARD_LEAF[0]
		IDs.T.PLANKS:
			return YARD_PLANK[0]
		IDs.T.ROOF:
			return YARD_ROOF[0]
		IDs.T.GARLAND:
			return YARD_GLOW[0]
		IDs.T.GEL:
			return GEL_COLS[0]
		IDs.T.CUSTOM_0, IDs.T.CUSTOM_1, IDs.T.CUSTOM_2, IDs.T.CUSTOM_3, IDs.T.CUSTOM_4, \
				IDs.T.CUSTOM_5, IDs.T.CUSTOM_6, IDs.T.CUSTOM_7:
			return custom_style[id - IDs.T.CUSTOM_0]["colors"][0]
		_:
			return PAL["metal_d"]


func is_liquid(id: int) -> bool:
	return id == IDs.T.WATER or id == IDs.T.LAVA


# ---------------------------------------------------------------- ПРЕДМЕТЫ

func _item(p_name: String, p_color: Color, p_shape: String, p_stack: int = 99,
		p_place: String = "", p_fuel: int = 0, p_legacy: bool = false) -> void:
	# Заглушка NONE уже лежит под ключом 0, поэтому первый предмет = 1.
	var id: int = item_defs.size()
	item_defs[id] = {
		"id": id,
		"name": p_name,
		"color": p_color,
		"shape": p_shape,
		"stack": p_stack,
		"place": p_place,
		"fuel": p_fuel,
		"legacy": p_legacy,
	}


func _build_item_defs() -> void:
	# Порядок _item() задаёт id по порядку: 1 == NONE-заглушка.
	item_defs[IDs.I.NONE] = {"id": 0, "name": "—", "color": Color(0, 0, 0, 0), "shape": "none", "stack": 1, "place": "", "fuel": 0}

	# Цвета сырья — палитра ADR-003 (PAL) и рисунки детей: железо кремовое, кристалл бирюзовый.
	_item("Медная руда", PAL["copper"], "nug_copper")
	_item("Железная руда", PAL["iron"], "nug_iron")
	_item("Кристалл глитча", PAL["crystal"], "crystal_claw")
	_item("Уголь", PAL["coal"].lightened(0.06), "nug_coal")
	_item("Хлам", PAL["scrap"], "scrap")
	_item("Песок", PAL["sand"], "pile")
	_item("Бревно", WOOD, "log")
	_item("Камень", Color(0.42, 0.44, 0.47), "ore")

	_item("Медный слиток", Color(0.86, 0.53, 0.30), "ingot")
	_item("Железный слиток", Color(0.87, 0.90, 0.94), "ingot")
	_item("Стекло", Color(0.62, 0.85, 0.91), "glass")

	_item("Медная пластина", Color(0.90, 0.58, 0.33), "plate", 99, "", 0, true)
	_item("Железная пластина", Color(0.90, 0.93, 0.97), "plate", 99, "", 0, true)
	_item("Микросхема", Color(0.29, 0.75, 0.42), "circuit", 99, "", 0, true)
	_item("Стальная пластина", Color(0.62, 0.67, 0.74), "plate", 99, "", 0, true)
	_item("Энергоячейка", Color(0.35, 0.80, 0.95), "cell", 99, "", 0, true)

	# Фабрика (#170): place пустой, legacy — при загрузке превращаются в слитки.
	_item("Буровая станция", Color(0.55, 0.58, 0.63), "drill", 5, "", 0, true)
	_item("Плавильня", Color(0.72, 0.42, 0.28), "smelter", 5, "", 0, true)
	_item("Верстак", Color(0.45, 0.62, 0.78), "assembler", 3, "", 0, true)
	_item("Конвейер", Color(0.75, 0.60, 0.25), "belt", 30, "", 0, true)
	_item("Сундук", Color(0.55, 0.36, 0.20), "chest", 10, "machine:Chest")
	_item("Угольная ТЭЦ", Color(0.35, 0.35, 0.40), "gen", 5, "", 0, true)
	_item("Солнечная панель", Color(0.25, 0.40, 0.72), "solar", 5, "", 0, true)
	_item("Фонарь", Color(1.0, 0.91, 0.64), "lamp", 99, "tile:%d" % IDs.T.LIGHT_CRYSTAL)

	_item("Медный блок", Color(0.80, 0.46, 0.26), "block", 99, "", 0, true)
	_item("Железный блок", Color(0.85, 0.88, 0.92), "block", 99, "", 0, true)
	_item("Кристальный блок", PAL["crystal_d"].lerp(PAL["crystal"], 0.4), "block", 99, "", 0, true)

	# Дополнительные строительные блоки, доступные сразу.
	_add_item_def(IDs.I.STONE, "Камень", Color(0.44, 0.46, 0.50), "block", 99, "tile:%d" % IDs.T.STONE)
	_add_item_def(IDs.I.SAND, "Песок", PAL["sand"], "pile", 99, "tile:%d" % IDs.T.SAND)
	_add_item_def(IDs.I.LOG, "Бревно", WOOD, "log", 99, "tile:%d" % IDs.T.LOG)
	# Стекло ставится блоком (окна), а выкопанное возвращается стеклом.
	_add_item_def(IDs.I.GLASS, "Стекло", Color(0.62, 0.85, 0.91), "glass", 99, "tile:%d" % IDs.T.GLASS)

	# --- ADR-001 (#24): новые предметы по явным id, чтобы порядок _item() выше не сдвигался.
	# Фабрика снята (#170): place пустой, legacy=true. Id не сдвигаются.
	_add_item_def(IDs.I.INSERTER, "Рука", Color(0.80, 0.62, 0.30), "inserter", 30, "", 0, true)
	_add_item_def(IDs.I.ANALYZER, "Анализатор", Color(0.40, 0.75, 0.70), "analyzer", 3, "", 0, true)
	_add_item_def(IDs.I.DEEP_DRILL, "Глубинный бур", Color(0.40, 0.44, 0.52), "deep_drill", 3, "", 0, true)
	_add_item_def(IDs.I.TURRET, "Турель-разрядник", Color(0.55, 0.60, 0.70), "turret", 5, "", 0, true)
	_add_item_def(IDs.I.FLOODLIGHT, "Прожектор", Color(0.95, 0.90, 0.60), "floodlight", 10, "", 0, true)
	_add_item_def(IDs.I.STEEL_WALL, "Стальная стена", Color(0.58, 0.62, 0.68), "wall", 99, "tile:%d" % IDs.T.STEEL_WALL)
	_add_item_def(IDs.I.AIRLOCK, "Шлюз", Color(0.85, 0.70, 0.20), "airlock", 10, "", 0, true)
	_add_item_def(IDs.I.VENT_GRATE, "Решётка", Color(0.50, 0.55, 0.60), "grate", 99, "tile:%d" % IDs.T.VENT_GRATE)
	# Релей до F1: антенна остаётся предметом, но не ставится и не крафтится.
	_add_item_def(IDs.I.RELAY_ANTENNA, "Антенна релея", Color(0.35, 0.95, 0.80), "antenna", 1, "", 0, true)
	# Шкатулка теней (бывший «чёрный ящик» людей с «Кербер-9»): тень уносила её с собой,
	# внутри — кристаллы и записка Первой семёрки. Ключ и рисунок прежние.
	_add_item_def(IDs.I.BLACK_BOX, "Шкатулка", Color(0.90, 0.35, 0.20), "blackbox", 20, "")
	_add_item_def(IDs.I.LOOT_BAG, "Мешок", Color(0.45, 0.38, 0.30), "bag", 1, "")
	# Свет (ADR-005, #164): горелка ставится руками, стак небольшой — это не расходник.
	_add_item_def(IDs.I.BURNER, "Горелка", Color(0.55, 0.32, 0.22), "burner", 10, "machine:Burner")
	# Маяк (ADR-005 § 4–5, #167): приёмник луча. Стак 5 — это башня, не расходник.
	_add_item_def(IDs.I.PHAROS, "Маяк", Color(0.72, 0.55, 0.38), "pharos", 5, "machine:Pharos")
	# Оптика (ADR-005 § 4, #165). Смеситель открывается чертежом терминала.
	_add_item_def(IDs.I.MIRROR, "Зеркало", Color(0.72, 0.78, 0.86), "mirror", 20, "machine:Mirror")
	_add_item_def(IDs.I.MIXER, "Смеситель", Color(0.45, 0.55, 0.62), "mixer", 10, "machine:Mixer")
	_add_item_def(IDs.I.PRISM, "Призма", Color(0.75, 0.88, 0.95), "prism", 20, "machine:Prism")
	# Солнце и запас (ADR-005 § 4, #166). Солнечная панель — legacy (#170).
	_add_item_def(IDs.I.COLLECTOR, "Коллектор", Color(0.95, 0.86, 0.42), "collector", 10, "machine:Collector")
	_add_item_def(IDs.I.ACCUMULATOR, "Накопитель", Color(0.55, 0.62, 0.72), "accumulator", 5, "machine:Accumulator")
	# Сирена и линза (ADR-005 § 7.2, #172). Сирена — блок, линза — предмет в руке.
	_add_item_def(IDs.I.SIREN, "Сирена", Color(0.85, 0.45, 0.18), "siren", 5, "machine:Siren")
	_add_item_def(IDs.I.LENS, "Линза", Color(0.82, 0.92, 1.0), "lens", 5, "")
	# Радужное ядро (ADR-005 § 6.3, #175): одно в сундуке лагеря, дальше — чертёж.
	_add_item_def(IDs.I.RAINBOW_CORE, "Радужное ядро", Color(0.22, 0.24, 0.30), "rainbow_core", 5, "machine:RainbowCore")
	# Живая база (ADR-006 § 3.2, #313). Волокно — выпуск грядки, панель — общий
	# выход ручного рецепта и будущего пресса (#314). Грядка ставится руками.
	_add_item_def(IDs.I.SPORE_FIBER, "Споровое волокно", Color(0.72, 0.86, 0.42), "fiber", 99, "")
	_add_item_def(IDs.I.PANEL, "Панель", Color(0.78, 0.80, 0.74), "panel", 99, "tile:%d" % IDs.T.ROOM_PANEL)
	_add_item_def(IDs.I.DOOR, "Дверь", Color(0.72, 0.55, 0.28), "door", 99, "tile:%d" % IDs.T.DOOR)
	_add_item_def(IDs.I.SHEATH, "Обшивка", Color(0.55, 0.62, 0.48), "sheath", 99, "sheath:1")
	_add_item_def(IDs.I.SPORE_BED, "Споровая грядка", Color(0.55, 0.72, 0.38), "spore_bed", 5, "machine:SporeBed")
	# Пресс (#314): только в конец, после грядки. Стак 5 — станок, не расходник.
	_add_item_def(IDs.I.PRESS, "Пресс", Color(0.62, 0.48, 0.32), "press", 5, "machine:Press")
	# Элитры: не ставятся и не крафтятся — тайник руины (5 %) и ночные птицы (10 %).
	_add_item_def(IDs.I.ELYTRA, "Элитры", Color(0.60, 0.54, 0.78), "elytra", 1, "")
	# Плоды и цветы (docs/cats.md): растут на яблонях, сакурах и кустах, отрастают.
	_add_item_def(IDs.I.APPLE, "Яблоко", Color("#E03A3A"), "apple", 30, "")
	_add_item_def(IDs.I.CHERRY, "Вишня", Color("#D81E50"), "cherry", 30, "")
	_add_item_def(IDs.I.FLOWER, "Цветок", Color("#FF8AC0"), "flower", 30, "")
	_add_item_def(IDs.I.COCONUT, "Кокос", Color("#8E623E"), "coconut", 30, "")
	_add_item_def(IDs.I.SEED_SAKURA, "Семечко сакуры", Color("#FFAACC"), "seed", 30, "")
	_add_item_def(IDs.I.SEED_APPLE, "Семечко яблони", Color("#8CC86A"), "seed", 30, "")
	_add_item_def(IDs.I.SEED_PALM, "Росток пальмы", Color("#C8A06A"), "seed", 30, "")
	_add_item_def(IDs.I.SEED_BUSH, "Семечко куста", Color("#FF8AC0"), "seed", 30, "")
	# Котолёт (docs/rocket.md): доска склада — сундуки в радиусе 8 клеток считаются складом.
	_add_item_def(IDs.I.STORAGE, "Доска склада", Color("#C08A58"), "storage", 5, "machine:Storage")
	# Биом «Снег»: лёд ставится блоком; шишка — семечко ёлочки.
	_add_item_def(IDs.I.ICE, "Лёд", Color("#BFE6F5"), "ice", 99, "tile:%d" % IDs.T.ICE)
	_add_item_def(IDs.I.SEED_SPRUCE, "Шишка", Color("#8E623E"), "cone", 30, "")
	# Биом «Грибной лес»: прыгучая шляпка ставится блоком; гриб — еда; спора — семечко.
	_add_item_def(IDs.I.MUSH_CAP, "Шляпка гриба", Color("#E0483E"), "mush_cap", 99, "tile:%d" % IDs.T.MUSH_CAP)
	_add_item_def(IDs.I.MUSHROOM, "Гриб", Color("#C9865A"), "mushroom", 30, "")
	_add_item_def(IDs.I.SPORE, "Спора", Color("#B48CE0"), "spore", 30, "")
	# Глина: копка земли и травы; ставится блоком глины. Горелка — камень и глина.
	_add_item_def(IDs.I.CLAY, "Глина", PAL["s_hi"], "clay", 99, "tile:%d" % IDs.T.DIRT)
	# Свои блоки мира сервера: скрыты (legacy), пока файл мира их не опишет.
	for k in CUSTOM_SLOTS:
		# i18n: нет
		_add_item_def(IDs.I.CUSTOM_0 + k, "Свой блок %d" % (k + 1), Color("#9A92A6"), "block", 99,
				"tile:%d" % (IDs.T.CUSTOM_0 + k), 0, true)
	# Фейерверк: F или ПКМ — на элитрах рывок вверх, без них — салют (не ставится).
	_add_item_def(IDs.I.FIREWORK, "Фейерверк", Color("#E8503A"), "firework", 30, "")
	# Лежанка: корзинка с подушкой — E, и котик спит (усталость и сон).
	_add_item_def(IDs.I.CAT_BED, "Лежанка", Color("#F08AB0"), "cat_bed", 5, "machine:CatBed")
	# Вишнёвый пирог: печь пекарни в Городе котиков (HouseInterior.bake) — праздничное задание.
	_add_item_def(IDs.I.PIE, "Вишнёвый пирог", Color("#C8743A"), "pie", 20, "")
	# Логика на лучах (docs/logic.md): огонёк — сигнальный источник, остальное — «провода»
	# и «выключатели» для луча; дверь на луче — блок, открывается лучом.
	_add_item_def(IDs.I.EMBER, "Огонёк", Color("#FFB24A"), "burner", 10, "machine:Ember")
	_add_item_def(IDs.I.COLOR_GLASS, "Цветное стекло", Color("#E87AB8"), "glass", 30, "machine:ColorGlass")
	_add_item_def(IDs.I.SHUTTER, "Заслонка", Color("#8E9AA8"), "mixer", 10, "machine:Shutter")
	_add_item_def(IDs.I.LEVER, "Рычаг", Color("#B08A5A"), "mirror", 10, "machine:Lever")
	_add_item_def(IDs.I.BUTTON, "Кнопка", Color("#E0503C"), "lamp", 10, "machine:Button")
	_add_item_def(IDs.I.LIGHT_DOOR, "Дверь на луче", Color("#7FE6D2"), "door", 99, "tile:%d" % IDs.T.LIGHT_DOOR)
	# Горнолыжный курорт (docs/ski.md): снег ставится снежным блоком; шейпер не ставится —
	# ПКМ им по снегу меняет форму клетки (место "shape:" — на телефоне это режим стройки).
	# Санки, лыжи и сноуборд — в руке: по снегу герой едет (Player._ski).
	_add_item_def(IDs.I.SNOW, "Снег", PAL["snow"], "snow", 99, "tile:%d" % IDs.T.SNOW)
	_add_item_def(IDs.I.SHAPER, "Шейпер", Color("#A9C6E8"), "shaper", 1, "shape:snow")
	_add_item_def(IDs.I.SLED, "Санки", Color("#C0392B"), "sled", 1, "")
	_add_item_def(IDs.I.SKIS, "Лыжи", Color("#2E86DE"), "skis", 1, "")
	_add_item_def(IDs.I.SNOWBOARD, "Сноуборд", Color("#8E44AD"), "snowboard", 1, "")
	# Канатка (docs/ski.md, пакет 2): опора — постройка; трос — канат между опорами;
	# гондола вешается на канат (место "gondola:" — на телефоне это режим стройки).
	_add_item_def(IDs.I.PYLON, "Опора канатки", Color("#7E8CA4"), "pylon", 10, "machine:Pylon")
	_add_item_def(IDs.I.CABLE, "Трос", Color("#5E6B78"), "cable", 30, "")
	_add_item_def(IDs.I.GONDOLA, "Гондола", Color("#D64541"), "gondola", 5, "gondola:1")
	# Курорт (docs/ski.md, пакет 3): табло рекордов и прокат за рыбок — постройки.
	_add_item_def(IDs.I.SCOREBOARD, "Табло курорта", Color("#2E3A4A"), "scoreboard", 5, "machine:Scoreboard")
	_add_item_def(IDs.I.SKI_RENTAL, "Прокат", Color("#C0392B"), "rental", 5, "machine:SkiRental")
	# Логика, пакет 2 (docs/logic.md): входы (плитка, датчик) и выходы (лампа, пианино, салют).
	_add_item_def(IDs.I.PLATE, "Нажимная плитка", Color("#C8743A"), "mirror", 10, "machine:Plate")
	_add_item_def(IDs.I.SENSOR, "Датчик", Color("#FFD23F"), "lamp", 10, "machine:Sensor")
	_add_item_def(IDs.I.SIGNAL_LAMP, "Цветная лампа", Color("#7FE6D2"), "lamp", 10, "machine:SignalLamp")
	_add_item_def(IDs.I.PIANO, "Мяу-пианино", Color("#8B5A2B"), "mixer", 10, "machine:Piano")
	_add_item_def(IDs.I.LAUNCHER, "Салютница", Color("#C0392B"), "burner", 10, "machine:Launcher")
	# Логика, пакет 3 (docs/logic.md): память и время, раздатчик.
	_add_item_def(IDs.I.LATCH, "Защёлка", Color("#5FA8D3"), "mixer", 10, "machine:Latch")
	_add_item_def(IDs.I.DELAY, "Задержка", Color("#B08A5A"), "mirror", 10, "machine:Delay")
	_add_item_def(IDs.I.BLINKER, "Мигалка", Color("#FFB24A"), "lamp", 10, "machine:Blinker")
	_add_item_def(IDs.I.DISPENSER, "Раздатчик", Color("#8E9AA8"), "mixer", 10, "machine:Dispenser")
	_add_item_def(IDs.I.NEURON, "Нейрон", Color("#7E6BB0"), "mixer", 10, "machine:Neuron")
	# Ручной червь (docs/worms.md, этап 1): нора — дом червя, кормушка — его еда, ящик
	# запроса — куда он носит груз (сундук с образцом).
	_add_item_def(IDs.I.WORM_BURROW, "Нора червя", Color("#8A6A50"), "cat_bed", 5, "machine:WormBurrow")
	_add_item_def(IDs.I.WORM_FEEDER, "Кормушка", Color("#A86E44"), "storage", 5, "machine:WormFeeder")
	_add_item_def(IDs.I.REQUEST_BOX, "Ящик червя", Color("#A86E44"), "chest", 5, "machine:RequestBox")
	# Этапы 2–4: чешуйку приносит сам червь; зуб и бур надевают на червя (E у норы).
	_add_item_def(IDs.I.WORM_SCALE, "Чешуйка червя", Color("#C9779E"), "worm_scale", 30, "")
	_add_item_def(IDs.I.WORM_TOOTH, "Каменный зуб", Color("#9AA0AE"), "worm_tooth", 5, "")
	_add_item_def(IDs.I.WORM_DRILL, "Кристальный бур", PAL["crystal"], "worm_drill", 5, "")
	# Хозяйство, этап 1 (docs/workers.md): рабочие места расколдованных котиков и копилка
	# с их зарплатой.
	_add_item_def(IDs.I.WORK_BASKET, "Корзина", Color("#C89A5A"), "chest", 5, "machine:Basket")
	_add_item_def(IDs.I.WORK_CART, "Тележка", Color("#A86E44"), "chest", 5, "machine:Cart")
	_add_item_def(IDs.I.FISH_PAIL, "Копилка", Color("#9AA4B4"), "storage", 5, "machine:Pail")
	# Прокатные копии снаряжения: тот же рисунок с жёлтой биркой проката.
	_add_item_def(IDs.I.RENT_SLED, "Прокатные санки", Color("#C0392B"), "sled", 1, "")
	_add_item_def(IDs.I.RENT_SKIS, "Прокатные лыжи", Color("#2E86DE"), "skis", 1, "")
	_add_item_def(IDs.I.RENT_SNOWBOARD, "Прокатный сноуборд", Color("#8E44AD"), "snowboard", 1, "")
	# Хозяйство, этап 2 (docs/workers.md § 8): прилавок с покупателями.
	_add_item_def(IDs.I.STALL, "Прилавок", Color("#C8743A"), "chest", 5, "machine:Stall")
	# Хозяйство, этап 3 (docs/workers.md § 4): удочка — рыбачит герой или нанятый котик.
	_add_item_def(IDs.I.WORK_ROD, "Удочка", Color("#7A5230"), "chest", 5, "machine:Rod")
	# Свой пруд: ведро носит воду (место "bucket:" — ПКМ черпает и льёт, на телефоне это режим
	# стройки), бочка копит дождь.
	_add_item_def(IDs.I.BUCKET, "Ведро", Color("#9AA4B4"), "bucket", 10, "bucket:empty")
	_add_item_def(IDs.I.BUCKET_WATER, "Ведро воды", Color("#9AA4B4"), "bucket_water", 10, "bucket:water")
	_add_item_def(IDs.I.BUCKET_FISH, "Ведро с рыбкой", Color("#9AA4B4"), "bucket_fish", 10, "bucket:fish")
	_add_item_def(IDs.I.RAIN_BARREL, "Дождевая бочка", Color("#A86E44"), "chest", 5, "machine:Barrel")
	# Хозяйство, этап 4 (docs/workers.md § 5): почтовая ракета торгует с другими краями.
	_add_item_def(IDs.I.MAIL_PAD, "Почтовая площадка", Color("#6B7486"), "chest", 5, "machine:Mail")
	# Хозяйство, этап 6 (docs/workers.md § 3): верстак — котик-мастер делает вещь по образцу.
	_add_item_def(IDs.I.WORKBENCH, "Верстак", Color("#B07A48"), "chest", 5, "machine:Bench")
	# Хозяйство, этап 7 (docs/workers.md § 3): пост сторожа — ночная смена.
	_add_item_def(IDs.I.GUARD_POST, "Пост сторожа", Color("#7A5230"), "lamp", 5, "machine:Guard")
	# Резина (docs/rubber.md): сок — с каучукового дерева, сера — из жил у лавы, из них —
	# резиновый блок; семечко каучука сажают, как остальные.
	_add_item_def(IDs.I.LATEX, "Сок каучука", Color("#F6F1E2"), "latex", 99, "")
	_add_item_def(IDs.I.SULFUR, "Сера", PAL["sulfur"], "sulfur", 99, "")
	_add_item_def(IDs.I.RUBBER, "Резиновый блок", PAL["rubber"], "block", 99, "tile:%d" % IDs.T.RUBBER)
	_add_item_def(IDs.I.SEED_RUBBER, "Семечко каучука", Color("#3F9A6E"), "seed", 30, "")
	# Звёздочка ниндзя (docs/cats.md): воткнулась в стену — её подбирают и бросают. Место
	# "throw:" — ПКМ бросает в сторону курсора (на телефоне это режим стройки: тап — бросок).
	_add_item_def(IDs.I.NINJA_STAR, "Звёздочка ниндзя", Color("#C8CED8"), "ninja_star", 30, "throw:star")
	# Пирог своими лапами (docs/cats.md): колосок — и урожай, и семечко; мука — из трёх
	# колосков; яйцо — из гнезда пыхтунов; печка печёт пирог из муки, яйца, вишен и угля.
	_add_item_def(IDs.I.WHEAT, "Колосок", Color("#E8C24A"), "wheat", 30, "")
	_add_item_def(IDs.I.FLOUR, "Мука", Color("#F4EBD8"), "flour", 30, "")
	_add_item_def(IDs.I.EGG, "Яйцо", Color("#F6EBD2"), "egg", 30, "")
	_add_item_def(IDs.I.OVEN, "Печка", Color("#B5654A"), "oven", 5, "machine:Oven")
	# Кирка-коготь (docs/cats.md): не ставится и в лапу не берётся — лежит в рюкзаке, и котик
	# копает быстрее (Balance.CLAW_PICKS). Цвет — металл клюва: медь, железо, кристалл. Имена
	# короткие, без «-коготь»: имя предмета стоит в подсказках построек, и длиннее 17 знаков
	# («Почтовая площадка») оно не влезает в плашку раздатчика и верстака.
	_add_item_def(IDs.I.CLAW_PICK, "Медная кирка", PAL["copper"], "claw_pick", 1, "")
	_add_item_def(IDs.I.CLAW_PICK_IRON, "Железная кирка", Color(0.87, 0.90, 0.94), "claw_pick", 1, "")
	_add_item_def(IDs.I.CLAW_PICK_CRYSTAL, "Кристальная кирка", PAL["crystal"], "claw_pick", 1, "")
	# Хозяйство, этап 8 (docs/workers.md § 3, ADR-007): ящик заказа — сундук с числами. Работники
	# рядом кладут в него только заказанное и не больше числа.
	_add_item_def(IDs.I.ORDER_BOX, "Ящик заказа", Color("#5E8A5A"), "chest", 5, "machine:OrderBox")
	# Логика, набор 5 (docs/logic.md): счётчик — разряд числа. Три в ряд — трёхзначное число.
	_add_item_def(IDs.I.COUNTER, "Счётчик", Color("#3E5A78"), "mixer", 10, "machine:Counter")
	# Хозяйство, этап 9 (docs/workers.md § 3): пенёк лесоруба — рабочее место. Котик рубит
	# взрослые деревья рядом, брёвна несёт в сундук, на месте дерева сажает семечко.
	_add_item_def(IDs.I.WORK_LUMBER, "Пенёк лесоруба", Color("#8A5636"), "chest", 5, "machine:Lumber")
	# Заводной котик (ADR-008, docs/clockwork.md): пульт с лентой команд и котик-исполнитель при нём.
	_add_item_def(IDs.I.CLOCKWORK, "Пульт", Color("#C9A445"), "mixer", 5, "machine:Clockwork")
	# Двор у Большого дерева (ADR-012, docs/home-yard.md): блоки дерева с домиком у лагеря.
	# Каждый — сам себе предмет: разобрал клетку — поставил заново. Иконка — сам блок.
	_add_item_def(IDs.I.BARK, "Кора", YARD_BARK[0], "block", 99, "tile:%d" % IDs.T.BARK)   # i18n: таблица
	# Дупло — тоже фон клетки (код 3, World.SHEATH_HOLLOW): тёмная кора арки под стволом.
	_add_item_def(IDs.I.BARK_HOLLOW, "Дупло", YARD_BARK[1], "sheath", 99, "sheath:3")   # i18n: таблица
	_add_item_def(IDs.I.FOLIAGE, "Листва", YARD_LEAF[0], "block", 99, "tile:%d" % IDs.T.FOLIAGE)   # i18n: таблица
	_add_item_def(IDs.I.PLANKS, "Доски", YARD_PLANK[0], "block", 99, "tile:%d" % IDs.T.PLANKS)   # i18n: таблица
	_add_item_def(IDs.I.ROOF, "Черепица", YARD_ROOF[0], "block", 99, "tile:%d" % IDs.T.ROOF)   # i18n: таблица
	_add_item_def(IDs.I.GARLAND, "Гирлянда", YARD_GLOW[0], "block", 99, "tile:%d" % IDs.T.GARLAND)   # i18n: таблица
	# Дощатая стенка — фон клетки, как обшивка: код 2 (World.SHEATH_PLANK).
	_add_item_def(IDs.I.PLANK_WALL, "Дощатая стенка", YARD_WALL[0], "sheath", 99, "sheath:2")   # i18n: таблица
	# Цветок света (ADR-018 § 4, docs/light-flower.md): росток сажают на землю, он растёт только
	# под лучом и берёт его цвет; раскрылся — лепестки этого цвета. Цвет лепестка — цвет луча.
	_add_item_def(IDs.I.LIGHT_BUD, "Росток света", Color("#7ACB3A"), "light_bud", 10, "machine:LightBud")   # i18n: таблица
	_add_item_def(IDs.I.PETAL_R, "Красный лепесток", Color("#FF5A52"), "petal", 99, "")   # i18n: таблица
	_add_item_def(IDs.I.PETAL_G, "Зелёный лепесток", Color("#5BE07A"), "petal", 99, "")   # i18n: таблица
	_add_item_def(IDs.I.PETAL_Y, "Жёлтый лепесток", Color("#FFE14D"), "petal", 99, "")   # i18n: таблица
	_add_item_def(IDs.I.PETAL_B, "Синий лепесток", Color("#4D9BFF"), "petal", 99, "")   # i18n: таблица
	_add_item_def(IDs.I.PETAL_M, "Пурпурный лепесток", Color("#F06BE8"), "petal", 99, "")   # i18n: таблица
	_add_item_def(IDs.I.PETAL_C, "Голубой лепесток", Color("#5CF2F2"), "petal", 99, "")   # i18n: таблица
	_add_item_def(IDs.I.PETAL_W, "Белый лепесток", Color.WHITE, "petal", 99, "")   # i18n: таблица
	# Фонарик-цветок (этап Ц2б): в него кладут лепесток, и он светит его цветом.
	_add_item_def(IDs.I.FLOWER_LAMP, "Фонарик-цветок", Color("#FFE14D"), "flower_lamp", 20, "machine:FlowerLamp")   # i18n: таблица
	# Радужный лепесток: с цветка, что вырос под тремя разными лучами (LightBud.RAINBOW).
	_add_item_def(IDs.I.PETAL_RAINBOW, "Радужный лепесток", Color("#FFE9A8"), "petal_rainbow", 99, "")   # i18n: таблица
	# Мячик (ADR-022, docs/rubber.md): резиновый. Место "throw:" — ПКМ бросает его в сторону
	# курсора, как звёздочку; дальше он скачет сам (ToyBall), а пинают его все, кто рядом.
	_add_item_def(IDs.I.BALL, "Мячик", Color("#F25C54"), "ball", 10, "throw:ball")   # i18n: таблица
	# Ворота (ADR-022, этап 2): постройка в три клетки высотой; мячик влетел спереди — гол.
	_add_item_def(IDs.I.GOAL, "Ворота", Color("#F2F6FB"), "goal", 10, "machine:Goal")   # i18n: таблица
	# Баскетбол (ADR-022, этап 7, #1533): мяч — тот же мячик, только оранжевый, и летит дугой в точку
	# курсора; кольцо — постройка в четыре клетки высотой, считает мячи, упавшие в него сверху.
	_add_item_def(IDs.I.BASKETBALL, "Баскетбольный мяч", Color("#E8762C"), "basketball", 10, "throw:ball")   # i18n: таблица
	# Имя кольца короткое: с «баскетбольным» строка груза у опоры канатки не входит в плашку (hint_fit).
	_add_item_def(IDs.I.HOOP, "Кольцо для мяча", Color("#F2F6FB"), "hoop", 10, "machine:Hoop")   # i18n: таблица
	# Перо ночной птицы (ADR-025): падает со сбитой птицы. Место "wave:" — ПКМ взмахивает им
	# где угодно, клетка ни при чём: герой на двадцать секунд становится птицей этого края.
	_add_item_def(IDs.I.FEATHER, "Перо ночной птицы", Color(0.86, 0.84, 0.96), "feather", 30, "wave:bird")   # i18n: таблица
	# Котёл и секретный рецепт мира (ADR-029): в котёл кладут три разных дара края, и он варит.
	# Какие три дают «Мышиное зелье» — у каждого мира своё (Brew). Зелье — как перо: место
	# "wave:", ПКМ где угодно — выпить; герой на полминуты мышка.
	_add_item_def(IDs.I.CAULDRON, "Котёл", Color("#C8743A"), "cauldron", 5, "machine:Cauldron")   # i18n: таблица
	_add_item_def(IDs.I.MOUSE_POTION, "Мышиное зелье", Color("#B985F2"), "potion", 10, "wave:mouse")   # i18n: таблица
	# Склянка воды (#1058, #967 п. 4): пустую наполняют у воды (место "flask:" — ПКМ по воде), полную
	# бросают (место "throw:"): летит дугой, разбивается и выливает воду — на лаву, издалека.
	_add_item_def(IDs.I.FLASK, "Склянка", Color("#BFE3EC"), "flask", 20, "flask:empty")   # i18n: таблица
	_add_item_def(IDs.I.FLASK_WATER, "Склянка воды", Color("#BFE3EC"), "flask_water", 20, "throw:flask")   # i18n: таблица
	# Огненное зелье (ADR-029 § 14, этап К3): своё зелье Адского края — котёл там варит его вместо
	# мышиного (Brew.potion_of). Выпил (ПКМ где угодно) — полминуты саламандра: лава не жжётся.
	_add_item_def(IDs.I.FIRE_POTION, "Огненное зелье", Color("#FF7A3A"), "potion", 10, "wave:salamander")   # i18n: таблица
	# Ледяное зелье (ADR-029 § 15): своё зелье Снега. Выпил — полминуты пингвин: под водой воздух
	# не кончается, по снегу — на пузе, как на санках.
	_add_item_def(IDs.I.ICE_POTION, "Ледяное зелье", Color("#8FD8FF"), "potion", 10, "wave:penguin")   # i18n: таблица
	# Горное зелье (ADR-029 § 16): своё зелье Гор. Выпил — полминуты крот: руда вокруг проступает
	# в тумане сквозь камень; копает он как котик.
	_add_item_def(IDs.I.MOUNTAIN_POTION, "Горное зелье", Color("#C8A060"), "potion", 10, "wave:mole")   # i18n: таблица
	# Грибное зелье (ADR-029 § 17): своё зелье Грибного леса. Выпил — полминуты улитка: медленно
	# ползёт по полу, стенам и потолку; лапок нет — ни копать, ни строить.
	_add_item_def(IDs.I.MUSHROOM_POTION, "Грибное зелье", Color("#86CC5A"), "potion", 10, "wave:snail")   # i18n: таблица
	# Городское зелье (ADR-029 § 18): своё зелье Города котиков. Выпил — полминуты мячик: сам
	# скачет, от стен и потолка отскакивает, друг взмахом лапы его пинает; лапок нет.
	_add_item_def(IDs.I.CITY_POTION, "Городское зелье", Color("#FF7FB0"), "potion", 10, "wave:ball")   # i18n: таблица
	# Лесное зелье (ADR-029 § 21): своё зелье Ёлочного леса. Выпил — полминуты белка: лазает по
	# стволам елей, стоит на их лапах и прыгает с ветки на ветку, шишки и грибы видит издалека.
	_add_item_def(IDs.I.FOREST_POTION, "Лесное зелье", Color("#4FB07A"), "potion", 10, "wave:squirrel")   # i18n: таблица
	# Песчаное зелье (ADR-029 § 22): своё зелье Костяного края. Выпил — полминуты ящерица-песчанка:
	# плывёт сквозь песок и песчаник, окаменелые кости вокруг проступают в тумане; лапы работают.
	_add_item_def(IDs.I.SAND_POTION, "Песчаное зелье", Color("#E2B866"), "potion", 10, "wave:lizard")   # i18n: таблица
	# Склянки зелий для розыгрыша (ADR-029 § 19): зелье края, перелитое в пустую склянку. Бросают,
	# как склянку воды (ПКМ — дугой в точку курсора); брызги превращают героя, которого задели,
	# пока он не съест «Расколдунчик» (или Balance.PRANK_TIME секунд). Цвет — цвет зелья.
	_add_item_def(IDs.I.FLASK_MOUSE, "Мышиная склянка", Color("#B985F2"), "flask_potion", 20, "throw:flask")   # i18n: таблица
	_add_item_def(IDs.I.FLASK_FIRE, "Огненная склянка", Color("#FF7A3A"), "flask_potion", 20, "throw:flask")   # i18n: таблица
	_add_item_def(IDs.I.FLASK_ICE, "Ледяная склянка", Color("#8FD8FF"), "flask_potion", 20, "throw:flask")   # i18n: таблица
	_add_item_def(IDs.I.FLASK_MOUNTAIN, "Горная склянка", Color("#C8A060"), "flask_potion", 20, "throw:flask")   # i18n: таблица
	_add_item_def(IDs.I.FLASK_MUSHROOM, "Грибная склянка", Color("#86CC5A"), "flask_potion", 20, "throw:flask")   # i18n: таблица
	_add_item_def(IDs.I.FLASK_CITY, "Городская склянка", Color("#FF7FB0"), "flask_potion", 20, "throw:flask")   # i18n: таблица
	_add_item_def(IDs.I.FLASK_FOREST, "Лесная склянка", Color("#4FB07A"), "flask_potion", 20, "throw:flask")   # i18n: таблица
	_add_item_def(IDs.I.FLASK_SAND, "Песчаная склянка", Color("#E2B866"), "flask_potion", 20, "throw:flask")   # i18n: таблица
	# Пекарня (#1203, docs/cats.md): выпечка своей печки (Oven.BAKES) и печи пекарни Города
	# котиков. Что печь — решает то, что у героя в лапе. Всё это еда (FOOD).
	_add_item_def(IDs.I.BREAD, "Хлеб", Color("#C98B47"), "bread", 20, "")   # i18n: таблица
	_add_item_def(IDs.I.APPLE_PIE, "Яблочный пирог", Color("#DDA65A"), "apple_pie", 20, "")   # i18n: таблица
	_add_item_def(IDs.I.COOKIE, "Кокосовое печенье", Color("#B9824E"), "cookie", 30, "")   # i18n: таблица
	# Сачок (#1210, ADR-025 § 11): в лапе взмах по ночной птице ловит её живой — птица уходит в
	# птичий альбом и улетает. Не ставится, не еда; в рюкзаке — один, как кирка.
	_add_item_def(IDs.I.NET, "Сачок", Color("#E8D9A8"), "net", 1, "")   # i18n: таблица
	# Молоко и блинчики (#1216, docs/cats.md): молоко — у коровки-котика на лугу (Plant "cow",
	# E рядом); пьют его, как еду, и пекут из него блинчики (Oven.BAKES).
	_add_item_def(IDs.I.MILK, "Молоко", Color("#F6F3EA"), "milk", 20, "")   # i18n: таблица
	_add_item_def(IDs.I.PANCAKE, "Блинчики", Color("#E8B868"), "pancake", 30, "")   # i18n: таблица
	# Фонарик-светлячок (#1229, docs/cats.md): в лапе светит вперёд (Player.holds_flashlight) —
	# под землёй луч открывает карту дальше круга обзора. В рюкзаке — один, как кирка.
	_add_item_def(IDs.I.FLASHLIGHT, "Фонарик-светлячок", Color("#FFE27A"), "flashlight", 1, "")   # i18n: таблица
	# Костяной край (#1263, docs/bones.md): кость из окаменелости. Жители края собирают из костей
	# скелет на площади (задание Бабушки), Костяной червь грызёт их, как лакомство.
	_add_item_def(IDs.I.BONE, "Кость", Color("#EDE2C8"), "bone", 99, "")   # i18n: таблица
	# Адский край (#1286): обсидиан из корки у лавы; ставится блоком — самая крепкая стена.
	_add_item_def(IDs.I.OBSIDIAN, "Обсидиан", Color("#2E2140"), "block", 99, "tile:%d" % IDs.T.OBSIDIAN)   # i18n: таблица
	# Взрывы (ADR-035, #1527): заряды — постройки с фитилём (Dynamite, AtomBomb): поставил, поджёг (E
	# или луч) и отбежал. Дорогие: в стопке немного. Атомное стекло — блок с нижнего края следа бомбы.
	_add_item_def(IDs.I.DYNAMITE, "Динамит", Color("#D8453A"), "dynamite", 10, "machine:Dynamite")   # i18n: таблица
	_add_item_def(IDs.I.ATOM_BOMB, "Атомная бомба", Color("#E3DDCD"), "atom_bomb", 5, "machine:AtomBomb")   # i18n: таблица
	_add_item_def(IDs.I.ATOM_GLASS, "Атомное стекло", Color("#7BD84A"), "block", 99, "tile:%d" % IDs.T.ATOM_GLASS)   # i18n: таблица
	# Экран (docs/logic.md): матрица 8×8 точек — буква, рисунок; рядом — одно большое табло.
	_add_item_def(IDs.I.SCREEN, "Экран", Color("#3FBF7F"), "mixer", 99, "machine:Screen")   # i18n: таблица
	_add_item_def(IDs.I.STATUE, "Памятник", Color("#E0A020"), "statue", 10, "machine:Statue")   # i18n: таблица
	# «Расколдунчик» (ADR-029 § 24): леденец из породы под ногами. Делает его заколдованный склянкой;
	# съел (ПКМ) — снова котик. Не заколдован — просто маленькое угощение.
	_add_item_def(IDs.I.CURE_CANDY, "Расколдунчик", Color("#F29AD0"), "cookie", 30, "")   # i18n: таблица

	# Требования релей-ядра — из Balance (§ 4.7).
	relay_req = Balance.RELAY_REQ.duplicate()

func _add_item_def(id: int, p_name: String, p_color: Color, p_shape: String,
		p_stack: int, p_place: String, p_fuel: int = 0, p_legacy: bool = false) -> void:
	item_defs[id] = {
		"id": id, "name": p_name, "color": p_color, "shape": p_shape,
		"stack": p_stack, "place": p_place, "fuel": p_fuel, "legacy": p_legacy,
	}


func item_def(id: int) -> Dictionary:
	return item_defs.get(id, item_defs[IDs.I.NONE])


func item_name(id: int) -> String:
	return String(item_def(id).get("name", "?"))


func item_max_stack(id: int) -> int:
	return int(item_def(id).get("stack", 99))


func item_place(id: int) -> String:
	return String(item_def(id).get("place", ""))


func item_legacy(id: int) -> bool:
	return bool(item_def(id).get("legacy", false))


## Еда (docs/cats.md): сколько здоровья даёт, 0 — не ест. ПКМ с ней в руке — съесть.
const FOOD: Dictionary = {IDs.I.APPLE: 20.0, IDs.I.CHERRY: 10.0, IDs.I.COCONUT: 25.0, IDs.I.MUSHROOM: 15.0,
		IDs.I.PIE: 50.0, IDs.I.EGG: 8.0, IDs.I.BREAD: 30.0, IDs.I.APPLE_PIE: 50.0, IDs.I.COOKIE: 15.0,
		IDs.I.MILK: 10.0, IDs.I.PANCAKE: 20.0, IDs.I.CURE_CANDY: 5.0}


func item_food(id: int) -> float:
	return float(FOOD.get(id, 0.0))


func item_color(id: int) -> Color:
	return item_def(id).get("color", Color.MAGENTA)


# ---------------------------------------------------------------- РЕЦЕПТЫ

## Руками — сразу (время 0). reveal "seen" — строка появляется, когда хоть один
## вход уже был в рюкзаке (#171). Чертёж (Balance.BLUEPRINT_ORDER) проверяет
## recipe_unlocked отдельно: поле tech снято в #169.
func _recipe(out: int, amount: int, inputs: Dictionary, station: String, time: float, name: String,
		reveal: String = "") -> void:
	recipes.append({
		"out": out, "amount": amount, "in": inputs,
		"station": station, "time": time, "name": name, "reveal": reveal,
	})


func _build_recipes() -> void:
	# Итоговый список руками — таблица #171 (ADR-005 § 4). Время 0: руками сразу.
	# Имени в строке нет — панель пишет имя предмета из словаря.
	# По подбору (ADR § 7.1): слитки, стекло, светокристалл, горелка, сундук,
	# зеркало и призма. Смеситель — чертёж 1, не подбор.
	_recipe(IDs.I.COPPER_INGOT, 1, {IDs.I.COPPER_ORE: 2}, "hand", 0.0, "", "seen")
	_recipe(IDs.I.IRON_INGOT, 1, {IDs.I.IRON_ORE: 2}, "hand", 0.0, "", "seen")
	_recipe(IDs.I.GLASS, 1, {IDs.I.SAND: 2}, "hand", 0.0, "", "seen")
	_recipe(IDs.I.LAMP, 1, {IDs.I.CRYSTAL: 1, IDs.I.COAL: 1}, "hand", 0.0, "", "seen")
	_recipe(IDs.I.BURNER, 1, {IDs.I.STONE: 4, IDs.I.CLAY: 2}, "hand", 0.0, "", "seen")
	_recipe(IDs.I.CHEST, 1, {IDs.I.COPPER_INGOT: 3}, "hand", 0.0, "", "seen")
	# Доска склада (docs/rocket.md): видна сразу — котолёт и есть большая цель.
	_recipe(IDs.I.STORAGE, 1, {IDs.I.LOG: 6, IDs.I.COPPER_INGOT: 2}, "hand", 0.0, "")
	# Маяк — чертёж (#167). Цена из таблицы #171, руками, имя из словаря.
	_recipe(IDs.I.PHAROS, 1, {IDs.I.IRON_INGOT: 2, IDs.I.GLASS: 1, IDs.I.CRYSTAL: 1}, "hand", 0.0, "")
	# Второе ядро — чертёж 9 (BLUEPRINT_ORDER). Первое лежит в сундуке лагеря.
	_recipe(IDs.I.RAINBOW_CORE, 1, {IDs.I.IRON_INGOT: 4, IDs.I.CRYSTAL: 3}, "hand", 0.0, "")
	# Стена и решётка — чертёж (#169). Цена — из таблицы #171, только руками.
	# На плавильне стены нет: первый подходящий рецепт съел бы сталь линии
	# в стену, и релей оставался бы без 24 пластин.
	_recipe(IDs.I.STEEL_WALL, 4, {IDs.I.IRON_INGOT: 2, IDs.I.COAL: 1}, "hand", 0.0, "")
	# Решётка — из хлама и слитка (хлам из руин и жил хлама; им же чинят машины).
	_recipe(IDs.I.VENT_GRATE, 2, {IDs.I.IRON_INGOT: 1, IDs.I.SCRAP: 2}, "hand", 0.0, "")
	# Оптика (#165). Зеркало и призма — по подбору, смеситель — чертёж MIXER.
	_recipe(IDs.I.MIRROR, 1, {IDs.I.COPPER_INGOT: 2, IDs.I.GLASS: 1}, "hand", 0.0, "", "seen")
	_recipe(IDs.I.MIXER, 1, {IDs.I.COPPER_INGOT: 2, IDs.I.GLASS: 2}, "hand", 0.0, "")
	_recipe(IDs.I.PRISM, 1, {IDs.I.GLASS: 3}, "hand", 0.0, "", "seen")
	# Коллектор и накопитель (#166) — чертежи COLLECTOR и ACCUMULATOR, не подбор.
	_recipe(IDs.I.COLLECTOR, 1, {IDs.I.COPPER_INGOT: 1, IDs.I.GLASS: 1}, "hand", 0.0, "")
	_recipe(IDs.I.ACCUMULATOR, 1, {IDs.I.IRON_INGOT: 2, IDs.I.CRYSTAL: 1}, "hand", 0.0, "")
	# Сирена — чертёж 7, линза — чертёж 8 (#172). Руками сразу, без станка.
	_recipe(IDs.I.SIREN, 1, {IDs.I.COPPER_INGOT: 2, IDs.I.CRYSTAL: 1, IDs.I.GLASS: 1}, "hand", 0.0, "")
	_recipe(IDs.I.LENS, 1, {IDs.I.GLASS: 3, IDs.I.CRYSTAL: 2}, "hand", 0.0, "")
	# Споровая грядка — чертёж SPORE_BED (#313). Волокно → панели руками:
	# тот же выход, что у будущего пресса, чтобы первый срез шёл без станка.
	# Числа — Balance, не здесь.
	_recipe(IDs.I.SPORE_BED, 1, {IDs.I.COPPER_INGOT: 1, IDs.I.LOG: 2}, "hand", 0.0, "")
	# Пресс — чертёж PRESS (#314). Панели руками остаются: тот же выход, что у станка.
	_recipe(IDs.I.PRESS, 1, {IDs.I.IRON_INGOT: 2, IDs.I.LOG: 2}, "hand", 0.0, "")
	# Лежанка (усталость и сон): плетёнка из брёвен и подушка из цветов. Видна, как
	# только в рюкзаке побывало бревно или цветок.
	_recipe(IDs.I.CAT_BED, 1, {IDs.I.LOG: 3, IDs.I.FLOWER: 2}, "hand", 0.0, "", "seen")
	# Дверь и обшивка (сверка предметов, декабрь 2026): раньше были только в стартовом
	# наборе — одна дверь и шесть обшивок на всю игру, второй домик было не построить.
	# Дверь — из брёвен; обшивка — тонкая панель: одна панель даёт четыре задние стенки.
	_recipe(IDs.I.DOOR, 1, {IDs.I.LOG: 3}, "hand", 0.0, "", "seen")
	_recipe(IDs.I.SHEATH, 4, {IDs.I.PANEL: 1}, "hand", 0.0, "", "seen")
	# Уютные блоки (двор у Большого дерева, ADR-012): домик на дереве хочется достроить, а
	# свой — сложить такой же. Доски — из бревна; из доски — четыре задние стенки (как обшивка
	# из панели); черепица — из глины. Стенка и черепица видны, когда доски уже были в рюкзаке:
	# новичку с глиной из стартового набора лишняя строка ни к чему.
	_recipe(IDs.I.PLANKS, 2, {IDs.I.LOG: 1}, "hand", 0.0, "", "seen")
	_recipe(IDs.I.PLANK_WALL, 4, {IDs.I.PLANKS: 1}, "hand", 0.0, "", "planks")
	_recipe(IDs.I.ROOF, 2, {IDs.I.CLAY: 2}, "hand", 0.0, "", "planks")
	# Блоки самого дерева: кора — с бревна, дупло — из коры, листва — из цветов с куста,
	# фонарик гирлянды — фонарь с цветком. Строка появляется, когда такой блок уже побывал в
	# рюкзаке: сняли с Большого дерева — узнали, как сделать ещё. Дерево одно, а своё дерево
	# с домиком хочется сложить и вдали от лагеря.
	_recipe(IDs.I.BARK, 2, {IDs.I.LOG: 1}, "hand", 0.0, "", "own")
	_recipe(IDs.I.BARK_HOLLOW, 4, {IDs.I.BARK: 1}, "hand", 0.0, "", "own")
	_recipe(IDs.I.FOLIAGE, 2, {IDs.I.FLOWER: 1}, "hand", 0.0, "", "own")
	_recipe(IDs.I.GARLAND, 1, {IDs.I.LAMP: 1, IDs.I.FLOWER: 1}, "hand", 0.0, "", "own")
	# Фейерверк (элитры набирают высоту): уголь — порох, цветок — краска искр.
	# Виден, когда в рюкзаке побывали элитры: без крыльев это только салют.
	_recipe(IDs.I.FIREWORK, Balance.FIREWORK_CRAFT_OUT,
			{IDs.I.COAL: 1, IDs.I.FLOWER: 1}, "hand", 0.0, "", "elytra")
	# Логика на лучах (docs/logic.md): первые схемы видны, когда в руках побывала горелка или
	# зеркало — луч уже знаком. Дешёвая: кодовый замок строят из пяти-шести блоков.
	_recipe(IDs.I.EMBER, 1, {IDs.I.COAL: 3, IDs.I.GLASS: 1, IDs.I.COPPER_INGOT: 1}, "hand", 0.0, "", "light")
	_recipe(IDs.I.COLOR_GLASS, 2, {IDs.I.GLASS: 2, IDs.I.FLOWER: 1}, "hand", 0.0, "", "light")
	_recipe(IDs.I.SHUTTER, 1, {IDs.I.COPPER_INGOT: 2, IDs.I.GLASS: 1}, "hand", 0.0, "", "control")
	_recipe(IDs.I.LEVER, 1, {IDs.I.STONE: 2, IDs.I.COPPER_INGOT: 1}, "hand", 0.0, "", "light")
	_recipe(IDs.I.BUTTON, 2, {IDs.I.STONE: 1, IDs.I.COPPER_INGOT: 1}, "hand", 0.0, "", "light")
	_recipe(IDs.I.LIGHT_DOOR, 2, {IDs.I.LOG: 2, IDs.I.GLASS: 1, IDs.I.COPPER_INGOT: 1}, "hand", 0.0, "", "light")
	# Горнолыжный курорт (docs/ski.md): видно, как только в руках побывал снег (или сам
	# предмет), а в снежном мире — сразу. Из снега — ещё и лёд: скользкая дорожка.
	_recipe(IDs.I.SHAPER, 1, {IDs.I.IRON_INGOT: 1, IDs.I.LOG: 1}, "hand", 0.0, "", "snow")
	_recipe(IDs.I.SLED, 1, {IDs.I.LOG: 4, IDs.I.IRON_INGOT: 1}, "hand", 0.0, "", "snow")
	_recipe(IDs.I.SKIS, 1, {IDs.I.LOG: 4, IDs.I.COPPER_INGOT: 1}, "hand", 0.0, "", "snow")
	_recipe(IDs.I.SNOWBOARD, 1, {IDs.I.LOG: 3, IDs.I.COPPER_INGOT: 1, IDs.I.IRON_INGOT: 1}, "hand", 0.0, "", "snow")
	_recipe(IDs.I.ICE, 1, {IDs.I.SNOW: 4}, "hand", 0.0, "", "snow")
	# Канатка (docs/ski.md, пакет 2): видна, как только в рюкзаке побывал железный слиток.
	# Нужна не только на горе: вертикальный канат — лифт в шахту или на башню.
	_recipe(IDs.I.PYLON, 1, {IDs.I.IRON_INGOT: 1, IDs.I.LOG: 3}, "hand", 0.0, "", "iron")
	_recipe(IDs.I.CABLE, 2, {IDs.I.IRON_INGOT: 1, IDs.I.COPPER_INGOT: 1}, "hand", 0.0, "", "iron")
	_recipe(IDs.I.GONDOLA, 1, {IDs.I.IRON_INGOT: 2, IDs.I.LOG: 2, IDs.I.GLASS: 1}, "hand", 0.0, "", "iron")
	# Курорт: табло и прокат — со снегом в рюкзаке или в снежном мире.
	_recipe(IDs.I.SCOREBOARD, 1, {IDs.I.GLASS: 2, IDs.I.COPPER_INGOT: 2, IDs.I.CRYSTAL: 1}, "hand", 0.0, "", "snow")
	_recipe(IDs.I.SKI_RENTAL, 1, {IDs.I.LOG: 6, IDs.I.IRON_INGOT: 1}, "hand", 0.0, "", "snow")
	# Логика, пакет 2: видна вместе с первым набором («light»). Дешёвая — схемы из многих блоков.
	_recipe(IDs.I.PLATE, 2, {IDs.I.STONE: 2, IDs.I.COPPER_INGOT: 1}, "hand", 0.0, "", "control")
	_recipe(IDs.I.SENSOR, 1, {IDs.I.GLASS: 1, IDs.I.COPPER_INGOT: 1, IDs.I.STONE: 1}, "hand", 0.0, "", "sense")
	_recipe(IDs.I.SIGNAL_LAMP, 2, {IDs.I.GLASS: 1, IDs.I.COPPER_INGOT: 1}, "hand", 0.0, "", "light")
	_recipe(IDs.I.PIANO, 1, {IDs.I.LOG: 2, IDs.I.COPPER_INGOT: 1, IDs.I.GLASS: 1}, "hand", 0.0, "", "control")
	_recipe(IDs.I.LAUNCHER, 1, {IDs.I.COPPER_INGOT: 2, IDs.I.COAL: 2, IDs.I.FLOWER: 1}, "hand", 0.0, "", "automation")
	# Логика, пакет 3: память и время. Задержки нужны цепочкой (мелодия) — по две.
	_recipe(IDs.I.LATCH, 1, {IDs.I.COPPER_INGOT: 1, IDs.I.GLASS: 1, IDs.I.COAL: 1}, "hand", 0.0, "", "automation")
	_recipe(IDs.I.DELAY, 2, {IDs.I.COPPER_INGOT: 1, IDs.I.LOG: 1, IDs.I.STONE: 1}, "hand", 0.0, "", "control")
	_recipe(IDs.I.BLINKER, 1, {IDs.I.COPPER_INGOT: 1, IDs.I.GLASS: 1, IDs.I.CRYSTAL: 1}, "hand", 0.0, "", "control")
	_recipe(IDs.I.DISPENSER, 1, {IDs.I.IRON_INGOT: 1, IDs.I.COPPER_INGOT: 1, IDs.I.LOG: 2}, "hand", 0.0, "", "automation")
	# Нейрон (пакет 4): медь — «провода», стекло — глазок, кристалл — «память» весов. Поздний
	# «чип»: первый дарит Звездочёт за кодовый замок, рецепт — когда чип побывал в руках.
	_recipe(IDs.I.NEURON, 1, {IDs.I.COPPER_INGOT: 2, IDs.I.GLASS: 1, IDs.I.CRYSTAL: 1}, "hand", 0.0, "", "chip")
	# Ручной червь (docs/worms.md): строки появляются, когда герой впервые встретил червя
	# (WormPets.introduce помечает нору виденной). Дёшево: главное — приручить и кормить.
	_recipe(IDs.I.WORM_BURROW, 1, {IDs.I.LOG: 4, IDs.I.CLAY: 6}, "hand", 0.0, "", "worm")
	_recipe(IDs.I.WORM_FEEDER, 1, {IDs.I.LOG: 3, IDs.I.STONE: 2}, "hand", 0.0, "", "worm")
	_recipe(IDs.I.REQUEST_BOX, 1, {IDs.I.LOG: 4, IDs.I.COPPER_INGOT: 1}, "hand", 0.0, "", "worm")
	# Снаряжение червя: строки появляются с первой чешуйкой. Зуб — подросшему червю
	# (20 рейсов), бур — взрослому (60): к этому сроку чешуек как раз хватает.
	_recipe(IDs.I.WORM_TOOTH, 1, {IDs.I.IRON_INGOT: 8, IDs.I.WORM_SCALE: 1}, "hand", 0.0, "", "scale")
	_recipe(IDs.I.WORM_DRILL, 1, {IDs.I.CRYSTAL: 10, IDs.I.IRON_INGOT: 4, IDs.I.WORM_SCALE: 3}, "hand", 0.0, "", "scale")
	# Хозяйство (docs/workers.md): строки появляются, когда герой расколдовал первого
	# котика-ниндзя (NinjaCat помечает корзину виденной). Дёшево: платят тут не за
	# постройку, а рыбкой работнику каждую смену.
	_recipe(IDs.I.WORK_BASKET, 1, {IDs.I.LOG: 2, IDs.I.FLOWER: 3}, "hand", 0.0, "", "worker")
	_recipe(IDs.I.WORK_CART, 1, {IDs.I.LOG: 5, IDs.I.COPPER_INGOT: 1, IDs.I.IRON_INGOT: 1}, "hand", 0.0, "", "worker")
	_recipe(IDs.I.FISH_PAIL, 1, {IDs.I.COPPER_INGOT: 2, IDs.I.IRON_INGOT: 1}, "hand", 0.0, "", "worker")
	# Верстак: столешница из брёвен, тиски и молоток из железа.
	_recipe(IDs.I.WORKBENCH, 1, {IDs.I.LOG: 4, IDs.I.IRON_INGOT: 2}, "hand", 0.0, "", "worker")
	# Пост сторожа: столб из брёвен, фонарь и медный колокольчик.
	_recipe(IDs.I.GUARD_POST, 1, {IDs.I.LOG: 3, IDs.I.LAMP: 1, IDs.I.COPPER_INGOT: 1}, "hand", 0.0, "", "worker")
	# Прилавок: строка появляется, когда герой выполнил первое задание жителя — горожане
	# его узнали и станут заходить за покупками. Дёшево: платят тут не за постройку, а
	# товаром и вниманием.
	_recipe(IDs.I.STALL, 1, {IDs.I.LOG: 6, IDs.I.FLOWER: 2}, "hand", 0.0, "", "stall")
	# Удочка: удилище из брёвен, крючок из меди. Строка появляется с первым медным слитком
	# (или когда удочка уже была в руках): рыбачить можно и без работников.
	_recipe(IDs.I.WORK_ROD, 1, {IDs.I.LOG: 3, IDs.I.COPPER_INGOT: 1}, "hand", 0.0, "", "copper")
	# Ведро — два медных слитка; бочка — клёпки из брёвен и железный обруч.
	_recipe(IDs.I.BUCKET, 1, {IDs.I.COPPER_INGOT: 2}, "hand", 0.0, "", "copper")
	# Склянки (#1058): из стекла лапками, две на кусок. Строка — со стеклом в рюкзаке.
	_recipe(IDs.I.FLASK, Balance.FLASK_OUT, {IDs.I.GLASS: 1}, "hand", 0.0, "", "seen")
	_recipe(IDs.I.RAIN_BARREL, 1, {IDs.I.LOG: 6, IDs.I.IRON_INGOT: 1}, "hand", 0.0, "", "iron")
	# Почтовая площадка: строка появляется, когда в руках побывал прилавок — кто торгует с
	# соседями, тому пора торговать с другими краями.
	_recipe(IDs.I.MAIL_PAD, 1, {IDs.I.IRON_INGOT: 4, IDs.I.COPPER_INGOT: 2, IDs.I.GLASS: 2}, "hand", 0.0, "", "mail")
	_recipe(IDs.I.PANEL, Balance.SPORE_BED_PANEL_OUT,
			{IDs.I.SPORE_FIBER: Balance.SPORE_BED_PANEL_IN}, "hand", 0.0, "", "seen")
	# Резина (docs/rubber.md): сок каучука с серой — вулканизация. Строка появляется, когда в
	# рюкзаке побывал сок или сера. В конец списка: номера прежних рецептов не съезжают.
	_recipe(IDs.I.RUBBER, Balance.RUBBER_CRAFT_OUT,
			{IDs.I.LATEX: Balance.RUBBER_CRAFT_LATEX, IDs.I.SULFUR: 1}, "hand", 0.0, "", "seen")
	# Пирог своими лапами (docs/cats.md): мука — колоски, растёртые лапками (строка появляется
	# с первым колоском); печка — свод из глины на каменном поду (строка — когда в рюкзаке
	# побывали колосок, мука, яйцо или пирог: новичку, который ещё ничего не печёт, она не
	# нужна). Сам пирог — не рецепт рюкзака: его печёт печка (Oven, печь пекарни).
	_recipe(IDs.I.FLOUR, 1, {IDs.I.WHEAT: Balance.FLOUR_WHEAT}, "hand", 0.0, "", "seen")
	_recipe(IDs.I.OVEN, 1, {IDs.I.CLAY: 8, IDs.I.STONE: 4}, "hand", 0.0, "", "bake")
	# Кирка-коготь (docs/cats.md): клюв из трёх слитков на рукояти из двух брёвен — строка
	# появляется с первым медным слитком. Дальше кирку улучшают: медная и железные слитки —
	# железная, железная и кристаллы — кристальная. Старая уходит в новую — в рюкзаке всегда
	# одна. Следующую ступень показывает сама кирка, даже если руда нашлась раньше.
	_recipe(IDs.I.CLAW_PICK, 1, {IDs.I.COPPER_INGOT: 3, IDs.I.LOG: 2}, "hand", 0.0, "", "copper")
	_recipe(IDs.I.CLAW_PICK_IRON, 1, {IDs.I.CLAW_PICK: 1, IDs.I.IRON_INGOT: 3}, "hand", 0.0, "", "copper_pick")
	_recipe(IDs.I.CLAW_PICK_CRYSTAL, 1, {IDs.I.CLAW_PICK_IRON: 1, IDs.I.CRYSTAL: 3}, "hand", 0.0, "", "iron_pick")
	# Ящик заказа: ящик из брёвен и железная табличка с числом. Строка появляется вместе с
	# рабочими местами — после первого расколдованного котика. В конец списка: номера прежних
	# рецептов не съезжают.
	_recipe(IDs.I.ORDER_BOX, 1, {IDs.I.LOG: 4, IDs.I.IRON_INGOT: 1}, "hand", 0.0, "", "worker")
	# Счётчик (логика, набор 5): медь — «провода», стекло — табло, уголь — как у защёлки: внутри он и
	# есть несколько защёлок. Виден после знакомства с автоматикой. В конец списка: номера
	# прежних рецептов не съезжают.
	_recipe(IDs.I.COUNTER, 1, {IDs.I.COPPER_INGOT: 2, IDs.I.GLASS: 1, IDs.I.COAL: 1}, "hand", 0.0, "", "automation")
	# Пенёк лесоруба: колода из брёвен и топор — два железных слитка. Строка появляется вместе с
	# рабочими местами — после первого расколдованного котика. В конец списка: номера прежних
	# рецептов не съезжают.
	_recipe(IDs.I.WORK_LUMBER, 1, {IDs.I.LOG: 3, IDs.I.IRON_INGOT: 2}, "hand", 0.0, "", "worker")
	# Пульт заводного котика (ADR-008 § 5): медь — лента и провода, железо — сам котик, стекло — экран,
	# кристалл — «завод». Открывается после автоматики. Для этого не нужно ждать ни
	# жителя, ни хозяйства. В конец списка: номера прежних рецептов не съезжают.
	_recipe(IDs.I.CLOCKWORK, 1, {IDs.I.COPPER_INGOT: 2, IDs.I.IRON_INGOT: 1, IDs.I.GLASS: 1, IDs.I.CRYSTAL: 1},
			"hand", 0.0, "", "automation")
	# Росток света (ADR-018 § 4, docs/light-flower.md): два цветка с куста и фонарь. Строка
	# появляется, когда в лапах побывала горелка или зеркало: без луча росток не растёт.
	_recipe(IDs.I.LIGHT_BUD, 1, {IDs.I.FLOWER: 2, IDs.I.LAMP: 1}, "hand", 0.0, "", "light")
	# Фонарик-цветок: фонарь и стекло. Строка появляется, когда в лапах побывал лепесток
	# цветка света: без лепестка фонарик не светит.
	_recipe(IDs.I.FLOWER_LAMP, 1, {IDs.I.LAMP: 1, IDs.I.GLASS: 1}, "hand", 0.0, "", "petal")
	# Мячик (ADR-022): слепить из резинового блока лапками. Строка появляется, когда в рюкзаке
	# побывала резина. В конец списка: номера прежних рецептов не съезжают.
	_recipe(IDs.I.BALL, 1, {IDs.I.RUBBER: 1}, "hand", 0.0, "", "seen")
	# Ворота (ADR-022, этап 2): рама из досок и резиновый блок на сетку. Строка появляется,
	# когда нашлась резина или уже есть мячик. В конец списка — как мячик.
	_recipe(IDs.I.GOAL, 1, {IDs.I.PLANKS: 3, IDs.I.RUBBER: 1}, "hand", 0.0, "", "football")
	# Котёл (ADR-029): медный, на каменных ножках. Строка появляется с первым медным слитком.
	# Зелье — не рецепт рюкзака: его варит котёл по секретному рецепту мира (Brew). В конец
	# списка: номера прежних рецептов не съезжают.
	_recipe(IDs.I.CAULDRON, 1, {IDs.I.COPPER_INGOT: 3, IDs.I.STONE: 2}, "hand", 0.0, "", "copper")
	# Элитры из перьев (ADR-025, § 10): по лору крылья шили из перьев ночных птиц — дюжина перьев,
	# лапками. Строка появляется с первым пером: копить перья или летать на них, герой решает
	# сам. В конец списка: номера прежних рецептов не съезжают.
	_recipe(IDs.I.ELYTRA, 1, {IDs.I.FEATHER: Balance.ELYTRA_FEATHERS}, "hand", 0.0, "", "seen")
	# Склянки зелий для розыгрыша (ADR-029 § 19): зелье края перелить в пустую склянку, лапками.
	# Строка появляется с самим зельем в рюкзаке ("potion"), а не с пустой склянкой: зелья, которого
	# герой ещё не варил, список не выдаёт. В конец списка: номера прежних рецептов не съезжают.
	for potion in Brew.FLASK_POTIONS:
		_recipe(Brew.flask_of(int(potion)), 1, {int(potion): 1, IDs.I.FLASK: 1}, "hand", 0.0, "", "potion")
	# Сачок (#1210, ADR-025 § 11): палка из брёвен и сетка, сплетённая из колосьев. Строка
	# появляется с колоском или пером в рюкзаке ("net"). В конец списка: номера прежних
	# рецептов не съезжают.
	_recipe(IDs.I.NET, 1, {IDs.I.LOG: Balance.NET_LOGS, IDs.I.WHEAT: Balance.NET_WHEAT}, "hand", 0.0, "", "net")
	# Фонарик-светлячок (#1229): фонарь (светокристалл) в медном корпусе. Строка появляется, когда в
	# рюкзаке побывал фонарь (или сам фонарик). В конец списка: номера прежних рецептов не съезжают.
	_recipe(IDs.I.FLASHLIGHT, 1, {IDs.I.LAMP: Balance.FLASHLIGHT_LAMPS, IDs.I.COPPER_INGOT: Balance.FLASHLIGHT_COPPER},
			"hand", 0.0, "", "lamp")
	# Баскетбол (ADR-022, этап 7, #1533): мяч — из двух резиновых блоков (он крупнее мячика), кольцо —
	# щит из досок, стойка и обод из железа. Резины в кольце нет нарочно: доски и железо хозяйство
	# делает само в любом краю, а каучук растёт не везде (ревизия экономики, «Хозяйство делает само»).
	# Строки появляются, как у ворот: когда нашлась резина — без мяча кольцо ни к чему. В конец
	# списка: номера прежних рецептов не съезжают.
	_recipe(IDs.I.BASKETBALL, 1, {IDs.I.RUBBER: 2}, "hand", 0.0, "", "football")
	_recipe(IDs.I.HOOP, 1, {IDs.I.PLANKS: 2, IDs.I.IRON_INGOT: 1}, "hand", 0.0, "", "football")
	# Взрывы (ADR-035, #1527). Динамит: сера и уголь — порох, кристалл — запал. Входов три, не
	# больше: подсказка «как добыть» под рецептом бомбы — одна строка в 60 знаков на любом языке.
	# Строка появляется, когда в рюкзаке побывала сера ("blast"). Атомная бомба: связка динамита
	# (BOMB_DYNAMITE) в железной обвязке и кристаллы; строка — когда
	# побывал динамит ("bomb"). В конец списка: номера прежних рецептов не съезжают.
	_recipe(IDs.I.DYNAMITE, 1, {IDs.I.SULFUR: Balance.DYNAMITE_SULFUR, IDs.I.COAL: Balance.DYNAMITE_COAL,
			IDs.I.CRYSTAL: Balance.DYNAMITE_CRYSTAL}, "hand", 0.0, "", "blast")
	_recipe(IDs.I.ATOM_BOMB, 1, {IDs.I.DYNAMITE: Balance.BOMB_DYNAMITE, IDs.I.IRON_INGOT: Balance.BOMB_IRON,
			IDs.I.CRYSTAL: Balance.BOMB_CRYSTAL}, "hand", 0.0, "", "bomb")
	# Экран (docs/logic.md): слово — это пять-десять штук, поэтому дёшево и сразу парой.
	_recipe(IDs.I.SCREEN, 2, {IDs.I.COPPER_INGOT: 1, IDs.I.GLASS: 2}, "hand", 0.0, "", "automation")
	# Постамент памятника дешёвый: главное в памятнике — рыбки (Balance.STATUE_COST).
	_recipe(IDs.I.STATUE, 1, {IDs.I.STONE: 8, IDs.I.COPPER_INGOT: 2}, "hand", 0.0, "", "copper")
	# «Расколдунчик» (ADR-029 § 24): четыре строки, видна одна и только заколдованному — та, чью породу
	# игра выбрала для него (Player.cure_item).
	for rock in PotionMix.CURES:
		_recipe(IDs.I.CURE_CANDY, 1, {rock: Balance.CURE_PARTS}, "hand", 0.0, "", "cure")
	# Фабрика снята (#170): плавильня, верстак, пластины, микросхемы, ТЭЦ,
	# панели, буры, ленты, шлюз и блоки больше не крафтятся. Id остаются.


func recipes_for(station: String) -> Array:
	var out: Array = []
	for r in recipes:
		if String(r["station"]) == station:
			out.append(r)
	return out


## Достаточно любой находки из строки. Один и тот же список нужен рюкзаку,
## журналу и проверке крафта на хосте. Купленная или полученная от друга вещь
## тоже считается. Историю хранит Inventory, расходовать находку не нужно.
##
## К лучам ведут две дороги: горелка с зеркалом и хозяйство. Копилка открывает огонёк и датчик
## («light» и «sense»), датчик — всё остальное: ребёнок 23.12.2026 завёл три удочки и ящик заказа, а
## рецептов для схемы «Пруд дышит», которую советует сама удочка, у него не было.
const REVEAL_ITEMS: Dictionary = {
	"light": [IDs.I.BURNER, IDs.I.MIRROR, IDs.I.FISH_PAIL],
	"sense": [IDs.I.LEVER, IDs.I.BUTTON, IDs.I.LIGHT_DOOR, IDs.I.SIGNAL_LAMP, IDs.I.FISH_PAIL],
	"control": [IDs.I.LEVER, IDs.I.BUTTON, IDs.I.LIGHT_DOOR, IDs.I.SIGNAL_LAMP, IDs.I.SENSOR],
	"automation": [IDs.I.PLATE, IDs.I.SENSOR, IDs.I.SHUTTER, IDs.I.PIANO, IDs.I.DELAY, IDs.I.BLINKER, IDs.I.NEURON],
	"copper_pick": [IDs.I.CLAW_PICK],
	"iron_pick": [IDs.I.CLAW_PICK_IRON],
	"football": [IDs.I.RUBBER, IDs.I.BALL],
	"lamp": [IDs.I.LAMP],
	"net": [IDs.I.WHEAT, IDs.I.FEATHER],
	"iron": [IDs.I.IRON_INGOT],
	"copper": [IDs.I.COPPER_INGOT],
	"scale": [IDs.I.WORM_SCALE],
	"mail": [IDs.I.STALL],
	"planks": [IDs.I.PLANKS],
	"blast": [IDs.I.SULFUR],
	"bomb": [IDs.I.DYNAMITE],
}


## Виден ли рецепт герою who (null — свой). Чертёж (#169) и подбор (#171):
## закрытое панель не рисует.
func recipe_unlocked(r: Dictionary, who = null) -> bool:
	var out_id: int = int(r.get("out", -1))
	if String(r.get("reveal", "")) == "cure":   # «Расколдунчик»: только заколдованному, из его породы
		var hero: Node = who if who != null else Game.local_player
		return hero != null and is_instance_valid(hero) and hero.cursed() and r["in"].has(hero.cure_item)
	# Первый урожай открывает автоматизацию мастерской. Старые чертежи
	# пресса также действуют, в том числе у вернувшегося игрока.
	if out_id == IDs.I.PRESS and not Game.in_mission() and _seen_now(IDs.I.SPORE_FIBER, who):
		return true
	if Game.blueprint_name(out_id) != "" and not Game.has_blueprint(out_id):
		return false
	if String(r.get("reveal", "")) == "seen" and not _ingredient_seen(r, who):
		return false
	# Склянка зелья (ADR-029 § 19): строка появляется, когда в лапах побывало само зелье.
	if String(r.get("reveal", "")) == "potion" and not _seen_now(Brew.flask_potion(out_id), who) \
			and not _seen_now(out_id, who):
		return false
	var reveal: String = String(r.get("reveal", ""))
	if REVEAL_ITEMS.has(reveal):
		if _seen_now(out_id, who):
			return true
		for key in REVEAL_ITEMS[reveal]:
			if _seen_now(int(key), who):
				return true
		return false
	# Фонарик-цветок: строка появляется, когда в лапах побывал любой лепесток цветка света
	# (или сам фонарик).
	if String(r.get("reveal", "")) == "petal" and not _seen_now(out_id, who) and not _petal_seen(who):
		return false
	# Горнолыжный курорт: строка появляется со снегом в руках или в снежном мире.
	if String(r.get("reveal", "")) == "snow" and World.biome != "snow" and not _seen_now(IDs.I.SNOW, who) \
			and not _seen_now(out_id, who):
		return false
	# Чип «Нейрон»: строка появляется, когда чип уже побывал в руках (награда Звездочёта).
	if String(r.get("reveal", "")) == "chip" and not _seen_now(out_id, who):
		return false
	# Ручной червь: строки норы, кормушки и ящика — после первой встречи с червём (или
	# когда сама постройка уже была в руках).
	if String(r.get("reveal", "")) == "worm" and not _seen_now(IDs.I.WORM_BURROW, who) \
			and not _seen_now(out_id, who):
		return false
	# Хозяйство: корзина, тележка и копилка — после первого расколдованного котика-ниндзя
	# (или когда сама постройка уже была в руках).
	if String(r.get("reveal", "")) == "worker" and not _seen_now(IDs.I.WORK_BASKET, who) \
			and not _seen_now(out_id, who):
		return false
	# Прилавок: после первого выполненного задания жителя (деревня общая для команды) или
	# когда прилавок уже был в руках.
	if String(r.get("reveal", "")) == "stall" and not _village_known() and not _seen_now(out_id, who):
		return false
	# Фейерверк: строка появляется вместе с элитрами (или когда фейерверк уже был в руках).
	if String(r.get("reveal", "")) == "elytra" and not _seen_now(IDs.I.ELYTRA, who) \
			and not _seen_now(out_id, who):
		return false
	# Блоки Большого дерева (кора, дупло, листва, гирлянда): когда сам блок побывал в рюкзаке.
	if String(r.get("reveal", "")) == "own" and not _seen_now(out_id, who):
		return false
	# Печка: строка появляется, когда в рюкзаке побывало что-то пирожное — колосок, мука,
	# яйцо или сам пирог (или когда печка уже была в руках).
	if String(r.get("reveal", "")) == "bake" and not _seen_now(out_id, who):
		var baking: bool = false
		for id in BAKE_SIGNS:
			baking = baking or _seen_now(int(id), who)
		if not baking:
			return false
	return true


## Что открывает строку печки в списке рецептов (reveal "bake"): припасы и любая выпечка.
const BAKE_SIGNS: Array = [IDs.I.WHEAT, IDs.I.FLOUR, IDs.I.EGG, IDs.I.PIE, IDs.I.BREAD, IDs.I.APPLE_PIE, IDs.I.COOKIE,
		IDs.I.MILK, IDs.I.PANCAKE]


## Выполнено ли хоть одно задание жителя Мурграда (Game.village: [[уровень, принесено], …]).
func _village_known() -> bool:
	var game = get_node_or_null("/root/Game")
	if game == null:
		return false
	for e in game.get("village"):
		if e is Array and (e as Array).size() > 0 and int(e[0]) > 0:
			return true
	return false


## Хоть один вход рецепта уже попадался в рюкзак who (null — свой герой).
func _ingredient_seen(r: Dictionary, who = null) -> bool:
	var inv = _inv_of(who)
	if inv == null:
		return false
	for id in r["in"].keys():
		if bool(inv.call("has_seen", int(id))):
			return true
	return false


func _inv_of(who):
	var p = who
	if p == null:
		p = get_node_or_null("/root/Game").get("player") if get_node_or_null("/root/Game") != null else null
	if p == null or not is_instance_valid(p):
		return null
	var inv = p.get("inv")
	if inv == null or not inv.has_method("has_seen"):
		return null
	return inv


## Любая из каких находок открывает рецепт r ([] — открывает не находка: событие, чертёж, сам предмет).
## Снег, припасы печки и лепестки раньше открывали строки молча: «Теперь можно сделать» о них не говорило.
## И хозяйство: первый расколдованный котик отмечает корзину (NinjaCat._free_cat) — с ней открыты ещё шесть
## строк. А сваренное зелье открывает свою склянку.
func _reveal_keys(r: Dictionary) -> Array:
	var reveal: String = String(r.get("reveal", ""))
	match reveal:
		"seen":
			return (r["in"] as Dictionary).keys()
		"bake":
			return BAKE_SIGNS
		"snow":
			return [] if World.biome == "snow" else [IDs.I.SNOW]   # в «Снеге» они открыты и так
		"petal":
			return range(IDs.I.PETAL_R, IDs.I.PETAL_W + 1) + [IDs.I.PETAL_RAINBOW]
		"worker":
			return [IDs.I.WORK_BASKET]
		"potion":
			return [Brew.flask_potion(int(r["out"]))]
	return REVEAL_ITEMS.get(reveal, [])


## Какие строки добавятся при первой находке id. Вызывается и до находки
## (подсказка рецепта), и из item_first_seen, когда сам id уже отмечен.
func recipes_opened_by(id: int, who = null) -> Array:
	var out: Array = []
	for r in recipes:
		var reveal: String = String(r.get("reveal", ""))
		var keys: Array = _reveal_keys(r)
		if not keys.has(id):
			continue
		var product: int = int(r["out"])
		# Корзину котик-ниндзя отмечает сам: в рюкзаке её ещё не было, и строка о ней — новость.
		if reveal != "seen" and _seen_now(product, who) and not (reveal == "worker" and product == id):
			continue
		if Game.blueprint_name(product) != "" and not Game.has_blueprint(product):
			continue
		var fresh: bool = true
		for k in keys:
			if int(k) != id and _seen_now(int(k), who):
				fresh = false
				break
		if fresh:
			out.append(r)
	return out


func _seen_now(id: int, who = null) -> bool:
	var inv = _inv_of(who)
	if inv == null:
		return false
	return bool(inv.call("has_seen", id))


## Побывал ли в лапах героя who хоть один лепесток цветка света.
func _petal_seen(who = null) -> bool:
	for id in range(IDs.I.PETAL_R, IDs.I.PETAL_W + 1):
		if _seen_now(id, who):
			return true
	return _seen_now(IDs.I.PETAL_RAINBOW, who)


func find_recipe_for(item_id: int) -> Dictionary:
	for r in recipes:
		if int(r["out"]) == item_id:
			return r
	return {}


# ---------------------------------------------------------------- ТЕКСТУРЫ
# ADR-003 (#103, волна V1): палитра и тайлы концепта A «Споровый луг» +
# кобальтово-синее железо из концепта B. Образец — tools/style_concepts.gd
# (концепт spore) и docs/adr/img/0003/spore_*.png.
#
# Всё квадратное: тайл 16×16, твёрдые тайлы непрозрачны целиком; кромки,
# лишайник и гифы рисуются только ВНУТРИ квадрата.
#
# Атлас: у тайла породы VARIANTS клеток — BIOMES биомов × TEX_ALTS фактур ×
# 16 масок открытых сторон (1 верх, 2 право, 4 низ, 8 лево). У металла базы
# и лавы — 2 клетки (верх открыт или нет), у воды — высота столба в пикселях.
# Какую клетку показать, решает World.cell_atlas() по соседям и глубине:
# id тайла, сохранение и сеть от вариантов не зависят (ADR-003 § 8).

## Настил мастерской (тайл STEEL): шов досок и медный гвоздик. Ушко терминала изнутри.
const PLANK_SEAM: Color = Color("#8E5A3A")
const PLANK_NAIL: Color = Color("#C98A4B")
const TERMINAL_EAR: Color = Color("#F2A8B8")
const TERMINAL_BACK: Color = Color("#4A4650")

## Палитра: PAL.spore из tools/style_concepts.gd, железо — из PAL.reef.
const PAL: Dictionary = {
	# поверхность: глина, лишайник
	"s_base": Color("#B58A72"), "s_dark": Color("#94685A"), "s_hi": Color("#CDA48A"),
	"s_top": Color("#C9A445"), "s_top2": Color("#F2D27A"),
	# средние пещеры: фиолетовый камень, мицелий светится бирюзой
	"m_base": Color("#5D4A68"), "m_dark": Color("#3D3049"), "m_hi": Color("#7B6786"), "m_glow": Color("#7FE6D2"),
	# глубина у лавы: «плоть» планеты, жар трещин
	"d_base": Color("#6B3035"), "d_dark": Color("#461D25"), "d_hi": Color("#94474A"), "d_glow": Color("#FF9A5C"),
	"bed": Color("#241A22"),
	# руды (узор у каждой свой — ADR-003 § 3.2)
	"copper": Color("#F08C3C"), "copper_d": Color("#8E4220"),
	"iron": Color("#E2CDB2"), "iron_d": Color("#6E4C3A"),   # кремовое железо с рисунка детей
	"coal": Color("#1E1719"), "coal_hi": Color("#F4E6CF"),
	"crystal": Color("#6FF5E0"), "crystal_d": Color("#21807E"),
	"scrap": Color("#9A9E94"), "scrap_d": Color("#4E423C"),
	"sand": Color("#E2C79C"), "sand_d": Color("#C4A47A"), "sand_hi": Color("#F2DDB8"),
	"lava": Color("#FF7A2E"), "lava_hi": Color("#FFD86E"),
	"water": Color("#6FA7B0"), "water_hi": Color("#C4E6E0"),
	"water_top": Color("#93D4D1"), "water_deep": Color("#24538C"),
	# металл базы: кремовая эмаль, голубовато-серые рамы, жёлтая разметка
	"metal": Color("#E3DDCD"), "metal_d": Color("#A39E92"), "metal_hi": Color("#FFF8EA"),
	"frame": Color("#5E6B78"), "hazard": Color("#E3B341"),
	"screen": Color("#23353A"), "screen_hi": Color("#8CF0C8"),
	"bio": Color("#7FE6D2"), "bio_core": Color("#E8FFF8"),
	# флора: шляпки свечника, стебель
	"fl1": Color("#F2B8A0"), "fl1_d": Color("#C47E78"), "fl3": Color("#F4EBCF"),
	# флора V2: сиреневые пузыри пузырника и трутовиков
	"fl2": Color("#DCCDEA"), "fl2_d": Color("#A68FBC"),
	"interact": Color("#FFF1A8"), "danger": Color("#F0306A"),
	# Биом «Снег» (котолёт): снег, мёрзлая глина, лёд.
	"snow": Color("#F2F6FB"), "snow_d": Color("#C9D6E6"), "snow_hi": Color("#FFFFFF"), "snow_blue": Color("#A9C6E8"),
	"frost": Color("#B9C2D0"), "frost_d": Color("#8C97AA"), "frost_hi": Color("#DCE4EE"),
	"ice": Color("#BFE6F5"), "ice_d": Color("#86C2DE"), "ice_hi": Color("#F2FCFF"),
	# Биом «Грибной лес»: сиреневая земля, мицелий поверху (светится бирюзой m_glow),
	# красная шляпка с белыми пятнами (белое ночью светится — Emission).
	"myc": Color("#6E5680"), "myc_d": Color("#4A3858"), "myc_hi": Color("#8E74A2"),
	"myc_top": Color("#9A72D0"), "myc_top2": Color("#C6A8F0"),
	"cap": Color("#E0483E"), "cap_d": Color("#A8302E"), "cap_hi": Color("#F47A62"), "cap_spot": Color("#FFF4EA"),
	# Резина (docs/rubber.md): графитовый блок с протектором и глянцем по верху; сера — лимонные
	# кристаллы (ΔE с остальными рудами при дейтеранопии ≥ 20 — автотест «V1»).
	"rubber": Color("#3C3846"), "rubber_d": Color("#25222C"), "rubber_hi": Color("#5E5A6A"),
	"rubber_gloss": Color("#A9A4B8"),
	"sulfur": Color("#FFE23A"), "sulfur_d": Color("#9A7A12"), "sulfur_hi": Color("#FFF8B8"),
	# Город котиков: брусчатка мостовой (сиреневато-серый камень) и плотная земля под ней.
	"pave": Color("#B9B2C8"), "pave_d": Color("#8A8399"), "pave_hi": Color("#DDD8E8"), "pave_gap": Color("#5F586E"),
	"c_base": Color("#A7867C"), "c_dark": Color("#84655F"), "c_hi": Color("#C2A093"),
	# Ёлочный лес (#1245): тёмная лесная земля, поверху — мох с опавшей хвоей.
	"f_base": Color("#6A4E3A"), "f_dark": Color("#46322A"), "f_hi": Color("#8A6A4C"),
	"f_moss": Color("#4E8A3E"), "f_moss2": Color("#86B65A"), "f_moss_d": Color("#2E5A30"),
	"f_needle": Color("#A8743E"), "f_needle2": Color("#D09A58"),
	# Костяной край (#1263): сухая охристая земля в трещинах, поверху — выгоревшая трава; кости —
	# слоновая кость с тёмным контуром (узор кости, а не самородок: с железом не спутать).
	"b_base": Color("#C08A58"), "b_dark": Color("#8E5E3A"), "b_hi": Color("#DCAA72"),
	"b_grass": Color("#C8B060"), "b_grass2": Color("#E8D48A"), "b_crack": Color("#6E4428"),
	"bone": Color("#EDE2C8"), "bone_d": Color("#B8A47E"), "bone_hi": Color("#FFFCF0"), "bone_out": Color("#4A3424"),
	# Обсидиан (#1286): чёрное вулканическое стекло с фиолетовым отблеском — грани, излом, блик.
	"obs": Color("#22182E"), "obs_d": Color("#130D1B"), "obs_deep": Color("#0B0710"), "obs_facet": Color("#2E2140"),
	"obs_hi": Color("#4A3868"), "obs_glint": Color("#9C84D8"), "obs_spark": Color("#E4D8FF"),
	# Атомное стекло (ADR-035): травянисто-зелёное стекло с нижнего края следа — пузырьки, натёки, блик.
	"atom": Color("#7BD84A"), "atom_d": Color("#3F8F2E"), "atom_deep": Color("#27601F"),
	"atom_hi": Color("#C9F58A"), "atom_spark": Color("#F6FFD8"),
}

enum VK { ONE, TOP, NAT, FLORA, WATER }
## Вода (#1542): номер варианта — высота водяного столба от низа тайла
## до поверхности в пикселях. После четырёх клеток цвет больше не темнеет.
const WATER_DEPTH: int = 4
const WATER_PX: int = (WATER_DEPTH + 1) * TILE_SIZE
## 0 поверхность, 1 средние пещеры, 2 глубина у лавы, 3 — поверхность снежного мира (котолёт):
## снег вместо лишайника, мёрзлая глина, на открытом верху — снежная шапка; 4 — поверхность
## грибного леса: сиреневая земля и мицелий с бирюзовыми огоньками; 5 — улицы Города котиков:
## брусчатка вместо лишайника, под ней плотная земля (World.city_span — где город вымощен);
## 6 — поверхность Ёлочного леса: тёмная лесная земля, поверху мох с опавшей хвоей; 7 — поверхность
## Костяного края: сухая охристая земля в трещинах, поверху выгоревшая трава.
const BIOMES: int = 8
const BIO_PAVED: int = 5
const BIO_FOREST: int = 6
const BIO_BONES: int = 7
const TEX_ALTS: int = 4     ## фактур на биом: World выбирает по хэшу клетки — меньше повторов
const MASKS: int = 16
const VARIANTS: int = BIOMES * TEX_ALTS * MASKS

## id * VARIANTS + вариант -> клетка атласа. Вариант = ((биом * TEX_ALTS + фактура) << 4) | маска.
var atlas_var: Array = []
## Все занятые клетки атласа (World заводит под них тайлы TileSetAtlasSource).
var atlas_cells: Array = []


static func variant_index(bio: int, alt: int, mask: int) -> int:
	return ((bio * TEX_ALTS + alt) << 4) | mask


func pal(k: String) -> Color:
	return PAL[k]


## Сколько вариантов у тайла: порода — все 96, металл/жидкости — по верху, прочее — один.
func _tile_vkind(id: int) -> int:
	match id:
		IDs.T.STONE, IDs.T.DIRT, IDs.T.GRASS, IDs.T.SAND, IDs.T.SANDSTONE, IDs.T.MOSS, \
				IDs.T.COPPER_ORE, IDs.T.IRON_ORE, IDs.T.CRYSTAL_ORE, IDs.T.COAL_ORE, IDs.T.SCRAP_ORE, \
				IDs.T.SULFUR_ORE, IDs.T.FOSSIL:
			return VK.NAT
		IDs.T.WATER:
			return VK.WATER
		IDs.T.STEEL, IDs.T.PANEL, IDs.T.STEEL_WALL, IDs.T.LAVA, IDs.T.ICE, IDs.T.MUSH_CAP, \
				IDs.T.RUBBER:
			return VK.TOP
		IDs.T.TREE, IDs.T.LEAVES, IDs.T.BARK, IDs.T.FOLIAGE, IDs.T.GARLAND:
			return VK.FLORA
	return VK.ONE


## Биом, в котором тайл чаще всего встречается: его вариант — «лицо» тайла
## (atlas_of_tile: иконка галереи, проверка «каждый тайл нарисован»).
func _home_bio(id: int) -> int:
	match id:
		IDs.T.STONE, IDs.T.COPPER_ORE, IDs.T.IRON_ORE, IDs.T.COAL_ORE:
			return 1
		IDs.T.CRYSTAL_ORE, IDs.T.SULFUR_ORE:
			return 2
		IDs.T.FOSSIL:
			return BIO_BONES
	return 0


func _build_atlas() -> void:
	var counts: Dictionary = {VK.NAT: VARIANTS, VK.TOP: 2, VK.ONE: 1, VK.FLORA: TEX_ALTS * MASKS,
			VK.WATER: WATER_PX}
	var total: int = 0
	for id in range(1, IDs.TILE_COUNT):
		total += int(counts[_tile_vkind(id)])
	var rows: int = ceili(float(total) / float(ATLAS_COLS))
	var img: Image = Image.create_empty(ATLAS_COLS * TILE_SIZE, rows * TILE_SIZE, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	atlas_of_tile.clear()
	atlas_cells.clear()
	atlas_var.clear()
	atlas_var.resize(IDs.TILE_COUNT * VARIANTS)
	atlas_var.fill(Vector2i(-1, -1))
	var full: Rect2i = Rect2i(0, 0, TILE_SIZE, TILE_SIZE)
	var slot: int = 0
	_tex_cache.clear()
	for id in range(1, IDs.TILE_COUNT):
		var row0: int = id * VARIANTS
		match _tile_vkind(id):
			VK.NAT:
				for bio in BIOMES:
					var edges: Array = _edge_overlays(id, bio)
					for alt in TEX_ALTS:
						var base: Image = _tile_base(id, bio, alt)
						for m in MASKS:
							var cell: Vector2i = Vector2i(slot % ATLAS_COLS, slot / ATLAS_COLS)
							slot += 1
							var pos: Vector2i = cell * TILE_SIZE
							img.blit_rect(base, full, pos)
							_blend_edges(img, edges, m, pos)
							atlas_var[row0 + variant_index(bio, alt, m)] = cell
							atlas_cells.append(cell)
				atlas_of_tile[id] = atlas_var[row0 + variant_index(_home_bio(id), 0,
						1 if id == IDs.T.GRASS else 0)]
			VK.WATER:
				for height in range(1, WATER_PX + 1):
					var cell: Vector2i = Vector2i(slot % ATLAS_COLS, slot / ATLAS_COLS)
					slot += 1
					img.blit_rect(_water_tile(height), full, cell * TILE_SIZE)
					atlas_var[row0 + height] = cell
					atlas_cells.append(cell)
				atlas_of_tile[id] = atlas_var[row0 + TILE_SIZE]
				atlas_var[row0] = atlas_of_tile[id]
				for v in range(WATER_PX + 1, VARIANTS):
					atlas_var[row0 + v] = atlas_var[row0 + WATER_PX]
			VK.TOP:
				var base2: Image = _tile_base(id, 0, 0)
				var top: Image = _top_overlay(id)
				var c0: Vector2i = Vector2i(slot % ATLAS_COLS, slot / ATLAS_COLS)
				var c1: Vector2i = Vector2i((slot + 1) % ATLAS_COLS, (slot + 1) / ATLAS_COLS)
				slot += 2
				img.blit_rect(base2, full, c0 * TILE_SIZE)
				img.blit_rect(base2, full, c1 * TILE_SIZE)
				img.blend_rect(top, full, c1 * TILE_SIZE)
				for v in VARIANTS:
					atlas_var[row0 + v] = c1 if (v & 1) != 0 else c0
				atlas_cells.append(c0)
				atlas_cells.append(c1)
				atlas_of_tile[id] = c1
			VK.FLORA:
				# ADR-003 V2: свечник растёт только на поверхности — биом картинку
				# не меняет, все три биома смотрят в одни и те же клетки.
				for alt in TEX_ALTS:
					for m in MASKS:
						var cf: Vector2i = Vector2i(slot % ATLAS_COLS, slot / ATLAS_COLS)
						slot += 1
						img.blit_rect(_flora_tile(id, alt, m), full, cf * TILE_SIZE)
						for bio in BIOMES:
							atlas_var[row0 + variant_index(bio, alt, m)] = cf
						atlas_cells.append(cf)
				atlas_of_tile[id] = atlas_var[row0 + variant_index(0, 0, _flora_face(id))]
			_:
				var c: Vector2i = Vector2i(slot % ATLAS_COLS, slot / ATLAS_COLS)
				slot += 1
				img.blit_rect(_tile_base(id, 0, 0), full, c * TILE_SIZE)
				for v in VARIANTS:
					atlas_var[row0 + v] = c
				atlas_cells.append(c)
				atlas_of_tile[id] = c
	_tex_cache.clear()
	# Перерисовка (свои блоки мира): та же текстура — тайлсет мира её и держит.
	if atlas_texture != null and atlas_texture.get_width() == img.get_width() \
			and atlas_texture.get_height() == img.get_height():
		atlas_texture.update(img)
	else:
		atlas_texture = ImageTexture.create_from_image(img)


## Кромки открытых сторон в порядке рендеров: бока, потолок, верх (верх — поверх углов).
func _blend_edges(img: Image, edges: Array, m: int, pos: Vector2i) -> void:
	var full: Rect2i = Rect2i(0, 0, TILE_SIZE, TILE_SIZE)
	if m & 2:
		img.blend_rect(edges[1], full, pos)
	if m & 8:
		img.blend_rect(edges[3], full, pos)
	if m & 4:
		img.blend_rect(edges[2], full, pos)
	if m & 1:
		img.blend_rect(edges[0], full, pos)


## Один вариант тайла отдельной картинкой 16×16 (галерея, листы до/после).
func variant_image(id: int, bio: int, alt: int, mask: int) -> Image:
	if id == IDs.T.WATER:
		return _water_tile(TILE_SIZE if mask & 1 else TILE_SIZE * 2)
	if _tile_vkind(id) == VK.FLORA:
		return _flora_tile(id, alt, mask)
	var t: Image = _tile_base(id, bio if _tile_vkind(id) == VK.NAT else 0, alt if _tile_vkind(id) == VK.NAT else 0)
	match _tile_vkind(id):
		VK.NAT:
			_blend_edges(t, _edge_overlays(id, bio), mask, Vector2i.ZERO)
		VK.TOP:
			if mask & 1:
				t.blend_rect(_top_overlay(id), Rect2i(0, 0, TILE_SIZE, TILE_SIZE), Vector2i.ZERO)
	return t


## Совместимость (tools/gallery_dump.gd без рендер-сервера): «лицо» тайла в img.
func _paint_tile(img: Image, id: int, ox: int, oy: int) -> void:
	if id == IDs.T.AIR:
		return
	var face_mask: int = 1 if id in [IDs.T.GRASS, IDs.T.WATER] or _tile_vkind(id) == VK.TOP else 0
	if _tile_vkind(id) == VK.FLORA:
		face_mask = _flora_face(id)
	var face: Image = variant_image(id, _home_bio(id), 0, face_mask)
	img.blend_rect(face, Rect2i(0, 0, TILE_SIZE, TILE_SIZE), Vector2i(ox, oy))


func _build_glow() -> void:
	var s: int = 64
	var img2: Image = Image.create_empty(s, s, false, Image.FORMAT_RGBA8)
	var c: float = float(s) * 0.5
	for y in s:
		for x in s:
			var d: float = Vector2(x + 0.5, y + 0.5).distance_to(Vector2(c, c)) / c
			var a: float = clampf(1.0 - d, 0.0, 1.0)
			a = pow(a, 2.0)
			img2.set_pixel(x, y, Color(1.0, 0.92, 0.72, a))
	glow_texture = ImageTexture.create_from_image(img2)


## Фонарь в клетке 16×16 (тот же, что висит на столбиках Мурграда, VillageLamp):
## o — контур, d/m/l — рама, g — тёмное стекло; y/Y/w — огонёк. Цвета огонька —
## из списка Emission.glow_colors (d_glow, lava_hi, белый): ночью стекло светится само.
const LANTERN: PackedStringArray = [
	"....ooo....",
	"...o...o...",
	"....ooo....",
	".....o.....",
	"..ooooooo..",
	".omllllldo.",
	"ooooooooooo",
	".odgdgdgdo.",
	".odyYdYydo.",
	".odYwdwYdo.",
	".odYwwwYdo.",
	".odyYwYydo.",
	".odgyyygdo.",
	"ooooooooooo",
	".ommmmmmmo.",
	"..ooooooo..",
]
const LANTERN_COLS: Dictionary = {
	"o": Color("#2E2018"), "d": Color("#5A4030"), "m": Color("#7A5A40"), "l": Color("#9A7656"),
	"g": Color("#B8741E"), "y": Color("#FF9A5C"), "Y": Color("#FFD86E"), "w": Color(1, 1, 1),
}


## Нарисовать фонарь в картинку img, левый верхний угол — (ox, oy).
static func paint_lantern(img: Image, ox: int, oy: int) -> void:
	for r in LANTERN.size():
		var row: String = LANTERN[r]
		for c in row.length():
			var ch: String = row[c]
			if ch == ".":
				continue
			var px: int = ox + c
			var py: int = oy + r
			if px >= 0 and py >= 0 and px < img.get_width() and py < img.get_height():
				img.set_pixel(px, py, LANTERN_COLS[ch])


func _new_tile() -> Image:
	var t: Image = Image.create_empty(TILE_SIZE, TILE_SIZE, false, Image.FORMAT_RGBA8)
	t.fill(Color(0, 0, 0, 0))
	return t


func _rng_for(id: int, bio: int, alt: int, salt: int = 0) -> RandomNumberGenerator:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 9871 + id * 7717 + bio * 1319 + alt * 977 + salt * 31
	return rng


## Цвета породы биома: [основа, тень, блик, акцент (лишайник / мицелий / жар)].
func _bio_cols(bio: int) -> Array:
	match bio:
		1:
			return [pal("m_base"), pal("m_dark"), pal("m_hi"), pal("m_glow")]
		2:
			return [pal("d_base"), pal("d_dark"), pal("d_hi"), pal("d_glow")]
		3:
			return [pal("frost"), pal("frost_d"), pal("frost_hi"), pal("snow")]
		4:
			return [pal("myc"), pal("myc_d"), pal("myc_hi"), pal("myc_top")]
		BIO_PAVED:
			return [pal("c_base"), pal("c_dark"), pal("c_hi"), pal("pave")]
		BIO_FOREST:
			return [pal("f_base"), pal("f_dark"), pal("f_hi"), pal("f_moss")]
		BIO_BONES:
			return [pal("b_base"), pal("b_dark"), pal("b_hi"), pal("b_grass")]
	return [pal("s_base"), pal("s_dark"), pal("s_hi"), pal("s_top")]


## Камень биома: на поверхности чуть темнее глины и слоится (видно, где кончается мягкое).
func _rock_cols(bio: int) -> Array:
	var bc: Array = _bio_cols(bio)
	if bio == 0 or bio >= 3:
		return [(bc[0] as Color).lerp(bc[1], 0.25), bc[1], (bc[0] as Color).lerp(bc[2], 0.5), bc[2]]
	return bc


## Кэш на время сборки атласа: порода камня (под рудами та же) и узоры руд.
var _tex_cache: Dictionary = {}


func _rock_base(bio: int, alt: int) -> Image:
	var key: String = "rock%d_%d" % [bio, alt]
	if not _tex_cache.has(key):
		var t: Image = _new_tile()
		_paint_rock(t, bio, alt, _rng_for(IDs.T.STONE, bio, alt))
		_tex_cache[key] = t
	return (_tex_cache[key] as Image).duplicate()


## Глина биома: светлее камня, мягкий «войлок» с нитями мицелия.
func _clay_cols(bio: int) -> Array:
	var bc: Array = _bio_cols(bio)
	return [bc[2], bc[0], (bc[2] as Color).lightened(0.12), (bc[2] as Color).lightened(0.28)]


func _tile_base(id: int, bio: int, alt: int) -> Image:
	var t: Image = _new_tile()
	var rng: RandomNumberGenerator = _rng_for(id, bio, alt)
	match id:
		IDs.T.STONE:
			t = _rock_base(bio, alt)
		IDs.T.COPPER_ORE, IDs.T.IRON_ORE, IDs.T.CRYSTAL_ORE, IDs.T.COAL_ORE, IDs.T.SCRAP_ORE, IDs.T.SULFUR_ORE, \
				IDs.T.FOSSIL:
			# Порода под рудой — та же, что у камня этого биома и фактуры;
			# узор руды от биома не зависит (нечётные фактуры — зеркально).
			t = _rock_base(bio, alt)
			t.blend_rect(_ore_pattern(id, alt), Rect2i(0, 0, TILE_SIZE, TILE_SIZE), Vector2i.ZERO)
		IDs.T.DIRT:
			_paint_clay(t, bio, rng)
		IDs.T.GRASS:
			_paint_clay(t, bio, _rng_for(IDs.T.DIRT, bio, alt))
			if bio == 3:
				_paint_snow(t, rng)
			elif bio == 4:
				_paint_mycelium(t, rng)
			elif bio == BIO_PAVED:
				_paint_paving(t, rng)
			elif bio == BIO_FOREST:
				_paint_forest_floor(t, rng)
			elif bio == BIO_BONES:
				_paint_dry_ground(t, rng)
			else:
				_paint_lichen(t, bio, rng)
		IDs.T.SAND, IDs.T.SANDSTONE:
			_paint_sand(t, bio, rng, id == IDs.T.SANDSTONE)
		IDs.T.MOSS:
			_paint_moss(t, bio, rng)
		IDs.T.BEDROCK:
			_paint_bedrock(t, rng)
		IDs.T.LOG:
			_paint_fiber(t, rng)
		IDs.T.LAVA:
			_paint_lava(t, rng)
		IDs.T.ICE:
			_paint_ice(t, rng)
		IDs.T.SNOW, IDs.T.SNOW_RAMP_R, IDs.T.SNOW_RAMP_L, IDs.T.SNOW_HALF:
			_paint_snow_shape(t, tile_slope(id), rng)
		IDs.T.MUSH_CAP:
			_paint_cap(t, rng)
		IDs.T.RUBBER:
			_paint_rubber(t, rng)
		IDs.T.PLANKS:
			_paint_custom(t, {"colors": YARD_PLANK, "pattern": "planks"}, rng)
		IDs.T.ROOF:
			_paint_shingles(t)
		IDs.T.GEL:
			_paint_gel(t, rng)
		IDs.T.OBSIDIAN:
			_paint_obsidian(t, rng)
		IDs.T.ATOM_GLASS:
			_paint_atom_glass(t, rng)
		_:
			if id >= IDs.T.CUSTOM_0 and id <= IDs.T.CUSTOM_7:
				_paint_custom(t, custom_style[id - IDs.T.CUSTOM_0], rng)
			else:
				_paint_built(t, id, rng)
	return t


## Свой блок мира: узор из CUSTOM_PATTERNS тремя цветами файла (основа, тень, блик).
## Всё в сетке пикселей тайла, свет слева сверху — как у остальных блоков.
func _paint_custom(t: Image, st: Dictionary, rng: RandomNumberGenerator) -> void:
	var cols: Array = st["colors"]
	var base: Color = cols[0]
	var dark: Color = cols[1]
	var hi: Color = cols[2]
	var n: int = TILE_SIZE - 1
	match String(st["pattern"]):
		"bricks":
			_rect(t, 0, 0, 16, 16, base)
			for row in 4:
				var y: int = row * 4
				_rect(t, 0, y + 3, 16, 1, dark)
				var off: int = 0 if row % 2 == 0 else 4
				for bx in range(off, 16 + off, 8):
					t.set_pixel(posmod(bx + 7, 16), y, dark)
					t.set_pixel(posmod(bx + 7, 16), y + 1, dark)
					t.set_pixel(posmod(bx + 7, 16), y + 2, dark)
					for k in 6:
						t.set_pixel(posmod(bx + k, 16), y, hi)
		"stone":
			_felt(t, base, dark, hi, rng, 0.7)
			_pebbles(t, dark, hi, rng, 2)
		"planks":
			for y in TILE_SIZE:
				for x in TILE_SIZE:
					var pc: Color = base
					if y % 4 == 0:
						pc = hi
					elif y % 4 == 3:
						pc = dark
					elif rng.randf() < 0.12:
						pc = base.lerp(dark, 0.5)
					t.set_pixel(x, y, pc)
			for y2 in [1, 9]:
				t.set_pixel(2, y2, dark)
				t.set_pixel(13, y2 + 4, dark)
		"crystal":
			_rect(t, 0, 0, 16, 16, dark)
			for v in 3:
				var cx: int = 2 + v * 5
				var top: int = 2 + (v * 5) % 4
				_rect(t, cx, top, 3, 14 - top, base)
				_rect(t, cx, top, 1, 14 - top, hi)
				t.set_pixel(cx + 1, top, Color.WHITE)
		"metal":
			_rect(t, 0, 0, 16, 16, base)
			_rect(t, 0, 0, 16, 1, hi)
			_rect(t, 0, 0, 1, 16, hi)
			_rect(t, 0, n, 16, 1, dark)
			_rect(t, n, 0, 1, 16, dark)
			for q in [Vector2i(2, 2), Vector2i(13, 2), Vector2i(2, 13), Vector2i(13, 13)]:
				t.set_pixel(q.x, q.y, dark)
				t.set_pixel(q.x - 1, q.y - 1, hi)
		"glow":
			_rect(t, 0, 0, 16, 16, dark)
			_rect(t, 3, 3, 10, 10, base)
			_rect(t, 5, 5, 6, 6, hi)
			_rect(t, 7, 7, 2, 2, Color.WHITE)
		"dots":
			_felt(t, base, base.lerp(dark, 0.4), base.lerp(hi, 0.3), rng, 0.5)
			for s in [Vector2i(3, 3), Vector2i(10, 2), Vector2i(7, 8), Vector2i(2, 11), Vector2i(12, 11)]:
				_rect(t, s.x, s.y, 2, 2, hi)
		"stripes":
			for y in TILE_SIZE:
				for x in TILE_SIZE:
					t.set_pixel(x, y, hi if ((x + y) / 4) % 2 == 0 else base)
			_rect(t, 0, n, 16, 1, dark)
		"tiles":
			# Кафель: четыре глянцевые плитки 7×7, швы цвета тени, блик в углу каждой.
			_rect(t, 0, 0, 16, 16, dark)
			for ty in 2:
				for tx in 2:
					_rect(t, tx * 8, ty * 8, 7, 7, base)
					_rect(t, tx * 8, ty * 8, 7, 1, hi)
					_rect(t, tx * 8, ty * 8, 1, 7, hi)
					t.set_pixel(tx * 8 + 2, ty * 8 + 2, Color.WHITE)
		_:
			_felt(t, base, base.lerp(dark, 0.5), base.lerp(hi, 0.5), rng, 0.4)
			_rect(t, 0, 0, 16, 1, hi)
			_rect(t, 0, n, 16, 1, dark)


## Мицелий (грибной лес): сиреневый пушистый ковёр 3–5 px, нити свисают в землю,
## кое-где бирюзовые огоньки m_glow — ночью светятся (Emission).
func _paint_mycelium(t: Image, rng: RandomNumberGenerator) -> void:
	var top: Color = pal("myc_top")
	var tip: Color = pal("myc_top2")
	var under: Color = top.darkened(0.3)
	var d: int = 4
	for x in TILE_SIZE:
		if x % 2 == 0:
			d = 3 + rng.randi_range(0, 2)
		for y in d:
			t.set_pixel(x, y, top if rng.randf() > 0.12 else tip)
		t.set_pixel(x, d, under)
		if rng.randf() < 0.3:
			for k in rng.randi_range(1, 3):
				t.set_pixel(x, d + k, top.darkened(0.15))   # нить мицелия уходит в землю
		t.set_pixel(x, 0, tip if rng.randf() < 0.5 else top)
	for i in 2:
		t.set_pixel(rng.randi_range(1, 14), rng.randi_range(0, 2), pal("m_glow"))


## Шляпка гриба: красная, сверху светлее, белые пятна (ночью светятся), снизу пластинки.
func _paint_cap(t: Image, rng: RandomNumberGenerator) -> void:
	for y in TILE_SIZE:
		for x in TILE_SIZE:
			var c: Color = pal("cap")
			if y < 3:
				c = pal("cap_hi")
			elif y >= 13:
				c = pal("cap_d") if x % 2 == 0 else pal("cap_d").darkened(0.15)
			elif rng.randf() < 0.06:
				c = pal("cap_d")
			t.set_pixel(x, y, c)
	for s in [Vector2i(3, 4), Vector2i(10, 2), Vector2i(8, 8)]:
		var sp: Vector2i = s + Vector2i(rng.randi_range(-1, 1), rng.randi_range(0, 1))
		for o in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 0), Vector2i(2, 1)]:
			var p: Vector2i = sp + o
			if p.x >= 0 and p.x < TILE_SIZE and p.y >= 0 and p.y < 12:
				t.set_pixel(p.x, p.y, pal("cap_spot"))


## Резина: графитовый блок-мат. Сверху светлее, снизу темнее, слева блик, справа тень —
## блоки в стопке читаются по одному; поперёк — два зигзага протектора с бликом под канавкой.
func _paint_rubber(t: Image, rng: RandomNumberGenerator) -> void:
	var base: Color = pal("rubber")
	var dark: Color = pal("rubber_d")
	var hi: Color = pal("rubber_hi")
	for y in TILE_SIZE:
		for x in TILE_SIZE:
			var c: Color = base
			if y < 2 or x == 0:
				c = hi
			elif y >= 14 or x == TILE_SIZE - 1:
				c = dark
			elif rng.randf() < 0.05:
				c = base.lerp(hi, 0.4)   # крупинки: резина матовая, не гладкая
			t.set_pixel(x, y, c)
	for row in [4, 9]:
		for x in range(1, TILE_SIZE - 1):
			var zig: int = absi(((x + 2) % 6) - 3)
			t.set_pixel(x, row + zig, dark)
			t.set_pixel(x, row + zig + 1, hi if zig != 0 else base)


## Снег (снежный мир): белая шапка 5–8 px с голубыми тенями и искрами, ниже — мёрзлая глина.
func _paint_snow(t: Image, rng: RandomNumberGenerator) -> void:
	var d: int = 6
	for x in TILE_SIZE:
		if x % 2 == 0:
			d = 5 + rng.randi_range(0, 3)
		for y in d:
			var c: Color = pal("snow")
			var r: float = rng.randf()
			if r < 0.08:
				c = pal("snow_d")
			elif r > 0.94:
				c = pal("snow_hi")
			t.set_pixel(x, y, c)
		t.set_pixel(x, d, pal("snow_blue"))
		if rng.randf() < 0.3:
			t.set_pixel(x, d + 1, pal("snow_d"))
		t.set_pixel(x, 0, pal("snow_hi"))


## Снежный блок и снежные формы шейпера (docs/ski.md): плотный снег пластами, кромка
## поверхности белая с искрами, низ и дальний край — в голубой тени. Горка — треугольник
## лесенкой по пикселю: над склоном пусто (видно небо или стену за ней).
func _paint_snow_shape(t: Image, kind: int, rng: RandomNumberGenerator) -> void:
	var n: int = TILE_SIZE
	for x in n:
		var top: int = 0
		match kind:
			SLOPE_R:
				top = n - 1 - x
			SLOPE_L:
				top = x
			SLOPE_HALF:
				top = n / 2
		for y in range(top, n):
			var depth: int = y - top
			var c: Color = pal("snow")
			if depth == 0:
				c = pal("snow_hi")
			elif y >= n - 1:
				c = pal("snow_blue")
			elif y % 5 == 4 and depth > 2:
				c = pal("snow_d")   # пласты утоптанного снега
			elif (kind == SLOPE_R and x == n - 1) or (kind == SLOPE_L and x == 0) \
					or (kind != SLOPE_R and kind != SLOPE_L and x == n - 1):
				c = pal("snow_d")   # тень на крутом боку
			else:
				var r: float = rng.randf()
				if r < 0.06:
					c = pal("snow_d")
				elif r > 0.95:
					c = pal("snow_hi")
			t.set_pixel(x, y, c)
	# Искорки на поверхности: пара голубых бликов под самой кромкой.
	for k in 2:
		var sx: int = rng.randi_range(2, n - 3)
		var sy: int = 0
		match kind:
			SLOPE_R:
				sy = n - 1 - sx + 2
			SLOPE_L:
				sy = sx + 2
			SLOPE_HALF:
				sy = n / 2 + 2
			_:
				sy = 2
		if sy < n - 1:
			t.set_pixel(sx, sy, pal("snow_blue"))


## Гель соседа (ADR-009 § 21): мятное желе — светлее сверху, тёмная кромка снизу и справа,
## пузырьки с бликом и тёмное зёрнышко посередине: из него прорастает порода.
const GEL_COLS: Array[Color] = [Color("#8FE3CF"), Color("#4E9E95"), Color("#E6FFF7"), Color("#5E5470")]


func _paint_gel(t: Image, rng: RandomNumberGenerator) -> void:
	var base: Color = GEL_COLS[0]
	var dark: Color = GEL_COLS[1]
	var hi: Color = GEL_COLS[2]
	for y in TILE_SIZE:
		for x in TILE_SIZE:
			var c: Color = base.lerp(hi, 0.22) if y < 4 else base
			if y >= TILE_SIZE - 2 or x == TILE_SIZE - 1:
				c = dark
			elif y == 0 or x == 0:
				c = base.lerp(hi, 0.5)
			elif rng.randf() < 0.05:
				c = base.lerp(dark, 0.3)   # желе мутноватое, не стекло
			t.set_pixel(x, y, c)
	# Пузырьки: светлые кружки с бликом, не на зёрнышке.
	for spot in [Vector2i(3, 3), Vector2i(11, 4), Vector2i(4, 11)]:
		var p: Vector2i = spot + Vector2i(rng.randi_range(-1, 1), rng.randi_range(-1, 1))
		_rect(t, p.x, p.y, 2, 2, base.lerp(hi, 0.6))
		t.set_pixel(p.x, p.y, hi)
	# Зёрнышко: тёмное ядро и светлая искорка — порода, которая в нём прорастёт.
	_rect(t, 7, 7, 3, 3, GEL_COLS[3])
	t.set_pixel(7, 7, GEL_COLS[3].lightened(0.35))
	t.set_pixel(10, 8, GEL_COLS[3].lerp(base, 0.5))


## Лёд: голубой, светлые косые блики и тёмные трещинки.
func _paint_ice(t: Image, rng: RandomNumberGenerator) -> void:
	for y in TILE_SIZE:
		for x in TILE_SIZE:
			var c: Color = pal("ice")
			if (x + y) % 9 == 0 or (x + y) % 9 == 1:
				c = pal("ice_hi")
			elif rng.randf() < 0.05:
				c = pal("ice_d")
			t.set_pixel(x, y, c)
	var cx: int = rng.randi_range(3, 12)
	for y in range(4, 14):
		if rng.randf() < 0.4:
			cx = clampi(cx + (1 if rng.randf() > 0.5 else -1), 1, TILE_SIZE - 2)
		t.set_pixel(cx, y, pal("ice_d"))


# --------------------------------------------------- фактуры породы

## «Войлок»: мягкие пятна 4×4 и крапины 2×2 (ADR-003 § 4.1, поверхность).
func _felt(t: Image, base: Color, dark: Color, hi: Color, rng: RandomNumberGenerator, amp: float) -> void:
	var blobs: PackedFloat32Array = PackedFloat32Array()
	blobs.resize(16)
	for i in 16:
		blobs[i] = rng.randf()
	var specks: PackedFloat32Array = PackedFloat32Array()
	specks.resize(64)
	for i in 64:
		specks[i] = rng.randf()
	for y in TILE_SIZE:
		for x in TILE_SIZE:
			var n: float = blobs[(y >> 2) * 4 + (x >> 2)]
			var col: Color = base.lerp(dark if n < 0.5 else hi, absf(n - 0.5) * amp)
			var n2: float = specks[(y >> 1) * 8 + (x >> 1)]
			if n2 < 0.06:
				col = dark
			elif n2 > 0.95:
				col = hi
			t.set_pixel(x, y, col)


## Нити мицелия: периодическая по ширине тайла кривая (соседние тайлы той же
## фактуры стыкуются), с разрывами. bright — доля пикселей полного цвета glow.
func _threads(t: Image, col: Color, rng: RandomNumberGenerator, count: int, density: float,
		glow: Color = Color(0, 0, 0, 0), bright: float = 0.0) -> void:
	for i in count:
		var y0: int = rng.randi_range(2, 13)
		var a: float = float(rng.randi_range(1, 2))
		var ph: float = rng.randf() * TAU
		for x in TILE_SIZE:
			if rng.randf() > density:
				continue
			var y: int = clampi(y0 + int(round(a * sin(TAU * float(x) / 16.0 + ph))), 0, TILE_SIZE - 1)
			t.set_pixel(x, y, glow if glow.a > 0.0 and rng.randf() < bright else col)


## Камешки: блоки 2×2 / 3×2 тенью с бликом в углу.
func _pebbles(t: Image, dark: Color, hi: Color, rng: RandomNumberGenerator, n: int) -> void:
	for i in n:
		var w: int = rng.randi_range(2, 3)
		var px: int = rng.randi_range(1, TILE_SIZE - 1 - w)
		var py: int = rng.randi_range(1, TILE_SIZE - 3)
		for yy in 2:
			for xx in w:
				t.set_pixel(px + xx, py + yy, dark)
		t.set_pixel(px, py, hi)


func _paint_rock(t: Image, bio: int, alt: int, rng: RandomNumberGenerator) -> void:
	var rc: Array = _rock_cols(bio)
	var base: Color = rc[0]
	var dark: Color = rc[1]
	var hi: Color = rc[2]
	_felt(t, base, dark, hi, rng, 0.7)
	match bio:
		0, 3, 4, BIO_PAVED, BIO_FOREST, BIO_BONES:
			# Пласт: горизонтальный шов с разрывами — камень «слоится», глина нет.
			var sy: int = rng.randi_range(5, 11)
			for x in TILE_SIZE:
				if rng.randf() < 0.8:
					t.set_pixel(x, sy, dark)
					if rng.randf() < 0.3:
						t.set_pixel(x, sy - 1, base.lerp(dark, 0.5))
			_pebbles(t, dark, hi, rng, 2)
			_threads(t, hi.lerp(base, 0.3), rng, 1, 0.45)
		1:
			# Нити мицелия светятся бирюзой (ADR-003 § 4.1, средние пещеры).
			_pebbles(t, dark, hi, rng, 1)
			_threads(t, pal("m_glow").lerp(base, 0.6), rng, 1 + (alt & 1), 0.38, pal("m_glow"), 0.18)
		2:
			_pebbles(t, dark, hi, rng, 2)
			if (alt & 1) == 0:
				# Светящаяся трещина: «жар снизу» (ADR-003 § 4.1, глубина).
				var cx: int = rng.randi_range(3, 12)
				for y in TILE_SIZE:
					if rng.randf() < 0.35:
						cx = clampi(cx + (1 if rng.randf() > 0.5 else -1), 1, TILE_SIZE - 2)
					t.set_pixel(cx, y, pal("d_glow"))
					t.set_pixel(cx + 1, y, base.lerp(pal("d_glow"), 0.25))
			else:
				for i in 4:
					t.set_pixel(rng.randi_range(1, 14), rng.randi_range(1, 14), pal("d_glow").lerp(base, 0.35))


func _paint_clay(t: Image, bio: int, rng: RandomNumberGenerator) -> void:
	var cc: Array = _clay_cols(bio)
	_felt(t, cc[0], cc[1], cc[2], rng, 0.8)
	_threads(t, cc[3], rng, 2, 0.65)
	if bio == 1:
		_threads(t, pal("m_glow"), rng, 1, 0.3)
	# корешки — короткие тёмные чёрточки
	for i in 2:
		var rx: int = rng.randi_range(1, 12)
		var ry: int = rng.randi_range(4, 14)
		for k in rng.randi_range(2, 3):
			t.set_pixel(rx + k, ry, (cc[1] as Color).darkened(0.12))


## Мостовая Города котиков: два ряда брусчатки поверх земли — камни по 3 px со швом, второй
## ряд со сдвигом на полкамня; период 4 px, поэтому соседние клетки стыкуются без шва. У
## камней свой тон (светлее и темнее через один), сверху блик, снизу тень, под рядом — тёмная
## полоса: мостовая лежит на земле, а не висит над ней.
func _paint_paving(t: Image, rng: RandomNumberGenerator) -> void:
	var stone: Color = pal("pave")
	var hi: Color = pal("pave_hi")
	var dark: Color = pal("pave_d")
	var gap: Color = pal("pave_gap")
	for course in 2:
		var y0: int = course * 4
		var shift: int = 0 if course == 0 else 2
		var tones: Array = []
		for k in 5:
			tones.append(rng.randf_range(-0.07, 0.07))
		for x in TILE_SIZE:
			var sx: int = x + shift
			if sx % 4 == 3:
				# Шов между камнями.
				for y in 3:
					t.set_pixel(x, y0 + y, gap)
				continue
			var tone: float = float(tones[(sx / 4) % 5])
			var body: Color = stone.lightened(tone) if tone > 0.0 else stone.darkened(-tone)
			t.set_pixel(x, y0, hi if course == 0 else body.lightened(0.12))
			t.set_pixel(x, y0 + 1, body)
			t.set_pixel(x, y0 + 2, dark if sx % 4 == 2 or course == 1 else body.darkened(0.1))
		# Шов под рядом камней.
		for x in TILE_SIZE:
			t.set_pixel(x, y0 + 3, gap if course == 0 else gap.darkened(0.2))


## Лесная подстилка Ёлочного леса (#1245): мох полосой 3–5 px (по парам столбцов) с тёмным
## исподом, светлые кончики мха поверху и опавшая хвоя — рыжие чёрточки по мху.
func _paint_forest_floor(t: Image, rng: RandomNumberGenerator) -> void:
	var moss: Color = pal("f_moss")
	var tip: Color = pal("f_moss2")
	var under: Color = pal("f_moss_d")
	var d: int = 4
	for x in TILE_SIZE:
		if x % 2 == 0:
			d = 3 + rng.randi_range(0, 2)
		for y in d:
			t.set_pixel(x, y, moss if rng.randf() > 0.12 else under)
		t.set_pixel(x, d, under)
		if rng.randf() < 0.2:
			t.set_pixel(x, d + 1, under)      # мох уходит в землю
		t.set_pixel(x, 0, tip if rng.randf() < 0.5 else moss)
	# Хвоинки: короткие чёрточки по 2–3 px, наискось и вдоль.
	for k in 4:
		var nx: int = rng.randi_range(0, TILE_SIZE - 3)
		var ny: int = rng.randi_range(0, 3)
		var col: Color = pal("f_needle") if k % 2 == 0 else pal("f_needle2")
		t.set_pixel(nx, ny, col)
		t.set_pixel(nx + 1, ny + (1 if k % 3 == 0 else 0), col)
		if k == 1:
			t.set_pixel(nx + 2, ny + 1, col)


## Сухая земля Костяного края (#1263): тонкая полоса выгоревшей травы (1–2 px) пучками, под ней —
## охристая глина в трещинах-паутинках.
func _paint_dry_ground(t: Image, rng: RandomNumberGenerator) -> void:
	var grass: Color = pal("b_grass")
	var tip: Color = pal("b_grass2")
	for x in TILE_SIZE:
		var d: int = 1 + (1 if rng.randf() < 0.45 else 0)
		for y in d:
			t.set_pixel(x, y, grass)
		if rng.randf() < 0.35:
			t.set_pixel(x, 0, tip)
	# Трещины: две ломаные чёрточки по глине.
	var crack: Color = pal("b_crack")
	for k in 2:
		var cx: int = rng.randi_range(1, 13)
		var cy: int = rng.randi_range(5, 12)
		for s in 4:
			if cx >= 0 and cx < TILE_SIZE and cy >= 3 and cy < TILE_SIZE:
				t.set_pixel(cx, cy, crack)
			cx += 1
			cy += rng.randi_range(-1, 1)


## Обсидиан (#1286): чёрное стекло гранями — слева сверху грань светлее, справа и снизу темнее,
## два тёмных излома-дуги, диагональный фиолетовый блик с искрой; кромка блока: верх и лево
## светлее, низ и право — в тени.
func _paint_obsidian(t: Image, rng: RandomNumberGenerator) -> void:
	for y in TILE_SIZE:
		for x in TILE_SIZE:
			var c: Color = pal("obs")
			if x + y < 11:
				c = pal("obs_facet")
			elif x - y > 6 or y - x > 7:
				c = pal("obs_d")
			if rng.randf() < 0.04:
				c = pal("obs_hi")
			t.set_pixel(x, y, c)
	for arc in [[2, 12, 1], [9, 3, -1]]:
		var ax: int = int(arc[0])
		var ay: int = int(arc[1])
		var dx: int = int(arc[2])
		for k in 5:
			if ax >= 0 and ax < TILE_SIZE and ay >= 0 and ay < TILE_SIZE:
				t.set_pixel(ax, ay, pal("obs_deep"))
			ax += dx
			if k % 2 == 0:
				ay += -1 if dx > 0 else 1
	for k in 4:
		t.set_pixel(4 + k, 6 - k, pal("obs_glint"))
	t.set_pixel(7, 3, pal("obs_spark"))
	t.set_pixel(12, 10, pal("obs_glint"))
	t.set_pixel(11, 11, pal("obs_hi"))
	for i in TILE_SIZE:
		t.set_pixel(i, 0, pal("obs_hi"))
		if i < TILE_SIZE - 1:
			t.set_pixel(0, i, pal("obs_hi"))
		t.set_pixel(i, TILE_SIZE - 1, pal("obs_deep"))
		t.set_pixel(TILE_SIZE - 1, i, pal("obs_deep"))


## Атомное стекло (ADR-035): оплавленное зелёное стекло — волнистые натёки сверху вниз, пузырьки
## с бликом, светлая искра; кромка блока: верх и лево светлее, низ и право — в тени. Тайл
## твёрдый — сплошной квадрат без прозрачных пикселей.
func _paint_atom_glass(t: Image, rng: RandomNumberGenerator) -> void:
	for y in TILE_SIZE:
		for x in TILE_SIZE:
			# Натёки: полосы плывут по синусу, как застывшая капля.
			var wave: float = sin(float(x) * 0.9 + float(y) * 0.35) + sin(float(y) * 0.7 - float(x) * 0.2)
			var c: Color = pal("atom")
			if wave > 0.9:
				c = pal("atom_hi")
			elif wave < -0.9:
				c = pal("atom_d")
			if rng.randf() < 0.03:
				c = pal("atom_hi")
			t.set_pixel(x, y, c)
	# Пузырьки: тёмное колечко и блик слева сверху.
	for b in [Vector2i(4, 4), Vector2i(11, 6), Vector2i(6, 11)]:
		for q in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
			t.set_pixel(b.x + q.x, b.y + q.y, pal("atom_d"))
		t.set_pixel(b.x, b.y, pal("atom_hi"))
	t.set_pixel(3, 3, pal("atom_spark"))
	t.set_pixel(10, 5, pal("atom_spark"))
	t.set_pixel(12, 12, pal("atom_spark"))
	for i in TILE_SIZE:
		t.set_pixel(i, 0, pal("atom_hi"))
		if i < TILE_SIZE - 1:
			t.set_pixel(0, i, pal("atom_hi"))
		t.set_pixel(i, TILE_SIZE - 1, pal("atom_deep"))
		t.set_pixel(TILE_SIZE - 1, i, pal("atom_deep"))


## Лишайник травы: горчичная полоса 2–4 px (по парам столбцов), кончики светлее.
func _paint_lichen(t: Image, bio: int, rng: RandomNumberGenerator) -> void:
	var top: Color = pal("s_top")
	var tip: Color = pal("s_top2")
	if bio == 1:
		top = pal("m_hi").lerp(pal("m_glow"), 0.35)
		tip = pal("m_glow")
	elif bio == 2:
		top = pal("d_hi")
		tip = pal("d_glow")
	var under: Color = top.darkened(0.3)
	var d: int = 3
	for x in TILE_SIZE:
		if x % 2 == 0:
			d = 3 + rng.randi_range(0, 2)
		for y in d:
			t.set_pixel(x, y, top)
		t.set_pixel(x, d, under)
		if rng.randf() < 0.18:
			t.set_pixel(x, d + 1, top)      # нить лишайника уходит в глину
		t.set_pixel(x, 0, tip if rng.randf() < 0.45 else top)


func _paint_sand(t: Image, bio: int, rng: RandomNumberGenerator, layered: bool) -> void:
	var bc: Array = _bio_cols(bio)
	var k: float = 0.0 if bio == 0 or bio == BIO_PAVED else 0.55
	var base: Color = pal("sand").lerp(bc[2], k)
	var dark: Color = pal("sand_d").lerp(bc[0], k)
	var hi: Color = pal("sand_hi").lerp(bc[2], k)
	for y in TILE_SIZE:
		for x in TILE_SIZE:
			var r: float = rng.randf()
			t.set_pixel(x, y, dark if r < 0.12 else (hi if r > 0.9 else base))
	if layered:
		# Песчаник: пласты через 4 px с разрывами.
		for y in [3, 7, 11, 15]:
			for x in TILE_SIZE:
				if rng.randf() < 0.85:
					t.set_pixel(x, y, dark.darkened(0.08))


## Кочка лишайника: весь блок — горчичный «войлок», кончики на верхнем ряду.
func _paint_moss(t: Image, bio: int, rng: RandomNumberGenerator) -> void:
	var base: Color = pal("s_top")
	var hi: Color = pal("s_top2")
	if bio == 3:
		base = pal("snow_d")
		hi = pal("snow_hi")
	elif bio == 4:
		base = pal("myc_top")
		hi = pal("myc_top2")
	elif bio == BIO_FOREST:
		base = pal("f_moss")
		hi = pal("f_moss2")
	elif bio == BIO_BONES:
		base = pal("b_grass")
		hi = pal("b_grass2")
	elif bio == 1:
		base = pal("m_hi")
		hi = pal("m_glow")
	elif bio == 2:
		base = pal("d_hi")
		hi = pal("d_glow")
	var dark: Color = base.darkened(0.32)
	_felt(t, base, dark, hi, rng, 0.8)
	for x in TILE_SIZE:
		t.set_pixel(x, TILE_SIZE - 1, dark)
		if rng.randf() < 0.5:
			t.set_pixel(x, 0, hi)


func _paint_bedrock(t: Image, rng: RandomNumberGenerator) -> void:
	var b: Color = pal("bed")
	var blobs: PackedFloat32Array = PackedFloat32Array()
	blobs.resize(16)
	for i in 16:
		blobs[i] = rng.randf()
	for y in TILE_SIZE:
		for x in TILE_SIZE:
			t.set_pixel(x, y, b.lightened(0.07) if blobs[(y >> 2) * 4 + (x >> 2)] > 0.68 else b)
	for x in TILE_SIZE:
		t.set_pixel(x, 0, b.lightened(0.1))
	for i in 3:
		t.set_pixel(rng.randi_range(1, 14), rng.randi_range(2, 14), pal("d_dark"))


# --------------------------------------------------- кромки по маске

## Кромки открытых сторон для тайла породы в биоме: [верх, право, низ, лево],
## каждая — прозрачная картинка 16×16 с пикселями только внутри квадрата.
func _edge_overlays(id: int, bio: int) -> Array:
	var bc: Array = _bio_cols(bio)
	var dark: Color = bc[1]
	var rng: RandomNumberGenerator = _rng_for(id, bio, 0, 5)
	var top: Image = _new_tile()
	var right: Image = _new_tile()
	var bottom: Image = _new_tile()
	var left: Image = _new_tile()
	for y in TILE_SIZE:
		right.set_pixel(TILE_SIZE - 1, y, dark)
		left.set_pixel(0, y, dark)
	# Низ (потолок пещеры): тёмная кайма, в средних пещерах — гифы со светящимися кончиками.
	var yb: int = TILE_SIZE - 1
	for x in TILE_SIZE:
		bottom.set_pixel(x, yb, dark)
		var h: float = rng.randf()
		match bio:
			0, 3, 4, BIO_PAVED, BIO_FOREST, BIO_BONES:
				if h < 0.25:
					bottom.set_pixel(x, yb - 1, dark)
			1:
				if h < 0.3:
					var l: int = rng.randi_range(2, 6)
					for k in l:
						bottom.set_pixel(x, yb - k, pal("m_hi"))
					bottom.set_pixel(x, yb, pal("m_glow"))
			2:
				if h < 0.18:
					bottom.set_pixel(x, yb, pal("d_glow"))
	# Верх: на поверхности — светлый край и пятна лишайника, в пещерах — светящиеся точки.
	for x in TILE_SIZE:
		var h1: float = rng.randf()
		match bio:
			0:
				if id == IDs.T.GRASS:
					if h1 < 0.4:
						top.set_pixel(x, 0, pal("s_top2"))
				elif id == IDs.T.MOSS:
					if h1 < 0.3:
						top.set_pixel(x, 0, pal("s_top2"))
				else:
					top.set_pixel(x, 0, bc[2] if id != IDs.T.SAND else pal("sand_hi"))
					if h1 < (0.4 if id == IDs.T.DIRT else 0.2):
						top.set_pixel(x, 0, pal("s_top"))
						if rng.randf() < 0.5:
							top.set_pixel(x, 1, pal("s_top"))
			1:
				top.set_pixel(x, 0, pal("m_hi"))
				if h1 < 0.14:
					top.set_pixel(x, 0, pal("m_glow"))
			3:
				# Снежная шапка на любом открытом верху: 2–3 px белого с голубой тенью.
				var sd: int = 2 + (1 if h1 < 0.4 else 0)
				for yy in sd:
					top.set_pixel(x, yy, pal("snow_hi") if yy == 0 else pal("snow"))
				top.set_pixel(x, sd, pal("snow_blue"))
			4:
				# Грибной лес: сиреневый пушок мицелия по открытому верху, редкие огоньки.
				if id == IDs.T.GRASS or id == IDs.T.MOSS:
					if h1 < 0.35:
						top.set_pixel(x, 0, pal("myc_top2"))
				else:
					top.set_pixel(x, 0, bc[2] if id != IDs.T.SAND else pal("sand_hi"))
					if h1 < (0.45 if id == IDs.T.DIRT else 0.25):
						top.set_pixel(x, 0, pal("myc_top"))
						if rng.randf() < 0.5:
							top.set_pixel(x, 1, pal("myc_top"))
				if h1 > 0.95:
					top.set_pixel(x, 0, pal("m_glow"))
			BIO_FOREST:
				# Ёлочный лес: светлые кончики мха по открытому верху; у земли и камня — светлая
				# кромка, по ней мох пятнами и редкая хвоинка.
				if id == IDs.T.GRASS or id == IDs.T.MOSS:
					if h1 < 0.4:
						top.set_pixel(x, 0, pal("f_moss2"))
				else:
					top.set_pixel(x, 0, bc[2] if id != IDs.T.SAND else pal("sand_hi"))
					if h1 < (0.45 if id == IDs.T.DIRT else 0.25):
						top.set_pixel(x, 0, pal("f_moss"))
						if rng.randf() < 0.5:
							top.set_pixel(x, 1, pal("f_moss"))
					elif h1 > 0.93:
						top.set_pixel(x, 0, pal("f_needle"))
			BIO_BONES:
				# Костяной край: выгоревшая трава пучками; у земли и камня — светлая пыльная кромка.
				if id == IDs.T.GRASS or id == IDs.T.MOSS:
					if h1 < 0.3:
						top.set_pixel(x, 0, pal("b_grass2"))
				else:
					top.set_pixel(x, 0, bc[2] if id != IDs.T.SAND else pal("sand_hi"))
					if h1 < 0.2:
						top.set_pixel(x, 0, pal("b_grass"))
			BIO_PAVED:
				# Город: открытый верх земли и камня — светлая кромка без лишайника; у самой
				# мостовой и кочки кромка своя.
				if id != IDs.T.GRASS and id != IDs.T.MOSS:
					top.set_pixel(x, 0, bc[2] if id != IDs.T.SAND else pal("sand_hi"))
			2:
				top.set_pixel(x, 0, pal("d_hi"))
				if h1 < 0.15:
					top.set_pixel(x, 0, pal("d_glow"))
	return [top, right, bottom, left]


## Верх металла/жидкости, когда над ним пусто: лишайник на эмали, корка лавы.
func _top_overlay(id: int) -> Image:
	var t: Image = _new_tile()
	var rng: RandomNumberGenerator = _rng_for(id, 0, 0, 7)
	match id:
		IDs.T.LAVA:
			for x in TILE_SIZE:
				t.set_pixel(x, 0, pal("lava_hi"))
				if rng.randf() < 0.6:
					t.set_pixel(x, 1, pal("lava_hi"))
		IDs.T.ICE:
			# Иней по верху льда.
			for x in TILE_SIZE:
				t.set_pixel(x, 0, pal("snow_hi"))
				if rng.randf() < 0.5:
					t.set_pixel(x, 1, pal("snow"))
		IDs.T.MUSH_CAP:
			# Глянцевый блик по верху шляпки: по ней прыгают.
			for x in TILE_SIZE:
				t.set_pixel(x, 0, pal("cap_hi").lightened(0.2))
				if x > 2 and x < 9:
					t.set_pixel(x, 1, pal("cap_hi").lightened(0.35))
		IDs.T.RUBBER:
			# Глянец по открытому верху резины: светлая кромка и блик — «сюда прыгают».
			for x in TILE_SIZE:
				t.set_pixel(x, 0, pal("rubber_gloss"))
				t.set_pixel(x, 1, pal("rubber_hi").lightened(0.12))
			for x in range(3, 8):
				t.set_pixel(x, 1, pal("rubber_gloss").lightened(0.45))
			t.set_pixel(10, 1, pal("rubber_gloss").lightened(0.45))
		_:
			# Лишайник прорастает на верхней кромке техники (ADR-003 § 4.1).
			var share: float = 0.38 if id == IDs.T.STEEL else 0.25
			for x in TILE_SIZE:
				if rng.randf() < share:
					var d: int = rng.randi_range(1, 3)
					for y in d:
						t.set_pixel(x, y, pal("s_top"))
					if rng.randf() < 0.5:
						t.set_pixel(x, 0, pal("s_top2"))
	return t


# --------------------------------------------------- руды

## Узор руды для фактуры alt (прозрачная картинка 16×16): пары фактур — свой
## разброс жил, нечётная — зеркально. Кэшируется на время сборки атласа.
func _ore_pattern(id: int, alt: int) -> Image:
	var key: String = "ore%d_%d" % [id, alt]
	if not _tex_cache.has(key):
		var p: Image = _new_tile()
		_paint_ore(p, id, (alt & 1) == 1, _rng_for(id, 0, alt >> 1, 3))
		_tex_cache[key] = p
	return _tex_cache[key]


## Руды по рисункам детей (ноябрь 2026, docs/img/kids/ores.png): три пухлых самородка
## в породе — уголь чёрный, железо кремовое с рыжеватым ободком, медь оранжевая с
## зеленцой на кончиках; кристалл глитча — бирюзовая друза-«лапка». Маски 16×16
## ('#' — самородок); ободок, тень, блик и контур считаются по соседям клетки.
const ORE_NUGGET_MASK: Array = [
	"................",
	"................",
	".....###........",
	"....#####.......",
	"...######.......",
	"...#####........",
	"....###.....##..",
	"...........###..",
	"..........####..",
	"...##.....####..",
	"..####....###...",
	"..#####...##....",
	"..#####.........",
	"...###..........",
	"................",
	"................",
]
## Кристалл в жиле — поменьше, чтобы вокруг была видна порода.
const CRYSTAL_ORE_MASK: Array = [
	"................",
	"................",
	"......####......",
	".....#######....",
	"....########....",
	"...###.######...",
	"...##..##.####..",
	"...#..##..##.#..",
	".....##...##....",
	".....##...##....",
	"....##....#.....",
	"....#...........",
	"................",
	"................",
	"................",
	"................",
]
## Сера в жиле: три кристалла-ромбика — узор свой, с другими рудами не спутать.
const SULFUR_ORE_MASK: Array = [
	"................",
	"....#...........",
	"...###.....#....",
	"..#####...###...",
	"...###...#####..",
	"....#.....###...",
	"...........#....",
	"................",
	".......#........",
	"......###.......",
	".....#####......",
	"......###.......",
	".......#........",
	"................",
	"................",
	"................",
]
## Окаменелая кость в породе (#1263): косточка наискось с шишками на концах и позвонок рядом —
## узор кости, с самородками железа не спутать.
const FOSSIL_MASK: Array = [
	"................",
	"..##............",
	".####...........",
	".#####..........",
	"..#####.........",
	"...#####........",
	"....#####.......",
	".....#####......",
	"......#####.....",
	".......#####....",
	"........#####...",
	".........#####..",
	"..##.......####.",
	".####.......##..",
	"..##............",
	"................",
]
## Кость-предмет: косточка наискось во всю иконку, на каждом конце — две шишки с выемкой
## между ними (как рисуют кость в мультиках), с полем в клетку под контур.
const BONE_ICON_MASK: Array = [
	"................",
	"...##...........",
	"...##...........",
	".####...........",
	".#####..........",
	"....###.........",
	".....###........",
	"......###.......",
	".......###......",
	"........###.....",
	".........###....",
	"..........#####.",
	"...........####.",
	"...........##...",
	"...........##...",
	"................",
]


## Кость: слоновая кость, верхний левый край светлый, нижний правый в тени, тёмный контур.
func _paint_bone(t: Image, rows: Array, mirror: bool, outline: bool) -> void:
	var m: Dictionary = _mask_cells(rows, mirror, false)
	if outline:
		_outline_mask(t, m, pal("bone_out"))
	for c in m.keys():
		var cc: Color = pal("bone")
		if not m.has(c + Vector2i(0, 1)) or not m.has(c + Vector2i(1, 0)):
			cc = pal("bone_d")
		elif not m.has(c + Vector2i(0, -1)) or not m.has(c + Vector2i(-1, 0)):
			cc = pal("bone_hi")
		t.set_pixel(c.x, c.y, cc)


## Сера-предмет: горка крупных кристаллов во всю иконку.
const SULFUR_ICON_MASK: Array = [
	"................",
	"................",
	".......#........",
	"......###.......",
	".....#####......",
	"....#######.....",
	".....#####..#...",
	"..#...###..###..",
	".###...#..#####.",
	"#####....#######",
	".#####....#####.",
	"..#####....###..",
	"...###......#...",
	"....#...........",
	"................",
	"................",
]
## Кристалл-предмет — во всю иконку, как на рисунке.
const CRYSTAL_ICON_MASK: Array = [
	"................",
	".....######.....",
	"....#########...",
	"...##########...",
	"..###########...",
	".####.#######...",
	".###..########..",
	".##...##.#####..",
	".#....##.##.###.",
	".....##..##..##.",
	".....##..##...#.",
	"....##...##.....",
	"....##...##.....",
	"....#....#......",
	"................",
	"................",
]
## Цвета самородков: контур, светлый край, тело, тёмный край, блик, акцент (крапинки
## угля, патина меди). Железо — ободок темнее середины, как колечки на рисунке.
const NUGGET_PAL: Dictionary = {
	IDs.T.COAL_ORE: [Color("#4E4A56"), Color("#2E2B36"), Color("#1C1A22"), Color("#100E14"),
			Color("#6A6676"), Color("#2A2731")],
	IDs.T.IRON_ORE: [Color("#6E4C3A"), Color("#C9A888"), Color("#E2CDB2"), Color("#A88262"),
			Color("#F8F0E4"), Color("#E2CDB2")],
	IDs.T.COPPER_ORE: [Color("#8A4426"), Color("#FFC48A"), Color("#FFA862"), Color("#D9783C"),
			Color("#FFE2BC"), Color("#B9B45E")],
}
## Металл железного слитка и блока (руда — кремовая, металл — серебристый).
const IRON_METAL: Color = Color(0.80, 0.84, 0.89)
## Иконки сырья — те же самородки (форма предмета → тайл руды).
const NUGGET_SHAPES: Dictionary = {"nug_coal": IDs.T.COAL_ORE, "nug_iron": IDs.T.IRON_ORE,
		"nug_copper": IDs.T.COPPER_ORE}


## Клетки маски: mirror — зеркально по x, transpose — x и y местами (вторая раскладка).
static func _mask_cells(rows: Array, mirror: bool, transpose: bool) -> Dictionary:
	var m: Dictionary = {}
	for y in rows.size():
		var row: String = rows[y]
		for x in row.length():
			if row[x] != "#":
				continue
			var c: Vector2i = Vector2i(y, x) if transpose else Vector2i(x, y)
			if mirror:
				c.x = TILE_SIZE - 1 - c.x
			m[c] = true
	return m


## Связные куски маски (по четырём соседям) — самородки по отдельности.
static func _mask_blobs(m: Dictionary) -> Array:
	var seen: Dictionary = {}
	var blobs: Array = []
	for c in m.keys():
		if seen.has(c):
			continue
		var blob: Array = []
		var queue: Array = [c]
		seen[c] = true
		while not queue.is_empty():
			var q: Vector2i = queue.pop_back()
			blob.append(q)
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n: Vector2i = q + d
				if m.has(n) and not seen.has(n):
					seen[n] = true
					queue.append(n)
		blobs.append(blob)
	return blobs


## Контур 1 px снаружи маски цветом col.
static func _outline_mask(t: Image, m: Dictionary, col: Color) -> void:
	for y in TILE_SIZE:
		for x in TILE_SIZE:
			var c: Vector2i = Vector2i(x, y)
			if m.has(c):
				continue
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if m.has(c + d):
					t.set_pixel(x, y, col)
					break


## Три самородка руды id (NUGGET_PAL): светлый край сверху-слева, тёмный снизу-справа,
## блик в верхней трети, у угля крапинки, у меди патина на кончиках. outline — свой
## контур цвета руды (у иконки снаружи ещё общий контур outline_icon).
func _paint_nuggets(t: Image, id: int, mirror: bool, transpose: bool, outline: bool) -> void:
	var col: Array = NUGGET_PAL[id]
	var m: Dictionary = _mask_cells(ORE_NUGGET_MASK, mirror, transpose)
	if outline:
		_outline_mask(t, m, col[0])
	for blob in _mask_blobs(m):
		var lo: Vector2i = Vector2i(TILE_SIZE, TILE_SIZE)
		var hi: Vector2i = Vector2i(-1, -1)
		for c in blob:
			lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
			hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.y))
		for c in blob:
			var cc: Color = col[2]
			if not m.has(c + Vector2i(0, 1)) or not m.has(c + Vector2i(1, 0)):
				cc = col[3]
			elif not m.has(c + Vector2i(0, -1)) or not m.has(c + Vector2i(-1, 0)):
				cc = col[1]
			elif id == IDs.T.COAL_ORE and (c.x * 2 + c.y) % 3 == 0:
				cc = col[5]
			t.set_pixel(c.x, c.y, cc)
		var hp: Vector2i = Vector2i(roundi(lo.x + (hi.x - lo.x) * 0.3), roundi(lo.y + (hi.y - lo.y) * 0.3))
		if m.has(hp):
			t.set_pixel(hp.x, hp.y, col[4])
			if blob.size() > 14 and m.has(hp + Vector2i(1, 0)):
				t.set_pixel(hp.x + 1, hp.y, col[4])
		if id == IDs.T.COPPER_ORE:
			# Патина — два пикселя дальше всего вниз-влево от середины самородка.
			var mid: Vector2 = Vector2(lo + hi) * 0.5
			blob.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
				return (mid.x - a.x) + (a.y - mid.y) > (mid.x - b.x) + (b.y - mid.y))
			for k in mini(2, blob.size()):
				t.set_pixel(blob[k].x, blob[k].y, col[5])


## Друза-«лапка» кристалла: бирюза палитры, правые грани и верх светлее, кончики
## белые (светятся ночью — точные цвета эмиссии), левые грани в тени, косые грани.
func _paint_crystal(t: Image, rows: Array, mirror: bool, outline: bool) -> void:
	var cr: Color = pal("crystal")
	var m: Dictionary = _mask_cells(rows, mirror, false)
	if outline:
		_outline_mask(t, m, pal("crystal_d"))
	for c in m.keys():
		var cc: Color = cr
		if not m.has(c + Vector2i(0, 1)) and c.y >= 8:
			cc = Color.WHITE
		elif not m.has(c + Vector2i(1, 0)):
			cc = cr.lightened(0.4)
		elif not m.has(c + Vector2i(-1, 0)) and c.y >= 6:
			cc = cr.darkened(0.3)
		elif not m.has(c + Vector2i(0, -1)):
			cc = cr.lightened(0.4)
		elif (c.x + c.y) % 5 == 0 and c.y < 7:
			cc = cr.darkened(0.15)
		t.set_pixel(c.x, c.y, cc)


## Кристаллы серы: лимонные ромбики — левый верхний скат светлый, правый нижний в тени,
## у вершины блик. Кристаллы непрозрачные и не светятся (в отличие от кристалла глитча).
func _paint_sulfur(t: Image, rows: Array, mirror: bool, outline: bool) -> void:
	var m: Dictionary = _mask_cells(rows, mirror, false)
	if outline:
		_outline_mask(t, m, pal("sulfur_d"))
	for c in m.keys():
		var cc: Color = pal("sulfur")
		if not m.has(c + Vector2i(0, 1)) or not m.has(c + Vector2i(1, 0)):
			cc = pal("sulfur").darkened(0.22)
		elif not m.has(c + Vector2i(0, -1)) or not m.has(c + Vector2i(-1, 0)):
			cc = pal("sulfur_hi")
		t.set_pixel(c.x, c.y, cc)


## Руды: у каждой свой УЗОР (ADR-003 § 3.2), тёмный контур 1 px и блик —
## их различают и при дальтонизме. mirror — зеркальная фактура.
func _paint_ore(t: Image, id: int, mirror: bool, rng: RandomNumberGenerator) -> void:
	if NUGGET_PAL.has(id):
		_paint_nuggets(t, id, mirror, rng.randf() < 0.5, true)
		return
	if id == IDs.T.CRYSTAL_ORE:
		_paint_crystal(t, CRYSTAL_ORE_MASK, mirror, true)
		return
	if id == IDs.T.SULFUR_ORE:
		_paint_sulfur(t, SULFUR_ORE_MASK, mirror, true)
		return
	if id == IDs.T.FOSSIL:
		_paint_bone(t, FOSSIL_MASK, mirror, true)
		return
	var p: Image = _new_tile()
	var dk: Color = Color.BLACK
	match id:
		IDs.T.COPPER_ORE:
			# медь — диагональные жилы
			var cu: Color = pal("copper")
			dk = pal("copper_d")
			for v in 3:
				var vx: int = rng.randi_range(1, 8)
				var vy: int = 1 + v * 5
				for k in 6:
					var xx: int = vx + k
					var yy: int = vy + k / 2
					if xx < 15 and yy < 14:
						p.set_pixel(xx, yy, cu)
						p.set_pixel(xx, yy + 1, cu.darkened(0.15))
				p.set_pixel(vx, vy, cu.lightened(0.35))
		IDs.T.IRON_ORE:
			# железо (кобальт) — квадратные самородки
			var fe: Color = pal("iron")
			dk = pal("iron_d")
			for v in 3:
				var nx: int = [2, 9, 5][v] + rng.randi_range(0, 1)
				var ny: int = [2, 3, 10][v]
				var nw: int = 4 if v != 2 else 5
				for yy in 3:
					for xx in nw:
						p.set_pixel(nx + xx, ny + yy, fe)
				p.set_pixel(nx, ny, fe.lightened(0.45))
				p.set_pixel(nx + nw - 1, ny + 2, fe.darkened(0.25))
		IDs.T.COAL_ORE:
			# уголь — чёрные блоки 3×2 с бликом
			dk = pal("coal").lightened(0.1)
			for v in 5:
				var cx: int = [2, 8, 11, 3, 9][v] + rng.randi_range(-1, 1)
				var cy: int = [2, 3, 8, 9, 12][v] + rng.randi_range(0, 1)
				for yy in 2:
					for xx in 3:
						p.set_pixel(cx + xx, cy + yy, pal("coal"))
				p.set_pixel(cx, cy, pal("coal_hi"))
		IDs.T.CRYSTAL_ORE:
			# кристалл — вертикальные призмы, светится
			var cr: Color = pal("crystal")
			dk = pal("crystal_d")
			for v in 3:
				var px0: int = [3, 7, 11][v]
				var ph: int = [7, 11, 6][v] + rng.randi_range(-2, 1)
				for yy in ph:
					p.set_pixel(px0, 14 - yy, cr.lightened(0.4))
					p.set_pixel(px0 + 1, 14 - yy, cr)
				p.set_pixel(px0, 14 - ph, Color.WHITE)
		IDs.T.SCRAP_ORE:
			# хлам — пластина с заклёпками
			var sc: Color = pal("scrap")
			dk = pal("scrap_d")
			for yy in 4:
				for xx in 7:
					p.set_pixel(3 + xx, 5 + yy, sc)
			for q in [Vector2i(3, 5), Vector2i(9, 5), Vector2i(3, 8), Vector2i(9, 8)]:
				p.set_pixel(q.x, q.y, dk)
			for yy in 5:
				p.set_pixel(11, 6 + yy, sc.darkened(0.2))
			p.set_pixel(6, 11, pal("hazard").darkened(0.2))
			p.set_pixel(5, 12, dk)
	# Тёмный контур вокруг узора — руда читается на любой породе.
	var src: Image = p.duplicate()
	for y in TILE_SIZE:
		for x in TILE_SIZE:
			if src.get_pixel(x, y).a > 0.0:
				continue
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q: Vector2i = Vector2i(x, y) + d
				if q.x >= 0 and q.y >= 0 and q.x < TILE_SIZE and q.y < TILE_SIZE and src.get_pixel(q.x, q.y).a > 0.0:
					p.set_pixel(x, y, dk)
					break
	if mirror:
		p.flip_x()
	t.blend_rect(p, Rect2i(0, 0, TILE_SIZE, TILE_SIZE), Vector2i.ZERO)


# --------------------------------------------------- жидкости, флора

## Светлая полупрозрачная кромка и всё более плотная синяя вода под ней.
## Ступень в четыре пикселя сохраняет фактуру, а граница тайла не даёт шва.
func _water_tile(height: int) -> Image:
	var t: Image = _new_tile()
	var shallow: Color = pal("water_top")
	var deep: Color = pal("water_deep")
	var rim: Color = pal("water_hi")
	for y in TILE_SIZE:
		var depth: int = height - TILE_SIZE + y
		if depth < 0:
			continue
		var pressure: float = clampf(float(depth / 4 * 4) / float(WATER_DEPTH * TILE_SIZE), 0.0, 1.0)
		var w: Color = shallow.lerp(deep, pressure)
		w.a = lerpf(0.55, 0.91, pressure)
		for x in TILE_SIZE:
			var c: Color = w
			if depth == 0:
				c = Color(rim, 0.95)
			elif depth == 1 and x in [1, 2, 6, 7, 8, 13]:
				c = Color(rim, 0.64)
			elif y % 4 == 2 and ((x >> 2) + (y >> 2)) % 2 == 0:
				c = w.lightened(0.08)
			t.set_pixel(x, y, c)
	return t


func _paint_lava(t: Image, rng: RandomNumberGenerator) -> void:
	var cells: PackedFloat32Array = PackedFloat32Array()
	cells.resize(64)
	for i in 64:
		cells[i] = rng.randf()
	for y in TILE_SIZE:
		for x in TILE_SIZE:
			var n: float = cells[(y >> 1) * 8 + (x >> 1)]
			var col: Color = pal("lava")
			if n > 0.82:
				col = pal("lava_hi")
			elif n < 0.18:
				col = pal("lava").darkened(0.25)
			t.set_pixel(x, y, col)


## Брёвна (тайл LOG): два бревна поперёк клетки, как стена избушки — кора тонами
## дерева сакур и яблонь (WOOD), блик сверху, тёмный стык снизу, редкий сучок.
func _paint_fiber(t: Image, rng: RandomNumberGenerator) -> void:
	for half in 2:
		var y0: int = half * 8
		for x in TILE_SIZE:
			for k in 8:
				var c: Color = WOOD
				if k == 0:
					c = WOOD_HI
				elif k == 6:
					c = WOOD_D
				elif k == 7:
					c = WOOD_OUT
				elif rng.randf() < 0.16:
					c = WOOD_D.lerp(WOOD, 0.4)   # штрихи коры
				t.set_pixel(x, y0 + k, c)
		# Сучок: тёмное колечко со светлой серединкой.
		var kx: int = rng.randi_range(2, 12)
		t.set_pixel(kx, y0 + 3, WOOD_OUT)
		t.set_pixel(kx + 1, y0 + 3, WOOD_D)
		t.set_pixel(kx, y0 + 4, WOOD_D)
		t.set_pixel(kx + 1, y0 + 2, WOOD_HI)


# --------------------------------------------------- двор у Большого дерева (ADR-012)
# Блоки дерева с домиком у лагеря (docs/home-yard.md). Три тона у каждого: основа, тень, блик —
# цвета макета двора, который смотрели дети. Кора и листва рисуются как флора: четыре
# фактуры и маска открытых сторон (_flora_tile), остальные — одной клеткой.

const YARD_BARK: Array[Color] = [Color("#7A4E36"), Color("#553422"), Color("#9C6A48")]
const YARD_LEAF: Array[Color] = [Color("#4FB89A"), Color("#2F7F72"), Color("#8FE0C0")]
const YARD_BLOSSOM: Color = Color("#FFD1E8")
const YARD_PLANK: Array[Color] = [Color("#E0B07A"), Color("#A8743E"), Color("#F6D9A8")]
const YARD_WALL: Array[Color] = [Color("#F3DDB5"), Color("#CDAE80"), Color("#FFF1D6")]
const YARD_ROOF: Array[Color] = [Color("#E0605A"), Color("#9E2E2B"), Color("#F59A8C")]
const YARD_GLOW: Array[Color] = [Color("#FFC857"), Color("#B86A1E"), Color("#FFF3C4")]
## Проволока гирлянды и кисточка под фонариком.
const YARD_WIRE: Color = Color("#6B4A3A")
const YARD_TASSEL: Color = Color("#E0605A")
## На сколько пикселей вырезан открытый край листвы в каждой точке края: у фактур узор сдвинут.
const FOLIAGE_EDGE: Array[int] = [2, 1, 0, 0, 1, 2, 1, 0, 1, 2, 2, 1, 0, 0, 1, 2]
## Фонарик гирлянды: w — проволока, d — ободок, y — бумага, h — свет, c — огонёк, t — кисточка.
const GARLAND_ART: PackedStringArray = [
	"................",
	"wwwwwwwwwwwwwwww",
	".......ww.......",
	".....dddddd.....",
	"....yyyyyyyy....",
	"...yyyhhhhyyy...",
	"...yyhhcchhyy...",
	"...yyhhcchhyy...",
	"...yyyhhhhyyy...",
	"....yyyyyyyy....",
	".....dddddd.....",
	".......tt.......",
	".......tt.......",
	"................",
	"................",
	"................",
]


## Кора: волокна сверху вниз, три борозды — у каждой фактуры на своих местах. Открытый бок
## слева светлый, справа тёмный: ствол в четыре клетки читается круглым. Сверху — спил,
## снизу — тень (свод арки под стволом).
func _bark_tile(alt: int, m: int) -> Image:
	var t: Image = _new_tile()
	var rng: RandomNumberGenerator = _rng_for(IDs.T.BARK, 0, alt)
	var base: Color = YARD_BARK[0]
	var dark: Color = YARD_BARK[1]
	var hi: Color = YARD_BARK[2]
	var n: int = TILE_SIZE - 1
	for x in TILE_SIZE:
		var tone: float = rng.randf_range(-0.07, 0.07)
		var col: Color = base.lightened(tone) if tone >= 0.0 else base.darkened(-tone)
		for y in TILE_SIZE:
			t.set_pixel(x, y, col)
	for g in 3:
		var gx: int = 2 + g * 5 + (alt + g) % 3
		var y0: int = rng.randi_range(0, 4)
		var y1: int = rng.randi_range(10, TILE_SIZE)
		for y in range(y0, y1):
			t.set_pixel(gx, y, dark)
			if y % 3 != 0:
				t.set_pixel(gx + 1, y, base.lerp(hi, 0.45))
	if alt == 2:
		# Сучок: тёмное колечко со светлой серединкой.
		_rect(t, 6, 6, 4, 3, dark)
		_rect(t, 7, 7, 2, 1, base.lerp(hi, 0.35))
	if m & 8:
		for y in TILE_SIZE:
			t.set_pixel(0, y, hi)
			t.set_pixel(1, y, base.lerp(hi, 0.5))
	if m & 2:
		for y in TILE_SIZE:
			t.set_pixel(n, y, dark.darkened(0.15))
			t.set_pixel(n - 1, y, base.lerp(dark, 0.6))
	if m & 1:
		for x in TILE_SIZE:
			t.set_pixel(x, 0, hi)
			t.set_pixel(x, 1, dark if x % 4 == 3 else base.lerp(hi, 0.4))
	if m & 4:
		for x in TILE_SIZE:
			t.set_pixel(x, n, dark.darkened(0.2))
	return t


## Дупло: кора изнутри — тёмная, без бликов. Фон клетки (back_image): арка под стволом.
func _paint_hollow(t: Image, rng: RandomNumberGenerator) -> void:
	var base: Color = YARD_BARK[1].darkened(0.28)
	var dark: Color = base.darkened(0.3)
	for x in TILE_SIZE:
		var col: Color = base.darkened(rng.randf_range(0.0, 0.12))
		for y in TILE_SIZE:
			t.set_pixel(x, y, col)
	for g in 2:
		var gx: int = 4 + g * 7
		var y0: int = rng.randi_range(0, 3)
		var y1: int = rng.randi_range(9, TILE_SIZE)
		for y in range(y0, y1):
			t.set_pixel(gx, y, dark)


## Листва: мягкая зелень с листиками и цветами. Две фактуры светлее, одна в тени — крона не
## выглядит заливкой. Открытые края неровные: сверху и слева светлая кромка, снизу и справа
## тёмная, углы скруглены.
func _foliage_tile(alt: int, m: int) -> Image:
	var t: Image = _new_tile()
	var rng: RandomNumberGenerator = _rng_for(IDs.T.FOLIAGE, 0, alt)
	var shade: float = [0.0, 0.035, -0.03, -0.07][alt % 4]
	var base: Color = YARD_LEAF[0].lightened(shade) if shade >= 0.0 else YARD_LEAF[0].darkened(-shade)
	var dark: Color = YARD_LEAF[1]
	var hi: Color = YARD_LEAF[2]
	var n: int = TILE_SIZE - 1
	_felt(t, base, base.lerp(dark, 0.45), base.lerp(hi, 0.35), rng, 0.5)
	for i in 5:
		var lx: int = rng.randi_range(1, TILE_SIZE - 3)
		var ly: int = rng.randi_range(1, TILE_SIZE - 3)
		t.set_pixel(lx, ly, hi)
		t.set_pixel(lx + 1, ly, base.lerp(hi, 0.5))
		t.set_pixel(lx, ly + 1, base.lerp(dark, 0.6))
	var blossoms: int = [2, 1, 1, 0][alt % 4]
	for i in blossoms:
		var bx: int = 3 + i * 7 + alt
		var by: int = 4 + ((i * 5 + alt * 3) % 8)
		_rect(t, bx, by, 2, 2, YARD_BLOSSOM)
		t.set_pixel(bx + 1, by + 1, YARD_BLOSSOM.darkened(0.12))
	if m == 0:
		return t
	var clear: Color = Color(0, 0, 0, 0)
	for y in TILE_SIZE:
		for x in TILE_SIZE:
			var gone: bool = false
			if (m & 1) != 0 and y < FOLIAGE_EDGE[(x + alt * 5) % TILE_SIZE]:
				gone = true
			if (m & 4) != 0 and n - y < FOLIAGE_EDGE[(x + 7 + alt * 3) % TILE_SIZE]:
				gone = true
			if (m & 8) != 0 and x < FOLIAGE_EDGE[(y + 3 + alt * 5) % TILE_SIZE]:
				gone = true
			if (m & 2) != 0 and n - x < FOLIAGE_EDGE[(y + 11 + alt * 3) % TILE_SIZE]:
				gone = true
			if (m & 9) == 9 and x + y < 4:
				gone = true
			if (m & 3) == 3 and (n - x) + y < 4:
				gone = true
			if (m & 12) == 12 and x + (n - y) < 4:
				gone = true
			if (m & 6) == 6 and (n - x) + (n - y) < 4:
				gone = true
			if gone:
				t.set_pixel(x, y, clear)
	var src: Image = t.duplicate()
	for y in TILE_SIZE:
		for x in TILE_SIZE:
			if src.get_pixel(x, y).a < 0.5:
				continue
			var up: bool = ((m & 1) != 0) if y == 0 else src.get_pixel(x, y - 1).a < 0.5
			var down: bool = ((m & 4) != 0) if y == n else src.get_pixel(x, y + 1).a < 0.5
			var left: bool = ((m & 8) != 0) if x == 0 else src.get_pixel(x - 1, y).a < 0.5
			var right: bool = ((m & 2) != 0) if x == n else src.get_pixel(x + 1, y).a < 0.5
			if down or right:
				t.set_pixel(x, y, dark)
			elif up or left:
				t.set_pixel(x, y, hi)
	return t


## Черепица: четыре ряда округлых плиток, ряды сдвинуты на полплитки. Блик по верху
## каждой плитки, тень по низу, тёмный шов между соседними.
func _paint_shingles(t: Image) -> void:
	var base: Color = YARD_ROOF[0]
	var dark: Color = YARD_ROOF[1]
	var hi: Color = YARD_ROOF[2]
	for row in 4:
		var y0: int = row * 4
		var off: int = 0 if row % 2 == 0 else 4
		for x in TILE_SIZE:
			var k: int = posmod(x - off, 8)
			var seam: bool = k == 7
			var corner: bool = k == 0 or k == 6
			t.set_pixel(x, y0, dark if seam else hi)
			t.set_pixel(x, y0 + 1, dark if seam else base)
			t.set_pixel(x, y0 + 2, dark if seam or corner else base.lerp(dark, 0.18))
			t.set_pixel(x, y0 + 3, dark.darkened(0.12) if seam or corner else dark)


## Клетка гирлянды: m — с каких сторон рядом нет листвы (World._side_open). В кроне фонарик
## висит среди листьев — фон тот же, что у листвы, с резным краем к пустым сторонам; сквозь
## «дырку» в кроне ночью светила планета, и фонарик казался бледным квадратом. Сам по себе
## (в домике, под веткой, в воздухе; m = 15) — фон прозрачный.
func _garland_tile(alt: int, m: int) -> Image:
	var t: Image = _new_tile() if m == 15 else _foliage_tile(alt, m)
	_paint_garland(t)
	return t


## Гирлянда: проволока по верху клетки — соседние клетки срастаются в нитку огней — и
## бумажный фонарик посередине. Рисуется поверх того, что уже есть в клетке.
func _paint_garland(t: Image) -> void:
	var cols: Dictionary = {"w": YARD_WIRE, "d": YARD_GLOW[1], "y": YARD_GLOW[0], "h": YARD_GLOW[2],
			"c": Color.WHITE, "t": YARD_TASSEL}
	for y in GARLAND_ART.size():
		var row: String = GARLAND_ART[y]
		for x in row.length():
			var ch: String = row[x]
			if cols.has(ch):
				t.set_pixel(x, y, cols[ch])


## Фоны клетки со своим рисунком (World.SHEATH_PLANK и дальше) — по порядку клеток их атласа.
const BACK_CODES: Array[int] = [2, 3]


## Атлас фонов: по клетке на код из BACK_CODES, в ряд (World._build_sheath_layer).
func back_texture() -> ImageTexture:
	var img: Image = Image.create_empty(BACK_CODES.size() * TILE_SIZE, TILE_SIZE, false, Image.FORMAT_RGBA8)
	for k in BACK_CODES.size():
		img.blit_rect(back_image(BACK_CODES[k]), Rect2i(0, 0, TILE_SIZE, TILE_SIZE), Vector2i(k * TILE_SIZE, 0))
	return ImageTexture.create_from_image(img)


## Дощатая стенка — фон клетки (обшивка с кодом World.SHEATH_PLANK): доски стоймя, светлее
## настила, чтобы домик читался домиком. Не тайл: клетка за ней остаётся воздухом.
## Дупло (код World.SHEATH_HOLLOW) — тёмная кора изнутри.
func back_image(code: int) -> Image:
	var t: Image = _new_tile()
	if code == 3:
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = 0x44555045   # «DUPE»: рисунок один и тот же в каждом запуске
		_paint_hollow(t, rng)
		return t
	if code != 2:
		return t
	var base: Color = YARD_WALL[0]
	var dark: Color = YARD_WALL[1]
	var hi: Color = YARD_WALL[2]
	for y in TILE_SIZE:
		for x in TILE_SIZE:
			var k: int = x % 4
			var col: Color = base
			if k == 0:
				col = hi
			elif k == 3:
				col = dark
			t.set_pixel(x, y, col)
	for q in [Vector2i(1, 3), Vector2i(5, 11), Vector2i(9, 6), Vector2i(13, 13), Vector2i(2, 14), Vector2i(10, 1)]:
		t.set_pixel(q.x, q.y, base.lerp(dark, 0.55))
	return t


# --------------------------------------------------- флора (ADR-003 V2, #104)
# «Свечник» — тот же TREE (стебель) и LEAVES (шляпки): оба не твёрдые, проходимость
# и форма дерева в мире прежние (World._place_tree). Меняется только рисунок:
#  * стебель — узкий столб STEM_W px посреди клетки, вокруг пусто;
#  * шляпка — плита CAP_H px в верхней части клетки, ниже просвет. Ряды кроны
#    читаются стопкой квадратных шляпок-дождевиков (ADR-003 § 4.1), а в просвете
#    шляпок над стволом стебель дорисовывает декор-слой (scripts/world/decor.gd);
#  * верх ствола (над ним шляпка) несёт нижнюю шляпку кроны поперёк стебля.
# Варианты — по маске открытых сторон (как у породы V1) и 4 фактуры. Край тайла прямой.

const CAP_H: int = 9          ## высота шляпки в клетке, px
const STEM_X: int = 6         ## левый край стебля в клетке, px (декор рисует так же)
const STEM_W: int = 4         ## ширина стебля, px


## Маска «лица» флоры для галереи: шляпка — одиночная (открыты верх и бока), стебель — середина,
## гирлянда — сама по себе, без листвы вокруг.
func _flora_face(id: int) -> int:
	if id == IDs.T.GARLAND:
		return 15
	return 1 | 2 | 8 if id == IDs.T.LEAVES else 0


## Клетка флоры: id — TREE или LEAVES, alt — фактура, m — маска открытых сторон.
func _flora_tile(id: int, alt: int, m: int) -> Image:
	# Кора и листва Большого дерева (ADR-012) рисуются тем же порядком: фактура и маска.
	if id == IDs.T.BARK:
		return _bark_tile(alt, m)
	if id == IDs.T.FOLIAGE:
		return _foliage_tile(alt, m)
	if id == IDs.T.GARLAND:
		return _garland_tile(alt, m)
	var t: Image = _new_tile()
	if id == IDs.T.TREE:
		paint_flora_stem(t, 0, TILE_SIZE, alt)
		if m & 1:
			# Над стеблем шляпка или пусто — это верх ствола: нижняя шляпка кроны.
			# Бока не скругляем: у широкой кроны слева и справа та же шляпка.
			_paint_cap_slab(t, false)
	else:
		_paint_cap_slab(t, (m & 1) != 0)
		if m & 4:
			# Нижняя шляпка столбца: пластинки длиннее.
			for x in range(1, TILE_SIZE, 4):
				t.set_pixel(x, CAP_H + 1, pal("fl1_d").darkened(0.15))
	return t


## Стебель свечника в строках y0..y1-1: светлый левый край, тень справа, кольца роста.
func paint_flora_stem(t: Image, y0: int, y1: int, alt: int) -> void:
	var f: Color = pal("fl3")
	var cols: Array = [f.lightened(0.12), f, f.darkened(0.05), f.darkened(0.22)]
	for y in range(y0, y1):
		for k in STEM_W:
			t.set_pixel(STEM_X + k, y, cols[k])
	# Розовое кольцо роста — у половины фактур, на своей высоте.
	if alt % 2 == 1:
		var ry: int = 3 + alt * 3
		if ry >= y0 and ry < y1:
			for k in STEM_W:
				t.set_pixel(STEM_X + k, ry, pal("fl1"))
	# Волокно: тёмная черточка посреди стебля.
	var wy: int = (5 + alt * 5) % TILE_SIZE
	if wy >= y0 and wy + 2 < y1:
		t.set_pixel(STEM_X + 1, wy, f.darkened(0.14))
		t.set_pixel(STEM_X + 1, wy + 1, f.darkened(0.14))


## Шляпка-плита CAP_H px сверху клетки: блик сверху, тёмная кромка снизу, под ней —
## пластинки через пиксель; кремовые споровые пятна (на верхней шляпке больше).
## Бока не выделяем: сосед-стебель для маски тоже «открыт», а шляпка через него
## должна идти без шва. Все края — прямые.
func _paint_cap_slab(t: Image, top: bool) -> void:
	var c: Color = pal("fl1")
	var d: Color = pal("fl1_d")
	for y in CAP_H:
		for x in TILE_SIZE:
			var col: Color = c
			if y == 0:
				col = c.lightened(0.2)
			elif y == CAP_H - 1:
				col = d
			elif y == CAP_H - 2 and x % 2 == 0:
				col = c.lerp(d, 0.45)
			t.set_pixel(x, y, col)
	for x in range(0, TILE_SIZE, 2):
		t.set_pixel(x, CAP_H, d.darkened(0.15))
	var spots: int = 3 if top else 1
	var tips: Array[Vector2i] = []
	var used: Array = []
	for i in spots:
		var sx: int = 2 + i * 5
		var sy: int = 3 if i != 1 else 5
		if not top:
			sx = 6
			sy = 4
		used.append(sx)
		_rect(t, sx, sy, 2, 2, pal("fl3"))
		t.set_pixel(sx + 1, sy + 1, pal("fl3").darkened(0.12))
		tips.append(Vector2i(sx + 1, sy + 1))
	# Споры — после всех пятен: соседнее пятно затирало бы угол. Ночью шейдер
	# эмиссии зажигает пиксель bio, если слева и сверху розовая шляпка.
	for tip in tips:
		t.set_pixel(tip.x, tip.y, pal("bio"))


# --------------------------------------------------- постройки

func _rect(t: Image, x: int, y: int, w: int, h: int, c: Color) -> void:
	t.fill_rect(Rect2i(x, y, w, h), c)


## Блок с фаской: светлый верх/лево, тёмный низ/право.
func _paint_block(t: Image, base: Color, rng: RandomNumberGenerator) -> void:
	for y in TILE_SIZE:
		for x in TILE_SIZE:
			var c: Color = base.lightened(rng.randf_range(-0.04, 0.04))
			if x == 0 or y == 0:
				c = c.lightened(0.2)
			if x == TILE_SIZE - 1 or y == TILE_SIZE - 1:
				c = c.darkened(0.25)
			t.set_pixel(x, y, c)


func _paint_built(t: Image, id: int, rng: RandomNumberGenerator) -> void:
	var mt: Color = pal("metal")
	var md: Color = pal("metal_d")
	var mh: Color = pal("metal_hi")
	var fr: Color = pal("frame")
	match id:
		IDs.T.STEEL:
			# Настил мастерской котиков: две кремовые доски, шов между ними, один стык на
			# верхней доске и медные гвоздики. Раньше это была плита базы людей — эмаль
			# с жёлтой полосой разметки и заклёпками рамы (аудит декабря 2026, § 2).
			var plank: Color = mt.lerp(pal("hazard"), 0.16)
			var seam: Color = md.lerp(PLANK_SEAM, 0.35)
			_rect(t, 0, 0, 16, 16, plank)
			_rect(t, 0, 0, 16, 1, mh)
			_rect(t, 0, 7, 16, 1, seam)
			_rect(t, 0, 8, 16, 1, plank.lightened(0.35))
			_rect(t, 0, 15, 16, 1, seam)
			_rect(t, 5, 1, 1, 6, seam)
			for q in [Vector2i(2, 3), Vector2i(8, 3), Vector2i(13, 3), Vector2i(3, 11), Vector2i(12, 11)]:
				t.set_pixel(q.x, q.y, PLANK_NAIL)
			for q in [Vector2i(10, 5), Vector2i(11, 5), Vector2i(6, 13), Vector2i(7, 13)]:
				t.set_pixel(q.x, q.y, plank.darkened(0.08))
		IDs.T.PANEL:
			# Стенная панель: рёбра эмали на тёмном.
			_rect(t, 0, 0, 16, 16, md)
			for x in range(1, 16, 4):
				_rect(t, x, 0, 2, 16, mt)
			_rect(t, 0, 0, 16, 1, mh)
			_rect(t, 0, 15, 16, 1, fr)
		IDs.T.STEEL_WALL:
			# Клёпаная стальная плита рамного цвета: шов посередине, заклёпки по углам.
			_paint_block(t, fr, rng)
			for x in TILE_SIZE:
				t.set_pixel(x, 8, fr.darkened(0.3))
			for q in [Vector2i(2, 2), Vector2i(13, 2), Vector2i(2, 13), Vector2i(13, 13)]:
				t.set_pixel(q.x, q.y, mh)
		IDs.T.TERMINAL:
			# Терминал котиков: ушки над корпусом, экран со строчками и кнопка-лапка.
			# Был серый ящик с экраном — пульт базы людей. Тайл твёрдый, поэтому остаётся
			# сплошным квадратом (ADR-003, проверка V1): ушки — светлые на тёмной верхней
			# полосе, а не вырез в прозрачность.
			_rect(t, 0, 0, 16, 4, TERMINAL_BACK)
			for ear_x in [1, 10]:
				_rect(t, ear_x, 2, 5, 2, mh)
				_rect(t, ear_x + 1, 1, 3, 1, mh)
				_rect(t, ear_x + 2, 0, 1, 1, mh)
				_rect(t, ear_x + 2, 1, 1, 3, TERMINAL_EAR)
			_rect(t, 0, 4, 16, 12, md)
			_rect(t, 0, 4, 16, 1, mh)
			_rect(t, 2, 6, 12, 5, pal("screen"))
			for l in 2:
				_rect(t, 3, 7 + l * 2, rng.randi_range(4, 9), 1, pal("screen_hi"))
			# Лапка: подушечка и три пальчика.
			_rect(t, 3, 13, 3, 2, pal("hazard"))
			for toe_x in [2, 4, 6]:
				t.set_pixel(toe_x, 12, pal("hazard"))
			_rect(t, 9, 13, 2, 2, fr)
			_rect(t, 12, 13, 2, 2, fr)
		IDs.T.RELAY_CORE:
			_rect(t, 0, 0, 16, 16, fr)
			_rect(t, 1, 1, 14, 14, md)
			_rect(t, 4, 4, 8, 8, pal("bio"))
			_rect(t, 6, 6, 4, 4, Color.WHITE)
		IDs.T.GLASS:
			var g: Color = pal("water_hi")
			_rect(t, 0, 0, 16, 16, Color(g.r, g.g, g.b, 0.3))
			_rect(t, 0, 0, 16, 1, fr)
			_rect(t, 0, 15, 16, 1, fr)
			_rect(t, 0, 0, 1, 16, fr)
			_rect(t, 15, 0, 1, 16, fr)
			for k in 4:
				t.set_pixel(3 + k, 9 - k, Color(1, 1, 1, 0.7))
				t.set_pixel(4 + k, 12 - k, Color(1, 1, 1, 0.45))
		IDs.T.LIGHT_CRYSTAL:
			# Фонарь Мурграда (рисунок детей): кольцо, тёмная рама, огонёк за стеклом.
			paint_lantern(t, 2, 0)
		IDs.T.COPPER_BLOCK:
			_paint_block(t, pal("copper").darkened(0.08), rng)
			for k in 5:
				t.set_pixel(4 + k, 9 - k, pal("copper").lightened(0.3))
		IDs.T.IRON_BLOCK:
			# Блок — из слитков: серебристый металл (руда кремовая, слиток — нет).
			_paint_block(t, IRON_METAL.lerp(mt, 0.25), rng)
			_rect(t, 3, 3, 4, 3, IRON_METAL.lerp(mh, 0.5))
		IDs.T.CRYSTAL_BLOCK:
			_paint_block(t, pal("crystal_d"), rng)
			for v in 3:
				_rect(t, 3 + v * 4, 3 + v, 2, 10 - v, pal("crystal"))
				t.set_pixel(3 + v * 4, 3 + v, Color.WHITE)
		IDs.T.AIRLOCK:
			# Закрытая дверь: плита рамы с жёлто-тёмной полосой посередине.
			_paint_block(t, md.darkened(0.25), rng)
			for x in TILE_SIZE:
				var stripe: Color = pal("hazard") if int(x / 4) % 2 == 0 else fr.darkened(0.4)
				t.set_pixel(x, 7, stripe)
				t.set_pixel(x, 8, stripe)
		IDs.T.AIRLOCK_OPEN:
			# Открытая дверь: только рама, середина прозрачна.
			var od: Color = md.darkened(0.25)
			_rect(t, 0, 0, 2, 16, od)
			_rect(t, 14, 0, 2, 16, od)
			_rect(t, 0, 0, 16, 2, od)
			_rect(t, 0, 14, 16, 2, od)
			_rect(t, 2, 1, 12, 1, pal("hazard"))
		IDs.T.VENT_GRATE:
			# Решётка: планки эмали, между ними темнота шахты.
			for y in TILE_SIZE:
				var slat: int = y % 4
				var c: Color = Color(0.10, 0.08, 0.10, 0.85)
				if slat == 0:
					c = mt
				elif slat == 1:
					c = md
				_rect(t, 0, y, 16, 1, c)
		IDs.T.ROOM_PANEL:
			# Панель игрока: светлая плита с крестом шва, не рёбра руинной панели.
			_rect(t, 0, 0, 16, 16, mt)
			_rect(t, 0, 0, 16, 1, mh)
			_rect(t, 0, 15, 16, 1, md)
			_rect(t, 0, 0, 1, 16, mh)
			_rect(t, 15, 0, 1, 16, md)
			_rect(t, 7, 2, 2, 12, md)
			_rect(t, 2, 7, 12, 2, md)
		IDs.T.DOOR:
			# Закрытая дверь: плита и полоса поперёк, не шлюзовая «зебра».
			_paint_block(t, Color(0.42, 0.32, 0.18), rng)
			_rect(t, 6, 2, 4, 12, Color(0.62, 0.46, 0.24))
			_rect(t, 11, 8, 2, 2, pal("hazard"))
		IDs.T.DOOR_OPEN:
			# Открытая дверь: косяк, середина прозрачна — луч и герой проходят.
			var wood: Color = Color(0.42, 0.32, 0.18)
			_rect(t, 0, 0, 3, 16, wood)
			_rect(t, 13, 0, 3, 16, wood)
			_rect(t, 0, 0, 16, 2, wood)
			_rect(t, 0, 14, 16, 2, wood)
			_rect(t, 11, 7, 2, 2, pal("hazard"))
		IDs.T.LIGHT_DOOR:
			# Дверь на луче: стальная рама, бирюзовое стекло-«глазок» посередине —
			# тёмный, пока луча нет (дверь заперта). Видно, что это не деревянная дверь.
			var ldf: Color = pal("frame")
			_rect(t, 0, 0, 16, 16, ldf)
			_rect(t, 1, 1, 14, 14, pal("metal_d"))
			_rect(t, 2, 2, 12, 12, pal("metal"))
			_rect(t, 2, 2, 12, 1, pal("metal_hi"))
			_rect(t, 7, 1, 2, 14, pal("metal_d"))
			_rect(t, 5, 5, 6, 6, ldf)
			_rect(t, 6, 6, 4, 4, pal("screen"))
			_rect(t, 6, 6, 2, 1, pal("bio").darkened(0.45))
		IDs.T.LIGHT_DOOR_OPEN:
			# Открыта лучом: створки разъехались к краям, глазок горит бирюзой.
			var fr2: Color = pal("frame")
			_rect(t, 0, 0, 3, 16, fr2)
			_rect(t, 13, 0, 3, 16, fr2)
			_rect(t, 1, 1, 1, 14, pal("metal"))
			_rect(t, 14, 1, 1, 14, pal("metal"))
			_rect(t, 0, 0, 16, 2, fr2)
			_rect(t, 0, 14, 16, 2, fr2)
			_rect(t, 6, 0, 4, 2, pal("bio"))


# --------------------------------------------------- читаемость (ADR-003 § 5)

## Дейтеранопия: матрица Machado et al. 2009 (тяжесть 1.0) в sRGB — та же, что
## у tools/style_concepts.gd (_deutan).
static func deutan(c: Color) -> Color:
	return Color(clampf(0.367322 * c.r + 0.860646 * c.g - 0.227968 * c.b, 0.0, 1.0),
			clampf(0.280085 * c.r + 0.672501 * c.g + 0.047413 * c.b, 0.0, 1.0),
			clampf(-0.011820 * c.r + 0.042940 * c.g + 0.968881 * c.b, 0.0, 1.0))


## sRGB → CIE Lab (D65).
static func to_lab(c: Color) -> Vector3:
	var lin: Array = []
	for v in [c.r, c.g, c.b]:
		lin.append(v / 12.92 if v <= 0.04045 else pow((v + 0.055) / 1.055, 2.4))
	var x: float = (0.4124 * lin[0] + 0.3576 * lin[1] + 0.1805 * lin[2]) / 0.95047
	var y: float = 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]
	var z: float = (0.0193 * lin[0] + 0.1192 * lin[1] + 0.9505 * lin[2]) / 1.08883
	var f: Array = []
	for t in [x, y, z]:
		f.append(pow(t, 1.0 / 3.0) if t > 0.008856 else 7.787 * t + 16.0 / 116.0)
	return Vector3(116.0 * f[1] - 16.0, 500.0 * (f[0] - f[1]), 200.0 * (f[1] - f[2]))


## ΔE (CIE76) между двумя цветами.
static func delta_e(a: Color, b: Color) -> float:
	return to_lab(a).distance_to(to_lab(b))


## Цвета руд для проверки читаемости (ADR-003 § 5): ключ палитры по тайлу.
const ORE_PAL: Dictionary = {
	IDs.T.COPPER_ORE: "copper", IDs.T.IRON_ORE: "iron", IDs.T.COAL_ORE: "coal",
	IDs.T.CRYSTAL_ORE: "crystal", IDs.T.SCRAP_ORE: "scrap", IDs.T.SULFUR_ORE: "sulfur",
}


# ------------------------------------------------------- ТЕКСТУРЫ ПРЕДМЕТОВ

## Иконка предмета из готовой картинки (MachineIcons: постройка, как она стоит в мире).
func set_item_image(id: int, img: Image) -> void:
	# Та же текстура, новая картинка: кто уже держит иконку (панели, предмет на земле),
	# сразу видит новую, а не освобождённую старую.
	var tex: ImageTexture = item_textures.get(id)
	if tex != null:
		tex.set_image(img)
	else:
		item_textures[id] = ImageTexture.create_from_image(img)


func item_texture(id: int) -> ImageTexture:
	if item_textures.has(id):
		return item_textures[id]
	var def: Dictionary = item_def(id)
	var img: Image = Image.create_empty(TILE_SIZE, TILE_SIZE, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 4242 + id * 131
	var col: Color = def.get("color", Color.MAGENTA)
	var place: String = String(def.get("place", ""))
	if place.begins_with("tile:"):
		img = block_icon(int(place.substr(5)))
	else:
		_paint_item(img, String(def.get("shape", "lump")), col, rng)
		outline_icon(img)
		if Balance.rented(id):
			_rent_tag(img)
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	item_textures[id] = tex
	return tex


## Бирка проката в левом верхнем углу иконки: жёлтый ярлычок с дырочкой в тёмном контуре.
func _rent_tag(img: Image) -> void:
	for y in 5:
		for x in 6:
			img.set_pixel(x, y, ICON_OUT)
	for y in range(1, 4):
		for x in range(1, 5):
			img.set_pixel(x, y, Color("#FFD86E"))
	img.set_pixel(1, 2, ICON_OUT)


## Кусок породы для иконок: неровный ком 11×9, свет слева сверху (3 тона).
func _chunk(img: Image, tones: Array, rng: RandomNumberGenerator) -> void:
	for y in range(3, 14):
		for x in range(2, 14):
			var d: float = Vector2((float(x) - 7.5) / 6.0, (float(y) - 8.5) / 5.2).length()
			if d > 1.0 - rng.randf_range(0.0, 0.08):
				continue
			var lit: float = (float(x) - 7.5) * 0.08 + (float(y) - 8.5) * 0.12
			var tc: Color = tones[1]
			if lit < -0.35:
				tc = tones[0]
			elif lit > 0.35:
				tc = tones[2]
			_px(img, x, y, tc)


## Тёмный контур иконок и кромка блоков: тот же сливовый, что у героев и домиков.
const ICON_OUT: Color = Color("#2A1E24")


## Иконка блока = сам блок, как он выглядит в мире (лицо тайла в биоме луга), со
## скруглённой тёмной кромкой: в рюкзаке и в мире один и тот же рисунок.
func block_icon(tid: int) -> Image:
	var vk: int = _tile_vkind(tid)
	var mask: int = 0
	if vk == VK.TOP or tid == IDs.T.SAND or tid == IDs.T.GRASS:
		mask = 1
	if tid == IDs.T.GARLAND:
		mask = _flora_face(tid)   # в рюкзаке — сам фонарик, без листвы вокруг
	var img: Image = variant_image(tid, 0, 0, mask)
	var n: int = TILE_SIZE - 1
	for k in TILE_SIZE:
		for p in [Vector2i(k, 0), Vector2i(k, n), Vector2i(0, k), Vector2i(n, k)]:
			var c: Color = img.get_pixel(p.x, p.y)
			# Прозрачное (стекло, решётка) кромку не получает целиком — только рамку.
			img.set_pixel(p.x, p.y, ICON_OUT if c.a > 0.05 or tid == IDs.T.GLASS else c)
	for p2 in [Vector2i(0, 0), Vector2i(n, 0), Vector2i(0, n), Vector2i(n, n)]:
		img.set_pixel(p2.x, p2.y, Color(0, 0, 0, 0))
	return img


## Контур 1 px вокруг силуэта иконки (по четырём соседям): все предметы читаются
## одинаково на любом фоне — в рюкзаке, в хотбаре и на земле.
static func outline_icon(img: Image) -> void:
	var w: int = img.get_width()
	var h: int = img.get_height()
	var src: Image = img.duplicate()
	for y in h:
		for x in w:
			if src.get_pixel(x, y).a > 0.1:
				continue
			for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q: Vector2i = Vector2i(x, y) + o
				if q.x >= 0 and q.y >= 0 and q.x < w and q.y < h and src.get_pixel(q.x, q.y).a > 0.5:
					img.set_pixel(x, y, ICON_OUT)
					break


func _paint_item(img: Image, shape: String, c: Color, rng: RandomNumberGenerator) -> void:
	match shape:
		"nug_coal", "nug_iron", "nug_copper":
			# Сырьё — самородки с рисунка детей, как в жиле.
			_paint_nuggets(img, int(NUGGET_SHAPES[shape]), false, false, true)
		"crystal_claw":
			_paint_crystal(img, CRYSTAL_ICON_MASK, false, false)
		"sulfur":
			# Сера — горка лимонных кристаллов, как в жиле.
			_paint_sulfur(img, SULFUR_ICON_MASK, false, false)
		"bone":
			# Кость (#1263) — косточка наискось во всю иконку, как в окаменелости.
			_paint_bone(img, BONE_ICON_MASK, false, false)
		"latex":
			# Сок каучука: белая капля над деревянной плошкой, в плошке — молочный сок.
			for p in [Vector2i(8, 1), Vector2i(7, 2), Vector2i(8, 2), Vector2i(7, 3), Vector2i(8, 3), Vector2i(9, 3),
					Vector2i(7, 4), Vector2i(8, 4), Vector2i(9, 4), Vector2i(8, 5)]:
				_px(img, p.x, p.y, c if p.x < 9 else c.darkened(0.14))
			_px(img, 7, 3, Color.WHITE)
			var bowl: Color = Color("#A9744A")
			for y in range(8, 14):
				var inset: int = [0, 0, 0, 1, 2, 3][y - 8]
				for x in range(3 + inset, 13 - inset):
					var bc: Color = bowl
					if x <= 4 + inset:
						bc = bowl.lightened(0.22)
					elif x >= 11 - inset or y == 13:
						bc = bowl.darkened(0.25)
					_px(img, x, y, bc)
			for x in range(4, 12):
				_px(img, x, 8, c if x < 10 else c.darkened(0.12))
			_px(img, 5, 8, Color.WHITE)
		"ore":
			# Кусок породы пещер (сиреневый камень) с самородками руды — как жила в мире.
			_chunk(img, [pal("m_hi"), pal("m_base"), pal("m_dark")], rng)
			for s in [Vector2i(5, 6), Vector2i(9, 5), Vector2i(7, 9), Vector2i(10, 9)]:
				var sp: Vector2i = s + Vector2i(rng.randi_range(-1, 0), rng.randi_range(0, 1))
				_px(img, sp.x, sp.y, c)
				_px(img, sp.x + 1, sp.y, c.lightened(0.3))
				_px(img, sp.x, sp.y + 1, c.darkened(0.25))
				_px(img, sp.x + 1, sp.y + 1, c)
		"block":
			for y in range(TILE_SIZE):
				for x in range(TILE_SIZE):
					var cc: Color = c.lightened(rng.randf_range(-0.06, 0.06))
					if x == 0 or y == 0:
						cc = cc.lightened(0.2)
					if x == TILE_SIZE - 1 or y == TILE_SIZE - 1:
						cc = cc.darkened(0.22)
					_px(img, x, y, cc)
		"ingot":
			# Слиток-брусок: светлая верхняя грань, лицевая грань, тень справа и снизу.
			for x in range(4, 12):
				_px(img, x, 5, c.lightened(0.45))
				_px(img, x, 6, c.lightened(0.3))
			_px(img, 3, 6, c.lightened(0.3))
			for y in range(7, 11):
				for x in range(2, 14):
					var ic: Color = c
					if x >= 12:
						ic = c.darkened(0.25)
					elif y == 7:
						ic = c.lightened(0.1)
					_px(img, x, y, ic)
			for x in range(2, 14):
				_px(img, x, 11, c.darkened(0.4))
			_px(img, 4, 8, c.lightened(0.55))
			_px(img, 5, 8, c.lightened(0.4))
		"plate":
			for y in range(5, 11):
				for x in range(3, 13):
					_px(img, x, y, c.lightened(0.22 if y == 5 else 0.0))
		"shard":
			# Друза: три кристалла-столбика с гранями, как в жиле кристалла в мире.
			for spec in [[4, 6, 3], [7, 2, 3], [10, 5, 3]]:
				var x0: int = int(spec[0])
				var top: int = int(spec[1])
				var w: int = int(spec[2])
				for y in range(top, 14):
					for x in range(x0, x0 + w):
						var sc: Color = c
						if x == x0:
							sc = c.lightened(0.35)
						elif x == x0 + w - 1:
							sc = c.darkened(0.25)
						if y == top:
							sc = Color("#E8FFF8") if x == x0 + w / 2 else c.lightened(0.2)
						_px(img, x, y, sc)
			for x in range(3, 14):
				_px(img, x, 14, c.darkened(0.45))
		"lump":
			for y in range(TILE_SIZE):
				for x in range(TILE_SIZE):
					var d: float = Vector2(x - 7.5, y - 8.0).length()
					if d < 5.2 + rng.randf_range(-0.6, 0.6):
						_px(img, x, y, c.lightened(rng.randf_range(-0.08, 0.12)))
		"pile":
			for y in range(6, 15):
				var half: int = 6 - int((y - 6) * 0.5)
				for x in range(8 - half, 8 + half):
					_px(img, x, y, c.lightened(rng.randf_range(-0.05, 0.08)))
		"log":
			# Бревно наискось: кора тонами дерева, справа — спил с годовыми кольцами.
			for y in range(5, 12):
				for x in range(1, 11):
					var bc: Color = WOOD
					if y == 5:
						bc = WOOD_HI
					elif y >= 10:
						bc = WOOD_D
					elif rng.randf() < 0.2:
						bc = WOOD_D.lerp(WOOD, 0.4)
					_px(img, x, y, bc)
			for y in range(4, 13):
				for x in range(10, 15):
					var dd: float = Vector2(float(x) - 12.0, (float(y) - 8.0) * 0.6).length()
					if dd <= 2.6:
						var rc: Color = Color("#E8C08A") if dd < 0.9 or (dd > 1.6 and dd < 2.1) else Color("#C89260")
						_px(img, x, y, rc)
			_px(img, 12, 8, WOOD_D)
		"coal":
			# Уголь: угловатый тёмный ком с синими бликами.
			_chunk(img, [Color("#4A4452"), Color("#2A2630"), Color("#16131A")], rng)
			for s in [Vector2i(6, 5), Vector2i(7, 5), Vector2i(10, 8), Vector2i(5, 10)]:
				_px(img, s.x, s.y, Color("#C8CEE8"))
		"scrap":
			# Хлам: гаечка-шестерёнка и болтик — обломки станции из руин.
			var gc: Color = c
			for y in range(3, 12):
				for x in range(2, 11):
					var r: float = Vector2(float(x) - 6.0, float(y) - 7.0).length()
					var tooth: bool = (x == 6 or y == 7) and r <= 4.6
					if (r <= 3.4 or tooth) and r > 1.2:
						_px(img, x, y, gc.lightened(0.2) if x + y < 12 else gc)
			for y in range(9, 14):
				_px(img, 12, y, gc.darkened(0.15))
			for x in range(11, 14):
				_px(img, x, 9, gc.lightened(0.25))
		"glass":
			for y in range(TILE_SIZE):
				for x in range(TILE_SIZE):
					var g: Color = c
					g.a = 0.4
					if x == 0 or y == 0 or x == TILE_SIZE - 1 or y == TILE_SIZE - 1:
						g.a = 0.95
					_px(img, x, y, g)
		"circuit":
			for y in range(3, 13):
				for x in range(3, 13):
					_px(img, x, y, c.darkened(0.3))
			for i in 3:
				for x in range(4, 12):
					_px(img, x, 4 + i * 3, c)
			_px(img, 6, 6, Color(0.15, 0.15, 0.18))
			_px(img, 9, 9, Color(0.15, 0.15, 0.18))
		"cell":
			for y in range(4, 13):
				for x in range(5, 11):
					_px(img, x, y, c)
			_px(img, 7, 2, c)
			_px(img, 8, 2, c)
			_px(img, 7, 13, c.lightened(0.4))
		"drill":
			for y in range(3, 9):
				for x in range(3, 13):
					_px(img, x, y, Color(0.55, 0.58, 0.63))
			for y in range(9, 15):
				var half: int = int((y - 8) * 0.9)
				for x in range(8 - half, 8 + half):
					_px(img, x, y, Color(0.75, 0.78, 0.82))
		"smelter":
			for y in range(2, 14):
				for x in range(2, 14):
					_px(img, x, y, Color(0.72, 0.42, 0.28).darkened(0.1))
			for y in range(8, 13):
				for x in range(5, 11):
					_px(img, x, y, Color(0.95, 0.55, 0.15))
		"assembler":
			for y in range(3, 13):
				for x in range(3, 13):
					_px(img, x, y, Color(0.45, 0.62, 0.78))
			for i in 5:
				_px(img, 5 + i, 8, Color(0.9, 0.95, 1.0))
				_px(img, 8, 5 + i, Color(0.9, 0.95, 1.0))
		"belt":
			for y in range(4, 12):
				for x in range(1, 15):
					_px(img, x, y, Color(0.30, 0.30, 0.33))
			for i in 3:
				_px(img, 3 + i * 4, 6, c)
				_px(img, 3 + i * 4, 7, c)
				_px(img, 3 + i * 4, 8, c)
		"chest":
			for y in range(4, 13):
				for x in range(2, 14):
					_px(img, x, y, c)
			for x in range(2, 14):
				_px(img, x, 8, c.darkened(0.3))
			_px(img, 7, 8, Color(0.85, 0.75, 0.35))
		"gen":
			for y in range(3, 13):
				for x in range(3, 13):
					_px(img, x, y, c)
			for i in 4:
				_px(img, 8, 4 + i, Color(1.0, 0.9, 0.4))
				_px(img, 9 - i, 4 + i, Color(1.0, 0.9, 0.4))
				_px(img, 8 + i, 4 + i, Color(1.0, 0.9, 0.4))
		"solar":
			for y in range(3, 12):
				for x in range(2, 14):
					_px(img, x, y, Color(0.20, 0.32, 0.60))
			for x in range(6, 10):
				_px(img, x, 2, Color(0.8, 0.85, 0.9))
			for x in range(7, 9):
				_px(img, x, 12, Color(0.8, 0.85, 0.9))
		"lamp":
			paint_lantern(img, 2, 0)   # фонарь — как в мире
		"flower_lamp":
			# Фонарик-цветок: стеклянный бутон цвета лепестка на ножке с листком, латунные
			# донце и шапочка (в окне значок рисует сама постройка — MachineIcons).
			var brass: Color = Color("#C8743A")
			var stem: Color = Color("#4E9A4A")
			for y in range(13, 16):
				_px(img, 7, y, stem)
				_px(img, 8, y, stem.darkened(0.15))
			for x in range(9, 12):
				_px(img, x, 14, stem.lightened(0.15))
			for x in range(3, 13):
				_px(img, x, 11, brass)
				_px(img, x, 12, brass.darkened(0.3))
			for y in range(2, 11):
				var half: int = 5 if y >= 4 and y <= 8 else 4
				for x in range(8 - half, 8 + half):
					var edge: bool = x == 8 - half or x == 8 + half - 1 or y == 2 or y == 10
					_px(img, x, y, c.darkened(0.45) if edge else c)
			for p in [Vector2i(5, 4), Vector2i(5, 5), Vector2i(5, 6), Vector2i(7, 5), Vector2i(8, 5), Vector2i(7, 6), Vector2i(8, 6)]:
				_px(img, p.x, p.y, c.lightened(0.5))
			for x in range(6, 10):
				_px(img, x, 0, brass.darkened(0.3))
				_px(img, x, 1, brass)
		"pie":
			# Вишнёвый пирог: золотистая корочка, решётка из теста, вишенки в окошках.
			var crust: Color = Color("#E0A458")
			var crust_d: Color = Color("#B07034")
			var berry: Color = Color("#D81E50")
			for y in range(7, 13):
				var inset: int = 1 if y == 7 or y == 12 else 0
				for x in range(2 + inset, 14 - inset):
					_px(img, x, y, crust_d if y == 12 else crust)
			for x in range(3, 13):
				_px(img, x, 6, crust_d)
			for x in [4, 7, 10]:
				_px(img, x, 8, berry)
				_px(img, x + 1, 10, berry)
			for x in range(3, 13, 3):
				_px(img, x, 9, Color("#FFE0A0"))
		"bread":
			# Хлеб (#1203): румяная буханка, сверху три косых надреза, низ потемнее.
			var cut: Color = Color("#F6DDA8")
			for y in range(5, 13):
				for x in range(1, 15):
					var ex: float = (float(x) - 7.5) / 6.6
					var ey: float = (float(y) - 8.8) / 3.9
					if ex * ex + ey * ey > 1.0:
						continue
					var bc: Color = c
					if ey < -0.45:
						bc = c.lightened(0.25)
					elif ey > 0.55:
						bc = c.darkened(0.25)
					_px(img, x, y, bc)
			for k in 3:
				var x0: int = 4 + k * 3
				_px(img, x0, 8, cut)
				_px(img, x0 + 1, 7, cut)
				_px(img, x0 + 2, 6, cut)
		"apple_pie":
			# Яблочный пирог (#1203): сплошная золотая крышка с надрезами, бортик потемнее, рядом
			# яблочко с листиком — чтобы не спутать с вишнёвым (у того решётка и вишенки).
			var slit: Color = Color("#8A5A2A")
			for y in range(6, 13):
				var inset: int = 2 if y == 6 else (1 if y == 7 or y == 12 else 0)
				for x in range(2 + inset, 14 - inset):
					var pc: Color = c
					if y >= 11:
						pc = c.darkened(0.3)
					elif y <= 7 or x <= 3:
						pc = c.lightened(0.3)
					_px(img, x, y, pc)
			for p in [Vector2i(6, 8), Vector2i(7, 9), Vector2i(9, 8), Vector2i(10, 9)]:
				_px(img, p.x, p.y, slit)
			var apple: Color = Color("#E03A3A")
			for p in [Vector2i(11, 2), Vector2i(12, 2), Vector2i(10, 3), Vector2i(11, 3), Vector2i(12, 3), Vector2i(13, 3),
					Vector2i(10, 4), Vector2i(11, 4), Vector2i(12, 4), Vector2i(13, 4), Vector2i(11, 5), Vector2i(12, 5)]:
				_px(img, p.x, p.y, apple)
			_px(img, 11, 3, apple.lightened(0.45))
			_px(img, 12, 1, Color("#6A4A2A"))
			_px(img, 13, 1, Color("#58B848"))
		"flashlight":
			# Фонарик-светлячок (#1229): медный корпус с ручкой сверху, стеклянное окошко, в нём —
			# светлячок (тёплое жёлтое ядро); от окошка вправо — лучик.
			var case: Color = Color("#C87533")
			for y in range(5, 14):
				for x in range(3, 10):
					var cc: Color = case
					if x == 3:
						cc = case.lightened(0.3)
					elif x == 9 or y == 13:
						cc = case.darkened(0.3)
					_px(img, x, y, cc)
			for x in range(4, 9):
				_px(img, x, 2, case.darkened(0.2))
			_px(img, 4, 3, case.darkened(0.2))
			_px(img, 8, 3, case.darkened(0.2))
			_px(img, 4, 4, case.darkened(0.2))
			_px(img, 8, 4, case.darkened(0.2))
			for y in range(7, 12):
				for x in range(4, 9):
					_px(img, x, y, Color("#FFF4C0"))
			for p in [Vector2i(6, 9), Vector2i(5, 9), Vector2i(6, 8), Vector2i(7, 9), Vector2i(6, 10)]:
				_px(img, p.x, p.y, c)
			_px(img, 6, 9, Color("#FFFFFF"))
			for k in 3:
				_px(img, 10 + k, 8 - k, Color(1.0, 0.95, 0.6, 0.9 - 0.25 * float(k)))
				_px(img, 10 + k, 10 + k, Color(1.0, 0.95, 0.6, 0.9 - 0.25 * float(k)))
		"milk":
			# Молоко (#1216): глиняный кувшинчик с белым молоком у горлышка и ручкой справа.
			var jug: Color = Color("#C98B5A")
			for y in range(5, 15):
				var half: int = 3 if y <= 6 else (5 if y <= 12 else 4)
				for x in range(7 - half, 7 + half):
					var jc: Color = jug
					if x <= 7 - half:
						jc = jug.lightened(0.3)
					elif x >= 7 + half - 1 or y == 14:
						jc = jug.darkened(0.25)
					_px(img, x, y, jc)
			for x in range(4, 10):
				_px(img, x, 4, c)
				_px(img, x, 5, c.darkened(0.08))
			_px(img, 4, 3, c)
			for y in range(7, 12):
				_px(img, 13, y, jug.darkened(0.25))
			_px(img, 12, 7, jug.darkened(0.25))
			_px(img, 12, 11, jug.darkened(0.25))
			for x in range(4, 9):
				_px(img, x, 9, Color("#FFFFFF"))
		"pancake":
			# Блинчики (#1216): стопка из трёх румяных блинов, сверху капля мёда.
			for k in 3:
				var y0: int = 12 - k * 3
				for y in range(y0, y0 + 3):
					for x in range(2 + k % 2, 14 - (k + 1) % 2):
						var pc: Color = c
						if y == y0 + 2:
							pc = c.darkened(0.3)
						elif y == y0:
							pc = c.lightened(0.25)
						_px(img, x, y, pc)
			for p in [Vector2i(7, 5), Vector2i(8, 5), Vector2i(9, 6), Vector2i(8, 6), Vector2i(9, 7)]:
				_px(img, p.x, p.y, Color("#F2A622"))
		"net":
			# Сачок (#1210): палка наискось из левого нижнего угла, сверху — обруч, внутри сетка
			# ромбиками, мешок сетки свисает вправо вниз.
			var stick: Color = Color("#9A6A3A")
			for k in 7:
				_px(img, 2 + k, 14 - k, stick)
				_px(img, 3 + k, 14 - k, stick.darkened(0.25))
			var hoop: Vector2 = Vector2(10.5, 5.5)
			for y in TILE_SIZE:
				for x in TILE_SIZE:
					var d: Vector2 = Vector2(float(x) + 0.5, float(y) + 0.5) - hoop
					var r: float = d.length()
					if r > 4.6:
						continue
					if r > 3.6:
						_px(img, x, y, Color("#C08A4A"))
					elif (x + y) % 2 == 0:
						_px(img, x, y, c)
			for p in [Vector2i(12, 10), Vector2i(13, 10), Vector2i(12, 11), Vector2i(13, 11), Vector2i(13, 12)]:
				if (p.x + p.y) % 2 == 0:
					_px(img, p.x, p.y, c.darkened(0.15))
				else:
					_px(img, p.x, p.y, c.darkened(0.35))
		"cookie":
			# Кокосовое печенье (#1203): три кругляша горкой, у каждого тёмная кромка и белая
			# кокосовая стружка сверху.
			for cc in [Vector2(10.0, 5.5), Vector2(5.0, 10.0), Vector2(10.5, 11.0)]:
				for y in TILE_SIZE:
					for x in TILE_SIZE:
						var d: Vector2 = Vector2(float(x) + 0.5, float(y) + 0.5) - (cc as Vector2)
						var r: float = d.length()
						if r > 3.7:
							continue
						var kc: Color = c
						if r > 2.9:
							kc = c.darkened(0.4)
						elif d.x + d.y < -1.6:
							kc = c.lightened(0.25)
						_px(img, x, y, kc)
				for o in [Vector2i(-1, -1), Vector2i(1, -1), Vector2i(0, 1)]:
					_px(img, int((cc as Vector2).x) + o.x, int((cc as Vector2).y) + o.y, Color("#FFF6E8"))
		# --- ADR-001 (#24): иконки новых предметов ---
		"inserter":
			# Стойка и рука с захватом.
			for y in range(9, 14):
				for x in range(5, 11):
					_px(img, x, y, Color(0.35, 0.37, 0.42))
			for i in 6:
				_px(img, 7 + i, 8 - i, c)
				_px(img, 8 + i, 8 - i, c.darkened(0.2))
			_px(img, 13, 2, c.lightened(0.3))
			_px(img, 12, 3, c.lightened(0.3))
		"analyzer":
			for y in range(3, 13):
				for x in range(3, 13):
					_px(img, x, y, c.darkened(0.35))
			for y in range(5, 11):
				for x in range(5, 11):
					_px(img, x, y, c)
			_px(img, 8, 8, Color(1.0, 1.0, 1.0, 0.9))
		"turret":
			for y in range(9, 14):
				for x in range(3, 13):
					_px(img, x, y, c.darkened(0.3))
			for y in range(5, 9):
				for x in range(5, 11):
					_px(img, x, y, c)
			for x in range(9, 15):
				_px(img, x, 6, c.lightened(0.3))
			_px(img, 14, 5, Color(0.5, 0.9, 1.0))
		"floodlight":
			for y in range(8, 14):
				_px(img, 7, y, Color(0.40, 0.42, 0.48))
				_px(img, 8, y, Color(0.40, 0.42, 0.48))
			for y in range(2, 8):
				for x in range(3, 13):
					_px(img, x, y, c if y > 3 else c.lightened(0.3))
		"wall":
			_paint_item(img, "block", c, rng)
			for p in [Vector2i(2, 2), Vector2i(13, 2), Vector2i(2, 13), Vector2i(13, 13)]:
				_px(img, p.x, p.y, c.lightened(0.4))
			for x in range(TILE_SIZE):
				_px(img, x, 8, c.darkened(0.3))
		"airlock":
			_paint_item(img, "block", Color(0.30, 0.33, 0.38), rng)
			for x in range(TILE_SIZE):
				var stripe: Color = c if int(x / 4) % 2 == 0 else Color(0.12, 0.12, 0.14)
				_px(img, x, 7, stripe)
				_px(img, x, 8, stripe)
		"grate":
			for y in range(2, 14):
				for x in range(2, 14):
					_px(img, x, y, c if y % 4 < 2 else Color(0.06, 0.07, 0.09))
		"deep_drill":
			_paint_item(img, "drill", c, rng)
			for y in range(3, 9):
				for x in range(3, 13):
					_px(img, x, y, c)
			_px(img, 5, 5, Color(0.4, 1.0, 0.5))
		"antenna":
			for y in range(6, 15):
				_px(img, 7, y, Color(0.55, 0.58, 0.63))
				_px(img, 8, y, Color(0.55, 0.58, 0.63))
			for i in 4:
				_px(img, 4 + i, 6 - i, c)
				_px(img, 11 - i, 6 - i, c)
			_px(img, 7, 2, c.lightened(0.4))
			_px(img, 8, 2, c.lightened(0.4))
		"blackbox":
			# Шкатулка теней: коробочка с крышкой и золотой застёжкой, из-под крышки торчит
			# записка. Раньше — оранжевый «чёрный ящик» людей с глазами-полосами и огоньком.
			for y in range(2, 5):
				for x in range(5, 10):
					_px(img, x, y, Color("#FFF6E0"))
			for x in range(6, 9):
				_px(img, x, 3, Color("#B9A58C"))
			for y in range(5, 13):
				for x in range(3, 13):
					var bc2: Color = c
					if y <= 6:
						bc2 = c.lightened(0.28 if y == 5 else 0.14)
					elif y == 7:
						bc2 = c.darkened(0.35)
					elif x == 12 or y == 12:
						bc2 = c.darkened(0.3)
					_px(img, x, y, bc2)
			for y in range(7, 10):
				for x in range(7, 9):
					_px(img, x, y, Color("#F2C84B"))
			_px(img, 7, 8, Color("#9A6A1E"))
		"burner":
			# Корпус и окно топки; носик вправо — туда бьёт луч.
			for y in range(3, 13):
				for x in range(2, 11):
					_px(img, x, y, c.darkened(0.15))
			for y in range(6, 11):
				for x in range(4, 9):
					_px(img, x, y, Color("#FFD86E"))
			for y in range(6, 10):
				_px(img, 11, y, c.darkened(0.35))
				_px(img, 12, y, c.darkened(0.35))
			_px(img, 13, 7, Color("#FFD86E"))
			_px(img, 14, 7, Color("#FFD86E"))
		"rainbow_core":
			# Тёмный куб и семь дуг по верху — тот же силуэт, что у постройки в мире.
			for y in range(5, 14):
				for x in range(3, 13):
					_px(img, x, y, Color(0.16, 0.17, 0.20))
			for y in range(6, 13):
				for x in range(4, 12):
					_px(img, x, y, Color(0.10, 0.11, 0.14))
			# Цвета — те же, что у лучей, в порядке радуги; седьмой — белый.
			var arcs: Array[Color] = []
			for mask in BeamColors.RAINBOW:
				arcs.append(BeamColors.COLOR[mask])
			arcs.append(Color.WHITE)
			for i in arcs.size():
				_px(img, 3 + i, 3, arcs[i])
				_px(img, 3 + i, 4, arcs[i].darkened(0.25))
		"pharos":
			# Башня с линзой сверху: ребёнок отличает маяк от горелки по силуэту.
			for y in range(8, 15):
				for x in range(4, 12):
					_px(img, x, y, c.darkened(0.2))
			for y in range(3, 8):
				for x in range(5, 11):
					_px(img, x, y, Color("#FFD86E"))
			_px(img, 7, 2, Color("#FFD86E"))
			_px(img, 8, 2, Color("#FFD86E"))
		"mirror":
			# Корпус и яркая диагональ «/»: ребёнок видит, куда повернёт луч.
			for y in range(3, 13):
				for x in range(3, 13):
					_px(img, x, y, c.darkened(0.25))
			for i in range(2, 12):
				_px(img, i, 14 - i, Color(0.92, 0.96, 1.0))
				_px(img, i + 1, 14 - i, Color(0.75, 0.86, 0.95))
		"mixer":
			# Три тёмных входа и яркий выход вправо — цвет смеси.
			for y in range(3, 13):
				for x in range(3, 12):
					_px(img, x, y, c.darkened(0.3))
			for y in range(4, 7):
				_px(img, 3, y, Color(0.18, 0.20, 0.24))
			for x in range(4, 8):
				_px(img, x, 11, Color(0.18, 0.20, 0.24))
			for y in range(9, 12):
				_px(img, 3, y, Color(0.18, 0.20, 0.24))
			for y in range(6, 10):
				_px(img, 12, y, Color(1.0, 1.0, 0.55))
				_px(img, 13, y, Color(1.0, 0.95, 0.45))
		"siren":
			# Короб и рупор сверху: ребёнок отличает сирену от маяка по воронке.
			for y in range(7, 15):
				for x in range(4, 12):
					_px(img, x, y, c.darkened(0.2))
			for y in range(4, 8):
				for x in range(5, 11):
					_px(img, x, y, c)
			for y in range(2, 5):
				for x in range(6, 10):
					_px(img, x, y, Color("#FFD86E"))
			_px(img, 7, 1, Color("#FFD86E"))
			_px(img, 8, 1, Color("#FFD86E"))
			_px(img, 12, 10, Color(0.3, 0.95, 0.55))
		"lens":
			# Круглое стекло в ободке: блеск — белая точка, не квадрат маяка.
			for y in range(3, 13):
				for x in range(3, 13):
					var dx: int = x - 8
					var dy: int = y - 8
					if dx * dx + dy * dy > 22:
						continue
					_px(img, x, y, c.darkened(0.15))
			for y in range(5, 11):
				for x in range(5, 11):
					var dx: int = x - 8
					var dy: int = y - 8
					if dx * dx + dy * dy > 10:
						continue
					_px(img, x, y, Color(0.75, 0.92, 1.0, 0.85))
			_px(img, 6, 6, Color(1.0, 1.0, 1.0))
			_px(img, 7, 6, Color(1.0, 1.0, 1.0))
		"prism":
			# Треугольник в корпусе: белый входит, три цвета выходят.
			for y in range(3, 13):
				for x in range(3, 13):
					_px(img, x, y, c.darkened(0.35))
			for row in range(8):
				var y: int = 4 + row
				var half: int = row / 2
				for x in range(8 - half, 8 + half + 1):
					var stripe: Color = Color(1.0, 0.85, 0.45)
					if x < 7:
						stripe = Color(0.50, 1.0, 0.82)
					elif x > 8:
						stripe = Color(0.45, 0.95, 1.0)
					_px(img, x, y, stripe)
		"collector":
			# Стеклянная крышка и квадратное солнце — днём даёт белый луч.
			for y in range(6, 13):
				for x in range(3, 13):
					_px(img, x, y, c.darkened(0.2))
			for y in range(4, 7):
				for x in range(3, 13):
					_px(img, x, y, Color(0.62, 0.82, 0.92))
			_px(img, 7, 2, Color("#FFD86E"))
			_px(img, 8, 2, Color("#FFD86E"))
			_px(img, 7, 3, Color("#FFD86E"))
			_px(img, 8, 3, Color("#FFD86E"))
		"accumulator":
			# Корпус и шкала цвета: запас луча виден на предмете.
			for y in range(3, 13):
				for x in range(3, 13):
					_px(img, x, y, c.darkened(0.25))
			for y in range(6, 11):
				_px(img, 7, y, Color.WHITE)
				_px(img, 8, y, Color.WHITE)
		"fiber":
			# Свёрнутый пучок: выпуск грядки виден и в руке.
			for y in range(3, 13):
				_px(img, 6, y, c.darkened(0.15))
				_px(img, 7, y, c)
				_px(img, 9, y, c.lightened(0.12))
			for x in range(5, 11):
				_px(img, x, 4, c.lightened(0.25))
				_px(img, x, 11, c.darkened(0.2))
		"panel":
			# Ребристая пластина: тот же предмет, что выйдет из пресса.
			for y in range(4, 12):
				for x in range(3, 13):
					_px(img, x, y, c.lightened(0.16 if y == 4 else 0.0))
			for y in range(5, 11, 2):
				_px(img, 4, y, c.darkened(0.25))
				_px(img, 8, y, c.darkened(0.25))
				_px(img, 11, y, c.darkened(0.25))
		"door":
			# Створка с ручкой: ставится закрытой.
			for y in range(3, 13):
				for x in range(5, 11):
					_px(img, x, y, c)
			_px(img, 9, 8, Color(0.95, 0.82, 0.35))
			_px(img, 9, 9, Color(0.95, 0.82, 0.35))
		"sheath":
			# Тонкая накладка на стену (фон, не стена): три тона и заклёпки по углам, как у
			# остальных предметов. Раньше — плоский полупрозрачный прямоугольник с одной линией.
			for y in range(4, 12):
				for x in range(2, 14):
					var sc: Color = c
					if y == 4:
						sc = c.lightened(0.3)
					elif y == 11 or x == 13:
						sc = c.darkened(0.3)
					elif (x + y) % 4 == 0:
						sc = c.darkened(0.12)
					_px(img, x, y, sc)
			for p in [Vector2i(3, 5), Vector2i(12, 5), Vector2i(3, 10), Vector2i(12, 10)]:
				_px(img, p.x, p.y, c.lightened(0.5))
		"press":
			# Плита со щелью: вход и выход читаются ещё в руке.
			for y in range(4, 13):
				for x in range(3, 13):
					_px(img, x, y, c.darkened(0.2))
			for x in range(4, 12):
				_px(img, x, 8, Color(0.18, 0.16, 0.14))
			_px(img, 2, 7, Color(0.72, 0.86, 0.42))
			_px(img, 2, 8, Color(0.72, 0.86, 0.42))
			_px(img, 13, 7, Color(0.86, 0.84, 0.72))
			_px(img, 13, 8, Color(0.86, 0.84, 0.72))
		"ice":
			for y in range(2, 14):
				for x in range(2, 14):
					_px(img, x, y, c if (x + y) % 7 > 1 else Color("#F2FCFF"))
			for x in range(2, 14):
				_px(img, x, 2, Color("#FFFFFF"))
				_px(img, x, 13, c.darkened(0.25))
		"mush_cap":
			# Шляпка гриба: красный купол с белыми пятнами и пластинками снизу.
			for y in range(3, 12):
				var hw2: int = mini(6, 2 + (y - 3))
				for x in range(8 - hw2, 8 + hw2):
					_px(img, x, y, c if y > 4 else c.lightened(0.25))
			for x in range(2, 14):
				_px(img, x, 12, c.darkened(0.35))
				if x % 2 == 0:
					_px(img, x, 13, c.darkened(0.5))
			for s in [Vector2i(5, 5), Vector2i(9, 4), Vector2i(10, 8), Vector2i(6, 9)]:
				_px(img, s.x, s.y, Color("#FFF4EA"))
				_px(img, s.x + 1, s.y, Color("#FFF4EA"))
		"mushroom":
			# Гриб-боровичок: бурая шляпка, светлая ножка.
			for y in range(9, 15):
				for x in range(6, 10):
					_px(img, x, y, Color("#F2E6D0") if x < 9 else Color("#D8C8AE"))
			for y in range(3, 10):
				var hw3: int = mini(6, 2 + (y - 3))
				for x in range(8 - hw3, 8 + hw3):
					_px(img, x, y, c if y > 4 else c.lightened(0.2))
			for x in range(3, 13):
				_px(img, x, 9, c.darkened(0.3))
			_px(img, 6, 5, Color("#FFF4EA"))
		"spore":
			# Спора: сиреневый шарик с бирюзовой искрой.
			for y in range(4, 13):
				for x in range(4, 13):
					if Vector2(x - 8, y - 8).length() <= 4.2:
						_px(img, x, y, c if (x + y) % 5 != 0 else c.lightened(0.3))
			_px(img, 6, 6, Color("#7FE6D2"))
			_px(img, 7, 6, Color("#E8FFF8"))
			_px(img, 10, 10, c.darkened(0.3))
		"worm_scale":
			# Чешуйка червя: округлая пластинка с бликом и светящимся пятнышком.
			var scale_hw: Array = [2, 4, 5, 5, 5, 5, 4, 4, 3, 2, 1]
			for y in range(3, 14):
				var shw: int = int(scale_hw[y - 3])
				for x in range(8 - shw, 8 + shw):
					var scc: Color = c
					if x < 8 - shw + 2 or y < 5:
						scc = c.lightened(0.3)
					elif x >= 8 + shw - 2 or y > 10:
						scc = c.darkened(0.25)
					_px(img, x, y, scc)
			for sp2 in [Vector2i(7, 7), Vector2i(8, 7), Vector2i(7, 8)]:
				_px(img, sp2.x, sp2.y, Color("#7FE6D2"))
			_px(img, 8, 8, Color("#E8FFF8"))
		"worm_tooth", "worm_drill":
			# Снаряжение червя: клык остриём вниз на ободке. Зуб — серый камень на меди,
			# бур — бирюзовый кристалл с витками на железе.
			var drill: bool = shape == "worm_drill"
			var rim: Color = Color("#D9DDE4") if drill else Color("#C8743A")
			for x in range(2, 14):
				_px(img, x, 2, rim.lightened(0.25))
				_px(img, x, 3, rim)
				_px(img, x, 4, rim.darkened(0.3))
			for y in range(5, 15):
				var thw: int = maxi(1, 5 - (y - 5) / 2)
				for x in range(8 - thw, 8 + thw):
					var tc: Color = c
					if x == 8 - thw:
						tc = c.lightened(0.35)
					elif x == 8 + thw - 1:
						tc = c.darkened(0.3)
					elif drill and (x + y) % 3 == 0:
						tc = Color("#E8FFF8")
					_px(img, x, y, tc)
		"cone":
			# Шишка: чешуйки ёлочкой.
			for y in range(3, 14):
				var hw: int = 1 + mini(y - 3, 13 - y) / 2
				for x in range(8 - hw, 8 + hw + 1):
					_px(img, x, y, c if (x + y) % 2 == 0 else c.darkened(0.3))
			_px(img, 8, 2, Color("#4E7A3A"))
			_px(img, 9, 1, Color("#4E7A3A"))
		"flask", "flask_water":
			# Склянка: круглое донце, узкое горлышко с пробкой; с водой — голубая вода до плечиков.
			var glass: Color = c
			var rim: Color = c.darkened(0.45)
			for y in range(7, 15):
				var hw: int = [3, 4, 5, 5, 5, 5, 4, 3][y - 7]
				for x in range(8 - hw, 8 + hw):
					var edge: bool = x == 8 - hw or x == 8 + hw - 1 or y == 14
					var water: bool = shape == "flask_water" and y >= 9 and not edge
					_px(img, x, y, rim if edge else (Color("#4FA3D9") if water else glass.lightened(0.35)))
			for y in range(3, 7):
				_px(img, 6, y, rim)
				_px(img, 9, y, rim)
				_px(img, 7, y, glass.lightened(0.35))
				_px(img, 8, y, glass.lightened(0.35))
			for x in range(6, 10):
				_px(img, x, 2, Color("#B07A4A"))   # пробка
				_px(img, x, 1, Color("#8A5A34"))
			_px(img, 6, 9, Color.WHITE)   # блик на стекле
			_px(img, 6, 10, Color.WHITE)
		"flask_potion":
			# Склянка зелья (ADR-029 § 19): та же склянка, внутри до плечиков — зелье своего цвета.
			var fglass: Color = Color("#BFE3EC")
			var frim: Color = fglass.darkened(0.45)
			for y in range(7, 15):
				var fhw: int = [3, 4, 5, 5, 5, 5, 4, 3][y - 7]
				for x in range(8 - fhw, 8 + fhw):
					var fedge: bool = x == 8 - fhw or x == 8 + fhw - 1 or y == 14
					var fill: bool = y >= 9 and not fedge
					_px(img, x, y, frim if fedge else (c if fill else fglass.lightened(0.35)))
			for y in range(3, 7):
				_px(img, 6, y, frim)
				_px(img, 9, y, frim)
				_px(img, 7, y, fglass.lightened(0.35))
				_px(img, 8, y, fglass.lightened(0.35))
			for x in range(6, 10):
				_px(img, x, 2, Color("#B07A4A"))   # пробка
				_px(img, x, 1, Color("#8A5A34"))
			_px(img, 6, 9, c.lightened(0.5))   # блик на зелье
			_px(img, 7, 11, Color.WHITE)   # пузырёк
		"bucket", "bucket_water", "bucket_fish":
			# Жестяное ведро с дужкой; с водой — голубая гладь, с рыбкой — из воды торчит хвост.
			for y in range(6, 14):
				var inset: int = 0 if y < 10 else 1
				for x in range(3 + inset, 13 - inset):
					_px(img, x, y, c.lightened(0.18) if x <= 4 + inset else (c.darkened(0.22) if x >= 11 - inset else c))
			for x in range(2, 14):
				_px(img, x, 5, c.lightened(0.3))
			for p in [Vector2i(3, 4), Vector2i(3, 3), Vector2i(4, 2), Vector2i(5, 1), Vector2i(6, 1), Vector2i(7, 1),
					Vector2i(8, 1), Vector2i(9, 1), Vector2i(10, 1), Vector2i(11, 2), Vector2i(12, 3), Vector2i(12, 4)]:
				_px(img, p.x, p.y, c.darkened(0.4))
			if shape != "bucket":
				for x in range(3, 13):
					_px(img, x, 5, Color("#8FD0E0"))
					_px(img, x, 6, Color("#6FA7B0"))
			if shape == "bucket_fish":
				for p2 in [Vector2i(6, 4), Vector2i(7, 4), Vector2i(8, 4), Vector2i(7, 3), Vector2i(8, 3)]:
					_px(img, p2.x, p2.y, Color("#F0A040"))
				_px(img, 9, 2, Color("#D8842A"))
				_px(img, 9, 3, Color("#D8842A"))
				_px(img, 10, 2, Color("#D8842A"))
		"storage":
			# Доска на ножке: лист со списком и галочками, сверху — красный нос котолёта.
			for y in range(9, 15):
				_px(img, 7, y, c.darkened(0.35))
				_px(img, 8, y, c.darkened(0.35))
			for y in range(3, 10):
				for x in range(2, 14):
					_px(img, x, y, c)
			for x in range(2, 14):
				_px(img, x, 3, c.lightened(0.25))
				_px(img, x, 9, c.darkened(0.3))
			for y in range(4, 9):
				for x in range(4, 12):
					_px(img, x, y, Color("#F4EAD2"))
			for k in 3:
				_px(img, 5, 4 + k * 2 - (1 if k == 0 else 0) + 1, Color("#3FAE5A"))
				for x in range(7, 11):
					_px(img, x, 5 + k * 1, Color("#8E7A66"))
			_px(img, 12, 1, Color("#E8483A"))
			_px(img, 11, 2, Color("#E8483A"))
			_px(img, 12, 2, Color("#E8483A"))
			_px(img, 13, 2, Color("#E8483A"))
		"spore_bed":
			# Лоток и росток: грядка узнаётся до установки.
			for y in range(7, 13):
				for x in range(3, 13):
					_px(img, x, y, c.darkened(0.25))
			for y in range(4, 8):
				_px(img, 7, y, Color(0.62, 0.84, 0.38))
				_px(img, 8, y, Color(0.78, 0.92, 0.48))
			_px(img, 6, 5, Color(0.55, 0.78, 0.32))
			_px(img, 9, 5, Color(0.55, 0.78, 0.32))
		"apple":
			# Красное яблоко с листиком и бликом.
			for y in range(5, 14):
				for x in range(3, 13):
					var dx: float = float(x) - 7.5
					var dy: float = float(y) - 9.5
					if dx * dx + dy * dy > 22.0:
						continue
					_px(img, x, y, c if dx < 2.0 else c.darkened(0.2))
			_px(img, 5, 7, Color(1, 1, 1, 0.9))
			_px(img, 8, 3, Color("#6A4030"))
			_px(img, 8, 4, Color("#6A4030"))
			_px(img, 9, 3, Color("#5CB88A"))
			_px(img, 10, 3, Color("#5CB88A"))
		"seed":
			# Семечко-капелька цвета дерева и зелёный росток сверху.
			for y in range(6, 14):
				for x in range(4, 12):
					var sx: float = float(x) - 7.5
					var sy: float = float(y) - 10.0
					if sx * sx * 1.6 + sy * sy > 14.0 + (y - 6) * 0.6:
						continue
					_px(img, x, y, c.lightened(0.2) if sx < -1.0 else (c.darkened(0.18) if sx > 1.5 else c))
			_px(img, 6, 8, Color(1, 1, 1, 0.7))
			for y in range(2, 6):
				_px(img, 8, y, Color("#5CB88A"))
			_px(img, 9, 2, Color("#7ACB3A"))
			_px(img, 10, 3, Color("#7ACB3A"))
			_px(img, 7, 3, Color("#7ACB3A"))
		"coconut":
			# Мохнатый коричневый кокос: светлая сторона, три «глазка».
			for y in range(4, 14):
				for x in range(3, 13):
					var cx: float = float(x) - 7.5
					var cy: float = float(y) - 8.5
					if cx * cx + cy * cy > 24.0:
						continue
					var shade: Color = c.lightened(0.18) if cx + cy < -2.0 else (c.darkened(0.2) if cx + cy > 4.0 else c)
					_px(img, x, y, shade)
			_px(img, 6, 6, Color("#3A2418"))
			_px(img, 9, 6, Color("#3A2418"))
			_px(img, 7, 8, Color("#3A2418"))
			_px(img, 5, 5, Color(1, 1, 1, 0.5))
		"cherry":
			# Две вишенки на веточках.
			for p in [Vector2i(5, 10), Vector2i(10, 11)]:
				for y in range(p.y - 2, p.y + 3):
					for x in range(p.x - 2, p.x + 3):
						if absi(x - p.x) + absi(y - p.y) <= 3:
							_px(img, x, y, c)
				_px(img, p.x - 1, p.y - 1, Color(1, 1, 1, 0.85))
			for i in 6:
				_px(img, 6 + i / 2, 8 - i, Color("#5C7A3A"))
				_px(img, 10 - i / 3, 9 - i, Color("#5C7A3A"))
		"flower":
			# Цветок на стебле: пять лепестков, жёлтая серединка.
			for y in range(9, 15):
				_px(img, 8, y, Color("#5CB88A"))
			_px(img, 9, 12, Color("#7ACB3A"))
			_px(img, 10, 11, Color("#7ACB3A"))
			for o in [Vector2i(0, -3), Vector2i(-3, -1), Vector2i(3, -1), Vector2i(-2, 2), Vector2i(2, 2)]:
				for y in range(-1, 2):
					for x in range(-1, 2):
						_px(img, 8 + o.x + x, 6 + o.y + y, c)
			for y in range(5, 8):
				for x in range(7, 10):
					_px(img, x, y, Color("#FFE27A"))
		"petal":
			# Лепесток света: круглый сверху, к черешку сходится в точку; жилка посередине и
			# светлый край — будто ещё светится.
			var petal_hw: Array = [2, 4, 5, 5, 5, 5, 4, 4, 3, 2, 1, 1]
			for y in range(2, 14):
				var phw: int = int(petal_hw[y - 2])
				for x in range(8 - phw, 8 + phw):
					var pc: Color = c
					if x >= 8 + phw - 1 or y == 13:
						pc = c.darkened(0.22)
					elif x == 8 - phw:
						pc = c.lightened(0.3)
					elif x == 8 and y >= 6:
						pc = c.darkened(0.14)
					_px(img, x, y, pc)
			for p in [Vector2i(5, 4), Vector2i(6, 4), Vector2i(5, 5)]:
				_px(img, p.x, p.y, Color(1, 1, 1, 0.75))
		"petal_rainbow":
			# Радужный лепесток: та же форма, полосы шести цветов радуги сверху вниз.
			var bands: Array = [Color("#FF5A52"), Color("#FFE14D"), Color("#5BE07A"), Color("#5CF2F2"), Color("#4D9BFF"),
					Color("#F06BE8")]
			var rainbow_hw: Array = [2, 4, 5, 5, 5, 5, 4, 4, 3, 2, 1, 1]
			for y in range(2, 14):
				var rhw: int = int(rainbow_hw[y - 2])
				var band: Color = bands[(y - 2) / 2]
				for x in range(8 - rhw, 8 + rhw):
					var rc: Color = band
					if x >= 8 + rhw - 1 or y == 13:
						rc = band.darkened(0.22)
					elif x == 8 - rhw:
						rc = band.lightened(0.3)
					_px(img, x, y, rc)
			for p in [Vector2i(5, 4), Vector2i(6, 4), Vector2i(5, 5)]:
				_px(img, p.x, p.y, Color(1, 1, 1, 0.75))
		"light_bud":
			# Росток света: стебелёк с двумя листьями и светлый бутон (в мире его красит луч).
			for y in range(8, 15):
				_px(img, 8, y, c.darkened(0.15))
			for p in [Vector2i(6, 11), Vector2i(5, 10), Vector2i(6, 10), Vector2i(10, 12), Vector2i(11, 11), Vector2i(10, 11)]:
				_px(img, p.x, p.y, c)
			var bud: Color = Color("#FFF3B0")
			for y in range(3, 9):
				var bhw: int = 2 if y >= 4 and y <= 6 else 1
				for x in range(8 - bhw, 8 + bhw + 1):
					_px(img, x, y, bud if x <= 8 else bud.darkened(0.16))
			_px(img, 7, 4, Color.WHITE)
			_px(img, 8, 2, bud.lightened(0.3))
		"elytra":
			# Два крыла рядом, острые концы вниз — как элитры Minecraft: ребёнок
			# узнаёт их в рюкзаке с первого взгляда. Ряд: [y, левый край левого крыла].
			var rows: Array = [[2, 5], [3, 4], [4, 3], [5, 2], [6, 2], [7, 2], [8, 2],
					[9, 2], [10, 2], [11, 2], [12, 2], [13, 2]]
			var inner: Array = [7, 7, 7, 7, 7, 6, 6, 5, 5, 4, 3, 2]
			for i in rows.size():
				var y: int = int(rows[i][0])
				var x0: int = int(rows[i][1])
				var x1: int = int(inner[i])
				for x in range(x0, x1 + 1):
					var col: Color = c
					if x == x0 or y == 2:
						col = c.lightened(0.28)
					elif (x + y) % 4 == 0:
						col = c.darkened(0.28)
					_px(img, x, y, col)
					_px(img, 15 - x, y, col)
		"shaper":
			# Шейпер: деревянная ручка наискось, стальная лопатка-треугольник ◢ — та самая
			# горка, которую он лепит из снежного блока; на лопатке — снежок.
			for i in 7:
				_px(img, 2 + i, 13 - i, WOOD_D if i % 2 == 0 else WOOD)
				_px(img, 3 + i, 13 - i, WOOD_HI if i < 3 else WOOD)
			for y in range(2, 10):
				for x in range(16 - y + 1, 15):
					var bc: Color = Color("#C8D2DE")
					if x == 15 - y + 2:
						bc = Color("#F2F6FB")
					elif x == 14 or y == 9:
						bc = Color("#7E8CA4")
					_px(img, x, y, bc)
			_px(img, 12, 5, PAL["snow_hi"])
			_px(img, 13, 4, PAL["snow"])
		"sled":
			# Санки сбоку: красное сиденье из реек, ножки и стальной полоз с завитком спереди.
			for x in range(2, 13):
				_px(img, x, 6, c.lightened(0.3))
				_px(img, x, 7, c)
				_px(img, x, 8, c.darkened(0.25))
			for lx in [3, 7, 11]:
				_px(img, lx, 9, Color("#5E6B78"))
				_px(img, lx, 10, Color("#5E6B78"))
			for x in range(1, 14):
				_px(img, x, 11, Color("#C8D2DE") if x < 12 else Color("#9AA6B6"))
			_px(img, 14, 10, Color("#C8D2DE"))
			_px(img, 15, 9, Color("#C8D2DE"))
			_px(img, 15, 8, Color("#9AA6B6"))
			_px(img, 14, 7, Color("#9AA6B6"))
			# верёвочка спереди
			_px(img, 13, 6, Color("#E8C08A"))
			_px(img, 14, 5, Color("#E8C08A"))
		"skis":
			# Две лыжи наискось, носы загнуты вверх, на середине — крепления.
			for k in 2:
				var ox: int = k * 4
				for i in 11:
					var x: int = 1 + ox + i
					var y: int = 13 - i + (0 if i < 9 else 0)
					_px(img, x, y, c.lightened(0.25) if i % 3 == 0 else c)
					_px(img, x + 1, y, c.darkened(0.2))
				_px(img, 12 + ox, 2, c.lightened(0.3))
				_px(img, 13 + ox, 2, c.lightened(0.3))
				_px(img, 6 + ox, 8, Color("#2A1E24"))
				_px(img, 7 + ox, 7, Color("#2A1E24"))
		"snowboard":
			# Доска наискось: скруглённые концы, полоса и два крепления.
			for i in 12:
				var x: int = 2 + i
				var y: int = 13 - i
				for w in range(-1, 2):
					var bc: Color = c
					if w == -1:
						bc = c.lightened(0.28)
					elif w == 1:
						bc = c.darkened(0.25)
					if i == 5 or i == 6:
						bc = Color("#FFD86E")
					_px(img, x + w, y + w, bc)
			for b in [Vector2i(5, 9), Vector2i(10, 4)]:
				_px(img, b.x, b.y, Color("#2A1E24"))
				_px(img, b.x + 1, b.y + 1, Color("#2A1E24"))
		"cable":
			# Трос: моток стального каната — три витка и хвостик с крючком.
			for k in 3:
				var r0: float = 5.5 - float(k) * 1.3
				for y in range(2, 14):
					for x in range(1, 14):
						var d: float = Vector2((float(x) - 7.0) / 1.15, float(y) - 8.0).length()
						if absf(d - r0) < 0.55:
							_px(img, x, y, c.lightened(0.35) if y < 8 else c)
			for i in 4:
				_px(img, 12 + i / 2, 11 + i, c.darkened(0.2))
			_px(img, 14, 14, Color("#C8D2DE"))
			_px(img, 15, 13, Color("#C8D2DE"))
		"gondola":
			# Гондола: красная кабинка с окном, крыша и подвес к ролику на канате.
			for x in range(0, 16):
				_px(img, x, 1, Color("#5E6B78"))
			_px(img, 7, 0, Color("#C8D2DE"))
			_px(img, 8, 0, Color("#C8D2DE"))
			_px(img, 7, 2, Color("#5E6B78"))
			_px(img, 8, 2, Color("#5E6B78"))
			for y in range(3, 15):
				for x in range(3, 13):
					var gc: Color = c
					if y <= 4:
						gc = c.darkened(0.3)
					elif y >= 7 and y <= 10 and x >= 5 and x <= 10:
						gc = Color("#BFE6F5") if (x + y) % 5 != 0 else Color("#F2FCFF")
					elif x == 3:
						gc = c.lightened(0.2)
					elif x == 12 or y == 14:
						gc = c.darkened(0.25)
					_px(img, x, y, gc)
		"scoreboard":
			# Табло: тёмная доска на двух ножках, жёлтые светодиодные строчки.
			for y in range(2, 11):
				for x in range(1, 15):
					_px(img, x, y, c if (x + y) % 7 != 0 else c.lightened(0.1))
			for row in [4, 6, 8]:
				for x in range(3, 13):
					if (x + row) % 3 != 0:
						_px(img, x, row, Color("#FFD86E") if row != 4 else Color("#7FE6D2"))
			for y in range(11, 15):
				_px(img, 4, y, Color("#5E6B78"))
				_px(img, 11, y, Color("#5E6B78"))
		"rental":
			# Прокат: красный навес-полоска, окошко и лыжи у стенки.
			for x in range(1, 15):
				_px(img, x, 2, c if x % 2 == 0 else Color("#F2F6FB"))
				_px(img, x, 3, c.darkened(0.2) if x % 2 == 0 else Color("#C9D6E6"))
			for y in range(4, 15):
				for x in range(2, 14):
					_px(img, x, y, WOOD if (y % 3 != 0) else WOOD_D)
			for y in range(6, 10):
				for x in range(4, 10):
					_px(img, x, y, Color("#BFE6F5"))
			for y in range(4, 15):
				_px(img, 12, y, Color("#2E86DE"))
			_px(img, 12, 3, Color("#2E86DE"))
		"pylon":
			# Опора: решётчатая мачта, ролик наверху, канат уходит в обе стороны.
			for y in range(3, 15):
				_px(img, 6, y, c)
				_px(img, 9, y, c.darkened(0.25))
				if y % 3 == 0:
					_px(img, 7, y, c.lightened(0.2))
					_px(img, 8, y, c.lightened(0.2))
			for x in range(4, 12):
				_px(img, x, 14, c.darkened(0.35))
			for x in range(5, 11):
				_px(img, x, 3, Color("#E3B341"))
			_px(img, 7, 2, Color("#2A1E24"))
			_px(img, 8, 2, Color("#2A1E24"))
			for x in range(0, 16):
				_px(img, x, 1 if x < 6 or x > 9 else 2, Color("#5E6B78"))
		"cat_bed":
			# Лежанка: плетёная корзинка, розовая подушка, на ней свернулся клубочком «z».
			for x in range(3, 13):
				_px(img, x, 6, Color("#8E5E36"))
			for y in range(7, 10):
				for x in range(3, 13):
					_px(img, x, y, c if y > 7 or x < 5 or x > 10 else Color("#FFC2D8"))
			for x in range(4, 12):
				_px(img, x, 7, Color("#FFC2D8") if x < 9 else c)
			for y in range(9, 14):
				for x in range(2, 14):
					var wc: Color = Color("#C08A58")
					if y == 9:
						wc = Color("#E0B07A")
					elif (x + y) % 3 == 0:
						wc = Color("#8E5E36")
					_px(img, x, y, wc)
			for x in range(3, 13):
				_px(img, x, 14, Color("#8E5E36"))
			# «z» над подушкой.
			for x in range(9, 13):
				_px(img, x, 1, Color("#E8F0FF"))
				_px(img, x, 4, Color("#E8F0FF"))
			_px(img, 11, 2, Color("#E8F0FF"))
			_px(img, 10, 3, Color("#E8F0FF"))
		"dynamite":
			# Динамит (запасная иконка без окна; в игре — рисунок постройки): три красные шашки,
			# перевязанные тёмной лентой, и фитиль с искрой.
			for k in 3:
				var x0: int = 3 + k * 4
				for y in range(5, 15):
					_px(img, x0, y, c.lightened(0.25))
					_px(img, x0 + 1, y, c)
					_px(img, x0 + 2, y, c.darkened(0.25))
			for x in range(3, 14):
				_px(img, x, 9, Color("#3A2A2E"))
			for p in [Vector2i(8, 4), Vector2i(8, 3), Vector2i(9, 2)]:
				_px(img, p.x, p.y, Color("#8E623E"))
			_px(img, 10, 1, Color("#FFD23F"))
		"atom_bomb":
			# Атомная бомба (запасная иконка): пузатая кремовая капсула с бирюзовым окошком ядра,
			# жёлтая полоса и короткий фитиль с искрой.
			for y in range(4, 15):
				var half: int = [3, 5, 6, 6, 6, 6, 6, 6, 5, 4, 3][y - 4]
				for x in range(8 - half, 8 + half):
					var bc: Color = c
					if x <= 8 - half + 1:
						bc = c.lightened(0.2)
					elif x >= 8 + half - 2:
						bc = c.darkened(0.22)
					_px(img, x, y, bc)
			for x in range(3, 13):
				_px(img, x, 12, Color("#E3B341"))
			for y in range(7, 10):
				for x in range(7, 10):
					_px(img, x, y, Color("#7FE6D2"))
			_px(img, 7, 7, Color("#E8FFF8"))
			for p in [Vector2i(8, 3), Vector2i(8, 2), Vector2i(9, 1)]:
				_px(img, p.x, p.y, Color("#8E623E"))
			_px(img, 10, 0, Color("#FFD23F"))
		"firework":
			# Ракета салюта: красная гильза с белой полосой, жёлтый нос, палочка
			# снизу и искры по бокам — фейерверк узнаётся и на крошечной ячейке.
			for y in range(4, 11):
				for x in range(6, 10):
					var fc: Color = c
					if x == 6:
						fc = c.lightened(0.3)
					elif x == 9:
						fc = c.darkened(0.3)
					if y == 7:
						fc = Color("#F4EAD2") if x < 9 else Color("#C8BCA6")
					_px(img, x, y, fc)
			_px(img, 7, 2, Color("#FFE27A"))
			_px(img, 8, 2, Color("#E0B040"))
			for x in range(6, 10):
				_px(img, x, 3, Color("#FFE27A") if x < 8 else Color("#E0B040"))
			for y in range(11, 15):
				_px(img, 8, y, Color("#8E623E"))
			_px(img, 7, 11, Color("#5A3A22"))
			_px(img, 3, 3, Color("#5AD8FF"))
			_px(img, 12, 2, Color("#FF8AD8"))
			_px(img, 13, 5, Color("#7CFF7A"))
			_px(img, 2, 6, Color("#FFE27A"))
			_px(img, 11, 12, Color("#FFD080"))
			_px(img, 4, 13, Color("#FF5A6E"))
		"bag":
			# Мешок с вещами: пузатый, завязан верёвочкой, свет слева.
			for y in range(6, 14):
				var half: int = 5 - int(absf(float(y) - 10.5) * 0.6)
				for x in range(8 - half, 8 + half):
					var gc2: Color = c
					if x < 8 - half + 2:
						gc2 = c.lightened(0.18)
					elif x >= 8 + half - 2 or y == 13:
						gc2 = c.darkened(0.2)
					_px(img, x, y, gc2)
			for x in range(6, 10):
				_px(img, x, 5, Color("#C8A060"))
			for x in range(6, 10):
				_px(img, x, 4, c.lightened(0.1))
			_px(img, 5, 3, c.lightened(0.1))
			_px(img, 10, 3, c.lightened(0.1))
		"ninja_star":
			# Звёздочка ниндзя: четыре луча и отверстие в середине, свет слева сверху.
			for y in range(TILE_SIZE):
				for x in range(TILE_SIZE):
					var ax: float = absf(float(x) - 7.5)
					var ay: float = absf(float(y) - 7.5)
					if ax + ay * 2.0 > 7.0 and ay + ax * 2.0 > 7.0:
						continue
					var sc: Color = c
					if x + y <= 12:
						sc = c.lightened(0.35)
					elif x + y >= 18:
						sc = c.darkened(0.3)
					_px(img, x, y, sc)
			for p in [Vector2i(7, 7), Vector2i(8, 7), Vector2i(7, 8), Vector2i(8, 8)]:
				_px(img, p.x, p.y, Color("#4A5260"))
		"ball":
			# Мячик: красный с белой полосой и синим боком, блик слева сверху.
			for y in range(TILE_SIZE):
				for x in range(TILE_SIZE):
					var bx: float = float(x) - 7.5
					var by: float = float(y) - 7.5
					if bx * bx + by * by > 36.0:
						continue
					var bc: Color = c
					if absf(bx - by) < 1.6:
						bc = Color("#FFF6E8")
					elif bx - by > 0.0:
						bc = Color("#3D7BE0")
					if bx + by > 5.0:
						bc = bc.darkened(0.25)
					_px(img, x, y, bc)
			for p in [Vector2i(5, 4), Vector2i(4, 5), Vector2i(5, 5)]:
				_px(img, p.x, p.y, Color.WHITE)
		"basketball":
			# Баскетбольный мяч: оранжевый, тонкие тёмные швы — крест и две дуги по бокам, блик слева сверху.
			# Мяч в 13 пикселей с серединой в (8, 8): швы стоят ровно посередине.
			var seam: Color = Color("#3A2420")
			for y in range(TILE_SIZE):
				for x in range(TILE_SIZE):
					var qx: int = x - 8
					var qy: int = y - 8
					if qx * qx + qy * qy > 39:
						continue
					var on_seam: bool = qx == 0 or qy == 0 or (absi(qx) == 3 and absi(qy) <= 3) or (absi(qx) == 4 and absi(qy) == 4)
					_px(img, x, y, seam if on_seam else (c.darkened(0.22) if qx + qy > 4 else c))
			for p in [Vector2i(6, 4), Vector2i(6, 5)]:
				_px(img, p.x, p.y, Color("#FFD9B0"))
		"statue":
			# Каменный постамент и золотой котик на нём: ушки, глаза, хвост.
			for x in range(2, 14):
				_px(img, x, 14, Color("#5C5868"))
				_px(img, x, 11, Color("#B9B5C4"))
			for y in range(12, 14):
				for x in range(3, 13):
					_px(img, x, y, Color("#8E8A98"))
			for x in range(6, 10):
				_px(img, x, 12, c)
			for y in range(7, 11):
				for x in range(6, 10):
					_px(img, x, y, c if y < 9 else c.darkened(0.3))
			for y in range(2, 7):
				for x in range(5, 11):
					_px(img, x, y, c if y > 2 or x < 7 or x > 8 else Color(0, 0, 0, 0))
			for x in range(5, 11):
				_px(img, x, 3, c.lightened(0.55))
			for p in [Vector2i(6, 5), Vector2i(9, 5)]:
				_px(img, p.x, p.y, Color("#5A3208"))
			for p in [Vector2i(10, 10), Vector2i(11, 9), Vector2i(11, 8), Vector2i(12, 7)]:
				_px(img, p.x, p.y, c.darkened(0.3))
		"hoop":
			# Кольцо сбоку, как оно встаёт на землю: слева стойка и белый щит с оранжевым квадратом, от щита
			# вправо — оранжевое кольцо и сетка под ним.
			var rim: Color = Color("#E8762C")
			for y in range(1, 15):
				_px(img, 3, y, Color("#8C96A4"))
			for y in range(1, 9):
				_px(img, 5, y, c)
				_px(img, 4, y, c.darkened(0.2))
			for y in range(4, 7):
				_px(img, 5, y, rim)
			for x in range(6, 13):
				_px(img, x, 8, rim)
			for y in range(9, 13):
				for x in range(6 + (y - 9) / 2, 13 - (y - 9) / 2):
					if (x + y) % 2 == 0:
						_px(img, x, y, Color("#C8D4E2"))
		"goal":
			# Ворота сбоку: белая стойка и перекладина, за ними сетка клеточкой до земли.
			var net: Color = Color("#9FB4C8")
			for y in range(3, 15):
				for x in range(3, 12):
					# Сетка уходит назад наискосок: чем ниже, тем дальше от стойки.
					if x < 11 - (y - 3) * 2 / 3:
						continue
					if (x + y) % 3 == 0 or y == 14:
						_px(img, x, y, net)
			for y in range(2, 15):
				_px(img, 12, y, c)
				_px(img, 13, y, c.darkened(0.2))
			for x in range(4, 14):
				_px(img, x, 2, c)
				_px(img, x, 3, c.darkened(0.2))
		"wheat":
			# Колосок: зёрна ёлочкой на золотом стебле, наверху — усики.
			var stem: Color = Color("#A9A04A")
			for y in range(10, 15):
				_px(img, 8, y, stem)
			_px(img, 9, 12, stem)
			_px(img, 10, 11, stem)
			for y in range(2, 10):
				var half: int = 2 if y % 2 == 0 and y > 2 else 1
				for x in range(8 - half, 8 + half + 1):
					var gc: Color = c
					if x < 8:
						gc = c.lightened(0.3)
					elif x > 8:
						gc = c.darkened(0.22)
					_px(img, x, y, gc)
			for p in [Vector2i(8, 1), Vector2i(8, 0), Vector2i(5, 2), Vector2i(11, 2)]:
				_px(img, p.x, p.y, c.lightened(0.15))
		"flour":
			# Мука: пузатый холщовый мешочек с завязкой и золотым колоском на боку.
			for y in range(6, 14):
				var half: int = 5 - int(absf(float(y) - 10.5) * 0.6)
				for x in range(8 - half, 8 + half):
					var fc: Color = c
					if x < 8 - half + 2:
						fc = Color.WHITE
					elif x >= 8 + half - 2 or y == 13:
						fc = c.darkened(0.2)
					_px(img, x, y, fc)
			for x in range(6, 10):
				_px(img, x, 5, Color("#B08A5A"))
				_px(img, x, 4, c)
			_px(img, 5, 3, c)
			_px(img, 10, 3, c.darkened(0.2))
			for p in [Vector2i(7, 8), Vector2i(8, 8), Vector2i(7, 9), Vector2i(8, 10), Vector2i(7, 11)]:
				_px(img, p.x, p.y, Color("#E8C24A"))
		"feather":
			# Перо ночной птицы: стержень наискось от очина слева внизу к кончику справа
			# вверху, опахало шире к середине; кончик светится, как кончики крыльев птицы.
			var quill: Vector2 = Vector2(2.5, 13.5)
			var axis: Vector2 = Vector2(13.0, 2.5) - quill
			var along: Vector2 = axis.normalized()
			for y in range(TILE_SIZE):
				for x in range(TILE_SIZE):
					var rel: Vector2 = Vector2(float(x) + 0.5, float(y) + 0.5) - quill
					var t: float = rel.dot(along) / axis.length()
					if t < 0.0 or t > 1.0:
						continue
					var side: float = rel.cross(along)
					# Очин голый: первая пятая — только стержень.
					var vane: float = 0.0 if t < 0.2 else 3.4 * sin(clampf((t - 0.2) / 0.8, 0.0, 1.0) * PI * 0.82 + 0.25)
					if absf(side) > maxf(vane, 0.6):
						continue
					var fc: Color = c
					if absf(side) <= 0.6:
						fc = Color.WHITE if t >= 0.2 else c.darkened(0.25)
					elif t > 0.7:
						fc = Color(0.55, 0.95, 0.92)
					elif side > 0.0:
						fc = c.darkened(0.16)
					# Зазубрины опахала: через равные промежутки бородки расходятся.
					if absf(side) > 1.4 and int(t * 12.0) % 4 == 3:
						fc = fc.darkened(0.3)
					_px(img, x, y, fc)
		"egg":
			# Яйцо пыхтунов: кремовое, острым концом вверх, в коричневую крапинку.
			for y in range(3, 14):
				var rx: float = 4.3 if y >= 9 else 2.3 + float(y - 3) * 0.34
				for x in range(2, 14):
					var ex: float = (float(x) - 7.5) / rx
					var ey: float = (float(y) - 8.5) / 5.4
					if ex * ex + ey * ey > 1.0:
						continue
					var ec: Color = c
					if ex + ey < -0.55:
						ec = Color.WHITE
					elif ex + ey > 0.75:
						ec = c.darkened(0.2)
					_px(img, x, y, ec)
			for p in [Vector2i(6, 6), Vector2i(9, 8), Vector2i(6, 10), Vector2i(8, 11)]:
				_px(img, p.x, p.y, Color("#B98A5E"))
		"oven":
			# Печка: кирпичный свод на каменном поду, в устье огонь, сбоку труба.
			var brick_d: Color = c.darkened(0.3)
			for y in range(3, 13):
				var half: int = [3, 4, 5, 6, 6, 6, 6, 6, 6, 6][y - 3]
				for x in range(8 - half, 8 + half):
					var bc: Color = c
					if (y % 3 == 0) or ((x + (y / 3) * 2) % 4 == 0):
						bc = brick_d
					elif x <= 8 - half + 1:
						bc = c.lightened(0.22)
					_px(img, x, y, bc)
			for x in range(1, 15):
				_px(img, x, 13, Color("#8E929C"))
				_px(img, x, 14, Color("#6A6E78"))
			for y in range(1, 4):
				_px(img, 11, y, brick_d)
				_px(img, 12, y, c)
			for y in range(8, 13):
				var mw: int = 2 if y == 8 else 3
				for x in range(8 - mw, 8 + mw):
					_px(img, x, y, Color("#2A1E24"))
			for p in [Vector2i(6, 12), Vector2i(7, 12), Vector2i(8, 12), Vector2i(9, 12), Vector2i(7, 11), Vector2i(8, 11),
					Vector2i(6, 11), Vector2i(8, 10)]:
				_px(img, p.x, p.y, Color("#FF8A2A"))
			_px(img, 7, 12, Color("#FFE27A"))
			_px(img, 8, 12, Color("#FFE27A"))
			_px(img, 7, 11, Color("#FFE27A"))
		"claw_pick":
			# Кирка-коготь: деревянная рукоять наискось и клюв — изогнутый коготь цвета металла.
			# Клюв — дуга вокруг нижнего конца рукояти: толстая у рукояти, к концам сходит в
			# остриё; свет по наружной кромке, тень — по внутренней.
			for i in 8:
				_px(img, 2 + i, 13 - i, WOOD_D if i % 2 == 0 else WOOD)
				_px(img, 3 + i, 13 - i, WOOD_HI if i < 3 else WOOD)
			var hub: Vector2 = Vector2(3.5, 12.5)
			var reach: float = 10.4
			for y in range(TILE_SIZE):
				for x in range(TILE_SIZE):
					var d: Vector2 = Vector2(float(x) + 0.5, float(y) + 0.5) - hub
					var turn: float = (rad_to_deg(d.angle()) + 45.0) / 40.0
					if absf(turn) > 1.0:
						continue
					var thick: float = 3.2 - 2.2 * pow(absf(turn), 1.4)
					var off: float = d.length() - reach
					if absf(off) > thick * 0.5:
						continue
					var hc: Color = c
					if off > thick * 0.5 - 1.0:
						hc = c.lightened(0.35)
					elif off < -thick * 0.5 + 0.9 and thick > 2.0:
						hc = c.darkened(0.3)
					_px(img, x, y, hc)
		"cauldron":
			# Котёл: пузатый медный, с ободком и ручками, на трёх ножках; внутри зелёное варево,
			# над ним пузыри.
			var brew: Color = Color("#7ACB3A")
			for p in [Vector2i(5, 2), Vector2i(9, 1), Vector2i(11, 3)]:
				_px(img, p.x, p.y, brew.lightened(0.35))
			for x in range(4, 12):
				_px(img, x, 4, brew.lightened(0.3) if x < 7 else brew)
			for x in range(2, 14):
				_px(img, x, 5, c.lightened(0.3) if x < 11 else c)
			for y in range(6, 12):
				var half: int = [5, 6, 6, 6, 5, 4][y - 6]
				for x in range(8 - half, 8 + half):
					var pc: Color = c
					if x <= 8 - half + 1:
						pc = c.lightened(0.25)
					elif x >= 8 + half - 2 or y == 11:
						pc = c.darkened(0.28)
					_px(img, x, y, pc)
			for p in [Vector2i(1, 7), Vector2i(14, 7), Vector2i(4, 12), Vector2i(5, 12), Vector2i(10, 12),
					Vector2i(11, 12), Vector2i(4, 13), Vector2i(11, 13)]:
				_px(img, p.x, p.y, Color("#6A6E78"))
		"potion":
			# Зелье: круглая склянка с пробкой; стекло сверху пустое, ниже — цветное зелье с
			# пузырьками.
			var glass: Color = Color("#CFE4F2")
			for y in range(1, 3):
				for x in range(7, 9):
					_px(img, x, y, Color("#B08A5A") if x == 7 else Color("#8A6840"))
			for y in range(3, 6):
				for x in range(7, 9):
					_px(img, x, y, glass if x == 7 else glass.darkened(0.15))
			for y in range(5, 15):
				for x in range(2, 14):
					var dx: float = float(x) - 7.5
					var dy: float = float(y) - 10.0
					if dx * dx + dy * dy > 4.7 * 4.7:
						continue
					var fc: Color = glass if y < 8 else c
					if dx < -2.4:
						fc = fc.lightened(0.3)
					elif dx > 2.4 or y >= 14:
						fc = fc.darkened(0.2)
					_px(img, x, y, fc)
			for x in range(4, 12):
				_px(img, x, 8, c.lightened(0.35))
			for p in [Vector2i(6, 10), Vector2i(9, 12)]:
				_px(img, p.x, p.y, Color.WHITE)


func _px(img: Image, x: int, y: int, c: Color) -> void:
	if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
		return
	img.set_pixel(x, y, c)
