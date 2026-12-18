class_name YardSignpost
extends Node2D
## Указатель двора у Большого дерева (ADR-012, этап Д4, docs/home-yard.md): столбик с двумя
## дощечками-стрелками — «Мурград» и «Озеро». Направление без карты: куда идти, видно с первой
## секунды, ещё до разговора с Пушком-соседом и до первой таблички «Мурград →» в 24 клетках от
## лагеря. Спрятанный Мурград — со значком: «↑» — остров в небе, «↓» — пещера под землёй.
##
## Это узел, а не тайл: E у него нет, проходу и лучу он не мешает. Надписи проступают, когда
## котик рядом (как у табличек руин); стрелки видны всегда. Стоит, пока стоит дерево.

## Ближе — надписи на дощечках видны, px.
const SHOW_DIST: float = 140.0
## Высота столбика, px от земли.
const POST_H: float = 24.0

const POST: Color = Color("#7B4D33")
const POST_HI: Color = Color("#9A6A48")
const BOARD: Color = Color("#C89A62")
const BOARD_HI: Color = Color("#E2BC88")
const OUT: Color = Color("#2A1E24")
const TEXT: Color = Color(1.0, 0.95, 0.78)

## Дощечки сверху вниз: {"text": ключ надписи, "dir": −1 / 1, "mark": "" / "↑" / "↓"}.
var boards: Array = []
var _alpha: float = 0.0


## Указатель у столбца лагеря: куда Мурград и ближнее дикое озеро (лужа двора — не озеро).
static func create(at: Vector2) -> YardSignpost:
	var s: YardSignpost = YardSignpost.new()
	s.position = at
	s.boards = boards_for(World.world_to_cell(at).x)
	return s


## Дощечки для указателя в столбце x: Мурград, если он есть, и ближнее озеро, если оно есть.
static func boards_for(x: int) -> Array:
	var out: Array = []
	if World.village_cell.x >= 0:
		var mark: String = ""
		match World.village_mode:
			World.V_SKY:
				mark = "↑"
			World.V_DEEP:
				mark = "↓"
		out.append({"text": "Мурград", "dir": 1 if World.village_cell.x > x else -1, "mark": mark})   # i18n: таблица
	var best: int = -1
	var best_d: int = 1 << 30
	for i in World.lakes.size():
		var l: Array = World.lakes[i]
		if l.size() > 4:
			continue   # лужа двора с рыбкой — у самого лагеря, к ней указатель не нужен
		var mid: int = int(l[0]) + int(l[1]) / 2
		if absi(mid - x) < best_d:
			best_d = absi(mid - x)
			best = mid
	if best >= 0:
		out.append({"text": "Озеро", "dir": 1 if best > x else -1, "mark": ""})   # i18n: таблица
	return out


func _ready() -> void:
	add_to_group("yard_signpost")
	z_index = 2


func _process(delta: float) -> void:
	if World.yard_signpost != self:
		queue_free()
		return
	visible = World.yard_stands()
	if not visible:
		return
	var near: bool = UI.eye().distance_to(global_position) < SHOW_DIST
	var a: float = move_toward(_alpha, 1.0 if near else 0.0, delta * 3.0)
	if a != _alpha:
		_alpha = a
		queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(-2.0, -POST_H, 4.0, POST_H), OUT)
	draw_rect(Rect2(-1.0, -POST_H + 1.0, 2.0, POST_H - 1.0), POST)
	draw_rect(Rect2(-1.0, -POST_H + 1.0, 1.0, POST_H - 1.0), POST_HI)
	for i in boards.size():
		_draw_board(-POST_H + 2.0 + float(i) * 9.0, float(int(boards[i]["dir"])))
	if _alpha <= 0.01:
		return
	# Надписи — строками над столбиком, по дощечке на строку: «← Мурград», «Озеро →». Над
	# головой котика, который стоит рядом, а не поверх него.
	var font: Font = ThemeDB.fallback_font
	for i in boards.size():
		var text: String = line_of(boards[i])
		var w: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x
		var ty: float = -POST_H - 4.0 - float(boards.size() - 1 - i) * 10.0
		draw_rect(Rect2(-w * 0.5 - 2.0, ty - 7.0, w + 4.0, 9.0), Color(0.13, 0.10, 0.13, 0.7 * _alpha))
		draw_string(font, Vector2(-w * 0.5, ty), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color(TEXT, _alpha))


## Надпись дощечки на языке игрока со стрелкой: «← Мурград», «Озеро →», спрятанный Мурград —
## со значком после имени: «← Мурград ↑» — в небе, «↓» — под землёй.
static func line_of(b: Dictionary) -> String:
	var text: String = Tr.s(String(b["text"]))
	if String(b["mark"]) != "":
		text = "%s %s" % [text, String(b["mark"])]
	return "← %s" % text if int(b["dir"]) < 0 else "%s →" % text


## Дощечка-стрелка у столбика: прямоугольник и остриё в сторону dir.
func _draw_board(y: float, dir: float) -> void:
	var x0: float = -3.0 if dir > 0.0 else -10.0
	var tip: float = x0 + 13.0 if dir > 0.0 else x0
	draw_rect(Rect2(x0 - 1.0, y - 1.0, 15.0, 7.0), OUT)
	draw_colored_polygon(PackedVector2Array([Vector2(tip, y - 1.0), Vector2(tip + dir * 5.0, y + 2.5),
			Vector2(tip, y + 6.0)]), OUT)
	draw_rect(Rect2(x0, y, 13.0, 5.0), BOARD)
	draw_colored_polygon(PackedVector2Array([Vector2(tip, y), Vector2(tip + dir * 3.5, y + 2.5),
			Vector2(tip, y + 5.0)]), BOARD)
	draw_rect(Rect2(x0, y, 13.0, 1.0), BOARD_HI)
