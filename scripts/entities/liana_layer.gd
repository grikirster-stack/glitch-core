class_name LianaLayer
extends Node2D
## Лианы Мурры (хотелка ребёнка): свисают с потолков пещер и из-под крон. Рисует их
## один слой — только те, что в кадре, пиксель-артом в стиле мира. Список и проверка
## «лиана ещё висит» — в World (lianas, liana_len). По лиане лазают: W/S (Player).


var _t: float = 0.0


func _ready() -> void:
	z_index = 1
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	if not PixelCanvas.can_draw():
		return
	var vp: Viewport = get_viewport()
	if vp == null:
		return
	var view: Rect2 = vp.get_canvas_transform().affine_inverse() * vp.get_visible_rect()
	view = view.grow(32.0)
	var t: float = float(World.TILE)
	for i in World.lianas.size():
		var l: Vector3i = World.lianas[i]
		var x: float = float(l.x) * t + t * 0.5
		if x < view.position.x or x > view.end.x:
			continue
		var top: float = float(l.y) * t
		if top > view.end.y or top + float(l.z) * t < view.position.y:
			continue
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
