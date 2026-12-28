extends "res://scripts/autoload/game_light.gd"
## Глобальное состояние: время суток, волны фантомов, задания, прогресс, цель игры.
## Номер смены day_number, герои player и local_player, глава mission — в лёгкой части
## (game_light.gd): её одной хватает меню.
## Строку целиком переводит notify (Tr.shown) у того, кто её видит; с подстановкой — Tr.pack.
# i18n: таблицы notify:0

signal notification(text: String, color: Color)
signal task_completed(total: int, done: int)
signal state_changed(state: int)
## Новая смена началась — рассвет, ночь кончилась (ADR-001, § 4.1).
signal day_started(day: int)
## Этап цели сменился (ADR-001, § 4.7; этапы ведёт #32).
signal objective_changed(stage: int)
## Выдан следующий чертёж (имя предмета из BLUEPRINT_ORDER). Панель крафта
## сбрасывает кэш списка рецептов.
signal blueprint_changed(name: String)

enum State { PLAYING, DEAD, WON }

const DAY_LENGTH: float = Balance.DAY_LENGTH
const RELAY_TIME: float = Balance.RELAY_TIME

var state: int = State.PLAYING
var time_of_day: float = Balance.START_TIME ## доля цикла: старт на рассвете (NIGHT_END)
var tasks_total: int = 0
var tasks_done: int = 0
## Чертежи команды (ADR-005 § 7.1, #169): имена предметов из BLUEPRINT_ORDER
## в порядке выдачи. Не предмет — запись. В сети пока локально: маска в global
## ждёт очереди PROTO (эпик #182).
var blueprints: PackedStringArray = PackedStringArray()
var wave: int = 0
var game_time: float = 0.0
var relay_req: Dictionary = {}
## Вклад деталей в ядро (глава «Сигнал», сеть #139). Свободная игра его не требует:
## там запуск — семь дуг. Старый файл без словаря читается как пустой вклад.
var relay_have: Dictionary = {}
var relay_active: bool = false
var relay_timer: float = 0.0
## Семь дуг Радужного ядра (ADR-005 § 6.3, #175): бит i — цвет 1 << i зажжён.
## Живут в забеге, не в блоке: ядро сняли — дуги не гаснут.
var core_arcs: int = 0
## Клетка активного ядра. (-1, -1) — ядра нет, возрождение у капсулы лагеря.
var core_cell: Vector2i = Vector2i(-1, -1)
## Все поставленные ядра, последнее — активное.
var core_cells: Array[Vector2i] = []
## Радужный кот (#176). Выходит из клетки активного ядра (core_cell).
## IN_CORE — сидит, заряд полон. OUT — летит. RECHARGE — сидит, копит луч.
enum CatState { IN_CORE, OUT, RECHARGE }
var cat_state: int = CatState.IN_CORE
## Секунды луча, уже накопленные в ядре. Полон при CAT_RECHARGE.
var cat_charge: float = Balance.CAT_RECHARGE
## Уже выходил в эту ночь после сигнала. Сбрасывается на рассвете.
var _cat_night: bool = false
var stats_mined: int = 0
## Клетки руды, сломанные руками (уголь, медь, железо, кристалл).
## Хлам, глина и камень не считаются: белый луч у поверхности их не заменяет (#212).
var stats_ore: int = 0
## Ночей, дожитых до рассвета (не номер смены: день 1 ещё не ночь).
var nights_survived: int = 0
var stats_crafted: int = 0
var stats_kills: int = 0
var stats_deaths: int = 0              ## Смертей за забег (респаун — #29).
## Задание дня (ADR-023, § 7; считает DailyTask): какое задание досталось этому миру, сколько
## сделано по заданиям-событиям (и на какую глубину спускался герой) и выполнено ли оно.
var daily_key: String = ""
var daily_have: int = 0
var daily_done: bool = false
## Сценарии сами создают фантомов: директор угрозы (Threat, #27) при этом
## флаге волны не ведёт. Ставит main.gd.
var scenario_mode: bool = false
## Этап цели свободной игры (ADR-005 § 6.3–6.4, #212):
## 0 — не начато, 1 — поставить горелку, 2 — добыть руду,
## 3 — пережить ночь, 4 — шесть дуг, 5 — запустить, 6 — удержать сигнал.
var objective_stage: int = 0
## Мир этой игры нарисован в мастерской («Играть на этой карте», Creative.play_map): по номеру
## мира такой же не открыть, и журнал номер не называет (ADR-023). Флаг живёт в сохранении.
var offline_friend_map: bool = false   ## Принятая карта остаётся в одиночной игре (ADR-033).
var handmade: bool = false
## Одна игра, включая копии слотов, историю и перелёты. Номер мира для этого
## не годится: на нём можно начать новое прохождение.
var fish_run: String = str(Profile.new_uid())
var fish_draws: Dictionary = {}
var dawn_paid: Dictionary = {}   ## peer_id → фактическая выплата на последнем рассвете
var dawn_skipped: bool = false
## Мастерская — режим «креатив» (docs/adr/0011-workshop.md): всё есть и ничего не грозит.
## Флаг живёт в сохранении; правила мира без опасностей — WorldPack.peaceful. Только одиночная
## игра: в сети флаг не поднимается. Слоты, каталог вещей и слова — Creative.
var creative: bool = false:
	set(v):
		var was: bool = creative
		creative = v
		WorldPack.peaceful = v
		Skills.frozen = v   # в мастерской навыки не учат: рыбки и навыки профиля она не трогает
		# Рюкзак мастерской открыт целиком (Player.apply_skills): режим сменила загрузка —
		# перечитать его у своего героя.
		if was != v and player != null and is_instance_valid(player) and player.has_method("apply_skills"):
			player.apply_skills(player.skills)
		if not v:
			clock_mode = Creative.CLOCK_RUN
## Кнопка времени мастерской (этап М2): Creative.CLOCK_RUN — часы идут сами; утро, день и
## ночь — часы стоят на этом времени суток: лучи и свет проверяют в темноте, а она не уходит.
var clock_mode: int = Creative.CLOCK_RUN
## Редактор карты (ADR-011, этап М5): мастерская без котика — свободная камера, палитра и
## кисти (MapEditor). Котик спрятан и висит над миром, как «сервер» выделенного сервера.
## Флаг в сохранение не идёт: мастерская из меню сама открывается редактором.
var editing: bool = false
## Что редактор помнит о себе в сохранении: где стояла камера, масштаб, быстрый ряд кистей
## ({} — редактор эту мастерскую ещё не открывал). Ключи — MapEditor.state().
var editor_state: Dictionary = {}


## Следующее положение кнопки времени: идёт само → утро → день → ночь → идёт само.
## Возвращает строку для игрока. Вне мастерской ничего не делает.
func cycle_clock() -> String:
	if not creative:
		return ""
	set_clock((clock_mode + 1) % Creative.CLOCK_TIMES.size())
	if clock_mode == Creative.CLOCK_RUN:
		return Tr.pack("Время: пошло само. Сейчас %s.", [Tr.word(phase_name(), true)])
	return Tr.pack("Время: %s, часы стоят.", [Tr.word(Creative.CLOCK_NAMES[clock_mode])])


## Поставить кнопку времени в положение mode. Часы переводятся без рассвета: смены в
## мастерской не в счёт, «День N» и рыбок за ночь здесь нет.
func set_clock(mode: int) -> void:
	clock_mode = clampi(mode, 0, Creative.CLOCK_TIMES.size() - 1) if creative else Creative.CLOCK_RUN
	if clock_mode != Creative.CLOCK_RUN:
		time_of_day = Creative.CLOCK_TIMES[clock_mode]


## Стоят ли часы суток: мастерская, кнопка времени не в положении «идёт само».
func clock_stopped() -> bool:
	return creative and clock_mode != Creative.CLOCK_RUN


func _ready() -> void:
	relay_req = DB.relay_req.duplicate()
	# СЕТЬ (#139): требование релея от числа героев — на входе и выходе героя.
	player_joined.connect(_on_heroes_changed.unbind(1))
	player_left.connect(_on_heroes_changed.unbind(1))


## Сброс забега (при перезапуске сцены).
func reset_run() -> void:
	state = State.PLAYING
	creative = false                # мастерскую включает main.gd (меню) или файл сохранения
	offline_friend_map = false
	handmade = false
	fish_run = str(Profile.new_uid())
	fish_draws = {}
	dawn_paid = {}
	dawn_skipped = false
	editing = false
	editor_state = {}
	time_of_day = Balance.START_TIME
	day_number = 1
	tasks_done = 0
	blueprints = PackedStringArray()
	wave = 0
	game_time = 0.0
	relay_active = false
	relay_timer = 0.0
	lock_quest = 0
	neighbour_state = 0
	_neighbour_tip = 0
	knock.reset()
	brew_state = 0
	light_blooms = 0
	star_song.load_state({}, false)
	if is_instance_valid(star_echo):
		star_echo.reset()
	rest_used = 0.0
	squirrel_fed.clear()   # отдых белок — у каждого мира свой (#1245)
	world_schemes = []
	world_cards = []
	Chronicle.reset()               # хроника — у каждого мира своя (страница «Мир» журнала)
	NetLapse.reset()                # сроки хозяев и ничьи фермы — тоже (ADR-018, этап С2)
	core_arcs = 0
	core_cell = Vector2i(-1, -1)
	core_cells = []
	cat_state = CatState.IN_CORE
	cat_charge = Balance.CAT_RECHARGE
	_cat_night = false
	_bird_night = -1
	# Котики-мобы и червь — у каждого забега свои (новая игра не наследует обиды и отдых).
	_ninja_night = -1
	_ninja_came = -1
	ninjas_freed = 0
	kittens_saved = 0
	kitten_key = ""
	_kitten = null
	muro_found = false      # скелет мурозавра — у каждого мира свой (#1263, этап 2)
	muro_by = ""
	muro_seen = []
	_muro_t = 0.0
	volcano_seen = []       # кто поднимался к вулкану
	city_board_key = ""
	city_board_done = 0
	city_salute_key = ""
	_salute_left = 0
	workers_waiting = {}
	farm = {}
	rivalry_enabled = false
	rivalry = FarmRivalry.new()
	fair_rule = NeighborFair.Rule.OPEN
	fair = NeighborFair.new()
	yard_truce = YardTruce.new()
	farm_led = Farm.led_fresh()
	farm_stock = Farm.stock_fresh()
	farm_book = Farm.book_fresh()
	Farm.reset_net()
	waters = []
	waters_key = ""
	# Живые мобы прошлого мира — прочь, а не только ссылки: забытый червь полз по
	# новому миру и грыз его глину (сценарий «свой мир сервера» после «одёжки по
	# биомам»: три клетки тоннеля — и «тот же сид — тот же мир» не сходился).
	for group in ["cat_mob", "shuriken"]:
		for m in get_tree().get_nodes_in_group(group):
			if is_instance_valid(m) and m.get_parent() != null:
				m.get_parent().remove_child(m)
				m.queue_free()
	_giant = null
	_giant_seed = -1
	_worm = null
	_worm_met = null
	_worm_rest_day = -1
	_worm_alone_t = 0.0
	_worm_check_t = 0.0
	_raids = null
	for b in get_tree().get_nodes_in_group("bird"):
		b.queue_free()
	village = Village.fresh_state()
	_village_hinted = false
	SchemeAdvice.reset()
	village_warmth = 0
	flora = []
	_flora_t.resize(0)
	stats_mined = 0
	stats_ore = 0
	nights_survived = 0
	stats_crafted = 0
	stats_kills = 0
	stats_deaths = 0
	daily_key = ""
	daily_have = 0
	daily_done = false
	DailyTask.reset_net()   # задание хоста клиент узнает из пакета GLOBAL заново
	shift_reset()
	# scenario_mode НЕ сбрасывается: это режим запуска (--scenario), а не забега.
	# Раннер сценариев зовёт reset_run() перед каждым сценарием — флаг должен
	# пережить сброс, иначе директор угрозы просыпался посреди сценария.
	objective_stage = 0
	mission = null                  # главу создаёт main.gd после сброса (Campaign.start)
	# --- Цель и релей (#32)
	relay_speed = 1.0
	_objective_t = 0.0
	relay_req = DB.relay_req.duplicate()   # требование от N (#139) — с одиночного
	relay_have = {}
	relay_unattended = false
	signal_sent = false             # бесконечная игра (#174)
	signal_sends = 0
	signal_told = 0
	signal_heard = 0
	# Метка базы (ADR-006 § 4, #315): другой мир — снова у капсулы.
	base_mark = Vector2i(-1, -1)
	base_mark_set = false
	base_mark_pending = Vector2i(-1, -1)
	base_mark_wave = Vector2i(-1, -1)
	raid_active = false
	raid_phase = 0
	raid_number = 0
	raid_target = Vector2i(-1, -1)
	raid_reward_id = 0
	raid_remain = 0.0
	raid_checked = Vector2i(-1, -1)
	raid_damage = ""
	# Пошаговую помощь по мастерской игрок выбирает в HUD.
	guide_latch = 0
	help_hidden = true
	help_borrowed = false
	raid_note = ""
	guide_fiber = false
	guide_lit = false
	# --- Журнал и чертежи (#169): живут один забег.
	Tech.reset()
	_apply_blueprint_flag()
	# Цвета маяка, которые карточка уже видела, тоже живут один забег.
	# Строка налёта тоже: иначе следующий сценарий видит чужую плашку.
	if UI.hud != null:
		UI.hud._pharos_seen = 0
		UI.hud.raid_line = ""
		UI.hud.raid_cell = Vector2i(-1, -1)
	# Котолёт и склад — у каждого забега свои (перелёт вернёт общее сам).
	if voyage != null:
		voyage.reset()


func _process(delta: float) -> void:
	if not Net.is_authority():   # СЕТЬ (ADR-002, § 4.2.6): у клиента — только свои часы
		_net_client_process(delta)
		return
	_poll_raid()
	if state != State.PLAYING:
		return
	game_time += delta
	if not clock_stopped():
		advance_clock(clock_step(time_of_day, delta))
	_tick_cat(delta)
	_tick_birds()
	_tick_mobs()
	_tick_kitten()
	_tick_murosaur(delta)
	_tick_city_salute(delta)
	_tick_village_hint()
	SchemeAdvice.tick(delta)   # какая схема из тетради поможет двору сейчас
	knock.tick(delta)          # вечером снизу стучат: пролог истории
	_tick_flora(delta)
	# Хроника мира: кто пробыл в мире полминуты — гость этой смены.
	Chronicle.tick(delta)
	fair.tick(delta)
	# Рыба в озёрах растёт сама (Fishery): раз в две секунды.
	_waters_t += delta
	if _waters_t >= 2.0:
		Fishery.tick(_waters_t * DAY_LENGTH / Balance.PLAY_CYCLE if play_clock() else _waters_t)
		_waters_t = 0.0
		Farm.publish()
		fair.publish()
		NetLapse.publish_friends()   # друзья хозяйства (Ф2): каждому игроку — его список
	World.tick_dawn_regrow()
	DailyTask.tick(delta)   # задание дня (ADR-023, § 7): сверить счёт раз в секунду
	# Пока игрока не было, руда отрастала (Away): очередь отработала — говорим, сколько.
	var rested: Dictionary = World.take_rest_regrow()
	if not rested.is_empty():
		var ore_note: String = Away.ore_line(rested)
		if ore_note != "":
			notify(ore_note, Away.COLOR, IDs.I.COAL)
	_tick_objective(delta)


## Доли цикла в снимках, сохранениях и кривой освещения остаются прежними.
## Переводим их в секунды с рассвета и обратно только у границы с часами.
func play_clock() -> bool:
	return not creative and not in_mission()


func cycle_seconds() -> float:
	return (Balance.PLAY_CYCLE if play_clock() else DAY_LENGTH) * WorldPack.day_length()


func play_elapsed(t: float) -> float:
	if t < Balance.NIGHT_END or t >= Balance.NIGHT_START:
		return Balance.PLAY_LIGHT + Balance.PLAY_NIGHT * fposmod(t - Balance.NIGHT_START, 1.0) \
				/ (1.0 - Balance.NIGHT_START + Balance.NIGHT_END)
	if t >= Balance.DUSK_START:
		return Balance.PLAY_DAY + Balance.PLAY_DUSK * inverse_lerp(Balance.DUSK_START, Balance.NIGHT_START, t)
	return Balance.PLAY_DAY * inverse_lerp(Balance.NIGHT_END, Balance.DUSK_START, t)


func play_phase(sec: float) -> float:
	var t: float = fposmod(sec, Balance.PLAY_CYCLE)
	if t < Balance.PLAY_DAY:
		return lerpf(Balance.NIGHT_END, Balance.DUSK_START, t / Balance.PLAY_DAY)
	if t < Balance.PLAY_LIGHT:
		return lerpf(Balance.DUSK_START, Balance.NIGHT_START, (t - Balance.PLAY_DAY) / Balance.PLAY_DUSK)
	return fposmod(lerpf(Balance.NIGHT_START, 1.0 + Balance.NIGHT_END,
			(t - Balance.PLAY_LIGHT) / Balance.PLAY_NIGHT), 1.0)


func seconds_to_dawn() -> float:
	if play_clock():
		return (Balance.PLAY_CYCLE - play_elapsed(time_of_day)) * WorldPack.day_length()
	return fposmod(Balance.NIGHT_END - time_of_day, 1.0) * cycle_seconds()


func seconds_to_night() -> float:
	if play_clock():
		return (Balance.PLAY_LIGHT - play_elapsed(time_of_day)) * WorldPack.day_length()
	return (Balance.NIGHT_START - time_of_day) * cycle_seconds()


## Один и тот же шаг для хоста и клиента. Переход через сумерки не теряет остаток кадра.
func clock_step(t: float, delta: float) -> float:
	var seconds: float = delta / WorldPack.day_length()
	if not play_clock():
		return seconds / DAY_LENGTH
	var whole: float = floorf(seconds / Balance.PLAY_CYCLE)
	var rest: float = fposmod(seconds, Balance.PLAY_CYCLE)
	if rest == 0.0:
		return whole
	var after: float = play_phase(play_elapsed(t) + rest)
	return whole + fposmod(after - t, 1.0)


## Сдвинуть часы суток на dt (доля цикла). Рассвет из ночи считает смену и ночь.
## Прыжок длиннее цикла ночь не засчитывает: её надо пересечь, а не перескочить.
func advance_clock(dt: float, skip_night: bool = false) -> void:
	if dt <= 0.0:
		return
	var prev_t: float = time_of_day
	time_of_day = fmod(prev_t + dt, 1.0)
	if time_of_day < 0.0:
		time_of_day += 1.0
	# Рассвет — только переход через NIGHT_END. Шаг из глубокой ночи (0.80) к 0.04
	# границу не пересекает. Шаг длиннее цикла тоже не считается: ночь надо пройти.
	var crossed: bool = false
	if dt > 0.0 and dt < 1.0:
		if prev_t < Balance.NIGHT_END:
			crossed = time_of_day >= Balance.NIGHT_END and time_of_day < prev_t + dt + 0.0001
		elif prev_t >= Balance.NIGHT_START:
			crossed = time_of_day >= Balance.NIGHT_END and time_of_day < Balance.NIGHT_START and time_of_day < prev_t
	if not crossed:
		return
	day_number += 1
	dawn_paid.clear()
	var heroes: Array = players if not players.is_empty() else [local_player]
	dawn_skipped = skip_night or (is_instance_valid(local_player) and not heroes.any(
			func(h) -> bool: return is_instance_valid(h) and not h.dead and not h.server_ghost))
	if not dawn_skipped:
		nights_survived += 1
	_cat_night = false
	# Мир восстанавливается: руда в тумане и деревья на лугах (хост; в сценариях — по флагу).
	if Net.is_authority() and (not scenario_mode or regrow_in_scenario):
		World.start_dawn_regrow(day_number)
	# Пережил ночь — рыбки каждому живому герою и, когда подошёл срок, подарок рассвета.
	var farm_said: Array = []
	if Net.is_authority():
		for h in heroes:
			if dawn_skipped or not is_instance_valid(h) or h.dead or h.server_ghost:
				continue
			var key: String = "dawn_%s_%d" % [fish_run, WormPets.uid_of(h)]
			if give_fish(h, FISH_DAWN, key, day_number, "dawn"):
				dawn_paid[int(h.peer_id)] = FISH_DAWN
			if gifts_on():
				h.call("gift_dawn", nights_survived)
		# Погибли и проспали ночь — смена ярмарки всё равно засчитана; пустой сервер её не закрывает.
		fair.dawn(day_number, dawn_skipped, heroes.any(
				func(h) -> bool: return is_instance_valid(h) and not h.server_ghost))
		farm_said = _farm_shifts()
		if not dawn_skipped:
			farm_said.append_array(Workers.dawn_guests(heroes))
	if not dawn_skipped and not on_paper and not Net.is_online() and not creative and not in_mission() \
			and is_instance_valid(local_player) and (yard_truce.upset or yard_truce.rested or yard_truce.traded):
		yard_truce.next_shift()
	if rivalry_active() and is_instance_valid(local_player):
		# Обычная книга уже закрыла вчерашний день; сегодня работники ещё не брали плату.
		var uid: int = WormPets.uid_of(local_player)
		rivalry.dawn(day_number, uid, dawn_skipped, Farm.wages_on(uid, day_number - 1))
	# Хроника мира закрывает прошлую смену раньше всех: автосохранение рассвета пишет её уже
	# закрытой.
	Chronicle.on_day(day_number)
	day_started.emit(day_number)
	_dawn_notes(day_number)
	shift_summary(int(dawn_paid.get(local_player.peer_id, 0)) if is_instance_valid(local_player) else 0)
	_farm_tell(farm_said)
	update_objective()


const DAWN_COLOR: Color = Color(0.9, 0.9, 0.7)


## Строки рассвета: смена, а в Городе котиков в редкую смену — какая сегодня в лавках редкость
## (CityShop.dawn_line, #1323); дома, в Мурграде, — что сегодня в лавке разведчика, если рыбок на это
## хватает (CityShop.home_line). Одинаково у хоста и у клиента (net_apply_global).
func _dawn_notes(day: int) -> void:
	notify(dawn_line(day), DAWN_COLOR)
	var rare: String = CityShop.dawn_line(day)
	if rare != "":
		notify(rare, CityShop.RARE_COLOR)
	var home: String = CityShop.home_line(day, Profile.read_fish())
	if home != "":
		notify(home, CityShop.HOME_COLOR)


# ------------------------------------------------------------ ИТОГ СМЕНЫ (ADR-016, В2)
## Подводим итоги дня: на рассвете — строка «За смену: …» с тем, что герой
## успел, а хозяину — итог хозяйства за смену (Farm.shift_line): рыбки по книге, рекорд и одна
## причина недобора. Счёт свой у каждой машины: рыбки — свои (fish_local), выкопанное, сделанное
## и тени — у того, кто считает мир.

## Рыбок своему профилю за эту смену и счётчики забега на её начало.
## Итог закрытого дня живёт до следующего рассвета или смены мира.
## Деньги и счётчики не начисляются повторно при показе карточки.
var day_report: Dictionary = {}
var day_placed: int = 0
var shift_fish: int = 0
var _shift0: Dictionary = {}
## Сценарии строку итога не видят, пока сами не попросят (в них рассветы идут пачками).
var shift_in_scenario: bool = false
const SHIFT_COLOR: Color = Color(0.82, 0.95, 1.0)
const RECORD_COLOR: Color = Color(1.0, 0.85, 0.4)


func _shift_marks() -> Dictionary:
	return {"mined": stats_mined, "ore": stats_ore, "crafted": stats_crafted, "kills": stats_kills,
			"placed": day_placed, "explored": World.explore_cells}


## Начать счёт смены заново (новая игра, загрузка, рассвет).
func shift_reset() -> void:
	day_report = {}
	day_placed = 0
	shift_fish = 0
	_shift0 = _shift_marks()


## Слова строки итога по счётчикам, в порядке показа.
const SHIFT_WORDS: Array = [
	["fish", "рыбок +%d"], ["mined", "выкопано %d"], ["ore", "руды %d"],   # i18n: таблица
	["explored", "открыто клеток %d"],   # i18n: таблица
	["placed", "поставлено %d"], ["crafted", "сделано %d"], ["kills", "теней %d"],   # i18n: таблица
]


## Что сделано за смену: счётчик → число, только то, что не ноль.
func shift_counts() -> Dictionary:
	if _shift0.is_empty():
		_shift0 = _shift_marks()
	var now: Dictionary = _shift_marks()
	var out: Dictionary = {}
	if shift_fish > 0:
		out["fish"] = shift_fish
	for key in now:
		var n: int = int(now[key]) - int(_shift0.get(key, 0))
		if n > 0:
			out[key] = n
	return out


## Рассвет: сказать, что успел за смену, и начать счёт заново. Одни рыбки рассвета — не итог:
## строка молчит, пока герой ничего не сделал.
func shift_summary(bonus: int = 0) -> String:
	var got: Dictionary = shift_counts()
	var only_dawn: bool = got.size() == 1 and int(got.get("fish", 0)) > 0 and int(got["fish"]) <= bonus
	shift_reset()
	if creative or (scenario_mode and not shift_in_scenario):
		return ""
	if not in_mission():
		day_report = {"day": day_number - 1, "counts": got, "bonus": bonus}
	# В главе итога дня в ленте нет (#1483): глава ведёт своим шагом, а «За день: …» — про
	# свободную игру.
	if got.is_empty() or only_dawn or in_mission():
		return ""
	var words: PackedStringArray = PackedStringArray()
	for pair in SHIFT_WORDS:
		if got.has(pair[0]):
			words.append(Tr.s(String(pair[1])) % int(got[pair[0]]))
	var line: String = Tr.s("За день: %s.") % " · ".join(words)
	notify(line, SHIFT_COLOR)
	return line


