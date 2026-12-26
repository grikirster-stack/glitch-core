extends ScenarioBase
## Мастерская, этап М5 (docs/adr/0011-workshop.md): редактор карты.
##  * мастерская открывается редактором: котика на карте нет (невидим, висит над миром, мир
##    его не замечает), камера своя, HUD спрятан, на экране панель редактора; редактор сам
##    не включается ни в обычной игре, ни в сценариях — там мастерская прежняя;
##  * камера: клавиши, масштаб с неподвижной точкой под курсором, карта мира на панели;
##  * палитра: вкладки не пусты, у каждой кисти имя и картинка, каждая рисует; взятая кисть
##    ложится в быстрый ряд;
##  * кисть ставит блок в любой клетке мира, размером до 9 × 9, мазок не рвётся; правая
##    кнопка стирает; постройку ставит нажатие, ведение ставит их ровным рядом (рука дрогнула —
##    второй нет, чужие на пути не крутятся), клик по поворотной — поворачивает;
##  * ластик снимает слой за мазок, постройка уходит без добычи; сундук лагеря и терминал
##    стираются и возвращаются отменой, тайник руины под защитой;
##  * область заливает и очищает прямоугольник (рамка с плашкой — сценарий editor_area); сеятель сеет ресурс в породу и убирает его,
##    семечком — сажает рощу; пипетка берёт то, что стоит в клетке;
##  * рука: «настроить» открывает окно сундука и щёлкает рычаг, «повернуть» крутит зеркало;
##  * схема из тетради встаёт под курсор целиком; отмена и повтор возвращают блоки и постройки;
##  * поворот — свой шаг отмены: постройка остаётся; блок и схема, вставшие в воду, в отмене
##    возвращают её всю и на место;
##  * плашка рамки не ложится ни на палитру, ни на карту, ни на быстрый ряд, «⇆» — в экране;
##  * взрыв — тоже шаг отмены: порода, вода, деревья и сами заряды возвращаются, цепочка — за раз;
##    сундук, убранный отменой постановки, повтор возвращает с вещами;
##  * короткий щелчок (нажал и отпустил между двумя шагами физики) не теряется; окно сундука
##    закрывает «✕» мышью;
##  * сохранение помнит вид редактора, место котика в файле — не точка над миром; редактор
##    сам пишет мастерскую, когда в ней есть несохранённые правки;
##  * настоящие события: колесо, средняя кнопка, клавиши, пальцы (тап, мазок, рамка области,
##    два пальца) — прямо в MapEditor._input и через очередь движка (Input.parse_input_event);
##  * «Играть»: обычная игра на карте, котик в лагере; несохранённая проба пропадает при
##    возврате в редактор, записанная остаётся в «Загрузить»; «пройтись котиком» и обратно.

const WORKSHOP: int = 3
const LMB: int = MOUSE_BUTTON_LEFT
const RMB: int = MOUSE_BUTTON_RIGHT

var ed: MapEditor = null
var _slot0: String = ""
var _title0: String = ""
## Угол чистой площадки далеко от лагеря: там сценарий рисует.
var org: Vector2i = Vector2i.ZERO


func run() -> void:
	player.invuln = 1.0e9
	clear_input()
	_slot0 = Save.slot
	_title0 = Save.title
	ed = scene.get("map_editor")
	ok("узел редактора есть в одиночной игре и спит: в сценарии и в обычной игре он сам не включается",
			ed != null and not ed.active and not ed.wanted and not Game.editing and MapEditor.instance == ed)
	if ed == null:
		finish()
		return
	_wipe_slots()
	await _open()
	await _camera()
	_palette()
	await _brush()
	_every_brush()
	await _eraser()
	_area()
	await _sower()
	await _hand()
	await _stamp()
	_undo()
	_turn_undo()
	_wet_undo()
	await _row()
	await _blast_undo()
	await _save_load()
	await _panel()
	await _area_bar()
	await _mouse_events()
	await _touch_events()
	await _engine_events()
	await _short_clicks()
	await _cat()
	await _play()
	_cleanup()
	finish()


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _wipe_slots() -> void:
	for s in [Creative.slot(WORKSHOP), Save.title_slot(Creative.MAP_TITLE), Save.title_slot("%s 2" % Creative.MAP_TITLE),
			Save.title_slot("%s 3" % Creative.MAP_TITLE)]:
		Save.delete_world(s)


func _cleanup() -> void:
	ed.test_input = {}
	ed.close()
	Game.creative = false
	Save.slot = _slot0
	Save.title = _title0
	_wipe_slots()
	clear_input()


func _center(c: Vector2i) -> Vector2:
	return World.cell_to_world(c)


## Указатель редактора — в клетку c, кнопки мыши — как сказано.
func _aim(c: Vector2i, lmb: bool = false, rmb: bool = false) -> void:
	ed.test_input = {"mouse": _center(c), "buttons": {LMB: lmb, RMB: rmb}}


func _frames(n: int = 3) -> void:
	for _i in n:
		await get_tree().physics_frame


## Клик кнопкой btn по клетке c: нажал, отпустил.
func _click(c: Vector2i, btn: int = LMB) -> void:
	_aim(c)
	await _frames(2)
	_aim(c, btn == LMB, btn == RMB)
	await _frames(2)
	_aim(c)
	await _frames(2)


## Мазок кнопкой btn от клетки a до клетки b: нажал в a, одним движением ушёл в b, отпустил.
func _drag_cells(a: Vector2i, b: Vector2i, btn: int = LMB) -> void:
	_aim(a)
	await _frames(2)
	_aim(a, btn == LMB, btn == RMB)
	await _frames(2)
	_aim(b, btn == LMB, btn == RMB)
	await _frames(2)
	_aim(b)
	await _frames(2)


func _tiles_in(r: Rect2i, tid: int) -> int:
	var n: int = 0
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if World.get_tile(x, y) == tid:
				n += 1
	return n


# ------------------------------------------------------------------ ВХОД

func _open() -> void:
	# Как main.gd для «Мастерская 3 — новая», только редактор открываем сами.
	Game.creative = true
	Save.slot = Creative.slot(WORKSHOP)
	Save.title = Creative.title(WORKSHOP)
	stand_in_corridor(4)
	await wait(0.3)
	var stood: Vector2 = player.global_position
	var hero_cam: Camera2D = player.camera
	ok("мастерская в сценарии — прежняя, с котиком: сама редактором не становится",
			not ed.active and player.visible and not player.editing)
	ed.open()
	await wait(0.3)
	var cam: Camera2D = get_viewport().get_camera_2d()
	ok("редактор открыт: котика на карте нет — невидим и висит над миром, а не падает",
			ed.active and Game.editing and player.editing and not player.visible
			and player.global_position.y < 0.0 and is_equal_approx(player.global_position.y, Player.GHOST_Y),
			"котик в %s" % str(player.global_position))
	ok("камера своя и стоит там, где стоял котик; масштаб шире обычного", cam == ed.camera and cam != hero_cam
			and ed.cam_pos.distance_to(stood) < 1.0 and ed.zoom < ViewZoom.DEFAULT,
			"камера %s, котик стоял %s" % [str(ed.cam_pos), str(stood)])
	ok("HUD котика спрятан, панель редактора на экране, джойстика телефона нет",
			not UI.hud.visible and UI.editor.visible and UI.editor.editor == ed)
	ok("мир котика не замечает: целью он не бывает, клавиш не слышит", not player.net_targetable()
			and not player._key(KEY_E) and UI.eye().distance_to(ed.cam_pos) < 2.0)
	# Далеко от лагеря, над землёй и в стороне от Мурграда: там рисуем (на сиде 777 деревня
	# с фонтаном стояла в 70 клетках от лагеря — и семечко у фонтана не сажалось).
	var x0: int = _free_x0()
	org = Vector2i(x0, maxi(8, World.surface[x0] - 26))
	clear_box(org - Vector2i(2, 2), 44, 24)
	for m in World.machines.keys():
		if Rect2i(org - Vector2i(2, 2), Vector2i(44, 24)).has_point(m):
			remove_machine(m)
	# И растений под площадкой нет: ближе трёх клеток к дереву другое не сажают.
	for p in World.plants:
		if is_instance_valid(p) and absi(World.world_to_cell((p as Plant).global_position).x - org.x - 20) < 30:
			(p as Plant).alive = false


## Начало площадки для рисования: в 70 клетках от лагеря, а там Мурград — дальше, по другую
## сторону лагеря и ещё дальше. Площадка — 44 клетки вправо от начала.
func _free_x0() -> int:
	for off in [70, -116, 130, -176, 190]:
		var x0: int = clampi(World.beacon_cell.x + int(off), 24, World.W - 60)
		var vc: Vector2i = World.village_cell
		var span: int = World.VILLAGE_HALF + 3
		if vc.x < 0 or x0 + 42 < vc.x - span or x0 - 2 > vc.x + span:
			return x0
	return clampi(World.beacon_cell.x + 70, 24, World.W - 60)


# ------------------------------------------------------------------ КАМЕРА

func _camera() -> void:
	var p0: Vector2 = ed.cam_pos
	ed.test_input = {"keys": {KEY_D: true}}
	await wait(0.5)
	var p1: Vector2 = ed.cam_pos
	ed.test_input = {"keys": {KEY_D: true, KEY_SHIFT: true}}
	await wait(0.5)
	var p2: Vector2 = ed.cam_pos
	ed.test_input = {"keys": {KEY_W: true}}
	await wait(0.3)
	var p3: Vector2 = ed.cam_pos
	ed.test_input = {"keys": {}}
	await wait(0.1)
	ok("камера ходит с клавиш: вправо, с Shift быстрее, вверх; отпустил — стоит",
			p1.x - p0.x > 100.0 and (p2.x - p1.x) > (p1.x - p0.x) * 1.8 and p3.y < p2.y - 40.0
			and ed.cam_pos == p3 and absf(p1.y - p0.y) < 0.5,
			"%.0f → %.0f → %.0f, вверх %.0f" % [p0.x, p1.x, p2.x, p2.y - p3.y])
	# Масштаб: точка мира под курсором остаётся под курсором.
	var at: Vector2 = Vector2(900.0, 200.0)
	var under: Vector2 = ed.screen_to_world(at)
	var z0: float = ed.zoom
	ed.zoom_by(3.0, at)
	await wait(0.6)
	var near: Vector2 = ed.screen_to_world(at)
	var z1: float = ed.zoom
	ed.zoom_by(-40.0, at)
	await wait(0.8)
	var far_zoom: float = ed.zoom
	ed.zoom_by(40.0, at)
	await wait(0.8)
	ok("масштаб: точка под курсором стоит на месте; пределы — от %.2f до %.1f" % [MapEditor.ZOOM_MIN, MapEditor.ZOOM_MAX],
			z1 > z0 * 1.5 and near.distance_to(under) < 1.5 and is_equal_approx(far_zoom, MapEditor.ZOOM_MIN)
			and is_equal_approx(ed.zoom, MapEditor.ZOOM_MAX), "%.2f → %.2f, сдвиг %.2f px" % [z0, z1, near.distance_to(under)])
	ed.zoom_target = MapEditor.ZOOM_START
	ed.zoom = MapEditor.ZOOM_START
	# Камера не уходит за край мира; карта мира на панели переводит её одним нажатием.
	# Крутнул колесо и тут же кликнул по карте мира: камера остаётся там, куда кликнули.
	ed.zoom_by(3.0, Vector2(40.0, 40.0))
	var far_spot: Vector2 = _center(org + Vector2i(60, 6))
	ed.jump_to(far_spot)
	await _frames(60)
	ok("колесо и сразу клик по карте мира: масштаб доводится, камера не уезжает обратно",
			ed.zoom > MapEditor.ZOOM_START * 1.2 and ed.cam_pos.distance_to(far_spot) < 1.0,
			"сдвиг %.1f px" % ed.cam_pos.distance_to(far_spot))
	ed.zoom_target = MapEditor.ZOOM_START
	ed.zoom = MapEditor.ZOOM_START
	ed.jump_to(Vector2(-500.0, -500.0))
	var edge: Vector2 = ed.cam_pos
	var map_r: Rect2 = UI.editor.screen_rects().get("map", Rect2())
	var hit: Vector2 = map_r.position + map_r.size * Vector2(0.75, 0.5)
	var over_map: bool = UI.editor.covers(hit)
	UI.editor.press_at(hit)
	UI.editor.release()
	var want: Vector2 = Vector2(0.75 * float(World.W * World.TILE), 0.5 * float(World.H * World.TILE))
	ok("камера не уходит за край мира; нажатие по карте мира переводит её в это место",
			edge == Vector2.ZERO and map_r.has_area() and over_map and ed.cam_pos.distance_to(want) < 48.0,
			"край %s, после карты %s, ждали %s" % [str(edge), str(ed.cam_pos), str(want)])
	ed.jump_to(_center(org + Vector2i(20, 10)))
	await wait(0.1)


# ------------------------------------------------------------------ ПАЛИТРА

