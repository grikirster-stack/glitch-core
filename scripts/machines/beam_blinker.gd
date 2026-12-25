class_name BeamBlinker
extends MachineBase
## Мигалка (docs/logic.md, пакет 3): луч идёт сквозь неё насквозь, как через рычаг,
## но рычаг этот щёлкает сам — столько-то тактов пропускает, столько же гасит
## (Balance.BLINK_TICKS: 0,2 / 0,5 / 1 / 2 с; ПКМ или E — по кругу). «Огонёк → мигалка →
## лампа» мигает, «→ пианино» — стучит метроном, с задержками — играет мелодию по кругу.
##
## Фаза — от номера такта логики (Beams.logic_tick = часы забега · LOGIC_HZ): у хоста и
## клиентов одинаковая без пакетов. Настройка — dir (0..3), идёт в байте флагов базы.

var on: bool = true
var _passed: bool = false
var _passed_now: bool = false


func _init() -> void:
	kind = "Blinker"
	z_index = 3
	beam_passer = true
	beam_logic = true
	can_turn = true
	turn_steps = Balance.BLINK_TICKS.size()


## Полпериода в тактах и секундах.
func half_ticks() -> int:
	return Balance.BLINK_TICKS[posmod(dir, Balance.BLINK_TICKS.size())]


func seconds_text() -> String:
	return Tr.decimal(tr("%.1f с") % (float(half_ticks()) / float(Balance.LOGIC_HZ)))


func logic_step(tick: int) -> void:
	var v: bool = posmod(floori(float(tick) / float(half_ticks())), 2) == 0
	if v == on:
		return
	on = v
	if World.beams != null:
		World.beams.mark_dirty()
	queue_redraw()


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


func interact(p) -> void:
	turn()
	sound_here("power", -12.0, 1.3)
	var half: String = Tr.pack("%.1f с", [float(half_ticks()) / float(Balance.LOGIC_HZ)])
	answer(p, Tr.pack("Мигалка: %s горит, %s нет", [half, half]), Color(1.0, 0.85, 0.5))


func _on_turned() -> void:
	super()
	queue_redraw()


## Мигалка погашена: новая горит до первого такта, и схема за ней увидела бы лишнюю вспышку.
func light_memory() -> Dictionary:
	return {} if on else {"off": true}


func recall_light(d: Dictionary) -> void:
	on = not bool(d.get("off", false))


func logic_hint() -> String:
	return tr("Мигалка: такт %s · [E] или ПКМ — другой") % seconds_text()


func _draw() -> void:
	# Корпус с круглым стеклом-маячком: горит — жёлтое, нет — тёмное; точки — скорость.
	_draw_body(BODY, true, true)
	draw_rect(Rect2(-4.0, -6.0, 8.0, 8.0), C_FRAME)
	var glass: Color = Color("#FFB24A") if on else C_SCREEN
	draw_rect(Rect2(-3.0, -5.0, 6.0, 6.0), glass)
	if on:
		draw_rect(Rect2(-2.0, -4.0, 2.0, 2.0), Color("#FFE6A8"))
	var k: int = posmod(dir, Balance.BLINK_TICKS.size())
	for i in Balance.BLINK_TICKS.size() - k:
		draw_rect(Rect2(-5.0 + float(i) * 3.0, 4.0, 2.0, 1.0), C_FRAME)
	_draw_lamp(Vector2(5.0, -5.0), C_BIO if _passed else C_SCREEN)
