extends RefCounted
## Солнечный зайчик у лапы (ADR-039, docs/star-echo.md). Луч упал на воду рядом с ладонью — по воде скачет зайчик
## из света, и лапа ловит его, как любая кошка: тянется, хлопает, подержит на пальцах и отпустит. Куда светят, туда
## он и прыгает. Каждый видит зайчика у себя: рыбу, воду, луч и файл мира он не трогает.

## Дальше FAR клеток от ладони зайчика не видно, дальше GRAB лапа до него не дотянется — он её дразнит.
const FAR := 8
const GRAB := 4
## Луч погас: зайчик держится HOLD секунд (схема мигает), а лапа тянется к нему до SEEK.
const HOLD := 0.3
const SEEK := 0.9
## Прыжок на пальцы или с них, с; сколько зайчик на них сидит.
const HOP := 0.28
const SIT := 1.2
## Сильнее этого пальцы вбок не гнутся, px.
const LEAN := 26.0
## Песен подряд, дальше — одна за REST секунд: луч горит сам, а лапу у берега не выключить.
const SONGS := 4.0
const REST := 60.0
## Котик дальше этого (px) от лапы её не слышит и о зайчике не читает.
const HEARD := 420.0
const SAY := "Лапа ловит солнечного зайчика! Подвинь луч — и он поскачет дальше."   # i18n: таблица

## Левая половина, как у рисунков StarEchoArt. Цвет даёт луч.
const ROWS: PackedStringArray = [
	"..oo...",
	".ohho..",
	".ohpho.",
	".ohpho.",
	"..ohho.",
	"..ohhhh",
	".ohhhhh",
	"ohhkhhh",
	"ohhkhhh",
	"ohpphhp",
	".ohhhhk",
	"..obbbb",
	".ohhhhh",
	".ohhhoh",
	"..ooo.o",
]
const COAT: Dictionary = {
	"o": Color("#6B74A8"), "h": Color.WHITE, "b": Color("#E4EAFF"), "p": StarEchoArt.PAD, "k": StarEchoArt.INK,
}

enum {AIM, UP, TOP, DOWN}

static var _art: ImageTexture

## Цвет зайчика (0 — его нет), куда упал луч и где зайчик сейчас: от поверхности воды под ладонью.
var mask: int = 0
var at: Vector2
var pos: Vector2
## Пальцы тянутся вбок, px, и хлопок ладони: 0 — стоит, 1 — внизу.
var lean: float = 0.0
var dip: float = 0.0
var phase: int = AIM
## Поймала на этом месте: с каждым разом лапа терпеливее.
var catches: int = 0
## На сколько песен у неё сейчас хватит охоты.
var voice: float = SONGS
var _seen: int = 0
var _spot: Vector2
var _from: Vector2
var _reach: float = 0.0
var _goal: float = 0.0
var _t: float = 0.0
var _look: float = 0.0
var _dark: float = SEEK


func clear() -> void:
	mask = 0
	lean = 0.0
	dip = 0.0
	phase = AIM
	_seen = 0
	_reach = 0.0
	_goal = 0.0
	_look = 0.0
	_dark = SEEK


## Кадр охоты у ладони в клетке palm; free — лапа не занята именем. Возвращает, что началось: UP — хлопнула,
## TOP — поймала, −1 — ничего нового.
func tick(delta: float, palm: Vector2i, pulse: float, free: bool) -> int:
	voice = minf(SONGS, voice + delta / REST)
	_look -= delta
	if _look <= 0.0:
		_look = 0.2
		_see(palm)
	_t += delta
	if free and _seen != 0:
		_dark = 0.0
		if _seen != mask or _spot != at:
			if mask == 0:
				pos = _spot
			mask = _seen
			at = _spot
			catches = 0
			_begin(DOWN)
	else:
		_dark += delta
		if _dark >= HOLD:
			mask = 0
	var was: int = phase
	_bend(delta)
	if mask != 0:
		_jump(Vector2(StarEchoArt.bend(lean, -66.0), StarEchoArt.tips(Game.game_time, pulse, dip) + 3.0))
	else:
		phase = AIM
	return phase if phase != was and phase in [UP, TOP] else -1


