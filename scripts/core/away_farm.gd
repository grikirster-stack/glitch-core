class_name AwayFarm
extends RefCounted
## Хозяйство на бумаге (docs/adr/0016-come-back.md, этап В4; docs/come-back.md): пока игрока
## нет, котики работают.
##
## За каждую полную смену, что мир отдыхал (Away), работники отрабатывают её световую часть —
## теми же ходками, что в игре (Workplace._start_trip → _midway → _finish_trip), только разом,
## без рисунка и звука. Правила прежние, уловок нет:
##   * рыбка за смену — из копилки, в зоне которой стоит место (FishPail.pay). Берёт её котик,
##     только когда у места есть дело: за смену, которую он простоял, не платят. Рыбок нет —
##     ждёт: рыбак принёс улов — берётся за дело;
##   * сундук полон, плоды не созрели, нет припасов — стоит, как стоял бы при игроке;
##   * ночью спят: за ночь только растёт то, что растёт.
## Чего на бумаге нет: продавца (покупатели без игрока не ходят), сторожа (теней нет — и
## копилку никто не грабит), почты и переходов с места на место: каждый работник остаётся там,
## где его оставили.
##
## Ручные черви (этап В9б, § 5.2) идут в том же счёте: рейс за лакомство из кормушки, груз — в
## ящик червя, круглые сутки, как при игроке. Кормушку пополняет тот, кто пополнял её при
## хозяине: работник с тележкой возит и на бумаге, а заводного котика и раздатчик считают по
## запасу их сундука (WormFeeder.paper_refill) — ленту и лучи без игрока не выполняют. Запас
## кончился или ящик полон — червь встал и ждёт: это его «зов».
## Счёт смен, книга хозяйства и счёт «за смену» у мест стоят: смены на бумаге — не смены игры.
## Считает тот, кто считает мир (одиночная игра, хост).
##
## Счёт идёт при загрузке, одним куском, поэтому он дешёвый: место ищет дерево только среди
## растений в своей досягаемости (Workplace.paper_reach); сундуки рядом, длины дорог и водоёмы
## удочек помнятся на весь счёт (paper_chests, paper_roads, Fishery.paper_bodies); копилка места
## выбирается один раз; место, которому нечего делать, спрашивают снова, только когда дело может
## появиться (_wait). Замер — tools/away_shot.gd --farms=8.

## Шаг счёта световой части смены, секунд (ходка корзины — BASKET_EVERY и секунда передышки).
const STEP: float = 6.0
## Сколько ходок место начинает за один шаг, не больше (страховка: ходка не короче полсекунды).
const TRIPS_PER_STEP: int = 4

## Места с работником, что работают на бумаге: удочки первыми (улов кормит остальных), дальше —
## слева направо, сверху вниз. Порядок один при каждом счёте.
var crew: Array = []
## Растения в досягаемости корзин и пеньков (номера в World.plants): плоды на них растут по
## шагам — их собирают; остальным миром занимается Away, разом.
var plants: PackedInt32Array = PackedInt32Array()
## Итог: смен отработано и простояно без рыбки (в сумме по работникам), рыбок ушло на зарплату,
## рыбок принесли рыбаки, ходок сделано.
var shifts: int = 0
var idle: int = 0
var pay: int = 0
var caught: int = 0
var trips: int = 0
## То же по хозяевам мест: uid → {"caught", "pay", "shifts", "idle"}. По нему ярмарка закрывает смены,
## пропущенные в другом краю (NeighborFair.catch_up), а итог для игрока не считает соседей.
var by: Dictionary = {}
## Сколько раз места спрашивали, есть ли дело (мера цены счёта: каждый вопрос — поиск).
var asks: int = 0

