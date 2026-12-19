extends Node2D
## Здания глав «Первого рейса» за клетками мира. Глава 1 — вышка над площадкой «Посмотри с
## вышки» и ива у тихой заводи (#1506). Глава 2 — почта под двориком «вывески», стены мастерской
## и приёмника за их двориками (#1510). Глава 3 — ангар у площадки погрузки, а в нём котолёт с
## открытым люком трюма, пока его грузят (#1497).
## Здания главы 5 «Трое на перевале» (#1495): почта Снега — дом с двумя трубами и тремя
## окнами, как на открытке Уголька и в телескопе с маяка, — и старый маяк, заметённый до
## первого окна. Раньше станции стояли на голом снегу табличками: «Маяк светит!» — а маяка нет.
## Рисунок — фон за клетками мира (z −1, как задние стены домиков): котик, ступени и ящики
## перед ним, ходить он не мешает. Разожгли печку — окна почты светятся и из труб идёт дым;
## починили маяк — фонарь горит и метёт лучом.

var mission
var age := 0.0

## За клетками мира (они на z 0), но перед небом — там же, где задние стены домиков.
const Z_BACKDROP := -1
## Ракета у почты: столько клеток от её середины до края крыла.
const ROCKET_HALF := 2
## Стены почты, крыша и труба, px.
const POST_WALL_H := 72.0
const ROOF_H := 30.0
const EAVE := 10.0
## Башня маяка: ширина у фонаря и у земли, px; полосы — по BAND px.
const TOWER_TOP_W := 36.0
const TOWER_BASE_W := 52.0
const BAND := 14.0
## Фонарь над площадкой маяка, px; луч — длина.
const LANTERN_W := 44.0
const LANTERN_H := 40.0
const BEAM_LEN := 420.0

const WALL := Color("#8a5a44")
const WALL_SEAM := Color("#6b4434")
const ROOF := Color("#5b3a4a")
const SNOW := Color("#eef3f7")
const BRICK := Color("#9c4f3f")
const FRAME := Color("#2e2a33")
const GLASS_COLD := Color("#3d4f66")
const GLASS_WARM := Color("#ffcf6e")
const ENVELOPE := Color("#d9a441")
const SMOKE := Color(0.86, 0.88, 0.92, 0.6)
const TOWER_WHITE := Color("#e8e4dc")
const TOWER_RED := Color("#c4453c")
const LAMP_OFF := Color("#4a4f5c")
const LAMP_ON := Color("#ffe08a")
const BEAM := Color(1.0, 0.92, 0.55, 0.2)
## Ангар главы 3: стены из профлиста, крыша, балки.
const HANGAR_WALL := Color("#4c5a6b")
const HANGAR_SEAM := Color("#3e4a5a")
const HANGAR_ROOF := Color("#9e5a52")
const HANGAR_BEAM := Color("#5a4f56")
## Ангар: ряды стен над полом и крыши над стенами (под ним расчищено 12 рядов воздуха).
const HANGAR_WALL_ROWS := 8
const HANGAR_ROOF_ROWS := 3
## Вышка главы 1: ноги, раскосы и крыша на столбиках, px.
const TOWER_WOOD := Color("#7a5644")
const TOWER_ROOF := Color("#9e5a52")
const WATCH_ROOF_H := 44.0
## Ива у заводи: ствол, ветки.
const WILLOW_BARK := Color("#6b4f3f")
const WILLOW_LEAF := Color("#8fbf6a")
const WILLOW_LEAF_DARK := Color("#6f9e52")
## Глава 2: дворик луча — 9 клеток от c.x − 3 и 5 рядов воздуха над полом (FirstFlight._radio_yard).
const YARD_LEFT := 3
const YARD_CELLS := 9
const YARD_ROWS := 5
const BRICK_WALL := Color("#7c4d43")
const BRICK_SEAM := Color("#5e3832")
const SHELF := Color("#a0764f")


