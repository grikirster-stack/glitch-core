extends SceneTree
class_name AnimTest
## Автотест процедурной анимации: игрок, фантом, постройки, эффекты, релей.
##
## Отдельный запуск:
##   godot --headless --path . --script res://tools/anim_test.gd -- --seed=31337
## В составе общего прогона те же самые проверки вызывает tools/test_runner.gd
## (секция «== Анимации ==») — общий код, без дублирования.
##
## AnimationPlayer в проекте нет: вся графика рисуется кодом, а анимация живёт
## в обычных переменных, которые меняются в _process/_physics_process.
## Поэтому проверяем именно значения: растут, затухают, осциллируют, не
## застревают и не превращаются в NaN/бесконечность.
##
## Ввод подменяется через шов игрока (Player.test_input, issue #8): сценарий
## задаёт состояние клавиш и мыши, а игрок читает их вместо Input. Так проверки
## идут по настоящему пути _physics_process → _handle_input, а не по прямому
## вызову внутренних методов.
##
## Внимание: файл запускается как главный цикл движка (--script), а в этом
## режиме глобальные имена автозагрузок (World/Game/DB/UI) на этапе компиляции
## ещё недоступны — поэтому все узлы берём через get_node().

# --------------------------------------------------------------- КОНСТАНТЫ
## Максимальный свет в точке, где фантом не убегает.
const DARK_MAX: float = 0.4
## Частиц на один вызов spawn_chip.
const CHIP_COUNT: int = 4
## Предел числа живых копий фантома (issue #15) — Balance.MAX_PHANTOMS (16 с #27).
const PHANTOM_LIMIT: int = 16
## Порог шума, выше которого фантом начинает слышать игрока (phantom.gd).
const PHANTOM_NOISE: float = 28.0
## Ниже этого порога тайл считается «мягким»: его реально выкопать за пару секунд.
const SOFT_TILE_HARD: float = 0.6
## Шаг фаз анимации (машина состояний проверок).
enum {
	ST_SETUP = 1,
	ST_WALK_START,
	ST_WALK_CHECK,
	ST_IDLE_START,
	ST_IDLE_CHECK,
	ST_FACE_RIGHT,
	ST_FACE_LEFT,
	ST_JUMP_SETUP,
	ST_JUMP_GROUND,
	ST_JUMP_AIR,
	ST_RUN_START,
	ST_RUN_CHECK,
	ST_MINE_SETUP,
	ST_MINE_CHECK,
	ST_MINE_DONE,
	ST_INTERACT_SETUP,
	ST_INTERACT_CHECK,
	ST_BREATH_CHECK,
	ST_PH_SETUP,
	ST_PH_JITTER,
	ST_PH_CHASE,
	ST_PH_DAMAGE,
	ST_PH_STUN,
	ST_PH_CRUST,
	ST_PH_OUTLINE,
	ST_PH_LIMIT,
	ST_MAC_SETUP,
	ST_MAC_POWER,
	ST_MAC_PROGRESS,
	ST_MAC_BELT,
	ST_FX_SPAWN,
	ST_FX_TTL,
	ST_FX_LIMIT,
	ST_FX_LIMIT_WAIT,
	ST_PULSE_START,
	ST_PULSE_CHECK,
	ST_LIGHT_API,
	ST_CAT,
	ST_CAT_TRAIL,
	ST_CAT_NIGHT,
	ST_GENERAL,
	ST_A3,
}


