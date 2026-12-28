extends ScenarioBase
## Пока тебя не было (docs/adr/0016-come-back.md, docs/come-back.md): мир растёт и без игрока.
##  * часы: меньше AWAY_MIN — игрок не уходил; дольше AWAY_MAX_DAYS смен — считаем столько;
##    часы перевели назад или файла нет — ничего;
##  * посаженное семечко плоды другим деревьям не возвращает (раньше возвращало всем разом);
##  * перед выходом пауза говорит, что вырастет: саженцы, плоды, вода, рыба, руда;
##  * вернулся через час: саженец вырос, плоды созрели, бочка набрала воды, рыбы в озере
##    прибавилось, руда отросла; об этом говорит карточка «С возвращением!» — строка со
##    значком на каждый итог и кнопка «Играть», мир стоит, пока читают; строк много, а экран — телефон лёжа:
##    они прокручиваются, а кнопка остаётся на экране;
##  * ничего не случилось во вред: смена, время суток, здоровье и тени — прежние;
##  * обещают только то, что вырастет: бочка полна — про воду в паузе больше ни слова;
##  * вышел на пять минут — мир прежний и молчит; мастерская не отдыхает;
##  * настоящий файл: время записи слота читается, загрузка из меню даёт тот же отдых;
##  * посаженные деревья после возвращения остаются в сохранении: их время посадки не уходит в
##    минус (в 0.68.0 уходило — и со следующей загрузкой дерево пропадало); запись из такого
##    файла читается как «посажено взрослым».

const SLOT: String = "selftest_away"

## Клетки деревьев, посаженных героем: они должны пережить возвращение и загрузку.
var _planted: Array = []


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	await wait(0.3)
	_clock()
	var at: Dictionary = _prepare()
	_before_leaving()
	await _came_back(at)
	await _long_card()
	_short_and_creative(at)
	await _real_file()
	Away.now_override = -1
	clear_input()
	finish()


# ------------------------------------------------------------------ ЧАСЫ

func _clock() -> void:
	var t: int = 1_800_000_000
	var day: float = Balance.DAY_LENGTH
	ok("вышел на пять минут — игрок не уходил", Away.rest_seconds(t, t + 300) == 0.0
			and Away.rest_seconds(t, t + int(Balance.AWAY_MIN) - 1) == 0.0)
	ok("вышел на двадцать минут — мир отдыхал двадцать минут", is_equal_approx(Away.rest_seconds(t, t + 1200), 1200.0))
	ok("ушёл на сутки — мир отдыхал не больше двенадцати смен",
			is_equal_approx(Away.rest_seconds(t, t + 86400), float(Balance.AWAY_MAX_DAYS) * day)
			and Balance.AWAY_MAX_DAYS == 12, "%.0f с" % Away.rest_seconds(t, t + 86400))
	ok("часы перевели назад или файла нет — ничего", Away.rest_seconds(t, t - 5000) == 0.0
			and Away.rest_seconds(0, t) == 0.0 and Away.stamp_of("user://no_such_file.sav") == 0)


# ------------------------------------------------------------- ПЕРЕД ВЫХОДОМ

