extends ScenarioBase
## Склянка зелья в жителя (docs/adr/0029-cauldron.md, § 25): в одиночной игре обливать некого — а
## жители Мурграда рядом.
##  * бросил из лапы в жителя — склянка разбилась о него, он мышка и говорит об этом; герой котик, вода
##    не льётся, рыбок и вещей за это нет;
##  * сосед рядом смеётся;
##  * вторая склянка — смесь: «РРРЫ!» и «тирекспингвин»; то же зелье только продлевает чары;
##  * номер склянки выбирает половину: у хоста и клиента — одну, а от склянки к склянке — разные;
##  * все восемь зелий и все пары: кукла — то, что надо, имя в реплике на шести языках;
##  * брызги — рядом; в трёх клетках — нет; склянка воды жителя не трогает;
##  * метка задания и разговор по E — как были;
##  * срок вышел — снова котик, кукла убрана;
##  * горожанин и Пушок-сосед превращаются тоже; ночью горожанин дома — его не задеть; хозяина дома,
##    который принимает гостя, — тоже;
##  * у клиента марионетка склянки ждёт у жителя, а не пролетает сквозь него.

var _cat: VillageCat = null


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	await wait(0.3)
	NpcSpell.pick = -1
	ok("в мире есть жители", World.village_npcs.size() >= 3)
	if World.village_npcs.size() < 3:
		finish()
		return
	_cat = World.village_npcs[0]
	await _throw()
	await _laugh()
	await _mix()
	_choice()
	await _pairs()
	await _near_only()
	await _talks()
	await _ends()
	await _others()
	await _puppet()
	_clean()
	player.invuln = 0.0
	finish()


# ------------------------------------------------------------------ БРОСОК

func _throw() -> void:
	_take_flasks()
	# Герой в четырёх клетках слева от жителя, между ними пусто.
	var feet: float = _cat.home.y + 11.0
	var row: int = int(floor((feet + 1.0) / World.TILE))
	var from: int = int(floor(_cat.home.x / World.TILE)) - 5
	for x in range(from, from + 6):
		World.set_tile(x, row, IDs.T.STONE)
		for up in range(1, 6):
			World.set_tile(x, row - up, IDs.T.AIR)
	player.global_position = Vector2(float((from + 1) * World.TILE), feet - 11.0)
	player.vel = Vector2.ZERO
	await wait(0.5)
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.FLASK_MOUSE, 2)
	player.inv.selected = slot
	aim(_cat.global_position)
	var told: bool = await wait_until(func() -> bool: return UI.hud.hint_text.contains("или жителя"), 1.5)
	ok("склянка в лапе, курсор на жителе — подсказка зовёт облить его, даже у двери дома", told, UI.hud.hint_text)
	var broke: int = WaterFlask.shattered
	var poured: int = WaterFlask.poured
	var fish: int = Game.wallet()
	aim(_cat.global_position)
	await wait(0.2)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)
	var hit: bool = await wait_until(func() -> bool: return WaterFlask.shattered > broke, 3.0)
	ok("бросил в жителя — склянка разбилась о него, вода не льётся", hit and WaterFlask.poured == poured
			and WaterFlask.last_at.distance_to(_cat.global_position) < 24.0,
			"в %.0f px" % WaterFlask.last_at.distance_to(_cat.global_position))
	ok("житель — мышка, герой — котик, склянка одна", _is(_cat, PotionMix.MOUSE, 0) and not player.transformed()
			and player.inv.count_of(IDs.I.FLASK_MOUSE) == 1, _state(_cat))
	ok("житель говорит, кем стал", _cat.say_t > 0.0 and _cat.say_text.contains("мышка"), _cat.say_text)
	ok("награды за это нет", Game.wallet() == fish)
	_take_flasks()


func _laugh() -> void:
	_clean()
	var near: VillageCat = World.village_npcs[1]
	var far: Vector2 = near.position
	for n in World.village_npcs:
		n.say_t = 0.0
	near.position = _cat.position + Vector2(40.0, 0.0)
	var laughed: int = NpcSpell.laughs
	_splash_on(_cat, IDs.I.CITY_POTION)
	# Брызги достают на PRANK_SPLASH: сосед в 40 px сух.
	var dry: bool = near.spell == null
	var heard: bool = await wait_until(func() -> bool: return NpcSpell.laughs > laughed, 4.0)
	ok("сосед видел и смеётся", dry and heard and _anyone_said("мячик", _cat))
	near.position = far


# ------------------------------------------------------------------ СМЕСЬ