func near() -> bool:
	return absf(at.x) <= GRAB * World.TILE


func _patience() -> float:
	return minf(0.9 + 0.6 * catches, 8.0)


func _begin(next: int) -> void:
	phase = next
	_from = pos
	_t = 0.0


## Ближайшая к ладони вода под лучом; лёд луча не пускает, зайчик скачет по нему сверху. Мимо воды, но по самой
## лапе — скачет по лапе.
func _see(palm: Vector2i) -> void:
	_seen = 0
	var beams: Beams = World.beams
	if beams == null:
		return
	for d in range(2, FAR + 1):
		for x: int in [d, -d]:
			var cell := palm + Vector2i(x, 0)
			var tile: int = World.get_tile_v(cell)
			if tile == IDs.T.WATER or tile == IDs.T.ICE:
				_seen = beams.color_at(cell if tile == IDs.T.WATER else cell + Vector2i.UP)
				if _seen != 0:
					_spot = Vector2(x * World.TILE, 0)
					return
	for y in 5:
		for x: int in [0, 1, -1]:
			_seen = beams.color_at(palm + Vector2i(x, -y))
			if _seen != 0:
				_spot = Vector2(x, -y) * World.TILE + Vector2(0, 15 if y > 0 else 0)
				return


func _bend(delta: float) -> void:
	if mask != 0:
		_goal = 0.0 if phase == TOP else clampf(at.x * 0.6, -LEAN, LEAN)
	elif _dark >= SEEK:
		_goal = 0.0
	_reach = lerpf(_reach, _goal, 1.0 - exp(-7.0 * delta))
	if absf(_reach - _goal) < 0.5:
		_reach = _goal
	lean = _reach
	if mask != 0 and phase == AIM and near() and _t > _patience() - 0.4:
		lean += 2.0 * signf(sin(_t * 42.0))   # вот-вот прыгнет: по-кошачьи дрожит
	dip = move_toward(dip, 1.0 if mask != 0 and phase == UP else 0.0, delta * 6.0)


func _jump(tips: Vector2) -> void:
	match phase:
		AIM:
			# До дальнего лапе не достать, и скачет он выше.
			pos = at - Vector2(0, roundf((4.0 if near() else 9.0) * maxf(0.0, sin(_t * 5.0))))
			if near() and _t >= _patience():
				_begin(UP)
		TOP:
			pos = tips
			if _t >= SIT:
				_begin(DOWN)
		_:
			var k: float = minf(_t / HOP, 1.0)
			pos = _from.lerp(tips if phase == UP else at, k) - Vector2(0, 18.0 * sin(PI * k))
			if k >= 1.0:
				catches += int(phase == UP)
				_begin(TOP if phase == UP else AIM)


func draw(c: Node2D) -> void:
	if mask == 0:
		return
	if _art == null:
		_art = StarEchoArt._bake(ROWS, COAT, true)
	var tint: Color = LightBud.tone_of(mask)
	for i in 3:
		var x: float = at.x + roundf(sin(Game.game_time * 3.0 + i * 1.7))
		c.draw_rect(Rect2(x - 6 + i * 2, 2 + i * 2, 13 - i * 4, 1), Color(tint.lightened(0.55), 0.85 - 0.2 * i))
	if phase in [UP, TOP]:
		var age: float = _t + (HOP if phase == TOP else 0.0)
		if age < 0.6:
			c.draw_set_transform(Vector2(at.x, 0))
			StarEchoArt._ring(c, 8.0 + roundf(34.0 * age), Color(tint.lightened(0.55), 1.0 - age / 0.6))
			c.draw_set_transform(Vector2.ZERO)
	c.draw_circle(pos - Vector2(0, 7), 11.0, Color(tint, 0.28))
	c.draw_texture(_art, (pos - Vector2(6, 14)).round(), tint.lightened(0.55))
