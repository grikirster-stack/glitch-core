extends "res://tools/scenarios/balance_common.gd"
## Стенд «самоходное хозяйство» (владелец, декабрь 2026: «попробуй сам создать хозяйство,
## которое автономно может производить все предметы и генерировать рыбу»).
##
## Строит на ровной площадке завод, каким его собрал бы игрок: черви на первом этаже, верстаки
## и ящики заказа на двух этажах выше, прилавок, почта, печка, роща с лесорубами на крыше, сад
## с корзинами и цепочкой тележек, пруд с удочкой. Нанимает работников, уводит хозяина прочь
## (или ставит его у прилавка) и гоняет смены на ускорении. Печатает книгу рыбок по сменам, чем
## занято каждое рабочее место и что лежит на складах. Разбор — docs/playtest-farm-factory-2026-12.md.
##
## В общем прогоне — две смены с холодного старта: завод собрался, цепочки пошли. Долгий замер:
##   -- --scenario=farm_factory --seed=31337 --farm-shifts=14 [--farm-owner=far|near|counter]
##      [--farm-stars=5] [--farm-trust=8] [--farm-workers=8] [--farm-worms=5]
##      [--farm-worm-trips=60] [--farm-gear=2] [--farm-pond=16] [--farm-asks=247] [--farm-keep=40]
##      [--farm-lumber=1] [--farm-skill=0…3 — звёзд у каждого работника] [--farm-out=путь.json] [--farm-shot=res://путь/имя — кадры завода, нужен прогон с окном]

const SPEED: float = 12.0
## Колонка 0 завода — в стольких клетках правее релея: хозяин в коридоре базы «далеко».
const ORIGIN_DX: int = 48
## Слева от релея (когда справа Мурград) правый край площадки — в стольких клетках от него.
const SITE_GAP: int = 28
const X0: int = -27
const X1: int = 80
const FLOOR: int = 3          ## этаж — каждые столько клеток вверх
const HOLE_X: int = 11        ## проём в перекрытиях: зона копилки и дорога работников
const ROOF: int = 10          ## роща на крыше: на столько клеток выше первого этажа стоят пеньки
const ROOF_X0: int = -8
const ROOF_X1: int = 18

var _o: Vector2i = Vector2i.ZERO
var _base: int = 0
var _uid: int = 0
var _args: Dictionary = {}
var _m: Dictionary = {}        ## метка → постройка
var _order: Array = []         ## метки рабочих мест по порядку
var _busy: Dictionary = {}     ## метка → {ключ: секунд светового дня}
var _day_secs: float = 0.0
var _shifts: Array = []
var _bank: int = 0             ## рыбок, что забрал хозяин из копилок
var _built_ok: bool = true
var _evening: Dictionary = {}
var _left_max: int = 0
var _shot_done: bool = false
## Где стоит хозяин весь прогон: на ускорении физика героя шагает по 0,2 с и роняет его сквозь пол.
var _owner_at: Vector2 = Vector2.ZERO
## Метки героя до стенда: завод учит хозяина всему подряд («выручку продавец кладёт в копилку»,
## «работники сами меняют место»), а сценарии после него ждут эти слова в первый раз.
var _metas_was: Array = []


func run() -> void:
	_read_args()
	# Стенд мерит хозяйство, а не оборону: мобов, птиц и усталости нет. Сценарий до нас мог
	# оставить мир «живым» (fire_worm_lava не снимал mobs_in_scenario) — и на CI, где стенд идёт
	# после всех, дикие черви за две смены сносили ящик червя: мастера сидели без руды.
	Game.fish_in_scenario = false
	Game.mobs_in_scenario = false
	Game.birds_in_scenario = false
	Game.fatigue_in_scenario = false
	player.invuln = 1.0e9
	player.hold_buried = true   # хозяина держат на месте каждый кадр, макушка — в блоке
	_metas_was = Array(player.get_meta_list())
	_base = stand_in_corridor(1)
	_o = Vector2i(_site_x(), _base - 1)
	print("  [хоз] площадка: колонка %d (релей в %d, Мурград в %d, озёр %d)" % [_o.x, World.beacon_cell.x,
			World.village_cell.x, World.lakes.size()])
	_uid = WormPets.uid_of(player)
	Game.farm.clear()
	Game.workers_waiting.clear()
	Game.waters_key = ""
	Fishery.ensure()
	await wait(0.2)
	_ground()
	_building()
	_orchard()
	_pond()
	_tune()
	_staff()
	# Носильщик ящика — такое же рабочее место, как продавец прилавка.
	# За длинный день котик может перейти туда с верстака. Включаем место
	# в замеры после найма, сохраняя исходную расстановку работников.
	for tag in _m.keys():
		if _m[tag] is OrderBox:
			var label: String = "носильщик: " + String(tag)
			_m[label] = (_m[tag] as OrderBox).carrier
			_order.append(label)
	Game._ensure_flora()
	ok("завод построен: все постройки встали", _built_ok)
	Game.time_of_day = Balance.NIGHT_END + 0.002
	# Где хозяин: far — в коридоре базы, дальше STALL_REACH от прилавка; near — в цеху, в шести
	# клетках от прилавка (чинит верстак); counter — у самого прилавка и ничего не подаёт.
	if String(_args["owner"]) == "near":
		player.global_position = World.cell_to_world(_c(7, FLOOR)) + Vector2(0.0, -3.0)
	elif String(_args["owner"]) == "counter":
		player.global_position = World.cell_to_world(_c(12, FLOOR)) + Vector2(0.0, -3.0)
	_owner_at = player.global_position
	speed_up(SPEED)
	await _simulate(int(_args["shifts"]))
	normal_speed()
	if _gone().is_empty():
		_report()
	ok("хозяйство отработало %d смен" % int(_args["shifts"]), _shifts.size() == int(_args["shifts"]))
	_checks()
	player.invuln = 0.0
	player.hold_buried = false
	for key in player.get_meta_list():
		if not _metas_was.has(key):
			player.remove_meta(key)
	finish()


