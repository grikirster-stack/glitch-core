extends ScenarioBase
## Тень на земле (GroundShadow). Владелец, декабрь 2026: «под котиком тень есть, даже когда
## он в воздухе; под деревом, если оно с краю обрыва, торчит тень».
##  * котик стоит — тень у ступней; в прыжке она остаётся на земле под ним, с высотой уже и
##    бледнее; дальше REACH клеток до земли и над пропастью тени нет;
##  * у края уступа тень обрезана по земле, и когда центр тела уже за краем; у стены она
##    кончается; на гондоле или машине (под ступнями не клетки мира) — как есть;
##  * полублок и горка держат тень на своей поверхности;
##  * дерево у обрыва: земля под тенью и ковром лепестков кончается у края; выкопали клетку
##    рядом — тень короче сразу; выкопали под стволом — тени нет;
##  * герой: на ровной земле, в прыжке и лёжа тень кладёт GroundShadow; на склоне и в санях
##    она часть рисунка; у лежащего она длиннее; настоящий прыжок — тень на площадке.

## Площадка в небе: ряд клеток P от bx шириной WIDTH; вокруг воздух.
const P: int = 12
const WIDTH: int = 6
const TILE: float = 16.0
## Сколько рядов воздуха вокруг площадки: над ней — ABOVE, под ней — глубже, чем тень ищет землю
## (GroundShadow.REACH): иначе на сиде с высоким рельефом (2027) «пропасть» кончалась горой.
const ABOVE: int = 10
const BOX_H: int = ABOVE + GroundShadow.REACH + 4

var bx: int = 0


func run() -> void:
	player.invuln = 1.0e9
	bx = World.beacon_cell.x + 24
	clear_box(Vector2i(bx - 6, P - ABOVE), WIDTH + 12, BOX_H)
	for x in range(bx, bx + WIDTH):
		World.set_tile(x, P, IDs.T.STONE)
	_standing()
	_in_air()
	_edges()
	_shapes()
	_plants()
	await _hero()
	clear_box(Vector2i(bx - 6, P - ABOVE), WIDTH + 12, BOX_H)
	finish()


## Ступни над серединой клетки cx, на dy px выше площадки.
func _feet(cx: int, dy: float = 0.0, dx: float = 8.0) -> Vector2:
	return Vector2(float(cx) * TILE + dx, float(P) * TILE - dy)


func _standing() -> void:
	var f: Vector2 = _feet(bx + 2)
	var s: Dictionary = GroundShadow.cast(f, true)
	ok("стоит на ровной земле — тень у ступней, во всю ширину", not s.is_empty() and is_equal_approx(float(s["y"]), f.y)
			and is_equal_approx(float(s["k"]), 1.0) and float(s["x0"]) <= f.x - 7.0 and float(s["x1"]) >= f.x + 7.0, str(s))
	ok("по клеткам мира стоящего видно и без флага «на земле»", GroundShadow.stands(f) and not GroundShadow.stands(_feet(bx + 2, 20.0))
			and not GroundShadow.stands(_feet(bx - 3)))


func _in_air() -> void:
	var top: float = float(P) * TILE
	var s: Dictionary = GroundShadow.cast(_feet(bx + 2, 32.0), false)
	ok("в прыжке на две клетки тень остаётся на земле, уже и бледнее", not s.is_empty() and is_equal_approx(float(s["y"]), top)
			and is_equal_approx(float(s["k"]), 1.0 - 32.0 / (float(GroundShadow.REACH) * TILE)), str(s))
	var low: Dictionary = GroundShadow.cast(_feet(bx + 2, 3.0), false)
	var high: Dictionary = GroundShadow.cast(_feet(bx + 2, 80.0), false)
	ok("чем выше, тем тень слабее", not low.is_empty() and not high.is_empty() and float(low["k"]) > float(s["k"])
			and float(s["k"]) > float(high["k"]) and float(high["k"]) > 0.0, "%s / %s" % [str(low), str(high)])
	ok("выше %d клеток над землёй тени нет" % GroundShadow.REACH,
			GroundShadow.cast(_feet(bx + 2, float(GroundShadow.REACH) * TILE + 6.0), false).is_empty())
	ok("над пропастью тени нет", GroundShadow.cast(_feet(bx - 3, 10.0), false).is_empty()
			and GroundShadow.cast(_feet(bx + WIDTH + 2, 0.0), false).is_empty())


func _edges() -> void:
	var edge: float = float(bx + WIDTH) * TILE
	# Центр тела в трёх px от края: правая половина тени висела бы над обрывом.
	var near: Dictionary = GroundShadow.cast(Vector2(edge - 3.0, float(P) * TILE), true)
	ok("у края уступа тень обрезана по земле", not near.is_empty() and is_equal_approx(float(near["x1"]), edge)
			and float(near["x0"]) <= edge - 10.0, str(near))
	# Центр уже за краем, тело ещё стоит на уступе краем коробки.
	var over: Dictionary = GroundShadow.cast(Vector2(edge + 3.0, float(P) * TILE), true)
	ok("центр тела за краем — тень только над уступом", not over.is_empty() and is_equal_approx(float(over["x1"]), edge)
			and float(over["x0"]) < edge, str(over))
	var air: Dictionary = GroundShadow.cast(Vector2(edge - 3.0, float(P) * TILE - 20.0), false)
	ok("в прыжке у края тень на уступе тоже обрезана", not air.is_empty() and is_equal_approx(float(air["x1"]), edge), str(air))
	# Стена на площадке: тень под неё не уходит.
	World.set_tile(bx + 3, P - 1, IDs.T.STONE)
	var wall: Dictionary = GroundShadow.cast(_feet(bx + 2, 0.0, 12.0), true)
	ok("у стены тень кончается", not wall.is_empty() and is_equal_approx(float(wall["x1"]), float(bx + 3) * TILE), str(wall))
	World.set_tile(bx + 3, P - 1, IDs.T.AIR)
	# Гондола, машина: существо стоит, а под ступнями не клетки мира.
	var cabin: Dictionary = GroundShadow.cast(_feet(bx - 4, 40.0), true)
	ok("стоит не на клетках мира — тень у ступней, без обрезки", not cabin.is_empty() and float(cabin["x0"]) == -INF
			and float(cabin["x1"]) == INF and is_equal_approx(float(cabin["y"]), float(P) * TILE - 40.0), str(cabin))


