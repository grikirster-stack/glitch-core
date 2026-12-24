extends RefCounted

## Координата двора — клетка копилки. Постройки, вода, запасы и растения
## живут в обычных списках мира, здесь только адреса и решения владельцев.
const FISHER := 1
const TRADER := 2
const FISHER_UID := NetCodec.FAIR_FISHER_UID
const TRADER_UID := NetCodec.FAIR_TRADER_UID
const WIDTH := 12
const ROD := Vector2i(3, 0)
const POND := Vector2i(4, 1)
const SHOP := Vector2i(-1, 0)
const STORE := Vector2i(-3, 0)
const PAD := Vector2i(-6, 0)
const BASKET := Vector2i(2, 0)
const ORCHARD := [4, 7, 10]
## Яблони Снежка: старая, для подкормки пруда, и вторая — её он сажает, когда растёт (grow_pond).
const FISHER_TREES := [-6, -9]
## Сад Ириски, когда она растёт (grow_shop): вишня и цветочный куст на свободных клетках настила
## между почтовой площадкой, сундуком и прилавком — в досягаемости её корзины (BASKET_REACH).
const TRADER_GARDEN := [[-5, "sakura"], [-2, "bush"]]
## Ириска растёт второй раз (grow_bakery): «Заводная пекарня» из тетради на левом краю настила —
## сундук с плодами, пульт заводного котика, печка и ящик заказа над ней; над пультом столбиком
## датчик «ПУСТО», мигалка и огонёк. Котик стоит слева от пульта, носом к сундуку.
const BAKERY := {
	"chest": Vector2i(-10, 0),
	"console": Vector2i(-8, 0),
	"oven": Vector2i(-7, 0),
	"box": Vector2i(-7, -1),
	"sensor": Vector2i(-8, -1),
	"blinker": Vector2i(-8, -2),
	"ember": Vector2i(-8, -3),
}
const BAKERY_SCHEME: String = "Заводная пекарня"   # i18n: таблица
const BAKERY_PIES := 4       ## столько пирогов держит ящик заказа: двум покупателям по два
const BAKERY_FRUIT := 8      ## плодов в сундуке пекарни к началу смены — на четыре пирога
const BAKERY_SPARE := 15     ## столько плодов остаётся лавке и почте: пекарня берёт только лишнее
const BAKERY_BAG := 4        ## мешок припасов: муки, яиц и угля поровну
const BAKERY_BAG_PRICE := 2  ## …и сколько рыбок за него платит Ириска
## Чаша пруда Снежка: стенки в этих столбцах от копилки, дно — в ряду FLOOR; выросший пруд — на ряд ниже.
const BOWL := Vector2i(3, 12)
## Снежок растёт второй раз (NeighborFair._grow_rivals): сундук и почтовая площадка на настиле левее
## копилки, мимо его яблонь (FISHER_TREES): ракета берёт товар из сундука не дальше
## Balance.WORK_CHEST_CELLS.
const FISHER_STORE := Vector2i(-5, 0)
const FISHER_PAD := Vector2i(-11, 0)
## Снежок растёт третий раз (grow_light): на правой стенке пруда вторая удочка, вплотную к ней датчик
## «ПУСТО», через клетку огонёк носиком к датчику — схема «Пруд дышит» точно как в тетради, над водой:
## столбиком её закрывала табличка рыбака. Дощечка за стенкой — под лапы рыбаку: он сидит на полклетки
## правее удочки.
const FISHER_ROD2 := Vector2i(12, 0)
const FISHER_SENSOR := Vector2i(11, 0)
const FISHER_EMBER := Vector2i(9, 0)
const FISHER_STEP := Vector2i(13, 1)
## Как эта схема называется в тетради (SchemeBook.PAGES).
const FISHER_SCHEME: String = "Пруд дышит"   # i18n: таблица
## Замок соседа (build_lock): мигающий красный луч на копилке, «огонёк → мигалка → копилка». Клетки от
## копилки и направление луча: у Снежка — под вывеской, у Ириски — столбиком над копилкой: по
## сторонам у неё прилавок и корзина.
const LOCKS := {
	FISHER: {"ember": Vector2i(-3, 0), "blinker": Vector2i(-2, 0), "dir": 0},
	TRADER: {"ember": Vector2i(0, -2), "blinker": Vector2i(0, -1), "dir": 1},
}
const LOCK_SLOW := 3    ## такт мигалки (Balance.BLINK_TICKS): 2 с горит, 2 с нет
const LOCK_FAST := 2    ## …и 1 с, когда сосед вырос
const LOCK_SCHEME: String = "Копилка под замком"   # i18n: таблица
const BLINK_SCHEME: String = "Мигалка"   # i18n: таблица
const FLOOR := 4
const MARGIN := 22
var lots: Dictionary = {}


