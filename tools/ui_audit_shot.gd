extends SceneTree
## Кадры всего интерфейса забега для проверки глазами: HUD днём и ночью, рюкзак с крафтом,
## дневник, тетрадь схем, пауза, «Управление», навыки, передышка, победа, итог главы со звёздами
## и финал кампании с кнопкой «Остаться на планете». Один прогон — один экран:
## размер окна задаёт соотношение сторон холста, --touch включает сенсорную раскладку,
## --ui-scale — «Размер интерфейса». Окно за экраном, без звука, сам выходит (≤ 60 с).
##
## ПК 16:9:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 --windowed \
##         --position -10000,-10000 --resolution 1280x720 \
##         --script res://tools/ui_audit_shot.gd -- --seed=31337 --ui-scale=1 --out=res://.work/ui_audit/pc/
## Телефон 20:9 (холст 1600×720), как у 2400×1080 при 250 %:
##   … --resolution 1920x864 --touch --script res://tools/ui_audit_shot.gd -- --ui-scale=2.5 --out=…/phone/
## Телефон стоя (холст 1280×2844):
##   … --resolution 486x1080 --touch --script res://tools/ui_audit_shot.gd -- --ui-scale=2.5 --out=…/portrait/
##
## --only=hud_play,backpack — снять только названные кадры; --find=BURNER — какую вещь открыть
## на странице «Находки» (по умолчанию кристалл); --lang=en — на другом языке
## (ADR-013): так сняты английские кадры паузы для документов. Растяжку проекта не трогаем:
## canvas_items/expand из project.godot, как в игре. Рядом с кадрами ложится sizes.txt:
## холст, коэффициенты панелей и кегли в мм на телефоне 6,1″ и мониторе 24″.

const HARD_LIMIT: float = 60.0
## Эмулированные экраны для пересчёта в мм: [подпись, dpi, короткая сторона экрана в физических px].
const PHONE: Array = ["телефон 6,1″", 420, 1080.0]
const MONITOR: Array = ["монитор 24″ 1080p", 92, 1080.0]
const LONG_NOTE: String = "Ты в гондоле! Едет до конца каната и стоит у площадок по пути. E — выйти на остановке, пробел — выпрыгнуть"

var scene: Node = null
var out_dir: String = ""
var ui_scale: float = 1.0
var only: PackedStringArray = PackedStringArray()
## Вещь, открытая на странице «Находки» (имя из IDs.I).
var find_item: String = "CRYSTAL"
var saved: int = 0
var _elapsed: float = 0.0
var _report: PackedStringArray = PackedStringArray()


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("ui_audit_shot: headless не рендерит — нужен прогон с окном за экраном")
		quit(1)
		return
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.substr(6)
		elif a.begins_with("--ui-scale="):
			ui_scale = float(a.substr(11))
		elif a.begins_with("--only="):
			only = a.substr(7).split(",", false)
		elif a.begins_with("--find="):
			find_item = a.substr(7)
	if out_dir == "" or out_dir.contains("docs/img"):
		push_error("ui_audit_shot: нужен --out=папка вне docs/img")
		quit(1)
		return
	if not out_dir.ends_with("/"):
		out_dir += "/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	root.position = Vector2i(-10000, -10000)
	var main_scene: PackedScene = load("res://scenes/main.tscn")
	scene = main_scene.instantiate()
	root.add_child(scene)
	current_scene = scene
	_run.call_deferred()


func _process(delta: float) -> bool:
	_elapsed += delta
	if _elapsed > HARD_LIMIT:
		push_error("ui_audit_shot: превышен лимит %.0f с — выходим" % HARD_LIMIT)
		quit(2)
	return false


func _want(shot: String) -> bool:
	return only.is_empty() or only.has(shot)


