class_name CatBed
extends MachineBase
## Лежанка (усталость и сон): круглая плетёная корзинка с подушкой. E рядом — котик
## ложится и спит быстро (Balance.SLEEP_BED_RATE), заодно лечится; прыжок — проснуться.
## Ставится на землю, снимается [X], как любая постройка. Свет и луч не трогает.

## E у лежанки и «лечь» на неё — ближе этого, px от центра клетки.
const REACH: float = 26.0
const RIM: Color = Color("#C08A58")
const RIM_D: Color = Color("#8E5E36")
const RIM_HI: Color = Color("#E0B07A")
const CUSHION: Color = Color("#F08AB0")
const CUSHION_HI: Color = Color("#FFC2D8")
const CUSHION_D: Color = Color("#C86890")


## Передний край корзинки — над героем (z героя 5): спящий котик лежит «в» лежанке.
var _front: Node2D = null


func _init() -> void:
	kind = "CatBed"
	z_index = 2


func _ready() -> void:
	_front = Node2D.new()
	_front.z_as_relative = false
	_front.z_index = 6
	_front.draw.connect(_draw_front)
	add_child(_front)


## Где лежит спящий герой: по центру клетки, на подушке (на 1 px выше пола) — передний
## край корзинки прикрывает его снизу.
func sleep_spot() -> Vector2:
	return global_position + Vector2(0.0, float(World.TILE) * 0.5 - 1.0 - Player.SIZE.y * 0.5)


func _draw() -> void:
	# Задний край корзинки — выше подушки.
	draw_rect(Rect2(-7.0, -1.0, 14.0, 3.0), RIM_D)
	draw_rect(Rect2(-6.0, -1.0, 12.0, 1.0), RIM)
	# Подушка.
	draw_rect(Rect2(-6.0, 1.0, 12.0, 4.0), CUSHION_D)
	draw_rect(Rect2(-6.0, 1.0, 12.0, 3.0), CUSHION)
	draw_rect(Rect2(-5.0, 1.0, 7.0, 1.0), CUSHION_HI)



## Передний край: плетёнка через пиксель, светлая кромка, тёмное дно. Свой узел над героем.
func _draw_front() -> void:
	var c: CanvasItem = _front
	c.draw_rect(Rect2(-8.0, 4.0, 16.0, 4.0), RIM)
	c.draw_rect(Rect2(-8.0, 4.0, 16.0, 1.0), RIM_HI)
	for x in range(-8, 8, 2):
		c.draw_rect(Rect2(float(x) + (1.0 if x % 4 == 0 else 0.0), 6.0, 1.0, 1.0), RIM_D)
	c.draw_rect(Rect2(-7.0, 7.0, 14.0, 1.0), RIM_D)
	c.draw_rect(Rect2(-8.0, 5.0, 1.0, 2.0), RIM_D)
	c.draw_rect(Rect2(7.0, 5.0, 1.0, 2.0), RIM_D)
