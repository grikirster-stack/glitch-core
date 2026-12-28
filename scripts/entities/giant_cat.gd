class_name GiantCat
extends CatMob
## Большой Мур — кот-великан (хотелка детей): вдвое больше героя, никого не обижает.
## Гуляет у своего дома на лугу, ночью и иногда днём спит («Zz»). Погладишь (E) —
## мурлычет, сердечки и +GIANT_PET_HEAL здоровья (одному герою не чаще GIANT_PET_CD).
##
## Обидели (взмах, импульс) — «ШШШ!», глаза красные, и он медленно идёт за обидчиком
## (GIANT_CHASE_SPEED — от него легко уйти, но сам он не отстаёт) и бьёт лапой с
## замахом (GIANT_PAW_DMG, отбрасывает). Убить его нельзя — каждый удар только
## продлевает обиду. Успокаивается сам (GIANT_ANGER с), когда обидчик далеко или
## погиб — или если угостить его фруктом (E с вишней, яблоком или кокосом в руке).
##
## Стеной его не удержать: упёрся в преграду, которую не перепрыгнуть, — замах и «БАМ!»
## (GIANT_SMASH_*): стена перед ним во весь рост рассыпается, блоки выпадают предметами,
## постройки — разобранными. Домики Мурграда, терминалы и коренную породу не трогает.
## Гуляющий спокойный Мур чужие стены не ломает — разворачивается; ломает, только если
## его заперли с обеих сторон.
##
## С мячиком Мур играет (ADR-022, § 9): спокойный, видит мячик рядом — подходит и с замахом
## отбивает его лапой навесом к герою: выходит игра в пас. От пуза Мура мячик отскакивает и
## падает у лап (ToyBall). За мячиком он от дома не уходит, спящий и сердитый не играет, без
## героя рядом — тоже; наигрался — отдыхает. Наград за это нет.
##
## Теней Мур не любит (ADR-024): тень ближе GIANT_SCARE_R — «ШШШ!», и она бежит от него, как
## от сирены. Спящий для этого просыпается. Рядом с ним ночью спокойно от теней — но не от
## ниндзя. Тени налёта на базу идут своим курсом: Мур отгоняет тени от себя, а не сторожит.

enum St { WANDER, NAP, ANGRY, HOME }

## Окрас «Дымок» (серый полосатый), обычные ушки, шарфик, без рюкзака.
const LOOK_PARTS: Array = [4, 4, 0, 3]
## Габарит рисунка от середины: кот вдвое больше обычного, имя, «ШШШ!» и сердечки (OnScreen).
const DRAWN: Rect2 = Rect2(-90.0, -110.0, 180.0, 170.0)

const SCALE: float = 2.0
const NAME: String = "Большой Мур"   # i18n: таблица — имя переводят строки и табличка над ним
## Флаг строки сети «шипит»: обиделся или отгоняет тени. У ниндзя этот бит — «расколдован», у
## червя — «уходит в землю»; Мур ни тем, ни другим не бывает. Пока бит стоит, взмах и тап в
## Мура не целятся (Player, TouchControls) — тень рядом с ним бьют, не обижая его.
const F_HISS: int = CatMob.F_FREED
## Как часто Мур оглядывается на тени, с.
const SCARE_LOOK: float = 0.3
## Герою ближе этого говорят, что Мур отгоняет тени, px; одному герою — не чаще, с (смена).
const SCARE_TELL_DIST: float = 240.0
const SCARE_TELL_GAP: float = 240.0
## Как часто Мур оглядывается на мячики, с; идёт к мячику дольше этого и не дошёл — бросает.
const BALL_LOOK: float = 0.2
const BALL_WALK_MAX: float = 6.0
## Герою говорят, что Мур играет с ним, не чаще, с (смена).
const BALL_TELL_GAP: float = 240.0
## Чем можно угостить.
const FOODS: Array = [IDs.I.CHERRY, IDs.I.APPLE, IDs.I.COCONUT, IDs.I.MUSHROOM]