func _run() -> void:
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	var lore: Node = root.get_node("Lore")
	var tech: Node = root.get_node("Tech")
	scene.set("scenario_mode", true)
	game.set("scenario_mode", true)
	game.set("fatigue_in_scenario", true)   # полоса усталости — как в игре
	game.set("time_of_day", 0.40)
	ui.call("set_ui_scale", ui_scale, false)
	await _frames(20)
	var p: Node2D = scene.get("player")
	p.set_physics_process(false)
	p.get("camera").reset_smoothing()
	var hud: Node = ui.get("hud")
	var inv = p.get("inv")
	if bool(ui.get("touch_on")):
		inv.set("hotbar_size", 6)   # умолчание телефона (#161); --touch до --script в него не попадает
	for e in [[IDs.I.SCRAP, 6], [IDs.I.STONE, 24], [IDs.I.IRON_PLATE, 3], [IDs.I.COAL, 12], [IDs.I.LAMP, 4]]:
		inv.add(int(e[0]), int(e[1]))
	_write_sizes(ui)

	# 1. Первые секунды: вводная строка и карточка цели.
	game.set("game_time", 1.0)
	hud.set("notes", [])
	await _shot("hud_start", hud)

	# 2. Обычная минута игры: два оповещения (короткое и самое длинное), рана, усталость.
	game.set("game_time", 90.0)
	p.set("hp", 62.0)
	p.set("fatigue", 55.0)
	# Через Game.notify, как в игре: строку переводит Tr.shown — с --lang=en кадр по-английски.
	var coal: String = String(root.get_node("DB").call("item_name", int(IDs.I.COAL)))
	game.call("notify", Tr.pack("Забрано: %s ×%d", [Tr.word(coal), 3]), Color(0.85, 0.9, 1.0))
	game.call("notify", LONG_NOTE, Color(0.6, 0.95, 0.8))
	await _shot("hud_play", hud)

	# 2б. Подарки рассвета на экране (#1267): два подарка (у одного — последний рассвет) и
	# третий ждёт выбора.
	if _want("hud_gifts"):
		var spring: int = Perks.index_of(Perks.SPRING)
		var magnet: int = Perks.index_of(Perks.MAGNET)
		p.call("_set_perks", (1 << spring) | (1 << magnet))
		var until: PackedInt32Array = p.get("perk_until")
		until[spring] = int(p.get("gift_dawns")) + 6
		until[magnet] = int(p.get("gift_dawns")) + 1
		p.set("perk_until", until)
		p.set("gift_pending", true)
		await _shot("hud_gifts", hud)
		p.call("_set_perks", 0)
		p.set("gift_pending", false)

	# 3. Ночь: те же подписи на тёмном мире.
	game.set("time_of_day", 0.92)
	await _frames(20)
	await _shot("hud_night", hud)
	game.set("time_of_day", 0.40)
	hud.set("notes", [])
	await _frames(6)

	# 4. Рюкзак с крафтом.
	if _want("backpack"):
		ui.toggle_inventory()
		await _shot("backpack", hud)
		ui.toggle_inventory()

	# 4б. Подсказки «что это и зачем» (ItemNotes): ячейка рюкзака, рецепт и первая находка.
	if _want("item_tip") or _want("recipe_tip"):
		ui.toggle_inventory()
		var bag: Control = ui.get("panel")
		var bag_inv = p.get("inv")
		bag_inv.call("add", int(IDs.I.FLOWER), 3)
		hud.set("notes", [])
		var at: int = 0
		for i in bag_inv.slots.size():
			if int(bag_inv.slots[i].id) == int(IDs.I.FLOWER):
				at = i
		bag.set("_inspect", {"kind": "inv", "i": at})
		bag.queue_redraw()
		if _want("item_tip"):
			await _shot("item_tip", hud)
		var recipes: Array = bag.call("_recipes", "hand")
		if _want("recipe_tip") and not recipes.is_empty():
			var pick: Dictionary = recipes[0]
			for r in recipes:
				if int(r["out"]) == int(IDs.I.CAT_BED):
					pick = r
			bag.set("_inspect", {"kind": "recipe", "rec": pick})
			bag.queue_redraw()
			await _shot("recipe_tip", hud)
		bag.set("_inspect", {})
		ui.toggle_inventory()
	if _want("find_note"):
		hud.set("notes", [])
		p.get("inv").call("add", int(IDs.I.WORM_SCALE), 1)   # в наборе кадра её ещё не было
		await _frames(10)
		await _shot("find_note", hud)
		hud.set("notes", [])

	# 4в. Прилавок (docs/workers.md § 8): двое покупателей ждут, у героя в рюкзаке товар
	# первого — над хотбаром «отдать», на телефоне рядом кнопка [E].
	if _want("stall"):
		var stall_world: Node = root.get_node("World")
		var stall_cell: Vector2i = stall_world.world_to_cell(p.global_position) + Vector2i(-2, 0)
		for dx in range(-9, 2):
			for dy in range(-4, 1):
				stall_world.set_tile(stall_cell.x + dx, stall_cell.y + dy, IDs.T.AIR)
		var stall_base = load("res://scripts/machines/machine_base.gd")
		if stall_base.place_machine("Stall", stall_cell):
			var shop = stall_world.machines[stall_cell]
			shop.stamp(p)
			shop.set("hearts", 13)
			shop.set("streak", 4)
			shop.set("why", 0)
			shop.set("side", -1)
			var line: Array = []
			for row in [[0, int(IDs.I.COAL), 5, 0.8, 24.0], [5, int(IDs.I.COPPER_INGOT), 4, 0.3, 56.0]]:
				line.append({"st": 2, "who": int(row[0]), "id": int(row[1]), "n": int(row[2]), "price": 1,
						"left": float(row[3]) * 70.0, "full": 70.0, "t": 5.0, "pay": 0, "x": float(row[4])})
			shop.set("queue", line)
			shop.set_process(false)
			shop.queue_redraw()
			hud.set("notes", [])
			for slot_i in int(inv.get("hotbar_size")):
				if int(inv.slots[slot_i].id) == int(IDs.I.COAL):
					inv.set("selected", slot_i)
			await _frames(12)
			await _shot("stall", hud)
			stall_world.machines.erase(stall_cell)
			shop.queue_free()

	# 4г. Рыбалка (docs/workers.md § 4): пруд, удочка героя закинута — клюёт; над водой запас.
	if _want("fishing"):
		var fish_world: Node = root.get_node("World")
		var rod_cell: Vector2i = fish_world.world_to_cell(p.global_position) + Vector2i(-2, 0)
		for dx in range(-9, 2):
			for dy in range(-4, 1):
				fish_world.set_tile(rod_cell.x + dx, rod_cell.y + dy, IDs.T.AIR)
		for dx in range(-6, 0):
			for dy in [1, 2]:
				fish_world.set_tile(rod_cell.x + dx, rod_cell.y + dy, IDs.T.AIR)
				fish_world.set_fluid(Vector2i(rod_cell.x + dx, rod_cell.y + dy), 8)
		var rod_base = load("res://scripts/machines/machine_base.gd")
		if rod_base.place_machine("Rod", rod_cell):
			var rod = fish_world.machines[rod_cell]
			rod.stamp(p)
			rod.set("water", Vector2i(-1, 1))
			rod.set("fish_n", 5)
			rod.set("fish_cap", 6)
			rod.set_process(false)
			rod.queue_redraw()
			hud.set("notes", [])
			for slot_i in int(inv.get("hotbar_size")):
				if int(inv.slots[slot_i].id) == int(IDs.I.COAL):
					inv.set("selected", slot_i)
			await _frames(12)
			await _shot("fishing", hud)
			rod.set("cast", 2)
			rod.queue_redraw()
			await _frames(12)
			await _shot("fishing_bite", hud)
			# Свой пруд: в лапе пустое ведро — плашка зовёт зачерпнуть; рядом дождевая бочка.
			rod.set("cast", 0)
			rod.queue_redraw()
			if rod_base.place_machine("Barrel", rod_cell + Vector2i(3, 0)):
				fish_world.machines[rod_cell + Vector2i(3, 0)].set("water", 3.0)
			inv.slots[0] = ItemStack.new(int(IDs.I.BUCKET), 3)
			inv.slots[1] = ItemStack.new(int(IDs.I.BUCKET_WATER), 2)
			inv.slots[2] = ItemStack.new(int(IDs.I.BUCKET_FISH), 1)
			inv.set("selected", 0)
			await _frames(160)
			await _shot("bucket", hud)
			fish_world.machines.erase(rod_cell)
			rod.queue_free()

	# 4д. Почтовая ракета (docs/workers.md § 5): площадка с доской трёх заказов и сундуком;
	# над хотбаром — подсказка почты.
	if _want("mail"):
		var mail_world: Node = root.get_node("World")
		var pad_cell: Vector2i = mail_world.world_to_cell(p.global_position) + Vector2i(-2, 0)
		for dx in range(-6, 2):
			for dy in range(-7, 1):
				mail_world.set_tile(pad_cell.x + dx, pad_cell.y + dy, IDs.T.AIR)
		var mail_base = load("res://scripts/machines/machine_base.gd")
		if mail_base.place_machine("Mail", pad_cell):
			mail_base.place_machine("Chest", pad_cell + Vector2i(-1, 0))
			var pad = mail_world.machines[pad_cell]
			pad.stamp(p)
			pad.set("why", 0)
			pad.set("till", 6)
			pad.set("orders", [["snow", int(IDs.I.LOG), 30, 4, 1], ["hell", int(IDs.I.LAMP), 7, 5, 2],
					["city", int(IDs.I.APPLE), 20, 3, 4]])
			pad.set_process(false)
			pad.queue_redraw()
			hud.set("notes", [])
			for slot_i in int(inv.get("hotbar_size")):
				if int(inv.slots[slot_i].id) == int(IDs.I.COAL):
					inv.set("selected", slot_i)
			await _frames(12)
			await _shot("mail", hud)
			mail_world.machines.erase(pad_cell)
			pad.queue_free()

	# 4е. Доска хозяйства (docs/workers.md § 8, этап 5): страница журнала со всеми потоками —
	# трое работников (один ждёт: сундук полон), копилка, прилавок с покупателем, почта,
	# вода у удочки, голодный червь. Второй кадр — пустая доска: с чего начать.
	if _want("farm") or _want("farm_empty") or _want("farm_badge"):
		var farm_ui: Control = ui.get("journal")
		hud.set("notes", [])
		if _want("farm_empty"):
			ui.toggle_journal()
			farm_ui.call("show_page", "farm")
			await _shot("farm_empty", hud)
			farm_ui.call("show_page", "diary")
			ui.toggle_journal()
		if _want("farm") or _want("farm_badge"):
			var farm_world: Node = root.get_node("World")
			var farm_base = load("res://scripts/machines/machine_base.gd")
			var farm_cell: Vector2i = farm_world.world_to_cell(p.global_position) + Vector2i(-24, 0)
			var made: Array = []
			var plan: Array = ["Basket", "Cart", "Rod", "Basket", "Pail", "Stall", "Mail", "WormBurrow"]
			var farm_x: int = 0
			for entry in plan:
				# Следующая свободная клетка левее героя (у лагеря стоят свои постройки).
				while farm_world.machines.has(farm_cell + Vector2i(farm_x, 0)):
					farm_x += 1
				var at: Vector2i = farm_cell + Vector2i(farm_x, 0)
				farm_x += 2
				farm_world.set_tile(at.x, at.y, IDs.T.AIR)
				if farm_base.place_machine(String(entry), at):
					var built = farm_world.machines[at]
					built.stamp(p)
					built.set_process(false)
					made.append(built)
				else:
					print("ui_audit_shot: доска — не встала постройка %s" % String(entry))
			if made.size() == plan.size():
				made[0].set("worker", 1)
				made[0].set("state", 2)
				made[0].set("moved", 14)
				made[1].set("worker", 2)
				made[1].set("state", 1)
				made[1].set("why", 3)
				made[1].set("moved", 6)
				made[2].set("worker", 3)
				made[2].set("state", 2)
				made[2].set("moved", 5)
				made[2].set("water", Vector2i(-1, 1))
				made[2].set("fish_n", 14)
				made[2].set("fish_cap", 20)
				made[4].set("fish", 12)
				made[5].set("hearts", 13)
				made[5].set("streak", 4)
				made[5].set("why", 0)
				made[5].set("came", 2)
				made[5].set("plan_size", 4)
				made[5].set("has_chest", true)
				made[5].set("forecast", [int(IDs.I.APPLE), int(IDs.I.COAL), int(IDs.I.GLASS)])
				made[5].set("queue", [{"st": 2, "who": 0, "id": int(IDs.I.COAL), "n": 5, "price": 1, "left": 40.0,
						"full": 70.0, "t": 5.0, "pay": 0, "x": 24.0}])
				made[6].set("why", 0)
				made[6].set("orders", [["snow", int(IDs.I.LOG), 30, 4, 1], ["hell", int(IDs.I.LAMP), 7, 5, 2],
						["city", int(IDs.I.APPLE), 20, 3, 4]])
				made[7].set("has_worm", true)
				made[7].set("name_i", 2)
				made[7].set("state", 3)
				made[7].set("trips", 14)
				var farm_rules = load("res://scripts/world/farm.gd")
				var led: Dictionary = farm_rules.ledger(int(made[0].get("owner_uid")), int(root.get_node("Game").get("day_number")))
				led["now"] = [4, 0, 5, 2, 0]
				led["was"] = [6, 5, 3, 3, 2]
				ui.toggle_journal()
				farm_ui.call("show_page", "farm")
				await _shot("farm", hud)
				farm_ui.call("show_page", "diary")
				ui.toggle_journal()
				# Журнал закрыт, заторы остались: на кнопке журнала (телефон) — значок с числом.
				await _frames(10)
				await _shot("farm_badge", hud)
			for built in made:
				farm_world.machines.erase(built.get("cell"))
				built.queue_free()

	# 4а. Сундук: открыт рядом с героем, в нём несколько стопок.
	if _want("chest"):
		var world: Node = root.get_node("World")
		var cell: Vector2i = world.world_to_cell(p.global_position) + Vector2i(2, 0)
		world.set_tile(cell.x, cell.y, IDs.T.AIR)
		var machine_base = load("res://scripts/machines/machine_base.gd")
		if machine_base.place_machine("Chest", cell):
			var box = world.machines[cell]
			for e in [[IDs.I.COAL, 30], [IDs.I.STONE, 64], [IDs.I.LOG, 18], [IDs.I.LAMP, 2], [IDs.I.COPPER_INGOT, 9]]:
				box.receive_item(int(e[0]), int(e[1]))
			ui.open_chest(box)
			await _shot("chest", hud)
			ui.get("panel").close()

	# 5. Дневник: все главы прочитаны, открыта самая длинная.
	if _want("journal"):
		var longest: int = 0
		for i in int(lore.chapter_count()):
			if not tech.read_chapters.has(i):
				tech.read_chapters.append(i)
			if String(lore.chapter(i)).length() > String(lore.chapter(longest)).length():
				longest = i
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = 7
		for i in [0, 9, 13, 16, 18]:
			tech.add_fragment(String(lore.fragment_at(i, rng)))
		ui.toggle_journal()
		var journal: Control = ui.get("journal")
		journal.set("selected", longest)
		journal.queue_redraw()
		await _shot("journal", hud)
		ui.toggle_journal()

	# 5а. Находки: страница журнала — что найдено, что это и где взять. Часть предметов
	# найдена (набор кадра и ещё десяток), выбран кристалл; второй кадр — ненайденный предмет.
	if _want("finds") or _want("finds_unknown"):
		var finds_inv = p.get("inv")
		for extra in [IDs.I.COPPER_ORE, IDs.I.IRON_ORE, IDs.I.CRYSTAL, IDs.I.SAND, IDs.I.APPLE, IDs.I.CHERRY,
				IDs.I.FLOWER, IDs.I.LENS, IDs.I.MIRROR, IDs.I.BURNER, IDs.I.CHEST, IDs.I.EMBER, IDs.I.LEVER]:
			finds_inv.call("mark_seen", int(extra))
		hud.set("notes", [])
		ui.toggle_journal()
		var book: Control = ui.get("journal")
		var shown: int = int(IDs.I.get(find_item, IDs.I.CRYSTAL))
		finds_inv.call("mark_seen", shown)
		book.call("show_page", "finds", shown)
		await _shot("finds", hud)
		book.call("show_page", "finds", int(IDs.I.WORM_DRILL))
		await _shot("finds_unknown", hud)
		book.call("show_page", "diary")
		ui.toggle_journal()

	# 6. Тетрадь схем.
	if _want("schemes"):
		ui.toggle_schemes(0)
		await _shot("schemes", hud)
		ui.toggle_schemes()

	# 6а. Склад и нейрон: окна живут, пока герой рядом с их постройкой, — ставим её у ног.
	if _want("storage") or _want("neuron"):
		var world2: Node = root.get_node("World")
		var base2 = load("res://scripts/machines/machine_base.gd")
		var here: Vector2i = world2.world_to_cell(p.global_position)
		if _want("storage"):
			var bc: Vector2i = here + Vector2i(-2, 0)
			world2.set_tile(bc.x, bc.y, IDs.T.AIR)
			if base2.place_machine("Storage", bc):
				await _frames(40)   # склад находит доску на своём такте
				ui.open_storage()
				await _shot("storage", hud)
				ui.get("storage").close()
		if _want("neuron"):
			var nc: Vector2i = here + Vector2i(1, -1)
			world2.set_tile(nc.x, nc.y, IDs.T.AIR)
			if base2.place_machine("Neuron", nc):
				ui.open_neuron(world2.machines[nc])
				await _shot("neuron", hud)
				ui.get("neuron").close()

	# 7. Пауза и навыки.
	if _want("pause") or _want("skills") or _want("save_as") or _want("controls"):
		var pause: Node = ui.get("pause")
		pause.call("open")
		await _shot("pause", hud)
		# «Управление»: таблица «что нажать — что будет» для этого устройства.
		if _want("controls"):
			pause.call("show_controls")
			await _shot("controls", hud)
			pause.call("_show_items")
		# «Сохранить как…»: страница с полем названия (самое длинное название, Save.TITLE_MAX
		# знаков) — на языке кадра.
		pause.call("show_save_as")
		var title: String = "Замок на горе у озера 24" if Tr.language() == "ru" else "Castle by the lake no 24"
		(pause.get("name_edit") as LineEdit).text = title
		pause.call("_on_name_changed", title)
		await _shot("save_as", hud)
		pause.call("_show_items")
		# Самые длинные строки навыков: почти у каждого есть уровень («сейчас → дальше»),
		# у «Мастера червей» — ещё и счёт рейсов. Профиль — свой файл, не игрока.
		var sk = load("res://scripts/core/skills.gd")
		sk.profile_path = "user://ui_audit_skills.cfg"
		Profile.write_shop(135, PackedStringArray(), sk.profile_path)
		Profile.write_skills(sk.pack({"dig": 2, "run": 1, "hp": 1, "vigor": 1, "luck": 3, "pulse": 1, "bag": 1,
				"worms": 1}), sk.profile_path)
		pause.call("show_skills", false)
		await _shot("skills", hud)
		pause.call("close")
		sk.profile_path = ""

	# 8. Передышка, победа и итог главы.
	var es: Control = scene.get("end_screen")
	if _want("rest"):
		es.call("show_death", String(lore.epitaph()), 12.0)
		await _frames(40)
		await _shot("rest", hud)
		es.call("hide_end")
	if _want("victory"):
		# Итоги — теми же шаблонами, что main.gd (_base_stats): на языке кадра.
		es.call("show_victory", String(lore.epilogue({"days": 5, "kills": 21, "deaths": 2, "time": 2700.0})), [
			Tr.s("Добыто блоков: %d") % 412, Tr.s("Изготовлено предметов: %d") % 57,
			Tr.s("Рассеяно теней: %d") % 21, Tr.s("Выполнено заданий: %d из %d") % [9, 9],
			Tr.s("Передышек: %d") % 2, Tr.s("Время в игре: %d:%02d") % [45, 0]])
		await _frames(90)
		await _shot("victory", hud)
		es.call("hide_end")
	# Итог главы «Первого рейса» со звёздами: строки — как собирает main.gd (_show_mission_end).
	# chapter — третья глава, дальше следующая; finale — последняя, с кнопкой «Остаться на
	# планете» и рекордом звёзд (открытка «Почты Снега» рисуется только в живой главе).
	if _want("chapter"):
		es.call("show_mission", Tr.s("ГЛАВА %d ПРОЙДЕНА") % 3,
				Tr.s("Глава %d «%s»") % [3, Tr.s("Последнее место в трюме")]
				+ Tr.s(" · дальше — «%s»") % Tr.s("Ночь на стартовой площадке"),
				Tr.s("В котолёте три ящика. Мятка завязала на последнем оранжевую ленту. На носу написано: «Почта Мурграда». Можно лететь!")
				+ Tr.s(" Твой третий ящик — складной мост."),
				Color(0.4, 1.0, 0.7), [Tr.s("Время главы: %d:%02d") % [7, 41], Tr.s("Передышек: %d") % 1], true)
		es.set("stars", 2)
		es.set("star_marks", [true, false, true])
		es.set("star_par", 600.0)
		# Звёзды выпадают по одной: ждём, пока встанет третья.
		await _frames(150)
		await _shot("chapter", hud)
		es.call("hide_end")
	if _want("finale"):
		es.call("show_mission", Tr.s("ГЛАВА %d ПРОЙДЕНА") % 5, Tr.s("Глава %d «%s»") % [5, Tr.s("Трое на перевале")],
				Tr.s("«Почта Снега, вижу все три окна!» Уголёк греет лапы. Ива рисует твой путь на карте, а Тиша вешает табличку «Открыто».")
				+ Tr.s(" Твой третий ящик — складной мост."),
				Color(0.4, 1.0, 0.7), [Tr.s("Время главы: %d:%02d") % [9, 12], Tr.s("Передышек: %d") % 0], false)
		es.set("can_stay", true)
		es.set("stars", 3)
		es.set("star_marks", [true, true, true])
		es.set("star_par", 720.0)
		es.set("star_record", true)
		await _frames(150)
		await _shot("finale", hud)
		es.call("hide_end")
	var path: String = ProjectSettings.globalize_path(out_dir + "sizes.txt")
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(_report) + "\n")
		f.close()
	print("ИТОГ: сохранено PNG: %d, папка %s" % [saved, out_dir])
	quit(0)


