class_name SpeechBubble
extends RefCounted
## Облачко реплики: светлая плашка с хвостиком и текстом 7 px. Одно на всех, кто говорит
## над головой, — жителей Мурграда (VillageCat) и героев в чате по сети (NetChat.Bubble).

const FONT_SIZE: int = 7
const LINE_H: float = 8.0
## Секунд, за которые облачко гаснет.
const FADE: float = 0.4
## Секунд, за которые облачко вырастает из хвостика (с небольшим перелётом).
const GROW: float = 0.2
## Сколько экранных пикселей плашка держится от края экрана (screen_shift).
const SCREEN_EDGE: float = 4.0
const C_EDGE: Color = Color(0.16, 0.12, 0.16)
const C_PAPER: Color = Color(1.0, 0.97, 0.9)
const C_INK: Color = Color(0.2, 0.14, 0.18)


## Перенос по словам на строки не длиннее cols символов; слово длиннее строки режется.
## max_lines > 0 — не больше стольких строк, лишнее заканчивается многоточием.
static func wrap(text: String, cols: int, max_lines: int = 0) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var line: String = ""
	for word in text.split(" ", false):
		var w: String = word
		while w.length() > cols:
			if line != "":
				out.append(line)
				line = ""
			out.append(w.substr(0, cols))
			w = w.substr(cols)
		if line == "":
			line = w
		elif line.length() + 1 + w.length() <= cols:
			line += " " + w
		else:
			out.append(line)
			line = w
	if line != "":
		out.append(line)
	if max_lines > 0 and out.size() > max_lines:
		out.resize(max_lines)
		var last: String = out[max_lines - 1]
		out[max_lines - 1] = last.substr(0, mini(last.length(), cols - 1)) + "…"
	return out


## Плашка облачка без обводки: низ на высоте bottom, по центру узла. Над ней не рисуют
## другие метки (стрелка станции кампании, #1378).
static func rect(lines: PackedStringArray, bottom: float) -> Rect2:
	var font: Font = ThemeDB.fallback_font
	var w: float = 0.0
	for l in lines:
		w = maxf(w, font.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x)
	var h: float = LINE_H * float(lines.size()) + 4.0
	return Rect2(-w * 0.5 - 3.0, bottom - h, w + 6.0, h)


## Рисует облачко на узле canvas: низ плашки на высоте bottom (px, в координатах узла),
## хвостик смотрит вниз, к говорящему. alpha — 1 видно, 0 погасло. grow — доля роста
## от 0 до 1 (возраст облачка / GROW): плашка вырастает из хвостика, текст — когда выросла.
static func draw(canvas: CanvasItem, lines: PackedStringArray, bottom: float, alpha: float,
		grow: float = 1.0) -> void:
	if lines.is_empty():
		return
	var font: Font = ThemeDB.fallback_font
	var r: Rect2 = rect(lines, bottom)
	# Говорящий у края кадра — плашка сдвигается внутрь, хвостик остаётся над ним.
	var shift: float = Motion.px(screen_shift(canvas, r))
	r.position.x += shift
	var paper: Rect2 = r
	if grow < 1.0:
		# Рост от хвостика: низ плашки на месте, размер — целыми пикселями.
		var s: float = lerpf(0.3, 1.0, Motion.back(grow))
		var size: Vector2 = Vector2(Motion.px(r.size.x * s), Motion.px(r.size.y * s))
		paper = Rect2(Motion.px(-size.x * 0.5 + shift * s), bottom - size.y, size.x, size.y)
	canvas.draw_rect(paper.grow(1.0), Color(C_EDGE, alpha))
	canvas.draw_rect(paper, Color(C_PAPER, alpha))
	canvas.draw_rect(Rect2(-1.0, paper.end.y, 3.0, 2.0), Color(C_PAPER, alpha))
	if grow < 0.8:
		return
	for k in lines.size():
		canvas.draw_string(font, Vector2(r.position.x + 3.0, r.position.y + 2.0 + LINE_H * float(k + 1) - 1.0),
				lines[k], HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, Color(C_INK, alpha))


## На сколько px узла сдвинуть плашку r (координаты узла canvas), чтобы она не уходила за край
## экрана: облачко соседа у края кадра обрезалось (агентский прогон сундука соседа, #908). Хвостик
## (x от −1 до 2) остаётся под плашкой — сдвиг не больше половины её ширины без поля.
static func screen_shift(canvas: CanvasItem, r: Rect2) -> float:
	if canvas == null or not canvas.is_inside_tree():
		return 0.0
	var xf: Transform2D = canvas.get_global_transform_with_canvas()
	var scale: float = xf.get_scale().x
	if scale <= 0.0:
		return 0.0
	var view: Rect2 = canvas.get_viewport_rect()
	var left: float = (xf * r.position).x
	var right: float = (xf * r.end).x
	var shift: float = 0.0
	if left < view.position.x + SCREEN_EDGE:
		shift = (view.position.x + SCREEN_EDGE - left) / scale
	elif right > view.end.x - SCREEN_EDGE:
		shift = (view.end.x - SCREEN_EDGE - right) / scale
	var room: float = maxf(0.0, r.size.x * 0.5 - 4.0)
	return clampf(shift, -room, room)
