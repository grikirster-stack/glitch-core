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

enum St { WANDER, NAP, ANGRY, HOME }

## Окрас «Дымок» (серый полосатый), обычные ушки, шарфик, без рюкзака.
const LOOK_PARTS: Array = [4, 4, 0, 3]
const SCALE: float = 2.0
const NAME: String = "Большой Мур"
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
## Кого когда гладили (id героя → Game.game_time).
var _pet_at: Dictionary = {}
var show_name: bool = false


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
	var hero: Node2D = UI.player
	show_name = hero != null and is_instance_valid(hero) and hero.global_position.distance_to(global_position) < 90.0
	if net_puppet:
		_puppet_tick(delta)
		_hearts_t = 1.2 if (flags & F_HEARTS) != 0 and _hearts_t <= 0.0 else maxf(0.0, _hearts_t - delta)
		return
	breath += delta
	hurt_t = maxf(0.0, hurt_t - delta)
	_hearts_t = maxf(0.0, _hearts_t - delta)
	_hiss_t = maxf(0.0, _hiss_t - delta)
	_paw_cd = maxf(0.0, _paw_cd - delta)
	var want: float = 0.0
	match state:
		St.WANDER:
			want = _wander(delta)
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
	_walk(delta, want, -280.0)
	_update_flags()
	queue_redraw()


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


func _calm(fed: bool) -> void:
	state = St.HOME
	anger = 0.0
	offender = null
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
			by.tell("ШШШ! %s обиделся! Убегай — или угости его фруктом (E с вишней, яблоком, кокосом)." % NAME,
					Color(1.0, 0.6, 0.5))


## E у Мура (хост и одиночная): погладить, угостить. Строка — что сказать герою.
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
			return "Ням-ням! %s простил тебя. Мур-р-р!" % NAME
		return "%s сердится! Угости его: возьми в руку вишню, яблоко или кокос и нажми E." % NAME
	_hearts_t = 1.2
	_sound("cat_meow", -8.0, 0.6)
	var key: int = by.get_instance_id()
	var last: float = float(_pet_at.get(key, -1.0e9))
	if Game.game_time - last < Balance.GIANT_PET_CD:
		return "Мур-р… %s уже доволен. Приходи попозже!" % NAME
	_pet_at[key] = Game.game_time
	var was: float = float(by.get("hp"))
	by.set("hp", minf(Player.MAX_HP, was + Balance.GIANT_PET_HEAL))
	if by.has_signal("stats_changed"):
		by.emit_signal("stats_changed")
	if state == St.NAP:
		return "Мур-р-р… %s мурлычет во сне. +%d здоровья" % [NAME, int(Balance.GIANT_PET_HEAL)]
	return "Мур-р-р! %s доволен. +%d здоровья" % [NAME, int(Balance.GIANT_PET_HEAL)]


func _update_flags() -> void:
	flags = 0
	if state == St.ANGRY:
		flags |= F_ANGRY
	if state == St.NAP:
		flags |= F_SLEEP
	if _paw_t > 0.0:
		flags |= F_WINDUP
	if hurt_t > 0.0:
		flags |= F_HURT
	if _hearts_t > 0.6:
		flags |= F_HEARTS


func _puppet_tick(delta: float) -> void:
	super._puppet_tick(delta)
	var was_angry: bool = state == St.ANGRY
	state = St.ANGRY if (flags & F_ANGRY) != 0 else (St.NAP if (flags & F_SLEEP) != 0 else St.WANDER)
	if state == St.ANGRY and not was_angry:
		_hiss_t = 1.6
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
			move, false, _paw_t > 0.0)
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
		var w: float = font.get_string_size(NAME, HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x
		draw_rect(Rect2(-w * 0.5 - 2.0, top - 7.0, w + 4.0, 9.0), Color(0.13, 0.10, 0.13, 0.75))
		draw_string(font, Vector2(-w * 0.5, top), NAME, HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color(1.0, 0.95, 0.8))
		top -= 11.0
	if state == St.NAP:
		var zt: float = fmod(breath, 2.0)
		draw_string(font, Vector2(14.0, top + 4.0 - zt * 6.0).round(), "z", HORIZONTAL_ALIGNMENT_LEFT, -1, 8,
				Color(0.85, 0.9, 1.0, 1.0 - zt * 0.4))
		draw_string(font, Vector2(19.0, top - 4.0 - zt * 6.0).round(), "Z", HORIZONTAL_ALIGNMENT_LEFT, -1, 10,
				Color(0.85, 0.9, 1.0, 1.0 - zt * 0.5))
	if _hiss_t > 0.0:
		var hs: String = "ШШШ!"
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


func _heart(p: Vector2) -> void:
	var c: Color = Color("#FF6A8A")
	draw_rect(Rect2(p + Vector2(0, 0), Vector2(2, 1)), c)
	draw_rect(Rect2(p + Vector2(3, 0), Vector2(2, 1)), c)
	draw_rect(Rect2(p + Vector2(-1, 1), Vector2(7, 2)), c)
	draw_rect(Rect2(p + Vector2(0, 3), Vector2(5, 1)), c)
	draw_rect(Rect2(p + Vector2(1, 4), Vector2(3, 1)), c)
	draw_rect(Rect2(p + Vector2(2, 5), Vector2(1, 1)), c)
