class_name Phantom
extends Node2D
## Фантом — копия экипажа из глубины. Пять типов (ADR-001, § 4.5):
##   * echo     — эхо: охотится на игрока по шуму и обзору, боится света;
##   * swarm    — рой: мелкая летучая стая, идёт на работающий бур/сборщик;
##   * shade    — тень: свет ей безразличен, дренирует ТЭЦ, гасит солнце;
##   * burrower — копатель: роет природную породу к игроку;
##   * doppel   — двойник: копия игрока, замирает, пока игрок на него смотрит.
## Числа — в Balance.PHANTOMS и разделе «поведение типов» Balance.
## Тип задаётся до добавления в дерево: Phantom.create("swarm").

enum St { DORMANT, ROAM, CHASE, FLEE }

const SIZE: Vector2 = Vector2(12.0, 22.0)
const SWARM_SIZE: Vector2 = Vector2(8.0, 8.0)	## Тело роя: мелкое и летучее.
const MAX_HP: float = 100.0			## hp эха; у остальных типов — из Balance.PHANTOMS.
const KINDS: Array[String] = ["echo", "swarm", "shade", "burrower", "doppel"]
## Что говорят, когда тень рассеяна: герою, а по сети — всей команде. Вторая строка — тень
## задела звёздочка ниндзя (ADR-024): хвалить героя не за что.
const DISPELLED: String = "Тень рассеяна! Хорошая работа."   # i18n: таблица
const DISPELLED_BY_STAR: String = "Звёздочка ниндзя рассеяла тень!"   # i18n: таблица

# --- Лимиты и тайминги ------------------------------------------------------
## Имя над головой лазутчика — по номеру соседа. По нему его узнаёт и клиент (_spy_of).
const SPY_NAMES: Array[String] = ["", "Снежок", "Ириска"]   # i18n: таблица
const SPY_SCARF: Array[Color] = [Color.WHITE, Color("#7FD0F0"), Color("#F0A23C")]
const MAX_PHANTOMS: int = Balance.MAX_PHANTOMS	## Больше стольких копий в сцене не держим.
const DESPAWN_DIST: float = 900.0		## Дальше этой дистанции фантом растворяется.
const DESPAWN_DIST_NIGHT: float = 2000.0	## Ночью порог выше — ночь должна пугать.
const SPAWN_GRACE: float = 5.0			## Свежий фантом первые секунды не растворяется.
const LIGHT_INTERVAL: float = 0.25		## Как часто пересчитываем свет фантома, с.
const PLAYER_LIGHT_INTERVAL: float = 0.2	## Как часто пересчитываем свет игрока, с.
const LOS_INTERVAL: float = 0.2			## Кэш линии видимости, с.
const LOS_PLAYER_SHIFT: float = 24.0	## Сдвиг игрока, при котором обзор пересчитывается.
const REPATH_NEAR: float = 0.45			## Интервал перестроения пути вблизи цели, с.
const REPATH_FAR: float = 0.9			## Интервал перестроения пути вдали от цели, с.
const REPATH_FAR_DIST: float = 300.0	## Дистанция, с которой путь строится реже.
const PATH_TARGET_MOVE: float = 32.0	## Минимальный сдвиг цели для перестроения пути, px.
const PATH_GOAL_EPS: float = 16.0	## На этом расстоянии до цели путь считаем доведённым.
const PATH_MAX_NODES: int = 70			## Максимум узлов в одном куске пути.
const STUCK_TIME: float = 0.8			## Сколько секунд без прогресса считать застреванием.
const STUCK_PROGRESS: float = 6.0		## Минимальный прогресс к узлу пути за это время, px.
## Узел пути считаем пройденным ближе этого, px. Стоящий на полу пеший фантом
## (тело 22 px) держит центр на 13 px ниже центра клетки над головой: при пороге
## 12 px узел пути, ведущего вверх по диагонали, не засчитывался, и фантом
## замирал под ним до перестроения по застреванию (STUCK_TIME) — на каждом узле.
const NODE_REACH: float = 14.0
const FLIP_T: float = 2.0				## Как часто фантом меняет сторону обхода, с.
const STUN_REDRAW: float = 0.066		## Частота перерисовки оглушённого фантома, с.
const ECHO_SPEED: float = 160.0			## Скорость эха из таблицы: от неё масштабируются остальные.
const SEEK_INTERVAL: float = 0.5		## Как часто рой и тень ищут машину-цель, с.
const MACHINE_REACH: float = 20.0		## С этой дистанции фантом бьёт машину, px.
const DOPPEL_HUNT_PX: float = 1400.0	## Двойник всегда знает, где игрок, ближе этого.
const BUZZ_MIN: float = 1.2				## Пауза между жужжанием роя, с (случайная).
const BUZZ_MAX: float = 2.4

var kind: String = "echo"
## Сирена (#172): пока > 0, состояние — FLEE от _flee_from, _decide молчит.
var _forced_flee: float = 0.0
var _flee_from: Vector2 = Vector2.ZERO
## Волна директора, не сирена: удар маяка отход не обрывает.
var _wave_hold: bool = false
## Сторона отхода летуна без вентиля (_wave_aim_air): 0 — ещё не выбрана; сброс — с новым отходом.
var _wave_side: int = 0
var _hold_frames: int = 0
## Передышка по касанию (#333). Порог и длительность — от числа тел
## в кольце 112 px. Число фиксируется на входе и держится весь цикл.
## Одиночка: стоянка 10 с, отход 8/12, паузы нет. Пара: 14/8/6.
## Стая (≥3): 10/12/2. Пауза глушит счётчик. 200 px — цель, не условие
## возврата. Общий выдох ночи задаёт свои часы и не читает эти.
## Числа здесь: Balance не трогаем.
const TOUCH_RING: float = 112.0
const TOUCH_HOLD: float = 10.0
const TOUCH_AWAY: float = 200.0
## Летун без вентиля для отхода висит не ближе стольких px от якоря: чуть дальше
## TOUCH_AWAY, чтобы выдох засчитал «ушёл» (_breath_gone).
const WAVE_AWAY_AIR: float = 216.0
## Точка появления ближе стольких px к якорю по X стороны отхода не подсказывает.
const WAVE_SIDE_MIN: float = 32.0
const TOUCH_REST: float = 8.0
const TOUCH_CAP: float = 12.0
const SOLO_PAUSE: float = 0.0
const PAIR_HOLD: float = 14.0
const PAIR_REST: float = 8.0
const PAIR_CAP: float = 8.0
const PAIR_PAUSE: float = 6.0
const SWARM_HOLD: float = 10.0
const SWARM_REST: float = 12.0
const SWARM_CAP: float = 12.0
const SWARM_PAUSE: float = 2.0
## Второй заход (#333, раунд 5). Стоянка без пути к якорю дольше 3 с —
## застревание, не передышка. Пауза 2 с, затем перерождение. Потолок — 3
## за ночь на фантома. Числа здесь: Balance не трогаем.
const STUCK_PATH: float = 3.0
const STUCK_PAUSE: float = 2.0
const STUCK_REBORN: int = 3
var _touch_s: float = 0.0
var _breath: float = 0.0
var _breath_n: int = 0
var _breath_out: bool = false
var _breath_gone: bool = false
## Длительность этого отхода: минимум и потолок. Одиночка берёт TOUCH_*.
var _breath_rest: float = 0.0
var _breath_cap: float = 0.0
## После выдоха счётчик касания не копится. Иначе отход кончился и сразу начался.
var _breath_pause: float = 0.0
## Число тел на входе в кольцо. 0 — ещё не в цикле. Держим до конца паузы:
## пересчёт каждый кадр мигает на границе 112 px и рвёт стоянку.
var _ring_n: int = 0
var raid_struck: bool = false
## Сколько секунд тень налёта уже грызёт постройку: Balance.RAID_GNAW — и та сломана. Отогнали —
## счёт стоит, вернулась — грызёт дальше. raid_gnawing — грызёт прямо сейчас, в этом кадре.
var raid_gnaw: float = 0.0
var raid_gnawing: bool = false
var _gnaw_fx_t: float = 0.0
var _gnaw_told: bool = false
## Раз во столько секунд постройка вздрагивает и слышен хруст.
const GNAW_FX_STEP: float = 0.8
var _touch_cache: Array = []
var _touch_cache_t: float = 0.0
## Нет валидного пути к якорю. Пауза перед перерождением, когда > 0.
var _stuck_path: float = 0.0
var _stuck_pause: float = 0.0
var _reborn_n: int = 0
var _reborn_from: Vector2i = Vector2i(-1, -1)
## Глава «Огонь» (#215): пока > 0, эхо идёт к лучу (CHASE на approach_at),
## а не бродит. Свет ярче light_flee по-прежнему перебивает — эхо отступает.
var approach_t: float = 0.0
var approach_at: Vector2 = Vector2.ZERO
## Директор (#268): сквозь свет, пока героя не видно. Глава не ставит.
var seek_los: bool = false
## Налёт на базу (#316): курс на постройку, не на героя. Свет не разворачивает.
var raid: bool = false
var hp: float = MAX_HP
var max_hp: float = MAX_HP
var dmg: float = 24.0				## Урон по игроку за удар.
## Лазутчик соседа (FairSpy, ADR-034): чей он — FairYards.FISHER или MERCHANT; 0 — обычная тень.
## Крадётся к копилке spy_bank; spy_leaves — уже уходит. Героя не бьёт и сам рыбок не берёт.
var spy: int = 0
var spy_bank: Node2D = null
var spy_leaves: bool = false
## Сколько раз тени замахнулись на героя за сессию (удар со звуком; сценарии: тень не бьёт
## воздух у домика, в котором герой, #949).
static var strikes: int = 0
## До главы 4 кампании «Свет» эхо отступает, но не бьёт (#177, #178). Главы
## ставят флаг после спавна: глава 4 бьёт, глава 3 фантомов не зовёт.
var harmless: bool = false
var light_flee: float = 0.55		## Порог света, от которого фантом убегает (INF — не боится).
var speed_mul: float = 1.0			## Скорость типа относительно эха.
var body: Vector2 = SIZE			## Размер тела для столкновений.
var flying: bool = false			## Рой летает: без гравитации, путь по обеим осям.
var pack_id: int = 0				## Номер стаи (рой): для лимита директора угрозы стая — одна единица.
var vel: Vector2 = Vector2.ZERO
var state: int = St.DORMANT
var on_ground: bool = false
var facing: int = -1
var path: Array[Vector2i] = []
var path_i: int = 0
var _path_from: Vector2i = Vector2i.ZERO	## Клетка, от которой путь начинается: в path её нет.
var repath: float = 0.0
var stun: float = 0.0
var target_pos: Vector2 = Vector2.ZERO
var target_machine: Node2D = null	## Машина-цель роя и тени (null — цель игрок).
var net_other: bool = false	## Клиент: тень занята не героем (флаг PHF_MACHINE).
## Глава «Солнце» (#218): постройка, к которой копатель идёт всю ночь.
## Пока жива — свет его не разворачивает и цель не теряется.
var siege_target: Node2D = null
var alert: float = 0.0
var wander_t: float = 0.0
var jitter: float = 0.0
var player: Node2D = null
var spawn_point: Vector2 = Vector2.ZERO
var alive: bool = true
var frozen: bool = false			## Двойник замер под взглядом игрока.
var display_name: String = ""		## Имя над головой двойника (Lore.impostor).
var rebuilds: int = 0				## Счётчик перестроений пути — для замеров и отладки.
var machine_hits: int = 0			## Ударов по машинам — для сценариев.
var tiles_dug: int = 0				## Вырыто клеток (копатель) — для сценариев.

# --- Кэши и служебное состояние ----------------------------------------------
var _light: float = 0.0				## Кэш света в точке фантома.
var _light_ms: int = -1000000		## Метка времени последнего пересчёта света фантома.
var _light_sources: int = -1		## Число источников света на момент последнего пересчёта.
var _los: bool = false				## Кэш линии видимости до игрока.
var _los_ms: int = -1000000			## Метка времени последнего пересчёта обзора.
var _los_player_pos: Vector2 = Vector2.ZERO
var _los_cell: Vector2i = Vector2i(-9999, -9999)
var _path_target: Vector2 = Vector2.ZERO	## Цель на момент последнего расчёта пути.
var _aim_pos: Vector2 = Vector2.ZERO		## Куда идти, если путь кончился (цель могла быть в стене).
var _path_failed: bool = false		## Путь не найден — идём вбок, а не в стену.
var _stuck_t: float = 0.0			## Время без прогресса по пути.
var _stuck_best: float = INF		## Лучшая дистанция до узла пути с последнего прогресса.
var _flank_side: float = 1.0		## Сторона обхода препятствия.
var _flank_t: float = 0.0
var _age: float = 0.0				## Возраст фантома, с.
var _prev_state: int = St.DORMANT	## Состояние в прошлом кадре — для смены режима.
var _redraw_t: float = 0.0			## Таймер редкой перерисовки оглушённого фантома.
var _seek_t: float = 0.0			## Таймер поиска машины-цели.
var _hit_t: float = 0.0				## Таймер удара по машине.
var _drain_t: float = Balance.SHADE_DRAIN_PERIOD	## Таймер дренажа ТЭЦ (тень).
## Тень унесла рыбки из копилки (docs/workers.md § 8): прогонишь или рассеешь — бросит,
## и они вернутся. Клиент знает только «несёт» (флаг PHF_LOOT): рисует рыбку над тенью.
var loot_fish: int = 0
var _loot_pail: Node2D = null
var _loot_uid: int = -1				## Хозяин обокраденной копилки: ему рыбки, если её уже нет.
var _dig_t: float = 0.0				## Таймер копания (копатель).
var _buzz_t: float = 0.0			## Таймер жужжания роя.
var _blocked_x: bool = false		## В прошлом кадре упёрлись в стену по горизонтали.
## Стоянка в CHASE без шага (#341). Печать — только под --pressure-diag.
var _chase_still: float = 0.0
var _chase_spot: Vector2 = Vector2.ZERO
var _chase_noted: bool = false
## Клетка, из которой пеший отход только что вышел. Штраф против дёрганья.
var _flee_left: Vector2i = Vector2i(-9999, -9999)
## Бег прочь (_run_aim): сторона, −1 влево, 1 вправо, 0 — не бежит. _run_past — упёрлась,
## развернулась и пробегает мимо того, от кого бежит.
var _run_dir: int = 0
var _run_past: bool = false
var _run_shut: bool = false			## Дальше хода нет: стоит и ждёт.
var _run_col: int = -1				## Столбец, в котором беглец уже посмотрел вперёд.
var _run_look: float = 0.0			## Через сколько секунд посмотреть ещё раз в том же столбце.
var _run_x: float = 0.0				## Где топчется и сколько секунд.
var _run_still: float = 0.0
## Тот, от кого бегут, ближе стольких px по горизонтали — «над тенью»: она не разворачивается.
const RUN_COMMIT: float = 48.0
const RUN_LOOK: int = 12			## На столько клеток смотрит вперёд: яма шире — уже низина.
const RUN_JUMP: int = 2				## Ступенька, которую берёт прыжком (43 px), клеток.
const RUN_TURN: int = 2				## Столько клеток до преграды — уже упёрлась: тормозит за одну.
const RUN_POCKET: int = 6			## Сзади ход короче — карман: не мечется в нём, а стоит.
const RUN_LOOK_EVERY: float = 0.25
const RUN_STILL: float = 0.5		## Столько секунд на месте — тоже преграда.
## Дочерний узел обводки отхода (#236). null — обводки нет.
var _outline: Node2D = null
var _outline_col: Color = Color(0, 0, 0, 0)
var _outline_flip: bool = false
## Знаки тени, которые светятся и ночью: рыбка в лапах, имя и шарф лазутчика (_sync_signs).
var _signs: Node2D = null

# Свет игрока общий для всех фантомов: пересчитывать его на каждого — расточительно.
static var _shared_player_light: float = 0.0
static var _shared_player_light_ms: int = -1000000
static var _shared_light_sources: int = -1


## Фантом нужного типа (ещё не в дереве). Неизвестный тип — эхо.
static func create(p_kind: String) -> Phantom:
	var p: Phantom = Phantom.new()
	p.kind = p_kind if Balance.PHANTOMS.has(p_kind) else "echo"
	return p


func _ready() -> void:
	# Лимит живых копий: лишний фантом растворяется, не успев толпиться в мире.
	var tree: SceneTree = get_tree()
	if tree != null and not net_puppet and tree.get_nodes_in_group("phantom").size() >= MAX_PHANTOMS:
		alive = false
		queue_free()
		return
	add_to_group("phantom")
	z_index = 5
	_land = BiomeStyle.phantom(World.biome)
	var sp: Color = _land.get("spore", Color(0, 0, 0, 0))
	if sp.a > 0.0:
		_tip = Color(sp, BIO_TIP.a)
		_bio = sp
	jitter = randf() * 10.0
	_flank_side = 1.0 if randf() < 0.5 else -1.0
	_apply_kind()


## Тени перенимают кусочек края, где бродят (BiomeStyle.PHANTOMS): шапочку и цвет спор.
var _land: Dictionary = {}
var _tip: Color = BIO_TIP
var _bio: Color = BIO


