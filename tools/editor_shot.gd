extends SceneTree
## Кадры редактора карты (docs/adr/0011-workshop.md, этап М5).
##  1. Редактор: панель инструментов, палитра «Руда», быстрый ряд, карта мира; на карте —
##     площадка из панелей, жила угля, посеянная сеятелем, и кисть 3 × 3 под курсором.
##  2. (--out-wide=) То же издалека: масштаб на пределе, видна вся глубина мира.
##  3. (--out-touch=) Телефон лёжа (холст 1600 × 720, интерфейс 250 %): палитра открыта.
##  4. (--out-tall=) Телефон стоя (холст 1280 × 2844): кнопки в два ряда, палитра свёрнута.
##  5. (--out-start=) Блок «старт»: флажок на площадке, палитра «Земля» с кистью «Старт»
##     (docs/img/shots/creative_start.png).
##  6. (--out-dna=) Деревья из редактора (#955): обычная яблоня и яблоня кистью «с твоей ДНК»
##     (нашивка строителя — сердечко), палитра «Растения» (docs/img/shots/editor_dna_trees.png).
##  7. (--out-area=) Рамка области ждёт действия (#1524): пунктир и плашка «Залить», «Очистить»,
##     «✕» над ней (docs/img/shots/editor_area.png).
##  8. (--out-tryout=) Сундуки, работники и схемы в редакторе (#1526): корзина с работником, сундук и
##     свободная корзина под кистью «Котик-работник» — у курсора «посадить работника»; палитра
##     «Хозяйство» (docs/img/shots/editor_tryout.png).
##  9. (--out-sketch-name=) Наброски (#1659): домик скопирован рамкой — окно «Как его назвать?», в
##     строке выделено «Набросок 1» (docs/img/shots/editor_sketch_name.png).
## 10. (--out-sketch=) Набросок «Домик» кистью: рядом с домиком — его копия у курсора, палитра
##     «Наброски» с кнопками «Имя» и «Удалить», у быстрого ряда — «⇆» (docs/img/shots/editor_sketches.png).
## Игра запущена так же, как из меню: сессией новой мастерской — она открывается редактором.
## Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --windowed --position -10000,-10000 \
##     --resolution 1280x720 --script res://tools/editor_shot.gd -- --seed=31337 \
##     [--out=res://…png] [--out-wide=res://…png] [--out-touch=res://…png] [--out-tall=res://…png]
##     [--out-start=res://…png] [--out-dna=res://…png]

const HARD_LIMIT: float = 60.0

var _elapsed: float = 0.0
var _seed: int = 31337
var _out: String = "res://docs/img/shots/creative_editor.png"
var _out_wide: String = ""
var _out_touch: String = ""
var _out_tall: String = ""
var _out_start: String = ""
var _out_dna: String = ""
var _out_area: String = ""
var _out_tryout: String = ""
var _out_sketch: String = ""
var _out_sketch_name: String = ""


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--out-wide="):
			_out_wide = a.substr(11)
		elif a.begins_with("--out-tryout="):
			_out_tryout = a.substr(13)
		elif a.begins_with("--out-sketch-name="):
			_out_sketch_name = a.substr(18)
		elif a.begins_with("--out-sketch="):
			_out_sketch = a.substr(13)
		elif a.begins_with("--out-touch="):
			_out_touch = a.substr(12)
		elif a.begins_with("--out-tall="):
			_out_tall = a.substr(11)
		elif a.begins_with("--out-start="):
			_out_start = a.substr(12)
		elif a.begins_with("--out-dna="):
			_out_dna = a.substr(10)
		elif a.begins_with("--out-area="):
			_out_area = a.substr(11)
		elif a.begins_with("--seed="):
			_seed = int(a.substr(7))
	if DisplayServer.get_name() == "headless":
		print("editor_shot: headless не рендерит — нужен прогон с окном за экраном")
		quit(1)
		return
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	root.position = Vector2i(-10000, -10000)
	_boot.call_deferred()


func _boot() -> void:
	var net: Node = root.get_node("Net")
	var session: Dictionary = load("res://scripts/core/creative.gd").session(1)
	session["seed"] = _seed
	net.set("session", session)
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	_run.call_deferred()


