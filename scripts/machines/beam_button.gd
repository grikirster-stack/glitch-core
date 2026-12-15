class_name BeamButton
extends Lever
## Кнопка (docs/logic.md): E — луч проходит BUTTON_SECONDS (импульс), потом сама
## отпускается. Для звонка в дверь, кодовых замков и «нажми — откроется на миг».
## Время считает хост; клиент видит «нажата» битом net_state.

## Сколько ещё держится нажатие, с (хост).
var hold_left: float = 0.0


func _init() -> void:
	super()
	kind = "Button"


func _process(delta: float) -> void:
	super(delta)
	if not Net.is_authority() or not on:
		return
	hold_left -= delta
	if hold_left <= 0.0:
		hold_left = 0.0
		set_on(false)


func interact(_p) -> void:
	press()
	Sfx.play_at("power", global_position, -10.0, 1.4)


## Нажать: луч проходит BUTTON_SECONDS, повторное нажатие продлевает.
func press() -> void:
	hold_left = Balance.BUTTON_SECONDS
	set_on(true)


func logic_hint() -> String:
	return tr("[E] — нажать кнопку: луч пройдёт %d с") % int(Balance.BUTTON_SECONDS)


func _draw() -> void:
	# Плитка с круглой красной кнопкой; нажата — вдавлена и горит.
	draw_rect(Rect2(-7.0, 1.0, 14.0, 7.0), C_FRAME)
	draw_rect(Rect2(-6.0, 2.0, 12.0, 5.0), C_METAL_D)
	draw_rect(Rect2(-6.0, 2.0, 12.0, 1.0), C_METAL)
	var cap: Color = C_LAMP_OFF
	if on:
		draw_rect(Rect2(-3.0, -1.0, 6.0, 3.0), C_FRAME)
		draw_rect(Rect2(-2.0, -1.0, 4.0, 2.0), cap.lightened(0.35))
	else:
		draw_rect(Rect2(-4.0, -5.0, 8.0, 7.0), C_FRAME)
		draw_rect(Rect2(-3.0, -4.0, 6.0, 5.0), cap)
		draw_rect(Rect2(-2.0, -4.0, 2.0, 1.0), cap.lightened(0.4))
	_draw_lamp(Vector2(5.0, -4.0), C_BIO if on else C_SCREEN)


func save_state() -> Dictionary:
	var d: Dictionary = super()
	d["hold_left"] = hold_left
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	hold_left = maxf(0.0, float(d.get("hold_left", 0.0)))
	if hold_left <= 0.0:
		set_on(false)