func _palette() -> void:
	var tabs: Array = EditorPalette.tabs()
	var empty: PackedStringArray = PackedStringArray()
	var bad: PackedStringArray = PackedStringArray()
	var seen: Dictionary = {}
	var twice: PackedStringArray = PackedStringArray()
	for t in tabs:
		var list: Array = EditorPalette.brushes(String(t["id"]))
		# «Наброски» (#1659) есть и пустыми: альбом пуст, пока ничего не скопировано.
		var may_be_empty: bool = String(t["id"]) == EditorPalette.TAB_SKETCHES
		if (list.is_empty() and not may_be_empty) or String(t["name"]) == "" or EditorPalette.icon_of(t["icon"]) == null:
			empty.append(String(t["id"]))
		for b in list:
			var key: String = "%s:%d" % [String(b["kind"]), int(b["id"])]
			if seen.has(key):
				twice.append(key)
			seen[key] = true
			var name: String = EditorPalette.name_of(b)
			if not EditorPalette.valid(b) or name == "" or name == "?" or name == "—" or EditorPalette.icon_of(b) == null:
				bad.append(key)
	ok("палитра: вкладок %d, ни одна не пуста (кроме альбома «Наброски»), у каждой имя и значок" % tabs.size(), tabs.size() >= 9 and empty.is_empty(),
			", ".join(empty))
	ok("в палитре %d кистей: у каждой имя и картинка, ни одна не повторяется" % seen.size(),
			seen.size() >= 80 and bad.is_empty() and twice.is_empty(), "плохие: %s; дважды: %s" % [", ".join(bad), ", ".join(twice)])
	# Всё, что в игре ставится, в палитре есть: блоки — блоками, остальное — вещами.
	var missing: PackedStringArray = PackedStringArray()
	for row in Creative.catalog():
		var id: int = int(row["out"])
		var place: String = DB.item_place(id)
		if place.begins_with("tile:"):
			if not seen.has("tile:%d" % int(place.substr(5))):
				missing.append(DB.item_name(id))
		elif EditorPalette.placeable(id) and not seen.has("item:%d" % id):
			missing.append(DB.item_name(id))
	for t in [IDs.T.COAL_ORE, IDs.T.COPPER_ORE, IDs.T.IRON_ORE, IDs.T.CRYSTAL_ORE, IDs.T.SULFUR_ORE, IDs.T.SCRAP_ORE,
			IDs.T.WATER, IDs.T.LAVA, IDs.T.BEDROCK, IDs.T.GRASS]:
		if not seen.has("tile:%d" % int(t)):
			missing.append(DB.tile_name(int(t)))
	ok("всё, что в игре ставят, и то, чего в лапу не взять (руда, вода, лава, коренная порода), в палитре есть",
			missing.is_empty(), ", ".join(missing))
	# Взятая кисть ложится в выбранную ячейку быстрого ряда; та, что уже в ряду, — выбирается.
	var q0: Array = ed.quick.duplicate(true)
	ed.select_quick(4)
	ed.pick(EditorPalette.tile(IDs.T.SULFUR_ORE))
	var placed: bool = EditorPalette.same(ed.brush(), EditorPalette.tile(IDs.T.SULFUR_ORE)) and ed.quick_sel == 4
	ed.pick(EditorPalette.tile(IDs.T.STONE))
	ok("быстрый ряд из %d ячеек: новая кисть ложится в выбранную, знакомая — выбирается на своём месте" % MapEditor.QUICK,
			q0.size() == MapEditor.QUICK and placed and ed.quick_sel == 0
			and EditorPalette.same(ed.quick[4], EditorPalette.tile(IDs.T.SULFUR_ORE))
			and EditorPalette.tab_of(EditorPalette.item(IDs.I.LEVER)) == "cat%d" % CraftCats.LOGIC,
			"ячейка %d, кисть %s" % [ed.quick_sel, EditorPalette.name_of(ed.brush())])


# ------------------------------------------------------------------ КИСТЬ

func _brush() -> void:
	ed.set_tool(MapEditor.Tool.BRUSH)
	ed.sizes[MapEditor.Tool.BRUSH] = 1
	ed.pick(EditorPalette.tile(IDs.T.STONE))
	var far: float = _center(org).distance_to(player._edit_home)
	var a: Vector2i = org + Vector2i(2, 4)
	await _click(a)
	ok("кисть ставит блок в любой клетке мира: до неё %d клеток от места котика, лапа героя — %.1f" % [
			int(far / World.TILE), Player.REACH / World.TILE], World.get_tile_v(a) == IDs.T.STONE and far > Player.REACH * 6.0
			and ed.strokes == 1, "блок %d, мазков %d" % [World.get_tile_v(a), ed.strokes])
	# Мазок не рвётся: курсор ушёл за кадр на двенадцать клеток — линия сплошная.
	var b0: Vector2i = org + Vector2i(4, 4)
	var b1: Vector2i = org + Vector2i(16, 8)
	await _drag_cells(b0, b1)
	var gaps: int = 0
	for c in MapEditor.line(b0, b1):
		if World.get_tile_v(c) != IDs.T.STONE:
			gaps += 1
	ok("мазок не рвётся: одно движение на двенадцать клеток — сплошная линия", gaps == 0 and ed.strokes == 2,
			"пропусков %d" % gaps)
	# Размер кисти: 3 × 3 и 9 × 9.
	ed.pick(EditorPalette.tile(IDs.T.COAL_ORE))
	ed.sizes[MapEditor.Tool.BRUSH] = 3
	await _click(org + Vector2i(22, 3))
	var n3: int = _tiles_in(Rect2i(org + Vector2i(20, 1), Vector2i(5, 5)), IDs.T.COAL_ORE)
	ed.step_size(10)
	var big: int = ed.size()
	await _click(org + Vector2i(32, 8))
	var n9: int = _tiles_in(Rect2i(org + Vector2i(26, 2), Vector2i(13, 13)), IDs.T.COAL_ORE)
	ed.step_size(-10)
	ok("размер кисти: 3 × 3 кладёт 9 клеток, самый большой — %d × %d, самый малый — клетка" % [big, big],
			n3 == 9 and big == 9 and n9 == 81 and ed.size() == 1, "3×3: %d, 9×9: %d" % [n3, n9])
	# Правая кнопка стирает; вода и лава — тоже кисти.
	await _click(a, RMB)
	ed.pick(EditorPalette.tile(IDs.T.WATER))
	var w: Vector2i = org + Vector2i(2, 12)
	World.set_tile(w.x, w.y + 1, IDs.T.BEDROCK)
	World.set_tile(w.x - 1, w.y, IDs.T.BEDROCK)
	World.set_tile(w.x + 1, w.y, IDs.T.BEDROCK)
	await _click(w)
	ok("правая кнопка кисти стирает; вода — тоже кисть: клетка полна", World.get_tile_v(a) == IDs.T.AIR
			and World.get_tile_v(w) == IDs.T.WATER and World.fluid_level(w) == World.FLUID_MAX,
			"блок %d, воды %d" % [World.get_tile_v(a), World.fluid_level(w)])


# ------------------------------------------------------------------ КАЖДАЯ КИСТЬ

## Чистая клетка для пробы кисти: под ней плита, над ней пусто.
func _spot() -> Vector2i:
	var c: Vector2i = org + Vector2i(8, 16)
	clear_box(c - Vector2i(2, 5), 5, 6)
	for x in range(c.x - 2, c.x + 3):
		World.set_tile(x, c.y + 1, IDs.T.STEEL)
	return c


func _items_on_ground() -> int:
	return Save._item_nodes().size()


func _every_brush() -> void:
	ed.set_tool(MapEditor.Tool.BRUSH)
	ed.sizes[MapEditor.Tool.BRUSH] = 1
	var c: Vector2i = _spot()
	var bad: PackedStringArray = PackedStringArray()
	var tiles: int = 0
	var machines: int = 0
	var drops0: int = _items_on_ground()
	for b in EditorPalette.all():
		var name: String = EditorPalette.name_of(b)
		ed.pick(b)
		ed._finish_stroke()
		if EditorPalette.is_tile(b):
			var tid: int = int(b["id"])
			World.set_tile(c.x, c.y, IDs.T.AIR)
			var n: int = ed.paint_at(c)
			# Решётку ставят только на вентиляцию: в чистом поле кисть её не кладёт — и говорит почему.
			var want: bool = World.tile_place_ok(c, tid)
			if (World.get_tile_v(c) == tid) != want or (n == 1) != want:
				bad.append(name)
			tiles += 1
			World.set_tile(c.x, c.y, IDs.T.AIR)
		elif EditorPalette.is_machine(b):
			var kind: String = DB.item_place(int(b["id"])).substr(8)
			# Росток света сажают на траву или землю — и в редакторе: на плиту кисть его не ставит.
			if kind == "LightBud":
				ed.paint_at(c)
				if World.machines.has(c):
					bad.append(name + " (встал на плиту)")
				ed._finish_stroke()
				World.set_tile(c.x, c.y + 1, IDs.T.GRASS)
			ed.paint_at(c)
			var m = World.machines.get(c)
			if m == null or String(m.kind) != kind:
				bad.append(name)
			machines += 1
			ed._finish_stroke()
			ed.erase_cell(c)
			ed._finish_stroke()
			if World.machines.has(c):
				bad.append(name + " (не стёрлась)")
				remove_machine(c)
			if kind == "LightBud":
				World.set_tile(c.x, c.y + 1, IDs.T.STEEL)
	ok("каждая кисть рисует: блоков %d, построек %d — и постройка стирается без добычи" % [tiles, machines],
			bad.is_empty() and tiles >= 35 and machines >= 45 and _items_on_ground() == drops0,
			"%s; на земле вещей %d → %d" % [", ".join(bad), drops0, _items_on_ground()])
	# Обшивка — фон: кисть 3 × 3 кладёт девять клеток, блок в клетке ей не мешает.
	ed.pick(EditorPalette.item(IDs.I.SHEATH))
	ed.sizes[MapEditor.Tool.BRUSH] = 3
	World.set_tile(c.x, c.y, IDs.T.GLASS)
	var sh: int = ed.paint_at(c + Vector2i(0, -1))
	ed._finish_stroke()
	ed.sizes[MapEditor.Tool.BRUSH] = 1
	ok("обшивка кладётся кистью любого размера и ложится за блок", sh == 9 and World.sheath_at(c) == World.SHEATH_BACK
			and World.get_tile_v(c) == IDs.T.GLASS, "клеток %d" % sh)
	# Семечко: дерево встаёт сразу взрослым и остаётся в списке растений мира.
	var soil: Vector2i = org + Vector2i(30, 20)
	clear_box(soil - Vector2i(6, 8), 13, 8)
	for x in range(soil.x - 6, soil.x + 7):
		World.set_tile(x, soil.y, IDs.T.GRASS)
	var plants0: int = World.plants.size()
	ed.pick(EditorPalette.item(IDs.I.SEED_APPLE))
	var planted: int = ed.paint_at(soil + Vector2i(0, -1))
	var again: int = ed.paint_at(soil + Vector2i(1, -1))
	ed._finish_stroke()
	var tree: Plant = World.plants[World.plants.size() - 1] if World.plants.size() > plants0 else null
	ok("семечко кистью — сразу взрослое дерево с плодами; вплотную второе не сажается", planted == 1 and again == 0
			and tree != null and tree.kind == "apple" and tree.grown() and Game.flora_at(tree.index) > 0
			and World.plants.size() == plants0 + 1, "посажено %d и %d; «%s»" % [planted, again, ed.last_deny])
	# Семечко «с твоей ДНК» (#955): дерево берёт ДНК строителя — нашивку и окрас — и подпись;
	# обычное семечко сажает дерево без ДНК и без подписи: карта — заготовка мира.
	var tab: Array = EditorPalette.brushes(EditorPalette.TAB_PLANTS)
	var twins: int = 0
	var trees: int = 0
	var wrong: PackedStringArray = PackedStringArray()
	for x in tab:
		var kind: String = World.seed_kind(int(x["id"]))
		if EditorPalette.is_item(x) and Plant.takes_dna(kind):
			trees += 1
		if EditorPalette.is_dna_seed(x):
			twins += 1
			if not Plant.takes_dna(kind):
				wrong.append(kind)
	var dna_brush: Dictionary = EditorPalette.seed_dna(IDs.I.SEED_APPLE)
	ok("в палитре за семечком дерева — оно же «с твоей ДНК», у колосков и гнезда такого нет; кисть живёт в быстром ряду",
			twins == trees and twins > 0 and wrong.is_empty() and EditorPalette.valid(dna_brush)
			and EditorPalette.same(EditorPalette.from_pair(EditorPalette.to_pair(dna_brush)), dna_brush)
			and EditorPalette.name_of(dna_brush) == Tr.s(DB.item_name(IDs.I.SEED_APPLE)) + " — с твоей ДНК",
			"%d из %d, %s, «%s»" % [twins, trees, str(wrong), EditorPalette.name_of(dna_brush)])
	var worn: PackedByteArray = player.chest.duplicate()
	player.set_chest(Atelier.guide_cells(0))
	var mine: int = Dna.with_coat(int(player.dna), Avatar.resolve(int(player.look), Profile.Look.COLOR))
	ed.pick(dna_brush)
	var with_dna: int = ed.paint_at(soil + Vector2i(4, -1))
	ed._finish_stroke()
	var own: Plant = World.plants[World.plants.size() - 1] if World.plants.size() > plants0 + 1 else null
	ok("кисть «с твоей ДНК»: взрослое дерево с ДНК строителя — нашивка и окрас — и табличкой с его ником; у обычного ни того, ни другого",
			with_dna == 1 and own != null and own.grown() and mine != Dna.NONE and own.dna == mine and Dna.coat(own.dna) >= 0
			and own.by == String(player.nick) and tree != null and tree.dna == Dna.NONE and tree.by == "",
			"посажено %d, ДНК %d (строителя %d), «%s»" % [with_dna, own.dna if own != null else -1, mine, own.by if own != null else ""])
	var spec: Array = World.plant_specs()[own.index] if own != null else []
	ok("ДНК и подпись дерева из редактора — в записи растения: карта их помнит", spec.size() == 7 and int(spec[5]) == mine
			and String(spec[6]) == String(player.nick), str(spec))
	player.set_chest(worn)


# ------------------------------------------------------------------ ЛАСТИК

