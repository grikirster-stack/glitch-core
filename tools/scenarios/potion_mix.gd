extends ScenarioBase
## Смесь двух зелий и «Расколдунчик» (docs/adr/0029-cauldron.md, § 24): второе зелье достаётся телу
## или голове — был пингвином, облили песком — «тирекспингвин» или «пингвинотирекс». Заколдованный
## расколдовывается сам: копает, что сказано, делает в рюкзаке «Расколдунчик» и съедает.
##  * все пары зелий — оба исхода; случай даёт и тот и другой; имя смеси — одно слово;
##  * третье зелье меняет одну половину, знакомое — половины местами; срок — заново;
##  * второе зелье пьют и сами; такое же — не пьётся;
##  * голова даёт подарок: мышь — тени не видят, саламандра — лава не жжёт и отпускает только на
##    берегу, пингвин — воздух, крот — руда, улитка — мягкая посадка, мячик — прыжок, белка — шишки
##    и грибы, тирекс — кости;
##  * мышка в норке тело котика не получает: сменится только голова;
##  * облили — сказано, что накопать: лежит рядом, в рюкзаке ещё не хватает; рецепт виден только
##    заколдованному, один и первым; мышка от склянки копает, мышка от выпитого зелья — нет;
##  * плашка ведёт: накопай — сделай — возьми — съешь; съел — котик;
##  * не съел — чары проходят сами; сохранение помнит голову, чары и породу; байт формы туда-обратно.
## Зал вырезан в камне в глубине: высокий ровный пол, в конце — ямы с лавой и водой.

const WIDTH: int = 60
const HIGH: int = 16
const HERO: int = 6
const LAVA_FROM: int = 30
const WATER_FROM: int = 42
const PIT_WIDE: int = 7
const PIT_DEEP: int = 5

var _x0: int = 0
var _row: int = 0


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	_x0 = World.W / 2 - 160
	_row = World.surface[_x0] + 46
	_build()
	_take_all()
	await _stand(HERO)
	_ways()
	await _pairs()
	_chance()
	_third()
	await _drink()
	await _gifts()
	await _tight()
	await _digs_only_cursed()
	await _cure()
	_picks()
	await _fades()
	await _kept()
	player.mix_pick = -1
	_take_all()
	await _stand(HERO)
	clear_input()
	finish()


func _build() -> void:
	for x in range(_x0 - 4, _x0 + WIDTH + 5):
		for y in range(_row - HIGH - 3, _row + PIT_DEEP + 4):
			World.set_tile(x, y, IDs.T.STONE)
	for x in range(_x0, _x0 + WIDTH):
		for y in range(_row - HIGH, _row):
			World.set_tile(x, y, IDs.T.AIR)
	for x in PIT_WIDE:
		for y in PIT_DEEP:
			World.set_tile(_x0 + LAVA_FROM + x, _row + y, IDs.T.LAVA)
			World.set_tile(_x0 + WATER_FROM + x, _row + y, IDs.T.WATER)


# ------------------------------------------------------------------ СМЕСЬ

func _ways() -> void:
	var same: bool = true
	var codes: bool = true
	for body in range(1, PotionMix.COUNT + 1):
		same = same and PotionMix.ways(body, 0, body).is_empty()
		for head in range(1, PotionMix.COUNT + 1):
			if head == body:
				continue
			var code: int = PotionMix.head_code(body, head)
			codes = codes and code >= 1 and code <= 7 and PotionMix.head_of(body, code) == head
	ok("голова помещается в три бита байта формы и читается обратно у всех пар", codes and PotionMix.head_of(3, 0) == 0)
	ok("такое же зелье смешивать не с чем", same)
	ok("пингвин и песчаное зелье — «тирекспингвин» или «пингвинотирекс»",
			PotionMix.name_here(PotionMix.ICE, PotionMix.TREX) == "тирекспингвин"
			and PotionMix.name_here(PotionMix.TREX, PotionMix.ICE) == "пингвинотирекс")


