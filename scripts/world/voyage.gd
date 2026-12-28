class_name Voyage
extends Node
## Котолёт: склад, груз, ракета, «все на борт», отсчёт, полёт и миры биомов
## (docs/rocket.md, этап 1). Узел живёт под Game (Game.voyage) всю жизнь процесса.
##
## Петля: доска склада (StorageBoard) → сундуки в радиусе STORE_RADIUS клеток — склад →
## на доске список груза для выбранного биома (Biomes.cargo) → груз собран → E у доски:
## «Построить котолёт» — груз уходит из сундуков, на ровной площадке рядом встаёт
## котолёт (Rocket) → E у дверцы — кабина (RocketCabin) → когда на борту все живые
## герои, красная кнопка: отсчёт COUNTDOWN с → полёт FLIGHT_TIME с → новый мир биома.
##
## Миры биомов: каждый биом — свой мир и свой файл. Улетая, мир пишется в слот
## «<слот>@<биом>» (park_slot), прилетая — читается оттуда же (там всё, что построили),
## а если там ещё не были — строится заново по сиду биома (Biomes.world_seed). Текущий
## мир всегда лежит в основном слоте (F5, «Продолжить», автосохранение сети). Герой,
## рюкзак, рыбки, чертежи, смена и этап цели летят с героем; постройки остаются в мире.
##
## Сеть (дома, хост — игрок): считает хост. Состояние — кадр ROCKET (var_to_bytes,
## при изменении и раз в STATE_EVERY с); перелёт — кадр TRAVEL {seed, biome}: клиент
## строит мир по сиду и биому и просит снимок, как при входе. Команды клиента
## (сесть/выйти, кнопка, построить, куда летим) — InvOp.VOYAGE.

## Склад — сундуки не дальше стольких клеток от доски.
const STORE_RADIUS: int = 8
## Отсчёт на красной кнопке, с.
const COUNTDOWN: float = 10.0
## Полёт целиком, с; на SWAP_AT с (экран уже весь в звёздах) меняется мир.
const FLIGHT_TIME: float = 6.0
const SWAP_AT: float = 3.0
## Котолёт собирается на площадке за столько секунд (ступени снизу вверх).
const BUILD_TIME: float = 4.0
## Площадку ищем не дальше стольких клеток от доски (или от лагеря после посадки).
const PAD_SEARCH: int = 18
## Над котолётом нужно небо: столько клеток выше носа без блоков.
const SKY_NEED: int = 12
## Пересчёт склада у хоста, с.
const TICK: float = 0.25
## Кадр ROCKET и без изменений — раз в столько секунд: канал мира надёжный, повтор —
## только страховка; новому игроку состояние уходит сразу (peer_joined).
const STATE_EVERY: float = 10.0
## --- Этап 2: крепость, заправка и последняя ночь.
## Заправка бака, с: всё это время к котолёту бегут тени и ниндзя.
const FUEL_TIME: float = 90.0
## Радужное ядро заряжает бак, если стоит не дальше стольких клеток от котолёта.
const CORE_NEAR: int = 16
## Для нового маршрута нужны все дуги свободной игры, для знакомого — три.
const ARCS_ROUTE: int = 3
## Крепость считается в квадрате ±FORT_RADIUS клеток вокруг котолёта.
const FORT_RADIUS: int = 12
## Здоровье котолёта (щит): тени рядом его точат; на нуле заправка стоит.
const ROCKET_HP: float = 100.0
## Тень ближе стольких клеток к котолёту — «у котолёта».
const RAID_NEAR: int = 6
## Карточка держится за врага, пока он не отойдёт дальше на столько клеток: ниндзя ходит по самой
## границе RAID_NEAR, и надпись мигала бы каждые две секунды.
const CHASE_SLACK: int = 5
## Отряд последней ночи приходит волнами: первая сразу, остальные — на этих долях бака, как в главе
## «Первый рейс» (FirstFlight.on_tick). Прогон 23.12.2026: 4 ниндзя и 4 тени разом сбивали котика
## за полминуты, а потом до полного бака врагов не было вовсе.
const RAID_AT: Array[float] = [0.35, 0.72]
const RAID_DPS: float = 4.0     ## урон щиту в секунду от каждой тени рядом
const HP_REGEN: float = 6.0     ## щит отрастает, пока рядом никого
const HP_RESUME: float = 40.0   ## на нуле заправка ждёт, пока щит не отрастёт до стольких
## Уровни крепости: [сила от, имя, ниндзя в отряде, фантомов в отряде].
# i18n: таблица — имя уровня переводит показ (level_name: кабина, fort_text, строка хоста — Tr.word)
const FORT_LEVELS: Array = [
	[0, "Палатка", 4, 4],
	[30, "Деревянный форт", 3, 2],
	[80, "Каменный замок", 2, 1],
	[150, "Хрустальная цитадель", 1, 0],
]
## Блоки, которые строит игрок: из них и считается крепость (только выше земли).
const FORT_TILES: Array[int] = [IDs.T.STONE, IDs.T.SAND, IDs.T.LOG, IDs.T.GLASS, IDs.T.STEEL_WALL,
		IDs.T.ROOM_PANEL, IDs.T.DOOR, IDs.T.DOOR_OPEN, IDs.T.COPPER_BLOCK, IDs.T.IRON_BLOCK,
		IDs.T.CRYSTAL_BLOCK, IDs.T.VENT_GRATE, IDs.T.ICE]
## Клиент: попыток переподключиться к серверу биома (раз в 2 с) — он может подниматься.
const HOP_TRIES: int = 20
## Цель рейса в соседний мир созвездия (Links, ADR-009 § 8): «@<имя мира>». У биомов «@» нет.
const LINK: String = "@"
## Команда клиента «куда летим»: соседний мир — его номер в списке links с этим сдвигом.
const LINK_ARG: int = 100
## Книга миров: в карточке мира — не больше стольких миров, где чего-то ждут.
const BOOK_MAX: int = 4
## Карточка груза: перескочить на другую строку списка, если нынешняя не росла столько секунд игры.
const CARGO_HOLD: float = 8.0
## Дальше стольких клеток до ближнего дерева карточка напоминает о семечке в рюкзаке: срубленная роща
## сама не вернётся, а посаженное дерево вырастает за игровой день (Plant.KINDS[вид].grow).
const FAR_TREE: int = 100
## Столько шагов рецепта карточка разбирает: панель ← слиток ← руда.
const MAKE_DEPTH: int = 2
## Груз в рюкзаке: как часто смотреть, не собрана ли строка списка, с.
const CARGO_LOOK: float = 0.5
## Строка груза лежит в рюкзаке целиком, а груз не растёт столько секунд игры — «Неси груз на склад»
## и вдали от доски. Не глубже CARGO_REMIND_DEEP клеток: спустившегося за рудой не отзывать.
const CARGO_REMIND: float = 60.0
const CARGO_REMIND_DEEP: int = 6
## Поднялся — столько секунд игры подряд наверху, прежде чем снова звать к доске: у входа в пещеру
## глубина скачет с каждым прыжком (запись игры ребёнка 25.12.2026: пятнадцать смен цели за восемь минут).
const CARGO_REMIND_UP: float = 10.0
## Карточка «Неси груз»: сколько предметов назвать в строке под целью.
const CARGO_NAMES: int = 2
## Груз лежит в своём сундуке: вся недостача — карточка ведёт к нему не дальше CARGO_CHEST_FAR клеток, а
## горсть от CARGO_CHEST_PART штук — не дальше CARGO_CHEST_NEAR: из-за трёх камней через весь мир не ходят.
const CARGO_CHEST_FAR: int = 150
const CARGO_CHEST_NEAR: int = 40
const CARGO_CHEST_PART: int = 10
## Сдать груз (put_cargo) можно не дальше стольких px от доски: окно склада закрывается на 90, остальное —
## запас на задержку сети.
const CARGO_REACH: float = 130.0
## Act.CARGO_PUT с этим arg — кнопка своего сундука «Груз на склад»: недостающее уезжает на склад само.
const CARGO_FROM_CHEST: int = 1
## Клиент созвездия: кругов по адресам мира назначения, потом — попыток вернуться туда,
## откуда летел. Мир назначения уже работает (спящий рейса не принимает), ждать нечего.
const LINK_ROUNDS: int = 2
const BACK_TRIES: int = 3
## Котолёт, севший после рейса созвездия, ищет ровное место не дальше стольких клеток от
## лагеря — и ничего не расчищает: чужой мир под себя не роет.
const LINK_PAD_SEARCH: int = 60
## Площадка лагеря — двенадцать клеток в каждую сторону от его середины (World._place_base):
## прилетевший котолёт садится за её краем.
const LINK_PAD_CAMP: int = 14
## Действия InvOp.VOYAGE.
enum Act { NONE, BOARD_ON, BOARD_OFF, LAUNCH, BUILD, TARGET, STOP, HOLD_PUT, HOLD_TAKE, CARGO_PUT }

signal changed
## Перелёт закончен: мир биома готов (сценарии и HUD).
signal arrived(biome: String)

# --- общее для всех миров (летит с героями)
## Биом текущего мира (World.biome то же самое).
var biome: String = Biomes.MEADOW
## Где уже были: туда маршрут проложен — рейс за четверть груза.
var visited: PackedStringArray = PackedStringArray([Biomes.MEADOW])
## Сид стартового мира: от него сиды остальных биомов (Biomes.world_seed) и Первая семёрка (Lore).
## Загрузка и клиент узнают его позже, чем построен мир: таблички мастерских получают клички заново.
var home_seed: int = 0:
	set(v):
		if v == home_seed:
			return
		home_seed = v
		World.rename_ruins()
## Перелётов за игру (журнал, сценарии).
var flights: int = 0
## Подсказка о телескопе уже показана (раз за игру, на втором рассвете).
var intro_done: bool = false

# --- этот мир
## Куда летим ("" — по умолчанию: следующий открытый).
var target: String = ""
## Доска склада, которая считает (−1 — досок нет).
var board_cell: Vector2i = Vector2i(-1, -1)
var cargo_need: Dictionary = {}
var cargo_have: Dictionary = {}
var cargo_ready: bool = false
## Смена, в которую груз уже докупали за рыбки (CargoBuy): одна посылка за смену на мир.
var bought_day: int = -1
## Котолёт: клетка над серединой площадки (низ корпуса — верх этой клетки + 1). −1 — нет.
var rocket_cell: Vector2i = Vector2i(-1, -1)
## Сборка 0..1 (анимация ступеней).
var rocket_build: float = 0.0
## В трюме груз для этого биома ("" — трюм пуст). Груз тратится на каждый рейс:
## прилетел — трюм пуст, для следующего рейса снова склад и груз.
var loaded_for: String = ""
## Отсчёт (−1 — нет) и полёт (−1 — нет), с.
var countdown: float = -1.0
var flight: float = -1.0
## На борту: пир → true (хост и одиночная); у клиента — числа из кадра.
var aboard: Dictionary = {}
var aboard_n: int = 0
var alive_n: int = 1
## Ник того, кого ждём на борт ("" — никого).
var waiting_for: String = ""
## Заданий деревни выполнено в этом мире (открывает следующий биом).
var village_done: int = 0
## Бак 0..1, идёт ли заправка, щит котолёта.
var fuel: float = 0.0
var fueling: bool = false
var rocket_hp: float = ROCKET_HP
## Заправка стоит: щит на нуле или у ядра пропали дуги.
var fuel_paused: bool = false
## Волны отряда, что ещё придут этой ночью: [доля бака, ниндзя, теней] (хост).
var _raid_waves: Array = []
## Сила крепости и её уровень (FORT_LEVELS).
var fort: int = 0
var fort_level: int = 0
## Дуг ядра у котолёта сейчас и сколько надо; ядро достаёт до котолёта.
var arcs_have: int = 0
var arcs_need: int = Game.arc_need_count()
var core_near: bool = false
## Теней у котолёта (хост считает, клиенту — числом).
var raiders_near: int = 0
var _chased: Node2D = null   ## враг, к которому сейчас ведёт карточка
var _fort_t: float = 0.0

var rocket: Rocket = null
var universe: Universe = null
## Созвездие (Links): соседние миры этого сервера — [{id, name, biome, why}], why — почему
## туда сейчас нельзя ("" — можно). Хост читает их карточки (_recount), клиент узнаёт из
## кадра ROCKET. Пусто — созвездия нет.
var links: Array = []
## Котолёт стоит в порту мира (клиент — из кадра ROCKET): бак всегда полон, после рейса
## котолёт остаётся на площадке.
var port: bool = false
## В трюме — оплаченное «обратно» (котолёт сел после рейса созвездия там, где порта нет):
## этот рейс нового «обратно» не даёт.
var free_leg: bool = false
var links_node: Links = null
## Трюм котолёта для груза в соседний мир (ADR-009 § 7, этап К5б): отсеки игроков (WorldHold).
var hold: WorldHold = WorldHold.new()
## Название мира, куда идёт рейс созвездия: для экрана полёта и «Посадка!».
var _link_title: String = ""
## К чему сейчас ведёт карточка «Сейчас» у склада: доска склада или сундук у неё — или сундук и
## копилка начатого хозяйства (FarmGoal), пока склада нет или груз стоит (IDs.I.NONE —
## карточка о другом). Пишут card и _store_item_card, читает store_spent.
var store_step: int = IDs.I.NONE
## Какую строку груза собирает герой за этим экраном (_cargo_pick), когда она росла в последний раз
## (Game.game_time) и сколько каждого груза было при прошлом взгляде — на складе и в рюкзаке.
var _cargo_goal: int = IDs.I.NONE
var _cargo_grew: float = -INF
var _cargo_sum: Dictionary = {}
## Когда в последний раз выросла любая недобранная строка груза (Game.game_time).
var _cargo_moved: float = 0.0
## Когда герой в последний раз был глубоко (_cargo_deep, Game.game_time).
var _cargo_down: float = -INF
## С какой секунды игры стоит карточка «Докупи груз» (CargoBuy.card).
var buy_card_at: float = -INF
## Строки груза, о которых уже сказано «хватит», и список, к которому это относится.
var _cargo_told: Dictionary = {}
var _cargo_list: int = 0
var _cargo_t: float = 0.0
## Клиент: прилетел в соседний мир — на посадке сказать, что это за мир.
var _link_arrived: bool = false
## Клиент: рейс созвездия ждёт снимка мира — {title, came}: что сказать на посадке.
var _arrive: Dictionary = {}
## Клиент: про «рюкзак тут свой» уже сказано (один раз за запуск игры).
var _bag_note_said: bool = false
## Клиент: перелёт во вселенной — переподключение к серверу биома {ip, port, tries, t, to,
## after}: to — биом, куда летим (экран полёта называет его, пока мир ещё прежний); after —
## не рейс, а дорога следом за героем, который живёт в том биоме.
var _hop: Dictionary = {}
## Хост: кто улетел рейсом в другой процесс (вселенная, созвездие) — пир → [где была дверца,
## когда улетел (мс), куда]. Его герой этого мира паркуется у дверцы (park_at_door), остальным
## говорят, куда он летит (flown_to); запись живёт до ухода пира.
var _door_riders: Dictionary = {}
const DOOR_RIDER_MS: int = 30000
var _tick_t: float = 0.0
var _state_t: float = 0.0
var _sent_hash: int = 0
var _swapped: bool = false
## Клиент: прилёт ещё ждёт снимка хоста (полёт не кончается раньше).
var _await_snapshot: bool = false
var _last_cd_sec: int = -1
## Этот полёт начал хост (мы клиент): мир меняет только кадр TRAVEL.
var _client_flight: bool = false
## Клиент: полёт идёт, а кадра TRAVEL ещё нет — новый край хозяин строит сам, и на слабом устройстве это дольше, чем
## летит котолёт. Ждём среди звёзд: раньше друг «садился» в прежнем краю, и связь с хозяином рвалась.
var _awaits_world: bool = false
## Клиент: котолёт улетел без этого котика (вселенная, облёт). Экрана полёта он не видит, о посадке не слышит.
var _left_behind: bool = false
## Клиент: который полёт уже идёт или был (state_dict, "fn") — тот же второй раз не начинаем. И сколько в нём пролетели:
## снимок нового края несёт котолёт из файла и полёт стирает (load_state), а долететь надо (_on_snapshot_after_travel).
## Раньше гость сидел среди звёзд дважды, и второй раз экран звал не туда: «Летим в «Мурград»…» по дороге в «Снег».
var _flight_no: int = -1
var _flown: float = 0.0


func _ready() -> void:
	Net.on(NetCodec.Msg.ROCKET, _on_rocket)
	Net.on(NetCodec.Msg.TRAVEL, _on_travel)
	# Отложенно: в этом же сигнале NetCoop паркует героя вышедшего — ему ещё надо знать, что
	# тот сидел в кабине (park_at_door).
	Net.peer_left.connect(func(id: int, _info: Dictionary) -> void: _forget_rider.call_deferred(id))
	# Новый игрок получает состояние сразу, а не на следующем повторе (STATE_EVERY).
	Net.peer_joined.connect(func(_id: int, _info: Dictionary) -> void: _state_t = 0.0)
	# Связь оборвалась посреди полёта: клиент сам мир не меняет — полёт просто кончается.
	Net.session_ended.connect(func(_reason: String) -> void:
		if _client_flight and _hop.is_empty():
			flight = -1.0
			countdown = -1.0
			_await_snapshot = false
			_client_flight = false
			Net.patient_peers(false))
	Game.day_started.connect(_on_day)
	# Вселенная на своём сервере (этап 4): процесс на биом, перелёт — переподключением.
	universe = Universe.new()
	universe.name = "Universe"
	add_child(universe)
	# Созвездие миров (ADR-009 § 8): отдельные службы миров, перелёт — тем же переподключением.
	links_node = Links.new()
	links_node.name = "Links"
	add_child(links_node)
	Net.session_started.connect(_on_session_started)
	Net.connection_failed.connect(_on_hop_failed)


## Второй рассвет: показать, где посмотреть миры на маршруте.
func _on_day(day: int) -> void:
	if intro_done or day < 2 or not Net.is_authority() or Game.scenario_mode or Game.in_mission():
		return
	intro_done = true
	# В мире с портом цель выбирают на доске порта, и о ней уже сказал сам мир: про телескоп
	# тут говорить нечего — рейсы идут в соседние миры, а не по карте полётов.
	if port_mode():
		return
	_team_say("Куда летит котолёт, покажет Звёздочка: телескоп в обсерватории на небесном островке",
			Color(0.8, 0.85, 1.0))


## Новый забег: всё с нуля (Game.reset_run). Котолёт прошлого мира — прочь.
func reset() -> void:
	reset_world()
	biome = World.biome
	visited = PackedStringArray([biome])
	home_seed = World.world_seed
	flights = 0
	intro_done = false


## Только «этот мир»: перелёт и загрузка ставят своё поверх.
func reset_world() -> void:
	target = ""
	board_cell = Vector2i(-1, -1)
	cargo_need = {}
	cargo_have = {}
	cargo_ready = false
	bought_day = -1
	rocket_cell = Vector2i(-1, -1)
	rocket_build = 0.0
	loaded_for = ""
	countdown = -1.0
	flight = -1.0
	aboard.clear()
	aboard_n = 0
	waiting_for = ""
	village_done = 0
	fuel = 0.0
	fueling = false
	fuel_paused = false
	rocket_hp = ROCKET_HP
	fort = 0
	fort_level = 0
	arcs_have = 0
	core_near = false
	raiders_near = 0
	links = []
	port = false
	free_leg = false
	hold.clear()
	_cargo_goal = IDs.I.NONE
	_cargo_grew = -INF
	_cargo_sum = {}
	_cargo_moved = 0.0
	_cargo_down = -INF
	buy_card_at = -INF
	_cargo_told = {}
	_cargo_list = 0
	_link_title = ""
	_swapped = false
	_await_snapshot = false
	_awaits_world = false
	_left_behind = false
	_sync_rocket_node()
	changed.emit()


# ------------------------------------------------------------------ КАДР

func _process(delta: float) -> void:
	if not _hop.is_empty():
		_tick_hop(delta)
	if Game.player == null or not is_instance_valid(Game.player):
		return
	if rocket_build < 1.0 and rocket_cell.x >= 0:
		rocket_build = minf(1.0, rocket_build + delta / BUILD_TIME)
	_cargo_t -= delta
	if _cargo_t <= 0.0:
		_cargo_t = CARGO_LOOK
		_cargo_cheer()
	if Net.is_authority() and not _client_flight:
		_host_process(delta)
	elif Net.is_client():
		_client_process(delta)


