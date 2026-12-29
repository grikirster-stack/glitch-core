extends "res://tools/video/antenna_shorts_folk.gd"
## Актёры шортсов «Ленин с котиками» (tools/video/lenin_shorts_director.py) — шутки по Полному собранию сочинений
## В. И. Ленина. Те же котики Тим и Кир с прямыми лапками, что в шортсах физики, информатики, робототехники,
## «Капитала» и антенн. Главный реквизит — синий том с золотым номером: котик держит тот самый том, из которого
## цитата. Остальное — тем же контуром и в тех же тонах, что в прошлых шортсах: стол и столбы — дерево прилавка,
## стакан — стекло банок, коробка — картон, рыба-мечта — та же рыбка, только выросла. Зрители сказки — котята
## с крыш Мурграда (scripts/entities/kitten.gd), у домиков вдали — ушки на крыше.

const TOME: Array = [Color("#7C9CE4"), Color("#3E5FB0"), Color("#293F7C")]      ## синий переплёт: свет, ткань, корешок
const TOME_INK: Color = Color("#F6D06A")                                        ## золотое тиснение
const SHEET: Array = [Color("#FFFDF5"), Color("#EFE6D2"), Color("#CDBFA4")]     ## страницы: свет, бумага, ложбинка
const TYPE_LINE: Color = Color("#A89C8A")                                       ## строчки
const RIBBON: Color = Color("#D9483B")                                          ## ленточка-закладка
const RUNNER: Array = [Color("#F48A7A"), Color("#D9483B"), Color("#A8322A")]    ## дорожка на спирали
const SPIRAL_R: float = 20.0                 ## вылет спирали от столба, px
const SPIRAL_RY: float = 4.0                 ## и её «глубина»: передняя половина ниже, задняя выше
const BURLAP: Array = [Color("#DDB882"), Color("#BC9058"), Color("#8E663A")]    ## мешковина
const SACK_BOX: Rect2 = Rect2(-18.0, -36.0, 36.0, 38.0)
const SPUD: Array = [Color("#E2BE86"), Color("#BE9254"), Color("#8E6636")]      ## картошка
const DREAM_T: Array = [Color("#FFFFFF"), Color("#EEF2FC"), Color("#C4CFEA")]   ## облачко-мечта
const DREAM_OUT: Color = Color("#7E8CBC")
const DREAM_BOX: Rect2 = Rect2(-32.0, -22.0, 64.0, 42.0)
const TROUT_BOX: Rect2 = Rect2(-38.0, -22.0, 70.0, 44.0)
const GUM: Color = Color("#A83A4A")                                             ## пасть большой рыбы
const CARTON: Array = [Color("#E6C592"), Color("#C8A06A"), Color("#9A7444")]    ## коробка
const CARTON_IN: Color = Color("#4E3A26")
const MIRROR_T: Array = [Color("#EAF6FC"), Color("#C6E0EE"), Color("#9FC4DA")]  ## стекло зеркала
const LION: Array = [Color("#FFC46A"), Color("#D98A36"), Color("#A05A22")]      ## грива
const BEARD: Array = [Color("#FFFFFF"), Color("#ECEAF2"), Color("#BDB8CC")]     ## борода отражения
const HOME_T: Array = [Color("#4C4874"), Color("#383458"), Color("#24213C")]    ## домики в ночи: свет, стены, окна
const HOME_OUT: Color = Color("#1A1830")
const WINDOW: Color = Color("#FFD98A")
const NIGHT: Color = Color("#0A0A1C")
const WINGS: Array = [Color("#FFC2CF"), Color("#FF8FA8"), Color("#C85A7A")]     ## бабочка
## Домики на горизонте: [x, ширина, высота стен]. У каждого по два окошка.
const HOMES: Array = [[-70, 15, 11], [-50, 12, 15], [-33, 16, 10], [-12, 12, 14], [5, 16, 10], [26, 12, 16],
		[43, 15, 11], [62, 13, 14]]
## Петух смотрит вправо: гребень, золотая шея, рыжий бок, зелёно-синий хвост. Клюв рисуется отдельно (COCK_BEAK).
const COCK: Array = [
	"................oo.oo.....",
	"...............orRorRo....",
	"..............orRRRRRRo...",
	"..............oRRRRRRRo...",
	"..ooooo.......onnNNNNo....",
	".ogGGGGoo....onNNNNNNNo...",
	"ogGGoGGGGo...onNNNEeNNo...",
	"oGGoogGGGGo..onNNNeeNNo...",
	"oGo.ogGGuUGo.onNNNNNNNo...",
	".o.ogGoouUUo.onNNNNNNNo...",
	"..ogGo.ouUUGoonNNNNNRRo...",
	"..oGo.ouUoUGoonNNNNNRRo...",
	"...o..oUo.oGGonNNNNNoRo...",
	"......oUo.oGGbnNNNNNNo....",
	".......o..oGbbbmNmNmNo....",
	"..........oGbBBBmNmNBo....",
	"...........obBDDDDmBBo....",
	"...........obBBDDDDDBo....",
	"...........obBBBDDDDBo....",
	"............obBBBBBBo.....",
	".............oobBBoo......",
	"..............oYoYo.......",
	"..............oYoYo.......",
	".............oYYYYYo......",
	".............ooooooo......",
]
const COCK_INK: Dictionary = {
	"o": Color("#2A1E24"), "R": Color("#D9483B"), "r": Color("#F48A7A"), "N": Color("#F0B84A"), "n": Color("#FFDC8A"),
	"m": Color("#C8862E"), "B": Color("#B8562E"), "b": Color("#D9783C"), "D": Color("#9A4526"), "G": Color("#2F8A6A"),
	"g": Color("#5CC89A"), "U": Color("#3F5AA0"), "u": Color("#6C8CDC"), "Y": Color("#F2B63C"), "E": Color("#FFFFFF"),
	"e": Color("#2A1E24"),
}
const BEAK: Color = Color("#F2B63C")
## Осколки стакана.
const SHARDS: Array = [
	["...o.", "..owo", ".owlo", ".ollo", "olldo", "ooooo"],
	[".oo...", "owwoo.", "ollldo", "oooooo"],
	[".oo..", "owlo.", "oldlo", "ooooo"],
]
const SHARD_INK: Dictionary = {"o": Color("#2A1E24"), "w": Color("#FFFFFF"), "l": Color("#CBEAF6"),
		"d": Color("#7FC0DE")}


## Рисунок по строкам: знак — цвет из ink, прочее прозрачно.
func _picture(key: String, rows: Array, ink: Dictionary) -> ImageTexture:
	if not _arts.has(key):
		var img: Image = Image.create(String(rows[0]).length(), rows.size(), false, Image.FORMAT_RGBA8)
		for y in rows.size():
			var row: String = rows[y]
			for x in row.length():
				if ink.has(row[x]):
					img.set_pixel(x, y, ink[row[x]])
		_arts[key] = ImageTexture.create_from_image(img)
	return _arts[key]


# ------------------------------------------------------------------ ТОМ

