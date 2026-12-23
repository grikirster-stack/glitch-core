class_name SkiPosts
extends Node2D
## Стальные стойки горнолыжного курорта (docs/ski.md): держат каменные столбы над проходами
## (World.SKI_POSTS). Только рисунок позади котиков — сквозь стойки ходят. Стойка видна, пока
## проход пуст, а над ним цел камень столба: игрок перестроил — стойки нет.

const STEEL: Color = Color("#7E8CA4")
const DARK: Color = Color("#5E6B78")
const FRAME: Color = Color("#2A2E38")
## Как часто сверяется с клетками, с.
const CHECK_EVERY: float = 0.5

var _x0: int = 0
var _gy: int = 0
## Какие стойки видны: бит на столб.
var _shown: int = -1
var _t: float = 0.0


func setup(x0: int, gy: int) -> void:
	_x0 = x0
	_gy = gy
	z_index = -1


func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0:
		return
	_t = CHECK_EVERY
	var now: int = standing()
	if now != _shown:
		_shown = now
		queue_redraw()


## Столбы, у которых проход свободен, а верх цел: бит k — World.SKI_POSTS[k].
func standing() -> int:
	var mask: int = 0
	for k in World.SKI_POSTS.size():
		var x: int = _x0 + World.SKI_POSTS[k]
		var ok: bool = World.get_tile(x, _gy - World.SKI_ARCH - 1) == IDs.T.STONE and World.is_solid_cell(Vector2i(x, _gy))
		for y in range(_gy - World.SKI_ARCH, _gy):
			ok = ok and World.get_tile(x, y) == IDs.T.AIR
		if ok:
			mask |= 1 << k
	return mask


## Та же мачта, что у опоры канатки (Pylon._draw): две стойки и лесенка между ними.
func _draw() -> void:
	var high: float = float(World.SKI_ARCH * World.TILE)
	for k in World.SKI_POSTS.size():
		if _shown < 0 or (_shown & (1 << k)) == 0:
			continue
		var left: float = float((_x0 + World.SKI_POSTS[k]) * World.TILE)
		var foot: float = float(_gy * World.TILE)
		draw_rect(Rect2(left + 3.0, foot - high, 2.0, high), STEEL)
		draw_rect(Rect2(left + 11.0, foot - high, 2.0, high), DARK)
		var y: float = foot - 7.0
		while y > foot - high + 3.0:
			draw_rect(Rect2(left + 5.0, y, 6.0, 1.0), STEEL.lightened(0.15))
			y -= 6.0
		# Подушка под камнем и основание на снегу.
		draw_rect(Rect2(left + 1.0, foot - high, 14.0, 2.0), DARK)
		draw_rect(Rect2(left + 1.0, foot - 3.0, 14.0, 3.0), FRAME)