## Мир, в котором есть чему расти: саженец, обобранное дерево, пустая бочка под небом,
## наполовину выловленное озеро и выкопанный уголь.
func _prepare() -> Dictionary:
	var camp: Vector2i = World.beacon_cell
	# Саженец яблони на свободной траве.
	var sapling: Plant = null
	for dx in range(30, 140):
		var x: int = camp.x + dx
		if World.plant_denial("apple", Vector2i(x, World.surface[x] - 1)) == "":
			sapling = World.add_planted("apple", x, World.surface[x], Game.game_time)
			Game.note_planted()
			break
	# Взрослое дерево без плодов.
	Game._ensure_flora()
	var tree: int = -1
	for i in World.plants.size():
		var p: Plant = World.plants[i] as Plant
		if p != sapling and p.alive and p.born < 0.0 and int(Plant.info(p.kind)["max"]) >= 3 and p.kind != "nest":
			tree = i
			break
	if tree >= 0:
		Game.flora[tree] = 0
	# Посадил семечко — плоды на других деревьях от этого не возвращаются. Раньше список плодов
	# строился заново на каждое новое растение: семечко (и каждый росток рассвета) разом
	# возвращало плоды всем деревьям мира.
	var seeded: bool = false
	for dx in range(30, 200):
		var c: Vector2i = Vector2i(camp.x - dx, World.surface[camp.x - dx] - 1)
		if World.plant_denial("apple", c) == "":
			seeded = Game.plant_seed(player, IDs.I.SEED_APPLE, c) == ""
			break
	ok("посадил семечко — плоды на обобранном дереве не вернулись, у саженца их нет", seeded and tree >= 0
			and Game.flora_at(tree) == 0 and Game.flora_at(World.plants.size() - 1) == 0
			and Game.flora.size() == World.plants.size(), "плодов на дереве %d" % (Game.flora_at(tree) if tree >= 0 else -1))
	if seeded:
		_planted.append(World.world_to_cell((World.plants[World.plants.size() - 1] as Plant).global_position))
	if sapling != null:
		_planted.append(World.world_to_cell(sapling.global_position))
	# Бочка под открытым небом у лагеря.
	var spot: Vector2i = camp + Vector2i(8, 0)
	World.set_tile(spot.x, spot.y, IDs.T.AIR)
	var barrel: RainBarrel = World.machines[spot] as RainBarrel if MachineBase.place_machine("Barrel", spot) else null
	# Озеро: рыбы — четверть предела.
	Fishery.ensure()
	if Game.waters.is_empty():
		Game.waters.append({"cell": camp + Vector2i(60, 0), "wild": -1, "fish": 3.0, "cap": 12, "cells": 60, "fed": 0.0})
	var lake: Dictionary = Game.waters[0]
	lake["fish"] = float(lake["cap"]) * 0.25
	# Уголь: выкопали сорок клеток в глубине.
	var dug: int = 0
	for idx in World.tiles.size():
		if dug >= 40:
			break
		if World.tiles[idx] == IDs.T.COAL_ORE:
			World.set_tile(idx % World.W, int(idx / World.W), IDs.T.STONE)
			dug += 1
	ok("в мире есть чему расти: саженец, обобранное дерево, бочка, озеро, выкопанный уголь",
			sapling != null and not sapling.grown() and tree >= 0 and barrel != null and barrel.buckets() == 0
			and dug == 40 and World.ore_missing(), "дерево %d, угля выкопано %d" % [tree, dug])
	return {"sapling": sapling, "tree": tree, "barrel": barrel, "lake": lake,
			"coal": World.ore_count(IDs.T.COAL_ORE), "fish": float(lake["fish"])}


func _before_leaving() -> void:
	var line: String = Away.preview()
	ok("пауза говорит, что вырастет, пока игрока нет: саженцы, плоды, вода, рыба, руда",
			line.contains("саженцы (2)") and line.contains("плоды") and line.contains("вода") and line.contains("рыбы")
			and line.contains("руда"), "«%s»" % line)
	UI.pause.refresh()
	ok("строка стоит в паузе под заголовком", UI.pause.hint_label.text.contains(line) and line != "",
			"«%s»" % UI.pause.hint_label.text)


# ------------------------------------------------------------------ ВЕРНУЛСЯ

