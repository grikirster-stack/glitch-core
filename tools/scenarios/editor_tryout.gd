extends ScenarioBase
## Мастерская: разложить вещи по сундукам, посадить работников, испытать схему — не выходя из
## редактора (#1526). Владелец: «в мастерской нет возможности в сундуки раскладывать вещи, и интересно
## испытывать схемы на световой логике и роботов», «как в мастерской расставить котов-работников?».
##  * сундук открывает не только «Рука», но и клик кистью (сундук не повернуть — раньше клик кистью по
##    нему ничего не делал); блок поверх сундука не встаёт; у курсора подпись «открыть: разложи вещи»;
##  * список вещей в мастерской — каталог: вещь из него берут даром и кладут в сундук;
##  * схема на лучах работает прямо в редакторе: клик кистью по рычагу — луч огонька пошёл дальше,
##    ещё клик — погас; котик при этом на карту не вернулся;
##  * робот: «Рука» открывает окно пульта заводного котика (пульт поворотный — клик кистью его
##    поворачивает); лента «шаг, шаг» — заводной котик проходит две клетки, пока открыт редактор;
##  * в палитре, в «Хозяйстве», последней — кисть «Котик-работник»: имя, значок, живёт в быстром ряду;
##  * клик этой кистью по корзине — на ней работник хозяина мастерской, место взялось за дело; подпись
##    у курсора «посадить работника» сменилась на «отпустить работника»; ещё клик — место свободно;
##  * мимо рабочего места кисть работника не сажает и говорит, куда его сажают.

const WORKSHOP: int = 3
const LMB: int = MOUSE_BUTTON_LEFT
const RMB: int = MOUSE_BUTTON_RIGHT

var ed: MapEditor = null
var org: Vector2i = Vector2i.ZERO
var _slot0: String = ""
var _title0: String = ""
## Каким редактор был до сценария: следующий сценарий ждёт его нетронутым.
var _kept: Dictionary = {}


func run() -> void:
	player.invuln = 1.0e9
	clear_input()
	_slot0 = Save.slot
	_title0 = Save.title
	ed = scene.get("map_editor")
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
	_ground()
	_palette()
	await _chest()
	await _circuit()
	await _robot()
	await _worker()
	ed.test_input = {}
	if UI.panel.visible:
		UI.panel.close()
	for dx in range(0, 24):
		for dy in [5, 9]:
			if World.machines.has(org + Vector2i(dx, dy)):
				remove_machine(org + Vector2i(dx, dy))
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

## Площадка: воздух вдали от лагеря и Мурграда, два стальных пола — для построек; камера над ней.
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
	for dx in range(-2, 26):
		World.set_tile(org.x + dx, org.y + 6, IDs.T.STEEL)
		World.set_tile(org.x + dx, org.y + 10, IDs.T.STEEL)
	ed.set_tool(MapEditor.Tool.BRUSH)
	ed.sizes[MapEditor.Tool.BRUSH] = 1
	ed.zoom_target = MapEditor.ZOOM_START
	ed.zoom = MapEditor.ZOOM_START
	ed.jump_to(World.cell_to_world(org + Vector2i(12, 6)))


func _frames(n: int = 3) -> void:
	for _i in n:
		await get_tree().physics_frame


func _aim(c: Vector2i, lmb: bool = false, rmb: bool = false) -> void:
	ed.test_input = {"mouse": World.cell_to_world(c), "buttons": {LMB: lmb, RMB: rmb}}


## Клик левой кнопкой по клетке c: нажал, отпустил.
func _click(c: Vector2i) -> void:
	_aim(c)
	await _frames(2)
	_aim(c, true)
	await _frames(2)
	_aim(c)
	await _frames(3)


func _settle() -> void:
	World.beams.mark_dirty()
	await wait(0.15)


# ------------------------------------------------------------------ ПРОВЕРКИ

