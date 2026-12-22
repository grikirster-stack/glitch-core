class_name LianaLayer
extends Node2D
## Лианы Мурры (хотелка ребёнка): свисают с потолков пещер и из-под крон. Рисует их
## один слой — только те, что в кадре, пиксель-артом в стиле мира. Список и проверка
## «лиана ещё висит» — в World (lianas, liana_len). По лиане лазают: W/S (Player).


## Перерисовываемся не каждый кадр, а раз в столько секунд: низ лианы качается ступенями в
## пиксель, чаще картинка не меняется. Блок на пути лианы виден через столько же.
const REDRAW_SEC: float = 0.1
## Рисуем лианы и за краем экрана, на столько px мира: камера едет между перерисовками.
const AHEAD: float = 256.0

var _t: float = 0.0
var _redraw_t: float = 0.0
## Что покрыто последним рисунком, px мира, и есть ли на нём лианы.
var _covered: Rect2 = Rect2()
var _any: bool = false


func _ready() -> void:
	z_index = 1
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _process(delta: float) -> void:
	_t += delta
	_redraw_t -= delta
	# Камера вышла за нарисованное — сразу: новый край не ждёт своей очереди.
	if _covered.encloses(OnScreen.view(self)) and _redraw_t > 0.0:
		return
	_redraw_t = REDRAW_SEC
	# Лиан вокруг нет: пустой рисунок пересобирать незачем, пока камера не уехала.
	if not _any and _covered.encloses(OnScreen.view(self)) and not _near(_covered):
		return
	queue_redraw()


## Есть ли лианы в куске мира box.
func _near(box: Rect2) -> bool:
	for l: Vector3i in World.lianas:
		if _box(l).intersects(box):
			return true
	return false


## Место лианы целиком, px мира, с запасом на листву.
static func _box(l: Vector3i) -> Rect2:
	var t: float = float(World.TILE)
	return Rect2(float(l.x) * t - 8.0, float(l.y) * t, t + 16.0, maxf(1.0, float(l.z)) * t)


func _draw() -> void:
	_covered = OnScreen.view(self).grow(AHEAD)
	_any = false
	var t: float = float(World.TILE)
	for i in World.lianas.size():
		var l: Vector3i = World.lianas[i]
		if not _box(l).intersects(_covered):
			continue
		_any = true
		if not PixelCanvas.can_draw():
			return
		var x: float = float(l.x) * t + t * 0.5
		var top: float = float(l.y) * t
		# Лиана-дорога висит кусками между блоками, поставленными у неё на пути (World.liana_runs).
		for run: Vector2i in World.liana_runs(i):
			_vine(Vector2(x, top + float(run.x) * t), run.y, i)


## Одна лиана по рисункам детей: звенья PixelFlora (стебель, листва в три тона;
## у одних — апельсины, у других — розовые цветочки). Низ чуть качается.
const KINDS: Array[String] = ["flower", "orange", "leaf"]


func _vine(top: Vector2, cells: int, seed_i: int) -> void:
	var tex: ImageTexture = PixelFlora.liana_segment(KINDS[seed_i % KINDS.size()])
	var length: float = float(cells) * float(World.TILE) - 2.0
	var y: float = 0.0
	while y < length:
		var seg: float = minf(32.0, length - y)
		var sway: float = roundf(sin(_t * 1.6 + float(seed_i)) * ((y + 16.0) / maxf(length, 1.0)) * 2.0)
		draw_texture_rect_region(tex, Rect2(top.x - 6.0 + sway, top.y + y, 12.0, seg), Rect2(0.0, 0.0, 12.0, seg))
		y += 32.0