func _host_process(delta: float) -> void:
	_tick_t -= delta
	if _tick_t <= 0.0:
		_tick_t = TICK
		_recount()
	if rocket_cell.x >= 0 and flight < 0.0:
		_fort_t -= delta
		if _fort_t <= 0.0:
			_fort_t = 1.0
			fort = fortress_strength()
			fort_level = level_of(fort)
		_tick_fuel(delta)
	if countdown >= 0.0:
		_count_aboard()
		if (aboard_n < alive_n and not _riders_only()) or aboard_n == 0:
			countdown = -1.0
			_team_say("Отсчёт отменён: кто-то выскочил из котолёта.", Color(1.0, 0.7, 0.4))
		else:
			countdown -= delta
			_beep_second()
			if countdown <= 0.0:
				countdown = -1.0
				_start_flight()
	if flight >= 0.0:
		flight += delta
		_keep_heroes_safe()
		if flight >= SWAP_AT and not _swapped:
			_swapped = true
			if planet_locked():
				pass   # облёт: мир остаётся на месте, котолёт разворачивается над планетой
			elif links_mode():
				_hop_links(target_biome())   # созвездие: экипаж уходит в мир соседней службы
			elif Universe.active() and not Game.first_flight():
				_hop_aboard(target_biome())
			else:
				travel(target_biome())
		if flight >= FLIGHT_TIME:
			flight = -1.0
			_swapped = false
			if planet_locked():
				_lap_done()
			_landed()
	if Net.is_host():
		_state_t -= delta
		var h: int = hash(state_dict())
		if h != _sent_hash or _state_t <= 0.0:
			_sent_hash = h
			_state_t = STATE_EVERY
			Net.send(NetCodec.Msg.ROCKET, NetCodec.encode_rocket(state_dict()))


func _client_process(delta: float) -> void:
	if countdown >= 0.0:
		countdown = maxf(0.0, countdown - delta)
		_beep_second()
	if flight >= 0.0:
		flight += delta
		_flown = flight
		if _awaits_world:
			flight = minf(flight, SWAP_AT - 0.01)   # чуть раньше смены мира: строка ещё называет край, куда летим
		elif flight >= FLIGHT_TIME and not _await_snapshot:
			flight = -1.0
			_landed()


func _beep_second() -> void:
	var s: int = int(ceil(countdown))
	if s != _last_cd_sec:
		_last_cd_sec = s
		if s > 0 and s <= int(COUNTDOWN):
			Sfx.play("power", -10.0, 0.8 + 0.05 * float(int(COUNTDOWN) - s))


# ------------------------------------------------------------------ СКЛАД

## Дверца котолёта рядом (котолёт собран и стоит) — для E «сесть». null — нет.
func rocket_door_near(p: Vector2):
	if rocket == null or not is_instance_valid(rocket) or rocket_build < 1.0 or flight >= 0.0:
		return null
	return rocket if rocket.door_near(p) else null


## Пересчитать склад (хост): доска, список, сколько лежит, готово ли.
func _recount() -> void:
	if Universe.active():
		var r: PackedStringArray = Universe.routes()
		if not r.has(biome):
			r.append(biome)
		visited = r
	# Созвездие: соседние миры — из их карточек (Links читает папку не чаще раза в 2 с).
	links = Links.brief() if Links.active() and not Game.first_flight() else []
	if World.port_cell.x >= 0 and flight < 0.0 and countdown < 0.0:
		ensure_port()   # порт держит хранитель: котолёт на площадке стоит всегда
	port = links_mode() and port_here()
	board_cell = _find_board()
	village_done = _village_done()
	var tb: String = target_biome()
	if tb != target and target != "" and not can_fly_to(target):
		target = ""
	cargo_need = ticket_for(tb)
	cargo_have = {}
	for id in cargo_need:
		cargo_have[id] = 0
	if board_cell.x >= 0:
		for ch in store_chests():
			for s in ch.slots:
				if not s.is_empty() and cargo_have.has(s.id):
					cargo_have[s.id] = int(cargo_have[s.id]) + s.count
	var ready: bool = board_cell.x >= 0 and not cargo_need.is_empty()
	for id in cargo_need:
		if int(cargo_have.get(id, 0)) < int(cargo_need[id]):
			ready = false
	if ready and not cargo_ready and not is_loaded():
		# i18n: таблица — строку переводит получатель (_team_say)
		_team_say("Груз готов! Подойди к доске склада — [E] и «Загрузить котолёт»." if rocket_cell.x >= 0
				else "Груз готов! Подойди к доске склада — [E] и «Построить котолёт».", Color(0.5, 1.0, 0.6))
	cargo_ready = ready
	_count_aboard()
	changed.emit()


## Первая доска склада (по клетке). Прежняя, если ещё стоит, — она и считает. В порту
## созвездия считает доска порта: билет кладут в его сундук, а не на склад игроков.
func _find_board() -> Vector2i:
	if port and World.port_board.x >= 0 and World.machines.get(World.port_board) is StorageBoard:
		return World.port_board
	var prev = World.machines.get(board_cell) if board_cell.x >= 0 else null
	if prev != null and is_instance_valid(prev) and not prev.is_queued_for_deletion() and prev is StorageBoard:
		return board_cell
	var best: Vector2i = Vector2i(-1, -1)
	for c in World.machines:
		var m = World.machines[c]
		if m == null or not is_instance_valid(m) or m.is_queued_for_deletion():
			continue
		if m is StorageBoard:
			if best.x < 0 or c.y * World.W + c.x < best.y * World.W + best.x:
				best = c
	return best


## Сундуки склада: в радиусе STORE_RADIUS клеток от доски. Сундук хозяина, которого нет в мире
## выделенного сервера (NetLapse.away), в склад не идёт: он заперт, и груз из него в котолёт
## не уйдёт — как не взять его лапами. Хозяин вернулся — его сундук снова на складе. Сундук
## соседа по миру (Chest.neighbour) в склад не идёт никогда: это его запас.
func store_chests() -> Array:
	var out: Array = []
	if board_cell.x < 0:
		return out
	for c in World.machines:
		var m = World.machines[c]
		if m == null or not is_instance_valid(m) or m.is_queued_for_deletion() or not (m is Chest):
			continue
		if NetLapse.away(m) or (m as Chest).neighbour() != null:
			continue
		if absi(c.x - board_cell.x) <= STORE_RADIUS and absi(c.y - board_cell.y) <= STORE_RADIUS:
			out.append(m)
	return out


## Котолёт стоит и в трюме груз для выбранной цели. Рейс из порта с пустым билетом
## (keeper.port.ticket: []) грузить нечем — он «загружен» всегда.
func is_loaded() -> bool:
	if rocket_cell.x < 0:
		return false
	var tb: String = target_biome()
	if tb == "":
		return false
	if is_link(tb) and ticket_free():
		return true
	return loaded_for != "" and loaded_for == tb


## Сколько строк списка уже собрано и всего.
func cargo_lines_done() -> int:
	var n: int = 0
	for id in cargo_need:
		if int(cargo_have.get(id, 0)) >= int(cargo_need[id]):
			n += 1
	return n


## Сколько предмета в рюкзаке у героя за этим экраном.
func _in_bag(id: int) -> int:
	var hero = Game.player
	return hero.inv.count_of(id) if hero != null and is_instance_valid(hero) and hero.inv != null else 0


## Груз строки списка — на складе и в рюкзаке вместе.
func _cargo_total(id: int) -> int:
	return int(cargo_have.get(id, 0)) + _in_bag(id)


## Сколько строк списка закрыто, если донести то, что в рюкзаке.
func cargo_lines_covered() -> int:
	var n: int = 0
	for id in cargo_need:
		if _cargo_total(int(id)) >= int(cargo_need[id]):
			n += 1
	return n


## Какой груз собирать дальше (NONE — с рюкзаком хватает всего). Карточка идёт за делом игрока:
## копает камень — считает камень. Нынешняя строка держится, пока растёт: под землёй камень, уголь
## и руда идут вперемешку, и без CARGO_HOLD цель менялась бы с каждой клеткой.
func _cargo_pick() -> int:
	var now: float = Game.game_time
	var sums: Dictionary = {}
	var first: int = IDs.I.NONE
	var other: int = IDs.I.NONE
	var planted: int = IDs.I.NONE   # брёвна: посаженного у склада хватит — ждать, пока вырастет, незачем
	if _cargo_sum.is_empty():
		_cargo_moved = now
	for id in cargo_need:
		var total: int = _cargo_total(int(id))
		sums[id] = total
		if total > int(_cargo_sum.get(id, total)) and int(_cargo_sum[id]) < int(cargo_need[id]):
			_cargo_moved = now
		if total >= int(cargo_need[id]):
			continue
		if int(id) == IDs.I.LOG and total + _growing_logs(board_cell) >= int(cargo_need[id]):
			planted = int(id)
		elif first == IDs.I.NONE:
			first = int(id)
		if total > int(_cargo_sum.get(id, total)):
			if int(id) == _cargo_goal:
				_cargo_grew = now
			else:
				other = int(id)
	_cargo_sum = sums
	if first == IDs.I.NONE:
		first = planted
	var lacking: bool = cargo_need.has(_cargo_goal) and int(sums[_cargo_goal]) < int(cargo_need[_cargo_goal]) \
			and (_cargo_goal != planted or first == planted or now - _cargo_grew < CARGO_HOLD)
	if other != IDs.I.NONE and (not lacking or now - _cargo_grew >= CARGO_HOLD):
		_cargo_goal = other
		_cargo_grew = now
	elif not lacking:
		_cargo_goal = first
		_cargo_grew = -INF
	return _cargo_goal


## Пора ли нести: у склада — если в рюкзаке хватает хоть на одну строку; где угодно — если рюкзак
## полон и в нём есть что сдать.
func _cargo_carry() -> bool:
	var hero = Game.player
	if hero == null or not is_instance_valid(hero) or hero.inv == null:
		return true
	var off: Vector2i = (World.world_to_cell(hero.global_position) - board_cell).abs()
	var near: bool = maxi(off.x, off.y) <= STORE_RADIUS
	var full: bool = hero.inv.is_full()
	if not near and not full:
		return false
	for id in cargo_need:
		var short: int = int(cargo_need[id]) - int(cargo_have.get(id, 0))
		var bag: int = _in_bag(int(id))
		if short > 0 and bag > 0 and (full or bag >= short):
			return true
	return false


## Готовая строка лежит в рюкзаке, а сбор груза встал: позвать к доске и издалека. В игре ребёнка
## 23.12.2026 брёвна (30 из 30) и руда (8 из 8) были собраны, хозяйство стояло далеко от лагеря — «Неси
## груз на склад» показалось на две секунды, готовое ушло на постройки, склад остался 0 из 7.
func _cargo_waits() -> bool:
	if Game.game_time - _cargo_moved < CARGO_REMIND:
		return false
	if _cargo_deep():
		return false
	for id in cargo_need:
		var short: int = int(cargo_need[id]) - int(cargo_have.get(id, 0))
		if short > 0 and _in_bag(int(id)) >= short:
			return true
	return false


## Сколько секунд игры не росла ни одна недобранная строка груза. Под землёй — ноль: спустившегося за рудой
## к доске не зовём.
func _cargo_idle() -> float:
	return 0.0 if _cargo_deep() else Game.game_time - _cargo_moved


## Герой под землёй — или поднялся только что (CARGO_REMIND_UP).
func _cargo_deep() -> bool:
	var here: Vector2i = World.world_to_cell(Game.player.global_position)
	if here.y - World.surface[clampi(here.x, 0, World.W - 1)] > CARGO_REMIND_DEEP:
		_cargo_down = Game.game_time
		return true
	var up: float = Game.game_time - _cargo_down
	return up >= 0.0 and up < CARGO_REMIND_UP


## Что из рюкзака положить на склад: «Уголь ×20, Бревно ×19» — сначала то, чего хватает на всю
## строку. Пусто — нечего.
func _cargo_in_bag() -> String:
	return cargo_words()


## То же для рюкзака и сундуков boxes вместе — что увезёт кнопка «Груз на склад».
func cargo_words(boxes: Array = []) -> String:
	var whole: PackedStringArray = []
	var part: PackedStringArray = []
	for id in cargo_need:
		var short: int = int(cargo_need[id]) - int(cargo_have.get(id, 0))
		var n: int = mini(short, _in_bag(int(id)) + _in_boxes(boxes, int(id)))
		if n > 0:
			(whole if n == short else part).append("%s ×%d" % [Tr.s(DB.item_name(int(id))), n])
	whole.append_array(part)
	return ", ".join(whole.slice(0, CARGO_NAMES))


## Собрана строка груза — сказать сразу, ещё под землёй: раньше об этом узнавали только у доски.
## Каждая строка — один раз на список; что уже было при входе в мир — молча.
func _cargo_cheer() -> void:
	if board_cell.x < 0 or cargo_need.is_empty() or port_mode() or flight >= 0.0 or Game.creative or is_loaded():
		return
	var list: int = hash(cargo_need)
	var fresh: bool = list != _cargo_list
	if fresh:
		_cargo_list = list
		_cargo_told = {}
	for id in cargo_need:
		if _cargo_told.has(id) or _cargo_total(int(id)) < int(cargo_need[id]):
			continue
		_cargo_told[id] = true
		if fresh or int(cargo_have.get(id, 0)) >= int(cargo_need[id]):
			continue   # уже лежит на складе — об этом говорит счёт карточки
		Game.notify(Tr.s("%s — на груз хватит! Собрано %d из %d") % [Tr.s(DB.item_name(int(id))),
				cargo_lines_covered(), cargo_need.size()], Color(0.5, 1.0, 0.6), int(id))
		Sfx.play("pickup", -10.0, 1.3)


## Есть ли что сдать с доски: в рюкзаке у героя за этим экраном лежит то, чего не хватает в списке.
## В порту созвездия нет: билет кладут в сундук порта руками.
func can_put_cargo() -> bool:
	return _cargo_wanted() and _cargo_in_bag() != ""


## Склад стоит и ещё ждёт груз.
func _cargo_wanted() -> bool:
	return board_cell.x >= 0 and not cargo_ready and not port_mode() and not is_loaded()


## Можно ли отправить груз на склад прямо из сундука box: он свой, обычный, без замочка и стоит не на самом
## складе. Ничейный (лагерь, тайники) — не в счёт: его запас общий.
func cargo_source(box: Chest, hero) -> bool:
	if box == null or not is_instance_valid(box) or hero == null or not is_instance_valid(hero) or Game.creative:
		return false
	return _cargo_wanted() and flight < 0.0 and box.owner_uid >= 0 and not box.stash and box.calls_to(hero) \
			and maxi(absi(box.cell.x - board_cell.x), absi(box.cell.y - board_cell.y)) > STORE_RADIUS


## Свои сундуки рядом с героем, из которых кнопка «Груз на склад» берёт груз.
func _cargo_sources(hero) -> Array:
	var out: Array = []
	for c: Vector2i in World.machines:
		var box := World.machines[c] as Chest
		if cargo_source(box, hero) and World.cell_to_world(c).distance_to(hero.global_position) <= CARGO_REACH:
			out.append(box)
	return out


## «Сложить груз» (кнопка в окне склада): недостающее по списку — из рюкзака и быстрого ряда в сундуки
## склада. Раньше груз носили в сундук по стопке: он копится в быстром ряду, а «Сложить всё» его не
## трогает. Берётся ровно столько, сколько не хватает. Итог — строка герою.
## from_chest — кнопка «Груз на склад» в окне своего сундука: груз из сундуков рядом и из рюкзака уезжает
## на склад сам. Игра ребёнка 24.12.2026: хозяйство в ста клетках от доски, 67 камней в сундуке и 60 в
## рюкзаке — а склад за 85 минут так и остался 0 из 7, и в другой край он не улетел ни разу.
func put_cargo(hero, from_chest: bool = false) -> String:
	if not Net.is_authority():
		_send_cmd(Act.CARGO_PUT, CARGO_FROM_CHEST if from_chest else 0)
		return ""
	if hero == null or not is_instance_valid(hero) or hero.dead:
		return ""
	_recount()
	if board_cell.x < 0:
		return "Нужна доска склада."   # i18n: таблица
	if port_mode() or is_loaded() or cargo_ready:
		return ""
	var boxes: Array = _cargo_sources(hero) if from_chest else []
	if from_chest and boxes.is_empty():
		return InvOps.SORT_NO_HOME
	if not from_chest and World.cell_to_world(board_cell).distance_to(hero.global_position) > CARGO_REACH:
		return "Подойди к доске склада."   # i18n: таблица
	var chests: Array = _cargo_chests()
	if chests.is_empty():
		return "Поставь сундуки рядом с доской — это и есть склад."   # i18n: таблица
	var put: Array = []
	var no_room: bool = false
	for id in cargo_need:
		var want: int = mini(int(cargo_need[id]) - int(cargo_have.get(id, 0)),
				hero.inv.count_of(int(id)) + _in_boxes(boxes, int(id)))
		if want <= 0:
			continue
		var moved: int = 0
		for box: Chest in boxes:
			moved += _to_store(box.slots, int(id), want - moved, chests)
		moved += _to_store(hero.inv.slots, int(id), want - moved, chests)
		no_room = no_room or moved < want
		if moved > 0:
			put.append(Tr.pack("%s ×%d", [Tr.word(DB.item_name(int(id))), moved]))
			PlayDiary.act(hero, "cargo", int(id), moved)
	if put.is_empty():
		if no_room:
			return "Сундуки склада полны — поставь ещё один рядом с доской."   # i18n: таблица
		return "В рюкзаке нет груза из списка."   # i18n: таблица
	hero.inv.changed.emit()
	for ch in chests + boxes:
		ch.queue_redraw()
		InvOps.chest_changed(ch)
	Sfx.play("place", -8.0, 1.1)
	_recount()
	if no_room:
		return Tr.pack("Сложено: %s. Больше не влезло — поставь ещё сундук у доски.", [Tr.join(put)])
	return Tr.pack("Сложено на склад: %s. Груз %d/%d.", [Tr.join(put), cargo_lines_done(), cargo_need.size()])


## Куда класть груз: обычные сундуки склада; с замочком хозяина — только если других нет. Ящики заказа
## и запроса — не склад, у них свой счёт.
func _cargo_chests() -> Array:
	var plain: Array = []
	var stashed: Array = []
	for ch in store_chests():
		if ch.kind == "Chest":
			(stashed if ch.stash else plain).append(ch)
	return plain if not plain.is_empty() else stashed


## Переложить n штук предмета из ячеек slots (рюкзака или сундука) по сундукам склада, с последней ячейки:
## быстрый ряд рюкзака — последним. Итог — сколько легло.
func _to_store(slots: Array, id: int, n: int, chests: Array) -> int:
	var left: int = n
	for i in range(slots.size() - 1, -1, -1):
		var s: ItemStack = slots[i]
		if left <= 0:
			break
		if s == null or s.id != id:
			continue
		var part: int = mini(s.count, left)
		var rest: int = part
		for ch in chests:
			rest = Inventory.stack_into(ch.slots, id, rest, 0, -1, s.dna)
		s.take(part - rest)
		left -= part - rest
		if rest > 0:
			break   # места нет ни в одном сундуке
	return n - left


## Доля собранного груза 0..1 (по штукам, каждая строка не больше своей нормы).
func cargo_fraction() -> float:
	var need: int = 0
	var have: int = 0
	for id in cargo_need:
		need += int(cargo_need[id])
		have += mini(int(cargo_have.get(id, 0)), int(cargo_need[id]))
	return float(have) / float(need) if need > 0 else 0.0


func _village_done() -> int:
	var n: int = 0
	for e in Game.village:
		if e is Array and e.size() >= 1:
			n += int(e[0])
	return n


# ------------------------------------------------------------------ КУДА ЛЕТИМ

## Сервер одного края — обычный выделенный сервер без вселенной. Игра на нём — общее дело
## в своём краю: котолёт строят всей толпой, но летает он только над своей планетой
## (облёт): мир, базы и те, кто остался на земле, никуда не деваются. Клиент узнаёт об
## этом из кадра ROCKET.
var lap_only: bool = false


func planet_locked() -> bool:
	if Net.is_client():
		return lap_only
	return Net.dedicated and not Universe.active() and not links_mode() and not Game.first_flight()


# --- созвездие миров (Links, ADR-009 § 8)

## Сервер стоит в созвездии и соседи есть: котолёт летает в их миры, а не вокруг планеты.
## Соседей нет (их службы ещё не поднимались) — сервер живёт как раньше, одним краем.
func links_mode() -> bool:
	return not links.is_empty() and not Game.first_flight()


static func is_link(t: String) -> bool:
	return t.begins_with(LINK)


## Сосед по цели «@имя» ({} — такого нет).
func link_of(t: String) -> Dictionary:
	if is_link(t):
		for l in links:
			if String(l.get("id", "")) == t.substr(LINK.length()):
				return l
	return {}


## Как цель называется на доске, в кабине и на экране полёта: мир соседа или биом.
func dest_name(t: String) -> String:
	if is_link(t):
		return String(link_of(t).get("name", t.substr(LINK.length())))
	return Biomes.name_of(t)


## Имя цели на языке игрока: край и наш мир созвездия — из каталога, чужой мир — как его
## назвал хозяин (WorldPack.shown).
func dest_shown(t: String) -> String:
	return Tr.s(dest_name(t))


## То же для строки другому (Tr.pack): имя переведёт получатель.
func dest_word(t: String) -> String:
	return Tr.word(dest_name(t))


## Биом цели: у соседнего мира — из его карточки.
func dest_biome(t: String) -> String:
	return String(link_of(t).get("biome", Biomes.MEADOW)) if is_link(t) else t


## Почему в соседний мир сейчас нет рейса ("" — есть): «спит», «обновляется», «мест нет».
func link_block(t: String) -> String:
	return String(link_of(t).get("why", ""))


## Котолёт стоит на площадке порта этого мира (keeper.port файла мира).
func port_here() -> bool:
	return World.port_cell.x >= 0 and rocket_cell == World.port_cell


## Порт работает: мир в созвездии и котолёт на площадке. Бак всегда полон, после рейса
## котолёт остаётся, цена рейса — билет порта.
func port_mode() -> bool:
	if Net.is_client():
		return port
	return links_mode() and port_here()