func _pairs() -> void:
	var bad: Array = []
	var wire: Array = []
	for body in range(1, PotionMix.COUNT + 1):
		for kind in range(1, PotionMix.COUNT + 1):
			if kind == body:
				continue
			for pick in 2:
				_cat()
				player._become(body, 20.0)
				player.mix_pick = pick
				var took: bool = player.splashed(PotionMix.potion_of(kind), null)
				var want: Array = [body, kind] if pick == 0 else [kind, body]
				if not took or [player.body_kind(), player.mix_head] != want or not player.cursed() \
						or absf(player.form_left() - Balance.PRANK_TIME) > 0.1:
					bad.append("%d+%d/%d → %d, %d" % [body, kind, pick, player.body_kind(), player.mix_head])
				# Байт формы: владельцу и зрителям — та же смесь.
				var form: int = int(NetCodec.decode_own(NetCodec.encode_own(player.net_own(0, 0, false)))["form"])
				var row: Dictionary = player.net_state_row(0)
				var seen: int = int(NetCodec.decode_state(NetCodec.encode_state(1, [row], [], []))["players"][0]["form"])
				_cat()
				player._net_apply_form(form)
				if [player.body_kind(), player.mix_head] != want or seen != form or not player.cursed():
					wire.append("%d+%d/%d: %d → %d, %d" % [body, kind, pick, form, player.body_kind(), player.mix_head])
				player._net_apply_form(0)
				if player.transformed() or player.mix_head != 0 or player.cursed():
					wire.append("%d+%d/%d: ноль не вернул котика" % [body, kind, pick])
		await wait(0.02)
	ok("все пары зелий смешиваются, и оба исхода — нужные: голова нового или тело нового", bad.is_empty(), str(bad))
	ok("байт формы доносит смесь и чары владельцу и зрителям, ноль возвращает котика", wire.is_empty(), str(wire))
	_cat()


func _chance() -> void:
	player.mix_pick = -1
	var trex_penguin: int = 0
	var penguin_trex: int = 0
	for i in 40:
		_cat()
		player.penguin_begin()
		player.splashed(IDs.I.SAND_POTION, null)
		if player.is_penguin() and player.mix_head == PotionMix.TREX:
			trex_penguin += 1
		elif player.is_lizard() and player.mix_head == PotionMix.ICE:
			penguin_trex += 1
	ok("что достанется — голова или тело, — решает случай: выпадает и то и другое",
			trex_penguin > 5 and penguin_trex > 5 and trex_penguin + penguin_trex == 40,
			"тирекспингвин %d, пингвинотирекс %d" % [trex_penguin, penguin_trex])
	_cat()


func _third() -> void:
	var got: Array = []
	for pick in 2:
		_cat()
		player.penguin_begin()
		player.mix_pick = 0
		player.splashed(IDs.I.SAND_POTION, null)
		player.mix_pick = pick
		player.splashed(IDs.I.MOUNTAIN_POTION, null)
		got.append([player.body_kind(), player.mix_head])
	ok("третье зелье меняет одну половину: тирекспингвин стал кротопингвином или тирекскротом",
			got == [[PotionMix.ICE, PotionMix.MOLE], [PotionMix.MOLE, PotionMix.TREX]], str(got))
	_cat()
	player.penguin_begin()
	player.mix_pick = 0
	player.splashed(IDs.I.SAND_POTION, null)
	player.penguin_t = 5.0
	player.splashed(IDs.I.ICE_POTION, null)
	ok("знакомое зелье меняет половины местами, и срок идёт заново", player.is_lizard() and player.mix_head == PotionMix.ICE
			and player.form_left() > Balance.PRANK_TIME - 0.5, "тело %d, голова %d, срок %.1f"
			% [player.body_kind(), player.mix_head, player.form_left()])
	_cat()


