class_name WormFeeder
extends MachineBase
## Кормушка ручного червя (docs/worms.md): деревянная миска на PET_FEEDER_CAP лакомств
## (WormPets.is_feed: плоды, шишка и пирог). Червь из норы рядом съедает одно перед
## каждым рейсом; после пирога несколько рейсов носит больше и сторожит ящик.
##
## Наполнить: E с лакомством в лапе — или сама: раздатчик с мигалкой и сундуком бросает
## лакомства к кормушке, она подбирает те, что легли рядом (клетка кормушки и соседние
## по бокам). Сняли кормушку — лакомства падают на землю, ничего не пропадает.
## Считает хост; клиенту — число лакомств в net_state.

const C_WOOD: Color = Color("#A86E44")
const C_WOOD_D: Color = Color("#7A4A2C")
const C_WOOD_HI: Color = Color("#C89260")
const PICK_EVERY: float = 0.5

## Лакомства по порядку: что положили первым, то червь первым и съест.
var stock: PackedInt32Array = PackedInt32Array()
## Кто кормил кормушку сам, без лап хозяина (ADR-016, § 5.2, В9б): клетка сундука, из которого
## заводной котик или раздатчик брали лакомства, и смена, когда это было в последний раз
## (−1 — никто). Пока игрок не в игре, лента и лучи не идут: кормушку считают по запасу — она и
## этот сундук (Away, AwayFarm). Работник с тележкой сюда не пишется: он на бумаге возит сам.
var supplier: Vector2i = Vector2i.ZERO
var supplied_day: int = -1
var _pick_t: float = 0.0
## Клиент: сколько лакомств (у хоста — stock.size()).
var _net_food: int = 0


func _init() -> void:
	kind = "WormFeeder"
	z_index = 3


func food() -> int:
	return stock.size() if Net.is_authority() else _net_food


## Датчику вплотную (ADR-036): полна ли кормушка и пуста ли.
func sense_full() -> bool:
	return food() >= Balance.PET_FEEDER_CAP


func sense_low() -> bool:
	return food() <= 0


func input_accepts(item_id: int) -> bool:
	return WormPets.is_feed(item_id) and food() < Balance.PET_FEEDER_CAP


func receive_item(item_id: int, count: int) -> int:
	if not WormPets.is_feed(item_id) or count <= 0:
		return count
	var take: int = mini(count, Balance.PET_FEEDER_CAP - stock.size())
	for k in take:
		stock.append(item_id)
	if take > 0:
		queue_redraw()
	return count - take


## Лакомства принесли сами — заводной котик или раздатчик — из сундука в клетке chest_cell.
func fed_from(chest_cell: Vector2i) -> void:
	supplier = chest_cell
	supplied_day = Game.day_number


## Сундук, из которого кормушку кормят без хозяина: клали в эту смену или в прошлую, и сундук
## на месте. null — кормушку наполняет только хозяин (или работник с тележкой).
func supply_chest() -> Chest:
	if supplied_day < 0 or supplied_day < Game.day_number - 1:
		return null
	var m = World.machines.get(supplier)
	if not (m is Chest) or not is_instance_valid(m) or m.is_queued_for_deletion():
		return null
	# Сундук ушедшего хозяина чужую кормушку не кормит (Chest.gives_to).
	return m as Chest if (m as Chest).gives_to(self) else null


## Сколько лакомств в запасе: в кормушке и в сундуке поставщика. На столько рейсов червю
## хватит без хозяина.
func stock_ahead() -> int:
	var n: int = stock.size()
	var chest: Chest = supply_chest()
	if chest != null:
		for s in chest.slots:
			if not s.is_empty() and WormPets.is_feed(int(s.id)):
				n += int(s.count)
	return n


## Счёт на бумаге (AwayFarm): кормушка пуста — поставщик приносит из своего сундука столько,
## сколько унёс бы котик за ходку (CLOCKWORK_CARRY). Запас не из воздуха: что легло в кормушку,
## то ушло из сундука. Возвращает, сколько принесено.
func paper_refill() -> int:
	var chest: Chest = supply_chest()
	if chest == null:
		return 0
	var moved: int = 0
	for s in chest.slots:
		while not s.is_empty() and WormPets.is_feed(int(s.id)) and moved < Balance.CLOCKWORK_CARRY \
				and stock.size() < Balance.PET_FEEDER_CAP:
			stock.append(int(s.id))
			s.take(1)
			moved += 1
	if moved > 0:
		chest.queue_redraw()
		queue_redraw()
	return moved