func _eraser() -> void:
	var c: Vector2i = _spot()
	ed.sizes[MapEditor.Tool.ERASER] = 1
	# Клетка с блоком и обшивкой: мазок снимает блок, следующий — обшивку.
	World.set_tile(c.x, c.y, IDs.T.GLASS)
	World.set_sheath(c, World.SHEATH_BACK)
	ed.set_tool(MapEditor.Tool.ERASER)
	await _click(c)
	var after_one: Array = [World.get_tile_v(c), World.sheath_at(c)]
	await _click(c)
	ok("ластик снимает слой за мазок: сначала блок, потом обшивку за ним",
			after_one == [IDs.T.AIR, World.SHEATH_BACK] and World.sheath_at(c) == World.SHEATH_NONE,
			"после первого мазка %s" % str(after_one))
	# Сундук с вещами: уходит целиком, на землю ничего не сыплется.
	var chest: Chest = put_machine("Chest", c, 0) as Chest
	chest.receive_item(IDs.I.COAL, 30)
	var drops0: int = _items_on_ground()
	await _click(c)
	ok("ластик снимает сундук вместе с тем, что в нём лежало: на землю ничего не сыплется",
			not World.machines.has(c) and _items_on_ground() == drops0, "на земле вещей %d → %d" % [drops0, _items_on_ground()])
	# Сундук лагеря и терминал редактор стирает (карта бывает и без лагеря, сценарий
	# editor_start), а отмена возвращает их как были. Тайник руины держит сам мир.
	var camp: Vector2i = World.camp_chest_cell
	var cache: Vector2i = MapEditor.NO_CELL
	for cell in World.machines:
		if bool(World.machines[cell].permanent) and not ed.camp_machine(World.machines[cell]):
			cache = cell
			break
	var said: String = ""
	if cache != MapEditor.NO_CELL:
		ed._finish_stroke()
		ed.erase_cell(cache)
		said = ed.last_deny
		ed._finish_stroke()
	ok("тайник руины редактор не стирает — и говорит почему", cache == MapEditor.NO_CELL
			or (World.machines.has(cache) and said.contains("часть мира")), "«%s»" % said)
	var term: Vector2i = World.terminals[0] if not World.terminals.is_empty() else MapEditor.NO_CELL
	var terms0: int = World.terminals.size()
	ed._finish_stroke()
	ed.erase_cell(camp)
	ed.erase_cell(term)
	ed._finish_stroke()
	var gone: bool = not World.machines.has(camp) and World.camp_chest_cell.x < 0 \
			and World.get_tile_v(term) == IDs.T.AIR and World.terminals.size() == terms0 - 1
	ed.undo()
	var chest_back: Chest = World.machines.get(camp) as Chest
	ok("сундук лагеря и терминал ластик стирает; отмена возвращает сундук неразборным и терминал — в список мира",
			camp.x >= 0 and term != MapEditor.NO_CELL and gone and chest_back != null and chest_back.permanent
			and World.camp_chest_cell == camp and World.get_tile_v(term) == IDs.T.TERMINAL
			and World.terminals.size() == terms0 and World.terminals.has(term) and _items_on_ground() == drops0,
			"стёрто %s; терминалов %d → %d" % [gone, terms0, World.terminals.size()])
	# Растение стирается у ствола.
	var plants: Array = World.plants
	var tree: Plant = plants[plants.size() - 1]
	var trunk: Vector2i = World.world_to_cell(tree.global_position) + Vector2i(0, -1)
	ed.set_tool(MapEditor.Tool.ERASER)
	await _click(trunk)
	ok("ластик у ствола убирает дерево, посаженное кистью", not tree.alive)


# ------------------------------------------------------------------ ОБЛАСТЬ

func _area() -> void:
	var a: Vector2i = org + Vector2i(18, 12)
	var b: Vector2i = a + Vector2i(5, 3)
	clear_cells(a - Vector2i(1, 1), b + Vector2i(1, 1))
	ed.set_tool(MapEditor.Tool.AREA)
	ed.pick(EditorPalette.tile(IDs.T.GLASS))
	var filled: int = ed.area(b, a)   # от правого нижнего угла к левому верхнему — тоже область
	var r: Rect2i = Rect2i(a, Vector2i(6, 4))
	var in_rect: int = _tiles_in(r, IDs.T.GLASS)
	var around: int = _tiles_in(r.grow(1), IDs.T.GLASS)
	put_machine("Lever", a + Vector2i(2, -1), 0)
	World.set_sheath(a, World.SHEATH_BACK)
	var cleared: int = ed.area(a + Vector2i(0, -1), b, true)
	ok("область заливает прямоугольник 6 × 4 выбранным блоком и не выходит за рамку", filled == 24 and in_rect == 24
			and around == 24, "залито %d, в рамке %d, с каймой %d" % [filled, in_rect, around])
	ok("очистка области снимает все слои разом: блоки, постройку, обшивку", cleared == 26 and _tiles_in(r, IDs.T.GLASS) == 0
			and not World.machines.has(a + Vector2i(2, -1)) and World.sheath_at(a) == World.SHEATH_NONE, "снято %d" % cleared)
	var huge: Rect2i = ed.area_rect(Vector2i(0, 0), Vector2i(World.W - 1, World.H - 1))
	var back: Rect2i = ed.area_rect(Vector2i(World.W - 1, World.H - 1), Vector2i(0, 0))
	# Постройкой область заливается тоже (#1659): сундук — в каждую свободную клетку рамки.
	ed.pick(EditorPalette.item(IDs.I.CHEST))
	var chests: int = ed.area(a, b)
	var placed: int = 0
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if World.machines.get(Vector2i(x, y)) is Chest:
				placed += 1
	ed.area(a, b, true)
	ok("рамка не больше %d клеток и растёт от точки, где её начали; постройкой область заливается — в каждую клетку" % MapEditor.AREA_MAX,
			huge.size.x * huge.size.y <= MapEditor.AREA_MAX and huge.position == Vector2i.ZERO
			and back.end == Vector2i(World.W, World.H) and chests == 24 and placed == 24 and not World.machines.has(a),
			"%s и %s, сундуков %d" % [str(huge), str(back), placed])


# ------------------------------------------------------------------ СЕЯТЕЛЬ

## Квадрат камня 13 × 13 с дырой посередине нижнего ряда; возвращает его середину.
func _rock(at: Vector2i) -> Vector2i:
	for y in range(at.y, at.y + 13):
		for x in range(at.x, at.x + 13):
			World.set_tile(x, y, IDs.T.STONE)
	return at + Vector2i(6, 6)


func _sower() -> void:
	ed.set_tool(MapEditor.Tool.SEED)
	ed.sizes[MapEditor.Tool.SEED] = 7
	ed.pick(EditorPalette.tile(IDs.T.COAL_ORE))
	var mid: Vector2i = _rock(org + Vector2i(0, 4))
	var hole: Vector2i = mid + Vector2i(1, 1)
	World.set_tile(hole.x, hole.y, IDs.T.AIR)
	World.set_tile(mid.x - 1, mid.y, IDs.T.GLASS)
	var box: Rect2i = Rect2i(org + Vector2i(0, 4), Vector2i(13, 13))
	ed.density = 0
	for k in 5:
		ed.sow(mid)
	var thin: int = _tiles_in(box, IDs.T.COAL_ORE)
	ed.sow(mid, true)
	var none: int = _tiles_in(box, IDs.T.COAL_ORE)
	ed.density = 2
	for k in 5:
		ed.sow(mid)
	ed._finish_stroke()
	var thick: int = _tiles_in(box, IDs.T.COAL_ORE)
	var outside: int = 0
	for y in range(box.position.y, box.end.y):
		for x in range(box.position.x, box.end.x):
			if World.get_tile(x, y) == IDs.T.COAL_ORE and Vector2(Vector2i(x, y) - mid).length() > 3.5:
				outside += 1
	ok("сеятель сеет ресурс в породу: «редко» — %d клеток, «густо» — %d из 37 под кистью, за кругом — ни одной" % [thin, thick],
			thin >= 1 and thick > thin * 2 and thick >= 15 and thick <= 37 and outside == 0, "за кругом %d" % outside)
	ok("сеятель меняет только породу: пустая клетка и стекло остались как были; правая кнопка возвращает камень",
			World.get_tile_v(hole) == IDs.T.AIR and World.get_tile_v(mid + Vector2i(-1, 0)) == IDs.T.GLASS and none == 0,
			"после «убрать» руды %d" % none)
	# Зажатая кнопка сеет проход за проходом, но не чаще SEED_GAP.
	var mid2: Vector2i = _rock(org + Vector2i(15, 4))
	var seeded0: int = ed.seeded
	_aim(mid2)
	await _frames(2)
	_aim(mid2, true)
	await wait(0.6)
	_aim(mid2)
	await _frames(3)
	var held: int = _tiles_in(Rect2i(org + Vector2i(15, 4), Vector2i(13, 13)), IDs.T.COAL_ORE)
	ok("зажатая кнопка сеет проход за проходом: за 0,6 с — %d клеток руды, один мазок в отмене" % held,
			held > thick / 2 and held <= 37 and ed.seeded - seeded0 == held, "посеяно %d" % (ed.seeded - seeded0))
	# Постройки и воду сеятель не сеет; семечком — сажает рощу на траве.
	ed.pick(EditorPalette.tile(IDs.T.WATER))
	var wet: int = ed.sow(mid)
	var why: String = ed.last_deny
	var soil: Vector2i = org + Vector2i(30, 20)
	ed.sizes[MapEditor.Tool.SEED] = 9
	ed.pick(EditorPalette.item(IDs.I.SEED_SAKURA))
	var plants0: int = World.plants.size()
	for k in 12:
		ed.sow(soil + Vector2i(-2, -1))
		ed.sow(soil + Vector2i(2, -1))
	ed._finish_stroke()
	var grove: int = World.plants.size() - plants0
	ok("воду сеятель не сеет и говорит почему; семечком — сажает рощу: деревьев %d, не ближе трёх клеток" % grove,
			wet == 0 and why.contains("Сеют") and grove >= 2 and grove <= 5, "«%s»" % why)
	ed.density = 1


# ------------------------------------------------------------------ РУКА, ПИПЕТКА

func _hand() -> void:
	var c: Vector2i = _spot()
	var lever: Lever = put_machine("Lever", c, 0) as Lever
	var mirror: MachineBase = put_machine("Mirror", c + Vector2i(2, 0), 0)
	var chest: Chest = put_machine("Chest", c + Vector2i(-2, 0), 0) as Chest
	ed.set_tool(MapEditor.Tool.HAND)
	await _click(c)
	var on1: bool = lever.on
	await _click(c)
	ok("рука: клик по рычагу — щёлкнул, ещё клик — обратно; котик при этом на карту не вернулся",
			on1 and not lever.on and player.global_position.y < 0.0 and not player.visible)
	var d0: int = mirror.dir
	await _click(c + Vector2i(2, 0), RMB)
	var d1: int = mirror.dir
	ed.set_tool(MapEditor.Tool.BRUSH)
	ed.pick(EditorPalette.tile(IDs.T.STONE))
	await _click(c + Vector2i(2, 0))
	ok("зеркало поворачивает правая кнопка руки — и клик кистью: блок поверх постройки не встаёт",
			d1 != d0 and mirror.dir != d1 and World.machines.get(c + Vector2i(2, 0)) == mirror
			and World.get_tile_v(c + Vector2i(2, 0)) == IDs.T.AIR, "положения %d → %d → %d" % [d0, d1, mirror.dir])
	# Сундук: окно открыто, котик стоит у сундука; закрыли — снова над миром.
	ed.set_tool(MapEditor.Tool.HAND)
	await _click(c + Vector2i(-2, 0))
	var opened: bool = UI.panel.visible and UI.panel.chest == chest
	var near: bool = player.global_position.distance_to(chest.global_position) < 2.0
	# Пока окно открыто, клик по миру ничего не рисует.
	ed.set_tool(MapEditor.Tool.BRUSH)
	var strokes0: int = ed.strokes
	await _click(c + Vector2i(0, -3))
	var blocked: bool = World.get_tile_v(c + Vector2i(0, -3)) == IDs.T.AIR and ed.strokes == strokes0
	UI.panel.close()
	await _frames(4)
	ok("рука открывает сундук: окно на экране, под ним мир не рисуется; закрыли — котик снова над миром",
			opened and near and blocked and not UI.panel.visible and player.global_position.y < 0.0,
			"окно %s, котик у сундука %s, мир под окном цел %s" % [str(opened), str(near), str(blocked)])
	# Окно закрыли кликом по его кнопке: кнопка мыши ещё нажата, а под курсором уже мир.
	ed.set_tool(MapEditor.Tool.HAND)
	await _click(c + Vector2i(-2, 0))
	ed.set_tool(MapEditor.Tool.BRUSH)
	var spot: Vector2i = c + Vector2i(0, -3)
	var reopened: bool = UI.panel.visible
	_aim(spot, true)
	await _frames(2)
	UI.panel.close()
	await _frames(5)
	var clean: bool = World.get_tile_v(spot) == IDs.T.AIR and ed.strokes == strokes0
	_aim(spot)
	await _frames(2)
	await _click(spot)
	ok("окно закрыли кликом: пока кнопку мыши не отпустили, мир под курсором не рисуется; следующий клик — рисует",
			reopened and clean and World.get_tile_v(spot) == IDs.T.STONE and ed.strokes == strokes0 + 1,
			"окно %s, мир цел %s, мазков %d" % [str(reopened), str(clean), ed.strokes - strokes0])
	World.set_tile(spot.x, spot.y, IDs.T.AIR)
	# Рука у зеркала — раздвоитель. У постройки без настроек (призма) рука так и говорит; клавиша E
	# под курсором — то же, что рука.
	var split: bool = ed.use(c + Vector2i(2, 0)) and (mirror as Mirror).half
	put_machine("Prism", c + Vector2i(4, 0), 0)
	var used: bool = ed.use(c + Vector2i(4, 0))
	var why: String = ed.last_deny
	_aim(c)
	await _frames(3)
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = KEY_E
	ev.pressed = true
	var took: bool = ed.key(ev)
	ok("рука раздваивает зеркало; у призмы настроек нет — рука так и говорит; клавиша E под курсором — «настроить»: рычаг щёлкнул",
			split and not used and why.contains("настроек нет") and took and lever.on, "«%s»" % why)
	# Пипетка берёт то, что стоит в клетке: постройку, блок, обшивку.
	World.set_tile(c.x + 1, c.y, IDs.T.CRYSTAL_ORE)
	var p1: bool = ed.pipette(c) and EditorPalette.same(ed.brush(), EditorPalette.item(IDs.I.LEVER))
	var p2: bool = ed.pipette(c + Vector2i(1, 0)) and EditorPalette.same(ed.brush(), EditorPalette.tile(IDs.T.CRYSTAL_ORE))
	var p3: bool = not ed.pipette(c + Vector2i(1, -4))
	ok("пипетка берёт кистью постройку и блок под курсором; из пустой клетки брать нечего", p1 and p2 and p3,
			"%s %s %s" % [str(p1), str(p2), str(p3)])
	for dx in [-2, 0, 2]:
		remove_machine(c + Vector2i(dx, 0))
	World.set_tile(c.x + 1, c.y, IDs.T.AIR)


# ------------------------------------------------------------------ СХЕМА