func _shapes() -> void:
	# Полублок и горка на площадке: тень ложится на их поверхность.
	World.set_tile(bx + 1, P - 1, IDs.T.SNOW_HALF)
	var half: Dictionary = GroundShadow.cast(_feet(bx + 1, 40.0), false)
	ok("полублок держит тень на своей поверхности", not half.is_empty()
			and is_equal_approx(float(half["y"]), float(P) * TILE - 8.0), str(half))
	World.set_tile(bx + 1, P - 1, IDs.T.SNOW_RAMP_R)
	var ramp: Dictionary = GroundShadow.cast(_feet(bx + 1, 40.0, 12.0), false)
	ok("горка держит тень на склоне", not ramp.is_empty() and is_equal_approx(float(ramp["y"]), float(P) * TILE - 12.0), str(ramp))
	World.set_tile(bx + 1, P - 1, IDs.T.AIR)


func _plants() -> void:
	# Яблоня на правом краю площадки: справа от ствола обрыв.
	var tree: Plant = World.add_planted("apple", bx + WIDTH - 1, P, -1.0)
	var g: Vector2 = tree.ground_span()
	ok("дерево у обрыва: земля под тенью кончается у края, слева идёт дальше", is_equal_approx(g.y, 8.0)
			and is_equal_approx(g.x, -8.0 - float(Plant.SPAN_CELLS) * TILE), str(g))
	# Копнули клетку слева от ствола: тень короче сразу.
	World.set_tile(bx + WIDTH - 2, P, IDs.T.AIR)
	var dug: Vector2 = tree.ground_span()
	ok("выкопали клетку рядом — земля под тенью только под стволом", is_equal_approx(dug.x, -8.0) and is_equal_approx(dug.y, 8.0),
			str(dug))
	World.set_tile(bx + WIDTH - 1, P, IDs.T.AIR)
	ok("выкопали под стволом — тени нет", tree.ground_span() == Vector2.ZERO, str(tree.ground_span()))
	World.set_tile(bx + WIDTH - 2, P, IDs.T.STONE)
	World.set_tile(bx + WIDTH - 1, P, IDs.T.STONE)
	ok("землю вернули — тень вернулась", is_equal_approx(tree.ground_span().y, 8.0) and tree.ground_span().x < -8.0)
	tree.alive = false
	tree.queue_redraw()


func _hero() -> void:
	var flat: Transform2D = Transform2D.IDENTITY
	var lean: Transform2D = Transform2D(0.3, Vector2(0.0, 4.0))
	player.on_ground = true
	var on_flat: bool = player.shadow_in_drawing(0.0, flat)
	var on_slope: bool = player.shadow_in_drawing(0.0, lean)
	var lying: bool = player.shadow_in_drawing(1.0, flat)
	player.on_ground = false
	var flying: bool = player.shadow_in_drawing(0.0, lean)
	ok("герой: на ровной земле, в полёте и лёжа тень кладёт GroundShadow; на склоне и в санях она часть рисунка",
			not on_flat and on_slope and not lying and not flying)
	ok("у лежащего котика тень длиннее", is_equal_approx(player.shadow_width(0.0), GroundShadow.WIDE)
			and player.shadow_width(1.0) > GroundShadow.WIDE + 6.0 and int(player.shadow_width(0.5)) % 2 == 0,
			"%s → %s" % [str(player.shadow_width(0.0)), str(player.shadow_width(1.0))])
	# Настоящий прыжок на площадке.
	stand_at_cell(Vector2i(bx + 2, P - 1))
	await wait(0.4)
	var top: float = float(P) * TILE
	var stood: Dictionary = GroundShadow.cast(player.foot_point(), player.on_ground)
	hold(KEY_W)
	await wait(0.22)
	release(KEY_W)
	var jumped: Dictionary = GroundShadow.cast(player.foot_point(), player.on_ground)
	var up: float = top - player.foot_point().y
	ok("прыжок: котик в воздухе, тень осталась на площадке", player.on_ground == false and up > 8.0 and not jumped.is_empty()
			and is_equal_approx(float(jumped["y"]), top) and float(jumped["k"]) < 1.0 and not stood.is_empty()
			and is_equal_approx(float(stood["k"]), 1.0) and absf(float(stood["y"]) - top) < 1.0,
			"над площадкой %.1f px; стоя %s, в прыжке %s" % [up, str(stood), str(jumped)])
	await wait(1.0)
	ok("приземлился — тень снова у ступней", player.on_ground
			and is_equal_approx(float(GroundShadow.cast(player.foot_point(), player.on_ground)["k"]), 1.0))
