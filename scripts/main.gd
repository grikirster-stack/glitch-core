extends Node2D
## Точка входа: генерация мира, игрок, световой цикл. Волны фантомов ведёт Threat (#27).

var player: Player
var world_fx: WorldFX
var tint: CanvasModulate
var end_screen: EndScreen
var seed_value: int = 0
var _shot_taken: bool = false
var _args: PackedStringArray = PackedStringArray()
## Режим сценария: директор угрозы молчит, фантомов создаёт сам сценарий.
var scenario_mode: bool = false
## День на момент гибели. Если за время возрождения уже рассвело, второй день не пропускаем.
var _day_at_death: int = 0


func _ready() -> void:
	_args = OS.get_cmdline_user_args()
	MachineIcons.bake(get_tree())   # иконки построек — их вид в мире (не в headless)
	if _net_boot():   # СЕТЬ (ADR-002): меню или вход по сети — мир позже (_start)
		return
	_start()


func _start() -> void:
	seed_value = randi()
	for a in _args:
		if a.begins_with("--seed="):
			seed_value = int(a.substr(7))
	# КАМПАНИЯ (ADR-004): глава — на своём мире. Клиент берёт сид у хоста (он тот же).
	var mission_id: String = _mission_arg()
	if mission_id != "" and not Net.is_client():
		seed_value = Campaign.SEED

	# Список сценариев печатаем до генерации мира — так быстрее.
	var scenarios: Array = _scenario_args()
	if scenarios.has("list"):
		_print_scenarios()
		get_tree().quit(0)
		return

	# Печать лора по сиду для ревью текста (мир не нужен, поэтому до его генерации):
	# godot --headless --path . -- --lore-dump --seed=31337
	if _args.has("--lore-dump"):
		load("res://tools/lore_dump.gd").dump(seed_value)
		get_tree().quit(0)
		return

	# Свой мир сервера (docs/world-packs.md): клиент — текст из приветствия хоста, хост и
	# одиночная — файл --world=. --pack-reference печатает справку для ЛЛМ и выходит.
	if not _apply_world_pack():
		return
	# Сид из файла мира (world.seed): автор подобрал его под свои постройки. Флаг --seed=
	# главнее; клиент берёт сид хоста (он уже в _args, _net_session_args).
	if WorldPack.active() and WorldPack.world_seed() >= 0 and not Net.is_client() and mission_id == "":
		var seed_given: bool = false
		for a in _args:
			if a.begins_with("--seed="):
				seed_given = true
		if not seed_given:
			seed_value = WorldPack.world_seed()

	Game.reset_run()
	Game.rivalry_pilot = _args.has("--rivalry-pilot")
	# Ярмарка — правило нового мира (ADR-034); у загруженного мира оно придёт из файла.
	if not Net.is_client() and mission_id == "":
		Game.fair_rule = Game.NeighborFair.rule_from(Net.session, PackedStringArray(_args))
	Threat.reset()
	if Net.is_client():
		Game.apply_welcome(Net.session)   # карта из мастерской у хоста (#1532): рыбки — в кошелёк карты
	# Названное сохранение («Сохранить как…») дальше пишется в свой слот; новая игра, глава
	# и сеть — в основной: загруженный чужой мир не затрёт свой.
	Save.enter_slot(String(Net.session.get("load", "")) if String(Net.session.get("mode", "")) == "single" else "")
	# Мастерская (ADR-011): меню называет номер слота — новая мастерская пишется в него сразу.
	# Из файла флаг вернётся сам (Game.load_state): и из экрана мастерской, и из «Загрузить».
	var workshop: int = int(Net.session.get("creative", 0)) if String(Net.session.get("mode", "")) == "single" else 0
	if workshop > 0:
		Game.creative = true
		Save.slot = Creative.slot(workshop)
		Save.title = Creative.title(workshop)
		# Холст новой мастерской (этап М4): файл мира с настройками генератора. У мастерской
		# из сохранения он придёт из файла сам, как у любого своего мира.
		var canvas: String = String(Net.session.get("canvas", ""))
		if canvas != "" and not Net.session.has("load"):
			var canvas_err: String = WorldPack.apply_text(Creative.canvas_text(canvas,
					String(Net.session.get("biome", Biomes.MEADOW))))
			if canvas_err != "":
				print("МАСТЕРСКАЯ: холст «%s» не применился: %s" % [canvas, canvas_err])
	if workshop <= 0 and mission_id == "":
		_enter_daily()   # МИР ДНЯ (ADR-023): новый мир дня — в свой названный слот
	# Биом (котолёт): новая игра — Мурград; клиент — мир хоста (биом из приветствия).
	World.biome = String(Net.session.get("biome", Biomes.MEADOW)) if Net.is_client() else Biomes.MEADOW
	if WorldPack.active() and not Net.is_client():
		World.biome = WorldPack.biome()   # базовый биом своего мира
	# Край дня (ADR-023, § 9): меню начало новый мир с номером-субботой — он в краю недели.
	var krai: String = _krai_of_session(mission_id, workshop)
	if krai != "":
		World.biome = krai
	# Новая мастерская (#1523): в краю, который выбрали в меню. Ровная площадка знает край сама —
	# её файл мира уже применён.
	var shop_biome: String = Creative.start_biome(Net.session) if workshop > 0 else ""
	if shop_biome != "" and not WorldPack.active():
		World.biome = shop_biome
	for a in _args:
		if a.begins_with("--biome=") and Biomes.is_known(a.substr(8)):   # для кадров и сценариев
			World.biome = a.substr(8)
		# Вселенная на своём сервере (docs/rocket.md, этап 4): процесс на биом.
		elif a.begins_with("--universe="):
			Universe.uname = a.substr(11).strip_edges()
		elif a.begins_with("--universe-port="):
			Universe.base_port = int(a.substr(16))
		elif a.begins_with("--universe-sleep="):
			Universe.sleep_after = maxf(5.0, float(a.substr(17)))
	# Двор у Большого дерева (ADR-012): в мире главы у лагеря стоит площадка главы — дерево
	# не ставим. Клиент знает главу из приветствия: его мир совпадает с миром хоста.
	World.yard_skip = mission_id != ""
	if mission_id == "post_snow" and not Net.is_client():
		World.biome = Biomes.SNOW
		seed_value = Biomes.world_seed(Campaign.SEED, Biomes.SNOW)
	# Хост, который сразу поднимет мир из сохранения (_net_load_save), строит мир его сида и с
	# деревней там, где она стояла в файле: Save.apply тогда не строит мир второй раз. У
	# выделенного сервера это секунда старта из двадцати, которые даёт службе автообновление
	# (tools/server/autoupdate.py, #960). Файл не читается — мир строится, как раньше.
	var saved: Dictionary = _boot_save_world() if mission_id == "" else {}
	var village_force: int = World.village_force
	if not saved.is_empty():
		seed_value = int(saved["seed"])
		if int(saved["village_mode"]) >= 0:
			World.village_force = int(saved["village_mode"])
	World.generate(seed_value)
	World.village_force = village_force
	Game.tasks_total = World.terminals.size()
	Game.voyage.reset()   # сид дома и биом — от только что построенного мира
	if krai != "":
		# Номер мира края — дата: по нему меню, журнал и задание дня узнают мир дня (§ 9).
		Game.voyage.home_seed = int(Net.session.get("home", World.world_seed))
	# Проверка файла мира (для автора и ЛЛМ): сводка, предупреждения, картинка — и выход.
	# godot --headless --path . -- --pack-check=worlds/x.json [--pack-preview=x.png] [--seed=N]
	for a in _args:
		if a.begins_with("--pack-check="):
			PackReport.run(_args)
			get_tree().quit(0)
			return
		# Ревизия экономики (tools/economy_audit.py): перепись миров биомов и таблиц — и выход.
		if a.begins_with("--economy-dump="):
			load("res://tools/economy_dump.gd").run(_args, seed_value)
			get_tree().quit(0)
			return
	for a in _args:
		if a.begins_with("--home-seed="):   # процесс биома вселенной: сиды от дома
			Game.voyage.home_seed = int(a.substr(12))

	var sky: SkyBackdrop = SkyBackdrop.new()
	add_child(sky)

	world_fx = WorldFX.new()
	add_child(world_fx)
	UI.world_fx = world_fx
	UI.fireworks = FireworkFx.new()   # салют и след фейерверка (элитры)
	add_child(UI.fireworks)
	add_child(FogLayer.new())   # туман войны (#59), поверх мира и WorldFX

	tint = CanvasModulate.new()
	add_child(tint)
	add_child(Emission.new())   # слой эмиссии (ADR-003 V3): свечение не темнеет под tint
	add_child(GlitchFx.new())   # глитч по событию и «меньше глитча» (ADR-003 V7, #108)
	add_child(StrangeFolk.new())   # странные существа: изредка приходят посмотреть на героя (docs/strange_folk.md)
	add_child(StarEcho.new())

	player = Player.new()
	player.look = int(Net.local_profile.get("look", 0)) & 0xFFFF   # вид из профиля (MP-B, #87)
	# Навыки котика (Skills) — из профиля. Сценарии и автотест — без них: прокачка игрока
	# не должна менять замеры.
	Game.bag_limit = scenarios.is_empty() and not _args.has("--test") and not _net.has("scenario")
	FashionShow.reset()   # показ в Мурграде (ADR-010, А5): мир новый — его жители наряда ещё не видели
	if Game.bag_limit:
		player.apply_skills(Skills.load_profile())
		# Свой рисунок из ателье (ADR-010) — тоже из профиля и тоже не в проверках: рисунок
		# игрока не должен попадать в их кадры. С ним — нитки света (LightThreads) и блестящие.
		player.threads = Atelier.read_light()
		player.set_hat(Atelier.read_hat())   # шапка (ADR-010, А4) — та же, что в ателье
		player.set_chest(Atelier.read(), player.threads, Atelier.read_shine())
		# Наряд работникам (ADR-010, А4): вышивка на фартуках работников героя. В сетевой игре его
		# же потом кладёт NetPlayers._dress_own — тот, что ушёл хосту в приветствии.
		Workers.local_crew = Atelier.runs(Atelier.crew_cells(), 0, Atelier.read_shine())
	else:
		Workers.local_crew = []
	# Правила проката (docs/ski.md): флаги --rentals=N и --rent-time=МИН важнее всего; без них
	# выделенному серверу — умолчания, своей игре — настройка «Прокатов на карте». Сценарии
	# и автотест настройку игрока не читают: она не должна менять проверки.
	var own_rentals: int = Balance.RENTALS_MAX
	if Game.bag_limit and not bool(_net.get("dedicated", false)):
		own_rentals = Profile.read_rentals()
	var rent_rules: Dictionary = SkiRental.rules_for_host(_args, own_rentals)
	Game.rentals_max = int(rent_rules["max"])
	Game.rent_minutes = int(rent_rules["minutes"])
	_net_hero(player)   # СЕТЬ (ADR-002): роль своего героя — до _ready (камера только у своего)
	player.add_to_group("player")
	add_child(player)
	player.global_position = World.spawn_point
	# Метка постоянной базы (ADR-006 § 4, #315): в мире, не в HUD.
	var mark := BaseMark.new()
	mark.name = "BaseMark"
	add_child(mark)
	add_child(LetterMarks.new())   # письма Первой семёрки в чужих краях: конверты и листок (ADR-039)
	Game.player = player
	UI.bind(player)
	if mission_id != "" and not Net.is_client():
		Campaign.start(self, mission_id)   # база главы, время, первый этап — до набора героя
	elif mission_id != "":
		Campaign.net_apply({"id": mission_id})   # клиент: марионетка, состояние — со снимком

	# ASCII-карта окрестностей базы (с --mission= — с базой главы) для проектирования глав:
	# godot --headless --path . -- --map-dump --seed=31337 [--mission=siege]
	if _args.has("--map-dump"):
		load("res://tools/campaign_map.gd").dump(_args)
		get_tree().quit(0)
		return
	# Перепись руды для баланса (ADR-005): жилы и столбцы бура.
	# godot --headless --path . -- --ore-census --seed=31337 [--days=10]
	if _args.has("--ore-census"):
		load("res://tools/ore_census.gd").dump(_args)
		get_tree().quit(0)
		return

	# Экран финала/смерти — в своём CanvasLayer поверх HUD (#32): под Node2D сцены
	# он рисовался в мировых координатах и уходил под туман войны.
	var end_layer: CanvasLayer = CanvasLayer.new()
	end_layer.layer = EndScreen.LAYER
	add_child(end_layer)
	end_screen = EndScreen.new()
	end_layer.add_child(end_screen)
	end_screen.restart_requested.connect(_restart)
	end_screen.next_requested.connect(_next_chapter)
	end_screen.stay_requested.connect(_stay_on_planet)
	Game.state_changed.connect(_on_state_changed)
	_setup_respawn()
	add_child(TouchControls.new())   # сенсорное управление (#81): сенсорный экран или --touch
	if Net.is_client():   # пока мир хоста не пришёл — экран входа (#1516)
		var wait_layer: CanvasLayer = CanvasLayer.new()
		wait_layer.name = "Loading"
		wait_layer.layer = LoadingScreen.LAYER
		add_child(wait_layer)
		wait_layer.add_child(LoadingScreen.new())
	# Редактор карты мастерской (ADR-011, этап М5): после сенсорных кнопок — его _input раньше.
	if not Net.is_client() and mission_id == "":
		map_editor = MapEditor.new()
		add_child(map_editor)
		# Сценарии и автотест открывают редактор сами: мастерская в них — прежняя, с котиком.
		map_editor.wanted = scenarios.is_empty() and not _args.has("--test") and not _net.has("scenario")

	give_starter_kit(player)

	# Игровые сценарии: godot --path . -- --scenario=walk,mining
	# Флаг раньше чертежей набора: сценарий ждёт пустой список, свободная игра — нет.
	if not scenarios.is_empty():
		scenario_mode = true
		Game.scenario_mode = true   # директор угрозы (Threat) читает флаг отсюда
	_grant_starter_blueprints()

	if not Game.in_mission() and not (Net.is_client() and mission_id != ""):
		_intro_notify()

	# Запись живого прогона для взрослого (#318): настройка «Запись прогона» или --playtest.
	# Усталость и сон (настройка профиля): копит хост, клиенту приходит в OWN.
	Game.fatigue_pref = Profile.read_fatigue()
	# В автотестах и сценариях не пишем — там свои замеры.
	if scenarios.is_empty() and not _args.has("--test") and PlaytestLog.wanted():
		# После загрузки сохранения (_menu_load): шапка и время записи — уже его, а не мира до него.
		add_child.call_deferred(PlaytestLog.new())

	# Автотест логики: godot --path . -- --test
	if _args.has("--test") and scenarios.is_empty():
		var runner: Node = load("res://tools/test_runner.gd").new()
		add_child(runner)
		runner.start(self)

	# Игровые сценарии: флаг уже стоит (до чертежей набора). Здесь только раннер.
	if not scenarios.is_empty():
		var srunner: ScenarioRunner = ScenarioRunner.carried
		if srunner != null and is_instance_valid(srunner):
			srunner.adopt(self)   # ПАУЗА (#119): сценарий вернулся из меню — список не заново
		else:
			srunner = ScenarioRunner.new()
			add_child(srunner)
			srunner.start(self, scenarios)

	_net_start()   # СЕТЬ (ADR-002): --mp-host, сетевые сценарии --mp-scenario
	_menu_load()   # МЕНЮ «Загрузить» (#132): одиночная игра из сохранения
	_editor_start()   # МАСТЕРСКАЯ (ADR-011, этап М5): редактор карты
	# Зов закрытой игры (ADR-018 § 2.6): час этой игры — привычный час зова; что звало с прошлого
	# раза, снимается — игрок уже здесь.
	if scenarios.is_empty() and not _args.has("--test"):
		PhoneCalls.game_started()
	# ДВОР (ADR-012): первый кадр своей новой игры — дерево с домиком и лагерь целиком.
	if scenarios.is_empty() and mission_id == "" and not _args.has("--test") and not _net.has("scenario"):
		_yard_intro()
	if Game.first_flight() and Net.is_authority():
		Game.mission.resume_checkpoint()