static func bot_id(uid: int) -> int:
	if uid == FISHER_UID:
		return FISHER
	return TRADER if uid == TRADER_UID else 0


static func title(id: int) -> String:
	return Tr.s("Снежок") if id == FISHER else Tr.s("Ириска")


func restore(raw: Variant) -> void:
	if not raw is Dictionary or raw.size() != 2:
		return
	for id in [FISHER, TRADER]:
		var at: Variant = raw.get(id)
		if not at is Vector2i or at.x < MARGIN or at.x >= World.W - MARGIN or at.y < 8 or at.y >= World.H - 12:
			return
		var bank = World.machines.get(at)
		if Net.is_authority() and (not bank is FishPail or bot_id(bank.owner_uid) != id):
			return
	if absi(raw[FISHER].x - raw[TRADER].x) < MARGIN * 2:
		return
	lots = raw.duplicate()
	for anchor in lots.values():
		var bank = World.machines.get(anchor)
		if is_instance_valid(bank):
			bank.queue_redraw()


func site_at(cell: Vector2i) -> int:
	for id in lots:
		var d: Vector2i = cell - lots[id]
		if absi(d.x) <= WIDTH and d.y >= -5 and d.y <= 4:
			return id
		# Ряд под чашей Снежка: дно выросшего пруда (grow_pond) — и место для него.
		if id == FISHER and d.x >= BOWL.x and d.x <= BOWL.y and d.y == FLOOR + 1:
			return id
		if id == FISHER and d == FISHER_STEP and World.get_tile_v(cell) == IDs.T.PLANKS:
			return id
		for i in 4:
			if absi(d.x) == WIDTH + 2 + i * 2 and d.y == 3 + i * 2 and World.get_tile_v(cell) == IDs.T.PLANKS:
				return id
	return 0


func orchard_at(tree) -> int:
	if lots.is_empty() or not is_instance_valid(tree):
		return 0
	var c: Vector2i = World.world_to_cell(tree.global_position)
	for id in lots:
		var d: Vector2i = c - lots[id]
		if d.y == 1 and ((id == FISHER and d.x in FISHER_TREES) or (id == TRADER and (d.x in ORCHARD or _garden_x(d.x)))):
			return id
	return 0


static func _garden_x(dx: int) -> bool:
	for row in TRADER_GARDEN:
		if int(row[0]) == dx:
			return true
	return false


## Не сносим поверхность, деревья или постройки даже в старом мире. Оставляем
## проход под настилом и ступеньки по обоим краям. На склоне ищем дальше.
func _find(side: int, other: Vector2i) -> Vector2i:
	if World.surface.size() != World.W:
		return Vector2i.ZERO
	var home: int = World.beacon_cell.x
	for direction in [side, -side]:
		for distance in range(54, World.W, 3):
			var x: int = home + int(direction) * distance
			if x < MARGIN or x >= World.W - MARGIN:
				break
			if other != Vector2i.ZERO and absi(x - other.x) < MARGIN * 2:
				continue
			var ground: int = World.H
			for dx in range(-MARGIN, MARGIN + 1):
				ground = mini(ground, World.surface[x + dx])
			for lift in [8, 11, 14]:
				var at := Vector2i(x, ground - int(lift))
				if at.y >= 8 and _clear(at):
					return at
	return Vector2i.ZERO


static func _clear(at: Vector2i) -> bool:
	var area := Rect2i(at - Vector2i(MARGIN, 7), Vector2i(2 * MARGIN + 1, 13))
	for h in Game.players:
		if is_instance_valid(h) and area.has_point(World.world_to_cell(h.global_position)):
			return false
	for tree in World.plants:
		if is_instance_valid(tree) and tree.alive:
			var c: Vector2i = World.world_to_cell(tree.global_position)
			if area.grow(2).has_point(c):
				return false
	for x in range(area.position.x, area.end.x):
		for y in range(area.position.y, area.end.y):
			var cell := Vector2i(x, y)
			if World.get_tile_v(cell) != IDs.T.AIR or World.machines.has(cell) or World.is_protected(cell):
				return false
	for side in [-1, 1]:
		var reachable: bool = false
		for i in 4:
			var ledge: Vector2i = at + Vector2i(side * (WIDTH + 2 + i * 2), 3 + i * 2)
			if World.machines.has(ledge):
				return false
			if World.get_tile_v(ledge) != IDs.T.AIR:
				break
			var rise: int = World.surface[ledge.x] - ledge.y
			if rise >= 1 and rise <= 3:
				reachable = true
		if reachable:
			return true
	return false


