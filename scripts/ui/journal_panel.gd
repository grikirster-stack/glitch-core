class_name JournalPanel
extends Control
## Журнал (клавиша J; ADR-001, § 4.9): дневник Первой семёрки — котиков, которые
## первыми пришли на луг: кто есть кто, главы дневника, записки из шкатулок теней и
## полученные чертежи (#169). Вкладка «Тетрадь схем» — готовые схемы на лучах
## (SchemeBook, docs/logic.md).
##
## Тексты — из `Lore` (детерминированы сидом мира), что прочитано и найдено —
## из `Tech` (`read_chapters`, `fragments`). Неоткрытая глава видна строкой «▒▒▒».
## Котик с двойником в списке ничем не выделен: кто это — рассказывают главы.
## Чертёж — иконка предмета и короткое имя (DB.item_name), без рецепта и
## без строки «N из M». Список берётся из Game.blueprints.
##
## Открытая панель блокирует ввод в мир так же, как инвентарь (`UI.blocking()`).

const W: float = 820.0
const H: float = 520.0
## Сколько строк главы помещается над полоской чертежей.
const CHAPTER_LINES: int = 7
## Заглушка вместо названия непрочитанной главы.
const LOCKED: String = "▒▒▒"
const CREW_ROW: float = 24.0
## Ширина клички с позывным в списке; правее — роль (до 8 букв).
const CREW_NAME_W: float = 184.0
const CHAPTER_ROW: float = 20.0
const TEXT_X: float = 296.0
const TEXT_W: float = 508.0
## Полоска полученных чертежей под текстом главы: иконка и короткое имя.
const BP_ICON: float = 28.0
const BP_ROW: float = 36.0

## Выбранная глава (номер 0..8) или -1 — ничего не прочитано.
var selected: int = -1
## Сдвиг списка записок (колесо мыши над правым нижним блоком).
var frag_scroll: int = 0
## Остаток сенсорной прокрутки до следующей записки, px (#81).
var _drag_acc: float = 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false


## Открыть журнал на последней прочитанной главе.
func open() -> void:
	selected = -1
	if not Tech.read_chapters.is_empty():
		selected = int(Tech.read_chapters[Tech.read_chapters.size() - 1])
	frag_scroll = 0
	visible = true
	queue_redraw()


func close() -> void:
	visible = false


## Строка главы в списке: название, если глава прочитана, иначе «▒▒▒».
func chapter_label(i: int) -> String:
	if Tech.is_chapter_read(i):
		return "%d. %s" % [i + 1, Lore.chapter_title(i)]
	return "%d. %s" % [i + 1, LOCKED]


func _panel_pos() -> Vector2:
	return Vector2((size.x - W) * 0.5, (size.y - H) * 0.5)


func _chapter_rect(i: int) -> Rect2:
	return Rect2(_panel_pos() + Vector2(16, 258 + i * CHAPTER_ROW), Vector2(260, CHAPTER_ROW - 2))


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if not mb.pressed:
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			frag_scroll = maxi(0, frag_scroll - 1)
			queue_redraw()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			frag_scroll = mini(frag_scroll + 1, maxi(0, Tech.fragments.size() - 1))
			queue_redraw()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			_click(mb.position)
	elif event is InputEventMouseMotion:
		queue_redraw()
	elif event is InputEventScreenDrag:
		# Палец листает записки, как колесо: 24 px — одна записка (#81).
		_drag_acc += (event as InputEventScreenDrag).relative.y
		while absf(_drag_acc) >= 24.0:
			var step: int = -1 if _drag_acc > 0.0 else 1
			_drag_acc -= 24.0 * float(-step)
			frag_scroll = clampi(frag_scroll + step, 0, maxi(0, Tech.fragments.size() - 1))
		queue_redraw()


## «✕» — закрыть (на телефоне J и Esc под рукой нет).
func _close_rect() -> Rect2:
	return Rect2(_panel_pos() + Vector2(W - 38.0, 8.0), Vector2(30.0, 30.0))


## Вкладка «Тетрадь схем» (N; на телефоне — отсюда): готовые схемы на лучах.
func _schemes_rect() -> Rect2:
	return Rect2(_panel_pos() + Vector2(W - 200.0, 8.0), Vector2(152.0, 30.0))


func _click(pos: Vector2) -> void:
	if _close_rect().has_point(pos):
		close()
		return
	if _schemes_rect().has_point(pos):
		UI.toggle_schemes()
		return
	for i in Lore.chapter_count():
		if _chapter_rect(i).has_point(pos) and Tech.is_chapter_read(i):
			selected = i
			queue_redraw()
			return


