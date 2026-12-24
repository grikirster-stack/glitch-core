class_name EndScreen
extends Control
## Экран победы/поражения с итогами забега. Он же — экран смерти с эпитафией
## из Lore и отсчётом до респауна (ADR-001 § 4.8, #29): тогда R не перезапускает.
## Победа (§ 4.7, #32) — эпилог из Lore.epilogue() абзацами и итоги в две колонки.
##
## Живёт в своём CanvasLayer (LAYER, main.gd): в экранных координатах, поверх
## мира, тумана войны и HUD.

signal restart_requested
## Глава кампании пройдена — дальше следующая (ADR-004): N, Enter или тап.
signal next_requested
## Победа свободной игры: игрок остаётся (ADR-005 § 6.4, #174). C или тап по кнопке.
signal stay_requested

## Слой CanvasLayer экрана: выше UI (HUD, инвентарь, журнал — слой 10).
const LAYER: int = 20
## Эпилог не шире этого, px — строки длиннее читать трудно.
const EPILOGUE_MAX_W: float = 760.0
const EPILOGUE_FONT: int = 15
const STATS_FONT: int = 15
const STATS_ROW: float = 21.0
## Холст, на который рассчитана раскладка, px: с итогами или эпилогом (DESIGN) и короткий
## экран без них — передышка (DESIGN_SHORT). Экран живёт в своём слое и «Размер интерфейса»
## сам не получает: на телефоне строка эпилога была 1,4 мм. Теперь он растёт, насколько
## раскладка влезает в холст, но не больше коэффициента интерфейса (fit).
const DESIGN: Vector2 = Vector2(960, 540)
const DESIGN_SHORT: Vector2 = Vector2(720, 360)
## Поля подзаголовка по краям, px: длинные добрые слова переносятся, а не уходят за экран.
const SUBTITLE_PAD: float = 32.0
## Блок победы (victory_top): сколько над строкой заголовка занимают его буквы и сколько снизу
## — полоса подсказки клавиш, px.
const VICTORY_TITLE_UP: float = 40.0
const VICTORY_BOTTOM: float = 60.0
## Передышка — бывший экран «ТЕБЯ НАШЛИ» старой страшилки. Котик выбился из сил и скоро
## проснётся: заголовок спокойный, цвет тёплый, а не тревожный красный.
const REST_TITLE: String = "ПЕРЕДЫШКА"   # i18n: таблица — заголовок-ключ: переводит рисование (tr(title))
const REST_COLOR: Color = Color(1.0, 0.74, 0.45)

var title: String = ""
var subtitle: String = ""
var color: Color = Color.WHITE
var stats: Array = []
var t: float = 0.0
## Звёзды итога: первая появляется через STAR_FIRST с, следующие — через STAR_STEP,
## каждая вырастает за STAR_GROW. Звук — на пике подскока: картинка и звук по одним событиям.
const STAR_FIRST: float = 0.4
const STAR_STEP: float = 0.35
const STAR_GROW: float = 0.25
const STAR_PITCH: Array[float] = [1.0, 1.19, 1.41]
## Сколько звёзд уже отзвенело на этом экране.
var stars_rung: int = 0
## Экран смерти перед респауном: сколько секунд показывать (< 0 — финальный экран).
var respawn_delay: float = -1.0
## Эпилог победы (абзацы через «\n»); пусто — обычный экран.
var epilogue: String = ""
## Итог главы кампании: есть следующая глава (подсказка «[N] — дальше»).
var can_next: bool = false
## Звёзды главы (ADR-005 § 12.2): −1 — экран не главы. star_marks — [пройдена, без
## гибели, быстро], star_par — секунды третьей звезды, star_record — лучше прежнего.
var stars: int = -1
var star_marks: Array = []
var star_par: float = 0.0
var star_record: bool = false
## Победа свободной игры: кнопка «Остаться на планете» (не кампания, не хардкор).
var can_stay: bool = false
## Прямоугольник кнопки в экранных px (тап и клик); пустой — кнопки нет.
## Хитбокс не меньше нарисованного прямоугольника и не уже пальца (MIN_HIT).
var stay_rect: Rect2 = Rect2()
## Кнопка «Ещё раз» рядом с «Остаться» (#1492): у победы с выбором заново — только ею.
var again_rect: Rect2 = Rect2()
## Палец не должен промахиваться мимо текста: минимум стороны хитбокса, px.
const STAY_MIN_HIT: float = 44.0
## Между кнопками «Остаться» и «Ещё раз», px.
const STAY_GAP: float = 16.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	get_viewport().size_changed.connect(fit)
	UI.ui_scale_changed.connect(fit)
	fit()


