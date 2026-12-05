class_name WorkBasket
extends Workplace
## Корзина (docs/workers.md, этап 1): рабочее место сборщика. Котик ходит к деревьям и
## кустам не дальше BASKET_REACH клеток, трясёт их и несёт плоды в сундук рядом. Плод
## растёт раз в 40–70 с, поэтому одна корзина обходит сад из шести-восьми деревьев:
## больше сад — больше корзин.

const C_WICKER: Color = Color("#C89A5A")
const C_WICKER_D: Color = Color("#8E6636")
const C_WICKER_HI: Color = Color("#E6C088")

var _plant_i: int = -1
var _carry_id: int = IDs.I.NONE
var _carry_n: int = 0


func _init() -> void:
	kind = "Basket"
	z_index = 3


func job_text() -> String:
	return "собирает плоды у корзины"


func place_name() -> String:
	return "корзина"


## Ближайшее растение с плодами не дальше BASKET_REACH клеток (номер в World.plants; −1 — нет).
func _ripe_plant() -> int:
	Game._ensure_flora()
	var best: int = -1
	var best_d: int = 1 << 30
	for i in mini(World.plants.size(), Game.flora.size()):
		if int(Game.flora[i]) <= 0:
			continue
		var pl = World.plants[i]
		if not is_instance_valid(pl) or not bool(pl.call("grown")):
			continue
		var dc: Vector2i = World.world_to_cell(pl.global_position) - cell
		if absi(dc.x) > Balance.BASKET_REACH or absi(dc.y) > Balance.BASKET_REACH:
			continue
		var d: int = dc.x * dc.x + dc.y * dc.y
		if d < best_d:
			best_d = d
			best = i
	return best


func _start_trip() -> void:
	var chest: Chest = linked_chest()
	if chest == null:
		_go(St.IDLE, Why.NO_CHEST)
		return
	var i: int = _ripe_plant()
	if i < 0:
		_go(St.IDLE, Why.NOTHING)
		return
	if not chest_room(chest, int(Game._plant_info(i)["item"])):
		_go(St.IDLE, Why.CHEST_FULL)
		return
	_plant_i = i
	_carry_id = IDs.I.NONE
	_carry_n = 0
	trip_cells = World.world_to_cell(World.plants[i].global_position) - cell
	_leave(Balance.BASKET_EVERY)


## У дерева: потрясти и взять плоды.
func _midway() -> void:
	var got: Array = Game.plant_take(_plant_i)
	_carry_id = int(got[0])
	_carry_n = int(got[1])
	if _carry_n > 0:
		_sound("pickup", -14.0, 1.3)


## У корзины: плоды — в сундук; не влезло или сундук сняли — на землю у корзины.
func _finish_trip() -> void:
	if _carry_n <= 0:
		return
	var left: int = _carry_n
	var chest: Chest = linked_chest()
	if chest != null:
		left = stow(chest, _carry_id, _carry_n)
		InvOps.chest_changed(chest)
	if left > 0:
		ItemEntity.drop(_carry_id, left, global_position + Vector2(0.0, -6.0))
	_count(_carry_n)
	_carry_n = 0


func _why_text() -> String:
	if why == Why.NOTHING:
		return "ждёт: плоды ещё зреют"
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
	# Котик: у корзины или в пути к дереву и обратно (на обратном пути — с плодом).
	var away: Vector2 = Vector2(trip_cells) * float(World.TILE) * _away()
	var face: int = 1
	if state == St.WORK and trip_cells.x != 0:
		face = signi(trip_cells.x) * (-1 if _returning() else 1)
	var at: Vector2 = Vector2(-11.0, 8.0) + Vector2(away.x, minf(away.y, 0.0) * 0.0)
	_draw_worker(at, face, Color("#E03A3A") if _returning() and state == St.WORK else Color(0, 0, 0, 0))
