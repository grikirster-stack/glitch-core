class_name GroundShadow
extends RefCounted
## Тень существа на земле — плоская, ступенькой: широкая полоска и узкая под ней.
##
## Раньше тень рисовал сам рисунок существа, у своих ступней, где бы оно ни было: котик в
## прыжке нёс её под лапами по воздуху, а на краю уступа половина тени висела над обрывом.
## Теперь тень лежит на земле под существом. В воздухе она падает вниз, с высотой становится
## уже и бледнее, дальше REACH клеток до земли её нет. Под тенью должна быть земля: за краем
## уступа и у стены её не рисуем.
##
## Avatar грузят и меню, и тесты в режиме --script — без автозагрузок. Поэтому к World этот
## класс обращается только в функциях, которые зовут из мира.

## Дальше стольких клеток до земли тени не видно.
const REACH: int = 6
const COLOR: Color = Color(0, 0, 0, 0.28)
## Ширина тени стоящего котика: широкая полоска; узкая под ней короче на STEP.
const WIDE: float = 14.0
const STEP: float = 4.0
## На высоте REACH клеток тень сжата до этой доли ширины и во столько раз бледнее.
const FAR_SCALE: float = 0.5
const FAR_ALPHA: float = 0.5
## Ближе стольких px до земли существо стоит на ней, что бы ни говорила его физика.
const NEAR: float = 2.0


## Держит ли клетка тень: целая твёрдая клетка, горка или полублок.
static func holds(c: Vector2i) -> bool:
	return World.is_hero_solid_cell(c) or World.slope_at(c) != 0


## Мировая y верха земли в клетке c под точкой x (у горки и полублока — их поверхность).
static func top_of(c: Vector2i, x: float) -> float:
	var tile: float = float(World.TILE)
	var k: int = World.slope_at(c)
	if k != 0:
		return float(c.y + 1) * tile - DB.slope_height(k, clampf(x - float(c.x) * tile, 0.0, tile))
	return float(c.y) * tile


## Земля, что тянется от клетки (cx, row) в стороны без разрыва: мировые x её левого и
## правого края, не дальше cells клеток в каждую сторону. Клетка считается землёй, если она
## держит тень, а над ней не стена. Vector2(0, 0) — и под самой клеткой земли нет.
static func span(cx: int, row: int, cells: int) -> Vector2:
	if not _open_ground(cx, row):
		return Vector2.ZERO
	var left: int = cx
	while left > cx - cells and _open_ground(left - 1, row):
		left -= 1
	var right: int = cx
	while right < cx + cells and _open_ground(right + 1, row):
		right += 1
	var tile: float = float(World.TILE)
	return Vector2(float(left) * tile, float(right + 1) * tile)


static func _open_ground(x: int, row: int) -> bool:
	return holds(Vector2i(x, row)) and not World.is_hero_solid_cell(Vector2i(x, row - 1))


## Стоит ли существо на земле по клеткам мира: под ступнями feet, по центру или под краем
## тела (half — половина его ширины), земля ближе NEAR px. Для марионеток сети, у которых
## флага «на земле» нет.
static func stands(feet: Vector2, half: float = 5.0) -> bool:
	for dx in [0.0, -half, half]:
		var p: Vector2 = Vector2(feet.x + dx, feet.y + NEAR)
		var c: Vector2i = World.world_to_cell(p)
		if holds(c) and top_of(c, p.x) <= p.y:
			return true
	return false