func _ready() -> void:
	z_as_relative = false
	z_index = Z_BACKDROP


func _process(dt: float) -> void:
	age += dt
	if active() or hangar_active() or village_active() or radio_active():
		queue_redraw()


## Глава 5 на своём месте: у неё есть почта с печкой и маяк. После победы рисунок остаётся —
## почта светится, маяк горит.
func active() -> bool:
	return mission != null and is_instance_valid(mission) and int(mission.chapter) == 5 \
			and mission.positions.has("home") and mission.positions.has("stove") and mission.positions.has("beacon")


## Печку разожгли: окна светятся, из труб дым.
func post_lit() -> bool:
	return active() and (mission.found.has("stove") or int(mission.result) == Mission.Result.WON)


## Маяк починили: лампа горит, луч метёт.
func beacon_lit() -> bool:
	return active() and (mission.found.has("beacon") or int(mission.result) == Mission.Result.WON)


## Стены почты в px мира: от станции «home» (правее ракеты — ракета садится у почты) до
## станции «pipe» под крыльцом, пол — пол станции печки.
func post_rect() -> Rect2:
	var home: Vector2i = mission.positions["home"]
	var stove: Vector2i = mission.positions["stove"]
	var pipe: Vector2i = mission.positions.get("pipe", stove + Vector2i(3, 0))
	var left: int = home.x
	if Game.voyage != null:
		var rocket: Vector2i = Game.voyage.rocket_cell
		if absi(rocket.x - home.x) <= ROCKET_HALF * 4:
			left = maxi(left, rocket.x + ROCKET_HALF + 1)
	var right: int = maxi(pipe.x, stove.x + 2) + 1
	var floor_y: float = float((stove.y + 1) * World.TILE)
	return Rect2(float(left * World.TILE), floor_y - POST_WALL_H, float((right - left) * World.TILE), POST_WALL_H)


## Три окна почты («вижу все три окна!») — правее двери, над головой котика.
func windows() -> Array:
	var r: Rect2 = post_rect()
	var out: Array = []
	var span: float = r.size.x - 44.0
	for i in 3:
		var cx: float = r.position.x + 40.0 + span * (float(i) + 0.5) / 3.0
		out.append(Rect2(cx - 10.0, r.position.y + 14.0, 20.0, 18.0))
	return out


## Башня маяка в px мира: от настила площадки станции «beacon» до земли под ней (и на
## клетку в снег), по середине станции; ширина — у земли.
func tower_rect() -> Rect2:
	var b: Vector2i = mission.positions["beacon"]
	var ground: int = b.y + 2
	while ground < World.H - 1 and not World.is_solid_cell(Vector2i(b.x, ground)):
		ground += 1
	var top_y: float = float((b.y + 2) * World.TILE)
	var base_y: float = float((ground + 1) * World.TILE)
	var cx: float = float(b.x * World.TILE) + float(World.TILE) * 0.5
	return Rect2(cx - TOWER_BASE_W * 0.5, top_y, TOWER_BASE_W, base_y - top_y)


## Фонарь маяка над площадкой: котик у станции стоит в нём.
func lantern_rect() -> Rect2:
	var b: Vector2i = mission.positions["beacon"]
	var floor_y: float = float((b.y + 1) * World.TILE)
	var cx: float = float(b.x * World.TILE) + float(World.TILE) * 0.5
	return Rect2(cx - LANTERN_W * 0.5, floor_y - LANTERN_H, LANTERN_W, LANTERN_H)


## Глава 3: ангар стоит на площадке погрузки котолёта («hull»).
func hangar_active() -> bool:
	return mission != null and is_instance_valid(mission) and int(mission.chapter) == 3 \
			and mission.positions.has("hull")


## Котолёт в ангаре рисуем сами, пока его грузят. «Загрузи ящики в котолёт» сделано — на этом
## месте настоящий котолёт (FirstFlight._effect), в него садятся в главе 4.
func hangar_ship() -> bool:
	if not hangar_active() or mission.found.has("hull"):
		return false
	var v = Game.voyage
	return v == null or v.rocket_cell != Vector2i(mission.positions["hull"]) or float(v.rocket_build) < 1.0


