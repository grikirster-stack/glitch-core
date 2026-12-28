class_name Player
extends Node2D
## Капсула-член экипажа: копает, строит, чинит.

signal died

const CatReactions = preload("res://scripts/core/cat_reactions.gd")
var reactions := CatReactions.new()

const SIZE: Vector2 = Vector2(12.0, 22.0)
## Коробка тела героя сейчас: у котика — SIZE, у мышки (мышиное зелье, ADR-029, этап К2) —
## MOUSE_SIZE: в щель в одну клетку мышка проходит, котик — нет. Середина коробки —
## global_position; когда коробка меняется, ступни остаются на месте (_shape).
var body: Vector2 = SIZE
const MOUSE_SIZE: Vector2 = Vector2(12.0, 10.0)
const SPEED: float = 168.0
const SPRINT_SPEED: float = 248.0
const ACCEL: float = 1500.0
const FRICTION: float = 1900.0
const JUMP_VELOCITY: float = -305.0
## Присоски скафандра (плейтест ботом, ноябрь 2026): в воздухе, прижат к стене и держит
## прыжок — герой лезет вверх с этой скоростью, px/с. Закопался глубже прыжка (≈ 3 клетки) —
## вылезешь сам. Лестницу к небесному тайнику это не отменяет: там стены нет.
const CLIMB_SPEED: float = 84.0
const GRAVITY: float = 900.0
const MAX_FALL: float = 520.0
const REACH: float = 5.6 * 16.0
const CHOP_REACH: float = REACH + 8.0
## Сколько секунд горит красный крест на клетке, которую копать нельзя.
const DIG_DENIED_TIME: float = 0.3
const MAX_HP: float = 100.0

# ------------------------------------------------ ОЩУЩЕНИЕ УПРАВЛЕНИЯ
## Койот-тайм: сколько после схода с края ещё можно нажать прыжок, с.
const COYOTE_TIME: float = 0.10
## Буфер прыжка: сколько нажатие живёт в ожидании приземления, с.
const JUMP_BUFFER: float = 0.12
## Заморозка ввода после урона, с. Короткая — игра остаётся управляемой.
const HIT_STUN: float = 0.12
## Длительность красной вспышки корпуса после урона, с.
const HIT_FLASH: float = 0.30
## Длительность трясучки камеры после урона, с.
const HIT_SHAKE: float = 0.22
## Вес удара (аудит 2026-12, § 4): попал взмахом — игра на столько секунд замирает (Game.hit_stop).
const HITSTOP_SEC: float = 0.035
## Размах трясучки в первый миг, пикселей мира; дальше гаснет по квадрату.
const SHAKE_PX: float = 4.0
## Минимальный интервал между шагами, с. Отсекает «пулемёт» на бегу.
const STEP_MIN_GAP: float = 0.26
## Порог скорости, ниже которого игрок считается стоящим: шаги и шум молчат.
const MOVE_EPS: float = 12.0

# ----------------------------------------------------------- ШУМ
## Шум ходьбы: ниже порога фантома (28) — шаги сами по себе не выдают.
const NOISE_WALK: float = 14.0
## Шум бега: сравнимо с копкой (46), но тише — бег выдаёт, а не «кричит».
const NOISE_RUN: float = 40.0
## Скорость набора/спада собственного шума, единиц в секунду.
const NOISE_RAMP: float = 70.0

var hp: float = MAX_HP
var inv: Inventory
var vel: Vector2 = Vector2.ZERO
var on_ground: bool = false
var facing: int = 1
var mining_progress: float = 0.0
var mining_cell: Vector2i = Vector2i(-1, -1)
var building_cell: Vector2i = Vector2i(-1, -1)
## Клетка, которую копнёт ЛКМ сейчас (первая твёрдая по лучу от героя к курсору), или (-1, -1).
var dig_cell: Vector2i = Vector2i(-1, -1)
## Твёрдая клетка под курсором, которую копать нельзя (за стеной или за радиусом): HUD рисует
## на ней красный крест DIG_DENIED_TIME секунд.
var dig_denied_cell: Vector2i = Vector2i(-1, -1)
var dig_denied_t: float = 0.0
## ЛКМ по своей машине её не снимает (это удар и копка), а ребёнок жмёт именно её:
## «поставили два смесителя, а убрать не получается» (плейтест, ноябрь 2026).
## Тогда герой говорит, чем забирать, — не чаще раза в PICKUP_TIP_GAP с.
const PICKUP_TIP_GAP: float = 4.0
var _pickup_tip_t: float = 0.0
## Клетка прошлой подсказки: про другую постройку герой говорит сразу, не выжидая.
var _pickup_tip_cell: Vector2i = Vector2i(-1, -1)
## Насколько курсор героя клиента отстаёт от звёздочки хоста, с: взмах по звёздочке
## сверяется с её следом за это время (пинг, такт ввода и сглаживание марионетки).
const STAR_LAG: float = 0.3
var _lmb_was: bool = false   ## ЛКМ была нажата в прошлом кадре
var _x_prev: bool = false    ## X была нажата в прошлом кадре (забор — по фронту)
## Призрак схемы ведёт руку (_ghost_step): ПКМ этого нажатия проглочена — чужой блок в
## клетку призрака не встаёт, настроенный по схеме блок не крутится.
var _ghost_mute: bool = false
var _ghost_rmb_prev: bool = false
var _ghost_frame: int = -10
var _ghost_cell: Vector2i = Vector2i(-1, -1)
var task_progress: float = 0.0
var noise: float = 0.0
var invuln: float = 0.0
var slash_cd: float = 0.0
var emp_cd: float = 0.0
var emp_max: float = 8.0
var _bird_splash_cd: float = 0.0
var _bird_splash_tuck: float = 0.0
var _bird_splash_q_was: bool = false
## Перезарядка импульса без навыка, с.
const EMP_BASE: float = 8.0
var walk_anim: float = 0.0
## Присед перед прыжком, с: торс сжат на 1 px, пока таймер не истёк (только рисунок).
var crouch: float = 0.0
const CROUCH_TIME: float = 0.08
var camera: Camera2D
## Зум камеры (колесо, +/−, щипок на телефоне); есть только у своего героя, как и камера.
var view_zoom: ViewZoom = null
var dead: bool = false
## Лезет по стене на присосках (кадр назад). Читают HUD и вид героя.
var climbing: bool = false
# --- Элитры (как в Minecraft) ---
## Крылья раскрыты — герой планирует. Свой герой считает сам (_glide); прокси хоста
## берёт флаг из пакета ввода, марионетка — из строки STATE.
var gliding: bool = false
## Тангаж полёта, рад: плюс — нос вниз. Физика планирования и рисунок крыльев.
var glide_pitch: float = 0.0
## Элитры в рюкзаке у марионетки (её рюкзака клиент не видит — бит строки STATE).
var net_elytra: bool = false
var _glide_speed: float = 0.0
## Рывок на фейерверке, с (Balance.FIREWORK_*): тяга вдоль носа. Считает тот, кто
## двигает героя (свой, владелец у клиента); прокси хоста ставит его для следа и STATE.
var boost_t: float = 0.0
## Марионетка летит на фейерверке (бит PF2_BOOST строки STATE).
var net_boost: bool = false
var _fw_prev: bool = false
var _fw_cd: float = 0.0
var _fw_trail_acc: float = 0.0
# --- Усталость и сон (Balance.FATIGUE_*, хотелка детей) ---
## Усталость 0..FATIGUE_MAX. Копит тот, кто считает здоровье (свой герой, прокси хоста);
## владельцу клиента — байт отдыха OWN, марионетке — только биты «спит» и «устал».
var fatigue: float = 0.0
## Спит. На лежанке (sleep_bed) — быстро и лечит, проснуться — прыжок; свалился с ног —
## медленно и встаёт сам, не выспавшись.
var sleeping: bool = false
var sleep_bed: bool = false
## Рисунок: 0 — стоит, 1 — лежит на боку (котик валится с ног за SLEEP_TIP_TIME).
var sleep_anim: float = 0.0
## Марионетка: «устал» (бит PF2_TIRED) — глазки слипаются.
var net_tired: bool = false
## Марионетка: ступень кирки-когтя из строки STATE (PF2_PICK), 0 — кирки нет.
var net_pick: int = 0
var _fatigue_said: int = 0
var _wake_prev: bool = true
var _sleep_note_cd: float = 0.0
## Владелец клиента лёг на лежанку в домике сам: пока хост не подтвердил сон (OWN),
## старый флаг «не спит» героя не поднимает.
var _sleep_hold_t: float = 0.0
var _hp_said: int = -1
## Навыки котика (Skills): {id: уровень}. Свой герой — из профиля; прокси хоста — из
## рукопожатия клиента и команды InvOp.SKILLS; марионетке не нужны.
var skills: Dictionary = {}
## Сваливание: скорость упала ниже GLIDE_STALL — нос вниз, пока не разгонимся.
var _stalled: bool = false
var _space_prev: bool = false
## Стоит в яме глубже прыжка: стены с обеих сторон выше 2 клеток (подсказка HUD).
var in_hole: bool = false
var _regen: float = 0.0
var _breath: float = 0.0
var _place_cd: float = 0.0

# Тестовый ввод: сценарии подменяют отдельные вводы.
# Пустой словарь = обычная игра, всё читается из Input.
var test_input: Dictionary = {}
#   "keys"          -> Dictionary[int -> bool]   состояние клавиш
#   "mouse"         -> Vector2                    мировая позиция "курсора"
#   "mouse_buttons" -> Dictionary[int -> bool]   состояние кнопок мыши

# Сенсорный ввод (#81): TouchControls пишет сюда в том же формате, что test_input.
# Клавиши складываются с клавиатурой (ИЛИ). "mouse_buttons" и "mouse" есть, только
# пока палец на экране, и тогда заменяют мышь целиком: эмулированный из касания
# «клик» под джойстиком не должен копать мир. test_input сценария главнее.
var touch_input: Dictionary = {}

var _coyote: float = 0.0
var _jump_buffer: float = 0.0
var _jump_prev: bool = false
## Телефон: котик сам запрыгивает на ступеньку, в которую упёрся, — как в Minecraft на
## телефоне (docs/kids-controls.md). Ступенька — не выше клетки, над ней и над головой
## свободно; прыжок низкий, в самый раз на клетку (AUTO_STEP_RISE, px). Выключается на
## странице «Управление» (Profile.read_auto_step); на компьютере его нет — там пробел.
## По сети прыгает сам владелец: позицию своего героя ведёт он, хосту знать не нужно.
const AUTO_STEP_RISE: float = 23.0
## Сколько клеток от героя проверяем на лаву и обрыв (_step_safe): ступенька и две за ней —
## дальше прыжок не уносит.
const AUTO_STEP_LAND: int = 3
var auto_step: bool = true
## Сколько раз котик запрыгнул на ступеньку сам (сценарии).
var auto_steps: int = 0
var _stun: float = 0.0
var _hit_flash: float = 0.0
var _shake: float = 0.0
## Сколько секунд пасть ещё открыта: рычит (TrexRoar, ADR-029 § 26).
var roar_t: float = 0.0
var _noise_level: float = 0.0
var _step_gap: float = 0.0
## Клавиша прошлого кадра: E срабатывает по фронту нажатия.
var _e_prev: bool = false
## Пауза между единицами хлама при ремонте с зажатой E, с.
var _repair_cd: float = 0.0
## Ремонт: одна единица хлама раз в REPAIR_GAP, пока E зажата.
const REPAIR_GAP: float = 0.3
## Это нажатие E уже отработало (терминал, ремонт): до отпускания E оно не
## открывает сундук рядом и не дёргает рубильник.
var _e_used: bool = false
## Разбор постройки: сколько E держат (с) и в какой клетке.
var _dismantle_t: float = 0.0
var _dismantle_cell: Vector2i = Vector2i(-1, -1)


func _ready() -> void:
	inv = Inventory.new(BAG_ALL, hotbar_from_profile())
	inv.set_open(bag_open)
	inv.item_first_seen.connect(_on_item_first_seen)
	if not _net_view():   # СЕТЬ (ADR-002): камера только у своего героя
		z_index = 5
		return
	camera = Camera2D.new()
	camera.zoom = Vector2(ViewZoom.DEFAULT, ViewZoom.DEFAULT)
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 9.0
	camera.limit_left = 0
	camera.limit_top = 0
	camera.limit_right = World.W * World.TILE
	camera.limit_bottom = World.H * World.TILE
	camera.limit_smoothed = true
	view_zoom = ViewZoom.new()
	view_zoom.camera = camera
	view_zoom.add_child(camera)
	add_child(view_zoom)   # зум из профиля — в своём _ready
	camera.make_current()
	z_index = 5
	auto_step = Profile.read_auto_step()


# Доля за общее дело требует своего действия за последний игровой день.
# Одно действие участвует только в одной выплате. В сохранение не переносим.
var _team_at: float = -INF
var _team_dir: float = 0.0


func note_team_play() -> void:
	_team_at = Game.game_time


func take_team_share() -> bool:
	var age: float = Game.game_time - _team_at
	if dead or server_ghost or age < 0.0 or age > Game.cycle_seconds():
		return false
	_team_at = -INF
	return true


## Лапка тянется к вещи в этой клетке.
func _reach_for(cell: Vector2i) -> void:
	reactions.reach(World.cell_to_world(cell) - global_position)


## Эффекты над настоящим героем и его сетевым изображением используют
## уже известные состояния. В домике под декорациями тоже может быть пруд.
func _react(delta: float) -> void:
	if sleeping or transformed() or not Avatar.is_cat(look):
		reactions.reset()
	else:
		reactions.tick(delta, not indoors() and in_water())


func _physics_process(delta: float) -> void:
	if server_ghost:
		_ghost_tick()
		return
	if dead:
		return
	if net_role == NetRole.PUPPET:   # СЕТЬ (ADR-002): марионетку двигает NetPlayers
		_net_indoor_view()
		_bird_tick(delta)
		_mouse_tick(delta)
		_salamander_tick(delta)
		_penguin_tick(delta)
		_mole_tick(delta)
		_snail_tick(delta)
		_ball_tick(delta)
		_squirrel_tick(delta)
		_lizard_tick(delta)
		_mix_tick(delta)
		_prank_tick(delta)
		_net_puppet_tick(delta)
		_react(delta)
		_tick_firework_trail(delta)
		_tick_sleep_anim(delta)
		return
	if editing:   # редактор карты: котика на карте нет (ADR-011, этап М5)
		_edit_tick()
		return
	if net_role == NetRole.OWNER and Game.net_world != null and Game.net_world.entering():
		vel = Vector2.ZERO   # вокруг ещё мир-заготовка: герой ждёт настоящий (#1516)
		return
	var dt: float = delta
	if net_role == NetRole.PROXY:
		_net_indoor_view()
	_gift_tick(dt)   # подарок рассвета: часы игры героя — пауза между подарками (ADR-021, § 8)
	_bird_tick(dt)   # перо ночной птицы: сколько герой ещё птичка (ADR-025)
	_mix_hold()   # голова саламандры (§ 24): посреди лавы зелье не кончается
	_mouse_tick(dt)   # мышиное зелье: сколько герой ещё мышка (ADR-029)
	_salamander_tick(dt)   # огненное зелье: сколько герой ещё саламандра (ADR-029 § 14)
	_penguin_tick(dt)   # ледяное зелье: сколько герой ещё пингвин (ADR-029 § 15)
	_mole_tick(dt)   # горное зелье: сколько герой ещё крот и какую руду он чует (§ 16)
	_snail_tick(dt)   # грибное зелье: сколько герой ещё улитка (§ 17)
	_ball_tick(dt)   # городское зелье: сколько герой ещё мячик (§ 18)
	_squirrel_tick(dt)   # лесное зелье: сколько герой ещё белка и что она замечает (§ 21)
	_lizard_tick(dt)   # песчаное зелье: сколько герой ещё ящерица и какие кости она чует (§ 22)
	_mix_tick(dt)   # смесь зелий (§ 24): что чует голова
	_prank_tick(dt)   # чары склянки (§ 19) и смесь: кончилось превращение — кончились и они
	invuln = maxf(0.0, invuln - dt)
	blast_soft = maxf(0.0, blast_soft - dt)
	slash_cd = maxf(0.0, slash_cd - dt)
	emp_cd = maxf(0.0, emp_cd - dt)
	if _bird_splash_cd > 0.0:
		_bird_splash_cd = maxf(0.0, _bird_splash_cd - dt)
	if _bird_splash_tuck > 0.0:
		_bird_splash_tuck = maxf(0.0, _bird_splash_tuck - dt)
	_stun = maxf(0.0, _stun - dt)
	roar_t = maxf(0.0, roar_t - dt)
	_hit_flash = maxf(0.0, _hit_flash - dt)
	_step_gap = maxf(0.0, _step_gap - dt)
	crouch = maxf(0.0, crouch - dt)
	noise = maxf(0.0, noise - dt * 40.0)
	_repair_cd = maxf(0.0, _repair_cd - dt)
	if net_role != NetRole.OWNER:   # СЕТЬ (ADR-002): HP героя клиента считает хост
		_regen += dt
		if _regen > 6.0 and hp < max_hp():
			_regen = 0.0
			hp = minf(max_hp(), hp + 6.0)
	if _net_takes_damage():
		_tick_fatigue(dt)
		_tick_rent(dt)
	elif net_role == NetRole.OWNER:
		_tick_rent_view(dt)
	_tick_sleep_anim(dt)

	# Очень устал — бега нет (Balance.FATIGUE_EXHAUSTED).
	var sprint: bool = _key(KEY_SHIFT) and fatigue < Balance.FATIGUE_EXHAUSTED
	if net_role != NetRole.PROXY:   # СЕТЬ (ADR-002): прокси не интегрирует — позиция из сети
		_clamp_in_house()
		if flying and not is_bird() and (sleeping or house != null or riding >= 0 or not Game.creative):
			set_flying(false)   # лёг спать, вошёл в домик, сел в гондолу — полёт кончился
		if sleeping:
			_integrate_sleep(dt)
		elif house != null:
			_integrate_house(dt, sprint)
		elif riding >= 0:
			_integrate_ride(dt)
		else:
			_integrate(dt, sprint)
			_ride_catch()

	_tick_buried(dt)
	_tick_air(dt)
	_tick_fall()
	if _net_takes_damage():
		_tick_ski_records(dt)
	if net_role == NetRole.PROXY:
		boost_t = maxf(0.0, boost_t - dt)   # свой и владелец гасят рывок в _glide
		_tick_rubber_echo(dt)
	_tick_firework_trail(dt)

	_tick_lava(dt)

	var prev_phase: float = walk_anim
	# На санках и лыжах ноги не шагают — едем (docs/ski.md), под ними шуршит снег.
	var ride_pose: bool = ski_pose()
	if net_role == NetRole.PROXY:
		_tick_trick_view(dt, ride_pose)
	if not ride_pose:
		walk_anim += absf(vel.x) * dt * 0.08
	_breath += dt * (2.0 if absf(vel.x) > 10.0 else 1.0)
	_tick_swish(dt, ride_pose)

	# Шаги: звук по фазе шага, громче и выше на бегу. Стоящий игрок молчит.
	# В полёте — на элитрах и в мастерской — ногами не шагают.
	if not gliding and not flying and not ride_pose:
		_update_step(prev_phase, walk_anim, sprint)

	# Шум: покой — тишина, ходьба — тихо, бег — громко (сравнимо с копкой).
	var noise_target: float = 0.0
	if absf(vel.x) > MOVE_EPS:
		noise_target = NOISE_RUN if sprint else NOISE_WALK
	_noise_level = move_toward(_noise_level, noise_target, NOISE_RAMP * dt)
	if noise_target > 0.0:
		# Идём или бежим: держим шум на своём уровне.
		noise = maxf(noise, _noise_level)
	else:
		# Стоим: шум гаснет быстрее обычного затухания.
		noise = maxf(0.0, noise - dt * NOISE_RAMP)

	_update_shake(dt)

	_handle_input(dt)
	_react(dt)
	OnScreen.redraw_once(self)


## Ввод движения → скорость → World.move_body (свой герой; прокси хоста не интегрирует).
func _integrate(dt: float, sprint: bool) -> void:
	# Прыжок ловим по фронту нажатия: кладём нажатие в буфер и ждём
	# либо приземления, либо конца койот-тайма.
	var jump_held: bool = _key(KEY_SPACE) or _key(KEY_W) or _key(KEY_UP)
	var jump_fresh: bool = jump_held and not _jump_prev
	if jump_fresh:
		_jump_buffer = JUMP_BUFFER
	_jump_prev = jump_held
	_jump_buffer = maxf(0.0, _jump_buffer - dt)
	# Пробел отдельно от W/↑: в полёте W — нос вверх, а пробел складывает крылья.
	var space_down: bool = _key(KEY_SPACE)
	var space_fresh: bool = space_down and not _space_prev
	_space_prev = space_down

	var move_dir: float = 0.0
	if _stun <= 0.0:
		if _key(KEY_A) or _key(KEY_LEFT):
			move_dir -= 1.0
		if _key(KEY_D) or _key(KEY_RIGHT):
			move_dir += 1.0
	if Net.is_host() and move_dir != _team_dir:
		_team_dir = move_dir
		if move_dir != 0.0:
			note_team_play()
	_wall_fly = maxf(0.0, _wall_fly - dt)
	_wall_cd = maxf(0.0, _wall_cd - dt)

	# Мастерская (ADR-011, этап М2): прыжок дважды подряд — полёт, ещё дважды — упасть.
	if _fly_input(dt, space_fresh):
		_off_ledge()
		_fly(dt, move_dir, sprint)
		return

	var folded: bool = false
	if gliding:
		if space_fresh or not _can_glide():
			_close_wings()
			folded = true
		else:
			_off_ledge()
			_glide(dt, move_dir)
			return

	# Ящерица-песчанка (песчаное зелье, ADR-029 § 22): в песке и песчанике — своё движение.
	if is_lizard() and _lizard_burrow(move_dir):
		_off_ledge()
		_sand_swim(dt, move_dir, jump_held, jump_fresh)
		return
	_lz_in = false

	var target_speed: float = (SPRINT_SPEED if sprint else SPEED) * fatigue_work_k() * Skills.run_k(skills)
	# На скате крыши скорость — вдоль ската: на крутой крыше котик идёт медленнее (ADR-026).
	if on_slope and on_ground:
		target_speed /= sqrt(1.0 + _slope_k * _slope_k)
	if mouse_t > 0.0:   # мышиное зелье (ADR-029): пока оно действует, мышка бежит быстрее котика
		target_speed *= Balance.POTION_SPEED_K
	var swimming: bool = in_water()
	if swimming:
		# Пингвин (ADR-029 § 15) в воде плывёт со скоростью шага по земле.
		target_speed *= Balance.PENGUIN_SWIM_K if dives_free() else minf(1.0, SWIM_SPEED_K * Perks.swim_k(perks))
	# Лава вязкая: в ней еле идёшь и медленно тонешь (и она жжётся — выбирайся прыжком).
	# Саламандра (ADR-029 § 14) в лаве плывёт, как котик в воде, и почти не теряет шага.
	var lava_here: bool = in_lava()
	var lava_swim: bool = lava_here and lavaproof()
	if lava_here:
		target_speed *= Balance.SALAMANDER_LAVA_K if lava_swim else 0.35
	# Пингвин по земле ковыляет; по снегу он едет на пузе (ski_gear — санки), в воде плывёт.
	if is_penguin() and not swimming and not lava_here:
		target_speed *= Balance.PENGUIN_WALK_K
	# Мячик (городское зелье, ADR-029 § 18) катится и скачет быстрее шага котика.
	if is_ball():
		target_speed *= Balance.BALL_CAT_SPEED_K

	# Санки, лыжи, сноуборд в руке (docs/ski.md): по снегу едем — свой разгон и трение;
	# в полёте с трамплина разгон сохраняется.
	var gear: int = ski_gear()
	var was_ground: bool = on_ground
	var uphill: float = 0.0
	_ski_up_t = maxf(0.0, _ski_up_t - dt)
	skiing = gear != 0 and not swimming and not lava_here and _stun <= 0.0 \
			and ((on_ground and on_snow()) or (not on_ground and _ski_air))
	if skiing:
		if on_slope and _slope_snow:
			_roof_ski_tip()
		uphill = _ski(dt, move_dir, gear)
		# Край трамплина: последние пиксели тело едет по самому ребру горки, где под
		# серединой уже пусто, — скорость подъёма помним SKI_LIP_TIME.
		if uphill > 0.0:
			_ski_up = uphill
			_ski_up_t = SKI_LIP_TIME
		elif _ski_up_t > 0.0 and on_ground and vel.x * float(sign(vel.x)) > 0.0:
			uphill = minf(_ski_up, absf(vel.x))
	else:
		# Горизонталь. На льду (снежный мир) скользко: разгон и торможение медленнее.
		var grip: float = ICE_GRIP if on_ground and on_ice() else 1.0
		if _wall_fly > 0.0 and (absf(move_dir) < 0.01 or move_dir * float(_wall_dir) > 0.0):
			pass   # отскочил от резиновой стены: летит сам — ни трения, ни руля обратно к ней
		elif absf(move_dir) > 0.01:
			# Мячик в воздухе (§ 18): пинок друга и отскок руль не гасит — только добавляет.
			if not (is_ball() and not on_ground and vel.x * move_dir > target_speed):
				vel.x = move_toward(vel.x, move_dir * target_speed, ACCEL * dt * maxf(grip, 0.35))
			facing = 1 if move_dir > 0.0 else -1
		elif is_ball() and not on_ground:
			pass   # мячик в воздухе летит сам: трения нет
		else:
			vel.x = move_toward(vel.x, 0.0, FRICTION * dt * grip)

	# Телефон: упёрся в ступеньку — котик запрыгивает сам (hop — скорость низкого прыжка).
	# Свой прыжок (кнопка, джойстик вверх) важнее: он уже лежит в буфере и будет высоким.
	var hop: float = 0.0
	if _jump_buffer <= 0.0 and not skiing and not swimming and not lava_here and _step_ahead(move_dir):
		hop = _hop_speed()
	# Прыжок: койот-тайм (0.1 с после края) + буфер нажатия (0.12 с).
	# Двойного прыжка нет: после прыжка _coyote обнуляется, а наземлиться
	# можно только на твёрдом.
	var jumped: bool = false
	if _stun <= 0.0 and (_jump_buffer > 0.0 or hop > 0.0) and (on_ground or _coyote > 0.0) and not is_snail() \
			and not is_ball():
		crouch = CROUCH_TIME
		# С прыгучей шляпки гриба и с резины прыжок выше.
		var spring: float = _jump_boost()
		# «Пружинные лапки» (Perks) добавляют прыжку с земли. С резины и шляпки гриба он и так
		# выше: умножь его ещё — и посадка рядом с батутом стала бы ушибом.
		vel.y = JUMP_VELOCITY * WorldPack.jump() * spring * (Perks.jump_k(perks) if spring <= 1.0 else 1.0)
		# Белка (лесное зелье, ADR-029 § 21) прыгает выше котика — с ветки на ветку.
		if is_squirrel():
			vel.y *= Balance.SQUIRREL_JUMP_K
			_sq_from = _sq_branch
		# Голова мячика (смесь зелий, § 24): прыжок с пола выше. С резины — нет: там и так выше.
		if mix_head == PotionMix.BALL and spring <= 1.0:
			vel.y *= Balance.MIX_BALL_K
		if hop > 0.0:
			vel.y = -hop
			auto_steps += 1
		if spring > 1.0:
			_bounce_air = true   # прыгнул с батута сам: «не ушибся» при посадке на него же ни к чему
			var pad: int = rubber_under()
			if pad > 0:
				_tramp_start(pad)
		# Прыжок с горки вверх на лыжах — ещё и подброс трамплина: выше, чем с места.
		if uphill >= Balance.SKI_LAUNCH_MIN:
			vel.y = minf(vel.y, -uphill * float(Balance.SKI_GEAR[gear]["launch"]) + JUMP_VELOCITY * 0.4)
			_ski_launch(gear)
		on_ground = false
		_coyote = 0.0
		_jump_buffer = 0.0
		noise = maxf(noise, 20.0)
		jumped = true
	# Мячик (§ 18) на земле сам подпрыгивает: прыжок зажат — выше; S — катится по земле.
	if is_ball() and on_ground and not jumped and _stun <= 0.0 and not swimming and not lava_here \
			and not (_key(KEY_S) or _key(KEY_DOWN)):
		_ball_up(Balance.BALL_CAT_HOP * (Balance.BALL_CAT_HELD_K if jump_held else 1.0))
		jumped = true

	# Элитры: новое нажатие прыжка в воздухе раскрывает крылья (как в Minecraft). То, которое их
	# только что сложило, — нет: раньше пробел без зажатой W складывал и тут же раскрывал снова.
	# На лиане W — лезть, а не крылья.
	if jump_fresh and not folded and not jumped and not on_ground and _coyote <= 0.0 and not climbing \
			and not World.liana_at(global_position) and _can_glide() and has_elytra():
		_open_wings()
		_off_ledge()
		_glide(dt, move_dir)
		return

	# Лиана: W — вверх, S — вниз, ничего — висим; пробел — спрыгнуть.
	var on_liana: bool = _liana_grab(space_fresh)
	# Белка (лесное зелье, ADR-029 § 21) держится за ствол ели, как котик за лиану.
	var on_trunk: bool = not on_liana and is_squirrel() and _squirrel_trunk(space_fresh)
	if on_trunk:
		_squirrel_climb(dt)
	elif on_liana:
		var up_l: bool = _key(KEY_W) or _key(KEY_UP)
		var down_l: bool = _key(KEY_S) or _key(KEY_DOWN)
		vel.y = -CLIMB_SPEED if up_l else (CLIMB_SPEED if down_l else 0.0)
		# Выше верха лианы не залезть: держимся за её верхушку. Нижний конец — не верхушка:
		# середина котика ниже лианы, а голова уже держится за неё — «вверх» лезет. Раньше и это
		# считалось верхушкой: под лианой острова Мурграда (сид 7331) лужа, котик в ней держал
		# лиану и не лез, а голова под водой — держишь «вверх» и тонешь.
		var at_top: bool = up_l and not World.liana_at(global_position + Vector2(0.0, -body.y * 0.2)) \
				and not World.liana_at(global_position + Vector2(0.0, -body.y * 0.4))
		if at_top:
			vel.y = 0.0
		vel.x *= 0.7
		# Пока лезем, вбок не сносит: шагнул с края острова на лиану с зажатым «вниз и вбок» —
		# и проскакивал её насквозь, а дальше падение с двадцати клеток. Сойти вбок — отпустив
		# «вверх» и «вниз»; на самой верхушке «вверх» держать можно.
		# Зато подтягивает к самой лиане: схватился с краю клетки — и в проём шириной в одну
		# клетку упирался плечом. Вниз по лиане спуститься было можно, а вверх — никак (отзыв
		# владельца, декабрь 2026).
		if (up_l or down_l) and not at_top and (not on_ground or (down_l and _liana_off_edge())):
			vel.x = _liana_pull(dt)
		# Над пропастью котик лиану сам не отпускает: наверху лианы к острову шаг не в ту
		# сторону стоил падения с двадцати пяти клеток. Туда, где до земли дальше безопасного
		# падения, с лианы сходят только прыжком.
		elif vel.x != 0.0 and not on_ground and not _liana_side_safe(1 if vel.x > 0.0 else -1):
			vel.x = 0.0
	elif swimming:
		_swim(dt, jump_held, jump_fresh)
	elif lava_swim:
		_lava_swim(dt, jump_held, jump_fresh)
	elif lava_here:
		if jump_fresh:
			vel.y = JUMP_VELOCITY * 0.55
		vel.y = minf(vel.y + GRAVITY * 0.3 * dt, 45.0)
	else:
		# Гравитация (правило мира сервера: низкая — прыжки выше, падение плавнее).
		var g: float = WorldPack.gravity()
		vel.y = minf(vel.y + GRAVITY * g * dt, MAX_FALL * sqrt(g))
		# Перо погасло в воздухе (ADR-025): котик опускается на пёрышке и не ушибается.
		if feather_fall:
			vel.y = minf(vel.y, Balance.FEATHER_FALL)

	# Присоски: в воздухе, к стене, прыжок зажат — лезем вверх, не медленнее CLIMB_SPEED.
	var was_climbing: bool = climbing
	var wall_climb: bool = not on_liana and not on_trunk and not swimming and not on_ground and jump_held \
			and absf(move_dir) > 0.01 and _stun <= 0.0 and touching_wall(1 if move_dir > 0.0 else -1) and not is_ball()
	climbing = on_liana or wall_climb or on_trunk
	if wall_climb:
		vel.y = minf(vel.y, -CLIMB_SPEED)
	_count_wall_climb(wall_climb)
	# Улитка (грибное зелье, ADR-029 § 17) липнет к полу, стенам и потолку: своё движение.
	if is_snail() and not on_liana and not swimming and not lava_here:
		_snail_crawl(move_dir, jump_held)
	if climbing and not was_climbing:
		_sfx_self("step", -16.0, 1.35)

	# Уступы домов (ADR-026). «Вниз» на уступе — спрыгнуть на уровень ниже. «Вверх» в воздухе —
	# встать на любой уступ, через который падаешь; без «вверх» ловят только уступы не выше
	# места, откуда герой прыгнул или сошёл: прыжок под окном на подоконник не сажает. По скату
	# герой идёт, не отрываясь от него.
	var down_held: bool = _key(KEY_S) or _key(KEY_DOWN)
	var down_fresh: bool = down_held and not _down_prev
	_down_prev = down_held
	_ledge_drop_t = maxf(0.0, _ledge_drop_t - dt)
	_roof_greet_cd = maxf(0.0, _roof_greet_cd - dt)
	# Мячик (§ 18) на уступе не стоит — скачет: S, нажатое в прыжке, роняет его сквозь уступ, на
	# который он сядет, — на один ниже за нажатие. S, зажатое дальше, — просто лечь.
	if is_ball():
		if down_fresh and not on_ground:
			_ball_drop = true
		elif not down_held:
			_ball_drop = false
	# На санках по снежному скату S — тормоз, как на горке (#1010): с крыши съезжают со свеса.
	if on_ledge and on_ground and (down_fresh or (_ball_drop and is_ball())) and not jumped and _stun <= 0.0 \
			and not skiing:
		_ledge_drop_t = LEDGE_DROP_TIME
		_ledge_drop_at = global_position + Vector2(0.0, body.y * 0.5 + 1.0)
		on_ground = false
		ledge_drops += 1
		_ball_drop = false
	# Белка (§ 21): S на лапе ели — спрыгнуть на ярус ниже или на землю.
	if _sq_branch != null and on_ground and down_fresh and not jumped and _stun <= 0.0:
		_sq_drop_t = SQUIRREL_DROP_TIME
		_sq_drop_y = global_position.y + body.y * 0.5
		on_ground = false
		_sq_branch = null
	# Мячик (§ 18) садится на любой уступ, на который падает: скачет по крышам и подоконникам.
	var ledge_from: float = -INF if ((_key(KEY_W) or _key(KEY_UP)) and _stun <= 0.0) or is_ball() else _ledge_from
	var ledge_skip: Vector2 = _ledge_drop_at if _ledge_drop_t > 0.0 else World.LEDGE_NO_SKIP
	var res: Dictionary = World.move_hero(global_position, vel * dt, body, on_ground and not jumped, ledge_from, ledge_skip,
			on_slope and on_ground and not jumped)
	# Белка (§ 21) встаёт на лапы елей, через которые падает.
	if is_squirrel() and not on_trunk:
		res = _squirrel_branch(global_position, vel * dt, res)
	elif _sq_branch != null:
		_sq_branch = null
	global_position = res["position"]
	var impact: float = vel.y
	if res["hit_y"]:
		if vel.y > 0.0 or res["on_ground"]:
			on_ground = true
		vel.y = 0.0
		# Резиновый потолок отбивает вниз (docs/rubber.md).
		if impact <= -Balance.RUBBER_CEIL_MIN and not res["on_ground"] and _rubber_ceiling():
			vel.y = -impact * Balance.RUBBER_CEIL_K
			last_ceil_bounce = vel.y
			_rubber_fx(global_position + Vector2(0.0, -body.y * 0.5), 0.3, Vector2.DOWN)
		# Мячик (§ 18) отскакивает от любого потолка.
		elif is_ball() and impact <= -Balance.BALL_CAT_WALL_MIN and not res["on_ground"]:
			vel.y = -impact * Balance.BALL_CAT_WALL_K
			ball_ceils += 1
			_ball_hit()
	if res["hit_x"]:
		# Резиновая стена отбрасывает; любая другая — останавливает.
		var wall: int = 1 if vel.x > 0.0 else -1
		if absf(vel.x) >= Balance.RUBBER_WALL_MIN and _wall_cd <= 0.0 and _rubber_wall(wall):
			_wall_bounce(wall, jump_held)
		elif is_ball() and absf(vel.x) >= Balance.BALL_CAT_WALL_MIN:
			_ball_wall(wall)   # мячик (§ 18) отскакивает от любой стены
		else:
			vel.x = 0.0
	if not res["hit_y"]:
		on_ground = false
	elif impact > 0.0 and on_ground:
		if is_ball():
			_ball_bounce(impact, jump_held)
		else:
			_cap_bounce(impact, jump_held)
	_tramp_tick()
	# Трамплин: ехал на горку вверх и слетел с её края — подбрасывает (docs/ski.md).
	if was_ground and not on_ground and not jumped and uphill >= Balance.SKI_LAUNCH_MIN:
		vel.y = minf(vel.y, -uphill * float(Balance.SKI_GEAR[gear]["launch"]))
		_ski_launch(gear)
	if on_ground:
		_ski_air = false
		ski_trick = 0.0
	elif gear != 0 and was_ground and absf(vel.x) > SPEED:
		_ski_air = true   # слетел с разгона: в полёте скорость не гасим
	elif gear == 0:
		_ski_air = false
	if _ski_air and not on_ground:
		ski_trick += dt

	# Койот-тайм: пока стоим на земле — окно живёт, слетели — гаснет.
	if on_ground:
		_coyote = COYOTE_TIME
	else:
		_coyote = maxf(0.0, _coyote - dt)
	_ledge_stand(res)
	if on_ground and not on_ledge:
		_ball_drop = false   # мячик лёг на землю: уступа ниже нет — ронять некуда
	# Белка (§ 21) села на землю, а не на лапу ели: прыжка с ветки на ветку не вышло.
	if on_ground and _sq_branch == null:
		_sq_from = null
	in_hole = on_ground and _wall_height(-1) >= 3 and _wall_height(1) >= 3


# --- Уступы домов (docs/adr/0026-city-ledges.md).
## Герой стоит на уступе дома — подоконнике, навесе, карнизе, балкончике, трубе или скате
## крыши (World.ledge_between), а не на клетке мира. Знает об этом только тот, кто двигает
## героя: свой герой у себя. Хосту и товарищам хватает его «на земле».
var on_ledge: bool = false
## Уступ под лапами наклонный — скат крыши, навес крыльца, купол: по нему герой идёт вверх и
## вниз, не отрываясь (World.ledge_along), и тем медленнее, чем скат круче (_slope_k — на
## сколько px скат поднимается за 1 px хода).
var on_slope: bool = false
var _slope_k: float = 0.0
## Уклон ската под лапами со знаком (больше нуля — скат опускается вправо) и лежит ли на нём
## снег (VillageHouse.ledge_snowy): по снежному скату едут санки и лыжи (#1010).
var _slope_dy: float = 0.0
var _slope_snow: bool = false
## Дом, на уступе которого герой стоит (null — не на уступе).
var ledge_house: VillageHouse = null
## Высота, с которой герой пришёл: ступни там, где он последний раз стоял, а на скате — его
## конёк. Уступы не выше ловят героя сами: прыжок на скате сажает на тот же скат и выше по
## нему. Те, что выше, — только пока он держит «вверх». −INF — «с неба» (перо погасло, крылья
## сложены, загрузка): ловит любой.
var _ledge_from: float = -INF
## Спрыгивает с уступа: ещё столько секунд уступ, что был под лапами в точке _ledge_drop_at,
## и всё, что над ним, героя не ловит.
var _ledge_drop_t: float = 0.0
var _ledge_drop_at: Vector2 = Vector2(0.0, -INF)
var _down_prev: bool = false
## Сколько раз герой залез по стене выше, чем запрыгнул бы: после HUD.HINT_CLIMB_TIMES раз плашка
## о присосках больше не нужна. _wall_from — откуда он взялся за стену (INF — не держится, −INF —
## этот подъём уже сосчитан).
var wall_climbs: int = 0
var _wall_from: float = INF
const WALL_CLIMB_COUNTED: float = 4.0 * World.TILE
## Сколько раз герой встал на уступ и сколько раз спрыгнул с него клавишей (сценарии).
var ledge_lands: int = 0
var ledge_drops: int = 0
## Герою уже сказали, как лазить по уступам.
var _ledge_told: bool = false
const LEDGE_DROP_TIME: float = 0.25
const LEDGE_NOTE: String = "Котик на уступе! Выше — держи W. Ниже — S."   # i18n: таблица
const LEDGE_NOTE_TOUCH: String = "Котик на уступе! Выше — джойстик вверх. Ниже — джойстик вниз."   # i18n: таблица


func _count_wall_climb(on_wall: bool) -> void:
	if not on_wall:
		_wall_from = INF
	elif _wall_from == INF:
		_wall_from = global_position.y
	elif _wall_from - global_position.y >= WALL_CLIMB_COUNTED:
		wall_climbs += 1
		_wall_from = -INF


## Ход сделан (res — ответ World.move_hero): стоит ли герой на уступе, на скате ли, и с
## какой высоты он отсюда прыгнет или сойдёт.
func _ledge_stand(res: Dictionary) -> void:
	if on_ground:
		_ledge_from = minf(global_position.y + body.y * 0.5, float(res.get("ledge_top", INF)))
	var was_ledge: bool = on_ledge
	on_ledge = on_ground and bool(res.get("ledge", false))
	on_slope = on_ledge and bool(res.get("slope", false))
	_slope_k = float(res.get("slope_k", 0.0)) if on_slope else 0.0
	_slope_dy = float(res.get("slope_dy", 0.0)) if on_slope else 0.0
	_slope_snow = on_slope and bool(res.get("slope_snow", false))
	ledge_house = res.get("ledge_house") as VillageHouse if on_ledge else null
	if on_ledge and not was_ledge:
		_ledge_landed()


## Герой взлетел или планирует: уступ его больше не держит.
func _off_ledge() -> void:
	on_ledge = false
	on_slope = false
	_slope_k = 0.0
	_slope_dy = 0.0
	_slope_snow = false
	ledge_house = null


## Встал на уступ: первый раз в игре — как лезть выше и как спуститься. На башне ратуши — ещё
## и секретик.
func _ledge_landed() -> void:
	ledge_lands += 1
	if not _net_view():
		return
	_spire_secret()
	_roof_greet()
	# Задание дня «заберись на трубу своего дома» (ADR-023, § 7).
	if ledge_house != null and ledge_house.owner_index() == -1 and not on_slope \
			and absf(global_position.y + body.y * 0.5 - ledge_house.chimney_top()) < 1.0:
		DailyTask.note("roof")
	if _ledge_told:
		return
	_ledge_told = true
	_notify(LEDGE_NOTE_TOUCH if uses_touch() else LEDGE_NOTE, Color(0.85, 0.92, 1.0))


## Хозяин замечает котика на своей крыше не чаще раза в столько секунд.
const ROOF_GREET_GAP: float = 30.0
var _roof_greet_cd: float = 0.0
## Сколько раз хозяева заметили котика на крыше (реплики идут по кругу; сценарии).
var roof_greets: int = 0


## Котик встал на крышу дома жителя Мурграда (ADR-026): хозяин, если он на улице и не дальше
## своей улицы, говорит ему облачком. Видит это только сам игрок: наград и заданий тут нет.
func _roof_greet() -> void:
	var h: VillageHouse = ledge_house
	if h == null or not is_instance_valid(h) or _roof_greet_cd > 0.0:
		return
	var who: int = h.owner_index()
	if who < 0 or not Village.ROOF_LINES.has(who) or who >= World.village_npcs.size():
		return
	# В своём мире сервера жители другие (WorldPack): чужими словами они не говорят.
	if Village.overrides.has(who):
		return
	# Подоконник первого этажа — ещё не крыша; навес крыльца, пристройка и всё, что выше, — уже.
	if global_position.y + body.y * 0.5 > h.floor_left.y - ROOF_GREET_LEVEL:
		return
	var cat: VillageCat = World.village_npcs[who] if is_instance_valid(World.village_npcs[who]) else null
	if cat == null or h.inside or cat.say_t > 0.0 \
			or absf(cat.global_position.x - global_position.x) > ROOF_GREET_REACH:
		return
	var lines: Array = Village.ROOF_LINES[who]
	cat.say(Tr.s(String(lines[roof_greets % lines.size()])))
	roof_greets += 1
	_roof_greet_cd = ROOF_GREET_GAP


## Хозяин видит котика на своей крыше, пока тот не дальше стольких px по горизонтали.
const ROOF_GREET_REACH: float = 260.0
## Крыша для хозяина — всё, что выше стольких px над землёй (подоконник — в 24–25 px).
const ROOF_GREET_LEVEL: float = 40.0
const SPIRE_FISH: int = 2
const SPIRE_NOTE: String = "Секретик! На башне ратуши спрятаны рыбки: +2"   # i18n: таблица


## Секретик на башне ратуши (ADR-026): туда не допрыгнуть — только прилететь пером ночной
## птицы или на элитрах. Встал на башню — на её карниз или на шпиль — нашёл. Раз на мир,
## флажок в профиле — как у секретиков в домах.
func _spire_secret() -> void:
	var hall: VillageHouse = World.town_hall
	if hall == null or not is_instance_valid(hall):
		return
	var top: Vector3 = hall.tower_ledge()
	var feet: float = global_position.y + body.y * 0.5
	if top.x == INF or feet > top.x + 1.0 or global_position.x < top.y - body.x or global_position.x > top.z + body.x:
		return
	if Game.creative:
		return   # мастерская профиль не трогает: секретик дождётся обычной игры
	var key: String = VillageHouse.spire_key()
	if Profile.read_flag("secrets", key):
		return
	Profile.write_flag("secrets", key)
	hall.spire_found()
	Game.fish_local(SPIRE_FISH, "", 0, "secret")
	_sfx_self("pickup", -6.0, 1.6)
	_notify(SPIRE_NOTE, Color(1.0, 0.9, 0.55))


## Над героем, не выше прыжка, есть уступ, на который можно запрыгнуть: по этому подсказка
## зовёт наверх. Только когда герой стоит.
func under_ledge() -> bool:
	if not on_ground:
		return false
	var feet: float = global_position.y + body.y * 0.5
	return World.ledge_above(feet, global_position.x - body.x * 0.5, global_position.x + body.x * 0.5, LEDGE_REACH)


## На сколько px вверх котик допрыгивает до уступа: чуть меньше высоты прыжка (51,7 px).
const LEDGE_REACH: float = 50.0


# --- Полёт мастерской (docs/adr/0011-workshop.md, этап М2).
## В мастерской котик летает, как в креативе Minecraft: прыжок дважды подряд — взлетел и
## висит; W/↑/прыжок — выше, S/↓ — ниже, A/D — вбок, с бегом — вдвое быстрее. Ещё раз
## дважды прыжок — лапки сложены, котик падает (урона в мастерской нет). Сел на землю,
## держа «вниз», — полёт кончился сам. На телефоне те же клавиши даёт джойстик и кнопка
## прыжка (TouchControls), отдельной кнопки не нужно.
var flying: bool = false
## Сколько ещё ждём второе нажатие прыжка, с.
var _fly_tap: float = 0.0
var _fly_told: bool = false

# --- Перо ночной птицы (docs/adr/0025-bird-feather.md).
## Взмахнул пером — на Balance.FEATHER_TIME секунд герой птичка: летает свободно, как в
## мастерской, только медленнее, а лапами ничего не делает — не копает, не строит, не дерётся,
## двери и сундуки не открывает. Урон идёт как котику. bird_t — сколько секунд осталось,
## 0 — котик. Срок считает тот, кто считает героя: одиночная игра и хост (своего героя и
## прокси). Владельцу и марионеткам хост шлёт только «птичка или нет» (NetCodec.OF_BIRD и
## PF_BIRD), остаток они ведут сами: по нему рисунок мигает перед концом.
var bird_t: float = 0.0
## Перо погасло в воздухе: котик опускается на пёрышке (Balance.FEATHER_FALL), пока не сядет.
var feather_fall: bool = false
## Сколько раз герой становился птичкой (сценарии).
var bird_turns: int = 0
## «Птичка или нет» из прошлого пакета сети (владелец, марионетка): ловим смену.
var _net_bird: bool = false
## Герою уже сказали, как взмахнуть пером (Bird.take_damage): дальше — коротко.
var feather_told: bool = false
const FEATHER_COLOR: Color = Color(0.72, 0.95, 0.95)
## Как лететь — словами того устройства, за которым сидит игрок (uses_touch): строку
## собирает тот, кто считает героя, а читает её владелец.
const FEATHER_GO: String = "Ты птичка! Лети, пока перо светится: W, A, S, D."   # i18n: таблица
const FEATHER_GO_TOUCH: String = "Ты птичка! Лети джойстиком, пока перо светится."   # i18n: таблица
const FEATHER_OVER: String = "Перо погасло — ты снова котик."   # i18n: таблица
const FEATHER_OVER_AIR: String = "Перо погасло — ты снова котик. Пёрышко опустит мягко."   # i18n: таблица
## Перьев набралась дюжина (Balance.ELYTRA_FEATHERS) — из них шьют элитры (ADR-025, § 10).
const FEATHER_DOZEN: String = "Дюжина перьев! Из них можно сшить элитры — открой рюкзак, рецепт уже там."   # i18n: таблица


func is_bird() -> bool:
	return bird_t > 0.0


## Проба пера только в одиночном мире. Обычный импульс не тратит этот заряд.
func bird_splash_mode() -> bool:
	return is_bird() and net_role == NetRole.LOCAL and not Net.is_online()


func impulse_charge() -> float:
	if bird_splash_mode():
		return 1.0 - _bird_splash_cd / Balance.BIRD_SPLASH_COOLDOWN
	return 1.0 - emp_cd / emp_max


func _drop_splash() -> void:
	var at: Vector2 = global_position + Vector2(-float(facing) * 5.0, 5.0)
	if BirdSplash.launch(self, at, vel):
		_bird_splash_cd = Balance.BIRD_SPLASH_COOLDOWN
		_bird_splash_tuck = 0.16


## В лапе перо (место предмета "wave:"): правая кнопка взмахивает им, куда бы ни смотрел курсор.
func waves_in_hand() -> bool:
	var st: ItemStack = inv.selected_stack()
	return not st.is_empty() and (DB.item_place(st.id).begins_with("wave:") or cures_in_hand())


## Взмах пером из лапы: перо потрачено, герой — птичка. Зовёт тот, кто считает героя.
func _wave_feather() -> void:
	if is_bird() or dead or editing:
		return
	if transformed():   # перо с зельем не смешать (ADR-029 § 24)
		_two_forms()
		return
	_spend_hand()
	bird_begin()
	_sfx_here("pickup", -6.0, 1.9)
	_notify(FEATHER_GO_TOUCH if uses_touch() else FEATHER_GO, FEATHER_COLOR, IDs.I.FEATHER)


## Стать птичкой на seconds секунд: крылья, лыжи и лиана отпущены, герой висит в воздухе.
func bird_begin(seconds: float = Balance.FEATHER_TIME) -> void:
	if seconds <= 0.0:
		return
	if not is_bird():
		bird_turns += 1
		_album_note()
	bird_t = seconds
	feather_fall = false
	if gliding:
		_close_wings()
	flying = true
	climbing = false
	skiing = false
	_ski_air = false
	_liana_hold = false
	_fall_from = INF
	vel.y = minf(vel.y, 0.0)   # падал — завис, как при взлёте в мастерской
	queue_redraw()


const ALBUM_FULL: String = "Птичий альбом собран: в нём птицы всех краёв Мурры! Салют!"   # i18n: таблица


## Птичий альбом (BirdAlbum): свой герой впервые стал птицей этого края — строка со счётом,
## шестая птица — салют. Альбом — в профиле игрока; мастерская профиль не трогает.
func _album_note() -> void:
	if not _net_view() or Game.creative:
		return
	var news: String = BirdAlbum.note(World.biome)
	if news == "":
		return
	_notify(news, FEATHER_COLOR, IDs.I.FEATHER)
	if BirdAlbum.full():
		_notify(ALBUM_FULL, GIFT_COLOR, IDs.I.FEATHER)
		_fx(NetCodec.Fx.FIREWORK, global_position + Vector2(0.0, -body.y), randi() & 0xFF)


## Снова котик. В воздухе — опускается на пёрышке и не ушибается. said — сказать об этом
## герою: говорит тот, кто считает срок.
func bird_end(said: bool = false) -> void:
	if not is_bird():
		return
	bird_t = 0.0
	flying = false
	_fall_from = INF
	_ledge_from = -INF   # с неба: котика поймает любой уступ под ним (ADR-026)
	# У самой земли птичка просто садится; выше — котик опускается на пёрышке.
	feather_fall = not dead and not on_ground and not _ground_under()
	if said and not dead:
		_sfx_here("place", -12.0, 0.8)
		_notify(FEATHER_OVER_AIR if feather_fall else FEATHER_OVER, FEATHER_COLOR, IDs.I.FEATHER)
	queue_redraw()


## Под лапами земля — не дальше px пикселей (птичка висит и «на земле» не числится).
func _ground_under(px: float = 3.0) -> bool:
	return World.rect_solid_hero(Rect2(global_position - body * 0.5 + Vector2(0.0, px), body))


## Кадр пера. Срок ведёт тот, кто считает героя; владелец и марионетка только убавляют
## остаток для рисунка — конец им придёт флагом из сети (_net_apply_bird).
func _bird_tick(dt: float) -> void:
	if feather_fall and (on_ground or dead or gliding or climbing or _liana_hold or sleeping \
			or riding >= 0 or net_ride or house != null or in_water()):
		feather_fall = false
	if not is_bird():
		return
	if net_role == NetRole.OWNER or net_role == NetRole.PUPPET:
		bird_t = maxf(0.05, bird_t - dt)
		return
	bird_t -= dt
	# Уснул, погиб, сел в гондолу, вошёл в дом — птичка кончилась раньше срока.
	if bird_t <= 0.0 or dead or sleeping or riding >= 0 or net_ride or house != null or net_inside:
		bird_t = maxf(bird_t, 0.01)
		bird_end(true)


## Владелец и марионетка: «птичка или нет» из пакета хоста. Сверяем не только со словом
## прошлого пакета, но и с тем, что есть: герой, загруженный птичкой, которого хост птичкой
## не считает, иначе остался бы ею навсегда.
func _net_apply_bird(on: bool) -> void:
	if on == _net_bird and on == is_bird():
		return
	_net_bird = on
	if on and not is_bird():
		bird_begin()
	elif not on and is_bird():
		bird_end()


## Рисунок мигает между птичкой и котиком: последние Balance.FEATHER_WARN секунд.
func bird_blinks() -> bool:
	return is_bird() and bird_t <= Balance.FEATHER_WARN and fmod(bird_t, 0.3) < 0.15


## Птица этого края (BiomeStyle.BIRDS) в окрасе героя и с кошачьими ушками: себя узнаёт и
## хозяин, и товарищи по сети. У огнептицы ушек нет — у неё хохолок-пламя.
func bird_look() -> Dictionary:
	var style: Dictionary = BiomeStyle.bird(World.biome).duplicate()
	if Avatar.is_cat(look):
		style["body"] = Avatar.cat_coat(look)["base"]
	if not bool(style.get("horns", false)):
		style["tufts"] = true
	# Перья светятся: ночью птичка не темнеет вместе с миром — как настоящие ночные птицы.
	var amb: Color = SkyBackdrop.ambient(Game.daylight())
	for key in ["body", "tip", "eye", "beak"]:
		if style.has(key):
			style[key] = Atelier.unlit(style[key], amb)
	return style

# --- Мышиное зелье (ADR-029): выпил — и полминуты мышка.
## Сколько секунд герой ещё мышка по зелью; 0 — срок вышел. Срок считает тот, кто считает
## героя: одиночная игра и хост (своего героя и прокси). Владельцу и марионеткам хост шлёт
## форму героя (байт формы в OWN и в строке STATE), остаток они ведут сами: по нему рисунок
## мигает.
var mouse_t: float = 0.0
## Срок вышел, а котику тут тесно (ADR-029, этап К2): герой остаётся маленьким, пока не
## выберется на простор. Тени его уже видят, лапки по-прежнему не работают. Расти решает тот,
## кто сам ведёт героя (свой герой, владелец): хосту владелец говорит об этом битом ввода.
var mouse_tight: bool = false
## Сколько раз герой становился мышкой (сценарии).
var mouse_turns: int = 0
## Форма из прошлого пакета сети (владелец, марионетка): ловим смену.
var _net_form: int = 0
const POTION_COLOR: Color = Color(0.86, 0.72, 1.0)
const POTION_GO: String = "Ты мышка! Беги: тени тебя не замечают. Лапки малы — ни копать, ни строить."   # i18n: таблица
const POTION_OVER: String = "Зелье кончилось — ты снова котик."   # i18n: таблица
const POTION_TIGHT: String = "Зелье кончилось, но котику тут тесно. Выберись на простор — и снова станешь котиком."   # i18n: таблица
## Форма героя в пакетах сети (байт формы в OWN и в строке STATE): 0 — котик, FORM_MOUSE —
## мышка по зелью, FORM_TIGHT — мышка без срока: ждёт простора.
const FORM_MOUSE: int = 1
const FORM_TIGHT: int = 2


## Герой сейчас мышка: по зелью или потому, что котику тесно.
func is_mouse() -> bool:
	return mouse_t > 0.0 or mouse_tight


## Коробка тела героя h в мире: у мышки она меньше котиковой. Для тех, кто проверяет, задел ли
## он героя: звёздочка, мячик, нажимная плитка, клетка заводного котика.
static func box_of(h: Node2D) -> Rect2:
	var size: Vector2 = SIZE
	if h is Player:
		size = (h as Player).body
	return Rect2(h.global_position - size * 0.5, size)


## Котик превращён (птичка, мышка): лапы не работают — ни копать, ни строить, ни открывать.
func is_shaped() -> bool:
	return is_bird() or is_mouse() or is_snail() or is_ball()


## Тени, ниндзя и дикий червь героя не замечают: он мышка и зелье ещё действует. Ночные
## птицы — видят.
func unseen() -> bool:
	return mouse_t > 0.0 or mix_head == PotionMix.MOUSE


## Форма героя для пакетов сети. Превращение со сроком от брызг склянки (§ 19) — ещё и с битом
## NetCodec.FORM_SHORT: он заколдован. Смесь зелий (§ 24) — с головой в трёх старших битах.
func net_form() -> int:
	var form: int = _body_form()
	if mix_head != 0 and form_left() > 0.0:
		form |= PotionMix.head_code(body_kind(), mix_head) << NetCodec.FORM_HEAD_SHIFT
	return form


## То же без головы смеси.
func _body_form() -> int:
	var short: int = NetCodec.FORM_SHORT if prank_short else 0
	if mouse_t > 0.0:
		return FORM_MOUSE | short
	if mouse_tight:
		return FORM_TIGHT
	if salamander_t > 0.0:
		return FORM_SALAMANDER | short
	if salamander_hot:
		return FORM_HOT
	if penguin_t > 0.0:
		return FORM_PENGUIN | short
	if penguin_wet:
		return FORM_WET
	if mole_t > 0.0:
		return FORM_MOLE | short
	if snail_t > 0.0:
		return FORM_SNAIL | short
	if squirrel_t > 0.0:
		return FORM_SQUIRREL | short
	if lizard_t > 0.0:
		return FORM_LIZARD | short
	if lizard_sanded:
		return FORM_SANDED
	return FORM_BALL | short if ball_t > 0.0 else 0


## Тело героя сейчас малое (мышиное): владелец говорит это хосту битом ввода.
func is_small() -> bool:
	return body != SIZE


## Что в лапе взмахивают или пьют (место предмета "wave:вид"): "bird" — перо ночной птицы,
## "mouse" — мышиное зелье, "" — ничего такого.
func wave_kind() -> String:
	var st: ItemStack = inv.selected_stack()
	if st.is_empty():
		return ""
	if cures_in_hand():
		return "cure"
	# Без сборки строк: кнопки телефона спрашивают это каждый кадр.
	match DB.item_place(st.id):
		"wave:bird":
			return "bird"
		"wave:mouse":
			return "mouse"
		"wave:salamander":
			return "salamander"
		"wave:penguin":
			return "penguin"
		"wave:mole":
			return "mole"
		"wave:snail":
			return "snail"
		"wave:ball":
			return "ball"
		"wave:squirrel":
			return "squirrel"
		"wave:lizard":
			return "lizard"
	return ""


## Правая кнопка с пером или зельем в лапе: взмахнуть или выпить.
func _wave_hand() -> void:
	match wave_kind():
		"cure":
			_eat_cure()
		"bird":
			_wave_feather()
		"mouse":
			_drink_potion()
		"salamander":
			_drink_fire()
		"penguin":
			_drink_ice()
		"mole":
			_drink_mole()
		"snail":
			_drink_snail()
		"ball":
			_drink_ball()
		"squirrel":
			_drink_squirrel()
		"lizard":
			_drink_lizard()


## Зелье, которое пьют (мышиное, зелья краёв), а не перо: на телефоне кнопка — «выпить».
func drinks_in_hand() -> bool:
	var k: String = wave_kind()
	return k != "" and k != "bird" and k != "cure"


## Выпить зелье из лапы: зелье потрачено, герой — мышка. Зовёт тот, кто считает героя.
func _drink_potion() -> void:
	if dead or editing or _drink_mix(PotionMix.MOUSE):
		return
	_spend_hand()
	mouse_begin()
	_sfx_here("cat_meow", -8.0, 2.4)
	_notify(POTION_GO, POTION_COLOR, IDs.I.MOUSE_POTION)


## Сменить коробку тела. Кто сам ведёт героя (свой герой, владелец), оставляет ступни на
## месте; прокси и марионетке место приходит по сети — им только размер.
func _shape(size: Vector2) -> void:
	if body == size:
		return
	if net_role == NetRole.LOCAL or net_role == NetRole.OWNER:
		global_position.y += (body.y - size.y) * 0.5
	body = size
	queue_redraw()


## Встанет ли здесь котик: его коробка от тех же ступней не упирается ни во что твёрдое.
func cat_fits() -> bool:
	var feet: float = global_position.y + body.y * 0.5
	return not World.rect_solid_hero(Rect2(global_position.x - SIZE.x * 0.5, feet - SIZE.y, SIZE.x, SIZE.y))


## Стать мышкой на seconds секунд: тело малое, крылья сложены, лыжи и санки не едут.
func mouse_begin(seconds: float = Balance.POTION_TIME) -> void:
	if seconds <= 0.0 or is_bird():
		return
	if not is_mouse():
		mouse_turns += 1
	mouse_t = seconds
	mouse_tight = false
	_shape(MOUSE_SIZE)
	if gliding:
		_close_wings()
	skiing = false
	_ski_air = false
	queue_redraw()


## Срок зелья вышел (или мышка кончилась раньше срока): тени героя снова видят. Котиком он
## станет, как только ему хватит места, — сразу, если стоит на просторе.
func mouse_over() -> void:
	if not is_mouse():
		return
	mouse_t = 0.0
	mouse_tight = true
	_grow(true)
	queue_redraw()


## Сразу котик, хватает места или нет: погиб, ушёл в редактор карты, сценарий ставит героя заново.
func mouse_reset() -> void:
	mouse_t = 0.0
	mouse_tight = false
	_shape(SIZE)
	queue_redraw()


## Мышка без срока пробует вырасти. Решает тот, кто сам ведёт героя: прокси хоста ждёт слова
## владельца (net_small), марионетка — формы из сети. first — срок вышел только что: тесно —
## сказать герою, что делать.
func _grow(first: bool) -> void:
	if not mouse_tight or net_role == NetRole.PROXY or net_role == NetRole.PUPPET:
		return
	if dead or cat_fits():
		mouse_tight = false
		_shape(SIZE)
		if not dead:
			_sfx_here("place", -12.0, 0.8)
			_notify(POTION_OVER, POTION_COLOR, IDs.I.MOUSE_POTION)
	elif first:
		_notify(POTION_TIGHT, POTION_COLOR, IDs.I.MOUSE_POTION)


## Хост: владелец прокси сказал битом ввода, малое ли у него тело. Мышка без срока, которая у
## владельца уже выросла, — котик и здесь.
func net_small(small: bool) -> void:
	if mouse_tight and not small and net_role == NetRole.PROXY:
		mouse_tight = false
		_shape(SIZE)


## Кадр зелья. Срок ведёт тот, кто считает героя; владелец и марионетка только убавляют
## остаток для рисунка — конец срока им придёт байтом формы из сети (_net_apply_form).
func _mouse_tick(dt: float) -> void:
	if not is_mouse():
		return
	if net_role == NetRole.OWNER or net_role == NetRole.PUPPET:
		if mouse_t > 0.0:
			mouse_t = maxf(0.05, mouse_t - dt)
		else:
			_grow(false)
		return
	if mouse_t <= 0.0:
		_grow(false)
		return
	mouse_t -= dt
	# Уснул, погиб, сел в гондолу, вошёл в дом — мышка кончилась раньше срока.
	if mouse_t <= 0.0 or dead or sleeping or riding >= 0 or net_ride or house != null or net_inside:
		mouse_t = maxf(mouse_t, 0.01)
		mouse_over()


## Владелец и марионетка: форма героя из пакета хоста. Марионетка повторяет её как есть.
## Владелец входит в «мышку без срока» по слову хоста, а растёт сам: пока хост не узнал об
## этом из его ввода, форма в пакетах ещё прежняя — её не слушаем.
func _net_apply_form(form: int) -> void:
	# Бит FORM_SHORT (§ 19): превращение от брызг склянки — срок у чар свой, его и считаем.
	var short: bool = (form & NetCodec.FORM_SHORT) != 0
	var head: int = (form & NetCodec.FORM_HEAD_MASK) >> NetCodec.FORM_HEAD_SHIFT
	form = form & NetCodec.FORM_MASK
	var t: float = Balance.PRANK_TIME if short else Balance.POTION_TIME
	prank_short = short and form != 0
	# Смесь зелий (§ 24): тело прежнее, а голова сменилась — срок у хоста пошёл заново.
	var kind: int = int(PotionMix.FORM_BODIES.get(form, 0))
	head = PotionMix.head_of(kind, head)
	if head != mix_head:
		_set_head(head)
		if head != 0 and body_kind() == kind and form_left() > 0.0:
			_become(kind, t)
	var was: int = _net_form
	_net_form = form
	# Зелья краёв (ADR-029 § 14–15): срок и выход из лавы или воды решает хост — форма из пакета
	# как есть.
	var fire: bool = form == FORM_SALAMANDER or form == FORM_HOT
	var ice: bool = form == FORM_PENGUIN or form == FORM_WET
	var mole: bool = form == FORM_MOLE
	var snail: bool = form == FORM_SNAIL
	var ball: bool = form == FORM_BALL
	var squirrel: bool = form == FORM_SQUIRREL
	var lizard: bool = form == FORM_LIZARD or form == FORM_SANDED
	if not fire and is_salamander():
		salamander_reset()
	if not ice and is_penguin():
		penguin_reset()
	if not mole and is_mole():
		mole_reset()
	if not snail and is_snail():
		snail_reset()
	if not ball and is_ball():
		ball_reset()
	if not squirrel and is_squirrel():
		squirrel_reset()
	if not lizard and is_lizard():
		lizard_reset()
	if (fire or ice or mole or snail or ball or squirrel or lizard) and is_mouse():
		mouse_reset()
	if form == FORM_SALAMANDER and salamander_t <= 0.0:
		salamander_begin(t)
	elif form == FORM_HOT and not salamander_hot:
		salamander_t = 0.0
		salamander_hot = true
		queue_redraw()
	if form == FORM_PENGUIN and penguin_t <= 0.0:
		penguin_begin(t)
	elif form == FORM_WET and not penguin_wet:
		penguin_t = 0.0
		penguin_wet = true
		queue_redraw()
	if mole and mole_t <= 0.0:
		mole_begin(t)
	if snail and snail_t <= 0.0:
		snail_begin(t)
	if ball and ball_t <= 0.0:
		ball_begin(t)
	if squirrel and squirrel_t <= 0.0:
		squirrel_begin(t)
	if form == FORM_LIZARD and lizard_t <= 0.0:
		lizard_begin(t)
	elif form == FORM_SANDED and not lizard_sanded:
		lizard_t = 0.0
		lizard_sanded = true
		queue_redraw()
	if net_role == NetRole.PUPPET:
		if form == FORM_MOUSE:
			if mouse_t <= 0.0:
				mouse_begin(t)
		elif form == FORM_TIGHT:
			mouse_t = 0.0
			mouse_tight = true
			_shape(MOUSE_SIZE)
		elif is_mouse():
			mouse_reset()
		return
	if fire or ice or mole or snail or ball or squirrel or lizard:
		return
	match form:
		FORM_MOUSE:
			if mouse_t <= 0.0:
				_small_as_placed()
				mouse_begin(t)
		FORM_TIGHT:
			if was != FORM_TIGHT:
				if mouse_t <= 0.0 and not mouse_tight:
					mouse_turns += 1   # вошёл в игру уже мышкой без срока
				mouse_t = 0.0
				mouse_tight = true
				_small_as_placed()
				_shape(MOUSE_SIZE)
				_grow(true)
		_:
			# Котик по слову хоста: сам владелец к этому времени уже вырос; иначе — хост вернул
			# героя котиком (погиб, редактор карты).
			if is_mouse() and (was == 0 or mouse_t > 0.0):
				mouse_reset()


const RECIPES_FULL: String = "Книга рецептов собрана: зелье сварено в каждом краю Мурры! Салют!"   # i18n: таблица


## Котёл сварил зелье по рецепту края, и третий дар положил этот герой (Cauldron._finish):
## край идёт в его книгу рецептов. Книга — в профиле игрока: герою клиента её пишет его
## устройство, по личному событию; слова о новой записи говорит тоже оно.
func brew_done() -> void:
	var land: int = Biomes.ORDER.find(World.biome)
	if land < 0:
		return
	if net_role == NetRole.PROXY:
		Net.send_on(2, NetCodec.Msg.EVENT, NetCodec.encode_album(global_position, NetCodec.ALBUM_RECIPES, land), peer_id)
		# Книга клиента у хоста (Т1): край записан — котёл и дальше знает, что он открыт.
		var info = Net.peers.get(peer_id)
		if info is Dictionary:
			info["book"] = int(info.get("book", 0)) | RecipeAlbum.bit(World.biome)
	else:
		album_granted(NetCodec.ALBUM_RECIPES, land)


## Книга рецептов героя маской краёв (RecipeAlbum.mask; Т1, #908): по ней котёл берёт дары чужих
## краёв. Свой герой читает профиль; прокси у хоста — что клиент сказал в приветствии и что хост
## ему с тех пор записал (brew_done).
func recipe_book() -> int:
	if net_role == NetRole.PROXY:
		return int(Net.peers.get(peer_id, {}).get("book", 0))
	return RecipeAlbum.mask()


## Запись в альбом профиля своего героя. Книга рецептов (RecipeAlbum): новый край — строка со
## счётом, шестой — салют. Птичий альбом (BirdAlbum): птица края, пойманная сачком, — как
## превращение пером (_album_note). Мастерская профиль не трогает.
func album_granted(album: int, value: int) -> void:
	if album == NetCodec.ALBUM_CURE:   # не альбом: из чего герою клиента делать «Расколдунчик» (§ 24)
		if value >= 0 and value < PotionMix.CURES.size():
			cure_item = int(PotionMix.CURES[value])
		return
	if (album != NetCodec.ALBUM_RECIPES and album != NetCodec.ALBUM_BIRDS) or not _net_view() or Game.creative:
		return
	if value < 0 or value >= Biomes.ORDER.size():
		return
	var land: String = String(Biomes.ORDER[value])
	if album == NetCodec.ALBUM_BIRDS:
		var bird_news: String = BirdAlbum.note(land)
		if bird_news == "":
			return
		_notify(bird_news, FEATHER_COLOR, IDs.I.FEATHER)
		if BirdAlbum.full():
			_notify(ALBUM_FULL, GIFT_COLOR, IDs.I.FEATHER)
			_fx(NetCodec.Fx.FIREWORK, global_position + Vector2(0.0, -body.y), randi() & 0xFF)
		return
	var news: String = RecipeAlbum.note(land)
	if news == "":
		return
	_notify(news, POTION_COLOR, Brew.potion_of(land))   # значок — зелье этого края
	if RecipeAlbum.full():
		_notify(RECIPES_FULL, GIFT_COLOR, IDs.I.MOUSE_POTION)
		_fx(NetCodec.Fx.FIREWORK, global_position + Vector2(0.0, -SIZE.y), randi() & 0xFF)


## Владелец входит в игру уже мышкой: хост поставил героя на место по малой коробке, а здесь
## он ещё котик — и котик на этом месте стоит в полу. Тогда коробку меняем, не двигая
## ступни: середина тела уже мышиная.
func _small_as_placed() -> void:
	if body == SIZE and World.rect_solid_hero(Rect2(global_position - SIZE * 0.5, SIZE)):
		body = MOUSE_SIZE


## Рисунок мигает между мышкой и котиком: последние Balance.POTION_WARN секунд срока.
func mouse_blinks() -> bool:
	return mouse_t > 0.0 and mouse_t <= Balance.POTION_WARN and fmod(mouse_t, 0.3) < 0.15


# --- Огненное зелье Адского края (ADR-029 § 14, этап К3): выпил — и полминуты саламандра.
## Сколько секунд герой ещё саламандра по зелью; 0 — срок вышел. Считает тот, кто считает героя
## (одиночная, хост: свой герой и прокси); владельцу и марионеткам — байт формы, остаток для
## мигания они ведут сами.
var salamander_t: float = 0.0
## Срок вышел, а герой в лаве: он остаётся саламандрой и всплывает — котиком станет на берегу,
## а пока он в лаве, она не жжёт. Кончилось в глубине — выплывет сам: ловушки нет.
var salamander_hot: bool = false
## Сколько раз герой становился саламандрой (сценарии).
var salamander_turns: int = 0
const FIRE_COLOR: Color = Color(1.0, 0.66, 0.4)
const FIRE_GO: String = "Ты саламандра! Лава не жжётся: ныряй, плавай и копай под ней. Полминуты."   # i18n: таблица
const FIRE_HOT: String = "Зелье кончилось в лаве — всплывай! Пока ты в ней, она не жжётся."   # i18n: таблица
const TWO_FORMS: String = "Перо с зельем не смешать: сначала стань котиком."   # i18n: таблица
## Форма героя в пакетах сети: FORM_SALAMANDER — саламандра по зелью, FORM_HOT — без срока, в лаве.
const FORM_SALAMANDER: int = 3
const FORM_HOT: int = 4


## Герой сейчас саламандра: по зелью или потому, что срок вышел в лаве.
func is_salamander() -> bool:
	return salamander_t > 0.0 or salamander_hot


## Котик хоть как-то превращён — птичка, мышка или зельем края: второе зелье смешается (§ 24).
## Лапы у саламандры, пингвина, крота и белки работают (is_shaped — нет): копать — их дело.
func transformed() -> bool:
	return is_shaped() or land_formed()


## Превращён зельем края (саламандра, пингвин, крот, белка, ящерица): лапы работают.
func land_formed() -> bool:
	return is_salamander() or is_penguin() or is_mole() or is_squirrel() or is_lizard()


## Перо с зельем не смешать: сказать это значком того зелья, что действует.
func _two_forms() -> void:
	var potion: int = PotionMix.potion_of(body_kind())
	_notify(TWO_FORMS, DB.item_color(potion), potion)


## Середина героя — в лаве.
func in_lava() -> bool:
	return World.get_tile_v(World.world_to_cell(global_position)) == IDs.T.LAVA


## Тело касается лавы: середина или ступни в ней. Пока касается, саламандра без срока не
## становится котиком — иначе котик у самой поверхности соскользнул бы в лаву.
func touches_lava() -> bool:
	return in_lava() or World.get_tile_v(World.world_to_cell(global_position + Vector2(0.0, body.y * 0.5 - 1.0))) == IDs.T.LAVA


## Макушка в лаве: саламандра нырнула.
func head_in_lava() -> bool:
	return World.get_tile_v(World.world_to_cell(global_position + Vector2(0.0, -body.y * 0.4))) == IDs.T.LAVA


## Выпить огненное зелье из лапы: зелье потрачено, герой — саламандра. Зовёт тот, кто считает героя.
func _drink_fire() -> void:
	if dead or editing or _drink_mix(PotionMix.FIRE):
		return
	_spend_hand()
	salamander_begin()
	_sfx_here("firework_whoosh", -8.0, 0.7)
	_notify(FIRE_GO, FIRE_COLOR, IDs.I.FIRE_POTION)


## Стать саламандрой на seconds секунд. Птичка и мышка ею не становятся.
func salamander_begin(seconds: float = Balance.POTION_TIME) -> void:
	if seconds <= 0.0 or is_shaped():
		return
	if not is_salamander():
		salamander_turns += 1
	salamander_t = seconds
	salamander_hot = false
	_lava_t = Balance.LAVA_BITE_GAP
	queue_redraw()


## Срок вышел (или саламандра кончилась раньше: уснул, вошёл в дом, сел в гондолу). В лаве —
## всплывать саламандрой, на берегу — сразу котик.
func salamander_over() -> void:
	if not is_salamander():
		return
	salamander_t = 0.0
	salamander_hot = not dead and touches_lava() and not indoors()
	queue_redraw()
	if dead:
		return
	if salamander_hot:
		_notify(FIRE_HOT, FIRE_COLOR, IDs.I.FIRE_POTION)
	else:
		_sfx_here("place", -12.0, 0.8)
		_notify(POTION_OVER, FIRE_COLOR, IDs.I.FIRE_POTION)


## Сразу котик: погиб, ушёл в редактор карты, сценарий ставит героя заново.
func salamander_reset() -> void:
	salamander_t = 0.0
	salamander_hot = false
	queue_redraw()


## Кадр огненного зелья. Срок ведёт тот, кто считает героя; владелец и марионетка только убавляют
## остаток для рисунка — конец придёт байтом формы (_net_apply_form). Без срока саламандра ждёт
## берега: выбралась из лавы — котик.
func _salamander_tick(dt: float) -> void:
	if not is_salamander():
		return
	if net_role == NetRole.OWNER or net_role == NetRole.PUPPET:
		if salamander_t > 0.0:
			salamander_t = maxf(0.05, salamander_t - dt)
		return
	if salamander_hot:
		if dead or not touches_lava():
			salamander_hot = false
			queue_redraw()
			if not dead:
				_sfx_here("place", -12.0, 0.8)
				_notify(POTION_OVER, FIRE_COLOR, IDs.I.FIRE_POTION)
		return
	salamander_t -= dt
	# Уснул, погиб, сел в гондолу, вошёл в дом — саламандра кончилась раньше срока. Остаток —
	# чуть больше нуля: salamander_over зовут, пока герой ещё саламандра (как у мышки).
	if salamander_t <= 0.0 or dead or sleeping or riding >= 0 or net_ride or house != null or net_inside:
		salamander_t = maxf(salamander_t, 0.01)
		salamander_over()


## Рисунок мигает между саламандрой и котиком: последние Balance.POTION_WARN секунд срока.
func salamander_blinks() -> bool:
	return salamander_t > 0.0 and salamander_t <= Balance.POTION_WARN and fmod(salamander_t, 0.3) < 0.15


## Саламандра в лаве плывёт, как котик в воде (_swim): прыжок — вверх, S — вниз, у поверхности
## прыжком — на берег. Срок вышел (salamander_hot) — всплывает сама.
func _lava_swim(dt: float, up_held: bool, jump_fresh: bool) -> void:
	var down: bool = _key(KEY_S) or _key(KEY_DOWN)
	if up_held and not head_in_lava() and jump_fresh:
		vel.y = JUMP_VELOCITY * 0.85
		return
	var target: float = SWIM_SINK
	if salamander_hot:
		target = -SWIM_UP if head_in_lava() else 0.0   # срок вышел — всплывает сама и держится на поверхности
	elif not head_in_lava() and not down:
		target = 0.0
	elif up_held:
		target = -SWIM_UP
	elif down:
		target = SWIM_DOWN
	vel.y = move_toward(vel.y, target, 520.0 * dt)


# --- Ледяное зелье Снега (ADR-029 § 15, этап К3): выпил — и полминуты пингвин.
## Сколько секунд герой ещё пингвин по зелью; 0 — срок вышел. Считает тот, кто считает героя;
## владельцу и марионеткам — байт формы, остаток для мигания они ведут сами.
var penguin_t: float = 0.0
## Срок вышел, а голова под водой: герой остаётся пингвином и всплывает — котиком станет над
## водой, а пока он под водой, воздух не кончается. Ловушки подо льдом нет.
var penguin_wet: bool = false
## Сколько раз герой становился пингвином (сценарии).
var penguin_turns: int = 0
const ICE_COLOR: Color = Color(0.62, 0.86, 1.0)
const ICE_GO: String = "Ты пингвин! Под водой воздух не кончается, по снегу едешь на пузе. Полминуты."   # i18n: таблица
const ICE_WET: String = "Зелье кончилось под водой — всплывай! Пока ты под водой, воздух не кончится."   # i18n: таблица
## Форма героя в пакетах сети: FORM_PENGUIN — пингвин по зелью, FORM_WET — без срока, под водой.
const FORM_PENGUIN: int = 5
const FORM_WET: int = 6


## Герой сейчас пингвин: по зелью или потому, что срок вышел под водой.
func is_penguin() -> bool:
	return penguin_t > 0.0 or penguin_wet


## Выпить ледяное зелье из лапы: зелье потрачено, герой — пингвин. Зовёт тот, кто считает героя.
func _drink_ice() -> void:
	if dead or editing or _drink_mix(PotionMix.ICE):
		return
	_spend_hand()
	penguin_begin()
	_sfx_here("ski_swish", -6.0, 0.8)
	_notify(ICE_GO, ICE_COLOR, IDs.I.ICE_POTION)


## Стать пингвином на seconds секунд. Птичка и мышка им не становятся. Воздух — полный.
func penguin_begin(seconds: float = Balance.POTION_TIME) -> void:
	if seconds <= 0.0 or is_shaped():
		return
	if not is_penguin():
		penguin_turns += 1
	penguin_t = seconds
	penguin_wet = false
	air = max_air()
	queue_redraw()


## Срок вышел (или пингвин кончился раньше: уснул, вошёл в дом, сел в гондолу). Голова под
## водой — всплывать пингвином, иначе — сразу котик. Воздух котику — полный.
func penguin_over() -> void:
	if not is_penguin():
		return
	penguin_t = 0.0
	penguin_wet = not dead and head_in_water() and not indoors()
	air = max_air()
	queue_redraw()
	if dead:
		return
	if penguin_wet:
		_notify(ICE_WET, ICE_COLOR, IDs.I.ICE_POTION)
	else:
		_sfx_here("place", -12.0, 0.8)
		_notify(POTION_OVER, ICE_COLOR, IDs.I.ICE_POTION)


## Сразу котик: погиб, ушёл в редактор карты, сценарий ставит героя заново.
func penguin_reset() -> void:
	penguin_t = 0.0
	penguin_wet = false
	queue_redraw()


## Кадр ледяного зелья. Срок ведёт тот, кто считает героя; владелец и марионетка только убавляют
## остаток для рисунка — конец придёт байтом формы. Без срока пингвин ждёт, пока голова выйдет из
## воды: тогда — котик с полным воздухом.
func _penguin_tick(dt: float) -> void:
	if not is_penguin():
		return
	if net_role == NetRole.OWNER or net_role == NetRole.PUPPET:
		if penguin_t > 0.0:
			penguin_t = maxf(0.05, penguin_t - dt)
		return
	if penguin_wet:
		if dead or not head_in_water():
			penguin_wet = false
			air = max_air()
			queue_redraw()
			if not dead:
				_sfx_here("place", -12.0, 0.8)
				_notify(POTION_OVER, ICE_COLOR, IDs.I.ICE_POTION)
		return
	penguin_t -= dt
	# Уснул, погиб, сел в гондолу, вошёл в дом — пингвин кончился раньше срока. Остаток — чуть
	# больше нуля: penguin_over зовут, пока герой ещё пингвин.
	if penguin_t <= 0.0 or dead or sleeping or riding >= 0 or net_ride or house != null or net_inside:
		penguin_t = maxf(penguin_t, 0.01)
		penguin_over()


## Рисунок мигает между пингвином и котиком: последние Balance.POTION_WARN секунд срока.
func penguin_blinks() -> bool:
	return penguin_t > 0.0 and penguin_t <= Balance.POTION_WARN and fmod(penguin_t, 0.3) < 0.15


# --- Горное зелье Гор (ADR-029 § 16, этап К3): выпил — и полминуты крот-рудознатец.
## Сколько секунд герой ещё крот; 0 — котик. Считает тот, кто считает героя; владельцу и
## марионеткам — байт формы, остаток для мигания они ведут сами.
var mole_t: float = 0.0
## Сколько клеток руды крот открыл в тумане: за это зелье (слова в конце) и за всё время.
var mole_found: int = 0
var mole_found_all: int = 0
## Сколько раз герой становился кротом (сценарии).
var mole_turns: int = 0
var _mole_sense_t: float = 0.0
const MOLE_COLOR: Color = Color(0.86, 0.7, 0.45)
const MOLE_GO: String = "Ты крот! Руда вокруг видна сквозь камень и темноту — копай к ней. Полминуты."   # i18n: таблица
const MOLE_FOUND: String = "Крот почуял руду — клеток с рудой на карте: %d."   # i18n: таблица
## Форма героя в пакетах сети: крот. Особого конца у него нет — срок вышел, и он котик.
const FORM_MOLE: int = 7


## Герой сейчас крот.
func is_mole() -> bool:
	return mole_t > 0.0


## Выпить горное зелье из лапы: зелье потрачено, герой — крот. Зовёт тот, кто считает героя.
func _drink_mole() -> void:
	if dead or editing or _drink_mix(PotionMix.MOLE):
		return
	_spend_hand()
	mole_begin()
	_sfx_here("mine", -6.0, 0.7)
	_notify(MOLE_GO, MOLE_COLOR, IDs.I.MOUNTAIN_POTION)


## Стать кротом на seconds секунд. Птичка и мышка им не становятся. Чуять руду — сразу.
func mole_begin(seconds: float = Balance.POTION_TIME) -> void:
	if seconds <= 0.0 or is_shaped():
		return
	if not is_mole():
		mole_turns += 1
		mole_found = 0
	mole_t = seconds
	_mole_sense_t = 0.0
	queue_redraw()


## Срок вышел (или крот кончился раньше: уснул, вошёл в дом, сел в гондолу) — сразу котик.
## Сколько руды почуял — словами: она осталась на карте.
func mole_over() -> void:
	if not is_mole():
		return
	mole_t = 0.0
	queue_redraw()
	if dead:
		return
	_sfx_here("place", -12.0, 0.8)
	_notify(POTION_OVER, MOLE_COLOR, IDs.I.MOUNTAIN_POTION)
	if mole_found > 0:
		_notify(Tr.pack(MOLE_FOUND, [mole_found]), MOLE_COLOR, IDs.I.MOUNTAIN_POTION)


## Сразу котик: погиб, ушёл в редактор карты, сценарий ставит героя заново.
func mole_reset() -> void:
	mole_t = 0.0
	queue_redraw()


## Кадр горного зелья. Руду у любого героя-крота чует любой процесс — туман у всех общий, как
## круг обзора (World._explore_tick, NetWorld._explore_others). Срок ведёт тот, кто считает героя;
## владелец и марионетка только убавляют остаток для рисунка — конец придёт байтом формы.
func _mole_tick(dt: float) -> void:
	if not is_mole():
		return
	_mole_sense_t -= dt
	if _mole_sense_t <= 0.0:
		_mole_sense_t = Balance.MOLE_SENSE_PERIOD
		_mole_sense()
	if net_role == NetRole.OWNER or net_role == NetRole.PUPPET:
		mole_t = maxf(0.05, mole_t - dt)
		return
	mole_t -= dt
	# Уснул, погиб, сел в гондолу, вошёл в дом — крот кончился раньше срока. Остаток — чуть
	# больше нуля: mole_over зовут, пока герой ещё крот.
	if mole_t <= 0.0 or dead or sleeping or riding >= 0 or net_ride or house != null or net_inside:
		mole_t = maxf(mole_t, 0.01)
		mole_over()


## Неразведанная руда (Pharos.ORES) в круге Balance.MOLE_SENSE_RADIUS проступает в тумане.
## Камень и землю не открывает. Возвращает, сколько клеток открылось.
func _mole_sense() -> int:
	if World.explored.is_empty() or indoors():
		return 0
	var c: Vector2i = World.world_to_cell(global_position)
	var r: int = Balance.MOLE_SENSE_RADIUS
	var rr: int = r * r + r
	var cells: Array = []
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if dx * dx + dy * dy > rr:
				continue
			var cc: Vector2i = c + Vector2i(dx, dy)
			if Pharos.ORES.has(World.get_tile_v(cc)) and not World.is_explored(cc):
				cells.append(cc)
	var n: int = World.reveal_cells(cells)
	if n <= 0:
		return 0
	mole_found += n
	mole_found_all += n
	if _net_view():
		_sfx_self("pickup", -14.0, 1.6)
	for k in mini(n, 4):
		_chip_self(cells[k], MOLE_COLOR)   # искорки над первыми найденными жилами
	return n


## Рисунок мигает между кротом и котиком: последние Balance.POTION_WARN секунд срока.
func mole_blinks() -> bool:
	return mole_t > 0.0 and mole_t <= Balance.POTION_WARN and fmod(mole_t, 0.3) < 0.15


# --- Грибное зелье Грибного леса (ADR-029 § 17, этап К3): выпил — и полминуты улитка.
## Сколько секунд герой ещё улитка; 0 — котик. Считает тот, кто считает героя; владельцу и
## марионеткам — байт формы, остаток для мигания они ведут сами.
var snail_t: float = 0.0
## Сколько раз герой становился улиткой (сценарии).
var snail_turns: int = 0
## За какую стену держится улитка (−1 — слева, 1 — справа, 0 — ни за какую) и держится ли за
## потолок. Своему герою и прокси — из движения (_snail_crawl).
var _snail_wall: int = 0
var _snail_ceil: bool = false
## Зелье кончилось, когда герой был не на земле (улитка — на стене или потолке, мячик — в
## прыжке, § 18): котик сядет мягко (_land); сел без падения — мягкость гаснет (_tick_fall).
var _soft_fall: bool = false
const SNAIL_COLOR: Color = Color(0.62, 0.86, 0.42)
const SNAIL_GO: String = "Ты улитка! Ползи в стену — поползёшь по ней и по потолку. S — отцепиться. Полминуты."   # i18n: таблица
## Форма героя в пакетах сети: улитка. Особого конца у неё нет — срок вышел, и она котик.
const FORM_SNAIL: int = 8


## Герой сейчас улитка.
func is_snail() -> bool:
	return snail_t > 0.0


## Выпить грибное зелье из лапы: зелье потрачено, герой — улитка. Зовёт тот, кто считает героя.
func _drink_snail() -> void:
	if dead or editing or _drink_mix(PotionMix.SNAIL):
		return
	_spend_hand()
	snail_begin()
	_sfx_here("place", -8.0, 1.6)
	_notify(SNAIL_GO, SNAIL_COLOR, IDs.I.MUSHROOM_POTION)


## Стать улиткой на seconds секунд. Птичка, мышка и герой с зельем края ею не становятся.
func snail_begin(seconds: float = Balance.POTION_TIME) -> void:
	if seconds <= 0.0 or is_bird() or is_mouse() or is_ball() or land_formed():
		return
	if not is_snail():
		snail_turns += 1
	snail_t = seconds
	_snail_wall = 0
	_snail_ceil = false
	_soft_fall = false
	if gliding:
		_close_wings()
	queue_redraw()


## Срок вышел (или улитка кончилась раньше: уснула, вошла в дом, села в гондолу) — сразу котик.
## Висела на стене или потолке — котик отпустится и сядет мягко.
func snail_over() -> void:
	if not is_snail():
		return
	snail_t = 0.0
	_soft_fall = not dead and not on_ground
	_snail_wall = 0
	_snail_ceil = false
	climbing = false
	queue_redraw()
	if dead:
		return
	_sfx_here("place", -12.0, 0.8)
	_notify(POTION_OVER, SNAIL_COLOR, IDs.I.MUSHROOM_POTION)


## Сразу котик: погиб, ушёл в редактор карты, сценарий ставит героя заново.
func snail_reset() -> void:
	snail_t = 0.0
	_snail_wall = 0
	_snail_ceil = false
	_soft_fall = false
	queue_redraw()


## Кадр грибного зелья. Срок ведёт тот, кто считает героя; владелец и марионетка только убавляют
## остаток для рисунка — конец придёт байтом формы.
func _snail_tick(dt: float) -> void:
	if not is_snail():
		return
	if net_role == NetRole.OWNER or net_role == NetRole.PUPPET:
		snail_t = maxf(0.05, snail_t - dt)
		return
	snail_t -= dt
	# Уснула, погибла, села в гондолу, вошла в дом — улитка кончилась раньше срока. Остаток —
	# чуть больше нуля: snail_over зовут, пока герой ещё улитка.
	if snail_t <= 0.0 or dead or sleeping or riding >= 0 or net_ride or house != null or net_inside:
		snail_t = maxf(snail_t, 0.01)
		snail_over()


## Улитка ползёт со скоростью Balance.SNAIL_SPEED_K шага: по полу; в стену — вверх по ней (и
## «вверх» у стены), S — вниз; от стены — отцепиться. Под потолком с «вверх» или со стены —
## держится за потолок и ползёт по нему; S — отцепиться. Пока держится, вниз не тянет.
func _snail_crawl(move_dir: float, up_held: bool) -> void:
	# Улитка не прыгает: голова мячика (§ 24) вместо прыжка делает её быстрее.
	var sp: float = SPEED * Balance.SNAIL_SPEED_K * (Balance.MIX_BALL_K if mix_head == PotionMix.BALL else 1.0)
	var down: bool = _key(KEY_S) or _key(KEY_DOWN)
	var wall: int = 0
	if touching_wall(1) and (move_dir > 0.01 or (_snail_wall == 1 and move_dir > -0.01)):
		wall = 1
	elif touching_wall(-1) and (move_dir < -0.01 or (_snail_wall == -1 and move_dir < 0.01)):
		wall = -1
	_snail_ceil = touching_ceiling() and not down and (_snail_ceil or up_held or wall != 0)
	_snail_wall = wall
	vel.x = move_dir * sp
	climbing = false
	if wall != 0:
		if up_held or move_dir * float(wall) > 0.01:
			vel.y = -sp
		elif down:
			vel.y = sp
		else:
			vel.y = 0.0
		if absf(move_dir) < 0.01:
			vel.x = float(wall) * 30.0   # прижаться к стене
		climbing = not on_ground
	elif _snail_ceil:
		vel.y = -30.0   # прижаться к потолку
		climbing = true


## Над головой твёрдо, вплотную: улитка может держаться за потолок.
func touching_ceiling() -> bool:
	var y: float = global_position.y - body.y * 0.5 - 1.0
	for dx in [-body.x * 0.45, body.x * 0.45]:
		if World.is_solid_cell(World.world_to_cell(Vector2(global_position.x + dx, y))):
			return true
	return false


## К чему улитка прижата: 0 — пол или воздух, 1 и −1 — стена справа и слева, 2 — потолок.
## Считается по клеткам вокруг — так её видит и марионетка.
func _snail_side() -> int:
	if on_ground:
		return 0
	if touching_ceiling():
		return 2
	if touching_wall(1):
		return 1
	if touching_wall(-1):
		return -1
	return 0


## Рисунок мигает между улиткой и котиком: последние Balance.POTION_WARN секунд срока.
func snail_blinks() -> bool:
	return snail_t > 0.0 and snail_t <= Balance.POTION_WARN and fmod(snail_t, 0.3) < 0.15


# --- Городское зелье Города котиков (ADR-029 § 18, этап К3): выпил — и полминуты мячик.
## Сколько секунд герой ещё мячик; 0 — котик. Считает тот, кто считает героя; владельцу и
## марионеткам — байт формы, остаток для мигания они ведут сами.
var ball_t: float = 0.0
## Сколько раз герой становился мячиком, сколько раз отскочил от пола (и подпрыгнул сам), от
## стены и потолка; сколько пинков засчитал ему тот, кто считает мир, сколько из них долетело
## здесь (свой герой, владелец); сколько раз он пнул друга-мячика и сколько отскоков товарища
## этот процесс услышал по скорости из сети (сценарии).
var ball_turns: int = 0
var ball_bounces: int = 0
var ball_walls: int = 0
var ball_ceils: int = 0
var ball_kicks: int = 0
var ball_flights: int = 0
var ball_kicks_given: int = 0
var ball_echoes: int = 0
## Скорость последнего отскока вверх, px/с (сценарии, HUD).
var last_ball_up: float = 0.0
## Сколько ещё рисунок сплющен после отскока, с; на сколько мордочка обежала круг, катясь (рад);
## вертикальная скорость прошлого кадра — по ней марионетка узнаёт отскок товарища.
var _ball_squash: float = 0.0
var _ball_roll: float = 0.0
var _ball_vy: float = 0.0
## S нажато в прыжке: на уступ, на который мячик сядет, он не ляжет, а провалится сквозь него.
var _ball_drop: bool = false
const BALL_COLOR: Color = Color(1.0, 0.62, 0.8)
const BALL_GO: String = "Ты мячик! Скачи: держи пробел — выше, S — катиться. Друзья могут пнуть. Полминуты."   # i18n: таблица
const BALL_GO_TOUCH: String = "Ты мячик! Скачи: держи «прыжок» — выше, вниз — катиться. Друзья могут пнуть. Полминуты."   # i18n: таблица
## Форма героя в пакетах сети: мячик. Особого конца у него нет — срок вышел, и он котик.
const FORM_BALL: int = 9
## Мячик рисуется кругом такого радиуса, px; после отскока он сплющен столько секунд.
const BALL_R: float = 8.0
const BALL_SQUASH_TIME: float = 0.12


## Герой сейчас мячик.
func is_ball() -> bool:
	return ball_t > 0.0


## Выпить городское зелье из лапы: зелье потрачено, герой — мячик. Зовёт тот, кто считает героя.
func _drink_ball() -> void:
	if dead or editing or _drink_mix(PotionMix.BALL):
		return
	_spend_hand()
	ball_begin()
	_sfx_here("boing", -6.0, 1.3)
	_notify(BALL_GO_TOUCH if uses_touch() else BALL_GO, BALL_COLOR, IDs.I.CITY_POTION)


## Стать мячиком на seconds секунд. Птичка, мышка, улитка и герой с зельем края им не становятся.
## Коробка тела — котика: зелье может кончиться где угодно, тесно не будет.
func ball_begin(seconds: float = Balance.POTION_TIME) -> void:
	if seconds <= 0.0 or is_bird() or is_mouse() or is_snail() or land_formed():
		return
	if not is_ball():
		ball_turns += 1
	ball_t = seconds
	_soft_fall = false
	_ball_drop = false
	_ball_squash = 0.0
	_ball_roll = 0.0
	_ball_vy = vel.y
	climbing = false
	skiing = false
	_ski_air = false
	if gliding:
		_close_wings()
	queue_redraw()


## Срок вышел (или мячик кончился раньше: уснул, вошёл в дом, сел в гондолу) — сразу котик.
## Был в прыжке — котик сядет мягко.
func ball_over() -> void:
	if not is_ball():
		return
	ball_t = 0.0
	_soft_fall = not dead and not on_ground
	queue_redraw()
	if dead:
		return
	_sfx_here("place", -12.0, 0.8)
	_notify(POTION_OVER, BALL_COLOR, IDs.I.CITY_POTION)


## Сразу котик: погиб, ушёл в редактор карты, сценарий ставит героя заново.
func ball_reset() -> void:
	ball_t = 0.0
	_soft_fall = false
	_ball_drop = false
	_ball_squash = 0.0
	_ball_roll = 0.0
	queue_redraw()


## Кадр городского зелья. Срок ведёт тот, кто считает героя; владелец и марионетка только убавляют
## остаток для рисунка — конец придёт байтом формы. Кто героя не двигает (марионетка, прокси
## хоста), узнаёт об отскоке по скорости из сети.
func _ball_tick(dt: float) -> void:
	if not is_ball():
		return
	_ball_squash = maxf(0.0, _ball_squash - dt)
	if on_ground:
		_ball_roll = fposmod(_ball_roll + vel.x * float(facing) * dt / BALL_R, TAU)
	else:
		_ball_roll = lerp_angle(_ball_roll, 0.0, minf(1.0, dt * 6.0))
	if net_role == NetRole.PUPPET or net_role == NetRole.PROXY:
		_ball_echo()
	if net_role == NetRole.OWNER or net_role == NetRole.PUPPET:
		ball_t = maxf(0.05, ball_t - dt)
		return
	ball_t -= dt
	# Уснул, погиб, сел в гондолу, вошёл в дом — мячик кончился раньше срока. Остаток — чуть
	# больше нуля: ball_over зовут, пока герой ещё мячик.
	if ball_t <= 0.0 or dead or sleeping or riding >= 0 or net_ride or house != null or net_inside:
		ball_t = maxf(ball_t, 0.01)
		ball_over()


## Мячик товарища: падал — и вдруг летит вверх. Это отскок: «бойнг» и сплющивание здесь же —
## по сети их не шлют, скорость у марионетки из состояния, у прокси — из пакета ввода.
func _ball_echo() -> void:
	var gap: float = Balance.FALL_FREE_SPEED * 0.5
	if _ball_vy > gap and vel.y < -gap:
		ball_echoes += 1
		_ball_squash = BALL_SQUASH_TIME
		_sfx_self("boing", -14.0, 1.2)
	_ball_vy = vel.y


## Мячик отрывается от земли со скоростью up вверх: сплющился, «бойнг» — чем выше, тем ниже тон.
func _ball_up(up: float) -> void:
	vel.y = -up
	on_ground = false
	_coyote = 0.0
	_jump_buffer = 0.0
	_fall_from = INF
	ball_bounces += 1
	last_ball_up = up
	noise = maxf(noise, 20.0)
	var p: float = clampf(up / Balance.BALL_CAT_BOUNCE_MAX, 0.0, 1.0)
	_ball_squash = BALL_SQUASH_TIME
	_sfx_self("boing", -15.0 + 6.0 * p, lerpf(1.35, 0.9, p))


## Мячик сел на твёрдое со скоростью impact — пол, крышу, уступ: отскок вверх. Сам — с долей
## Balance.BALL_CAT_BOUNCE_K удара, но не ниже прыжка на месте; прыжок зажат — раскачка до
## BALL_CAT_BOUNCE_MAX. S — не отскакивает: мячик катится по земле.
func _ball_bounce(impact: float, jump_held: bool) -> void:
	if _key(KEY_S) or _key(KEY_DOWN) or _stun > 0.0:
		return
	var up: float = maxf(impact * Balance.BALL_CAT_BOUNCE_K, Balance.BALL_CAT_HOP)
	if jump_held:
		up = maxf(impact * Balance.BALL_CAT_PUMP_K, Balance.BALL_CAT_HOP * Balance.BALL_CAT_HELD_K)
	_ball_up(minf(up, Balance.BALL_CAT_BOUNCE_MAX))


## Мячик влетел боком в стену со стороны wall (−1 / 1): отлетает назад с долей BALL_CAT_WALL_K
## скорости; RUBBER_WALL_FLY секунд летит сам — руль к этой стене его не возвращает.
func _ball_wall(wall: int) -> void:
	vel.x = -float(wall) * absf(vel.x) * Balance.BALL_CAT_WALL_K
	facing = -wall
	_wall_fly = Balance.RUBBER_WALL_FLY
	_wall_dir = wall
	ball_walls += 1
	_ball_hit()


## Мячик ударился о стену или потолок и отлетел: сплющился, «бойнг».
func _ball_hit() -> void:
	_ball_squash = BALL_SQUASH_TIME
	_sfx_self("boing", -13.0, 1.2)


## Друг-мячик под курсором и не дальше лапы: курсор у его коробки, не дальше Balance.BALL_CAT_AIM;
## взмаху героя клиента (прокси на хосте) — с запасом на пинг: мячик скачет быстро.
func _hero_ball_aimed(mouse: Vector2) -> Player:
	var aim: float = Balance.BALL_CAT_AIM * (2.5 if net_role == NetRole.PROXY else 1.0)
	for h in Game.players:
		if h == self or not is_instance_valid(h) or not (h is Player):
			continue
		var p: Player = h as Player
		if not p.is_ball() or p.dead or p.indoors():
			continue
		if p.global_position.distance_to(global_position) > REACH:
			continue
		if Player.box_of(p).grow(aim).has_point(mouse):
			return p
	return null


## Взмах лапой по другу-мячику: летит от котика в сторону курсора и хоть немного вверх.
func _kick_hero_ball(h: Player, mouse: Vector2) -> void:
	slash_cd = 0.3
	ball_kicks_given += 1
	var dir: Vector2 = mouse - global_position
	if dir.length() < 6.0:
		dir = Vector2(float(facing), -1.0)   # курсор на самом котике — вперёд и вверх
	var d: Vector2 = dir.normalized()
	var up_k: float = Balance.BALL_CAT_KICK_UP
	if d.y > -up_k:
		var side: float = signf(d.x) if absf(d.x) > 0.01 else float(facing)
		d = Vector2(side * sqrt(1.0 - up_k * up_k), -up_k)
	h.ball_kick(d * Balance.BALL_CAT_KICK)
	_make_slash_fx(h.global_position)


## Друг пнул мячик со скоростью impulse. Пинок считает тот, кто считает мир: свой герой хоста и
## одиночной игры летит сразу; герою клиента прокси шлёт удар без оглушения — полетит он у
## владельца (net_on_hit). У клиента пинок только виден: считает хост.
func ball_kick(impulse: Vector2) -> void:
	if not is_ball() or dead or not Net.is_authority():
		return
	ball_kicks += 1
	if net_role == NetRole.PROXY:
		_feedback_kick(impulse)
	else:
		_ball_kicked(impulse)


## Пинок долетел: мячик летит со скоростью impulse. Не больно и без вспышки.
func _ball_kicked(impulse: Vector2) -> void:
	ball_flights += 1
	vel = impulse
	if absf(impulse.x) > 0.01:
		facing = 1 if impulse.x > 0.0 else -1
	on_ground = false
	_coyote = 0.0
	_fall_from = INF
	_ball_squash = BALL_SQUASH_TIME
	_sfx_here("boing", -6.0, 1.0)


## Рисунок мигает между мячиком и котиком: последние Balance.POTION_WARN секунд срока.
func ball_blinks() -> bool:
	return ball_t > 0.0 and ball_t <= Balance.POTION_WARN and fmod(ball_t, 0.3) < 0.15


# --- Лесное зелье Ёлочного леса (ADR-029 § 21, этап К3): выпил — и полминуты белка.
## Сколько секунд герой ещё белка; 0 — котик. Считает тот, кто считает героя; владельцу и
## марионеткам — байт формы, остаток для мигания они ведут сами.
var squirrel_t: float = 0.0
## Сколько раз герой становился белкой, хватался за ствол ели, вставал на её лапу и перепрыгивал
## с ели на другую ель (сценарии).
var squirrel_turns: int = 0
var squirrel_climbs: int = 0
var squirrel_branches: int = 0
var squirrel_leaps: int = 0
## Сколько мест с шишками и грибами белка заметила: за это зелье (слова в конце) и за всё время.
var squirrel_found: int = 0
var squirrel_found_all: int = 0
## Что белка замечает сейчас: растения с шишками и грибами в круге чутья, ближние — первыми.
var squirrel_seen: Array = []
## За ствол какой ели белка держится и на лапе какой стоит (null — ни за какую). Знает тот, кто
## двигает героя: свой герой, владелец; марионетка — по месту (squirrel_clings).
var _sq_trunk: Plant = null
var _sq_branch: Plant = null
## С какой ели белка прыгнула (null — прыжка с ели нет): встала на лапу или схватилась за ствол
## другой ели — прыжок с ветки на ветку засчитан (squirrel_leaps).
var _sq_from: Plant = null
## S на лапе ели: лапы с этой высоты ступней и выше белку не ловят, пока идёт _sq_drop_t.
var _sq_drop_y: float = INF
var _sq_drop_t: float = 0.0
var _sq_sense_t: float = 0.0
## Места, уже замеченные за это зелье: номер растения → true.
var _sq_known: Dictionary = {}
## Метки того, что заметила белка: свой узел поверх тумана и построек (_draw_squirrel_marks).
var _sq_marks: Node2D = null
const SQUIRREL_COLOR: Color = Color(0.86, 0.52, 0.26)
const SQUIRREL_GO: String = "Ты белка! «Вверх» у ёлки — полезешь по стволу; стой на лапах ели и прыгай с ветки на ветку. Шишки и грибы видно издалека. Полминуты."   # i18n: таблица
const SQUIRREL_FOUND: String = "Белка заметила шишки и грибы — мест: %d."   # i18n: таблица
## Форма героя в пакетах сети: белка. Особого конца у неё нет — срок вышел, и она котик. Формы 10 и
## 11 оставлены ящерице-песчанке Костяного края (З2, #1283; очередь в эпике #1516).
const FORM_SQUIRREL: int = 12
## Что белка замечает издалека: вид растения → его плод (значок метки).
const SQUIRREL_FOOD: Dictionary = {"spruce": IDs.I.SEED_SPRUCE, "boletus": IDs.I.MUSHROOM, "mushroom": IDs.I.MUSHROOM}
## Дальше этого по горизонтали от середины тела лапы ели белку не ловят, px: шире самого
## широкого яруса (PixelFlora.FIR_SHAPES — 34 px).
const SQUIRREL_TREE_REACH: float = 40.0
## S на лапе ели: столько секунд лапы с той же высоты и выше не ловят — белка проваливается на
## ярус ниже (ярусы — через 15–17 px).
const SQUIRREL_DROP_TIME: float = 0.25


## Герой сейчас белка.
func is_squirrel() -> bool:
	return squirrel_t > 0.0


## Выпить лесное зелье из лапы: зелье потрачено, герой — белка. Зовёт тот, кто считает героя.
func _drink_squirrel() -> void:
	if dead or editing or _drink_mix(PotionMix.SQUIRREL):
		return
	_spend_hand()
	squirrel_begin()
	_sfx_here("pickup", -6.0, 1.4)
	_notify(SQUIRREL_GO, SQUIRREL_COLOR, IDs.I.FOREST_POTION)


## Стать белкой на seconds секунд. Птичка, мышка, улитка, мячик и герой с другим зельем края ею не
## становятся. Замечать шишки и грибы — сразу.
func squirrel_begin(seconds: float = Balance.POTION_TIME) -> void:
	if seconds <= 0.0 or is_shaped() or (land_formed() and not is_squirrel()):
		return
	if not is_squirrel():
		squirrel_turns += 1
		squirrel_found = 0
		_sq_known.clear()
	squirrel_t = seconds
	_sq_sense_t = 0.0
	_soft_fall = false
	queue_redraw()


## Срок вышел (или белка кончилась раньше: уснула, вошла в дом, села в гондолу) — сразу котик.
## Была на ели — на стволе или на лапе — котик сядет мягко. Сколько мест с шишками и грибами
## заметила — словами.
func squirrel_over() -> void:
	if not is_squirrel():
		return
	var high: bool = not on_ground or _fir_branch_under() != null
	squirrel_t = 0.0
	_soft_fall = not dead and high
	_squirrel_let_go()
	queue_redraw()
	if dead:
		return
	_sfx_here("place", -12.0, 0.8)
	_notify(POTION_OVER, SQUIRREL_COLOR, IDs.I.FOREST_POTION)
	if squirrel_found > 0:
		_notify(Tr.pack(SQUIRREL_FOUND, [squirrel_found]), SQUIRREL_COLOR, IDs.I.FOREST_POTION)


## Сразу котик: погиб, ушёл в редактор карты, сценарий ставит героя заново.
func squirrel_reset() -> void:
	squirrel_t = 0.0
	_soft_fall = false
	_squirrel_let_go()
	queue_redraw()


## Белка ни за что больше не держится и ничего не замечает.
func _squirrel_let_go() -> void:
	_sq_trunk = null
	_sq_branch = null
	_sq_from = null
	_sq_drop_t = 0.0
	squirrel_seen.clear()
	if _sq_marks != null:
		_sq_marks.visible = false


## Кадр лесного зелья. Шишки и грибы замечает каждый процесс, кроме марионеток: метки — своему
## герою, счёт — тому, кто скажет его в конце (хост — и герою клиента). Срок ведёт тот, кто считает
## героя; владелец и марионетка только убавляют остаток для рисунка — конец придёт байтом формы.
func _squirrel_tick(dt: float) -> void:
	if not is_squirrel():
		return
	_sq_drop_t = maxf(0.0, _sq_drop_t - dt)
	if net_role != NetRole.PUPPET:
		_sq_sense_t -= dt
		if _sq_sense_t <= 0.0:
			_sq_sense_t = Balance.SQUIRREL_SENSE_PERIOD
			_squirrel_sense()
	if _net_view():
		_squirrel_marks_show()
	if net_role == NetRole.OWNER or net_role == NetRole.PUPPET:
		squirrel_t = maxf(0.05, squirrel_t - dt)
		return
	squirrel_t -= dt
	# Уснула, погибла, села в гондолу, вошла в дом — белка кончилась раньше срока. Остаток — чуть
	# больше нуля: squirrel_over зовут, пока герой ещё белка.
	if squirrel_t <= 0.0 or dead or sleeping or riding >= 0 or net_ride or house != null or net_inside:
		squirrel_t = maxf(squirrel_t, 0.01)
		squirrel_over()


## Рисунок мигает между белкой и котиком: последние Balance.POTION_WARN секунд срока.
func squirrel_blinks() -> bool:
	return squirrel_t > 0.0 and squirrel_t <= Balance.POTION_WARN and fmod(squirrel_t, 0.3) < 0.15


## Ель, за ствол которой белка может схватиться: середина тела не дальше grip px от ствола,
## ступни — между корнями и макушкой (Plant.climb_top). Из нескольких — ближняя.
func _fir_trunk_at(grip: float) -> Plant:
	var feet: float = global_position.y + body.y * 0.5
	var best: Plant = null
	var best_d: float = grip
	for q in World.plants:
		if not is_instance_valid(q):
			continue
		var tree: Plant = q
		var d: float = absf(tree.global_position.x - global_position.x)
		if d > best_d or not tree.climbable():
			continue
		var root: float = tree.global_position.y
		if feet > root + 1.0 or feet < root + tree.climb_top() - 2.0:
			continue
		best = tree
		best_d = d
	return best


## Лапа ели прямо под ступнями (не дальше пикселя): белка на ней стоит. Считается по месту — так
## её видит и хост, который героя клиента не двигает.
func _fir_branch_under() -> Plant:
	var feet: float = global_position.y + body.y * 0.5
	for q in World.plants:
		if not is_instance_valid(q):
			continue
		var tree: Plant = q
		var dx: float = absf(tree.global_position.x - global_position.x)
		if dx > SQUIRREL_TREE_REACH or not tree.climbable():
			continue
		for tier in tree.fir_tiers():
			if absf(tree.global_position.y + float(tier[0]) - feet) <= 1.0 and dx <= float(tier[1]) - 2.0:
				return tree
	return null


## Белка держится за ствол ели. Свой герой и владелец знают это сами, марионетка и прокси хоста —
## по месту: не на земле, у самого ствола.
func squirrel_clings() -> bool:
	if not is_squirrel():
		return false
	if net_role == NetRole.LOCAL or net_role == NetRole.OWNER:
		return _sq_trunk != null
	return not on_ground and _fir_trunk_at(3.0) != null


## Белка у ствола ели (ADR-029 § 21), как котик у лианы (_liana_grab): «вверх» или «вниз» —
## схватиться и лезть, ничего — держаться, пробел — прыжок со ствола (вбок — куда зажато), «вбок»
## без «вверх» и «вниз» — отпустить: шаг на лапу ели или вниз. У земли «вверх» со «вбок» на бегу —
## прыжок мимо ствола, а не «лезть». true — держится.
func _squirrel_trunk(space_fresh: bool) -> bool:
	if _stun > 0.0 or gliding or in_water():
		_sq_trunk = null
		return false
	var tree: Plant = _sq_trunk
	if tree != null and (not is_instance_valid(tree) or not tree.climbable()
			or absf(tree.global_position.x - global_position.x) > Balance.SQUIRREL_GRIP):
		tree = null
		_sq_trunk = null
	if tree == null:
		tree = _fir_trunk_at(Balance.SQUIRREL_GRIP)
	if tree == null:
		return false
	var up: bool = _key(KEY_W) or _key(KEY_UP)
	var down: bool = _key(KEY_S) or _key(KEY_DOWN)
	if _sq_trunk != null and space_fresh:
		# Прыжок со ствола: вверх, а вбок — куда зажато (на соседнюю ель).
		var side: float = (1.0 if _key(KEY_D) or _key(KEY_RIGHT) else 0.0) - (1.0 if _key(KEY_A) or _key(KEY_LEFT) else 0.0)
		_sq_trunk = null
		_sq_from = tree
		vel = Vector2(side * SPEED, JUMP_VELOCITY * WorldPack.jump() * Balance.SQUIRREL_JUMP_K)
		if side != 0.0:
			facing = 1 if side > 0.0 else -1
		_coyote = 0.0
		_jump_buffer = 0.0
		noise = maxf(noise, 20.0)
		return false
	var passing: bool = up and not down and _sq_trunk == null and _side_key() and _ground_near()
	# S на лапе у самого ствола — спрыгнуть ниже (_sq_drop_t), а не схватиться за ствол.
	if _sq_trunk == null and (up or down) and not passing and not (down and (on_ground or _sq_drop_t > 0.0)):
		_sq_trunk = tree
		squirrel_climbs += 1
		_squirrel_on_tree(tree)
	if _sq_trunk != null and on_ground and down:
		_sq_trunk = null   # спустилась до корней
	elif _sq_trunk != null and not up and not down and _side_key():
		_sq_trunk = null   # отпустила ствол
	return _sq_trunk != null


## Белка лезет по стволу: «вверх» — SQUIRREL_CLIMB px/с к макушке, «вниз» — к корням, ничего —
## держится; выше Plant.climb_top не залезть. Тянется к самому стволу.
func _squirrel_climb(dt: float) -> void:
	var up: bool = _key(KEY_W) or _key(KEY_UP)
	var down: bool = _key(KEY_S) or _key(KEY_DOWN)
	vel.y = -Balance.SQUIRREL_CLIMB if up else (Balance.SQUIRREL_CLIMB if down else 0.0)
	var feet: float = global_position.y + body.y * 0.5
	var top: float = _sq_trunk.global_position.y + _sq_trunk.climb_top()
	if vel.y < 0.0 and dt > 0.0 and feet + vel.y * dt < top:
		vel.y = minf(0.0, (top - feet) / dt)
	var off: float = _sq_trunk.global_position.x - global_position.x
	vel.x = clampf(off / dt, -LIANA_PULL, LIANA_PULL) if dt > 0.0 and absf(off) > 0.05 else 0.0


## Белка встала на лапу ели tree или схватилась за её ствол: прыгнула с другой ели — это прыжок с
## ветки на ветку.
func _squirrel_on_tree(tree: Plant) -> void:
	if _sq_from != null and _sq_from != tree:
		squirrel_leaps += 1
	_sq_from = null


## Лапы ели держат белку (ADR-029 § 21), как уступ дома котика (World.ledge_land): ступни за ход
## прошли сверху через низ яруса — белка встаёт на него. Снизу сквозь лапы проходят; S на лапе —
## спрыгнуть ниже (_sq_drop_y). Клетки мира важнее: на лапе стоит блок — встать некуда.
func _squirrel_branch(pos: Vector2, motion: Vector2, res: Dictionary) -> Dictionary:
	var was: Plant = _sq_branch
	_sq_branch = null
	if motion.y < 0.0:
		return res
	var half: Vector2 = body * 0.5
	var p: Vector2 = res["position"]
	var feet_from: float = pos.y + half.y
	var feet_to: float = p.y + half.y
	if feet_to < feet_from - 0.001:
		return res   # клетки подняли героя (шаг на горку): лапы ели ни при чём
	var best_y: float = INF
	var best: Plant = null
	for q in World.plants:
		if not is_instance_valid(q):
			continue
		var tree: Plant = q
		var dx: float = absf(p.x - tree.global_position.x)
		if dx > SQUIRREL_TREE_REACH or not tree.climbable():
			continue
		for tier in tree.fir_tiers():
			var y: float = tree.global_position.y + float(tier[0])
			if y >= best_y or y > feet_to + 0.01 or feet_from > y + World.LEDGE_GRIP:
				continue   # лапа ниже найденной, до неё не долетели или она над головой
			if dx > float(tier[1]) - 2.0 or (_sq_drop_t > 0.0 and y <= _sq_drop_y + 0.5):
				continue   # мимо лапы или с неё спрыгнули
			best_y = y
			best = tree
	if best == null:
		return res
	var stand: Vector2 = Vector2(p.x, best_y - half.y - 0.01)
	if absf(stand.y - p.y) > 0.001 and World.rect_solid_hero(Rect2(stand - half, body)):
		return res
	res["position"] = stand
	res["hit_y"] = true
	res["on_ground"] = true
	_sq_branch = best
	if was != best:
		squirrel_branches += 1
		_squirrel_on_tree(best)
	return res


## Шишки на елях и грибы — боровики и грибочки у гигантского гриба — в круге
## Balance.SQUIRREL_SENSE_RADIUS клеток: белка видит их издалека, дальше края экрана. Новое за это
## зелье место — в счёт и с искорками. Возвращает, сколько мест новых.
func _squirrel_sense() -> int:
	squirrel_seen.clear()
	if indoors():
		return 0
	var reach: float = float(Balance.SQUIRREL_SENSE_RADIUS * World.TILE)
	var rows: Array = []
	var fresh: int = 0
	for q in World.plants:
		if not is_instance_valid(q):
			continue
		var plant: Plant = q
		if not plant.alive or not SQUIRREL_FOOD.has(plant.kind) or not plant.grown() or Game.flora_at(plant.index) <= 0:
			continue
		var d: float = plant.global_position.distance_to(global_position)
		if d > reach:
			continue
		rows.append([d, plant])
		if not _sq_known.has(plant.index):
			_sq_known[plant.index] = true
			fresh += 1
			if _net_view() and fresh <= 4:
				_chip_self(World.world_to_cell(squirrel_mark_at(plant)), SQUIRREL_COLOR)
	rows.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	for row in rows:
		squirrel_seen.append(row[1])
	squirrel_found += fresh
	squirrel_found_all += fresh
	if fresh > 0 and _net_view():
		_sfx_self("pickup", -14.0, 1.8)
	return fresh


## Где метка белки над растением plant: над макушкой ели, над шляпками боровиков, у ножки
## гигантского гриба — там растут грибочки.
func squirrel_mark_at(plant: Plant) -> Vector2:
	if plant.kind == "mushroom":
		return plant.global_position + Vector2(0.0, -26.0)
	return Vector2(plant.global_position.x, plant.hit_rect().position.y - 8.0)


## Что рисуют метки белки при этом кадре view (мировые px): [[точка, значок, в кадре ли], …].
## Замеченное в кадре — значок над местом; за краем — одна стрелка к ближнему месту с шишками и
## одна к ближнему с грибами.
func squirrel_mark_plan(view: Rect2) -> Array:
	var out: Array = []
	var far: Dictionary = {}
	for q in squirrel_seen:
		if not is_instance_valid(q):
			continue
		var plant: Plant = q
		var id: int = int(SQUIRREL_FOOD.get(plant.kind, 0))
		var at: Vector2 = squirrel_mark_at(plant)
		if view.has_point(at):
			out.append([at, id, true])
		elif not far.has(id):
			far[id] = true
			out.append([at, id, false])
	return out


## Метки белки видны своему герою: узел поверх тумана и построек, в мировых px.
func _squirrel_marks_show() -> void:
	if _sq_marks == null:
		_sq_marks = Node2D.new()
		_sq_marks.name = "SquirrelMarks"
		_sq_marks.top_level = true
		_sq_marks.z_as_relative = false
		_sq_marks.z_index = 41
		_sq_marks.draw.connect(_draw_squirrel_marks)
		add_child(_sq_marks)
	_sq_marks.visible = not _indoor_hidden and not squirrel_seen.is_empty()
	if _sq_marks.visible:
		_sq_marks.queue_redraw()


## Метки: над тем, что белка заметила в кадре, покачивается значок плода; за краем экрана — стрелка
## у края к ближнему месту с шишками и к ближнему с грибами, рядом со стрелкой — значок.
func _draw_squirrel_marks() -> void:
	if (not is_squirrel() and mix_head != PotionMix.SQUIRREL) or not PixelCanvas.can_draw():
		return
	var xf: Transform2D = get_viewport().get_canvas_transform()
	var zoom: float = maxf(xf.get_scale().x, 0.01)
	var inner: Rect2 = (xf.affine_inverse() * get_viewport().get_visible_rect()).grow(-22.0 / zoom)
	var bob: float = roundf(sin(Game.game_time * 4.0) * 1.5)
	for mark in squirrel_mark_plan(inner):
		if bool(mark[2]):
			_squirrel_icon(Vector2(mark[0]) + Vector2(0.0, bob), int(mark[1]), 12.0)
		else:
			_squirrel_arrow(Vector2(mark[0]), int(mark[1]), inner, zoom)


## Значок плода id на тёмном кружке с каймой цвета белки: середина — at, сторона значка — s px мира.
func _squirrel_icon(at: Vector2, id: int, s: float) -> void:
	_sq_marks.draw_circle(at, s * 0.64, Color(0.12, 0.08, 0.1, 0.72))
	_sq_marks.draw_arc(at, s * 0.64, 0.0, TAU, 18, SQUIRREL_COLOR, maxf(1.0, s / 12.0))
	var tex: Texture2D = DB.item_texture(id)
	if tex != null:
		_sq_marks.draw_texture_rect(tex, Rect2(at - Vector2(s, s) * 0.5, Vector2(s, s)), false)


## Стрелка у края кадра inner к точке мира to: треугольник цвета белки, за ним — значок плода id.
## Размеры — в px экрана (делим на зум): при любом зуме стрелка одна и та же.
func _squirrel_arrow(to: Vector2, id: int, inner: Rect2, zoom: float) -> void:
	var mid: Vector2 = inner.get_center()
	var dir: Vector2 = (to - mid).normalized()
	if dir == Vector2.ZERO:
		return
	var tx: float = INF
	if absf(dir.x) > 0.001:
		tx = ((inner.end.x if dir.x > 0.0 else inner.position.x) - mid.x) / dir.x
	var ty: float = INF
	if absf(dir.y) > 0.001:
		ty = ((inner.end.y if dir.y > 0.0 else inner.position.y) - mid.y) / dir.y
	var edge: Vector2 = mid + dir * minf(tx, ty)
	var u: float = 1.0 / zoom
	_sq_marks.draw_colored_polygon(PackedVector2Array([edge + dir * 10.0 * u, edge + dir.rotated(2.4) * 9.0 * u,
			edge + dir.rotated(-2.4) * 9.0 * u]), SQUIRREL_COLOR)
	_squirrel_icon(edge - dir * 14.0 * u, id, 20.0 * u)


# --- Песчаное зелье Костяного края (ADR-029 § 22, этап К3): выпил — и полминуты ящерица-песчанка.
## Сколько секунд герой ещё ящерица по зелью; 0 — срок вышел. Считает тот, кто считает героя;
## владельцу и марионеткам — байт формы, остаток для мигания они ведут сами.
var lizard_t: float = 0.0
## Срок вышел, а герой в песке: он остаётся ящерицей без срока, пока не выберется, — котик в песке
## застрял бы. Пока он в песке, плывёт как плыл, а без нажатий сам ползёт вверх. Ловушки нет.
var lizard_sanded: bool = false
## Сколько раз герой становился ящерицей и сколько раз нырял в песок (сценарии).
var lizard_turns: int = 0
var lizard_dives: int = 0
## Сколько клеток с окаменелостями ящерица почуяла: за это зелье (слова в конце) и за всё время.
var lizard_found: int = 0
var lizard_found_all: int = 0
var _lz_sense_t: float = 0.0
## Ящерица плывёт в песке своим ходом (_sand_swim). Знает тот, кто двигает героя; хосту и
## марионеткам хватает места (in_sand).
var _lz_in: bool = false
const LIZARD_COLOR: Color = Color(0.89, 0.72, 0.4)
const LIZARD_GO: String = "Ты ящерица-песчанка! «Вниз» на песке — нырнёшь и поплывёшь сквозь песок и песчаник. Кости в породе видно издалека. Полминуты."   # i18n: таблица
const LIZARD_SANDED: String = "Зелье кончилось в песке — выбирайся! Пока ты в песке, ты ящерица."   # i18n: таблица
const LIZARD_FOUND: String = "Ящерица почуяла кости — клеток с окаменелостями на карте: %d."   # i18n: таблица
## Форма героя в пакетах сети: FORM_LIZARD — ящерица по зелью, FORM_SANDED — без срока, в песке.
const FORM_LIZARD: int = 10
const FORM_SANDED: int = 11


## Герой сейчас ящерица: по зелью или потому, что срок вышел в песке.
func is_lizard() -> bool:
	return lizard_t > 0.0 or lizard_sanded


## Тело задевает песок или песчаник (стоять на песке — не задевать).
func body_in_sand() -> bool:
	return World.rect_in_sand(Rect2(global_position - body * 0.5, body))


## Ящерица в песке: плывёт, падения нет.
func in_sand() -> bool:
	return is_lizard() and body_in_sand()


## Макушка в песке: ящерица нырнула с головой.
func head_in_sand() -> bool:
	return World.is_sand_cell(World.world_to_cell(global_position + Vector2(0.0, -body.y * 0.4)))


## Выпить песчаное зелье из лапы: зелье потрачено, герой — ящерица. Зовёт тот, кто считает героя.
func _drink_lizard() -> void:
	if dead or editing or _drink_mix(PotionMix.TREX):
		return
	_spend_hand()
	lizard_begin()
	_sfx_here("mine", -6.0, 1.3)
	_notify(LIZARD_GO, LIZARD_COLOR, IDs.I.SAND_POTION)


## Стать ящерицей на seconds секунд. Птичка, мышка, улитка, мячик и герой с другим зельем края ею не
## становятся. Чуять кости — сразу.
func lizard_begin(seconds: float = Balance.POTION_TIME) -> void:
	if seconds <= 0.0 or is_shaped() or (land_formed() and not is_lizard()):
		return
	if not is_lizard():
		lizard_turns += 1
		lizard_found = 0
	lizard_t = seconds
	lizard_sanded = false
	_lz_sense_t = 0.0
	queue_redraw()


## Срок вышел (или ящерица кончилась раньше: уснула, вошла в дом, села в гондолу). В песке —
## выбираться ящерицей, на воздухе — сразу котик.
func lizard_over() -> void:
	if not is_lizard():
		return
	lizard_t = 0.0
	lizard_sanded = not dead and body_in_sand() and not indoors()
	queue_redraw()
	if dead:
		return
	if lizard_sanded:
		_notify(LIZARD_SANDED, LIZARD_COLOR, IDs.I.SAND_POTION)
	else:
		_lizard_out()


## Ящерица стала котиком на воздухе: слова о конце зелья и о том, сколько костей почуяла.
func _lizard_out() -> void:
	_lz_in = false
	_sfx_here("place", -12.0, 0.8)
	_notify(POTION_OVER, LIZARD_COLOR, IDs.I.SAND_POTION)
	if lizard_found > 0:
		_notify(Tr.pack(LIZARD_FOUND, [lizard_found]), LIZARD_COLOR, IDs.I.SAND_POTION)


## Сразу котик: погиб, ушёл в редактор карты, сценарий ставит героя заново.
func lizard_reset() -> void:
	lizard_t = 0.0
	lizard_sanded = false
	_lz_in = false
	queue_redraw()


## Кадр песчаного зелья. Кости у любого героя-ящерицы чует любой процесс — туман у всех общий, как у
## крота. Срок ведёт тот, кто считает героя; владелец и марионетка только убавляют остаток для
## рисунка — конец придёт байтом формы. Без срока ящерица ждёт воздуха: выбралась из песка — котик.
func _lizard_tick(dt: float) -> void:
	if not is_lizard():
		return
	_lz_sense_t -= dt
	if _lz_sense_t <= 0.0:
		_lz_sense_t = Balance.LIZARD_SENSE_PERIOD
		_lizard_sense()
	if net_role == NetRole.OWNER or net_role == NetRole.PUPPET:
		if lizard_t > 0.0:
			lizard_t = maxf(0.05, lizard_t - dt)
		return
	if lizard_sanded:
		if dead or not body_in_sand():
			lizard_sanded = false
			queue_redraw()
			if not dead:
				_lizard_out()
		return
	lizard_t -= dt
	# Уснула, погибла, села в гондолу, вошла в дом — ящерица кончилась раньше срока. Остаток — чуть
	# больше нуля: lizard_over зовут, пока герой ещё ящерица.
	if lizard_t <= 0.0 or dead or sleeping or riding >= 0 or net_ride or house != null or net_inside:
		lizard_t = maxf(lizard_t, 0.01)
		lizard_over()


## Неразведанные окаменелые кости (FOSSIL) в круге Balance.LIZARD_SENSE_RADIUS проступают в тумане.
## Песок и камень не открывает. Возвращает, сколько клеток открылось.
func _lizard_sense() -> int:
	if World.explored.is_empty() or indoors():
		return 0
	var c: Vector2i = World.world_to_cell(global_position)
	var r: int = Balance.LIZARD_SENSE_RADIUS
	var rr: int = r * r + r
	var cells: Array = []
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if dx * dx + dy * dy > rr:
				continue
			var cc: Vector2i = c + Vector2i(dx, dy)
			if World.get_tile_v(cc) == IDs.T.FOSSIL and not World.is_explored(cc):
				cells.append(cc)
	var n: int = World.reveal_cells(cells)
	if n <= 0:
		return 0
	lizard_found += n
	lizard_found_all += n
	if _net_view():
		_sfx_self("pickup", -14.0, 1.2)
	for k in mini(n, 4):
		_chip_self(cells[k], LIZARD_COLOR)   # песчинки над первыми найденными костями
	return n


## Рисунок мигает между ящерицей и котиком: последние Balance.POTION_WARN секунд срока.
func lizard_blinks() -> bool:
	return lizard_t > 0.0 and lizard_t <= Balance.POTION_WARN and fmod(lizard_t, 0.3) < 0.15


## Ящерица ныряет в песок или уже в нём: тело задевает песок, «вниз» стоя на песке или шаг в
## песчаную стену (и низкий бугор — ящерица его не перепрыгивает, а проплывает).
func _lizard_burrow(move_dir: float) -> bool:
	if body_in_sand():
		return true
	if _stun > 0.0:
		return false
	var feet: float = global_position.y + body.y * 0.5
	if on_ground and (_key(KEY_S) or _key(KEY_DOWN)) \
			and World.is_sand_cell(World.world_to_cell(Vector2(global_position.x, feet + 2.0))):
		return true
	if absf(move_dir) > 0.01:
		var side: float = global_position.x + signf(move_dir) * (body.x * 0.5 + 1.0)
		return World.is_sand_cell(World.world_to_cell(Vector2(side, feet - 4.0)))
	return false


## Ящерица в песке плывёт во все стороны: вбок — A/D, «вверх» — W или прыжок, «вниз» — S; без
## нажатий стоит, где была (срок вышел — сама ползёт вверх). Голова над песком — новый прыжок
## выносит на поверхность. Песок и песчаник ей не стена; камень, земля и постройки — стена.
func _sand_swim(dt: float, move_dir: float, up_held: bool, jump_fresh: bool) -> void:
	if not _lz_in:
		_lz_in = true
		lizard_dives += 1
		_sfx_self("mine", -12.0, 1.5)
	var calm: bool = _stun > 0.0
	var down: bool = not calm and (_key(KEY_S) or _key(KEY_DOWN))
	var up: bool = not calm and up_held
	var speed: float = SPEED * Balance.LIZARD_SAND_K
	var target: Vector2 = Vector2(move_dir * speed, 0.0)
	if up and not down:
		target.y = -speed
	elif down and not up:
		target.y = speed
	elif lizard_sanded:
		target.y = -speed * 0.6
	vel = vel.move_toward(target, ACCEL * dt)
	if jump_fresh and not calm and not down and not head_in_sand():
		vel.y = JUMP_VELOCITY * 0.85   # голова над песком — выскочить наверх
	if absf(move_dir) > 0.01:
		facing = 1 if move_dir > 0.0 else -1
	var res: Dictionary = World.move_lizard(global_position, vel * dt, body)
	global_position = res["position"]
	if res["hit_x"]:
		vel.x = 0.0
	if res["hit_y"]:
		vel.y = 0.0
	on_ground = false
	climbing = false
	_coyote = 0.0
	_jump_buffer = 0.0
	in_hole = false


# --- Розыгрыш: склянка зелья (ADR-029 § 19, этап К4) ------------------------------------
## Сколько раз этого героя облили зельем из склянки (сценарии).
var pranks_got: int = 0
## Заколдован: превращён брызгами склянки. Чары держатся Balance.PRANK_TIME секунд или пока он не
## съест «Расколдунчик» (§ 24). Владельцу и марионеткам это идёт битом NetCodec.FORM_SHORT байта
## формы — их плашка и мигание считают тот же срок.
var prank_short: bool = false
## Кем становится облитый зельем края — словом для строки «ты …» (переводит получатель).
# i18n: таблица
const PRANK_FORMS: Dictionary = {IDs.I.MOUSE_POTION: "мышка", IDs.I.FIRE_POTION: "саламандра",
		IDs.I.ICE_POTION: "пингвин", IDs.I.MOUNTAIN_POTION: "крот", IDs.I.MUSHROOM_POTION: "улитка",
		IDs.I.CITY_POTION: "мячик", IDs.I.FOREST_POTION: "белка", IDs.I.SAND_POTION: "ящерица"}
const PRANK_GOT: String = "Розыгрыш от {nick}: брызги зелья — и ты {form}!"   # i18n: таблица
const PRANK_GOT_ANON: String = "Розыгрыш: брызги зелья — и ты {form}!"   # i18n: таблица
const PRANK_MIX: String = "Розыгрыш от {nick}: зелья смешались — ты {form}! {gift}"   # i18n: таблица


## Брызги склянки с зельем potion задели героя: он заколдован — превращён, пока не съест
## «Расколдунчик» или не выйдет срок (Balance.PRANK_TIME), — и слышит, кто его разыграл (by — кто
## бросил). Уже превращённому второе зелье достаётся наполовину: телу или голове (mix_in). Зовёт
## тот, кто считает мир (склянка у хоста). Птичку, спящего, едущего и героя в гостях брызги не
## берут. Возвращает, превратился ли.
func splashed(potion: int, by: Node2D) -> bool:
	if dead or sleeping or editing or indoors() or is_bird() or riding >= 0 or net_ride:
		return false
	var kind: int = PotionMix.kind_of(potion)
	if kind == 0:
		return false
	var fresh: bool = not cursed()
	if transformed():
		if not mix_in(kind, Balance.PRANK_TIME):
			return false
	else:
		_become(kind, Balance.PRANK_TIME)
	prank_short = true
	pranks_got += 1
	var who: String = String(by.get("nick")) if by != null and is_instance_valid(by) else ""
	var line: String = ""
	if mix_head != 0:
		line = Tr.pack(PRANK_MIX if who != "" else MIX_GO, _mix_words({"nick": who}))
		_mix_sound()
	else:
		var form: String = Tr.word(String(PRANK_FORMS.get(potion, "")))
		line = Tr.pack(PRANK_GOT if who != "" else PRANK_GOT_ANON, {"nick": who, "form": form})
	_notify(line, DB.item_color(potion), Brew.flask_of(potion))
	if fresh or cure_item == 0:
		_pick_cure()
		_notify(Tr.pack(CURE_HOW, {"what": Tr.word(DB.item_name(cure_item), true), "n": Balance.CURE_PARTS,
				"s": int(Balance.PRANK_TIME)}), CURE_COLOR, IDs.I.CURE_CANDY)
	return true


## Превращение кончилось (или стало «без срока» — мышка в тесноте): чар и головы смеси больше нет.
func _prank_tick(dt: float = 0.0) -> void:
	if form_left() <= 0.0:
		prank_short = false
		if mix_head == PotionMix.ICE:
			air = max_air()   # голова пингвина ушла под водой — воздух котику полный, как у пингвина
		_set_head(0)
		return
	# Герою клиента — из чего его «Расколдунчик»: повтор — для вошедшего в игру уже заколдованным.
	if prank_short and net_role == NetRole.PROXY and cure_item != 0:
		_cure_say_t -= dt
		if _cure_say_t <= 0.0:
			_cure_say_t = Balance.CURE_SAY_GAP
			Net.send_on(2, NetCodec.Msg.EVENT, NetCodec.encode_album(global_position, NetCodec.ALBUM_CURE,
					PotionMix.CURES.find(cure_item)), peer_id)


# --- Смесь зелий и «Расколдунчик» (ADR-029 § 24) ----------------------------------------
## Голова смеси — вид второго зелья (PotionMix, 1…8), 0 — превращение обычное. Тело — то
## превращение, чей срок идёт; голова кончается вместе с ним.
var mix_head: int = 0
## Какой исход смеси взять (номер в PotionMix.ways) вместо случайного: −1 — случайный (сценарии).
var mix_pick: int = -1
## Сколько раз зелья смешались и сколько раз герой расколдовался сам (сценарии).
var mixes: int = 0
var cures: int = 0
## Из чего заколдованному делать «Расколдунчик» (одно из PotionMix.CURES). Верно, пока cursed().
var cure_item: int = 0
var _cure_say_t: float = 0.0
const CURE_COLOR: Color = Color(1.0, 0.72, 0.88)
const MIX_GO: String = "Зелья смешались — ты {form}! {gift}"   # i18n: таблица
const MIX_SAME: String = "Это зелье на тебе уже есть. Возьми другое — смешаются!"   # i18n: таблица
const MIX_TIGHT: String = "Здесь зелья не смешать: выберись на простор."   # i18n: таблица
const CURE_HOW: String = "Чтобы расколдоваться, сделай в рюкзаке «Расколдунчик» и съешь. Нужно: {what} ×{n}. Само пройдёт через {s} с"   # i18n: таблица
const CURE_DONE: String = "Ням! Чары рассеялись!"   # i18n: таблица
const CURE_LAVA: String = "Сначала выберись из лавы: котику в ней горячо!"   # i18n: таблица


## Заколдован склянкой: расколдует «Расколдунчик».
func cursed() -> bool:
	return prank_short


## Чьё тело сейчас у героя (PotionMix; и «без срока»), 0 — котик или птичка.
func body_kind() -> int:
	if is_mouse():
		return PotionMix.MOUSE
	if is_salamander():
		return PotionMix.FIRE
	if is_penguin():
		return PotionMix.ICE
	if is_mole():
		return PotionMix.MOLE
	if is_snail():
		return PotionMix.SNAIL
	if is_ball():
		return PotionMix.BALL
	if is_squirrel():
		return PotionMix.SQUIRREL
	return PotionMix.TREX if is_lizard() else 0


## Сколько секунд превращению осталось (0 — не превращён или без срока).
func form_left() -> float:
	return maxf(maxf(maxf(mouse_t, salamander_t), maxf(penguin_t, mole_t)),
			maxf(maxf(snail_t, ball_t), maxf(squirrel_t, lizard_t)))


## Тому же превращению — другой срок (кукла жителя, NpcSpell): ничего не начинается заново.
func set_form_left(seconds: float) -> void:
	match body_kind():
		PotionMix.MOUSE:
			mouse_t = seconds
		PotionMix.FIRE:
			salamander_t = seconds
		PotionMix.ICE:
			penguin_t = seconds
		PotionMix.MOLE:
			mole_t = seconds
		PotionMix.SNAIL:
			snail_t = seconds
		PotionMix.BALL:
			ball_t = seconds
		PotionMix.SQUIRREL:
			squirrel_t = seconds
		PotionMix.TREX:
			lizard_t = seconds


## Лава не жжётся, и в ней плывут: саламандра или её голова.
func lavaproof() -> bool:
	return is_salamander() or mix_head == PotionMix.FIRE


## Под водой воздух не кончается, плывёт быстро: пингвин или его голова.
func dives_free() -> bool:
	return is_penguin() or mix_head == PotionMix.ICE


func _become(kind: int, seconds: float) -> void:
	match kind:
		PotionMix.MOUSE:
			mouse_begin(seconds)
		PotionMix.FIRE:
			salamander_begin(seconds)
		PotionMix.ICE:
			penguin_begin(seconds)
		PotionMix.MOLE:
			mole_begin(seconds)
		PotionMix.SNAIL:
			snail_begin(seconds)
		PotionMix.BALL:
			ball_begin(seconds)
		PotionMix.SQUIRREL:
			squirrel_begin(seconds)
		PotionMix.TREX:
			lizard_begin(seconds)


## Сразу котик, что бы на нём ни было, — кроме птички. Погиб, ушёл в редактор карты, меняет тело.
func _reset_forms() -> void:
	mouse_reset()
	salamander_reset()
	penguin_reset()
	mole_reset()
	snail_reset()
	ball_reset()
	squirrel_reset()
	lizard_reset()


func _set_head(kind: int) -> void:
	if kind == mix_head:
		return
	if mix_head == PotionMix.SQUIRREL:
		_squirrel_let_go()
	if kind == PotionMix.SQUIRREL:
		_sq_known.clear()
		_sq_sense_t = 0.0
	mix_head = kind
	queue_redraw()


## Второе зелье (kind) на уже превращённом: достаётся телу или голове — случайно. Тело меняется,
## только если новому хватит места, а в лаве одна из половин обязана быть саламандрой. Срок —
## заново, seconds. false — смешать нечего или негде.
func mix_in(kind: int, seconds: float) -> bool:
	var body_was: int = body_kind()
	var fits: Array = []
	for way in PotionMix.ways(body_was, mix_head, kind):
		if int(way[0]) != body_was and not cat_fits():
			continue
		if touches_lava() and not way.has(PotionMix.FIRE):
			continue
		fits.append(way)
	if fits.is_empty():
		return false
	var way_now: Array = fits[clampi(mix_pick, 0, fits.size() - 1) if mix_pick >= 0 else randi() % fits.size()]
	var body_now: int = int(way_now[0])
	if body_now != body_was:
		_reset_forms()
	_set_head(int(way_now[1]))
	_become(body_now, seconds)
	if body_now != body_was:
		_soft_fall = not on_ground   # улитка на стене, мячик в прыжке: сменил тело — сядет мягко
	mixes += 1
	return true


## Зелье kind выпито уже превращённым: смешать. true — с зельем разобрались (смешали или сказали,
## почему нельзя), false — герой не превращён, пить как обычно.
func _drink_mix(kind: int) -> bool:
	if not transformed():
		return false
	if is_bird():
		return true
	var potion: int = PotionMix.potion_of(kind)
	var color: Color = DB.item_color(potion)
	if PotionMix.ways(body_kind(), mix_head, kind).is_empty():
		_notify(MIX_SAME, color, potion)
		return true
	if not mix_in(kind, Balance.PRANK_TIME if cursed() else Balance.POTION_TIME):
		_notify(MIX_TIGHT, color, potion)
		return true
	_spend_hand()
	_mix_sound()
	_notify(Tr.pack(MIX_GO, _mix_words({})), color, potion)
	return true


func _mix_words(args: Dictionary) -> Dictionary:
	args["form"] = PotionMix.name_pack(body_kind(), mix_head)
	args["gift"] = Tr.word(String(PotionMix.gift(mix_head, mix_voice())))
	return args


## Есть ли в смеси тирекс: он рычит — «РЫК [Q]» вместо импульса (§ 26). Целая ящерица не рычит.
func roars() -> bool:
	return mix_head == PotionMix.TREX or (mix_head != 0 and is_lizard())


## Голос смеси — что делает её Q: PotionMix.TREX — рык, FIRE и ICE — чих (§ 27), 0 — обычный импульс.
## Тирекс громче всех; из огня и льда чихает голова.
func mix_voice() -> int:
	if mix_head == 0:
		return 0
	if roars():
		return PotionMix.TREX
	for kind in [mix_head, body_kind()]:
		if kind == PotionMix.FIRE or kind == PotionMix.ICE:
			return kind
	return 0


## Смесь слышно: тирекс рычит басом, остальные мяукают чужим голосом.
func _mix_sound() -> void:
	var trex: bool = roars()
	if trex:
		roar_t = TrexRoar.TIME
	_sfx_here("cat_meow", -3.0 if trex else -8.0, 0.5 if trex else 1.7)


## Голова саламандры посреди лавы: зелье ждёт берега — котик иначе очутился бы в лаве. Считает тот,
## кто ведёт срок.
func _mix_hold() -> void:
	if mix_head != PotionMix.FIRE or net_role == NetRole.OWNER or net_role == NetRole.PUPPET or not touches_lava():
		return
	var left: float = form_left()
	if left > 0.0 and left < Balance.MIX_LAVA_HOLD:
		_become(body_kind(), Balance.MIX_LAVA_HOLD)


## Чутьё головы: крот — руда, белка — шишки и грибы, тирекс — кости (как у целых зверей).
func _mix_tick(dt: float) -> void:
	if mix_head == 0 or form_left() <= 0.0:
		return
	match mix_head:
		PotionMix.MOLE:
			_mole_sense_t -= dt
			if _mole_sense_t <= 0.0:
				_mole_sense_t = Balance.MOLE_SENSE_PERIOD
				_mole_sense()
		PotionMix.TREX:
			_lz_sense_t -= dt
			if _lz_sense_t <= 0.0:
				_lz_sense_t = Balance.LIZARD_SENSE_PERIOD
				_lizard_sense()
		PotionMix.SQUIRREL:
			_sq_sense_t -= dt
			if _sq_sense_t <= 0.0 and net_role != NetRole.PUPPET:
				_sq_sense_t = Balance.SQUIRREL_SENSE_PERIOD
				_squirrel_sense()
			if _net_view():
				_squirrel_marks_show()


## Из чего заколдованному делать «Расколдунчик»: то, что лежит в земле рядом и чего в рюкзаке ещё не
## хватает, — сбегать и накопать; такого нет — что лежит рядом; и его нет — что уже есть; иначе
## камень. Решает тот, кто считает мир.
func _pick_cure() -> void:
	var found: Dictionary = {}
	var c: Vector2i = World.world_to_cell(global_position)
	var r: int = Balance.CURE_REACH
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var cell: Vector2i = c + Vector2i(dx, dy)
			var id: int = DB.tile_drop(World.get_tile_v(cell))
			if PotionMix.CURES.has(id) and World.is_explored(cell) and not World.is_protected(cell):
				found[id] = int(found.get(id, 0)) + 1
	var near: Array = PotionMix.CURES.filter(func(id: int) -> bool: return int(found.get(id, 0)) >= Balance.CURE_PARTS)
	var lacking: Array = near.filter(func(id: int) -> bool: return inv.count_of(id) < Balance.CURE_PARTS)
	var bagged: Array = PotionMix.CURES.filter(func(id: int) -> bool: return inv.count_of(id) >= Balance.CURE_PARTS)
	var pool: Array = [IDs.I.STONE]
	for group in [bagged, near, lacking]:
		if not group.is_empty():
			pool = group
	cure_item = int(pool[randi() % pool.size()])
	_cure_say_t = 0.0


## В лапе «Расколдунчик», а герой заколдован: правая кнопка его съест — где бы ни был курсор.
func cures_in_hand() -> bool:
	return cursed() and inv.selected_stack().id == IDs.I.CURE_CANDY


## Съесть «Расколдунчик»: чары спадают сразу, даже если котик сыт.
func _eat_cure() -> void:
	if not cures_in_hand() or dead:
		return
	if mix_head == PotionMix.FIRE and not is_salamander() and touches_lava():
		_notify(CURE_LAVA, FIRE_COLOR, IDs.I.CURE_CANDY)
		return
	inv.remove_at(inv.selected, 1)
	PlayDiary.act(self, "eat", IDs.I.CURE_CANDY)
	cures += 1
	_sfx_here("pickup", -6.0, 1.5)
	_notify(CURE_DONE, CURE_COLOR, IDs.I.CURE_CANDY)
	match body_kind():
		PotionMix.MOUSE:
			mouse_over()
		PotionMix.FIRE:
			salamander_over()
		PotionMix.ICE:
			penguin_over()
		PotionMix.MOLE:
			mole_over()
		PotionMix.SNAIL:
			snail_over()
		PotionMix.BALL:
			ball_over()
		PotionMix.SQUIRREL:
			squirrel_over()
		PotionMix.TREX:
			lizard_over()
	_prank_tick()


# --- Редактор карты (docs/adr/0011-workshop.md, этап М5).
## В редакторе котика на карте нет: он невидим, не падает, клавиш и мыши не слышит и висит
## над миром (GHOST_Y) — как «сервер» выделенного сервера. Мир его не замечает: плитка не
## нажата, датчик молчит, житель не здоровается. Камеру, палитру и кисти ведёт MapEditor;
## котик только ставит и настраивает за него (edit_place, edit_use): правила постройки,
## поворота и «использовать» остаются одни на игру и на редактор.
var editing: bool = false
## Где стоял котик, когда открыли редактор: туда он вернётся и это место идёт в сохранение.
var _edit_home: Vector2 = Vector2.ZERO


## Войти в редактор карты или выйти из него. at — куда встать на выходе (INF — где стоял).
func set_editing(on: bool, at: Vector2 = Vector2.INF) -> void:
	if on == editing:
		return
	if on:
		bird_end()
		_reset_forms()
		_prank_tick()
		set_flying(false)
		if gliding:
			_close_wings()
		if sleeping:
			wake_up(false)
		if house != null:
			_leave_house()
		if riding >= 0:
			_ride_exit(false)
		use_end()
		_drop_world_aim()
		_edit_home = global_position
	editing = on
	visible = not on
	vel = Vector2.ZERO
	_fall_from = INF   # вход и выход из редактора — не падение
	task_progress = 0.0
	if on:
		global_position = Vector2(global_position.x, GHOST_Y)
		return
	inv.hand = null
	global_position = at if at.is_finite() else _edit_home
	on_ground = false
	if camera != null:
		camera.make_current()
		camera.reset_smoothing()


## Такт котика в редакторе: ничего не делает и ни в чём не нуждается.
func _edit_tick() -> void:
	vel = Vector2.ZERO
	hp = max_hp()
	fatigue = 0.0
	air = max_air()
	noise = 0.0
	mining_progress = 0.0
	task_progress = 0.0
	on_ground = false
	climbing = false
	in_hole = false
	dig_cell = Vector2i(-1, -1)
	mining_cell = Vector2i(-1, -1)
	if not _ui_blocking():
		building_cell = Vector2i(-1, -1)


## Редактор: поставить вещь item в клетку cell — так же, как правая кнопка мыши у героя с
## этой вещью в лапе: постройка встаёт, семечко сажается, гондола вешается у опоры,
## поворотная постройка под курсором поворачивается. item = NONE — пустая лапа: только
## повернуть. fresh — новое нажатие (удержание постройку не ставит и не крутит). На время
## вызова котик встаёт к клетке: «далеко» у вещей считается от него.
func edit_place(cell: Vector2i, item: int, fresh: bool = true) -> void:
	if not editing:
		return
	var back: Vector2 = global_position
	global_position = World.cell_to_world(cell)
	inv.hand = ItemStack.new(item, 1) if item != IDs.I.NONE else ItemStack.new()
	# Трос к новой опоре канатки — из воздуха, как и всё в мастерской.
	if item == IDs.I.PYLON and inv.count_of(IDs.I.CABLE) <= 0:
		inv.add(IDs.I.CABLE, 1)
	_do_place(cell, fresh)
	inv.hand = null
	global_position = back


## Редактор: «настроить» то, что стоит в клетке, — то, что в игре делает E у героя рядом с
## пустой лапой: окно сундука, нейрона, пульта и склада, рычаг, режим заслонки, цвет стекла,
## рубильник горелки, дверь. true — у клетки нашлось действие. Пока открыто окно, котик
## стоит у постройки (окна закрываются, когда герой отошёл); потом редактор его уводит.
func edit_use(cell: Vector2i) -> bool:
	if not editing or _ui_blocking():
		return false
	var tid: int = World.get_tile_v(cell)
	if tid == IDs.T.DOOR or tid == IDs.T.DOOR_OPEN:
		_toggle_door(cell)
		return true
	var m = World.machines.get(cell)
	if m == null or not is_instance_valid(m) or m.is_queued_for_deletion():
		return false
	global_position = (m as Node2D).global_position
	building_cell = cell
	inv.hand = ItemStack.new()
	var tg: Dictionary = _target_at(cell, global_position, false)
	var done: bool = true
	match String(tg.get("kind", "")):
		ET_CHEST:
			inv.hand = null
			_open_chest(m)
		ET_STORAGE:
			inv.hand = null
			UI.open_storage()
		ET_NEURON:
			inv.hand = null
			UI.open_neuron(m)
		ET_CONSOLE:
			inv.hand = null
			UI.open_clockwork(m)
		ET_LOGIC, ET_BURNER, ET_ACCUMULATOR, ET_SIREN, ET_PHAROS, ET_SPORE_BED, ET_PRESS, ET_WORKPLACE, ET_STALL:
			m.interact(self)
		_:
			done = false
	inv.hand = null
	if done:
		_sfx_self("pickup", -12.0, 1.2)
	return done


## Ввод полёта: ловит двойное нажатие. true — этот кадр герой летит.
func _fly_input(dt: float, space_fresh: bool) -> bool:
	if is_bird():   # перо ночной птицы (ADR-025): летит, пока оно не погаснет
		flying = true
		return true
	if not Game.creative:
		if flying:
			set_flying(false)
		return false
	_fly_tap = maxf(0.0, _fly_tap - dt)
	if space_fresh and _stun <= 0.0:
		if _fly_tap > 0.0:
			_fly_tap = 0.0
			set_flying(not flying)
		else:
			_fly_tap = Balance.FLY_DOUBLE_TAP
	return flying


## Взлететь или сложить лапки. Полёт — только в мастерской.
func set_flying(on: bool) -> void:
	if is_bird():
		return   # птичку не уронить и не поднять: её полёт ведёт перо (bird_begin, bird_end)
	on = on and Game.creative
	if on == flying:
		return
	flying = on
	_fall_from = INF
	_ledge_from = -INF
	if on:
		if gliding:
			_close_wings()
		climbing = false
		skiing = false
		_ski_air = false
		vel.y = minf(vel.y, 0.0)   # падал — завис; летел вверх с прыжка — доезжает плавно
		_sfx_self("step", -14.0, 1.5)
		if not _fly_told:
			_fly_told = true
			if UI.touch_on:
				_notify("Полёт! Вверх и вниз — джойстиком. «Полёт» ещё раз — на землю.", Color(0.75, 1.0, 0.85))
			else:
				_notify("Полёт! Вверх и вниз — W и S. Прыжок дважды — на землю.", Color(0.75, 1.0, 0.85))
	else:
		_sfx_self("step", -16.0, 0.9)


func _fly(dt: float, move_dir: float, sprint: bool) -> void:
	var up: bool = _key(KEY_W) or _key(KEY_UP) or _key(KEY_SPACE)
	var down: bool = _key(KEY_S) or _key(KEY_DOWN)
	var dir: Vector2 = Vector2(move_dir, (1.0 if down else 0.0) - (1.0 if up else 0.0))
	if _stun > 0.0:
		dir = Vector2.ZERO
	var speed: float = Balance.FLY_SPEED * (Balance.FLY_FAST_K if sprint else 1.0)
	var accel: float = Balance.FLY_ACCEL
	if is_bird():   # птичка: своя скорость, бег не ускоряет, слегка заносит (ADR-025)
		speed = Balance.FEATHER_SPEED
		accel = Balance.FEATHER_ACCEL
	# По диагонали не быстрее, чем прямо.
	vel = vel.move_toward(dir.limit_length(1.0) * speed, accel * dt)
	if absf(move_dir) > 0.01:
		facing = 1 if move_dir > 0.0 else -1
	var res: Dictionary = World.move_hero(global_position, vel * dt, body, false)
	global_position = res["position"]
	# Верхний край мира — потолок полёта птички и мастерской (#1123): выше камера не идёт
	# (limit_top = 0). Птичка за 20 с поднималась на 250 клеток, пропадала из кадра, а после
	# пера ещё полминуты опускалась невидимкой. В доме карта поверх мира — там края нет.
	var ceil_y: float = fly_ceiling()
	if house == null and global_position.y < ceil_y:
		global_position.y = ceil_y
		vel.y = maxf(vel.y, 0.0)
	var landed: bool = bool(res["hit_y"]) and vel.y > 0.0
	if res["hit_x"]:
		vel.x = 0.0
	if res["hit_y"]:
		vel.y = 0.0
	on_ground = false
	climbing = false
	skiing = false
	in_hole = false
	_coyote = 0.0
	_jump_buffer = 0.0
	# Сел на землю, держа «вниз», — дальше пешком. Птичка над землёй висит: она не ходит.
	if landed and down and not is_bird():
		on_ground = true
		set_flying(false)


## Выше этой высоты (середина тела, px мира) полёт не поднимает: Balance.FLY_TOP клеток под
## верхним краем мира — там котик ещё в кадре.
func fly_ceiling() -> float:
	return Balance.FLY_TOP * float(World.TILE) + body.y * 0.5


# --- Вода (хотелка ребёнка: «продумать плавание и дыхание под водой»).
## Плавание: W/↑/пробел — вверх, S/↓ — вниз, без клавиш — тихонько тонем; у поверхности
## прыжок выпрыгивает на берег. Под водой кончается воздух: MAX_AIR секунд, потом
## DROWN_DMG здоровья в секунду (мягко — игра детская). Всплыл — воздух быстро вернулся.
const SWIM_SPEED_K: float = 0.62
const SWIM_UP: float = 120.0
const SWIM_DOWN: float = 110.0
const SWIM_SINK: float = 28.0
const MAX_AIR: float = 10.0
const AIR_REFILL: float = 4.0
const DROWN_DMG: float = 6.0
## Запас воздуха, с.
var air: float = MAX_AIR
var _drown_t: float = 0.0
var _air_warned: bool = false


## Сколько воздуха у котика под водой, с: MAX_AIR, с подарком «Рыбий хвост» (Perks) — больше.
func max_air() -> float:
	return MAX_AIR * Perks.air_k(perks)


## Тело в воде (середина тела в клетке воды).
## Отчего последний урон (для надписи на могилке): fall, lava, drown, shadow, ninja, worm, giant.
var last_cause: String = ""
## Отчего была последняя гибель — last_cause на миг гибели (его _die() сразу стирает): запись
## прогона пишет причину словами (#1477).
var death_cause: String = ""
## Скольжение на льду: доля обычного трения (1 — как на земле).
const ICE_GRIP: float = 0.12
## Прыгучий блок (шляпка гриба грибного леса, свои блоки мира): прыжок с него выше во
## столько раз; упал на него быстрее CAP_BOUNCE_MIN — подбросит (с зажатым прыжком — выше,
## с зажатым S — мягко сел). У резины (docs/rubber.md) правила те же, а числа свои и растут
## с толщиной слоя — Balance.RUBBER_*; ещё резина отбрасывает от стены и отбивает от потолка.
const CAP_JUMP_K: float = 1.45
const CAP_BOUNCE_MIN: float = 200.0
const CAP_BOUNCE_K: float = 0.78
const CAP_BOUNCE_HELD: float = 1.0
const CAP_BOUNCE_MAX: float = 600.0
## Последний отскок от прыгучего блока (скорость вверх, для сценариев).
var last_bounce: float = 0.0
## Последний отскок от резиновой стены (скорость от стены) и от резинового потолка (вниз).
var last_wall_bounce: float = 0.0
var last_ceil_bounce: float = 0.0
## Сколько отскоков подряд, не вставая на землю, и сколько раз отбросила резиновая стена (сценарии).
var bounce_chain: int = 0
var wall_bounces: int = 0
## Хост: сколько отскоков героя клиента его прокси пересказал остальным (_rubber_echo; сценарии),
## из них — от резиновой стены и от резинового потолка (_tick_rubber_echo).
var rubber_echoes: int = 0
var rubber_echo_walls: int = 0
var rubber_echo_ceils: int = 0
## Отскочил от резиновой стены: столько секунд ещё летит сам (руль к этой стене не слушается),
## с какой она стороны (−1 / 1) и пауза до следующего отскока от стены — в щели шириной в
## клетку котик иначе дрожал бы между стенками.
var _wall_fly: float = 0.0
var _wall_dir: int = 0
var _wall_cd: float = 0.0
## В воздухе после отскока: «не ушибся» второй раз подряд не говорим.
var _bounce_air: bool = false
var _rubber_tip_told: bool = false
## Прокси на хосте видит отскок героя клиента с опозданием на пакет ввода: резину под ним
## ищем на столько px ниже ступней (отскок 749 px/с за пакет — до 38 px), стену — сбоку,
## потолок — над головой.
const RUBBER_PROXY_REACH: float = 44.0
## Прокси на хосте: скорость и место героя клиента кадром раньше — по ним видно отскок от
## резиновой стены и потолка (_tick_rubber_echo) — и пауза до следующего «бойнга» от стены.
var _echo_vel: Vector2 = Vector2.ZERO
var _echo_pos: Vector2 = Vector2.INF
var _echo_wall_cd: float = 0.0


## Стоит ли герой на прыгучем блоке (под серединой или под краем ступни).
func on_cap() -> bool:
	var y: float = body.y * 0.5 + 2.0
	for dx in [0.0, -body.x * 0.35, body.x * 0.35]:
		if DB.tile_bouncy(World.get_tile_v(World.world_to_cell(global_position + Vector2(dx, y)))):
			return true
	return false


## Сколько слоёв резины под лапами (0 — не резина): блок под ступнёй и резина под ним, не
## больше Balance.RUBBER_LAYERS. reach — на сколько px ниже ступней искать опору: стоя —
## вплотную, у прокси хоста — с запасом (RUBBER_PROXY_REACH).
func rubber_under(reach: float = 2.0) -> int:
	var best: int = 0
	var steps: int = int(ceil(maxf(0.0, reach - 2.0) / float(World.TILE)))
	for dx in [0.0, -body.x * 0.35, body.x * 0.35]:
		var c: Vector2i = World.world_to_cell(global_position + Vector2(dx, body.y * 0.5 + 2.0))
		for k in steps:
			if World.is_solid_cell(c):
				break
			c.y += 1
		var n: int = 0
		while n < Balance.RUBBER_LAYERS and DB.tile_rubber(World.get_tile_v(c + Vector2i(0, n))):
			n += 1
		best = maxi(best, n)
	return best


## Где стоял бы герой (центр тела, y) на резине прямо под ним, не дальше reach px ниже
## ступней; INF — под ним не резина. Прокси хоста меряет по этой точке падение героя
## клиента, который уже отскочил.
func _rubber_stand_y(reach: float) -> float:
	var steps: int = int(ceil(maxf(0.0, reach - 2.0) / float(World.TILE)))
	for dx in [0.0, -body.x * 0.35, body.x * 0.35]:
		var c: Vector2i = World.world_to_cell(global_position + Vector2(dx, body.y * 0.5 + 2.0))
		for k in steps + 1:
			if World.is_solid_cell(c):
				if DB.tile_rubber(World.get_tile_v(c)):
					return float(c.y * World.TILE) - body.y * 0.5
				break
			c.y += 1
	return INF


## Во сколько раз прыжок с места сильнее обычного: с прыгучего блока — выше, с резины — по
## толщине слоя.
func _jump_boost() -> float:
	if not on_ground:
		return 1.0
	var layers: int = rubber_under()
	if layers > 0:
		return float(Balance.RUBBER_JUMP_K[layers - 1])
	return CAP_JUMP_K if on_cap() else 1.0


## Приземлился со скоростью impact на прыгучий блок — отскок вверх (S — сесть мягко).
func _cap_bounce(impact: float, jump_held: bool) -> void:
	if not on_cap() or _key(KEY_S) or _key(KEY_DOWN):
		return
	var layers: int = rubber_under()
	var up: float = 0.0
	if layers > 0:
		# Резина: сама возвращает долю удара, с зажатым прыжком — раскачка до потолка слоя.
		var top: float = float(Balance.RUBBER_BOUNCE_MAX[layers - 1])
		if jump_held:
			up = clampf(maxf(impact, -JUMP_VELOCITY) * float(Balance.RUBBER_PUMP_K[layers - 1]), -JUMP_VELOCITY, top)
		elif impact >= Balance.RUBBER_BOUNCE_MIN:
			up = minf(impact * float(Balance.RUBBER_BOUNCE_K[layers - 1]), top)
	elif jump_held:
		up = clampf(maxf(impact, -JUMP_VELOCITY) * CAP_BOUNCE_HELD + 60.0, -JUMP_VELOCITY, CAP_BOUNCE_MAX)
	elif impact >= CAP_BOUNCE_MIN:
		up = minf(impact * CAP_BOUNCE_K, CAP_BOUNCE_MAX)
	if up <= 0.0:
		return
	# Резина падение смягчает, а не гасит: урон считаем до отскока. Шляпка гриба гасит его
	# целиком — там падение просто забывается.
	if layers > 0 and _fall_from < INF and _net_takes_damage():
		_land(global_position.y - _fall_from)
		if dead:
			return
	vel.y = -up
	last_bounce = up
	bounce_chain += 1
	_bounce_air = true
	on_ground = false
	_coyote = 0.0
	_fall_from = INF
	crouch = CROUCH_TIME
	if layers > 0:
		_rubber_fx(global_position + Vector2(0.0, body.y * 0.5), up / float(Balance.RUBBER_BOUNCE_MAX[Balance.RUBBER_LAYERS - 1]),
				Vector2.UP)
		_rubber_tip()
		_tramp_start(layers)
	else:
		_sfx_self("step", -8.0, 1.6)


## Резиновая стена сбоку dir (−1 / 1) вплотную к телу — на высоте головы. Блок по пояс не
## стена: в него упираются и запрыгивают на него, как на любой другой, а не отлетают.
func _rubber_wall(dir: int) -> bool:
	var at: Vector2 = global_position + Vector2(float(dir) * (body.x * 0.5 + 2.0), -body.y * 0.4)
	return DB.tile_rubber(World.get_tile_v(World.world_to_cell(at)))


## Резиновый потолок вплотную над головой.
func _rubber_ceiling() -> bool:
	var y: float = global_position.y - body.y * 0.5 - 2.0
	for dx in [0.0, -body.x * 0.35, body.x * 0.35]:
		if DB.tile_rubber(World.get_tile_v(World.world_to_cell(Vector2(global_position.x + dx, y)))):
			return true
	return false


## Резиновая стена сбоку dir (−1 / 1) на высоте головы не дальше reach px от бока: x её грани.
## INF — стены там нет или первая с этой стороны не резина. Так прокси хоста ищет стену, от
## которой герой клиента уже отлетел (_tick_rubber_echo).
func _rubber_wall_x(dir: int, reach: float) -> float:
	var c: Vector2i = World.world_to_cell(global_position + Vector2(float(dir) * (body.x * 0.5 + 2.0), -body.y * 0.4))
	for k in int(ceil(maxf(0.0, reach - 2.0) / float(World.TILE))) + 1:
		if World.is_solid_cell(c):
			if not DB.tile_rubber(World.get_tile_v(c)):
				return INF
			return float((c.x if dir > 0 else c.x + 1) * World.TILE)
		c.x += dir
	return INF


## Резиновый потолок над головой не дальше reach px: y его нижней грани. INF — потолка нет или
## первая клетка над головой не резина.
func _rubber_ceiling_y(reach: float) -> float:
	var steps: int = int(ceil(maxf(0.0, reach - 2.0) / float(World.TILE)))
	for dx in [0.0, -body.x * 0.35, body.x * 0.35]:
		var c: Vector2i = World.world_to_cell(global_position + Vector2(dx, -body.y * 0.5 - 2.0))
		for k in steps + 1:
			if World.is_solid_cell(c):
				if DB.tile_rubber(World.get_tile_v(c)):
					return float((c.y + 1) * World.TILE)
				break
			c.y -= 1
	return INF


## Влетел боком в резиновую стену со стороны dir: отбрасывает назад, RUBBER_WALL_FLY секунд
## котик летит сам. В воздухе с зажатым прыжком стена ещё и подбрасывает — так по трубе из
## двух резиновых стенок поднимаются зигзагом, а падение на этом кончается.
func _wall_bounce(dir: int, jump_held: bool) -> void:
	var kick: bool = not on_ground and jump_held and not _key(KEY_S) and not _key(KEY_DOWN)
	var back: float = absf(vel.x) * Balance.RUBBER_WALL_K
	if kick:
		# Толчок лапами: не слабее RUBBER_WALL_KICK и вверх — прыжок от стенки.
		back = maxf(back, Balance.RUBBER_WALL_KICK)
		vel.y = minf(vel.y, -Balance.RUBBER_WALL_UP)
		facing = -dir
		_fall_from = INF
		_coyote = 0.0
		crouch = CROUCH_TIME
	vel.x = -float(dir) * back
	last_wall_bounce = back
	wall_bounces += 1
	_wall_fly = Balance.RUBBER_WALL_FLY
	_wall_dir = dir
	_wall_cd = Balance.RUBBER_WALL_GAP
	_rubber_fx(global_position + Vector2(float(dir) * body.x * 0.5, 0.0), 0.45, Vector2(-float(dir), -0.3))


## Отскок от резины: «бойнг» (чем сильнее, тем ниже тон) и брызги из точки удара at в
## сторону, куда отбросило (away). Отскок считает тот, чей это герой: свой герой хоста
## шлёт звук и брызги клиентам рядом, за героя клиента это делает его прокси (_rubber_echo).
func _rubber_fx(at: Vector2, power: float, away: Vector2) -> void:
	var p: float = clampf(power, 0.0, 1.0)
	_sfx_here("boing", -9.0 + 5.0 * p, lerpf(1.25, 0.85, p))
	_fx(NetCodec.Fx.RUBBER, at, NetPlayers.rubber_side(away))


# --- Рекорд батута (docs/rubber.md, «Рекорд батута»).
## Серия прыжков с резины — от первого отскока до того, как котик встал: её самая высокая точка
## над резиной, в клетках, — прыжок серии. Выше прежнего лучшего — строка «Новый рекорд батута».
## Рекорд свой у каждого устройства (Profile) и считает его тот, кто ведёт героя: свой герой и в
## сети. Раньше рекорда не было (плейтест хозяйства, декабрь 2026, «Что не сделано»), а резина
## потолще подбрасывает выше — есть ради чего строить батут толще.

## Сценарии рекорд не пишут, пока сами не попросят: в них на резине прыгают десятки раз.
static var tramp_in_scenario: bool = false
## Ниже стольких клеток прыжок — не рекорд: подпрыгнул на месте.
const TRAMP_RECORD_MIN: int = 3
## Больше стольких px за кадр — телепорт (дверь, возрождение), а не прыжок.
const TRAMP_JUMP_PX: float = 96.0
## Серия: идёт ли, откуда последний отскок (y героя на резине), самая высокая точка и лучший
## прыжок серии (px), самая толстая резина в ней, где герой был в прошлом кадре.
var _tramp_on: bool = false
var _tramp_y0: float = 0.0
var _tramp_top: float = 0.0
var _tramp_best: float = 0.0
var _tramp_layers: int = 0
var _tramp_prev: Vector2 = Vector2.INF
## Лучший прыжок прошлой серии, клеток (сценарии).
var last_tramp_cells: int = 0


## Отскок или прыжок с резины в layers слоёв: серия идёт дальше или начинается отсюда.
func _tramp_start(layers: int) -> void:
	if net_role == NetRole.PROXY:
		return
	_tramp_on = true
	_tramp_y0 = global_position.y
	_tramp_top = global_position.y
	_tramp_layers = maxi(_tramp_layers, layers)
	_tramp_prev = global_position


## Каждый кадр серии — самая высокая точка. Полетел, раскрыл крылья, ухватился за лиану, нырнул,
## сел в гондолу — серия кончилась на том, что было до этого. Телепорт и гибель — не в счёт.
func _tramp_tick() -> void:
	if not _tramp_on:
		return
	if dead or (_tramp_prev.is_finite() and global_position.distance_to(_tramp_prev) > TRAMP_JUMP_PX):
		_tramp_reset()
		return
	_tramp_prev = global_position
	if flying or gliding or climbing or _liana_hold or in_water() or riding >= 0 or net_ride:
		_tramp_end()
		return
	_tramp_top = minf(_tramp_top, global_position.y)
	_tramp_best = maxf(_tramp_best, _tramp_y0 - _tramp_top)


func _tramp_reset() -> void:
	_tramp_on = false
	_tramp_best = 0.0
	_tramp_layers = 0
	_tramp_prev = Vector2.INF


## Серия кончилась: выше прежнего лучшего — рекорд, строка и запись в профиль.
func _tramp_end() -> void:
	if not _tramp_on:
		return
	var cells: int = int(floor(_tramp_best / float(World.TILE)))
	var thin: bool = _tramp_layers < Balance.RUBBER_LAYERS
	_tramp_reset()
	last_tramp_cells = cells
	if cells < TRAMP_RECORD_MIN or (Game.scenario_mode and not tramp_in_scenario):
		return
	var prev: int = Profile.read_jump_best()
	if cells <= prev:
		return
	Profile.write_jump_best(cells)
	var how: String = Tr.join([cells, Tr.plural(cells, ["клетка", "клетки", "клеток"])], " ")
	var said: Array = [Tr.pack("Новый рекорд батута: %s! Прошлый — %d.", [how, prev]) if prev > 0
			else Tr.pack("Прыжок на батуте: %s — это твой рекорд!", [how])]
	if thin:
		said.append(Tr.word("Чем толще резина, тем выше подбросит."))
	_notify(Tr.join(said, " "), Color(0.85, 0.82, 1.0), IDs.I.RUBBER)
	_sfx_self("pickup", -6.0, 1.4)


## Первый отскок от резины за игру: как прыгать выше и как сесть. Один раз — батут у дома
## стоит под лапами весь день, повторять про него незачем.
func _rubber_tip() -> void:
	if _rubber_tip_told:
		return
	_rubber_tip_told = true
	if uses_touch():
		_notify("Резина — батут! Держи прыжок, вниз — сесть", Color(0.85, 0.82, 1.0), IDs.I.RUBBER)
	else:
		_notify("Резина — батут! Держи прыжок — выше, S — сесть", Color(0.85, 0.82, 1.0), IDs.I.RUBBER)


# --- Горнолыжный курорт (docs/ski.md): санки, лыжи, сноуборд, трамплин.
## Едет на санках, лыжах или сноуборде (кадр _integrate): ноги не шагают, под ними — доска.
var skiing: bool = false
## Слетел с разгона (трамплин, край склона): в полёте скорость не гасится.
var _ski_air: bool = false
## Секунды в полёте после трамплина: сноуборд крутит сальто (рисунок).
var ski_trick: float = 0.0
## Трамплинов за забег и последний подброс, px/с (сценарии, HUD).
var ski_jumps: int = 0
var last_ski_launch: float = 0.0
var ski_soft_landings: int = 0
var _ski_tip_t: float = -100.0
## Скорость подъёма на горку недавно (край трамплина) и сколько её ещё помнить, с.
var _ski_up: float = 0.0
var _ski_up_t: float = 0.0
const SKI_LIP_TIME: float = 0.12


## Предмет для катания в руке (IDs.I.SLED / SKIS / SNOWBOARD) или 0. Марионетка — по
## предмету в руке из сети.
func ski_gear() -> int:
	if is_mouse() or is_snail() or is_ball():   # мышке, улитке и мячику санки и лыжи не по лапам (ADR-029)
		return 0
	if is_penguin():   # пингвин едет по снегу на пузе, как на санках (ADR-029 § 15)
		return IDs.I.SLED
	var id: int = 0
	if net_role == NetRole.PUPPET:
		id = net_held
	elif inv != null:
		id = inv.selected_stack().id
	return Balance.ski_base(id)   # прокатная копия едет как само снаряжение


## Под ногами снег (санки едут): середина или край ступни на снежной клетке — или снежный
## скат крыши (on_snowy_roof). Край — тот самый, которым тело ещё держится за клетку. Точка на
## полпикселя ближе к середине теряла снег раньше опоры, и в каждом седьмом разбеге трамплин не
## подбрасывал: на последнем шаге котик стоял на горке, но уже «не на снегу».
func on_snow() -> bool:
	var y: float = body.y * 0.5 + 2.0
	var edge: float = body.x * 0.5 - 0.01
	for dx in [0.0, -edge, edge]:
		for dy in [0.0, 6.0]:
			var t: int = World.get_tile_v(World.world_to_cell(global_position + Vector2(dx, y + dy)))
			if DB.tile_snowy(t):
				return true
			if t != IDs.T.AIR:
				break
	return on_snowy_roof()


# --- Санки по снежным крышам (#1010, docs/ski.md): скат крыши со снегом — та же горка.
## Марионетка и прокси хоста уступов не считают: снежный скат ищем у них под лапами, с таким
## запасом по высоте, px (их позиция — из сети, на кадр-другой в прошлом).
const ROOF_VIEW_STEP: float = 6.0
const ROOF_SKI_NOTE: String = "Санки едут и по снежной крыше! S — тормоз, а со свеса — полёт."   # i18n: таблица
const ROOF_SKI_NOTE_TOUCH: String = "Санки едут и по снежной крыше! Джойстик вниз — тормоз, а со свеса — полёт."   # i18n: таблица
## Герою уже сказали, что санки едут и по снежной крыше.
var _roof_ski_told: bool = false


## Стоит на снежном скате крыши (VillageHouse.ledge_snowy): санки и лыжи едут и по нему.
func on_snowy_roof() -> bool:
	return roof_snow_dir() != 0


## Снежный скат крыши под лапами: на сколько px он опускается за 1 px хода вправо (меньше
## нуля — поднимается); 0 — под лапами не снежный скат. Свой герой знает свой уступ
## (_ledge_stand), у марионетки и прокси хоста скат ищем под лапами (World.ledge_along).
func roof_snow_dy() -> float:
	if not on_ground:
		return 0.0
	if net_role == NetRole.LOCAL or net_role == NetRole.OWNER:
		return _slope_dy if on_slope and _slope_snow else 0.0
	if World.village_houses.is_empty():
		return 0.0
	var hit: Dictionary = World.ledge_along(foot_point().y, global_position.x, body.x * 0.5, ROOF_VIEW_STEP)
	if hit.is_empty() or not bool(hit["snowy"]) or not bool(hit["sloped"]):
		return 0.0
	return float(hit["dy"])


## Куда опускается снежный скат крыши под лапами: 1 — вправо, −1 — влево, 0 — не на нём
## (как World.slope_down_dir у горки).
func roof_snow_dir() -> int:
	var dy: float = roof_snow_dy()
	if absf(dy) < 0.01:
		return 0
	return 1 if dy > 0.0 else -1


## Во сколько раз скат с уклоном k (px подъёма на 1 px хода) разгоняет санки сильнее горки
## мира: горка — 45°, разгон вдоль склона — как синус угла.
static func roof_pull_k(k: float) -> float:
	return sqrt(2.0) * k / sqrt(1.0 + k * k)


## Первый раз на санках по снежной крыше: S здесь — тормоз, а не «спрыгнуть с уступа».
func _roof_ski_tip() -> void:
	if _roof_ski_told or not _net_view():
		return
	_roof_ski_told = true
	_notify(ROOF_SKI_NOTE_TOUCH if uses_touch() else ROOF_SKI_NOTE, Color(0.75, 0.95, 1.0))


## С предметом для катания в руке последней опорой под ногами был снег: в прыжке и в
## полёте с трамплина котик остаётся на санках. Прыжок с земли или камня — обычный:
## иначе котик с санками в руке садился бы на них в воздухе при каждом прыжке.
var _rode_snow: bool = false


## Рисовать доску под ногами и не шагать: предмет для катания в руке, а под ногами снег
## или пусто после снега (летим). Считается у всех — и у марионетки (предмет в руке из сети).
func ski_pose() -> bool:
	if ski_gear() == 0 or gliding or flying or sleeping or in_water() or riding >= 0 or net_ride:
		return false
	if on_snow():
		_rode_snow = true
		return true
	# Стоит не на снегу — на камне, земле, подоконнике или крыше без снега: идёт пешком.
	if on_ground or World.get_tile_v(World.world_to_cell(foot_point() + Vector2(0.0, 3.0))) != IDs.T.AIR:
		_rode_snow = false
		return false
	return _rode_snow


## Середина ступней в мировых px.
func foot_point() -> Vector2:
	return global_position + Vector2(0.0, body.y * 0.5)


## Шаг катания по снегу: горка разгоняет вниз, стрелки — толчок палками до push_max,
## против хода и S — тормоз, по ровному — лёгкое трение. Вверх по горке со стрелкой —
## «ёлочкой», медленно. Возвращает скорость подъёма на горку (для трамплина), 0 — не вверх.
func _ski(dt: float, move_dir: float, gear: int) -> float:
	var g: Dictionary = Balance.SKI_GEAR[gear]
	var top: float = float(g["max"])
	if not on_ground:
		# В полёте разгон сохраняется; стрелка против хода чуть гасит, по ходу — не разгоняет.
		if absf(move_dir) > 0.01:
			if vel.x * move_dir < 0.0:
				vel.x = move_toward(vel.x, 0.0, Balance.SKI_AIR_BRAKE * dt)
			elif absf(vel.x) < SPEED:
				vel.x = move_toward(vel.x, move_dir * SPEED, ACCEL * 0.5 * dt)
		return 0.0
	var sd: int = World.slope_down_dir(foot_point())
	var pull: float = float(g["slope"])
	if sd == 0 and on_slope:
		# Снежный скат крыши (#1010): разгоняет по своей крутизне.
		sd = roof_snow_dir()
		pull *= roof_pull_k(_slope_k)
	var brake: bool = _key(KEY_S) or _key(KEY_DOWN)
	var uphill_walk: bool = sd != 0 and absf(move_dir) > 0.01 and move_dir * float(sd) < 0.0
	if uphill_walk and absf(vel.x) < float(g["push_max"]) * 0.5 + 1.0:
		# «Ёлочкой» вверх по горке: медленно, но не скатываешься.
		vel.x = move_toward(vel.x, move_dir * float(g["push_max"]) * 0.5, float(g["push"]) * dt)
	else:
		if sd != 0:
			vel.x += float(sd) * pull * dt
		if absf(move_dir) > 0.01:
			if vel.x * move_dir < -1.0:
				vel.x = move_toward(vel.x, 0.0, Balance.SKI_BRAKE * dt)
			elif absf(vel.x) < float(g["push_max"]):
				vel.x = move_toward(vel.x, move_dir * float(g["push_max"]), float(g["push"]) * dt)
		if sd == 0:
			vel.x = move_toward(vel.x, 0.0, Balance.SKI_FRICTION * dt)
	if brake:
		vel.x = move_toward(vel.x, 0.0, Balance.SKI_BRAKE * dt)
	vel.x = clampf(vel.x, -top, top)
	if absf(vel.x) > 8.0:
		facing = 1 if vel.x > 0.0 else -1
	elif absf(move_dir) > 0.01:
		facing = 1 if move_dir > 0.0 else -1
	if sd != 0 and vel.x * float(sd) < 0.0:
		return absf(vel.x)
	return 0.0


## Снег шуршит под санками и лыжами: чем быстрее, тем чаще и громче (каждый процесс сам).
var _swish_d: float = 0.0


func _tick_swish(dt: float, ride_pose: bool) -> void:
	if not ride_pose or not on_ground or absf(vel.x) < 110.0:
		_swish_d = 0.0
		return
	_swish_d += absf(vel.x) * dt
	if _swish_d >= 44.0:
		_swish_d = 0.0
		_sfx_self("ski_swish", -15.0 + minf(9.0, absf(vel.x) / 50.0), randf_range(0.9, 1.15))


## Рекорды табло (считает тот, кто считает урон: одиночная, хост за себя и прокси):
## прыжок — от отрыва до посадки с предметом для катания в руке; заезд — лучшая
## скорость, пока не остановился.
var _jr_from: Vector2 = Vector2.INF
var _jr_air: float = 0.0
var _run_top: float = 0.0


func _tick_ski_records(dt: float) -> void:
	var cw: Cableway = World.cableway
	if cw == null:
		return
	# Разбился в полёте: рюкзак уже в могилке (санок в руке нет) — заезд всё равно на табло.
	if dead and _jr_from.is_finite():
		var crash: float = absf(global_position.x - _jr_from.x) / float(World.TILE)
		if _jr_air >= Balance.JUMP_MIN_AIR and crash >= Balance.JUMP_MIN_TILES:
			cw.note_jump(self, crash, true)
		_jr_from = Vector2.INF
		_run_top = 0.0
		return
	# В полёте — птичкой или в мастерской — санки в лапе ни при чём: раньше двести клеток на пере шли
	# на табло рекордом прыжка.
	if ski_gear() == 0 or house != null or riding >= 0 or net_ride or flying:
		_jr_from = Vector2.INF
		_run_top = 0.0
		return
	var spd: float = absf(vel.x)
	if on_ground or dead or gliding:
		if _jr_from.is_finite():
			var tiles: float = absf(global_position.x - _jr_from.x) / float(World.TILE)
			if _jr_air >= Balance.JUMP_MIN_AIR and tiles >= Balance.JUMP_MIN_TILES and not gliding:
				cw.note_jump(self, tiles, dead)
				if not dead:
					_sfx_here("ski_land", -6.0, randf_range(0.9, 1.1))
			_jr_from = Vector2.INF
		if on_ground and on_snow():
			_run_top = maxf(_run_top, spd)
		if (spd < 40.0 or dead) and _run_top >= Balance.RUN_MIN_SPEED:
			cw.note_speed(self, Cableway.kmh(_run_top))
			_run_top = 0.0
		return
	if not _jr_from.is_finite():
		_jr_from = global_position
		_jr_air = 0.0
	_jr_air += dt
	_run_top = maxf(_run_top, spd)


## Подбросило с трамплина: счёт, звук и (не чаще раза в 20 с) подсказка, как сесть.
func _ski_launch(gear: int) -> void:
	_ski_air = true
	ski_trick = 0.0
	ski_jumps += 1
	last_ski_launch = -vel.y
	_coyote = 0.0
	crouch = CROUCH_TIME
	_sfx_self("ski_jump", -4.0, randf_range(0.95, 1.08))
	var now: float = float(Time.get_ticks_msec()) / 1000.0
	if now - _ski_tip_t < 20.0:
		return
	_ski_tip_t = now
	var what: String = Tr.word("Сноуборд крутит сальто! ") if gear == IDs.I.SNOWBOARD else ""
	if has_elytra():
		_notify(Tr.pack("Трамплин! %sПробел в воздухе — раскрыть элитры", [what]), Color(0.75, 0.9, 1.0))
	else:
		_notify(Tr.pack("Трамплин! %sСадись на склон по ходу — по ровному больно", [what]), Color(0.75, 0.9, 1.0))


## Мягкая посадка (docs/ski.md): на санках, лыжах или доске сел на горку, которая идёт
## вниз по ходу движения, — без урона, как настоящий прыгун с трамплина.
func _soft_ski_landing() -> bool:
	if ski_gear() == 0 or absf(vel.x) < 40.0:
		return false
	var sd: int = World.slope_down_dir(foot_point())
	if sd != 0 and vel.x * float(sd) > 0.0:
		return true
	# Снежный скат крыши (#1010) — та же горка: сел на него по ходу — мягко.
	var roof: int = roof_snow_dir()
	if roof != 0:
		return vel.x * float(roof) > 0.0
	return _stair_down_ahead(1 if vel.x > 0.0 else -1)


## Склон «лесенкой» из снежных блоков (Космосклон, самодельные трассы): под лапами снег, а
## в пределах Balance.SKI_STAIR_LOOK клеток по ходу ступень кончается и ниже на 1–2 клетки
## есть следующая (или там горка). Тогда посадка — на склон, мягкая. Ровная площадка
## (котлован курорта) и обрыв в пустоту — нет: там больно, как прежде.
func _stair_down_ahead(dir: int) -> bool:
	if not on_snow():
		return false
	var under: Vector2i = World.world_to_cell(foot_point() + Vector2(0.0, 2.0))
	for k in range(1, Balance.SKI_STAIR_LOOK + 1):
		var c: Vector2i = under + Vector2i(dir * k, 0)
		if World.slope_at(c) != 0:
			return true
		if World.is_hero_solid_cell(c):
			continue
		for dy in [1, 2]:
			var below: Vector2i = c + Vector2i(0, dy)
			if World.slope_at(below) != 0 or World.is_hero_solid_cell(below):
				return true
		return false
	return false


## Стоит ли герой на льду (клетка под ногами).
func on_ice() -> bool:
	return DB.tile_slippery(World.get_tile_v(World.world_to_cell(global_position + Vector2(0.0, body.y * 0.5 + 2.0))))


func in_water() -> bool:
	return World.get_tile_v(World.world_to_cell(global_position)) == IDs.T.WATER


## Голова под водой — дышать нечем.
func head_in_water() -> bool:
	return World.get_tile_v(World.world_to_cell(global_position + Vector2(0.0, -body.y * 0.4))) == IDs.T.WATER


func _swim(dt: float, up_held: bool, jump_fresh: bool) -> void:
	var down: bool = _key(KEY_S) or _key(KEY_DOWN)
	if up_held and not head_in_water() and jump_fresh:
		# У поверхности — выпрыгнуть на берег.
		vel.y = JUMP_VELOCITY * 0.85
		return
	# Пингвин (ADR-029 § 15) ныряет и всплывает быстрее; срок вышел под водой — всплывает сам.
	var k: float = Balance.PENGUIN_DIVE_K if dives_free() else Perks.swim_k(perks)
	var target: float = SWIM_SINK
	if penguin_wet:
		target = -SWIM_UP * k if head_in_water() else 0.0
	elif not head_in_water() and not down:
		target = 0.0   # голова над водой — держимся на плаву (выпрыгнуть — прыжком)
	elif up_held:
		target = -SWIM_UP * k
	elif down:
		target = SWIM_DOWN * k
	vel.y = move_toward(vel.y, target, 520.0 * dt)


## Воздух и урон под водой. Считают все, кроме марионетки: урон всё равно проходит
## только там, где его считают (у клиента — на хосте).
func _tick_air(dt: float) -> void:
	if dead:
		return
	if dives_free():   # пингвину под водой воздуха хватает (ADR-029 § 15)
		air = max_air()
		_drown_t = 0.0
		_air_warned = false
		return
	if head_in_water() and not indoors():   # карта домика лежит и над прудом — там не тонут
		air = maxf(0.0, air - dt)
		if air < 3.0 and not _air_warned and _net_view():
			_air_warned = true
			_notify("Котику нужен воздух — всплывай!", Color(0.6, 0.85, 1.0))
		if air <= 0.0:
			_drown_t += dt
			if _drown_t >= 1.0:
				_drown_t = 0.0
				damage(DROWN_DMG, Vector2.ZERO, "drown")
	else:
		# «Рыбий хвост»: воздуха больше — и набирается он за те же секунды.
		air = minf(max_air(), air + AIR_REFILL * Perks.air_k(perks) * dt)
		_drown_t = 0.0
		if air >= max_air():
			_air_warned = false


## Сколько секунд копится следующий ожог лавы и когда игра в последний раз сказала «Горячо!».
var _lava_t: float = Balance.LAVA_BITE_GAP
var _lava_said: float = -1.0e9


## Лава жжёт порциями: Balance.LAVA_BITE здоровья раз в Balance.LAVA_BITE_GAP секунд, первая —
## сразу, как котик в неё ступил. До #971 урон шёл каждый кадр (18 в секунду), но после удара
## герой 0,6 с неуязвим — проходил один кадр из тридцати шести: 0,3 здоровья за 0,6 с, и в
## лаве можно было стоять без конца. Считают все, кроме марионетки: урон всё равно проходит
## только там, где его считают (у клиента — на хосте); «Горячо!» видит свой герой.
func _tick_lava(dt: float) -> void:
	var here: int = World.get_tile_v(World.world_to_cell(global_position))
	# Карта домика лежит и над лавой — там не жжёт; саламандру лава не жжёт совсем (ADR-029 § 14).
	if dead or here != IDs.T.LAVA or indoors() or lavaproof():
		_lava_t = Balance.LAVA_BITE_GAP           # новая лава обожжёт сразу
		return
	if _net_view() and not Game.creative and absf(Game.game_time - _lava_said) >= Balance.LAVA_WARN_GAP:
		_lava_said = Game.game_time
		# Подарок, который работает незаметно, называет себя (ADR-021): «Огнеупорные усы».
		if (perks & Perks.B_FIREPROOF) != 0:
			_notify("Огнеупорные усы: лава жжёт вдвое слабее. Но всё равно выпрыгивай!", GIFT_COLOR,
					Perks.icon_of(Perks.index_of(Perks.FIREPROOF)))
		else:
			_notify("Горячо! Выпрыгивай из лавы!", Color(1.0, 0.62, 0.3))
	_lava_t = minf(_lava_t + dt, Balance.LAVA_BITE_GAP)
	# Неуязвимость (после удара, после возвращения в капсулу) ожог не съедает: он её ждёт.
	if _lava_t < Balance.LAVA_BITE_GAP or invuln > 0.0:
		return
	_lava_t = 0.0
	damage(Balance.LAVA_BITE * Perks.lava_k(perks), Vector2.ZERO, "lava")


# ------------------------------------------------- ВЗРЫВНАЯ ВОЛНА (ADR-035, docs/adr/0035-blast.md)
## Сколько ещё секунд после взрывной волны герой приземляется мягко — с любой высоты (_land).
## Ставит тот, кто считает урон героя (Blast.wave → blast_shield): взрыв никого не ранит, даже
## если выбил землю из-под лап или подбросил над воронкой.
var blast_soft: float = 0.0
## Сколько раз героя подбросило взрывом и сколько раз волна уберегла от ушиба (сценарии).
var blast_tosses: int = 0
## Сколько раз камера посмотрела на атомный взрыв (сценарии).
var blast_glances: int = 0
## Взгляд на взрыв: куда смотрим и сколько секунд уже смотрим (меньше нуля — не смотрим).
var _glance_at: Vector2 = Vector2.ZERO
var _glance_t: float = -1.0
## Взгляд на широкий взрыв: камера ещё и отъезжает до самого дальнего зума (ViewZoom.MIN).
var _glance_wide: bool = false
var blast_soft_landings: int = 0
## Сколько секунд после толчка герой летит сам: трение и руль назад к взрыву его не гасят.
const BLAST_FLY: float = 0.3
## Взгляд на атомный взрыв: секунды подвода, показа и возврата камеры.
const GLANCE_IN: float = 0.3
const GLANCE_HOLD: float = 2.6
const GLANCE_OUT: float = 0.9
## Камера встаёт на этой доле пути от героя к взрыву, но герой остаётся не дальше
## GLANCE_EDGE полуэкрана от центра. Взрыв дальше GLANCE_REACH полуэкранов не показываем.
const GLANCE_SHARE: float = 0.5
const GLANCE_EDGE: float = 0.7
const GLANCE_REACH: float = 2.2


## Взрыв в точке at (Blast.wave): герою ближе reach px — мягкая посадка на BLAST_SOFT_TIME с.
func blast_shield(at: Vector2, reach: float) -> void:
	if dead or server_ghost or global_position.distance_to(at) > reach:
		return
	blast_soft = Balance.BLAST_SOFT_TIME


## Взрыв в точке at на этом экране (Blast.on_fx): своего героя ближе reach px подбрасывает вверх
## и прочь от центра — у самого центра со скоростью power, к краю слабее. Движение героя считает
## его владелец, поэтому толчок — здесь, а не у хоста. Не ранит и не оглушает.
func blast_toss(at: Vector2, reach: float, power: float) -> void:
	if not _net_view() or dead or editing or sleeping or indoors() or riding >= 0 or net_ride or flying:
		return
	var d: Vector2 = global_position - at
	var dist: float = d.length()
	if dist > reach:
		return
	var away: Vector2 = d / dist if dist > 1.0 else Vector2.UP
	var k: float = 0.4 + 0.6 * (1.0 - dist / reach)
	vel += Vector2(away.x * 0.8, minf(away.y, 0.0) * 0.6 - 0.8).normalized() * power * k
	on_ground = false
	_coyote = 0.0
	_wall_fly = BLAST_FLY
	_wall_dir = -1 if away.x > 0.0 else 1
	blast_soft = maxf(blast_soft, Balance.BLAST_SOFT_TIME)
	blast_tosses += 1
	_shake = HIT_SHAKE


## Урон от падения: от точки, где герой начал падать «камнем» (быстрее FALL_FREE_SPEED),
## до земли. Считает тот, кто считает урон: одиночная, свой герой хоста, прокси у хоста
## (позиция, скорость и «на земле» — из пакета ввода). Телепорт (возрождение, поправка,
## дверь домика) — не падение.
var _fall_from: float = INF
var _fall_prev: Vector2 = Vector2.INF
## Последнее падение: сколько клеток и сколько урона (для HUD, сценариев).
var last_fall_tiles: float = 0.0
var last_fall_damage: float = 0.0


func _tick_fall() -> void:
	var y: float = global_position.y
	# Больше 6 клеток за кадр — телепорт (у прокси с запасом на пачку пакетов ввода).
	var jumped: bool = _fall_prev.is_finite() and global_position.distance_to(_fall_prev) > 96.0
	_fall_prev = global_position
	if jumped or not _net_takes_damage() or indoors() or gliding or flying or climbing or _liana_hold or in_water() \
			or riding >= 0 or net_ride or in_sand():
		_fall_from = INF
		if on_ground:
			_bounce_air = false
			bounce_chain = 0
			_soft_fall = false
			_tramp_end()
		return
	if on_ground:
		if _fall_from < INF:
			_land(y - _fall_from)
		_fall_from = INF
		_bounce_air = false
		bounce_chain = 0
		_soft_fall = false   # сел без падения «камнем» — мягкость после зелья больше не нужна
		_tramp_end()
		return
	if vel.y > Balance.FALL_FREE_SPEED:
		if _fall_from == INF:
			# Скорость FALL_FREE_SPEED набирается за v²/2g px от вершины — их и добавляем.
			_fall_from = y - Balance.FALL_FREE_SPEED * Balance.FALL_FREE_SPEED / (2.0 * GRAVITY)
	else:
		# Прокси у хоста: ход героя клиента — и отскок от резины — считает он сам. Падал камнем
		# и уже летит вверх над резиной: падение засчитываем, как у своего героя (_cap_bounce).
		if net_role == NetRole.PROXY and _fall_from < INF and vel.y < 0.0:
			# Падение меряем до самой резины, а не до последнего пакета: он мог прийти на
			# клетку выше неё.
			var stand: float = _rubber_stand_y(RUBBER_PROXY_REACH)
			if stand < INF:
				_land(stand - _fall_from, RUBBER_PROXY_REACH)
				_bounce_air = true
				bounce_chain += 1
				if not dead:
					_rubber_echo(Vector2(global_position.x, stand + body.y * 0.5),
							-vel.y / float(Balance.RUBBER_BOUNCE_MAX[Balance.RUBBER_LAYERS - 1]))
		_fall_from = INF


## Приземлился, пролетев fall_px. reach — на сколько px ниже ступней искать резину (прокси
## хоста узнаёт об отскоке героя клиента, когда тот уже в воздухе).
func _land(fall_px: float, reach: float = 2.0) -> void:
	var tiles: float = fall_px / float(World.TILE)
	last_fall_tiles = tiles
	last_fall_damage = 0.0
	# Улитка падает на домик (ADR-029 § 17), мячик отскакивает (§ 18), белка — на пушистый хвост
	# (§ 21) — и котик, у которого зелье кончилось на стене, на потолке, в прыжке или на ели,
	# садится так же мягко.
	if is_snail() or is_ball() or is_squirrel() or _soft_fall or mix_head == PotionMix.SNAIL or mix_head == PotionMix.BALL:
		_soft_fall = false
		return
	# Взрывная волна (ADR-035): взрыв не ранит — после неё котик садится мягко с любой высоты.
	if blast_soft > 0.0:
		if roundi(tiles) > int(Perks.fall_safe(perks, Balance.FALL_SAFE_TILES)) and invuln <= 0.0:
			blast_soft_landings += 1
			_notify(Tr.pack("Взрывная волна опустила мягко: с %d клеток — и ни царапинки!", [roundi(tiles)]),
					Color(1.0, 0.9, 0.6), IDs.I.DYNAMITE)
		return
	# Целые клетки — как видит игрок: «12 клеток: −36» сходится в уме.
	var whole: int = roundi(tiles)
	# «Мягкие подушечки» (Perks): не ушибает падение с высоты побольше.
	var safe: float = Perks.fall_safe(perks, Balance.FALL_SAFE_TILES)
	if float(whole) <= safe or invuln > 0.0:
		# Подарок сработал: без него с такой высоты котик ушибся бы.
		if float(whole) > Balance.FALL_SAFE_TILES and invuln <= 0.0:
			_notify(Tr.pack("Мягкие подушечки: с %d клеток — и ни царапинки!", [whole]), GIFT_COLOR,
					Perks.icon_of(Perks.index_of(Perks.PADS)))
		return
	# Резина смягчает: безопасная высота больше, урон за клетку меньше — по толщине слоя.
	var layers: int = rubber_under(reach)
	if layers > 0:
		var soft: float = maxf(float(Balance.RUBBER_SAFE_TILES[layers - 1]), safe)
		var hard_dmg: float = (float(whole) - safe) * Balance.FALL_DMG_PER_TILE * WorldPack.fall_damage()
		var soft_dmg: float = (float(whole) - soft) * Balance.FALL_DMG_PER_TILE * Balance.RUBBER_FALL_K * WorldPack.fall_damage()
		if soft_dmg <= 0.0:
			if not _bounce_air and hard_dmg > 0.0:
				_notify(Tr.pack("Резина мягкая — с %d клеток, и ни царапинки!", [whole]), Color(0.85, 0.82, 1.0), IDs.I.RUBBER)
			return
		last_fall_damage = soft_dmg
		damage(soft_dmg, Vector2.ZERO, "fall")
		_sfx_here("hit", -8.0, 0.8)
		if not dead:
			_notify(Tr.pack("Резина смягчила: с %d клеток −%d здоровья вместо −%d", [whole, int(soft_dmg), int(hard_dmg)]),
					Color(1.0, 0.8, 0.7), IDs.I.RUBBER)
		return
	if on_cap():
		_notify("Шляпка гриба мягкая — и ни царапинки!", Color(0.95, 0.8, 1.0))
		return
	# Улица Мурграда в пещере: туда спускаются по колодцу или падают со свода, раскопав его.
	if World.village_soft(World.world_to_cell(global_position + Vector2(0.0, body.y * 0.5 + 2.0))):
		_notify("Мох Мурграда мягкий — и ни царапинки!", Color(0.95, 0.8, 1.0))
		return
	# Двор у Большого дерева (ADR-012): под кроной — опавшая листва. С домика, крыши и
	# макушки падают все, а у дома новичок в первую минуту гибнуть не должен.
	if World.yard_soft(World.world_to_cell(global_position + Vector2(0.0, body.y * 0.5 + 2.0))):
		_notify("Под Большим деревом мягко: листва — и ни царапинки!", Color(0.8, 1.0, 0.85))
		return
	if _soft_ski_landing():
		ski_soft_landings += 1
		_notify(Tr.pack("Мягкая посадка на склон с %d клеток — вот это прыжок!", [whole]), Color(0.75, 0.95, 1.0))
		return
	var dmg: float = (float(whole) - safe) * Balance.FALL_DMG_PER_TILE * WorldPack.fall_damage()
	if dmg <= 0.0:
		return
	last_fall_damage = dmg
	damage(dmg, Vector2.ZERO, "fall")
	_sfx_here("hit", -4.0, 0.7)
	if not dead:
		_notify(Tr.pack("Ой! Падение с высоты %d клеток: −%d здоровья", [whole, int(dmg)]), Color(1.0, 0.7, 0.6))


## Поймать рыбку или рачка в озере (E рядом). Живность у каждого своя — ловим у себя.
func _critter_input() -> void:
	if not _net_view() or World.water_life == null or not is_instance_valid(World.water_life):
		return
	var e: bool = _key(KEY_E)
	var fresh: bool = e and not _critter_e_prev
	_critter_e_prev = e
	if not fresh or _e_took or house != null:
		return
	var i: int = World.water_life.near(global_position)
	if i < 0:
		return
	var line: String = World.water_life.catch(i, self)
	if line != "":
		_notify(line, Color(0.7, 0.9, 1.0))
	_sfx_self("pickup", -8.0, 1.6)
	_e_used = true
	_e_took = true


var _critter_e_prev: bool = false
## Это нажатие E уже забрал свой вид героя (дверь домика, вещь в нём, рыбка).
var _e_took: bool = false
var _talk_e_prev: bool = false


## Позвонить в колокольчик двора (ADR-012, этап Д3б): «динь-дон» слышат все рядом, колокольчик
## качается, Пушок-сосед на крыльце просыпается и зовёт к себе. Крыльцо — на десять клеток выше:
## облачко над ним с земли не видно, поэтому его слова приходят и строкой — тому, кто звонил.
func _ring_bell(b) -> void:
	if b == null or not is_instance_valid(b):
		return
	if Game.knock.ring(self, b as YardBell):   # снизу стучат, ответ или подарок (пролог истории)
		return
	if (b as YardBell).ring():
		_notify(Village.note_pack(Village.NEIGHBOUR, YardNeighbour.BELL_WAKE), Color(1.0, 0.92, 0.75))
	_sfx_here("gondola_bell", -6.0, randf_range(1.05, 1.2))


## Фонтан желаний: смена, в которую герой уже пил и загадывал желание (раз за смену).
var fountain_drink_day: int = -1
var fountain_wish_day: int = -1


## Фонтан желаний (считает тот, у кого герой: одиночная, хост для героя клиента).
## С цветком в руке — бросить цветок и загадать желание: подарок крылатой кошки и радуга.
## Иначе — попить (раз за смену: бодрит и лечит) или, если уже пил, побрызгаться.
func _fountain_interact(fn) -> void:
	if fn == null or not is_instance_valid(fn):
		return
	var day: int = Game.day_number
	var sel: ItemStack = inv.selected_stack()
	var pos: Vector2 = (fn as VillageFountain).pool_center()
	if not sel.is_empty() and sel.id == IDs.I.FLOWER:
		if fountain_wish_day == day:
			_notify("Сегодня желание уже загадано. Крылатая кошка ждёт тебя завтра!", Color(0.85, 0.9, 1.0))
			_fx(NetCodec.Fx.FOUNTAIN, pos, (VillageFountain.Ev.SPLASH << 4) | World.fountain_flowers)
			return
		fountain_wish_day = day
		inv.remove_at(inv.selected, 1)
		var n: int = mini(World.fountain_flowers + 1, VillageFountain.MAX_FLOWERS)
		var who: int = hash(nick) if nick != "" else int(peer_id)
		var gift: Array = VillageFountain.wish_gift(int(World.world_seed), day, who, World.biome)
		var big: bool = int(gift[0]) == 0 and int(gift[1]) >= 5
		_fx(NetCodec.Fx.FOUNTAIN, pos, ((VillageFountain.Ev.RAINBOW if big else VillageFountain.Ev.WISH) << 4) | n)
		_sfx_here("cat_meow", -4.0, 1.25)
		var what: String
		if int(gift[0]) == 0:
			Game.give_fish(self, int(gift[1]), "", 0, "fountain")
			what = Tr.pack("рыбки ×%d", [int(gift[1])])
		else:
			var left: int = inv.add(int(gift[0]), int(gift[1]))
			if left > 0:
				ItemEntity.drop(int(gift[0]), left, global_position)
			what = Tr.pack("%s ×%d", [Tr.word(DB.item_name(int(gift[0]))), int(gift[1])])
		if big:
			_notify(Tr.pack("Радуга! Крылатая кошка расправила крылья — желание сбылось: %s!", [what]),
					Color(1.0, 0.9, 0.5), IDs.I.FLOWER)
		else:
			_notify(Tr.pack("Цветок поплыл по воде… Крылатая кошка подмигнула: %s. Желание сбудется!", [what]),
					Color(1.0, 0.85, 0.95), IDs.I.FLOWER)
		_village_cheer(pos)
		return
	if fountain_drink_day != day:
		fountain_drink_day = day
		var tired_off: float = minf(Balance.FOUNTAIN_DRINK_FATIGUE, fatigue)
		fatigue -= tired_off
		hp = minf(max_hp(), hp + Balance.FOUNTAIN_DRINK_HEAL)
		_fx(NetCodec.Fx.FOUNTAIN, pos, (VillageFountain.Ev.DRINK << 4) | World.fountain_flowers)
		_sfx_here("pickup", -8.0, 0.8)
		_notify(Tr.pack("Котик попил из фонтана — свежо! Бодрость и +%d здоровья. С цветком в руке — загадай желание",
				[int(Balance.FOUNTAIN_DRINK_HEAL)]), Color(0.7, 0.9, 1.0))
		return
	_fx(NetCodec.Fx.FOUNTAIN, pos, (VillageFountain.Ev.SPLASH << 4) | World.fountain_flowers)
	_sfx_here("pickup", -10.0, 1.6)
	_notify("Котик сунул лапку в воду — брызги! Брр, мокро. Попить снова можно завтра", Color(0.75, 0.9, 1.0))


## Что говорит житель у фонтана, когда загадали желание (переводит _village_cheer).
# i18n: таблица
const FOUNTAIN_CHEERS: Array[String] = ["Мур! Желание обязательно сбудется!", "Ой, радуга! Крылатая кошка тебя любит!",
		"Желание загадано? Только никому не говори!"]


## Жители рядом радуются желанию: ближний к фонтану говорит облачком.
func _village_cheer(at: Vector2) -> void:
	var best = null
	var best_d: float = 220.0
	for c in World.village_npcs:
		if c != null and is_instance_valid(c) and (c as Node2D).global_position.distance_to(at) < best_d:
			best_d = (c as Node2D).global_position.distance_to(at)
			best = c
	if best != null and best.has_method("say"):
		best.say(tr(FOUNTAIN_CHEERS[randi() % FOUNTAIN_CHEERS.size()]))


## Могилка (Graves): с цветком в руке — положить цветок, иначе — прочитать надпись.
## Считает тот, у кого герой (одиночная, хост для героя клиента): цветок тратится здесь,
## надпись приходит владельцу уведомлением.
func _grave_interact(i: int) -> void:
	if i < 0 or i >= World.graves.size():
		return
	var rec: Dictionary = World.graves[i]
	var sel: ItemStack = inv.selected_stack()
	if not sel.is_empty() and sel.id == IDs.I.FLOWER:
		if World.grave_flower(i):
			inv.remove_at(inv.selected, 1)
			_notify(Tr.pack("Цветок лёг на могилку %s. Мур!", [String(rec["nick"])]), Color(1.0, 0.8, 0.9))
			_sfx_here("pickup", -10.0, 1.3)
		else:
			_notify(Tr.pack("На могилке %s уже полно цветов.", [String(rec["nick"])]), Color(1.0, 0.85, 0.75))
		return
	var lines: Array = Graves.epitaph_pack(rec)
	_notify(Tr.join(lines.slice(0, 2), ". "), Color(0.9, 0.88, 1.0))
	_notify(Tr.join(lines.slice(2), " "), Color(0.8, 0.8, 0.95))


## Столько секунд свежая реплика жителя держится под быстрыми нажатиями E: ребёнок жал шесть
## раз за две секунды (запись 21.12.2026) и пролистал и просьбу, и дорогу в Мурград.
const TALK_READ: float = 3.0
## Чья реплика — ответ на разговор этого героя, и какая: облачко с другими словами (позвонили
## в колокольчик, отдали пас) разговору не мешает.
var _talk_with: Node2D = null
var _talk_said: String = ""


## Житель npc только что ответил этому герою, и ответ ещё не прочесть — новое нажатие его не
## сменит. Принёс то, о чём просили, — ждать нечего.
func _talk_waits(npc, npc_i: int) -> bool:
	if npc == null or not is_instance_valid(npc) or npc != _talk_with or String(npc.say_text) != _talk_said:
		return false
	var left: float = float(npc.say_t)
	if left <= 0.0 or float(npc.SAY_TIME) - left >= TALK_READ:
		return false
	if npc_i == Village.NEIGHBOUR:
		return YardNeighbour.marker_for(inv) != "?"
	return not Village.brings(Game.village, npc_i, inv)


func _talk_note(npc) -> void:
	_talk_with = npc
	_talk_said = String(npc.say_text)


## Клиент: разговор с жителем Мурграда. Котики гуляют у каждого свои, поэтому жителя
## выбирает сам клиент (по своей картинке и подсказке «[E] — поговорить») и шлёт хосту
## InvOp.TALK; хост принимает задание и отвечает репликой — она встаёт облачком над
## жителем здесь и приходит уведомлением.
func _talk_input() -> void:
	if net_role != NetRole.OWNER:
		return
	var e: bool = _key(KEY_E)
	var fresh: bool = e and not _talk_e_prev
	_talk_e_prev = e
	if not fresh or _e_took or dead or _ui_blocking():
		return
	var tg: Dictionary = interact_target()
	# Колокольчик двора: качается и будит Пушка у клиента сам, звон пришлёт хост (его прокси
	# звонит тем же нажатием E). Снизу стучат или ждёт подарок — ответ покажет хост (Knock.on_fx).
	if String(tg.get("kind", "")) == ET_BELL:
		var b = tg.get("node")
		if b != null and is_instance_valid(b):
			if Game.knock.takes_bell():
				(b as YardBell).rings += 1
			else:
				(b as YardBell).ring()
		return
	# Мяу-пианино: ноту сыграет хост, а роща за озером отвечает у того, кто нажал (StarEcho).
	if tg.get("node") is MeowPiano and is_instance_valid(Game.star_echo):
		Game.star_echo.piano_note(tg["node"], self)
		return
	if String(tg.get("kind", "")) != ET_CAT:
		return
	var npc_i: int = int(tg.get("npc", -1))
	if npc_i < 0:
		return
	var npc = tg.get("node")
	_sfx_self("cat_meow", -10.0, randf_range(1.1, 1.35))
	if _talk_waits(npc, npc_i):
		return
	InvOps.send(NetCodec.InvOp.TALK, {"npc": npc_i}, func(ok: bool, line: String) -> void:
		if ok and line != "" and npc != null and is_instance_valid(npc):
			npc.say(line)
			_talk_note(npc))


## Хост: разговор героя клиента с жителем npc_i (InvOp.TALK). Житель выбран у клиента —
## хост проверяет только, что герой у его места или у его домика (в гостях герой клиента
## стоит в комнате над домиком). Реплика — уведомлением владельцу и в ответе команды.
const NET_TALK_REACH: float = 160.0
const NET_HOUSE_REACH: float = 400.0


func net_talk(npc_i: int) -> String:
	if npc_i == Village.NEIGHBOUR:
		return _net_neighbour_talk()
	if dead or npc_i < 0 or npc_i >= World.village_npcs.size():
		return ""
	var npc = World.village_npcs[npc_i]
	if npc == null or not is_instance_valid(npc) or not _near_village_place(npc_i, npc.home):
		return ""
	var line: String = Game.village_talk(self, npc_i)
	if line != "":
		# Реплика — ключ или Tr.pack: имя и слова переведёт тот, кто прочтёт.
		_notify(Village.note_pack(npc_i, line), Color(1.0, 0.92, 0.75))
		# Житель отвечает облачком и у хоста: стоящий рядом товарищ видит разговор.
		npc.say(line)
	return line


## Хост: разговор героя клиента с Пушком-соседом (ADR-012, этап Д3б). Сосед один, на крыльце
## домика у Большого дерева: хост проверяет, что герой рядом с ним.
func _net_neighbour_talk() -> String:
	var nb = World.yard_neighbour
	if dead or nb == null or not is_instance_valid(nb) or not (nb as Node2D).visible \
			or global_position.distance_to((nb as Node2D).global_position) > NET_TALK_REACH:
		return ""
	var line: String = Game.village_talk(self, Village.NEIGHBOUR)
	if line != "":
		_notify(Village.note_pack(Village.NEIGHBOUR, line), Color(1.0, 0.92, 0.75))
		nb.say(line)
	return line


## Хост: герой клиента вздремнул на лежанке в домике жителя npc_i. 0xFF — в доме без
## хозяина-жителя: в своём, у горожанина или в пекарне. Такой дом хост узнаёт по месту героя:
## карта дома лежит у его двери (World.house_around). Раньше 0xFF значило только свой дом, и
## сон в доме Города котиков героя клиента не лечил.
func net_nap(npc_i: int) -> String:
	var h = World.house_of(-1 if npc_i == 0xFF else npc_i)
	var near: bool = h != null and global_position.distance_to(h.door_pos()) <= NET_HOUSE_REACH
	if not near and npc_i == 0xFF:
		near = World.house_around(global_position) != null
	if dead or not near:
		return ""
	# Лежанка в домике — сон, как у своей (быстро и лечит); прокси лежит у двери.
	if not sleep_on_bed(Vector2.INF):
		return ""
	return "nap"


func _near_village_place(npc_i: int, home: Vector2) -> bool:
	if global_position.distance_to(home) < NET_TALK_REACH:
		return true
	var h = World.house_of(npc_i)
	return h != null and global_position.distance_to(h.door_pos()) < NET_HOUSE_REACH


## Держимся за лиану (World.liana_at): схватились — W или S у лианы; висим, пока
## лиана рядом и не нажат пробел.
var _liana_hold: bool = false


## Котик держится за лиану (сенсорный слой: на лиане джойстик ведёт вверх-вниз).
func on_liana() -> bool:
	return _liana_hold


## Можно ли сойти с лианы в сторону side. В соседнем столбце под лапами, не дальше безопасного
## падения, есть земля или вода (или стена — в неё не шагнуть). Или через клетку: лиана
## звездочёта висит через клетку от края его островка, и шаг к островку перелетает эту клетку —
## но только если верх опоры там ниже лап хотя бы на LIANA_GAP_CLEAR. На уровне края островка
## опора через клетку — это его бок: котик бился о него и падал в щель с двадцати клеток (−84
## здоровья в главе 1, плейтест на телефоне, #1405).
func _liana_side_safe(side: int) -> bool:
	var near: Vector2i = World.world_to_cell(global_position + Vector2(float(side * World.TILE), body.y * 0.5))
	if _support_below(near) >= 0:
		return true
	var far: Vector2i = World.world_to_cell(global_position + Vector2(float(side * 2 * World.TILE), body.y * 0.5))
	var k: int = _support_below(far)
	if k < 0:
		return false
	var top: float = float((far.y + k) * World.TILE)
	return top - (global_position.y + body.y * 0.5) >= LIANA_GAP_CLEAR


## Насколько верх опоры за щелью в клетку должен быть ниже лап, чтобы шаг с лианы её перелетел,
## px. Щель — 16 px, до края опоры котику ещё ~3 px; со скоростью шага за это время он опускается
## на 6–12 px.
const LIANA_GAP_CLEAR: float = 12.0


## Первая клетка с землёй или водой под клеткой cell (0 — она сама), не дальше безопасного
## падения; −1 — нет такой.
func _support_below(cell: Vector2i) -> int:
	for k in int(Balance.FALL_SAFE_TILES) + 1:
		var c: Vector2i = cell + Vector2i(0, k)
		if World.is_solid_cell(c) or World.get_tile_v(c) == IDs.T.WATER:
			return k
	return -1


## Скорость, с которой котик, пока лезет, подтягивается к середине столбца лианы, px/с.
## Клетка — 16 px, котик — 12: от края клетки до середины он доезжает за десятую секунды.
const LIANA_PULL: float = 60.0


## Скорость по x, которая за этот кадр ведёт котика к середине столбца его лианы (не
## быстрее LIANA_PULL). Посередине он шире проёма не бывает: 12 px в клетке 16.
func _liana_pull(dt: float) -> float:
	var mid: float = World.cell_to_world(World.world_to_cell(global_position)).x
	var off: float = mid - global_position.x
	if dt <= 0.0 or absf(off) < 0.05:
		return 0.0
	return clampf(off / dt, -LIANA_PULL, LIANA_PULL)


## Лиана под лапой: тело котика пересекает её клетку — за неё можно взяться.
func liana_here() -> bool:
	return World.liana_at(global_position) or World.liana_at(global_position + Vector2(0.0, -body.y * 0.4)) \
			or World.liana_at(global_position + Vector2(0.0, body.y * 0.45))


func _liana_grab(space_fresh: bool) -> bool:
	if not liana_here() or _stun > 0.0 or gliding or is_ball():   # у мячика лапок нет (§ 18)
		_liana_hold = false
		return false
	if space_fresh and _liana_hold:
		_liana_hold = false
		vel.y = JUMP_VELOCITY * 0.75
		return false
	var up: bool = _key(KEY_W) or _key(KEY_UP)
	var down: bool = _key(KEY_S) or _key(KEY_DOWN)
	# «Вверх» — это ещё и прыжок. Котик бежит и прыгает мимо лианы у самой земли — не хватается:
	# «вверх» вместе с «вбок» здесь прыжок, а не «лезть». Лиана Большого дерева висит посреди
	# лагеря, и каждый прыжок на бегу уносил бы на макушку. Стоя под лианой — «вверх», и полез.
	# Высоко над землёй лиана ловит по-прежнему: там промах — падение.
	var passing: bool = up and not down and not _liana_hold and _side_key() and _ground_near()
	if (up or down) and not passing:
		_liana_hold = true
	if on_ground and down and not _liana_off_edge():
		_liana_hold = false
	# У самой земли «вбок» без «вверх» и «вниз» — сойти с лианы и пойти (на телефоне — и на
	# ступеньку запрыгнуть). Раньше котик, спустившись до настила и отпустив «вниз», так и висел:
	# вбок его гасило, как на высоте, а за фонарь у лианы он не запрыгивал (плейтест двора на
	# телефоне, декабрь 2026).
	if _liana_hold and not up and not down and _side_key() and _feet_down():
		_liana_hold = false
	return _liana_hold


## Котик зацепился боком за край обрыва, а под серединой — лиана: «вниз» берётся за неё и тянет с
## края. Раньше край считался землёй, «вниз» лиану отпускало, и котик стоял у верха лианы острова
## Мурграда, пока не шагал дальше — и не падал с восемнадцати клеток («Снег», сид 4242, #1516).
func _liana_off_edge() -> bool:
	return on_ground and not on_ledge and World.liana_at(global_position + Vector2(0.0, body.y * 0.5 + 2.0))


## Под лапами не дальше полклетки твёрдое: котик висит на лиане у самой земли (или стоит).
## Полклетки — ребёнок отпускает джойстик чуть раньше, чем лапы коснутся настила.
func _feet_down() -> bool:
	return World.is_solid_cell(World.world_to_cell(global_position + Vector2(0.0, body.y * 0.5 + float(World.TILE) * 0.5)))


## Зажато «влево» или «вправо» (одно из двух).
func _side_key() -> bool:
	return (_key(KEY_A) or _key(KEY_LEFT)) != (_key(KEY_D) or _key(KEY_RIGHT))


## Под лапами, не дальше безопасного падения, есть земля или вода.
func _ground_near() -> bool:
	var feet: Vector2i = World.world_to_cell(global_position + Vector2(0.0, body.y * 0.5))
	for k in int(Balance.FALL_SAFE_TILES) + 1:
		var c: Vector2i = feet + Vector2i(0, k)
		if World.is_solid_cell(c) or World.get_tile_v(c) == IDs.T.WATER:
			return true
	return false


## Котик стоит на земле под лианой, которая висит до самой земли: «вверх» — и полез. По этому
## HUD рисует метку над лианой, а джойстик телефона держит котика прямо.
func under_liana() -> bool:
	return on_ground and World.liana_at(global_position + Vector2(0.0, body.y * 0.45))


## Элитры в рюкзаке. У марионетки рюкзака нет — бит строки STATE.
func has_elytra() -> bool:
	if net_role == NetRole.PUPPET:
		return net_elytra
	return inv != null and inv.count_of(IDs.I.ELYTRA) > 0


## Кирка-коготь (docs/cats.md): ступень лучшей кирки в рюкзаке, 1…3; 0 — кирки нет. В лапу
## её не берут — работает из любой ячейки, как элитры. У марионетки рюкзака нет — ступень
## приходит в строке STATE.
func pick_tier() -> int:
	if net_role == NetRole.PUPPET:
		return net_pick
	if inv == null:
		return 0
	var best: int = 0
	for id in Balance.CLAW_PICKS:
		if inv.count_of(int(id)) > 0:
			best = maxi(best, Balance.pick_tier(int(id)))
	return best


## Во сколько раз кирка-коготь ускоряет копку (без кирки — ×1).
func tool_k() -> float:
	return Balance.pick_k(pick_tier())


## Скорость копки героя: усталость, навык «Острые коготки» и кирка-коготь. Клетка твёрдости
## hard копается hard / dig_k() секунд (не быстрее 0,15 / dig_k()).
func dig_k() -> float:
	return fatigue_work_k() * Skills.dig_k(skills) * tool_k()


## Можно ли держать крылья открытыми: не оглушён, не в воде и лаве, не в гондоле. Раньше ракета в
## гондоле раскрывала крылья прямо в кабинке, и пламя за спиной горело, пока котик не выйдет.
func _can_glide() -> bool:
	if _stun > 0.0 or dead or riding >= 0 or net_ride or is_mouse() or is_snail() or is_ball():
		return false
	return not DB.is_liquid(World.get_tile_v(World.world_to_cell(global_position)))


## Раскрыть крылья: скорость и наклон берём из текущего движения.
func _open_wings() -> void:
	gliding = true
	climbing = false
	_stalled = false
	boost_t = 0.0   # дверь домика, гондола и гибель обрывают прежний рывок без _close_wings
	_jump_buffer = 0.0
	if absf(vel.x) > 1.0:
		facing = 1 if vel.x > 0.0 else -1
	_glide_speed = maxf(vel.length(), Balance.GLIDE_STALL + 30.0)
	glide_pitch = clampf(atan2(vel.y, maxf(absf(vel.x), 1.0)),
			-Balance.GLIDE_PITCH_CLIMB, Balance.GLIDE_PITCH_DIVE)
	_sfx_self("pickup", -9.0, 0.55)


func _close_wings() -> void:
	if not gliding:
		return
	gliding = false
	_ledge_from = -INF   # сложил крылья над крышей — встанет на неё (ADR-026)
	_stalled = false
	boost_t = 0.0
	_sfx_self("place", -16.0, 0.7)


## Планирование: скорость вдоль траектории растёт в пике и тает при наборе высоты.
## W/↑ — нос вверх, S/↓ — пике, A/D против взгляда — разворот (часть скорости теряется).
func _glide(dt: float, move_dir: float) -> void:
	var up: bool = _key(KEY_W) or _key(KEY_UP)
	var down: bool = _key(KEY_S) or _key(KEY_DOWN)
	if absf(move_dir) > 0.01 and int(signf(move_dir)) != facing:
		facing = int(signf(move_dir))
		_glide_speed *= Balance.GLIDE_TURN_KEEP
	# Фейерверк: тяга вдоль носа, нос сам идёт вверх, сваливания нет. Над миром
	# (выше FIREWORK_CEILING клеток) тяга гаснет — в космос котик не улетит.
	var boost: bool = boost_t > 0.0
	boost_t = maxf(0.0, boost_t - dt)
	if boost:
		_stalled = false
	elif _glide_speed < Balance.GLIDE_STALL:
		_stalled = true
	elif _glide_speed > Balance.GLIDE_STALL * 1.8:
		_stalled = false
	var target: float = Balance.GLIDE_PITCH
	if down:
		target = Balance.GLIDE_PITCH_DIVE
	elif up:
		target = -(Balance.FIREWORK_PITCH_CLIMB if boost else Balance.GLIDE_PITCH_CLIMB)
	elif boost:
		target = -Balance.FIREWORK_PITCH
	if _stalled:
		target = maxf(target, Balance.GLIDE_PITCH_DIVE * 0.8)
	glide_pitch = move_toward(glide_pitch, target, Balance.GLIDE_PITCH_RATE * dt)
	var acc: float = Balance.GLIDE_GRAVITY * sin(glide_pitch) - Balance.GLIDE_DRAG * _glide_speed
	var cap: float = Balance.GLIDE_MAX_SPEED
	if boost and global_position.y > -Balance.FIREWORK_CEILING * float(World.TILE):
		acc += Balance.FIREWORK_THRUST
		cap = Balance.FIREWORK_MAX_SPEED
	# После рывка скорость выше потолка планирования не срезается разом — её съедает
	# сопротивление.
	cap = maxf(cap, minf(_glide_speed, Balance.FIREWORK_MAX_SPEED))
	_glide_speed = clampf(_glide_speed + acc * dt, 0.0, cap)
	vel = Vector2(float(facing) * cos(glide_pitch), sin(glide_pitch)) * _glide_speed
	var res: Dictionary = World.move_hero(global_position, vel * dt, body)
	global_position = res["position"]
	on_ground = false
	if res["hit_y"]:
		if vel.y > 0.0:
			# Сели: крылья складываются, разбег гаснет трением.
			on_ground = true
			vel.y = 0.0
			_close_wings()
		else:
			# Потолок: нос вниз, часть скорости в удар.
			vel.y = 0.0
			glide_pitch = maxf(glide_pitch, 0.35)
			_glide_speed *= 0.7
	if res["hit_x"]:
		# Врезались в стену: крылья складываются, падаем (урона нет — игра детская).
		# На фейерверке вверх — скользим по стене дальше: ракета вытаскивает на уступ.
		vel.x = 0.0
		if not (boost and vel.y < 0.0):
			_close_wings()
	_coyote = COYOTE_TIME if on_ground else 0.0
	in_hole = false
	noise = maxf(noise, NOISE_WALK)


## Фейерверк: F (из любого места рюкзака) или ПКМ с ним в руке. С элитрами — рывок
## (с земли — подскок и крылья носом вверх), без них — салют. Ракету тратит авторитет
## (свой герой, прокси хоста), рывок считает тот, кто двигает героя (свой, владелец
## у клиента): у клиента рывок не ждёт ответа хоста.
func _firework_input(dt: float) -> void:
	_fw_cd = maxf(0.0, _fw_cd - dt)
	var sel: ItemStack = inv.selected_stack()
	var in_hand: bool = not sel.is_empty() and sel.id == IDs.I.FIREWORK
	var f_key: bool = _key(KEY_F)
	var down: bool = f_key or (in_hand and _mouse_down(MOUSE_BUTTON_RIGHT))
	var fresh: bool = down and not _fw_prev
	_fw_prev = down
	if not fresh or _fw_cd > 0.0 or house != null:
		return
	if _ui_blocking() or _end_screen_open():
		return
	if inv.count_of(IDs.I.FIREWORK) <= 0:
		if f_key and _net_view() and has_elytra():
			_notify("Фейерверков нет. Уголь + цветок — два фейерверка", Color(1.0, 0.8, 0.6), IDs.I.FIREWORK)
		return
	_fw_cd = Balance.FIREWORK_COOLDOWN
	var fly: bool = has_elytra() and _can_glide()
	if net_role == NetRole.LOCAL or net_role == NetRole.PROXY:
		if in_hand:
			inv.remove_at(inv.selected, 1)
		else:
			inv.remove_id(IDs.I.FIREWORK, 1)
		fireworks_used += 1
		if fly:
			boost_t = Balance.FIREWORK_TIME
			_sfx_here("firework_whoosh", -4.0, 1.15)
		else:
			_salute()
	if fly and (net_role == NetRole.LOCAL or net_role == NetRole.OWNER):
		_firework_boost()


## Сколько фейерверков истратил этот герой (сценарии, сводка).
var fireworks_used: int = 0


## Рывок на фейерверке (свой герой, владелец): с земли — подскок и крылья, в воздухе —
## крылья, если сложены; тяга — в _glide, пока идёт boost_t.
func _firework_boost() -> void:
	if not gliding:
		if on_ground or _coyote > 0.0:
			crouch = CROUCH_TIME
			vel.y = minf(vel.y, JUMP_VELOCITY * 0.8)
			on_ground = false
			_coyote = 0.0
		_open_wings()
		# С земли — круто вверх, как ракета: у стены или холма крыло не упрётся сразу.
		var steep: float = Balance.FIREWORK_PITCH_CLIMB if on_ground or vel.y < 0.0 else Balance.FIREWORK_PITCH
		glide_pitch = minf(glide_pitch, -steep)
		_glide_speed = maxf(_glide_speed, Balance.GLIDE_STALL * 2.0)
	boost_t = Balance.FIREWORK_TIME
	if UI.fireworks != null and is_instance_valid(UI.fireworks):
		UI.fireworks.puff(global_position + Vector2(0.0, 4.0), vel)


## Салют без элитр (или в воде): ракета из лап вверх, хлопок — у всех в сети.
func _salute() -> void:
	_fx(NetCodec.Fx.FIREWORK, global_position + Vector2(float(facing) * 4.0, -body.y * 0.5), randi() & 0xFF)
	_sfx_here("firework_whoosh", -6.0, 0.95)


## Летит ли герой на фейерверке (след искр). Марионетка — бит PF2_BOOST.
func boosting() -> bool:
	if net_role == NetRole.PUPPET:
		return net_boost and gliding
	return boost_t > 0.0 and gliding


## След искр за спиной в рывке: рисует каждый процесс сам (свой, прокси, марионетка).
func _tick_firework_trail(dt: float) -> void:
	if not boosting() or UI.fireworks == null or not is_instance_valid(UI.fireworks):
		_fw_trail_acc = 0.0
		return
	_fw_trail_acc += dt
	while _fw_trail_acc >= 0.025:
		_fw_trail_acc -= 0.025
		UI.fireworks.trail(global_position + Vector2(-float(facing) * 5.0, 3.0), vel)


## ------------------------------------------------------------------ УСТАЛОСТЬ И СОН
## Хотелка детей: котику нужно спать. Копит тот, кто считает здоровье (свой герой,
## прокси хоста). Устал — зевает и подсказка; очень устал — медленнее; на пределе
## валится с ног и спит на земле. Лежанка (своя постройка или в домике Мурграда) —
## сон быстрее и лечит. Вишня и другие плоды чуть-чуть бодрят (Balance.FATIGUE_FOOD).
func _tick_fatigue(dt: float) -> void:
	_sleep_note_cd = maxf(0.0, _sleep_note_cd - dt)
	var on: bool = Game.fatigue_on()
	if sleeping:
		var rate: float = Balance.SLEEP_BED_RATE if sleep_bed else Balance.SLEEP_GROUND_RATE
		fatigue = maxf(0.0, fatigue - rate * dt)
		if sleep_bed and hp < max_hp():
			hp = minf(max_hp(), hp + Balance.SLEEP_BED_HEAL * dt)
			if int(hp) != _hp_said:
				_hp_said = int(hp)
		var rested: bool = (fatigue <= 0.0 and hp >= max_hp()) if sleep_bed \
				else (fatigue <= Balance.SLEEP_GROUND_WAKE or not on)
		if rested:
			wake_up(true)
		return
	if not on:
		fatigue = 0.0
		_fatigue_said = 0
		return
	var gain: float = Balance.FATIGUE_BASE
	var moving: bool = absf(vel.x) > MOVE_EPS
	if moving:
		gain += Balance.FATIGUE_MOVE
	if (moving and _key(KEY_SHIFT)) or mining_progress > 0.0 or _chop_t > 0.0 or in_water() \
			or climbing or _liana_hold or slash_cd > 0.0:
		gain += Balance.FATIGUE_WORK
	if Game.play_clock():
		gain *= Balance.PLAY_FATIGUE_K
	if Game.is_night():
		gain *= Balance.FATIGUE_NIGHT_K
	fatigue = minf(Balance.FATIGUE_MAX, fatigue + gain * WorldPack.fatigue() * Skills.fatigue_k(skills) * dt)
	_fatigue_notes()
	if fatigue >= Balance.FATIGUE_MAX and _can_collapse():
		_collapse()


## Подсказки по порогам: один раз на «устал» и один раз на «валится с ног».
func _fatigue_notes() -> void:
	if fatigue < Balance.FATIGUE_TIRED - 10.0:
		_fatigue_said = 0
		return
	if _fatigue_said < 1 and fatigue >= Balance.FATIGUE_TIRED:
		_fatigue_said = 1
		_notify("Котик устал и зевает. Пора спать: лежанка (E) или домик в Мурграде. Вишня чуть-чуть бодрит",
				Color(0.75, 0.8, 1.0), IDs.I.CAT_BED)
	elif _fatigue_said < 2 and fatigue >= Balance.FATIGUE_EXHAUSTED:
		_fatigue_said = 2
		_notify("Котик засыпает на ходу! Ещё чуть-чуть — и уснёт прямо тут", Color(1.0, 0.75, 0.6), IDs.I.CAT_BED)


## Свалиться можно на земле: в воде, на лиане и в полёте — терпит до земли.
func _can_collapse() -> bool:
	return on_ground and not in_water() and not gliding and not climbing and not _liana_hold \
			and house == null and not dead


## Котик свалился с ног и уснул на месте (медленно, встанет сам, не выспавшись).
func _collapse() -> void:
	_begin_sleep(false)
	sleep_anim = 0.0   # валится с ног — падение рисуется
	_notify("Котик свалился с ног и уснул… Zzz. На лежанке выспаться быстрее и безопаснее",
			Color(0.8, 0.8, 1.0), IDs.I.CAT_BED)
	_sfx_here("place", -6.0, 0.55)


## Сон ночь не пропускает: строка тому, кто впервые лёг в сумерках или ночью.
const NIGHT_SLEEP_NOTE: String = "Ночь не проспать: время идёт как шло. Лежанка снимает усталость и лечит"   # i18n: таблица — переводит сток (Game.notify)


## Уснуть на лежанке в точке at (ступни): своя постройка или лежанка в домике.
## false — не уснул (бодрый и здоровый, уже спит, погиб).
func sleep_on_bed(at: Vector2) -> bool:
	if dead:
		return false
	if sleeping:
		return true
	if fatigue < Balance.SLEEP_MIN and hp >= max_hp():
		_notify("Котик ещё бодрый — спать не хочется. Приходи, когда устанет!", Color(0.85, 0.9, 1.0))
		return false
	if at != Vector2.INF and (net_role == NetRole.LOCAL or net_role == NetRole.OWNER):
		global_position = at
	_begin_sleep(true)
	if net_role == NetRole.OWNER:
		_sleep_hold_t = 1.5   # хост подтвердит сон пакетом OWN чуть позже
	sleep_anim = 1.0   # на лежанку ложатся, а не валятся
	var how: String = Tr.word("прыжок") if uses_touch() else Tr.word("пробел")
	_notify(Tr.pack("Мур-р… Котик уснул на лежанке. Проснуться — %s", [how]), Color(0.85, 0.85, 1.0), IDs.I.CAT_BED)
	# В Minecraft кровать пропускает ночь — у нас нет: ночью базу защищают. Говорим об этом
	# один раз, когда котик впервые лёг в сумерках или ночью (docs/kids-controls.md § 4).
	if (Game.is_night() or Game.is_dusk()) and not has_meta("night_sleep_told"):
		set_meta("night_sleep_told", true)
		_notify(NIGHT_SLEEP_NOTE, Color(0.8, 0.85, 1.0), IDs.I.CAT_BED)
	return true


func _begin_sleep(bed: bool) -> void:
	sleeping = true
	sleep_bed = bed
	vel = Vector2.ZERO
	mining_progress = 0.0
	mining_cell = Vector2i(-1, -1)
	task_progress = 0.0
	_wake_prev = true   # зажатая клавиша не будит в тот же кадр
	_hp_said = int(hp)
	if gliding:
		_close_wings()


## Проснуться. rested — выспался сам (не разбудили и не встал раньше).
func wake_up(rested: bool) -> void:
	if not sleeping:
		return
	var was_bed: bool = sleep_bed
	sleeping = false
	sleep_bed = false
	_sleep_hold_t = 0.0
	_fatigue_said = 0
	if not rested:
		return
	if fatigue <= 0.5:
		_notify("Котик выспался — бодрый и весёлый!", Color(0.75, 1.0, 0.8))
	elif not was_bed:
		_notify("Котик проснулся, но не выспался. На лежанке сон быстрее", Color(0.9, 0.85, 0.7), IDs.I.CAT_BED)


## Сон: на лежанке прыжок или шаг будит (решает тот, кто считает сон); свалился с
## ног — спит, пока не отдохнёт, и нажатия только напоминают об этом.
func _sleep_input() -> void:
	var want: bool = _key(KEY_SPACE) or _key(KEY_W) or _key(KEY_UP) or _key(KEY_A) or _key(KEY_D) \
			or _key(KEY_LEFT) or _key(KEY_RIGHT)
	var fresh: bool = want and not _wake_prev
	_wake_prev = want
	if not fresh:
		return
	if sleep_bed:
		if _net_takes_damage():
			wake_up(false)
			_notify("Котик проснулся раньше времени", Color(0.9, 0.9, 0.8))
	elif _net_view() and _sleep_note_cd <= 0.0:
		_sleep_note_cd = 3.0
		_notify("Котик крепко спит… Zzz. Проснётся, когда чуть отдохнёт", Color(0.8, 0.8, 1.0))


## Спит: ввода нет, только сила тяжести (в домике — лежит на месте).
func _integrate_sleep(dt: float) -> void:
	_sleep_hold_t = maxf(0.0, _sleep_hold_t - dt)
	vel.x = move_toward(vel.x, 0.0, FRICTION * dt)
	# В домике и на лежанке лежит на месте: подушка чуть выше пола.
	if house != null or sleep_bed:
		vel = Vector2.ZERO
		return
	vel.y = minf(vel.y + GRAVITY * WorldPack.gravity() * dt, MAX_FALL)
	# Уснул на карнизе или на скате — на нём и лежит: спящего ловит любой уступ (ADR-026).
	var res: Dictionary = World.move_hero(global_position, vel * dt, body, on_ground, -INF, World.LEDGE_NO_SKIP,
			on_slope and on_ground)
	global_position = res["position"]
	if res["hit_y"]:
		if vel.y > 0.0:
			on_ground = true
		vel.y = 0.0
	else:
		on_ground = false
	if res["hit_x"]:
		vel.x = 0.0


## Падение «с ног» и подъём — рисунок (у всех, марионетка — по биту).
func _tick_sleep_anim(dt: float) -> void:
	sleep_anim = move_toward(sleep_anim, 1.0 if sleeping else 0.0, dt / Balance.SLEEP_TIP_TIME)


## Очень устал — бег и копка медленнее.
func fatigue_work_k() -> float:
	return Balance.FATIGUE_SLOW if fatigue >= Balance.FATIGUE_EXHAUSTED else 1.0


## Навыки котика: уровни и всё, что от них зависит сразу: перезарядка импульса, здоровье
## («Крепкий котик»; было полное — остаётся полным), открытые ячейки рюкзака («Большой
## рюкзак»; рюкзак конечен только в настоящей игре — Game.bag_limit, сценарии и тесты
## держат весь). До _ready инвентаря ещё нет — ячейки откроет _ready.
func apply_skills(d: Dictionary) -> void:
	var full: bool = hp >= max_hp() - 0.01
	skills = d.duplicate()
	emp_max = EMP_BASE * Skills.pulse_k(skills)
	# В мастерской (ADR-011) рюкзак открыт целиком: вещей там сколько угодно, носить есть что.
	bag_open = Skills.bag_slots(skills) if Game.bag_limit and not Game.creative else BAG_ALL
	if inv != null:
		inv.set_open(bag_open)
	if full:
		hp = max_hp()
	hp = minf(hp, max_hp())


## Здоровье полное: 100 и «Крепкий котик» сверху.
func max_hp() -> float:
	return MAX_HP + Skills.hp_bonus(skills)


# ------------------------------------------------- ПОДАРОК РАССВЕТА (Perks, ADR-021)
## Ночь позади — на рассвете три карточки, взять можно одну. Подарок приходит на Perks.LIFE
## рассветов; с котиком их не больше Perks.HOLD — новый встаёт на место самого давнего; между
## подарками не меньше Perks.GAP секунд игры героя (§ 8). Решает тот, кто считает героя
## (одиночная игра, хост): владельцу у клиента маска и «подарок ждёт» приходят байтом пакета
## OWN, выбор он шлёт командой InvOp.UNLOCK. Сроков хост клиенту не шлёт: владелец считает их
## сам с того мига, как подарок появился в маске.

const GIFT_COLOR: Color = Color(1.0, 0.86, 0.5)
## Подарки этого мира: биты по порядку Perks.LIST.
var perks: int = 0
## Подарок ждёт выбора: три карточки — gift_offer().
var gift_pending: bool = false
## Подарок пришёл на этом рассвете, а окно выбора ещё не открывалось: UI откроет его сам в
## спокойную минуту. В сохранение не идёт — после загрузки подарок просто ждёт.
var gift_fresh: bool = false
## Сроки подарков: рассвет героя (gift_dawns), на котором подарок уйдёт, — по номерам
## Perks.LIST; 0 — подарка нет или срок неизвестен (владелец у клиента после входа в игру).
var perk_until: PackedInt32Array = _no_terms()
## Сколько рассветов герой встретил на лапах в этом мире: по ним идут сроки подарков. Пока
## героя нет в игре, они не идут — подарок не тает.
var gift_dawns: int = 0
## Секунд игры героя в этом мире и отметка на этих часах, когда взят прошлый подарок. До
## первого подарка пауза считается выдержанной: он приходит на первом же рассвете.
var gift_clock: float = 0.0
var gift_at: float = -Perks.GAP
## Владелец у клиента: смена, которую он видел последней, — рассветы он считает сам.
var _gift_day: int = -1
## Смена, в которую «Девять жизней» уже выручили котика (−1 — ещё ни разу).
var life_day: int = -1
## Владелец у клиента: первый пакет OWN уже пришёл (до него подарки героя неизвестны, и о
## взятых раньше как о новых не говорим).
var _gift_synced: bool = false


func has_perk(id: String) -> bool:
	return Perks.has(perks, id)


## Три карточки подарка — номера в Perks.LIST. У хоста и у клиента одни и те же.
func gift_offer() -> PackedInt32Array:
	return Perks.offer(World.world_seed, WormPets.uid_of(self), perks)


static func _no_terms() -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	out.resize(Perks.LIST.size())
	return out


## Рассвет у того, кто считает мир: позади nights ночей. Герой встретил его на лапах — подарки,
## чей срок вышел, уходят; и, если с прошлого подарка прошло не меньше Perks.GAP секунд его
## игры, приходит новый. Тот, кто рассвет не встретил (выбился из сил), подарка не получает —
## и его подарки на этом рассвете не тают.
func gift_dawn(nights: int) -> bool:
	if server_ghost or dead:
		return false
	gift_dawns += 1
	_gift_expire()
	if gift_pending or not Perks.due(nights, gift_clock - gift_at):
		return false
	gift_pending = true
	gift_fresh = true
	return true


## Подарки, чей срок вышел к этому рассвету, уходят. Срок неизвестен (мир до сроков) — подарок
## получает его сейчас: давние уходят первыми, по одному, а не все разом.
func _gift_expire() -> void:
	var gone: int = 0
	var legacy: int = 0
	for i in Perks.LIST.size():
		if (perks & (1 << i)) == 0:
			continue
		if perk_until[i] <= 0:
			perk_until[i] = gift_dawns + maxi(2, Perks.LIFE - 2 * legacy)
			legacy += 1
		elif gift_dawns >= perk_until[i]:
			gone |= 1 << i
	if gone != 0:
		_set_perks(perks & ~gone)
		for i in Perks.taken(gone):
			perk_until[i] = 0
			if _net_view():
				_gift_gone_say(i, false)
	if _net_view():
		_gift_last_say()


## За рассвет до ухода подарка — строка хозяину героя: потеря не должна быть внезапной.
## Зовут на рассвете у того, чей это герой (у клиента — по его собственному счёту рассветов).
func _gift_last_say() -> void:
	for i in Perks.taken(perks):
		if gift_left(i) == 1 and perk_until[i] - gift_dawns == 1:
			_notify(Tr.pack("Подарок «{name}» с котиком до следующего рассвета.", {"name": Perks.name_word(i)}),
					Color(0.8, 0.86, 0.95), Perks.icon_of(i))


## Сколько рассветов подарок номер i ещё пробудет с котиком (−1 — срок неизвестен или подарка нет).
func gift_left(i: int) -> int:
	if not Perks.valid(i) or (perks & (1 << i)) == 0 or perk_until[i] <= 0:
		return -1
	return maxi(1, perk_until[i] - gift_dawns)


## Какой подарок уйдёт, если взять новый: самый давний (−1 — места хватает).
func gift_leaving() -> int:
	return Perks.leaving(perks, perk_until)


## Сколько секунд игры героя ещё ждать, прежде чем рассвет принесёт новый подарок.
func gift_wait() -> float:
	return Perks.wait_left(gift_clock - gift_at)


## Часы игры героя в этом мире: по ним держится пауза между подарками. Владелец у клиента
## считает и свои рассветы: сроков подарков хост ему не шлёт.
func _gift_tick(dt: float) -> void:
	gift_clock += dt
	if net_role != NetRole.OWNER or _gift_day == Game.day_number:
		return
	# Смена выросла ровно на одну — это рассвет; скачок (вход в игру, загрузка) — не в счёт.
	if _gift_day >= 0 and Game.day_number == _gift_day + 1 and not Game.dawn_skipped and not dead:
		gift_dawns += 1
		_gift_last_say()   # сроки клиент считает сам — и о последнем рассвете подарка говорит себе сам
	_gift_day = Game.day_number


## Взять подарок номер i (одиночная игра, хост). "" — взят, иначе почему нет. Подарков уже
## Perks.HOLD — самый давний уступает место новому.
func gift_take(i: int) -> String:
	# Отказ — ключ: герою клиента его переведёт он сам (ответ команды UNLOCK), своему — страница.
	if not gift_pending:
		return "Подарка пока нет: он приходит на рассвете."   # i18n: таблица
	if not gift_offer().has(i):
		return GIFT_NO_CARD
	var mask: int = perks
	var out_i: int = gift_leaving()
	if out_i >= 0:
		mask &= ~(1 << out_i)
		perk_until[out_i] = 0
	_set_perks(mask | (1 << i))
	perk_until[i] = gift_dawns + Perks.LIFE
	gift_pending = false
	gift_fresh = false
	gift_at = gift_clock   # следующий — не раньше чем через Perks.GAP секунд игры
	if _net_view():
		if out_i >= 0:
			_gift_gone_say(out_i, true)
		_gift_say(i)
	return ""


## Сменить маску подарков. Воздух был полон — полон и остаётся: с «Рыбьим хвостом» его больше.
## В мире, где автор выключил подарки (WorldPack.gifts), их нет вовсе: и взятые раньше — файл
## поправили, сервер перезапустили — не действуют и уходят (сроки без подарков не идут, и
## котик носил бы их вечно).
func _set_perks(mask: int) -> void:
	var full: bool = air >= max_air() - 0.01
	perks = (mask & Perks.MASK) if WorldPack.gifts() else 0
	air = max_air() if full else minf(air, max_air())


## Выбор игрока со страницы подарка: свой герой берёт сам, клиент просит хоста. Итог клиенту
## придёт пакетом OWN: в маске появится новый бит. Отказ — ключ (страница показывает Tr.shown).
const GIFT_NO_CARD: String = "Такой карточки в этом подарке нет."   # i18n: таблица
func gift_choose(i: int) -> String:
	if net_role == NetRole.OWNER:
		if not gift_pending or not gift_offer().has(i):
			return GIFT_NO_CARD
		InvOps.send(NetCodec.InvOp.UNLOCK, {"node": i}, func(ok: bool, why: String) -> void:
			if not ok and why != "":
				_notify(why, Color(1.0, 0.75, 0.55)))
		return ""
	return gift_take(i)


## Сказать хозяину героя, что подарок номер i теперь с ним (зовут у того, чей это герой).
func _gift_say(i: int) -> void:
	_notify(Tr.pack("Подарок рассвета: «{name}» — {line}.", {"name": Perks.name_word(i), "line": Perks.line_word(i)}),
			GIFT_COLOR, Perks.icon_of(i))
	_sfx_self("craft", -6.0, 1.25)


## Сказать хозяину героя, что подарок номер i ушёл: срок вышел — или он уступил место новому.
func _gift_gone_say(i: int, replaced: bool) -> void:
	var text: String = Tr.f("Подарок «{name}» уступил место новому: с котиком их не больше трёх.", {"name": Perks.name_of(i)}) \
			if replaced else Tr.f("Подарок «{name}» ушёл с рассветом: его срок вышел.", {"name": Perks.name_of(i)})
	_notify(text, Color(0.8, 0.86, 0.95), Perks.icon_of(i))   # i18n: своему


## Владелец у клиента: подарки своего героя с хоста (два байта пакета OWN). Новый бит —
## подарок взят: говорим о нём. Первый пакет после входа только заполняет маску.
func _net_apply_gift(word: int) -> void:
	var mask: int = Perks.mask_of(word)
	var gained: int = mask & ~perks
	var lost: int = perks & ~mask
	if mask != perks:
		_set_perks(mask)
	gift_pending = Perks.pending_of(word)
	for i in Perks.taken(lost):
		perk_until[i] = 0
		if _gift_synced:
			_gift_gone_say(i, gained != 0)   # ушёл вместе с приходом нового — значит, уступил ему место
	if _gift_synced and gained != 0:
		# Сроки и паузу хост не шлёт: владелец считает их сам с этого мига.
		gift_at = gift_clock
		for i in Perks.taken(gained):
			perk_until[i] = gift_dawns + Perks.LIFE
			_gift_say(i)
	_gift_synced = true


## «Девять жизней» (Perks): раз в смену удар, который свалил бы котика, оставляет его на лапах.
func _spare_life() -> bool:
	if (perks & Perks.B_LIVES) == 0 or life_day == Game.day_number:
		return false
	life_day = Game.day_number
	hp = minf(max_hp(), Perks.LIFE_HP)
	invuln = Perks.LIFE_INVULN
	_notify("Девять жизней! Котик устоял. До рассвета подарок отдыхает.", GIFT_COLOR,
			Perks.icon_of(Perks.index_of(Perks.LIVES)))
	_sfx_here("pickup", -4.0, 0.7)
	return true


## Ячеек рюкзака всего; открыто — bag_open (Skills «Большой рюкзак»).
const BAG_ALL: int = 36
var bag_open: int = BAG_ALL


## Глазки слипаются: устал (своя усталость или бит марионетки).
func tired() -> bool:
	if net_role == NetRole.PUPPET:
		return net_tired
	return fatigue >= Balance.FATIGUE_TIRED


## Стена вплотную сбоку dir (−1 / 1): твёрдая клетка у головы или у самых ног.
## Ноги — до последнего пикселя: лезем, пока ступни не выше кромки, и сходим на уступ.
func touching_wall(dir: int) -> bool:
	var x: float = global_position.x + float(dir) * (body.x * 0.5 + 1.0)
	for dy in [-body.y * 0.4, body.y * 0.5 - 1.0]:
		if World.is_solid_cell(World.world_to_cell(Vector2(x, global_position.y + dy))):
			return true
	return false


## Ступенька на пути: герой на телефоне стоит на земле, идёт в сторону move_dir и упёрся в
## преграду не выше клетки, над которой (и над его головой) хватает места.
## Меряем телом героя, а не клетками: горка и полублок — тоже «твёрдые клетки», но на них
## котик шагает сам (World.move_hero), и прыгать перед ними незачем.
## Пока палец копает — не прыгаем: блок перед носом как раз и копают, идя на него. Палец
## на мире — это левая кнопка (TouchControls): у клиента сети шкала копки приходит с хоста
## с опозданием, а палец виден сразу.
func _step_ahead(move_dir: float) -> bool:
	if not auto_step or not uses_touch() or not on_ground or absf(move_dir) < 0.01 or _stun > 0.0:
		return false
	if gliding or sleeping or _liana_hold or mining_progress > 0.0 or _mouse_raw(MOUSE_BUTTON_LEFT):
		return false
	var at: Vector2 = global_position - body * 0.5
	var ahead: Vector2 = at + Vector2(1.0 if move_dir > 0.0 else -1.0, 0.0)
	# Впереди свободно — идём; с подъёмом на полклетки свободно — это горка или полублок.
	if not World.rect_solid_hero(Rect2(ahead, body)) \
			or not World.rect_solid_hero(Rect2(ahead - Vector2(0.0, World.SLOPE_STEP), body)):
		return false
	# Прыжок поднимает на клетку: над головой — место подпрыгнуть, на ступеньке — встать в рост.
	var up: Vector2 = Vector2(0.0, float(World.TILE) + 1.0)
	if World.rect_solid_hero(Rect2(at - up, body)) or World.rect_solid_hero(Rect2(ahead - up, body)):
		return false
	return _step_safe(1 if move_dir > 0.0 else -1)


## За ступенькой не опасно. Сам котик запрыгивает только туда, где приземлится на землю:
## на ступеньке или в двух клетках за ней лава или обрыв глубже безопасного падения — стоит
## (туда прыгают кнопкой). Прыжок несёт котика на две клетки от края ступеньки (бегом — на
## две с половиной): узкий бортик он перелетает, а палец отпустить джойстик не успеет.
## Без этого бортик у лавы, который на компьютере останавливает котика, на телефоне сам
## бы в неё и подсаживал. Так же лиана над пропастью не отпускает котика сама
## (_liana_side_safe).
func _step_safe(dir: int) -> bool:
	var c: Vector2i = World.world_to_cell(global_position)
	for step in range(1, AUTO_STEP_LAND + 1):
		if not _landing_safe(c.x + dir * step, c.y - 1):
			return false
	return true


## Столбец x вниз от ряда row (ряд героя на ступеньке): раньше лавы и не дальше безопасного
## падения есть земля или вода.
func _landing_safe(x: int, row: int) -> bool:
	for k in int(Balance.FALL_SAFE_TILES) + 2:
		var t: int = World.get_tile(x, row + k)
		if t == IDs.T.LAVA:
			return false
		if t == IDs.T.WATER or World.is_solid_cell(Vector2i(x, row + k)):
			return true
	return false


## Скорость прыжка на ступеньку, px/с вверх: на AUTO_STEP_RISE при гравитации этого мира.
## 0 — правила мира (слабый прыжок, тяжёлая гравитация) не дают запрыгнуть и на клетку:
## тогда котик не скачет у ступеньки на месте.
func _hop_speed() -> float:
	var v: float = sqrt(2.0 * GRAVITY * WorldPack.gravity() * AUTO_STEP_RISE)
	return v if -JUMP_VELOCITY * WorldPack.jump() >= v else 0.0


## Сколько твёрдых клеток подряд над полом сбоку dir (до 4): высота стенки ямы.
func _wall_height(dir: int) -> int:
	var c: Vector2i = World.world_to_cell(global_position)
	var n: int = 0
	for dy in range(0, 4):
		if not World.is_solid_cell(Vector2i(c.x + dir, c.y - dy)):
			break
		n += 1
	return n


## Короткая трясучка камеры после урона — читается, но не мешает играть. Смещение — две
## волны под затухающей силой: случайная точка каждый кадр «зудит», как помехи, а волна
## читается как толчок. В режиме «Меньше глитча и мерцания» камера стоит на месте.
## Под трясучкой — взгляд на атомный взрыв (blast_glance): смещения складываются.
func _update_shake(dt: float) -> void:
	var glance: Vector2 = _glance_offset(dt)
	if camera == null or GlitchFx.calm:   # СЕТЬ (ADR-002): у чужого героя камеры нет
		_shake = 0.0
		if camera != null and camera.offset != Vector2.ZERO:
			camera.offset = Vector2.ZERO
		return
	if _shake > 0.0:
		_shake = maxf(0.0, _shake - dt)
		var k: float = _shake / HIT_SHAKE
		var t: float = HIT_SHAKE - _shake
		var wave: Vector2 = Vector2(sin(t * 83.0) + 0.5 * sin(t * 131.0), cos(t * 71.0) + 0.5 * sin(t * 157.0))
		camera.offset = glance + wave * (SHAKE_PX * k * k / 1.5)
	elif camera.offset != glance:
		camera.offset = glance


## Земля дрогнула (вулкан, Volcano): k — доля обычной тряски камеры. Удар сильнее не глушит.
func quake(k: float) -> void:
	if _net_view() and not indoors():
		_shake = maxf(_shake, HIT_SHAKE * clampf(k, 0.0, 1.0))


## Атомный взрыв на этом экране (Blast.on_fx): камера на несколько секунд встаёт между героем
## и взрывом. Волна отбрасывает героя, камера шла за ним, и на телефоне (экран в 62 клетки)
## взрыв уезжал под джойстик, а воронка оставалась за кадром (плейтест на раскладке 1600×720).
## Герой остаётся в кадре, управление не отбирается. Дальше GLANCE_REACH полуэкранов взрыв
## не показываем: туда камера героя не дотянется. В режиме «Меньше глитча и мерцания»
## камера не двигается.
## wide — широкая волна своей игры (159 клеток): воронка шире экрана, и камера на время
## взгляда ещё отъезжает до самого дальнего зума (ViewZoom.MIN), а потом возвращается к зуму
## игрока. Иначе на телефоне в кадре был гриб и край воронки, а не она сама.
func blast_glance(at: Vector2, wide: bool = false) -> void:
	if camera == null or not _net_view() or dead or GlitchFx.calm or indoors():
		return
	var half: Vector2 = _view_half()
	var d: Vector2 = at - global_position
	if absf(d.x) > half.x * GLANCE_REACH or absf(d.y) > half.y * GLANCE_REACH:
		return
	_glance_at = at
	_glance_t = 0.0
	_glance_wide = wide and view_zoom != null
	blast_glances += 1


## Полуразмер того, что видит камера, в px мира.
func _view_half() -> Vector2:
	return get_viewport_rect().size * 0.5 / camera.zoom


## Смещение камеры для взгляда на взрыв в этом кадре: плавно к точке между героем и взрывом,
## держим, плавно назад. Точка считается от нынешнего места героя: его несёт волной.
func _glance_offset(dt: float) -> Vector2:
	if _glance_t < 0.0:
		return Vector2.ZERO
	_glance_t += dt
	var total: float = GLANCE_IN + GLANCE_HOLD + GLANCE_OUT
	if camera == null or GlitchFx.calm or dead or _glance_t >= total:
		_glance_t = -1.0
		_glance_zoom(0.0)
		_glance_wide = false
		return Vector2.ZERO
	var k: float = 1.0
	if _glance_t < GLANCE_IN:
		k = smoothstep(0.0, GLANCE_IN, _glance_t)
	elif _glance_t > GLANCE_IN + GLANCE_HOLD:
		k = 1.0 - smoothstep(GLANCE_IN + GLANCE_HOLD, total, _glance_t)
	_glance_zoom(k)
	var half: Vector2 = _view_half()
	var want: Vector2 = (_glance_at - global_position) * GLANCE_SHARE
	want.x = clampf(want.x, -half.x * GLANCE_EDGE, half.x * GLANCE_EDGE)
	want.y = clampf(want.y, -half.y * GLANCE_EDGE, half.y * GLANCE_EDGE)
	return want * k


## Отъезд камеры при взгляде на широкий взрыв: k — доля пути (0 — зум игрока, 1 — самый
## дальний ViewZoom.MIN). Зум по степенной шкале, как в показе двора: отъезд на глаз ровный.
## Игрок уже смотрит издалека — отъезжать некуда.
func _glance_zoom(k: float) -> void:
	if not _glance_wide or view_zoom == null:
		return
	var far: float = minf(1.0, ViewZoom.MIN / maxf(view_zoom.current, 0.01))
	view_zoom.set_wide(pow(far, k))


## Звук шага: фаза шага — каждый переход через PI в walk_anim.
## Минимальный интервал гасит «пулемёт» на бегу.
func _update_step(prev_phase: float, phase: float, sprint: bool) -> void:
	if absf(vel.x) <= MOVE_EPS or is_ball():   # мячик не шагает — скачет (§ 18)
		return
	if int(prev_phase / PI) == int(phase / PI):
		return
	if _step_gap > 0.0:
		return
	_step_gap = STEP_MIN_GAP
	if sprint:
		_sfx_self("step", -11.0, randf_range(1.10, 1.24))
	else:
		_sfx_self("step", -19.0, randf_range(0.86, 1.00))


func _handle_input(dt: float) -> void:
	_use_tick()
	var splash_mode: bool = bird_splash_mode()
	var fresh_splash: bool = false
	if splash_mode or _bird_splash_q_was:
		var q_down: bool = _key(KEY_Q)
		fresh_splash = q_down and not _bird_splash_q_was
		_bird_splash_q_was = q_down
	if dead:
		return
	# Спит: мир не копается, E и действия молчат — только «проснуться» на лежанке.
	if sleeping:
		_drop_world_aim()
		task_progress = 0.0
		_sleep_input()
		return
	# Ноты и выбор собеседника у линзы не должны заодно менять слот
	# и звать хозяина дома. Прокси других игроков читают свой ввод.
	if house != null and UI.telescope != null and UI.telescope.visible and UI.telescope.player == self:
		_drop_world_aim()
		_use_veto(_mouse_raw(MOUSE_BUTTON_RIGHT))
		_e_prev = _key(KEY_E)
		task_progress = 0.0
		return
	# Выбор слота хотбара. Клавиши 1–0 всегда читаются (пакет ввода несёт 10 бит),
	# но ячейки за hotbar_size не выбираются: при хотбаре 6 цифры 7–0 ничего не делают (#161).
	# У прокси хоста слот приходит пакетом ввода (NetPlayers._on_input), цифры в его шве
	# всегда отпущены — десять опросов на кадр на каждого игрока сервера не нужны.
	if net_role != NetRole.PROXY:
		for i in 9:
			if i < inv.hotbar_size and _key(KEY_1 + i):
				inv.selected = i
				break
		if inv.hotbar_size > 9 and _key(KEY_0):
			inv.selected = 9

	# Птичка (ADR-025) летает и может сбросить плюх, но не копает, не строит и не даёт
	# обычный импульс. У мышки, улитки и мячика — свои движения, не действия лапами; но заколдованный
	# (§ 24) копает и бросает, иначе «Расколдунчик» ему не собрать.
	if is_shaped():
		var paws: bool = not is_bird() and net_role != NetRole.OWNER and riding < 0 and not net_ride \
				and house == null and not _end_screen_open() and not _ui_blocking() and not _pointer_on_hud()
		var works: bool = paws and cursed()
		var held: bool = _place_cd > 0.0   # до _drop_world_aim: она забывает нажатие
		if works:
			var at: Vector2 = _mouse_pos()
			building_cell = _aim_cell(at)
			_pointer_actions(dt, at, World.world_to_cell(at), building_cell, at.distance_to(global_position) <= REACH)
		else:
			_drop_world_aim()
		if splash_mode and fresh_splash and _bird_splash_cd <= 0.0 and not editing \
				and not _ui_blocking() and not _end_screen_open():
			_drop_splash()
		# Рык и чих — не лапами: мышка, улитка и мячик с чужой головой умеют их тоже (§ 26, 27).
		if mix_voice() != 0 and _key(KEY_Q) and emp_cd <= 0.0 and net_role != NetRole.OWNER and riding < 0 and not net_ride \
				and house == null and not editing and not _ui_blocking() and not _end_screen_open():
			_empulse()
		# Правая кнопка зажата с самого взмаха: когда перо погаснет, это не новое нажатие —
		# второе перо само не взмахнёт и блок не встанет.
		if not works:
			var pressed: bool = _mouse_raw(MOUSE_BUTTON_RIGHT)
			var fresh_press: bool = pressed and not held
			if pressed:
				_place_cd = 0.16
			elif not is_bird():
				_place_cd = 0.0
			# Выпил сам: лапки заняты, но второе зелье выпить можно — смешаются.
			if fresh_press and paws and waves_in_hand():
				_wave_hand()
		task_progress = 0.0
		_e_took = false
		_e_used = false
		_dismantle_t = 0.0
		_e_prev = _key(KEY_E)
		_x_prev = _key(KEY_X)
		return

	# Домики Мурграда — вид своего героя: войти и выйти решает сам игрок, хосту
	# знать не нужно (он не ограничивает чужого героя стенами комнаты).
	_e_took = false
	# Цель E — по клетке под курсором ЭТОГО кадра: навёл и сразу нажал E — раньше E брала
	# клетку прошлого кадра (рычаг над нейроном открывал окно нейрона, лежанка под
	# огоньком — огонёк). Дальше по кадру building_cell ставится так же.
	if house == null and not _ui_blocking():
		building_cell = _aim_cell(_mouse_pos())
	_local_interaction_input()
	_critter_input()
	_talk_input()
	_void_e_input()
	_firework_input(dt)
	if net_role == NetRole.OWNER:   # СЕТЬ (ADR-002): действия своего героя клиента — у хоста
		return
	# В гондоле канатки мир не копается и не строится: E и прыжок — выйти (_ride_input).
	if riding >= 0 or net_ride:
		_drop_world_aim()
		return
	# В домике мир снаружи не копается и не строится; E — только хозяину (поговорить).
	if house != null:
		dig_cell = Vector2i(-1, -1)
		mining_progress = 0.0
		# Правая кнопка по двери, вещи или хозяину — то же E (_use_step): блоки тут не ставят.
		if net_role != NetRole.PROXY and net_role != NetRole.PUPPET:
			_use_veto(_mouse_raw(MOUSE_BUTTON_RIGHT))
		var e_in: bool = _key(KEY_E)
		if e_in:
			_do_interact(dt, not _e_prev)
		else:
			task_progress = 0.0
			_e_used = false
		_e_prev = e_in
		return
	# Экран победы/смерти рисуется поверх мира, но ЛКМ/ПКМ опрашиваются каждый кадр
	# и раньше копали и ставили блоки сквозь него (#214). Клавиши экрана — его _input.
	if _end_screen_open():
		_drop_world_aim()
		return
	if _ui_blocking():
		dig_cell = Vector2i(-1, -1)
		return

	var mouse: Vector2 = _mouse_pos()
	var cell: Vector2i = World.world_to_cell(mouse)
	# Клетка «про что речь»: под курсором, а если он на работнике — его рабочее место.
	# Ставят и копают по-прежнему в клетку под курсором (cell).
	var grab: Vector2i = _aim_cell(mouse)
	building_cell = grab

	# Карточка цели и плашки HUD не ловят мышь (опрос кнопки идёт мимо GUI): клик по ним не
	# копает, не бьёт и не ставит клетку мира под курсором. Клавиши при этом слышны. Раньше
	# курсор на хотбаре — а удар и рубка на всё время нажатия — глушили Q, X, E и V: импульс
	# молчал, пока мышь внизу экрана или зажата левая кнопка, а E после сундука «залипала».
	var on_hud: bool = _pointer_on_hud()
	var in_reach: bool = mouse.distance_to(global_position) <= REACH
	if on_hud:
		_drop_world_aim()
	else:
		_pointer_actions(dt, mouse, cell, grab, in_reach)

	# Q — импульс; удержанный после плюха Q не считается новым нажатием.
	if not _bird_splash_q_was and _key(KEY_Q) and emp_cd <= 0.0:
		_empulse()

	# X — забрать свою машину. Не ЛКМ: удар и копка клетку под курсором не снимают.
	# Бит 12 пакета ввода (KEY_BITS): у клиента LAN то же нажатие доходит до прокси.
	var x_down: bool = _key(KEY_X)
	if x_down and not _x_prev and in_reach:
		_try_pickup(grab)
	elif x_down and not _x_prev:
		_grave_x_far()   # могилка (Graves): плашка «[X] — перенести» — курсор где угодно
	_x_prev = x_down

	# E — взаимодействие
	var e_down: bool = _key(KEY_E)
	if e_down:
		_do_interact(dt, not _e_prev)
	else:
		task_progress = 0.0
		_e_used = false
		_dismantle_t = 0.0
	_e_prev = e_down


## Мышь по миру за этот кадр: левая кнопка бьёт, рубит и копает, правая бросает, ставит и
## поворачивает. Ранний выход отсюда не глушит клавиши: их _handle_input читает после.
func _pointer_actions(dt: float, mouse: Vector2, cell: Vector2i, grab: Vector2i, in_reach: bool) -> void:
	var lmb: bool = _mouse_down(MOUSE_BUTTON_LEFT)
	# Прицел копки свой герой видит всегда (рамка в HUD); прокси хоста он нужен только
	# пока владелец копает — луч по клеткам на каждого стоящего игрока не пускаем.
	if lmb or net_role != NetRole.PROXY:
		dig_cell = dig_target(mouse)
	else:
		dig_cell = Vector2i(-1, -1)
	dig_denied_t = maxf(0.0, dig_denied_t - dt)
	_pickup_tip_t = maxf(0.0, _pickup_tip_t - dt)
	# Быстрая копка мастерской: отпустил кнопку — следующий клик ломает сразу.
	_fast_dig_cd = maxf(0.0, _fast_dig_cd - dt) if lmb else 0.0
	if lmb:
		# Первый кадр нажатия — до _flag_denied: он сам ставит _lmb_was, и проверка
		# «не _lmb_was» ниже была всегда ложной — обшивку ЛКМ было не снять.
		var first_press: bool = not _lmb_was
		# Удар держится всё нажатие, включая перезарядку: кадр кулдауна не
		# падает в копку и не забирает машину рядом с фантомом.
		if in_reach and _slash_at(mouse):
			_lmb_was = true
			return
		# Растение под курсором — рубим (брёвна и семечки; хотелка ребёнка).
		if _chop_plant(mouse, dt):
			_press_works = true
			_lmb_was = true
			return
		_flag_denied(cell)
		if first_press and in_reach and World.is_protected(cell) and not Game.creative:
			var pt: int = World.get_tile_v(cell)
			if pt == IDs.T.TREE or pt == IDs.T.LEAVES:
				_notify("Этот свечник держит лиану к островку звездочёта — его не рубят!", Color(1.0, 0.75, 0.55))
			else:
				_notify("Это фундамент Мурграда — копать нельзя, а то домики и котики повиснут!",
						Color(1.0, 0.75, 0.55))
		if dig_cell.x >= 0:
			_press_works = true
			_do_mining(dig_cell, dt)
		else:
			mining_progress = 0.0
			if in_reach and first_press:
				_tip_pickup(grab)
			# Пустая рука по воздуху с обшивкой — снять фон, один раз на нажатие.
			if in_reach and first_press and inv.selected_stack().is_empty():
				_break_sheath(cell)
	else:
		mining_progress = 0.0
		mining_cell = Vector2i(-1, -1)
		_lmb_was = false
		_press_works = false
		_chop_t = 0.0

	# ПКМ ставит, если дотягиваемся. Далеко — одно нажатие говорит «Далеко», но не крутит машину.
	var rmb: bool = _mouse_down(MOUSE_BUTTON_RIGHT)
	_throw_cd = maxf(0.0, _throw_cd - dt)
	if rmb and waves_in_hand():
		# Перо ночной птицы в лапе: ПКМ взмахивает им — где бы ни был курсор. Одно нажатие —
		# один взмах: удержание второе перо не тратит.
		var first_wave: bool = _place_cd == 0.0
		_place_cd = 0.16
		if first_wave:
			_wave_hand()
	elif rmb and throws_in_hand():
		# Звёздочка ниндзя в лапе: ПКМ бросает её в сторону курсора — на любое расстояние.
		# Нажатие занято броском до отпускания: удержание очередью не бросает.
		var first_throw: bool = _place_cd == 0.0
		_place_cd = 0.16
		if first_throw:
			var how: String = DB.item_place(inv.selected_stack().id)
			if how == "throw:ball":
				_throw_ball(mouse)
			elif how == "throw:flask":
				_throw_flask(mouse)
			else:
				_throw_star(mouse)
	elif rmb and is_shaped():
		# Заколдованная мышка, улитка или мячик: блоки не ставит, но плод съест.
		var first_bite: bool = _place_cd == 0.0
		_place_cd = 0.16
		var bite: int = inv.selected_stack().id
		if first_bite and DB.item_food(bite) > 0.0:
			_eat(bite, DB.item_food(bite))
	elif rmb:
		var fresh: bool = _place_cd == 0.0   # первый кадр нажатия: поворот — только по нему
		_place_cd -= dt
		if _place_cd <= 0.0 and in_reach:
			_place_cd = 0.16
			_do_place(cell, fresh)
		elif fresh and not in_reach:
			_place_cd = 0.16
			# Лепесткам клетка не нужна: нитку света вшивают, куда бы ни смотрел курсор.
			if LightThreads.kind_of(inv.selected_stack().id) != 0:
				_thread_press()
			else:
				_notify(DENY_FAR, Color(1.0, 0.6, 0.5))
	else:
		_place_cd = 0.0   # новое нажатие ставит сразу: короткий клик или тап не теряется


## Клетка, на которую наведён курсор (или палец): клетка мира под ним — а если он на
## работнике, что стоит у своего рабочего места, то клетка этого места. Котик крупнее и
## заметнее самой удочки или корзины; раньше курсор на нём был «на пустом месте», и ни
## подсказки, ни забора не было («на телефоне непонятно, как забрать удочку», декабрь 2026).
func _aim_cell(at: Vector2) -> Vector2i:
	var c: Vector2i = World.world_to_cell(at)
	if World.machines.has(c):
		return c
	var place: Workplace = Workers.place_by_worker(at)
	return place.cell if place != null else c


# ------------------------------------------------- ШОВ ТЕСТОВОГО ВВОДА
## Состояние клавиши. Если сценарий подменил ввод — читаем его,
## иначе — обычный Input. Читается каждый кадр, ничего не кэшируется. code — клавиша по смыслу
## (KEY_E — «действие»); на клавиатуре смотрим ту, на которую игрок её переназначил (KeyMap).
func _key(code: int) -> bool:
	if editing:
		return false   # редактор карты: клавиши — его, котик их не слышит
	if code == KEY_E:
		# ПКМ или тап по вещи с действием — это E (_use_step).
		if _use_down():
			return true
		# Этим нажатием E уже закрыли окно (UI._input): до отпускания клавиши герой её не
		# слышит — иначе сундук, закрытый клавишей E, тут же открывался бы снова.
		if _e_mute:
			if _e_raw():
				return false
			_e_mute = false
	if test_input.has("keys"):
		var k: Dictionary = test_input["keys"]
		if k.has(code):
			return bool(k[code])
	# Открыт чат: буквы и пробел — его строке. Без этого «ф» в слове вело бы котика влево
	# (русская «ф» — клавиша A), а пробел — прыгал.
	if UI.typing():
		return false
	if touch_input.has("keys") and bool(touch_input["keys"].get(code, false)):
		return true
	if _pad_key(code):
		return true
	return Input.is_key_pressed(KeyMap.physical(code))


## Клавиша E сейчас зажата на самом деле (шов сценария, палец, клавиатура, кнопка X геймпада) —
## без «нажатий за игрока» и без глушения.
func _e_raw() -> bool:
	if test_input.has("keys") and (test_input["keys"] as Dictionary).has(KEY_E):
		return bool(test_input["keys"][KEY_E])
	if touch_input.has("keys") and bool(touch_input["keys"].get(KEY_E, false)):
		return true
	if _pad_key(KEY_E):
		return true
	return Input.is_key_pressed(KeyMap.physical(KEY_E))


## Геймпад (GamePad, docs/adr/0032-gamepad.md) — только у своего героя на этом экране: прокси
## героя клиента на хосте и марионетка чужого героя слушают пакеты, а не геймпад хоста.
func _pad_hero() -> bool:
	return net_role != NetRole.PROXY and net_role != NetRole.PUPPET


## Клавиша по смыслу code зажата на геймпаде своего героя. На лиане стик редко идёт ровно вверх:
## пока наклон больше вверх-вниз, чем вбок, котик лезет прямо и с лианы не сходит — как с
## джойстиком телефона (TouchControls).
func _pad_key(code: int) -> bool:
	if not _pad_hero() or not GamePad.pressed(code):
		return false
	if (code == KEY_A or code == KEY_D) and GamePad.mostly_vertical() and (on_liana() or liana_here()):
		return false
	return true


## Окно закрыли клавишей E: до её отпускания герой E не слышит (UI._input).
func mute_e() -> void:
	_e_mute = true


var _e_mute: bool = false


## Состояние кнопки мыши (см. _key). ПКМ своего героя сначала смотрит призрак схемы:
## нажатие, которое поставило бы в его клетку не то, глотается (_ghost_step). Потом —
## «использовать»: ПКМ по сундуку, двери или лежанке — это E, а не блок в ту же клетку
## (_use_step).
func _mouse_down(btn: int) -> bool:
	var down: bool = _mouse_raw(btn)
	if btn == MOUSE_BUTTON_RIGHT and net_role != NetRole.PROXY and net_role != NetRole.PUPPET and not is_shaped():
		var ghost: bool = _ghost_veto(down)
		var used: bool = _use_veto(down and not ghost)
		return down and not ghost and not used
	return down


func _mouse_raw(btn: int) -> bool:
	if test_input.has("mouse_buttons"):
		var m: Dictionary = test_input["mouse_buttons"]
		if m.has(btn):
			return bool(m[btn])
	if touch_input.has("mouse_buttons"):
		return bool(touch_input["mouse_buttons"].get(btn, false))
	# Курки геймпада: RT — левая кнопка мыши, LT — правая.
	if _pad_hero() and GamePad.mouse(btn):
		return true
	return UI.mouse_down(btn)


# --- «Использовать»: ПКМ и тап по вещи — то же, что E (docs/kids-controls.md) ----------
## Ребёнок из Minecraft открывает сундук правой кнопкой мыши, на телефоне — тапом по
## сундуку; из Roblox — тапом по значку «E» над вещью. Раньше ПКМ по сундуку не делала
## ничего (с блоком в лапе — «Занято»), а тап копал пол под ним. Теперь ПКМ или тап по вещи,
## у которой есть действие E, — это E. Постройку, которую ПКМ поворачивает, она по-прежнему
## поворачивает; дерево по-прежнему рубят ЛКМ и трясут E. Решает свой герой, до отправки
## ввода хосту (как призрак схемы): ПКМ глотается, а E уходит хосту обычным путём.
##
## Цели одного нажатия: палец или кнопку можно держать — E нажмётся один раз (удержание E
## пустой лапой разбирает постройку, а палец на рычаге — не разбор).
const USE_TAP: Array[String] = [ET_CHEST, ET_STORAGE, ET_BED, ET_DOOR, ET_CAT, ET_GIANT, ET_WORM,
		ET_FOUNTAIN, ET_GRAVE, ET_LOGIC, ET_BURNER, ET_ACCUMULATOR, ET_SIREN, ET_LENS, ET_GIFT, ET_PHAROS,
		ET_SPORE_BED, ET_PRESS, ET_WORKPLACE, ET_STALL, ET_RENTAL, ET_NEURON, ET_CONSOLE, ET_PAIL, ET_STATUE, ET_LOAD,
		ET_GONDOLA, ET_ENTRY, ET_BELL, ET_SCHEME, ET_HEIST, ET_STAR_ECHO]
## Цели удержания: терминал читают, ядро запускают, помятое чинят камень за камнем — E держится, пока
## держат ПКМ или палец. Короткий щелчок с камнем в лапе — один камень (REPAIR_GAP).
const USE_HOLD: Array[String] = [ET_TERMINAL, ET_BEACON, ET_REPAIR]
## Житель, Большой Мур, червь, фонтан, могилка и гондола стоят не по клеткам: курсор или
## палец «на них» — в такой рамке от точки цели, px (котик выше клетки, палец шире курсора).
const USE_BOX: Rect2 = Rect2(-20.0, -44.0, 40.0, 58.0)
## Сам проём двери домика от точки VillageHouse.door_pos() (центр проёма, клетка над полом), px.
const ENTRY_DOOR: Rect2 = Rect2(-11.0, -30.0, 22.0, 46.0)
## Фора вещи, к которой зовёт карточка «Сейчас», в споре за E с дверцей котолёта, px.
const CARD_LEAD: float = 12.0
## Сколько кадров физики держится E после ПКМ или тапа — как короткое нажатие клавиши.
const USE_FRAMES: int = 3

## E «нажата» ещё столько кадров; _use_start — нажать с начала следующего кадра: тогда все,
## кто слушает E (_local_interaction_input, _do_interact), видят одно и то же нажатие.
var _use_e: int = 0
var _use_start: bool = false
## Это нажатие ПКМ ушло в «использовать»: до отпускания не ставит блок и не крутит.
var _use_mute: bool = false
## ПКМ или палец держат на терминале, ядре или починке: E зажата, пока их не отпустят.
var _use_hold: bool = false
## Куда показали: пока E нажата за игрока, курсор героя стоит здесь — E достаётся той вещи,
## по которой щёлкнули, даже если мышь или палец уже ушли.
var _use_at: Vector2 = Vector2.ZERO
var _use_rmb_prev: bool = false
var _use_frame: int = -1
## Сколько кадров физики щелчок вдогонку — ещё о починке: дети щёлкают очередью. Без этого первый
## камень снимал отметку, а второй щелчок уже крутил горелку или ставил камень туда, где висело
## облачко.
const MEND_KEEP: int = 60
## Щелчок туда же — не дальше стольких px от прошлого.
const MEND_SPOT: float = 12.0
## Постройка, которую только что чинили щелчком или тапом, куда показали и до какого кадра помним.
var _mended: MachineBase = null
var _mended_at: Vector2 = Vector2.INF
var _mended_until: int = -1
## Сколько раз ПКМ или тап сработали как E (сценарии).
var use_clicks: int = 0


## Что «использует» ПКМ или тап в мировой точке at: цель E под указателем ({} — ничего).
## placing — нажатие несёт смысл ПКМ (на телефоне — тап в режиме «строить»): постройку,
## которую ПКМ поворачивает, не трогаем — она повернётся; вещь в лапе со своим действием
## (звёздочку бросают, гондолу вешают) важнее «использовать». Тап в режиме «копать» ничего
## не ставит и не бросает — там вещь под пальцем открывается всегда.
## С камнем в лапе помятую или надкушенную чинят, а не крутят, и облачко над помятой — тоже она.
func use_target(at: Vector2, placing: bool = true) -> Dictionary:
	if _use_idle():
		return {}
	if house != null:
		return _house_use_target(at)
	var worn: MachineBase = _worn_under(at, placing) if _hand_mends() else null
	var cell: Vector2i = worn.cell if worn != null else _aim_cell(at)
	var m = World.machines.get(cell)
	# Датчик и огонёк соседа по ярмарке не крутят, а подсматривают (ET_SCHEME) — и в режиме «строить».
	# Зеркало поворачивается от тапа в обоих режимах («Тапни зеркало — оно повернётся», глава 2);
	# раздваивает его кнопка E или значок «E» над ним.
	if worn == null and (placing or m is Mirror) and m != null and is_instance_valid(m) and bool(m.can_turn) \
			and Game.fair.sites.scheme_at(cell) < 0:
		return {}
	# Цель E считается по клетке под указателем — как если бы курсор уже стоял здесь.
	var was: Vector2i = building_cell
	building_cell = cell
	var tg: Dictionary = interact_target(true)
	var entry: Dictionary = _entry_door(true)
	building_cell = was
	# Герой стоит у двери домика или котолёта: E войдёт в неё раньше любой цели, кроме
	# гондолы и станции главы (_local_interaction_input), а у котолёта — ещё доски склада и
	# сундука (rocket_entry). ПКМ и тап — так же: по двери — войти; мимо двери — ничего, иначе
	# «открыть сундук» завело бы в домик.
	if tg.get("kind", "") != ET_GONDOLA and not _station_near() and not entry.is_empty():
		return entry if USE_BOX.has_point(at - Vector2(entry["pos"])) else {}
	if tg.is_empty():
		return {}
	var kind: String = String(tg["kind"])
	if not (USE_TAP.has(kind) or USE_HOLD.has(kind)) or not _use_points_at(tg, at, cell):
		return {}
	if placing and _hand_takes_rmb(cell, tg.get("node")):
		return {}
	# В арке у колокольчика двора строят: с блоком в лапе звонит только щелчок по его клетке. Раньше
	# звонил щелчок и по клеткам вокруг, и ядро на его место в арке, стоя рядом, было не поставить.
	if placing and kind == ET_BELL and _hand_has_rmb() and cell != Vector2i(tg["cell"]):
		return {}
	return tg


## Лапам не до ПКМ и тапа: чужой герой, сон, гондола, открытое окно.
func _use_idle() -> bool:
	return not _net_view() or dead or sleeping or riding >= 0 or net_ride or _ui_blocking()


## Постройку есть зачем чинить: её помял налёт или убавилась прочность — тогда, если до неё
## дотянуться (издали её крутят, как целую; помятая всё равно стоит).
func _worn(m: MachineBase) -> bool:
	return m.raid_stopped or (m.hp < m.max_hp and m.global_position.distance_to(global_position) < E_STATION)


## Что чинит этот щелчок: постройку под ним, облачко «камень и молоток» над помятой — или ту, которую
## только что чинили отсюда же (null — чинить тут нечего). Клетка призрака схемы остаётся призраку, а
## блок под облачком в режиме «копать» — копке.
func _worn_under(at: Vector2, placing: bool) -> MachineBase:
	var m = World.machines.get(_aim_cell(at))
	if is_instance_valid(m):
		return m if _worn(m) else null
	if _mends_again(at):
		return _mended if _worn(_mended) else null
	var c: Vector2i = World.world_to_cell(at)
	if not GhostPlan.cell_entry(c).is_empty() or (not placing and World.is_solid_cell(c)):
		return null
	return MachinePlates.dented_at(at)


## Щелчок вдогонку за починкой: по той же постройке или туда же, куда щёлкнули камнем (MEND_KEEP).
func _mends_again(at: Vector2) -> bool:
	return Engine.get_physics_frames() < _mended_until and is_instance_valid(_mended) \
			and (World.machines.get(_aim_cell(at)) == _mended or at.distance_to(_mended_at) < MEND_SPOT)


## Щелчок или тап «почини»: далеко — сказать «подойди»; показали на облачко, а в лапе не камень —
## котик берёт его сам, как блок схемы (_ghost_step); постройка уже цела или камни кончились, а щёлкают
## всё туда же — ничего. true — нажатие отработано; иначе решает use_target: с камнем в лапе он и чинит.
func take_to_mend(at: Vector2, placing: bool = true) -> bool:
	if house != null or _use_idle():
		return false
	var armed: bool = _hand_mends()
	var m: MachineBase = _worn_under(at, placing)
	if _mends_again(at) and not (armed and m != null):
		return true
	# Без камня показали на саму постройку — у неё своё дело: сундук открывают. А блок в лапе ставят
	# и туда, где облачко.
	if m == null or (not armed and (m.cell == _aim_cell(at) or (placing and _hand_has_rmb()))):
		return false
	if m.global_position.distance_to(global_position) >= E_STATION:
		_notify(_come_closer(m), Color(1.0, 0.8, 0.5))
		return true
	if armed:
		return false
	for item: int in [IDs.I.STONE, IDs.I.SCRAP]:
		match _take_in_hand(item):
			Hand.READY:
				return false
			Hand.WAIT:
				_notify(Tr.pack("«%s» из рюкзака — в лапе. Нажми ещё раз", [Tr.word(DB.item_name(item))]), C_GHOST_NOTE, item)
				return true
	_notify("Чинят камнем или хламом, а в рюкзаке их нет. Накопай камня!", C_GHOST_DENY, IDs.I.STONE)
	return true


## В лапе то, чем чинят.
func _hand_mends() -> bool:
	var held: ItemStack = inv.selected_stack()
	return not held.is_empty() and (held.id == IDs.I.SCRAP or held.id == IDs.I.STONE)


## Дверь домика Мурграда или дверца котолёта, у которой стоит герой: E в неё войдёт
## (_local_interaction_input). {} — герой не у двери.
func _entry_door(pointed: bool = using()) -> Dictionary:
	var h = World.house_door_near(global_position, VillageHouse.DOOR_REACH)
	if h == null:
		h = rocket_entry(pointed)
	if h == null:
		return {}
	var door: Vector2 = h.door_pos()
	return {"kind": ET_ENTRY, "cell": World.world_to_cell(door), "node": h, "pos": door}


## Котолёт, в дверцу которого сейчас войдёт E (null — дверца далеко или E берёт вещь рядом).
## Одно правило для клавиши, ПКМ, тапа и подсказки HUD. Доска склада и её сундуки стоят у
## самого котолёта, и раньше дверца забирала E у них всегда: груз с этой стороны было не
## сдать (прогон «Снега» 23.12.2026). Теперь E — у того, на что показали: курсор на доске или
## сундуке — она, на проёме дверцы — котолёт; иначе — кто ближе к герою. Карточка зовёт к доске —
## доске фора; карточка «Садись в котолёт» — котолёт. С камнем в лапе так же чинят то, что стоит у
## дверцы.
## pointed — вещь только что показали щелчком или тапом: это сильнее карточки. А стоящий на доске
## курсор (на телефоне — прошлый тап) слабее неё: у дверцы E снова открывала бы склад.
func rocket_entry(pointed: bool = using()) -> Rocket:
	if Game.voyage == null:
		return null
	var rocket: Rocket = Game.voyage.rocket_door_near(global_position)
	if rocket == null:
		return null
	var thing: Dictionary = interact_target(pointed)
	var kind: String = String(thing.get("kind", ""))
	if kind != ET_STORAGE and kind != ET_CHEST and kind != ET_REPAIR:
		return rocket
	var door: Vector2 = rocket.door_pos()
	var called: Vector2 = UI.hud.card_at if UI.hud != null else Vector2.INF
	var called_in: bool = called.is_finite() and called.distance_to(door) < float(World.TILE)
	if building_cell == Vector2i(thing["cell"]):
		return rocket if called_in and not pointed else null
	if called_in or (building_cell.x >= 0 and ENTRY_DOOR.has_point(World.cell_to_world(building_cell) - door)):
		return rocket
	var at: Vector2 = thing["pos"]
	var gap: float = at.distance_to(global_position)
	if called.is_finite() and World.world_to_cell(called) == Vector2i(thing["cell"]):
		gap -= CARD_LEAD
	return null if gap < door.distance_to(global_position) else rocket


## В домике: то, что E сделает сейчас (дверь наружу, вещь, хозяин), — если указатель стоит
## на этом. Порядок тот же, что у клавиши (_local_interaction_input): дверь, потом ближняя
## вещь или хозяин — кто ближе к герою. {} — под указателем не то, что тронет E.
func _house_use_target(at: Vector2) -> Dictionary:
	if not is_instance_valid(house) or house.interior == null:
		return {}
	var it: HouseInterior = house.interior
	var pos: Vector2 = global_position
	if it.door_first(pos):
		var door: Vector2 = it.door_spawn()
		if not USE_BOX.has_point(at - door):
			return {}
		return {"kind": ET_ENTRY, "cell": World.world_to_cell(door), "node": house, "pos": door}
	var item: Dictionary = it.item_near(pos)
	var host: Dictionary = _house_cat_target(pos)
	if not host.is_empty() and (item.is_empty()
			or Vector2(host["pos"]).distance_to(pos) < it.item_pos(item).distance_to(pos)):
		return host if USE_BOX.has_point(at - Vector2(host["pos"])) else {}
	if item.is_empty():
		return {}
	# Вещь шире клетки (лежанка, полка) — рамка по её ширине.
	var spot: Vector2 = it.item_pos(item)
	var half: float = float(int(item["w"])) * HouseInterior.C * 0.5 + 6.0
	if not Rect2(-half, USE_BOX.position.y, half * 2.0, USE_BOX.size.y).has_point(at - spot):
		return {}
	return {"kind": ET_ENTRY, "cell": World.world_to_cell(spot), "node": house, "pos": spot}


## Герой у станции главы «Первый рейс»: E откроет её раньше двери домика.
func _station_near() -> bool:
	return Game.first_flight() and not Game.mission.target_at(global_position).is_empty()


## Вещь в лапе сама знает, что делать с ПКМ по этой цели: звёздочку ниндзя бросают, гондолу
## вешают у опоры, ведром черпают воду и льют в неё. Такое нажатие — вещи, а не
## «использовать»: иначе ПКМ гондолой по опоре звала бы гондолу, которой ещё нет (подсказка
## опоры так и говорит: «ПКМ гондолой у опоры — повесить»), а звёздочка, брошенная в ниндзя
## у сундука, открывала бы сундук.
func _hand_takes_rmb(cell: Vector2i, node) -> bool:
	var stack: ItemStack = inv.selected_stack()
	if stack.is_empty():
		return false
	var place: String = DB.item_place(stack.id)
	if place.begins_with("throw:"):
		return true
	if place.begins_with("gondola:"):
		return node is Pylon
	if place.begins_with("bucket:"):
		return World.get_tile_v(cell) == IDs.T.WATER or (stack.id == IDs.I.BUCKET_WATER and _can_rinse_splash(cell))
	if place.begins_with("flask:"):
		return World.get_tile_v(cell) == IDs.T.WATER
	return false


## У вещи в лапе есть своё дело для ПКМ (_do_place): блок ставят, семечко сажают, яблоко едят.
func _hand_has_rmb() -> bool:
	var stack: ItemStack = inv.selected_stack()
	return not stack.is_empty() and (DB.item_place(stack.id) != "" or World.seed_kind(stack.id) != ""
			or DB.item_food(stack.id) > 0.0 or LightThreads.kind_of(stack.id) != 0)


## Указатель at (клетка cell) стоит на самой цели tg, а не рядом с ней.
func _use_points_at(tg: Dictionary, at: Vector2, cell: Vector2i) -> bool:
	var kind: String = String(tg["kind"])
	var tc: Vector2i = tg["cell"]
	if kind == ET_TERMINAL:
		# Терминал — клетка мира: под указателем должен стоять он сам, а не место, где он был.
		return tc == cell and World.get_tile_v(tc) == IDs.T.TERMINAL
	if tg.get("node") is MachineBase or kind == ET_DOOR:
		return tc == cell
	if kind == ET_GIANT:
		return _giant_box(tg["node"]).has_point(at - Vector2(tg["pos"]))
	if kind == ET_STAR_ECHO:
		return tg["node"].hit(at)
	return USE_BOX.has_point(at - Vector2(tg["pos"]))


## Под указателем постройка с действием E, но герой до неё не дотягивается ("" — нет такой).
## ПКМ по далёкому сундуку говорит «подойди», а не ставит в его клетку блок. С камнем в лапе
## так же отвечает и облачко над помятой: у двери домика чинит не E, а шаг в сторону.
func _use_far(at: Vector2) -> String:
	var worn: MachineBase = _worn_under(at, true) if _hand_mends() else null
	var cell: Vector2i = worn.cell if worn != null else _aim_cell(at)
	# Дверь домика Мурграда под указателем, а герой до неё не дошёл.
	if _entry_door().is_empty() and not _hand_takes_rmb(cell, null):
		for h in World.village_houses:
			if is_instance_valid(h) and ENTRY_DOOR.has_point(at - (h as VillageHouse).door_pos()):
				return Tr.pack("Подойди к двери — и войдёшь")
	var m = World.machines.get(cell)
	if m == null or not is_instance_valid(m) or (bool(m.can_turn) and worn == null) or _hand_takes_rmb(cell, m):
		return ""
	# Та же проверка, что у цели E, но «стоя вплотную»: есть ли у постройки действие вообще.
	var near: Dictionary = _target_at(cell, (m as Node2D).global_position, false)
	var kind: String = String(near.get("kind", ""))
	return _come_closer(m) if USE_TAP.has(kind) or kind == ET_REPAIR else ""


func _come_closer(m: MachineBase) -> String:
	var item: int = MachineBase.machine_item_id(String(m.kind))
	return Tr.pack("Подойди ближе") if item == IDs.I.NONE else Tr.pack("Подойди ближе: %s", [Tr.word(DB.item_name(item), true)])


## Проглотить ли ПКМ: решение — на первом кадре нажатия и держится до отпускания (как
## _ghost_veto: спрашивают и постановка, и пакет ввода клиента — считаем раз в кадр физики).
func _use_veto(down: bool) -> bool:
	var f: int = Engine.get_physics_frames()
	if f != _use_frame:
		if f - _use_frame > 1:
			_use_rmb_prev = false
		_use_frame = f
		_use_step(down)
	return _use_mute


func _use_step(down: bool) -> void:
	var fresh: bool = down and not _use_rmb_prev
	_use_rmb_prev = down
	if not down:
		if _use_mute:
			use_end()
		_use_mute = false
		return
	if not fresh:
		return
	_use_mute = false
	var at: Vector2 = _mouse_pos()
	if take_to_mend(at):
		_use_mute = true
		return
	var tg: Dictionary = use_target(at, true)
	if tg.is_empty():
		var far: String = _use_far(at)
		if far != "" and not _ui_blocking() and house == null:
			_use_mute = true
			_notify(far, Color(1.0, 0.8, 0.5))
		return
	_use_mute = true
	use_begin(tg, at)


## Нажать E за игрока по цели tg в мировой точке at (ПКМ — _use_step, тап — TouchControls).
## Одно нажатие: с начала следующего кадра и на USE_FRAMES кадров (у клиента сети — на кадр
## дольше: пакет ввода уходит через кадр). Терминал и ядро — E зажата до use_end(). Починка — и то и
## другое: короткий щелчок не пропадёт, а пока держат — чинят дальше. Начинать её посреди кадра
## нельзя: камень дочинил бы сундук, а _local_interaction_input следующего кадра принял бы E за
## новое нажатие и открыл его.
## shown — куда показали, если это не точка вещи at: палец мог лечь на значок «E» над ней.
func use_begin(tg: Dictionary, at: Vector2, shown: Vector2 = Vector2.INF) -> void:
	var kind: String = String(tg.get("kind", ""))
	# Показать могли на облачко, а чинят постройку под ним.
	_use_at = Vector2(tg["pos"]) if kind == ET_REPAIR else at
	_mended = tg["node"] if kind == ET_REPAIR else null
	_mended_at = shown if shown.is_finite() else at
	use_clicks += 1
	if USE_HOLD.has(kind):
		_use_hold = true
	if kind == ET_REPAIR or not USE_HOLD.has(kind):
		_use_start = true


## ПКМ или палец отпустили: E, зажатая за игрока, отпущена.
func use_end() -> void:
	_use_hold = false


## E сейчас нажата за игрока (ПКМ или тап по вещи).
func using() -> bool:
	return _use_e > 0 or _use_start or _use_hold


## Она уже «нажата», а не ждёт начала следующего кадра.
func _use_down() -> bool:
	return _use_e > 0 or (_use_hold and not _use_start)


## E нажата, а трогать рядом нечего — открывается рюкзак, как в Minecraft (решение
## владельца, docs/kids-controls.md § 4). У вещи E по-прежнему её действие: рюкзак — только
## когда цели E нет вовсе. Закрывает его та же E (UI._input). На телефоне рюкзак — кнопка на
## экране; в домике, в гондоле и при открытом окне E занята своим.
var _void_e_prev: bool = false
## Сколько раз E открыла рюкзак (сценарии).
var void_e_opens: int = 0


func _void_e_input() -> void:
	if not _net_view():
		return
	var e: bool = _key(KEY_E)
	var fresh: bool = e and not _void_e_prev
	_void_e_prev = e
	# Нажатие за игрока (правая кнопка или тап по вещи) — не клавиша: рюкзак оно не открывает.
	if not fresh or using() or _e_took or _e_used or uses_touch() or house != null or riding >= 0 \
			or net_ride or _ui_blocking() or _end_screen_open():
		return
	if not interact_target().is_empty():
		return
	void_e_opens += 1
	UI.toggle_inventory()


## Такт «использовать»: в начале кадра ввода, до всех, кто читает E.
func _use_tick() -> void:
	if _mended != null and using():
		_mended_until = Engine.get_physics_frames() + MEND_KEEP
	if _use_e > 0:
		_use_e -= 1
	if _use_start:
		_use_start = false
		_use_e = USE_FRAMES + (1 if net_role == NetRole.OWNER else 0)


# --- Призрак схемы ведёт руку (GhostPlan, docs/logic.md «Построить по схеме») ---------
## Раньше в клетку призрака вставало то, что в лапе: с камнем в руке вместо пианино
## вставал камень, а второй тап по готовому блоку «поворачивал» его — у пианино это
## нота, у задержки время, и схема молча ломалась (отзыв: «чертежи работают странно»).
## Теперь ПКМ или тап по клетке призрака сам берёт нужный блок; нет его — говорит, чего
## не хватает; настроенный блок не крутит, пока призрак на месте. Решает свой герой, до
## отправки ввода хосту. В сетевой игре так же ведут и призраки товарищей (GhostPlan.team):
## схему строят вместе.
const C_GHOST_NOTE: Color = Color(0.75, 0.95, 1.0)
const C_GHOST_DENY: Color = Color(1.0, 0.75, 0.55)
## Итог _take_in_hand: предмет уже в лапе; команда ушла хосту — нажать ещё раз; предмета нет.
enum Hand { READY, WAIT, NONE }


## Проглотить ли ПКМ: решение — на первом кадре нажатия и держится до отпускания.
## Спрашивают и постановка, и пакет ввода клиента — считаем раз в кадр физики.
func _ghost_veto(down: bool) -> bool:
	var f: int = Engine.get_physics_frames()
	if f != _ghost_frame:
		# Кадры пропущены (окно, домик, сон): прошлое «нажата» уже не про это нажатие.
		if f - _ghost_frame > 1:
			_ghost_rmb_prev = false
		_ghost_frame = f
		_ghost_step(down)
	return _ghost_mute


func _ghost_step(down: bool) -> void:
	var fresh: bool = down and not _ghost_rmb_prev
	_ghost_rmb_prev = down
	if not down:
		_ghost_mute = false
		_ghost_cell = Vector2i(-1, -1)
		return
	if not GhostPlan.any() or house != null or riding >= 0 \
			or dead or sleeping or _ui_blocking():
		_ghost_mute = false
		return
	var cell: Vector2i = World.world_to_cell(_mouse_pos())
	if not fresh:
		# Протяжка зажатой ПКМ (стена из камня) по клеткам призрака: чужой блок в них
		# не встаёт. Блок по схеме ставит новое нажатие.
		if cell != _ghost_cell:
			_ghost_cell = cell
			_ghost_mute = not GhostPlan.cell_entry(cell).is_empty()
		return
	_ghost_cell = cell
	_ghost_mute = false
	var e: Dictionary = GhostPlan.cell_entry(cell)
	if e.is_empty():
		return
	var need: int = int(e["item"])
	var need_name: String = DB.item_name(need)
	var at: Vector2 = World.cell_to_world(cell)
	if at.distance_to(global_position) > REACH:
		_ghost_mute = true
		if global_position.y - at.y > REACH * 0.7:
			_notify("Высоко — построй ступеньки и заберись к призраку", Color(1.0, 0.6, 0.5))
		else:
			_notify(Tr.pack("%s — подойди к призраку ближе", [Tr.word(DENY_FAR)]), Color(1.0, 0.6, 0.5))
		return
	if bool(e["done"]):
		var set_m = World.machines.get(cell)
		# С камнем в лапе помятую или надкушенную не крутят, а чинят (use_target).
		if set_m != null and is_instance_valid(set_m) and bool(set_m.can_turn) and not (_hand_mends() and _worn(set_m)):
			_ghost_mute = true
			_notify(Tr.pack("«%s» уже стоит как на схеме — крутить не нужно", [Tr.word(need_name)]), C_GHOST_NOTE, need)
		return
	if bool(e["busy"]):
		_ghost_mute = true
		var other = World.machines.get(cell)
		if other != null and is_instance_valid(other):
			_notify(Tr.pack("Клетка занята: убери «%s» — по схеме здесь «%s»", [
					Tr.word(DB.item_name(MachineBase.machine_item_id(String(other.kind)))), Tr.word(need_name)]), C_GHOST_DENY, need)
		else:
			_notify(Tr.pack("Клетка занята: выкопай её — по схеме здесь «%s»", [Tr.word(need_name)]), C_GHOST_DENY, need)
		return
	match _take_in_hand(need):
		Hand.WAIT:
			_ghost_mute = true
			_notify(Tr.pack("«%s» из рюкзака — в лапе. Нажми на призрак ещё раз", [Tr.word(need_name)]), C_GHOST_NOTE, need)
		Hand.NONE:
			_ghost_mute = true
			_notify(Tr.pack("Сюда нужен блок «%s» — в рюкзаке его нет", [Tr.word(need_name)]), C_GHOST_DENY, need)


## Взять предмет в лапу: ячейка хотбара, где он лежит; лежит глубже в рюкзаке — меняется
## местами с тем, что в лапе. У клиента обмен делает хост (команда MOVE): Hand.WAIT.
func _take_in_hand(item: int) -> int:
	var sel: ItemStack = inv.selected_stack()
	if not sel.is_empty() and sel.id == item:
		return Hand.READY
	var bar: int = mini(inv.hotbar_size, inv.slots.size())
	for i in bar:
		if not inv.slots[i].is_empty() and inv.slots[i].id == item:
			inv.selected = i
			return Hand.READY
	for i in range(bar, inv.slots.size()):
		var st: ItemStack = inv.slots[i]
		if st.is_empty() or st.id != item or not inv.is_open(i):
			continue
		if net_role == NetRole.OWNER:
			InvOps.send(NetCodec.InvOp.MOVE, {"from": NetCodec.Box.INV, "fslot": i, "to": NetCodec.Box.INV,
					"tslot": inv.selected, "id": item, "n": st.count, "flags": NetCodec.MOVE_SWAP,
					"cell": NetCodec.CELL_NONE})
			return Hand.WAIT
		inv.swap(inv.selected, i)
		return Hand.READY
	# Мастерская (ADR-011): блока в рюкзаке нет — он появляется сам, вещей там сколько угодно.
	# Рюкзак полон — тогда уж «нет»: призрак скажет, чего ждёт.
	if Game.creative and Creative.listed(item) and inv.add(item, Creative.batch(item)) < Creative.batch(item):
		return _take_in_hand(item)
	return Hand.NONE


## Курсор (или палец) лежит на нарисованном HUD: карточка, плашка, хотбар.
## Сценарий кладёт экранную точку в test_input["screen_mouse"] — мировой
## курсор при этом остаётся на клетке, и клик не должен её копать.
func _pointer_on_hud() -> bool:
	# Герой клиента на хосте: его палец — на его экране, HUD хоста тут ни при чём
	# (и перебор плашек на каждого прокси — пятая часть времени кадра сервера).
	if net_role == NetRole.PROXY:
		return false
	var hud: Node = UI.hud
	if hud == null:
		return false
	var screen: Vector2 = _screen_pointer()
	if hud.covers_screen(screen):
		return true
	if hud.has_method("hotbar_screen_rect") and hud.hotbar_screen_rect().has_point(screen):
		return true
	return false


func _screen_pointer() -> Vector2:
	if test_input.has("screen_mouse"):
		return test_input["screen_mouse"]
	# Шов сценария подменяет мир, но не экран. Мышь окна в headless — (0, 0),
	# а это угол карточки: без явной точки клик по миру не глотаем.
	if not test_input.is_empty():
		return Vector2(-1.0, -1.0)
	if touch_input.has("screen"):
		return touch_input["screen"]
	# Прицел геймпада — у котика, а курсор мыши спрятан и стоит где придётся (хоть на хотбаре):
	# курки по миру он не глотает.
	if _pad_aim():
		return Vector2(-1.0, -1.0)
	return get_viewport().get_mouse_position()


## Позиция «курсора» в мире (см. _key). Пока E нажата за игрока (ПКМ или тап по вещи) —
## точка, куда показали: мышь и палец за три кадра успевают уйти.
func _mouse_pos() -> Vector2:
	if _use_down():
		return _use_at
	if test_input.has("mouse"):
		var m: Vector2 = test_input["mouse"]
		return m
	if touch_input.has("mouse"):
		var t: Vector2 = touch_input["mouse"]
		return t
	if _pad_aim():
		return GamePad.aim(global_position, facing, StarEcho.pad_far(self))
	return get_global_mouse_position()


## Целится правый стик геймпада: последним трогали геймпад (GamePad.active), а не мышь.
func _pad_aim() -> bool:
	return GamePad.active and _pad_hero()


func _slash_at(mouse: Vector2) -> bool:
	var aimed: Node2D = null
	var touch_swing: bool = not test_input.has("mouse") and not test_input.has("mouse_buttons") \
			and touch_input.has("mouse_buttons")
	if touch_swing:
		aimed = _touch_aimed_phantom()
	var foe: Node = aimed
	# Звёздочка ниндзя рядом с героем или под курсором — взмах отбивает её обратно.
	if foe == null and slash_cd <= 0.0 and _deflect_shuriken(mouse):
		return true
	if foe == null:
		for p in get_tree().get_nodes_in_group("phantom"):
			if p.global_position.distance_to(mouse) < 20.0:
				foe = p
				break
	# Ночная птица (элитры) — тот же взмах, после фантомов: бой важнее охоты. С сачком в лапе
	# (#1210, ADR-025 § 11) птицу ловят живой, и сачок достаёт дальше когтей (Balance.NET_REACH).
	var net: bool = inv.selected_stack().id == IDs.I.NET
	if foe == null:
		# Взмах героя клиента приходит с опозданием (пинг + сглаживание марионетки):
		# хост сверяет и с тем, где птица была долю секунды назад.
		var reach: float = Balance.NET_REACH if net else 20.0
		for b in get_tree().get_nodes_in_group("bird"):
			if bool(b.get("alive")) and b.hit_test(mouse, reach, net_role == NetRole.PROXY):
				foe = b
				break
	# Котики-ниндзя, червь и Большой Мур (его взмах только обижает). У клиента это
	# марионетки: урон считает хост по прокси героя (#417), здесь — взмах и вспышка,
	# а клетка за спиной моба не копается.
	if foe == null:
		# С лакомством в лапе червя не бьют — его угощают (E): промах мышью не отнимет сердечко.
		var treat: bool = WormPets.is_bait(inv.selected_stack().id)
		# Мячик у лап спокойного Мура (ADR-022, § 9): взмах бьёт по мячику, а не обижает Мура.
		var spare_calm: bool = _ball_aimed(mouse) != null
		# То же, когда лапы заняты делом (23.12.2026): рубим дерево, у которого он гуляет, или нажатие
		# уже копает и рубит, а он подошёл под курсор. Взмах, начатый по самому Муру, — как раньше.
		if not spare_calm:
			spare_calm = _press_works or _plant_aimed(mouse) != null
		for group in ["ninja", "worm", "giant_cat"]:
			if treat and group == "worm":
				continue
			for m in get_tree().get_nodes_in_group(group):
				if bool(m.get("net_puppet")) and (int(m.get("flags")) & CatMob.F_FREED) != 0:
					continue
				if spare_calm and group == "giant_cat" and (int(m.get("flags")) & CatMob.F_ANGRY) == 0:
					continue
				if m.hit_test(mouse, 16.0, net_role == NetRole.PROXY):
					foe = m
					break
			if foe != null:
				break
	if foe == null:
		# Друг-мячик под курсором (городское зелье, ADR-029 § 18): взмах пинает его. Нажатие
		# занято им до отпускания — клетку за ним оно не копает.
		var friend: Player = _hero_ball_aimed(mouse)
		if friend != null:
			if slash_cd <= 0.0:
				_kick_hero_ball(friend, mouse)
			return true
		# Врагов под курсором нет, а мячик есть (ADR-022): взмах бьёт по нему. Нажатие
		# занято им до отпускания — клетку за мячиком оно не копает.
		var ball: ToyBall = _ball_aimed(mouse)
		if ball == null:
			return false
		if slash_cd <= 0.0:
			_kick_ball(ball, mouse)
		return true
	# Цель выбрана — нажатие принадлежит удару до отпускания, даже на кулдауне.
	if slash_cd > 0.0:
		return true
	var prey: Node = aimed if aimed != null else foe
	if net and prey is Bird:
		return _net_catch(prey as Bird, (prey as Node2D).global_position if aimed != null else mouse)
	# Сенсорный прицел берёт фантома в PHANTOM_GRAB (26 px), а взмах мыши — только
	# ближе 20. Палец на 21–26 px от фантома прицел уже выбрал, но точка пальца
	# до тела не достаёт. Бьём того, кого прицел взял, не ближайшего. Мышь и
	# test_input порог 20 не теряют: у сценария свой «курсор».
	if aimed != null:
		return _hit_phantom(aimed, aimed.global_position)
	return _hit_phantom(foe, mouse)


## Фантом, которого TouchControls уже взял в прицел (aim_foe, точка — его центр).
## Нет узла или прицел смотрит в клетку — null: тогда действует порог 20 px.
func _touch_aimed_phantom() -> Node2D:
	var tc: Node = get_tree().get_first_node_in_group("touch_controls")
	if tc == null or not bool(tc.get("aim_foe")):
		return null
	var point: Vector2 = tc.get("_aim_point")
	var best: Node2D = null
	var best_d: float = 8.0
	for group in ["phantom", "bird", "ninja", "worm", "giant_cat"]:
		for p in get_tree().get_nodes_in_group(group):
			var d: float = (p as Node2D).global_position.distance_to(point)
			if d < best_d:
				best_d = d
				best = p
	return best


## Взмах сачком по ночной птице (#1210, ADR-025 § 11): ловит её живой. Ловит тот, кто считает
## птицу (хост, одиночная; у клиента птица — марионетка, его взмах ловит прокси у хоста).
func _net_catch(b: Bird, at: Vector2) -> bool:
	slash_cd = 0.45
	_sfx_here("pickup", -8.0, 1.6)
	b.catch(self)
	_make_slash_fx(at)
	return true


## Сачок поймал птицу этого края (Bird.catch): она идёт в птичий альбом того, кто поймал.
## Альбом — в профиле игрока: герою клиента его пишет его устройство, по личному событию.
func bird_caught() -> void:
	var land: int = Biomes.ORDER.find(World.biome)
	if land < 0:
		return
	if net_role == NetRole.PROXY:
		Net.send_on(2, NetCodec.Msg.EVENT, NetCodec.encode_album(global_position, NetCodec.ALBUM_BIRDS, land), peer_id)
	else:
		album_granted(NetCodec.ALBUM_BIRDS, land)


func _hit_phantom(p: Node, at: Vector2) -> bool:
	slash_cd = Balance.CLAW_CD
	_sfx_here("hit", -6.0, 1.4)
	if p is CatMob:
		p.take_damage(Balance.CLAW_DMG, global_position, self)   # котику-мобу важно, кто ударил
	else:
		p.take_damage(Balance.CLAW_DMG, global_position)
	_make_slash_fx(at)
	note_team_play()
	if net_role == NetRole.LOCAL:
		Game.hit_stop(HITSTOP_SEC)
	return true


## Отбить звёздочку ниндзя: летит к герою ближе 26 px или под курсором ближе 14 px.
## Отражённая летит в бросившего и расколдовывает его. На телефоне курсор на звёздочку
## ставит сам тап (TouchControls.star_target): пальцем в летящую не попасть.
func _deflect_shuriken(mouse: Vector2) -> bool:
	for s in get_tree().get_nodes_in_group("shuriken"):
		var sh: Shuriken = s as Shuriken
		if sh == null or sh.reflected or sh.stuck > 0.0:
			continue
		var near_me: float = sh.global_position.distance_to(global_position)
		# Герою клиента — с запасом на пинг: звёздочка у хоста уже ближе, чем он видел.
		var reach: float = 34.0 if net_role == NetRole.PROXY else 26.0
		# И курсор клиента стоит там, где звёздочка была долю секунды назад: сверяем со следом.
		var aimed: float = sh.global_position.distance_to(mouse)
		if net_role == NetRole.PROXY:
			aimed = Geometry2D.get_closest_point_to_segment(mouse,
					sh.global_position - sh.vel * STAR_LAG, sh.global_position).distance_to(mouse)
		if near_me < reach or (aimed < 14.0 and near_me < REACH):
			slash_cd = 0.3
			# У клиента звёздочка — марионетка: отбивает её хост по прокси героя, здесь —
			# только взмах (и нажатие не уходит в копку клетки за звёздочкой).
			if not sh.net_puppet:
				sh.reflect(self)
			_sfx_here("hit", -4.0, 2.4)
			_make_slash_fx(sh.global_position)
			return true
	return false


func _empulse() -> void:
	emp_max = EMP_BASE * Skills.pulse_k(skills)   # «Заряд Зелёнчика»
	emp_cd = emp_max
	var roar: bool = roars()   # в смеси тирекс (§ 26): голос у рыка свой (TrexRoar)
	var voice: int = mix_voice()
	if voice == 0:
		reactions.pulse()
		_sfx_here("power", -8.0)
		_fx(NetCodec.Fx.RING_EMP, global_position)
	else:
		_fx(NetCodec.Fx.RING_EMP, global_position, TrexRoar.FX_ARG if roar else MixSneeze.arg_of(voice))
	if voice != 0 and not roar:
		MixSneeze.blow(self, voice)
	for p in get_tree().get_nodes_in_group("phantom"):
		var far: float = p.global_position.distance_to(global_position)
		if roar and _fears_roar(p):
			if far < 130.0:
				p.take_damage(10.0, global_position)
			if far < Balance.ROAR_R:
				p.force_flee(Balance.ROAR_TIME, global_position)
		elif far < 130.0:
			# Тень с рыбками из копилки бросает их, как от сирены (docs/workers.md): игра
			# обещает это хозяину, а удар ниже возвращает тень в погоню с добычей.
			p.drop_fish()
			p.apply_stun(3.0)
			p.take_damage(10.0, global_position)
	# Импульс задевает и котиков-мобов: ниндзя — урон, Большого Мура — обижает.
	# Рык Мура не трогает: он сам так шипит на теней.
	for group in ["ninja", "worm"] if roar else ["ninja", "worm", "giant_cat"]:
		for m in get_tree().get_nodes_in_group(group):
			if not bool(m.get("net_puppet")) and (m as Node2D).global_position.distance_to(global_position) < 130.0:
				m.take_damage(30.0, global_position, self)


## Бежит ли тень от рыка. Налёт на базу и осада идут своим курсом (как мимо Большого Мура), лазутчика
## ярмарки ловят, а не гонят: им рык — обычный импульс.
static func _fears_roar(p: Node) -> bool:
	return not bool(p.get("raid")) and not p._on_siege() and int(p.get("spy")) <= 0


## Клетка, которую копнёт ЛКМ с курсором в точке mouse: первая твёрдая клетка на луче от
## героя к курсору (сквозь стену копать нельзя — единое правило с тапом на телефоне), если
## она копаемая и в радиусе. (-1, -1) — копать нечего.
func dig_target(mouse: Vector2) -> Vector2i:
	if not mouse.is_finite():
		return Vector2i(-1, -1)
	# От центра клетки героя, как у турели и фантомов: луч из точки ног цепляет пол.
	var origin: Vector2 = World.cell_to_world(World.world_to_cell(global_position))
	# После смены сцены мировые координаты указателя могут уйти далеко за карту.
	# Запас покрывает смещение героя от центра и дальний край доступной клетки.
	var end := origin + (mouse - origin).limit_length(REACH + 2.0 * World.TILE)
	var hit: Vector2i = World.first_solid_on_ray(origin, end, true, true)
	if hit.x < 0 or not can_dig(hit):
		return Vector2i(-1, -1)
	if World.cell_to_world(hit).distance_to(global_position) > REACH:
		return Vector2i(-1, -1)
	return hit


## Можно ли копать клетку: твёрдая, не машина и не слишком крепкая (как _do_mining).
## В мастерской (ADR-011) фундаменты базы и Мурграда тоже копаются: карта своя. Коренную
## породу и Радужное ядро не берёт и она.
static func can_dig(c: Vector2i) -> bool:
	var tid: int = World.get_tile_v(c)
	return tid != IDs.T.AIR and not DB.is_liquid(tid) and DB.tile_hard(tid) <= 100.0 \
			and (Game.creative or not World.is_protected(c))


## Нажатая ЛКМ на твёрдую клетку под курсором, которую копать нельзя (упёрлись в другую
## или далеко): помечаем её красным крестом на DIG_DENIED_TIME секунд, раз на нажатие.
func _flag_denied(cursor_cell: Vector2i) -> void:
	var denied: bool = World.is_solid_cell(cursor_cell) and cursor_cell != dig_cell
	if denied and (not _lmb_was or dig_denied_cell != cursor_cell):
		dig_denied_cell = cursor_cell
		dig_denied_t = DIG_DENIED_TIME
	_lmb_was = true


## Пауза быстрой копки мастерской, с: пока больше нуля, зажатая кнопка клетку не ломает.
var _fast_dig_cd: float = 0.0


func _do_mining(cell: Vector2i, dt: float) -> void:
	var tid: int = World.get_tile_v(cell)
	if tid == IDs.T.AIR:
		mining_progress = 0.0
		return
	if DB.tile_hard(tid) > 100.0:
		return
	if Game.creative:
		# Мастерская: клетка за удар. Клик ломает сразу, зажатая кнопка — не чаще
		# Balance.CREATIVE_DIG_GAP (счёт паузы — _pointer_actions).
		mining_cell = cell
		mining_progress = 0.0
		if _fast_dig_cd <= 0.0:
			_fast_dig_cd = Balance.CREATIVE_DIG_GAP
			_break_tile(cell)
		return
	if mining_cell != cell:
		mining_cell = cell
		mining_progress = 0.0
	mining_progress += dt / maxf(0.15, DB.tile_hard(tid)) * dig_k()
	noise = maxf(noise, 46.0)
	if fmod(mining_progress, 0.35) < dt:
		_sfx_here("mine", -14.0, randf_range(0.85, 1.2))
		_fx(NetCodec.Fx.CHIP_TILE, World.cell_to_world(cell), tid)
	if mining_progress >= 1.0:
		mining_progress = 0.0
		_break_tile(cell)


func _break_tile(cell: Vector2i) -> void:
	if Game.fair.sites.site_at(cell) != 0:
		_notify("Здесь хозяйство соседа по ярмарке.", Color(1.0, 0.85, 0.6))
		return
	# Дно и стенки держат воду. Клетки над поверхностью остаются общими.
	if Net.is_host() or NetLapse.forced:
		for side in [Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT]:
			if World.get_tile_v(cell + side) == IDs.T.WATER and _protected_pond(cell + side):
				return
	var tid: int = World.get_tile_v(cell)
	var drop: int = DB.tile_drop(tid)
	World.set_tile(cell.x, cell.y, IDs.T.AIR)
	if Game.creative:
		# Мастерская: добычи нет — вещей там сколько угодно, а рюкзак не резиновый. Дерево без
		# опоры всё равно падает, только брёвен не оставляет. В счёт добычи клетка не идёт.
		var over: int = World.get_tile(cell.x, cell.y - 1)
		if tid == IDs.T.TREE or tid == IDs.T.LEAVES or over == IDs.T.TREE or over == IDs.T.LEAVES:
			World.fix_floating_near(cell)
		_sfx_here("break", -8.0, randf_range(0.9, 1.15))
		_fx(NetCodec.Fx.CHIP_TILE, World.cell_to_world(cell), tid)
		return
	# Сломан ствол или ветка — крона, оставшаяся без опоры, падает. Под деревом
	# выкопали землю — тоже: раньше оно висело в воздухе. Упавшие стебли дают брёвна,
	# как срубленные по одному (отзыв ребёнка, ноябрь 2026: «срубил низ — дерево
	# пропало, а брёвен нет»; выгоднее было рубить сверху вниз — нелогично).
	var above: int = World.get_tile(cell.x, cell.y - 1)
	if tid == IDs.T.TREE or tid == IDs.T.LEAVES or above == IDs.T.TREE or above == IDs.T.LEAVES:
		var fx_left: int = 8
		for f in World.fix_floating_near(cell):
			if int(f[1]) != IDs.T.TREE:
				continue
			var at: Vector2 = World.cell_to_world(f[0])
			ItemEntity.drop(IDs.I.LOG, 1, at)
			if fx_left > 0:
				fx_left -= 1
				_fx(NetCodec.Fx.CHIP_TILE, at, IDs.T.TREE)
	_sfx_here("break", -8.0, randf_range(0.9, 1.15))
	_fx(NetCodec.Fx.CHIP_TILE, World.cell_to_world(cell), tid)
	Game.stats_mined += 1
	PlayDiary.act(self, "dig", tid)   # дневник прогона (#1479)
	note_team_play()
	if _ore_drop(drop):
		Game.stats_ore += 1
	if drop != IDs.I.NONE:
		ItemEntity.drop(drop, 1, World.cell_to_world(cell))
		# «Котячья удача»: в руде — вторая.
		if _ore_drop(drop) and randf() < Skills.luck(skills):
			ItemEntity.drop(drop, 1, World.cell_to_world(cell) + Vector2(0.0, -4.0))
			_notify(Tr.pack("Котячья удача! Ещё %s", [Tr.word(DB.item_name(drop), true)]), Color(1.0, 0.9, 0.5), drop)
	# Обшивка на сломанной клетке остаётся: это фон, не часть тайла.


## Открыть или закрыть дверь. Герой в проёме не даёт закрыть — иначе его замурует.
func _toggle_door(cell: Vector2i) -> void:
	var tid: int = World.get_tile_v(cell)
	if tid != IDs.T.DOOR and tid != IDs.T.DOOR_OPEN:
		return
	if tid == IDs.T.DOOR_OPEN and _cell_hits_hero(cell):
		_notify(DENY_HERO, Color(1.0, 0.6, 0.5))
		return
	var next: int = IDs.T.DOOR if tid == IDs.T.DOOR_OPEN else IDs.T.DOOR_OPEN
	World.set_tile(cell.x, cell.y, next)
	_sfx_here("place", -16.0, 0.7 if next == IDs.T.DOOR_OPEN else 0.55)


## Снять обшивку с клетки и вернуть предмет. Стену и дверь снимает копка.
func _break_sheath(cell: Vector2i) -> bool:
	var code: int = World.sheath_at(cell)
	if code == World.SHEATH_NONE:
		return false
	World.set_sheath(cell, World.SHEATH_NONE)
	ItemEntity.drop(World.sheath_item(code), 1, World.cell_to_world(cell))
	_sfx_here("break", -10.0, 1.2)
	return true


## Руда свободной цели: уголь, медь, железо, кристалл. Хлам и камень — нет.
func _ore_drop(drop: int) -> bool:
	return drop == IDs.I.COAL or drop == IDs.I.COPPER_ORE \
			or drop == IDs.I.IRON_ORE or drop == IDs.I.CRYSTAL


## Почему клетку нельзя занять предметом в руке. Пустая строка — можно.
## Тексты приёмки (#312): «Занято», «Далеко», «Пересекается с героем».
const DENY_BUSY: String = "Занято"   # i18n: таблица — переводит сток (Game.notify)
const DENY_FAR: String = "Далеко"   # i18n: таблица — переводит сток (Game.notify)
const DENY_HERO: String = "Пересекается с героем"   # i18n: таблица — переводит сток (Game.notify)

func place_denial(cell: Vector2i) -> String:
	if not World.in_bounds(cell.x, cell.y):
		return DENY_FAR
	# Редактор карты ставит в любую клетку: лапа у него не кончается, и котика на карте нет.
	if not editing and World.cell_to_world(cell).distance_to(global_position) > REACH:
		return DENY_FAR
	var tid: int = World.get_tile_v(cell)
	# Открытая дверь — проход, но клетка уже занята створкой: вторую не ставим.
	if tid == IDs.T.DOOR_OPEN or (tid != IDs.T.AIR and not DB.is_liquid(tid)) or World.machines.has(cell):
		return DENY_BUSY
	if not editing and _cell_hits_hero(cell):
		return DENY_HERO
	return ""


func _cell_hits_hero(cell: Vector2i) -> bool:
	var r: Rect2 = Rect2(Vector2(cell.x * World.TILE, cell.y * World.TILE), Vector2(World.TILE, World.TILE))
	var pr: Rect2 = Rect2(global_position - body * 0.5, body)
	return r.intersects(pr)


func _protected_pond(cell: Vector2i) -> bool:
	if not Net.is_host() and not NetLapse.forced and Game.fair.sites.site_at(cell) == 0:
		return false
	var pond: Dictionary = Fishery.body_at(cell)
	if not NetLapse.pond_locked(pond, WormPets.uid_of(self)):
		return false
	_notify(NetLapse.pond_pack(Fishery.owner_of(pond)), Color(1.0, 0.85, 0.6))
	return true


func _do_place(cell: Vector2i, fresh: bool = true) -> void:
	if Game.fair.sites.site_at(cell) != 0:
		if fresh:
			_notify("Здесь хозяйство соседа по ярмарке.", Color(1.0, 0.85, 0.6))
		return
	# ПКМ по поворотной постройке (конвейер, манипулятор, блоки луча) — повернуть.
	# Удержание не крутит по кругу: один поворот на одно нажатие.
	var turnable: MachineBase = World.machines.get(cell)
	if turnable != null and turnable.can_turn:
		# Постройки базы и глав (permanent: разобрать нельзя) не крутятся: тап мимо
		# зеркала по горелке лагеря уводил луч, и глава ломалась без объяснения (плейтест).
		# Исключение — turn_free: зеркала главы стоят на месте, но повернуть их — и есть задача.
		if turnable.permanent and not turnable.turn_free:
			if fresh:
				_notify("Это часть базы — её не поворачивают.", Color(1.0, 0.8, 0.5))
			return
		# Ящик червя хозяина, которого нет в мире: поворот меняет образец груза — это настройка
		# чужого хозяйства (Chest.settings_denied). Клиент знает о замке из записи сети сундука.
		var turn_denied: String = (turnable as Chest).settings_pack(self) if turnable is Chest else ""
		if turn_denied != "":
			if fresh:
				_notify(turn_denied, NetLapse.NOTE_COLOR)
			return
		if fresh:
			turnable.turn()
			# Поворот, у которого есть смысл словами (ящик червя: что теперь носит червь —
			# или почему не понесёт), говорит о себе сам. Считает тот, кто считает мир.
			if Net.is_authority() and turnable.has_method("turned_note"):
				for line in turnable.turned_note(self):
					_notify(String(line), Color(0.85, 0.92, 1.0), MachineBase.machine_item_id(String(turnable.kind)))
		_sfx_here("place", -14.0, 1.3)
		return
	var stack: ItemStack = inv.selected_stack()
	if stack.is_empty():
		return
	# Семечко: ПКМ — посадить в клетку над землёй.
	if World.seed_kind(stack.id) != "":
		if fresh:
			var why_seed: String = Game.plant_seed(self, stack.id, cell, stack.dna)
			if why_seed != "":
				_notify(why_seed, Color(1.0, 0.75, 0.55))
			else:
				var sown_kind: String = World.seed_kind(stack.id)
				PlayDiary.act(self, "plant", stack.id)
				_spend_hand()
				_sfx_here("place", -10.0, 1.4)
				_notify(_seed_note(sown_kind), Color(0.7, 1.0, 0.7))
		return
	# Еда (яблоко, вишня): ПКМ — съесть, лечит.
	var food: float = DB.item_food(stack.id)
	if food > 0.0:
		if fresh:
			_eat(stack.id, food)
		return
	# Лепестки цветка света: ПКМ — вшить в нашивку нитку света (LightThreads).
	if LightThreads.kind_of(stack.id) != 0:
		if fresh:
			_thread_press()
		return
	var place: String = DB.item_place(stack.id)
	if place == "":
		return
	# Шейпер (docs/ski.md): ПКМ по снегу — следующая форма клетки; сам он не ставится.
	if place.begins_with("shape:"):
		if fresh:
			_shape_snow(cell)
		return
	# Гондола (канатка): вешается на канат у опоры под курсором.
	if place.begins_with("gondola:"):
		if fresh:
			_hang_gondola(cell)
		return
	# Ведро (docs/workers.md § 4): по воде — зачерпнуть, с водой — вылить, с рыбкой — выпустить.
	if place.begins_with("bucket:"):
		if fresh:
			_use_bucket(cell, stack.id)
		return
	# Пустая склянка (#1058): по воде — набрать воды.
	if place.begins_with("flask:"):
		if fresh:
			_fill_flask(cell)
		return
	# Перо ночной птицы (ADR-025): взмах, клетка ни при чём (обычно его ловит _pointer_actions).
	if place.begins_with("wave:"):
		if fresh:
			_wave_hand()
		return
	# Удержание ПКМ ставит блоки рядом (рисовать стену удобно), а машину — только
	# новым нажатием: курсор съезжал на соседнюю клетку, и вставала вторая машина
	# («случайно поставили два смесителя», плейтест, ноябрь 2026).
	if place.begins_with("machine:") and not fresh:
		return
	var why: String = place_denial(cell)
	if why != "":
		if fresh:
			_notify(why, Color(1.0, 0.6, 0.5))
		return
	if World.get_tile_v(cell) == IDs.T.WATER and _protected_pond(cell):
		return
	if place.begins_with("sheath:"):
		_place_sheath(cell, stack)
		return
	if place.begins_with("tile:"):
		var tid: int = int(place.substr(5))
		if not World.tile_place_ok(cell, tid):   # решётка — только на вентиляцию (#31)
			_notify("Решётку ставят на вентиляцию.", Color(1.0, 0.6, 0.5))
			return
		World.set_tile(cell.x, cell.y, tid)
		# Блок на клетке постройки соседа по миру: он запомнит, чей это блок, и вернёт (ADR-009, § 21).
		KeeperPost.note_block(cell, tid, self)
		Game.day_placed += 1
		PlayDiary.act(self, "place", stack.id)
		note_team_play()
		_reach_for(cell)
		_spend_hand()
		_sfx_here("place", -10.0)
	elif place.begins_with("machine:"):
		# «machine:» — 8 символов, вид машины начинается с девятого.
		var kind: String = place.substr(8)
		if kind == "Pylon" and not Pylon.room_ok(cell):
			if fresh:
				_notify("Опоре нужно место: клетка и ещё две над ней — пустые", Color(1.0, 0.6, 0.5))
			return
		if (kind == "Scoreboard" and not Scoreboard.room_ok(cell)) or (kind == "SkiRental" and not SkiRental.room_ok(cell)):
			if fresh:
				_notify("Тут тесно: нужна клетка и пустое место над ней", Color(1.0, 0.6, 0.5))
			return
		if kind == "Goal" and not ToyGoal.room_ok(cell):
			if fresh:
				_notify("Воротам нужно место: клетка и ещё две над ней — пустые", Color(1.0, 0.6, 0.5))
			return
		if kind == "Hoop" and not ToyHoop.room_ok(cell):
			if fresh:
				_notify("Кольцу нужно место: клетка и три над ней — пустые, и сбоку наверху свободно", Color(1.0, 0.6, 0.5))
			return
		if kind == "Statue" and not CatStatue.room_ok(cell):
			if fresh:
				_notify("Памятнику нужно место: клетка и ещё три над ней — пустые", Color(1.0, 0.6, 0.5))
			return
		if kind == "SkiRental" and SkiRental.limit_denial() != "":
			if fresh:
				_notify(SkiRental.limit_denial(), Color(1.0, 0.6, 0.5), IDs.I.SKI_RENTAL)
			return
		# Росток света сажают, как семечко: на траву или землю.
		if kind == "LightBud" and LightBud.soil_denial(cell) != "":
			if fresh:
				_notify(LightBud.soil_denial(cell), Color(1.0, 0.75, 0.55), IDs.I.LIGHT_BUD)
			return
		# Заряд (ADR-035): где взрывать нельзя, там его и не ставят — причина словами.
		if kind == "Dynamite" or kind == "AtomBomb":
			var no_blast: String = Blast.refusal_pack(cell,
					Blast.bomb_radius() if kind == "AtomBomb" else Balance.DYNAMITE_RADIUS, WormPets.uid_of(self))
			if no_blast != "":
				if fresh:
					_notify(no_blast, Blast.NOTE_COLOR, stack.id)
				return
		if MachineBase.place_machine(kind, cell):
			# Контакт и отклик: постройка садится на место, из-под неё — крошка грунта.
			(World.machines[cell] as MachineBase).seat()
			var ground: int = World.get_tile(cell.x, cell.y + 1)
			if ground != IDs.T.AIR:
				_fx(NetCodec.Fx.CHIP_TILE, World.cell_to_world(cell), ground)
			_stamp_placed(kind, cell)
			PlayDiary.act(self, "build", stack.id)
			Game.day_placed += 1
			note_team_play()
			_reach_for(cell)
			_spend_hand()
			_sfx_here("place_machine", -8.0)
			if kind == "Pylon":
				_pylon_placed(cell)
			elif kind == "LightBud":
				_notify("Посажено! Направь на росток луч: какого цвета луч — такого будет цветок.",
						Color(0.7, 1.0, 0.7), IDs.I.LIGHT_BUD)
			elif kind == "Dynamite" or kind == "AtomBomb":
				# Заряд ставят дальше, чем достаёт E (E_MACHINE): тогда сначала подойти. Иначе E
				# срабатывала на соседней вещи — на плейтесте собрала яйца из гнезда, а фитиль не
				# загорелся.
				var charge: Node2D = World.machines[cell] as Node2D
				# Редактор карты: ни E, ни «отбеги» тут нет — щелчок, и взрыв отменяется.
				if editing and UI.touch_on:
					_notify("Заряд стоит. Тапни по нему — загорится фитиль. Взрыв можно отменить.", Dynamite.NOTE_LIT,
							MachineBase.machine_item_id(kind))
				elif editing:
					_notify("Заряд стоит. Кликни по нему — загорится фитиль. Взрыв можно отменить: Ctrl+Z.", Dynamite.NOTE_LIT,
							MachineBase.machine_item_id(kind))
				elif charge.global_position.distance_to(global_position) < E_MACHINE:
					_notify("Заряд стоит: E — поджечь фитиль, потом отбеги.", Dynamite.NOTE_LIT,
							MachineBase.machine_item_id(kind))
				else:
					_notify("Заряд стоит: подойди к нему — E подожжёт фитиль, потом отбеги.", Dynamite.NOTE_LIT,
							MachineBase.machine_item_id(kind))
		elif DB.is_liquid(World.get_tile_v(cell)):
			_notify("В воде и в лаве постройка не стоит: нужна сухая клетка.", Color(1.0, 0.6, 0.5))
		else:
			_notify("Сюда нельзя поставить.", Color(1.0, 0.6, 0.5))


## Поставил вещь из лапы — она потрачена. В мастерской (ADR-011) вещи не кончаются: стопка
## остаётся как была, блок за блоком можно класть без похода в каталог.
func _spend_hand() -> void:
	if not Game.creative:
		inv.remove_at(inv.selected, 1)


## Опора поставлена: трос в рюкзаке — канат сам натягивается к ближайшей опоре.
func _pylon_placed(c: Vector2i) -> void:
	var cw: Cableway = World.cableway
	if cw == null:
		return
	var best: Dictionary = cw.best_link(c)
	if not best.has("to"):
		var why: String = String(best.get("why", ""))
		if why != "":
			_notify(why, Color(1.0, 0.75, 0.55))
		else:
			_notify(Tr.pack("Опора стоит. Поставь вторую не дальше %d клеток — и натяни между ними трос", [int(Balance.CABLE_RANGE)]),
					Color(0.8, 0.92, 1.0), IDs.I.CABLE)
		return
	if inv.count_of(IDs.I.CABLE) <= 0:
		_notify("Опора рядом есть! Нужен трос (медный и железный слитки) — с ним E по опоре натянет канат",
				Color(0.8, 0.92, 1.0), IDs.I.CABLE)
		return
	var to: Vector2i = best["to"]
	cw.link(c, to)
	inv.remove_id(IDs.I.CABLE, 1)
	var tiles: int = roundi(Cableway.station(c).distance_to(Cableway.station(to)) / float(World.TILE))
	_notify(Tr.pack("Канат натянут сам: %s (трос из рюкзака)", [Graves.cells_word(tiles)]), Color(0.8, 0.92, 1.0), IDs.I.CABLE)


## Повесить гондолу на канат опоры у курсора (клетка опоры или её мачта).
func _hang_gondola(cell: Vector2i) -> void:
	var best: Vector2i = Vector2i(-1, -1)
	var best_d: float = INF
	var aim: Vector2 = World.cell_to_world(cell)
	for dy in range(-1, Pylon.MAST_CELLS + 1):
		for dx in range(-1, 2):
			var c: Vector2i = cell + Vector2i(dx, dy)
			var m = World.machines.get(c)
			if m == null or not (m is Pylon):
				continue
			var d: float = World.cell_to_world(c).distance_to(aim)
			if d < best_d:
				best_d = d
				best = c
	if best.x < 0:
		_notify("Гондолу вешают у опоры с канатом: наведи на опору", Color(1.0, 0.75, 0.55), IDs.I.PYLON)
		return
	if World.cell_to_world(best).distance_to(global_position) > REACH + float(World.TILE):
		_notify(DENY_FAR, Color(1.0, 0.6, 0.5))
		return
	var why: String = World.cableway.add_cabin(best)
	if why != "":
		_notify(why, Color(1.0, 0.75, 0.55))
		return
	_spend_hand()
	_sfx_here("place_machine", -8.0, 1.2)
	# У линии уже стоит ящик заказа — гондола будет возить в него груз: говорим об этом сразу.
	if World.cableway.line_has_orders(best):
		_notify(NOTE_GONDOLA_CARGO, Color(0.8, 0.92, 1.0), IDs.I.GONDOLA)
	else:
		_notify("Гондола на канате! E у кабинки — сесть и поехать", Color(0.8, 0.92, 1.0), IDs.I.GONDOLA)


## Ведро (свой пруд, docs/workers.md § 4). Пустое черпает клетку воды (ровно FLUID_MAX порций:
## из клетки под курсором и соседних по воде), полное — выливает её; ведро с рыбкой выпускает
## малька в пруд, а где пруда нет — рыбка уходит в кошелёк. Воду считает хост.
func _use_bucket(cell: Vector2i, id: int) -> void:
	if inv.selected_stack().id != id:
		return   # ведро должно быть в лапе: воду и рыбку из ничего не делаем
	if World.cell_to_world(cell).distance_to(global_position) > REACH + float(World.TILE) * 0.5:
		_notify(DENY_FAR, Color(1.0, 0.6, 0.5))
		return
	if id == IDs.I.BUCKET:
		if World.get_tile_v(cell) == IDs.T.LAVA:
			# Лаву попробуют зачерпнуть — заодно скажем, что с ней делает вода (#1035).
			_notify("Лаву ведром не зачерпнуть: горячо! Её остужает вода — вылей на лаву полное ведро.",
					Color(1.0, 0.75, 0.55), IDs.I.BUCKET)
			return
		if World.get_tile_v(cell) != IDs.T.WATER:
			_notify("Ведром черпают воду: наведи на воду.", Color(1.0, 0.75, 0.55), IDs.I.BUCKET)
			return
		if _protected_pond(cell):
			return
		if World.scoop_fluid(cell, World.FLUID_MAX) <= 0:
			_notify("Воды тут на донышке — ведро не набрать.", Color(1.0, 0.75, 0.55), IDs.I.BUCKET)
			return
		_swap_bucket(IDs.I.BUCKET_WATER)
		_sfx_here("pickup", -10.0, 0.8)
		if not has_meta("bucket_taught"):
			set_meta("bucket_taught", true)
			_notify("Ведро полное! Вылей воду в яму: шесть клеток воды — уже пруд, в нём можно разводить рыбу.",
					Color(0.75, 0.95, 1.0), IDs.I.BUCKET_WATER)
		return
	if id == IDs.I.BUCKET_WATER and _can_rinse_splash(cell) and BirdSplash.rinse(cell):
		_swap_bucket(IDs.I.BUCKET)
		_sfx_here("place", -10.0, 0.85)
		_notify("Вода смыла плюх!", Color(0.75, 0.95, 1.0), IDs.I.BUCKET)
		return
	var target: Vector2i = _pour_cell(cell)
	if id == IDs.I.BUCKET_WATER:
		if target.x < 0:
			_notify("Сюда воду не вылить: клетка занята.", Color(1.0, 0.6, 0.5))
			return
		# Лава отвечает на воду сразу, поэтому смотрим, куда льём, до того как вылили.
		var onto_lava: bool = _pour_hits_lava(target)
		World.pour_fluid(target, World.FLUID_MAX)
		_swap_bucket(IDs.I.BUCKET)
		_sfx_here("place", -10.0, 0.7)
		# Первый раз на лаву: что случилось и почему воды больше нет (#1035).
		if onto_lava and not has_meta("quench_taught"):
			set_meta("quench_taught", true)
			var n: int = World.FLUID_MAX / Balance.LAVA_QUENCH_WATER
			_notify(Tr.pack("Пш-ш! Вода остужает лаву в камень и уходит паром: ведра хватает на {n} {cells}.",
					{"n": n, "cells": Tr.plural(n, ["клетку", "клетки", "клеток"])}), Color(0.75, 0.95, 1.0), IDs.I.BUCKET_WATER)
		return
	# Ведро с рыбкой: в пруд — малёк, мимо пруда — рыбка в кошелёк.
	var wc: Vector2i = _water_near(cell)
	var body: Dictionary = Fishery.body_at(wc) if wc.x >= 0 else {}
	if not body.is_empty() and int(body["cap"]) > 0:
		var lifeless: bool = float(body["fish"]) <= 0.0
		if Fishery.add(body, 1) <= 0:
			_notify(Tr.pack("В этом водоёме рыбе уже тесно: %s.", [Fishery.stock_word(Fishery.count(body), int(body["cap"]))]),
					Color(1.0, 0.75, 0.55), IDs.I.BUCKET_FISH)
			return
		# Оживил пустой пруд — пруд твой. В сети он открыт ещё друзьям хозяйства.
		if lifeless:
			Fishery.claim(body, WormPets.uid_of(self))
		if target.x >= 0:
			World.pour_fluid(target, World.FLUID_MAX)
		_swap_bucket(IDs.I.BUCKET)
		_sfx_here("pickup", -8.0, 1.5)
		# Ведро с мальком долило и воды: пруд подрос, считаем его заново.
		var grown: Dictionary = Fishery.body_at(wc)
		if not grown.is_empty():
			body = grown
		var stock: String = Fishery.stock_word(Fishery.count(body), int(body["cap"]))
		var short: int = Fishery.buckets_short(int(body["cap"])) if int(body["wild"]) < 0 else 0
		if short > 0 and Fishery.count(body) >= int(Balance.FISH_MIN):
			# Пруд ожил, но мелок: рыбак съест весь улов. Говорим сразу, пока ведро в лапах.
			_notify(Tr.pack("Рыбка выпущена: %s. Пруд ожил, но для рыбака мал: долей воды, вёдер — %d.", [stock, short]),
					Color(0.75, 1.0, 0.7), IDs.I.BUCKET_FISH)
		else:
			_notify(Tr.pack("Рыбка выпущена: %s. Двух хватит, чтобы пруд ожил.", [stock]), Color(0.75, 1.0, 0.7), IDs.I.BUCKET_FISH)
		return
	if target.x < 0:
		_notify("Сюда воду не вылить: клетка занята.", Color(1.0, 0.6, 0.5))
		return
	World.pour_fluid(target, World.FLUID_MAX)
	_swap_bucket(IDs.I.BUCKET)
	Game.give_fish(self, 1, "", 0, "bucket")
	_notify(Tr.pack("Пруда тут нет: рыбке нужно хотя бы %d клеток воды. Рыбка — в кошелёк.", [Balance.POND_MIN_CELLS]),
			Color(1.0, 0.85, 0.6), IDs.I.BUCKET_FISH)


## Ведро в лапе сменилось: одно — из выбранной ячейки, новое — в рюкзак (не влезло — под лапы).
func _swap_bucket(to: int) -> void:
	inv.remove_at(inv.selected, 1)
	var left: int = inv.add(to, 1)
	if left > 0:
		ItemEntity.drop(to, left, global_position)


## Навёл ведром в глубину лавы — вода льётся на её верх, если он не выше стольких клеток.
const POUR_LAVA_UP: int = 8


## Куда выльется вода: сама клетка, если в ней есть место, иначе первая свободная над ней
## (над полным прудом — клетка воздуха). Навёл на лаву — вода льётся на неё сверху: первая
## свободная клетка над лавой (#1035). (−1, −1) — некуда.
func _pour_cell(cell: Vector2i) -> Vector2i:
	var from: Vector2i = cell
	for k in POUR_LAVA_UP:
		if World.get_tile_v(from) != IDs.T.LAVA:
			break
		from.y -= 1
	for k in 4:
		var c: Vector2i = from + Vector2i(0, -k)
		if not World.in_bounds(c.x, c.y) or World.machines.has(c):
			break
		var t: int = World.get_tile_v(c)
		if t != IDs.T.AIR and t != IDs.T.WATER:
			break
		if World.fluid_level(c) < World.FLUID_MAX:
			return c
	return Vector2i(-1, -1)


## Вода, вылитая в клетку c, попадёт на лаву: падает до опоры, и лава — под ней или сбоку.
func _pour_hits_lava(c: Vector2i) -> bool:
	var at: Vector2i = c
	for k in 12:
		var below: int = World.get_tile(at.x, at.y + 1)
		if below == IDs.T.LAVA:
			return true
		if below != IDs.T.AIR and below != IDs.T.WATER:
			break
		at.y += 1
	return World.get_tile(at.x - 1, at.y) == IDs.T.LAVA or World.get_tile(at.x + 1, at.y) == IDs.T.LAVA


## Вода в клетке или вплотную к ней (под ней и по бокам): в какой водоём выпускают рыбку.
func _water_near(cell: Vector2i) -> Vector2i:
	for d in [Vector2i.ZERO, Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 2), Vector2i(-1, 1), Vector2i(1, 1)]:
		if World.get_tile_v(cell + d) == IDs.T.WATER:
			return cell + d
	return Vector2i(-1, -1)


## Ведро достаёт до клетки: пустое ведро и пустая склянка — до воды, полное ведро — до клетки,
## куда можно вылить.
func can_bucket_at(cell: Vector2i) -> bool:
	if not World.in_bounds(cell.x, cell.y) or World.cell_to_world(cell).distance_to(global_position) > REACH + float(World.TILE) * 0.5:
		return false
	if inv.selected_stack().id == IDs.I.BUCKET or inv.selected_stack().id == IDs.I.FLASK:
		return World.get_tile_v(cell) == IDs.T.WATER
	return (inv.selected_stack().id == IDs.I.BUCKET_WATER and _can_rinse_splash(cell)) or _pour_cell(cell).x >= 0


func _can_rinse_splash(cell: Vector2i) -> bool:
	if not BirdSplash.can_rinse(cell):
		return false
	var wall: Vector2i = World.first_solid_on_ray(global_position, World.cell_to_world(cell), false)
	return wall.x < 0 or wall == cell


## Шейпер достаёт до клетки и она из снега (формы — DB.shape_next).
func can_shape_at(cell: Vector2i) -> bool:
	if not World.in_bounds(cell.x, cell.y) or World.machines.has(cell):
		return false
	if World.cell_to_world(cell).distance_to(global_position) > REACH:
		return false
	return DB.shape_next(World.get_tile_v(cell)) >= 0


## Шейпер: снежный блок → горка ◢ → горка ◣ → полублок → снова блок. Форма, в которой
## застрял бы герой (блок на его месте), не ставится.
func _shape_snow(cell: Vector2i) -> void:
	if World.cell_to_world(cell).distance_to(global_position) > REACH:
		_notify(DENY_FAR, Color(1.0, 0.6, 0.5))
		return
	var tid: int = World.get_tile_v(cell)
	var next: int = DB.shape_next(tid)
	if next < 0 or World.machines.has(cell) or World.is_protected(cell):
		_notify("Шейпер лепит только снег: снежный блок, горку, полублок (снег копают в краю «Снег»)",
				Color(1.0, 0.75, 0.55), IDs.I.SNOW)
		return
	World.set_tile(cell.x, cell.y, next)
	if World.rect_solid_hero(Rect2(global_position - body * 0.5, body)):
		World.set_tile(cell.x, cell.y, tid)
		_notify(DENY_HERO, Color(1.0, 0.6, 0.5))
		return
	_sfx_here("place", -12.0, 1.5)
	_fx(NetCodec.Fx.CHIP_TILE, World.cell_to_world(cell), next)


## Рубка растения ЛКМ: держишь — копится, дорубил — Game.chop_plant (на хосте).
var _chop_t: float = 0.0
var _chop_i: int = -1
## Это нажатие ЛКМ уже копает или рубит: до отпускания оно не обижает спокойного Мура.
var _press_works: bool = false
## Сколько раз этот герой дорубил растение за игру: карточка учит рубить, пока это 0 (#1475).
## Пишется в сохранение героя (#1503).
var trees_chopped: int = 0


## Растение под курсором, до которого достаёт лапа: его и рубим.
func _plant_aimed(mouse: Vector2) -> Plant:
	var pl: Plant = World.plant_at(mouse)
	if pl == null or pl.global_position.distance_to(global_position) > CHOP_REACH:
		return null
	return pl


func _chop_plant(mouse: Vector2, dt: float) -> bool:
	var pl: Plant = _plant_aimed(mouse)
	if pl == null:
		_chop_t = 0.0
		return false
	if _chop_i != pl.index:
		_chop_i = pl.index
		_chop_t = 0.0
	_chop_t += dt
	noise = maxf(noise, 30.0)
	var chop_need: float = float(Plant.info(pl.kind).get("chop", 1.0))
	if Game.creative:
		chop_need = minf(chop_need, Balance.CREATIVE_CHOP)   # мастерская: рубим мигом
	mining_progress = clampf(_chop_t / chop_need, 0.0, 0.99)
	if fmod(_chop_t, 0.3) < dt:
		_sfx_here("mine", -12.0, randf_range(0.7, 0.9))
		pl.shake()
	if _chop_t >= chop_need:
		_chop_t = 0.0
		mining_progress = 0.0
		trees_chopped += 1
		PlayDiary.act(self, "chop", pl.plant_name())
		var line: String = Game.chop_plant(self, pl.index)
		if line != "":
			_notify(line, Color(0.85, 1.0, 0.75))
	return true


## Звёздочка ниндзя в лапах (docs/cats.md, хотелка детей): подобранную звёздочку бросают
## сами — ПКМ со звёздочкой в лапе, на телефоне — тап в режиме «строить». Считает тот, кто
## считает героя: одиночная игра и хост (героя клиента — по его прокси и пакету ввода).
var _throw_cd: float = 0.0
## Сколько звёздочек бросил этот герой (сценарии, сводка).
var stars_thrown: int = 0


## В лапе то, что бросают (место предмета "throw:").
func throws_in_hand() -> bool:
	var st: ItemStack = inv.selected_stack()
	return not st.is_empty() and DB.item_place(st.id).begins_with("throw:")


## Бросить звёздочку из лапы в сторону точки mouse. Летит прямо, пока не попадёт во врага
## или не воткнётся (Shuriken.thrown_by); не чаще раза в Balance.STAR_THROW_CD.
func _throw_star(mouse: Vector2) -> void:
	if _throw_cd > 0.0:
		return
	var hand: Vector2 = global_position + Vector2(0.0, -4.0)
	var dir: Vector2 = mouse - hand
	if not mouse.is_finite() or dir.length() < 2.0:
		dir = Vector2(float(facing), 0.0)
	dir = dir.normalized()
	_throw_cd = Balance.STAR_THROW_CD
	inv.remove_at(inv.selected, 1)
	var star: Shuriken = Shuriken.thrown_by(self, hand, dir)
	World.add_world_node(star)
	star.global_position = hand
	stars_thrown += 1
	noise = maxf(noise, 20.0)
	_sfx_here("hit", -10.0, 2.6)


# --- Мячик (ToyBall, ADR-022): бросить, ударить лапой, забрать -------------------------
## Сколько мячиков бросил и сколько раз ударил по мячику лапой этот герой (сценарии).
var balls_thrown: int = 0
var balls_kicked: int = 0


## Бросить мячик из лапы в сторону точки mouse: дальше он скачет сам (ToyBall.thrown_by).
func _throw_ball(mouse: Vector2) -> void:
	if _throw_cd > 0.0:
		return
	var hand: Vector2 = global_position + Vector2(0.0, -6.0)
	var dir: Vector2 = mouse - hand
	var aimed: bool = mouse.is_finite() and dir.length() >= 2.0
	if not aimed:
		dir = Vector2(float(facing), 0.0)
	_throw_cd = Balance.STAR_THROW_CD
	# Баскетбольный мяч (ADR-022, этап 7): летит дугой туда, куда показали, — в кольцо падает сверху.
	var basket: bool = inv.selected_stack().id == IDs.I.BASKETBALL
	inv.remove_at(inv.selected, 1)
	var ball: ToyBall = ToyBall.thrown_by(self, hand, dir)
	if basket:
		ball.basket = true
		ball.paint = 0
		var target: Vector2 = mouse if aimed else hand + Vector2(float(facing) * 96.0, -32.0)
		# Показали рядом с кольцом — бросок доводится в его середину (#1577): палец на телефоне в окно
		# попадания не укладывается. Считает хост, поэтому правило одно для всех устройств.
		var hoop: ToyHoop = ToyHoop.aimed_at(get_tree(), target, Balance.BASKET_AIM) if aimed else null
		if hoop != null:
			target = hoop.ring_center()
		ball.vel = ToyBall.aimed(hand, target)
	# Кто бросил, тот и «коснулся последним»: ворота и кольцо назовут его, если мяч долетит сам.
	ball.last_toucher = self
	World.add_world_node(ball)
	ball.global_position = hand
	balls_thrown += 1
	_sfx_here("place", -10.0, 1.6)


# --- Склянка воды (#1058): набрать у воды, бросить на лаву ------------------------------
## Сколько склянок бросил этот герой (сценарии).
var flasks_thrown: int = 0


## Бросить склянку воды из лапы в точку mouse (туда, куда показали): летит дугой и разбивается о
## первое, что встретит (WaterFlask.lob); не чаще раза в Balance.STAR_THROW_CD.
func _throw_flask(mouse: Vector2) -> void:
	if _throw_cd > 0.0:
		return
	var hand: Vector2 = global_position + Vector2(0.0, -6.0)
	var to: Vector2 = mouse
	if not mouse.is_finite() or (mouse - hand).length() < 2.0:
		to = hand + Vector2(float(facing) * 64.0, 0.0)
	_throw_cd = Balance.STAR_THROW_CD
	var held: int = inv.selected_stack().id
	inv.remove_at(inv.selected, 1)
	var flask: WaterFlask = WaterFlask.thrown_by(self, hand, to)
	flask.potion = Brew.flask_potion(held)   # склянка зелья для розыгрыша (ADR-029 § 19)
	World.add_world_node(flask)
	flask.global_position = hand
	flasks_thrown += 1
	_sfx_here("place", -10.0, 1.9)


## Пустая склянка в лапе, наведена на воду: набрать Balance.FLASK_WATER порций — одна склянка
## воды вместо одной пустой. Воду считает хост; первый раз — подсказка, на что она.
func _fill_flask(cell: Vector2i) -> void:
	if inv.selected_stack().id != IDs.I.FLASK:
		return
	if World.cell_to_world(cell).distance_to(global_position) > REACH + float(World.TILE) * 0.5:
		_notify(DENY_FAR, Color(1.0, 0.6, 0.5))
		return
	if World.get_tile_v(cell) == IDs.T.LAVA:
		_notify("Лаву в склянку не набрать: горячо! Набери воды — и брось склянку на лаву.", Color(1.0, 0.75, 0.55), IDs.I.FLASK)
		return
	if World.get_tile_v(cell) != IDs.T.WATER:
		_notify("Склянку наполняют водой: наведи на воду.", Color(1.0, 0.75, 0.55), IDs.I.FLASK)
		return
	if _protected_pond(cell):
		return
	if World.scoop_fluid(cell, Balance.FLASK_WATER) <= 0:
		_notify("Воды тут на донышке — склянку не набрать.", Color(1.0, 0.75, 0.55), IDs.I.FLASK)
		return
	_swap_bucket(IDs.I.FLASK_WATER)
	_sfx_here("pickup", -10.0, 1.3)
	if not has_meta("flask_taught"):
		set_meta("flask_taught", true)
		var n: int = Balance.FLASK_WATER / Balance.LAVA_QUENCH_WATER
		_notify(Tr.pack("Склянка воды! Брось её на лаву издалека — {n} {cells} застынут камнем.",
				{"n": n, "cells": Tr.plural(n, ["клетка", "клетки", "клеток"])}), Color(0.75, 0.95, 1.0), IDs.I.FLASK_WATER)


## Мячик, по которому придётся взмах: под курсором и не дальше лапы. Герою клиента — с
## запасом на пинг: курсор стоит там, где мячик был долю секунды назад.
func _ball_aimed(mouse: Vector2) -> ToyBall:
	var aim: float = Balance.BALL_KICK_AIM * (1.6 if net_role == NetRole.PROXY else 1.0)
	var ball: ToyBall = ToyBall.near(get_tree(), mouse, aim)
	if ball == null or ball.global_position.distance_to(global_position) > REACH:
		return null
	return ball


## Взмах лапой по мячику: летит от котика в сторону курсора.
func _kick_ball(ball: ToyBall, mouse: Vector2) -> void:
	slash_cd = 0.3
	balls_kicked += 1
	var dir: Vector2 = mouse - global_position
	# Курсор на самом котике — бьём туда, куда он смотрит.
	if dir.length() < 6.0:
		dir = Vector2(float(facing), -0.3)
	ball.kick(self, dir)
	_make_slash_fx(ball.global_position)


## Съесть плод из руки: здоровье вверх (не выше полного).
func _eat(id: int, food: float) -> void:
	# Плоды чуть-чуть бодрят (Balance.FATIGUE_FOOD): уставший котик ест и с полным здоровьем.
	var perk: float = minf(float(Balance.FATIGUE_FOOD.get(id, 0.0)), fatigue)
	if hp >= max_hp() and perk < 1.0:
		_notify("Котик сыт — здоровье полное", Color(0.9, 0.9, 0.8))
		return
	# «Сытый животик» (Perks): еда лечит сильнее.
	var heal: float = minf(max_hp(), hp + food * Perks.food_k(perks)) - hp
	hp += heal
	fatigue -= perk
	inv.remove_at(inv.selected, 1)
	PlayDiary.act(self, "eat", id)
	_sfx_here("pickup", -6.0, 1.5)
	var parts: Array = []
	if heal >= 1.0:
		parts.append(Tr.pack("+%d здоровья", [int(heal)]))
	if perk >= 1.0:
		parts.append(Tr.pack("−%d усталости", [int(perk)]))
	_notify(Tr.pack("Ням! %s: %s", [Tr.word(DB.item_name(id)), Tr.join(parts)]), Color(1.0, 0.8, 0.75))


## Обшивка — фон клетки. На стене и на воздухе лежит одинаково: луч её не видит.
func _place_sheath(cell: Vector2i, stack: ItemStack) -> void:
	if World.sheath_at(cell) != World.SHEATH_NONE:
		_notify(DENY_BUSY, Color(1.0, 0.6, 0.5))
		return
	# Код фона — в предмете: «sheath:1» — обшивка, «sheath:2» — дощатая стенка.
	var code: int = maxi(World.SHEATH_BACK, int(DB.item_place(stack.id).substr(7)))
	if not World.set_sheath(cell, code):
		_notify(DENY_FAR, Color(1.0, 0.6, 0.5))
		return
	PlayDiary.act(self, "place", stack.id)
	Game.day_placed += 1
	note_team_play()
	_reach_for(cell)
	_spend_hand()
	_sfx_here("place", -12.0, 1.2)


## Сюда можно поставить блок или машину: клетка свободна (и машины в ней нет), герой
## не мешает. Сенсорный прицел (TouchControls, #149) выбирает по ней клетку постройки.
func can_place_at(cell: Vector2i) -> bool:
	return place_denial(cell) == ""


# ------------------------------------------------- ЦЕЛЬ E (#116)
## Раньше E перебирала объекты жёстким порядком «терминал → … → сундук», и
## терминал руины без питания в ~37 px от тайника забирал E: сундук рядом с
## терминалом было не открыть. Теперь цель одна, её выбирает interact_target(),
## и по ней же HUD рисует подсказку и рамку интерактива (V6): рамка всегда на
## том объекте, который сработает по E.

## Радиусы E — от героя до центра объекта, px.
const E_TERMINAL: float = 42.0
const E_BEACON: float = 56.0
const E_MACHINE: float = 40.0      ## горелка, сундук, маяк рядом
const E_STATION: float = 44.0      ## загрузка предмета в станок и ремонт хламом

## Виды цели E (поле "kind" у interact_target()).
const ET_TERMINAL: String = "terminal"          ## терминал: держать E — чертёж и глава
const ET_BEACON: String = "beacon"              ## релей-ядро: держать E
const ET_BURNER: String = "burner"              ## топливо в руке — топка, пустая — рубильник
const ET_ACCUMULATOR: String = "accumulator"    ## рубильник накопителя: копить / отдавать
const ET_CHEST: String = "chest"                ## сундук и тайники руин / небесный тайник
const ET_REPAIR: String = "repair"              ## хлам в руке, машина повреждена
const ET_LOAD: String = "load"                  ## предмет в руке подходит станку
const ET_DISMANTLE: String = "dismantle"        ## разбор постройки (удержание E)
const ET_SIREN: String = "siren"                ## сирена: E при полном заряде гонит рой
const ET_LENS: String = "lens"                  ## линза в руке у маяка — вставить
const ET_GIFT: String = "gift"                  ## цветок в лапе у раздатчика — подарочный режим (Ф3)
const ET_PHAROS: String = "pharos"              ## жёлтый маяк: E гасит и зажигает прожектор
const ET_SPORE_BED: String = "spore_bed"        ## грядка: E забирает волокно с лотка
const ET_PRESS: String = "press"
const ET_DOOR: String = "door"                  ## дверь: E открывает и закрывает (#312)
const ET_CAT: String = "cat"                    ## житель Мурграда: E — поговорить, сдать задание
const ET_GIANT: String = "giant"                ## Большой Мур: E — погладить, сердитого — угостить фруктом; у построек — после них
const E_GIANT: float = 44.0
const ET_PLANT: String = "plant"                ## яблоня, сакура, куст: E — потрясти, сорвать
const ET_STORAGE: String = "storage"            ## доска склада: E — окно склада (груз котолёта)
const ET_BED: String = "bed"                    ## лежанка: E — поспать
const ET_FOUNTAIN: String = "fountain"          ## фонтан желаний: E — попить, с цветком — желание
const ET_GRAVE: String = "grave"                ## могилка героя: E — надпись, с цветком — положить цветок
const ET_LOGIC: String = "logic"                ## логика на лучах: рычаг, кнопка, заслонка, стекло, огонёк
const ET_SCHEME: String = "scheme"              ## датчик и огонёк на дворе Снежка: E — подсмотреть схему в тетради (решает свой герой)
const ET_GONDOLA: String = "gondola"            ## гондола канатки: E — сесть или выйти (решает свой герой)
const ET_RENTAL: String = "rental"              ## прокат курорта: E — взять за рыбок (платит свой герой)
const ET_NEURON: String = "neuron"              ## нейрон: E — окно весов и уроков (решает свой герой)
const ET_CONSOLE: String = "console"            ## пульт заводного котика: E — окно ленты (решает свой герой)
const ET_PAIL: String = "pail"                  ## копилка: E — положить рыбки (платит свой герой)
const ET_STATUE: String = "statue"              ## памятник: E — отлить за рыбки или потереть нос
const ET_HEIST: String = "heist"                ## копилка соседа ночью вражды: E — снять рыбку, пока замок погас (FairHeist)
const ET_BALL: String = "ball"                  ## мячик: E — забрать в рюкзак (ADR-022)
const ET_WORKPLACE: String = "workplace"        ## корзина, тележка, верстак: E — погладить работника, узнать, чем занят; у своего верстака и тележки — окно образца (SamplePanel)
const ET_STALL: String = "stall"                ## прилавок: E — отдать покупателю товар из рюкзака, узнать прогноз
const ET_WORM: String = "worm"                  ## дикий червь рядом, лакомство в лапе: E — угостить (docs/worms.md)
const ET_ENTRY: String = "entry"                ## дверь домика Мурграда, дверца котолёта: E — войти (ПКМ и тап — Player.use_target)
const ET_BELL: String = "bell"                  ## колокольчик двора у Большого дерева: E — позвонить (ADR-012, Д3б)
const ET_STAR_ECHO: String = "star_echo"
## Жителя слышно ближе стольких px (герой подошёл вплотную или почти).
const E_TALK: float = 46.0

## Сколько секунд держать E над постройкой, чтобы разобрать её (DISMANTLE).
const DISMANTLE_HOLD: float = 0.9

## Клетка цели, по которой копится task_progress: сменилась цель — отсчёт заново.
var _task_cell: Vector2i = Vector2i(-1, -1)


## Цель E: {"kind": ET_*, "cell": Vector2i, "node": машина или null, "pos": Vector2}.
## Пустой словарь — E сейчас некуда.
## Правило: объект под курсором, если герой до него дотягивается (радиус E
## объекта); иначе — ближайший к герою. Большой Мур — после построек и дверей: у того,
## что построил игрок, есть дело, а Мур пришёл посидеть (см. ниже). Раньше всех — колокольчик
## двора, когда у него ждёт история.
## pointed — на вещь только что показали щелчком или тапом, а не просто стоит курсор.
func interact_target(pointed: bool = using()) -> Dictionary:
	if not is_inside_tree():
		return {}   # сессия кончилась, сцена уходит, а HUD ещё дорисовывает кадр
	var pos: Vector2 = global_position
	if house != null:
		return _house_cat_target(pos)
	if Game.first_flight():
		var post: Dictionary = Game.mission.target_at(pos)
		if not post.is_empty(): return post
	var gondola: Dictionary = _cabin_target(pos)
	if not gondola.is_empty():
		return gondola
	# Снизу стучат и ждут ответа, или под колокольчиком двора подарок (Knock.wants_bell): E у него — ему.
	# Сундук вплотную к столбику забирал E, и первый шаг истории было не сделать. Курсор, который просто
	# стоит на сундуке, слабее, а щелчок по сундуку — сильнее: как у карточки «Садись в котолёт» (rocket_entry).
	var bell: Dictionary = _bell_target(pos)
	var called: bool = not bell.is_empty() and Game.knock.wants_bell() and not _core_nearer(bell["pos"], pos)
	if called and not pointed:
		return bell
	var aimed: Dictionary = _target_at(building_cell, pos)
	if not aimed.is_empty():
		return aimed
	# Дверь под курсором — тоже «объект под курсором»: сундук или житель по соседству её не
	# перебивают. Раньше E (а теперь и ПКМ, и тап) с курсором на двери открывала сундук рядом.
	var aimed_door: Dictionary = _door_at(building_cell, pos)
	if not aimed_door.is_empty():
		return aimed_door
	# Колокольчик под курсором.
	if not bell.is_empty() and building_cell == Vector2i(bell["cell"]):
		return bell
	# Нажатие на саму лапу или на поющую голову. Обычная E без прицела
	# уступает удочкам и другим постройкам на берегу.
	var paw: bool = is_instance_valid(Game.star_echo) and Game.star_echo.in_reach(pos)
	if paw:
		var at: Vector2 = Game.star_echo.global_position
		if Game.star_echo.hit(World.cell_to_world(building_cell)):
			return Game.star_echo.target()
		if is_instance_valid(World.water_life) and World.water_life.near(pos) >= 0:
			paw = false   # E у рыбки — поймать. Нажатие по самой лапе по-прежнему за ней.
	# Житель Мурграда рядом — поговорить (docs/cats.md). Кроме одного случая: карточка «Сейчас»
	# привела к растению у его дома, и плоды на нём есть.
	var npc: Dictionary = _village_target(pos)
	if not npc.is_empty():
		var wanted: Dictionary = _card_plant_target(pos, npc)
		return npc if wanted.is_empty() else wanted
	# Большой Мур рядом (docs/cats.md). Сразу E достаётся ему, только когда на него показали
	# курсором или пальцем — или он сердит, а в лапе фрукт: помириться важнее сундука.
	# Спокойный Мур, который пришёл и уселся у грядки, E у построек и дверей не отбирает:
	# его очередь ниже, после них. Раньше он стоял здесь всегда — у грядки с Муром E только
	# гладила его, и волокно с лотка было не забрать (#753).
	var giant: Dictionary = _giant_target(pos)
	if not giant.is_empty() and (_giant_aimed(giant["node"]) or _giant_feed(giant["node"])):
		return giant
	# Дикий червь рядом и лакомство в лапе — угостить (приручение, docs/worms.md).
	var worm: Dictionary = _worm_target(pos)
	if not worm.is_empty():
		return worm
	var best: Dictionary = {}
	var best_d: float = INF
	for t in World.terminals:
		var tt: Dictionary = _target_at(t, pos)
		if tt.is_empty():
			continue
		var td: float = Vector2(tt["pos"]).distance_to(pos)
		if td < best_d:
			best_d = td
			best = tt
	var bt: Dictionary = _target_at(Game.core_cell, pos)
	if not bt.is_empty() and Vector2(bt["pos"]).distance_to(pos) < best_d:
		best_d = Vector2(bt["pos"]).distance_to(pos)
		best = bt
	# Постройки — только клетки в радиусе E, а не все машины мира.
	var r: int = int(ceil(E_STATION / float(World.TILE))) + 1
	var pc: Vector2i = World.world_to_cell(pos)
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var c: Vector2i = pc + Vector2i(dx, dy)
			if not World.machines.has(c):
				continue
			var mt: Dictionary = _target_at(c, pos, false)
			if mt.is_empty():
				continue
			var md: float = Vector2(mt["pos"]).distance_to(pos)
			if md < best_d:
				best_d = md
				best = mt
	# Дверь — по тому же правилу «ближайшее к герою». Раньше она шла после всех построек в
	# радиусе E, и сундук за две клетки забирал E у двери вплотную: на телефоне кнопкой
	# «действие» её было не открыть (съёмка «Хозяйства», docs/video_farm_motion.md). Открытую
	# дверь, в проёме которой стоит котик, закрыть нельзя — в споре с постройкой она не
	# участвует, а без постройки рядом E на ней, как прежде, говорит «Пересекается с героем».
	var door: Dictionary = _door_target(pos)
	if not door.is_empty() and (best.is_empty()
			or (Vector2(door["pos"]).distance_to(pos) < best_d and not _door_blocked(door["cell"]))):
		best = door
		best_d = Vector2(door["pos"]).distance_to(pos)
	# Колокольчик двора — по тому же правилу. Раньше он шёл после всех построек, и сундук в двух клетках
	# от столбика забирал E у того, кто стоял под самим колокольчиком. Ядру он уступает, как и прежде: его
	# держат, чтобы подать сигнал.
	if not bell.is_empty() and (called or (not best.is_empty() and not best.get("node") is RainbowCore
			and Vector2(bell["pos"]).distance_to(pos) < best_d)):
		return bell
	if not best.is_empty():
		return best
	# Дела у построек и дверей нет — тогда Мур: погладить, а сердитого — услышать, чем угостить.
	if not giant.is_empty():
		return giant
	# Мячик рядом — забрать (ADR-022). Раньше дерева: мячик у дерева лежит не случайно.
	var ball: ToyBall = ToyBall.near(get_tree(), pos, Balance.BALL_PICK)
	if ball != null:
		return {"kind": ET_BALL, "cell": World.world_to_cell(ball.global_position), "node": ball,
				"pos": ball.global_position}
	if not bell.is_empty():
		return bell
	if paw:
		return Game.star_echo.target()
	# Яблоня, сакура, цветочный куст — потрясти или сорвать. После машин и дверей:
	# сирена или горелка рядом с деревом важнее (дерево растёт где попало).
	var pl: Plant = plant_for_e(pos)
	if pl != null:
		return {"kind": ET_PLANT, "cell": World.world_to_cell(pl.global_position), "node": pl,
				"pos": pl.global_position, "plant": int(pl.index)}
	# Могилка героя — прочитать надпись или положить цветок (Graves).
	var gi: int = World.grave_near(pos, Graves.REACH)
	if gi >= 0:
		var gn: Node2D = World.grave_node(gi)
		return {"kind": ET_GRAVE, "cell": World.world_to_cell(gn.global_position + Vector2(0.0, -8.0)), "node": gn,
				"pos": gn.global_position, "grave": gi}
	# Фонтан желаний Мурграда — попить или загадать желание с цветком.
	var fn = World.fountain_near(pos, VillageFountain.REACH)
	if fn != null:
		return {"kind": ET_FOUNTAIN, "cell": World.world_to_cell(fn.pool_center()), "node": fn,
				"pos": fn.pool_center()}
	# Рядом нет ничего с особым действием E — разбор: ближайшая машина.
	return _dismantle_target(pos)


## Колокольчик двора (ADR-012, этап Д3б), до которого герой дотягивается ({} — он не рядом).
func _bell_target(pos: Vector2) -> Dictionary:
	var bell: YardBell = YardBell.near(pos)
	if bell == null:
		return {}
	return {"kind": ET_BELL, "cell": World.world_to_cell(bell.bell_center()), "node": bell, "pos": bell.bell_center()}


## Ядро, которому нужна E, ближе к герою, чем точка at: место ядра — в арке, рядом с колокольчиком.
func _core_nearer(at: Vector2, pos: Vector2) -> bool:
	var core: Dictionary = _target_at(Game.core_cell, pos)
	return not core.is_empty() and Vector2(core["pos"]).distance_to(pos) < at.distance_to(pos)


## Большой Мур, до которого герой дотягивается ({} — его рядом нет).
func _giant_target(pos: Vector2) -> Dictionary:
	for g in get_tree().get_nodes_in_group("giant_cat"):
		if is_instance_valid(g) and (g as Node2D).global_position.distance_to(pos) < E_GIANT:
			return {"kind": ET_GIANT, "cell": World.world_to_cell(g.global_position), "node": g,
					"pos": (g as Node2D).global_position}
	return {}


## Рамка «на Муре» от его середины, px: общая рамка «использовать» (USE_BOX) и всё его тело.
## Мур вдвое выше жителя: его ноги ниже общей рамки, и тап по ним проходил мимо.
func _giant_box(g: Node2D) -> Rect2:
	var body: Vector2 = g.get("size")
	return USE_BOX.merge(Rect2(-body * 0.5, body))


## На Мура показали: клетка под курсором или пальцем (building_cell) задевает его рамку.
## Клетка, а не точка: по клетке цель E считают и клавиша, и ПКМ с тапом (use_target).
func _giant_aimed(g: Node2D) -> bool:
	if building_cell.x < 0:
		return false
	return _giant_box(g).grow(float(World.TILE) * 0.5).has_point(World.cell_to_world(building_cell) - g.global_position)


## Сердитого Мура сейчас угостят: в лапе фрукт, который он любит (GiantCat.FOODS).
func _giant_feed(g: Node2D) -> bool:
	if not bool(g.call("angry")):
		return false
	var sel: ItemStack = inv.selected_stack()
	return not sel.is_empty() and GiantCat.FOODS.has(sel.id)


## Червь, которого можно угостить: лакомство в лапе, голова или колечко ближе PET_FEED_REACH.
func _worm_target(pos: Vector2) -> Dictionary:
	var sel: ItemStack = inv.selected_stack()
	if sel.is_empty() or not WormPets.is_bait(sel.id):
		return {}
	for w in get_tree().get_nodes_in_group("worm"):
		if not is_instance_valid(w) or not bool(w.get("alive")) or (int(w.get("flags")) & CatMob.F_FREED) != 0:
			continue
		for seg in (w as GiantWorm).segments():
			if seg.distance_to(pos) < Balance.PET_FEED_REACH:
				return {"kind": ET_WORM, "cell": World.world_to_cell((w as Node2D).global_position), "node": w,
						"pos": (w as Node2D).global_position}
	return {}


# --- Домики Мурграда (VillageHouse): мимо проходишь, у двери E — ты внутри, на
# отдельной карте домика (HouseInterior): свои стены, этажи, лесенка, вещи.
## Дом, в котором сейчас свой герой (null — снаружи).
var house: Node2D = null
## СЕТЬ: чужой герой в домике или в каюте котолёта. У прокси хоста — бит BIT_INSIDE пакета
## ввода, у марионетки клиента — PF2_INSIDE строки состояния; у своего героя — house.
var net_inside: bool = false
## СЕТЬ: дом (или котолёт), в который вошёл чужой герой (#1037). Запоминается в миг, когда
## пришло «в гостях» (net_set_inside), и держится, пока герой там: карты соседних домов Города
## котиков накрывают друг друга на две-шесть клеток, и по месту дом не угадать.
var net_house: Node2D = null
## Вошедший стоит у двери своего дома не дальше этого, px: у двери на улице (DOOR_REACH) или
## на пороге внутри. Двери соседних домов — не ближе четырёх клеток (64 px): ближе половины
## этого расстояния дверь одна.
const NET_ENTER_REACH: float = 30.0
## Чужого героя в гостях не рисуем: он на карте домика, а не на улице (_net_indoor_view).
var _indoor_hidden: bool = false
var _local_e_prev: bool = false
var _house_z: int = 0
## Лезем по лесенке внутри домика.
var _on_ladder: bool = false


## Герой в гостях — в домике Мурграда или в каюте котолёта. Карта домика лежит поверх мира,
## и герой ходит по ней в мировых координатах: без этого признака он для мира «на улице у
## домика». Тени шли к нему и били воздух (жалоба игроков, #949: «в доме котика могут
## атаковать, жизнь не меняется, а звук удара идёт»), с земли к нему летели предметы, а по
## сети товарищи видели, как он шагает по воздуху над улицей.
func indoors() -> bool:
	return house != null or net_inside


## Где герой стоит для мира: в гостях — у двери своего домика на улице, иначе — где стоит.
## Это место идёт в сохранение: под картой домика в мире бывают и воздух второго этажа, и
## стена соседнего дома — после загрузки герой оказывался в ней. Каюту котолёта паркует
## рейс (Voyage.park_at_door): там дверца летит вместе с котолётом.
func street_pos() -> Vector2:
	var h: Node2D = guest_house()
	if h is VillageHouse:
		return (h as VillageHouse).door_pos() + Vector2(0.0, 4.0)
	return global_position


## Домик или котолёт, в котором герой в гостях (null — он на улице). У своего героя — house;
## у чужого (прокси хоста, марионетка клиента) — дом, в который он вошёл или который назвал хост
## (net_house); не знаем — по месту: карта домика и каюты лежит у двери (HouseInterior.may_cover).
func guest_house() -> Node2D:
	if house != null and is_instance_valid(house):
		return house
	if not net_inside:
		return null
	if is_instance_valid(net_house):
		return net_house
	return _house_by_place(global_position)


## Дом, чья карта может накрывать точку at, — из подходящих тот, чья дверь ближе; нет такого —
## котолёт, если накрывает его каюта. Угадывание по месту: годится, пока рядом один дом.
func _house_by_place(at: Vector2) -> Node2D:
	var h: Node2D = World.house_around(at)
	if h == null and Game.voyage != null:
		var r = Game.voyage.rocket
		if r != null and is_instance_valid(r) and HouseInterior.may_cover(r.door_pos(), at):
			h = r
	return h


## СЕТЬ: чужой герой в гостях (inside) или на улице — по пакету, в котором он стоял в точке at.
## Хост называет дом в строке STATE (code, net_house_code): марионетке клиента — тот дом, если
## его карта может накрывать это место (#1044: клиент вошёл в мир, когда товарищ уже стоял в доме
## у стены соседа). Без номера (прокси хоста — по вводу клиента): только что вошедший стоит у
## двери своего дома, этот дом запоминаем (net_house) и держим, пока герой в гостях и карта
## этого дома может его накрывать. Вход не застали или герой вне карты запомненного дома — по месту.
func net_set_inside(inside: bool, at: Vector2, code: int = NetCodec.HOUSE_NONE) -> void:
	# Дом мог пропасть вместе с миром (перелёт в другой край, новый мир): узел удалён, а
	# ссылка осталась. Удалённый узел нельзя даже передать в функцию с типом — сначала сверка.
	if not is_instance_valid(net_house):
		net_house = null
	var named: Node2D = _house_of_code(code) if inside else null
	if not inside:
		net_house = null
	elif named != null and _house_covers(named, at):
		net_house = named
	elif not net_inside or net_house == null or not _house_covers(net_house, at):
		net_house = _house_entered(at)
	net_inside = inside


## Карта дома или каюты h (целого узла) может накрывать точку at.
func _house_covers(h: Node2D, at: Vector2) -> bool:
	if h is VillageHouse:
		return HouseInterior.may_cover((h as VillageHouse).door_pos(), at, HouseInterior.reach_up(h))
	return HouseInterior.may_cover(h.door_pos(), at)


## Дом или котолёт, у двери которого стоит точка at (не дальше NET_ENTER_REACH); у двери никого —
## по месту (_house_by_place).
func _house_entered(at: Vector2) -> Node2D:
	var best: Node2D = null
	var best_d: float = NET_ENTER_REACH
	for h in World.village_houses:
		if not is_instance_valid(h):
			continue
		var d: float = (h as VillageHouse).door_pos().distance_to(at)
		if d <= best_d:
			best_d = d
			best = h
	if Game.voyage != null:
		var r = Game.voyage.rocket
		if r != null and is_instance_valid(r) and r.door_pos().distance_to(at) <= best_d:
			best = r
	return best if best != null else _house_by_place(at)


## Одно нажатие E у своего героя. Снаружи сначала сюжетная станция, затем дверь
## домика или кабины, затем доска склада. Доска часто стоит рядом с котолётом: чья E — rocket_entry().
func _local_interaction_input() -> void:
	if not _net_view():
		return
	var e: bool = _key(KEY_E)
	var fresh: bool = e and not _local_e_prev
	_local_e_prev = e
	if not fresh or _ui_blocking():
		return
	# Канатка: в гондоле E — выйти на остановке; у стоящей гондолы — сесть.
	if riding >= 0:
		_e_took = true
		_e_used = true
		_ride_exit(false)
		return
	if house == null and World.cableway != null:
		var cab: Dictionary = World.cableway.cabin_near(global_position, CABIN_REACH)
		# Гондола стоит у опоры, а E пришёлся на саму опору — тоже садимся.
		if cab.is_empty():
			cab = _cabin_at_pylon()
		if not cab.is_empty():
			_e_took = true
			_e_used = true
			_ride_board(cab)
			return
	if house != null:
		if not is_instance_valid(house) or house.interior == null:
			_leave_house()
			return
		var it: HouseInterior = house.interior
		if it.door_first(global_position):
			_e_took = true
			_leave_house()
			return
		var item: Dictionary = it.item_near(global_position)
		if item.is_empty():
			return
		# Хозяин ближе вещи — E говорит с ним (обычная цель E).
		var host: Dictionary = _house_cat_target(global_position)
		if not host.is_empty() and Vector2(host["pos"]).distance_to(global_position) \
				< it.item_pos(item).distance_to(global_position):
			return
		_e_took = true
		_reach_for(World.world_to_cell(it.item_pos(item)))
		# Здоровье героя клиента считает хост: лежанка — командой, иначе хост вернёт старое.
		if net_role == NetRole.OWNER and String(item["kind"]) == "bed":
			var who: int = house.owner_index()
			InvOps.send(NetCodec.InvOp.NAP, {"npc": who if who >= 0 else 0xFF})
		var line: String = it.interact(item, self)
		if line != "":
			_notify(line, Color(1.0, 0.92, 0.75))
		_e_used = true
		_sfx_self("pickup", -10.0, 1.3)
		return
	if Game.first_flight():
		var station: Dictionary = Game.mission.target_at(global_position)
		if not station.is_empty():
			_e_took = true
			Game.mission.open_station(station.key)
			return
	var h = World.house_door_near(global_position, VillageHouse.DOOR_REACH)
	# Котолёт (docs/rocket.md): дверца — как у домика, внутри кабина; доске и сундуку уступает.
	if h == null:
		h = rocket_entry()
	if h != null:
		_e_took = true
		_enter_house(h)
		return
	var tgk: Dictionary = interact_target()
	if tgk.get("kind") == ET_STAR_ECHO:
		_e_took = true
		_e_used = true
		Game.star_echo.interact(self)
	elif tgk.get("kind") == ET_STORAGE:
		_e_took = true
		_sfx_self("pickup", -12.0, 1.1)
		UI.open_storage()
	elif tgk.get("kind") == ET_NEURON:
		_e_took = true
		_sfx_self("pickup", -12.0, 1.25)
		UI.open_neuron(tgk["node"])
	elif tgk.get("kind") == ET_CONSOLE:
		_e_took = true
		_sfx_self("pickup", -12.0, 1.25)
		UI.open_clockwork(tgk["node"])
	elif tgk.get("kind") == ET_SCHEME:
		_e_took = true
		_sfx_self("pickup", -12.0, 1.25)
		UI.toggle_schemes(Game.fair.sites.scheme_at(tgk["cell"]))
	elif tgk.get("kind") == ET_WORKPLACE and SamplePanel.wants(tgk.get("node"), self):
		# Свой верстак или тележка, а в лапе не годный образец: окно со списком (ADR-007, этап 0).
		# С годной вещью E доходит до места и ставит образец сразу (Workplace.interact).
		_e_took = true
		_sfx_self("pickup", -12.0, 1.2)
		UI.open_sample(tgk["node"])
	elif tgk.get("kind") == ET_RENTAL:
		_e_took = true
		_e_used = true
		_rent(tgk["node"] as SkiRental)
	elif tgk.get("kind") == ET_STALL and tgk.get("node") is KeeperPost:
		# Табличка соседа: хроника мира — журнал на странице «Мир».
		_e_took = true
		_e_used = true
		_sfx_self("pickup", -12.0, 1.1)
		UI.open_world_page()
	elif tgk.get("kind") == ET_PAIL:
		_e_took = true
		_e_used = true
		# Копилка в лапе — вложить её в стоящую (та вырастет); иначе — положить рыбки.
		if int(inv.selected_stack().id) == IDs.I.FISH_PAIL:
			_pail_grow(tgk["node"] as FishPail)
		else:
			_pail_put(tgk["node"] as FishPail)
	elif tgk.get("kind") == ET_STATUE:
		_e_took = true
		_e_used = true
		_statue(tgk["node"] as CatStatue)
	if _e_took and tgk.has("cell"):
		_reach_for(tgk["cell"])   # остальным вещам лапку протянет _do_interact


## Копилка хозяйства: рыбки — из своего кошелька (он в профиле игрока), копилку считает
## хост: свой герой кладёт сразу, герой клиента — командой (отказ — рыбки назад).
func _pail_put(m: FishPail) -> void:
	if m == null or not is_instance_valid(m):
		return
	if not m.mine(self):
		_notify(Tr.pack("Это копилка котика %s — свою поставь рядом со своими работниками", [
				m.owner_nick if m.owner_nick != "" else Tr.word("другого игрока")]), Color(1.0, 0.75, 0.55))
		return
	if m.room() <= 0:
		_notify(Tr.pack("Копилка полна: %s", [FishPail.fishes(m.fish)]), Color(1.0, 0.86, 0.5))
		return
	# Мастерская кошелёк профиля не трогает: рыбки в копилку там кладутся даром.
	var account: String = Game.fish_account()
	var free: bool = (Game.scenario_mode and not Game.fish_in_scenario) or Game.creative
	var n: int = mini(Balance.PAIL_STEP, m.room())
	if not free:
		n = mini(n, Game.wallet())
		if n <= 0 or not Profile.spend_fish(n, "", account):
			_notify("Рыбок нет. Их дают котики за задания, рыбалка, рассветы и расколдованные ниндзя",
					Color(1.0, 0.75, 0.55))
			return
		PlayDiary.paid(n, "pail_in")
	if net_role == NetRole.OWNER:
		InvOps.send(NetCodec.InvOp.NEURON, {"cell": NetCodec.cell_idx(m.cell), "act": FishPail.ACT_PUT, "arg": n},
				func(ok: bool, _text: String) -> void:
					if not ok and not free:
						_fish_back(n, account, "pail_in"))
	else:
		m.put(n)
	_sfx_self("coin", -8.0)
	var total: int = m.fish + (n if net_role == NetRole.OWNER else 0)
	_notify(Tr.pack("В копилку: %s. %s", [FishPail.fishes(n), m.lasts_line(total)]), Color(1.0, 0.86, 0.5))   # i18n: своему


## Памятник: свой, пока есть что отлить, — следующая ступень за рыбки из кошелька; готовый и чужой —
## потереть нос. Ступень меняет хост (CatStatue.cast): отказал — рыбки назад.
func _statue(m: CatStatue) -> void:
	if m == null or not is_instance_valid(m):
		return
	if not m.mine(self) or m.level >= CatStatue.max_level():
		if net_role == NetRole.OWNER:
			InvOps.send(NetCodec.InvOp.NEURON, {"cell": NetCodec.cell_idx(m.cell), "act": CatStatue.ACT_RUB, "arg": 0}, Callable())
		else:
			m.rub(self)
		return
	var cost: int = m.next_price()
	var stage: int = m.level + 1
	var account: String = Game.fish_account()
	var free: bool = (Game.scenario_mode and not Game.fish_in_scenario) or Game.creative
	if not free:
		if not Profile.spend_fish(cost, "", account):
			_notify(Tr.pack("Нужно %s, а у тебя %d. Рыбки дают котики за задания, рыбалка и рассветы", [
					FishPail.fishes_word(cost), Game.wallet()]), Color(1.0, 0.75, 0.55))
			return
		PlayDiary.paid(cost, "statue")
	var refused: Callable = func() -> void:
		if not free:
			_fish_back(cost, account, "statue")
		_notify("Металл ещё остывает — подожди чуть-чуть", Color(1.0, 0.75, 0.55))
	if net_role == NetRole.OWNER:
		InvOps.send(NetCodec.InvOp.NEURON, {"cell": NetCodec.cell_idx(m.cell), "act": CatStatue.ACT_CAST, "arg": stage},
				func(ok: bool, _text: String) -> void:
					if not ok:
						refused.call())
	elif not m.cast(self, stage, 0 if free else cost):
		refused.call()


## Хост отказал или вещь не выдали: рыбки назад в кошелёк, и в дневнике прогона трата снята.
func _fish_back(n: int, account: String, what: String) -> void:
	Profile.add_fish(n, "", account)
	PlayDiary.paid(-n, what)


## Копилка в лапе, E по своей стоящей копилке: вложить — стоящая растёт на уровень, её зона
## шире (FishPail.grow). Рюкзак героя считает хост: свой герой вкладывает сразу, герой
## клиента — командой, и строку ему говорит хост.
func _pail_grow(m: FishPail) -> void:
	if m == null or not is_instance_valid(m):
		return
	if not m.mine(self):
		_notify(Tr.pack("Это копилка котика %s — вырастить можно только свою", [
				m.owner_nick if m.owner_nick != "" else Tr.word("другого игрока")]), Color(1.0, 0.75, 0.55))
		return
	if m.level >= FishPail.max_level():
		_notify(Tr.pack("Копилка уже самая большая: зона — %s.", [FishPail.steps_word(m.reach())]), Color(1.0, 0.86, 0.5),
				IDs.I.FISH_PAIL)
		return
	if net_role == NetRole.OWNER:
		InvOps.send(NetCodec.InvOp.NEURON, {"cell": NetCodec.cell_idx(m.cell), "act": FishPail.ACT_GROW, "arg": 0},
				func(_ok: bool, text: String) -> void:
					if text != "":
						_notify(text, Color(1.0, 0.86, 0.5), IDs.I.FISH_PAIL))
		return
	var said: String = m.grow(self)
	if said != "":
		_notify(said, Color(1.0, 0.86, 0.5), IDs.I.FISH_PAIL)


## Прокат курорта: рыбки — из своего кошелька, предмет кладёт тот, у кого инвентарь
## героя (свой — сразу, герою клиента — хост по InvOp.RENT; отказ — рыбки назад).
## Ничей прокат E сначала занимает; в своём прокате хозяин берёт бесплатно.
func _rent(m: SkiRental) -> void:
	if m == null or not is_instance_valid(m):
		return
	if m.vacant():
		_rent_claim(m)
		return
	var id: int = m.gear()
	# Срок ещё большой — рыбки не берём: хост всё равно отказал бы.
	var early: String = rent_extend_denial(id, m.minutes())
	if early != "":
		_notify(early, Color(1.0, 0.86, 0.5))
		return
	var cost: int = m.price_for(self, id)
	var account: String = Game.fish_account()
	var free: bool = cost == 0 or (Game.scenario_mode and not Game.fish_in_scenario) or Game.creative
	if not free and not Profile.spend_fish(cost, "", account):
		_notify(Tr.pack("Нужно %s, а у тебя %d. Рыбки дают котики за задания, рыбалка и рассветы", [   # i18n: своему
				SkiRental.fish(cost), Game.wallet()]), Color(1.0, 0.75, 0.55))
		return
	if not free:
		PlayDiary.paid(cost, "rent")
	if net_role == NetRole.OWNER:
		InvOps.send(NetCodec.InvOp.RENT, {"item": id}, func(ok: bool, text: String) -> void:
			if not ok:
				if not free:
					_fish_back(cost, account, "rent")
				_notify(text if text != "" else Tr.pack("Прокат не выдал — рыбки вернулись"), Color(1.0, 0.75, 0.55)))
	else:
		var why: String = SkiRental.hand_out(self, id)
		if why != "":
			if not free:
				_fish_back(cost, account, "rent")
			_notify(why, Color(1.0, 0.75, 0.55))
			return
		_select_item(int(Balance.RENT_ITEM[id]))
	_sfx_self("coin", -6.0)   # монетка — тому, кто платит (рыбки свои)
	var deal: String = Tr.word("бесплатно, прокат твой") if cost == 0 else Tr.pack("за %s", [SkiRental.fish(cost, true)])
	if Game.creative and cost > 0:
		deal = Tr.word("бесплатно: это мастерская")
	_notify(Tr.pack("Прокат: %s на %d мин %s — катись с горки!", [Tr.word(DB.item_name(id), true), m.minutes(), deal]),   # i18n: своему
			Color(1.0, 0.86, 0.5), int(Balance.RENT_ITEM[id]))


## Лавка Города котиков (CityShop, docs/city.md, «Лавки»): купить товар дня у вещи kind.
## Рыбки — из своего кошелька, вещь кладёт тот, у кого инвентарь героя: свой — сразу, герою
## клиента — хост по InvOp.RENT (отказ — рыбки назад). В мастерской и в сценариях без
## кошелька — бесплатно, как в прокате.
func shop_buy(kind: String) -> void:
	var deal: Array = CityShop.offer(kind, Game.day_number)
	if deal.is_empty():
		return
	var id: int = int(deal[0])
	var cost: int = int(deal[2])
	var account: String = Game.fish_account()
	var free: bool = (Game.scenario_mode and not Game.fish_in_scenario) or Game.creative
	if not free and not Profile.spend_fish(cost, "", account):
		_notify(Tr.pack("Не хватает рыбок: нужно {need}, а у тебя {have}. Рыбки дают котики за задания, рыбалка и рассветы",
				{"need": cost, "have": Game.wallet()}), Color(1.0, 0.75, 0.55))
		return
	if not free:
		PlayDiary.paid(cost, "shop")
	var what: String = CityShop.ware_text(id, int(deal[1]))
	var said: String = Tr.f("Куплено: {what} за {price}", {"what": what, "price": CityShop.price_text(cost)})
	if Game.creative:
		said = Tr.f("Куплено: {what} — бесплатно: это мастерская", {"what": what})
	if net_role == NetRole.OWNER:
		InvOps.send(NetCodec.InvOp.RENT, {"item": id}, func(ok: bool, text: String) -> void:
			if not ok:
				if not free:
					_fish_back(cost, account, "shop")
				_notify(text if text != "" else "Лавка не выдала покупку — рыбки вернулись", Color(1.0, 0.75, 0.55))   # i18n: таблица
				return
			_shop_bought(said, text, id))
		return
	var res: Dictionary = CityShop.hand_out(self, id)
	if not bool(res["ok"]):
		if not free:
			_fish_back(cost, account, "shop")
		_notify(String(res["text"]), Color(1.0, 0.75, 0.55))
		return
	_shop_bought(said, String(res["text"]), id)


## Детали схемы за рыбки (SchemeKit): призрак уже стоит, недостающее присылает кузнец. Рыбки — из своего
## кошелька, детали кладёт тот, у кого рюкзак героя: свой — сразу, герою клиента — хост по его призраку
## (отказ — рыбки назад).
func scheme_kit_buy() -> void:
	var g: GhostPlan = GhostPlan.active
	if g == null or not is_instance_valid(g):
		return
	var cost: int = SchemeKit.cost(SchemeKit.parts_of(SchemeGoal._lack(g, inv)))
	if cost == 0:
		return
	var account: String = Game.fish_account()
	var free: bool = Game.scenario_mode and not Game.fish_in_scenario
	if not free and not Profile.spend_fish(cost, "", account):
		_notify(Tr.pack("Не хватает рыбок: нужно {need}, а у тебя {have}. Рыбки дают котики за задания, рыбалка и рассветы",
				{"need": cost, "have": Game.wallet()}), Color(1.0, 0.75, 0.55))
		return
	if not free:
		PlayDiary.paid(cost, "kit")
	var told: Callable = func(ok: bool, text: String) -> void:
		if not ok and not free:
			_fish_back(cost, account, "kit")
		if ok:
			_sfx_self("coin", -6.0)
		if text != "":
			_notify(text, Color(1.0, 0.86, 0.5) if ok else Color(1.0, 0.75, 0.55))
	if net_role == NetRole.OWNER:
		InvOps.send(NetCodec.InvOp.NEURON, {"cell": 0, "act": SchemeKit.ACT_KIT, "arg": cost}, told)
		return
	var res: Dictionary = SchemeKit.hand_out(self, cost)
	told.call(bool(res["ok"]), String(res["text"]))


## Груз котолёта за рыбки (CargoBuy): недостающее строки id приходит в сундуки склада. Рыбки — из своего
## кошелька, груз кладёт хост; told(текст) — ответ окну склада (отказ — рыбки назад).
func cargo_buy(id: int, told: Callable) -> void:
	var cost: int = CargoBuy.cost(Game.voyage, id, inv)
	if cost == 0:
		return
	var account: String = Game.fish_account()
	var free: bool = Game.scenario_mode and not Game.fish_in_scenario
	var no: String = CargoBuy.denial(Game.voyage, cost if free else Game.wallet(), cost)
	if no == "" and not free and not Profile.spend_fish(cost, "", account):
		no = CargoBuy.denial(Game.voyage, 0, cost)
	if no != "":
		told.call(no)
		return
	if not free:
		PlayDiary.paid(cost, "cargo")
	var done: Callable = func(ok: bool, text: String) -> void:
		if not ok and not free:
			_fish_back(cost, account, "cargo")
		if ok:
			_sfx_self("coin", -6.0)
		told.call(text if text != "" else "Посылка не вышла — рыбки вернулись")   # i18n: таблица
	if net_role == NetRole.OWNER:
		InvOps.send(NetCodec.InvOp.NEURON, {"cell": id, "act": CargoBuy.ACT_BUY, "arg": cost}, done)
		return
	var res: Dictionary = CargoBuy.deliver(self, id, cost)
	done.call(bool(res["ok"]), String(res["text"]))


## Поручение города (CityBoard, ADR-028): сдать у стола с печатью в ратуше. Рюкзак героя — у
## того, кто его считает: свой — сразу, герою клиента — хост по InvOp.ERRAND.
func city_errand() -> void:
	var seen: int = CityBoard.today()
	if net_role == NetRole.OWNER:
		InvOps.send(NetCodec.InvOp.ERRAND, {"n": seen}, func(ok: bool, text: String) -> void:
			_errand_said(ok, text))
		return
	var res: Dictionary = CityBoard.hand_in(self, seen)
	_errand_said(bool(res["ok"]), String(res["text"]))


## Что сказал стол с печатью: принято — фанфары и значок награды.
func _errand_said(ok: bool, text: String) -> void:
	if ok:
		_sfx_self("fanfare", -8.0)
	if text != "":
		_notify(text, CityBoard.COLOR, int(CityBoard.order()["give"][0]) if ok else 0)


## Покупка выдана: монетка — тому, кто платит, строка о покупке и, если рюкзак был полон, —
## где она лежит.
func _shop_bought(said: String, note: String, id: int) -> void:
	_sfx_self("coin", -6.0)
	_notify(said, Color(1.0, 0.86, 0.5), id)
	if note != "":
		_notify(note, Color(1.0, 0.86, 0.5), id)


## Занять ничей прокат: свой герой — сразу, герой клиента — командой хосту.
func _rent_claim(m: SkiRental) -> void:
	if net_role == NetRole.OWNER:
		InvOps.send(NetCodec.InvOp.NEURON, {"cell": NetCodec.cell_idx(m.cell), "act": SkiRental.ACT_CLAIM, "arg": 0},
				func(_ok: bool, text: String) -> void:
					_notify(text if text != "" else SkiRental.CLAIMED, Color(1.0, 0.86, 0.5), IDs.I.SKI_RENTAL))
		return
	var why: String = m.claim(self)
	if why == "":
		_sfx_self("coin", -6.0)
	_notify(why if why != "" else SkiRental.CLAIMED, Color(1.0, 0.86, 0.5), IDs.I.SKI_RENTAL)


# --- Срок проката (docs/ski.md). Прокатную копию снаряжения (Balance.RENT_ITEM) кладёт в
# рюкзак прокат, срок ведёт тот, кто считает героя (хост, одиночная): вышел — копия
# возвращается в прокат. Копия без срока (чужая, из сундука, из старого сохранения) тоже.
## Снаряжение (IDs.I.SLED…) → секунд до конца срока. Хост и одиночная.
var rent_left: Dictionary = {}
## То же у клиента о своём герое — только показать (Ev.RENT с хоста, между событиями тикает сам).
var rent_view: Dictionary = {}
var _rent_warned: Dictionary = {}
var _rent_over: Dictionary = {}
var _rent_sweep_t: float = 0.0
var _rent_sync_t: float = 0.0


## Сколько секунд проката осталось у снаряжения gear (0 — не взято).
func rent_seconds(gear: int) -> float:
	var src: Dictionary = rent_view if net_role == NetRole.OWNER else rent_left
	return maxf(0.0, float(src.get(gear, 0.0)))


## Почему снаряжение gear сейчас не взять и не продлить ("" — можно): срок ещё большой.
## Продлевают, когда осталось не больше Balance.RENT_EXTEND_AT срока, — случайное второе
## нажатие E не берёт рыбки зря. Ответ — для стока (Tr.pack): его переводит тот, кто покажет.
func rent_extend_denial(gear: int, minutes: int) -> String:
	var left: float = rent_seconds(gear)
	var gate: float = float(minutes) * 60.0 * Balance.RENT_EXTEND_AT
	if left <= gate:
		return ""
	return Tr.pack("Прокат: %s ещё на %s. Продлить можно, когда останется меньше %s", [
			Tr.word(DB.item_name(gear), true), SkiRental.clock(left), SkiRental.clock(gate)])


## Взять снаряжение gear напрокат (хост и одиночная): прокатная копия в рюкзак и срок.
## Уже катается на таком — срок продлевается. "" — выдано, иначе — почему нет.
func rent_take(gear: int) -> String:
	var item: int = int(Balance.RENT_ITEM.get(gear, 0))
	if item == 0:
		return "В прокате такого нет"   # i18n: таблица — переводит сток: свой герой или ответ хоста клиенту
	var early: String = rent_extend_denial(gear, Game.rent_minutes)
	if early != "":
		return early
	if inv.count_of(item) == 0 and inv.add(item, 1) > 0:
		return "Рюкзак полон — прокатное некуда положить"   # i18n: таблица — переводит сток: свой герой или ответ хоста клиенту
	rent_left[gear] = rent_seconds(gear) + float(Game.rent_minutes) * 60.0
	_rent_warned.erase(gear)
	_rent_over.erase(gear)
	_rent_push(gear)
	return ""


## Такт срока (хост и одиночная). Срок вышел в заезде — в воздухе или на ходу — даём
## докатиться: посреди прыжка с трамплина снаряжение не отбираем (но не дольше RENT_GRACE).
func _tick_rent(dt: float) -> void:
	for key in rent_left.keys():
		var gear: int = int(key)
		var left: float = float(rent_left[gear]) - dt
		rent_left[gear] = left
		if left > 0.0:
			if left <= Balance.RENT_WARN and not _rent_warned.has(gear) \
					and float(Game.rent_minutes) * 60.0 > Balance.RENT_WARN * 2.0:
				_rent_warned[gear] = true
				_notify(Tr.pack("Прокат: %s — осталась минута. Продлить можно у проката", [Tr.word(DB.item_name(gear), true)]),
						Color(1.0, 0.86, 0.5), int(Balance.RENT_ITEM[gear]))
			continue
		var coasting: bool = ride_gear() == gear and (not on_ground or absf(vel.x) > Balance.RENT_COAST)
		if coasting and -left < Balance.RENT_GRACE:
			if not _rent_over.has(gear):
				_rent_over[gear] = true
				_notify(Tr.pack("Срок проката вышел. Докатись — и прокат заберёт %s", [Tr.word(DB.item_name(gear), true)]),
						Color(1.0, 0.86, 0.5), int(Balance.RENT_ITEM[gear]))
			continue
		_rent_return(gear, "Срок проката вышел: прокат забрал %s")
	_rent_sweep_t -= dt
	if _rent_sweep_t <= 0.0:
		_rent_sweep_t = 1.0
		_rent_sweep()
	if net_role == NetRole.PROXY and not rent_left.is_empty():
		_rent_sync_t -= dt
		if _rent_sync_t <= 0.0:
			_rent_sync_t = Balance.RENT_SYNC
			for key2 in rent_left.keys():
				_rent_push(int(key2))


## Прокатные копии без срока — в прокат: взял из сундука, поднял чужое, загрузил старое.
func _rent_sweep() -> void:
	for gear in Balance.RENT_ITEM.keys():
		if not rent_left.has(gear) and inv.count_of(int(Balance.RENT_ITEM[gear])) > 0:
			_rent_return(int(gear), "Прокат забрал %s: срок не оплачен")


## Прокат забирает снаряжение gear: копии из рюкзака, срок закрыт. text — что сказать
## герою (%s — название снаряжения), "" — молча: шаблон, его переводит получатель (Tr.pack).
# i18n: таблицы _rent_return:1
func _rent_return(gear: int, text: String) -> void:
	var item: int = int(Balance.RENT_ITEM.get(gear, 0))
	var n: int = inv.count_of(item)
	if n > 0:
		inv.remove_id(item, n)
	rent_left.erase(gear)
	_rent_warned.erase(gear)
	_rent_over.erase(gear)
	_rent_push(gear)
	if text != "":
		_notify(Tr.pack(text, [Tr.word(DB.item_name(gear), true)]), Color(1.0, 0.86, 0.5), item)


## Герой погиб (хост и одиночная): прокатное возвращается в прокат, а не падает в мешок.
## Его собственные прокаты становятся ничьими — их занимает первый, кто нажмёт E.
func _rent_on_death() -> void:
	for gear in Balance.RENT_ITEM.keys():
		if rent_left.has(gear) or inv.count_of(int(Balance.RENT_ITEM[gear])) > 0:
			_rent_return(int(gear), "")
	if SkiRental.release_owned(self) > 0:
		var who: String = nick if nick != "" else String(Net.local_profile.get("nick", ""))
		NetCoop.team_notify(Tr.pack("%s отдыхает — прокат теперь ничей. Кто первый нажмёт E у проката, тот и хозяин",
				[who if who != "" else Tr.word("Котик")]), Color(1.0, 0.86, 0.5))


## Хост → владельцу героя: остаток срока снаряжения gear (личное событие Ev.RENT).
func _rent_push(gear: int) -> void:
	if net_role != NetRole.PROXY:
		return
	Net.send_on(2, NetCodec.Msg.EVENT, NetCodec.encode_rent(global_position, SkiRental.GEAR.find(gear),
			float(rent_left.get(gear, 0.0))), peer_id)


## Клиент: хост сообщил остаток срока снаряжения номер gear_index (SkiRental.GEAR).
func net_rent(gear_index: int, sec: float) -> void:
	if gear_index < 0 or gear_index >= SkiRental.GEAR.size():
		return
	var gear: int = int(SkiRental.GEAR[gear_index])
	if sec <= 0.0:
		rent_view.erase(gear)
	else:
		rent_view[gear] = sec


## Клиент: между событиями хоста остаток срока тикает сам (только для показа).
func _tick_rent_view(dt: float) -> void:
	for key in rent_view.keys():
		rent_view[key] = maxf(0.0, float(rent_view[key]) - dt)


# --- Канатка (docs/ski.md, пакет 2): гондола. Сесть и выйти решает свой герой (как
# дверь домика); хост узнаёт о седоке по биту IF_RIDE и сам отправляет гондолу.
## Гондола, в которой сидит свой герой (id), −1 — не едет.
var riding: int = -1
## Прокси: владелец едет в гондоле (IF_RIDE).
var net_ride: bool = false
## До гондолы дотягиваются E, px от кабинки.
const CABIN_REACH: float = 12.0
## E по опоре сажает в стоящую у неё гондолу, если до сиденья не дальше стольких px.
const PYLON_BOARD: float = 64.0
## Стоящая гондола ловит героя, который падает в неё быстрее стольких px/с (_ride_catch), и
## не раньше, чем через RIDE_CATCH_AFTER секунд после выхода из гондолы.
const RIDE_CATCH_FALL: float = 60.0
const RIDE_CATCH_AFTER: float = 0.8
var _ride_catch_cool: float = 0.0
var _ride_tip: bool = false


## Едет ли этот герой в гондоле cab (свой — по id, прокси — по биту и месту).
func rides(cab: Dictionary) -> bool:
	if net_role == NetRole.PROXY:
		return net_ride and World.cableway != null \
				and global_position.distance_to(World.cableway.seat(cab)) < 24.0
	return riding >= 0 and riding == int(cab.get("id", -1))


func _ride_board(cab: Dictionary) -> void:
	if int(cab["st"]) != Cableway.ST_STOP:
		_notify("Гондола едет — подожди её у опоры", Color(0.8, 0.92, 1.0))
		return
	riding = int(cab["id"])
	gliding = false
	climbing = false
	vel = Vector2.ZERO
	global_position = World.cableway.seat(cab)
	on_ground = true
	_fall_from = INF
	_sfx_self("place", -12.0, 1.4)
	if not _ride_tip:
		_ride_tip = true
		_notify("Ты в гондоле! Едет до конца каната и стоит у площадок по пути. E — выйти на остановке, пробел — выпрыгнуть",
				Color(0.8, 0.92, 1.0), IDs.I.GONDOLA)


## Выйти из гондолы: E — только на опоре (рядом с полом станции), пробел — выпрыгнуть.
func _ride_exit(jump: bool) -> void:
	var cw: Cableway = World.cableway
	var cab: Dictionary = cw.cabin_by_id(riding) if cw != null else {}
	if cab.is_empty():
		riding = -1
		return
	if not jump and int(cab["st"]) != Cableway.ST_STOP:
		_notify("Гондола едет — выйти можно на опоре. Пробел — выпрыгнуть", Color(0.8, 0.92, 1.0))
		return
	riding = -1
	_ride_catch_cool = RIDE_CATCH_AFTER
	var fl: Vector2 = cw.cabin_floor(cab)
	if jump:
		vel = Vector2(float(facing) * 90.0, JUMP_VELOCITY * 0.7)
		on_ground = false
		return
	# Шаг из кабинки: на пол под ней, а если там пусто (верх шахты лифта) — вбок на твёрдое.
	var half: Vector2 = body * 0.5
	for dx in [0.0, 10.0 * float(facing), -10.0 * float(facing), 16.0, -16.0]:
		var c: Vector2 = fl + Vector2(dx, -half.y - 0.5)
		if World.rect_solid_hero(Rect2(c - half, body)):
			continue
		if World.rect_solid_hero(Rect2(c + Vector2(-half.x, half.y), Vector2(body.x, 3.0))):
			global_position = c
			vel = Vector2.ZERO
			return
	vel = Vector2.ZERO


## Шагнул в шахту лифта, где стоит гондола, — оказался в ней, а не пролетел сквозь кабинку на
## дно (плейтест, декабрь 2026: наверху кабинка стоит вровень с полом, выглядит как пол, а
## пола у неё для идущего не было). Ловит только падающего героя, только стоящая гондола и
## только над шахтой (под кабинкой пусто): вышел на остановке — стоишь рядом на твёрдом,
## выпрыгнул на ходу — гондола едет, а у станции на земле под кабинкой пол.
func _ride_catch() -> void:
	_ride_catch_cool = maxf(0.0, _ride_catch_cool - get_physics_process_delta_time())
	if riding >= 0 or on_ground or gliding or flying or World.cableway == null or World.cableway.cabins.is_empty():
		return
	# Только настоящее падение: вышел из гондолы на пол под ней — стоишь в её рамке, и кадр
	# без опоры под лапами посадкой обратно быть не должен.
	if vel.y < RIDE_CATCH_FALL or _ride_catch_cool > 0.0:
		return
	var cab: Dictionary = World.cableway.cabin_near(global_position, 0.0)
	if cab.is_empty() or int(cab["st"]) != Cableway.ST_STOP:
		return
	# Только над шахтой: под полом кабинки пусто. У станции на земле под ней пол — герой и так
	# на него встанет, а прыжок рядом с гондолой посадкой быть не должен.
	var fl: Vector2 = World.cableway.cabin_floor(cab)
	if World.rect_solid_hero(Rect2(fl.x - body.x * 0.5, fl.y, body.x, 4.0)):
		return
	_ride_board(cab)


## Едет в гондоле: тело стоит на её полу; A / D — повернуться, пробел — выпрыгнуть.
func _integrate_ride(dt: float) -> void:
	var cw: Cableway = World.cableway
	var cab: Dictionary = cw.cabin_by_id(riding) if cw != null else {}
	if cab.is_empty():
		riding = -1   # гондолу сняли (опору разобрали) — падаем
		on_ground = false
		return
	var to: Vector2 = cw.seat(cab)
	vel = ((to - global_position) / maxf(dt, 0.001)).limit_length(Balance.CABIN_SPEED * 1.5)
	global_position = to
	on_ground = true
	_coyote = 0.0
	if _key(KEY_A) or _key(KEY_LEFT):
		facing = -1
	elif _key(KEY_D) or _key(KEY_RIGHT):
		facing = 1
	var space_down: bool = _key(KEY_SPACE)
	var space_fresh: bool = space_down and not _space_prev
	_space_prev = space_down
	if space_fresh:
		_ride_exit(true)


## Гондола, что стоит у опоры под прицелом E, если до кабинки не дальше PYLON_BOARD. Раньше
## опора отвечала «гондола уже здесь — E у кабинки», а до кабинки нужно было дойти вплотную
## (плейтест башни, декабрь 2026). С тросом в лапе E у опоры натягивает канат — не садимся.
func _cabin_at_pylon() -> Dictionary:
	var cw: Cableway = World.cableway
	if cw == null or cw.cabins.is_empty() or inv.selected_stack().id == IDs.I.CABLE:
		return {}
	var post = interact_target().get("node")
	if not (post is Pylon):
		return {}
	var cab: Dictionary = cw.cabin_on_line((post as Pylon).cell)
	if cab.is_empty() or int(cab["st"]) != Cableway.ST_STOP or cw.cabin_stop(cab) != (post as Pylon).cell \
			or global_position.distance_to(cw.seat(cab)) > PYLON_BOARD:
		return {}
	return cab


## Цель E «гондола» (рамка и подсказка HUD): едешь — выйти, рядом — сесть.
func _cabin_target(pos: Vector2) -> Dictionary:
	var cw: Cableway = World.cableway
	if cw == null or cw.cabins.is_empty():
		return {}
	var cab: Dictionary = {}
	if riding >= 0:
		cab = cw.cabin_by_id(riding)
	if cab.is_empty() and net_ride:
		cab = cw.cabin_near(pos, CABIN_REACH)
	var aboard: bool = not cab.is_empty()
	if cab.is_empty():
		cab = cw.cabin_near(pos, CABIN_REACH)
	if cab.is_empty():
		return {}
	var fl: Vector2 = cw.cabin_floor(cab)
	return {"kind": ET_GONDOLA, "cell": World.world_to_cell(fl + Vector2(0.0, -8.0)), "node": null,
			"pos": fl + Vector2(0.0, -Cableway.CAB_H * 0.5), "riding": aboard,
			"moving": int(cab["st"]) == Cableway.ST_GO}


func _enter_house(h) -> void:
	house = h
	h.inside = true
	h.open_interior()
	if h is Rocket and Game.voyage != null:
		Game.voyage.set_aboard(self, true)
	global_position = h.interior.door_spawn()
	vel = Vector2.ZERO
	_on_ladder = false
	gliding = false
	_house_z = z_index
	z_index = HouseInterior.Z_ACTOR + 1
	if camera != null:
		camera.limit_top = -100000
		camera.reset_smoothing()
	_e_used = true
	_sfx_self("place", -12.0, 1.4)


func _leave_house() -> void:
	if house != null and is_instance_valid(house) and house is Rocket and Game.voyage != null:
		Game.voyage.set_aboard(self, false)
	if house != null and is_instance_valid(house):
		global_position = house.door_pos() + Vector2(0.0, 4.0)
		house.inside = false
		house.close_interior()
	house = null
	vel = Vector2.ZERO
	_on_ladder = false
	climbing = false
	z_index = _house_z
	if camera != null:
		camera.limit_top = 0
		camera.reset_smoothing()
	_e_used = true
	_sfx_self("place", -12.0, 1.2)


## Домик пропал (мир перестроен) или герой упал — наружу.
func _clamp_in_house() -> void:
	if house == null:
		return
	if not is_instance_valid(house) or house.interior == null or dead:
		_leave_house()


## Хозяин домика рядом — поговорить ({} — нет).
func _house_cat_target(pos: Vector2) -> Dictionary:
	if house == null or not is_instance_valid(house):
		return {}
	var i: int = house.owner_index()
	if i < 0 or i >= World.village_npcs.size() or not is_instance_valid(World.village_npcs[i]):
		return {}
	var npc: Node2D = World.village_npcs[i]
	if npc.global_position.distance_to(pos) >= E_TALK:
		return {}
	return {"kind": ET_CAT, "cell": World.world_to_cell(npc.global_position), "node": npc,
			"pos": npc.global_position, "npc": i}


## Движение внутри домика: ходьба, прыжок, лесенка через люк — по клеткам его карты.
func _integrate_house(dt: float, sprint: bool) -> void:
	var it: HouseInterior = house.interior
	var move_dir: float = 0.0
	if _key(KEY_A) or _key(KEY_LEFT):
		move_dir -= 1.0
	if _key(KEY_D) or _key(KEY_RIGHT):
		move_dir += 1.0
	var up: bool = _key(KEY_W) or _key(KEY_UP)
	var down: bool = _key(KEY_S) or _key(KEY_DOWN)
	var jump_held: bool = _key(KEY_SPACE) or up
	# Открыто окно (телескоп, рюкзак): A/D и пробел — окну, котик стоит.
	if _ui_blocking():
		move_dir = 0.0
		up = false
		down = false
		jump_held = false
	var jump_fresh: bool = jump_held and not _jump_prev
	_jump_prev = jump_held
	invuln = maxf(invuln, 0.3)   # в гостях безопасно
	var target_speed: float = SPRINT_SPEED if sprint else SPEED
	if absf(move_dir) > 0.01:
		vel.x = move_toward(vel.x, move_dir * target_speed, ACCEL * dt)
		facing = 1 if move_dir > 0.0 else -1
	else:
		vel.x = move_toward(vel.x, 0.0, FRICTION * dt)
	var near_ladder: bool = it.ladder_c >= 0 and it.ladder_at(global_position, body) \
			and absf(global_position.x - it.ladder_x()) < 10.0
	if near_ladder and (up or down):
		_on_ladder = true
	if not near_ladder or (on_ground and not up and not down):
		_on_ladder = false
	# Отпустил клавиши у самого пола — котик на него встаёт. Иначе он повисал на ступеньке в
	# пикселе над полом или в пикселе под краем люка: пола под ним нет, а с лесенки вбок не
	# сойти — «застрял наверху», а внизу — «не ходит». Ноги над полом — встаёт сразу; ноги в
	# верхней половине люка — долезает до пола сам.
	if _on_ladder and not up and not down:
		if it.over_floor(global_position, body):
			_on_ladder = false
		elif it.in_hatch_top(global_position, body):
			up = true
	if _on_ladder:
		vel.x *= 0.4
		global_position.x = move_toward(global_position.x, it.ladder_x(), 60.0 * dt)
		vel.y = -CLIMB_SPEED if up else (CLIMB_SPEED if down else 0.0)
	else:
		if jump_fresh and on_ground and not down:
			vel.y = JUMP_VELOCITY
			on_ground = false
			crouch = CROUCH_TIME
		vel.y = minf(vel.y + GRAVITY * dt, MAX_FALL)
	climbing = _on_ladder
	var res: Dictionary = it.move_body(global_position, vel * dt, body, _on_ladder or down)
	global_position = res["position"]
	if res["hit_y"]:
		if vel.y > 0.0:
			on_ground = true
		vel.y = 0.0
	else:
		on_ground = false
	if res["hit_x"]:
		vel.x = 0.0
	_coyote = 0.0
	in_hole = false


## Растение, которому достанется E у точки pos (null — ни до одного не дотянуться). Сначала то, с которого есть что
## взять; из таких — то, на которое показали, и только потом ближнее к лапе. Раньше решало одно расстояние: каучуковое
## дерево, где сок ещё набегает, забирало E у коровки с молоком, даже когда курсор стоял на ней (сид 65537).
func plant_for_e(pos: Vector2) -> Plant:
	var at: Vector2 = World.cell_to_world(building_cell) if building_cell.x >= 0 else Vector2.INF
	var held: ItemStack = inv.selected_stack()
	var cone: bool = not held.is_empty() and held.id == IDs.I.SEED_SPRUCE   # белку угощают и с пустой ели
	var best: Plant = null
	var best_rank: float = INF
	for plant: Plant in World.plants:
		if not is_instance_valid(plant) or not plant.alive:
			continue
		var trunk: Vector2 = plant.reach_point()
		var rank: float = trunk.distance_to(pos)
		if rank >= Plant.REACH:
			continue
		if USE_BOX.has_point(at - plant.global_position):
			rank = trunk.distance_to(at)
		else:
			rank += 2.0 * Plant.REACH   # показали не на него
		var ripe: bool = Game.flora_at(plant.index) > 0 and Game.fair.sites.orchard_at(plant) == 0
		if not ripe and not (cone and plant.has_squirrel()):
			rank += 4.0 * Plant.REACH   # взять тут пока нечего
		if rank < best_rank:
			best_rank = rank
			best = plant
	return best


## Растение, к которому зовёт карточка «Сейчас», когда рядом житель npc ({} — говорить с ним).
## Куст с цветами для Мятки стоял вплотную к Бабушке: карточка писала «Потряси цветочный куст», а E
## каждый раз заговаривала с Бабушкой («Снег», сид 777, прогон от 23.12.2026). Показали курсором или
## пальцем на самого жителя — говорим; плоды собраны — E снова его. В гостях (OWNER) — как раньше,
## разговор: урожай снимает хост, а чью карточку видит гость, он не знает.
func _card_plant_target(pos: Vector2, npc: Dictionary) -> Dictionary:
	var hud: HUD = UI.hud
	if self != Game.player or net_role == NetRole.OWNER or hud == null or not is_instance_valid(hud) \
			or not hud.card_at.is_finite():
		return {}
	for plant: Plant in World.plants:
		if not is_instance_valid(plant) or not plant.grown() or plant.reach_point() != hud.card_at:
			continue
		if int(Plant.info(plant.kind)["item"]) != hud.card_icon or Game.flora_at(plant.index) <= 0 \
				or plant.reach_point().distance_to(pos) >= Plant.REACH:
			return {}
		var at: Vector2 = World.cell_to_world(building_cell) if building_cell.x >= 0 else plant.reach_point()
		var cat: Vector2 = npc["pos"]
		if USE_BOX.has_point(at - cat) and absf(at.x - cat.x) < absf(at.x - plant.global_position.x):
			return {}
		return {"kind": ET_PLANT, "cell": World.world_to_cell(plant.global_position), "node": plant,
				"pos": plant.global_position, "plant": int(plant.index)}
	return {}


## Ближайший житель Мурграда в радиусе E_TALK ({} — никого). Реестр World.village_npcs —
## без get_nodes_in_group: HUD спрашивает цель E каждый кадр. У двери домика E — дверь.
func _village_target(pos: Vector2) -> Dictionary:
	if World.house_door_near(pos, VillageHouse.DOOR_REACH) != null:
		return {}
	var best: Node2D = null
	var best_d: float = E_TALK
	for n in World.village_npcs:
		# Невидимый житель в отъезде (Уголёк в «Первом рейсе» улетел в Снег): с ним не говорят.
		if not is_instance_valid(n) or not (n as Node2D).visible:
			continue
		var d: float = (n as Node2D).global_position.distance_to(pos)
		if d < best_d:
			best_d = d
			best = n
	# Пушок-сосед на крыльце домика у Большого дерева (ADR-012, этап Д3б): говорят с ним, как с
	# жителем, — номер Village.NEIGHBOUR.
	var nb = World.yard_neighbour
	if nb != null and is_instance_valid(nb) and (nb as Node2D).visible \
			and (nb as Node2D).global_position.distance_to(pos) < best_d:
		best = nb
	if best == null:
		return {}
	return {"kind": ET_CAT, "cell": World.world_to_cell(best.global_position), "node": best,
			"pos": best.global_position, "npc": int(best.get("index"))}


## Разговор с жителем: на хосте — принять принесённое и выдать награду; реплика —
## облачком над жителем и уведомлением тому, кто говорил.
func _talk_to(tg: Dictionary) -> void:
	var npc = tg.get("node")
	if npc == null or not is_instance_valid(npc):
		return
	if _talk_waits(npc, int(tg.get("npc", -1))):
		_sfx_here("cat_meow", -10.0, randf_range(1.1, 1.35))
		return
	var line: String = Game.village_talk(self, int(tg.get("npc", -1)))
	if line == "":
		return
	if _net_view():
		npc.say(line)
		_talk_note(npc)
	_notify(Village.note_pack(int(tg["npc"]), line), Color(1.0, 0.92, 0.75))
	_sfx_here("cat_meow", -10.0, randf_range(1.1, 1.35))


## Дверь под курсором или ближайшая в радиусе E. Открытая и закрытая — одна цель.
## Дверь в клетке c, до которой герой дотягивается ({} — там не дверь или далеко).
func _door_at(c: Vector2i, pos: Vector2) -> Dictionary:
	var tid: int = World.get_tile_v(c)
	if tid != IDs.T.DOOR and tid != IDs.T.DOOR_OPEN:
		return {}
	var at: Vector2 = World.cell_to_world(c)
	if at.distance_to(pos) > E_MACHINE:
		return {}
	return {"kind": ET_DOOR, "cell": c, "node": null, "pos": at}


## Открытая дверь, в проёме которой стоит сам котик: закрыть её нельзя (_toggle_door).
func _door_blocked(cell: Vector2i) -> bool:
	return World.get_tile_v(cell) == IDs.T.DOOR_OPEN and _cell_hits_hero(cell)


func _door_target(pos: Vector2) -> Dictionary:
	var aimed: Dictionary = _door_at(building_cell, pos)
	if not aimed.is_empty():
		return aimed
	var r: int = int(ceil(E_MACHINE / float(World.TILE))) + 1
	var pc: Vector2i = World.world_to_cell(pos)
	var best: Vector2i = Vector2i(-1, -1)
	var best_d: float = E_MACHINE
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var c: Vector2i = pc + Vector2i(dx, dy)
			var tid: int = World.get_tile_v(c)
			if tid != IDs.T.DOOR and tid != IDs.T.DOOR_OPEN:
				continue
			var d: float = World.cell_to_world(c).distance_to(pos)
			if d < best_d:
				best_d = d
				best = c
	if best.x < 0:
		return {}
	return {"kind": ET_DOOR, "cell": best, "node": null, "pos": World.cell_to_world(best)}


## Цель разбора: ближайшая машина, которую можно снять (пустая рука, не
## кампанийная, сундук — пустой). Это запасной путь: если рядом есть терминал,
## сундук с вещами или станок — E делает обычное дело, разбор — только когда
## игрок целится в машину (aimed) или рядом нет ничего другого.
func _dismantle_target(pos: Vector2) -> Dictionary:
	if not inv.selected_stack().is_empty():
		return {}
	var r: int = int(ceil(E_MACHINE / float(World.TILE))) + 1
	var pc: Vector2i = World.world_to_cell(pos)
	var best: Dictionary = {}
	var best_d: float = INF
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var c: Vector2i = pc + Vector2i(dx, dy)
			var m = World.machines.get(c)
			if m == null or not is_instance_valid(m) or m.is_queued_for_deletion():
				continue
			if not _can_dismantle(m) and _held_refusal_of(m) == "":
				continue
			var mp: Vector2 = m.global_position
			var d: float = mp.distance_to(pos)
			if d > E_MACHINE or d >= best_d:
				continue
			best_d = d
			best = {"kind": ET_DISMANTLE, "cell": c, "node": m, "pos": mp,
					"item": MachineBase.machine_item_id(m.kind)}
	return best


## Клиент: отказ «постройка чужая» (метка хоста, NetLapse.dismantle_pack) скажет и хост — его
## прокси жмёт ту же клавишу (бит ввода), и строка придёт с его ником и сроком. Второй раз её не
## показываем.
func _echoed_refusal(why: String, m) -> bool:
	return net_role == NetRole.OWNER and why != "" and m is MachineBase and why == NetLapse.dismantle_pack(m, self)


## Можно ли снять постройку m и вернуть её в инвентарь: не кампанийная и не
## тайник руин, сундук — пустой (полный сначала открывают).
func _can_dismantle(m) -> bool:
	if m == null or not is_instance_valid(m) or m.is_queued_for_deletion():
		return false
	if bool(m.permanent):
		return false
	if m is Chest and not _chest_empty(m):
		return false
	if m is MachineBase and (m as MachineBase).pickup_denied_for(self) != "":
		return false
	return true


## Пуст ли сундук (ни одного предмета). У клиента — по слову хоста (Chest.is_empty).
func _chest_empty(m) -> bool:
	return (m as Chest).is_empty()


## Прокси героя клиента у чужой постройки на выделенном сервере (Ф5, NetLapse.dismantle_barred):
## почему её не снять ("" — не тот случай). Клиент целится в неё и копит удержание E, как у своей
## (прежний клиент — потому что не знает, чья она; нынешний — по метке хоста, net_keeper, тоже
## здесь: так у него и у прокси одна цель). Прокси целится туда же — иначе снял бы соседнюю
## постройку, о которой клиент и не думал, — и по концу удержания говорит, почему нет; клиент сам
## этого не говорит (_echoed_refusal). Причины, которые клиент видит сам (чужой прилавок, нора с
## червём, запертый сундук), сюда не идут: у него на них нет ни цели, ни отсчёта.
func _held_refusal_of(m) -> String:
	if not (net_role == NetRole.PROXY or net_role == NetRole.OWNER) or not (m is MachineBase) or not is_instance_valid(m) \
			or m.is_queued_for_deletion():
		return ""
	if bool(m.permanent) or (m is Chest and not _chest_empty(m)) or not inv.selected_stack().is_empty():
		return ""
	var why: String = NetLapse.dismantle_pack(m, self)
	return why if why != "" and (m as MachineBase).pickup_denied_for(self) == why else ""


## Что E сделает с объектом в клетке c (пусто — ничего или далеко).
## allow_dismantle — искать цель разбора: в поиске «ближайшего» разбор не
## участвует, чтобы не отбирать E у сундука и терминала.
func _target_at(c: Vector2i, pos: Vector2, allow_dismantle: bool = true) -> Dictionary:
	if c.x < 0:
		return {}
	var m = World.machines.get(c)
	if m != null and is_instance_valid(m) and not m.is_queued_for_deletion():
		var mp: Vector2 = m.global_position
		var d: float = mp.distance_to(pos)
		var sel: ItemStack = inv.selected_stack()
		var tg: Dictionary = {"cell": c, "node": m, "pos": mp}
		if _hand_mends() and (m.hp < m.max_hp or bool(m.get("raid_stopped"))) and d < E_STATION:
			tg["kind"] = ET_REPAIR
		elif m is Burner and d < E_MACHINE:
			tg["kind"] = ET_BURNER
		elif m is SkiRental and d < Balance.RENT_REACH:
			tg["kind"] = ET_RENTAL
		elif (m is Neuron or m is LightScreen) and d < E_MACHINE:
			# Нейрон (docs/logic.md, пакет 4): E — окно весов и уроков. Снять — [X]. Экран — так же:
			# E — окно букв и точек.
			tg["kind"] = ET_NEURON
		elif m is ClockworkConsole and d < E_MACHINE and Game.fair.sites.scheme_at(c) < 0:
			# Пульт заводного котика (docs/clockwork.md): E — окно ленты. Снять — [X].
			tg["kind"] = ET_CONSOLE
		elif m is FishPail and d < E_MACHINE and Game.fair.heist.open_for(self, c):
			# Ночная вылазка (ADR-034): копилка соседа, с которым идёт вражда.
			tg["kind"] = ET_HEIST
		elif m is FishPail and d < E_MACHINE:
			# Копилка (docs/workers.md): E — положить рыбки из своего кошелька. Снять — [X].
			tg["kind"] = ET_PAIL
		elif m is CatStatue and d < E_MACHINE:
			# Памятник: E — отлить следующую ступень за свои рыбки, у чужого — потереть нос. Снять — [X].
			tg["kind"] = ET_STATUE
		elif m is Workplace and d < E_MACHINE:
			# Рабочее место: E — погладить работника и узнать, чем он занят. Снять — [X]:
			# удержание E не разбирает, чтобы работник не съехал случайно.
			tg["kind"] = ET_WORKPLACE
		elif (m is Stall or m is MailPad or m is KeeperPost) and d < E_MACHINE:
			# Прилавок (docs/workers.md § 8): E — отдать покупателю товар из рюкзака. Почтовая
			# площадка (§ 5): E — забрать рыбки, узнать заказы. Снять — [X].
			tg["kind"] = ET_STALL
		elif m is Dispenser and not sel.is_empty() and sel.id == IDs.I.FLOWER and d < E_MACHINE:
			# Цветок в лапе у раздатчика: E — повязать цветок (раздатчик дарит) или снять его (Ф3).
			tg["kind"] = ET_GIFT
		elif d < E_MACHINE and Game.fair.sites.scheme_at(c) >= 0:
			# Схема соседа (ADR-034): E открывает её страницу в тетради, а режим датчика, цвет огонька
			# и ленту котика чужого двора не меняет.
			tg["kind"] = ET_SCHEME
		elif m.has_method("logic_hint") and d < E_MACHINE:
			# Логика на лучах (docs/logic.md): E — переключить; забрать — [X].
			tg["kind"] = ET_LOGIC
		elif m is Accumulator and d < E_MACHINE:
			tg["kind"] = ET_ACCUMULATOR
		elif m is Siren and d < E_MACHINE:
			tg["kind"] = ET_SIREN
		elif m is Pharos and not sel.is_empty() and sel.id == IDs.I.LENS and d < E_MACHINE \
				and not bool(m.get("lens")):
			tg["kind"] = ET_LENS
		elif m is Pharos and d < E_MACHINE and int(m.get("color")) == Beams.Y \
				and bool(m.get("active")):
			# Прожектор — отдельная команда E. Линза выше: с ней в руке E вставляет,
			# а не гасит свет. Неактивный маяк сюда не попадает — его можно разобрать.
			tg["kind"] = ET_PHAROS
		elif m is SporeBed and int(m.get("tray")) > 0 and d < E_MACHINE:
			tg["kind"] = ET_SPORE_BED
		elif m is Press and m.out_buf > 0 and d < E_MACHINE:
			tg["kind"] = ET_PRESS
		elif m is CatBed and d < CatBed.REACH:
			# Лежанка: E — поспать. Снять — [X].
			tg["kind"] = ET_BED
		elif m is StorageBoard and d < E_MACHINE:
			# Доска склада: E — окно склада (список груза, «Построить котолёт»). Снять — [X].
			tg["kind"] = ET_STORAGE
		elif m is Chest and d < E_MACHINE:
			# Сундук открывается всегда — и пустой (отзыв: «поставили сундук, а положить
			# в него ничего нельзя»: пустой был только целью разбора). Забрать — [X].
			tg["kind"] = ET_CHEST
		elif not sel.is_empty() and d <= E_STATION and not (m is Chest or m is Burner) \
				and m.input_accepts(sel.id):
			tg["kind"] = ET_LOAD
		elif m is RainbowCore and d < E_BEACON:
			# Запуск ядра важнее разбора: пустая рука у ядра держит E 3 с.
			tg["kind"] = ET_BEACON
		elif allow_dismantle and d < E_MACHINE and sel.is_empty() \
				and (_can_dismantle(m) or _held_refusal_of(m) != ""):
			tg["kind"] = ET_DISMANTLE
			tg["item"] = MachineBase.machine_item_id(m.kind)
		else:
			return {}
		return tg
	# Пустая клетка лагеря ядро не запускает: запуск — только у постройки RainbowCore.
	if World.terminals.has(c):
		var tp: Vector2 = World.cell_to_world(c)
		if tp.distance_to(pos) >= E_TERMINAL:
			return {}
		# Питания нет (#170): терминал читается без ТЭЦ.
		return {"kind": ET_TERMINAL, "cell": c, "node": null, "pos": tp}
	return {}


## E — взаимодействие. fresh — первый кадр нажатия (подсказки — один раз на нажатие).
func _do_interact(dt: float, fresh: bool = true) -> void:
	var tg: Dictionary = interact_target()
	var kind: String = String(tg.get("kind", ""))
	var cell: Vector2i = tg.get("cell", Vector2i(-1, -1))
	if fresh and kind != "":
		note_team_play()
		_reach_for(cell)
	# Держать E копит отсчёт только у одной цели: отошёл к другой — заново.
	if (kind != ET_TERMINAL and kind != ET_BEACON) or cell != _task_cell:
		task_progress = 0.0
		_task_cell = cell if kind == ET_TERMINAL or kind == ET_BEACON else Vector2i(-1, -1)
	# Ремонт: E с хламом в хотбаре по повреждённой машине (§ 4.4) — пока E зажата.
	if kind == ET_REPAIR:
		_repair(tg["node"])
		return
	# Нажатие уже отработало (терминал, ремонт): до отпускания E — ничего больше.
	if _e_used:
		return
	match kind:
		ET_TERMINAL:
			task_progress += dt / 2.2
			if task_progress >= 1.0:
				task_progress = 0.0
				_read_terminal(cell)
		ET_BEACON:
			# Удержание у ядра — только запуск. Разбор ниже не трогает ядро:
			# порог разбора 0.9 с, запуск копится 3 с. Причина — один тост.
			# Дуг не хватает — запускать нечего: E сразу говорит, какая дуга следующая и как
			# её зажечь. Раньше короткое E молчало, а после трёх секунд ядро только перечисляло
			# цвета («долго не мог понять, как включить ядро на полную», декабрь 2026).
			if not Game.in_mission() and Net.is_authority() and Game.core_placed() and not Game.relay_active \
					and Game.core_next_arc() >= 0:
				if fresh:
					_notify(Game.core_arc_help(), Game.RELAY_COLOR, IDs.I.RAINBOW_CORE)
				_e_used = true
				return
			task_progress += dt / 3.0
			if task_progress >= 1.0:
				task_progress = 0.0
				if not Game.try_finish(self):
					_say_core_blocked()
			return
		ET_SPORE_BED, ET_PRESS:
			if fresh:
				tg["node"].interact(self)
			_e_used = true
			return
		ET_WORKPLACE, ET_STALL:
			if fresh:
				tg["node"].interact(self)
			_e_used = true
			return
		ET_LOGIC:
			# Одно нажатие — одно переключение: держать E рычаг не дёргает. Держать
			# дольше DISMANTLE_HOLD пустой рукой — разобрать, как горелку (ниже).
			if fresh:
				tg["node"].interact(self)
		ET_BURNER, ET_ACCUMULATOR, ET_SIREN:
			# Горелка: топливо — топка, пустая рука — рубильник (#164);
			# накопитель: рубильник «копить / отдавать» (#166);
			# сирена: E при полном заряде гонит фантомов (#172);
			tg["node"].interact(self)
		ET_DOOR:
			# Закрытая — обычная твёрдая клетка, открытая — проход. set_tile сам
			# помечает луч и сетку пути. Не _set_airlock: тот путь луч не трогает.
			if fresh:
				_toggle_door(cell)
		ET_CAT:
			# Герой клиента говорит командой InvOp.TALK (жителя выбрал клиент): у хоста
			# свои котики гуляют иначе, и E прокси попадало мимо.
			if fresh and net_role != NetRole.PROXY:
				_talk_to(tg)
			_e_used = true
			return
		ET_GIANT:
			var g = tg.get("node")
			if fresh and g != null and is_instance_valid(g) and not bool(g.get("net_puppet")):
				var line: String = g.pet(self)
				if line != "":
					_notify(line, Color(1.0, 0.85, 0.9))
			_e_used = true
			return
		ET_WORM:
			# Угощает тот, кто считает червя (хост, одиночная): у клиента он марионетка.
			var wm = tg.get("node")
			if fresh and wm != null and is_instance_valid(wm) and not bool(wm.get("net_puppet")):
				var fed: String = wm.feed(self)
				if fed != "":
					_notify(fed, Color(1.0, 0.85, 0.9), IDs.I.WORM_BURROW)
			_e_used = true
			return
		ET_BELL:
			# Звон слышат все рядом (хост рассылает звук героя); качается колокольчик и просыпается
			# Пушок у того, кто считает героя. Свой вид клиента — _talk_input.
			if fresh:
				_ring_bell(tg.get("node"))
			_e_used = true
			return
		ET_HEIST:
			# Считает хост: у клиента это ввод, рыбку снимает его прокси.
			if fresh:
				Game.fair.heist.press(self, tg["node"])
			_e_used = true
			return
		ET_BALL:
			# Забирает тот, кто считает мячик (хост, одиночная): у клиента он марионетка.
			var ball = tg.get("node")
			if fresh and ball != null and is_instance_valid(ball) and not bool(ball.get("net_puppet")):
				if ball.take(self):
					_sfx_here("pickup", -8.0, 1.3)
				else:
					_bag_full_note()
			_e_used = true
			return
		ET_PLANT:
			if fresh:
				var plant_i: int = int(tg.get("plant", -1))
				var said: String = Game.plant_pick(self, plant_i)
				if said != "":
					_notify(said, Color(0.75, 1.0, 0.7))
					# Коровка-котик (#1216) отвечает низким «му-мяу», остальное — шорох в лапах.
					var moo: bool = plant_i >= 0 and plant_i < World.plants.size() and is_instance_valid(World.plants[plant_i]) \
							and String((World.plants[plant_i] as Plant).kind) == "cow"
					_sfx_here("cat_meow" if moo else "pickup", -8.0, 0.55 if moo else 1.2)
			_e_used = true
			return
		ET_LENS:
			if fresh:
				tg["node"].insert_lens(self)
		ET_GIFT:
			# Считает хост: у клиента это ввод, цветок повяжет его прокси (Dispenser.tie_gift).
			if fresh:
				tg["node"].tie_gift(self)
		ET_PHAROS:
			# Рубильник прожектора. Сам маяк зовёт Game.notify — здесь только вызов.
			if fresh:
				tg["node"].interact(self)
		ET_CHEST:
			# Сундук — через сетевую обёртку: у прокси окно открывает владелец (MP-G).
			# Одно нажатие — одно открытие: окно закрыли, а E ещё зажата — сундук не
			# распахивается снова.
			_open_chest(tg["node"])
			_e_used = true
			return
		ET_STORAGE, ET_GONDOLA, ET_RENTAL, ET_NEURON, ET_CONSOLE, ET_PAIL, ET_STATUE, ET_SCHEME:
			# Окно склада и гондолу (сесть, выйти) решает вид героя: здесь E только
			# занята, чтобы удержание не разобрало доску или опору рядом.
			_e_used = true
			return
		ET_BED:
			# Лежанка: уснуть (считает тот, кто считает сон, — свой герой или прокси).
			if fresh:
				sleep_on_bed((tg["node"] as CatBed).sleep_spot())
			_e_used = true
			return
		ET_GRAVE:
			if fresh:
				_grave_interact(int(tg.get("grave", -1)))
			_e_used = true
			return
		ET_FOUNTAIN:
			if fresh:
				_fountain_interact(tg["node"])
			_e_used = true
			return
		ET_LOAD:
			# Станок — закинуть предмет из хотбара.
			var sel: ItemStack = inv.selected_stack()
			# Имя — до того, как стопка уйдёт из лапы: у опустевшей ячейки предмета уже нет,
			# и строка выходила «Загружено: —».
			var load_name: String = DB.item_name(sel.id)
			var left: int = tg["node"].receive_item(sel.id, sel.count)
			if left < sel.count:
				inv.remove_at(inv.selected, sel.count - left)
				_sfx_here("place", -12.0)
				_notify(Tr.pack("Загружено: %s", [Tr.word(load_name)]), Color(0.7, 0.9, 1.0))
	# Разбор постройки (DISMANTLE): удержание E с пустой рукой снимает машину и
	# возвращает её предмет в инвентарь. Отпустил раньше — ничего не разобрано.
	var dm: MachineBase = _dismantle_node(tg, kind)
	# Прокси у чужой постройки (Ф5): клиент копит удержание, как у своей, — копим и мы, а по его
	# концу говорим, почему её не снять. Один отказ на одно нажатие.
	var refused: String = _held_refusal_of(tg.get("node")) if dm == null and kind != ET_CHEST else ""
	if dm != null or refused != "":
		if cell != _dismantle_cell:
			_dismantle_cell = cell
			_dismantle_t = 0.0
		_dismantle_t += dt
		task_progress = clampf(_dismantle_t / DISMANTLE_HOLD, 0.0, 1.0)
		if _dismantle_t >= DISMANTLE_HOLD:
			_dismantle_t = 0.0
			task_progress = 0.0
			if dm != null:
				_dismantle(dm)
			else:
				if not _echoed_refusal(refused, tg.get("node")):
					_notify(refused, Color(1.0, 0.6, 0.5))
				_e_used = true
		return
	_dismantle_t = 0.0
	_dismantle_cell = Vector2i(-1, -1)


## Машина под целью E, которую можно разобрать удержанием E. Полный сундук —
## нет (его сначала открывают); кампанийные постройки — нет.
func _dismantle_node(tg: Dictionary, kind: String) -> MachineBase:
	if kind == ET_CHEST:
		return null
	var node = tg.get("node")
	if not (node is MachineBase):
		return null
	var m: MachineBase = node
	if not is_instance_valid(m) or m.is_queued_for_deletion():
		return null
	if not _can_dismantle(m):
		return null
	if not inv.selected_stack().is_empty():
		return null
	return m


## Ядро не запустилось. Этапы, дуги и детали уже сказал Game.try_finish —
## и сам положил их в журнал. Здесь — только молчаливые отказы: не хост,
## отсчёт уже идёт, ядра нет. Через _notify, не Game.notify: линт mp_feedback
## пускает обратную связь только через обёртки, а для локального героя
## _notify и есть Game.notify (HUD._on_note ← Game.notification).
func _say_core_blocked() -> void:
	if not Net.is_authority():
		_notify("Запуск считает хост", Color(1.0, 0.6, 0.4))
		return
	if Game.relay_active:
		_notify("Отсчёт уже идёт", Color(0.4, 1.0, 0.8))
		return
	if not Game.core_placed():
		_notify("Ядро не стоит", Color(1.0, 0.6, 0.4))


## Имя героя в записи могилки (Graves): ник, а в своей игре без ника — ник профиля.
func grave_nick() -> String:
	return nick if nick != "" else String(Net.local_profile.get("nick", "Котик"))   # i18n: нет — имя в записи могилки: данные, как ник


## X с могилкой в лапах (перенос, #1528; считает тот, у кого герой — одиночная игра, хост):
## поставить её у клетки cell. false — в лапах могилки нет.
func _grave_put(cell: Vector2i) -> bool:
	if not Net.is_authority():
		return false
	var held: int = World.grave_carried(grave_nick())
	if held < 0:
		return false
	var at: Vector2i = Graves.ground_at(cell)
	if at.x < 0:
		_notify("Сюда могилку не поставить: нужна свободная клетка над землёй", Color(1.0, 0.75, 0.55))
		return true
	var name: String = String(World.graves[held]["nick"])
	World.grave_put(held, at)
	_notify(Tr.pack("Могилка %s встала на новое место", [name]), Color(0.9, 0.88, 1.0))
	_sfx_here("place", -8.0, 0.8)
	return true


## X, а постройки под курсором нет: взять в лапы могилку, на которую навели, иначе ту, о
## которой сейчас плашка («[X] — перенести»: E героя про неё). false — могилки рядом нет.
func _grave_take(cell: Vector2i) -> bool:
	if not Net.is_authority():
		return false
	var gi: int = World.grave_near(World.cell_to_world(cell), Graves.REACH)
	return _grave_lift(gi) if gi >= 0 else _grave_take_near()


## Взять могилку, о которой плашка: курсор при этом где угодно.
func _grave_take_near() -> bool:
	if not Net.is_authority():
		return false
	var tg: Dictionary = interact_target()
	if String(tg.get("kind", "")) != ET_GRAVE:
		return false
	return _grave_lift(int(tg.get("grave", -1)))


## X, а курсор дальше, чем дотягиваются лапы: с могилкой в лапах — «Далеко», как у постройки;
## без неё — взять ту, о которой плашка.
func _grave_x_far() -> void:
	if not Net.is_authority():
		return
	if World.grave_carried(grave_nick()) >= 0:
		_notify(DENY_FAR, Color(1.0, 0.6, 0.5))
	else:
		_grave_take_near()


## Взять могилку gi в лапы: в своей игре — любую, в игре по сети — только свою (Graves.may_move).
## false — такой могилки нет.
func _grave_lift(gi: int) -> bool:
	if gi < 0 or gi >= World.graves.size():
		return false
	var who: String = grave_nick()
	if not Graves.may_move(World.graves[gi], who):
		_notify("Это могилка другого котика: в игре по сети переносят только свою", Color(1.0, 0.6, 0.5))
		return true
	World.grave_lift(gi, who)
	var whose: String = String(World.graves[gi]["nick"])
	if uses_touch():
		_notify(Tr.pack("Могилка %s в лапах: тапни по земле — поставить на новое место", [whose]), Color(0.9, 0.88, 1.0))
	else:
		_notify(Tr.pack("Могилка %s в лапах: [X] у земли — поставить на новое место", [whose]), Color(0.9, 0.88, 1.0))
	_sfx_here("pickup", -10.0, 0.9)
	return true


## Явный забор своей машины (X или тап по плашке «Забрать»).
## Пустая рука не нужна. Постоянная постройка базы и непустой сундук остаются
## на месте — игроку говорят, почему. true — команда обработана. Могилка (Graves, #1528):
## с ней в лапах X ставит её; постройки под курсором нет, а могилка рядом — X берёт её.
func _try_pickup(cell: Vector2i) -> bool:
	if _grave_put(cell):
		return true
	# Гондола под курсором (канатка): пустую — в рюкзак.
	if World.cableway != null and not World.machines.has(cell):
		var cab: Dictionary = World.cableway.cabin_near(World.cell_to_world(cell), 0.0)
		if not cab.is_empty():
			if World.cableway.riders(cab) > 0:
				_notify("В гондоле кто-то едет", Color(1.0, 0.6, 0.5))
				return true
			World.cableway.remove_cabin(int(cab["id"]))
			var left: int = inv.add(IDs.I.GONDOLA, 1)
			if left > 0:
				ItemEntity.drop(IDs.I.GONDOLA, left, global_position)
			_sfx_here("pickup", -10.0, 1.1)
			_notify("Забрано: гондола", Color(0.8, 0.9, 0.75))
			return true
	var m = World.machines.get(cell)
	if m == null or not is_instance_valid(m) or m.is_queued_for_deletion():
		return _grave_take(cell)
	if bool(m.permanent):
		# Машину соседа по миру (KeeperPost, MachineBase.kept) забрать нельзя, но крутить и
		# настраивать можно: об этом и говорим.
		_notify(Tr.pack("Это штука соседа: забрать нельзя, а покрутить и настроить — можно") if bool(m.get("kept"))
				else Tr.pack("Это постройка базы — её нельзя забрать"), Color(1.0, 0.6, 0.5))
		return true
	if m is Chest and not _chest_empty(m):
		_notify(_chest_full_text(m), Color(1.0, 0.6, 0.5), MachineBase.machine_item_id(String(m.kind)))
		return true
	var denied: String = (m as MachineBase).pickup_denied_for(self) if m is MachineBase else ""
	if denied != "":
		if not _echoed_refusal(denied, m):
			_notify(denied, Color(1.0, 0.6, 0.5))
		return true
	if not _can_dismantle(m):
		return false
	_dismantle(m)
	return true


## Сундук или ящик червя с вещами не забирается: что сделать сначала (теми же словами,
## что и подсказка _tip_pickup).
func _chest_full_text(m) -> String:
	var name: String = Tr.word(DB.item_name(MachineBase.machine_item_id(String(m.kind))))
	if uses_touch():
		return Tr.pack("%s не пуст: открой [E] и вынь всё — над хотбаром появится кнопка «Забрать»", [name])
	return Tr.pack("%s не пуст: открой [E] и вынь всё, потом наведи и нажми X", [name])


## ЛКМ (на телефоне — тап) по своей машине: подсказать, как её забрать (X или кнопка
## «Забрать» над хотбаром). Сундук и ящик червя с вещами — что сначала их надо
## опустошить: на телефоне иначе не узнать, почему кнопки «Забрать» нет.
func _tip_pickup(cell: Vector2i) -> void:
	if _pickup_tip_t > 0.0 and cell == _pickup_tip_cell:
		return
	var m = World.machines.get(cell)
	if m == null or not is_instance_valid(m) or m.is_queued_for_deletion() or bool(m.permanent):
		return
	if m is MachineBase and (m as MachineBase).pickup_denied_for(self) != "":
		return
	var full: bool = m is Chest and not _chest_empty(m)
	if not full and not _can_dismantle(m):
		return
	_pickup_tip_t = PICKUP_TIP_GAP
	_pickup_tip_cell = cell
	var name: String = Tr.word(DB.item_name(MachineBase.machine_item_id(String(m.kind))))
	var touch: bool = uses_touch()
	if full and touch:
		_notify(Tr.pack("Забрать «%s»: открой [E] и вынь всё — над хотбаром появится кнопка «Забрать»", [name]),
				Color(1.0, 0.85, 0.45))
	elif full:
		_notify(Tr.pack("Забрать «%s»: открой [E] и вынь всё, потом наведи и нажми X", [name]), Color(1.0, 0.85, 0.45))
	elif touch:
		_notify(Tr.pack("Забрать «%s»: кнопка «Забрать» над хотбаром", [name]), Color(1.0, 0.85, 0.45))
	else:
		_notify(Tr.pack("Забрать «%s»: наведи и нажми X", [name]), Color(1.0, 0.85, 0.45))


## Стартовый набор кладётся молча: девять «новых находок» разом — стена текста.
var quiet_finds: bool = false


## Новая находка: одна строка, что это и зачем (ItemNotes). Раньше предмет приходил в
## рюкзак одним именем — «Хлам», «Линза», «Чешуйка червя», — и что с ним делать, игра
## не говорила. Шкатулка молчит: она тут же открывается и говорит сама.
func _say_find(id: int) -> void:
	if quiet_finds or id == IDs.I.BLACK_BOX:
		return
	var line: String = ItemNotes.first_line_pack(id)
	if line != "":
		_notify(line, Color(0.85, 0.92, 1.0), id)


## Первые элитры забега: сказать, как раскрыть крылья (ПК и телефон по-разному).
## Владелец клиента подсказку получает от своего прокси на хосте — сам молчит.
func _on_item_first_seen(id: int) -> void:
	if net_role == NetRole.OWNER or net_role == NetRole.PUPPET:
		return
	if id != IDs.I.ELYTRA and id != IDs.I.FIREWORK:
		_say_find(id)
		return
	var touch: bool = uses_touch()
	if id == IDs.I.FIREWORK:
		if has_elytra():
			_notify(Tr.pack("Фейерверк! В полёте на элитрах — %s: рывок вверх. С земли — взлёт",
					[Tr.word("кнопка «Ракета»") if touch else "F"]), Color(1.0, 0.82, 0.55), IDs.I.FIREWORK)
		else:
			_notify(Tr.pack("Фейерверк! %s — салют. С элитрами он поднимет в небо",
					[Tr.word("Кнопка «Ракета»") if touch else "F"]), Color(1.0, 0.82, 0.55), IDs.I.FIREWORK)
		return
	if touch:
		_notify("Элитры! В прыжке нажми прыжок ещё раз — полетишь", Color(0.85, 0.78, 1.0), IDs.I.ELYTRA)
	else:
		_notify("Элитры! В прыжке нажми пробел ещё раз — полетишь. W — вверх, S — пике",
				Color(0.85, 0.78, 1.0), IDs.I.ELYTRA)
	# Рецепт фейерверка открылся вместе с элитрами (DB, reveal "elytra").
	_notify("Новый рецепт: фейерверк (уголь + цветок) — поднимет тебя в небо",
			Color(1.0, 0.82, 0.55), IDs.I.FIREWORK)


## Разобрать постройку: предмет вернётся в инвентарь (нет места — под ноги).
func _dismantle(m: MachineBase) -> void:
	var had_lens: bool = m is Pharos and bool(m.get("lens"))
	# Выросшая копилка возвращается вместе с копилками, что в неё вложили.
	var count: int = (m as FishPail).level if m is FishPail else 1
	if m is FishPail:
		(m as FishPail).loot(self)   # ничья копилка (хозяин не вернулся в срок): рыбки — тому, кто снял
	elif m is CatStatue:
		(m as CatStatue).loot(self)
	var item: int = m.dismantle()
	if item == IDs.I.NONE:
		return
	var left: int = inv.add(item, count)
	var dropped: bool = left > 0
	if dropped:
		ItemEntity.drop(item, left, global_position)
	else:
		_select_item(item)
	# Линза маяка (#172) возвращается вместе с башней, не остаётся в корпусе.
	if had_lens:
		var lens_left: int = inv.add(IDs.I.LENS, 1)
		if lens_left > 0:
			ItemEntity.drop(IDs.I.LENS, lens_left, global_position)
	_sfx_here("pickup", -10.0, 1.1)
	var back: String = Tr.word(DB.item_name(item))
	if count > 1:
		back = Tr.pack("%s × %d", [back, count])
	if had_lens:
		back = Tr.pack("%s и линза", [back])
	if dropped:
		_notify(Tr.pack("Рюкзак полон — %s у ног", [back]), Color(1.0, 0.85, 0.45))
	else:
		_notify(Tr.pack("Забрано: %s", [back]), Color(0.8, 0.9, 0.75))
	_arm_touch_build(item)


## Выбрать в хотбаре слот, где лежит предмет (после забора — сразу в руке).
func _select_item(item: int) -> void:
	for i in mini(inv.hotbar_size, inv.slots.size()):
		if inv.slots[i].id == item:
			inv.selected = i
			return


## На телефоне забранный предмет сразу ставится следующим тапом.
func _arm_touch_build(item: int) -> void:
	if net_role == NetRole.PROXY or not uses_touch():
		return
	var tc: Node = get_tree().get_first_node_in_group("touch_controls")
	if tc == null or not bool(tc.get("enabled")):
		return
	if DB.item_place(item) == "":
		return
	# Короткий тап ещё пульсирует. Не дать ему тут же поставить машину обратно.
	tc.set("_world_ghost", 0)
	tc.set("_world_spent", true)
	tc.set("aim_cell", Vector2i(-9999, -9999))
	tc.set("build_mode", true)


## Терминал отработал (#169): глава журнала этого места, а в чужом краю — кусочек письма (ADR-039),
## следующий чертёж (если они ещё не кончились) и подарок на пол перед терминалом.
func _read_terminal(t: Vector2i) -> void:
	var chapter: int = int(World.terminal_chapters.get(t, -1))
	World.terminals.erase(t)
	World.set_tile(t.x, t.y, IDs.T.PANEL)
	_e_used = true
	Game.complete_task()
	var said: int = Tech.read_terminal(chapter)
	if said == Tech.Page.CHAPTER or said == Tech.Page.LETTER:
		PlayDiary.act(self, "read", Tech.read_chapters.back())   # дневник прогона: дошла ли история
	var bp: int = Game.give_next_blueprint()
	var gift: Array = World.terminal_gift(chapter) if chapter >= 0 else []
	var drop_at: Vector2 = global_position + Vector2(0.0, -10.0)
	for e in gift:
		ItemEntity.drop(int(e[0]), int(e[1]), drop_at)
	_sfx_here("craft", -6.0)
	_announce_terminal(chapter, said, bp, gift)
	_net_terminal_read(chapter, said, bp)   # СЕТЬ (ADR-002 § 4.7): терминал — один раз на команду


## Уведомление терминала: место, что он рассказал (said — Tech.Page), чертёж (если выдан) и подарок.
## Кольцо не рисуем: цвет кольца сеть не несёт, а импульс Q занимает свой FX.
func _announce_terminal(chapter: int, said: int, blueprint_id: int, gift: Array) -> void:
	var place: String = Lore.place_note(chapter)
	var where: String = Tr.pack("Терминал «%s»", [place]) if place != "" else Tr.word("Терминал")
	if blueprint_id >= 0:
		var label: String = Game.blueprint_label(Game.blueprint_name(blueprint_id))
		_notify(Tr.pack("Чертёж: %s", [Tr.word(label)]), Color(0.45, 0.9, 1.0))
	_notify(Tr.pack("%s: %s.", [where, _terminal_got(said, blueprint_id)]), Color(0.4, 0.95, 0.6))
	if said == Tech.Page.NOTE:
		_notify(Tr.pack("Записка: «%s»", [String(Tech.fragments.back())]), Color(0.95, 0.9, 0.72))
	if not gift.is_empty():
		var parts: Array = []
		for e in gift:
			parts.append(Tr.pack("%s ×%d", [Tr.word(DB.item_name(int(e[0]))), int(e[1])]))
		_notify(Tr.pack("Подарок: %s", [Tr.join(parts)]), Color(0.85, 0.8, 0.45))


## Что дал терминал: «кусочек письма, чертёж и подарок» — для своего уведомления и для команды.
func _terminal_got(said: int, blueprint_id: int) -> String:
	var page: String = ""
	match said:
		Tech.Page.CHAPTER:
			page = Tr.word("глава журнала")
		Tech.Page.LETTER:
			page = Tr.word("кусочек письма")
		Tech.Page.NOTE:
			page = Tr.word("записка")
	if page == "":
		return Tr.word("чертёж и подарок") if blueprint_id >= 0 else Tr.word("подарок")
	return Tr.pack("%s, чертёж и подарок", [page]) if blueprint_id >= 0 else Tr.pack("%s и подарок", [page])


## Ремонт хламом: +Balance.REPAIR_PER_SCRAP HP машине-цели E (ET_REPAIR) за
## единицу, пока E зажата — раз в REPAIR_GAP.
func _repair(best: MachineBase) -> void:
	if _repair_cd > 0.0:
		return
	_repair_cd = REPAIR_GAP
	_e_used = true
	best.hp = minf(best.max_hp, best.hp + Balance.REPAIR_PER_SCRAP)
	if best.has_method("raid_restart"):
		best.raid_restart()
	best.anim = 1.0
	best.queue_redraw()
	inv.remove_at(inv.selected, 1)
	_sfx_here("place", -10.0, 1.2)
	_fx(NetCodec.Fx.CHIP_REPAIR, World.cell_to_world(best.cell))
	_notify(Tr.pack("Ремонт: %s %d/%d", [Tr.word(DB.item_name(MachineBase.machine_item_id(best.kind))),
			int(best.hp), int(best.max_hp)]), Color(0.7, 0.95, 0.7))


func collect(item_id: int, count: int, memory: int = 0) -> int:
	var feathers: int = inv.count_of(IDs.I.FEATHER) if item_id == IDs.I.FEATHER else 0
	var left: int = inv.add(item_id, count, memory)
	if left < count:
		_sfx_here("pickup", -16.0, randf_range(0.95, 1.15))
	if left > 0:
		_bag_full_note()
	if item_id == IDs.I.FEATHER:
		_feather_dozen(feathers)
	return left


## Подобрал перо — и их стала дюжина: сказать, что из дюжины шьют элитры (рецепт лапками,
## ADR-025 § 10). Один раз на каждый набор — когда счёт перешёл черту; before — сколько перьев
## было до этой находки. Тому, у кого элитры уже есть, не говорим: рецепт он видит и так, а
## перья тратит на полёт. Говорит тот, кто считает героя (collect зовёт он же).
func _feather_dozen(before: int) -> void:
	var need: int = Balance.ELYTRA_FEATHERS
	if before >= need or inv.count_of(IDs.I.FEATHER) < need or has_elytra() or Game.creative:
		return
	_notify(FEATHER_DOZEN, FEATHER_COLOR, IDs.I.ELYTRA)


## Рюкзак полон, а предмет рядом лежит: подсказать, что делать (не чаще раза в 20 с).
## И что с предметом будет: он ждёт на земле без срока (ItemEntity.keep) — можно спокойно
## идти к сундуку и вернуться.
var _bag_note_t: float = -1.0e9


func _bag_full_note() -> void:
	if Game.game_time - _bag_note_t < 20.0:
		return
	_bag_note_t = Game.game_time
	PlayDiary.act(self, "full")   # дневник прогона: мешает ли полный рюкзак
	var more: String = Tr.word(" или выучи «Большой рюкзак» (пауза → «Навыки котика»)") if inv.open < inv.size else ""
	_notify(Tr.pack("Рюкзак полон: что не влезло, подождёт на земле. Сложи лишнее в сундук%s.", [more]), Color(1.0, 0.8, 0.45))


func damage(amount: float, knock: Vector2, cause: String = "") -> void:
	if invuln > 0.0 or dead or not _net_takes_damage():   # СЕТЬ: урон считает хост
		return
	if indoors():
		return   # в гостях безопасно: у прокси хоста нет «запаса» из _integrate_house (#949)
	if Game.creative:
		return   # мастерская (ADR-011): ничего не грозит — ни лава, ни падение, ни тени
	if UI.focus_hold.spare(self):
		return   # у игры никого: мир встал и ждёт (FocusHold)
	if cause != "":
		last_cause = cause   # для надписи на могилке (Graves)
	hp -= amount
	PlayDiary.act(self, "hurt", cause)
	invuln = 0.6
	if sleeping:
		wake_up(false)
		_notify("Ай! Котика разбудили", Color(1.0, 0.7, 0.6))
	vel += knock
	# Урон при приземлении не прерывает движение, в том числе катание с разгона.
	var stun: float = 0.0 if cause == "fall" else HIT_STUN
	if stun > 0.0:
		_stun = stun
		reactions.dizzy()
	_hit_flash = HIT_FLASH
	_shake = HIT_SHAKE
	_feedback_hit(knock, stun)
	if hp <= 0.0 and not _spare_life():
		_die()


# ------------------------------------------------- СМЕРТЬ (ADR-001 § 4.8)
## Смерть: хотбар падает мешком на месте смерти, основной инвентарь остаётся.
## Что дальше — респаун или конец забега (--hardcore) — решает main.gd по died.
func _die() -> void:
	_team_at = -INF
	hp = 0.0
	dead = true
	gliding = false
	bird_end()   # птичкой не погибают: перо гаснет вместе с героем (ADR-025)
	_reset_forms()   # и никем другим: зелье, смесь и чары кончаются вместе с героем (ADR-029)
	_prank_tick()
	sleeping = false
	sleep_bed = false
	riding = -1   # погиб в гондоле — дома он уже не седок, иначе его тут же вернуло бы в неё
	vel = Vector2.ZERO
	task_progress = 0.0
	mining_progress = 0.0
	Game.stats_deaths += 1
	if Net.is_authority():
		_rent_on_death()   # прокатное — в прокат, свои прокаты — ничьи (docs/ski.md)
	_net_own_bag(drop_hotbar_bag())   # СЕТЬ (ADR-002 § 4.7): мешок — сначала владельцу
	# Могилка на месте гибели — своя у каждого места (Graves). Ставит тот, кто считает урон.
	# Нёс другую могилку (перенос, #1528) — она встаёт здесь же.
	if Net.is_authority() and not Game.in_mission():
		var who: String = grave_nick()
		World.grave_drop(who, global_position)
		World.add_grave(Graves.make(global_position, who, Avatar.resolve(look, Profile.Look.COLOR),
				Game.day_number, last_cause))
	death_cause = last_cause
	last_cause = ""
	queue_redraw()
	died.emit()


## Высыпать хотбар в мешок (ItemEntity с bag) на месте героя. null — хотбар пуст.
func drop_hotbar_bag() -> ItemEntity:
	var bag: Array = []
	for i in inv.hotbar_size:
		var s: ItemStack = inv.slots[i]
		if s.is_empty():
			continue
		bag.append([s.id, s.count] if s.dna == 0 else [s.id, s.count, s.dna])
		inv.slots[i] = ItemStack.new()
	if bag.is_empty():
		return null
	inv.changed.emit()
	var e: ItemEntity = ItemEntity.new()
	e.bag = bag
	e.item_id = int(bag[0][0])
	e.despawn = false
	e.pickup_delay = 1.0
	e.global_position = global_position
	World.add_world_node(e)
	return e


# --- Герой внутри блоков (#1516): вернулся на место, которое без него застроили, или стену
## поставили прямо на него. Ходить он не может — ставим рядом. Решает тот, кто считает героя
## (одиночная игра и хост); владельцу место приходит обычной поправкой.
## Насколько тело должно быть в блоке со всех сторон, px: касание стены и пола не в счёт.
const BURIED_INSET: float = 3.0
const BURIED_CHECK: float = 0.25
## Столько герой ждёт сам: дверь откроется, песок осядет, лапы выкопают.
const BURIED_WAIT: float = 1.5
var _buried_t: float = 0.0
var _buried_next: float = 0.0
## Сколько раз героя вынули из блоков (сценарии).
var unburied: int = 0
## Сценарий нарочно держит героя в тесной норе или породе — не переставлять.
var hold_buried: bool = false


## Тело сейчас внутри блоков.
func buried() -> bool:
	if dead or sleeping or indoors() or riding >= 0 or net_ride or editing or server_ghost:
		return false
	var size: Vector2 = body - Vector2.ONE * BURIED_INSET * 2.0
	var core: Rect2 = Rect2(global_position - size * 0.5, size)
	return World.rect_solid_lizard(core) if is_lizard() else World.rect_solid_hero(core)


func _tick_buried(dt: float) -> void:
	if net_role == NetRole.OWNER or hold_buried:
		return
	_buried_next -= dt
	if _buried_next > 0.0:
		return
	_buried_next = BURIED_CHECK
	if not buried():
		_buried_t = 0.0
		return
	_buried_t += BURIED_CHECK
	if _buried_t >= BURIED_WAIT:
		unbury()


## Герой в блоках — на ближайшее свободное место. Не в блоках или места рядом нет — ничего.
func unbury() -> void:
	_buried_t = 0.0
	if not buried():
		return
	var at: Vector2 = World.free_spot(global_position, body)
	if at == global_position:
		return
	print("ГЕРОЙ: %s был в блоках (%s) — стоит рядом (%s)" % [nick, World.world_to_cell(global_position), World.world_to_cell(at)])
	global_position = at
	vel = Vector2.ZERO
	_fall_from = INF
	_fall_prev = Vector2.INF
	unburied += 1
	if camera != null:
		camera.reset_smoothing()


## Респаун в капсуле на базе: полное здоровье, короткая неуязвимость.
func respawn_at(pos: Vector2) -> void:
	reactions.reset()
	global_position = pos
	vel = Vector2.ZERO
	hp = max_hp()
	dead = false
	gliding = false
	sleeping = false
	sleep_bed = false
	sleep_anim = 0.0
	fatigue = 0.0   # новая жизнь — со свежими силами
	_fatigue_said = 0
	invuln = 2.0
	_stun = 0.0
	_regen = 0.0
	# Зажатая до смерти X не должна снять машину на первом кадре после респауна.
	_x_prev = _key(KEY_X)


## Раскладка частей фигуры в локальных координатах героя (issue #58).
## Все части задаются «лицом вправо», а при facing = -1 каждая отражается
## относительно вертикальной оси героя (x = 0): ранец уходит за спину,
## визор, фонарь и рука — вперёд, ноги меняются местами вместе с фазой шага.
## Считает Avatar.layout() (котик; шов скафандра V4/MP-L #97) по виду героя
## и его позе; отдельно от _draw, чтобы anim_test проверял ровно то, что рисуется.
## Ключи — см. Avatar.layout: body, torso, helmet, visor*, arm, glove, backpack,
## tank, leg_*, boot_* — Rect2; light — Vector2 (место фонаря на шлеме).
## ride — на чём едет (ride_gear()); −1 — узнать самому.
func body_layout(ride: int = -1) -> Dictionary:
	var air: bool = (not on_ground and absf(vel.y) > 40.0) or gliding or flying
	if ride < 0:
		ride = ride_gear()
	var lay: Dictionary = Avatar.layout(look, facing, walk_anim, _breath, absf(vel.x) / SPEED, air,
			_works_ahead(), ride_stance(ride))
	if crouch > 0.0:
		lay = lay.duplicate()
		Avatar.squash(lay)
	return lay


## Рука вытянута вперёд: копает клетку перед собой (или над/под собой) либо
## чинит/читает терминал. Клетка за спиной — рука опущена, луч тянется назад.
func _works_ahead() -> bool:
	if task_progress > 0.0:
		return true
	if mining_cell.x < 0 or mining_progress <= 0.0:
		return false
	return (World.cell_to_world(mining_cell).x - global_position.x) * float(facing) > -4.0


## Тень — часть рисунка (наклонена и опущена вместе с ним): котик стоит на земле, а рисунок
## сдвинут ездой или склоном (xf). Иначе её кладёт на землю GroundShadow.
func shadow_in_drawing(lie: float, xf: Transform2D) -> bool:
	return on_ground and lie <= 0.0 and xf != Transform2D.IDENTITY


## Ширина тени: у лежащего котика она длиннее — тело легло вдоль земли.
func shadow_width(lie: float) -> float:
	return roundf(lerpf(GroundShadow.WIDE, body.y + 2.0, clampf(lie, 0.0, 1.0)) * 0.5) * 2.0


func _draw() -> void:
	# Погиб — на месте только могилка и мешок: тело не стоит столбиком до возрождения
	# (у прокси хоста и марионеток кадр не перерисовывался — котик «стоял» 15 с, съёмка курорта).
	if dead:
		return
	# Птичка (перо ночной птицы, ADR-025): вместо котика — птица этого края в его окрасе.
	# Последние секунды рисунок мигает — кадр птичка, кадр котик: видно, что перо гаснет.
	if is_bird() and not bird_blinks():
		_draw_bird()
		return
	# Мышка (мышиное зелье, ADR-029): вместо котика — мышка в его окрасе; перед концом мигает.
	if is_mouse() and not mouse_blinks():
		_draw_mouse()
		return
	# Саламандра (огненное зелье, ADR-029 § 14): огненная ящерка с бубенчиком; перед концом мигает.
	if is_salamander() and not salamander_blinks():
		_draw_salamander()
		return
	# Пингвин (ледяное зелье, § 15): стоит или едет на пузе; перед концом мигает.
	if is_penguin() and not penguin_blinks():
		_draw_penguin()
		return
	# Крот (горное зелье, § 16): стоит на задних лапах; перед концом мигает.
	if is_mole() and not mole_blinks():
		_draw_mole()
		return
	# Улитка (грибное зелье, § 17): на полу, на стене или на потолке; перед концом мигает.
	if is_snail() and not snail_blinks():
		_draw_snail()
		return
	# Мячик (городское зелье, § 18): круглый котик скачет; перед концом мигает.
	if is_ball() and not ball_blinks():
		_draw_ball()
		return
	# Белка (лесное зелье, § 21): на земле, на лапе ели, на стволе или в прыжке; перед концом мигает.
	if is_squirrel() and not squirrel_blinks():
		_draw_squirrel()
		return
	# Ящерица-песчанка (песчаное зелье, § 22): на песке или в нём; перед концом мигает.
	if is_lizard() and not lizard_blinks():
		_draw_lizard()
		return
	# Прядки рисуются за котиком, искры поверх него. Не меняем общую
	# позу и не рисуем поверх зелья в момент, когда оно мигает.
	var cat_fx := reactions if not GlitchFx.calm and sleep_anim <= 0.0 and not sleeping \
			and not tired() and not transformed() and Avatar.is_cat(look) else null
	# Рисунок героя — шов Avatar (ADR-002 § 4.6): тот же для превью меню,
	# товарищей по сети и двойника. Фигура уже отзеркалена по facing (body_layout).
	# Сон: котик лежит на боку — тот же рисунок, повёрнутый на четверть оборота
	# головой вперёд (пиксели остаются пикселями). Валится с ног — плавно.
	var lie: float = sleep_anim
	# Едет на санках, лыжах или доске (docs/ski.md): предмет под лапами и своя поза —
	# на санках сидит, на доске стоит боком.
	var ride: int = ride_gear() if lie <= 0.0 else 0
	var lay: Dictionary = body_layout(ride)
	# Лапки, которые что-то держат или копают, реакция не трогает.
	if cat_fx != null and ride == 0 and mining_progress <= 0.0 and not feather_fall and _held_id() != IDs.I.NET \
			and not holds_flashlight():
		lay = cat_fx.pose(lay, facing)
	var shifted: bool = false
	var xf: Transform2D = ride_xform(ride) if lie <= 0.0 else Transform2D.IDENTITY
	# Тень лежит на земле под котиком (GroundShadow): в прыжке она остаётся внизу, у края
	# уступа обрезана, у спящего не поворачивается вместе с телом. На склоне и в санях рисунок
	# наклонён и опущен — там тень, как и была, часть рисунка.
	var own_shadow: bool = shadow_in_drawing(lie, xf)
	# От радости и испуга котик подскакивает, а тень под ним остаётся на земле.
	if cat_fx != null and ride == 0:
		xf.origin.y -= cat_fx.hop(on_ground)
	if not own_shadow:
		GroundShadow.draw(self, foot_point(), on_ground, shadow_width(lie))
	if lie > 0.0:
		var e: float = lie * lie * (3.0 - 2.0 * lie)
		draw_set_transform(Vector2(0.0, 5.0 * e).round(), float(facing) * PI * 0.5 * e, Vector2.ONE)
	else:
		if xf != Transform2D.IDENTITY:
			draw_set_transform_matrix(xf)
			shifted = true
		if has_elytra():
			_draw_elytra(lay)
	if cat_fx != null and ride == 0 and cat_fx.charge > 0.0:
		cat_fx.behind(self, lay, look, facing)
	Avatar.draw(self, lay, look, {"flash": _hit_flash / HIT_FLASH, "breath": _breath,
			"outfit": BiomeStyle.outfit(World.biome), "shadow": own_shadow,   # в Снегу — ушанка и варежки (BiomeStyle)
			"stitch": _chest_runs,   # свой рисунок из ателье
			"hat_stitch": _hat_runs,   # и шапка (ADR-010, А4)
			"amb": SkyBackdrop.ambient(Game.daylight()) if chest_light != 0 else Color.WHITE})   # нитки света не темнеют
	if cat_fx != null and ride == 0:
		cat_fx.front(self, lay, look, facing, _breath, _hit_flash / HIT_FLASH, SkyBackdrop.ambient(Game.daylight()))
	if ride != 0:
		# Предмет лежит на склоне; рисунок уже наклонён на ride_lean — доворачиваем остаток.
		_draw_ski_gear(ride, slope_angle() - ride_lean(ride), ride == IDs.I.SKIS and tricking())
	elif lie <= 0.0 and _held_id() == IDs.I.NET:
		_draw_net_hold(lay)
	elif lie <= 0.0 and holds_flashlight():
		_draw_flashlight(lay)
	if lie > 0.0 or tired():
		_draw_sleepy_eyes(lay, lie > 0.5)
	if feather_fall:
		_draw_feather_hold()
	if shifted:
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if lie > 0.0:
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		if sleeping and lie >= 1.0:
			_draw_zzz(Vector2(-float(facing) * 4.0, -2.0), 1.0)
	elif tired() and not sleeping:
		# Устал: время от времени над головой проплывает «z».
		var ph: float = fmod(_breath * 0.35, 1.0)
		if ph < 0.6:
			_draw_zzz(Vector2(float(facing) * 6.0, -18.0 - ph * 10.0), 1.0 - ph * 1.4)
	# Под водой — пузырьки от мордочки вверх.
	if head_in_water():
		for k in 3:
			var ph: float = fmod(_breath * 0.7 + float(k) * 0.33, 1.0)
			var bp: Vector2 = Vector2(float(facing) * 5.0 + roundf(sin(ph * 9.0 + float(k)) * 2.0), -12.0 - ph * 18.0)
			draw_rect(Rect2(bp.round(), Vector2(2.0, 2.0)), Color(0.75, 0.92, 1.0, 1.0 - ph))

	# Индикатор копки живёт в мировых координатах (луч смотрит на клетку
	# сам) — его не зеркалим. Луч — из перчатки.
	_draw_mining_fx((lay["glove"] as Rect2).get_center())


## Птичка вдвое крупнее ночной птицы — ростом с котика; тень лежит на земле под ней.
const BIRD_ZOOM: float = 2.0


func _draw_bird() -> void:
	GroundShadow.draw(self, foot_point(), false, shadow_width(0.0))
	# Взмахи — по часам процесса: у марионетки и у своего героя крылья машут одинаково.
	var wing: float = float(Time.get_ticks_msec()) * 0.012
	var hover: float = roundf(sin(wing * 0.5) * 1.5)
	Bird.paint(self, bird_look(), wing, facing, _hit_flash > 0.0, _bird_splash_tuck > 0.0,
			BIRD_ZOOM, Vector2(0.0, -2.0 + hover))


## Мышка (мышиное зелье, ADR-029): маленькая, в окрасе котика и с его бубенчиком — себя узнаёт
## и хозяин, и товарищ по сети. Рисунок — справа налево от носа к хвосту; зеркалит _mouse_px.
func _draw_mouse() -> void:
	GroundShadow.draw(self, foot_point(), false, 10.0)
	var coat: Color = Avatar.cat_coat(look)["base"] if Avatar.is_cat(look) else Color("#B9B4C6")
	if _hit_flash > 0.0:
		coat = coat.lerp(Color(1.0, 0.45, 0.45), 0.6)
	var dark: Color = Color("#2A1E24")
	var pink: Color = Color("#F2A0B4")
	var belly: Color = coat.lightened(0.35)
	var running: bool = absf(vel.x) > MOVE_EPS
	var step: int = (int(walk_anim / (PI * 0.5)) % 2) if running else 0
	# Бежит — тельце подпрыгивает на пиксель; стоит — дышит: ушки чуть ходят.
	var hop: float = -1.0 if step == 1 else 0.0
	var ear: float = 0.0 if running else roundf(sin(_breath * 2.0) * 0.6)
	var foot: float = body.y * 0.5
	var y0: float = foot - 11.0 + hop
	# Хвост: тонкая розовая дуга за спиной.
	for p in [Vector2(-7.0, 8.0), Vector2(-8.0, 7.0), Vector2(-9.0, 6.0), Vector2(-9.0, 5.0), Vector2(-8.0, 4.0)]:
		_mouse_px(p.x, y0 + p.y, 1.0, 1.0, pink)
	# Тельце: кромка, шерсть, светлое брюшко.
	_mouse_px(-6.0, y0 + 5.0, 10.0, 5.0, dark)
	_mouse_px(-5.0, y0 + 4.0, 8.0, 1.0, dark)
	_mouse_px(-5.0, y0 + 5.0, 8.0, 4.0, coat)
	_mouse_px(-4.0, y0 + 9.0, 6.0, 1.0, belly)
	_mouse_px(-5.0, y0 + 5.0, 3.0, 1.0, coat.lightened(0.18))
	if mix_head != 0:
		_draw_mix_head(Vector2(4.0, y0 + 5.0))
	else:
		# Голова с острой мордочкой.
		_mouse_px(1.0, y0 + 3.0, 6.0, 7.0, dark)
		_mouse_px(7.0, y0 + 6.0, 2.0, 3.0, dark)
		_mouse_px(2.0, y0 + 4.0, 4.0, 5.0, coat)
		_mouse_px(6.0, y0 + 6.0, 1.0, 2.0, coat)
		_mouse_px(7.0, y0 + 7.0, 1.0, 1.0, pink)
		_mouse_px(4.0, y0 + 5.0, 1.0, 2.0, dark)
		# Большие круглые ушки, розовые внутри.
		_mouse_px(0.0, y0 + ear, 4.0, 4.0, dark)
		_mouse_px(1.0, y0 + 1.0 + ear, 2.0, 2.0, pink)
		_mouse_px(4.0, y0 + 1.0 + ear, 3.0, 3.0, dark)
		_mouse_px(5.0, y0 + 2.0 + ear, 1.0, 1.0, pink)
	# Бубенчик на шее — как у котика.
	_mouse_px(1.0, y0 + 8.0, 1.0, 1.0, Color("#F2C230"))
	# Лапки семенят: шаг — пара вперёд, пара назад.
	var shift: float = 1.0 if step == 1 else 0.0
	_mouse_px(-4.0 - shift, foot - 1.0, 2.0, 1.0, pink)
	_mouse_px(1.0 + shift, foot - 1.0, 2.0, 1.0, pink)
	_draw_mining_fx(Vector2(float(facing) * 4.0, y0 + 7.0))   # заколдованная мышка копает (§ 24)


## Прямоугольник рисунка мышки: x — вперёд по взгляду, зеркалится по facing.
func _mouse_px(x: float, y: float, w: float, h: float, col: Color) -> void:
	draw_rect(Rect2(x if facing >= 0 else -(x + w), y, w, h), col)


## Саламандра (огненное зелье, ADR-029 § 14): огненная ящерка ростом с котика стоит на задних
## лапах; пятнышки на спине — в окрасе котика, на шее — его бубенчик. Гребешок над головой
## дрожит, как пламя. Рисунок — от хвоста к носу; зеркалит _mouse_px.
func _draw_salamander() -> void:
	GroundShadow.draw(self, foot_point(), on_ground, 12.0)
	var skin: Color = Color("#FF8A3D")
	var shade: Color = Color("#D9531E")
	var belly: Color = Color("#FFD27A")
	var dark: Color = Color("#2A1E24")
	var spot: Color = Avatar.cat_coat(look)["base"] if Avatar.is_cat(look) else Color("#7A3A2A")
	if _hit_flash > 0.0:
		skin = skin.lerp(Color(1.0, 0.45, 0.45), 0.6)
	var running: bool = absf(vel.x) > MOVE_EPS
	var step: int = (int(walk_anim / (PI * 0.5)) % 2) if running else 0
	var flick: float = roundf(sin(_breath * 6.0))
	var foot: float = body.y * 0.5
	var y0: float = foot - 23.0
	# Хвост: дугой за спиной к земле, кончик — язычок пламени.
	for p in [Vector2(-5.0, 15.0), Vector2(-7.0, 17.0), Vector2(-8.0, 19.0)]:
		_mouse_px(p.x - 1.0, y0 + p.y - 1.0, 4.0, 4.0, dark)
	for p in [Vector2(-5.0, 15.0), Vector2(-7.0, 17.0), Vector2(-8.0, 19.0)]:
		_mouse_px(p.x, y0 + p.y, 2.0, 2.0, shade)
	_mouse_px(-10.0, y0 + 20.0 + flick, 2.0, 1.0, belly)
	# Задние лапы: шаг — одна вперёд, другая назад.
	var shift: float = 1.0 if step == 1 else 0.0
	_mouse_px(-4.0 - shift, y0 + 16.0, 4.0, 7.0, dark)
	_mouse_px(0.0 + shift, y0 + 16.0, 4.0, 7.0, dark)
	_mouse_px(-3.0 - shift, y0 + 17.0, 2.0, 5.0, shade)
	_mouse_px(1.0 + shift, y0 + 17.0, 2.0, 5.0, skin)
	_mouse_px(-4.0 - shift, y0 + 22.0, 3.0, 1.0, skin)
	_mouse_px(1.0 + shift, y0 + 22.0, 3.0, 1.0, skin)
	# Тело: кромка, огненная кожа, жёлтое брюшко, пятнышки окраса котика.
	_mouse_px(-4.0, y0 + 7.0, 8.0, 11.0, dark)
	_mouse_px(-3.0, y0 + 8.0, 6.0, 9.0, skin)
	_mouse_px(-3.0, y0 + 8.0, 1.0, 9.0, shade)
	_mouse_px(0.0, y0 + 9.0, 2.0, 7.0, belly)
	_mouse_px(-2.0, y0 + 10.0, 1.0, 1.0, spot)
	_mouse_px(-3.0, y0 + 13.0, 1.0, 1.0, spot)
	_mouse_px(-2.0, y0 + 15.0, 1.0, 1.0, spot)
	# Передняя лапка вперёд, с коготками: копать под лавой — её дело.
	_mouse_px(2.0, y0 + 10.0, 5.0, 3.0, dark)
	_mouse_px(3.0, y0 + 11.0, 3.0, 1.0, skin)
	_mouse_px(6.0, y0 + 11.0, 1.0, 1.0, belly)
	if mix_head != 0:
		_draw_mix_head(Vector2(1.0, y0 + 4.0))
	else:
		# Голова: круглая, с мордочкой вперёд; большой глаз и улыбка.
		_mouse_px(-3.0, y0 + 0.0, 10.0, 8.0, dark)
		_mouse_px(7.0, y0 + 3.0, 2.0, 4.0, dark)
		_mouse_px(-2.0, y0 + 1.0, 8.0, 6.0, skin)
		_mouse_px(6.0, y0 + 4.0, 2.0, 2.0, skin)
		_mouse_px(-2.0, y0 + 1.0, 2.0, 2.0, shade)
		_mouse_px(3.0, y0 + 2.0, 2.0, 2.0, Color.WHITE)
		_mouse_px(4.0, y0 + 2.0, 1.0, 2.0, dark)
		_mouse_px(4.0, y0 + 5.0, 3.0, 1.0, dark)
		_mouse_px(-1.0, y0 + 4.0, 1.0, 1.0, spot)
		# Гребешок над головой — три язычка пламени, дрожат.
		_mouse_px(-1.0, y0 - 1.0, 1.0, 1.0, belly)
		_mouse_px(1.0, y0 - 2.0 + flick, 1.0, 2.0, Color("#FFB347"))
		_mouse_px(3.0, y0 - 1.0, 1.0, 1.0, belly)
	# Бубенчик на шее — как у котика.
	_mouse_px(1.0, y0 + 7.0, 2.0, 2.0, Color("#F2C230"))
	_draw_mining_fx(Vector2(float(facing) * 6.0, y0 + 11.0))


## Ящерица-песчанка (песчаное зелье, ADR-029 § 22): низкая песочная ящерка во всю длину, пятнышки на
## спине — в окрасе котика, на шее — его бубенчик. В песке — сквозь песок: чуть прозрачная, вокруг
## клубятся песчинки. Рисунок — от хвоста к носу; зеркалит _mouse_px.
func _draw_lizard() -> void:
	if mix_head != 0:   # в смеси песок — не ящерка, а тирекс (§ 24)
		_draw_trex_body()
		return
	var sunk: bool = body_in_sand()
	if not sunk:
		GroundShadow.draw(self, foot_point(), on_ground, 14.0)
	var a: float = 0.85 if sunk else 1.0
	var skin: Color = Color("#E2B866")
	var shade: Color = Color("#B98A3E")
	var belly: Color = Color("#F6E3B0")
	var dark: Color = Color("#2A1E24")
	var spot: Color = Avatar.cat_coat(look)["base"] if Avatar.is_cat(look) else Color("#8A5A2A")
	if _hit_flash > 0.0:
		skin = skin.lerp(Color(1.0, 0.45, 0.45), 0.6)
	skin.a = a
	shade.a = a
	belly.a = a
	dark.a = a
	spot.a = a
	var moving: bool = vel.length() > MOVE_EPS if sunk else absf(vel.x) > MOVE_EPS
	var step: int = (int(walk_anim / (PI * 0.5)) % 2) if moving else 0
	var wag: float = roundf(sin(_breath * 4.0))
	var y0: float = body.y * 0.5 - 9.0
	# Хвост: длинный, к кончику тоньше; кончик качается.
	_mouse_px(-15.0, y0 + 3.0, 9.0, 4.0, dark)
	_mouse_px(-14.0, y0 + 4.0, 8.0, 2.0, skin)
	_mouse_px(-14.0, y0 + 5.0, 8.0, 1.0, shade)
	_mouse_px(-19.0, y0 + 4.0 + wag, 5.0, 3.0, dark)
	_mouse_px(-18.0, y0 + 5.0 + wag, 3.0, 1.0, shade)
	# Лапки: две задние и две передние, на ходу — шажок.
	var shift: float = 1.0 if step == 1 else 0.0
	for x in [-5.0 - shift, 4.0 + shift]:
		_mouse_px(x, y0 + 6.0, 3.0, 3.0, dark)
		_mouse_px(x + 1.0, y0 + 7.0, 1.0, 1.0, skin)
	for x in [-3.0 + shift, 6.0 - shift]:
		_mouse_px(x, y0 + 6.0, 2.0, 3.0, dark)
	# Тело: кромка, песочная кожа, светлое брюшко, пятнышки окраса котика.
	_mouse_px(-7.0, y0 + 1.0, 15.0, 7.0, dark)
	_mouse_px(-6.0, y0 + 2.0, 13.0, 4.0, skin)
	_mouse_px(-6.0, y0 + 6.0, 13.0, 1.0, belly)
	_mouse_px(-6.0, y0 + 2.0, 13.0, 1.0, shade)
	for p in [Vector2(-4.0, 3.0), Vector2(-1.0, 4.0), Vector2(2.0, 3.0), Vector2(5.0, 4.0)]:
		_mouse_px(p.x, y0 + p.y, 1.0, 1.0, spot)
	# Голова: клинышком вперёд, большой глаз, улыбка.
	_mouse_px(7.0, y0 + 0.0, 7.0, 7.0, dark)
	_mouse_px(13.0, y0 + 2.0, 3.0, 4.0, dark)
	_mouse_px(8.0, y0 + 1.0, 5.0, 5.0, skin)
	_mouse_px(13.0, y0 + 3.0, 2.0, 2.0, skin)
	_mouse_px(10.0, y0 + 1.0, 2.0, 2.0, Color(1.0, 1.0, 1.0, a))
	_mouse_px(11.0, y0 + 1.0, 1.0, 2.0, dark)
	_mouse_px(11.0, y0 + 4.0, 4.0, 1.0, dark)
	_mouse_px(8.0, y0 + 5.0, 5.0, 1.0, belly)
	# Бубенчик на шее — как у котика.
	_mouse_px(7.0, y0 + 6.0, 2.0, 2.0, Color(0.95, 0.76, 0.19, a))
	if sunk:
		# Песчинки клубятся вокруг: ящерица плывёт сквозь песок.
		for k in 6:
			var ph: float = _breath * 2.6 + float(k) * 1.7
			var gx: float = sin(ph) * 13.0
			var gy: float = y0 + 3.0 + cos(ph * 1.3) * 7.0
			draw_rect(Rect2(gx, gy, 1.0, 1.0), Color(0.96, 0.85, 0.6, 0.8))
	_draw_mining_fx(Vector2(float(facing) * 10.0, y0 + 3.0))


## Тело тирекса — песчаное зелье в смеси (ADR-029 § 24): зелёный динозавр на двух толстых лапах, хвост
## бревном, крошечные ручки, гребень в окрасе котика и его бубенчик; голова — от второго зелья. В
## песке — чуть прозрачный, как ящерица. Рисунок зеркалит _mouse_px.
func _draw_trex_body() -> void:
	var sunk: bool = body_in_sand()
	if not sunk:
		GroundShadow.draw(self, foot_point(), on_ground, 16.0)
	var a: float = 0.85 if sunk else 1.0
	var skin: Color = Color(TREX_SKIN, a)
	var shade: Color = Color(TREX_SHADE, a)
	var belly: Color = Color(TREX_BELLY, a)
	var dark: Color = Color(TREX_DARK, a)
	var spike: Color = Color(Avatar.cat_coat(look)["base"] if Avatar.is_cat(look) else Color("#E8843A"), a)
	if _hit_flash > 0.0:
		skin = skin.lerp(Color(1.0, 0.45, 0.45), 0.6)
	var moving: bool = vel.length() > MOVE_EPS if sunk else absf(vel.x) > MOVE_EPS
	var step: float = float((int(walk_anim / (PI * 0.5)) % 2) if moving else 0)
	var wag: float = roundf(sin(_breath * 3.0))
	var foot: float = body.y * 0.5
	var y0: float = foot - 20.0 - step   # топает: на каждом шаге тело подпрыгивает
	# Хвост бревном, к кончику тоньше; кончик качается.
	_mouse_px(-12.0, y0 + 8.0, 8.0, 7.0, dark)
	_mouse_px(-11.0, y0 + 9.0, 7.0, 5.0, skin)
	_mouse_px(-17.0, y0 + 7.0 + wag, 6.0, 5.0, dark)
	_mouse_px(-16.0, y0 + 8.0 + wag, 6.0, 3.0, shade)
	_mouse_px(-19.0, y0 + 6.0 + wag * 2.0, 3.0, 3.0, dark)
	# Лапы: топ-топ.
	_mouse_px(-5.0 - step, foot - 7.0, 5.0, 7.0, dark)
	_mouse_px(1.0 + step, foot - 7.0, 6.0, 7.0, dark)
	_mouse_px(-4.0 - step, foot - 7.0, 3.0, 6.0, shade)
	_mouse_px(2.0 + step, foot - 7.0, 3.0, 6.0, skin)
	_mouse_px(5.0 + step, foot - 2.0, 1.0, 1.0, belly)
	# Тело: кромка, зелёная кожа, светлое брюшко.
	_mouse_px(-7.0, y0 + 5.0, 13.0, 11.0, dark)
	_mouse_px(-3.0, y0 + 1.0, 8.0, 6.0, dark)
	_mouse_px(-6.0, y0 + 6.0, 11.0, 9.0, skin)
	_mouse_px(-2.0, y0 + 2.0, 6.0, 5.0, skin)
	_mouse_px(2.0, y0 + 6.0, 3.0, 8.0, belly)
	# Гребень на спине — в окрасе котика.
	for p in [Vector2(-10.0, 7.0), Vector2(-7.0, 4.0), Vector2(-4.0, 2.0)]:
		_mouse_px(p.x, y0 + p.y, 2.0, 2.0, spike)
	# Крошечные ручки — у тирекса они смешные.
	_mouse_px(5.0, y0 + 8.0, 4.0, 2.0, dark)
	_mouse_px(5.0, y0 + 8.0, 3.0, 1.0, skin)
	_draw_mix_head(Vector2(3.0, y0 - 1.0))
	_mouse_px(2.0, y0 + 4.0, 2.0, 2.0, Color(0.95, 0.76, 0.19, a))
	if sunk:
		for k in 6:
			var ph: float = _breath * 2.6 + float(k) * 1.7
			draw_rect(Rect2(sin(ph) * 14.0, y0 + 9.0 + cos(ph * 1.3) * 10.0, 1.0, 1.0), Color(0.96, 0.85, 0.6, 0.8))
	_draw_mining_fx(Vector2(float(facing) * 8.0, y0 + 9.0))


const TREX_SKIN: Color = Color("#6FBF4A")
const TREX_SHADE: Color = Color("#4A9134")
const TREX_BELLY: Color = Color("#E4EFA8")
const TREX_DARK: Color = Color("#1E2A1C")


## Чужая голова на теле смеси (ADR-029 § 24), at — её середина. Черты крупнее, чем у целых зверей: с
## одного взгляда ясно, чья она. Рисунок зеркалит _mouse_px.
func _draw_mix_head(at: Vector2) -> void:
	var x: float = at.x
	var y: float = at.y
	var is_cat: bool = Avatar.is_cat(look)
	var coat: Color = Avatar.cat_coat(look)["base"] if is_cat else Color("#B9B4C6")
	var dark: Color = Color("#2A1E24")
	var pink: Color = Color("#F2A0B4")
	var roaring: bool = roar_t > 0.0
	if roaring and not GlitchFx.calm:
		x += roundf(sin(roar_t * 45.0))   # голова дрожит от собственного рыка
	match mix_head:
		PotionMix.TREX when roaring:   # пасть нараспашку
			_mouse_px(x - 6.0, y - 9.0, 10.0, 13.0, TREX_DARK)
			_mouse_px(x + 3.0, y - 9.0, 8.0, 6.0, TREX_DARK)
			_mouse_px(x, y + 3.0, 10.0, 4.0, TREX_DARK)
			_mouse_px(x + 2.0, y - 3.0, 5.0, 6.0, Color("#B8323C"))
			_mouse_px(x + 3.0, y + 1.0, 5.0, 2.0, pink)
			_mouse_px(x - 5.0, y - 8.0, 8.0, 11.0, TREX_SKIN)
			_mouse_px(x + 3.0, y - 8.0, 7.0, 4.0, TREX_SKIN)
			_mouse_px(x, y + 4.0, 9.0, 2.0, TREX_SHADE)
			_mouse_px(x - 5.0, y - 8.0, 3.0, 2.0, TREX_SHADE)
			_mouse_px(x + 9.0, y - 8.0, 1.0, 1.0, TREX_DARK)
			for tooth in [x + 3.0, x + 5.0, x + 7.0, x + 9.0]:
				_mouse_px(tooth, y - 4.0, 1.0, 2.0, Color.WHITE)
				_mouse_px(tooth, y + 2.0, 1.0, 2.0, Color.WHITE)
			_mouse_px(x, y - 7.0, 3.0, 3.0, Color.WHITE)
			_mouse_px(x + 1.0, y - 7.0, 2.0, 2.0, TREX_DARK)
			_mouse_px(x - 1.0, y - 9.0, 4.0, 1.0, TREX_DARK)
		PotionMix.MOUSE:   # огромные круглые уши и острая мордочка
			_mouse_px(x - 7.0, y - 8.0, 6.0, 6.0, dark)
			_mouse_px(x - 6.0, y - 7.0, 4.0, 4.0, pink)
			_mouse_px(x + 1.0, y - 8.0, 5.0, 6.0, dark)
			_mouse_px(x + 2.0, y - 7.0, 3.0, 4.0, pink)
			_mouse_px(x - 4.0, y - 4.0, 8.0, 8.0, dark)
			_mouse_px(x + 4.0, y - 1.0, 4.0, 4.0, dark)
			_mouse_px(x - 3.0, y - 3.0, 6.0, 6.0, coat)
			_mouse_px(x + 3.0, y, 4.0, 2.0, coat.lightened(0.2))
			_mouse_px(x + 7.0, y, 1.0, 2.0, pink)
			_mouse_px(x + 1.0, y - 2.0, 2.0, 2.0, dark)
		PotionMix.FIRE:   # огненная, с гребешком пламени
			var flick: float = roundf(sin(_breath * 6.0))
			_mouse_px(x - 3.0, y - 7.0, 2.0, 3.0, Color("#FFD27A"))
			_mouse_px(x - 1.0, y - 9.0 + flick, 2.0, 5.0, Color("#FFB347"))
			_mouse_px(x + 1.0, y - 7.0, 2.0, 3.0, Color("#FFD27A"))
			_mouse_px(x - 5.0, y - 4.0, 10.0, 8.0, dark)
			_mouse_px(x + 5.0, y - 1.0, 2.0, 4.0, dark)
			_mouse_px(x - 4.0, y - 3.0, 8.0, 6.0, Color("#FF8A3D"))
			_mouse_px(x + 4.0, y, 2.0, 2.0, Color("#FF8A3D"))
			_mouse_px(x - 4.0, y - 3.0, 2.0, 2.0, Color("#D9531E"))
			_mouse_px(x + 1.0, y - 2.0, 2.0, 2.0, Color.WHITE)
			_mouse_px(x + 2.0, y - 2.0, 1.0, 2.0, dark)
			_mouse_px(x + 2.0, y + 1.0, 3.0, 1.0, dark)
		PotionMix.ICE:   # белая щека и большой оранжевый клюв
			var back: Color = Color("#2A2F3C").lerp(coat, 0.35)
			_mouse_px(x - 5.0, y - 4.0, 9.0, 8.0, Color("#1B1F2A"))
			_mouse_px(x - 4.0, y - 5.0, 7.0, 1.0, Color("#1B1F2A"))
			_mouse_px(x - 4.0, y - 4.0, 7.0, 7.0, back)
			_mouse_px(x, y - 2.0, 3.0, 5.0, Color("#F4F8FF"))
			_mouse_px(x + 1.0, y - 2.0, 1.0, 2.0, Color("#1B1F2A"))
			_mouse_px(x + 4.0, y - 1.0, 5.0, 2.0, Color("#FFA23A"))
			_mouse_px(x + 4.0, y + 1.0, 3.0, 1.0, Color("#E07F1C"))
		PotionMix.MOLE:   # длинный розовый нос-хоботок
			var fur: Color = Color("#3A3036").lerp(coat, 0.18)
			_mouse_px(x - 5.0, y - 4.0, 9.0, 8.0, Color("#1E181C"))
			_mouse_px(x - 4.0, y - 3.0, 7.0, 6.0, fur)
			_mouse_px(x - 3.0, y - 3.0, 4.0, 1.0, fur.lightened(0.18))
			_mouse_px(x + 4.0, y - 1.0, 4.0, 3.0, Color("#1E181C"))
			_mouse_px(x + 3.0, y - 1.0, 4.0, 2.0, pink)
			_mouse_px(x + 7.0, y - 2.0, 2.0, 3.0, Color("#F27A98"))
			_mouse_px(x + 1.0, y - 1.0, 1.0, 1.0, Color.WHITE)
		PotionMix.SNAIL:   # рожки с глазками
			var skin: Color = Color("#DCD27E")
			for horn in [x - 3.0, x + 2.0]:
				_mouse_px(horn, y - 8.0, 1.0, 5.0, Color("#A89A50"))
				_mouse_px(horn - 1.0, y - 10.0, 3.0, 3.0, dark)
				_mouse_px(horn, y - 10.0, 2.0, 2.0, Color.WHITE)
				_mouse_px(horn + 1.0, y - 10.0, 1.0, 2.0, dark)
			_mouse_px(x - 5.0, y - 4.0, 10.0, 8.0, dark)
			_mouse_px(x - 4.0, y - 3.0, 8.0, 6.0, skin)
			_mouse_px(x + 1.0, y + 1.0, 3.0, 1.0, dark)
			_mouse_px(x - 1.0, y, 1.0, 1.0, pink)
		PotionMix.BALL:   # круглая, как мяч, мордочка котика
			for ear in [x - 5.0, x + 2.0]:
				_mouse_px(ear, y - 8.0, 3.0, 4.0, dark)
				_mouse_px(ear + 1.0, y - 7.0, 1.0, 2.0, Avatar.CAT_PINK)
			_ball_rows(Vector2(x * float(facing), y - 1.0), 7.0, 6.0, dark)
			_ball_rows(Vector2(x * float(facing), y - 1.0), 6.0, 5.0, coat if is_cat else BALL_COLOR)
			_mouse_px(x - 1.0, y - 3.0, 2.0, 2.0, dark)
			_mouse_px(x + 3.0, y - 3.0, 2.0, 2.0, dark)
			_mouse_px(x + 1.0, y, 2.0, 1.0, Avatar.CAT_PINK)
			_mouse_px(x, y + 1.0, 4.0, 1.0, dark)
		PotionMix.SQUIRREL:   # высокие ушки с кисточками и зубки
			var red: Color = Color("#C8682E").lerp(coat, 0.3)
			for ear in [x - 4.0, x + 1.0]:
				_mouse_px(ear, y - 7.0, 4.0, 4.0, dark)
				_mouse_px(ear + 1.0, y - 8.0, 1.0, 1.0, dark)
				_mouse_px(ear + 1.0, y - 6.0, 2.0, 3.0, red)
			_mouse_px(x - 5.0, y - 4.0, 10.0, 8.0, dark)
			_mouse_px(x - 4.0, y - 3.0, 8.0, 6.0, red)
			_mouse_px(x + 2.0, y - 1.0, 4.0, 3.0, red.lightened(0.22))
			_mouse_px(x + 5.0, y - 1.0, 1.0, 1.0, dark)
			_mouse_px(x + 1.0, y - 2.0, 1.0, 2.0, dark)
			_mouse_px(x + 3.0, y + 2.0, 2.0, 2.0, Color.WHITE)
		PotionMix.TREX:   # большая пасть с зубами — больше самого зверька
			_mouse_px(x - 6.0, y - 8.0, 10.0, 11.0, TREX_DARK)
			_mouse_px(x + 3.0, y - 6.0, 8.0, 6.0, TREX_DARK)
			_mouse_px(x + 1.0, y, 9.0, 4.0, TREX_DARK)
			_mouse_px(x - 5.0, y - 7.0, 8.0, 9.0, TREX_SKIN)
			_mouse_px(x + 3.0, y - 5.0, 7.0, 4.0, TREX_SKIN)
			_mouse_px(x + 1.0, y + 1.0, 8.0, 2.0, TREX_SHADE)
			_mouse_px(x - 5.0, y - 7.0, 3.0, 2.0, TREX_SHADE)
			_mouse_px(x + 9.0, y - 5.0, 1.0, 1.0, TREX_DARK)
			for tooth in [x + 3.0, x + 5.0, x + 7.0, x + 9.0]:
				_mouse_px(tooth, y - 1.0, 1.0, 2.0, Color.WHITE)
			_mouse_px(x, y - 6.0, 3.0, 3.0, Color.WHITE)
			_mouse_px(x + 1.0, y - 6.0, 2.0, 2.0, TREX_DARK)
			_mouse_px(x - 1.0, y - 8.0, 4.0, 1.0, TREX_DARK)
	if roaring and mix_head != PotionMix.TREX:   # рычит тело, рот — чужой: маленький, но старается
		_mouse_px(x, y + 1.0, 6.0, 5.0, dark)
		_mouse_px(x + 1.0, y + 2.0, 4.0, 3.0, Color("#B8323C"))
		_mouse_px(x + 1.0, y + 4.0, 3.0, 1.0, pink)


## Пингвин (ледяное зелье, ADR-029 § 15): ростом с котика, спинка — окрас котика в тёмном, белое
## брюшко, оранжевые клюв и лапки, на шее — бубенчик. На снегу (едет, как на санках) и в воде на
## ходу — лежит на пузе. Рисунок зеркалит _mouse_px.
func _draw_penguin() -> void:
	GroundShadow.draw(self, foot_point(), on_ground, 11.0)
	var coat: Color = Avatar.cat_coat(look)["base"] if Avatar.is_cat(look) else Color("#5A6070")
	var back: Color = Color("#2A2F3C").lerp(coat, 0.35)
	var belly: Color = Color("#F4F8FF")
	var beak: Color = Color("#FFA23A")
	var dark: Color = Color("#1B1F2A")
	var bell: Color = Color("#F2C230")
	if _hit_flash > 0.0:
		back = back.lerp(Color(1.0, 0.45, 0.45), 0.6)
	var foot: float = body.y * 0.5
	if ride_gear() != 0 or (in_water() and absf(vel.x) > 30.0):
		# На пузе: голова вперёд, лапки сзади.
		var y1: float = foot - 9.0
		_mouse_px(-12.0, y1 + 5.0, 3.0, 2.0, beak)
		_mouse_px(-10.0, y1 + 1.0, 18.0, 8.0, dark)
		_mouse_px(-9.0, y1 + 2.0, 16.0, 6.0, back)
		_mouse_px(-8.0, y1 + 6.0, 14.0, 2.0, belly)
		_mouse_px(-3.0, y1 + 2.0, 5.0, 2.0, dark)
		if mix_head != 0:
			_draw_mix_head(Vector2(9.0, y1 + 2.0))
		else:
			_mouse_px(6.0, y1, 6.0, 7.0, dark)
			_mouse_px(7.0, y1 + 1.0, 4.0, 5.0, back)
			_mouse_px(9.0, y1 + 2.0, 2.0, 2.0, belly)
			_mouse_px(10.0, y1 + 2.0, 1.0, 1.0, dark)
			_mouse_px(12.0, y1 + 3.0, 3.0, 2.0, beak)
		_mouse_px(5.0, y1 + 6.0, 2.0, 2.0, bell)
		return
	var running: bool = absf(vel.x) > MOVE_EPS
	var step: int = (int(walk_anim / (PI * 0.5)) % 2) if running else 0
	var sway: float = 1.0 if step == 1 else 0.0   # ковыляет: тельце переваливается
	var y0: float = foot - 20.0
	# Лапки.
	_mouse_px(-4.0, foot - 2.0, 3.0, 2.0, beak)
	_mouse_px(1.0, foot - 2.0 - sway, 3.0, 2.0, beak)
	# Тельце: кромка, спинка, брюшко.
	_mouse_px(-5.0 + sway, y0 + 4.0, 10.0, 15.0, dark)
	_mouse_px(-4.0 + sway, y0 + 5.0, 8.0, 13.0, back)
	_mouse_px(-1.0 + sway, y0 + 8.0, 4.0, 10.0, belly)
	# Крылышко.
	_mouse_px(-5.0 + sway, y0 + 9.0, 2.0, 6.0, dark)
	if mix_head != 0:
		_draw_mix_head(Vector2(sway, y0 + 3.0))
	else:
		# Голова: щёчка, глаз, клюв.
		_mouse_px(-4.0 + sway, y0, 8.0, 7.0, dark)
		_mouse_px(-3.0 + sway, y0 + 1.0, 6.0, 5.0, back)
		_mouse_px(1.0 + sway, y0 + 2.0, 2.0, 3.0, belly)
		_mouse_px(2.0 + sway, y0 + 2.0, 1.0, 1.0, dark)
		_mouse_px(4.0 + sway, y0 + 3.0, 3.0, 2.0, beak)
	# Бубенчик на шее — как у котика.
	_mouse_px(0.0 + sway, y0 + 6.0, 2.0, 2.0, bell)
	_draw_mining_fx(Vector2(float(facing) * 6.0, y0 + 11.0))


## Крот (горное зелье, ADR-029 § 16): ростом с котика стоит на задних лапах; бархатная шубка в
## тон окраса котика, розовые нос и большие лапы-лопатки, глазки-бусинки, на шее — бубенчик.
## Рисунок зеркалит _mouse_px.
func _draw_mole() -> void:
	GroundShadow.draw(self, foot_point(), on_ground, 11.0)
	var coat: Color = Avatar.cat_coat(look)["base"] if Avatar.is_cat(look) else Color("#6A5A50")
	var fur: Color = Color("#3A3036").lerp(coat, 0.18)
	var fur_hi: Color = fur.lightened(0.18)
	var pink: Color = Color("#F4A3B4")
	var dark: Color = Color("#1E181C")
	var bell: Color = Color("#F2C230")
	if _hit_flash > 0.0:
		fur = fur.lerp(Color(1.0, 0.45, 0.45), 0.6)
	var foot: float = body.y * 0.5
	var running: bool = absf(vel.x) > MOVE_EPS
	var step: float = float((int(walk_anim / (PI * 0.5)) % 2) if running else 0)
	var y0: float = foot - 19.0
	# Задние лапки.
	_mouse_px(-4.0 - step, foot - 2.0, 3.0, 2.0, pink)
	_mouse_px(1.0 + step, foot - 2.0, 3.0, 2.0, pink)
	# Тельце-бочонок: кромка, шубка, светлое брюшко.
	_mouse_px(-5.0, y0 + 4.0, 10.0, 14.0, dark)
	_mouse_px(-4.0, y0 + 5.0, 8.0, 12.0, fur)
	_mouse_px(-1.0, y0 + 8.0, 4.0, 8.0, fur_hi)
	if mix_head != 0:
		_draw_mix_head(Vector2(0.0, y0 + 2.0))
	else:
		# Голова: кромка, шубка, нос-хоботок, глазок.
		_mouse_px(-4.0, y0, 8.0, 6.0, dark)
		_mouse_px(-3.0, y0 + 1.0, 6.0, 4.0, fur)
		_mouse_px(4.0, y0 + 2.0, 3.0, 2.0, dark)
		_mouse_px(4.0, y0 + 2.0, 3.0, 1.0, pink)
		_mouse_px(7.0, y0 + 2.0, 1.0, 2.0, pink)
		_mouse_px(2.0, y0 + 2.0, 1.0, 1.0, dark)
	# Лапы-лопатки вперёд, с коготками: копать — его дело.
	_mouse_px(3.0, y0 + 8.0, 5.0, 3.0, dark)
	_mouse_px(4.0, y0 + 8.0, 4.0, 2.0, pink)
	_mouse_px(7.0, y0 + 8.0, 1.0, 1.0, Color.WHITE)
	# Бубенчик на шее — как у котика.
	_mouse_px(0.0, y0 + 5.0, 2.0, 2.0, bell)
	_draw_mining_fx(Vector2(float(facing) * 6.0, y0 + 10.0))


## Белка (лесное зелье, ADR-029 § 21): рыжая шубка в тон окраса котика, светлое брюшко, кисточки
## на ушах, пушистый хвост, на шее — бубенчик. На земле и на лапе ели сидит столбиком, хвост
## дугой над спиной; на стволе — головой вверх, лапками к стволу, хвост вниз; в прыжке —
## вытянулась, хвост за спиной. Рисунок зеркалит _mouse_px.
func _draw_squirrel() -> void:
	var clings: bool = squirrel_clings()
	GroundShadow.draw(self, foot_point(), on_ground, 10.0)
	var coat: Color = Avatar.cat_coat(look)["base"] if Avatar.is_cat(look) else Color("#C8682E")
	var fur: Color = Color("#C8682E").lerp(coat, 0.3)
	if _hit_flash > 0.0:
		fur = fur.lerp(Color(1.0, 0.45, 0.45), 0.6)
	var fur_d: Color = fur.darkened(0.3)
	var fur_hi: Color = fur.lightened(0.22)
	var belly: Color = Color("#F2D8B0")
	var dark: Color = Color("#2A1E24")
	var bell: Color = Color("#F2C230")
	var foot: float = body.y * 0.5
	if clings:
		# На стволе: ствол — на середине героя, белка чуть позади него, лапками к коре, головой
		# вверх, носом к коре; пушистый хвост свисает за спиной и загибается наружу.
		_mouse_px(-10.0, foot - 13.0, 6.0, 12.0, dark)
		_mouse_px(-12.0, foot - 5.0, 3.0, 4.0, dark)
		_mouse_px(-9.0, foot - 12.0, 4.0, 10.0, fur_d)
		_mouse_px(-11.0, foot - 4.0, 2.0, 2.0, fur_d)
		_mouse_px(-9.0, foot - 12.0, 2.0, 6.0, fur_hi)
		_mouse_px(-6.0, foot - 19.0, 7.0, 14.0, dark)
		_mouse_px(-5.0, foot - 18.0, 5.0, 12.0, fur)
		_mouse_px(-2.0, foot - 17.0, 2.0, 9.0, belly)
		_mouse_px(-6.0, foot - 9.0, 4.0, 4.0, dark)
		_mouse_px(-5.0, foot - 8.0, 3.0, 2.0, fur_d)
		_mouse_px(-1.0, foot - 7.0, 3.0, 2.0, fur_d)
		_mouse_px(0.0, foot - 16.0, 2.0, 2.0, fur_d)
		if mix_head != 0:
			_draw_mix_head(Vector2(-3.0, foot - 22.0))
		else:
			_mouse_px(-6.0, foot - 25.0, 7.0, 7.0, dark)
			_mouse_px(-5.0, foot - 24.0, 5.0, 5.0, fur)
			_mouse_px(-1.0, foot - 26.0, 2.0, 2.0, dark)
			_mouse_px(-1.0, foot - 25.0, 1.0, 1.0, fur_hi)
			_mouse_px(1.0, foot - 26.0, 1.0, 1.0, dark)
			_mouse_px(-2.0, foot - 22.0, 1.0, 1.0, dark)
			_mouse_px(-6.0, foot - 27.0, 1.0, 3.0, dark)
			_mouse_px(-4.0, foot - 28.0, 1.0, 4.0, dark)
			_mouse_px(-5.0, foot - 26.0, 1.0, 1.0, fur)
		_mouse_px(-1.0, foot - 19.0, 2.0, 2.0, bell)
		return
	if not on_ground:
		# В прыжке: вытянулась от хвоста к носу, лапки врозь, хвост за спиной.
		var y1: float = foot - 12.0
		_mouse_px(-13.0, y1 - 5.0, 8.0, 7.0, dark)
		_mouse_px(-12.0, y1 - 4.0, 6.0, 5.0, fur_d)
		_mouse_px(-12.0, y1 - 4.0, 3.0, 2.0, fur_hi)
		_mouse_px(-6.0, y1, 12.0, 6.0, dark)
		_mouse_px(-5.0, y1 + 1.0, 10.0, 4.0, fur)
		_mouse_px(-3.0, y1 + 4.0, 7.0, 1.0, belly)
		if mix_head != 0:
			_draw_mix_head(Vector2(7.0, y1 - 1.0))
		else:
			_mouse_px(4.0, y1 - 3.0, 7.0, 7.0, dark)
			_mouse_px(5.0, y1 - 2.0, 5.0, 5.0, fur)
			_mouse_px(10.0, y1, 1.0, 1.0, dark)
			_mouse_px(7.0, y1 - 1.0, 1.0, 1.0, dark)
			_mouse_px(5.0, y1 - 5.0, 1.0, 2.0, dark)
			_mouse_px(8.0, y1 - 5.0, 1.0, 2.0, dark)
		_mouse_px(9.0, y1 + 5.0, 3.0, 1.0, fur_d)
		_mouse_px(-7.0, y1 + 5.0, 3.0, 2.0, fur_d)
		_mouse_px(3.0, y1 + 3.0, 2.0, 2.0, bell)
		return
	var running: bool = absf(vel.x) > MOVE_EPS
	var step: int = (int(walk_anim / (PI * 0.5)) % 2) if running else 0
	var hop: float = -1.0 if step == 1 else 0.0
	var flick: float = 0.0 if running else (1.0 if fmod(_breath, 3.0) < 0.25 else 0.0)
	var y0: float = foot - 21.0 + hop
	# Хвост: пушистый, у спины узкий, кверху шире, верх загнут вперёд над головой.
	_mouse_px(-8.0, y0 + 14.0 - flick, 4.0, 6.0, dark)
	_mouse_px(-11.0, y0 + 4.0 - flick, 7.0, 11.0, dark)
	_mouse_px(-9.0, y0 + 1.0 - flick, 6.0, 4.0, dark)
	_mouse_px(-7.0, y0 + 14.0 - flick, 2.0, 5.0, fur_d)
	_mouse_px(-10.0, y0 + 5.0 - flick, 5.0, 9.0, fur_d)
	_mouse_px(-10.0, y0 + 5.0 - flick, 2.0, 6.0, fur_hi)
	_mouse_px(-8.0, y0 + 2.0 - flick, 4.0, 3.0, fur)
	_mouse_px(-8.0, y0 + 2.0 - flick, 2.0, 1.0, fur_hi)
	# Тельце столбиком: кромка, шубка, светлое брюшко.
	_mouse_px(-5.0, y0 + 9.0, 9.0, 12.0, dark)
	_mouse_px(-4.0, y0 + 10.0, 7.0, 10.0, fur)
	_mouse_px(0.0, y0 + 12.0, 3.0, 7.0, belly)
	# Задняя лапа — бедро и длинная ступня.
	_mouse_px(-5.0, y0 + 15.0, 6.0, 5.0, dark)
	_mouse_px(-4.0, y0 + 16.0, 4.0, 3.0, fur_d)
	_mouse_px(-3.0 + float(step), foot - 1.0, 6.0, 1.0, fur_d)
	if mix_head != 0:
		_draw_mix_head(Vector2(3.0, y0 + 6.0))
	else:
		# Голова: мордочка вперёд, глазок, нос; ушки с кисточками.
		_mouse_px(-1.0, y0 + 3.0, 8.0, 7.0, dark)
		_mouse_px(0.0, y0 + 4.0, 6.0, 5.0, fur)
		_mouse_px(5.0, y0 + 6.0, 2.0, 2.0, fur_hi)
		_mouse_px(7.0, y0 + 6.0, 1.0, 1.0, dark)
		_mouse_px(3.0, y0 + 5.0, 1.0, 1.0, dark)
		_mouse_px(2.0, y0 + 8.0, 3.0, 1.0, belly)
		_mouse_px(0.0, y0, 2.0, 3.0, dark)
		_mouse_px(0.0, y0 - 1.0, 1.0, 1.0, dark)
		_mouse_px(1.0, y0 + 1.0, 1.0, 2.0, fur)
		_mouse_px(3.0, y0, 2.0, 3.0, dark)
		_mouse_px(4.0, y0 - 1.0, 1.0, 1.0, dark)
		_mouse_px(3.0, y0 + 1.0, 1.0, 2.0, fur)
	# Передние лапки у груди и бубенчик на шее.
	_mouse_px(3.0, y0 + 12.0, 2.0, 2.0, fur_d)
	_mouse_px(1.0, y0 + 10.0, 2.0, 2.0, bell)
	_draw_mining_fx(Vector2(float(facing) * 6.0, y0 + 12.0))


## Улитка (грибное зелье, ADR-029 § 17): мягкое тельце, рожки с глазками, домик-спиралька в окрасе
## котика, на шее — бубенчик. Рисунок поворачивается брюшком к тому, за что она держится: к полу,
## стене или потолку; вперёд — куда ползёт. Зеркалит _mouse_px.
func _draw_snail() -> void:
	var side: int = _snail_side()
	var half: float = body.y * 0.5 if side == 0 or side == 2 else body.x * 0.5
	var rot: float = 0.0
	var dir: int = facing
	match side:
		1:
			rot = -PI * 0.5
			dir = 1 if vel.y <= 0.0 else -1
		-1:
			rot = PI * 0.5
			dir = -1 if vel.y <= 0.0 else 1
		2:
			rot = PI
			dir = -facing
	if side == 0:
		GroundShadow.draw(self, foot_point(), on_ground, 10.0)
	var coat: Color = Avatar.cat_coat(look)["base"] if Avatar.is_cat(look) else Color("#B07040")
	var shell: Color = Color("#A8683A").lerp(coat, 0.45)
	var shell_dk: Color = shell.darkened(0.35)
	var skin: Color = Color("#DCD27E")
	var skin_dk: Color = Color("#A89A50")
	var dark: Color = Color("#2A1E24")
	if _hit_flash > 0.0:
		skin = skin.lerp(Color(1.0, 0.45, 0.45), 0.6)
	var keep: int = facing
	facing = dir
	draw_set_transform(Vector2.ZERO, rot, Vector2.ONE)
	var y: float = half
	# Тельце вдоль того, за что держится.
	_mouse_px(-9.0, y - 4.0, 19.0, 4.0, dark)
	_mouse_px(-8.0, y - 3.0, 17.0, 2.0, skin)
	if mix_head != 0:
		_draw_mix_head(Vector2(9.0, y - 8.0))
	else:
		# Шейка и голова впереди, рожки с глазками.
		_mouse_px(6.0, y - 8.0, 5.0, 5.0, dark)
		_mouse_px(7.0, y - 7.0, 3.0, 4.0, skin)
		_mouse_px(7.0, y - 12.0, 1.0, 5.0, skin_dk)
		_mouse_px(9.0, y - 11.0, 1.0, 4.0, skin_dk)
		_mouse_px(7.0, y - 13.0, 1.0, 1.0, dark)
		_mouse_px(9.0, y - 12.0, 1.0, 1.0, dark)
	# Домик-спиралька.
	_mouse_px(-6.0, y - 14.0, 9.0, 11.0, dark)
	_mouse_px(-7.0, y - 13.0, 11.0, 9.0, dark)
	_mouse_px(-5.0, y - 13.0, 7.0, 9.0, shell)
	_mouse_px(-6.0, y - 12.0, 9.0, 7.0, shell)
	_mouse_px(-4.0, y - 11.0, 5.0, 5.0, shell_dk)
	_mouse_px(-3.0, y - 10.0, 3.0, 3.0, shell)
	_mouse_px(-2.0, y - 9.0, 1.0, 1.0, shell_dk)
	# Бубенчик на шее — как у котика.
	_mouse_px(5.0, y - 5.0, 2.0, 2.0, Color("#F2C230"))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	facing = keep
	_draw_mining_fx(Vector2.ZERO)   # заколдованная улитка копает (§ 24)


## Мячик (городское зелье, ADR-029 § 18): круглый котик в своём окрасе — ушки, глазки, пятнышко,
## носик и бубенчик. Отскочил — сплющился; летит быстро — вытянут; катится по земле — мордочка
## обегает круг (_ball_roll). Низ мячика — на ступнях котика: коробка тела та же.
func _draw_ball() -> void:
	var coat_set: Dictionary = Avatar.cat_coat(look) if Avatar.is_cat(look) else {}
	var coat: Color = coat_set.get("base", BALL_COLOR)
	var spot: Color = coat_set.get("p1", coat.darkened(0.3))
	var iris: Color = coat_set.get("iris", Color("#4A90E8"))
	var dark: Color = Color("#2A1E24")
	if _hit_flash > 0.0:
		coat = coat.lerp(Color(1.0, 0.45, 0.45), 0.6)
	var squash: float = clampf(_ball_squash / BALL_SQUASH_TIME, 0.0, 1.0)
	var stretch: float = 0.0 if on_ground else clampf(absf(vel.y) / Balance.BALL_CAT_BOUNCE_MAX, 0.0, 1.0)
	var a: float = BALL_R * (1.0 + 0.3 * squash - 0.12 * stretch)
	var b: float = BALL_R * (1.0 - 0.3 * squash + 0.15 * stretch)
	var c: Vector2 = Vector2(0.0, roundf(body.y * 0.5 - b - 1.0))
	GroundShadow.draw(self, foot_point(), on_ground, a * 2.0)
	# Ушки торчат над кругом: тёмная кромка, внутри розовое.
	for ear in [Vector2(-4.0, -8.5), Vector2(3.5, -8.5)] if mix_head == 0 else []:
		var e: Vector2 = _ball_pt(c, a, b, ear)
		_ball_rect(e, Vector2(4.0, 4.0), dark)
		_ball_rect(e + Vector2(0.0, 0.5), Vector2(2.0, 2.0), Avatar.CAT_PINK)
	_ball_rows(c, a + 1.0, b + 1.0, dark)
	_ball_rows(c, a, b, coat)
	_ball_rect(_ball_pt(c, a, b, Vector2(-4.0, -3.0)), Vector2(3.0, 3.0), spot)
	_ball_rect(_ball_pt(c, a, b, Vector2(-1.0, 4.0)), Vector2(2.0, 2.0), spot)
	if mix_head != 0:   # чужая голова торчит над мячиком и не катится вместе с ним
		_draw_mix_head(Vector2(2.0, c.y - b - 2.0))
	else:
		# Глазки и носик — к тому краю, куда мячик смотрит.
		for eye in [Vector2(0.5, -2.0), Vector2(4.5, -2.0)]:
			var p: Vector2 = _ball_pt(c, a, b, eye)
			_ball_rect(p, Vector2(2.0, 2.0), dark)
			_ball_rect(p + Vector2(0.0, -0.5), Vector2(1.0, 1.0), iris)
		_ball_rect(_ball_pt(c, a, b, Vector2(6.0, 0.5)), Vector2(1.0, 1.0), Avatar.CAT_PINK)
	# Бубенчик на шее — как у котика.
	var bell: Vector2 = _ball_pt(c, a, b, Vector2(2.5, 4.5))
	_ball_rect(bell, Vector2(2.0, 2.0), Color("#F2C230"))
	_ball_rect(bell + Vector2(0.0, 1.0), Vector2(1.0, 1.0), Color("#B8861A"))
	_draw_mining_fx(c)   # заколдованный мячик копает (§ 24)


## Точка рисунка мячика: local — от середины круга, «лицом вправо», без сплющивания. Поворот на
## _ball_roll, сплющивание до полуосей a и b, зеркало по facing.
func _ball_pt(c: Vector2, a: float, b: float, local: Vector2) -> Vector2:
	var r: Vector2 = local.rotated(_ball_roll)
	return c + Vector2(r.x * a / BALL_R * float(facing), r.y * b / BALL_R)


## Квадратик рисунка мячика размером size с серединой в точке at: пиксели — целые.
func _ball_rect(at: Vector2, size: Vector2, col: Color) -> void:
	draw_rect(Rect2((at - size * 0.5).round(), size), col)


## Круг мячика — овал с полуосями a и b и серединой c, строками пикселей.
func _ball_rows(c: Vector2, a: float, b: float, col: Color) -> void:
	var rows: int = ceili(b)
	for k in range(-rows, rows):
		var y: float = float(k) + 0.5
		var t: float = 1.0 - y * y / (b * b)
		if t <= 0.0:
			continue
		var half: float = roundf(a * sqrt(t))
		if half <= 0.0:
			continue
		draw_rect(Rect2(roundf(c.x) - half, roundf(c.y) + float(k), half * 2.0, 1.0), col)


## Перо погасло в воздухе: котик держит над головой пёрышко и опускается на нём. Рисунок
## котика выше его коробки (ушки): пёрышко — над ушками, очином к макушке.
const FEATHER_ROWS: Array = [0.0, 1.0, 2.0, 2.0, 2.0, 1.0, 1.0, 0.0]


## Фонарик-светлячок в лапе (#1229): светит вперёд (World.flashlight_beam). Птичке, улитке и
## мячику держать его нечем, спящему — незачем.
func holds_flashlight() -> bool:
	return _held_id() == IDs.I.FLASHLIGHT and not is_bird() and not is_snail() and not is_ball() and not sleeping


## Фонарик в лапе (#1229): медный корпус со светлячком у перчатки и тёплый луч вперёд. Луч ярче там,
## где темно: под землёй и ночью; днём наверху его почти не видно. Цвет луча поделён на затемнение
## мира (CanvasModulate, как у ниток света): ночью он не гаснет вместе с миром.
const FLASH_CASE: Color = Color("#C87533")
const FLASH_CORE: Color = Color("#FFE27A")


func _draw_flashlight(lay: Dictionary) -> void:
	var glove: Vector2 = (lay["glove"] as Rect2).get_center().round()
	var f: float = float(facing)
	var under: bool = World.explore_radius_at(World.world_to_cell(global_position)) == Balance.FOG_RADIUS
	var dark: float = 1.0 if under else clampf(1.0 - Game.daylight(), 0.12, 1.0)
	var amb: Color = SkyBackdrop.ambient(Game.daylight())
	var glow: Color = Color(1.0 / maxf(amb.r, 0.25), 0.92 / maxf(amb.g, 0.25), 0.55 / maxf(amb.b, 0.25), 0.32 * dark)
	var far: float = 88.0
	var spread: float = far * tan(deg_to_rad(Balance.FLASHLIGHT_HALF_ANGLE))
	var tip: Vector2 = glove + Vector2(f * 4.0, 0.0)
	draw_polygon(PackedVector2Array([tip, tip + Vector2(f * far, -spread), tip + Vector2(f * far, spread)]),
			PackedColorArray([glow, Color(glow, 0.0), Color(glow, 0.0)]))
	var edge: Color = Color(0.20, 0.16, 0.30)
	draw_rect(Rect2(glove + Vector2(-2.0, -3.0), Vector2(6.0, 6.0)), edge)
	draw_rect(Rect2(glove + Vector2(-1.0, -2.0), Vector2(4.0, 4.0)), FLASH_CASE)
	draw_rect(Rect2(glove + Vector2(0.0 if f > 0.0 else -1.0, -1.0) + Vector2(f, 0.0), Vector2(2.0, 2.0)), FLASH_CORE)
	draw_rect(Rect2(glove + Vector2(-1.0, -5.0), Vector2(4.0, 2.0)), edge)


## Что у героя в лапе: свой и прокси — выбранная ячейка, марионетка — предмет из сети.
func _held_id() -> int:
	if net_role == NetRole.PUPPET:
		return net_held
	return inv.selected_stack().id if inv != null else 0


## Сачок в лапе (#1210, ADR-025 § 11): палка из перчатки вперёд и вверх, на конце — обруч с
## сеткой. Только что взмахнул — сачок опущен вперёд, к птице.
const NET_RING: Array = [Vector2i(-1, -4), Vector2i(0, -4), Vector2i(1, -4), Vector2i(2, -3), Vector2i(3, -2),
		Vector2i(3, -1), Vector2i(3, 0), Vector2i(3, 1), Vector2i(2, 2), Vector2i(1, 3), Vector2i(0, 3), Vector2i(-1, 3),
		Vector2i(-2, 2), Vector2i(-3, 1), Vector2i(-3, 0), Vector2i(-3, -1), Vector2i(-3, -2), Vector2i(-2, -3)]


func _draw_net_hold(lay: Dictionary) -> void:
	var glove: Vector2 = (lay["glove"] as Rect2).get_center().round()
	var f: float = float(facing)
	var swing: bool = slash_cd > 0.2
	var step: Vector2 = Vector2(f, 0.0) if swing else Vector2(f, -1.0)
	var edge: Color = Color(0.20, 0.16, 0.30)
	var stick: Color = Color("#9A6A3A")
	var rim: Color = Color("#C08A4A")
	var mesh: Color = Color("#E8D9A8")
	var tip: Vector2 = glove + step * 6.0
	for k in 7:
		draw_rect(Rect2(glove + step * float(k) - Vector2(1.0, 1.0), Vector2(3.0, 3.0)), edge)
	for k in 7:
		draw_rect(Rect2(glove + step * float(k), Vector2(1.0, 1.0)), stick)
	var hoop: Vector2 = tip + (Vector2(f * 4.0, 0.0) if swing else Vector2(f * 3.0, -3.0))
	for p in NET_RING:
		draw_rect(Rect2(hoop + Vector2(p) - Vector2(1.0, 1.0), Vector2(3.0, 3.0)), edge)
	for y in range(-3, 3):
		for x in range(-2, 3):
			if (x + y) % 2 == 0:
				draw_rect(Rect2(hoop + Vector2(float(x), float(y)), Vector2(1.0, 1.0)), mesh)
	for p in NET_RING:
		draw_rect(Rect2(hoop + Vector2(p), Vector2(1.0, 1.0)), rim)


func _draw_feather_hold() -> void:
	var sway: float = roundf(sin(_breath * 3.0))
	var base: Vector2 = Vector2(float(facing) * 2.0 + sway, -body.y * 0.5 - 12.0)
	var edge: Color = Color(0.20, 0.16, 0.30)
	var vane: Color = Color(0.86, 0.84, 0.96)
	# Очин: короткая чёрточка от макушки к перу.
	draw_rect(Rect2(base.x - 1.0, base.y, 3.0, 4.0), edge)
	draw_rect(Rect2(base.x, base.y, 1.0, 3.0), vane)
	for pass_i in 2:
		for i in FEATHER_ROWS.size():
			var p: Vector2 = base + Vector2(float(facing) * float(i), -float(i))
			var half: float = float(FEATHER_ROWS[i])
			if pass_i == 0:
				draw_rect(Rect2(p.x - half - 1.0, p.y - 1.0, half * 2.0 + 3.0, 3.0), edge)
			else:
				draw_rect(Rect2(p.x - half, p.y, half * 2.0 + 1.0, 1.0), FEATHER_COLOR if i >= 5 else vane)


## Глазки: спит — закрыты (шерсть и тёмная чёрточка), устал — веки опущены наполовину.
func _draw_sleepy_eyes(lay: Dictionary, closed: bool) -> void:
	if not Avatar.is_cat(look):
		return
	var coat: Color = Avatar.cat_coat(look)["base"]
	for key in ["eye_b", "eye_f"]:
		var e: Rect2 = lay.get(key, Rect2())
		if e.size == Vector2.ZERO:
			continue
		if closed:
			draw_rect(e, coat)
			draw_rect(Rect2(e.position.x, e.end.y - 1.0, e.size.x, 1.0), Color("#2A1E24"))
		else:
			# Веко наполовину: шерсть сверху и тёмная кромка века.
			var lid: float = ceilf(e.size.y * 0.5)
			draw_rect(Rect2(e.position, Vector2(e.size.x, lid)), coat)
			draw_rect(Rect2(e.position + Vector2(0.0, lid), Vector2(e.size.x, 1.0)), Color("#2A1E24"))


## «z Z» над спящим (или одна «z» у уставшего) — белые пиксельные буквы.
func _draw_zzz(at: Vector2, alpha: float) -> void:
	var t: float = fmod(_breath * 0.5, 2.0)
	var c: Color = Color(0.88, 0.92, 1.0, clampf(alpha, 0.0, 1.0))
	var p1: Vector2 = (at + Vector2(0.0, -t * 4.0)).round()
	_z_glyph(p1, 4.0, c)
	if alpha >= 1.0:
		_z_glyph((at + Vector2(-float(facing) * 7.0, -9.0 - t * 4.0)).round(), 5.0, Color(c, 1.0 - t * 0.35))


func _z_glyph(p: Vector2, s: float, c: Color) -> void:
	draw_rect(Rect2(p, Vector2(s, 1.0)), c)
	for k in range(1, int(s) - 1):
		draw_rect(Rect2(p + Vector2(s - 1.0 - float(k), float(k)), Vector2(1.0, 1.0)), c)
	draw_rect(Rect2(p + Vector2(0.0, s - 1.0), Vector2(s, 1.0)), c)


## Трюк в полёте длится столько секунд с отрыва (рисунок): сноуборд за это время делает
## один оборот сальто с грэбом, лыжник держит «ножницы».
const SKI_FLIP_TIME: float = 0.7
## «Ножницы» лыжника: лыжи разведены на столько радиан — передняя носом вверх, задняя вниз.
const SKI_SPLIT_ANGLE: float = 0.6


## На чём котик сейчас едет: санки, лыжи или сноуборд под лапами (IDs.I.*), 0 — идёт пешком.
func ride_gear() -> int:
	return ski_gear() if ski_pose() else 0


## Идёт трюк в полёте (docs/ski.md): слетел с трамплина или с разгона — SKI_FLIP_TIME с
## отрыва сноуборд крутит сальто с грэбом, а лыжник делает «ножницы». Сел — трюк кончился.
func tricking() -> bool:
	return not on_ground and ski_trick > 0.0 and ski_trick < SKI_FLIP_TIME


## Время трюка у героя, которого этот процесс не считает сам (марионетка, прокси хоста).
## По сети идут позиция, скорость и «на земле», а трюк каждый показывает сам, по тому же
## правилу, что и владелец: слетел со снега быстрее бега — трюк пошёл, сел — кончился.
var _view_ground: bool = true


func _tick_trick_view(dt: float, ride_pose: bool) -> void:
	if on_ground or not ride_pose:
		_ski_air = false
		ski_trick = 0.0
	elif _view_ground and absf(vel.x) > SPEED:
		_ski_air = true
	_view_ground = on_ground
	if _ski_air:
		ski_trick += dt


## Поза на снаряжении (docs/ski.md): на санках котик сидит, на сноуборде стоит боком
## (на горке лапка ниже по склону длиннее, в сальто — грэб), на лыжах — обычная стойка,
## в трюке — «ножницы».
func ride_stance(ride: int) -> int:
	match ride:
		IDs.I.SLED:
			return Avatar.POSE_SIT
		IDs.I.SKIS:
			return Avatar.POSE_SKI_SPLIT if tricking() else Avatar.POSE_STAND
		IDs.I.SNOWBOARD:
			if tricking():
				return Avatar.POSE_BOARD_GRAB
			var down: int = World.slope_down_dir(foot_point()) if on_ground else 0
			if down == 0:
				return Avatar.POSE_BOARD
			return Avatar.POSE_BOARD_DOWN if down == facing else Avatar.POSE_BOARD_UP
	return Avatar.POSE_STAND


## На горке санки и доска лежат на склоне, а котик на них наклоняется по ходу только на
## эту долю угла горки: с большой головой полный наклон читается как падение носом вниз.
const RIDE_LEAN: float = 0.5


## Наклон рисунка котика на горке, рад: на санках он сидит, на доске лапки в креплениях —
## клонится вместе с ними. Лыжник стоит прямо, наклонены только лыжи.
func ride_lean(ride: int) -> float:
	if ride == IDs.I.SLED or ride == IDs.I.SNOWBOARD:
		return slope_angle() * RIDE_LEAN
	return 0.0


## Наклон горки под лапами, рад: ◣ (спуск вправо) — нос вниз вправо, ◢ — влево; на снежном
## скате крыши — его наклон (#1010); 0 — ровно или в воздухе.
func slope_angle() -> float:
	if not on_ground:
		return 0.0
	var sd: int = World.slope_down_dir(foot_point())
	if sd == 0:
		return atan(roof_snow_dy())
	return PI * 0.25 * float(sd)


## Преобразование рисунка на горке и в сальто (docs/ski.md). Тело стоит на склоне углом —
## рисунок опущен к снегу, чтобы лапы и снаряжение стояли на нём. На санках и доске котик
## ещё и наклонён по ходу (ride_lean) вокруг середины ступней. Сноуборд в полёте после
## трамплина крутит сальто вокруг середины тела. Тем же преобразованием рисуется огонёк
## переклички (NetTeam.RollcallLamp). ride — ride_gear(); −1 — узнать самому.
func ride_xform(ride: int = -1) -> Transform2D:
	if ride < 0:
		ride = ride_gear()
	var sink: float = roundf(World.slope_sink(foot_point())) if on_ground else 0.0
	if ride == IDs.I.SNOWBOARD and tricking():
		return Transform2D(-float(facing) * TAU * (ski_trick / SKI_FLIP_TIME), Vector2(0.0, sink))
	var tilt: float = ride_lean(ride)
	if tilt == 0.0:
		return Transform2D(0.0, Vector2(0.0, sink))
	var pivot: Vector2 = Vector2(0.0, body.y * 0.5)
	return Transform2D(tilt, pivot + Vector2(0.0, sink) - pivot.rotated(tilt))


## Санки, лыжи или сноуборд под лапами. ang — наклон предмета относительно рисунка, рад:
## угол горки без наклона самого рисунка (ride_lean). split — «ножницы» лыжника: каждая
## лыжа на своей лапке, передняя носом вверх, задняя носом вниз. Пиксельные
## прямоугольники цвета предмета (как иконка в рюкзаке).
func _draw_ski_gear(id: int, ang: float, split: bool = false) -> void:
	var col: Color = DB.item_color(id)
	var dark: Color = col.darkened(0.35)
	var hi: Color = col.lightened(0.3)
	var steel: Color = Color("#7E8CA4")
	var out: Color = DB.ICON_OUT
	var f: float = float(facing)
	var foot: float = body.y * 0.5
	# Группы частей: [части, крепление (x вдоль хода, y вниз от ступней), наклон]. Часть —
	# [x0, y0, w, h, цвет] в осях предмета от его крепления.
	var groups: Array = []
	match id:
		IDs.I.SLED:
			# Санки: сиденье-рейки под котиком, ножки и стальной полоз с завитком спереди.
			groups = [[[[-8.0, -3.0, 15.0, 1.0, hi], [-8.0, -2.0, 15.0, 1.0, col], [-8.0, -1.0, 15.0, 1.0, dark],
					[-6.0, 0.0, 1.0, 2.0, Color("#5E6B78")], [4.0, 0.0, 1.0, 2.0, Color("#5E6B78")],
					[-9.0, 2.0, 18.0, 1.0, steel], [9.0, 0.0, 1.0, 2.0, steel], [8.0, -1.0, 1.0, 1.0, steel]],
					Vector2.ZERO, ang]]
		IDs.I.SKIS:
			# Две лыжи: дальняя темнее, носы загнуты вверх по ходу.
			var far: Array = [[-10.0, -1.0, 19.0, 1.0, dark], [9.0, -2.0, 1.0, 1.0, dark]]
			var near: Array = [[-9.0, 0.0, 20.0, 1.0, col], [11.0, -1.0, 1.0, 1.0, col], [12.0, -2.0, 1.0, 1.0, hi],
					[-2.0, -1.0, 3.0, 1.0, out]]
			if split:
				groups = [[far, Vector2(-Avatar.STANCE_X, 0.0), SKI_SPLIT_ANGLE * f],
						[near, Vector2(Avatar.STANCE_X, -Avatar.SPLIT_LIFT), -SKI_SPLIT_ANGLE * f]]
			else:
				groups = [[far + near, Vector2.ZERO, ang]]
		IDs.I.SNOWBOARD:
			# Доска: скруглённые концы, жёлтая полоса, крепления под лапами.
			groups = [[[[-8.0, 0.0, 16.0, 2.0, col], [-9.0, 0.0, 1.0, 1.0, col], [8.0, 0.0, 1.0, 1.0, col],
					[-8.0, 0.0, 16.0, 1.0, hi], [-1.0, 0.0, 2.0, 2.0, Color("#FFD86E")],
					[-5.0, -1.0, 3.0, 1.0, out], [2.0, -1.0, 3.0, 1.0, out]], Vector2.ZERO, ang]]
	for g in groups:
		var at: Vector2 = Vector2((g[1] as Vector2).x * f, (g[1] as Vector2).y + foot)
		for pt in g[0]:
			var r: Rect2 = Rect2(float(pt[0]) * f, float(pt[1]), float(pt[2]), float(pt[3]))
			if f < 0.0:
				r.position.x -= float(pt[2])   # зеркало по ходу: нос всегда впереди
			var pts: PackedVector2Array = PackedVector2Array()
			for c in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
				pts.append(c.rotated(float(g[2])) + at)
			draw_colored_polygon(pts, pt[4])


const WING: Color = Color(0.60, 0.54, 0.78)
const WING_FAR: Color = Color(0.42, 0.37, 0.58)
const WING_EDGE: Color = Color(0.88, 0.84, 0.98)


## Элитры за спиной: сложенные — узкий клин вдоль ранца, в полёте — два крыла
## назад и вверх. Наклон крыльев следует тангажу: в пике они прижаты.
func _draw_elytra(lay: Dictionary) -> void:
	var bp: Rect2 = lay.get("backpack", Rect2(-6.0, -8.0, 4.0, 10.0))
	var f: float = float(facing)
	var a: Vector2 = Vector2(bp.get_center().x, bp.position.y + 1.0)
	if not gliding:
		draw_colored_polygon(PackedVector2Array([a, a + Vector2(-f * 4.0, 2.0),
				a + Vector2(-f * 4.0, 12.0), a + Vector2(-f * 2.0, 14.0), a + Vector2(0.0, 10.0)]), WING_FAR)
		return
	var sweep: float = clampf(glide_pitch, -0.6, 1.2) * 5.0
	var flutter: float = roundf(sin(_breath * 9.0) * 0.6)
	var far: PackedVector2Array = PackedVector2Array([a, a + Vector2(-f * 15.0, -9.0 + sweep),
			a + Vector2(-f * 20.0, -6.0 + sweep + flutter), a + Vector2(-f * 13.0, 1.0 + sweep * 0.5),
			a + Vector2(-f * 3.0, 5.0)])
	var near: PackedVector2Array = PackedVector2Array([a + Vector2(0.0, 1.0),
			a + Vector2(-f * 13.0, -5.0 + sweep), a + Vector2(-f * 19.0, -1.0 + sweep + flutter),
			a + Vector2(-f * 11.0, 4.0 + sweep * 0.5), a + Vector2(-f * 2.0, 7.0)])
	draw_colored_polygon(far, WING_FAR)
	draw_colored_polygon(near, WING)
	draw_line(near[0], near[1], WING_EDGE, 1.0)
	draw_line(near[1], near[2], WING_EDGE, 1.0)


## Индикатор копки: контур клетки, полоса прогресса и резак-луч из перчатки.
## Читается за долю секунды: видно ЧТО копают и СКОЛЬКО осталось.
## pivot — откуда растёт луч (центр перчатки). Рисунок только из mining_progress
## и mining_cell: марионетка в сети видит тот же луч, что и копающий.
func _draw_mining_fx(pivot: Vector2) -> void:
	if mining_cell.x < 0 or mining_progress <= 0.0:
		return
	var cell_pos: Vector2 = World.cell_to_world(mining_cell) - global_position
	var half: Vector2 = Vector2(World.TILE, World.TILE) * 0.5
	var cell_rect: Rect2 = Rect2(cell_pos - half, half * 2.0)
	# Контур клетки — видно, ЧТО копают.
	draw_rect(cell_rect, Color(1.0, 0.85, 0.35, 0.9), false, 1.5)
	# Полоса прогресса — видно, СКОЛЬКО осталось.
	var bar_w: float = World.TILE * 0.9
	var bar_x: float = cell_rect.position.x + (World.TILE - bar_w) * 0.5
	var bar_y: float = cell_rect.end.y - 3.0
	draw_rect(Rect2(bar_x, bar_y, bar_w, 2.5), Color(0.0, 0.0, 0.0, 0.65))
	draw_rect(Rect2(bar_x, bar_y, bar_w * clampf(mining_progress, 0.0, 1.0), 2.5), Color(1.0, 0.78, 0.28))
	# Резак-луч: квадраты от перчатки до центра клетки, без клампа длины.
	var marks: Dictionary = _mine_beam_marks(pivot, cell_pos, mining_progress)
	for m in marks["squares"]:
		draw_rect(m["rect"], m["color"])
	# Трещины — поверх тайла, под вспышкой удара.
	for m in marks["cracks"]:
		draw_rect(m["rect"], m["color"])
	if not marks["flash"].is_empty():
		draw_rect(marks["flash"]["rect"], marks["flash"]["color"])
	# Кирка-коготь в лапе — поверх луча: видно, чем котик копает.
	for pt in pick_marks(pivot, cell_pos, mining_progress, pick_tier()):
		draw_colored_polygon(pt["points"], pt["color"])


## Ритм удара света, доля прогресса. Тот же шаг, что у звука mine и крошки.
const MINE_BEAT: float = 0.35
## Свет луча. Трещины — тот же цвет, не цвет тайла: на светлом и тёмном читаются одинаково.
const MINE_LIGHT: Color = Color(1.0, 0.93, 0.62)
## Окно вспышки после бита, доля прогресса. Уголь (1,8 с) проходит его за ~0,07 с.
const MINE_FLASH_WIN: float = 0.04


## Квадраты резака, трещины и вспышка удара. Только из прогресса и двух точек:
## сеть не шлёт фазу, марионетка считает то же самое. Длину не клампим —
## луч дотягивается до клетки на всём REACH.
## squares: 2 квадрата, с прогресса 0,5 — 3. Толщина 2, с 0,35 — 3, с 0,7 — 4.
## На бите (остаток прогресса < MINE_FLASH_WIN) каждый квадрат, кроме последнего,
## прыгает на 2 px к клетке, в клетке вспышка 4×4. Последний квадрат стоит
## в центре клетки и на бите не двигается. Трещины: одна с 0,35, вторая с 0,7.
func _mine_beam_marks(pivot: Vector2, cell_pos: Vector2, progress: float) -> Dictionary:
	var p: float = clampf(progress, 0.0, 1.0)
	var phase: float = fmod(p, MINE_BEAT)
	var striking: bool = phase < MINE_FLASH_WIN
	var to_cell: Vector2 = cell_pos - pivot
	var dist: float = to_cell.length()
	var dir: Vector2 = to_cell / dist if dist > 0.001 else Vector2.RIGHT
	var kick: float = 2.0 if striking else 0.0
	var thick: float = 4.0 if p >= 0.7 else (3.0 if p >= MINE_BEAT else 2.0)
	var n: int = 3 if p >= 0.5 else 2
	var squares: Array = []
	for i in n:
		var t: float = float(i + 1) / float(n)
		var sz: float = thick if i < n - 1 else thick + 1.0
		# Рывок целиком на 2 px, не доля длины: иначе на REACH сдвиг меньше пикселя.
		var c: Vector2 = pivot + dir * (dist * t + (kick if i < n - 1 else 0.0))
		var a: float = 0.55 + 0.4 * t
		squares.append({
			"rect": Rect2(c - Vector2(sz, sz) * 0.5, Vector2(sz, sz)),
			"color": Color(MINE_LIGHT.r, MINE_LIGHT.g, MINE_LIGHT.b, a),
		})
	var cracks: Array = []
	# Два прямоугольника внутри клетки 16 px, не на полосе прогресса (низ клетки).
	if p >= MINE_BEAT:
		cracks.append({
			"rect": Rect2(cell_pos + Vector2(-5.0, -4.0), Vector2(6.0, 2.0)),
			"color": Color(MINE_LIGHT.r, MINE_LIGHT.g, MINE_LIGHT.b, 0.9),
		})
	if p >= 0.7:
		cracks.append({
			"rect": Rect2(cell_pos + Vector2(1.0, -1.0), Vector2(2.0, 5.0)),
			"color": Color(MINE_LIGHT.r, MINE_LIGHT.g, MINE_LIGHT.b, 0.9),
		})
	var flash: Dictionary = {}
	if striking:
		flash = {
			"rect": Rect2(cell_pos - Vector2(2.0, 2.0), Vector2(4.0, 4.0)),
			"color": Color(1.0, 0.98, 0.82, 0.95),
		}
	return {"squares": squares, "cracks": cracks, "flash": flash, "kick": kick}


## Замах кирки-когтя между ударами, рад: на бите клюв смотрит в клетку, посередине поднят.
const PICK_SWING: float = 1.0
## Кирка в осях «вдоль рукояти от лапы, поперёк»: [x, y, ширина, высота, что это]. Клюв —
## коготь на дальнем конце: короткий верхний зуб и длинный нижний, загнутый к лапе.
const PICK_PARTS: Array = [
	[-2.0, -0.5, 9.0, 1.0, "wood"], [-2.0, 0.5, 9.0, 1.0, "wood_d"],
	[6.0, -3.0, 2.0, 7.0, "head"], [7.0, -3.0, 1.0, 6.0, "head_hi"],
	[5.0, -4.0, 2.0, 1.0, "head_hi"], [5.0, 4.0, 2.0, 1.0, "head"], [4.0, 5.0, 2.0, 1.0, "head_d"],
]


## Кирка-коготь в лапе копающего: многоугольники [{points, color}] в осях героя. Пусто — кирки
## нет (tier 0) или котик не копает. Только из прогресса, двух точек и ступени: марионетка в
## сети рисует то же самое. Замах идёт в такт лучу (MINE_BEAT); клюв всегда загнут вниз.
func pick_marks(pivot: Vector2, cell_pos: Vector2, progress: float, tier: int) -> Array:
	var item: int = Balance.pick_item(tier)
	if item == IDs.I.NONE or progress <= 0.0:
		return []
	var to_cell: Vector2 = cell_pos - pivot
	var side: float = -1.0 if to_cell.x < 0.0 else 1.0
	var phase: float = fmod(clampf(progress, 0.0, 1.0), MINE_BEAT) / MINE_BEAT
	var ang: float = to_cell.angle() - side * sin(phase * PI) * PICK_SWING
	var head: Color = DB.item_color(item)
	var tones: Dictionary = {"wood": DB.WOOD, "wood_d": DB.WOOD_D, "head": head,
			"head_hi": head.lightened(0.35), "head_d": head.darkened(0.3)}
	var out: Array = []
	for part in PICK_PARTS:
		# Зеркало поперёк рукояти: слева от героя ось «поперёк» смотрит вверх, а коготь — вниз.
		var y0: float = float(part[1]) if side > 0.0 else -float(part[1]) - float(part[3])
		var r: Rect2 = Rect2(float(part[0]), y0, float(part[2]), float(part[3]))
		var pts: PackedVector2Array = PackedVector2Array()
		for c in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
			pts.append(c.rotated(ang) + pivot)
		out.append({"points": pts, "color": tones[String(part[4])]})
	return out


func _make_slash_fx(p: Vector2) -> void:
	_fx(NetCodec.Fx.SLASH, p)


## Размер хотбара при создании героя (#161): из профиля; поля нет — 6 на сенсорном
## экране или с --touch, иначе 10. Файл здесь не пишем: умолчание записывает меню.
static func hotbar_from_profile() -> int:
	var saved: int = Profile.read_hotbar()
	if saved > 0:
		return saved
	return Inventory.default_hotbar(DisplayServer.is_touchscreen_available(), OS.get_cmdline_user_args())


## Применить размер хотбара из меню или профиля. Сужение переносит ячейки 7–10
## в рюкзак; что не влезло — падает под ноги (ItemEntity.drop), ничего не теряется.
func apply_hotbar_size(n: int) -> void:
	if inv == null:
		return
	var spilled: Array[ItemStack] = inv.set_hotbar_size(n)
	for s in spilled:
		ItemEntity.drop(s.id, s.count, global_position, s.dna)


# ------------------------------------------------- СОХРАНЕНИЕ (#37)
## Позиция, здоровье, инвентарь с хотбаром (первые hotbar_size слотов) и
## кулдауны. Копка, ремонт и прогресс терминала — по нажатию, не пишутся.
func save_state() -> Dictionary:
	var slots_out: Array = []
	for s in inv.slots:
		slots_out.append([s.id, s.count] if s.dna == 0 else [s.id, s.count, s.dna])
	var out: Dictionary = {
		# В редакторе карты котик висит над миром: в файл идёт место, где он стоял. В гостях —
		# место у двери на улице (street_pos).
		"pos": _edit_home if editing else street_pos(), "vel": vel, "on_ground": on_ground, "facing": facing,
		"hp": hp, "inv": slots_out, "selected": inv.selected,
		"seen": inv.seen_items.keys(),
		"chopped": trees_chopped,
		"invuln": invuln, "emp_cd": emp_cd, "slash_cd": slash_cd, "noise": noise,
		"regen": _regen, "fatigue": fatigue,
		"fountain_drink": fountain_drink_day, "fountain_wish": fountain_wish_day,
		"rent": _rent_saved(),
		# Подарки рассвета (Perks): маска, ждёт ли подарок выбора, смена «Девяти жизней»; сроки
		# подарков, рассветы и часы игры героя, отметка прошлого подарка (ADR-021, § 8).
		"perks": perks, "gift": gift_pending, "life_day": life_day,
		"perk_until": Array(perk_until), "gift_dawns": gift_dawns, "gift_clock": gift_clock, "gift_at": gift_at,
		# Перо ночной птицы (ADR-025): сколько секунд герой ещё птичка и опускается ли на пёрышке.
		"bird": bird_t, "feather_fall": feather_fall,
		# Мышиное зелье (ADR-029): сколько секунд герой ещё мышка и ждёт ли он простора, чтобы
		# вырасти (срок вышел в тесноте). Место в записи — середина его нынешней коробки.
		"mouse": mouse_t, "mouse_tight": mouse_tight,
		# Огненное зелье (ADR-029 § 14): сколько секунд герой ещё саламандра и всплывает ли он
		# из лавы без срока.
		"fire": salamander_t, "fire_hot": salamander_hot,
		# Ледяное зелье (§ 15): сколько секунд герой ещё пингвин и всплывает ли он без срока.
		"ice": penguin_t, "ice_wet": penguin_wet,
		# Горное зелье (§ 16): сколько секунд герой ещё крот.
		"mole": mole_t,
		# Грибное зелье (§ 17): сколько секунд герой ещё улитка.
		"snail": snail_t,
		# Городское зелье (§ 18): сколько секунд герой ещё мячик.
		"ball": ball_t,
		# Лесное зелье (§ 21): сколько секунд герой ещё белка.
		"squirrel": squirrel_t,
		# Песчаное зелье (§ 22): сколько секунд герой ещё ящерица и выбирается ли из песка без срока.
		"sand": lizard_t, "sand_in": lizard_sanded,
		# Чары склянки и смесь зелий (§ 24): заколдован ли, чья голова, из чего «Расколдунчик».
		"prank": prank_short, "mix": mix_head, "cure": cure_item,
	}
	var mark: Variant = BirdSplash.saved_at(self)
	if mark != null:
		out["bird_splash"] = mark
	return out


## Сроки проката для сохранения: [[снаряжение, секунд], …].
func _rent_saved() -> Array:
	var out: Array = []
	for gear in rent_left.keys():
		if float(rent_left[gear]) > 0.0:
			out.append([int(gear), float(rent_left[gear])])
	return out


func load_state(d: Dictionary) -> void:
	reactions.reset()
	_team_at = -INF
	_team_dir = 0.0
	global_position = d.get("pos", global_position)
	_ledge_from = -INF   # записался на карнизе — на нём и стоит (ADR-026)
	if editing:   # загрузка в редакторе карты: это место котика, сам он остаётся над миром
		_edit_home = global_position
		global_position = Vector2(global_position.x, GHOST_Y)
	vel = d.get("vel", Vector2.ZERO)
	on_ground = bool(d.get("on_ground", false))
	_fall_from = INF   # загрузка — не падение
	_fall_prev = Vector2.INF
	facing = int(d.get("facing", facing))
	hp = float(d.get("hp", max_hp()))
	var src: Array = d.get("inv", [])
	for i in inv.size:
		var e = src[i] if i < src.size() else null
		if e is Array and e.size() >= 2 and int(e[1]) > 0:
			inv.slots[i] = ItemStack.new(int(e[0]), int(e[1]), Plant.seed_memory(int(e[0]), int(e[2]) if e.size() > 2 else 0))
		else:
			inv.slots[i] = ItemStack.new()
	inv.selected = clampi(int(d.get("selected", 0)), 0, inv.hotbar_size - 1)
	inv.seen_items = {}
	if d.has("seen"):
		for id in d["seen"]:
			inv.seen_items[int(id)] = true
	else:
		for id in inv.held_ids():
			inv.seen_items[id] = true
	# Сколько дорубил (#1503): урок «как рубить» на карточке — пока это 0. В файлах старее этого
	# счёта нет: брёвна уже бывали в рюкзаке — рубить герой умеет (запись прогона ребёнка: после
	# загрузки старой игры карточка снова мигала у каждого ствола).
	trees_chopped = int(d.get("chopped", 1 if inv.seen_items.has(IDs.I.LOG) else 0))
	invuln = float(d.get("invuln", 0.0))
	# Файл записан, пока котик сидел в вентиляции (укрытие снято, #705): он стоит рядом с
	# ней, а от шести секунд неуязвимости остаётся столько же, сколько давал выход из неё.
	if bool(d.get("hiding", false)):
		invuln = minf(invuln, 0.6)
	emp_cd = float(d.get("emp_cd", 0.0))
	slash_cd = float(d.get("slash_cd", 0.0))
	noise = float(d.get("noise", 0.0))
	_regen = float(d.get("regen", 0.0))
	fatigue = clampf(float(d.get("fatigue", 0.0)), 0.0, Balance.FATIGUE_MAX)
	fountain_drink_day = int(d.get("fountain_drink", -1))
	fountain_wish_day = int(d.get("fountain_wish", -1))
	rent_left = {}
	for e in d.get("rent", []):
		if e is Array and e.size() >= 2 and Balance.RENT_ITEM.has(int(e[0])) and float(e[1]) > 0.0:
			rent_left[int(e[0])] = float(e[1])
	_rent_warned = {}
	_rent_over = {}
	_set_perks(int(d.get("perks", 0)))
	gift_pending = bool(d.get("gift", false)) and WorldPack.gifts()
	gift_fresh = false
	_gift_synced = false   # владелец у клиента: герой другой (соседний мир) — маска придёт заново
	life_day = int(d.get("life_day", -1))
	# Файл до сроков подарков: срок старым подаркам назначит первый же рассвет (_gift_expire),
	# а пауза между подарками считается выдержанной.
	perk_until = _no_terms()
	var terms = d.get("perk_until", [])
	if terms is Array:
		for k in mini((terms as Array).size(), perk_until.size()):
			perk_until[k] = maxi(0, int(terms[k])) if (perks & (1 << k)) != 0 else 0
	gift_dawns = maxi(0, int(d.get("gift_dawns", 0)))
	gift_clock = maxf(0.0, float(d.get("gift_clock", 0.0)))
	gift_at = float(d.get("gift_at", -Perks.GAP))
	_gift_day = -1
	# Перо ночной птицы (ADR-025): записался птичкой — птичкой и загрузился, с тем же остатком;
	# опускался на пёрышке — опускается дальше. Иначе загрузка в небе стала бы падением.
	if is_bird():
		bird_t = 0.0
		flying = false
	feather_fall = bool(d.get("feather_fall", false))
	bird_begin(clampf(float(d.get("bird", 0.0)), 0.0, Balance.FEATHER_TIME))
	feather_fall = feather_fall and not is_bird()
	# Мышиное зелье (ADR-029): записался мышкой — мышкой и загрузился, с тем же остатком;
	# ждал простора — ждёт дальше. Место в записи уже стоит по малой коробке: ступни не двигаем.
	mouse_t = 0.0
	mouse_tight = false
	body = SIZE
	prank_short = bool(d.get("prank", false))
	var most: float = Balance.PRANK_TIME if prank_short else Balance.POTION_TIME
	var mouse_left: float = clampf(float(d.get("mouse", 0.0)), 0.0, most)
	if (mouse_left > 0.0 or bool(d.get("mouse_tight", false))) and not is_bird():
		body = MOUSE_SIZE
		mouse_t = mouse_left
		mouse_tight = mouse_left <= 0.0
		mouse_turns += 1
	# Огненное зелье (ADR-029 § 14): записался саламандрой — саламандрой и загрузился; всплывал
	# из лавы без срока — всплывает дальше.
	salamander_t = 0.0
	salamander_hot = false
	var fire_left: float = clampf(float(d.get("fire", 0.0)), 0.0, most)
	if (fire_left > 0.0 or bool(d.get("fire_hot", false))) and not is_shaped():
		salamander_t = fire_left
		salamander_hot = fire_left <= 0.0
		salamander_turns += 1
	# Ледяное зелье (§ 15): записался пингвином — пингвином и загрузился.
	penguin_t = 0.0
	penguin_wet = false
	var ice_left: float = clampf(float(d.get("ice", 0.0)), 0.0, most)
	if (ice_left > 0.0 or bool(d.get("ice_wet", false))) and not is_shaped() and not is_salamander():
		penguin_t = ice_left
		penguin_wet = ice_left <= 0.0
		penguin_turns += 1
	# Горное зелье (§ 16): записался кротом — кротом и загрузился.
	mole_t = 0.0
	var mole_left: float = clampf(float(d.get("mole", 0.0)), 0.0, most)
	if mole_left > 0.0 and not is_shaped() and not is_salamander() and not is_penguin():
		mole_t = mole_left
		mole_turns += 1
	# Грибное зелье (§ 17): записался улиткой — улиткой и загрузился.
	snail_t = 0.0
	var snail_left: float = clampf(float(d.get("snail", 0.0)), 0.0, most)
	if snail_left > 0.0 and not is_shaped() and not land_formed():
		snail_t = snail_left
		snail_turns += 1
	# Городское зелье (§ 18): записался мячиком — мячиком и загрузился.
	ball_t = 0.0
	var ball_left: float = clampf(float(d.get("ball", 0.0)), 0.0, most)
	if ball_left > 0.0 and not is_shaped() and not land_formed():
		ball_t = ball_left
		ball_turns += 1
	# Лесное зелье (§ 21): записался белкой — белкой и загрузился.
	squirrel_reset()
	var squirrel_left: float = clampf(float(d.get("squirrel", 0.0)), 0.0, most)
	if squirrel_left > 0.0 and not is_shaped() and not land_formed():
		squirrel_t = squirrel_left
		squirrel_turns += 1
	# Песчаное зелье (§ 22): записался ящерицей — ящерицей и загрузился; в песке без срока — тоже.
	lizard_reset()
	var lizard_left: float = clampf(float(d.get("sand", 0.0)), 0.0, most)
	if (lizard_left > 0.0 or bool(d.get("sand_in", false))) and not is_shaped() and not land_formed():
		lizard_t = lizard_left
		lizard_sanded = lizard_left <= 0.0
		lizard_turns += 1
	# Смесь и чары (§ 24): голова не бывает той же, что тело; из чего лекарство — одно из четырёх.
	_set_head(0)
	var head_saved: int = int(d.get("mix", 0))
	if form_left() > 0.0 and head_saved >= 1 and head_saved <= PotionMix.COUNT and head_saved != body_kind():
		_set_head(head_saved)
	cure_item = int(d.get("cure", 0))
	if not PotionMix.CURES.has(cure_item):
		cure_item = IDs.I.STONE if prank_short else 0
	if form_left() <= 0.0:
		prank_short = false
	sleeping = false   # загрузка — котик проснулся
	sleep_bed = false
	sleep_anim = 0.0
	dead = false
	mining_progress = 0.0
	mining_cell = Vector2i(-1, -1)
	task_progress = 0.0
	_stun = 0.0
	_hit_flash = 0.0
	_shake = 0.0
	if camera != null:
		camera.reset_smoothing()
	_bird_splash_cd = 0.0
	_bird_splash_tuck = 0.0
	_bird_splash_q_was = false
	BirdSplash.restore(self, d.get("bird_splash"))
	inv.changed.emit()
	queue_redraw()


# ------------------------------------------------- СЕТЬ (ADR-002)
## Крюки MP-A (#86, § 5.1 правило 1): только поля, без логики. Роли и обёртки
## обратной связи — MP-D (#89), вид — MP-B (#87), перекличка — MP-J (#95).
## LOCAL — одиночная и свой герой хоста; PROXY — чужой герой на хосте;
## OWNER — свой герой клиента; PUPPET — чужой герой у клиента (§ 4.2.3).
enum NetRole { LOCAL, PROXY, OWNER, PUPPET }
var net_role: int = NetRole.LOCAL
## Пир владельца (1 — хост и одиночная).
var peer_id: int = 1
## Параметры вида (Profile.Look, u16): цвет скафандра, шлем, аксессуар, рюкзак.
## Рисует Avatar.draw (котик; шов ADR-003 V4); 0 — вид по умолчанию.
var look: int = 0
var nick: String = ""
## Свой рисунок из ателье (Atelier, docs/adr/0010-atelier.md): клетки холста грудки. Пустой —
## рисунка нет. Меняют через set_chest: полоски для рисования считаются один раз.
var chest: PackedByteArray = PackedByteArray()
var _chest_runs: Array = []
## Шапка из ателье (ADR-010, А4, § 7д): клетки холста шапки, пустой — шапки нет. Меняют через
## set_hat; нитки света и блестящие — те же, что у рисунка (set_chest).
var hat: PackedByteArray = PackedByteArray()
var _hat_runs: Array = []
## Маски ниток, с которыми котика одели последний раз (set_chest): по ним считаются и полоски
## шапки, когда её надевают отдельно.
var _light_worn: int = 0
var _shine_worn: int = 0
## ДНК котика (Dna): её берёт дерево, которое он сажает, и растёт по ней. Пока ДНК читается
## с нашивки (set_chest); 0 — нашивки нет, деревья растут обычными. У прокси хоста — с
## нашивки из списка игроков, даже когда хост чужие рисунки на своём экране скрыл
## (NetPlayers.dna_of): ДНК — не рисунок, по ней видны только цвета и стать дерева.
var dna: int = 0
## Без нашивки о ДНК говорим один раз за игру (_seed_note).
var _dna_tip_said: bool = false


## Что выросло вместо сакуры, яблони и пальмы в краю со своим деревом (World.native_kind).
const SOWN_NATIVE: Dictionary = {
	"spruce": "Посажено! В этом краю растут ёлочки — вырастет ёлочка.",   # i18n: таблица
	"mushroom": "Посажено! В этом краю вместо деревьев грибы — вырастет гигантский гриб.",   # i18n: таблица
	"palm": "Посажено! В этом краю растут пальмы — вырастет пальма.",   # i18n: таблица
}


## Что сказать посадившему семечко вида kind. Край растит своё — сказать, что вырастет: карточка семечка
## обещает яблоню. Дерево взяло его ДНК — какие у неё цвета; ДНК нет (нашивка не вышита) — один раз
## за игру, где её взять. Сажает и герой друга, а говорит хост — поэтому Tr.pack.
func _seed_note(kind: String) -> String:
	var grows: String = World.native_kind(kind)
	if grows != kind:
		var local: String = Tr.word(String(SOWN_NATIVE[grows]))
		return local if dna == Dna.NONE else Tr.pack("{planted} Росток взял твою ДНК — {colors}.",
				{"planted": local, "colors": Dna.words_pack(dna)})
	var sown: Dictionary = Plant.info(kind)
	if sown.has("planted"):
		return String(sown["planted"])
	if not Plant.takes_dna(kind):
		return Tr.word("Посажено! Росток вырастет в дерево.")
	if dna != Dna.NONE:
		return Tr.pack("Посажено! Росток взял твою ДНК — {colors}: вырастет по твоей нашивке.", {"colors": Dna.words_pack(dna)})
	# Про ателье — один раз за игру. В сетевой игре, где рисунки выключены, нашивка не поможет:
	# хост её не получает.
	if _dna_tip_said or (Net.is_online() and not Net.patterns_on()):
		return Tr.word("Посажено! Росток вырастет в дерево.")
	_dna_tip_said = true
	return Tr.word("Посажено! Вышей нашивку в ателье (главное меню) — деревья будут расти по твоей ДНК.")


## Надеть рисунок из ателье (клетки холста грудки; пустой массив — снять). light — нитки
## света, с которыми он рисуется (маска Atelier.light_bit): клетки их цветов не темнеют. shine —
## блестящие нитки (маска Atelier.shine_bit): по клеткам их цветов бежит блик.
func set_chest(cells: PackedByteArray, light: int = 0, shine: int = 0) -> void:
	chest = cells if cells.size() == Atelier.CELLS and Atelier.used(cells) > 0 else PackedByteArray()
	_light_worn = Atelier.light_clean(light)
	_shine_worn = Atelier.shine_clean(shine)
	_restitch()


## Надеть шапку из ателье (клетки холста шапки; пустой массив — снять). Нитки — те же, что у
## рисунка на грудке.
func set_hat(cells: PackedByteArray) -> void:
	hat = cells if cells.size() == Atelier.HAT_CELLS and Atelier.used(cells) > 0 else PackedByteArray()
	_restitch()


## Полоски рисунка и шапки заново: нитки светятся и блестят, только когда есть что вышито.
func _restitch() -> void:
	var worn: bool = not chest.is_empty() or not hat.is_empty()
	chest_light = _light_worn if worn else 0
	chest_shine = _shine_worn if worn else 0
	_chest_runs = Atelier.runs(chest, chest_light, chest_shine) if not chest.is_empty() else []
	_hat_runs = Atelier.hat_runs(hat, chest_light, chest_shine) if not hat.is_empty() else []
	dna = Dna.from_patch(chest) if not chest.is_empty() else Dna.NONE
	queue_redraw()


# ------------------------------------------------- НИТКИ СВЕТА (LightThreads, ADR-018 § 4.9)
## Нитки света, что есть у котика (маска Atelier.light_bit). Свой герой — из профиля
## (main.gd); прокси хоста — из приветствия владельца (NetPlayers._dress). По ней решают, вшита
## ли уже нитка. Рисуется свечение по chest_light: в игре, где рисунки выключены или скрыты,
## нитки у котика есть, а нашивки на нём нет.
var threads: int = 0
## Нитки, с которыми нарисован рисунок (set_chest).
var chest_light: int = 0
## Блестящие нитки на рисунке (set_chest; ADR-010, А3б): их покупают в ателье, в мире — только носят.
var chest_shine: int = 0
## Какую нитку спросили вшить и до какого времени игры (Game.game_time) ждём повтора.
var _thread_ask: int = 0
var _thread_ask_until: float = 0.0
## Сколько ниток вшил этот герой за игру — для сценариев.
var threads_sewn: int = 0


## Правая кнопка с лепестками в лапе: первое нажатие спрашивает, второе — вшивает нитку света
## их цвета. Лепестки считаются по всему рюкзаку: шесть штук не обязаны лежать одной стопкой.
## Зовётся у того, кто считает рюкзак, — свой герой и прокси хоста.
func _thread_press() -> void:
	var item: int = inv.selected_stack().id
	var kind: int = LightThreads.kind_of(item)
	if kind == 0:
		return
	var why: String = LightThreads.denial_pack(kind, threads, inv.count_of(item), Game.creative)
	if why != "":
		_thread_ask = 0
		_notify(why, Color(1.0, 0.75, 0.55), item)
		return
	if _thread_ask != kind or Game.game_time > _thread_ask_until:
		_thread_ask = kind
		_thread_ask_until = Game.game_time + Balance.LIGHT_THREAD_CONFIRM
		_notify(LightThreads.ask_pack(kind), Color(1.0, 0.9, 0.6), item)
		return
	_thread_ask = 0
	if not inv.remove_id(item, LightThreads.price(kind)):
		return
	threads |= Atelier.light_bit(kind)
	threads_sewn += 1
	_sfx_here("fanfare", -8.0, 1.15)
	if net_role == NetRole.PROXY:
		# Нашивка — в профиле владельца: туда нитку пишет он сам, по личному событию. Слова о
		# новой нитке говорит тоже он: свою нашивку знает только его устройство.
		Net.send_on(2, NetCodec.Msg.EVENT, NetCodec.encode_thread(global_position, kind), peer_id)
	else:
		thread_granted(kind)
	# Список игроков: остальные видят свечение сразу, без перезахода.
	if Net.is_host():
		Net.grant_light(peer_id, kind)


## Нитка света kind вшита этому герою — своему герою этого устройства: запись в профиль, новая
## одёжка и слова. У клиента зовёт UI.net_event (событие хоста), у остальных — _thread_press.
func thread_granted(kind: int) -> void:
	Atelier.grant_light(kind)
	threads = Atelier.read_light() | Atelier.light_bit(kind)
	Net.local_profile["light"] = threads
	# В сетевой игре, где рисунки выключены, нашивки и шапки на герое нет — и светиться нечему.
	if not chest.is_empty() or not hat.is_empty():
		set_chest(chest, threads, chest_shine)
	Game.notify(LightThreads.granted_text(kind, threads, Atelier.read()), Color(0.75, 1.0, 0.8), LightThreads.petal(kind))


## Огонёк ответа на перекличку (G), с (MP-J).
var rollcall_t: float = 0.0

# --- MP-D (#89): роли, обёртки обратной связи, поправки (§ 4.2.3, § 4.4)
## Прокси на связи: ввод от владельца не старше NetPlayers.LINK_LOST. «Без связи» —
## стоит, урона не получает, целью не служит (net_targetable).
var net_linked: bool = true
## У владельца прокси открыто окно (бит BIT_WINDOW ввода) — вместо UI.blocking() хоста.
var net_window_open: bool = false
## Владелец прокси играет на сенсорном экране (флаг IF_TOUCH ввода): подсказки хоста
## называют ему кнопки телефона, а не клавиши.
var net_touch: bool = false
## Марионетка: предмет в руке (id), бег (громкость шагов).
var net_held: int = 0
var net_sprint: bool = false
## Эпоха последней поправки позиции (NetCodec.IF_EPOCH_SHIFT / OF_EPOCH_SHIFT).
var net_epoch: int = 0
## Свой герой клиента возрождён хостом (main.gd прячет экран смерти).
signal net_respawned


## Игрок за сенсорным экраном: подсказка называет кнопку, а не клавишу. У прокси на
## хосте телефон клиента виден только по флагу его ввода — раньше клиенту с телефона
## хост советовал «наведи и нажми X» и «пробел».
func uses_touch() -> bool:
	if net_role == NetRole.PROXY:
		return net_touch
	return touch_input.has("keys") or UI.touch_on


## Свой герой этого процесса: камера, HUD, звук без позиции.
func _net_view() -> bool:
	return net_role == NetRole.LOCAL or net_role == NetRole.OWNER


## Урон и смерть считает этот процесс (одиночная, свой герой хоста, прокси на связи).
func _net_takes_damage() -> bool:
	return net_role == NetRole.LOCAL or (net_role == NetRole.PROXY and net_linked)


## Может ли герой быть целью фантома (MP-F): живой, на связи.
## «Сервер» выделенного сервера — никогда.
func net_targetable() -> bool:
	return not server_ghost and not dead and net_linked and not editing and not indoors()


## Выделенный сервер (--server, docs/server.md): свой герой хоста — «сервер»: не играет,
## невидим, неуязвим, не цель фантомам, висит высоко над миром — там, где ничего нет.
## В сохранение он не идёт (Save._net_gather): хранить ему нечего.
var server_ghost: bool = false
## На этой высоте висит «сервер», px: выше верхнего края мира.
const GHOST_Y: float = -480.0


## Где висит «сервер».
static func ghost_pos() -> Vector2:
	return Vector2(float(World.W * World.TILE) * 0.5, GHOST_Y)


func _ghost_tick() -> void:
	dead = false
	hp = max_hp()
	invuln = 1.0e9
	visible = false
	vel = Vector2.ZERO
	global_position = ghost_pos()


## Открыто ли окно, забирающее ввод у мира: у прокси — по пакету ввода владельца.
func _ui_blocking() -> bool:
	if net_role == NetRole.PROXY:
		return net_window_open
	return UI.blocking()


## Экран победы или смерти поверх мира (EndScreen в сцене). Пока он виден, ЛКМ и ПКМ
## не копают и не ставят: клик принадлежит экрану, а не клетке под курсором (#214).
## is_visible_in_tree, не поле visible: сценарий иногда гасит экран через visible
## родителя, и поле остаётся true — тогда копка не возвращалась бы после финала.
func _end_screen_open() -> bool:
	var sc: Node = get_tree().current_scene
	if sc == null:
		return false
	var es: CanvasItem = sc.get("end_screen") as CanvasItem
	return es != null and is_instance_valid(es) and es.is_visible_in_tree()


## Сбросить прицел копки, пока мир за экраном трогать нельзя.
func _drop_world_aim() -> void:
	dig_cell = Vector2i(-1, -1)
	mining_progress = 0.0
	mining_cell = Vector2i(-1, -1)
	_place_cd = 0.0
	_lmb_was = false
	_press_works = false


## Звук действия героя. Свой герой — как раньше (Sfx.play); хост ещё рассылает его
## клиентам в точке героя (канал 0, Sfx.play_at у тех, кто слышит). Прокси: хост
## слышит в точке, клиенты (и владелец) — событием.
func _sfx_here(id: String, v: float = 0.0, p: float = 1.0) -> void:
	if _net_view():
		Sfx.play(id, v, p)
	else:
		Sfx.play_at(id, global_position, v, p)
	if Net.is_host() and (net_role == NetRole.LOCAL or net_role == NetRole.PROXY):
		NetPlayers.send_sound(global_position, id, v, p)


## Звук, который каждый процесс играет сам и по сети не шлёт (шаги: скорость есть
## у всех — у прокси из пакета ввода, у марионетки из состояния).
func _sfx_self(id: String, v: float = 0.0, p: float = 1.0) -> void:
	if _indoor_hidden:
		return   # шагает в домике, а мы снаружи: за стеной не слышно
	if _net_view():
		Sfx.play(id, v, p)
	else:
		Sfx.play_at(id, global_position, v, p)


## Искорки у клетки, которые каждый процесс рисует сам и по сети не шлёт: чутьё крота (ADR-029
## § 16) открывает руду в тумане у всех, и искорки над ней — тоже у всех.
func _chip_self(cell: Vector2i, color: Color) -> void:
	if _indoor_hidden:
		return
	UI.spawn_chip(cell, color)


## Уведомление этому герою снаружи (птица, событие мира): своему — тостом, прокси — владельцу.
func tell(text: String, color: Color = Color(0.85, 0.9, 1.0), icon: int = 0) -> void:
	_notify(text, color, icon)


## Личное уведомление: видит только этот игрок. Прокси — владельцу (канал 2).
## icon — картинка предмета в кадре NOTIFY (#171).
func _notify(text: String, color: Color = Color(0.85, 0.9, 1.0), icon: int = 0) -> void:
	if net_role == NetRole.PROXY:
		NetPlayers.send_notify(peer_id, global_position, text, color, icon)
	elif _net_view():
		Game.notify(text, color, icon)


## Эффект в мире (крошка, кольцо, удар): видят все — хост рисует и рассылает.
func _fx(kind: int, pos: Vector2, arg: int = 0) -> void:
	NetPlayers.play_fx(kind, pos, arg)
	if Net.is_host() and (net_role == NetRole.LOCAL or net_role == NetRole.PROXY):
		NetPlayers.send_fx(kind, pos, arg)


## Отскок героя клиента от резины, как его видит прокси на хосте: «бойнг» и брызги — хосту
## и остальным клиентам рядом. Владельцу не шлём: его герой отскочил у него, и он всё это
## уже слышал и видел (_rubber_fx). side — куда летят брызги (NetPlayers.rubber_side).
func _rubber_echo(at: Vector2, power: float, side: int = 0) -> void:
	var p: float = clampf(power, 0.0, 1.0)
	var volume: float = -9.0 + 5.0 * p
	var pitch: float = lerpf(1.25, 0.85, p)
	rubber_echoes += 1
	Sfx.play_at("boing", at, volume, pitch)
	NetPlayers.play_fx(NetCodec.Fx.RUBBER, at, side)
	NetPlayers.send_sound(at, "boing", volume, pitch, peer_id)
	NetPlayers.send_fx(NetCodec.Fx.RUBBER, at, side, peer_id)


## Прокси на хосте: отскок героя клиента от резиновой стены и потолка (от пола — _tick_fall).
## Видно его только по пакетам ввода: летел в стену (в потолок) не медленнее RUBBER_WALL_MIN
## (RUBBER_CEIL_MIN), а со следующим пакетом летит прочь хотя бы вполовину самого слабого
## отскока — и эта резина рядом. Лапами так быстро не развернуться (ACCEL), и вершина обычного
## прыжка так резко вниз не тянет (GRAVITY). Тон и брызги — как у владельца (_wall_bounce и
## отскок от потолка в _integrate).
func _tick_rubber_echo(dt: float) -> void:
	_echo_wall_cd = maxf(0.0, _echo_wall_cd - dt)
	var was: Vector2 = _echo_vel
	var from: Vector2 = _echo_pos
	_echo_vel = vel
	_echo_pos = global_position
	# Больше 6 клеток за кадр — телепорт, как в _tick_fall.
	if dead or not from.is_finite() or global_position.distance_to(from) > 96.0 or indoors() or gliding or flying \
			or climbing or _liana_hold or riding >= 0 or net_ride:
		return
	if was.y <= -Balance.RUBBER_CEIL_MIN and vel.y >= Balance.RUBBER_CEIL_MIN * Balance.RUBBER_CEIL_K * 0.5:
		var top: float = _rubber_ceiling_y(RUBBER_PROXY_REACH)
		if top < INF:
			rubber_echo_ceils += 1
			_rubber_echo(Vector2(global_position.x, top), 0.3, NetPlayers.rubber_side(Vector2.DOWN))
	var dir: int = 1 if was.x > 0.0 else -1
	if absf(was.x) >= Balance.RUBBER_WALL_MIN and _echo_wall_cd <= 0.0 \
			and vel.x * float(dir) <= -Balance.RUBBER_WALL_MIN * Balance.RUBBER_WALL_K * 0.5:
		var face: float = _rubber_wall_x(dir, RUBBER_PROXY_REACH)
		if face < INF:
			_echo_wall_cd = Balance.RUBBER_WALL_GAP
			rubber_echo_walls += 1
			_rubber_echo(Vector2(face, global_position.y), 0.45, NetPlayers.rubber_side(Vector2(-float(dir), -0.3)))


## Пинок друга по мячику (ADR-029 § 18): прокси шлёт владельцу удар без оглушения — у владельца
## мячик полетит (net_on_hit), не больно и без вспышки.
func _feedback_kick(impulse: Vector2) -> void:
	if net_role == NetRole.PROXY:
		NetPlayers.send_hit(peer_id, global_position, impulse, 0.0)


## Удар по герою: вспышка экрана и тряска — своему; прокси шлёт владельцу удар
## с отбрасыванием и длительностью заморозки ввода (движение у владельца, § 4.2.3).
func _feedback_hit(knock: Vector2, stun: float) -> void:
	if net_role == NetRole.PROXY:
		NetPlayers.send_hit(peer_id, global_position, knock, stun)
	elif _net_view():
		UI.flash_damage()


## Сундук рядом по E: у прокси окно открывается у владельца — слой команд MP-G (#91).
func _open_chest(c: Chest) -> void:
	# E и тап сходятся здесь (тап держит KEY_E). Открытие метку не двигает:
	# перенос — кнопка в окне сундука, иначе заглянуть в склад значит перенести налёт.
	# Чужой сундук говорит отказом сразу: окно всё равно откроется.
	_refuse_foreign_chest(c)
	if net_role != NetRole.PROXY:
		UI.open_chest(c)
	else:
		InvOps.host_open(self, c)


## Чужой сундук: отказ текстом, метку не трогаем. Капсульный сундук лагеря молчит.
## Прокси не решает: сообщение уходит тому, кто нажал E.
func _refuse_foreign_chest(c: Chest) -> void:
	if c == null or not is_instance_valid(c):
		return
	if not Net.is_authority():
		return
	if c.cell == World.camp_chest_cell:
		return
	var owner: int = int(c.owner_uid)
	var uid: int = int(net_uid) if get("net_uid") != null else 0
	if c.neighbour() != null:
		# Сундук соседа по миру: положить можно, взять — только своё. Лежит своё — сказать что.
		_notify(c.neighbour().chest_note(self), Color(1.0, 0.75, 0.55), IDs.I.CHEST)
	elif NetLapse.locked(c, self):
		# Сундук другого игрока на выделенном сервере — хозяин в мире или нет (Ф1): сундук
		# открывается, но взять из него нельзя. Срок близко — строка говорит, через сколько дней
		# сундук станет общим.
		_notify(c.locked_pack(), Color(1.0, 0.75, 0.55), IDs.I.CHEST)
	elif owner >= 0 and owner != uid:
		_notify("Чужой сундук. Метку базы ставит только хозяин.", Color(1.0, 0.55, 0.4))


## Кнопка «Сделать меткой базы» в окне сундука. Хост решает сам, клиент шлёт команду.
## true — метка перенесена. Сообщение слышит тот, кто нажал кнопку.
func request_base_mark(c: Chest) -> bool:
	if c == null or not is_instance_valid(c):
		return false
	if Net.is_client():
		InvOps.send(NetCodec.InvOp.MARK, {"cell": InvOps.cell_of(c)})
		return false
	if Game.base_mark_move(c.cell, self):
		_notify("Метка базы перенесена на этот сундук.", Color(0.45, 0.95, 0.7))
		return true
	return false


## Грузовая гондола: что сказать, когда ящик заказа встал у опоры и когда гондолу повесили на
## линию, где ящик заказа уже есть.
const NOTE_ORDER_AT_PYLON: String = "Ящик заказа у опоры: гондола привезёт заказанное с других станций"   # i18n: таблица — переводит сток (Game.notify)
const NOTE_GONDOLA_CARGO: String = "Гондола на канате! Она возит и груз — в ящик заказа у опоры"   # i18n: таблица — переводит сток (Game.notify)


## Игрок поставил машину. Сундук запоминает, чей он: иначе чужой неотличим от своего.
## Ящик червя и ящик заказа — те же сундуки; нора помнит хозяина, его ник и окрас (бантик червя).
func _stamp_placed(kind: String, cell: Vector2i) -> void:
	var m = World.machines.get(cell)
	# Кто поставил — у любой постройки: по этой отметке запертый сундук ушедшего хозяина отличает
	# его раздатчик и горелку от чужих (NetLapse.locked_for).
	if m is MachineBase:
		(m as MachineBase).placed_by = WormPets.uid_of(self)
	if m is WormBurrow or m is Workplace or m is FishPail or m is SkiRental or m is Stall or m is MailPad \
			or m is LightBud or m is CatStatue:
		m.stamp(self)
		return
	if (kind != "Chest" and kind != "RequestBox" and kind != "OrderBox") or m == null or not (m is Chest):
		return
	m.owner_uid = int(net_uid) if get("net_uid") != null else 0
	if kind == "Chest":
		NetLapse.tell_open(self)
	# Ящик заказа у опоры с канатом — станция грузовой гондолы (docs/workers.md § 3, «этап 11»).
	if kind == "OrderBox" and World.cableway != null and World.cableway.station_near(cell).x >= 0:
		_notify(NOTE_ORDER_AT_PYLON, Color(0.8, 0.92, 1.0), IDs.I.GONDOLA)


## Владелец: удар с хоста (событие HIT) — отбрасывание, заморозка ввода, вспышка, тряска.
func net_on_hit(knock: Vector2, stun: float) -> void:
	if net_role != NetRole.OWNER or dead:
		return
	# Удар без оглушения по мячику — пинок друга (ADR-029 § 18): мячик летит, не больно.
	if stun <= 0.0 and is_ball() and knock != Vector2.ZERO:
		_ball_kicked(knock)
		return
	vel += knock
	_hit_flash = HIT_FLASH
	_stun = maxf(_stun, stun)
	if stun > 0.0:
		reactions.dizzy()
	_shake = HIT_SHAKE
	UI.flash_damage()


## Владелец: ввод из шва (клавиатура, сценарий, сенсор #81) для пакета ввода.
## В домике (отдельная карта, видна только своему герою) действия хосту не шлём:
## иначе прокси на хосте тряс бы деревья и копал улицу вокруг домика.
func net_input_sample() -> Dictionary:
	var keys: Dictionary = {}
	var inside: bool = house != null
	for code in NetCodec.KEY_BITS + NetCodec.KEY_BITS_HI:
		var down: bool = _key(int(code))
		if inside and int(code) in [KEY_E, KEY_Q, KEY_X, KEY_F]:
			down = false
		# V осталась в маске от укрытия в вентиляции (#705): её место держит раскладку ввода
		# PROTO 78. Хост прежней версии по ней ещё прячет героя — не шлём.
		if int(code) == KEY_V:
			down = false
		keys[code] = down
	return {"keys": keys, "mouse": _mouse_pos(), "buttons": {
		MOUSE_BUTTON_LEFT: _mouse_down(MOUSE_BUTTON_LEFT) and not inside,
		MOUSE_BUTTON_RIGHT: _mouse_down(MOUSE_BUTTON_RIGHT) and not inside}}


## Строка пакета состояния (NetCodec, игрок 21 Б).
func net_state_row(slot: int) -> Dictionary:
	var flags: int = 0
	if facing < 0:
		flags |= NetCodec.PF_FACING_LEFT
	if on_ground:
		flags |= NetCodec.PF_ON_GROUND
	if dead:
		flags |= NetCodec.PF_DEAD
	if _key(KEY_SHIFT) and absf(vel.x) > MOVE_EPS:
		flags |= NetCodec.PF_SPRINT
	if _stun > 0.0:
		flags |= NetCodec.PF_STUN
	if _hit_flash > 0.0:
		flags |= NetCodec.PF_HIT
	if rollcall_t > 0.0:
		flags |= NetCodec.PF_ROLLCALL
	if is_bird():
		flags |= NetCodec.PF_BIRD
	var mc: int = NetCodec.NO_CELL
	if mining_cell.x >= 0 and mining_progress > 0.0:
		mc = mining_cell.y * NetCodec.WORLD_W_CELLS + mining_cell.x
	var flags2: int = 0
	if gliding:
		flags2 |= NetCodec.PF2_GLIDE
	if has_elytra():
		flags2 |= NetCodec.PF2_ELYTRA
	if boosting():
		flags2 |= NetCodec.PF2_BOOST
	if sleeping:
		flags2 |= NetCodec.PF2_SLEEP
	if tired():
		flags2 |= NetCodec.PF2_TIRED
	if indoors():
		flags2 |= NetCodec.PF2_INSIDE
	flags2 |= (pick_tier() << NetCodec.PF2_PICK_SHIFT) & NetCodec.PF2_PICK_MASK
	return {"slot": slot, "pos": global_position, "vel": vel, "flags": flags, "hp": hp / max_hp(),
		"mine_cell": mc, "mine": mining_progress, "held": inv.selected_stack().id,
		"anim": fposmod(walk_anim, TAU) / TAU, "noise": noise, "flags2": flags2,
		"form": net_form(), "house": net_house_code()}


## СЕТЬ: в каком доме герой в гостях — для строки STATE (NetCodec.HOUSE_*): дом Мурграда или Города —
## его номер в World.village_houses плюс один, каюта котолёта — HOUSE_CABIN, на улице — HOUSE_NONE.
## Считает хост: у своего героя дом — house, у героя клиента — дом, в который тот вошёл (#1044).
func net_house_code() -> int:
	if not indoors():
		return NetCodec.HOUSE_NONE
	var h: Node2D = guest_house()
	if h is VillageHouse:
		var k: int = World.village_houses.find(h)
		return k + 1 if k >= 0 and k + 1 < NetCodec.HOUSE_CABIN else NetCodec.HOUSE_NONE
	if h != null and Game.voyage != null and h == Game.voyage.rocket:
		return NetCodec.HOUSE_CABIN
	return NetCodec.HOUSE_NONE


## Дом по номеру из строки STATE (net_house_code); null — номера нет или такого дома в мире нет.
func _house_of_code(code: int) -> Node2D:
	if code == NetCodec.HOUSE_CABIN:
		var r = Game.voyage.rocket if Game.voyage != null else null
		return r if r != null and is_instance_valid(r) else null
	var k: int = code - 1
	if k < 0 or k >= World.village_houses.size() or not is_instance_valid(World.village_houses[k]):
		return null
	return World.village_houses[k]


## Личное состояние прокси для владельца (OWN); эпоху и поправку ведёт NetPlayers.
func net_own(seq_ack: int, epoch: int, correction: bool) -> Dictionary:
	var flags: int = (epoch & 3) << NetCodec.OF_EPOCH_SHIFT
	if dead:
		flags |= NetCodec.OF_DEAD
	if _stun > 0.0:
		flags |= NetCodec.OF_STUN
	if invuln > 0.0:
		flags |= NetCodec.OF_INVULN
	if sleeping:
		flags |= NetCodec.OF_SLEEP
	if is_bird():
		flags |= NetCodec.OF_BIRD
	var d: Dictionary = {"hp": hp / max_hp(), "flags": flags, "emp_cd": emp_cd, "seq_ack": seq_ack,
		"fatigue": fatigue, "bed": sleep_bed, "gifts": Perks.pack(perks, gift_pending),
		"form": net_form()}
	if correction:
		d["correction"] = global_position
	return d


## Владелец: личное состояние с хоста. Поправка с новой эпохой — телепорт; смерть и
## возрождение — по флагу (место возрождения приходит поправкой).
func net_apply_own(d: Dictionary) -> void:
	var flags: int = int(d["flags"])
	var epoch: int = (flags >> NetCodec.OF_EPOCH_SHIFT) & 3
	var new_hp: float = float(d["hp"]) * max_hp()
	if absf(new_hp - hp) > 0.01:
		hp = new_hp
	# Импульс считает хост. Новую вспышку у себя узнаём по началу перезарядки,
	# а не по общему кольцу, которое может принадлежать соседу или сирене.
	var previous_cd := emp_cd
	emp_cd = float(d["emp_cd"])
	if (flags & NetCodec.OF_STUN) != 0:
		_stun = maxf(_stun, 1.0 / float(Net.TICK_HZ))
	if (flags & NetCodec.OF_INVULN) != 0:
		invuln = maxf(invuln, 1.0 / float(Net.TICK_HZ))
	_net_apply_rest(d, (flags & NetCodec.OF_SLEEP) != 0)
	_net_apply_gift(int(d.get("gifts", 0)))
	_net_apply_bird((flags & NetCodec.OF_BIRD) != 0)
	_net_apply_form(int(d.get("form", 0)))
	if d.has("correction") and epoch != net_epoch:
		net_epoch = epoch
		global_position = d["correction"]
		vel = Vector2.ZERO
		_jump_buffer = 0.0
		if camera != null:
			camera.reset_smoothing()
	var now_dead: bool = (flags & NetCodec.OF_DEAD) != 0
	if not now_dead and not dead and not d.has("correction") and not transformed() and not sleeping \
			and previous_cd < 0.25 and emp_cd > emp_max * 0.75 \
			and (Game.net_world == null or not Game.net_world.entering()):
		reactions.pulse()
	if now_dead and not dead:
		dead = true
		riding = -1
		vel = Vector2.ZERO
		task_progress = 0.0
		mining_progress = 0.0
		queue_redraw()
		died.emit()
	elif dead and not now_dead:
		reactions.reset()
		dead = false
		_stun = 0.0
		net_respawned.emit()


## Владелец: усталость и сон с хоста. Уснул на лежанке — лечь на неё (позицию героя
## клиента ведёт он сам); лёг сам в домике — короткий «запас», пока хост не подтвердил.
func _net_apply_rest(d: Dictionary, now_sleep: bool) -> void:
	fatigue = float(d.get("fatigue", fatigue))
	if now_sleep and not sleeping:
		var bed: bool = bool(d.get("bed", false))
		_begin_sleep(bed)
		sleep_anim = 1.0 if bed else 0.0
		if bed and house == null:
			var b = World.bed_near(global_position, CatBed.REACH)
			if b != null:
				global_position = b.sleep_spot()
	elif now_sleep:
		sleep_bed = bool(d.get("bed", sleep_bed))
	elif sleeping and _sleep_hold_t <= 0.0:
		sleeping = false
		sleep_bed = false


## Владелец: своя строка состояния — копка и предмет в руке (рисует индикатор копки).
func net_apply_own_row(row: Dictionary) -> void:
	_net_apply_mining(row)


## Марионетка: интерполированная позиция и состояние из пакета (§ 4.2.3, D6).
func net_apply_puppet(pos: Vector2, v: Vector2, row: Dictionary) -> void:
	global_position = pos
	vel = v
	var flags: int = int(row["flags"])
	facing = -1 if (flags & NetCodec.PF_FACING_LEFT) != 0 else 1
	on_ground = (flags & NetCodec.PF_ON_GROUND) != 0
	var was_dead: bool = dead
	dead = (flags & NetCodec.PF_DEAD) != 0
	if dead != was_dead:
		reactions.reset()
		queue_redraw()
	net_sprint = (flags & NetCodec.PF_SPRINT) != 0
	if (flags & NetCodec.PF_HIT) != 0 and _hit_flash <= 0.0:
		_hit_flash = HIT_FLASH
	rollcall_t = 1.0 if (flags & NetCodec.PF_ROLLCALL) != 0 else 0.0
	_net_apply_bird((flags & NetCodec.PF_BIRD) != 0)
	_net_apply_form(int(row.get("form", 0)))
	hp = float(row["hp"]) * max_hp()
	net_held = int(row["held"])
	var flags2: int = int(row.get("flags2", 0))
	gliding = (flags2 & NetCodec.PF2_GLIDE) != 0
	net_elytra = (flags2 & NetCodec.PF2_ELYTRA) != 0
	net_boost = (flags2 & NetCodec.PF2_BOOST) != 0
	sleeping = (flags2 & NetCodec.PF2_SLEEP) != 0
	net_tired = (flags2 & NetCodec.PF2_TIRED) != 0
	net_set_inside((flags2 & NetCodec.PF2_INSIDE) != 0, pos, int(row.get("house", NetCodec.HOUSE_NONE)))
	net_pick = (flags2 & NetCodec.PF2_PICK_MASK) >> NetCodec.PF2_PICK_SHIFT
	if gliding:
		glide_pitch = atan2(v.y, maxf(absf(v.x), 1.0))
	_net_apply_mining(row)


func _net_apply_mining(row: Dictionary) -> void:
	var mc: int = int(row["mine_cell"])
	if mc == NetCodec.NO_CELL:
		mining_cell = Vector2i(-1, -1)
		mining_progress = 0.0
	else:
		mining_cell = Vector2i(mc % NetCodec.WORLD_W_CELLS, mc / NetCodec.WORLD_W_CELLS)
		mining_progress = float(row["mine"])
	queue_redraw()


## Чужой герой в гостях (марионетка клиента, прокси хоста): с улицы его не видно — он на
## карте домика. Зашёл в тот же домик или в ту же каюту — виден, поверх этой карты: раньше
## друзья в одной каюте котолёта друг друга не видели вовсе (фон карты закрывал товарища).
func _net_indoor_view() -> void:
	var hide: bool = net_inside and not _shares_room()
	if hide != _indoor_hidden:
		_indoor_hidden = hide
		visible = not hide
	var z: int = HouseInterior.Z_ACTOR + 1 if net_inside else 5
	if z_index != z:
		z_index = z


## Свой герой этого экрана стоит в том же домике, что и этот чужой: его карта открыта, а
## чужой герой вошёл в этот же дом (guest_house). По месту судить нельзя: карта соседнего дома
## Города лежит тут же, и сосед был виден сквозь стену (#1037).
func _shares_room() -> bool:
	var me = Game.player
	if me == null or not is_instance_valid(me) or me == self:
		return false
	var h = me.get("house")
	if h == null or not is_instance_valid(h) or h.interior == null or not is_instance_valid(h.interior):
		return false
	return guest_house() == h


## Кадр марионетки: позицию ставит NetPlayers; здесь анимация, шаги, вспышка.
func _net_puppet_tick(dt: float) -> void:
	roar_t = maxf(0.0, roar_t - dt)
	_hit_flash = maxf(0.0, _hit_flash - dt)
	_step_gap = maxf(0.0, _step_gap - dt)
	var prev_phase: float = walk_anim
	var ride_pose: bool = ski_pose()
	_tick_trick_view(dt, ride_pose)
	if not ride_pose:
		walk_anim += absf(vel.x) * dt * 0.08
		_update_step(prev_phase, walk_anim, net_sprint)
	_breath += dt * (2.0 if absf(vel.x) > 10.0 else 1.0)
	_tick_swish(dt, ride_pose)
	OnScreen.redraw_once(self)


# --- MP-I (#94): кооператив — терминал команды, мешок владельца (§ 4.7)
## uid профиля владельца героя (по нему — мешок, парковка, сохранение; 0 — одиночная).
var net_uid: int = 0
## Личная статистика для экрана итогов (ведёт хост, NetCoop): {"deaths": N}.
var net_stats: Dictionary = {"deaths": 0}


## Терминал прочитан (хост): остальным — кто прочёл и где. Глава или письмо, чертёж и подарок —
## один раз на команду: терминал ушёл из World.terminals, второй его уже не найдёт. Сам читатель свою
## строку уже видел («Терминал «…»: …»): вторая, о нём же в третьем лице, вытесняла из ленты историю.
## Сам чертёж клиенту ещё не уходит (маска в global ждёт очереди PROTO, #182).
func _net_terminal_read(chapter: int, said: int, blueprint_id: int) -> void:
	if not Net.is_host():
		return
	var place: String = Lore.place_note(chapter)
	var what: String = Tr.pack("терминал «%s»", [place]) if place != "" else Tr.word("терминал")
	NetCoop.tell_others(self, Tr.pack("%s: %s прочитан — %s.", [nick, what, _terminal_got(said, blueprint_id)]),
			Color(0.4, 0.95, 0.6))


## Мешок с хотбаром погибшего — MP_BAG_OWNER_LOCK с поднимает только владелец (по uid).
func _net_own_bag(bag: ItemEntity) -> void:
	if bag != null and Net.is_online():
		bag.bag_owner = net_uid