## Коэффициент экрана для холста vp при «Размере интерфейса» ui: раскладка (design) должна
## влезть целиком. На мониторе при 100 % — ровно 1, как было.
static func fit_scale(vp: Vector2, design: Vector2, ui: float) -> float:
	return clampf(minf(vp.x / design.x, vp.y / design.y), 1.0, maxf(1.0, ui))


## Короткий экран: только заголовок, слова и отсчёт (передышка в одиночной игре).
func _short() -> bool:
	return stats.is_empty() and epilogue == "" and not net_death


## Подогнать экран под холст: Control сжат в k раз и при этом закрывает холст целиком.
## Зовётся при смене содержимого, размера окна и «Размера интерфейса».
func fit() -> void:
	if not is_inside_tree():
		return
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var k: float = fit_scale(vp, DESIGN_SHORT if _short() else DESIGN, UI.ui_scale)
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	scale = Vector2.ONE * k
	position = Vector2.ZERO
	size = vp / k
	queue_redraw()


func show_end(p_title: String, p_subtitle: String, p_color: Color, p_stats: Array) -> void:
	title = p_title
	subtitle = p_subtitle
	color = p_color
	stats = p_stats
	respawn_delay = -1.0
	epilogue = ""
	can_next = false
	can_stay = false
	stay_rect = Rect2()
	again_rect = Rect2()
	net_death = false
	net_watch = ""
	visible = true
	t = 0.0
	stars_rung = 0
	fit()


## Победа: Радужное ядро зажглось — эпилог Мурры и итоги.
func show_victory(p_epilogue: String, p_stats: Array) -> void:
	show_end(tr("МУРРА СПАСЕНА"), tr("Радужный кот вышел из ядра, и тени ушли под землю."),
			Color(0.40, 1.0, 0.78), p_stats)
	epilogue = p_epilogue
	fit()


## Итог главы кампании (ADR-004): заголовок, глава, текст абзацами — раскладкой эпилога.
## p_next — есть следующая глава: N / Enter / тап ведут дальше, R — заново.
func show_mission(p_title: String, p_subtitle: String, p_text: String, p_color: Color,
		p_stats: Array, p_next: bool) -> void:
	show_end(p_title, p_subtitle, p_color, p_stats)
	epilogue = p_text if p_text != "" else " "
	can_next = p_next
	fit()


## Экран передышки: добрые слова из Lore и отсчёт до пробуждения в лагере.
func show_death(p_epitaph: String, delay: float) -> void:
	show_end(REST_TITLE, p_epitaph, REST_COLOR, [])
	respawn_delay = delay


func hide_end() -> void:
	visible = false
	stars = -1
	star_marks = []
	star_record = false
	respawn_delay = -1.0
	can_next = false
	can_stay = false
	stay_rect = Rect2()
	again_rect = Rect2()
	epilogue = ""
	net_death = false
	net_watch = ""


func _process(delta: float) -> void:
	if visible:
		t += delta
		_ring_stars()
		queue_redraw()


## Звон на пике подскока каждой полученной звезды, тон выше с каждой.
func _ring_stars() -> void:
	if stars < 0:
		return
	while stars_rung < 3 and t >= STAR_FIRST + STAR_STEP * float(stars_rung) + STAR_GROW * 0.5:
		if stars_rung < star_marks.size() and bool(star_marks[stars_rung]):
			Sfx.play("pickup", -6.0, STAR_PITCH[stars_rung])
		stars_rung += 1


func _gui_input(event: InputEvent) -> void:
	# Клик по кнопке приходит сюда: Control на весь экран с MOUSE_FILTER_STOP,
	# и до _input мышь не доходит. В headless вьюпорт её тоже не доводит —
	# сценарий зовёт _gui_input напрямую, как панель инвентаря (#69, #214).
	_on_pointer(event)


