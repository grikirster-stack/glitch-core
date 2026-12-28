class_name GiantWorm
extends CatMob
## Большой червь — подземный житель Мурры (хотелка детей). Длинный, из 9 колечек,
## розово-лиловый, со светящимися пятнышками (их видно в тёмной пещере), голова с
## усиками и большим ртом. Появляется, когда герой спустился глубже WORM_DEPTH клеток.
##
## Минусы для героя: роет мягкую породу (глина, песок, лишайник, брёвна) — может
## прорыть путь в землянку; кусает с замахом (WORM_BITE); крепкий (WORM_HP — 8 взмахов,
## на охоту толпой — крепче: WORM_PARTY_HP за каждого ещё одного героя рядом).
## Плюсы: медленный — от него легко уйти; слепой — идёт на шум (копка, бег), тихого
## героя слышит только вблизи; боится света (фонарь, лампа, луч) — уползает; камень и руду
## не прогрызает — каменная стена его останавливает; после себя оставляет готовые
## тоннели. Каждый удар отгоняет его на WORM_RECOIL, но каждый WORM_SNAP_HITS-й злит:
## червь огрызается — сразу замах укуса, пора отскочить. Побеждённый уползает в глубину и
## оставляет рудный клубок (уголь, медь, железо, иногда кристалл), а герою — рыбки.
##
## Считает хост: голова движется, тело — колечки по следу головы (и у клиента: строка
## сети — только голова, Msg.MOBS вид WORM).
##
## Приручение (docs/worms.md): червь чует лакомство в лапе героя (WormPets.is_bait, ближе
## PET_SMELL) — подползает и ждёт, не кусает. E рядом — угостить: сердечко, за любимое
## лакомство края — два. Три сердечка — уползает жить в свободную нору героя
## (WormBurrow.adopt), если навык «Мастер червей» разрешает ещё одного. Удар или свет
## отнимают сердечко; не угостили за PET_SNIFF с — обижается и снова кусает. Сердечки
## клиенту идут двумя флагами строки: F_HEARTS — единица, F_SLEEP — двойка.
##
## Набег (WormRaids, ночью): дикий червь вылезает у ящика червя и жуёт (St.RAID,
## raider()); не охотится и не кусает. Удар, свет или угощение — уползает ни с чем;
## дожевал — съедает половину груза и опрокидывает ящик. Клиенту «жуёт» — флаги
## F_WINDUP и F_ANGRY сразу.
##
## В каждом биоме червь свой (BiomeStyle.WORMS): Ледяной в Снегу (сосульки на колечках),
## Грибной в Грибном лесу (грибочки), Каменный в Горах (грызёт и камень), Огненный в
## Адском краю (плавает в лаве), Песчаный в Дюнах (ныряет в песчаник), Трубный в Городе.

## RAID — набег: вылез у ящика червя и жуёт (WormRaids, ночью). Только дописывать в конец.
enum St { WANDER, HUNT, BITE, RECOIL, SINK, EAT, RAID }

const BODY: Color = Color("#C9779E")
const BODY_D: Color = Color("#8E4A72")
const BELLY: Color = Color("#E8A7C2")
const OUT: Color = Color("#2A1E24")
const SPOT: Color = Color("#7FE6D2")
const MOUTH: Color = Color("#3A1E2E")
const TOOTH: Color = Color("#FFF6E8")
## Шаг между колечками по следу головы, px.
const SEG_GAP: float = 8.0
## Куда смотрит голова, px: эту клетку червь проверяет и грызёт.
const AHEAD: float = 9.0
## Путь к герою: пересчёт, с; окно поиска вокруг головы, клеток; предел клеток поиска.
const ROUTE_EVERY: float = 0.75
const ROUTE_SPAN: Vector2i = Vector2i(40, 28)
const ROUTE_MAX: int = 6000
const ROUTE_DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]
## Ближе — кусает, px.
const BITE_REACH: float = 18.0
## Испугался света — столько ищет к герою дорогу в обход, с.
const SHY_TIME: float = 12.0

var state: int = St.WANDER
## Червь биома (BiomeStyle.worm): имя, цвета, украшение, что грызёт сверх мягкой породы.
var style: Dictionary = BiomeStyle.WORMS["meadow"]
var alive: bool = true
var hp: float = Balance.WORM_HP
var dir: Vector2 = Vector2.LEFT
var target_pos: Vector2 = Vector2.INF
var _heard_t: float = 0.0
var _t: float = 0.0
var _dig_t: float = 0.0
var _bite_cd: float = 0.0
var _wander_t: float = 0.0
var _light_said: bool = false
## Удары, которые он вытерпел: каждый WORM_SNAP_HITS-й — огрызается.
var _hits_taken: int = 0
## Колечки сжаты после удара (WORM_HIT_SHIELD): пока > 0, взмах не проходит.
var _shield_t: float = 0.0
## След головы (новые — в конце) — по нему лежат колечки.
var _path: PackedVector2Array = PackedVector2Array()
var _glow: Node2D = null
## Путь к герою клетками (_follow_route) и когда его пересчитать.
var _route: Array[Vector2i] = []
var _route_t: float = 0.0
var _route_goal: Vector2i = Vector2i(-1, -1)
## Обход света (SHY_TIME): сколько ещё ищет и в каких клетках светло — память, light_at дорогой.
var _shy_t: float = 0.0
var _lit: Dictionary = {}
## Куда отползает (RECOIL): от того, кто ударил, или в тёмную сторону от света.
var _flee: Vector2 = Vector2.LEFT
## Сколько зажат без единой свободной клетки вокруг, с.
var _stuck_t: float = 0.0
## Приручение: сердечки (0…PET_HEARTS), кто угощал последним.
var hearts: int = 0
var _friend: Node2D = null
## Не кусает: жуёт, сыт или чует лакомство, с.
var _calm_t: float = 0.0
var _eat_t: float = 0.0
## Сколько уже ждёт угощения; обиделся — столько не верит лакомству.
var _sniff_t: float = 0.0
var _tease_t: float = 0.0
var _heart_cd: float = 0.0
var _smell_said: bool = false
## Набег: ящик, который жуёт дикий червь, и сколько ему осталось, с.
var _raid_box: RequestBox = null
var _raid_t: float = 0.0
var _raid_check_t: float = 0.0
## Куда тянется тело при появлении: у набега — вниз, он вылез из-под земли.
var _tail: Vector2 = Vector2.RIGHT