func establish() -> bool:
	if not lots.is_empty():
		return true
	if not Net.is_authority():
		return false
	var lake := _find(-1, Vector2i.ZERO)
	var market := _find(1, lake)
	if lake == Vector2i.ZERO or market == Vector2i.ZERO:
		return false
	lots = {FISHER: lake, TRADER: market}
	_deck(lake)
	_deck(market)
	# Замкнутая чаша 8 × 3 даёт те же двенадцать мест, что пруд игрока.
	for dx in range(3, 13):
		for dy in range(1, 5):
			var c := lake + Vector2i(dx, dy)
			if dx == 3 or dx == 12 or dy == 4:
				World.set_tile(c.x, c.y, IDs.T.PLANKS)
			else:
				if dy == 1:
					World.set_tile(c.x, c.y, IDs.T.AIR)
				World.set_fluid(c, World.FLUID_MAX)
	var water: Dictionary = Fishery.body_at(lake + POND)
	Fishery.add(water, 8)
	Fishery.claim(water, FISHER_UID)
	_plant(lake, FISHER_TREES[0], FISHER)
	var fisher: FishPail = _machine("Pail", lake, FISHER_UID)
	fisher.put(8)
	var rod: WorkRod = _machine("Rod", lake + ROD, FISHER_UID)
	_hire(rod, 0)
	var merchant: FishPail = _machine("Pail", market, TRADER_UID)
	merchant.put(12)
	for dx in ORCHARD:
		_plant(market, dx, TRADER)
	var box: Chest = _machine("Chest", market + STORE, TRADER_UID)
	# Деревья и заказы уже учитывают край. В том же товаре выдаём стартовый запас.
	Workplace.stow(box, Biomes.local_item(World.biome, IDs.I.APPLE), 30)
	Workplace.stow(box, IDs.I.COAL, 4)
	_machine("Mail", market + PAD, TRADER_UID)
	# Первую посылку Ириска отправила накануне: ракета уже в пути и вернётся с оплатой на первом
	# рассвете ярмарки. Раньше площадка в первый день только заводила заказы, ракета улетала на
	# следующем рассвете, и первые смены у Ириски выходило 0 очков — прилавок давал две рыбки при
	# двух зарплатах; в таблице она выглядела сломанной, а вызвать её было лёгкой победой (зонд
	# ярмарки, #1516). Посылка — из её стартового запаса, по заказу края, который его просил.
	Mail.set_out(TRADER_UID, Game.day_number, box)
	var stall: Stall = _machine("Stall", market + SHOP, TRADER_UID)
	stall.seller.follow_stall()
	_hire(stall.seller, 1)
	var basket: WorkBasket = _machine("Basket", market + BASKET, TRADER_UID)
	_hire(basket, 2)
	Workers.forget_places()
	if Net.is_host():
		Game._send_flora()
		Net.send(NetCodec.Msg.FAIR, NetCodec.encode_fair({"sites": lots}))
	return true


static func _machine(kind: String, cell: Vector2i, uid: int):
	if not MachineBase.place_machine(kind, cell):
		return null
	var m = World.machines[cell]
	m.permanent = true
	m.placed_by = uid
	# У датчика и огонька хозяин — тот, кто поставил (placed_by): по нему датчик засчитывает автоматику.
	if "owner_uid" in m:
		m.owner_uid = uid
	if "owner_nick" in m:
		m.owner_nick = title(bot_id(uid))
	return m


static func _hire(place: Workplace, index: int) -> void:
	place.worker = index + 1
	place.paid_day = Game.day_number - 1
	place._settle()


static func _deck(at: Vector2i) -> void:
	for dx in range(-WIDTH, WIDTH + 1):
		World.set_tile(at.x + dx, at.y + 1, IDs.T.PLANKS)
	for side in [-1, 1]:
		for i in 4:
			var c := at + Vector2i(side * (WIDTH + 2 + i * 2), 3 + i * 2)
			if World.get_tile_v(c) != IDs.T.AIR or World.machines.has(c) or c.y >= World.surface[c.x]:
				break
			World.set_tile(c.x, c.y, IDs.T.PLANKS)


static func _plant(at: Vector2i, dx: int, id: int, kind: String = "apple") -> void:
	World.set_tile(at.x + dx, at.y + 1, IDs.T.GRASS)
	var plant: Plant = World.add_planted(kind, at.x + dx, at.y + 1, Plant.BORN_GROWN, 0, title(id))
	Game._flora_added()
	Game.flora[Game.flora.size() - 1] = int(Plant.info(plant.kind)["max"])


## Снежок вырос: дно его пруда опустилось на ряд (grow_pond). Видно и клиенту — по клеткам мира.
func pond_deep() -> bool:
	if not lots.has(FISHER):
		return false
	return World.get_tile_v(lots[FISHER] + Vector2i(POND.x, FLOOR)) != IDs.T.PLANKS