func _palette() -> void:
	var farm: String = "%s%d" % [EditorPalette.TAB_CAT, CraftCats.FARM]
	var list: Array = EditorPalette.brushes(farm)
	var b: Dictionary = EditorPalette.worker()
	ok("в палитре, в «Хозяйстве», последней — кисть «Котик-работник»: имя и значок есть",
			not list.is_empty() and EditorPalette.is_worker(list[list.size() - 1]) and EditorPalette.valid(b)
			and EditorPalette.name_of(b) == "Котик-работник" and EditorPalette.icon_of(b) != null
			and EditorPalette.tab_of(b) == farm, "«%s», вкладка «%s»" % [EditorPalette.name_of(b), EditorPalette.tab_of(b)])
	ok("кисть «Котик-работник» живёт в быстром ряду и в сохранении редактора — и это не блок «старт»",
			EditorPalette.same(EditorPalette.from_pair(EditorPalette.to_pair(b)), b) and not EditorPalette.is_start(b)
			and not EditorPalette.same(b, EditorPalette.start()))


func _chest() -> void:
	var c: Vector2i = org + Vector2i(2, 5)
	var chest: Chest = put_machine("Chest", c, 0) as Chest
	ed.set_tool(MapEditor.Tool.BRUSH)
	ed.pick(EditorPalette.tile(IDs.T.STONE))
	_aim(c)
	await _frames(2)
	ok("у курсора над сундуком — подпись «открыть: разложи вещи», и кистью, и рукой", chest != null
			and ed.click_word(c) == "открыть: разложи вещи", "«%s»" % ed.click_word(c))
	var strokes0: int = ed.strokes
	await _click(c)
	var opened: bool = UI.panel.visible and UI.panel.chest == chest
	ok("клик кистью по сундуку открывает его окно; блок поверх сундука не встал, мазка нет", opened
			and World.machines.get(c) == chest and World.get_tile_v(c) == IDs.T.AIR and ed.strokes == strokes0,
			"окно %s, мазков %d" % [str(opened), ed.strokes - strokes0])
	# В мастерской список окна — каталог: вещь берётся даром и кладётся в сундук.
	var listed: bool = false
	for row in Creative.catalog():
		if int(row["out"]) == IDs.I.APPLE:
			listed = true
	var before: int = chest_count(chest, IDs.I.APPLE)
	player.inv.add(IDs.I.APPLE, 3)
	var left: int = chest.receive_item(IDs.I.APPLE, 3)
	player.inv.remove_id(IDs.I.APPLE, 3)
	ok("список вещей в мастерской — каталог (яблоко в нём есть, даром); яблоки легли в сундук", listed and left == 0
			and chest_count(chest, IDs.I.APPLE) == before + 3, "в сундуке %d" % chest_count(chest, IDs.I.APPLE))
	UI.panel.close()
	await _frames(4)
	ok("окно закрыли — котик снова над миром, редактор открыт", not UI.panel.visible and ed.active
			and player.global_position.y < 0.0 and not player.visible)


## Огонёк светит в рычаг: клик кистью по рычагу включает его — луч идёт дальше, и всё это в редакторе.
func _circuit() -> void:
	var c: Vector2i = org + Vector2i(8, 5)
	var ember: Ember = put_machine("Ember", c, 0) as Ember
	ember.add_coal(1)
	var lever: Lever = put_machine("Lever", c + Vector2i(3, 0), 0) as Lever
	await _settle()
	var out: Vector2i = c + Vector2i(6, 0)
	ok("схема в редакторе: огонёк светит, выключенный рычаг луч не пускает", lever != null and not lever.on
			and World.beams.color_at(c + Vector2i(2, 0)) == Beams.R and World.beams.color_at(out) == 0,
			"до рычага %d, после %d" % [World.beams.color_at(c + Vector2i(2, 0)), World.beams.color_at(out)])
	ed.set_tool(MapEditor.Tool.BRUSH)
	ed.pick(EditorPalette.tile(IDs.T.STONE))
	await _click(c + Vector2i(3, 0))
	await _settle()
	ok("клик кистью по рычагу — щёлкнул, луч пошёл дальше: схему испытывают, не выходя из редактора",
			lever.on and World.beams.color_at(out) == Beams.R and ed.active and not player.visible
			and World.get_tile_v(c + Vector2i(3, 0)) == IDs.T.AIR, "рычаг %s, луч %d" % [str(lever.on), World.beams.color_at(out)])
	await _click(c + Vector2i(3, 0))
	await _settle()
	ok("ещё клик — рычаг выключен, луч погас", not lever.on and World.beams.color_at(out) == 0)
	remove_machine(c)
	remove_machine(c + Vector2i(3, 0))
	await _settle()


