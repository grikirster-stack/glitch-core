class_name SnowFx
extends Control
## Снегопад снежного мира (биом «Снег», docs/rocket.md): крупные пиксельные снежинки
## летят наискосок поверх мира и под HUD. Видно, пока герой у поверхности (под землёй
## снега нет) и не в гостях. Ввод не забирает, ничего не считает для мира.

const FLAKES: int = 120

var _flakes: Array = []
var _t: float = 0.0
var _fade: float = 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = 4242
	for i in FLAKES:
		# x, y (доли экрана), скорость, размер, фаза покачивания
		_flakes.append([r.randf(), r.randf(), r.randf_range(0.05, 0.16), 1 + int(r.randf() * 2.4), r.randf() * TAU])


func _wanted() -> bool:
	if World.biome != "snow":
		return false
	var p = UI.player
	if p == null or not is_instance_valid(p) or p.get("house") != null:
		return false
	var c: Vector2i = World.world_to_cell(p.global_position)
	if c.x < 0 or c.x >= World.surface.size():
		return false
	return c.y < World.surface[c.x] + 8


func _process(delta: float) -> void:
	_t += delta
	_fade = move_toward(_fade, 1.0 if _wanted() else 0.0, delta * 1.5)
	visible = _fade > 0.0
	if not visible:
		return
	for f in _flakes:
		f[1] = fmod(float(f[1]) + float(f[2]) * delta, 1.0)
		f[0] = fposmod(float(f[0]) - 0.02 * delta + sin(_t * 1.3 + float(f[4])) * 0.01 * delta, 1.0)
	queue_redraw()


func _draw() -> void:
	var sz: Vector2 = size
	for f in _flakes:
		var s: float = float(f[3]) * 2.0
		var c: Color = Color(1.0, 1.0, 1.0, (0.55 + 0.15 * float(f[3])) * _fade)
		var p: Vector2 = Vector2(float(f[0]) * sz.x, float(f[1]) * sz.y).round()
		draw_rect(Rect2(p, Vector2(s, s)), c)
		if f[3] >= 3:
			draw_rect(Rect2(p + Vector2(-2.0, s * 0.5 - 1.0), Vector2(s + 4.0, 2.0)), Color(c, c.a * 0.5))