## Снежок растёт (NeighborFair._grow_rivals): дно пруда опускается на ряд — двенадцать мест
## становятся шестнадцатью, — и рядом с копилкой встаёт вторая яблоня для подкормки. Те же
## постройки, что у игрока, без прибавок к улову. Чужого не трогаем: если под чашей или на месте
## яблони что-то есть, ничего не строим — попробуем на следующем рассвете. true — построил.
func grow_pond() -> bool:
	if not Net.is_authority() or not lots.has(FISHER) or pond_deep():
		return false
	var lake: Vector2i = lots[FISHER]
	for dx in range(BOWL.x, BOWL.y + 1):
		var below := lake + Vector2i(dx, FLOOR + 1)
		if World.get_tile_v(below) != IDs.T.AIR or World.machines.has(below) or World.fluid_level(below) > 0:
			return false
	var spot := lake + Vector2i(FISHER_TREES[1], 1)
	if World.get_tile_v(spot) != IDs.T.PLANKS or World.machines.has(spot):
		return false
	for dy in range(1, 4):
		var above := spot - Vector2i(0, dy)
		if World.get_tile_v(above) != IDs.T.AIR or World.machines.has(above):
			return false
	for tree in World.plants:
		if is_instance_valid(tree) and tree.alive and absi(World.world_to_cell(tree.global_position).x - spot.x) <= 1 \
				and absi(World.world_to_cell(tree.global_position).y - spot.y) <= 2:
			return false
	for dx in range(BOWL.x, BOWL.y + 1):
		World.set_tile(lake.x + dx, lake.y + FLOOR + 1, IDs.T.PLANKS)
		if dx != BOWL.x and dx != BOWL.y:
			var c := lake + Vector2i(dx, FLOOR)
			World.set_tile(c.x, c.y, IDs.T.AIR)
			World.set_fluid(c, World.FLUID_MAX)
	_plant(lake, FISHER_TREES[1], FISHER)
	if Net.is_host():
		Game._send_flora()
	return true


## Сколько раз Снежок вырос (NeighborFair._grow_rivals): 0 — как в начале, 1 — пруд больше (grow_pond),
## 2 — ещё и почта (grow_mail), 3 — вторая удочка под световой схемой (grow_light). Видно и клиенту —
## по клеткам и постройкам мира.
func fisher_level() -> int:
	if not pond_deep():
		return 0
	if not World.machines.get(lots[FISHER] + FISHER_PAD) is MailPad:
		return 1
	return 3 if World.machines.get(lots[FISHER] + FISHER_ROD2) is WorkRod else 2


## Снежок растёт второй раз: у края настила встают сундук и почтовая площадка. Урожай яблонь он носит
## в сундук сам на рассвете (upkeep), уголь покупает из своей копилки, как Ириска, — ракета возит урожай
## по заказам края. Работника не нанимает: прилавок с продавцом и сборщиком прибавлял ему 1,8 очка за
## смену из 19,5 — две новые зарплаты съедали выручку; прилавок рядом с почтой забирал у ракеты урожай,
## и она не летала вовсе. Почта с урожаем, который он носит сам, — 19,5 → 22,5 (neighbor_economy,
## #1516). Место занято — ничего не ставим и пробуем на следующем рассвете. true — поставил.
func grow_mail() -> bool:
	if not Net.is_authority() or fisher_level() != 1:
		return false
	var lake: Vector2i = lots[FISHER]
	for d in [FISHER_STORE, FISHER_PAD]:
		var c: Vector2i = lake + d
		if World.get_tile_v(c) != IDs.T.AIR or World.machines.has(c):
			return false
	var box: Chest = _machine("Chest", lake + FISHER_STORE, FISHER_UID)
	var pad = _machine("Mail", lake + FISHER_PAD, FISHER_UID)
	if box == null or pad == null:
		return false
	Workplace.stow(box, IDs.I.COAL, 4)
	_harvest_fisher(box)
	Workers.forget_places()
	return true


