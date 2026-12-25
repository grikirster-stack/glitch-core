extends ScenarioBase
## «Рык тирекса» (docs/adr/0029-cauldron.md, § 26): в смеси есть тирекс — вместо импульса рык.
##  * рычит тирекс-голова и тирекс-тело, целая ящерица и другие смеси — нет; полоска и кнопка
##    телефона говорят «рык»;
##  * Q: заряд потрачен, пасть открыта, тени далеко и рядом бегут прочь; дальше ROAR_R — нет;
##  * тень налёта рядом получает обычный импульс, вдали — не бежит; Мур не обижен, ниндзя задет;
##  * смесь без лап (мышка с головой тирекса) рычит тоже, просто мышка — нет; окно открыто — молчит;
##  * котик по-прежнему даёт импульс;
##  * житель-тирекс рычит в ответ, котики говорят про рык — не больше двух; на шести языках; наград нет.
## Зал вырезан в камне в глубине.

const WIDTH: int = 50
const HIGH: int = 9
const HERO: int = 20

var _x0: int = 0
var _row: int = 0


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	_x0 = World.W / 2 - 160
	_row = World.surface[_x0] + 46
	for x in range(_x0 - 3, _x0 + WIDTH + 4):
		for y in range(_row - HIGH - 3, _row + 4):
			World.set_tile(x, y, IDs.T.STONE)
	for x in range(_x0, _x0 + WIDTH):
		for y in range(_row - HIGH, _row):
			World.set_tile(x, y, IDs.T.AIR)
	_who()
	await _shades()
	await _others()
	await _no_paws()
	await _touch()
	await _village()
	_cat()
	clear_input()
	player.invuln = 0.0
	finish()


# ------------------------------------------------------------------ КТО РЫЧИТ

func _who() -> void:
	var wrong: Array = []
	for body in range(1, PotionMix.COUNT + 1):
		for head in range(0, PotionMix.COUNT + 1):
			if head == body:
				continue
			_turn(body, head)
			if player.roars() != (head == PotionMix.TREX or (body == PotionMix.TREX and head != 0)):
				wrong.append([body, head])
	_cat()
	ok("рычит только смесь с тирексом: не котик, не ящерица и не другие смеси", wrong.is_empty() and not player.roars(),
			str(wrong))


# ------------------------------------------------------------------ ТЕНИ

func _shades() -> void:
	await _stand()
	var near: Phantom = _shade(5)
	var far: Phantom = _shade(-10)
	var away: Phantom = _shade(17)
	_turn(PotionMix.ICE, PotionMix.TREX)
	var roars: int = TrexRoar.count
	near.hp = 1000.0
	await _press_q()
	ok("Q — рык: заряд потрачен, пасть открыта", TrexRoar.count == roars + 1 and player.emp_cd > 0.0 and player.roar_t > 0.0,
			"рыков %d, пасть %.2f с" % [TrexRoar.count - roars, player.roar_t])
	ok("тени и рядом, и в десяти клетках бегут, ближнюю ещё и задело", near.state == Phantom.St.FLEE
			and far.state == Phantom.St.FLEE and near.hp < 1000.0, "%s, %s" % [near.state, far.state])
	ok("дальше рыка тень не бежит", away._forced_flee <= 0.0 and away.state != Phantom.St.FLEE)
	near.set_physics_process(true)
	far.set_physics_process(true)
	var from: Vector2 = player.global_position
	var near_was: float = near.global_position.distance_to(from)
	var far_was: float = far.global_position.distance_to(from)
	await wait(1.6)
	ok("и правда отбежали", near.global_position.distance_to(from) > near_was + 16.0
			and far.global_position.distance_to(from) > far_was + 16.0,
			"%.0f → %.0f px, %.0f → %.0f px" % [near_was, near.global_position.distance_to(from), far_was,
			far.global_position.distance_to(from)])
	ok("пасть закрылась", player.roar_t <= 0.0)
	_drop_shades()
	# Удержанная Q до перезарядки второй раз не рычит.
	hold(KEY_Q)
	await wait(0.5)
	release(KEY_Q)
	ok("пока заряд копится, рыка нет", TrexRoar.count == roars + 1 and player.emp_cd > 0.0)
	# Тело тирекса с чужой головой рычит так же.
	_turn(PotionMix.TREX, PotionMix.ICE)
	await _stand()
	far = _shade(10)
	await _press_q()
	ok("пингвинотирекс рычит тоже", TrexRoar.count == roars + 2 and far.state == Phantom.St.FLEE)
	_drop_shades()