## Шапочка края на макушке (top — верх головы, cx — середина): снежная шапка, грибочек,
## цилиндр, камешек, рожки, песчаная чалма. Рисуется внутри _face — смотрит куда фантом.
func _draw_land_hat(cx: float, top: float) -> void:
	match String(_land.get("hat", "")):
		"snow":
			draw_rect(Rect2(cx - 4.0, top - 1.0, 8.0, 2.0), Color("#F4FAFF"))
			draw_rect(Rect2(cx - 2.0, top - 2.0, 4.0, 1.0), Color("#F4FAFF"))
			draw_rect(Rect2(cx - 4.0, top + 1.0, 1.0, 2.0), Color("#BFE6F5"))   # сосулька
			draw_rect(Rect2(cx + 2.0, top + 1.0, 1.0, 1.0), Color("#BFE6F5"))
		"mushroom":
			draw_rect(Rect2(cx - 3.0, top - 3.0, 6.0, 2.0), Color("#E0483E"))
			draw_rect(Rect2(cx - 2.0, top - 4.0, 4.0, 1.0), Color("#E0483E"))
			draw_rect(Rect2(cx - 2.0, top - 3.0, 1.0, 1.0), Color("#FFF4EA"))
			draw_rect(Rect2(cx + 1.0, top - 4.0, 1.0, 1.0), Color("#FFF4EA"))
			draw_rect(Rect2(cx - 1.0, top - 1.0, 2.0, 1.0), Color("#F4E6D0"))
		"tophat":
			draw_rect(Rect2(cx - 4.0, top - 1.0, 8.0, 1.0), Color("#1A1620"))
			draw_rect(Rect2(cx - 2.0, top - 5.0, 4.0, 4.0), Color("#1A1620"))
			draw_rect(Rect2(cx - 2.0, top - 2.0, 4.0, 1.0), Color("#D8283A"))
		"rock":
			draw_rect(Rect2(cx - 3.0, top - 2.0, 6.0, 2.0), Color("#8E929C"))
			draw_rect(Rect2(cx - 2.0, top - 3.0, 3.0, 1.0), Color("#B8BCC4"))
		"horns":
			draw_rect(Rect2(cx - 4.0, top - 2.0, 1.0, 2.0), Color("#FF8A2A"))
			draw_rect(Rect2(cx - 5.0, top - 3.0, 1.0, 1.0), Color("#FFE27A"))
			draw_rect(Rect2(cx + 3.0, top - 2.0, 1.0, 2.0), Color("#FF8A2A"))
			draw_rect(Rect2(cx + 4.0, top - 3.0, 1.0, 1.0), Color("#FFE27A"))
		"cone":
			# Ёлочный лес (#1245): на макушке — еловая шишка торчком.
			draw_rect(Rect2(cx - 2.0, top - 4.0, 4.0, 4.0), Color("#9A6A3E"))
			draw_rect(Rect2(cx - 1.0, top - 5.0, 2.0, 1.0), Color("#9A6A3E"))
			draw_rect(Rect2(cx - 1.0, top - 3.0, 1.0, 1.0), Color("#C8965E"))
			draw_rect(Rect2(cx + 1.0, top - 2.0, 1.0, 1.0), Color("#C8965E"))
		"sand":
			draw_rect(Rect2(cx - 4.0, top - 2.0, 8.0, 2.0), Color("#E8D2B0"))
			draw_rect(Rect2(cx - 3.0, top - 3.0, 5.0, 1.0), Color("#D4B07A"))
			draw_rect(Rect2(cx - 6.0, top - 1.0, 2.0, 3.0), Color("#E8D2B0"))   # хвостик чалмы


## Параметры типа из Balance.PHANTOMS.
func _apply_kind() -> void:
	if not Balance.PHANTOMS.has(kind):
		kind = "echo"
	var spec: Dictionary = Balance.PHANTOMS[kind]
	max_hp = float(spec["hp"])
	hp = max_hp
	dmg = float(spec["dmg"])
	light_flee = float(spec["light_flee"])
	speed_mul = float(spec["speed"]) / ECHO_SPEED
	flying = kind == "swarm"
	body = SWARM_SIZE if flying else SIZE
	_buzz_t = randf_range(0.0, BUZZ_MAX)
	if kind == "doppel":
		display_name = String(Lore.impostor.get("full", ""))



func _physics_process(delta: float) -> void:
	if not alive:
		return
	if net_puppet:   # СЕТЬ (ADR-002 § 4.2.5): у клиента ИИ нет — позиция из пакета
		_net_puppet_tick(delta)
		return
	jitter += delta
	var dt: float = delta
	_age += dt
	stun = maxf(0.0, stun - dt)
	alert = maxf(0.0, alert - dt * 0.5)
	_flank_t -= dt
	if _flank_t <= 0.0:
		_flank_t = FLIP_T
		_flank_side = -_flank_side

	if Game.players.size() > 1 or (player != null and not is_instance_valid(player)):   # СЕТЬ: цель — ближайший герой
		_net_pick_target(dt)
	if player == null:
		player = get_tree().get_first_node_in_group("player")
	if player == null:
		return

	var dist: float = global_position.distance_to(player.global_position)
	# Герой в гостях (домик Мурграда, каюта котолёта): он на своей карте, на улице его нет
	# (#949). Тень его не видит и не слышит — решает, будто он далеко, — и воздух у домика
	# не бьёт: раньше она стояла «на герое», удар не проходил, а звук удара шёл каждый кадр.
	# Мышку (мышиное зелье, ADR-029) тень тоже не замечает: она ищет котиков.
	var hidden: bool = (player.has_method("indoors") and player.indoors()) \
			or (player.has_method("unseen") and player.unseen())
	# Директор (#268): сквозь свет, пока героя не видно. Кристалл в соседней
	# клетке закрывает луч — _has_los врёт, и эхо стоит в свете у героя.
	# Свет самой клетки героя при дистанции удара — та же видимость.
	# Волна (#333): взгляд с 900 px не обрывает подход. На семи цветах герой
	# виден от вентиляции, и эхо разворачивается, не войдя в кольцо 112 px.
	# Вход в кольцо тоже не конец: свет клетки ярче light_flee, и эхо стоит
	# секунду, а не 10. Подход кончается передышкой по касанию, не взглядом.
	if seek_los and _touch_s >= _ring_hold():
		seek_los = false
	# Подход кончился, а шага нет (#345). seek_los иначе держит CHASE:
	# эхо стоит на герое в свете 5.0, копатель — далеко, путь пуст.
	# Это не преследование. Дальше обычный порог света.
	if seek_los and path_i >= path.size() and player != null and is_instance_valid(player):
		var arrived: bool = not _path_failed \
				and global_position.distance_to(player.global_position) <= PATH_GOAL_EPS
		var nowhere: bool = _path_failed and _touch_near() > TOUCH_RING
		if arrived or nowhere:
			seek_los = false
			approach_t = 0.0

	# --- Растворение в глубине ------------------------------------------------
	# Забывший про игрока фантом (не в погоне) уходит за пределы досягаемости.
	# Эхо у луча (#215) ещё идёт к цели: растворять его по дороге нельзя.
	# Осада (#218) тоже: копатель, сорвавшийся с хода, всё равно бьёт постройку.
	if not _keeps_body(dist):
		alive = false
		queue_free()
		return

	# --- Свет (кэш) ----------------------------------------------------------
	# Источники света статичны, суммировать их каждый кадр слишком дорого.
	# Тем, кто света не боится (рой, тень, двойник), он не нужен вовсе.
	var fears_light: bool = light_flee < INF
	var light: float = _light_value() if fears_light else 0.0
	var player_light: float = _player_light_value(player.global_position) if fears_light else 0.0

	# Передышка по касанию (#333): 10 с в 112 px — отход на >=200 px и 8 с
	# снаружи. Налёт до удара — отдельный курс C2: передышка обнуляет
	# approach_t, и _raid_hold_course тут же даёт новый. После удара тело
	# уже свободно, флаг raid_struck только фиксирует «после, не до».
	# Осада главы тоже идёт своим курсом.
	if (not raid or raid_struck) and spy == 0 and siege_target == null and stun <= 0.0:
		_touch_breath(dt)
		# Второй заход (#333): тень, вставшая без пути к якорю, не висит
		# столбом до рассвета. Налёт и осада идут своим курсом.
		if _stuck_pause <= 0.0:
			_note_stuck(dt)
		else:
			_stuck_pause = maxf(0.0, _stuck_pause - dt)
			if _stuck_pause <= 0.0:
				_reborn()

	# --- Решения -------------------------------------------------------------
	if _forced_flee > 0.0:
		_forced_flee = maxf(0.0, _forced_flee - dt)
		if _forced_flee <= 0.0:
			_wave_hold = false
	# Волна (#333): директор зовёт отход из _process сценария, а этот кадр
	# физики уже прошёл. Флаг доживает до следующего _physics_process —
	# иначе _decide в том же кадре возвращает погоню и затирает FLEE.
	if _wave_hold and _forced_flee > 0.0:
		state = St.FLEE
		target_machine = null
		if not flying:
			_hold_frames += 1
	if approach_t > 0.0:
		approach_t = maxf(0.0, approach_t - dt)
	if stun > 0.0:
		state = St.DORMANT
	elif _forced_flee > 0.0 or _wave_hold:
		# Сирена (#172) и отход волны (#333): свет и приманка состояние не меняют.
		state = St.FLEE
		target_machine = null
	elif approach_t > 0.0 and (light <= light_flee or seek_los):
		# Луч ещё не вспугнул: идём к нему, не к герою и не в блуждание.
		# seek_los гаснет в кольце касания (выше) — до него свет подход не режет.
		state = St.CHASE
		target_machine = null
	else:
		_decide(dt, INF if hidden else dist, light)

	# --- Куда идём ------------------------------------------------------------
	# Кого гонят (сирена, сторож, Мур, взрыв, плюх) и тень с рыбками бегут по земле без пути.
	var running: bool = state == St.FLEE and not flying and not _wave_hold \
			and (_forced_flee > 0.0 or loot_fish > 0 or spy > 0)
	if running:
		_path_failed = false   # пути у бега нет: застрявшей (_note_stuck) тень не считается
	else:
		_run_dir = 0
	# Цель в погоне — позиция игрока (или машины): путь строим именно к ней,
	# и перестроение пути срабатывает по сдвигу этой цели.
	if state == St.CHASE:
		target_pos = _chase_goal()
	elif state == St.FLEE:
		if _wave_hold and _forced_flee > 0.0:
			# Первый кадр отзыва без A*: полный поиск на нём ронял двойника.
			# Дальше путь тот же, что в погоне: сплющенный по Y шаг не выходит
			# из ряда 16 px, и тело остаётся в кольце 112 px.
			if _hold_frames <= 1:
				path.clear()
				path_i = 0
				repath = 0.0
			target_pos = _wave_aim()
		elif flying:
			target_pos = _flee_air()
		elif running:
			target_pos = _run_aim(dt)
		else:
			# Пеший шаг смотрит только по X. Цель строго вверх (отход от центра
			# клетки) даёт vel 0 — эхо стоит в свете всю ночь (#268).
			target_pos = _flee_step()
	elif state == St.ROAM:
		wander_t -= dt
		if wander_t <= 0.0:
			wander_t = randf_range(1.5, 3.5)
			target_pos = _wander_target()

	# Путь — в погоне и в пешем отходе: иначе шаг в клетку за стеной не исполняется.
	var fleeing_walk: bool = state == St.FLEE and not flying and not running
	if state != St.CHASE and not fleeing_walk and path.size() > 0:
		path.clear()
		path_i = 0
		_stuck_t = 0.0
		_stuck_best = INF
	# Смена режима — путь сразу, а не через остаток таймера погони.
	if (state == St.CHASE or fleeing_walk) and _prev_state != state:
		repath = 0.0
		path.clear()
		path_i = 0
	_prev_state = state

	# --- Двойник под взглядом -------------------------------------------------
	if kind == "doppel":
		net_reveal_t = maxf(0.0, net_reveal_t - dt)   # СЕТЬ (MP-J): «глюк» после удара гаснет
		var was: bool = frozen
		frozen = stun <= 0.0 and not _wave_hold and _gazed_at(dist)
		if frozen and not was:
			if Game.players.size() > 1:   # СЕТЬ: шёпот — в точке двойника
				Sfx.play_at("doppel_whisper", global_position, -10.0)
			else:
				Sfx.play("doppel_whisper", -10.0)

	# --- Движение ------------------------------------------------------------
	var speed: float = _move_speed(player_light)
	# Стан синего маяка держит и осаду (#218): иначе копатель доходит
	# до постройки и с защитой. Свет клетки осаду не разворачивает.
	if stun > 0.0 or frozen:
		speed = 0.0
	else:
		# Синий маяк (#168): в радиусе мороза скорость падает вдвое. Стан
		# уже обнулил скорость выше — мороз его не перебивает.
		speed *= World.slow_factor_at(global_position)

	repath -= dt
	var dir: Vector2 = Vector2.ZERO
	# Волна: путь со второго кадра. На первом A* ронял двойника.
	var wave_walk: bool = _wave_hold and _forced_flee > 0.0 and _hold_frames > 1
	if (state == St.CHASE or fleeing_walk) and repath <= 0.0 and not frozen and (not _wave_hold or wave_walk):
		# Вдали от цели путь перестраиваем реже — цели похуже, а поиск дорог.
		repath = REPATH_FAR if dist > REPATH_FAR_DIST else REPATH_NEAR
		# Пересчитываем путь, только если цель заметно сдвинулась
		# либо прежний путь кончился/не найден/завёл в тупик.
		# Пустой путь при уже достигнутой цели — не повод для перестроения.
		var need_path: bool = path_i >= path.size() \
				and global_position.distance_to(target_pos) > PATH_GOAL_EPS
		if _path_target.distance_to(target_pos) > PATH_TARGET_MOVE \
				or need_path or _path_failed or _stuck_t > STUCK_TIME:
			_rebuild_path()
	if path_i < path.size():
		var node: Vector2i = path[path_i]
		# Пеший не прыгает в шахту (#341). Первая клетка без пола над телом —
		# не шаг: ищем обход по клеткам, куда шагнуть можно. Обхода нет —
		# путь бросаем и идём вбок, а не стоим под стволом до таймаута.
		if not flying and on_ground and not _raid_last() \
				and not _step_ok(World.world_to_cell(global_position), node):
			path.clear()
			path_i = 0
			_path_failed = true
			node = Vector2i(-1, -1)
		if node.x >= 0:
			var np: Vector2 = World.cell_to_world(node)
			var dnode: float = global_position.distance_to(np)
			if dnode < NODE_REACH:
				path_i += 1
				_stuck_t = 0.0
				_stuck_best = INF
			else:
				dir = (np - global_position).normalized()
				_track_progress(dnode, dt)
	elif state != St.DORMANT:
		_stuck_t = 0.0
		_stuck_best = INF
		var to_target: Vector2 = target_pos - global_position
		if to_target.length() > 1.0:
			if state == St.CHASE and _path_failed and not _has_los() and kind != "burrower":
				# Пути нет — обходим препятствие вбок, а не упираемся лбом в стену.
				# Копатель не обходит: он роет напрямую (см. _burrow).
				dir = _flank_dir(to_target)
			else:
				# Цель могла оказаться в сплошной клетке: тогда идём к ближайшей
				# проходимой точке, а не в стену.
				var aim: Vector2 = _aim_pos if state == St.CHASE else target_pos
				if kind == "burrower" and state == St.CHASE:
					aim = target_pos
				var to_aim: Vector2 = aim - global_position
				if to_aim.length() > 1.0:
					dir = to_aim.normalized()

	# Грызёт — стоит на месте, а не дрожит вокруг середины клетки.
	if raid_gnawing or _spy_at_bank():
		dir = Vector2.ZERO
	# Тень с рыбками и гуляет посуху: у пруда и у ямы без выхода поворачивает.
	if state == St.ROAM and loot_fish > 0 and absf(dir.x) > 0.01 \
			and _run_len(_run_foot(), signi(int(signf(dir.x)))) == 0:
		dir = Vector2.ZERO
		wander_t = minf(wander_t, 0.3)
	if dir.length() > 0.01 and absf(dir.x) > 0.05:
		facing = 1 if dir.x > 0.0 else -1

	if flying:
		_move_flying(dir, speed, dt)
	else:
		_move_walking(dir, speed, dt)
	_note_chase_still(dt)

	# --- Работа по типу -----------------------------------------------------
	if stun <= 0.0:
		match kind:
			"swarm":
				_swarm_tick(dt)
			"shade":
				_shade_tick(dt)
			"burrower":
				if state == St.CHASE:
					_burrow(dt)
					if target_machine != null:
						_machine_attack(dt)

	# --- Атака ---------------------------------------------------------------
	# Бьём игрока, только если цель — он сам (у роя и тени цель бывает машиной).
	# harmless — обучение до главы 4: эхо подходит и отступает, удара нет.
	raid_gnawing = false
	if raid and state == St.CHASE and approach_t > 0.0 and stun <= 0.0:
		var goal: Vector2 = approach_at
		# 28 px достаёт грядку из-за двери. Удар — только в клетке цели.
		var here: Vector2i = World.world_to_cell(global_position)
		var there: Vector2i = World.world_to_cell(goal)
		if here == there and global_position.distance_to(goal) < 18.0 and not _gnaw(there, dt):
			raid_struck = true
			Threat.raid_apply_hit(there)
			approach_t = 0.0
			alive = false
			queue_free()
			return
	if raid:
		pass
	elif not harmless and not hidden and state == St.CHASE and target_machine == null and not frozen \
			and dist < 22.0 and stun <= 0.0 and player.has_method("damage"):
		var knock: Vector2 = (player.global_position - global_position).normalized() * 190.0
		player.damage(dmg, knock, "shadow")
		strikes += 1
		if Game.players.size() > 1:   # СЕТЬ: удар по товарищу слышен в его точке
			Sfx.play_at("hit", player.global_position, -4.0, 0.8)
		else:
			Sfx.play("hit", -4.0, 0.8)
		alert = 3.0

	# Перерисовка: канальный сдвиг, мерцание визора и индикатор состояния
	# анимируются каждый кадр. Оглушённый фантом неподвижен и рисуется реже,
	# мёртвый не перерисовывается вовсе (выход по alive выше).
	_redraw_t -= dt
	if stun > 0.0:
		if _redraw_t <= 0.0:
			_redraw_t = STUN_REDRAW
			queue_redraw()
	else:
		_redraw_t = STUN_REDRAW
		queue_redraw()


## Тень налёта грызёт постройку в клетке at. true — ещё грызёт: есть время отбить (взмах,
## сирена, сторож); false — догрызла, пора ломать.
func _gnaw(at: Vector2i, dt: float) -> bool:
	if not _gnaw_told:
		_gnaw_told = true
		Threat.raid_gnaw_begins()
	raid_gnaw += dt
	if raid_gnaw >= Balance.RAID_GNAW:
		return false
	raid_gnawing = true
	_gnaw_fx_t -= dt
	if _gnaw_fx_t <= 0.0:
		_gnaw_fx_t = GNAW_FX_STEP
		Threat.raid_gnaw_fx(at)
	return true


