extends RefCounted
## The eyepiece moves over a continuous sky. At low magnification the player
## can see the whole field. The fine lens resolves the chimney silhouette.
const WORLDS := ["Мурград","Снег","Грибной лес"]
const SIGHTS := [Vector2i(-3,1),Vector2i(2,-2),Vector2i(4,2)]
const DIR := [Vector2i.LEFT,Vector2i.UP,Vector2i.DOWN,Vector2i.RIGHT]


static func options() -> Array:
	return ["←  Повернуть","↑  Поднять","↓  Опустить","→  Повернуть","Сменить мир","Сменить объектив","Отметить на карте"]


static func readout(v: Dictionary) -> String:
	return "%s   ·   %s   ·   На открытке две трубы, в окне позывной · · —" % [
		WORLDS[int(v.get("world",0))], ["обзорный объектив","поисковый объектив","точный объектив"][int(v.get("zoom",0))]]


static func operate(v: Dictionary,b: int) -> bool:
	var p: Vector2i = v.get("p",Vector2i.ZERO)
	if b<4: v.p = (p+DIR[b]).clamp(Vector2i(-5,-3),Vector2i(5,3))
	elif b==4:
		v.world = (int(v.get("world",0))+1)%3
		v.p = Vector2i.ZERO
	elif b==5: v.zoom = (int(v.get("zoom",0))+1)%3
	elif p==SIGHTS[2] and int(v.get("world",0))==1 and int(v.get("zoom",0))==2: return true
	elif int(v.get("zoom",0))!=2: v.note = "Цель слишком мелкая. Наведи перекрестие и возьми точный объектив."
	elif p==SIGHTS[0]: v.note = "Это лёд. На воде отражаются даже далёкие окна."
	elif p==SIGHTS[1]: v.note = "Дом близко, но над крышей всего один дымник."
	else: v.note = "Ответа в перекрестии нет. Вернись к широкому обзору и сверись с открыткой."
	return false


static func paint(view: Control,v: Dictionary,age: float) -> void:
	var world := int(v.get("world",0))
	var zoom := int(v.get("zoom",0))
	var center := view.size*0.5
	var aim: Vector2i = v.get("p",Vector2i.ZERO)
	var scale: float = [0.8,1.5,2.4][zoom]
	var sky: Color = [Color("#434e56"),Color("#54677f"),Color("#55405f")][world]
	view.draw_rect(Rect2(Vector2.ZERO,view.size),sky)
	for i in 25:
		var p := center+(Vector2(posmod(i*71,420)-210,posmod(i*39,100)-50)-Vector2(aim)*6.0)*scale
		view.draw_circle(p,1.1,Color("#ece4bf"))
	for i in SIGHTS.size():
		var s := center+(Vector2(SIGHTS[i])-Vector2(aim))*Vector2(20,12)*scale
		if not Rect2(Vector2.ZERO,view.size).grow(24).has_point(s): continue
		view.draw_set_transform(s,0,Vector2.ONE*scale)
		if i==0:
			view.draw_line(Vector2(-12,1),Vector2(12,1),Color("#9cf0ef"),2)
			view.draw_line(Vector2(-6,3),Vector2(6,3),Color("#73a3bd"),1)
		else:
			view.draw_rect(Rect2(-8,-2,16,8),Color("#906e65"))
			for chimney in i: view.draw_rect(Rect2(-5+chimney*8,-9,2,6),Color("#403f47"))
			view.draw_colored_polygon(PackedVector2Array([Vector2(-10,-2),Vector2(0,-7),Vector2(10,-2)]),Color("#e0e5df") if world==1 else Color("#be8878"))
			var phase := fmod(age,3.8)
			var flash := phase<0.23 or (phase>0.52 and phase<0.76) or (phase>1.05 and phase<1.90)
			var signal_lit := world==1 and i==2 and flash
			view.draw_rect(Rect2(-1,0,3,3),Color("#fff6bb") if signal_lit else Color("#515968"))
	view.draw_set_transform(Vector2.ZERO,0,Vector2.ONE)
	view.draw_arc(center,10,0,TAU,30,Color("#a9e4d5"),1)
	for axis in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
		view.draw_line(center+axis*11,center+axis*17,Color("#a9e4d5"),1)