## Новая игра на лугу начинается с общего плана: Большое дерево с домиком и лагерь видны
## целиком, потом камера подъезжает к котику (ViewZoom.intro). Отзыв детей — «место старта не
## нравится»: дом надо показать в первую же секунду, а обычный зум открывает от него полствола.
## Только своя новая игра: загрузка, глава, мастерская, чужой мир по сети, сценарии и автотест
## начинаются как раньше (--no-intro — без показа: съёмка кадров).
func _yard_intro() -> void:
	if _args.has("--no-intro") or Game.creative or Net.is_client() or Net.session.has("load"):
		return
	if player == null or player.view_zoom == null or not World.yard_stands():
		return
	# Камера смотрит на середину дерева: оно стоит над лагерем, и двор виден целиком.
	var look: Vector2 = World.cell_to_world(HomeYard.at(World.beacon_cell, HomeYard.INTRO_X, HomeYard.INTRO_H))
	player.view_zoom.intro(look - player.global_position)


## Край дня (ADR-023, § 9): край нового мира, который начало меню (DailyWorld.krai_session), или
## "" — Мурград. Клиент берёт биом хоста из приветствия; глава, мастерская, свой мир сервера и
## мир из файла края дня не знают.
func _krai_of_session(mission_id: String, workshop: int) -> String:
	var krai: String = String(Net.session.get("krai", ""))
	if Net.is_client() or krai == Biomes.MEADOW or not Biomes.is_known(krai) or mission_id != "" or workshop > 0 \
			or WorldPack.active() or Net.session.has("load"):
		return ""
	return krai