## Снежок растёт третий раз: нанимает второго рыбака и ставит у его удочки схему «Пруд дышит» из
## тетради игрока (ADR-036). Два рыбака без схемы выбирают пруд почти до дна; со схемой вторая удочка
## отдыхает, пока рыбы меньше половины. Правила те же, что у игрока: рыбка за смену, три очка за
## автоматику при двух приказах датчика, уголь огоньку — из копилки (upkeep). Схему можно подсмотреть
## (scheme_at) и собрать у себя. Место занято — ничего не ставим и пробуем на следующем рассвете.
## true — построил.
func grow_light() -> bool:
	if not Net.is_authority() or fisher_level() != 2:
		return false
	var lake: Vector2i = lots[FISHER]
	for d in [FISHER_ROD2, FISHER_SENSOR, FISHER_SENSOR + Vector2i(-1, 0), FISHER_EMBER, FISHER_STEP]:
		var c: Vector2i = lake + d
		if World.get_tile_v(c) != IDs.T.AIR or World.machines.has(c) or World.fluid_level(c) > 0:
			return false
	var step: Vector2i = lake + FISHER_STEP
	World.set_tile(step.x, step.y, IDs.T.PLANKS)
	var ember: Ember = _machine("Ember", lake + FISHER_EMBER, FISHER_UID)
	var sensor: BeamSensor = _machine("Sensor", lake + FISHER_SENSOR, FISHER_UID)
	var rod: WorkRod = _machine("Rod", lake + FISHER_ROD2, FISHER_UID)
	if ember == null or sensor == null or rod == null:
		return false
	ember.dir = 0
	ember.add_coal(4)
	sensor.dir = BeamSensor.MODE_LOW
	for m in [ember, sensor]:
		m.queue_redraw()
	_hire(rod, 3)
	Workers.forget_places()
	if World.beams != null:
		World.beams.mark_dirty()
	return true


## Замок стоит у копилки этого соседа. Видно и клиенту — по постройкам мира.
func has_lock(id: int) -> bool:
	return lots.has(id) and World.machines.get(lots[id] + LOCKS[id]["blinker"]) is BeamBlinker \
			and World.machines.get(lots[id] + LOCKS[id]["ember"]) is Ember


## Вражда началась (NeighborFair.dawn): сосед запирает копилку мигающим красным лучом — теми же
## огоньком и мигалкой, что у игрока. Днём он никому не мешает, а ночью это игра для вылазки
## (FairHeist). Замок остаётся и после мира. Место занято — ничего не ставим и пробуем на следующем
## рассвете. Сосед вырос — мигает вдвое быстрее.
func build_lock(id: int) -> void:
	if not Net.is_authority() or not lots.has(id):
		return
	var at: Vector2i = lots[id]
	var plan: Dictionary = LOCKS[id]
	if not has_lock(id):
		var way: Vector2i = Vector2i(signi(plan["blinker"].x), signi(plan["blinker"].y))
		var c: Vector2i = at + plan["ember"]
		while c != at:
			if World.get_tile_v(c) != IDs.T.AIR or World.machines.has(c) or World.fluid_level(c) > 0:
				return
			c -= way
		var uid: int = FISHER_UID if id == FISHER else TRADER_UID
		var ember: Ember = _machine("Ember", at + plan["ember"], uid)
		var made: BeamBlinker = _machine("Blinker", at + plan["blinker"], uid)
		if ember == null or made == null:
			return
		ember.dir = plan["dir"]
		ember.add_coal(4)
		ember.queue_redraw()
	var blinker: BeamBlinker = World.machines[at + plan["blinker"]]
	blinker.dir = LOCK_FAST if (fisher_level() >= 2 if id == FISHER else shop_grown()) else LOCK_SLOW
	blinker.queue_redraw()
	if World.beams != null:
		World.beams.mark_dirty()


## Страница тетради со схемой, которая работает в этой клетке двора соседа: огонёк и датчик у второй
## удочки Снежка, пекарня Ириски, огонёк и мигалка замка (build_lock); -1 — схемы тут нет. Игрок подсматривает её по
## E (Player.ET_SCHEME) — и клиент.
func scheme_at(cell: Vector2i) -> int:
	if lots.is_empty():
		return -1
	for id in LOCKS:
		if lots.has(id) and has_lock(id):
			if cell == lots[id] + LOCKS[id]["ember"]:
				return _page(LOCK_SCHEME)
			if cell == lots[id] + LOCKS[id]["blinker"]:
				return _page(BLINK_SCHEME)
	if shop_level() >= 2:
		var spot: Vector2i = cell - lots[TRADER]
		if spot != BAKERY["chest"] and BAKERY.values().has(spot):
			return _page(BAKERY_SCHEME)
	if not lots.has(FISHER):
		return -1
	var d: Vector2i = cell - lots[FISHER]
	if (d != FISHER_SENSOR and d != FISHER_EMBER) or fisher_level() < 3:
		return -1
	return _page(FISHER_SCHEME)


static func _page(scheme: String) -> int:
	for i in SchemeBook.PAGES.size():
		if String(SchemeBook.PAGES[i]["title"]) == scheme:
			return i
	return -1


