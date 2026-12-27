class_name FlightFx
extends Control
## Отсчёт и полёт котолёта поверх игры (docs/rocket.md).
##   * отсчёт — крупные цифры «10… 9…» и «Поехали!» на нуле;
##   * полёт (Voyage.FLIGHT_TIME с) — экран темнеет в космос: звёзды летят вниз,
##     сбоку — газовый гигант, в центре — котолёт с огнём из сопла; подпись «Летим
##     в …». Пока экран в звёздах, хост меняет мир (Voyage.SWAP_AT); в конце экран
##     светлеет — котолёт уже на новой площадке.
## Рисует по Game.voyage (у клиента — кадр ROCKET). Ввод не забирает.

const Art = preload("res://scripts/core/rocket_art.gd")
const FADE: float = 0.8
const C_SPACE: Color = Color("#0B0E24")
const C_STAR: Color = Color("#FFF2C8")

var _stars: Array = []
var _go_t: float = 0.0
var _was_cd: bool = false
## Сколько уже летим, с: по этим часам бегут звёзды и огонь из сопла. Часы самого полёта у гостя стоят, пока хозяин
## строит новый край (Voyage._awaits_world), — и звёзды замерли бы вместе с ними.
var _sky_t: float = 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = 99
	for i in 90:
		_stars.append(Vector3(r.randf(), r.randf(), r.randf_range(0.4, 1.0)))


## Идёт ли сейчас полёт (экран в звёздах). На облёте сервера одного края звёзды видит
## только экипаж: кто остался на земле, смотрит, как котолёт уходит в небо и садится.
func in_flight() -> bool:
	var v = Game.voyage
	return v != null and bool(v.sees_flight())


func _process(delta: float) -> void:
	var v = Game.voyage
	var cd: bool = v != null and float(v.countdown) >= 0.0
	if _was_cd and not cd and in_flight():
		_go_t = 1.2
	_was_cd = cd
	_go_t = maxf(0.0, _go_t - delta)
	_sky_t = _sky_t + delta if in_flight() else 0.0
	visible = cd or in_flight() or _go_t > 0.0
	if visible:
		queue_redraw()


func _draw() -> void:
	var v = Game.voyage
	if v == null:
		return
	var font: Font = ThemeDB.fallback_font
	var sz: Vector2 = size
	if in_flight():
		_draw_flight(float(v.flight), sz, font, v)
	if float(v.countdown) >= 0.0:
		var s: int = int(ceil(float(v.countdown)))
		# В широком кадре над пилотом заняты и окна, и световая полоса.
		# Под полом остаётся место до подсказки E даже на ближнем зуме.
		var below := sz.x >= sz.y and is_instance_valid(v.rocket) and bool(v.rocket.inside)
		var base := sz.y * (0.76 if below else 0.28)
		var big: int = UI.FONT["title"] * (2 if below else 3)
		var pulse: float = 1.0 - fmod(float(v.countdown), 1.0)
		var col: Color = Color(1.0, 0.85, 0.35, 0.6 + 0.4 * pulse)
		draw_string_outline(font, Vector2(0, base), str(s), HORIZONTAL_ALIGNMENT_CENTER, sz.x, big, 8,
				Color(0.15, 0.08, 0.05, 0.9))
		draw_string(font, Vector2(0, base), str(s), HORIZONTAL_ALIGNMENT_CENTER, sz.x, big, col)
		draw_string(font, Vector2(0, base + (30.0 if below else 40.0)), tr("Облёт планеты!") if bool(v.planet_locked())
				else tr("Летим в «%s»!") % tr(v.dest_name(v.target_biome())),
				HORIZONTAL_ALIGNMENT_CENTER, sz.x, UI.FONT["body"], Color(1, 1, 1, 0.9))
	elif _go_t > 0.0:
		draw_string_outline(font, Vector2(0, sz.y * 0.28), tr("Поехали!"), HORIZONTAL_ALIGNMENT_CENTER, sz.x,
				UI.FONT["title"] * 2, 8, Color(0.15, 0.08, 0.05, 0.9))
		draw_string(font, Vector2(0, sz.y * 0.28), tr("Поехали!"), HORIZONTAL_ALIGNMENT_CENTER, sz.x,
				UI.FONT["title"] * 2, Color(1.0, 0.9, 0.4))


func _draw_flight(t: float, sz: Vector2, font: Font, v) -> void:
	var a: float = clampf(t / FADE, 0.0, 1.0)
	var end_fade: float = clampf((Voyage.FLIGHT_TIME - t) / FADE, 0.0, 1.0)
	if not bool(v._await_snapshot):
		a = minf(a, end_fade)
	var space: Color = C_SPACE
	space.a = a
	draw_rect(Rect2(Vector2.ZERO, sz), space)
	if a <= 0.02:
		return
	var sky: float = maxf(t, _sky_t)
	# Звёзды летят вниз — котолёт мчится вверх.
	for st in _stars:
		var s3: Vector3 = st
		var y: float = fmod(s3.y * sz.y + sky * 420.0 * s3.z, sz.y)
		var c: Color = C_STAR
		c.a = a * s3.z
		draw_rect(Rect2(s3.x * sz.x, y, 2.0, 2.0 + 10.0 * s3.z), c)
	# Газовый гигант сбоку.
	var pc: Vector2 = Vector2(sz.x * 0.82, sz.y * 0.3 + sky * 18.0)
	var pr: float = minf(sz.x, sz.y) * 0.16
	draw_circle(pc, pr, Color(0.85, 0.55, 0.9, a))
	for k in 3:
		draw_rect(Rect2(pc.x - pr * 0.9, pc.y - pr * 0.5 + float(k) * pr * 0.35, pr * 1.8, pr * 0.12),
				Color(0.95, 0.75, 0.95, a * 0.8))
	# Целый масштаб оставляет место для огня и строки с названием края.
	var sc := maxf(1.0, floorf(minf(sz.x, sz.y) / 160.0))
	var feet := Vector2(roundf(sz.x * 0.5), roundf(sz.y * 0.54 + sin(sky * 6.0) * 3.0))
	Art.fly(self, feet, sc, sky, a)
	draw_string(font, Vector2(0, sz.y * 0.85), String(v.flight_line(t)), HORIZONTAL_ALIGNMENT_CENTER, sz.x,
			UI.FONT["title"], Color(1, 1, 1, a))