# ------------------------------------------------------------------ ТЕЛЕЖКА МИМО

## Тележка везёт мимо кормушки (#1390; стенд завода, docs/playtest-farm-factory-2026-12.md, находка 4:
## «на складе 170 вишен, черви спят голодными»). Кормушка стоит на прямой тележки, но раньше по
## дороге — сундук, а тележка кладёт груз в первую постройку, которая его примет (WorkCart): сундук
## берёт всё, и до кормушки плоды не доходят. {"cart": тележка, "chest": сундук} или {} — такой
## тележки нет. Смотрит только расстановку и образец тележки — что лежит в сундуках, клиент не
## знает, а доска и подсказки должны говорить у него то же. Ящик заказа плоды навсегда не
## перехватывает: набрал заказ — тележка везёт дальше.
func cart_bypass() -> Dictionary:
	for d in 4:
		var ahead: Vector2i = Vector2i(Beams.DIR[d])
		for k in range(1, Balance.CART_REACH + 1):
			var m = World.machines.get(cell - ahead * k)
			if not (m is WorkCart) or not is_instance_valid(m) or (m as Node).is_queued_for_deletion():
				continue
			var cart: WorkCart = m
			if cart.line_dir() != ahead or cart.source() == null \
					or (cart.only != IDs.I.NONE and not WormPets.is_feed(cart.only)):
				continue
			for j in range(1, k):
				var b = World.machines.get(cart.cell + ahead * j)
				if b is Chest and not (b is OrderBox) and is_instance_valid(b) and not (b as Node).is_queued_for_deletion():
					return {"cart": cart, "chest": b}
	return {}


## Как назвать постройку, что перехватила плоды (cart_bypass), — словом для Tr.pack, со строчной.
static func taker_word(chest) -> String:
	return Tr.word(DB.item_name(IDs.I.REQUEST_BOX if chest is RequestBox else IDs.I.CHEST), true)


## Червь съел одно лакомство: что именно (NONE — кормушка пуста).
func eat_one() -> int:
	if stock.is_empty():
		return IDs.I.NONE
	var id: int = stock[0]
	stock.remove_at(0)
	queue_redraw()
	return id


func _process(delta: float) -> void:
	super(delta)
	if not Net.is_authority():
		return
	_pick_t -= delta
	if _pick_t <= 0.0:
		_pick_t = PICK_EVERY
		_pick_ground()


## Подобрать лакомства, что лежат у кормушки (их бросил раздатчик).
func _pick_ground() -> void:
	if stock.size() >= Balance.PET_FEEDER_CAP:
		return
	for dx in [0, -1, 1]:
		for id in WormPets.TREATS + [IDs.I.PIE]:
			for e in ItemEntity.lying(Vector2i(cell.x + dx, cell.y), int(id)):
				if bool(e.magnet):
					continue
				# Лакомство ждёт хозяина — его берёт только его кормушка: чужая, поставленная под
				# раздатчик ушедшего, остаётся пустой (ItemEntity.gives_to).
				if not (e as ItemEntity).gives_to(self):
					continue
				var left: int = receive_item(int(id), int(e.count))
				if left == int(e.count):
					return
				# Лакомство бросил раздатчик: он помечает, из какого сундука взял (Dispenser._pop).
				if e.has_meta(Dispenser.FROM_CHEST):
					fed_from(e.get_meta(Dispenser.FROM_CHEST))
				_sound("pickup", -12.0, 1.3)
				if left <= 0:
					e.queue_free()
				else:
					e._set_count(left)


func _sound(id: String, db: float, pitch: float) -> void:
	Sfx.play_at(id, global_position, db, pitch)
	if Net.is_host():
		NetPlayers.send_sound(global_position, id, db, pitch)