## Том Полного собрания сочинений в лапке: at — середина; num — номер тома, золотом на обложке; open 1 — раскрыт:
## две страницы со строчками (line 1…4 — строка, которую читают, подчёркнута); spin — наклон, °; zoom — крупность.
## Не отражается: номер читается.
func _paint_book(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	cv.draw_set_transform(a.at.round(), deg_to_rad(a.v("spin")), Vector2.ONE * a.v("zoom", 1.0))
	if a.v("open") > 0.5:
		_part(cv, [Rect2(-9.0, -6.0, 18.0, 12.0)], TOME[1])
		_fill(cv, [Rect2(-9.0, 5.0, 18.0, 1.0)], TOME[2])
		_fill(cv, [Rect2(-8.0, -6.0, 16.0, 11.0)], SHEET[0])
		_fill(cv, [Rect2(-2.0, -6.0, 4.0, 11.0), Rect2(-8.0, 4.0, 16.0, 1.0)], SHEET[1])
		_fill(cv, [Rect2(0.0, -6.0, 1.0, 11.0)], SHEET[2])
		for row in 4:
			var y: float = -4.0 + 2.0 * float(row)
			_fill(cv, [Rect2(-7.0, y, 5.0, 1.0), Rect2(2.0, y, 5.0 if row < 3 else 3.0, 1.0)], TYPE_LINE)
		var line: int = int(roundf(a.v("line")))
		if line > 0:
			_fill(cv, [Rect2(2.0, -5.0 + 2.0 * float(line), 5.0, 1.0)], RIBBON)
		_fill(cv, [Rect2(-1.0, 5.0, 1.0, 3.0)], RIBBON)
		return
	var text: String = str(int(roundf(a.v("num", 1.0))))
	_part(cv, [Rect2(-6.0, -7.0, 12.0, 14.0)], TOME[1])
	_fill(cv, [Rect2(-6.0, -7.0, 2.0, 14.0)], TOME[2])
	_fill(cv, [Rect2(-4.0, -7.0, 10.0, 1.0)], TOME[0])
	_fill(cv, [Rect2(-4.0, 6.0, 10.0, 1.0)], SHEET[1])
	_fill(cv, [Rect2(-3.0, -5.0, 8.0, 1.0), Rect2(-3.0, 4.0, 8.0, 1.0)], TOME_INK)
	PixelCanvas.draw_glyphs(cv, Vector2(floorf(1.0 - PixelCanvas.glyphs_width(text) * 0.5), -3.0), text, TOME_INK)


# ------------------------------------------------------------------ СТАКАН

## Письменный стол: at — середина низа; w, h — ширина и высота, px.
func _paint_desk(cv: CanvasItem, a: Actor) -> void:
	var w: float = roundf(a.v("w", 44.0))
	var h: float = roundf(a.v("h", 16.0))
	_place(cv, a.at)
	var x0: float = -roundf(w * 0.5)
	_part(cv, [Rect2(x0 + 3.0, -h + 3.0, 3.0, h - 3.0), Rect2(x0 + w - 6.0, -h + 3.0, 3.0, h - 3.0)], STALL_WOOD[2])
	_part(cv, [Rect2(x0 + 4.0, -h + 3.0, w - 8.0, 5.0)], STALL_WOOD[1])
	_fill(cv, [Rect2(x0 + 4.0, -h + 3.0, w - 8.0, 1.0)], STALL_WOOD[2])
	_fill(cv, [Rect2(-3.0, -h + 5.0, 6.0, 1.0)], GOLD)
	_part(cv, [Rect2(x0, -h, w, 3.0)], STALL_WOOD[0])
	_fill(cv, [Rect2(x0, -h + 2.0, w, 1.0)], STALL_WOOD[1])


## Гранёный стакан: at — середина донышка; water 0…1 — сколько налито; spin — поворот вокруг середины, °.
func _paint_glass(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	cv.draw_set_transform((a.at + Vector2(0.0, -5.0)).round(), deg_to_rad(a.v("spin")), Vector2.ONE)
	_fill(cv, [Rect2(-4.0, -5.0, 1.0, 10.0), Rect2(3.0, -5.0, 1.0, 10.0), Rect2(-3.0, 4.0, 6.0, 1.0)], OUT)
	cv.draw_rect(Rect2(-3.0, -5.0, 6.0, 9.0), JAR_GLASS)
	var deep: float = roundf(7.0 * clampf(a.v("water"), 0.0, 1.0))
	if deep >= 1.0:
		cv.draw_rect(Rect2(-3.0, 4.0 - deep, 6.0, deep), Color(DROP[1], 0.85))
		_fill(cv, [Rect2(-3.0, 4.0 - deep, 6.0, 1.0)], DROP[0])
	_fill(cv, [Rect2(-3.0, -5.0, 6.0, 1.0), Rect2(-3.0, -3.0, 6.0, 1.0)], JAR_EDGE)
	cv.draw_rect(Rect2(-2.0, -2.0, 1.0, 6.0), Color(1.0, 1.0, 1.0, 0.75))
	cv.draw_rect(Rect2(1.0, -2.0, 1.0, 6.0), Color(1.0, 1.0, 1.0, 0.4))


## Осколки стакана: разлетаются из at по дугам и остаются лежать на высоте at, поблёскивают. Первые пять —
## крупные, с контуром, ложатся в ряд на wide px в обе стороны; остальное — крошки. salt — другая россыпь.
func _paint_bits(cv: CanvasItem, a: Actor) -> void:
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var count: int = int(a.v("count", 10.0))
	var large: int = mini(count, 5)
	var wide: float = a.v("wide", 15.0)
	var high: float = a.v("high", 9.0)
	var fly: float = a.v("fly", 0.4)
	var salt: float = a.v("salt")
	for i in count:
		var side: float = _rnd(i, 21.0 + salt) * 2.0 - 1.0
		if i < large:
			side = (float(i) + 0.3 + 0.4 * _rnd(i, 25.0 + salt)) / float(large) * 2.0 - 1.0
		var k: float = clampf(a.age / (fly * (0.7 + 0.6 * _rnd(i, 22.0 + salt))), 0.0, 1.0)
		var p: Vector2 = (a.at + Vector2(side * wide * k,
				-4.0 * high * (0.4 + 0.6 * _rnd(i, 23.0 + salt)) * k * (1.0 - k))).round()
		var size: Vector2 = Vector2.ONE
		if i < large:
			var kind: int = (i + int(salt)) % SHARDS.size()
			var art: ImageTexture = _picture("shard%d" % kind, SHARDS[kind], SHARD_INK)
			size = art.get_size()
			cv.draw_texture(art, p - Vector2(floorf(size.x * 0.5), size.y))
		else:
			cv.draw_rect(Rect2(p - Vector2(0.0, 1.0), Vector2(1.0 + float(i % 2), 1.0)), SHARD_INK["w" if i % 2 == 0 else "d"])
		if k >= 1.0 and i < large and fmod(a.age + 0.37 * float(i), 1.7) < 0.12:
			_fill(cv, [Rect2(p + Vector2(0.0, -size.y - 2.0), Vector2.ONE)], Color.WHITE)


# ------------------------------------------------------------------ СПИРАЛЬ

## Столб-когтеточка, вокруг него растёт дорожка-спираль: at — земля под столбом; rise — на сколько выше каждый круг;
## turns — сколько всего кругов (высота столба — rise × turns), grow — сколько кругов уже выросло. part 0 — всё
## целиком (рисуется до котика), part 1 — столб и передние половинки кругов (после котика: пока он бежит за столбом;
## hide 1 — когда он впереди). Начало круга — справа, котик впереди столба бежит влево, позади — вправо.
func _paint_spiral(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	var rise: float = a.v("rise", 29.0)
	var turns: float = a.v("turns", 3.0)
	var grow: float = clampf(a.v("grow"), 0.0, turns)
	var high: float = roundf(rise * turns)
	_place(cv, a.at)
	if a.v("part") < 0.5:
		_ribbon(cv, rise, grow, false)
	_part(cv, [Rect2(-4.0, -high, 8.0, high)], TWINE)
	var y: float = -high + 1.0
	while y < -3.0:
		_fill(cv, [Rect2(-4.0, y, 4.0, 1.0), Rect2(0.0, y - 1.0, 4.0, 1.0)], TWINE.darkened(0.24))
		y += 3.0
	_fill(cv, [Rect2(-4.0, -high, 1.0, high)], TWINE.lightened(0.3))
	_part(cv, [Rect2(-11.0, -3.0, 22.0, 3.0)], STALL_WOOD[1])
	_fill(cv, [Rect2(-11.0, -3.0, 22.0, 1.0)], STALL_WOOD[0])
	_ribbon(cv, rise, grow, true)
	# Площадка наверху.
	_part(cv, [Rect2(-15.0, -high - 4.0, 30.0, 4.0)], STALL_WOOD[1])
	_fill(cv, [Rect2(-15.0, -high - 4.0, 30.0, 1.0)], RUNNER[1])
	_fill(cv, [Rect2(-15.0, -high - 1.0, 30.0, 1.0)], STALL_WOOD[2])


## Половинки кругов спирали: front — передние (идут справа налево), иначе задние (слева направо).
func _ribbon(cv: CanvasItem, rise: float, grow: float, front: bool) -> void:
	var under: Array = []
	var body: Array = []
	var cloth: Array = []
	for lap in ceili(grow):
		for i in int(SPIRAL_R) * 2 + 1:
			var x: float = SPIRAL_R - float(i) if front else -SPIRAL_R + float(i)
			var angle: float = acos(clampf(x / SPIRAL_R, -1.0, 1.0))
			var part: float = angle / TAU if front else 1.0 - angle / TAU
			if float(lap) + part > grow:
				break
			var y: float = roundf(-rise * (float(lap) + part) + SPIRAL_RY * sin(angle) * (1.0 if front else -1.0))
			under.append(Rect2(x - 1.0, y - 1.0, 3.0, 6.0))
			body.append(Rect2(x, y + 1.0, 1.0, 3.0))
			cloth.append(Rect2(x, y, 1.0, 2.0))
	_fill(cv, under, OUT)
	_fill(cv, body, STALL_WOOD[1] if front else STALL_WOOD[2])
	_fill(cv, cloth, RUNNER[1] if front else RUNNER[2])


# ------------------------------------------------------------------ КОТ В МЕШКЕ

## Мешок: at — середина низа. Закрыт — завязан верёвочкой, под мешковиной торчат два ушка, сбоку — хвост (tail 1).
## open 1 — развязан: край отвёрнут, из него выглядывает котик (он добавляется между part 1 — дальней стенкой — и
## самим мешком). sway — качается, °; fat — надулся (плюс) или вздохнул (минус); hop — подскок.
func _paint_sack(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	var open: bool = a.v("open") > 0.5
	var talk: float = 0.05 if a.says() else 0.0
	var fat: float = a.v("fat") + talk
	var turn: float = deg_to_rad(sin(a.age * a.v("beat", 9.0)) * a.v("sway"))
	cv.draw_set_transform_matrix(Transform2D(turn, Vector2(1.0 + fat, 1.0 - fat), 0.0,
			(a.at - Vector2(0.0, a.v("hop"))).round()))
	if a.v("part") > 0.5:
		_part(cv, [Rect2(-11.0, -22.0, 22.0, 8.0)], CARTON_IN)
		_fill(cv, [Rect2(-11.0, -22.0, 22.0, 2.0)], BURLAP[2])
		return
	if a.v("tail") > 0.5:
		var tail: Array = []
		for i in 9:
			var k: float = float(i) / 8.0
			var wag: float = sin(a.age * 5.0 - k * 1.6) * 3.0 * k
			tail.append(Rect2((Vector2(11.0 + 8.0 * k + wag, -4.0 - 11.0 * k * k)).round(), Vector2(3.0, 3.0)))
		_part(cv, tail, KIR_FUR)
	cv.draw_texture(_sack_art(open), SACK_BOX.position)


func _sack_art(open: bool) -> ImageTexture:
	var key: String = "sack%d" % int(open)
	if not _arts.has(key):
		var s: Sketch = Sketch.new(SACK_BOX)
		if not open:
			# Хохолок над верёвочкой, ушки под мешковиной.
			s.part(func(c: PixelCanvas) -> void:
				c.draw_rect(Rect2(-6.0, -32.0, 12.0, 4.0), Color.WHITE)
				c.draw_rect(Rect2(-7.0, -34.0, 3.0, 3.0), Color.WHITE)
				c.draw_rect(Rect2(-1.0, -34.0, 3.0, 3.0), Color.WHITE)
				c.draw_rect(Rect2(4.0, -33.0, 3.0, 2.0), Color.WHITE)
				c.draw_rect(Rect2(-4.0, -28.0, 8.0, 6.0), Color.WHITE), BURLAP, OUT)
			for side in [-1.0, 1.0]:
				s.part(func(c: PixelCanvas) -> void: _ear(c, side, 12.0, 4.0, -28.0, -14.0), BURLAP, OUT)
		s.part(func(c: PixelCanvas) -> void:
			_oval(c, Vector2(0.0, -10.0), 14.0, 11.5)
			c.draw_rect(Rect2(-12.0, -6.0, 24.0, 6.0), Color.WHITE)
			if open:
				c.draw_rect(Rect2(-11.0, -18.0, 22.0, 8.0), Color.WHITE), BURLAP, OUT)
		# Ткань: стежки, заплатка, складки.
		for p in [[-8, -14], [-4, -17], [2, -15], [7, -12], [-10, -8], [-3, -6], [9, -6], [-7, -3], [1, -2], [6, -17]]:
			s.dab(Rect2(float(p[0]), float(p[1]), 2.0, 1.0), BURLAP[2])
		s.dab(Rect2(3.0, -11.0, 6.0, 6.0), RUNNER[2])
		s.dab(Rect2(4.0, -10.0, 4.0, 4.0), RUNNER[0])
		if open:
			s.part(func(c: PixelCanvas) -> void: c.draw_rect(Rect2(-13.0, -20.0, 26.0, 4.0), Color.WHITE), BURLAP, OUT)
		else:
			s.dab(Rect2(-4.0, -28.0, 8.0, 2.0), TWINE.darkened(0.35))
			s.dab(Rect2(4.0, -27.0, 3.0, 1.0), TWINE.darkened(0.35))
			s.dab(Rect2(6.0, -26.0, 1.0, 3.0), TWINE.darkened(0.35))
		_arts[key] = ImageTexture.create_from_image(s.img)
	return _arts[key]


## Картошка: at — середина; spin — поворот, °.
func _paint_potato(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	cv.draw_set_transform(a.at.round(), deg_to_rad(a.v("spin")), Vector2.ONE)
	_part(cv, [Rect2(-4.0, -2.0, 9.0, 4.0), Rect2(-3.0, -3.0, 7.0, 6.0)], SPUD[1])
	_fill(cv, [Rect2(-3.0, -3.0, 5.0, 1.0), Rect2(-4.0, -2.0, 2.0, 2.0)], SPUD[0])
	_fill(cv, [Rect2(-2.0, 2.0, 6.0, 1.0), Rect2(4.0, -1.0, 1.0, 3.0)], SPUD[2])
	_fill(cv, [Rect2(-1.0, -1.0, 1.0, 1.0), Rect2(2.0, 0.0, 1.0, 1.0), Rect2(1.0, -2.0, 1.0, 1.0)], SPUD[2])


# ------------------------------------------------------------------ СКАЗКА

## Котёнок — тот самый малыш с крыш Мурграда (scripts/entities/kitten.gd): at — земля под ним; look — окрас;
## asleep 1 — спит: глазки закрыты, голова клонится; mood 1 — радуется, 2 — испугался; hop — подскок.
func _paint_kitten(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	var coat: Dictionary = Avatar.cat_coat(int(a.v("look")))
	var base: Color = coat["base"]
	var spot: Color = coat["p1"]
	var asleep: bool = a.v("asleep") > 0.5
	var mood: int = int(roundf(a.v("mood")))
	var nod: float = 0.0 if fmod(a.age, 1.6) < 0.8 else -1.0
	if asleep:
		nod = 1.0 if fmod(a.age + a.at.x * 0.37, 3.0) < 1.7 else 2.0
	_place(cv, a.at - Vector2(0.0, a.v("hop")), a.face, a.v("zoom", 1.0))
	_part(cv, [Rect2(-5.0, -6.0, 1.0, 4.0), Rect2(-5.0, -2.0, 2.0, 1.0)], spot)
	_part(cv, [Rect2(-3.0, -5.0, 7.0, 5.0)], base)
	if String(coat.get("pat", "solid")) != "solid":
		_fill(cv, [Rect2(-3.0, -5.0, 2.0, 3.0)], spot)
	_fill(cv, [Rect2(1.0, -1.0, 3.0, 1.0), Rect2(2.0, -4.0, 2.0, 2.0)], coat["p2"])
	_part(cv, [Rect2(-3.0, -12.0 + nod, 8.0, 6.0), Rect2(-3.0, -14.0 + nod, 2.0, 2.0),
			Rect2(3.0, -14.0 + nod, 2.0, 2.0)], base)
	_fill(cv, [Rect2(-3.0, -14.0 + nod, 1.0, 2.0), Rect2(4.0, -14.0 + nod, 1.0, 2.0)], spot)
	var y: float = -10.0 + nod
	if asleep:
		_fill(cv, [Rect2(-1.0, y + 1.0, 2.0, 1.0), Rect2(2.0, y + 1.0, 2.0, 1.0)], OUT)
	elif mood == 1:
		_fill(cv, [Rect2(-2.0, y + 1.0, 1.0, 1.0), Rect2(-1.0, y, 1.0, 1.0), Rect2(0.0, y + 1.0, 1.0, 1.0),
				Rect2(2.0, y + 1.0, 1.0, 1.0), Rect2(3.0, y, 1.0, 1.0), Rect2(4.0, y + 1.0, 1.0, 1.0)], OUT)
		_fill(cv, [Rect2(1.0, y + 2.0, 1.0, 1.0)], PAD)
	else:
		var tall: float = 3.0 if mood == 2 else 2.0
		var iris: Color = coat.get("iris", OUT)
		_fill(cv, [Rect2(-1.0, y, 2.0, tall), Rect2(3.0, y, 2.0, tall)], Color.WHITE if mood == 2 else iris)
		_fill(cv, [Rect2(0.0, y, 1.0, 2.0), Rect2(4.0, y, 1.0, 2.0)], OUT)
		if mood == 2:
			_fill(cv, [Rect2(1.0, y + 3.0, 1.0, 1.0)], GUM)


## Петух: at — земля под лапками; смотрит по face; клюв открывается, когда он говорит (или gape 1 — поёт);
## flap 1 — машет крыльями; hop — подскок.
func _paint_rooster(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	var at: Vector2 = (a.at - Vector2(0.0, a.v("hop"))).round()
	cv.draw_set_transform(at, deg_to_rad(a.v("tilt")) * float(a.face), Vector2(float(a.face), a.v("tall", 1.0)))
	var corner: Vector2 = Vector2(-17.0, -24.0)
	cv.draw_texture(_picture("cock", COCK, COCK_INK), corner)
	if a.v("gape") > 0.5 or a.says():
		_part(cv, [Rect2(corner + Vector2(21.0, 6.0), Vector2(3.0, 1.0)),
				Rect2(corner + Vector2(21.0, 5.0), Vector2(2.0, 1.0))], BEAK)
		_part(cv, [Rect2(corner + Vector2(21.0, 9.0), Vector2(2.0, 1.0))], BEAK)
		_fill(cv, [Rect2(corner + Vector2(21.0, 7.0), Vector2(2.0, 2.0))], GUM)
	else:
		_part(cv, [Rect2(corner + Vector2(21.0, 7.0), Vector2(3.0, 2.0)),
				Rect2(corner + Vector2(22.0, 9.0), Vector2(1.0, 1.0))], BEAK)
	if a.v("flap") > 0.5:
		var up: float = -7.0 if int(a.age * 14.0) % 2 == 0 else 0.0
		_part(cv, [Rect2(corner + Vector2(12.0, 14.0 + minf(up, 0.0)), Vector2(6.0, 3.0 + absf(up) * 0.5)),
				Rect2(corner + Vector2(10.0, 13.0 + up), Vector2(4.0, 3.0))], COCK_INK["D"])


# ------------------------------------------------------------------ МЕЧТА

## Облачко-мечта: at — середина; zoom 0…1 — растёт; (x1, y1) — голова мечтателя в px мира: к ней ведут три кружка.
func _paint_dreamcloud(cv: CanvasItem, a: Actor) -> void:
	var zoom: float = a.v("zoom", 1.0)
	if zoom <= 0.03:
		return
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var head: Vector2 = Vector2(a.v("x1"), a.v("y1"))
	for i in 3:
		if zoom < 0.22 * float(i + 1):
			continue
		var c: Vector2 = head.lerp(a.at + Vector2(0.0, 12.0), [0.12, 0.38, 0.68][i]).round()
		var r: float = [1.0, 2.0, 3.0][i]
		_disc(cv, c, r + 1.0, r + 1.0, DREAM_OUT)
		_disc(cv, c, r, r, DREAM_T[1])
	_place(cv, a.at + Vector2(0.0, roundf(sin(a.age * 1.3))), 1, zoom)
	cv.draw_texture(_dream_cloud(), DREAM_BOX.position)


func _dream_cloud() -> ImageTexture:
	if not _arts.has("dreamcloud"):
		var s: Sketch = Sketch.new(DREAM_BOX)
		s.part(func(c: PixelCanvas) -> void:
			_oval(c, Vector2(0.0, 3.0), 26.0, 11.0)
			for puff in [[-20.0, 2.0, 9.0], [-10.0, -7.0, 10.0], [5.0, -9.0, 11.0], [18.0, -3.0, 10.0],
					[-8.0, 9.0, 8.0], [10.0, 9.0, 8.0]]:
				c.draw_circle(Vector2(puff[0], puff[1]), puff[2], Color.WHITE), [DREAM_T[0], DREAM_T[1], DREAM_T[2]], DREAM_OUT)
		for arc in [[-14.0, 11.0, 8.0], [4.0, 14.0, 9.0], [16.0, 5.0, 5.0]]:
			s.dab(Rect2(arc[0], arc[1], arc[2], 1.0), DREAM_T[2])
		_arts["dreamcloud"] = ImageTexture.create_from_image(s.img)
	return _arts["dreamcloud"]


## Рыба-мечта, которая выросла: at — середина; zoom — крупность; gape 1 — пасть открыта; flap — машет хвостом.
func _paint_trout(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5 or a.v("zoom", 1.0) <= 0.03:
		return
	cv.draw_set_transform((a.at + Vector2(0.0, roundf(sin(a.age * 2.2)))).round(),
			deg_to_rad(a.v("spin")) * float(a.face), Vector2(float(a.face), 1.0) * a.v("zoom", 1.0))
	cv.draw_texture(_trout_art(a.v("gape") > 0.5), TROUT_BOX.position)


func _trout_art(gape: bool) -> ImageTexture:
	var key: String = "trout%d" % int(gape)
	if not _arts.has(key):
		var s: Sketch = Sketch.new(TROUT_BOX)
		var fins: Array = [FISH[1], FISH[2], FISH[2].darkened(0.25)]
		var skin: Array = [FISH[0], FISH[1], FISH[2]]
		s.part(func(c: PixelCanvas) -> void:
			c.draw_colored_polygon(PackedVector2Array([Vector2(-18.0, 0.0), Vector2(-35.0, -15.0), Vector2(-30.0, 0.0),
					Vector2(-35.0, 15.0)]), Color.WHITE), fins, OUT)
		s.part(func(c: PixelCanvas) -> void:
			c.draw_colored_polygon(PackedVector2Array([Vector2(-12.0, -10.0), Vector2(-4.0, -20.0), Vector2(8.0, -18.0),
					Vector2(12.0, -10.0)]), Color.WHITE), fins, OUT)
		s.part(func(c: PixelCanvas) -> void: _oval(c, Vector2(2.0, 0.0), 26.0, 14.5), skin, OUT)
		# Брюшко светлее, на боку чешуйки, плавничок.
		for y in range(5, 13):
			var w: float = roundf(24.0 * sqrt(maxf(0.0, 1.0 - pow(float(y) / 14.5, 2.0))))
			s.dab(Rect2(2.0 - w, float(y), w * 2.0 - 2.0, 1.0), FISH[0])
		for p in [[-16, -4], [-10, -7], [-10, -1], [-4, -4], [-4, 2], [-16, 2], [2, -8]]:
			s.dab(Rect2(float(p[0]), float(p[1]), 3.0, 1.0), FISH[2])
			s.dab(Rect2(float(p[0]) + 3.0, float(p[1]) - 1.0, 1.0, 1.0), FISH[2])
		s.part(func(c: PixelCanvas) -> void:
			c.draw_colored_polygon(PackedVector2Array([Vector2(-6.0, 4.0), Vector2(4.0, 5.0), Vector2(-8.0, 13.0)]),
					Color.WHITE), fins, OUT)
		if gape:
			s.part(func(c: PixelCanvas) -> void:
				c.draw_colored_polygon(PackedVector2Array([Vector2(8.0, 3.0), Vector2(28.0, -9.0), Vector2(31.0, -3.0),
						Vector2(31.0, 9.0), Vector2(24.0, 13.0)]), Color.WHITE), [GUM, GUM, GUM.darkened(0.3)], OUT)
			for t in [[14.0, -1.0], [18.0, -4.0], [22.0, -6.0], [26.0, -8.0]]:
				s.dab(Rect2(t[0], t[1], 3.0, 2.0), Color.WHITE)
				s.dab(Rect2(t[0] + 1.0, t[1] + 2.0, 1.0, 2.0), Color.WHITE)
			for t in [[15.0, 6.0], [19.0, 8.0], [23.0, 10.0]]:
				s.dab(Rect2(t[0], t[1], 3.0, 2.0), Color.WHITE)
				s.dab(Rect2(t[0] + 1.0, t[1] - 2.0, 1.0, 2.0), Color.WHITE)
		else:
			s.dab(Rect2(12.0, 5.0, 15.0, 1.0), OUT)
			s.dab(Rect2(11.0, 4.0, 2.0, 1.0), OUT)
			for t in [15.0, 19.0, 23.0]:
				s.dab(Rect2(t, 6.0, 2.0, 2.0), Color.WHITE)
				s.dab(Rect2(t, 8.0, 1.0, 1.0), Color.WHITE)
		# Глаз с хитрой бровью.
		s.dab(Rect2(11.0, -9.0, 7.0, 7.0), OUT)
		s.dab(Rect2(12.0, -8.0, 5.0, 5.0), Color.WHITE)
		s.dab(Rect2(14.0, -7.0, 2.0, 3.0), OUT)
		s.dab(Rect2(10.0, -11.0, 4.0, 2.0), OUT)
		s.dab(Rect2(14.0, -10.0, 4.0, 2.0), OUT)
		_arts[key] = ImageTexture.create_from_image(s.img)
	return _arts[key]


## Тяпка: at — земля, где она воткнута; spin — наклон, °.
func _paint_hoe(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	cv.draw_set_transform(a.at.round(), deg_to_rad(a.v("spin")), Vector2.ONE)
	_part(cv, [Rect2(-1.0, -30.0, 2.0, 28.0)], WOOD[1])
	_fill(cv, [Rect2(-1.0, -30.0, 1.0, 28.0)], WOOD[0])
	_part(cv, [Rect2(-1.0, -4.0, 8.0, 3.0)], STEEL)
	_fill(cv, [Rect2(-1.0, -2.0, 8.0, 1.0)], STEEL_D)


# ------------------------------------------------------------------ ВЕРХИ И НИЗЫ

## Телеграфный столб: at — земля; high — высота до макушки; провода уходят за оба края кадра.
func _paint_telegraph(cv: CanvasItem, a: Actor) -> void:
	var high: float = roundf(a.v("high", 76.0))
	cv.draw_set_transform(a.at.round(), 0.0, Vector2.ONE)
	var pc: PixelCanvas = PixelCanvas.live(cv)
	for side in [-1.0, 1.0]:
		for x in [5.0, 12.0]:
			var from: Vector2 = Vector2(side * x, -high + 5.0)
			pc.draw_polyline(_sag(from, Vector2(side * 110.0, -high + 12.0 + x * 0.4), 9.0, 18), OUT, 1.0)
	_part(cv, [Rect2(-3.0, -high, 6.0, high)], WOOD[1])
	_fill(cv, [Rect2(-3.0, -high, 1.0, high)], WOOD[0])
	_fill(cv, [Rect2(2.0, -high, 1.0, high)], WOOD[2])
	for y in [14.0, 31.0, 46.0, 60.0]:
		if y < high - 4.0:
			_fill(cv, [Rect2(-1.0, -y, 2.0, 1.0), Rect2(0.0, -y - 1.0, 1.0, 1.0)], WOOD[2])
	_part(cv, [Rect2(-15.0, -high + 8.0, 30.0, 3.0)], WOOD[1])
	_fill(cv, [Rect2(-15.0, -high + 8.0, 30.0, 1.0)], WOOD[0])
	for x in [-13.0, -6.0, 4.0, 11.0]:
		_part(cv, [Rect2(x, -high + 4.0, 3.0, 4.0)], CREAM_HI)
		_fill(cv, [Rect2(x, -high + 6.0, 3.0, 1.0)], JAR_EDGE)


## Бабочка: at — середина; машет крыльями beat раз в секунду (0 — сидит, крылья сложены).
func _paint_butterfly(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	_place(cv, a.at, a.face)
	var beat: float = a.v("beat", 7.0)
	var open: bool = beat > 0.01 and fmod(a.age * beat, 1.0) < 0.55
	if open:
		_part(cv, [Rect2(-4.0, -4.0, 3.0, 4.0), Rect2(2.0, -4.0, 3.0, 4.0), Rect2(-3.0, 0.0, 2.0, 3.0),
				Rect2(2.0, 0.0, 2.0, 3.0)], WINGS[1])
		_fill(cv, [Rect2(-4.0, -4.0, 2.0, 2.0), Rect2(3.0, -4.0, 2.0, 2.0)], WINGS[0])
		_fill(cv, [Rect2(-3.0, 1.0, 1.0, 1.0), Rect2(3.0, 1.0, 1.0, 1.0)], SPECK)
	else:
		_part(cv, [Rect2(-1.0, -5.0, 3.0, 5.0), Rect2(0.0, 0.0, 2.0, 2.0)], WINGS[1])
		_fill(cv, [Rect2(-1.0, -5.0, 1.0, 3.0)], WINGS[0])
	_fill(cv, [Rect2(0.0, -3.0, 1.0, 6.0), Rect2(-1.0, -5.0, 1.0, 1.0), Rect2(1.0, -5.0, 1.0, 1.0)], OUT)


# ------------------------------------------------------------------ КОРОБКА

## Картонная коробка: at — середина низа. part 1 — нутро и дальний клапан (добавляется до котика), part 0 — передняя
## стенка с боковыми клапанами (после котика: из-за неё видна только голова). shut 1 — закрыта; peek 0…1 — крышка
## приподнялась, в щели глаза; shake — дрожит, px.
func _paint_carton(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	var w: float = 34.0
	var h: float = 18.0
	var x0: float = -w * 0.5
	var shut: bool = a.v("shut") > 0.5
	_place(cv, a.at + Vector2(roundf(sin(a.age * 43.0) * a.v("shake")), 0.0))
	if a.v("part") > 0.5:
		if not shut:
			_part(cv, [Rect2(x0 + 3.0, -h - 8.0, w - 6.0, 8.0)], CARTON[2])
			_fill(cv, [Rect2(x0 + 3.0, -h - 8.0, w - 6.0, 1.0)], CARTON[1])
		_part(cv, [Rect2(x0 + 1.0, -h - 2.0, w - 2.0, 6.0)], CARTON_IN)
		return
	_part(cv, [Rect2(x0, -h, w, h)], CARTON[1])
	_fill(cv, [Rect2(x0, -h, w, 1.0), Rect2(x0, -h, 1.0, h)], CARTON[0])
	_fill(cv, [Rect2(x0, -1.0, w, 1.0), Rect2(x0 + w - 1.0, -h + 1.0, 1.0, h - 1.0)], CARTON[2])
	# Рыбка-штамп на боку и полоска скотча.
	_fill(cv, [Rect2(-5.0, -10.0, 8.0, 4.0), Rect2(-3.0, -11.0, 5.0, 6.0), Rect2(-8.0, -11.0, 2.0, 2.0),
			Rect2(-7.0, -9.0, 2.0, 2.0), Rect2(-8.0, -7.0, 2.0, 2.0)], CARTON[2])
	_fill(cv, [Rect2(1.0, -9.0, 1.0, 1.0)], CARTON[0])
	if shut:
		var lift: float = roundf(4.0 * clampf(a.v("peek"), 0.0, 1.0))
		if lift >= 1.0:
			_part(cv, [Rect2(x0 + 1.0, -h - lift, w - 2.0, lift)], CARTON_IN)
			if lift >= 3.0:
				_fill(cv, [Rect2(-6.0, -h - lift + 1.0, 4.0, 2.0), Rect2(2.0, -h - lift + 1.0, 4.0, 2.0)], KIR_EYE)
				_fill(cv, [Rect2(-4.0, -h - lift + 1.0, 1.0, 2.0), Rect2(4.0, -h - lift + 1.0, 1.0, 2.0)], OUT)
		_part(cv, [Rect2(x0 - 1.0, -h - 3.0 - lift, w + 2.0, 3.0)], CARTON[1])
		_fill(cv, [Rect2(x0 - 1.0, -h - 3.0 - lift, w + 2.0, 1.0)], CARTON[0])
		_fill(cv, [Rect2(-1.0, -h - 3.0 - lift, 2.0, 3.0)], CARTON[2])
		return
	_part(cv, [Rect2(x0 - 7.0, -h + 3.0, 5.0, 2.0), Rect2(x0 - 4.0, -h + 1.0, 4.0, 2.0)], CARTON[0])
	_part(cv, [Rect2(x0 + w + 2.0, -h + 3.0, 5.0, 2.0), Rect2(x0 + w, -h + 1.0, 4.0, 2.0)], CARTON[0])


# ------------------------------------------------------------------ ЗЕРКАЛО

## Зеркало в золотой раме: at — середина низа. who 1 — в нём лев: толстый Кир с гривой, 2 — Тим с длинной белой
## бородой; seen 0…1 — отражение проступило; side — куда оно смотрит; остальные числа (mood, arms, hx…) — как у
## котика: отражение повторяет движения.
func _paint_mirror(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at)
	_part(cv, [Rect2(-20.0, -3.0, 7.0, 3.0), Rect2(13.0, -3.0, 7.0, 3.0)], GOLD_D)
	_part(cv, [Rect2(-20.0, -50.0, 40.0, 47.0), Rect2(-17.0, -53.0, 34.0, 3.0), Rect2(-11.0, -56.0, 22.0, 3.0)], GOLD)
	_fill(cv, [Rect2(-20.0, -50.0, 1.0, 47.0), Rect2(-17.0, -53.0, 6.0, 1.0), Rect2(-11.0, -56.0, 22.0, 1.0)],
			TOME_INK.lightened(0.35))
	_fill(cv, [Rect2(19.0, -50.0, 1.0, 47.0), Rect2(-19.0, -4.0, 38.0, 1.0)], GOLD_D)
	var glass: Array = [Rect2(-17.0, -49.0, 34.0, 43.0), Rect2(-14.0, -52.0, 28.0, 3.0)]
	_fill(cv, [Rect2(-18.0, -50.0, 36.0, 45.0), Rect2(-15.0, -53.0, 30.0, 3.0)], OUT)
	_fill(cv, glass, MIRROR_T[1])
	_fill(cv, [Rect2(-17.0, -9.0, 34.0, 3.0)], MIRROR_T[2])
	var who: int = int(roundf(a.v("who")))
	var seen: float = clampf(a.v("seen"), 0.0, 1.0)
	if who > 0 and seen > 0.01:
		_reflection(cv, a, who)
		_place(cv, a.at)
		if seen < 0.99:
			for r in glass:
				cv.draw_rect(r, Color(MIRROR_T[1], 1.0 - seen))
	for i in 3:
		var x: float = -15.0 + 4.0 * float(i) + (3.0 if i == 2 else 0.0)
		for k in 9:
			var p: Vector2 = Vector2(x + float(k), -24.0 - 2.0 * float(k) - 3.0 * float(i))
			cv.draw_rect(Rect2(p, Vector2(1.0, 2.0)), Color(1.0, 1.0, 1.0, 0.5))


func _reflection(cv: CanvasItem, a: Actor, who: int) -> void:
	var twin: Actor = Actor.new()
	twin.at = a.at + Vector2(0.0, -7.0)
	twin.face = 1 if a.v("side", 1.0) >= 0.0 else -1
	twin.age = a.age
	twin.talk = a.talk
	twin.now = a.now.duplicate()
	twin.now["look"] = 67.0 if who == 1 else 73.0
	twin.now["wide"] = 1.5 if who == 1 else 1.1
	twin.now["tall"] = 1.0 if who == 1 else 1.1
	var lay: Dictionary = Avatar.layout(int(twin.now["look"]), 1, 0.0, a.age, 0.0, false, false, Avatar.POSE_STAND)
	var rise: float = (lay["head_v"] as Rect2).position.y + 6.0 - 11.0
	var head: Vector2 = twin.at + Vector2(1.0 * float(twin.face), rise * float(twin.now["tall"]))
	if who == 1:
		cv.draw_set_transform(head.round(), 0.0, Vector2(float(twin.face), 1.0))
		cv.draw_texture(_mane(false), Vector2(-17.0, -17.0))
	_paint_cat(cv, twin)
	cv.draw_set_transform(head.round(), 0.0, Vector2(float(twin.face), 1.0))
	if who == 1:
		cv.draw_texture(_mane(true), Vector2(-17.0, -17.0))
		return
	# Борода до пояса, усы и брови.
	_part(cv, [Rect2(-4.0, 5.0, 11.0, 5.0), Rect2(-3.0, 10.0, 9.0, 5.0), Rect2(-1.0, 15.0, 6.0, 4.0),
			Rect2(0.0, 19.0, 3.0, 3.0)], BEARD[1])
	_fill(cv, [Rect2(-3.0, 5.0, 1.0, 8.0), Rect2(0.0, 6.0, 1.0, 11.0), Rect2(3.0, 5.0, 1.0, 10.0)], BEARD[0])
	_fill(cv, [Rect2(-1.0, 9.0, 1.0, 7.0), Rect2(2.0, 8.0, 1.0, 11.0), Rect2(5.0, 6.0, 1.0, 8.0)], BEARD[2])
	_part(cv, [Rect2(-1.0, 3.0, 4.0, 2.0), Rect2(4.0, 3.0, 4.0, 2.0)], BEARD[0])
	_part(cv, [Rect2(-5.0, -5.0, 5.0, 2.0), Rect2(2.0, -5.0, 5.0, 2.0)], BEARD[0])


## Грива: круг из прядок вокруг головы; front — только воротник спереди, под мордочкой.
func _mane(front: bool) -> ImageTexture:
	var key: String = "mane%d" % int(front)
	if not _arts.has(key):
		var s: Sketch = Sketch.new(Rect2(-17.0, -17.0, 34.0, 34.0))
		s.part(func(c: PixelCanvas) -> void:
			c.draw_circle(Vector2.ZERO, 12.0, Color.WHITE)
			for i in 12:
				c.draw_circle(Vector2.from_angle(TAU * (float(i) + 0.5) / 12.0) * 12.0, 3.2, Color.WHITE), LION, OUT)
		for i in 18:
			var way: Vector2 = Vector2.from_angle(TAU * float(i) / 18.0)
			s.dab(Rect2((way * 11.0).round(), Vector2(1.0, 2.0)), LION[2])
			s.dab(Rect2((way.rotated(0.17) * 13.0).round(), Vector2(1.0, 1.0)), LION[0])
		if front:
			for y in 34:
				for x in 34:
					var p: Vector2 = Vector2(float(x) - 16.5, float(y) - 16.5)
					if p.y < 5.0 or p.length() < 6.0:
						s.img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
		_arts[key] = ImageTexture.create_from_image(s.img)
	return _arts[key]


# ------------------------------------------------------------------ СВЕТ ВСЕЙ СТРАНЕ

## Домики на горизонте: at — земля посередине; lit — сколько окошек горит (всего шестнадцать, по два в домике).
func _paint_village(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at)
	for i in HOMES.size():
		var x: float = float(HOMES[i][0])
		var w: float = float(HOMES[i][1])
		var h: float = float(HOMES[i][2])
		_part(cv, [Rect2(x, -h, w, h)], HOME_T[1], HOME_OUT)
		_part(cv, [Rect2(x - 1.0, -h - 3.0, w + 2.0, 3.0), Rect2(x, -h - 6.0, 3.0, 3.0),
				Rect2(x + w - 3.0, -h - 6.0, 3.0, 3.0)],
				HOME_T[0], HOME_OUT)
		for r in _panes(i):
			_fill(cv, [r], HOME_T[2])


func _glow_village(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at)
	var lit: int = int(floorf(a.v("lit")))
	for i in HOMES.size() * 2:
		if _lit_at(i) >= lit:
			continue
		var r: Rect2 = _panes(i / 2)[i % 2]
		cv.draw_rect(r.grow(2.0), Color(AMBER, 0.22))
		cv.draw_rect(r, WINDOW)


## Окошки i-го домика.
static func _panes(i: int) -> Array:
	var x: float = float(HOMES[i][0])
	var w: float = float(HOMES[i][1])
	var y: float = -float(HOMES[i][2]) + 3.0
	return [Rect2(x + 2.0, y, 3.0, 4.0), Rect2(x + w - 5.0, y, 3.0, 4.0)]


## Какое окошко по счёту загорается: от середины к краям — свет расходится по стране.
static func _lit_at(i: int) -> int:
	return [14, 12, 10, 8, 6, 4, 2, 0, 1, 3, 5, 7, 9, 11, 13, 15][i]


## Гирлянда лампочек: провод от at к (x1, y1) px мира, провисает на sag px; count — сколько лампочек, lit — сколько
## из них горит.
func _paint_festoon(cv: CanvasItem, a: Actor) -> void:
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var pc: PixelCanvas = PixelCanvas.live(cv)
	pc.draw_polyline(_sag(a.at, Vector2(a.v("x1"), a.v("y1")), a.v("sag", 8.0), 24), OUT, 1.0)
	var spots: PackedVector2Array = _festoon_spots(a)
	for i in spots.size():
		var c: Color = BULBS[i % BULBS.size()]
		_part(cv, [Rect2(spots[i] + Vector2(-1.0, 3.0), Vector2(3.0, 4.0))], c.darkened(0.5))
		_part(cv, [Rect2(spots[i] + Vector2(-1.0, 1.0), Vector2(3.0, 2.0))], SOCKET)


func _glow_festoon(cv: CanvasItem, a: Actor) -> void:
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var pc: PixelCanvas = PixelCanvas.live(cv)
	var spots: PackedVector2Array = _festoon_spots(a)
	for i in mini(spots.size(), int(floorf(a.v("lit")))):
		var c: Color = BULBS[i % BULBS.size()]
		pc.draw_circle(spots[i] + Vector2(0.0, 5.0), 7.0, Color(c, 0.2))
		pc.draw_circle(spots[i] + Vector2(0.0, 5.0), 4.0, Color(c, 0.35))
		cv.draw_rect(Rect2(spots[i] + Vector2(-1.0, 3.0), Vector2(3.0, 4.0)), c.lightened(0.25))
		cv.draw_rect(Rect2(spots[i] + Vector2(0.0, 3.0), Vector2(1.0, 2.0)), Color.WHITE)


func _festoon_spots(a: Actor) -> PackedVector2Array:
	var n: int = int(a.v("count", 7.0))
	var pts: PackedVector2Array = _sag(a.at, Vector2(a.v("x1"), a.v("y1")), a.v("sag", 8.0), n + 1)
	var spots: PackedVector2Array = PackedVector2Array()
	for i in n:
		spots.append(pts[i + 1].round())
	return spots


## Свечка: at — низ; lit 1 — горит, пламя дрожит.
func _paint_candle(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	_place(cv, a.at)
	_part(cv, [Rect2(-3.0, -2.0, 7.0, 2.0)], GOLD)
	_part(cv, [Rect2(-1.0, -8.0, 3.0, 6.0)], CREAM_HI)
	_fill(cv, [Rect2(1.0, -8.0, 1.0, 6.0)], SHEET[2])
	_fill(cv, [Rect2(0.0, -9.0, 1.0, 1.0)], OUT)


func _glow_candle(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5 or a.v("lit") < 0.5:
		return
	_place(cv, a.at)
	var pc: PixelCanvas = PixelCanvas.live(cv)
	var f: float = float(int(a.age * 9.0) % 2)
	pc.draw_circle(Vector2(0.0, -12.0), 9.0 + f, Color(AMBER, 0.16))
	cv.draw_rect(Rect2(-1.0, -13.0 - f, 3.0, 4.0 + f), FLAME[0][1])
	cv.draw_rect(Rect2(0.0, -12.0, 1.0, 3.0), FLAME[0][0])


## Темнота поверх площадки (добавляется последней): k 0…1 — насколько темно; at — середина круга света, r — его
## радиус (0 — света нет). Свечение и глаза (слои glow и over) остаются поверх неё.
func _paint_dark(cv: CanvasItem, a: Actor) -> void:
	var k: float = clampf(a.v("k"), 0.0, 1.0)
	if k <= 0.01:
		return
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var full: Color = Color(NIGHT, 0.94 * k)
	var r: float = roundf(a.v("r") * 0.5) * 2.0
	var far: Rect2 = Rect2(a.at.round() - Vector2(400.0, 400.0), Vector2(800.0, 800.0))
	if r < 2.0:
		cv.draw_rect(far, full)
		return
	var c: Vector2 = (a.at * 0.5).round() * 2.0
	cv.draw_rect(Rect2(far.position, Vector2(800.0, c.y - r - far.position.y)), full)
	cv.draw_rect(Rect2(far.position.x, c.y + r, 800.0, far.end.y - c.y - r), full)
	cv.draw_rect(Rect2(far.position.x, c.y - r, c.x - r - far.position.x, r * 2.0), full)
	cv.draw_rect(Rect2(c.x + r, c.y - r, far.end.x - c.x - r, r * 2.0), full)
	for y in range(int(-r), int(r), 2):
		for x in range(int(-r), int(r), 2):
			var d: float = Vector2(float(x) + 1.0, float(y) + 1.0).length() / r
			var shade: float = clampf((d - 0.35) / 0.65, 0.0, 1.0)
			shade = floorf(shade * 5.0) / 5.0
			cv.draw_rect(Rect2(c.x + float(x), c.y + float(y), 2.0, 2.0), Color(NIGHT, 0.94 * k * (0.25 + 0.75 * shade)))


## Глаза в темноте (слой over): at — ступни котика; look — чей цвет глаз; open 0…1 — открыты (моргают сами);
## gx, gy — куда смотрят.
func _paint_eyes(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5 or a.v("open", 1.0) < 0.1:
		return
	var sit: bool = a.v("sit") > 0.5
	_place(cv, a.at + Vector2(0.0, -8.0 if sit else -11.0), a.face)
	var lay: Dictionary = Avatar.layout(int(a.v("look", 67.0)), 1, 0.0, a.age, 0.0, false, false,
			Avatar.POSE_SIT if sit else Avatar.POSE_STAND)
	var top: float = (lay["head_v"] as Rect2).position.y + 2.0
	var iris: Color = Avatar.cat_coat(int(a.v("look", 67.0))).get("iris", KIR_EYE)
	if fmod(a.age + 0.4, 2.3) < 0.11:
		return
	for x in [-5.0, 2.0]:
		_fill(cv, [Rect2(x - 1.0, top + 1.0, 7.0, 3.0), Rect2(x + 1.0, top - 1.0, 3.0, 7.0)], Color(iris, 0.16))
		_fill(cv, [Rect2(x + 1.0, top, 3.0, 5.0), Rect2(x, top + 1.0, 5.0, 3.0)], iris)
		cv.draw_rect(Rect2(x + 2.0 + roundf(a.v("gx", 1.0)), top + 1.0 + minf(0.0, roundf(a.v("gy"))), 1.0, 4.0), OUT)
		cv.draw_rect(Rect2(x + 1.0, top + 1.0, 1.0, 1.0), Color.WHITE)

## Сияние за котиком: at — середина, r — радиус, k 0…1 — сила; дышит.
func _paint_halo(cv: CanvasItem, a: Actor) -> void:
	var k: float = clampf(a.v("k"), 0.0, 1.0)
	if k <= 0.02:
		return
	_place(cv, a.at)
	var pc: PixelCanvas = PixelCanvas.live(cv)
	var r: float = a.v("r", 22.0) + float(int(a.age * 6.0) % 2)
	for i in 4:
		pc.draw_circle(Vector2.ZERO, r * (1.0 - 0.2 * float(i)), Color(WINDOW, 0.13 * k))
