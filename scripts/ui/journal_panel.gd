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
## Письма семёрки из чужих краёв (ADR-039, SevenLetters) — второй список на месте глав: заголовок «ГЛАВЫ»
## становится двумя вкладками, когда найден первый кусочек. Письмо — листок: чего не хватает, видно.
## Чертёж — иконка предмета и короткое имя (DB.item_name), без рецепта и
## без строки «N из M». Список берётся из Game.blueprints.
##
## Окно занимает весь экран (UI.place_window). Пять блоков — главы, текст главы, записки,
## чертежи, кто есть кто — раскладываются под экран: лёжа тремя колонками, стоя — одной.
##
## Вторая страница — «Находки» (кнопка в шапке): сетка всех предметов игры и карточка
## выбранного. Что побывало в рюкзаке героя — с иконкой, именем, строкой «что это и зачем»,
## «где взять» и «нужен для» (ItemNotes); остальное — тёмный силуэт, «???» и подсказка, где
## искать. Так у ребёнка есть и справочник, и коллекция: «найдено 24 из 86».
##
## Третья страница — «Хозяйство»: доска всех потоков (FarmBoard). Итог смены — сколько рыбок
## пришло и ушло — и строки разделов: работники, копилки, прилавок, почта, рыба, черви. Слева
## у строки значок: «?» — там нужна лапа хозяина. Страницы переключают вкладки в шапке.
##
## Четвёртая страница — «Мир»: хроника этого мира (Chronicle). Карточка мира — название,
## смена, сосед и чем он занят, кто сейчас в мире — и записи смен: кто тут играл, что починил и
## построил сосед, рейсы котолёта, рекорды. Её же открывает E у таблички соседа.
## Открытая панель блокирует ввод в мир так же, как инвентарь (`UI.blocking()`).

## Наименьшая раскладка: ПК, телефон лёжа (ниже — зато крупнее), экран стоя.
const MIN_DESK: Vector2 = Vector2(880, 500)
const MIN_WIDE: Vector2 = Vector2(880, 400)
const MIN_TALL: Vector2 = Vector2(520, 800)
## Шире и выше окно не растягивается — излишек уходит в поля.
const MAX_COLS: Vector2 = Vector2(1200, 760)
const MAX_TALL: Vector2 = Vector2(640, 1400)
## Сколько строк главы помещается в наименьшем окне (длину глав под это держит lore_test).
const CHAPTER_LINES: int = 7
## Заглушка вместо названия непрочитанной главы.
const LOCKED: String = "▒▒▒"
const CREW_ROW: float = 22.0
## Ширина клички с позывным в списке; правее — роль (до 8 букв).
const CREW_NAME_W: float = 174.0
## Высота заголовка блока («ГЛАВЫ», «ЗАПИСКИ»…).
const HEAD: float = 22.0
## Вкладки «ГЛАВЫ» и «ПИСЬМА» на месте заголовка: пальцу — выше, а строки списка — на пиксель ниже, чтобы
## девять глав по-прежнему помещались в окно телефона лёжа.
const HEAD_TABS_TOUCH: float = 35.0
const ROW_TABS_TOUCH: float = 31.0
## Колонки раскладки лёжа: слева главы, справа чертежи, текст — посередине.
const COL_LEFT: float = 250.0
const COL_RIGHT: float = 240.0
const COL_GAP: float = 22.0
## Чертёж в списке: иконка и короткое имя.
const BP_ICON: float = 28.0
const BP_ROW: float = 36.0
const BP_ROW_MIN: float = 30.0
## Записка занимает до двух-трёх строк.
const NOTE_H: float = 38.0

const C_HEAD: Color = Color(0.85, 0.8, 0.6)
const C_GOLD: Color = Color(0.95, 0.9, 0.72)
const C_FRAME: Color = Color(0.75, 0.68, 0.45, 0.8)
## Кусочек письма на листке: поля вокруг текста и щель, пока письмо не сложено. Приписка двойника — своим
## цветом: он тень.
const PIECE_PAD: float = 8.0
const PIECE_GAP: float = 6.0
const C_TWIN: Color = Color("#C9A8F5")

## Страницы журнала: дневник Первой семёрки и «Находки» — все предметы, что уже побывали
## в рюкзаке, со строкой «что это и зачем» и «где взять» (ItemNotes).
const PAGE_DIARY: String = "diary"
const PAGE_FINDS: String = "finds"
## «Хозяйство» — доска всех потоков хозяйства героя (FarmBoard, docs/workers.md § 8).
const PAGE_FARM: String = "farm"
## «Мир» — хроника этого мира (Chronicle): кто тут играл, что починил и построил сосед,
## рейсы и рекорды. Её же открывает E у таблички соседа.
const PAGE_WORLD: String = "world"
const PAGES: Array[String] = [PAGE_DIARY, PAGE_FINDS, PAGE_FARM, PAGE_WORLD]
# i18n: таблица — подпись вкладки переводит шапка (_draw_header)
const PAGE_TABS: Dictionary = {PAGE_DIARY: "Дневник", PAGE_FINDS: "Находки", PAGE_FARM: "Хозяйство", PAGE_WORLD: "Мир"}
## Страница «Мир»: в окне лёжа карточка мира стоит колонкой слева такой ширины.
const WORLD_SIDE_W: float = 292.0
## Зазор между записями хроники и как часто открытая страница сверяется с миром, с.
const WORLD_GAP: float = 10.0
const WORLD_REFRESH: float = 0.5
## Фразы записи стоят под её заголовком с таким отступом.
const WORLD_INDENT: float = 14.0
## Доска хозяйства: в низком окне (телефон лёжа) итог смены стоит колонкой слева такой ширины.
const FARM_SIDE_W: float = 292.0
## Ниже этой высоты под шапкой итог уходит влево, а не наверх.
const FARM_SIDE_BELOW: float = 430.0
## Колонка строк не уже этого — иначе разделы идут одной колонкой.
const FARM_COL_MIN: float = 500.0
## Строки доски не нажимают — высота одна и у мыши, и у пальца: на телефоне важнее, чтобы
## на экран влезло больше строк.
const FARM_ROW: float = 28.0
const FARM_HEAD: float = 26.0
## Непрокручиваемая полоска мест; только в пробе и только на странице хозяйства.
const FARM_RIVALS_H: float = 36.0
const FARM_RIVAL_W: float = 148.0
const FARM_RIVAL_TOGGLE_W: float = 176.0
const FARM_PRACTICE_TOGGLE_W: float = 136.0
const FARM_RIVALS_MIN_W: float = 2.0 * FARM_RIVAL_W + 6.0
## Звёзды хозяйства в итоге: пиксельная звезда 9×9 и шаг между ними.
const FARM_STAR_STEP: float = 12.0
const C_STAR: Color = Color("#FFD24A")
const C_STAR_OFF: Color = Color(0.28, 0.28, 0.33)
## Слева в строке: значок (18 px), иконка (16 px) и поля.
const FARM_TEXT_X: float = 48.0
## Книга товаров (FarmBoard._book): значки товаров и краёв рядами под строкой — сторона значка
## и шаг между ними, px. Значок края (Biomes.draw_mark, 9 px) — вдвое крупнее, 18 px.
const FARM_STRIP_ICON: float = 16.0
const FARM_STRIP_STEP: float = 20.0
## Раз в столько секунд открытый журнал перечитывает хозяйство.
const FARM_REFRESH: float = 0.5
## Закрытый журнал — раз в столько секунд: значку на кнопке журнала хватает.
const FARM_REFRESH_HIDDEN: float = 2.0
const C_FARM_OK: Color = Color("#5CC870")
const C_FARM_ASK: Color = Color("#FFB24A")
const C_FARM_SLEEP: Color = Color("#8FB4F0")
const C_FARM_IDLE: Color = Color(0.5, 0.53, 0.6)
## Клетка сетки находок: у пальца крупнее.
const FIND_CELL: float = 44.0
const FIND_CELL_TOUCH: float = 54.0
## Иконка в карточке предмета: 16 px × 3.
const FIND_ICON: float = 48.0
## Раздел карточки с шагами ItemNotes.howto и цвет шагов.
const HOWTO_HEAD: String = "КАК ПОЛЬЗОВАТЬСЯ"   # i18n: таблица
const C_HOWTO: Color = Color(0.86, 0.92, 0.8)
## Зазор между строками карточки и пометкой «листай» под ними.
const CARD_NOTE_GAP: float = 4.0
## Гербарий света (Herbarium) в карточке ростка и лепестков: полоска из восьми цветков — значок
## 16 px × 2 и зазор между значками; строка карточки с полоской помечена этим видом.
const HERB_ICON: float = 32.0
const HERB_GAP: float = 6.0
const ROW_HERBARIUM: String = "herbarium"
## Птичий альбом (BirdAlbum) в карточке пера ночной птицы: полоска птиц всех краёв — в клетках
## того же размера, что у гербария.
const ROW_BIRDS: String = "birds"
## Книга рецептов (RecipeAlbum) в карточках котла и мышиного зелья: полоска всех краёв —
## в клетках того же размера.
const ROW_RECIPES: String = "recipes"

## Какая страница открыта. Журнал помнит её до конца игры.
var page: String = PAGE_DIARY
## Выбранный предмет «Находок» (id) или -1 — первый найденный.
var finds_sel: int = -1
## На сколько рядов сетка находок пролистана.
var finds_scroll: int = 0
## На сколько строк пролистана карточка предмета. Листается только та, что не влезла: у
## вещей с шагами «как пользоваться» (ItemNotes.HOWTO) карточка длиннее окна на телефоне.
var finds_card_scroll: int = 0
## Для какого предмета эта прокрутка: выбрали другой — карточка снова с начала.
var _card_for: int = -1
var _cell: float = FIND_CELL
var _cols: int = 1
var _grid_rows: int = 1

## Доска хозяйства (FarmBoard.build) — как её прочли в последний раз.
var board: Dictionary = {}
## На сколько строк доска пролистана.
var farm_scroll: int = 0
## Строки доски по порядку: {"kind": "head" | "row" | "hint", "h", "row" | "title", "note", "lines"}.
var _farm_lines: Array = []
var _farm_cols: int = 1
## Итог стоит колонкой слева (низкое окно), а не над строками.
var _farm_side: bool = false
var _farm_t: float = 0.0

## Страница «Мир»: на сколько записей хроника пролистана (новые — сверху).
var world_scroll: int = 0
## Записи хроники для рисунка, новые первыми: {"head", "head_lines", "rows": [[фраза, строк], …], "h"}.
var _world_recs: Array = []
## Какую правку хроники (Chronicle.rev) страница уже разложила и какой была карточка мира.
var _world_rev: int = -1
var _world_card: Array = []
var _world_t: float = 0.0
## Учебная проба у Пушка: подтверждение живёт только в открытой карточке.
var _truce_confirm: bool = false
var _truce_pressed: String = ""
var _fair_pressed: Dictionary = {}
var _truce_card: Dictionary = {}
var _truce_buttons: Array[Dictionary] = []
## Для чего посчитаны _world_recs: правка хроники, ширина места, имя соседа, видны ли названия.
## Карточка мира меняется чаще хроники (сосед пошёл, вернулся) — записи при этом не пересчитываются.
var _world_recs_key: Array = []

## Выбранная строка: глава (0..8) или письмо (SevenLetters.FIRST_PAGE + край); -1 — ничего не прочитано.
var selected: int = -1
## В списке слева — письма, а не главы.
var show_letters: bool = false
## Сдвиг списка записок (колесо мыши; палец — над записками и текстом).
var frag_scroll: int = 0
## Сдвиг списка чертежей (колесо и палец над ним), когда все не помещаются.
var bp_scroll: int = 0
## Остаток сенсорной прокрутки до следующей строки, px (#81).
var _drag_acc: float = 0.0
## Кадр физики, на котором окно открыли (UI.open_guard).
var _opened_frame: int = -100000

## Раскладка: прямоугольник окна и блоков (экранные координаты окна).
var _pr: Rect2 = Rect2(Vector2.ZERO, MIN_DESK)
var _tall: bool = false
var _blk: Dictionary = {}
var _row_ch: float = 24.0
var _head_ch: float = HEAD
var _bp_row: float = BP_ROW
var _bp_cols: int = 1
var _bp_rows: int = 0
var _lay_key: Array = []
## Есть ли внизу строка-подсказка: письмо на телефоне лёжа занимает и её место.
var _foot: bool = true


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false


## Наименьший размер окна для места room (px холста): по нему UI подбирает коэффициент.
static func min_size(room: Vector2, touch: bool) -> Vector2:
	if room.y > room.x * 1.1:
		return MIN_TALL
	return MIN_WIDE if touch else MIN_DESK


## Открыть журнал на последней прочитанной странице — главе или письме.
func open() -> void:
	selected = -1
	show_letters = false
	if not Tech.read_chapters.is_empty():
		selected = _row_of(int(Tech.read_chapters.back()))
		show_letters = selected >= SevenLetters.FIRST_PAGE
	frag_scroll = 0
	bp_scroll = 0
	farm_scroll = 0
	world_scroll = 0
	_truce_confirm = false
	_truce_pressed = ""
	_lay_key = []   # страница «Мир» раскладывается по хронике: с прошлого открытия она могла вырасти
	_opened_frame = Engine.get_physics_frames()
	visible = true
	refresh_board()
	queue_redraw()


## Хозяйство меняется, пока журнал открыт: работник дошёл, покупатель пришёл. Закрытый
## журнал перечитывает его реже — ради значка заторов на кнопке журнала (телефон).
func _process(delta: float) -> void:
	_farm_t += delta
	if _farm_t >= (FARM_REFRESH if visible else FARM_REFRESH_HIDDEN):
		_farm_t = 0.0
		refresh_board()
	# Страница «Мир»: хроника или карточка мира изменились — разложить заново.
	if visible and page == PAGE_WORLD:
		_world_t += delta
		if _world_t >= WORLD_REFRESH:
			_world_t = 0.0
			if _truce_confirm and (not Game.yard_truce_near() or not Game.yard_truce.can_prank()):
				_truce_confirm = false
			if Chronicle.rev != _world_rev or world_card() != _world_card or world_truce_card() != _truce_card:
				_lay_key = []
				queue_redraw()


## Перечитать хозяйство героя (и перерисовать, если что-то изменилось).
func refresh_board() -> void:
	var fresh: Dictionary = FarmBoard.build(UI.player)
	if fresh.hash() == board.hash():
		return
	board = fresh
	_lay_key = []
	queue_redraw()


func close() -> void:
	_truce_confirm = false
	_truce_pressed = ""
	visible = false


## Строка главы в списке: название, если глава прочитана, иначе «▒▒▒».
func chapter_label(i: int) -> String:
	if Tech.is_chapter_read(i):
		return "%d. %s" % [i + 1, Lore.chapter_title(i)]
	return "%d. %s" % [i + 1, LOCKED]


## Строка письма land: край и сколько кусочков найдено. Не начато — только край.
func letter_label(land: int) -> String:
	var got: int = Tech.letter_parts(land)
	var place: String = Tr.s(Biomes.name_of(SevenLetters.LANDS[land]))
	return "%s · %d/%d" % [place, got, SevenLetters.PARTS] if got > 0 else "%s · %s" % [place, LOCKED]


## Строка списка для страницы p (Tech.read_chapters): кусочки одного письма — одна строка.
func _row_of(p: int) -> int:
	var land: int = SevenLetters.land_of(p)
	return p if land < 0 else SevenLetters.FIRST_PAGE + land


## Переключить список: главы или письма. Выбрано то, что в нём прочитали последним.
func show_list(letters: bool) -> void:
	show_letters = letters
	selected = -1
	for k in range(Tech.read_chapters.size() - 1, -1, -1):
		var row: int = _row_of(int(Tech.read_chapters[k]))
		if (row >= SevenLetters.FIRST_PAGE) == letters:
			selected = row
			break
	queue_redraw()


## Строк в списке слева.
func _list_size() -> int:
	return SevenLetters.LANDS.size() if show_letters else Lore.chapter_count()


## Можно ли открыть строку i списка: глава прочитана, у письма есть хоть один кусочек.
func _row_open(i: int) -> bool:
	return Tech.letter_parts(i) > 0 if show_letters else Tech.is_chapter_read(i)


# ---------------------------------------------------------------- РАСКЛАДКА