func _stamp() -> void:
	var book: SchemeBook = UI.schemes
	var c: Vector2i = _spot()
	clear_box(c - Vector2i(2, 6), 14, 7)
	for x in range(c.x - 2, c.x + 12):
		World.set_tile(x, c.y + 1, IDs.T.STEEL)
	_aim(c)
	await _frames(3)
	book.open(0)   # «Автодверь»
	await _frames(2)
	var caption: String = ""
	for b in book._buttons():
		if String(b["id"]) == "build":
			caption = String(b["text"])
	# Кнопку тетради жмут мышью: тетрадь закрылась, а кнопка мыши ещё нажата — это нажатие
	# тетради, схему оно не ставит.
	_aim(c, true)
	book.press("build")
	await _frames(4)
	var armed: bool = not ed.stamp.is_empty() and not book.visible and GhostPlan.active == null
	var cells: Array = MapEditor.stamp_cells(ed.stamp, c)
	var m0: int = World.machines.size()
	var early: bool = World.machines.has(c)
	_aim(c)
	await _frames(2)
	await _click(c)
	var built: int = 0
	for e in cells:
		var at: Vector2i = e[0]
		if World.machines.has(at) or World.get_tile_v(at) == IDs.T.LIGHT_DOOR or World.get_tile_v(at) == IDs.T.LIGHT_DOOR_OPEN:
			built += 1
	var ember = World.machines.get(c)
	ok("тетрадь схем в редакторе: «%s» — схема идёт к курсору (то же нажатие её не ставит), клик ставит её целиком в эту клетку" % caption,
			armed and not early and caption == "Поставить схему" and cells.size() == 4 and built == 4 and ember is Ember
			and World.machines.size() == m0 + 2, "встало %d из %d, построек %d → %d" % [built, cells.size(), m0, World.machines.size()])
	# Схема остаётся у курсора — ставь вторую; там, где занято, блок не встаёт, и редактор говорит.
	var c2: Vector2i = c + Vector2i(0, -3)
	World.set_tile(c2.x + 2, c2.y, IDs.T.STONE)
	await _click(c2)
	var half: bool = World.machines.get(c2) is Ember and not World.machines.has(c2 + Vector2i(2, 0)) and note_has("там занято")
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.pressed = true
	var esc: bool = ed.key(ev)
	ok("схема остаётся у курсора: вторая встала, занятая клетка пропущена; Esc убирает схему, а не открывает паузу",
			half and esc and ed.stamp.is_empty() and not UI.pause.visible)
	# «Запомнить мою схему» в редакторе берёт блоки у курсора, а не у котика над миром.
	_aim(c)
	await _frames(3)
	var mine0: int = Profile.read_schemes().size()
	book.open(0)
	book.capture()
	book.close()
	var mine: Array = Profile.read_schemes()
	ok("«Запомнить мою схему» берёт блоки вокруг курсора", mine.size() == mine0 + 1
			and (mine[mine.size() - 1]["cells"] as Array).size() >= 4, book.last_note)
	if mine.size() > mine0:
		mine.remove_at(mine.size() - 1)
		Profile.write_schemes(mine)


# ------------------------------------------------------------------ ОТМЕНА

func _undo() -> void:
	var c: Vector2i = _spot()
	ed.set_tool(MapEditor.Tool.BRUSH)
	ed.sizes[MapEditor.Tool.BRUSH] = 3
	ed.pick(EditorPalette.tile(IDs.T.COPPER_BLOCK))
	World.set_tile(c.x, c.y, IDs.T.GLASS)
	ed._finish_stroke()
	var s0: int = ed.strokes
	ed.paint_at(c)
	ed._finish_stroke()
	var r: Rect2i = Rect2i(c - Vector2i(1, 1), Vector2i(3, 3))
	var after: int = _tiles_in(r, IDs.T.COPPER_BLOCK)
	var did: bool = ed.undo()
	var back: Array = [_tiles_in(r, IDs.T.COPPER_BLOCK), World.get_tile_v(c), World.get_tile_v(c + Vector2i(1, 1))]
	var redid: bool = ed.redo()
	ok("отмена возвращает мазок целиком — и то, что было под ним; повтор кладёт его снова",
			ed.strokes == s0 + 1 and after == 8 and did and back == [0, IDs.T.GLASS, IDs.T.STEEL] and redid
			and _tiles_in(r, IDs.T.COPPER_BLOCK) == 8, "после мазка %d, после отмены %s" % [after, str(back)])
	ed.undo()
	ed.sizes[MapEditor.Tool.BRUSH] = 1
	World.set_tile(c.x, c.y, IDs.T.AIR)
	# Постройка: стёрли сундук с углём — отмена возвращает его с углём; поставили — отмена снимает.
	var chest: Chest = put_machine("Chest", c, 0) as Chest
	chest.receive_item(IDs.I.COAL, 12)
	ed._finish_stroke()
	ed.erase_cell(c)
	ed._finish_stroke()
	var gone: bool = not World.machines.has(c)
	ed.undo()
	var again = World.machines.get(c)
	var coal: int = chest_count(again as Chest, IDs.I.COAL) if again is Chest else -1
	ed.redo()
	var gone2: bool = not World.machines.has(c)
	ed.pick(EditorPalette.item(IDs.I.LEVER))
	ed.paint_at(c)
	ed._finish_stroke()
	var put: bool = World.machines.get(c) is Lever
	ed.undo()
	ok("отмена возвращает стёртый сундук вместе с углём и снимает поставленную постройку",
			gone and coal == 12 and gone2 and put and not World.machines.has(c), "угля %d" % coal)
	for k in MapEditor.UNDO_MAX + 5:
		ed.paint_tile(c + Vector2i(0, -1), IDs.T.STONE if k % 2 == 0 else IDs.T.GLASS)
		ed._finish_stroke()
	var depth: int = 0
	while ed.can_undo() and depth < 200:
		ed.undo()
		depth += 1
	ok("отмена помнит %d мазков; дальше отменять нечего" % MapEditor.UNDO_MAX, depth == MapEditor.UNDO_MAX and not ed.undo())
	World.set_tile(c.x, c.y - 1, IDs.T.AIR)


## Поворот — свой шаг: после него отмена возвращает прежнее положение, а не снимает постройку.
func _turn_undo() -> void:
	var c: Vector2i = _spot()
	ed.set_tool(MapEditor.Tool.BRUSH)
	_put(c, IDs.I.MIRROR)
	var d0: int = (World.machines[c] as MachineBase).dir
	ed.turn(c)
	var d1: int = (World.machines[c] as MachineBase).dir
	ed.undo()
	var stays: bool = World.machines.has(c) and (World.machines[c] as MachineBase).dir == d0
	ed.redo()
	var again: bool = World.machines.has(c) and (World.machines[c] as MachineBase).dir == d1
	ed.undo()
	ed.undo()
	ok("отмена поворота: зеркало стоит, как стояло; повтор крутит его снова; следующая отмена снимает само зеркало",
			d1 != d0 and stays and again and not World.machines.has(c), "положения %d → %d" % [d0, d1])
	# Нейрон крутится вместе с весами: поворот и отмена не меняют ни одного.
	var n: MachineBase = put_machine("Neuron", c, 0)
	ed._finish_stroke()
	var was: String = JSON.stringify(n.save_state())
	ed.turn(c)
	var other: bool = JSON.stringify(n.save_state()) != was
	ed.undo()
	ok("отмена поворота нейрона возвращает и его веса", other and JSON.stringify(n.save_state()) == was)
	remove_machine(c)


## Вода в прямоугольнике r: уровни клеток подряд.
func _water_in(r: Rect2i) -> Array:
	var out: Array = []
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var c: Vector2i = Vector2i(x, y)
			out.append(World.fluid_level(c) if World.get_tile_v(c) == IDs.T.WATER else 0)
	return out


## Блок или схема встали в воду — отмена возвращает воду ту же и туда же. Всё за один кадр:
## сама вода за это время не течёт.
func _wet_undo() -> void:
	var c: Vector2i = _spot()
	var r: Rect2i = Rect2i(c - Vector2i(2, 4), Vector2i(5, 5))
	for x in range(c.x - 1, c.x + 2):
		World.set_tile(x, c.y, IDs.T.WATER)
	World.set_fluid(c + Vector2i(1, 0), 2)
	ed._finish_stroke()
	var was: Array = _water_in(r)
	ed.set_tool(MapEditor.Tool.BRUSH)
	ed.sizes[MapEditor.Tool.BRUSH] = 1
	ed.pick(EditorPalette.tile(IDs.T.STONE))
	ed.paint_at(c)
	ed._finish_stroke()
	var pushed: Array = _water_in(r)
	ed.undo()
	var back: Array = _water_in(r)
	ed.redo()
	var again: Array = _water_in(r)
	ed.undo()
	ok("блок, вставший в воду, вытеснил её; отмена вернула воду туда, где она была, повтор — опять вытеснил",
			pushed != was and back == was and again == pushed and _water_in(r) == was,
			"было %s, блок %s, отмена %s" % [str(was.slice(-10)), str(pushed.slice(-10)), str(back.slice(-10))])
	# Из схемы в воду встаёт только дверца: постройки (рычаг) в воде не держатся — и в игре тоже.
	ed.stamp = {"title": "Проба", "cells": [[0, 0, IDs.I.LIGHT_DOOR, 0]]}
	var built: int = ed.place_stamp(c)
	ed.stamp = {}
	var stands: bool = World.get_tile_v(c) == IDs.T.LIGHT_DOOR
	ed.undo()
	ok("схема, поставленная в воду, в отмене возвращает и воду", built == 1 and stands
			and _water_in(r) == was, "встало %d, стоит %s; было %s, стало %s" % [built, str(stands), str(was.slice(-5)), str(_water_in(r).slice(-5))])
	# Лава, которая растеклась, — неполная: стёрли и вернули — её столько же, а не полная клетка.
	var hot: Vector2i = c + Vector2i(-2, -4)
	World.set_tile(hot.x, hot.y, IDs.T.LAVA)
	World.set_lava_level(hot, 1)
	ed.erase_cell(hot)
	ed._finish_stroke()
	var cooled: bool = World.get_tile_v(hot) == IDs.T.AIR
	ed.undo()
	ok("стёртая неполная лава возвращается неполной", cooled and World.get_tile_v(hot) == IDs.T.LAVA
			and World.lava_level(hot) == 1, "порций %d" % World.lava_level(hot))
	World.set_tile(hot.x, hot.y, IDs.T.AIR)
	_put(c, IDs.I.LEVER)
	ok("постройку в воду не поставить: рамка у курсора красная, и сказано почему",
			not ed._item_fits(c, ed.brush()) and not World.machines.has(c) and _water_in(r) == was
			and note_has("В воде"))
	for x in range(c.x - 1, c.x + 2):
		World.set_tile(x, c.y, IDs.T.AIR)


## Постройки в ряд — ведением кисти.
func _row() -> void:
	var c: Vector2i = _spot()
	clear_box(c - Vector2i(2, 5), 14, 6)
	for i in 8:
		remove_machine(c + Vector2i(i, 0))
		remove_machine(c + Vector2i(i, -1))
	var post: MachineBase = put_machine("Mirror", c + Vector2i(3, 0), 0)
	var d0: int = post.dir
	World.set_tile(c.x + 5, c.y, IDs.T.STONE)
	ed.set_tool(MapEditor.Tool.BRUSH)
	ed.pick(EditorPalette.item(IDs.I.CHEST))
	ed._finish_stroke()
	var s0: int = ed.strokes
	var notes0: int = UI.hud.notes.size()
	# Рука дрогнула у края клетки — сундук один.
	var at: Vector2 = _center(c) + Vector2(6.0, 0.0)
	var off: Vector2 = at + Vector2(5.0, 0.0)
	for step in [[at, false], [at, true], [off, true], [off, false]]:
		ed.test_input = {"mouse": step[0], "buttons": {LMB: step[1]}}
		await _frames(2)
	ok("рука дрогнула на щелчке — сундук один, в соседней клетке второго нет",
			World.machines.get(c) is Chest and not World.machines.has(c + Vector2i(1, 0)) and ed.strokes == s0 + 1)
	ed.undo()
	# Повели вбок и сбились на клетку вверх: ряд ровный, занятое пропущено, зеркало не повернулось.
	await _drag_cells(c, c + Vector2i(7, -1))
	var row: String = ""
	var above: int = 0
	for i in 8:
		row += "С" if World.machines.get(c + Vector2i(i, 0)) is Chest else "·"
		above += int(World.machines.has(c + Vector2i(i, -1)))
	ok("кисть с сундуком повели — сундуки встали ровным рядом; зеркало и камень на пути целы, лента молчит",
			row == "ССС·С·СС" and above == 0 and World.machines.get(c + Vector2i(3, 0)) == post and post.dir == d0
			and World.get_tile_v(c + Vector2i(5, 0)) == IDs.T.STONE and UI.hud.notes.size() <= notes0,
			"ряд %s, над ним %d, строк %d → %d" % [row, above, notes0, UI.hud.notes.size()])
	ed.undo()
	var left: int = 0
	for i in 8:
		left += int(World.machines.get(c + Vector2i(i, 0)) is Chest)
	ok("ряд построек — один шаг отмены", ed.strokes == s0 + 2 and left == 0 and World.machines.has(c + Vector2i(3, 0)),
			"осталось %d" % left)
	remove_machine(c + Vector2i(3, 0))
	World.set_tile(c.x + 5, c.y, IDs.T.AIR)


## Поставить кистью вещь item в клетку c — отдельным мазком.
func _put(c: Vector2i, item: int) -> void:
	ed.pick(EditorPalette.item(item))
	ed.paint_at(c)
	ed._finish_stroke()


func _changed_cells(was: PackedByteArray) -> int:
	var n: int = 0
	for i in was.size():
		if was[i] != World.tiles[i]:
			n += 1
	return n


## Ждать, пока заряд в клетке c не взорвётся и не догорит цепочка.
func _boom(c: Vector2i) -> void:
	var left: int = 900
	while World.machines.has(c) and left > 0:
		left -= 1
		await get_tree().physics_frame
	await _frames(60)


## В скольких столбцах фон рисует начало стены не там, где оно в мире (-1 — фона нет).
func _wall_mismatch() -> int:
	for sky in scene.get_children():
		if sky is SkyBackdrop:
			var wrong: int = 0
			for x in World.W:
				if (sky as SkyBackdrop)._relief_image.get_pixel(x, 0).r8 != mini(World.wall_top(x), 255):
					wrong += 1
			return wrong
	return -1


