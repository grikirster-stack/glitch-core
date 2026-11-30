extends RefCounted
## Two hands-on instruments. The freight trolley pushes one crate at a time.
## The surveyor walks a chart and takes bearings; each pair of landmarks fixes
## a different sighting. Only visited landmarks reveal a bearing.
const SURVEY := ["bearing","trail","align"]
const YARDS := ["shunt","stow"]
const DIR := [Vector2i.LEFT,Vector2i.UP,Vector2i.DOWN,Vector2i.RIGHT]
const COMPASS := ["С","СВ","В","ЮВ","Ю","ЮЗ","З","СЗ"]
const YARD := [
	["#########","#.. .   #","# # #   #","# $   $ #","#   $   #","#  @    #","#########"],
	["##########","#  .   . #","#  #  #  #","#   $ $  #","# $ #    #","#   .  @ #","##########"]]
const MAP := ["###########","#A    #   #","# ### # # #","# #     # #","#   ##    #","###    ## #","#B  #    @#","###########"]


static func handles(kind: String) -> bool:
	return kind in YARDS or kind in SURVEY


static func rows(kind: String) -> Array:
	if kind in SURVEY: return MAP
	return YARD[1 if kind == "stow" else 0]


static func initial(kind: String) -> Dictionary:
	var map := rows(kind)
	var boxes: Array = []
	var p := Vector2i.ZERO
	for y in map.size():
		for x in String(map[y]).length():
			match map[y][x]:
				"$": boxes.append(Vector2i(x,y))
				"@": p = Vector2i(x,y)
	return {"p":p,"boxes":boxes,"flags":0}


static func options(kind: String) -> Array:
	return ["←  Влево","↑  Вверх","↓  Вниз","→  Вправо","Снять пеленг" if kind in SURVEY else "Начать расстановку заново"]


static func destination(kind: String) -> Vector2i:
	match kind:
		"bearing": return Vector2i(7,2)
		"trail": return Vector2i(6,4)
		_: return Vector2i(8,4)


static func compass(from: Vector2i, to: Vector2i) -> String:
	var d := to-from
	var degrees := rad_to_deg(atan2(float(d.x),float(-d.y)))
	return COMPASS[posmod(roundi(degrees/45.0),8)]


static func operate(kind: String, state: Dictionary, button: int) -> bool:
	if not state.has("p"): state.merge(initial(kind))
	var map := rows(kind)
	var p: Vector2i = state.p
	var boxes: Array = state.boxes
	if button == 4:
		if kind in YARDS:
			state.merge(initial(kind),true)
			return false
		var ground: String = map[p.y][p.x]
		if ground in ["A","B"]:
			state.flags = int(state.flags) | (1 if ground == "A" else 2)
			state.note = "Ориентир %s · %s" % [ground,compass(p,destination(kind))]
		elif int(state.flags) == 3 and p == destination(kind): return true
		else: state.note = "Проверь оба ориентира. Искомая точка видна с обеих отметок."
		return false
	if button < 0 or button > 3: return false
	var next: Vector2i = p + DIR[button]
	if map[next.y][next.x] == "#": return false
	var i := boxes.find(next)
	if i >= 0:
		var beyond: Vector2i = next + DIR[button]
		if map[beyond.y][beyond.x] == "#" or boxes.has(beyond):
			state.note = "Полозья упёрлись. Подойди к ящику с другой стороны."
			return false
		boxes[i] = beyond
	state.p = next
	if kind in SURVEY: return false
	for box in boxes:
		if map[box.y][box.x] != ".": return false
	return true


static func readout(kind: String, v: Dictionary) -> String:
	if kind in YARDS: return "Доставь три ящика на кольца. Тележка толкает один ящик перед собой. Стрелки двигают тележку."
	var d := destination(kind)
	var a := Vector2i(1,1)
	var b := Vector2i(1,6)
	var flags := int(v.get("flags",0))
	return "Сними пеленг в A и B. Найди общую точку и проверь её.  A %s    B %s" % [
		(compass(a,d)+" · около "+str(roundi(Vector2(a).distance_to(Vector2(d))))+" клеток") if flags & 1 else "—",
		(compass(b,d)+" · около "+str(roundi(Vector2(b).distance_to(Vector2(d))))+" клеток") if flags & 2 else "—"]


static func paint(view: Control,kind: String,raw: Dictionary) -> void:
	var state := raw if raw.has("p") else initial(kind)
	var map := rows(kind)
	var unit := minf(view.size.y/(map.size()+0.3),20.0)
	var origin := (view.size-Vector2(String(map[0]).length(),map.size())*unit)*0.5
	for y in map.size():
		for x in String(map[y]).length():
			var p := Vector2i(x,y)
			var rect := Rect2(origin+Vector2(p)*unit,Vector2.ONE*unit-Vector2.ONE)
			var tile: String = map[y][x]
			view.draw_rect(rect,Color("#526274") if tile == "#" else Color("#293845"))
			if tile in ["A","B"]:
				view.draw_string(ThemeDB.fallback_font,rect.position+Vector2(1,unit-1),tile,HORIZONTAL_ALIGNMENT_CENTER,unit,roundi(unit)-1,Color("#ffe197"))
			if tile == ".": view.draw_arc(rect.get_center(),unit*0.37,0,TAU,12,Color("#86e5d4"),2)
			if state.boxes.has(p): view.draw_rect(rect.grow(-2),Color("#bb895b"))
			if state.p == p: view.draw_circle(rect.get_center(),unit*0.31,Color("#fff0ac"))
			if kind in SURVEY and tile != "#" and int(state.flags) == 3:
				var d := destination(kind)
				var a := Vector2i(1,1)
				var b := Vector2i(1,6)
				var clue_a := same_bearing(a,p,d)
				var clue_b := same_bearing(b,p,d)
				if clue_a or clue_b:
					view.draw_circle(rect.position+Vector2(2,2),1.7,Color("#aae3ce") if clue_a else Color("#bc9fd4"))
				if clue_a and clue_b: view.draw_arc(rect.get_center(),unit*0.43,0,TAU,12,Color("#ffe394"),1)


static func same_bearing(anchor: Vector2i, p: Vector2i, target: Vector2i) -> bool:
	return compass(anchor,p)==compass(anchor,target) and anchor.distance_squared_to(p) == anchor.distance_squared_to(target)
