extends RefCounted
## Мимика и россыпи из шортсов «Звёздное зёрнышко» и «Физика с котиками Мурры», а из «Робототехники с котиками» —
## лапка, которая тянется к вещи, «ура!» и «ой!».
## Таймеры принадлежат конкретному котику. Ничего не пишем в сохранение,
## не выбираем случайные числа у мира и не меняем закэшированную позу Avatar.
const Mood = preload("res://scripts/core/cat_mood.gd")
const StaticFur = preload("res://scripts/core/cat_static.gd")
const CHARGE := 0.88
const DIZZY := 0.84
const WET := 1.30
const MUSIC := 0.93
const JOY := 1.05
const REACH := 0.26
const CHEER := 1.08
const GASP := 0.72
const BOUNCE := 0.36    ## один подскок от радости, с
const START := 0.2      ## вздрог от испуга, с
const STRETCH := 0.06   ## за столько секунд лапка вытягивается
const TUCK := 0.08      ## и за столько прячется
const ARM_MIN := 6.0    ## короче вытянутую лапку не видно, px
const ARM_MAX := 10.0   ## а дальше она не достаёт
const GOLD := Color("#FFE45C")
const ICE := Color("#87DFFF")
const ALARM := Color("#FF7A5C")
const LOVE := Color("#FF8597")
const STAR := ["...#...", "..###..", "#######", ".#####.", ".##.##."]
const NOTE := ["..###", "..#.#", "..#..", ".##..", "###..", ".#..."]
const HEART := [".##.##.", "#######", "#######", ".#####.", "..###..", "...#..."]
const SPARK := [".#.", "###", ".#."]
const BANG := ["##", "##", "##", "##", "..", "##", "##"]

var charge := 0.0
var stars := 0.0
var wet := 0.0
var music := 0.0
var joy := 0.0
var paw := 0.0
var cheers := 0.0
var fright := 0.0
var _bath := 0.0
## Где от середины тела то, к чему тянется лапка.
var _way := Vector2.ZERO


func reset() -> void:
	charge = 0.0
	stars = 0.0
	wet = 0.0
	music = 0.0
	joy = 0.0
	paw = 0.0
	cheers = 0.0
	fright = 0.0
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
	paw = maxf(0.0, paw - delta)
	cheers = maxf(0.0, cheers - delta)
	fright = maxf(0.0, fright - delta)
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


## Тронул вещь или поставил блок: way — где они от середины тела. Лапка, которая уже вытянута, вытянутой и остаётся:
## стену ставят блок за блоком.
func reach(way: Vector2) -> void:
	paw = REACH if paw <= 0.0 else REACH - STRETCH
	_way = way


## Вышло, чего он добивался.
func cheer() -> void:
	cheers = CHEER


## Вздрогнул.
func gasp() -> void:
	fright = GASP


func _bounce() -> float:
	return absf(sin(PI * (CHEER - cheers) / BOUNCE))


func _jolt() -> float:
	return sin(PI * minf((GASP - fright) / START, 1.0))


## На сколько точек котик сейчас подскочил. В воздухе и в воде не от чего оттолкнуться.
func hop(on_ground: bool) -> float:
	if not on_ground:
		return 0.0
	if fright > 0.0:
		return roundf(4.0 * _jolt())
	if cheers > 0.0:
		return roundf(3.0 * _bounce())
	return 0.0


## Раскладка, в которой лапки заняты реакцией. Общую раскладку Avatar не трогаем, рисует их Avatar._cat_limb.
func pose(lay: Dictionary, facing: int) -> Dictionary:
	if fright <= 0.0 and cheers <= 0.0 and paw <= 0.0:
		return lay
	lay = lay.duplicate()
	var by := (lay["torso"] as Rect2).position.y
	if fright > 0.0:
		# Прижаты к щекам, обе поверх мордочки.
		lay["limbs"] = [_cheek(4.0, 4.0, 5.0, by, facing), _cheek(-7.0, 3.0, -6.0, by, facing)]
		lay["limbs_back"] = []
	elif cheers > 0.0:
		var up := 1.0 if _bounce() > 0.5 else 0.0
		lay["limbs"] = [_raised(4.0, 9.0, by, up, facing)]
		lay["limbs_back"] = [_raised(-11.0, -12.0, by, up, facing)]
	else:
		_stretch(lay, by, facing)
	return lay


static func _cheek(shoulder: float, long: float, cheek: float, by: float, facing: int) -> Array:
	return _limb([Rect2(shoulder, by + 1.0, long, 4.0)], Rect2(cheek, by - 4.0, 3.0, 5.0),
			Rect2(cheek + 1.0, by, 2.0, 1.0), facing)


