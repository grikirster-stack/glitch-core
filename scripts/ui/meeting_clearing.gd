extends RefCounted
## Координаты полянки считаются от середины грядки. На узком экране
## камера идёт за героем, кнопки и касания используют тот же сдвиг.
const Cats = preload("res://scripts/ui/meeting_cats.gd")
const Mood = Cats.Mood
const Ship = preload("res://scripts/core/rocket_art.gd")
const MeetingSky = preload("res://scripts/ui/meeting_sky.gd")
const Ink = preload("res://scripts/ui/answer_sky.gd")
const X := [-196, -142, -88, 55, 104, 153, 202]
# От середины цветка до кончика мордочки оставляем зазор для лепестков.
# Справа котёнок меньше ростом, ему можно встать чуть ближе.
const FLOWER_X := 2.0
const KITTEN_X := FLOWER_X + 16.0
## Больше стольких друзей на поляне не помещается.
const MATES := 3
const GOLD := Ink.GOLD
const PAPER := Ink.PAPER
var _sky := MeetingSky.new()
var reply := 0.0
var voice := 0.0
var duet := false


static func stop_at(seat: int) -> float:
	if seat < 0:
		return FLOWER_X - 18.0
	return X[seat] + (22.0 if seat < 3 else -22.0)


## Где встанет друг i, пока котик у места seat: у грядки — за спиной, возле котолёта, в гостях — с другой стороны
## того, с кем говорят. У крайних двоих и там за спиной: дальше поляна кончается.
static func mate_at(seat: int, i: int) -> float:
	var back := 11.0 * i
	if seat < 0:
		return stop_at(seat) - 17.0 - back
	var side := -1.0 if seat < 3 else 1.0
	if seat == 0 or seat == X.size() - 1:
		return stop_at(seat) - side * (13.0 + back)
	return X[seat] + side * (21.0 + back)


static func _floor(room: Rect2) -> float:
	if room.size.y < 380:
		return room.end.y - 128
	return room.end.y - clampf(0.30 * room.size.y, 161, 260)


static func _zoom(room: Rect2) -> float:
	return minf(clampf(room.size.x / 452.0, 1.65, 4.0), (_floor(room) - room.position.y) / 110.0)


static func _origin(room: Rect2, x: float) -> Vector2:
	var scroll := maxf(0, _zoom(room) * 229 - room.size.x * 0.5)
	return Vector2(room.get_center().x - clampf(x * _zoom(room), -scroll, scroll), _floor(room)).round()


static func place_at(room: Rect2, seat: int, x: float) -> Vector2:
	return _origin(room, x) + Vector2(FLOWER_X if seat < 0 else float(X[seat]), -16) * _zoom(room)


static func near(room: Rect2, pos: Vector2, x: float) -> int:
	var radius := maxf(22, _zoom(room) * 22)
	for seat in range(-1, X.size()):
		var dv := (pos - place_at(room, seat, x)).abs()
		if dv.x <= radius and dv.y <= radius * 1.32:
			return seat
	return -2


static func action_rect(room: Rect2) -> Rect2:
	var width := minf(262, room.size.x - 136)
	return Rect2(floorf(room.get_center().x - width * 0.5), room.end.y - 49, width, 44)


static func arrow(room: Rect2, side: int) -> Rect2:
	var pad := action_rect(room)
	var x := pad.position.x - 58 if side < 0 else pad.end.x + 14
	return Rect2(x, pad.position.y, 44, 44)