func _mix() -> void:
	_clean()
	_splash_on(_cat, IDs.I.ICE_POTION)
	NpcSpell.pick = 0
	_splash_on(_cat, IDs.I.SAND_POTION)
	ok("вторая склянка — житель тирекспингвин и рычит", _is(_cat, PotionMix.ICE, PotionMix.TREX)
			and _cat.say_text.contains("РРРЫ") and _cat.say_text.contains("тирекспингвин"), "%s «%s»" % [_state(_cat), _cat.say_text])
	_clean()
	_splash_on(_cat, IDs.I.ICE_POTION)
	NpcSpell.pick = 1
	_splash_on(_cat, IDs.I.SAND_POTION)
	ok("или пингвинотирекс", _is(_cat, PotionMix.TREX, PotionMix.ICE) and _cat.say_text.contains("пингвинотирекс"), _state(_cat))
	NpcSpell.pick = -1
	_clean()
	_splash_on(_cat, IDs.I.ICE_POTION)
	_cat.spell.left = 5.0
	_splash_on(_cat, IDs.I.ICE_POTION)
	ok("то же зелье продлевает чары", _is(_cat, PotionMix.ICE, 0) and _cat.spell.left > Balance.NPC_SPELL_TIME - 0.5)
	await wait(0.1)


## Половину выбирает номер склянки: он у хоста и клиента один.
func _choice() -> void:
	var heads: int = 0
	var same: bool = true
	for id in range(1, 41):
		var got: Array = []
		for again in 2:
			_clean()
			_cat_spell(id, IDs.I.ICE_POTION)
			_cat_spell(id, IDs.I.SAND_POTION)
			got.append([_cat.spell.body_kind, _cat.spell.head_kind])
		same = same and got[0] == got[1]
		if got[0] == [PotionMix.ICE, PotionMix.TREX]:
			heads += 1
	ok("одна и та же склянка у хоста и клиента смешивает одинаково, разные — по-разному", same and heads > 8 and heads < 32,
			"тирекспингвинов %d из 40" % heads)
	_clean()


func _pairs() -> void:
	var bad: Array = []
	var mute: Array = []
	var was: String = TranslationServer.get_locale()
	for body in range(1, PotionMix.COUNT + 1):
		_clean()
		_splash_on(_cat, PotionMix.potion_of(body))
		if not _is(_cat, body, 0):
			bad.append(str(body))
		for head in range(1, PotionMix.COUNT + 1):
			if head == body:
				continue
			_clean()
			NpcSpell.pick = 0
			_splash_on(_cat, PotionMix.potion_of(body))
			_splash_on(_cat, PotionMix.potion_of(head))
			if not _is(_cat, body, head):
				bad.append("%d+%d: %s" % [body, head, _state(_cat)])
		await wait(0.05)   # каждую форму кукла хотя бы раз рисует
	for locale in ["ru", "en", "es", "id", "pt", "tr"]:
		TranslationServer.set_locale(locale)
		_clean()
		for potion in [IDs.I.ICE_POTION, IDs.I.SAND_POTION]:
			_splash_on(_cat, potion)
			var word: String = _cat.spell.form_word()
			if word == "" or not _cat.say_text.contains(word) or _cat.say_text.contains("{") \
					or (locale != "ru" and RegEx.create_from_string("[А-Яа-я]").search(_cat.say_text) != null):
				mute.append("%s: %s" % [locale, _cat.say_text])
	TranslationServer.set_locale(was)
	NpcSpell.pick = -1
	ok("все восемь зелий и все 56 смесей на жителе — те, что надо", bad.is_empty(), str(bad))
	ok("кем он стал, житель говорит на всех шести языках", mute.is_empty(), str(mute))
	_clean()


# ------------------------------------------------------------------ ПРАВИЛА

func _near_only() -> void:
	_clean()
	var before: int = NpcSpell.turns
	NpcSpell.splash(_cat.global_position + Vector2(0.0, -48.0), IDs.I.MOUSE_POTION, 1)
	ok("в трёх клетках брызги жителя не берут", NpcSpell.turns == before and _cat.spell == null)
	var water: WaterFlask = WaterFlask.new()
	ok("склянка воды жителя не трогает", not water._on_cat(_cat.global_position))
	water.free()
	_cat._at_home_inside = true
	var safe: bool = NpcSpell.cat_at(_cat.global_position) == null
	_cat._at_home_inside = false
	ok("хозяина, который принимает гостя дома, не облить", safe and NpcSpell.cat_at(_cat.global_position) != null)


func _talks() -> void:
	_clean()
	player.global_position = _cat.global_position + Vector2(-14.0, 0.0)
	player.vel = Vector2.ZERO
	await wait(0.4)
	var mark: String = _cat.marker
	_splash_on(_cat, IDs.I.MUSHROOM_POTION)
	await wait(0.4)
	var tg: Dictionary = player._village_target(_cat.global_position)
	ok("заколдованный житель — всё тот же: метка задания та же, E — разговор с ним", _cat.marker == mark
			and tg.get("node") == _cat, "«%s» → «%s»" % [mark, _cat.marker])
	var told: String = _cat.say_text
	player._talk_to({"kind": Player.ET_CAT, "node": _cat, "npc": _cat.index, "pos": _cat.global_position})
	await wait(0.2)
	ok("и отвечает по делу", _cat.say_text != told and _cat.say_text != "", _cat.say_text)


