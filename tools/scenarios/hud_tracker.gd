extends ScenarioBase
## HUD: трекер цели, отсчёт ночи, вентиляции на миникарте
## и FX угрозы (ADR-001 § 4.1, § 4.3, § 4.7; #34). Всё проверяется по
## состоянию HUD/WorldFX, а не по скриншоту:
##  * карточка «Сейчас»: этап 1 — «Поставь горелку» 0/1; смена этапа
##    (Game.set_objective_stage, сигнал objective_changed) — новая карточка
##    в тот же кадр-два и перерисовка; текст каждой цели каждой главы ≤ 6 слов;
##  * отсчёт: в сумерках — целые секунды до ночи, днём и ночью — нет; HUD
##    перерисовывается раз в секунду, а не каждый кадр; в мире, где ночью никто не
##    придёт (ни теней, ни ниндзя, ни птицы), отсчёта нет, с одной птицей — есть;
##  * героя сняли со сцены посреди кадра (хост ушёл, а меню ещё не пришло) — карточка
##    пережидает этот кадр без ошибок;
##  * миникарта: вентиляции только под открытым туманом;
##  * миникарта: решётка (#31) рисуется решёткой, сломанная — сразу снова вентиляцией;
##  * FX: Threat.vent_warning → пар и потом пусто; spawn_arc и World.pharos_fired →
##    дуга, ни одного нового узла.

const FRAMES_SETTLE: int = 3


func run() -> void:
	stand_in_corridor(6)   # герой на bx+7
	clear_input()
	var hud: HUD = UI.hud
	var fx: WorldFX = UI.world_fx
	ok("HUD и эффекты на месте", hud != null and fx != null)
	if hud == null or fx == null:
		finish()
		return
	await _frames(hud, FRAMES_SETTLE)
	# Все маршруты исследованы, склада нет — остаётся проект сигнала.
	Game.voyage.visited = PackedStringArray(Biomes.ORDER)
	Game.help_hidden = true
	await wait_until(func() -> bool: return hud.card_text == "Поставь горелку", 1.5)
	await _tracker(hud)
	_gone(hud)
	await _countdown(hud)
	await _minimap(hud)
	await _fx(fx)
	finish()


## Подождать n кадров HUD (а не секунд: первый кадр бывает длинным).
func _frames(hud: HUD, n: int) -> void:
	var f0: int = hud.stat_frames
	await wait_until(func() -> bool: return hud.stat_frames >= f0 + n, 5.0)


# ------------------------------------------------------------ ТРЕКЕР