## Что завод обязан успеть за две смены с холодного старта, пока хозяин далеко. Числа — с
## запасом: замер идёт на ускорении, и нагруженная машина сдвигает ходки на секунду-другую.
func _checks() -> void:
	# Постройку мог снести только мир (мобы, набег): тогда остальные числа — не про хозяйство.
	var lost: PackedStringArray = _gone()
	ok("постройки завода целы: за прогон ни одна не пропала", lost.is_empty(), ", ".join(lost))
	if not lost.is_empty() or _shifts.size() < 2 or String(_args["owner"]) != "far":
		return
	var fish: int = 0
	var stall: int = 0
	var left: int = 0
	for row in _shifts:
		fish += int(row["fish"])
		stall += int(row["stall"])
		left += int(row.get("left", 0))
	var stock: Dictionary = _stock()
	var trips: int = 0
	for k in int(_args["worms"]):
		trips += (_m["нора %d" % (k + 1)] as WormBurrow).trips - int(_args["worm_trips"])
	ok("рыбак носит рыбки в копилку: не меньше трёх за смену", fish >= 3 * _shifts.size(), "за прогон %d" % fish)
	ok("продавец торгует без хозяина, и никто не уходит обиженным", stall >= 1 and left == 0,
			"выручка %d, ушло %d" % [stall, left])
	ok("черви ходят в рейсы: лакомства к кормушке возит тележка", trips >= int(_args["worms"]), "рейсов %d" % trips)
	if int(_args["lumber"]) > 0:
		ok("лесорубы рубят рощу: брёвна на складе — без лап хозяина", int(stock.get("Бревно", 0)) >= 9,
				"брёвен %d" % int(stock.get("Бревно", 0)))
	var made: int = 0
	for nm in ["Стекло", "Медный слиток", "Железный слиток", "Фонарь", "Дверь", "Призма", "Зеркало"]:
		made += int(stock.get(nm, 0))
	ok("мастера делают вещи из груза червей и брёвен", made >= 5, "готового %d" % made)
	# Первая смена расколдованного — даром; дальше каждый берёт рыбку из казны сам.
	var pay: int = 0
	for row in _shifts:
		pay += int(row["pay"])
	var hired: int = 0
	for tag in _order:
		if (_m[tag] as Workplace).worker > 0:
			hired += 1
	ok("учтены все рабочие места хозяина, включая носильщиков", hired == Workers.count_of(player),
			"на стенде %d, в хозяйстве %d" % [hired, Workers.count_of(player)])
	ok("работники на местах и получили рыбку за каждую смену после первой: хозяйство платит им само",
			hired == int(_args["workers"]) and pay == int(_args["workers"]) * Balance.WORKER_PAY * (_shifts.size() - 1),
			"работников %d, зарплата за прогон %d" % [hired, pay])


## Постройки завода, которых к концу прогона нет (метки).
func _gone() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for tag in _m.keys():
		if not is_instance_valid(_m[tag]) or (_m[tag] as Node).is_queued_for_deletion():
			out.append(String(tag))
	return out


func _read_args() -> void:
	# asks — виды груза червей битами WormPets.CARGO: всё, кроме глины (её в хозяйстве никто не берёт).
	_args = {"shifts": 2, "owner": "far", "stars": 5, "trust": 8, "workers": 8, "worms": 5, "worm_trips": 60,
			"pond": 16, "out": "", "collect": 1, "debug": 0, "asks": 247, "keep": 40, "lumber": 1, "shot": "", "gear": 2, "skill": 0}
	for a in OS.get_cmdline_user_args():
		if not a.begins_with("--farm-") or not a.contains("="):
			continue
		var key: String = a.substr(7, a.find("=") - 7).replace("-", "_")
		var val: String = a.substr(a.find("=") + 1)
		if not _args.has(key):
			continue
		_args[key] = val if _args[key] is String else int(val)