## У мира есть порт — котолёт на нём стоит всегда (хост, из _recount — когда мир уже живой):
## новый мир, мир из сохранения без котолёта, порт дописали в файл мира позже, котолёт улетел
## с экипажем. В созвездии сюда же возвращается котолёт, который стоял не на площадке.
func ensure_port() -> void:
	if not Net.is_authority() or World.port_cell.x < 0 or flight >= 0.0 or Game.first_flight():
		return
	if rocket_cell == World.port_cell or (rocket_cell.x >= 0 and not links_mode()):
		return
	rocket_cell = World.port_cell
	rocket_build = 1.0
	_sync_rocket_node()


## Билет порта из файла мира: {предмет: сколько}; null — в файле не задан.
func _port_ticket():
	var t = WorldPack.port().get("ticket")
	if not (t is Array):
		return null
	var out: Dictionary = {}
	for e in t:
		out[int(e[0])] = int(out.get(int(e[0]), 0)) + int(e[1])
	return out


## Груз для рейса к цели t. Биом — как раньше: в первый раз полный список, в открытый —
## четверть. Соседний мир созвездия — билет: в порту тот, что записан в файле мира, иначе
## четверть обычного груза для биома того мира (как рейс в открытый биом).
func ticket_for(t: String) -> Dictionary:
	if t == "":
		return {}
	if not is_link(t):
		return Biomes.cargo(t, visited.has(t))
	if port_mode():
		var own = _port_ticket()
		if own != null:
			return own
	return Biomes.cargo(dest_biome(t), true, biome)


## Рейс из порта даром: в файле мира билет задан пустым списком.
func ticket_free() -> bool:
	if not port_mode():
		return false
	var own = _port_ticket()
	return own != null and (own as Dictionary).is_empty()


## Можно ли лететь в биом b: не сюда же; уже были — маршрут открыт; следующий по
## цепочке — первый (Снег) всегда, дальше — после TASKS_TO_OPEN заданий деревни здесь.
## На сервере одного края — только облёт своей планеты. В созвездии цели — соседние миры.
func can_fly_to(b: String) -> bool:
	if planet_locked():
		return b == biome
	if links_mode():
		return not link_of(b).is_empty()
	if b == biome or not Biomes.is_known(b):
		return false
	if visited.has(b):
		return true
	if Biomes.next_of(_frontier()) != b:
		return false
	return Biomes.index_of(b) <= 1 or village_done >= Biomes.TASKS_TO_OPEN


## Почему в биом b пока нельзя ("" — можно). Строка для Tr.shown: её показывает телескоп, и она же
## едет герою клиента внутри ответа pick_target — слова переводит тот, кто читает.
func locked_reason(b: String) -> String:
	if planet_locked():
		return "" if b == biome else Tr.word("этот сервер живёт в одном краю — котолёт летает над своей планетой")
	if links_mode():
		return "" if can_fly_to(b) else Tr.pack("отсюда котолёт летает в соседние миры: %s", [links_text()])
	if b == biome:
		return Tr.word("мы здесь")
	if can_fly_to(b):
		return ""
	if Biomes.next_of(_frontier()) == b:
		return Tr.pack("помоги котикам этого края: заданий %d/%d", [mini(village_done, Biomes.TASKS_TO_OPEN),
				Biomes.TASKS_TO_OPEN])
	return Tr.word("сначала открой края по порядку")


## Самый дальний открытый биом по цепочке.
func _frontier() -> String:
	var best: String = Biomes.MEADOW
	for b in visited:
		if Biomes.index_of(b) > Biomes.index_of(best):
			best = b
	return best


## Соседние миры строкой: «Космосклон», «Поляна Попрыгуна».
func links_text() -> String:
	var parts: PackedStringArray = PackedStringArray()
	for l in links:
		parts.append(Tr.quote(Tr.s(String(l.get("name", l.get("id", "?"))))))
	return ", ".join(parts)


## Цель, куда сейчас собираем груз: биом или соседний мир созвездия («@имя»).
func target_biome() -> String:
	if Game.first_flight(): return Biomes.SNOW if biome == Biomes.MEADOW else ""
	if planet_locked():
		return biome
	if links_mode():
		return target if can_fly_to(target) else LINK + String(links[0].get("id", ""))
	if target != "" and can_fly_to(target):
		return target
	var nxt: String = Biomes.next_of(_frontier())
	if nxt != "" and can_fly_to(nxt):
		return nxt
	for b in Biomes.ORDER:
		if can_fly_to(b):
			return b
	return ""


## Сменить цель (стрелки на доске и карта в кабине). Клиент — командой хосту.
func pick_target(_hero, b: String) -> String:
	if not Net.is_authority():
		_send_cmd(Act.TARGET, _target_arg(b))
		return ""
	if not can_fly_to(b):
		return Tr.pack("Туда пока нельзя: %s.", [locked_reason(b)])
	if countdown >= 0.0 or flight >= 0.0:
		return "Отсчёт уже идёт!"   # i18n: таблица
	target = b
	_recount()
	if planet_locked():
		return Tr.pack("Облёт планеты! Груз: %s.", [cargo_pack()])
	if is_link(b):
		var why: String = link_block(b)
		# TRANSLATORS: в конце строки «Летим в мир…» — почему рейса нет: «спит», «обновляется», «мест нет»
		var late: String = Tr.pack(" Сейчас он %s — рейса пока нет.", [Tr.word(why)]) if why != "" else ""
		if cargo_need.is_empty():
			return Tr.pack("Летим в мир «%s»! Билет не нужен.%s", [dest_word(b), late])
		return Tr.pack("Летим в мир «%s»! Билет: %s.%s", [dest_word(b), cargo_pack(), late])
	return Tr.pack("Летим в «%s»! Груз: %s.", [dest_word(b), cargo_pack()])


## Номер цели для команды клиента: биом — его место в цепочке, соседний мир — место в
## списке links со сдвигом LINK_ARG.
func _target_arg(b: String) -> int:
	if is_link(b):
		for i in links.size():
			if String(links[i].get("id", "")) == b.substr(LINK.length()):
				return LINK_ARG + i
		return LINK_ARG
	return maxi(0, Biomes.index_of(b))


## Следующий открытый биом по кругу (стрелка ▶) или предыдущий (◀). В созвездии — миры
## соседей.
func cycle_target(step: int) -> String:
	var open: Array = []
	if links_mode():
		for l in links:
			open.append(LINK + String(l.get("id", "")))
	else:
		for b in Biomes.ORDER:
			if can_fly_to(b):
				open.append(b)
	if open.is_empty():
		return ""
	var i: int = open.find(target_biome())
	return String(open[posmod(i + step, open.size())])


## Груз строкой на языке игрока: «брёвна 12/30, камень 80/80…».
func cargo_text() -> String:
	var parts: PackedStringArray = PackedStringArray()
	for id in cargo_need:
		parts.append("%s %d/%d" % [Tr.lower(Tr.s(DB.item_name(int(id)))), mini(int(cargo_have.get(id, 0)),
				int(cargo_need[id])), int(cargo_need[id])])
	return ", ".join(parts)


## То же для строки другому (Tr.pack): ответ хоста герою клиента — названия переведёт он сам.
func cargo_pack() -> String:
	var parts: Array = []
	for id in cargo_need:
		parts.append(Tr.pack("%s %d/%d", [Tr.word(DB.item_name(int(id)), true), mini(int(cargo_have.get(id, 0)),
				int(cargo_need[id])), int(cargo_need[id])]))
	return Tr.join(parts)


# ------------------------------------------------------------------ КОТОЛЁТ

## «Построить котолёт» (E у доски, кнопка в окне склада). Итог — строка герою.
func build_rocket(_hero) -> String:
	if not Net.is_authority():
		_send_cmd(Act.BUILD, 0)
		return ""
	_recount()
	if is_loaded():
		return "Котолёт загружен — садись в него!"   # i18n: таблица
	if board_cell.x < 0:
		return "Нужна доска склада."   # i18n: таблица
	if target_biome() == "":
		return "Сначала открой маршрут в другой край."   # i18n: таблица
	if not cargo_ready:
		return Tr.pack("Груза не хватает: %s.", [cargo_pack()])
	if rocket_cell.x >= 0:
		_take_cargo()
		loaded_for = target_biome()
		free_leg = false
		cargo_ready = false
		_recount()
		if planet_locked():
			_team_say("Груз в трюме котолёта! Впереди облёт планеты.", Color(1.0, 0.85, 0.4))
		elif port_mode():
			_team_say(Tr.pack("Билет в трюме! Котолёт летит в мир «%s»: садитесь в кабину — и красная кнопка.",
					[dest_word(loaded_for)]), Color(1.0, 0.85, 0.4))
		else:
			_team_say(Tr.pack("Груз в трюме котолёта! Летим в «%s».", [dest_word(loaded_for)]), Color(1.0, 0.85, 0.4))
		Sfx.play("power", -6.0, 1.1)
		return ""
	var pad: Vector2i = find_pad(board_cell)
	if pad.x < 0:
		return "Нужна ровная площадка рядом со складом: 3 клетки земли и небо над ними."   # i18n: таблица
	_take_cargo()
	rocket_cell = pad
	rocket_build = 0.0
	loaded_for = target_biome()
	free_leg = false
	cargo_ready = false
	_sync_rocket_node()
	_recount()
	_team_say("Котолёт собран! Для заправки зажги дуги Радужного ядра рядом с ним.",
			Color(1.0, 0.85, 0.4))
	Sfx.play("power", -4.0, 0.9)
	return ""


## Груз уходит из сундуков склада (по списку, сундук за сундуком).
func _take_cargo() -> void:
	var left: Dictionary = cargo_need.duplicate()
	for ch in store_chests():
		for s in ch.slots:
			if s.is_empty() or int(left.get(s.id, 0)) <= 0:
				continue
			var k: int = mini(s.count, int(left[s.id]))
			left[s.id] = int(left[s.id]) - k
			s.take(k)
		ch.queue_redraw()


## Ровная площадка под котолёт рядом с from: 3 клетки твёрдой земли в ряд, над ними
## воздух на высоту котолёта, без построек и тайлов. Клетка — над серединой площадки.
func find_pad(from: Vector2i) -> Vector2i:
	for r in range(2, PAD_SEARCH + 1):
		for sgn in [1, -1]:
			var x: int = from.x + r * sgn
			var c: Vector2i = _pad_at_column(x, from.y)
			if c.x >= 0:
				return c
	return Vector2i(-1, -1)


func _pad_at_column(x: int, near_y: int) -> Vector2i:
	if x < 3 or x > World.W - 4:
		return Vector2i(-1, -1)
	# Земля в столбце x: первая твёрдая клетка вниз от near_y − 10.
	var y0: int = clampi(near_y - 10, 2, World.H - 3)
	for y in range(y0, mini(near_y + 12, World.H - 2)):
		if not World.is_solid_cell(Vector2i(x, y)):
			continue
		if World.is_solid_cell(Vector2i(x, y - 1)):
			continue
		for dx in [-1, 0, 1]:
			if not World.is_solid_cell(Vector2i(x + dx, y)):
				return Vector2i(-1, -1)
			# Высота котолёта и небо над носом (иначе кнопка скажет «нужно небо»).
			for dy in range(1, Rocket.H_TILES + SKY_NEED + 1):
				var c: Vector2i = Vector2i(x + dx, y - dy)
				if c.y < 0:
					break
				var t: int = World.get_tile_v(c)
				# Над носом листва и гирлянды кроны Большого дерева — не помеха (_sky_tile).
				if (t != IDs.T.AIR and not (dy > Rocket.H_TILES and _sky_tile(t))) or World.machines.has(c):
					return Vector2i(-1, -1)
		return Vector2i(x, y - 1)
	return Vector2i(-1, -1)


## Сквозь такой тайл котолёт взлетает: вода, листва и гирлянды. Лагерь стоит под кроной
## Большого дерева (ADR-012) — без этого котолёту у лагеря не нашлось бы неба.
func _sky_tile(t: int) -> bool:
	return t == IDs.T.AIR or t == IDs.T.WATER or t == IDs.T.FOLIAGE or t == IDs.T.GARLAND


## Небо над котолётом: SKY_NEED клеток выше носа пусто (или до верха мира). Листва не в счёт.
func sky_clear() -> bool:
	if rocket_cell.x < 0:
		return false
	# Ряды над носом: котолёт занимает rocket_cell.y − H_TILES + 1 … rocket_cell.y.
	var top: int = rocket_cell.y - Rocket.H_TILES
	for dx in [-1, 0, 1]:
		for y in range(maxi(0, top - SKY_NEED + 1), top + 1):
			if not _sky_tile(World.get_tile(rocket_cell.x + dx, y)):
				return false
	return true


func _sync_rocket_node() -> void:
	if rocket_cell.x < 0:
		if rocket != null and is_instance_valid(rocket):
			# Пока очередь удаления ждёт конца кадра, старый корпус уже не должен
			# проверять грунт и записывать своё положение в состояние нового мира.
			rocket.set_process(false)
			rocket.queue_free()
		rocket = null
		return
	if rocket == null or not is_instance_valid(rocket) or rocket.is_queued_for_deletion():
		rocket = Rocket.new()
		rocket.voyage = self
		World.add_world_node(rocket)
	rocket.place(rocket_cell)


# ------------------------------------------------------------------ НА БОРТ И КНОПКА

## Герой сел в кабину или вышел (Player._enter_house / _leave_house). Клиент — командой.
func set_aboard(hero, on: bool) -> void:
	if hero == null or not is_instance_valid(hero):
		return
	if not Net.is_authority():
		if hero == Game.player:
			_send_cmd(Act.BOARD_ON if on else Act.BOARD_OFF, 0)
		return
	var id: int = int(hero.peer_id) if int(hero.peer_id) > 0 else 1
	if on:
		aboard[id] = true
	else:
		aboard.erase(id)
	_count_aboard()
	changed.emit()


func _forget_rider(id: int) -> void:
	aboard.erase(id)
	_door_riders.erase(id)


## Хост: куда летит тот, кто сейчас уходит из этого мира рейсом. "" — он просто выходит из игры.
func flown_to(id: int) -> String:
	var flew = _door_riders.get(id)
	return String(flew[2]) if flew is Array and Time.get_ticks_msec() - int(flew[1]) < DOOR_RIDER_MS else ""


## Хост: запись героя, которого паркуют или пишут в файл, пока он в кабине котолёта. У кабины
## своя карта: её клетки в мире — это земля, вода и камень справа от котолёта. Герой, который
## вышел из игры в кресле (или улетел рейсом в мир соседа, а его герой остался тут), вернётся
## к дверце, а не в озеро за котолётом.
func park_at_door(p, entry: Dictionary) -> void:
	if p == null or not is_instance_valid(p):
		return
	var id: int = int(p.peer_id) if int(p.peer_id) > 0 else 1
	var at = null
	var flew = _door_riders.get(id)
	# Запись о рейсе годится, пока клиент уходит на другой сервер; не ушёл — она устарела.
	if flew is Array and Time.get_ticks_msec() - int(flew[1]) < DOOR_RIDER_MS:
		at = flew[0]
	if at == null and aboard.has(id) and rocket != null and is_instance_valid(rocket):
		at = rocket.door_pos() + Vector2(0.0, 4.0)
	var st = entry.get("state")
	if at == null or not (st is Dictionary):
		return
	st["pos"] = at
	st["vel"] = Vector2.ZERO


## Кого ждём на борт, когда у героя нет ника: слово каталога (едет в кадре ROCKET, переводит показ).
const WAIT_ANON: String = "друга"   # i18n: таблица


## Кого ждём — на языке игрока: ник как есть, безымянного — словом каталога.
func waiting_shown() -> String:
	return Tr.s(waiting_for) if waiting_for == WAIT_ANON else waiting_for


## То же для строки другому (Tr.pack).
func _waiting_word() -> String:
	return Tr.word(waiting_for) if waiting_for == WAIT_ANON else waiting_for


## Сколько живых героев и сколько из них на борту; кого ждём.
func _count_aboard() -> void:
	if not Net.is_authority():
		return
	var alive: int = 0
	var on: int = 0
	waiting_for = ""
	for p in Game.players:
		if p == null or not is_instance_valid(p) or bool(p.get("server_ghost")) or bool(p.dead):
			continue
		alive += 1
		var id: int = int(p.peer_id) if int(p.peer_id) > 0 else 1
		if aboard.has(id):
			on += 1
		elif waiting_for == "":
			waiting_for = String(p.nick) if String(p.nick) != "" else WAIT_ANON
	alive_n = maxi(alive, 1)
	aboard_n = on


## Почему кнопка не стартует ("" — можно лететь). Без побочных эффектов: и для подсказки.
## Строка для Tr.shown: подсказку кабины переводит показ, а ответ кнопки хост шлёт и герою
## клиента — шаблон и слова тот переведёт сам.
func launch_block() -> String:
	if Game.first_flight() and (Game.mission.id != "post_launch" or Game.mission.stage != 3):
		return "Экипаж готовит площадку к рейсу."   # i18n: таблица
	if flight >= 0.0:
		return "Летим!"   # i18n: таблица
	if rocket_cell.x < 0 or rocket_build < 1.0:
		return "Котолёт ещё собирается…"   # i18n: таблица
	if target_biome() == "":
		return "Лететь пока некуда."   # i18n: таблица
	if not sky_clear():
		return "Над котолётом нужно небо! Убери блоки над носом."   # i18n: таблица
	if is_link(target_biome()) and link_block(target_biome()) != "":
		# TRANSLATORS: мир соседа и почему рейса нет: «спит», «обновляется», «мест нет»
		return Tr.pack("Мир «%s» сейчас %s — рейса пока нет.", [dest_word(target_biome()), Tr.word(link_block(target_biome()))])
	if not is_loaded():
		if planet_locked():
			return "Трюм пуст! Собери груз для облёта на складе и загрузи котолёт у доски."   # i18n: таблица
		if is_link(target_biome()):
			return Tr.pack("Нужен билет до мира «%s»: положи его в сундук у доски склада и загрузи котолёт.",
					[dest_word(target_biome())])
		return Tr.pack("Трюм пуст! Собери груз для «%s» на складе и загрузи котолёт у доски.", [dest_word(target_biome())])
	if fuel < 1.0 and not port_mode():
		if fueling:
			return Tr.pack("Бак заправляется: %d%%. Защищай котолёт!", [int(fuel * 100.0)])
		return Tr.pack("Бак пуст! Поставь Радужное ядро рядом с котолётом и зажги дуг: %d/%d.", [arcs_have, arcs_need])
	if _riders_only():
		# На своём сервере улетают те, кто сел; остальные остаются в этом биоме.
		if aboard_n > 0:
			return ""
		if planet_locked():
			return "Садитесь в кабину — полетят те, кто на борту."   # i18n: таблица
		return "Садитесь в кабину — улетят те, кто на борту."   # i18n: таблица
	if aboard_n < alive_n:
		return Tr.pack("На борту %d из %d — ждём: %s.", [aboard_n, alive_n, _waiting_word()])
	return ""


## Трюм котолёта работает (ящик «Трюм» в кабине, WorldHold): котолёт летает в соседние миры
## созвездия. Клиент знает это из кадра ROCKET (соседи).
func hold_on() -> bool:
	return links_mode()


## Ящик «Трюм» в кабине (RocketCabin): с вещью в лапе — положить её стопку, с пустой лапой —
## забрать всё. Итог — строка герою ("" — команда ушла хосту, ответ придёт уведомлением).
func hold_use(hero) -> String:
	if hero == null or not is_instance_valid(hero):
		return ""
	if not hold_on():
		return "Трюм возит груз в другие миры — рейсов туда отсюда нет."   # i18n: таблица
	var put: bool = not hero.inv.selected_stack().is_empty()
	if not Net.is_authority():
		_send_cmd(Act.HOLD_PUT if put else Act.HOLD_TAKE, int(hero.inv.selected))
		return ""
	return _hold_do(hero, put, int(hero.inv.selected))


## Хост: положить стопку из ячейки slot или забрать всё — только герою в кабине.
func _hold_do(hero, put: bool, slot: int) -> String:
	if not hold_on():
		return "Трюм возит груз в другие миры — рейсов туда отсюда нет."   # i18n: таблица
	var id: int = int(hero.peer_id) if int(hero.peer_id) > 0 else 1
	if not aboard.has(id):
		return "Трюм — в кабине котолёта: зайди внутрь."   # i18n: таблица
	var said: String = hold.put(hero, slot) if put else hold.take(hero)
	changed.emit()
	return said


## Подсказка у ящика «Трюм» для героя hero (на его языке): что сделает E.
func hold_hint(hero) -> String:
	if hero == null or not is_instance_valid(hero):
		return ""
	var st: ItemStack = hero.inv.selected_stack()
	var have: Array = hold.of(hero)
	if not st.is_empty():
		var no: String = WorldHold.why(st.id)
		if no != "":
			return Tr.s(no)
		return Tr.s("[E] — положить в трюм: %s ×%d") % [Tr.s(DB.item_name(st.id)), st.count]
	# Подсказка в одну строку: стопок больше одной — числом (что именно — на табло над ящиком).
	if have.size() == 1:
		return Tr.s("[E] — забрать из трюма: %s") % WorldHold.list_text(have)
	if not have.is_empty():
		return Tr.s("[E] — забрать из трюма всё: %d %s") % [have.size(), Tr.n(have.size(), ["стопка", "стопки", "стопок"])]
	return Tr.s("Трюм пуст. Возьми в лапу то, что повезёшь в другой мир, — и E")


