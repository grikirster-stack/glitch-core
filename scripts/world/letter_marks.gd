class_name LetterMarks
extends Node2D
## Письма и дневник Первой семёрки там, где их читают (ADR-039, SevenLetters):
##   * конверт над каждым непрочитанным терминалом, пока письмо края не сложено. Он подпрыгивает так,
##     как стучит тот, кого ищут: два раза коротко и раз длинно. Дома писем нет, зато лежит дневник: с
##     первого стука конверт один — над терминалом лагеря, где про этот стук написано (Knock.diary_cell), а
##     прочли его — над каждым, пока в журнале нет всех глав (Knock.diary_goes_on);
##   * листок (Paper) над терминалом, который только что прочли: письмо читают сразу, а не ищут в журнале.
##     После последнего кусочка — листок с подписью, а у котика с двойником — и приписка двойника;
##   * глава дневника — тоже на листках, по одному-два предложения: в журнал дети заглядывают на секунды
##     (записи игры, 19–26.12.2026), и без листка глава была бы для них строкой в ленте.
##
## Узел только показывает: что осталось найти, знает Tech. Страница приходит клиенту событием TECH, на его
## языке. Листок письма видит каждый в команде; терминал не рядом (_spot) — он над своим котиком. Главу —
## те, у кого её терминал рядом: остальным хватит строки в ленте.

## Раз в столько секунд сверяемся, над чем висеть конвертам.
const POLL: float = 0.25
## Низ конверта — на столько px выше середины клетки терминала: под ним видна плашка «E» (HUD). Листок —
## ещё выше: он не закрывает голову котика, который стоит рядом.
const LIFT: float = 25.0
const LIFT_PAPER: float = 28.0
## Габарит конверта от середины клетки: за краем экрана не рисуем.
const REACH: Rect2 = Rect2(-10.0, -42.0, 20.0, 34.0)
## Терминал прочли не дальше чем с этого места, px (Player.E_TERMINAL и запас на сеть).
const READ_REACH: float = 72.0
## Стук конверта: пауза между стуками, с, и прыжки — [начало, длина, высота].
const KNOCK_EVERY: float = 3.0
const KNOCKS: Array = [[0.0, 0.18, 2.0], [0.3, 0.18, 2.0], [0.6, 0.5, 4.0]]
## Листок уходит, если от него отошли дальше, px мира.
const PAPER_FAR: float = 260.0
const C_PAPER: Color = Color("#F6E9C8")
const C_FOLD: Color = Color("#D9C08E")
const C_EDGE: Color = Color("#4A3524")
const C_SEAL: Color = Color("#E0483E")

## Терминалы, над которыми сейчас висят конверты.
var cells: Array[Vector2i] = []
var paper: Paper = null

var _paper_at: Vector2 = Vector2.INF   ## низ листка в мире; INF — над своим котиком
var _sheets: Array = []                ## листки в очереди: [заголовок, текст, приписка ли двойника]
var _t: float = 0.0
var _poll_t: float = 0.0
var _drawn: bool = false


func _ready() -> void:
	z_index = 21   # над WorldFX (20), под туманом (30)
	if Net.no_view:
		set_process(false)
		return
	paper = Paper.new()
	UI.hud.add_child(paper)
	Tech.chapter_read.connect(_on_page)
	_glow.call_deferred()


func _exit_tree() -> void:
	if paper != null and is_instance_valid(paper):
		paper.queue_free()
		UI.hud.paper_rect = Rect2()


## Ночь конверт не гасит: письмо видно и в темноте (как подсказки HUD).
func _glow() -> void:
	var em: Node = get_tree().get_first_node_in_group("emission") if is_inside_tree() else null
	if em != null and em.get("glow_material") != null:
		material = em.get("glow_material")


func _process(delta: float) -> void:
	_t = fmod(_t + delta, KNOCK_EVERY)
	_poll_t -= delta
	if _poll_t <= 0.0:
		_poll_t = POLL
		_poll()
	if paper.left > 0.0:
		_tend_paper(delta)
	var draws: bool = cells.any(_seen)
	if draws or _drawn:
		queue_redraw()
	_drawn = draws


func _poll() -> void:
	cells.clear()
	var diary: Vector2i = Game.knock.diary_cell()
	if diary.x >= 0:
		cells.append(diary)
	if Tech.next_letter_page() < 0 and not Game.knock.diary_goes_on():
		return
	for c in World.terminals:
		if World.get_tile_v(c) == IDs.T.TERMINAL:
			cells.append(c)


