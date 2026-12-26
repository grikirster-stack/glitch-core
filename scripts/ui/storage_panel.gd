class_name StoragePanel
extends Control
## Окно склада (E у доски склада; docs/rocket.md). Крупно и по-детски:
##   * куда летим — ◀ биом ▶ (только открытые) и что там;
##   * список груза: картинка, имя, «12 / 30» и полоска; собрано — зелёная галочка;
##   * у неполной строки справа — кнопка с ценой в рыбках (CargoBuy): второе нажатие подряд покупает
##     недостающее, посылка приходит в сундуки склада, одна за смену;
##   * внизу — большая кнопка: в рюкзаке есть груз из списка — «СЛОЖИТЬ ГРУЗ», всё собрано —
##     «ПОСТРОИТЬ КОТОЛЁТ», иначе — подсказка, куда класть (сундуки не дальше 8 клеток от доски).
## Состояние — из Game.voyage (у клиента — кадр ROCKET), кнопки — команды Voyage.
## Открытое окно блокирует ввод в мир, как инвентарь (UI.blocking()).

## Наименьшая раскладка: ПК, телефон лёжа (ниже — зато крупнее), экран стоя. Окно занимает
## весь экран (UI.place_window): лёжа — груз слева, цель и кнопка справа; стоя — колонкой.
const MIN_DESK: Vector2 = Vector2(760, 420)
const MIN_WIDE: Vector2 = Vector2(760, 360)
const MIN_TALL: Vector2 = Vector2(520, 620)
## Шире и выше окно не растягивается — излишек уходит в поля.
const MAX_COLS: Vector2 = Vector2(1040, 620)
const MAX_TALL: Vector2 = Vector2(640, 980)
## Строка груза: от и до (зависит от того, сколько строк и места).
const ROW_MIN: float = 30.0
const ROW_MAX: float = 52.0
const ICON: float = 30.0
## Полоска груза уже этой не рисуется: счёт рядом говорит то же самое.
const BAR_MIN: float = 24.0
const C_BG: Color = Color(0.07, 0.08, 0.11, 0.96)
const C_EDGE: Color = Color(0.95, 0.62, 0.32, 0.9)
const C_TEXT: Color = Color(0.96, 0.93, 0.85)
const C_DIM: Color = Color(0.62, 0.64, 0.7)
const C_OK: Color = Color(0.45, 0.9, 0.5)
const C_BAR: Color = Color(0.95, 0.75, 0.3)
const C_BTN: Color = Color(0.85, 0.32, 0.24)
const C_BTN_OFF: Color = Color(0.3, 0.3, 0.34)

var player = null
## Строка обратной связи под кнопкой (почему нельзя, что вышло).
var note: String = ""
var _note_t: float = 0.0
## Груз только что сложен: кнопка становится «Построить», и второй щелчок подряд её нажал бы.
const PUT_PAUSE_MS: int = 700
var _put_ms: int = -PUT_PAUSE_MS
## Кнопка «докупить» у строки груза: ширина столбца, сколько секунд ждём второго нажатия и какая строка его ждёт.
const BUY_W: float = 78.0
const BUY_ASK: float = 5.0
## Место кошелька в подвале окна, пока есть что докупить.
const WALLET_W: float = 86.0
const C_BUY: Color = Color(0.2, 0.36, 0.5)
const C_ASK: Color = Color(0.25, 0.58, 0.32)
var _ask: int = IDs.I.NONE
var _ask_cost: int = 0
var _ask_t: float = 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false


func open(p) -> void:
	player = p
	note = ""
	_ask = IDs.I.NONE
	visible = true
	if Game.voyage != null and not Game.voyage.changed.is_connected(queue_redraw):
		Game.voyage.changed.connect(queue_redraw)
	queue_redraw()


func close() -> void:
	visible = false