## Рассвет у того, кто считает мир: вчерашняя смена каждого хозяйства закрыта (рекорд пишется
## раньше автосохранения рассвета). Итог — строки хозяевам [герой, строка, цвет]: их говорит
## _farm_tell после строки «День N» и личного итога. Причина недобора почты — до старта ракеты:
## она улетит в такте площадки, уже после рассвета (MailPad.short_of).
func _farm_shifts() -> Array:
	var out: Array = []
	for h in (players if not players.is_empty() else [local_player]):
		if h == null or not is_instance_valid(h):
			continue
		var uid: int = WormPets.uid_of(h)
		var r: Dictionary = Farm.close_day(uid, day_number)
		if r.is_empty() or creative or (scenario_mode and not shift_in_scenario):
			continue
		var line: String = Farm.shift_line(day_number - 1, r, MailPad.short_of(uid))
		if line != "":
			out.append([h, line, RECORD_COLOR if bool(r["record"]) else SHIFT_COLOR])
		# Двор впервые сам принёс рыбки — один раз строка о ярмарке (NeighborFair.invite_line).
		var invite: String = fair.invite_line(h, r)
		if invite != "":
			out.append([h, invite, SHIFT_COLOR])
	return out


## Итог хозяйства — хозяину (герою клиента — личной строкой: переведёт он сам, Tr.pack).
func _farm_tell(said: Array) -> void:
	for e in said:
		var h = e[0]
		if h != null and is_instance_valid(h):
			h.call("tell", String(e[1]), e[2])


## Строка рассвета. Про тени — только там, где они есть: в мастерской и в мире без теней
## (файл мира: rules.phantoms или rules.night_danger) пугать нечем.
func dawn_line(day: int) -> String:
	if creative:
		return "Утро в мастерской."   # i18n: таблица — строку переводит notify
	if WorldPack.night_danger() <= 0.0:
		return Tr.pack("День %d. Доброе утро!", [day])
	return Tr.pack("День %d. Тени стали хитрее.", [day])


func is_night() -> bool:
	return time_of_day >= Balance.NIGHT_START or time_of_day < Balance.NIGHT_END


## Сумерки: ночь ещё не началась, но уже близко — время телеграфа (§ 4.1).
func is_dusk() -> bool:
	return time_of_day >= Balance.DUSK_START and time_of_day < Balance.NIGHT_START


func daylight() -> float:
	## 0 — глубокая ночь, 1 — полдень. Кусочно-линейная кривая без скачков;
	## на границе ночи (NIGHT_START) ровно COLLECTOR_MIN_DAYLIGHT — коллектор
	## молчит в ту же секунду, когда начинается ночь.
	var t: float = time_of_day
	var dawn: float = Balance.NIGHT_END
	var night: float = Balance.NIGHT_START
	var solar: float = Balance.COLLECTOR_MIN_DAYLIGHT
	if t < dawn:
		return lerpf(0.0, 0.55, t / dawn)
	if t < 0.30:
		return lerpf(0.55, 1.0, (t - dawn) / (0.30 - dawn))
	if t < 0.55:
		return lerpf(1.0, 0.72, (t - 0.30) / 0.25)
	if t < night:
		return lerpf(0.72, solar, (t - 0.55) / (night - 0.55))
	return lerpf(solar, 0.0, (t - night) / (1.0 - night))


## Иконка последнего уведомления. Сигнал остаётся (text, color): лишний аргумент
## ломает чужие connect. HUD читает last_note_icon.
var last_note_icon: int = 0


## Вес удара (аудит 2026-12, § 4): игра на sec секунд замирает. Только в одиночной игре и при
## обычном ходе часов: в сети мир идёт у всех сразу, а сценарии ускоряют время сами. Часы
## возвращает таймер дерева, а не тот, кто ударил: его могли уже снять со сцены. true — замерла.
func hit_stop(sec: float) -> bool:
	if not clock_hold():
		return false
	get_tree().create_timer(sec, true, false, true).timeout.connect(clock_free)
	return true


## Остановить часы игры до clock_free: вес удара и расчёт атомного взрыва (Blast.detonate_paced).
## false — нельзя: мир общий, часы уже стоят или их ускорил сценарий.
func clock_hold() -> bool:
	if Net.is_online() or Engine.time_scale != 1.0 or (scenario_mode and not feel_in_scenario):
		return false
	Engine.time_scale = 0.0
	return true


func clock_free() -> void:
	if Engine.time_scale == 0.0:
		Engine.time_scale = 1.0


## Строку, отданную целиком, уведомление переводит само (docs/adr/0013-localization.md):
## Game.notify("Кот заряжен. Ждёт ночь.") в английской игре выйдет по-английски. Строку с
## подстановкой собирает Tr.pack — шаблон и подстановки переводит Tr.shown здесь, у того, кто
## её видит (этап Л3б); собранную tr() там, где её собирают, отдают уже готовой.
func notify(text: String, color: Color = Color(0.85, 0.9, 1.0), icon: int = 0) -> void:
	last_note_icon = icon
	notification.emit(Tr.shown(text), color)


func complete_task() -> void:
	tasks_done += 1
	task_completed.emit(tasks_total, tasks_done)
	notify(Tr.pack("Задание выполнено! (%d/%d)", [tasks_done, tasks_total]), Color(0.4, 0.95, 0.6))


# ---------------------------------------------------------- ЧЕРТЕЖИ (#169)
## Имена из Balance.BLUEPRINT_ORDER, которые уже есть в IDs.I. Отсутствующие
## (их заводят C*, E2, F1) пропускаются с предупреждением — после слияния список
## заработает целиком без правок здесь. Кэш на состав IDs: за забег он не меняется.
var _bp_order: PackedStringArray = PackedStringArray()
var _bp_ids: PackedInt32Array = PackedInt32Array()
var _bp_ready: bool = false


func _ensure_blueprint_order() -> void:
	if _bp_ready:
		return
	_bp_ready = true
	_bp_order = PackedStringArray()
	_bp_ids = PackedInt32Array()
	for name in Balance.BLUEPRINT_ORDER:
		var key: String = String(name)
		if not IDs.I.has(key):
			push_warning("чертёж «%s» пропущен: предмета ещё нет в IDs.I" % key)
			continue
		_bp_order.append(key)
		_bp_ids.append(IDs.I.id_of(key))


## Имена чертежей, которые игра уже умеет выдавать (подмножество BLUEPRINT_ORDER).
func blueprint_order() -> PackedStringArray:
	_ensure_blueprint_order()
	return _bp_order


## Сколько чертежей игра умеет выдать сейчас (знаменатель строки «N из M»).
func blueprint_total() -> int:
	return blueprint_order().size()


## Есть ли чертёж на предмет (по id или по имени из BLUEPRINT_ORDER).
func has_blueprint(item_id) -> bool:
	_ensure_blueprint_order()
	var name: String = ""
	if item_id is String:
		name = String(item_id)
	else:
		var i: int = _bp_ids.find(int(item_id))
		if i < 0:
			return false
		name = String(_bp_order[i])
	return blueprints.has(name)


## Имя предмета по id чертежа (пусто — предмета нет или это не чертёж).
func blueprint_name(item_id: int) -> String:
	_ensure_blueprint_order()
	var i: int = _bp_ids.find(item_id)
	if i < 0:
		return ""
	return String(_bp_order[i])


## Подпись предмета чертежа: имя из DB, если предмет уже есть, иначе имя из списка.
func blueprint_label(name: String) -> String:
	_ensure_blueprint_order()
	var i: int = _bp_order.find(name)
	if i < 0:
		return name
	return DB.item_name(int(_bp_ids[i]))


## Следующий ещё не выданный чертёж: имя или "" , если всё выдано.
func next_blueprint_name() -> String:
	for name in blueprint_order():
		if not blueprints.has(name):
			return String(name)
	return ""


## Выдать следующий чертёж из списка. id предмета или −1, если всё выдано.
## Уведомление и кольцо — у вызывающего (терминал знает место).
func give_next_blueprint() -> int:
	var name: String = next_blueprint_name()
	if name == "":
		return -1
	blueprints.append(name)
	blueprint_changed.emit(name)
	return IDs.I.id_of(name)


## --blueprints=all: все доступные чертежи сразу (сценарии, как раньше unlock_to).
func _apply_blueprint_flag() -> void:
	if not OS.get_cmdline_user_args().has("--blueprints=all"):
		return
	blueprints = blueprint_order().duplicate()


func set_state(s: int) -> void:
	if state == s:
		return
	state = s
	state_changed.emit(s)


## Сменить этап цели (§ 4.7). Сигнал уходит только при реальной смене.
func set_objective_stage(s: int) -> void:
	if objective_stage == s:
		return
	objective_stage = s
	objective_changed.emit(s)


## Время суток — ключ: переводит тот, кто показывает (HUD.day_label, ADR-013).
func phase_name() -> String:
	if is_night():
		return "НОЧЬ"   # i18n: таблица
	if is_dusk():
		return "СУМЕРКИ"   # i18n: таблица
	if time_of_day < 0.3:
		return "УТРО"   # i18n: таблица
	if time_of_day < 0.55:
		return "ДЕНЬ"   # i18n: таблица
	return "ВЕЧЕР"   # i18n: таблица


# ------------------------------------------------- ЦЕЛЬ И ЯДРО (ADR-005 § 6.3–6.4, #175, #212)
## Шесть этапов свободной игры. Этап выводится из состояния забега раз в
## OBJECTIVE_CHECK_INTERVAL и только растёт:
##   1. Поставить горелку — живая Burner на карте (или уже прочитанный терминал).
##   2. Добыть — сломать Balance.FREE_ORE_NEED клеток руды (не глину и не камень).
##   3. Пережить ночь — рассвет после ночи, nights_survived ≥ FREE_NIGHTS_NEED.
##   4. Зажечь шесть дуг — луч чистого цвета в клетку ядра ставит бит core_arcs.
##      Белый (маска 7) дугу не зажигает: это ясный свет шахты, не седьмой цвет.
##   5. Запустить ядро — E 3 с у активного ядра. Релей стартует от поставленного
##      ядра и шести дуг (ADR-006 § 2, #315). Этапы 1–3 карточку ведут, запуск не держат.
##      Белый луч сам этап добычи не закрывает.
##   6. Удержать сигнал — Balance.RELAY_TIME с; директор угрозы в режиме релея
##      (cap RELAY_HOLD_CAP, двойник — сразу после разведчика). Сигнал ушёл — мир живёт
##      дальше, и послать его можно снова (ADR-006 § 2).
## Старое сохранение: этап 1–3 (ядро / дуги / запуск) сдвигается на +3,
## этап > 6 сжимается в удержание. Уже идущий отсчёт не откатывается.

const OBJECTIVE_STAGES: int = 6
const OBJECTIVE_CHECK_INTERVAL: float = 0.25
## Названия этапов для HUD и инвентаря (индекс — номер этапа).
# i18n: таблица — переводит показ (HUD, objective_text)
const OBJECTIVE_TITLES: Array = [
	"", "ПОСТАВЬ ГОРЕЛКУ", "ДОБУДЬ РУДУ", "ПЕРЕЖИВИ НОЧЬ",
	"ЗАЖГИ ДУГИ", "ПОШЛИ СИГНАЛ", "УДЕРЖИ СИГНАЛ",
]
## Имена семи дуг: индекс — бит core_arcs, значение — маска Beams.
## Белый в списке есть для главы «Радуга» (#179). В свободной игре
## core_feed его не ставит (#212): коллектор не закрывает цель.
const CORE_ARC_COLOR: Array[int] = [Beams.R, Beams.G, Beams.B, Beams.Y, Beams.C, Beams.M, Beams.W]
## Свободная игра: шесть чистых цветов. Глава: все семь, включая белый.
const CORE_ARCS_FREE: int = 0x3F
const CORE_ARCS_FULL: int = 0x7F
## Отметки отсчёта (секунд до конца), на которых игроку напоминают, сколько держаться.
const RELAY_REMINDERS: Array = [60, 30, 10]
const RELAY_COLOR: Color = Color(0.4, 1.0, 0.8)

## Ускорение отсчёта удержания — для тестов (сценарий relay). В игре всегда 1.
var relay_speed: float = 1.0
var _objective_t: float = 0.0
## Сеть: отсчёт стоит — у ядра нет живого героя на связи (§ 4.7, «зона удержания»).
var relay_unattended: bool = false
## Кот уже выходил в это удержание (#176). Сбрасывается вместе с отсчётом.
var _core_cat_hatched: bool = false
## Сигнал уже уходил на орбиту (ADR-005 § 6.4, #174): игрок остался на планете.
## Пишется в сохранение и в глобальный пакет. Повторный запуск ядра возможен.
var signal_sent: bool = false
## Сколько раз сигнал удержан до конца: послать его можно сколько угодно раз.
var signal_sends: int = 0
## Кто из жителей уже порадовался сигналу (Village.AFTER_SIGNAL): бит — номер жителя. По разу за
## игру: летит с героями, как сам сигнал (Voyage). Считает хост.
var signal_told: int = 0
## Кто на сигнал уже отзывался: биты 0–6 — места круга, за ними — котёнок, запевший сам (RollCall.SANG).
## Отзовётся кто-то новый — карточка зовёт к ядру (RollCall.call_card). Летит с героями, как signal_told; по
## сети каждый считает у себя, а вошедшему число приносит снимок мира.
var signal_heard: int = 0
## Сколько цветков света раскрылось в этом мире (LightBud): самый первый растёт быстрее.
var light_blooms: int = 0
## Счёт цветков свой у каждого края, а голос рощи один на весь путь.
var star_song: StarEchoSong = StarEchoSong.new()
var star_echo: StarEcho = null
## Метка базы (ADR-006 § 4, #315). Одна на мир. Пока не переносили — капсула.
## base_mark_set отличает «ещё у капсулы» от «игрок выбрал клетку»: старый файл
## поля не пишет, и метка снова рождается у капсулы, а не в (0, 0).
var base_mark: Vector2i = Vector2i(-1, -1)
var base_mark_set: bool = false
## Перенос посреди налёта: точка волны не двигается, метка встанет после волны.
var base_mark_pending: Vector2i = Vector2i(-1, -1)
## Якорь текущей волны. Налёта ещё нет (C2): поле ждёт Threat, волна его не трогает.
var base_mark_wave: Vector2i = Vector2i(-1, -1)
## Налёт идёт. Ставит будущий цикл налётов; пока его нет — только сценарий.
var raid_active: bool = false
## Фаза налёта: 0 нет, 1 предупреждение, 2 идёт, 3 итог.
var raid_phase: int = 0
## Номер налёта за забег. Первый проверяет один вход, второй ищет другой.
var raid_number: int = 0
## Клетка цели (устройство или внешний участок). (-1, -1) — цели нет.
var raid_target: Vector2i = Vector2i(-1, -1)
## id награды этого налёта. 0 — ещё не выдана. Один раз на id, переживает сейв.
var raid_reward_id: int = 0
## Секунды до контакта (предупреждение) или до конца попытки (налёт).
var raid_remain: float = 0.0
## Вход, который уже проверял прошлый налёт. (-1, -1) — ещё не проверяли.
var raid_checked: Vector2i = Vector2i(-1, -1)
## Что сломал налёт: "" / "section" / "device". Клиент рисует итог.
var raid_damage: String = ""
## Цепочка новичка (C3, #317). Защёлка только растёт: откат шага запрещён.
## 0 ничего, 1 каркас, 2 дверь, 3 грядка, 4 белый луч, 5 волокно, 6 сундук, 7 комната.
var guide_latch: int = 0
## «?» включает пошаговую помощь по мастерской. По умолчанию HUD ведёт к перелёту.
var help_hidden: bool = true
## Помощь спрятала на время запись прогона (PlaytestLog, --playtest), а не игрок: в сохранении она включена.
var help_borrowed: bool = false
## Итог налёта, который HUD снял, пока фаза была 3. Threat строку стирает сам.
var raid_note: String = ""
## Волокно уже было в этом забеге. Грядка может исчезнуть — шаг не откатывается.
var guide_fiber: bool = false
## Белый луч уже доходил до грядки. Погашенный луч шаг не откатывает.
var guide_lit: bool = false
## Край прошлого кадра: сценарий ставит raid_active через set, без сигнала.
var _raid_was: bool = false


func _tick_objective(delta: float) -> void:
	_objective_t -= delta
	if _objective_t <= 0.0:
		_objective_t = OBJECTIVE_CHECK_INTERVAL
		update_objective()
	if relay_active:
		_tick_relay(delta * relay_speed)


## Пересчитать этап цели сейчас (обычно — сам раз в 0.25 с; публичная — для тестов).
func update_objective() -> void:
	if not Net.is_authority():   # СЕТЬ (ADR-002): этап цели приходит от хоста
		return
	if in_mission():             # КАМПАНИЯ: цель — задачи главы, этапы релея молчат
		return
	if creative:                 # МАСТЕРСКАЯ: целей нет — «Цель 2/6: накопай руды» тут не говорят
		return
	# Меню и смена сцены: героя ещё нет — цель свободной игры не объявляем. Иначе кадр между
	# меню и главой успевал написать «Цель 1/6: прочитай терминал» поверх карточки главы.
	if player == null or not is_instance_valid(player):
		return
	var target: int = objective_target()
	if target > objective_stage:
		_enter_stage(target)


func first_flight() -> bool:
	return in_mission() and mission.has_method("open_station")


func rivalry_available() -> bool:
	return rivalry_pilot and not Net.is_online() and not creative and not in_mission() and not on_paper


func rivalry_active() -> bool:
	return rivalry_enabled and rivalry_available()


func rivalry_tracks(owner: int) -> bool:
	return owner >= 0 and rivalry.day == day_number and rivalry_active() \
			and is_instance_valid(local_player) and owner == WormPets.uid_of(local_player)


## Согласие относится только к ярмарке, не к хозяйству или доступу других котиков.
func set_rivalry_enabled(enabled: bool) -> bool:
	if not rivalry_available() or enabled == rivalry_enabled:
		return false
	rivalry_enabled = enabled
	rivalry.stop_measurement()
	return true


func set_rivalry_practice_enabled(enabled: bool) -> bool:
	if not rivalry_active() or enabled == rivalry.practice.enabled:
		return false
	rivalry.set_practice_enabled(enabled)
	return true


## Проба у Пушка независима от рейтинга и не подменяет его первое задание.
func yard_truce_available() -> bool:
	return rivalry_available() and neighbour_state == YardNeighbour.St.DONE \
			and is_instance_valid(World.yard_neighbour) and World.yard_stands()


func yard_truce_near() -> bool:
	return yard_truce_available() and is_instance_valid(local_player) and not local_player.dead \
			and local_player.global_position.distance_to(World.yard_neighbour.global_position) <= YardNeighbour.NOTICE


func set_yard_truce_enabled(enabled: bool) -> bool:
	if not yard_truce_available() or enabled == yard_truce.enrolled:
		return false
	yard_truce.enrolled = enabled
	return true


## Действия только намеренным тапом в журнале рядом с Пушком, не через добычу или сетевой пакет.
func yard_truce_action(action: String) -> bool:
	if not yard_truce_near():
		return false
	match action:
		"flip":
			if not yard_truce.prank():
				return false
			if yard_truce.reserved:
				World.yard_neighbour.say(Tr.word("Эй, это же моя вывеска! Яблоко отложил, но новых сделок пока не будет."))
			else:
				World.yard_neighbour.say(Tr.word("Эй, это же моя вывеска! Пока не меняемся."))
			return true
		"settle":
			if not yard_truce.settle(local_player.inv):
				return false
			World.yard_neighbour.say(Tr.word("Мир! Больше не сержусь."))
			return true
		"reserve":
			return yard_truce.reserve()
		"cancel_trade":
			return yard_truce.cancel_reservation()
		"trade":
			return yard_truce.trade(local_player.inv)
	return false


## Этап, до которого игрок дошёл. Раньше ядро — этапы 1–3 (горелка, добыть, ночь).
func objective_target() -> int:
	if relay_active or state == State.WON:
		return OBJECTIVE_STAGES
	if not free_powered():
		return 1
	if not free_mined():
		return 2
	if not free_night_done():
		return 3
	if (core_arcs & arc_need()) != arc_need():
		return 4
	return 5


## Этап 1: горелка стоит, или терминал уже прочитан (чертёж или задание).
## Терминал остаётся достаточным — старые сейвы и сценарии без горелки.
## Чертежи стартового набора (коллектор, грядка) этап не закрывают: их нет
## в терминале, и новичок ещё не ставил горелку.
func free_powered() -> bool:
	return tasks_done > 0 or _terminal_blueprint() or _free_burner_placed()


## Чертёж с терминала, не из стартового набора. Пустой список — тоже нет.
func _terminal_blueprint() -> bool:
	for name in blueprints:
		if name != "COLLECTOR" and name != "SPORE_BED":
			return true
	return false


## Живая горелка где угодно на карте. Радиуса нет: поставленная в стороне тоже закрывает этап.
func _free_burner_placed() -> bool:
	for m in World.machines.values():
		if m != null and is_instance_valid(m) and String(m.kind) == "Burner":
			return true
	return false


## Добыть: руда руками, не глина поверхности и не белый свет коллектора.
func free_mined() -> bool:
	return stats_ore >= Balance.FREE_ORE_NEED


## Пережить ночь: хотя бы один рассвет после ночи.
func free_night_done() -> bool:
	return nights_survived >= Balance.FREE_NIGHTS_NEED


## Этапы 1–3 сданы. Карточка по ним ведёт новичка. Запуск ядра они больше не держат
## (ADR-006 § 2, #315): поставленного ядра и шести дуг достаточно.
func free_ready() -> bool:
	return free_powered() and free_mined() and free_night_done()


# ------------------------------------------------- СЛЕДУЮЩАЯ ПОСТРОЙКА (ADR-005 § 13)
## Карточка «Сейчас» в свободной игре называет не только цель этапа, но и следующую
## постройку — та же цепочка, что в главах: «накопал → сделал → поставил → увидел луч».
## Этап 1 «Поставь горелку» ведёт строка обучения под карточкой; перед ночью — горелка
## с углём, на этапе дуг — ядро и луч каждого цвета по порядку.
## Решение — чистые функции (*_step_for), их сценарий hud_tracker проверяет без мира;
## free_build_step() читает состояние забега.

## Горелка — рецепт DB: 4 камня и 2 глины.
const BURNER_STONE: int = 4
const BURNER_CLAY: int = 2
## Порядок дуг для ребёнка (биты CORE_ARC_COLOR): сначала чистые топлива у поверхности
## (уголь, медь), потом первая смесь, потом глубокий кристалл и смеси с ним.
const ARC_ORDER: Array[int] = [0, 1, 3, 2, 4, 5]
## Шаги карточки — ключи: переводит HUD._set_card (ADR-013).
# i18n: таблица
const ARC_MIX_TEXT: Dictionary = {
	3: "Смешай красный и зелёный",
	4: "Смешай зелёный и синий",
	5: "Смешай красный и синий",
}


## Шаг к первой горящей горелке. lit — горелка уже горит; placed — стоит хоть одна;
## burners — горелок в рюкзаке. {} — шаг не нужен. {text, have, need, icon}.
static func burner_step_for(lit: bool, placed: bool, burners: int, stone: int, clay: int) -> Dictionary:
	if lit:
		return {}
	if placed:
		return {"text": "Положи уголь в горелку", "have": 0, "need": 1, "icon": IDs.I.COAL}   # i18n: таблица
	if burners > 0:
		return {"text": "Поставь горелку у базы", "have": 0, "need": 1, "icon": IDs.I.BURNER}   # i18n: таблица
	if stone >= BURNER_STONE and clay >= BURNER_CLAY:
		return {"text": "Сделай горелку", "have": 0, "need": 1, "icon": IDs.I.BURNER}   # i18n: таблица
	if stone < BURNER_STONE:
		return {"text": "Накопай 4 камня", "have": stone, "need": BURNER_STONE, "icon": IDs.I.STONE}   # i18n: таблица
	return {"text": "Накопай 2 глины", "have": clay, "need": BURNER_CLAY, "icon": IDs.I.CLAY}   # i18n: таблица


## Следующая дуга по ARC_ORDER. lit / need — маски дуг; mixer_bp — чертёж смесителя;
## mixers — смесителей в рюкзаке и в мире; fuel — маска цветов, что уже горят в горелках
## (Beams.R/G/B); copper, crystal — руды в рюкзаке. {} — все дуги горят. {text, icon}.
static func arc_step_for(lit: int, need: int, mixer_bp: bool, mixers: int, fuel: int,
		copper: int, crystal: int) -> Dictionary:
	for i in ARC_ORDER:
		if (need & (1 << i)) == 0 or (lit & (1 << i)) != 0:
			continue
		match i:
			0:
				return {"text": "Направь красный луч в ядро", "icon": IDs.I.COAL}   # i18n: таблица
			1:
				if copper <= 0 and (fuel & Beams.G) == 0:
					return {"text": "Накопай медную руду", "icon": IDs.I.COPPER_ORE}   # i18n: таблица
				return {"text": "Направь зелёный луч в ядро", "icon": IDs.I.COPPER_ORE}   # i18n: таблица
			2:
				if crystal <= 0 and (fuel & Beams.B) == 0:
					return {"text": "Накопай кристалл в глубине", "icon": IDs.I.CRYSTAL}   # i18n: таблица
				return {"text": "Направь синий луч в ядро", "icon": IDs.I.CRYSTAL}   # i18n: таблица
			_:
				if not mixer_bp:
					return {"text": "Найди чертёж смесителя", "icon": IDs.I.MIXER}   # i18n: таблица
				if mixers <= 0:
					return {"text": "Сделай смеситель", "icon": IDs.I.MIXER}   # i18n: таблица
				return {"text": String(ARC_MIX_TEXT[i]), "icon": IDs.I.MIXER}
	return {}


