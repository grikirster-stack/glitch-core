class_name WorkSeller
extends Workplace
## Место продавца за прилавком (docs/workers.md § 8): пришёл покупатель — работник хозяина
## встаёт за прилавок и отдаёт заказ из сундука рядом. С продавцом прилавок работает и без
## хозяина поблизости («котики, которых расколдовали, могут же стоять за прилавком — когда к
## ним приходят клиенты», владелец, декабрь 2026).
##
## Это не постройка: место держит сам прилавок (Stall.seller), в World.machines его нет, а в
## рабочие места мира его добавляет Workers.places(). Поэтому всё, что умеет работник, тут
## то же самое: рыбка за смену из копилки рядом, сон ночью, дорога к месту (WorkerPath),
## подпись над головой, переход туда, где есть дело, — покупателей нет, а у корзины плоды
## поспели, и продавец уходит к корзине; пришёл покупатель — свободный работник возвращается.
##
## Хозяин, клетка и запись сети — прилавка: место повторяет их за ним.

## Запись продавца в хвосте прилавка: состояние u8 (как у Workplace) · работник u8 · откуда
## идёт dx, dy i8 · обслужил за смену u8 · доля ходки u8.
const NET_SELLER: int = 6

## Продавец стоит в стольких px от середины прилавка.
const STAND_PX: float = 24.0
## Свёрток в лапках продавца у клиента (хост знает сам товар).
const C_PARCEL: Color = Color("#D8A66C")

## Прилавок, за которым стоит продавец.
var stall: Stall = null
## Кого он обслуживает сейчас (запись очереди прилавка).
var _serving: Dictionary = {}


func _init() -> void:
	kind = "Seller"
	# Продавец — за прилавком: стойку рисует прилавок, поверх него.
	show_behind_parent = true


func job_key() -> String:
	return "стоит за прилавком"   # i18n: таблица


func place_key() -> String:
	return "прилавок"   # i18n: таблица


## У запасного и ничейного прилавка стоять незачем.
func open_for_hire() -> bool:
	return stall != null and stall.owner_uid >= 0 and not stall._destroyed \
			and stall.why != Stall.Why.SPARE and stall.why != Stall.Why.NOBODY


## Хозяин и клетка — прилавка.
func follow_stall() -> void:
	if stall == null:
		return
	cell = stall.cell
	owner_uid = stall.owner_uid
	owner_nick = stall.owner_nick


func owned_by(uid: int) -> bool:
	return stall != null and stall.owned_by(uid)


func is_owner(hero) -> bool:
	if stall == null:
		return false
	var yes: bool = stall.is_owner(hero)
	owner_uid = stall.owner_uid
	return yes


func mine(hero) -> bool:
	return stall != null and stall.mine(hero)


func _process(delta: float) -> void:
	follow_stall()
	super(delta)


## Дело есть, когда у прилавка покупатель (ждёт или подходит), а его заказ лежит в сундуке
## рядом. Покупателей нет — «ждёт покупателей»; заказа в сундуках нет — «нет товара».
func work_why() -> int:
	if not open_for_hire():
		return Why.NOTHING
	if not stall.servable(true).is_empty():
		return Why.NONE
	return Why.NOTHING if stall.waiting().is_empty() else Why.NO_SOURCE


## Хозяин далеко, а покупатель ждёт: отдать заказ может только продавец, и терпение идёт — место
## зовёт ближнего работника сразу. В общей очереди оно ждало, пока станет самым заждавшимся из
## всех свободных мест, и на большом хозяйстве покупатель уходил раньше (стенд farm_factory:
## прилавок с покупателем стоял без продавца 37–39 % светового дня, на заводе из четырёх
## работников ушли 6 покупателей из 43). Хозяин рядом — покупатель возьмёт из сундука сам:
## занятого работника от дела не отрывают.
## Зелёный луч (told_call) зовёт продавца и при хозяине: проданное им идёт в копилку и в зачёт ярмарки.
func urgent() -> bool:
	return stall != null and (stall.remote or told_call())


## Красный луч закрывает прилавок для новых покупателей (Stall.Why.CLOSED), но тех, кто уже пришёл,
## продавец обслужит: стоять при очереди он не станет.
func told_stop() -> bool:
	return super() and stall != null and stall.waiting().is_empty()


## Ночью покупатели спят — ночной смены за прилавком нет.
func told_night() -> bool:
	return false