## Ангар в px мира: на расчищенной под него площадке (FirstFlight.build — от pad.x − 5 до
## pad.x + 8, двенадцать рядов воздуха над каменным полом): стены и крыша.
func hangar_rect() -> Rect2:
	var pad: Vector2i = mission.positions["hull"]
	var top: int = pad.y + 1 - HANGAR_WALL_ROWS - HANGAR_ROOF_ROWS
	return Rect2(float((pad.x - 5) * World.TILE), float(top * World.TILE), float(14 * World.TILE),
			float((HANGAR_WALL_ROWS + HANGAR_ROOF_ROWS) * World.TILE))


## Балка под крышей ангара, px мира: под ней стоит котолёт.
func hangar_eave_y() -> float:
	return hangar_rect().end.y - float(HANGAR_WALL_ROWS * World.TILE)


## Где стоит котолёт в ангаре: середина клетки площадки, низ сопла — пол.
func hangar_ship_foot() -> Vector2:
	var pad: Vector2i = mission.positions["hull"]
	return Vector2(float(pad.x * World.TILE) + float(World.TILE) * 0.5, float((pad.y + 1) * World.TILE))


## Глава 1: вышка у станции «roof» и ива у станции «creek».
func village_active() -> bool:
	return mission != null and is_instance_valid(mission) and int(mission.chapter) == 1 \
			and mission.positions.has("roof") and mission.positions.has("creek")


## Вышка в px мира: от крыши над площадкой станции «roof» до земли под ней; ширина — площадка.
func watchtower_rect() -> Rect2:
	var c: Vector2i = mission.positions["roof"]
	var ground: int = c.y + 2
	while ground < World.H - 1 and not World.is_solid_cell(Vector2i(c.x, ground)):
		ground += 1
	var floor_y: float = float((c.y + 1) * World.TILE)
	var top: float = floor_y - WATCH_ROOF_H - 14.0
	return Rect2(float((c.x - 1) * World.TILE), top, float(3 * World.TILE), float((ground + 1) * World.TILE) - top)


## Карниз крыши вышки, px мира: над головой котика на площадке.
func watch_eave_y() -> float:
	var c: Vector2i = mission.positions["roof"]
	return float((c.y + 1) * World.TILE) - WATCH_ROOF_H


## Ива у заводи: прямоугольник кроны в px мира — ветки свисают над станцией «creek».
func willow_rect() -> Rect2:
	var c: Vector2i = mission.positions["creek"]
	var foot: Vector2 = Vector2(float(c.x * World.TILE) + float(World.TILE) * 0.5, float((c.y + 1) * World.TILE))
	return Rect2(foot.x - 62.0, foot.y - 96.0, 92.0, 60.0)


## Глава 2: дворики вывески почты, мастерской и луча «обратно».
func radio_active() -> bool:
	return mission != null and is_instance_valid(mission) and int(mission.chapter) == 2 \
			and mission.positions.has("eaves") and mission.positions.has("workshop") and mission.positions.has("receive")


## Дом почты под двориком «вывески», px мира: по ширине дворика, от его пола до земли — до самой
## низкой земли под ним, чтобы на склоне не висел над ямой (ниже земли его закрывают клетки).
func post_office_rect() -> Rect2:
	var c: Vector2i = mission.positions["eaves"]
	var deepest: int = c.y + 2
	for x in range(c.x - YARD_LEFT, c.x - YARD_LEFT + YARD_CELLS):
		deepest = maxi(deepest, _ground_below(x, c.y + 2))
	var top: float = float((c.y + 2) * World.TILE)
	return Rect2(float((c.x - YARD_LEFT) * World.TILE), top, float(YARD_CELLS * World.TILE), float((deepest + 1) * World.TILE) - top)


