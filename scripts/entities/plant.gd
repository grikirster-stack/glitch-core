class_name Plant
extends Node2D
## Плодовые растения Мурры (docs/cats.md, рисунок ребёнка — розовая сакура):
##   * sakura — сакура: розовая крона с цветками, корни, с кроны всё время падают
##     лепестки; потрясёшь (E) — посыплются вишни;
##   * apple — яблоня: зелёная крона с красными яблоками; потрясёшь — яблоки;
##   * bush — цветочный куст, как у домика на рисунке; E — сорвать цветы.
## Под каждым — тень. Мимо проходишь: растение — фон, не стена. Сколько плодов
## сейчас висит — Game.flora[index] (считает хост, по сети — Msg.FLORA);
## сорванное отрастает за Balance-время (Game._tick_flora).

## Вид растения: размер, что даёт, сколько висит на полном растении, за сколько секунд отрастает плод.
## Экономика семечек (хотелка ребёнка): срубил (ЛКМ, chop с) — logs брёвен и seed:
## одно семечко всегда, второе — с шансом seed2; посадил (ПКМ) — росток растёт grow с,
## потом даёт плоды как обычно. Одно дерево → в среднем ~1,4 нового: лес не кончается
## и понемногу разрастается, если сажать. Слова (name, hint, wait, got, planted, chopped) —
## ключи: переводит тот, кто показывает (HUD, Game.plant_pick и chop_plant, герой).
# i18n: таблица
# TRANSLATORS: название растения (как предмет — с заглавной только первое слово) и строки у него
const KINDS: Dictionary = {
	"sakura": {"name": "Сакура", "item": IDs.I.CHERRY, "max": 5, "regrow": 50.0, "w": 5, "h": 6,
		"seed": IDs.I.SEED_SAKURA, "seed2": 0.4, "logs": 3, "chop": 1.6, "grow": 240.0, "soil": "grass"},
	"apple": {"name": "Яблоня", "item": IDs.I.APPLE, "max": 4, "regrow": 60.0, "w": 4, "h": 5,
		"seed": IDs.I.SEED_APPLE, "seed2": 0.4, "logs": 3, "chop": 1.4, "grow": 200.0, "soil": "grass"},
	"bush": {"name": "Цветочный куст", "item": IDs.I.FLOWER, "max": 3, "regrow": 40.0, "w": 2, "h": 2,
		"seed": IDs.I.SEED_BUSH, "seed2": 0.5, "logs": 0, "chop": 0.5, "grow": 90.0, "soil": "grass"},
	# Пальма высокая — три бревна, как яблоня: в Костяном краю других деревьев нет, и роща пальм
	# должна прокормить лесоруба и заказ почты на брёвна (docs/economy.md § 7).
	"palm": {"name": "Пальма", "item": IDs.I.COCONUT, "max": 3, "regrow": 70.0, "w": 5, "h": 7,
		"seed": IDs.I.SEED_PALM, "seed2": 0.3, "logs": 3, "chop": 1.4, "grow": 260.0, "soil": "sand"},
	# Биом «Снег»: ёлочка — потрясёшь, падают шишки (они же семечки), срубишь — брёвна.
	"spruce": {"name": "Ёлочка", "item": IDs.I.SEED_SPRUCE, "max": 3, "regrow": 60.0, "w": 4, "h": 7,
		"seed": IDs.I.SEED_SPRUCE, "seed2": 0.4, "logs": 4, "chop": 1.5, "grow": 240.0, "soil": "grass"},
	# Биом «Грибной лес»: гигантский гриб выше домика — потрясёшь, у ножки грибочки;
	# срубишь — прыгучие шляпки (блоки) и споры. Ночью пятна на шляпке светятся.
	"mushroom": {"name": "Гигантский гриб", "item": IDs.I.MUSHROOM, "max": 3, "regrow": 55.0, "w": 6, "h": 7,
		"seed": IDs.I.SPORE, "seed2": 0.5, "logs": 3, "log_item": IDs.I.MUSH_CAP, "chop": 1.2, "grow": 200.0,
		"soil": "grass", "extra": [[IDs.I.LOG, 2]]},   # ножка — брёвна: в грибном лесу других деревьев нет
	# Каучуковое дерево (docs/rubber.md): из надреза на стволе в плошку стекает белый сок.
	# tap — E собирает его из плошки прямо в рюкзак (не трясут); срубишь — брёвна и семечко.
	"rubber": {"name": "Каучуковое дерево", "item": IDs.I.LATEX, "max": 3, "regrow": 55.0, "w": 4, "h": 7,
		"seed": IDs.I.SEED_RUBBER, "seed2": 0.4, "logs": 3, "chop": 1.6, "grow": 240.0, "soil": "grass", "tap": true},
	# Пирог своими лапами (docs/cats.md): колоски — дикая пшеничка лугов. pick — E срезает все
	# колоски прямо в рюкзак (как цветы с куста). Колосок — и урожай, и семечко: срезал под
	# корень (ЛКМ) или посадил (ПКМ) — растут новые. hint, wait, got, planted — слова для
	# плашки HUD и строк герою; low — растение низкое, дереву рядом не мешает.
	"wheat": {"name": "Колоски", "item": IDs.I.WHEAT, "max": 3, "regrow": 45.0, "w": 2, "h": 2,
		"seed": IDs.I.WHEAT, "seed2": 0.5, "logs": 0, "chop": 0.5, "grow": 90.0, "soil": "grass",
		"pick": true, "low": true, "hint": "срезать колоски", "wait": "колоски ещё зреют",
		"got": "Из трёх колосков выйдет мука", "planted": "Посажено! Скоро тут вырастут колоски.",
		"chopped": "Колоски срезаны под корень — колосков: %d. Колосок можно посадить: вырастут новые"},
	# Гнездо пыхтунов в траве (идея владельца: пыхтуны Пых и Пух — вроде рептилий, им и нести
	# яйца). Живут пыхтуны под землёй, а кладку греют наверху, на солнце; яйцо появляется раз
	# в regrow секунд. pick — E берёт яйца в рюкзак; fixed — гнездо не рубят и не сажают: место
	# пыхтуны выбирают сами. У гнезда сидит сторож-пыхтун (StrangeFolk, только рисунок).
	"nest": {"name": "Гнездо пыхтунов", "item": IDs.I.EGG, "max": 2, "regrow": 150.0, "w": 2, "h": 1,
		"seed": IDs.I.NONE, "seed2": 0.0, "logs": 0, "chop": 0.5, "grow": 1.0, "soil": "grass",
		"pick": true, "fixed": true, "low": true, "hint": "взять яйца", "wait": "пыхтуны ещё не снесли яйцо",
		"got": "С мукой, вишнями и углём — в печку: выйдет пирог"},
	# Коровка-котик на лугу (#1216, хотелка детей: «молоко у коровки-котика»): белая в чёрных
	# пятнах, с рожками и колокольчиком, лежит в траве и жуёт. pick — E берёт молоко в рюкзак;
	# fixed — её не рубят и не сажают. Молоко — одна порция, новая раз в regrow секунд.
	"cow": {"name": "Коровка-котик", "item": IDs.I.MILK, "max": 1, "regrow": 240.0, "w": 3, "h": 2,
		"seed": IDs.I.NONE, "seed2": 0.0, "logs": 0, "chop": 0.5, "grow": 1.0, "soil": "grass",
		"pick": true, "fixed": true, "low": true, "hint": "подоить коровку", "wait": "коровка ещё не нагуляла молока",
		"got": "С мукой и яйцом — в печку: выйдут блинчики",
		"keep": "Коровку-котика не обижают: подои её [E] — молоко снова нагуляется."},
	# Боровики Ёлочного леса (#1245, docs/forest.md): грибное место под ёлками. pick — E берёт
	# грибы в рюкзак; fixed — грибницу не рубят и не сажают. Грибы отрастают раз в regrow секунд.
	"boletus": {"name": "Боровики", "item": IDs.I.MUSHROOM, "max": 2, "regrow": 120.0, "w": 2, "h": 1,
		"seed": IDs.I.NONE, "seed2": 0.0, "logs": 0, "chop": 0.5, "grow": 1.0, "soil": "grass",
		"pick": true, "fixed": true, "low": true, "hint": "собрать грибы", "wait": "грибы ещё не выросли",
		"got": "Грибы просят в деревне, а Корневой червь их любит",
		"keep": "Грибницу не рубят: собери боровики [E] — вырастут новые."},
}
## Семечко → вид растения.
const SEED_KIND: Dictionary = {
	IDs.I.SEED_SAKURA: "sakura", IDs.I.SEED_APPLE: "apple", IDs.I.SEED_PALM: "palm", IDs.I.SEED_BUSH: "bush",
	IDs.I.SEED_SPRUCE: "spruce", IDs.I.SPORE: "mushroom", IDs.I.SEED_RUBBER: "rubber", IDs.I.WHEAT: "wheat",
}
## Виды, что пришли в игру позже остальных (каучук, колоски, гнёзда): генератор ставит их в
## конец списка растений, а в мире из сохранения старше них они встают, только если место
## свободно (World.apply_plant_specs).
const LATE_KINDS: Array = ["rubber", "wheat", "nest", "cow", "boletus"]
## Дерево, которое генератор досадил в конец списка позже остальных (World._fill_trees): как и
## поздние виды, в мире из сохранения старше него встаёт, только если место свободно.
var late: bool = false
## Ближе — E по растению.
const REACH: float = 34.0
## Габарит рисунка от корня: крона, лепестки, белка (OnScreen). С запасом на самые большие.
const DRAWN: Rect2 = Rect2(-160.0, -260.0, 320.0, 290.0)
## Дальше от своего героя — лепестки не считаем и не перерисовываем.
const VIEW_DIST: float = 900.0
## На сколько клеток от ствола в каждую сторону ищем землю под тенью и ковром лепестков:
## самая широкая тень — у гигантского гриба, 84 px.
const SPAN_CELLS: int = 3

const OUT: Color = Color("#2A1E24")
const TRUNK: Color = Color("#7B4D33")
const SAKURA: Color = Color("#FFAACC")
const APPLE_LEAF: Color = Color("#8CC86A")
const APPLE: Color = Color("#E03A3A")
const BUSH: Color = Color("#A8D86A")
const SHADOW: Color = Color(0, 0, 0, 0.22)