func _came_back(at: Dictionary) -> void:
	var day0: int = Game.day_number
	var time0: float = Game.time_of_day
	var hp0: float = player.hp
	var foes0: int = get_tree().get_nodes_in_group("phantom").size()
	var stamp: int = 1_800_000_000
	Away.now_override = stamp + 3600
	UI.hud.clear_notes()
	var report: Array = Away.welcome(stamp)
	var sapling: Plant = at["sapling"]
	var tree: int = int(at["tree"])
	var barrel: RainBarrel = at["barrel"]
	var lake: Dictionary = at["lake"]
	var said: String = ""
	for row in report:
		said += String(row[0]) + " | "
	ok("вернулся через час: мир отдыхал двенадцать смен — первая строка в ленте, остальное в итоге",
			report.size() >= 5 and String(report[0][0]).contains("С возвращением") and String(report[0][0]).contains("12")
			and note_has("С возвращением") and not note_has("Созрело"), said)
	ok("саженец вырос, на обобранном дереве созрели плоды", sapling.grown()
			and Game.flora_at(tree) == int(Plant.info((World.plants[tree] as Plant).kind)["max"])
			and Game.flora_at(sapling.index) > 0 and said.contains("Выросло растений: 2") and said.contains("Созрело"),
			"плодов %d, на саженце %d" % [Game.flora_at(tree), Game.flora_at(sapling.index)])
	ok("бочка под небом набрала воды — не больше, чем в неё входит", barrel.buckets() >= 1
			and barrel.water <= float(Balance.BARREL_CAP) + 0.001 and said.contains("в бочки"), "вёдер %d" % barrel.buckets())
	ok("рыбы в озере прибавилось — не больше предела", float(lake["fish"]) > float(at["fish"]) + 1.0
			and float(lake["fish"]) <= float(lake["cap"]) + 0.001 and said.contains("прибавилось рыбы"),
			"%.1f → %.1f из %d" % [float(at["fish"]), float(lake["fish"]), int(lake["cap"])])
	# Карточка «С возвращением!»: строки со значками и кнопка «Играть»; мир стоит, пока читают.
	var shown: bool = UI.pause.show_away(report)
	var rows: int = UI.pause.away_rows.get_child_count()
	var icon_ok: bool = rows > 0 and ((UI.pause.away_rows.get_child(0) as HBoxContainer).get_child(0) as TextureRect).texture != null
	ok("карточка «С возвращением!»: приветствие, строка со значком на каждый итог, кнопка «Играть», мир стоит",
			shown and UI.pause.visible and UI.pause.away_box.visible and not UI.pause._items.visible
			and UI.pause.title_label.text == PauseMenu.AWAY_TITLE and String(report[0][0]).ends_with(UI.pause.hint_label.text)
			and UI.pause.hint_label.text.begins_with("Пока тебя не было")
			and rows == report.size() - 1 and icon_ok and UI.pause.away_button.text == "Играть" and get_tree().paused,
			"строк %d из %d, пауза %s" % [rows, report.size() - 1, get_tree().paused])
	UI.pause.back()
	var closed: bool = not UI.pause.visible and not get_tree().paused
	UI.pause.open()
	ok("закрыли — игра идёт; обычная пауза после неё — прежняя", closed and UI.pause.visible and UI.pause._items.visible
			and not UI.pause.away_box.visible and UI.pause.title_label.text == "ПАУЗА")
	UI.pause.close()
	ok("про руду сказано сразу: она подрастает", said.contains("подрастает руда") and World.dawn_regrow_busy())
	var done: bool = await wait_until(func() -> bool: return not World.dawn_regrow_busy() and note_has("в шахтах подросло"), 30.0)
	var coal: int = World.ore_count(IDs.T.COAL_ORE)
	ok("уголь отрос — и сказано, сколько", done and coal > int(at["coal"]) and coal <= int(World.ore_initial[str(IDs.T.COAL_ORE)]),
			"было %d, стало %d из %d" % [int(at["coal"]), coal, int(World.ore_initial[str(IDs.T.COAL_ORE)])])
	ok("во вред ничего: смена, время суток и здоровье прежние, теней не прибавилось", Game.day_number == day0
			and is_equal_approx(Game.time_of_day, time0) or absf(Game.time_of_day - time0) < 0.2 and Game.day_number == day0
			and is_equal_approx(player.hp, hp0) and get_tree().get_nodes_in_group("phantom").size() <= foes0,
			"смена %d → %d, здоровье %.0f → %.0f" % [day0, Game.day_number, hp0, player.hp])
	# Обещают только то, что и правда вырастет: бочка полна — про воду в паузе больше ни слова
	# (ростки последнего рассвета ещё растут — про них строка остаётся).
	var line: String = Away.preview()
	ok("бочка полна — про воду пауза больше не обещает", barrel.buckets() == Balance.BARREL_CAP
			and not line.contains("вода"), "вёдер %d, «%s»" % [barrel.buckets(), line])
	# В Адском краю дождя нет: пустая бочка там пустой и останется.
	var home: String = World.biome
	barrel.water = 0.0
	var rainy: bool = Away.preview().contains("вода")
	World.biome = Biomes.HELL
	line = Away.preview()
	World.biome = home
	barrel.water = float(Balance.BARREL_CAP)
	ok("пустая бочка: дома вода наберётся, а в Адском краю дождя нет — и пауза его не обещает", rainy and not line.contains("вода"),
			"дома обещает: %s, в Адском краю: «%s»" % [str(rainy), line])