func _draw() -> void:
	var o: Vector2 = _panel_pos()
	var font: Font = ThemeDB.fallback_font
	draw_rect(Rect2(o, Vector2(W, H)), Color(0.06, 0.07, 0.09, 0.95))
	draw_rect(Rect2(o, Vector2(W, H)), Color(0.75, 0.68, 0.45, 0.8), false, 2.0)
	draw_string(font, o + Vector2(16, 26), "ДНЕВНИК %s" % Lore.CREW_NAME_GEN.to_upper(),
			HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["body"], Color(0.95, 0.9, 0.72))
	draw_string(font, o + Vector2(16, 26), "глав %d/%d · записок %d" % [Tech.read_chapters.size(),
			Lore.chapter_count(), Tech.fragments.size()], HORIZONTAL_ALIGNMENT_RIGHT, W - 232, UI.FONT["small"],
			Color(0.65, 0.65, 0.58))
	var sr: Rect2 = _schemes_rect()
	draw_rect(sr, Color(0.12, 0.12, 0.10))
	draw_rect(sr, Color(0.75, 0.68, 0.45, 0.8), false, 1.0)
	draw_string(font, sr.position + Vector2(0, 21), "Тетрадь схем ›", HORIZONTAL_ALIGNMENT_CENTER, sr.size.x,
			UI.FONT["small"], Color(0.95, 0.9, 0.72))
	var cr: Rect2 = _close_rect()
	draw_rect(cr, Color(0.12, 0.12, 0.10))
	draw_rect(cr, Color(0.75, 0.68, 0.45, 0.8), false, 1.0)
	draw_line(cr.position + Vector2(9, 9), cr.end - Vector2(9, 9), Color(0.95, 0.9, 0.72), 2.0)
	draw_line(Vector2(cr.end.x - 9, cr.position.y + 9), Vector2(cr.position.x + 9, cr.end.y - 9),
			Color(0.95, 0.9, 0.72), 2.0)
	_draw_crew(o, font)
	_draw_chapters(o, font)
	_draw_text(o, font)
	_draw_blueprints(o, font)
	_draw_fragments(o, font)
	draw_string(font, o + Vector2(16, H - 10),
			"Тап по главе — читать   палец — листать записки   × — закрыть" if UI.touch_on
			else "ЛКМ по главе — читать   колесо — листать записки   J/ESC — закрыть",
			HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["small"], Color(0.7, 0.72, 0.78, 0.9))


func _draw_crew(o: Vector2, font: Font) -> void:
	draw_string(font, o + Vector2(16, 56), "КТО ЕСТЬ КТО", HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["small"], Color(0.85, 0.8, 0.6))
	var y: float = o.y + 64
	for c in Lore.crew:
		# Слева кличка и позывной, справа роль: в 260 px влезают без наезда (полное имя с
		# фамилией и роль с позывным не влезали). Фамилия — в подписи главы справа.
		draw_string(font, Vector2(o.x + 16, y + 14), "%s «%s»" % [String(c["name"]), String(c["callsign"])],
				HORIZONTAL_ALIGNMENT_LEFT, CREW_NAME_W, UI.FONT["small"], Color(0.9, 0.92, 0.95))
		draw_string(font, Vector2(o.x + 16, y + 14), String(c["role"]),
				HORIZONTAL_ALIGNMENT_RIGHT, 260, UI.FONT["small"], Color(0.6, 0.63, 0.7))
		y += CREW_ROW


func _draw_chapters(o: Vector2, font: Font) -> void:
	draw_string(font, o + Vector2(16, 250), "ГЛАВЫ", HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["small"], Color(0.85, 0.8, 0.6))
	var mp: Vector2 = get_local_mouse_position()
	for i in Lore.chapter_count():
		var r: Rect2 = _chapter_rect(i)
		var read: bool = Tech.is_chapter_read(i)
		if i == selected:
			draw_rect(r, Color(0.22, 0.2, 0.12, 0.9))
		elif read and r.has_point(mp):
			draw_rect(r, Color(0.14, 0.14, 0.11, 0.9))
		var col: Color = Color(0.92, 0.88, 0.7) if read else Color(0.4, 0.4, 0.42)
		draw_string(font, r.position + Vector2(6, 15), chapter_label(i), HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 8, UI.FONT["small"], col)


