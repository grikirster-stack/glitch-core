class_name VillageLamp
extends Node2D
## Столбик фонаря Мурграда по рисунку детей: каменная ножка, деревянный столбик с
## шишечкой и кронштейн. Сам фонарь на кронштейне — обычный фонарь-светильник (тайл
## IDs.T.LIGHT_CRYSTAL, предмет «Фонарь»): он светит, его можно забрать копкой и повесить
## обратно — или куда угодно ещё (отзыв: «старые светильники остались, а новые не
## поставить и не забрать — оставляем один тип»). Ставит World._place_street: столбик
## в клетке lx, фонарь — в соседней клетке (side) на LANTERN_ROW клеток над землёй.
## Позиция — земля под столбиком, середина клетки.

## Ряд фонаря над землёй, клеток.
const LANTERN_ROW: int = 3
const OUT: Color = Color("#2E2018")
const WOOD: Color = Color("#5E3A26")
const WOOD_L: Color = Color("#8E623E")
const STONE: Color = Color("#9C8E86")
const STONE_D: Color = Color("#7E7068")

## Куда кронштейн: 1 — вправо, -1 — влево (справа домик).
var side: int = 1


func _ready() -> void:
	z_index = 1
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


## Клетка фонаря на кронштейне (тайл LIGHT_CRYSTAL): соседняя со столбиком по side, на
## LANTERN_ROW клеток над землёй. Позиция столбика — середина клетки, земля под ним.
func lantern_cell() -> Vector2i:
	var post: Vector2i = Vector2i(floori(position.x / float(World.TILE)), floori(position.y / float(World.TILE)))
	return Vector2i(post.x + side, post.y - LANTERN_ROW)


## Середина кольца фонаря на кронштейне, от земли под столбиком (px).
func hook() -> Vector2:
	var top: float = -float(LANTERN_ROW * World.TILE)
	return Vector2(15.0 if side > 0 else -17.0, top)


func _draw() -> void:
	if not PixelCanvas.can_draw():
		return
	var top: float = -float(LANTERN_ROW * World.TILE)   # верх клетки фонаря
	# Каменная ножка.
	draw_rect(Rect2(-4.0, -3.0, 8.0, 3.0), OUT)
	draw_rect(Rect2(-3.0, -2.0, 6.0, 2.0), STONE)
	draw_rect(Rect2(-1.0, -2.0, 1.0, 1.0), STONE_D)
	draw_rect(Rect2(2.0, -1.0, 1.0, 1.0), STONE_D)
	# Столбик до кронштейна и шишечка.
	draw_rect(Rect2(-2.0, top - 5.0, 4.0, -top + 2.0), OUT)
	draw_rect(Rect2(-1.0, top - 4.0, 1.0, -top + 1.0), WOOD)
	draw_rect(Rect2(0.0, top - 4.0, 1.0, -top + 1.0), WOOD_L)
	draw_rect(Rect2(-3.0, top - 6.0, 6.0, 1.0), OUT)
	draw_rect(Rect2(-1.0, top - 7.0, 2.0, 1.0), OUT)
	# Кронштейн к кольцу фонаря.
	var end_x: float = hook().x
	var x0: float = 1.0 if side > 0 else end_x
	var x1: float = end_x + 1.0 if side > 0 else -1.0
	draw_rect(Rect2(x0, top - 3.0, x1 - x0, 3.0), OUT)
	draw_rect(Rect2(x0, top - 2.0, x1 - x0, 1.0), WOOD)