# ------------------------------------------------------------------ РЕШЕНИЯ

## Бег прочь от _flee_from: сторону держит, а не ищет клетку. Раньше беглец выбирал цель в своём
## ряду клеток: на холме ряд кончается у первой ступеньки, и тень металась там весь срок — сирена
## и сторож отгоняли её на 7–8 клеток вместо 60. А тёмную клетку искала и та, что света не боится:
## у двух фонарей не отходила вовсе (замер на трёх мирах, #1516; сценарий shade_run).
## Теперь ступеньку перепрыгивает, со склона сбегает, а у стены, глубокой воды и ямы без выхода
## разворачивается и пробегает мимо того, от кого бежит. Уже отбежала далеко — ждёт у преграды.
func _run_aim(dt: float) -> Vector2:
	var dx: float = global_position.x - _flee_from.x if _flee_from != Vector2.ZERO else 0.0
	var away: int = signi(int(dx))
	if _run_dir == 0:
		_run_turn(away if away != 0 else facing, false)
	elif absf(dx) >= RUN_COMMIT:
		if away == _run_dir:
			_run_past = false
		elif not _run_past:
			_run_turn(away, false)
	_run_look -= dt
	var col: int = World.world_to_cell(global_position).x
	if col != _run_col or _run_look <= 0.0:
		_run_col = col
		_run_look = RUN_LOOK_EVERY
		var c: Vector2i = _run_foot()
		# Хода дальше нет. Отбежала далеко или сзади карман — ждёт тут, иначе бежит обратно, мимо.
		_run_shut = _run_len(c, _run_dir) < RUN_TURN
		if _run_shut and absf(dx) < TOUCH_AWAY and _run_len(c, -_run_dir) >= RUN_POCKET:
			_run_turn(-_run_dir, true)
	if _run_shut:
		return global_position
	if frozen or absf(global_position.x - _run_x) > 4.0:
		_run_x = global_position.x
		_run_still = 0.0
	else:
		_run_still += dt
		if _run_still > RUN_STILL:
			_run_turn(-_run_dir, true)
	return global_position + Vector2(float(_run_dir) * 64.0, 0.0)


func _run_turn(side: int, past: bool) -> void:
	_run_dir = side
	_run_past = past
	_run_shut = false
	_run_col = -1
	_run_x = global_position.x
	_run_still = 0.0


## Откуда смотреть вперёд: в прыжке — с клетки, куда упадёт. Иначе перелетала узкий берег в самую воду.
func _run_foot() -> Vector2i:
	var c: Vector2i = World.world_to_cell(global_position)
	while not on_ground and _flee_open(c + Vector2i.DOWN):
		c.y += 1
	return c


## Сколько клеток беглец пройдёт от c в сторону side, не больше RUN_LOOK. Обрыв, с которого назад
## не запрыгнуть, — ход, только если внизу есть куда бежать: иначе это яма, и счёт кончается у края.
func _run_len(c: Vector2i, side: int) -> int:
	var wet: bool = _run_deep(c)
	var edge: int = -1
	for n in RUN_LOOK:
		var to: Vector2i = _run_next(c, side, wet)
		if to.x < 0:
			return n if edge < 0 else edge
		if edge < 0 and to.y - c.y > RUN_JUMP:
			edge = n
		c = to
	return RUN_LOOK


## Клетка, где беглец окажется в соседнем столбце: рядом, на ступеньке или под обрывом.
## (-1, -1) — хода нет. Глубокая вода — стена, если он ещё на берегу (wet — уже в ней).
func _run_next(c: Vector2i, side: int, wet: bool) -> Vector2i:
	var tall: int = 1 if _small() else 2   # налётчик проходит и в дверь в одну клетку
	for up in range(RUN_JUMP + 1):
		if up > 0 and not _flee_open(c + Vector2i(0, 1 - tall - up)):
			break   # потолок: не подпрыгнуть
		var to: Vector2i = c + Vector2i(side, -up)
		if not _flee_open(to) or (tall > 1 and not _flee_open(to + Vector2i.UP)):
			continue
		while _flee_open(to + Vector2i.DOWN):
			to.y += 1
		return Vector2i(-1, -1) if not wet and _run_deep(to) else to
	return Vector2i(-1, -1)


## Вода или лава глубже одной клетки. На дне пруда тень не достать каплей плюха, а из глубокого
## она и сама не выпрыгнет. По щиколотку — не преграда.
func _run_deep(c: Vector2i) -> bool:
	return DB.is_liquid(World.get_tile_v(c)) and DB.is_liquid(World.get_tile_v(c + Vector2i.UP))


## Состояние на этот кадр — по типу фантома.

## Отход по воздуху: от точки сирены или от центра своей клетки.
func _flee_air() -> Vector2:
	var away: Vector2 = global_position - _flee_from if _flee_from != Vector2.ZERO 			else global_position - World.cell_to_world(World.world_to_cell(global_position))
	if away.length_squared() < 4.0:
		away = Vector2(1.0, 0.0)
	if absf(away.x) < 8.0:
		away.x = 16.0 if facing >= 0 else -16.0
	return global_position + away.normalized() * 90.0


## Пеший отход. Цель — тёмная клетка своего ряда, дальше от источника.
## Сосед на одну клетку не годится: путь из одной клетки не обходит стену,
## и эхо дёргается в светлом кармане. Вверх — только если вбок хода нет.
## Вертикаль даёт vel.x = 0, диагональ вверх упирается в потолок.
func _flee_step() -> Vector2:
	var origin: Vector2 = _flee_from if _flee_from != Vector2.ZERO \
			else World.cell_to_world(World.world_to_cell(global_position))
	var here: Vector2i = World.world_to_cell(global_position)
	var best: Vector2i = _flee_dark_row(here, origin)
	if best.x < 0:
		var vertical: Array[Vector2i] = [Vector2i(-1, -1), Vector2i(1, -1), \
				Vector2i(-1, 1), Vector2i(1, 1), Vector2i(0, -1), Vector2i(0, 1)]
		best = _flee_best(here, vertical, origin, true)
	if best.x < 0:
		best = _flee_best(here, [Vector2i(-1, 0), Vector2i(1, 0)], origin, false)
	if best.x >= 0:
		if best != here:
			_flee_left = here
		return World.cell_to_world(best)
	return global_position + Vector2(16.0 if facing >= 0 else -16.0, 0.0)


## Дальняя тёмная клетка своего ряда. Стена в один тайл не обрыв:
## за ней может быть ход, и пеший перепрыгивает её по пути.
func _flee_dark_row(here: Vector2i, origin: Vector2) -> Vector2i:
	var best: Vector2i = Vector2i(-1, -1)
	var score: float = -INF
	for sx in [-1, 1]:
		var walls: int = 0
		var gap: int = 0
		for step in range(1, 19):
			var c: Vector2i = Vector2i(here.x + sx * step, here.y)
			if not World.in_bounds(c.x, c.y):
				break
			if not _flee_open(c):
				walls += 1
				gap = 0
				if walls > 2:
					break
				continue
			walls = 0
			gap += 1
			# Клетка без пола — не цель пешего (#341). A* к ней срезает
			# через воздух над колонной, и первый шаг возврата не шагается.
			if not _flee_floor(c):
				continue
			if c == _flee_left:
				continue
			var w: Vector2 = World.cell_to_world(c)
			var light: float = World.light_at(c)
			var s: float = w.distance_to(origin) - light * 48.0
			# Темнее порога — и дальше не смотрим: цель уже вне кармана.
			if light <= light_flee:
				s += 400.0
			if s > score:
				score = s
				best = c
			if light <= light_flee and step >= 3:
				break
	return best


## Под клеткой есть пол, на который пеший может встать.
func _flee_floor(c: Vector2i) -> bool:
	var below: Vector2i = c + Vector2i(0, 1)
	if not World.in_bounds(below.x, below.y):
		return false
	return World.astar != null and World.astar.is_point_solid(below)


## Лучшая открытая клетка среди сдвигов: темнее и дальше от origin.
## skip_back — не возвращаться в клетку, из которой только что пришли.
func _flee_best(here: Vector2i, deltas: Array[Vector2i], origin: Vector2, skip_back: bool) -> Vector2i:
	var best: Vector2i = Vector2i(-1, -1)
	var score: float = -INF
	for d in deltas:
		var c: Vector2i = here + d
		if not _flee_open(c):
			continue
		# Вертикальный сосед без пола — ствол, не шаг (#341).
		if d.y < 0 and not _flee_floor(c):
			continue
		if skip_back and c == _flee_left:
			continue
		var w: Vector2 = World.cell_to_world(c)
		var s: float = w.distance_to(origin) - World.light_at(c) * 48.0
		if s > score:
			score = s
			best = c
	return best


## Клетка, в которую пеший может шагнуть: в границах и не стена.
func _flee_open(c: Vector2i) -> bool:
	if not World.in_bounds(c.x, c.y):
		return false
	return World.astar == null or not World.astar.is_point_solid(c)


func _decide(dt: float, dist: float, light: float) -> void:
	if spy > 0:
		_decide_spy(dist)
		return
	# Налёт держит курс на базу. Свет клетки не разворачивает.
	if raid and approach_t > 0.0:
		state = St.CHASE
		alert = 2.0
		return
	# Осада главы важнее света: копатель идёт к постройке сквозь луч.
	if siege_target != null and is_instance_valid(siege_target) and kind == "burrower":
		target_machine = siege_target
		state = St.CHASE
		return
	if light > light_flee and not (seek_los and approach_t > 0.0):
		state = St.FLEE
		target_machine = null
		return
	# Пурпурный маяк (#168) зовёт рой и тень раньше горелки и бура.
	if kind == "swarm" or kind == "shade":
		var lure = World.lure_at(global_position, Balance.PHAROS_LURE_PX)
		if lure != null:
			target_machine = lure
			state = St.CHASE
			return
	match kind:
		"swarm":
			_seek_machine(dt, Balance.SWARM_SEEK_PX)
			if target_machine != null:
				state = St.CHASE
			elif dist < 420.0:
				state = St.CHASE
				alert = 2.0
			else:
				state = St.ROAM
		"shade":
			_seek_machine(dt, Balance.SHADE_SEEK_PX)
			if target_machine != null:
				state = St.CHASE
			elif loot_fish > 0:
				_decide_thief(dist)
			else:
				_decide_hunter(dist)
		"burrower":
			# Глава «Солнце» (#218): копатель идёт к постройке, не к герою.
			# Свет клетки его не разворачивает — иначе он стоит у луча всю ночь.
			if siege_target != null and is_instance_valid(siege_target):
				target_machine = siege_target
				state = St.CHASE
				alert = 2.0
			elif dist < Balance.BURROWER_HUNT_PX:
				# Вне главы чует игрока сквозь породу и роет к нему напрямую.
				state = St.CHASE
				alert = 2.0
			else:
				state = St.ROAM
		"doppel":
			state = St.CHASE if dist < DOPPEL_HUNT_PX else St.ROAM
		_:
			_decide_hunter(dist)


## Тень с рыбками из копилки (docs/workers.md § 8) — воришка: на героя не охотится, а убегает
## от него, если он ближе SHADE_LOOT_SHY px, и бродит неподалёку, пока он дальше. Бежит медленнее
## котика (_move_speed): догнать и прогнать импульсом можно.
##
## Птичка над тенью почти там же по X, и раньше тень разворачивалась при каждом её сдвиге — металась
## туда-сюда раз в секунду, и капля плюха, которая летит треть секунды, падала мимо (замер
## splash_chase, #1516). Теперь, пока герой ближе RUN_COMMIT px по горизонтали, тень бежит туда, куда
## уже бежала. Обогнал её дальше — разворачивается; в тупике — тоже (_run_aim).
func _decide_thief(dist: float) -> void:
	if dist < Balance.SHADE_LOOT_SHY:
		state = St.FLEE
		_flee_from = player.global_position
	else:
		state = St.ROAM


## Лазутчик соседа: к копилке, а потом прочь — от героя, если он рядом, иначе от копилки.
## Когда уходить, решает FairSpy.
func _decide_spy(dist: float) -> void:
	var bank: Node2D = spy_bank if is_instance_valid(spy_bank) else null
	if bank != null and not spy_leaves:
		target_machine = bank
		state = St.CHASE
		return
	target_machine = null
	state = St.FLEE
	if dist < Balance.SHADE_LOOT_SHY:
		_flee_from = player.global_position
	elif _flee_from == Vector2.ZERO and bank != null:
		_flee_from = bank.global_position


## Лазутчик у копилки: стоит и возится, а не дрожит вокруг середины клетки.
func _spy_at_bank() -> bool:
	return spy > 0 and state == St.CHASE and target_machine != null and is_instance_valid(target_machine) \
			and global_position.distance_to(target_machine.global_position) < 12.0


## Налётчик и лазутчик ниже обычной тени: проходят в дверь в одну клетку.
func _small() -> bool:
	return raid or spy > 0


## Чей это лазутчик. У клиента поля spy нет: сосед виден по имени, оно приходит с появлением.
func _spy_of() -> int:
	return spy if spy > 0 or display_name == "" else maxi(SPY_NAMES.find(display_name), 0)


## Охота эха: обзор, шум, память о недавней погоне.
func _decide_hunter(dist: float) -> void:
	if dist < (170.0 if Game.is_night() else 120.0) and _has_los():
		state = St.CHASE
		alert = 3.0
	elif player.noise > 28.0 and dist < 260.0:
		state = St.CHASE
		alert = 2.0
		target_pos = player.global_position
	elif alert > 0.0 and dist < 420.0:
		state = St.CHASE
	else:
		state = St.ROAM if dist > 260.0 else St.DORMANT


## Куда идём в погоне: к машине-цели, к лучу главы или к игроку.
func _chase_goal() -> Vector2:
	if target_machine != null and is_instance_valid(target_machine):
		return target_machine.global_position
	target_machine = null
	if approach_t > 0.0:
		return approach_at
	return player.global_position


## Скорость по состоянию. Эхо и копатель медленнее на свету игрока
## (как было у эха), остальным свет безразличен.
func _move_speed(player_light: float) -> float:
	# Гон сирены быстрее обычной ходьбы: рой и тень должны заметно уходить.
	if _forced_flee > 0.0:
		return ECHO_SPEED * speed_mul * 1.1
	if light_flee < INF:
		var s: float = 150.0
		if state == St.CHASE:
			s = 172.0 if player_light < 0.3 else 138.0
		elif state == St.FLEE:
			s = 175.0
		return s * speed_mul
	var base_speed: float = ECHO_SPEED * speed_mul
	if spy > 0:
		return Balance.SPY_SNEAK if state == St.CHASE else base_speed
	# Тень с рыбками убегает от героя во весь дух (_decide_thief) — и всё же медленнее котика.
	if state == St.FLEE and loot_fish > 0:
		return base_speed
	return base_speed if state == St.CHASE else base_speed * 0.6


## Смотрит ли игрок на двойника: лицом к нему, ближе DOPPEL_GAZE_PX, прямая
## видимость. Копает или крафтит — значит, не смотрит (§ 4.5).
func _gazed_at(dist: float) -> bool:
	if Game.players.size() > 1:   # СЕТЬ (ADR-002 § 4.2.5): взгляд любого героя
		return _net_gazed()
	if dist >= Balance.DOPPEL_GAZE_PX:
		return false
	var dx: float = global_position.x - player.global_position.x
	var pf = player.get("facing")
	if absf(dx) > 4.0 and pf is int and (1 if dx > 0.0 else -1) != int(pf):
		return false
	var mc = player.get("mining_cell")
	if mc is Vector2i and mc.x >= 0:
		return false
	if UI.blocking():
		return false
	return _has_los()


# ------------------------------------------------------------------ ДВИЖЕНИЕ

func _move_walking(dir: Vector2, speed: float, dt: float) -> void:
	if _small():
		dir = _ledge_jump(dir)
	# Прыжки через препятствия
	# Прыжок через порог — тот же, что в погоне. Без него отход упирается
	# в первую стену коридора и тело остаётся в кольце.
	if on_ground and absf(dir.x) > 0.2 and _blocked_ahead():
		vel.y = -280.0
		on_ground = false
	# Узел пути прямо над головой: dir.x == 0, порог выше не срабатывает.
	# Пеший стоит под клеткой до перестроения — налёт так и не доходит до удара.
	# Пол под узлом — шаг. Без пола тень не стоит: она висит и проходит клетку.
	# Стоянка без пола по-прежнему запрещена — её ловит _note_stuck, не прыжок.
	elif on_ground and dir.y < -0.75 and not _headroom_blocked() \
			and (_node_has_floor() or _hangs() or _raid_last()):
		vel.y = -280.0
		on_ground = false
		if path_i + 1 < path.size():
			var ahead_x: float = World.cell_to_world(path[path_i + 1]).x - global_position.x
			if absf(ahead_x) > 4.0:
				facing = 1 if ahead_x > 0.0 else -1
				vel.x = float(facing) * minf(speed, 120.0)

	vel.x = move_toward(vel.x, dir.x * speed, 900.0 * dt)
	if stun > 0.0 or frozen:
		vel.x = move_toward(vel.x, 0.0, 900.0 * dt)
	vel.y = minf(vel.y + 900.0 * dt, 520.0)
	# Вцепилась в постройку — встала. С разбега 160 px/с тень проезжала до 15 px, то есть почти
	# всю клетку: могла выскочить из неё, бросить грызть и вернуться.
	if raid_gnawing:
		vel.x = move_toward(vel.x, 0.0, 2700.0 * dt)
		# Под постройкой выкопали яму — тень висит на ней, а не падает.
		var hold: Vector2i = World.world_to_cell(global_position)
		if not _cell_floor(hold):
			vel.y = (World.cell_to_world(hold).y - global_position.y) * 6.0

	# phantom = true: шлюз для фантома стена и открытым (#31).
	# Налёт идёт пешком в дверь в одну клетку (16 px). Обычное тело 22 px
	# задевает панель над проёмом. Коллизия налёта 10×12, центр опущен к полу,
	# чтобы коробка целиком лежала в ряду двери. Рисунок не меняется.
	var box: Vector2 = body
	var origin: Vector2 = global_position
	if _small():
		box = Vector2(10.0, 12.0)
		origin.y += 2.0
	var res: Dictionary = World.move_body(origin, vel * dt, box, true)
	if _small():
		res["position"].y -= 2.0
	global_position = res["position"]
	if res["hit_y"]:
		vel.y = 0.0
		if res["on_ground"]:
			on_ground = true
	_blocked_x = bool(res["hit_x"])
	if res["hit_x"]:
		vel.x = 0.0
	if not res["hit_y"]:
		on_ground = false