## Разложить блоки под нынешний экран. Считается заново, когда сменились размер окна,
## способ управления, выбранная глава или число чертежей.
func _layout() -> void:
	var key: Array = [size, scale.x * UI.ui_scale, UI.touch_on, selected, Game.blueprints.size(), page, finds_sel,
			Tech.read_chapters.size(), show_letters]
	if key == _lay_key:
		return
	_lay_key = key
	var touch: bool = UI.touch_on
	var room: Vector2 = UI.window_room().size
	_tall = room.y > room.x * 1.1
	_pr = UI.window_rect(self, MAX_TALL if _tall else MAX_COLS)
	_pr.size = _pr.size.max(min_size(room, touch))
	var o: Vector2 = _pr.position
	var top: float = o.y + (58.0 if touch else 46.0)
	var bottom: float = o.y + _pr.size.y - 28.0
	_foot = true
	if page == PAGE_FINDS:
		_layout_finds(top, bottom)
		return
	if page == PAGE_FARM:
		_layout_farm(top, bottom)
		return
	if page == PAGE_WORLD:
		_layout_world(top, bottom)
		return
	_row_ch = 32.0 if touch else 24.0
	_head_ch = HEAD
	if touch and Tech.has_letters():
		_row_ch = ROW_TABS_TOUCH
		_head_ch = HEAD_TABS_TOUCH
	var ch_h: float = _head_ch + Lore.chapter_count() * _row_ch
	var crew_h: float = HEAD + Lore.crew.size() * CREW_ROW
	_blk = {}
	if _tall:
		# Одной колонкой: главы, текст, записки, чертежи в два столбца, кто есть кто.
		var x: float = o.x + 16.0
		var w: float = _pr.size.x - 32.0
		_bp_cols = 2
		var bp_h: float = HEAD + maxf(1.0, ceilf(Game.blueprints.size() / 2.0)) * BP_ROW
		_blk["chapters"] = Rect2(x, top, w, ch_h)
		var y: float = top + ch_h + 14.0
		var text_h: float = minf(_text_need(w), 46.0 + 14.0 * _line_h())
		_blk["text"] = Rect2(x, y, w, text_h)
		y += text_h + 14.0
		# Записки получают всё, что осталось между текстом и нижними блоками.
		var tail: float = bp_h + 14.0 + crew_h
		var notes_h: float = clampf(bottom - y - tail - 14.0, HEAD + NOTE_H, HEAD + 6.0 * NOTE_H)
		_blk["notes"] = Rect2(x, y, w, notes_h)
		y += notes_h + 14.0
		_blk["bp"] = Rect2(x, y, w, minf(bp_h, maxf(HEAD + BP_ROW, bottom - y - crew_h - 14.0)))
		y += float((_blk["bp"] as Rect2).size.y) + 14.0
		if y + crew_h <= bottom + 1.0:
			_blk["crew"] = Rect2(x, y, w, crew_h)
	else:
		_bp_cols = 1
		var h: float = bottom - top
		# Низкое окно телефона: боковые колонки уже — тексту главы нужно больше строк.
		var roomy: bool = h >= crew_h + 10.0 + ch_h
		var c1: float = COL_LEFT if roomy else COL_LEFT - 22.0
		var c3: float = COL_RIGHT if roomy else COL_RIGHT - 12.0
		var col1: Rect2 = Rect2(o.x + 16.0, top, c1, h)
		var col3: Rect2 = Rect2(o.x + _pr.size.x - 16.0 - c3, top, c3, h)
		var x2: float = col1.end.x + COL_GAP
		var col2: Rect2 = Rect2(x2, top, col3.position.x - COL_GAP - x2, h)
		if roomy:
			# Высоты хватает (ПК): слева кто есть кто и главы, справа — все чертежи.
			_blk["crew"] = Rect2(col1.position, Vector2(c1, crew_h))
			_blk["chapters"] = Rect2(col1.position + Vector2(0, crew_h + 10.0), Vector2(c1, ch_h))
			_blk["bp"] = col3
		else:
			# Главы — вся левая колонка, справа кто есть кто и чертежи.
			_blk["chapters"] = Rect2(col1.position, Vector2(c1, ch_h))
			_blk["crew"] = Rect2(col3.position, Vector2(c3, crew_h))
			_blk["bp"] = Rect2(col3.position + Vector2(0, crew_h + 10.0), Vector2(c3, h - crew_h - 10.0))
			if selected >= SevenLetters.FIRST_PAGE:
				# Письмо с подписью и припиской двойника в среднюю колонку не помещалось и уходило за край
				# окна: ему — всё место справа, до самого низа.
				_foot = false
				h += 16.0
				col2.size = Vector2(col3.end.x - x2, h)
				_blk.erase("crew")
				_blk["bp"] = Rect2()
		# Текст главы — целиком, сколько ему нужно; записки — всё, что осталось под ним.
		var text_h2: float = minf(_text_need(col2.size.x), h)
		_blk["text"] = Rect2(col2.position, Vector2(col2.size.x, text_h2))
		_blk["notes"] = Rect2(col2.position + Vector2(0, text_h2 + 12.0), Vector2(col2.size.x, maxf(0.0, h - text_h2 - 12.0)))
	# Чертежи: строка пониже, если так помещаются все; иначе список листается.
	var bp: Rect2 = _blk["bp"]
	var n: int = int(ceil(float(Game.blueprints.size()) / float(_bp_cols)))
	_bp_row = BP_ROW
	if n > 0 and HEAD + n * BP_ROW > bp.size.y:
		_bp_row = clampf(floorf((bp.size.y - HEAD) / float(n)), BP_ROW_MIN, BP_ROW)
	_bp_rows = maxi(1, int(floor((bp.size.y - HEAD) / _bp_row)))
	if n > _bp_rows:
		_bp_rows = maxi(1, int(floor((bp.size.y - HEAD - 18.0) / _bp_row)))   # строка «ещё N»
	bp_scroll = clampi(bp_scroll, 0, _bp_max_scroll())


## «Находки»: сетка предметов и карточка выбранного. Лёжа — сетка слева, карточка справа;
## стоя — сетка сверху, карточка под ней. Сетка листается рядами, если все не помещаются.
func _layout_finds(top: float, bottom: float) -> void:
	var o: Vector2 = _pr.position
	var n: int = ItemNotes.collection().size()
	_cell = FIND_CELL_TOUCH if UI.touch_on else FIND_CELL
	_blk = {}
	var x: float = o.x + 16.0
	var w: float = _pr.size.x - 32.0
	var h: float = bottom - top
	if _tall:
		_cols = maxi(1, int(floor(w / _cell)))
		var need: int = int(ceil(float(n) / float(_cols)))
		_grid_rows = clampi(int(floor(h * 0.56 / _cell)), 1, need)
		_blk["grid"] = Rect2(x, top, float(_cols) * _cell, float(_grid_rows) * _cell)
		var cy: float = top + float(_grid_rows) * _cell + 26.0
		_blk["card"] = Rect2(x, cy, w, maxf(0.0, bottom - cy))
	else:
		var grid_w: float = floorf(w * 0.56)
		_cols = maxi(1, int(floor(grid_w / _cell)))
		var need2: int = int(ceil(float(n) / float(_cols)))
		# Под сеткой — строка «ещё N — листай», когда ряды не помещаются.
		_grid_rows = maxi(1, int(floor(h / _cell)))
		if need2 > _grid_rows:
			_grid_rows = maxi(1, int(floor((h - 20.0) / _cell)))
		_grid_rows = mini(_grid_rows, need2)
		_blk["grid"] = Rect2(x, top, float(_cols) * _cell, float(_grid_rows) * _cell)
		var cx: float = x + float(_cols) * _cell + COL_GAP
		_blk["card"] = Rect2(cx, top, o.x + _pr.size.x - 16.0 - cx, h)
	finds_scroll = clampi(finds_scroll, 0, _finds_max_scroll())


## Рюкзак героя, по которому видно, что уже найдено (null — героя нет).
func _finds_inv():
	var p = UI.player
	return p.inv if p != null and is_instance_valid(p) else null


## Побывал ли предмет в рюкзаке.
func find_seen(id: int) -> bool:
	var inv = _finds_inv()
	return inv != null and bool(inv.has_seen(id))


## Сколько предметов найдено.
func finds_count() -> int:
	var n: int = 0
	for id in ItemNotes.collection():
		if find_seen(int(id)):
			n += 1
	return n


## Предмет, который показывает карточка: выбранный, иначе первый найденный, иначе первый.
func find_shown() -> int:
	var all: Array = ItemNotes.collection()
	if all.has(finds_sel):
		return finds_sel
	for id in all:
		if find_seen(int(id)):
			return int(id)
	return int(all[0]) if not all.is_empty() else -1


func _finds_max_scroll() -> int:
	var need: int = int(ceil(float(ItemNotes.collection().size()) / float(maxi(1, _cols))))
	return maxi(0, need - _grid_rows)


## Клетка сетки для предмета с номером k в списке находок; пролистана за край — пустая.
func find_rect(k: int) -> Rect2:
	var g: Rect2 = _block("grid")
	var row: int = int(k / _cols) - finds_scroll
	if row < 0 or row >= _grid_rows:
		return Rect2()
	return Rect2(g.position + Vector2(float(k % _cols) * _cell, float(row) * _cell), Vector2(_cell - 4.0, _cell - 4.0))


## Открыть страницу: «Находки» — на предмете id (−1 — как были), «Хозяйство» или дневник.
func show_page(p_page: String, id: int = -1) -> void:
	page = p_page if PAGES.has(p_page) else PAGE_DIARY
	_truce_confirm = false
	_truce_pressed = ""
	_lay_key = []
	if page == PAGE_FARM:
		refresh_board()
	if page == PAGE_WORLD:
		world_scroll = 0
	if page == PAGE_FINDS and id >= 0:
		finds_sel = id
		var k: int = ItemNotes.collection().find(id)
		_layout()
		if k >= 0:
			var row: int = int(k / _cols)
			if row < finds_scroll:
				finds_scroll = row
			elif row >= finds_scroll + _grid_rows:
				finds_scroll = row - _grid_rows + 1
			finds_scroll = clampi(finds_scroll, 0, _finds_max_scroll())
	queue_redraw()


func _line_h() -> float:
	return ThemeDB.fallback_font.get_height(UI.FONT["small"])


## Высота блока текста для выбранной главы при ширине w: заголовок, подпись и строки.
func _text_need(w: float) -> float:
	if selected >= SevenLetters.FIRST_PAGE:
		var tall: float = 46.0
		for piece in letter_pieces(selected - SevenLetters.FIRST_PAGE, w):
			tall += float(piece["h"]) + float(piece["gap"])
		return tall + 6.0
	var lines: int = CHAPTER_LINES
	if selected >= 0:
		var hgt: float = ThemeDB.fallback_font.get_multiline_string_size(HUD.device_words(Lore.chapter(selected)),
				HORIZONTAL_ALIGNMENT_LEFT, w, UI.FONT["small"]).y
		lines = maxi(3, int(ceil(hgt / _line_h() - 0.05)))
	return 46.0 + float(lines) * _line_h() + 6.0


func _panel_pos() -> Vector2:
	_layout()
	return _pr.position


func _panel_size() -> Vector2:
	_layout()
	return _pr.size


func _block(name: String) -> Rect2:
	_layout()
	return _blk.get(name, Rect2())


## Письмо land сверху вниз при ширине листка w: {"kind", "text", "lines", "h", "gap"}. kind — "piece"
## (кусочек), "hole" (его ещё нет: в первом пустом месте сказано, где искать) или, у сложенного письма, "sign"
## (подпись) и "twin" (приписка двойника). У сложенного письма щелей между кусочками нет.
func letter_pieces(land: int, w: float) -> Array:
	var out: Array = []
	var done: bool = Tech.letter_done(land)
	var told: bool = false
	for part in SevenLetters.PARTS:
		if Tech.is_chapter_read(SevenLetters.page(land, part)):
			out.append(_piece("piece", Lore.letter_part(land, part), w - 2.0 * PIECE_PAD, 2.0 * PIECE_PAD, 0.0 if done else PIECE_GAP))
			continue
		var place: String = Tr.s(Biomes.name_of(SevenLetters.LANDS[land]))
		out.append(_piece("hole", LOCKED if told else tr("Этот кусочек — в терминале края «%s»: у лагеря или в старой мастерской под землёй.") % place,
				w - 2.0 * PIECE_PAD, 2.0 * PIECE_PAD, PIECE_GAP))
		told = true
	if done:
		out.append(_piece("sign", Lore.letter_sign(land), w, 8.0, 0.0))
		if Lore.letter_twin(land) != "":
			out.append(_piece("twin", Lore.letter_twin(land), w, 4.0, 0.0))
	return out


func _piece(kind: String, said: String, w: float, pad: float, gap: float) -> Dictionary:
	said = HUD.device_words(said)
	var lines: int = _wrap_lines(said, w)
	return {"kind": kind, "text": said, "lines": lines, "h": float(lines) * _line_h() + pad, "gap": gap}


func _chapter_rect(i: int) -> Rect2:
	var r: Rect2 = _block("chapters")
	return Rect2(r.position + Vector2(0, _head_ch + i * _row_ch), Vector2(r.size.x, _row_ch - 2.0))


## Вкладка списка: слева «ГЛАВЫ», справа «ПИСЬМА». Писем ещё нет — и вкладок нет.
func list_tab_rect(letters: bool) -> Rect2:
	if not Tech.has_letters():
		return Rect2()
	var r: Rect2 = _block("chapters")
	var w: float = floorf((r.size.x - 6.0) * 0.5)
	return Rect2(r.position + Vector2(w + 6.0 if letters else 0.0, 0.0), Vector2(w, _head_ch - 4.0))


func _bp_max_scroll() -> int:
	var n: int = int(ceil(float(Game.blueprints.size()) / float(_bp_cols)))
	return maxi(0, n - _bp_rows)


## Прямоугольник чертежа i (для кадра и клика-подсказки); прокручен за край — пустой.
func blueprint_rect(i: int) -> Rect2:
	var r: Rect2 = _block("bp")
	var row: int = int(i / _bp_cols) - bp_scroll
	if row < 0 or row >= _bp_rows or not r.has_area():
		return Rect2()
	var cw: float = floorf((r.size.x - (_bp_cols - 1) * 8.0) / float(_bp_cols))
	return Rect2(r.position + Vector2((i % _bp_cols) * (cw + 8.0), HEAD + row * _bp_row), Vector2(cw, _bp_row - 4.0))


## «✕» — закрыть (на телефоне J и Esc под рукой нет). У пальца кнопки крупнее.
func _close_rect() -> Rect2:
	var s: Vector2 = Vector2(48.0, 44.0) if UI.touch_on else Vector2(30.0, 30.0)
	return Rect2(_panel_pos() + Vector2(_panel_size().x - 12.0 - s.x, 7.0), s)


## Узкое окно (экран стоя): кнопка тетради — короткая, «Схемы ›», вкладкам нужно место.
func _schemes_short() -> bool:
	return _panel_size().x < 760.0


## Кнопка «Тетрадь схем» (N; на телефоне — отсюда): готовые схемы на лучах.
func _schemes_rect() -> Rect2:
	var s: Vector2 = Vector2(176.0, 44.0) if UI.touch_on else Vector2(152.0, 30.0)
	if _schemes_short():
		s.x = 100.0 if UI.touch_on else 88.0
	return Rect2(Vector2(_close_rect().position.x - 8.0 - s.x, _close_rect().position.y), s)


## Вкладка страницы в шапке: «Дневник», «Находки», «Хозяйство», «Мир» — слева направо.
func tab_rect(p_page: String) -> Rect2:
	var i: int = PAGES.find(p_page)
	if i < 0:
		return Rect2()
	var x0: float = _panel_pos().x + 12.0
	var room: float = _schemes_rect().position.x - 10.0 - x0
	var gap: float = 6.0
	var w: float = minf(124.0 if UI.touch_on else 108.0, floorf((room - gap * float(PAGES.size() - 1)) / float(PAGES.size())))
	var close: Rect2 = _close_rect()
	return Rect2(Vector2(x0 + float(i) * (w + gap), close.position.y), Vector2(w, close.size.y))


# ---------------------------------------------------------------- ВВОД

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if not mb.pressed:
			if mb.button_index == MOUSE_BUTTON_LEFT:
				_release(mb.position)
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_scroll_at(mb.position, -1)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_scroll_at(mb.position, 1)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			_press_at = Vector2.INF
			_truce_pressed = ""
			if mb.device == InputEvent.DEVICE_ID_EMULATION and UI.open_guard(_opened_frame):
				return
			_press_at = mb.position
			_press_dragged = false
			_drag_acc = 0.0
			_fair_pressed = farm_row_at(mb.position).get("action", {}) if page == PAGE_FARM else {}
			_click(mb.position)
			if visible and page == PAGE_WORLD:
				_truce_pressed = _world_truce_at(mb.position)
	elif event is InputEventMouseMotion:
		queue_redraw()
	elif event is InputEventScreenDrag:
		# Палец листает, как колесо: 24 px — одна строка (#81).
		var drag: InputEventScreenDrag = event
		_drag_acc += drag.relative.y
		if absf(_drag_acc) > TAP_SLOP or (_press_at != Vector2.INF and drag.position.distance_to(_press_at) > TAP_SLOP):
			_press_dragged = true
		while absf(_drag_acc) >= 24.0:
			var step: int = -1 if _drag_acc > 0.0 else 1
			_drag_acc -= 24.0 * float(-step)
			_scroll_at(drag.position, step)