## Снежок с почтой сам снимает урожай своих яблонь и несёт в сундук у почты — то, что не ушло на корм
## пруду. Дерево отдаёт по два плода за раз (Game.plant_take); места в сундуке нет — остаток висит.
func _harvest_fisher(box: Chest) -> void:
	var changed: bool = false
	for i in World.plants.size():
		if orchard_at(World.plants[i]) != FISHER:
			continue
		for _guard in 16:
			var got: Array = Game.plant_take(i)
			if int(got[1]) <= 0:
				break
			changed = true
			var left: int = Workplace.stow(box, int(got[0]), int(got[1]))
			if left > 0:
				Game.flora[i] = int(Game.flora[i]) + left
				Game._flora_dirty = true
				break
	if changed:
		InvOps.chest_changed(box)


## Ириска выросла: на месте вишни её сада растёт дерево (grow_shop). Видно и клиенту — по растениям мира.
func shop_grown() -> bool:
	if not lots.has(TRADER):
		return false
	var spot: Vector2i = lots[TRADER] + Vector2i(int(TRADER_GARDEN[0][0]), 1)
	for tree in World.plants:
		if is_instance_valid(tree) and tree.alive and World.world_to_cell(tree.global_position) == spot:
			return true
	return false


## Ириска растёт (NeighborFair._grow_rivals): у корзины она сажает вишню и цветочный куст, и сборщик
## носит в её сундук не только яблоки. В прогоне ярмарки половина её покупателей просила то, чего в
## лавке не было: лавка торговала одними яблоками, и Ириска приносила около 11 очков за смену. Те же
## растения, что сажает игрок, те же цены и зарплаты; где сакуры не растут, на её месте встаёт
## местное дерево (World._add_plant). Чужого не трогаем: место занято — ничего не сажаем и пробуем
## на следующем рассвете. true — посадила.
func grow_shop() -> bool:
	if not Net.is_authority() or not lots.has(TRADER) or shop_grown():
		return false
	var market: Vector2i = lots[TRADER]
	for row in TRADER_GARDEN:
		var spot := market + Vector2i(int(row[0]), 1)
		if World.get_tile_v(spot) != IDs.T.PLANKS or World.machines.has(spot):
			return false
		for dy in range(1, 4):
			var above := spot - Vector2i(0, dy)
			if World.get_tile_v(above) != IDs.T.AIR or World.machines.has(above):
				return false
		for tree in World.plants:
			if is_instance_valid(tree) and tree.alive and absi(World.world_to_cell(tree.global_position).x - spot.x) <= 2 \
					and absi(World.world_to_cell(tree.global_position).y - spot.y) <= 2:
				return false
	for row in TRADER_GARDEN:
		_plant(market, int(row[0]), TRADER, String(row[1]))
	if Net.is_host():
		Game._send_flora()
	return true


## Сколько раз Ириска выросла (NeighborFair._grow_rivals): 0 — как в начале, 1 — сад (grow_shop),
## 2 — заводная пекарня (grow_bakery). Видно и клиенту — по растениям и постройкам мира.
func shop_level() -> int:
	if not lots.has(TRADER):
		return 0
	if World.machines.get(lots[TRADER] + BAKERY["console"]) is ClockworkConsole:
		return 2
	return 1 if shop_grown() else 0


## Ириска растёт второй раз: собирает «Заводную пекарню» из тетради игрока. В прогоне ярмарки у неё
## копилось по сорок–семьдесят лишних плодов, а покупатели с третьей звезды просят пироги. Пирогов в
## ящике мало — датчик «ПУСТО» пускает луч, заводной котик несёт плоды из сундука в печку, пироги
## ложатся в ящик, и продавец берёт их оттуда. Работника не нанимает: заводной котик рыбку за смену
## не просит. Правила те же, что у игрока: три очка за автоматику, мука, яйца и уголь — за рыбок из
## копилки (upkeep). Схему можно подсмотреть (scheme_at) и собрать у себя. Место занято — ничего не
## ставим и пробуем на следующем рассвете. true — построила.
func grow_bakery() -> bool:
	if not Net.is_authority() or shop_level() != 1:
		return false
	var market: Vector2i = lots[TRADER]
	# Клетка котика тоже должна быть свободна: в заложенной ему не встать.
	for d in BAKERY.values() + [BAKERY["console"] + Vector2i(-1, 0)]:
		var c: Vector2i = market + d
		if World.get_tile_v(c) != IDs.T.AIR or World.machines.has(c) or World.fluid_level(c) > 0:
			return false
	var chest: Chest = _machine("Chest", market + BAKERY["chest"], TRADER_UID)
	var console: ClockworkConsole = _machine("Clockwork", market + BAKERY["console"], TRADER_UID)
	var oven: Oven = _machine("Oven", market + BAKERY["oven"], TRADER_UID)
	var box: OrderBox = _machine("OrderBox", market + BAKERY["box"], TRADER_UID)
	var sensor: BeamSensor = _machine("Sensor", market + BAKERY["sensor"], TRADER_UID)
	var blinker: BeamBlinker = _machine("Blinker", market + BAKERY["blinker"], TRADER_UID)
	var ember: Ember = _machine("Ember", market + BAKERY["ember"], TRADER_UID)
	if chest == null or console == null or oven == null or box == null or sensor == null or blinker == null or ember == null:
		return false
	oven.bake = _pie()
	console.dir = 1
	console.set_starter(0)
	console.set_want(_pie_fruit())
	box.want_id[0] = Oven.item_of(oven.bake)
	box.want_n[0] = BAKERY_PIES
	sensor.dir = BeamSensor.MODE_LOW
	blinker.dir = LOCK_FAST
	ember.dir = 1
	ember.set_color(Beams.G)
	ember.add_coal(4)
	_bag(oven)
	_feed_bakery()
	for m in [console, oven, box, sensor, blinker, ember]:
		m.queue_redraw()
	Workers.forget_places()
	if World.beams != null:
		World.beams.mark_dirty()
	return true