## Уступ выше тени, а под его краем пусто: стены перед собой она не видит и с ходу проходила под
## край. Встаёт рядом с ним, прыгает прямо вверх и шагает на уступ. Так же — к постройке, под
## которой выкопали яму.
func _ledge_jump(dir: Vector2) -> Vector2:
	if path_i >= path.size():
		return dir
	var node: Vector2i = path[path_i]
	var from: Vector2i = path[path_i - 1] if path_i > 0 else _path_from
	var back: int = from.x - node.x
	if from.y <= node.y or from.y - node.y > RaidGround.JUMP or absi(back) != 1 \
			or World.is_phantom_solid_cell(Vector2i(node.x, from.y)):
		return dir
	var edge: Vector2 = World.cell_to_world(node)
	if global_position.y <= edge.y + 1.0:
		return dir
	if not on_ground:
		return Vector2.ZERO
	# Тело налёта — 10 px, край — в 8 px от середины клетки: ближе 13 px голова упрётся в уступ.
	var off: float = (global_position.x - edge.x) * float(back)
	if off < 13.0:
		return Vector2(back, 0.0)
	if off > 18.0:
		return Vector2(-back, 0.0)
	vel = Vector2(0.0, -280.0)
	on_ground = false
	return Vector2.ZERO


## Полёт роя: без гравитации, по обеим осям, лёгкое покачивание.
func _move_flying(dir: Vector2, speed: float, dt: float) -> void:
	var want: Vector2 = dir * speed
	if speed > 0.0:
		want.y += sin(jitter * 7.0) * 18.0
	vel = vel.move_toward(want, 1100.0 * dt)
	var res: Dictionary = World.move_body(global_position, vel * dt, body, true)
	global_position = res["position"]
	_blocked_x = bool(res["hit_x"])
	if res["hit_x"]:
		vel.x = 0.0
	if res["hit_y"]:
		vel.y = 0.0
	on_ground = bool(res["on_ground"])


# ------------------------------------------------------------------ ТИПЫ

## Ищем машину-цель не чаще раза в SEEK_INTERVAL: машин бывает сотни.
## Рой — горящая горелка, тень — горящая горелка или маяк под жёлтым (#170).
func _seek_machine(dt: float, radius: float) -> void:
	if target_machine != null and not is_instance_valid(target_machine):
		target_machine = null
	_seek_t -= dt
	if _seek_t > 0.0:
		return
	_seek_t = SEEK_INTERVAL
	var best: Node2D = null
	var best_d: float = radius
	for m in World.machines.values():
		if not is_instance_valid(m) or not _is_prey(m):
			continue
		var d: float = global_position.distance_to(m.global_position)
		if d < best_d:
			best_d = d
			best = m
	target_machine = best


## Подходит ли машина в цели этому типу. Рой — горящая горелка (или пурпурный
## маяк). Тень — горящая горелка или пурпурный маяк. Жёлтый — прожектор,
## не добыча: иначе «яркий свет» сам зовёт тень (развилка 3, #239 D1).
func _is_prey(m: Node) -> bool:
	if not (m is MachineBase):
		return false
	var mb: MachineBase = m
	if kind == "swarm" or kind == "shade":
		# Маяк под пурпурным — добыча и роя, и тени. Топлива у него нет:
		# тень бьёт его как машину, а не ест топку.
		if mb.kind == "Pharos" and int(mb.get("color")) == Beams.M and bool(mb.get("active")):
			return true
	if kind == "swarm":
		return mb.kind == "Burner" and mb.has_method("burning") and bool(mb.call("burning"))
	if kind == "shade":
		# Копилка с рыбками манит тень, пока лапы у неё не заняты добычей.
		if mb is FishPail:
			return loot_fish < Balance.SHADE_FISH_CARRY and (mb as FishPail).can_be_robbed()
		return mb.kind == "Burner" and mb.has_method("burning") and bool(mb.call("burning"))
	return false


## Рой у машины грызёт её; жужжание стаи — позиционным звуком.
func _swarm_tick(dt: float) -> void:
	_buzz_t -= dt
	if _buzz_t <= 0.0 and state == St.CHASE:
		_buzz_t = randf_range(BUZZ_MIN, BUZZ_MAX)
		Sfx.play_at("swarm", global_position, -10.0, randf_range(0.92, 1.08))
	_machine_attack(dt)


## Тень: у горелки съедает одну единицу топлива (как раньше уголь ТЭЦ).
## Маяк не осушить — тень бьёт его как машину.
func _shade_tick(dt: float) -> void:
	if spy > 0:   # что делать у копилки, решает FairSpy
		return
	var m: Node2D = target_machine
	if m == null or not is_instance_valid(m):
		return
	if global_position.distance_to(m.global_position) > MACHINE_REACH + 8.0:
		_drain_t = Balance.SHADE_DRAIN_PERIOD
		return
	if m is FishPail:
		# У копилки тень вытаскивает по рыбке за период; набрала, сколько унесёт, или брать
		# больше нечего — отходит с добычей (и до рассвета её ещё можно отбить).
		var pail: FishPail = m
		_drain_t -= dt
		if _drain_t <= 0.0:
			_drain_t = Balance.SHADE_DRAIN_PERIOD
			if pail.rob():
				loot_fish += 1
				_loot_pail = pail
				_loot_uid = pail.owner_uid
				queue_redraw()
		if loot_fish >= Balance.SHADE_FISH_CARRY or not pail.can_be_robbed():
			target_machine = null
		return
	if m is Burner and (m as Burner).burning():
		var burner: Burner = m
		_drain_t -= dt
		if _drain_t <= 0.0:
			_drain_t = Balance.SHADE_DRAIN_PERIOD
			if burner.burn_left > 0.0 or burner.fuel_units() > 0:
				# Как уголь ТЭЦ: одна единица за период, текущее пламя гаснет.
				burner.burn_left = 0.0
				burner.color = 0
				if burner.fuel_units() > 0:
					var top: Array = burner.fuel[0]
					top[1] = int(top[1]) - 1
					if int(top[1]) <= 0:
						burner.fuel.pop_front()
				burner.queue_redraw()
	else:
			# Пурпурный маяк не выключить и не осушить — тень бьёт его как машину.
		_machine_attack(dt)


## Удар по машине-цели раз в MACHINE_HIT_PERIOD: MachineBase.take_damage (#25),
## при hp <= 0 машина разрушается сама.
func _machine_attack(dt: float) -> void:
	var m: Node2D = target_machine
	if m == null or not is_instance_valid(m):
		return
	# Рой и тень бьют с 20 px. Осада копателя — иначе: тело 12×22 упирается
	# в твёрдую клетку башни, центр остаётся дальше 20 px, и удар не начинается.
	# Соседняя клетка (Чебышёв ≤ 1) для осады — досягаемость. Порог роя и тени
	# не трогаем. Синий мороз отсекает удар ниже, уже после этой проверки.
	if not _siege_in_reach(m) \
			and global_position.distance_to(m.global_position) > MACHINE_REACH:
		return
	_hit_t -= dt
	if _hit_t > 0.0:
		return
	_hit_t = Balance.MACHINE_HIT_PERIOD
	machine_hits += 1
	# Синий маяк держит осаду (#218): копатель доходит до кромки мороза,
	# но постройку не бьёт, пока луч синий. Без синего удар проходит.
	if _on_siege() and _siege_frozen():
		return
	if m is MachineBase:
		(m as MachineBase).take_damage(dmg)


## Копатель: если путь упёрся в породу, роет клетку перед собой (или под/над
## собой, если цель ниже/выше). Роет только природную породу: флаг "dig"
## в DB.tile_defs и твёрдость не выше BURROWER_DIG_MAX_HARD (§ 4.4).
func _burrow(dt: float) -> void:
	_dig_t -= dt
	if _dig_t > 0.0:
		return
	var to: Vector2 = target_pos - global_position
	if to.length() < 18.0:
		return
	# Роем, только когда идти некуда: пути нет, застряли или упёрлись в стену.
	if not (_path_failed or _blocked_x or _stuck_t > STUCK_TIME * 0.5 or path_i >= path.size()):
		return
	var c: Vector2i = World.world_to_cell(global_position)
	var foot: Vector2i = World.world_to_cell(global_position + Vector2(0.0, body.y * 0.5 - 2.0))
	var head: Vector2i = World.world_to_cell(global_position - Vector2(0.0, body.y * 0.5 - 2.0))
	var cands: Array[Vector2i] = []
	if absf(to.x) >= absf(to.y) * 0.7:
		var sx: int = 1 if to.x > 0.0 else -1
		cands.append(Vector2i(c.x + sx, foot.y))
		cands.append(Vector2i(c.x + sx, head.y))
	if to.y > 8.0:
		cands.append(Vector2i(c.x, foot.y + 1))
	elif to.y < -8.0:
		cands.append(Vector2i(c.x, head.y - 1))
	for cell in cands:
		var t: int = World.get_tile_v(cell)
		if not DB.tile_solid(t):
			continue
		if not can_dig(t):
			continue
		World.set_tile(cell.x, cell.y, IDs.T.AIR)
		tiles_dug += 1
		_dig_t = Balance.BURROWER_DIG_PERIOD
		_path_failed = false
		repath = 0.0
		UI.spawn_chip(cell, DB.tile_color(t))
		Sfx.play_at("mine", World.cell_to_world(cell), -12.0, 0.6)
		if Net.is_host():   # СЕТЬ: крошка и звук копки — клиентам
			_net_dig_fx(cell, t)
		return
	# Рыть нечего (или порода не по зубам) — пробуем снова чуть позже.
	_dig_t = Balance.BURROWER_DIG_PERIOD * 0.5


## Роет ли копатель этот тайл.
static func can_dig(t: int) -> bool:
	return DB.tile_diggable(t) and DB.tile_hard(t) <= Balance.BURROWER_DIG_MAX_HARD


# ------------------------------------------------------------------ СВЕТ, ОБЗОР

## Держать тело: погоня, сирена, подход к лучу, осада постройки.
## Иначе забытый фантом растворяется за пределом досягаемости.
func _keeps_body(dist: float) -> bool:
	# Налёт идёт на базу, пока герой в шахте. Дистанция до героя его не растворяет.
	if _small():
		return true
	if state == St.CHASE or _forced_flee > 0.0 or approach_t > 0.0 or _on_siege():
		return true
	# Волна (#333): отход уводит за 112 px. Без тела пауза не читается —
	# двойник растворяется на первом же шаге и давление не падает.
	if _wave_hold:
		return dist < 900.0
	return _age <= SPAWN_GRACE or dist <= _despawn_limit()


func _despawn_limit() -> float:
	## Днём фантомы уходят глубже, ночью запас больше — ночь должна пугать.
	return DESPAWN_DIST_NIGHT if Game.is_night() else DESPAWN_DIST


func _light_value() -> float:
	## Свет в точке фантома. Источники света статичны, суммировать их каждый
	## кадр — дорого: пересчитываем не чаще раза в LIGHT_INTERVAL.
	## Но если набор источников изменился (поставили или сняли светящийся
	## кристалл, пересобрался мир) — пересчитываем сразу: иначе фантом до
	## LIGHT_INTERVAL секунд не увидит, что стало светлее или темнее.
	var now: int = Time.get_ticks_msec()
	var sources: int = _light_source_count()
	if sources != _light_sources or now - _light_ms >= int(LIGHT_INTERVAL * 1000.0):
		_light_ms = now
		_light_sources = sources
		_light = World.light_at(World.world_to_cell(global_position))
	return _light


func _player_light_value(ppos: Vector2) -> float:
	## Свет в точке игрока. Кэш общий для всех фантомов сцены: считать его
	## отдельно на каждого фантома — та же самая дорогая сумма по всем
	## источникам света, только раз за другим.
	if Game.players.size() > 1:   # СЕТЬ: у каждого героя-цели свой свет
		return _net_player_light(ppos)
	var now: int = Time.get_ticks_msec()
	var sources: int = _light_source_count()
	if sources != _shared_light_sources or now - _shared_player_light_ms >= int(PLAYER_LIGHT_INTERVAL * 1000.0):
		_shared_player_light_ms = now
		_shared_light_sources = sources
		_shared_player_light = World.light_at(World.world_to_cell(ppos))
	return _shared_player_light


func _light_source_count() -> int:
	## Число источников света в мире. Меняется, когда игрок ставит или снимает
	## светящийся кристалл, а также когда мир перегенерируется. Реестр света
	## публичный — сверяемся с ним, чтобы вовремя сбросить кэш света.
	if World.lights == null:
		return -1
	return World.lights.size()


func _wander_target() -> Vector2:
	## Точка блуждания. Днём фантомы уходят в глубину прочь от игрока,
	## ночью просто кружат рядом.
	if player == null:
		return global_position + Vector2(randf_range(-110.0, 110.0), randf_range(-40.0, 40.0))
	var away: Vector2 = global_position - player.global_position
	if not Game.is_night() and away.length() > 1.0:
		var deep: Vector2 = global_position + away.normalized() * randf_range(120.0, 200.0)
		return deep + Vector2(randf_range(-30.0, 30.0), randf_range(-20.0, 20.0))
	return global_position + Vector2(randf_range(-110.0, 110.0), randf_range(-40.0, 40.0))


func _blocked_ahead() -> bool:
	return World.is_solid_at(global_position + Vector2(facing * 14.0, 0.0))


## Потолок в клетке над головой: прыжок вверх только разобьётся об него.
func _headroom_blocked() -> bool:
	return World.is_solid_at(global_position + Vector2(0.0, -20.0))


## Пол под узлом над головой. Нет пола — прыжок в шахту, идём вбок.
func _node_has_floor() -> bool:
	if path_i >= path.size():
		return false
	return World.is_solid_cell(path[path_i] + Vector2i.DOWN)


## Тень висит: проход через клетку без пола — движение, не стоянка.
## Рой и так летает. Эхо, копатель и двойник по-прежнему не прыгают в шахту.
func _hangs() -> bool:
	return kind == "shade"


## Последний узел дороги налёта — сама постройка. Пола под ней может и не быть: тень подпрыгнет
## и вцепится.
func _raid_last() -> bool:
	return _by_raid_road() and path_i == path.size() - 1


## Идёт дорогой налёта (RaidGround): налёт — к постройке, лазутчик — к копилке.
func _by_raid_road() -> bool:
	return raid and approach_t > 0.0 or spy > 0 and state == St.CHASE


func _has_los() -> bool:
	## Кэшированная линия видимости: луч по клеткам стоит слишком дорого,
	## чтобы считать его каждый кадр. Пересчитываем по таймеру,
	## при заметном сдвиге игрока или при смене клетки фантома.
	if player == null:
		return false
	var ppos: Vector2 = player.global_position
	var my_cell: Vector2i = World.world_to_cell(global_position)
	var now: int = Time.get_ticks_msec()
	if now - _los_ms >= int(LOS_INTERVAL * 1000.0) \
			or ppos.distance_to(_los_player_pos) > LOS_PLAYER_SHIFT \
			or my_cell != _los_cell:
		_los_ms = now
		_los_player_pos = ppos
		_los_cell = my_cell
		_los = _compute_los(my_cell, World.world_to_cell(ppos))
	return _los


func _compute_los(from: Vector2i, to: Vector2i) -> bool:
	var hit: Vector2i = World.first_solid_on_ray(World.cell_to_world(from), World.cell_to_world(to), false)
	return hit == Vector2i(-1, -1) or hit == to


# ------------------------------------------------------------------ ПУТЬ

func _track_progress(dnode: float, dt: float) -> void:
	## Следим, продвигается ли фантом по пути: если к очередному узлу
	## подобраться не удаётся, фантом застрял — прежний путь больше не годится
	## и его надо перестроить.
	_stuck_t += dt
	if dnode < _stuck_best - STUCK_PROGRESS:
		_stuck_best = dnode
		_stuck_t = 0.0


func _flank_dir(to_target: Vector2) -> Vector2:
	## Обход препятствия: шаг вбок от цели, направление обхода меняем со временем.
	var perp: Vector2 = Vector2(-to_target.y, to_target.x)
	if perp.length() < 0.001:
		return Vector2.ZERO
	perp = perp.normalized() * _flank_side
	# Немного вперёд по направлению цели, чтобы не уползать назад.
	return (perp + to_target.normalized() * 0.35).normalized()


func _nearest_free_cell(c: Vector2i) -> Vector2i:
	## Ближайшая свободная клетка вокруг c (спираль по радиусу).
	for r in range(1, 7):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) != r and absi(dy) != r:
					continue
				var t: Vector2i = c + Vector2i(dx, dy)
				if World.astar.is_in_boundsv(t) and not World.astar.is_point_solid(t):
					return t
	return Vector2i(-1, -1)