func _tracker(hud: HUD) -> void:
	ok("этап 1 — карточка «Поставь горелку»", hud.tracker_stage == 1
			and hud.card_text == "Поставь горелку" and hud.card_have == 0 and hud.card_need == 1,
			"«%s» %d/%d" % [hud.card_text, hud.card_have, hud.card_need])
	ok("текст карточки не длиннее 6 слов", hud.card_text.split(" ", false).size() <= 6, "«%s»" % hud.card_text)
	var r0: int = hud.stat_redraws
	Game.stats_ore = 3
	Game.set_objective_stage(2)
	await _frames(hud, 2)
	ok("этап 2 — карточка «Накопай руды»", hud.tracker_stage == 2
			and hud.card_text == "Накопай руды" and hud.card_have == 3
			and hud.card_need == Balance.FREE_ORE_NEED and hud.card_icon == IDs.I.COAL,
			"«%s» %d/%d" % [hud.card_text, hud.card_have, hud.card_need])
	ok("смена этапа → HUD перерисован", hud.stat_redraws > r0, "%d → %d" % [r0, hud.stat_redraws])
	Game.set_objective_stage(4)
	await _frames(hud, 2)
	# § 13: на этапе дуг карточка называет следующую постройку. Ядро ещё в сундуке лагеря.
	ok("этап 4 без ядра — карточка «Возьми ядро из сундука»", hud.tracker_stage == 4
			and hud.card_text == "Возьми ядро из сундука" and hud.card_icon == IDs.I.RAINBOW_CORE
			and hud.card_need == 1,
			"«%s» иконка %d, %d/%d" % [hud.card_text, hud.card_icon, hud.card_have, hud.card_need])
	_build_steps()
	ok("этап 4: строка замера — дуги 0/6", hud.tracker_detail.begins_with("дуги 0/6"),
			"«%s»" % hud.tracker_detail)
	# Остаток внутри удержания. 125 с было «ещё не прошло 55» при полоске 180.
	# После RELAY_TIME = 90 HUD делает max(0, 90−125) и карточка врёт 0/90 (#246).
	var left: int = mini(45, int(Balance.RELAY_TIME) - 1)
	Game.relay_timer = float(left)
	Game.relay_active = true
	Game.set_objective_stage(6)
	await _frames(hud, 2)
	ok("этап 6: «Держись у ядра», счётчик до эвакуации", hud.card_text == "Держись у ядра"
			and hud.card_have == int(Balance.RELAY_TIME) - left and hud.card_need == int(Balance.RELAY_TIME),
			"«%s» %d / %d" % [hud.card_text, hud.card_have, hud.card_need])
	Game.relay_timer = 0.0
	Game.relay_active = false
	Game.stats_ore = 0
	Game.set_objective_stage(0)
	await _frames(hud, 2)
	ok("этап сброшен → снова карточка этапа 1", hud.tracker_stage == 1
			and hud.card_text == "Поставь горелку", "«%s»" % hud.card_text)
	_card_words(hud)


## Цепочка «накопал → сделал → поставил» (ADR-005 § 13): чистые функции Game.
func _build_steps() -> void:
	var b0: Dictionary = Game.burner_step_for(false, false, 0, 1, 0)
	var b1: Dictionary = Game.burner_step_for(false, false, 0, 4, 1)
	var b2: Dictionary = Game.burner_step_for(false, false, 0, 4, 2)
	var b3: Dictionary = Game.burner_step_for(false, false, 1, 0, 0)
	var b4: Dictionary = Game.burner_step_for(false, true, 0, 0, 0)
	var b5: Dictionary = Game.burner_step_for(true, true, 0, 0, 0)
	ok("горелка: камень → глина → сделай → поставь → уголь → готово",
			String(b0.get("text")) == "Накопай 4 камня" and int(b0.get("have")) == 1
			and String(b1.get("text")) == "Накопай 2 глины"
			and String(b2.get("text")) == "Сделай горелку"
			and String(b3.get("text")) == "Поставь горелку у базы"
			and String(b4.get("text")) == "Положи уголь в горелку" and b5.is_empty(),
			"%s | %s | %s | %s | %s" % [b0.get("text"), b1.get("text"), b2.get("text"), b3.get("text"), b4.get("text")])
	var need: int = Game.CORE_ARCS_FREE
	var a0: Dictionary = Game.arc_step_for(0, need, true, 0, 0, 0, 0)
	var a1: Dictionary = Game.arc_step_for(1, need, true, 0, 0, 0, 0)
	var a2: Dictionary = Game.arc_step_for(1, need, true, 0, Beams.G, 0, 0)
	var a3: Dictionary = Game.arc_step_for(3, need, false, 0, 0, 0, 0)
	var a4: Dictionary = Game.arc_step_for(3, need, true, 0, 0, 0, 0)
	var a5: Dictionary = Game.arc_step_for(3, need, true, 1, 0, 0, 0)
	var a6: Dictionary = Game.arc_step_for(1 | 2 | 8, need, true, 1, 0, 0, 0)
	var a7: Dictionary = Game.arc_step_for(need, need, true, 1, 0, 0, 0)
	ok("дуги по порядку: красный, зелёный, чертёж, смеситель, жёлтый, кристалл, все",
			String(a0.get("text")) == "Направь красный луч в ядро"
			and String(a1.get("text")) == "Накопай медную руду"
			and String(a2.get("text")) == "Направь зелёный луч в ядро"
			and String(a3.get("text")) == "Найди чертёж смесителя"
			and String(a4.get("text")) == "Сделай смеситель"
			and String(a5.get("text")) == "Смешай красный и зелёный"
			and String(a6.get("text")) == "Накопай кристалл в глубине" and a7.is_empty(),
			"%s | %s | %s | %s | %s | %s" % [a0.get("text"), a1.get("text"), a3.get("text"),
					a4.get("text"), a5.get("text"), a6.get("text")])
	var long: Array = []
	for d in [b0, b1, b2, b3, b4, a0, a1, a2, a3, a4, a5, a6]:
		if String(d.get("text", "")).split(" ", false).size() > 6:
			long.append(String(d.get("text")))
	ok("шаги постройки — не длиннее 6 слов", long.is_empty(), str(long))


