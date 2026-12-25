class_name FireworkLauncher
extends MachineBase
## Салютница (docs/logic.md, пакет 2): луч зажёгся — в небо летит салют. Для праздника
## на базе, рекорда на курорте, сигнала «дверь открыта». Не тратит фейерверки (только
## картинка и звук); не чаще LAUNCHER_COOLDOWN с. Луч каждый считает сам — по сети
## салют виден у всех без пакетов.

var lit: bool = false
var _lit_now: bool = false
var _was_lit: bool = false
var _cd: float = 0.0
## Сколько раз выстрелила (проверки).
var shots: int = 0


func _init() -> void:
	kind = "Launcher"
	z_index = 3
	beam_passer = true
	beam_logic = true


func beam_reset_inputs() -> void:
	lit = _lit_now
	_lit_now = false


func beam_pass(_in_dir: int, color: int) -> Array:
	if (color & 7) != 0:
		_lit_now = true
	return []


func _process(delta: float) -> void:
	super(delta)
	_cd = maxf(0.0, _cd - delta)
	if lit and not _was_lit and _cd <= 0.0:
		fire()
	_was_lit = lit


func fire() -> void:
	shots += 1
	_cd = Balance.LAUNCHER_COOLDOWN
	var at: Vector2 = global_position + Vector2(0.0, -float(Balance.LAUNCHER_HEIGHT * World.TILE))
	if UI.fireworks != null and is_instance_valid(UI.fireworks):
		UI.fireworks.burst(at, randi() & 0xFF)
		UI.fireworks.trail(global_position + Vector2(0.0, -6.0), Vector2(0.0, -300.0))
	Sfx.play_at("firework_whoosh", global_position, -6.0, randf_range(0.9, 1.1))
	queue_redraw()


func interact(_p) -> void:
	pass


func logic_hint() -> String:
	return tr("Салютница: луч зажёгся — салют в небо")


## Луч горел и до сохранения: после загрузки это не вспышка (MachineBase.light_memory).
func light_memory() -> Dictionary:
	return {"lit": true} if lit else {}


func recall_light(d: Dictionary) -> void:
	lit = bool(d.get("lit", false))
	_lit_now = lit
	_was_lit = lit


func _draw() -> void:
	# Ящик с тремя трубками; заряжена — фитили горят.
	draw_rect(Rect2(-7.0, 1.0, 14.0, 7.0), C_FRAME)
	draw_rect(Rect2(-6.0, 2.0, 12.0, 5.0), Color("#C0392B"))
	draw_rect(Rect2(-6.0, 2.0, 12.0, 1.0), Color("#E86A5C"))
	for i in 3:
		var x: float = -5.0 + float(i) * 4.0
		draw_rect(Rect2(x, -7.0, 2.0, 8.0), C_FRAME)
		draw_rect(Rect2(x, -6.0, 2.0, 6.0), [Color("#FFD23F"), Color("#7FE6D2"), Color("#F08AB0")][i])
	if _cd <= 0.0:
		draw_rect(Rect2(-1.0, -9.0, 2.0, 2.0), Color("#FFB24A"))