func _input(event: InputEvent) -> void:
	if not visible or respawn_delay >= 0.0 or net_death:   # смерть в сети: R не перезапускает
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k: InputEventKey = event
		if can_next and (k.keycode == KEY_N or k.keycode == KEY_ENTER):
			_eat()
			next_requested.emit()
		elif can_stay and k.keycode == KEY_C:
			_eat()
			stay_requested.emit()
		elif k.keycode == KEY_R or k.keycode == KEY_ENTER or k.keycode == KEY_SPACE:
			_eat()
			restart_requested.emit()
		return
	# Геймпад (docs/adr/0032-gamepad.md): A — первое, что предложено (дальше, остаться, заново),
	# Y — заново, когда есть выбор. Не раньше 1.5 с, как тап: A — это и прыжок, и ребёнок жмёт
	# его в момент смерти — забег от этого не рвётся.
	var pad: int = GamePad.button_of(event)
	if (pad == JOY_BUTTON_A or pad == JOY_BUTTON_Y) and t > 1.5:
		var again: bool = pad == JOY_BUTTON_Y or not (can_next or can_stay)
		_eat()
		GamePad.mute_held()
		if again:
			restart_requested.emit()
		elif can_next:
			next_requested.emit()
		else:
			stay_requested.emit()
		return
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		return   # прочие кнопки и стики экрану не нужны (и не «тап» в _on_pointer)
	# Клик мышью Control с MOUSE_FILTER_STOP забирает в _gui_input и до _input
	# не доводит. Тап (и клик, если GUI его пропустил) обрабатываем здесь. Сюда событие
	# приходит в px холста, а кнопка лежит в логических px экрана (он сжат в fit).
	_on_pointer(make_input_local(event))


## Погасить клавишу в текущем вьюпорте.
##
## Зовём ДО сигнала: сигнал может перезагрузить сцену (R — заново, N — следующая
## глава), а сцена уходит из дерева уже внутри сигнала — тогда get_viewport()
## вернёт null, и падение на set_input_as_handled() уронит кадр (#225).
func _eat() -> void:
	var vp: Viewport = get_viewport()
	if vp != null:
		vp.set_input_as_handled()


## Тап и клик ЛКМ. Кнопка «Остаться» срабатывает сразу; промах по экрану — новая
## попытка, но не раньше 1.5 с (случайный тап в момент смерти забег не рвёт). У победы с
## выбором заново — только кнопкой «Ещё раз»: последняя глава пройдена, ребёнок тапает от
## радости — и глава 5 начиналась сначала, остаться было уже нельзя (#1492).
func _on_pointer(event: InputEvent) -> void:
	if not visible or respawn_delay >= 0.0 or net_death:
		return
	var pos: Vector2 = Vector2(-1, -1)
	var down: bool = false
	if event is InputEventScreenTouch and event.pressed:
		pos = event.position
		down = true
	elif event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		pos = event.position
		down = true
	if not down:
		return
	if can_stay and _stay_hit(pos):
		_eat()
		accept_event()
		stay_requested.emit()
	elif can_stay:
		if t > 1.5 and again_rect.size.x > 0.0 and again_rect.has_point(pos):
			_eat()
			accept_event()
			restart_requested.emit()
	elif event is InputEventScreenTouch and t > 1.5:
		_eat()
		if can_next:
			next_requested.emit()
		else:
			restart_requested.emit()


## Плотность затемнения под экраном итога. Победа с выбором «остаться» — мир просвечивает:
## туман и база видны, это не конец. Победа главы с эпилогом — плотнее полосы подсказки: при
## 0,86 сквозь него читалась лента («+15 рыбок…», «Рыбок хватает на навык котика!») прямо под
## заголовком и звёздами (#1433).
const VICTORY_VEIL: float = 0.94


func veil() -> float:
	if can_stay:
		return 0.38
	return VICTORY_VEIL if epilogue != "" else 0.86