## Где стоит дверь почты: верх земли под серединой дома, px мира.
func post_door_y() -> float:
	var c: Vector2i = mission.positions["eaves"]
	return float(_ground_below(c.x - YARD_LEFT + int(YARD_CELLS * 0.5), c.y + 2) * World.TILE)


## Первая твёрдая клетка в столбце x, начиная с ряда y (или дно мира).
func _ground_below(x: int, y: int) -> int:
	var ground: int = y
	while ground < World.H - 1 and not World.is_solid_cell(Vector2i(x, ground)):
		ground += 1
	return ground


## Стена за двориком на земле (мастерская, приёмник), px мира: весь воздух дворика над полом.
func yard_wall_rect(key: String) -> Rect2:
	var c: Vector2i = mission.positions[key]
	return Rect2(float((c.x - YARD_LEFT) * World.TILE), float((c.y + 1 - YARD_ROWS) * World.TILE),
			float(YARD_CELLS * World.TILE), float(YARD_ROWS * World.TILE))


func _draw() -> void:
	if radio_active():
		_draw_post_office()
		_draw_workshop(yard_wall_rect("workshop"))
		_draw_receiver(yard_wall_rect("receive"))
	if village_active():
		_draw_watchtower()
		_draw_willow()
	if hangar_active():
		_draw_hangar()
	if not active():
		return
	_draw_tower()
	_draw_post()


## Почта Мурграда: дворик «вывески» — её плоская крыша, под ним дом до земли.
func _draw_post_office() -> void:
	var r: Rect2 = post_office_rect()
	draw_rect(r, WALL)
	var y: float = r.position.y + 9.0
	while y < r.end.y:
		draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), WALL_SEAM, 1.0)
		y += 9.0
	# Карниз под полом дворика.
	draw_rect(Rect2(r.position.x - 4.0, r.position.y, r.size.x + 8.0, 5.0), HANGAR_BEAM)
	# Дверь посередине, над ней табличка с конвертом.
	var door := Rect2(r.get_center().x - 9.0, post_door_y() - 30.0, 18.0, 30.0)
	draw_rect(door, WALL_SEAM)
	draw_rect(door, FRAME, false, 2.0)
	draw_circle(door.position + Vector2(14.0, 16.0), 1.5, GLASS_WARM)
	var plate := Rect2(door.position.x - 2.0, door.position.y - 14.0, 22.0, 11.0)
	draw_rect(plate, SNOW)
	draw_rect(Rect2(plate.position.x + 5.0, plate.position.y + 2.0, 12.0, 7.0), ENVELOPE)
	draw_line(plate.position + Vector2(5.0, 2.0), plate.position + Vector2(11.0, 6.0), FRAME, 1.0)
	draw_line(plate.position + Vector2(17.0, 2.0), plate.position + Vector2(11.0, 6.0), FRAME, 1.0)
	# Два окна по сторонам от двери — тёплый свет.
	for side in [-1.0, 1.0]:
		var win := Rect2(r.get_center().x + side * 40.0 - 10.0, door.position.y + 4.0, 20.0, 16.0)
		draw_rect(win.grow(3.0), Color(1.0, 0.8, 0.4, 0.18))
		draw_rect(win, GLASS_WARM)
		draw_rect(win, FRAME, false, 2.0)
		draw_line(Vector2(win.get_center().x, win.position.y), Vector2(win.get_center().x, win.end.y), FRAME, 1.0)