## По местам: когда освободится (секунды световой части), взял ли рыбку за эту смену, было ли
## дело без рыбки, ждал ли дела; копилка места; улов рыбаков на миг последней неудачи с рыбкой.
var _ready: PackedFloat32Array = PackedFloat32Array()
var _paid: PackedByteArray = PackedByteArray()
var _hungry: PackedByteArray = PackedByteArray()
var _waited: PackedByteArray = PackedByteArray()
var _pails: Array = []
var _hungry_at: PackedInt32Array = PackedInt32Array()
## По местам: сколько ходок и выплат было в хозяйстве, когда место встало по причине, которую
## снимет только чужая ходка (сундук полон, нет припасов, заказ выполнен); −1 — ждёт времени.
var _stuck_at: PackedInt32Array = PackedInt32Array()
var _moved0: Array = []
var _chests0: Dictionary = {}
## Ящики заказа мира: перед каждым шагом они дописывают строки на припас мастерам рядом
## (OrderBox.derive, ADR-007, этап 3) — как в игре раз в секунду.
var _boxes: Array = []
## Норы с ручным червём, слева направо, сверху вниз. По норам: когда червь освободится или
## вернётся (секунды отдыха мира с его начала), ждал ли он дела, сколько дел было в хозяйстве,
## когда он встал (−1 — не стоит); сколько рейсов и какой уровень были до счёта.
var pets: Array = []
var _pet_ready: PackedFloat32Array = PackedFloat32Array()
var _pet_waited: PackedByteArray = PackedByteArray()
var _pet_stuck: PackedInt32Array = PackedInt32Array()
var _pet_was: Array = []
## Сколько рейсов сделали черви за счёт и сколько секунд отдыха мира прошло.
var worm_trips: int = 0
var _clock: float = 0.0
## По растениям хозяйства (тот же порядок, что plants): узел, предел плодов, секунд на плод и
## секунд до взрослого — чтобы шаг роста был арифметикой, без поиска вида растения.
var _nodes: Array[Plant] = []
var _max: PackedInt32Array = PackedInt32Array()
var _period: PackedFloat32Array = PackedFloat32Array()
var _grow: PackedFloat32Array = PackedFloat32Array()


## Работает ли место на бумаге: есть работник, и это не сторож, не продавец и не носильщик
## (его ходки по всей зоне копилки на бумаге не считаются: пока хозяина нет, он отдыхает).
static func works(m) -> bool:
	var w: Workplace = m as Workplace
	return w != null and is_instance_valid(w) and not w.is_queued_for_deletion() and w.worker > 0 \
			and not (w is WorkGuard) and not (w is WorkSeller) and not (w is WorkCarrier)


static func crew_of_world() -> Array:
	var out: Array = []
	for m in Workers.places():
		if works(m):
			out.append(m)
	out.sort_custom(_first)
	return out


## Без Снежка и Ириски: что пауза обещает хозяину.
static func own_crew() -> Array:
	return crew_of_world().filter(func(w) -> bool: return not _bot(w))


static func _first(a: Workplace, b: Workplace) -> bool:
	var rod_a: bool = a is WorkRod
	var rod_b: bool = b is WorkRod
	if rod_a != rod_b:
		return rod_a
	return a.cell.x < b.cell.x or (a.cell.x == b.cell.x and a.cell.y < b.cell.y)


## Норы мира, в которых живёт ручной червь, — в одном порядке при каждом счёте.
static func pets_of_world() -> Array:
	var out: Array = []
	for b in WormPets.burrows():
		var home: WormBurrow = b as WormBurrow
		if home != null and is_instance_valid(home) and not home.is_queued_for_deletion() and home.has_worm:
			out.append(home)
	out.sort_custom(func(a: WormBurrow, b: WormBurrow) -> bool:
		return a.cell.x < b.cell.x or (a.cell.x == b.cell.x and a.cell.y < b.cell.y))
	return out


## Сколько чего лежит во всех сундуках мира, кроме дворов соседей по ярмарке: {предмет: число}. Ящики
## заказа и запроса — тоже сундуки.
static func chest_totals() -> Dictionary:
	var out: Dictionary = {}
	var seen: Dictionary = {}
	for m in World.machines.values():
		if not (m is Chest) or not is_instance_valid(m) or seen.has(m.get_instance_id()) \
				or Game.fair.sites.site_at(m.cell) != 0:
			continue
		seen[m.get_instance_id()] = true
		for s in (m as Chest).slots:
			if not s.is_empty():
				out[int(s.id)] = int(out.get(int(s.id), 0)) + int(s.count)
	return out


