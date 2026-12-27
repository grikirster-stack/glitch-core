extends RefCounted
## Небо над местом посадки. Реальные семь вещей видны со стороны нового
## берега. Две оставшиеся формы обводим по их собственным силуэтам.
const EchoHorizon = preload("res://scripts/ui/echo_horizon.gd")
const SKY := Color("#10102D")
const PEACH := Color("#FFB779")
const WATER := Color("#315890")
const GRASS := Color("#245968")
const INK := Color("#251E42")
var _clouds: Texture2D
var _grass: Texture2D
var _islands: Array[Texture2D] = []
var _colors: Array[int] = []
var _seeded := RandomNumberGenerator.new()


func _init() -> void:
	_seeded.seed = Game.voyage.home_seed
	_clouds = _landscape()
	_grass = _meadow()
	var known := [0]
	_colors.append(Game.star_song.color)
	for word in Game.star_song.words:
		_colors.append(word.color)
		known.append(word.shape)
	for i in known.size():
		_islands.append(SkyBackdrop.shape_icon(known[i], LightBud.tone_of(_colors[i])))
	for shape in StarEchoSong.SHAPES.size():
		if not known.has(shape):
			_islands.append(_outline(shape))


static func _outline(shape: int) -> Texture2D:
	var src := EchoHorizon.new().icon(shape, Color.WHITE)
	var edge := Image.create_empty(src.get_width(), src.get_height(), false, Image.FORMAT_RGBA8)
	for y in src.get_height():
		for x in src.get_width():
			if src.get_pixel(x, y).a == 0.0 or (x + y) % 4 >= 2:
				continue
			for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				var p: Vector2i = Vector2i(x, y) + d
				if not Rect2i(Vector2i.ZERO, src.get_size()).has_point(p) or src.get_pixelv(p).a == 0:
					edge.set_pixel(x, y, Color("#FFE3B8"))
					break
	return ImageTexture.create_from_image(edge)


func _landscape() -> Texture2D:
	var img := Image.create_empty(512, 200, false, Image.FORMAT_RGBA8)
	for y in 200:
		var col := SKY.lerp(Color("#554889"), smoothstep(0, 94, y))
		col = col.lerp(PEACH, smoothstep(73, 147, y))
		if y >= 142:
			col = Color("#D67E91").lerp(WATER, smoothstep(142, 175, y))
		img.fill_rect(Rect2i(0, y, 512, 1), col)
	for i in 315:
		var light := Color("#FFEED6") if i % 4 == 0 else Color("#ADA1D7")
		img.set_pixel(_seeded.randi_range(0, 511), _seeded.randi_range(0, 108), light)
	for i in 23:
		var x := _seeded.randi_range(0, 508)
		var y := _seeded.randi_range(87, 130)
		var cloud := Color("#FFCCA3").lerp(Color("#A475AC"), clampf((134 - y) / 48.0, 0, 1))
		for p in 5:
			img.fill_rect(Rect2i(x - p * 6, y + p, 12 + _seeded.randi_range(0, 32), 1), cloud)
		img.fill_rect(Rect2i(x - 24, y + 7, 45, 1), cloud)
	for layer in 3:
		var color := Color("#B46390").lerp(Color("#423C79"), layer * 0.47)
		for x in 512:
			var h := sin(x * 0.043 + layer * 2.4) * 6 + sin(x * 0.104 + layer) * 2
			h += absf(x - 256.0) * 0.051
			var height := maxi(1, roundi(h + 14 - 5 * layer) + _seeded.randi_range(0, 1))
			img.fill_rect(Rect2i(x, 143 - height, 1, height), color)
	for i in 235:
		var x := _seeded.randi_range(0, 511)
		var y := _seeded.randi_range(143, 191)
		var light := Color("#FFDE97") if absi(x - 256) < 38 + (y - 142) else Color("#9982BD")
		img.fill_rect(Rect2i(x, y, _seeded.randi_range(2, 15), 1), light)
	return ImageTexture.create_from_image(img)