## Следующая постройка свободной игры для карточки: {text, have, need, icon, at} или {} —
## тогда карточка показывает цель этапа как есть. Перед ночью (этап 3 или сумерки на
## этапе 2) — горелка с углём; на этапе дуг — ядро и следующая дуга.
func free_build_step() -> Dictionary:
	if in_mission() or player == null or not is_instance_valid(player):
		return {}
	var st: int = clampi(objective_stage, 1, OBJECTIVE_STAGES)
	var inv = player.inv
	if st == 3 or (st == 2 and (is_dusk() or is_night())):
		var lit: bool = false
		var placed = null
		for c in World.machines:
			var m = World.machines[c]
			if not is_instance_valid(m) or String(m.kind) != "Burner":
				continue
			if bool(m.call("burning")):
				lit = true
				break
			placed = m
		var d: Dictionary = burner_step_for(lit, placed != null, inv.count_of(IDs.I.BURNER),
				inv.count_of(IDs.I.STONE), inv.count_of(IDs.I.CLAY))
		if not d.is_empty():
			d["at"] = (placed as Node2D).global_position if placed != null and d["icon"] == IDs.I.COAL \
					else (World.cell_to_world(base_mark_cell()) if d["icon"] == IDs.I.BURNER else Vector2.INF)
			return d
	if st != 4:
		return {}
	if not core_placed():
		if inv.count_of(IDs.I.RAINBOW_CORE) > 0:
			# i18n: таблица
			return {"text": "Поставь Радужное ядро", "have": 0, "need": 1, "icon": IDs.I.RAINBOW_CORE,
					"at": Vector2.INF}
		var chest_at: Vector2 = World.cell_to_world(World.camp_chest_cell) if World.camp_chest_cell.x >= 0 \
				else Vector2.INF
		# i18n: таблица
		return {"text": "Возьми ядро из сундука", "have": 0, "need": 1, "icon": IDs.I.RAINBOW_CORE,
				"at": chest_at}
	var fuel: int = 0
	var mixers: int = inv.count_of(IDs.I.MIXER)
	for c in World.machines:
		var m = World.machines[c]
		if not is_instance_valid(m):
			continue
		if String(m.kind) == "Burner" and bool(m.call("burning")):
			fuel |= int(m.get("color"))
		elif String(m.kind) == "Mixer":
			mixers += 1
	var a: Dictionary = arc_step_for(core_arcs, arc_need(), has_blueprint("MIXER"), mixers, fuel,
			inv.count_of(IDs.I.COPPER_ORE), inv.count_of(IDs.I.CRYSTAL))
	if a.is_empty():
		return {}
	a["have"] = core_arc_count()
	a["need"] = arc_need_count()
	a["at"] = World.cell_to_world(core_cell)
	return a


## Стоит ли хоть одно ядро (активная клетка жива).
func core_placed() -> bool:
	var core = World.machines.get(core_cell)
	return core_cell.x >= 0 and core != null and String(core.kind) == "RainbowCore"


## Сколько нужных дуг уже горит. Свободная игра не считает белый.
func core_arc_count() -> int:
	var n: int = 0
	var bits: int = core_arcs & arc_need()
	while bits != 0:
		n += bits & 1
		bits >>= 1
	return n


## Имя цвета дуги (маска Beams) или «?» у чужого бита.
func core_color_name(color: int) -> String:
	if color > 0 and color < Beams.NAME.size():
		return Beams.NAME[color]
	return "?"


## Имена цветов, которых ещё нет. В свободной игре белый в перечень не входит.
func core_missing_names() -> Array:
	var out: Array = []
	var need: int = arc_need()
	for i in CORE_ARC_COLOR.size():
		if (need & (1 << i)) == 0:
			continue
		if (core_arcs & (1 << i)) == 0:
			out.append(core_color_name(CORE_ARC_COLOR[i]))
	return out


## Маска дуг до запуска. Глава ждёт семь, свободная игра — шесть.
func arc_need() -> int:
	return CORE_ARCS_FULL if in_mission() and not first_flight() else CORE_ARCS_FREE


# ------------------------------------------------- КАК ЗАЖЕЧЬ ДУГУ (плейтест, декабрь 2026)
## Ядро называло только цвета, которых не хватает («Не хватает дуг: Красный, Зелёный…»), а
## плашка у него — «Мало дуг». Откуда берётся цвет, игра не говорила: «долго не мог понять,
## как включить ядро на полную, как с цветами поступить». Теперь у ядра названа следующая
## дуга и то, как её зажечь: на плашке — коротко, по E — целой фразой.

## Имя дуги по её биту (CORE_ARC_COLOR): «Зелёная дуга».
const ARC_TITLE: Array[String] = ["Красная", "Зелёная", "Синяя", "Жёлтая", "Голубая", "Пурпурная", "Белая"]   # i18n: таблица
## «Зажги … дугу» — карточка заправки котолёта (Voyage.card).
# i18n: таблица — переводит карточка котолёта
const ARC_TITLE_ACC: Array[String] = ["красную", "зелёную", "синюю", "жёлтую", "голубую", "пурпурную", "белую"]
## Как зажечь дугу — коротко, для плашки над хотбаром (вместе с «· [X] — забрать» влезает).
# i18n: таблица
const ARC_HOW_SHORT: Array[String] = ["луч горелки с углём", "луч горелки с медной рудой",
		"луч горелки с кристаллом", "смешай красный и зелёный", "смешай зелёный и синий",
		"смешай красный и синий", "белый луч коллектора"]
## То же целой фразой — её говорит E у ядра.
# i18n: таблица — переводит получатель (core_arc_help, Tr.word)
const ARC_HOW: Array[String] = [
	"поставь рядом горелку, загрузи уголь и направь луч в ядро",
	"загрузи в горелку медную руду и направь луч в ядро",
	"загрузи в горелку кристалл и направь луч в ядро. Кристаллы копают в глубине",
	"посвети в ядро двумя горелками сразу: с углём и с медной рудой",
	"посвети в ядро двумя горелками сразу: с медной рудой и с кристаллом",
	"посвети в ядро двумя горелками сразу: с углём и с кристаллом",
	"направь в ядро белый луч коллектора",
]


## Бит следующей дуги по ARC_ORDER (белая — последней); −1 — все нужные уже горят.
func core_next_arc() -> int:
	var need: int = arc_need()
	var order: Array = []
	order.append_array(ARC_ORDER)
	order.append(6)
	for i in order:
		if (need & (1 << i)) != 0 and (core_arcs & (1 << i)) == 0:
			return i
	return -1


## Плашка у ядра: «Зелёная дуга: луч горелки с медной рудой» ("" — все дуги горят). На языке
## игрока: слова « дуга: » плашка ищет и в переводе (HUD.CORE_ARC_MARK).
func core_arc_hint() -> String:
	var i: int = core_next_arc()
	if i < 0:
		return ""
	return Tr.f("{arc} дуга: {how}", {"arc": Tr.s(ARC_TITLE[i]), "how": Tr.s(ARC_HOW_SHORT[i])})


## Слово по E у ядра: сколько дуг горит, какая следующая и как её зажечь ("" — все горят).
func core_arc_help() -> String:
	var i: int = core_next_arc()
	if i < 0:
		return ""
	# Строку слышит и герой клиента (Player._notify): шаблон и слова переводит он сам (Tr.pack).
	var tail: String = ""
	if core_arc_count() == 0:
		tail = Tr.word(" Зажжённая дуга не гаснет.")
	# TRANSLATORS: сколько дуг горит, какая следующая (со строчной) и как её зажечь; в конце — совет с пробелом или пусто
	return Tr.pack("Дуг %d из %d. Дальше %s: %s.%s", [core_arc_count(), arc_need_count(),
			Tr.word(ARC_TITLE[i], true), Tr.word(ARC_HOW[i]), tail])


## Сколько дуг нужно зажечь: 7 в главе, 6 в свободной игре.
func arc_need_count() -> int:
	return 7 if arc_need() == CORE_ARCS_FULL else 6


## Картинка этапа для карточки «Сейчас». В главе картинку даёт цель главы.
func objective_icon() -> int:
	if in_mission():
		return -1
	match clampi(objective_stage, 1, OBJECTIVE_STAGES):
		1:
			return IDs.I.BURNER
		2:
			return IDs.I.COAL
		3:
			return IDs.I.LAMP
		_:
			return IDs.I.RAINBOW_CORE


## Куда вести маркер карточки. Горелка — к сундуку лагеря (уголь там),
## добыча — к устью ствола, ночь — к лагерю, дуги и запуск — к ядру.
## Нет точки — Vector2.INF. В главе точку даёт цель.
func objective_at() -> Vector2:
	if in_mission():
		return Vector2.INF
	var st: int = clampi(objective_stage, 1, OBJECTIVE_STAGES)
	if st == 1:
		if World.camp_chest_cell.x >= 0:
			return World.cell_to_world(World.camp_chest_cell)
		return World.cell_to_world(World.beacon_cell)
	if st == 2:
		return World.cell_to_world(_shaft_mouth())
	if st <= 3:
		if World.camp_chest_cell.x >= 0:
			return World.cell_to_world(World.camp_chest_cell)
		return World.cell_to_world(World.beacon_cell)
	if core_placed():
		return World.cell_to_world(core_cell)
	if World.camp_chest_cell.x >= 0:
		return World.cell_to_world(World.camp_chest_cell)
	return Vector2.INF


## Устье ствола свободной игры: три клетки левее лагеря, как в кампании.
func _shaft_mouth() -> Vector2i:
	var bx: int = World.beacon_cell.x
	var by: int = World.beacon_cell.y
	return Vector2i(clampi(bx - 18, 2, World.W - 3), by)


## Строка этапа для HUD/инвентаря: «ЦЕЛЬ 2/3: СОБРАТЬ РЕЛЕЙ», на удержании — с отсчётом.
func objective_text() -> String:
	var s: int = clampi(objective_stage, 1, OBJECTIVE_STAGES)
	var head: String = Tr.s("ЦЕЛЬ %d/%d: %s") % [s, OBJECTIVE_STAGES, Tr.s(OBJECTIVE_TITLES[s])]
	if relay_active:
		head += Tr.s(" — %d с") % ceili(relay_timer)
	return head


## Котолёт ведёт карточку «Сейчас» с первой минуты, ещё до доски склада (Voyage.card(always)).
## Так везде, кроме старого мира без стартовых чертежей с начатым проектом сигнала: там, пока
## сигнал не ушёл, котолёт ведёт только с построенным складом.
func voyage_card_always() -> bool:
	return signal_sent or objective_stage <= 1 or has_blueprint("SPORE_BED")


## Ведёт ли игрока линия сигнала: карточка «Сейчас» показывает этап «N/6», а не шаг котолёта.
## Одно правило на карточку (HUD._compute_tracker) и на строки ленты (_enter_stage): сигнал
## ведёт, пока идёт удержание, в старом мире с начатым проектом и там, где котолёту некуда
## лететь — все края облетели, склада нет.
func signal_leads() -> bool:
	if relay_active or voyage == null:
		return true
	return voyage.card(voyage_card_always()).is_empty()


func _enter_stage(s: int) -> void:
	set_objective_stage(s)
	# «Цель N/6» — голос линии сигнала. Пока карточку ведёт котолёт, лента о ней молчит: иначе
	# целей две сразу — «Собери брёвна для склада» на карточке и «Цель 2/6: накопай руды» в
	# ленте (#781). Этап растёт как раньше: карточка вернётся к сигналу, когда котолёту станет
	# некуда лететь. Запущенное ядро (этап 6) говорит всегда — удержание начал сам игрок.
	if not signal_leads():
		return
	var bp: Vector2 = _core_pos()
	match s:
		2:
			notify(Tr.pack("Цель 2/6: накопай %d руды. Камень и глина не считаются.", [Balance.FREE_ORE_NEED]),
					Color(0.95, 0.85, 0.45))
		3:
			notify("Цель 3/6: переживи ночь. Дождись рассвета.", Color(0.7, 0.75, 1.0))
		4:
			notify("Цель 4/6: зажги шесть дуг. Белый луч не считается.", RELAY_COLOR)
			UI.flash_ring(bp, RELAY_COLOR)
		5:
			notify("Шесть дуг горят. Цель 5/6: удерживай E у ядра 3 с.", RELAY_COLOR)
			UI.flash_ring(bp, RELAY_COLOR)
			Sfx.play("power", -8.0)
		6:
			notify(Tr.pack("Цель 6/6: удержать сигнал %d с. Тени идут — держись у ядра!", [int(RELAY_TIME)]), RELAY_COLOR)
			UI.flash_ring(bp, RELAY_COLOR)



## Удержание дошло до нуля. Свободная игра пишет успех и не встаёт: часы и ввод
## продолжаются, второй сигнал можно довести. Глава по-прежнему заканчивается
## экраном — финал кампании не трогаем. Хардкор сигнал не кончает: одна жизнь — про смерть.
func _signal_finish() -> void:
	relay_timer = 0.0
	relay_active = false
	signal_sends += 1
	Chronicle.note("signal", "", "", signal_sends)
	var again: bool = signal_sent
	signal_sent = true
	if again:
		NetCoop.team_notify("ЕЩЁ ОДИН СИГНАЛ. Он снова ушёл к звёздам.", Color(0.4, 1.0, 0.7))
	else:
		NetCoop.team_notify("СИГНАЛ УШЁЛ. База остаётся.", Color(0.4, 1.0, 0.7))
	for h in players if not players.is_empty() else [local_player]:
		if is_instance_valid(h):
			h.reactions.cheer()
	_publish_signal()
	if in_mission():
		set_state(State.WON)
	RollCall.begin()   # на сигнал отвечают те, чьи письма сложены (глава 4 истории)


## Счётчик и метка едут в GLOBAL сразу, не на следующем такте и не молча.
func _publish_signal() -> void:
	if not Net.is_authority() or net_world == null:
		return
	if net_world.has_method("publish_global"):
		net_world.publish_global()


## Клетка метки. Сундук снесён или метку ещё не ставили — капсула.
func base_mark_cell() -> Vector2i:
	if base_mark_set and _mark_target_alive(base_mark):
		return base_mark
	return World.beacon_cell


## Точка волны. Посреди налёта — клетка, которая была до переноса. Иначе — текущая метка.
## Край ловим и здесь: сценарий гасит и снова включает налёт в одном кадре,
## а _process этот переход не увидит.
func base_mark_anchor() -> Vector2i:
	_poll_raid()
	if raid_active and base_mark_wave.x >= 0:
		return base_mark_wave
	return base_mark_cell()


## Перенос на свой сундук. Хост (и одиночная) решает сам. Чужой uid и капсульный
## сундук лагеря не принимаются. Посреди налёта клетка волны не двигается.
func base_mark_move(cell: Vector2i, hero = null) -> bool:
	if not Net.is_authority():
		return false
	if not _own_chest(cell, hero):
		return false
	# Край налёта ловим здесь же: _poll_raid иначе увидит его только в следующем кадре,
	# и перенос в том же кадре, что включение, сдвинет якорь текущей волны.
	_poll_raid()
	if not raid_active:
		base_mark_wave = cell
	base_mark = cell
	base_mark_set = true
	base_mark_pending = Vector2i(-1, -1)
	_publish_signal()
	return true


func _mark_target_alive(cell: Vector2i) -> bool:
	if cell.x < 0:
		return false
	var m = World.machines.get(cell)
	return m != null and is_instance_valid(m) and not m.is_queued_for_deletion() and m is Chest


## Свой сундук: Chest, не капсульный сундук лагеря. owner_uid < 0 — ещё ничей,
## свой для просящего. Чужой uid (сценарий ставит 7) отказывает. Одиночный герой — uid 0.
## Сундук соседа по миру (Chest.neighbour) — не свой никому: тени его не ломают, и с меткой
## на нём налёт бил бы в пустоту.
func _own_chest(cell: Vector2i, hero) -> bool:
	if not _mark_target_alive(cell):
		return false
	if cell == World.camp_chest_cell:
		return false
	var box = World.machines.get(cell)
	if (box as Chest).neighbour() != null:
		return false
	var uid: int = 0
	if hero != null and hero.get("net_uid") != null:
		uid = int(hero.net_uid)
	var owner: int = int(box.owner_uid)
	if owner < 0:
		return true
	return owner == uid


## Край налёта. Сценарий и будущий налёт ставят raid_active напрямую, крючка нет:
## замечаем переход сами. Волна замирает на клетке, которая была до налёта.
func _poll_raid() -> void:
	if raid_active == _raid_was:
		return
	if raid_active and not _raid_was:
		base_mark_wave = base_mark if base_mark_set else World.beacon_cell
	elif _raid_was and not raid_active:
		base_mark_wave = base_mark if base_mark_set else Vector2i(-1, -1)
	_raid_was = raid_active


func _tick_relay(dt: float) -> void:
	_hatch_cat_if_night()
	if not _relay_hold_ok():   # СЕТЬ (ADR-002 § 4.7): у ядра никого — отсчёт стоит
		return
	var before: float = relay_timer
	relay_timer -= dt
	for r in RELAY_REMINDERS:
		if before > float(r) and relay_timer <= float(r) and relay_timer > 0.0:
			NetCoop.team_notify(Tr.pack("Сигнал: осталось %d с.", [int(r)]), Color(0.6, 0.95, 1.0))
	if relay_timer <= 0.0:
		_signal_finish()


# ------------------------------------------------- РАДУЖНЫЙ КОТ (#176)
## Выходит из клетки активного ядра (core_cell). Ночь удержания зовёт
## RainbowCore.cat_hatch(); после сигнала — каждую ночь, если заряд полон.

## Мировая точка ядра. Ядра нет — капсула лагеря.
func cat_home() -> Vector2:
	var c: Vector2i = core_cell if core_cell.x >= 0 else World.beacon_cell
	return World.cell_to_world(c)


## Крючок выхода. Ядро зовёт его из cat_hatch(); тесты могут звать сами.
## Без типа RainbowCat: class_name в автозагрузке замыкает загрузку машин.
func cat_hatch_at(at: Vector2 = Vector2.INF):
	if not Net.is_authority():
		return null
	if cat_state != CatState.IN_CORE or cat_charge < Balance.CAT_RECHARGE:
		return null
	var script: GDScript = load("res://scripts/entities/rainbow_cat.gd")
	if script.live != null and is_instance_valid(script.live):
		return null
	var pos: Vector2 = at if at != Vector2.INF else cat_home()
	var cat = script.create(pos)
	World.add_world_node(cat)
	cat.global_position = pos
	cat_state = CatState.OUT
	NetCoop.team_notify("Радужный кот вышел из ядра.", Color(0.85, 0.7, 1.0))
	return cat


## Кот сел в ядро: заряд с нуля, пока в клетку не попадёт луч.
func cat_returned() -> void:
	if not Net.is_authority():
		return
	cat_state = CatState.RECHARGE
	cat_charge = 0.0
	NetCoop.team_notify(Tr.pack("Кот в ядре. Ему нужен луч — %d с.", [int(Balance.CAT_RECHARGE)]), Color(0.7, 0.85, 1.0))


## Маска луча, упёршегося в ядро. В клетке приёмника color_at пуст: луч обрывается перед ней.
func _cat_beam_mask() -> int:
	var core = World.machines.get(core_cell) if core_cell.x >= 0 else null
	if core == null:
		return 0
	return int(core.get("_beam")) & 7


## Любой луч в клетку ядра кормит перезарядку. Дуги зажигает ядро само.
func _cat_drink(dt: float) -> void:
	cat_beam(_cat_beam_mask(), dt)


## Любой луч в клетку ядра кормит перезарядку.
func cat_beam(mask: int, dt: float) -> void:
	if not Net.is_authority() or cat_state != CatState.RECHARGE:
		return
	if (mask & 7) == 0 or dt <= 0.0:
		return
	cat_charge = minf(Balance.CAT_RECHARGE, cat_charge + dt)
	if cat_charge >= Balance.CAT_RECHARGE:
		cat_state = CatState.IN_CORE
		NetCoop.team_notify("Кот заряжен. Ждёт ночь.", Color(0.85, 0.7, 1.0))


func cat_charged() -> bool:
	return cat_state == CatState.IN_CORE and cat_charge >= Balance.CAT_RECHARGE


## Ночь после сигнала — каждую, если заряжен. Ночь удержания зовёт _tick_relay.
func _tick_cat(delta: float) -> void:
	if cat_state == CatState.OUT:
		return
	if cat_state == CatState.RECHARGE:
		_cat_drink(delta)
		return
	if cat_state != CatState.IN_CORE or not cat_charged():
		return
	if signal_sent and is_night() and not _cat_night:
		_cat_night = true
		cat_hatch_at()


# ------------------------------------------------------------ МУРГРАД (docs/cats.md)
## Задания жителей деревни: [[уровень, принесено], …] по Village.NPCS. Считает хост
## (одиночная — сама игра), клиенты получают Msg.VILLAGE при каждом изменении.
var village: Array = Village.fresh_state()


## Разговор героя p с жителем i (хост): принять принесённое, выдать награду.
## Возвращает реплику жителя — ключ или Tr.pack (её показывает облачко и уведомление тому, кто
## говорил; переводит тот, кто её прочтёт: Tr.shown).
## Строка героям, когда жители выполненным заданием «узнали» их (docs/workers.md § 8).
const STALL_OPENED: String = "Жители теперь знают тебя! В рюкзаке появился рецепт прилавка: поставь его у дома — и горожане придут за покупками."   # i18n: таблица — переводит сток tell


func village_talk(p, i: int) -> String:
	PlayDiary.act(p, "talk", i)   # дневник прогона (#1479): с кем говорил
	if i == Village.NEIGHBOUR:
		return neighbour_talk(p)
	if not Net.is_authority() or i < 0 or i >= village.size() or p == null:
		return ""
	var guess: String = knock.theory(p, i)   # кто стучит снизу — у каждого жителя своя версия, по разу
	if guess != "":
		return guess
	var cheer: String = _cheer_talk(p, i)   # сигнал ушёл — каждый радуется по-своему, по разу
	if cheer != "":
		return cheer
	if i == Village.STARGAZER:
		var lock_say: String = _lock_quest_talk(p)
		if lock_say != "":
			return lock_say
	if i == Village.GARDENER:
		var brew_say: String = _brew_talk(p)
		if brew_say != "":
			return brew_say
	var res: Dictionary = Village.talk(village, i, p.inv, signal_sent)
	var r: Array = res["reward"]
	if not r.is_empty():
		DailyTask.note("quest")   # задание дня «выполни задание жителя» (ADR-023, § 7)
		var left: int = p.inv.add(int(r[0]), int(r[1]))
		if left > 0:
			ItemEntity.drop(int(r[0]), left, p.global_position)
		# Подарок сверх награды (Village.gift): росток света от Мятки-садовницы.
		var gift: Array = res.get("gift", [])
		if not gift.is_empty():
			var spare: int = p.inv.add(int(gift[0]), int(gift[1]))
			if spare > 0:
				ItemEntity.drop(int(gift[0]), spare, p.global_position)
			var gift_say: String = Village.gift_line(int(gift[0]))
			if gift_say != "" and p.has_method("tell"):
				p.tell(gift_say, Color(0.75, 1.0, 0.7))
		# Своё задание края с садом (Village.garden_of): у дома жителя прорастают ростки — в
		# Грибном лесу садовница сажает споры, и у её дома растёт грибной сад (#1300).
		var garden: String = Village.garden_of(i, int(village[i][0]) - 1)
		if garden != "":
			plant_garden(i, garden)
		# Рыбки за задание: на каждом новом круге заданий жителя — больше.
		var lap: int = (int(village[i][0]) - 1) / maxi(1, (Village.npc(i)["quests"] as Array).size())
		var quest: String = "quest_%s_%d_%d_" % [fish_run, World.world_seed, i]
		var step: int = int(village[i][0])
		give_fish(p, FISH_QUEST + FISH_QUEST_LAP * lap, quest + str(WormPets.uid_of(p)), step, "quest")
		if p is Player:
			p.reactions.cheer()
		# Общая деревня: товарищ тоже получает долю, если участвовал в игре.
		for h in players:
			if h != p and is_instance_valid(h) and h.take_team_share():
				give_fish(h, FISH_QUEST_TEAM, quest + str(WormPets.uid_of(h)), step, "quest")
		# Первое выполненное задание в этом мире: горожане узнали героев — открылся рецепт
		# прилавка (DB, reveal "stall"). Деревня общая: говорим всем, кто в игре.
		var done_total: int = 0
		for e in village:
			done_total += int(e[0])
		if done_total == 1:
			for h in (players if not players.is_empty() else [local_player]):
				if h != null and is_instance_valid(h) and h.has_method("tell"):
					h.tell(STALL_OPENED, Color(0.75, 1.0, 0.7))
	if int(res["gave"]) > 0:
		if Net.is_host():
			Net.send(NetCodec.Msg.VILLAGE, var_to_bytes(village))
	return String(res["say"])


## Что житель i говорит о сигнале, который ушёл к звёздам, — ключ каталога, по разу за игру ("" —
## разговор идёт как обычно). Принесли, что он просил, — сначала задание. У жителя своего мира
## сервера слова только его.
func _cheer_talk(p, i: int) -> String:
	if not signal_sent or i >= Village.AFTER_SIGNAL.size() or (signal_told & (1 << i)) != 0 \
			or Village.overrides.has(i) or Village.brings(village, i, p.inv):
		return ""
	signal_told |= 1 << i
	return Village.AFTER_SIGNAL[i]


