class_name LockSigns
extends RefCounted
## Замок со значками (решение владельца 25.12.2026, #984; docs/adr/0018-farmilka-calls.md, § 3.5): три места,
## на каждом один из четырёх значков — 64 замка. Кто угадал, тот пользуется сундуком.
## Правила — в Chest и NetLapse, здесь — сами значки: номер замка, слова и рисунок.

const PLACES: int = 3
const SIGNS: int = 4
## Замков всего. Номер — от 1 до CODES, 0 — замка нет.
const CODES: int = 64
## Угадавших один замок помним не больше: остальные угадают заново.
const SOLVERS_MAX: int = 16
# i18n: таблица
const NAMES: Array = ["лапка", "рыбка", "звезда", "луна"]
const COLORS: Array = [Color("#F4E9CD"), Color("#7CC4F2"), Color("#FFD84A"), Color("#C3A6F5")]
## Рисунок значка — SIZE × SIZE точек.
const SIZE: int = 11
const ART: Array = [
	["...##.##...", "...##.##...", "##.##.##.##", "##.......##", "##..###..##", "...#####...", "..#######..",
		"..#######..", "..#######..", "...##.##...", "..........."],
	["...........", "....###....", "..######..#", ".########.#", "##.########", "###########", ".########.#",
		"..######..#", "....###....", "...........", "..........."],
	[".....#.....", ".....#.....", "....###....", "....###....", "###########", ".#########.", "..#######..",
		"...#####...", "..###.###..", "..##...##..", ".##.....##."],
	["....####...", "..####.....", ".####......", ".###.......", "####.......", "####.......", "####......#",
		".####....##", ".##########", "..########.", "....####..."],
]


## Номер замка по значкам на местах (0…SIGNS−1).
static func code_of(signs: Array) -> int:
	var code: int = 0
	for i in range(PLACES - 1, -1, -1):
		code = code * SIGNS + clampi(int(signs[i]), 0, SIGNS - 1)
	return code + 1


## Значки замка по номеру. Замка нет — три лапки.
static func signs_of(code: int) -> Array:
	var rest: int = clampi(code, 1, CODES) - 1
	var out: Array = []
	for i in PLACES:
		out.append(rest % SIGNS)
		rest /= SIGNS
	return out


## Номер замка из команды или файла: лишнее — замка нет.
static func clean(code: int) -> int:
	return code if code >= 1 and code <= CODES else 0


## Замок наугад — сундукам, запертым до появления значков. Не три одинаковых: их пробуют первыми.
static func random(rng: RandomNumberGenerator) -> int:
	while true:
		var code: int = rng.randi_range(1, CODES)
		var signs: Array = signs_of(code)
		if signs[0] != signs[1] or signs[1] != signs[2]:
			return code
	return 1


## «лапка, рыбка, луна» — замок словами, чтобы сказать его другу.
static func words(code: int) -> String:
	var said: PackedStringArray = []
	for mark in signs_of(code):
		said.append(Tr.s(String(NAMES[mark])))
	return ", ".join(said)


## Нарисовать значок mark с левым верхним углом at; точка — scale пикселей.
static func draw(canvas: CanvasItem, mark: int, at: Vector2, scale: float, color: Color) -> void:
	for y in SIZE:
		var row: String = ART[mark][y]
		var x: int = 0
		while x < SIZE:
			if row[x] == ".":
				x += 1
				continue
			var from: int = x
			while x < SIZE and row[x] != ".":
				x += 1
			canvas.draw_rect(Rect2(at + Vector2(from, y) * scale, Vector2(x - from, 1) * scale), color)
