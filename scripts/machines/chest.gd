class_name Chest
extends MachineBase
## Сундук для хранения: 24 ячейки. Кладут и забирают сами раздатчик, пресс, тележка возчика
## и ручной червь; огонёк и горелка рядом берут из него топливо.

const CAP: int = 24

var slots: Array[ItemStack] = []
## Кто поставил. -1 — ещё ничей (свой для просящего перенос метки). Чужой uid отказывает.
var owner_uid: int = -1
## Клиент: пуст ли сундук по слову хоста — 0 не сказано (хост прежней сборки), FILL_EMPTY
## или FILL_SOME. Содержимое клиенту идёт, только пока сундук открыт (InvOps), а подсказке
## и кнопке «Забрать» надо знать это всегда: ящик запроса наполняет червь, сундук — тележка.
## Без этого на телефоне в сети кнопка «Забрать» горела у ящика с грузом, а тап по ней
## отвечал «сундук не пуст».
const FILL_EMPTY: int = 1
const FILL_SOME: int = 2
var net_fill: int = 0


func _init() -> void:
	kind = "Chest"
	z_index = 3
	slots.resize(CAP)
	for i in CAP:
		slots[i] = ItemStack.new()


func receive_item(item_id: int, count: int) -> int:
	for s in slots:
		if s.is_empty():
			s.id = item_id
			s.count = count
			queue_redraw()
			return 0
		if s.id == item_id and s.count < DB.item_max_stack(item_id):
			var room: int = DB.item_max_stack(item_id) - s.count
			var take: int = mini(room, count)
			s.count += take
			queue_redraw()
			return count - take
	return count


## Выдать один предмет манипулятору (#30). filter — только этот id (NONE — любой);
## accepts — дополнительная проверка «возьмёт ли приёмник» (пустой Callable — да).
## Возвращает id выданного предмета или IDs.I.NONE.
func take_any(filter: int = IDs.I.NONE, accepts: Callable = Callable()) -> int:
	for s in slots:
		if s.is_empty():
			continue
		if filter != IDs.I.NONE and s.id != filter:
			continue
		if accepts.is_valid() and not bool(accepts.call(s.id)):
			continue
		var id: int = s.id
		s.take(1)
		queue_redraw()
		return id
	return IDs.I.NONE


## Пуст ли сундук (ни одного предмета). У клиента — по слову хоста, если оно пришло:
## свои ячейки закрытого сундука у него устаревают.
func is_empty() -> bool:
	if net_fill != 0 and Net.is_client():
		return net_fill == FILL_EMPTY
	for s in slots:
		if not s.is_empty():
			return false
	return true


func _draw() -> void:
	# Кремовый ящик-контейнер: крышка отделена рамой, жёлтый замок по центру,
	# рёбра жёсткости по бокам.
	_draw_body(BODY, true, false)
	draw_rect(Rect2(-7.0, -3.0, 14.0, 2.0), C_FRAME)
	draw_rect(Rect2(-5.0, 0.0, 1.0, 6.0), C_METAL_D)
	draw_rect(Rect2(4.0, 0.0, 1.0, 6.0), C_METAL_D)
	draw_rect(Rect2(-2.0, -3.0, 4.0, 4.0), C_HAZARD)
	draw_rect(Rect2(-1.0, -2.0, 2.0, 1.0), C_FRAME)


## Сундук хозяина, которого сейчас нет в мире выделенного сервера, чужому не забрать: в него
## можно только положить (NetLapse). Спрашивает хост — про героя, который снимает.
func pickup_denied_for(hero) -> String:
	if NetLapse.locked(self, hero):
		return NetLapse.locked_text(owner_uid, true)
	return super(hero)


## Сундук сняли или снесли — содержимое на землю, ничего не пропадает: высыпанное ждёт
## хозяина и не рассыпается по сроку уборки (MachineBase._spill).
## (Разбирают пустой сундук, но правило работает и для сноса фантомами.)
func _on_destroyed() -> void:
	for s in slots:
		if s.is_empty():
			continue
		ItemEntity.drop(s.id, s.count, global_position + Vector2(0.0, -4.0))
		s.take(s.count)


# ------------------------------------------------------------- СОХРАНЕНИЕ (#37)
## Слоты по порядку: [[id, число], ...] — и сундуки игрока, и тайники руин.
func save_state() -> Dictionary:
	var d: Dictionary = super()
	var out: Array = []
	for s in slots:
		out.append([s.id, s.count])
	d["slots"] = out
	# -1 не пишем: старый файл без ключа читается как ничей.
	if owner_uid >= 0:
		d["owner_uid"] = owner_uid
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	var src = d.get("slots", [])
	if not (src is Array):
		return
	for i in CAP:
		var e = src[i] if i < src.size() else null
		if e is Array and e.size() >= 2 and int(e[1]) > 0:
			slots[i] = ItemStack.new(int(e[0]), int(e[1]))
		else:
			slots[i] = ItemStack.new()
	# Ключа нет — сундук ничей, как до штампа.
	owner_uid = int(d.get("owner_uid", -1))
	queue_redraw()


# ------------------------------------------------------------- СЕТЬ (PROTO 24, #315)
## Хвост после базы: метка владельца u16 (owner_tag). 0xFFFF — ничей (-1). Длина базы
## не меняется. В резервном байте базы (№ 2, раньше всегда 0) — пуст ли сундук
## (FILL_EMPTY / FILL_SOME): длина записи та же, прежняя сборка байт не читает.


## Метка владельца для клиентов: 0…0xFFFE из uid. Сам uid клиентам не ходит — он ключ к
## герою на сервере (Net.roster_for). Да и в u16 он не помещался: настоящий uid профиля
## (62 бита) обрезался до 0xFFFE, и у клиента чужим выглядел любой сундук, даже свой —
## кнопка «Сделать меткой базы» была серой.
static func owner_tag(uid: int) -> int:
	return int(hash(uid) % 0xFFFF)


## Свой ли это сундук для героя с таким uid. У клиента в owner_uid — метка с хоста.
func owned_by(uid: int) -> bool:
	if owner_uid < 0:
		return true
	return owner_uid == uid or (Net.is_client() and owner_uid == owner_tag(uid))


func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var u: int = 0xFFFF if owner_uid < 0 else owner_tag(owner_uid)
	b[2] = FILL_EMPTY if is_empty() else FILL_SOME
	b.resize(b.size() + 2)
	b.encode_u16(MachineBase.NET_BASE_BYTES, u)
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var n: int = super(b)
	if n < 0 or b.size() < n + 2:
		return n
	net_fill = clampi(int(b[2]), 0, FILL_SOME)
	var u: int = b.decode_u16(n)
	owner_uid = -1 if u == 0xFFFF else u
	return n + 2
