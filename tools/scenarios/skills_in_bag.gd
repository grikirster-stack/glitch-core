extends ScenarioBase
## Навыки за рыбки видны в рюкзаке. Игра ребёнка 23.12.2026: 221 рыбка в кошельке и ни одного
## навыка за час — страница навыков живёт в паузе, её не открывали; рюкзак был открыт почти семь минут.
##  * кнопка «Навыки котика (рыбок: N)» под сеткой; хватает на навык — звезда и золото;
##  * с сундуком, в мастерской, в главе и когда всё выучено её нет;
##  * нажал — страница навыков, «Назад» — снова рюкзак; пауза и K возвращают куда раньше;
##  * тап по замочку — та же страница на «Большом рюкзаке»: купил, вернулся — ячейки открыты;
##    со стопкой в лапе — прежнее предупреждение, стопка цела;
##  * на телефоне звезда и на самой кнопке рюкзака; купил или рыбок не хватает — её нет, и подсказка
##    о навыке называет рюкзак, а в мастерской — меню;
##  * рамка стрелок и крестовины доходит до кнопки, Enter её нажимает;
##  * четыре экрана и шесть языков: кнопка в окне, ничего не задевает, подпись в неё влезает.

const PATH: String = "user://skills_in_bag_scenario.cfg"
const SCREENS: Array = [[Vector2(1280, 720), false, "ПК"], [Vector2(1600, 720), true, "телефон лёжа"],
		[Vector2(1290, 600), true, "низкий телефон"], [Vector2(1280, 2844), true, "экран стоя"]]

var panel: InventoryPanel = null
var pm: PauseMenu = null


func run() -> void:
	panel = UI.panel
	pm = UI.pause
	player.invuln = 1.0e9
	var limit: bool = Game.bag_limit
	Skills.profile_path = PATH
	Profile.write_skills(0, PATH)
	_fish(0)
	Game.bag_limit = true
	player.apply_skills({})
	await wait(0.2)
	_when()
	await _star()
	await _there_and_back()
	await _lock()
	_frame()
	await _fits()
	panel.close()
	Game.bag_limit = limit
	Skills.profile_path = ""
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	player.apply_skills({})
	clear_input()
	finish()


func _fish(n: int) -> void:
	Profile.write_shop(n, PackedStringArray(), PATH)
	panel._skill_at = -1000000


func _shown() -> bool:
	panel._skill_at = -1000000
	return panel._skills_rect().has_area()


## Когда кнопка есть и когда она золотая.
func _when() -> void:
	panel.open(player)
	ok("в рюкзаке есть кнопка навыков", _shown())
	ok("рыбок нет — кнопка без звезды", not panel._skill_ready and not panel._skills_label(panel._skills_rect()).contains("★"))
	var cheap: int = Skills.cheapest_next({}, 0)
	_fish(cheap - 1)
	panel.skills_on()
	ok("не хватает одной рыбки — звезды нет", not panel._skill_ready)
	_fish(cheap)
	panel.skills_on()
	var label: String = panel._skills_label(panel._skills_rect())
	ok("хватает на самый дешёвый навык — звезда и счёт рыбок", panel._skill_ready and label.contains("★")
			and label.contains(str(cheap)), label)
	var box: Chest = Chest.new()
	panel.open_chest(player, box)
	ok("открыт сундук — кнопки нет", not _shown())
	panel.close()
	panel.open(player)
	Game.creative = true
	ok("в мастерской кнопки нет", not _shown())
	Game.creative = false
	var all: Dictionary = {}
	for s in Skills.LIST:
		all[String(s["id"])] = Skills.MAX_LEVEL
	Profile.write_skills(Skills.pack(all), PATH)
	ok("всё выучено — кнопки нет", not _shown())
	Profile.write_skills(0, PATH)
	ok("и снова есть", _shown())


## Звезда на кнопке рюкзака: появляется и гаснет сразу, перерисовывая кнопки, и не читает файл зря.
func _star() -> void:
	panel.close()
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	var was: bool = tc.enabled
	tc.set_enabled(true)
	var cheap: int = Skills.cheapest_next({}, 0)
	_fish(cheap - 1)
	await _frames(2)
	ok("не хватает одной рыбки — кнопка рюкзака без звезды", not tc.skill_star() and tc._key[19] == 0)
	_fish(cheap)
	await _frames(3)
	ok("рыбок хватило — звезда, кнопки перерисованы", tc.skill_star() and tc._last_look[19] == 1)
	Game.creative = true
	ok("в мастерской звезды нет, подсказка ведёт в меню", not tc.skill_star()
			and TouchControls.skills_path().contains(TouchControls.MENU_CAPTION), TouchControls.skills_path())
	Game.creative = false
	ok("в игре подсказка ведёт в рюкзак", TouchControls.skills_path().contains(TouchControls.BAG_CAPTION),
			TouchControls.skills_path())
	var id: String = ""
	for s in Skills.LIST:
		if Skills.next_need({}, String(s["id"])) == 0 and Skills.next_price({}, String(s["id"])) == cheap:
			id = String(s["id"])
			break
	pm.show_skills(true)
	pm.buy_skill(id)
	pm.close()
	await _frames(2)
	ok("навык куплен — звезда погасла", Profile.read_fish(PATH) == 0 and not tc.skill_star(), id)
	Profile.write_skills(0, PATH)
	player.apply_skills({})
	tc.set_enabled(was)


