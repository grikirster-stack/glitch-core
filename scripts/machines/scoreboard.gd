class_name Scoreboard
extends MachineBase
## Табло курорта (docs/ski.md, пакет 3): тёмная доска на двух ножках над своей клеткой,
## светодиодные строчки — рекорд прыжка, рекорд скорости и последний заезд. Рекорды
## ведёт World.cableway (хост), табло их только показывает; новый рекорд — табло мигает
## огоньками по краю и играет фанфара.

## Доска: ширина и высота, px; низ доски — на столько выше пола клетки.
const W: float = 100.0
const H: float = 40.0
const LIFT: float = 18.0
const C_BOARD: Color = Color("#1B2330")
const C_EDGE: Color = Color("#3A4658")
const C_LED: Color = Color("#FFD86E")
const C_TITLE: Color = Color("#7FE6D2")
const C_RED: Color = Color("#FF7A6E")


func _init() -> void:
	kind = "Scoreboard"
	z_index = 2


func _process(delta: float) -> void:
	super(delta)
	# Мигание «новый рекорд» — несколько секунд после него.
	if World.cableway != null and Time.get_ticks_msec() - World.cableway.rec_ms < 8000:
		queue_redraw()


## Есть ли место: клетка и три над ней — воздух без построек (доска шире клетки — это рисунок).
static func room_ok(c: Vector2i) -> bool:
	for k in 4:
		var cc: Vector2i = c - Vector2i(0, k)
		if not World.in_bounds(cc.x, cc.y) or World.get_tile_v(cc) != IDs.T.AIR:
			return false
		if k > 0 and World.machines.has(cc):
			return false
	return true


func _draw() -> void:
	if has_meta("icon"):
		_draw_icon()
		return
	var cw: Cableway = World.cableway
	var floor_y: float = 8.0
	var r: Rect2 = Rect2(-W * 0.5, floor_y - LIFT - H, W, H)
	# Ножки и подставка.
	draw_rect(Rect2(-W * 0.5 + 10.0, r.end.y, 3.0, LIFT), C_EDGE)
	draw_rect(Rect2(W * 0.5 - 13.0, r.end.y, 3.0, LIFT), C_EDGE)
	draw_rect(Rect2(-W * 0.5 + 8.0, floor_y - 2.0, W - 16.0, 2.0), C_FRAME)
	# Доска с рамкой.
	draw_rect(r.grow(2.0), C_EDGE)
	draw_rect(r, C_BOARD)
	var fresh: bool = cw != null and Time.get_ticks_msec() - cw.rec_ms < 8000
	# Огоньки по краю: бегут, когда рекорд свежий, иначе тихо мерцают.
	var t: float = float(Time.get_ticks_msec()) / 1000.0
	var n: int = 14
	for i in n:
		var x: float = r.position.x + 3.0 + float(i) * (r.size.x - 6.0) / float(n - 1)
		var on: bool = (int(t * (8.0 if fresh else 1.0)) + i) % (2 if fresh else 5) == 0
		var c: Color = (C_LED if fresh else C_TITLE) if on else C_EDGE
		draw_rect(Rect2(x - 1.0, r.position.y - 3.0, 2.0, 2.0), c)
		draw_rect(Rect2(x - 1.0, r.end.y + 1.0, 2.0, 2.0), c)
	var font: Font = ThemeDB.fallback_font
	var fs: int = 7
	var x0: float = r.position.x + 4.0
	var y: float = r.position.y + 9.0
	draw_string(font, Vector2(x0, y), tr("КУРОРТ «МУР-ГЛИТЧ»"), HORIZONTAL_ALIGNMENT_LEFT, W - 8.0, fs, C_TITLE)
	if cw == null:
		return
	y += 10.0
	var jump: String = tr("ПРЫЖОК  —")
	if float(cw.rec_jump[0]) > 0.0:
		jump = tr("ПРЫЖОК  %d м · %s") % [roundi(float(cw.rec_jump[0])), String(cw.rec_jump[1])]
	draw_string(font, Vector2(x0, y), jump, HORIZONTAL_ALIGNMENT_LEFT, W - 8.0, fs, C_LED)
	y += 9.0
	var spd: String = tr("СКОРОСТЬ  —")
	if int(cw.rec_speed[0]) > 0:
		spd = tr("СКОРОСТЬ  %d км/ч · %s") % [int(cw.rec_speed[0]), String(cw.rec_speed[1])]
	draw_string(font, Vector2(x0, y), spd, HORIZONTAL_ALIGNMENT_LEFT, W - 8.0, fs, C_LED)
	y += 9.0
	var last: Array = cw.rec_last
	var line: String = tr("ЖДЁМ ПЕРВЫЙ ЗАЕЗД!")
	var col: Color = C_TITLE
	if String(last[0]) == "jump":
		if bool(last[3]):
			line = tr("БУМ! %s · %d м") % [String(last[2]).to_upper(), roundi(float(last[1]))]
			col = C_RED
		else:
			line = tr("ПОСЛЕДНИЙ %d м · %s") % [roundi(float(last[1])), String(last[2])]
	elif String(last[0]) == "speed":
		line = tr("ПОСЛЕДНИЙ %d км/ч · %s") % [roundi(float(last[1])), String(last[2])]
	draw_string(font, Vector2(x0, y), line, HORIZONTAL_ALIGNMENT_LEFT, W - 8.0, fs, col)


func _draw_icon() -> void:
	draw_rect(Rect2(-7.0, -7.0, 14.0, 10.0), C_EDGE)
	draw_rect(Rect2(-6.0, -6.0, 12.0, 8.0), C_BOARD)
	for k in 3:
		draw_rect(Rect2(-4.0, -5.0 + float(k) * 2.5, 8.0 - float(k) * 2.0, 1.0), C_TITLE if k == 0 else C_LED)
	draw_rect(Rect2(-5.0, 3.0, 2.0, 5.0), C_EDGE)
	draw_rect(Rect2(3.0, 3.0, 2.0, 5.0), C_EDGE)
