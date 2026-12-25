class_name WorkBasket
extends Workplace
## Корзина (docs/workers.md, этап 1): рабочее место сборщика. Котик ходит к деревьям и
## кустам не дальше BASKET_REACH клеток, трясёт их и несёт плоды в сундук рядом — в любой
## не дальше WORK_CHEST_CELLS клеток, где есть место. Плод растёт раз в 40–70 с, поэтому
## одна корзина обходит сад из шести-восьми деревьев: больше сад — больше корзин.
## Плод заказан в ящике заказа рядом (OrderBox) — корзина собирает его только под заказ: набрали,
## сколько просили, — плоды остаются на дереве.

const C_WICKER: Color = Color("#C89A5A")
const C_WICKER_D: Color = Color("#8E6636")
const C_WICKER_HI: Color = Color("#E6C088")

var _plant_i: int = -1
var _carry_id: int = IDs.I.NONE
var _carry_n: int = 0
var _crop_day: int = -1  # Когда взяли урожай, а не когда доложили в сундук.
## Последний поиск (_ripe_plant) пропустил спелое растение: его плод заказан рядом и уже набран.
var _order_skip: bool = false
## Растение, которое нашёл последний work_why (−1 — нет): ходка начинается с него же, без
## второго поиска.
var _found_i: int = -1


func _init() -> void:
	super()   # слушает луч
	kind = "Basket"
	z_index = 3


func job_key() -> String:
	return "собирает плоды у корзины"   # i18n: таблица


func place_key() -> String:
	return "корзина"   # i18n: таблица


## Корзине нужен сундук рядом и дерево или куст в досягаемости (плоды на нём могут ещё зреть).
func setup_word() -> String:
	if linked_chest() == null:
		return no_chest_word()
	for pl in World.plants:
		if not is_instance_valid(pl):
			continue
		if Game.fair.sites.orchard_at(pl) != Game.fair.sites.bot_id(owner_uid):
			continue
		var dc: Vector2i = World.world_to_cell(pl.global_position) - cell
		if absi(dc.x) <= Balance.BASKET_REACH and absi(dc.y) <= Balance.BASKET_REACH:
			return ""
	return Tr.word("рядом нет деревьев и кустов")


## Ближайшее растение с плодами не дальше BASKET_REACH клеток (номер в World.plants; −1 — нет).
## Плод, что заказан в ящике заказа рядом и уже набран, корзина не берёт (_order_skip). Плод,
## которому рядом нет места, — только когда другого спелого нет: ягода у корня, которую ящик не
## берёт, не держит корзину, пока дальше висит заказанная вишня.
func _ripe_plant() -> int:
	Game._ensure_flora()
	_order_skip = false
	var full: Dictionary = {}   # плод → заказ на него набран (на один поиск)
	var fits: Dictionary = {}   # плод → рядом есть куда его положить (на один поиск)
	var best: int = -1
	var best_d: int = 1 << 30
	var best_fits: bool = false
	var flora_n: int = Game.flora.size()
	for i in plant_scan():
		if i >= flora_n or int(Game.flora[i]) <= 0:
			continue
		var pl = World.plants[i]
		if not is_instance_valid(pl) or not bool(pl.call("grown")):
			continue
		if Game.fair.sites.orchard_at(pl) != Game.fair.sites.bot_id(owner_uid):
			continue
		var dc: Vector2i = World.world_to_cell(pl.global_position) - cell
		if absi(dc.x) > Balance.BASKET_REACH or absi(dc.y) > Balance.BASKET_REACH:
			continue
		var item: int = int(Game._plant_info(i)["item"])
		if not full.has(item):
			full[item] = order_left(item) == 0
			fits[item] = chest_for(item) != null
		if bool(full[item]):
			_order_skip = true
			continue
		var d: int = dc.x * dc.x + dc.y * dc.y
		var room: bool = bool(fits[item])
		if (room and not best_fits) or (room == best_fits and d < best_d):
			best_d = d
			best = i
			best_fits = room
	return best


