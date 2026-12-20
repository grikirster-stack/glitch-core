extends ScenarioBase
## Область редактора мастерской (#1524). Владелец: «в мастерской непонятно, как пользоваться
## областью: по идее выбранную область можно очистить или залить чем-то, но ни то ни то не
## работает». Раньше рамка заливалась сразу, а с постройкой в палитре молча ничего не делала.
##  * протянул рамку мышью — она остаётся на карте и ничего не меняет; над ней плашка «Залить»,
##    «Очистить», «✕» — по середине рамки и в пределах экрана;
##  * «Залить» — выбранным блоком; сменил блок — «Залить» ещё раз перекрашивает; рамка остаётся;
##  * «Очистить» снимает блоки, постройку и обшивку;
##  * Enter — залить, Delete — очистить, Esc — снять рамку (плашки больше нет);
##  * правой кнопкой мыши — как раньше: рамка и сразу очистка;
##  * в палитре постройка — «Залить» ставит её в каждую свободную клетку рамки (#1659); «старт» —
##    «Залить» тусклая, нажатие объясняет почему, ничего не залито;
##  * новая рамка заменяет прежнюю, другой инструмент снимает рамку.

const WORKSHOP: int = 3
const LMB: int = MOUSE_BUTTON_LEFT
const RMB: int = MOUSE_BUTTON_RIGHT

var ed: MapEditor = null
var panel: EditorPanel = null
var org: Vector2i = Vector2i.ZERO
var _slot0: String = ""
var _title0: String = ""
## Каким редактор был до сценария: следующий сценарий (creative_editor) ждёт его нетронутым —
## счёт мазков, быстрый ряд, отмена.
var _kept: Dictionary = {}


func run() -> void:
	player.invuln = 1.0e9
	clear_input()
	_slot0 = Save.slot
	_title0 = Save.title
	ed = scene.get("map_editor")
	# В общем прогоне CI сцену до этого сценария мог пересобрать другой (редактора в ней тогда нет
	# в поле сцены): берём живой редактор, а нет его — ставим свой на время сценария.
	if (ed == null or not is_instance_valid(ed)) and MapEditor.instance != null and is_instance_valid(MapEditor.instance):
		ed = MapEditor.instance
	var made: bool = false
	var instance0: MapEditor = MapEditor.instance
	if ed == null or not is_instance_valid(ed):
		ed = MapEditor.new()
		scene.add_child(ed)
		made = true
		await wait(0.1)
	ok("узел редактора есть", ed != null and is_instance_valid(ed))
	if ed == null:
		finish()
		return
	Save.delete_world(Creative.slot(WORKSHOP))
	_kept = {"strokes": ed.strokes, "painted": ed.painted, "quick": ed.quick.duplicate(true), "quick_sel": ed.quick_sel,
			"tool": ed.tool, "sizes": ed.sizes.duplicate(), "undo": ed._undo.duplicate(true), "redo": ed._redo.duplicate(true)}
	Game.creative = true
	Save.slot = Creative.slot(WORKSHOP)
	Save.title = Creative.title(WORKSHOP)
	stand_in_corridor(4)
	await wait(0.3)
	ed.open()
	await wait(0.3)
	panel = UI.editor
	_ground()
	await _mouse_frame()
	await _buttons()
	await _key_actions()
	await _right_button()
	await _machine_brush()
	await _replace_and_tool()
	ed.test_input = {}
	ed.area_drop()
	ed.close()
	ed.strokes = int(_kept["strokes"])
	ed.painted = int(_kept["painted"])
	ed.quick = _kept["quick"]
	ed.quick_sel = int(_kept["quick_sel"])
	ed.tool = int(_kept["tool"])
	ed.sizes.assign(_kept["sizes"])
	ed._undo = _kept["undo"]
	ed._redo = _kept["redo"]
	if made:
		ed.get_parent().remove_child(ed)
		ed.queue_free()
		MapEditor.instance = instance0 if instance0 != null and is_instance_valid(instance0) else null
	Game.creative = false
	Save.slot = _slot0
	Save.title = _title0
	Save.delete_world(Creative.slot(WORKSHOP))
	clear_input()
	finish()


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Площадка: воздух вдали от лагеря и Мурграда, камера над ней.
func _ground() -> void:
	var x0: int = clampi(World.beacon_cell.x + 70, 24, World.W - 60)
	var vc: Vector2i = World.village_cell
	if vc.x >= 0 and absi(x0 + 15 - vc.x) < World.VILLAGE_HALF + 20:
		x0 = clampi(World.beacon_cell.x - 110, 24, World.W - 60)
	org = Vector2i(x0, maxi(10, World.surface[x0] - 24))
	var box: Rect2i = Rect2i(org - Vector2i(4, 4), Vector2i(34, 20))
	for m in World.machines.keys():
		if box.has_point(m):
			remove_machine(m)
	clear_box(box.position, box.size.x, box.size.y)
	for p in World.plants:
		if is_instance_valid(p) and box.grow(4).has_point(World.world_to_cell((p as Plant).global_position)):
			(p as Plant).alive = false
	ed.set_tool(MapEditor.Tool.AREA)
	ed.zoom_target = MapEditor.ZOOM_START
	ed.zoom = MapEditor.ZOOM_START
	ed.jump_to(World.cell_to_world(org + Vector2i(12, 6)))