func _process(delta: float) -> void:
	if not visible:
		return
	if _note_t > 0.0:
		_note_t -= delta
		if _note_t <= 0.0:
			note = ""
	if _ask_t > 0.0:
		_ask_t -= delta
		if _ask_t <= 0.0:
			_ask = IDs.I.NONE
	# Отошёл от доски или доски нет — окно само закрывается.
	var v = Game.voyage
	if v == null or player == null or not is_instance_valid(player) or v.board_cell.x < 0 \
			or World.cell_to_world(v.board_cell).distance_to(player.global_position) > 90.0:
		close()
		return
	queue_redraw()


## Наименьший размер окна для места room (px холста): по нему UI подбирает коэффициент.
static func min_size(room: Vector2, touch: bool) -> Vector2:
	if room.y > room.x * 1.1:
		return MIN_TALL
	return MIN_WIDE if touch else MIN_DESK


## Раскладка: окно, блок груза и блок цели с кнопкой (координаты окна).
var _pr: Rect2 = Rect2(Vector2.ZERO, MIN_DESK)
var _cargo: Rect2 = Rect2()
var _side: Rect2 = Rect2()
var _tall: bool = false
var _lay_key: Array = []


func _layout() -> void:
	var key: Array = [size, scale.x * UI.ui_scale, UI.touch_on]
	if key == _lay_key:
		return
	_lay_key = key
	var room: Vector2 = UI.window_room().size
	_tall = room.y > room.x * 1.1
	_pr = UI.window_rect(self, MAX_TALL if _tall else MAX_COLS)
	_pr.size = _pr.size.max(min_size(room, UI.touch_on))
	var o: Vector2 = _pr.position
	var top: float = o.y + 58.0
	var bottom: float = o.y + _pr.size.y - 30.0
	if _tall:
		# Стоя: цель сверху, груз посередине, кнопка внизу.
		_side = Rect2(o.x + 16.0, top, _pr.size.x - 32.0, bottom - top)
		_cargo = Rect2(o.x + 16.0, top + 100.0, _pr.size.x - 32.0, bottom - top - 100.0 - 118.0)
	else:
		var cw: float = floorf((_pr.size.x - 32.0 - 24.0) * 0.58)
		_cargo = Rect2(o.x + 16.0, top, cw, bottom - top)
		_side = Rect2(_cargo.end.x + 24.0, top, _pr.size.x - 32.0 - 24.0 - cw, bottom - top)


func _o() -> Vector2:
	_layout()
	return _pr.position


func _panel_pos() -> Vector2:
	return _o()


func _panel_size() -> Vector2:
	_layout()
	return _pr.size


func close_rect() -> Rect2:
	var s: Vector2 = Vector2(48.0, 44.0) if UI.touch_on else Vector2(36.0, 36.0)
	return Rect2(_o() + Vector2(_pr.size.x - 12.0 - s.x, 7.0), s)


## Стрелки выбора края — по краям блока цели, в его верхней строке.
func prev_rect() -> Rect2:
	_layout()
	return Rect2(_side.position, Vector2(44.0, 44.0))


func next_rect() -> Rect2:
	_layout()
	return Rect2(Vector2(_side.end.x - 44.0, _side.position.y), Vector2(44.0, 44.0))


## Большая кнопка — внизу блока цели, во всю его ширину.
func build_rect() -> Rect2:
	_layout()
	return Rect2(Vector2(_side.position.x, _side.end.y - 56.0), Vector2(_side.size.x, 56.0))


func _gui_input(event: InputEvent) -> void:
	var pos: Vector2 = UI.press_pos(event)
	if pos != Vector2.INF:
		click(pos)
		accept_event()


## Клик или тап по окну (сценарии зовут напрямую).
func click(pos: Vector2) -> void:
	var v = Game.voyage
	if v == null:
		return
	if close_rect().has_point(pos):
		close()
		return
	if prev_rect().has_point(pos) or next_rect().has_point(pos):
		var b: String = v.cycle_target(-1 if prev_rect().has_point(pos) else 1)
		if b != "":
			_say(v.pick_target(player, b))
		Sfx.play("pickup", -12.0, 1.2)
		return
	if build_rect().has_point(pos):
		build()
		return
	for id in v.cargo_need:
		if buy_cost(int(id)) > 0 and buy_rect(int(id)).has_point(pos):
			buy(int(id))
			return