## Каждая цель каждой главы — не длиннее 6 слов на карточке (#160).
func _card_words(hud: HUD) -> void:
	var long: Array = []
	for id in Campaign.CHAPTERS:
		var m: Mission = Campaign.create(id)
		if m == null:
			long.append(id)
			continue
		for st in m.stages():
			for g in st.get("goals", []):
				var words: String = hud._card_words(String(g[0]), HUD.CARD_WORDS)
				if words.split(" ", false).size() > 6:
					long.append("%s: «%s»" % [id, words])
		m.free()
	ok("текст карточки ≤ 6 слов у каждой цели каждой главы", long.is_empty(), ", ".join(long))


## Хост ушёл: сцена игры снята с дерева, герой ещё жив, а меню придёт в следующем кадре. Кадр HUD между
## ними искал памятник вокруг героя, у которого нет дерева, — SCRIPT ERROR и красный mp_lobby.
func _gone(hud: HUD) -> void:
	var hero = hud.player
	var gone: Node2D = Node2D.new()
	hud.player = gone
	hud._state_t = 0.0
	var before: String = hud.card_text
	hud._process(0.01)
	ok("герой не на сцене — HUD ждёт, карточку не считает", hud._state_t == 0.0 and hud.card_text == before,
			"%.2f «%s»" % [hud._state_t, hud.card_text])
	hud.player = hero
	gone.free()


# ------------------------------------------------------------ ОТСЧЁТ ДО НОЧИ

func _countdown(hud: HUD) -> void:
	var t_save: float = Game.time_of_day
	ok("днём отсчёта нет", hud.night_countdown == -1, str(hud.night_countdown))
	Game.time_of_day = Balance.DUSK_START + 0.5 * (Balance.NIGHT_START - Balance.DUSK_START)
	await _frames(hud, 2)
	var want: int = ceili(Balance.PLAY_DUSK / 2.0)
	ok("в сумерках — секунды до ночи", hud.night_countdown > 0 and absi(hud.night_countdown - want) <= 1,
			"HUD %d, ожидали %d" % [hud.night_countdown, want])
	# Отсчёт идёт и HUD перерисовывается по секундам, а не каждый кадр.
	# Покадровые анимации HUD убираем из окна замера: затухание подсказки
	# управления (game_time 16–22 с), уведомлений (Game шлёт «Цель 1/3» после
	# сброса этапа) и вспышки урона.
	Game.game_time = maxf(Game.game_time, 30.0)
	hud.notes.clear()
	hud.damage_flash = 0.0
	await _frames(hud, 3)
	var c0: int = hud.night_countdown
	var r0: int = hud.stat_redraws
	var f0: int = hud.stat_frames
	await wait(2.2)
	var redraws: int = hud.stat_redraws - r0
	var frames: int = hud.stat_frames - f0
	ok("отсчёт уменьшается", hud.night_countdown <= c0 - 1 and hud.night_countdown >= c0 - 3,
			"%d → %d" % [c0, hud.night_countdown])
	ok("отсчёт перерисовывает HUD по секундам", redraws >= 1 and (redraws <= 8 or redraws * 3 < frames),
			"перерисовок %d за %d кадров" % [redraws, frames])
	var calm: bool = _pack_nights(false)
	await _frames(hud, 2)
	ok("ночью никто не придёт — отсчёта нет", calm and WorldPack.calm_nights() and hud.night_countdown == -1,
			str(hud.night_countdown))
	var bird: bool = _pack_nights(true)
	await _frames(hud, 2)
	ok("придёт одна птица — отсчёт есть", bird and not WorldPack.calm_nights() and hud.night_countdown > 0,
			str(hud.night_countdown))
	WorldPack.clear()
	Game.time_of_day = Balance.NIGHT_START + 0.02
	await _frames(hud, 2)
	ok("ночью отсчёта нет", hud.night_countdown == -1, str(hud.night_countdown))
	Game.time_of_day = t_save
	await _frames(hud, 2)


