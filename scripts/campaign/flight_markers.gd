extends Node2D
var mission
var age := 0.0
const AMBER := Color("#ffd178")
const LIGHT := Color("#88e4d1")
const WOOD := Color("#b18062")
const INK := Color("#3a3640")
const WOOD_DARK := Color("#7a5644")
const PAPER := Color("#efdab0")
const STONE_DARK := Color("#5f6b78")
## Трое из Снега в порядке отряда: Уголёк, Ива, Тиша.
const CREW := ["ember","iva","tisha"]


## Рисунки станций, сани и котики отряда — под героем (z 4, как таблички мира и обломки):
## на z 12 табличка станции закрывала котику морду, стоило встать на неё (#1461). Стрелки
## «иди сюда» — отдельным слоем поверх всего.
const Z_PROPS := 4
const Z_PINS := 12
var pins: Node2D
## Здания главы 5 — почта Снега и маяк — за клетками мира (flight_backdrop.gd, #1495).
var backdrop: Node2D


func _ready() -> void:
	z_index = Z_PROPS
	pins = Node2D.new()
	pins.name = "Pins"
	pins.z_as_relative = false
	pins.z_index = Z_PINS
	pins.draw.connect(_draw_pins)
	add_child(pins)
	backdrop = preload("res://scripts/campaign/flight_backdrop.gd").new()
	backdrop.name = "Backdrop"
	backdrop.mission = mission
	add_child(backdrop)


func _process(dt: float) -> void:
	age += dt
	cast_left -= dt
	if cast_left <= 0.0:
		cast_left = 1.0
		_cast()
	queue_redraw()
	pins.queue_redraw()


func _exit_tree() -> void:
	# Глава кончилась — Уголёк снова дома, жители расходятся по своим местам сами.
	var scout := _villager(Village.SCOUT)
	if scout != null: scout.visible = true


## Жители деревни играют в главе самих себя. Раньше у станции рисовали кота-двойника:
## рядом с настоящей Бабушкой стояла вторая, а «пропавший» Уголёк гулял по Мурграду.
const CAST := {"table": Village.ELDER, "ryzh": Village.SMITH, "lens": Village.GARDENER}
var cast_left := 0.0


func _villager(index: int) -> VillageCat:
	for n in World.village_npcs:
		if is_instance_valid(n) and int(n.index) == index: return n
	return null


## Жителя ставим к его станции, пока она нужна; Уголька в деревне нет — он в Снегу.
func _cast() -> void:
	if not is_instance_valid(mission): return
	var scout := _villager(Village.SCOUT)
	if scout != null: scout.visible = false
	for key in CAST:
		if not mission.stations.has(key) or mission.found.has(key): continue
		var actor := _villager(CAST[key])
		var spot: Vector2 = mission.pos(key)
		if actor == null or not spot.is_finite(): continue
		var stand := spot+Vector2(-14 if key == "lens" else 0,-3)
		if actor.home.distance_to(stand) < 1.0: continue
		actor.home = stand
		actor.position = stand
		actor._target_x = stand.x


## Настоящий житель уже стоит у станции — двойника не рисуем.
func _played_by_villager(key: String) -> bool:
	if not CAST.has(key): return false
	var actor := _villager(CAST[key])
	return actor != null and actor.global_position.distance_to(mission.pos(key)) < 48.0