static func create(at: Vector2, seed: int) -> GiantWorm:
	var w: GiantWorm = GiantWorm.new()
	w.kind = CatMob.Kind.WORM
	w.style = BiomeStyle.worm(World.biome)
	w.size = Vector2(16.0, 16.0)
	w.position = at
	w.rng.seed = seed
	w._init_id()
	return w


## Дикий червь набега (WormRaids, ночью): вылез у ящика червя box и жуёт PET_RAID_TIME с.
## Не охотится и не кусает. Свет, удар или угощение — уползает ни с чем; дожевал —
## съедает половину груза и опрокидывает ящик (WormPets.raid_eat).
static func raider(box: RequestBox, seed: int) -> GiantWorm:
	var side: Vector2i = Vector2i(0, 1)
	for o in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1)]:
		var c: Vector2i = box.cell + o
		if not World.is_solid_cell(c) and not World.machines.has(c):
			side = o
			break
	var w: GiantWorm = GiantWorm.create(box.global_position + Vector2(side) * 13.0, seed)
	w.state = St.RAID
	w.dir = -Vector2(side)
	w._tail = Vector2.DOWN if side.y == 0 else Vector2(side)
	w._raid_box = box
	w._raid_t = Balance.PET_RAID_TIME
	return w


func _ready() -> void:
	add_to_group("worm")
	add_to_group("cat_mob")
	z_index = 4
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_net_target = global_position
	for k in Balance.WORM_SEGMENTS * 3:
		_path.append(global_position + _tail * float(k) * 2.7)
	_path.reverse()
	_glow = Node2D.new()
	_glow.name = "Spots"
	_glow.draw.connect(_draw_spots)
	add_child(_glow)


func _physics_process(delta: float) -> void:
	_t += delta
	if _glow.material == null:
		var em: Node = get_tree().get_first_node_in_group("emission")
		if em != null:
			_glow.material = em.get("glow_material")
	if net_puppet:
		var before: Vector2 = global_position
		_puppet_tick(delta)
		_remember()
		# Голова марионетки смотрит, куда ползёт (рот и усики), а не всегда влево.
		var moved: Vector2 = global_position - before
		if moved.length() > 0.2:
			dir = moved.normalized()
		var was: int = state
		var chewing: bool = (flags & F_WINDUP) != 0 and (flags & F_ANGRY) != 0
		state = St.SINK if (flags & F_FREED) != 0 else (St.EAT if chewing else (
				St.BITE if (flags & F_WINDUP) != 0 else St.HUNT))
		hearts = (1 if (flags & F_HEARTS) != 0 else 0) + (2 if (flags & F_SLEEP) != 0 else 0)
		if state != was and (state == St.SINK or state == St.BITE):
			_t = 0.0   # уползает в глубину — колечки сжимаются с начала, как у хоста
		_glow.queue_redraw()
		return
	hurt_t = maxf(0.0, hurt_t - delta)
	_bite_cd = maxf(0.0, _bite_cd - delta)
	_heard_t = maxf(0.0, _heard_t - delta)
	_shield_t = maxf(0.0, _shield_t - delta)
	_calm_t = maxf(0.0, _calm_t - delta)
	_tease_t = maxf(0.0, _tease_t - delta)
	_heart_cd = maxf(0.0, _heart_cd - delta)
	_shy_t = maxf(0.0, _shy_t - delta)
	match state:
		St.SINK:
			_t += delta
			if _t > 1.2:
				queue_free()
			_update_flags()
			queue_redraw()
			return
		St.BITE:
			_bite_tick(delta)
		St.EAT:
			_eat_tick(delta)
		St.RAID:
			_raid_tick(delta)
		St.RECOIL:
			_wander_t -= delta
			if _wander_t <= 0.0:
				state = St.WANDER
				_route_t = 0.0   # отполз — прежний путь начинается не отсюда
			# Отползает в одну сторону (_flee). Раньше полз «назад от головы»: голова
			# разворачивалась, «назад» менялось каждый кадр — червь стоял на месте и трясся.
			_crawl(delta, _flee, Balance.WORM_SPEED)
		_:
			_think(delta)
	_update_flags()
	queue_redraw()
	_glow.queue_redraw()