## Где нажали (INF — нажатие не наше: журнал открылся этим же тапом) и листали ли с тех пор.
var _press_at: Vector2 = Vector2.INF
var _press_dragged: bool = false
## Отпустили не дальше стольких px от места нажатия — это тап, а не жест.
const TAP_SLOP: float = 12.0


## Тап, а не начало прокрутки: для записи в ярмарку оба касания должны быть внутри кнопки.
func _release(pos: Vector2) -> void:
	var pressed_at: Vector2 = _press_at
	var tapped: bool = pressed_at != Vector2.INF and not _press_dragged and pos.distance_to(pressed_at) <= TAP_SLOP
	var action: Dictionary = _fair_pressed
	_fair_pressed = {}
	var truce_pressed: String = _truce_pressed
	_press_at = Vector2.INF
	_truce_pressed = ""
	if not tapped or not visible:
		return
	if page == PAGE_WORLD:
		if truce_pressed != "" and truce_pressed == _world_truce_at(pos):
			_run_truce_action(truce_pressed)
		return
	if page != PAGE_FARM:
		return
	var toggle: Rect2 = _block("rivalry_toggle")
	if toggle.has_point(pos) or toggle.has_point(pressed_at):
		if toggle.has_point(pos) and toggle.has_point(pressed_at):
			farm_scroll = 0
			if Game.fair.available():
				_fair_action({"act": Game.NeighborFair.Act.JOIN})   # выхода нет (ADR-034, «Ярмарка — правило мира»)
			elif Game.set_rivalry_enabled(not Game.rivalry_enabled):
				refresh_board()
		return
	if not action.is_empty():
		if action == farm_row_at(pos).get("action", {}):
			_fair_action(action)
		return
	var practice: Rect2 = _block("rivalry_practice")
	if practice.has_point(pos) or practice.has_point(pressed_at):
		if practice.has_point(pos) and practice.has_point(pressed_at) \
				and Game.set_rivalry_practice_enabled(not Game.rivalry.practice.enabled):
			farm_scroll = 0
			refresh_board()
		return
	_farm_tap(pos)


func _fair_action(action: Dictionary) -> void:
	if action.has("teach"):
		_teach_action(int(action["teach"]))
	elif action.has("feast"):
		_feast_action()
	elif Net.is_client():
		InvOps.send(NetCodec.InvOp.FAIR, action, _fair_reply)
	else:
		var reply: Dictionary = Game.fair.command(UI.player, int(action["act"]), int(action.get("target", 0)))
		_fair_reply(reply["ok"], reply["text"])


## Учёба работника (Workers.teach): клетку команда не смотрит — работника находят по имени.
func _teach_action(arg: int) -> void:
	if Net.is_client():
		InvOps.send(NetCodec.InvOp.NEURON, {"cell": 0, "act": Workplace.ACT_TEACH, "arg": arg}, _fair_reply)
	else:
		var reply: Dictionary = Workers.teach(UI.player, arg)
		_fair_reply(bool(reply["ok"]), String(reply["text"]))


## Праздник двора (YardFeast): удался — журнал закрывается, чтобы было видно салют.
func _feast_action() -> void:
	if Net.is_client():
		InvOps.send(NetCodec.InvOp.NEURON, {"cell": 0, "act": YardFeast.ACT_FEAST, "arg": 0}, _feast_reply)
	else:
		var reply: Dictionary = YardFeast.hold(UI.player)
		_feast_reply(bool(reply["ok"]), String(reply["text"]))


func _feast_reply(ok: bool, message: String) -> void:
	_fair_reply(ok, message)
	if ok and visible:
		close()


func _fair_reply(_ok: bool, message: String) -> void:
	if message != "" and is_instance_valid(UI.player):
		UI.player.tell(message, Color(1.0, 0.85, 0.6))
	refresh_board()


## Тап по строке постройки: журнал закрывается, а карточка «Сейчас» ведёт к этой постройке —
## что с ней и стрелка у края экрана с числом шагов. Строка «?» — как зов (HUD.lead_to_call,
## «Зовёт: …»), остальные — «Дорога: …» (HUD.lead_to_row): раньше дорогу показывали только
## строки «?». Заголовки, подсказки и строка без места (копилки ещё нет) дороги не показывают.
func _farm_tap(pos: Vector2) -> void:
	var row: Dictionary = farm_row_at(pos)
	if row.is_empty() or (row["cell"] as Vector2i).x < 0:
		return
	var hud = UI.hud
	if hud == null or not is_instance_valid(hud):
		return
	var led: bool = hud.lead_to_call(FarmBoard.call_key(row)) if int(row["mark"]) == FarmBoard.Mark.ASK \
			else hud.lead_to_row(row)
	if led:
		close()


## Строка постройки под точкой pos ({} — там заголовок раздела, подсказка или пусто).
func farm_row_at(pos: Vector2) -> Dictionary:
	if page != PAGE_FARM:
		return {}
	for p in farm_placed():
		if (p["rect"] as Rect2).has_point(pos):
			var line: Dictionary = _farm_lines[int(p["i"])]
			return line["row"] if String(line["kind"]) == "row" else {}
	return {}


## Прокрутка: над чертежами — их список, в остальном окне — записки. В «Находках» — сетка,
## в «Хозяйстве» — строки доски.
func _scroll_at(pos: Vector2, step: int) -> void:
	if page == PAGE_FINDS:
		_layout()
		# Над карточкой, которая не влезла целиком, листается она, в остальном окне — сетка.
		var card: Dictionary = find_card(find_shown())
		if int(card["max"]) > 0 and _block("card").has_point(pos):
			finds_card_scroll = clampi(finds_card_scroll + step, 0, int(card["max"]))
		else:
			finds_scroll = clampi(finds_scroll + step, 0, _finds_max_scroll())
		queue_redraw()
		return
	if page == PAGE_FARM:
		_layout()
		farm_scroll = clampi(farm_scroll + step, 0, farm_max_scroll())
		queue_redraw()
		return
	if page == PAGE_WORLD:
		_layout()
		world_scroll = clampi(world_scroll + step, 0, world_max_scroll())
		queue_redraw()
		return
	if _block("bp").has_point(pos) and _bp_max_scroll() > 0:
		bp_scroll = clampi(bp_scroll + step, 0, _bp_max_scroll())
	else:
		frag_scroll = clampi(frag_scroll + step, 0, maxi(0, Tech.fragments.size() - 1))
	queue_redraw()


func _click(pos: Vector2) -> void:
	if _close_rect().has_point(pos):
		close()
		return
	if _schemes_rect().has_point(pos):
		UI.toggle_schemes()
		return
	for p_page in PAGES:
		if tab_rect(p_page).has_point(pos):
			show_page(p_page)
			return
	if page == PAGE_FARM or page == PAGE_WORLD:
		return
	if page == PAGE_FINDS:
		var all: Array = ItemNotes.collection()
		for k in all.size():
			if find_rect(k).has_point(pos):
				finds_sel = int(all[k])
				queue_redraw()
				return
		return
	for letters in [false, true]:
		if list_tab_rect(letters).has_point(pos):
			show_list(letters)
			return
	for i in _list_size():
		if _chapter_rect(i).has_point(pos) and _row_open(i):
			selected = SevenLetters.FIRST_PAGE + i if show_letters else i
			queue_redraw()
			return


# ---------------------------------------------------------------- РИСУНОК

func _draw() -> void:
	_layout()
	var o: Vector2 = _pr.position
	var font: Font = ThemeDB.fallback_font
	# Окно на весь экран: мир за ним гаснет, чтобы узкие поля по краям не отвлекали.
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.03, 0.05, 0.6))
	draw_rect(_pr, Color(0.06, 0.07, 0.09, 1.0))
	draw_rect(_pr, C_FRAME, false, 2.0)
	_draw_header(font)
	match page:
		PAGE_FINDS:
			_draw_finds(font)
		PAGE_FARM:
			_draw_farm(font)
		PAGE_WORLD:
			_draw_world(font)
		_:
			_draw_crew(font)
			_draw_chapters(font)
			_draw_text(font)
			_draw_blueprints(font)
			_draw_fragments(font)
	if _foot:
		draw_string(font, o + Vector2(16, _pr.size.y - 10), footer_text(page, UI.touch_on), HORIZONTAL_ALIGNMENT_LEFT,
				_pr.size.x - 32.0, UI.FONT["small"], Color(0.7, 0.72, 0.78, 0.9))


## Подвал страницы p_page: что делает клик или тап, как листать и закрыть. touch — экран телефона.
static func footer_text(p_page: String, touch: bool) -> String:
	match p_page:
		PAGE_FINDS:
			return Tr.s("Тап по предмету — что это и где взять   палец — листать") if touch \
					else Tr.s("ЛКМ по предмету — что это и где взять   колесо — листать   J / Esc — закрыть")
		PAGE_FARM:
			return Tr.s("Тап по строке — покажу дорогу   палец — листать   × — закрыть") if touch \
					else Tr.s("ЛКМ по строке — покажу дорогу   колесо — листать   J / Esc — закрыть")
		PAGE_WORLD:
			return Tr.s("Новые записи — сверху   палец — листать   × — закрыть") if touch \
					else Tr.s("Новые записи — сверху   колесо — листать   J / Esc — закрыть")
	return Tr.s("Тап по главе — читать   палец — листать записки   × — закрыть") if touch \
			else Tr.s("ЛКМ по главе — читать   колесо — листать записки   J / Esc — закрыть")


## Подпись вкладки страницы p_page на языке игрока.
static func tab_label(p_page: String) -> String:
	return Tr.s(String(PAGE_TABS.get(p_page, "")))


## Кнопка тетради схем в шапке: в узком окне — короткая.
static func schemes_label(short: bool) -> String:
	return Tr.s("Схемы ›") if short else Tr.s("Тетрадь схем ›")


## Шапка дневника: «ДНЕВНИК ПЕРВОЙ СЕМЁРКИ».
static func diary_title() -> String:
	# TRANSLATORS: шапка дневника; %s — «Первой семёрки» (родительный падеж) заглавными: «ДНЕВНИК ПЕРВОЙ СЕМЁРКИ»
	return Tr.s("ДНЕВНИК %s") % Tr.upper(Tr.s(Lore.CREW_NAME_GEN))


## Строка под списком, что не влез: «▼ ещё N — листай», а долистали до конца — «▲ листай вверх».
static func scroll_note(hidden: int) -> String:
	return Tr.s("▼ ещё %d — листай") % hidden if hidden > 0 else Tr.s("▲ листай вверх")


## Легенда значков доски «Хозяйства»: [значок, подпись].
static func legend_marks() -> Array:
	# i18n: таблица — подпись значка переводит строка ниже
	var marks: Array = [[FarmBoard.Mark.OK, "работает"], [FarmBoard.Mark.IDLE, "ждёт своего часа"],
			[FarmBoard.Mark.SLEEP, "спит"], [FarmBoard.Mark.ASK, "нужна твоя лапа"]]
	var out: Array = []
	for m in marks:
		out.append([m[0], Tr.s(String(m[1]))])
	return out


## Счёт страницы для шапки: главы и записки, находки, заторы хозяйства.
func header_stats() -> String:
	match page:
		PAGE_FINDS:
			return tr("найдено %d из %d") % [finds_count(), ItemNotes.collection().size()]
		PAGE_FARM:
			if bool(board.get("empty", true)):
				return ""
			var asks: int = int(board.get("asks", 0))
			return tr("нужна лапа: %d") % asks if asks > 0 else tr("заторов нет")
		PAGE_WORLD:
			return tr("день %d") % Game.day_number
	if Tech.has_letters():
		return Tr.f("глав {chapters}/{all} · писем {letters}/{lands}", {"chapters": Tech.chapters_read(),
				"all": Lore.chapter_count(), "letters": Tech.letters_done(), "lands": SevenLetters.LANDS.size()})
	return tr("глав %d/%d · записок %d") % [Tech.chapters_read(), Lore.chapter_count(), Tech.fragments.size()]


## Шапка: вкладки страниц, название дневника и счёт (если есть место), «Тетрадь схем», «✕».
func _draw_header(font: Font) -> void:
	var mp: Vector2 = get_local_mouse_position()
	var last: Rect2 = Rect2()
	for p_page in PAGES:
		var t: Rect2 = tab_rect(p_page)
		last = t
		var on: bool = p_page == page
		draw_rect(t, Color(0.24, 0.21, 0.12) if on else (Color(0.16, 0.16, 0.13) if t.has_point(mp) else Color(0.12, 0.12, 0.10)))
		draw_rect(t, C_GOLD if on else C_FRAME, false, 2.0 if on else 1.0)
		draw_string(font, t.position + Vector2(0, floorf(t.size.y * 0.5) + 6.0), tab_label(p_page),
				HORIZONTAL_ALIGNMENT_CENTER, t.size.x, UI.FONT["small"], C_GOLD if on else Color(0.8, 0.76, 0.6))
		# На вкладке хозяйства — точка, пока где-то нужна лапа хозяина.
		if p_page == PAGE_FARM and not on and int(board.get("asks", 0)) > 0:
			draw_rect(Rect2(t.end.x - 12.0, t.position.y + 5.0, 7.0, 7.0), C_FARM_ASK)
	var sr: Rect2 = _schemes_rect()
	# Между вкладками и кнопками: название дневника и счёт страницы — что помещается.
	var x0: float = last.end.x + 16.0
	var room: float = sr.position.x - 12.0 - x0
	var base_y: float = last.position.y + floorf(last.size.y * 0.5) + 6.0
	var stats: String = header_stats()
	var stats_w: float = font.get_string_size(stats, HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["small"]).x
	var title: String = diary_title() if page == PAGE_DIARY else ""
	var title_w: float = font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["body"]).x
	if stats != "" and stats_w <= room:
		draw_string(font, Vector2(x0, base_y), stats, HORIZONTAL_ALIGNMENT_RIGHT, room, UI.FONT["small"],
				C_FARM_ASK if page == PAGE_FARM and int(board.get("asks", 0)) > 0 else Color(0.65, 0.65, 0.58))
		room -= stats_w + 16.0
	if title != "" and title_w <= room:
		draw_string(font, Vector2(x0, base_y), title, HORIZONTAL_ALIGNMENT_LEFT, room, UI.FONT["body"], C_GOLD)
	draw_rect(sr, Color(0.12, 0.12, 0.10))
	draw_rect(sr, C_FRAME, false, 1.0)
	draw_string(font, sr.position + Vector2(0, floorf(sr.size.y * 0.5) + 6.0), schemes_label(_schemes_short()),
			HORIZONTAL_ALIGNMENT_CENTER, sr.size.x, UI.FONT["small"], C_GOLD)
	var cr: Rect2 = _close_rect()
	draw_rect(cr, Color(0.12, 0.12, 0.10))
	draw_rect(cr, C_FRAME, false, 1.0)
	var cc: Vector2 = cr.get_center()
	draw_line(cc - Vector2(7, 7), cc + Vector2(7, 7), C_GOLD, 2.0)
	draw_line(cc + Vector2(7, -7), cc + Vector2(-7, 7), C_GOLD, 2.0)


# ---------------------------------------------------------------- ХОЗЯЙСТВО

## Цвет строки итога по её тону (FarmBoard.build → "summary").
func _tone(tone: String) -> Color:
	match tone:
		"gold":
			return C_GOLD
		"dim":
			return Color(0.62, 0.65, 0.72)
		"ok":
			return C_FARM_OK
		"ask":
			return C_FARM_ASK
	return Color(0.9, 0.92, 0.95)


## Сколько строк займёт text при ширине w.
func _wrap_lines(text: String, w: float) -> int:
	var hgt: float = ThemeDB.fallback_font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, w, UI.FONT["small"]).y
	return maxi(1, int(ceil(hgt / _line_h() - 0.05)))


## Строки итога для раскладки: слева (side) — все, сверху — без имён заторов (строки с «?»
## там видно сразу под итогом).
func farm_summary(side: bool) -> Array:
	var all: Array = board.get("summary", [])
	if side:
		return all
	var out: Array = []
	for s in all:
		if not String(s[0]).begins_with("? "):
			out.append(s)
	return out


## Сколько строк займёт строка итога s при ширине w (строка звёзд — одна: звёзды и хвост).
func _summary_lines(s: Array, w: float) -> int:
	return 1 if String(s[1]) == "stars" else _wrap_lines(String(s[0]), w)


func _farm_summary_h(w: float) -> float:
	var h: float = 0.0
	for s in farm_summary(false):
		h += float(_summary_lines(s, w)) * _line_h() + 3.0
	return h


## Пиксельная звезда 9×9 с левым верхним углом at.
func _draw_star(at: Vector2, col: Color) -> void:
	var rows: Array = [[4, 1], [4, 1], [3, 3], [0, 9], [1, 7], [2, 5], [2, 5]]
	for y in rows.size():
		draw_rect(Rect2(at.x + float(rows[y][0]), at.y + float(y), float(rows[y][1]), 1.0), col)
	draw_rect(Rect2(at.x + 1.0, at.y + 7.0, 3.0, 1.0), col)
	draw_rect(Rect2(at.x + 5.0, at.y + 7.0, 3.0, 1.0), col)
	draw_rect(Rect2(at.x + 1.0, at.y + 8.0, 1.0, 1.0), col)
	draw_rect(Rect2(at.x + 7.0, at.y + 8.0, 1.0, 1.0), col)


