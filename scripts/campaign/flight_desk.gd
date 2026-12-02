extends CanvasLayer
const Tool = preload("res://scripts/campaign/flight_instrument.gd")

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
	drawing = Diagram.new()
	drawing.host = self
	drawing.custom_minimum_size = Vector2(0,106)
	drawing.clip_contents = true
	stack.add_child(drawing)
	status = _label(stack,14,Color("#99e3d8"))
	choices = GridContainer.new()
	choices.columns = 2
	stack.add_child(choices)
	var close := Button.new()
	close.text = "Вернуться в мир"
	close.pressed.connect(func(): mission.close_station())
	stack.add_child(close)
	get_viewport().size_changed.connect(_fit)
	UI.ui_scale_changed.connect(_fit)
	_fit()
	hide()


func _input(event: InputEvent) -> void:
	if not visible or mission.opened in ["","@journal"]: return
	if event is InputEventKey and event.pressed and Tool.Field.handles(mission.mechanism(mission.opened)):
		var keys := [KEY_LEFT,KEY_UP,KEY_DOWN,KEY_RIGHT]
		var i := keys.find(event.keycode)
		if i >= 0:
			mission.press(i)
			get_viewport().set_input_as_handled()


func _fit() -> void:
	var sz := get_viewport().get_visible_rect().size
	var factor := maxf(1.2,UI.ui_scale)
	if sz.y > sz.x: factor = maxf(factor,sz.x/590.0)
	factor = minf(factor,sz.x/340.0)
	shade.set_anchors_preset(Control.PRESET_TOP_LEFT)
	shade.scale = Vector2.ONE*factor
	shade.size = sz/factor
	scroll.custom_minimum_size = Vector2(minf(550,shade.size.x-34),minf(475,shade.size.y-34))
	choices.columns = 1 if shade.size.x < 480.0 else 2
	_size_content.call_deferred()


func _size_content() -> void:
	if not is_instance_valid(scroll): return
	var stack: Control = scroll.get_child(0)
	var height := clampf(stack.get_combined_minimum_size().y+6.0,145.0,minf(475,shade.size.y-34))
	scroll.custom_minimum_size.y = height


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
	refresh()
	scroll.scroll_vertical = 0