var state: int = St.WANDER
var home: Vector2 = Vector2.ZERO
var look: int = 0
var anger: float = 0.0
var offender: Node2D = null
var _target_x: float = 0.0
var _idle_t: float = 0.0
var _far_t: float = 0.0
var _paw_t: float = 0.0
var _paw_cd: float = 0.0
var _hearts_t: float = 0.0
var _hiss_t: float = 0.0
## Преграда: сколько упирается, замах удара по стене, ударов впустую, трещины в клетках.
var _block_t: float = 0.0
var _smash_t: float = 0.0
var _smash_miss: int = 0
var _bam_t: float = 0.0
var _last_x: float = 0.0
var _cracks: Dictionary = {}
## Гуляющий: когда упирался слева и справа (Game.game_time) — заперли ли его.
var _blocked_l: float = -1.0e9
var _blocked_r: float = -1.0e9
## Кого когда гладили (id героя → Game.game_time).
var _pet_at: Dictionary = {}
var show_name: bool = false
## Тени (ADR-024): до следующего взгляда на них, до следующего «ШШШ!»; сколько раз отогнал.
var _scare_t: float = 0.0
var _scare_cd: float = 0.0
var shades_scared: int = 0
## Когда герою (по id узла) последний раз сказали, что Мур отгоняет тени, Game.game_time.
static var _scare_told: Dictionary = {}
## Марионетка: стоял ли флаг «шипит» в прошлом кадре — «ШШШ!» показываем один раз на шипение.
var _hiss_seen: bool = false
## Мячик (ADR-022, § 9): с каким играет, куда к нему идти, замах, пауза после удара, сколько
## ещё на мячики не смотрит (наигрался, упёрся), сколько идёт к мячику.
var _ball: ToyBall = null
var _ball_want: float = 0.0
var _ball_look_t: float = 0.0
var _ball_walk_t: float = 0.0
var _bat_t: float = 0.0
var _bat_cd: float = 0.0
var _ball_rest: float = 0.0
## Удары серии (не реже раза в GIANT_BALL_RALLY с) и когда бил в прошлый раз, Game.game_time.
var _bat_run: int = 0
var _bat_last: float = -1.0e9
## Сколько раз Мур отбил мячик (сценарии).
var bats: int = 0
## Когда герою (по id узла) последний раз сказали, что Мур с ним играет, Game.game_time.
static var _ball_told: Dictionary = {}


static func create(at: Vector2, seed: int) -> GiantCat:
	var g: GiantCat = GiantCat.new()
	g.kind = CatMob.Kind.GIANT
	g.size = Vector2(22.0, 42.0)
	g.position = at
	g.home = at
	g._target_x = at.x
	g.rng.seed = seed
	g.look = Profile.Look.pack(PackedInt32Array(LOOK_PARTS))
	g._init_id()
	return g


func _ready() -> void:
	add_to_group("giant_cat")
	add_to_group("cat_mob")
	z_index = 4
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_net_target = global_position


func angry() -> bool:
	return state == St.ANGRY


func sleeping() -> bool:
	return state == St.NAP


func _physics_process(delta: float) -> void:
	show_name = UI.eye().distance_to(global_position) < 90.0   # герой или камера редактора карты
	if net_puppet:
		_puppet_tick(delta)
		_hearts_t = 1.2 if (flags & F_HEARTS) != 0 and _hearts_t <= 0.0 else maxf(0.0, _hearts_t - delta)
		return
	breath += delta
	hurt_t = maxf(0.0, hurt_t - delta)
	_hearts_t = maxf(0.0, _hearts_t - delta)
	_hiss_t = maxf(0.0, _hiss_t - delta)
	_paw_cd = maxf(0.0, _paw_cd - delta)
	_bam_t = maxf(0.0, _bam_t - delta)
	_scare_cd = maxf(0.0, _scare_cd - delta)
	_bat_cd = maxf(0.0, _bat_cd - delta)
	_ball_rest = maxf(0.0, _ball_rest - delta)
	if state != St.WANDER:
		# Спит, сердится, идёт домой — не до мячика: замах, если был, брошен.
		_bat_t = 0.0
		_ball = null
	_scare_t -= delta
	if _scare_t <= 0.0:
		_scare_t = SCARE_LOOK
		_scare_shades()
	if _smash_t > 0.0:
		# Замах по стене: стоит, лапа поднята; на исходе — удар.
		_smash_t -= delta
		if _smash_t <= 0.0:
			_smash()
		_walk(delta, 0.0, -280.0)
		_update_flags()
		_show()
		return
	var want: float = 0.0
	match state:
		St.WANDER:
			want = _ball_want if _ball_tick(delta) else _wander(delta)
			if Game.is_night() and rng.randf() < delta * 0.2:
				state = St.NAP
		St.NAP:
			if not Game.is_night() and rng.randf() < delta * 0.1:
				state = St.WANDER
		St.ANGRY:
			want = _chase(delta)
		St.HOME:
			var dx: float = home.x - global_position.x
			if absf(dx) < 12.0:
				state = St.WANDER
			else:
				facing = 1 if dx > 0.0 else -1
				want = signf(dx) * Balance.GIANT_WANDER_SPEED * 1.5
	_last_x = global_position.x
	_walk(delta, want, -280.0)
	_check_blocked(delta, want)
	_update_flags()
	_show()