## Какой пирог печёт Ириска: яблочный, а где яблонь нет — пирог с местным плодом.
static func _pie() -> int:
	return Oven.APPLE_PIE if Biomes.local_item(World.biome, IDs.I.APPLE) == IDs.I.APPLE else Oven.PIE


## Плод для этого пирога (тот же, что растёт у неё в саду).
static func _pie_fruit() -> int:
	return IDs.I.APPLE if _pie() == Oven.APPLE_PIE else int(Oven.fruits()[0])


## Мешок припасов — в печку: мука, яйца и уголь на четыре пирога.
static func _bag(oven: Oven) -> void:
	for id in [IDs.I.FLOUR, IDs.I.EGG, IDs.I.COAL]:
		oven.receive_item(id, BAKERY_BAG)


## Лишние плоды из сундука лавки Ириска сама переносит в сундук пекарни, а пироги, которым не
## хватило места в ящике, — в ящик.
func _feed_bakery() -> void:
	var store: Chest = World.machines.get(lots[TRADER] + STORE)
	var chest: Chest = World.machines.get(lots[TRADER] + BAKERY["chest"]) as Chest
	var box: OrderBox = World.machines.get(lots[TRADER] + BAKERY["box"]) as OrderBox
	if store == null or chest == null or box == null:
		return
	var pie: int = Oven.item_of(_pie())
	var pies: int = mini(Stall.chest_count(chest, pie), box.room(pie))
	if pies > 0:
		Stall.chest_take(chest, pie, pies)
		Workplace.stow(box, pie, pies)
	var fruit: int = _pie_fruit()
	var n: int = mini(BAKERY_FRUIT - Stall.chest_count(chest, fruit), Stall.chest_count(store, fruit) - BAKERY_SPARE)
	if n > 0:
		Stall.chest_take(store, fruit, n)
		Workplace.stow(chest, fruit, n)
	for m in [store, chest, box]:
		InvOps.chest_changed(m)


## Рассвет в пекарне: плоды и пироги — по местам, мука, яйца и уголь — за рыбок из копилки Ириски.
func _upkeep_bakery(bank: FishPail) -> void:
	_feed_bakery()
	var oven: Oven = World.machines.get(lots[TRADER] + BAKERY["oven"]) as Oven
	if oven != null and bank.fish >= BAKERY_BAG_PRICE + 4 and int(oven.stock.get(IDs.I.FLOUR, 0)) <= 1:
		_bag(oven)
		bank.take(BAKERY_BAG_PRICE)
	var ember: Ember = World.machines.get(lots[TRADER] + BAKERY["ember"]) as Ember
	if ember != null and ember.coal <= 0 and bank.fish > 3:
		ember.add_coal(4)
		bank.take(1)


