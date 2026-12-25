extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_potion_flask: розыгрыш склянкой зелья по сети (docs/adr/0029-cauldron.md § 19).
##
## Считает хост: склянку героя клиента бросает его прокси, полёт и брызги — у хоста. Клиенту
## склянка идёт строкой звёздочки Msg.MOBS с флагом «склянка» и байтом «что в ней»; превращение —
## байтом формы с битом короткого срока (NetCodec.FORM_SHORT): владельцу в OWN, всем — в STATE.
##
##  * клиент бросает склянку мышиного зелья в хоста: у хоста склянка ушла из рюкзака героя
##    клиента, его герой — мышка на срок розыгрыша, хосту сказано, кто его разыграл; клиент видит
##    мышкой марионетку хоста, срок у неё короткий;
##  * хост бросает склянку городского зелья в героя клиента: у хоста прокси — мячик, в его OWN
##    форма с битом короткого срока; клиент — мячик на короткий срок, плашка считает его, клиенту
##    сказано, кто его разыграл; бросивший не превратился;
##  * вторая склянка, песчаная (§ 24): у хоста прокси — «тирексомячик», голова едет в том же байте
##    формы; клиент — та же смесь, и из чего его «Расколдунчик», он знает от хоста;
##  * голова сменилась на саламандру — клиент чихает [Q] (§ 27): фитиль у хоста загорелся, лёд растаял
##    у обоих;
##  * тирексомячик клиента рычит [Q] (§ 26): у хоста тень в десяти клетках бежит, у клиента рык
##    слышен и виден ровно один раз;
##  * хост кладёт герою клиента три куска, клиент сам делает «Расколдунчик», берёт в лапу и ест —
##    котик у обоих, вещь ушла из рюкзака;
##  * хост бросает две склянки в жителя (§ 25). Жители у каждого свои: клиент превращает своего там,
##    где разбилась марионетка склянки. Смесь выбирает номер склянки — у обоих одна и та же.

const WAIT: float = 8.0
const LONG: float = 40.0
const BARS: Array[String] = ["placed", "thrown", "host_throw", "mixed", "roar_ready", "roared", "sneeze_ready", "sneezed", "cured", "cat_here", "cat_turned", "cat_mixed", "done"]
const LANE_LEFT: int = 12
const LANE_RIGHT: int = 20


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


