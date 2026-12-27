class_name StarEchoArt
extends RefCounted
## Первое имя у озера. Начало координат — поверхность воды под ладонью.
## Как в третьей сказке, у лапы звёздный мех, у поющей головы — цвет лепестка.

const INK: Color = Color("#1E2440")
const LIGHT: Color = Color("#FFF4BE")
const PAD: Color = Color("#FFAEC9")
const FUR: Dictionary = {
	"o": INK, "h": Color("#849BE0"), "b": Color("#4A5C96"), "d": Color("#354474"),
	"p": PAD, "l": Color("#FFE1EC"), "u": Color("#D8809E"),
}
const FACE: Dictionary = {
	"o": INK, "h": Color.WHITE, "b": Color("#DBE6FF"), "d": Color("#97A4CC"), "p": PAD,
}
## Левые половины рисунков. У мордочки последний столбец проходит по середине носа.
const PAW_ROWS: PackedStringArray = [
	".........oooo.",
	"........ohhhho",
	".......ohbbbbd",
	".......ohhppbd",
	"..ooo..ohplppb",
	".ohhho.ohppppb",
	"ohbbbboobppppb",
	"ohhppbbobuppub",
	"ohplppbbbbuubb",
	"ohppppbbbbbbbb",
	"ohuppubbbbhhpp",
	".ohuubbbhhplpp",
	".ohbbbbhplpppp",
	"..ohbbhplppppp",
	"..ohbhplpppppp",
	"..ohbhpppppppp",
	"..ohbbpppppppp",
	"...ohbuppppppu",
	"...ohbbuuuuubb",
	"....ohbbbbbbbb",
	"....ohbbbbbbbb",
	".....ohbbbbbbb",
	".....ohbbbbbbb",
	"......ohbbbbbb",
	"......ohbbbbbb",
	"......ohbbbbbb",
	"......ohbbbbbb",
	"......ohbbddbb",
	"......ohbddddb",
	"......ohdddddd",
	"......ohdddddd",
	"......ohdddddd",
	"......ohdddddd",
	"......ohdddddd",
	"......ohdddddd",
]
const HEAD_ROWS: PackedStringArray = [
	".oo........",
	".oho.......",
	".ohho......",
	"ohbbho..ooo",
	"ohppbhoohhh",
	"ohpppbhbbbb",
	"ohbbbbbbbbb",
	"ohbbbbbbbbb",
	"ohbbbbbbbbb",
	"ohbbbbbbbbb",
	"ohbbbbbbbbb",
	"ohbbbbbbbbb",
	"ohbbbbbbbbb",
	".ohbbbbbbbb",
	"..ohbbbhhhh",
	"...odddhhhh",
	"....oooohhh",
	"........ooo",
]

static var _paw: ImageTexture
static var _head: ImageTexture


static func _bake(rows: PackedStringArray, palette: Dictionary, odd: bool) -> ImageTexture:
	var w: int = rows[0].length() * 2 - int(odd)
	var img: Image = Image.create_empty(w, rows.size(), false, Image.FORMAT_RGBA8)
	for y in rows.size():
		var row: String = rows[y]
		for x in w:
			var mark: String = row[mini(x, w - x - 1)]
			if mark != ".":
				var col: Color = palette[mark]
				if mark == "h" and x * 2 > w and not odd:
					col = palette["d"]
				img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


## Кончики пальцев над водой: на каждый слог они чуть приподнимаются, dip — ладонь хлопнула по зайчику.
static func tips(t: float, pulse: float, dip: float) -> float:
	return -66.0 + roundf(22.0 * dip + 1.5 * sin(t * 2.0) - 2.0 * pulse)


## Ладонь тянется вбок на lean: запястье стоит в воде, дальше всех уходят пальцы. Сдвиг на высоте y.
static func bend(lean: float, y: float) -> float:
	return 0.0 if lean == 0.0 else 2.0 * roundf(lean * pow(clampf(-y / 66.0, 0.0, 1.0), 1.6) * 0.5)