## Слушает и решает, куда ползти: на шум героя, иначе — гуляет.
func _think(delta: float) -> void:
	var hero: Node2D = _hear()
	var treat: Node2D = _smell()
	if treat != null:
		# Чует лакомство: подползает и ждёт угощения, не кусает — но недолго.
		hero = treat
		_calm_t = maxf(_calm_t, 0.5)
		_sniff_t += delta
		if not _smell_said and treat.has_method("tell"):
			_smell_said = true
			WormPets.introduce(treat)
			treat.tell(Tr.pack("%s принюхивается к лакомству! Подойди и нажми E — угости.", [worm_word()]),
					Color(1.0, 0.85, 0.9))
		if _sniff_t > Balance.PET_SNIFF:
			_sniff_t = 0.0
			_tease_t = Balance.PET_TEASE
			_calm_t = 0.0
			_smell_said = false
			if treat.has_method("tell"):
				treat.tell(Tr.pack("%s не дождался угощения и сердится!", [worm_word()]), Color(1.0, 0.6, 0.5))
	else:
		_sniff_t = maxf(0.0, _sniff_t - delta)
	if hero != null:
		target_pos = hero.global_position
		_heard_t = 4.0
		state = St.HUNT
	elif _heard_t <= 0.0:
		state = St.WANDER
		target_pos = Vector2.INF
	# Свет — уползает (и говорит об этом один раз). К герою в свету не тянется и из темноты: с края
	# круга он кусал котика, который уже стоит под фонарём, — и плашка «чем спастись» молчала (#1516).
	var close: bool = treat == null and hero != null and hero.global_position.distance_to(global_position) < BITE_REACH
	if scary_light(World.world_to_cell(global_position), style) > Balance.WORM_LIGHT_FEAR \
			or (close and scary_light(World.world_to_cell(hero.global_position), style) > Balance.WORM_LIGHT_FEAR):
		if not _light_said and hero != null and hero.has_method("tell"):
			_light_said = true
			hero.tell(Tr.pack("%s щурится от света и уползает! Фонари его отпугивают.", [worm_word()]), Color(0.85, 0.95, 1.0))
			WormPets.introduce(hero)   # опасность позади — самое время узнать, что с ним можно дружить
		if hearts > 0 and _heart_cd <= 0.0:
			hearts -= 1   # свет пугает и почти ручного: сердечко пропало
			_heart_cd = Balance.PET_HEART_LOSS_CD
		_flee = _dark_side()
		state = St.RECOIL
		_wander_t = 1.0
		# Раньше отползал и лез в тот же свет по той же короткой дороге — туда-сюда, пока герой
		# рядом. Теперь ищет дорогу по темноте.
		_shy_t = SHY_TIME
		_lit.clear()
		return
	if state == St.HUNT and target_pos.is_finite():
		var to: Vector2 = target_pos - global_position
		if _calm_t > 0.0:
			if to.length() < 30.0:
				return   # спокоен и уже рядом: ждёт угощения
		elif hero != null and to.length() < BITE_REACH and _bite_cd <= 0.0:
			state = St.BITE
			_t = 0.0
			_sound("power", -6.0, 0.4)
			return
		if to.length() < 12.0:
			# Уже вплотную: ждёт следующего укуса. Иначе проскакивал цель на шаг и каждый
			# кадр разворачивался — трясся прямо на герое.
			if to.length() > 1.0:
				_turn_to(to.normalized(), delta)
			return
		if not _follow_route(target_pos, delta, Balance.WORM_SPEED):
			_crawl(delta, to.normalized(), Balance.WORM_SPEED, true)
	else:
		_wander_t -= delta
		if _wander_t <= 0.0:
			_wander_t = rng.randf_range(2.0, 4.0)
			dir = Vector2.from_angle(rng.randf() * TAU)
		_crawl(delta, dir, Balance.WORM_WANDER_SPEED)


## Ползёт к цели по пути через проходимые клетки (поиск в ширину раз в ROUTE_EVERY с
## или когда цель сменила клетку), а не напрямую: в извилистом пласте глины или в
## пещере червь, ползущий напрямик, упирался в камень и замирал (#418). Клетка за
## клеткой — к центру следующей, мягкую грызёт. Пути нет — false (ползёт напрямую и
## упрётся в стену, как раньше: герой услышит, откуда шуршит).
func _follow_route(goal_pos: Vector2, delta: float, speed: float) -> bool:
	var goal: Vector2i = World.world_to_cell(goal_pos)
	_route_t -= delta
	if _route_t <= 0.0 or goal != _route_goal:
		_route_t = ROUTE_EVERY
		_route_goal = goal
		_route = _find_route(World.world_to_cell(global_position), goal)
	if _route.is_empty():
		return false
	var nxt: Vector2i = _route[0]
	var to: Vector2 = World.cell_to_world(nxt) - global_position
	if to.length() < 2.0:
		_route.remove_at(0)
		return true
	# Разворот — сразу (_turn_to). Плавный поворот ровно назад в прямом тоннеле не начинался: червь полз к
	# герою задом наперёд, а от света отползал «назад от головы» — то есть вперёд, в самый свет.
	_turn_to(to.normalized(), delta)
	if World.is_solid_cell(nxt):
		if not _passable(nxt):
			_route.clear()   # кто-то поставил камень на пути — пересчитать
			_route_t = 0.0
			return false
		_dig_t += delta
		if _dig_t < Balance.WORM_DIG_TIME:
			return true
		_dig_t = 0.0
		World.set_tile(nxt.x, nxt.y, IDs.T.AIR)
	global_position += to.normalized() * minf(speed * delta, to.length())
	_remember()
	return true


