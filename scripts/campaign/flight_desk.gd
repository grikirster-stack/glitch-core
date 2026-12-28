extends CanvasLayer
const Tool = preload("res://scripts/campaign/flight_instrument.gd")
## Картинки табличек, доски заказов, саней и погрузки — вместо значка-заглушки.
const Pictures = preload("res://scripts/campaign/flight_pictures.gd")

var mission
var heading: Label
var body: Label
var status: Label
var choices: GridContainer
var drawing: Control
var panel: PanelContainer
var shade: ColorRect
var scroll: ScrollContainer
var page := ""
## Высота схемы. Раньше — 106 px на любой пульт: клетка карты выходила 13 px, подписи 11 px,
## и ребёнок разглядывал головоломку в щёлку (аудит 2026-12 § 10). Теперь высоту задаёт
## вид пульта (_diagram_height), а рисунок масштабируется под неё.
const DIAGRAM_MIN := 106.0
## Станция без схемы (ящик, табличка): только значок — места ему нужно немного.
const PLAIN_H := 64.0
## Ширина, под которую нарисованы картинки станций (самая широкая — два набора, ±132 px).
const DIAGRAM_W := 280.0


## Во сколько раз растёт картинка станции в области area: по высоте, но не шире области
## (#1436). Схемы с клетками и телескоп считаются сами.
static func picture_grow(area: Vector2) -> float:
	return minf(area.y/DIAGRAM_MIN,area.x/DIAGRAM_W)
const PANEL_W := 590.0
## Содержимое выше экрана (телефон, «Размер интерфейса» 250 %) — всё окно ужимается, пока
## схема и кнопки под ней не встанут на экран разом: листать окно посреди головоломки нельзя.
## Меньше MIN_SCALE не ужимаем — тогда остаётся прокрутка.
const MIN_SCALE := 1.0
const FIT_PASSES := 4
var shrink := 1.0
var fit_passes := 0
## Схема слева, кнопки справа: так окно ниже. Включается само, когда столбиком не влезает.
var split: BoxContainer
var wide := false
const WIDE_W := 780.0
const WIDE_MIN := 600.0
## Кнопка под палец выше мышиной.
const TOUCH_BUTTON_H := 44.0
## Окно не прыгает под пальцем (#1392). Пока открыта одна станция, строка ответа пульта и всё
## окно не становятся ниже, чем уже были: раньше ответ вышки «…С флажка А видно: искать надо
## справа» после шага терял строку, кнопки лабиринта уезжали вверх, и второе «Вниз» попадало в
## щель или на «Влево»; окно лужи после первой «Короткой» садилось ниже и вставало по центру
## заново. Новая станция, другой экран или размер интерфейса — меряем заново (_fit).
var held_status := 0.0
var held_height := 0.0
## Место под ответ пульта (#1449). Ответ на нажатие («Не тот…», «Мост: перекинешь…»)
## дописывается к строке пульта, и окно, уже вставшее во весь экран, не влезало: ужималось,
## и кнопки из одного столбца перескакивали в два прямо под пальцем. Окну с выбором (кнопок
## больше одной) место под две строки ответа даём с открытия: ответ ложится в него, кнопки
## стоят где стояли. Ужатие окна (_fit) это место не отнимает.
const ANSWER_LINES := 2
var answer_room := 0.0