func _drink() -> void:
	await _stand(HERO)
	aim(player.global_position + Vector2(60.0, -60.0))
	player.mix_pick = 0
	_hand(IDs.I.ICE_POTION, 2)
	await _rmb()
	var alone: bool = player.is_penguin() and player.mix_head == 0
	UI.hud.clear_notes()
	await _rmb()
	ok("такое же зелье пингвин не пьёт: цело, сказано взять другое", alone and player.mix_head == 0
			and player.inv.count_of(IDs.I.ICE_POTION) == 1 and note_has("Возьми другое"), _notes())
	_take_all()
	_hand(IDs.I.SAND_POTION, 1)
	player.penguin_t = 7.0
	UI.hud.clear_notes()
	await _rmb()
	ok("другое зелье пьётся и смешивается: тирекспингвин, срок заново, это не чары", player.is_penguin()
			and player.mix_head == PotionMix.TREX and player.inv.count_of(IDs.I.SAND_POTION) == 0 and not player.cursed()
			and player.form_left() > Balance.POTION_TIME - 1.5, "срок %.1f" % player.form_left())
	ok("сказано, кем стал и что это даёт", note_has("тирекспингвин") and note_has("Чуешь кости"), _notes())
	# Зал без выхода — «яма», и плашка говорит, как вылезти: строку смеси спрашиваем саму.
	var line: String = UI.hud._form_line("")
	ok("плашка называет смесь и считает секунды", line.contains("тирекспингвин")
			and line.contains("%d с" % ceili(player.form_left())), line)
	await _stand(HERO)
	player.ball_begin()
	_hand(IDs.I.FOREST_POTION, 1)
	await wait(0.3)
	await _rmb()
	# Держит правую кнопку дальше: это всё то же нажатие, второе зелье само не пьётся.
	_hand(IDs.I.MOUNTAIN_POTION, 2)
	await wait(0.2)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.8)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("удержание правой кнопки пьёт одно зелье, а не всю стопку", player.inv.count_of(IDs.I.MOUNTAIN_POTION) == 1
			and player.mix_head == PotionMix.MOLE, "осталось %d" % player.inv.count_of(IDs.I.MOUNTAIN_POTION))
	player._set_head(PotionMix.SQUIRREL)
	ok("и мячик без лапок второе зелье выпьет: белкомячик", player.is_ball() and player.mix_head == PotionMix.SQUIRREL
			and player.inv.count_of(IDs.I.FOREST_POTION) == 0, "тело %d, голова %d" % [player.body_kind(), player.mix_head])
	_take_all()
	await _stand(HERO)


# ------------------------------------------------------------------ ПОДАРКИ ГОЛОВ

func _gifts() -> void:
	# Мышь: тени не замечают.
	await _stand(HERO)
	player.mole_begin()
	var seen: bool = not player.unseen()
	player._set_head(PotionMix.MOUSE)
	ok("голова мыши: тени крота не замечают", seen and player.unseen())
	# Мячик: прыжок выше.
	await _stand(HERO)
	player.mole_begin()
	var low: float = await _jump_peak()
	await _stand(HERO)
	player.mole_begin()
	player._set_head(PotionMix.BALL)
	var high: float = await _jump_peak()
	ok("голова мячика: прыжок выше раза в полтора", high > low * 1.4, "%.0f → %.0f px" % [low, high])
	# Улитка: падает мягко.
	var hurt: float = await _fall(0)
	var soft: float = await _fall(PotionMix.SNAIL)
	ok("голова улитки: с высоты падает мягко, а без неё — ушибся", hurt > 0.0 and is_zero_approx(soft),
			"урон %.1f и %.1f" % [hurt, soft])
	# Крот и тирекс: руда и кости в тумане.
	await _stand(HERO)
	var ore: Vector2i = Vector2i(_x0 + HERO, _row + 9)
	var bone: Vector2i = Vector2i(_x0 + HERO + 2, _row + 9)
	World.set_tile(ore.x, ore.y, IDs.T.SULFUR_ORE)
	World.set_tile(bone.x, bone.y, IDs.T.FOSSIL)
	_hide([ore, bone])
	player.penguin_begin()
	await wait(0.8)
	var dark: bool = not World.is_explored(ore) and not World.is_explored(bone)
	player._set_head(PotionMix.MOLE)
	var ore_seen: bool = await wait_until(func() -> bool: return World.is_explored(ore), 1.5)
	var only_ore: bool = not World.is_explored(bone)
	player._set_head(PotionMix.TREX)
	var bone_seen: bool = await wait_until(func() -> bool: return World.is_explored(bone), 1.5)
	ok("голова крота чует руду сквозь камень, голова тирекса — кости", dark and ore_seen and only_ore and bone_seen,
			"туман %s, руда %s, только руда %s, кости %s" % [dark, ore_seen, only_ore, bone_seen])
	# Пингвин: воздух под водой.
	await _stand(HERO)
	var lost: float = await _air_lost(0)
	var kept: float = await _air_lost(PotionMix.ICE)
	ok("голова пингвина: под водой воздух не кончается", lost > 0.5 and is_zero_approx(kept),
			"ушло воздуха %.1f и %.1f" % [lost, kept])
	await _lava()
	await _food()


