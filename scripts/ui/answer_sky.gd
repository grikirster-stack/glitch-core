extends RefCounted
## Та же семёрка, что в левом краю линзы. Расстояния считаем заново и для
## рисунка, и для тапа: между ними можно повернуть телефон.
const GOLD := Color("#F7CA78")
const PAPER := Color("#FFF3D9")
const INK := Color("#0C0D24")
const BRASS := Color("#A16A37")
const PALE := Color("#B5C9ED")
var pulse := 0.0
var sounding := -1
var _t := 0.0
var _paw: Texture2D
var _icons := {}
var _dust: Array[Vector3] = []


func _init() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7381
	for i in 210:
		_dust.append(Vector3(rng.randf(), rng.randf(), rng.randf()))


func tick(delta: float) -> void:
	_t += delta
	pulse = maxf(0.0, pulse - 2.5 * delta)


static func _room() -> Rect2:
	var room := UI.window_room()
	return Rect2(room.position / UI.ui_scale, room.size / UI.ui_scale)


static func _wide(room: Rect2) -> bool:
	return room.size.y < 430.0 and room.size.x > 1.4 * room.size.y


static func _lens(room: Rect2) -> Vector2:
	if _wide(room):
		return Vector2(room.position.x + room.size.y * 0.5, room.get_center().y).round()
	return (room.get_center() - Vector2(0, 35)).round()


static func _orbit(room: Rect2) -> float:
	var r := room.size.y * 0.351 if _wide(room) else minf(room.size.x * 0.365, (room.size.y - 168.0) * 0.38)
	return clampf(floorf(r), 66.0, 278.0)


func seat_at(seat: int) -> Vector2:
	var room := _room()
	return (_lens(room) + RollCall.seat_dir(seat) * _orbit(room)).round()


## Середина остаётся в стороне от всех семи кнопок даже у маленькой линзы.
func board_rect() -> Rect2:
	var room := _room()
	var r := _orbit(room)
	var extent := Vector2(clampf(r * 0.94, 64.0, 152.0), clampf(r * 1.06, 48.0, 202.0))
	return Rect2(_lens(room) - extent * 0.5, extent)


func touch_radius() -> float:
	return clampf(_orbit(_room()) * 0.37, 25.0, 54.0)


static func _label(c: Control, rect: Rect2, s: String, size: int, color: Color) -> void:
	var font: Font = ThemeDB.fallback_font
	var fs := size
	while fs > UI.FONT.small and font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > rect.size.x:
		fs -= 1
	var baseline := rect.position + Vector2(0, floorf((rect.size.y - font.get_height(fs)) * 0.5) + font.get_ascent(fs))
	c.draw_string(font, baseline, s, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, fs, color)


static func button(c: Control, at: Rect2, opening: bool) -> void:
	c.draw_rect(at, Color("#241F38"))
	c.draw_rect(at, GOLD, false, 2)
	var mark := at.position + Vector2(22, 22)
	if opening:
		for i in RollCall.SEATS:
			var p := mark + RollCall.seat_dir(i) * 12.0
			RollCallFx.star(c, p, RollCall.tone(i), 2)
		RollCallFx.star(c, mark, PAPER, 5)
	else:
		c.draw_polyline(PackedVector2Array([mark + Vector2(5, -10), mark + Vector2(-5, 0), mark + Vector2(5, 10)]), GOLD, 3.0)
	if at.size.x > 50.0:
		var words := c.tr("Ответить") if opening else c.tr("К карте")
		if opening and not UI.touch_on:
			words += " [R]"
		_label(c, Rect2(at.position + Vector2(40, 0), at.size - Vector2(44, 0)), words, UI.FONT.body, PAPER)