func _frames(n: int = 3) -> void:
	for _i in n:
		await get_tree().physics_frame


func _aim(c: Vector2i, lmb: bool = false, rmb: bool = false) -> void:
	ed.test_input = {"mouse": World.cell_to_world(c), "buttons": {LMB: lmb, RMB: rmb}}


## Протянуть рамку кнопкой btn от клетки a до клетки b и отпустить.
func _drag(a: Vector2i, b: Vector2i, btn: int = LMB) -> void:
	_aim(a)
	await _frames(2)
	_aim(a, btn == LMB, btn == RMB)
	await _frames(2)
	_aim(b, btn == LMB, btn == RMB)
	await _frames(2)
	_aim(b)
	await _frames(3)


## Нажать кнопку плашки мышью: указатель — в её середину на экране, клик.
func _tap_bar(id: String) -> bool:
	panel.queue_redraw()
	await _frames(1)
	var r: Rect2 = panel.button_screen_rect(id)
	if not r.has_area():
		return false
	var at: Vector2 = r.get_center()
	ed.test_input = {"mouse": ed.screen_to_world(at), "screen": at, "buttons": {LMB: false}}
	await _frames(2)
	ed.test_input = {"mouse": ed.screen_to_world(at), "screen": at, "buttons": {LMB: true}}
	await _frames(2)
	ed.test_input = {"mouse": ed.screen_to_world(at), "screen": at, "buttons": {LMB: false}}
	await _frames(2)
	return true


func _press_key(code: int) -> void:
	var k: InputEventKey = InputEventKey.new()
	k.keycode = code
	k.pressed = true
	ed._input(k)


func _count(r: Rect2i, tid: int) -> int:
	var n: int = 0
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if World.get_tile(x, y) == tid:
				n += 1
	return n


func _bar_shown() -> bool:
	return panel.button_screen_rect("area_fill").has_area() and panel.button_screen_rect("area_clear").has_area() \
			and panel.button_screen_rect("area_drop").has_area()


# ------------------------------------------------------------------ ПРОВЕРКИ

func _mouse_frame() -> void:
	ed.pick(EditorPalette.tile(IDs.T.GLASS))
	var a: Vector2i = org + Vector2i(6, 6)
	var b: Vector2i = a + Vector2i(5, 3)
	await _drag(b, a)   # от правого нижнего угла к левому верхнему — тоже рамка
	var r: Rect2i = Rect2i(a, Vector2i(6, 4))
	ok("протянул рамку — она осталась на карте и ничего не залила", ed.selection == r and _count(r, IDs.T.GLASS) == 0,
			"рамка %s, стекла %d" % [str(ed.selection), _count(r, IDs.T.GLASS)])
	panel.queue_redraw()
	await _frames(2)
	var sel: Rect2 = ed.selection_screen_rect()
	var fill_r: Rect2 = panel.button_screen_rect("area_fill")
	var drop_r: Rect2 = panel.button_screen_rect("area_drop")
	var screen: Rect2 = Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size)
	var bar: Rect2 = fill_r.merge(drop_r)
	ok("над рамкой — плашка «Залить», «Очистить», «✕»: по середине рамки, над ней и в пределах экрана", _bar_shown()
			and bar.end.y <= sel.position.y + 1.0 and absf(bar.get_center().x - sel.get_center().x) < 2.0
			and screen.encloses(bar) and panel.covers(fill_r.get_center()),
			"рамка %s, плашка %s" % [str(sel), str(bar)])


