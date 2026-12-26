extends PanelContainer
## Карточка рассвета поверх HUD. Мир продолжает идти. Когда открыт подарок,
## рюкзак или пауза, время чтения сохраняется. Крестик закрывает только карточку.

const SHOW_TIME: float = 12.0
const WIDTH: float = 438.0
const WIDE: float = 580.0
## Экран ниже — телефон лёжа с крупным текстом: карточка шире и плотнее.
const LOW: float = 440.0
const GOLD: Color = Color("#ffda82")
const MINT: Color = Color("#93f3ca")

var title: Label
var reward: Label
## Вражда и ярмарка (FarmBoard.recap_line).
var rival: Label
var facts: Label
var goal: Label
var close: Button
var _rows: VBoxContainer
var _done: PackedStringArray = []
var _report: Dictionary = {}
var _left: float = 0.0
var _width: float = 0.0


func _ready() -> void:
	hide()
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 4
	var plate := StyleBoxFlat.new()
	plate.bg_color = Color("#132038f5")
	plate.border_color = Color("#cba25e")
	plate.set_border_width_all(2)
	plate.set_corner_radius_all(10)
	plate.set_content_margin_all(12.0)
	add_theme_stylebox_override("panel", plate)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	add_child(row)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(rows)
	_rows = rows
	title = _line(rows, GOLD, 19)
	reward = _line(rows, Color.WHITE, 16)
	rival = _line(rows, FarmBoard.Fair.NOTE_COLOR, 16)
	facts = _line(rows, Color("#c2d4eb"), 14)
	goal = _line(rows, MINT, 16)
	close = Button.new()
	close.text = "×"
	close.focus_mode = Control.FOCUS_NONE
	close.custom_minimum_size = Vector2(44, 44)
	close.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	close.pressed.connect(dismiss)
	row.add_child(close)


func _line(rows: VBoxContainer, tint: Color, px: int) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", px)
	label.add_theme_color_override("font_color", tint)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(label)
	return label


func dismiss() -> void:
	_left = 0.0
	hide()


func refresh(hud, delta: float) -> void:
	if Game.day_report.is_empty() or not Game.play_clock():
		dismiss()
		return
	if not is_same(_report, Game.day_report):
		_report = Game.day_report
		_left = SHOW_TIME
		_width = 0.0
	if _left <= 0.0:
		return
	if UI.blocking() or Game.state != Game.State.PLAYING or hud.quiet_card or not is_instance_valid(hud.player):
		hide()
		return
	# Если дел много, на низком экране раскладываем их в ширину, оставляя
	# середину экрана и героя на виду.
	var busy: bool = (_report["counts"] as Dictionary).size() > 3
	var low: bool = hud.size.y < LOW
	var w: float = minf(WIDE if busy and low else WIDTH, hud.size.x - 24.0)
	if w <= 0.0:
		return
	if _width != w or not visible:
		_width = w
		# До первой раскладки ширина меток нулевая. Задаём её до текста, иначе
		# первая высота считается по одному слову в строке и не уменьшается.
		for label in [title, reward, rival, facts, goal]:
			label.size.x = w - 24.0 - 6.0 - close.custom_minimum_size.x
		_rows.add_theme_constant_override("separation", 2 if low else 4)
		_fill(hud)
		custom_minimum_size.x = w
		show()
	# После переноса строк и при повороте телефона контейнер может стать ниже.
	reset_size()
	# Места над героем мало, а вражда важнее мелочей: убираем итоги дня с конца. Все они есть в ленте.
	while size.y > hud.size.y * 0.5 - 28.0 and _done.size() > 1:
		_done.remove_at(_done.size() - 1)
		facts.text = "  ·  ".join(_done)
		reset_size()
	var top: float = minf(78.0, hud.size.y * 0.5 - size.y - 28.0)
	var at: Vector2 = Vector2(roundf((hud.size.x - size.x) * 0.5), roundf(maxf(6.0, top)))
	position = Vector2(_beside_card(hud, at), at.y)
	_left -= delta
	if _left <= 0.0:
		dismiss()


## Карточку «Сейчас» и её «?» не закрываем, если справа от них хватает места до карты. Посередине
## экрана карточка утра срезала последние буквы цели.
func _beside_card(hud, at: Vector2) -> float:
	var near: Rect2 = hud.layout_rect("card")
	if not near.has_area():
		return at.x
	if hud.layout_rect("guide_help").has_area():
		near = near.merge(hud.layout_rect("guide_help"))
	if not near.intersects(Rect2(at, size)):
		return at.x
	var map: Rect2 = hud.layout_rect("map")
	var edge: float = (map.position.x if map.has_area() else hud.size.x) - 8.0
	var side: float = roundf(near.end.x + 8.0)
	return side if side + size.x <= edge else at.x


func _fill(hud) -> void:
	title.text = Tr.s("День %d завершён") % int(_report["day"])
	var counts: Dictionary = _report["counts"]
	var bonuses: PackedStringArray = []
	if int(_report["bonus"]) > 0:
		bonuses.append(Tr.s("За пережитую ночь +%d рыбки") % int(_report["bonus"]))
	var net: int = Farm.led_net(Farm.ledger_of(hud.player), "was")
	if net != 0:
		bonuses.append(Tr.s("Хозяйство %s") % ("%+d" % net))
	reward.text = "   ·   ".join(bonuses)
	reward.visible = not bonuses.is_empty()
	sync_rival(hud)
	_done.clear()
	for pair in Game.SHIFT_WORDS:
		var key: String = pair[0]
		if not counts.has(key) or (key == "fish" and int(counts[key]) <= int(_report["bonus"])):
			continue
		if key == "fish":
			_done.append(Tr.s("Рыбок за день +%d") % int(counts[key]))
		else:
			_done.append(Tr.s(String(pair[1])) % int(counts[key]))
	facts.text = "  ·  ".join(_done)
	facts.visible = not _done.is_empty()
	# Берём шаг текущего проекта после пересчёта целей нового дня. Не выдаём
	# второй квест и не отправляем игрока переживать уже закончившуюся ночь.
	hud._compute_tracker()
	sync_goal(hud)


## Гостю таблицу ярмарки шлёт хост: она может прийти позже рассвета, поэтому строка обновляется, пока
## карточка на экране.
func sync_rival(hud) -> void:
	rival.text = FarmBoard.recap_line(hud.player)
	rival.visible = rival.text != ""


## За время чтения уже можно успеть собрать последнее бревно.
func sync_goal(hud) -> void:
	var step: String = hud.card_text
	if hud.card_need > 1 and hud.card_have < hud.card_need:
		step += "  %d/%d" % [hud.card_have, hud.card_need]
	goal.text = Tr.s("Сегодня — %s") % step
	goal.visible = step != ""