## Мир дня (ADR-023): сессия меню начинает новый мир дня — он пишется в свой названный слот
## («Мир дня 13.12.2026»), основной мир цел. Итог — номер мира дня, 0 — это не он. Мир дня,
## который продолжают, — обычное названное сохранение: слот и название придут из файла.
func _enter_daily() -> int:
	var daily: int = DailyWorld.new_in(Net.session)
	if daily > 0:
		var daily_title: String = DailyWorld.title(DailyWorld.date_of(daily))
		Save.enter_named(Save.title_slot(daily_title), daily_title)
	return daily


func _intro_notify() -> void:
	if Game.creative:
		# Мастерская открывается редактором карты — он скажет о себе сам (MapEditor._enter).
		if map_editor != null and map_editor.wanted:
			return
		# Мастерская: что тут можно, а не история Мурры.
		for line in Creative.intro(UI.touch_on):
			Game.notify(line, Color(0.75, 1.0, 0.85))
		return
	if WorldPack.active() and not WorldPack.intro().is_empty():
		# Свой мир сервера: своё вступление вместо истории Мурры.
		Game.notify(tr("Мир «%s»") % WorldPack.shown_title(), Color(1.0, 0.9, 0.55))
		for line in WorldPack.intro():
			Game.notify(String(line), Color(0.8, 0.9, 1.0))
		return
	# Мир дня (ADR-023): первой строкой — что это за мир и что он сегодня такой у всех. Сетевая
	# игра на мире дня (§ 8) — так же у хоста; клиенту строки придут с пакетом GLOBAL.
	var daily: int = DailyWorld.new_in(Net.session)
	if daily <= 0 and Net.is_host() and not Net.session.has("load"):
		daily = int(Net.session.get("daily", 0))
	# Край дня (§ 9): мир начался не в Мурграде — сказать где.
	var krai_start: bool = not Net.session.has("load") and World.biome != Biomes.MEADOW \
			and String(Net.session.get("krai", "")) == World.biome
	if daily > 0 and not DailyWorld.date_of(daily).is_empty():
		Game.notify(DailyWorld.greeting(daily), Color(1.0, 0.9, 0.55))
		if krai_start:
			Game.notify(DailyWorld.krai_line(World.biome), Color(1.0, 0.9, 0.55))
		DailyTask.announce()   # и какое у этого дня задание (§ 7)
	elif krai_start:
		Game.notify(DailyWorld.krai_line(World.biome), Color(1.0, 0.9, 0.55))
	Game.notify("Мурра, планета котиков. Ядро глючит — по ночам из вентиляций лезут тени.", Color(0.8, 0.9, 1.0))
	Game.notify("Котолёт возит котиков в другие края. Груз для него собирают в сундуках у доски склада.",
			Color(0.5, 0.95, 0.8))


## Стартовый набор героя (свой и, в сети, каждого товарища — MP-D, #89). В главе
## кампании — набор главы (Mission.kit).
func give_starter_kit(p: Player) -> void:
	# Набор — не находки: про каждый предмет герой расскажет, когда найдёт его сам
	# (Player._say_find), а не девятью строками в первую секунду.
	p.quiet_finds = true
	_give_kit(p)
	p.quiet_finds = false


func _give_kit(p: Player) -> void:
	if Game.in_mission():
		Game.mission.give_kit(p)
		return
	# Что в наборе — StarterKit.list(): по нему же сервер узнаёт героя, который ничего не сделал.
	for e in StarterKit.list():
		if bool(e[2]):
			_kit_backpack(p, int(e[0]), int(e[1]))
		else:
			p.inv.add(int(e[0]), int(e[1]))


## Стопка набора — в рюкзак, мимо хотбара. Панель, дверь и волокно в хотбаре остаются.
func _kit_backpack(p: Player, id: int, amount: int) -> void:
	if amount <= 0:
		return
	var left: int = Inventory.stack_into(p.inv.slots, id, amount, p.inv.hotbar_size, mini(p.inv.open, p.inv.size))
	if left != amount:
		p.inv.mark_seen(id)
		p.inv.changed.emit()


## Коллектор и грядка в стартовом наборе. Второй игрок сети не дописывает имя дважды.
## Сценарий и автотест набор не трогают: этап 1 ждёт пустой список чертежей.
func _grant_starter_blueprints() -> void:
	if Game.in_mission() or Game.scenario_mode or _args.has("--test"):
		return
	for name in ["COLLECTOR", "SPORE_BED"]:
		if Game.blueprints.has(name):
			continue
		Game.blueprints.append(name)
		Game.blueprint_changed.emit(name)


## Имена сценариев из --scenario=walk,mining. С --scenario-shard=K/N — только K-я
## из N частей (1..N): CI гоняет реестр частями параллельно, целиком он не влезает
## в лимит шага. Части делятся поровну по времени, а не по кругу (см. _shard_of).
func _scenario_args() -> Array:
	var out: Array = []
	var shard: int = 0
	var shards: int = 1
	for a in _args:
		if a.begins_with("--scenario-shard="):
			var kn: PackedStringArray = a.substr(17).split("/")
			if kn.size() == 2 and kn[0].is_valid_int() and kn[1].is_valid_int() \
					and int(kn[1]) > 0 and int(kn[0]) >= 1 and int(kn[0]) <= int(kn[1]):
				shard = int(kn[0]) - 1
				shards = int(kn[1])
		if not a.begins_with("--scenario="):
			continue
		for part in String(a.substr(11)).split(",", false):
			var name: String = String(part).strip_edges()
			if name == "all":   # --scenario=all — весь реестр по порядку (для CI)
				out.append_array(ScenarioRunner.scenario_names())
			elif name != "":
				out.append(name)
	if shards == 1:
		return out
	var owner: PackedInt32Array = _shard_of(out, shards)
	var mine: Array = []
	for i in out.size():
		if owner[i] == shard:
			mine.append(out[i])
	return mine


## Часть (0..shards-1) для каждого сценария списка: самый долгий по замерам CI —
## в наименее загруженную часть (жадная раскладка). По кругу три долгих ночных
## сценария попали в одну часть, и она упёрлась в лимит шага (12 мин), пока две
## другие шли по 7. Порядок внутри части — как в реестре.
func _shard_of(names: Array, shards: int) -> PackedInt32Array:
	var cost: PackedFloat32Array = PackedFloat32Array()
	for n in names:
		cost.append(ScenarioRunner.scenario_ci_seconds(String(n)))
	var order: Array = range(names.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		if cost[a] != cost[b]:
			return cost[a] > cost[b]
		return a < b)
	var sums: PackedFloat32Array = PackedFloat32Array()
	sums.resize(shards)
	sums.fill(0.0)
	var owner: PackedInt32Array = PackedInt32Array()
	owner.resize(names.size())
	for i in order:
		var best: int = 0
		for s in shards:
			if sums[s] < sums[best]:
				best = s
		sums[best] += cost[i]
		owner[i] = best
	return owner


## Печать списка сценариев (удобно для CI и для человека).
func _print_scenarios() -> void:
	print("Доступные сценарии:")
	for name in ScenarioRunner.scenario_names():
		print("  %-16s %s" % [name, ScenarioRunner.scenario_desc(name)])


func _process(_delta: float) -> void:
	if tint == null:
		return
	# Световой цикл: амбиент день / сумерки / ночь (ADR-003 V3) — SkyBackdrop.ambient
	tint.color = SkyBackdrop.ambient(Game.daylight())

	if _args.has("--shot") and not _shot_taken and Game.game_time > 2.0:
		_shot_taken = true
		_take_screenshot()


func _restart() -> void:
	get_tree().reload_current_scene()


# ------------------------------------------------- КАМПАНИЯ (ADR-004)
## Глава: Net.session["mission"] (меню «Кампания», «Создать игру» → «Режим», приветствие
## хоста у клиента), иначе флаг --mission=<id>. "" — свободная игра.
func _mission_arg() -> String:
	var id: String = String(Net.session.get("mission", ""))
	if id == "":
		for a in _args:
			if a.begins_with("--mission="):
				id = a.substr(10).strip_edges()
	return id if Campaign.has(id) else ""


## Следующая глава после победы (N на экране итога): та же сцена с новой главой.
func _next_chapter() -> void:
	if not Game.in_mission() or Net.is_online():
		return
	var nxt: String = Campaign.next_of(String(Game.mission.id))
	if nxt == "":
		return
	Net.session = {"mode": "single", "seed": Campaign.SEED, "hardcore": false, "mission": nxt}
	get_tree().reload_current_scene()