func _draw() -> void:
	var a: float = clampf(t * 1.6, 0.0, 1.0)
	if net_death:   # СЕТЬ (ADR-002 § 4.7): мир виден — глазами товарища
		_draw_net_death(a)
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.02, 0.05, veil() * a))
	var font: Font = ThemeDB.fallback_font
	if epilogue != "":
		_draw_victory(font, a)
		return
	var cy: float = size.y * 0.30
	var bob: float = sin(t * 2.0) * 3.0
	draw_string(font, Vector2(0, cy + bob), tr(title), HORIZONTAL_ALIGNMENT_CENTER, size.x, 52, Color(color.r, color.g, color.b, a))
	# Добрые слова бывают длиннее экрана телефона: переносим по словам, итоги сдвигаем ниже.
	var sub_w: float = size.x - 2.0 * SUBTITLE_PAD
	var sub_h: float = font.get_multiline_string_size(subtitle, HORIZONTAL_ALIGNMENT_CENTER, sub_w, 20).y
	draw_multiline_string(font, Vector2(SUBTITLE_PAD, cy + 44), subtitle, HORIZONTAL_ALIGNMENT_CENTER, sub_w, 20, -1,
			Color(0.85, 0.9, 1.0, a))
	var y: float = cy + 90 + maxf(0.0, sub_h - font.get_height(20))
	for s in stats:
		draw_string(font, Vector2(0, y), String(s), HORIZONTAL_ALIGNMENT_CENTER, size.x, 18, Color(0.8, 0.85, 0.95, a))
		y += 26
	if respawn_delay >= 0.0:
		var left: int = ceili(maxf(0.0, respawn_delay - t))
		draw_string(font, Vector2(0, size.y * 0.78), tr("Котик проснётся через %d с…") % left,
				HORIZONTAL_ALIGNMENT_CENTER, size.x, 22, Color(1.0, 0.95, 0.7, a))
		return
	_draw_prompt(font, a, size.y * 0.78)


## Победа: заголовок выше, эпилог абзацами по ширине, итоги в две колонки.
## Раскладка от высоты экрана — влезает и в 960×540, а на высоком холсте (монитор при 100 %)
## весь блок стоит посередине над подсказкой клавиш, а не прижат к верху (аудит, § 9).
func _draw_victory(font: Font, a: float) -> void:
	var w: float = size.x
	var bob: float = sin(t * 2.0) * 3.0
	var y: float = victory_top(font)
	# Блок посередине высокого холста держит кнопку «Остаться» при себе, сразу под итогами.
	var centered: bool = y > victory_low()
	draw_string(font, Vector2(0, y + bob), tr(title), HORIZONTAL_ALIGNMENT_CENTER, w, 44, Color(color.r, color.g, color.b, a))
	y += 34
	draw_string(font, Vector2(0, y), subtitle, HORIZONTAL_ALIGNMENT_CENTER, w, 18, Color(0.85, 0.9, 1.0, a))
	y += 30
	if stars >= 0:
		y = _draw_stars(font, a, y)
	# Эпилог: абзацы — по «\n», перенос по словам внутри колонки.
	var ew: float = minf(EPILOGUE_MAX_W, w - 64.0)
	var ex: float = (w - ew) * 0.5
	if _with_postcard(ew):
		_draw_postcard(Vector2(ex,y-12),Game.mission.cargo == "light")
		ex += 124.0
		ew -= 124.0
	var line_h: float = font.get_height(EPILOGUE_FONT) + 2.0
	for para in epilogue.split("\n", false):
		var ps: Vector2 = font.get_multiline_string_size(para, HORIZONTAL_ALIGNMENT_CENTER, ew, EPILOGUE_FONT)
		draw_multiline_string(font, Vector2(ex, y + font.get_ascent(EPILOGUE_FONT)), para,
				HORIZONTAL_ALIGNMENT_CENTER, ew, EPILOGUE_FONT, -1, Color(0.92, 0.94, 1.0, a))
		y += maxf(ps.y, line_h) + 6.0
	# Итоги — две колонки по центру; от текста их отделяет строка воздуха.
	y += 22.0
	var col_w: float = minf(320.0, (w - 64.0) * 0.5)
	var half: int = ceili(float(stats.size()) / 2.0)
	for i in stats.size():
		var cx: float = w * 0.5 - col_w + (col_w if i >= half else 0.0)
		var sy: float = y + float(i % half) * STATS_ROW
		draw_string(font, Vector2(cx, sy), String(stats[i]), HORIZONTAL_ALIGNMENT_CENTER, col_w,
				STATS_FONT, Color(0.75, 0.82, 0.95, a))
	y += float(half) * STATS_ROW + 14.0
	var prompt_y: float = maxf(y + 8.0, size.y - 34.0)
	if can_stay:
		# Кнопка — над хотбаром (он кончается за 32 px от низа) и над подсказкой
		# клавиш. На 960×540 остаётся под итогами, на 720 — не тонет в них. Блок посередине
		# кончается выше хотбара: victory_top оставляет под ним не меньше VICTORY_BOTTOM.
		var by: float = y + 6.0
		if not centered:
			by = minf(maxf(y + 6.0, size.y - 168.0), prompt_y - 52.0)
		_draw_stay(font, a, by)
	# Подсказка клавиш стоит на уровне хотбара, а он просвечивает сквозь затемнение:
	# под строкой — своя тёмная полоса.
	draw_rect(Rect2(0.0, prompt_y - 26.0, size.x, 38.0), Color(0.02, 0.02, 0.05, 0.92 * a))
	_draw_prompt(font, a, prompt_y)