## Карточка длинная, а экран — телефон лёжа: строки прокручиваются, «Играть» на экране. Раньше кнопка уходила за край,
## а другой на карточке нет.
func _long_card() -> void:
	var scale0: float = UI.ui_scale
	var touch0: bool = UI.touch_on
	var canvas0: Vector2 = UI.force_canvas
	var rows: Array = [["С возвращением! Тебя не было 14 ч.", IDs.I.NONE]]
	for i in Away.ROWS_MAX:
		rows.append(["Зовёт Пушистик · червь — голоден: положи яблоки или тыкву в кормушку рядом с норой, строка %d." % (i + 1), IDs.I.COAL])
	var off: Array = []
	var seen: Array = []
	for canvas in [Vector2(1600, 720), Vector2(1280, 590), Vector2(720, 1500), Vector2(1280, 720)]:
		UI.touch_on = canvas.x != 1280.0 or canvas.y != 720.0
		UI.force_canvas = canvas
		UI.set_ui_scale(2.5 if UI.touch_on else 1.0, false)
		UI.pause.show_away(rows)
		for i in 3:
			await get_tree().process_frame
		var screen := Rect2(Vector2.ZERO, UI.pause.root.size)
		var button: Rect2 = Rect2(UI.pause.away_button.global_position, UI.pause.away_button.size)
		var last: Control = UI.pause.away_rows.get_child(-1)
		if not screen.encloses(button) or not screen.encloses(Rect2(UI.pause.title_label.global_position, UI.pause.title_label.size)):
			off.append("%s: кнопка %s, экран %s" % [canvas, button, screen.size])
		UI.pause.away_scroll.ensure_control_visible(last)
		await get_tree().process_frame
		var window := Rect2(UI.pause.away_scroll.global_position, UI.pause.away_scroll.size).grow(1.0)
		if not window.encloses(Rect2(last.global_position, last.size)):
			seen.append("%s: последняя строка %s, окно %s" % [canvas, last.get_global_rect(), window])
		UI.pause.close()
	ok("семь длинных строк: «Играть» и заголовок на экране — телефон лёжа, маленький, стоя и монитор", off.is_empty(), " | ".join(PackedStringArray(off)))
	ok("до последней строки можно долистать", seen.is_empty(), " | ".join(PackedStringArray(seen)))
	UI.touch_on = touch0
	UI.force_canvas = canvas0
	UI.set_ui_scale(scale0, false)
	UI.pause.show_away(rows.slice(0, 3))
	await get_tree().process_frame
	await get_tree().process_frame
	ok("карточка короткая — прокрутки нет", UI.pause.away_rows.size.y <= UI.pause.away_scroll.size.y + 1.0,
			"строки %.0f, окно %.0f" % [UI.pause.away_rows.size.y, UI.pause.away_scroll.size.y])
	UI.pause.close()


# ---------------------------------------------------- НЕ УХОДИЛ, МАСТЕРСКАЯ

func _short_and_creative(at: Dictionary) -> void:
	var tree: int = int(at["tree"])
	Game.flora[tree] = 0
	var stamp: int = 1_800_000_000
	Away.now_override = stamp + 300
	UI.hud.clear_notes()
	var quiet: Array = Away.welcome(stamp)
	ok("вышел на пять минут — мир прежний и молчит", quiet.is_empty() and Game.flora_at(tree) == 0
			and not note_has("С возвращением"))
	Away.now_override = stamp + 7200
	Game.creative = true
	var creative: Array = Away.welcome(stamp)
	Game.creative = false
	ok("мастерская не отдыхает: там всё есть и так", creative.is_empty() and Game.flora_at(tree) == 0)


# ------------------------------------------------------------ НАСТОЯЩИЙ ФАЙЛ