## Красная кнопка в кабине. Итог — строка герою ("" — пошёл отсчёт или команда ушла).
func request_launch(_hero) -> String:
	if not Net.is_authority():
		_send_cmd(Act.LAUNCH, 0)
		return ""
	if countdown >= 0.0:
		countdown = -1.0
		_team_say("Отсчёт остановлен.", Color(1.0, 0.8, 0.5))
		return ""
	_count_aboard()
	var why: String = launch_block()
	if why != "":
		return why
	var tb: String = target_biome()
	countdown = COUNTDOWN
	_last_cd_sec = -1
	if planet_locked():
		_team_say("Облёт планеты! Кто в кабине — летит. 10… 9… 8…", Color(1.0, 0.85, 0.4))
	elif is_link(tb):
		_team_say(Tr.pack("Рейс в мир «%s»! Кто в кабине — летит. 10… 9… 8…", [dest_word(tb)]), Color(1.0, 0.85, 0.4))
	else:
		_team_say(Tr.pack("Летим в «%s»! 10… 9… 8…", [dest_word(tb)]), Color(1.0, 0.85, 0.4))
	return ""


## Летят только те, кто сел в кабину, а не вся компания: вселенная (свой процесс на край),
## созвездие (соседние миры) и сервер одного края (облёт). В обычной игре и в кампании ждём всех.
func _riders_only() -> bool:
	if Net.is_client():
		return lap_only or links_mode()
	return (Universe.active() or links_mode() or planet_locked()) and not Game.first_flight()


## Рыбок каждому, кто был на борту облёта, — как за задание жителя.
const LAP_FISH: int = 5


## Облёт закончен (хост): котолёт снова на площадке, бак и трюм пусты, экипажу — рыбки.
func _lap_done() -> void:
	var crew: Array = []
	for p in Game.players:
		if p == null or not is_instance_valid(p) or bool(p.get("server_ghost")):
			continue
		var id: int = int(p.peer_id) if int(p.peer_id) > 0 else 1
		if aboard.has(id):
			Game.give_fish(p, LAP_FISH, "", 0, "lap")
			crew.append(String(p.nick) if String(p.nick) != "" else Tr.word("котик"))
	fuel = 0.0
	fueling = false
	fuel_paused = false
	rocket_hp = ROCKET_HP
	loaded_for = ""
	_recount()
	# Единственный пассажир потерял связь в полёте — называть некого.
	if not crew.is_empty():
		# TRANSLATORS: кто был на борту (ники через запятую), сколько рыбок каждому и слово «рыбка» по числу
		_team_say(Tr.pack("Облёт закончен! На борту были: %s. Каждому — %d %s.", [Tr.join(crew), LAP_FISH,
				Tr.plural(LAP_FISH, ["рыбка", "рыбки", "рыбок"])]), Color(0.6, 1.0, 0.75))
	Tech.lap_letter()   # и письмо Первой семёрки


func _start_flight() -> void:
	flight = 0.0
	_swapped = false
	flights += 1
	_link_title = dest_name(target_biome()) if is_link(target_biome()) else ""
	Net.patient_peers(true)   # перелёт строит мир — у всех кадр стоит секунды
	Sfx.play("power", 0.0, 0.6)


## Пока летим — все герои целы (и на хосте прокси).
func _keep_heroes_safe() -> void:
	# Облёт и рейс созвездия: кто остался на земле, играет как играл.
	var crew_only: bool = planet_locked() or links_mode()
	for p in Game.players:
		if p == null or not is_instance_valid(p):
			continue
		if crew_only and not aboard.has(int(p.peer_id) if int(p.peer_id) > 0 else 1):
			continue
		p.invuln = maxf(float(p.invuln), 2.0)


func _landed() -> void:
	Net.patient_peers(false)
	_client_flight = false
	Sfx.play("place", -2.0, 0.6)
	if rocket != null and is_instance_valid(rocket):
		rocket.dust()
	var p = Game.player
	if p != null and is_instance_valid(p):
		p.invuln = maxf(float(p.invuln), 3.0)
	if _left_behind:
		_left_behind = false
		changed.emit()
		return
	if planet_locked():
		# Облёт: тот же край и та же площадка — про новый мир и одёжку говорить нечего.
		if rides_local():
			Game.notify(Tr.pack("Посадка! Облетели «%s» — и снова дома.", [dest_word(biome)]), Color(0.7, 0.95, 1.0))
		changed.emit()
		return
	if _link_arrived or links_mode() or _link_title != "":
		# Рейс созвездия. Кто прилетел — узнаёт, что это за мир; кто провожал — ничего: его
		# мир на месте, улетел только котолёт с экипажем.
		var came: bool = _link_arrived
		var title: String = _link_title
		_link_arrived = false
		_link_title = ""
		if came:
			_say_link_landing(title)
		changed.emit()
		return
	Game.notify(Tr.pack("Посадка! Это «%s»: %s.", [dest_word(biome), Tr.word(String(Biomes.BLURBS.get(biome, "")))]),
			Color(0.7, 0.95, 1.0))
	var why: String = String(BiomeStyle.outfit(biome).get("why", ""))
	if why != "":
		Game.notify(why, Color(0.95, 0.9, 0.75))   # одёжка края: ушанка, шляпка, респиратор
	# Письмо Первой семёрки (ADR-039): кто здесь побывал — пока письмо не сложено.
	Tech.find_lost_letter()
	if Tech.next_letter_page() >= 0:
		Game.notify(Lore.letter_hint(Lore.letter_land()), Color(1.0, 0.95, 0.75))
	_city_intro()
	arrived.emit(biome)
	changed.emit()


## Город котиков встречает общим планом: ратуша с часами, площадка и пекарня видны целиком,
## потом камера подъезжает к котику — как двор у Большого дерева в начале игры
## (ViewZoom.intro). Отзыв детей: «планета котиков ничем не отличается от обычной игры на
## старте» — город надо показать в первую же секунду после посадки (docs/city.md).
func _city_intro() -> void:
	var p = Game.player
	if p == null or not is_instance_valid(p) or p.get("view_zoom") == null:
		return
	var look: Vector2 = World.city_view()
	if look.is_finite():
		p.view_zoom.intro(look - p.global_position)


## Свой герой сидит в кабине котолёта (он видит полёт; на облёте остальные — нет).
func rides_local() -> bool:
	var me = Game.player
	if me == null or not is_instance_valid(me):
		return false
	var h = me.get("house")
	return h != null and is_instance_valid(h) and h is Rocket


## Виден ли своему игроку экран полёта: в перелёте — всем, на облёте и в рейсе созвездия —
## только экипажу (он в кабине, а после кадра TRAVEL — в пути к серверу соседнего мира).
func sees_flight() -> bool:
	if flight < 0.0 or _left_behind:
		return false
	if links_mode() or _link_title != "":
		return rides_local() or not _hop.is_empty() or _await_snapshot
	return not planet_locked() or rides_local()


## Строка экрана полёта (FlightFx): куда летим, а на посадке — что садимся.
func flight_line(t: float) -> String:
	# Вселенная: клиент в пути к серверу биома. Мир у него ещё прежний, а летит он уже туда.
	var dest: String = String(_hop.get("to", ""))
	# Не рейс, а дорога следом за героем (#779): игрок вошёл в мир напрямую, а его котик живёт в
	# другом биоме. Строка одна на весь путь — она и объясняет, почему вместо мира звёзды.
	if Biomes.is_known(dest) and bool(_hop.get("after", false)):
		return Tr.s("Твой котик в мире «%s» — летим к нему…") % dest_shown(dest)
	if _await_snapshot and t >= FLIGHT_TIME:
		return Tr.s("Садимся…")
	if planet_locked():
		return Tr.s("Облетаем «%s»…") % dest_shown(biome) if t < SWAP_AT else Tr.s("Возвращаемся домой…")
	if _link_title != "":
		return Tr.s("Летим в мир «%s»…") % WorldPack.shown(_link_title)
	# Рейс: в пути к серверу биома называем его — раньше экран эти секунды называл биом отлёта
	# (мир клиента меняется позже, уже на том сервере).
	if not Biomes.is_known(dest):
		dest = biome if t >= SWAP_AT else target_biome()
	return Tr.s("Летим в «%s»…") % dest_shown(dest)


## Клиент прилетел в соседний мир созвездия: что это за мир. У своего мира сервера — первая
## строка его вступления (всё вступление игрок видел, когда входил туда сам; пять строк на
## каждой посадке вытесняли с экрана саму «Посадку»). Про рюкзак — один раз за запуск игры.
func _say_link_landing(title: String) -> void:
	var blurb: String = String(Biomes.BLURBS.get(biome, ""))
	var named: String = Tr.word(title) if title != "" else dest_word(biome)
	if blurb != "" and not WorldPack.active():
		Game.notify(Tr.pack("Посадка! Это мир «%s»: %s.", [named, Tr.word(blurb)]), Color(0.7, 0.95, 1.0))
	else:
		Game.notify(Tr.pack("Посадка! Это мир «%s».", [named]), Color(0.7, 0.95, 1.0))
	if WorldPack.active() and not WorldPack.intro().is_empty():
		Game.notify(String(WorldPack.intro()[0]), Color(0.8, 0.9, 1.0))
	if not _bag_note_said:
		_bag_note_said = true
		Game.notify("Рюкзак тут свой: у каждого мира — свои вещи. Рыбки, навыки и наряд — с тобой.",
				Color(0.95, 0.9, 0.75))


# ------------------------------------------------------------------ ЗАПРАВКА И КРЕПОСТЬ

## Бак (хост): груз в трюме, ядро рядом и дуг хватает — заправка; она начинается «последней ночью»:
## наступает ночь, к котолёту бегут тени и ниндзя (меньше — чем крепче крепость). Тени у
## котолёта точат щит; на нуле заправка стоит, пока щит не отрастёт. Груза нет — никто не улетает: дуги
## зажгли ради сигнала. Котолёт, который стоит с прошлого рейса, заправлялся и так: на третьей дуге полдень
## сменялся ночью, тени бежали с «Не улетай!», а карточка звала за цветком.
func _tick_fuel(delta: float) -> void:
	if Game.first_flight() and (Game.mission.id != "post_launch" or Game.mission.stage != 3 or biome == Biomes.SNOW): return
	if port_mode():
		# Порт: котолёт заправляет хранитель — бак всегда полон, «последней ночи» нет.
		fuel = 1.0
		fueling = false
		fuel_paused = false
		rocket_hp = ROCKET_HP
		raiders_near = 0
		return
	var tb: String = target_biome()
	# Рейс в соседний мир созвездия — как в открытый биом: трёх дуг хватает.
	arcs_need = ARCS_ROUTE if visited.has(tb) or is_link(tb) else Game.arc_need_count()
	core_near = Game.core_placed() and absi(Game.core_cell.x - rocket_cell.x) <= CORE_NEAR \
			and absi(Game.core_cell.y - rocket_cell.y) <= CORE_NEAR
	arcs_have = Game.core_arc_count() if core_near else 0
	raiders_near = _raiders_near()
	if raiders_near > 0:
		rocket_hp = maxf(0.0, rocket_hp - RAID_DPS * float(raiders_near) * delta)
	else:
		rocket_hp = minf(ROCKET_HP, rocket_hp + HP_REGEN * delta)
	if fuel >= 1.0:
		fueling = false
		return
	var ok_arcs: bool = core_near and arcs_have >= arcs_need
	if not fueling:
		if ok_arcs and rocket_build >= 1.0 and is_loaded():
			_start_fueling()
		return
	var was: bool = fuel_paused
	fuel_paused = not ok_arcs or rocket_hp <= 0.0 or (was and rocket_hp < HP_RESUME)
	if fuel_paused and not was:
		# i18n: таблица — строку переводит получатель (_team_say)
		_team_say("Заправка на паузе: тени точат котолёт — прогони их!" if ok_arcs else
				"Заправка на паузе: у ядра погасли дуги!", Color(1.0, 0.6, 0.4))
	elif was and not fuel_paused:
		_team_say("Заправка снова идёт!", Color(0.6, 1.0, 0.7))
	if fuel_paused:
		return
	fuel = minf(1.0, fuel + delta / FUEL_TIME)
	_tick_raid()
	if fuel >= 1.0:
		fueling = false
		_team_say("Бак полон! Все на борт — и красная кнопка!", Color(0.5, 1.0, 0.6))
		Sfx.play("power", -4.0, 1.2)


## Последняя ночь: ночь наступает сразу, и тени бегут к котолёту — не хотят, чтобы котик улетал.
## Командира у них нет: злых в истории не бывает (ADR-039).
func _start_fueling() -> void:
	fueling = true
	fuel_paused = false
	if not Game.is_night():
		Game.time_of_day = Balance.NIGHT_START + 0.005
	var lv: Array = FORT_LEVELS[fort_level]
	# Отряд растёт с числом живых героев, но не дальше порога трудности: на сервере на сорок
	# мест к котолёту приходило бы 39 лишних ниндзя.
	var extra: int = Balance.mp_scale_n(alive_n) - 1
	if Game.first_flight():
		# Первый рейс кампании: отряд ведёт глава (FirstFlight.on_tick). На старте — одна
		# тень, знакомая по пробе; на 35 % бака — один котик-ниндзя, на 72 % — оба сразу.
		# Полный отряд «Палатки» (4 ниндзя и 4 тени разом) снимал ребёнку две трети
		# здоровья за пару секунд (аудит 2026-12 § 10).
		_spawn_raid(extra, 1 + extra)
		_team_say(Tr.pack("Заправка началась: %d секунд. Тени идут к котолёту — прогони их от корпуса!",
				[int(FUEL_TIME)]), Color(1.0, 0.75, 0.4))
	else:
		_raid_waves = raid_waves(int(lv[2]) + extra, int(lv[3]) + extra, fuel)
		_tick_raid()
		# TRANSLATORS: секунды заправки и имя уровня крепости («Палатка», «Каменный замок»…)
		_team_say(Tr.pack("Последняя ночь! Котолёт заправляется %d с, и тени бегут к нему: «Не улетай!» Крепость «%s» держит их!",
				[int(FUEL_TIME), Tr.word(String(lv[1]))]), Color(1.0, 0.75, 0.4))
	Sfx.play("alarm", -6.0)


## Отряд по волнам: [доля бака, ниндзя, теней]. Всего врагов столько же, сколько в FORT_LEVELS;
## ниндзя больше к концу, теней — в начале. Заправку прервала загрузка (бак уже from) — прошедшие
## волны не повторяются, кроме последней из них: она приходит сразу.
static func raid_waves(ninjas: int, phantoms: int, from: float) -> Array:
	var at: Array = [0.0]
	at.append_array(RAID_AT)
	var k: int = at.size()
	var out: Array = []
	for i in k:
		var j: int = k - 1 - i
		var n: int = (i + 1) * ninjas / k - i * ninjas / k
		var p: int = (j + 1) * phantoms / k - j * phantoms / k
		if n + p > 0:
			out.append([at[out.size()], n, p])
	while out.size() > 1 and float(out[1][0]) <= from:
		out.pop_front()
	if not out.is_empty():
		out[0][0] = maxf(float(out[0][0]), from)
	return out


## Бак дошёл до доли — пришла следующая волна. Рассвело — остальные разошлись.
func _tick_raid() -> void:
	if not Game.is_night():
		_raid_waves.clear()
	while not _raid_waves.is_empty() and fuel >= float(_raid_waves[0][0]) and fuel < 1.0:
		var first: bool = is_equal_approx(fuel, float(_raid_waves[0][0]))
		var w: Array = _raid_waves.pop_front()
		_spawn_raid(int(w[1]), int(w[2]))
		if first:
			continue
		# i18n: таблица — строку переводит получатель (_team_say)
		_team_say("Последняя волна! Продержись до полного бака!" if _raid_waves.is_empty() else
				"Тени снова бегут к котолёту — встречай!", Color(1.0, 0.75, 0.4))
		Sfx.play("alarm", -8.0)


## Отряд у котолёта: ниндзя по краям площадки и тени из темноты.
func _spawn_raid(ninjas: int, phantoms: int) -> void:
	var base: Vector2 = World.cell_to_world(rocket_cell)
	var script: GDScript = load("res://scripts/entities/ninja_cat.gd")
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = World.world_seed ^ 0x5EED ^ flights
	for i in ninjas:
		var side: float = -1.0 if i % 2 == 0 else 1.0
		var ninja = script.create(Vector2.ZERO, r.randi())
		var p: Vector2 = ninja._stand_at(base.x + side * (220.0 + float(i) * 30.0), base.y, true)
		if p.is_finite():
			ninja.position = p
			World.add_world_node(ninja)
		else:
			ninja.free()
	for i in phantoms:
		var side2: float = -1.0 if i % 2 == 0 else 1.0
		Threat.spawn_phantom("echo", base + Vector2(side2 * (320.0 + float(i) * 40.0), -40.0))


func _raiders_near() -> int:
	return _raiders().size()


## Кого гнать первым: враг у котолёта, ближайший к котику (карточка, у каждого своя).
func _raider_to_chase() -> Node2D:
	var foes: Array[Node2D] = _raiders()
	if foes.is_empty() and is_instance_valid(_chased) and _raiders(RAID_NEAR + CHASE_SLACK).has(_chased):
		return _chased
	var me = Game.player
	var from: Vector2 = me.global_position if me != null and is_instance_valid(me) else World.cell_to_world(rocket_cell)
	var best: Node2D = null
	for e: Node2D in foes:
		if best == null or e.global_position.distance_squared_to(from) < best.global_position.distance_squared_to(from):
			best = e
	_chased = best
	return best


## Враги не дальше cells клеток от котолёта; ближе RAID_NEAR — точат щит.
func _raiders(cells: int = RAID_NEAR) -> Array[Node2D]:
	var near: Array[Node2D] = []
	var c: Vector2 = World.cell_to_world(rocket_cell)
	var reach: float = float(cells * World.TILE)
	for g in ["ninja", "phantom"]:
		for e in get_tree().get_nodes_in_group(g):
			if not is_instance_valid(e) or e.is_queued_for_deletion():
				continue
			if g == "ninja" and int(e.get("state")) == NinjaCat.St.FREED:
				continue
			if g == "phantom" and not bool(e.get("alive") if e.get("alive") != null else true):
				continue
			if (e as Node2D).global_position.distance_to(c) <= reach:
				near.append(e as Node2D)
	return near


## Сила крепости вокруг котолёта: построенный блок выше земли — 1, башня (столбец из
## 5+ блоков) — +10, светильник (светокристалл, горелка, маяк) — +5 (до 30), крыша над
## головой (укрытие) — +10.
func fortress_strength() -> int:
	if rocket_cell.x < 0:
		return 0
	var s: int = 0
	var lights: int = 0
	var roof: bool = false
	for x in range(rocket_cell.x - FORT_RADIUS, rocket_cell.x + FORT_RADIUS + 1):
		if x < 0 or x >= World.W:
			continue
		var ground: int = World.surface[x]
		var col: int = 0
		for y in range(maxi(0, rocket_cell.y - FORT_RADIUS - 6), mini(World.H, ground)):
			var t: int = World.get_tile(x, y)
			if FORT_TILES.has(t):
				s += 1
				col += 1
				# Укрытие: под блоком воздух, а ниже — пол.
				if not roof and y + 2 < ground and World.get_tile(x, y + 1) == IDs.T.AIR \
						and World.get_tile(x, y + 2) == IDs.T.AIR and absi(x - rocket_cell.x) > 1:
					for dy in range(3, 6):
						if World.is_solid_cell(Vector2i(x, y + dy)):
							roof = true
							break
			elif t == IDs.T.LIGHT_CRYSTAL and y < ground - 1:
				lights += 1
		if col >= 5:
			s += 10
	for c in World.machines:
		var m = World.machines[c]
		if absi(c.x - rocket_cell.x) > FORT_RADIUS or absi(c.y - rocket_cell.y) > FORT_RADIUS:
			continue
		if m == null or not is_instance_valid(m):
			continue
		if m is Burner or m is Pharos:
			lights += 1
	s += mini(lights * 5, 30)
	if roof:
		s += 10
	return s


static func level_of(strength: int) -> int:
	var lv: int = 0
	for i in FORT_LEVELS.size():
		if strength >= int(FORT_LEVELS[i][0]):
			lv = i
	return lv


static func level_name(lv: int) -> String:
	return String(FORT_LEVELS[clampi(lv, 0, FORT_LEVELS.size() - 1)][1])


## Строка для HUD на языке игрока: «крепость 45 — Каменный замок».
func fort_text() -> String:
	return Tr.s("крепость %d — %s") % [fort, Tr.s(level_name(fort_level))]


# ------------------------------------------------------------------ ПЕРЕЛЁТ

## Слот, где ждёт мир биома b: «<основной слот>@<биом>».
func park_slot(b: String) -> String:
	return "%s@%s" % [main_slot(), b]


## Основной слот текущей игры: F5 в одиночной, сохранение сетевой игры у хоста.
func main_slot() -> String:
	return Save.run_slot()