func _seen(c: Vector2i) -> bool:
	return OnScreen.view(self).intersects(Rect2(World.cell_to_world(c) + REACH.position, REACH.size))


# ------------------------------------------------------------------ ЛИСТОК

## Прочитана страница журнала: показать её на листке. Письмо другого края приходит не из терминала: с облёта
## планеты его читает экипаж — кусочки подряд, прямо в кабине, — а остальным хватит строки в ленте.
func _on_page(i: int) -> void:
	var land: int = SevenLetters.land_of(i)
	if land < 0:
		_open_chapter(i)
		return
	var far: bool = land != Lore.letter_land()
	if far and not Game.voyage.rides_local():
		return
	var part: int = SevenLetters.part_of(i)
	var sheets: Array = [["%s · %d/%d" % [Lore.letter_title(land), part + 1, SevenLetters.PARTS], Lore.letter_part(land, part), false]]
	if Tech.letter_done(land):
		sheets.append(["", Lore.letter_sign(land), false])
		if Lore.letter_twin(land) != "":
			sheets.append(["", Lore.letter_twin(land), true])
	if far and part > 0 and paper.left > 0.0:
		_sheets.append_array(sheets)
		return
	_sheets = sheets
	_paper_at = Vector2.INF if far else _spot()
	_next_sheet()


func _open_chapter(i: int) -> void:
	var at: Vector2 = _spot()
	var sheets: Array = chapter_sheets(i)
	if sheets.is_empty() or not at.is_finite():
		return
	_sheets = sheets
	_paper_at = at
	_next_sheet()


## Листки главы i: [заголовок, текст, false]. Предложение не режем; короткие соседние — на одном листке, пока
## он не длиннее кусочка письма.
static func chapter_sheets(i: int) -> Array:
	var out: Array = []
	var text: String = Lore.chapter(i)
	if text == "":
		return out
	for line in HUD.sentences(text):
		if not out.is_empty() and String(out[-1][1]).length() + 1 + line.length() <= SevenLetters.MAX_LEN:
			out[-1][1] += " " + line
		else:
			out.append(["", line, false])
	out[0][0] = Tr.s("Глава %d. %s") % [i + 1, Lore.chapter_title(i)]
	return out


## Где терминал, который только что прочли: ближайший к кому-нибудь из котиков. За краем экрана или дальше
## PAPER_FAR от своего котика — INF: листок над ним самим. Экран шире: у края, где читает друг, листок сразу
## считал, что от него ушли, и терял остальные кусочки (сид 5150). Прочитанный хозяин мира вычёркивает из
## списка раньше, чем откроет страницу, — его клетку помнит terminal_chapters.
func _spot() -> Vector2:
	var best: Vector2 = Vector2.INF
	var near: float = READ_REACH
	for c in cells + World.terminals + World.terminal_chapters.keys():
		var at: Vector2 = World.cell_to_world(c)
		for p in Game.players:
			if p != null and is_instance_valid(p) and at.distance_to(p.global_position) < near:
				near = at.distance_to(p.global_position)
				best = at
	if not best.is_finite() or not OnScreen.view(self).has_point(best):
		return Vector2.INF
	best.y -= LIFT_PAPER
	return best if not _left_behind(best) else Vector2.INF


## Ушёл ли свой котик от листка, который висит в точке at.
static func _left_behind(at: Vector2) -> bool:
	var me = Game.local_player
	return me != null and is_instance_valid(me) and at.distance_to(me.global_position) > PAPER_FAR


func _next_sheet() -> void:
	if _sheets.is_empty():
		paper.close()
		return
	var sheet: Array = _sheets.pop_front()
	paper.open(String(sheet[0]), HUD.device_words(String(sheet[1])), bool(sheet[2]))


## Листок висит над своим местом, гаснет, когда дочитали или ушли, и уступает следующему. Открыто окно
## (рюкзак, журнал) — ждёт под ним, время чтения не идёт.
func _tend_paper(delta: float) -> void:
	var me = Game.local_player
	var alive: bool = me != null and is_instance_valid(me)
	if not UI.blocking():
		paper.left -= delta
		paper.age += delta
	if _paper_at.is_finite() and _left_behind(_paper_at):
		_sheets.clear()   # ушёл — остальное ждёт в журнале
		paper.left = minf(paper.left, SpeechBubble.FADE)
	if paper.left <= 0.0:
		_next_sheet()
	var at: Vector2 = _paper_at
	if not at.is_finite() and alive:
		at = me.global_position - Vector2(0.0, LIFT_PAPER)
	paper.hang(at, get_viewport().get_canvas_transform() * at / UI.ui_scale)


