class_name CallDeeds
extends RefCounted
## Дела, которые кончатся без игрока (ADR-018 § 2.6, этап В9в, #915): о чём может позвать зов
## закрытой игры (CallPlan). Мир без игрока идёт на бумаге (Away) не дольше AWAY_MAX_DAYS смен
## (HORIZON): чего не случилось за это время, до входа игрока не случится — дальше не смотрим.
##
## Черви — репетицией: тот же счёт рейсов, что пойдёт на бумаге (AwayFarm.pets_pass), только
## заранее, на их же норах, кормушках и ящиках; потом всё возвращается как было. Дело — червь,
## который сходил в рейсы и встал: голодным («treats») или с полным ящиком («full»). Набрал,
## сколько просили (WormBurrow.Why.ENOUGH), — не зов: он отдыхает, как ему велели, и карточка
## «С возвращением!» о нём тоже молчит. Червя, у чьей кормушки или ящика работает котик
## (тележка, мастер, корзина), не прикидываем вовсе: на бумаге они ходят вместе, а репетиция
## знает только червей, — и позвала бы не о том. Ящик вплотную к горелке она сама разгружает
## на бумаге (Burner.paper_ignite): о полном таком ящике не зовём, о голодном черве — зовём.
##
## Росток света — по топливу: раскроется, если каждой его горелке хватит топлива (в топке и в
## сундуках вплотную, Burner.paper_ignite) на всё время роста. Чего не хватит — не обещаем.
##
## Зовём только о делах своего героя: в сетевом мире хоста черви и ростки гостей — их дела.

## Дальше стольких секунд вперёд не смотрим: столько мир отдыхает на бумаге, не больше.
const HORIZON: float = Balance.AWAY_MAX_DAYS * Balance.DAY_LENGTH
## Шаг репетиции червей, с: с такой точностью известно, когда червь встал (зовём всё равно
## назавтра, CallPlan).
const STEP: float = 30.0


## Дела мира на миг now (секунды Unix): [{key, kind, who, n, at}] по порядку времени.
static func of_world(now: int) -> Array:
	var out: Array = worms(now)
	for b in AwayLight.buds_of_world():
		var d: Dictionary = bud(b, now)
		if not d.is_empty():
			out.append(d)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["at"]) < int(b["at"]))
	return out


## Свой ли герою этого экрана хозяин uid: одиночная игра — 0, в сети — uid профиля.
static func mine(uid: int) -> bool:
	return uid == 0 or uid == WormPets.uid_of(Game.local_player)


# ------------------------------------------------------------------ ЧЕРВИ

## Черви мира: кто из своих сходит в рейсы и встанет, пока игрока нет. Репетиция идёт на живых
## норах, кормушках и ящиках и возвращает их как было — и то, что упало у норы, убирает.
static func worms(now: int) -> Array:
	var pets: Array = AwayFarm.pets_of_world()
	if pets.is_empty():
		return []
	var crewed: Dictionary = crew_touched()
	var keep: Dictionary = {}
	var skip: Dictionary = {}
	for b in pets:
		var home: WormBurrow = b
		keep[home] = home.paper_take()
		var feeder: WormFeeder = home.linked_feeder()
		var box: RequestBox = home.linked_box()
		var supply: Chest = feeder.supply_chest() if feeder != null else null
		if crewed.has(feeder) or crewed.has(box) or crewed.has(supply):
			skip[home] = true
		elif box != null and burns_from(box):
			skip[home] = "full"
		if feeder != null and not keep.has(feeder):
			keep[feeder] = feeder.stock.duplicate()
		for c in [supply, box]:
			if c != null and not keep.has(c):
				keep[c] = slots_of(c)
	var scene: Node = World.get_tree().current_scene
	var kids: int = scene.get_child_count() if scene != null else 0
	var was_paper: bool = Game.on_paper
	Game.on_paper = true
	WormBurrow.paper_links.clear()
	var farm: AwayFarm = AwayFarm.new()
	farm.begin_pets(pets)
	var trips0: PackedInt32Array = PackedInt32Array()
	for b in pets:
		trips0.append((b as WormBurrow).trips)
	# Когда червь встал так, как стоит теперь (−1 — идёт): встал и снова пошёл — счёт заново.
	var since: PackedFloat32Array = PackedFloat32Array()
	since.resize(pets.size())
	since.fill(-1.0)
	var t: float = 0.0
	while t < HORIZON - 0.001:
		var dt: float = minf(STEP, HORIZON - t)
		farm.pets_pass(dt)
		t += dt
		var going: bool = false
		for j in pets.size():
			var home: WormBurrow = pets[j]
			if home.state == WormBurrow.St.SLEEP or home.state == WormBurrow.St.WAIT:
				if since[j] < 0.0:
					since[j] = t
			else:
				since[j] = -1.0
				going = true
		if not going:
			break   # встали все: рейсов больше нет — и ничего, что сдвинуло бы стоящих
	var out: Array = []
	for j in pets.size():
		var home: WormBurrow = pets[j]
		var made: int = home.trips - trips0[j]
		var kind: String = ""
		if home.why == WormBurrow.Why.HUNGRY:
			kind = "treats"
		elif home.why == WormBurrow.Why.BOX_FULL:
			kind = "full"
		if since[j] < 0.0 or made <= 0 or kind == "" or not mine(home.owner_uid):
			continue
		if skip.has(home) and (skip[home] is bool or String(skip[home]) == kind):
			continue
		out.append({"key": "%s:%d:%d:%d" % [kind, home.cell.x, home.cell.y, home.trips], "kind": kind,
				"who": home.worm_name(), "n": made, "at": now + ceili(since[j])})
	Game.on_paper = was_paper
	WormBurrow.paper_links.clear()
	for node in keep:
		if node is WormBurrow:
			(node as WormBurrow).paper_put(keep[node])
		elif node is WormFeeder:
			(node as WormFeeder).stock = keep[node]
			(node as WormFeeder).queue_redraw()
		elif node is Chest:
			slots_put(node as Chest, keep[node])
	# Груз, что не влез в ящик, червь кладёт у норы: на репетиции — понарошку.
	if scene != null:
		for k in range(scene.get_child_count() - 1, kids - 1, -1):
			var e: Node = scene.get_child(k)
			if e is ItemEntity:
				scene.remove_child(e)
				e.free()
	return out


