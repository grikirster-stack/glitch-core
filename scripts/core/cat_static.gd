extends RefCounted
## Шёрстка дыбом и золотые искорки из шортсов «Физика с котиками Мурры».
## Оба слоя рисуются в координатах Avatar. Раскладка общая, её не меняем.

const INK: Color = Color("#2A1E24")
const SPECK: Color = Color("#FFE7A0")

## Корень и направление прядки для взгляда вправо. Первые четыре идут от
## верха головы, остальные от торса. Макушка свободна для ушек и шапок.
const CHEEKS: int = 4
const TUFTS: Array[Vector4] = [
	Vector4(-7, 3, -1, -1), Vector4(6, 3, 1, -1),
	Vector4(-7, 7, -1, 0), Vector4(7, 7, 1, 0),
	Vector4(-9, 2, -1, 0), Vector4(-8, 4, -1, 1), # завиток хвоста
	Vector4(-4, 8, -1, 1), Vector4(3, 8, 1, 1),
]


static func fluff(c: CanvasItem, lay: Dictionary, fur: Color, facing: int, puff: float, t: float) -> void:
	if puff < 0.375 or not lay.has("head_v"):
		return
	var hy: float = (lay["head_v"] as Rect2).position.y
	var by: float = (lay["torso"] as Rect2).position.y
	var tick: int = floori(t * 12.0)
	for i in TUFTS.size():
		var s: Vector4 = TUFTS[i]
		# На каждом такте чуть длиннее только часть прядок.
		var length: int = roundi(puff * (4.0 if (tick + i * 3) % 5 < 2 else 3.0))
		if length < 2:
			continue
		var x: float = s.x if facing >= 0 else -s.x - 1.0
		var dx: float = s.z if facing >= 0 else -s.z
		var y: float = s.y + (hy if i < CHEEKS else by)
		# Две ступеньки с общим контуром и острым кончиком.
		var root: Rect2 = Rect2(x if dx > 0 else x - length + 2, y, length - 1, 2)
		var tip: Rect2 = Rect2(x + dx * (length - 1), y + s.w, 1, 1)
		c.draw_rect(root.grow(1.0), INK)
		c.draw_rect(tip.grow(1.0), INK)
		c.draw_rect(root, fur)
		c.draw_rect(tip, fur)


static func crackle(c: CanvasItem, lay: Dictionary, facing: int, puff: float, t: float) -> void:
	if puff <= 0.3 or not lay.has("head_v"):
		return
	var hy: float = (lay["head_v"] as Rect2).position.y
	var by: float = (lay["torso"] as Rect2).position.y
	var tick: int = floori(t * 14.0)
	# Две разные стороны на пике, затем одна затухающая искра.
	var glow: Color = Color(SPECK, minf(1.0, puff * 1.6))
	var cheek: int = tick % CHEEKS
	var flank: int = 7 if cheek % 2 == 0 else 4 + tick % 3
	for j in (2 if puff > 0.65 else 1):
		var i: int = cheek if j == 0 else flank
		var s: Vector4 = TUFTS[i]
		var x: float = s.x + s.z * roundf(4.0 + 2.0 * puff)
		var y: float = (hy if i < CHEEKS else by) + s.y + s.w * 2.0
		if facing < 0:
			x = -x - 1.0
		c.draw_rect(Rect2(x - 1, y, 3, 1), glow)
		c.draw_rect(Rect2(x, y - 1, 1, 3), glow)
		c.draw_rect(Rect2(x, y, 1, 1), Color.WHITE)