## E у кормушки (хост и одиночная): положить лакомства из лапы.
func interact(p) -> void:
	if p == null or not is_instance_valid(p) or not p.has_method("tell"):
		return
	var inv = p.get("inv")
	var sel: ItemStack = inv.selected_stack() if inv != null else null
	if sel == null or sel.is_empty() or not WormPets.is_feed(sel.id):
		var miss: Dictionary = cart_bypass() if stock.is_empty() else {}
		if not miss.is_empty():
			# Тележка рядом, а кормушка пуста: плоды забирает сундук раньше по дороге.
			p.tell(Tr.pack("Кормушка пуста: тележка кладёт плоды в %s перед ней — в первую постройку на своём пути. Поставь кормушку ближе к тележке, и плоды пойдут сюда.",
					[taker_word(miss["chest"])]), Color(1.0, 0.85, 0.6))
			return
		p.tell(Tr.pack("Кормушка: %d из %d. Возьми в лапу %s — и E. От пирога червь носит больше.", [stock.size(),
				Balance.PET_FEEDER_CAP, Tr.word(WormPets.TREATS_TEXT)]), Color(0.85, 0.9, 1.0))
		return
	var left: int = receive_item(sel.id, sel.count)
	if left == sel.count:
		p.tell(Tr.pack("Кормушка полна: %d из %d.", [stock.size(), Balance.PET_FEEDER_CAP]), Color(1.0, 0.8, 0.6))
		return
	inv.remove_at(inv.selected, sel.count - left)
	_sound("place", -12.0, 1.2)
	p.tell(Tr.pack("В кормушке %d из %d.", [stock.size(), Balance.PET_FEEDER_CAP]), Color(0.75, 1.0, 0.7))


func logic_hint() -> String:
	var n: int = food()
	if n >= Balance.PET_FEEDER_CAP:
		return tr("Кормушка полна: %d из %d") % [n, Balance.PET_FEEDER_CAP]
	return tr("[E] — положить лакомство в кормушку: %d из %d") % [n, Balance.PET_FEEDER_CAP]


func _on_destroyed() -> void:
	for id in stock:
		ItemEntity.drop(int(id), 1, global_position + Vector2(0.0, -4.0))
	stock.clear()


func _draw() -> void:
	# Деревянная миска на ножках; лакомства горкой — сколько лежит, столько и видно.
	draw_rect(Rect2(-8.0, 1.0, 16.0, 5.0), C_WOOD_D)
	draw_rect(Rect2(-7.0, 2.0, 14.0, 3.0), C_WOOD)
	draw_rect(Rect2(-7.0, 2.0, 14.0, 1.0), C_WOOD_HI)
	draw_rect(Rect2(-6.0, 6.0, 2.0, 2.0), C_WOOD_D)
	draw_rect(Rect2(4.0, 6.0, 2.0, 2.0), C_WOOD_D)
	var n: int = Balance.PET_FEEDER_CAP if has_meta("icon") else food()
	for k in mini(n, 8):
		var row: int = k / 4
		var at: Vector2 = Vector2(-7.0 + float(k % 4) * 4.0 - float(row), -2.0 - float(row) * 3.0)
		if row == 1:
			at.x += 2.0
		if Net.is_authority() and k < stock.size() and stock[k] == IDs.I.PIE:
			draw_rect(Rect2(at, Vector2(3.0, 3.0)), Color("#C8743A"))
			draw_rect(Rect2(at, Vector2(3.0, 1.0)), Color("#F2C27A"))
			continue
		draw_rect(Rect2(at, Vector2(3.0, 3.0)), Color("#E03A3A"))
		draw_rect(Rect2(at + Vector2(0.0, 0.0), Vector2(1.0, 1.0)), Color("#FF8A7A"))
		draw_rect(Rect2(at + Vector2(1.0, -1.0), Vector2(1.0, 1.0)), Color("#5CA83A"))


func save_state() -> Dictionary:
	var d: Dictionary = super()
	d["stock"] = Array(stock)
	if supplied_day >= 0:
		d["src"] = [supplier.x, supplier.y, supplied_day]
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	stock.clear()
	var src = d.get("stock", [])
	if src is Array:
		for v in src:
			if stock.size() < Balance.PET_FEEDER_CAP and WormPets.is_feed(int(v)):
				stock.append(int(v))
	supplier = Vector2i.ZERO
	supplied_day = -1
	var from = d.get("src")
	if from is Array and (from as Array).size() >= 3:
		supplier = Vector2i(int(from[0]), int(from[1]))
		supplied_day = int(from[2])
	_net_food = stock.size()
	queue_redraw()


## Хвост после базы: число лакомств u8.
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	b.append(stock.size() & 0xFF)
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + 1:
		return -1
	if int(b[o]) != _net_food:
		_net_food = int(b[o])
		queue_redraw()
	return o + 1