## Перерисоваться: один раз на кадр и только у края экрана или ближе (OnScreen).
func _show() -> void:
	if OnScreen.sees(self, DRAWN):
		OnScreen.redraw_once(self)


# ------------------------------------------------------------------ ПРЕГРАДА

## Шёл, а не сдвинулся: перед ним стена. Сердитый и идущий домой — замах по стене;
## гуляющий — разворот (и удар, если упирался с обеих сторон — заперли).
func _check_blocked(delta: float, want: float) -> void:
	if absf(want) < 1.0 or absf(global_position.x - _last_x) > absf(want) * delta * 0.25:
		_block_t = 0.0
		return
	if _wall_cells().is_empty():
		_block_t = 0.0
		return
	_block_t += delta
	if _block_t < Balance.GIANT_SMASH_STUCK:
		return
	_block_t = 0.0
	if state == St.WANDER:
		if _ball != null:
			# Шёл к мячику и упёрся в стену: забывает о нём — лбом в стену не стоит.
			_ball = null
			_ball_rest = maxf(_ball_rest, Balance.GIANT_BALL_GIVE_UP)
		var now: float = Game.game_time
		if want < 0.0:
			_blocked_l = now
		else:
			_blocked_r = now
		if now - _blocked_l > Balance.GIANT_CAGED or now - _blocked_r > Balance.GIANT_CAGED:
			# Не заперт — просто разворачивается и гуляет в другую сторону.
			_target_x = global_position.x - signf(want) * rng.randf_range(40.0, Balance.GIANT_WANDER)
			return
	_smash_t = Balance.GIANT_SMASH_WINDUP
	_sound("cat_meow", -6.0, 0.5)


## Клетки стены перед Муром во весь рост (твёрдые), сверху вниз.
func _wall_cells() -> Array:
	var out: Array = []
	var fx: float = global_position.x + float(facing) * (size.x * 0.5 + 4.0)
	var cx: int = int(floor(fx / float(World.TILE)))
	var top: int = int(floor((global_position.y - size.y * 0.5) / float(World.TILE)))
	var bottom: int = int(floor((global_position.y + size.y * 0.5 - 1.0) / float(World.TILE)))
	for cy in range(top, bottom + 1):
		var c: Vector2i = Vector2i(cx, cy)
		if World.in_bounds(c.x, c.y) and World.is_solid_cell(c):
			out.append(c)
	return out


## Можно ли разбить клетку: не домик Мурграда, не терминал, не коренная порода.
static func smashable(c: Vector2i) -> bool:
	var tid: int = World.get_tile_v(c)
	if World.is_protected(c) or tid == IDs.T.TERMINAL or tid == IDs.T.RELAY_CORE:
		return false
	var m = World.machines.get(c)
	if m != null and bool(m.get("permanent")):
		return false
	return DB.tile_hard(tid) < 100.0


