extends RefCounted
## Surveyed crossing seen in section (bridge) or from above (lanterns).
## The bridge needs two stable abutments and spans of the supplied lengths.
## In the gallery light never turns a corner by itself.
const BRIDGES := ["deck","deck_far"]
const LIGHTS := ["gallery","gallery_far"]
const LANES := [
	[Vector2i(0,1),Vector2i(1,1),Vector2i(2,1),Vector2i(3,1),Vector2i(3,2),Vector2i(3,3),Vector2i(4,3),Vector2i(5,3),Vector2i(6,3)],
	[Vector2i(0,3),Vector2i(1,3),Vector2i(1,2),Vector2i(1,1),Vector2i(2,1),Vector2i(3,1),Vector2i(4,1),Vector2i(5,1),Vector2i(5,2),Vector2i(5,3),Vector2i(5,4)]]


static func handles(kind: String) -> bool:
	return kind in BRIDGES or kind in LIGHTS


static func options(kind: String) -> Array:
	if kind in BRIDGES: return ["Левая опора  →","Правая опора  →","Поменять балки местами","Проверить мост"]   # i18n: таблица
	return ["←  Назад","Вперёд  →","Поставить / убрать фонарь","Проверить"]   # i18n: таблица


## Что видно на пульте перехода — на языке игрока.
static func readout(kind: String,v: Dictionary) -> String:
	if kind in BRIDGES:
		return Tr.s("Серый столбик — крепкий камень, штрихи — рыхлая земля. Голубые опоры должны стоять на камне, а жёлтые балки — доставать до них. Слева балка в %d шага, справа — в %d.") % [4 if v.get("swap",false) else 2,2 if v.get("swap",false) else 4]
	return Tr.s("Свет идёт только прямо. Поставь фонарь на каждом повороте — и светлая дорожка дойдёт до конца. Белое колечко — где ты сейчас.")


static func _lane(kind: String) -> Array:
	return LANES[1 if kind=="gallery_far" else 0]


static func _visible_end(route: Array, lamps: Array) -> int:
	for i in range(1,route.size()-1):
		if route[i]-route[i-1] != route[i+1]-route[i] and not lamps.has(i): return i
	return route.size()-1


static func operate(kind: String,v: Dictionary,b: int) -> bool:
	if kind in BRIDGES:
		var a := int(v.get("a",0))
		var z := int(v.get("z",0))
		if b == 0: v.a = (a+1)%4
		elif b == 1: v.z = (z+1)%4
		elif b == 2: v.swap = not v.get("swap",false)
		else:
			var far := kind=="deck_far"
			if a==(3 if far else 1) and z==(2 if far else 0) and bool(v.get("swap",false))==far: return true
			v.note = "Мост шатается. Каждая опора должна стоять на сером столбике, и до неё должна доставать балка."   # i18n: таблица
		return false
	var route := _lane(kind)
	var cursor := int(v.get("at",1))
	var lamps: Array = v.get("lamps",[])
	if b < 2: v.at = 1+posmod(cursor-1+(-1 if b==0 else 1),route.size()-2)
	elif b==2:
		if lamps.has(cursor): lamps.erase(cursor)
		elif lamps.size() < (3 if kind=="gallery_far" else 2): lamps.append(cursor)
		else: v.note = "Фонари кончились. Убери один и поставь его на повороте."   # i18n: таблица
		v.lamps = lamps
	elif _visible_end(route,lamps) == route.size()-1: return true
	else: v.note = "Дальше темно. Поставь фонарь там, где кончается светлая дорожка."   # i18n: таблица
	return false


static func paint(view: Control,kind: String,v: Dictionary) -> void:
	var mid := view.size*0.5
	var amber := Color("#ffdb8c")
	var aqua := Color("#8adfcb")
	if kind in BRIDGES:
		var far := kind=="deck_far"
		var origin := mid+Vector2(-99,12)
		var a := int(v.get("a",0))+1
		var z := int(v.get("z",0))+6
		for n in 11:
			var p := origin+Vector2(n*19,0)
			var solid := n in [0,10,4 if far else 2,8 if far else 6]
			if solid: view.draw_rect(Rect2(p,Vector2(7,30)),Color("#8999a7"))
			else:
				for i in 3: view.draw_line(p+Vector2(2,6+i*8),p+Vector2(5,9+i*8),Color("#7e6968"),2)
			if n in [a,z]: view.draw_line(p+Vector2(3,-11),p+Vector2(3,3),aqua,5)
			view.draw_line(p+Vector2(2,-20),p+Vector2(2,-17),Color("#88939e"),1)
		var first := 4 if v.get("swap",false) else 2
		view.draw_line(origin+Vector2(2,-13),origin+Vector2(2+first*19,-13),amber,4)
		view.draw_line(origin+Vector2(192,-13),origin+Vector2(192-(6-first)*19,-13),amber,4)
		view.draw_line(origin+Vector2(2+a*19,-8),origin+Vector2(2+z*19,-8),aqua,3)
	else:
		var route := _lane(kind)
		var lamps: Array = v.get("lamps",[])
		var end := _visible_end(route,lamps)
		var origin := mid-Vector2(72,40)
		for i in route.size():
			var p := origin+Vector2(route[i])*24
			if i>0:
				view.draw_line(origin+Vector2(route[i-1])*24,p,aqua if i<=end else Color("#515e70"),5)
			if lamps.has(i): view.draw_circle(p,6,amber)
			if i==int(v.get("at",1)): view.draw_arc(p,8,0,TAU,16,Color.WHITE,2)