func _blast_undo() -> void:
	var c: Vector2i = _spot()
	ed.set_tool(MapEditor.Tool.BRUSH)
	# Сундук поставили, наполнили, убрали отменой — повтор возвращает его с вещами.
	_put(c, IDs.I.CHEST)
	(World.machines.get(c) as Chest).receive_item(IDs.I.COAL, 12)
	ed.undo()
	var gone: bool = not World.machines.has(c)
	ed.redo()
	var again = World.machines.get(c)
	var coal: int = chest_count(again as Chest, IDs.I.COAL) if again is Chest else -1
	ok("сундук наполнили и отменили постановку — повтор возвращает его с вещами", gone and coal == 12, "угля %d" % coal)
	ed.undo()
	# Два динамита на земляной полке с водой: второй загорается от первого.
	for dx in range(-4, 9):
		for dy in range(1, 5):
			World.set_tile(c.x + dx, c.y + dy, IDs.T.DIRT)
	World.set_tile(c.x - 2, c.y + 1, IDs.T.WATER)
	# Тонкая лужица лавы на краю круга второго заряда: вернуться должна тонкой.
	var puddle: Vector2i = c + Vector2i(4, 2)
	World.set_tile(puddle.x, puddle.y, IDs.T.LAVA)
	World.lava[puddle.y * World.W + puddle.x] = 1
	var a: Vector2i = c
	var b: Vector2i = c + Vector2i(3, 0)
	_put(a, IDs.I.DYNAMITE)
	var told: String = " / ".join(UI.hud.notes.map(func(n: Dictionary) -> String: return String(n["text"])))
	_put(b, IDs.I.DYNAMITE)
	await _frames(30)
	var was: PackedByteArray = World.tiles.duplicate()
	var wet: PackedByteArray = World.fluid.duplicate()
	var lit: bool = ed.use(a)
	await _boom(b)
	var dug: int = _changed_cells(was)
	var blown: PackedByteArray = World.tiles.duplicate()
	var did: bool = ed.undo()
	var left: int = _changed_cells(was)
	ok("тонкая лужица лавы после отмены взрыва — тонкая", World.get_tile_v(puddle) == IDs.T.LAVA and World.lava_level(puddle) == 1,
			"уровень %d" % World.lava_level(puddle))
	var both: bool = World.machines.get(a) is Dynamite and World.machines.get(b) is Dynamite
	await _frames(90)
	ok("взрыв цепочкой — один шаг отмены: порода, вода и оба заряда на месте, сами не загораются",
			lit and dug > 10 and did and left == 0 and both and World.fluid == wet and _changed_cells(was) == 0
			and World.machines.get(a) is Dynamite and not (World.machines.get(a) as Dynamite).lit(),
			"выбито %d, не вернулось %d, заряды %s" % [dug, left, str(both)])
	ed.redo()
	var same: bool = _changed_cells(blown) == 0 and not World.machines.has(a) and not World.machines.has(b)
	ed.undo()
	ed.undo()
	ed.undo()
	ok("повтор взрыва оставляет ту же воронку; дальше отмена снимает и сами заряды",
			same and not World.machines.has(a) and not World.machines.has(b) and _changed_cells(was) == 0)
	ok("заряд в редакторе не зовёт жать E и отбегать: тут щёлкают по нему", told.contains("Кликни по нему"), told)
	# Атомная бомба: деревья и срез неба — тоже обратно.
	# Где бомба встанет: на сиде 424242 в сорока клетках от площадки на траве ей места нет.
	var x: int = org.x + 40
	var top: Vector2i = Vector2i(x, int(World.surface[x]) - 1)
	_put(top, IDs.I.ATOM_BOMB)
	while not (World.machines.get(top) is AtomBomb) and x < org.x + 160:
		x += 5
		top = Vector2i(x, int(World.surface[x]) - 1)
		_put(top, IDs.I.ATOM_BOMB)
	await _frames(30)
	was = World.tiles.duplicate()
	var trees: Array = World.plants.map(func(p) -> bool: return is_instance_valid(p) and bool(p.alive))
	for i in Game.flora.size():
		if bool(trees[i]):
			Game.flora[i] = int(Plant.info(World.plants[i].kind).get("max", 0))
	var ripe: Array = Game.flora.duplicate()
	var sky: Dictionary = World.sky_cut.duplicate()
	var set_up: bool = ed.use(top)
	await _boom(top)
	dug = _changed_cells(was)
	var cut: int = World.sky_cut.size()
	var wrong_open: int = _wall_mismatch()
	ed.undo()
	left = _changed_cells(was)
	var trees_now: Array = World.plants.map(func(p) -> bool: return is_instance_valid(p) and bool(p.alive))
	ok("атомный взрыв отменяется так же: порода, деревья, небо и сама бомба",
			set_up and dug > 500 and left == 0 and trees_now == trees and World.sky_cut == sky and World.machines.get(top) is AtomBomb,
			"изменено %d, не вернулось %d" % [dug, left])
	var fell: int = 0
	for i in ripe.size():
		if int(ripe[i]) > 0 and int(Game.flora[i]) < int(ripe[i]):
			fell += 1
	ok("деревья после отмены взрыва — с теми же плодами", fell == 0, "без плодов %d" % fell)
	var wrong_back: int = _wall_mismatch()
	ok("фон за воронкой: небо открылось, а после отмены в пещерках снова тёмная стена",
			cut > World.sky_cut.size() and wrong_open == 0 and wrong_back == 0,
			"срез %d столбцов, неверных %d и %d" % [cut, wrong_open, wrong_back])
	ed.undo()
	clear_box(c + Vector2i(-6, -6), 20, 12)


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func _save_load() -> void:
	var mark: Vector2i = org + Vector2i(40, 2)
	ed.pick(EditorPalette.tile(IDs.T.CRYSTAL_BLOCK))
	ed.paint_tile(mark, IDs.T.CRYSTAL_BLOCK)
	ed._finish_stroke()
	ed.jump_to(_center(mark))
	ed.zoom_target = 2.0
	ed.zoom = 2.0
	ed.select_quick(6)
	ed.pick(EditorPalette.item(IDs.I.NEURON))
	ed.set_tool(MapEditor.Tool.SEED)
	await _frames(3)
	var home: Vector2 = player._edit_home
	var saved: bool = Save.save_game(Save.slot)
	var d: Dictionary = Save.decode(FileAccess.get_file_as_bytes(Save.path_for(Save.slot)))
	var hero: Vector2 = (d.get("player", {}) as Dictionary).get("pos", Vector2.INF)
	var st: Dictionary = (d.get("game", {}) as Dictionary).get("editor", {})
	ok("в файле мастерской: место котика — где он стоял, а не точка над миром; вид редактора записан",
			saved and hero.distance_to(home) < 1.0 and hero.y > 0.0 and not st.is_empty()
			and absf(float(st.get("zoom", 0.0)) - 2.0) < 0.01, "котик %s, вид %s" % [str(hero), str(st)])
	# Испортили вид и мир — загрузка возвращает и то и другое.
	World.set_tile(mark.x, mark.y, IDs.T.AIR)
	ed.jump_to(Vector2(100.0, 100.0))
	ed.zoom_target = 1.0
	ed.zoom = 1.0
	ed.select_quick(0)
	ed.set_tool(MapEditor.Tool.BRUSH)
	var loaded: bool = UI.quick_load()
	await wait(0.3)
	ok("загрузка в редакторе: мир, камера, масштаб, инструмент и быстрый ряд — как в файле; котик по-прежнему над миром",
			loaded and ed.active and World.get_tile_v(mark) == IDs.T.CRYSTAL_BLOCK and ed.cam_pos.distance_to(_center(mark)) < 1.0
			and absf(ed.zoom - 2.0) < 0.01 and ed.tool == MapEditor.Tool.SEED and ed.quick_sel == 6
			and EditorPalette.same(ed.brush(), EditorPalette.item(IDs.I.NEURON)) and player.global_position.y < 0.0
			and not player.visible and player._edit_home.distance_to(home) < 1.0,
			"камера %s, масштаб %.2f, инструмент %d, ячейка %d" % [str(ed.cam_pos), ed.zoom, ed.tool, ed.quick_sel])
	await _autosave(mark)
	ed.set_tool(MapEditor.Tool.BRUSH)
	ed.zoom_target = MapEditor.ZOOM_START
	ed.zoom = MapEditor.ZOOM_START


## Редактор пишет мастерскую сам: раз в AUTOSAVE_SEC и только если в ней есть правки, которых
## нет в файле. Ctrl+S — та же запись, что F5.
func _autosave(mark: Vector2i) -> void:
	var sel: int = ed.quick_sel
	var extra: Vector2i = mark + Vector2i(2, 0)
	var w0: int = Save.writes
	var idle: bool = ed.autosave()
	ed.paint_tile(extra, IDs.T.CRYSTAL_BLOCK)
	ed._finish_stroke()
	var pending: bool = ed.unsaved()
	ed._autosave_t = MapEditor.AUTOSAVE_SEC - 0.05
	await _frames(8)
	var w1: int = Save.writes
	var told: bool = note_has(UI.DAWN_SAVED)
	var again: bool = ed.autosave()
	# Блок стёрли мимо редактора и загрузили запись: он на месте — значит, лежал в файле.
	World.set_tile(extra.x, extra.y, IDs.T.AIR)
	var loaded: bool = UI.quick_load()
	await wait(0.3)
	ok("автосохранение: правок нет — не пишет; нарисовал — через две минуты запись легла сама, блок пережил загрузку; второй раз подряд не пишет",
			not idle and pending and w1 == w0 + 1 and not again and Save.writes == w1 and loaded
			and World.get_tile_v(extra) == IDs.T.CRYSTAL_BLOCK and not ed.unsaved() and told,
			"записей %d → %d, после повтора %d" % [w0, w1, Save.writes])
	ed.paint_tile(extra + Vector2i(2, 0), IDs.T.CRYSTAL_BLOCK)
	ed._finish_stroke()
	var k: InputEventKey = InputEventKey.new()
	k.keycode = KEY_S
	k.ctrl_pressed = true
	k.pressed = true
	var w2: int = Save.writes
	var took: bool = ed.key(k)
	ok("Ctrl+S записывает мастерскую, как F5: после своей записи автосохранению писать нечего",
			took and Save.writes == w2 + 1 and not ed.unsaved() and not ed.autosave() and Save.writes == w2 + 1,
			"записей %d → %d" % [w2, Save.writes])
	ed.select_quick(sel)


# ------------------------------------------------------------------ ПАНЕЛЬ

func _rects_ok(rects: Dictionary, canvas: Vector2) -> String:
	var keys: Array = rects.keys()
	for i in keys.size():
		var a: Rect2 = rects[keys[i]]
		if not Rect2(Vector2.ZERO, canvas).grow(0.5).encloses(a):
			return "%s за краем экрана: %s" % [str(keys[i]), str(a)]
		for j in range(i + 1, keys.size()):
			if a.intersects(rects[keys[j]]):
				return "%s ложится на %s" % [str(keys[i]), str(keys[j])]
	return ""


func _panel() -> void:
	var panel: EditorPanel = UI.editor
	panel.collapsed = false
	await _frames(3)
	var canvas: Vector2 = get_viewport().get_visible_rect().size
	var rects: Dictionary = panel.screen_rects()
	var why: String = _rects_ok(rects, canvas)
	ok("панель редактора на мониторе: ряд кнопок, палитра, быстрый ряд и карта мира — в экране и друг на друга не ложатся",
			why == "" and rects.has("bar0") and rects.has("palette") and rects.has("quick") and rects.has("map")
			and not rects.has("bar2"), "%s; %s" % [why, str(rects.keys())])
	# Кнопки: инструмент, размер, отмена — и указатель над панелью мир не рисует.
	panel.press("tool%d" % MapEditor.Tool.ERASER)
	var t1: int = ed.tool
	panel.press("tool%d" % MapEditor.Tool.BRUSH)
	ed.sizes[MapEditor.Tool.BRUSH] = 1
	panel.press("size+")
	var s1: int = ed.size()
	panel.press("size-")
	# Точка на плашке ряда, но мимо кнопок: её кромка.
	var edge: Vector2 = (rects["bar0"] as Rect2).position + Vector2(1.0, 1.0)
	var under: Vector2i = World.world_to_cell(ed.screen_to_world(edge))
	var before: int = World.get_tile_v(under)
	ed.pick(EditorPalette.tile(IDs.T.CRYSTAL_BLOCK))
	ed.test_input = {"mouse": ed.screen_to_world(edge), "screen": edge, "buttons": {LMB: true}}
	await _frames(3)
	ed.test_input = {"mouse": ed.screen_to_world(edge), "screen": edge, "buttons": {}}
	await _frames(2)
	ok("кнопки панели: инструмент, размер кисти; нажатие по панели мир под ней не рисует",
			t1 == MapEditor.Tool.ERASER and ed.tool == MapEditor.Tool.BRUSH and s1 == 3 and ed.size() == 1
			and World.get_tile_v(under) == before and ed.hover == MapEditor.NO_CELL)
	# Палитра: вкладка и клетка — нажатием; колесо листает; строка состояния называет кисть.
	panel.open_tab(EditorPalette.TAB_ORE)
	await _frames(2)
	var cell: Rect2 = Rect2()
	for e in panel._cells:
		if EditorPalette.same(e["b"], EditorPalette.tile(IDs.T.IRON_ORE)):
			cell = e["r"]
	var s: float = panel.scale.x * UI.ui_scale
	ed.test_input = {"mouse": Vector2.ZERO, "screen": cell.get_center() * s, "buttons": {LMB: true}}
	await _frames(3)
	ed.test_input = {"mouse": Vector2.ZERO, "screen": cell.get_center() * s, "buttons": {}}
	await _frames(2)
	_aim(org + Vector2i(1, 1))
	await _frames(2)
	ok("клик по клетке палитры берёт кисть; строка под рядом называет инструмент, кисть и клетку под курсором",
			cell.has_area() and EditorPalette.same(ed.brush(), EditorPalette.tile(IDs.T.IRON_ORE))
			and panel.status_line().contains("Кисть 1×1") and panel.status_line().contains(DB.tile_name(IDs.T.IRON_ORE))
			and panel.status_line().contains("клетка %d, %d" % [org.x + 1, org.y + 1]), panel.status_line())
	# Телефон стоя: ряд кнопок в две строки, всё в экране; палитра сворачивается после выбора.
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	var touch0: bool = tc.enabled
	tc.set_enabled(true)
	UI.force_canvas = Vector2(432.0, 936.0)
	panel.collapsed = false
	await _frames(3)
	var tall: Dictionary = panel.screen_rects()
	var why_tall: String = _rects_ok(tall, Vector2(432.0, 936.0))
	panel.pick(EditorPalette.tile(IDs.T.SAND))
	await _frames(2)
	ok("телефон стоя: кнопки в два ряда, всё в экране и не ложится друг на друга; выбрал блок — палитра свернулась",
			why_tall == "" and tall.has("bar1") and not tall.has("bar3") and tall.has("palette") and panel.collapsed
			and not panel.screen_rects().has("palette") and not tc._active(), "%s; %s" % [why_tall, str(tall.keys())])
	UI.force_canvas = Vector2.ZERO
	tc.set_enabled(touch0)
	panel.collapsed = false
	await _frames(3)