## Путь клетками от from до to (без from) по проходимым червю клеткам, 8 соседей, в
## окне ROUTE_SPAN вокруг from; пустой — пути нет или уже на месте. Недавно испугался света
## (_shy_t) — сначала путь по темноте, и только если его нет — через свет.
func _find_route(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if from == to:
		return out
	var shy: bool = _shy_t > 0.0
	var prev: Dictionary = {from: from}
	var q: Array[Vector2i] = [from]
	# Шаги через свет, отложенные на потом: клетка и откуда в неё, парами.
	var later: Array[Vector2i] = []
	var head: int = 0
	while head < ROUTE_MAX and not prev.has(to):
		if head >= q.size():
			if later.is_empty():
				break
			shy = false
			for k in range(0, later.size(), 2):
				if not prev.has(later[k]):
					prev[later[k]] = later[k + 1]
					q.append(later[k])
			later.clear()
			continue
		var c: Vector2i = q[head]
		head += 1
		for o in ROUTE_DIRS:
			var n: Vector2i = c + o
			if prev.has(n) or absi(n.x - from.x) > ROUTE_SPAN.x or absi(n.y - from.y) > ROUTE_SPAN.y:
				continue
			if n != to and not _passable(n):
				continue
			if shy and lit_step(c, n, style, _lit):
				later.append(n)
				later.append(c)
				continue
			prev[n] = c
			if n == to:
				break
			q.append(n)
	if not prev.has(to):
		return out
	var c2: Vector2i = to
	while c2 != from:
		out.append(c2)
		c2 = prev[c2]
	out.reverse()
	return out


## Кого слышит: ближайшего героя ближе WORM_HEAR_NEAR или шумного ближе WORM_HEAR_FAR.
func _hear() -> Node2D:
	var best: Node2D = null
	var best_d: float = INF
	var heroes: Array = Game.players if not Game.players.is_empty() else [Game.local_player]
	for h in heroes:
		if h == null or not is_instance_valid(h) or bool(h.get("dead")):
			continue
		if h.has_method("net_targetable") and not h.net_targetable():
			continue
		if h.has_method("unseen") and h.unseen():   # мышку (ADR-029) червь не слышит
			continue
		var d: float = (h as Node2D).global_position.distance_to(global_position)
		var loud: bool = float(h.get("noise")) >= Balance.WORM_HEAR_NOISE
		if (d < Balance.WORM_HEAR_NEAR or (loud and d < Balance.WORM_HEAR_FAR)) and d < best_d:
			best_d = d
			best = h
	return best


## Герой с лакомством в лапе ближе PET_SMELL (null — никого, или червь обижен и не верит).
func _smell() -> Node2D:
	if _tease_t > 0.0:
		return null
	var best: Node2D = null
	var best_d: float = Balance.PET_SMELL
	var heroes: Array = Game.players if not Game.players.is_empty() else [Game.local_player]
	for h in heroes:
		if h == null or not is_instance_valid(h) or bool(h.get("dead")):
			continue
		var inv = h.get("inv")
		if inv == null:
			continue
		var sel: ItemStack = inv.selected_stack()
		if sel == null or sel.is_empty() or not WormPets.is_bait(sel.id, style):
			continue
		var d: float = (h as Node2D).global_position.distance_to(global_position)
		if d < best_d:
			best_d = d
			best = h
	return best


## «2 червя», «5 червей».
static func _worms_word(n: int) -> String:
	return Tr.plural(n, ["червь", "червя", "червей"])


## E у червя с лакомством в лапе (хост и одиночная): угостить. Строка — что сказать герою (Tr.pack).
## Любимое лакомство червя края — сразу два сердечка. Последнее угощение не тратится,
## пока у героя нет свободной норы или места для ещё одного червя.
func feed(by: Node2D) -> String:
	if by == null or not is_instance_valid(by) or not alive or state == St.SINK:
		return ""
	var inv = by.get("inv")
	var sel: ItemStack = inv.selected_stack() if inv != null else null
	if sel == null or sel.is_empty() or not WormPets.is_bait(sel.id, style):
		return Tr.pack("%s любит вкусненькое: возьми в лапу %s — и E.", [worm_word(), Tr.word(WormPets.TREATS_TEXT)])
	if state == St.EAT:
		return Tr.pack("%s ещё жуёт. Подожди!", [worm_word()])
	if state == St.RAID:
		# Набег: угощение вместо груза — и червь уползает довольный.
		inv.remove_id(sel.id, 1)
		_raid_leave()
		_sound("pickup", -6.0, 0.6)
		return Tr.pack("%s взял угощение вместо груза и уполз довольный. Ящик цел!", [worm_word()])
	WormPets.introduce(by)
	var have: int = WormPets.owned(by)
	var top: int = WormPets.limit(by)
	if have >= top:
		if top >= int(Balance.PET_LIMITS[Balance.PET_LIMITS.size() - 1]):
			return Tr.pack("У тебя уже %d %s — больше не бывает.", [have, _worms_word(have)])
		if top <= 1:
			return Tr.pack("У тебя уже есть ручной червь — %s. Второго разрешит навык «Мастер червей».",
					[WormPets.home_of(by).worm_word()])
		return Tr.pack("У тебя уже %d %s. Ещё одного разрешит следующий уровень «Мастера червей».", [have, _worms_word(have)])
	var gain: int = 2 if sel.id == WormPets.favorite(style) else 1
	if hearts + gain >= Balance.PET_HEARTS:
		if WormPets.world_full():
			return "В этом мире уже слишком много ручных червей."   # i18n: таблица — ключ, переводит показ (_notify)
		if WormPets.free_burrow(by) == null:
			return Tr.pack("%s почти твой друг, но ему негде жить! Сделай нору, поставь её — и угости ещё раз.", [worm_word()])
	inv.remove_id(sel.id, 1)
	hearts = mini(hearts + gain, Balance.PET_HEARTS)
	_friend = by
	state = St.EAT
	_eat_t = Balance.PET_EAT_TIME
	_calm_t = Balance.PET_EAT_TIME + Balance.PET_CALM_TIME
	_sniff_t = 0.0
	_sound("pickup", -6.0, 0.6)
	var yum: String = Tr.word("Ням-ням! Любимое лакомство — сразу два сердечка! ") if gain > 1 else Tr.word("Ням! ")
	if hearts >= Balance.PET_HEARTS:
		return Tr.pack("%sТри сердечка — %s теперь твой друг!", [yum, worm_word()])
	return Tr.pack("%sСердечко %d из %d. Угости ещё!", [yum, hearts, Balance.PET_HEARTS])


## Жуёт угощение. Дожевал третье — уползает жить в нору героя.
func _eat_tick(delta: float) -> void:
	_eat_t -= delta
	if _eat_t > 0.0:
		return
	state = St.WANDER
	if hearts < Balance.PET_HEARTS:
		return
	var home: WormBurrow = null
	if _friend != null and is_instance_valid(_friend):
		home = WormPets.free_burrow(_friend)
	if home == null:
		hearts = Balance.PET_HEARTS - 1   # нору сняли, пока жевал: ждёт новую
		return
	home.adopt(_friend, rng.randi())
	alive = false
	state = St.SINK
	_t = 0.0
	_sound("cat_meow", -8.0, 1.6)
	Game.worm_defeated()   # до рассвета новый дикий червь не придёт
	if _friend.has_method("tell"):
		_friend.tell(Tr.pack("%s уполз в твою нору. Теперь его зовут %s! %s",
				[worm_word(), home.worm_word(), home.setup_pack()]), Color(0.75, 1.0, 0.7))


## Набег: жуёт ящик червя. Ящик сняли или он опустел — уползает; у ящика появился
## свет, стена или сторож (WormPets.box_guard) — пугается; дожевал — ест и опрокидывает.
func _raid_tick(delta: float) -> void:
	var box: RequestBox = _raid_box
	if box == null or not is_instance_valid(box) or box.is_queued_for_deletion() or box.is_bare():
		_raid_leave()
		return
	_raid_check_t -= delta
	if _raid_check_t <= 0.0:
		_raid_check_t = 0.25
		var guard: String = WormPets.box_guard(box)
		if guard == "" and scary_light(World.world_to_cell(global_position), style) > Balance.WORM_LIGHT_FEAR:
			guard = "light"
		if guard != "":
			WormPets.tell_box_owner(box, WormPets.raid_saved_text(guard, worm_word()), Color(0.75, 1.0, 0.7))
			_raid_leave()
			return
	_raid_t -= delta
	if _raid_t > 0.0:
		return
	var burrow: WormBurrow = WormPets.burrow_of(box)
	var owner: Node2D = burrow.owner_hero() if burrow != null else null
	if owner == null:
		# Хозяин вышел из мира, пока дикий жевал: прогнать его некому — и есть он не станет.
		# Отсутствие ничего не стоит (ADR-018, § 3.3).
		_raid_leave()
		return
	var eaten: int = WormPets.raid_eat(box)
	_sound("break", -4.0, 0.7)
	if owner != null and owner.has_method("tell"):
		owner.tell(Tr.pack("%s съел из ящика червя %d шт. и опрокинул его! Поставь у ящика фонарь — света он боится.",
				[worm_word(), eaten]), Color(1.0, 0.6, 0.5))
	_raid_leave()


## Набег окончен: уползает в глубину (без клубка руды и без отдыха диким до рассвета).
func _raid_leave() -> void:
	_raid_box = null
	alive = false
	state = St.SINK
	_t = 0.0


func _bite_tick(delta: float) -> void:
	_t += delta
	if _t < Balance.WORM_BITE_WINDUP:
		return
	var hero: Node2D = CatMob.nearest_hero(global_position, 24.0)
	if hero != null:
		var knock: Vector2 = (hero.global_position - global_position).normalized() * Balance.WORM_BITE_KNOCK
		hero.damage(Balance.WORM_BITE, knock, "worm")
		_sound("hit", -4.0, 0.5)
	_bite_cd = Balance.WORM_BITE_GAP
	state = St.HUNT


## Ползёт в сторону want: по воздуху вдоль стен и сквозь мягкую породу (грызёт её
## WORM_DIG_TIME); камень, руду, постройки, воду и лаву обходит.
## press — ползёт к цели без пути (за стеной): назад не отступает, а упирается в стену
## мордой к цели. Иначе в тупике он шагал назад, снова вперёд — и трясся у стены.
func _crawl(delta: float, want: Vector2, speed: float, press: bool = false) -> void:
	if want == Vector2.ZERO:
		return
	var best: Vector2 = Vector2.ZERO
	var best_score: float = -INF
	for k in 8:
		var cand: Vector2 = want.rotated([0.0, 0.5, -0.5, 1.0, -1.0, 1.6, -1.6, PI][k])
		if press and cand.dot(want) < 0.05:
			continue
		var c: Vector2i = World.world_to_cell(global_position + cand * AHEAD)
		if not _passable(c):
			continue
		var score: float = cand.dot(want) + cand.dot(dir) * 0.3
		if score > best_score:
			best_score = score
			best = cand
	if best == Vector2.ZERO:
		_stuck(delta, want, press)
		return
	_stuck_t = 0.0
	if dir.dot(best) < -0.3:
		dir = best   # разворот — сразу, без «нулевого» направления посередине
	else:
		dir = dir.lerp(best, minf(1.0, delta * 6.0)).normalized()
	var ahead: Vector2i = World.world_to_cell(global_position + dir * AHEAD)
	var free: Vector2i = World.world_to_cell(global_position + best * AHEAD)
	if ahead != free and not _passable(ahead):
		# Плавный поворот смотрит в камень (голова у края клетки) — сразу в свободную
		# клетку: иначе червь замирал на углу пласта, грызя нерушимый камень (#418).
		dir = best
		ahead = free
	var tid: int = World.get_tile_v(ahead)
	if World.is_solid_cell(ahead):
		# Мягкая порода — грызём; потом проходим.
		_dig_t += delta
		if _dig_t < Balance.WORM_DIG_TIME:
			return
		_dig_t = 0.0
		if chews(tid) and not World.is_protected(ahead) and not World.machines.has(ahead):
			World.set_tile(ahead.x, ahead.y, IDs.T.AIR)
		else:
			return
	global_position += dir * speed * delta
	var w: float = float(World.W * World.TILE)
	global_position = global_position.clamp(Vector2(8.0, 8.0), Vector2(w - 8.0, float(World.H * World.TILE) - 24.0))
	_remember()


## Ползти некуда. Раньше голова разворачивалась каждый кадр — червь трясся на месте.
## Упёрся в стену на пути к цели — смотрит на цель и ждёт. Висит в пустоте (породу
## вокруг выкопали) — падает, пока не коснётся стены или пола. Зажат со всех сторон —
## раз в полсекунды пробует другую сторону.
func _stuck(delta: float, want: Vector2, press: bool) -> void:
	if press:
		_turn_to(want, delta)
		return
	var here: Vector2i = World.world_to_cell(global_position)
	var below: Vector2i = here + Vector2i(0, 1)
	if not World.is_solid_cell(here) and not World.is_solid_cell(below) and below.y < World.H - 2 \
			and World.get_tile_v(below) != IDs.T.WATER and World.get_tile_v(below) != IDs.T.LAVA:
		global_position.y += Balance.WORM_FALL_SPEED * delta
		dir = dir.lerp(Vector2.DOWN, minf(1.0, delta * 6.0)).normalized()
		_remember()
		return
	_stuck_t += delta
	if _stuck_t >= 0.5:
		_stuck_t = 0.0
		_wander_t = 0.0   # гуляющий выберет новую сторону
		dir = Vector2.from_angle(rng.randf() * TAU)


## Повернуть голову к want: плавно, а разворот назад — сразу (без нулевого вектора посередине).
func _turn_to(want: Vector2, delta: float) -> void:
	if dir.dot(want) < -0.3:
		dir = want
	else:
		dir = dir.lerp(want, minf(1.0, delta * 6.0)).normalized()


## Куда уползать от света: к самой тёмной стороне в четырёх клетках от головы; если
## светло везде — назад, откуда приполз (там было темно).
func _dark_side() -> Vector2:
	var here: Vector2i = World.world_to_cell(global_position)
	var back: Vector2 = -dir if dir != Vector2.ZERO else Vector2.LEFT
	var best: Vector2 = back
	var best_score: float = INF
	for o in ROUTE_DIRS:
		if not _passable(here + o):
			continue
		var side: Vector2 = Vector2(o).normalized()
		var score: float = scary_light(here + o * 4, style) - side.dot(back) * 0.1
		if score < best_score:
			best_score = score
			best = side
	return best


## Мягкая порода, которую червь прогрызает.
static func _soft(tid: int) -> bool:
	return DB.tile_diggable(tid) and DB.tile_hard(tid) <= Balance.WORM_DIG_MAX_HARD


## Что грызёт червь этого биома: мягкую породу и свои тайлы (Каменный — камень).
func chews(tid: int) -> bool:
	return _soft(tid) or (style.get("digs", []) as Array).has(tid)


## Имя червя биома: «Ледяной червь», «Каменный червь»…
func worm_name() -> String:
	return tr(String(style.get("name", "Большой червь")))   # i18n: таблица — имя червя края (BiomeStyle.WORMS)


## Ползёт к герою, кусает или отпрянул после удара (подсказка HUD, как спастись). Марионетка
## клиента свою прогулку от охоты отличает по флагу F_ANGRY: состояния «гуляет» у неё нет.
func hunting() -> bool:
	if not alive:
		return false
	if net_puppet and (flags & (F_ANGRY | F_WINDUP | F_HURT)) == 0:
		return false
	return state == St.HUNT or state == St.BITE or state == St.RECOIL


## То же словом для Tr.pack: имя переведёт тот, кому строку покажут.
func worm_word() -> String:
	return Tr.word(String(style.get("name", "Большой червь")))   # i18n: таблица — имя червя края (BiomeStyle.WORMS)


## Куда можно ползти: мягкая порода; или воздух рядом со стеной (вдоль стен, не по небу).
func _passable(c: Vector2i) -> bool:
	return GiantWorm.passable_for(c, style)


## Клетка проходима для червя биома st (и годится, чтобы он там появился): своя порода,
## или пустота пещеры у стены; вода — нет; лава — только Огненному, зато вся: он в ней
## плавает, а не ползёт вдоль берега.
static func passable_for(c: Vector2i, st: Dictionary) -> bool:
	if c.x < 1 or c.y < 1 or c.x >= World.W - 1 or c.y >= World.H - 1:
		return false
	var tid: int = World.get_tile_v(c)
	if tid == IDs.T.WATER or World.machines.has(c):
		return false
	if tid == IDs.T.LAVA:
		return bool(st.get("lava", false))
	if World.is_solid_cell(c):
		return (_soft(tid) or (st.get("digs", []) as Array).has(tid)) and not World.is_protected(c)
	for o in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(1, 1), Vector2i(-1, 1)]:
		if World.is_solid_cell(c + o):
			return true
	return false


