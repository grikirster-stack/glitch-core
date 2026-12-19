extends ScenarioBase
## Гирлянда — провод для света (#1525; docs/logic.md, «Гирлянда: огонёк бежит по фонарикам»).
##  * нитка — фонарики вплотную в ряд; луч в фонарик — его цвет бежит огоньком к соседям в обе
##    стороны, по фонарику за такт логики, до конца нитки;
##  * луч горит — нитка заливается целиком; погас — хвост убегает, нитка тёмная, а через две секунды
##    без огоньков снова тёплая (не в работе);
##  * мигание перед фонариком — бегущие огоньки через один; встретились огоньки двух цветов — цвета
##    складываются; две нитки через пустую клетку — каждая сама по себе; разобрали фонарик посреди
##    нитки — она укоротилась, правая часть не в работе;
##  * живой огонёк: луч вверх в крайний фонарик — нитка загорается его цветом, сменил цвет —
##    новый цвет бежит по нитке; огонёк погас — нитка гаснет и через две секунды снова тёплая;
##  * у мира узел огоньков над полосой луча, с материалом родителя (ночью светится цвет луча).
## Зал вырезан в камне под землёй: солнца нет, огонёк горит углём.

const HALL_W: int = 22
const HALL_H: int = 7
const N: int = 8

var _x0: int = 0
var _floor: int = 0
var _row: int = 0
var _first: int = 0
var _cells: Array = []
var _ember_cell: Vector2i = Vector2i(-1, -1)


func run() -> void:
	await wait(0.3)
	_x0 = World.W / 2 - 150
	var low: int = 0
	for x in range(_x0 - 2, _x0 + HALL_W + 2):
		low = maxi(low, World.surface[x])
	_floor = mini(low + 30, World.H - 8)
	_carve_box(_x0, _x0 + HALL_W - 1, _floor - HALL_H, _floor)
	_row = _floor - 4
	_first = _x0 + 4
	for i in N:
		_put(Vector2i(_first + i, _row))
	_algo()
	await _live()
	_fx()
	_cleanup()
	finish()


# ------------------------------------------------------------------ НИТКА НА ЗАДАННОМ ВХОДЕ

