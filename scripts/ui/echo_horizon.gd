extends RefCounted
## Вокруг первой рощи растёт мир. Островки занимают места по очереди,
## поэтому уже знакомые крыши не переезжают, когда появляется новое имя.
## Точка каждого рисунка — середина нижнего ряда, высота считается от земли.

const PLACES: Array[Vector2i] = [
	Vector2i(41, 71), Vector2i(151, 77), Vector2i(71, 30),
	Vector2i(121, 33), Vector2i(18, 34), Vector2i(174, 37),
]
const GLINT := Color("#FFF7D6")
const GOLD := Color("#FFCA72")
const INK := Color("#3E3157")

var _img: Image
var _at: Vector2i
var _mark: int = 0
var _tint: Color
var _shade: Color
var _light: Color
var _dark: Color


func panorama(grove: Image, words: Array[Dictionary]) -> Image:
	_img = Image.create_empty(193, 91, false, Image.FORMAT_RGBA8)
	_img.fill(Color.TRANSPARENT)
	_img.blit_rect(grove, Rect2i(Vector2i.ZERO, grove.get_size()), Vector2i(60, 37))
	for i in mini(words.size(), PLACES.size()):
		var word := words[i]
		_at = PLACES[i]
		_mark = int(word["shape"])
		_palette(LightBud.tone_of(int(word["color"])))
		_island()
		_paint(_mark)
	return _img


func icon(shape: int, tint: Color) -> Image:
	_img = Image.create_empty(33, 29, false, Image.FORMAT_RGBA8)
	_img.fill(Color.TRANSPARENT)
	_at = Vector2i(16, 28)
	_palette(tint)
	_paint(shape)
	return _img


func _palette(tint: Color) -> void:
	_tint = tint
	_dark = INK.lerp(tint, 0.16)
	_shade = _dark.lerp(tint, 0.53)
	_light = tint.lerp(GLINT, 0.62)


## У непрозрачных пикселей панорамы альфа хранит 255 − номер формы.
## Для глазок вычитаем ещё 16. Шейдер SkyBackdrop зажигает только поющий
## островок. В отдельной миниатюре _mark равен нулю, альфа обычная.
func _r(x: int, h: int, w: int, height: int, col: Color) -> void:
	col.a = float(255 - _mark) / 255.0
	_img.fill_rect(Rect2i(_at.x + x, _at.y - h - height + 1, w, height), col)


func _star(x: int, h: int) -> void:
	_r(x - 1, h, 3, 1, GLINT)
	_r(x, h - 2, 1, 5, GLINT)


func _island() -> void:
	# Обломанный уступ, две жилки цвета лепестка и свисающие корешки.
	_r(-17, -2, 35, 2, _dark)
	_r(-14, -4, 29, 2, _dark)
	_r(-10, -6, 21, 2, _dark)
	_r(-6, -8, 13, 2, _dark)
	_r(-2, -10, 5, 2, _dark)
	_r(-15, -3, 7, 2, _shade)
	_r(-11, -5, 4, 2, _shade)
	_r(9, -8, 2, 5, _shade)
	_r(12, -6, 1, 3, _shade)
	_r(-3, -9, 3, 2, _shade)
	_r(-18, -1, 37, 1, _light)
	_r(-14, 0, 29, 1, _tint)
	_mark += 16
	_r(-5, -5, 2, 3, INK)
	_r(4, -5, 2, 3, INK)
	_mark -= 16
	_r(-1, -6, 3, 1, _light)
	_r(-12, -8, 1, 2, _light)
	_r(10, -11, 1, 1, GLINT)


func _paint(shape: int) -> void:
	match shape:
		1: _lake()
		2: _cottage()
		3: _market()
		4: _mountain()
		5: _bridge()
		6: _gate()
		7: _beacon()
		8: _mill()