## Где строить: колонка 0 завода. Полосе X0…X1 нельзя задевать Мурград (дома, фонтан и жители
## стоят узлами — окажутся посреди цеха) и дикие озёра: пруд стенда в чаше озера считается
## диким, и рыбы в нём вдвое меньше (сид 12345). Сначала — справа от релея, потом слева, каждый
## раз на дюжину клеток дальше.
func _site_x() -> int:
	var bx: int = World.beacon_cell.x
	for step in 16:
		for x in [bx + ORIGIN_DX + step * 12, bx - SITE_GAP - X1 - step * 12]:
			if _site_free(int(x)):
				return int(x)
	return bx + ORIGIN_DX


func _site_free(x: int) -> bool:
	var lo: int = x + X0 - 3
	var hi: int = x + X1 + 3
	if lo < 8 or hi > World.W - 8:
		return false
	var vx: int = World.village_cell.x
	if vx >= 0 and vx + World.VILLAGE_HALF + 12 >= lo and vx - World.VILLAGE_HALF - 12 <= hi:
		return false
	for l in World.lakes:
		if int(l[0]) + int(l[1]) + 3 >= lo and int(l[0]) - 3 <= hi:
			return false
	return true


func _c(dx: int, up: int = 0) -> Vector2i:
	return Vector2i(_o.x + dx, _o.y - up)


func _put(tag: String, kind: String, dx: int, up: int = 0, d: int = 0) -> MachineBase:
	var m: MachineBase = put_machine(kind, _c(dx, up), d)
	if m == null:
		_built_ok = false
		print("  [хоз] не встало: %s (%s) в клетке %s" % [tag, kind, str(_c(dx, up))])
		return null
	if m.has_method("stamp"):
		m.call("stamp", player)
	elif m is Chest:
		(m as Chest).owner_uid = _uid
	_m[tag] = m
	if m is Workplace:
		_order.append(tag)
	return m


func _orders(tag: String, rows: Array) -> void:
	var box: OrderBox = _m[tag] as OrderBox
	for k in rows.size():
		box.want_id[k] = int(rows[k][0])
		box.want_n[k] = int(rows[k][1])
	box.queue_redraw()


func _bench(tag: String, dx: int, up: int, sample: int) -> void:
	var b: WorkBench = _put(tag, "Bench", dx, up) as WorkBench
	if b != null:
		b.sample = sample


# ------------------------------------------------------------------ ПЛОЩАДКА

func _ground() -> void:
	for dx in range(X0, X1 + 1):
		var x: int = _o.x + dx
		for up in range(0, 20):
			var c: Vector2i = Vector2i(x, _o.y - up)
			if World.machines.has(c):
				remove_machine(c)
			World.set_tile(c.x, c.y, IDs.T.AIR)
		World.set_tile(x, _base, IDs.T.GRASS)
		for k in range(1, 5):
			World.set_tile(x, _base + k, IDs.T.DIRT)
	# Дикие растения на площадке — не в счёт: сад хозяйства посажен заново.
	Game._ensure_flora()
	for i in World.plants.size():
		var pl = World.plants[i]
		if not is_instance_valid(pl):
			continue
		var px: int = World.world_to_cell(pl.global_position).x
		if px >= _o.x + X0 - 9 and px <= _o.x + X1 + 9:
			pl.alive = false
			Game.flora[i] = 0
	# Перекрытия двух этажей и балкон печки.
	for dx in range(4, 14):
		if dx == HOLE_X:
			continue
		World.set_tile(_o.x + dx, _o.y - FLOOR + 1, IDs.T.STONE)
		World.set_tile(_o.x + dx, _o.y - 2 * FLOOR + 1, IDs.T.STONE)
	for dx in range(15, 18):
		World.set_tile(_o.x + dx, _o.y - FLOOR + 1, IDs.T.STONE)
	if int(_args["lumber"]) > 0:
		# Крыша с землёй под рощу и две ступени к ней с балкона печки (котики прыгают на три клетки).
		for dx in range(ROOF_X0, ROOF_X1 + 1):
			World.set_tile(_o.x + dx, _o.y - ROOF + 1, IDs.T.GRASS)
		World.set_tile(_o.x + 18, _o.y - 5, IDs.T.STONE)
		World.set_tile(_o.x + 19, _o.y - 8, IDs.T.STONE)


# ------------------------------------------------------------------ ЗАВОД