func draw(c: Control, room: Rect2, x: float, spot: int, mask: int, flight: float, bloom: float,
		arrived: bool, t: float, mates: Dictionary = {}) -> void:
	var z := _zoom(room)
	var o := _origin(room, x)
	var ground := o.y
	_sky.draw(c, room, ground, z, mask, t, reply)
	var ship := o + Vector2(-43, -9) * z
	if flight > 0.0:
		ship.y -= (ground + 24) * flight * flight
		Ship.fly(c, ship, z, t)
	else:
		Ship.draw(c, ship, z, Ship.LANDED)
	for seat in RollCall.SEATS:
		var at := o + Vector2(X[seat], 0) * z
		if at.x < -26 * z or at.x > c.size.x + 26 * z:
			continue
		var hue := RollCall.tone(seat)
		var talking := spot == seat
		var face := 1 if x >= X[seat] else -1
		_shadow(c, at, z)
		var smile := Mood.HAPPY if flight > 0.0 or (talking and arrived) else Mood.NONE
		Cats.draw(c, seat, at, z, face, false, talking or flight > 0.0, t, smile)
		var glint := at - Vector2(0, (42 + sin(t * 2.5 + seat)) * z)
		c.draw_circle(glint, z * 7, Color(Ink.INK, 0.64))
		RollCallFx.star(c, glint, hue, z * (7.0 if talking else 4.4))
		if talking:
			c.draw_arc(glint, 9.0 * z, 0.0, TAU, 28, PAPER, 1.5)
		elif not UI.touch_on and z >= 2.0:
			Ink._label(c, Rect2(glint + Vector2(5 * z, -10), Vector2(18, 20)), str(seat + 1), UI.FONT.small, PAPER)
	var kitty := o + Vector2(KITTEN_X, 1) * z
	_shadow(c, kitty, z * 0.68)
	var singing := voice > 0.0 and spot == -1
	var mood := Mood.SHINE if bloom > 0.0 and bloom < 1.0 else Mood.NONE
	if reply > 0.0:
		mood = Mood.WOW
	Cats.draw(c, -2, kitty, z, -1, false, spot == -1, t, Mood.SING if singing else mood)
	if flight <= 0.0:
		_draw_mates(c, o, z, spot, mates, t, Mood.SING if singing and duet else mood)
		var hero := o + Vector2(x, 6.0) * z
		_shadow(c, hero, z)
		var face := 1 if stop_at(spot) > x else -1
		if arrived:
			face = -1 if spot >= 0 and spot < 3 else 1
		Cats.draw(c, -1, hero, z, face, not arrived, false, t, Mood.SING if singing and duet else mood)
		if spot >= 0 or not arrived:
			RollCallFx.star(c, hero - Vector2(0, 38.0 * z), GOLD, 3 * z)
	_garden(c, o + Vector2(FLOWER_X, 8) * z, z, bloom, mask, t)


## Друзья идут следом и смотрят туда же, куда котик.
static func _draw_mates(c: Control, o: Vector2, z: float, spot: int, mates: Dictionary, t: float, mood: int) -> void:
	var order: Array = mates.keys()
	for i in range(order.size() - 1, -1, -1):   # ближний — поверх дальнего
		var who := order[i] as Player
		if not is_instance_valid(who):
			continue
		var x: float = mates[who]
		var goal := mate_at(spot, i)
		var look_at := goal if x != goal else (FLOWER_X if spot < 0 else float(X[spot]))
		var feet := o + Vector2(x, 5.0 - i) * z
		_shadow(c, feet, z)
		Cats.draw(c, Cats.MATE - i, feet, z, 1 if look_at > x else -1, x != goal, false, t, mood, who)


static func _shadow(c: Control, at: Vector2, z: float) -> void:
	c.draw_set_transform(at, 0.0, Vector2(z, z * 0.29))
	c.draw_circle(Vector2.ZERO, 10.0, Color("#16204099"))
	c.draw_set_transform(Vector2.ZERO)


