class_name GiantWorm
extends CatMob
## Большой червь — подземный житель Мурры (хотелка детей). Длинный, из 9 колечек,
## розово-лиловый, со светящимися пятнышками (их видно в тёмной пещере), голова с
## усиками и большим ртом. Появляется, когда герой спустился глубже WORM_DEPTH клеток.
##
## Минусы для героя: роет мягкую породу (глина, песок, лишайник, брёвна) — может
## прорыть путь в землянку; кусает с замахом (WORM_BITE); крепкий (WORM_HP — 8 взмахов).
## Плюсы: медленный — от него легко уйти; слепой — идёт на шум (копка, бег), тихого
## героя слышит только вблизи; боится света (фонарь, лампа, луч) — уползает; камень и руду
## не прогрызает — каменная стена его останавливает; после себя оставляет готовые
## тоннели. Каждый удар отгоняет его на WORM_RECOIL. Побеждённый уползает в глубину и
## оставляет рудный клубок (уголь, медь, железо, иногда кристалл), а герою — рыбки.
##
## Считает хост: голова движется, тело — колечки по следу головы (и у клиента: строка
## сети — только голова, Msg.MOBS вид WORM).
##
## В каждом биоме червь свой (BiomeStyle.WORMS): Ледяной в Снегу (сосульки на колечках),
## Грибной в Грибном лесу (грибочки), Каменный в Горах (грызёт и камень), Огненный в
## Адском краю (плавает в лаве), Песчаный в Дюнах (ныряет в песчаник), Трубный в Городе.

enum St { WANDER, HUNT, BITE, RECOIL, SINK }

const BODY: Color = Color("#C9779E")
const BODY_D: Color = Color("#8E4A72")
const BELLY: Color = Color("#E8A7C2")
const OUT: Color = Color("#2A1E24")
const SPOT: Color = Color("#7FE6D2")
const MOUTH: Color = Color("#3A1E2E")
const TOOTH: Color = Color("#FFF6E8")
## Шаг между колечками по следу головы, px.
const SEG_GAP: float = 8.0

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
## След головы (новые — в конце) — по нему лежат колечки.
var _path: PackedVector2Array = PackedVector2Array()
var _glow: Node2D = null


static func create(at: Vector2, seed: int) -> GiantWorm:
	var w: GiantWorm = GiantWorm.new()
	w.kind = CatMob.Kind.WORM
	w.style = BiomeStyle.worm(World.biome)
	w.size = Vector2(16.0, 16.0)
	w.position = at
	w.rng.seed = seed
	w._init_id()
	return w


func _ready() -> void:
	add_to_group("worm")
	add_to_group("cat_mob")
	z_index = 4
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_net_target = global_position
	for k in Balance.WORM_SEGMENTS * 3:
		_path.append(global_position + Vector2(float(k) * 2.7, 0.0))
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
		_puppet_tick(delta)
		_remember()
		state = St.SINK if (flags & F_FREED) != 0 else (St.BITE if (flags & F_WINDUP) != 0 else St.HUNT)
		_glow.queue_redraw()
		return
	hurt_t = maxf(0.0, hurt_t - delta)
	_bite_cd = maxf(0.0, _bite_cd - delta)
	_heard_t = maxf(0.0, _heard_t - delta)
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
		St.RECOIL:
			_wander_t -= delta
			if _wander_t <= 0.0:
				state = St.WANDER
			_crawl(delta, -dir, Balance.WORM_SPEED)
		_:
			_think(delta)
	_update_flags()
	queue_redraw()
	_glow.queue_redraw()


## Слушает и решает, куда ползти: на шум героя, иначе — гуляет.
func _think(delta: float) -> void:
	var hero: Node2D = _hear()
	if hero != null:
		target_pos = hero.global_position
		_heard_t = 4.0
		state = St.HUNT
	elif _heard_t <= 0.0:
		state = St.WANDER
		target_pos = Vector2.INF
	# Свет — уползает (и говорит об этом один раз).
	if World.light_at(World.world_to_cell(global_position)) > Balance.WORM_LIGHT_FEAR:
		if not _light_said and hero != null and hero.has_method("tell"):
			_light_said = true
			hero.tell("%s щурится от света и уползает! Фонари его отпугивают." % worm_name(), Color(0.85, 0.95, 1.0))
		state = St.RECOIL
		_wander_t = 1.0
		return
	if state == St.HUNT and target_pos.is_finite():
		var to: Vector2 = target_pos - global_position
		if hero != null and to.length() < 18.0 and _bite_cd <= 0.0:
			state = St.BITE
			_t = 0.0
			_sound("power", -6.0, 0.4)
			return
		_crawl(delta, to.normalized(), Balance.WORM_SPEED)
	else:
		_wander_t -= delta
		if _wander_t <= 0.0:
			_wander_t = rng.randf_range(2.0, 4.0)
			dir = Vector2.from_angle(rng.randf() * TAU)
		_crawl(delta, dir, Balance.WORM_WANDER_SPEED)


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
		var d: float = (h as Node2D).global_position.distance_to(global_position)
		var loud: bool = float(h.get("noise")) >= Balance.WORM_HEAR_NOISE
		if (d < Balance.WORM_HEAR_NEAR or (loud and d < Balance.WORM_HEAR_FAR)) and d < best_d:
			best_d = d
			best = h
	return best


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
func _crawl(delta: float, want: Vector2, speed: float) -> void:
	if want == Vector2.ZERO:
		return
	var best: Vector2 = Vector2.ZERO
	var best_score: float = -INF
	for k in 8:
		var cand: Vector2 = want.rotated([0.0, 0.5, -0.5, 1.0, -1.0, 1.6, -1.6, PI][k])
		var c: Vector2i = World.world_to_cell(global_position + cand * 10.0)
		if not _passable(c):
			continue
		var score: float = cand.dot(want) + cand.dot(dir) * 0.3
		if score > best_score:
			best_score = score
			best = cand
	if best == Vector2.ZERO:
		dir = -dir
		return
	if dir.dot(best) < -0.3:
		dir = best   # разворот — сразу, без «нулевого» направления посередине
	else:
		dir = dir.lerp(best, minf(1.0, delta * 6.0)).normalized()
	var ahead: Vector2i = World.world_to_cell(global_position + dir * 9.0)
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