var kind: String = "apple"
var index: int = 0
## Растёт (срубили — false: узел остаётся, чтобы номера растений не съезжали по сети).
## Дерево не рубят (сакура на островке звездочёта держит лиану, World._place_plants).
var no_chop: bool = false
var alive: bool = true
## Когда посажено (Game.game_time); −1 — выросло само при создании мира; BORN_GROWN —
## посажено уже взрослым (редактор карты, ADR-011): такое растение остаётся в сохранении.
var born: float = -1.0
const BORN_GROWN: float = -2.0
## Где растение посадили или поставил генератор: по этой клетке его узнают сохранение и сеть
## (World.plant_specs). Коровка-котик может отсюда уйти (#1539) — её место мир считает заново.
var home_pos: Vector2 = Vector2.ZERO
## «Морская корова» (#1539): коровка-котик держится на поверхности воды. Без земли под лапами она
## падает вниз до земли, под водой — всплывает: её место считает каждый процесс по своему миру.
var floating: bool = false
var _cow_goal: float = INF
var _cow_goal_float: bool = false
var _cow_t: float = 0.0
## Точка посадки после волны, отдельно от клетки генератора (home_pos).
var cow_blast_landing := Vector2i(-1, -1)
var _cow_flight_from: Vector2 = Vector2.ZERO
var _cow_flight_t: float = 1.0
const COW_HOP_TIME: float = 0.54
const COW_HOP_HEIGHT: float = 22.0
const COW_FALL: float = 260.0        ## px/с вниз, без земли под лапами
const COW_RISE: float = 70.0         ## px/с вверх, к поверхности воды
const COW_FLOAT_DEPTH: float = 7.0   ## на сколько px лапы под поверхностью: спина и голова над водой
const COW_CHECK: float = 0.2         ## раз в столько секунд — где ей быть
## Земля под растением: x её левого и правого края от ствола, px (ground_span). Считается
## заново, когда в мире сменилась твёрдость клеток (World.solid_rev).
var _span: Vector2 = Vector2.ZERO
var _span_rev: int = -1
## ДНК посадившего (Dna; 0 — её нет): запрос владельца — «когда ты садишь дерево, оно берёт
## твоё ДНК… и дерево как-то растёт в зависимости от нашивки посадившего». Листва, цветки и
## стать дерева — по ней (PixelFlora.tree); росток того же цвета — с первой секунды. Пишется
## в запись растения (World.plant_specs): сохранение и сеть.
var dna: int = 0
## Виды, что растут по ДНК посадившего: деревья и цветочный куст. Колоски — нет.
const DNA_KINDS: Array = ["sakura", "apple", "rubber", "spruce", "mushroom", "palm", "bush"]
## Кто посадил: ник котика в день посадки ("" — выросло само, поставлено редактором карты
## или посажено без ника). Только у тех, кто берёт ДНК, — у деревьев и куста: колоски — урожай,
## их не подписывают. Как и ДНК, пишется в запись растения (World.plant_specs) и не меняется,
## когда котик сменил ник. Показывает его табличка у растения (ByTag): в плашку HUD
## название растения с ником не входит.
var by: String = ""
## Узел таблички: заводится у подписанного растения, когда оно первый раз попало на глаза.
var _by_tag: ByTag = null
## Ближайшее к своему герою растение, до которого дотягивается E, и для какого кадра и места
## героя оно найдено (near_hero): одно на все растения.
static var _near: Plant = null
static var _near_key: Array = []
## На сколько px выше корня растения стоит табличка (низ букв).
const BY_RISE: float = 44.0
## Сколько плодов висит (зеркало Game.flora для рисунка).
var fruit: int = 0
var _t: float = 0.0
var _shake: float = 0.0
var _petals: Array = []    # [x, y, скорость, фаза, цвет, размер]
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _seen: bool = false
## Чем рисуем сейчас (PixelCanvas): пиксель-арт, как тайлы мира.
var cv = null
## Вид растения на последнем рисунке (_look): пока он тот же, картинку не пересобираем. Дерево
## в покое неподвижно, а рисовалось каждый кадр — на хозяйстве ребёнка это была самая дорогая
## строка кадра.
var _look_drawn: int = 0
## Картинки, что сейчас на экране (PixelFlora.tree). Кэш деревьев с ДНК короткий: выкинь он их,
## пока растение не перерисовывается, дерево пропало бы с экрана.
var _tex: Dictionary = {}
## Падающие лепестки — своим рисунком поверх дерева: они летят, а дерево под ними стоит. Не узел,
## а элемент рисования движка: узлов во время игры не прибавляется (сценарии hud_no_alloc, glitch_fx).
var _petal_item: RID = RID()
## Запечённые ствол и крона по виду растения — одни на все растения вида.
static var _baked: Dictionary = {}


static func create(p_kind: String, i: int, base: Vector2) -> Plant:
	var p: Plant = Plant.new()
	p.kind = p_kind
	p.index = i
	p.position = base
	p.home_pos = base
	p._rng.seed = 104729 * (i + 1)
	return p


func _ready() -> void:
	add_to_group("plant")
	if kind == "cow":
		add_to_group("bird_splash_cow")
	z_index = 1
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


static func info(k: String) -> Dictionary:
	return KINDS.get(k, KINDS["apple"])


func plant_name() -> String:
	# Ёлочный лес (#1245): большая ель — не «ёлочка».
	if kind == "spruce" and PixelFlora.FIR_SHAPES.has(variant()):
		return "Ель"   # i18n: таблица — переводит тот, кто показывает
	return String(info(kind)["name"])


## Белка Ёлочного леса (#1245, этап 2, docs/forest.md): живёт на каждой SQUIRREL_EVERY-й ели края.
## Номер растения у всех в сети один — и белки у всех на тех же елях. Белка своя у каждого:
## по ели она бегает сама (рисунок, без сети), угощение шишкой и гриб в ответ считает хост
## (Game.squirrel_feed).
const SQUIRREL_EVERY: int = 4


func has_squirrel() -> bool:
	return kind == "spruce" and alive and grown() and World.biome == Biomes.FOREST and index % SQUIRREL_EVERY == 1


## По этой ели лазает герой-белка (лесное зелье, ADR-029 § 21): ель — любая взрослая и живая,
## в лесу и в снегу, своя посаженная — тоже.
func climbable() -> bool:
	return kind == "spruce" and grown()


## Ярусы ели — от нижнего: [ступни на лапе яруса, px от земли под стволом; полуширина яруса].
func fir_tiers() -> Array:
	return PixelFlora.fir_tiers(variant())


## Докуда белка лезет по стволу: ступни у шпиля, px от земли под стволом (меньше нуля).
func climb_top() -> float:
	return PixelFlora.fir_climb_top(variant())


## E забирает с растения вида k всё разом и прямо в рюкзак: цветы с куста, сок из плошки
## каучукового дерева (tap), колоски и яйца из гнезда (pick). Деревья — трясут.
static func picks_all(k: String) -> bool:
	var d: Dictionary = info(k)
	return k == "bush" or bool(d.get("tap", false)) or bool(d.get("pick", false))


## Растение вида k не рубят и не сажают (гнездо пыхтунов).
static func is_fixed(k: String) -> bool:
	return bool(info(k).get("fixed", false))


## Низкое растение (колоски, гнездо): дереву рядом с ним не тесно — рассвет сажает ростки
## и возле него (World.regrow_trees).
static func is_low(k: String) -> bool:
	return bool(info(k).get("low", false))


## Растение без ствола и кроны (колоски, цветочный куст): соседям не тесно, и ростку хватает ряда
## над клеткой (World.seed_denial).
static func is_short(k: String) -> bool:
	return k == "bush" or is_low(k)


## Ник посадившего из записи (сеть, сохранение): годится только настоящий ник — длина, знаки
## и фильтр слов те же, что у ника игрока (Net.nick_error). Остальное — "".
static func clean_by(raw) -> String:
	var nick: String = String(raw).strip_edges() if raw is String else ""
	return nick if nick != "" and Net.nick_error(nick) == "" else ""


## Что написано на табличке ("" — подписи нет).
func by_text() -> String:
	return Tr.s("посадил котик %s") % by if by != "" else ""


## Растение, до которого сейчас дотягивается E своего героя (World.plant_near; null — такого
## нет): ближайшее к нему. Ищется раз на кадр и место героя, сколько бы растений ни спросило.
static func near_hero() -> Plant:
	var hero = Game.player
	if hero == null or not is_instance_valid(hero) or bool(hero.get("dead")):
		return null
	var pos: Vector2 = (hero as Node2D).global_position
	var key: Array = [Engine.get_process_frames(), pos]
	if key != _near_key:
		_near_key = key
		_near = World.plant_near(pos, REACH)
	return _near if is_instance_valid(_near) else null


## Видна ли табличка сейчас: растение живо, подпись есть, окна закрыты, и это то самое растение,
## до которого дотягивается E своего героя. У одного растения, а не у каждого рядом: между
## двумя ростками таблички легли бы друг на друга.
func by_shown() -> bool:
	if by == "" or not alive or UI.blocking():
		return false
	var hero = Game.player
	if hero == null or not is_instance_valid(hero):
		return false
	# Сначала дёшево — далеко ли герой от этого растения; ближайшее ли оно, ищем раз на кадр.
	return (hero as Node2D).global_position.distance_to(reach_point()) < REACH and near_hero() == self


## Где стоит табличка (от корня растения; середина нижней кромки букв): выше головы героя,
## что стоит у растения, и ника товарища над ней (NetPlayers.NickTag), выше ростка любого
## роста — у дерева это ствол под кроной.
func by_at() -> Vector2:
	return Vector2(0.0, -BY_RISE)


## Табличка «посадил котик …» над растением. Отдельный узел: он выше растений — крона и плоды
## соседнего дерева табличку не закрывают, — и без материала родителя (шляпка гриба светится).
## Плашка та же, что у имён работников (Workers.draw_name), под ней уголок — он показывает на
## растение: герой стоит рядом, и без уголка не видно, чья подпись — ростка или дерева за ним.
class ByTag extends Node2D:
	## Что написано сейчас ("" — таблички нет) и в каком масштабе подписей мира.
	var shown: String = ""
	var _scale: float = 0.0

	func _ready() -> void:
		z_index = 1

	func _process(_delta: float) -> void:
		var plant: Plant = get_parent() as Plant
		var label: String = plant.by_text() if plant != null and plant.by_shown() else ""
		var k: float = Workers.label_scale()
		if label != shown or (label != "" and not is_equal_approx(k, _scale)):
			shown = label
			_scale = k
			queue_redraw()

	func _draw() -> void:
		var plant: Plant = get_parent() as Plant
		if shown == "" or plant == null or not PixelCanvas.can_draw():
			return
		var at: Vector2 = plant.by_at()
		Workers.draw_name(self, at, shown)
		var bottom: float = Workers.label_box(at, shown, "").end.y
		var rows: int = roundi(2.0 * _scale)
		for row in rows:
			var half: float = float(rows - 1 - row)
			draw_rect(Rect2(at.x - half, bottom + float(row), half * 2.0 + 1.0, 1.0), Workers.C_NAME_BG)


## Растение вида k берёт ДНК того, кто его посадил.
static func takes_dna(k: String) -> bool:
	return DNA_KINDS.has(k)