## Соседи забирают излишки, оставляя оборотный запас на зарплаты. Для подкормки
## нужен настоящий плод, для отправки — запас товара и купленный за выручку уголь.
func upkeep() -> void:
	if lots.is_empty():
		return
	for c in lots.values():
		var bank: FishPail = World.machines.get(c)
		if bank != null and bank.fish > 14:
			bank.take(bank.fish - 14)
	var lake: Vector2i = lots[FISHER]
	var water: Dictionary = Fishery.body_at(lake + POND)
	# Подкармливает, когда рыбы меньше трёх четвертей пруда: девять из двенадцати, двенадцать из
	# шестнадцати у выросшего.
	var store: Chest = World.machines.get(lake + FISHER_STORE) if fisher_level() >= 2 else null
	if not water.is_empty() and Fishery.count(water) < int(water["cap"]) * 3 / 4 and float(water["fed"]) <= 0.0:
		for i in World.plants.size():
			if orchard_at(World.plants[i]) == FISHER and int(Game.plant_take(i)[1]) > 0:
				water["fed"] = Balance.POND_FEED_TIME
				break
		# С почтой урожай уже в сундуке (_harvest_fisher): на деревьях пусто — корм берёт оттуда.
		if float(water["fed"]) <= 0.0 and store != null:
			var fruit: int = Biomes.local_item(World.biome, IDs.I.APPLE)
			if Stall.chest_count(store, fruit) > 0:
				Stall.chest_take(store, fruit, 1)
				water["fed"] = Balance.POND_FEED_TIME
	# Снежок с почтой (второй шаг роста): урожай — в сундук у почты, уголь на старт — из своей копилки.
	if store != null:
		_harvest_fisher(store)
		var fisher_bank: FishPail = World.machines.get(lake)
		if fisher_bank != null and fisher_bank.fish > 3 and Stall.chest_count(store, IDs.I.COAL) < Balance.MAIL_FUEL:
			if Workplace.stow(store, IDs.I.COAL, 4) == 0:
				fisher_bank.take(1)
		# Схема у второй удочки: ночью и в пасмурном краю огонёк горит от угля — тоже из копилки.
		var ember: Ember = World.machines.get(lake + FISHER_EMBER) as Ember
		if ember != null and ember.coal <= 0 and fisher_bank != null and fisher_bank.fish > 3:
			ember.add_coal(4)
			fisher_bank.take(1)
	# Огонёк замка (build_lock) ночью горит от угля — его сосед тоже покупает сам.
	for id in LOCKS:
		var till: FishPail = World.machines.get(lots[id])
		var lamp: Ember = World.machines.get(lots[id] + LOCKS[id]["ember"]) as Ember
		if till != null and till.fish > 3 and lamp != null and lamp.coal <= 0:
			lamp.add_coal(4)
			till.take(1)
	var market: Vector2i = lots[TRADER]
	var box: Chest = World.machines.get(market + STORE)
	var bank: FishPail = World.machines.get(market)
	if box != null and bank != null and bank.fish > 3 and Stall.chest_count(box, IDs.I.COAL) < Balance.MAIL_FUEL:
		if Workplace.stow(box, IDs.I.COAL, 4) == 0:
			bank.take(1)
	if bank != null and shop_level() >= 2:
		_upkeep_bakery(bank)


## Ириска смотрит на заработанное в рейсе и место в кассе, не считая доплаты за обмен.
func expects_mail(minimum: int) -> bool:
	if not lots.has(TRADER):
		return false
	var order: Dictionary = Mail.state(TRADER_UID)
	return Mail.expected_route_payment(order, TRADER_UID) >= minimum


## Вывеска двора бота стоит у этой копилки (draw_sign): флажки побед бот носит на ней.
func has_sign(cell: Vector2i) -> bool:
	return lots.values().has(cell)


## Вывеска привязана к копилке и следует за обычной видимостью постройки. На верхней рейке —
## флажки побед бота во враждах с игроками (ADR-034, «Флажки в мире»).
func draw_sign(bank: FishPail) -> void:
	var id: int = lots.find_key(bank.cell) if lots.values().has(bank.cell) else 0
	if id == 0:
		return
	var tint := Color("#6cd6dd") if id == FISHER else Color("#ffb967")
	var x: float = -36.0 if id == FISHER else 36.0
	for dx in [-31, 31]:
		bank.draw_rect(Rect2(x + dx, -68, 3, 76), Color("#754733"))
		bank.draw_rect(Rect2(x + dx, -68, 1, 76), Color("#d2995d"))
	bank.draw_rect(Rect2(x - 40, -80, 80, 22), Color("#392538"))
	bank.draw_rect(Rect2(x - 39, -79, 78, 20), tint, false, 1.0)
	bank.draw_rect(Rect2(x - 43, -83, 86, 4), Color("#a16343"))
	for i in 7:
		var p := Vector2(x - 35 + 11 * i, -58)
		bank.draw_colored_polygon(PackedVector2Array([p, p + Vector2(8, 0), p + Vector2(4, 7)]),
				tint if i % 2 == 0 else Color("#fff1c8"))
	bank.draw_string(ThemeDB.fallback_font, Vector2(x - 37, -65), title(id),
			HORIZONTAL_ALIGNMENT_CENTER, 74, 12, Color("#fff4d5"))
	if bank.wins > 0:
		FishPail.draw_wins(bank, Vector2(x, -83), bank.wins, 5, 2.0, 12, true)