static func _forget() -> void:
	Workplace.paper_roads.clear()
	Workplace.paper_chests.clear()
	Workplace.paper_reach.clear()
	Fishery.paper_bodies.clear()
	WormBurrow.paper_links.clear()


## Начало счёта: кто работает, что лежит в сундуках, какие растения у хозяйства под рукой.
func begin() -> void:
	_forget()
	crew = crew_of_world()
	var n: int = crew.size()
	_ready.resize(n)
	_paid.resize(n)
	_hungry.resize(n)
	_waited.resize(n)
	_hungry_at.resize(n)
	_stuck_at.resize(n)
	_pails = []
	_moved0 = []
	for w in crew:
		# Ходку, которую застал счёт (так бывает только в живом мире: после загрузки места
		# стоят), доводим до конца — ноша не пропадает; припасы прерванной работы мастера —
		# обратно в сундук.
		if w.state == Workplace.St.WORK:
			if not w._mid:
				w._midway()
			w._finish_trip()
		if w.has_method("return_taken"):
			w.call("return_taken")
		w._settle()
		_moved0.append([w.moved, w.moved_day])
		w.moved = 0
		# Копилка места: зоны за счёт не меняются. Какая из копилок зоны — неважно: рыбку
		# берут из любой копилки хозяина, где она есть (FishPail.pay).
		_pails.append(w.linked_pail())
		if w is WorkBasket or w is WorkLumber:
			Workplace.paper_reach[w.get_instance_id()] = PackedInt32Array()
	begin_pets(pets_of_world())
	_chests0 = chest_totals() if n + pets.size() > 0 else {}
	_boxes = []
	for m in World.machines.values():
		if m is OrderBox and is_instance_valid(m) and not m.is_queued_for_deletion():
			_boxes.append(m)
	plants = PackedInt32Array()
	planted(0)


## Начало счёта червей list (pets_of_world): рейс, начатый до выхода из игры, доходит — червю
## осталось столько, сколько осталось. Без работников этот счёт ведёт репетиция зова закрытой
## игры (CallDeeds.worms): те же рейсы, что пойдут на бумаге, только заранее.
func begin_pets(list: Array) -> void:
	pets = list
	var m: int = pets.size()
	_pet_ready.resize(m)
	_pet_waited.resize(m)
	_pet_stuck.resize(m)
	_pet_was = []
	for j in m:
		var home: WormBurrow = pets[j]
		_pet_ready[j] = maxf(0.0, home._timer) if home.state == WormBurrow.St.AWAY else 0.0
		_pet_waited[j] = 0
		_pet_stuck[j] = -1
		_pet_was.append([home.trips, home.level()])
	_clock = 0.0


## Растения с номера from и дальше, до которых дотянутся корзины и пеньки, — под счёт по шагам
## (после рассвета на бумаге: вырос росток у корзины — он тоже под рукой).
func planted(from: int) -> void:
	var spots: Array = []
	for w in crew:
		if w is WorkBasket:
			spots.append([w, Balance.BASKET_REACH])
		elif w is WorkLumber:
			spots.append([w, Balance.LUMBER_REACH])
	if spots.is_empty():
		return
	Game._ensure_flora()
	for i in range(from, World.plants.size()):
		var pl: Plant = World.plants[i] if is_instance_valid(World.plants[i]) else null
		if pl == null:
			continue
		var c: Vector2i = World.world_to_cell(pl.global_position)
		var near: bool = false
		for s in spots:
			var w: Workplace = s[0]
			var d: Vector2i = c - w.cell
			if absi(d.x) <= int(s[1]) and absi(d.y) <= int(s[1]):
				# Список из словаря — копия: дописываем и кладём обратно.
				var ids: PackedInt32Array = Workplace.paper_reach[w.get_instance_id()]
				ids.append(i)
				Workplace.paper_reach[w.get_instance_id()] = ids
				near = true
		if not near:
			continue
		var info: Dictionary = Plant.info(pl.kind)
		plants.append(i)
		_nodes.append(pl)
		_max.append(int(info["max"]))
		_period.append(maxf(0.01, float(info["regrow"]) / WorldPack.regrow()))
		_grow.append(float(info["grow"]))