## Удар по стене: трещина в каждой клетке во весь рост; треснула до конца — рассыпалась,
## блок выпал предметом (постройка — разобранной, с содержимым).
func _smash() -> void:
	var cells: Array = _wall_cells()
	var broke: int = 0
	var blocked: bool = false
	for c in cells:
		if not smashable(c):
			blocked = true
			continue
		var tid: int = World.get_tile_v(c)
		var crack: float = float(_cracks.get(c, 0.0)) + Balance.GIANT_SMASH_POWER
		UI.spawn_chip(c, DB.tile_color(tid))
		if crack + 0.001 < DB.tile_hard(tid):
			_cracks[c] = crack
			continue
		_cracks.erase(c)
		_break_cell(c, tid)
		broke += 1
	_bam_t = 0.8
	_sound("break", -2.0, 0.55)
	_sound("hit", -6.0, 0.4)
	if broke == 0 and blocked:
		_smash_miss += 1
		if _smash_miss >= Balance.GIANT_SMASH_TRIES:
			# Несокрушимое (домик, терминал): сдаётся и идёт домой.
			_smash_miss = 0
			if state == St.ANGRY:
				_calm(false)
			elif state == St.HOME:
				home = global_position
				state = St.WANDER
	else:
		_smash_miss = 0
	if broke > 0 and state == St.ANGRY and offender != null and is_instance_valid(offender) \
			and offender.has_method("tell") and not _told_smash:
		_told_smash = true
		offender.tell(Tr.pack("БАМ! %s ломает стену — от него не спрячешься. Угости его фруктом!", [Tr.word(NAME)]),
				Color(1.0, 0.6, 0.5))


var _told_smash: bool = false


func _break_cell(c: Vector2i, tid: int) -> void:
	var m = World.machines.get(c)
	if m != null and m.has_method("dismantle"):
		var item: int = m.dismantle()
		if item != IDs.I.NONE:
			_drop(item, 1, World.cell_to_world(c))
		if World.get_tile_v(c) == tid and DB.tile_solid(tid):
			World.set_tile(c.x, c.y, IDs.T.AIR)
		return
	World.set_tile(c.x, c.y, IDs.T.AIR)
	var drop: int = DB.tile_drop(tid)
	if drop != IDs.I.NONE and drop != 0:
		_drop(drop, 1, World.cell_to_world(c))


func _drop(id: int, n: int, at: Vector2) -> void:
	ItemEntity.drop(id, n, at + Vector2(rng.randf_range(-3.0, 3.0), -2.0))


## Прогулка у дома: постоять, пройти пару шагов, снова постоять.
func _wander(delta: float) -> float:
	if _idle_t > 0.0:
		_idle_t -= delta
		return 0.0
	var dx: float = _target_x - global_position.x
	if absf(dx) < 3.0:
		_idle_t = rng.randf_range(2.0, 5.0)
		_target_x = home.x + rng.randf_range(-Balance.GIANT_WANDER, Balance.GIANT_WANDER)
		# Днём тоже иногда прилечь.
		if rng.randf() < 0.15:
			state = St.NAP
		return 0.0
	facing = 1 if dx > 0.0 else -1
	return signf(dx) * Balance.GIANT_WANDER_SPEED


## Сердится: идёт за обидчиком, рядом — лапой с замахом.
func _chase(delta: float) -> float:
	anger -= delta
	if offender == null or not is_instance_valid(offender) or bool(offender.get("dead")) or anger <= 0.0:
		_calm(false)
		return 0.0
	var to: Vector2 = offender.global_position - global_position
	if to.length() > Balance.GIANT_GIVE_UP_PX:
		_far_t += delta
		if _far_t > 8.0:
			_calm(false)
			return 0.0
	else:
		_far_t = 0.0
	facing = 1 if to.x >= 0.0 else -1
	if _paw_t > 0.0:
		_paw_t -= delta
		if _paw_t <= 0.0:
			_paw_cd = Balance.GIANT_PAW_GAP
			if absf(to.x) < Balance.GIANT_PAW_REACH + 10.0 and absf(to.y) < 44.0:
				var knock: Vector2 = Vector2(float(facing) * Balance.GIANT_PAW_KNOCK, -140.0)
				offender.damage(Balance.GIANT_PAW_DMG, knock, "giant")
				_sound("hit", -4.0, 0.6)
		return 0.0
	if absf(to.x) < Balance.GIANT_PAW_REACH and absf(to.y) < 44.0:
		if _paw_cd <= 0.0:
			_paw_t = Balance.GIANT_PAW_WINDUP
		return 0.0
	return signf(to.x) * Balance.GIANT_CHASE_SPEED


# ------------------------------------------------------------------ ТЕНИ (ADR-024)