## Счёт на бумаге: плодов нет — через сколько секунд созреет первый на растениях в досягаемости
## (росток сначала дорастёт). Плод зреет раз в regrow секунд (Game._tick_flora).
func paper_wait() -> float:
	var best: float = INF
	var now: float = Game.game_time
	var flora_n: int = Game.flora.size()
	for i in plant_scan():
		if i >= flora_n:
			continue
		var pl = World.plants[i]
		if not is_instance_valid(pl) or not bool(pl.alive):
			continue
		if Game.fair.sites.orchard_at(pl) != Game.fair.sites.bot_id(owner_uid):
			continue
		var info: Dictionary = Game._plant_info(i)
		if int(info["max"]) <= 0:
			continue
		var grows: float = maxf(0.0, float(pl.born) + float(info["grow"]) - now) if float(pl.born) >= 0.0 else 0.0
		var period: float = float(info["regrow"]) / WorldPack.regrow()
		best = minf(best, grows + maxf(0.0, period - Game._flora_t[i]))
	return best


## Дело есть, когда рядом сундук с местом под плод и дерево или куст с плодами.
func work_why() -> int:
	_found_i = -1
	if linked_chest() == null:
		return Why.NO_CHEST
	var i: int = _ripe_plant()
	_found_i = i
	if i < 0:
		# Спелое есть, но его рядом заказали и уже набрали: заказ выполнен.
		return Why.DONE if _order_skip else Why.NOTHING
	if chest_for(int(Game._plant_info(i)["item"])) == null:
		return Why.CHEST_FULL
	return Why.NONE


func _not_ordered() -> bool:
	return _found_i >= 0 and order_left(int(Game._plant_info(_found_i)["item"])) < 0


func _start_trip() -> void:
	var w: int = work_why()
	if w != Why.NONE:
		_go(St.IDLE, w)
		return
	var i: int = _found_i
	_plant_i = i
	_carry_id = IDs.I.NONE
	_carry_n = 0
	_crop_day = -1
	# Цель — клетка у ствола: растение стоит на земле, его точка — в твёрдой клетке под ним.
	var at: Vector2i = World.world_to_cell(World.plants[i].global_position)
	if World.is_solid_cell(at):
		at.y -= 1
	trip_cells = at - cell
	# Ходка — BASKET_EVERY секунд; в обход стены дольше: клетка дороги — WORKER_STEP секунд.
	_leave(maxf(Balance.BASKET_EVERY, float(path_cells()) * 2.0 * Balance.WORKER_STEP))


## У дерева: потрясти и взять плоды.
func _midway() -> void:
	var got: Array = Game.plant_take(_plant_i)
	_carry_id = int(got[0])
	_carry_n = int(got[1])
	if _carry_n > 0:
		if worker > 0 and paid_day == Game.day_number and Game.rivalry_tracks(owner_uid):
			_crop_day = Game.day_number
		_sound("pickup", -14.0, 1.3)


## У корзины: плоды — в сундуки рядом, ближние первыми; не влезло или сундуки сняли — на
## землю у корзины.
func _finish_trip() -> void:
	if _carry_n <= 0:
		return
	var garden: bool = _crop_day == Game.day_number and Game.rivalry_tracks(owner_uid)
	var left: int = stow_near(_carry_id, _carry_n, garden)
	_crop_day = -1
	if left > 0:
		put_out(_carry_id, left, global_position + Vector2(0.0, -6.0))
	_count(_carry_n)
	_carry_n = 0


## Ходку прервали на обратном пути (закат, погас белый луч): плоды — в сундук, а не пропадают.
func _go(s: int, w: int) -> void:
	if state == St.WORK and s != St.WORK and _carry_n > 0 and Net.is_authority():
		_finish_trip()
	super(s, w)


func _on_destroyed() -> void:
	if _carry_n > 0 and Net.is_authority():
		_finish_trip()
	super()