## Файл мира без теней и ниндзя, как у трёх наших миров; birds — прилетает ли большая птица. Меняются только
## правила: сам мир стоит прежний.
func _pack_nights(birds: bool) -> bool:
	return WorldPack.apply_text(JSON.stringify({"format": WorldPack.FORMAT, "id": "calm", "title": "Тихий мир",
			"rules": {"phantoms": false, "mobs": {"ninja": false, "worm": false, "birds": birds, "giant": false}}})) == ""


# ------------------------------------------------------------ МИНИКАРТА

func _minimap(hud: HUD) -> void:
	# Сдвигаем героя на пару пикселей миникарты — слой карты перерисуется.
	var r0: int = hud.stat_map_redraws
	stand_in_corridor(14)
	await _frames(hud, 3)
	await wait_until(func() -> bool: return hud.stat_map_redraws > r0, 2.0)
	var want: int = 0
	for v in World.vents:
		if hud.map_explored_at(v):
			want += 1
	ok("на миникарте нарисованы открытые вентиляции", hud.stat_map_vents + hud.stat_map_grates == want,
			"нарисовано %d+%d, открытых %d из %d" % [hud.stat_map_vents, hud.stat_map_grates, want, World.vents.size()])
	ok("вентиляция базы видна на миникарте", want >= 1, "%d" % want)
	# Вентиляция в закрытой пещере: в тумане её на карте нет, открыли — есть.
	var hidden: Vector2i = _unexplored_cell()
	ok("нашлась закрытая клетка для вентиляции", hidden.x >= 0, str(hidden))
	if hidden.x < 0:
		return
	World.vents.append(hidden)
	r0 = hud.stat_map_redraws
	await wait_until(func() -> bool: return hud.stat_map_redraws > r0, 2.5)   # сверка раз в 1 с
	ok("новая вентиляция в тумане на карте не видна", hud.stat_map_vents + hud.stat_map_grates == want,
			"нарисовано %d+%d, ожидали %d" % [hud.stat_map_vents, hud.stat_map_grates, want])
	r0 = hud.stat_map_redraws
	World.reveal_around(hidden, 6)
	await wait_until(func() -> bool: return hud.stat_map_redraws > r0, 2.0)
	ok("туман открыт — вентиляция на карте", hud.stat_map_vents + hud.stat_map_grates == want + 1,
			"нарисовано %d+%d, ожидали %d" % [hud.stat_map_vents, hud.stat_map_grates, want + 1])
	World.vents.erase(hidden)

	# Решётка (#31): открытая вентиляция → решётка на карте; копатель сломал —
	# снова вентиляция, и сразу (World.grate_broken), без ожидания сверки.
	var gv: Vector2i = Vector2i(-1, -1)
	for v in World.vents:
		if hud.map_explored_at(v) and not World.is_vent_sealed(v):
			gv = v
			break
	ok("есть открытая вентиляция под решётку", gv.x >= 0, str(gv))
	if gv.x < 0:
		return
	var open_n: int = 0
	for v in World.vents:
		if hud.map_explored_at(v):
			open_n += 1
	World.set_tile(gv.x, gv.y, IDs.T.VENT_GRATE)
	ok("решётка поставлена (World.vents_sealed)", World.is_vent_sealed(gv))
	await wait_until(func() -> bool: return hud.stat_map_grates == 1, 2.5)   # сверка раз в 1 с
	ok("решётка на миникарте", hud.stat_map_grates == 1 and hud.stat_map_vents == open_n - 1,
			"решёток %d, вентиляций %d (открытых всего %d)" % [hud.stat_map_grates, hud.stat_map_vents, open_n])
	ok("решётку сломали", World.damage_grate(gv, Balance.GRATE_HP + 1.0))
	# Сигнал grate_broken → сверка в следующем кадре HUD, перерисовка — в том же.
	for k in 4:
		await get_tree().process_frame
	ok("сломанная решётка ушла с миникарты за 4 кадра", hud.stat_map_grates == 0
			and hud.stat_map_vents == open_n, "решёток %d, вентиляций %d" % [hud.stat_map_grates, hud.stat_map_vents])