## Какую память может держать предмет item_id (ItemStack.dna, ADR-019 § 4.6): семечко дерева,
## которое берёт ДНК, помнит ДНК дерева, с которого упало; всё остальное — ничего (0). Чужое
## число из записи или сети — через Dna.clean.
static func seed_memory(item_id: int, dna: int) -> int:
	if dna == Dna.NONE or not takes_dna(String(SEED_KIND.get(item_id, ""))):
		return Dna.NONE
	return Dna.clean(dna)


## Картинки дерева: по виду и по ДНК посадившего.
func _tree() -> Dictionary:
	return PixelFlora.tree(variant(), dna)


## Доля роста 0..1 (1 — взрослое: плоды, тряска).
func growth() -> float:
	if born < 0.0:
		return 1.0
	return clampf((Game.game_time - born) / maxf(1.0, float(info(kind)["grow"])), 0.0, 1.0)


func grown() -> bool:
	return alive and growth() >= 1.0


# --- Юное дерево (#955, ADR-019 § 4.2).
## Между ростком и взрослым деревом: с YOUNG_FROM роста росток — уже дерево, только меньше.
## Рисунок — картинка взрослого дерева ступенями YOUNG_SCALES ([доля роста, размер]), пиксели
## без сглаживания, как у тайлов. Плодов у юного дерева ещё нет; срубишь — YOUNG_LOGS бревно
## и семечко назад. Взрослое даёт все брёвна: бревно юного выходит за YOUNG_FROM роста, и
## даже у пальмы (два бревна) ждать взрослого выгоднее — сценарий young_tree сверяет это.
const YOUNG_FROM: float = 0.6
const YOUNG_SCALES: Array = [[0.6, 0.5], [0.8, 0.75]]
const YOUNG_LOGS: int = 1


## У растения вида k есть стадия «юное дерево»: это дерево (даёт брёвна), а не куст, колоски
## или гнездо.
static func has_young(k: String) -> bool:
	var i: Dictionary = info(k)
	return int(i.get("logs", 0)) > 0 and not bool(i.get("low", false)) and not bool(i.get("fixed", false))


## Размер юного дерева — доля картинки взрослого; 0 — не юное: росток, взрослое или не дерево.
func young_scale() -> float:
	if not alive or not has_young(kind):
		return 0.0
	var g: float = growth()
	if g >= 1.0:
		return 0.0
	var s: float = 0.0
	for step in YOUNG_SCALES:
		if g >= float(step[0]):
			s = float(step[1])
	return s


## Где растение нарисовано (для ЛКМ и тапа «срубить»): ствол и вся крона — по
## непрозрачным пикселям картинок PixelFlora (замер ноября 2026, +1–2 px запаса), низ —
## земля под стволом. Раньше прямоугольник считался из w × 12 px: у осенней яблони
## половина кроны (±41 px при ±24) и верх кроны не рубились — «некоторые деревья не
## ломаются никак». Картинки печёт только рендер, а рубит хост (и выделенный сервер без
## рендера) — поэтому числа, а не get_used_rect().
const HIT: Dictionary = {
	"sakura": Rect2(-43.0, -95.0, 86.0, 95.0),
	"sakura_wind": Rect2(-28.0, -85.0, 72.0, 85.0),
	"apple": Rect2(-31.0, -93.0, 63.0, 93.0),
	"apple_autumn": Rect2(-42.0, -87.0, 85.0, 87.0),
	"spruce": Rect2(-32.0, -95.0, 66.0, 95.0),
	"mushroom_red": Rect2(-43.0, -90.0, 87.0, 90.0),
	"mushroom_violet": Rect2(-35.0, -95.0, 71.0, 95.0),
	"mushroom_amber": Rect2(-47.0, -84.0, 95.0, 84.0),
	"rubber": Rect2(-38.0, -104.0, 76.0, 104.0),
	"wheat": Rect2(-13.0, -24.0, 26.0, 24.0),
	"nest": Rect2(-11.0, -12.0, 22.0, 12.0),
	"cow": Rect2(-17.0, -20.0, 34.0, 20.0),
	"boletus": Rect2(-11.0, -12.0, 22.0, 12.0),
	"bush": Rect2(-16.0, -24.0, 32.0, 24.0),
	"palm": Rect2(-22.0, -122.0, 64.0, 122.0),
}


func hit_rect() -> Rect2:
	var young: float = young_scale()
	if not grown() and young <= 0.0:
		var h: float = 10.0 + 22.0 * growth()
		return Rect2(global_position.x - 7.0, global_position.y - h, 14.0, h)
	var v: String = variant()
	var r: Rect2 = PixelFlora.fir_box(v) if PixelFlora.FIR_SHAPES.has(v) \
			else HIT.get(v, HIT.get(kind, Rect2(-30.0, -90.0, 60.0, 90.0)))
	if young > 0.0:
		r = Rect2(r.position * young, r.size * young)   # юное дерево — та же картинка, меньше
	return Rect2(global_position + r.position, r.size)


## Точка, у которой E достаёт до растения (у ствола).
func reach_point() -> Vector2:
	return global_position + Vector2(0.0, -10.0)


## Потрясти (рисунок): крона качается, у сакуры — вихрь лепестков.
func shake() -> void:
	_shake = 0.6
	if kind == "sakura":
		for k in 18:
			_spawn_petal(true)


func _process(delta: float) -> void:
	if kind == "cow" and alive:
		_cow_tick(delta)
	# Смотрим от героя, а в редакторе карты — от середины экрана (UI.eye).
	_seen = UI.eye().distance_to(global_position) < VIEW_DIST
	if not _seen:
		return
	_t += delta
	_shake = maxf(0.0, _shake - delta)
	if by != "" and _by_tag == null:
		_by_tag = ByTag.new()
		_by_tag.name = "ByTag"
		add_child(_by_tag)
	if kind == "mushroom" and material == null:
		var em: Node = get_tree().get_first_node_in_group("emission")
		if em != null:
			material = em.get("tile_material")   # белые и бирюзовые пятна светятся ночью
	var f: int = Game.flora_at(index)
	if f < fruit:
		shake()   # сорвали — у всех в сети крона качается
	fruit = f
	if _sheds() and grown():
		if _rng.randf() < delta * (3.0 if kind == "sakura" else 1.6) and _petals.size() < 24:
			_spawn_petal(false)
		# Сакура на ветру: лепестки сносит влево, как на рисунке.
		var drift: float = -18.0 if variant() == "sakura_wind" else 0.0
		var keep: Array = []
		for p in _petals:
			p[1] += p[2] * delta
			p[0] += (sin(_t * 2.0 + p[3]) * 10.0 + drift) * delta
			if p[1] < 0.0:
				keep.append(p)
		_petals = keep
	elif not _petals.is_empty():
		_petals.clear()   # срубили: с пенька ничего не сыплется
	if not OnScreen.sees(self, DRAWN):
		return
	if _moves() or _look() != _look_drawn:
		queue_redraw()
	if _petal_item.is_valid():
		_draw_petals()


## Рисунок сейчас движется сам: крона качается, коровка жуёт, белка бегает.
func _moves() -> bool:
	return _shake > 0.0 or kind == "cow" or has_squirrel()


## От чего зависит рисунок растения в покое — одним числом. Росток растёт ступенями в долю
## пикселя; тень режется по земле (ground_span).
func _look() -> int:
	if not alive:
		return 1
	var drip: int = roundi(absf(sin(_t * 2.2)) * 3.0) if kind == "rubber" and fruit >= 3 else 0
	return hash([kind, index, dna, fruit, floating, floori(growth() * 200.0), ground_span(), World.biome,
			_shake > 0.0, drip])


func _spawn_petal(burst: bool) -> void:
	var t: Dictionary = _tree() if PixelFlora.can_bake() and kind != "palm" and kind != "bush" else {}
	var c: Vector2 = t.get("crown_c", Vector2(0.0, _crown_y()))
	var w: float = float(info(kind)["w"]) * 16.0
	var p: Array = [c.x + _rng.randf_range(-w * 0.5, w * 0.5), c.y + _rng.randf_range(-6.0, 18.0),
			_rng.randf_range(12.0, 22.0) * (1.6 if burst else 1.0), _rng.randf() * TAU]
	p.append(_petal_color(t, float(p[3])))
	p.append(Vector2(2.0, 1.0) if int(float(p[3]) * 7.0) % 2 == 0 else Vector2(1.0, 2.0))
	_petals.append(p)
	if not _petal_item.is_valid() and PixelCanvas.can_draw():
		_petal_item = RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(_petal_item, get_canvas_item())
		RenderingServer.canvas_item_set_use_parent_material(_petal_item, true)


## Цвет лепестка дерева t (PixelFlora.tree) с фазой phase.
func _petal_color(t: Dictionary, phase: float) -> Color:
	var k: int = int(phase * 10.0)
	var fall: PackedColorArray = t.get("petals", PackedColorArray())
	if not fall.is_empty() and kind != "spruce":
		return fall[k % fall.size()]   # дерево с ДНК осыпается своими цветами
	if kind == "mushroom":   # с гриба сыплются споры: сиреневые и бирюзовые искры
		return Color("#E6D6FF") if k % 3 != 0 else Color("#7FE6D2")
	if not t.has("pal"):
		return SAKURA   # картинок нет (сервер без экрана) — рисовать некому
	return Color(String(PixelFlora.PAL[String(t["pal"])][1 + k % 3]))


func _draw_petals() -> void:
	RenderingServer.canvas_item_clear(_petal_item)
	if not grown():
		return
	for p in _petals:
		RenderingServer.canvas_item_add_rect(_petal_item, Rect2(Vector2(p[0], p[1]).round(), p[5]), p[4])


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _petal_item.is_valid():
		RenderingServer.free_rid(_petal_item)


## Вид картинки (референсы детей): сакура бывает пышной и на ветру, яблоня — зелёной
## и осенней. Зависит только от номера растения — у всех в сети одинаково.
func variant() -> String:
	match kind:
		"sakura":
			return "sakura_wind" if index % 3 == 2 else "sakura"
		"apple":
			return "apple_autumn" if index % 2 == 1 else "apple"
		"mushroom":
			return ["mushroom_red", "mushroom_violet", "mushroom_amber"][index % 3]
		"spruce":
			# Ёлочный лес (#1245): ели без снега трёх статей, а не снежная ёлочка.
			if World.biome == Biomes.FOREST:
				return ["fir", "fir_tall", "fir_low"][index % 3]
	return kind


## С кроны что-то падает: лепестки у сакуры, листья у осенней яблони.
func _sheds() -> bool:
	if dna != 0 and (kind == "apple" or kind == "rubber"):
		return true   # дерево с ДНК цветёт цветами нашивки — лепестки падают и с яблони
	return kind == "sakura" or kind == "spruce" or kind == "mushroom" or variant() == "apple_autumn"