func _ready() -> void:
	layer = 50
	shade = ColorRect.new()
	shade.color = Color("#101523d9")
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	shade.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel = PanelContainer.new()
	center.add_child(panel)
	var box := StyleBoxFlat.new()
	box.bg_color = Color("#262735")
	box.set_border_width_all(2)
	box.border_color = Color("#dba75f")
	for side in [SIDE_LEFT,SIDE_RIGHT,SIDE_TOP,SIDE_BOTTOM]: box.set_content_margin(side,12)
	panel.add_theme_stylebox_override("panel",box)
	scroll = ScrollContainer.new()
	panel.add_child(scroll)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(stack)
	heading = _label(stack,20,Color("#ffe2a8"))
	body = _label(stack,15,Color("#f3ecda"))
	# Схема и кнопки: друг под другом, а на широком низком экране (телефон лёжа) — рядом.
	split = BoxContainer.new()
	split.vertical = true
	stack.add_child(split)
	drawing = Diagram.new()
	drawing.host = self
	drawing.custom_minimum_size = Vector2(0,DIAGRAM_MIN)
	drawing.clip_contents = true
	drawing.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(drawing)
	var side := VBoxContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(side)
	status = _label(side,14,Color("#99e3d8"))
	choices = GridContainer.new()
	choices.columns = 2
	side.add_child(choices)
	var close := Button.new()
	close.text = "Закрыть"   # постоянная надпись кнопки: переводит движок (ADR-013 § 3.1.1)
	close.pressed.connect(func(): mission.close_station())
	stack.add_child(close)
	get_viewport().size_changed.connect(_refit)
	UI.ui_scale_changed.connect(_refit)
	_fit()
	hide()


## Окно под новый экран или новую станцию: ужатие (shrink) считается заново.
func _refit() -> void:
	shrink = 1.0
	fit_passes = 0
	wide = false
	_fit()


func _input(event: InputEvent) -> void:
	if not visible or mission.opened in ["","@journal"]: return
	# Крестовина геймпада — те же стрелки (docs/adr/0032-gamepad.md).
	var code: int = GamePad.arrow_of(GamePad.button_of(event))
	if event is InputEventKey and event.pressed: code = event.keycode
	if code == KEY_NONE: return
	var kind: String = mission.mechanism(mission.opened)
	var keys := []
	# Стрелки клавиатуры — те же кнопки пульта: карта и тележка, телескоп, ниши тёмного хода.
	if Tool.Field.handles(kind) or kind == "scope": keys = [KEY_LEFT,KEY_UP,KEY_DOWN,KEY_RIGHT]
	elif kind in Tool.Crossing.LIGHTS: keys = [KEY_LEFT,KEY_RIGHT]
	var i := keys.find(code)
	if i >= 0:
		mission.press(i)
		get_viewport().set_input_as_handled()


## Пульт, где работают стрелки клавиатуры (подсказка об этом — только с клавиатурой).
func _arrow_keys(kind: String) -> bool:
	return Tool.Field.handles(kind) or kind == "scope" or kind in Tool.Crossing.LIGHTS


func _diagram_height(kind: String) -> float:
	var want := DIAGRAM_MIN
	if Tool.Field.handles(kind): want = Tool.Field.rows(kind).size()*26.0+10.0
	elif kind in Tool.RAYS: want = 196.0
	elif kind == "scope": want = 176.0
	elif Tool.Crossing.handles(kind): want = 150.0
	elif kind in ["signal","observe","card","cat","crew","shutter","fault","glass"]: want = 128.0
	elif kind == "kit": want = 124.0
	# Своя картинка у таблички, доски, саней и погрузки — места ей как схеме, не как значку.
	elif is_instance_valid(mission) and Pictures.has(mission.opened,kind): want = DIAGRAM_MIN
	elif not kind in ["probe","guard","forge"]: want = PLAIN_H
	# Рядом с кнопками схеме достаётся вся высота окна, кроме заголовка, текста и «Закрыть».
	var room := shade.size.y-170.0 if wide else shade.size.y*0.42
	return minf(want,maxf(PLAIN_H,room))