func _algo() -> void:
	var g: Garlands = Garlands.new()
	var head: Vector2i = Vector2i(_first, _row)
	var key: Vector2i = head
	var red: Dictionary = {head: Beams.R}
	var tick: int = 0
	g.step(tick, {})
	ok("без луча ниток в работе нет", g.lines.is_empty() and g.color_at(head) == 0)
	tick += 1
	g.step(tick, red)
	ok("луч в крайний фонарик — нитка в работе, он горит цветом луча, сосед ещё нет",
			g.lines.has(key) and int(g.lines[key]["n"]) == N and g.color_at(head) == Beams.R
			and g.color_at(head + Vector2i(1, 0)) == 0, _lit(g, key))
	var front_ok: bool = true
	for k in range(1, N):
		tick += 1
		g.step(tick, red)
		front_ok = front_ok and g.color_at(head + Vector2i(k, 0)) == Beams.R \
				and (k == N - 1 or g.color_at(head + Vector2i(k + 1, 0)) == 0)
	ok("огонёк бежит по фонарику за такт до конца нитки, луч горит — горит вся", front_ok
			and _lit(g, key) == "1".repeat(N), _lit(g, key))
	# Луч погас: хвост убегает от входа к дальнему краю.
	tick += 1
	g.step(tick, {})
	var tail_ok: bool = g.color_at(head) == 0 and g.color_at(head + Vector2i(1, 0)) == Beams.R
	for k in range(1, N):
		tick += 1
		g.step(tick, {})
	ok("луч погас — хвост убегает от входа, через столько тактов, сколько фонариков, нитка тёмная",
			tail_ok and _lit(g, key) == "0".repeat(N) and g.busy(head), _lit(g, key))
	var rev0: int = g.rev
	for k in Garlands.QUIET_TICKS + 1:
		tick += 1
		g.step(tick, {})
	ok("две секунды без огоньков — нитка снова тёплая: не в работе", g.lines.is_empty() and not g.busy(head)
			and g.rev > rev0)
	# Мигание: два такта горит, два нет — бегущие огоньки парами.
	for k in N + 4:
		tick += 1
		g.step(tick, red if posmod(tick, 4) < 2 else {})
	var pattern: String = _lit(g, key)
	ok("мигание перед фонариком — по нитке бегут огоньки парами: «11001100» или сдвиг",
			pattern in ["11001100", "01100110", "00110011", "10011001"], pattern)
	g.clear()
	# Два входа по краям: красный слева, синий справа — встретились, цвета сложились.
	var tail: Vector2i = head + Vector2i(N - 1, 0)
	var both: Dictionary = {head: Beams.R, tail: Beams.B}
	for k in N:
		tick += 1
		g.step(tick, both)
	ok("красный с одного края, синий с другого — где встретились, пурпурный; горят оба — вся нитка пурпурная",
			g.color_at(head) == Beams.M and g.color_at(tail) == Beams.M and g.color_at(head + Vector2i(3, 0)) == Beams.M,
			_colors(g, key))
	g.clear()
	tick += 1
	g.step(tick, both)
	for k in 3:
		tick += 1
		g.step(tick, {})
	ok("один огонёк с каждого края — каждый своего цвета, пока не встретились",
			g.color_at(head + Vector2i(3, 0)) == Beams.R and g.color_at(tail - Vector2i(3, 0)) == Beams.B
			and g.color_at(head) == 0, _colors(g, key))
	g.clear()
	# Пустая клетка посреди — две нитки, каждая сама по себе.
	var gap: Vector2i = head + Vector2i(4, 0)
	World.set_tile(gap.x, gap.y, IDs.T.AIR)
	for k in N:
		tick += 1
		g.step(tick, red)
	ok("фонарик посреди нитки сняли — она укоротилась до разрыва, дальняя часть не в работе",
			int(g.lines[key]["n"]) == 4 and g.color_at(head + Vector2i(3, 0)) == Beams.R
			and g.color_at(gap + Vector2i(1, 0)) == 0 and not g.busy(gap + Vector2i(1, 0)), _colors(g, key))
	_put(gap)
	tick += 1
	g.step(tick, red)
	ok("фонарик повесили обратно — нитка снова целая", int(g.lines[key]["n"]) == N)
	g.clear()
	# Нитка выросла влево: прежний край уже не край — нитка ведётся от нового.
	var left: Vector2i = head - Vector2i(1, 0)
	_put(left)
	tick += 1
	g.step(tick, {head: Beams.G})
	ok("фонарик слева — нитка от нового края, вход посреди неё бежит в обе стороны", g.lines.has(left)
			and not g.lines.has(key) and int(g.lines[left]["n"]) == N + 1 and g.color_at(head) == Beams.G)
	tick += 1
	g.step(tick, {head: Beams.G})
	ok("влево и вправо — по фонарику за такт", g.color_at(left) == Beams.G and g.color_at(head + Vector2i(1, 0)) == Beams.G
			and g.color_at(head + Vector2i(2, 0)) == 0)
	World.set_tile(left.x, left.y, IDs.T.AIR)
	_cells.erase(left)
	# Скорость: тысячи клеток луча без гирлянд — такт дёшев.
	var big: Dictionary = {}
	for k in 3000:
		big[Vector2i(k % 200 + 10, World.H - 25 + k / 200)] = Beams.R
	var t0: int = Time.get_ticks_usec()
	g.clear()
	g.step(tick + 1, big)
	var us: int = Time.get_ticks_usec() - t0
	print("  ЗАМЕР: такт гирлянд на 3000 клетках луча — %d мкс" % us)
	ok("такт гирлянд на 3000 клетках луча без фонариков — быстрее 20 мс", us < 20000 and g.lines.is_empty(), "%d мкс" % us)


# ------------------------------------------------------------------ ЖИВОЙ ОГОНЁК