## Открытка «Почты Снега» слева от эпилога главы (кампания «Первый рейс»).
func _with_postcard(ew: float) -> bool:
	return Game.first_flight() and Game.mission.id == "post_snow" and Game.mission.result == Mission.Result.WON and ew >= 500


## Строка заголовка победы: блок (заголовок, звёзды, эпилог, итоги и кнопка «Остаться») —
## посередине между верхом и полосой подсказки клавиш, но не выше прежних 56 px и
## 13 % высоты на низком холсте, где ему и так тесно.
func victory_top(font: Font) -> float:
	# Над строкой заголовка — его буквы (кегль 44), под блоком — полоса подсказки (60 px).
	var room: float = size.y - VICTORY_BOTTOM - VICTORY_TITLE_UP
	var centered: float = VICTORY_TITLE_UP + (room - victory_height(font)) * 0.5
	return maxf(victory_low(), centered)


## Прежняя строка заголовка победы — у верха: 56 px, на высоком холсте 13 % высоты.
func victory_low() -> float:
	return maxf(56.0, size.y * 0.13)


## Высота блока победы от строки заголовка до кнопки «Остаться» — та же раскладка, что
## рисует _draw_victory. Строка «Новый рекорд звёзд!» считается сразу: блок не прыгает, когда
## она появляется.
func victory_height(font: Font) -> float:
	var w: float = size.x
	var h: float = 34.0 + 30.0
	if stars >= 0:
		h += 22.0 * 2.0 + 44.0 + (22.0 if star_record else 0.0) + 6.0
	var ew: float = minf(EPILOGUE_MAX_W, w - 64.0)
	if _with_postcard(ew):
		ew -= 124.0
	var line_h: float = font.get_height(EPILOGUE_FONT) + 2.0
	for para in epilogue.split("\n", false):
		var ps: Vector2 = font.get_multiline_string_size(para, HORIZONTAL_ALIGNMENT_CENTER, ew, EPILOGUE_FONT)
		h += maxf(ps.y, line_h) + 6.0
	h += 22.0 + float(ceili(float(stats.size()) / 2.0)) * STATS_ROW + 14.0
	if can_stay:
		h += 6.0 + maxf(40.0, STAY_MIN_HIT) + 8.0
	return h


## Три звезды главы: выпадают по одной (0,35 с), под ними — за что каждая.
func _draw_stars(font: Font, a: float, y: float) -> float:
	var size_px: float = 22.0
	# Шаг между звёздами — по самой длинной подписи («без передышек», «быстрее 17:00»):
	# при 96 px соседние подписи наезжали друг на друга.
	var gap: float = minf(150.0, (size.x - 48.0) / 3.0)
	var cx: float = size.x * 0.5
	var labels: Array = [tr("пройдена"), tr("без передышек"), tr("быстрее %d:%02d") % [int(star_par) / 60, int(star_par) % 60]]
	for i in 3:
		var got: bool = i < star_marks.size() and bool(star_marks[i])
		var appear: float = clampf((t - STAR_FIRST - STAR_STEP * float(i)) / STAR_GROW, 0.0, 1.0)
		var pop: float = 1.0 + 0.35 * sin(appear * PI) if got else 1.0
		var c: Vector2 = Vector2(cx + (float(i) - 1.0) * gap, y + size_px)
		var pts: PackedVector2Array = _star_points(c, size_px * pop * (appear if got else 1.0),
				size_px * 0.45 * pop * (appear if got else 1.0))
		# Звезда в первый миг роста — точка: меньше 2 px заливку не триангулировать
		# («Invalid polygon data» в логе), её и так не видно.
		if got and size_px * pop * appear >= 2.0:
			draw_colored_polygon(pts, Color(1.0, 0.84, 0.25, a))
		var outline: PackedVector2Array = pts.duplicate()
		outline.append(pts[0])
		draw_polyline(outline, Color(1.0, 0.9, 0.5, 0.9 * a) if got else Color(0.5, 0.55, 0.65, 0.6 * a), 2.0)
		draw_string(font, Vector2(c.x - gap * 0.5 + 4.0, y + size_px * 2.0 + 16.0), String(labels[i]),
				HORIZONTAL_ALIGNMENT_CENTER, gap - 8.0, 14,
				Color(1.0, 0.92, 0.6, a) if got else Color(0.6, 0.64, 0.72, a))
	y += size_px * 2.0 + 44.0
	if star_record and t > 1.6:
		draw_string(font, Vector2(0, y), tr("Новый рекорд звёзд!"), HORIZONTAL_ALIGNMENT_CENTER, size.x, 16,
				Color(1.0, 0.84, 0.25, a))
		y += 22.0
	return y + 6.0