## Шаг червя биома st из from в соседнюю клетку to задевает свет, которого он боится?
## Наискосок голова касается и боковых клеток. memory — что уже узнали: клетка → светло ли.
static func lit_step(from: Vector2i, to: Vector2i, st: Dictionary, memory: Dictionary) -> bool:
	if _lit_cell(to, st, memory):
		return true
	return from.x != to.x and from.y != to.y and (_lit_cell(Vector2i(to.x, from.y), st, memory)
			or _lit_cell(Vector2i(from.x, to.y), st, memory))


static func _lit_cell(c: Vector2i, st: Dictionary, memory: Dictionary) -> bool:
	if not memory.has(c):
		memory[c] = scary_light(c, st) > Balance.WORM_LIGHT_FEAR
	return memory[c]


## Свет, которого боится червь биома st (Balance.WORM_LIGHT_FEAR): фонари, лампы, лучи.
## Огненному червю свечение своей лавы — не свет: иначе в озере он всё время пятился
## от неё и до героя не доплывал.
static func scary_light(c: Vector2i, st: Dictionary) -> float:
	var light: float = World.light_at(c)
	if bool(st.get("lava", false)):
		light -= World.tile_light_near(c, IDs.T.LAVA)
	return light


func _remember() -> void:
	if _path.is_empty() or _path[_path.size() - 1].distance_to(global_position) >= 2.7:
		_path.append(global_position)
		var keep: int = Balance.WORM_SEGMENTS * 3 + 4
		if _path.size() > keep:
			_path = _path.slice(_path.size() - keep)