## Перелёт в биом to (хост и одиночная): прежний мир — в его слот, новый — из слота
## или по сиду; герои у дверцы котолёта. В сети — кадр TRAVEL клиентам.
func travel(to: String) -> bool:
	if not Net.is_authority() or to == "" or to == biome:
		return false
	var keep: Dictionary = _keep_global()
	var from: String = biome
	var story = Game.mission if Game.first_flight() else null
	var story_time := Game.game_time
	# Полёт ещё идёт (экран в звёздах): мир новый, а таймер полёта — тот же.
	var fl_keep: float = flight
	_take_heroes_out()
	Save.close_windows()
	if Net.is_host() and Game.net_world != null:
		Game.net_world.stop_for_travel()
	# Прежний мир — в его слот: котолёт улетел, его там нет.
	var rc: Vector2i = rocket_cell
	rocket_cell = Vector2i(-1, -1)
	var parked_ok: bool = story != null or Save.save_park(park_slot(from))
	rocket_cell = rc
	if not parked_ok:
		push_warning("Котолёт: мир «%s» не записан: %s" % [from, Save.last_error])
	var loaded: bool = false
	var parked_at: int = Away.stamp_of(Save.path_for(park_slot(to)))
	var d: Dictionary = {} if story != null else Save.read_park(park_slot(to), home_seed)
	# Кого повстречали в прежнем краю, тот там и остаётся: ниндзя, ночная птица и брошенные
	# звёздочки прилетали вместе с героем в край, который ждал в слоте.
	_clear_live_world()
	if not d.is_empty():
		loaded = Save.apply_world_only(d)
	if not loaded:
		_fresh_world(to, keep)
	if story != null:
		Game.mission = story
		Game.game_time = story_time
	_restore_global(keep)
	biome = to
	World.biome = to
	if not visited.has(to):
		visited.append(to)
	reset_world_keep_global()
	flight = fl_keep
	_swapped = fl_keep >= 0.0
	_land_rocket()
	_place_heroes()
	# Край ждал в своём слоте — и рос, пока котики были в другом (Away, docs/come-back.md).
	if loaded:
		Away.welcome(parked_at, true)
		Game.fair.catch_up(Away.got.get("farm", {}), int(Away.got.get("dawns", 0)))
	if story == null: Save.save_park(main_slot())
	if Net.is_host():
		Net.session["seed"] = World.world_seed
		Net.session["biome"] = to
		Net.send(NetCodec.Msg.TRAVEL, NetCodec.encode_travel(World.world_seed, to))
		Net.wait_travellers()   # кто строит край дольше нас, того дождёмся
	print("КОТОЛЁТ: %s → %s, сид %d, %s" % [from, to, World.world_seed, "из слота" if loaded else "новый мир"])
	changed.emit()
	return true


## Новый мир биома: как старт забега, но общее (смена, чертежи, этап) остаётся.
func _fresh_world(to: String, keep: Dictionary) -> void:
	_clear_live_world()
	World.biome = to
	Game.reset_run()
	# reset_run считает прежний мир домом (Voyage.reset). Сид нового края и клички семёрки — от настоящего
	# дома: раньше третий край и все следующие строились от сида края, откуда прилетели.
	home_seed = int(keep["home_seed"])
	Threat.reset()
	if World.tilemap:
		World.tilemap.clear()
	World.generate(Biomes.world_seed(home_seed, to))
	Game.tasks_total = World.terminals.size()


## Фантомы, кот, птицы, мобы и предметы прошлого мира — прочь (как раннер сценариев).
func _clear_live_world() -> void:
	for group in ["phantom", "bird", "cat_mob", "shuriken"]:
		for n in get_tree().get_nodes_in_group(group):
			if is_instance_valid(n) and n.get_parent() != null:
				n.get_parent().remove_child(n)
				n.queue_free()
	if RainbowCat.live != null and is_instance_valid(RainbowCat.live):
		RainbowCat.live.queue_free()
		RainbowCat.live = null
	Save._clear_world_nodes()


## Состояние этого мира — с нуля, общее (биом, где были, сид дома) — как было.
func reset_world_keep_global() -> void:
	var b: String = biome
	var v: PackedStringArray = visited.duplicate()
	var hs: int = home_seed
	var fl: int = flights
	var intro: bool = intro_done
	reset_world()
	biome = b
	visited = v
	home_seed = hs
	flights = fl
	intro_done = intro


## То, что летит с героями: смена и время, чертежи, этап цели, сигнал, счётчики.
func _keep_global() -> Dictionary:
	return {
		"day_number": Game.day_number, "time_of_day": Game.time_of_day,
		"fish_run": Game.fish_run, "handmade": Game.handmade,
		"blueprints": Game.blueprints.duplicate(), "objective_stage": Game.objective_stage,
		"signal_sent": Game.signal_sent, "signal_sends": Game.signal_sends,
		"star_echo": Game.star_song.save_state(),
		"signal_told": Game.signal_told,   # кто из жителей уже порадовался: по разу за игру
		"signal_heard": Game.signal_heard,   # кого из Первой семёрки на сигнал уже слышали
		"stats_mined": Game.stats_mined, "stats_ore": Game.stats_ore,
		"nights_survived": Game.nights_survived, "stats_crafted": Game.stats_crafted,
		"stats_kills": Game.stats_kills, "stats_deaths": Game.stats_deaths,
		"game_time": Game.game_time, "ninjas_freed": Game.ninjas_freed,
		"guide_latch": Game.guide_latch, "help_hidden": Game.help_hidden and not Game.help_borrowed,
		# Задание дня (ADR-023, § 7) — у всей игры одно, а не у края: летит с героями.
		"daily_key": Game.daily_key, "daily_have": Game.daily_have, "daily_done": Game.daily_done,
		"kittens_saved": Game.kittens_saved,   # спасённые котята (ADR-027) — счёт всей игры
		"tech": Tech.save_state(),
		"fair_rule": Game.fair_rule,   # ярмарка — правило всей игры (ADR-034), а не края
		"biome": biome, "visited": visited.duplicate(), "home_seed": home_seed, "flights": flights,
		"intro_done": intro_done,
	}


func _restore_global(k: Dictionary) -> void:
	Game.day_number = int(k["day_number"])
	Game.fish_run = String(k["fish_run"])
	Game.handmade = bool(k["handmade"])
	Game.time_of_day = float(k["time_of_day"])
	Game.blueprints = k["blueprints"]
	Game.objective_stage = int(k["objective_stage"])
	Game.signal_sent = bool(k["signal_sent"])
	Game.signal_sends = int(k["signal_sends"])
	Game.star_song.load_state(k.get("star_echo"), Game.light_blooms > 0)
	if is_instance_valid(Game.star_echo):
		Game.star_echo.reset()
	Game.signal_told = int(k["signal_told"])
	Game.signal_heard = int(k.get("signal_heard", 0))
	Game.stats_mined = int(k["stats_mined"])
	Game.stats_ore = int(k["stats_ore"])
	Game.nights_survived = int(k["nights_survived"])
	Game.stats_crafted = int(k["stats_crafted"])
	Game.stats_kills = int(k["stats_kills"])
	Game.stats_deaths = int(k["stats_deaths"])
	Game.game_time = float(k["game_time"])
	Game.ninjas_freed = int(k["ninjas_freed"])
	Game.guide_latch = int(k["guide_latch"])
	Game.help_hidden = bool(k["help_hidden"])
	Game.daily_key = String(k.get("daily_key", ""))
	Game.daily_have = int(k.get("daily_have", 0))
	Game.daily_done = bool(k.get("daily_done", false))
	Game.kittens_saved = int(k.get("kittens_saved", 0))
	Tech.load_state(k["tech"])
	Game.fair_rule = int(k.get("fair_rule", Game.fair_rule))
	Game._apply_blueprint_flag()
	biome = String(k["biome"])
	visited = k["visited"]
	home_seed = int(k["home_seed"])
	flights = int(k["flights"])
	intro_done = bool(k["intro_done"])
	Game.state = Game.State.PLAYING


## Свой герой — из кабины (котолёт сейчас пропадёт вместе с миром).
func _take_heroes_out() -> void:
	var p = Game.player
	if p != null and is_instance_valid(p) and p.get("house") != null:
		p.call("_leave_house")
	aboard.clear()


## Котолёт садится у лагеря нового мира (площадка рядом с местом высадки).
func _land_rocket() -> void:
	var near: Vector2i = World.world_to_cell(World.spawn_point)
	var pad: Vector2i = find_pad(near)
	if pad.x < 0:
		pad = _force_pad(near + Vector2i(6, 0))
	rocket_cell = pad
	rocket_build = 1.0
	_sync_rocket_node()


## Площадки нет — расчистить: 3 клетки земли и воздух над ними.
func _force_pad(c: Vector2i) -> Vector2i:
	var x: int = clampi(c.x, 4, World.W - 5)
	var ground: int = World.surface[x] if x < World.surface.size() else c.y + 1
	for dx in [-1, 0, 1]:
		World.set_tile(x + dx, ground, IDs.T.STONE)
		for dy in range(1, Rocket.H_TILES + 2):
			if World.get_tile(x + dx, ground - dy) != IDs.T.AIR:
				World.set_tile(x + dx, ground - dy, IDs.T.AIR)
	return Vector2i(x, ground - 1)


## Все герои — у дверцы котолёта. Прокси хост переставляет сам: это поправка владельцу
## (NetPlayers._correct). Иначе первый пакет клиента после посадки — скачок через пол-мира,
## проверка скорости его отвергает и возвращает героя туда, где прокси стоял в старом мире.
func _place_heroes() -> void:
	var at: Vector2 = rocket.door_pos() + Vector2(0.0, 4.0) if rocket != null else World.spawn_point
	for p in Game.players:
		if p == null or not is_instance_valid(p):
			continue
		if p == Game.player or Net.is_host():
			p.global_position = at
			p.vel = Vector2.ZERO
		p.invuln = maxf(float(p.invuln), 3.0)


# ------------------------------------------------------------------ КАРТОЧКА «СЕЙЧАС»

## Шаг котолёта для карточки HUD: {text, have, need, icon, at, title, detail} или {} —
## перелёт ещё не начат (always включает подсказки по подготовке склада). Карточку считает
## каждый у себя. text и title — ключи каталога (их переводит HUD: _set_card, tracker_title) или
## строки, уже собранные на языке игрока; detail и counter HUD показывает как есть — они сразу
## на языке игрока. Ключ «Сделай …» остаётся ключом: по нему тап по карточке открывает рецепт.
func card(always: bool = false) -> Dictionary:
	store_step = IDs.I.NONE
	var tb: String = target_biome()
	var title: String = Tr.s("Котолёт → «%s»") % dest_shown(tb) if tb != "" else "Котолёт"   # i18n: таблица
	if planet_locked():
		title = "Котолёт: облёт планеты"   # i18n: таблица
	if flight >= 0.0:
		return {"text": "Котолёт в полёте", "title": title, "detail": Tr.s("Дождись посадки"),   # i18n: таблица
				"icon": IDs.I.STORAGE}
	if is_loaded() and rocket != null and is_instance_valid(rocket):
		var door: Vector2 = rocket.door_pos()
		if countdown >= 0.0:
			return {"text": Tr.s("Отсчёт: %d…") % int(ceil(countdown)), "have": int(COUNTDOWN - ceil(countdown)),
					"need": int(COUNTDOWN), "icon": IDs.I.STORAGE, "at": door, "title": title,
					"detail": Tr.s("выскочить — отсчёт остановится")}
		var arcs_out: bool = not core_near or arcs_have < arcs_need
		var foe: Node2D = _raider_to_chase() if fueling else null
		if fueling and (foe != null or not (fuel_paused and arcs_out)):
			var tank: String = Tr.s("заправка %d%% — пауза! · %s") if fuel_paused else Tr.s("заправка %d%% · %s")
			if foe != null:
				# Щит точат те, кто рядом: стрелка — к ближайшему из них, а не к дверце.
				return {"text": "Прогони всех от котолёта!", "have": int(fuel * 100.0), "need": 100, "icon": IDs.I.RAINBOW_CORE,   # i18n: таблица
						"at": foe.global_position, "title": title,
						"detail": tank % [int(fuel * 100.0), Tr.s("щит %d/%d") % [int(rocket_hp), int(ROCKET_HP)]]}
			if fuel_paused and raiders_near == 0:
				return {"text": "Щит котолёта растёт", "have": int(rocket_hp), "need": int(HP_RESUME), "icon": IDs.I.RAINBOW_CORE,   # i18n: таблица
						"at": door, "title": title, "detail": tank % [int(fuel * 100.0), Tr.s("никого не подпускай")]}
			if not Game.is_night() and raiders_near == 0 and not fuel_paused:
				# Рассвело, отряд ушёл: защищать не от кого — только подождать бак.
				return {"text": "Котолёт заправляется", "have": int(fuel * 100.0), "need": 100, "icon": IDs.I.RAINBOW_CORE,   # i18n: таблица
						"at": door, "title": title, "detail": Tr.s("тени ушли — собирайся в путь · бак %d%%") % int(fuel * 100.0)}
			return {"text": "Защищай котолёт!", "have": int(fuel * 100.0), "need": 100, "icon": IDs.I.RAINBOW_CORE,   # i18n: таблица
					"at": door, "title": title, "detail": tank % [int(fuel * 100.0), fort_text()]}
		if fuel < 1.0:
			# Не «зажги дуги», а какую и чем (Game.core_next_arc): раньше карточка называла только счёт, и
			# откуда берётся цвет, было не понять. Что для неё сделать прямо сейчас — горелка, топливо,
			# поворот — говорит ArcGoal.
			var arc: int = Game.core_next_arc()
			var step: Dictionary = ArcGoal.step(Game.player, arc) if core_near else {}
			# Бак пуст, и никто не нападает: за кристаллом для дуг копают не один день, а дома это время ждут
			# первый работник, призрак схемы и история. Зовём к ним так же, как у склада, — но не посреди дуги.
			var home: Dictionary = {} if fueling or ArcGoal.at_work(Game.player, step) else _home_call()
			if not home.is_empty():
				return home
			var core_at: Vector2 = World.cell_to_world(Game.core_cell) if Game.core_placed() else door
			if not core_near:
				return _core_card(door, title)
			if arc < 0:
				return {"text": "Зажги дуги — заправка", "have": arcs_have, "need": arcs_need, "icon": IDs.I.RAINBOW_CORE,   # i18n: таблица
						"at": core_at, "title": title, "detail": Tr.s("дуг %d/%d · потом последняя ночь · %s") % [arcs_have,
						arcs_need, fort_text()]}
			if not step.is_empty():
				return {"title": title, "have": arcs_have, "need": arcs_need}.merged(step, true)
			return {"text": Tr.s("Зажги %s дугу") % Tr.s(Game.ARC_TITLE_ACC[arc]), "have": arcs_have, "need": arcs_need,
					"icon": IDs.I.RAINBOW_CORE, "at": core_at, "title": title,
					"detail": Tr.s("заправка %d%% — пауза! · %s") % [int(fuel * 100.0), Tr.s(Game.ARC_HOW_SHORT[arc])] if fueling else Tr.s("%s · потом последняя ночь") % Tr.s(Game.ARC_HOW_SHORT[arc])}
		var me = Game.player
		var me_house = me.get("house") if me != null and is_instance_valid(me) else null
		var me_in: bool = me_house != null and is_instance_valid(me_house) and me_house is Rocket
		if not sky_clear():
			return {"text": "Освободи небо над котолётом", "at": door, "title": title,   # i18n: таблица
					"detail": Tr.s("Убери блоки над носом котолёта")}
		if is_link(tb) and link_block(tb) != "":
			return {"text": "Рейса пока нет", "icon": IDs.I.STORAGE, "at": door, "title": title,   # i18n: таблица
					"detail": Tr.s("мир «%s» сейчас %s · выбери другой на доске склада") % [dest_shown(tb), Tr.s(link_block(tb))]}
		if not me_in:
			# Котолёт готов и подождёт, а колокольчик и ядро улетевшие оставят: снизу стучат этим вечером — сперва
			# ответить, а отзовётся на сигнал кто-то новый — раз в день на минуту зовём к ядру.
			var before: Dictionary = FarmGoal.early(Game.player, true)
			if not before.is_empty():
				return before
			return {"text": "Садись в котолёт", "have": aboard_n, "need": alive_n, "icon": IDs.I.STORAGE,   # i18n: таблица
					"at": door, "title": title, "detail": Tr.s("Войди через дверцу котолёта")}
		if aboard_n < alive_n and not _riders_only():
			return {"text": "Ждём всех на борт", "have": aboard_n, "need": alive_n, "icon": IDs.I.STORAGE,   # i18n: таблица
					"at": door, "title": title, "detail": Tr.s("ждём: %s") % waiting_shown()}
		return {"text": "Жми красную кнопку!", "have": aboard_n, "need": alive_n, "icon": IDs.I.STORAGE,   # i18n: таблица
				"at": door, "title": title, "detail": Tr.s("все на борту")}
	var call: Dictionary = _home_call()
	if not call.is_empty():
		return call
	# Адский край встречает вулканом, а не поручением: сперва «Поднимись к вулкану».
	if village_done == 0:
		var fire: Dictionary = Volcano.card()
		if not fire.is_empty():
			return fire
	var has_rocket: bool = rocket_cell.x >= 0
	# После посадки предлагаем открыть следующий мир. Выбранный игроком обратный
	# рейс и уже начатый склад сохраняют собственный список груза.
	var next: String = Biomes.next_of(_frontier())
	if not planet_locked() and not links_mode() and next != "" and not can_fly_to(next) \
			and (tb == "" or (target == "" and board_cell.x < 0)):
		var ask: Dictionary = _village_ask()
		if not ask["ready"]:
			var farm_first: Dictionary = _farm_beside("village|" + next, village_done * 1000 + int(ask["have"]))
			if not farm_first.is_empty():
				return farm_first
		return _village_card(next)
	if tb == "":
		return {}
	if board_cell.x >= 0:
		var at: Vector2 = World.cell_to_world(board_cell)
		if cargo_ready:
			return {"text": "Загрузи котолёт у доски" if has_rocket else "Построй котолёт у доски", "have": 1,   # i18n: таблица
					"need": 1, "icon": IDs.I.STORAGE, "at": at, "title": title, "detail": Tr.s("Груз собран · открой доску склада")}
		if store_chests().is_empty():
			return _store_item_card(IDs.I.CHEST, at, title)
		var item: int = _missing_icon()
		if not port_mode():
			var pick: int = _cargo_pick()
			if pick != IDs.I.NONE and not _cargo_carry():
				var farm_step: Dictionary = _farm_beside("cargo|" + tb, _cargo_gathered())
				if not farm_step.is_empty():
					return farm_step
				var send: Dictionary = _send_card() if _cargo_idle() >= CARGO_REMIND else {}
				if not send.is_empty():
					return send
				if not _cargo_waits():
					var parcel: Dictionary = CargoBuy.card(self, pick, _cargo_idle(), title)
					return parcel if not parcel.is_empty() else _cargo_card(pick, title)
			else:
				var ship: Dictionary = _send_card()
				if not ship.is_empty():
					return ship
		var bag: String = _cargo_in_bag()
		# Порт созвездия: это не стройка котолёта, а билет на готовый рейс.
		return {"text": "Неси билет в сундук порта" if port_mode() else "Неси груз на склад",   # i18n: таблица
				"have": cargo_lines_done(), "need": maxi(cargo_need.size(), 1),
				"counter": Tr.s("Билет") if port_mode() else Tr.s("Груз"),
				"icon": item, "at": at, "title": title, "detail": (Tr.s("В сундук · %s") if port_mode()
				else Tr.s("Открой доску · %s")) % bag if bag != "" else
				Tr.s("В сундук · %s %d/%d") % [Tr.s(DB.item_name(item)), int(cargo_have.get(item, 0)),
				int(cargo_need.get(item, 0))]}
	if not (always or has_rocket or flights > 0 or biome != Biomes.MEADOW):
		return {}
	if not has_rocket and visited.has(tb) and target == "":
		return {}   # новых биомов нет (только обратные рейсы) — карточка о другом
	# Склад ещё не начат, а начатому хозяйству не хватает сундука или копилки: сначала они.
	var farm: Dictionary = FarmGoal.card(Game.player)
	if not farm.is_empty():
		store_step = int(farm["item"])
		return farm
	# Шаг к складу стоит пять минут: предложить следующую постройку хозяйства.
	var first: Dictionary = FarmGoal.first(Game.player)
	if not first.is_empty():
		store_step = int(first["item"])
		return first
	return _store_item_card(IDs.I.STORAGE, World.cell_to_world(Game.base_mark_cell()), title)


## Куда позвать, чем бы ни был занят хозяин: и у склада, и пока котолёт ждёт ядра и дуг. {} — некуда.
func _home_call() -> Dictionary:
	# Место ждёт первого работника, а ниндзя рядом или вот-вот придут: до рассвета — об этом.
	var hand: Dictionary = FarmGoal.hire(Game.player)
	if not hand.is_empty():
		return hand
	# Игрок поставил призрак схемы: карточка ведёт за её деталями.
	var step: Dictionary = SchemeGoal.build(Game.player)
	if step.is_empty():
		# Стук и история, а двор зарабатывает и рыбки копятся — ярмарка, учёба и памятник: на минуту раз в день.
		step = FarmGoal.early(Game.player)
	if not step.is_empty():
		store_step = int(step["item"])
	return step