func _draw() -> void:
	if not is_instance_valid(mission): return
	if mission.result == Mission.Result.WON and mission.chapter == 5:
		for i in 3:
			draw_set_transform(mission.pos("stove")+Vector2((i-1)*21,0),0,Vector2.ONE)
			_cat(mission.look_of(CREW[i]))
		draw_set_transform(Vector2.ZERO,0,Vector2.ONE)
		return
	if mission.result != Mission.Result.RUNNING: return
	if mission.chapter == 4 and World.biome == Biomes.SNOW: return
	var visible_rect := get_viewport_rect().grow(80.0)
	var camera := get_canvas_transform()
	for key in mission.stations:
		var p: Vector2 = mission.pos(key)
		if not p.is_finite() or not visible_rect.has_point(camera*p): continue
		if key in ["arcs","land","fuel","defend","home"]: continue
		var active: bool = mission.available(key)
		if not active and not mission.found.has(key) and key not in ["shutter","puddle"]: continue
		draw_set_transform(p,0,Vector2.ONE)
		# Двор с зеркалами сам себе метка: рисунок станции закрывал нижнее зеркало.
		if not mission.radio_cells.has(key): _prop(key, mission.stations[key].kind)
	if mission.can_swap_cargo():
		draw_set_transform(mission.action_point("@cargo"),0,Vector2.ONE)
		_box(Vector2.ZERO)
	for i in mission.runners.size():
		var p: Vector2 = mission.runners[i]
		draw_set_transform(p,0,Vector2.ONE)
		if mission.chapter == 3:
			draw_line(Vector2(-14,6),Vector2(13,6),LIGHT,2)
			draw_line(Vector2(13,6),Vector2(17,2),LIGHT,2)
			draw_rect(Rect2(-12,0,24,5),WOOD)
			for crate in sled_load(): _box(Vector2(-7 if crate == "coal" else 7,-3))
			if mission.brake: draw_line(Vector2(-11,2),Vector2(-14,9),AMBER,2)
		else:
			_cat(mission.look_of(CREW[i%3]))
			draw_string(ThemeDB.fallback_font,Vector2(-15,-19),tr(["Уголёк","Ива","Тиша"][i%3]),HORIZONTAL_ALIGNMENT_LEFT,-1,7,AMBER)   # i18n: таблица
	draw_set_transform(Vector2.ZERO,0,Vector2.ONE)


## Где качаются стрелки и на какой высоте острие: [точка станции, высота]. Только над тем,
## что предстоит сделать (pinned). Ящик «Поменять третий ящик» в главе 4 — по желанию: стрелка
## над ним спорила со стрелкой шага, и к «защите» ребёнок шёл к ящику (#1458).
func pin_anchors() -> Array:
	var anchors := []
	if not is_instance_valid(mission) or mission.result != Mission.Result.RUNNING: return anchors
	if mission.chapter == 4 and World.biome == Biomes.SNOW: return anchors
	for key in mission.stations:
		var p: Vector2 = mission.pos(key)
		if not p.is_finite() or key in ["arcs","land","fuel","defend","home"] or not pinned(key): continue
		# Двор с зеркалами — стрелка выше: над нижним зеркалом.
		anchors.append([p, -58.0 if mission.radio_cells.has(key) else -28.0])
	return anchors


## Стрелка «иди сюда» — над станцией, которую ещё предстоит сделать. Набор в дорогу после
## выбора можно поменять (станция открыта), но стрелка над ним спорила со стрелкой к котолёту (#1446).
func pinned(key: String) -> bool:
	return mission.available(key) and not mission.found.has(key)


## Стрелка с обводкой и качанием на 2 px — в этом прямоугольнике от станции; height — острие.
func _pin_box(height: float) -> Rect2:
	return Rect2(-7.0,height-10.0,14.0,14.0)


## Стрелка не ложится на надписи жителей у станции (#1378): на высоте 28 px над станцией она
## закрывала табличку имени того, кто у станции стоит, — «Бабушк▼урлыка». Задела имя, метку
## задания или облачко — встаёт над ними. at — станция в координатах узла, height — обычная
## высота острия; возвращает высоту, на которой стрелка ни с чьими надписями не пересекается.
func _pin_height(at: Vector2, height: float) -> float:
	for _pass in 3:
		var raised := false
		for n in World.village_npcs:
			if not is_instance_valid(n) or not n is VillageCat or not n.is_visible_in_tree(): continue
			var labels: Rect2 = n.labels_rect()
			if not labels.has_area(): continue
			labels.position += to_local(n.global_position)-at
			if not _pin_box(height).intersects(labels): continue
			height = labels.position.y-5.0
			raised = true
		if not raised: break
	return height


## Стрелка над станцией. Была 6 × 5 px без обводки и терялась на снегу и на светлом небе.
func _pin(at: Vector2, height: float) -> void:
	var tip := at+Vector2(0,height+sin(age*3)*2.0)
	pins.draw_colored_polygon(PackedVector2Array([tip+Vector2(0,2),tip+Vector2(-7,-8),tip+Vector2(7,-8)]),INK)
	pins.draw_colored_polygon(PackedVector2Array([tip,tip+Vector2(-5,-7),tip+Vector2(5,-7)]),AMBER)