## Удар героя: колечки вздрагивают, червь пятится. Побеждённый уползает в глубину.
func take_damage(amount: float, from: Vector2, by: Node2D = null) -> void:
	if net_puppet or not alive or _shield_t > 0.0:
		return   # колечки ещё сжаты после прошлого удара
	if state == St.RAID:
		# Набег: одного удара хватит — червь бросает ящик и уползает.
		hurt_t = 0.25
		_sound("hit", -4.0, 0.6)
		var hero_r: Node2D = by if by != null else CatMob.nearest_hero(from, 300.0)
		if hero_r != null and is_instance_valid(hero_r) and hero_r.has_method("tell"):
			hero_r.tell("Дикий червь удирает! Ящик цел. Фонарь у ящика — и он не придёт.", Color(0.75, 1.0, 0.7))
		_raid_leave()
		return
	hp -= amount
	hurt_t = 0.25
	_shield_t = Balance.WORM_HIT_SHIELD
	# Ударили — обиделся: сердечко пропало, лакомству пока не верит.
	hearts = maxi(0, hearts - 1)
	_calm_t = 0.0
	_sniff_t = 0.0
	_flee = (global_position - from).normalized()
	if _flee == Vector2.ZERO:
		_flee = -dir if dir != Vector2.ZERO else Vector2.LEFT
	dir = _flee
	if hp > 0.0:
		_hits_taken += 1
		if state == St.BITE:
			return   # замах не сбить: укус всё равно будет — отскочи
		if _hits_taken % Balance.WORM_SNAP_HITS == 0:
			# Огрызается: не пятится, а сразу замахивается (виден всем: F_WINDUP).
			state = St.BITE
			_t = 0.0
			_sound("power", -6.0, 0.4)
			return
		state = St.RECOIL
		_wander_t = Balance.WORM_RECOIL
		return
	alive = false
	state = St.SINK
	_t = 0.0
	_sound("power", -4.0, 0.3)
	var hero: Node2D = by if by != null else CatMob.nearest_hero(from, 300.0)
	_drop_ore()
	Game.worm_defeated()
	if hero != null and is_instance_valid(hero):
		if hero.has_method("tell"):
			hero.tell(Tr.pack("%s уполз в глубину и оставил рудный клубок!", [worm_word()]), Color(0.95, 0.85, 1.0))
		Game.give_fish(hero, Balance.WORM_FISH, "", 0, "worm")
		WormPets.introduce(hero)