## Прошло dt секунд: плоды на растениях хозяйства. Закон тот же, что в игре (Game._tick_flora):
## плод раз в regrow секунд на взрослом растении, не больше предела; только за любой срок.
func grow(dt: float) -> void:
	var now: float = Game.game_time
	var flora: Array = Game.flora
	var timers: PackedFloat32Array = Game._flora_t
	for k in plants.size():
		var i: int = plants[k]
		var room: int = _max[k] - int(flora[i])
		if room <= 0:
			continue
		var p: Plant = _nodes[k]
		if not p.alive or (p.born >= 0.0 and now - p.born < _grow[k]):
			continue
		var t: float = timers[i] + dt
		var add: int = mini(room, int(floor(t / _period[k])))
		if add > 0:
			flora[i] = int(flora[i]) + add
			t = 0.0 if add >= room else t - float(add) * _period[k]
		timers[i] = t
	Game._flora_t = timers


## Сколько дел сделано в хозяйстве за счёт: ходки работников, выплаты и рейсы червей. Кто встал
## по причине, которую снимет только чужое дело, ждёт, пока это число не изменится.
func _acts() -> int:
	return trips + pay + worm_trips


## Сколько событий червя (ушёл, вернулся) разбирается за один проход, не больше (страховка).
const PET_EVENTS: int = 64


## Прошло dt секунд отдыха мира: черви. Рейс — теми же шагами, что в игре: _try_leave (выбрал
## груз, съел лакомство, ушёл) и через время рейса — _come_back (груз в ящик, отдых PET_REST).
## Черви не спят ночью — как при игроке. Не ушёл (голоден, ящик полон, груза хватает) — ждёт,
## пока в хозяйстве что-то не изменится.
func pets_pass(dt: float) -> void:
	var until: float = _clock + dt
	for j in pets.size():
		var home: WormBurrow = pets[j]
		if not is_instance_valid(home) or not home.has_worm:
			continue
		var events: int = 0
		while _pet_ready[j] <= until and events < PET_EVENTS:
			events += 1
			if home.state == WormBurrow.St.AWAY:
				home._come_back()
				worm_trips += 1
				_pet_ready[j] += Balance.PET_REST
				continue
			if _pet_stuck[j] >= 0 and _pet_stuck[j] == _acts():
				break
			var feeder: WormFeeder = home.linked_feeder()
			if feeder != null and feeder.stock.is_empty():
				feeder.paper_refill()
			home._try_leave()
			if home.state != WormBurrow.St.AWAY:
				_pet_waited[j] = 1
				_pet_stuck[j] = _acts()
				break
			# Ждал дела — ушёл с началом этого прохода; иначе — как только отдохнул.
			var start: float = _clock if _pet_waited[j] == 1 else _pet_ready[j]
			_pet_waited[j] = 0
			_pet_stuck[j] = -1
			_pet_ready[j] = start + home._trip
	_clock = until


## Рассвет смены на бумаге: за новую смену ещё никто не получил, все свободны.
func dawn() -> void:
	_ready.fill(0.0)
	_paid.fill(0)
	_hungry.fill(0)
	_waited.fill(0)
	_hungry_at.fill(-1)
	_stuck_at.fill(-1)


