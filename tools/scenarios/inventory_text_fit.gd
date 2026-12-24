extends ScenarioBase
## Подписи панели инвентаря влезают в свои рамки (#69).
##
## Панель рисует каждую подпись через _text(): при включённом text_audit туда
## пишется прямоугольник «чернил» строки (ширина — Font.get_string_size) и рамка,
## в которую строка обязана влезть (строка рецепта, кнопка, вкладка, подсказка).
## Окно занимает весь экран и раскладывается под него, поэтому проверяем четыре экрана
## (холст подставляется через UI.force_canvas): монитор 16:9 и 4:3 с мышью, телефон
## лёжа и экран стоя с пальцем. На каждом — с сундуком тайника с самым длинным именем
## и без сундука, с наведением на рецепты и ячейки:
##  * каждая подпись внутри своей рамки и внутри панели;
##  * никакие две подписи не налезают друг на друга (кроме подсказки поверх);
##  * подсказка целиком на экране.
## Счётчик деталей релея с панели снят (#169). На его месте — семь дуг (#175).

## Холст и способ управления: [px холста, палец, подпись].
const SCREENS: Array = [[Vector2(1280, 720), false, "монитор 16:9"], [Vector2(1280, 960), false, "монитор 4:3"],
		[Vector2(1600, 720), true, "телефон лёжа"], [Vector2(1280, 2844), true, "экран стоя"]]

var panel: InventoryPanel = null
var fails: Array = []
var checked: int = 0
var cut: int = 0
var cut_texts: Array = []
## Подписи последнего замера (_audit): наследник читает в них язык (i18n_backpack).
var last_entries: Array = []


func run() -> void:
	panel = UI.panel
	# Тайник с самым длинным именем — худший заголовок.
	var best = null
	var best_name: String = ""
	for c in World.ruin_caches:
		if c["chest"] != null and String(c["name"]).length() > best_name.length():
			best = c["chest"]
			best_name = String(c["name"])
	ok("есть тайник руины", best != null, "«%s»" % best_name)
	if best == null:
		finish()
		return
	# Полные стопки — самые длинные числа в ячейках и «есть/нужно».
	for e in [[IDs.I.IRON_PLATE, 99], [IDs.I.STEEL_PLATE, 7], [IDs.I.COPPER_ORE, 99], [IDs.I.CRYSTAL, 3],
			[IDs.I.IRON_INGOT, 1]]:
		player.inv.add(int(e[0]), int(e[1]))
	Game.give_next_blueprint()
	UI.open_chest(best)
	await wait(0.2)
	ok("панель открыта у тайника", panel.visible and panel.chest == best)
	ok("на панели семь дуг, счётчика деталей нет", panel.has_method("_draw_goal")
			and not panel.has_method("_goal_cells"))

	var touch0: bool = UI.touch_on
	var lays: Array = []
	for screen in SCREENS:
		UI.touch_on = bool(screen[1])
		UI.force_canvas = screen[0]
		for with_chest in [true, false]:
			if with_chest:
				panel.open_chest(player, best)
			else:
				panel.open(player)
			panel.scroll = 0
			if not lays.has(panel.lay()):
				lays.append(panel.lay())
			# Окно — в месте под окно и занимает его (или упёрлось в свой наибольший размер).
			var k: float = panel.scale.x * UI.ui_scale
			var win: Rect2 = Rect2(panel._panel_pos() * k, panel._panel_size() * k)
			var room: Rect2 = UI.window_room()
			var most: Vector2 = InventoryPanel.MAX_SIZE[panel.lay()]
			if not room.grow(1.5).encloses(win) \
					or (win.size.x < room.size.x - 2.0 * k and panel._panel_size().x < most.x - 1.0) \
					or (win.size.y < room.size.y - 2.0 * k and panel._panel_size().y < most.y - 1.0):
				fails.append("%s: окно %s не занимает место %s" % [screen[2], str(win), str(room)])
			_geometry("%s%s" % [screen[2], ", сундук" if with_chest else ""], with_chest)
			for hover in _hovers(with_chest):
				await _audit("%s%s, мышь %s" % [screen[2], ", сундук" if with_chest else "", str(hover)], hover)
	UI.force_canvas = Vector2.ZERO
	UI.touch_on = touch0
	ok("три раскладки: ПК, телефон лёжа, экран стоя", lays.size() == 3, str(lays))
	ok("окно на весь экран, подписи в своих рамках, ячейки и кнопки не налезают друг на друга (4 экрана)",
			fails.is_empty(), "подписей %d, обрезано с «…» %d; %s" % [checked, cut, "; ".join(fails.slice(0, 4))])
	# Обрезка — запасной вариант; что обрезалось, печатаем для глаз.
	print("  обрезано с «…» (разных строк %d): %s" % [cut_texts.size(), " | ".join(cut_texts)])

	panel.close()
	await wait(0.1)
	finish()