## Рудный клубок: уголь, медь, железо, иногда кристалл.
func _drop_ore() -> void:
	var loot: Array = [[IDs.I.COAL, 4], [IDs.I.COPPER_ORE, 4], [IDs.I.IRON_ORE, 3]]
	if rng.randf() < 0.5:
		loot.append([IDs.I.CRYSTAL, 2])
	var k: int = 0
	for l in loot:
		ItemEntity.drop(int(l[0]), int(l[1]), global_position + Vector2(float(k * 6 - 8), -4.0))
		k += 1


func _update_flags() -> void:
	flags = 0
	if state == St.BITE:
		flags |= F_WINDUP
	if state == St.HUNT:
		flags |= F_ANGRY
	if state == St.EAT or state == St.RAID:
		flags |= F_WINDUP | F_ANGRY   # жуёт: оба флага сразу (порознь — замах и охота)
	if hurt_t > 0.0:
		flags |= F_HURT
	if state == St.SINK:
		flags |= F_FREED
	# Сердечки приручения — двумя битами (у червя «сон» и «сердечки» иначе не заняты).
	if (hearts & 1) != 0:
		flags |= F_HEARTS
	if (hearts & 2) != 0:
		flags |= F_SLEEP


## Взмах попадает и по голове, и по любому колечку тела: ребёнок бьёт по червю, а не
## целится в голову. У героя клиента взмах приходит с запасом на пинг — тело и так
## лежит на следе головы.
func hit_test(p: Vector2, r: float, lagged: bool = false) -> bool:
	if not alive or state == St.SINK:
		return false
	if super.hit_test(p, r, lagged):
		return true
	return body_point(p, r).is_finite()


## Ближайшая к p точка тела (голова или колечко), если она ближе r (+ радиус колечка);
## иначе Vector2.INF. Тап на телефоне берёт её целью удара.
func body_point(p: Vector2, r: float) -> Vector2:
	var segs: PackedVector2Array = segments()
	var best: Vector2 = Vector2.INF
	var best_d: float = INF
	for k in segs.size():
		var d: float = segs[k].distance_to(p) - _seg_radius(k)
		if d <= r * 0.5 and d < best_d:
			best_d = d
			best = segs[k]
	return best


# ------------------------------------------------------------------ РИСУНОК

## Точки колечек по следу: голова — первая.
func segments() -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	out.append(global_position)
	var acc: float = 0.0
	var prev: Vector2 = global_position
	var i: int = _path.size() - 1
	while i >= 0 and out.size() < Balance.WORM_SEGMENTS:
		var p: Vector2 = _path[i]
		acc += p.distance_to(prev)
		prev = p
		if acc >= SEG_GAP:
			acc = 0.0
			out.append(p)
		i -= 1
	return out


func _seg_radius(k: int) -> float:
	var shrink: float = clampf(_t / 1.2, 0.0, 1.0) if state == St.SINK else 0.0
	return roundf(lerpf(7.0, 4.0, float(k) / float(Balance.WORM_SEGMENTS)) * (1.0 - shrink * 0.8))


func _draw() -> void:
	if not PixelCanvas.can_draw():
		return
	var cv: PixelCanvas = PixelCanvas.live(self)
	var segs: PackedVector2Array = segments()
	var wig: float = sin(_t * 6.0)
	var body0: Color = style.get("body", BODY)
	var dark: Color = style.get("dark", BODY_D)
	var belly: Color = style.get("belly", BELLY)
	var deco: String = String(style.get("deco", ""))
	# Хвост → голова: контур, тело, светлое брюшко, тёмное колечко, украшение биома.
	for k in range(segs.size() - 1, -1, -1):
		var p: Vector2 = (segs[k] - global_position + Vector2(0.0, roundf(sin(_t * 5.0 + float(k)) * 1.0))).round()
		var r: float = _seg_radius(k)
		var body: Color = body0.lerp(Color(1, 1, 1), 0.6) if hurt_t > 0.0 else body0
		cv.draw_circle(p, r + 1.0, OUT)
		cv.draw_circle(p, r, body)
		cv.draw_circle(p + Vector2(0.0, r * 0.35), r * 0.55, belly)
		if k > 0:
			cv.draw_rect(Rect2(p + Vector2(-r, -1.0), Vector2(r * 2.0, 1.0)), dark)
			_draw_deco(cv, deco, p, r, k, k == segs.size() - 1)
	# Голова: рот (открыт в замахе), усики.
	var hd: Vector2 = Vector2.ZERO
	var face: Vector2 = dir if dir != Vector2.ZERO else Vector2.LEFT
	var m: Vector2 = (hd + face * 4.0).round()
	if state == St.BITE:
		cv.draw_circle(m, 4.0, MOUTH)
		for o in [Vector2(-2, -3), Vector2(1, -3), Vector2(-2, 2), Vector2(1, 2)]:
			draw_rect(Rect2(m + o, Vector2(1, 1)), TOOTH)
	elif state == St.EAT or state == St.RAID:
		cv.draw_circle(m, 2.0 + roundf(absf(sin(_t * 9.0))), MOUTH)
	else:
		cv.draw_rect(Rect2(m + Vector2(-2.0, 0.0), Vector2(4.0, 1.0)), MOUTH)
	var side: Vector2 = Vector2(-face.y, face.x)
	for s in [-1.0, 1.0]:
		var a0: Vector2 = (hd - face * 2.0 + side * 3.0 * s).round()
		var a1: Vector2 = (a0 - face * 4.0 + side * (3.0 + wig) * s + Vector2(0.0, -3.0)).round()
		cv.draw_line(a0, a1, OUT, 1.0)
	# Сердечки приручения — рядком над головой.
	for h in hearts:
		_heart(Vector2(-3.0 - float(hearts - 1) * 4.0 + float(h) * 8.0, -22.0))