func _draw() -> void:
	# Далеко от героя не нарисовано ничего: подойдёт — рисуем, даже если вид тот же (0).
	_look_drawn = _look() if _seen else 0
	if not _seen or not alive or not PixelCanvas.can_draw():
		return
	if not grown():
		if kind == "wheat":
			_shadow_live(20.0)
			_draw_wheat_young(growth())
			return
		var young: float = young_scale()
		if young > 0.0:
			_draw_young(young)
			return
		cv = PixelCanvas.live(self)
		_sapling(growth())
		return
	var sway: float = roundf(sin(_t * 30.0) * _shake * 3.0)
	if kind == "palm":
		var b: Dictionary = _baked_for(kind, dna)
		_shadow_live(40.0)
		draw_texture(b["body"], b["body_at"])
		draw_texture(b["crown"], b["crown_at"] + Vector2(sway, 0.0))
		cv = PixelCanvas.live(self)
		_palm_fruit(Vector2(sway, _crown_y()))
		return
	if kind == "bush":
		var bb: Dictionary = PixelFlora.bush()
		_shadow_live(30.0)
		var bs: Vector2 = Vector2(roundf(sway * 0.5), 0.0)
		# Куст — по краю: оттенок кроны, свои цветы и мелочь поверх (BiomeStyle.BUSHES).
		var look: Dictionary = BiomeStyle.bush(World.biome)
		var deco: String = String(look.get("deco", ""))
		draw_texture(bb["crown"], bb["at"] + bs, look.get("tint", Color.WHITE))
		if deco == "snow":
			for cap in [Rect2(-9.0, -22.0, 8.0, 2.0), Rect2(2.0, -24.0, 9.0, 2.0), Rect2(-15.0, -17.0, 6.0, 2.0),
					Rect2(10.0, -18.0, 6.0, 2.0)]:
				draw_rect(Rect2((cap as Rect2).position + bs, (cap as Rect2).size), Color("#F6FAFF"))
				draw_rect(Rect2((cap as Rect2).position + bs + Vector2(1.0, 2.0), Vector2((cap as Rect2).size.x - 2.0, 1.0)),
						Color("#C4D8EC"))
		var spots: Array = bb["flowers"]
		# Куст с ДНК цветёт цветами нашивки: лепестки — главный, серединка — второй.
		var petal: Color = Dna.color(dna, 0) if dna != 0 else look.get("petal", Color("#F7B6CF"))
		var mid: Color = Dna.color(dna, 1) if dna != 0 else look.get("mid", Color("#FFD39A"))
		for k in mini(fruit * 2, spots.size()):
			PixelFlora.draw_flower(self, spots[k] + bs, petal, mid)
		if deco == "embers":
			# Угольки тлеют в обугленных ветках и без цветов.
			for e in [Vector2(-12.0, -10.0), Vector2(7.0, -14.0), Vector2(-3.0, -20.0), Vector2(13.0, -6.0)]:
				draw_rect(Rect2((e as Vector2) + bs, Vector2(2.0, 2.0)), Color("#FF7A2A"))
				draw_rect(Rect2((e as Vector2) + bs, Vector2(1.0, 1.0)), Color("#FFE27A"))
		elif deco == "berries":
			# Ёлочный лес (#1245): куст — черничник, по нему ягодки с бликом.
			for e in [Vector2(-11.0, -9.0), Vector2(-4.0, -15.0), Vector2(5.0, -11.0), Vector2(11.0, -7.0),
					Vector2(0.0, -6.0), Vector2(-8.0, -19.0)]:
				draw_rect(Rect2((e as Vector2) + bs, Vector2(2.0, 2.0)), Color("#3A3E8C"))
				draw_rect(Rect2((e as Vector2) + bs, Vector2(1.0, 1.0)), Color("#8A92E0"))
		elif deco == "box":
			# Городская клумба: кирпичный ящик, куст растёт из него.
			draw_rect(Rect2(-14.0, -6.0, 28.0, 6.0), Color("#5A3428"))
			draw_rect(Rect2(-13.0, -5.0, 26.0, 4.0), Color("#B5654A"))
			draw_rect(Rect2(-13.0, -5.0, 26.0, 1.0), Color("#D08A6A"))
			for bx in [-5.0, 4.0]:
				draw_rect(Rect2(bx, -4.0, 1.0, 3.0), Color("#8E4A36"))
		return
	if kind == "wheat":
		_shadow_live(26.0)
		_draw_wheat(roundf(sway * 0.5))
		return
	if kind == "nest":
		_shadow_live(22.0)
		_draw_nest()
		return
	if kind == "cow":
		if floating:
			# «Морская корова»: качается на волне, вокруг рябь.
			var bob: float = roundf(sin(_t * 1.7 + float(index)) * 1.0)
			draw_set_transform(Vector2(0.0, bob))
			_draw_cow()
			draw_set_transform(Vector2.ZERO)
			_draw_veil(bob)
			_draw_ripples()
		else:
			_shadow_live(34.0)
			_draw_cow()
		return
	if kind == "boletus":
		_draw_boletus()
		return
	# Сакура и яблоня — по референсам детей (PixelFlora): ствол с ковром лепестков,
	# крона-облако с ветками; плоды и падающие лепестки — поверх.
	var t: Dictionary = _tree()
	_tex = t
	_shadow_live(float(info(kind)["w"]) * 14.0)
	_draw_body(t["body"], t["at"])
	draw_texture(t["crown"], t["at"] + Vector2(sway, 0.0))
	var c: Vector2 = Vector2(t["crown_c"]) + Vector2(sway, float(t["fruit_y"]))
	if kind == "sakura":
		_sakura_fruit(c)
	elif kind == "spruce":
		_cone_fruit(c)
		if has_squirrel():
			_draw_squirrel(sway)
	elif kind == "mushroom":
		_mush_fruit()
	elif kind == "rubber":
		_latex_fruit()
	else:
		_apple_fruit(c)


## Земля, что тянется от ствола в стороны без разрыва: x её левого и правого края от
## ствола, px. Дерево у края уступа: с той стороны земля кончается у самого ствола — тень и
## ковёр лепестков дальше не рисуем (раньше они висели над обрывом). Vector2(0, 0) — земли
## нет и под стволом.
func ground_span() -> Vector2:
	if _span_rev != World.solid_rev:
		_span_rev = World.solid_rev
		var c: Vector2i = World.world_to_cell(global_position + Vector2(0.0, 1.0))
		var s: Vector2 = GroundShadow.span(c.x, c.y, SPAN_CELLS)
		_span = Vector2.ZERO if s == Vector2.ZERO else Vector2(s.x - global_position.x, s.y - global_position.x)
	return _span


## Тень под растением (рисуется каждый кадр — две полоски), только над землёй.
func _shadow_live(w: float) -> void:
	var g: Vector2 = ground_span()
	_shadow_strip(Rect2(roundf(-w * 0.5), -1.0, roundf(w), 2.0), g)
	_shadow_strip(Rect2(roundf(-w * 0.35), 1.0, roundf(w * 0.7), 1.0), g)


## Полоска тени r, обрезанная по земле g (ground_span).
func _shadow_strip(r: Rect2, g: Vector2) -> void:
	var left: float = maxf(r.position.x, g.x)
	var right: float = minf(r.end.x, g.y)
	if right - left >= 1.0:
		draw_rect(Rect2(left, r.position.y, right - left, r.size.y), SHADOW)


## Ствол дерева — целиком, ковёр опавших лепестков у корней (нижние строки картинки,
## PixelFlora.CARPET_ROWS) — только над землёй.
func _draw_body(tex: Texture2D, at: Vector2) -> void:
	var sz: Vector2 = tex.get_size()
	var band: float = float(PixelFlora.GY - PixelFlora.CARPET_ROWS + 1)
	draw_texture_rect_region(tex, Rect2(at, Vector2(sz.x, band)), Rect2(0.0, 0.0, sz.x, band))
	var g: Vector2 = ground_span()
	var x0: float = clampf(g.x - at.x, 0.0, sz.x)
	var x1: float = clampf(g.y - at.x, 0.0, sz.x)
	if x1 - x0 >= 1.0:
		draw_texture_rect_region(tex, Rect2(at + Vector2(x0, band), Vector2(x1 - x0, sz.y - band)),
				Rect2(x0, band, x1 - x0, sz.y - band))


## Юное дерево размера s (young_scale): картинки взрослого дерева без ковра лепестков у корней
## и без плодов — их у юного дерева ещё нет. Тень — по размеру.
func _draw_young(s: float) -> void:
	_shadow_live(float(info(kind)["w"]) * 14.0 * s)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(s, s))
	if kind == "palm":
		var b: Dictionary = _baked_for(kind, dna)
		draw_texture(b["body"], b["body_at"])
		draw_texture(b["crown"], b["crown_at"])
	else:
		var t: Dictionary = _tree()
		_tex = t
		var body: Texture2D = t["body"]
		var band: float = float(PixelFlora.GY - PixelFlora.CARPET_ROWS + 1)
		draw_texture_rect_region(body, Rect2(t["at"], Vector2(body.get_width(), band)),
				Rect2(0.0, 0.0, body.get_width(), band))
		draw_texture(t["crown"], t["at"])
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Росток: стебелёк растёт вверх, листики прибавляются; у пальмы — веер, у сакуры —
## розовые почки.
func _sapling(g: float) -> void:
	var h: float = roundf(6.0 + 22.0 * g)
	var stem: Color = PALM_TRUNK if kind == "palm" else TRUNK
	_shadow_strip(Rect2(-6.0, -1.0, 12.0, 2.0), ground_span())
	cv.draw_rect(Rect2(-1.0, -h, 3.0, h), PixelCanvas.edge(stem))
	cv.draw_rect(Rect2(0.0, -h, 1.0, h), stem)
	var leaf: Color = {"sakura": SAKURA, "apple": APPLE_LEAF, "palm": PALM_LEAF, "bush": BUSH,
			"spruce": Color("#2F8058"), "mushroom": Color("#C6A8F0"), "rubber": Color("#45A87A"),
			"wheat": WHEAT_STEM}.get(kind, BUSH)
	# Росток с ДНК: листики — главного цвета нашивки, на макушке — цветок второго.
	if dna != 0:
		leaf = Dna.color(dna, 0)
	var pairs: int = 1 + int(g * 3.0)
	for k in pairs:
		var y: float = -h + 2.0 + float(k) * 6.0
		cv.draw_rect(Rect2(-5.0, y, 4.0, 3.0), PixelCanvas.edge(leaf))
		cv.draw_rect(Rect2(-4.0, y + 1.0, 3.0, 1.0), leaf)
		cv.draw_rect(Rect2(2.0, y - 1.0, 4.0, 3.0), PixelCanvas.edge(leaf))
		cv.draw_rect(Rect2(2.0, y, 3.0, 1.0), leaf)
	cv.draw_rect(Rect2(-2.0, -h - 3.0, 5.0, 3.0), leaf)
	if dna != 0:
		var bloom: PackedColorArray = Dna.bloom(dna)
		PixelFlora.draw_flower(self, Vector2(1.0, -h - 3.0), bloom[1], bloom[0])