## --------------------------------------------------------------------- исполнитель
class Runner extends Node:
	## Узел, который выполняет проверки. Живёт в дереве сцены и сам себя
	## добавляет по таймеру: шаги с паузами по реальному времени (в headless
	## частота кадров не гарантирована, а симуляция идёт по delta).
	var host: Node = null          ## кто-то снаружи (test_runner) — для совместимости
	var scene: Node = null
	# Типы узлов намеренно не указаны: в режиме --script статическая ссылка на
	# class_name (Player, WorldFX) заставила бы компилировать их на старте,
	# когда имена автозагрузок ещё не зарегистрированы. Поэтому всё через
	# динамический доступ.
	var player = null               ## узел игрока
	var world_fx = null             ## узел мировых эффектов
	var world = null                ## узел автозагрузки World
	var db = null                   ## узел автозагрузки DB
	var game = null                 ## узел автозагрузки Game

	var checks: int = 0
	var fails: int = 0
	var step: int = 0
	var done: bool = false

	var _wait_until_ms: int = 0
	## Сколько ещё ждать игрового времени (сумма delta кадров), с: _next_game.
	var _wait_game: float = 0.0
	# Прибитый игрок: держим его в воздухе, чтобы гравитация не сбивала замеры.
	var _pin: bool = false
	var _pin_pos: Vector2 = Vector2.ZERO
	var _walk0: float = 0.0
	var _walk1: float = 0.0
	var _walk_samples: Array = []
	var _mine_cell: Vector2i = Vector2i(-1, -1)
	var _dark_cell: Vector2i = Vector2i(-1, -1)
	var _terminal_cell: Vector2i = Vector2i(-1, -1)
	var _phantom: Node = null
	var _cat: Node2D = null
	var _cat_colors: Dictionary = {}
	var _trail_age0: float = 0.0
	var _trail_ref: Dictionary = {}
	var _hp0: float = 0.0
	var _jitter0: float = 0.0
	var _task0: float = 0.0
	var _breath0: float = 0.0
	var _pulse_min: float = 2.0
	var _pulse_max: float = -1.0
	var _placed: Array = []
	var _gen: Node = null
	var _smelter: Node = null
	var _belt: Node = null
	var _belt_pos0: float = 0.0
	var _fx_base: int = 0
	var _rings_base: int = 0
	var _slashes_base: int = 0
	var _light_grid: PackedFloat32Array = PackedFloat32Array()
	var _phantom_script: GDScript = null
	var _ph_enum: Dictionary = {}
	var _ph_states: Dictionary = {}
	var _jump_min_vy: float = 0.0
	var _jump_min_y: float = 0.0
	var _jump_y0: float = 0.0
	var _progress_max: float = 0.0
	var _mine_max_prog: float = 0.0
	var _noise_peak: float = 0.0
	var _noise_floor: float = 0.0
	var _tod0: float = 0.30
	## Раскладка фигуры при взгляде вправо (issue #58).
	var _lay_right: Dictionary = {}


	func _init(p_host: Node = null) -> void:
		host = p_host


	## Запуск: main_scene — корень сцены игры (у него есть player и world_fx).
	func start(main_scene: Node) -> void:
		scene = main_scene
		print("== Анимации ==")
		_next(ST_SETUP, 0.2)


	func _ok(label: String, cond: bool, extra: String = "") -> void:
		checks += 1
		if cond:
			print("  OK   %s %s" % [label, extra])
		else:
			fails += 1
			print("  FAIL %s %s" % [label, extra])


	func _next(s: int, secs: float = 0.1) -> void:
		step = s
		_wait_until_ms = Time.get_ticks_msec() + int(secs * 1000.0)
		_wait_game = 0.0


	## Ждать игрового времени, а не часов стены: для проверок того, что живёт по delta кадров
	## (возраст точки следа). Headless с --fixed-fps 60 на свободной машине прогоняет кадр быстрее
	## 1/60 с стены, и за 0,35 с стены след старел на 0,8–1,35 с игры.
	func _next_game(s: int, secs: float) -> void:
		step = s
		_wait_until_ms = 0
		_wait_game = secs


	func _process(delta: float) -> void:
		if done:
			return
		# Пока идёт замер шага — прибиваем игрока в воздухе, чтобы гравитация
		# не сбивала замер (ходьба по воздуху, а не по поверхности).
		if _pin and player:
			player.global_position = _pin_pos
			player.vel.y = 0.0
		if step == ST_WALK_CHECK and player:
			_walk_samples.append(sin(float(player.walk_anim)))
		if step == ST_PH_CHASE and _phantom != null and is_instance_valid(_phantom):
			_ph_states[int(_phantom.state)] = true
		if step == ST_JUMP_AIR and player:
			_jump_min_vy = minf(_jump_min_vy, player.vel.y)
			_jump_min_y = minf(_jump_min_y, player.global_position.y)
		if step == ST_PULSE_CHECK:
			var pulse: float = _relay_pulse()
			_pulse_min = minf(_pulse_min, pulse)
			_pulse_max = maxf(_pulse_max, pulse)
		if step == ST_CAT and _cat != null and is_instance_valid(_cat):
			_cat_colors[_cat.tail_color()] = true
		if step == ST_MAC_PROGRESS and _smelter != null and is_instance_valid(_smelter):
			_progress_max = maxf(_progress_max, float(_smelter.progress))
		# Прогресс копки запоминаем максимумом: тайл может пробиться раньше
		# проверки, и тогда прогресс уже сброшен в ноль. На быстрой машине
		# headless-цикл успевает пробить мягкий тайл за доли секунды.
		if step == ST_MINE_CHECK and player:
			_mine_max_prog = maxf(_mine_max_prog, float(player.mining_progress))
		# Тайл под курсором сломан — отпускаем ЛКМ: иначе луч пойдёт в следующую
		# твёрдую клетку, и прогресс копки уже не ноль.
		if step == ST_MINE_DONE and _mine_cell.x >= 0 and world != null \
				and world.get_tile_v(_mine_cell) == IDs.T.AIR:
			_set_mouse_button(MOUSE_BUTTON_LEFT, false)
		if step == ST_RUN_START and player:
			_noise_peak = maxf(_noise_peak, float(player.noise))
		if step == ST_RUN_CHECK and player:
			_noise_floor = minf(_noise_floor, float(player.noise))
		if _wait_game > 0.0:
			_wait_game -= delta
			if _wait_game > 0.0:
				return
		if Time.get_ticks_msec() < _wait_until_ms:
			return
		match step:
			ST_SETUP: _s_setup()
			ST_WALK_START: _s_walk_start()
			ST_WALK_CHECK: _s_walk_check()
			ST_IDLE_START: _s_idle_start()
			ST_IDLE_CHECK: _s_idle_check()
			ST_FACE_RIGHT: _s_face_right()
			ST_FACE_LEFT: _s_face_left()
			ST_JUMP_SETUP: _s_jump_setup()
			ST_JUMP_GROUND: _s_jump_ground()
			ST_JUMP_AIR: _s_jump_air()
			ST_RUN_START: _s_run_start()
			ST_RUN_CHECK: _s_run_check()
			ST_MINE_SETUP: _s_mine_setup()
			ST_MINE_CHECK: _s_mine_check()
			ST_MINE_DONE: _s_mine_done()
			ST_INTERACT_SETUP: _s_interact_setup()
			ST_INTERACT_CHECK: _s_interact_check()
			ST_BREATH_CHECK: _s_breath_check()
			ST_PH_SETUP: _s_phantom_setup()
			ST_PH_JITTER: _s_phantom_jitter()
			ST_PH_CHASE: _s_phantom_chase()
			ST_PH_DAMAGE: _s_phantom_damage()
			ST_PH_STUN: _s_phantom_stun()
			ST_PH_CRUST: _s_phantom_crust()
			ST_PH_OUTLINE: _s_phantom_outline()
			ST_PH_LIMIT: _s_phantom_limit()
			ST_MAC_SETUP: _s_machines_setup()
			ST_MAC_POWER: _s_machines_power()
			ST_MAC_PROGRESS: _s_machines_progress()
			ST_MAC_BELT: _s_machines_belt()
			ST_FX_SPAWN: _s_fx_spawn()
			ST_FX_TTL: _s_fx_ttl()
			ST_FX_LIMIT: _s_fx_limit()
			ST_FX_LIMIT_WAIT: _s_fx_limit_wait()
			ST_A3: _s_a3()
			ST_PULSE_START: _s_pulse_start()
			ST_PULSE_CHECK: _s_pulse_check()
			ST_LIGHT_API: _s_light_api()
			ST_CAT: _s_cat()
			ST_CAT_TRAIL: _s_cat_trail()
			ST_CAT_NIGHT: _s_cat_night()
			ST_GENERAL: _s_general()
			_: _finish()


	# ------------------------------------------------------------------ игрок

	func _s_setup() -> void:
		world = get_tree().root.get_node("World")
		db = get_tree().root.get_node("DB")
		game = get_tree().root.get_node("Game")
		player = scene.get("player")
		world_fx = scene.get("world_fx")
		_ok("игрок доступен", player != null)
		_ok("эффекты мира доступны", world_fx != null)
		_ok("мир сгенерирован", world != null and world.tiles.size() == world.W * world.H)
		if player == null or world_fx == null or world == null:
			_finish()
			return
		# Шов ввода (#8) — на нём построены все проверки управления.
		_ok("шов ввода игрока на месте", player.test_input is Dictionary,
				"test_input=%s" % str(player.test_input))
		# Фантомы не должны убить игрока посреди замеров.
		player.invuln = 99999.0
		player.hp = player.MAX_HP
		# Время суток фиксируем на дне: ночью просыпаются волны фантомов,
		# а проверки должны быть воспроизводимыми.
		_tod0 = float(game.time_of_day)
		game.time_of_day = 0.30
		_clear_input()
		_build_light_grid()
		_find_dark_cell()
		_find_mine_cell()
		_find_terminal_cell()
		_ok("найдено тёмное место для фантома", _dark_cell.x >= 0, str(_dark_cell))
		_ok("найден тайл для добычи", _mine_cell.x >= 0, str(_mine_cell))
		_ok("найден терминал для задания", _terminal_cell.x >= 0, str(_terminal_cell))
		_next(ST_WALK_START)


	func _s_walk_start() -> void:
		# Ходим в воздухе над базой: ровно, без стен и ям.
		_pin = true
		_pin_pos = world.cell_to_world(Vector2i(world.beacon_cell.x, 4))
		player.global_position = _pin_pos
		player.vel = Vector2.ZERO
		_walk0 = float(player.walk_anim)
		_walk_samples.clear()
		_set_key(KEY_D, true)
		_next(ST_WALK_CHECK, 0.7)


	func _s_walk_check() -> void:
		var w: float = float(player.walk_anim)
		_ok("фаза шага растёт при ходьбе", w > _walk0 + 0.5,
				"walk_anim %.2f -> %.2f" % [_walk0, w])
		var hi: float = -2.0
		var lo: float = 2.0
		for s in _walk_samples:
			hi = maxf(hi, float(s))
			lo = minf(lo, float(s))
		_ok("фаза шага осциллирует", hi > 0.3 and lo < -0.3,
				"замеров %d, макс %.2f, мин %.2f" % [_walk_samples.size(), hi, lo])
		_ok("фаза шага конечна", is_finite(w), "walk_anim=%.3f" % w)
		_set_key(KEY_D, false)
		_next(ST_IDLE_START, 0.5)


	func _s_idle_start() -> void:
		_walk1 = float(player.walk_anim)
		_next(ST_IDLE_CHECK, 0.35)


	func _s_idle_check() -> void:
		var d: float = float(player.walk_anim) - _walk1
		_ok("фаза шага не растёт без движения", absf(d) < 0.001,
				"прирост %.5f за 0.35 с, скорость %.2f" % [d, player.vel.x])
		_next(ST_FACE_RIGHT)


	func _s_face_right() -> void:
		_set_key(KEY_D, true)
		_next(ST_FACE_LEFT, 0.25)


	func _s_face_left() -> void:
		_ok("взгляд вправо при движении вправо", int(player.facing) == 1, "facing=%d" % int(player.facing))
		_lay_right = player.body_layout()
		_set_key(KEY_D, false)
		_set_key(KEY_A, true)
		_next(ST_JUMP_SETUP, 0.25)


	func _s_jump_setup() -> void:
		_ok("взгляд влево при движении влево", int(player.facing) == -1, "facing=%d" % int(player.facing))
		_check_mirror(_lay_right, player.body_layout())
		_set_key(KEY_A, false)
		# Прыжок проверяем на настоящей земле: игрок встаёт на площадку базы.
		_pin = false
		player.global_position = world.spawn_point
		player.vel = Vector2.ZERO
		_jump_min_vy = 0.0
		_jump_min_y = player.global_position.y
		_jump_y0 = player.global_position.y
		_next(ST_JUMP_GROUND, 0.6)


	## Issue #58: при взгляде влево отзеркалена вся фигура, а не только визор.
	## Рюкзак — за спиной (по другую сторону от центра), визор и огонёк — впереди.
	func _check_mirror(right: Dictionary, left: Dictionary) -> void:
		var bp_r: float = (right["backpack"] as Rect2).get_center().x
		var bp_l: float = (left["backpack"] as Rect2).get_center().x
		_ok("рюкзак за спиной в обе стороны", bp_r < 0.0 and bp_l > 0.0,
				"центр рюкзака x: вправо %.1f, влево %.1f" % [bp_r, bp_l])
		var vi_r: float = (right["visor"] as Rect2).get_center().x
		var vi_l: float = (left["visor"] as Rect2).get_center().x
		_ok("визор впереди в обе стороны", vi_r > 0.0 and vi_l < 0.0,
				"центр визора x: вправо %.1f, влево %.1f" % [vi_r, vi_l])
		var li_r: float = (right["light"] as Vector2).x
		var li_l: float = (left["light"] as Vector2).x
		_ok("огонёк шлема впереди в обе стороны", li_r > 0.0 and li_l < 0.0,
				"огонёк x: вправо %.1f, влево %.1f" % [li_r, li_l])
		# Рюкзак и визор — зеркальные копии (ось героя x = 0), а не просто сдвиг.
		var bp_rr: Rect2 = right["backpack"]
		var bp_lr: Rect2 = left["backpack"]
		_ok("рюкзак отражён зеркально", is_equal_approx(bp_rr.position.x, -bp_lr.end.x)
				and is_equal_approx(bp_rr.size.x, bp_lr.size.x),
				"вправо %s, влево %s" % [str(bp_rr), str(bp_lr)])
		_check_suit()


	## Скафандр героя (V4, MP-L #97): новые ключи раскладки (шлем, рука,
	## баллон, боты) зеркалятся тем же способом; все варианты Look во всех позах
	## конечны и лежат в рамке Avatar.BOUNDS; фаза шага двигает ноги.
	func _check_suit() -> void:
		# Тот же кадр, та же поза — только facing: каждая часть — точная копия.
		var f0: int = int(player.facing)
		var tp0: float = float(player.task_progress)
		player.task_progress = 0.5		# рука вперёд (работа)
		player.facing = 1
		var r: Dictionary = player.body_layout()
		player.facing = -1
		var l: Dictionary = player.body_layout()
		player.facing = f0
		player.task_progress = tp0
		var miss: Array = []
		for k in ["helmet", "arm", "glove", "tank", "torso", "boot_back", "boot_front", "chest"]:
			if not (r.get(k) is Rect2 and l.get(k) is Rect2):
				miss.append(k)
		_ok("новые ключи раскладки: шлем, рука, баллон, боты", miss.is_empty(), str(miss))
		var bad: Array = _mirror_errors(r, l)
		_ok("все части отражены зеркально (вкл. руку, шлем, баллон)", bad.is_empty(), str(bad.slice(0, 4)))
		var arm_r: float = (r["glove"] as Rect2).get_center().x
		var arm_l: float = (l["glove"] as Rect2).get_center().x
		_ok("рука с резаком впереди в обе стороны", arm_r > 5.0 and arm_l < -5.0,
				"перчатка x: вправо %.1f, влево %.1f" % [arm_r, arm_l])
		var tk_r: float = (r["tank"] as Rect2).get_center().x
		var tk_l: float = (l["tank"] as Rect2).get_center().x
		_ok("баллон за спиной в обе стороны", tk_r < 0.0 and tk_l > 0.0,
				"баллон x: вправо %.1f, влево %.1f" % [tk_r, tk_l])
		# Все варианты шлема/аксессуара/ранца × позы × направления.
		var n: int = 0
		var out: Array = []
		var nan: Array = []
		var unmirrored: Array = []
		for helm in Avatar.VARIANTS[1]:
			for acc in Avatar.VARIANTS[2]:
				for pack in Avatar.VARIANTS[3]:
					var look: int = Profile.Look.pack(PackedInt32Array([helm * 4 % 16, helm, acc, pack]))
					for ph in 8:
						for pose in 6:
							var walk: float = float(ph) * TAU / 8.0
							var mv: float = [0.0, 0.5, 1.0, 1.0, 0.0, 1.0][pose]
							var air: bool = pose == 3
							var work: bool = pose >= 4
							var a: Dictionary = Avatar.layout(look, 1, walk, walk * 2.0, mv, air, work)
							var b: Dictionary = Avatar.layout(look, -1, walk, walk * 2.0, mv, air, work)
							n += 1
							var tag: String = "look %04x фаза %d поза %d" % [look, ph, pose]
							for lay in [a, b]:
								for k in lay:
									var v = lay[k]
									if v is Rect2:
										var rr: Rect2 = v
										if not (rr.position.is_finite() and rr.size.is_finite()):
											nan.append("%s %s" % [tag, k])
										elif rr.size.x <= 0.0 or rr.size.y <= 0.0 or not Avatar.BOUNDS.encloses(rr):
											out.append("%s %s %s" % [tag, k, str(rr)])
									elif v is Vector2 and not (v as Vector2).is_finite():
										nan.append("%s %s" % [tag, k])
							if not _mirror_errors(a, b).is_empty():
								unmirrored.append(tag)
		_ok("варианты Look × позы: нет NaN", nan.is_empty(), "раскладок %d %s" % [n * 2, str(nan.slice(0, 3))])
		_ok("варианты Look × позы: части в рамке Avatar.BOUNDS", out.is_empty(), str(out.slice(0, 3)))
		_ok("варианты Look × позы: зеркальны", unmirrored.is_empty(), str(unmirrored.slice(0, 3)))
		# Фаза шага: на ходу ноги переступают, в покое стоят.
		var xs_walk: Dictionary = {}
		var xs_idle: Dictionary = {}
		for ph in 16:
			var w: float = float(ph) * TAU / 16.0
			xs_walk[(Avatar.layout(0, 1, w, 0.0, 1.0, false, false)["leg_front"] as Rect2).position.x] = true
			xs_idle[(Avatar.layout(0, 1, w, 0.0, 0.0, false, false)["leg_front"] as Rect2).position.x] = true
		_ok("фаза шага двигает ноги", xs_walk.size() >= 3 and xs_idle.size() == 1,
				"положений ноги: на ходу %d, в покое %d" % [xs_walk.size(), xs_idle.size()])
		# Позы на снаряжении курорта (docs/ski.md): на санках сидит, на доске стоит боком.
		var ride_bad: Array = []
		var ride_n: int = 0
		for helm in range(Avatar.CAT_HEAD0, Avatar.VARIANTS[1]):
			for pack in Avatar.VARIANTS[3]:
				var rlook: int = Profile.Look.pack(PackedInt32Array([helm, helm, 0, pack]))
				for pose in [Avatar.POSE_SIT, Avatar.POSE_BOARD, Avatar.POSE_BOARD_DOWN, Avatar.POSE_BOARD_UP,
						Avatar.POSE_BOARD_GRAB, Avatar.POSE_SKI_SPLIT]:
					for work in [false, true]:
						var ra: Dictionary = Avatar.layout(rlook, 1, 1.3, 0.0, 1.0, false, work, pose)
						var rb: Dictionary = Avatar.layout(rlook, -1, 1.3, 0.0, 1.0, false, work, pose)
						ride_n += 2
						var rtag: String = "look %04x поза %d работа %s" % [rlook, pose, str(work)]
						if not _mirror_errors(ra, rb).is_empty():
							ride_bad.append(rtag + " не зеркальна")
						for k in ra:
							if ra[k] is Rect2 and ((ra[k] as Rect2).size.x <= 0.0 or (ra[k] as Rect2).size.y <= 0.0
									or not Avatar.BOUNDS.encloses(ra[k])):
								ride_bad.append("%s %s %s" % [rtag, k, str(ra[k])])
		_ok("позы на санках и доске: части в рамке и зеркальны", ride_bad.is_empty(),
				"раскладок %d %s" % [ride_n, str(ride_bad.slice(0, 3))])
		var cat: int = Profile.DEFAULT_LOOK
		var stand: Dictionary = Avatar.layout(cat, 1, 0.0, 0.0, 0.0, false, false)
		var sit: Dictionary = Avatar.layout(cat, 1, 0.0, 0.0, 0.0, false, false, Avatar.POSE_SIT)
		var brd: Dictionary = Avatar.layout(cat, 1, 0.0, 0.0, 0.0, false, false, Avatar.POSE_BOARD)
		var seat: float = Avatar.SIZE.y * 0.5 - Avatar.SIT_DROP
		var sit_leg: Rect2 = sit["leg_front"]
		_ok("на санках котик сидит: тело на сиденье, лапки вытянуты вперёд",
				is_equal_approx((sit["torso"] as Rect2).end.y, seat) and is_equal_approx(sit_leg.end.y, seat)
				and sit_leg.size.x > sit_leg.size.y * 2.0 and sit_leg.end.x > (sit["torso"] as Rect2).end.x
				and is_equal_approx((sit["helmet"] as Rect2).position.y - (stand["helmet"] as Rect2).position.y,
				Avatar.SIT_DROP),
				"торс до y %.0f, лапка %s, сиденье y %.0f" % [(sit["torso"] as Rect2).end.y, str(sit_leg), seat])
		var gap_stand: float = (stand["leg_front"] as Rect2).position.x - (stand["leg_back"] as Rect2).end.x
		var gap_board: float = (brd["leg_front"] as Rect2).position.x - (brd["leg_back"] as Rect2).end.x
		_ok("на доске котик стоит боком: лапки врозь, колени согнуты, лапка вперёд",
				gap_board >= 4.0 and gap_stand <= 0.0
				and is_equal_approx((brd["helmet"] as Rect2).position.y - (stand["helmet"] as Rect2).position.y,
				Avatar.BOARD_CROUCH) and is_equal_approx((brd["boot_front"] as Rect2).end.y, Avatar.SIZE.y * 0.5)
				and (brd["glove"] as Rect2).get_center().x > 5.0,
				"между лапками: стоя %.0f px, на доске %.0f px" % [gap_stand, gap_board])
		var down: Dictionary = Avatar.layout(cat, 1, 0.0, 0.0, 0.0, false, false, Avatar.POSE_BOARD_DOWN)
		_ok("на доске на спуске передняя лапка длиннее задней",
				is_equal_approx((down["leg_front"] as Rect2).end.y - (down["leg_back"] as Rect2).end.y,
				Avatar.BOARD_REACH * 2.0))
		# Трюки в полёте: грэб на доске и «ножницы» на лыжах.
		var grab: Dictionary = Avatar.layout(cat, 1, 0.0, 0.0, 1.0, true, false, Avatar.POSE_BOARD_GRAB)
		var paw: Rect2 = grab["glove"]
		_ok("грэб: лапки поджаты, ближняя лапка держит доску между лапками",
				is_equal_approx(paw.end.y, Avatar.SIZE.y * 0.5) and paw.position.x >= (grab["leg_back"] as Rect2).end.x
				and paw.end.x <= (grab["leg_front"] as Rect2).position.x
				and is_equal_approx((grab["helmet"] as Rect2).position.y - (stand["helmet"] as Rect2).position.y,
				Avatar.GRAB_TUCK), "лапка %s" % str(paw))
		var split: Dictionary = Avatar.layout(cat, 1, 0.0, 0.0, 1.0, true, false, Avatar.POSE_SKI_SPLIT)
		var split_gap: float = (split["leg_front"] as Rect2).position.x - (split["leg_back"] as Rect2).end.x
		_ok("«ножницы»: лапки врозь, передняя выше задней",
				split_gap >= 4.0 and is_equal_approx((split["leg_back"] as Rect2).end.y
				- (split["leg_front"] as Rect2).end.y, Avatar.SPLIT_LIFT)
				and is_equal_approx((split["leg_front"] as Rect2).get_center().x, Avatar.STANCE_X)
				and is_equal_approx((split["leg_back"] as Rect2).get_center().x, -Avatar.STANCE_X),
				"между лапками %.0f px" % split_gap)
		_ok("в полёте сидит и стоит на доске так же",
				Avatar.layout(cat, 1, 0.0, 0.0, 1.0, true, false, Avatar.POSE_SIT) == Avatar.layout(cat, 1, 0.0, 0.0, 1.0,
				false, false, Avatar.POSE_SIT) and Avatar.layout(cat, 1, 2.0, 0.0, 1.0, true, false, Avatar.POSE_BOARD)
				== Avatar.layout(cat, 1, 0.0, 0.0, 1.0, false, false, Avatar.POSE_BOARD))


	## Ключи, у которых раскладка «влево» — не зеркальная копия «вправо».
	func _mirror_errors(r: Dictionary, l: Dictionary) -> Array:
		var bad: Array = []
		for k in r:
			var a = r[k]
			var b = l.get(k)
			if a is Rect2:
				var ra: Rect2 = a
				if not (b is Rect2) or not (is_equal_approx(ra.position.x, -(b as Rect2).end.x)
						and is_equal_approx(ra.position.y, (b as Rect2).position.y)
						and ra.size.is_equal_approx((b as Rect2).size)):
					bad.append(k)
			elif a is Vector2:
				if not (b is Vector2) or not (a as Vector2).is_equal_approx(Vector2(-(b as Vector2).x, (b as Vector2).y)):
					bad.append(k)
		if l.size() != r.size():
			bad.append("ключей %d / %d" % [r.size(), l.size()])
		return bad


	func _s_jump_ground() -> void:
		_ok("игрок стоит на земле", bool(player.on_ground), "on_ground=%s" % str(player.on_ground))
		_set_key(KEY_SPACE, true)
		_next(ST_JUMP_AIR, 0.4)


	func _s_jump_air() -> void:
		_ok("прыжок сработал", _jump_min_vy < -100.0,
				"vel.y min=%.1f, подъём %.1f px" % [_jump_min_vy, _jump_y0 - _jump_min_y])
		_set_key(KEY_SPACE, false)
		# Шум: бег громче шага и громче порога фантома (issue #8).
		# Бежим в воздухе — на площадке базы мешают постройки.
		_pin = true
		_pin_pos = world.cell_to_world(Vector2i(world.beacon_cell.x, 4))
		player.global_position = _pin_pos
		player.vel = Vector2.ZERO
		_set_key(KEY_D, true)
		_set_key(KEY_SHIFT, true)
		_noise_peak = 0.0
		_next(ST_RUN_START, 0.9)


	func _s_run_start() -> void:
		_ok("шум растёт при беге", _noise_peak > PHANTOM_NOISE,
				"шум=%.1f (ходьба 14, бег 40)" % _noise_peak)
		_set_key(KEY_SHIFT, false)
		_noise_floor = 9999.0
		_next(ST_RUN_CHECK, 0.9)


	func _s_run_check() -> void:
		_ok("шум шагов ниже порога фантома", _noise_floor < PHANTOM_NOISE,
				"шум=%.1f, порог=%.0f" % [_noise_floor, PHANTOM_NOISE])
		_set_key(KEY_D, false)
		_next(ST_MINE_SETUP, 0.3)


	func _s_mine_setup() -> void:
		if _mine_cell.x < 0:
			_next(ST_MINE_CHECK)
			return
		# Убираем фантомов: если фантом окажется рядом с курсором, игрок
		# ударит его вместо копки (см. Player._slash_at) и копать не начнёт.
		# Свой фантом для проверок ниже тест создаёт сам.
		for p in get_tree().get_nodes_in_group("phantom"):
			p.queue_free()
		# Копаем по-настоящему: мышь над тайлом + зажатая ЛКМ.
		# Точка стояния — та, с которой луч до центра клетки свободен: фиксированный
		# сдвиг на уступе смотрит в клетку сквозь соседа.
		_pin = true
		_pin_pos = _mine_stand(_mine_cell)
		player.global_position = _pin_pos
		player.vel = Vector2.ZERO
		player.mining_cell = Vector2i(-1, -1)
		player.mining_progress = 0.0
		_mine_max_prog = 0.0
		player.test_input["mouse"] = world.cell_to_world(_mine_cell)
		_set_mouse_button(MOUSE_BUTTON_LEFT, true)
		_next(ST_MINE_CHECK, 0.25)


	func _s_mine_check() -> void:
		if _mine_cell.x < 0:
			_next(ST_MINE_DONE)
			return
		_ok("прогресс копания растёт", _mine_max_prog > 0.0,
				"макс. progress=%.3f, клетка %s" % [_mine_max_prog, str(_mine_cell)])
		_next(ST_MINE_DONE, 1.0)


	func _s_mine_done() -> void:
		if _mine_cell.x < 0:
			_next(ST_INTERACT_SETUP)
			return
		# Пробитую клетку у озера сразу заливает вода (сид 601) — она тоже «пробита».
		var mined: int = int(world.get_tile_v(_mine_cell))
		_ok("тайл пробит", mined == IDs.T.AIR or mined == IDs.T.WATER or mined == IDs.T.LAVA,
				"тайл=%d" % mined)
		_ok("прогресс копания сброшен", float(player.mining_progress) <= 0.0001,
				"progress=%.4f" % float(player.mining_progress))
		_set_mouse_button(MOUSE_BUTTON_LEFT, false)
		_next(ST_INTERACT_SETUP)


	func _s_interact_setup() -> void:
		if _terminal_cell.x < 0:
			_next(ST_INTERACT_CHECK)
			return
		# Стоим у терминала и держим взаимодействие (E). Пустой центр лагеря
		# ядро не запускает (#175). Питания нет (#170): терминал читается сразу.
		_pin = true
		_pin_pos = world.cell_to_world(_terminal_cell) + Vector2(0.0, -24.0)
		player.global_position = _pin_pos
		player.vel = Vector2.ZERO
		player.task_progress = 0.0
		_task0 = float(player.task_progress)
		_set_key(KEY_E, true)
		_next(ST_INTERACT_CHECK, 0.5)


	func _s_interact_check() -> void:
		if _terminal_cell.x < 0:
			_next(ST_BREATH_CHECK)
			return
		_ok("прогресс задачи растёт при взаимодействии", float(player.task_progress) > _task0,
				"progress=%.3f" % float(player.task_progress))
		_set_key(KEY_E, false)
		_next(ST_BREATH_CHECK, 0.2)


	func _s_breath_check() -> void:
		_breath0 = float(player._breath)
		_next(ST_PH_SETUP, 0.3)


	# ----------------------------------------------------------------- фантом

	func _s_phantom_setup() -> void:
		if _dark_cell.x < 0:
			_next(ST_PH_JITTER)
			return
		_pin = true
		_pin_pos = world.cell_to_world(_dark_cell)
		player.global_position = _pin_pos
		player.vel = Vector2.ZERO
		# Скрипт фантома грузим в рантайме: в режиме --script глобальные имена
		# автозагрузок на этапе компиляции ещё недоступны (см. шапку файла).
		if _phantom_script == null:
			_phantom_script = load("res://scripts/entities/phantom.gd")
			_ph_enum = _phantom_script.get_script_constant_map().get("St", {})
		_phantom = _phantom_script.new()
		_phantom.player = player
		scene.add_child(_phantom)
		# Фантом — через три клетки вправо: там гарантированно есть пол,
		# нет света и есть прямая видимость (см. _find_dark_cell).
		var pc: Vector2i = _dark_cell + Vector2i(3, 0)
		_phantom.global_position = world.cell_to_world(pc)
		_jitter0 = float(_phantom.jitter)
		_next(ST_PH_JITTER, 0.3)


	func _s_phantom_jitter() -> void:
		if _phantom == null:
			_next(ST_PH_CHASE)
			return
		var j1: float = float(_phantom.jitter)
		_ok("джиттер фантома растёт", j1 > _jitter0,
				"jitter %.3f -> %.3f" % [_jitter0, j1])
		_ok("джиттер фантома конечен", is_finite(j1), "jitter=%.3f" % j1)
		_ph_states.clear()
		_next(ST_PH_CHASE, 1.2)


	func _s_phantom_chase() -> void:
		if _phantom == null:
			_next(ST_PH_DAMAGE)
			return
		var chase: int = int(_ph_enum.get("CHASE", 2))
		_ok("фантом переходит в погоню", _ph_states.has(chase),
				"состояния: %s (DORMANT=%d ROAM=%d CHASE=%d FLEE=%d)"
				% [str(_ph_states.keys()), int(_ph_enum.get("DORMANT", 0)),
				int(_ph_enum.get("ROAM", 1)), chase, int(_ph_enum.get("FLEE", 3))])
		# Цвет фантома в погоне должен отличаться от базового: сверяем константы
		# из исходника (сам draw недоступен из теста).
		var colors: Array = _phantom_colors()
		_ok("цвет фантома различается в погоне", colors.size() >= 2 and colors[0] != colors[1],
				"базовый %s, погоня %s" % [str(colors[0]) if colors.size() > 0 else "?",
				str(colors[1]) if colors.size() > 1 else "?"])
		_ok("фантом строит путь к игроку", int(_phantom.rebuilds) > 0,
				"перестроений пути: %d" % int(_phantom.rebuilds))
		_next(ST_PH_DAMAGE)


	func _s_phantom_damage() -> void:
		if _phantom == null:
			_next(ST_PH_STUN)
			return
		_hp0 = float(_phantom.hp)
		_phantom.take_damage(50.0, Vector2.ZERO)
		_ok("урон снижает hp фантома", float(_phantom.hp) < _hp0,
				"hp %.0f -> %.0f" % [_hp0, float(_phantom.hp)])
		_phantom.apply_stun(0.4)
		_ok("стаун применяется", float(_phantom.stun) > 0.0, "stun=%.2f" % float(_phantom.stun))
		_next(ST_PH_STUN, 0.9)


	func _s_phantom_stun() -> void:
		if _phantom == null:
			_next(ST_PH_LIMIT)
			return
		_ok("стаун истекает", float(_phantom.stun) <= 0.0, "stun=%.3f" % float(_phantom.stun))
		_next(ST_PH_CRUST)


	## Стан синего маяка красит фантома: корка цвета луча, не только число stun.
	## Рисунка из теста не снять — сверяем, что исходник красит стан цветом синего.
	func _s_phantom_crust() -> void:
		var src: String = FileAccess.get_file_as_string("res://scripts/entities/phantom.gd")
		# Корка — цвет стана рядом с проверкой stun в рисунке эха, не где-то в файле.
		var at: int = src.find("if stun > 0.0:")
		var frost: bool = false
		while at >= 0 and not frost:
			var win: String = src.substr(at, 160)
			frost = win.contains("STUN_TINT") or win.contains("Beams.COLOR[Beams.B]")
			at = src.find("if stun > 0.0:", at + 12)
		_ok("стан синего маяка красит фантома", frost,
				"корка в рисунке эха" if frost else "синей корки в рисунке нет")
		_next(ST_PH_OUTLINE)


	## Обводка отхода (PR #238): у безвредного эха в FLEE узел виден, в CHASE — нет.
	func _s_phantom_outline() -> void:
		if _phantom == null or not is_instance_valid(_phantom):
			_ok("обводка отхода проверяется", false, "фантома нет")
			_next(ST_PH_LIMIT)
			return
		_phantom.set_physics_process(false)
		_phantom.set("harmless", true)
		_phantom.set("kind", "echo")
		var flee: int = int(_ph_enum.get("FLEE", 3))
		var chase: int = int(_ph_enum.get("CHASE", 2))
		_phantom.set("state", flee)
		_phantom.call("_sync_flee_outline")
		var outline: Node = _phantom.get("_outline")
		var flee_on: bool = outline != null and bool(outline.visible)
		_ok("обводка отхода видна в FLEE", flee_on,
				"узел %s" % ("виден" if flee_on else "нет"))
		_phantom.set("state", chase)
		_phantom.call("_sync_flee_outline")
		var chase_off: bool = outline == null or not bool(outline.visible)
		_ok("обводки нет в погоне", chase_off, "регресс PR #238")
		_phantom.set_physics_process(true)
		_next(ST_PH_LIMIT)


	func _s_phantom_limit() -> void:
		# Лимит живых копий (issue #15): лишние фантомы растворяются сами.
		var ph: GDScript = load("res://scripts/entities/phantom.gd")
		for i in PHANTOM_LIMIT + 4:
			var p: Node = ph.new()
			p.set("player", player)
			scene.add_child(p)
			p.global_position = world.cell_to_world(_dark_cell + Vector2i(0, -1))
		_next(ST_MAC_SETUP, 0.4)


	# --------------------------------------------------------------- постройки

	func _s_machines_setup() -> void:
		var alive: int = get_tree().get_nodes_in_group("phantom").size()
		_ok("лимит живых копий фантома соблюдён", alive <= PHANTOM_LIMIT,
				"в сцене %d, лимит %d" % [alive, PHANTOM_LIMIT])
		_free_phantoms()
		# Расчищаем площадку и ставим горелку и сундук. Фабрики нет (#170).
		var base: Vector2i = Vector2i(560, 70)
		for x in range(base.x - 1, base.x + 7):
			for y in range(base.y - 1, base.y + 3):
				world.set_tile(x, y, IDs.T.AIR)
		var gen_cell: Vector2i = base
		var chest_cell: Vector2i = base + Vector2i(2, 0)
		var mb: GDScript = load("res://scripts/machines/machine_base.gd")
		mb.place_machine("Burner", gen_cell)
		mb.place_machine("Chest", chest_cell)
		_gen = world.machines.get(gen_cell)
		_smelter = world.machines.get(chest_cell)
		_belt = null
		_placed = [{"cell": gen_cell, "node": _gen}, {"cell": chest_cell, "node": _smelter}]
		_ok("горелка поставлена", _gen != null)
		_ok("сундук поставлен", _smelter != null)
		_ok("бур не ставится", not mb.place_machine("Drill", base + Vector2i(4, 0)))
		if _gen and _gen.has_method("add_fuel"):
			var ids: GDScript = load("res://scripts/core/ids.gd")
			_gen.add_fuel(int(ids.I.COAL), 2)
		_next(ST_MAC_POWER, 0.4)


	func _s_machines_power() -> void:
		if _gen == null:
			_next(ST_MAC_PROGRESS)
			return
		_ok("горелка горит", float(_gen.burn_left) > 0.0, "пламя %.1f" % float(_gen.burn_left))
		_check_flame()
		_ok("сундук не питается током", _smelter == null or not _smelter.get("powered"))
		_next(ST_MAC_PROGRESS, 0.3)


	func _s_machines_progress() -> void:
		_ok("пламя горелки ещё живо", _gen != null and float(_gen.burn_left) > 0.0)
		_next(ST_MAC_BELT, 0.2)


	func _s_machines_belt() -> void:
		if _gen:
			_gen.anim = 1.0
		_next(ST_FX_SPAWN, 0.8)


	# --------------------------------------------------------------- эффекты

	func _s_fx_spawn() -> void:
		_fx_base = world_fx.chips.size()
		_rings_base = world_fx.rings.size()
		_slashes_base = world_fx.slashes.size()
		world_fx.spawn_chip(world.world_to_cell(player.global_position), Color(0.9, 0.6, 0.2))
		_ok("частицы создаются", world_fx.chips.size() == _fx_base + CHIP_COUNT,
				"чипов %d -> %d" % [_fx_base, world_fx.chips.size()])
		world_fx.spawn_ring(player.global_position, Color(0.4, 0.9, 1.0))
		_ok("кольцо создаётся", world_fx.rings.size() == _rings_base + 1,
				"колец %d -> %d" % [_rings_base, world_fx.rings.size()])
		world_fx.spawn_slash(player.global_position)
		_ok("взмах создаётся", world_fx.slashes.size() == _slashes_base + 1,
				"взмахов %d -> %d" % [_slashes_base, world_fx.slashes.size()])
		if _gen:
			_ok("анимация постройки затухает", float(_gen.anim) <= 0.0001,
					"anim=%.4f" % float(_gen.anim))
		_next(ST_FX_TTL, 1.2)


	func _s_fx_ttl() -> void:
		_ok("частицы исчезают по TTL", world_fx.chips.size() == _fx_base,
				"чипов %d (было %d)" % [world_fx.chips.size(), _fx_base])
		_ok("кольцо исчезает за 0.7 с", world_fx.rings.size() == _rings_base,
				"колец %d (было %d)" % [world_fx.rings.size(), _rings_base])
		_ok("взмах исчезает за 0.22 с", world_fx.slashes.size() == _slashes_base,
				"взмахов %d (было %d)" % [world_fx.slashes.size(), _slashes_base])
		# Залп: 1000 частиц по 4 за вызов. Лимит WorldFX не даёт им копиться.
		for i in 250:
			world_fx.spawn_chip(world.world_to_cell(player.global_position), Color(0.9, 0.3, 0.2))
		for i in 100:
			world_fx.spawn_ring(player.global_position + Vector2(float(i) * 3.0, 0.0), Color(0.4, 0.9, 1.0))
		for i in 100:
			world_fx.spawn_slash(player.global_position + Vector2(0.0, float(i) * 2.0))
		_next(ST_FX_LIMIT, 0.1)


	func _s_fx_limit() -> void:
		var lim: Dictionary = world_fx.get_script().get_script_constant_map()
		var max_chips: int = int(lim.get("MAX_CHIPS", 160))
		var max_rings: int = int(lim.get("MAX_RINGS", 48))
		var max_slashes: int = int(lim.get("MAX_SLASHES", 32))
		_ok("лимит частиц соблюдён", world_fx.chips.size() <= max_chips,
				"чипов %d, лимит %d" % [world_fx.chips.size(), max_chips])
		_ok("лимит колец соблюдён", world_fx.rings.size() <= max_rings,
				"колец %d, лимит %d" % [world_fx.rings.size(), max_rings])
		_ok("лимит взмахов соблюдён", world_fx.slashes.size() <= max_slashes,
				"взмахов %d, лимит %d" % [world_fx.slashes.size(), max_slashes])
		_next(ST_FX_LIMIT_WAIT, 1.2)


	func _s_fx_limit_wait() -> void:
		_ok("после TTL эффектов не остаётся", world_fx.chips.size() == _fx_base,
				"чипов %d (было %d)" % [world_fx.chips.size(), _fx_base])
		_next(ST_PULSE_START)


	# ------------------------------------------------------------------ релей

	func _s_pulse_start() -> void:
		_pulse_min = 2.0
		_pulse_max = -1.0
		_next(ST_PULSE_CHECK, 0.6)


	func _s_pulse_check() -> void:
		# Пульс релея рисуется в world_fx как 0.5 + 0.5*sin(Time.get_ticks_msec()*0.003).
		# Проверяем, что эта величина (и сам источник времени) не «замёрзли».
		var t1: int = Time.get_ticks_msec()
		_ok("пульс релея меняется", _pulse_max - _pulse_min > 0.005,
				"min=%.3f max=%.3f" % [_pulse_min, _pulse_max])
		_ok("источник времени жив", t1 > 0, "ticks=%d" % t1)
		_next(ST_LIGHT_API, 0.2)


	# ------------------------------------------------------------------- свет

	func _s_light_api() -> void:
		# Инкрементальный реестр света (issue #12): источники лежат в World.lights,
		# сумма в клетке считается через light_at, а выборка nearby — через
		# get_lights_near (нужно для отсечения света вне камеры).
		var beacon: Vector2i = world.beacon_cell
		_ok("реестр света непуст", world.lights.size() > 0,
				"источников %d" % world.lights.size())
		var bl: float = float(world.light_at(beacon))
		_ok("свет у релея считается", bl > 0.0, "light_at=%0.3f" % bl)
		var near: Array = world.get_lights_near(world.cell_rect(beacon).grow(64.0))
		_ok("источники рядом находятся", near.size() > 0,
				"рядом %d из %d" % [near.size(), world.lights.size()])
		_ok("дальние источники отсекаются", near.size() < world.lights.size(),
				"рядом %d из %d" % [near.size(), world.lights.size()])
		var script: GDScript = load("res://scripts/entities/rainbow_cat.gd")
		_cat = script.create(player.global_position + Vector2(40.0, -20.0))
		_cat.net_puppet = true
		_cat_colors.clear()
		scene.add_child(_cat)
		_next(ST_CAT, 0.45)


	# ------------------------------------------------------------------ кот

	func _s_cat() -> void:
		var n: int = _cat_colors.size()
		_ok("кот рисуется", _cat != null and is_instance_valid(_cat) and _cat.is_inside_tree(),
				"фаза %.2f" % (float(_cat.tail_phase) if _cat != null else -1.0))
		_ok("хвост меняет цвет", n >= 2, "цветов %d" % n)
		# Голова следа обновляется каждые CAT_TRAIL_STEP (0.05 с) с t = 0.
		# Запоминаем саму точку: Dictionary мутируется на месте в _advance_cat.
		var pts0: Array = world_fx.cat_pts if world_fx != null else []
		_trail_ref = pts0.back() if not pts0.is_empty() else {}
		_trail_age0 = float(_trail_ref.get("t", -1.0))
		_next_game(ST_CAT_TRAIL, 0.35)


	## След кота: после полёта точек хватает, цвета разные, старые гаснут.
	func _s_cat_trail() -> void:
		var pts: Array = world_fx.cat_pts if world_fx != null else []
		_ok("след кота длиннее пяти точек", pts.size() >= 5, "точек %d" % pts.size())
		# Лента следа рисует все полосы радуги разом: цвета берём у неё, а не у точек.
		var colors: Dictionary = {}
		var stale: int = 0
		var life: float = 1.5
		var bal: Node = get_tree().root.get_node_or_null("Balance")
		if bal != null:
			life = float(bal.get("CAT_TRAIL_LIFE"))
		if world_fx != null and world_fx.has_method("trail_band_colors"):
			for band_color in world_fx.trail_band_colors():
				colors[band_color] = true
		for p in pts:
			if float(p["t"]) > life:
				stale += 1
		_ok("след кота — радуга из шести полос", colors.size() >= 6, "цветов %d" % colors.size())
		var still: bool = not _trail_ref.is_empty() and world_fx != null and _trail_ref in world_fx.cat_pts
		var aged: float = float(_trail_ref.get("t", -1.0)) if still else -1.0
		var grew: float = aged - _trail_age0
		var step_s: float = 0.05
		if bal != null:
			step_s = float(bal.get("CAT_TRAIL_STEP"))
		var head_t: float = _trail_head_age()
		# 0.35 с ожидания: допуск на границы кадров. Голова всегда моложе шага
		# эмиссии — иначе снова меряем фазу, а не старение конкретной точки.
		_ok("след кота стареет",
				still and grew >= 0.30 and grew <= 0.45 and head_t < step_s + 0.02,
				"возраст %.3f -> %.3f (+%.3f), голова %.3f%s" % [_trail_age0, aged, grew, head_t,
				"" if still else ", точка вытеснена"])
		_ok("старше 1.5 с точек следа нет", stale == 0, "просрочено %d" % stale)
		game.time_of_day = 0.93
		_next(ST_CAT_NIGHT, 0.3)


	## Ночь не гасит кота: лента и тело на материале эмиссии и видимы.
	func _s_cat_night() -> void:
		var trail: Node = world_fx.get_node_or_null("CatTrail") if world_fx != null else null
		var glow: Node = _cat.get_node_or_null("Glow") if _cat != null and is_instance_valid(_cat) else null
		var em: Node = get_tree().get_first_node_in_group("emission")
		var mat: Variant = em.get("glow_material") if em != null else null
		var trail_ok: bool = trail != null and trail.visible and trail.material == mat and mat != null
		var glow_ok: bool = glow != null and glow.visible and glow.material == mat and mat != null
		_ok("лента следа светится ночью", trail_ok, "CatTrail %s" % ("на эмиссии" if trail_ok else "нет"))
		_ok("тело кота светится ночью", glow_ok, "Glow %s" % ("на эмиссии" if glow_ok else "нет"))
		if _cat != null and is_instance_valid(_cat):
			_cat.queue_free()
		_cat = null
		if game != null:
			game.time_of_day = _tod0
		_next(ST_A3, 0.05)



	## Картинка A3 (#276): пламя, дуги, корка, бур, шаг, присед, предмет, споры.
	## Состояние задаётся прямо — без ожидания кадра, как проверки A2.
	## Каждая проверка читает раскладку или рисунок, не исходник.
	func _s_a3() -> void:
		_a3_flame()
		_a3_mine_beam()
		_a3_arcs()
		_a3_frost()
		_a3_burrow()
		_a3_stride()
		_a3_crouch()
		_a3_item()
		_a3_spores()
		_next(ST_GENERAL, 0.05)


	## Резак копки: квадраты дотягиваются до клетки, на бите — вспышка и сдвиг ≥2 px.
	## Читаем то, что герой нарисует (_mine_beam_marks), не исходник.
	func _a3_mine_beam() -> void:
		if player == null or not player.has_method("_mine_beam_marks"):
			_ok("резак дотягивается до клетки", false, "шва нет")
			return
		var pivot: Vector2 = Vector2.ZERO
		var cell: Vector2 = Vector2(80.0, 0.0)
		var far: Dictionary = player.call("_mine_beam_marks", pivot, cell, 0.6)
		var squares: Array = far["squares"]
		var reaches: bool = squares.size() == 3
		var far_x: float = 0.0
		for m in squares:
			var r: Rect2 = m["rect"]
			far_x = maxf(far_x, r.get_center().x)
			if r.position.x < 4.0 or r.get_center().x > cell.x + 1.0:
				reaches = false
		# Старая кирка обрывалась на 30 px. Последний квадрат обязан дойти до клетки.
		reaches = reaches and far_x > 70.0
		var quiet: Dictionary = player.call("_mine_beam_marks", pivot, cell, 0.2)
		var beat: Dictionary = player.call("_mine_beam_marks", pivot, cell, 0.35)
		var deep: Dictionary = player.call("_mine_beam_marks", pivot, cell, 0.95)
		var q0: Rect2 = quiet["squares"][0]["rect"]
		var b0: Rect2 = beat["squares"][0]["rect"]
		var kicked: bool = q0.get_center().distance_to(b0.get_center()) >= 2.0 \
				and float(beat["kick"]) >= 2.0 and float(quiet["kick"]) < 0.5
		var flashed: bool = not beat["flash"].is_empty() and quiet["flash"].is_empty()
		var cracks: bool = quiet["cracks"].is_empty() and beat["cracks"].size() == 1 \
				and deep["cracks"].size() == 2
		_ok("резак дотягивается до клетки", reaches and kicked and flashed and cracks,
				"квадратов %d, сдвиг %.1f, трещин %d" % [squares.size(), float(beat["kick"]), deep["cracks"].size()])


	## Языки топки: два момента с разницей 0.2 с дают разную высоту языков.
	## Высоту читаем из того, что горелка нарисует (Burner.flame_marks), не из формулы теста.
	func _a3_flame() -> void:
		var burner: Node = _a3_burner()
		if burner == null or not burner.has_method("flame_marks"):
			_ok("языки пламени меняют высоту", false, "горелки нет")
			return
		var h0: Array = burner.call("flame_marks", 0.0)
		var h1: Array = burner.call("flame_marks", 0.2)
		var differ: bool = h0.size() == 3 and h1.size() == 3 and h0 != h1
		var span: float = 0.0
		for i in mini(h0.size(), h1.size()):
			span = maxf(span, absf(float(h0[i]) - float(h1[i])))
		_ok("языки пламени меняют высоту", differ and span >= 1.0,
				"%s -> %s" % [str(h0), str(h1)])
		if burner != _gen:
			burner.queue_free()


	## Горящая горелка вне мира: та же _draw, но время языков задаём сами.
	func _a3_burner() -> Node:
		if _gen != null and is_instance_valid(_gen) and _gen.has_method("flame_marks"):
			return _gen
		var scr: GDScript = load("res://scripts/machines/burner.gd")
		var b: Node = scr.new()
		b.set("burn_left", 5.0)
		b.set("color", 1)
		b.set("enabled", true)
		return b


	## Дуга над зажжённым столбиком: три квадрата цвета луча, не серой дуги.
	## Квадраты — то, что ядро отдаёт в picture() (тот же путь, что _draw).
	func _a3_arcs() -> void:
		var arcs0: int = int(game.core_arcs) if game != null else 0
		var cells0: Array = game.core_cells.duplicate() if game != null else []
		var cell0: Vector2i = game.core_cell if game != null else Vector2i(-1, -1)
		if game != null:
			game.core_arcs = 1 << 0
			game.core_cell = Vector2i(3, 3)
			if not game.core_cells.has(game.core_cell):
				game.core_cells.append(game.core_cell)
		var scr: GDScript = load("res://scripts/machines/rainbow_core.gd")
		var core: Node = scr.new()
		core.set("cell", Vector2i(3, 3))
		var pic: Dictionary = core.call("picture") if core.has_method("picture") else {}
		var squares: Array = pic.get("arc", [])
		var beam: Color = Color(0, 0, 0, 0)
		var beams: GDScript = load("res://scripts/world/beams.gd")
		if beams.COLOR.size() > 1:
			beam = beams.COLOR[1]
		var dim: Color = scr.ARC_DIM
		var n: int = 0
		var colored: int = 0
		for s in squares:
			if not (s is Rect2):
				continue
			n += 1
			var c: Color = pic.get("arc_color", dim)
			if c.is_equal_approx(beam) and not c.is_equal_approx(dim):
				colored += 1
		_ok("дуга ядра — три квадрата цвета луча", n == 3 and colored == 3,
				"квадратов %d, цветом луча %d" % [n, colored])
		core.free()
		if game != null:
			game.core_arcs = arcs0
			game.core_cells = cells0
			game.core_cell = cell0


	## Корка заморозки: три квадрата цвета синего луча на оглушённом эхе.
	## Читаем picture() фантома, не текст _draw_frost.
	func _a3_frost() -> void:
		var ph: GDScript = load("res://scripts/entities/phantom.gd")
		var p: Node = ph.new()
		p.set("player", player)
		p.set("kind", "echo")
		p.set("state", int(_ph_enum.get("CHASE", 2)))
		p.set("stun", 1.0)
		p.set("jitter", 0.4)
		var pic: Dictionary = p.call("picture") if p.has_method("picture") else {}
		var squares: Array = pic.get("frost", [])
		var beams: GDScript = load("res://scripts/world/beams.gd")
		var ice: Color = beams.COLOR[beams.B] if beams.COLOR.size() > beams.B else Color(0, 0, 0, 0)
		var n: int = 0
		var colored: int = 0
		for s in squares:
			if not (s is Rect2):
				continue
			n += 1
			var c: Color = pic.get("frost_color", Color(0, 0, 0, 0))
			if c.is_equal_approx(ice):
				colored += 1
		_ok("корка заморозки цвета синего луча", n == 3 and colored == 3,
				"квадратов %d, синих %d" % [n, colored])
		p.free()


	## Копатель в погоне сыплет крошку: кадр рисунка вызывает тот же путь, что _draw.
	func _a3_burrow() -> void:
		# spawn_chip при переполнении вытесняет старейшие и размер не растёт.
		# Освобождаем место заранее, иначе «+0» не отличить от «крошка не сыплется».
		_a3_make_chip_room(CHIP_COUNT)
		var chips0: int = world_fx.chips.size() if world_fx != null else 0
		var p: Node = _a3_chase_burrower()
		if p.has_method("picture"):
			p.call("picture")
		else:
			p.call("_sparks_at_bit", 8.0)
		var grew: int = world_fx.chips.size() - chips0 if world_fx != null else 0
		var stone: Color = _a3_stone()
		var tinted: int = _a3_tinted_since(chips0, stone)
		_ok("копатель в погоне сыплет крошку", grew >= 4 and tinted == grew,
				"чипов +%d, цветом камня %d" % [grew, tinted])
		p.queue_free()
		_a3_burrow_full()


	## Тот же замер при полном массиве: крошка видна, даже когда лимит уже взят.
	func _a3_burrow_full() -> void:
		if world_fx == null or not world_fx.has_method("spawn_chip"):
			_ok("крошка видна и при полном массиве частиц", false, "эффектов нет")
			return
		var saved: Array = world_fx.chips.duplicate()
		var cap: int = _a3_chip_cap()
		var filler: Color = Color(0.15, 0.15, 0.15, 1.0)
		var cell: Vector2i = world.world_to_cell(player.global_position) if world != null else Vector2i.ZERO
		while world_fx.chips.size() + CHIP_COUNT <= cap:
			world_fx.spawn_chip(cell, filler)
		# Ровно до лимита: хвост добиваем, не вызывая вытеснение раньше времени.
		while world_fx.chips.size() < cap:
			world_fx.chips.append({
				"pos": Vector2.ZERO, "vel": Vector2.ZERO, "life": 1.0,
				"color": filler, "size": 2.0,
			})
		_a3_make_chip_room(CHIP_COUNT)
		var chips0: int = world_fx.chips.size()
		var p: Node = _a3_chase_burrower()
		if p.has_method("picture"):
			p.call("picture")
		else:
			p.call("_sparks_at_bit", 8.0)
		var grew: int = world_fx.chips.size() - chips0
		var stone: Color = _a3_stone()
		var tinted: int = _a3_tinted_since(chips0, stone)
		_ok("крошка видна и при полном массиве частиц", grew == CHIP_COUNT and tinted == grew,
				"чипов +%d, цветом камня %d (лимит %d)" % [grew, tinted, cap])
		p.queue_free()
		world_fx.chips = saved


	## Место под n новых частиц — тем же вытеснением, что spawn_chip.
	func _a3_make_chip_room(n: int) -> void:
		if world_fx == null:
			return
		var cap: int = _a3_chip_cap()
		var overflow: int = world_fx.chips.size() + n - cap
		for _i in maxi(0, overflow):
			if world_fx.chips.is_empty():
				break
			world_fx.chips.remove_at(0)


	func _a3_chip_cap() -> int:
		var wfx: GDScript = load("res://scripts/ui/world_fx.gd")
		return int(wfx.get_script_constant_map().get("MAX_CHIPS", 160))


	func _a3_stone() -> Color:
		if db != null and db.has_method("pal"):
			return db.pal("s_base")
		return Color(0, 0, 0, 0)


	func _a3_tinted_since(chips0: int, stone: Color) -> int:
		if world_fx == null:
			return 0
		var tinted: int = 0
		for i in range(chips0, world_fx.chips.size()):
			var c: Color = world_fx.chips[i]["color"]
			if c.is_equal_approx(stone):
				tinted += 1
		return tinted


	## Копатель в погоне, готовый сыпануть крошку на первом кадре picture().
	## jitter/_spark_t/state — после add_child: Phantom._ready() затирает
	## jitter случайным randf()*10, и при jitter < 0.2 гейт _sparks_at_bit молчит.
	func _a3_chase_burrower() -> Node:
		var ph: GDScript = load("res://scripts/entities/phantom.gd")
		var p: Node = ph.new()
		p.set("player", player)
		p.set("kind", "burrower")
		p.set("facing", 1)
		scene.add_child(p)
		var chase: int = int(_ph_enum.get("CHASE", 2))
		p.set("state", chase)
		p.set("jitter", 1.0)
		p.set("_spark_t", 0.0)
		p.global_position = player.global_position + Vector2(48.0, 0.0)
		assert(int(p.get("state")) == chase)
		assert(is_equal_approx(float(p.get("jitter")), 1.0))
		assert(is_equal_approx(float(p.get("_spark_t")), 0.0))
		return p


	## Шаг: ведущая лапка на 2 px вперёд (разница двух фаз), корпус — не дальше 1 px.
	## Раскладка — body_layout, то же, что рисует Avatar. Поза задаётся прямо.
	func _a3_stride() -> void:
		var w0: float = player.walk_anim
		var v0: Vector2 = player.vel
		var f0: int = int(player.facing)
		var g0: bool = bool(player.on_ground)
		player.facing = 1
		player.on_ground = true
		player.vel = Vector2.ZERO
		player.walk_anim = 0.0
		var idle: Dictionary = player.body_layout()
		player.vel = Vector2(player.SPEED, 0.0)
		player.walk_anim = PI * 0.5
		var fore: Dictionary = player.body_layout()
		player.walk_anim = PI * 1.5
		var back: Dictionary = player.body_layout()
		player.walk_anim = w0
		player.vel = v0
		player.facing = f0
		player.on_ground = g0
		var step: float = (fore["leg_front"] as Rect2).position.x - (back["leg_front"] as Rect2).position.x
		var lean: float = (fore["torso"] as Rect2).position.x - (idle["torso"] as Rect2).position.x
		# Герой — котик (скафандра нет): лапка шагает на 2 px, корпус не кренится больше 1 px.
		_ok("шаг на 2 px, корпус не дальше 1 px",
				is_equal_approx(step, 2.0) and absf(lean) <= 1.0,
				"нога %+.0f px, торс %+.0f px" % [step, lean])


	## Присед: crouch > 0 опускает торс на 1 px и укорачивает его на 1 px.
	func _a3_crouch() -> void:
		var stood: Dictionary = player.body_layout()
		var y0: float = stood["torso"].position.y
		var h0: float = stood["torso"].size.y
		player.crouch = 0.2
		var sat: Dictionary = player.body_layout()
		var y1: float = sat["torso"].position.y
		var h1: float = sat["torso"].size.y
		player.crouch = 0.0
		_ok("присед опускает торс на 1 px",
				is_equal_approx(y1 - y0, 1.0) and is_equal_approx(h0 - h1, 1.0),
				"торс y %.0f -> %.0f, высота %.0f -> %.0f" % [y0, y1, h0, h1])


	## Предмет на земле покачивается на 1 px: два возраста дают сдвиг position.y ровно на 1.
	func _a3_item() -> void:
		var scr: GDScript = load("res://scripts/entities/item_entity.gd")
		var e: Node2D = scr.new()
		var ids: GDScript = load("res://scripts/core/ids.gd")
		e.item_id = int(ids.I.COAL)
		e.grounded = true
		e.despawn = false
		scene.add_child(e)
		var y0: float = e.position.y
		e.age = 0.0
		e.call("_bob_tick")
		var low: float = e.position.y
		e.age = PI / 6.0
		e.call("_bob_tick")
		var high: float = e.position.y
		var d: float = absf(high - low)
		_ok("предмет на земле покачивается на 1 px", is_equal_approx(d, 1.0),
				"y %.0f -> %.0f (старт %.0f)" % [low, high, y0])
		e.queue_free()


	## Споры ночью: угол кремового пятна на шляпке — пиксель bio, и шейдер эмиссии
	## подменяет его на bio только при night > 0. Читаем атлас и shader_code().
	func _a3_spores() -> void:
		var img: Image = _a3_cap_image()
		var spore: Color = db.pal("fl3") if db != null else Color(0, 0, 0, 0)
		var cap: Color = db.pal("fl1") if db != null else Color(0, 0, 0, 0)
		var bio: Color = db.pal("bio") if db != null else Color(0, 0, 0, 0)
		# Угол, который ищет шейдер: пиксель bio, слева и сверху — кремовое пятно (fl3).
		# Соседи розовой шляпки (fl1) не считаются: ночь зажигает только такой угол.
		var tips: int = 0
		var pink_corners: int = 0
		if img != null:
			for y in range(1, img.get_height()):
				for x in range(1, img.get_width()):
					var left_cream: bool = _a3_near(img.get_pixel(x - 1, y), spore)
					var up_cream: bool = _a3_near(img.get_pixel(x, y - 1), spore)
					if not (left_cream and up_cream):
						continue
					if _a3_near(img.get_pixel(x, y), bio):
						tips += 1
					elif _a3_near(img.get_pixel(x, y), cap):
						pink_corners += 1
		var em: GDScript = load("res://scripts/ui/emission.gd")
		var code: String = em.shader_code()
		# Ветка ночи подменяет этот угол на bio. Список glow_colors bio не доказывает:
		# без ветки night угол остаётся кремовым и гаснет.
		var branch: int = code.find("night > 0.0")
		var tail: String = code.substr(branch) if branch >= 0 else ""
		var lit: bool = branch >= 0 and tail.contains("spot") \
				and tail.contains("mix(c, vec3(%.4f, %.4f, %.4f)" % [bio.r, bio.g, bio.b]) \
				and tail.contains("%.4f, %.4f, %.4f" % [spore.r, spore.g, spore.b])
		_ok("споры ночью горят на эмиссии", tips >= 1 and lit,
				"углов %d (розовых %d), шейдер %s" % [tips, pink_corners, "с ночью" if lit else "без ночи"])


	func _a3_cap_image() -> Image:
		if db == null:
			return null
		var ids: GDScript = load("res://scripts/core/ids.gd")
		var cell: Vector2i = db.atlas_of_tile.get(int(ids.T.LEAVES), Vector2i(-1, -1))
		var tex: ImageTexture = db.atlas_texture
		if tex == null or cell.x < 0:
			return null
		var img: Image = tex.get_image()
		var ts: int = int(db.TILE_SIZE)
		return img.get_region(Rect2i(cell.x * ts, cell.y * ts, ts, ts))


	func _a3_near(a: Color, b: Color) -> bool:
		return absf(a.r - b.r) < 0.02 and absf(a.g - b.g) < 0.02 and absf(a.b - b.b) < 0.02


	## Окно топки горящей горелки — цвет луча, не сажа холодной топки.
	func _check_flame() -> void:
		if _gen == null or not bool(_gen.call("burning")):
			_ok("окно топки цветом луча", false, "горелка не горит")
			return
		var c: int = int(_gen.color)
		var beams: GDScript = load("res://scripts/world/beams.gd")
		var palette: Array = beams.COLOR
		var want: Color = palette[c] if c > 0 and c < palette.size() else Color(0, 0, 0, 0)
		var soot: Color = Color("#C4A484")
		var src: String = FileAccess.get_file_as_string("res://scripts/machines/burner.gd")
		var paints: bool = src.contains("flame = Beams.COLOR[color]") and src.contains("Rect2(-4.0, -2.0, 6.0, 5.0), flame")
		_ok("окно топки цветом луча", paints and want != soot,
				"цвет %d %s" % [c, str(want)])


	## Возраст самой свежей точки следа (0 — следа нет).
	func _trail_head_age() -> float:
		if world_fx == null or world_fx.cat_pts.is_empty():
			return 0.0
		return float(world_fx.cat_pts.back()["t"])


	# ------------------------------------------------------------------ общее

	func _s_general() -> void:
		var values: Dictionary = {
			"walk_anim": float(player.walk_anim),
			"breath": float(player._breath),
			"mining_progress": float(player.mining_progress),
			"task_progress": float(player.task_progress),
			"facing": float(player.facing),
			"hp": float(player.hp),
			"noise": float(player.noise),
		}
		if _phantom != null and is_instance_valid(_phantom):
			values["jitter"] = float(_phantom.jitter)
			values["phantom_hp"] = float(_phantom.hp)
			values["stun"] = float(_phantom.stun)
			values["rebuilds"] = float(_phantom.rebuilds)
		if _gen != null and is_instance_valid(_gen):
			values["machine_anim"] = float(_gen.anim)
		if _gen != null and is_instance_valid(_gen):
			values["burn_left"] = float(_gen.burn_left)
		var bad: Array = []
		var huge: Array = []
		for k in values.keys():
			var v: float = float(values[k])
			if is_nan(v) or not is_finite(v):
				bad.append(k)
			elif absf(v) > 1.0e6:
				huge.append(k)
		_ok("значения анимации конечны", bad.is_empty(), "проблемные: %s" % str(bad))
		_ok("значения в разумных пределах", huge.is_empty(), "запредельные: %s" % str(huge))
		_finish()


	func _finish() -> void:
		done = true
		_cleanup()


	func _cleanup() -> void:
		_clear_input()
		_pin = false
		if player != null and is_instance_valid(player):
			player.test_input = {}
			player.invuln = 0.0
			player.hp = player.MAX_HP
		if _phantom != null and is_instance_valid(_phantom):
			_phantom.queue_free()
			_phantom = null
		_free_phantoms()
		for p in _placed:
			var cell: Vector2i = p["cell"]
			var node: Node = p["node"]
			if node != null and is_instance_valid(node):
				world.machines.erase(cell)
				node.queue_free()
		_placed.clear()
		_gen = null
		_smelter = null
		_belt = null
		if game != null:
			game.time_of_day = _tod0


	# --------------------------------------------------------------- помощники

	## Задать состояние клавиши в шве ввода игрока.
	func _set_key(code: int, down: bool) -> void:
		var keys: Dictionary = player.test_input.get("keys", {})
		keys[code] = down
		player.test_input["keys"] = keys


	## Задать состояние кнопки мыши в шве ввода игрока.
	func _set_mouse_button(btn: int, down: bool) -> void:
		var mb: Dictionary = player.test_input.get("mouse_buttons", {})
		mb[btn] = down
		player.test_input["mouse_buttons"] = mb


	## Сбросить весь ввод: ни одна клавиша не нажата, мышь не задана.
	func _clear_input() -> void:
		if player == null:
			return
		player.test_input = {"keys": {}, "mouse": Vector2.ZERO, "mouse_buttons": {}}


	## Пульс релея — та же формула, что в world_fx._draw.
	func _relay_pulse() -> float:
		return 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) * 0.003)


	## Карта освещённости мира (сумма мощностей источников в радиусе).
	## Считается один раз, чтобы не платить за world.light_at() в каждой клетке.
	func _build_light_grid() -> void:
		_light_grid.resize(world.W * world.H)
		_light_grid.fill(0.0)
		for l in world.lights:
			var lp: Vector2 = l["pos"]
			var rad: float = float(l["radius"])
			var pw: float = float(l["power"])
			var x0: int = maxi(0, int(floor((lp.x - rad) / world.TILE)))
			var x1: int = mini(world.W - 1, int(floor((lp.x + rad) / world.TILE)))
			var y0: int = maxi(0, int(floor((lp.y - rad) / world.TILE)))
			var y1: int = mini(world.H - 1, int(floor((lp.y + rad) / world.TILE)))
			for y in range(y0, y1 + 1):
				for x in range(x0, x1 + 1):
					var d: float = (world.cell_to_world(Vector2i(x, y)) - lp).length()
					if d < rad:
						_light_grid[y * world.W + x] += pw


	func _light_at_grid(c: Vector2i) -> float:
		if c.x < 0 or c.y < 0 or c.x >= world.W or c.y >= world.H:
			return 9.0
		return _light_grid[c.y * world.W + c.x]


	## Тёмная подземная клетка с широким коридором: нет света, есть пол,
	## и по бокам (в том числе на 3 клетки вправо) тоже пол и пустота —
	## там сможет встать фантом и видеть игрока.
	func _find_dark_cell() -> void:
		for y in range(56, world.H - 6):
			for x in range(6, world.W - 6):
				var c: Vector2i = Vector2i(x, y)
				if not _dark_corridor_ok(c):
					continue
				_dark_cell = c
				return


	func _dark_corridor_ok(c: Vector2i) -> bool:
		if world.get_tile_v(c) != IDs.T.AIR:
			return false
		if world.get_tile_v(c + Vector2i(0, 1)) == IDs.T.AIR:
			return false
		if _light_at_grid(c) > DARK_MAX:
			return false
		for dx in [-3, -2, -1, 1, 2, 3]:
			var c2: Vector2i = c + Vector2i(dx, 0)
			if world.get_tile_v(c2) != IDs.T.AIR:
				return false
			if world.get_tile_v(c2 + Vector2i(0, 1)) == IDs.T.AIR:
				return false
			if _light_at_grid(c2) > DARK_MAX:
				return false
		return true


	## Минерируемый тайл: мягкий (ломается за пару секунд) и с дропом.
	func _find_mine_cell() -> void:
		var base_x: int = world.beacon_cell.x
		for dx in range(-30, 31):
			var x: int = base_x + dx
			if x < 1 or x >= world.W - 1:
				continue
			# Под буровой тайл копать нельзя: её шахта сама выкапывает столбец,
			# и к моменту проверки тайла уже может не быть (в --test буровая
			# раздела «Постройки» стоит в 30 клетках от релея).
			if _column_has_machine(x):
				continue
			var top: int = world.surface[x]
			for dy in range(1, 6):
				var c: Vector2i = Vector2i(x, top + dy)
				var t: int = world.get_tile_v(c)
				if t == IDs.T.AIR:
					continue
				if float(db.tile_hard(t)) > SOFT_TILE_HARD:
					continue
				if int(db.tile_drop(t)) == IDs.I.NONE:
					continue
				_mine_cell = c
				return


	## Где встать, чтобы луч от центра клетки героя доходил до центра тайла.
	func _mine_stand(cell: Vector2i) -> Vector2:
		var mouse: Vector2 = world.cell_to_world(cell)
		var shifts: Array = [Vector2(26.0, -22.0), Vector2(-26.0, -22.0), Vector2(0.0, -24.0), Vector2(20.0, -8.0)]
		for s in shifts:
			var pos: Vector2 = mouse + s
			var origin: Vector2 = world.cell_to_world(world.world_to_cell(pos))
			var hit: Vector2i = world.first_solid_on_ray(origin, mouse)
			if hit.x < 0 or hit == cell:
				return pos
		return mouse + shifts[0]


	## Стоит ли в столбце x какая-нибудь постройка.
	func _column_has_machine(x: int) -> bool:
		for cell in world.machines.keys():
			if int(cell.x) == x:
				return true
		return false


	## Терминал задания. Питания нет (#170): читается любой.
	## Пустой центр лагеря ядро больше не запускает (#175).
	func _find_terminal_cell() -> void:
		for t in world.terminals:
			_terminal_cell = t
			return
		_terminal_cell = world.beacon_cell


	## Убрать всех фантомов сцены.
	func _free_phantoms() -> void:
		for p in get_tree().get_nodes_in_group("phantom"):
			if is_instance_valid(p):
				p.queue_free()


	## Базовый цвет фантома и цвет в состоянии CHASE — из исходника.
	func _phantom_colors() -> Array:
		var out: Array = []
		var src: String = FileAccess.get_file_as_string("res://scripts/entities/phantom.gd")
		if src.is_empty():
			return out
		var lines: PackedStringArray = src.split("\n")
		for i in lines.size():
			var t: String = lines[i].strip_edges()
			if t.begins_with("var base: Color = Color("):
				out.append(_parse_color(t))
			elif t == "if state == St.CHASE:" and i + 1 < lines.size():
				var nxt: String = lines[i + 1].strip_edges()
				if nxt.begins_with("base = Color("):
					out.append(_parse_color(nxt))
		return out


	## Разбор литерала вида Color(0.30, 0.16, 0.34) из исходника.
	func _parse_color(line: String) -> Color:
		var a: int = line.find("Color(")
		if a < 0:
			return Color(0, 0, 0, 0)
		var b: int = line.find(")", a)
		if b < 0:
			return Color(0, 0, 0, 0)
		var parts: PackedStringArray = line.substr(a + 6, b - a - 6).split(",")
		if parts.size() < 3:
			return Color(0, 0, 0, 0)
		var c: Color = Color(float(parts[0]), float(parts[1]), float(parts[2]))
		if parts.size() >= 4:
			c.a = float(parts[3])
		return c


# ------------------------------------------------------------- отдельный запуск

var _runner: Node = null
var _scene: Node = null
var _started: bool = false
var _seed_value: int = 31337


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="):
			_seed_value = int(a.substr(7))


func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		# Фиксированный сид: сцена должна быть воспроизводимой.
		seed(_seed_value)
		_scene = load("res://scenes/main.tscn").instantiate()
		root.add_child(_scene)
		current_scene = _scene
		_runner = Runner.new(null)
		root.add_child(_runner)
		_runner.start(_scene)
		return false
	if _runner == null:
		return false
	if _runner.done:
		print("")
		print("ИТОГ: проверок %d, провалов %d" % [_runner.checks, _runner.fails])
		quit(1 if _runner.fails > 0 else 0)
		return true
	return false