func draw(c: Control, room: Rect2, back: Rect2, shut: Rect2, song) -> void:
	var mid := _lens(room)
	var orbit := _orbit(room)
	var wide := _wide(room)
	var t := 0.0 if GlitchFx.calm else _t
	var active: int = song.selected
	var tone := GOLD if active < 0 else RollCall.tone(active)
	var heard := RollCall.heard()
	_night(c, mid, orbit, t)
	var hands := 0.0 if GlitchFx.calm else pulse
	for seat in RollCall.SEATS:
		var spot := (mid + RollCall.seat_dir(seat) * orbit).round()
		if song.completed & (1 << seat) or seat == song.expected:
			_thread(c, mid, spot, seat, seat == song.expected, t)
	_middle(c, mid, orbit, tone, song, t, hands)
	if song.can_board():
		var pad := board_rect()
		var height := clampf(orbit * 0.25, 23.0, 38.0)
		var badge := Rect2(pad.position.x, pad.end.y - height, pad.size.x, height)
		c.draw_rect(badge, INK)
		c.draw_rect(badge, GOLD, false, 2)
		var flight := c.tr("Лететь")
		if not UI.touch_on and badge.size.x >= 100:
			flight += " [↑]"
		_label(c, badge.grow(-2.0), flight, UI.FONT.body, PAPER)
	for seat in RollCall.SEATS:
		var at := (mid + RollCall.seat_dir(seat) * orbit).round()
		var hit: bool = seat == song.expected
		var awake: bool = (heard & (1 << seat)) != 0
		_voice(c, at, orbit, seat, awake, hit, active == seat, (song.completed & (1 << seat)) != 0, t, hands)
		if song.cursor == seat:
			var pad := clampf(0.175 * orbit, 21, 39) + 6
			c.draw_rect(Rect2(at - Vector2.ONE * pad, Vector2.ONE * 2 * pad), GOLD, false, 2)
	# В альбомной ориентации разговор идёт справа от линзы, иначе под нею.
	var box := Rect2(room.position.x + 14, mid.y + orbit * 1.28 + 20, room.size.x - 28, 94)
	if wide:
		box = Rect2(room.position.x + room.size.y + 10, room.get_center().y - 40, room.size.x - room.size.y - 24, 110)
	else:
		box.position.y = minf(box.position.y, room.end.y - box.size.y)
	var title := Rect2(box.position, Vector2(box.size.x, 34))
	_label(c, title, song.heading, UI.FONT.title, tone.lightened(0.32))
	var font := ThemeDB.fallback_font
	var body: int = UI.FONT.body
	var sz := font.get_multiline_string_size(song.line, HORIZONTAL_ALIGNMENT_CENTER, box.size.x, body)
	if sz.y > box.size.y - 36.0:
		body = UI.FONT.small
	c.draw_multiline_string(font, box.position + Vector2(0, 39 + font.get_ascent(body)),
			song.line, HORIZONTAL_ALIGNMENT_CENTER, box.size.x, body, -1, PAPER)
	button(c, back, false)
	c.draw_rect(shut, Color("#241F38"))
	c.draw_rect(shut, BRASS, false, 2.0)
	for sign_x in [-1, 1]:
		var d := Vector2(9 * sign_x, 9)
		c.draw_line(shut.get_center() - d, shut.get_center() + d, PAPER, 3.0)


func _night(c: Control, mid: Vector2, r: float, t: float) -> void:
	c.draw_rect(Rect2(Vector2.ZERO, c.size), INK)
	for k in 18:
		var f := float(k) / 17.0
		c.draw_circle(mid, r * (1.32 - 0.066 * k), Color("#121530").lerp(Color("#302957"), f))
	for dot in _dust:
		var spot := (Vector2(dot.x, dot.y) * c.size).round()
		var a := 0.28 + 0.18 * cos(t * 1.2 + 20 * dot.x) + 0.35 * dot.z
		if dot.z > 0.92:
			RollCallFx.star(c, spot, PAPER, 2, a)
		else:
			c.draw_rect(Rect2(spot, Vector2.ONE * (2 if dot.z > 0.55 else 1)), Color(PALE, a))
	var rim := floorf(r * 1.28)
	for d in [0, 6]:
		c.draw_arc(mid, rim + d, 0, TAU, 144, Color(BRASS, 0.85), 2.0 if d == 0 else 1.0)
	for i in 84:
		var unit := Vector2.UP.rotated(TAU * i / 84)
		c.draw_line(mid + unit * rim, mid + unit * (rim - (8 if i % 12 == 0 else 3)), GOLD, 1.0)
	c.draw_arc(mid, r, 0, TAU, 112, Color(PALE, 0.27), 1.0)