## Высота центра кроны.
func _crown_y() -> float:
	return _crown_y_of(kind)


## Пальма: ствол и крона — пиксельными картинками (остальные — PixelFlora). Тень — не в
## картинке: её рисуем каждый кадр и режем по земле (_shadow_live).
func _baked_for(k: String, p_dna: int = 0) -> Dictionary:
	var key: String = k if p_dna == 0 else "%s|%d" % [k, p_dna]
	if _baked.has(key):
		return _baked[key]
	var w: float = float(info(k)["w"]) * 16.0 + 24.0
	var h: float = float(info(k)["h"]) * 16.0 + 24.0
	cv = PixelCanvas.baked(Rect2(-w * 0.5, -h, w, h + 6.0))
	_palm_body()
	var body: ImageTexture = cv.texture()
	var body_at: Vector2 = cv.top_left()
	cv = PixelCanvas.baked(Rect2(-w * 0.5, -h, w, h + 6.0))
	var c: Vector2 = Vector2(0.0, _crown_y_of(k))
	# Пальма с ДНК: перья листьев — главного цвета нашивки, жилки — его тень.
	var tones: PackedColorArray = Dna.leaf(p_dna) if p_dna != 0 else PackedColorArray()
	_palm_crown(c, tones[2] if p_dna != 0 else PALM_LEAF, tones[4] if p_dna != 0 else PALM_LEAF_D)
	_baked[key] = {"body": body, "body_at": body_at, "crown": cv.texture(), "crown_at": cv.top_left()}
	return _baked[key]


static func _crown_y_of(k: String) -> float:
	match k:
		"sakura":
			return -70.0
		"bush":
			return -10.0
		"palm":
			return -92.0
		"mushroom":
			return -72.0
		"rubber":
			return -80.0
		"wheat":
			return -14.0
		"nest":
			return -5.0
		"cow":
			return -14.0
		"boletus":
			return -6.0
	return -56.0


## Грибочки-боровички у ножки гигантского гриба (их и собирают E).
func _mush_fruit() -> void:
	# Грибочки стоят на земле: у края уступа — ближе к ножке, а не в воздухе.
	var g: Vector2 = ground_span()
	for k in fruit:
		var fp: Vector2 = Vector2([-16.0, 15.0, 22.0][k % 3], 0.0)
		if g != Vector2.ZERO:
			fp.x = clampf(fp.x, g.x + 3.0, g.y - 4.0)
		draw_rect(Rect2(fp + Vector2(-1.0, -4.0), Vector2(3.0, 4.0)), OUT)
		draw_rect(Rect2(fp + Vector2(0.0, -4.0), Vector2(1.0, 4.0)), Color("#F2E6D0"))
		draw_rect(Rect2(fp + Vector2(-3.0, -7.0), Vector2(7.0, 3.0)), OUT)
		draw_rect(Rect2(fp + Vector2(-2.0, -7.0), Vector2(5.0, 2.0)), Color("#C9865A"))
		draw_rect(Rect2(fp + Vector2(-1.0, -8.0), Vector2(3.0, 1.0)), Color("#C9865A"))
		draw_rect(Rect2(fp + Vector2(-1.0, -7.0), Vector2(1.0, 1.0)), Color("#F2C8A0"))


## Сок каучука: плошка висит на стволе всегда (в картинке ствола), сок в ней — по числу
## «плодов»: белая струйка от надреза и уровень в плошке; полная — капля через край.
func _latex_fruit() -> void:
	if fruit <= 0:
		return
	var milk: Color = Color("#F6F1E2")
	var shade: Color = Color("#D8D0BC")
	# Струйка по желобку от надреза к плошке.
	draw_rect(Rect2(0.0, -PixelFlora.RUBBER_CUT_Y + 1.0, 1.0, float(PixelFlora.RUBBER_CUT_Y - PixelFlora.RUBBER_CUP_Y) - 1.0), milk)
	# Сок в плошке горкой над краем: 1–3 px — сколько набежало.
	var level: int = mini(fruit, 3)
	var brim: float = -float(PixelFlora.RUBBER_CUP_Y) - float(level) + 1.0
	draw_rect(Rect2(-5.0, brim, 10.0, float(level)), milk)
	draw_rect(Rect2(3.0, brim, 2.0, float(level)), shade)
	draw_rect(Rect2(-4.0, brim, 2.0, 1.0), Color.WHITE)
	if fruit >= 3:
		# Полная плошка: капля сползает с края — издалека видно, что пора собирать.
		var drip: float = roundf(absf(sin(_t * 2.2)) * 3.0)
		draw_rect(Rect2(-7.0, -float(PixelFlora.RUBBER_CUP_Y) + 1.0 + drip, 1.0, 2.0), milk)


## Колоски (docs/cats.md, «Пирог своими лапами»): пучок стеблей, на трёх — золотые колосья.
## Сколько колосьев налилось — столько и срежут (fruit); срезанный стебель стоит коротким.
const WHEAT_STEM: Color = Color("#A9A04A")
const WHEAT_STEM_D: Color = Color("#7E7A34")
const WHEAT_SPROUT: Color = Color("#7FB04A")
const WHEAT_EAR: Color = Color("#E8C24A")
const WHEAT_EAR_HI: Color = Color("#FFE58A")
const WHEAT_EAR_D: Color = Color("#B88A2A")


func _draw_wheat(sway: float) -> void:
	# Трава у корней и два пустых стебелька — куртинку видно и когда колосья срезаны.
	for g in [[-10.0, 5.0], [-5.0, 8.0], [4.0, 7.0], [9.0, 5.0]]:
		draw_rect(Rect2(float(g[0]), -float(g[1]), 1.0, float(g[1])), WHEAT_STEM_D)
	for k in 3:
		var x: float = -7.0 + float(k) * 7.0
		var ripe: bool = k < fruit
		var h: float = [17.0, 20.0, 16.0][k] if ripe else 9.0
		var top: float = sway if ripe else 0.0
		# Стебель: низ стоит, верх качается вместе с колосом.
		draw_rect(Rect2(x, -h * 0.5, 1.0, h * 0.5), WHEAT_STEM)
		draw_rect(Rect2(x + top, -h, 1.0, h * 0.5), WHEAT_STEM)
		draw_rect(Rect2(x + 1.0, -6.0, 2.0, 1.0), WHEAT_STEM_D)
		if not ripe:
			continue
		var ex: float = x + top
		# Колос — овал 3×8 в тёмной кромке со срезанными углами: зёрна ёлочкой (слева блик,
		# справа тень), сверху три усика. Макушка клонится в сторону от середины куртинки.
		var lean: float = float(k - 1)
		draw_rect(Rect2(ex - 2.0, -h - 5.0, 5.0, 7.0), OUT)
		draw_rect(Rect2(ex - 1.0 + lean, -h - 7.0, 3.0, 2.0), OUT)
		draw_rect(Rect2(ex - 1.0, -h + 2.0, 3.0, 1.0), OUT)
		draw_rect(Rect2(ex - 1.0, -h - 5.0, 3.0, 7.0), WHEAT_EAR)
		draw_rect(Rect2(ex + lean, -h - 6.0, 1.0, 1.0), WHEAT_EAR)
		for row in 4:
			var gy: float = -h - 5.0 + float(row) * 2.0
			draw_rect(Rect2(ex - 1.0, gy, 1.0, 1.0), WHEAT_EAR_HI)
			draw_rect(Rect2(ex + 1.0, gy, 1.0, 1.0), WHEAT_EAR_D)
			if row < 3:
				draw_rect(Rect2(ex, gy + 1.0, 1.0, 1.0), WHEAT_EAR_D)
		for awn in [[-2.0, 2.0], [0.0, 3.0], [2.0, 2.0]]:
			draw_rect(Rect2(ex + float(awn[0]) + lean, -h - 7.0 - float(awn[1]), 1.0, float(awn[1])), WHEAT_EAR_HI)


## Росток колосков: зелёные стебельки тянутся вверх, колосьев ещё нет (дереву — _sapling).
func _draw_wheat_young(g: float) -> void:
	for tuft in [[-10.0, 3.0], [9.0, 3.0]]:
		draw_rect(Rect2(float(tuft[0]), -float(tuft[1]), 1.0, float(tuft[1])), WHEAT_STEM_D)
	for k in 3:
		var x: float = -7.0 + float(k) * 7.0
		var h: float = roundf(3.0 + [9.0, 12.0, 8.0][k] * g)
		draw_rect(Rect2(x, -h, 1.0, h), WHEAT_SPROUT)
		draw_rect(Rect2(x + 1.0, -h + 1.0, 1.0, 1.0), WHEAT_SPROUT)
		if g > 0.5:
			draw_rect(Rect2(x - 1.0, -h + 3.0, 1.0, 1.0), WHEAT_SPROUT)


## Гнездо пыхтунов: чаша из сухой травы, в ней — яйца в крапинку (fruit). Сторожа-пыхтуна
## рядом рисует StrangeFolk: он греет кладку и ныряет в землю, когда котик подходит.
const NEST_TWIG: Color = Color("#B89A5A")
const NEST_TWIG_D: Color = Color("#7E6436")
const NEST_TWIG_HI: Color = Color("#E0C888")
const NEST_EGG: Color = Color("#F6EBD2")
const NEST_SPECK: Color = Color("#B98A5E")


func _draw_nest() -> void:
	# Яйца — за передним краем чаши: видны макушки.
	for k in fruit:
		var ex: float = -5.0 + float(k) * 6.0
		draw_rect(Rect2(ex - 1.0, -11.0, 5.0, 6.0), OUT)
		draw_rect(Rect2(ex, -10.0, 3.0, 5.0), NEST_EGG)
		draw_rect(Rect2(ex, -10.0, 1.0, 2.0), Color.WHITE)
		draw_rect(Rect2(ex + 1.0, -8.0, 1.0, 1.0), NEST_SPECK)
		draw_rect(Rect2(ex + 2.0, -10.0, 1.0, 1.0), NEST_SPECK)
	# Чаша: тёмная кромка, плетёнка через пиксель, светлый верхний край, торчащие веточки.
	draw_rect(Rect2(-9.0, -7.0, 18.0, 7.0), OUT)
	draw_rect(Rect2(-8.0, -6.0, 16.0, 5.0), NEST_TWIG)
	draw_rect(Rect2(-8.0, -6.0, 16.0, 1.0), NEST_TWIG_HI)
	for x in range(-7, 8, 3):
		draw_rect(Rect2(float(x), -4.0, 2.0, 1.0), NEST_TWIG_D)
		draw_rect(Rect2(float(x) + 1.0, -2.0, 2.0, 1.0), NEST_TWIG_D)
	draw_rect(Rect2(-11.0, -8.0, 3.0, 1.0), NEST_TWIG_D)
	draw_rect(Rect2(8.0, -9.0, 3.0, 1.0), NEST_TWIG_D)
	draw_rect(Rect2(-10.0, -1.0, 20.0, 1.0), NEST_TWIG_D)