## Тени ближе GIANT_SCARE_R бегут от Мура GIANT_SCARE_TIME секунд (Phantom.force_flee, как от
## сирены) — и столько же после того, как отбежали. «ШШШ!» — не чаще раза в GIANT_SCARE_CD.
## Спящий Мур просыпается и стоит, пока не уснёт снова. Героя это не касается: Мур шипит на
## тень, а не обижается. Тени налёта и осады идут своим курсом.
func _scare_shades() -> void:
	var scared: int = 0
	for p in get_tree().get_nodes_in_group("phantom"):
		if not bool(p.get("alive")) or bool(p.get("net_puppet")) or bool(p.get("raid")) or p._on_siege():
			continue
		if (p as Node2D).global_position.distance_to(global_position) > Balance.GIANT_SCARE_R:
			continue
		p.force_flee(Balance.GIANT_SCARE_TIME, global_position)
		scared += 1
	if scared == 0 or _scare_cd > 0.0:
		return
	_scare_cd = Balance.GIANT_SCARE_CD
	shades_scared += scared
	_hiss_t = 1.6
	if state == St.NAP:
		state = St.WANDER
		_idle_t = 3.0
		_target_x = global_position.x
	_sound("cat_meow", -2.0, 0.5)
	_tell_scare()


## Герою рядом — одна строка, что случилось: раз в смену, не на каждое «ШШШ!».
func _tell_scare() -> void:
	var hero: Node2D = CatMob.nearest_hero(global_position, SCARE_TELL_DIST)
	if hero == null or not hero.has_method("tell"):
		return
	var key: int = hero.get_instance_id()
	# Отметка из будущего — часы забега начались заново (новый мир): она не в счёт.
	var since: float = Game.game_time - float(_scare_told.get(key, -1.0e9))
	if since >= 0.0 and since < SCARE_TELL_GAP:
		return
	if _scare_told.size() > 64:
		_scare_told.clear()
	_scare_told[key] = Game.game_time
	hero.tell("Большой Мур шипит на тени: рядом с ним они не подойдут.", Color(0.75, 1.0, 0.85))


# ------------------------------------------------------------------ МЯЧИК (ADR-022, § 9)

## Спокойный Мур и мячик: идёт к нему и отбивает лапой. true — занят мячиком (куда идти —
## _ball_want), false — гуляет как обычно.
func _ball_tick(delta: float) -> bool:
	if _bat_t > 0.0:
		# Замах: стоит, лапа поднята; на исходе — удар.
		_bat_t -= delta
		if _bat_t <= 0.0:
			_bat()
		_ball_want = 0.0
		return true
	_ball_look_t -= delta
	if _ball_look_t <= 0.0:
		_ball_look_t = BALL_LOOK
		var seen: ToyBall = _find_ball()
		if seen != _ball:
			_ball_walk_t = 0.0
		_ball = seen
	if _ball == null or not is_instance_valid(_ball) or _ball.is_queued_for_deletion() or not _ball_ok(_ball):
		_ball = null
		return false
	var to: Vector2 = _ball.global_position - global_position
	if absf(to.x) > 2.0:
		facing = 1 if to.x > 0.0 else -1
	_ball_want = 0.0
	if _in_paw(to, 0.0):
		_ball_walk_t = 0.0
		if _bat_cd <= 0.0:
			_bat_t = Balance.GIANT_BALL_WINDUP
	elif absf(to.x) > Balance.GIANT_PAW_REACH * 0.5:
		_ball_want = signf(to.x) * Balance.GIANT_BALL_SPEED
		_ball_walk_t += delta
		if _ball_walk_t > BALL_WALK_MAX:
			# Идёт, а дойти не может (яма, уступ): бросает.
			_ball = null
			_ball_walk_t = 0.0
			_ball_rest = maxf(_ball_rest, Balance.GIANT_BALL_GIVE_UP)
			return false
	return true


## Ближайший мячик, с которым Мур станет играть, или null. Наигрался или играть не с кем
## (героя рядом нет) — null.
func _find_ball() -> ToyBall:
	if _ball_rest > 0.0 or ToyBall.live <= 0:
		return null
	var best: ToyBall = null
	var best_d: float = INF
	for n in get_tree().get_nodes_in_group(ToyBall.GROUP):
		var b: ToyBall = n as ToyBall
		if b == null or b.net_puppet or b.is_queued_for_deletion() or not _ball_ok(b):
			continue
		var d: float = b.global_position.distance_to(global_position)
		if d < best_d:
			best_d = d
			best = b
	if best == null or best.playmate(global_position, Balance.GIANT_BALL_PASS) == null:
		return null
	return best