func _draw_text(o: Vector2, font: Font) -> void:
	var x: float = o.x + TEXT_X
	draw_line(Vector2(x - 10, o.y + 44), Vector2(x - 10, o.y + H - 24), Color(1, 1, 1, 0.1), 1.0)
	if selected < 0:
		draw_string(font, Vector2(x, o.y + 56), "СТРАНИЦ ПОКА НЕТ", HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["small"], Color(0.85, 0.8, 0.6))
		draw_multiline_string(font, Vector2(x, o.y + 80),
				"Семеро котиков первыми пришли на этот луг и оставили тебе дневник. Его главы хранят терминалы: два у лагеря и семь в старых мастерских под землёй. Держи E у терминала — прочитаешь главу.",
				HORIZONTAL_ALIGNMENT_LEFT, TEXT_W, UI.FONT["small"], 4, Color(0.62, 0.65, 0.72))
		return
	draw_string(font, Vector2(x, o.y + 56), "Глава %d. %s" % [selected + 1, Lore.chapter_title(selected)],
			HORIZONTAL_ALIGNMENT_LEFT, TEXT_W, UI.FONT["body"], Color(0.95, 0.9, 0.72))
	var author: Dictionary = Lore.chapter_author(selected)
	var meta: String = Lore.chapter_place(selected)
	if not author.is_empty():
		meta = "%s, %s · %s" % [String(author["full"]), String(author["role"]), meta]
	draw_string(font, Vector2(x, o.y + 74), meta, HORIZONTAL_ALIGNMENT_LEFT, TEXT_W, UI.FONT["small"], Color(0.6, 0.62, 0.68))
	# До семи строк: глава дневника (до ~410 знаков) помещается целиком, а седьмая строка
	# кончается выше полоски чертежей (o.y + 232). При пяти строках длинные главы обрывались.
	draw_multiline_string(font, Vector2(x, o.y + 98), Lore.chapter(selected), HORIZONTAL_ALIGNMENT_LEFT,
			TEXT_W, UI.FONT["small"], CHAPTER_LINES, Color(0.85, 0.87, 0.9))


## Прямоугольник чертежа i в полоске (для кадра и клика-подсказки).
func blueprint_rect(i: int) -> Rect2:
	var o: Vector2 = _panel_pos()
	return Rect2(Vector2(o.x + TEXT_X, o.y + 252 + i * BP_ROW), Vector2(TEXT_W, BP_ROW - 4.0))


## Подпись чертежа: короткое имя предмета, без «чертёж» и без «…».
func blueprint_caption(i: int) -> String:
	if i < 0 or i >= Game.blueprints.size():
		return ""
	return Game.blueprint_label(Game.blueprints[i])


func _draw_blueprints(o: Vector2, font: Font) -> void:
	var x: float = o.x + TEXT_X
	var top: float = o.y + 240
	draw_line(Vector2(x, top - 8), Vector2(o.x + W - 16, top - 8), Color(1, 1, 1, 0.1), 1.0)
	draw_string(font, Vector2(x, top + 6), "ЧЕРТЕЖИ", HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["small"], Color(0.85, 0.8, 0.6))
	if Game.blueprints.is_empty():
		draw_string(font, Vector2(x, top + 26), "Читай терминалы (держи E) — они дают чертежи.", HORIZONTAL_ALIGNMENT_LEFT,
				TEXT_W, UI.FONT["small"], Color(0.5, 0.52, 0.56))
		return
	for i in Game.blueprints.size():
		var r: Rect2 = blueprint_rect(i)
		if r.end.y > o.y + 372:
			break
		draw_rect(r, Color(0.12, 0.13, 0.1, 0.9))
		draw_rect(r, Color(0.75, 0.68, 0.45, 0.55), false, 1.0)
		var id: int = int(IDs.I.get(Game.blueprints[i], -1))
		var tex: ImageTexture = DB.item_texture(id) if id >= 0 else null
		if tex:
			draw_texture_rect(tex, Rect2(r.position + Vector2(4, 2), Vector2(BP_ICON, BP_ICON)), false)
		var cap: String = blueprint_caption(i)
		draw_string(font, r.position + Vector2(BP_ICON + 12, 22), cap, HORIZONTAL_ALIGNMENT_LEFT,
				r.size.x - BP_ICON - 20, UI.FONT["body"], Color(0.95, 0.93, 0.82))


func _draw_fragments(o: Vector2, font: Font) -> void:
	var x: float = o.x + TEXT_X
	var top: float = o.y + 380
	draw_line(Vector2(x, top - 14), Vector2(o.x + W - 16, top - 14), Color(1, 1, 1, 0.1), 1.0)
	draw_string(font, Vector2(x, top), "ЗАПИСКИ", HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["small"], Color(0.85, 0.8, 0.6))
	if Tech.fragments.is_empty():
		draw_string(font, Vector2(x, top + 22), "Записок пока нет: они лежат в шкатулках теней.", HORIZONTAL_ALIGNMENT_LEFT, TEXT_W, UI.FONT["small"],
				Color(0.5, 0.52, 0.56))
		return
	# Свежие — сверху; колесо листает вглубь.
	var y: float = top + 20
	var i: int = Tech.fragments.size() - 1 - frag_scroll
	# Записка занимает до двух строк (38 px): третья начиналась у самого низа и наезжала
	# второй строкой на подсказку клавиш. Показываем только те, что помещаются целиком.
	while i >= 0 and y <= o.y + H - 56.0:
		draw_multiline_string(font, Vector2(x, y), "— " + String(Tech.fragments[i]), HORIZONTAL_ALIGNMENT_LEFT,
				TEXT_W, UI.FONT["small"], 2, Color(0.75, 0.77, 0.8))
		y += 38
		i -= 1