## Знак приказа — на стойке, под товаром: выше — навес, звёзды и облачка заказов.
func order_at() -> Vector2:
	return Vector2(1.0, 1.0)


func _start_trip() -> void:
	var w: int = work_why()
	if w != Why.NONE:
		_go(St.IDLE, w)
		return
	var c: Dictionary = stall.servable(false)
	if c.is_empty():
		# Покупатель ещё подходит: продавец ждёт его за прилавком.
		_go(St.IDLE, Why.NONE)
		_timer = 0.25
		return
	_serving = c
	trip_cells = Vector2i.ZERO
	_leave(Balance.STALL_SELLER_SERVE)


## Отдал заказ: товар из сундука, рыбки хозяину, сердечко прилавку.
func _finish_trip() -> void:
	if stall != null and stall.seller_sell(_serving):
		_count(1)
	_serving = {}


func _why_word() -> String:
	match why:
		Why.NOTHING:
			return Tr.word("ждёт покупателей")
		Why.NO_SOURCE:
			return Tr.word("ждёт: в сундуке нет товара")
	return super()


func _work_word() -> String:
	return Tr.word("продаёт")


func count_text() -> String:
	return tr("продал за смену %d") % moved if moved > 0 else ""


## Доли простоя у продавца нет: ждать покупателей — его работа (над ним пусто, а не «?»), и
## запись продавца едет в хвосте прилавка, где этого байта нет.
func idle_share() -> int:
	return -1


## Покупателей нет — это не беда: над продавцом пусто. Беда — когда просят, а товара нет.
func why_short() -> String:
	if state == St.IDLE and why == Why.NOTHING:
		return ""
	if state == St.IDLE and why == Why.NO_SOURCE:
		return tr("нет товара")
	return super()


## Продавец стоит у прилавка со стороны, противоположной очереди: покупатель — прилавок —
## продавец. Не вплотную: над самим прилавком — звёзды, флажок серии и прогноз, под ними
## мордочку было бы не видно.
func stand_at() -> Vector2:
	var s: float = float(stall.side) if stall != null else -1.0
	return Vector2(-STAND_PX * s, 8.0)


func _still() -> bool:
	return true


## Дорога с прежнего места кончается у прилавка (HOME), а стоит продавец по другую сторону от
## очереди: последние шаги — к своему месту, без прыжка.
func worker_spot() -> Dictionary:
	var spot: Dictionary = super()
	if state == St.COME:
		spot["at"] = (Vector2(spot["at"]) + (stand_at() - HOME) * clampf(progress, 0.0, 1.0)).round()
	return spot


## Погладить продавца (E у прилавка хозяина).
func pet() -> void:
	if worker <= 0:
		return
	_pet_t = 1.4
	_sound("cat_meow", -12.0, 1.4)
	queue_redraw()


func _draw() -> void:
	if worker <= 0 or stall == null or stall.has_meta("icon"):
		return
	if state == St.COME:
		# Идёт сюда с прежнего места — по дороге.
		var spot: Dictionary = worker_spot()
		_draw_worker(spot["at"], int(spot["face"]))
		return
	# Лицом к очереди; отдаёт заказ — товар в лапках.
	var cargo: Color = Color(0, 0, 0, 0)
	if state == St.WORK:
		cargo = DB.item_color(int(_serving["id"])) if _serving.has("id") else C_PARCEL
	_draw_worker(stand_at(), stall.side, cargo, false, true)


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ

## Работник продавца — в сохранение прилавка ({} — место свободно).
func seller_save() -> Dictionary:
	if worker <= 0:
		return {}
	return {"name": worker - 1, "paid": paid_day, "moved": moved, "day": moved_day, "skill": skill}


func seller_load(w) -> void:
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
	queue_redraw()


## Запись продавца в хвост прилавка (NET_SELLER байт с места o).
func seller_net(b: PackedByteArray, o: int) -> void:
	b[o] = (state & 7) | ((why & 15) << 3) | (0x80 if _pet_t > 0.4 else 0)
	b[o + 1] = _net_worker()
	b.encode_s8(o + 2, clampi(trip_cells.x, -127, 127))
	b.encode_s8(o + 3, clampi(trip_cells.y, -127, 127))
	b[o + 4] = mini(moved, 255)
	b[o + 5] = MachineBase.net_u8(progress)


func seller_apply(b: PackedByteArray, o: int) -> void:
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
	follow_stall()
	queue_redraw()