func _buttons() -> void:
	var r: Rect2i = ed.selection
	var pressed: bool = await _tap_bar("area_fill")
	var glass: int = _count(r, IDs.T.GLASS)
	ed.pick(EditorPalette.tile(IDs.T.CRYSTAL_BLOCK))
	await _tap_bar("area_fill")
	var crystal: int = _count(r, IDs.T.CRYSTAL_BLOCK)
	ok("«Залить» — выбранным блоком; сменил блок — «Залить» перекрашивает; рамка остаётся",
			pressed and glass == 24 and crystal == 24 and _count(r, IDs.T.GLASS) == 0 and ed.selection == r,
			"стекла %d, кристалла %d, рамка %s" % [glass, crystal, str(ed.selection)])
	put_machine("Lever", r.position + Vector2i(2, 0), 0)
	World.set_sheath(r.position + Vector2i(4, 1), World.SHEATH_BACK)
	await _tap_bar("area_clear")
	ok("«Очистить» снимает блоки, постройку и обшивку; рамка остаётся", _count(r, IDs.T.CRYSTAL_BLOCK) == 0
			and not World.machines.has(r.position + Vector2i(2, 0)) and World.sheath_at(r.position + Vector2i(4, 1)) == World.SHEATH_NONE
			and ed.selection == r, "кристалла %d" % _count(r, IDs.T.CRYSTAL_BLOCK))
	await _tap_bar("area_drop")
	panel.queue_redraw()
	await _frames(2)
	ok("«✕» снимает рамку — плашки больше нет", not ed.selection.has_area() and not _bar_shown())


func _key_actions() -> void:
	ed.pick(EditorPalette.tile(IDs.T.STONE))
	var a: Vector2i = org + Vector2i(2, 2)
	var b: Vector2i = a + Vector2i(3, 1)
	await _drag(a, b)
	var r: Rect2i = Rect2i(a, Vector2i(4, 2))
	_press_key(KEY_ENTER)
	var filled: int = _count(r, IDs.T.STONE)
	_press_key(KEY_DELETE)
	var cleared: int = _count(r, IDs.T.STONE)
	_press_key(KEY_ESCAPE)
	panel.queue_redraw()
	await _frames(2)
	ok("клавиши: Enter — залить, Delete — очистить, Esc — снять рамку", filled == 8 and cleared == 0
			and not ed.selection.has_area() and not _bar_shown(), "залито %d, осталось %d" % [filled, cleared])


func _right_button() -> void:
	var a: Vector2i = org + Vector2i(14, 2)
	var r: Rect2i = Rect2i(a, Vector2i(3, 3))
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			World.set_tile(x, y, IDs.T.DIRT)
	await _drag(a, a + Vector2i(2, 2), RMB)
	ok("правой кнопкой мыши — как раньше: рамка и сразу очистка", _count(r, IDs.T.DIRT) == 0 and ed.selection == r,
			"земли %d" % _count(r, IDs.T.DIRT))
	_press_key(KEY_ESCAPE)


func _machine_brush() -> void:
	# Постройка (#1659): «Залить» яркая и ставит сундук в каждую свободную клетку рамки.
	ed.pick(EditorPalette.item(IDs.I.CHEST))
	var a: Vector2i = org + Vector2i(20, 6)
	await _drag(a, a + Vector2i(2, 1))
	panel.queue_redraw()
	await _frames(2)
	var lit: bool = not panel._is_off("area_fill")
	await _tap_bar("area_fill")
	var chests: int = 0
	for y in range(ed.selection.position.y, ed.selection.end.y):
		for x in range(ed.selection.position.x, ed.selection.end.x):
			if World.machines.get(Vector2i(x, y)) is Chest:
				chests += 1
	ok("в палитре постройка — «Залить» яркая и ставит её в каждую свободную клетку рамки", lit and chests == 6,
			"сундуков %d" % chests)
	await _tap_bar("area_clear")
	# «Старт» на карте один: «Залить» тусклая и при нажатии говорит почему.
	ed.pick(EditorPalette.start())
	panel.queue_redraw()
	await _frames(2)
	var dim: bool = panel._is_off("area_fill")
	ed.last_deny = ""
	await _tap_bar("area_fill")
	ok("в палитре «старт» — «Залить» тусклая, нажатие объясняет почему; ничего не поставлено", dim
			and ed.last_deny.contains("Старт на карте один") and not World.machines.has(a) and World.start_cell != a, ed.last_deny)
	ed.pick(EditorPalette.tile(IDs.T.GLASS))
	panel.queue_redraw()
	await _frames(2)
	ok("выбран блок — «Залить» снова яркая", not panel._is_off("area_fill"))


func _replace_and_tool() -> void:
	var first: Rect2i = ed.selection
	var a: Vector2i = org + Vector2i(4, 9)
	await _drag(a, a + Vector2i(1, 1))
	var second: Rect2i = ed.selection
	ed.set_tool(MapEditor.Tool.BRUSH)
	panel.queue_redraw()
	await _frames(2)
	ok("новая рамка заменяет прежнюю; другой инструмент снимает рамку", first.has_area() and second == Rect2i(a, Vector2i(2, 2))
			and second != first and not ed.selection.has_area() and not _bar_shown())