## Коровка-котик (#1216): котик в коровьих пятнах лежит в траве боком к зрителю, голова справа.
## Жуёт (нижняя челюсть ходит), машет хвостом, изредка моргает; на шее колокольчик. Молоко
## нагулялось (fruit) — над спиной покачивается белая капелька: издалека видно, что пора доить.
const COW_WHITE: Color = Color("#F6F3EA")
const COW_SHADE: Color = Color("#D8D2C4")
const COW_SPOT: Color = Color("#2E2A30")
const COW_PINK: Color = Color("#F2A6B4")
const COW_HORN: Color = Color("#E8D6A0")
const COW_BELL: Color = Color("#F2C440")


## Сухая посадка в стороне от волны. Клетки выбранной дуги оставляем свободными
## от завала, а саму опору — твёрдой до конца прыжка.
func plan_blast_landing(at: Vector2, guards: Dictionary) -> Vector2i:
	var unavailable := Vector2i(-1, -1)
	if not alive or floating or _cow_flight_t < 1.0:
		return unavailable
	_reserve_cow_space(global_position, guards)
	var here: Vector2i = World.world_to_cell(global_position)
	var direction: int = -1 if global_position.x < at.x else 1
	for span in [5, 4, 3, 2]:
		for dy in [0, -1, 1, -2, 2]:
			var cell := Vector2i(here.x + direction * int(span), here.y + int(dy))
			if not World.in_bounds(cell.x, cell.y) or not World.is_solid_cell(cell) or World.is_protected(cell):
				continue
			var end: Vector2 = _cow_feet(cell)
			var clear: bool = true
			for i in range(13):
				var point: Vector2 = _cow_hop_point(global_position, end, float(i) / 12.0)
				if not _cow_hop_clear(point):
					clear = false
					break
			if clear:
				guards[cell] = true
				for i in range(13):
					_reserve_cow_space(_cow_hop_point(global_position, end, float(i) / 12.0), guards)
				return cell
	return unavailable


func _cow_feet(cell: Vector2i) -> Vector2:
	return World.cell_to_world(cell) - Vector2(0.0, float(World.TILE) * 0.5)


func _cow_hop_point(from: Vector2, to: Vector2, t: float) -> Vector2:
	return from.lerp(to, t) - Vector2(0.0, sin(PI * t) * COW_HOP_HEIGHT)


func _cow_space(point: Vector2) -> Rect2i:
	var top: Vector2i = World.world_to_cell(point + Vector2(-17.0, -23.0))
	var bottom: Vector2i = World.world_to_cell(point + Vector2(17.0, -0.1))
	return Rect2i(top, bottom - top + Vector2i.ONE)


func _reserve_cow_space(point: Vector2, guards: Dictionary) -> void:
	var space: Rect2i = _cow_space(point)
	for y in range(space.position.y, space.end.y):
		for x in range(space.position.x, space.end.x):
			guards[Vector2i(x, y)] = true


func _cow_hop_clear(point: Vector2) -> bool:
	var space: Rect2i = _cow_space(point)
	for y in range(space.position.y, space.end.y):
		for x in range(space.position.x, space.end.x):
			var cell := Vector2i(x, y)
			if World.is_solid_cell(cell) or World.fluid_level(cell) > 0 or World.lava_level(cell) > 0 \
					or World.machines.has(cell) or World.is_protected(cell):
				return false
	return true


## Сохраняется точка приземления, а не промежуточный кадр прыжка. У гостя
## новая точка анимируется, при загрузке сразу становимся на неё.
func set_cow_landing(cell: Vector2i, animate: bool) -> void:
	if (animate and cell == cow_blast_landing) or not World.in_bounds(cell.x, cell.y):
		return
	var landing: Vector2 = _cow_feet(cell)
	cow_blast_landing = cell
	if animate and global_position.distance_squared_to(landing) <= pow(float(World.TILE) * 7.0, 2.0):
		_cow_flight_from = global_position
		_cow_flight_t = 0.0
		floating = false
	else:
		_cow_flight_t = 1.0
		global_position = landing
	_cow_goal = INF
	_span_rev = -1
	queue_redraw()


## В сохранении до появления прыжка место коровки определяется исходной клеткой.
func reset_cow_landing() -> void:
	if cow_blast_landing.x < 0:
		return
	cow_blast_landing = Vector2i(-1, -1)
	_cow_flight_t = 1.0
	global_position = home_pos
	_cow_goal = INF
	_span_rev = -1
	queue_redraw()


## Коровка-котик (#1539): где ей быть сейчас. Стоит на земле — на месте; под лапами пусто — ниже,
## до земли; в воде — на её поверхности (лапы под водой на COW_FLOAT_DEPTH). Застроили — где была.
## Шаг к цели — каждый кадр, сама цель — раз в COW_CHECK, а в пути — каждый кадр. Первый расчёт (мир построен, загружен,
## гость вошёл) ставит коровку на место сразу: текущую высоту выводят из мира.
func _cow_tick(dt: float) -> void:
	if _cow_flight_t < 1.0:
		_cow_flight_t = minf(_cow_flight_t + dt / COW_HOP_TIME, 1.0)
		global_position = _cow_hop_point(_cow_flight_from, _cow_feet(cow_blast_landing), _cow_flight_t)
		_span_rev = -1
		queue_redraw()
		return
	var first: bool = _cow_goal == INF
	_cow_t -= dt
	# В пути цель — каждый кадр: под падающей коровкой могли поставить блок, а сдвинутую с места
	# (сценарий, редактор) старая цель не утащит.
	if _cow_t <= 0.0 or first or not is_equal_approx(global_position.y, _cow_goal):
		_cow_t = COW_CHECK
		_cow_goal = cow_rest_y()
	if first:
		global_position.y = _cow_goal
	floating = _cow_goal_float and absf(global_position.y - _cow_goal) < float(World.TILE)
	if is_equal_approx(global_position.y, _cow_goal):
		return
	var speed: float = COW_RISE if _cow_goal < global_position.y else COW_FALL
	global_position.y = move_toward(global_position.y, _cow_goal, speed * dt)
	_span_rev = -1   # тень и ковёр — по новой земле
	queue_redraw()


## y лап коровки там, где ей место (см. _cow_tick); заодно — плавает ли она там.
func cow_rest_y() -> float:
	var t: float = float(World.TILE)
	var x: int = World.world_to_cell(global_position).x
	var row: int = int(floor(global_position.y / t))
	_cow_goal_float = false
	# Вода в клетке тела (или плавает — и под лапами вода): к поверхности.
	if _cow_wet(x, row - 1) or (floating and _cow_wet(x, row)):
		var top: int = row - 1 if _cow_wet(x, row - 1) else row
		while top > 0 and _cow_wet(x, top - 1):
			top -= 1
		return _cow_on_water(x, top)
	if _cow_ground(x, row):
		return float(row) * t
	# Под лапами пусто: вниз до земли или до воды.
	var r: int = row
	while r < World.H - 1:
		if _cow_wet(x, r):
			return _cow_on_water(x, r)
		if _cow_ground(x, r):
			return float(r) * t
		r += 1
	return global_position.y


## y лап коровки на воде столбца x, верх которой — клетка top: поверхность — по уровню воды в
## верхней клетке (как у странного народца), лапы на COW_FLOAT_DEPTH глубже. Мелко (лапы достают
## дна) — стоит на дне и не плавает.
func _cow_on_water(x: int, top: int) -> float:
	var t: float = float(World.TILE)
	var lvl: float = float(World.fluid_level(Vector2i(x, top))) / float(World.FLUID_MAX)
	var feet: float = float(top + 1) * t - lvl * t + COW_FLOAT_DEPTH
	var bottom: int = top
	while bottom < World.H - 1 and _cow_wet(x, bottom):
		bottom += 1
	var floor_y: float = float(bottom) * t
	if feet >= floor_y and _cow_ground(x, bottom):
		return floor_y
	_cow_goal_float = true
	return feet


## Земля под коровкой: хоть одна из трёх клеток под ней твёрдая.
func _cow_ground(x: int, row: int) -> bool:
	for dx in [-1, 0, 1]:
		if World.is_solid_cell(Vector2i(x + dx, row)):
			return true
	return false


## Вода в клетке столбца x.
func _cow_wet(x: int, row: int) -> bool:
	return World.fluid_level(Vector2i(x, row)) > 0


## Подводная часть плавающей коровки — под полупрозрачной водой (вода мира рисуется под
## растениями), по телу идёт светлая кромка поверхности. Только по силуэту тела и лапок: рядом
## вода своя. bob — покачивание тела, кромка стоит на месте.
const COW_VEIL: Color = Color(0.42, 0.57, 0.56, 0.62)
const COW_EDGE: Color = Color(0.75, 0.85, 0.79, 0.75)


func _draw_veil(bob: float) -> void:
	var y: float = -COW_FLOAT_DEPTH
	draw_rect(Rect2(-13.0, y + 1.0, 22.0, COW_FLOAT_DEPTH - 1.0 + bob), COW_VEIL)
	draw_rect(Rect2(9.0, -2.0 + bob, 2.0, 2.0), COW_VEIL)
	draw_rect(Rect2(-13.0, y, 22.0, 1.0), COW_EDGE)


## Рябь у плавающей коровки: две светлые чёрточки по воде с каждой стороны.
func _draw_ripples() -> void:
	var y: float = -COW_FLOAT_DEPTH
	var k: float = 0.5 + 0.5 * sin(_t * 2.3 + float(index))
	var col: Color = Color(0.86, 0.95, 1.0, 0.45 + 0.35 * k)
	for side in [-1.0, 1.0]:
		var x0: float = 15.0 if side > 0.0 else -19.0
		draw_rect(Rect2(x0 + side * k * 2.0, y, 4.0, 1.0), col)
		draw_rect(Rect2(x0 + side * (6.0 + k * 3.0), y + 1.0, 3.0, 1.0), Color(col, col.a * 0.6))