func _lava() -> void:
	await _stand(HERO)
	_take_all()
	player.mole_begin()
	player.mix_pick = 0
	player.splashed(IDs.I.FIRE_POTION, null)
	_in_pit(LAVA_FROM)
	player.invuln = 0.0
	var hp0: float = player.hp
	await wait(1.0)
	ok("голова саламандры: крот в лаве цел", player.is_mole() and player.touches_lava() and is_equal_approx(player.hp, hp0),
			"здоровье %.1f → %.1f" % [hp0, player.hp])
	player.mole_t = 0.2
	await wait(1.0)
	ok("срок вышел посреди лавы — чары ждут берега", player.is_mole() and player.mix_head == PotionMix.FIRE
			and is_equal_approx(player.hp, hp0), "срок %.2f" % player.form_left())
	_hand(IDs.I.CURE_CANDY, 1)
	UI.hud.clear_notes()
	await _rmb()
	ok("«Расколдунчик» в лаве не съесть: сперва на берег", player.is_mole() and player.inv.count_of(IDs.I.CURE_CANDY) == 1
			and note_has("выберись из лавы"), _notes())
	player.splashed(IDs.I.ICE_POTION, null)
	ok("другое зелье посреди лавы голову саламандры не снимает", player.lavaproof(),
			"тело %d, голова %d" % [player.body_kind(), player.mix_head])
	player.invuln = 1.0e9
	stand_at_cell(Vector2i(_x0 + HERO, _row - 1))
	var left: bool = await _short_end()
	ok("вышел на берег — чары спали, он котик", left and player.mix_head == 0)
	_take_all()


func _food() -> void:
	await _stand(HERO)
	var food: Plant = World.add_planted("boletus", _x0 + HERO + 9, _row, Plant.BORN_GROWN)
	player.mole_begin()
	player._set_head(PotionMix.SQUIRREL)
	var smelled: bool = await wait_until(func() -> bool: return player.squirrel_seen.has(food), 1.5)
	ok("голова белки: шишки и грибы вокруг видно", smelled)
	await _stand(HERO)


# ------------------------------------------------------------------ НОРКА

func _tight() -> void:
	await _stand(HERO)
	player.mouse_begin()
	for x in range(HERO - 2, HERO + 3):
		World.set_tile(_x0 + x, _row - 2, IDs.T.STONE)
	await wait(0.2)
	var heads: bool = not player.cat_fits()
	for i in 12:
		player._set_head(0)
		player.mix_pick = -1
		player.splashed(IDs.I.ICE_POTION, null)
		heads = heads and player.is_mouse() and player.mix_head == PotionMix.ICE
	ok("мышка в норке: телу пингвина тесно, меняется только голова", heads,
			"тело %d, голова %d" % [player.body_kind(), player.mix_head])
	for x in range(HERO - 2, HERO + 3):
		World.set_tile(_x0 + x, _row - 2, IDs.T.AIR)
	await _stand(HERO)


# ------------------------------------------------------------------ РАСКОЛДУНЧИК

func _digs_only_cursed() -> void:
	await _stand(HERO)
	_take_all()
	_dirt_wall()
	player.mouse_begin()
	select_empty_slot()
	aim(_wall_at(0))
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(1.5)
	release_mouse(MOUSE_BUTTON_LEFT)
	ok("мышка от выпитого зелья не копает (контроль)", World.get_tile(_x0 + HERO + 2, _row - 1) == IDs.T.DIRT)
	ok("рецепта «Расколдунчика» у незаколдованного нет", _cure_recipes().is_empty()
			and not UI.hud.recipe_goals().has(IDs.I.CURE_CANDY))