func _fit() -> void:
	# Главу сняли со сцены, а узел живёт до конца кадра и ещё слышит сигнал «размер
	# интерфейса»: экрана у окна уже нет, мерить нечего.
	if not is_inside_tree():
		return
	held_status = 0.0
	held_height = 0.0
	if is_instance_valid(status): status.custom_minimum_size.y = answer_room
	var sz := get_viewport().get_visible_rect().size
	var factor := maxf(1.2,UI.ui_scale)
	if sz.y > sz.x: factor = maxf(factor,sz.x/590.0)
	factor = minf(factor,sz.x/340.0)
	factor = maxf(minf(factor,MIN_SCALE),factor*shrink)
	shade.set_anchors_preset(Control.PRESET_TOP_LEFT)
	shade.scale = Vector2.ONE*factor
	shade.size = sz/factor
	scroll.custom_minimum_size = Vector2(minf(WIDE_W if wide else PANEL_W,shade.size.x-34),minf(_max_height(),shade.size.y-34))
	split.vertical = not wide
	if is_instance_valid(mission) and not mission.opened in ["","@journal"]:
		drawing.custom_minimum_size.y = _diagram_height(mission.mechanism(mission.opened))
	_fit_columns()
	_size_content.call_deferred()


## Одна кнопка — во всю ширину окна; несколько — в два столбца, на узком экране в один.
func _fit_columns() -> void:
	var narrow: bool = shade.size.x < 480.0 or (wide and scroll.custom_minimum_size.x < 700.0)
	choices.columns = 1 if narrow or choices.get_child_count() <= 1 else 2


func _size_content() -> void:
	if not is_instance_valid(scroll): return
	var station: bool = is_instance_valid(mission) and not mission.opened in ["","@journal"]
	var stack: Control = scroll.get_child(0)
	var need := stack.get_combined_minimum_size().y+6.0
	var room := _max_height()
	# Журнал — длинный текст, его листают: подгоняем только окна станций.
	if need > room+1.0 and station:
		# Сначала — схема и кнопки рядом (телефон лёжа), и только потом окно мельче.
		if not wide and drawing.visible and shade.size.x >= WIDE_MIN and shade.size.x > shade.size.y:
			wide = true
			_fit()
			return
		if fit_passes < FIT_PASSES and shade.scale.x > MIN_SCALE+0.01:
			fit_passes += 1
			shrink *= maxf(0.5,room/need)
			_fit()
			return
	# И окно не становится ниже: CenterContainer поставил бы его по центру заново (#1392).
	if station: need = maxf(need,held_height)
	scroll.custom_minimum_size.y = clampf(need,145.0,room)


## Окно пульта занимает экран почти целиком: крупной схеме тесно в прежних 475 px.
func _max_height() -> float:
	return maxf(145.0,shade.size.y-34.0)


func _label(parent: Control, pixels: int, color: Color) -> Label:
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size",pixels)
	label.add_theme_color_override("font_color",color)
	parent.add_child(label)
	return label


func show_station() -> void:
	page = ""
	show()
	_refit()
	refresh()
	scroll.scroll_vertical = 0
	_settle.call_deferred()


## Первая раскладка окна станции считает перенос строк по ширине подписей с прошлого окна:
## на телефоне лёжа (×2,5) окно телескопа открывалось с полосой прокрутки и обрезанной
## «Закрыть», а верный размер получало только после первого нажатия. Через два кадра,
## когда подписи уже на своей ширине, окно меряется ещё раз.
## Место под ответ может ужать окно, а замер после ужатия шёл в том же кадре, по старой
## ширине подписей: окно оставалось выше содержимого — под «Закрыть» пустая полоса (#1453).
## Ужалось — меряем ещё раз, когда подписи легли по новой ширине: до SETTLE_STEPS замеров
## через SETTLE_FRAMES кадров.
## Кадры считает сигнал дерева, а не await: окно, которое сняли, пока оно ждало кадр (смена
## языка или сцены, следующий сценарий), от сигнала отключается само. С await каждый такой
## замер писал в журнал «Resumed function '_settle()' after await, but class instance is
## gone» — по десять строк на прогон сценариев. Новое окно станции начинает замер заново.
const SETTLE_STEPS: int = 3
const SETTLE_FRAMES: int = 2
var _settle_key: String = ""
var _settle_step: int = 0
var _settle_wait: int = 0