func _building() -> void:
	var u1: int = FLOOR
	var u2: int = 2 * FLOOR
	# Подвал-первый этаж: черви, кормушка, тележка от садового сундука.
	_put("копилка у пруда", "Pail", 3)
	for k in int(_args["worms"]):
		_put("нора %d" % (k + 1), "WormBurrow", 6 + k)
	_put("кормушка", "WormFeeder", 11)
	_put("тележка: сад → кормушка", "Cart", 13, 0, 2)
	_put("сундук сада", "Chest", 14)
	_put("тележка: сад → этажи", "Cart", 14, 1, 3)
	# Второй этаж: плавка, ящик червя, прилавок, почта, печка.
	_bench("верстак: стекло", 4, u1, IDs.I.GLASS)
	_bench("верстак: медный слиток", 5, u1, IDs.I.COPPER_INGOT)
	_bench("верстак: железный слиток", 6, u1, IDs.I.IRON_INGOT)
	_bench("верстак: фонарь", 7, u1, IDs.I.LAMP)
	_put("ящик червя", "RequestBox", 8, u1)
	_put("тележка: руда → полка", "Cart", 9, u1, 0)
	_put("ящик: сырьё", "OrderBox", 10, u1)
	_put("копилка завода", "Pail", HOLE_X, u1)
	_put("почта", "Mail", 12, u1)
	_put("прилавок", "Stall", 13, u1)
	_put("ящик: пирог", "OrderBox", 14, u1)
	_put("тележка: припасы → печка", "Cart", 15, u1, 0)
	_put("печка", "Oven", 16, u1)
	_put("ящик: плоды", "OrderBox", 14, u1 + 1)
	# Третий этаж: мастера тонкой работы и полка готового.
	if int(_args["lumber"]) > 0:
		_bench("верстак: дверь", 5, u2, IDs.I.DOOR)
		_put("ящик: брёвна", "OrderBox", 7, u2)
	_bench("верстак: зеркало", 6, u2, IDs.I.MIRROR)
	_bench("верстак: призма", 8, u2, IDs.I.PRISM)
	_put("ящик: мастера", "OrderBox", 9, u2)
	_put("ящик: слитки", "OrderBox", 10, u2)
	_bench("верстак: резина", 12, u2, IDs.I.RUBBER)
	_bench("верстак: мука", 13, u2, IDs.I.FLOUR)
	# Не сундук, а ящик заказа: бездонный сундук в конце линии забирал у червей все плоды —
	# тележка «сад → этажи» успевала раньше тележки кормушки, и на складе копились сотни яблок,
	# пока черви спали голодными (первый замер стенда).
	_put("ящик: склад", "OrderBox", 14, u2)
	_orders("ящик: сырьё", [[IDs.I.COAL, 30], [IDs.I.STONE, 50], [IDs.I.CRYSTAL, 10], [IDs.I.SULFUR, 8]])
	_orders("ящик: пирог", [[IDs.I.FLOUR, 4], [IDs.I.EGG, 4], [IDs.I.CHERRY, 8], [IDs.I.COAL, 4]])
	_orders("ящик: плоды", [[IDs.I.APPLE, 30], [IDs.I.CHERRY, 30], [IDs.I.FLOWER, 50], [IDs.I.PIE, 4]])
	_orders("ящик: слитки", [[IDs.I.GLASS, 30], [IDs.I.COPPER_INGOT, 15], [IDs.I.IRON_INGOT, 6], [IDs.I.LAMP, 12]])
	_orders("ящик: мастера", [[IDs.I.PRISM, 3], [IDs.I.MIRROR, 2], [IDs.I.RUBBER, 4]])
	_orders("ящик: склад", [[IDs.I.LATEX, 10], [IDs.I.WHEAT, 9], [IDs.I.EGG, 4]])
	if int(_args["lumber"]) > 0:
		_orders("ящик: брёвна", [[IDs.I.LOG, 60], [IDs.I.DOOR, 5]])
		_grove()


# ------------------------------------------------------------------ РОЩА НА КРЫШЕ

## Девять деревьев на крыше и два пенька: брёвна идут в ящик заказа этажом ниже, остальное
## (семечки, плоды, лишние брёвна) — в сундуки у пеньков. Сад внизу лесорубам не достать, а
## корзинам не достать рощу: до неё больше восьми клеток по высоте.
func _grove() -> void:
	for k in 9:
		World.add_planted("apple" if k % 2 == 0 else "sakura", _o.x - 7 + k * 3, _o.y - ROOF + 1, -1.0)
	_put("сундук рощи 1", "Chest", 0, ROOF)
	_put("пенёк 1", "Lumber", 1, ROOF)
	_put("копилка рощи", "Pail", 9, ROOF)
	_put("сундук рощи 2", "Chest", 12, ROOF)
	_put("пенёк 2", "Lumber", 13, ROOF)


# ------------------------------------------------------------------ САД

