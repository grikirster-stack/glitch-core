extends RefCounted
## Котолёт у Точки сбора. Контур, рыжий бак с белым поясом и красные
## стабилизаторы — как у Rocket. В полёте за стеклом котик, после посадки
## на его месте отражение звезды, а к траве спускается освещённый трап.

const WIDTH := 42
const HEIGHT := 58
const PALETTE := {
	"#": Rocket.OUT, "o": Rocket.BODY, "O": Rocket.BODY_D, "h": Rocket.BODY_HI, "u": Rocket.RIVET,
	"r": Rocket.NOSE, "d": Rocket.NOSE_D, "s": Color("#FF8563"), "p": Color("#FFAEC9"),
	"W": Rocket.STRIPE, "w": Color("#EFC994"), "U": Color("#E8873F"),
	"B": Rocket.GLASS, "b": Color("#408AB3"), "c": Rocket.NOZZLE, "C": Color("#908E98"),
	"L": Color("#EAFFA6"), "g": Color("#7ED957"), "G": Color("#388A59"),
	"F": Rocket.FLAME_HOT, "Y": Rocket.FLAME,
}

const HULL: PackedStringArray = [
	"....................#######...............",
	"....................#Lggggg#..............",
	"....................#Lgggg#...............",
	"..........##........#ggggg#...##..........",
	"..........#h#.......#GGGGGG#.#h#..........",
	"..........#hs#......#########sh#..........",
	"..........#hss#..########..#ssh#..........",
	"..........#hpps#ssrrrWrrdd#sspd#..........",
	"..........#hpp#hsrrrWhWrddd#ppd#..........",
	"..........#hp#ssrrWwhhhWrdddppd#..........",
	"..........#ssssrrrrrWhWrrrddd#d#..........",
	"..........#rssrrrrrrrWrrrrrdddd#..........",
	"..........#rrrrrrrrrrrrrrrrdddd#..........",
	"..........#dddddddddddddddddddd#..........",
	"..........######################..........",
	"..........#WWWWW##WBBBBw##WWwwu#..........",
	".........#hWhoo##cW####Cc##oOOOu#.........",
	".........#hhho#cW#bbBBBb#Cc#OOOu#.........",
	".........#uWh##W#bWWwwBBB#C##OuC#.........",
	".........#hhh#W#bBWwBBBBBb#C#OOu#.........",
	".........#hh#cWbbBWBWBBBbbbCc#Ou#.........",
	".........#hh#W#bbBBBWBBBbbb#C#Ou#.........",
	".........#hhWc#bBBBBWWBbbbb#W#Ou#.........",
	".........#wh#c#bBbWWWhWWccc#c#Ou#.........",
	".........#wh#c#bbbbbWWWBBBB#c#Ou#.........",
	".........#uW#ccbbbbbWWBbBBbcc#uC#.........",
	".........#hhh#c#bBBBWBBbBB#c#OOu#.........",
	".........#hhh##c#BBCCCCBB#c##OOu#.........",
	".........#whho#cc#bBbBbB#cc#OOOu#.........",
	".........#whhoo##cc####cc##oOOOu#.........",
	".........#whhooo##ccBBcc##ooOOOu#.........",
	".........#WWWWWWWW##rr##WWWWWWww#.........",
	"........##WWWWWWWWWsrrdWWWwwwwww##........",
	".......#h#wwWWWWWWWWddWWWWwwwwww#h#.......",
	".......#s#OOOOOOOOOOOOOOOOOOOOuu#s#.......",
	"......#hs#hhhoooo########oooOOOu#sh#......",
	".....#hsr#whhooo#WhhhhhhO#ooOOOu#rsh#.....",
	".....#srr#hhhoo#hhWWWWWWwO#oOOOu#rrs#.....",
]
const PILOT: PackedStringArray = [
	"#bW#wBBB#Wb#",
	"bbWhWBBWhWbb",
	"bbWhWWWWhWbb",
	"bWWWWWWWWWWb",
	"bWh#WWWW#hWc",
	"bWW#WppW#WWc",
	"bppW#WW#Wppb",
	"#bhWWWWWWwc#",
	"c#chhhhhhc#c",
]
const LANDED: PackedStringArray = [
	"....#hsrr#hhhoo#h########O#oOOOu#rrsh#....",
	"....#srrr#uWhoo#h#uuuuuu#O#oOOuC#rrrs#....",
	"...#hsrrd#hhhoo#h#UhhhUU#O#oOOOu#drrsh#...",
	"...#srrdd#h###o#h#hhhhhU#O#o###u#ddrrs#...",
	"..#hrrrdd#h#g#o#h#hhhhhh#O#o#g#u#ddrrrh#..",
	"..#hrrddr#h#G#o#h#hhWWhh#O#o#G#u#rddrrh#..",
	".#WWWddrr#h###o#h#hWWWWh#O#o###u#rrddWWW#.",
	".#WWwwwrdd#hhho#h#WWWWWW#O#OOOu#ddrwwwWW#.",
	".#srrwwWdd#hhho#h#WWWWWW#O#OOOu#ddWwwrrs#.",
	"#hsrrddwww###cc#WWWWWWWWWW#cc###wwwddrrsh#",
	"#srrrdd#######Cc#OOOOOOuu#cC#######ddrrrs#",
	"#srrdd#BC#######hhWWWWWWwh#c#####CB#ddrrs#",
	"#rrdd##BC#....##rOOOOOOrrr#c#...#CB##ddrr#",
	"#rd##.#Cc#..###hhWWWWWWWhhh###..#cC#.##dr#",
	"###..#BC#...#b#rOOOOOOOOrrr#C#...#CB#..###",
	".....#C##...##hhWWWWWWWWhhhh##...##C#.....",
	"....#BC#.....#rrOOOOOOOOOOrr#.....#CB#....",
	"..###CC###..#hhWWWWWWWWWhhhhh#..###CC###..",
	".#WhhhhOOO#.#uuuuuuuuuuuuuuuu#.#OOOhhhhW#.",
	".##########.##################.##########.",
]
const AIRBORNE: PackedStringArray = [
	"....#hsrr#hhhoo#hrrrrrrrro#oOOOu#rrsh#....",
	"....#srrr#uWhoo#hsrrrrrrdO#oOOuC#rrrs#....",
	"...#hsrrd#hhhoo#hs#WWWW#dO#oOOOu#drrsh#...",
	"...#srrdd#h###o#hs#bbbb#dO#o###u#ddrrs#...",
	"..#hrrrdd#h#g#o#hs######dO#o#g#u#ddrrrh#..",
	"..#hrrddr#h#G#o#hsrrrrWhdO#o#G#u#rddrrh#..",
	".#WWWddrr#h###o#hsrrrrrrdO#o###u#rrddWWW#.",
	".#WWwwwrdd#hhho#hsrrrrrrdO#OOOu#ddrwwwWW#.",
	".#srrwwWdd#hhho#hsrrrrrrdO#OOOu#ddWwwrrs#.",
	"#hsrrddwww###cc#dddddddddd#cc###wwwddrrsh#",
	"#srrrdddd######CCCcCccCcCCc######ddddrrrs#",
	"#srrddd########B#C#C##C#C#c########dddrrs#",
	"#rrdd##.......#B#C#C##C#C#c##......##ddrr#",
	"#rd##.......##CCcCcCccCccCcc##.......##dr#",
	"###.........#bBCCCccccccCCccC#.........###",
	"............##dhWhhhhhhhhwhd##............",
]
const FLAME: PackedStringArray = [
	"..FFFFFFYYFFFF..",
	".FFFYYWWWWYYFFF.",
	".FFYYWWWWWWYYFF.",
	"FFYYWWWWWWWWYYFF",
	"FFYYYWWWWWWYYYFF",
	"FFYYWWWWWWWWYYFF",
	".FYYYWWWWWWYYYF.",
	".FFYYWWWWWWYYFF.",
	".FFYYYWWWWYYYFF.",
	"..FYFYYWWYYFYF..",
	"..FFFYYWWYYFFF..",
	"..F.FYYYYYYF.F..",
	"....FFYYYYFF....",
	"....FFYYYYFF....",
	".....FYYYFF.....",
	"......FYYF......",
	"......FYYF......",
	".......FF.......",
	".......FF.......",
	".......F........",
]