## Световая часть смены дошла до секунды t: кто свободен — берётся за следующую ходку. Ходка
## делается разом в миг, когда началась; место занято, пока она шла бы в игре, и секунду после.
func work(t: float) -> void:
	OrderBox.derive_all(_boxes)
	for j in crew.size():
		var w: Workplace = crew[j]
		# Место вне зон копилок рыбку взять не может — оно и при игроке стоит (подпись над
		# котиком говорит почему); в итог как «кончились рыбки» не идёт.
		if not is_instance_valid(w) or w.worker <= 0 or _ready[j] > t or _pails[j] == null:
			continue
		# Встал по причине, которую снимет только чужая ходка, — а ходок с тех пор не было.
		if _stuck_at[j] >= 0 and _stuck_at[j] == trips + pay:
			continue
		if _paid[j] == 0:
			# Рыбки не было — и улова с тех пор не прибавилось: в копилку заглядывать незачем.
			if _hungry[j] == 1 and _hungry_at[j] == caught:
				continue
			# Рыбку за смену берёт тот, кому есть что делать.
			asks += 1
			var why: int = Workplace.Why.STOP if w.paper_stop() else w.work_why()
			if why != Workplace.Why.NONE:
				_wait(j, w, why, t)
				continue
			if not _take_pay(j):
				_hungry[j] = 1
				_hungry_at[j] = caught
				continue
			_paid[j] = 1
			_hungry[j] = 0
			_ready[j] = maxf(_ready[j], t - STEP)
		var tries: int = 0
		while _ready[j] <= t and tries < TRIPS_PER_STEP:
			tries += 1
			var before: int = w.moved
			asks += 1
			if w.paper_stop():
				_wait(j, w, Workplace.Why.STOP, t)
				break
			w._start_trip()
			if w.state != Workplace.St.WORK:
				_wait(j, w, w.why, t)
				break
			w._midway()
			w._finish_trip()
			w._go(Workplace.St.IDLE, Workplace.Why.NONE)
			trips += 1
			if w is WorkRod:
				var got: int = maxi(0, w.moved - before)
				caught += got
				_note(w, "caught", got)
			# Ждал дела — ходка началась в этом шаге; иначе — как только освободился.
			var start: float = t if _waited[j] == 1 else _ready[j]
			_waited[j] = 0
			_ready[j] = start + w._trip + 1.0


## Место j встало в секунду t смены: дела нет по причине why. Плоды, деревья и рыба приходят
## со временем — такое место спросят снова, когда дело может появиться (Workplace.paper_wait;
## не знает — на следующем шаге). Остальное (сундук полон, нечего везти, нет припасов, заказ
## выполнен) меняют только чужие ходки и выплаты — до них место не тревожат.
func _wait(j: int, w: Workplace, why: int, t: float) -> void:
	_waited[j] = 1
	# Удочка под красным лучом датчика «ПУСТО» ждёт, пока рыба подрастёт, — тоже время.
	var by_time: bool = (why == Workplace.Why.NOTHING and (w is WorkBasket or w is WorkLumber or w is WorkRod)) \
			or (why == Workplace.Why.STOP and w is WorkRod)
	_stuck_at[j] = -1 if by_time else trips + pay
	if by_time:
		_ready[j] = maxf(_ready[j], t + w.paper_wait() - 0.01)


func _take_pay(j: int) -> bool:
	var pail: FishPail = _pails[j] if is_instance_valid(_pails[j]) else null
	if pail == null \
			or not FishPail.pay(pail, (crew[j] as Workplace).owner_uid, Balance.WORKER_PAY):
		return false
	pay += Balance.WORKER_PAY
	_note(crew[j], "pay", Balance.WORKER_PAY)
	return true


func _note(w: Workplace, what: String, n: int) -> void:
	var mine: Dictionary = by.get_or_add(w.owner_uid, {"caught": 0, "pay": 0, "shifts": 0, "idle": 0})
	mine[what] += n


## Место соседа по ярмарке: Снежок и Ириска работают и на бумаге, но в итог игрока не идут.
static func _bot(w) -> bool:
	return Game.NeighborFair.Sites.bot_id(int(w.owner_uid)) != 0