## Мастерская за двориком: кирпичная стена, окно, полка с инструментом.
func _draw_workshop(r: Rect2) -> void:
	draw_rect(r, BRICK_WALL)
	var row: int = 0
	var y: float = r.position.y
	while y < r.end.y:
		draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), BRICK_SEAM, 1.0)
		var x: float = r.position.x + (8.0 if row % 2 == 1 else 0.0)
		while x < r.end.x:
			draw_line(Vector2(x, y), Vector2(x, minf(y + 8.0, r.end.y)), BRICK_SEAM, 1.0)
			x += 16.0
		y += 8.0
		row += 1
	# Окно в середине стены, под ним полка: молоток и ключ.
	var win := Rect2(r.get_center().x - 14.0, r.position.y + 10.0, 28.0, 18.0)
	draw_rect(win, Color(0.55, 0.75, 0.85, 0.9))
	draw_rect(win, FRAME, false, 2.0)
	var shelf_y: float = win.end.y + 12.0
	draw_rect(Rect2(r.position.x + 18.0, shelf_y, 40.0, 3.0), SHELF)
	draw_rect(Rect2(r.position.x + 24.0, shelf_y - 9.0, 3.0, 9.0), SHELF)
	draw_rect(Rect2(r.position.x + 21.0, shelf_y - 11.0, 9.0, 4.0), FRAME)
	draw_line(Vector2(r.position.x + 42.0, shelf_y - 1.0), Vector2(r.position.x + 50.0, shelf_y - 10.0), FRAME, 2.0)
	draw_circle(Vector2(r.position.x + 51.0, shelf_y - 11.0), 3.0, FRAME)


## Приёмник луча «обратно»: дощатая стена и круглое окошко-приёмник.
func _draw_receiver(r: Rect2) -> void:
	draw_rect(r, WALL)
	var x: float = r.position.x + 8.0
	while x < r.end.x:
		draw_line(Vector2(x, r.position.y), Vector2(x, r.end.y), WALL_SEAM, 1.0)
		x += 12.0
	var eye := Vector2(r.get_center().x, r.position.y + 22.0)
	draw_circle(eye, 13.0, FRAME)
	draw_circle(eye, 10.0, Color(0.55, 0.75, 0.85, 0.9))
	draw_line(eye + Vector2(-10.0, 0.0), eye + Vector2(10.0, 0.0), FRAME, 1.0)
	draw_line(eye + Vector2(0.0, -10.0), eye + Vector2(0.0, 10.0), FRAME, 1.0)


func _draw_watchtower() -> void:
	var r: Rect2 = watchtower_rect()
	var c: Vector2i = mission.positions["roof"]
	var floor_y: float = float((c.y + 1) * World.TILE)
	var under: float = floor_y + float(World.TILE)
	var left: float = r.position.x + 4.0
	var right: float = r.end.x - 4.0
	# Ноги чуть врастопырку, между ними раскосы крест-накрест.
	var foot_l: float = left - 6.0
	var foot_r: float = right + 6.0
	draw_line(Vector2(left, under), Vector2(foot_l, r.end.y), TOWER_WOOD, 4.0)
	draw_line(Vector2(right, under), Vector2(foot_r, r.end.y), TOWER_WOOD, 4.0)
	var y: float = under
	while y + 28.0 < r.end.y:
		var k0: float = (y - under) / maxf(1.0, r.end.y - under)
		var k1: float = (y + 28.0 - under) / maxf(1.0, r.end.y - under)
		var l0: float = lerpf(left, foot_l, k0)
		var r0: float = lerpf(right, foot_r, k0)
		var l1: float = lerpf(left, foot_l, k1)
		var r1: float = lerpf(right, foot_r, k1)
		draw_line(Vector2(l0, y), Vector2(r1, y + 28.0), TOWER_WOOD, 2.0)
		draw_line(Vector2(r0, y), Vector2(l1, y + 28.0), TOWER_WOOD, 2.0)
		draw_line(Vector2(l1, y + 28.0), Vector2(r1, y + 28.0), TOWER_WOOD, 2.0)
		y += 28.0
	# Крыша на двух столбиках над площадкой: котик стоит под ней.
	var eave: float = floor_y - WATCH_ROOF_H
	draw_line(Vector2(left, floor_y), Vector2(left, eave), TOWER_WOOD, 3.0)
	draw_line(Vector2(right, floor_y), Vector2(right, eave), TOWER_WOOD, 3.0)
	draw_colored_polygon(PackedVector2Array([Vector2(left - 10.0, eave + 2.0), Vector2((left + right) * 0.5, r.position.y),
			Vector2(right + 10.0, eave + 2.0)]), TOWER_ROOF)
	draw_line(Vector2(left - 10.0, eave + 2.0), Vector2(right + 10.0, eave + 2.0), TOWER_WOOD, 2.0)
	# Перила с дальней стороны площадки.
	draw_line(Vector2(left, floor_y - 12.0), Vector2(right, floor_y - 12.0), TOWER_WOOD, 2.0)