static func _thread(c: Control, mid: Vector2, to: Vector2, seat: int, waiting: bool, t: float) -> void:
	var tint := RollCall.tone(seat)
	c.draw_line(mid, to, Color(tint, 0.54), 2)
	if waiting:
		var at := mid.lerp(to, fposmod(t, 1.0) * 0.6 + 0.2)
		RollCallFx.star(c, at, PAPER, 5)


func _voice(c: Control, at: Vector2, r: float, seat: int, awake: bool, hit: bool, active: bool,
		done: bool, t: float, hands: float) -> void:
	var tone := RollCall.tone(seat)
	var bright := awake or hit
	var radius := clampf(floorf(0.175 * r), 21, 39)
	var glow := hands if sounding == seat else 0.0
	if bright:
		c.draw_circle(at, radius + 5.0 + glow * 7.0, Color(tone, 0.16 + 0.14 * glow))
	c.draw_circle(at, radius, INK)
	c.draw_circle(at, radius - 1, Color(tone, 0.22 if bright else 0.05))
	c.draw_arc(at, radius, 0, TAU, 48, tone if bright else Color("#4F5875"), 2.0)
	if hit or active:
		c.draw_arc(at, radius + 4.0, 0, TAU, 48, PAPER if hit else Color(GOLD, 0.7), 3.0 if hit else 1.5)
	if hit:
		var y := at.y - radius - 12 + floorf(2.0 * sin(t * 4.0))
		for k in 5:
			c.draw_rect(Rect2(at.x - 6 + k, y + k, 13 - 2 * k, 1), GOLD)
	var label := Tr.s(StarEchoSong.SYLLABLES[seat])
	if radius >= 30.0:
		RollCallFx.star(c, at - Vector2(0, radius * 0.42), tone if bright else PALE, 7 + 4 * glow)
	_label(c, Rect2(at.x - radius, at.y - 12 + (9 if radius >= 30.0 else 0), radius * 2, 24),
			label, UI.FONT.body, PAPER if bright else PALE.darkened(0.25))
	if not UI.touch_on and r >= 133:
		var pos := at + Vector2(-radius * 0.81, -radius * 0.78)
		c.draw_circle(pos, 11, INK)
		_label(c, Rect2(pos - Vector2(10, 10), Vector2(20, 20)), str(seat + 1), UI.FONT.small, PALE)
	if done:
		RollCallFx.star(c, at + Vector2(radius * 0.78, -radius * 0.75), GOLD, 8)


func _middle(c: Control, mid: Vector2, r: float, tone: Color, song, t: float, hands: float) -> void:
	var size := minf(146, floorf(r * 0.76))
	var bob := Vector2(0, roundf(3.0 * sin(t * 1.9)))
	var center := mid + bob
	var glow := tone.lightened(0.4)
	for h in 5:
		c.draw_circle(mid, size * (0.74 - 0.1 * h + 0.09 * hands), Color(glow, 0.05))
	if song.shape < 0 or song.waving:
		if _paw == null:
			_paw = StarEchoArt._bake(StarEchoArt.PAW_ROWS, StarEchoArt.FUR, false)
		var rot := sin(t * 5.0) * 0.32 if song.waving else 0.0
		c.draw_set_transform(center, rot)
		var extent := Vector2(size * 0.82, size)
		c.draw_texture_rect(_paw, Rect2(-extent * 0.5, extent), false)
		RollCallFx.star(c, Vector2(0, -size * 0.05), glow, size * 0.14)
		c.draw_set_transform(Vector2.ZERO)
	else:
		var key: int = song.selected
		if not _icons.has(key):
			_icons[key] = SkyBackdrop.shape_icon(song.shape, tone)
		var icon: Texture2D = _icons[key]
		var extent := icon.get_size() * maxf(1, floorf(size / 32.0))
		var wash := Color(0.62, 0.62, 0.78) if song.expected >= 0 else Color.WHITE
		c.draw_texture_rect(icon, Rect2((center - extent * 0.5).round(), extent), false, wash)
		if song.expected < 0:
			for i in 5:
				var pos := center + Vector2.UP.rotated(t * 0.2 + TAU * i / 5.0) * size * 0.55
				RollCallFx.star(c, pos, GOLD, 3 + hands * 4)