func _cure() -> void:
	await _stand(HERO)
	_take_all()
	_dirt_wall()
	await wait(0.3)
	# Камня вокруг полно, но он уже в рюкзаке: просить надо то, чего у героя нет.
	_give(IDs.I.STONE, 10)
	UI.hud.clear_notes()
	player.mix_pick = 0
	player.splashed(IDs.I.MOUSE_POTION, null)
	ok("просят то, что лежит рядом и чего в рюкзаке нет: глину из земли, а не камень", player.cure_item == IDs.I.CLAY,
			DB.item_name(player.cure_item))
	ok("сказано, что накопать и что сделать", note_has("Расколдунчик") and note_has("лин") and note_has("×%d" % Balance.CURE_PARTS), _notes())
	select_empty_slot()
	await wait(0.4)
	ok("плашка: «накопай» со счётом", UI.hud.hint_text.contains("накопай") and UI.hud.hint_text.contains("0/%d" % Balance.CURE_PARTS),
			UI.hud.hint_text)
	var recipes: Array = _cure_recipes()
	ok("рецепт «Расколдунчика» открыт один — из этой породы, и он первый в рюкзаке", recipes.size() == 1
			and (recipes[0]["in"] as Dictionary) == {IDs.I.CLAY: Balance.CURE_PARTS} and String(recipes[0]["station"]) == "hand"
			and UI.hud.recipe_goals().front() == IDs.I.CURE_CANDY, str(recipes))
	if recipes.is_empty():
		return
	# Второй раз облили — порода та же: копать заново не надо.
	player.splashed(IDs.I.ICE_POTION, null)
	ok("облили ещё раз — мышка с головой пингвина, а просят всё ту же глину", player.is_mouse()
			and player.mix_head == PotionMix.ICE and player.cure_item == IDs.I.CLAY)
	# Копает сама заколдованная мышка.
	var began: int = Time.get_ticks_msec()
	for k in Balance.CURE_PARTS:
		aim(_wall_at(k))
		press_mouse(MOUSE_BUTTON_LEFT)
		await wait_until(func() -> bool: return World.get_tile(_x0 + HERO + 2, _row - 1 - k) != IDs.T.DIRT, 6.0)
		release_mouse(MOUSE_BUTTON_LEFT)
		await wait(0.1)
	hold(KEY_D)
	var dug: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.CLAY) >= Balance.CURE_PARTS, 5.0)
	release(KEY_D)
	ok("заколдованная мышка копает: три глины в рюкзаке", dug and player.is_mouse(), "глины %d, за %.1f с"
			% [player.inv.count_of(IDs.I.CLAY), float(Time.get_ticks_msec() - began) / 1000.0])
	if not dug:
		_give(IDs.I.CLAY, Balance.CURE_PARTS)
	select_empty_slot()
	await wait(0.4)
	ok("плашка: «открой рюкзак и сделай»", UI.hud.hint_text.contains("Открой рюкзак"), UI.hud.hint_text)
	InvOps.do_craft(player, recipes[0], null)
	var made: bool = player.inv.count_of(IDs.I.CURE_CANDY) == 1 and player.inv.count_of(IDs.I.CLAY) == 0
	await wait(0.1)
	_select_other()
	await wait(0.4)
	ok("сделал лапками; плашка: «возьми в лапу и съешь»", made and UI.hud.hint_text.contains("в лапу"), UI.hud.hint_text)
	_select(IDs.I.CURE_CANDY)
	await wait(0.4)
	ok("в лапе — плашка «съесть»", UI.hud.hint_text.contains("съесть «Расколдунчик»"), UI.hud.hint_text)
	UI.hud.clear_notes()
	var cures0: int = player.cures
	aim(player.global_position + Vector2(200.0, -90.0))
	await _rmb()
	ok("съел — снова котик: ни чар, ни головы, «Расколдунчик» потрачен", not player.transformed() and not player.cursed()
			and player.mix_head == 0 and player.cures == cures0 + 1 and player.inv.count_of(IDs.I.CURE_CANDY) == 0
			and player.net_form() == 0 and note_has("Чары рассеялись"), _notes())
	ok("расколдовался — рецепта снова нет", _cure_recipes().is_empty())
	_take_all()


## Чего просят, если рядом нет ничего подходящего или всё уже есть.
func _picks() -> void:
	_cat()
	_take_all()
	_give(IDs.I.STONE, 10)
	_give(IDs.I.CLAY, 10)
	player.splashed(IDs.I.CITY_POTION, null)
	ok("всё, что рядом, в рюкзаке уже есть — просят из того, что рядом", [IDs.I.STONE, IDs.I.CLAY].has(player.cure_item),
			DB.item_name(player.cure_item))
	_cat()
	_take_all()


func _fades() -> void:
	await _stand(HERO)
	player.mix_pick = 1
	player.penguin_begin()
	player.splashed(IDs.I.FOREST_POTION, null)
	var mixed: bool = player.is_squirrel() and player.mix_head == PotionMix.ICE
	player.squirrel_t = 0.3
	var over: bool = await wait_until(func() -> bool: return not player.transformed(), 2.0)
	await wait(0.1)
	ok("не съел — чары прошли сами: котик, головы нет", mixed and over and not player.cursed() and player.mix_head == 0)