static func _raised(shoulder: float, wrist: float, by: float, up: float, facing: int) -> Array:
	var top := by - 3.0 - up
	return _limb([Rect2(shoulder, by + 1.0, 8.0, 3.0), Rect2(wrist, top, 3.0, 6.0 + up)],
			Rect2(wrist, top - 3.0, 3.0, 4.0), Rect2(wrist + 1.0, top - 2.0, 1.0, 2.0), facing)


## Прямая лапка к вещи, без локтя: он выгнулся бы не в ту сторону. К вещи за спиной тянется дальняя, из-за тела.
func _stretch(lay: Dictionary, by: float, facing: int) -> void:
	var thing := Vector2(_way.x * facing, _way.y)
	var behind := thing.x < -6.0
	var from := Vector2(-5.0 if behind else 4.0, by + 2.0)
	var aim := thing - from
	# Круто вверх лапка закрыла бы мордочку.
	var least := maxf(aim.y * -1.2, 1.0)
	aim.x = minf(aim.x, -least) if behind else maxf(aim.x, least)
	var grown := clampf(minf((REACH - paw) / STRETCH, paw / TUCK), 0.0, 1.0)
	var to := (from + aim.normalized() * (clampf(aim.length(), ARM_MIN, ARM_MAX) * grown)).round()
	var steps := maxi(1, ceili(from.distance_to(to) / 1.5))
	var sleeve := []
	for i in steps + 1:
		sleeve.append(Rect2(from.lerp(to, float(i) / steps).round() - Vector2.ONE, Vector2(3.0, 3.0)))
	var hand := Rect2(to - Vector2(2.0, 2.0), Vector2(4.0, 4.0))
	var tip := hand.position.x if to.x < from.x else hand.end.x - 1.0
	lay["limbs_back" if behind else "limbs"] = [
			_limb(sleeve, hand, Rect2(tip, hand.position.y + 1.0, 1.0, 2.0), facing)]


## Лапка для Avatar._cat_limb: рукав с ладошкой одним силуэтом, ладошка и подушечка на ней.
static func _limb(sleeve: Array, hand: Rect2, pad: Rect2, facing: int) -> Array:
	var parts := []
	for part: Rect2 in sleeve + [hand]:
		parts.append(Avatar.mirror(part, facing))
	return [parts, Avatar.mirror(hand, facing), Avatar.mirror(pad, facing)]


func mood() -> int:
	if stars > 0.0:
		return Mood.SQUINT
	if charge > 0.28 or fright > 0.0:
		return Mood.WOW
	if cheers > 0.0:
		return Mood.SHINE if cheers > 0.35 else Mood.HAPPY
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


## amb — чем мир сейчас затемнён. Значки вокруг котика ночь не гасит: лазутчик крадётся в темноте, и «!» там виден.
func front(c: CanvasItem, lay: Dictionary, look: int, facing: int, breath: float, flash: float, amb: Color) -> void:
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
			draw_sign(c, STAR, Vector2(cos(a) * 10.0, -26 + sin(a) * 3.0), Atelier.unlit(GOLD, amb), stars * 5)
	elif fright > 0.0:
		draw_sign(c, BANG, Vector2(0.0, -27.0 - 2.0 * _jolt()), Atelier.unlit(ALARM, amb), fright * 6)
	elif cheers > 0.0:
		_sparks(c, Atelier.unlit(GOLD, amb))
	elif music > 0.0:
		_notes(c, facing, amb)
	elif joy > 0.0:
		var k := 1.0 - joy / JOY
		draw_sign(c, HEART, Vector2(facing * 6.0, -22 - 11 * k - 3 * sin(PI * k)), Atelier.unlit(LOVE, amb), joy * 4)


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


## С каждым подскоком от лапок разлетается пара искорок.
func _sparks(c: CanvasItem, tint: Color) -> void:
	for i in 3:
		var k := (CHEER - cheers - i * BOUNCE) / 0.5
		if k < 0.0 or k >= 1.0:
			continue
		for side in [-1.0, 1.0]:
			draw_sign(c, SPARK, Vector2(side * (12.0 + 8.0 * k), -(13.0 + 14.0 * k - 8.0 * k * k)), tint, (1.0 - k) * 3)


func _notes(c: CanvasItem, facing: int, amb: Color) -> void:
	for i in 2:
		var k := (MUSIC - music - i * 0.22) / 0.71
		if k < 0.0 or k >= 1.0:
			continue
		var p := Vector2(facing * (11.0 + 5.0 * sin(k * PI) + k * 4), -6.0 - k * 24)
		draw_sign(c, NOTE, p, Atelier.unlit(GOLD if i == 0 else ICE, amb), (1.0 - k) * 4)


## Иконки маленькие, но должны читаться и на снегу, и над лавой.
## Контур затем цвет. Отрисовка полосками по строкам рисунка. c — холст: им подписан и заводной котик.
static func draw_sign(c, rows: Array, at: Vector2, tint: Color, opacity: float) -> void:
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