func _draw_willow() -> void:
	var crown: Rect2 = willow_rect()
	var c: Vector2i = mission.positions["creek"]
	var foot_y: float = float((c.y + 1) * World.TILE)
	var trunk_x: float = crown.position.x + 18.0   # ствол левее станции, ветки — над ней
	# Ствол с изгибом к станции.
	draw_colored_polygon(PackedVector2Array([Vector2(trunk_x - 6.0, foot_y), Vector2(trunk_x + 6.0, foot_y),
			Vector2(trunk_x + 10.0, crown.position.y + 12.0), Vector2(trunk_x, crown.position.y + 10.0)]), WILLOW_BARK)
	# Крона и свисающие ветки над станцией — колышутся.
	draw_circle(Vector2(trunk_x + 6.0, crown.position.y + 6.0), 22.0, WILLOW_LEAF_DARK)
	draw_circle(Vector2(trunk_x + 34.0, crown.position.y + 10.0), 22.0, WILLOW_LEAF)
	draw_circle(Vector2(trunk_x + 58.0, crown.position.y + 14.0), 18.0, WILLOW_LEAF_DARK)
	var x: float = crown.position.x + 2.0
	var i: int = 0
	while x < crown.end.x - 4.0:
		var sway: float = sin(age * 1.3 + float(i) * 0.7) * 2.0
		var length: float = crown.size.y - 8.0 - float((i * 7) % 18)
		var col: Color = WILLOW_LEAF if i % 2 == 0 else WILLOW_LEAF_DARK
		draw_line(Vector2(x, crown.position.y + 10.0), Vector2(x + sway, crown.position.y + 10.0 + length), col, 3.0)
		x += 6.0
		i += 1


func _draw_hangar() -> void:
	var r: Rect2 = hangar_rect()
	var floor_y: float = r.end.y
	var eave_y: float = hangar_eave_y()
	# Задняя стена — профлист: полосы со швами.
	draw_rect(Rect2(r.position.x, eave_y, r.size.x, floor_y - eave_y), HANGAR_WALL)
	var x: float = r.position.x + 6.0
	while x < r.end.x:
		draw_line(Vector2(x, eave_y), Vector2(x, floor_y), HANGAR_SEAM, 2.0)
		x += 12.0
	# Двускатная крыша с выносом и балка под ней.
	draw_colored_polygon(PackedVector2Array([Vector2(r.position.x - EAVE, eave_y), Vector2(r.get_center().x, r.position.y),
			Vector2(r.end.x + EAVE, eave_y)]), HANGAR_ROOF)
	draw_rect(Rect2(r.position.x - 4.0, eave_y - 2.0, r.size.x + 8.0, 6.0), HANGAR_BEAM)
	# Столбы по краям проёма.
	draw_rect(Rect2(r.position.x, eave_y, 8.0, floor_y - eave_y), HANGAR_BEAM)
	draw_rect(Rect2(r.end.x - 8.0, eave_y, 8.0, floor_y - eave_y), HANGAR_BEAM)
	# Две лампы под балкой: тёплый свет на стене.
	for k in 2:
		var lamp := Vector2(r.position.x + r.size.x * (0.25 if k == 0 else 0.75), eave_y + 10.0)
		draw_line(Vector2(lamp.x, eave_y + 4.0), lamp, FRAME, 1.0)
		draw_circle(lamp + Vector2(0.0, 14.0), 16.0, Color(1.0, 0.85, 0.5, 0.12))
		draw_circle(lamp, 3.0, GLASS_WARM)
	if hangar_ship():
		Rocket.paint_hull(self, hangar_ship_foot(), -1.0e9, true)