func _draw_cow() -> void:
	var chew: float = 1.0 if fmod(_t * 3.0, 1.0) < 0.5 else 0.0
	var wag: float = roundf(sin(_t * 2.4) * 2.0)
	var blink: bool = fmod(_t + float(index) * 0.7, 4.0) < 0.15
	# Хвост: тянется влево от крупа, кисточка машет.
	draw_rect(Rect2(-17.0, -10.0 + wag, 5.0, 3.0), OUT)
	draw_rect(Rect2(-16.0, -9.0 + wag, 3.0, 1.0), COW_WHITE)
	draw_rect(Rect2(-18.0, -12.0 + wag * 1.5, 3.0, 4.0), OUT)
	draw_rect(Rect2(-17.0, -11.0 + wag * 1.5, 1.0, 2.0), COW_SPOT)
	# Тело: лежит, ноги поджаты; низ в тени.
	draw_rect(Rect2(-13.0, -12.0, 22.0, 12.0), OUT)
	draw_rect(Rect2(-12.0, -11.0, 20.0, 10.0), COW_WHITE)
	draw_rect(Rect2(-12.0, -3.0, 20.0, 2.0), COW_SHADE)
	for s in [Rect2(-10.0, -10.0, 5.0, 3.0), Rect2(-3.0, -7.0, 4.0, 3.0), Rect2(3.0, -11.0, 4.0, 2.0),
			Rect2(-8.0, -5.0, 3.0, 2.0)]:
		draw_rect(s, COW_SPOT)
	# Лапки спереди — белые носочки.
	draw_rect(Rect2(5.0, -2.0, 6.0, 2.0), OUT)
	draw_rect(Rect2(6.0, -2.0, 4.0, 1.0), COW_WHITE)
	# Голова: кошачья, с пятном у уха; рожки над ушами, розовый нос; челюсть жуёт.
	draw_rect(Rect2(7.0, -19.0, 11.0, 10.0 + chew), OUT)
	draw_rect(Rect2(8.0, -18.0, 9.0, 8.0 + chew), COW_WHITE)
	draw_rect(Rect2(8.0, -18.0, 3.0, 3.0), COW_SPOT)
	draw_rect(Rect2(8.0, -21.0, 3.0, 3.0), OUT)
	draw_rect(Rect2(14.0, -21.0, 3.0, 3.0), OUT)
	draw_rect(Rect2(9.0, -20.0, 1.0, 2.0), COW_PINK)
	draw_rect(Rect2(15.0, -20.0, 1.0, 2.0), COW_PINK)
	draw_rect(Rect2(7.0, -22.0, 2.0, 2.0), COW_HORN)
	draw_rect(Rect2(16.0, -22.0, 2.0, 2.0), COW_HORN)
	if blink:
		draw_rect(Rect2(10.0, -15.0, 2.0, 1.0), COW_SPOT)
		draw_rect(Rect2(14.0, -15.0, 2.0, 1.0), COW_SPOT)
	else:
		draw_rect(Rect2(10.0, -16.0, 2.0, 2.0), COW_SPOT)
		draw_rect(Rect2(14.0, -16.0, 2.0, 2.0), COW_SPOT)
	draw_rect(Rect2(12.0, -13.0, 2.0, 1.0), COW_PINK)
	# Колокольчик на шее.
	draw_rect(Rect2(10.0, -9.0 + chew, 3.0, 3.0), OUT)
	draw_rect(Rect2(11.0, -8.0 + chew, 1.0, 1.0), COW_BELL)
	# Молоко нагулялось — капелька над спиной.
	if fruit > 0:
		var bob: float = roundf(sin(_t * 3.0) * 1.5)
		var d: Vector2 = Vector2(-2.0, -20.0 + bob)
		draw_rect(Rect2(d + Vector2(-2.0, -1.0), Vector2(5.0, 6.0)), OUT)
		draw_rect(Rect2(d + Vector2(-1.0, 1.0), Vector2(3.0, 3.0)), COW_WHITE)
		draw_rect(Rect2(d + Vector2(0.0, 0.0), Vector2(1.0, 1.0)), COW_WHITE)
		draw_rect(Rect2(d + Vector2(-1.0, 1.0), Vector2(1.0, 1.0)), Color.WHITE)


## Боровики (#1245): кочка мха с хвоинками и папоротничком; выросли (fruit) — из мха стоят
## грибы: толстая светлая ножка, бурая шляпка с бликом. Собрали — остаётся мох: место видно.
const BOLETUS_CAP: Color = Color("#8A5232")
const BOLETUS_CAP_HI: Color = Color("#B8784A")
const BOLETUS_STEM: Color = Color("#F2E6CC")
const BOLETUS_STEM_D: Color = Color("#CDBB98")
const BOLETUS_MOSS: Color = Color("#4E8A3E")
const BOLETUS_MOSS_HI: Color = Color("#86B65A")


func _draw_boletus() -> void:
	# Кочка мха и хвоинки.
	draw_rect(Rect2(-10.0, -3.0, 20.0, 3.0), OUT)
	draw_rect(Rect2(-9.0, -2.0, 18.0, 2.0), BOLETUS_MOSS)
	for x in [-8.0, -4.0, 1.0, 5.0]:
		draw_rect(Rect2(x, -2.0, 2.0, 1.0), BOLETUS_MOSS_HI)
	draw_rect(Rect2(-6.0, -1.0, 2.0, 1.0), Color("#A8743E"))
	draw_rect(Rect2(3.0, -1.0, 3.0, 1.0), Color("#A8743E"))
	# Папоротничек сбоку: три листика лесенкой.
	for k in 3:
		draw_rect(Rect2(7.0 + float(k), -4.0 - float(k) * 2.0, 3.0, 1.0), BOLETUS_MOSS)
	# Грибы: первый — крупный посередине, второй — поменьше слева.
	for k in fruit:
		var at: Vector2 = Vector2(0.0, 0.0) if k == 0 else Vector2(-6.0, 0.0)
		var big: bool = k == 0
		var sw: float = 4.0 if big else 3.0
		var sh: float = 5.0 if big else 4.0
		var cw: float = 9.0 if big else 7.0
		draw_rect(Rect2(at + Vector2(-sw * 0.5 - 1.0, -sh - 2.0), Vector2(sw + 2.0, sh + 1.0)), OUT)
		draw_rect(Rect2(at + Vector2(-sw * 0.5, -sh - 1.0), Vector2(sw, sh)), BOLETUS_STEM)
		draw_rect(Rect2(at + Vector2(sw * 0.5 - 1.0, -sh - 1.0), Vector2(1.0, sh)), BOLETUS_STEM_D)
		var cy: float = -sh - 5.0
		draw_rect(Rect2(at + Vector2(-cw * 0.5 - 1.0, cy - 1.0), Vector2(cw + 2.0, 5.0)), OUT)
		draw_rect(Rect2(at + Vector2(-cw * 0.5 + 1.0, cy - 2.0), Vector2(cw - 2.0, 1.0)), OUT)
		draw_rect(Rect2(at + Vector2(-cw * 0.5, cy), Vector2(cw, 3.0)), BOLETUS_CAP)
		draw_rect(Rect2(at + Vector2(-cw * 0.5 + 1.0, cy - 1.0), Vector2(cw - 2.0, 1.0)), BOLETUS_CAP)
		draw_rect(Rect2(at + Vector2(-cw * 0.5 + 1.0, cy), Vector2(3.0, 1.0)), BOLETUS_CAP_HI)
		draw_rect(Rect2(at + Vector2(-cw * 0.5, cy + 2.0), Vector2(cw, 1.0)), BOLETUS_CAP.darkened(0.25))


## Белка на ели (#1245): сидит на нижней лапе, спускается к корням погрызть шишку и снова
## лезет вверх — по своему расписанию (номер ели сдвигает его, белки не ходят в ногу). Свой
## котик рядом без шишки — белка удирает на макушку; с шишкой в лапе — сидит на нижней лапе и
## смотрит на него. На ветках белки — сушёные грибы (белки и правда сушат грибы на ветках), у
## корней — шелуха шишек. Всё — рисунок: у каждого в сети своё, по сети не идёт.
const SQ_FUR: Color = Color("#C8682E")
const SQ_FUR_D: Color = Color("#8E4420")
const SQ_BELLY: Color = Color("#F2D8B0")
const SQ_SPEED: float = 70.0
var _sq_at: Vector2 = Vector2(9999.0, 0.0)
var _sq_face: float = 1.0


## Куда белке сейчас: на нижнюю лапу, на макушку или к корням.
func _squirrel_goal(shape: Array) -> Vector2:
	var trunk: float = float(shape[0])
	var step: float = float(shape[2])
	var half1: float = float(shape[4]) - float(shape[5])
	var side: float = -1.0 if index % 2 == 0 else 1.0
	var branch: Vector2 = Vector2(side * roundf(half1 * 0.5), -(trunk + step) - 1.0)
	var top_y: float = -float(PixelFlora.fir_box(variant()).size.y) + 16.0
	var top: Vector2 = Vector2(side * 2.0, top_y)
	var me = Game.local_player
	if me != null and is_instance_valid(me):
		var d: float = (me as Node2D).global_position.distance_to(global_position)
		if d < 80.0:
			var sel = me.inv.selected_stack() if me.get("inv") != null else null
			if sel != null and not sel.is_empty() and sel.id == IDs.I.SEED_SPRUCE:
				_sq_face = signf((me as Node2D).global_position.x - global_position.x)
				return branch
			return top
	var phase: float = fmod(_t + float(index) * 3.7, 18.0)
	if phase < 7.0:
		return branch
	if phase < 13.0:
		return Vector2(side * 9.0, 0.0)
	return top if phase < 15.0 else branch