## Закат смены на бумаге: кто отработал, кто простоял без рыбки.
func dusk() -> void:
	for j in crew.size():
		if _paid[j] == 1:
			shifts += 1
			_note(crew[j], "shifts", 1)
		elif _hungry[j] == 1:
			idle += 1
			_note(crew[j], "idle", 1)


## Конец счёта: места — как после загрузки, счёт «за смену» — прежний. Числа итога — без соседей по
## ярмарке, by — по всем хозяевам. Итог:
## {"crew": работников, "shifts", "idle", "pay", "caught", "trips", "asks",
##  "goods": {предмет: на сколько больше стало в сундуках},
##  на чём хозяйство встало: "full" — сундуки у кого-то полны, "pail_full" — копилки полны
##  (рыбакам некуда класть), "done" — заказ в ящике набран, "short" — чего не хватило мастеру
##  (предмет; NONE — хватило);
##  "worm_trips": рейсов червей, "worms": по червю — {"name", "trips": рейсов за счёт, "grew":
##  подрос ли, "why": на чём встал (WormBurrow.Why; NONE — в рейсе или отдыхает)}}.
## Пусто — ни работников, ни червей.
func end() -> Dictionary:
	if crew.is_empty() and pets.is_empty():
		_forget()
		return {}
	# Черви: кто в рейсе — дойдёт уже в игре (осталось столько, сколько осталось); кто встал —
	# скажет об этом хозяину сам, когда тот вернётся (на бумаге нора молчала).
	var worms: Array = []
	for j in pets.size():
		var home: WormBurrow = pets[j]
		if not is_instance_valid(home) or not home.has_worm:
			continue
		if home.state == WormBurrow.St.AWAY:
			home._timer = clampf(_pet_ready[j] - _clock, 0.1, maxf(0.1, home._trip))
			home.progress = clampf(1.0 - home._timer / maxf(1.0, home._trip), 0.0, 1.0)
		else:
			home._timer = 1.0
		home._hungry_said = false
		home._gear_said = -1
		home.queue_redraw()
		worms.append({"name": home.worm_name(), "trips": home.trips - int(_pet_was[j][0]),
				"grew": home.level() > int(_pet_was[j][1]),
				"why": home.why if home.state != WormBurrow.St.AWAY else WormBurrow.Why.NONE})
	var full: bool = false
	var pail_full: bool = false
	var done: bool = false
	var short: int = IDs.I.NONE
	for j in crew.size():
		var w: Workplace = crew[j]
		if not is_instance_valid(w):
			continue
		# На чём место встало к возвращению хозяина — это и есть его «зов».
		match Workplace.Why.NONE if _bot(w) else Workplace.Why.STOP if w.paper_stop() else w.work_why():
			Workplace.Why.CHEST_FULL:
				if w is WorkRod:
					pail_full = true
				else:
					full = true
			Workplace.Why.DONE:
				done = true
			Workplace.Why.NOTHING:
				if w is WorkBench and short == IDs.I.NONE:
					short = (w as WorkBench).missing
		w.moved = int(_moved0[j][0])
		w.moved_day = int(_moved0[j][1])
		w._settle()
	_forget()
	var goods: Dictionary = {}
	var now: Dictionary = chest_totals()
	for id in now.keys():
		var more: int = int(now[id]) - int(_chests0.get(id, 0))
		if more > 0:
			goods[int(id)] = more
	var total: Dictionary = {"caught": caught, "pay": pay, "shifts": shifts, "idle": idle}
	for owner in by:
		if Game.NeighborFair.Sites.bot_id(owner) != 0:
			for what in total:
				total[what] -= int(by[owner][what])
	var own: int = crew.filter(func(w) -> bool: return is_instance_valid(w) and not _bot(w)).size()
	return {"crew": own, "shifts": total["shifts"], "idle": total["idle"],
			"pay": total["pay"], "caught": total["caught"], "trips": trips, "by": by,
			"asks": asks, "goods": goods, "full": full, "pail_full": pail_full, "done": done, "short": short,
			"worms": worms, "worm_trips": worm_trips}
