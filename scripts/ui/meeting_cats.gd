extends RefCounted
## «Точка сбора». Семеро прилетели в одежде своего края. На груди у каждого
## бубенчик цвета его огонька в телескопе. Номер места — как у RollCall.

const Mood = preload("res://scripts/core/cat_mood.gd")
const COATS: Array[int] = [2, 10, 4, 13, 8, 5, 9]
const KITTEN_SCALE := 0.68
## Друзья по сети — после котёнка (-2) и своего котика (-1): -3, -4, …
const MATE := -3


## У Avatar начало в центре тела, у острова — под лапками. Взрослый
## помещается в 24 × 39 px с поднятой лапой и колпачком Ёлочного леса.
static func draw(c: Control, seat: int, feet: Vector2, scale_px: float, facing: int,
		walking: bool, wave: bool, t: float, expression: int = Mood.NONE, mate: Player = null) -> void:
	var look: int = Profile.DEFAULT_LOOK
	var zoom := scale_px
	var state := {"shadow": false}
	if seat == -2:
		# Маленький, с ночной шёрсткой в золотых крапинках, без рюкзака.
		look = Profile.Look.pack(PackedInt32Array([12, Avatar.CAT_HEAD0, 2, 3]))
		zoom *= KITTEN_SCALE
	elif seat < 0:
		var hero := (Game.local_player if mate == null else mate) as Player
		if is_instance_valid(hero):
			look = hero.look
			state["stitch"] = hero._chest_runs
			state["hat_stitch"] = hero._hat_runs
	else:
		var land := RollCall.land_at(seat)
		# Окрасы различны и остаются при своих хозяевах после полёта
		# и смены языка. Случайные числа мира для этого не расходуем.
		var seed_home: int = Game.voyage.home_seed
		var coat: int = COATS[posmod(seed_home + seat, COATS.size())]
		var head := Avatar.CAT_HEAD0 + posmod((seed_home >> 4) + land, 4)
		look = Profile.Look.pack(PackedInt32Array([coat, head, 2, seat % 4]))
		state["outfit"] = BiomeStyle.outfit(SevenLetters.LANDS[land])
		state["tint"] = RollCall.tone(seat)
		state["tint_k"] = 0.15
	var phase := float(posmod(seat + 2, 13)) * 1.7
	var breath := 0.0 if GlitchFx.calm else t + phase
	var moving := walking and not GlitchFx.calm
	var step := t * (16.0 if seat == -2 else 11.0) + phase if moving else 0.0
	var lay := Avatar.layout(look, facing, step, breath, 1.0 if moving else 0.0, false, wave)
	if wave:
		# Раскладка общая для всех котиков с такой позой. Меняем только
		# копию, чтобы игрок в мире не взмахивал лапой вместо копки.
		lay = lay.duplicate()
		var shoulder: float = lay["torso"].position.y
		var lift := 1.0 if GlitchFx.calm else roundf(sin(t * 9.0 + phase))
		lay["arm"] = Avatar.mirror(Rect2(3, shoulder + 1, 6, 2), facing)
		lay["glove"] = Avatar.mirror(Rect2(8, shoulder - 1 - lift, 3, 4), facing)
	state["breath"] = breath
	c.draw_set_transform((feet - Vector2(0, 11 * zoom)).round(), 0.0, Vector2.ONE * zoom)
	Avatar.draw(c, lay, look, state)
	if seat >= 0:
		var bell: Vector2 = lay["chest_led"].position
		c.draw_rect(Rect2(bell - Vector2(2, 1), Vector2(5, 5)), Avatar.OUTLINE)
		c.draw_rect(Rect2(bell - Vector2(1, 0), Vector2(3, 3)), state["tint"])
		c.draw_rect(Rect2(bell - Vector2(1, 0), Vector2.ONE), Color.WHITE)
	if not GlitchFx.calm and lay.has("cat"):
		if expression == Mood.NONE and fposmod(t + phase, 4.7) < 0.12:
			expression = Mood.BLINK
		if expression != Mood.NONE:
			var fur: Color = Avatar.cat_coat(look)["base"]
			if seat >= 0:
				fur = fur.lerp(state["tint"], state["tint_k"])
			var outfit: Dictionary = state.get("outfit", {})
			Mood.draw(c, lay, fur, facing, expression, outfit.get("face", "") == "respirator")
	c.draw_set_transform(Vector2.ZERO)