## Годится ли мячик Муру: на виду, не дальше прогулки от дома, не в воде и не в постройке
## (нажимная плитка, ворота). Лежащий — только на его полу: на уступ над головой и в яму Мур
## за ним не полезет. Летящий — любой: Мур провожает его взглядом и ждёт, где упадёт.
func _ball_ok(b: ToyBall) -> bool:
	var to: Vector2 = b.global_position - global_position
	if to.length() > Balance.GIANT_BALL_SEE:
		return false
	if absf(b.global_position.x - home.x) > Balance.GIANT_WANDER + Balance.GIANT_PAW_REACH:
		return false
	if b.afloat or b.in_scheme():
		return false
	return not b.resting() or _paw_height(to.y)


## По росту ли мячик: от «чуть выше головы» до пола под лапами.
func _paw_height(dy: float) -> bool:
	return dy > -size.y * 0.5 - 14.0 and dy < size.y * 0.5 + 4.0


## Достаёт ли лапа до мячика (to — от Мура до мячика), с запасом slack px.
func _in_paw(to: Vector2, slack: float) -> bool:
	return absf(to.x) <= Balance.GIANT_PAW_REACH + slack and _paw_height(to.y)


## Удар лапой: мячик летит навесом к ближайшему герою. За время замаха мячик укатился или
## его забрали — промах.
func _bat() -> void:
	_bat_cd = Balance.GIANT_BALL_GAP
	var b: ToyBall = _ball
	if b == null or not is_instance_valid(b) or b.is_queued_for_deletion() or b.in_scheme():
		return
	if not _in_paw(b.global_position - global_position, 10.0):
		return
	var hero: Node2D = b.playmate(global_position, Balance.GIANT_BALL_PASS)
	if hero == null:
		return
	var dx: float = hero.global_position.x - b.global_position.x
	if absf(dx) < 24.0:
		dx = float(facing) * 48.0   # герой вплотную: отбивает перед собой
	facing = 1 if dx > 0.0 else -1
	var v: Vector2 = ToyBall.lob(dx, Balance.GIANT_BALL_UP)
	v.x = signf(dx) * clampf(absf(v.x), 80.0, 330.0)
	b.bat(self, v)
	bats += 1
	_sound("hit", -6.0, 0.6)
	var now: float = Game.game_time
	_bat_run = _bat_run + 1 if now - _bat_last <= Balance.GIANT_BALL_RALLY and now >= _bat_last else 1
	_bat_last = now
	if _bat_run % Balance.GIANT_BALL_HAPPY == 0:
		_hearts_t = 1.2
		_sound("cat_meow", -8.0, 0.6)
	if _bat_run >= Balance.GIANT_BALL_TIRED:
		# Наигрался: какое-то время на мячик не смотрит.
		_bat_run = 0
		_ball = null
		_ball_rest = Balance.GIANT_BALL_REST
	_tell_ball(hero)


## Герою, которому Мур отдал пас, — одна строка, что это игра: раз в смену, не на каждый удар.
func _tell_ball(hero: Node2D) -> void:
	if hero == null or not hero.has_method("tell"):
		return
	var key: int = hero.get_instance_id()
	var since: float = Game.game_time - float(_ball_told.get(key, -1.0e9))
	if since >= 0.0 and since < BALL_TELL_GAP:
		return
	if _ball_told.size() > 64:
		_ball_told.clear()
	_ball_told[key] = Game.game_time
	hero.tell("Большой Мур отбил мячик лапой: он играет с тобой в пас!", Color(1.0, 0.86, 0.5))


func _calm(fed: bool) -> void:
	state = St.HOME
	anger = 0.0
	offender = null
	_told_smash = false
	_far_t = 0.0
	_paw_t = 0.0
	if fed:
		_hearts_t = 1.2


## Удар героя (взмах, импульс): обида. Убить Большого Мура нельзя.
func take_damage(_amount: float, from: Vector2, by: Node2D = null) -> void:
	if net_puppet:
		return
	provoke(by if by != null else CatMob.nearest_hero(from, 300.0))


