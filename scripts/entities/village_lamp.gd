class_name VillageLamp
extends Node2D
## Фонарь Мурграда по рисунку детей: столбик на каменной ножке, кронштейн, на нём
## фонарь с кольцом-ручкой, тёмной рамой и тёплым огоньком за янтарным стеклом.
## Стоит между участками улицы (World._place_street). Светит тёплым светом
## (World.add_light_source), огонёк чуть мерцает. Позиция — земля под столбиком.

## Фонарь (рисунок детей): o — контур, d/m/l — рама, g/y/Y/w — стекло и огонёк.
const LANTERN: PackedStringArray = [
	"...ooooo...",
	"..o.....o..",
	"..o.....o..",
	"...o...o...",
	"....ooo....",
	"....omo....",
	"..ooooooo..",
	".omllllldo.",
	"ooooooooooo",
	".odgdgdgdo.",
	".odyydyydo.",
	".odyYdYydo.",
	".odYwdwYdo.",
	".odYwwwYdo.",
	".odyYwYydo.",
	".odgyyygdo.",
	"ooooooooooo",
	".ommmmmmmo.",
	"..ooooooo..",
]
const COLS: Dictionary = {
	"o": Color("#2E2018"), "d": Color("#5A4030"), "m": Color("#7A5A40"), "l": Color("#9A7656"),
	"g": Color("#B8741E"), "y": Color("#F0B840"), "Y": Color("#FFDC6A"), "w": Color("#FFF6C8"),
}
const POST_H: int = 40
## Середина огонька от земли (для света и мерцания).
const FLAME: Vector2 = Vector2(9.0, -25.0)

static var _tex: ImageTexture = null
## Стекло и огонёк отдельно: их слой — материал эмиссии, ночью не темнеет.
static var _glass: ImageTexture = null
var _glow: Node2D = null
var _light: Dictionary = {}
var _t: float = 0.0
var _flick: float = 0.0


func _ready() -> void:
	z_index = 2
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_t = fmod(global_position.x * 0.37, 7.0)
	_light = World.add_light_source(global_position + FLAME, 64.0, 1.0)
	_glow = Node2D.new()
	_glow.name = "Glass"
	_glow.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_glow.draw.connect(_draw_glass)
	add_child(_glow)


func _exit_tree() -> void:
	World.remove_light_source(_light)
	_light = {}


func _process(delta: float) -> void:
	_t += delta
	# Слой эмиссии появляется после мира — материал берём, как только он есть.
	if _glow.material == null:
		var em: Node = get_tree().get_first_node_in_group("emission")
		if em != null:
			_glow.material = em.get("glow_material")
	var f: float = 1.0 if sin(_t * 9.0) + sin(_t * 23.0) * 0.6 > 0.9 else 0.0
	if f != _flick:
		_flick = f
		_glow.queue_redraw()


func _draw() -> void:
	if not PixelCanvas.can_draw():
		return
	if _tex == null:
		_tex = _bake()
		_glow.queue_redraw()
	draw_texture(_tex, Vector2(-4.0, -float(POST_H) - 4.0))


func _draw_glass() -> void:
	if not PixelCanvas.can_draw() or _glass == null:
		return
	_glow.draw_texture(_glass, Vector2(-4.0, -float(POST_H) - 4.0))
	if _flick > 0.0:
		# Огонёк дрогнул: сердцевина на пиксель выше.
		_glow.draw_rect(Rect2(FLAME + Vector2(-1.0, -2.0), Vector2(1.0, 1.0)), COLS["w"])


## Столбик, ножка, кронштейн и фонарь — одной картинкой.
static func _bake() -> ImageTexture:
	var w: int = 22
	var hgt: int = POST_H + 5
	var img: Image = Image.create_empty(w, hgt, false, Image.FORMAT_RGBA8)
	var base: int = hgt - 1   # строка земли
	var wood: Color = Color("#5E3A26")
	var wood_l: Color = Color("#8E623E")
	var out: Color = COLS["o"]
	# Каменная ножка.
	for y in range(base - 2, base + 1):
		for x in range(1, 8):
			var stone: Color = Color("#9C8E86") if (x + y) % 3 != 0 else Color("#7E7068")
			img.set_pixel(x, y, out if x == 1 or x == 7 or y == base - 2 else stone)
	# Столбик.
	for y in range(4, base - 2):
		img.set_pixel(3, y, out)
		img.set_pixel(4, y, wood)
		img.set_pixel(5, y, wood_l)
		img.set_pixel(6, y, out)
	# Шишечка сверху и кронштейн вправо.
	for x in range(2, 8):
		img.set_pixel(x, 3, out)
	img.set_pixel(4, 2, out)
	img.set_pixel(5, 2, out)
	for x in range(6, 15):
		img.set_pixel(x, 5, out)
		img.set_pixel(x, 6, wood if x < 14 else out)
	img.set_pixel(13, 7, out)
	# Фонарь висит на кольце под концом кронштейна; стекло — ещё и в свою картинку.
	var glass: Image = Image.create_empty(w, hgt, false, Image.FORMAT_RGBA8)
	var lx: int = 8
	var ly: int = 7
	for r in LANTERN.size():
		var row: String = LANTERN[r]
		for c in row.length():
			var ch: String = row[c]
			if ch == ".":
				continue
			var px: int = lx + c
			var py: int = ly + r
			if px < w and py < hgt:
				img.set_pixel(px, py, COLS[ch])
				if ch == "g" or ch == "y" or ch == "Y" or ch == "w":
					glass.set_pixel(px, py, COLS[ch])
	_glass = ImageTexture.create_from_image(glass)
	return ImageTexture.create_from_image(img)