func _draw_squirrel(sway: float) -> void:
	var shape: Array = PixelFlora.FIR_SHAPES.get(variant(), [])
	if shape.is_empty():
		return
	# Сушёные грибы на ветках и шелуха у корней — знак, что на ели живёт белка.
	var half2: float = float(shape[4]) - 2.0 * float(shape[5])
	var y2: float = -(float(shape[0]) + 2.0 * float(shape[2])) - 1.0
	for m in [Vector2(roundf(half2 * 0.8) + sway, y2), Vector2(-roundf(half2 * 0.6) + sway, y2 - float(shape[2]))]:
		draw_rect(Rect2((m as Vector2) + Vector2(-2.0, -3.0), Vector2(5.0, 3.0)), OUT)
		draw_rect(Rect2((m as Vector2) + Vector2(-1.0, -2.0), Vector2(3.0, 1.0)), Color("#9A6A42"))
		draw_rect(Rect2((m as Vector2) + Vector2(0.0, 0.0), Vector2(1.0, 1.0)), Color("#E8DCC0"))
	for s in [Vector2(-7.0, -1.0), Vector2(5.0, -1.0), Vector2(9.0, -2.0)]:
		draw_rect(Rect2(s, Vector2(2.0, 1.0)), Color("#8E623E"))
	var goal: Vector2 = _squirrel_goal(shape)
	if _sq_at.x > 9000.0:
		_sq_at = goal
	var dt: float = get_process_delta_time()
	var was: Vector2 = _sq_at
	# По стволу: сначала к середине, потом вверх или вниз, потом вбок — белка лезет по коре.
	if absf(_sq_at.y - goal.y) > 0.5 and absf(_sq_at.x) > 0.5:
		_sq_at.x = move_toward(_sq_at.x, 0.0, SQ_SPEED * dt)
	elif absf(_sq_at.y - goal.y) > 0.5:
		_sq_at.y = move_toward(_sq_at.y, goal.y, SQ_SPEED * dt)
	else:
		_sq_at.x = move_toward(_sq_at.x, goal.x, SQ_SPEED * dt)
	var moving: bool = was.distance_to(_sq_at) > 0.01
	if moving and absf(_sq_at.x - was.x) > 0.01:
		_sq_face = signf(_sq_at.x - was.x)
	var at: Vector2 = (_sq_at + Vector2(sway if _sq_at.y < -4.0 else 0.0, 0.0)).round()
	var f: float = _sq_face if _sq_face != 0.0 else 1.0
	var flick: float = 1.0 if fmod(_t * 2.0 + float(index), 3.0) < 0.2 else 0.0
	var climbing: bool = moving and absf(_sq_at.x) < 0.5
	if climbing:
		# На стволе — вертикально, хвост вниз.
		draw_rect(Rect2(at + Vector2(-2.0, -8.0), Vector2(5.0, 9.0)), OUT)
		draw_rect(Rect2(at + Vector2(-1.0, -7.0), Vector2(3.0, 7.0)), SQ_FUR)
		draw_rect(Rect2(at + Vector2(-1.0, -9.0), Vector2(1.0, 1.0)), SQ_FUR_D)
		draw_rect(Rect2(at + Vector2(1.0, -9.0), Vector2(1.0, 1.0)), SQ_FUR_D)
		draw_rect(Rect2(at + Vector2(-1.0, 1.0), Vector2(3.0, 4.0)), SQ_FUR_D)
		return
	# Хвост пушистой дугой за спиной, тело, светлое брюшко, голова с кисточками на ушах.
	var tx: float = -f * 5.0
	draw_rect(Rect2(at + Vector2(tx - 3.0, -12.0 - flick), Vector2(6.0, 11.0)), OUT)
	draw_rect(Rect2(at + Vector2(tx - 2.0, -11.0 - flick), Vector2(4.0, 9.0)), SQ_FUR_D)
	draw_rect(Rect2(at + Vector2(tx - 2.0 + (1.0 if f > 0.0 else 0.0), -11.0 - flick), Vector2(3.0, 2.0)), SQ_FUR)
	draw_rect(Rect2(at + Vector2(-3.0, -7.0), Vector2(7.0, 7.0)), OUT)
	draw_rect(Rect2(at + Vector2(-2.0, -6.0), Vector2(5.0, 6.0)), SQ_FUR)
	draw_rect(Rect2(at + Vector2(0.0 if f > 0.0 else -2.0, -4.0), Vector2(2.0, 4.0)), SQ_BELLY)
	var hx: float = f * 2.0
	draw_rect(Rect2(at + Vector2(hx - 2.0, -11.0), Vector2(5.0, 5.0)), OUT)
	draw_rect(Rect2(at + Vector2(hx - 1.0, -10.0), Vector2(3.0, 3.0)), SQ_FUR)
	draw_rect(Rect2(at + Vector2(hx - 1.0, -12.0), Vector2(1.0, 2.0)), SQ_FUR_D)
	draw_rect(Rect2(at + Vector2(hx + 1.0, -12.0), Vector2(1.0, 2.0)), SQ_FUR_D)
	draw_rect(Rect2(at + Vector2(hx + (1.0 if f > 0.0 else -1.0), -9.0), Vector2(1.0, 1.0)), OUT)
	# У корней — грызёт шишку в лапках.
	if _sq_at.y > -2.0 and not moving:
		var nib: float = 1.0 if fmod(_t * 6.0, 1.0) < 0.5 else 0.0
		draw_rect(Rect2(at + Vector2(f * 4.0 - 1.0, -6.0 + nib), Vector2(2.0, 3.0)), Color("#8E623E"))


## Шишки висят под нижними лапами ёлочки.
func _cone_fruit(c: Vector2) -> void:
	for k in fruit:
		var fp: Vector2 = (c + Vector2(-14.0 + float(k) * 14.0, float([0, 4, 1][k % 3]))).round()
		draw_rect(Rect2(fp + Vector2(-2.0, -1.0), Vector2(4.0, 6.0)), OUT)
		draw_rect(Rect2(fp + Vector2(-1.0, 0.0), Vector2(2.0, 4.0)), Color("#8E623E"))
		draw_rect(Rect2(fp + Vector2(-1.0, 1.0), Vector2(1.0, 1.0)), Color("#B08258"))


## Вишни висят, пока не сорвали.
func _sakura_fruit(c: Vector2) -> void:
	for k in fruit:
		var fp: Vector2 = (c + Vector2(-22.0 + float(k) * 11.0, float([0, 5, 2, 6, 1][k % 5]))).round()
		# Две вишенки на общем хвостике.
		draw_rect(Rect2(fp + Vector2(0.0, -5.0), Vector2(1.0, 2.0)), Color("#5C7A3A"))
		draw_rect(Rect2(fp + Vector2(-2.0, -3.0), Vector2(1.0, 1.0)), Color("#5C7A3A"))
		draw_rect(Rect2(fp + Vector2(1.0, -3.0), Vector2(1.0, 1.0)), Color("#5C7A3A"))
		for dx in [-3.0, 1.0]:
			if dna != 0:   # на листве любого цвета вишню видно: тёмная кромка
				draw_rect(Rect2(fp + Vector2(dx - 1.0, -3.0), Vector2(5.0, 5.0)), OUT)
			draw_rect(Rect2(fp + Vector2(dx, -2.0), Vector2(3.0, 3.0)), Color("#C21A48"))
			draw_rect(Rect2(fp + Vector2(dx, -2.0), Vector2(2.0, 2.0)), Color("#E8325E"))
			draw_rect(Rect2(fp + Vector2(dx, -2.0), Vector2(1.0, 1.0)), Color("#FFB0C4"))


func _apple_fruit(c: Vector2) -> void:
	var autumn: bool = variant() == "apple_autumn"
	var body: Color = Color("#E8B030") if autumn else APPLE
	var dark: Color = Color("#B87818") if autumn else Color("#A82430")
	for k in fruit:
		var ap: Vector2 = (c + Vector2(-16.0 + float(k) * 11.0, float((k * 7) % 3) * 4.0)).round()
		# Яблочко 5×5 со срезанными углами, бликом и хвостиком.
		if dna != 0:   # на листве любого цвета яблоко видно: тёмная кромка
			draw_rect(Rect2(ap + Vector2(-3.0, -2.0), Vector2(7.0, 4.0)), OUT)
			draw_rect(Rect2(ap + Vector2(-2.0, -4.0), Vector2(5.0, 8.0)), OUT)
		draw_rect(Rect2(ap + Vector2(-2.0, -2.0), Vector2(5.0, 4.0)), body)
		draw_rect(Rect2(ap + Vector2(-1.0, -3.0), Vector2(3.0, 1.0)), body)
		draw_rect(Rect2(ap + Vector2(-1.0, 2.0), Vector2(3.0, 1.0)), dark)
		draw_rect(Rect2(ap + Vector2(2.0, 0.0), Vector2(1.0, 2.0)), dark)
		draw_rect(Rect2(ap + Vector2(-1.0, -2.0), Vector2(1.0, 1.0)), Color("#FFF2E0"))
		draw_rect(Rect2(ap + Vector2(0.0, -5.0), Vector2(1.0, 2.0)), Color("#5E3A26"))
		draw_rect(Rect2(ap + Vector2(1.0, -5.0), Vector2(2.0, 1.0)), Color("#5C9A3A"))


## Пальма у воды: ствол кольцами с наклоном, перья листьев веером, кокосы под кроной.
const PALM_TRUNK: Color = Color("#C8A06A")
const PALM_LEAF: Color = Color("#7CC08A")
const PALM_LEAF_D: Color = Color("#5E9E70")
const COCONUT_C: Color = Color("#8E623E")


## Точка ствола на высоте t (0 — земля, 1 — макушка): ствол чуть изогнут вправо.
static func _palm_at(t: float) -> Vector2:
	return Vector2(10.0 * t * t, -88.0 * t)


func _palm_body() -> void:
	var edge: Color = PixelCanvas.edge(PALM_TRUNK)
	var n: int = 12
	for i in n:
		var p: Vector2 = _palm_at(float(i) / float(n))
		var w: float = 9.0 - float(i) * 0.25
		cv.draw_rect(Rect2(p.x - w * 0.5 - 1.0, p.y - 8.0, w + 2.0, 9.0), edge)
	cv.use_pattern(PixelCanvas.material("stalk", PALM_TRUNK))
	for i in n:
		var p2: Vector2 = _palm_at(float(i) / float(n))
		var w2: float = 9.0 - float(i) * 0.25
		cv.draw_rect(Rect2(p2.x - w2 * 0.5, p2.y - 7.0, w2, 7.0), PALM_TRUNK)
	cv.use_pattern(null)
	# Кольца ствола.
	for i in n:
		var p3: Vector2 = _palm_at(float(i) / float(n))
		var w3: float = 9.0 - float(i) * 0.25
		cv.draw_rect(Rect2(p3.x - w3 * 0.5, p3.y - 1.0, w3, 1.0), PALM_TRUNK.darkened(0.2))


func _palm_crown(c: Vector2, leaf: Color = PALM_LEAF, leaf_d: Color = PALM_LEAF_D) -> void:
	var top: Vector2 = c + Vector2(_palm_at(1.0).x, 0.0)
	var fronds: Array = [[-1.0, 0.15], [-1.0, -0.35], [-0.5, -0.9], [0.5, -0.9], [1.0, -0.35], [1.0, 0.15]]
	var polys: Array = []
	for f in fronds:
		var dir: Vector2 = Vector2(float(f[0]), float(f[1])).normalized()
		var tip: Vector2 = top + dir * 30.0 + Vector2(0.0, 10.0 if absf(dir.x) > 0.6 else 0.0)
		var side: Vector2 = Vector2(-dir.y, dir.x) * 5.0
		polys.append(PackedVector2Array([top, top + dir * 12.0 + side, tip, top + dir * 12.0 - side]))
	for pp in polys:
		var closed: PackedVector2Array = (pp as PackedVector2Array).duplicate()
		closed.append(pp[0])
		cv.draw_polyline(closed, PixelCanvas.edge(leaf), 2.0)
	cv.use_pattern(PixelCanvas.material("leaf", leaf))
	for pp in polys:
		cv.draw_colored_polygon(pp, leaf)
	cv.use_pattern(null)
	for pp in polys:
		cv.draw_line(pp[0], pp[2], leaf_d, 1.0)


func _palm_fruit(c: Vector2) -> void:
	var top: Vector2 = c + Vector2(_palm_at(1.0).x, 6.0)
	for k in fruit:
		var fp: Vector2 = top + Vector2(-5.0 + float(k) * 5.0, float(k % 2) * 2.0)
		cv.draw_circle(fp, 3.5, PixelCanvas.edge(COCONUT_C))
		cv.draw_circle(fp, 2.5, COCONUT_C)