func _others() -> void:
	await _stand()
	_turn(PotionMix.ICE, PotionMix.TREX)
	var raider: Phantom = _shade(4)
	raider.raid = true
	raider.hp = 1000.0
	var raider_far: Phantom = _shade(11)
	raider_far.raid = true
	var ninja: NinjaCat = NinjaCat.create(_at(-4), 440)
	World.add_world_node(ninja)
	ninja.set_physics_process(false)
	var ninja_hp: float = ninja.hp
	# Мур свой: в новом мире его ещё нет, а настоящего трогать незачем.
	var mur: GiantCat = GiantCat.create(_at(2), 5)
	World.add_world_node(mur)
	mur.set_physics_process(false)
	mur.set_process(false)
	var mood: int = mur.state
	await _press_q()
	ok("тень налёта рядом оглушена, как от импульса, а вдали идёт своим курсом", raider.stun > 0.0
			and raider._forced_flee <= 0.0 and raider_far._forced_flee <= 0.0 and raider_far.stun <= 0.0)
	ok("ниндзя рыком задело", ninja.hp < ninja_hp)
	ok("Большой Мур на рык не обижается", mur.state == mood, "%s → %s" % [mood, mur.state])
	mur.queue_free()
	raider.raid = false
	raider_far.raid = false
	ninja.queue_free()
	_drop_shades()
	# Котик: импульс как был.
	_cat()
	await _stand()
	var roars: int = TrexRoar.count
	var near: Phantom = _shade(4)
	var far: Phantom = _shade(11)
	near.hp = 1000.0
	await _press_q()
	ok("котиком Q — обычный импульс: ближнюю тень оглушает, дальнюю не трогает", TrexRoar.count == roars
			and near.stun > 0.0 and far._forced_flee <= 0.0 and player.emp_cd > 0.0)
	_drop_shades()


func _no_paws() -> void:
	var roars: int = TrexRoar.count
	for body in [PotionMix.MOUSE, PotionMix.SNAIL, PotionMix.BALL]:
		_turn(body, PotionMix.TREX)
		await _stand()
		await _press_q()
	ok("мышка, улитка и мячик с головой тирекса рычат", TrexRoar.count == roars + 3, "%d из 3" % (TrexRoar.count - roars))
	_turn(PotionMix.MOUSE, 0)
	await _stand()
	await _press_q()
	ok("просто мышка — нет", TrexRoar.count == roars + 3 and player.emp_cd <= 0.0)
	_turn(PotionMix.MOUSE, PotionMix.TREX)
	await _stand()
	UI.toggle_inventory()
	await wait(0.2)
	await _press_q()
	ok("рюкзак открыт — рыка нет", TrexRoar.count == roars + 3 and player.emp_cd <= 0.0)
	UI.toggle_inventory()
	await wait(0.2)


func _touch() -> void:
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls") as TouchControls
	if tc == null:
		ok("сенсорный слой есть", false)
		return
	clear_input()
	var was_on: bool = tc.enabled
	tc.set_enabled(true)
	_cat()
	await _stand()
	await wait(0.2)
	var plain: int = int(tc._key[9]) & 96
	_turn(PotionMix.BALL, PotionMix.TREX)
	await wait(0.2)
	var fierce: int = int(tc._key[9]) & 96
	var roars: int = TrexRoar.count
	player.emp_cd = 0.0
	var tap: Vector2 = tc.btn_center["q"]
	touch_event(0, tap, true)
	await wait(0.15)
	touch_event(0, tap, false)
	await wait(0.2)
	ok("на телефоне у кнопки Q другой рисунок, тап рычит", plain == 0 and fierce == 64 and TrexRoar.count == roars + 1)
	tc.set_enabled(was_on)
	clear_input()


# ------------------------------------------------------------------ ЖИТЕЛИ