func _settle() -> void:
	_settle_key = mission.opened if is_instance_valid(mission) else ""
	_settle_step = 0
	_settle_wait = SETTLE_FRAMES
	var tree: SceneTree = get_tree()
	if tree != null and not tree.process_frame.is_connected(_settle_tick):
		tree.process_frame.connect(_settle_tick)


func _settle_tick() -> void:
	_settle_wait -= 1
	if _settle_wait > 0:
		return
	_settle_wait = SETTLE_FRAMES
	var done: bool = _settle_step >= SETTLE_STEPS - 1
	if not visible or not is_instance_valid(mission) or mission.opened != _settle_key or _settle_key in ["","@journal"]:
		done = true
	else:
		if _settle_step == 0: _reserve_answer()
		var was := shade.scale.x
		fit_passes = 0
		_size_content()
		if is_equal_approx(shade.scale.x,was): done = true
	_settle_step += 1
	if done:
		var tree: SceneTree = get_tree()
		if tree != null and tree.process_frame.is_connected(_settle_tick):
			tree.process_frame.disconnect(_settle_tick)


## Место под ответ — по строке пульта, уже разложенной по своей ширине (#1449).
func _reserve_answer() -> void:
	if choices.get_child_count() < 2: return
	var lines: int = (status.get_line_count() if status.text != "" else 0)+ANSWER_LINES
	answer_room = lines*status.get_line_height()+(lines-1)*status.get_theme_constant("line_spacing")
	status.custom_minimum_size.y = maxf(held_status,answer_room)


func refresh() -> void:
	var key: String = mission.opened
	if key == "": return
	# Та же станция — держим то, что уже стоит на экране: строку ответа и окно (#1392).
	if key == page and key != "@journal":
		held_status = maxf(held_status,status.size.y)
		held_height = maxf(held_height,scroll.size.y)
	else:
		held_status = 0.0
		held_height = 0.0
		answer_room = 0.0
	status.custom_minimum_size.y = maxf(held_status,answer_room)
	_size_content.call_deferred()
	if key == "@journal":
		# Путевой журнал — на языке игрока: задачи, подсказка и строки глав приходят от хоста
		# русскими ключами (Mission.state), переводит показ.
		heading.text = tr("Путевой журнал · %s") % tr(String(mission.title))
		body.text = ""
		var lines := PackedStringArray()
		var remaining := PackedStringArray()
		var has_completed_goal := false
		for goal in mission.goals:
			if goal.have >= goal.need:
				has_completed_goal = true
				continue
			var task := tr(String(goal.text))
			if goal.need > 1: task += "  %d/%d" % [goal.have, goal.need]
			if body.text.is_empty():
				body.text = tr("Сейчас — %s") % task + "\n" + HUD.device_words(Tr.shown(String(mission.hint)))
			else:
				remaining.append(task)
		var ep: int = mini(mission.stage, mission.book.episodes.size() - 1)
		var scene: Dictionary = mission.book.episodes[ep]
		if not has_completed_goal and scene.line != mission.hint: lines.append(HUD.device_words(tr(String(scene.line))))
		if not remaining.is_empty():
			lines.append(tr("Ещё в этом этапе") + "\n" + "\n".join(remaining))
		for n in range(1,mission.chapter):
			var earlier: Dictionary = mission.ScriptBook.chapter(n)
			lines.append(tr(str(earlier.title))+"\n"+tr(str(earlier.outro)))
		if mission.chapter >= 4: lines.append(tr("Третий ящик — складной мост.") if mission.cargo=="bridge" else tr("Третий ящик — фонари."))
		for k in mission.found:
			if mission.stations.has(k): lines.append("✓  " + mission.record(k))
		status.text = "\n\n".join(lines)
		drawing.hide()
		choices.hide()
		page = key
		return
	drawing.show()
	choices.show()
	var kind: String = mission.mechanism(key)
	var v: Dictionary = mission.controls.get(key,{})
	heading.text = mission.action_label(key)
	if key == "@sled": body.text = tr("На тормозе сани стоят и ждут тебя. Без тормоза — едут за тобой.")
	elif key == "@cargo": body.text = tr("Можно поменять третий ящик: складной мост или фонари. Когда начнётся отсчёт, люк закроется.")
	else: body.text = mission.station_text(key)
	status.text = Tool.readout(kind,v)
	if _arrow_keys(kind) and not UI.touch_on:
		status.text += ("\n" if status.text != "" else "")+tr("Можно стрелками на клавиатуре.")
	# Ответ пульта — русский ключ от хоста (ScriptBook, Instrument.operate): переводит окно.
	# Пустая строка пульта — ответ с первой строки, без пустой над ним (#1449).
	if v.has("note"): status.text += ("\n" if status.text != "" else "")+tr(str(v.note))
	drawing.custom_minimum_size.y = _diagram_height(kind)
	if page != key:
		page = key
		for child in choices.get_children():
			choices.remove_child(child)
			child.queue_free()
		var opts := Tool.options(kind)
		var own: String = mission.button_label(key)
		if opts.size() == 1 and own != "": opts = [own]
		for i in opts.size():
			var button := Button.new()
			button.text = tr(String(opts[i]))
			button.custom_minimum_size.y = TOUCH_BUTTON_H if UI.touch_on else 34.0
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.pressed.connect(mission.press.bind(i))
			choices.add_child(button)
		_fit_columns()
		if choices.get_child_count(): choices.get_child(0).grab_focus()
	drawing.queue_redraw()