func _draw_post() -> void:
	var r: Rect2 = post_rect()
	var lit: bool = post_lit()
	# Стены — доски с тёмными швами.
	draw_rect(r, WALL)
	var y: float = r.position.y + 9.0
	while y < r.end.y:
		draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), WALL_SEAM, 1.0)
		y += 9.0
	# Крыша с выносом, на коньке и скатах снег.
	var top: float = r.position.y - ROOF_H
	var ridge_l: float = r.position.x + r.size.x * 0.18
	var ridge_r: float = r.end.x - r.size.x * 0.18
	draw_colored_polygon(PackedVector2Array([Vector2(r.position.x - EAVE, r.position.y), Vector2(ridge_l, top),
			Vector2(ridge_r, top), Vector2(r.end.x + EAVE, r.position.y)]), ROOF)
	draw_rect(Rect2(ridge_l, top - 4.0, ridge_r - ridge_l, 5.0), SNOW)
	draw_line(Vector2(r.position.x - EAVE, r.position.y), Vector2(ridge_l, top), SNOW, 3.0)
	draw_line(Vector2(ridge_r, top), Vector2(r.end.x + EAVE, r.position.y), SNOW, 3.0)
	# Две трубы, как на открытке.
	for k in 2:
		var cx: float = r.position.x + r.size.x * (0.32 if k == 0 else 0.68)
		var chimney := Rect2(cx - 6.0, top - 18.0, 12.0, 20.0)
		draw_rect(chimney, BRICK)
		draw_rect(Rect2(chimney.position.x - 2.0, chimney.position.y - 3.0, 16.0, 4.0), SNOW)
		if lit:
			_smoke(Vector2(cx, chimney.position.y - 4.0), float(k) * 0.37)
	# Дверь у станции «home», над ней табличка с конвертом.
	var door := Rect2(r.position.x + 8.0, r.end.y - 30.0, 18.0, 30.0)
	draw_rect(door, WALL_SEAM)
	draw_rect(door, FRAME, false, 2.0)
	draw_circle(door.position + Vector2(14.0, 16.0), 1.5, GLASS_WARM)
	var plate := Rect2(door.position.x - 2.0, door.position.y - 14.0, 22.0, 11.0)
	draw_rect(plate, SNOW)
	draw_rect(Rect2(plate.position.x + 5.0, plate.position.y + 2.0, 12.0, 7.0), ENVELOPE)
	draw_line(plate.position + Vector2(5.0, 2.0), plate.position + Vector2(11.0, 6.0), FRAME, 1.0)
	draw_line(plate.position + Vector2(17.0, 2.0), plate.position + Vector2(11.0, 6.0), FRAME, 1.0)
	# Три окна: холодные, пока печка не горит.
	for w in windows():
		var win: Rect2 = w
		if lit:
			draw_rect(win.grow(4.0), Color(1.0, 0.8, 0.4, 0.22))
		draw_rect(win, GLASS_WARM if lit else GLASS_COLD)
		draw_rect(win, FRAME, false, 2.0)
		draw_line(Vector2(win.get_center().x, win.position.y), Vector2(win.get_center().x, win.end.y), FRAME, 1.0)
		draw_line(Vector2(win.position.x, win.get_center().y), Vector2(win.end.x, win.get_center().y), FRAME, 1.0)
		draw_rect(Rect2(win.position.x - 2.0, win.end.y, win.size.x + 4.0, 3.0), SNOW)