func _lake() -> void:
	# Камыши и маленький парус на зеркальной воде.
	for reed: Vector2i in [Vector2i(-13, 10), Vector2i(-10, 14), Vector2i(12, 12)]:
		_r(reed.x, 3, 1, reed.y - 3, _dark)
		_r(reed.x - 1, reed.y, 3, 4, _shade)
		_r(reed.x - 1, reed.y + 2, 1, 2, _light)
	_r(-14, 1, 29, 7, _dark)
	_r(-16, 3, 33, 3, _shade)
	_r(-13, 2, 27, 5, _tint)
	_r(-9, 6, 19, 2, _light)
	_r(-11, 4, 8, 1, GLINT)
	_r(1, 3, 7, 1, _light)
	_r(-3, 6, 10, 2, _dark)
	_r(-5, 8, 14, 1, INK)
	_r(1, 9, 1, 15, _dark)
	_r(2, 22, 5, 2, GOLD)
	for i in 6:
		_r(-1 - i, 9 + (5 - i) * 2, i + 2, 2, GLINT)
		_r(2, 9 + (5 - i) * 2, i + 1, 2, _shade)
	_star(11, 21)


func _cottage() -> void:
	# Резные края кровли, круглое окошко и три клубка дыма из трубы.
	_r(-11, 0, 23, 12, _dark)
	_r(-10, 0, 16, 10, _light)
	_r(6, 0, 5, 10, _shade)
	_r(-2, 0, 5, 7, _dark)
	_r(-1, 7, 3, 1, _dark)
	_r(1, 3, 1, 1, GOLD)
	for x: int in [-9, 4]:
		_r(x, 3, 5, 5, _dark)
		_r(x + 1, 4, 3, 3, GOLD)
		_r(x + 1, 5, 1, 2, GLINT)
	_r(6, 13, 4, 8, _dark)
	_r(5, 20, 6, 2, _shade)
	_r(7, 23, 3, 2, _light)
	_r(10, 25, 4, 2, GLINT)
	_r(14, 28, 2, 1, _light)
	for i in 7:
		var half := 14 - 2 * i
		_r(-half, 10 + 2 * i, 2 * half + 1, 2, _dark)
		_r(-half + 1, 11 + 2 * i, half, 2, _tint)
		_r(1, 11 + 2 * i, half, 2, _shade)
		_r(-half + 1, 12 + 2 * i, 2, 1, _light)
	_r(-1, 14, 3, 4, GLINT)
	_r(-2, 15, 5, 2, GOLD)
	_star(-10, 21)


func _market() -> void:
	# Полосатый шатёр, гирлянда фонариков и горки фруктов на прилавке.
	for side: int in [-1, 1]:
		_r(11 * side - 1, 0, 2, 15, _dark)
		_r(14 * side, 9, 1, 5, _dark)
		_r(14 * side - 1, 6, 3, 4, GOLD)
		_r(14 * side, 7, 1, 2, GLINT)
	_r(-10, 0, 21, 5, _shade)
	_r(-12, 4, 25, 2, _dark)
	for i in 5:
		_r(-9 + i * 4, 6, 3, 2, GOLD if i % 2 == 0 else _tint)
		_r(-8 + i * 4, 8, 1, 1, _light)
		_r(-12 + i * 5, 11, 5, 4, _tint if i % 2 == 0 else _light)
		_r(-11 + i * 5, 10, 3, 1, _shade)
	for i in 5:
		var w := 13 - i * 2
		_r(-w, 15 + i, 2 * w + 1, 1, _shade)
		_r(-w / 2, 15 + i, w, 1, _light)
		_r(-w / 4, 15 + i, w / 2 + 1, 1, _tint)
	_r(0, 20, 1, 7, _dark)
	_r(1, 23, 5, 4, _tint)
	_r(6, 24, 2, 2, _shade)
	_star(-10, 23)


func _mountain() -> void:
	# Два разных по высоте перевала с ломаной снеговой линией.
	for peak: Vector2i in [Vector2i(7, 8), Vector2i(-4, 12)]:
		for i in peak.y:
			var h := (peak.y - i - 1) * 2
			_r(peak.x - i, h, i + 1, 2, GLINT if i < 4 else _tint)
			_r(peak.x + 1, h, i + 1, 2, _light if i < 4 else _shade)
			_r(peak.x + i + 1, h, 1, 2, _dark)
		_r(peak.x - 2, peak.y * 2 - 11, 2, 3, GLINT)
		_r(peak.x + 2, peak.y * 2 - 10, 2, 2, _light)
	_r(-13, 2, 7, 2, _light)
	_r(-15, 1, 5, 2, _shade)
	_star(4, 24)