static func _garden(c: Control, at: Vector2, z: float, bloom: float, mask: int, t: float) -> void:
	c.draw_set_transform(at.round(), 0.0, Vector2.ONE * z)
	c.draw_rect(Rect2(-10, -3, 21, 6), Color("#482444"))
	c.draw_rect(Rect2(-9, -4, 19, 5), Color("#BA6354"))
	c.draw_rect(Rect2(-7, -5, 15, 4), Color("#70384F"))
	c.draw_rect(Rect2(-8, -1, 17, 1), Color("#FFC679"))
	if bloom > 0.0:
		var hue := LightBud.tone_of(Game.star_song.gift)
		var h := roundf(minf(1, bloom * 1.8) * 15.0)
		var tip := Vector2(0, -4 - h)
		c.draw_rect(Rect2(0, tip.y, 2, h), Color("#7ECB59"))
		c.draw_rect(Rect2(-4, -5 - h * 0.4, 5, 3), Color("#DAF576"))
		c.draw_rect(Rect2(2, -3 - h * 0.5, 4, 2), Color("#9AEA69"))
		c.draw_circle(tip, 12, Color(hue, 0.2))
		for p in 5:
			var offset := Vector2.UP.rotated(p * TAU / 5.0) * h * 0.32
			c.draw_circle((tip + offset).round(), h * 0.24, hue)
		RollCallFx.star(c, tip, PAPER, h * 0.27)
		var f := clampf((bloom - 0.55) / 0.45, 0.0, 1.0)
		if f > 0.0:
			var seed_pos := tip + Vector2(12 * f, f * 18 - 17 * sin(PI * f))
			c.draw_circle(seed_pos, 5, Color(GOLD, 0.25))
			c.draw_rect(Rect2(seed_pos - Vector2(2, 2), Vector2(4, 5)), GOLD)
			RollCallFx.star(c, seed_pos, PAPER, 2.6 + sin(t * 3.2))
	else:
		RollCallFx.star(c, Vector2(0, -8 + sin(t * 2.5)), LightBud.tone_of(mask).lightened(0.42), 4.2)
	c.draw_set_transform(Vector2.ZERO)


func panel(c: Control, room: Rect2, back: Rect2, shut: Rect2, title: String, line: String, action: String, mask: int) -> void:
	var ink := Color("#18142F")
	var hue := LightBud.tone_of(mask).lightened(0.52)
	var low := room.size.y < 380
	var head := Rect2(back.position.x + 49, back.position.y, shut.position.x - back.position.x - 54, 28 if low else 44)
	var font_size: int = UI.FONT.body if low else UI.FONT.title
	Ink._label(c, head, title, font_size, hue)
	Ink.button(c, Rect2(back.position, Vector2(44, 44)), false)
	c.draw_rect(shut, ink)
	c.draw_rect(shut, Ink.BRASS, false, 2)
	for side in [-1, 1]:
		var d := Vector2(9 * side, 9)
		c.draw_line(shut.get_center() - d, shut.get_center() + d, PAPER, 3.0)
	var height := clampf((room.end.y - _floor(room)) * 0.78, 100, 160)
	var width := minf(854, room.size.x - 8)
	var box := Rect2(room.get_center().x - width / 2, room.end.y - height, width, height)
	c.draw_rect(box, Color(ink, 0.95))
	c.draw_rect(box, Color("#78536E"), false, 2.0)
	c.draw_rect(Rect2(box.position, Vector2(width, 2)), GOLD)
	var text_box := Rect2(box.position + Vector2(10, 3), Vector2(width - 20, height - 57))
	var font := ThemeDB.fallback_font
	var fs: int = UI.FONT.body
	var sz := font.get_multiline_string_size(line, HORIZONTAL_ALIGNMENT_CENTER, text_box.size.x, fs)
	if sz.y > text_box.size.y:
		fs = UI.FONT.small
		sz = font.get_multiline_string_size(line, HORIZONTAL_ALIGNMENT_CENTER, text_box.size.x, fs)
	var pos := text_box.position + Vector2(0, font.get_ascent(fs) + (text_box.size.y - sz.y) * 0.5)
	c.draw_multiline_string(font, pos.round(), line, HORIZONTAL_ALIGNMENT_CENTER, text_box.size.x, fs, -1, PAPER)
	for side in [-1, 1]:
		var at := arrow(room, side)
		c.draw_rect(at, Color("#332C50"))
		var p := at.get_center()
		c.draw_polyline(PackedVector2Array([p + Vector2(-5 * side, -9), p + Vector2(5 * side, 0),
				p + Vector2(-5 * side, 9)]), GOLD, 3.0)
	var pad := action_rect(room)
	c.draw_rect(pad, GOLD if action != "" else Ink.BRASS)
	var hint := action if UI.touch_on or action == "" else action + "  [E]"
	Ink._label(c, pad.grow(-3), hint if hint != "" else "…", UI.FONT.body, ink)