func _show_mission_end() -> void:
	var m = Game.mission
	m.on_game_state(Game.state)
	var won: bool = int(m.result) == Mission.Result.WON or Game.state == Game.State.WON
	var nxt: String = Campaign.next_of(String(m.id)) if won and not Net.is_online() else ""
	# Итог главы — на языке игрока: названия глав и причина — русские ключи (ADR-013, Л1г).
	var sub: String = tr("Глава %d «%s»") % [int(m.chapter), tr(String(m.title))]
	if nxt != "":
		sub += tr(" · дальше — «%s»") % tr(String(Campaign.info(nxt).get("title", "")))
	var head: String = Tr.shown(String(m.result_title))
	if head == "":
		head = tr("ГЛАВА %d ПРОЙДЕНА") % int(m.chapter) if won else tr("ГЛАВА ПРОВАЛЕНА")
	end_screen.show_mission(head, sub, Tr.shown(String(m.result_text)),
			Mission.C_WIN if won else Mission.C_LOSE, _mission_stats(m), nxt != "")
	end_screen.can_stay = won and m.id == "post_snow" and not Net.is_online()
	if won:
		end_screen.stars = int(m.stars) if int(m.stars) > 0 else m.star_count()
		end_screen.star_marks = m.star_marks()
		end_screen.star_par = float(m.par_sec)
		end_screen.star_record = bool(m.get("star_record"))
		if m.id == "post_snow":
			get_tree().create_timer(KNOCK_AFTER_STARS).timeout.connect(_knock_below)


func _on_state_changed(s: int) -> void:
	if Game.in_mission() and (s == Game.State.WON or s == Game.State.DEAD):
		_show_mission_end()
		return
	# Победы у свободной игры нет: сигнал ушёл — мир живёт дальше (ADR-006 § 2). Забег кончает
	# только гибель в хардкоре.
	if s == Game.State.DEAD:
		end_screen.show_end(EndScreen.REST_TITLE, Lore.epitaph(), EndScreen.REST_COLOR, _stats())


## Последняя глава пройдена, звёзды упали — и снизу отвечают тем же сигналом, который игрок только
## что послал с маяка: с этого стука начинается история свободной игры (docs/adr/0039-answer-me.md).
## Слова об этом — в итоге главы (first_flight.gd, ANSWER_BELOW).
const KNOCK_AFTER_STARS: float = 1.8


func _knock_below() -> void:
	if not Game.in_mission() or Net.no_view or not is_instance_valid(player):
		return
	var cell: Vector2i = World.world_to_cell(player.global_position)
	var ground: int = World.surface[clampi(cell.x, 0, World.W - 1)] - 1
	# Глава кончается на площадке маяка, в семи клетках над снегом: свет из глубины ушёл бы за край
	# экрана. Чем выше стоит котик, тем ближе к снегу толкается свет.
	var depth: int = maxi(1, KnockFx.UNDER - maxi(0, ground - cell.y))
	KnockFx.below(World.cell_to_world(Vector2i(cell.x, maxi(cell.y, ground))), Callable(), depth)


## «Остаться на планете» — после последней главы «Первого рейса»: мир тот же, новой цели нет.
func _stay_on_planet() -> void:
	if Game.state != Game.State.WON or not Game.first_flight() or Game.mission.id != "post_snow" \
			or Net.is_online():
		return
	Game.set_state(Game.State.PLAYING)
	end_screen.hide_end()
	# Целей у главы больше нет: говорим, что дальше, — теми же словами, что главное меню (#1572).
	# Карточка «Сейчас» с этого мига ведёт туда же (HUD.after_flight).
	Game.notify("Все главы пройдены! Дальше — свободная игра: узнай, кто стучит снизу!", Color(0.75, 1.0, 0.8))


func _stats() -> Array:
	if net_coop != null:   # СЕТЬ (MP-I): итоги команды и личные по игрокам
		return _base_stats() + net_coop.stats_lines()
	return _base_stats()


## Итоги главы «Первого рейса»: время и передышки — то, за что дают звёзды. Счётчики
## свободной игры («добыто блоков», «выполнено заданий: 0 из 0») к главе не относятся.
func _mission_stats(m) -> Array:
	if not Game.first_flight() or net_coop != null:
		return _stats()
	var sec: int = int(m.elapsed_sec())
	return [tr("Время главы: %d:%02d") % [sec / 60, sec % 60], tr("Передышек: %d") % int(m.deaths)]


func _base_stats() -> Array:
	return [
		tr("Добыто блоков: %d") % Game.stats_mined,
		tr("Изготовлено предметов: %d") % Game.stats_crafted,
		tr("Рассеяно теней: %d") % Game.stats_kills,
		tr("Выполнено заданий: %d из %d") % [Game.tasks_done, Game.tasks_total],
		tr("Передышек: %d") % Game.stats_deaths,
		tr("Время в игре: %d:%02d") % [int(Game.game_time) / 60, int(Game.game_time) % 60],
	]


func _take_screenshot() -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	var path: String = ProjectSettings.globalize_path("res://_shot.png")
	img.save_png(path)
	print("SCREENSHOT: ", path)
	get_tree().quit()


# ------------------------------------------------- СМЕРТЬ И РЕСПАУН (ADR-001 § 4.8, #29)
## --hardcore — пермасмерть: смерть заканчивает забег (экран с эпитафией и итогами).
## Без флага: экран «ПЕРЕДЫШКА» с добрыми словами, через Balance.RESPAWN_DELAY — респаун
## в капсуле на базе; погиб ночью — время прыгает к рассвету (ночь проиграна), днём часы
## идут дальше. Мешок с хотбаром
## остаётся на месте смерти (Player.drop_hotbar_bag).
var hardcore: bool = false


func _setup_respawn() -> void:
	hardcore = _args.has("--hardcore")
	player.died.connect(_on_player_died)


func _on_player_died() -> void:
	if _net_coop_died():   # СЕТЬ (ADR-002 D11): смерть в сети — NetCoop, часы не двигаются
		return
	_day_at_death = Game.day_number
	if hardcore:
		Game.set_state(Game.State.DEAD)
		return
	end_screen.show_death(Lore.epitaph(), Balance.RESPAWN_DELAY)
	get_tree().create_timer(Balance.RESPAWN_DELAY).timeout.connect(_respawn)


func _respawn() -> void:
	if not player.dead or Game.state != Game.State.PLAYING:
		return
	var at_core: bool = Game.core_placed()
	player.respawn_at(Game.respawn_point())
	end_screen.hide_end()
	# Строка целиком, а не склейка «где» + «мешок ждёт»: так её переводят одним ключом.
	var woke: String = tr("Котик проснулся у ядра. Мешок с вещами ждёт там, где он прилёг.") if at_core \
			else tr("Котик проснулся в лагере. Мешок с вещами ждёт там, где он прилёг.")
	if Game.in_mission():   # ADR-004: ночь главы не перематывается — её надо пережить
		Game.notify(woke, Color(1.0, 0.85, 0.6))
		return
	# Проиграна только ночь: погиб днём — день идёт дальше, как в игре по сети. Раньше часы и днём
	# прыгали к следующему рассвету: 21 гибель подряд у своего мешка — день 3 → 24 (прогон «Снега»,
	# #1516). За RESPAWN_DELAY ночь могла кончиться сама. За пропуск награды нет.
	if Game.is_night():
		if Game.day_number == _day_at_death:
			Game.time_of_day = Balance.NIGHT_END - 0.0005
			Game.advance_clock(0.001, true)
		else:
			Game.time_of_day = Balance.NIGHT_END
	Game.notify(woke, Color(1.0, 0.85, 0.6))


# ------------------------------------------------- СЕТЬ (ADR-002, MP-A #86)
## Крюк меню (§ 4.6): без пользовательских аргументов, не под --script и без сессии —
## меню, если его сцена есть (MP-B, #87); иначе старт как раньше. Любой аргумент —
## немедленный старт. Обычно меню ставит ещё StartTree, и сюда доходит только запуск с этой
## сценой в командной строке. Инструменты --script (save_test, lore_test, …) сами грузят
## main.tscn, часто без аргументов: у них свой главный цикл — меню им не нужно (TestEnv.tool_loop).
## --mp-join=ip[:порт]: сначала рукопожатие (сид приходит от хоста), мир — после него.
## --mp-host[=порт] [--mp-bind=ip]: сервер поднимается, когда мир готов.
## --mp-scenario=<имя|all>: харнесс сетевых сценариев (tools/mp/mp_runner.gd).
## Без этих флагов ни одна строка ниже не меняет одиночную игру.
const MENU_SCENE: String = "res://scenes/menu.tscn"
## Разобранные флаги сети (Net.parse_args).
var _net: Dictionary = {}