## Слой стрелок: те же точки, что pin_anchors, поверх героя и всего мира.
func _draw_pins() -> void:
	var visible_rect := get_viewport_rect().grow(80.0)
	var camera := get_canvas_transform()
	for anchor in pin_anchors():
		var at: Vector2 = anchor[0]
		if visible_rect.has_point(camera*at): _pin(at, _pin_height(at, anchor[1]))


func _box(at: Vector2) -> void:
	draw_rect(Rect2(at+Vector2(-7,-7),Vector2(14,11)),WOOD)
	draw_rect(Rect2(at+Vector2(-2,-7),Vector2(3,11)),AMBER)
	draw_rect(Rect2(at+Vector2(-7,-7),Vector2(14,11)),INK,false,1)


## Ящики погрузки — там, где груз сейчас (#1443). Раньше ящик станции стоял и после
## погрузки: уголь и линза «двоились» — один на санях, другой на месте, а после разгрузки
## сани так и везли оба. Погрузили — у станции пусто; разгрузили — сани пустые, оба ящика
## у ангара, пока их не убрали в котолёт. Сколько ящиков у станции:
func crates_at(key: String) -> int:
	if key != "unload": return 0 if mission.found.has(key) else 1
	return 2 if mission.found.has(key) and not mission.found.has("hull") else 0


## Что везут сани: груз едет до ангара.
func sled_load() -> Array:
	var aboard := []
	if mission.found.has("unload"): return aboard
	for key in ["coal","lens"]:
		if mission.found.has(key): aboard.append(key)
	return aboard


## У ангара до разгрузки — поддон под ящики.
func _cargo(key: String) -> void:
	match crates_at(key):
		1: _box(Vector2.ZERO)
		2:
			_box(Vector2(-7,0))
			_box(Vector2(8,0))
		_:
			if key == "unload" and not mission.found.has(key):
				draw_rect(Rect2(-11,4,22,3),WOOD)
				draw_rect(Rect2(-11,4,22,3),INK,false,1)


func _cat(look: int) -> void:
	Avatar.draw(self,Avatar.layout(look,1,0.0,age,0.0,false,false),look,{"breath":age,"outfit":BiomeStyle.outfit(World.biome)})


func _prop(key: String, kind: String) -> void:
	# Глава 5 (#1495): маяк — сам фонарь на башне (рисунок за клетками), печка — печка, у поста
	# сигнала — телескоп: в него «видно почту Мурграда».
	if mission.chapter == 5:
		if key == "beacon":
			return
		if key == "stove":
			_stove(mission.found.has(key))
			return
		if key == "reply":
			kind = "scope"
	# Глава 3 (#1497): у станции то, о чём она говорит, как в окне станции, — а не ящик и табличка.
	if mission.chapter == 3:
		match key:
			"order":
				_board()
				return
			"timber":
				_canopy(mission.found.has(key))
				return
			"gate":
				_gate(mission.found.has(key))
				return
			"tracks":
				_shelf()
				return
	if kind == "cat":
		if key in CREW and not mission.runners.is_empty(): return
		if not _played_by_villager(key): _cat(mission.look_of(key))
		if key == "table":
			draw_rect(Rect2(5,-3,17,2),WOOD)
			draw_rect(Rect2(7,-1,2,8),WOOD)
			draw_rect(Rect2(18,-1,2,8),WOOD)
			draw_rect(Rect2(9,-4,9,5),Color("#d59a91"))
			draw_rect(Rect2(11,-7,3,3),AMBER)
		return
	if kind == "shutter":
		draw_rect(Rect2(-9,-18,18,18),WOOD)
		draw_rect(Rect2(-6,-15,12,12),INK if mission.found.has(key) else AMBER)
		if mission.found.has(key):
			for i in 3: draw_line(Vector2(-6,-14+i*4),Vector2(6,-14+i*4),WOOD,2)
		return
	if kind == "load":
		_cargo(key)
	elif kind in ["kit","order","glass","forge","hull"]:
		_box(Vector2.ZERO)
	elif kind in ["scope","bearing","beam","beam_short","beam_return","cross"]:
		draw_line(Vector2(0,-7),Vector2(-6,6),WOOD,2)
		draw_line(Vector2(0,-7),Vector2(6,6),WOOD,2)
		draw_line(Vector2(-8,-4),Vector2(9,-13),INK,5)
		draw_circle(Vector2(9,-13),3,LIGHT)
	elif kind == "observe":
		draw_line(Vector2(-12,5),Vector2(10,5),LIGHT,2)
		var t := fmod(age,3.8)
		if t<0.23 or (t>0.52 and t<0.76) or (t>1.05 and t<1.9):
			draw_line(Vector2(-4,3),Vector2(6,3),AMBER,2)
	else:
		draw_rect(Rect2(-2,-10,4,17),WOOD)
		draw_rect(Rect2(-9,-14,18,10),INK)
		draw_line(Vector2(-6,-9),Vector2(5,-9),LIGHT,1)


