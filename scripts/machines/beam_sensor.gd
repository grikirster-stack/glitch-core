class_name BeamSensor
extends Lever
## Датчик (docs/logic.md, пакет 2): луч проходит сквозь него, когда выполнено условие.
## Три режима — ПКМ или E по кругу: ДЕНЬ, НОЧЬ, ВРАГ (враг ближе SENSOR_RANGE клеток).
## Считает хост раз в SENSOR_CHECK с; клиент видит «сработал» битом net_state, режим — dir.

const MODES: Array[String] = ["ДЕНЬ", "НОЧЬ", "ВРАГ"]   # i18n: таблица
const SENSOR_CHECK: float = 0.25
var _check_t: float = 0.0


func _init() -> void:
	super()
	kind = "Sensor"
	can_turn = true
	turn_steps = MODES.size()


func _process(delta: float) -> void:
	super(delta)
	if not Net.is_authority() or not is_inside_tree():
		return
	_check_t -= delta
	if _check_t > 0.0:
		return
	_check_t = SENSOR_CHECK
	set_on(triggered_now())


func triggered_now() -> bool:
	match dir:
		0:
			return not Game.is_night()
		1:
			return Game.is_night()
	return enemy_near()


## Враг ближе Balance.SENSOR_RANGE клеток: фантом, ниндзя, червь, рассерженный Большой Мур.
func enemy_near() -> bool:
	var reach: float = Balance.SENSOR_RANGE * float(World.TILE)
	for g in ["phantom", "ninja", "worm", "giant_cat"]:
		for n in get_tree().get_nodes_in_group(g):
			if not (n is Node2D) or (n as Node2D).global_position.distance_to(global_position) > reach:
				continue
			if g == "giant_cat" and n.has_method("angry") and not bool(n.call("angry")):
				continue
			return true
	return false


## E — следующий режим (как ПКМ).
func interact(_p) -> void:
	turn()
	Sfx.play_at("power", global_position, -12.0, 1.2)


func _on_turned() -> void:
	_check_t = 0.0
	super()


func logic_hint() -> String:
	var what: String = [tr("луч идёт днём"), tr("луч идёт ночью"), tr("луч идёт при враге")][dir % MODES.size()]
	return tr("Датчик «%s»: %s · [E] — режим") % [tr(MODES[dir % MODES.size()]), what]


func _draw() -> void:
	# Столбик с круглым «глазком»: солнце, луна или глаз; лампа — сработал.
	draw_rect(Rect2(-6.0, 4.0, 12.0, 4.0), C_FRAME)
	draw_rect(Rect2(-1.0, -2.0, 2.0, 6.0), C_METAL_D)
	draw_rect(Rect2(-6.0, -12.0, 12.0, 11.0), C_FRAME)
	draw_rect(Rect2(-5.0, -11.0, 10.0, 9.0), Color("#1B2330"))
	match dir % MODES.size():
		0:
			var sun: Color = Color("#FFD23F")
			draw_rect(Rect2(-2.0, -9.0, 4.0, 5.0), sun)
			draw_rect(Rect2(-3.0, -8.0, 6.0, 3.0), sun)
			for v in [Vector2(-4.0, -7.0), Vector2(3.0, -7.0), Vector2(0.0, -11.0), Vector2(0.0, -4.0)]:
				draw_rect(Rect2(v, Vector2(1.0, 1.0)), sun.lightened(0.3))
		1:
			var moon: Color = Color("#BFD3FF")
			draw_rect(Rect2(-2.0, -10.0, 4.0, 7.0), moon)
			draw_rect(Rect2(0.0, -9.0, 2.0, 5.0), Color("#1B2330"))
		_:
			draw_rect(Rect2(-4.0, -8.0, 8.0, 3.0), Color("#F2F6FB"))
			draw_rect(Rect2(-1.0, -9.0, 2.0, 5.0), Color("#E0503C"))
	_draw_lamp(Vector2(4.0, 1.0), C_BIO if on else C_SCREEN)