func _bridge() -> void:
	# Два пилона и провисающие канаты с вертикальными подвесами.
	_r(-15, 0, 31, 2, _shade)
	_r(-8, 1, 7, 1, _light)
	_r(3, 0, 6, 1, _tint)
	for side: int in [-1, 1]:
		_r(side * 10 - 2, 1, 5, 20, _dark)
		_r(side * 10 - 1, 1, 2, 20, _tint)
		_r(side * 10 - 2, 20, 5, 2, _light)
		_r(side * 10 - 1, 22, 3, 2, GOLD)
		for i in 6:
			var h := 13 + i * i / 4
			_r(side * i * 2 - 1, h, 3, 1, _dark)
			_r(side * i * 2, 9, 1, h - 9, _shade)
			_r(side * (10 + i), 18 - 2 * i, 1, 2, _dark)
	_r(-16, 6, 33, 3, _dark)
	_r(-16, 8, 33, 1, _light)
	_r(-14, 7, 29, 1, _tint)
	_star(0, 21)


func _gate() -> void:
	# В проёме на фоне неба висит четырёхлучевая звезда.
	for side: int in [-1, 1]:
		_r(10 * side - 3, 0, 7, 19, _dark)
		_r(10 * side - 2, 2, 4, 17, _shade)
		_r(10 * side - 2, 3, 1, 15, _light)
		_r(10 * side - 4, 0, 9, 3, _tint)
		_r(10 * side - 4, 16, 9, 3, _tint)
		_r(10 * side - 1, 19, 3, 5, GOLD)
		_r(10 * side, 23, 1, 3, GLINT)
	_r(-9, 16, 19, 5, _dark)
	_r(-7, 19, 15, 4, _shade)
	_r(-4, 22, 9, 3, _tint)
	_r(-1, 20, 3, 6, _light)
	_r(-5, 8, 11, 1, _tint)
	_r(0, 2, 1, 13, _tint)
	_r(-1, 7, 3, 3, GOLD)
	_star(0, 8)


func _beacon() -> void:
	# Свет из фонарной комнаты ложится двумя ступенчатыми полосками.
	for i in 5:
		var w := 7 - i
		_r(-w, 3 * i, 2 * w + 1, 3, _dark)
		_r(1 - w, 3 * i, w + 1, 3, _light if i % 2 else _tint)
		_r(2, 3 * i, w - 2, 3, _shade)
	_r(-6, 15, 13, 2, _dark)
	_r(-4, 17, 9, 6, _dark)
	_r(-3, 17, 7, 5, GOLD)
	_r(-1, 18, 3, 4, GLINT)
	_r(-6, 23, 13, 2, _shade)
	_r(-3, 25, 7, 2, _tint)
	_r(-1, 27, 3, 2, _light)
	for side: int in [-1, 1]:
		for i in 3:
			_r((7 + 4 * i) * side - 1, 19 - i, 3, 1 + 2 * i, _light)
	_star(-11, 9)


func _mill() -> void:
	# Четыре лопасти, загнутые в одну сторону.
	_r(-8, 0, 17, 11, _dark)
	_r(-7, 1, 11, 9, _light)
	_r(4, 1, 3, 9, _shade)
	_r(-2, 0, 5, 6, _dark)
	_r(-1, 1, 2, 3, GOLD)
	for i in 5:
		_r(-8 + i, 11 + i, 17 - i * 2, 1, _shade)
	for side: int in [-1, 1]:
		for i in range(1, 12):
			var x: int = side * i
			_r(x - 1, 15 + x, 3, 2, _dark)
			_r(x - 1, 15 - x, 3, 2, _dark)
			if i >= 5:
				_r(x + side - 1, 15 + x, 4, 2, _tint)
				_r(x + side, 15 + x, 2, 1, _light)
				_r(x - side - 2, 15 - x, 4, 2, _tint)
				_r(x - side, 15 - x, 2, 1, _light)
	_r(-3, 13, 7, 5, _dark)
	_r(-2, 14, 5, 3, GOLD)
	_r(-1, 15, 2, 2, GLINT)