## Плашка рамки и «⇆» — на экране и ни на чём не лежат: телефон стоя и лёжа, монитор; рамка в
## середине и у каждого края, палитра открыта и свёрнута.
func _area_bar() -> void:
	var panel: EditorPanel = UI.editor
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	var touch0: bool = tc.enabled
	var bad: PackedStringArray = []
	var seen: int = 0
	tc.set_enabled(true)
	for canvas in [Vector2(432.0, 936.0), Vector2(936.0, 432.0), Vector2(1280.0, 720.0)]:
		UI.force_canvas = canvas
		await _frames(2)
		ed.set_tool(MapEditor.Tool.AREA)
		for shut in [false, true]:
			panel.collapsed = shut
			for at in [Vector2(0.5, 0.5), Vector2(0.05, 0.4), Vector2(0.95, 0.2), Vector2(0.5, 0.05), Vector2(0.5, 0.95)]:
				ed.selection = Rect2i(World.world_to_cell(ed.screen_to_world(canvas * at)), Vector2i(4, 3))
				panel._ensure_layout()
				var why: String = _rects_ok(panel.screen_rects(), canvas)
				seen += int(panel.button_screen_rect("area_clear").has_area())
				if why != "":
					bad.append("%s %s: %s" % [str(canvas), str(at), why])
	ed.selection = Rect2i()
	ok("плашка рамки не ложится на палитру, карту мира и быстрый ряд, где бы рамка ни стояла", seen == 30 and bad.is_empty(),
			"плашек %d; %s" % [seen, "; ".join(bad).left(400)])
	# «⇆» у наброска в кисти: телефон стоя — справа и слева от быстрого ряда места нет.
	UI.force_canvas = Vector2(432.0, 936.0)
	var id: int = Sketches.add(Sketches.capture(Rect2i(org + Vector2i(6, 16), Vector2i(4, 3))))
	ed.set_tool(MapEditor.Tool.BRUSH)
	ed.pick(EditorPalette.sketch(id))
	var flip_why: String = ""
	for shut in [false, true]:
		panel.collapsed = shut
		await _frames(2)
		flip_why += _rects_ok(panel.screen_rects(), UI.force_canvas)
	ok("телефон стоя: «⇆» у наброска — в экране и ни на чём не лежит",
			panel.button_screen_rect("sk_flip").has_area() and flip_why == "", flip_why)
	Sketches.remove(id)
	UI.force_canvas = Vector2.ZERO
	tc.set_enabled(touch0)
	panel.collapsed = false
	ed.pick(EditorPalette.tile(IDs.T.STONE))
	await _frames(3)


# ------------------------------------------------------------------ НАСТОЯЩИЕ СОБЫТИЯ: МЫШЬ И ПАЛЬЦЫ
# Выше указатель подставлял шов (test_input). Здесь события идут в MapEditor._input, как от
# движка: колесо, средняя кнопка, клавиши, пальцы — и указатель редактор собирает сам.

## Площадка для жестов: пусто, на экране она в середине, панель её не закрывает.
func _stage() -> Vector2i:
	var g: Vector2i = org + Vector2i(14, 5)
	var box: Rect2i = Rect2i(g - Vector2i(10, 5), Vector2i(21, 11))
	for m in World.machines.keys():
		if box.has_point(m):
			remove_machine(m)
	clear_box(box.position, box.size.x, box.size.y)
	ed.test_input = {}
	ed.stamp = {}
	_view(g)
	return g


func _view(g: Vector2i) -> void:
	ed.zoom_target = MapEditor.ZOOM_START
	ed.zoom = MapEditor.ZOOM_START
	ed.jump_to(_center(g))


## Точка экрана, в которой сейчас видна середина клетки c.
func _at(c: Vector2i) -> Vector2:
	return ed.world_to_screen(_center(c))


func _wheel(pos: Vector2, up: bool, ctrl: bool = false) -> void:
	var mb: InputEventMouseButton = InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
	mb.pressed = true
	mb.position = pos
	mb.factor = 1.0
	mb.ctrl_pressed = ctrl
	ed._input(mb)


func _button(pos: Vector2, btn: int, down: bool) -> void:
	var mb: InputEventMouseButton = InputEventMouseButton.new()
	mb.button_index = btn
	mb.pressed = down
	mb.position = pos
	ed._input(mb)


func _motion(pos: Vector2, rel: Vector2) -> void:
	var mm: InputEventMouseMotion = InputEventMouseMotion.new()
	mm.position = pos
	mm.relative = rel
	ed._input(mm)


func _press(code: int, ctrl: bool = false) -> void:
	var k: InputEventKey = InputEventKey.new()
	k.keycode = code
	k.pressed = true
	k.ctrl_pressed = ctrl
	ed._input(k)


func _finger(index: int, pos: Vector2, down: bool) -> void:
	var st: InputEventScreenTouch = InputEventScreenTouch.new()
	st.index = index
	st.position = pos
	st.pressed = down
	ed._input(st)


func _finger_move(index: int, pos: Vector2) -> void:
	var sd: InputEventScreenDrag = InputEventScreenDrag.new()
	sd.index = index
	sd.position = pos
	ed._input(sd)


func _mouse_events() -> void:
	var panel: EditorPanel = UI.editor
	var g: Vector2i = _stage()
	await _frames(3)
	var mid: Vector2 = _at(g)
	# Колесо над картой — масштаб; с Ctrl — размер кисти.
	ed.set_tool(MapEditor.Tool.BRUSH)
	ed.sizes[MapEditor.Tool.BRUSH] = 1
	var z0: float = ed.zoom_target
	_wheel(mid, true)
	var z1: float = ed.zoom_target
	_wheel(mid, false)
	var z2: float = ed.zoom_target
	_wheel(mid, true, true)
	var s1: int = ed.size()
	_wheel(mid, false, true)
	ok("колесо мыши над картой приближает и отдаляет, с Ctrl — меняет размер кисти",
			not panel.covers(mid) and is_equal_approx(z1, z0 * MapEditor.ZOOM_STEP) and is_equal_approx(z2, z0)
			and s1 == 3 and ed.size() == 1 and is_equal_approx(ed.zoom_target, z0),
			"масштаб %.2f → %.2f → %.2f, кисть %d" % [z0, z1, z2, s1])
	# Над быстрым рядом колесо выбирает ячейку, над палитрой — листает её. Палитра длиннее
	# экрана на телефоне лёжа: холст 1600 × 720 при интерфейсе 250 %.
	ed.select_quick(2)
	var quick: Vector2 = (panel.screen_rects()["quick"] as Rect2).get_center()
	_wheel(quick, false)
	var q1: int = ed.quick_sel
	_wheel(quick, true)
	var q2: int = ed.quick_sel
	var scale0: float = UI.ui_scale
	UI.force_canvas = Vector2(1600.0, 720.0)
	UI.set_ui_scale(2.5, false)
	panel.open_tab(EditorPalette.TAB_GROUND)
	await _frames(3)
	var pal: Vector2 = (panel.screen_rects()["palette"] as Rect2).get_center()
	var rows: String = "видно рядов %d из %d" % [panel._rows_vis, panel._rows_all]
	var long: bool = panel._rows_all > panel._rows_vis
	_wheel(pal, false)
	var sc1: int = panel.scroll
	_wheel(pal, true)
	var sc2: int = panel.scroll
	UI.set_ui_scale(scale0, false)
	UI.force_canvas = Vector2.ZERO
	await _frames(3)
	ok("колесо над быстрым рядом выбирает ячейку, над длинной палитрой — листает её; масштаб при этом стоит",
			q1 == 3 and q2 == 2 and long and sc1 == 1 and sc2 == 0 and is_equal_approx(ed.zoom_target, z0),
			"ячейка %d → %d, %s, прокрутка %d → %d" % [q1, q2, rows, sc1, sc2])
	# Средняя кнопка: тянешь — карта едет за курсором; клик — пипетка. Тачпад — два пальца.
	_view(g)
	await _frames(2)
	mid = _at(g)
	World.set_tile(g.x + 3, g.y, IDs.T.ROOM_PANEL)
	ed.pick(EditorPalette.tile(IDs.T.STONE))
	var cam0: Vector2 = ed.cam_pos
	_button(mid, MOUSE_BUTTON_MIDDLE, true)
	_motion(mid + Vector2(40.0, 0.0), Vector2(40.0, 0.0))
	_motion(mid + Vector2(80.0, 16.0), Vector2(40.0, 16.0))
	_button(mid + Vector2(80.0, 16.0), MOUSE_BUTTON_MIDDLE, false)
	var moved: Vector2 = ed.cam_pos - cam0
	var kept: bool = EditorPalette.same(ed.brush(), EditorPalette.tile(IDs.T.STONE))
	_view(g)
	await _frames(2)
	var wall: Vector2 = _at(g + Vector2i(3, 0))
	_button(wall, MOUSE_BUTTON_MIDDLE, true)
	_button(wall, MOUSE_BUTTON_MIDDLE, false)
	var took: bool = EditorPalette.same(ed.brush(), EditorPalette.tile(IDs.T.ROOM_PANEL))
	var pg: InputEventPanGesture = InputEventPanGesture.new()
	pg.position = mid
	pg.delta = Vector2(1.0, -0.5)
	cam0 = ed.cam_pos
	ed._input(pg)
	var swiped: Vector2 = ed.cam_pos - cam0
	ok("средняя кнопка мыши: тянешь — карта едет за курсором, кисть прежняя; клик — пипетка; тачпад двумя пальцами ведёт карту",
			moved.distance_to(Vector2(-80.0, -16.0) / ed.zoom) < 0.5 and kept and took
			and swiped.distance_to(Vector2(1.0, -0.5) * MapEditor.PAN_GESTURE / ed.zoom) < 0.5,
			"камера ушла на %s, тачпадом на %s" % [str(moved), str(swiped)])
	# Клавиши: инструмент, размер, быстрый ряд, отмена и повтор.
	_view(g)
	var tools: Array = []
	for code in [KEY_X, KEY_G, KEY_V, KEY_H, KEY_B]:
		_press(code)
		tools.append(ed.tool)
	_press(KEY_BRACKETRIGHT)
	var k1: int = ed.size()
	_press(KEY_BRACKETLEFT)
	_press(KEY_5)
	var sel: int = ed.quick_sel
	var spot: Vector2i = g + Vector2i(-3, 0)
	ed.paint_tile(spot, IDs.T.CRYSTAL_BLOCK)
	ed._finish_stroke()
	_press(KEY_Z, true)
	var undone: bool = World.get_tile_v(spot) == IDs.T.AIR
	_press(KEY_Y, true)
	ok("клавиши редактора: X G V H B — инструмент, [ и ] — размер кисти, 1–9 — быстрый ряд, Ctrl+Z и Ctrl+Y — отмена и повтор",
			tools == [MapEditor.Tool.ERASER, MapEditor.Tool.AREA, MapEditor.Tool.SEED, MapEditor.Tool.HAND, MapEditor.Tool.BRUSH]
			and k1 == 3 and ed.size() == 1 and sel == 4 and undone and World.get_tile_v(spot) == IDs.T.CRYSTAL_BLOCK,
			"инструменты %s, кисть %d, ячейка %d" % [str(tools), k1, sel])