func _orchard() -> void:
	var plants: Array = [
		[18, "apple"], [21, "apple"], [24, "sakura"], [27, "sakura"],
		[32, "apple"], [35, "apple"], [38, "sakura"], [41, "sakura"], [44, "apple"],
		[49, "sakura"], [53, "sakura"], [56, "apple"], [59, "bush"],
		[64, "bush"], [67, "wheat"], [70, "rubber"], [73, "wheat"], [76, "nest"],
	]
	for p in plants:
		World.add_planted(String(p[1]), _o.x + int(p[0]), _base, -1.0)
	_put("корзина 1", "Basket", 20)
	_put("копилка сада 1", "Pail", 23)
	_put("тележка сада 2", "Cart", 29, 0, 2)
	_put("сундук сада 2", "Chest", 30)
	_put("корзина 2", "Basket", 36)
	_put("тележка сада 3", "Cart", 45, 0, 2)
	_put("сундук сада 3", "Chest", 46)
	_put("копилка сада 2", "Pail", 47)
	_put("корзина 3", "Basket", 51)
	_put("тележка сада 4", "Cart", 61, 0, 2)
	_put("сундук сада 4", "Chest", 62)
	_put("копилка сада 3", "Pail", 66)
	_put("корзина 4", "Basket", 68)


# ------------------------------------------------------------------ ПРУД

func _pond() -> void:
	# Самый большой свой пруд: 24 × 2 клетки воды — 24 рыбы.
	for dx in range(-23, 1):
		for k in 2:
			World.set_tile(_o.x + dx, _base + k, IDs.T.AIR)
			World.set_fluid(Vector2i(_o.x + dx, _base + k), World.FLUID_MAX)
		World.set_tile(_o.x + dx, _base + 2, IDs.T.STONE)
	for k in 2:
		World.set_tile(_o.x - 24, _base + k, IDs.T.STONE)
		World.set_tile(_o.x + 1, _base + k, IDs.T.STONE)
	var rod: WorkRod = _put("удочка", "Rod", 2) as WorkRod
	var body: Dictionary = Fishery.body_at(Vector2i(_o.x - 2, _base))
	Fishery.add(body, int(_args["pond"]))
	if rod != null:
		rod._look()
	var pond_ok: bool = not body.is_empty() and int(body["cap"]) == Balance.FISH_POND_CAP
	if not pond_ok:
		print("  [хоз] пруд не тот: %s" % str(body))
	_built_ok = _built_ok and pond_ok


# ------------------------------------------------------------------ НАСТРОЙКА И НАЁМ

func _tune() -> void:
	var st: Dictionary = Farm.state(_uid)
	st["hearts"] = int(Farm.STAR_HEARTS[clampi(int(_args["stars"]), 1, Farm.STARS_MAX) - 1])
	var mail: Dictionary = Mail.state(_uid)
	for b in Biomes.ORDER:
		if b != World.biome and int(_args["trust"]) > 0:
			mail["trust"][String(b)] = int(_args["trust"])
	var box: RequestBox = _m["ящик червя"] as RequestBox
	box.asks = int(_args["asks"]) & ((1 << WormPets.CARGO.size()) - 1)
	box.keep = int(_args["keep"])
	var feeder: WormFeeder = _m["кормушка"] as WormFeeder
	feeder.receive_item(IDs.I.APPLE, Balance.PET_FEEDER_CAP)
	for k in int(_args["worms"]):
		var home: WormBurrow = _m["нора %d" % (k + 1)] as WormBurrow
		home.adopt(player, 3 + k * 5)
		home.trips = int(_args["worm_trips"])
		home.gear = clampi(int(_args["gear"]), 0, 2)
	(_m["копилка завода"] as FishPail).fish = 12
	_m["продавец"] = (_m["прилавок"] as Stall).seller
	_order.append("продавец")


func _staff() -> void:
	# Работники сами расходятся туда, где есть дело: нанимаем на первые по списку места.
	var first: Array = ["продавец", "удочка", "корзина 1", "корзина 2", "тележка: сад → кормушка",
			"тележка: руда → полка", "верстак: стекло", "пенёк 1", "верстак: медный слиток", "корзина 3", "корзина 4"]
	var n: int = 0
	for tag in first + _order:
		if n >= int(_args["workers"]):
			break
		if not _m.has(tag):
			continue
		var w: Workplace = _m[tag] as Workplace
		if w.worker > 0:
			continue
		w.hire(player, 2 + n * 3)
		w.skill = clampi(int(_args["skill"]), 0, Balance.WORKER_SKILL_PRICE.size())
		n += 1


# ------------------------------------------------------------------ СМЕНЫ

