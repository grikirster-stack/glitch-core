class_name YardBell
extends Node2D
## Колокольчик двора у Большого дерева (ADR-012, этап Д3б, docs/home-yard.md): на столбике в
## арке под стволом, у самой лианы — до него дотягиваются с первой секунды. E — «динь-дон»:
## колокольчик качается, а Пушок-сосед на крыльце просыпается и зовёт к себе (YardNeighbour).
##
## Это узел, а не тайл: проходу под стволом не мешает, лучом и копкой не задевается. Звон
## слышат все рядом (хост рассылает звук героя, Player._sfx_here); качается колокольчик у
## того, кто звонил, и у хоста.

## Дотягиваются до колокольчика ближе стольких px (от середины колокольчика).
const REACH: float = 28.0
## Сколько секунд колокольчик качается после звона и на сколько радиан.
const SWING_TIME: float = 1.4
const SWING_ANGLE: float = 0.45
## Высота столбика, px от настила; колокольчик висит на перекладине сбоку.
const POST_H: float = 17.0

const POST: Color = Color("#7B4D33")
const POST_HI: Color = Color("#9A6A48")
const BRASS: Color = Color("#E8B84A")
const BRASS_HI: Color = Color("#FFE08A")
const BRASS_D: Color = Color("#B0822E")
const OUT: Color = Color("#2A1E24")

## Сколько раз звонили (у этого игрока; сценарии).
var rings: int = 0
var _swing_t: float = 0.0
var _t: float = 0.0


static func create(at: Vector2) -> YardBell:
	var b: YardBell = YardBell.new()
	b.position = at
	return b


func _ready() -> void:
	add_to_group("yard_bell")
	z_index = 3


## Середина колокольчика, px мира: сюда смотрит рамка цели E.
func bell_center() -> Vector2:
	return global_position + Vector2(5.0, -POST_H + 7.0)


## Колокольчик рядом с точкой p (или null).
static func near(p: Vector2, reach: float = REACH) -> YardBell:
	var b = World.yard_bell
	if b == null or not is_instance_valid(b) or not (b as YardBell).visible:
		return null
	return b if (b as YardBell).bell_center().distance_to(p) <= reach else null


## Звон у этого игрока: колокольчик качается, Пушок просыпается и зовёт к себе. true — Пушок
## ответил: облачка над ним сейчас не было (звонят подряд — он не повторяет одно и то же).
func ring() -> bool:
	rings += 1
	_swing_t = SWING_TIME
	var n = World.yard_neighbour
	if n == null or not is_instance_valid(n) or not (n as YardNeighbour).visible or (n as YardNeighbour).say_t > 0.0:
		return false
	(n as YardNeighbour).say(YardNeighbour.BELL_WAKE)
	return true


func _process(delta: float) -> void:
	if World.yard_bell != self:
		queue_free()
		return
	# Столбик — у дерева: в файле, записанном до двора, его нет.
	visible = World.yard_stands()
	_t += delta
	if _swing_t > 0.0:
		_swing_t = maxf(0.0, _swing_t - delta)
		queue_redraw()
	elif int(_t * 2.0) != int((_t - delta) * 2.0):
		queue_redraw()


## Купол колокольчика по рядам сверху вниз: [отступ слева, ширина] — узкая макушка, юбочка
## шире, край — самый широкий. Точка подвеса — середина макушки.
const DOME: Array = [[-1, 3], [-2, 5], [-3, 7], [-3, 7], [-4, 9]]


func _draw() -> void:
	# Столбик с перекладиной; колокольчик висит на её конце и качается после звона.
	draw_rect(Rect2(-2.0, -POST_H, 4.0, POST_H), OUT)
	draw_rect(Rect2(-1.0, -POST_H + 1.0, 2.0, POST_H - 1.0), POST)
	draw_rect(Rect2(-1.0, -POST_H + 1.0, 1.0, POST_H - 1.0), POST_HI)
	draw_rect(Rect2(-2.0, -POST_H - 2.0, 10.0, 3.0), OUT)
	draw_rect(Rect2(-1.0, -POST_H - 1.0, 8.0, 1.0), POST_HI)
	var k: float = _swing_t / SWING_TIME
	var angle: float = sin((SWING_TIME - _swing_t) * 14.0) * SWING_ANGLE * k
	draw_set_transform(Vector2(5.0, -POST_H + 1.0), angle, Vector2.ONE)
	# Шнурок, купол с обводкой и бликом, тёмный край юбочки и язычок снизу.
	draw_rect(Rect2(0.0, 0.0, 1.0, 2.0), OUT)
	for r in DOME.size():
		var row: Array = DOME[r]
		var x0: float = float(row[0])
		var w: float = float(row[1])
		draw_rect(Rect2(x0 - 1.0, 2.0 + float(r), w + 2.0, 1.0), OUT)
	draw_rect(Rect2(-5.0, 2.0 + float(DOME.size()), 11.0, 1.0), OUT)
	for r in DOME.size():
		var row: Array = DOME[r]
		var color: Color = BRASS_D if r == DOME.size() - 1 else BRASS
		draw_rect(Rect2(float(row[0]), 2.0 + float(r), float(row[1]), 1.0), color)
	draw_rect(Rect2(-1.0, 3.0, 1.0, 2.0), BRASS_HI)
	draw_rect(Rect2(-2.0, 5.0, 1.0, 1.0), BRASS_HI)
	draw_rect(Rect2(0.0, 2.0 + float(DOME.size()) + 1.0, 1.0, 2.0), OUT)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
