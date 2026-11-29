class_name VillageFountain
extends Node2D
## Фонтан Мурграда по рисунку детей (статуя с кувшином над чашей): крылатая
## кошка-хранительница из светлого камня льёт воду из кувшина в широкую чашу.
## Стоит на площади под небесным островком (World._place_village). Струя и рябь
## в чаше бегут бликами; рядом слышно журчание. Позиция — земля под серединой чаши.

## Картинка (рисунок детей): O — контур, S/s/t — камень, p — ушки, W/B/b/n — вода.
const ART: PackedStringArray = [
	"...............O.........O......................",
	"...............OO.......OO......................",
	"...............OSO.....OSO......................",
	"...............OpO.....OpO......................",
	"...............OSSOOOOOSSO......................",
	".....O.........OSSSOSOSSSO......................",
	"....OSO........OSOOSSSOOSO......................",
	"....OsSSO......OOSSSSSSSOO......................",
	"...OssssSS....OSSSSSSSSSSSO.....................",
	"...OssttssSS..OSSSSSSSSSSSO.....................",
	"...OssssttsOS.OSSOOSSSOOSSO.....................",
	"...OsssssstttOOSSSSSSSSSSSO.....................",
	"...OsssssssssttOSSSStSSSSO......................",
	"....OssttssssssOSSSSSSSSSO......................",
	"....OssssttssssOOtttttttO..........OO...........",
	"....OssssssttssOOOOOOOOOO.......OOOnBB..........",
	"....OssssssssttOOSSSSSSSO.....OOsO..nBB.........",
	"....OssstssssssOOSsSSSsSO...OOsSSsO.nBB.........",
	".....OsssttssssOSSsSSSsSSO..OSSsssO..nBB........",
	".....OsssssttssOSSsSSSsSSt..OssssssO.nBB........",
	"......OssssssttOSsSSSSsSOOOOsssssssO.nBB........",
	"......OsstsssssOSsSSSSsSsssOssssssO...nBB.......",
	".......OssttsssOSsSSSSsSSt.OOssssO....nBB.......",
	".......OssssttOSSsSSSSsSStO..OOsO.....nBB.......",
	"........OsssssOSSsSSSSsSSSt....O......nBB.......",
	".........OOsssOSSsSSSSsSSSt............nBB......",
	"...........OsOOSsSSSSSsSSSt............nBB......",
	"............O.OSsSSSSSsSSSt............nBB......",
	".............OSSsSSSSSsSSStO...........nBB......",
	".............OSSsSSSSSsSSStO............nBB.....",
	".............OOOOOOOOOOOOOOO............nBB.....",
	"............OOOOOOOOOOOOOOOO....................",
	"............OSSSSSSSSSSSSSSO............nBB.....",
	"............OssssssssssssssO............nWB.....",
	"............OssssssssssssssO.............nBW....",
	"............OssssssssssssssO............W.......",
	"............OttttttttttttttO..........B..nBBB...",
	"....bBBBBBBBOttttttttttttttOBBBBBBBBBBBBBnBB....",
	"....bbbbbbbbOOOOOOOOOOOOOOOObbbbbbbbbbbbbbbb....",
	"..OOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOO..",
	"..OSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSO..",
	"..OssssssssssssssssssssssssssssssssssssssssssO..",
	"..OssssssssssssssssssssssssssssssssssssssssssO..",
	"..OOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOO..",
	"........OOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOO........",
	"........OttttttttttttttttttttttttttttttO........",
	"........OttttttttttttttttttttttttttttttO........",
	"........OttttttttttttttttttttttttttttttO........",
	"........OOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOO........",
	"......OOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOO......",
	"......OOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOO......",
]
const COLS: Dictionary = {"O": Color("#7E6C46"), "S": Color("#F6EED0"), "s": Color("#E4D6A6"), "t": Color("#C9B67E"), "W": Color("#E6FAFF"), "B": Color("#8EDAF4"), "b": Color("#55B4E4"), "n": Color("#2F86C6"), "e": Color("#3A2E22"), "p": Color("#F2B8C8")}
const W: int = 48

static var _tex: ImageTexture = null
## Клетки струи (сверху вниз) и воды в чаше — для бегущих бликов.
static var _stream: Array[Vector2i] = []
static var _pool: Array[Vector2i] = []
var _t: float = 0.0
var _phase: int = 0


func _ready() -> void:
	z_index = 2
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _process(delta: float) -> void:
	_t += delta
	var ph: int = int(_t * 10.0)
	if ph != _phase:
		_phase = ph
		queue_redraw()


func _draw() -> void:
	if not PixelCanvas.can_draw():
		return
	if _tex == null:
		_bake()
	var at: Vector2 = Vector2(-float(W) * 0.5, -float(ART.size()))
	draw_texture(_tex, at)
	# Блики бегут по струе вниз и по воде в чаше вбок.
	for c in _stream:
		if (c.y - _phase) % 5 == 0:
			draw_rect(Rect2(at + Vector2(c), Vector2.ONE), COLS["W"])
	for c in _pool:
		if (c.x + _phase) % 9 == 0:
			draw_rect(Rect2(at + Vector2(c), Vector2.ONE), COLS["W"])


static func _bake() -> void:
	var img: Image = Image.create_empty(W, ART.size(), false, Image.FORMAT_RGBA8)
	_stream.clear()
	_pool.clear()
	var pool_row: int = -1
	for r in ART.size():
		if pool_row < 0 and String(ART[r]).begins_with("....b"):
			pool_row = r
	for r in ART.size():
		var row: String = ART[r]
		for c in row.length():
			var ch: String = row[c]
			if ch == ".":
				continue
			img.set_pixel(c, r, COLS[ch])
			if ch == "B" or ch == "W":
				if r < pool_row:
					_stream.append(Vector2i(c, r))
				elif r == pool_row:
					_pool.append(Vector2i(c, r))
	_tex = ImageTexture.create_from_image(img)