## Высота строки груза: строки делят высоту блока, но не выше ROW_MAX.
func _row_h() -> float:
	return clampf(floorf(_cargo.size.y / float(maxi(Game.voyage.cargo_need.size(), 1))), ROW_MIN, ROW_MAX)


## Сколько рыбок стоит недостающее в строке id (0 — кнопки нет).
func buy_cost(id: int) -> int:
	if player == null or not is_instance_valid(player) or player.inv == null:
		return 0
	return CargoBuy.cost(Game.voyage, id, player.inv)


## Есть ли в списке хоть одна строка с кнопкой: тогда под столбец кнопок отдано место.
func _sells() -> bool:
	for id in Game.voyage.cargo_need:
		if buy_cost(int(id)) > 0:
			return true
	return false


## Кнопка «докупить» строки id — у правого края груза.
func buy_rect(id: int) -> Rect2:
	_layout()
	var row: float = _row_h()
	var at: int = Game.voyage.cargo_need.keys().find(id)
	return Rect2(_cargo.end.x - BUY_W, _cargo.position.y + row * float(at) + 2.0, BUY_W, row - 4.0)


## Первое нажатие спрашивает, второе подряд — покупает. Цена за это время сменилась — спросить снова.
func buy(id: int) -> void:
	var sum: int = buy_cost(id)
	if sum == 0:
		return
	var no: String = CargoBuy.denial(Game.voyage, sum if Game.scenario_mode and not Game.fish_in_scenario else Game.wallet(), sum)
	if no != "":
		_ask = IDs.I.NONE
		_say(no)
		return
	if _ask != id or _ask_cost != sum:
		_ask = id
		_ask_cost = sum
		_ask_t = BUY_ASK
		_say(Tr.pack("Нажми ещё раз — придёт %s за %s", [CargoBuy.parcel(id, CargoBuy.missing(Game.voyage, id, player.inv)), CityShop.price_text(sum)]))
		_note_t = BUY_ASK
		Sfx.play("pickup", -12.0, 1.2)
		return
	_ask = IDs.I.NONE
	player.cargo_buy(id, _say)


## Большая кнопка: сложить груз из рюкзака, а когда он собран — построить котолёт.
func build() -> void:
	var v = Game.voyage
	if v == null or Time.get_ticks_msec() - _put_ms < PUT_PAUSE_MS:
		return
	if v.can_put_cargo():
		_put_ms = Time.get_ticks_msec()
		_say(v.put_cargo(player))
		return
	var said: String = v.build_rocket(player)
	if said == "" and Net.is_authority() and v.is_loaded():
		close()
		return
	_say(said)


func _say(s: String) -> void:
	if s == "":
		return
	note = Tr.shown(s)   # ответ котолёта — ключ или строка с подстановкой (Tr.pack): переводит окно
	_note_t = 4.0
	queue_redraw()


## Счёт в строке груза: «3 / 4», собрано — «✓ 4 / 4», отдано — «✓ в трюме».
static func count_text(have: int, need: int, loaded: bool) -> String:
	if loaded:
		return Tr.s("✓ в трюме")
	return ("✓ " if have >= need else "") + "%d / %d" % [have, need]


