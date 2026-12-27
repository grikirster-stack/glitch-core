extends RefCounted
## Мимика и россыпи из шортсов «Звёздное зёрнышко» и «Физика с котиками Мурры».
## Таймеры принадлежат конкретному котику. Ничего не пишем в сохранение,
## не выбираем случайные числа у мира и не меняем закэшированную позу Avatar.
const Mood = preload("res://scripts/core/cat_mood.gd")
const StaticFur = preload("res://scripts/core/cat_static.gd")
const CHARGE := 0.88
const DIZZY := 0.84
const WET := 1.30
const MUSIC := 0.93
const JOY := 1.05
const GOLD := Color("#FFE45C")
const ICE := Color("#87DFFF")
const STAR := ["...#...", "..###..", "#######", ".#####.", ".##.##."]
const NOTE := ["..###", "..#.#", "..#..", ".##..", "###..", ".#..."]
const HEART := [".##.##.", "#######", "#######", ".#####.", "..###..", "...#..."]

var charge := 0.0
var stars := 0.0
var wet := 0.0
var music := 0.0
var joy := 0.0
var _bath := 0.0


func reset() -> void:
	charge = 0.0
	stars = 0.0
	wet = 0.0
	music = 0.0
	joy = 0.0
	_bath = 0.0


func tick(delta: float, swimming: bool) -> void:
	if GlitchFx.calm:
		reset()
		return
	charge = maxf(0.0, charge - delta)
	stars = maxf(0.0, stars - delta)
	music = maxf(0.0, music - delta)
	joy = maxf(0.0, joy - delta)
	wet = maxf(0.0, wet - delta)
	if swimming:
		_bath += delta
		wet = 0.0
	else:
		# Едва коснулся воды на один кадр — шёрстка ещё сухая.
		if _bath >= 0.15:
			soak()
		_bath = 0.0


func pulse() -> void:
	charge = CHARGE


func dizzy() -> void:
	stars = DIZZY


func soak() -> void:
	wet = WET


func sing() -> void:
	music = MUSIC
	joy = 0.0


func catch_fish() -> void:
	joy = JOY
	music = 0.0


func mood() -> int:
	if stars > 0.0:
		return Mood.SQUINT
	if charge > 0.28:
		return Mood.WOW
	if music > 0.0:
		return Mood.SING if music > 0.54 else Mood.HAPPY
	if joy > 0.0:
		return Mood.SHINE if joy > 0.5 else Mood.HAPPY
	if wet > WET - 0.29:
		return Mood.BLINK
	return Mood.NONE


func behind(c: CanvasItem, lay: Dictionary, look: int, facing: int) -> void:
	StaticFur.fluff(c, lay, Avatar.cat_coat(look)["base"], facing, _puff(), CHARGE - charge)


func _puff() -> float:
	return smoothstep(0.0, 0.64, charge)


func front(c: CanvasItem, lay: Dictionary, look: int, facing: int, breath: float, flash: float) -> void:
	var face := mood()
	if face == Mood.NONE and fposmod(breath + 0.33 * (look % 9), 3.4) < 0.11 and breath > 0.2:
		face = Mood.BLINK
	if face != Mood.NONE:
		var fur: Color = Avatar.cat_coat(look)["base"]
		fur = fur.lerp(Avatar.HURT, flash * 0.6)
		var mask: bool = BiomeStyle.outfit(World.biome).get("face", "") == "respirator"
		Mood.draw(c, lay, fur, facing, face, mask)
	if wet > 0.0:
		_drops(c, facing)
	if charge > 0.0:
		StaticFur.crackle(c, lay, facing, _puff(), CHARGE - charge)
	if stars > 0.0:
		var age := DIZZY - stars
		for i in 3:
			var a := age * TAU * 1.1 + TAU * i / 3.0
			sign_at(c, STAR, Vector2(cos(a) * 10.0, -26 + sin(a) * 3.0), GOLD, stars * 5)
	elif music > 0.0:
		_notes(c, facing)
	elif joy > 0.0:
		var k := 1.0 - joy / JOY
		sign_at(c, HEART, Vector2(facing * 6.0, -22 - 11 * k - 3 * sin(PI * k)), Color("#FF8597"), joy * 4)


## Одна дорожка из пяти капель. Сначала разлетаются в стороны, потом падают.
func _drops(c: CanvasItem, facing: int) -> void:
	for i in 5:
		var k := (WET - wet - 0.13 * i) / 0.78
		if k < 0.0 or k >= 1.0:
			continue
		var side := facing * (1 if i % 2 == 0 else -1)
		var p := Vector2(side * (6 + k * (10 - i)), -7.0 + i % 3 + 31 * k * k - 12 * k).round()
		c.draw_rect(Rect2(p, Vector2(2, 2)), Color("#5099D2"))
		c.draw_rect(Rect2(p + Vector2.UP, Vector2(1, 2)), Color("#C8F0FF"))


func _notes(c: CanvasItem, facing: int) -> void:
	for i in 2:
		var k := (MUSIC - music - i * 0.22) / 0.71
		if k < 0.0 or k >= 1.0:
			continue
		var p := Vector2(facing * (11.0 + 5.0 * sin(k * PI) + k * 4), -6.0 - k * 24)
		sign_at(c, NOTE, p, GOLD if i == 0 else ICE, (1.0 - k) * 4)


## Иконки маленькие, но должны читаться и на снегу, и над лавой.
## Контур затем цвет. Отрисовка полосками по строкам рисунка.
static func sign_at(c: CanvasItem, rows: Array, at: Vector2, tint: Color, opacity: float) -> void:
	var alpha := clampf(opacity, 0.0, 1.0)
	var pos := (at - Vector2(rows[0].length(), rows.size()) * 0.5).round()
	for border in [1, 0]:
		var color := Color(Avatar.OUTLINE if border else tint, alpha)
		for y in rows.size():
			var row: String = rows[y]
			var x := row.find("#")
			while x >= 0:
				var end := row.find(".", x)
				if end < 0:
					end = row.length()
				c.draw_rect(Rect2(pos + Vector2(x, y), Vector2(end - x, 1)).grow(border), color)
				x = row.find("#", end)