func _rebuild_path() -> void:
	rebuilds += 1
	path.clear()
	path_i = 0
	_path_failed = false
	_aim_pos = target_pos
	_stuck_t = 0.0
	_stuck_best = INF
	if World.astar == null:
		_path_failed = true
		return
	var from: Vector2i = World.world_to_cell(global_position)
	var to: Vector2i = World.world_to_cell(target_pos)
	if not World.astar.is_in_boundsv(from) or not World.astar.is_in_boundsv(to):
		_path_failed = true
		return
	# Стартовая клетка может оказаться в стене — ищем свободную рядом.
	if World.astar.is_point_solid(from):
		var alt_from: Vector2i = _nearest_free_cell(from)
		if alt_from.x < 0:
			_path_failed = true
			return
		from = alt_from
	if World.astar.is_point_solid(to):
		# Цель в сплошной клетке: ищем ближайшую проходимую клетку рядом с ней.
		# Раньше здесь стоял `return` внутри цикла по смещениям — из-за этого
		# ни один вариант не проверялся и путь не строился вовсе.
		var alt: Vector2i = _nearest_free_cell(to)
		if alt.x < 0:
			# Проходимых клеток рядом нет — путь не строим вовсе.
			_path_failed = true
			return
		to = alt
		# И идём к этой клетке, а не в стену.
		_aim_pos = World.cell_to_world(alt)
	# Пеший не начинает шаг с клетки без пола (#341). A* срезает через
	# воздух над колонной, и тело стоит. Ищем путь, где каждый шаг —
	# на пол. Телепорта вверх по стволу нет. Пусто — обычный A*.
	var p: Array[Vector2i] = []
	if _by_raid_road() and RaidGround.near(from, to):
		# Налёт идёт той дорогой, по которой выбран вход. Общий поиск не запрыгивает на две клетки: в
		# пещере тень застревала в яме и поворачивала на полпути (замер, #1516). Дороги нет — идёт к
		# стене дома, а не обыскивает весь мир дважды в секунду.
		_take_path(RaidGround.new().route(from, to))
		return
	if not flying:
		p = _walk_path(from, to)
	if p.size() <= 1:
		p = World.astar.get_id_path(from, to)
	if not flying and p.size() > 1 and not _step_ok(p[0], p[1]):
		var around: Array[Vector2i] = _shaft_detour(from, to)
		if not around.is_empty():
			p = around
	_take_path(p)


## Путь принят. Первая клетка — та, где тень стоит; только она одна — уже пришли; пусто — пути нет.
func _take_path(p: Array[Vector2i]) -> void:
	if p.size() > 1:
		_path_from = p[0]
		var sliced: Array[Vector2i] = []
		var end_i: int = mini(p.size(), PATH_MAX_NODES)
		for i in range(1, end_i):
			sliced.append(p[i])
		path = sliced
		path_i = 0
		_path_target = target_pos
	elif p.size() == 1:
		# Мы уже в целевой клетке — путь пуст, но это не провал.
		_path_target = target_pos
	else:
		# Пути нет вовсе — фантом не должен тут застрять.
		_path_failed = true


## Пеший путь: каждый шаг на клетку с полом. A* этого не знает и
## срезает через воздух над колонной (#341). Окно — вокруг from и to,
## не вся карта: ночной поиск не должен обходить мир.
func _walk_path(src: Vector2i, goal: Vector2i) -> Array[Vector2i]:
	if World.astar == null:
		return []
	# Отход уводит на 200 px (12 клеток). Окно ±6 обрывало второй заход
	# на середине коридора, и тело возвращалось по A* через воздух.
	var span: int = absi(goal.x - src.x) + absi(goal.y - src.y)
	if span > 48:
		return []
	var pad: int = 14
	var x0: int = mini(src.x, goal.x) - pad
	var x1: int = maxi(src.x, goal.x) + pad
	var y0: int = mini(src.y, goal.y) - pad
	var y1: int = maxi(src.y, goal.y) + pad
	var seen: Dictionary = {}
	var prev: Dictionary = {}
	var q: Array[Vector2i] = [src]
	seen[_cell_key(src)] = true
	var guard: int = 0
	var found: bool = false
	while not q.is_empty() and guard < 2400:
		var c: Vector2i = q.pop_front()
		guard += 1
		if c == goal:
			found = true
			break
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, -1)]:
			var n: Vector2i = c + d
			if n.x < x0 or n.x > x1 or n.y < y0 or n.y > y1:
				continue
			var key: String = _cell_key(n)
			if seen.has(key):
				continue
			if not World.astar.is_in_boundsv(n) or World.astar.is_point_solid(n):
				continue
			if not _step_ok(c, n):
				continue
			if n != goal and not _cell_floor(n):
				continue
			seen[key] = true
			prev[key] = c
			q.append(n)
	if not found:
		return []
	var out: Array[Vector2i] = []
	var cur: Vector2i = goal
	while true:
		out.append(cur)
		if cur == src:
			break
		cur = prev[_cell_key(cur)]
	out.reverse()
	return out


func _cell_floor(c: Vector2i) -> bool:
	var below: Vector2i = c + Vector2i.DOWN
	return World.astar != null and World.astar.is_in_boundsv(below) and World.astar.is_point_solid(below)


func _cell_key(c: Vector2i) -> String:
	return "%d,%d" % [c.x, c.y]


## Обход ствола: клетка рядом, куда пеший шагает, и откуда первый шаг A*
## тоже не в воздух. Телепорт не делаем. Пусто — обхода нет.
func _shaft_detour(here: Vector2i, goal: Vector2i) -> Array[Vector2i]:
	if World.astar == null:
		return []
	var saved: Array[Vector2i] = []
	for r in range(1, 9):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) != r and absi(dy) != r:
					continue
				var c: Vector2i = here + Vector2i(dx, dy)
				if not World.astar.is_in_boundsv(c) or World.astar.is_point_solid(c):
					continue
				if not _step_ok(here, c):
					continue
				var p: Array[Vector2i] = World.astar.get_id_path(c, goal)
				if p.size() <= 1:
					continue
				var out: Array[Vector2i] = [here]
				for i in range(p.size()):
					out.append(p[i])
				if not _path_steppable(out):
					continue
				if out.size() <= PATH_MAX_NODES:
					return out
				if saved.is_empty():
					saved = out
	if not saved.is_empty():
		return saved
	return []


## Весь путь пеший: каждый шаг вбок, вниз или вверх на пол.
## Дыра в середине иначе срезается A*, и тело стоит на ней (#341).
func _path_steppable(p: Array[Vector2i]) -> bool:
	for i in range(1, p.size()):
		if not _step_ok(p[i - 1], p[i]):
			return false
	return true


## Стоянка в CHASE: тело не сдвинулось больше 4 px. Дольше 5 с — печать
## под --pressure-diag, один раз на стоянку (#341).
func _note_chase_still(dt: float) -> void:
	if state != St.CHASE or flying or stun > 0.0 or frozen:
		_chase_still = 0.0
		_chase_noted = false
		return
	if global_position.distance_to(_chase_spot) > 4.0:
		_chase_spot = global_position
		_chase_still = 0.0
		_chase_noted = false
		return
	_chase_still += dt
	if _chase_still > 5.0 and not _chase_noted:
		_chase_noted = true
		if OS.get_cmdline_user_args().has("--pressure-diag"):
			var here: Vector2i = World.world_to_cell(global_position)
			var nxt: Vector2i = path[path_i] if path_i < path.size() else Vector2i(-1, -1)
			print("  стоянка CHASE %s (%d,%d) %.0f с клетка=(%d,%d) свет=%.2f" % [
				kind, here.x, here.y, _chase_still, nxt.x, nxt.y, _light])


## Шаг с a на b. Вбок и вниз — всегда (вниз тело падает само).
## Вверх — только если под клеткой есть пол: иначе это ствол шахты,
## и пеший прыжок туда не делается (#341).
func _step_ok(a: Vector2i, b: Vector2i) -> bool:
	if b.y >= a.y:
		return true
	var below: Vector2i = b + Vector2i.DOWN
	if not World.in_bounds(below.x, below.y):
		return false
	return World.astar != null and World.astar.is_point_solid(below)


# ------------------------------------------------------------------ УРОН

func apply_stun(t: float) -> void:
	if net_puppet:   # СЕТЬ: оглушение считает хост
		return
	stun = maxf(stun, t)
	# Стан сильнее сирены: пока стоим, гон не решает.
	# Волна (#333) — нет: синий маяк иначе обрывает отход в тот же кадр,
	# и двойник остаётся в 112 px до рассвета.
	if _wave_hold:
		return
	_forced_flee = 0.0
	_flee_from = Vector2.ZERO
	_wave_hold = false


## Осада жива: постройка на месте, копатель ещё идёт к ней.
func _on_siege() -> bool:
	return kind == "burrower" and siege_target != null and is_instance_valid(siege_target)


## Копатель на осаде стоит в соседней клетке машины: тело не влезает в клетку башни.
## Рой и тень сюда не попадают — у них нет осады, порог остаётся 20 px.
func _siege_in_reach(m: Node2D) -> bool:
	if not _on_siege() or m != siege_target or not ("cell" in m):
		return false
	var mine: Vector2i = World.world_to_cell(global_position)
	var mc: Vector2i = m.cell
	return maxi(absi(mine.x - mc.x), absi(mine.y - mc.y)) <= 1


## Синий маяк в радиусе мороза: осада не бьёт, пока он горит.
func _siege_frozen() -> bool:
	if not (siege_target is Pharos):
		return false
	var ph: Pharos = siege_target as Pharos
	if ph.color != Beams.B or not ph.active:
		return false
	var c: Vector2i = World.world_to_cell(global_position)
	var r: int = ph.blue_radius()
	return maxi(absi(c.x - ph.cell.x), absi(c.y - ph.cell.y)) <= r + 1


## Глава «Солнце» (#218): идти к постройке, пока она стоит. Свет клетки
## не разворачивает — иначе копатель замирает у луча и до базы не доходит.
## Сеть не трогает: клиент рисует позицию из пакета хоста.
func siege(machine: Node2D) -> void:
	if net_puppet or not alive or machine == null or not is_instance_valid(machine):
		return
	siege_target = machine
	target_machine = machine
	state = St.CHASE
	alert = 2.0
	repath = 0.0


## Глава «Огонь» (#215): идти к точке t секунд, пока свет не вспугнет.
## Стан, сирена и свет ярче light_flee перебивают. Сеть не трогает: клиент
## рисует позицию из пакета хоста.
## Директор (#268): вести к герою сквозь свет до первой прямой видимости.
## После LOS порог света обычный. Глава зовёт approach без этого флага.
func seek_until_seen(t: float, at: Vector2) -> void:
	seek_los = true
	approach(t, at)


func approach(t: float, at: Vector2) -> void:
	if net_puppet or not alive or t <= 0.0:
		return
	approach_t = maxf(approach_t, t)
	approach_at = at
	if state != St.FLEE and stun <= 0.0:
		state = St.CHASE
		target_machine = null
		siege_target = null
		repath = 0.0


## Сколько тени налёта осталось до постройки at, px: по дороге, а нет дороги — напрямик. Раньше
## налёт мерил только напрямик, и тень, которая обходит холм, считалась застрявшей.
func raid_left(at: Vector2) -> float:
	var ahead: int = path.size() - path_i
	return maxf(global_position.distance_to(at), float(ahead * World.TILE))


## Постройку, к которой шёл налёт, унесли: тень идёт к другой и грызть начинает заново.
func raid_turn(at: Vector2) -> void:
	raid_gnaw = 0.0
	_gnaw_told = false
	approach(8.0, at)


## Тени и ниндзя не дружат (ADR-024): тень, которую задела звёздочка ниндзя, t секунд идёт
## к бросившему (точка at), а не к герою. Курс директора к герою (seek_los) на этом кончается:
## дальше тень охотится сама. Налёт на базу, осада главы и оглушённая тень идут своим чередом.
## true — тень отвлеклась.
func grudge(t: float, at: Vector2) -> bool:
	if net_puppet or not alive or t <= 0.0 or _small() or _on_siege() or stun > 0.0:
		return false
	seek_los = false
	approach_t = t
	approach_at = at
	if state != St.FLEE:
		state = St.CHASE
		target_machine = null
		repath = 0.0
	return true


## Сирена (#172): FLEE на t секунд от точки from, независимо от light_flee.
## Рой и тень света не боятся — от сирены бегут так же. Пока таймер > 0,
## _decide состояние не меняет. Стан и смерть — исключения (их проверяет _tick).
func force_flee(t: float, from: Vector2 = Vector2.ZERO) -> void:
	drop_fish()
	wave_hold(t, from, false)


## Тень бросает унесённые рыбки (хост): их прогнали сиреной, звоном сторожа или рассеяли.
## Рыбки возвращаются в копилку, а если её уже нет или она полна — хозяину в кошелёк.
func drop_fish() -> void:
	if spy > 0:
		if not net_puppet:
			Game.fair.spy.caught(self, player.global_position if is_instance_valid(player) else Vector2.ZERO)
		return
	if loot_fish <= 0 or net_puppet:
		return
	var n: int = loot_fish
	loot_fish = 0
	var pail: FishPail = _loot_pail as FishPail if _loot_pail != null and is_instance_valid(_loot_pail) \
			and not _loot_pail.is_queued_for_deletion() else null
	_loot_pail = null
	if pail != null:
		pail.give_back(n)
	elif _loot_uid >= 0:
		# Копилку сняли: рыбки — хозяину в кошелёк, если он в игре.
		var heroes: Array = Game.players if not Game.players.is_empty() else [Game.local_player]
		for h in heroes:
			if h != null and is_instance_valid(h) and (WormPets.uid_of(h) == _loot_uid
					or (_loot_uid == 0 and WormPets.is_local(h))):
				Game.give_fish(h, n, "", 0, "back")
				Farm.note(_loot_uid, "lost", -n)
				if h.has_method("tell"):
					h.tell(Tr.pack("Тень бросила рыбки: %s — тебе в кошелёк.", [FishPail.fishes_word(n)]), Color(0.75, 1.0, 0.7))
				break
	queue_redraw()


func _begin_breath() -> void:
	_touch_s = 0.0
	# Общий выдох мог прийти до личного набора — тогда число ещё не снято.
	if _ring_n <= 0:
		_ring_n = _ring_mates()
	var span: Vector2 = _span_for(_ring_n)
	_breath_rest = span.x
	_breath_cap = span.y
	_breath = _breath_cap
	_breath_out = true
	_breath_gone = false
	_breath_n += 1
	# Минимум — с приказа, не с выхода за 200. Пеший шаг часто
	# не доходит до вентиляции, и часы «после выхода» не начинались.
	# Потолок — длительность этой стаи: wave_hold не обрывает отход раньше.
	wave_hold(_breath_cap, _touch_anchor())


## Общий выдох ночи (#333, раунд 9). Часы задаёт Threat, не личный цикл:
## отход 16 или 20 с целиком, пауза после — тоже оттуда. Личный _span_for
## сюда не подмешивается, иначе одиночка снова уйдёт на 8/12.
func breath_union(rest: float, pause: float) -> void:
	if not alive or net_puppet:
		return
	if raid and not raid_struck:
		return
	if _breath > 0.0 or _breath_out:
		return
	_touch_s = 0.0
	if _ring_n <= 0:
		_ring_n = _ring_mates()
	_breath_rest = rest
	_breath_cap = rest
	_breath_pause = pause
	_breath = rest
	_breath_out = true
	_breath_gone = false
	_breath_n += 1
	wave_hold(rest, _touch_anchor())


## Нет пути к якорю дольше 3 с — застряли. Пауза 2 с, потом перерождение.
## Кадр с путём обнуляет счётчик: это не стоянка. Потолок — 3 за ночь.
func _note_stuck(dt: float) -> void:
	if flying or net_puppet or not alive or raid or kind == "burrower":
		_stuck_path = 0.0
		return
	if _reborn_n >= STUCK_REBORN or not Threat.reborn_room(kind):
		return
	if _forced_flee > 0.0 or _wave_hold or _breath_out:
		_stuck_path = 0.0
		return
	# Путь к якорю уже считает _rebuild_path. Повторный A* здесь на ночи
	# без обороны не отпускает кадр. Застревание — нет пути или узел не
	# проходится дольше 3 с. Кадр с прогрессом обнуляет счётчик.
	if not _path_failed and _stuck_t < STUCK_TIME:
		_stuck_path = 0.0
		return
	_stuck_path += dt
	if _stuck_path > STUCK_PATH:
		_stuck_path = 0.0
		_stuck_pause = STUCK_PAUSE
		path.clear()
		path_i = 0


## Перерождение: директор ищет клетку с путём, мы только сбрасываем подход.
func _reborn() -> void:
	if not alive or net_puppet or _reborn_n >= STUCK_REBORN or not Threat.reborn_room(kind):
		return
	var was: Vector2 = global_position
	var cell: Vector2i = Threat.reborn_cell(self, _reborn_from)
	if cell.x < 0:
		return
	var at: Vector2 = World.cell_to_world(cell) + Vector2(0.0, 5.0)
	global_position = at
	spawn_point = at
	vel = Vector2.ZERO
	path.clear()
	path_i = 0
	_path_failed = false
	_stuck_t = 0.0
	_stuck_best = INF
	_stuck_path = 0.0
	target_machine = null
	_reborn_from = cell
	_reborn_n += 1
	var hero: Vector2 = player.global_position if player != null and is_instance_valid(player) else at
	seek_until_seen(30.0, hero)
	Threat.note_reborn(was, at, _reborn_n, kind)


func _touch_breath(dt: float) -> void:
	if _breath > 0.0 or _breath_out:
		_touch_s = 0.0
		var near: float = _touch_near()
		# 200 px — цель отхода, не условие возврата. Часы идут всегда.
		# Минимум этой стаи держим, даже если цель уже взята. Потолок
		# возвращает к охоте, даже если 200 px так и не набрали.
		if near >= TOUCH_AWAY:
			_breath_gone = true
		_breath = maxf(0.0, _breath - dt)
		var cap: float = _breath_cap if _breath_cap > 0.0 else TOUCH_CAP
		var rest: float = _breath_rest if _breath_rest > 0.0 else TOUCH_REST
		var held: float = cap - _breath
		var done: bool = _breath <= 0.0 or (held >= rest and _breath_gone)
		if done:
			_breath = 0.0
			_breath_gone = false
			_breath_out = false
			# Общий выдох уже записал свою паузу. Личный — от числа на входе.
			# Одиночке паузы нет: счётчик снова копится сразу.
			if _breath_pause <= 0.0:
				_breath_pause = _pause_for(_ring_n if _ring_n > 0 else 1)
			if _breath_pause <= 0.0:
				_ring_n = 0
			return
		var anchor: Vector2 = _touch_anchor()
		if not _wave_hold or _flee_from.distance_to(anchor) > 32.0 or _forced_flee < _breath:
			wave_hold(_breath, anchor)
		return
	if _breath_pause > 0.0:
		_breath_pause = maxf(0.0, _breath_pause - dt)
		_touch_s = 0.0
		if _breath_pause <= 0.0:
			_ring_n = 0
		return
	# Тень с рыбками не давит, а убегает: выдох увёл бы её к вентиляции, хоть сквозь пруд.
	if loot_fish <= 0 and _touch_near() <= TOUCH_RING:
		# Число снимаем на первом кадре набора и не пересчитываем:
		# сосед на границе 112 px иначе мигает стоянку каждый кадр.
		if _touch_s <= 0.0:
			_ring_n = _ring_mates()
		_touch_s += dt
		if _touch_s >= _hold_for(_ring_n):
			_begin_breath()
	else:
		# Касание непрерывное: кадр вне кольца обнуляет счётчик до отхода.
		_touch_s = 0.0
		_ring_n = 0


