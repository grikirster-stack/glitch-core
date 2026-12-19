class_name Garlands
extends RefCounted
## Гирлянда — провод для света (#1525; docs/logic.md, «Гирлянда: огонёк бежит по фонарикам»).
##
## Фонарики гирлянды (тайл GARLAND), висящие вплотную в ряд, — одна нитка: проволока по верху
## клетки срастает соседей. Луч — тонкий луч огонька или сильный — прошёл сквозь фонарик: его
## цвет входит в нитку и бежит огоньком к соседям в обе стороны, по фонарику за такт логики
## (Balance.GARLAND_STEP_TICKS), до конца нитки. Пока луч горит, огоньки входят каждый такт —
## нитка заливается целиком; мигалка перед фонариком даёт бегущие огоньки, кнопка — один огонёк,
## «Радужная лампа» — бегущую радугу. Встретились огоньки двух лучей — цвета складываются, как у
## луча (побитовое ИЛИ).
##
## Нитка без огоньков дольше QUIET_TICKS тактов снова светит, как фонарь, — тёплым. Свет мира
## (World.lights) от огоньков не меняется: огоньки — рисунок (WorldFX), светятся ночью цветом луча.
##
## Считает каждый процесс по общему такту (Beams.clock) и своей карте луча, как мигалку и задержку:
## пакетов нет, сохранения нет — огоньки живут секунду-другую.

## Нитка в работе дольше стольких тактов без огоньков — снова тёплая (2 с).
const QUIET_TICKS: int = 20
## Длиннее нитку не ведём: дальше — как будто её край (страховка от гирлянды через весь мир).
const MAX_LEN: int = 96

## Нитки в работе: Vector2i(левый фонарик, ряд) → {n, right, left, lit, quiet}. right и left —
## огоньки, бегущие вправо и влево (маска цвета на фонарик), lit — что горит сейчас.
var lines: Dictionary = {}
## Растёт, когда огоньки на нитках сменились: WorldFX перерисовывает фонарики.
var rev: int = 0
## Сколько тактов сделано (проверки).
var steps: int = 0
## Входы ниток с прошлого перестроения луча: клеток луча сотни, а меняются они редко.
## Пересчёт — когда луч перестроился (beams_rev) и раз в FEEDS_REFRESH тактов: фонарик могли
## повесить в луч, не трогая сам луч.
const FEEDS_REFRESH: int = 10
var _feeds_cache: Dictionary = {}
var _feeds_rev: int = -1
var _feeds_age: int = 0


## Забыть нитки (загрузка забега, новый мир).
func clear() -> void:
	if not lines.is_empty():
		rev += 1
	lines.clear()
	_feeds_cache = {}
	_feeds_rev = -1


## Что горит в фонарике cell: маска цвета луча; 0 — не горит или нитка не в работе.
func color_at(cell: Vector2i) -> int:
	for key in lines:
		var k: Vector2i = key
		if k.y == cell.y and cell.x >= k.x and cell.x < k.x + int(lines[key]["n"]):
			return int((lines[key]["lit"] as PackedByteArray)[cell.x - k.x])
	return 0


## В работе ли нитка, где висит фонарик cell (его огоньки рисует WorldFX, а не тайл).
func busy(cell: Vector2i) -> bool:
	for key in lines:
		var k: Vector2i = key
		if k.y == cell.y and cell.x >= k.x and cell.x < k.x + int(lines[key]["n"]):
			return true
	return false


## Такт логики: огоньки сдвигаются на фонарик, в фонарики на луче входят новые. cells — карта
## луча последнего перестроения (Beams.cells: клетка → маска цвета), beams_rev — его номер
## (Beams.changed; −1 — считать заново).
func step(tick: int, cells: Dictionary, beams_rev: int = -1) -> void:
	steps += 1
	_feeds_age += 1
	if beams_rev < 0 or beams_rev != _feeds_rev or _feeds_age >= FEEDS_REFRESH:
		_feeds_cache = _feeds(cells)
		_feeds_rev = beams_rev
		_feeds_age = 0
	var feeds: Dictionary = _feeds_cache
	for key in feeds:
		if not lines.has(key):
			lines[key] = _new_line(_run_len(key))
	if lines.is_empty():
		return
	var move: bool = posmod(tick, maxi(Balance.GARLAND_STEP_TICKS, 1)) == 0
	var changed: bool = false
	for key in lines.keys():
		var ln: Dictionary = lines[key]
		var n: int = _run_len(key)
		if n <= 0:
			# Нитку разобрали или она выросла влево: левого края здесь больше нет.
			lines.erase(key)
			changed = true
			continue
		if n != int(ln["n"]):
			ln = _new_line(n)
			lines[key] = ln
			changed = true
		var right: PackedByteArray = ln["right"]
		var left: PackedByteArray = ln["left"]
		if move:
			for i in range(n - 1, 0, -1):
				right[i] = right[i - 1]
			right[0] = 0
			for i in range(0, n - 1):
				left[i] = left[i + 1]
			left[n - 1] = 0
		var feed: Dictionary = feeds.get(key, {})
		for x in feed:
			var i: int = int(x) - (key as Vector2i).x
			if i >= 0 and i < n:
				right[i] = right[i] | int(feed[x])
				left[i] = left[i] | int(feed[x])
		var lit: PackedByteArray = ln["lit"]
		var any: bool = false
		for i in n:
			var c: int = (right[i] | left[i]) & 7
			if c != lit[i]:
				lit[i] = c
				changed = true
			if c != 0:
				any = true
		ln["right"] = right
		ln["left"] = left
		ln["lit"] = lit
		if any or not feed.is_empty():
			ln["quiet"] = 0
		else:
			ln["quiet"] = int(ln["quiet"]) + 1
			if int(ln["quiet"]) > QUIET_TICKS:
				lines.erase(key)
				changed = true
	if changed:
		rev += 1