## Пушок-сосед (ADR-012, этап Д3б, YardNeighbour): первое задание в мире — одно на всех.
## YardNeighbour.St: ещё не знакомы, попросил яблочко, угостили. Считает хост; клиенту — в пакете
## GLOBAL. Подсказки после задания идут по кругу — счёт свой у хоста, в файл не пишется.
var neighbour_state: int = 0
var _neighbour_tip: int = 0
## «Кто стучит?» — пролог сквозной истории: вечерний стук, ответ, версии жителей, росток (Knock).
var knock: Knock = Knock.new()


## Разговор героя p с Пушком (хост): знакомство — «угости яблочком»; принёс — яблоко уходит,
## рыбки Balance.NEIGHBOUR_FISH и дорога в Мурград; дальше — подсказки занятий двора. Реплика —
## ключ или Tr.pack: переведёт тот, кто прочтёт.
func neighbour_talk(p) -> String:
	if not Net.is_authority() or p == null or not World.yard_stands():
		return ""
	match neighbour_state:
		YardNeighbour.St.ASLEEP:
			neighbour_state = YardNeighbour.St.ASKED
			return YardNeighbour.HELLO
		YardNeighbour.St.ASKED:
			if not p.inv.remove_id(IDs.I.APPLE, 1):
				return YardNeighbour.WAIT
			neighbour_state = YardNeighbour.St.DONE
			give_fish(p, Balance.NEIGHBOUR_FISH, "neighbour_" + fish_run, 1, "neighbour")
			return Tr.pack(YardNeighbour.THANKS, [YardNeighbour.way_pack()])
	var tips: Array = YardNeighbour.TIPS.duplicate()
	if is_instance_valid(star_echo) and star_echo.waits():
		tips.append(YardNeighbour.TIP_GLINT)
	var i: int = _neighbour_tip % (tips.size() + 1)
	_neighbour_tip += 1
	if i == tips.size():
		return Tr.pack(YardNeighbour.TIP_VILLAGE, [YardNeighbour.way_pack()])
	return String(tips[i])


## Котёл и секретный рецепт мира (ADR-029): что этот мир уже знает. BREW_KNOWN — рецепт
## края найден: котлы показывают его всем, кто подошёл. BREW_HINT — садовница назвала первый
## дар рецепта. Считает хост; клиентам оба бита идут в хвосте состояния котла.
var brew_state: int = 0
const BREW_KNOWN: int = 1
const BREW_HINT: int = 2
## Что садовница говорит про зелье: называет первый дар рецепта этого края.
const BREW_HINT_SAY: String = "Мяу! Варишь зелье? Один дар рецепта нашего края я знаю точно: %s. Остальные подскажет сам котёл: считай искорки над ним!"   # i18n: таблица
## То же, когда в мире есть старая книжка с рецептом (этап К4, Cauldron.book_house): садовница
## говорит, у кого она на полке, — книжка называет второй дар.
const BREW_HINT_BOOK: String = "Мяу! Варишь зелье? Один дар рецепта нашего края я знаю точно: {gift}. Второй записан в старой книжке — она на полке в доме, где живёт {who}. Третий подскажет котёл: считай искорки над ним!"   # i18n: таблица


## Реплика садовницы про зелье или "" — обычный разговор. Подсказывает один раз: когда котёл
## уже побывал в лапах героя, рецепт края ещё не найден и сдать ей сейчас нечего. Дальше
## подсказку помнит любой котёл (Cauldron.status_line).
func _brew_talk(p) -> String:
	if (brew_state & (BREW_KNOWN | BREW_HINT)) != 0 or World.village_npcs.size() <= Village.GARDENER:
		return ""
	if p == null or p.get("inv") == null or not bool(p.inv.call("has_seen", IDs.I.CAULDRON)):
		return ""
	if Village.marker(village, Village.GARDENER, p.inv) == "?":
		return ""   # принёс задание — сначала его
	brew_state |= BREW_HINT
	return brew_hint_pack()


## Подсказка садовницы про первый дар рецепта края — Tr.pack: садовница говорит и с героем
## клиента, дар и хозяина книжки переведёт тот, кто прочтёт (ADR-013, Л3ж).
func brew_hint_pack() -> String:
	var gift: String = Cauldron.names_pack([Cauldron.world_recipe()[0]])
	if Cauldron.book_keeper_word() != "":
		return Tr.pack(BREW_HINT_BOOK, {"gift": gift, "who": Cauldron.book_keeper_word()})
	return Tr.pack(BREW_HINT_SAY, [gift])


## Задание Звездочёта (docs/logic.md, пакет 3): «собери кодовый замок для обсерватории».
## 0 — не давала, 1 — дала, 2 — замок принят. Даёт, когда герою открыты рецепты логики
## (в руках побывала горелка или зеркало) и сдать ему пока нечего. Замок проверяет
## CodeLock: дверь на луче у обсерватории держат хотя бы два рычага.
var lock_quest: int = 0
const LOCK_QUEST_FISH: int = 12
## Награда: мигалка и задержки — собрать мелодию, что играет сама; и чип «Нейрон» —
## перцептрон в одной клетке (рецепт нейрона открывается, когда чип побывал в руках).
const LOCK_QUEST_REWARD: Array = [[IDs.I.BLINKER, 1], [IDs.I.DELAY, 4], [IDs.I.NEURON, 1]]
# i18n: таблица — реплику переводит тот, кто её прочтёт (Tr.shown)
const LOCK_QUEST_OFFER: String = "Мур! По ночам к телескопу лезут тени. Собери у входа в обсерваторию кодовый замок: дверь на луче, которая открывается, только когда включены два рычага. Схема — в тетради схем (J → «Тетрадь схем»). Будет готово — открой дверь своим кодом и позови меня!"


## Реплика Звездочёта про замок или "" — обычный разговор (задание «принеси»).
func _lock_quest_talk(p) -> String:
	if lock_quest >= 2 or World.village_npcs.size() <= Village.STARGAZER:
		return ""
	var can_hand_in: bool = Village.marker(village, Village.STARGAZER, p.inv) == "?"
	if lock_quest == 0:
		var logic_open: bool = DB.recipe_unlocked(DB.find_recipe_for(IDs.I.LEVER), p)
		if not logic_open or can_hand_in:
			return ""
		lock_quest = 1
		# Реплика — ключ (как Village.talk — Tr.pack): переводит тот, кто её прочтёт.
		return LOCK_QUEST_OFFER
	var npc = World.village_npcs[Village.STARGAZER]
	if npc == null or not is_instance_valid(npc):
		return ""
	var res: Dictionary = CodeLock.check(World.world_to_cell(npc.home))
	if not bool(res["ok"]):
		if can_hand_in:
			return ""   # принёс задание «принеси» — сначала его
		return CodeLock.hint_key(String(res["why"]))
	lock_quest = 2
	for r in LOCK_QUEST_REWARD:
		var left: int = p.inv.add(int(r[0]), int(r[1]))
		if left > 0:
			ItemEntity.drop(int(r[0]), left, p.global_position)
	give_fish(p, LOCK_QUEST_FISH, "lock_" + fish_run, 1, "lock")
	return lock_done_pack(int(res["keys"]), int(res["traps"]))


## «Замок работает» — Tr.pack: Звездочёт говорит это и герою клиента, переведёт тот, кто прочтёт.
## keys — сколько рычагов держат дверь, traps — сколько ловушек для чужих.
static func lock_done_pack(keys: int, traps: int) -> String:
	var trap: String = Tr.word(" И ловушка для чужих — хитро!") if traps > 0 else ""
	# TRANSLATORS: %d — сколько рычагов держат дверь (два и больше), %s — «И ловушка…» с пробелом или пусто
	return Tr.pack("Замок работает: %d рычага держат дверь, без кода не войти!%s Держи мигалку и четыре задержки — собери мелодию, что играет сама (в тетради — «Мелодия»). А это чип «Нейрон»: перцептрон в одной клетке, он сам учится на примерах!",
			[keys, trap])


## Тетрадь этого мира (SchemeBook «Схемы этого мира»): схемы, которые котики
## отправили «В мир». Живут в сохранении мира и в снимке входа, по сети — Msg.SCHEMES
## (хост всем при изменении), клиент отправляет свою Msg.SCHEME_UP.
var world_schemes: Array = []


## Одному котику в тетради мира — не больше стольких схем: остальные двадцать мест — другим.
const WORLD_SCHEMES_EACH: int = 6


## Список из сохранения, снимка входа или от хоста. Слова в схемах — чужой текст: они
## проходят фильтр чата, а там, где своего текста нет (NetChat.free_text), заменяются
## словами тетради (SchemeBook.tame). Хост мог быть чужим или старым — клиент проверяет сам.
func set_world_schemes(v) -> void:
	var free: bool = NetChat.free_text()
	# Проверенную схему второй раз через фильтр не гоняем: хост шлёт тетрадь целиком при
	# каждой новой схеме, а фильтр на все двадцать четыре — это 0,17 с на кадр.
	var known: Array = world_schemes if free == _schemes_free else []
	_schemes_free = free
	world_schemes = []
	if v is Array:
		for s in v:
			var c: Dictionary = SchemeBook.clean(s)
			if not c.is_empty() and not known.has(c):
				c = SchemeBook.tame(c, free)
			if not c.is_empty() and world_schemes.size() < SchemeBook.WORLD_MAX:
				world_schemes.append(c)


## Со своим ли текстом проверены схемы world_schemes (NetChat.free_text на тот момент).
var _schemes_free: bool = true


## «В мир»: схема s от котика by — в тетрадь этого мира. Клиент — хосту.
func share_scheme(s: Dictionary, by: String) -> void:
	var c: Dictionary = SchemeBook.clean(s)
	if c.is_empty():
		return
	c["by"] = by.left(24)
	if not Net.is_authority():
		Net.send(NetCodec.Msg.SCHEME_UP, var_to_bytes(c))
		return
	add_world_scheme(c)


## Хост и одиночная: добавить схему мира (та же — по названию и автору — заменяется),
## старые сверх WORLD_MAX уходят; клиентам — весь список. Слова схемы — свой текст игрока:
## в тетрадь они ложатся после фильтра чата, а в игре без своего текста — словами тетради
## (SchemeBook.tame). У одного автора — не больше WORLD_SCHEMES_EACH схем: дальше уходит
## его же самая старая, чужих он не вытесняет.
func add_world_scheme(s: Dictionary) -> void:
	var c: Dictionary = SchemeBook.tame(s, NetChat.free_text())
	if c.is_empty():
		return
	var by: String = String(c["by"])
	# Название дала тетрадь по числу блоков («Схема на 7 блоков»): у двух разных схем одного
	# автора оно совпадает — вторая получает номер, а не затирает первую.
	if String(c["title"]).begins_with("Схема на "):   # i18n: нет — сверка с ключом названия схемы (SchemeBook пишет ключ)
		var base: String = String(c["title"])
		var n: int = 1
		var taken: bool = true
		while taken:
			taken = false
			for o in world_schemes:
				if String(o["title"]) == String(c["title"]) and String(o["by"]) == by and o["cells"] != c["cells"]:
					taken = true
					n += 1
					c["title"] = "%s %d" % [base, n]
					break
	var own: int = 0
	for i in range(world_schemes.size() - 1, -1, -1):
		var o: Dictionary = world_schemes[i]
		if String(o["by"]) != by:
			continue
		if String(o["title"]) == String(c["title"]):
			world_schemes.remove_at(i)
			continue
		own += 1
		if own >= WORLD_SCHEMES_EACH:
			world_schemes.remove_at(i)
	world_schemes.append(c)
	while world_schemes.size() > SchemeBook.WORLD_MAX:
		world_schemes.remove_at(0)
	if Net.is_host():
		Net.send(NetCodec.Msg.SCHEMES, var_to_bytes(world_schemes))


## Перфокарты этого мира (ClockworkCards «Карты этого мира»): карты заводного котика,
## которые игроки отправили «В мир». Живут в сохранении мира и в снимке входа, по сети —
## Msg.CARDS (хост всем при изменении), клиент отправляет свою Msg.CARD_UP. Карты хозяина
## мира (WorldPack.cards) сюда не входят: они из файла мира и у всех одни.
var world_cards: Array = []


func set_world_cards(v) -> void:
	world_cards = []
	if v is Array:
		for c in v:
			var card: Dictionary = ClockworkCards.clean(c)
			if not card.is_empty() and world_cards.size() < ClockworkCards.WORLD_MAX:
				# Название бывает только у карт из файла мира: свой текст игрока к другим не идёт.
				card["name"] = ""
				world_cards.append(card)


## «В мир»: карта от котика by — в карты этого мира. Клиент — хосту.
func share_card(card: Dictionary, by: String) -> void:
	var c: Dictionary = ClockworkCards.clean(card)
	if c.is_empty():
		return
	c["by"] = by.left(ClockworkCards.BY_MAX)
	c["name"] = ""
	if not Net.is_authority():
		Net.send(NetCodec.Msg.CARD_UP, var_to_bytes(c))
		return
	add_world_card(c)


## Хост и одиночная: добавить карту мира (та же лента — переезжает в конец), старые сверх
## ClockworkCards.WORLD_MAX уходят; клиентам — весь список.
func add_world_card(card: Dictionary) -> void:
	var c: Dictionary = ClockworkCards.clean(card)
	if c.is_empty():
		return
	c["name"] = ""
	ClockworkCards.put(world_cards, c, ClockworkCards.WORLD_MAX)
	if Net.is_host():
		Net.send(NetCodec.Msg.CARDS, var_to_bytes(world_cards))


## Один раз за забег свободной игры: куда идти к котикам.
var _village_hinted: bool = false


func _tick_village_hint() -> void:
	_tick_village_warmth()
	# В мастерской никуда не зовут: игрок сам решает, что строить и куда идти. Новый край строится, пока
	# котолёт ещё в небе, — подсказка ждёт посадки, иначе её никто не прочтёт.
	if _village_hinted or creative or mission != null or scenario_mode or game_time < 12.0 \
			or (voyage != null and voyage.flight >= 0.0):
		return
	_village_hinted = true
	var p = local_player
	if World.village_cell.x < 0 or p == null or not is_instance_valid(p):
		return
	var text: String = village_hint_text(p.global_position)
	if text != "":
		notify(text, Color(1.0, 0.85, 0.7))


## Подсказка в начале мира: дорога к котикам. В первом чужом краю она ещё и отвечает, откуда тут снова
## Мурград и те же котики: прилетели следом (ADR-039, «Что спорит с историей»). Пусто — говорить не о чем.
func village_hint_text(from: Vector2) -> String:
	var way: String = _village_way(from)
	if World.village_cell.x < 0 or World.biome == Biomes.MEADOW or WorldPack.active() or voyage == null \
			or voyage.visited.size() != 2:
		return way
	if way == "":
		return "Мурград прилетел следом — вон его домики!"   # i18n: таблица — переводит notify
	# TRANSLATORS: первый полёт: вся деревня Мурград прилетела за котиком; %s — дорога к ней: «Котики Мурграда ждут тебя: иди …»
	return Tr.pack("Мурград прилетел следом! %s", [way])


## Куда идти к котикам (docs/hidden_village.md): не только направо или налево, но и
## вверх или вниз — спрятанный Мурград бывает на острове в небе и в пещере глубоко.
## Пусто — деревня рядом и на виду.
func _village_way(from: Vector2) -> String:
	if World.village_cell.x < 0:
		return ""
	var dx: float = World.cell_to_world(World.village_cell).x - from.x
	var side: String = Tr.word("направо →") if dx > 0.0 else Tr.word("← налево")
	match World.village_mode:
		World.V_SKY:
			if not World.village_way_trees.is_empty():
				return Tr.pack("Котики Мурграда живут на острове в небе: иди %s по табличкам, у последней лезь вверх по лиане ↑", [side])
			return Tr.pack("Котики Мурграда живут на острове в небе: иди %s по табличкам и смотри вверх ↑", [side])
		World.V_DEEP:
			if World.village_well.x >= 0:
				return Tr.pack("Котики Мурграда живут глубоко под землёй: иди %s по табличкам, у последней лезь вниз по лиане ↓", [side])
			return Tr.pack("Котики Мурграда живут глубоко под землёй: иди %s по табличкам, у последней копай вниз ↓", [side])
	if absf(dx) < 30.0 * World.TILE:
		return ""
	return Tr.pack("Котики Мурграда ждут тебя: иди %s по табличкам", [side])


## «Горячо-холодно»: ближе VILLAGE_WARM клеток — «Слышно мурчание!», ближе VILLAGE_HOT —
## «Совсем рядом!» со стрелкой. Пока Мурград не найден (его место не открыто в тумане).
## Своему герою, раз на ступень за забег; сценарий включает это флагом.
const VILLAGE_WARM: float = 60.0
const VILLAGE_HOT: float = 30.0
var village_warmth: int = 0
var warmth_in_scenario: bool = false
var _warmth_t: float = 0.0


func _tick_village_warmth() -> void:
	if (scenario_mode and not warmth_in_scenario) or mission != null or World.village_cell.x < 0:
		return
	_warmth_t -= get_process_delta_time()
	if _warmth_t > 0.0:
		return
	_warmth_t = 1.0
	var p = local_player
	if p == null or not is_instance_valid(p) or village_warmth >= 3:
		return
	var vc: Vector2 = World.cell_to_world(World.village_cell)
	var d: Vector2 = (vc - (p as Node2D).global_position) / float(World.TILE)
	var dist: float = d.length()
	# Нашёл: стоит на улице или уже видел её (туман над деревней снят).
	if dist < 12.0 or World.is_explored(World.village_cell + Vector2i(0, -2)):
		village_warmth = 3
		return
	var where: String = Tr.word("впереди")
	if d.y < -6.0:
		where = Tr.word("наверху ↑")
	elif d.y > 6.0:
		where = Tr.word("внизу ↓")
	elif d.x > 0.0:
		where = Tr.word("справа →")
	else:
		where = Tr.word("← слева")
	if dist < VILLAGE_HOT and village_warmth < 2:
		village_warmth = 2
		notify(Tr.pack("Совсем рядом! Мурград %s", [where]), Color(1.0, 0.8, 0.95))
	elif dist < VILLAGE_WARM and village_warmth < 1:
		village_warmth = 1
		notify(Tr.pack("Слышно мурчание! Мурград где-то %s", [where]), Color(1.0, 0.85, 0.9))


# ------------------------------------------------------------ ПЛОДЫ (Plant, docs/cats.md)
## Сколько плодов висит на каждом растении World.plants. Считает хост, клиентам —
## Msg.FLORA при изменении. Сорванное отрастает: Plant.KINDS[вид].regrow секунд на плод.
var flora: Array = []
var _flora_t: PackedFloat32Array = PackedFloat32Array()
var _flora_dirty: bool = false
var _flora_send_t: float = 0.0
## Идёт счёт «на бумаге» (Away, AwayFarm): мир проживает смены, пока игрока не было, — разом,
## при загрузке. В это время рабочие места молчат, растения не качаются, клиентам ничего не
## шлётся, а книга хозяйства сегодняшней смены не пишется.
var on_paper: bool = false
## Выделенный сервер: сколько секунд мир уже отдохнул «на бумаге» с тех пор, как в нём был
## последний игрок (Away.welcome). Пустой мир доходит по часам не больше AWAY_MAX_DAYS смен —
## сколько бы раз сервер ни перезапускали, пока никого нет (обновление — это перезапуск).
## Игрок вошёл — счёт с нуля (ServerKeeper). Пишется в сохранение мира, пока не ноль.
var rest_used: float = 0.0


## Плодов на растении i (нет данных — полное растение).
func flora_at(i: int) -> int:
	_ensure_flora()
	return int(flora[i]) if i >= 0 and i < flora.size() else 0


## Состояние по растениям этого мира: новый мир — всё полное.
func _ensure_flora() -> void:
	if flora.size() == World.plants.size() and _flora_t.size() == flora.size():
		return
	var old: Array = flora
	flora = []
	_flora_t.resize(World.plants.size())
	for i in World.plants.size():
		var mx: int = int(_plant_info(i)["max"])
		flora.append(clampi(int(old[i]), 0, mx) if i < old.size() and old.size() == World.plants.size() else mx)
		_flora_t[i] = 0.0


func _tick_flora(delta: float) -> void:
	_ensure_flora()
	for i in flora.size():
		var info: Dictionary = _plant_info(i)
		if int(flora[i]) >= int(info["max"]):
			continue
		# Срубленное и ещё растущее плодов не даёт.
		var pl = World.plants[i]
		if not is_instance_valid(pl) or not bool(pl.call("grown")):
			continue
		_flora_t[i] += delta
		if _flora_t[i] >= float(info["regrow"]) / WorldPack.regrow():
			_flora_t[i] = 0.0
			flora[i] = int(flora[i]) + 1
			_flora_dirty = true
	_flora_send_t -= delta
	if _flora_dirty and _flora_send_t <= 0.0 and Net.is_host():
		_flora_send_t = 0.5
		_flora_dirty = false
		_send_flora()


## Потрясти дерево или сорвать цветы (хост): плоды падают у кроны или сразу в рюкзак.
## Возвращает строку для героя (Tr.pack: дерево тряс и друг, а читает он на своём языке).
func plant_pick(p, i: int) -> String:
	_ensure_flora()
	if not Net.is_authority() or p == null or i < 0 or i >= flora.size():
		return ""
	var plant = World.plants[i]
	if not is_instance_valid(plant):
		return ""
	if fair.sites.orchard_at(plant) != 0:
		return Tr.word("Это сад соседей по ярмарке.")
	# Белка на ели Ёлочного леса (#1245): шишка в лапе — угостить её; без шишки ель трясут.
	if bool(plant.call("has_squirrel")):
		var sel: ItemStack = p.inv.selected_stack()
		if not sel.is_empty() and sel.id == IDs.I.SEED_SPRUCE:
			return squirrel_feed(p, i)
	var info: Dictionary = _plant_info(i)
	var called: String = Tr.word(String(info["name"]))
	var n: int = int(flora[i])
	var tap: bool = bool(info.get("tap", false))
	# Колоски и гнездо пыхтунов (docs/cats.md): своё «ещё не готово» и своё «что дальше».
	var pick: bool = bool(info.get("pick", false))
	if n <= 0:
		if pick:
			return Tr.pack("%s: %s", [called, Tr.word(String(info.get("wait", "ещё не готово")))])   # i18n: таблица
		if tap:
			return Tr.pack("%s: сок ещё набегает в плошку", [called])
		return Tr.pack("%s: плоды ещё зреют", [called])
	var item: int = int(info["item"])
	# Цветы с куста, сок из плошки каучукового дерева, колоски и яйца — сразу в рюкзак;
	# деревья трясут.
	if String(plant.kind) == "bush" or tap or pick:
		flora[i] = 0
		var left: int = p.inv.add(item, n)
		if left > 0:
			ItemEntity.drop(item, left, p.global_position)
		if tap or pick:
			_flora_dirty = true
			_flora_send_t = 0.0
			if Net.is_host():
				_send_flora()
				_flora_dirty = false
			var got: String = Tr.word(DB.item_name(item), true)
			if pick:
				return Tr.pack("Собрано: %s × %d. %s", [got, n, Tr.word(String(info.get("got", "")))])
			return Tr.pack("Собрано: %s × %d. С серой из него выйдет резина", [got, n])
	else:
		var take: int = mini(2, n)
		flora[i] = n - take
		for k in take:
			ItemEntity.drop(item, 1, plant.global_position + Vector2(-10.0 + 20.0 * float(k), -40.0))
	_flora_dirty = true
	_flora_send_t = 0.0
	if Net.is_host():
		_send_flora()
		_flora_dirty = false
	return Tr.pack("Собрано: %s", [Tr.word(DB.item_name(item))])


## Белки Ёлочного леса (#1245): когда белку на ели i угощали в последний раз (время игры). Только
## у хоста и только на время: это отдых белки, а не её память — в сохранение не идёт.
var squirrel_fed: Dictionary = {}


## Угостить белку на ели i шишкой из лапы героя p (хост): белка берёт шишку и сбрасывает гриб из
## своих запасов — белки сушат грибы на ветках. Раз в Balance.SQUIRREL_REST секунд. Строка — герою.
func squirrel_feed(p, i: int) -> String:
	var last: float = float(squirrel_fed.get(i, -1.0e9))
	if game_time - last < Balance.SQUIRREL_REST:
		return Tr.word("Белка ещё грызёт прошлую шишку — загляни попозже")
	if not p.inv.remove_id(IDs.I.SEED_SPRUCE, 1):
		return ""
	squirrel_fed[i] = game_time
	var left: int = p.inv.add(IDs.I.MUSHROOM, Balance.SQUIRREL_GIFT)
	if left > 0:
		ItemEntity.drop(IDs.I.MUSHROOM, left, p.global_position)
	return Tr.word("Белка взяла шишку и сбросила тебе гриб из своих запасов — белки сушат грибы на ветках!")


## Работник корзины снял плоды с растения i (хост): [предмет, сколько]. Куст отдаёт всё,
## дерево — два плода за раз, как герою. Плоды идут прямо в лапы работнику.
func plant_take(i: int) -> Array:
	_ensure_flora()
	if not Net.is_authority() or i < 0 or i >= flora.size() or i >= World.plants.size():
		return [0, 0]
	var plant = World.plants[i]
	if not is_instance_valid(plant):
		return [0, 0]
	var item: int = int(_plant_info(i)["item"])
	var n: int = int(flora[i])
	if n <= 0:
		return [item, 0]
	var all: bool = bool(_plant_info(i).get("tap", false)) or bool(_plant_info(i).get("pick", false))
	var take: int = n if String(plant.kind) == "bush" or all else mini(2, n)
	flora[i] = n - take
	if not on_paper:
		plant.call("shake")
	_flora_dirty = true
	_flora_send_t = 0.0
	if Net.is_host():
		_send_flora()
		_flora_dirty = false
	return [item, take]