## Ближайшая дистанция до героя или машины базы, px.
## Только поставленные игроком: горелка, маяк, накопитель, смеситель,
## зеркало, призма, грядка. Полный обход World.machines — тысячи клеток,
## и ночь на автопилоте не доигрывается.

## Сколько живых не-налётных тел сейчас в кольце 112 px, включая себя.
## Порог и длительность выдоха от этого числа, не от уровня ночи.
func _ring_mates() -> int:
	var n: int = 0
	var tree: SceneTree = get_tree()
	if tree == null:
		return 1
	for p in tree.get_nodes_in_group("phantom"):
		if not is_instance_valid(p) or not bool(p.get("alive")):
			continue
		if bool(p.get("raid")) and not bool(p.get("raid_struck")):
			continue
		if p.get("siege_target") != null or int(p.get("spy")) > 0:
			continue
		if not p.has_method("_touch_near"):
			continue
		if float(p._touch_near()) <= TOUCH_RING:
			n += 1
	return maxi(n, 1)


## Стоянка той стаи, что вошла. Пересчёта нет: n снят на первом кадре.
func _ring_hold() -> float:
	return _hold_for(_ring_n if _ring_n > 0 else _ring_mates())


func _hold_for(n: int) -> float:
	if n >= 3:
		return SWARM_HOLD
	if n == 2:
		return PAIR_HOLD
	return TOUCH_HOLD


## Минимум и потолок отхода, с. Пара — 8. Стая — 12.
## Одиночка — 8/12: отход может кончиться на 200 px, потолок 12 с.
func _span_for(n: int) -> Vector2:
	if n >= 3:
		return Vector2(SWARM_REST, SWARM_CAP)
	if n == 2:
		return Vector2(PAIR_REST, PAIR_CAP)
	return Vector2(TOUCH_REST, TOUCH_CAP)


## Пауза после выдоха, с. Счётчик касания в ней не копится.
func _pause_for(n: int) -> float:
	if n >= 3:
		return SWARM_PAUSE
	if n == 2:
		return PAIR_PAUSE
	return SOLO_PAUSE


func _touch_near() -> float:
	var best: float = INF
	if player != null and is_instance_valid(player):
		best = global_position.distance_to(player.global_position)
	# Кольцо — герой и поставленная база (#345). Сундук руин в 112 px
	# закрывал выдох, пока тело ещё шло к маяку: отход снимал его до
	# кольца давления, и доля ночи не добирала секунды.
	for m in _touch_base():
		# Кэш живёт 0.5 с: осада и потеря горелки освобождают машину раньше.
		# Обращение к freed даёт SCRIPT ERROR каждый кадр и глушит выдох.
		if not is_instance_valid(m) or not (m is Node2D):
			continue
		# Та же точка, что у давления ночи: центр клетки, не спрайт.
		# Спрайт маяка выше ряда, и тело в 80 px от клетки не копило касание.
		var spot: Vector2 = m.global_position
		if m.get("cell") is Vector2i:
			spot = World.cell_to_world(m.cell)
		best = minf(best, global_position.distance_to(spot))
	return best


## Точка, от которой отходим: ближайшая машина базы или герой.
func _touch_anchor() -> Vector2:
	var best: Vector2 = global_position
	var best_d: float = INF
	if player != null and is_instance_valid(player):
		best = player.global_position
		best_d = global_position.distance_to(player.global_position)
	for m in _touch_base():
		if not is_instance_valid(m) or not (m is Node2D):
			continue
		var spot: Vector2 = m.global_position
		if m.get("cell") is Vector2i:
			spot = World.cell_to_world(m.cell)
		var d: float = global_position.distance_to(spot)
		if d < best_d:
			best_d = d
			best = spot
	return best


const TOUCH_KINDS: Array[String] = ["Burner", "Pharos", "Accumulator", "Mixer", "Mirror", "Prism", "SporeBed"]


func _touch_base() -> Array:
	_touch_cache_t -= get_physics_process_delta_time()
	if _touch_cache_t > 0.0:
		# Кэш мог устареть внутри 0.5 с: осада уничтожает горелку между
		# пересборами. Освобождённые не отдаём — иначе _touch_near падает.
		var live: Array = []
		for m in _touch_cache:
			if is_instance_valid(m) and m is Node2D:
				live.append(m)
		if live.size() != _touch_cache.size():
			_touch_cache = live
		return _touch_cache
	_touch_cache_t = 0.5
	_touch_cache = []
	for m in World.machines.values():
		if not is_instance_valid(m) or not (m is Node2D):
			continue
		if String(m.get("kind")) in TOUCH_KINDS:
			_touch_cache.append(m)
	return _touch_cache


## Цель отхода: вентиль не ближе 200 px от якоря. Клетка своего ряда у ядра —
## порода, пути нет, тело остаётся в 112 px. Вентиль — точка, из которой
## фантом пришёл. A* здесь не строим: на кадре отзыва он снимал двойника.
func _wave_aim() -> Vector2:
	var origin: Vector2 = _flee_from if _flee_from != Vector2.ZERO else global_position
	var need: float = TOUCH_AWAY
	var best: Vector2 = Vector2.ZERO
	var best_d: float = INF
	var loose: Vector2 = Vector2.ZERO
	var loose_d: float = INF
	for v in World.vents:
		var w: Vector2 = World.cell_to_world(v)
		var far: float = w.distance_to(origin)
		if far + 8.0 < need:
			continue
		var d: float = global_position.distance_to(w)
		if d < 24.0:
			continue
		if d < loose_d:
			loose_d = d
			loose = w
		if not _vent_reachable(v):
			continue
		if d < best_d:
			best_d = d
			best = w
	if best_d < INF:
		return best + Vector2(0.0, 5.0)
	if loose_d < INF:
		return loose + Vector2(0.0, 5.0)
	var sx: float = 1.0 if global_position.x >= origin.x else -1.0
	if flying:
		return _wave_aim_air(origin, sx)
	return global_position + Vector2(need * sx, 0.0)


## Отход летуна, когда вентиля дальше 200 px от якоря нет: в ту сторону, откуда он
## пришёл, на WAVE_AWAY_AIR за ближайшую машину базы или героя — и висеть там до
## конца отхода. Раньше цель была «ещё 200 px от себя» и уходила вместе с телом:
## рой летел, пока не упрётся в край мира. На сиде 6006 (night_siege_3: вентиль
## один и у самой базы) стая за первый выдох улетела на 300 клеток, к следующему
## подходу не вернулась, и ночь 3 без обороны не стоила базе ни одной машины.
## Сторона выбирается раз на отход: ближайшая машина посреди базы меняется
## с каждым шагом, и стая металась бы между соседями. Отсчёт от ближайшей,
## а не от точки отзыва: отзыв волны считает от релея, и стая повисла бы над
## горелками. Пеший — как раньше: его держит порода.
func _wave_aim_air(origin: Vector2, sx: float) -> Vector2:
	var at: Vector2 = _touch_anchor()
	if at.is_equal_approx(global_position):
		at = origin
	if _wave_side == 0:
		var home: float = spawn_point.x - at.x
		if absf(home) >= WAVE_SIDE_MIN:
			_wave_side = 1 if home > 0.0 else -1
		else:
			_wave_side = 1 if sx > 0.0 else -1
	var side: float = float(_wave_side)
	var off: float = maxf(WAVE_AWAY_AIR, side * (global_position.x - at.x))
	return Vector2(at.x + side * off, global_position.y)


## Вентиль достижим пешком: открыт и в радиусе пары клеток есть пол.
func _vent_reachable(v: Vector2i) -> bool:
	if not _flee_open(v):
		return false
	for dy in range(0, 4):
		for dx in range(-2, 3):
			if _flee_floor(v + Vector2i(dx, -dy)):
				return true
	return false


func wave_hold(t: float, from: Vector2 = Vector2.ZERO, hold: bool = true) -> void:
	if net_puppet or not alive:
		return
	_forced_flee = maxf(_forced_flee, t)
	if not _wave_hold:
		_wave_side = 0
	_wave_hold = hold
	if from != Vector2.ZERO:
		_flee_from = from
	state = St.FLEE
	target_machine = null
	siege_target = null
	# Подход к герою иначе перебивает отход, как только таймер сирены кончится
	# на один кадр раньше. Волна сама выпустит следующую.
	if hold:
		approach_t = 0.0
		seek_los = false


## Удар по тени из точки from. foe_star — её задела звёздочка ниндзя (тени и ниндзя не
## дружат, ADR-024): рассеется — это не заслуга героя, ни счёта, ни рыбок за неё нет.
func take_damage(amount: float, from: Vector2, foe_star: bool = false) -> void:
	if not alive or net_puppet:   # СЕТЬ: урон марионетке считает хост
		return
	if spy > 0:   # лазутчика не рассеивают, а ловят: ни угля, ни рыбки за тень
		Game.fair.spy.caught(self, from)
		return
	hp -= amount
	if kind == "doppel" and Game.players.size() > 1:   # СЕТЬ (MP-J): удар — «глюк», проступает облик
		_net_reveal()
	# Рой рассыпается с одного удара — и от взмаха, и от импульса (§ 4.5).
	if kind == "swarm":
		hp = 0.0
	alert = 4.0
	# Волна директора (#333): удар маяка не возвращает в погоню.
	# Иначе отход обрывается в тот же кадр, и паузы между подходами нет.
	# Смерть ниже — как обычно.
	if not _wave_hold:
		state = St.CHASE
		target_pos = from
		# Удар сбивает гон сирены: раненый снова охотится.
		_forced_flee = 0.0
		_flee_from = Vector2.ZERO
		vel += (global_position - from).normalized() * 90.0
	if hp <= 0.0:
		alive = false
		if raid:
			Threat.raid_repelled()
		var said: String = DISPELLED_BY_STAR if foe_star else DISPELLED
		if not foe_star:
			Game.stats_kills += 1
			PlayDiary.act(_killer_near(from), "kill", kind)   # дневник прогона (#1479)
			Game.give_fish(_killer_near(from), int(Balance.PHANTOM_FISH.get(kind, 0)), "", 0, "shadow")
		Game.notify(said, Color(0.5, 0.9, 1.0))
		Sfx.play("craft", -6.0, 0.8)
		if Net.is_host():   # СЕТЬ: «рассеян» — всей команде
			_net_killed(said)
		drop_fish()
		_drop_loot()
		_drop_black_box()
		queue_free()


## Герой ближе всех к точке удара — ему рыбка за рассеянного фантома (Shop).
## Удар маяка или кота (не героя) далеко от героев — рыбки нет.
func _killer_near(at: Vector2) -> Node2D:
	var heroes: Array = Game.players
	if heroes.is_empty() and Game.local_player != null:
		heroes = [Game.local_player]
	for h in heroes:
		if h != null and is_instance_valid(h) and (h as Node2D).global_position.distance_to(at) < 40.0:
			return h
	return null


## Добыча с фантома (ADR-005 § 6.4, #174): тень отдаёт уголь, мотылёк роя — медь,
## копатель — железную руду из породы.
## Горелки ещё нет (#164): уголь — то же топливо, которое уже ест ТЭЦ. Уведомления нет —
## предмет сам летит к герою. Чёрный ящик — отдельно, как в D2.
func _drop_loot() -> void:
	var id: int = IDs.I.NONE
	var n: int = 0
	if kind == "shade":
		id = IDs.I.COAL
		n = Balance.SHADE_DROP_COAL
	elif kind == "swarm":
		id = IDs.I.COPPER_ORE
		n = Balance.SWARM_DROP_COPPER
	elif kind == "burrower":
		id = IDs.I.IRON_ORE
		n = Balance.BURROWER_DROP_IRON
	if n <= 0 or id == IDs.I.NONE:
		return
	ItemEntity.drop(id, n, global_position)


## Шкатулка теней: шанс BLACK_BOX_CHANCE, у двойника — всегда. Стая роя делит
## шанс на всех, иначе рой оказался бы самым щедрым на записки.
func _drop_black_box() -> void:
	var chance: float = Balance.BLACK_BOX_CHANCE
	if kind == "doppel":
		chance = 1.0
	elif kind == "swarm":
		chance /= float(maxi(1, int(Balance.PHANTOMS["swarm"].get("pack", 1))))
	if randf() >= chance:
		return
	ItemEntity.drop(IDs.I.BLACK_BOX, 1, global_position)


# ------------------------------------------------------------------ СЕТЬ (ADR-002, MP-F #92)
# § 4.2.5. Хост с товарищами (Game.players > 1): цель — ближайший живой герой на связи
# (пересчёт раз в SEEK_INTERVAL), шум, обзор и свет — по нему; двойник
# замирает под взглядом любого героя, «окно открыто» — из пакета ввода (Player._ui_blocking).
# Клиент: марионетка (net_puppet) — ИИ нет, позицию и состояние ставит NetPhantoms.
# Без товарищей (одиночная, хост один) ни одна строка ниже не работает.

## Клиент: марионетка — ИИ, путь, урон не считаются; рисунок прежний.
var net_puppet: bool = false
## Номер в сети (NetPhantoms): у хоста — с объявления, у клиента — из SPAWN; 0 — нет.
var net_id: int = 0
var _net_seek_t: float = 0.0
## Свет героя-цели в сети: instance_id героя → [свет, мс, источников] (кэш общий).
static var _net_light: Dictionary = {}


## Цель — ближайший доступный герой (Player.net_targetable); доступных нет — ближайший
## живой (потерявшего связь фантом всё равно стережёт). Цель вышла из
## игры (узел освобождён) — выбор заново, и без товарищей.
func _net_pick_target(dt: float) -> void:
	if player != null and not is_instance_valid(player):
		player = null           # товарищ вышел из игры — цель заново
		_net_seek_t = 0.0
	_net_seek_t -= dt
	var cur: Player = player as Player if is_instance_valid(player) else null
	if _net_seek_t > 0.0 and cur != null and cur.net_targetable() and not cur.unseen():
		return
	_net_seek_t = SEEK_INTERVAL
	if kind == "doppel" and _net_doppel_pick():   # MP-J: жертва — самый отбившийся
		return
	var best: Player = null
	var best_d: float = INF
	var alive_best: Player = null
	var alive_d: float = INF
	for h in Game.players:
		if not is_instance_valid(h):
			continue
		var hero: Player = h as Player
		# «Сервер» выделенного сервера висит над миром: стеречь его незачем.
		if hero == null or hero.dead or hero.server_ghost:
			continue
		var d: float = global_position.distance_squared_to(hero.global_position)
		if d < alive_d:
			alive_d = d
			alive_best = hero
		# Мышку (ADR-029) тень не замечает: пока рядом есть котик, охотится на него.
		if d < best_d and hero.net_targetable() and not hero.unseen():
			best_d = d
			best = hero
	if best == null:
		best = alive_best
	if best != null and best != cur:
		player = best
		_los_ms = -1000000      # обзор — уже до нового героя
		repath = 0.0


## Смотрит ли на двойника хоть один герой (те же условия, что _gazed_at в одиночной).
func _net_gazed() -> bool:
	var my_cell: Vector2i = World.world_to_cell(global_position)
	for h in Game.players:
		if not is_instance_valid(h):
			continue
		var hero: Player = h as Player
		if hero == null or hero.dead:
			continue
		if global_position.distance_to(hero.global_position) >= Balance.DOPPEL_GAZE_PX:
			continue
		var dx: float = global_position.x - hero.global_position.x
		if absf(dx) > 4.0 and (1 if dx > 0.0 else -1) != hero.facing:
			continue
		if hero.mining_cell.x >= 0 or hero._ui_blocking():
			continue
		if hero == player:
			if _has_los():
				return true
		elif _compute_los(my_cell, World.world_to_cell(hero.global_position)):
			return true
	return false


func _net_player_light(ppos: Vector2) -> float:
	var key: int = player.get_instance_id() if player != null else 0
	var now: int = Time.get_ticks_msec()
	var sources: int = _light_source_count()
	var e: Array = _net_light.get(key, [])
	if e.is_empty() or int(e[2]) != sources or now - int(e[1]) >= int(PLAYER_LIGHT_INTERVAL * 1000.0):
		e = [World.light_at(World.world_to_cell(ppos)), now, sources]
		_net_light[key] = e
	return float(e[0])


## Гонится за героем и бьёт именно его: не постройку, не копилку и не «понарошку» (HUD._shadow_threat).
## У клиента цель тени — в net_other (флаг PHF_MACHINE).
func hunts_hero() -> bool:
	if not alive or state != St.CHASE or harmless:
		return false
	return not net_other if net_puppet else not _other_goal()


## Занята не героем: постройкой, налётом на базу или копилкой.
func _other_goal() -> bool:
	return target_machine != null or raid or spy > 0


## Хост: строка пакета состояния (NetCodec._put_phantom, 12 Б).
func net_row() -> Dictionary:
	var flags: int = 0
	if on_ground:
		flags |= NetCodec.PHF_ON_GROUND
	if _other_goal():
		flags |= NetCodec.PHF_MACHINE
	if loot_fish > 0:
		flags |= NetCodec.PHF_LOOT
	return {"id": net_id, "pos": global_position, "vel": vel,
			"kind": maxi(0, NetCodec.PHANTOM_KINDS.find(kind)), "state": state,
			"facing_left": facing < 0, "frozen": frozen, "stunned": stun > 0.0,
			"hp": hp / maxf(max_hp, 0.001), "stun": stun, "flags": flags}