func provoke(by: Node2D) -> void:
	if by == null or not is_instance_valid(by):
		return
	hurt_t = 0.25
	var first: bool = state != St.ANGRY
	anger = minf(Balance.GIANT_ANGER_MAX, (Balance.GIANT_ANGER if first else anger + 10.0))
	offender = by
	state = St.ANGRY
	_far_t = 0.0
	if first:
		_hiss_t = 1.6
		_sound("cat_meow", 0.0, 0.55)
		if by.has_method("tell"):
			by.tell(Tr.pack("ШШШ! %s обиделся! Убегай — или угости его фруктом (E с вишней, яблоком, кокосом).", [Tr.word(NAME)]),
					Color(1.0, 0.6, 0.5))


## E у Мура (хост и одиночная): погладить, угостить. Строка — что сказать герою (Tr.pack).
func pet(by: Node2D) -> String:
	if by == null or not is_instance_valid(by):
		return ""
	if state == St.ANGRY:
		var inv: Inventory = by.get("inv")
		var sel: ItemStack = inv.selected_stack() if inv != null else null
		if sel != null and not sel.is_empty() and FOODS.has(sel.id):
			inv.remove_id(sel.id, 1)
			_calm(true)
			_sound("cat_meow", -4.0, 0.7)
			return Tr.pack("Ням-ням! %s простил тебя. Мур-р-р!", [Tr.word(NAME)])
		return Tr.pack("%s сердится! Угости его: возьми в руку вишню, яблоко или кокос и нажми E.", [Tr.word(NAME)])
	_hearts_t = 1.2
	_sound("cat_meow", -8.0, 0.6)
	DailyTask.note("mur")   # задание дня «найди Большого Мура и погладь его» (ADR-023, § 7)
	var key: int = by.get_instance_id()
	var last: float = float(_pet_at.get(key, -1.0e9))
	if Game.game_time - last < Balance.GIANT_PET_CD:
		return Tr.pack("Мур-р… %s уже доволен. Приходи попозже!", [Tr.word(NAME)])
	_pet_at[key] = Game.game_time
	var was: float = float(by.get("hp"))
	var top: float = float(by.call("max_hp")) if by.has_method("max_hp") else Player.MAX_HP
	by.set("hp", minf(top, was + Balance.GIANT_PET_HEAL))
	if state == St.NAP:
		return Tr.pack("Мур-р-р… %s мурлычет во сне. +%d здоровья", [Tr.word(NAME), int(Balance.GIANT_PET_HEAL)])
	return Tr.pack("Мур-р-р! %s доволен. +%d здоровья", [Tr.word(NAME), int(Balance.GIANT_PET_HEAL)])


func _update_flags() -> void:
	flags = 0
	if state == St.ANGRY:
		flags |= F_ANGRY
	if state == St.NAP:
		flags |= F_SLEEP
	if _paw_t > 0.0 or _smash_t > 0.0 or _bat_t > 0.0:
		flags |= F_WINDUP
	if hurt_t > 0.0:
		flags |= F_HURT
	if _hearts_t > 0.6:
		flags |= F_HEARTS
	if _hiss_t > 0.0:
		flags |= F_HISS


func _puppet_tick(delta: float) -> void:
	super._puppet_tick(delta)
	var was_angry: bool = state == St.ANGRY
	state = St.ANGRY if (flags & F_ANGRY) != 0 else (St.NAP if (flags & F_SLEEP) != 0 else St.WANDER)
	var hiss_now: bool = (flags & F_HISS) != 0
	if (state == St.ANGRY and not was_angry) or (hiss_now and not _hiss_seen):
		_hiss_t = 1.6
	_hiss_seen = hiss_now
	_hiss_t = maxf(0.0, _hiss_t - delta)
	_paw_t = 0.3 if (flags & F_WINDUP) != 0 else 0.0


# ------------------------------------------------------------------ РИСУНОК

const RED: Color = Color("#E83A3A")
const OUT: Color = Color("#2A1E24")