## Пять лучей: внешний радиус r, внутренний ri, верхний луч смотрит вверх.
func _star_points(c: Vector2, r: float, ri: float) -> PackedVector2Array:
	var pts: PackedVector2Array = PackedVector2Array()
	for k in 10:
		var ang: float = -PI * 0.5 + float(k) * PI / 5.0
		var rr: float = r if k % 2 == 0 else ri
		pts.append(c + Vector2(cos(ang), sin(ang)) * maxf(rr, 0.01))
	return pts


## Кнопка «Остаться на планете» под итогами. Прямоугольник — хитбокс тапа и клика.
func _draw_postcard(at: Vector2, lamps: bool) -> void:
	draw_rect(Rect2(at,Vector2(112,64)),Color("#efdab0"))
	draw_rect(Rect2(at+Vector2(4,4),Vector2(104,56)),Color("#425876"))
	var ridge := PackedVector2Array([at+Vector2(4,38),at+Vector2(28,14),at+Vector2(47,35),
		at+Vector2(64,23),at+Vector2(89,39),at+Vector2(108,27),at+Vector2(108,60),at+Vector2(4,60)])
	draw_colored_polygon(ridge,Color("#dae8e8"))
	draw_rect(Rect2(at+Vector2(73,32),Vector2(23,17)),Color("#9e7262"))
	draw_rect(Rect2(at+Vector2(76,24),Vector2(3,10)),Color("#796367"))
	draw_rect(Rect2(at+Vector2(88,24),Vector2(3,10)),Color("#796367"))
	for i in 3: draw_rect(Rect2(at+Vector2(75+i*7,38),Vector2(4,5)),Color("#ffdb84"))
	for i in 4:
		var p := at+Vector2(13+i*15,49-i*2)
		draw_line(p,p-Vector2(0,8),Color("#735951"),2)
		if lamps: draw_circle(p-Vector2(0,9),3,Color("#f8c861"))
		elif i<3: draw_line(p-Vector2(0,5),p+Vector2(15,-7),Color("#986d54"),3)