## true — старт мира отложен (ждём рукопожатия) или сцена уходит в меню.
func _net_boot() -> bool:
	if _args.is_empty() and Net.session.is_empty() and not TestEnv.tool_loop(get_tree()) \
			and ResourceLoader.exists(MENU_SCENE):
		get_tree().change_scene_to_file.call_deferred(MENU_SCENE)
		return true
	_net = Net.parse_args(_args)
	Net.apply_args(_net)
	# Игра без меню (флаги --mp-host, --mp-join): рисунок из ателье для приветствия — из
	# профиля. Из меню он уже пришёл вместе с ником и видом.
	if not Net.local_profile.has("chest"):
		Net.local_profile["chest"] = Atelier.encode(Atelier.read())
	if not Net.local_profile.has("light"):
		Net.local_profile["light"] = Atelier.read_light()
	if not Net.local_profile.has("shine"):
		Net.local_profile["shine"] = Atelier.read_shine()
	if not Net.local_profile.has("crew"):
		Net.local_profile["crew"] = Atelier.encode(Atelier.crew_cells())
	if not Net.local_profile.has("hat"):
		Net.local_profile["hat"] = Atelier.encode_hat(Atelier.read_hat())
	_net_session_args()
	if _net.has("join_ip") and not Net.is_client():
		Net.session_started.connect(_on_net_joined, CONNECT_ONE_SHOT)
		Net.connection_failed.connect(_on_net_join_failed, CONNECT_ONE_SHOT)
		print("СЕТЬ: подключение к %s:%d" % [_net["join_ip"], int(_net["join_port"])])
		if Net.join(String(_net["join_ip"]), int(_net["join_port"])) != OK:
			_on_net_join_failed.call_deferred(Net.last_error)
		return true
	return false


## Сессия, заданная меню (MP-B) или рукопожатием: сид и --hardcore — теми же флагами,
## что из командной строки (последний --seed= главнее).
func _net_session_args() -> void:
	if Net.session.is_empty():
		return
	var s: int = int(Net.session.get("seed", -1))
	if s >= 0:
		_args.append("--seed=%d" % s)
	if bool(Net.session.get("hardcore", false)) and not _args.has("--hardcore"):
		_args.append("--hardcore")


## Сцена закрыта: постройки удалены вместе с ней, World живёт дальше — пусть их забудет.
func _exit_tree() -> void:
	World.forget_scene()


func _on_net_joined() -> void:
	if Net.connection_failed.is_connected(_on_net_join_failed):
		Net.connection_failed.disconnect(_on_net_join_failed)
	print("СЕТЬ: вход как «%s», слот %d, сид %d, %d мс" % [Net.session.get("nick", ""),
			int(Net.session.get("slot", -1)), int(Net.session.get("seed", 0)), Net.join_ms])
	Net.session_ended.connect(_on_net_ended)
	_net_session_args()
	_start()


func _on_net_join_failed(reason: String) -> void:
	if Net.session_started.is_connected(_on_net_joined):
		Net.session_started.disconnect(_on_net_joined)
	print("СЕТЬ: вход не удался: %s" % reason)
	if _net.has("scenario"):
		_net_runner()        # харнесс: клиент сам проверяет причину отказа, мира нет
	elif ResourceLoader.exists(MENU_SCENE):
		get_tree().change_scene_to_file.call_deferred(MENU_SCENE)
	else:
		get_tree().quit(1)


func _on_net_ended(reason: String) -> void:
	if _net.has("scenario") or Net.hopping:
		return               # харнесс сам решает, провал ли это; перелёт — не выход
	print("СЕТЬ: сессия окончена: %s" % reason)
	if ResourceLoader.exists(MENU_SCENE):
		get_tree().change_scene_to_file.call_deferred(MENU_SCENE)
	else:
		get_tree().quit(0)


## Что этот мир говорит о себе пробе (Net.server_info; меню «Наши миры»): смена, название
## своего мира сервера и биом. Игроков и версию Net знает сам.
func _server_info_more() -> Dictionary:
	var out: Dictionary = {"day": Game.day_number, "st": "game", "biome": World.biome,
			"title": WorldPack.title() if WorldPack.active() else ""}
	# Созвездие: соседние миры с внешними адресами — меню покажет их карточки без новой сборки.
	if Links.active():
		out["links"] = Links.public_list()
	return out


## Мир готов: --mp-host поднимает сервер, --mp-scenario запускает харнесс.
func _net_start() -> void:
	Net.info_provider = _server_info_more
	_net_players_start()
	_net_inv_start()
	_net_team_start()   # MP-J (#95): перекличка, двойник среди своих
	_net_chat_start()   # чат по сети: готовые фразы и текст с фильтром (docs/chat.md)
	_net_coop_start()
	if Net.is_host():
		_net_load_save()   # хост из меню (лобби MP-H): сервер уже поднят
	if _net.has("scenario"):
		scenario_mode = true
		Game.scenario_mode = true   # фантомов, как и в --scenario, создаёт сам сценарий
		_net_runner()
		return
	if _net.has("host_port") and not Net.is_host():
		var port: int = int(_net["host_port"])
		var bind: String = String(_net.get("bind", "*"))
		var title: String = _host_title()
		Net.dedicated = bool(_net.get("dedicated", false))
		Net.upnp_wanted = Net.dedicated and not _net.has("no_upnp")
	# Чат: флаг --chat=, иначе выделенному серверу — фразы и свой текст с фильтром (docs/chat.md).
		Net.chat_mode = ChatRules.mode_for_host(_args, Net.dedicated, Profile.read_chat())
		# Рисунки из ателье: флаг --patterns=off|on, иначе серверу — раздаёт, своей игре —
		# настройка хозяина «Рисунки других котиков» (docs/adr/0010-atelier.md).
		Net.patterns = Atelier.host_allows(_args, Net.dedicated or Atelier.read_show())
		if Net.host(port, bind, seed_value, title, int(_net.get("max", Balance.MP_MAX_PLAYERS))) == OK:
			print("СЕТЬ: хост %s:%d, сид %d%s" % [bind, port, seed_value, " — выделенный сервер" if Net.dedicated else ""])
			Net.session["biome"] = World.biome
			if Game.in_mission(): Net.session["mission"] = Game.mission.id
			Net.session["pack"] = WorldPack.wire()   # свой мир: клиенты строят тот же
			Net.session["handmade"] = Game.handmade   # карта из мастерской: рыбки гостей — в кошелёк карты (#1532)
			if Net.dedicated:
				_become_server()
			_net_load_save()
			_universe_boot(port, title)
			# Мир из файла помнит своё правило; флаг решает за мир, где его ещё не выбрали.
			if Game.fair_rule == Game.NeighborFair.Rule.OPEN and not Game.in_mission():
				Game.fair_rule = Game.NeighborFair.rule_from({}, PackedStringArray(_args))
			if Net.dedicated:
				print("СЕРВЕР: ярмарка — %s (флаги --fair и --no-fair, docs/server.md)" % Game.NeighborFair.rule_text(Game.fair_rule))
			_links_boot(title)
			_moderator_boot()
		else:
			print("СЕТЬ: " + Net.last_error)


## Окно разговора для модератора (ChatWatch, docs/adr/0014-kids-safety.md): выделенный сервер
## в созвездии, где разрешён свой текст, пишет реплики после фильтра в папку созвездия — их
## читает служба tools/server/moderator.py. Флаг --moderator=off выключает. Без флага мир
## делает по слову службы: обидную реплику придерживает и рассылает мурчанием (§ 3.6).
func _moderator_boot() -> void:
	var watch: ChatWatch = ChatWatch.boot(_args, Net.chat_mode)
	if watch == null:
		return
	add_child(watch)
	print("СЕРВЕР: модератор — окно разговора в %s, режим «%s» (флаг --moderator=off|advise|act, docs/chat.md)" % [
			ChatWatch.dir(), "замурлыкивает" if watch.mode == ChatWatch.Mode.ACT else "советует"])
	if watch.mode == ChatWatch.Mode.ACT:
		print("СЕРВЕР: цензор — реплика ждёт ответа службы до %.1f с (флаг --moderator-hold=), служба %s" % [
				watch.hold_sec, "на месте" if watch.censor_on() else "пока молчит: чат идёт без ожидания"])