func _meadow() -> Texture2D:
	var img := Image.create_empty(512, 96, false, Image.FORMAT_RGBA8)
	for x in 512:
		var top := _seeded.randi_range(8, 11)
		var deep := roundi(33 + 3 * sin(x * 0.05)) + _seeded.randi_range(-1, 2)
		img.fill_rect(Rect2i(x, top, 1, 96 - top), INK)
		img.fill_rect(Rect2i(x, top, 1, deep - top), GRASS)
		img.fill_rect(Rect2i(x, top, 1, 5), Color("#73C577"))
		img.fill_rect(Rect2i(x, top, 1, 2), Color("#C7E879"))
		img.fill_rect(Rect2i(x, deep, 1, _seeded.randi_range(1, 8)), Color("#263B59"))
	for i in 720:
		var x := _seeded.randi_range(0, 511)
		var y := _seeded.randi_range(12, 31)
		img.fill_rect(Rect2i(x, y, _seeded.randi_range(1, 6), 1), Color("#418673") if i % 3 else Color("#253559"))
	for i in 89:
		var x := _seeded.randi_range(1, 510)
		var y := _seeded.randi_range(2, 10) if i % 2 else _seeded.randi_range(27, 35)
		img.fill_rect(Rect2i(x, y, 1, 7), Color("#6FA359"))
		img.fill_rect(Rect2i(x - 1, y + 3, 3, 1), Color("#ADDC66"))
		img.fill_rect(Rect2i(x - 1, y, 3, 2), Color("#FFB090") if i % 3 else Color("#FFE989"))
		img.set_pixel(x, y - 1, Color("#FFFBE3"))
	return ImageTexture.create_from_image(img)


func draw(c: Control, room: Rect2, ground: float, z: float, mask: int, t: float, reply: float) -> void:
	c.draw_rect(Rect2(Vector2.ZERO, c.size), INK)
	c.draw_texture_rect(_clouds, Rect2(0, 0, c.size.x, ground), false)
	var grass_w := maxf(c.size.x, 512 * z)
	c.draw_texture_rect(_grass, Rect2((c.size.x - grass_w) * 0.5, ground - 23 * z, grass_w, 96 * z), false)
	var space := ground - room.position.y
	var low := room.size.y < 380
	var k := minf(room.size.x / (618.0 if low else 431.0), space / (192.0 if low else 160.0))
	var mid := room.get_center().x
	for i in _islands.size():
		var known := i < _colors.size()
		var active := known and _colors[i] == mask
		var ix := (1.0 if i % 2 == 0 else -1.0) * (1.0 + floorf((i - 1) / 2.0)) if i > 0 else 0.0
		var stride := 61.0 if low else 45.0
		var px := mid + (ix * stride + signf(ix) * (44.0 if low else 17.0)) * k
		var py := room.position.y + space * (0.32 if i == 0 else 0.41 - 0.11 * sin(i * 1.65))
		if low:
			py = room.position.y + space * (0.41 if i == 0 else 0.46 - 0.061 * sin(i * 1.65))
		var at := Vector2(px, py + sin(t * 1.7 + i) * 1.6 * k).round()
		if active or (not known and reply > 0.0):
			var hue := LightBud.tone_of(mask).lightened(0.35) if known else Color("#FFDB96")
			if not known:
				RollCallFx.star(c, at, hue, k * (6.0 if GlitchFx.calm else 7 + 7 * reply))
			for j in 6:
				c.draw_circle(at, k * (37 - j * 4), Color(hue, 0.055))
			for j in 6:
				var p := at + Vector2.UP.rotated(j * TAU / 6 + t * 0.16) * k * (36 if i == 0 else 23)
				RollCallFx.star(c, p, Color("#FFEC9B"), k * 1.65)
		if i != 0:
			var base := at + Vector2(0, 14 * k)
			for j in 5:
				var half := (17 - 3 * j) * k
				var col := Color("#544073") if j else Color("#FFC381")
				c.draw_rect(Rect2(base.x - half, base.y + j * 2 * k, 2 * half, ceilf(2 * k)), col)
		var size := _islands[i].get_size() * k
		c.draw_texture_rect(_islands[i], Rect2((at - size * 0.5).round(), size), false)
	for i in 29:
		var pos := Vector2(c.size.x * fposmod(0.348 * i + t * 0.004, 1.0),
				ground - z * (13.0 + posmod(i * 23, 55) + 2.0 * sin(t + i)))
		c.draw_circle(pos, 0.74 * z, Color("#FFE895", 0.62 + 0.29 * sin(t * 2 + i)))
