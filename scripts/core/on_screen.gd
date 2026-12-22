class_name OnScreen
extends RefCounted
## Видит ли камера кусок мира — и перерисовка один раз на кадр.
##
## Движок не рисует узел за краем экрана, но `_draw` его скрипта всё равно выполняет, если узел
## попросил queue_redraw(). На базе ребёнка (день 10) половина перерисовок — шесть жителей, семь
## домов, кусты, рыбки, великан — уходила на то, чего на экране нет. Живёт такой узел как
## обычно (ходит, считает время), только картинку не пересобирает.

## Запас вокруг экрана, px мира: камера едет после того, как узел решил, рисоваться ли.
const MARGIN: float = 64.0

static var _frame: int = -1
static var _view: Rect2 = Rect2()


## Что видит камера, в координатах мира, с запасом. Считается один раз на кадр.
static func view(n: Node) -> Rect2:
	var now: int = Engine.get_process_frames()
	if now != _frame:
		_frame = now
		var vp: Viewport = n.get_viewport()
		_view = (vp.get_canvas_transform().affine_inverse() * vp.get_visible_rect()).grow(MARGIN)
	return _view


## Виден ли рисунок узла: reach — его габарит от места узла, со всем, что торчит (имя, реплика).
static func sees(n: Node2D, reach: Rect2) -> bool:
	return n.is_inside_tree() and view(n).intersects(Rect2(n.global_position + reach.position, reach.size))


## Перерисовать узел, который живёт в _physics_process: один раз на кадр. После каждого такта
## физики движок сразу выполняет все просьбы о перерисовке, а тактов на медленный кадр
## приходится два-три: герой пересобирался столько же раз, хотя виден только последний.
static func redraw_once(n: CanvasItem) -> void:
	if not n.is_inside_tree():
		return
	var next: Signal = n.get_tree().process_frame
	if not next.is_connected(n.queue_redraw):
		next.connect(n.queue_redraw, CONNECT_ONE_SHOT)
