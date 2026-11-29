class_name LianaLayer
extends Node2D
## Лианы Мурры (хотелка ребёнка): свисают с потолков пещер и из-под крон. Рисует их
## один слой — только те, что в кадре, пиксель-артом в стиле мира. Список и проверка
## «лиана ещё висит» — в World (lianas, liana_len). По лиане лазают: W/S (Player).

const VINE: Color = Color("#6FAE6A")
const VINE_D: Color = Color("#4E8A52")
const LEAF: Color = Color("#8CC86A")
const BLOOM: Color = Color("#FFB0D0")

var cv = null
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
	cv = PixelCanvas.live(self)
	var t: float = float(World.TILE)
	for i in World.lianas.size():
		var l: Vector3i = World.lianas[i]
		var x: float = float(l.x) * t + t * 0.5
		if x < view.position.x or x > view.end.x:
			continue
		var top: float = float(l.y) * t
		if top > view.end.y or top + float(l.z) * t < view.position.y:
			continue
		var n: int = World.liana_len(i)
		if n <= 0:
			continue
		_vine(Vector2(x, top), n, i)


## Одна лиана: стебель волной, листики по очереди слева и справа, иногда цветок.
func _vine(top: Vector2, cells: int, seed_i: int) -> void:
	var length: float = float(cells) * float(World.TILE) - 2.0
	var y: float = 0.0
	var k: int = 0
	while y < length:
		# Низ лианы чуть качается.
		var sway: float = roundf(sin(_t * 1.6 + float(seed_i)) * (y / maxf(length, 1.0)) * 2.0)
		var wx: float = roundf(sin(y * 0.35 + float(seed_i)) * 1.0) + sway
		cv.draw_rect(Rect2(top.x - 1.0 + wx, top.y + y, 2.0, 2.0), VINE)
		cv.draw_rect(Rect2(top.x + 1.0 + wx, top.y + y, 1.0, 2.0), VINE_D)
		if k % 3 == 0:
			var side: float = -1.0 if (k / 3) % 2 == 0 else 1.0
			var lx: float = top.x + wx + (side * 3.0 if side > 0.0 else -5.0)
			cv.draw_rect(Rect2(lx, top.y + y, 3.0, 2.0), LEAF)
			cv.draw_rect(Rect2(lx + (2.0 if side > 0.0 else 0.0), top.y + y + 2.0, 1.0, 1.0), VINE_D)
		y += 2.0
		k += 1
	if (seed_i % 3) == 0:
		var tip: Vector2 = top + Vector2(roundf(sin(_t * 1.6 + float(seed_i)) * 2.0), length)
		cv.draw_rect(Rect2(tip.x - 2.0, tip.y, 4.0, 3.0), BLOOM)
		cv.draw_rect(Rect2(tip.x - 1.0, tip.y + 1.0, 1.0, 1.0), Color("#FFF0B0"))