## Кормушки, ящики и сундуки, у которых на бумаге работает котик: из сундуков рядом с местом
## берут и в них кладут (Workplace.chests), тележка возит из сундука за спиной в постройку
## впереди. {узел: true}.
static func crew_touched() -> Dictionary:
	var out: Dictionary = {}
	for m in AwayFarm.crew_of_world():
		var w: Workplace = m
		for c in w.chests(true):
			out[c] = true
		if w is WorkCart:
			var cart: WorkCart = w
			var from: Chest = cart.source()
			if from != null:
				out[from] = true
			for k in range(1, Balance.CART_REACH + 1):
				var n = World.machines.get(cart.cell + cart._ahead() * k)
				if n != null and is_instance_valid(n) and WorkCart.takes_cargo(n):
					out[n] = true
	return out


## Стоит ли вплотную к сундуку горелка: топливо из него она берёт сама, и без хозяина тоже.
static func burns_from(chest: Chest) -> bool:
	for d in Burner.NEIGHBORS:
		var n = World.machines.get(chest.cell + d)
		if n is Burner and is_instance_valid(n):
			return true
	return false


## Ячейки сундука как есть — те же стопки и что в них, и куда смотрит этикетка (ящик червя).
static func slots_of(chest: Chest) -> Array:
	var cells: Array = []
	for s in chest.slots:
		cells.append([s, s.id, s.count, s.dna, s.garden_crop])
	return [chest.dir, cells]


static func slots_put(chest: Chest, a: Array) -> void:
	chest.dir = int(a[0])
	var cells: Array = a[1]
	for i in cells.size():
		var s: ItemStack = cells[i][0]
		s.id = int(cells[i][1])
		s.count = int(cells[i][2])
		s.dna = int(cells[i][3])
		s.garden_crop = int(cells[i][4])
		chest.slots[i] = s
	chest.queue_redraw()


# ------------------------------------------------------------------ РОСТКИ СВЕТА

## Росток света bud: когда он раскроется. {} — темно, луч от того, что без хозяина не светит,
## топлива горелкам не хватит, расти дольше, чем мир отдыхает, или росток чужой.
static func bud(b: LightBud, now: int) -> Dictionary:
	if not mine(b.owner_uid):
		return {}
	var from: Array = AwayLight.feeders(b)
	if from.is_empty():
		return {}
	var need: float = b.seconds_left()
	if need <= 0.0 or need > HORIZON:
		return {}
	for m in from:
		if fuel_seconds(m as Burner) < need:
			return {}
	return {"key": "bloom:%d:%d:%d" % [b.cell.x, b.cell.y, b.harvests], "kind": "bloom",
			"who": Tr.s("Росток света"), "n": 0, "at": now + ceili(need)}


## Сколько секунд горелка ещё будет гореть: что горит сейчас, что в топке и что лежит в сундуках
## вплотную (она берёт оттуда сама, Burner.paper_ignite).
static func fuel_seconds(burner: Burner) -> float:
	if burner == null or not burner.burning():
		return 0.0
	var secs: float = burner.burn_left
	for e in burner.fuel:
		secs += float(Balance.FUEL.get(int(e[0]), 0.0)) * float(e[1])
	for d in Burner.NEIGHBORS:
		var n = World.machines.get(burner.cell + d)
		if n is Chest and is_instance_valid(n) and (n as Chest).gives_to(burner):
			for s in (n as Chest).slots:
				if not s.is_empty():
					secs += float(Balance.FUEL.get(int(s.id), 0.0)) * float(s.count)
	return secs