## Дым из трубы: клубы поднимаются, растут и тают.
func _smoke(at: Vector2, phase: float) -> void:
	for i in 4:
		var t: float = fmod(age * 0.5 + phase + float(i) * 0.25, 1.0)
		var p: Vector2 = at + Vector2(sin((t + phase) * 6.0) * 3.0 + t * 12.0, -t * 48.0)
		draw_circle(p, 3.0 + t * 6.0, Color(SMOKE.r, SMOKE.g, SMOKE.b, SMOKE.a * (1.0 - t)))


func _draw_tower() -> void:
	var r: Rect2 = tower_rect()
	var lit: bool = beacon_lit()
	var cx: float = r.get_center().x
	# Башня книзу шире, полосами: белая, красная.
	var y: float = r.position.y
	var band: int = 0
	while y < r.end.y:
		var y2: float = minf(y + BAND, r.end.y)
		var w1: float = _tower_w(r, y)
		var w2: float = _tower_w(r, y2)
		draw_colored_polygon(PackedVector2Array([Vector2(cx - w1 * 0.5, y), Vector2(cx + w1 * 0.5, y),
				Vector2(cx + w2 * 0.5, y2), Vector2(cx - w2 * 0.5, y2)]), TOWER_RED if band % 2 == 1 else TOWER_WHITE)
		y = y2
		band += 1
	# Окошко башни — «заметён до первого окна»: под ним уже снег.
	var slot := Rect2(cx - 5.0, r.position.y + BAND * 1.5, 10.0, 12.0)
	if slot.end.y < r.end.y - 4.0:
		draw_rect(slot, GLASS_WARM if lit else GLASS_COLD)
		draw_rect(slot, FRAME, false, 1.0)
	# Фонарь: стёкла с переплётом, купол, шпиль. Котик у станции стоит в нём.
	var room: Rect2 = lantern_rect()
	draw_rect(room, Color(GLASS_WARM.r, GLASS_WARM.g, GLASS_WARM.b, 0.35) if lit else Color(GLASS_COLD.r, GLASS_COLD.g, GLASS_COLD.b, 0.6))
	for k in 4:
		var x: float = room.position.x + room.size.x * float(k) / 3.0
		draw_line(Vector2(x, room.position.y), Vector2(x, room.end.y), FRAME, 2.0)
	draw_rect(room, FRAME, false, 2.0)
	draw_colored_polygon(PackedVector2Array([Vector2(room.position.x - 4.0, room.position.y), Vector2(cx, room.position.y - 16.0),
			Vector2(room.end.x + 4.0, room.position.y)]), TOWER_RED)
	draw_line(Vector2(cx, room.position.y - 16.0), Vector2(cx, room.position.y - 24.0), FRAME, 2.0)
	draw_circle(Vector2(cx, room.position.y - 25.0), 2.0, FRAME)
	# Лампа над головой котика; горит — метёт лучом.
	var lamp := Vector2(cx, room.position.y + 11.0)
	if lit:
		_beam(lamp)
		draw_circle(lamp, 11.0, Color(1.0, 0.9, 0.5, 0.35))
	draw_circle(lamp, 5.0, LAMP_ON if lit else LAMP_OFF)


func _tower_w(r: Rect2, y: float) -> float:
	var f: float = clampf((y - r.position.y) / maxf(1.0, r.size.y), 0.0, 1.0)
	return lerpf(TOWER_TOP_W, TOWER_BASE_W, f)


## Луч маяка: два конуса в разные стороны, ходят по горизонту (сплюснутый круг). Там, где
## луч уходит в склон, его закрывают клетки мира — рисунок за ними.
func _beam(from: Vector2) -> void:
	var a: float = age * 0.9
	for side in [0.0, PI]:
		var ang: float = a + float(side)
		var dir := Vector2(cos(ang), sin(ang) * 0.3).normalized()
		var n := Vector2(-dir.y, dir.x)
		var far: Vector2 = from + dir * BEAM_LEN
		draw_colored_polygon(PackedVector2Array([from + n * 3.0, far + n * 40.0, far - n * 40.0, from - n * 3.0]), BEAM)