static func draw_paw(c: Node2D, tint: Color, t: float, pulse: float, awake: bool, named: bool,
		lean: float = 0.0, dip: float = 0.0) -> void:
	if not PixelCanvas.can_draw():
		return
	if _paw == null:
		_paw = _bake(PAW_ROWS, FUR, false)
	var glow: Color = tint.lightened(0.35) if awake else LIGHT
	_water(c, glow, t, pulse)
	# Запястье остаётся в воде. Ладонь гнётся рядами пикселей, одинаковый сдвиг — одним куском.
	var top: float = tips(t, pulse, dip)
	var row: float = 0.0
	while row < -top * 0.5:
		var side: float = bend(lean, top + row * 2.0)
		var till: float = row + 1.0
		while till < -top * 0.5 and bend(lean, top + till * 2.0) == side:
			till += 1.0
		till = minf(till, -top * 0.5)
		c.draw_texture_rect_region(_paw, Rect2(side - 28.0, top + row * 2.0, 56, (till - row) * 2.0), Rect2(0, row, 28, till - row))
		row = till
	c.draw_rect(Rect2(-15, -1, 31, 2), Color("#B5E5FFD1"))
	# Родинка-созвездие на запястье. Хлопнула — оно ушло под воду.
	for dot: Vector2 in [Vector2(-5, top + 44), Vector2(7, top + 49), Vector2(-1, top + 54)]:
		if dot.y < -2.0:
			dot.x += bend(lean, dot.y)
			if dot.y == top + 44:
				_spark(c, dot, 2.0, LIGHT)
			else:
				c.draw_rect(Rect2(dot, Vector2(2, 2)), LIGHT)
	var seed: Vector2 = Vector2(bend(lean, top + 28), top + 28)
	c.draw_circle(seed, 13.0 + 5.0 * pulse, Color(glow, 0.24))
	if named:
		# У первой рощи есть и здесь крохотный росток.
		c.draw_rect(Rect2(seed + Vector2(-1, -12), Vector2(2, 8)), Color("#69C798"))
		c.draw_rect(Rect2(seed + Vector2(-6, -13), Vector2(5, 3)), Color("#A5F6B4"))
		c.draw_rect(Rect2(seed + Vector2(1, -15), Vector2(6, 4)), Color("#69E4BD"))
		c.draw_rect(Rect2(seed + Vector2(4, -16), Vector2(4, 2)), Color("#D5FFD9"))
	draw_star(c, seed, 0.78 + 0.09 * sin(t * 3.0) + 0.32 * pulse)
	if awake:
		singer(c, Vector2(40.0 + bend(lean, -44.0), -44), tint, t, pulse)


## Даже без звука видно, что из звёзд над клавишами выглянул тот же певец.
static func draw_keys(c: Node2D, keys: int, beats: int, tint: Color, pulse: float) -> void:
	# Пространство сразу над крышкой нужно подсказке E.
	for i in beats:
		var dot := Vector2((i - (beats - 1) * 0.5) * 12.0, -30)
		if i < keys:
			draw_star(c, dot, 0.32)
		else:
			_spark(c, dot, 2.0, INK)
	if pulse > 0.0:
		singer(c, Vector2(0, -46), tint, Game.game_time, pulse)


static func singer(c: Node2D, origin: Vector2, tint: Color, t: float, pulse: float) -> void:
	if _head == null:
		_head = _bake(HEAD_ROWS, FACE, true)
	var at := origin + Vector2(0, roundf(2.0 * sin(t * 2.6) - 6.0 * pulse))
	var singing: bool = pulse > 0.35
	c.draw_circle(at, 14.0 + pulse * 4.0, Color(tint, 0.19 + pulse * 0.26))
	c.draw_texture(_head, at - Vector2(10, 10), tint.lightened(0.28))
	for side in [-1.0, 1.0]:
		var eye: Vector2 = at + Vector2(5.0 * float(side), 0)
		if singing or fposmod(t, 3.7) < 0.12:
			c.draw_rect(Rect2(eye + Vector2(-2, 0), Vector2(5, 1)), INK)
			c.draw_rect(Rect2(eye + Vector2(-1, -1), Vector2(3, 1)), INK)
		else:
			c.draw_rect(Rect2(eye - Vector2(1, 2), Vector2(3, 4)), INK)
			c.draw_rect(Rect2(eye - Vector2(1, 2), Vector2.ONE), Color.WHITE)
		c.draw_rect(Rect2(eye + Vector2(-1, 2), Vector2(3, 1)), PAD)
	c.draw_rect(Rect2(at + Vector2(-1, 1), Vector2(3, 1)), INK)
	if singing:
		c.draw_rect(Rect2(at + Vector2(-2, 2), Vector2(5, 4)), INK)
		c.draw_rect(Rect2(at + Vector2(-1, 4), Vector2(3, 2)), PAD)
		_spark(c, at + Vector2(14, -5), 3.0, LIGHT)
	else:
		c.draw_rect(Rect2(at + Vector2(0, 2), Vector2.ONE), INK)
		c.draw_rect(Rect2(at + Vector2(-2, 3), Vector2(2, 1)), INK)
		c.draw_rect(Rect2(at + Vector2(1, 3), Vector2(2, 1)), INK)