## Кнопки победы с выбором: «Остаться на планете» и рядом «Ещё раз» (#1492), по центру.
func _draw_stay(font: Font, a: float, y: float) -> float:
	var fs: int = 22
	var stay_label: String = tr("Остаться на планете")
	var again_label: String = tr("Ещё раз")
	var bh: float = maxf(40.0, STAY_MIN_HIT)
	var sw: float = maxf(font.get_string_size(stay_label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 48.0, STAY_MIN_HIT)
	var aw: float = maxf(font.get_string_size(again_label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 48.0, STAY_MIN_HIT)
	var bx: float = (size.x - sw - STAY_GAP - aw) * 0.5
	stay_rect = Rect2(bx, y, sw, bh)
	again_rect = Rect2(bx + sw + STAY_GAP, y, aw, bh)
	_draw_button(font, stay_rect, stay_label, fs, Color(0.40, 1.0, 0.78, a), Color(0.06, 0.14, 0.12, 0.92 * a))
	_draw_button(font, again_rect, again_label, fs, Color(0.82, 0.86, 0.95, a), Color(0.07, 0.08, 0.12, 0.92 * a))
	return y + bh + 8.0


func _draw_button(font: Font, r: Rect2, label: String, fs: int, ink: Color, back: Color) -> void:
	draw_rect(r, back)
	draw_rect(r, ink, false, 2.0)
	draw_string(font, Vector2(r.position.x, r.position.y + (r.size.y - font.get_height(fs)) * 0.5 + font.get_ascent(fs)),
			label, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, fs, ink)


## Точка в хитбоксе кнопки. Прямоугольник уже не уже текста и не уже пальца.
func _stay_hit(pos: Vector2) -> bool:
	return stay_rect.size.x > 0.0 and stay_rect.has_point(pos)


func _draw_prompt(font: Font, a: float, y: float) -> void:
	var blink: float = 0.55 + 0.45 * sin(t * 4.0)
	var line: String = tr("[R] — новая попытка")
	if can_next:
		line = tr("[N] — следующая глава   [R] — заново")
	elif can_stay:
		line = tr("[C] — остаться на планете   [R] — новая попытка")
	# Геймпад: A — первое предложенное, Y — заново (_input).
	if GamePad.active and not UI.touch_on:
		line = tr("[A] — новая попытка")
		if can_next:
			line = tr("[A] — следующая глава   [Y] — заново")
		elif can_stay:
			line = tr("[A] — остаться на планете   [Y] — новая попытка")
	# На телефоне клавиш нет: тап по экрану делает то же (_on_pointer).
	if UI.touch_on:
		line = tr("Тапни — новая попытка")
		if can_next:
			line = tr("Тапни — следующая глава")
		elif can_stay:
			line = ""   # две кнопки говорят сами за себя, тап мимо ничего не делает (#1492)
	draw_string(font, Vector2(0, y), line,
			HORIZONTAL_ALIGNMENT_CENTER, size.x, 22, Color(1.0, 0.95, 0.7, a * blink))


# ------------------------------------------------- СЕТЬ (ADR-002 § 4.7, MP-I #94)
## Смерть в сети: экран не закрывает мир — камера идёт за живым товарищем (NetCoop,
## A/D — следующий), сверху «ПЕРЕДЫШКА», добрые слова и отсчёт до пробуждения. Время забега не
## двигается. delay < 0 — --hardcore: зритель до конца забега. Вайп (погибли все)
## меняет отсчёт на одиночный (Balance.RESPAWN_DELAY) — тем же вызовом.

## Экран смерти в сети (показан, пока герой мёртв).
var net_death: bool = false
## Ник товарища, за которым идёт камера ("" — живых нет).
var net_watch: String = ""
## Зритель до конца забега (--hardcore в сети).
var net_spectator: bool = false
## Погибла вся команда — отсчёт одиночный; ночью часы уйдут к рассвету.
var net_wipe: bool = false


## Показать (или обновить отсчёт, если экран уже открыт) смерть в сети.
func show_net_death(p_epitaph: String, delay: float, wipe: bool = false) -> void:
	if not (visible and net_death):
		show_end(REST_TITLE, p_epitaph, REST_COLOR, [])
		net_death = true
		fit()
	net_spectator = delay < 0.0
	net_wipe = wipe
	respawn_delay = -1.0 if net_spectator else t + delay
	queue_redraw()


## Секунд до капсулы (−1 — зритель или экран не про смерть в сети).
func net_respawn_left() -> float:
	if not net_death or net_spectator:
		return -1.0
	return maxf(0.0, respawn_delay - t)


func _draw_net_death(a: float) -> void:
	var font: Font = ThemeDB.fallback_font
	var w: float = size.x
	draw_rect(Rect2(0, 0, w, 120.0), Color(0.02, 0.02, 0.05, 0.62 * a))
	draw_rect(Rect2(0, size.y - 64.0, w, 64.0), Color(0.02, 0.02, 0.05, 0.62 * a))
	draw_string(font, Vector2(0, 52), tr(title), HORIZONTAL_ALIGNMENT_CENTER, w, 40,
			Color(color.r, color.g, color.b, a))
	draw_string(font, Vector2(0, 84), subtitle, HORIZONTAL_ALIGNMENT_CENTER, w, 17, Color(0.85, 0.9, 1.0, a))
	var eyes: String = tr("Глазами: %s · A/D — следующий") % net_watch if net_watch != "" else tr("Рядом никого нет")
	draw_string(font, Vector2(0, 108), eyes, HORIZONTAL_ALIGNMENT_CENTER, w, 14, Color(0.7, 0.85, 1.0, a))
	var line: String
	if net_spectator:
		line = tr("Хардкор: ты — зритель до конца забега.")
	elif net_wipe and Game.is_night():
		line = tr("Вся команда выбилась из сил. Проснётесь через %d с — к рассвету…") % ceili(net_respawn_left())
	else:
		line = tr("Котик проснётся через %d с…") % ceili(net_respawn_left())
	draw_string(font, Vector2(0, size.y - 26.0), line, HORIZONTAL_ALIGNMENT_CENTER, w, 20,
			Color(1.0, 0.95, 0.7, a))