## Мягкая порода, которую червь прогрызает.
static func _soft(tid: int) -> bool:
	return DB.tile_diggable(tid) and DB.tile_hard(tid) <= Balance.WORM_DIG_MAX_HARD


## Что грызёт червь этого биома: мягкую породу и свои тайлы (Каменный — камень).
func chews(tid: int) -> bool:
	return _soft(tid) or (style.get("digs", []) as Array).has(tid)


## Имя червя биома: «Ледяной червь», «Каменный червь»…
func worm_name() -> String:
	return String(style.get("name", "Большой червь"))


## Куда можно ползти: мягкая порода; или воздух рядом со стеной (вдоль стен, не по небу).
func _passable(c: Vector2i) -> bool:
	return GiantWorm.passable_for(c, style)


## Клетка проходима для червя биома st (и годится, чтобы он там появился): своя порода,
## или пустота пещеры у стены; вода — нет; лава — только Огненному.
static func passable_for(c: Vector2i, st: Dictionary) -> bool:
	if c.x < 1 or c.y < 1 or c.x >= World.W - 1 or c.y >= World.H - 1:
		return false
	var tid: int = World.get_tile_v(c)
	if tid == IDs.T.WATER or World.machines.has(c):
		return false
	if tid == IDs.T.LAVA and not bool(st.get("lava", false)):
		return false
	if World.is_solid_cell(c):
		return (_soft(tid) or (st.get("digs", []) as Array).has(tid)) and not World.is_protected(c)
	for o in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(1, 1), Vector2i(-1, 1)]:
		if World.is_solid_cell(c + o):
			return true
	return false


func _remember() -> void:
	if _path.is_empty() or _path[_path.size() - 1].distance_to(global_position) >= 2.7:
		_path.append(global_position)
		var keep: int = Balance.WORM_SEGMENTS * 3 + 4
		if _path.size() > keep:
			_path = _path.slice(_path.size() - keep)


## Удар героя: колечки вздрагивают, червь пятится. Побеждённый уползает в глубину.
func take_damage(amount: float, from: Vector2, by: Node2D = null) -> void:
	if net_puppet or not alive:
		return
	hp -= amount
	hurt_t = 0.25
	dir = (global_position - from).normalized()
	if hp > 0.0:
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
			hero.tell("%s уполз в глубину и оставил рудный клубок!" % worm_name(), Color(0.95, 0.85, 1.0))
		Game.give_fish(hero, Balance.WORM_FISH)


## Рудный клубок: уголь, медь, железо, иногда кристалл.
func _drop_ore() -> void:
	var loot: Array = [[IDs.I.COAL, 4], [IDs.I.COPPER_ORE, 4], [IDs.I.IRON_ORE, 3]]
	if rng.randf() < 0.5:
		loot.append([IDs.I.CRYSTAL, 2])
	var k: int = 0
	for l in loot:
		var e: ItemEntity = ItemEntity.new()
		e.item_id = int(l[0])
		e.count = int(l[1])
		e.position = global_position + Vector2(float(k * 6 - 8), -4.0)
		World.add_world_node(e)
		k += 1


func _update_flags() -> void:
	flags = 0
	if state == St.BITE:
		flags |= F_WINDUP
	if state == St.HUNT:
		flags |= F_ANGRY
	if hurt_t > 0.0:
		flags |= F_HURT
	if state == St.SINK:
		flags |= F_FREED


func hit_test(p: Vector2, r: float, lagged: bool = false) -> bool:
	if not alive:
		return false
	return super.hit_test(p, r, lagged)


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
	else:
		cv.draw_rect(Rect2(m + Vector2(-2.0, 0.0), Vector2(4.0, 1.0)), MOUTH)
	var side: Vector2 = Vector2(-face.y, face.x)
	for s in [-1.0, 1.0]:
		var a0: Vector2 = (hd - face * 2.0 + side * 3.0 * s).round()
		var a1: Vector2 = (a0 - face * 4.0 + side * (3.0 + wig) * s + Vector2(0.0, -3.0)).round()
		cv.draw_line(a0, a1, OUT, 1.0)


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