## Плодовые деревья корзины рубит лесоруб: срубленное растёт смену и снова идёт под топор, а
## корзина ждёт плодов. Совет — когда под топором половина её растений или больше: кусты не
## рубят, и с ними корзина работает.
func advice() -> String:
	var tip: String = _orchard_advice()
	return tip if tip != "" else _shop_advice()


## Урожай этой корзины копится в ящике, до которого прилавок хозяина не достаёт (Stall.far_harvest).
func _shop_advice() -> String:
	var shop: Stall = Stall.open_of(owner_uid) if owner_uid >= 0 else null
	if shop == null or shop.far_word() == "" or Stall.cells_to(cell, shop.cell) <= Balance.WORK_CHEST_CELLS:
		return ""
	return shop.far_word()


func _orchard_advice() -> String:
	var stumps: Array = []
	for w in Workers.places():
		if w is WorkLumber and (w as WorkLumber).worker > 0:
			stumps.append(w)
	if stumps.is_empty():
		return ""
	var all: int = 0
	var cut: int = 0
	for i in World.plants.size():
		var pl = World.plants[i]
		if not is_instance_valid(pl) or not bool(pl.alive) or int(Game._plant_info(i)["max"]) <= 0:
			continue
		if Game.fair.sites.orchard_at(pl) != Game.fair.sites.bot_id(owner_uid):
			continue
		var dc: Vector2i = World.world_to_cell(pl.global_position) - cell
		if absi(dc.x) > Balance.BASKET_REACH or absi(dc.y) > Balance.BASKET_REACH:
			continue
		all += 1
		for s in stumps:
			if (s as WorkLumber)._reach(i).x != 9999:
				cut += 1
				break
	if cut == 0 or cut * 2 < all:
		return ""
	return Tr.pack("плодовые деревья рубит лесоруб — отнеси пенёк от них дальше %d клеток", [Balance.LUMBER_REACH])


func _why_word() -> String:
	if why == Why.NOTHING:
		return Tr.word("ждёт: плоды ещё зреют")
	# Рядом только ящик заказа, а этот плод в нём не заказан (или ящик забит): сундука нет.
	if why == Why.CHEST_FULL and only_order_boxes():
		return Tr.word("ждёт: ящик не берёт — поставь сундук рядом")
	return super()


func why_short() -> String:
	if state == St.IDLE and why == Why.NOTHING:
		return tr("плоды зреют")
	if state == St.IDLE and why == Why.CHEST_FULL and only_order_boxes():
		return tr("ящик не берёт")
	return super()


func _draw() -> void:
	# Плетёная корзина с ручкой; в значке — с яблоками.
	draw_rect(Rect2(-6.0, 1.0, 12.0, 7.0), C_WICKER_D)
	draw_rect(Rect2(-5.0, 2.0, 10.0, 5.0), C_WICKER)
	for k in 3:
		draw_rect(Rect2(-5.0 + float(k) * 4.0, 2.0, 1.0, 5.0), C_WICKER_D)
	draw_rect(Rect2(-6.0, 1.0, 12.0, 1.0), C_WICKER_HI)
	draw_rect(Rect2(-5.0, -3.0, 1.0, 4.0), C_WICKER_D)
	draw_rect(Rect2(4.0, -3.0, 1.0, 4.0), C_WICKER_D)
	draw_rect(Rect2(-5.0, -4.0, 10.0, 1.0), C_WICKER_D)
	if has_meta("icon") or moved > 0:
		for k in 3:
			draw_rect(Rect2(-4.0 + float(k) * 3.0, -1.0, 3.0, 3.0), Color("#E03A3A"))
			draw_rect(Rect2(-4.0 + float(k) * 3.0, -1.0, 1.0, 1.0), Color("#FF8A7A"))
	if has_meta("icon"):
		return
	# Котик: у корзины или на дороге к дереву и обратно (на обратном пути — с плодом).
	var spot: Dictionary = worker_spot()
	_draw_worker(spot["at"], int(spot["face"]), Color("#E03A3A") if _returning() and state == St.WORK else Color(0, 0, 0, 0))
