class_name WorkCarrier
extends Workplace
## Место носильщика у ящика заказа (ADR-007, этап 2; docs/workers.md § 3). Ящик хочет «стекло:
## 10», а стекло лежит в сундуке на другом конце хозяйства — носильщик идёт туда по дороге
## (WorkerPath), берёт не больше нехватки и CARRIER_LOAD штук и несёт в ящик. «Рядом» у него —
## не шесть клеток, а вся зона копилки, в которой стоит ящик (FishPail.zone): сеть хозяйства уже
## течёт по клеткам и рисуется по наведению. Время — по дороге: чем дальше сундук, тем дольше
## ходка.
##
## Это не постройка: место держит сам ящик (OrderBox.carrier), в World.machines его нет, а в
## рабочие места мира его добавляет Workers.places() — как продавца при прилавке (WorkSeller).
## Хозяин, клетка и запись сети — ящика.
##
## Откуда носит: сундуки и ящики червя хозяина ящика (и ничьи) в зоне его копилки. Не носит из
## ящиков заказа (это заказы хозяина), из сундуков с замочком (Chest.stash), из сундука соседа по
## миру и из чужих сундуков — длинная рука носильщика не тянется к соседу по хозяйству. Пока
## несёт, обещал ящику (OrderBox.promise): второй носильщик и мастер за то же не берутся.

## Запись носильщика в хвосте ящика: состояние u8 (как у Workplace) · работник u8 · куда идёт
## dx, dy i8 · принёс за смену u8 · доля ходки u8.
const NET_CARRIER: int = 6
## Свёрток в лапах на обратной дороге (у клиента; хост знает саму вещь).
const C_PARCEL: Color = Color("#D8A66C")
## План ходки помнится столько кадров: о деле спрашивают и подсказка, и общий счёт работников.
const PLAN_KEEP: int = 30

## Ящик, при котором стоит носильщик.
var box: OrderBox = null
## Ходка: откуда несёт (клетка сундука), что, сколько обещано ящику и сколько в лапах.
var _src: Vector2i = Vector2i.ZERO
var _carry_id: int = IDs.I.NONE
var _promised_n: int = 0
var _carry_n: int = 0
var _plan_frame: int = -1000
var _plan_cache: Dictionary = {}


func _init() -> void:
	kind = "Carrier"


func job_key() -> String:
	return "носит заказ в ящик"   # i18n: таблица


func place_key() -> String:
	return "ящик заказа"   # i18n: таблица


## Носильщику нужен ящик хозяина с заказом.
func open_for_hire() -> bool:
	return box != null and is_instance_valid(box) and not box.is_queued_for_deletion() and box.owner_uid >= 0 \
			and box.order_count() > 0


## Хозяин и клетка — ящика.
func follow_box() -> void:
	if box == null:
		return
	cell = box.cell
	owner_uid = box.owner_uid


func owned_by(uid: int) -> bool:
	return box != null and box.owned_by(uid)


func is_owner(hero) -> bool:
	if box == null or box.owner_uid < 0:
		return false
	owner_uid = box.owner_uid
	return box.owner_uid == WormPets.uid_of(hero) or (box.owner_uid == 0 and WormPets.is_local(hero))


func mine(hero) -> bool:
	return box != null and box.mine(hero)


func _process(delta: float) -> void:
	follow_box()
	super(delta)


# ------------------------------------------------------------------ ДЕЛО

## Носильщику сундук рядом не нужен: сундуки — по всей зоне копилки.
func setup_word() -> String:
	return ""


func work_why() -> int:
	return int(_plan()["why"])


## Что нести: {why, id, n, src}. Нехватка ящика — по порядку ячеек ряда (OrderBox.wants: без
## того, что уже несут и делают); откуда — ближний по дороге сундук зоны, где такая вещь есть.
## DONE — все заказы набраны; NOTHING — не хватает того, чего в зоне нет.
func _plan() -> Dictionary:
	var frame: int = Engine.get_physics_frames()
	if frame >= _plan_frame and frame - _plan_frame < PLAN_KEEP:
		return _plan_cache
	_plan_frame = frame
	_plan_cache = _make_plan()
	return _plan_cache