## Рядом с грузом и поручениями карточка ведёт и хозяйство (FarmGoal.beside); {} — остаётся им.
func _farm_beside(what: String, done: int) -> Dictionary:
	var step: Dictionary = FarmGoal.beside(Game.player, what, done)
	if not step.is_empty():
		store_step = int(step["item"])
	return step


## Сколько груза собрано по всем строкам, лишнее не в счёт (_cargo_pick только что пересчитал).
func _cargo_gathered() -> int:
	var n: int = 0
	for id in cargo_need:
		n += mini(int(_cargo_sum.get(id, 0)), int(cargo_need[id]))
	return n


## Поручения жителей открывают следующий мир. Собранное в рюкзаке на чьё-то поручение — «Отнеси
## жителям», стрелка к этому жителю, счёт поручений. Нечего нести — «Собери припасы»: счёт
## собранного, строкой ниже — где взять, стрелка к растению, с которого это берут. Запись прогона
## ребёнка 19.12.2026: 56 минут в Снегу карточка стояла на «Бревно ×7 · Поручения 0/5» и вела к
## Бабушке — срубленная ёлочка счёт не меняла, а медная руда для Рыжика уже лежала в рюкзаке.
func _village_card(next: String) -> Dictionary:
	var ask: Dictionary = _village_ask()
	var card: Dictionary = _errand_card(ask, Tr.s("Маршрут в «%s»") % dest_shown(next),
			"%s %d/%d" % [Tr.s("Поручения"), village_done, Biomes.TASKS_TO_OPEN])
	if ask["ready"]:
		card.merge({"have": village_done, "need": Biomes.TASKS_TO_OPEN, "counter": Tr.s("Поручения")})
	return card


## Первое поручение в этом мире (FarmGoal): жители ещё не знакомы, а от знакомства открывается рецепт
## прилавка. Те же шаги, что у маршрута, — своё название и ради чего. "done" — для счёта «дело
## сдвинулось»: всегда меньше нуля, шаги самого прилавка считаются дальше. {} — в мире нет жителей.
func meet_card() -> Dictionary:
	var ask: Dictionary = _village_ask()
	if ask.is_empty() or int(ask["who"]) >= World.village_npcs.size():
		return {}
	var why: String = Tr.s("Откроет рецепт прилавка")
	var card: Dictionary = _errand_card(ask, Tr.s("Жители ждут помощи"), why)
	if ask["ready"]:
		return card.merged({"detail": "%s · %s" % [card["detail"], why], "done": -1}, true)
	return card.merged({"done": mini(int(ask["have"]), 998) - 1000})


## Карточка поручения ask (_village_ask): что собрать или кому отнести. end — конец строки под
## «Собери»: у «Отнеси» своё дописывает тот, кто спросил.
func _errand_card(ask: Dictionary, title: String, end: String) -> Dictionary:
	var who: int = ask["who"]
	var item: int = ask["item"]
	var left: int = ask["left"]
	var item_name: String = Tr.s(DB.item_name(item))
	if ask["ready"]:
		var home := Vector2.INF
		if who < World.village_npcs.size() and is_instance_valid(World.village_npcs[who]):
			home = World.village_npcs[who].home
		var give: String = Tr.s("Поручение · %s") % Village.shown_name(who)
		var climb: String = _way_words(home)
		return {"text": "%s · %s ×%d" % [Tr.s("Отнеси жителям"), item_name, left], "icon": item, "at": home,
				"title": title, "detail": "%s · %s" % [climb, give] if climb != "" else give}
	var stored: Dictionary = FarmGoal.from_chest(item, left - int(ask["have"]))
	if not stored.is_empty():
		return stored.merged({"title": title, "have": ask["have"], "need": left,
				"detail": " · ".join(PackedStringArray([stored["detail"], Village.shown_name(who), end]))}, true)
	var plant: Plant = _nearest_source_plant(item)
	var how: String = _source_words(item, plant)
	var parts: PackedStringArray = []
	if how != "":
		parts.append(how)
	var tail: PackedStringArray = [Village.shown_name(who), end]
	parts.append_array(tail)
	return _with_make({"text": "%s · %s" % [Tr.s("Собери припасы"), item_name], "icon": item,
			"have": ask["have"], "need": left, "at": _source_at(item, plant), "title": title, "detail": " · ".join(parts)},
			item, left - int(ask["have"]), plant, tail)


## Житель на острове или в пещере, а герой ещё нет: стрелка ведёт к лиане (World.way_to) — сказать,
## что дальше по ней. "" — идти прямо.
func _way_words(home: Vector2) -> String:
	if home == Vector2.INF or Game.player == null or not is_instance_valid(Game.player):
		return ""
	var here: Vector2i = World.world_to_cell(Game.player.global_position)
	var goal: Vector2i = World.world_to_cell(home)
	var step: Vector2i = World.way_to(here, goal)
	if step == goal:
		return ""
	if step == World.way_down(here):   # уже на лиане с острова, а дело — внизу
		return Tr.s("Вниз по лиане")
	if World.way_from_mine(here):
		return Tr.s("Наверх, к лиане")
	return Tr.s("Вверх по лиане") if World.way_up(here) else Tr.s("Вниз по лиане")


## Строка шага detail с дорогой к его месту at: «Вниз по лиане · Сруби дерево и подбери брёвна».
## Дерево — на траве, котик — на острове Мурграда: стрелка вела к верху лианы, а карточка о спуске
## молчала — шаг с края стоил двадцати четырёх клеток падения («Снег», сид 4242, #1516).
func way_detail(detail: String, at: Vector2) -> String:
	var way: String = _way_words(at)
	if way == "" or detail.begins_with(way):
		return detail
	return "%s · %s" % [way, detail] if detail != "" else way


## Из чего делать предмет item, если делают его лапками, а нужно ещё left штук: {make — рецепт, на
## который уже хватает} или {raw, have, need — первое недостающее сырьё}. Недостающее сначала то,
## что ближе к траве: уголь — по дороге к кристаллу. {} — предмет растёт, копается или ждёт чертежа.
## Замер 24.12.2026: у фонаря, стекла и слитков карточка груза называла только состав — «Сделай
## лапками: кристалл глитча ×1, уголь ×1», без счёта, глубины и стрелки, хотя для руды они есть.
## keep — сырьё, что само стоит в списке груза, не тратить (_kept). Грядка — раньше брёвен груза:
## волокно на ней растёт, пока собирают остальное.
func _make_step(item: int, left: int, depth: int = 0, keep: bool = false) -> Dictionary:
	if item == IDs.I.SPORE_FIBER and _bed() == null and _in_bag(IDs.I.SPORE_BED) == 0:
		var bed: Dictionary = _make_step(IDs.I.SPORE_BED, 1, depth)
		return bed if bed.is_empty() else {"to": IDs.I.SPORE_BED}.merged(bed)
	if item == IDs.I.SPORE_FIBER and BeamGoal.wants_collector(Game.player, _bed()):   # грядка стоит в темноте
		var lamp: Dictionary = _make_step(IDs.I.COLLECTOR, 1, depth)
		return lamp if lamp.is_empty() else {"to": IDs.I.COLLECTOR, "why": SporeBed.ST_DARK}.merged(lamp)
	var recipe: Dictionary = ItemNotes.recipe_of(item)
	if recipe.is_empty() or left <= 0 or OreGoal.is_ore(item) \
			or (Game.blueprint_name(item) != "" and not Game.has_blueprint(item)):
		return {}
	var times: int = ceili(float(left) / float(maxi(1, int(recipe["amount"]))))
	var best: Dictionary = {}
	var best_deep: int = 1 << 30
	for id in recipe["in"]:
		var need: int = int(recipe["in"][id]) * times + (_kept(int(id)) if keep else 0)
		var have: int = _in_bag(int(id))
		if have >= need:
			continue
		var box: Chest = own_chest(int(id), need - have)
		if box != null:   # лежит в своём сундуке — раньше любой добычи
			return {"raw": int(id), "have": have, "need": need, "box": box}
		var step: Dictionary = _make_step(int(id), need - have, depth + 1, keep) if depth < MAKE_DEPTH else {}
		if step.is_empty():
			step = {"raw": int(id), "have": have, "need": need}
		var deep: int = _raw_depth(int(step["raw"])) if step.has("raw") else -1
		if deep < best_deep:
			best = step
			best_deep = deep
	return best if not best.is_empty() else {"make": item, "times": times * int(recipe["amount"])}


## Сколько предмета id из рюкзака ещё понадобится самому списку груза. Прогон «Снега» 24.12.2026 (сид
## 777, #1516): «Кристалл глитча — на груз хватит!», а следующая карточка велела сделать из них
## фонари — и строка кристаллов снова стала неполной, снова вниз.
func _kept(id: int) -> int:
	return maxi(0, int(cargo_need.get(id, 0)) - int(cargo_have.get(id, 0)))


## Ближайшая к герою споровая грядка: волокно растёт только на ней. null — в мире её нет.
func _bed() -> SporeBed:
	var best: SporeBed = null
	var best_d: float = INF
	var from: Vector2 = Game.player.global_position if is_instance_valid(Game.player) else Vector2.ZERO
	for cell in World.machines:
		var bed := World.machines[cell] as SporeBed
		if bed != null and bed.global_position.distance_squared_to(from) < best_d:
			best = bed
			best_d = bed.global_position.distance_squared_to(from)
	return best


func _raw_depth(item: int) -> int:
	if not OreGoal.is_ore(item) or Game.player == null or not is_instance_valid(Game.player):
		return 0
	return OreGoal.depth_from(item, World.world_to_cell(Game.player.global_position).x)


## Карточка card зовёт за предметом item (ещё left штук), а растёт он не на кусте: сырьё для него — со
## счётом, глубиной и стрелкой; сырья хватает — «Открой рецепт на карточке», и тап его открывает.
## tail — что в строке после этого; keep — см. _make_step; known — шаг уже посчитан (SchemeGoal).
func _with_make(card: Dictionary, item: int, left: int, plant: Plant, tail: PackedStringArray,
		keep: bool = false, known: Dictionary = {}) -> Dictionary:
	var step: Dictionary = known
	if step.is_empty() and plant == null:
		step = _make_step(item, left, 0, keep)
	if step.is_empty():
		return FarmGoal.gather_or_free(Game.player, card)
	var words: PackedStringArray = []
	if step.has("make"):
		var part: int = int(step["make"])
		card["make"] = part
		words.append(Tr.s("Открой рецепт на карточке") if part == item else
				Tr.cap(Tr.s("сделай лапками: %s") % ("%s ×%d" % [Tr.lower(Tr.s(DB.item_name(part))), int(step["times"])])))
	else:
		var raw: int = int(step["raw"])
		words.append("%s %d/%d" % [Tr.s(DB.item_name(raw)), int(step["have"]), int(step["need"])])
		var box: Chest = step.get("box")
		if box != null:
			words.append(Tr.s("Лежит в твоём сундуке: %d") % _in_box(box, raw))
			card["at"] = World.cell_to_world(box.cell)
		else:
			var bush: Plant = _nearest_source_plant(raw)
			var how: String = _source_words(raw, bush)
			if how != "":
				words.append(how)
			card["at"] = _source_at(raw, bush)
		var lost: Dictionary = FarmGoal.gather_or_free(Game.player, {"icon": raw})
		if lost.size() > 1:   # сырьё лежит под лапами, а рюкзак полон
			return card.merged(lost, true)
	# Грядка уже стоит — зачем ей ещё и коллектор. Не первым: телефон обрезает строку справа.
	if step.has("why"):
		words.append(Tr.s(String(step["why"])))
	words.append_array(tail)
	# Медь и брёвна — не на волокно, а на грядку или коллектор для него.
	if step.has("to") and step.get("make") != step["to"]:
		words[0] = "%s: %s" % [Tr.s(DB.item_name(int(step["to"]))), Tr.lower(words[0].left(1)) + words[0].substr(1)]
	card["detail"] = " · ".join(words)
	return card


## Как добыть предмет — с заглавной, для строки под целью: подсказка растения, где он растёт, или
## «как добыть» из журнала предметов. "" — сказать нечего.
func _source_words(item: int, plant: Plant) -> String:
	if item == IDs.I.LOG and _far_with_seed(plant):
		return Tr.s("Деревья далеко · посади семечко")
	if item == IDs.I.SPORE_FIBER:
		var bed: SporeBed = _bed()
		if bed == null:
			return "%s: %s" % [Tr.s(DB.item_name(IDs.I.SPORE_BED)), Tr.lower(ItemNotes.about(IDs.I.SPORE_BED)
					if _in_bag(IDs.I.SPORE_BED) > 0 else ItemNotes.how_to_get(IDs.I.SPORE_BED))]
		return String(BeamGoal.card(Game.player, bed)["detail"])
	if plant != null and Plant.info(plant.kind).has("hint"):
		return Tr.cap(Tr.s(String(Plant.info(plant.kind)["hint"])))   # боровики под ёлками, а не гигантский гриб
	return Tr.cap(OreGoal.words(Game.player, item) if OreGoal.is_ore(item) else ItemNotes.how_to_get(item))


## Сколько брёвен дадут молодые деревья не дальше FAR_TREE клеток от from, когда вырастут.
func _growing_logs(from: Vector2i) -> int:
	var n: int = 0
	for plant: Plant in World.plants:
		if is_instance_valid(plant) and plant.alive and not plant.grown() and not plant.no_chop \
				and absi(World.world_to_cell(plant.global_position).x - from.x) <= FAR_TREE:
			n += _log_yield(plant.kind)
	return n


## Сколько брёвен падает со взрослого дерева вида kind: у гигантского гриба — ножка (extra), а не шляпки.
static func _log_yield(kind: String) -> int:
	var info: Dictionary = Plant.info(kind)
	var n: int = int(info["logs"]) if int(info.get("log_item", IDs.I.LOG)) == IDs.I.LOG else 0
	for pair in info.get("extra", []):
		if int(pair[0]) == IDs.I.LOG:
			n += int(pair[1])
	return n


## Рядом всё вырублено: до ближнего дерева больше FAR_TREE клеток (или деревьев нет вовсе), а в рюкзаке
## лежит семечко дерева. Прогон «Снега» 23.12.2026: за одиннадцатым бревном из тридцати карточка увела
## за 319 клеток, с шишками в рюкзаке.
func _far_with_seed(plant: Plant) -> bool:
	var hero = Game.player
	if hero == null or not is_instance_valid(hero) or hero.inv == null:
		return false
	if plant != null and World.way_steps(World.world_to_cell(hero.global_position),
			World.world_to_cell(plant.global_position)) <= FAR_TREE:
		return false
	for seed_id in Plant.SEED_KIND:
		if _log_yield(String(Plant.SEED_KIND[seed_id])) > 0 and hero.inv.count_of(int(seed_id)) > 0:
			return true
	return false


## Куда стрелка за предметом: растение, виденная жила, край мостовой или никуда (Vector2.INF).
func _source_at(item: int, plant: Plant) -> Vector2:
	if item == IDs.I.SPORE_FIBER:
		var bed: SporeBed = _bed()
		return BeamGoal.card(Game.player, bed)["at"] if bed != null else Vector2.INF
	return plant.reach_point() if plant != null else OreGoal.aim_at(Game.player, item)


## Груз ещё собирают: одна строка списка, счёт вместе с рюкзаком, стрелка к растению, с которого
## это берут. Раньше карточка всю сборку стояла на «Неси груз на склад 0/7 · Бревно 0/30» и вела к
## доске: в прогоне от 23.12.2026 — семь минут подряд, с 28 брёвнами в рюкзаке.
func _cargo_card(item: int, title: String) -> Dictionary:
	var box: Chest = cargo_chest(item)
	if box != null:
		var count: String = Tr.s("собрано %d/%d") % [cargo_lines_covered(), cargo_need.size()]
		return {"text": "%s · %s" % [Tr.s("Собери груз"), Tr.s(DB.item_name(item))],
				"icon": item, "have": _cargo_total(item), "need": int(cargo_need[item]),
				"at": World.cell_to_world(box.cell), "title": title,
				"detail": "%s · %s" % [Tr.s("Лежит в твоём сундуке: %d") % _in_box(box, item),
				Tr.s("там кнопка «Груз на склад»") if cargo_source(box, Game.player) else count]}
	var plant: Plant = _nearest_source_plant(item)
	var parts: PackedStringArray = []
	var how: String = _source_words(item, plant)
	if how != "":
		parts.append(how)
	var tail: PackedStringArray = [Tr.s("собрано %d/%d") % [cargo_lines_covered(), cargo_need.size()]]
	parts.append_array(tail)
	return _with_make({"text": "%s · %s" % [Tr.s("Собери груз"), Tr.s(DB.item_name(item))],
			"icon": item, "have": _cargo_total(item), "need": int(cargo_need[item]),
			"at": _source_at(item, plant), "title": title, "detail": " · ".join(parts)},
			item, int(cargo_need[item]) - _cargo_total(item), plant, tail, true)


## Склад далеко, а рядом свой сундук, и с ним и рюкзаком закрывается хотя бы одна строка груза: карточка зовёт
## к сундуку, а не к доске — оттуда груз уедет сам. {} — нести к доске (она близко, такого сундука нет).
func _send_card() -> Dictionary:
	var hero = Game.player
	if hero == null or not is_instance_valid(hero) or hero.inv == null:
		return {}
	var here: Vector2i = World.world_to_cell(hero.global_position)
	if maxi(absi(here.x - board_cell.x), absi(here.y - board_cell.y)) <= CARGO_CHEST_NEAR:
		return {}
	var best: Chest = null
	var best_far: int = CARGO_CHEST_NEAR + 1
	for c: Vector2i in World.machines:
		var far: int = maxi(absi(c.x - here.x), absi(c.y - here.y))
		if far >= best_far:
			continue
		var box := World.machines[c] as Chest
		if cargo_source(box, hero) and cargo_closes(box):
			best = box
			best_far = far
	if best == null:
		return {}
	return {"text": "Отправь груз на склад", "have": cargo_lines_done(), "need": maxi(cargo_need.size(), 1),   # i18n: таблица
			"counter": Tr.s("Груз"), "icon": _missing_icon(), "at": World.cell_to_world(best.cell),
			"title": "Открой сундук — там жёлтая кнопка", "send": true,   # i18n: таблица
			"detail": Tr.s("Открой сундук: кнопка «Груз на склад» · %s") % cargo_words([best])}


## Закроет ли строку груза то, что лежит в сундуке box и в рюкзаке вместе.
func cargo_closes(box: Chest) -> bool:
	for id in cargo_need:
		var short: int = int(cargo_need[id]) - int(cargo_have.get(id, 0))
		if short > 0 and _in_bag(int(id)) + _in_box(box, int(id)) >= short:
			return true
	return false


## Свой сундук, где лежит недостающий груз id (null — такого нет): ближний к герою. Игра ребёнка 24.12.2026:
## карточка двенадцать минут звала копать камень, «60/80», а в сундуке у его дома лежало 67 камней; туда же
## складывает руду «Заводной шахтёр». Склад уже в счёте, ящики заказа и запроса — для своих дел.
## Клиент знает сундуки, у которых уже был: хост шлёт содержимое тем, кто рядом.
func cargo_chest(id: int) -> Chest:
	return own_chest(id, int(cargo_need.get(id, 0)) - _cargo_total(id))


## Свой сундук, где лежит предмет id, которого не хватает left штук: с полным недостатком — подальше,
## с заметной частью — рядом. Ближний раньше дальнего. Сундуки склада не в счёт: там уже груз. null — нет.
## Запись прогона ребёнка 25.12.2026: в рюкзаке 4 бревна из 6, ещё 4 — в сундуке под лапами, а
## карточка десять минут вела рубить дерево за 55 клеток.
func own_chest(id: int, left: int) -> Chest:
	var hero = Game.player
	if left <= 0 or hero == null or not is_instance_valid(hero):
		return null
	var here: Vector2i = World.world_to_cell(hero.global_position)
	var best: Chest = null
	var best_far: int = CARGO_CHEST_FAR + 1
	for c: Vector2i in World.machines:
		# Снесённая постройка доживает в словаре до конца кадра: сначала «жива ли», потом «сундук ли».
		var built = World.machines[c]
		if not is_instance_valid(built) or not (built is Chest):
			continue
		var box: Chest = built
		# is_empty у клиента — по слову хоста: взятое другими из памяти клиента само не пропадает.
		if box.owner_uid < 0 or box.is_empty() or not box.calls_to(hero):
			continue
		if board_cell.x >= 0 and maxi(absi(c.x - board_cell.x), absi(c.y - board_cell.y)) <= STORE_RADIUS:
			continue
		var far: int = maxi(absi(c.x - here.x), absi(c.y - here.y))
		if far >= best_far:
			continue
		var n: int = _in_box(box, id)
		if n >= left or (n >= CARGO_CHEST_PART and far <= CARGO_CHEST_NEAR):
			best = box
			best_far = far
	return best


static func _in_box(box: Chest, id: int) -> int:
	var n: int = 0
	for s in box.slots:
		if s != null and s.id == id:
			n += s.count
	return n


static func _in_boxes(boxes: Array, id: int) -> int:
	var n: int = 0
	for box: Chest in boxes:
		n += _in_box(box, id)
	return n