func _touch_events() -> void:
	var panel: EditorPanel = UI.editor
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	var touch0: bool = tc.enabled
	tc.set_enabled(true)
	var g: Vector2i = _stage()
	await _frames(3)
	ed.set_tool(MapEditor.Tool.BRUSH)
	ed.sizes[MapEditor.Tool.BRUSH] = 1
	ed.pick(EditorPalette.tile(IDs.T.CRYSTAL_BLOCK))
	# Тап ставит блок; палец ведёт мазок; убрал палец — рамки кисти на карте нет.
	var s0: int = ed.strokes
	var a: Vector2i = g + Vector2i(-4, -2)
	var free: bool = not panel.covers(_at(a)) and not panel.covers(_at(g + Vector2i(6, 4)))
	_finger(0, _at(a), true)
	await _frames(1)
	_finger(0, _at(a), false)
	await _frames(5)
	var tapped: bool = World.get_tile_v(a) == IDs.T.CRYSTAL_BLOCK and ed.strokes == s0 + 1
	var b0: Vector2i = g + Vector2i(-4, 0)
	_finger(0, _at(b0), true)
	await _frames(5)
	for i in range(1, 7):
		_finger_move(0, _at(b0 + Vector2i(i, 0)))
		await _frames(1)
	var shown: bool = ed.hover == b0 + Vector2i(6, 0)
	_finger(0, _at(b0 + Vector2i(6, 0)), false)
	await _frames(4)
	var drawn: int = _tiles_in(Rect2i(b0, Vector2i(7, 1)), IDs.T.CRYSTAL_BLOCK)
	ok("телефон: тап ставит блок, палец ведёт мазок без пропусков — один мазок в отмене; убрал палец — рамки кисти нет",
			free and tapped and drawn == 7 and ed.strokes == s0 + 2 and shown and ed.hover == MapEditor.NO_CELL,
			"тап %s, в мазке %d клеток, мазков %d" % [str(tapped), drawn, ed.strokes - s0])
	# Тап по кнопке панели — её нажатие: мир под кнопкой не рисуется.
	var bar: Vector2 = panel.button_screen_rect("tool%d" % MapEditor.Tool.AREA).get_center()
	var under: Vector2i = World.world_to_cell(ed.screen_to_world(bar))
	var before: int = World.get_tile_v(under)
	_finger(0, bar, true)
	await _frames(1)
	_finger(0, bar, false)
	await _frames(4)
	var pressed: bool = ed.tool == MapEditor.Tool.AREA and World.get_tile_v(under) == before and ed.strokes == s0 + 2
	# Область пальцем (#1524): убрал палец — рамка осталась и ждёт; тап по «Залить» на плашке над
	# ней — залилась.
	var r0: Vector2i = g + Vector2i(-4, 2)
	_finger(0, _at(r0), true)
	await _frames(5)
	_finger_move(0, _at(r0 + Vector2i(5, 2)))
	await _frames(2)
	var framed: bool = ed._area_on and _tiles_in(Rect2i(r0, Vector2i(6, 3)), IDs.T.CRYSTAL_BLOCK) == 0
	_finger(0, _at(r0 + Vector2i(5, 2)), false)
	await _frames(4)
	var waits: bool = ed.selection == Rect2i(r0, Vector2i(6, 3)) and _tiles_in(Rect2i(r0, Vector2i(6, 3)), IDs.T.CRYSTAL_BLOCK) == 0
	panel.queue_redraw()
	await _frames(2)
	var fill_at: Vector2 = panel.button_screen_rect("area_fill").get_center()
	_finger(1, fill_at, true)
	await _frames(1)
	_finger(1, fill_at, false)
	await _frames(4)
	var filled: int = _tiles_in(Rect2i(r0, Vector2i(6, 3)), IDs.T.CRYSTAL_BLOCK)
	# Рука: тап по рычагу — щёлкнул.
	var lc: Vector2i = g + Vector2i(5, -2)
	var lever: Lever = put_machine("Lever", lc, 0) as Lever
	ed.set_tool(MapEditor.Tool.HAND)
	_finger(0, _at(lc), true)
	await _frames(1)
	_finger(0, _at(lc), false)
	await _frames(5)
	ok("телефон: тап по кнопке панели мир не рисует; рамка области ждёт, «Залить» на плашке заливает; рука по тапу щёлкает рычаг",
			pressed and framed and waits and filled == 18 and lever.on,
			"кнопка %s, рамка %s, ждёт %s, залито %d, рычаг %s" % [str(pressed), str(framed), str(waits), filled, str(lever.on)])
	# Два пальца: карта едет за ними и меняет масштаб — и ничего не рисуется.
	ed.set_tool(MapEditor.Tool.BRUSH)
	_view(g)
	await _frames(2)
	var s1: int = ed.strokes
	var blocks0: int = _tiles_in(Rect2i(g - Vector2i(10, 5), Vector2i(21, 11)), IDs.T.CRYSTAL_BLOCK)
	var p0: Vector2 = _at(g + Vector2i(-2, 4))
	var p1: Vector2 = p0 + Vector2(120.0, 0.0)
	var shift: Vector2 = Vector2(-50.0, 30.0)
	var cam0: Vector2 = ed.cam_pos
	_finger(0, p0, true)
	await _frames(1)
	_finger(1, p1, true)
	await _frames(2)
	_finger_move(0, p0 + shift)
	_finger_move(1, p1 + shift)
	await _frames(2)
	var pan: Vector2 = ed.cam_pos - cam0
	var center: Vector2 = (p0 + p1) * 0.5 + shift
	var held: Vector2 = ed.screen_to_world(center)
	_finger_move(0, center + Vector2(-90.0, 0.0))
	_finger_move(1, center + Vector2(90.0, 0.0))
	await _frames(2)
	var z: float = ed.zoom
	var slid: float = ed.screen_to_world(center).distance_to(held)
	_finger(0, center + Vector2(-90.0, 0.0), false)
	await _frames(3)
	_finger(1, center + Vector2(90.0, 0.0), false)
	await _frames(3)
	ok("телефон: два пальца двигают карту и меняют масштаб, точка между ними стоит; при этом ничего не рисуется",
			pan.distance_to(-shift / MapEditor.ZOOM_START) < 0.5 and absf(z - MapEditor.ZOOM_START * 1.5) < 0.01 and slid < 0.5
			and ed.strokes == s1 and _tiles_in(Rect2i(g - Vector2i(10, 5), Vector2i(21, 11)), IDs.T.CRYSTAL_BLOCK) == blocks0,
			"карта ушла на %s, масштаб %.2f, точка уехала на %.2f" % [str(pan), z, slid])
	# Второй палец лёг чуть позже первого: первый успел поставить блок — он не в счёт.
	_view(g)
	await _frames(2)
	var d: Vector2i = g + Vector2i(0, -4)
	var s2: int = ed.strokes
	_finger(0, _at(d), true)
	await _frames(6)
	var dabbed: bool = World.get_tile_v(d) == IDs.T.CRYSTAL_BLOCK
	_finger(1, _at(d) + Vector2(140.0, 0.0), true)
	await _frames(2)
	var gone: bool = World.get_tile_v(d) == IDs.T.AIR
	_finger(0, _at(d), false)
	_finger(1, _at(d) + Vector2(140.0, 0.0), false)
	await _frames(3)
	ok("телефон: второй палец лёг следом за первым — блок, который первый успел поставить, убран и в отмену не идёт",
			dabbed and gone and World.get_tile_v(d) == IDs.T.AIR and ed.strokes == s2, "поставил %s, убран %s" % [str(dabbed), str(gone)])
	# Схема под пальцем: палец её ведёт, а встаёт она, когда палец убран.
	g = _stage()
	for x in range(g.x - 9, g.x + 10):
		World.set_tile(x, g.y + 1, IDs.T.STEEL)
	await _frames(2)
	var book: SchemeBook = UI.schemes
	book.open(0)   # «Автодверь»
	await _frames(2)
	book.press("build")
	await _frames(3)
	var anchor: Vector2i = g + Vector2i(-2, 0)
	var m0: int = World.machines.size()
	_finger(0, _at(anchor), true)
	await _frames(8)
	var waited: bool = World.machines.size() == m0 and not ed.stamp.is_empty()
	_finger_move(0, _at(anchor + Vector2i(1, 0)))
	await _frames(2)
	_finger(0, _at(anchor + Vector2i(1, 0)), false)
	await _frames(4)
	ok("телефон: схема идёт за пальцем и встаёт, когда палец убран, — в клетку, где он был",
			waited and World.machines.size() == m0 + 2 and World.machines.get(anchor + Vector2i(1, 0)) is Ember,
			"пока палец лежал, построек %s; потом %d → %d" % ["не прибавилось" if waited else "прибавилось", m0, World.machines.size()])
	ed.stamp = {}
	_stage()
	tc.set_enabled(touch0)
	panel.collapsed = false
	_aim(org + Vector2i(1, 1))
	await _frames(3)


# ------------------------------------------------------------------ СОБЫТИЯ ЧЕРЕЗ ДВИЖОК
# Событие кладётся в очередь движка (Input.parse_input_event), как от настоящей мыши и
# клавиатуры: его видят все узлы игры по очереди, а кнопки и место курсора редактор читает
# из Input — тем же путём, что у игрока. Так ловится то, чего не видно при прямом вызове:
# кто-то съел событие раньше редактора или отозвался на него вместе с ним.

## Точка холста игры → точка окна: событие движка несёт место в окне, а не на холсте
## (в headless окно 64 × 64, холст растянут на него).
func _os_pos(pos: Vector2) -> Vector2:
	return get_viewport().get_final_transform() * pos


func _os_motion(pos: Vector2, mask: int = 0) -> void:
	var mm: InputEventMouseMotion = InputEventMouseMotion.new()
	mm.position = _os_pos(pos)
	mm.global_position = mm.position
	mm.button_mask = mask
	Input.parse_input_event(mm)


func _os_button(pos: Vector2, btn: int, down: bool) -> void:
	var mb: InputEventMouseButton = InputEventMouseButton.new()
	mb.position = _os_pos(pos)
	mb.global_position = mb.position
	mb.button_index = btn
	mb.pressed = down
	mb.factor = 1.0
	Input.parse_input_event(mb)


func _os_finger(index: int, pos: Vector2, down: bool) -> void:
	var st: InputEventScreenTouch = InputEventScreenTouch.new()
	st.index = index
	st.position = _os_pos(pos)
	st.pressed = down
	Input.parse_input_event(st)


func _os_finger_move(index: int, pos: Vector2, rel: Vector2) -> void:
	var sd: InputEventScreenDrag = InputEventScreenDrag.new()
	sd.index = index
	sd.position = _os_pos(pos)
	sd.relative = _os_pos(rel)
	Input.parse_input_event(sd)


func _os_key(code: int) -> void:
	for down in [true, false]:
		var k: InputEventKey = InputEventKey.new()
		k.keycode = code
		k.physical_keycode = code
		k.pressed = down
		Input.parse_input_event(k)


## Подождать n шагов физики после события, отданного движку. Очередь ввода движок разбирает раз в
## кадр, а на занятом компьютере в одном кадре несколько шагов физики подряд: шаги проходили раньше,
## чем редактор видел событие, и проверка падала через раз. Поэтому сначала — новый кадр.
func _os_frames(n: int = 3) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await _frames(n)



## Короткий щелчок: нажатие и отпускание пришли между двумя шагами физики (тачпад, просадка
## кадров). Редактор опрашивает кнопку раз в шаг — и раньше такой щелчок не видел вовсе.
func _tick_click(pos: Vector2, btn: int = MOUSE_BUTTON_LEFT) -> void:
	_os_motion(pos)
	await _os_frames(3)
	_os_button(pos, btn, true)
	_os_button(pos, btn, false)
	await _os_frames(6)


func _short_clicks() -> void:
	var g: Vector2i = _stage()
	await _os_frames(3)
	var a: Vector2i = g + Vector2i(-3, 1)
	ed.set_tool(MapEditor.Tool.BRUSH)
	ed.sizes[MapEditor.Tool.BRUSH] = 1
	ed.pick(EditorPalette.tile(IDs.T.CRYSTAL_BLOCK))
	var s0: int = ed.strokes
	await _tick_click(_at(a))
	var put: bool = World.get_tile_v(a) == IDs.T.CRYSTAL_BLOCK
	await _tick_click(_at(a), MOUSE_BUTTON_RIGHT)
	ok("короткий щелчок не теряется: левая кнопка поставила блок, правая стёрла — по одному разу",
			put and World.get_tile_v(a) == IDs.T.AIR and ed.strokes == s0 + 2, "мазков %d" % (ed.strokes - s0))
	var chest: Chest = put_machine("Chest", a, 0) as Chest
	await _tick_click(_at(a))
	var opened: bool = UI.panel.visible and UI.panel.chest == chest
	s0 = ed.strokes
	var cross: Rect2 = UI.panel._close_rect()
	await _tick_click(UI.panel.get_global_transform_with_canvas() * cross.get_center())
	ok("сундук открыли щелчком — «✕» в углу окна закрывает его щелчком, на карте ничего не встало",
			opened and cross.has_area() and not UI.panel.visible and ed.strokes == s0 and World.machines.get(a) == chest)
	if UI.panel.visible:
		UI.panel.close()
	remove_machine(a)