# ------------------------------------------------------------------ КОНВЕРТ

func _draw() -> void:
	for c in cells:
		if _seen(c):
			_draw_envelope(World.cell_to_world(c) - Vector2(0.0, LIFT + hop(_t)))


## На сколько px подпрыгнул конверт в секунду t от начала стука: два раза коротко и раз длинно. При настройке
## «Меньше глитча и мерцания» конверт висит спокойно.
static func hop(t: float) -> float:
	if GlitchFx.calm:
		return 0.0
	for k in KNOCKS:
		var from: float = float(k[0])
		if t >= from and t < from + float(k[1]):
			return Motion.px(Motion.pop((t - from) / float(k[1])) * float(k[2]))
	return 0.0


## Конверт, левый верхний угол бумаги (0, 0): [рамка, цвет] по порядку — край, бумага 13×9, клапан уголком, печать.
static func _envelope() -> Array:
	var out: Array = [[Rect2i(-1, -1, 15, 11), C_EDGE], [Rect2i(0, 0, 13, 9), C_PAPER]]
	for k in 5:
		out.append([Rect2i(k, k, 1, 1), C_FOLD])
		out.append([Rect2i(12 - k, k, 1, 1), C_FOLD])
	out.append([Rect2i(5, 4, 3, 3), C_SEAL])
	return out


## Конверт низом посередине в точке at.
func _draw_envelope(at: Vector2) -> void:
	var o: Vector2 = (at - Vector2(6.0, 9.0)).floor()
	for part in _envelope():
		draw_rect(Rect2(o + Vector2(part[0].position), Vector2(part[0].size)), part[1])


static var _picture: ImageTexture = null


## Тот же конверт картинкой 16×16 — для карточки «Сейчас» и стрелки к нему (HUD.ICON_LETTER).
static func picture() -> ImageTexture:
	if _picture == null:
		var img: Image = Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
		for part in _envelope():
			img.fill_rect(Rect2i(part[0].position + Vector2i(1, 3), part[0].size), part[1])
		_picture = ImageTexture.create_from_image(img)
	return _picture


