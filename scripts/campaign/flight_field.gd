extends RefCounted
## Two hands-on instruments. The freight trolley pushes one crate at a time.
## The surveyor walks a chart and takes bearings; each pair of landmarks fixes
## a different sighting. Only visited landmarks reveal a bearing.
const SURVEY := ["bearing","trail","align"]
## Сокобан в главе один — погрузка котолёта. Второй («разгрузка у ангара», 30 ходов подряд
## перед этим) убран: два одинаковых пульта друг за другом съедали конец главы.
const YARDS := ["stow"]
const DIR := [Vector2i.LEFT,Vector2i.UP,Vector2i.DOWN,Vector2i.RIGHT]
## Стороны света словами: «ЮВ» ребёнок не читает, а «справа внизу» видит на карте сам.
## Слова — ключи: по ним сравнивают взгляды (same_bearing), переводит показ.
# i18n: таблица
const COMPASS := ["вверху","справа вверху","справа","справа внизу","внизу","слева внизу","слева","слева вверху"]
const YARD := ["##########","#  .   . #","#  #  #  #","#   $ $  #","# $ #    #","#   .  @ #","##########"]
const MAP := ["###########","#A    #   #","# ### # # #","# #     # #","#   ##    #","###    ## #","#B  #    @#","###########"]
## Буквы на карте латинские (так проще в MAP), на экране — русские «А» и «Б» (на другом
## языке — его буквы, Tr.s).
const FLAG_NAME := {"A":"А","B":"Б"}   # i18n: таблица


static func handles(kind: String) -> bool:
	return kind in YARDS or kind in SURVEY


static func rows(kind: String) -> Array:
	return MAP if kind in SURVEY else YARD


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
	return ["←  Влево","↑  Вверх","↓  Вниз","→  Вправо","Посмотреть отсюда" if kind in SURVEY else "Начать заново"]   # i18n: таблица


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
			# Ответ из частей хост собирает на своём языке (ADR-013 § 3.1.2, до этапа Л3).
			state.note = Tr.s("С флажка %s видно: искать надо %s.") % [Tr.s(FLAG_NAME[ground]),Tr.s(compass(p,destination(kind)))]
		elif int(state.flags) == 3 and p == destination(kind): return true
		elif int(state.flags) != 3: state.note = "Сначала дойди до флажков А и Б и посмотри с каждого."   # i18n: таблица
		else: state.note = "Не здесь. Встань на клетку с колечком — там сходятся оба взгляда."   # i18n: таблица
		return false
	if button < 0 or button > 3: return false
	var next: Vector2i = p + DIR[button]
	if map[next.y][next.x] == "#": return false
	var i := boxes.find(next)
	if i >= 0:
		var beyond: Vector2i = next + DIR[button]
		if map[beyond.y][beyond.x] == "#" or boxes.has(beyond):
			state.note = "Ящик упёрся. Зайди к нему с другой стороны."   # i18n: таблица
			return false
		boxes[i] = beyond
	state.p = next
	if kind in SURVEY: return false
	for box in boxes:
		if map[box.y][box.x] != ".": return false
	return true


## Что видно на пульте — на языке игрока (каждое устройство собирает само из состояния v).
static func readout(kind: String, v: Dictionary) -> String:
	if kind in YARDS: return Tr.s("Жёлтый кружок — твоя тележка. Толкай ею ящики на кольца. Тележка двигает один ящик перед собой.")
	var d := destination(kind)
	var a := Vector2i(1,1)
	var b := Vector2i(1,6)
	var flags := int(v.get("flags",0))
	if flags == 0: return Tr.s("Жёлтый кружок — это ты. Дойди до флажка А, потом до флажка Б. На каждом нажми «Посмотреть отсюда».")
	if flags != 3: return Tr.s("Теперь дойди до второго флажка и посмотри с него.   %s") % _sighting("A" if flags & 1 else "B", a if flags & 1 else b, d)
	return Tr.s("Оба взгляда сходятся на клетке с колечком. Встань на неё и нажми «Посмотреть отсюда».   %s   %s") % [_sighting("A",a,d),_sighting("B",b,d)]


## Взгляд с флажка (буква на карте: A или B): сторона и сколько шагов — на языке игрока.
static func _sighting(flag: String, from: Vector2i, to: Vector2i) -> String:
	return Tr.s("%s: %s, шагов %d.") % [Tr.s(FLAG_NAME[flag]),Tr.s(compass(from,to)),roundi(Vector2(from).distance_to(Vector2(to)))]


static func paint(view: Control,kind: String,raw: Dictionary) -> void:
	var state := raw if raw.has("p") else initial(kind)
	var map := rows(kind)
	# Клетка — до 30 px (было 20 при высоте схемы 106, то есть 13): карту видно без лупы.
	var unit := minf(minf(view.size.y/(map.size()+0.3),view.size.x/(String(map[0]).length()+0.3)),30.0)
	var origin := (view.size-Vector2(String(map[0]).length(),map.size())*unit)*0.5
	for y in map.size():
		for x in String(map[y]).length():
			var p := Vector2i(x,y)
			var rect := Rect2(origin+Vector2(p)*unit,Vector2.ONE*unit-Vector2.ONE)
			var tile: String = map[y][x]
			view.draw_rect(rect,Color("#526274") if tile == "#" else Color("#293845"))
			if tile in ["A","B"]:
				view.draw_string(ThemeDB.fallback_font,rect.position+Vector2(0,unit*0.8),Tr.s(FLAG_NAME[tile]),HORIZONTAL_ALIGNMENT_CENTER,unit,roundi(unit*0.8),Color("#ffe197"))
			if tile == ".": view.draw_arc(rect.get_center(),unit*0.37,0,TAU,16,Color("#86e5d4"),maxf(2.0,unit*0.1))
			if state.boxes.has(p):
				view.draw_rect(rect.grow(-2),Color("#bb895b"))
				view.draw_rect(Rect2(rect.position+Vector2(unit*0.42,2),Vector2(unit*0.16,unit-5)),Color("#ffd77e"))
			if state.p == p: view.draw_circle(rect.get_center(),unit*0.31,Color("#fff0ac"))
			if kind in SURVEY and tile != "#" and int(state.flags) == 3:
				var d := destination(kind)
				var a := Vector2i(1,1)
				var b := Vector2i(1,6)
				var clue_a := same_bearing(a,p,d)
				var clue_b := same_bearing(b,p,d)
				if clue_a or clue_b:
					view.draw_circle(rect.get_center(),unit*0.1,Color("#aae3ce") if clue_a else Color("#bc9fd4"))
				if clue_a and clue_b: view.draw_arc(rect.get_center(),unit*0.42,0,TAU,20,Color("#ffe394"),maxf(2.0,unit*0.1))


static func same_bearing(anchor: Vector2i, p: Vector2i, target: Vector2i) -> bool:
	return compass(anchor,p)==compass(anchor,target) and anchor.distance_squared_to(p) == anchor.distance_squared_to(target)