static var _landed: ImageTexture
static var _airborne: ImageTexture
static var _flame: ImageTexture


static func _paint(img: Image, rows: PackedStringArray, at: Vector2i) -> void:
	for y in rows.size():
		var row := rows[y]
		for x in row.length():
			var mark := row[x]
			if mark != ".":
				img.set_pixel(at.x + x, at.y + y, PALETTE[mark])


static func _bake() -> void:
	var img := Image.create_empty(WIDTH, HEIGHT, false, Image.FORMAT_RGBA8)
	img.fill(Color.TRANSPARENT)
	_paint(img, HULL, Vector2i.ZERO)
	_paint(img, AIRBORNE, Vector2i(0, HULL.size()))
	_paint(img, PILOT, Vector2i(15, 19))
	_airborne = ImageTexture.create_from_image(img)
	img.fill(Color.TRANSPARENT)
	_paint(img, HULL, Vector2i.ZERO)
	_paint(img, LANDED, Vector2i(0, HULL.size()))
	_landed = ImageTexture.create_from_image(img)
	var fire := Image.create_empty(FLAME[0].length(), FLAME.size(), false, Image.FORMAT_RGBA8)
	fire.fill(Color.TRANSPARENT)
	_paint(fire, FLAME, Vector2i.ZERO)
	_flame = ImageTexture.create_from_image(fire)


## Низ опор в feet. Сопло на четыре пикселя выше, его огонь выходит за габарит.
func draw(c: Control, feet: Vector2, scale_px: float, flying: bool, t: float) -> void:
	if _landed == null:
		_bake()
	var size := Vector2(WIDTH, HEIGHT) * scale_px
	var origin := feet - Vector2(size.x * 0.5, size.y)
	if flying:
		var length := float(FLAME.size())
		if not GlitchFx.calm:
			length += roundf(2.0 * sin(t * 15.0) + sin(t * 23.0))
		var width := float(FLAME[0].length())
		var at := feet - Vector2(width * 0.5, HEIGHT - HULL.size() - AIRBORNE.size()) * scale_px
		c.draw_texture_rect(_flame, Rect2(at, Vector2(width, length) * scale_px), false)
	c.draw_texture_rect(_airborne if flying else _landed, Rect2(origin, size), false)