## Созвездие миров (--links=<папка>, docs/server.md): эта служба — один из миров, соседи
## узнают о ней по карточке в общей папке, а котолёт возит игроков между ними (Links).
##   --link-id=имя — как мир зовётся в созвездии (по умолчанию — имя игры);
##   --link-addr=узел:порт|… — внешние адреса этого мира для игроков (туннель, домен).
func _links_boot(title: String) -> void:
	var folder: String = ""
	var own_id: String = ""
	var own_addrs: String = ""
	for a in _args:
		if a.begins_with("--links="):
			folder = a.substr(8)
		elif a.begins_with("--link-id="):
			own_id = a.substr(10)
		elif a.begins_with("--link-addr="):
			own_addrs = a.substr(12)
	if folder.strip_edges() == "":
		return
	if not Net.dedicated:
		print("СОЗВЕЗДИЕ: флаг --links работает только у выделенного сервера (--server)")
		return
	if Universe.uname != "":
		print("СОЗВЕЗДИЕ: --links и --universe вместе не работают — созвездие выключено")
		return
	Links.configure(folder, own_id if own_id.strip_edges() != "" else title, own_addrs)
	if not Links.active():
		print("СОЗВЕЗДИЕ: у мира нет имени — задайте --link-id=имя (буквы и цифры)")
		Links.configure("", "")
		return
	var twin: Dictionary = Links.name_taken()
	if not twin.is_empty():
		print("СОЗВЕЗДИЕ: имя «%s» уже занято миром «%s» на порту %d — задайте другое --link-id; созвездие выключено" % [
				Links.id, String(twin["name"]), int(twin["port"])])
		Links.configure("", "")
		return
	if not Links.write_card():
		print("СОЗВЕЗДИЕ: не могу писать в папку %s — проверьте путь и права; созвездие выключено" % Links.dir)
		Links.configure("", "")
		return
	# Метки игроков (PlayerTag) — по общей тайне созвездия: кого ребёнок перестал слушать в
	# одном нашем мире, того он не слышит и в соседнем.
	Net.tag_folder = Links.dir + "moderation/"
	var seen: PackedStringArray = PackedStringArray()
	for c in Links.neighbors(true):
		seen.append("«%s»%s" % [String(c["name"]), "" if Links.why_not(c) == "" else " (%s)" % Links.why_not(c)])
	print("СОЗВЕЗДИЕ: мир «%s» (имя в созвездии — %s), папка %s" % [Links.title(), Links.id, Links.dir])
	print("СОЗВЕЗДИЕ: адреса для игроков — %s" % (", ".join(Links.addrs) if not Links.addrs.is_empty()
			else "тот же сервер, порт %d (внешний адрес — флаг --link-addr=адрес:порт)" % int(Net.session.get("port", 0))))
	print("СОЗВЕЗДИЕ: соседи — %s" % (", ".join(seen) if not seen.is_empty() else "пока никого: их службы ещё не поднимались"))
	if World.port_cell.x >= 0:
		print("СОЗВЕЗДИЕ: порт котолётов — клетка %s, билет — %s" % [str(World.port_cell), _port_ticket_text()])


## Билет порта словами — для журнала сервера.
func _port_ticket_text() -> String:
	var t = WorldPack.port().get("ticket")
	if not (t is Array):
		return "четверть обычного груза (в файле мира не задан)"   # i18n: нет — журнал сервера
	if (t as Array).is_empty():
		return "не нужен (рейсы даром)"   # i18n: нет — журнал сервера
	var parts: PackedStringArray = PackedStringArray()
	for e in t:
		parts.append("%s ×%d" % [DB.item_name(int(e[0])).to_lower(), int(e[1])])
	return ", ".join(parts)


## Свой мир: применить файл (хост, одиночная) или текст хоста (клиент). false — выйти
## (справка напечатана или файл с ошибкой: сервер с чужим миром не поднимаем).
func _apply_world_pack() -> bool:
	if _args.has("--pack-reference"):
		print(JSON.stringify(PackReport.reference_data(), "  "))
		get_tree().quit(0)
		return false
	if Net.is_client():
		var err0: String = WorldPack.apply_text(WorldPack.from_wire(String(Net.session.get("pack", ""))))
		if err0 != "":
			print("МИР: файл хоста не применился: %s" % err0)
		return true
	var path: String = ""
	for a in _args:
		if a.begins_with("--world="):
			path = a.substr(8)
		elif a.begins_with("--pack-check="):
			path = a.substr(13)
	if path == "":
		WorldPack.clear()
		Save.file_pack_wins = false
		return true
	var src: String = WorldPack.read_file(path)
	var r: Dictionary = WorldPack.parse(src) if WorldPack.last_error == "" else {"ok": false, "errors": [WorldPack.last_error], "warnings": []}
	for wmsg in r.get("warnings", []):
		print("МИР: предупреждение: %s" % wmsg)
	if not bool(r["ok"]):
		for e in r["errors"]:
			print("МИР: ошибка: %s" % e)
		for a2 in _args:
			if a2.begins_with("--pack-check="):
				print("PACK_REPORT " + JSON.stringify({"ok": false, "errors": r["errors"], "warnings": r["warnings"]}))
		get_tree().quit(2)
		return false
	WorldPack.apply(r["pack"], src)
	WorldPack.path = path
	# Файл назван флагом: он главнее копии в сохранении (Save.apply) — так в живой мир
	# дописывают соседа и порт.
	Save.file_pack_wins = true
	print("МИР: «%s» (%s)" % [WorldPack.title(), path])
	return true


## Кадров в секунду у выделенного сервера (окна нет — рисовать нечего).
const SERVER_FPS: int = 60


## Без окна рисовать некому, но _draw героев, котиков, HUD и слоёв Godot всё равно
## вызывал: на сорока игроках это треть времени кадра сервера. Спрятанный холст не
## рисуется, а HUD не считает раскладку (Hud._process). Поля visible у самих узлов не
## трогаем — логика читает их по-прежнему.
func _hide_for_server() -> void:
	visible = false
	UI.visible = false
	for n in get_children():
		if n is CanvasLayer:
			(n as CanvasLayer).visible = false
	# Звук и крошка от каждого удара киркой: клиентам они уходят событием, а серверу
	# их слушать и рисовать некому — на сорока копающих это было полшага мира.
	Sfx.enabled = false
	Net.no_view = true


## Выделенный сервер (--server): свой герой — невидимый «сервер» (не играет, не цель
## фантомам, не считается в команде); в консоль — кто вошёл и вышел и раз в минуту —
## строка здоровья (ServerStats).
func _become_server() -> void:
	if player != null and is_instance_valid(player):
		player.server_ghost = true
	# Без окна кадр ничем не ограничен: пустой сервер крутил его вхолостую и занимал
	# полъядра. Серверу хватает частоты физики — мир считается в ней.
	Engine.max_fps = SERVER_FPS
	if DisplayServer.get_name() == "headless":
		_hide_for_server()
	var stats: ServerStats = ServerStats.new()
	stats.name = "ServerStats"
	for a in _args:
		if a.begins_with("--server-stats="):
			stats.period = maxf(0.0, float(a.substr(15)))
	add_child(stats)
	var keeper: ServerKeeper = ServerKeeper.new()
	keeper.name = "ServerKeeper"
	keeper.main = self
	keeper.run_fps = SERVER_FPS
	keeper.pause_when_empty = not _args.has("--server-awake")
	add_child(keeper)
	Net.peer_joined.connect(func(id: int, info: Dictionary) -> void:
		print("СЕРВЕР: вошёл %s (пир %d), игроков %d" % [String(info.get("nick", "?")), id, Net.peers.size() - 1]))
	Net.peer_left.connect(func(id: int, info: Dictionary) -> void:
		print("СЕРВЕР: вышел %s (пир %d), игроков %d" % [String(info.get("nick", "?")), id, Net.peers.size() - 1]))
	print("СЕРВЕР: «%s» ждёт игроков на порту %d (мест %d)" % [String(Net.session.get("session_name", "")),
			int(Net.session.get("port", Net.GAME_PORT)), Net.max_players - 1])
	print("СЕРВЕР: чат — %s (флаг --chat=off|phrases|text, docs/chat.md)" % ChatRules.mode_label(NetChat.server_mode()))
	print("СЕРВЕР: рисунки на котиках — %s (флаг --patterns=off|on, docs/adr/0010-atelier.md)" % (
			"видны всем" if Net.patterns_on() else "выключены"))
	print("СЕРВЕР: прокат — не больше %d на карте, срок %d мин (флаги --rentals=N и --rent-time=МИН, docs/ski.md)" % [
			Game.rentals_max, Game.rent_minutes])
	# Хроника мира — ещё и файлом рядом с сохранением: строка на смену, в которую что-то было.
	Chronicle.file_path = "user://chronicle_%s.txt" % Save.net_auto_slot(String(Net.session.get("session_name", "")))
	# Заброшенная ферма (NetLapse, ADR-018, этап С2): срок — флагом, по умолчанию сто дней.
	NetLapse.days = NetLapse.days_from(_args)
	print("СЕРВЕР: заброшенная ферма — %s (флаг --farm-lapse=ДНЕЙ, 0 — никогда; docs/server.md)" % NetLapse.rule_text())
	# Отметка «сервер жив» — тоже рядом: простой сервера хозяевам в срок не идёт (NetLapse, этап С2).
	NetLapse.alive_file = NetLapse.alive_path(Save.net_auto_slot(String(Net.session.get("session_name", ""))))
	print("СЕРВЕР: хроника мира — %s (docs/server.md)" % ProjectSettings.globalize_path(Chronicle.file_path))
	# Дневник сессий (#1481): что делал каждый игрок — строкой JSON в user://diary/sessions.jsonl;
	# сводка по всем — tools/server/diary_report.py.
	var diary: ServerDiary = ServerDiary.new()
	diary.name = "ServerDiary"
	diary.enabled = ServerDiary.wanted(PackedStringArray(_args))
	diary.world = String(Net.session.get("session_name", ""))
	add_child(diary)
	print("СЕРВЕР: дневник сессий — %s (флаг --diary=off|on, docs/server.md)" % (
			ProjectSettings.globalize_path(diary.path()) if diary.enabled else "выключен"))