## Листок с кусочком письма — поверх HUD: буквы мира на телефоне мелкие, а письмо — то, ради чего летели.
## Встаёт над терминалом мимо здоровья, карты, кнопок и карточки; лента, которую он закрыл, ждёт
## (HUD.feed_under_paper). Тапы проходят сквозь него.
class Paper extends Control:
	## Ширина листка, px HUD; между плашками тесно — уже, но не уже WIDTH_MIN.
	const WIDTH: float = 330.0
	const WIDTH_MIN: float = 220.0
	const PAD: Vector2 = Vector2(12.0, 8.0)
	## До края экрана и до соседних плашек.
	const GAP: float = 5.0
	## Зубчики рваного края: ширина, высота и шаг.
	const TOOTH: Vector2 = Vector2(6.0, 4.0)
	const TOOTH_STEP: float = 12.0
	## Сколько знаков в секунду читает ребёнок и сколько секунд листок висит.
	const READ_CPS: float = 12.0
	const LEFT_MIN: float = 5.0
	const LEFT_MAX: float = 14.0
	const C_TITLE: Color = Color("#A05A2C")
	## Приписка двойника: он тень, и листок у него теневой.
	const C_TWIN_PAPER: Color = Color("#3A2B4E")
	const C_TWIN_INK: Color = Color("#E9DDFB")

	## Заголовок ("" — без него), текст и приписка ли это двойника.
	var title: String = ""
	var text: String = ""
	var twin: bool = false
	## Сколько секунд листку висеть и сколько уже висит.
	var left: float = 0.0
	var age: float = 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		visible = false

	func open(p_title: String, p_text: String, p_twin: bool) -> void:
		title = p_title
		text = p_text
		twin = p_twin
		left = clampf(float(text.length()) / READ_CPS, LEFT_MIN, LEFT_MAX)
		age = 0.0

	func close() -> void:
		left = 0.0
		visible = false
		UI.hud.paper_rect = Rect2()

	func _font_size() -> int:
		return UI.FONT["small"] if UI.touch_on else UI.FONT["body"]

	func _line_h() -> float:
		return ThemeDB.fallback_font.get_height(_font_size())

	func _head_h() -> float:
		return 0.0 if title == "" else _line_h()

	## Высота листка шириной w.
	func _tall(w: float) -> float:
		var body: float = ThemeDB.fallback_font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, w - 2.0 * PAD.x,
				_font_size()).y
		return _head_h() + body + 2.0 * PAD.y

	## Повесить листок: низ посередине — в точке экрана at (px HUD), world — где это в мире (INF — негде).
	func hang(world: Vector2, at: Vector2) -> void:
		var hud: HUD = UI.hud
		visible = left > 0.0 and world.is_finite() and not UI.blocking() and not hud.under_end_screen()
		if visible:
			var r: Rect2 = fit(hud, at)
			position = r.position
			size = r.size
			queue_redraw()
		hud.paper_rect = get_rect() if visible else Rect2()

	## Место листка над точкой at: между плашками и кнопками, что стоят в тех же строках экрана. Точка у края,
	## под картой или списком команды (терминал читает друг), — плашку не обойти: лучше закрыть её, чем уйти за
	## край экрана.
	func fit(hud: HUD, at: Vector2) -> Rect2:
		var blocks: Array = hud._touch_rects().values()
		for key in ["hp", "emp", "rest", "gifts", "card", "day", "countdown", "map", "team"]:
			blocks.append(hud.layout_rect(key))
		var r: Rect2 = Rect2()
		var w: float = minf(WIDTH, hud.size.x - 2.0 * GAP)
		for _pass in 2:   # второй проход — если между плашками пришлось сузить
			var h: float = _tall(w)
			r = Rect2(at.x - w * 0.5, maxf(GAP, at.y - h - TOOTH.y), w, h)
			var from: float = GAP
			var to: float = hud.size.x - GAP
			for b in blocks:
				if not (b as Rect2).has_area() or b.position.y >= r.end.y + TOOTH.y or b.end.y <= r.position.y:
					continue
				if b.get_center().x < at.x:
					from = maxf(from, b.end.x + GAP)
				else:
					to = minf(to, b.position.x - GAP)
			w = clampf(to - from, WIDTH_MIN, w)
			r.position.x = clampf(r.position.x, from, maxf(from, to - r.size.x))
		r.position.x = clampf(r.position.x, GAP, maxf(GAP, hud.size.x - GAP - r.size.x))
		return Rect2(r.position.floor(), r.size.ceil())

	func _draw() -> void:
		var font: Font = ThemeDB.fallback_font
		var fs: int = _font_size()
		var alpha: float = clampf(left / SpeechBubble.FADE, 0.0, 1.0)
		var grow: float = clampf(age / SpeechBubble.GROW, 0.0, 1.0)
		var r: Rect2 = Rect2(Vector2.ZERO, size)
		if grow < 1.0:   # листок вырастает снизу вверх, как облачко реплики
			var tall: float = Motion.px(size.y * maxf(0.2, Motion.back(grow)))
			r = Rect2(0.0, size.y - tall, size.x, tall)
		var sheet: Color = Color(C_TWIN_PAPER if twin else C_PAPER, alpha)
		var edge: Color = Color(C_EDGE, alpha)
		draw_rect(r.grow(2.0), edge)
		draw_rect(r, sheet)
		var x: float = TOOTH.x * 0.5
		while x + TOOTH.x <= r.end.x:
			draw_rect(Rect2(x - 2.0, r.end.y, TOOTH.x + 4.0, TOOTH.y + 2.0), edge)
			draw_rect(Rect2(x, r.end.y, TOOTH.x, TOOTH.y), sheet)
			x += TOOTH_STEP
		if grow < 1.0:
			return
		var top: float = PAD.y + font.get_ascent(fs)
		if title != "":
			draw_string(font, Vector2(PAD.x, top), title, HORIZONTAL_ALIGNMENT_LEFT, size.x - 2.0 * PAD.x, fs, Color(C_TITLE, alpha))
		draw_multiline_string(font, Vector2(PAD.x, top + _head_h()), text, HORIZONTAL_ALIGNMENT_LEFT, size.x - 2.0 * PAD.x, fs, -1,
				Color(C_TWIN_INK if twin else SpeechBubble.C_INK, alpha))