func _simulate(shifts: int) -> void:
	var day: int = Game.day_number
	var next_sample: float = clock
	var collect_at: float = -1.0
	var was_night: bool = false
	while _shifts.size() < shifts:
		await get_tree().process_frame
		player.global_position = _owner_at
		player.vel = Vector2.ZERO
		if clock >= next_sample:
			next_sample += 1.0
			if not _gone().is_empty():
				print("  [хоз] прогон оборван: пропали постройки — %s" % ", ".join(_gone()))
				return
			_sample()
			if int(_args["debug"]) > 0 and int(next_sample) % 15 == 0:
				_debug_line()
		var night: bool = Game.is_night()
		if night and not was_night:
			_evening = _evening_snapshot()
		was_night = night
		# Счётчик ушедших прилавок обнуляет сам, но через полсекунды после рассвета: пока день в
		# книге прилавка вчерашний, его число в новую смену не берём.
		var stall_day: Dictionary = Farm.state(_uid)
		if int(stall_day["day"]) == Game.day_number:
			_left_max = maxi(_left_max, int(stall_day["left"]))
		if Game.day_number != day:
			_evening["left"] = maxi(_left_max, int(_evening.get("left", 0)))
			_left_max = 0
			_close_shift()
			day = Game.day_number
			collect_at = clock + 25.0
		if collect_at > 0.0 and clock >= collect_at:
			collect_at = -1.0
			_collect()
		# Кадры завода — в разгар последней смены.
		if String(_args["shot"]) != "" and not _shot_done and _shifts.size() == shifts - 1 and Game.time_of_day > 0.3 \
				and Game.time_of_day < 0.6:
			_shot_done = true
			await _shoot()


## Кадры завода (прогон с окном): общий вид, завод крупно и роща на крыше. Туман и плашки
## интерфейса на время съёмки убраны, скорость — обычная.
func _shoot() -> void:
	var cam = player.get("camera")
	if cam == null or DisplayServer.get_name() == "headless":
		return
	normal_speed()
	var cells: Array = []
	for dx in range(X0 - 4, X1 + 5):
		for up in range(-6, 24):
			cells.append(Vector2i(_o.x + dx, _o.y - up))
	World.reveal_cells(cells)
	var hidden: Array = []
	for n in get_tree().current_scene.get_children():
		if n.get_script() != null and n.get_script().get_global_name() == "FogLayer" and n.visible:
			n.visible = false
			hidden.append(n)
	var hud_on: bool = UI.hud.visible
	UI.hud.visible = false
	var views: Array = [["wide", Vector2(10.0, -5.0), 1.0], ["factory", Vector2(8.0, -4.5), 2.0], ["orchard", Vector2(40.0, -3.0), 1.6],
			["grove", Vector2(5.0, -11.5), 3.0]]
	# Растения рисуются только рядом со своим героем (Plant.VIEW_DIST): на время съёмки хозяин
	# стоит в саду, у первой корзины.
	var visit: Vector2 = World.cell_to_world(_c(22)) + Vector2(0.0, -3.0)
	for v in views:
		var at: Vector2 = World.cell_to_world(_o) + Vector2(v[1]) * float(World.TILE)
		player.get("view_zoom").set_now(float(v[2]))
		if String(v[0]) == "grove" and _m.has("пенёк 1"):
			await _wait_lumber(visit)
		for k in 30:
			cam.global_position = at
			cam.reset_smoothing()
			player.global_position = visit
			player.vel = Vector2.ZERO
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img: Image = get_viewport().get_texture().get_image()
		img.save_png("%s_%s.png" % [String(_args["shot"]), String(v[0])])
	cam.position = Vector2.ZERO
	UI.hud.visible = hud_on
	for n in hidden:
		n.visible = true
	speed_up(SPEED)


## Для кадра рощи: пара деревьев у первого пенька выросла, ждём, пока лесоруб понесёт бревно.
func _wait_lumber(visit: Vector2) -> void:
	var stump: WorkLumber = _m["пенёк 1"] as WorkLumber
	var made: int = 0
	for i in World.plants.size():
		if made < 2 and stump._reach(i).x != 9999 and not bool(World.plants[i].call("grown")):
			World.plants[i].born = -1.0
			made += 1
	speed_up(4.0)
	var t_end: float = clock + 90.0
	while clock < t_end and not (stump.state == Workplace.St.WORK and stump.progress > 0.62 and stump.progress < 0.8):
		player.global_position = visit
		player.vel = Vector2.ZERO
		await get_tree().process_frame
	normal_speed()


func _debug_line() -> void:
	var stall: Stall = _m["прилавок"] as Stall
	var st: Dictionary = Farm.state(_uid)
	var q: PackedStringArray = PackedStringArray()
	for c in stall.queue:
		q.append("%s×%d st%d t%.0f left%.0f goods=%s" % [DB.item_name(int(c["id"])), int(c["n"]), int(c["st"]), float(c["t"]),
				float(c["left"]), str(c.get("goods"))])
	print("  [отладка] t=%.2f why=%d away=%s remote=%s came=%d/%d left=%d next=%.0f очередь: %s | герой %s" % [Game.time_of_day,
			stall.why, str(stall.owner_away), str(stall.remote), int(st["came"]), (st["plan"] as Array).size(), int(st["left"]),
			stall._next_t, "; ".join(q), str(World.world_to_cell(player.global_position) - _o)])