func mark_cow_moved() -> void:
	_flora_dirty = true
	_flora_send_t = 0.0


## Плоды и список растений — клиентам (срубили, посадили — у всех то же).
func _send_flora() -> void:
	if on_paper:
		return   # счёт на бумаге: плоды и растения уйдут клиентам разом, когда он кончится
	Net.send(NetCodec.Msg.FLORA, var_to_bytes({"f": flora, "p": World.plant_specs()}))


## Срубить растение i (хост): брёвна и семечки падают у ствола, растение исчезает.
## Возвращает строку для героя (Tr.pack).
func chop_plant(p, i: int) -> String:
	_ensure_flora()
	if not Net.is_authority() or p == null or i < 0 or i >= World.plants.size():
		return ""
	var plant = World.plants[i]
	if not is_instance_valid(plant) or not bool(plant.alive):
		return ""
	if fair.sites.orchard_at(plant) != 0:
		return Tr.word("Это сад соседей по ярмарке.")
	if bool(plant.get("no_chop")):
		# Лианы к звездочёту, в нору разведчика и дорога в спрятанный Мурград.
		return Tr.pack("%s держит лиану — рубить нельзя.", [Tr.word(String(plant.call("plant_name")))])
	var info: Dictionary = _plant_info(i)
	if bool(info.get("fixed", false)):
		# Гнездо пыхтунов: его не разоряют — яйца берут E, и пыхтуны снесут новые. У коровки-котика
		# (#1216) слова свои (keep).
		if info.has("keep"):
			return Tr.word(String(info["keep"]))
		return Tr.pack("%s не трогают: возьми яйца [E] — пыхтуны снесут новые.", [Tr.word(String(info["name"]))])
	var at: Vector2 = plant.global_position + Vector2(0.0, -10.0)
	var grown_up: bool = bool(plant.call("grown"))
	var logs: int = int(info.get("logs", 0)) if grown_up else 0
	# Юное дерево (#955): одно бревно — ствол уже есть, но тонкий; плодов и второго семечка нет.
	if not grown_up and float(plant.call("young_scale")) > 0.0:
		logs = mini(Plant.YOUNG_LOGS, int(info.get("logs", 0)))
	var seeds: int = 1
	if grown_up and randf() < float(info.get("seed2", 0.0)):
		seeds = 2
	var tail: Array = []   # « и брёвна: 3», « и шляпка гриба: 2»
	var log_item: int = int(info.get("log_item", IDs.I.LOG))   # гигантский гриб — шляпки
	if logs > 0:
		ItemEntity.drop(log_item, logs, at + Vector2(-6.0, 0.0))
		tail.append(Tr.pack(" и брёвна: %d", [logs]) if log_item == IDs.I.LOG else
				Tr.pack(" и %s: %d", [Tr.word(DB.item_name(log_item), true), logs]))
		# И что ещё даёт взрослое растение (ножка гигантского гриба — брёвна).
		for ex in (info.get("extra", []) if grown_up else []):
			ItemEntity.drop(int(ex[0]), int(ex[1]), at + Vector2(0.0, -4.0))
			tail.append(Tr.pack(" и %s: %d", [Tr.word(DB.item_name(int(ex[0])), true), int(ex[1])]))
	# Семечко помнит дерево, с которого упало (ADR-019 § 4.6, #955): посадишь — вырастет помесь.
	ItemEntity.drop(int(info.get("seed", IDs.I.SEED_BUSH)), seeds, at + Vector2(6.0, 0.0), int(plant.get("dna")))
	var ripe: int = int(flora[i]) if grown_up else 0
	if ripe > 0:
		ItemEntity.drop(int(info["item"]), ripe, at + Vector2(0.0, -6.0))
	plant.alive = false
	flora[i] = 0
	_flora_dirty = true
	_flora_send_t = 0.0
	if Net.is_host():
		_send_flora()
		_flora_dirty = false
	if info.has("chopped"):
		# Колоски: срезали под корень — и семечки, и урожай тут одно и то же.
		return Tr.pack(String(info["chopped"]), [seeds + ripe])   # i18n: таблица
	return Tr.pack("Срублено: %s — семечек %d%s. Посади семечко (ПКМ) — вырастет новое!",
			[Tr.word(String(info["name"])), seeds, Tr.join(tail, "")])


## Атомная волна валит растения i (хост, Blast.detonate): они исчезают, как срубленные, но без
## брёвен, семечек и плодов — волна предметов не роняет. Не валит то, чего не рубят руками:
## лианы-опоры, гнёзда и коровок, сады соседей по ярмарке. Сколько повалено.
func blast_plants(indices: Array[int]) -> int:
	_ensure_flora()
	if not Net.is_authority():
		return 0
	var felled: int = 0
	for i in indices:
		var plant = World.plants[i] if i >= 0 and i < World.plants.size() else null
		if plant == null or not is_instance_valid(plant) or not bool(plant.alive) or bool(plant.get("no_chop")) \
				or fair.sites.orchard_at(plant) != 0 or bool(_plant_info(i).get("fixed", false)):
			continue
		plant.alive = false
		flora[i] = 0
		felled += 1
	if felled > 0:
		_flora_dirty = true
		_flora_send_t = 0.0
		if Net.is_host():
			_send_flora()
			_flora_dirty = false
	return felled


## Рубят ли растение i работники-лесорубы: живое дерево (брёвна есть), не лиана-опора и не
## гнездо. Куст, колоски и росток с брёвнами 0 — не дерево.
func plant_fellable(i: int) -> bool:
	var plant = World.plants[i] if i >= 0 and i < World.plants.size() else null
	if plant == null or not is_instance_valid(plant) or not bool(plant.alive) or bool(plant.get("no_chop")) or fair.sites.orchard_at(plant) != 0:
		return false
	var info: Dictionary = _plant_info(i)
	return int(info.get("logs", 0)) > 0 and not bool(info.get("fixed", false))


## Работник-лесоруб срубил взрослое дерево i (хост): [[предмет, сколько], …] — то же, что
## дерево даёт герою (chop_plant): брёвна, что ещё даёт ствол, спелые плоды и, с шансом seed2,
## лишнее семечко. Первое семечко лесоруб тут же сажает на месте дерева: растение i снова
## росток. Узел тот же — номера растений не съезжают, а список растений мира не растёт с
## каждым срубленным деревом. [] — рубить нечего.
## Лесоруб игрока сажает росток с той же ДНК, что у срубленного дерева. Хранитель мира сажает
## своё (#955): dna ≥ 0 — ДНК посадившего (его нашивка, 0 — нашивки нет), by — его имя на
## табличке.
func plant_fell(i: int, dna: int = -1, by: String = "") -> Array:
	_ensure_flora()
	if not Net.is_authority() or not plant_fellable(i):
		return []
	var plant = World.plants[i]
	if not bool(plant.call("grown")):
		return []
	var info: Dictionary = _plant_info(i)
	var out: Array = [[int(info.get("log_item", IDs.I.LOG)), int(info["logs"])]]
	for ex in info.get("extra", []):
		out.append([int(ex[0]), int(ex[1])])
	if randf() < float(info.get("seed2", 0.0)):
		out.append([int(info.get("seed", IDs.I.SEED_BUSH)), 1])
	var ripe: int = int(flora[i])
	if ripe > 0:
		out.append([int(info["item"]), ripe])
	plant.born = game_time
	if dna >= 0 and Plant.takes_dna(String(plant.kind)):
		plant.dna = Dna.clean(dna)
		plant.by = Plant.clean_by(by)
		plant.queue_redraw()
	if not on_paper:
		plant.call("shake")
	flora[i] = 0
	_flora_t[i] = 0.0
	_flora_dirty = true
	_flora_send_t = 0.0
	if Net.is_host():
		_send_flora()
		_flora_dirty = false
	return out


## Посадить семечко seed_id в клетку cell (хост). "" — посажено, иначе — почему нет.
## Дерево берёт ДНК посадившего p (Player.dna — пока это нашивка из ателье) и растёт по ней;
## растение помнит его ник (Plant.by). memory — ДНК дерева, которую помнит семечко (ItemStack.dna,
## ADR-019 § 4.6): тогда росток — помесь дерева и посадившего (Dna.cross).
func plant_seed(p, seed_id: int, cell: Vector2i, memory: int = 0) -> String:
	var kind: String = World.seed_kind(seed_id)
	if kind == "":
		return "Это не семечко"   # i18n: таблица — причину переводит сток героя
	var why: String = World.seed_denial(kind, cell)
	if why != "":
		return why
	if not Net.is_authority():
		return ""
	var dna: int = int(p.get("dna")) if p != null and is_instance_valid(p) and p.get("dna") != null else 0
	# ДНК не только с нашивки (#955): окрас посадившего — ген коры (Dna.with_coat).
	if dna != Dna.NONE and p.get("look") != null:
		dna = Dna.with_coat(dna, Avatar.resolve(int(p.get("look")), Profile.Look.COLOR))
	var by: String = String(p.get("nick")) if p != null and is_instance_valid(p) and p.get("nick") != null else ""
	var parent: int = Plant.seed_memory(seed_id, memory)
	if parent != Dna.NONE:
		dna = Dna.cross(parent, dna, hash([cell.x, cell.y]))
	World.add_planted(kind, cell.x, cell.y + 1, game_time, dna, by)
	DailyTask.note("seeds")   # задание дня «посади три семечка» (ADR-023, § 7)
	_flora_added()
	_flora_dirty = true
	_flora_send_t = 0.0
	if Net.is_host():
		_send_flora()
		_flora_dirty = false
	return ""


## Сад у дома жителя i (Village.garden_of, #1300): до GARDEN_PLANTS ростков вида kind по обе
## стороны от дома, ближе — раньше, не дальше GARDEN_REACH столбцов: где растению есть место
## (World.plant_denial) и не под другим домом (дома деревни стоят тесно — сад вырастает в ближнем
## просвете или за околицей). Ростки — растения мира: клиентам — новый список растений
## (Msg.FLORA), как с посаженным семечком. Сколько посажено (0 — места больше нет).
const GARDEN_PLANTS: int = 3
const GARDEN_REACH: int = 40


func plant_garden(i: int, kind: String) -> int:
	if not Net.is_authority():
		return 0
	var house: VillageHouse = World.house_of(i)
	if house == null:
		return 0
	var left: int = World.world_to_cell(house.floor_left).x
	var right: int = World.world_to_cell(house.floor_left + Vector2(house.wall_w() - 1.0, 0.0)).x
	var floor_row: int = World.world_to_cell(house.floor_left + Vector2(0.0, 1.0)).y
	var planted: int = 0
	var steps: Array = []
	for d in range(2, GARDEN_REACH + 1):
		steps.append(-d)
		steps.append(d)
	for step in steps:
		if planted >= GARDEN_PLANTS:
			break
		var x: int = (left if int(step) < 0 else right) + int(step)
		if x < 2 or x >= World.W - 2 or _under_house(x):
			continue
		for dy in range(-4, 5):
			var g: int = floor_row + dy
			if not World.is_solid_cell(Vector2i(x, g)) or World.is_solid_cell(Vector2i(x, g - 1)):
				continue
			if World.plant_denial(kind, Vector2i(x, g - 1)) == "":
				World.add_planted(kind, x, g, game_time)
				_flora_added()
				planted += 1
			break
	if planted > 0:
		_flora_dirty = true
		_flora_send_t = 0.0
		if Net.is_host():
			_send_flora()
			_flora_dirty = false
	return planted


## Столбец x — под домом деревни (дома — рисунок, не тайлы: росток туда не сажаем).
func _under_house(x: int) -> bool:
	for h in World.village_houses:
		if not is_instance_valid(h):
			continue
		var l: int = World.world_to_cell((h as VillageHouse).floor_left).x
		var r: int = World.world_to_cell((h as VillageHouse).floor_left + Vector2((h as VillageHouse).wall_w() - 1.0, 0.0)).x
		if x >= l - 1 and x <= r + 1:
			return true
	return false


## Мир сам посадил росток (рассвет, World.regrow_trees): плоды — пусто, клиентам —
## новый список растений.
func note_planted() -> void:
	_flora_added()
	_flora_dirty = true
	_flora_send_t = 0.0


## В мире прибавилось растение (посадили семечко, вырос росток): его плоды — пусто, у
## остальных — как были. Раньше список плодов здесь строился заново, как для нового мира: каждое
## посаженное семечко и каждый росток рассвета разом возвращали плоды всем растениям.
func _flora_added() -> void:
	if flora.size() == World.plants.size() - 1 and _flora_t.size() == flora.size():
		flora.append(0)
		_flora_t.append(0.0)
		return
	_ensure_flora()
	if not flora.is_empty():
		flora[flora.size() - 1] = 0


## Вид растения i (Plant.KINDS) — через узел: без типа Plant (цикл автозагрузок).
func _plant_info(i: int) -> Dictionary:
	var p = World.plants[i] if i >= 0 and i < World.plants.size() else null
	if p == null or not is_instance_valid(p):
		# Мир уже разобран (выход в меню), а список ещё не перестроен — растения нет.
		return {"max": 0, "regrow": 1.0e9, "name": "", "item": 0}
	return p.call("info", String(p.kind))


## Клиент: плоды с хоста.
func net_flora(payload: PackedByteArray) -> void:
	var v = bytes_to_var(payload) if payload.size() > 0 else null
	if v is Dictionary:
		# Сначала растения (срубили, посадили), потом плоды по тем же номерам.
		if (v as Dictionary).get("p") is Array:
			World.apply_plant_specs(v["p"], true)
		v = (v as Dictionary).get("f")
	if v is Array:
		flora = v
		_flora_t.resize(flora.size())


# ------------------------------------------------------------ РЫБКИ (Shop)
## Рыбки за дела (Shop): задание жителя, птица, фантом, ночь, звёзды главы.
const FISH_QUEST: int = 5
const FISH_QUEST_LAP: int = 3
const FISH_QUEST_TEAM: int = 2   ## сервер: товарищам за задание, принесённое другим
const FISH_BIRD: int = 2
const FISH_DAWN: int = 3
const FISH_STAR: int = 5


## На карте из Мастерской свои деньги. Ресурсы, перенесённые через
## постройки, нельзя превратить в оплату навыков и одежды профиля.
func fish_account() -> String:
	return "map_" + fish_run if handmade else "fish"


func wallet() -> int:
	return Profile.read_fish("", fish_account())


## Клиент сети: что хост сказал о мире в приветствии (#1532). Карта из мастерской — рыбки,
## которые хост выдаёт этому игроку, идут в кошелёк карты, а не в общий: иначе нарисованную в
## мастерской ферму друг «доил» бы через сеть. Хост и одиночная игра знают это из своего файла.
func apply_welcome(session: Dictionary) -> void:
	handmade = bool(session.get("handmade", false))


## Хост подтверждает выплату до отправки личного события. Счётчик нужен
## только для выплат, которые можно забрать из старого состояния мира. why — откуда рыбки, для
## дневника прогона (PlayDiary.FISH_WORDS).
func give_fish(p, n: int, key: String = "", serial: int = 0, why: String = "") -> bool:
	if n <= 0 or not is_instance_valid(p) or not Net.is_authority() or creative:
		return false
	if int(p.get("net_role")) == 1:   # Player.NetRole.PROXY
		if key != "" and Profile.credit_fish(0, "", key, serial) < 0:
			return false
		Net.send_on(2, NetCodec.Msg.EVENT, NetCodec.encode_fish(p.global_position, n), int(p.get("peer_id")))
		PlayDiary.act(p, "fish", why, n)
		return true
	return fish_local(n, key, serial, why)


func fish_local(n: int, key: String = "", serial: int = 0, why: String = "") -> bool:
	if n <= 0 or (scenario_mode and not fish_in_scenario) or creative:
		return false
	var total: int = Profile.credit_fish(n, fish_account(), key, serial)
	if total < 0:
		return false
	shift_fish += n
	PlayDiary.act(local_player, "fish", why, n)   # дневник прогона: баланс по живой игре
	var line: String = "+%d %s — всего %d (лавка героя в меню)"   # i18n: таблица
	if handmade:
		line = "+%d %s — на этой карте %d"   # i18n: таблица
	notify(Tr.pack(line, [n, Tr.plural(n, ["рыбка", "рыбки", "рыбок"]), total]), Color(1.0, 0.82, 0.5))
	if handmade:
		return true
	_skill_hint(total)
	return true


## Рыбок хватает на навык котика — подсказать, где учиться (раз за смену). Всё выучено, кроме навыка,
## которому нужны ещё и рейсы червя, — назвать его и сколько рейсов сделано; снова — когда их
## прибавится. В игре 23.12.2026 семь навыков были выучены, 225 рыбок лежали без дела, а о «Мастере
## червей» никто не сказал.
func _skill_hint(total: int) -> void:
	if _skill_hint_day == day_number:
		return
	var skills: Dictionary = Skills.load_profile()
	var trips: int = WormPets.trips_of(local_player)
	var cheap: int = Skills.cheapest_next(skills, trips)
	var far: String = Skills.short_of_need(skills, trips, total) if cheap == 0 else ""
	if (far == "" and (cheap == 0 or total < cheap)) or (far != "" and trips == _skill_hint_trips):
		return
	_skill_hint_day = day_number
	var shortcut: String = Tr.word("[K] — навыки котика")
	if UI.touch_on:
		shortcut = Tr.f("Открой {path}.", {"path": TouchControls.skills_path()})
	if far == "":
		notify(Tr.pack("Рыбок хватает на навык котика! %s", [shortcut]), Color(1.0, 0.9, 0.55))
		return
	_skill_hint_trips = trips
	notify(Tr.pack("Рыбок хватает на «%s»! Рейсов ручного червя: %d из %d. %s", [
			Tr.word(String(Skills.info(far)["name"])), trips, Skills.next_need(skills, far), shortcut]), Color(1.0, 0.9, 0.55))


## Касса и копилка расходуются в мире, а кошелёк живёт вне сохранений.
## Запоминаем сумму выдач из каждого источника. При откате вычитаем уже
## полученное один раз до первого хода. Новый вклад всегда можно забрать.
func _cash_prefix() -> String:
	return "cash_%s_%d_%s_" % [fish_run, World.world_seed, World.biome]


func cash_out(hero, n: int, source: String) -> bool:
	if n <= 0 or not is_instance_valid(hero):
		return false
	if creative or (scenario_mode and not fish_in_scenario and not Net.is_online()):
		return true   # песочница без выплат в профиль
	var serial: int = int(fish_draws.get(source, 0)) + n
	if not give_fish(hero, n, _cash_prefix() + source, serial, "mail" if source.begins_with("mail_") else "statue_back" if source.begins_with("statue_") else "pail"):
		return false
	fish_draws[source] = serial
	return true


func restore_cash(saved: Variant) -> void:
	fish_draws = {}
	if not Net.is_authority() or creative:
		return
	var cfg := ConfigFile.new()
	if Profile.fetch(cfg, Profile.default_path()) != OK or not cfg.has_section("paid"):
		return
	var previous: Dictionary = saved if saved is Dictionary else {}
	var prefix: String = _cash_prefix()
	for key in cfg.get_section_keys("paid"):
		if not key.begins_with(prefix):
			continue
		var source: String = key.trim_prefix(prefix)
		var total: Variant = cfg.get_value("paid", key, 0)
		if not (total is int) or total < 0:
			continue
		fish_draws[source] = total
		var value: Variant = previous.get(source, 0)
		var outstanding: int = total - (maxi(0, value) if value is int else 0)
		if outstanding <= 0:
			continue
		if source.begins_with("mail_"):
			var uid: int = source.trim_prefix("mail_").to_int()
			# Разобрали копилку после перевода с почты. В более ранней
			# копии та же выручка может ещё лежать в ящике или лететь.
			for m in FishPail.of_owner(uid):
				var bank := m as FishPail
				if bank.owner_uid != uid:
					continue
				var paid: int = mini(outstanding, bank.mail_fish)
				bank.fish -= paid
				bank.mail_fish -= paid
				outstanding -= paid
				if outstanding == 0:
					break
			if outstanding > 0 and farm.has(uid) and farm[uid].has("mail"):
				var st: Dictionary = Mail.state(uid)
				for part in ["till", "waiting", "barter_waiting", "due"]:
					var used: int = mini(outstanding, int(st[part]))
					st[part] = int(st[part]) - used
					outstanding -= used
		elif source.begins_with("pail_"):
			var at: Vector2i = NetCodec.idx_cell(source.trim_prefix("pail_").to_int())
			var box = World.machines.get(at)
			if box is FishPail:
				box.fish = maxi(box.mail_fish, box.fish - outstanding)
		elif source.begins_with("statue_"):
			# Памятник сняли уже после этой записи: рыбки в кошельке, а он снова стоит — второй раз не вернём.
			var figure = World.machines.get(NetCodec.idx_cell(source.trim_prefix("statue_").to_int()))
			if figure is CatStatue:
				figure.paid = maxi(0, figure.paid - outstanding)


## Сценарии кошелёк не трогают, пока сценарий сам не разрешит.
var fish_in_scenario: bool = false
## Подарок рассвета (Perks, ADR-021) в сценариях молчит, пока сценарий сам не разрешит:
## герой с лишним прыжком или обзором сбил бы чужие замеры.
var gifts_in_scenario: bool = false


## Смена, в которую уже подсказали «хватает на навык».
var _skill_hint_day: int = -1
## Сколько рейсов червя было, когда подсказали навык, которому не хватает рейсов (-1 — не подсказывали).
var _skill_hint_trips: int = -1


## Дарит ли этот мир подарки рассвета: в мастерской всё есть и так, у главы свои правила,
## а автор своего мира может их выключить (правило файла "gifts", WorldPack.gifts).
func gifts_on() -> bool:
	return not creative and not in_mission() and (not scenario_mode or gifts_in_scenario) and WorldPack.gifts()


## Клиент: состояние деревни с хоста.
func net_village(payload: PackedByteArray) -> void:
	var v = bytes_to_var(payload) if payload.size() > 0 else null
	village = Village.clean_state(v)


## Клиент: хост прислал книгу рыбок своего хозяйства, его склад и книгу товаров (Farm.publish).
func net_farm(payload: PackedByteArray) -> void:
	var at: int = Farm.led_size()
	farm_led = Farm.led_from(payload)
	farm_stock = Farm.stock_from(payload, at)
	farm_book = Farm.book_from(payload, at + Farm.stock_len(payload, at))


# ------------------------------------------------------------ НОЧНЫЕ ПТИЦЫ
## Смена, для которой бросок «прилетят ли птицы» уже сделан (−1 — ещё не было).
var _bird_night: int = -1
## Сценарии: директор угрозы спит, птицы тоже — пока сценарий сам не разрешит.
var birds_in_scenario: bool = false
## Сценарии: отрастание на рассвете — только если сценарий разрешил (балансу не мешает).
var regrow_in_scenario: bool = false
## Сценарии: усталость и сон молчат, пока сценарий сам не разрешит (длинные прогоны
## бота валились бы с ног посреди проверки). Автотест --test — тоже без усталости.
var fatigue_in_scenario: bool = false
## Сценарии: вес удара (hit_stop) молчит, пока сценарий сам не разрешит, — сценарии считают
## кадры и игровое время вокруг ударов.
var feel_in_scenario: bool = false
## Рюкзак конечен (Skills «Большой рюкзак»): в настоящей игре — да (main.gd), в сценариях
## и автотесте — нет, у героя все 36 ячеек (наборы сценариев не помещались бы).
var bag_limit: bool = false
## Правила проката курорта (docs/ski.md) задаёт хозяин игры: сколько прокатов можно
## поставить на карте и на сколько минут выдаётся снаряжение. Сервер и хост — флаги
## --rentals=N и --rent-time=МИН, своя игра — настройка «Прокатов на карте». Решает хост.
var rentals_max: int = Balance.RENTALS_MAX
var rent_minutes: int = Balance.RENT_MINUTES
## Настройка «Усталость и сон» из профиля (Profile.read_fatigue); main.gd читает при старте.
var fatigue_pref: bool = true
var _fatigue_test: int = -1


## Копится ли усталость: настройка профиля, правило своего мира (rules.fatigue), не глава
## кампании (там ночи сыграны по сценарию), не сценарий и не автотест.
func fatigue_on() -> bool:
	if not fatigue_pref or WorldPack.fatigue() <= 0.0 or mission != null:
		return false
	if scenario_mode and not fatigue_in_scenario:
		return false
	if _fatigue_test < 0:
		_fatigue_test = 1 if OS.get_cmdline_user_args().has("--test") else 0
	return _fatigue_test == 0 or fatigue_in_scenario
const BIRD_SALT: int = 0x42495244   # «BIRD»


## Ночные птицы (элитры): в свободной игре на каждую ночь один бросок
## Balance.BIRD_NIGHT_CHANCE по сиду мира и номеру смены — сохранение и загрузка
## ночь не перебрасывают. В главах кампании ночи короткие и сыграны по сценарию — птиц нет.
func _tick_birds() -> void:
	if mission != null or not is_night() or _bird_night == day_number or not WorldPack.mob_on("birds"):
		return
	if scenario_mode and not birds_in_scenario:
		return
	_bird_night = day_number
	if bird_night_roll(World.world_seed, day_number):
		spawn_bird_flock()


## Прилетят ли птицы в ночь смены day мира seed (шанс BIRD_NIGHT_CHANCE).
static func bird_night_roll(seed: int, day: int) -> bool:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = (seed ^ BIRD_SALT) + day * 7907
	return r.randf() < Balance.BIRD_NIGHT_CHANCE