static func _water(c: Node2D, glow: Color, t: float, pulse: float) -> void:
	# Короткие полоски отражения сдвигаются вместе с волной.
	for i in 6:
		var x: float = roundf(3.0 * sin(t * 3.0 + float(i) * 1.7))
		var y: float = 2.0 + 2.0 * float(i)
		var a: float = 0.52 - float(i) * 0.075
		c.draw_rect(Rect2(x - 13, y, 26, 1), Color(FUR["b"], a))
		c.draw_rect(Rect2(x - 5, y, 10, 1), Color(glow, a + 0.3 * pulse))
	_ring(c, 21.0 + roundf(2.0 * sin(t * 2.0)), Color("#BCEDFFA6"))
	if pulse > 0.0:
		_ring(c, 23.0 + roundf(24.0 * (1.0 - pulse)), Color(glow, pulse))


static func _ring(c: Node2D, radius: float, col: Color) -> void:
	var half: float = roundf(radius * 0.6)
	var depth: float = roundf(radius * 0.17)
	c.draw_rect(Rect2(-half, depth, half * 2.0, 1), col)
	c.draw_rect(Rect2(-half, -depth, half * 2.0, 1), col)
	for i in range(int(depth) - 1, 0, -1):
		var span: float = roundf(radius * sqrt(1.0 - 0.64 * pow(float(i) / depth, 2.0)))
		c.draw_rect(Rect2(-span, i, span - half, 1), col)
		c.draw_rect(Rect2(half, i, span - half, 1), col)
		c.draw_rect(Rect2(-span, -i, span - half, 1), col)
		c.draw_rect(Rect2(half, -i, span - half, 1), col)
		half = span
	c.draw_rect(Rect2(-radius, -1, 2, 3), col)
	c.draw_rect(Rect2(radius - 2, -1, 2, 3), col)


static func _spark(c: Node2D, pos: Vector2, arm: float, col: Color) -> void:
	c.draw_rect(Rect2(pos.x - arm, pos.y, arm * 2.0 + 1.0, 1), col)
	c.draw_rect(Rect2(pos.x, pos.y - arm, 1, arm * 2.0 + 1.0), col)


static func draw_star(c: Node2D, pos: Vector2, scale_factor: float) -> void:
	if scale_factor <= 0.0:
		return
	var at: Vector2 = pos.round()
	var r: float = maxf(1.0, roundf(8.0 * scale_factor))
	c.draw_circle(at, r * 2.0, Color("#FFDB7024"))
	c.draw_circle(at, r * 1.2, Color("#FFB44159"))
	_spark(c, at, r + 2.0, Color("#FFE083"))
	var thin: float = roundf(r * 0.2)
	var mid: float = roundf(r * 0.52)
	c.draw_rect(Rect2(at.x - r, at.y - thin, r * 2.0 + 1.0, thin * 2.0 + 1.0), LIGHT)
	c.draw_rect(Rect2(at.x - mid, at.y - mid, mid * 2.0 + 1.0, mid * 2.0 + 1.0), LIGHT)
	c.draw_rect(Rect2(at.x - thin, at.y - r, thin * 2.0 + 1.0, r * 2.0 + 1.0), LIGHT)
	_spark(c, at, roundf(r * 0.68), Color.WHITE)