func _make_plan() -> Dictionary:
	if not open_for_hire():
		return {"why": Why.NOTHING}
	var pail: FishPail = linked_pail()
	if pail == null:
		return {"why": Why.NOTHING}
	var wanted: bool = false
	var stores: Array = []
	for k in OrderBox.ROWS:
		var id: int = box.want_id[k]
		if id == IDs.I.NONE:
			continue
		var need: int = box.wants(id)
		if need <= 0:
			continue
		wanted = true
		if stores.is_empty():
			stores = sources(pail)
		for src in stores:
			var have: int = Stall.chest_count(src, id)
			if have > 0:
				return {"why": Why.NONE, "id": id, "n": mini(mini(need, have), Balance.CARRIER_LOAD), "src": src}
	return {"why": Why.NOTHING if wanted else Why.DONE}


## Сундуки и ящики червя зоны копилки pail, откуда носильщик берёт: хозяина ящика и ничьи, без
## ящиков заказа, сундуков с замочком, сундуков соседа и запертых (NetLapse). Ближние по шагам
## зоны — первыми (равные — слева направо, сверху вниз: порядок один у всех).
func sources(pail: FishPail) -> Array:
	var zone: Dictionary = pail.zone()
	var found: Array = []
	for m in World.machines.values():
		if m == null or not is_instance_valid(m) or m.is_queued_for_deletion() or not (m is Chest) or m == box:
			continue
		var ch: Chest = m
		if ch is OrderBox or ch.stash or ch.neighbour() != null or not zone.has(ch.cell):
			continue
		if ch.owner_uid >= 0 and ch.owner_uid != box.owner_uid:
			continue
		if NetLapse.locked_for(ch, self):
			continue
		found.append([int(zone[ch.cell]), ch])
	found.sort_custom(func(a, b) -> bool:
		if int(a[0]) != int(b[0]):
			return int(a[0]) < int(b[0])
		var ca: Vector2i = a[1].cell
		var cb: Vector2i = b[1].cell
		return ca.x < cb.x or (ca.x == cb.x and ca.y < cb.y))
	var out: Array = []
	for e in found:
		out.append(e[1])
	return out


func _start_trip() -> void:
	_plan_frame = -1000
	var plan: Dictionary = _plan()
	if int(plan["why"]) != Why.NONE:
		_go(St.IDLE, int(plan["why"]))
		return
	var src: Chest = plan["src"]
	_src = src.cell
	_carry_id = int(plan["id"])
	_promised_n = int(plan["n"])
	_carry_n = 0
	box.promise(_carry_id, _promised_n)
	trip_cells = _src - cell
	# Ходка — по дороге туда и обратно (WorkerPath): чем дальше сундук, тем дольше.
	var road: int = path_cells()
	var cells_away: int = road if road > 0 else absi(trip_cells.x) + absi(trip_cells.y)
	_leave(Balance.CARRIER_BASE + Balance.CARRIER_PER_CELL * float(cells_away))


## У сундука: взять, сколько обещано (или сколько там осталось).
func _midway() -> void:
	var src = World.machines.get(_src)
	if src is Chest and is_instance_valid(src) and not (src as Chest).is_queued_for_deletion():
		var have: int = mini(_promised_n, Stall.chest_count(src, _carry_id))
		if have > 0:
			WorkBench._take_from(src, _carry_id, have)
			InvOps.chest_changed(src)
			_carry_n = have
			_sound("pickup", -14.0, 0.95)
	# Не хватило — недонесённое ящику больше не обещано.
	if _carry_n < _promised_n:
		box.unpromise(_carry_id, _promised_n - _carry_n)
		_promised_n = _carry_n


## Дома: в ящик — сколько он ещё ждёт; лишнее (заказ сняли, пока нёс) — в сундуки рядом, не
## влезло — на землю у ящика.
func _finish_trip() -> void:
	if _promised_n > 0 and box != null and is_instance_valid(box):
		box.unpromise(_carry_id, _promised_n)
	_promised_n = 0
	if _carry_n <= 0:
		trip_cells = Vector2i.ZERO
		return
	var left: int = _carry_n
	if box != null and is_instance_valid(box) and not box.is_queued_for_deletion():
		left = box.put(_carry_id, _carry_n)
		InvOps.chest_changed(box)
	_count(_carry_n - left)
	if left > 0:
		left = stow_near(_carry_id, left)
	if left > 0:
		put_out(_carry_id, left, global_position + Vector2(0.0, -6.0))
	_carry_n = 0
	_carry_id = IDs.I.NONE
	_sound("place", -14.0, 1.1)


## Работу прервали (ночь, нет рыбки за смену): обещанное ящику снято, а то, что в лапах, — на
## землю у ящика (до сундука он так и не дошёл).
func _go(s: int, w: int) -> void:
	if state == St.WORK and s != St.WORK:
		_drop_carry()
	super(s, w)


