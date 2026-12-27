class_name SignalLamp
extends MachineBase
## Цветная лампа (docs/logic.md, пакет 2): загорается цветом луча, который в неё бьёт
## (и тонкого луча огонька). Выход схемы: «горит / не горит» видно издалека. Светит
## слабо (SIGNAL_LAMP_LIGHT): ночную оборону не заменяет. Луч каждый считает сам —
## лампа у всех в сети горит одинаково, без пакетов.
##
## Лампой можно и позвать: две короткие вспышки, одна длинная (LightCall) — вечером снизу ответят
## (Knock.lamp_called).

## Цвет луча (маска Beams, 0 — не горит) на последнем перестроении.
var lit_color: int = 0
var _color_now: int = 0
var _beam_color: int = 0
var splash_dirty: bool = false
var _light: Dictionary = {}
var _lit_on_tick: bool = false
var _light_call: LightCall = LightCall.new()


func _init() -> void:
	kind = "SignalLamp"
	z_index = 3
	beam_passer = true
	beam_logic = true


func beam_reset_inputs() -> void:
	_beam_color = _color_now
	_color_now = 0
	_sync_light()


func set_splash_dirty(dirty: bool) -> void:
	if splash_dirty == dirty:
		return
	splash_dirty = dirty
	_sync_light()


func _sync_light() -> void:
	var color: int = 0 if splash_dirty else _beam_color
	if lit_color == color:
		return
	lit_color = color
	_relight()
	queue_redraw()


func beam_pass(_in_dir: int, color: int) -> Array:
	_color_now |= color & 7
	return []


## Только настоящий такт: проверка кодового замка временно переключает рычаги.
func logic_step(_tick: int) -> void:
	var lit: bool = lit_color != 0
	if lit and not _lit_on_tick and is_instance_valid(Game.star_echo):
		Game.star_echo.worked(self)
	_lit_on_tick = lit
	if _light_call.hear(lit):
		Game.knock.lamp_called(global_position)


func _relight() -> void:
	if not _light.is_empty():
		World.remove_light_source(_light)
		_light = {}
	if lit_color != 0 and is_inside_tree():
		_light = World.add_light_source(global_position, Balance.SIGNAL_LAMP_RADIUS * float(World.TILE),
				Balance.SIGNAL_LAMP_LIGHT)


func _exit_tree() -> void:
	if not _light.is_empty():
		World.remove_light_source(_light)
		_light = {}


func interact(_p) -> void:
	pass


const SPLASH_HINT: String = "Плюх на лампе — смой его водой из ведра."   # i18n: таблица


func pickup_denied_for(hero) -> String:
	var denied: String = super.pickup_denied_for(hero)
	return SPLASH_HINT if denied == "" and splash_dirty else denied


func logic_hint() -> String:
	if splash_dirty:
		return tr(SPLASH_HINT)
	return tr("Цветная лампа: горит цветом луча") + (tr(" — горит") if lit_color != 0 else tr(" — луча нет"))


## Знак цвета (ColorMarks, docs/adr/0030-color-marks.md) — своим узлом над полосой луча, как у
## цветного стекла: луч входит в лампу и закрывал бы знак. Материал — родителя: ночью знак
## темнеет вместе с лампой.
var _mark: Node2D = null


func _ready() -> void:
	_mark = Node2D.new()
	_mark.z_as_relative = false
	_mark.z_index = 21
	_mark.use_parent_material = true
	_mark.draw.connect(_draw_mark)
	add_child(_mark)


## Знак какого цвета на лампе (маска Beams, 0 — нет): лампа горит и включена настройка «Знаки
## цвета». Красная и зелёная лампы для красно-зелёного дальтоника одинаковы — знаки нет. Значок
## в рюкзаке горит понарошку — без знака.
func mark_mask() -> int:
	if has_meta("icon") or not ColorMarks.enabled():
		return 0
	return lit_color & 7


func _draw_mark() -> void:
	var mask: int = mark_mask()
	if mask != 0:
		ColorMarks.draw(_mark, Rect2(-4.0, -6.0, 8.0, 8.0), mask, Beams.COLOR[mask].lightened(0.2))


## Цвет колбы — тот же, что у луча (Beams.COLOR): красный луч — красная лампа.
func lamp_color() -> Color:
	return Beams.COLOR[lit_color & 7] if (lit_color & 7) != 0 else Color.WHITE


func _draw() -> void:
	# Медный цоколь и стеклянная колба; горит — колба цвета луча и ореол.
	# В рюкзаке (MachineIcons) лампа нарисована горящей жёлтым и без ореола: выключенная
	# она была серым прямоугольником и на лампу не походила.
	var icon: bool = has_meta("icon")
	draw_rect(Rect2(-5.0, 4.0, 10.0, 4.0), C_FRAME)
	draw_rect(Rect2(-4.0, 4.0, 8.0, 2.0), Color("#C8743A"))
	if lit_color != 0 or icon:
		var c: Color = Beams.COLOR[Beams.Y] if icon else lamp_color()
		if not icon:
			draw_circle(Vector2(0.0, -3.0), 11.0, Color(c, 0.18))
			draw_circle(Vector2(0.0, -3.0), 7.0, Color(c, 0.25))
		draw_rect(Rect2(-4.0, -8.0, 8.0, 12.0), C_FRAME)
		draw_rect(Rect2(-3.0, -7.0, 6.0, 10.0), c)
		draw_rect(Rect2(-2.0, -6.0, 2.0, 3.0), c.lightened(0.6))
	else:
		draw_rect(Rect2(-4.0, -8.0, 8.0, 12.0), C_FRAME)
		draw_rect(Rect2(-3.0, -7.0, 6.0, 10.0), Color("#3A4658"))
		draw_rect(Rect2(-2.0, -6.0, 1.0, 3.0), Color("#5E6B78"))
	if _mark != null:
		_mark.queue_redraw()