func _draw() -> void:
	var v = Game.voyage
	if v == null:
		return
	_layout()
	var o: Vector2 = _pr.position
	var font: Font = ThemeDB.fallback_font
	var fb: int = UI.FONT["body"]
	var fs: int = UI.FONT["small"]
	# Окно на весь экран: мир за ним гаснет, чтобы узкие поля по краям не отвлекали.
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.03, 0.05, 0.6))
	draw_rect(_pr, Color(C_BG, 1.0))
	draw_rect(_pr, C_EDGE, false, 2.0)
	var cr: Rect2 = close_rect()
	var in_port: bool = bool(v.port_mode())
	draw_string(font, o + Vector2(16, 36), title_text(in_port),
			HORIZONTAL_ALIGNMENT_LEFT, cr.position.x - o.x - 28.0, UI.FONT["title"] - 6, C_TEXT)
	draw_rect(cr, Color(0.16, 0.14, 0.12))
	draw_rect(cr, C_EDGE, false, 1.0)
	var cc: Vector2 = cr.get_center()
	draw_line(cc - Vector2(8, 8), cc + Vector2(8, 8), C_TEXT, 3.0)
	draw_line(cc + Vector2(8, -8), cc + Vector2(-8, 8), C_TEXT, 3.0)
	# Куда летим.
	var tb: String = v.target_biome()
	for r in [prev_rect(), next_rect()]:
		draw_rect(r, Color(0.18, 0.18, 0.22))
		draw_rect(r, C_EDGE, false, 1.0)
	_arrow(prev_rect(), -1)
	_arrow(next_rect(), 1)
	var mid: Rect2 = Rect2(prev_rect().end.x + 10.0, prev_rect().position.y, next_rect().position.x - prev_rect().end.x - 20.0, 44.0)
	var dest: Array = dest_texts(v, tb)
	if tb != "":
		var tbiome: String = String(v.dest_biome(tb))
		draw_rect(Rect2(mid.position + Vector2(0, 10), Vector2(24, 24)), Biomes.COLORS.get(tbiome, Color.WHITE))
		var head: String = String(dest[0])
		var head_size: int = fb
		if Voyage.is_link(tb):
			# Название чужого мира длиннее имён биомов: «Летим в» уходит в строку ниже, а шрифт
			# ужимается, пока название не влезет между стрелками («Космосклон» обрезался).
			while head_size > fs and font.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, head_size).x > mid.size.x - 32.0:
				head_size -= 1
		draw_string(font, mid.position + Vector2(32, 28), head, HORIZONTAL_ALIGNMENT_LEFT, mid.size.x - 32, head_size, C_TEXT)
		# Что там — под стрелками, во всю ширину блока и с переносом: в строке между
		# стрелками длинное описание обрезалось.
		draw_multiline_string(font, Vector2(_side.position.x, mid.end.y + 22.0), String(dest[1]), HORIZONTAL_ALIGNMENT_LEFT,
				_side.size.x, fs, 3, C_DIM)
	else:
		draw_string(font, mid.position + Vector2(0, 28), String(dest[0]), HORIZONTAL_ALIGNMENT_LEFT, mid.size.x, fb, C_DIM)
	var ids: Array = v.cargo_need.keys()
	var row: float = _row_h()
	var icon: float = minf(ICON + (4.0 if row >= 44.0 else 0.0), row - 6.0)
	var x: float = _cargo.position.x
	var sells: bool = _sells()
	var cw: float = _cargo.size.x - (BUY_W + 8.0 if sells else 0.0)
	# Груз уже отдан: сундук к этому мигу пуст, и «0 / 4» читалось бы как «билета нет».
	var loaded: bool = bool(v.is_loaded())
	var count_w: float = 124.0 if loaded else 104.0
	# Имени — столько, сколько просит самое длинное (не больше 70 % места), полоске — остальное:
	# при равных долях «Железная руда» обрезалась на узком экране.
	var name_w: float = 0.0
	for id in ids:
		name_w = maxf(name_w, font.get_string_size(tr(DB.item_name(int(id))), HORIZONTAL_ALIGNMENT_LEFT, -1, fb).x + 6.0)
	var free_w: float = cw - icon - 12.0 - count_w - 16.0
	name_w = minf(name_w, free_w if sells else floorf(free_w * 0.7))   # со столбцом кнопок имя важнее полоски
	var y: float = _cargo.position.y
	if ids.is_empty() and in_port and bool(v.ticket_free()):
		# Порт с рейсами даром: список пуст не по ошибке — так записано в файле мира.
		draw_multiline_string(font, Vector2(x, y + 28.0), tr("Билет не нужен: из этого порта котолёт возит даром."),
				HORIZONTAL_ALIGNMENT_LEFT, cw, fb, 3, C_DIM)
	for id in ids:
		var need: int = int(v.cargo_need[id])
		var have: int = need if loaded else mini(int(v.cargo_have.get(id, 0)), need)
		var done: bool = have >= need
		var mid_y: float = y + floorf(row * 0.5)
		var tex: ImageTexture = DB.item_texture(int(id))
		if tex:
			draw_texture_rect(tex, Rect2(Vector2(x + 2.0, mid_y - floorf(icon * 0.5)), Vector2(icon, icon)), false)
		var title: String = tr(DB.item_name(int(id)))
		draw_string(font, Vector2(x + icon + 12.0, mid_y + 7.0), title, HORIZONTAL_ALIGNMENT_LEFT, name_w, name_size(font, title, name_w),
				C_OK if done else C_TEXT)
		var bar: Rect2 = Rect2(x + icon + 12.0 + name_w + 8.0, mid_y - 7.0, cw - icon - 12.0 - name_w - 8.0 - count_w - 8.0, 14.0)
		if bar.size.x >= BAR_MIN:
			draw_rect(bar, Color(0.18, 0.17, 0.16))
			draw_rect(Rect2(bar.position, Vector2(bar.size.x * float(have) / float(maxi(need, 1)), bar.size.y)),
					C_OK if done else C_BAR)
		draw_string(font, Vector2(x + cw - count_w, mid_y + 7.0), count_text(have, need, loaded),
				HORIZONTAL_ALIGNMENT_RIGHT, count_w, fb, C_OK if done else C_TEXT)
		var sum: int = buy_cost(int(id))
		if sum > 0:
			_draw_buy(buy_rect(int(id)), int(id), sum, font, fb)
		y += row
	# Кнопка и подсказка над ней.
	var br: Rect2 = build_rect()
	var button: Array = button_texts(v, UI.touch_on)
	var caption: String = String(button[0])
	var hint: String = String(button[1])
	var can: bool = bool(button[2])
	draw_rect(br, C_BTN if can else C_BTN_OFF)
	draw_rect(br, Color(1, 1, 1, 0.5) if can else Color(1, 1, 1, 0.15), false, 2.0)
	draw_string(font, br.position + Vector2(0, floorf(br.size.y * 0.5) + 7.0), caption, HORIZONTAL_ALIGNMENT_CENTER, br.size.x,
			caption_size(font, caption, br.size.x), Color.WHITE if can else C_DIM)
	# Подсказка — столько строк, сколько нужно при этой ширине (до четырёх), над кнопкой.
	var said: String = note if note != "" else hint
	var lines: int = clampi(int(ceil(font.get_multiline_string_size(said, HORIZONTAL_ALIGNMENT_LEFT, br.size.x, fs).y
			/ font.get_height(fs) - 0.05)), 1, 4)
	draw_multiline_string(font, Vector2(br.position.x, br.position.y - 12.0 - float(lines - 1) * font.get_height(fs)), said,
			HORIZONTAL_ALIGNMENT_LEFT, br.size.x, fs, lines, Color(1.0, 0.85, 0.55) if note != "" else C_DIM)
	draw_string(font, o + Vector2(16, _pr.size.y - 9), footer_text(UI.touch_on), HORIZONTAL_ALIGNMENT_LEFT,
			_pr.size.x - 32.0 - (WALLET_W if sells else 0.0), fs, C_DIM)
	if sells:   # сколько рыбок в кошельке — рядом с ценами
		draw_string(font, o + Vector2(_pr.size.x - 16.0 - WALLET_W, _pr.size.y - 9), str(Game.wallet()),
				HORIZONTAL_ALIGNMENT_RIGHT, WALLET_W - 26.0, fs, C_TEXT)
		_draw_fish(o + Vector2(_pr.size.x - 30.0, _pr.size.y - 14), Color(1.0, 0.72, 0.35))