func _ends() -> void:
	_clean()
	var kids: int = _cat.get_child_count()
	_splash_on(_cat, IDs.I.FOREST_POTION)
	_cat.spell.left = 0.2
	var over: bool = await wait_until(func() -> bool: return _cat.spell == null, 2.0)
	await wait(0.1)
	ok("срок вышел — снова котик и рад этому, куклы нет", over and _cat.get_child_count() == kids
			and (_cat.say_text.contains("котик") or _cat.say_text.contains("понравилось")), _cat.say_text)


# ------------------------------------------------------------------ ДРУГИЕ КОТЫ

func _others() -> void:
	var at: Vector2 = _cat.home
	var walker: CityCat = CityCat.create(3, 77, at.x - 8.0, at.x + 8.0, at.y)
	World.add_world_node(walker)
	World.village_decor.append(walker)
	await wait(0.1)
	_splash_on(walker, IDs.I.MOUNTAIN_POTION)
	ok("горожанин превращается тоже", _is(walker, PotionMix.MOLE, 0) and walker.say_t > 0.0)
	walker.spell._end()
	walker.visible = false
	ok("горожанина, который ночью дома, не облить", NpcSpell._cats().find(walker) < 0)
	World.village_decor.erase(walker)
	walker.queue_free()
	var pal: YardNeighbour = World.yard_neighbour
	if pal != null and is_instance_valid(pal) and pal.visible:
		_splash_on(pal, IDs.I.ICE_POTION)
		ok("Пушок-сосед — пингвин и проснулся", _is(pal, PotionMix.ICE, 0) and pal.awake and pal.say_text.contains("пингвин"), pal.say_text)
		await wait(0.2)
		pal.spell._end()
	_clean()


## Склянка у клиента — марионетка: летит сама, пока хост не скажет, что разбилась.
func _puppet() -> void:
	_clean()
	await wait(0.1)
	var f: WaterFlask = WaterFlask.puppet(_cat.global_position + Vector2(-70.0, -4.0), 9)
	f.potion = IDs.I.FIRE_POTION
	World.add_world_node(f)
	f.global_position = _cat.global_position + Vector2(-40.0, -4.0)
	f.vel = Vector2(320.0, -40.0)
	await wait(0.6)
	ok("марионетка склянки ждёт у жителя", absf(f.global_position.x - _cat.global_position.x) < 14.0,
			"в %.0f px" % (f.global_position.x - _cat.global_position.x))
	ok("сама она никого не превращает: разбивает её хост", _cat.spell == null)
	f.queue_free()


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _splash_on(cat: Node2D, potion: int) -> void:
	_drop_all_but(cat)
	NpcSpell.splash(cat.global_position, potion, 1)
	_drop_all_but(cat)


## Склянка номер id — на жителя.
func _cat_spell(id: int, potion: int) -> void:
	NpcSpell._on(_cat).turn(PotionMix.kind_of(potion), id)


## Соседи могли стоять рядом и попасть под брызги: проверяем одного.
func _drop_all_but(cat: Node2D) -> void:
	for n in World.village_npcs + World.village_decor:
		if is_instance_valid(n) and n != cat and n.get("spell") != null:
			_drop(n)


func _drop(cat: Node2D) -> void:
	var s: NpcSpell = cat.get("spell")
	if s == null:
		return
	cat.set("spell", null)
	cat.remove_child(s)
	s.free()


func _clean() -> void:
	_drop_all_but(null)


func _is(cat: Node2D, body: int, head: int) -> bool:
	var s: NpcSpell = cat.get("spell")
	return s != null and s.body_kind == body and s.head_kind == head and s.doll.body_kind() == body and s.doll.mix_head == head \
			and s.left > Balance.NPC_SPELL_TIME - 3.0


func _state(cat: Node2D) -> String:
	var s: NpcSpell = cat.get("spell")
	return "котик" if s == null else "тело %d, голова %d, кукла %d и %d" % [s.body_kind, s.head_kind, s.doll.body_kind(), s.doll.mix_head]


func _anyone_said(word: String, but: Node2D) -> bool:
	for n in World.village_npcs:
		if n != but and n.say_t > 0.0 and String(n.say_text).contains(word):
			return true
	return false


func _take_flasks() -> void:
	while player.inv.count_of(IDs.I.FLASK_MOUSE) > 0:
		player.inv.remove_id(IDs.I.FLASK_MOUSE, 1)