func _engine_events() -> void:
	var panel: EditorPanel = UI.editor
	var g: Vector2i = _stage()
	await _os_frames(3)
	ed.set_tool(MapEditor.Tool.BRUSH)
	ed.sizes[MapEditor.Tool.BRUSH] = 1
	ed.pick(EditorPalette.tile(IDs.T.CRYSTAL_BLOCK))
	var a: Vector2i = g + Vector2i(-3, 1)
	var b: Vector2i = g + Vector2i(3, 1)
	var s0: int = ed.strokes
	# Мышь: навёл — рамка кисти; нажал и повёл — мазок; правая кнопка стирает.
	_os_motion(_at(a))
	await _os_frames(3)
	var hovered: bool = ed.hover == a
	_os_button(_at(a), MOUSE_BUTTON_LEFT, true)
	await _os_frames(3)
	_os_motion(_at(b), MOUSE_BUTTON_MASK_LEFT)
	await _os_frames(3)
	_os_button(_at(b), MOUSE_BUTTON_LEFT, false)
	await _os_frames(3)
	var drawn: int = _tiles_in(Rect2i(a, Vector2i(7, 1)), IDs.T.CRYSTAL_BLOCK)
	var one: bool = ed.strokes == s0 + 1
	_os_button(_at(b), MOUSE_BUTTON_RIGHT, true)
	await _os_frames(3)
	_os_button(_at(b), MOUSE_BUTTON_RIGHT, false)
	await _os_frames(3)
	ok("мышь через движок: навёл — рамка кисти в клетке, левая кнопка ведёт мазок без пропусков, правая стирает",
			hovered and drawn == 7 and one and World.get_tile_v(b) == IDs.T.AIR and ed.strokes == s0 + 2,
			"рамка %s, в мазке %d клеток, мазков %d" % [str(hovered), drawn, ed.strokes - s0])
	# Колесо — масштаб редактора: вещи в лапе котика оно не листает, его камеру не трогает.
	var sel0: int = player.inv.selected
	var hero_zoom: Vector2 = player.camera.zoom
	var z0: float = ed.zoom_target
	_os_button(_at(g), MOUSE_BUTTON_WHEEL_UP, true)
	_os_button(_at(g), MOUSE_BUTTON_WHEEL_UP, false)
	await _os_frames(3)
	var z1: float = ed.zoom_target
	_os_button(_at(g), MOUSE_BUTTON_WHEEL_DOWN, true)
	_os_button(_at(g), MOUSE_BUTTON_WHEEL_DOWN, false)
	await _os_frames(3)
	# Нажатие по кнопке панели: инструмент сменился, мир под кнопкой цел.
	_view(g)
	await _os_frames(2)
	var bar: Vector2 = panel.button_screen_rect("tool%d" % MapEditor.Tool.HAND).get_center()
	var under: Vector2i = World.world_to_cell(ed.screen_to_world(bar))
	var before: int = World.get_tile_v(under)
	var s1: int = ed.strokes
	_os_motion(bar)
	await _os_frames(2)
	_os_button(bar, MOUSE_BUTTON_LEFT, true)
	await _os_frames(3)
	_os_button(bar, MOUSE_BUTTON_LEFT, false)
	await _os_frames(3)
	ok("колесо через движок — масштаб редактора: вещи котика не листаются, его камера стоит; клик по кнопке панели меняет инструмент и мир не трогает",
			is_equal_approx(z1, z0 * MapEditor.ZOOM_STEP) and is_equal_approx(ed.zoom_target, z0) and player.inv.selected == sel0
			and player.camera.zoom == hero_zoom and ed.tool == MapEditor.Tool.HAND and World.get_tile_v(under) == before
			and ed.strokes == s1, "масштаб %.2f → %.2f → %.2f, инструмент %d" % [z0, z1, ed.zoom_target, ed.tool])
	# Клавиши: X — ластик (берёт редактор), Tab — рюкзак (берёт игра); E в открытом рюкзаке
	# закрывает его и постройку под курсором не трогает; E без окон — «настроить».
	var lc: Vector2i = g + Vector2i(2, -2)
	var lever: Lever = put_machine("Lever", lc, 0) as Lever
	_os_motion(_at(lc))
	await _os_frames(3)
	_os_key(KEY_X)
	await _os_frames(3)
	var erasing: bool = ed.tool == MapEditor.Tool.ERASER
	_os_key(KEY_TAB)
	await _os_frames(3)
	var bag: bool = UI.panel.visible
	_os_key(KEY_E)
	await _os_frames(3)
	var closed: bool = not UI.panel.visible and not lever.on
	# E в окне глушит E у котика на время (UI._mute_e) — редактору это не мешает.
	_os_key(KEY_E)
	await _os_frames(3)
	var used: bool = lever.on
	_os_key(KEY_N)
	await _os_frames(3)
	var book: bool = UI.schemes.visible
	_os_key(KEY_ESCAPE)
	await _os_frames(3)
	ok("клавиши через движок: X — ластик, Tab — рюкзак; E закрывает рюкзак и рычаг под курсором не трогает, E без окон — щёлкает; N — тетрадь, Esc её закрывает",
			erasing and bag and closed and used and book and not UI.schemes.visible and not UI.pause.visible and ed.active,
			"ластик %s, рюкзак %s, закрыт %s, рычаг %s, тетрадь %s" % [str(erasing), str(bag), str(closed), str(used), str(book)])
	remove_machine(lc)
	# Палец через движок: вместе с касанием движок шлёт «мышь» (emulate_mouse_from_touch) —
	# редактор её за мышь не считает: тап ставит один блок, и рамка кисти не остаётся висеть.
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	var touch0: bool = tc.enabled
	tc.set_enabled(true)
	g = _stage()
	ed.set_tool(MapEditor.Tool.BRUSH)
	await _os_frames(3)
	var s2: int = ed.strokes
	var t: Vector2i = g + Vector2i(-2, -1)
	_os_finger(0, _at(t), true)
	await _os_frames(1)
	_os_finger(0, _at(t), false)
	await _os_frames(6)
	var tapped: bool = World.get_tile_v(t) == IDs.T.CRYSTAL_BLOCK and ed.strokes == s2 + 1
	var calm: bool = ed.hover == MapEditor.NO_CELL and not ed._mouse_real
	var d0: Vector2i = g + Vector2i(-2, 2)
	_os_finger(0, _at(d0), true)
	await _os_frames(5)
	for i in range(1, 5):
		_os_finger_move(0, _at(d0 + Vector2i(i, 0)), Vector2(World.TILE * ed.zoom, 0.0))
		await _os_frames(1)
	_os_finger(0, _at(d0 + Vector2i(4, 0)), false)
	await _os_frames(6)
	var line_n: int = _tiles_in(Rect2i(d0, Vector2i(5, 1)), IDs.T.CRYSTAL_BLOCK)
	ok("палец через движок: тап ставит один блок, палец ведёт мазок; «мышь», которую движок шлёт вместе с касанием, второй раз не рисует",
			tapped and calm and line_n == 5 and ed.strokes == s2 + 2 and ed.hover == MapEditor.NO_CELL
			and _tiles_in(Rect2i(g - Vector2i(10, 5), Vector2i(21, 11)), IDs.T.CRYSTAL_BLOCK) == 6,
			"тап %s, после тапа спокойно %s, в мазке %d, мазков %d, блоков на площадке %d" % [str(tapped), str(calm), line_n,
			ed.strokes - s2, _tiles_in(Rect2i(g - Vector2i(10, 5), Vector2i(21, 11)), IDs.T.CRYSTAL_BLOCK)])
	tc.set_enabled(touch0)
	ed.set_tool(MapEditor.Tool.BRUSH)
	# Курсор движка — туда, где он лежит у всех прочих сценариев: в угол окна.
	var home: InputEventMouseMotion = InputEventMouseMotion.new()
	Input.parse_input_event(home)
	await _os_frames(2)
	_stage()
	_aim(org + Vector2i(1, 1))
	await _os_frames(3)


# ------------------------------------------------------------------ «ПРОЙТИСЬ КОТИКОМ»

func _cat() -> void:
	var c: Vector2i = _spot()
	ed.jump_to(_center(c + Vector2i(0, -1)))
	await _frames(3)
	# Плитка под серединой экрана: котика на карте нет — она не нажата.
	var plate: PressurePlate = put_machine("Plate", c, 0) as PressurePlate
	await wait(0.3)
	var pressed_edit: bool = plate.on
	ed.set_cat(true)
	await wait(0.5)
	var at: Vector2 = player.global_position
	ok("«пройтись котиком»: котик стоит там, куда смотрела камера, виден, камера снова его, HUD на месте",
			not ed.active and ed.cat_mode and not Game.editing and Game.creative and player.visible and not player.editing
			and at.distance_to(_center(c)) < 48.0 and get_viewport().get_camera_2d() == player.camera
			and UI.hud.visible and not UI.editor.visible and MapEditor.waiting(),
			"котик %s, площадка %s" % [str(at), str(_center(c))])
	stand_at_cell(c)
	await wait(0.4)
	var pressed_cat: bool = plate.on
	ok("плитку под камерой редактора никто не нажимал; встал на неё котик — нажата", not pressed_edit and pressed_cat,
			"в редакторе %s, с котиком %s" % [str(pressed_edit), str(pressed_cat)])
	# Мастерская с котиком — прежняя: полёт есть; кнопка «редактор» на HUD возвращает редактор.
	player.set_flying(true)
	await wait(0.2)
	var flew: bool = player.flying
	var edit_r: Rect2 = UI.hud.layout_rect("edit")
	var clock_r: Rect2 = UI.hud.layout_rect("clock")
	ok("у котика в мастерской всё как раньше — он летает; на HUD рядом с часами кнопка «редактор»",
			flew and edit_r.has_area() and clock_r.has_area() and not edit_r.intersects(clock_r)
			and UI.hud.covers_screen(edit_r.get_center() * UI.ui_scale))
	UI.hud._on_edit()
	await wait(0.4)
	ok("кнопка «редактор» возвращает редактор: котика на карте нет, полёт сложен", ed.active and not ed.cat_mode
			and not player.visible and not player.flying and player.global_position.y < 0.0 and not MapEditor.waiting()
			and not UI.hud.layout_rect("edit").has_area())
	# Котик мог копать и строить мимо редактора: после прогулки карта считается изменённой.
	var w0: int = Save.writes
	var walked: bool = ed.unsaved()
	ok("после прогулки котика редактор считает карту изменённой: автосохранение её запишет",
			walked and ed.autosave() and Save.writes == w0 + 1 and not ed.unsaved())
	# Телефон: у котика на месте «импульса» — круглая кнопка «редактор». Тап по ней — настоящим
	# касанием через движок: редактор открывается, а сам этот палец в нём ничего не рисует.
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	var touch0: bool = tc.enabled
	ed.test_input = {}
	ed.set_cat(true)
	tc.set_enabled(true)
	await wait(0.4)
	var round_btn: bool = tc._shown("edit", false) and not tc._shown("q", false) and tc.btn_center.has("edit")
	var at_btn: Vector2 = tc.btn_center.get("edit", Vector2.ZERO)
	var s0: int = ed.strokes
	touch_event(0, at_btn, true)
	await _frames(4)
	var opened: bool = ed.active and not ed.cat_mode
	touch_event(0, at_btn, false)
	await wait(0.3)
	ok("телефон: у котика мастерской на месте «импульса» — кнопка «редактор»; тап возвращает редактор, кнопок котика в нём нет, тот же палец ничего не рисует",
			round_btn and opened and ed.active and not tc._active() and ed.strokes == s0 and ed._fingers.is_empty()
			and ed.hover == MapEditor.NO_CELL, "кнопка %s, редактор %s, мазков %d" % [str(round_btn), str(opened), ed.strokes - s0])
	tc.set_enabled(touch0)
	_aim(c + Vector2i(0, -1))
	await _frames(2)
	remove_machine(c)


# ------------------------------------------------------------------ «ИГРАТЬ»

func _play() -> void:
	var mark: Vector2i = org + Vector2i(40, 2)
	var view: Vector2 = ed.cam_pos
	var title: String = ed.play()
	await wait(0.5)
	var feet: Vector2i = World.world_to_cell(player.global_position + Vector2(0.0, Player.SIZE.y * 0.5 + 2.0))
	ok("«Играть»: обычная игра на карте — котик в лагере на земле, виден, камера его, рюкзак стартовый",
			title == Creative.MAP_TITLE and not Game.creative and not Game.editing and not ed.active and player.visible
			and player.global_position.distance_to(World.spawn_point) < 16.0 * World.TILE
			and get_viewport().get_camera_2d() == player.camera and UI.hud.visible and not UI.editor.visible
			and player.inv.count_of(IDs.I.LOG) == Balance.STARTER_LOG and Game.day_number == 1,
			"«%s», котик %s, под ногами %d; %s" % [title, str(player.global_position), World.get_tile_v(feet), Save.last_error])
	ok("карта та же: блок, нарисованный в редакторе, на месте; это проба — её ещё не записывали",
			World.get_tile_v(mark) == IDs.T.CRYSTAL_BLOCK and Creative.can_return() and Creative.is_trial()
			and Save.exists(Save.title_slot(title)))
	UI.pause.refresh()
	ok("пауза игры на карте: рядом с «Продолжить» — «В редактор», строка говорит, что проба не записана",
			UI.pause.editor_button.visible and UI.pause.editor_button.get_parent() == UI.pause.continue_button.get_parent()
			and UI.pause.hint_label.text.contains("Проба карты"), UI.pause.hint_label.text)
	# В игре копнули и вернулись в редактор: мастерская — как была, пробы не осталось.
	World.set_tile(mark.x, mark.y, IDs.T.AIR)
	var back: bool = UI.pause.back_to_editor()
	await wait(0.5)
	ok("«В редактор» из пробы: мастерская такая, какой была перед «Играть», камера там же; пробы в «Загрузить» нет",
			back and Game.creative and ed.active and World.get_tile_v(mark) == IDs.T.CRYSTAL_BLOCK
			and ed.cam_pos.distance_to(view) < 1.0 and Save.slot == Creative.slot(WORKSHOP)
			and Save.title == Creative.title(WORKSHOP) and not Save.exists(Save.title_slot(title))
			and not Creative.can_return(), "%s; слот %s" % [Save.last_error, Save.slot])
	# Записанная игра остаётся: «Играть», сохранили, вернулись — «Моя карта» в списке, обычная игра.
	title = ed.play()
	await wait(0.4)
	var saved: bool = UI.quick_save()
	var kept_trial: bool = Creative.is_trial()
	UI.pause.refresh()
	var hint: String = UI.pause.hint_label.text
	back = UI.pause.back_to_editor()
	await wait(0.5)
	var info: Dictionary = Save.slot_info(Save.title_slot(title))
	ok("записанная игра остаётся: после «В редактор» «Моя карта» лежит в «Загрузить» обычной игрой, а на экране снова редактор",
			saved and not kept_trial and not hint.contains("Проба карты") and back and ed.active and Game.creative
			and bool(info.get("ok", false)) and not bool(info.get("creative", true)) and note_has("Игра осталась"),
			"%s" % str(info))
	# Пауза в редакторе: «Играть на этой карте» ведёт туда же — котик встаёт в лагере.
	UI.pause.refresh()
	var shown: bool = UI.pause.play_map_button.visible and not UI.pause.editor_button.visible
	var went: bool = UI.pause.play_map()
	await wait(0.4)
	ok("пауза редактора: «Играть на этой карте» — обычная игра, котик в лагере, а не там, где висел",
			shown and went and not Game.creative and player.visible and player.global_position.y > 0.0
			and player.global_position.distance_to(World.spawn_point) < 16.0 * World.TILE and Save.title == "%s 2" % Creative.MAP_TITLE,
			"«%s», котик %s" % [Save.title, str(player.global_position)])
	Creative.back_to_editor()
	await wait(0.3)
	# «Играть» у слота мастерской в меню: сессия с пометкой play. main.gd загрузил мастерскую
	# (редактор её ещё не открыл — он просыпается в первом кадре) и сразу начинает игру.
	ed.close()
	await wait(0.2)
	var as_loaded: bool = Game.creative and not ed.active and player.visible
	ed.wanted = true
	Net.session["play"] = true
	scene._editor_start()
	await wait(0.4)
	ok("«Играть» из меню: после загрузки мастерской — сразу обычная игра, редактор не открывался, котик в лагере; пометка снята",
			as_loaded and not Game.creative and not Game.editing and not ed.active and player.visible
			and player.global_position.distance_to(World.spawn_point) < 16.0 * World.TILE and not Net.session.has("play")
			and Creative.can_return() and note_has("Обычная игра на твоей карте"),
			"«%s», котик %s" % [Save.title, str(player.global_position)])
	back = UI.pause.back_to_editor()
	await wait(0.4)
	ok("из игры, начатой в меню, «В редактор» возвращает мастерскую: редактор открыт, блок на месте",
			back and Game.creative and ed.active and World.get_tile_v(mark) == IDs.T.CRYSTAL_BLOCK
			and Save.slot == Creative.slot(WORKSHOP), "слот %s" % Save.slot)