## Кегль имени строки: обычный, а длинному имени — меньше, пока не влезет в w (не мельче подписи).
static func name_size(font: Font, title: String, w: float) -> int:
	var fit: int = UI.FONT["body"]
	while fit > int(UI.FONT["small"]) and font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fit).x > w:
		fit -= 1
	return fit


## Кегль надписи большой кнопки: крупный, а длинной — меньше, пока не влезет в w: «Построить котолёт»
## по-испански и по-португальски шире самой узкой кнопки, и край слова срезало.
static func caption_size(font: Font, caption: String, w: float) -> int:
	var fit: int = UI.FONT["body"] + 2
	while fit > int(UI.FONT["small"]) and font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fit).x > w - 8.0:
		fit -= 1
	return fit


## Кнопка «докупить»: цена и рыбка; ждёт второго нажатия — зелёная с галочкой; сейчас нельзя — серая.
func _draw_buy(r: Rect2, id: int, sum: int, font: Font, fb: int) -> void:
	var asks: bool = _ask == id
	var wallet: int = sum if Game.scenario_mode and not Game.fish_in_scenario else Game.wallet()
	var can: bool = CargoBuy.denial(Game.voyage, wallet, sum) == ""
	draw_rect(r, C_ASK if asks else (C_BUY if can else C_BTN_OFF))
	draw_rect(r, Color(1, 1, 1, 0.5) if can else Color(1, 1, 1, 0.15), false, 1.0)
	var ink: Color = Color.WHITE if can else C_DIM
	var text: String = ("✓ %d" if asks else "%d") % sum
	var wide: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fb).x
	var x: float = r.position.x + floorf((r.size.x - wide - 24.0) * 0.5)
	draw_string(font, Vector2(x, r.get_center().y + 7.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fb, ink)
	_draw_fish(Vector2(x + wide + 14.0, r.get_center().y), Color(1.0, 0.72, 0.35) if can else C_DIM)


func _draw_fish(c: Vector2, fish: Color) -> void:
	draw_colored_polygon(PackedVector2Array([c + Vector2(-8, 0), c + Vector2(-3, -5), c + Vector2(3, -4), c + Vector2(6, 0),
			c + Vector2(3, 4), c + Vector2(-3, 5)]), fish)
	draw_colored_polygon(PackedVector2Array([c + Vector2(5, 0), c + Vector2(11, -5), c + Vector2(11, 5)]), fish)
	draw_circle(c + Vector2(-4, -1), 1.2, Color(0.1, 0.1, 0.12))


## Заголовок окна: доска склада или доска порта.
static func title_text(in_port: bool) -> String:
	return Tr.s("ПОРТ — билет на котолёт") if in_port else Tr.s("СКЛАД — груз для котолёта")


## Куда летим: [заголовок между стрелками, что там — под ними]. Цели нет — [«лететь некуда», ""].
## Цель — соседний мир: в заголовке только его название (оно длинное), остальное — ниже.
static func dest_texts(v, tb: String) -> Array:
	if tb == "":
		return [Tr.s("Лететь пока некуда"), ""]
	var lap: bool = bool(v.planet_locked())
	var world: bool = Voyage.is_link(tb)   # созвездие: цель — мир соседней службы
	var head: String = Tr.s("Облёт планеты") if lap else Tr.s("Летим в «%s»") % Tr.s(String(v.dest_name(tb)))
	if world:
		head = Tr.quote(Tr.s(String(v.dest_name(tb))))   # мир сервера из «Наших миров» — на языке игрока
	var blurb: String = Tr.s("Там: %s.") % Tr.s(String(Biomes.BLURBS.get(String(v.dest_biome(tb)), "")))
	if lap:
		blurb = Tr.s("Этот сервер живёт в одном краю: котолёт взлетит, облетит «%s» и сядет на место. Летят те, кто в кабине.") \
				% Tr.s(Biomes.name_of(tb))
	elif world:
		blurb = world_blurb(v, tb, blurb)
	elif v.visited.has(tb):
		blurb = Tr.s("Маршрут открыт. %s") % blurb
	return [head, blurb]


## Большая кнопка и подсказка над ней: [надпись, подсказка, можно ли нажать]. touch — экран
## телефона: «[E]» в подсказке становится «кнопка E».
static func button_texts(v, touch: bool) -> Array:
	var in_port: bool = bool(v.port_mode())
	var can: bool = bool(v.cargo_ready) and not v.is_loaded()
	var caption: String = Tr.s("ЗАГРУЗИТЬ КОТОЛЁТ!") if v.rocket_cell.x >= 0 else Tr.s("ПОСТРОИТЬ КОТОЛЁТ!")
	var hint: String = Tr.s("Клади груз в сундуки рядом с доской (до %d клеток). Носите вместе!") % Voyage.STORE_RADIUS
	if in_port:
		caption = Tr.s("ОТДАТЬ БИЛЕТ!")
		hint = Tr.s("Билет — то, что в списке. Клади в сундук у доски: кто принёс, тот и везёт всех, кто в кабине.")
	if v.is_loaded():
		caption = Tr.s("ГРУЗ В ТРЮМЕ")
		hint = Tr.s("Заправь котолёт (Радужное ядро рядом), потом все на борт — и красная кнопка.")
		if in_port:
			caption = Tr.s("БИЛЕТ НЕ НУЖЕН") if bool(v.ticket_free()) else Tr.s("БИЛЕТ В ТРЮМЕ")
			hint = Tr.s("Котолёт порта заправлен. Садись в кабину — и красная кнопка.")
		elif float(v.fuel) >= 1.0:
			hint = Tr.s("Бак полон. Все, кто летит, — в кабину, и красная кнопка.")
		can = false
	elif v.store_chests().is_empty() and Net.is_authority():
		hint = Tr.s("Поставь сундуки рядом с доской — это и есть склад.")
	elif v.can_put_cargo():
		caption = Tr.s("СЛОЖИТЬ ГРУЗ!")
		hint = Tr.s("Из рюкзака на склад: %s") % v._cargo_in_bag()
		can = true
	if touch:
		hint = hint.replace("[E]", Tr.s("кнопка E"))
	return [caption, hint, can]


## Подвал окна: как выбрать цель и как закрыть.
static func footer_text(touch: bool) -> String:
	return Tr.s("Тап по стрелкам — куда летим   × — закрыть") if touch \
			else Tr.s("ЛКМ по стрелкам — куда летим   E / Esc — закрыть")


## Что написано под стрелками, когда цель — соседний мир: рейса нет — почему; есть — что там и
## что рюкзак там свой; сосед того мира чего-то ждёт — что именно (книга миров, ADR-009 § 7): это
## отправляют почтой, рюкзак туда не летит. place — «Там: …» о краю того мира.
static func world_blurb(v, tb: String, place: String) -> String:
	var why: String = String(v.link_block(tb))
	if why != "":
		return Tr.s("Соседний мир сейчас %s — рейса пока нет. Выбери другой стрелками или загляни позже.") % Tr.s(why)
	var wants: String = Voyage.orders_text(v.link_of(tb).get("orders", []))
	if wants != "":
		return Tr.s("Летим в соседний мир. Там ждут: %s — это отправляют почтовой ракетой. Летят те, кто в кабине; рюкзак там свой.") % wants
	return Tr.s("Летим в соседний мир. %s Летят те, кто в кабине; рюкзак там свой.") % place


func _arrow(r: Rect2, dir: int) -> void:
	var c: Vector2 = r.get_center()
	var pts: PackedVector2Array = PackedVector2Array([c + Vector2(8.0 * dir, 0.0), c + Vector2(-6.0 * dir, -10.0),
			c + Vector2(-6.0 * dir, 10.0)])
	draw_colored_polygon(pts, C_TEXT)