func refresh() -> void:
	var key: String = mission.opened
	if key == "": return
	_size_content.call_deferred()
	if key == "@journal":
		heading.text = "Путевой журнал · " + mission.title
		body.text = ""
		var lines := PackedStringArray()
		var remaining := PackedStringArray()
		var has_completed_goal := false
		for goal in mission.goals:
			if goal.have >= goal.need:
				has_completed_goal = true
				continue
			var task := String(goal.text)
			if goal.need > 1: task += "  %d/%d" % [goal.have, goal.need]
			if body.text.is_empty():
				body.text = "Сейчас — " + task + "\n" + mission.hint
			else:
				remaining.append(task)
		var ep: int = mini(mission.stage, mission.book.episodes.size() - 1)
		var scene: Dictionary = mission.book.episodes[ep]
		if not has_completed_goal and scene.line != mission.hint: lines.append(scene.line)
		if not remaining.is_empty():
			lines.append("Ещё в этом этапе\n" + "\n".join(remaining))
		for n in range(1,mission.chapter):
			var earlier: Dictionary = mission.ScriptBook.chapter(n)
			lines.append(str(earlier.title)+"\n"+str(earlier.outro))
		if mission.chapter >= 4: lines.append("Третий груз — "+("мостовой набор" if mission.cargo=="bridge" else "световой набор")+".")
		for k in mission.found:
			if mission.stations.has(k): lines.append("✓  " + str(mission.stations[k].text))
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
	if key == "@sled": body.text = "Опусти тормоз, чтобы оставить груз здесь, или отпусти его и веди сани за собой."
	elif key == "@cargo": body.text = "Испытай другой комплект и закрепи его в трюме. После начала отсчёта трюм закрывается."
	else: body.text = mission.stations[key].text
	status.text = Tool.readout(kind,v)
	if v.has("note"): status.text += "\n"+str(v.note)
	if page != key:
		page = key
		for child in choices.get_children():
			choices.remove_child(child)
			child.queue_free()
		var opts := Tool.options(kind)
		for i in opts.size():
			var button := Button.new()
			button.text = opts[i]
			button.custom_minimum_size.y = 34.0
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.pressed.connect(mission.press.bind(i))
			choices.add_child(button)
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
		if kind == "scope":
			Tool.Scope.paint(self,v,age)
			return
		if Tool.Crossing.handles(kind):
			Tool.Crossing.paint(self,kind,v)
			return
		if Tool.Field.handles(kind):
			Tool.Field.paint(self,kind,v)
			return
		if kind in Tool.RAYS:
			var origin := mid-Vector2(3.5,3)*14
			var mirrors := Tool.mirrors(kind)
			var cells := Tool.trace(kind,n)
			for i in range(1,cells.size()):
				draw_line(origin+Vector2(cells[i-1])*14,origin+Vector2(cells[i])*14,amber,3)
			for i in mirrors.size():
				var point: Vector2 = origin+Vector2(mirrors[i])*14
				var axis := Vector2(5,5) if n & (1 << i) else Vector2(5,-5)
				draw_line(point-axis,point+axis,aqua,3)
				draw_string(ThemeDB.fallback_font,point+Vector2(6,-3),["I","II","III","IV"][i],HORIZONTAL_ALIGNMENT_LEFT,-1,11)
			draw_arc(origin+Vector2(Tool.outlet(kind))*14,6,0,TAU,20,aqua,2)
			return
		if kind in ["signal","observe","card"]:
			var sky := Color("#384c58")
			draw_rect(Rect2(mid-Vector2(95,41),Vector2(190,82)),sky)
			var site := 2
			if site > 0:
				draw_rect(Rect2(mid+Vector2(-29,0),Vector2(58,29)),Color("#b59a80"))
				for i in site: draw_rect(Rect2(mid+Vector2(-21+i*28,-24),Vector2(8,18)),Color("#846e67"))
				draw_colored_polygon(PackedVector2Array([mid+Vector2(-38,1),mid+Vector2(0,-20),mid+Vector2(38,1)]),Color("#e5e8df"))
			else: draw_line(mid+Vector2(-65,19),mid+Vector2(65,19),aqua,3)
			var t := fmod(age,3.8)
			var lit := t < 0.23 or (t>0.52 and t<0.76) or (t>1.05 and t<1.90)
			draw_circle(mid+Vector2(0,12),6,amber if lit else Color("#4a4543"))
			return
		if kind == "kit" or kind == "probe" or kind == "forge":
			for i in 3:
				var p := mid+Vector2((i-1)*62,0)
				if i < 2: draw_line(p,p+Vector2(62,0),Color("#72625e"),4)
				var lit := (n & (1 << i)) != 0 if kind=="probe" else n>i
				draw_circle(p,11,amber if lit else Color("#65707a"))
			return
		var icon: int = IDs.I.CHEST if kind in ["order","glass","load","sled"] else IDs.I.LAMP
		if kind=="cat":
			draw_set_transform(mid+Vector2(0,12),0,Vector2(2.8,2.8))
			var look: int = absi(key.hash()) & 0xffff
			Avatar.draw(self,Avatar.layout(look,1,0,age,0,false,false),look,{"breath":age})
		else:
			var tex := DB.item_texture(icon)
			if tex is Texture2D: draw_texture_rect(tex,Rect2(mid-Vector2(22,22),Vector2(44,44)),false)
			else:
				draw_rect(Rect2(mid-Vector2(23,15),Vector2(46,30)),Color("#a47657"))
				draw_line(mid+Vector2(-23,-9),mid+Vector2(23,-9),amber,3)