## Ячейки, кнопки и строки рецептов: внутри окна и не пересекаются друг с другом.
func _geometry(label: String, with_chest: bool) -> void:
	var win: Rect2 = Rect2(panel._panel_pos(), panel._panel_size()).grow(0.5)
	var rects: Array = []
	for i in player.inv.size:
		if panel._inv_slot_hit(i):
			rects.append(["ячейка %d" % i, panel._inv_slot_rect(i)])
	if with_chest:
		for i in Chest.CAP:
			rects.append(["сундук %d" % i, panel._chest_slot_rect(i)])
		for pair in [["забрать", panel._take_all_rect()], ["сложить", panel._put_all_rect()],
				["метка", panel._mark_rect()], ["переложить", panel._move_rect()]]:
			if (pair[1] as Rect2).has_area():
				rects.append(pair)
	for pair in [["осмотр", panel._inspect_rect()], ["закрыть", panel._close_rect()],
			["навыки", panel._skills_rect()]]:
		if (pair[1] as Rect2).has_area():
			rects.append(pair)
	for row in panel.recipe_rows():
		rects.append(["рецепт %d" % row, panel._recipe_row_rect(row)])
	for i in rects.size():
		var a: Rect2 = rects[i][1]
		if not win.encloses(a):
			fails.append("%s: «%s» за краем окна (%s)" % [label, rects[i][0], str(a)])
		for j in range(i + 1, rects.size()):
			if a.intersection(rects[j][1]).get_area() > 1.0:
				fails.append("%s: «%s» налезает на «%s»" % [label, rects[i][0], rects[j][0]])


## Куда навести мышь: никуда, первая и последняя строка рецепта,
## ячейка сундука, правый нижний угол инвентаря.
func _hovers(with_chest: bool) -> Array:
	var out: Array = [Vector2(-1, -1)]
	if panel.recipe_rows() > 0:
		out.append(panel._recipe_row_rect(0).position + Vector2(60, 12))
		out.append(panel._recipe_row_rect(panel.recipe_rows() - 1).end - Vector2(20, 8))
	if with_chest:
		out.append(panel._chest_slot_rect(0).get_center())
	out.append(panel._inv_slot_rect(0).get_center())
	return out


func _audit(label: String, mouse: Vector2) -> void:
	panel.mouse_pos = mouse
	panel.text_audit = []
	panel.queue_redraw()
	await runner.get_tree().process_frame
	await runner.get_tree().process_frame
	var entries: Array = panel.text_audit
	panel.text_audit = null
	last_entries = entries
	if entries.is_empty():
		fails.append("%s: панель ничего не нарисовала" % label)
		return
	var prect: Rect2 = Rect2(panel._panel_pos(), panel._panel_size()).grow(0.5)
	var screen: Rect2 = Rect2(Vector2.ZERO, panel.size).grow(0.5)
	var body: Array = []
	for e in entries:
		checked += 1
		var r: Rect2 = e["rect"]
		var b: Rect2 = e["box"]
		var tag: String = String(e["tag"])
		if String(e["text"]) != String(e["full"]) and tag != "tip_box":
			cut += 1
			if not cut_texts.has(String(e["full"])):
				cut_texts.append(String(e["full"]))
		if tag == "tip_box":
			if not screen.encloses(r):
				fails.append("%s: подсказка за краем экрана %s" % [label, str(r)])
			continue
		if not b.grow(0.5).encloses(r):
			fails.append("%s: «%s» вылезает из рамки (%s в %s)" % [label, e["text"], str(r), str(b)])
		if tag != "tip":
			if not prect.encloses(r):
				fails.append("%s: «%s» за краем панели" % [label, e["text"]])
			body.append(e)
	# Наложения: две подписи не должны пересекаться (подсказка — поверх, её не считаем).
	for i in body.size():
		var a: Rect2 = body[i]["rect"]
		for j in range(i + 1, body.size()):
			var c: Rect2 = body[j]["rect"]
			var x: Rect2 = a.intersection(c)
			if x.get_area() > 2.0:
				fails.append("%s: «%s» налезает на «%s»" % [label, body[i]["text"], body[j]["text"]])