## Сколько груза id ещё копать: ни на складе, ни в рюкзаке, ни в своём сундуке его нет (0 — хватает или
## список не собирают).
func cargo_to_dig(id: int) -> int:
	if board_cell.x < 0 or cargo_ready or port_mode() or is_loaded():
		return 0
	var left: int = maxi(0, int(cargo_need.get(id, 0)) - _cargo_total(id))
	var box: Chest = cargo_chest(id) if left > 0 else null
	return left if box == null else maxi(0, left - _in_box(box, id))


## Чьё поручение на карточке: {who, item, left — сколько ещё нужно, have — сколько в рюкзаке, ready}.
## Первым — житель, на чьё поручение в рюкзаке уже хватает; иначе — тот, кому помогали меньше
## всех (поручения первого круга легче следующих). При равенстве — сначала то, что растёт в этом
## мире, а руда и поделки — потом: в «Снеге» карточка после брёвен звала в шахту за медью без
## стрелки, хотя цветы для Мятки цвели рядом (прогон от 23.12.2026). Дальше — по порядку, с Бабушки.
func _village_ask() -> Dictionary:
	var hero = Game.player
	var bag: Inventory = hero.inv if hero != null and is_instance_valid(hero) else null
	var pick: Dictionary = {}
	for i in mini(Game.village.size(), Village.count()):
		var level: int = int(Game.village[i][0])
		var quest: Dictionary = Village.quest(i, level)
		var left: int = int(quest["need"]) - int(Game.village[i][1])
		var have: int = bag.count_of(int(quest["item"])) if bag != null else 0
		var ready: bool = have >= left
		var grows: bool = _grows_here(int(quest["item"]))
		var sooner: bool = pick.is_empty() or (ready and not pick["ready"])
		if not sooner and ready == pick["ready"]:
			sooner = level < int(pick["level"]) or (level == int(pick["level"]) and grows and not pick["grows"])
		if sooner:
			pick = {"who": i, "item": int(quest["item"]), "left": left, "have": have, "ready": ready, "level": level,
					"grows": grows}
	return pick


## Есть ли в мире растение, с которого берут предмет item. Спелость не спрашиваем: обобранный куст
## через полминуты снова в цвету, а карточка не должна тем временем перескочить в шахту и обратно.
func _grows_here(item: int) -> bool:
	for plant: Plant in World.plants:
		if not is_instance_valid(plant) or not plant.alive:
			continue
		var kind: Dictionary = Plant.info(plant.kind)
		if int(kind["item"]) == item:
			return true
		if not plant.no_chop and (int(kind["seed"]) == item or (item == IDs.I.LOG and int(kind["logs"]) > 0)):
			return true
	return false


## Ближайшее к герою растение (по шагам, с подъёмом в спрятанный Мурград), с которого берут предмет item: брёвна — любое дерево, плоды —
## растение, на котором они созрели, семечки и споры — дерево, которое рубят. null — не с растений.
func _nearest_source_plant(item: int) -> Plant:
	var hero = Game.player
	if hero == null or not is_instance_valid(hero):
		return null
	if item == IDs.I.LOG:
		return _nearest_log_plant(hero.global_position)
	var best: Plant = null
	var distance: int = 1 << 30
	var here: Vector2i = World.world_to_cell(hero.global_position)
	for plant: Plant in World.plants:
		if not is_instance_valid(plant) or not plant.grown():
			continue
		var kind: Dictionary = Plant.info(plant.kind)
		var ripe: bool = int(kind["item"]) == item and Game.flora_at(plant.index) > 0
		if not ripe and (int(kind["seed"]) != item or plant.no_chop):
			continue
		var d: int = World.way_steps(here, World.world_to_cell(plant.global_position))
		if d < distance:
			best = plant
			distance = d
	return best


## Ядра у котолёта нет: карточка — по тому, где оно (#1501). Раньше она всегда звала «Поставь
## ядро у котолёта» и вела к котолёту. В записи прогона ребёнка ядра не было ни в рюкзаке, ни в
## мире — он простоял шесть с половиной минут; поставленное раньше у базы ядро карточка тоже
## не замечала. Стоит далеко — перенести (стрелка к ядру); в рюкзаке — поставить у котолёта; в
## сундуке — взять (стрелка к ближайшему); нигде — сделать (тап по карточке — рецепт).
func _core_card(door: Vector2, title: String) -> Dictionary:
	var icon: int = IDs.I.RAINBOW_CORE
	if Game.core_placed():
		return {"text": "Перенеси ядро к котолёту", "icon": icon, "at": World.cell_to_world(Game.core_cell),   # i18n: таблица
				"title": title, "detail": Tr.s("Забери ядро и поставь не дальше %d клеток от котолёта") % CORE_NEAR}
	var p = Game.player
	if p != null and is_instance_valid(p) and p.inv.count_of(icon) > 0:
		return {"text": "Поставь ядро у котолёта", "icon": icon, "at": door, "title": title,   # i18n: таблица
				"detail": Tr.s("Радужное ядро — не дальше %d клеток · %s") % [CORE_NEAR, fort_text()]}
	if p != null and is_instance_valid(p):
		var lost: Dictionary = FarmGoal._lost(p, icon)
		if not lost.is_empty():
			return {"title": title, "icon": icon}.merged(lost)
	var from: Vector2 = p.global_position if p != null and is_instance_valid(p) else door
	var chest: Vector2i = chest_with(icon, from)
	if chest.x >= 0:
		return {"text": "Возьми ядро из сундука", "icon": icon, "at": World.cell_to_world(chest), "title": title,   # i18n: таблица
				"detail": Tr.s("Потом поставь его у котолёта: не дальше %d клеток") % CORE_NEAR}
	return {"text": "Сделай Радужное ядро", "icon": icon, "title": title,   # i18n: таблица
			"detail": Tr.s("Открой рецепт на карточке")}


## Ближайший к точке from сундук, из которого герой возьмёт предмет item (Chest.calls_to); нет — (−1, −1).
func chest_with(item: int, from: Vector2) -> Vector2i:
	return chest_with_any([item], from)[0]


## То же для любого из предметов items — [клетка, предмет], а сундуки обходим один раз.
func chest_with_any(items: Array, from: Vector2) -> Array:
	var best: Array = [Vector2i(-1, -1), IDs.I.NONE]
	var best_d: float = INF
	for c in World.machines:
		var m = World.machines[c]
		if not is_instance_valid(m) or not (m is Chest) or not (m as Chest).calls_to(Game.player):
			continue
		for s in (m as Chest).slots:
			if s != null and s.count > 0 and items.has(s.id):
				var d: float = World.cell_to_world(c).distance_squared_to(from)
				if d < best_d:
					best_d = d
					best = [c, s.id]
				break
	return best


## Следующее доступное действие для склада. Количество берём из рецепта и рюкзака
## местного героя, груз после постройки считается отдельно по общим сундукам.
func _store_item_card(item: int, at: Vector2, title: String) -> Dictionary:
	store_step = item
	var p = Game.player
	if not is_instance_valid(p):
		return {}
	var board := item == IDs.I.STORAGE
	if p.inv.count_of(item) > 0:
		return {"text": "Поставь доску склада" if board else "Поставь сундук у доски", "icon": item, "at": at,   # i18n: таблица
				"title": title, "detail": Tr.s("Доска и сундук — в пределах %d клеток") % STORE_RADIUS}
	# Рюкзак полон — готовая доска упала под ноги: забрать её, а не рубить деревья на вторую. В «Снеге»
	# (сид 777, #1516) карточка откатывалась с «Сделай доску склада» на «Собери брёвна» 3/6.
	var lost: Dictionary = FarmGoal._lost(p, item)
	if not lost.is_empty():
		return {"title": title, "icon": item}.merged(lost)
	var stored: Dictionary = FarmGoal.from_chest(item, 1)
	if not stored.is_empty():
		return stored.merged({"title": title})
	var inputs: Dictionary = DB.find_recipe_for(item)["in"]
	var logs: int = p.inv.count_of(IDs.I.LOG)
	if logs < int(inputs.get(IDs.I.LOG, 0)):
		stored = FarmGoal.from_chest(IDs.I.LOG, int(inputs[IDs.I.LOG]) - logs)
		if not stored.is_empty():
			return stored.merged({"title": title, "have": logs, "need": inputs[IDs.I.LOG]})
		var tree: Plant = _nearest_log_plant(p.global_position)
		var action := "Собери брёвна для склада"   # i18n: таблица
		var hint := Tr.s("Сруби дерево и подбери брёвна")
		if tree != null and tree.kind == "mushroom":
			hint = Tr.s("Сруби гигантский гриб и подбери брёвна")
		# Как рубить — пока герой не срубил первое дерево (#1475): у знающего карточка не мигает
		# у каждого ствола (запись прогона ребёнка: пятьдесят смен за одиннадцать минут).
		if tree != null and int(p.trees_chopped) == 0 \
				and tree.global_position.distance_to(p.global_position) <= Player.CHOP_REACH:
			# Целой фразой: где держать — на стволе или на грибе — по-разному на каждом языке.
			var mushroom: bool = tree.kind == "mushroom"
			if UI.touch_on:
				action = "«Копать» — держи палец на грибе" if mushroom else "«Копать» — держи палец на стволе"   # i18n: таблица
			else:
				action = "Зажми левую кнопку мыши на грибе" if mushroom else "Зажми левую кнопку мыши на стволе"   # i18n: таблица
		return FarmGoal.gather_or_free(p, {"text": action, "have": logs, "need": inputs[IDs.I.LOG], "icon": IDs.I.LOG,
				"at": tree.reach_point() if tree != null else Vector2.INF, "title": title, "detail": hint})
	var ingots: int = p.inv.count_of(IDs.I.COPPER_INGOT)
	var need: int = int(inputs[IDs.I.COPPER_INGOT])
	if ingots < need:
		lost = FarmGoal._lost(p, IDs.I.COPPER_INGOT)
		if not lost.is_empty():
			return {"title": title, "icon": IDs.I.COPPER_INGOT}.merged(lost)
		stored = FarmGoal.from_chest(IDs.I.COPPER_INGOT, need - ingots)
		if not stored.is_empty():
			return stored.merged({"title": title, "have": ingots, "need": need})
		var ore: int = p.inv.count_of(IDs.I.COPPER_ORE)
		var per_ingot: int = int(DB.find_recipe_for(IDs.I.COPPER_INGOT)["in"][IDs.I.COPPER_ORE])
		if ore < per_ingot:
			stored = FarmGoal.from_chest(IDs.I.COPPER_ORE, (need - ingots) * per_ingot - ore)
			if not stored.is_empty():
				return stored.merged({"title": title, "have": ore, "need": (need - ingots) * per_ingot})
			return FarmGoal.gather_or_free(p, {"text": "Добудь медную руду", "have": ore,   # i18n: таблица
					"need": (need - ingots) * per_ingot, "icon": IDs.I.COPPER_ORE, "title": title,
					"detail": Tr.s("Из руды сделай слитки для склада")})
		return {"text": "Сделай медный слиток", "have": ingots, "need": need,   # i18n: таблица
				"icon": IDs.I.COPPER_INGOT, "title": title, "detail": Tr.s("Открой рецепт на карточке")}
	return {"text": "Сделай доску склада" if board else "Сделай сундук", "icon": item, "title": title,   # i18n: таблица
			"detail": Tr.s("Открой рецепт на карточке")}


## Герой p сделал рецепт rec и потратил то, что копил к складу: карточка «Сейчас» вела к доске
## склада или к сундуку у неё (store_step), и того, что на них уже хватало, теперь не хватает.
## before — сколько каждого сырья рецепта было в рюкзаке до крафта. Строка для Tr.shown ("" —
## склад не задет). Только для своего героя: карточку считает каждый у себя. Запись прогона
## ребёнка 21.12.2026: карточка дошла до «Сделай доску склада» (брёвен 6/6), он сделал из брёвен
## доски — и цель молча откатилась на «Собери брёвна для склада» 0/6, трижды за вечер.
func store_spent(p, rec: Dictionary, before: Dictionary) -> String:
	if store_step == IDs.I.NONE or p == null or p != Game.player or int(rec.get("out", -1)) == store_step:
		return ""
	var need_in: Dictionary = DB.find_recipe_for(store_step).get("in", {})
	for id in rec.get("in", {}):
		if not need_in.has(id):
			continue
		var need: int = int(need_in[id])
		var now: int = p.inv.count_of(int(id))
		if int(before.get(id, 0)) >= need and now < need:
			return Tr.pack("Для «%s» теперь не хватает: %s — %d из %d.", [Tr.word(DB.item_name(store_step)),
					Tr.word(DB.item_name(int(id))), now, need])
	return ""


## Ближайшее взрослое дерево, с которого падают брёвна. Яблоню двора у Большого дерева
## (ADR-012, этап Д3а) карточка рубить не зовёт: с неё Пушку яблочко, это занятие первой
## минуты, а ближе к лагерю деревьев нет — и первое же «Собери брёвна» вело её срубить
## (плейтест двора на телефоне, декабрь 2026). Срубить её можно и так — сам игрок.
func _nearest_log_plant(origin: Vector2) -> Plant:
	var best: Plant = null
	var distance: int = 1 << 30
	var here: Vector2i = World.world_to_cell(origin)
	for plant: Plant in World.plants:
		if not is_instance_valid(plant) or plant.no_chop or not plant.grown() or int(Plant.info(plant.kind)["logs"]) == 0:
			continue
		if plant == World.yard_apple:
			continue
		var d: int = World.way_steps(here, World.world_to_cell(plant.global_position))
		if d < distance:
			best = plant
			distance = d
	return best


## Картинка первой несобранной строки груза.
func _missing_icon() -> int:
	for id in cargo_need:
		if int(cargo_have.get(id, 0)) < int(cargo_need[id]):
			return int(id)
	return IDs.I.STORAGE


# ------------------------------------------------------------------ ВСЕЛЕННАЯ (этап 4)

## Сервер вселенной: те, кто на борту, улетают в процесс биома to — герой в общую папку,
## клиенту TRAVEL с портом. Котолёт улетает с ними (груз потрачен, бак пуст).
func _hop_aboard(to: String) -> void:
	if to == "":
		return
	Universe.add_route(to)
	visited = Universe.routes()
	Universe.ensure_running(to, home_seed, String(Net.session.get("session_name", "")))
	var sd: int = Biomes.world_seed(home_seed, to)
	var n: int = 0
	for p in Game.players:
		if p == null or not is_instance_valid(p) or bool(p.get("server_ghost")):
			continue
		var id: int = int(p.peer_id) if int(p.peer_id) > 0 else 1
		if not aboard.has(id) or id == Net.my_id():
			continue
		if rocket != null and is_instance_valid(rocket):
			_door_riders[id] = [rocket.door_pos() + Vector2(0.0, 4.0), Time.get_ticks_msec(), to]
		if int(p.net_uid) != 0:
			Universe.write_hero(int(p.net_uid), Save.hero_entry(p), to)
			# Герой теперь живёт там: этот мир его копию не хранит (NetCoop._on_left, #779).
			Universe.set_place(int(p.net_uid), to)
		Net.send(NetCodec.Msg.TRAVEL, NetCodec.encode_travel(sd, to, Universe.port_of(to)), id)
		n += 1
	print("ВСЕЛЕННАЯ: котолёт унёс %d в «%s» (порт %d)" % [n, Biomes.name_of(to), Universe.port_of(to)])
	aboard.clear()
	rocket_cell = Vector2i(-1, -1)
	loaded_for = ""
	fuel = 0.0
	fueling = false
	_sync_rocket_node()


## Сервер вселенной: герой игрока p живёт в биоме to, а вошёл игрок сюда напрямую («Найти
## игру», «По IP»). Отправить клиента следом — тем же кадром TRAVEL с портом, что и рейс.
## Процесс биома спит — будим его (дом вселенной не спит: его поднимает хозяин сервера).
## Кадр можно слать повторно: клиент, который уже в пути, его не слушает (_on_travel).
func send_after(p, to: String) -> void:
	if p == null or not is_instance_valid(p) or to == "" or int(p.peer_id) <= 1:
		return
	Universe.ensure_running(to, home_seed, String(Net.session.get("session_name", "")))
	Net.send(NetCodec.Msg.TRAVEL, NetCodec.encode_travel(Biomes.world_seed(home_seed, to), to, Universe.port_of(to),
			[], "", true), int(p.peer_id))


## Сервер биома: прилетели первые — котолёт садится у лагеря (бак пуст, трюм пуст).
func land_for_universe() -> void:
	_land_rocket()
	loaded_for = ""
	fuel = 0.0
	_state_t = 0.0


# ------------------------------------------------------------------ СОЗВЕЗДИЕ (ADR-009 § 8)

## Сервер мира в созвездии: те, кто на борту, улетают в соседний мир to («@имя»). В общую
## папку — запись о рейсе (Links.write_flight), клиенту — TRAVEL с адресами того мира. Героя
## с рюкзаком мир не отдаёт: он остаётся здесь, в парковке, и ждёт игрока обратно.
## Котолёт порта остаётся на площадке; построенный игроками улетает с экипажем.
func _hop_links(to: String) -> void:
	var card: Dictionary = Links.neighbor(to.substr(LINK.length()), true)
	var why: String = Links.why_not(card, aboard.size()) if not card.is_empty() else "спит"   # i18n: таблица
	if why != "":
		# Мир уснул или заполнился, пока шёл отсчёт: никто никуда не летит, билет цел.
		_link_title = ""
		# TRANSLATORS: мир соседа и почему рейса нет: «спит», «обновляется», «мест нет»
		_team_say(Tr.pack("Мир «%s» сейчас %s — котолёт вернулся. Билет остался в трюме.", [dest_word(to), Tr.word(why)]),
				Color(1.0, 0.7, 0.4))
		return
	var gives_return: bool = not free_leg
	var n: int = 0
	var shipped: int = 0
	for p in Game.players:
		if p == null or not is_instance_valid(p) or bool(p.get("server_ghost")):
			continue
		var id: int = int(p.peer_id) if int(p.peer_id) > 0 else 1
		if not aboard.has(id) or id == Net.my_id():
			continue
		# Герой остаётся в этом мире: его место — у дверцы, там его и застанет парковка.
		if rocket != null and is_instance_valid(rocket):
			_door_riders[id] = [rocket.door_pos() + Vector2(0.0, 4.0), Time.get_ticks_msec(), to]
		Links.write_flight(int(p.net_uid), String(card["id"]), gives_return)
		# Трюм: отсек улетающего — грузом в мир прилёта (WorldHold.ship).
		if hold.ship(p, card):
			shipped += 1
		Net.send(NetCodec.Msg.TRAVEL, NetCodec.encode_travel(0, String(card["biome"]), int(card["port"]),
				card["addrs"], String(card["name"])), id)
		Chronicle.note("out", Chronicle.nick_of(p), String(card["name"]))   # хроника мира: рейс отсюда
		n += 1
	print("СОЗВЕЗДИЕ: котолёт унёс %d в мир «%s»" % [n, String(card["name"])])
	# Груз ушёл в папку созвездия — мир сразу записывается: упади служба до рассвета, груз
	# лежал бы и там, и в трюме этого мира.
	if shipped > 0:
		Links.save_world("груз котолёта улетел")   # i18n: нет — повод для журнала сервера
	aboard.clear()
	loaded_for = ""
	free_leg = false
	if port_mode():
		return   # котолёт порта возвращается на площадку (Rocket._lift)
	rocket_cell = Vector2i(-1, -1)
	fuel = 0.0
	fueling = false
	_sync_rocket_node()


## Сервер мира в созвездии: сюда летит рейс из мира from. Котолёт здесь уже стоит (порт или
## свой) — прилетевшие выйдут у его дверцы. Не стоит — садится прилетевший: бак полон, а если
## рейс оплачен «туда и обратно» (paid_return) — в трюме билет обратно. Место ищет рядом с
## лагерем и ничего не расчищает; негде — котолёт не остаётся, герой выйдет там, где стоял.
func land_for_links(from: String, paid_return: bool) -> void:
	if rocket_cell.x >= 0 or not Net.is_authority():
		return
	ensure_port()
	if rocket_cell.x >= 0:
		return
	var near: Vector2i = World.world_to_cell(World.spawn_point)
	if World.beacon_cell.x >= 0:
		near.x = World.beacon_cell.x   # середина лагеря: от неё и считаем край его площадки
	var pad: Vector2i = Vector2i(-1, -1)
	# Сначала — рядом с лагерем, а не на его площадке: там строят базу и ставят ядро. Места
	# снаружи нет — тогда уж в самом лагере.
	var rings: Array = range(LINK_PAD_CAMP, LINK_PAD_SEARCH + 1)
	rings.append_array(range(2, LINK_PAD_CAMP))
	for r in rings:
		for sgn in [1, -1]:
			if pad.x < 0:
				pad = _pad_at_column(near.x + int(r) * sgn, near.y)
	if pad.x < 0:
		print("СОЗВЕЗДИЕ: котолёту негде сесть у лагеря — обратного рейса не будет")
		return
	rocket_cell = pad
	rocket_build = 1.0
	fuel = 1.0
	fueling = false
	loaded_for = ""
	free_leg = false
	_sync_rocket_node()
	links = Links.brief()
	var back: String = LINK + from
	if can_fly_to(back):
		target = back
		if paid_return:
			loaded_for = back
			free_leg = true
	_state_t = 0.0
	changed.emit()