## Стая BIRD_FLOCK_MIN–MAX птиц у живого героя, за краем экрана и выше него.
## Без типа Bird: class_name в автозагрузке замыкает загрузку сцены (как у кота).
func spawn_bird_flock(seed: int = -1) -> Array:
	var out: Array = []
	if not Net.is_authority():
		return out
	var heroes: Array = []
	for h in players:
		if h != null and is_instance_valid(h) and not bool(h.get("dead")):
			heroes.append(h)
	if heroes.is_empty() and local_player != null and is_instance_valid(local_player):
		heroes.append(local_player)
	if heroes.is_empty():
		return out
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = seed if seed >= 0 else (World.world_seed ^ BIRD_SALT) + day_number * 131
	var hero: Node2D = heroes[r.randi_range(0, heroes.size() - 1)]
	var script: GDScript = load("res://scripts/entities/bird.gd")
	var n: int = r.randi_range(Balance.BIRD_FLOCK_MIN, Balance.BIRD_FLOCK_MAX)
	var side: float = 1.0 if r.randf() < 0.5 else -1.0
	for i in n:
		var pos: Vector2 = hero.global_position + Vector2(side * r.randf_range(380.0, 520.0),
				-r.randf_range(140.0, 220.0))
		pos = script.clear_spawn_position(pos)
		var b = script.create(pos, r.randi())
		World.add_world_node(b)
		b.global_position = pos
		out.append(b)
	NetCoop.team_notify("Прилетели ночные птицы. Сбей одну — упадёт перо, а то и элитры!", Color(0.85, 0.78, 1.0))
	return out


# ------------------------------------------------------------ КОТИКИ-НИНДЗЯ И БОЛЬШОЙ МУР
## Хотелка детей (docs/cats.md, «Враги-котики»). Ниндзя приходят ночью отрядом (бросок
## на ночь по сиду и смене, как у птиц), Большой Мур живёт на лугу у Мурграда.
## Без типов NinjaCat/GiantCat: class_name в автозагрузке замыкает загрузку сцены.
var ninjas_freed: int = 0
## Хозяйство (docs/workers.md): работники снятых рабочих мест ждут новое место хозяина.
## uid хозяина → [[номер имени, оплаченная смена, звёзды — если есть], …] (Workers.push_waiting). Пишется в
## сохранение; в старых файлах у хозяина одна запись [имя, смена] — читается как очередь из одного.
var workers_waiting: Dictionary = {}
## Хозяйство, этап 2 (docs/workers.md § 8): прилавок. uid хозяина → его сердечки, серия и
## план покупателей на день (Farm.state). Пишется в сохранение: снял прилавок и поставил
## заново — день и серия не начинаются сначала.
var farm: Dictionary = {}
## Флаг запуска действует и после перелёта. Участие при этом своё для каждого мира.
var rivalry_pilot: bool = false
var rivalry_enabled: bool = false
var rivalry: FarmRivalry = FarmRivalry.new()
const NeighborFair = preload("res://scripts/world/neighbor_fair.gd")
var fair: NeighborFair = NeighborFair.new()
## Есть ли в этом мире ярмарка (NeighborFair.Rule): выбирают при создании мира, летит с героями в
## другие края, в файле мира; клиенту — в снимке входа.
var fair_rule: int = NeighborFair.Rule.OPEN
const YardTruce = preload("res://scripts/world/yard_truce.gd")
var yard_truce: YardTruce = YardTruce.new()
## Клиент: книга рыбок своего хозяйства, как её прислал хост (Msg.FARM; Farm.ledger_of).
var farm_led: Dictionary = Farm.led_fresh()
## Клиент: склад своего хозяйства, как его прислал хост вместе с книгой (Farm.stock_view, #1292).
var farm_stock: Dictionary = Farm.stock_fresh()
## Клиент: книга товаров своего хозяйства — что прилавок уже продавал и куда возила почта; едет
## за складом (Farm.book_view, #1371).
var farm_book: Dictionary = Farm.book_fresh()
## Хозяйство, этап 3 (docs/workers.md § 4): рыба в озёрах и прудах. Записи водоёмов
## (Fishery): клетка-якорь, сколько рыбы, предел. waters_key — для какого мира они заселены.
var waters: Array = []
var waters_key: String = ""
var _waters_t: float = 0.0
## Сценарии: мобов нет, пока сценарий сам не разрешит.
var mobs_in_scenario: bool = false
var _ninja_night: int = -1
var _ninja_came: int = -1   ## смена, в чью ночь отряд приходил (ninjas_tonight)
var _giant: Node2D = null
var _giant_seed: int = -1
const NINJA_SALT: int = 0x4E494E4A   # «NINJ»


func _tick_mobs() -> void:
	if mission != null or not Net.is_authority():
		return
	if scenario_mode and not mobs_in_scenario:
		return
	if WorldPack.mob_on("giant"):
		_tick_giant()
	if WorldPack.mob_on("worm"):
		_tick_worm()
		raids().tick(get_process_delta_time())
	if not is_night() or _ninja_night == day_number or not WorldPack.mob_on("ninja"):
		return
	_ninja_night = day_number
	if ninjas_tonight():
		_ninja_came = day_number
		spawn_ninja_squad()


## Придут ли ниндзя этой ночью (хост). Жребий смены; а пока у кого-то свободно рабочее место и нет ни
## одного работника — не реже чем через ночь: у ребёнка (игра 25.12.2026) десять мест стояли пустыми, а
## жребий мог молчать и три ночи подряд.
func ninjas_tonight() -> bool:
	if not Net.is_authority() or day_number < Balance.NINJA_NIGHT_FROM or not WorldPack.mob_on("ninja") \
			or mission != null or (scenario_mode and not mobs_in_scenario):
		return false
	if ninja_night_roll(World.world_seed, day_number):
		return true
	return _ninja_came != day_number - 1 and _ninja_heroes().any(func(h) -> bool: return Workers.waits_first(h))


## К кому может прийти отряд: живые герои, без тех, кто вышел с сервера.
func _ninja_heroes() -> Array:
	var heroes: Array = []
	for h in players:
		if h != null and is_instance_valid(h) and not bool(h.get("dead")) and not bool(h.get("server_ghost")):
			heroes.append(h)
	if heroes.is_empty() and local_player != null and is_instance_valid(local_player):
		heroes.append(local_player)
	return heroes


## Придут ли ниндзя в ночь смены day мира seed (шанс NINJA_NIGHT_CHANCE).
static func ninja_night_roll(seed: int, day: int) -> bool:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = (seed ^ NINJA_SALT) + day * 7919
	return r.randf() < Balance.NINJA_NIGHT_CHANCE


## Отряд у живого героя: NINJA_SQUAD + по одному на каждого игрока сверх первого
## (+1 с 5-й смены), не больше NINJA_SQUAD_MAX; встают на землю за краем экрана.
func spawn_ninja_squad(seed: int = -1) -> Array:
	var out: Array = []
	if not Net.is_authority():
		return out
	var heroes: Array = _ninja_heroes()
	if heroes.is_empty():
		return out
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = seed if seed >= 0 else (World.world_seed ^ NINJA_SALT) + day_number * 977
	# Чьё-то место ждёт первого работника — отряд идёт к такому хозяину.
	var waits: Array = heroes.filter(func(h) -> bool: return Workers.waits_first(h))
	var near: Array = heroes if waits.is_empty() else waits
	var hero: Node2D = near[r.randi_range(0, near.size() - 1)]
	var n: int = mini(Balance.NINJA_SQUAD_MAX, Balance.NINJA_SQUAD + maxi(0, heroes.size() - 1)
			+ (1 if day_number >= 5 else 0))
	var script: GDScript = load("res://scripts/entities/ninja_cat.gd")
	var side: float = 1.0 if r.randf() < 0.5 else -1.0
	for i in n:
		var ninja = script.create(Vector2.ZERO, r.randi())
		var placed: bool = false
		for tries in 2:
			var x: float = hero.global_position.x + side * (300.0 + float(i) * 36.0 + r.randf_range(0.0, 50.0))
			# Герой снаружи — и отряд снаружи: на холме, а не в пещере под ним.
			var p: Vector2 = ninja._stand_at(x, hero.global_position.y, ninja.outside(hero.global_position))
			if p.is_finite():
				ninja.position = p   # сцена мира в начале координат: position = место в мире
				World.add_world_node(ninja)
				out.append(ninja)
				placed = true
				break
			side = -side
		if not placed:
			ninja.free()
	if not out.is_empty():
		# Нажать — и клик мышью, и тап пальцем: хост не знает, с чего играет товарищ.
		var clan: String = String(BiomeStyle.ninja(World.biome).get("clan", "Тени"))   # i18n: таблица
		for h in heroes:
			if h.has_method("tell"):
				h.tell(Tr.pack("Пришли котики-ниндзя клана %s — они забыли свои имена! Нажми на летящую звёздочку: она полетит обратно и расколдует котика.",
						[Tr.word(clan)]), Color(0.85, 0.78, 1.0))
	return out


# ------------------------------------------------- КОТЁНОК НА КРЫШЕ (ADR-027)
## Сколько котят спасено в этой игре (летит с героями между краями) и какое событие уже
## разыграно — «номер мира:смена»: малыш спасён или слез сам. В ту же смену он на крышу
## второй раз не лезет.
var kittens_saved: int = 0
var kitten_key: String = ""
## Сценарии: котята сидят дома, пока сценарий сам не разрешит.
var kittens_in_scenario: bool = false
var _kitten: Kitten = null
const KITTEN_SALT: int = 0x4B495454   # «KITT»
const KITTEN_COLOR: Color = Color(1.0, 0.86, 0.7)
## Малыш сидит не ниже стольких px над землёй: подоконник — ещё не крыша.
const KITTEN_ROOF: float = 40.0
## На самом гребне крыши — флюгер: малыш сидит рядом, в стольких px от гребня по скату.
const KITTEN_ASIDE: float = 9.0


## Событие дня в Мурграде (ADR-027): днём, не каждую смену, малыш одного из жителей сидит на
## крыше своего дома и боится слезть. Считает хост; в главе, в мастерской и в своём мире
## сервера котят нет.
func _tick_kitten() -> void:
	if not Net.is_authority() or mission != null or creative or WorldPack.active():
		return
	if scenario_mode and not kittens_in_scenario:
		return
	if is_night() or day_number < Balance.KITTEN_FROM_DAY:
		return
	if _kitten != null and is_instance_valid(_kitten):
		return
	var key: String = kitten_event_key()
	if kitten_key == key:
		return
	var order: Array = kitten_order(World.world_seed, day_number)
	# Задание мира дня — снять котёнка (DailyTask): малыш на крыше в каждую смену, пока его не
	# сняли. Чей — тот же жребий смены, только без пропуска.
	if order.is_empty() and DailyTask.wants("kitten"):
		order = kitten_order(World.world_seed, day_number, true)
	for owner in order:
		if spawn_kitten(int(owner)) != null:
			return
	kitten_key = key   # сегодня котята дома — или лезть им некуда


## Чьи малыши в смену day мира seed могут оказаться на крыше — по порядку, кого пробовать
## первым. Пусто — день без котят (шанс события — Balance.KITTEN_CHANCE); always — событие
## есть в любую смену (задание мира дня), порядок хозяев — тот же.
static func kitten_order(seed: int, day: int, always: bool = false) -> Array:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = (seed ^ KITTEN_SALT) + day * 6151
	if r.randf() >= Balance.KITTEN_CHANCE and not always:
		return []
	var owners: Array = Village.KITTENS.keys()
	owners.sort()
	var start: int = r.randi_range(0, owners.size() - 1)
	var out: Array = []
	for k in owners.size():
		out.append(owners[(start + k) % owners.size()])
	return out


## Ключ события этой смены этого мира.
func kitten_event_key() -> String:
	return "%d:%d" % [int(World.world_seed), day_number]


## Где на крыше дома жителя owner сидел бы его малыш — самое высокое место, куда герой
## залезает с земли. Vector2.INF — жителя, дома или малыша нет либо на крышу с земли не залезть.
func kitten_spot(owner: int) -> Vector2:
	if not Village.KITTENS.has(owner):
		return Vector2.INF
	var house: VillageHouse = World.house_of(owner)
	if house == null or owner >= World.village_npcs.size() or World.village_npcs[owner] == null:
		return Vector2.INF
	var spot: Vector2 = house.climb_spot()
	if not spot.is_finite() or spot.y > house.floor_left.y - KITTEN_ROOF:
		return Vector2.INF
	return spot


## Посадить малыша жителя owner на крышу его дома — туда, куда герой залезает с земли. null —
## жителя или дома в этом мире нет либо на крышу с земли не залезть.
func spawn_kitten(owner: int) -> Kitten:
	if not Net.is_authority():
		return null
	var spot: Vector2 = kitten_spot(owner)
	if not spot.is_finite():
		return null
	if _kitten != null and is_instance_valid(_kitten):
		_kitten.queue_free()
	var at: Vector2 = kitten_seat(spot) + Vector2(0.0, -Kitten.BODY.y * 0.5 - 0.01)
	_kitten = Kitten.create(at, owner)
	World.add_world_node(_kitten)
	_kitten.global_position = at
	return _kitten


## Где малыш садится у места spot (самая высокая точка, куда залезает герой): на скате рядом
## с гребнем — на гребне стоит флюгер. Уступ ровный или рядом сесть негде — на самом месте.
func kitten_seat(spot: Vector2) -> Vector2:
	for dx in [KITTEN_ASIDE, -KITTEN_ASIDE]:
		var x: float = spot.x + float(dx)
		var y: float = World.ledge_near(spot.y, x, Kitten.BODY.x * 0.5, KITTEN_ASIDE * 1.5)
		if y != INF and y > spot.y + 0.5 and VillageHouse.hop_clear(x, y, y):
			return Vector2(x, y)
	return spot


## Герой подошёл к Мурграду и слышит малыша: говорим, кто зовёт на помощь.
func kitten_heard(k: Kitten, hero: Node2D) -> void:
	if hero != null and is_instance_valid(hero) and hero.has_method("tell"):
		hero.tell(Tr.pack("Мяу-мяу! {kitten} залез на крышу и боится слезть. {owner} зовёт на помощь!",
				{"kitten": k.pet_word(), "owner": k.owner_word()}), KITTEN_COLOR)


## Малыш прыгнул герою на спину: говорим, куда его нести.
func kitten_picked(k: Kitten, hero: Node2D) -> void:
	if hero != null and is_instance_valid(hero) and hero.has_method("tell"):
		hero.tell(Tr.pack("{kitten} прыгнул к тебе на спину! Отнеси его домой: {owner} ждёт внизу.",
				{"kitten": k.pet_word(), "owner": k.owner_word()}), KITTEN_COLOR)


## Малыша донесли до хозяина: счёт и слово герою. Наград нет — ни рыбок, ни вещей. «Спасибо»
## хозяин говорит сам (VillageCat), у каждого игрока — свой.
func kitten_saved(k: Kitten, hero: Node2D) -> void:
	kittens_saved += 1
	kitten_key = kitten_event_key()
	DailyTask.note("kitten")
	# Хроника мира помнит, кто снял малыша: «Котёнок Вареник снят с крыши — герой дня: Кира».
	Chronicle.note("kitten", Chronicle.nick_of(hero) if hero != null and is_instance_valid(hero) else "", k.pet_name())
	if hero != null and is_instance_valid(hero) and hero.has_method("tell"):
		hero.tell(Tr.pack("{kitten} дома! Котят спасено: {n}.", {"kitten": k.pet_word(), "n": kittens_saved}), KITTEN_COLOR)


## Малыш слез сам (пришла ночь): событие этой смены разыграно. Упрёков нет.
func kitten_gone(_k: Kitten) -> void:
	kitten_key = kitten_event_key()


# ------------------------------------------------- ВУЛКАН АДСКОГО КРАЯ (Volcano)
## Кто из героев (uid профиля) уже поднимался к кратеру в этом мире: рыбки за подъём — один раз.
var volcano_seen: Array = []


## Герой hero у кратера. true — впервые: слово герою и рыбки. Считает хост.
func volcano_visit(hero) -> bool:
	if hero == null or not is_instance_valid(hero) or not Net.is_authority():
		return false
	var uid: int = WormPets.uid_of(hero)
	if volcano_seen.has(uid):
		return false
	if volcano_seen.size() < MURO_SEEN_MAX:
		volcano_seen.append(uid)
	if hero.has_method("tell"):
		hero.tell("Ты на вулкане! Динамит в кратере разбудит гору, а вода остудит лаву в камень.", Volcano.COLOR,
				IDs.I.DYNAMITE)
	give_fish(hero, Balance.VOLCANO_FISH, "volcano_%s_%d" % [fish_run, uid], 1, "volcano")
	return true


# ------------------------------------------------- СКЕЛЕТ МУРОЗАВРА (#1263, этап 2)
## Найден ли скелет мурозавра в этом мире, кем (ник; "" — ник неизвестен) и кто из героев (uid
## профиля, WormPets.uid_of) уже получил за него рыбок: награда — одна на героя в мире. Считает хост.
var muro_found: bool = false
var muro_by: String = ""
var muro_seen: Array = []
## Сценарии: находка считается, только когда сценарий сам разрешит.
var muro_in_scenario: bool = false
var _muro_t: float = 0.0
const MURO_COLOR: Color = Color(1.0, 0.9, 0.62)
## Сколько героев мир помнит (файл чужого сервера длиннее не бывает).
const MURO_SEEN_MAX: int = 256


## Раз в полсекунды: кто из героев в пещере мурозавра (World.murosaur_rect). В главе и в
## мастерской мурозавра не ищут.
func _tick_murosaur(delta: float) -> void:
	_muro_t += delta
	if _muro_t < 0.5:
		return
	_muro_t = 0.0
	if World.murosaur_rect.size.x <= 0 or mission != null or creative:
		return
	if scenario_mode and not muro_in_scenario:
		return
	var room: Rect2i = World.murosaur_rect.grow(1)
	for h in (players if not players.is_empty() else [local_player]):
		if h == null or not is_instance_valid(h) or bool(h.get("dead")) or bool(h.get("server_ghost")):
			continue
		if room.has_point(World.world_to_cell((h as Node2D).global_position)):
			murosaur_seen(h)


## Герой hero дошёл до скелета мурозавра. Первый в мире — находка: запись в хронике, весть всем
## в мире и салют над рёбрами-приметой. Каждому герою — рыбки (Balance.MURO_FISH), один раз за
## мир. true — герой здесь впервые.
func murosaur_seen(hero) -> bool:
	if hero == null or not is_instance_valid(hero) or not Net.is_authority():
		return false
	var uid: int = WormPets.uid_of(hero)
	if muro_seen.has(uid):
		return false
	if muro_seen.size() < MURO_SEEN_MAX:
		muro_seen.append(uid)
	var nick: String = Chronicle.clean_text(Chronicle.nick_of(hero), Chronicle.NICK_MAX)
	var first: bool = not muro_found
	if first:
		muro_found = true
		muro_by = nick
		Chronicle.note("muro", nick)
		_muro_salute()
		for h in players:
			if h == hero or h == null or not is_instance_valid(h) or not h.has_method("tell") or bool(h.get("server_ghost")):
				continue
			if nick != "":
				h.tell(Tr.pack("Котик %s нашёл скелет мурозавра — древнего кота-великана! Пещера — под огромными рёбрами, что торчат из земли.",
						[nick]), MURO_COLOR)
			else:
				h.tell("Найден скелет мурозавра — древнего кота-великана! Пещера — под огромными рёбрами, что торчат из земли.",
						MURO_COLOR)
	if hero.has_method("tell"):
		if first:
			hero.tell("Это же скелет мурозавра — древнего кота-великана! Находка твоя: о ней теперь пишет хроника мира.",
					MURO_COLOR)
		elif muro_by != "":
			hero.tell(Tr.pack("Скелет мурозавра — древнего кота-великана! Первым его нашёл котик %s.", [muro_by]), MURO_COLOR)
		else:
			hero.tell("Скелет мурозавра — древнего кота-великана! Его уже находили до тебя.", MURO_COLOR)
	give_fish(hero, Balance.MURO_FISH, "muro_%s_%d" % [fish_run, WormPets.uid_of(hero)], 1, "muro")
	return true


## Салют находки: три ракеты над рёбрами-приметой (их видно с поверхности) и фанфары у скелета —
## у всех в сети.
func _muro_salute() -> void:
	var spot: Vector2 = World.murosaur_spot()
	if not spot.is_finite() or not World.murosaur_mark_at.is_finite():
		return
	var ground: Vector2 = World.murosaur_mark_at + Vector2(0.0, -24.0)
	for k in 3:
		var at: Vector2 = ground + Vector2(float(k - 1) * 40.0, 0.0)
		var look: int = (int(World.world_seed) + k * 5) & 0xFF
		NetPlayers.play_fx(NetCodec.Fx.FIREWORK, at, look)
		if Net.is_host():
			NetPlayers.send_fx(NetCodec.Fx.FIREWORK, at, look)
	Sfx.play_at("fanfare", spot, -6.0, 1.0)
	if Net.is_host():
		NetPlayers.send_sound(spot, "fanfare", -6.0, 1.0)


# ------------------------------------------------- ПОРУЧЕНИЕ ГОРОДА (ADR-028)
## Какое поручение города уже выполнено — «номер мира:смена» (CityBoard.key) — и сколько их
## выполнено в этом мире. Считает хост; клиенту приходят в пакете GLOBAL (CityBoard.net_bits).
var city_board_key: String = ""
var city_board_done: int = 0
## За какое поручение салют уже был (тот же ключ) и сколько ракет осталось пустить.
var city_salute_key: String = ""
var _salute_left: int = 0
var _salute_t: float = 0.0


## Салют над ратушей вечером той смены, в которую город получил, что просил (ADR-028): ракеты
## по одной, веером над дверью. Наград в нём нет — это «спасибо» города, его видят все.
func _tick_city_salute(delta: float) -> void:
	if not Net.is_authority():
		return
	if _salute_left > 0:
		_salute_t -= delta
		if _salute_t <= 0.0:
			_salute_t = CityBoard.SALUTE_GAP
			_salute_left -= 1
			_salute_shot(CityBoard.SALUTE_SHOTS - 1 - _salute_left)
		return
	# Вечер — это ночь той же смены: и после заката, и под утро, пока не рассвело.
	if city_board_key == "" or city_salute_key == city_board_key or not is_night():
		return
	if city_board_key != CityBoard.key() or CityBoard.hall() == null:
		return
	city_salute_key = city_board_key
	_salute_left = CityBoard.SALUTE_SHOTS
	_salute_t = 0.0
	for h in (players if not players.is_empty() else [local_player]):
		if h != null and is_instance_valid(h) and h.has_method("tell") and not bool(h.get("server_ghost")):
			h.tell("Салют над ратушей! Город благодарит за выполненное поручение.", CityBoard.COLOR)


## Одна ракета салюта: рисунок и шипение — у всех в сети.
func _salute_shot(shot: int) -> void:
	var at: Vector2 = CityBoard.salute_point(shot)
	if not at.is_finite():
		_salute_left = 0
		return
	firework(at, (int(World.world_seed) + day_number * 7 + shot * 3) & 0xFF, 0.9 + 0.04 * float(shot % 3))


## Ракета салюта в точке at (хост): видят и слышат все в сети. look — цвет и узор.
func firework(at: Vector2, look: int, pitch: float = 1.0) -> void:
	NetPlayers.play_fx(NetCodec.Fx.FIREWORK, at, look)
	Sfx.play_at("firework_whoosh", at, -6.0, pitch)
	if Net.is_host():
		NetPlayers.send_fx(NetCodec.Fx.FIREWORK, at, look)
		NetPlayers.send_sound(at, "firework_whoosh", -6.0, pitch)


## Большой Мур: один на мир, живёт на лугу у Мурграда. Пропал (новый мир, сценарий
## пересобрал сцену) — появляется снова у дома.
func _tick_giant() -> void:
	if _giant != null and is_instance_valid(_giant) and _giant_seed == World.world_seed:
		return
	if _giant_seed == World.world_seed and _giant == null:
		return   # места для дома в этом мире нет — не искать каждый кадр
	if _giant != null and is_instance_valid(_giant):
		_giant.queue_free()
	_giant = null
	_giant_seed = World.world_seed
	var home: Vector2 = giant_home()
	if not home.is_finite():
		return
	_giant = load("res://scripts/entities/giant_cat.gd").create(home, World.world_seed)
	World.add_world_node(_giant)


## Дом Большого Мура: ровный луг с травой в 75–135 клетках от Мурграда (или от старта),
## подальше от старта, с местом над землёй под великана — сухим: трава на дне моря у берега
## тоже ровная, и на сиде 7331 Мур жил под водой, а погладить его можно было только вплавь.
func giant_home() -> Vector2:
	if World.surface.size() != World.W:
		return Vector2.INF
	var start_x: int = World.world_to_cell(World.spawn_point).x
	var vx: int = World.village_cell.x if World.village_cell.x >= 0 else start_x
	for k in 60:
		for side in [1, -1]:
			var x: int = vx + side * (75 + k)
			if x < 12 or x > World.W - 12 or absi(x - start_x) < 30:
				continue
			var g: int = World.surface[x]
			if World.get_tile(x, g) != IDs.T.GRASS:
				continue
			var ok_spot: bool = true
			for c in range(x - 3, x + 4):
				if absi(World.surface[c] - g) > 1:
					ok_spot = false
					break
				for up in range(1, 4):
					var above: Vector2i = Vector2i(c, World.surface[c] - up)
					if World.is_solid_cell(above) or World.get_tile_v(above) == IDs.T.WATER:
						ok_spot = false
						break
				if not ok_spot:
					break
			if ok_spot:
				return Vector2(float(x * World.TILE) + 8.0, float(g * World.TILE) - 21.5)
	return Vector2.INF