func _there_and_back() -> void:
	panel.open(player)
	panel._click(panel._skills_rect().get_center(), false)
	ok("нажал — страница навыков", pm.visible and pm.skills_box.visible)
	pm.back()
	await _frames(3)
	ok("«Назад» — снова рюкзак, мир идёт", not pm.visible and panel.visible and not get_tree().paused)
	panel.close()
	pm.show_skills(true)
	pm.back()
	await _frames(3)
	ok("страница по K — «Назад» закрывает, рюкзак не выскакивает", not pm.visible and not panel.visible)


func _lock() -> void:
	panel.open(player)
	var at: int = Skills.BAG_BASE
	ok("ячейка %d заперта" % at, not player.inv.is_open(at))
	# Стопка в лапе: не увести её под страницу.
	panel.held = ItemStack.new(IDs.I.STONE, 5)
	panel._click_inv(at, false)
	ok("со стопкой в лапе — предупреждение, стопка цела", not pm.visible and panel.held.count == 5
			and panel.last_feedback != "", panel.last_feedback)
	panel.held = ItemStack.new()
	_fish(500)
	panel._click_inv(at, false)
	var row: Dictionary = {}
	for r in pm.skill_rows:
		if String(r["id"]) == Skills.BAG:
			row = r
	ok("пустой лапой по замочку — страница навыков на «Большом рюкзаке»", pm.visible and pm.skills_box.visible
			and (row["buy"] as Button).has_focus())
	pm.buy_skill(Skills.BAG)
	pm.back()
	await _frames(3)
	ok("купил и вернулся — ещё %d ячеек" % Skills.BAG_STEP, panel.visible and player.inv.is_open(at)
			and player.inv.open == Skills.BAG_BASE + Skills.BAG_STEP, "открыто %d" % player.inv.open)
	panel._click_inv(at, false)
	ok("тап по открытой пустой ячейке никуда не ведёт", not pm.visible)


## Рамка стрелок и крестовины: от ячеек вниз — до кнопки, Enter — страница.
func _frame() -> void:
	panel.open(player)
	panel._focus_set({"kind": "inv", "i": 0})
	for _i in 8:
		if panel._focus_kind() == "skills":
			break
		panel._focus_step(Vector2i.DOWN)
	ok("стрелкой вниз рамка доходит до кнопки", panel._focus_kind() == "skills", panel._focus_kind())
	panel._focus_press()
	ok("Enter на кнопке — страница навыков", pm.visible and pm.skills_box.visible)
	pm.back()


func _fits() -> void:
	var touch: bool = UI.touch_on
	var lang: String = TranslationServer.get_locale()
	var bad: Array = []
	var seen: int = 0
	_fish(1234)
	for screen in SCREENS:
		UI.touch_on = bool(screen[1])
		UI.force_canvas = screen[0]
		for code in ["ru", "en", "es", "pt", "id", "tr"]:
			TranslationServer.set_locale(code)
			panel.open(player)
			await _frames(2)
			var where: String = "%s, %s" % [screen[2], code]
			var r: Rect2 = panel._skills_rect()
			seen += 1
			if not Rect2(panel._panel_pos(), panel._panel_size()).encloses(r):
				bad.append("%s: кнопка за окном %s" % [where, str(r)])
			if r.size.y < (44.0 if UI.touch_on else 28.0) or r.size.x < 120.0:
				bad.append("%s: кнопка мала %s" % [where, str(r.size)])
			bad.append_array(_hits(where, r))
			await _words(where, r, bad)
	TranslationServer.set_locale(lang)
	UI.force_canvas = Vector2.ZERO
	UI.touch_on = touch
	ok("четыре экрана, шесть языков: кнопка в окне, ничего не задевает, подписи целы", bad.is_empty() and seen == 24,
			"; ".join(bad.slice(0, 5)))


func _hits(where: String, r: Rect2) -> Array:
	var out: Array = []
	for i in player.inv.size:
		if panel._inv_slot_hit(i) and panel._inv_slot_rect(i).intersects(r):
			out.append("%s: на ячейке %d" % [where, i])
	for k in panel.recipe_rows():
		if panel._recipe_row_rect(k).intersects(r):
			out.append("%s: на рецепте %d" % [where, k])
	for k in panel._cats.size():
		if panel._cat_rect(k).intersects(r):
			out.append("%s: на разделе %d" % [where, k])
	for other in [panel._close_rect(), panel._inspect_rect()]:
		if (other as Rect2).has_area() and (other as Rect2).intersects(r):
			out.append("%s: на кнопке шапки" % where)
	return out


## Подпись кнопки — внутри неё и без «…», чужие подписи её не задевают.
func _words(where: String, r: Rect2, bad: Array) -> void:
	panel.mouse_pos = Vector2(-1, -1)
	panel.text_audit = []
	panel.queue_redraw()
	await _frames(2)
	var entries: Array = panel.text_audit
	panel.text_audit = null
	var own: bool = false
	for e in entries:
		var ink: Rect2 = e["rect"]
		if String(e["tag"]) == "skills":
			own = true
			if String(e["text"]) != String(e["full"]) or not r.encloses(ink):
				bad.append("%s: «%s» не влезла в кнопку" % [where, e["full"]])
		elif ink.intersection(r).get_area() > 2.0:
			bad.append("%s: «%s» на кнопке" % [where, e["text"]])
	if not own:
		bad.append("%s: кнопка без подписи" % where)


func _frames(n: int) -> void:
	for _i in n:
		await get_tree().process_frame
