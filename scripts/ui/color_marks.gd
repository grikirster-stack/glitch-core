class_name ColorMarks
extends RefCounted
## Знаки цвета (доступность, docs/adr/0030-color-marks.md): цвет луча виден не только цветом.
## Знак — сетка 3×3 из блоков 2×2 px. У каждой основы свои блоки: красный — средний ряд
## (черта «−»), зелёный — средний столбец (палочка «|»), синий — четыре угла (точки «⁘»).
## Знак смеси — сумма блоков её основ, как и сам цвет — сумма лучей (Beams: R | G = Y):
## жёлтый — «+», пурпурный — «H», голубой — «I», белый — все девять блоков, полный квадрат.
## Семь знаков различаются формой, поэтому цвета, что сливаются при дальтонизме (синий и
## пурпурный, голубой и белый, красный и зелёный), различает и тот, кто их цвета не видит.
##
## Знак стоит на тёмной бусине: на луче — через STEP клеток (WorldFX), на цветном стекле, на
## плашке «НОВЫЙ ЦВЕТ» и в ряду смесей карточки «Зажги семь дуг» (HUD). Включает настройка
## «Знаки цвета на лучах» (Profile.read_color_marks); выключена — игра рисуется как прежде.

## Сторона бусины, px мира. Чётная, как ширина линии луча (4 px): бусина стоит ровно по её
## середине. Знак — 6×6 внутри (3×3 блока по 2 px), по 1 px подложки с краёв. Кольцо в 1 px с
## перекладинами в 2 px на таком поле слипалось: белый был светлым квадратом в точках.
const SIZE: int = 8
## Блоки основ на сетке 3×3 (столбец, ряд).
const BLOCKS: Dictionary = {
	1: [Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1)],
	2: [Vector2i(1, 0), Vector2i(1, 1), Vector2i(1, 2)],
	4: [Vector2i(0, 0), Vector2i(2, 0), Vector2i(0, 2), Vector2i(2, 2)],
}
## Бусина на луче — через столько клеток, по сетке мира, а не от начала луча: луч стал длиннее
## или короче — прежние бусины стоят где стояли.
const STEP: int = 5
## Подложка бусины до окраски: тёмная, штрих на ней читается на любом фоне. Рисуется с цветом
## луча, поэтому бусина — тёмный тон своего луча, а штрих — сам цвет луча (ночью светится,
## как линия: Emission.glow_colors).
const BG: Color = Color(0.2, 0.17, 0.24)
## Подсказка к настройке: как читать знаки.
const LEGEND: String = "Черта — красный, палочка — зелёный, четыре точки — синий. Смесь — знаки вместе: жёлтый «+», пурпурный «H», голубой «I», белый — полный квадрат"   # i18n: таблица

static var _on: bool = false
static var _known: bool = false
## Номер настройки: растёт при каждой смене (WorldFX перерисовывает луч).
static var rev: int = 0
static var _atlas: ImageTexture = null


## Включены ли знаки. Первый раз — из профиля (как «Меньше глитча»), дальше — что задало меню.
static func enabled() -> bool:
	if not _known:
		_on = Profile.read_color_marks()
		_known = true
	return _on


## Включить или выключить знаки в этом процессе (меню, сценарий). В профиль пишет меню.
static func set_on(on: bool) -> void:
	if _known and _on == on:
		return
	_on = on
	_known = true
	rev += 1


## Клетки бусины 8×8 под блоками основы (BeamColors.R, BeamColors.G или BeamColors.B; другое — пусто).
static func strokes(base: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for b in BLOCKS.get(base, []):
		for dy in 2:
			for dx in 2:
				out.append(Vector2i(1 + b.x * 2 + dx, 1 + b.y * 2 + dy))
	return out


## Клетки знака цвета mask (1…7): сумма штрихов его основ, без повторов. Ключ — Vector2i.
static func glyph(mask: int) -> Dictionary:
	var out: Dictionary = {}
	for base in [BeamColors.R, BeamColors.G, BeamColors.B]:
		if mask & base:
			for c in strokes(base):
				out[c] = true
	return out


## Семь бусин в одной текстуре 56×8: подложка BG, штрихи белые. Рисуется с цветом луча
## (modulate): белое становится цветом луча, подложка — его тёмным тоном. Одна текстура —
## бусины луча идут одной пачкой отрисовки.
static func atlas() -> ImageTexture:
	if _atlas == null:
		var img: Image = Image.create(SIZE * 7, SIZE, false, Image.FORMAT_RGBA8)
		img.fill(BG)
		for mask in range(1, 8):
			var ox: int = (mask - 1) * SIZE
			for c in glyph(mask):
				img.set_pixel(ox + c.x, c.y, Color.WHITE)
		_atlas = ImageTexture.create_from_image(img)
	return _atlas


## Место бусины цвета mask в атласе.
static func region(mask: int) -> Rect2:
	return Rect2(float((mask - 1) * SIZE), 0.0, float(SIZE), float(SIZE))


## Нарисовать бусину со знаком mask в item: rect — куда (сторона, кратная SIZE, — без размытия),
## tint — цвет штриха (обычно цвет луча, с альфой плашки).
static func draw(item: CanvasItem, rect: Rect2, mask: int, tint: Color) -> void:
	if mask <= 0 or mask > 7:
		return
	item.draw_texture_rect_region(atlas(), rect, region(mask), tint)


## Где на лучах стоят бусины: [{"cell": Vector2i, "mask": int}]. segments и cells — как у
## BeamColors. Бусина — в клетке воздуха на ходу луча, по сетке мира через STEP клеток (вдоль
## столбца — по y, иначе по x); отрезок короче, где такой клетки нет, — бусина в его середине.
## На перекрёстке (в клетке есть и чужой цвет) бусины нет: чей это знак, было бы не понять.
static func beads(segments: Array, cells: Dictionary) -> Array:
	var out: Array = []
	var taken: Dictionary = {}
	for s in segments:
		var mask: int = int(s["color"]) & 7
		var air: int = int(s.get("air", 0))
		if mask == 0 or air <= 0:
			continue
		var step: Vector2i = BeamColors.DIR[int(s["dir"]) & 7]
		var from: Vector2i = s["from"]
		var free: Array[Vector2i] = []
		var placed: bool = false
		for k in range(1, air + 1):
			var c: Vector2i = from + step * k
			if (int(cells.get(c, mask)) & 7) != mask:
				continue
			free.append(c)
			var along: int = c.y if step.x == 0 else c.x
			if posmod(along, STEP) == 0:
				placed = true
				if not taken.has(c):
					taken[c] = true
					out.append({"cell": c, "mask": mask})
		if not placed and not free.is_empty():
			var mid: Vector2i = free[(free.size() - 1) / 2]
			if not taken.has(mid):
				taken[mid] = true
				out.append({"cell": mid, "mask": mask})
	return out