## Куда ложится тень существа. feet — низ ступней по центру тела (мировые px), grounded —
## существо стоит (на клетке мира, на машине, в гондоле), half — половина ширины тени.
## {} — тени нет: под существом в воздухе нет земли на REACH клеток. Иначе:
##   y — мировая y верхней строки тени; k — 1 у стоящего, к 0 — чем выше над землёй;
##   x0, x1 — мировые x, между которыми под тенью есть земля (у стоящего не на клетках
##   мира — без границ).
static func cast(feet: Vector2, grounded: bool, half: float = WIDE * 0.5) -> Dictionary:
	var tile: float = float(World.TILE)
	var cells: int = int(ceil(half / tile)) + 1
	if grounded:
		# Стоит: тень у ступней. Режем её по земле под телом; центр может висеть над
		# обрывом — тогда земля под тем краем тела, что ещё на уступе.
		var row: int = int(floor((feet.y + 1.0) / tile))
		var cx: int = int(floor(feet.x / tile))
		for dx in [0, -1, 1]:
			var s: Vector2 = span(cx + dx, row, cells)
			if s != Vector2.ZERO and s.x <= feet.x + half and s.y >= feet.x - half:
				return {"y": feet.y, "k": 1.0, "x0": s.x, "x1": s.y}
		# Под ступнями не клетки мира (гондола, машина, горка под углом тела): как есть.
		return {"y": feet.y, "k": 1.0, "x0": -INF, "x1": INF}
	var col: int = int(floor(feet.x / tile))
	var first: int = int(floor(feet.y / tile))
	for k in REACH + 1:
		var c: Vector2i = Vector2i(col, first + k)
		if not holds(c):
			continue
		var top: float = top_of(c, feet.x)
		if top < feet.y - NEAR:
			continue   # ступни уже ниже этой поверхности (горка в той же клетке)
		var drop: float = maxf(0.0, top - feet.y)
		if drop > float(REACH) * tile:
			break
		var s2: Vector2 = span(col, first + k, cells)
		if s2 == Vector2.ZERO:
			s2 = Vector2(float(col) * tile, float(col + 1) * tile)   # под потолком: только своя клетка
		return {"y": top, "k": 1.0 - drop / (float(REACH) * tile), "x0": s2.x, "x1": s2.y}
	return {}


## Нарисовать тень существа на холсте canvas (его _draw, до поворотов и сдвигов рисунка).
## wide — ширина тени стоящего; step — рисовать ли под широкой полоской узкую. Возвращает
## то, что вернула cast (сценарии сверяют).
static func draw(canvas: Node2D, feet: Vector2, grounded: bool, wide: float = WIDE, color: Color = COLOR,
		step: bool = true) -> Dictionary:
	# Мира ещё нет (замер рисунка героя в тесте меню, существо вне сцены игры): земли под
	# тенью нет — и клеток, которые можно спросить, тоже.
	if World.tiles.is_empty():
		return {}
	var s: Dictionary = cast(feet, grounded, wide * 0.5)
	if s.is_empty():
		return s
	var k: float = float(s["k"])
	var col: Color = Color(color, color.a * lerpf(FAR_ALPHA, 1.0, k))
	# Ширина — чётная: полоски остаются симметричными в пикселях.
	var w1: float = maxf(4.0, roundf(wide * lerpf(FAR_SCALE, 1.0, k) * 0.5) * 2.0)
	var w2: float = maxf(2.0, w1 - STEP)
	var at: Vector2 = canvas.to_local(Vector2(feet.x, float(s["y"])))
	var x0: float = float(s["x0"]) - feet.x + at.x
	var x1: float = float(s["x1"]) - feet.x + at.x
	_strip(canvas, at.x - w1 * 0.5, at.x + w1 * 0.5, at.y, x0, x1, col)
	if step:
		_strip(canvas, at.x - w2 * 0.5, at.x + w2 * 0.5, at.y + 1.0, x0, x1, col)
	return s


## Полоска тени высотой 1 px от a до b, обрезанная по [x0, x1].
static func _strip(canvas: CanvasItem, a: float, b: float, y: float, x0: float, x1: float, col: Color) -> void:
	var left: float = maxf(a, x0)
	var right: float = minf(b, x1)
	if right - left >= 1.0:
		canvas.draw_rect(Rect2(left, y, right - left, 1.0), col)