## Клиент: рейс в соседний мир созвездия — адреса того мира по порядку (Links.order_addrs),
## а не ответит ни один — обратно туда, откуда летел.
func _start_link_hop(d: Dictionary) -> void:
	var here: String = String(Net.session.get("host_ip", "127.0.0.1"))
	var here_port: int = int(Net.session.get("port", Net.GAME_PORT))
	var list: Array = Links.order_addrs(d.get("hosts", []), int(d.get("port", 0)), here)
	if list.is_empty():
		return
	_link_title = String(d.get("world", ""))
	_hop = {"list": list, "tries": 0, "t": 0.6, "link": true, "back": [here, here_port],
			"home": String(Net.session.get("session_name", ""))}
	_begin_hop()
	print("КОТОЛЁТ (клиент): рейс в мир «%s», адресов %d" % [_link_title, list.size()])


## Клиент: переподключиться к серверу биома to на том же адресе. after — это не рейс: сервер
## отправляет следом за героем, который живёт в том биоме (#779).
func _start_hop(port: int, to: String = "", after: bool = false) -> void:
	_hop = {"ip": String(Net.session.get("host_ip", "127.0.0.1")), "port": port, "tries": 0, "t": 0.6, "to": to,
			"after": after}
	_begin_hop()
	if after:
		print("КОТОЛЁТ (клиент): следом за героем — на порт %d" % port)
	else:
		print("КОТОЛЁТ (клиент): перелёт на порт %d" % port)


func _begin_hop() -> void:
	_client_flight = true
	if flight < 0.0:
		flight = SWAP_AT
	_await_snapshot = true
	_awaits_world = false
	_left_behind = false
	_take_heroes_out()
	Save.close_windows()
	Net.hopping = true
	# Отложенно: мы внутри разбора пакетов пира — закрывать его прямо здесь нельзя.
	Net.leave.call_deferred("перелёт котолёта")   # i18n: таблица — причина ухода: её покажет меню (Net.reason_shown)


func _tick_hop(delta: float) -> void:
	if Net.is_online():
		return
	_hop["t"] = float(_hop["t"]) - delta
	if float(_hop["t"]) > 0.0:
		return
	_hop["tries"] = int(_hop["tries"]) + 1
	_hop["t"] = 2.0
	if _hop.has("list"):
		_tick_link_hop()
		return
	if int(_hop["tries"]) > HOP_TRIES:
		_hop_give_up()
		return
	if Net.join(String(_hop["ip"]), int(_hop["port"])) != OK:
		_hop["t"] = 1.5


## Рейс созвездия: адреса мира назначения по кругу; не ответил ни один — летим обратно в
## мир отлёта (герой там ждёт у дверцы); не ответил и он — в меню.
func _tick_link_hop() -> void:
	var list: Array = _hop["list"]
	var limit: int = BACK_TRIES if bool(_hop.get("returning", false)) else list.size() * LINK_ROUNDS
	if int(_hop["tries"]) > limit:
		if bool(_hop.get("returning", false)):
			_hop_give_up()
			return
		print("КОТОЛЁТ (клиент): мир «%s» не ответил — возвращаемся" % _link_title)
		_hop["returning"] = true
		_hop["list"] = [_hop["back"]]
		_hop["tries"] = 1
		_link_title = String(_hop.get("home", ""))
		list = _hop["list"]
	var a: Array = list[(int(_hop["tries"]) - 1) % list.size()]
	if Net.join(String(a[0]), int(a[1])) != OK:
		_hop["t"] = 1.5


## Сервер биома ещё поднимается — попробовать снова.
func _on_hop_failed(_reason: String) -> void:
	if _hop.is_empty():
		return
	_hop["t"] = 1.5


func _hop_give_up() -> void:
	print("КОТОЛЁТ (клиент): сервер биома не ответил — в меню")
	_hop = {}
	_link_title = ""
	_arrive = {}
	Net.hopping = false
	_client_flight = false
	flight = -1.0
	_await_snapshot = false
	if ResourceLoader.exists("res://scenes/menu.tscn"):
		get_tree().change_scene_to_file.call_deferred("res://scenes/menu.tscn")


## Клиент вошёл на сервер биома: мир по сиду и биому из приветствия, дальше — снимок.
func _on_session_started() -> void:
	if _hop.is_empty() or not Net.is_client():
		return
	if bool(_hop.get("link", false)):
		_enter_linked_world()
		return
	_hop = {}
	Net.hopping = false
	var to: String = String(Net.session.get("biome", Biomes.MEADOW))
	var sd: int = int(Net.session.get("seed", World.world_seed))
	var fl_keep: float = flight
	var keep: Dictionary = _keep_global()
	var story = Game.mission if Game.first_flight() else null
	_clear_live_world()
	World.biome = to
	Game.reset_run()
	if story != null: Game.mission = story
	Threat.reset()
	Threat.set_process(false)
	if World.tilemap:
		World.tilemap.clear()
	World.generate(sd)
	_restore_global(keep)
	biome = to
	if not visited.has(to):
		visited.append(to)
	reset_world_keep_global()
	flight = maxf(fl_keep, SWAP_AT)
	_flown = flight
	_client_flight = true
	_await_snapshot = true
	Net.patient_peers(true)
	if Game.net_world != null and not Game.net_world.snapshot_applied.is_connected(_on_snapshot_after_travel):
		Game.net_world.snapshot_applied.connect(_on_snapshot_after_travel, CONNECT_ONE_SHOT)
	print("КОТОЛЁТ (клиент): вошёл в «%s», сид %d" % [Biomes.name_of(to), sd])


## Клиент вошёл на сервер соседнего мира созвездия (или вернулся в мир отлёта, если сосед не
## ответил). Это другой мир целиком: свой файл мира, свои правила, свои чертежи и свой герой.
## Поэтому с собой ничего не берём: файл мира — из приветствия, мир — по его сиду, остальное
## придёт снимком, как при обычном входе.
func _enter_linked_world() -> void:
	var returned: bool = bool(_hop.get("returning", false))
	_hop = {}
	Net.hopping = false
	var pack_err: String = WorldPack.apply_text(WorldPack.from_wire(String(Net.session.get("pack", ""))))
	if pack_err != "":
		print("МИР: файл хоста не применился: %s" % pack_err)
	var to: String = String(Net.session.get("biome", Biomes.MEADOW))
	var sd: int = int(Net.session.get("seed", World.world_seed))
	var fl_keep: float = flight
	var title: String = _link_title
	_clear_live_world()
	World.biome = to
	Game.reset_run()
	Threat.reset()
	Threat.set_process(false)
	if World.tilemap:
		World.tilemap.clear()
	World.generate(sd)
	Game.tasks_total = World.terminals.size()
	reset()
	_fresh_hero()
	flight = maxf(fl_keep, SWAP_AT)
	_link_title = title
	# Снимок мира несёт и состояние котолёта из файла (Save.apply → load_state): полёт и
	# название мира оно сотрёт. Что сказать на посадке, ждёт снимка отдельно.
	_arrive = {"title": title, "came": not returned}
	_client_flight = true
	_await_snapshot = true
	Net.patient_peers(true)
	if Game.net_world != null and not Game.net_world.snapshot_applied.is_connected(_on_snapshot_after_travel):
		Game.net_world.snapshot_applied.connect(_on_snapshot_after_travel, CONNECT_ONE_SHOT)
	print("КОТОЛЁТ (клиент): вошёл в мир «%s», сид %d" % [title, sd])


## Клиент: в соседнем мире у игрока другой герой. Свой — с пустыми лапами и стартовым набором,
## как при первом входе: если герой тут уже жил, хост пришлёт его рюкзак и место (парковка).
func _fresh_hero() -> void:
	var p = Game.player
	if p == null or not is_instance_valid(p):
		return
	p.load_state({"pos": World.spawn_point})
	var scene: Node = get_tree().current_scene
	if scene != null and scene.has_method("give_starter_kit"):
		scene.give_starter_kit(p)


# ------------------------------------------------------------------ СЕТЬ

func state_dict() -> Dictionary:
	return {"b": biome, "v": Array(visited), "hs": home_seed, "t": target, "bc": board_cell,
			"need": cargo_need, "have": cargo_have, "ready": cargo_ready, "rc": rocket_cell,
			"rb": snappedf(rocket_build, 0.05), "cd": snappedf(countdown, 0.25), "fl": flight >= 0.0,
			"ab": aboard_n, "al": alive_n, "wait": waiting_for, "vd": village_done, "fn": flights,
			"fu": snappedf(fuel, 0.01), "fg": fueling, "fp": fuel_paused, "hp": roundf(rocket_hp),
			"fo": fort, "fl2": fort_level, "ah": arcs_have, "an": arcs_need, "cn": core_near, "rn": raiders_near, "lf": loaded_for, "lk": planet_locked(),
			"ln": _links_wire(), "pt": port_mode(), "hd": hold.wire(), "bd": bought_day}


## Соседние миры для кадра ROCKET: [[имя, название, биом, почему нельзя, сосед, чего он ждёт], …];
## чего ждёт — плоско: [предмет, сколько, предмет, сколько…] (PackedInt32Array — кадр короче).
func _links_wire() -> Array:
	var out: Array = []
	for l in links:
		var flat: PackedInt32Array = PackedInt32Array()
		for o in l.get("orders", []):
			flat.append(int(o[0]))
			flat.append(int(o[1]))
		out.append([String(l.get("id", "")), String(l.get("name", "")), String(l.get("biome", "")),
				String(l.get("why", "")), String(l.get("keeper", "")), flat])
	return out


## Соседние миры из кадра ROCKET (клиент): то же, что Links.brief. Кривое пропускается: чужой
## предмет, то, чего почтой не просят, число вне 1…255.
static func links_from_wire(ln) -> Array:
	var out: Array = []
	if not (ln is Array):
		return out
	for e in ln:
		if not (e is Array) or e.size() < 4 or out.size() >= Links.MAX_NEIGHBORS:
			continue
		var orders: Array = []
		if e.size() >= 6 and (e[5] is PackedInt32Array or e[5] is Array):
			var flat: Array = Array(e[5])
			for i in range(0, flat.size() - 1, 2):
				var item: int = int(flat[i])
				if DB.item_defs.has(item) and not Mail.world_good(item).is_empty() and orders.size() < Mail.WORLD_ASKS:
					orders.append([item, clampi(int(flat[i + 1]), 1, 255)])
		out.append({"id": String(e[0]), "name": String(e[1]).left(40), "biome": String(e[2]), "why": String(e[3]).left(24),
				"keeper": String(e[4]).left(Links.KEEPER_NAME_MAX) if e.size() >= 5 else "", "orders": orders})
	return out


## Книга миров (ADR-009 § 7): чего ждут соседи других миров созвездия — [{name, keeper, text}],
## не больше BOOK_MAX миров. Это можно отправить почтовой ракетой. Считают и хост, и клиент.
func book_rows() -> Array:
	var out: Array = []
	for l in links:
		if out.size() >= BOOK_MAX:
			break
		var text: String = orders_text(l.get("orders", []))
		if text != "":
			out.append({"name": String(l.get("name", l.get("id", "?"))), "keeper": String(l.get("keeper", "")), "text": text})
	return out


## «Резиновый блок ×16, Стекло ×8» ("" — ничего не ждут).
static func orders_text(orders: Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for o in orders:
		parts.append("%s ×%d" % [Tr.s(DB.item_name(int(o[0]))), int(o[1])])
	return ", ".join(parts)


## Хост: состояние котолёта одному клиенту — сразу за снимком мира (NetWorld.send_snapshot).
func net_state_to(peer: int) -> void:
	if Net.is_host():
		Net.send(NetCodec.Msg.ROCKET, NetCodec.encode_rocket(state_dict()), peer)


## Клиент: состояние хоста.
func _on_rocket(sender: int, payload: PackedByteArray) -> void:
	if not Net.is_client() or sender != 1:
		return
	var d: Dictionary = NetCodec.decode_rocket(payload)
	if d.is_empty():
		return
	apply_state(d)


func apply_state(d: Dictionary) -> void:
	visited = PackedStringArray(d.get("v", [biome]))
	home_seed = int(d.get("hs", home_seed))
	target = String(d.get("t", ""))
	board_cell = d.get("bc", Vector2i(-1, -1))
	cargo_need = MachineBase.load_counts(d.get("need", {}))
	cargo_have = {}
	var hv = d.get("have", {})
	if hv is Dictionary:
		for k in hv:
			cargo_have[int(k)] = int(hv[k])
	cargo_ready = bool(d.get("ready", false))
	bought_day = int(d.get("bd", -1))
	var rc: Vector2i = d.get("rc", Vector2i(-1, -1))
	if rc != rocket_cell:
		rocket_cell = rc
		_sync_rocket_node()
	rocket_build = maxf(rocket_build, float(d.get("rb", 0.0))) if rc.x >= 0 else 0.0
	var cd: float = float(d.get("cd", -1.0))
	if cd < 0.0 or absf(cd - countdown) > 0.6:
		countdown = cd
	# Созвездие: соседи и порт — раньше цели и полёта (от них зависит, как их читать).
	links = links_from_wire(d.get("ln", []))
	port = bool(d.get("pt", false))
	hold.mine_from(d.get("hd", {}))
	var fl: bool = bool(d.get("fl", false))
	var no: int = int(d.get("fn", 0))
	if not fl:
		_awaits_world = false
	elif flight < 0.0 and no != _flight_no:
		_flight_no = no
		flight = 0.0
		_flown = 0.0
		countdown = -1.0
		_client_flight = true
		_awaits_world = not bool(d.get("lk", false)) and not links_mode()   # облёт и рейс к соседу мир не меняют
		_left_behind = not rides_local()
		_link_title = dest_name(target_biome()) if is_link(target_biome()) else ""
		Net.patient_peers(true)
	aboard_n = int(d.get("ab", 0))
	alive_n = int(d.get("al", 1))
	waiting_for = String(d.get("wait", ""))
	village_done = int(d.get("vd", 0))
	flights = int(d.get("fn", flights))
	fuel = float(d.get("fu", 0.0))
	fueling = bool(d.get("fg", false))
	fuel_paused = bool(d.get("fp", false))
	rocket_hp = float(d.get("hp", ROCKET_HP))
	fort = int(d.get("fo", 0))
	fort_level = int(d.get("fl2", 0))
	arcs_have = int(d.get("ah", 0))
	arcs_need = int(d.get("an", Game.arc_need_count()))
	core_near = bool(d.get("cn", false))
	raiders_near = int(d.get("rn", 0))
	loaded_for = String(d.get("lf", ""))
	lap_only = bool(d.get("lk", false))
	changed.emit()


## Клиент: хост улетел в новый мир — строим его по сиду и биому, просим снимок.
func _on_travel(sender: int, payload: PackedByteArray) -> void:
	if not Net.is_client() or sender != 1:
		return
	var d: Dictionary = NetCodec.decode_travel(payload)
	if d.is_empty():
		return
	if d.has("hosts"):
		_start_link_hop(d)   # созвездие: мир соседней службы, адреса — в кадре
		return
	if int(d.get("port", 0)) > 0:
		# Уже в пути — кадр повторный: вошедшему напрямую сервер шлёт его, пока тот не ушёл (#779).
		if _hop.is_empty():
			_start_hop(int(d["port"]), String(d["biome"]), bool(d.get("after", false)))
		return
	var to: String = String(d["biome"])
	var sd: int = int(d["seed"])
	var fl_keep: float = flight
	_client_flight = true
	Net.patient_peers(true)
	_take_heroes_out()
	Save.close_windows()
	var keep: Dictionary = _keep_global()
	_clear_live_world()
	World.biome = to
	Game.reset_run()
	Threat.reset()
	Threat.set_process(false)
	if World.tilemap:
		World.tilemap.clear()
	World.generate(sd)
	_restore_global(keep)
	biome = to
	if not visited.has(to):
		visited.append(to)
	reset_world_keep_global()
	flight = maxf(fl_keep, SWAP_AT)
	_flown = flight
	Net.session["seed"] = sd
	Net.session["biome"] = to
	_await_snapshot = true
	if Game.net_world != null:
		Game.net_world.request_snapshot()
		if not Game.net_world.snapshot_applied.is_connected(_on_snapshot_after_travel):
			Game.net_world.snapshot_applied.connect(_on_snapshot_after_travel, CONNECT_ONE_SHOT)
	print("КОТОЛЁТ (клиент): → %s, сид %d" % [to, sd])


func _on_snapshot_after_travel() -> void:
	_await_snapshot = false
	var p = Game.player
	if p != null and is_instance_valid(p) and rocket != null and is_instance_valid(rocket):
		p.global_position = rocket.door_pos() + Vector2(0.0, 4.0)
		p.vel = Vector2.ZERO
	if _arrive.is_empty():
		_client_flight = true
		flight = maxf(_flown, SWAP_AT)   # мир новый — осталось сесть
		return
	# Рейс созвездия: снимок мира соседа получен — это и есть посадка (полёт в том мире не идёт).
	var a: Dictionary = _arrive
	_arrive = {}
	flight = -1.0
	_link_title = String(a.get("title", ""))
	_link_arrived = bool(a.get("came", false))
	_landed()
	if not bool(a.get("came", false)):
		Game.notify("Соседний мир не ответил — котолёт вернулся.", Color(1.0, 0.75, 0.5))


## Хост: команда клиента (InvOp.VOYAGE). Ответ — уведомлением герою, а не строкой ответа
## команды: в ней не больше 255 байт, а строка с подстановкой (Tr.pack) едет вместе с шаблоном —
## «Летим в мир…» со списком билета обрезалась бы посреди записи. Строка ответа — всегда "".
func net_cmd(hero, act: int, arg: int) -> String:
	var said: String = ""
	var color: Color = Color(1.0, 0.85, 0.55)   # как ответ команды у клиента (_send_cmd)
	match act:
		Act.BOARD_ON:
			set_aboard(hero, true)
		Act.BOARD_OFF:
			set_aboard(hero, false)
		Act.LAUNCH:
			said = request_launch(hero)
		Act.BUILD:
			said = build_rocket(hero)
		Act.CARGO_PUT:
			said = put_cargo(hero, arg == CARGO_FROM_CHEST)
		Act.TARGET:
			if arg >= LINK_ARG and arg - LINK_ARG < links.size():
				said = pick_target(hero, LINK + String(links[arg - LINK_ARG].get("id", "")))
			elif arg >= 0 and arg < Biomes.ORDER.size():
				said = pick_target(hero, Biomes.ORDER[arg])
		Act.HOLD_PUT, Act.HOLD_TAKE:
			said = _hold_do(hero, act == Act.HOLD_PUT, arg)
			color = Color(1.0, 0.92, 0.75)
	if said != "" and hero != null and is_instance_valid(hero):
		hero.tell(said, color)
	return ""


## Клиент: команда хосту; ответ (почему нельзя) — уведомлением.
func _send_cmd(act: int, arg: int) -> void:
	if not Net.is_client():
		return
	InvOps.send(NetCodec.InvOp.VOYAGE, {"act": act, "arg": arg}, func(_ok: bool, why: String) -> void:
		if why != "":
			Game.notify(why, Color(1.0, 0.85, 0.55)))


## Строка всей команде: хост рассылает её клиентам, без сети — своё уведомление. Переводит её
## получатель целиком (Game.notify → Tr.shown): постоянная строка — ключ каталога, строка с
## подстановкой — Tr.pack.
# i18n: таблицы _team_say:0
func _team_say(text: String, color: Color) -> void:
	if Net.is_host():
		NetCoop.team_notify(text, color)
	else:
		Game.notify(text, color)


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func save_state() -> Dictionary:
	var d: Dictionary = {"biome": biome, "visited": Array(visited), "home_seed": home_seed, "flights": flights,
			"intro_done": intro_done, "target": target, "rocket_cell": rocket_cell, "rocket_build": rocket_build,
			"fuel": fuel, "rocket_hp": rocket_hp, "loaded_for": loaded_for}
	if bought_day >= 0:
		d["bought_day"] = bought_day
	# Ключ есть только у котолёта с оплаченным «обратно» (созвездие): обычные файлы не растут.
	if free_leg:
		d["free_leg"] = true
	# Трюм созвездия — тоже только если в нём что-то лежит.
	var held: Array = hold.save()
	if not held.is_empty():
		d["holds"] = held
	return d


func load_state(d: Dictionary) -> void:
	reset_world()
	if d.is_empty():
		biome = World.biome
		visited = PackedStringArray([biome])
		home_seed = World.world_seed
		return
	biome = String(d.get("biome", World.biome))
	visited = PackedStringArray(d.get("visited", [biome]))
	if not visited.has(biome):
		visited.append(biome)
	home_seed = int(d.get("home_seed", World.world_seed))
	flights = int(d.get("flights", 0))
	intro_done = bool(d.get("intro_done", false))
	target = String(d.get("target", ""))
	rocket_cell = d.get("rocket_cell", Vector2i(-1, -1))
	rocket_build = float(d.get("rocket_build", 1.0))
	# Заправка — «последняя ночь»: прерванная загрузкой начинается заново (бак — как был).
	fuel = float(d.get("fuel", 0.0))
	rocket_hp = float(d.get("rocket_hp", ROCKET_HP))
	loaded_for = String(d.get("loaded_for", ""))
	free_leg = bool(d.get("free_leg", false))
	bought_day = int(d.get("bought_day", -1))
	hold.load_rows(d.get("holds", []))
	_sync_rocket_node()
	_tick_t = 0.0
	changed.emit()