## Фонарики на луче по ниткам: Vector2i(левый фонарик, ряд) → {x: маска}.
func _feeds(cells: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	# Горячий путь: клеток луча сотни, такт — десять раз в секунду. Тайл — прямо из массива мира.
	var tiles: PackedByteArray = World.tiles
	var w: int = World.W
	var garland: int = IDs.T.GARLAND
	for c in cells:
		var cell: Vector2i = c
		var idx: int = cell.y * w + cell.x
		if idx < 0 or idx >= tiles.size() or tiles[idx] != garland:
			continue
		var key: Vector2i = Vector2i(_left_end(cell), cell.y)
		if not out.has(key):
			out[key] = {}
		var feed: Dictionary = out[key]
		feed[cell.x] = int(feed.get(cell.x, 0)) | (int(cells[c]) & 7)
	return out


## Левый фонарик нитки, где висит фонарик cell.
static func _left_end(cell: Vector2i) -> int:
	var x: int = cell.x
	var k: int = 0
	while k < MAX_LEN and x > 0 and World.get_tile_v(Vector2i(x - 1, cell.y)) == IDs.T.GARLAND:
		x -= 1
		k += 1
	return x


## Сколько фонариков в нитке, что начинается фонариком key; 0 — это уже не её левый край.
static func _run_len(key: Vector2i) -> int:
	if World.get_tile_v(key) != IDs.T.GARLAND:
		return 0
	if key.x > 0 and World.get_tile_v(Vector2i(key.x - 1, key.y)) == IDs.T.GARLAND:
		return 0
	var n: int = 1
	while n < MAX_LEN and key.x + n < World.W and World.get_tile_v(Vector2i(key.x + n, key.y)) == IDs.T.GARLAND:
		n += 1
	return n


static func _new_line(n: int) -> Dictionary:
	var right: PackedByteArray = PackedByteArray()
	right.resize(maxi(n, 0))
	var left: PackedByteArray = PackedByteArray()
	left.resize(maxi(n, 0))
	var lit: PackedByteArray = PackedByteArray()
	lit.resize(maxi(n, 0))
	return {"n": n, "right": right, "left": left, "lit": lit, "quiet": 0}


# ------------------------------------------------------------------ РИСУНОК

## Бумажный фонарик в огоньке: бумага и свет — цветом луча (он в Emission.glow_colors — ночью
## светится сам), огонёк — белым. Нитка в работе, а фонарик не горит — тёмная бумага.
const DARK_PAPER: Color = Color("#4A3A33")
const DARK_LIGHT: Color = Color("#5A463C")
const DARK_CORE: Color = Color("#6B5547")

static var _art: Dictionary = {}


## Прямоугольники рисунка фонарика (DB.GARLAND_ART) по буквам: y — бумага, h — свет, c — огонёк.
## Строки слиты в отрезки: фонарик — два десятка прямоугольников.
static func art_rects() -> Dictionary:
	if not _art.is_empty():
		return _art
	var out: Dictionary = {"y": [], "h": [], "c": []}
	for y in DB.GARLAND_ART.size():
		var row: String = DB.GARLAND_ART[y]
		var x: int = 0
		while x < row.length():
			var ch: String = row[x]
			var x1: int = x
			while x1 < row.length() and row[x1] == ch:
				x1 += 1
			if out.has(ch):
				(out[ch] as Array).append(Rect2(float(x), float(y), float(x1 - x), 1.0))
			x = x1
	_art = out
	return _art


## Нарисовать фонарик клетки с левым верхним углом at: mask — огонёк (0 — тёмный).
static func draw_lantern(ci: CanvasItem, at: Vector2, mask: int) -> void:
	var rects: Dictionary = art_rects()
	var paper: Color = Beams.COLOR[mask & 7] if mask != 0 else DARK_PAPER
	var glow: Color = Beams.COLOR[mask & 7] if mask != 0 else DARK_LIGHT
	var core: Color = Color.WHITE if mask != 0 else DARK_CORE
	for r in rects["y"]:
		ci.draw_rect(Rect2((r as Rect2).position + at, (r as Rect2).size), paper)
	for r in rects["h"]:
		ci.draw_rect(Rect2((r as Rect2).position + at, (r as Rect2).size), glow)
	for r in rects["c"]:
		ci.draw_rect(Rect2((r as Rect2).position + at, (r as Rect2).size), core)