## Где начать дорожку: в стороне от лагеря и без домиков Мурграда рядом.
func _lane_start() -> int:
	for dx in [-110, 40, -200, 130]:
		var bx: int = World.beacon_cell.x + int(dx)
		if bx - LANE_LEFT < 4 or bx + LANE_RIGHT > World.W - 4:
			continue
		var clear: bool = true
		for h in World.village_houses:
			var hx: float = (h as VillageHouse).door_pos().x / float(World.TILE)
			if hx > float(bx - LANE_LEFT - 6) and hx < float(bx + LANE_RIGHT + 6):
				clear = false
				break
		if clear:
			return bx
	return World.beacon_cell.x - 110


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(2, 100.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	if p0 == null:
		ok("прокси клиента есть", false)
		await _skip(BARS)
		finish()
		return
	var bx: int = _lane_start()
	var ground: int = World.surface[bx]
	for x in range(bx - LANE_LEFT, bx + LANE_RIGHT):
		for y in range(ground - 10, ground):
			World.set_tile(x, y, IDs.T.AIR)
		World.set_tile(x, ground, IDs.T.STONE)
	var stand: Vector2 = Vector2(float(bx * World.TILE) + 8.0, float(ground * World.TILE) - 11.0)
	var host_at: Vector2 = Vector2(stand.x - float(5 * World.TILE), stand.y)
	player.global_position = host_at
	player.vel = Vector2.ZERO
	player.invuln = 1.0e9
	await wait(0.8)
	ok("герой клиента на дорожке, в пяти клетках от хоста", await teleport_proxy(p0, stand, 6.0))
	while p0.inv.count_of(IDs.I.FLASK_MOUSE) > 0:
		p0.inv.remove_id(IDs.I.FLASK_MOUSE, 1)
	p0.inv.add(IDs.I.FLASK_MOUSE, 1)
	p0.invuln = 1.0e9
	share_put("host_at", [host_at.x, host_at.y])
	UI.hud.clear_notes()
	await barrier("placed")

	# --- 1. Клиент обливает хоста.
	await barrier("thrown", -1, LONG)
	ok("хост: склянка героя клиента разбилась о хоста — хост мышка на срок розыгрыша, склянка ушла из рюкзака клиента",
			await wait_until(func() -> bool: return player.is_mouse(), WAIT) and player.mouse_t <= Balance.PRANK_TIME
			and p0.inv.count_of(IDs.I.FLASK_MOUSE) == 0 and not p0.transformed(),
			"мышка %s, срок %.1f, склянок %d" % [player.is_mouse(), player.mouse_t, p0.inv.count_of(IDs.I.FLASK_MOUSE)])
	ok("хост: ему сказано, кто его разыграл", note_has("Розыгрыш от %s" % p0.nick) and note_has("ты мышка"), _notes())
	ok("хост: в строке состояния хоста форма «мышка» с битом короткого срока",
			int(player.net_state_row(0)["form"]) == (Player.FORM_MOUSE | NetCodec.FORM_SHORT))

	# --- 2. Хост обливает героя клиента.
	player.mouse_reset()
	player.prank_short = false
	player.global_position = host_at
	player.vel = Vector2.ZERO
	await wait(0.6)
	await _throw_at(p0, IDs.I.FLASK_CITY)
	ok("хост: склянка разбилась о героя клиента — прокси мячик на срок розыгрыша, хост не превратился",
			await wait_until(func() -> bool: return p0.is_ball(), WAIT) and p0.ball_t <= Balance.PRANK_TIME
			and not player.transformed() and player.inv.count_of(IDs.I.FLASK_CITY) == 0,
			"мячик %s, срок %.1f" % [p0.is_ball(), p0.ball_t])
	ok("хост: в OWN героя клиента — форма «мячик» с битом короткого срока",
			int(p0.net_own(0, 0, false)["form"]) == (Player.FORM_BALL | NetCodec.FORM_SHORT))
	await barrier("host_throw", -1, LONG)

	# --- 3. Вторая склянка: зелья смешались.
	p0.mix_pick = 0   # тело прежнее, голова новая — чтобы обе стороны ждали одного
	await _throw_at(p0, IDs.I.FLASK_SAND)
	ok("хост: вторая склянка — прокси тирексомячик", await wait_until(func() -> bool:
		return p0.mix_head == PotionMix.TREX, WAIT) and p0.is_ball() and p0.cursed(),
			"мячик %s, голова %d" % [p0.is_ball(), p0.mix_head])
	ok("хост: голова смеси — в байте формы героя клиента",
			(int(p0.net_own(0, 0, false)["form"]) & NetCodec.FORM_HEAD_MASK) >> NetCodec.FORM_HEAD_SHIFT == PotionMix.head_code(PotionMix.BALL, PotionMix.TREX))
	share_put("cure", p0.cure_item)
	await barrier("mixed", -1, LONG)

	# --- 3а. Клиент рычит: тени считает хост.
	var shade: Phantom = Phantom.create("shade")
	shade.position = p0.global_position + Vector2(10.0 * World.TILE, -4.0)
	World.add_world_node(shade)
	shade.set_physics_process(false)
	p0.emp_cd = 0.0
	var roars: int = TrexRoar.count
	await barrier("roar_ready", -1, LONG)
	ok("хост: герой клиента зарычал — тень в десяти клетках бежит, пасть у прокси открыта", await wait_until(func() -> bool:
		return TrexRoar.count == roars + 1 and p0.roar_t > 0.0, WAIT) and is_instance_valid(shade)
			and shade.state == Phantom.St.FLEE and p0.emp_cd > 0.0, "рыков %d" % (TrexRoar.count - roars))
	if is_instance_valid(shade):
		shade.queue_free()
	await barrier("roared", -1, LONG)

	# --- 3б. Клиент чихает огнём: фитиль и лёд считает хост.
	p0._set_head(PotionMix.FIRE)
	var side: int = p0.facing
	# Ряд — от дорожки, а не от лап: мячик мог подпрыгнуть, тогда лёд встал бы стенкой перед зарядом.
	var foot: Vector2i = Vector2i(World.world_to_cell(p0.global_position).x, ground - 1)
	var ice: Vector2i = foot + Vector2i(2 * side, 1)
	var fuse_at: Vector2i = foot + Vector2i(4 * side, 0)
	var under: int = World.get_tile_v(ice)
	World.set_tile(ice.x, ice.y, IDs.T.ICE)
	var charge: Dynamite = put_machine("Dynamite", fuse_at, 0) as Dynamite
	share_put("ice", [ice.x, ice.y])
	p0.emp_cd = 0.0
	var sneezes: int = MixSneeze.count
	await barrier("sneeze_ready", -1, LONG)
	ok("хост: герой клиента чихнул один раз — фитиль горит, поджёг он, лёд растаял", await wait_until(func() -> bool:
		return charge != null and charge.lit(), WAIT) and charge.lit_by == WormPets.uid_of(p0)
			and MixSneeze.count == sneezes + 1 and World.get_tile_v(ice) != IDs.T.ICE,
			"чихов %d, лёд %s, заряд %s, котик в %s, отказ «%s»" % [MixSneeze.count - sneezes, World.get_tile_v(ice) == IDs.T.ICE,
			fuse_at, World.world_to_cell(p0.global_position), Blast.refusal_pack(fuse_at, Balance.DYNAMITE_RADIUS, WormPets.uid_of(p0))])
	if charge != null:
		charge.snuff()
	await barrier("sneezed", -1, LONG)
	remove_machine(fuse_at)
	World.set_fluid(ice, 0)
	World.set_tile(ice.x, ice.y, under)

	# --- 4. Клиент расколдовывается сам: хост кладёт ему только породу.
	for id in PotionMix.CURES:
		while p0.inv.count_of(id) > 0:
			p0.inv.remove_id(id, 1)
	p0.inv.add(p0.cure_item, Balance.CURE_PARTS)
	ok("хост: герой клиента съел «Расколдунчик» — снова котик, вещи и породы в рюкзаке нет",
			await wait_until(func() -> bool: return p0.cures == 1, LONG) and not p0.transformed() and p0.mix_head == 0
			and p0.inv.count_of(IDs.I.CURE_CANDY) == 0 and p0.inv.count_of(p0.cure_item) == 0,
			"съел %d, превращён %s" % [p0.cures, p0.transformed()])
	await barrier("cured", -1, LONG)

	# --- 5. Две склянки в жителя.
	var cat_at: Vector2 = Vector2(host_at.x - float(4 * World.TILE), host_at.y)
	share_put("cat_at", [cat_at.x, cat_at.y])
	player.global_position = host_at
	player.vel = Vector2.ZERO
	var cat: VillageCat = _bring_cat(cat_at)
	await barrier("cat_here", -1, LONG)
	await _throw_at(cat, IDs.I.FLASK_ICE)
	ok("хост: склянка разбилась о жителя — он пингвин, хост котик", await wait_until(func() -> bool:
		return cat.spell != null and cat.spell.body_kind == PotionMix.ICE, WAIT) and not player.transformed(), _cat_state(cat))
	await barrier("cat_turned", -1, LONG)
	await _throw_at(cat, IDs.I.FLASK_SAND)
	ok("хост: вторая склянка — житель смешался", await wait_until(func() -> bool:
		return cat.spell != null and cat.spell.head_kind != 0, WAIT), _cat_state(cat))
	share_put("cat_mix", _cat_state(cat))
	await barrier("cat_mixed", -1, LONG)
	await barrier("done")
	share_clear(["host_at", "cure", "cat_at", "cat_mix"])
	finish()


## Первый житель Мурграда — в точку at. Жители у каждого свои: ставит его и хост, и клиент.
func _bring_cat(at: Vector2) -> VillageCat:
	var cat: VillageCat = World.village_npcs[0]
	cat.home = at
	cat.global_position = at
	cat._target_x = at.x
	return cat


## Тело и голова жителя: «3+8».
func _cat_state(cat: VillageCat) -> String:
	return "%d+%d" % [cat.spell.body_kind, cat.spell.head_kind] if cat.spell != null else "котик"


## Хост берёт в лапу склянку flask и бросает её в героя или жителя at.
func _throw_at(at: Node2D, flask: int) -> void:
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].is_empty():
			player.inv.slots[k] = ItemStack.new(flask, 1)
			player.inv.selected = k
			break
	await wait(0.3)
	aim(at.global_position)
	await wait(0.2)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	await barrier("in")
	await barrier("placed")
	ok("c%d: склянка мышиного зелья от хоста — в хотбаре" % i, await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.FLASK_MOUSE) == 1, WAIT))
	var slot: int = slot_of(IDs.I.FLASK_MOUSE)
	var host_hero: Player = np().heroes.get(1) as Player
	if slot < 0 or slot >= player.inv.hotbar_size or host_hero == null:
		ok("c%d: склянка в хотбаре, марионетка хоста есть" % i, false, "ячейка %d" % slot)
		await _skip(BARS.slice(1))
		finish()
		return

	# --- 1. Облить хоста.
	player.inv.selected = slot
	await wait(0.4)
	aim(host_hero.global_position)
	await wait(0.2)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("c%d: марионетка хоста — мышка, и срок у неё короткий" % i, await wait_until(func() -> bool:
		return host_hero.is_mouse(), WAIT) and host_hero.mouse_t <= Balance.PRANK_TIME + 0.5 and host_hero.prank_short,
			"мышка %s, срок %.1f" % [host_hero.is_mouse(), host_hero.mouse_t])
	ok("c%d: склянка ушла из рюкзака, сам котик" % i, await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.FLASK_MOUSE) == 0, WAIT) and not player.transformed())
	await barrier("thrown", -1, LONG)

	# --- 2. Хост обливает клиента.
	UI.hud.clear_notes()
	ok("c%d: облили — мячик на короткий срок" % i, await wait_until(func() -> bool: return player.is_ball(), LONG)
			and player.ball_t <= Balance.PRANK_TIME + 0.5 and player.prank_short,
			"мячик %s, срок %.1f" % [player.is_ball(), player.ball_t])
	ok("c%d: ему сказано, кто его разыграл" % i, await wait_until(func() -> bool:
		return note_has("Розыгрыш от %s" % host_hero.nick) and note_has("ты мячик"), WAIT), _notes())
	select_empty_slot()
	await wait(0.5)
	ok("c%d: плашка мячика считает короткий срок" % i, _hint_seconds() >= 1 and _hint_seconds() <= int(Balance.PRANK_TIME),
			UI.hud.hint_text)
	await barrier("host_throw", -1, LONG)

	# --- 3. Вторая склянка: тирексомячик.
	ok("c%d: облили второй раз — тирексомячик" % i, await wait_until(func() -> bool:
		return player.mix_head == PotionMix.TREX, LONG) and player.is_ball() and player.cursed(),
			"мячик %s, голова %d" % [player.is_ball(), player.mix_head])
	await barrier("mixed", -1, LONG)
	var cure: int = int(share_get("cure"))
	ok("c%d: из чего «Расколдунчик», знает от хоста" % i, await wait_until(func() -> bool:
		return player.cure_item == cure, WAIT) and PotionMix.CURES.has(cure), "%d, у хоста %d" % [player.cure_item, cure])

	# --- 3а. Рык: свой голос и своя пасть — по событию хоста, один раз.
	var roars: int = TrexRoar.count
	await barrier("roar_ready", -1, LONG)
	await wait(0.4)
	hold(KEY_Q)
	await wait(0.3)
	release(KEY_Q)
	ok("c%d: зарычал — пасть открыта" % i, await wait_until(func() -> bool:
		return TrexRoar.count > roars and player.roar_t > 0.0, WAIT), "рыков %d" % (TrexRoar.count - roars))
	await wait(0.8)
	ok("c%d: рык один, не двойной" % i, TrexRoar.count == roars + 1, "рыков %d" % (TrexRoar.count - roars))
	await barrier("roared", -1, LONG)

	# --- 3б. Чих: голова от хоста — саламандра; лёд перед мордочкой тает и здесь.
	var sneezes: int = MixSneeze.count
	await barrier("sneeze_ready", -1, LONG)
	var at: Array = share_get("ice")
	var ice: Vector2i = Vector2i(int(at[0]), int(at[1]))
	ok("c%d: голова саламандры и лёд доехали" % i, await wait_until(func() -> bool:
		return player.mix_voice() == PotionMix.FIRE and World.get_tile_v(ice) == IDs.T.ICE and player.emp_cd <= 0.0, WAIT))
	hold(KEY_Q)
	await wait(0.3)
	release(KEY_Q)
	ok("c%d: чихнул — рот открыт, лёд растаял" % i, await wait_until(func() -> bool:
		return MixSneeze.count > sneezes and World.get_tile_v(ice) != IDs.T.ICE, WAIT) and player.roar_t > 0.0)
	await wait(0.8)
	ok("c%d: чих один, не двойной" % i, MixSneeze.count == sneezes + 1, "чихов %d" % (MixSneeze.count - sneezes))
	await barrier("sneezed", -1, LONG)

	# --- 4. Сделать «Расколдунчик» и съесть.
	ok("c%d: порода от хоста в рюкзаке" % i, await wait_until(func() -> bool:
		return player.inv.count_of(cure) == Balance.CURE_PARTS, WAIT))
	var recipe: int = -1
	for r in DB.recipes.size():
		var rec: Dictionary = DB.recipes[r]
		if int(rec["out"]) == IDs.I.CURE_CANDY and (rec["in"] as Dictionary).has(cure):
			recipe = r
	InvOps.send(NetCodec.InvOp.CRAFT, {"recipe": recipe, "times": 1})
	ok("c%d: «Расколдунчик» сделан" % i, await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.CURE_CANDY) == 1, WAIT) and player.inv.count_of(cure) == 0, "рецепт %d" % recipe)
	player.inv.selected = maxi(slot_of(IDs.I.CURE_CANDY), 0)
	await wait(0.4)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.3)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("c%d: съел — снова котик" % i, await wait_until(func() -> bool: return not player.transformed(), WAIT)
			and player.mix_head == 0 and player.inv.count_of(IDs.I.CURE_CANDY) == 0)
	await barrier("cured", -1, LONG)

	# --- 5. Хост бросает две склянки в жителя.
	await wait_until(func() -> bool: return share_get("cat_at") != null, WAIT)
	var spot: Array = share_get("cat_at")
	var cat: VillageCat = _bring_cat(Vector2(float(spot[0]), float(spot[1])))
	await barrier("cat_here", -1, LONG)
	ok("c%d: житель и у клиента пингвин" % i, await wait_until(func() -> bool:
		return cat.spell != null and cat.spell.body_kind == PotionMix.ICE, WAIT), _cat_state(cat))
	await barrier("cat_turned", -1, LONG)
	await wait_until(func() -> bool: return cat.spell != null and cat.spell.head_kind != 0, WAIT)
	var mine: String = _cat_state(cat)
	await barrier("cat_mixed", -1, LONG)
	ok("c%d: и смешался так же, как у хоста" % i, mine.contains("+") and not mine.ends_with("+0")
			and mine == str(share_get("cat_mix")), "%s, у хоста %s" % [mine, share_get("cat_mix")])
	await barrier("done")
	finish()


func _hint_seconds() -> int:
	var re: RegEx = RegEx.create_from_string("(\\d+) с")
	var m: RegExMatch = re.search(UI.hud.hint_text)
	return int(m.get_string(1)) if m != null else -100


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)