## Клиент: состояние из строки (NetPhantoms._interp — уже на момент рисования).
func net_apply(pos: Vector2, v: Vector2, row: Dictionary) -> void:
	global_position = pos
	vel = v
	state = int(row["state"])
	facing = -1 if bool(row["facing_left"]) else 1
	var fz: bool = bool(row["frozen"])
	if kind == "doppel" and fz and not frozen:
		Sfx.play_at("doppel_whisper", global_position, -10.0)
	frozen = fz
	stun = float(row["stun"]) if bool(row["stunned"]) else 0.0
	hp = float(row["hp"]) * max_hp
	on_ground = (int(row["flags"]) & NetCodec.PHF_ON_GROUND) != 0
	net_other = (int(row["flags"]) & NetCodec.PHF_MACHINE) != 0
	var loot: int = 1 if (int(row["flags"]) & NetCodec.PHF_LOOT) != 0 else 0
	if loot != loot_fish:
		loot_fish = loot
		queue_redraw()


## Клиент: кадр марионетки — анимация и жужжание роя своими часами.
func _net_puppet_tick(dt: float) -> void:
	jitter += dt
	stun = maxf(0.0, stun - dt)
	net_reveal_t = maxf(0.0, net_reveal_t - dt)
	if not visible:
		return
	# Налёт: тень в клетке цели — постройка вздрагивает и хрустит и у друга, а не только у хоста.
	if Threat.raid_gnaw_told and Game.raid_phase == Threat.RAID_ON and stun <= 0.0 \
			and World.world_to_cell(global_position) == Game.raid_target:
		_gnaw_fx_t -= dt
		if _gnaw_fx_t <= 0.0:
			_gnaw_fx_t = GNAW_FX_STEP
			Threat.raid_gnaw_fx(Game.raid_target)
	if kind == "swarm" and state == St.CHASE:
		_buzz_t -= dt
		if _buzz_t <= 0.0:
			_buzz_t = randf_range(BUZZ_MIN, BUZZ_MAX)
			Sfx.play_at("swarm", global_position, -10.0, randf_range(0.92, 1.08))
	queue_redraw()


## Хост: копатель вырыл клетку — крошка и звук клиентам.
func _net_dig_fx(cell: Vector2i, t: int) -> void:
	NetPlayers.send_fx(NetCodec.Fx.CHIP_TILE, World.cell_to_world(cell), t)
	NetPlayers.send_sound(World.cell_to_world(cell), "mine", -12.0, 0.6)


## Хост: фантом рассеян — уведомление и звук всей команде (канал 0).
func _net_killed(said: String = DISPELLED) -> void:
	Net.send(NetCodec.Msg.EVENT, NetCodec.encode_notify(global_position, said, Color(0.5, 0.9, 1.0)))
	NetPlayers.send_sound(global_position, "craft", -6.0, 0.8)


# ------------------------------------------------------------------ СЕТЬ: ДВОЙНИК СРЕДИ СВОИХ (ADR-002 § 4.8, MP-J #95)
# Хост: жертва — самый отбившийся доступный герой (максимум дистанции до ближайшего
# живого товарища); маска — ник и Look живого товарища, который дальше всех от жертвы.
# Живых меньше двух — маски нет: цель, имя (Lore.impostor) и облик как в одиночной.
# Маску клиентам шлёт NetTeam (TEAM.MASK), удар — «глюк» на MP_DOPPEL_REVEAL (TEAM.REVEAL).
# Ник маски над головой рисует тот же узел, что у товарищей (NetPlayers.NickTag) —
# он читает поля nick и look, как у Player.

## Новая жертва или маска — только если отбилась заметно дальше прежней, px
## (иначе при равных дистанциях облик двойника дёргался бы каждые полсекунды).
const MASK_SWITCH_PX: float = 32.0

## Маска двойника: ник и вид товарища ("" — маски нет).
var nick: String = ""
var look: int = 0
## Хост: пир товарища-маски (0 — маски нет); его читает NetTeam.
var net_mask_peer: int = 0
## «Глюк» после удара: сколько ещё проступает настоящий облик, с.
var net_reveal_t: float = 0.0
var _net_mask: Player = null


## Хост: жертва и маска (раз в SEEK_INTERVAL из _net_pick_target). false — живых
## меньше двух или доступной жертвы нет: цель выбирается как у всех фантомов.
func _net_doppel_pick() -> bool:
	var alive: Array[Player] = []
	for h in Game.players:
		var hero: Player = h as Player if is_instance_valid(h) else null
		if hero != null and not hero.dead:
			alive.append(hero)
	if alive.size() < 2:
		_net_set_mask(null)
		return false
	var cur: Player = player as Player if is_instance_valid(player) else null
	var victim: Player = null
	var best: float = -1.0
	var cur_iso: float = -1.0
	for h in alive:
		if not h.net_targetable() or h.unseen():   # мышку (ADR-029) двойник не выбирает
			continue
		var iso: float = INF
		for o in alive:
			if o != h:
				iso = minf(iso, h.global_position.distance_to(o.global_position))
		if h == cur:
			cur_iso = iso
		if iso > best:
			best = iso
			victim = h
	if victim == null:
		_net_set_mask(null)
		return false
	if cur != null and cur_iso >= 0.0 and victim != cur and best - cur_iso < MASK_SWITCH_PX:
		victim = cur
	var mask: Player = null
	var far: float = -1.0
	var old: Player = _net_mask if is_instance_valid(_net_mask) else null
	var old_d: float = -1.0
	for o in alive:
		if o == victim:
			continue
		var d: float = o.global_position.distance_to(victim.global_position)
		if o == old:
			old_d = d
		if d > far:
			far = d
			mask = o
	if old != null and old_d >= 0.0 and mask != old and far - old_d < MASK_SWITCH_PX:
		mask = old
	if victim != cur:
		player = victim
		_los_ms = -1000000      # обзор — уже до новой жертвы
		repath = 0.0
	_net_set_mask(mask)
	return true


func _net_set_mask(m: Player) -> void:
	_net_mask = m
	if m == null:
		nick = ""
		look = 0
		net_mask_peer = 0
	else:
		nick = m.nick
		look = m.look
		net_mask_peer = m.peer_id


## Клиент: маска с хоста (NetTeam, TEAM.MASK): ник и вид товарища или "" — без маски.
## До первой маски марионетка двойника не рисуется: иначе на миг мелькнуло бы имя
## Lore.impostor и свой облик — подсказка, которой в сети нет.
func net_apply_mask(p_nick: String, p_look: int) -> void:
	nick = p_nick
	look = p_look & 0xFFFF
	_net_mask_known = true


var _net_mask_known: bool = false


## Хост: двойника ударили — «глюк» у всех (NetTeam шлёт TEAM.REVEAL и зовёт GlitchFx).
func _net_reveal() -> void:
	net_reveal_t = Balance.MP_DOPPEL_REVEAL
	NetTeam.doppel_revealed(self)


## Рисунок из ателье на маске — тот же, что у товарища, чей облик взят: иначе двойника
## выдавала бы пустая грудка. У хоста маска — сам герой; у клиента его ищут по нику (ники
## в игре разные). Что зритель видит на товарище, то и на двойнике: скрытый рисунок скрыт.
func _mask_stitch(key: String = "_chest_runs") -> Array:
	var who: Node = _net_mask if is_instance_valid(_net_mask) else null
	if who == null:
		for h in Game.players:
			if is_instance_valid(h) and String(h.get("nick")) == nick:
				who = h
				break
	var runs = who.get(key) if who != null else null
	return runs if runs is Array else []


## Раскладка маски: вид товарища, поза — по движению двойника (лицом по facing).
## Фаза шага — по координате, как Player.walk_anim (|vel.x|·dt·0.08 за кадр).
func _mask_layout() -> Dictionary:
	var air: bool = not on_ground and absf(vel.y) > 40.0
	return Avatar.layout(look, facing, global_position.x * 0.08, jitter, absf(vel.x) / Player.SPEED,
			air, false)


# ------------------------------------------------------------------ ОТРИСОВКА
# Облик — концепт A «Споровый луг» (ADR-003 § 4.1, § 7.3, V5). Всё из
# прямоугольников. Язык опасности общий: глаза/визор цвета DANGER светятся,
# вокруг силуэта — цветовое расслоение на 1 px (красная копия, циановая копия).
# Глитч в мире бывает только у фантомов: это и есть предупреждение.
# Части задаются «лицом вправо» и отражаются по facing одним преобразованием (_face).

const DANGER: Color = Color(0.94, 0.19, 0.42)		## #F0306A — опасность (ADR-003).
const BIO: Color = Color(0.50, 0.90, 0.82)			## #7FE6D2 — свечение спор и мицелия.
const PH_DARK: Color = Color(0.17, 0.13, 0.22)		## #2C2238 — ткань тени, ранец эха.
const MOTH_WING: Color = Color(0.86, 0.80, 0.92, 0.85)	## #DCCDEA — крылья споровых мотыльков.
const SPLIT_RED: Color = Color(1.0, 0.2, 0.35, 0.40)	## Красная копия силуэта.
const SPLIT_CYAN: Color = Color(0.2, 0.95, 1.0, 0.35)	## Циановая копия силуэта.
const STUN_TINT: Color = Color(0.6, 0.85, 1.0)		## Оглушённый фантом бледнеет.
const DANGER_HALO: Color = Color(0.94, 0.19, 0.42, 0.22)	## Ореол вокруг светящегося визора.
const DANGER_DIM: Color = Color(0.94, 0.19, 0.42, 0.6)	## Дальний глаз тени.
const BIO_TIP: Color = Color(0.50, 0.90, 0.82, 0.75)	## Светящиеся кончики гиф и бугорки спор.
const SHADE_RED: Color = Color(1.0, 0.2, 0.35, 0.22)	## Расслоение тени — слабее, чем у эха.
const SHADE_CYAN: Color = Color(0.2, 0.95, 1.0, 0.18)
const SHADE_FACE: Color = Color(0.05, 0.03, 0.07)	## Провал лица под капюшоном.
const GLINT: Color = Color(1.0, 0.85, 0.9, 0.75)		## Блик на визоре.
const GROUND_SHADOW: Color = Color(0, 0, 0, 0.3)
const DRILL: Color = Color(0.72, 0.75, 0.80)		## Сталь бура копателя и её грани.
const DRILL_DARK: Color = Color(0.50, 0.53, 0.56)
const DRILL_HI: Color = Color(0.78, 0.80, 0.84)
const ECHO_SPORE_X: Array[float] = [-4.0, -1.0, 2.0, 4.0]	## Где споры отрываются от шлема эха.
const BURROWER_SEG_H: Array[float] = [6.0, 9.0, 10.0, 8.0]	## Высоты сегментов копателя, хвост → голова.

var _spark_t: float = 0.0			## Когда копатель сыпал крошку в последний раз (по jitter).
var _name_w: float = 0.0			## Ширина имени двойника, px: меряется, когда имя сменилось.
var _name_w_of: String = ""			## Для какого имени измерена _name_w.


func _draw() -> void:
	match kind:
		"swarm":
			_draw_swarm()
		"shade":
			_draw_shade()
		"burrower":
			_draw_burrower()
		"doppel":
			_draw_doppel()
		_:
			_draw_echo()


## Отражение рисунка относительно вертикальной оси фантома (flip) или сброс.
## Один вызов на кадр дешевле, чем отражать каждый прямоугольник.
func _face(flip: bool) -> void:
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(-1.0 if flip else 1.0, 1.0))


## Сдвиг расслоения: ±1 px, знак мигает с частотой rate.
func _split_d(t: float, rate: float) -> float:
	return 1.0 if GlitchFx.calm or sin(t * rate) > 0.0 else -1.0   # «меньше мерцания» (V7): не мигает


## Эхо: тёмно-фиолетовая копия скафандра, верх распадается светящимися спорами,
## визор цвета опасности, расслоение каналов 1 px.
## Обводка отхода (#236): только безвредное эхо и только в FLEE. Цвет — луч,
## от которого оно бежит. Остальные состояния и бьющие главы не трогаем.
func _draw_echo() -> void:
	var t: float = jitter
	var base: Color = Color(0.29, 0.23, 0.36)
	if state == St.CHASE:
		base = Color(0.46, 0.20, 0.42)
	if stun > 0.0:
		base = base.lerp(STUN_TINT, 0.55)
	# Тень на земле — плоская полоса: в прыжке остаётся внизу, у края уступа обрезана.
	GroundShadow.draw(self, global_position + Vector2(0.0, SIZE.y * 0.5), on_ground, GroundShadow.WIDE, GROUND_SHADOW, false)
	_face(facing < 0)
	if stun > 0.0:
		_draw_frost()
	_sync_flee_outline()
	# Расслоение: красная копия шлема и корпуса влево, циановая вправо.
	var d: float = _split_d(t, 9.0)
	draw_rect(Rect2(-5.0 - d, -9.0, 10.0, 8.0), SPLIT_RED)
	draw_rect(Rect2(-6.0 - d, -1.0, 12.0, 12.0), SPLIT_RED)
	draw_rect(Rect2(-5.0 + d, -9.0, 10.0, 8.0), SPLIT_CYAN)
	draw_rect(Rect2(-6.0 + d, -1.0, 12.0, 12.0), SPLIT_CYAN)
	# Ранец, корпус, ноги (на ходу одна нога приподнята).
	draw_rect(Rect2(-9.0, -2.0, 3.0, 8.0), PH_DARK)
	draw_rect(Rect2(-6.0, -1.0, 12.0, 8.0), base)
	var walking: bool = absf(vel.x) > 10.0
	var step: bool = sin(t * 12.0) > 0.0
	draw_rect(Rect2(-5.0, 7.0, 4.0, 3.0 if walking and step else 4.0), base.darkened(0.3))
	draw_rect(Rect2(1.0, 7.0, 4.0, 3.0 if walking and not step else 4.0), base.darkened(0.3))
	# Квадратный шлем; верхняя кромка уже распалась — от неё остались обрывки.
	var helm: Color = base.lightened(0.12)
	draw_rect(Rect2(-5.0, -8.0, 10.0, 7.0), helm)
	draw_rect(Rect2(-5.0, -9.0, 2.0, 1.0), helm)
	draw_rect(Rect2(-1.0, -9.0, 3.0, 1.0), helm)
	draw_rect(Rect2(4.0, -9.0, 1.0, 1.0), helm)
	# Визор на передней половине шлема: светится цветом опасности и мерцает.
	var lit: bool = sin(t * 17.0) > -0.2
	if lit:
		draw_rect(Rect2(-1.0, -8.0, 7.0, 6.0), DANGER_HALO)
	draw_rect(Rect2(0.0, -7.0, 5.0, 4.0), DANGER if lit else DANGER.darkened(0.55))
	draw_rect(Rect2(1.0, -6.0, 1.0, 1.0), GLINT)
	# Споры отрываются от шлема и тают, поднимаясь.
	for i in ECHO_SPORE_X.size():
		var life: float = fmod(t * 0.9 + float(i) * 0.27, 1.0)
		var sx: float = ECHO_SPORE_X[i] + (1.0 if life > 0.5 and i % 2 == 0 else 0.0)
		var sz: float = 2.0 if i == 1 and life < 0.3 else 1.0
		draw_rect(Rect2(sx, -10.0 - floorf(life * 7.0), sz, sz), Color(_bio, 0.9 * (1.0 - life)))
	_draw_land_hat(0.0, -9.0)
	_face(false)
	_draw_status(t, -19.0)


## Обводка отхода на дочернем узле. CanvasModulate ночи гасит draw_rect самого
## фантома — обычный контур на кадре 16.9 не читается. Узел берёт материал
## эмиссии (как ореол луча): цвет луча выходит своим и в темноте.
func _sync_flee_outline() -> void:
	var on: bool = harmless and kind == "echo" and state == St.FLEE
	if _outline == null:
		if not on:
			return
		_outline = Node2D.new()
		_outline.z_as_relative = false
		_outline.z_index = 6
		add_child(_outline)
	if _outline.material == null:
		var em: Node = _emission_node()
		if em != null and em.get("glow_material") != null:
			_outline.material = em.glow_material
	_outline.visible = on
	if not on:
		return
	var col: Color = _flee_beam_color()
	if _outline_col == col and _outline_flip == (facing < 0):
		return
	_outline_col = col
	_outline_flip = facing < 0
	_outline.queue_redraw()
	if not _outline.draw.is_connected(_paint_flee_outline):
		_outline.draw.connect(_paint_flee_outline)


func _emission_node() -> Node:
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	return tree.get_first_node_in_group("emission")


func _paint_flee_outline() -> void:
	if _outline == null:
		return
	var col: Color = _outline_col
	var flip: float = -1.0 if _outline_flip else 1.0
	_outline.draw_set_transform(Vector2.ZERO, 0.0, Vector2(flip, 1.0))
	# Поле 2 px вокруг шлема, корпуса, ранца и ног. Силуэт рисуется поверх.
	_outline.draw_rect(Rect2(-8.0, -12.0, 16.0, 13.0), col)
	_outline.draw_rect(Rect2(-9.0, -4.0, 18.0, 14.0), col)
	_outline.draw_rect(Rect2(-12.0, -4.0, 6.0, 12.0), col)
	_outline.draw_rect(Rect2(-8.0, 5.0, 8.0, 8.0), col)
	_outline.draw_rect(Rect2(0.0, 5.0, 8.0, 8.0), col)
	_outline.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Цвет луча в клетке эха или у соседа. Нет луча — красный горелки (Beams.R):
## глава «Огонь» отступает именно от него. Смесь берём как есть.
func _flee_beam_color() -> Color:
	if World.beams != null:
		var here: Vector2i = World.world_to_cell(global_position)
		var mask: int = World.beams.color_at(here)
		if mask == 0:
			for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				mask = World.beams.color_at(here + d)
				if mask != 0:
					break
		if mask > 0 and mask < Beams.COLOR.size():
			return Beams.COLOR[mask]
	return Beams.COLOR[Beams.R]