## «Хозяйство»: итог смены и строки разделов. Высокое окно — итог сверху, разделы в две
## колонки, если они широкие; низкое (телефон лёжа) — итог колонкой слева, разделы справа.
func _layout_farm(top: float, bottom: float) -> void:
	var o: Vector2 = _pr.position
	_blk = {}
	var x: float = o.x + 16.0
	var w: float = _pr.size.x - 32.0
	var h: float = bottom - top
	var side: bool = not _tall and h < FARM_SIDE_BELOW
	_farm_side = side
	if side:
		_blk["sum"] = Rect2(x, top, FARM_SIDE_W, h)
		_blk["rows"] = Rect2(x + FARM_SIDE_W + COL_GAP, top, w - FARM_SIDE_W - COL_GAP, h)
	else:
		var sum_h: float = _farm_summary_h(w)
		_blk["sum"] = Rect2(x, top, w, sum_h)
		_blk["rows"] = Rect2(x, top + sum_h + 12.0, w, maxf(0.0, h - sum_h - 12.0))
	var area: Rect2 = _blk["rows"]
	if board.has("rivalry_enabled"):
		var toggle_w: float = minf(FARM_RIVAL_TOGGLE_W, floorf(area.size.x * 0.5))
		var toggle_h: float = 44.0 if UI.touch_on else FARM_RIVALS_H
		var strip_w: float = area.size.x - toggle_w - 8.0
		# Участнику ярмарки кнопка не нужна: выйти с неё нельзя — места в таблице шире.
		if Game.fair.available() and bool(board["rivalry_enabled"]):
			toggle_h = FARM_RIVALS_H
			strip_w = area.size.x
		else:
			_blk["rivalry_toggle"] = Rect2(area.end.x - toggle_w, area.position.y, toggle_w, toggle_h)
		var reserved: float = toggle_h + 6.0
		# До записи — подпись слева от кнопки: что это за ярмарка (_draw_rivalry_toggle). Две строки
		# выше кнопки компьютера — строки доски сдвигаются вниз.
		if not bool(board["rivalry_enabled"]) and Game.fair.available() and strip_w > 0.0:
			var invite_lines: int = mini(2, _wrap_lines(fair_invite(), strip_w))
			var invite_h: float = maxf(toggle_h, float(invite_lines) * _line_h() + 2.0)
			_blk["rivalry_invite"] = Rect2(area.position.x, area.position.y, strip_w, invite_h)
			reserved = maxf(reserved, invite_h + 6.0)
		if board.has("rivalry_practice"):
			var practice_w: float = minf(FARM_PRACTICE_TOGGLE_W, strip_w)
			_blk["rivalry_practice"] = Rect2(area.position.x + strip_w - practice_w, area.position.y, practice_w, toggle_h)
			strip_w -= practice_w + 8.0
		if not (board.get("rivalry", []) as Array).is_empty():
			var strip_y: float = area.position.y + (toggle_h - FARM_RIVALS_H) * 0.5
			if board.has("rivalry_practice") and strip_w < FARM_RIVALS_MIN_W:
				strip_y = area.position.y + reserved
				strip_w = area.size.x
				reserved += FARM_RIVALS_H + 6.0
			_blk["rivals"] = Rect2(area.position.x, strip_y, strip_w, FARM_RIVALS_H)
		area.position.y += reserved
		area.size.y = maxf(0.0, area.size.y - reserved)
		_blk["rows"] = area
	_farm_cols = 2 if area.size.x >= FARM_COL_MIN * 2.0 + COL_GAP else 1
	var col_w: float = floorf((area.size.x - COL_GAP * float(_farm_cols - 1)) / float(_farm_cols))
	# Строки: заголовок раздела, строка постройки (в одну линию или имя над состоянием),
	# подсказка пустого раздела.
	var font: Font = ThemeDB.fallback_font
	var fs: int = UI.FONT["small"]
	var row_h: float = FARM_ROW
	var lh: float = _line_h()
	_farm_lines = []
	for s in board.get("sections", []):
		_farm_lines.append({"kind": "head", "h": FARM_HEAD, "title": String(s["title"]), "note": String(s["note"])})
		for r in s["rows"]:
			if bool(r["hint"]):
				var n: int = _wrap_lines(String(r["text"]), col_w - 8.0)
				_farm_lines.append({"kind": "hint", "h": float(n) * lh + 8.0, "row": r, "lines": n})
				continue
			row_h = 44.0 if r.has("action") else FARM_ROW
			var name_w: float = font.get_string_size(String(r["name"]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var num_w: float = font.get_string_size(String(r["num"]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			# У строки «?» в тексте ещё и место зовущего (FarmBoard.row_text): «← 14 шагов».
			var text_w: float = font.get_string_size(FarmBoard.row_text(r), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var room: float = col_w - FARM_TEXT_X - (num_w + 12.0 if num_w > 0.0 else 0.0) - 4.0
			# Значки книги товаров — рядами под текстом строки.
			var strip_h: float = _strip_h((r.get("strip", []) as Array).size(), col_w)
			if name_w + 12.0 + text_w <= room:
				_farm_lines.append({"kind": "row", "h": row_h + strip_h, "row": r, "lines": 0})
			else:
				# Не влезло в линию: состояние — второй строкой под именем, во всю ширину.
				var n2: int = clampi(_wrap_lines(FarmBoard.row_text(r), col_w - FARM_TEXT_X - 4.0), 1, 3)
				_farm_lines.append({"kind": "row", "h": row_h + float(n2) * lh + strip_h, "row": r, "lines": n2})
	farm_scroll = clampi(farm_scroll, 0, farm_max_scroll())


## Сколько значков книги товаров встаёт в ряд под строкой шириной w.
func _strip_per_row(w: float) -> int:
	return maxi(1, int(floorf((w - FARM_TEXT_X - 4.0 + FARM_STRIP_STEP - FARM_STRIP_ICON) / FARM_STRIP_STEP)))


## Высота рядов значков книги товаров (n значков) под строкой шириной w; 0 — значков нет.
func _strip_h(n: int, w: float) -> float:
	if n <= 0:
		return 0.0
	var per: int = _strip_per_row(w)
	return float((n + per - 1) / per) * FARM_STRIP_STEP + 4.0


## Высота места под строки: если доска не помещается целиком, внизу — строка «ещё N».
func _farm_room_h() -> float:
	var area: Rect2 = _blk.get("rows", Rect2())
	return area.size.y if _farm_fit(0, area.size.y) >= _farm_lines.size() else area.size.y - 20.0


## Сколько строк доски, начиная с from, помещается в колонки высотой h. Заголовок раздела не
## остаётся последним в колонке без своей первой строки.
func _farm_fit(from: int, h: float) -> int:
	return _farm_place(from, h).size()


## Где стоят видимые строки доски: [{"i": номер строки, "rect": Rect2}, …] при прокрутке from.
func _farm_place(from: int, h: float) -> Array:
	var area: Rect2 = _blk.get("rows", Rect2())
	var out: Array = []
	if area.size.x <= 0.0 or h <= 0.0:
		return out
	var col_w: float = floorf((area.size.x - COL_GAP * float(_farm_cols - 1)) / float(_farm_cols))
	var col: int = 0
	var y: float = 0.0
	var i: int = from
	while i < _farm_lines.size() and col < _farm_cols:
		var line: Dictionary = _farm_lines[i]
		var need: float = float(line["h"])
		# Заголовок ставим только вместе с первой строкой раздела.
		if String(line["kind"]) == "head" and i + 1 < _farm_lines.size():
			need += float(_farm_lines[i + 1]["h"])
		if y + need > h + 0.5:
			if y <= 0.0:
				break   # не влезает даже в пустую колонку
			col += 1
			y = 0.0
			continue
		out.append({"i": i, "rect": Rect2(area.position.x + float(col) * (col_w + COL_GAP), area.position.y + y,
				col_w, float(line["h"]))})
		y += float(line["h"])
		i += 1
	return out


## Видимые строки доски при нынешней прокрутке (для рисунка и сценария).
func farm_placed() -> Array:
	_layout()
	return _farm_place(farm_scroll, _farm_room_h())


## Пролистать доску до строки с кнопкой action («teach» — «Научить»): на телефоне она под краем.
func show_farm_row(action: String) -> void:
	farm_scroll = 0
	_layout()
	for scroll in range(farm_max_scroll() + 1):
		farm_scroll = scroll
		for placed in farm_placed():
			var line: Dictionary = _farm_lines[placed["i"]]
			if String(line["kind"]) == "row" and (line["row"] as Dictionary).get("action", {}).has(action):
				queue_redraw()
				return
	farm_scroll = 0


## На сколько строк доску можно пролистать: до тех пор, пока хвост не поместится целиком.
func farm_max_scroll() -> int:
	var n: int = _farm_lines.size()
	var h: float = _farm_room_h()
	for s in n:
		if _farm_fit(s, h) >= n - s:
			return s
	return maxi(0, n - 1)


## Как итог помещается в свой блок: {"x", "y", "w" — где и какой ширины его строки, "shown" —
## сколько строк влезает, "legend" — рисуется ли под ними подпись значков}. Подпись — только
## слева и только когда строкам итога хватает места и с ней.
func farm_summary_fit() -> Dictionary:
	_layout()
	var sum: Rect2 = _blk.get("sum", Rect2())
	var lh: float = _line_h()
	var sx: float = sum.position.x + (10.0 if _farm_side else 0.0)
	var sw: float = sum.size.x - (20.0 if _farm_side else 0.0)
	var sy: float = sum.position.y + (8.0 if _farm_side else 0.0)
	var legend_h: float = 2.0 * lh + 14.0
	var lines: Array = farm_summary(_farm_side)
	var need: float = 0.0
	for s in lines:
		need += float(_summary_lines(s, sw)) * lh + 3.0
	var legend: bool = _farm_side and not bool(board.get("empty", true)) and sy + need + legend_h <= sum.end.y + 2.0
	var y: float = sy
	var shown: int = 0
	for s in lines:
		var n: int = _summary_lines(s, sw)
		if y + float(n) * lh > sum.end.y - (legend_h if legend else 0.0) + 2.0:
			break
		y += float(n) * lh + 3.0
		shown += 1
	return {"x": sx, "y": sy, "w": sw, "shown": shown, "legend": legend, "legend_h": legend_h}


func _draw_farm(font: Font) -> void:
	var fs: int = UI.FONT["small"]
	var lh: float = _line_h()
	var sum: Rect2 = _blk["sum"]
	var area: Rect2 = _blk["rows"]
	# Итог смены: сверху или колонкой слева (тогда — на своей плашке).
	var side: bool = _farm_side
	if side:
		draw_rect(sum, Color(0.09, 0.10, 0.12))
		draw_rect(sum, Color(0.75, 0.68, 0.45, 0.3), false, 1.0)
	var fit: Dictionary = farm_summary_fit()
	var sx: float = float(fit["x"])
	var sw: float = float(fit["w"])
	var sy: float = float(fit["y"])
	var legend: bool = bool(fit["legend"])
	var legend_h: float = float(fit["legend_h"])
	var lines: Array = farm_summary(side)
	for line_i in int(fit["shown"]):
		var s: Array = lines[line_i]
		var n: int = _summary_lines(s, sw)
		if String(s[1]) == "stars":
			# Звёзды хозяйства — рисунком, рядом — сколько сердечек до следующей.
			for k in Farm.STARS_MAX:
				_draw_star(Vector2(sx + float(k) * FARM_STAR_STEP, sy + floorf((lh - 9.0) * 0.5)),
						C_STAR if k < int(board.get("stars", 0)) else C_STAR_OFF)
			var tx: float = sx + float(Farm.STARS_MAX) * FARM_STAR_STEP + 6.0
			draw_string(font, Vector2(tx, sy + lh - 4.0), String(s[0]), HORIZONTAL_ALIGNMENT_LEFT, sw - (tx - sx), fs, C_GOLD)
		else:
			draw_multiline_string(font, Vector2(sx, sy + lh - 4.0), String(s[0]), HORIZONTAL_ALIGNMENT_LEFT, sw, fs, n,
					_tone(String(s[1])))
		sy += float(n) * lh + 3.0
	if legend:
		var ly: float = sum.end.y - legend_h + 4.0
		draw_line(Vector2(sx, ly - 4.0), Vector2(sx + sw, ly - 4.0), Color(1, 1, 1, 0.1), 1.0)
		var marks: Array = legend_marks()
		for k in marks.size():
			var at: Vector2 = Vector2(sx + (0.0 if k % 2 == 0 else floorf(sw * 0.42)), ly + float(k / 2) * (lh + 2.0))
			_draw_farm_mark(font, at + Vector2(9.0, lh * 0.5), int(marks[k][0]))
			draw_string(font, at + Vector2(24.0, lh - 4.0), String(marks[k][1]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
					Color(0.62, 0.65, 0.72))
	_draw_rivalry_toggle(font)
	_draw_rivalry_strip(font)
	if not side and not _farm_lines.is_empty() and not _blk.has("rivalry_toggle"):
		draw_line(Vector2(area.position.x, area.position.y - 6.0), Vector2(area.end.x, area.position.y - 6.0),
				Color(1, 1, 1, 0.1), 1.0)
	var placed: Array = farm_placed()
	for p in placed:
		var line: Dictionary = _farm_lines[int(p["i"])]
		var r: Rect2 = p["rect"]
		match String(line["kind"]):
			"head":
				draw_string(font, r.position + Vector2(0, 20.0), String(line["title"]), HORIZONTAL_ALIGNMENT_LEFT, r.size.x, fs, C_HEAD)
				if String(line["note"]) != "":
					var tw: float = font.get_string_size(String(line["title"]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
					draw_string(font, r.position + Vector2(tw + 10.0, 20.0), String(line["note"]), HORIZONTAL_ALIGNMENT_LEFT,
							r.size.x - tw - 10.0, fs, Color(0.62, 0.65, 0.72))
				draw_line(Vector2(r.position.x, r.end.y - 2.0), Vector2(r.end.x, r.end.y - 2.0), Color(0.75, 0.68, 0.45, 0.25), 1.0)
			"hint":
				draw_multiline_string(font, r.position + Vector2(4.0, lh), String(line["row"]["text"]), HORIZONTAL_ALIGNMENT_LEFT,
						r.size.x - 8.0, fs, int(line["lines"]), Color(0.55, 0.58, 0.64))
			_:
				_draw_farm_row(font, r, line)
	# «Ещё N» считает строки построек, а не заголовки разделов.
	var hidden: int = 0
	for i in range(farm_scroll + placed.size(), _farm_lines.size()):
		if String(_farm_lines[i]["kind"]) != "head":
			hidden += 1
	if farm_max_scroll() > 0:
		var note: String = scroll_note(hidden)
		draw_string(font, Vector2(area.position.x, area.end.y - 4.0), note, HORIZONTAL_ALIGNMENT_LEFT, area.size.x, fs,
				Color(0.6, 0.62, 0.68))


## Кнопка ярмарки и, до записи, подпись к ней; карточка HUD от этого не меняется.
func _draw_rivalry_toggle(font: Font) -> void:
	if not _blk.has("rivalry_toggle"):
		return
	_draw_rivalry_invite(font)
	var label: String = Tr.s("Выключить ярмарку") if bool(board["rivalry_enabled"]) else Tr.s("Включить ярмарку")
	if Game.fair.available() and Game.fair_rule == Game.NeighborFair.Rule.FAIR:
		label = Tr.s("Вступить сейчас")
	_draw_rivalry_button(font, _blk["rivalry_toggle"], label)
	if _blk.has("rivalry_practice"):
		var mode: String = Tr.s("С рекордом") if bool(board["rivalry_practice"]) else Tr.s("Со Снежком")
		_draw_rivalry_button(font, _blk["rivalry_practice"], mode)


## Подпись к «Включить ярмарку» (ADR-034, «Если хочется просто строить»): раньше кнопка была
## единственным словом о ярмарке, без объяснения, что это, — и на наших серверах ярмарку не нашёл
## никто (обзор соперничества, #1516). До двух строк у правого края, вплотную к кнопке.
const FAIR_INVITE: String = "Кто больше рыбок за смену — ты или соседи? Вступают насовсем."   # i18n: таблица
## В мире с ярмаркой (NeighborFair.Rule.FAIR) двор войдёт в неё сам: кнопка — только чтобы раньше.
const FAIR_SOON: String = "Принесёт двор 3 рыбки за смену — войдёт в ярмарку сам."   # i18n: таблица


static func fair_invite() -> String:
	return Tr.s(FAIR_SOON if Game.fair_rule == Game.NeighborFair.Rule.FAIR else FAIR_INVITE)


func _draw_rivalry_invite(font: Font) -> void:
	if not _blk.has("rivalry_invite"):
		return
	var rect: Rect2 = _blk["rivalry_invite"]
	var fs: int = UI.FONT["small"]
	var text: String = fair_invite()
	var lines: int = mini(2, _wrap_lines(text, rect.size.x))
	var top: float = rect.get_center().y - _line_h() * float(lines) * 0.5
	draw_multiline_string(font, Vector2(rect.position.x, top + font.get_ascent(fs)), text, HORIZONTAL_ALIGNMENT_RIGHT,
			rect.size.x, fs, 2, Color(0.62, 0.65, 0.72))


func _draw_rivalry_button(font: Font, rect: Rect2, label: String) -> void:
	var fs: int = UI.FONT["small"]
	var baseline: float = rect.get_center().y + font.get_ascent(fs) - font.get_height(fs) * 0.5
	draw_rect(rect, Color(0.11, 0.13, 0.17))
	draw_rect(rect, Color(0.36, 0.43, 0.51, 0.65), false)
	draw_string(font, Vector2(rect.position.x + 6.0, baseline), label, HORIZONTAL_ALIGNMENT_CENTER,
			rect.size.x - 12.0, fs, Color(0.72, 0.77, 0.84))


## Места в закреплённой полоске слева направо, максимум три кружка.
func rivalry_cards() -> Array[Dictionary]:
	var cards: Array[Dictionary] = []
	var entries: Array = board.get("rivalry", [])
	var count: int = mini(entries.size(), 3)
	if count <= 0 or not _blk.has("rivals"):
		return cards
	var area: Rect2 = _blk["rivals"]
	if Game.fair.available():
		count = mini(count, maxi(1, int(area.size.x / 104.0)))
		entries = entries.duplicate()
		for i in range(count, entries.size()):
			if entries[i]["self"]:
				entries[count - 1] = entries[i]
	var gap: float = 6.0
	var width: float = minf(FARM_RIVAL_W, floorf((area.size.x - gap * float(count - 1)) / float(count)))
	for index in count:
		var pos: Vector2 = area.position + Vector2(float(index) * (width + gap), 0.0)
		cards.append({"entry": entries[index], "rect": Rect2(pos, Vector2(width, FARM_RIVALS_H))})
	return cards


## Цифра и «Ты» не зависят от цвета; полоска — доля потолка очков, не таймер.
func _draw_rivalry_strip(font: Font) -> void:
	var fs: int = UI.FONT["small"]
	for card in rivalry_cards():
		var entry: Dictionary = card["entry"]
		var rect: Rect2 = card["rect"]
		var left: Vector2 = rect.position
		var width: float = rect.size.x
		var own: bool = bool(entry.get("self", false))
		var tone: Color = C_GOLD if own else Color(0.57, 0.67, 0.78)
		draw_rect(rect, Color(0.13, 0.16, 0.21, 0.96))
		if own:
			draw_rect(rect, Color(tone, 0.6), false)
		var center: Vector2 = left + Vector2(16.0, FARM_RIVALS_H * 0.5)
		draw_circle(center, 11.0, tone, true, -1.0, true)
		var place: int = int(entry["place"])
		var number: String = str(place) if place > 0 else "–"
		var number_w: float = font.get_string_size(number, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(font, center + Vector2(-number_w * 0.5, 5.0), number, HORIZONTAL_ALIGNMENT_LEFT,
				-1.0, fs, Color(0.10, 0.13, 0.18))
		var score: int = int(entry["score"])
		var score_label: String = "–" if int(entry.get("count", 1)) == 0 else str(score)
		var score_w: float = font.get_string_size(score_label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var label_avail: float = maxf(1.0, width - 45.0 - score_w)
		draw_string(font, left + Vector2(33.0, 17.0), String(entry["name"]), HORIZONTAL_ALIGNMENT_LEFT,
				label_avail, fs, tone)
		draw_string(font, left + Vector2(width - 8.0 - score_w, 17.0), score_label, HORIZONTAL_ALIGNMENT_LEFT,
				-1.0, fs, tone)
		var bar: Rect2 = Rect2(left + Vector2(33.0, 24.0), Vector2(maxf(0.0, width - 41.0), 4.0))
		draw_rect(bar, Color(0.28, 0.32, 0.38))
		bar.size.x *= clampf(float(score) / float(Game.NeighborFair.MAX_POINTS if Game.fair.available() else FarmRivalry.POND_SCORE_LIMIT), 0.0, 1.0)
		if bar.size.x > 0.0:
			draw_rect(bar, tone)


## Бледность строки постройки вдали от героя клиента (FarmBoard.mark_far): её состояние — каким
## оно было, когда герой стоял рядом.
const FARM_FAR_ALPHA: float = 0.5


## Строка постройки: значок, иконка, имя, состояние и число справа. Строка вдали («far») —
## бледнее: у клиента это вести с прошлого раза.
func _draw_farm_row(font: Font, r: Rect2, line: Dictionary) -> void:
	var fs: int = UI.FONT["small"]
	var row: Dictionary = line["row"]
	var mark: int = int(row["mark"])
	var fade: float = FARM_FAR_ALPHA if bool(row.get("far", false)) else 1.0
	var first_h: float = 44.0 if row.has("action") else FARM_ROW
	var mid: float = r.position.y + floorf(first_h * 0.5)
	# Строка с местом — ещё и кнопка «покажи дорогу» (_farm_tap): под курсором она ярче.
	var hot: bool = not UI.touch_on and (row.has("action") or (row["cell"] as Vector2i).x >= 0) and r.has_point(get_local_mouse_position())
	if row.has("action"):
		draw_rect(r.grow(-2.0), Color(0.25, 0.63, 0.58, 0.36 if hot else 0.2))
		draw_rect(r.grow(-2.0), Color(0.38, 0.74, 0.66, 0.6), false)
	elif mark == FarmBoard.Mark.ASK:
		draw_rect(Rect2(r.position.x, r.position.y + 1.0, r.size.x, r.size.y - 2.0),
				Color(1.0, 0.7, 0.3, (0.14 if hot else 0.07) * fade))
	elif hot:
		draw_rect(Rect2(r.position.x, r.position.y + 1.0, r.size.x, r.size.y - 2.0), Color(1.0, 1.0, 1.0, 0.06))
	_draw_farm_mark(font, Vector2(r.position.x + 9.0, mid), mark, fade)
	var tex: ImageTexture = DB.item_texture(int(row["icon"])) if int(row["icon"]) >= 0 else null
	if tex != null:
		draw_texture_rect(tex, Rect2(r.position.x + 22.0, mid - 8.0, 16.0, 16.0), false, Color(1.0, 1.0, 1.0, fade))
	var base: float = mid + 5.0
	var x: float = r.position.x + FARM_TEXT_X
	var num: String = String(row["num"])
	var num_w: float = font.get_string_size(num, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	if num != "":
		draw_string(font, Vector2(r.end.x - 4.0 - num_w, base), num, HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
				Color(0.78, 0.74, 0.6, fade))
	var name: String = String(row["name"])
	var name_w: float = font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(font, Vector2(x, base), name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.93, 0.94, 0.96, fade))
	var col: Color = Color(0.74, 0.86, 0.78)
	match mark:
		FarmBoard.Mark.ASK:
			col = C_FARM_ASK
		FarmBoard.Mark.SLEEP:
			col = C_FARM_SLEEP
		FarmBoard.Mark.IDLE:
			col = Color(0.62, 0.65, 0.72)
		FarmBoard.Mark.INFO:
			col = Color(0.8, 0.84, 0.9)
	col.a *= fade
	if int(line["lines"]) <= 0:
		draw_string(font, Vector2(x + name_w + 12.0, base), FarmBoard.row_text(row), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
	else:
		draw_multiline_string(font, Vector2(x, r.position.y + first_h + _line_h() - 8.0), FarmBoard.row_text(row),
				HORIZONTAL_ALIGNMENT_LEFT, r.size.x - FARM_TEXT_X - 4.0, fs, int(line["lines"]), col)
	# Книга товаров: значки рядами под текстом.
	var strip: Array = row.get("strip", [])
	if not strip.is_empty():
		var top: float = r.position.y + first_h + float(maxi(0, int(line["lines"]))) * _line_h() + 3.0
		var per: int = _strip_per_row(r.size.x)
		for k in strip.size():
			_draw_book_cell(Vector2(x + float(k % per) * FARM_STRIP_STEP, top + float(k / per) * FARM_STRIP_STEP), strip[k], fade)


## Значок книги товаров (FarmBoard.Book) с левым верхним углом at: вещь или край (Biomes.draw_mark,
## вдвое крупнее). Продан (посылка улетала) — во весь цвет с зелёной точкой, ещё нет — бледный,
## откроется со звездой прилавка — тёмный, со звёздочкой в углу.
func _draw_book_cell(at: Vector2, e: Array, fade: float) -> void:
	var state: int = int(e[1])
	var box: Rect2 = Rect2(at, Vector2(FARM_STRIP_ICON, FARM_STRIP_ICON))
	draw_rect(box.grow(1.0), Color(1.0, 1.0, 1.0, (0.08 if state == FarmBoard.Book.DONE else 0.04) * fade))
	if e[0] is String:
		draw_set_transform(at - Vector2.ONE, 0.0, Vector2(2.0, 2.0))
		Biomes.draw_mark(self, Vector2.ZERO, String(e[0]))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		if state != FarmBoard.Book.DONE:
			draw_rect(box.grow(1.0), Color(0.06, 0.07, 0.09, 0.62))
	else:
		var tex: ImageTexture = DB.item_texture(int(e[0]))
		if tex != null:
			var tint: Color = Color(1.0, 1.0, 1.0, fade)
			if state == FarmBoard.Book.OPEN:
				tint = Color(1.0, 1.0, 1.0, 0.4 * fade)
			elif state == FarmBoard.Book.LOCKED:
				tint = Color(0.42, 0.43, 0.5, 0.6 * fade)
			draw_texture_rect(tex, box, false, tint)
	if state == FarmBoard.Book.DONE:
		draw_rect(Rect2(at.x + FARM_STRIP_ICON - 2.0, at.y + FARM_STRIP_ICON - 2.0, 4.0, 4.0), Color(C_FARM_OK, fade))
	elif state == FarmBoard.Book.LOCKED:
		_draw_star(Vector2(at.x + FARM_STRIP_ICON - 7.0, at.y - 2.0), Color(C_STAR, 0.85 * fade))


## Значок строки: зелёный огонёк — работает, серый — ждёт своего часа, «z» — спит, «?» в
## рамке — нужна лапа хозяина. fade — прозрачность (строка вдали от героя клиента — бледнее).
func _draw_farm_mark(font: Font, at: Vector2, mark: int, fade: float = 1.0) -> void:
	match mark:
		FarmBoard.Mark.OK:
			draw_rect(Rect2(at.x - 4.0, at.y - 4.0, 8.0, 8.0), Color(C_FARM_OK, C_FARM_OK.a * fade))
			draw_rect(Rect2(at.x - 4.0, at.y - 4.0, 8.0, 2.0), Color(0.75, 1.0, 0.8, fade))
		FarmBoard.Mark.IDLE:
			draw_rect(Rect2(at.x - 4.0, at.y - 4.0, 8.0, 8.0), Color(C_FARM_IDLE, C_FARM_IDLE.a * fade), false, 2.0)
		FarmBoard.Mark.SLEEP:
			var zc: Color = Color(C_FARM_SLEEP, C_FARM_SLEEP.a * fade)
			draw_string(font, at + Vector2(-6.0, 5.0), "z", HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["small"], zc)
			draw_string(font, at + Vector2(0.0, 0.0), "z", HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(8, int(UI.FONT["small"]) - 4), zc)
		FarmBoard.Mark.ASK:
			draw_rect(Rect2(at.x - 8.0, at.y - 8.0, 16.0, 16.0), Color(C_FARM_ASK, C_FARM_ASK.a * fade))
			draw_rect(Rect2(at.x - 8.0, at.y - 8.0, 16.0, 16.0), Color(0.3, 0.18, 0.05, fade), false, 1.0)
			draw_string(font, Vector2(at.x - 8.0, at.y + 5.0), "?", HORIZONTAL_ALIGNMENT_CENTER, 16.0, UI.FONT["small"],
					Color(0.2, 0.12, 0.04, fade))


# ---------------------------------------------------------------- МИР

## Как зовётся этот мир: название из файла мира, имя сетевой игры, название сохранения, биом.
## Название мира сервера из списка «Наши миры» есть в каталоге — оно на языке игрока; своё
## название автора мира остаётся как есть.
func world_title() -> String:
	if WorldPack.active() and WorldPack.title() != "":
		return WorldPack.shown_title()
	var net_name: String = String(Net.session.get("session_name", "")) if Net.is_online() else ""
	if net_name != "":
		return net_name
	return Save.title if Save.title != "" else tr(Biomes.name_of(World.biome))


## Номер мира, по которому он открывается заново в «Свободной игре» (ADR-023), или −1 — такого
## номера нет: своему миру сервера нужен ещё файл мира, в сети друг уже здесь, у главы мир
## свой, а мастерская и игра на её карте (Game.handmade) нарисованы руками. Номер — тот, с
## которого игра началась: в другом краю (котолёт) у мира свой сид, а новая игра всегда
## начинается дома.
func world_number() -> int:
	if WorldPack.active() or Net.is_online() or Game.in_mission() or Game.creative or Game.handmade:
		return -1
	return Game.voyage.home_seed if Game.voyage != null else World.world_seed


## Карточка мира: строки [текст, тон] — название, смена, номер мира, сосед и чем он занят, кто
## сейчас в мире, чего соседу не хватает (или как ему помочь) и что такое хроника. Тон — как у
## итога хозяйства (_tone).
func world_card() -> Array:
	var out: Array = [[tr("МИР «%s»") % Tr.upper(world_title()), "gold"], [tr("День %d") % Game.day_number, "dim"]]
	var number: int = world_number()
	if number >= 0:
		out.append([tr("Номер мира: %d. Назови его другу — у него будет такой же мир.") % number, "dim"])
	# Мир дня: его задание и сколько сделано (ADR-023, § 7).
	var daily: String = DailyTask.line()
	if daily != "":
		out.append([daily, "ok" if DailyTask.done() else "gold"])
	# Котёнок на крыше (ADR-027): пока малыш ждёт помощи — строка о нём, у каждого игрока.
	var kitten: Kitten = Kitten.waiting()
	if kitten != null:
		out.append([kitten.card_line(), "gold"])
	# Сколько котят снято с крыш: счёт ведёт тот, кто считает мир.
	if Game.kittens_saved > 0 and Net.is_authority():
		out.append([Tr.f("Котят спасено: {n}", {"n": Game.kittens_saved}), "ok"])
	# Поручение города (ADR-028): что просит ратуша сегодня и сколько поручений уже выполнено.
	out.append_array(CityBoard.card_rows())
	var keeper: Dictionary = WorldPack.keeper()
	var post: KeeperPost = World.keeper_post() if not keeper.is_empty() else null
	if post != null and not is_instance_valid(post):
		post = null
	if not keeper.is_empty():
		var busy: String = " — %s" % post.now_line() if post != null else ""
		out.append([tr("Сосед: %s%s") % [WorldPack.shown(String(keeper.get("name", tr("Котик")))), busy], ""])
	var here: Array = []
	if Net.is_online():
		for h in Game.players:
			if h != null and is_instance_valid(h) and not bool(h.get("server_ghost")):
				var nick: String = Chronicle.nick_of(h)
				if nick != "":
					here.append(nick)
	if not here.is_empty():
		out.append([tr("Сейчас в мире: %s") % Chronicle.names(here, Chronicle.WHO_MAX), ""])
	if post != null and not post.asks.is_empty():
		# Чего ему самому не добыть: вот что принести, чтобы имя осталось в хронике.
		out.append([tr("Соседу не хватает: %s") % post.asks_text(), "ask"])
		out.append([tr("Положи это в сундук у таблички — имя помощника останется в хронике."), "dim"])
	elif not keeper.is_empty():
		out.append([tr("Помочь соседу — положить блоки в сундук у таблички. Имя помощника останется в хронике."), "dim"])
	elif Net.is_online():
		out.append([tr("Хроника — что было в этом мире: кто играл, рейсы котолёта, рекорды и налёты."), "dim"])
	else:
		out.append([tr("Хроника — что было в этом мире: рекорды, налёты и сигналы."), "dim"])
	# Книга миров (ADR-009 § 7): чего ждут соседи других миров созвездия. Это отправляют
	# почтовой ракетой — заказ мира появится на её доске.
	var book: Array = Game.voyage.book_rows() if Game.voyage != null else []
	if not book.is_empty():
		out.append([Tr.s("Ждут в других мирах:"), "gold"])
		for b in book:
			out.append(["%s — %s" % [Tr.quote(Tr.s(String(b["name"]))), String(b["text"])], "ask"])
		out.append([Tr.s("Это отправляют почтовой ракетой: заказ мира появится на её доске."), "dim"])
	return out


## Отдельная карточка в «Мире»: ни место на ярмарке, ни обычные разговоры Пушка не меняются.
func world_truce_card() -> Dictionary:
	if not Game.yard_truce_available():
		return {}
	var lines: Array[String] = []
	var buttons: Array[Dictionary] = []
	var hide: Dictionary = _truce_button("hide", Tr.s("Скрыть пробу"))
	var near: bool = Game.yard_truce_near()
	var state := Game.yard_truce
	if not state.enrolled:
		buttons.append(_truce_button("open", Tr.s("Проба с Пушком")))
	elif not near:
		if not state.upset:
			lines.append(Tr.s("Для пробы подойди к Пушку на Большом дереве."))
		elif state.wait_left > 0:
			lines.append(Tr.s("Пушок ждёт примирения у Большого дерева."))
			lines.append(Tr.s("Почини за бревно или дождись рассветов в игре: %d.") % state.wait_left)
		else:
			lines.append(Tr.s("У Большого дерева уже можно бесплатно помириться с Пушком."))
		buttons.append(hide)
	elif _truce_confirm and state.can_prank():
		lines.append(Tr.s("Перевернуть учебную вывеску? Новые сделки с Пушком на время закроются. Двор и зачёт не пострадают."))
		if state.reserved:
			lines.append(Tr.s("Пушок сдержит обещание: яблоко останется за тобой."))
		buttons.append(_truce_button("cancel", Tr.s("Не трогать")))
		buttons.append(_truce_button("confirm", Tr.s("Да, перевернуть")))
	else:
		if state.upset:
			lines.append(Tr.s("Пушок обиделся за вывеску. Новых сделок пока нет."))
			if state.wait_left > 0:
				lines.append(Tr.s("Почини за бревно или дождись рассветов в игре: %d.") % state.wait_left)
				var repair: String = Tr.s("Починить за бревно")
				if state.traded:
					lines.append(Tr.s("Ремонт не вернёт обмен: сегодня уже менялись."))
				elif not state.reserved:
					repair = Tr.s("Вернуть обмен за бревно")
				buttons.append(_truce_button("repair", repair,
						Game.local_player.inv.count_of(IDs.I.LOG) >= Game.YardTruce.REPAIR_LOGS))
			else:
				buttons.append(_truce_button("peace", Tr.s("Помириться бесплатно")))
		elif state.rested:
			lines.append(Tr.s("Вы помирились. До рассвета вывеску больше не трогаем."))
		if state.reserved or not state.upset:
			_append_truce_trade(lines, buttons)
		if state.can_prank():
			buttons.append(_truce_button("warn", Tr.s("Перевернуть вывеску")))
		buttons.append(hide)
	return {"lines": lines, "buttons": buttons}


func _append_truce_trade(lines: Array[String], buttons: Array[Dictionary]) -> void:
	var state := Game.yard_truce
	if state.traded:
		lines.append(Tr.s("Сегодня уже менялись. Следующий обмен — после рассвета."))
		return
	if state.reserved:
		if state.upset:
			lines.append(Tr.s("Яблоко отложено. Забери за %d колоска без ремонта.") % Game.YardTruce.WHEAT_COST)
		else:
			lines.append(Tr.s("Яблоко отложено. Принеси %d колоска, когда удобно.") % Game.YardTruce.WHEAT_COST)
	else:
		lines.append(Tr.s("Обмен с Пушком: %d колоска за яблоко, раз за смену.") % Game.YardTruce.WHEAT_COST)
	var inv: Inventory = Game.local_player.inv
	var ready: bool = state.can_trade(inv)
	if not ready and inv.count_of(IDs.I.WHEAT) >= Game.YardTruce.WHEAT_COST:
		lines.append(Tr.s("Оставь в рюкзаке место для яблока."))
	buttons.append(_truce_button("trade", Tr.s("Обменять"), ready))
	if state.reserved:
		buttons.append(_truce_button("cancel_trade", Tr.s("Отказаться от обмена")))
	elif state.can_reserve():
		buttons.append(_truce_button("reserve", Tr.s("Отложить яблоко")))


func _truce_button(action: String, label: String, enabled: bool = true) -> Dictionary:
	return {"action": action, "label": label, "enabled": enabled}


func _world_truce_at(pos: Vector2) -> String:
	_layout()
	for button in _truce_buttons:
		if bool(button["enabled"]) and (button["rect"] as Rect2).has_point(pos):
			return String(button["action"])
	return ""


func _run_truce_action(action: String) -> void:
	var supported: Array = world_truce_card().get("buttons", [])
	if not supported.any(func(button) -> bool: return button["action"] == action and button["enabled"]):
		# Игрок мог отойти после нажатия. Старое подтверждение и кнопки больше не действуют.
		_truce_confirm = false
		_lay_key = []
		queue_redraw()
		return
	match action:
		"open", "hide":
			Game.set_yard_truce_enabled(action == "open")
		"confirm":
			Game.yard_truce_action("flip")
		"repair", "peace":
			Game.yard_truce_action("settle")
		"reserve", "cancel_trade", "trade":
			Game.yard_truce_action(action)
	_truce_confirm = action == "warn"
	_lay_key = []
	queue_redraw()


## Показывать ли названия построек, которые сосед придумал сам: это текст модели, и игроку,
## у которого свой текст в чате выключен (настройка «Чат по сети» на этом устройстве), он не
## показывается. В сети — ещё и не больше, чем разрешает сервер.
func world_own_names() -> bool:
	if Net.is_online():
		return NetChat.mode() >= ChatRules.Mode.TEXT
	return (NetChat.solo_setting if NetChat.solo_setting >= 0 else Profile.read_chat()) >= ChatRules.Mode.TEXT


## Сколько места займёт карточка мира при ширине w.
func _world_card_h(w: float) -> float:
	var h: float = 0.0
	var lh: float = _line_h()
	for s in world_card():
		h += float(_wrap_lines(String(s[0]), w)) * lh + 3.0
	return h


## «Мир»: карточка мира и записи хроники. Лёжа — карточка колонкой слева, записи справа;
## стоя — карточка сверху, записи под ней. Записи листаются, новые — сверху.
func _layout_world(top: float, bottom: float) -> void:
	var o: Vector2 = _pr.position
	_blk = {}
	var x: float = o.x + 16.0
	var w: float = _pr.size.x - 32.0
	var h: float = bottom - top
	_world_card = world_card()
	_world_rev = Chronicle.rev
	if _tall:
		var card_h: float = _world_card_h(w)
		_blk["card"] = Rect2(x, top, w, card_h)
		_blk["log"] = Rect2(x, top + card_h + 12.0, w, maxf(0.0, h - card_h - 12.0))
	else:
		_blk["card"] = Rect2(x, top, WORLD_SIDE_W, h)
		_blk["log"] = Rect2(x + WORLD_SIDE_W + COL_GAP, top, w - WORLD_SIDE_W - COL_GAP, h)
	var area: Rect2 = _layout_world_truce(_blk["log"])
	_blk["log"] = area
	var lh: float = _line_h()
	var keeper: Dictionary = WorldPack.keeper()
	var nm: String = String(keeper.get("name", ""))
	var own_names: bool = world_own_names()
	var recs_key: Array = [Chronicle.rev, area.size.x, nm, own_names, lh]
	if recs_key != _world_recs_key:
		_world_recs_key = recs_key
		_world_recs = []
		for i in range(Chronicle.list.size() - 1, -1, -1):
			var rec: Dictionary = Chronicle.list[i]
			var head: String = Chronicle.head(rec, not keeper.is_empty())
			var head_lines: int = _wrap_lines(head, area.size.x)
			var rows: Array = []
			var total: int = head_lines
			for phrase in Chronicle.sentences(rec, nm, own_names):
				var n: int = _wrap_lines(phrase, area.size.x - WORLD_INDENT)
				rows.append([phrase, n])
				total += n
			_world_recs.append({"head": head, "head_lines": head_lines, "rows": rows, "h": float(total) * lh + WORLD_GAP})
	world_scroll = clampi(world_scroll, 0, world_max_scroll())


func _layout_world_truce(area: Rect2) -> Rect2:
	_truce_buttons.clear()
	_truce_card = world_truce_card()
	if _truce_card.is_empty():
		return area
	var width: float = minf(area.size.x, 620.0)
	var lines: Array = _truce_card["lines"]
	var buttons: Array = _truce_card["buttons"]
	var inset: float = 8.0 if not lines.is_empty() else 0.0
	var x: float = area.position.x + inset
	var y: float = area.position.y + inset
	var text_width: float = width - 2.0 * inset
	var lh: float = _line_h()
	for phrase in lines:
		y += float(_wrap_lines(String(phrase), text_width)) * lh + 3.0
	var height: float = 44.0 if UI.touch_on else 32.0
	var gap: float = 8.0
	var font: Font = ThemeDB.fallback_font
	var fs: int = UI.FONT["small"]
	var start: float = x
	for item in buttons:
		var button: Dictionary = item.duplicate()
		var label_w: float = font.get_string_size(String(button["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs).x
		var button_width: float = minf(text_width, maxf(68.0, ceilf(label_w) + 24.0))
		if x > start and x + button_width > start + text_width:
			x = start
			y += height + gap
		button["rect"] = Rect2(x, y, button_width, height)
		_truce_buttons.append(button)
		x += button_width + gap
	var reserved: float = y + height + inset - area.position.y
	_blk["world_truce"] = Rect2(area.position, Vector2(width, reserved))
	area.position.y += reserved + 8.0
	area.size.y = maxf(0.0, area.size.y - reserved - 8.0)
	return area


## Высота места под записи: заголовок блока сверху, а если всё не помещается — строка «ещё N» внизу.
func _world_room_h() -> float:
	var area: Rect2 = _blk.get("log", Rect2())
	var h: float = area.size.y - HEAD
	return h if _world_place(0, h).size() >= _world_recs.size() else h - 20.0


## Где стоят видимые записи: [{"i": номер записи, "rect": Rect2}, …] при прокрутке from.
func _world_place(from: int, h: float) -> Array:
	var area: Rect2 = _blk.get("log", Rect2())
	var out: Array = []
	var y: float = 0.0
	for i in range(from, _world_recs.size()):
		var need: float = float(_world_recs[i]["h"])
		if y + need - WORLD_GAP > h + 0.5:
			# Запись выше всего места (смена с десятком событий на низком экране) всё равно
			# показывается — сколько влезет: иначе до неё было бы не долистать.
			if i == from:
				out.append({"i": i, "rect": Rect2(area.position.x, area.position.y + HEAD, area.size.x, maxf(0.0, h))})
			break
		out.append({"i": i, "rect": Rect2(area.position.x, area.position.y + HEAD + y, area.size.x, need - WORLD_GAP)})
		y += need
	return out


## Видимые записи при нынешней прокрутке (для рисунка и сценария).
func world_placed() -> Array:
	_layout()
	return _world_place(world_scroll, _world_room_h())


## На сколько записей хронику можно пролистать: пока хвост не поместится целиком.
func world_max_scroll() -> int:
	var n: int = _world_recs.size()
	var h: float = _world_room_h()
	for s in n:
		if _world_place(s, h).size() >= n - s:
			return s
	return maxi(0, n - 1)


func _draw_world(font: Font) -> void:
	var fs: int = UI.FONT["small"]
	var lh: float = _line_h()
	var card: Rect2 = _blk["card"]
	var area: Rect2 = _blk["log"]
	# Карточка мира: лёжа — на своей плашке слева, стоя — строками над записями.
	var cx: float = card.position.x
	var cw: float = card.size.x
	var cy: float = card.position.y
	if not _tall:
		draw_rect(card, Color(0.09, 0.10, 0.12))
		draw_rect(card, Color(0.75, 0.68, 0.45, 0.3), false, 1.0)
		cx += 10.0
		cw -= 20.0
		cy += 8.0
	for s in _world_card:
		var n: int = _wrap_lines(String(s[0]), cw)
		if cy + float(n) * lh > card.end.y + 2.0:
			break
		draw_multiline_string(font, Vector2(cx, cy + lh - 4.0), String(s[0]), HORIZONTAL_ALIGNMENT_LEFT, cw, fs, n,
				_tone(String(s[1])))
		cy += float(n) * lh + 3.0
	_draw_world_truce(font)
	# Записи хроники.
	_head(font, area, tr("ХРОНИКА"))
	draw_line(Vector2(area.position.x, area.position.y + HEAD - 3.0), Vector2(area.end.x, area.position.y + HEAD - 3.0),
			Color(0.75, 0.68, 0.45, 0.25), 1.0)
	if _world_recs.is_empty():
		draw_multiline_string(font, area.position + Vector2(0.0, HEAD + lh), tr("Записей пока нет. Первая появится, когда в мире что-нибудь случится."),
				HORIZONTAL_ALIGNMENT_LEFT, area.size.x, fs, 3, Color(0.55, 0.58, 0.64))
		return
	var placed: Array = world_placed()
	for p in placed:
		var rec: Dictionary = _world_recs[int(p["i"])]
		var r: Rect2 = p["rect"]
		var head_lines: int = int(rec["head_lines"])
		draw_multiline_string(font, r.position + Vector2(0.0, lh - 4.0), String(rec["head"]), HORIZONTAL_ALIGNMENT_LEFT,
				r.size.x, fs, head_lines, C_GOLD)
		# Каждая фраза записи — своей строкой: рейс, работа соседа, постройка, помощь, рекорд.
		var y: float = r.position.y + float(head_lines) * lh
		for row in rec["rows"]:
			if y + float(int(row[1])) * lh > r.end.y + 0.5:
				break   # запись выше места: остальное не рисуем поверх строки «листай»
			draw_multiline_string(font, Vector2(r.position.x + WORLD_INDENT, y + lh - 4.0), String(row[0]),
					HORIZONTAL_ALIGNMENT_LEFT, r.size.x - WORLD_INDENT, fs, int(row[1]), Color(0.9, 0.92, 0.95))
			y += float(int(row[1])) * lh
	if world_max_scroll() > 0:
		var hidden: int = _world_recs.size() - world_scroll - placed.size()
		var note: String = scroll_note(hidden)
		draw_string(font, Vector2(area.position.x, area.end.y - 4.0), note, HORIZONTAL_ALIGNMENT_LEFT, area.size.x, fs,
				Color(0.6, 0.62, 0.68))


func _draw_world_truce(font: Font) -> void:
	if _truce_card.is_empty():
		return
	var fs: int = UI.FONT["small"]
	var lh: float = _line_h()
	var rect: Rect2 = _blk["world_truce"]
	var lines: Array = _truce_card["lines"]
	if not lines.is_empty():
		draw_rect(rect, Color(0.09, 0.10, 0.12))
		var width: float = rect.size.x - 16.0
		var at: Vector2 = rect.position + Vector2(8.0, 8.0 + lh - 4.0)
		for phrase in lines:
			var n: int = _wrap_lines(String(phrase), width)
			draw_multiline_string(font, at, String(phrase), HORIZONTAL_ALIGNMENT_LEFT, width, fs, n, C_GOLD)
			at.y += float(n) * lh + 3.0
	for button in _truce_buttons:
		var hit: Rect2 = button["rect"]
		var tone: Color = Color(0.79, 0.83, 0.90) if bool(button["enabled"]) else Color(0.52, 0.56, 0.62)
		var baseline: float = hit.get_center().y + font.get_ascent(fs) - font.get_height(fs) * 0.5
		draw_rect(hit, Color(0.12, 0.14, 0.18))
		draw_rect(hit, Color(0.36, 0.43, 0.51, 0.65), false)
		draw_string(font, Vector2(hit.position.x + 6.0, baseline), String(button["label"]),
				HORIZONTAL_ALIGNMENT_CENTER, hit.size.x - 12.0, fs, tone)


# ---------------------------------------------------------------- НАХОДКИ

## Строки карточки выбранного предмета: [текст, цвет, заголовок ли]. Найденный — имя, что
## это и зачем, как пользоваться (шаги ItemNotes.howto — у вещей, которым одной строки
## мало), где взять, для чего нужен. Ненайденный — «???» и только подсказка, где искать:
## название и назначение игрок узнаёт сам.
func find_lines(id: int) -> Array:
	var out: Array = []
	if id < 0:
		return out
	var seen: bool = find_seen(id)
	out.append([Tr.s(DB.item_name(id)) if seen else "???", C_GOLD, true])
	if seen:
		out.append([HUD.device_words(ItemNotes.about(id)), Color(0.92, 0.93, 0.95), false])
	else:
		out.append([Tr.s("Ещё не найдено. Подсказка — ниже."), Color(0.62, 0.65, 0.72), false])
	# Шаги — сразу под описанием: «что это» и «что с этим делать» читают подряд.
	var steps: PackedStringArray = ItemNotes.howto(id) if seen else PackedStringArray()
	if not steps.is_empty():
		out.append([Tr.s(HOWTO_HEAD), C_HEAD, true])
		# На телефоне — без клавиш: «S — отцепиться» читается «Джойстик вниз — отцепиться».
		for i in steps.size():
			out.append(["%d. %s" % [i + 1, HUD.device_words(steps[i])], C_HOWTO, false])
	var where: Array = ItemNotes.where_lines(id, UI.player)
	if not where.is_empty():
		out.append([Tr.s("ГДЕ ВЗЯТЬ"), C_HEAD, true])
		for line in where:
			out.append([HUD.device_words(String(line)), Color(0.8, 0.84, 0.9), false])
	var uses: String = ItemNotes.used_for(id) if seen else ""
	if uses != "":
		out.append([Tr.s("НУЖЕН ДЛЯ"), C_HEAD, true])
		out.append([Tr.cap(uses), Color(0.8, 0.84, 0.9), false])
	out.append_array(clockwork_task_lines(id))
	out.append_array(herbarium_lines(id))
	out.append_array(bird_album_lines(id))
	out.append_array(recipe_album_lines(id))
	return out


## Задачки заводного котика в карточке пульта (ClockworkTasks, docs/clockwork.md): заголовок со
## счётом, решённые — одной строкой, у нерешённых — что попробовать. Пусто — это не пульт или
## герой его ещё не находил.
func clockwork_task_lines(id: int) -> Array:
	var out: Array = []
	if id != IDs.I.CLOCKWORK or not find_seen(id):
		return out
	out.append([ClockworkTasks.title(), C_HEAD, true])
	if ClockworkTasks.full():
		out.append([Tr.s("Все задачки решены: котик слушается тебя с полуслова!"), C_GOLD, false])
	for key in ClockworkTasks.keys():
		if ClockworkTasks.has(String(key)):
			out.append([Tr.f("{name} — решена", {"name": ClockworkTasks.title_of(String(key))}), C_GOLD, false])
		else:
			out.append(["%s. %s" % [ClockworkTasks.title_of(String(key)), ClockworkTasks.hint_of(String(key))],
					Color(0.8, 0.84, 0.9), false])
	return out


## Гербарий света в карточке ростка и лепестков (Herbarium, docs/light-flower.md): заголовок со
## счётом, полоска из восьми цветков (четвёртое поле строки — её вид) и чего ещё нет — каким
## лучом вырастить. Пусто — предмет не из гербария или герой ещё не видел ни ростка, ни
## лепестка: о цветке света он узнаёт сам.
func herbarium_lines(id: int) -> Array:
	var out: Array = []
	var inv = _finds_inv()
	if not Herbarium.shows(id) or inv == null:
		return out
	if not find_seen(IDs.I.LIGHT_BUD) and Herbarium.count(inv) <= 0:
		return out
	out.append([Herbarium.title(inv), C_HEAD, true])
	out.append(["", Color.WHITE, false, ROW_HERBARIUM])
	if Herbarium.full(inv):
		out.append([Tr.s("Все восемь цветков выросли у тебя: гербарий собран!"), C_GOLD, false])
		return out
	out.append([Tr.s("Ещё не выросли — и каким лучом их вырастить:"), Color(0.8, 0.84, 0.9), false])
	for e in Herbarium.missing(inv):
		out.append([String(e[1]), LightBud.tone_of(int(e[0])).lerp(Color(0.8, 0.84, 0.9), 0.35), false])
	return out


## Птичий альбом в карточках пера ночной птицы и сачка (BirdAlbum, ADR-025 § 9 и § 11): заголовок
## со счётом, полоска птиц всех краёв — в кого котик уже превращался или кого поймал — и кого ещё
## нет: в каком краю эта птица летает. Пусто — это другая вещь или герой её ещё не находил.
func bird_album_lines(id: int) -> Array:
	var out: Array = []
	if (id != IDs.I.FEATHER and id != IDs.I.NET) or not find_seen(id):
		return out
	out.append([BirdAlbum.title(), C_HEAD, true])
	out.append(["", Color.WHITE, false, ROW_BIRDS])
	if BirdAlbum.full():
		out.append([Tr.s("Все птицы в альбоме — со всех краёв Мурры!"), C_GOLD, false])
		return out
	out.append([Tr.s("Ещё нет в альбоме — и где эти птицы водятся:"), Color(0.8, 0.84, 0.9), false])
	for e in BirdAlbum.missing():
		out.append([String(e[1]), Color(0.8, 0.84, 0.9), false])
	return out


## Книга рецептов в карточках котла и зелий краёв (RecipeAlbum, ADR-029 § 11 и § 14): заголовок со
## счётом, полоска всех краёв — где котик уже сварил зелье по рецепту мира, — рецепты этих краёв
## (три дара, Cauldron.book_lines) и где ещё не варил. Пусто — это другая вещь или герой её ещё не
## находил.
func recipe_album_lines(id: int) -> Array:
	var out: Array = []
	if (id != IDs.I.CAULDRON and not Brew.is_potion(id)) or not find_seen(id):
		return out
	out.append([RecipeAlbum.title(), C_HEAD, true])
	out.append(["", Color.WHITE, false, ROW_RECIPES])
	# Рецепты краёв из книги — три дара каждого (#908): дома рецепт Снега не вспомнить без котла.
	for line in Cauldron.book_lines(RecipeAlbum.mask()):
		out.append([String(line), C_HOWTO, false])
	if RecipeAlbum.full():
		out.append([Tr.s("Все края в книге: зелье сварено в каждом краю Мурры!"), C_GOLD, false])
		return out
	out.append([Tr.s("У каждого края рецепт свой. Ещё не сварено: %s") % RecipeAlbum.missing(), Color(0.8, 0.84, 0.9), false])
	return out


## Клетка края номер k в полоске книги рецептов (размеры — как у птичьего альбома).
func recipe_album_cell(at: Vector2, k: int, w: float) -> Rect2:
	return bird_album_cell(at, k, w)


## Полоска книги рецептов: край, где зелье сварено, — склянка его зелья (Brew.potion_of) в рамке
## цвета края; остальные — тёмным силуэтом.
func _draw_recipe_album(at: Vector2, w: float) -> void:
	var lands: Array = RecipeAlbum.lands()
	for k in lands.size():
		var biome: String = String(lands[k])
		var tex: ImageTexture = DB.item_texture(Brew.potion_of(biome))
		var got: bool = RecipeAlbum.has(biome)
		var r: Rect2 = recipe_album_cell(at, k, w)
		var tone: Color = Biomes.COLORS.get(biome, Color.WHITE)
		draw_rect(r, Color(tone, 0.28) if got else Color(0.09, 0.09, 0.1, 0.95))
		draw_rect(r, Color(tone, 0.95) if got else Color(0.75, 0.68, 0.45, 0.18), false, 1.0)
		if tex != null:
			draw_texture_rect(tex, r, false, Color(1, 1, 1, 1) if got else Color(0.0, 0.0, 0.0, 0.55))


## Сторона клетки в полоске альбома при ширине карточки w: как у гербария — 32 px, а в узкой
## карточке, куда все такие не встают, — 16 px (птица в ней обычного размера).
func bird_album_icon(w: float) -> float:
	var big: float = float(BirdAlbum.lands().size()) * (HERB_ICON + HERB_GAP) - HERB_GAP
	return HERB_ICON if w >= big else HERB_ICON * 0.5


## Клетка птицы номер k в полоске альбома, что начинается в точке at, при ширине карточки w.
func bird_album_cell(at: Vector2, k: int, w: float) -> Rect2:
	var side: float = bird_album_icon(w)
	return Rect2(at + Vector2(float(k) * (side + HERB_GAP), 0.0), Vector2(side, side))


## Ширина полоски альбома в карточке шириной w.
func bird_album_width(w: float) -> float:
	return float(BirdAlbum.lands().size()) * (bird_album_icon(w) + HERB_GAP) - HERB_GAP


## Полоска альбома: птицы, в которых котик превращался, — в своих цветах, остальные — тёмным
## силуэтом. Птица рисуется тем же рисунком, что летает в мире (Bird.paint), вдвое крупнее.
func _draw_bird_album(at: Vector2, w: float) -> void:
	var lands: Array = BirdAlbum.lands()
	var zoom: float = 2.0 if bird_album_icon(w) >= HERB_ICON else 1.0
	for k in lands.size():
		var biome: String = String(lands[k])
		var got: bool = BirdAlbum.has(biome)
		var r: Rect2 = bird_album_cell(at, k, w)
		var style: Dictionary = BiomeStyle.bird(biome)
		draw_rect(r, Color(0.13, 0.14, 0.12, 0.95) if got else Color(0.09, 0.09, 0.1, 0.95))
		draw_rect(r, Color(style.get("tip", Color.WHITE), 0.9) if got else Color(0.75, 0.68, 0.45, 0.18), false, 1.0)
		if not got:
			var dark: Color = Color(0.0, 0.0, 0.0, 0.55)
			style = {"body": dark, "edge": dark, "tip": dark, "eye": dark, "beak": dark,
					"tufts": style.get("tufts", false), "horns": style.get("horns", false)}
		Bird.paint(self, style, 0.6, 1, false, false, zoom, r.get_center() + Vector2(0.0, 1.5 * zoom))


## Сторона значка в полоске гербария при ширине карточки w: 16 px × 2, а в узкой карточке,
## куда семь таких не встают, — 16 px.
func herbarium_icon(w: float) -> float:
	var big: float = float(Herbarium.ORDER.size()) * (HERB_ICON + HERB_GAP) - HERB_GAP
	return HERB_ICON if w >= big else HERB_ICON * 0.5


## Клетка цветка номер k (по Herbarium.ORDER) в полоске гербария, что начинается в точке at,
## при ширине карточки w.
func herbarium_cell(at: Vector2, k: int, w: float) -> Rect2:
	var side: float = herbarium_icon(w)
	return Rect2(at + Vector2(float(k) * (side + HERB_GAP), 0.0), Vector2(side, side))


## Ширина полоски гербария в карточке шириной w.
func herbarium_width(w: float) -> float:
	return float(Herbarium.ORDER.size()) * (herbarium_icon(w) + HERB_GAP) - HERB_GAP


## Полоска гербария: выращенные цветки — своим цветом в рамке цвета, остальные — силуэтом.
func _draw_herbarium(at: Vector2, w: float) -> void:
	var inv = _finds_inv()
	for k in Herbarium.ORDER.size():
		var mask: int = Herbarium.ORDER[k]
		var got: bool = Herbarium.has(inv, mask)
		var r: Rect2 = herbarium_cell(at, k, w)
		draw_rect(r, Color(0.13, 0.14, 0.12, 0.95) if got else Color(0.09, 0.09, 0.1, 0.95))
		draw_rect(r, Color(LightBud.tone_of(mask), 0.9) if got else Color(0.75, 0.68, 0.45, 0.18), false, 1.0)
		var tex: ImageTexture = DB.item_texture(Herbarium.petal(mask))
		if tex != null:
			draw_texture_rect(tex, r, false, Color(1, 1, 1, 1) if got else Color(0.0, 0.0, 0.0, 0.55))


func _draw_finds(font: Font) -> void:
	var all: Array = ItemNotes.collection()
	var shown: int = find_shown()
	var mp: Vector2 = get_local_mouse_position()
	for k in all.size():
		var r: Rect2 = find_rect(k)
		if not r.has_area():
			continue
		var id: int = int(all[k])
		var seen: bool = find_seen(id)
		draw_rect(r, Color(0.13, 0.14, 0.12, 0.95) if seen else Color(0.09, 0.09, 0.1, 0.95))
		if id == shown:
			draw_rect(r, C_GOLD, false, 2.0)
		elif r.has_point(mp):
			draw_rect(r, Color(0.75, 0.68, 0.45, 0.7), false, 1.0)
		else:
			draw_rect(r, Color(0.75, 0.68, 0.45, 0.28 if seen else 0.12), false, 1.0)
		var tex: ImageTexture = DB.item_texture(id)
		if tex != null:
			# Иконка — целым множителем от 16 px: пиксели не «плывут».
			var side: float = 16.0 * maxf(1.0, floorf((r.size.x - 8.0) / 16.0))
			var ir: Rect2 = Rect2(r.position + ((r.size - Vector2(side, side)) * 0.5).floor(), Vector2(side, side))
			# Ненайденное — тёмным силуэтом: видно, что тут что-то есть, а что — узнаешь сам.
			draw_texture_rect(tex, ir, false, Color(1, 1, 1, 1) if seen else Color(0.0, 0.0, 0.0, 0.55))
	var g: Rect2 = _blk["grid"]
	if _finds_max_scroll() > 0:
		var left: int = all.size() - (finds_scroll + _grid_rows) * _cols
		var note: String = scroll_note(left)
		draw_string(font, Vector2(g.position.x, g.end.y + 14.0), note, HORIZONTAL_ALIGNMENT_LEFT, g.size.x,
				UI.FONT["small"], Color(0.6, 0.62, 0.68))
	if _tall:
		# Экран стоя: в шапке счёту места нет — он под сеткой, справа.
		draw_string(font, Vector2(g.position.x, g.end.y + 14.0), tr("найдено %d из %d") % [finds_count(), all.size()],
				HORIZONTAL_ALIGNMENT_RIGHT, _pr.size.x - 32.0, UI.FONT["small"], Color(0.65, 0.65, 0.58))
	# Карточка: крупная иконка и строки.
	var c: Rect2 = _blk["card"]
	if c.size.y < 40.0 or shown < 0:
		return
	var seen_now: bool = find_seen(shown)
	var tex2: ImageTexture = DB.item_texture(shown)
	draw_rect(Rect2(c.position, Vector2(FIND_ICON + 8.0, FIND_ICON + 8.0)), Color(0.13, 0.14, 0.12, 0.95))
	draw_rect(Rect2(c.position, Vector2(FIND_ICON + 8.0, FIND_ICON + 8.0)), C_FRAME, false, 1.0)
	if tex2 != null:
		draw_texture_rect(tex2, Rect2(c.position + Vector2(4.0, 4.0), Vector2(FIND_ICON, FIND_ICON)), false,
				Color(1, 1, 1, 1) if seen_now else Color(0.0, 0.0, 0.0, 0.55))
	var lh: float = _line_h()
	var lines: Array = find_lines(shown)
	# Имя — справа от иконки, остальное — под ней во всю ширину карточки.
	var name_x: float = c.position.x + FIND_ICON + 20.0
	draw_string(font, Vector2(name_x, c.position.y + 22.0), String(lines[0][0]), HORIZONTAL_ALIGNMENT_LEFT,
			c.end.x - name_x, UI.FONT["body"], lines[0][1])
	var place: String = _find_place(shown) if seen_now else ""
	if place != "":
		draw_string(font, Vector2(name_x, c.position.y + 22.0 + lh), place, HORIZONTAL_ALIGNMENT_LEFT,
				c.end.x - name_x, UI.FONT["small"], Color(0.6, 0.62, 0.68))
	var card: Dictionary = find_card(shown)
	for row in card["rows"]:
		if String(row.get("kind", "")) == ROW_HERBARIUM:
			_draw_herbarium(Vector2(c.position.x, float(row["y"]) - lh + 5.0), c.size.x)
		elif String(row.get("kind", "")) == ROW_BIRDS:
			_draw_bird_album(Vector2(c.position.x, float(row["y"]) - lh + 5.0), c.size.x)
		elif String(row.get("kind", "")) == ROW_RECIPES:
			_draw_recipe_album(Vector2(c.position.x, float(row["y"]) - lh + 5.0), c.size.x)
		elif bool(row["head"]):
			draw_string(font, Vector2(c.position.x, float(row["y"])), String(row["text"]), HORIZONTAL_ALIGNMENT_LEFT,
					c.size.x, UI.FONT["small"], row["color"])
		else:
			draw_multiline_string(font, Vector2(c.position.x, float(row["y"])), String(row["text"]),
					HORIZONTAL_ALIGNMENT_LEFT, c.size.x, UI.FONT["small"], int(row["rows"]), row["color"])
	if int(card["max"]) > 0:
		draw_string(font, Vector2(c.position.x, float(card["note_y"])), card_scroll_note(card), HORIZONTAL_ALIGNMENT_LEFT,
				c.size.x, UI.FONT["small"], Color(0.6, 0.62, 0.68))


## Строка под карточкой, что не влезла: куда листать.
func card_scroll_note(card: Dictionary) -> String:
	if bool(card["down"]):
		return tr("▼ дальше — листай") + (tr(" · ▲ назад") if bool(card["up"]) else "")
	return tr("▲ листай вверх")


## Раскладка карточки предмета: строки под иконкой — {y, text, rows, color, head}. Карточка,
## что не влезла целиком, листается построчно (finds_card_scroll): "max" — на сколько строк
## её можно пролистать (0 — влезла), "up" и "down" — есть ли строки выше и ниже, "note_y" —
## где написать «листай». "fits" — всё ли можно прочитать: целиком или долистав до конца
## (строка, что не помещается, не рисуется: обрывок хуже пропуска).
func find_card(id: int) -> Dictionary:
	_layout()
	if id != _card_for:
		_card_for = id
		finds_card_scroll = 0
	var c: Rect2 = _blk.get("card", Rect2())
	var font: Font = ThemeDB.fallback_font
	var lh: float = _line_h()
	var lines: Array = find_lines(id)
	var parts: Array = []
	for i in range(1, lines.size()):
		var text: String = String(lines[i][0])
		var head: bool = bool(lines[i][2])
		var n: int = 1
		var kind: String = String(lines[i][3]) if (lines[i] as Array).size() > 3 else ""
		if kind == ROW_HERBARIUM or kind == ROW_BIRDS or kind == ROW_RECIPES:
			# Полоска гербария: высота значка с полями — целым числом строк.
			n = maxi(1, int(ceil((HERB_ICON + 8.0) / lh)))
		elif not head:
			var hgt: float = font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, c.size.x, UI.FONT["small"]).y
			n = maxi(1, int(ceil(hgt / lh - 0.05)))
		parts.append({"text": text, "rows": n, "color": lines[i][1], "head": head, "kind": kind})
	var top: float = c.position.y + FIND_ICON + 8.0 + 12.0 + lh
	var whole: Array = _card_rows(parts, 0, top, c.end.y + 2.0)
	if whole.size() == parts.size():
		finds_card_scroll = 0
		return {"rows": whole, "fits": true, "max": 0, "up": false, "down": false, "note_y": 0.0}
	# Не влезла: нижняя строка карточки — под «листай» (с зазором под хвосты букв строки
	# над ней), остальное листается.
	var room_end: float = c.end.y + 2.0 - lh - CARD_NOTE_GAP
	var max_from: int = parts.size() - 1
	while max_from > 0 and _card_rows(parts, max_from - 1, top, room_end).size() == parts.size() - (max_from - 1):
		max_from -= 1
	var reach: bool = _card_rows(parts, max_from, top, room_end).size() == parts.size() - max_from
	finds_card_scroll = clampi(finds_card_scroll, 0, max_from)
	var rows: Array = _card_rows(parts, finds_card_scroll, top, room_end)
	return {"rows": rows, "fits": reach, "max": max_from, "up": finds_card_scroll > 0,
			"down": finds_card_scroll + rows.size() < parts.size(), "note_y": c.end.y - 2.0}


## Строки карточки с номера from, пока влезают до end_y: {y, text, rows, color, head}.
func _card_rows(parts: Array, from: int, top: float, end_y: float) -> Array:
	var lh: float = _line_h()
	var rows: Array = []
	var y: float = top
	for i in range(from, parts.size()):
		var p: Dictionary = parts[i]
		if bool(p["head"]):
			y += 6.0
		if y - lh + float(int(p["rows"])) * lh > end_y:
			break
		rows.append({"y": y, "text": p["text"], "rows": p["rows"], "color": p["color"], "head": p["head"],
				"kind": p.get("kind", "")})
		y += float(int(p["rows"])) * lh + (0.0 if bool(p["head"]) else 2.0)
	return rows


## Как предмет ставится — одной строкой под именем ("" — носят в лапе). На языке игрока, как
## и вся карточка о вещи (ADR-013, этап Л2б).
func _find_place(id: int) -> String:
	var place: String = DB.item_place(id)
	if place.begins_with("tile:"):
		return Tr.s("ставится блоком")
	if place.begins_with("machine:"):
		return Tr.s("ставится постройкой")
	if place.begins_with("sheath:"):
		return Tr.s("ставится фоном за блоками")
	if DB.item_food(id) > 0.0:
		return Tr.s("еда")
	return ""


## Строка, обрезанная с «…» до ширины max_w (влезает — как есть).
static func fit_line(font: Font, text: String, fs: int, max_w: float) -> String:
	if max_w <= 0.0 or font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x <= max_w:
		return text
	var lo: int = 0
	var hi: int = text.length()
	while lo < hi:
		var mid: int = (lo + hi + 1) / 2
		if font.get_string_size(text.left(mid).strip_edges(false, true) + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x <= max_w:
			lo = mid
		else:
			hi = mid - 1
	return text.left(lo).strip_edges(false, true) + "…"


func _head(font: Font, r: Rect2, text: String) -> void:
	draw_string(font, r.position + Vector2(0, 14), text, HORIZONTAL_ALIGNMENT_LEFT, r.size.x, UI.FONT["small"], C_HEAD)


func _draw_crew(font: Font) -> void:
	if not _blk.has("crew"):
		return   # экран стоя: список не поместился под остальным
	var r: Rect2 = _blk["crew"]
	_head(font, r, tr("КТО ЕСТЬ КТО"))
	var y: float = r.position.y + HEAD
	for c in Lore.crew:
		# Слева кличка и позывной, справа роль: в колонку влезают без наезда (полное имя с
		# фамилией и роль с позывным не влезали). Фамилия — в подписи главы.
		draw_string(font, Vector2(r.position.x, y + 15), "%s %s" % [String(c["name"]), Tr.quote(String(c["callsign"]))],
				HORIZONTAL_ALIGNMENT_LEFT, CREW_NAME_W, UI.FONT["small"], Color(0.9, 0.92, 0.95))
		draw_string(font, Vector2(r.position.x, y + 15), tr(String(c["role"])),   # роль — ключ (Lore), переводит показ
				HORIZONTAL_ALIGNMENT_RIGHT, minf(r.size.x, 260.0), UI.FONT["small"], Color(0.6, 0.63, 0.7))
		y += CREW_ROW


func _draw_chapters(font: Font) -> void:
	var mp: Vector2 = get_local_mouse_position()
	if Tech.has_letters():
		_draw_list_tab(font, false, tr("ГЛАВЫ"), mp)
		_draw_list_tab(font, true, tr("ПИСЬМА"), mp)
	else:
		_head(font, _blk["chapters"], tr("ГЛАВЫ"))
	var lit: int = RollCall.lit() if show_letters else 0
	for i in _list_size():
		var r: Rect2 = _chapter_rect(i)
		var read: bool = _row_open(i)
		if (SevenLetters.FIRST_PAGE + i if show_letters else i) == selected:
			draw_rect(r, Color(0.22, 0.2, 0.12, 0.9))
		elif read and r.has_point(mp):
			draw_rect(r, Color(0.14, 0.14, 0.11, 0.9))
		var col: Color = Color(0.92, 0.88, 0.7) if read else Color(0.4, 0.4, 0.42)
		# Длинное название (по-английски «Where the Shadows Come From») — с «…», а не обрубком:
		# целиком оно стоит над текстом главы.
		var fs: int = UI.FONT["small"]
		var pad: float = 6.0
		if show_letters:
			# Значок края — тот же, что на карте полётов и на доске почты.
			Biomes.draw_mark(self, Vector2(r.position.x + 5.0, floorf(r.get_center().y - 4.0)), SevenLetters.LANDS[i])
			pad = 20.0
		var room: float = r.size.x - pad - 2.0
		var seat: int = RollCall.seat_of(i)
		if show_letters and seat >= 0 and ((lit >> seat) & 1) != 0:
			# Отозвался на сигнал: тот же огонёк, что над ядром и в телескопе.
			RollCallFx.star(self, Vector2(r.end.x - 9.0, floorf(r.get_center().y)), RollCall.tone(seat), 4.0)
			room -= 18.0
		draw_string(font, r.position + Vector2(pad, floorf(r.size.y * 0.5) + 5.0),
				fit_line(font, letter_label(i) if show_letters else chapter_label(i), fs, room),
				HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _draw_list_tab(font: Font, letters: bool, label: String, mp: Vector2) -> void:
	var r: Rect2 = list_tab_rect(letters)
	var on: bool = letters == show_letters
	draw_rect(r, Color(0.24, 0.21, 0.12) if on else (Color(0.16, 0.16, 0.13) if r.has_point(mp) else Color(0.12, 0.12, 0.10)))
	draw_rect(r, C_GOLD if on else C_FRAME, false, 1.0)
	draw_string(font, r.position + Vector2(0, floorf(r.size.y * 0.5) + 5.0), label, HORIZONTAL_ALIGNMENT_CENTER, r.size.x,
			UI.FONT["small"], C_GOLD if on else Color(0.8, 0.76, 0.6))


## Заголовок страницы — основным кеглем; длинный (на другом языке) — мелким, и только потом с «…». Под ним
## подпись: кто писал.
func _draw_page_head(font: Font, r: Rect2, head: String, meta: String) -> void:
	var fs: int = UI.FONT["body"]
	if font.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > r.size.x:
		fs = UI.FONT["small"]
	draw_string(font, r.position + Vector2(0, 16), fit_line(font, head, fs, r.size.x), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, C_GOLD)
	draw_string(font, r.position + Vector2(0, 34), meta, HORIZONTAL_ALIGNMENT_LEFT, r.size.x, UI.FONT["small"],
			Color(0.6, 0.62, 0.68))


## Письмо — листок бумаги из кусочков: найденные с текстом, вместо остальных — пустое место в рамке.
func _draw_letter(font: Font, r: Rect2, land: int) -> void:
	var who: Dictionary = Lore.letter_author(land)
	_draw_page_head(font, r, Lore.letter_title(land), "%s, %s" % [String(who["full"]), tr(String(who["role"]))])
	var fs: int = UI.FONT["small"]
	var top: float = font.get_ascent(fs)
	var at: Vector2 = r.position + Vector2(0.0, 46.0)
	for piece in letter_pieces(land, r.size.x):
		var box: Rect2 = Rect2(at, Vector2(r.size.x, float(piece["h"])))
		var pad: Vector2 = Vector2(PIECE_PAD, PIECE_PAD)
		var ink: Color = SpeechBubble.C_INK
		match String(piece["kind"]):
			"piece":
				draw_rect(box, LetterMarks.C_PAPER)
				_draw_tear(box.position.y, box)
				_draw_tear(box.end.y, box)
			"hole":
				ink = Color(0.55, 0.55, 0.58)
				draw_rect(box, Color(0.3, 0.29, 0.24), false, 1.0)
			"sign":
				ink = C_GOLD
				pad = Vector2(0.0, 8.0)
			"twin":
				ink = C_TWIN
				pad = Vector2(0.0, 4.0)
		draw_multiline_string(font, at + pad + Vector2(0.0, top), String(piece["text"]), HORIZONTAL_ALIGNMENT_LEFT,
				box.size.x - 2.0 * pad.x, fs, int(piece["lines"]), ink)
		at.y = box.end.y + float(piece["gap"])


## Рваный край кусочка на высоте y: зубчики через один.
func _draw_tear(y: float, box: Rect2) -> void:
	var x: float = box.position.x
	while x + 4.0 <= box.end.x:
		draw_rect(Rect2(x, y - 1.0, 4.0, 2.0), LetterMarks.C_FOLD)
		x += 8.0


func _draw_text(font: Font) -> void:
	var r: Rect2 = _blk["text"]
	var x: float = r.position.x
	var y: float = r.position.y
	if selected >= SevenLetters.FIRST_PAGE:
		_draw_letter(font, r, selected - SevenLetters.FIRST_PAGE)
		return
	if selected < 0:
		draw_string(font, Vector2(x, y + 14), tr("СТРАНИЦ ПОКА НЕТ"), HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["small"], C_HEAD)
		draw_multiline_string(font, Vector2(x, y + 38),
				tr("Семеро котиков первыми пришли на этот луг и оставили тебе дневник. Его главы хранят терминалы: два у лагеря и семь в старых мастерских под землёй. Держи E у терминала — прочитаешь главу."),
				HORIZONTAL_ALIGNMENT_LEFT, r.size.x, UI.FONT["small"], 5, Color(0.62, 0.65, 0.72))
		return
	var author: Dictionary = Lore.chapter_author(selected)
	var meta: String = Lore.chapter_place(selected)
	if not author.is_empty():
		meta = "%s, %s · %s" % [String(author["full"]), tr(String(author["role"])), meta]
	_draw_page_head(font, r, tr("Глава %d. %s") % [selected + 1, Lore.chapter_title(selected)], meta)
	# Строк — сколько помещается в блок: он посчитан под эту главу и эту ширину.
	var lines: int = maxi(1, int(floor((r.size.y - 46.0) / _line_h() + 0.05)))
	draw_multiline_string(font, Vector2(x, y + 58), HUD.device_words(Lore.chapter(selected)), HORIZONTAL_ALIGNMENT_LEFT,
			r.size.x, UI.FONT["small"], lines, Color(0.85, 0.87, 0.9))


## Подпись чертежа: короткое имя предмета на языке игрока, без «чертёж» и без «…».
func blueprint_caption(i: int) -> String:
	if i < 0 or i >= Game.blueprints.size():
		return ""
	return Tr.s(Game.blueprint_label(Game.blueprints[i]))


func _draw_blueprints(font: Font) -> void:
	var b: Rect2 = _blk["bp"]
	if not b.has_area():
		return   # телефон лёжа: письмо заняло и это место
	_head(font, b, tr("ЧЕРТЕЖИ"))
	if Game.blueprints.is_empty():
		draw_multiline_string(font, b.position + Vector2(0, HEAD + 14), tr("Читай терминалы (держи E) — они дают чертежи."),
				HORIZONTAL_ALIGNMENT_LEFT, b.size.x, UI.FONT["small"], 3, Color(0.5, 0.52, 0.56))
		return
	var icon: float = minf(BP_ICON, _bp_row - 8.0)
	for i in Game.blueprints.size():
		var r: Rect2 = blueprint_rect(i)
		if not r.has_area():
			continue
		draw_rect(r, Color(0.12, 0.13, 0.1, 0.9))
		draw_rect(r, Color(0.75, 0.68, 0.45, 0.55), false, 1.0)
		var id: int = IDs.I.id_of(Game.blueprints[i])
		var tex: ImageTexture = DB.item_texture(id) if id >= 0 else null
		if tex:
			draw_texture_rect(tex, Rect2(r.position + Vector2(4, floorf((r.size.y - icon) * 0.5)), Vector2(icon, icon)), false)
		# Имя — основным кеглем, если влезает в строку; длинное — мелким, но целиком.
		var cap: String = blueprint_caption(i)
		var room: float = r.size.x - icon - 16.0
		var fs: int = UI.FONT["body"]
		if font.get_string_size(cap, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > room:
			fs = UI.FONT["small"]
		draw_string(font, r.position + Vector2(icon + 12, floorf(r.size.y * 0.5) + float(fs) * 0.36), cap,
				HORIZONTAL_ALIGNMENT_LEFT, room, fs, Color(0.95, 0.93, 0.82))
	var hidden: int = Game.blueprints.size() - (bp_scroll + _bp_rows) * _bp_cols
	if _bp_max_scroll() > 0:
		var note: String = scroll_note(hidden)
		draw_string(font, Vector2(b.position.x, b.position.y + HEAD + _bp_rows * _bp_row + 12.0), note,
				HORIZONTAL_ALIGNMENT_LEFT, b.size.x, UI.FONT["small"], Color(0.6, 0.62, 0.68))


func _draw_fragments(font: Font) -> void:
	var r: Rect2 = _blk["notes"]
	var none: String = tr("Записок пока нет: они лежат в шкатулках теней.") if Tech.fragments.is_empty() else ""
	if r.size.y < HEAD + _line_h() * float(_wrap_lines(none, r.size.x) if none != "" else 1):
		return   # глава или письмо заняли всю колонку: записки — под следующей, покороче
	var x: float = r.position.x
	draw_line(Vector2(x, r.position.y - 6.0), Vector2(r.end.x, r.position.y - 6.0), Color(1, 1, 1, 0.1), 1.0)
	_head(font, r, tr("ЗАПИСКИ"))
	if none != "":
		draw_multiline_string(font, Vector2(x, r.position.y + HEAD + 14), none, HORIZONTAL_ALIGNMENT_LEFT, r.size.x,
				UI.FONT["small"], -1, Color(0.5, 0.52, 0.56))
		return
	# Свежие — сверху; колесо и палец листают вглубь. Записка занимает столько строк,
	# сколько ей нужно при этой ширине (не больше трёх); рисуем только те, что целиком.
	var y: float = r.position.y + HEAD + 14.0
	var i: int = Tech.fragments.size() - 1 - frag_scroll
	var lh: float = _line_h()
	while i >= 0:
		var text: String = "— " + Lore.read(String(Tech.fragments[i]))
		var hgt: float = font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, r.size.x, UI.FONT["small"]).y
		var lines: int = clampi(int(ceil(hgt / lh - 0.05)), 1, 3)
		if y - 14.0 + lines * lh > r.end.y + 2.0:
			break
		draw_multiline_string(font, Vector2(x, y), text, HORIZONTAL_ALIGNMENT_LEFT, r.size.x, UI.FONT["small"], lines,
				Color(0.75, 0.77, 0.8))
		y += lines * lh + 4.0
		i -= 1
