class_name SpeechBubble
extends RefCounted
## Облачко реплики: светлая плашка с хвостиком и текстом 7 px. Одно на всех, кто говорит
## над головой, — жителей Мурграда (VillageCat) и героев в чате по сети (NetChat.Bubble).

const FONT_SIZE: int = 7
const LINE_H: float = 8.0
## Секунд, за которые облачко гаснет.
const FADE: float = 0.4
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


## Рисует облачко на узле canvas: низ плашки на высоте bottom (px, в координатах узла),
## хвостик смотрит вниз, к говорящему. alpha — 1 видно, 0 погасло.
static func draw(canvas: CanvasItem, lines: PackedStringArray, bottom: float, alpha: float) -> void:
	if lines.is_empty():
		return
	var font: Font = ThemeDB.fallback_font
	var w: float = 0.0
	for l in lines:
		w = maxf(w, font.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x)
	var h: float = LINE_H * float(lines.size()) + 4.0
	var r: Rect2 = Rect2(-w * 0.5 - 3.0, bottom - h, w + 6.0, h)
	canvas.draw_rect(r.grow(1.0), Color(C_EDGE, alpha))
	canvas.draw_rect(r, Color(C_PAPER, alpha))
	canvas.draw_rect(Rect2(-1.0, r.end.y, 3.0, 2.0), Color(C_PAPER, alpha))
	for k in lines.size():
		canvas.draw_string(font, Vector2(r.position.x + 3.0, r.position.y + 2.0 + LINE_H * float(k + 1) - 1.0),
				lines[k], HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, Color(C_INK, alpha))