## Украшение колечка k биома (BiomeStyle.WORMS deco): сосульки снизу у Ледяного,
## грибочки на спине у Грибного, каменные пластины у Каменного, заклёпки у Трубного,
## песчаный гребень у Песчаного. Тлеющие трещинки Огненного — на слое свечения.
func _draw_deco(cv: PixelCanvas, deco: String, p: Vector2, r: float, k: int, last: bool) -> void:
	match deco:
		"icicles":
			if k % 2 == 0:
				var ice_len: float = 2.0 + float(k % 3)
				draw_rect(Rect2(p + Vector2(-1.0, r - 1.0), Vector2(2.0, ice_len)), Color("#F2FAFF"))
				draw_rect(Rect2(p + Vector2(0.0, r - 1.0 + ice_len), Vector2(1.0, 1.0)), Color("#BFE6F5"))
			draw_rect(Rect2(p + Vector2(-2.0, -r), Vector2(4.0, 1.0)), Color("#FFFFFF"))   # иней на спине
		"caps":
			if k % 3 == 1:
				var top: Vector2 = p + Vector2(0.0, -r - 1.0)
				cv.draw_rect(Rect2(top + Vector2(-3.0, -2.0), Vector2(6.0, 2.0)), Color("#E0483E"))
				cv.draw_rect(Rect2(top + Vector2(-2.0, -3.0), Vector2(4.0, 1.0)), Color("#E0483E"))
				draw_rect(Rect2(top + Vector2(-2.0, -2.0), Vector2(1.0, 1.0)), Color("#FFF4EA"))
				draw_rect(Rect2(top + Vector2(1.0, -3.0), Vector2(1.0, 1.0)), Color("#FFF4EA"))
				draw_rect(Rect2(top + Vector2(-1.0, 0.0), Vector2(2.0, 1.0)), Color("#F4E6D0"))
		"moss":
			# Корневой червь Ёлочного леса (#1245): мох клоками на спине, через колечко — корешок.
			draw_rect(Rect2(p + Vector2(-r + 2.0, -r), Vector2(r * 2.0 - 4.0, 1.0)), Color("#4E8A3E"))
			draw_rect(Rect2(p + Vector2(-1.0, -r - 1.0), Vector2(3.0, 1.0)), Color("#86B65A"))
			if k % 2 == 1:
				draw_rect(Rect2(p + Vector2(1.0, r - 1.0), Vector2(1.0, 3.0)), Color("#6A4E34"))
		"plates":
			draw_rect(Rect2(p + Vector2(-r + 1.0, -r), Vector2(r * 2.0 - 2.0, 2.0)), Color("#6E727C"))
			draw_rect(Rect2(p + Vector2(-r + 2.0, -r), Vector2(2.0, 1.0)), Color("#B8BCC4"))
		"bolts":
			draw_rect(Rect2(p + Vector2(-r + 1.0, -1.0), Vector2(1.0, 1.0)), Color("#E0D8C8"))
			draw_rect(Rect2(p + Vector2(r - 2.0, -1.0), Vector2(1.0, 1.0)), Color("#E0D8C8"))
		"sand":
			if k % 2 == 0:
				draw_rect(Rect2(p + Vector2(-1.0, -r - 2.0), Vector2(2.0, 2.0)), Color("#A07A48"))
			if last:   # за хвостом — облачко песка
				var puff: float = fmod(_t * 2.0, 1.0)
				draw_rect(Rect2(p + Vector2(-6.0 - puff * 4.0, r - 2.0 - puff * 3.0), Vector2(2.0, 2.0)), Color(0.94, 0.86, 0.69, 1.0 - puff))


## Светящиеся пятнышки на колечках — слой эмиссии: в тёмной пещере червя видно.
func _draw_spots() -> void:
	if not PixelCanvas.can_draw():
		return
	var spot: Color = style.get("spot", SPOT)
	var segs: PackedVector2Array = segments()
	for k in segs.size():
		if k % 2 == 1:
			continue
		var p: Vector2 = (segs[k] - global_position + Vector2(0.0, roundf(sin(_t * 5.0 + float(k)) * 1.0))).round()
		var r: float = _seg_radius(k)
		_glow.draw_rect(Rect2(p + Vector2(-1.0, -r * 0.5), Vector2(2.0, 2.0)), spot)
		if String(style.get("deco", "")) == "embers":
			# Огненный червь: между колечками тлеют трещинки.
			var flick: float = 0.6 + 0.4 * sin(_t * 9.0 + float(k))
			_glow.draw_rect(Rect2(p + Vector2(-r + 1.0, 0.0), Vector2(r * 2.0 - 2.0, 1.0)), Color(1.0, 0.55, 0.15, flick))
	var face: Vector2 = dir if dir != Vector2.ZERO else Vector2.LEFT
	var side: Vector2 = Vector2(-face.y, face.x)
	var wig: float = sin(_t * 6.0)
	for s in [-1.0, 1.0]:
		var tip: Vector2 = (-face * 2.0 + side * 3.0 * s - face * 4.0 + side * (3.0 + wig) * s + Vector2(0.0, -3.0)).round()
		_glow.draw_rect(Rect2(tip + Vector2(-1.0, -1.0), Vector2(2.0, 2.0)), spot)