## Вселенная: дом — порт базы; сервер биома берёт свой мир из своего сохранения.
func _universe_boot(port: int, title: String) -> void:
	if Universe.uname == "":
		return
	var fixed_base: bool = false
	for a in _args:
		if a.begins_with("--universe-port="):
			fixed_base = true
	if not fixed_base:
		Universe.base_port = port
	Universe.bind_ip = String(_net.get("bind", "*"))
	var slot: String = Save.net_auto_slot(title)
	if Save.exists(slot):
		var saved_at: int = Away.stamp_of(Save.path_for(slot))
		if Save.load_net(slot):
			print("ВСЕЛЕННАЯ: «%s» — мир из сохранения «%s»" % [Biomes.name_of(World.biome), slot])
			Away.welcome(saved_at)
			_keep_rest(slot)
		else:
			print("ВСЕЛЕННАЯ: сохранение «%s» не загружено: %s" % [slot, Save.last_error])
			_keep_unreadable(slot)
	print("ВСЕЛЕННАЯ «%s»: «%s» на порту %d" % [Universe.uname, Biomes.name_of(World.biome), port])


func _net_runner() -> void:
	var r: MpRunner = MpRunner.new()
	add_child(r)
	r.start_mp(self, _net)


# ------------------------------------------------- СЕТЬ: ИГРОКИ (ADR-002 § 4.2.3, MP-D #89)
## Герои по пирам ведёт NetPlayers (scripts/net/net_players.gd): прокси у хоста,
## марионетки у клиента. Без сети узла нет, свой герой — LOCAL, всё как раньше.
var net_players: NetPlayers = null


## Свой герой: LOCAL (одиночная, хост) или OWNER (клиент); Game.players — все герои.
func _net_hero(p: Player) -> void:
	p.net_role = Player.NetRole.OWNER if Net.is_client() else Player.NetRole.LOCAL
	p.peer_id = Net.my_id()
	p.nick = String(Net.session.get("nick", Net.local_profile.get("nick", "")))
	p.net_respawned.connect(_on_net_respawned)
	Game.local_player = p
	Game.players = [p]


## Сеть есть или будет (--mp-host, --mp-scenario): NetPlayers следит за сессией сам.
func _net_players_start() -> void:
	if net_players != null:
		return
	if not (Net.is_online() or _net.has("scenario") or _net.has("host_port")):
		return
	net_players = NetPlayers.new()
	add_child(net_players)
	net_players.start(self)


## Хост возродил своего героя клиента (OWN): экран смерти прочь.
func _on_net_respawned() -> void:
	if end_screen != null:
		end_screen.hide_end()


# ------------------------------------------------- СЕТЬ: ИНВЕНТАРИ (ADR-002 § 4.2.7, MP-G #91)
## Команды инвентаря, крафта, сундуков и исследований клиента выполняет хост: InvOps
## (scripts/net/inv_ops.gd). Без сети узла нет — панель зовёт статические функции InvOps.
var net_inv: InvOps = null


func _net_inv_start() -> void:
	if net_inv != null or net_players == null:
		return
	net_inv = InvOps.new()
	add_child(net_inv)
	net_inv.start(self)


# ------------------------------------------------- СЕТЬ: КООПЕРАТИВ (ADR-002 § 4.7, § 4.9, MP-I #94)
## Смерть, респаун, вайп, зритель --hardcore, парковка по uid и автосохранение на
## рассвете ведёт NetCoop (scripts/net/net_coop.gd). Без сети узла нет, а смерть
## и респаун — прежние (_on_player_died, _respawn); сохранение одиночной на
## рассвете — UI._on_dawn_save, в тот же слот, что F5.
## Загрузка сетевого сохранения — при создании игры: флаг --mp-load=<слот> или
## Net.session["load"] (меню); F9 в сети выключена.
var net_coop: NetCoop = null


func _net_coop_start() -> void:
	if net_coop != null or net_players == null:
		return
	net_coop = NetCoop.new()
	add_child(net_coop)
	net_coop.start(self)


## true — свой герой погиб в сети: решает NetCoop (хост) или ждём хоста (клиент).
func _net_coop_died() -> bool:
	if not Net.is_online() or net_coop == null:
		return false
	if Net.is_host():
		net_coop.on_hero_died(player)
	else:
		net_coop.on_own_died_client()
	return true


## Хост: загрузить сетевое сохранение (--mp-load=<слот> или Net.session["load"]).
## Выделенный сервер без --mp-load продолжает свой мир сам: слот автосохранения по имени
## игры. Раньше перезапуск без флага начинал мир заново, а первый же рассвет затирал
## прежнее автосохранение — служба с Restart теряла мир при любом падении. Новый мир под
## тем же именем — флаг --new-world (прежний файл откладывается, не стирается).
## Мир сетевой игры поднят из файла и отдохнул (Away.welcome). Выделенный сервер записывает
## его сразу: время отдыха считается от записи файла — без новой записи следующий перезапуск
## пустого сервера (обновление) отсчитал бы тот же отдых заново, и хозяйства отработали бы его
## дважды. Хозяину своей игры — карточка. lapse_changed — при загрузке сдвинулись сроки хозяев
## (сервер стоял) или чьё-то хозяйство стало общим (NetLapse): серверу и это надо записать сразу —
## отметка «сервер жив» уже свежая, и после падения до первого рассвета простой бы не зачёлся.
func _keep_rest(slot: String, lapse_changed: bool = false) -> void:
	if Away.rested <= 0.0 and not (lapse_changed and Net.dedicated):
		return
	if not Net.dedicated:
		# Своя игра по сети, поднятая из сохранения: хозяину — та же карточка «С возвращением!»,
		# что в одиночной игре (мир в сети под ней не встаёт).
		_away_card.call_deferred()
		return
	if Away.rested > 0.0:
		NetAway.note_woke(Away.got)   # что выросло — первому вошедшему (NetAway.rows)
	if not Save.save_game(slot):
		push_warning("СЕРВЕР: мир после загрузки не записан: %s" % Save.last_error)
	elif Away.rested > 0.0:
		print("СЕРВЕР: мир отдохнул %d мин, пока сервер стоял, — записан (запас отдыха до входа игрока: %d мин)" % [
				int(Away.rested / 60.0), int(Away.rest_left() / 60.0)])
	else:
		print("СЕРВЕР: сроки хозяев после загрузки изменились — мир записан")


## Имя игры, под которым поднимется хост по флагам (--mp-host, --server): --name=, название
## своего мира сервера или «Мурград <ник>». По нему же зовётся автосохранение выделенного сервера.
func _host_title() -> String:
	if WorldPack.active() and not _net.has("name"):
		return WorldPack.title()   # свой мир сервера: имя в списке серверов
	return String(_net.get("name", "Мурград " + String(Net.local_profile.get("nick", Net.DEFAULT_NICK))))   # i18n: нет — имя мира в списке серверов и файле автосохранения


## Сохранение, которое хост поднимает сразу после старта: слот из лобби или --mp-load=, а у
## выделенного сервера с именем игры title — автосохранение его мира. "" — никакого: мир новый
## (в том числе с --new-world: прежнее сохранение откладывает _net_load_save).
func _boot_save_slot(dedicated: bool, title: String) -> String:
	var slot: String = String(Net.session.get("load", ""))
	for a in _args:
		if a.begins_with("--mp-load="):
			slot = a.substr(10).strip_edges()
	if slot == "" and dedicated and Universe.uname == "" and not _args.has("--new-world"):
		var auto: String = Save.net_auto_slot(title)
		if Save.exists(auto):
			slot = auto
	return slot


## Мир сохранения, которое этот процесс поднимет хостом сразу после старта: {"seed",
## "village_mode"} — или {}: он не хост, сохранения нет или файл не читается. Хост из лобби
## уже поднят (сессия), хост по флагам — ещё нет (флаги).
func _boot_save_world() -> Dictionary:
	if Net.is_client():
		return {}
	var slot: String = ""
	if Net.is_host():
		slot = _boot_save_slot(Net.dedicated, String(Net.session.get("session_name", "")))
	elif _net.has("host_port"):
		slot = _boot_save_slot(bool(_net.get("dedicated", false)), _host_title())
	return Save.peek_world(slot) if slot != "" else {}