## Раз в игровую секунду: чем занято каждое рабочее место (только световой день).
func _sample() -> void:
	if Game.is_night():
		return
	_day_secs += 1.0
	for tag in _order:
		var w: Workplace = _m[tag] as Workplace
		var key: String = "пусто"
		if w.worker > 0:
			match w.state:
				Workplace.St.WORK:
					key = "работа"
				Workplace.St.COME:
					key = "идёт"
				Workplace.St.REST:
					key = "ждёт рыбку"
				Workplace.St.SLEEP:
					key = "спит"
				_:
					key = "ждёт: " + w.why_short() if w.why != Workplace.Why.NONE else "ждёт"
		elif w.joins_pool() and w.work_why() == Workplace.Why.NONE:
			key = "пусто, а дело есть"
		if not _busy.has(tag):
			_busy[tag] = {}
		_busy[tag][key] = float(_busy[tag].get(key, 0.0)) + 1.0


func _evening_snapshot() -> Dictionary:
	var st: Dictionary = Farm.state(_uid)
	var mail: Dictionary = Mail.state(_uid)
	var pad: MailPad = _m["почта"] as MailPad
	var chests: Array = Workplace.chests_near(pad.cell, true)
	var ready: Array = Mail.ready(mail["orders"], chests)
	var orders: Array = []
	for i in (mail["orders"] as Array).size():
		var o: Array = mail["orders"][i]
		orders.append("%s × %d%s" % [DB.item_name(int(o[1])), int(o[2]), "" if bool(ready[i]) else " (нет)"])
	var plan: Array = []
	for g in st["plan"]:
		plan.append("%s × %d" % [DB.item_name(int(g[0])), int(g[1])])
	var moved: Dictionary = {}
	for tag in _order:
		var w: Workplace = _m[tag] as Workplace
		if w.moved > 0:
			moved[tag] = w.moved
	var workers: int = 0
	for tag in _order:
		if (_m[tag] as Workplace).worker > 0:
			workers += 1
	# Доля простоя, как её к вечеру показывает доска хозяйства (Workplace.idle_share, #1285).
	var idle: Dictionary = {}
	for tag in _order:
		var share: int = (_m[tag] as Workplace).idle_share()
		if share >= 0:
			idle[tag] = share
	return {"came": int(st["came"]), "plan": plan, "left": int(st["left"]), "sold": int(st["sold"]),
			"hearts": int(st["hearts"]), "streak": int(st["streak"]), "stars": Farm.stars(int(st["hearts"])),
			"mail_orders": orders, "mail_ready": ready.count(true), "moved": moved, "workers": workers,
			"treasury": FishPail.treasury(_uid), "fish_pond": (_m["удочка"] as WorkRod).fish_n, "idle": idle}


func _close_shift() -> void:
	var led: Dictionary = Farm.ledger(_uid, Game.day_number)
	var was: Array = led["was"]
	var row: Dictionary = _evening.duplicate(true)
	row["day"] = Game.day_number - 1
	for k in Farm.LED_KEYS.size():
		row[Farm.LED_KEYS[k]] = int(was[k])
	row["net"] = int(was[Farm.LED_STALL]) + int(was[Farm.LED_MAIL]) + int(was[Farm.LED_FISH]) - int(was[Farm.LED_PAY])
	_shifts.append(row)
	print("  [хоз] смена %d: прилавок %d · почта %d · рыбалка %d · зарплата −%d · итог %+d | покупателей %d из %d, ушло %d, серия %d, звёзд %d | почта готова %d из %d | в казне %d, в пруду %d" % [
			int(row["day"]), int(row["stall"]), int(row["mail"]), int(row["fish"]), int(row["pay"]), int(row["net"]),
			int(row.get("came", 0)), (row.get("plan", []) as Array).size(), int(row.get("left", 0)), int(row.get("streak", 0)),
			int(row.get("stars", 0)), int(row.get("mail_ready", 0)), (row.get("mail_orders", []) as Array).size(),
			int(row.get("treasury", 0)), int(row.get("fish_pond", 0))])
	print("  [хоз]   план прилавка: %s | заказы краёв: %s" % [", ".join(PackedStringArray(row.get("plan", []))),
			", ".join(PackedStringArray(row.get("mail_orders", [])))])
	var idle: Dictionary = row.get("idle", {})
	var idle_parts: PackedStringArray = PackedStringArray()
	for tag in idle.keys():
		idle_parts.append("%s %d%%" % [String(tag), int(idle[tag])])
	print("  [хоз]   доска к вечеру, «без дела»: %s" % (", ".join(idle_parts) if not idle_parts.is_empty() else "—"))


