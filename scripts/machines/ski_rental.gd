class_name SkiRental
extends MachineBase
## Прокат (docs/ski.md, пакет 3): деревянный домик с полосатым навесом у входа на курорт.
## ПКМ — выбрать, что взять (санки, лыжи, сноуборд: «поворот» постройки), E — взять за
## рыбок из своего кошелька. Рыбки — в профиле игрока, поэтому платит свой герой
## (Player._rent); герою клиента предмет кладёт хост (InvOp.RENT).

const GEAR: Array = [IDs.I.SLED, IDs.I.SKIS, IDs.I.SNOWBOARD]
const C_WOOD: Color = Color("#A86E44")
const C_WOOD_D: Color = Color("#7A4A2C")
const C_AWN: Color = Color("#C0392B")


func _init() -> void:
	kind = "SkiRental"
	z_index = 2
	can_turn = true
	turn_steps = 3


## Что сейчас выбрано на витрине.
func gear() -> int:
	return int(GEAR[posmod(dir, GEAR.size())])


static func price(id: int) -> int:
	return int(Balance.RENT_PRICE.get(id, 0))


func _on_turned() -> void:
	super()
	queue_redraw()


## Есть ли место: клетка и две над ней — воздух без построек.
static func room_ok(c: Vector2i) -> bool:
	for k in 3:
		var cc: Vector2i = c - Vector2i(0, k)
		if not World.in_bounds(cc.x, cc.y) or World.get_tile_v(cc) != IDs.T.AIR:
			return false
		if k > 0 and World.machines.has(cc):
			return false
	return true


func hint() -> String:
	var id: int = gear()
	return "[E] — взять %s за %s · ПКМ — выбрать" % [DB.item_name(id).to_lower(), fish(price(id), true)]


## Телефон: выбрать — тап по прокату в режиме стройки (как поворот), взять — кнопка [E].
func touch_hint() -> String:
	var id: int = gear()
	return "[E] — %s за %s" % [DB.item_name(id).to_lower(), fish(price(id), true)]


## «3 рыбки», «5 рыбок»; acc — после «за» («за 1 рыбку»).
static func fish(n: int, acc: bool = false) -> String:
	var forms: PackedStringArray = ["рыбку" if acc else "рыбка", "рыбки", "рыбок"]
	return "%d %s" % [n, Lore._plural(n, forms)]


func _draw() -> void:
	if has_meta("icon"):
		_draw_icon()
		return
	var floor_y: float = 8.0
	# Домик 30×32: стенка из досок, окошко-витрина, навес в полоску, вывеска.
	var r: Rect2 = Rect2(-15.0, floor_y - 32.0, 30.0, 32.0)
	draw_rect(r, C_WOOD)
	var y: float = r.position.y + 3.0
	while y < r.end.y:
		draw_rect(Rect2(r.position.x, y, r.size.x, 1.0), C_WOOD_D)
		y += 4.0
	draw_rect(Rect2(r.position.x, r.position.y, 1.0, r.size.y), C_WOOD.lightened(0.2))
	draw_rect(Rect2(r.end.x - 1.0, r.position.y, 1.0, r.size.y), C_WOOD_D)
	# Навес.
	for i in 8:
		var c: Color = C_AWN if i % 2 == 0 else Color("#F2F6FB")
		draw_rect(Rect2(r.position.x - 3.0 + float(i) * 4.5, r.position.y - 5.0, 4.5, 5.0), c)
	draw_rect(Rect2(r.position.x - 3.0, r.position.y, r.size.x + 6.0, 1.0), C_AWN.darkened(0.3))
	# Вывеска «ПРОКАТ».
	var font: Font = ThemeDB.fallback_font
	draw_rect(Rect2(r.position.x - 1.0, r.position.y - 14.0, r.size.x + 2.0, 8.0), Color("#2E3A4A"))
	draw_string(font, Vector2(r.position.x, r.position.y - 7.5), "ПРОКАТ", HORIZONTAL_ALIGNMENT_CENTER,
			r.size.x, 6, Color("#FFD86E"))
	# Витрина: выбранный предмет его иконкой и цена.
	var win: Rect2 = Rect2(r.position.x + 4.0, r.position.y + 5.0, 22.0, 16.0)
	draw_rect(win.grow(1.0), C_WOOD_D)
	draw_rect(win, Color("#BFE6F5"))
	var tex: Texture2D = DB.item_texture(gear())
	if tex != null:
		draw_texture_rect(tex, Rect2(win.position + Vector2(3.0, 0.0), Vector2(16.0, 16.0)), false)
	# Цена: число и пиксельная рыбка (словом «рыбки» не влезало в домик).
	var label: String = str(price(gear()))
	var lx: float = r.position.x + 7.0
	draw_string(font, Vector2(lx, r.end.y - 3.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color("#FFF1A8"))
	var fx: float = lx + font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x + 2.0
	var fy: float = r.end.y - 8.0
	var fish_c: Color = Color("#FF9F43")
	draw_rect(Rect2(fx, fy, 6.0, 3.0), fish_c)
	draw_rect(Rect2(fx + 1.0, fy - 1.0, 4.0, 5.0), fish_c)
	draw_rect(Rect2(fx + 6.0, fy - 1.0, 1.0, 5.0), fish_c.darkened(0.15))
	draw_rect(Rect2(fx + 7.0, fy - 2.0, 1.0, 7.0), fish_c.darkened(0.15))
	draw_rect(Rect2(fx + 1.0, fy, 1.0, 1.0), Color("#2E3A4A"))


func _draw_icon() -> void:
	draw_rect(Rect2(-7.0, -4.0, 14.0, 12.0), C_WOOD)
	for i in 4:
		draw_rect(Rect2(-8.0 + float(i) * 4.0, -7.0, 4.0, 3.0), C_AWN if i % 2 == 0 else Color("#F2F6FB"))
	draw_rect(Rect2(-4.0, -2.0, 8.0, 5.0), Color("#BFE6F5"))
	draw_rect(Rect2(5.0, -3.0, 1.0, 11.0), Color("#2E86DE"))



## Прокат рядом с героем p (пусто — нет): ближе Balance.RENT_REACH px.
static func near(p) -> SkiRental:
	var best: SkiRental = null
	var best_d: float = Balance.RENT_REACH
	for m in World.machines.values():
		if not (m is SkiRental) or not is_instance_valid(m):
			continue
		var d: float = (m as Node2D).global_position.distance_to(p.global_position)
		if d < best_d:
			best_d = d
			best = m
	return best


## Выдать предмет id герою p (одиночная, хост; клиенту — по InvOp.RENT). "" — выдано.
static func hand_out(p, id: int) -> String:
	if p == null or not is_instance_valid(p) or not Balance.RENT_PRICE.has(id):
		return "В прокате такого нет"
	if near(p) == null:
		return "Прокат далеко"
	var left: int = p.inv.add(id, 1)
	if left > 0:
		ItemEntity.drop(id, left, p.global_position)
	return ""