func _live() -> void:
	var g: Garlands = World.beams.garlands
	var head: Vector2i = Vector2i(_first, _row)
	_ember_cell = Vector2i(_first, _floor - 1)
	var ember: Ember = put_machine("Ember", _ember_cell, 3) as Ember
	ok("огонёк под крайним фонариком, носиком вверх", ember != null)
	if ember == null:
		return
	ember.add_coal(3)
	var all_red: bool = await wait_until(func() -> bool:
		return _lit(g, head) == "1".repeat(N) and g.color_at(head + Vector2i(N - 1, 0)) == Beams.R, 3.0)
	ok("тонкий луч огонька в крайний фонарик — нитка загорелась его цветом", all_red, _colors(g, head))
	var layer: Node = UI.world_fx.get_node_or_null("Garlands") if UI.world_fx != null else null
	var drawn: bool = layer != null and await wait_until(func() -> bool:
		return int(layer.get("painted_lit")) >= N, 1.0)
	ok("мир рисует огоньки: все фонарики нитки — горящими", drawn,
			"нарисовано %s" % (str(layer.get("painted_lit")) if layer != null else "—"))
	ember.set_color(Beams.B)
	var mixed: bool = await wait_until(func() -> bool:
		return g.color_at(head) == Beams.B and g.color_at(head + Vector2i(N - 1, 0)) == Beams.R, 2.0)
	var all_blue: bool = await wait_until(func() -> bool:
		return g.color_at(head + Vector2i(N - 1, 0)) == Beams.B, 2.0)
	ok("сменил цвет огонька — новый цвет бежит по нитке: у входа синий, на дальнем краю ещё красный, потом синяя вся",
			mixed and all_blue, _colors(g, head))
	remove_machine(_ember_cell)
	_ember_cell = Vector2i(-1, -1)
	var dark: bool = await wait_until(func() -> bool: return g.busy(head) and _lit(g, head) == "0".repeat(N), 2.0)
	ok("огонёк убрали — нитка гаснет", dark, _colors(g, head))
	var warm: bool = await wait_until(func() -> bool: return not g.busy(head), 4.0)
	ok("через две секунды без огоньков — снова тёплая гирлянда", warm)


func _fx() -> void:
	var node: Node = UI.world_fx.get_node_or_null("Garlands") if UI.world_fx != null else null
	ok("у мира узел огоньков гирлянд — над полосой луча, с материалом родителя (ночью светится цвет луча)",
			node is Node2D and (node as Node2D).z_index > 0 and (node as CanvasItem).use_parent_material)
	var rects: Dictionary = Garlands.art_rects()
	ok("рисунок огонька — по фонарику гирлянды: бумага, свет и огонёк", (rects["y"] as Array).size() > 0
			and (rects["h"] as Array).size() > 0 and (rects["c"] as Array).size() > 0)


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _put(c: Vector2i) -> void:
	World.set_tile(c.x, c.y, IDs.T.GARLAND)
	if not _cells.has(c):
		_cells.append(c)


## Что горит на нитке key: «1» — горит, «0» — нет.
func _lit(g: Garlands, key: Vector2i) -> String:
	if not g.lines.has(key):
		return ""
	var out: String = ""
	for c in (g.lines[key]["lit"] as PackedByteArray):
		out += "1" if int(c) != 0 else "0"
	return out


func _colors(g: Garlands, key: Vector2i) -> String:
	if not g.lines.has(key):
		return "(не в работе)"
	var out: PackedStringArray = PackedStringArray()
	for c in (g.lines[key]["lit"] as PackedByteArray):
		out.append(str(int(c)))
	return " ".join(out)


func _carve_box(x0: int, x1: int, y0: int, y1: int) -> void:
	for x in range(x0 - 1, x1 + 2):
		for y in range(y0 - 1, y1 + 1):
			var edge: bool = x == x0 - 1 or x == x1 + 1 or y == y0 - 1 or y == y1
			World.set_tile(x, y, IDs.T.STONE if edge else IDs.T.AIR)


func _cleanup() -> void:
	if _ember_cell.x >= 0:
		remove_machine(_ember_cell)
	for c in _cells:
		World.set_tile((c as Vector2i).x, (c as Vector2i).y, IDs.T.AIR)
	_cells.clear()
	World.beams.garlands.clear()