## Хозяин раз в смену забирает рыбки из копилок: оставляет зарплату на смену вперёд.
func _collect() -> void:
	if int(_args["collect"]) <= 0:
		return
	var keep: int = int(_args["workers"]) + 2
	var total: int = FishPail.treasury(_uid)
	var take: int = maxi(0, total - keep)
	for p in FishPail.of_owner(_uid):
		if take <= 0:
			break
		var pail: FishPail = p
		var n: int = mini(take, pail.fish)
		pail.fish -= n
		pail.queue_redraw()
		take -= n
		_bank += n


# ------------------------------------------------------------------ ИТОГ

func _stock() -> Dictionary:
	var out: Dictionary = {}
	for m in World.machines.values():
		# Тайники руин под площадкой (permanent) — не склад завода.
		if not (m is Chest) or not is_instance_valid(m) or bool((m as Chest).permanent):
			continue
		var c: Vector2i = (m as Chest).cell
		if c.x < _o.x + X0 or c.x > _o.x + X1:
			continue
		for s in (m as Chest).slots:
			if not s.is_empty():
				var name: String = DB.item_name(int(s.id))
				out[name] = int(out.get(name, 0)) + int(s.count)
	return out


func _report() -> void:
	var sum: Dictionary = {"stall": 0, "mail": 0, "fish": 0, "pay": 0, "net": 0}
	for row in _shifts:
		for k in sum.keys():
			sum[k] = int(sum[k]) + int(row[k])
	var n: float = maxf(1.0, float(_shifts.size()))
	print("  [хоз] в среднем за смену: прилавок %.1f · почта %.1f · рыбалка %.1f · зарплата −%.1f · итог %+.1f; хозяин забрал %d" % [
			float(sum["stall"]) / n, float(sum["mail"]) / n, float(sum["fish"]) / n, float(sum["pay"]) / n,
			float(sum["net"]) / n, _bank])
	var work_total: float = 0.0
	var staffed_total: float = 0.0
	var busy_out: Dictionary = {}
	for tag in _order:
		var b: Dictionary = _busy.get(tag, {})
		var parts: PackedStringArray = PackedStringArray()
		var keys: Array = b.keys()
		keys.sort_custom(func(a, c) -> bool: return float(b[a]) > float(b[c]))
		for k in keys:
			var share: float = float(b[k]) / maxf(1.0, _day_secs)
			if share >= 0.02:
				parts.append("%s %d%%" % [String(k), roundi(share * 100.0)])
			if String(k) == "работа":
				work_total += float(b[k])
			if String(k) != "пусто" and String(k) != "пусто, а дело есть":
				staffed_total += float(b[k])
		busy_out[tag] = b
		print("  [хоз]   %-28s %s" % [tag, " · ".join(parts)])
	var workers: float = float(int(_args["workers"]))
	print("  [хоз] работники заняты делом %.0f%% светового дня (в пути и в ожидании — остальное)" % [
			100.0 * work_total / maxf(1.0, _day_secs * workers)])
	var worms: Array = []
	for k in int(_args["worms"]):
		var home: WormBurrow = _m["нора %d" % (k + 1)] as WormBurrow
		worms.append(home.trips - int(_args["worm_trips"]))
	print("  [хоз] рейсов червей за прогон: %s; в кормушке %d" % [str(worms), (_m["кормушка"] as WormFeeder).food()])
	var stock: Dictionary = _stock()
	var names: Array = stock.keys()
	names.sort_custom(func(a, c) -> bool: return int(stock[a]) > int(stock[c]))
	var line: PackedStringArray = PackedStringArray()
	for nm in names:
		line.append("%s %d" % [String(nm), int(stock[nm])])
	print("  [хоз] на складах: %s" % ", ".join(line))
	for tag in _m.keys():
		if _m[tag] is OrderBox:
			var box: OrderBox = _m[tag]
			var rows: PackedStringArray = PackedStringArray()
			for k in OrderBox.ROWS:
				if box.want_id[k] != IDs.I.NONE:
					rows.append(box.row_text(k))
			print("  [хоз]   %-16s %s" % [String(tag), ", ".join(rows)])
	var oven: Oven = _m["печка"] as Oven
	var in_oven: PackedStringArray = PackedStringArray()
	for id in oven.stock.keys():
		in_oven.append("%s %d" % [DB.item_name(int(id)), int(oven.stock[id])])
	print("  [хоз] печка испекла %d; в печке: %s" % [oven.made, ", ".join(in_oven)])
	var out_path: String = String(_args["out"])
	if out_path != "":
		var f: FileAccess = FileAccess.open(out_path, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify({"args": _args, "shifts": _shifts, "busy": busy_out, "day_secs": _day_secs,
					"stock": stock, "bank": _bank, "worm_trips": worms, "pies": (_m["печка"] as Oven).made}, "  "))
			f.close()