func _draw() -> void:
	if not PixelCanvas.can_draw():
		return
	var move: float = clampf(absf(vel.x) / 60.0, 0.0, 1.0)
	if net_puppet:
		move = 0.0 if state == St.NAP else 0.5
	var lay: Dictionary = Avatar.layout(look, facing, walk_anim, breath * (0.4 if state == St.NAP else 1.0),
			move, false, _paw_t > 0.0 or _smash_t > 0.0 or _bat_t > 0.0)
	var st: Dictionary = {"breath": breath, "outfit": BiomeStyle.outfit(World.biome)}   # и Мур в ушанке
	if hurt_t > 0.0:
		st["flash"] = 1.0
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(SCALE, SCALE))
	Avatar.draw(self, lay, look, st)
	var coat: Color = Avatar.cat_coat(look)["base"]
	for key in ["eye_b", "eye_f"]:
		var e: Rect2 = lay.get(key, Rect2())
		if e.size == Vector2.ZERO:
			continue
		if state == St.NAP:
			# Спит: глазки закрыты — шерсть и тёмная чёрточка.
			draw_rect(e, coat)
			draw_rect(Rect2(e.position.x, e.end.y - 2.0, e.size.x, 1.0), OUT)
		elif state == St.ANGRY:
			draw_rect(e, RED)
			draw_rect(Rect2(e.position.x, e.position.y, e.size.x, 1.0), OUT)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var font: Font = ThemeDB.fallback_font
	var top: float = -38.0
	if show_name:
		var shown: String = tr(NAME)
		var w: float = font.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x
		draw_rect(Rect2(-w * 0.5 - 2.0, top - 7.0, w + 4.0, 9.0), Color(0.13, 0.10, 0.13, 0.75))
		draw_string(font, Vector2(-w * 0.5, top), shown, HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color(1.0, 0.95, 0.8))
		top -= 11.0
	if state == St.NAP:
		var zt: float = fmod(breath, 2.0)
		draw_string(font, Vector2(14.0, top + 4.0 - zt * 6.0).round(), "z", HORIZONTAL_ALIGNMENT_LEFT, -1, 8,
				Color(0.85, 0.9, 1.0, 1.0 - zt * 0.4))
		draw_string(font, Vector2(19.0, top - 4.0 - zt * 6.0).round(), "Z", HORIZONTAL_ALIGNMENT_LEFT, -1, 10,
				Color(0.85, 0.9, 1.0, 1.0 - zt * 0.5))
	# Трещины в стене после удара (сталь и руда — с двух ударов).
	for c in _cracks:
		var o: Vector2 = World.cell_to_world(c) - global_position - Vector2(8.0, 8.0)
		var crack: Color = Color(0.1, 0.07, 0.09, 0.85)
		for p in [Vector2(7, 1), Vector2(8, 3), Vector2(6, 5), Vector2(7, 7), Vector2(9, 9), Vector2(8, 11),
				Vector2(10, 13), Vector2(4, 8), Vector2(3, 9), Vector2(12, 6), Vector2(13, 5)]:
			draw_rect(Rect2(o + (p as Vector2), Vector2(1.0, 1.0)), crack)
	if _bam_t > 0.0:
		var bs: String = tr("БАМ!")
		var bw: float = font.get_string_size(bs, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		var bx: float = float(facing) * 22.0 - bw * 0.5
		draw_rect(Rect2(bx - 3.0, -22.0, bw + 6.0, 13.0), Color(1.0, 0.92, 0.55))
		draw_string(font, Vector2(bx, -12.0), bs, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#7A2418"))
	if _hiss_t > 0.0:
		var hs: String = tr("ШШШ!")
		var hw: float = font.get_string_size(hs, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
		draw_rect(Rect2(-hw * 0.5 - 3.0, top - 10.0, hw + 6.0, 12.0), Color(1.0, 0.97, 0.9))
		draw_string(font, Vector2(-hw * 0.5, top), hs, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, RED)
	elif state == St.ANGRY and int(breath * 3.0) % 2 == 0:
		draw_string(font, Vector2(-3.0, top), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, RED)
	if _hearts_t > 0.0:
		var k: float = 1.2 - _hearts_t
		for i in 3:
			var hp0: Vector2 = Vector2(-12.0 + float(i) * 10.0, -30.0 - k * 22.0 - float(i % 2) * 4.0).round()
			_heart(hp0)
