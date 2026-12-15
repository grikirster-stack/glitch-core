class_name Lever
extends MachineBase
## Рычаг (docs/logic.md) — выключатель на «проводе» из луча. Включён (E) — луч идёт
## сквозь него дальше в ту же сторону, с любой грани; выключен — гаснет в корпусе.
## Ручка вверх и зелёная лампа — включён; ручка вниз и тёмная лампа — выключен.
## Кнопка (BeamButton) — тот же рычаг, что сам выключается через BUTTON_SECONDS.

## Включён: луч проходит насквозь.
var on: bool = false
## Луч прошёл на последнем перестроении (лампа выхода).
var _passed: bool = false
var _passed_now: bool = false


func _init() -> void:
	kind = "Lever"
	z_index = 3
	beam_passer = true
	beam_logic = true


func beam_reset_inputs() -> void:
	if _passed != _passed_now:
		_passed = _passed_now
		queue_redraw()
	_passed_now = false


func beam_pass(in_dir: int, color: int) -> Array:
	var c: int = color & 7
	if not on or c == 0:
		return []
	_passed_now = true
	return [[in_dir & 7, c]]


func interact(_p) -> void:
	set_on(not on)
	Sfx.play_at("power", global_position, -10.0, 1.1 if on else 0.8)


func set_on(v: bool) -> void:
	if v == on:
		return
	on = v
	if World.beams != null:
		World.beams.mark_dirty()
	queue_redraw()


func logic_hint() -> String:
	return tr("[E] — рычаг: %s") % (tr("выключить (сейчас луч проходит)") if on else tr("включить (сейчас луч не проходит)"))


## Луч прошёл насквозь на последнем перестроении.
func passed() -> bool:
	return _passed


func _draw() -> void:
	# Каменное основание, медная ручка: вверх — включён, вниз — выключен.
	draw_rect(Rect2(-7.0, 2.0, 14.0, 6.0), C_FRAME)
	draw_rect(Rect2(-6.0, 3.0, 12.0, 4.0), C_METAL_D)
	draw_rect(Rect2(-6.0, 3.0, 12.0, 1.0), C_METAL)
	var copper: Color = Color("#C8743A")
	if on:
		draw_rect(Rect2(-1.0, -7.0, 2.0, 10.0), copper)
		draw_rect(Rect2(-2.0, -9.0, 4.0, 3.0), copper.lightened(0.25))
	else:
		draw_rect(Rect2(-1.0, 1.0, 2.0, 2.0), copper)
		draw_rect(Rect2(1.0, 3.0, 6.0, 2.0), copper)
		draw_rect(Rect2(5.0, 2.0, 3.0, 3.0), copper.lightened(0.25))
	_draw_lamp(Vector2(-5.0, -2.0), (C_BIO if _passed else C_BIO.darkened(0.3)) if on else C_SCREEN)


func save_state() -> Dictionary:
	var d: Dictionary = super()
	d["on"] = on
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	on = bool(d.get("on", on))
	if World.beams != null:
		World.beams.mark_dirty()
	queue_redraw()


func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	b.append(1 if on else 0)
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + 1:
		return -1
	set_on((int(b[o]) & 1) != 0)
	return o + 1
