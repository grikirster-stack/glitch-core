class_name StorageBoard
extends MachineBase
## Доска склада (docs/rocket.md). Все сундуки в радиусе Voyage.STORE_RADIUS клеток вокруг
## доски — склад. На доске — список груза для котолёта и полоски: сколько уже лежит в
## сундуках склада (считает Voyage, по сети — пакет ROCKET). E у доски — окно склада
## (StoragePanel): список крупно, «куда летим» и кнопка «Построить котолёт».
##
## Доска ничего не хранит сама: груз лежит в сундуках, она только считает. Снимается
## [X], как любая постройка.

const WOOD: Color = Color("#B07A4C")
const WOOD_D: Color = Color("#7E5232")
const WOOD_HI: Color = Color("#D49A64")
const PAPER: Color = Color("#F4EAD2")
const INK: Color = Color("#6A5646")
const TICK: Color = Color("#3FAE5A")
const NOSE: Color = Color("#E8483A")

## Доска порта котолётов (World._place_port): клетка его котолёта. (-1, -1) — обычная
## доска. По ней мир из сохранения узнаёт свой порт (World.ensure_port).
var port: Vector2i = Vector2i(-1, -1)
var _t: float = 0.0


func _init() -> void:
	kind = "Storage"
	z_index = 3


func pickup_denied_for(hero) -> String:
	return "Это доска порта: она общая, её не забрать" if port.x >= 0 else super(hero)   # i18n: таблица


## Доску порта тени и налёты не берут: без неё из мира не улететь.
func take_damage(amount: float) -> void:
	if port.x < 0:
		super(amount)


func save_state() -> Dictionary:
	var d: Dictionary = super()
	# Ключ есть только у доски порта: файлы обычных миров не растут.
	if port.x >= 0:
		d["port"] = port
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	var c = d.get("port", null)
	port = c if c is Vector2i else Vector2i(-1, -1)


func has_time_animation() -> bool:
	return true


func _process(delta: float) -> void:
	super(delta)
	_t += delta


func _draw() -> void:
	var v = Game.voyage
	var frac: float = 0.0
	var ready: bool = false
	var active: bool = false
	if v != null:
		active = v.board_cell == cell
		if active:
			frac = v.cargo_fraction()
			ready = v.cargo_ready
	# Ножка и доска.
	draw_rect(Rect2(-1.0, 1.0, 3.0, 7.0), WOOD_D)
	draw_rect(Rect2(-8.0, -9.0, 16.0, 11.0), WOOD_D)
	draw_rect(Rect2(-7.0, -8.0, 14.0, 9.0), WOOD)
	draw_rect(Rect2(-7.0, -8.0, 14.0, 1.0), WOOD_HI)
	# Лист со списком: три строки, галочки по мере сбора.
	draw_rect(Rect2(-6.0, -7.0, 12.0, 7.0), PAPER)
	var ticks: int = int(floor(frac * 3.0 + 0.001))
	for k in 3:
		var y: float = -6.0 + float(k) * 2.0
		draw_rect(Rect2(-2.0, y, 7.0, 1.0), INK)
		if k < ticks:
			draw_rect(Rect2(-5.0, y, 2.0, 1.0), TICK)
		else:
			draw_rect(Rect2(-5.0, y, 1.0, 1.0), INK.lightened(0.3))
	# Полоска сбора груза под листом.
	draw_rect(Rect2(-6.0, 0.0, 12.0, 1.0), Color(0.2, 0.15, 0.1))
	draw_rect(Rect2(-6.0, 0.0, 12.0 * clampf(frac, 0.0, 1.0), 1.0), TICK if ready else C_HAZARD)
	# Нос котолёта на уголке: груз готов — мигает.
	var nose: Color = NOSE
	if ready and fmod(_t, 0.8) < 0.4:
		nose = NOSE.lightened(0.4)
	draw_rect(Rect2(5.0, -12.0, 2.0, 1.0), nose)
	draw_rect(Rect2(4.0, -11.0, 4.0, 2.0), nose)
	if not active and v != null and v.board_cell.x >= 0:
		# Вторая доска — запасная: склад считает первая.
		draw_rect(Rect2(-6.0, -7.0, 12.0, 7.0), Color(0.3, 0.3, 0.35, 0.35))