func giant() -> Node2D:
	return _giant if _giant != null and is_instance_valid(_giant) else null


# --- Большой червь: подземный. Появляется, когда герой глубже WORM_DEPTH клеток; один
# на мир; побеждённый — до следующего рассвета не возвращается; все поднялись наверх —
# через 40 с уползает в глубину сам.
var _worm: Node2D = null
var _worm_rest_day: int = -1
var _worm_check_t: float = 0.0
var _worm_alone_t: float = 0.0
## Герой, к которому червь приполз: уползёт — ему слово о приручении (WormPets.introduce).
var _worm_met: Node2D = null
## Попыток появиться (сид точек у каждой свой).
var _worm_tries: int = 0


func worm() -> Node2D:
	return _worm if _worm != null and is_instance_valid(_worm) else null


func worm_defeated() -> void:
	_worm_rest_day = day_number


func _tick_worm() -> void:
	var dt: float = get_process_delta_time()
	_worm_check_t -= dt
	if _worm_check_t > 0.0:
		return
	_worm_check_t = 2.0
	var deep: Node2D = _deep_hero()
	var w: Node2D = worm()
	if w != null:
		if deep == null or deep.global_position.distance_to(w.global_position) > 1400.0:
			_worm_alone_t += 2.0
			if _worm_alone_t > 40.0:
				w.queue_free()
				_worm = null
				# Раньше слово о приручении шло сразу за «рядом червь!» и вытесняло с экрана, чем
				# от него спасаться. Теперь — когда опасность позади.
				if _worm_met != null and is_instance_valid(_worm_met):
					WormPets.introduce(_worm_met)
				_worm_met = null
		else:
			_worm_alone_t = 0.0
		return
	_worm_alone_t = 0.0
	if deep == null or day_number <= _worm_rest_day:
		return
	spawn_worm_near(deep)


## Герой глубже WORM_DEPTH клеток под поверхностью (null — таких нет).
func _deep_hero() -> Node2D:
	var heroes: Array = players if not players.is_empty() else [local_player]
	for h in heroes:
		if h == null or not is_instance_valid(h) or bool(h.get("dead")) or bool(h.get("server_ghost")):
			continue
		var c: Vector2i = World.world_to_cell((h as Node2D).global_position)
		if c.x >= 0 and c.x < World.surface.size() and c.y - int(World.surface[c.x]) > Balance.WORM_DEPTH:
			return h
	return null


## Червь в 15–24 клетках от героя (по горизонтали, ±8 по высоте; не дальше, чем он
## слышит копку — WORM_HEAR_FAR): в своей породе
## (мягкой, у Каменного — и в камне) или в пустоте пещеры у стены. Сначала — в клетках,
## откуда он доползёт до героя (поиск в ширину от героя по проходимым червю клеткам,
## #418): раньше он чаще появлялся в замкнутой пещерке за камнем и до героя не добирался.
## Нет таких — в любой проходимой (шуршит за стеной: копай к нему). Каждая попытка —
## свои точки (_worm_tries): стоишь на месте — всё равно найдёт.
const WORM_SPAWN_NEAR: int = 15
const WORM_SPAWN_FAR: int = 24
const WORM_SPAWN_DY: int = 8


func spawn_worm_near(hero: Node2D, seed: int = -1) -> Node2D:
	if not Net.is_authority() or hero == null:
		return null
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	_worm_tries += 1
	r.seed = seed if seed >= 0 else (World.world_seed ^ 0x574F524D) + day_number * 613 + _worm_tries * 7919
	var script: GDScript = load("res://scripts/entities/giant_worm.gd")
	var st: Dictionary = BiomeStyle.worm(World.biome)
	var hc: Vector2i = World.world_to_cell(hero.global_position)
	# Лучше всего — откуда путь к герою весь в темноте; потом — через свет; потом — где придётся.
	var near: Array[Vector2i] = []
	var past_light: Array[Vector2i] = []
	var any: Array[Vector2i] = []
	var reach: Dictionary = _worm_reach(hc, st, script)
	# Доползёт — и с пласта повыше (шахта ведёт вниз): окно по высоте шире.
	for dx in range(WORM_SPAWN_NEAR, WORM_SPAWN_FAR + 1):
		for side in [-1, 1]:
			for dy in range(-WORM_SPAWN_DY - 4, WORM_SPAWN_DY + 5):
				var c: Vector2i = Vector2i(hc.x + dx * side, hc.y + dy)
				if c.x < 2 or c.x > World.W - 3 or c.y < 2 or c.y > World.H - 3:
					continue
				# Слышит копку героя сразу (WORM_HEAR_FAR): шуршит — и ползёт на шум.
				if Vector2(float(dx), float(dy)).length() * float(World.TILE) > Balance.WORM_HEAR_FAR - 20.0:
					continue
				if reach.has(c):
					(near if reach[c] else past_light).append(c)
				elif absi(dy) <= WORM_SPAWN_DY and script.passable_for(c, st) \
						and script.scary_light(c, st) <= Balance.WORM_LIGHT_FEAR:
					any.append(c)
	var pool: Array[Vector2i] = near if not near.is_empty() else past_light
	if pool.is_empty():
		pool = any
	if pool.is_empty():
		return null
	var at: Vector2i = pool[r.randi() % pool.size()]
	var w = script.create(World.cell_to_world(at), r.randi())
	w.hp = Balance.WORM_HP * (1.0 + Balance.WORM_PARTY_HP * float(_worm_party(hero) - 1))
	World.add_world_node(w)
	_worm = w
	if hero.has_method("tell"):
		# Строку слышит и герой клиента: шаблон и подсказку края переведёт он сам (Tr.pack).
		var side: String = "%s Шуршит справа." if at.x > hc.x else "%s Шуршит слева."   # i18n: таблица
		hero.tell(Tr.pack(side, [Tr.word(String(st.get("tip", "")))]), Color(0.95, 0.85, 1.0))
	_worm_met = hero
	return w


## Герои рядом с hero (он сам тоже), живые: на столько крепче червь (WORM_PARTY_HP).
func _worm_party(hero: Node2D) -> int:
	var n: int = 1
	var heroes: Array = players if not players.is_empty() else [local_player]
	for h in heroes:
		if h == null or h == hero or not is_instance_valid(h) or bool(h.get("dead")) or bool(h.get("server_ghost")):
			continue
		if (h as Node2D).global_position.distance_to(hero.global_position) < Balance.WORM_PARTY_RADIUS:
			n += 1
	return n


## Клетки, откуда червь края st доползёт до героя в клетке hc: поиск в ширину от героя
## по проходимым червю клеткам (passable_for) в окне вокруг него. В освещённой клетке червь
## не появляется (сразу уполз бы). Значение: true — весь путь в темноте, false — только через
## свет: там он пугается и до героя может не дойти.
func _worm_reach(hc: Vector2i, st: Dictionary, script: GDScript) -> Dictionary:
	var seen: Dictionary = {hc: true}
	var out: Dictionary = {}
	var q: Array[Vector2i] = [hc]
	# Где светло (GiantWorm.lit_step) и клетки, куда шаг — через свет: их очередь потом.
	var lit: Dictionary = {}
	var later: Array[Vector2i] = []
	var dark: bool = true
	var head: int = 0
	var span: int = WORM_SPAWN_FAR + 2
	while head < 4000:
		if head >= q.size():
			if later.is_empty():
				break
			dark = false
			for nc in later:
				if not seen.has(nc):
					seen[nc] = true
					q.append(nc)
					if not lit[nc]:
						out[nc] = false
			later.clear()
			continue
		var c: Vector2i = q[head]
		head += 1
		for o: Vector2i in script.ROUTE_DIRS:
			var nc: Vector2i = c + o
			if seen.has(nc) or absi(nc.x - hc.x) > span or absi(nc.y - hc.y) > WORM_SPAWN_DY + 6:
				continue
			if not script.passable_for(nc, st):
				seen[nc] = true
				continue
			if script.lit_step(c, nc, st, lit) and dark:
				later.append(nc)
				continue
			seen[nc] = true
			q.append(nc)
			if not lit[nc]:
				out[nc] = dark
	return out


# --- Набеги диких червей на ящики червя (docs/worms.md, этап 4): правила — в WormRaids,
# здесь только его состояние на забег. Без типа WormRaids: class_name в автозагрузке
# замыкает загрузку сцены (как у котиков-мобов выше).
var _raids: RefCounted = null


func raids() -> RefCounted:
	if _raids == null:
		_raids = (load("res://scripts/world/worm_raids.gd") as GDScript).new()
	return _raids


## Первая ночь удержания: кот выходит из активного ядра.
func _hatch_cat_if_night() -> void:
	if _core_cat_hatched or not is_night() or not core_placed() or not cat_charged():
		return
	_core_cat_hatched = true
	var core = World.machines.get(core_cell)
	if core != null and core.has_method("cat_hatch"):
		core.cat_hatch()
		if cat_state == CatState.IN_CORE:
			cat_hatch_at()
		return
	cat_hatch_at()


## Попытка запустить ядро (E 3 с). Свободная игра — ядро стоит и шесть дуг горят.
## Глава сначала сдаёт детали (relay_req), потом запускает, если набрано всё.
## hero — кто держит E. true — отсчёт пошёл.
func try_finish(hero = null) -> bool:
	if first_flight(): return false
	if in_mission():
		return _try_finish_parts(hero)
	return core_launch()


## Глава «Сигнал» и сеть: вклад деталей, затем запуск. Свободную игру не трогает.
func _try_finish_parts(hero = null) -> bool:
	if not Net.is_authority():
		return false
	if hero == null:
		hero = player
	if hero == null or relay_active:
		return false
	var given: Array = relay_deposit(hero)
	var missing: Array = []
	for id in relay_req.keys():
		var have: int = relay_count(id)
		if have < int(relay_req[id]):
			missing.append(Tr.pack("%s (%d/%d)", [Tr.word(DB.item_name(id)), have, int(relay_req[id])]))
	if not missing.is_empty():
		if not given.is_empty():
			_relay_say(hero, Tr.pack("В ядро сдано: %s", [Tr.join(given)]), RELAY_COLOR, true)
		_relay_say(hero, Tr.pack("Ядру не хватает: %s", [Tr.join(missing)]), Color(1.0, 0.6, 0.4), false)
		return false
	relay_have = {}
	_net_relay_changed()
	relay_active = true
	relay_timer = RELAY_TIME
	_core_cat_hatched = false
	NetCoop.team_notify(Tr.pack("ЯДРО ЗАПУЩЕНО! Держитесь %d секунд.", [int(RELAY_TIME)]), RELAY_COLOR)
	Sfx.play("power", -2.0)
	update_objective()
	return true


## Сколько деталей id уже сдано в ядро.
func relay_count(id: int) -> int:
	return int(relay_have.get(id, 0))


## Вклад деталей из инвентаря героя — то, чего ядру ещё не хватает.
func relay_deposit(hero) -> Array:
	var given: Array = []
	if not Net.is_authority() or hero == null or relay_active:
		return given
	for id in relay_req.keys():
		var n: int = mini(int(relay_req[id]) - relay_count(id), hero.inv.count_of(id))
		if n <= 0:
			continue
		hero.inv.remove_id(id, n)
		relay_have[id] = relay_count(id) + n
		given.append(Tr.pack("%s ×%d", [Tr.word(DB.item_name(id)), n]))   # слово для Tr.pack: переведёт тот, кому скажут
	if not given.is_empty():
		_net_relay_changed()
	return given


## Уведомление вклада: в одиночной — Game.notify. В сети — команде или лично.
func _relay_say(hero, text: String, color: Color, team: bool) -> void:
	if not Net.is_online():
		notify(text, color)
	elif team:
		NetCoop.team_notify(Tr.pack("%s: %s", [String(hero.nick), text]), color)
	else:
		hero._notify(text, color)


## Запуск ядра: нужные дуги, ядро стоит, отсчёт ещё не идёт.
## Свободная игра (ADR-006 § 2, #315): поставленного ядра и шести дуг достаточно.
## Этапы 1–3 карточку ведут, запуск не держат. Глава зовёт ту же функцию после
## своих задач: её ворота — детали, не горелка.
## Иначе — чего не хватает (цвета, в главе — детали). true — отсчёт пошёл.
func core_launch() -> bool:
	if first_flight(): return false
	if not Net.is_authority():   # СЕТЬ (ADR-002): ядро запускает хост
		return false
	if relay_active or not core_placed():
		return false
	if (core_arcs & arc_need()) != arc_need():
		# Не перечень цветов, а следующая дуга и как её зажечь (core_arc_help).
		notify(core_arc_help(), Color(1.0, 0.6, 0.4))
		return false
	relay_active = true
	relay_timer = RELAY_TIME
	_core_cat_hatched = false
	NetCoop.team_notify(Tr.pack("ЯДРО ЗАПУЩЕНО! Держитесь %d секунд.", [int(RELAY_TIME)]), RELAY_COLOR)
	Sfx.play("power", -2.0)
	UI.flash_ring(_core_pos(), Color.WHITE)
	_net_core_changed()
	update_objective()          # этап удержания — сразу, а не через 0.25 с
	return true


## Почему ядро сейчас не запускается. Пусто — ворота открыты (или это не наш случай).
## Белый луч в перечень не входит: свободной игре нужны шесть цветных дуг. Строка — для сверки
## (HUD._beacon_hint смотрит, пусто ли и начинается ли с «Не хватает дуг») и журнала проверок:
## на экран она не идёт.
func core_block_text() -> String:
	if relay_active:
		return "Отсчёт уже идёт"   # i18n: нет — сверка и журнал проверок
	if not core_placed():
		return "Ядро не стоит"   # i18n: нет
	if in_mission():
		var missing: Array = []
		for id in relay_req.keys():
			var have: int = relay_count(id)
			if have < int(relay_req[id]):
				missing.append("%s (%d/%d)" % [DB.item_name(id), have, int(relay_req[id])])
		if not missing.is_empty():
			return "Ядру не хватает: " + ", ".join(missing)   # i18n: нет
		return ""
	if (core_arcs & arc_need()) != arc_need():
		return "Не хватает дуг: " + ", ".join(core_missing_names())   # i18n: нет
	return ""


## Чего не хватает до запуска: горелка, руда или ночь. Пусто — этапы 1–3 сданы. Строка — для
## журнала проверок (cheap_win): на экран она не идёт.
func free_block_text() -> String:
	var parts: Array = []
	if not free_powered():
		parts.append("поставь горелку")   # i18n: нет — журнал проверок
	if not free_mined():
		parts.append("руда %d/%d" % [stats_ore, Balance.FREE_ORE_NEED])   # i18n: нет
	if not free_night_done():
		parts.append("переживи ночь")   # i18n: нет
	if parts.is_empty():
		return ""
	return "Рано запускать: " + ", ".join(parts)   # i18n: нет


## Луч чистого цвета попал в ядро. Бит ставится один раз, дуга не гаснет.
## Белый (маска 7) — не дуга: ясный свет показывает руду, семь цветов он не закрывает.
func core_feed(color: int) -> void:
	if not Net.is_authority():
		return
	var bit: int = _arc_bit(color)
	if bit == 0 or (core_arcs & bit) != 0:
		return
	core_arcs |= bit
	var n: int = core_arc_count()
	# TRANSLATORS: какая дуга ядра зажглась (с прописной: «Красная») и сколько уже горит
	NetCoop.team_notify(Tr.pack("%s дуга зажглась (%d/%d)", [Tr.word(ARC_TITLE[CORE_ARC_COLOR.find(color)]), n,
			arc_need_count()]), Beams.COLOR[color])
	UI.flash_ring(_core_pos(), Beams.COLOR[color])
	_net_core_changed()
	update_objective()


## Бит дуги по маске цвета. 0 — смесь или чужой бит.
## В свободной игре белый не зажигает дугу (#212). В главе «Радуга» — зажигает.
func _arc_bit(color: int) -> int:
	if color == Beams.W and arc_need() == CORE_ARCS_FREE:
		return 0
	var i: int = CORE_ARC_COLOR.find(color)
	if i < 0:
		return 0
	return 1 << i


## Поставили ядро: последнее становится активным. Дуги не трогаем.
func core_note_placed(c: Vector2i) -> void:
	if not Net.is_authority():
		return
	core_cells.erase(c)
	core_cells.append(c)
	core_cell = c
	_net_core_changed()
	update_objective()


## Сняли ядро. Активным становится другое, если есть.
func core_note_removed(c: Vector2i) -> void:
	if not Net.is_authority():
		return
	core_cells.erase(c)
	if core_cell != c:
		return
	core_cell = core_cells[core_cells.size() - 1] if not core_cells.is_empty() else Vector2i(-1, -1)
	_net_core_changed()


## Мировая точка активного ядра (нет ядра — центр лагеря).
func _core_pos() -> Vector2:
	if core_cell.x >= 0:
		return World.cell_to_world(core_cell)
	return World.cell_to_world(World.beacon_cell)


## Куда встаёт герой после смерти: клетка над ядром, если свободна, иначе
## ближайшая свободная. Нет ядра — капсула лагеря.
func respawn_point() -> Vector2:
	if not core_placed():
		return World.safe_spawn()
	var above: Vector2i = core_cell + Vector2i(0, -1)
	if _stand_free(above):
		return _stand_pos(above)
	var best: Vector2i = Vector2i(-1, -1)
	var best_d: int = 1 << 30
	for r in range(1, 8):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var c: Vector2i = core_cell + Vector2i(dx, dy)
				if not _stand_free(c):
					continue
				var d: int = absi(dx) + absi(dy)
				if d < best_d:
					best_d = d
					best = c
		if best.x >= 0:
			break
	if best.x < 0:
		return World.safe_spawn()
	return _stand_pos(best)


## Герой (12×22) помещается в клетке, не в стене и не в постройке.
func _stand_free(c: Vector2i) -> bool:
	if not World.in_bounds(c.x, c.y):
		return false
	if World.machines.has(c):
		return false
	var p: Vector2 = _stand_pos(c)
	return not World.rect_solid(Rect2(p - Player.SIZE * 0.5, Player.SIZE))


func _stand_pos(c: Vector2i) -> Vector2:
	return World.cell_to_world(c) + Vector2(0.0, -4.0)


# ------------------------------------------------- СОХРАНЕНИЕ (#37)
## Поля забега, которые пишет Save (scripts/core/save.gd). Новое поле состояния
## забега — допишите его имя сюда. Питание и браун-аут не пишутся: их пересчитывает
## первая же раскладка после загрузки.
const SAVE_FIELDS: Array[String] = [
	"time_of_day", "day_number", "tasks_total", "tasks_done", "wave",
	"game_time", "relay_active", "relay_timer", "stats_mined", "stats_ore",
	"nights_survived", "stats_crafted",
	"stats_kills", "stats_deaths", "objective_stage",
	"relay_speed",                       # цель и релей (#32)
	"relay_have",                        # вклад деталей (глава и сеть, #94)
	"core_arcs", "core_cell",            # дуги и активное ядро (#175)
	"signal_sent", "signal_sends", "signal_told",   # бесконечная игра (#174), жители о сигнале
	"signal_heard",                      # кто на сигнал уже отзывался (ADR-039, глава 4)
	"base_mark", "base_mark_set", "base_mark_pending", "base_mark_wave",  # метка базы (ADR-006, #315)
	"raid_active", "raid_phase", "raid_number", "raid_target",  # налёт (ADR-006 § 4, #316)
	"raid_reward_id", "raid_remain", "raid_checked", "raid_damage",
	"blueprints",                        # чертежи команды (ADR-005 § 7.1, #169)
	"guide_latch", "raid_note", "guide_fiber", "guide_lit",
	"lock_quest",                        # задание Звездочёта: кодовый замок (docs/logic.md)
	"brew_state",                        # котёл: рецепт края найден, садовница подсказала (ADR-029)
	"light_blooms",                      # цветок света: сколько раскрылось (docs/light-flower.md)
	"handmade",                          # мир нарисован в мастерской (ADR-023): номер его не повторит
	"daily_key", "daily_have", "daily_done",   # задание дня (ADR-023, § 7)
	"kittens_saved", "kitten_key",       # котёнок на крыше (ADR-027)
	"muro_found", "muro_by", "muro_seen",   # скелет мурозавра: найден ли, кем, кому уже дали рыбок (#1263)
	"volcano_seen",                      # кто уже поднимался к вулкану Адского края
	"neighbour_state",                   # Пушок-сосед: первое задание (ADR-012, этап Д3б)
	"city_board_key", "city_board_done", "city_salute_key",   # поручение города (ADR-028)
]


func save_state() -> Dictionary:
	var d: Dictionary = {}
	for f in SAVE_FIELDS:
		d[f] = get(f)
	d["relay_have"] = relay_have.duplicate()
	d["blueprints"] = blueprints.duplicate()
	d["core_cell"] = core_cell
	d["village"] = village.duplicate(true)
	d["flora"] = flora.duplicate()
	d["plants"] = World.plant_specs()
	d["workshop_help"] = not help_hidden or help_borrowed
	d["fish_run"] = fish_run
	d["fish_draws"] = fish_draws.duplicate()
	if offline_friend_map:
		d["offline_friend_map"] = true
	d["creative"] = creative        # мастерская (ADR-011); старый файл — обычная игра
	d["clock_mode"] = clock_mode    # кнопка времени мастерской: часы стоят и после загрузки
	if creative:
		# Редактор карты открыт — его вид берём сейчас; закрыт («пройтись котиком») — каким был.
		var ed: Node = get_tree().get_first_node_in_group("map_editor") if editing else null
		if ed != null:
			editor_state = ed.call("state")
		if not editor_state.is_empty():
			d["editor"] = editor_state.duplicate(true)   # камера, масштаб, быстрый ряд кистей
	d["world_schemes"] = world_schemes.duplicate(true)
	d["world_cards"] = world_cards.duplicate(true)
	d["chronicle"] = Chronicle.to_save()   # хроника мира: в файле и в снимке входа
	# В открытом для друзей мире встреча выключена. Уже спетое имя
	# всё равно оставляем в файле хозяина на случай возврата в одиночную.
	var song := star_song.save_state(light_blooms > 0)
	if not song.is_empty():
		d["star_echo"] = song
	var prologue: Dictionary = knock.save_state()
	if not prologue.is_empty():
		d["knock"] = prologue
	d["muro_seen"] = muro_seen.duplicate()
	d["volcano_seen"] = volcano_seen.duplicate()
	d["workers_waiting"] = workers_waiting.duplicate(true)
	d["farm"] = farm.duplicate(true)
	if fair_rule != NeighborFair.Rule.OPEN:
		d["fair_rule"] = fair_rule
	if not fair.sites.lots.is_empty():
		d["fair_sites"] = fair.sites.lots.duplicate()
	var competition: Dictionary = fair.save_state()
	if not competition.is_empty():
		d["network_fair" if Net.is_host() else "neighbor_fair"] = competition
	if not Net.is_online():
		if rivalry_enabled:
			d["rivalry_pond_enabled"] = true
		var trial: Dictionary = rivalry.save_state()
		if not trial.is_empty():
			d["rivalry_pond"] = trial
		var truce: Dictionary = yard_truce.save_state()
		if not truce.is_empty():
			d["yard_truce_trial"] = truce
	d["waters"] = waters.duplicate(true)
	d["waters_key"] = waters_key
	if rest_used > 0.0:
		d["rest_used"] = rest_used   # только у сервера, который отдыхал без игроков
	return d