## Холст, коэффициенты панелей и кегли в мм — то, что глазами по картинке не измерить.
func _write_sizes(ui: Node) -> void:
	var canvas: Vector2 = root.get_viewport().get_visible_rect().size
	var touch: bool = bool(ui.get("touch_on"))
	_report.append("окно %s, холст %s, размер интерфейса %d %%, сенсор %s" % [
			str(root.size), str(canvas), int(roundf(ui_scale * 100.0)), "да" if touch else "нет"])
	var screen: Array = PHONE if touch else MONITOR
	# Короткая сторона холста ложится на короткую сторону экрана — и лёжа, и стоя.
	var ppm: float = float(screen[1]) / 25.4 * minf(canvas.x, canvas.y) / float(screen[2])
	_report.append("%s: %.2f px холста на мм" % [screen[0], ppm])
	# Размеры панелей и кегли берём с узлов: имена автозагрузок и классов панелей, которые
	# их используют, в --script на этапе компиляции недоступны (см. tools/anim_test.gd).
	var inv_panel: Node = ui.get("panel")
	var journal: Node = ui.get("journal")
	var schemes: Node = ui.get("schemes")
	var storage: Node = ui.get("storage")
	var pause: Node = ui.get("pause")
	# Окна на весь экран сами знают свой коэффициент: scale узла × «Размер интерфейса».
	var panels: Array = [
		["HUD", ui_scale],
		["рюкзак", float(inv_panel.scale.x) * ui_scale],
		["дневник", float(journal.scale.x) * ui_scale],
		["тетрадь схем", float(schemes.scale.x) * ui_scale],
		["склад", float(storage.scale.x) * ui_scale],
		["пауза", ui.panel_scale(Vector2(pause.COL_W + 40.0, pause.DESIGN_H))],
	]
	var fonts: Dictionary = ui.FONT
	for row in panels:
		var s: float = float(row[1])
		_report.append("%-13s ×%.2f: мелкий %d px → %.2f мм, основной %d px → %.2f мм, заголовок %d px → %.2f мм" % [
				row[0], s,
				int(fonts["small"]), float(fonts["small"]) * s / ppm,
				int(fonts["body"]), float(fonts["body"]) * s / ppm,
				int(fonts["title"]), float(fonts["title"]) * s / ppm])
	for line in _report:
		print("ui_audit_shot: " + line)


func _shot(shot: String, hud: Node) -> void:
	if not _want(shot):
		return
	hud.set("_lay_sig", -1)
	hud.queue_redraw()
	await _frames(8)
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	if img == null or img.is_empty():
		push_error("ui_audit_shot: пустой кадр %s" % shot)
		return
	var err: int = img.save_png(ProjectSettings.globalize_path(out_dir + shot + ".png"))
	if err != OK:
		push_error("ui_audit_shot: не сохранён %s (код %d)" % [shot, err])
		return
	saved += 1
	print("снято: %s.png (%dx%d)" % [shot, img.get_width(), img.get_height()])


func _frames(n: int) -> void:
	for i in n:
		await process_frame