func _kept() -> void:
	await _stand(HERO)
	player.penguin_begin()
	player.mix_pick = 0
	player.splashed(IDs.I.SAND_POTION, null)
	player.cure_item = IDs.I.SAND
	player.penguin_t = 61.0
	var saved: Dictionary = player.save_state()
	_cat()
	player.cure_item = 0
	player.load_state(saved)
	ok("сохранение: тирекспингвином записался — им и загрузился, с чарами, сроком и той же породой", player.is_penguin()
			and player.mix_head == PotionMix.TREX and player.cursed() and player.cure_item == IDs.I.SAND
			and absf(player.form_left() - 61.0) < 0.2, "срок %.1f" % player.form_left())
	_cat()
	player.load_state({"pos": player.global_position})
	ok("старая запись героя читается: он котик без чар", not player.transformed() and not player.cursed() and player.mix_head == 0)
	player.invuln = 1.0e9


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _cat() -> void:
	player._reset_forms()
	player.bird_end()
	player._prank_tick()


func _stand(col: int) -> void:
	clear_input()
	_cat()
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	player.air = player.max_air()
	stand_at_cell(Vector2i(_x0 + col, _row - 1))
	player.vel = Vector2.ZERO
	player.on_ground = false
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.15)


## Середина ямы (from — её левый край), на три клетки ниже пола.
func _in_pit(from: int) -> void:
	clear_input()
	player.global_position = Vector2(float((_x0 + from + PIT_WIDE / 2) * World.TILE), float((_row + 2) * World.TILE) + 8.0)
	player.vel = Vector2.ZERO


func _short_end() -> bool:
	return await wait_until(func() -> bool: return player.form_left() <= 0.0 or _tick_down(), 3.0)


## Подтолкнуть срок к концу, каким бы ни было тело.
func _tick_down() -> bool:
	if player.form_left() > 0.3:
		player._become(player.body_kind(), 0.2)
	return false


func _air_lost(head: int) -> float:
	_cat()
	player.mole_begin()
	player._set_head(head)
	_in_pit(WATER_FROM)
	player.air = player.max_air()
	hold(KEY_S)
	await wait(2.0)
	release(KEY_S)
	var lost: float = player.max_air() - player.air
	await _stand(HERO)
	return lost


func _jump_peak() -> float:
	var from: float = player.global_position.y
	var peak: Array = [from]
	hold(KEY_SPACE)
	await wait_until(func() -> bool:
		peak[0] = minf(float(peak[0]), player.global_position.y)
		return player.vel.y > 0.0 and player.global_position.y < from - 4.0, 2.0)
	release(KEY_SPACE)
	return from - float(peak[0])


## Урон от падения крота с потолка зала.
func _fall(head: int) -> float:
	await _stand(HERO)
	player.mole_begin()
	player._set_head(head)
	stand_at_cell(Vector2i(_x0 + HERO, _row - HIGH + 1))
	player.vel = Vector2.ZERO
	player.on_ground = false
	player.invuln = 0.0
	var hp0: float = player.hp
	await wait(0.2)
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	await wait(0.05)
	var lost: float = hp0 - player.hp
	player.invuln = 1.0e9
	return lost


func _hide(cells: Array) -> void:
	for c in cells:
		var cell: Vector2i = c
		World.explored[cell.y * World.W + cell.x] = 0


## Столбик земли в двух клетках перед героем.
func _dirt_wall() -> void:
	for k in Balance.CURE_PARTS:
		World.set_tile(_x0 + HERO + 2, _row - 1 - k, IDs.T.DIRT)


func _wall_at(k: int) -> Vector2:
	return Vector2(float((_x0 + HERO + 2) * World.TILE) + 8.0, float((_row - 1 - k) * World.TILE) + 8.0)


func _cure_recipes() -> Array:
	return DB.recipes.filter(func(r: Dictionary) -> bool:
		return int(r["out"]) == IDs.I.CURE_CANDY and DB.recipe_unlocked(r, player))


func _give(id: int, n: int) -> void:
	player.inv.slots[empty_slot()] = ItemStack.new(id, n)


func _hand(id: int, n: int) -> void:
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(id, n)
	player.inv.selected = slot


func _select(id: int) -> void:
	for i in player.inv.hotbar_size:
		if player.inv.slots[i].id == id:
			player.inv.selected = i
			return


## Лапа — не с «Расколдунчиком».
func _select_other() -> void:
	for i in player.inv.hotbar_size:
		if player.inv.slots[i].id != IDs.I.CURE_CANDY:
			player.inv.selected = i
			return


func _take_all() -> void:
	var ids: Array = PotionMix.CURES.duplicate()
	ids.append(IDs.I.CURE_CANDY)
	ids.append_array(Brew.FLASK_POTIONS)
	for id in ids:
		while player.inv.count_of(int(id)) > 0:
			player.inv.remove_id(int(id), 1)


func _rmb() -> void:
	await wait(0.25)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)