class Diagram extends Control:
	var host
	var age := 0.0

	func _process(dt: float) -> void:
		if not host.visible: return
		age += dt
		queue_redraw()

	func _draw() -> void:
		if host == null or host.mission.opened in ["","@journal"]: return
		var m = host.mission
		var key: String = m.opened
		var kind: String = m.mechanism(key)
		var v: Dictionary = m.controls.get(key,{})
		var n := int(v.get("n",0))
		var amber := Color("#ffd77e")
		var aqua := Color("#83ded9")
		var mid := size*0.5
		draw_rect(Rect2(Vector2.ZERO,size),Color("#171e2b"))
		if Tool.Field.handles(kind):
			Tool.Field.paint(self,kind,v)
			return
		if kind in Tool.RAYS:
			# Клетка схемы — до 26 px (было 14): уголки и их номера читаются с дивана.
			var step := minf(size.y/7.4,26.0)
			var origin := mid-Vector2(3.5,3)*step
			var mirrors := Tool.mirrors(kind)
			var cells := Tool.trace(kind,n)
			for y in 7:
				for x in 8: draw_circle(origin+Vector2(x,y)*step,1.5,Color("#2f3b4d"))
			for i in range(1,cells.size()):
				draw_line(origin+Vector2(cells[i-1])*step,origin+Vector2(cells[i])*step,amber,4)
			draw_circle(origin+Vector2(cells[0])*step,step*0.24,amber)
			for i in mirrors.size():
				var point: Vector2 = origin+Vector2(mirrors[i])*step
				var arm := step*0.36
				var axis := Vector2(arm,arm) if n & (1 << i) else Vector2(arm,-arm)
				draw_line(point-axis,point+axis,aqua,4)
				draw_string(ThemeDB.fallback_font,point+Vector2(step*0.42,-step*0.3),str(i+1),HORIZONTAL_ALIGNMENT_LEFT,-1,roundi(step*0.62),Color("#f3ecda"))
			draw_arc(origin+Vector2(Tool.outlet(kind))*step,step*0.34,0,TAU,24,aqua,3)
			return
		# Остальные рисунки сделаны под высоту DIAGRAM_MIN: растём вместе со схемой от её центра.
		var grow: float = size.y/host.DIAGRAM_MIN
		if kind == "scope":
			Tool.Scope.paint(self,v,age,grow)
			return
		# Рядом с кнопками (телефон лёжа) область рисунка выше, чем шире: рост по высоте
		# выводил рисунок за края — у посылок со стеклом обрезались крайние. Не шире области.
		grow = host.picture_grow(size)
		draw_set_transform(mid*(1.0-grow),0,Vector2.ONE*grow)
		if Tool.Crossing.handles(kind):
			Tool.Crossing.paint(self,kind,v)
			return
		if kind in ["signal","observe","card"]:
			var t := fmod(age,3.8)
			var lit := t < 0.23 or (t>0.52 and t<0.76) or (t>1.05 and t<1.90)
			if key == "puddle":
				# Лужа у дороги: дом с двумя трубами ребёнок увидит позже, на открытке —
				# раньше окно показывало его уже здесь и выдавало разгадку.
				draw_rect(Rect2(mid-Vector2(95,41),Vector2(190,82)),Color("#4a3f3a"))
				draw_rect(Rect2(mid+Vector2(-70,-12),Vector2(140,34)),Color("#3f6f86"))
				draw_rect(Rect2(mid+Vector2(-56,-20),Vector2(112,50)),Color("#3f6f86"))
				draw_line(mid+Vector2(-40,14),mid+Vector2(-12,14),Color("#5d93a8"),2)
				draw_line(mid+Vector2(14,-8),mid+Vector2(44,-8),Color("#5d93a8"),2)
				draw_rect(Rect2(mid+Vector2(-16,-3),Vector2(32,7)),Color.WHITE if lit else Color("#35596b"))
				return
			if key == "pipe":
				# Труба под крыльцом: от стука по ней бегут дужки.
				draw_rect(Rect2(mid-Vector2(95,41),Vector2(190,82)),Color("#384c58"))
				draw_rect(Rect2(mid+Vector2(-95,22),Vector2(190,19)),Color("#e5e8df"))
				draw_rect(Rect2(mid+Vector2(-10,-34),Vector2(20,58)),Color("#8a8f98"))
				draw_rect(Rect2(mid+Vector2(-14,-38),Vector2(28,8)),Color("#6b7079"))
				if lit:
					for side in [-1,1]:
						for ring in 2:
							draw_arc(mid+Vector2(side*14,-6),10+ring*9,(-0.6 if side > 0 else PI-0.6),(0.6 if side > 0 else PI+0.6),10,amber,3)
				return
			if kind == "card":
				# Открытка: бумажная рамка, а на обороте — сигнал и два уха Уголька.
				draw_rect(Rect2(mid-Vector2(101,47),Vector2(202,94)),Color("#efdab0"))
				if n == 1:
					draw_rect(Rect2(mid+Vector2(-52,-6),Vector2(12,12)),Color("#3a3640"))
					draw_rect(Rect2(mid+Vector2(-24,-6),Vector2(12,12)),Color("#3a3640"))
					draw_rect(Rect2(mid+Vector2(6,-6),Vector2(46,12)),Color("#3a3640"))
					for side in [-1,1]:
						draw_colored_polygon(PackedVector2Array([mid+Vector2(side*74-7,40),mid+Vector2(side*74,24),mid+Vector2(side*74+7,40)]),Color("#3a3640"))
					return
			draw_rect(Rect2(mid-Vector2(95,41),Vector2(190,82)),Color("#384c58"))
			draw_rect(Rect2(mid+Vector2(-29,0),Vector2(58,29)),Color("#b59a80"))
			for i in 2: draw_rect(Rect2(mid+Vector2(-21+i*28,-24),Vector2(8,18)),Color("#846e67"))
			draw_colored_polygon(PackedVector2Array([mid+Vector2(-38,1),mid+Vector2(0,-20),mid+Vector2(38,1)]),Color("#e5e8df"))
			draw_circle(mid+Vector2(0,12),6,amber if lit else Color("#4a4543"))
			return
		if kind == "shutter":
			# Стена кузницы: окно с рыжим светом и лужа под ним, в луже мигает белый огонёк.
			draw_rect(Rect2(mid+Vector2(-76,-46),Vector2(152,66)),Color("#6b4a3a"))
			draw_rect(Rect2(mid+Vector2(-22,-36),Vector2(44,40)),Color("#ff9a4d"))
			draw_rect(Rect2(mid+Vector2(-22,-36),Vector2(44,40)),Color("#33252a"),false,3)
			draw_line(mid+Vector2(0,-36),mid+Vector2(0,4),Color("#33252a"),2)
			for side in [-1,1]:
				draw_rect(Rect2(mid+Vector2(side*38-8,-36),Vector2(16,40)),Color("#b18062"))
				for slat in 4: draw_line(mid+Vector2(side*38-6,-30+slat*10),mid+Vector2(side*38+6,-30+slat*10),Color("#7a5644"),2)
			draw_line(mid+Vector2(-46,38),mid+Vector2(46,38),aqua,5)
			var beat := fmod(age,3.8)
			if beat < 0.23 or (beat > 0.52 and beat < 0.76) or (beat > 1.05 and beat < 1.90):
				draw_line(mid+Vector2(-10,34),mid+Vector2(12,34),Color.WHITE,3)
			return
		if kind == "fault":
			# Две картинки из Снега: печка без огня и маяк с треснувшим стеклом.
			var stove := mid+Vector2(-66,4)
			draw_rect(Rect2(stove+Vector2(8,-46),Vector2(10,26)),Color("#6f5a54"))
			draw_rect(Rect2(stove+Vector2(-24,-22),Vector2(48,46)),Color("#8a6a5c"))
			draw_rect(Rect2(stove+Vector2(-14,0),Vector2(28,18)),Color("#241f25"))
			for flake in 3: draw_circle(stove+Vector2(-34+flake*4,-34-flake*7),2,Color("#bfe6ff"))
			var tower := mid+Vector2(66,4)
			draw_colored_polygon(PackedVector2Array([tower+Vector2(-16,24),tower+Vector2(16,24),tower+Vector2(10,-16),tower+Vector2(-10,-16)]),Color("#c9c2b8"))
			draw_rect(Rect2(tower+Vector2(-13,-38),Vector2(26,22)),Color("#50677a"))
			draw_polyline(PackedVector2Array([tower+Vector2(-7,-38),tower+Vector2(1,-29),tower+Vector2(-4,-24),tower+Vector2(6,-16)]),Color.WHITE,2)
			draw_colored_polygon(PackedVector2Array([tower+Vector2(-17,-38),tower+Vector2(0,-50),tower+Vector2(17,-38)]),Color("#9e5a52"))
			return
		if kind == "glass":
			# Три посылки с рисунками: перо, бокал и лапа.
			for i in 3:
				var box := mid+Vector2((i-1)*86,6)
				draw_rect(Rect2(box+Vector2(-30,-26),Vector2(60,52)),Color("#a47657"))
				draw_rect(Rect2(box+Vector2(-30,-26),Vector2(60,52)),Color("#3a3640"),false,2)
				draw_rect(Rect2(box+Vector2(-18,-18),Vector2(36,36)),Color("#efdab0"))
				var ink := Color("#3a3640")
				if i == 0:
					draw_line(box+Vector2(-10,12),box+Vector2(10,-12),ink,2)
					for barb in 4:
						var at := box+Vector2(-6+barb*4,7-barb*5)
						draw_line(at,at+Vector2(6,1),ink,2)
						draw_line(at,at+Vector2(-1,-6),ink,2)
				elif i == 1:
					draw_colored_polygon(PackedVector2Array([box+Vector2(-9,-13),box+Vector2(9,-13),box+Vector2(0,1)]),Color("#7fc7e8"))
					draw_line(box+Vector2(0,1),box+Vector2(0,11),ink,2)
					draw_line(box+Vector2(-6,12),box+Vector2(6,12),ink,2)
				else:
					draw_circle(box+Vector2(0,5),7,ink)
					for toe in 3: draw_circle(box+Vector2(-8+toe*8,-7-(3 if toe == 1 else 0)),3,ink)
			return
		if kind == "crew":
			# Ответ почты Снега: три хвостатых силуэта — их и считают.
			for i in 3:
				var scale: float = 2.6 if i == 0 else 1.9
				draw_set_transform(mid*(1.0-grow)+(mid+Vector2((i-1)*58,16 if i == 0 else 21))*grow,0,Vector2.ONE*scale*grow)
				var who: int = m.look_of(["ember","iva","tisha"][i])
				Avatar.draw(self,Avatar.layout(who,1,0,age+i,0,false,false),who,{"breath":age+i})
			return
		if kind == "kit":
			# Два набора: складной мост и фонари для тёмного хода. Выбранный — в жёлтой рамке.
			for i in 2:
				var at := mid+Vector2((i*2-1)*74,0)
				var chosen := n == i+1
				draw_rect(Rect2(at-Vector2(58,40),Vector2(116,80)),Color("#2a3646"))
				draw_rect(Rect2(at-Vector2(58,40),Vector2(116,80)),amber if chosen else Color("#526274"),false,3 if chosen else 1)
				if i == 0:
					draw_rect(Rect2(at+Vector2(-50,8),Vector2(22,26)),Color("#8999a7"))
					draw_rect(Rect2(at+Vector2(28,8),Vector2(22,26)),Color("#8999a7"))
					draw_line(at+Vector2(-32,6),at+Vector2(32,6),Color("#b18062"),6)
					draw_line(at+Vector2(-32,-10),at+Vector2(32,-10),Color("#b18062"),2)
					for post in 5: draw_line(at+Vector2(-32+post*16,6),at+Vector2(-32+post*16,-10),Color("#b18062"),2)
				else:
					draw_polyline(PackedVector2Array([at+Vector2(-46,22),at+Vector2(-12,22),at+Vector2(-12,-14),at+Vector2(46,-14)]),Color("#515e70"),8)
					for lamp in [Vector2(-46,22),Vector2(-12,22),Vector2(-12,-14),Vector2(46,-14)]:
						draw_circle(at+lamp,6,amber)
			return
		if kind in ["probe","guard","forge"]:
			for i in 3:
				var p := mid+Vector2((i-1)*62,0)
				if i < 2: draw_line(p,p+Vector2(62,0),Color("#72625e"),4)
				var lit := (n & (1 << i)) != 0 if kind in ["probe","guard"] else n>i
				# Пульт проверки: первая лампа — питание, две другие загораются красным — там поломка.
				var fault: bool = lit and i > 0 and kind in ["probe","guard"]
				draw_circle(p,11,(Color("#ff6a5a") if fault else amber) if lit else Color("#65707a"))
				if fault:
					draw_line(p+Vector2(-5,-5),p+Vector2(5,5),Color("#3a1d1d"),3)
					draw_line(p+Vector2(-5,5),p+Vector2(5,-5),Color("#3a1d1d"),3)
			return
		if Pictures.paint(self,key,kind,mid,age,{"brake":m.brake,"found":m.found}): return
		var icon: int = IDs.I.CHEST if kind in ["order","glass","load","sled"] else IDs.I.LAMP
		if kind=="cat":
			# Портрет — тот же котик, что стоит у метки (раньше облик брали из хэша ключа).
			draw_set_transform(mid*(1.0-grow)+(mid+Vector2(0,12))*grow,0,Vector2(2.8,2.8)*grow)
			var look: int = m.look_of(key)
			Avatar.draw(self,Avatar.layout(look,1,0,age,0,false,false),look,{"breath":age})
		else:
			var tex := DB.item_texture(icon)
			if tex is Texture2D: draw_texture_rect(tex,Rect2(mid-Vector2(22,22),Vector2(44,44)),false)
			else:
				draw_rect(Rect2(mid-Vector2(23,15),Vector2(46,30)),Color("#a47657"))
				draw_line(mid+Vector2(-23,-9),mid+Vector2(23,-9),amber,3)