## Клетка глубоко под землёй, чей пиксель миникарты ещё под туманом.
func _unexplored_cell() -> Vector2i:
	for x in range(8, World.W - 8, 23):
		for y in range(World.H - 12, World.surface[x] + 6, -7):
			var c: Vector2i = Vector2i(x, y)
			if not UI.hud.map_explored_at(c) and not World.is_explored(c):
				return c
	return Vector2i(-1, -1)


# ------------------------------------------------------------ FX

func _fx(fx: WorldFX) -> void:
	var nodes0: int = get_tree().get_node_count()
	var vent: Vector2i = World.vents[World.vents.size() - 1]
	var w0: int = fx.stat_vent_warnings
	Threat.vent_warning.emit(vent)
	ok("vent_warning → вентиляция «выдыхает»", fx.stat_vent_warnings == w0 + 1 and fx.steam_vents.size() >= 1,
			"выдохов %d" % fx.steam_vents.size())
	await wait(0.4)
	ok("пар идёт", fx.steams.size() > 0, "клубов %d" % fx.steams.size())
	var lim: Dictionary = fx.get_script().get_script_constant_map()
	await wait_until(func() -> bool: return fx.steams.is_empty() and fx.steam_vents.is_empty(),
			Balance.VENT_TELEGRAPH + float(lim["STEAM_LIFE"]) + 1.5)
	ok("пар рассеялся", fx.steams.is_empty() and fx.steam_vents.is_empty(), "клубов %d" % fx.steams.size())
	ok("лимит пара соблюдён", fx.peak_steams <= int(lim["MAX_STEAM"]), "пик %d" % fx.peak_steams)

	var a0: int = fx.stat_arcs
	fx.spawn_arc(player.global_position, player.global_position + Vector2(60, -20))
	ok("spawn_arc → дуга", fx.arcs.size() == 1 and fx.stat_arcs == a0 + 1)
	# Глобальный World.pharos_fired (#167) — ровно одна дуга на выстрел.
	World.pharos_fired.emit(player.global_position, player.global_position + Vector2(-50, 0), Color.RED)
	ok("World.pharos_fired → дуга", fx.stat_arcs == a0 + 2, "дуг выпущено %d" % (fx.stat_arcs - a0))
	await wait(0.4)
	ok("дуги гаснут", fx.arcs.is_empty(), "дуг %d" % fx.arcs.size())
	ok("FX не создаёт узлов", get_tree().get_node_count() == nodes0,
			"%d → %d" % [nodes0, get_tree().get_node_count()])