func _drop_carry() -> void:
	if _promised_n > 0 and box != null and is_instance_valid(box):
		box.unpromise(_carry_id, _promised_n)
	_promised_n = 0
	if _carry_n > 0 and Net.is_authority():
		put_out(_carry_id, _carry_n, global_position + Vector2(0.0, -6.0))
	_carry_n = 0


## Знак приказа — на крышке ящика: над ней табличка заказа, слева — замочек.
func order_at() -> Vector2:
	return Vector2(2.0, -6.0)


# ------------------------------------------------------------------ СТРОКИ

func _why_word() -> String:
	match why:
		Why.NOTHING:
			return Tr.word("ждёт: в зоне копилки этого нет")
	return super()


func _work_word() -> String:
	return Tr.pack("носит: %s", [Tr.word(DB.item_name(_carry_id), true)]) if _carry_id != IDs.I.NONE \
			and Net.is_authority() else Tr.word("носит заказ")


func count_text() -> String:
	return tr("принёс за смену %d") % moved if moved > 0 else ""


func why_short() -> String:
	if state == St.IDLE and why == Why.NOTHING:
		return tr("нечего нести")
	return super()


## Доли простоя у носильщика нет: его запись едет в хвосте ящика, где этого байта нет.
func idle_share() -> int:
	return -1


# ------------------------------------------------------------------ РИСУНОК

func _draw() -> void:
	if worker <= 0 or box == null or box.has_meta("icon"):
		return
	# У ящика — на стоянке; в ходке — на дороге к сундуку и обратно, назад — со свёртком.
	var spot: Dictionary = worker_spot()
	var at: Vector2 = spot["at"]
	if in_wall(at):
		_draw_smoke(at)
		return
	var cargo: Color = Color(0, 0, 0, 0)
	if state == St.WORK and _returning():
		cargo = DB.item_color(_carry_id) if _carry_id != IDs.I.NONE and Net.is_authority() else C_PARCEL
	_draw_worker(at, int(spot["face"]), cargo)


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ

## Работник носильщика — в сохранение ящика ({} — место свободно). Ходка в сохранение не идёт:
## взятое ещё в сундуке, обещание снимется само.
func carrier_save() -> Dictionary:
	if worker <= 0:
		return {}
	return {"name": worker - 1, "paid": paid_day, "moved": moved, "day": moved_day, "skill": skill}


func carrier_load(w) -> void:
	if w is Dictionary and not (w as Dictionary).is_empty():
		worker = posmod(int(w.get("name", 0)), Workers.NAMES.size()) + 1
		paid_day = int(w.get("paid", -1))
		moved = clampi(int(w.get("moved", 0)), 0, 9999)
		moved_day = int(w.get("day", -1))
		_set_skill(int(w.get("skill", 0)))
		state = St.IDLE
	else:
		worker = 0
		skill = 0
		state = St.EMPTY
	why = Why.NONE
	trip_cells = Vector2i.ZERO
	_carry_n = 0
	_promised_n = 0
	queue_redraw()


## Запись носильщика в хвост ящика (NET_CARRIER байт с места o).
func carrier_net(b: PackedByteArray, o: int) -> void:
	b[o] = (state & 7) | ((why & 15) << 3) | (0x80 if _pet_t > 0.4 else 0)
	b[o + 1] = _net_worker()
	b.encode_s8(o + 2, clampi(trip_cells.x, -127, 127))
	b.encode_s8(o + 3, clampi(trip_cells.y, -127, 127))
	b[o + 4] = mini(moved, 255)
	b[o + 5] = MachineBase.net_u8(progress)


func carrier_apply(b: PackedByteArray, o: int) -> void:
	var st: int = clampi(b[o] & 7, St.EMPTY, St.COME)
	if st != state:
		_path_for = Vector2i(9999, 9999)   # новая ходка — дорога считается заново
	state = st
	why = clampi((b[o] >> 3) & 15, Why.NONE, Why.STOP)
	_read_net_worker(int(b[o + 1]))
	trip_cells = Vector2i(b.decode_s8(o + 2), b.decode_s8(o + 3))
	moved = int(b[o + 4])
	progress = float(b[o + 5]) / 255.0
	if (b[o] & 0x80) != 0 and _pet_t <= 0.0:
		_pet_t = 1.4
	follow_box()
	queue_redraw()
