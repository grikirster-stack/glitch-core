extends RefCounted
## Гость дремлет в кресле. На вдохе приподнимается мантия, на слоге
## светится застёжка и из-под усов вылетает нота цвета рощи.

const INK: Color = StarEchoArt.INK
const GOLD: Color = StarEchoArt.LIGHT
const PALETTE: Dictionary = {
	"o": INK, "a": Color("#9586DA"), "b": Color("#554D8D"), "d": Color("#353361"),
	"h": GOLD, "g": Color("#E59B51"), "w": Color("#FFFDF3"), "v": Color("#DDE8FF"),
	"l": Color("#A5BEE9"), "j": Color("#7385AC"), "p": StarEchoArt.PAD,
	"r": Color("#F85656"), "y": Color("#BE405F"), "f": Color("#FFE1F4"),
}

## Половинки с общей осью, как у головы над озером.
const CHAIR: PackedStringArray = [
	"....ooooo.....",
	"...ohhhhgooooo",
	"..ohggggghhhhh",
	"..ogabbbbggggg",
	"..ogabbbbbbbbb",
	"..ogabbdbbbbbb",
	"..ogabdhdbbbbb",
	"..ogabbdbbbbbb",
	"..ogabbbbbbbbb",
	"..ogabbbbbbbbb",
	"..ogabbbbbbbbb",
	".oooooobbbbbbb",
	"ohhhhhgobbbbbb",
	"ohgggggobbbbbb",
	"ogabbdgodddddd",
	"ogbhbdgoaaaaaa",
	"ogbbbdgobbbbbb",
	".ogddgobbbbbbb",
	".ogggoaaaaaaaa",
	".oabbbbbbbbbbb",
	".ohhhhhhhhhhhh",
	"..oggggggggggg",
	"...ooooooooooo",
]
const FACE: PackedStringArray = [
	".oo.......",
	".owo......",
	".owwoo....",
	".owppwoooo",
	".owppvwwww",
	".owwvwwwww",
	"olwvwoowww",
	"olwwoowwww",
	"ollwwwwwww",
	"olvwowwoww",
	"olvwwoowwp",
	"olvwppwwwo",
	"oljvwwwwow",
	"ojllvooooo",
	"olljo.....",
	".ooo......",
]
const ROBE: PackedStringArray = [
	"..ooooooo",
	".ovwwhhgw",
	"ovwwwvhgw",
	"owwoovhgw",
	"ovvovvhgw",
	".ooowwhgw",
	"..oohwhgw",
	".owwovvvl",
	".opwovvvl",
	".oppooooo",
	"..oo.....",
]
const POP: PackedStringArray = [
	".........o",
	"........oh",
	".......ohr",
	"......ohrr",
	".....ohrrr",
	"....ohrooo",
	"....orowww",
	"...orowoww",
	"...orowoww",
	"....orowwp",
	"..ooooowww",
	".ohhrrrooo",
	"ohrrrroorr",
	"oryyrroorr",
	".oyyyoyyrr",
	"..ooooyyyy",
	".....ooooo",
]
const ROSE: PackedStringArray = [
	"....ooooo",
	"..ooppfff",
	".opfppppp",
	".oppppppp",
	"opppdoooo",
	"opdddbbbd",
	"opdbwwwww",
	"opdbwowow",
	"opdbwwowp",
	".opdbwwww",
	".oypdbbbd",
	".oyyppppp",
	"..ooyyyyy",
	"....ooooo",
]

static var _chair: ImageTexture
static var _face: ImageTexture
static var _robe: ImageTexture
static var _pop: ImageTexture
static var _rose: ImageTexture


static func draw_guest(c: Node2D, at: Vector2, t: float, pulse: float, tint: Color) -> void:
	if not PixelCanvas.can_draw():
		return
	if _chair == null:
		_chair = StarEchoArt._bake(CHAIR, PALETTE, true)
		_face = StarEchoArt._bake(FACE, PALETTE, true)
		_robe = StarEchoArt._bake(ROBE, PALETTE, true)
	var p := at.round()
	var glow := tint.lightened(0.45)
	# Кресло держится на трёх волнах света, бегущих вниз от золотого обода.
	c.draw_circle(p + Vector2(0, 20), 14.0 + 4.0 * pulse, Color(glow, 0.18))
	for i in 3:
		var step := fposmod(t * 3.2 + float(i), 3.0)
		var half := roundf(15.0 - 4.0 * step)
		var pos := p + Vector2(-half, 22.0 + roundf(3.0 * step))
		c.draw_rect(Rect2(pos, Vector2(half * 2.0, 2)), Color(glow, 1.0 - step / 3.0))
	_stamp(c, _chair, p - Vector2(27, 24))
	var breath := sin(t * 1.85)
	var body := p - Vector2(0, roundf(breath))
	var head := p + Vector2(roundf(sin(t * 0.93)), -26.0 - roundf(1.6 * breath + 1.5 * pulse))
	_stamp(c, _robe, body - Vector2(17, 2))
	_stamp(c, _face, head - Vector2(19, 0))
	var clasp := body + Vector2(0, 9)
	c.draw_circle(clasp, 5.0 + 4.0 * pulse, Color(glow, 0.3 + pulse * 0.4))
	c.draw_rect(Rect2(clasp - Vector2(4, 2), Vector2(8, 4)), INK)
	c.draw_rect(Rect2(clasp - Vector2(2, 4), Vector2(4, 8)), INK)
	c.draw_rect(Rect2(clasp - Vector2(2, 2), Vector2(4, 4)), tint.lerp(Color.WHITE, pulse))
	if pulse > 0.0:
		if pulse > 0.35:
			c.draw_rect(Rect2(head + Vector2(-3, 23), Vector2(6, 4)), INK)
			c.draw_rect(Rect2(head + Vector2(-1, 25), Vector2(2, 2)), StarEchoArt.PAD)
		var note := head + Vector2(25.0 - roundf(6.0 * pulse), roundf(18.0 * pulse))
		c.draw_circle(note, 6.0, Color(glow, pulse * 0.38))
		c.draw_rect(Rect2(note - Vector2(3, 2), Vector2(6, 5)), INK)
		c.draw_rect(Rect2(note + Vector2(1, -8), Vector2(2, 7)), INK)
		c.draw_rect(Rect2(note + Vector2(3, -8), Vector2(4, 3)), INK)
		c.draw_rect(Rect2(note - Vector2(2, 1), Vector2(4, 3)), glow)


static func _stamp(c: Node2D, texture: ImageTexture, pos: Vector2) -> void:
	c.draw_texture_rect(texture, Rect2(pos, texture.get_size() * 2.0), false)


## Две надувашки плывут за креслом. Роза чуть отстаёт от Мака.
static func draw_flowers(c: Node2D, at: Vector2, t: float, count: int) -> void:
	if count < 1 or not PixelCanvas.can_draw():
		return
	if _pop == null:
		_pop = StarEchoArt._bake(POP, PALETTE, true)
	c.draw_texture(_pop, at.round() + Vector2(-9, -8 + roundf(2.0 * sin(t * 2.1))))
	if count > 1:
		if _rose == null:
			_rose = StarEchoArt._bake(ROSE, PALETTE, true)
		c.draw_texture(_rose, at.round() + Vector2(-30, -7 + roundf(3.0 * sin(t * 2.1 - 1.4))))