## Доска заказов на двух столбиках, на ней три листка — заказы с кнопок окна.
func _board() -> void:
	draw_rect(Rect2(-14,-4,3,12),WOOD_DARK)
	draw_rect(Rect2(11,-4,3,12),WOOD_DARK)
	draw_rect(Rect2(-17,-19,34,16),WOOD)
	draw_rect(Rect2(-17,-19,34,16),INK,false,1)
	for i in 3:
		draw_rect(Rect2(-14+i*10,-17,8,11),PAPER)
		draw_rect(Rect2(-11+i*10,-18,2,2),Color("#d0574e"))


## Навес на двух столбах; под ним две балки, пока их не взяли.
func _canopy(taken: bool) -> void:
	draw_line(Vector2(-15,8),Vector2(-15,-15),WOOD_DARK,2)
	draw_line(Vector2(15,8),Vector2(15,-11),WOOD_DARK,2)
	draw_colored_polygon(PackedVector2Array([Vector2(-19,-18),Vector2(19,-13),Vector2(19,-10),Vector2(-19,-15)]),Color("#6a4f3f"))
	if taken: return
	for row in 2:
		var beam := Rect2(-12+row*2,3-row*4,24-row*4,4)
		draw_rect(beam,WOOD)
		draw_rect(beam,INK,false,1)


## Ворота в каменной стене: решётка опущена, пока воду не спустили; открыли — поднята.
func _gate(open: bool) -> void:
	draw_rect(Rect2(-18,-16,36,24),STONE_DARK)
	draw_line(Vector2(-18,-8),Vector2(18,-8),INK,1)
	draw_line(Vector2(-18,0),Vector2(18,0),INK,1)
	draw_rect(Rect2(-8,-10,16,18),Color("#1f2733"))
	var low := -6.0 if open else 8.0
	for i in 4:
		draw_line(Vector2(-6+i*4,-10),Vector2(-6+i*4,low),AMBER,2)
	draw_line(Vector2(-8,low-3),Vector2(8,low-3),AMBER,2)


## Пустая полка на кронштейнах, и от неё по земле уходит след колёс.
func _shelf() -> void:
	draw_rect(Rect2(-18,-12,16,3),WOOD)
	draw_line(Vector2(-16,-9),Vector2(-13,-5),WOOD_DARK,2)
	draw_line(Vector2(-6,-9),Vector2(-3,-5),WOOD_DARK,2)
	for i in 4:
		var x := -2.0+i*6.0
		draw_line(Vector2(x,5),Vector2(x+4,5),Color("#3a2e2a"),2)
		draw_line(Vector2(x+2,8),Vector2(x+6,8),Color("#3a2e2a"),2)


## Печка почты Снега: чугунная, с трубой в стену; разожгли — за дверцей огонь.
func _stove(lit: bool) -> void:
	draw_rect(Rect2(-9,-6,18,14),INK)
	draw_rect(Rect2(-10,-8,20,3),Color("#55505c"))
	draw_rect(Rect2(-4,-22,5,15),Color("#55505c"))
	draw_rect(Rect2(-5,-2,10,7),AMBER if lit else Color("#2a262e"))
	if lit:
		var flick := 1.0 + 0.25 * sin(age * 9.0)
		draw_circle(Vector2(0,1),6.0*flick,Color(1.0,0.7,0.3,0.3))
	draw_rect(Rect2(-8,8,3,2),INK)
	draw_rect(Rect2(5,8,3,2),INK)