## Заводной котик: окно пульта открывает «Рука», а лента выполняется прямо в редакторе.
func _robot() -> void:
	var c: Vector2i = org + Vector2i(12, 9)
	var m: ClockworkConsole = put_machine("Clockwork", c, 0) as ClockworkConsole
	ok("пульт заводного котика поставлен, котик стоит рядом", m != null and m.where() == Vector2i(1, 0))
	if m == null:
		return
	ed.set_tool(MapEditor.Tool.HAND)
	await _click(c)
	var opened: bool = UI.clockwork != null and UI.clockwork.visible
	if opened:
		UI.clockwork.close()
	await _frames(4)
	ed.set_tool(MapEditor.Tool.BRUSH)
	ok("«Рука» по пульту открывает его окно — ленту набирают, не выходя из редактора", opened
			and m.where() == Vector2i(1, 0), "окно %s, котик %s" % [str(opened), str(m.where())])
	m.set_tape([ClockworkConsole.Cmd.STEP, ClockworkConsole.Cmd.STEP])
	var started: bool = m.run()
	await wait_until(func() -> bool: return m.state != ClockworkConsole.St.RUN, 6.0)
	ok("лента «шаг, шаг» выполнена в редакторе: заводной котик прошёл две клетки, котик-строитель над миром",
			started and m.state == ClockworkConsole.St.DONE and m.where() == Vector2i(3, 0) and ed.active
			and not player.visible, "состояние %d, котик %s" % [m.state, str(m.where())])
	remove_machine(c)


func _worker() -> void:
	var c: Vector2i = org + Vector2i(4, 9)
	var basket: Workplace = put_machine("Basket", c, 0) as Workplace
	ok("корзина — рабочее место, работника на ней нет", basket != null and basket.worker == 0)
	if basket == null:
		return
	ed.set_tool(MapEditor.Tool.BRUSH)
	ed.pick(EditorPalette.worker())
	_aim(c)
	await _frames(2)
	ok("кисть «Котик-работник» над корзиной: подпись «посадить работника»", ed.click_word(c) == "посадить работника",
			"«%s»" % ed.click_word(c))
	var world0: int = Workers.count_world()
	var dir0: int = basket.dir
	await _click(c)
	ok("клик — на корзине работник хозяина мастерской, место взялось за дело; корзину клик не повернул",
			basket.worker > 0 and basket.is_owner(player) and basket.state != Workplace.St.EMPTY
			and Workers.count_world() == world0 + 1 and basket.dir == dir0 and World.machines.get(c) == basket,
			"работник %d, состояние %d, в мире %d" % [basket.worker, basket.state, Workers.count_world()])
	ok("подпись у курсора сменилась на «отпустить работника»", ed.click_word(c) == "отпустить работника", "«%s»" % ed.click_word(c))
	await _click(c)
	ok("ещё клик — работник ушёл, место свободно", basket.worker == 0 and basket.state == Workplace.St.EMPTY
			and Workers.count_world() == world0, "работник %d" % basket.worker)
	# Мимо рабочего места: работника сажать некуда — кисть говорит, куда его сажают.
	ed.last_deny = ""
	var strokes0: int = ed.strokes
	await _click(c + Vector2i(4, -2))
	ok("в пустой клетке кисть работника не сажает и говорит, что его сажают на рабочее место",
			ed.last_deny.contains("рабочее место") and Workers.count_world() == world0 and not World.machines.has(c + Vector2i(4, -2)),
			"«%s»" % ed.last_deny)
	remove_machine(c)
	ed.pick(EditorPalette.tile(IDs.T.STONE))
	ed.strokes = strokes0