func _process(delta: float) -> bool:
	_elapsed += delta
	if _elapsed > HARD_LIMIT:
		push_error("editor_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	var world: Node = root.get_node("World")
	await _frames(40)
	var ed = current_scene.get("map_editor")
	if ed == null or not bool(ed.active) or not bool(game.get("editing")):
		push_error("editor_shot: редактор не открылся")
		quit(1)
		return
	game.call("set_clock", 2)   # день, часы стоят
	var hud: Node = ui.get("hud")
	hud.call("clear_notes")
	var panel = ui.get("editor")
	# Класс палитры — загрузкой: при сборке этого скрипта автозагрузок (DB, World) ещё нет.
	var pal: GDScript = load("res://scripts/core/editor_palette.gd")
	# Вид: правее лагеря, поверхность в середине кадра.
	var home: Vector2i = world.world_to_cell(ed.cam_pos)
	var x0: int = home.x + 14
	var ground: int = int(world.surface[x0])
	ed.jump_to(world.cell_to_world(Vector2i(x0 + 6, ground + 1)))
	await _frames(3)
	# Площадка из панелей с фонарями, на ней — сундук и рычаг с огоньком.
	ed.set_tool(0)
	ed.sizes[0] = 1
	ed.pick(pal.tile(IDs.T.ROOM_PANEL))
	var deck: int = ground - 6
	for x in range(x0 - 2, x0 + 9):
		ed.paint_tile(Vector2i(x, deck), IDs.T.ROOM_PANEL)
	for x in [x0, x0 + 6]:
		ed.paint_tile(Vector2i(x, deck), IDs.T.LIGHT_CRYSTAL)
	ed._finish_stroke()
	for e in [[IDs.I.CHEST, x0 + 1], [IDs.I.EMBER, x0 + 3], [IDs.I.LEVER, x0 + 5], [IDs.I.SIGNAL_LAMP, x0 + 7]]:
		ed.place_item(Vector2i(int(e[1]), deck - 1), int(e[0]), true)
	ed._finish_stroke()
	# Жила угля под землёй: сеятель, три прохода «густо».
	ed.set_tool(3)
	ed.sizes[3] = 7
	ed.density = 2
	ed.pick(pal.tile(IDs.T.COAL_ORE))
	for k in 3:
		ed.sow(Vector2i(x0 + 2, ground + 7))
		ed.sow(Vector2i(x0 + 6, ground + 9))
	ed._finish_stroke()
	ed.pick(pal.tile(IDs.T.CRYSTAL_ORE))
	for k in 2:
		ed.sow(Vector2i(x0 + 12, ground + 6))
	ed._finish_stroke()
	# Кисть 3 × 3 с камнем под курсором; палитра открыта на «Руде».
	ed.set_tool(0)
	ed.sizes[0] = 3
	ed.pick(pal.tile(IDs.T.STONE))
	panel.open_tab("ore")
	hud.call("clear_notes")
	ed.test_input = {"mouse": world.cell_to_world(Vector2i(x0 + 12, deck - 2)), "buttons": {}}
	await _frames(30)
	var err: int = _save(_out)
	print("editor_shot: %s (%d), мазков %d, посеяно клеток %d, построек на площадке %d" % [_out, err, int(ed.strokes),
			int(ed.seeded), _machines_in(world, Rect2i(x0 - 2, deck - 2, 12, 2))])
	var ok: bool = err == OK and int(ed.seeded) > 20 and _machines_in(world, Rect2i(x0 - 2, deck - 2, 12, 2)) == 4
	if _out_start != "":
		# Блок «старт» на площадке, кисть «Старт» в лапе, палитра открыта на «Земле».
		ed.set_tool(0)
		ed.sizes[0] = 1
		ed.pick(pal.start())
		ed.place_start(Vector2i(x0 + 4, deck - 1))
		ed._finish_stroke()
		panel.open_tab("ground")
		hud.call("clear_notes")
		ed.test_input = {"mouse": world.cell_to_world(Vector2i(x0 + 8, deck - 1)), "buttons": {}}
		await _frames(30)
		ok = _save(_out_start) == OK and world.start_cell == Vector2i(x0 + 4, deck - 1) and ok
		print("editor_shot: %s, старт %s" % [_out_start, str(world.start_cell)])
	if _out_dna != "":
		# Деревья из редактора (#955): слева обычная яблоня, правее — кистью «с твоей ДНК»;
		# у строителя на грудке сердечко. Полянка — ровная трава правее площадки.
		var hero = current_scene.get("player")
		hero.call("set_chest", load("res://scripts/core/atelier.gd").guide_cells(0))
		# Место ищем левее лагеря: у фонтана и в деревне не сажают.
		var gx: int = home.x - 30
		var gy: int = int(world.surface[gx])
		for dx in range(30, 200, 6):
			gx = home.x - dx
			gy = int(world.surface[gx])
			for x in range(gx - 3, gx + 10):
				for y in range(gy - 14, gy):
					world.set_tile(x, y, IDs.T.AIR)
				world.set_tile(x, gy, IDs.T.GRASS)
			if world.plant_denial("apple", Vector2i(gx, gy - 1), 10) == "" \
					and world.plant_denial("apple", Vector2i(gx + 6, gy - 1), 10) == "":
				break
		ed.set_tool(0)
		ed.sizes[0] = 1
		ed.pick(pal.item(IDs.I.SEED_APPLE))
		ed.plant(Vector2i(gx, gy - 1), IDs.I.SEED_APPLE, true, false)
		ed.pick(pal.seed_dna(IDs.I.SEED_APPLE))
		ed.plant(Vector2i(gx + 6, gy - 1), IDs.I.SEED_APPLE, true, true)
		ed._finish_stroke()
		panel.open_tab("plants")
		hud.call("clear_notes")
		ed.jump_to(world.cell_to_world(Vector2i(gx + 3, gy - 4)))
		ed.test_input = {"mouse": world.cell_to_world(Vector2i(gx + 9, gy - 1)), "buttons": {}}
		await _frames(30)
		ok = _save(_out_dna) == OK and ok
		print("editor_shot: %s" % _out_dna)
	if _out_area != "":
		# Рамка области (#1524): над площадкой, кисть — стекло; указатель в стороне.
		ed.set_tool(2)
		ed.pick(pal.tile(IDs.T.GLASS))
		ed.selection = Rect2i(x0 + 14, deck + 1, 8, 4)
		hud.call("clear_notes")
		ed.test_input = {"mouse": world.cell_to_world(Vector2i(x0 + 22, deck - 12)), "buttons": {}}
		await _frames(30)
		ok = _save(_out_area) == OK and ok
		print("editor_shot: %s, рамка %s" % [_out_area, str(ed.selection)])
		ed.area_drop()
		ed.set_tool(0)
	if _out_tryout != "":
		# Сундуки, работники и схемы в редакторе (#1526): правее площадки — вторая; на ней корзина с
		# работником, сундук и свободная корзина под кистью «Котик-работник».
		var cats: GDScript = load("res://scripts/core/craft_cats.gd")
		ed.set_tool(0)
		ed.sizes[0] = 1
		for x in range(x0 + 9, x0 + 22):
			for y in range(deck - 5, deck):
				world.set_tile(x, y, IDs.T.AIR)
		for x in range(x0 + 10, x0 + 21):
			ed.paint_tile(Vector2i(x, deck), IDs.T.ROOM_PANEL)
		ed._finish_stroke()
		for e in [[IDs.I.WORK_BASKET, x0 + 12], [IDs.I.CHEST, x0 + 14], [IDs.I.WORK_BASKET, x0 + 17]]:
			ed.place_item(Vector2i(int(e[1]), deck - 1), int(e[0]), true)
		ed._finish_stroke()
		ed.pick(pal.worker())
		var hired: bool = ed.place_worker(Vector2i(x0 + 12, deck - 1))
		ed._finish_stroke()
		panel.open_tab("cat%d" % int(cats.FARM))
		hud.call("clear_notes")
		ed.jump_to(world.cell_to_world(Vector2i(x0 + 12, ground + 1)))
		ed.test_input = {"mouse": world.cell_to_world(Vector2i(x0 + 17, deck - 1)), "buttons": {}}
		await _frames(40)
		ok = _save(_out_tryout) == OK and hired and ok
		print("editor_shot: %s, работник на корзине %s" % [_out_tryout, str(hired)])
		ed.pick(pal.tile(IDs.T.STONE))
	if _out_sketch != "" or _out_sketch_name != "":
		# Наброски (#1659): правее площадки — домик (брёвна, стекло, фон, сундук, огонёк); рамка вокруг
		# него — «В наброски», имя «Домик»; кистью-наброском — копия у курсора рядом с ним.
		var sk: GDScript = load("res://scripts/core/sketches.gd")
		sk.call("clear")
		var hx: int = x0 + 12
		for x in range(hx - 1, hx + 16):
			for y in range(deck - 6, deck + 1):
				world.set_tile(x, y, IDs.T.AIR)
		for x in 6:
			world.set_tile(hx + x, deck, IDs.T.LOG)
			world.set_tile(hx + x, deck - 4, IDs.T.GLASS)
		for y in range(deck - 3, deck):
			world.set_tile(hx, y, IDs.T.LOG)
			world.set_tile(hx + 5, y, IDs.T.LOG)
			for x in range(1, 5):
				world.set_sheath(Vector2i(hx + x, y), 1)
		ed.place_item(Vector2i(hx + 2, deck - 1), IDs.I.CHEST, true)
		ed.place_item(Vector2i(hx + 4, deck - 1), IDs.I.EMBER, true)
		ed._finish_stroke()
		ed.set_tool(2)
		ed.selection = Rect2i(hx, deck - 4, 6, 5)
		ed.jump_to(world.cell_to_world(Vector2i(hx + 6, ground - 2)))
		hud.call("clear_notes")
		ed.test_input = {"mouse": world.cell_to_world(Vector2i(hx + 3, deck - 9)), "buttons": {}}
		await _frames(5)
		var id: int = ed.area_copy()
		await _frames(20)
		if _out_sketch_name != "":
			ok = _save(_out_sketch_name) == OK and id > 0 and bool(panel.naming()) and ok
			print("editor_shot: %s, набросок %d" % [_out_sketch_name, id])
		panel.submit_name("Домик")
		if _out_sketch != "":
			panel.pick(pal.sketch(id))
			panel.open_tab(pal.TAB_SKETCHES)
			panel.collapsed = false
			hud.call("clear_notes")
			ed.test_input = {"mouse": world.cell_to_world(Vector2i(hx + 10, deck)), "buttons": {}}
			await _frames(30)
			ok = _save(_out_sketch) == OK and id > 0 and ok
			print("editor_shot: %s" % _out_sketch)
		sk.call("clear")
		ed.pick(pal.tile(IDs.T.STONE))
		ed.set_tool(0)
	if _out_wide != "":
		ed.zoom_by(-40.0)
		await _frames(40)
		ok = _save(_out_wide) == OK and ok
		ed.zoom_by(40.0)
	if _out_touch != "":
		ok = await _touch_frame(ui, ed, panel, hud, Vector2i(1600, 720), Vector2i(1600, 720), false, _out_touch) and ok
	if _out_tall != "":
		ok = await _touch_frame(ui, ed, panel, hud, Vector2i(540, 1200), Vector2i(1280, 2844), true, _out_tall) and ok
	quit(0 if ok else 1)


## Телефон: тот же редактор на холсте canvas при интерфейсе 250 % и с пальцами вместо мыши.
func _touch_frame(ui: Node, ed, panel, hud: Node, window: Vector2i, canvas: Vector2i, folded: bool, out: String) -> bool:
	var tc: Node = get_first_node_in_group("touch_controls")
	if tc != null:
		tc.call("set_enabled", true)
	root.size = window
	root.content_scale_size = canvas
	ui.call("set_ui_scale", 2.5, false)
	await _frames(10)
	ed.zoom_target = 2.2
	ed.zoom = 2.2
	panel.collapsed = folded
	hud.call("clear_notes")
	await _frames(20)
	var err: int = _save(out)
	print("editor_shot: %s (%d), холст %s, коэффициент панели %.2f, кнопок %d, плашек ряда %d" % [out, err, str(canvas),
			float(ui.call("editor_scale")), panel._btns.size(), panel._plates.size()])
	return err == OK


func _machines_in(world: Node, r: Rect2i) -> int:
	var n: int = 0
	for c in world.machines:
		if r.has_point(c):
			n += 1
	return n


func _save(out: String) -> int:
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	return img.save_png(path)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