## Корка синего маяка: три квадрата цвета луча по контуру. Побледнения мало —
## ребёнок должен видеть, что фантом замёрз, а не просто побледнел.
func _frost_color() -> Color:
	return Beams.COLOR[Beams.B]


func _draw_frost() -> void:
	var ice: Color = _frost_color()
	for r in _frost_rects():
		draw_rect(r, ice)


## Три квадрата корки. Тот же набор, что рисует _draw_frost.
func _frost_rects() -> Array:
	return [
		Rect2(-6.0, -10.0, 3.0, 2.0),
		Rect2(3.0, -4.0, 3.0, 2.0),
		Rect2(-4.0, 6.0, 3.0, 2.0),
	]


## Картинка кадра: корка (если эхо оглушено) и крошка копателя в погоне.
## anim_test читает её, а не исходник. Крошка идёт тем же путём, что _draw.
## Цвет корки — тот же _frost_color, которым красит _draw.
func picture() -> Dictionary:
	var ice: Color = _frost_color()
	var out: Dictionary = {"frost": [], "frost_color": ice}
	if kind == "echo" and stun > 0.0:
		out["frost"] = _frost_rects()
	if kind == "burrower" and state == St.CHASE and stun <= 0.0:
		_sparks_at_bit(SIZE.y * 0.5)
	return out


## Крошка породы у острия бура. Раз в 0.2 с, только в погоне: видно, что роет,
## даже пока клетка ещё цела. Цвет — камень, не спора.
func _sparks_at_bit(floor_y: float) -> void:
	if jitter - _spark_t < 0.2:
		return
	_spark_t = jitter
	var tip: Vector2 = global_position + Vector2(float(facing) * 12.0, floor_y - 4.0)
	var fx: Node = get_tree().current_scene.get("world_fx") if get_tree().current_scene != null else null
	if fx == null or not fx.has_method("spawn_chip"):
		return
	fx.spawn_chip(World.world_to_cell(tip), DB.pal("s_base"))


## Индикатор погони, полоса hp и искры оглушения — общие для всех типов.
func _draw_status(t: float, top: float) -> void:
	if state == St.CHASE:
		draw_rect(Rect2(-1.5, top - 1.5, 3.0, 3.0), Color(DANGER, 0.6 + 0.4 * sin(t * 12.0)))
	if hp < max_hp:
		var bw: float = 16.0
		draw_rect(Rect2(-bw * 0.5, top - 5.0, bw, 2.5), Color(0, 0, 0, 0.6))
		draw_rect(Rect2(-bw * 0.5, top - 5.0, bw * (hp / max_hp), 2.5), Color(0.85, 0.25, 0.35))
	if stun > 0.0:
		for i in 3:
			var a: float = t * 6.0 + i * TAU / 3.0
			draw_rect(Rect2(roundf(cos(a) * 11.0) - 1.0, roundf(top + 2.0 + sin(a) * 4.0) - 1.0, 2.0, 2.0),
					Color(STUN_TINT, 0.8))


## Рой: пара споровых мотыльков — тельце, крылья-пиксели, глаз цвета опасности.
func _draw_swarm() -> void:
	var t: float = jitter
	var col: Color = Color(0.62, 0.30, 0.56) if state == St.CHASE else Color(0.42, 0.32, 0.50)
	if stun > 0.0:
		col = col.lerp(STUN_TINT, 0.55)
	_face(facing < 0)
	var d: float = _split_d(t, 13.0)
	draw_rect(Rect2(-2.0 - d, -2.0, 4.0, 3.0), SPLIT_RED)
	draw_rect(Rect2(-2.0 + d, -2.0, 4.0, 3.0), SPLIT_CYAN)
	# Ведущий мотылёк: крылья взмахивают — то над тельцем, то вровень с ним.
	var up: bool = sin(t * 28.0) > 0.0
	var wy: float = -4.0 if up else -2.0
	draw_rect(Rect2(-5.0, wy, 3.0, 2.0), MOTH_WING)
	draw_rect(Rect2(2.0, wy, 3.0, 2.0), MOTH_WING)
	draw_rect(Rect2(-2.0, -2.0, 4.0, 3.0), col)
	draw_rect(Rect2(1.0, -2.0, 1.0, 1.0), DANGER)
	# Ведомый: мельче, кружит рядом, машет в противофазе.
	var ox: float = roundf(cos(t * 4.0 + 1.7) * 3.0) - 1.0
	var oy: float = roundf(sin(t * 4.0 + 1.7) * 2.0) - 6.0
	var wy2: float = oy if up else oy - 1.0
	draw_rect(Rect2(ox - 2.0, wy2, 2.0, 1.0), MOTH_WING)
	draw_rect(Rect2(ox + 2.0, wy2, 2.0, 1.0), MOTH_WING)
	draw_rect(Rect2(ox, oy, 2.0, 2.0), col)
	draw_rect(Rect2(ox + 1.0, oy, 1.0, 1.0), DANGER)
	_face(false)


## Тень: капюшон, из подола свисают гифы со светящимися кончиками, две щели глаз.
func _draw_shade() -> void:
	var t: float = jitter
	var col: Color = Color(PH_DARK, 0.94)
	var whose: int = _spy_of()
	var scarf: Color = SPY_SCARF[whose]
	if stun > 0.0:
		col = col.lerp(STUN_TINT, 0.45)
	_face(facing < 0)
	var d: float = _split_d(t, 5.0)
	draw_rect(Rect2(-6.0 - d, -4.0, 12.0, 10.0), SHADE_RED)
	draw_rect(Rect2(-4.0 - d, -10.0, 8.0, 6.0), SHADE_RED)
	draw_rect(Rect2(-6.0 + d, -4.0, 12.0, 10.0), SHADE_CYAN)
	draw_rect(Rect2(-4.0 + d, -10.0, 8.0, 6.0), SHADE_CYAN)
	# Капюшон (верхушка, голова), покатые плечи и балахон до подола.
	draw_rect(Rect2(-2.0, -11.0, 4.0, 1.0), col)
	draw_rect(Rect2(-4.0, -10.0, 8.0, 3.0), col)
	draw_rect(Rect2(-5.0, -7.0, 10.0, 3.0), col)
	draw_rect(Rect2(-6.0, -4.0, 12.0, 10.0), col)
	# Провал лица под капюшоном и две щели глаз (изредка моргают).
	draw_rect(Rect2(-2.0, -8.0, 6.0, 4.0), SHADE_FACE)
	if fmod(t, 3.1) < 2.98:
		draw_rect(Rect2(2.0, -7.0, 2.0, 1.0), scarf if whose > 0 else DANGER)
		draw_rect(Rect2(-1.0, -7.0, 2.0, 1.0), scarf.darkened(0.3) if whose > 0 else DANGER_DIM)
	if whose > 0:   # лазутчик соседа: ушки и шарф его цвета
		draw_rect(Rect2(-4.0, -12.0, 2.0, 2.0), col)
		draw_rect(Rect2(2.0, -12.0, 2.0, 2.0), col)
		draw_rect(Rect2(-5.0, -4.0, 10.0, 2.0), scarf)
		draw_rect(Rect2(-7.0 - roundf(sin(t * 5.0) * 0.5 + 0.5), -3.0, 3.0, 2.0), scarf.darkened(0.2))
	# Гифы из подола: длина 2..5 px, покачиваются, кончик светится спорой.
	for k in 6:
		var x: float = -6.0 + float(k) * 2.0
		var hl: float = 2.0 + float((k * 7 + 3) % 3) + (1.0 if sin(t * 3.0 + k * 1.3) > 0.3 else 0.0)
		draw_rect(Rect2(x, 6.0, 1.0, hl), col)
		draw_rect(Rect2(x, 6.0 + hl, 1.0, 1.0), _tip)
	_draw_land_hat(0.0, -11.0)
	_face(false)
	_sync_signs(whose)
	_draw_status(t, -25.0 if whose > 0 else -16.0)


## Чем тень отличается от прочих — рыбка в лапах, имя и шарф соседа — светится и ночью: эти
## знаки рисует дочерний узел с материалом эмиссии, как обводку отхода. Сама тень их гасила.
func _sync_signs(whose: int) -> void:
	var on: bool = whose > 0 or loot_fish > 0
	if _signs == null:
		if not on:
			return
		_signs = Node2D.new()
		_signs.z_as_relative = false
		_signs.z_index = 6
		_signs.draw.connect(_paint_signs)
		add_child(_signs)
	if _signs.material == null:
		var em: Node = _emission_node()
		if em != null and em.get("glow_material") != null:
			_signs.material = em.glow_material
	_signs.visible = on
	if on:
		_signs.queue_redraw()


func _paint_signs() -> void:
	var whose: int = _spy_of()
	var top: float = 0.0
	if whose > 0:
		var scarf: Color = SPY_SCARF[whose]
		var side: float = -1.0 if facing < 0 else 1.0
		_signs.draw_set_transform(Vector2.ZERO, 0.0, Vector2(side, 1.0))
		if fmod(jitter, 3.1) < 2.98:
			_signs.draw_rect(Rect2(2.0, -7.0, 2.0, 1.0), scarf)
			_signs.draw_rect(Rect2(-1.0, -7.0, 2.0, 1.0), scarf)
		_signs.draw_rect(Rect2(-5.0, -4.0, 10.0, 2.0), scarf)
		_signs.draw_rect(Rect2(-7.0 - roundf(sin(jitter * 5.0) * 0.5 + 0.5), -3.0, 3.0, 2.0), scarf.darkened(0.2))
		_signs.draw_set_transform(Vector2.ZERO)
		_paint_spy_name(whose)
		top = -9.0
	# Тень несёт рыбку из копилки: прогонишь — бросит.
	if loot_fish > 0:
		var fy: float = top - 19.0 + roundf(sin(jitter * 4.0))
		_signs.draw_rect(Rect2(-5.0, fy - 1.0, 9.0, 5.0), Color(0.13, 0.10, 0.13, 0.85))
		_signs.draw_rect(Rect2(-4.0, fy, 5.0, 3.0), Color("#6FB8E8"))
		_signs.draw_rect(Rect2(1.0, fy - 1.0, 2.0, 5.0), Color("#4E8FC0"))
		_signs.draw_rect(Rect2(-3.0, fy + 1.0, 1.0, 1.0), Color("#2A1E24"))


## Имя соседа над его лазутчиком: видно, с кем вражда.
func _paint_spy_name(whose: int) -> void:
	var said: String = Tr.s(SPY_NAMES[whose])
	var font: Font = ThemeDB.fallback_font
	if _name_w_of != said:
		_name_w_of = said
		_name_w = font.get_string_size(said, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
	_signs.draw_string(font, Vector2(-_name_w * 0.5, -14.0), said, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, SPY_SCARF[whose])


## Копатель: личинка из сегментов разной высоты со споровыми бугорками
## и ступенчатым буром спереди; бур «вращается» чередованием граней.
func _draw_burrower() -> void:
	var t: float = jitter
	var col: Color = Color(0.54, 0.50, 0.58)
	if state == St.CHASE:
		col = Color(0.66, 0.46, 0.60)
	if stun > 0.0:
		col = col.lerp(STUN_TINT, 0.55)
	var floor_y: float = SIZE.y * 0.5
	_face(facing < 0)
	var d: float = _split_d(t, 9.0)
	draw_rect(Rect2(-9.0 - d, floor_y - 6.0, 16.0, 6.0), SPLIT_RED)
	draw_rect(Rect2(-9.0 + d, floor_y - 6.0, 16.0, 6.0), SPLIT_CYAN)
	# Сегменты от хвоста к голове; в погоне по телу бежит волна.
	var wave: int = int(t * 6.0) if state == St.CHASE else 0
	var col_dark: Color = col.darkened(0.18)
	var col_hi: Color = col.lightened(0.2)
	for k in BURROWER_SEG_H.size():
		var h: float = BURROWER_SEG_H[k] + (1.0 if (k + wave) % 2 == 0 and wave != 0 else 0.0)
		var x: float = -9.0 + float(k) * 4.0
		draw_rect(Rect2(x, floor_y - h, 4.0, h), col if k % 2 == 0 else col_dark)
		draw_rect(Rect2(x, floor_y - h, 4.0, 1.0), col_hi)
		draw_rect(Rect2(x + 1.0, floor_y - h - 1.0, 2.0, 1.0), _tip)
	draw_rect(Rect2(-9.0, floor_y - 1.0, 16.0, 1.0), col.darkened(0.4))
	# Глаз на головном сегменте.
	draw_rect(Rect2(4.0, floor_y - 6.0, 2.0, 1.0), DANGER)
	# Бур: ступени сужаются к острию, грани меняют цвет — вращение.
	var spin: int = int(t * 14.0) % 2
	for k in 4:
		draw_rect(Rect2(7.0 + k, floor_y - 8.0 + k, 1.0, 8.0 - 2.0 * k), DRILL if (k + spin) % 2 == 0 else DRILL_DARK)
	draw_rect(Rect2(11.0, floor_y - 5.0, 1.0, 2.0), DRILL_HI)
	if state == St.CHASE and stun <= 0.0:
		_sparks_at_bit(floor_y)
	_draw_land_hat(5.0, floor_y - BURROWER_SEG_H[BURROWER_SEG_H.size() - 1] - 1.0)
	_face(false)
	_draw_status(t, floor_y - 14.0)


## Двойник: облик героя — тем же Avatar, с видом (look) и раскладкой самого героя
## (Player.body_layout, шов #58): сменит герой скафандр — двойник сменит его вместе
## с ним. Выдаёт подделку визор цвета опасности и погашенный фонарь
## (state.impostor). Под взглядом визор мерцает чаще и проступает расслоение.
func _draw_doppel() -> void:
	var t: float = jitter
	if net_puppet and not _net_mask_known:   # СЕТЬ (MP-J): маска с хоста ещё не пришла
		return
	# СЕТЬ (MP-J): после удара «глючит» — сквозь маску проступает настоящий облик
	# (эхо); при «меньше мерцания» (GlitchFx.calm) — ровно, без мелькания.
	if net_reveal_t > 0.0 and (GlitchFx.calm or fmod(t, 0.14) < 0.09):
		_draw_echo()
		return
	var masked: bool = nick != ""   # СЕТЬ (MP-J): облик товарища, ник — у NickTag
	var lay: Dictionary = _mask_layout() if masked else _hero_layout()
	var lk: int = look if masked else int(lay["look"])
	var r: Rect2 = lay["body"]
	# Тень двойника — как у героя: на земле под ним (GroundShadow), не у ступней в воздухе.
	GroundShadow.draw(self, global_position + Vector2(0.0, SIZE.y * 0.5), on_ground)
	# Раскладка уже повёрнута по facing героя; смотрит двойник в другую сторону — отражаем.
	_face((int(lay["facing"]) < 0) != (facing < 0))
	var rate: float = 31.0 if frozen else 11.0
	if frozen and sin(t * 7.0) > 0.3:
		draw_rect(Rect2(r.position - Vector2(1.0, 0.0), r.size), SPLIT_RED)
		draw_rect(Rect2(r.position + Vector2(1.0, 0.0), r.size), SPLIT_CYAN)
	# Нитки света на рисунке двойник копирует вместе с рисунком (полоски несут свечение) — и
	# ночью они у него тоже не темнеют: иначе двойника выдавала бы тёмная грудка.
	Avatar.draw(self, lay, lk, {"breath": t, "impostor": true, "outfit": BiomeStyle.outfit(World.biome),
			"lit": sin(t * rate) > 0.1, "tint": STUN_TINT, "tint_k": 0.55 if stun > 0.0 else 0.0, "shadow": false,
			"stitch": _mask_stitch() if masked else lay.get("stitch", []),
			"hat_stitch": _mask_stitch("_hat_runs") if masked else lay.get("hat_stitch", []),   # шапка (ADR-010, А4)
			"amb": SkyBackdrop.ambient(Game.daylight())})
	if NetTeam.lamp_state(self) == NetTeam.Lamp.RED:   # СЕТЬ (MP-J): на перекличке — красный
		Avatar.draw_rollcall(self, lay, false)
	_face(false)
	if display_name != "" and not masked:
		var font: Font = ThemeDB.fallback_font
		var fs: int = 8
		# Меряем строку только при смене имени, а не каждый кадр.
		if _name_w_of != display_name:
			_name_w_of = display_name
			_name_w = font.get_string_size(display_name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(font, Vector2(-_name_w * 0.5, -SIZE.y * 0.5 - 6.0), display_name,
				HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.85, 0.92, 1.0, 0.85))
	_draw_status(t, -SIZE.y * 0.5 - 16.0)


## Раскладка фигуры героя для двойника (Player.body_layout), ключ "facing" —
## куда смотрит герой, под которого она повёрнута, и "look" — вид героя. Героя нет
## (пустая сцена) — скафандр по умолчанию в покое «лицом вправо».
func _hero_layout() -> Dictionary:
	var hero: Node = player
	if (hero == null or not is_instance_valid(hero)) and is_inside_tree():
		hero = get_tree().get_first_node_in_group("player")
	var lay: Dictionary = {}
	var look: int = 0
	if hero != null and is_instance_valid(hero) and hero.has_method("body_layout"):
		lay = hero.body_layout().duplicate()
		var hf = hero.get("facing")
		lay["facing"] = -1 if hf is int and int(hf) < 0 else 1
		var hl = hero.get("look")
		look = int(hl) if hl is int else 0
	if not (lay.has("helmet") and lay.has("arm") and lay.has("tank")):
		lay = Avatar.layout(look, 1, 0.0, jitter, 0.0, false, false).duplicate()
	lay["look"] = look
	# Двойник копирует облик целиком — и рисунок из ателье тоже: иначе героя с вышивкой от
	# двойника отличал бы один взгляд на грудку.
	var runs = hero.get("_chest_runs") if hero != null and is_instance_valid(hero) else null
	# Ключ свой, "stitch": "chest" в раскладке уже занят прямоугольником грудки.
	lay["stitch"] = runs if runs is Array else []
	# И шапку из ателье (ADR-010, А4): котик в шапке и двойник без неё — тоже подсказка.
	var hat_runs = hero.get("_hat_runs") if hero != null and is_instance_valid(hero) else null
	lay["hat_stitch"] = hat_runs if hat_runs is Array else []
	return lay
