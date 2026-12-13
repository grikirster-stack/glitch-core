class_name PressurePlate
extends Lever
## Нажимная плитка (docs/logic.md, пакет 2): луч проходит сквозь неё, пока на плитке
## стоит котик, житель, враг или заводной котик (docs/clockwork.md, этап 4) — или лежит
## мячик (docs/adr/0022-toy-ball.md, § 8). Автодверь «подошёл — открылось», ловушка, звонок,
## «закати мячик — откроется».
## Кто стоит — считает хост (раз в PLATE_CHECK с); клиент видит «нажата» битом net_state.

const PLATE_CHECK: float = 0.1
var _check_t: float = 0.0


func _init() -> void:
	super()
	kind = "Plate"
	z_index = 1   # под котиком: он на ней стоит


func _process(delta: float) -> void:
	super(delta)
	if not Net.is_authority() or not is_inside_tree():
		return
	_check_t -= delta
	if _check_t > 0.0:
		return
	_check_t = PLATE_CHECK
	set_on(pressed_now())


## Кто-то в клетке плитки: герой (живой), житель Мурграда, враг, заводной котик или мячик.
func pressed_now() -> bool:
	var r: Rect2 = Rect2(World.cell_to_world(cell) - Vector2(8.0, 8.0), Vector2(16.0, 16.0))
	for p in Game.players:
		if is_instance_valid(p) and not p.dead and not bool(p.get("server_ghost")):
			if Rect2(p.global_position - Player.SIZE * 0.5, Player.SIZE).intersects(r.grow(-2.0)):
				return true
	for g in ["village_cat", "phantom", "cat_mob", ToyBall.GROUP]:
		for n in get_tree().get_nodes_in_group(g):
			if n is Node2D and r.grow(4.0).has_point((n as Node2D).global_position):
				return true
	# Заводной котик: только у пульта, который стоит в мире (не значок и не призрак схемы).
	for m in get_tree().get_nodes_in_group(ClockworkConsole.GROUP):
		var console: ClockworkConsole = m as ClockworkConsole
		if console != null and World.machines.get(console.cell) == console and console.cat_cell() == cell:
			return true
	return false


## E плитку не переключает — на неё встают. Удержание E пустой рукой — разобрать.
func interact(_p) -> void:
	pass


func logic_hint() -> String:
	return "Нажимная плитка нажата: луч идёт" if on else "Нажимная плитка: встань — луч пройдёт"


## Иконка в рюкзаке: плитка потолще и стрелка «наступи». В мире плитка — полоска в три
## пикселя у пола, и её снимок в ячейке хотбара почти не было видно.
func _draw_icon() -> void:
	draw_rect(Rect2(-8.0, 7.0, 16.0, 1.0), C_FRAME)
	draw_rect(Rect2(-7.0, 2.0, 14.0, 5.0), Color("#C8743A"))
	draw_rect(Rect2(-7.0, 2.0, 14.0, 1.0), Color("#E39A5E"))
	draw_rect(Rect2(-7.0, 6.0, 14.0, 1.0), Color("#9A5226"))
	draw_rect(Rect2(-1.0, -8.0, 2.0, 5.0), C_METAL)
	draw_rect(Rect2(-3.0, -4.0, 6.0, 1.0), C_METAL)
	draw_rect(Rect2(-2.0, -3.0, 4.0, 1.0), C_METAL)
	draw_rect(Rect2(-1.0, -2.0, 2.0, 1.0), C_METAL)


func _draw() -> void:
	if has_meta("icon"):
		_draw_icon()
		return
	# Плоская каменная плитка на полу клетки с медной рамкой; нажата — вдавлена и горит.
	var y: float = 5.0 if not on else 6.5
	draw_rect(Rect2(-8.0, 7.0, 16.0, 1.0), C_FRAME)
	draw_rect(Rect2(-7.0, y, 14.0, 8.0 - y), Color("#C8743A"))
	draw_rect(Rect2(-6.0, y, 12.0, 1.0), Color("#E39A5E"))
	_draw_lamp(Vector2(0.0, y - 1.0), C_BIO if on else C_SCREEN)
