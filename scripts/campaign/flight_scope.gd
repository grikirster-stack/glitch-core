extends RefCounted
## The eyepiece moves over a continuous sky. At low magnification the player
## can see the whole field. The fine lens resolves the chimney silhouette.
const WORLDS := ["Мурград","Снег","Грибной лес"]   # i18n: таблица
const SIGHTS := [Vector2i(-3,1),Vector2i(2,-2),Vector2i(4,2)]
const DIR := [Vector2i.LEFT,Vector2i.UP,Vector2i.DOWN,Vector2i.RIGHT]


static func options() -> Array:
	return ["←  Влево","↑  Вверх","↓  Вниз","→  Вправо","Другой край","Ближе / дальше","Это он!"]   # i18n: таблица


## Что видно в телескоп — на языке игрока.
static func readout(v: Dictionary) -> String:
	return Tr.s("Край: %s   ·   %s   ·   Ищи дом с двумя трубами") % [
		Tr.s(WORLDS[int(v.get("world",0))]), Tr.s(ZOOM[int(v.get("zoom",0))])]


# i18n: таблица
const ZOOM := ["смотрим издалека","смотрим поближе","смотрим совсем близко"]


static func operate(v: Dictionary,b: int) -> bool:
	var p: Vector2i = v.get("p",Vector2i.ZERO)
	if b<4: v.p = (p+DIR[b]).clamp(Vector2i(-5,-3),Vector2i(5,3))
	elif b==4:
		v.world = (int(v.get("world",0))+1)%3
		v.p = Vector2i.ZERO
	elif b==5: v.zoom = (int(v.get("zoom",0))+1)%3
	elif p==SIGHTS[2] and int(v.get("world",0))==1 and int(v.get("zoom",0))==2: return true
	elif int(v.get("zoom",0))!=2: v.note = "Слишком мелко — не разглядеть. Наведи кружок на дом и нажимай «Ближе / дальше»."   # i18n: таблица
	elif p==SIGHTS[0]: v.note = "Это лёд на озере. В нём только отражаются чужие окна."   # i18n: таблица
	elif p==SIGHTS[1]: v.note = "У этого дома одна труба. А на открытке — две."   # i18n: таблица
	else: v.note = "В кружке пусто. Отодвинься и поищи дом с двумя трубами."   # i18n: таблица
	return false


## grow — во сколько раз схема выше базовых 106 px: всё поле зрения растёт вместе с ней.
static func paint(view: Control,v: Dictionary,age: float,grow: float = 1.0) -> void:
	var world := int(v.get("world",0))
	var zoom := int(v.get("zoom",0))
	var center := view.size*0.5
	var aim: Vector2i = v.get("p",Vector2i.ZERO)
	var scale: float = [0.8,1.5,2.4][zoom]*grow
	var sky: Color = [Color("#434e56"),Color("#54677f"),Color("#55405f")][world]
	view.draw_rect(Rect2(Vector2.ZERO,view.size),sky)
	for i in 25:
		var p := center+(Vector2(posmod(i*71,420)-210,posmod(i*39,100)-50)-Vector2(aim)*6.0)*scale
		view.draw_circle(p,1.1*grow,Color("#ece4bf"))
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
	view.draw_arc(center,10*grow,0,TAU,30,Color("#a9e4d5"),maxf(1.0,grow))
	for axis in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
		view.draw_line(center+axis*11*grow,center+axis*17*grow,Color("#a9e4d5"),maxf(1.0,grow))
