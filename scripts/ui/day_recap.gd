extends PanelContainer
## Карточка рассвета поверх HUD. Мир продолжает идти. Когда открыт подарок,
## рюкзак или пауза, время чтения сохраняется. Крестик закрывает только карточку.

const SHOW_TIME: float = 12.0
const WIDTH: float = 438.0
const WIDE: float = 580.0
const GOLD: Color = Color("#ffda82")
const MINT: Color = Color("#93f3ca")

var title: Label
var reward: Label
var facts: Label
var goal: Label
var close: Button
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
	title = _line(rows, GOLD, 19)
	reward = _line(rows, Color.WHITE, 16)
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
	var w: float = minf(WIDE if busy and hud.size.y < 440.0 else WIDTH, hud.size.x - 24.0)
	if w <= 0.0:
		return
	if _width != w or not visible:
		_width = w
		# До первой раскладки ширина меток нулевая. Задаём её до текста, иначе
		# первая высота считается по одному слову в строке и не уменьшается.
		for label in [title, reward, facts, goal]:
			label.size.x = w - 24.0 - 6.0 - close.custom_minimum_size.x
		_fill(hud)
		custom_minimum_size.x = w
		show()
	# После переноса строк и при повороте телефона контейнер может стать ниже.
	reset_size()
	var top: float = minf(78.0, hud.size.y * 0.5 - size.y - 28.0)
	position = Vector2(roundf((hud.size.x - size.x) * 0.5), roundf(maxf(6.0, top)))
	_left -= delta
	if _left <= 0.0:
		dismiss()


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
	var done: PackedStringArray = []
	for pair in Game.SHIFT_WORDS:
		var key: String = pair[0]
		if not counts.has(key) or (key == "fish" and int(counts[key]) <= int(_report["bonus"])):
			continue
		if key == "fish":
			done.append(Tr.s("Рыбок за день +%d") % int(counts[key]))
		else:
			done.append(Tr.s(String(pair[1])) % int(counts[key]))
	facts.text = "  ·  ".join(done)
	facts.visible = not done.is_empty()
	# Берём шаг текущего проекта после пересчёта целей нового дня. Не выдаём
	# второй квест и не отправляем игрока переживать уже закончившуюся ночь.
	hud._compute_tracker()
	sync_goal(hud)


## За время чтения уже можно успеть собрать последнее бревно.
func sync_goal(hud) -> void:
	var step: String = hud.card_text
	if hud.card_need > 1 and hud.card_have < hud.card_need:
		step += "  %d/%d" % [hud.card_have, hud.card_need]
	goal.text = Tr.s("Сегодня — %s") % step
	goal.visible = step != ""