func _net_load_save() -> void:
	var title: String = String(Net.session.get("session_name", ""))
	var slot: String = _boot_save_slot(Net.dedicated, title)
	if slot == "" and Net.dedicated and Universe.uname == "" and _args.has("--new-world"):
		var kept: String = Save.set_aside(Save.net_auto_slot(title))
		if kept != "":
			print("СЕРВЕР: новый мир (--new-world), прежнее сохранение отложено: %s" % kept)
	if slot == "":
		return
	var saved_at: int = Away.stamp_of(Save.path_for(slot))
	# Когда сервер был жив в последний раз: по своей отметке, а нет её — по записи файла мира.
	var alive_at: int = maxi(NetLapse.alive_stamp(NetLapse.alive_file), saved_at)
	if Save.load_net(slot):
		print("СЕТЬ: загружено сохранение «%s» (%.1f мс), игроков ждёт %d" % [slot,
				Save.last_load_ms, Net.parked.size()])
		DailyTask.announce()   # мир дня с заданием (ADR-023, § 8): напомнить хосту задание и счёт
		Away.welcome(saved_at)   # мир отдыхал, пока его никто не держал (docs/come-back.md)
		# Сроки хозяев (NetLapse, ADR-018, этап С2). Сервер стоял — войти было нельзя, и это время
		# в срок не идёт; чей срок всё же вышел — хозяйство общее.
		var down: int = NetLapse.skip_downtime(alive_at)
		if down > 0:
			print("СЕРВЕР: сервер стоял %s — это время в срок хозяев не идёт" % NetAway.span_text(float(down)))
		var freed: int = NetLapse.sweep()
		_keep_rest(slot, down > 0 or freed > 0)
		if Save.last_idle_dropped > 0:
			# Проверки после обновлений, заходы на минуту и «сервер» прошлых запусков.
			print("СЕТЬ: героев без дел из сохранения не взято: %d" % Save.last_idle_dropped)
	else:
		print("СЕТЬ: сохранение «%s» не загружено: %s" % [slot, Save.last_error])
		_keep_unreadable(slot)


## Сервер: сохранение есть, но не читается (другая версия, битый файл). Мир начнётся
## заново, и рассвет записал бы его поверх — откладываем старый файл, чтобы его можно было
## вернуть или разобрать.
func _keep_unreadable(slot: String) -> void:
	if not Net.dedicated or not Save.exists(slot):
		return
	var kept: String = Save.set_aside(slot)
	if kept != "":
		print("СЕРВЕР: нечитаемое сохранение отложено, мир начат заново: %s" % kept)


# ------------------------------------------------- СЕТЬ: КОМАНДА (ADR-002 § 4.8, MP-J #95)
## Перекличка (G), маска и «глюк» двойника, удар по своему — NetTeam
## (scripts/net/net_team.gd). Без сети узла нет.
var net_team: NetTeam = null


func _net_team_start() -> void:
	if net_team != null or net_players == null:
		return
	net_team = NetTeam.new()
	add_child(net_team)
	net_team.start(self)


# ------------------------------------------------- СЕТЬ: ЧАТ (docs/chat.md)
## Готовые фразы и свой текст с фильтром слов — NetChat (scripts/net/net_chat.gd).
## Без сети узла нет.
var net_chat: NetChat = null


func _net_chat_start() -> void:
	if net_chat != null or net_players == null:
		return
	net_chat = NetChat.new()
	add_child(net_chat)
	net_chat.start()


# ------------------------------------------------- МЕНЮ «ЗАГРУЗИТЬ» (#132)
## Одиночная игра из меню «Загрузить»: Net.session = {mode: single, seed: сид файла,
## load: слот} — мир уже построен по сиду, слот кладётся поверх (Save.load_game, как F9).
## Ключ снимается: перезапуск (R после финала) — новый забег на том же сиде.
func _menu_load() -> void:
	if Net.is_online() or String(Net.session.get("mode", "")) != "single" or not Net.session.has("load"):
		return
	var slot: String = String(Net.session["load"])
	Net.session.erase("load")
	var saved_at: int = Away.stamp_of(Save.path_for(slot))
	if Save.load_game(slot):
		print("МЕНЮ: загружено сохранение «%s» (%.1f мс), день %d" % [slot, Save.last_load_ms,
				Game.day_number])
		if Game.creative:
			Game.notify("Мастерская загружена: всё есть и ничего не грозит.", Color(0.75, 1.0, 0.85))
		else:
			Game.notify(tr("Забег загружен: день %d.") % Game.day_number, Color(0.6, 1.0, 0.75))
			DailyTask.announce()   # мир дня: напомнить задание и сколько сделано (ADR-023, § 7)
			Game.fair.tell_first_run()
		# Пока игрока не было, мир рос (Away): что выросло — карточкой «С возвращением!». F9 сюда
		# не идёт: там игрок никуда не уходил.
		if not Away.welcome(saved_at).is_empty():
			_away_card.call_deferred()
	else:
		print("МЕНЮ: сохранение «%s» не загружено: %s" % [slot, Save.last_error])
		Game.notify(tr("Загрузить нельзя: %s.") % tr(Save.last_error), Color(1.0, 0.6, 0.4))


## Карточка «С возвращением!» — когда сцена уже собрана и герой на месте. Сценарии и автотест
## открывают её сами: карточка поверх мира ставит игру на паузу.
func _away_card() -> void:
	if UI.pause != null and not Game.scenario_mode and not _args.has("--test"):
		UI.pause.show_away(Away.report)


# ------------------------------------------------- РЕДАКТОР КАРТЫ (ADR-011, этап М5)
## Мастерская открывается редактором карты (MapEditor): котика на карте нет, камера
## свободная, блоки — из палитры. Узел есть в любой одиночной игре и спит, пока игра не
## мастерская: загрузили мастерскую (F9, «Вернуться в редактор») — он просыпается сам.
## В сети и в главе редактора нет. Сценарии и автотест открывают его сами (wanted):
## мастерская в них остаётся прежней, с котиком, — так её и проверяют этапы М1–М4.
var map_editor: MapEditor = null


func _editor_start() -> void:
	if map_editor == null or Net.is_online() or Game.in_mission() or _net.has("scenario"):
		return
	# «Играть» у слота мастерской в меню: её карта — и сразу обычная игра на ней.
	if not bool(Net.session.get("play", false)):
		return
	Net.session.erase("play")
	if not Game.creative:
		return
	player.global_position = map_editor.stand_near(World.spawn_point)
	player.vel = Vector2.ZERO
	if Creative.play_map(player, self) == "":
		Game.notify(tr("Играть не вышло: %s. Открыт редактор.") % tr(Save.last_error), Color(1.0, 0.6, 0.4))
		return
	UI.hud.clear_notes()
	for line in Creative.play_intro(UI.touch_on):
		Game.notify(line, Color(0.75, 1.0, 0.85))


# ------------------------------------------------- ПАУЗА: ВЫХОД В МЕНЮ (#119)
## «Сохранить и выйти в меню» / «Выйти в меню» паузы (PauseMenu): сохранение уже сделано
## (или от него отказались). Сеть: клиент отключается, хост заканчивает сессию (Net.leave);
## в меню уводят NetLobby и _on_net_ended, как при обрыве, — здесь только если никто не
## увёл (одиночная, хост без лобби: --mp-host). Сценарий (--scenario=) переносит раннер
## через меню сам: ScenarioRunner.carry_over.
func exit_to_menu() -> void:
	UI.pause.close(false)
	if Net.is_online():
		Net.leave()
	else:
		Net.session = {}   # выбор одиночной игры прочитан; меню начнёт с чистого
	get_tree().paused = false
	_exit_to_menu_now.call_deferred()


func _exit_to_menu_now() -> void:
	if is_inside_tree() and get_tree().current_scene == self and ResourceLoader.exists(MENU_SCENE):
		get_tree().change_scene_to_file(MENU_SCENE)


## Столбик постоянной базы. Следует за Game.base_mark_cell(): капсула, пока игрок
## не перенёс метку на свой сундук. Не элемент HUD — рисуется в мире, как табличка руины.
class BaseMark extends Node2D:
	var _cell: Vector2i = Vector2i(-99, -99)

	func _process(_delta: float) -> void:
		if not Game.has_method("base_mark_cell"):
			return
		var cell: Vector2i = Game.base_mark_cell()
		if cell == _cell:
			return
		_cell = cell
		global_position = World.cell_to_world(cell) + Vector2(0.0, -10.0)
		queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(-1.0, -2.0, 2.0, 12.0), Color(0.55, 0.85, 1.0, 0.9))
		draw_colored_polygon(PackedVector2Array([
			Vector2(0.0, -14.0), Vector2(7.0, -8.0), Vector2(0.0, -2.0),
		]), Color(0.35, 1.0, 0.7, 0.95))
		draw_rect(Rect2(-8.0, -16.0, 16.0, 1.0), Color(0.7, 0.95, 1.0, 0.5))