func _real_file() -> void:
	var slot0: String = Save.slot
	Save.remove(SLOT)
	var saved: bool = Save.save_game(SLOT)
	var stamp: int = Away.stamp_of(Save.path_for(SLOT))
	var real: int = int(Time.get_unix_time_from_system())
	ok("время записи слота читается с диска", saved and stamp > 0 and absi(real - stamp) <= 5,
			"файл %d, сейчас %d" % [stamp, real])
	# Вернулись через два часа: загрузка, как из меню «Загрузить», — и мир отдыхал.
	Away.now_override = stamp + 7200
	UI.hud.clear_notes()
	var loaded: bool = Save.load_game(SLOT)
	await wait(0.2)
	# Файл записан после возвращения (_came_back): деревья героя прожили в нём двенадцать смен.
	ok("посаженные деревья пережили возвращение и загрузку: стоят на местах, взрослые", _planted.size() == 2
			and _planted_grown() == 2, "на месте %d из %d: %s" % [_planted_grown(), _planted.size(), _planted_said()])
	var report: Array = Away.welcome(stamp)
	ok("загрузка сохранения через два часа: мир отдыхал, строки в ленте", loaded and not report.is_empty()
			and is_equal_approx(Away.rested, float(Balance.AWAY_MAX_DAYS) * Balance.DAY_LENGTH) and note_has("С возвращением"),
			"строк %d, отдых %.0f с" % [report.size(), Away.rested])
	# И ещё одно возвращение с записью и загрузкой: время посадки в минус не уходит.
	var again: bool = Save.save_game(SLOT) and Save.load_game(SLOT)
	await wait(0.2)
	ok("второе возвращение, запись и загрузка — деревья героя на местах", again and _planted_grown() == 2,
			"на месте %d: %s" % [_planted_grown(), _planted_said()])
	Save.remove(SLOT)
	Save.slot = slot0
	_old_files()


## Посаженное героем дерево в клетке c (null — его там нет).
func _planted_at(c: Vector2i) -> Plant:
	for p in World.plants:
		if is_instance_valid(p) and (p as Plant).alive and (p as Plant).kind == "apple" \
				and World.world_to_cell((p as Plant).global_position) == c:
			return p
	return null


## Сколько деревьев героя стоит на местах взрослыми — с записью, которая останется в сохранении.
func _planted_grown() -> int:
	var n: int = 0
	for c in _planted:
		var p: Plant = _planted_at(c)
		if p != null and p.grown() and (p.born >= 0.0 or is_equal_approx(p.born, Plant.BORN_GROWN)):
			n += 1
	return n


func _planted_said() -> String:
	var parts: PackedStringArray = PackedStringArray()
	for c in _planted:
		var p: Plant = _planted_at(c)
		parts.append("%s: %s" % [str(c), ("посажено %.1f" % p.born) if p != null else "нет"])
	return ", ".join(parts)


## Время посадки не уходит в минус; запись с минусом из файла версий 0.68.0–0.69.0 читается как
## «посажено взрослым», запись −1 (дерево генератора, которого тут больше нет) — пропускается.
func _old_files() -> void:
	var now: float = Game.game_time
	ok("время посадки после отдыха: не меньше нуля — прежнее, выросшее — «посажено взрослым», росток — с нуля",
			is_equal_approx(Away.planted_born(100.0, 200.0), 100.0)
			and is_equal_approx(Away.planted_born(-10.0, now + 5.0), Plant.BORN_GROWN)
			and Away.planted_born(-10.0, now + 20.0) == 0.0)
	ok("запись о времени посадки из файла: минус, которого быть не должно, — «посажено взрослым»",
			is_equal_approx(World.spec_born(-1234.5), Plant.BORN_GROWN) and is_equal_approx(World.spec_born(-1.0), -1.0)
			and is_equal_approx(World.spec_born(Plant.BORN_GROWN), Plant.BORN_GROWN) and is_equal_approx(World.spec_born(7.5), 7.5))
	# Файл 0.68.0: у посаженной яблони время посадки −1234,5. Свободные клетки травы — у лагеря.
	var spots: Array = []
	for dx in range(40, 220):
		var x: int = World.beacon_cell.x + dx
		if World.plant_denial("apple", Vector2i(x, World.surface[x] - 1)) == "":
			if spots.is_empty() or x - (spots[spots.size() - 1] as Vector2i).x >= 8:
				spots.append(Vector2i(x, World.surface[x]))
		if spots.size() >= 2:
			break
	if spots.size() < 2:
		ok("нашлись две свободные клетки травы", false)
		return
	var lost: Vector2i = spots[0]
	var wild: Vector2i = spots[1]
	var specs: Array = World.plant_specs()
	specs.append(["apple", lost.x, lost.y, -1234.5, true])
	specs.append(["apple", wild.x, wild.y, -1.0, true])
	World.apply_plant_specs(specs)
	Game._ensure_flora()
	var back: Plant = _planted_at(lost)
	ok("дерево героя из такого файла возвращается взрослым и остаётся в сохранении; запись −1 пропущена",
			back != null and back.grown() and is_equal_approx(back.born, Plant.BORN_GROWN) and _planted_at(wild) == null,
			"посажено %s" % (str(back.born) if back != null else "нет"))
	if back != null:
		back.alive = false