func _village() -> void:
	ok("в мире есть жители", World.village_npcs.size() >= 4)
	if World.village_npcs.size() < 4:
		return
	Game.time_of_day = 0.3
	var trex: VillageCat = World.village_npcs[0]
	var homes: Array = []
	for i in 4:
		var n: VillageCat = World.village_npcs[i]
		homes.append(n.position)
		n.position = trex.position + Vector2(26.0 * float(i), 0.0)
	var spell: NpcSpell = NpcSpell._on(trex)
	NpcSpell.pick = 0
	spell.turn(PotionMix.ICE, 1)
	spell.turn(PotionMix.TREX, 1)
	NpcSpell.pick = -1
	for n in World.village_npcs + World.village_decor:
		if is_instance_valid(n):
			n.set("say_t", 0.0)
	var answers: int = NpcSpell.answers
	var heard: int = NpcSpell.heard
	var fish: int = Game.wallet()
	_turn(PotionMix.ICE, PotionMix.TREX)
	player.global_position = trex.global_position + Vector2(-30.0, 0.0)
	player.vel = Vector2.ZERO
	await wait(0.1)
	await _press_q()
	var said: Array = _said([trex])
	ok("котики рядом говорят про рык — двое, не хором", NpcSpell.heard == heard + 2 and said.size() == 2, str(said))
	var back: bool = await wait_until(func() -> bool: return NpcSpell.answers > answers, 3.0)
	ok("житель-тирекс рычит в ответ, пасть открыта", back and spell.doll.roar_t > 0.0 and trex.say_text.contains("РРРЫ"),
			trex.say_text)
	await wait(1.4)
	ok("один раз, и пасть закрылась; наград нет", NpcSpell.answers == answers + 1 and spell.doll.roar_t <= 0.0
			and Game.wallet() == fish)
	var was: String = TranslationServer.get_locale()
	var bad: Array = []
	for locale in ["en", "es", "id", "pt", "tr"]:
		TranslationServer.set_locale(locale)
		for line in NpcSpell.ROAR_BACK + NpcSpell.ROAR_HEARD + [TrexRoar.WORD, "РЫК [Q]", "РЫК", "рык", PotionMix.GIFTS[PotionMix.TREX]]:
			var shown: String = Tr.s(String(line))
			if shown == "" or RegEx.create_from_string("[А-Яа-я]").search(shown) != null:
				bad.append("%s: %s" % [locale, shown])
	TranslationServer.set_locale(was)
	ok("слова рыка — на всех языках", bad.is_empty(), str(bad))
	trex.set("spell", null)
	trex.remove_child(spell)
	spell.free()
	for i in 4:
		World.village_npcs[i].position = homes[i]


func _said(skip: Array) -> Array:
	var out: Array = []
	for n in World.village_npcs + World.village_decor:
		# Среди украшений деревни есть и те, кто не говорит.
		if is_instance_valid(n) and not skip.has(n) and n.get("say_t") != null and float(n.get("say_t")) > 0.0 \
				and NpcSpell.ROAR_HEARD.has(String(n.get("say_text"))):
			out.append(String(n.get("say_text")))
	return out


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _at(cells: int) -> Vector2:
	return Vector2(float((_x0 + HERO + cells) * World.TILE) + 8.0, float(_row * World.TILE) - 12.0)


func _stand() -> void:
	player.global_position = Vector2(_at(0).x, float(_row * World.TILE) - player.body.y * 0.5)
	player.vel = Vector2.ZERO
	player.facing = 1
	await wait(0.2)


## Тень стоит в cells клетках от героя: сама не ходит, пока не отпустят.
func _shade(cells: int) -> Phantom:
	var p: Phantom = spawn_phantom_at(_at(cells), "shade") as Phantom
	p.set_physics_process(false)
	return p


func _drop_shades() -> void:
	for p in get_tree().get_nodes_in_group("phantom"):
		p.remove_from_group("phantom")
		p.queue_free()


func _press_q() -> void:
	player.emp_cd = 0.0
	hold(KEY_Q)
	await wait(0.1)
	release(KEY_Q)
	await wait(0.05)


func _turn(body: int, head: int) -> void:
	_cat()
	player._become(body, 60.0)
	player._set_head(head)


func _cat() -> void:
	player._reset_forms()
	player._set_head(0)