## Неизвестные ключи игнорируются, отсутствующие — остаются как есть.
func load_state(d: Dictionary) -> void:
	for f in SAVE_FIELDS:
		if d.has(f):
			set(f, d[f])
	# Файл до котла: рецепт края не найден, садовница ещё не подсказывала.
	brew_state = int(d.get("brew_state", 0)) & (BREW_KNOWN | BREW_HINT)
	# Файл до цветка света: в том мире ещё ни один не раскрылся.
	light_blooms = maxi(0, int(d.get("light_blooms", 0)))
	star_song.load_state(d.get("star_echo"), light_blooms > 0)
	if is_instance_valid(star_echo):
		star_echo.reset()
	# Файл до реплик о сигнале: порадоваться ему жители ещё не успели.
	signal_told = maxi(0, int(d.get("signal_told", 0)))
	# Файл до зова к сигналу: на нём ещё никого не слышали.
	signal_heard = maxi(0, int(d.get("signal_heard", 0)))
	offline_friend_map = bool(d.get("offline_friend_map", false))
	handmade = bool(d.get("handmade", false))   # файл до флага — обычный мир
	if Net.is_host():
		Net.session["handmade"] = handmade   # приветствие гостям (#1532): карта из мастерской
	# У копий старого мира один и тот же ключ, даже до первой перезаписи.
	fish_run = str(d.get("fish_run", "old_%d" % World.world_seed))
	if not fish_run.is_valid_int() and not (fish_run.begins_with("old_") and fish_run.substr(4).is_valid_int()):
		fish_run = "old_%d" % World.world_seed
	dawn_paid.clear()
	dawn_skipped = false
	# Файл до задания дня: задание этого мира ещё не начато.
	daily_key = String(d.get("daily_key", ""))
	daily_have = maxi(0, int(d.get("daily_have", 0)))
	daily_done = bool(d.get("daily_done", false))
	# Файл до котят на крышах: никого ещё не спасали, событие этой смены не разыграно.
	kittens_saved = maxi(0, int(d.get("kittens_saved", 0)))
	kitten_key = String(d.get("kitten_key", ""))
	# Файл до вулкана: к нему ещё никто не поднимался.
	volcano_seen = []
	var climbed = d.get("volcano_seen", [])
	if climbed is Array:
		for uid in climbed:
			if (uid is int or uid is float) and not volcano_seen.has(int(uid)) and volcano_seen.size() < MURO_SEEN_MAX:
				volcano_seen.append(int(uid))
	# Файл до мурозавра: его ещё никто не нашёл, рыбок за него никому не давали.
	muro_found = bool(d.get("muro_found", false))
	muro_by = Chronicle.clean_text(d.get("muro_by", ""), Chronicle.NICK_MAX) if muro_found else ""
	muro_seen = []
	var seen = d.get("muro_seen", [])
	if seen is Array:
		for uid in seen:
			if (uid is int or uid is float) and not muro_seen.has(int(uid)) and muro_seen.size() < MURO_SEEN_MAX:
				muro_seen.append(int(uid))
	# Файл до Пушка-соседа: с ним ещё не знакомы.
	neighbour_state = clampi(int(d.get("neighbour_state", 0)), YardNeighbour.St.ASLEEP, YardNeighbour.St.DONE)
	knock.load_state(d.get("knock"))   # файл до пролога: снизу ещё не стучали
	# Файл до поручений города: ни одного не выполняли. Салют, прерванный загрузкой, не доигрываем.
	city_board_key = String(d.get("city_board_key", ""))
	city_board_done = maxi(0, int(d.get("city_board_done", 0)))
	city_salute_key = String(d.get("city_salute_key", ""))
	_salute_left = 0
	rest_used = maxf(0.0, float(d.get("rest_used", 0.0)))
	# Мастерская: только одиночная игра. Файл мастерской, поднятый сервером, — обычная игра.
	creative = bool(d.get("creative", false)) and not Net.is_online()
	# Часы мастерской: положение кнопки — из файла; время суток уже прочитано выше.
	clock_mode = clampi(int(d.get("clock_mode", Creative.CLOCK_RUN)), 0, Creative.CLOCK_TIMES.size() - 1) \
			if creative else Creative.CLOCK_RUN
	var ed = d.get("editor", {})
	editor_state = (ed as Dictionary).duplicate(true) if creative and ed is Dictionary else {}
	if not d.has("relay_have"):
		relay_have = {}
	relay_have = relay_have.duplicate()
	if d.has("core_cell"):
		core_cell = d["core_cell"]
	# Работники без места: файл до хозяйства — никого.
	workers_waiting = {}
	var waiting = d.get("workers_waiting", {})
	if waiting is Dictionary:
		for uid in waiting:
			var rec = waiting[uid]
			if not (rec is Array) or (rec as Array).is_empty():
				continue
			# Старый файл: одна запись [имя, смена]; новый — очередь таких записей.
			var list: Array = rec if rec[0] is Array else [rec]
			var kept: Array = []
			for one in list:
				if one is Array and (one as Array).size() >= 2:
					var cat: Array = [int(one[0]), int(one[1])]
					if (one as Array).size() > 2 and int(one[2]) > 0:
						cat.append(clampi(int(one[2]), 0, Balance.WORKER_SKILL_PRICE.size()))
					kept.append(cat)
			if not kept.is_empty():
				workers_waiting[int(uid)] = kept
	# Хозяйство с прилавком: файл до прилавка — с нуля.
	farm = {}
	var farms = d.get("farm", {})
	if farms is Dictionary:
		for uid in farms:
			farm[int(uid)] = Farm.clean(farms[uid])
	var local_world: bool = not Net.is_online()
	var trial: Variant = d.get("rivalry_pond") if local_world else null
	var enrolled: Variant = d.get("rivalry_pond_enabled", false)
	rivalry_enabled = local_world and enrolled is bool and bool(enrolled)
	rivalry = FarmRivalry.restore(trial, day_number, rivalry_active())
	fair_rule = NeighborFair.clean_rule(d.get("fair_rule"))
	fair = NeighborFair.new()
	fair.sites.restore(d.get("fair_sites"))
	fair.show_flags(d.get("fair_flags", {}))
	fair.restore(d.get("neighbor_fair" if local_world else "network_fair"))
	yard_truce = YardTruce.new()
	if local_world:
		yard_truce.load_state(d.get("yard_truce_trial"))
	restore_cash(d.get("fish_draws", {}))
	# Рыба в озёрах: файл до рыбалки — озёра заселятся заново (Fishery.ensure).
	waters = Fishery.clean(d.get("waters", []))
	waters_key = String(d.get("waters_key", "")) if d.has("waters") else ""
	# Задания Мурграда: файл до котиков — деревня с нуля.
	village = Village.clean_state(d.get("village", []))
	set_world_schemes(d.get("world_schemes", []))
	set_world_cards(d.get("world_cards", []))
	# Хроника мира: файл до хроники — пустая, счёт соседа считается с этой загрузки.
	Chronicle.from_save(d.get("chronicle", null))
	# Плоды: длина — по растениям мира (файл до растений — всё полное).
	if d.get("plants") is Array:
		World.apply_plant_specs(d["plants"])
	flora = (d.get("flora", []) as Array).duplicate() if d.get("flora") is Array else []
	_flora_t.resize(0)
	# В ранних одиночных записях ярмарки соседи ещё не имели построек.
	# Выбираем место только после восстановления всех прудов и деревьев игрока.
	if local_world and fair.has_members() and not d.has("fair_sites") and fair.available():
		fair.sites.establish()
	core_arcs = int(d.get("core_arcs", core_arcs)) & 0x7F
	# Поле "research" старых сохранений игнорируется: счётчик данных снят (#169).
	if d.has("blueprints"):
		blueprints = PackedStringArray(d["blueprints"])
	else:
		blueprints = PackedStringArray()
	# Старый файл (#175): 1 ядро, 2 дуги, 3 запуск, 4 удержание.
	# Новый: те же четыре шага — это этапы 4–6, перед ними запитать / добыть / ночь.
	# Уже идущий отсчёт не откатываем: игрок его уже заслужил.
	# Свежий файл оба поля пишет, даже нулями: миграция на него не срабатывает.
	if not d.has("nights_survived") and not d.has("stats_ore"):
		if relay_active or objective_stage >= 4:
			objective_stage = OBJECTIVE_STAGES
		elif objective_stage > 0:
			objective_stage = mini(OBJECTIVE_STAGES - 1, objective_stage + 3)
	# Старый этап > 6 сжимается в удержание.
	if objective_stage > OBJECTIVE_STAGES:
		objective_stage = OBJECTIVE_STAGES
	shift_reset()   # итог смены считает с загрузки: счётчики забега пришли из файла
	_rebuild_cores()
	# Требование от N (#139): клиент берёт хостово из снимка входа, хост и одиночная
	# считают сами (не ниже загруженного вклада).
	if Net.is_client():
		if d.get("relay_req") is Dictionary:
			relay_req = (d["relay_req"] as Dictionary).duplicate()
	else:
		relay_req_update()
	# Старый файл метки не знает. Оставить грязное значение нельзя: F9
	# читает мир, который сценарий уже «испортил» текущей меткой.
	if not d.has("base_mark_set"):
		base_mark = Vector2i(-1, -1)
		base_mark_set = false
		base_mark_pending = Vector2i(-1, -1)
		base_mark_wave = Vector2i(-1, -1)
	else:
		base_mark_set = bool(d["base_mark_set"])
		if d.has("base_mark"):
			base_mark = d["base_mark"]
		base_mark_pending = d.get("base_mark_pending", Vector2i(-1, -1))
		base_mark_wave = d.get("base_mark_wave", Vector2i(-1, -1))
	# Старый файл налёта не знает. Грязную фазу с прошлого забега не оставляем.
	if not d.has("raid_phase"):
		raid_active = false
		raid_phase = 0
		raid_number = 0
		raid_target = Vector2i(-1, -1)
		raid_reward_id = 0
		raid_remain = 0.0
		raid_checked = Vector2i(-1, -1)
		raid_damage = ""
	else:
		raid_phase = int(d.get("raid_phase", 0))
		raid_number = int(d.get("raid_number", 0))
		raid_target = d.get("raid_target", Vector2i(-1, -1))
		raid_reward_id = int(d.get("raid_reward_id", 0))
		raid_remain = float(d.get("raid_remain", 0.0))
		raid_checked = d.get("raid_checked", Vector2i(-1, -1))
		raid_damage = String(d.get("raid_damage", ""))
		raid_active = bool(d.get("raid_active", raid_phase == 2))
	guide_latch = int(d.get("guide_latch", 0))
	# В прежних мирах помощь включалась сама. Продолжаем начатую мастерскую,
	# если игрок её не скрыл; новый явный выбор сохраняется даже на первом шаге.
	var started_workshop := guide_latch > 1 and not bool(d.get("help_hidden", false))
	help_hidden = not bool(d.get("workshop_help", started_workshop))
	help_borrowed = false
	raid_note = String(d.get("raid_note", ""))
	guide_fiber = bool(d.get("guide_fiber", false))
	guide_lit = bool(d.get("guide_lit", false))
	_raid_was = raid_active
	set_state(State.PLAYING)
	_apply_blueprint_flag()         # --blueprints=all важнее файла: сценарии так и ждут


# ------------------------------------------------- СЕТЬ (ADR-002)
## Крюки MP-A (#86, § 5.1 правило 1): объявления без логики. Героев по пирам
## заводит MP-D (#89); в одиночной игре списки пусты и ни на что не влияют.
## Игрок вошёл в сессию / вышел из неё (аргумент — Player).
signal player_joined(p)
signal player_left(p)
## Все герои сессии (свой, прокси у хоста, марионетки у клиента).
var players: Array = []

# --- Мир по сети (MP-C, #88; § 4.2.6): часы клиента и глобальный пакет.
## Клиент сам двигает time_of_day той же формулой и подтягивается к хосту, если
## разница больше NET_CLOCK_SNAP цикла (0.5 с). Смена, этап, данные, релей, угроза —
## из глобального пакета хоста (1 Гц и сразу по событию). Питание, цель и релей
## у клиента не считаются (Net.is_authority() в update_objective,
## try_finish и в начале _process).
const NET_CLOCK_SNAP: float = 0.002
## Узел мира по сети (scripts/net/net_world.gd): живёт под Game, без сессии молчит.
var net_world: NetWorld = null
## Котолёт: склад, груз, ракета, перелёт в мир другого биома (scripts/world/voyage.gd).
var voyage: Voyage = null
## Клиент: сколько раз часы подтянуты к хосту.
var net_clock_snaps: int = 0
## Узел машин и предметов по сети (scripts/net/net_machines.gd, MP-E #90).
var net_machines: NetMachines = null


func _enter_tree() -> void:
	# Котолёт (docs/rocket.md): склад, ракета и миры биомов.
	if voyage == null:
		voyage = Voyage.new()
		voyage.name = "Voyage"
		add_child.call_deferred(voyage)
	if net_world == null:
		net_world = NetWorld.new()
		net_world.name = "NetWorld"
		net_world.joined.connect(_on_net_joined)
		add_child.call_deferred(net_world)
	# --- Машины и предметы по сети (MP-E, #90): после NetWorld — в физическом кадре
	# идёт следом за ним (дельты тайлов раньше построек и предметов).
	if net_machines == null:
		net_machines = NetMachines.new()
		net_machines.name = "NetMachines"
		add_child.call_deferred(net_machines)


## Паспорт котика (ADR-009, К6; #1346): сколько штампов поставлено за эту игру — для сценариев.
var passport_stamps: int = 0
## Звёздочки за помощь соседу (ADR-009, К6, § 23): сколько поставлено за эту игру — для сценариев;
## сколько блоков соседу числилось за ником игрока в хронике мира, когда он вошёл (−1 — не в
## мире созвездия): записи до входа могли быть чужими — ник тот же, игрок другой.
var passport_helped: int = 0
var _help_base: int = -1


## Клиент вошёл в мир сервера и получил его снимок: штамп мира в паспорт, если мир — из списка
## «Наших миров» (Passport.arrive). Хост, свой мир и мир без файла штампа не дают.
func _on_net_joined() -> void:
	_help_base = -1
	if not Net.is_client() or not WorldPack.active():
		return
	_help_base = Passport.gifts_of(Chronicle.list, _chronicle_nick())
	var id: String = String(WorldPack.data.get("id", ""))
	var note: String = Passport.arrive(id, WorldList.current()["worlds"], int(Time.get_unix_time_from_system()))
	if note == "":
		return
	passport_stamps += 1
	notify(note, Color(1.0, 0.9, 0.6))
	Sfx.play("fanfare", -6.0)


## Ник этого игрока так, как его пишет хроника мира (имя, что дал хост при входе).
func _chronicle_nick() -> String:
	return Chronicle.clean_text(String(Net.session.get("nick", "")), Chronicle.NICK_MAX)


## Клиент получил хронику мира (NetWorld): за его ником прибавилось блоков, положенных соседу, с тех
## пор как он вошёл, — он помог соседу («задание хранителя», ADR-009 § 9): на штампе этого мира в
## паспорте звёздочка. Мир не из «Наших миров» или звёздочка уже есть — тихо.
func passport_help_check() -> void:
	if not Net.is_client() or not WorldPack.active() or _help_base < 0:
		return
	if Passport.gifts_of(Chronicle.list, _chronicle_nick()) <= _help_base:
		return
	var id: String = String(WorldPack.data.get("id", ""))
	var w: Dictionary = Passport.world_in(WorldList.current()["worlds"], id)
	if w.is_empty() or not Passport.help(id, int(Time.get_unix_time_from_system())):
		return
	passport_helped += 1
	notify(Passport.help_note(String(w.get("title", id))), Color(1.0, 0.9, 0.6))
	Sfx.play("fanfare", -6.0)


## Клиент: только часы забега (и отсчёт релея для HUD между пакетами — победу
## объявляет хост).
func _net_client_process(delta: float) -> void:
	if state != State.PLAYING:
		return
	game_time += delta
	# Смену, ночь и рассвет клиенту приносит пакет хоста (net_apply_global): свои часы только
	# идут. Через advance_clock они шли со всем рассветом — и смену клиент слышал дважды: свои
	# часы пересекают рассвет на полсекунды раньше или позже хоста.
	time_of_day = fposmod(time_of_day + clock_step(time_of_day, delta), 1.0)
	if relay_active and _relay_hold_ok():   # MP-I (#94): без присмотра отсчёт стоит и здесь
		relay_timer = maxf(0.0, relay_timer - delta * relay_speed)
	# Советы своему герою каждый процесс считает сам: дорога к котикам и схема для двора. Раньше гость их не
	# видел, а на выделенном сервере их не видел никто.
	if net_world != null and net_world.is_joined:
		_tick_village_hint()
		SchemeAdvice.tick(delta)


## Хост: глобальное состояние для NetCodec.encode_global (hash кладёт NetWorld).
## Поле city — поручение города (CityBoard.net_bits; до PROTO 108 там была заглушка 0 снятого
## счётчика данных). Чертежи в пакет не кладём — битовая маска ждёт очереди PROTO (эпик #182).
## Дуги и клетка ядра — хвост global (#175, PROTO 15).
func net_global() -> Dictionary:
	return {"time": time_of_day, "day": day_number, "state": state, "city": CityBoard.net_bits(),
			"nights": nights_survived, "skipped": dawn_skipped, "bonus": 0,
			"stage": objective_stage, "relay_active": relay_active, "relay_timer": relay_timer,
			"tasks_done": tasks_done, "tasks_total": tasks_total,
			# бит 1 — сигнал уже отправлен (#174). Счётчик передач — своё поле (PROTO 24).
			# биты 2–7 — налёт: сторона, «грызёт», поломка (Threat.raid_net_bits).
			"threat": (1 if Threat.active else 0) | (2 if signal_sent else 0) | Threat.raid_net_bits(),
			"threat_budget": Threat.budget,
			"brownout": false, "game_time": game_time,
			"core_arcs": core_arcs & CORE_ARCS_FULL, "core_cell": core_cell,
			"signal_sends": signal_sends,
			"base_mark": base_mark if base_mark_set else Vector2i(-1, -1),
			"base_mark_set": base_mark_set,
			"raid_phase": raid_phase, "raid_number": raid_number,
			"raid_target": raid_target, "raid_reward_id": raid_reward_id,
			"raid_remain": raid_remain,
			"daily": DailyTask.net_bits(),   # задание дня — общее, считает хост (ADR-023, § 8)
			"neighbour": neighbour_state}   # Пушок-сосед: первое задание мира (ADR-012, Д3б)


## Клиент: глобальный пакет хоста. Рассвет и этап цели — с теми же уведомлениями,
## что видит хост (тексты — как в _process и _enter_stage). Об этапе сигнала каждый судит
## по своей карточке: пока её ведёт котолёт, строки «Цель N/6» нет и у клиента (signal_leads).
func net_apply_global(d: Dictionary) -> void:
	var t: float = float(d["time"])
	if absf(wrapf(t - time_of_day, -0.5, 0.5)) > NET_CLOCK_SNAP:
		time_of_day = t
		net_clock_snaps += 1
	game_time = float(d["game_time"])
	var day: int = int(d["day"])
	var new_day: bool = day > day_number
	# Номер дня растёт и при гибели. Зачёт ночи и личную выплату подтверждает хост.
	nights_survived = int(d.get("nights", nights_survived))
	dawn_skipped = bool(d.get("skipped", false))
	day_number = day
	if new_day:
		day_started.emit(day)
		_dawn_notes(day)
		shift_summary(int(d.get("bonus", 0)))
	# Поручение города (ADR-028): счёт выполненных и «сегодняшнее выполнено» — после смены.
	CityBoard.net_apply(int(d.get("city", 0)))
	# Задание дня (ADR-023, § 8): номер, общий счёт и «выполнено» — от хоста.
	DailyTask.net_apply(int(d.get("daily", 0)))
	# Пушок-сосед (ADR-012, Д3б): метка над ним у клиента — по заданию мира у хоста.
	neighbour_state = clampi(int(d.get("neighbour", 0)), YardNeighbour.St.ASLEEP, YardNeighbour.St.DONE)
	tasks_total = int(d["tasks_total"])
	if int(d["tasks_done"]) != tasks_done:
		tasks_done = int(d["tasks_done"])
		task_completed.emit(tasks_total, tasks_done)
	if bool(d["relay_active"]) and not relay_active:   # ядро запустили: звук и кольцо, как у хозяина игры
		Sfx.play("power", -2.0)
		UI.flash_ring(_core_pos(), Color.WHITE)
	relay_active = bool(d["relay_active"])
	relay_timer = float(d["relay_timer"])
	if d.has("core_arcs"):
		core_arcs = int(d["core_arcs"]) & CORE_ARCS_FULL
	if d.has("core_cell"):
		core_cell = d["core_cell"]
	var stage: int = int(d["stage"])
	if stage > objective_stage:
		_enter_stage(stage)
	else:
		set_objective_stage(stage)
	var th: int = int(d["threat"])
	Threat.active = (th & 1) != 0
	signal_sent = (th & 2) != 0
	if d.has("signal_sends"):
		signal_sends = int(d["signal_sends"])
	Threat.budget = float(d["threat_budget"])
	if d.has("base_mark_set"):
		base_mark_set = bool(d["base_mark_set"])
		if base_mark_set and d.has("base_mark"):
			base_mark = d["base_mark"]
		elif not base_mark_set:
			base_mark = Vector2i(-1, -1)
	if d.has("raid_phase"):
		raid_phase = int(d["raid_phase"])
		raid_number = int(d.get("raid_number", 0))
		raid_target = d.get("raid_target", Vector2i(-1, -1))
		raid_reward_id = int(d.get("raid_reward_id", 0))
		raid_remain = float(d.get("raid_remain", 0.0))
		raid_active = raid_phase == 2
		_raid_was = raid_active
		Threat.raid_net_apply(th)
	set_state(int(d["state"]))


# --- Кооператив (MP-I, #94; § 4.7): зона удержания релея и вклад деталей по сети.
## Отсчёт релея в сети идёт, пока хотя бы один живой герой на связи
## ближе Balance.MP_RELAY_HOLD_RADIUS_TILES к ядру; иначе стоит (не сбрасывается),
## HUD и уведомление — «Сигнал без присмотра». Только в сети (решение #99): одиночный
## баланс откалиброван. Каждый процесс считает сам по позициям всех героев (у клиента —
## свой и марионетки), поэтому и его отсчёт между глобальными пакетами стоит вместе с хостом.
const RELAY_UNATTENDED_TEXT: String = "Сигнал без присмотра: у ядра никого — отсчёт стоит."   # i18n: таблица — переводит notify


## true — отсчёт релея сейчас идёт (в одиночной — всегда).
func _relay_hold_ok() -> bool:
	if not Net.is_online():
		return true
	var ok: bool = relay_attended()
	if ok == relay_unattended:
		relay_unattended = not ok
		if relay_unattended:
			notify(RELAY_UNATTENDED_TEXT, Color(1.0, 0.55, 0.35))
		else:
			notify("Сигнал снова под присмотром — отсчёт идёт.", RELAY_COLOR)
	return ok


## Есть ли у ядра живой герой на связи.
func relay_attended() -> bool:
	var bp: Vector2 = _core_pos()
	var r: float = Balance.MP_RELAY_HOLD_RADIUS_TILES * float(World.TILE)
	for h in players:
		if is_instance_valid(h) and h.is_inside_tree() and h.net_targetable() \
				and h.global_position.distance_to(bp) < r:
			return true
	return false


## Хост: вклад деталей или требование изменились — кадр RELAY, как до ядра (#139).
func _net_relay_changed() -> void:
	if Net.is_host():
		Net.send_on(0, NetCodec.Msg.COOP, NetCodec.encode_coop_relay(relay_have, relay_req))


## Клиент: вклад и требование с хоста.
func net_apply_relay(have: Dictionary, req: Dictionary) -> void:
	relay_have = have.duplicate()
	if not req.is_empty() and req != relay_req:
		relay_req = req.duplicate()


## Хост: дуги или клетка ядра изменились — кадр CORE (#175).
## Вход не шлёт этот кадр сам: дуги уже в снимке, но кадр до снимка клиент
## отбрасывает. Повтор после входа закрывает окно (#180).
func _net_core_changed() -> void:
	if Net.is_host():
		Net.send_on(0, NetCodec.Msg.COOP, NetCodec.encode_coop_core(core_arcs, core_cell))


## Хост: вошедшему — текущие дуги. Снимок уже их несёт; повтор не врёт.
func net_core_to(peer: int) -> void:
	if not Net.is_host() or peer == 1:
		return
	Net.send(NetCodec.Msg.COOP, NetCodec.encode_coop_core(core_arcs, core_cell), peer)


## Клиент: дуги и клетка активного ядра с хоста. Новая дуга вспыхивает кольцом, как у хозяина игры.
func net_apply_core(arcs: int, cell: Vector2i) -> void:
	var fresh: int = arcs & CORE_ARCS_FULL & ~core_arcs
	core_arcs = arcs & CORE_ARCS_FULL
	core_cell = cell
	for i in CORE_ARC_COLOR.size():
		if (fresh & (1 << i)) != 0:
			UI.flash_ring(_core_pos(), Beams.COLOR[CORE_ARC_COLOR[i]])


# --- Требование релея от N (#139; ADR-002 § 4.7 «Релей вчетвером»).
## Требование = DB.relay_req × (1 + Balance.MP_RELAY_REQ_PER_PLAYER·(N − 1)), по детали —
## до ближайшего целого; N — героев в сессии (Game.players). Пересчитывает хост на входе и
## выходе героя и при загрузке; клиент получает итог в COOP RELAY и в снимке входа. Уже
## сданное в ядро не теряется: требование детали не ниже relay_count(id) — ушёл товарищ, и
## сверх нового требования сданное просто засчитано. При N = 1 — ровно DB.relay_req.

## Множитель требования релея при n героях.
static func relay_req_scale(n: int) -> float:
	return 1.0 + Balance.MP_RELAY_REQ_PER_PLAYER * float(Balance.mp_scale_n(n) - 1)


## Требование при n героях (с учётом уже сданного в ядро).
func relay_req_for(n: int) -> Dictionary:
	var k: float = relay_req_scale(n)
	var out: Dictionary = {}
	for id in DB.relay_req.keys():
		var need: int = int(DB.relay_req[id])
		if n > 1:
			need = roundi(float(need) * k)
		out[id] = maxi(need, relay_count(int(id)))
	return out


## Героев в сессии (в одиночной — 1). «Сервер» выделенного сервера — не герой: с ним
## одинокий игрок на своём сервере платил ядру как двое.
func hero_count() -> int:
	var n: int = 0
	for h in players:
		if is_instance_valid(h) and not bool(h.get("server_ghost")):
			n += 1
	return maxi(n, 1)


## После загрузки: какие ядра реально стоят. Активное из файла, если оно живо.
func _rebuild_cores() -> void:
	core_cells = []
	for c in World.machines.keys():
		var m = World.machines[c]
		if m != null and String(m.kind) == "RainbowCore":
			core_cells.append(c)
	var active = World.machines.get(core_cell)
	if core_cell.x >= 0 and (active == null or String(active.kind) != "RainbowCore"):
		core_cell = core_cells[core_cells.size() - 1] if not core_cells.is_empty() else Vector2i(-1, -1)
	elif core_cell.x < 0 and not core_cells.is_empty():
		core_cell = core_cells[core_cells.size() - 1]


## Хост и одиночная: пересчитать требование по числу героев. Изменилось — клиентам
## (COOP RELAY). Вслух об этом не говорим: ядро зажигают дугами, деталей ему уже не носят ни в свободной
## игре, ни в кампании, — а строка «ядру нужно деталей ×1.25» встречала каждого гостя вместо его имени.
## Кто вошёл, говорит NetCoop. true — требование изменилось.
func relay_req_update() -> bool:
	if Net.is_client():
		return false
	var req: Dictionary = relay_req_for(hero_count())
	if req == relay_req:
		return false
	relay_req = req
	_net_relay_changed()
	return true


func _on_heroes_changed() -> void:
	relay_req_update()
