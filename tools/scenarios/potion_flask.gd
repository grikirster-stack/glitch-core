extends ScenarioBase
## Розыгрыш: склянка зелья (docs/adr/0029-cauldron.md, § 19, этап К4): зелье края перелить в пустую
## склянку и бросить в друга — брызги заколдуют того, кого задели. Как расколдоваться и что выходит
## из двух зелий — сценарий potion_mix (§ 24).
##  * восемь склянок — по зелью каждого края: бросают, как склянку воды; описание с тем, кем станет
##    облитый, «где взять» и шаги с «Расколдунчиком»; не еда, в лавках и на прилавке их нет;
##  * рецепт «зелье + пустая склянка» в разделе «Хозяйство»: строка появляется с самим зельем, а не
##    с пустой склянкой; из зелья и склянки в рюкзаке выходит склянка зелья;
##  * склянка зелья в лапе — подсказка «облить друга»;
##  * бросил в друга — склянка разбилась о него, друг — мышка на Balance.PRANK_TIME секунд, вода не
##    льётся, бросивший не превратился, склянка ушла из рюкзака;
##  * облили героя — он мышка и слышит, кто его разыграл;
##  * себя брызги не берут; того, кто уже под этим зельем, — тоже;
##  * брызги — не дальше Balance.PRANK_SPLASH от коробки героя: рядом — превратился, в трёх
##    клетках — нет;
##  * каждое из восьми зелий — своё превращение, срок — у чар свой (страховка);
##  * по сети: в строке склянки — что в ней (байт цветов), у марионетки брызги того же цвета; форма
##    облитого — с битом «заколдован», у владельца срок чар, у выпитого — срок зелья;
##  * срок вышел — снова котик; следующее выпитое зелье — на полный срок.
## Зал вырезан в камне в глубине: длинный ровный пол.

const WIDTH: int = 40
const HERO: int = 6
## Кем становится облитый каждым зельем: слово в описании склянки.
const FORMS: Dictionary = {IDs.I.MOUSE_POTION: "мышку", IDs.I.FIRE_POTION: "саламандру",
		IDs.I.ICE_POTION: "пингвина", IDs.I.MOUNTAIN_POTION: "крота", IDs.I.MUSHROOM_POTION: "улитку",
		IDs.I.CITY_POTION: "мячик", IDs.I.FOREST_POTION: "белку", IDs.I.SAND_POTION: "ящерицу"}

var _x0: int = 0
var _row: int = 0
var _friends: Array = []


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	_x0 = World.W / 2 - 140
	_row = World.surface[_x0] + 34
	_build()
	_take_all()
	_items()
	_reveal()
	_craft()
	await _hint()
	await _throw_at_friend()
	await _got_pranked()
	await _not_self()
	await _already()
	await _radius()
	await _each_kind()
	await _net()
	await _ends()
	_free_friends()
	_take_all()
	await _stand(HERO)
	clear_input()
	finish()


func _build() -> void:
	for x in range(_x0 - 4, _x0 + WIDTH + 5):
		for y in range(_row - 10, _row + 5):
			World.set_tile(x, y, IDs.T.STONE)
	for x in range(_x0, _x0 + WIDTH):
		for y in range(_row - 7, _row):
			World.set_tile(x, y, IDs.T.AIR)


# ------------------------------------------------------------------ ПРЕДМЕТЫ

func _items() -> void:
	var bad: Array = []
	for potion in Brew.FLASK_POTIONS:
		var id: int = Brew.flask_of(int(potion))
		if id == 0 or Brew.flask_potion(id) != int(potion) or DB.item_place(id) != "throw:flask" \
				or DB.item_food(id) > 0.0 or not CityShop.deal_of(id).is_empty():
			bad.append(DB.item_name(id))
	ok("восемь склянок — по зелью каждого края: бросают, как склянку воды; не еда и не товар лавки",
			Brew.FLASK_POTIONS.size() == 8 and bad.is_empty() and Brew.flask_potion(IDs.I.FLASK_WATER) == 0
			and Brew.flask_potion(IDs.I.FLASK) == 0, str(bad))
	var sold: bool = false
	for g in Farm.GOODS:
		if Brew.flask_potion(int(g[0])) != 0:
			sold = true
	ok("склянок зелья нет среди товаров прилавка", not sold)
	var notes: Array = []
	for potion in Brew.FLASK_POTIONS:
		var id: int = Brew.flask_of(int(potion))
		var steps: PackedStringArray = ItemNotes.howto(id)
		if not ItemNotes.about(id).contains(String(FORMS[potion])) or not ItemNotes.how_to_get(id).contains("склянка") \
				or steps.size() < 3 or not " ".join(steps).contains("Расколдунчик"):
			notes.append(DB.item_name(id))
	ok("у каждой склянки — кем станет облитый, «где взять» (зелье и склянка) и шаги с «Расколдунчиком»", notes.is_empty(),
			str(notes))
	ok("чары держатся дольше выпитого зелья — на «Расколдунчик» времени хватит, — но проходят и сами",
			Balance.PRANK_TIME > Balance.POTION_TIME and Balance.PRANK_TIME <= 120.0)


func _reveal() -> void:
	var rec: Dictionary = DB.find_recipe_for(IDs.I.FLASK_MOUSE)
	ok("рецепт: мышиное зелье и пустая склянка — склянка мышиного зелья, лапками, раздел «Хозяйство»",
			not rec.is_empty() and (rec["in"] as Dictionary) == {IDs.I.MOUSE_POTION: 1, IDs.I.FLASK: 1}
			and int(rec["amount"]) == 1 and String(rec["station"]) == "hand"
			and int(CraftCats.OF.get(IDs.I.FLASK_MOUSE, -1)) == CraftCats.FARM, str(rec))
	var seen0: Dictionary = player.inv.seen_items.duplicate()
	player.inv.seen_items = {IDs.I.FLASK: true}
	var with_flask: bool = DB.recipe_unlocked(rec, player)
	player.inv.seen_items[IDs.I.MOUSE_POTION] = true
	var with_potion: bool = DB.recipe_unlocked(rec, player)
	var fire_hidden: bool = not DB.recipe_unlocked(DB.find_recipe_for(IDs.I.FLASK_FIRE), player)
	player.inv.seen_items = seen0
	ok("строка рецепта — с самим зельем: одной пустой склянки мало, чужое зелье не открывает",
			not with_flask and with_potion and fire_hidden)


func _craft() -> void:
	_give(IDs.I.MOUSE_POTION, 1)
	_give(IDs.I.FLASK, 1)
	InvOps.do_craft(player, DB.find_recipe_for(IDs.I.FLASK_MOUSE), null)
	ok("из зелья и пустой склянки в рюкзаке — склянка мышиного зелья", player.inv.count_of(IDs.I.FLASK_MOUSE) == 1
			and player.inv.count_of(IDs.I.MOUSE_POTION) == 0 and player.inv.count_of(IDs.I.FLASK) == 0)
	_take_all()


func _hint() -> void:
	await _stand(HERO)
	_hand(IDs.I.FLASK_MOUSE, 3)
	var told: bool = await wait_until(func() -> bool: return UI.hud.hint_text.contains("облить друга"), 1.0)
	ok("склянка зелья в лапе — подсказка «облить друга»", told and UI.hud.hint_text == tr(HUD.HINT_THROW_PRANK),
			"«%s»" % UI.hud.hint_text)


# ------------------------------------------------------------------ БРОСОК

func _throw_at_friend() -> void:
	await _stand(HERO)
	_take_all()
	_hand(IDs.I.FLASK_MOUSE, 3)
	var friend: Player = await _friend(HERO + 5, "Аня")
	var broke0: int = WaterFlask.shattered
	var poured0: int = WaterFlask.poured
	var pranked0: int = WaterFlask.pranked
	aim(friend.global_position)
	await wait(0.2)
	await _rmb()
	var hit: bool = await wait_until(func() -> bool: return WaterFlask.shattered > broke0, 3.0)
	await wait(0.1)
	ok("бросил в друга — склянка разбилась о него, вода не льётся", hit
			and Player.box_of(friend).grow(2.0).has_point(WaterFlask.last_at) and WaterFlask.poured == poured0,
			"разбилась в %s, друг в %s" % [str(WaterFlask.last_at.round()), str(friend.global_position.round())])
	ok("друг — мышка на срок розыгрыша, бросивший — котик, склянка ушла из рюкзака", friend.is_mouse()
			and friend.mouse_t > Balance.PRANK_TIME - 1.0 and friend.mouse_t <= Balance.PRANK_TIME
			and friend.pranks_got == 1 and WaterFlask.pranked == pranked0 + 1 and not player.transformed()
			and player.inv.count_of(IDs.I.FLASK_MOUSE) == 2,
			"мышка %s, срок %.1f, склянок %d" % [friend.is_mouse(), friend.mouse_t, player.inv.count_of(IDs.I.FLASK_MOUSE)])
	ok("в пакетах облитого — форма «мышка» с битом «заколдован»", friend.net_form() == (Player.FORM_MOUSE | NetCodec.FORM_SHORT)
			and friend.prank_short, str(friend.net_form()))
	_free_friends()


func _got_pranked() -> void:
	await _stand(HERO)
	var friend: Player = await _friend(HERO + 5, "Аня")
	UI.hud.clear_notes()
	var flask: WaterFlask = WaterFlask.thrown_by(friend, friend.global_position + Vector2(0.0, -6.0), player.global_position)
	flask.potion = IDs.I.MOUSE_POTION
	World.add_world_node(flask)
	flask.global_position = friend.global_position + Vector2(0.0, -6.0)
	var got: bool = await wait_until(func() -> bool: return player.is_mouse(), 3.0)
	await wait(0.1)
	ok("друг облил героя — герой мышка на срок розыгрыша, друг — нет", got and player.mouse_t <= Balance.PRANK_TIME
			and player.pranks_got >= 1 and not friend.transformed(), "срок %.1f" % player.mouse_t)
	ok("герою сказано, кто его разыграл, чем расколдоваться и когда чары пройдут сами", note_has("Розыгрыш от Аня")
			and note_has("ты мышка") and note_has("Расколдунчик")
			and note_has("через %d с" % int(Balance.PRANK_TIME)), _notes())
	await wait(0.3)
	ok("плашка считает срок чар", absi(_hint_seconds() - ceili(player.mouse_t)) <= 1
			and _hint_seconds() <= int(Balance.PRANK_TIME), UI.hud.hint_text)
	_free_friends()
	await _stand(HERO)


func _not_self() -> void:
	await _stand(HERO)
	_take_all()
	_hand(IDs.I.FLASK_ICE, 2)
	var broke0: int = WaterFlask.shattered
	aim(player.global_position + Vector2(10.0, 12.0))
	await wait(0.2)
	await _rmb()
	var broke: bool = await wait_until(func() -> bool: return WaterFlask.shattered > broke0, 3.0)
	await wait(0.2)
	ok("склянка разбилась у самых лап — себя брызги не берут", broke and WaterFlask.last_at.distance_to(player.global_position) < 40.0
			and not player.transformed() and player.inv.count_of(IDs.I.FLASK_ICE) == 1,
			"разбилась в %.0f px, превращён %s" % [WaterFlask.last_at.distance_to(player.global_position), player.transformed()])


func _already() -> void:
	await _stand(HERO)
	var friend: Player = await _friend(HERO + 5, "Аня")
	friend.snail_begin()
	var pranked0: int = WaterFlask.pranked
	_splash_at(IDs.I.MUSHROOM_POTION, friend.global_position)
	await wait(0.1)
	ok("улитку тем же грибным зельем не заколдовать: она под ним и так", friend.is_snail() and friend.mix_head == 0
			and not friend.cursed() and WaterFlask.pranked == pranked0 and friend.pranks_got == 0)
	_splash_at(IDs.I.MOUSE_POTION, friend.global_position)
	await wait(0.1)
	ok("другое зелье смешалось: и улитка, и мышка разом", WaterFlask.pranked == pranked0 + 1 and friend.cursed()
			and [friend.body_kind(), friend.mix_head] in [[PotionMix.SNAIL, PotionMix.MOUSE],
			[PotionMix.MOUSE, PotionMix.SNAIL]], "тело %d, голова %d" % [friend.body_kind(), friend.mix_head])
	_free_friends()


func _radius() -> void:
	await _stand(HERO)
	var near: Player = await _friend(HERO + 8, "Аня")
	var far: Player = await _friend(HERO + 11, "Боря")
	# Склянка разбилась о пол в полуклетке от ближнего друга.
	var at: Vector2 = near.global_position + Vector2(Player.SIZE.x * 0.5 + 8.0, Player.SIZE.y * 0.5 - 2.0)
	_splash_at(IDs.I.CITY_POTION, at)
	await wait(0.1)
	ok("брызги задели того, кто рядом, а в трёх клетках — нет", near.is_ball() and not far.transformed()
			and Player.box_of(near).grow(Balance.PRANK_SPLASH).has_point(at)
			and not Player.box_of(far).grow(Balance.PRANK_SPLASH).has_point(at))
	_free_friends()


func _each_kind() -> void:
	await _stand(HERO)
	var bad: Array = []
	for potion in Brew.FLASK_POTIONS:
		var friend: Player = await _friend(HERO + 6, "Аня")
		_splash_at(int(potion), friend.global_position)
		await wait(0.05)
		var right: bool = false
		var left: float = 0.0
		match int(potion):
			IDs.I.MOUSE_POTION:
				right = friend.is_mouse()
				left = friend.mouse_t
			IDs.I.FIRE_POTION:
				right = friend.is_salamander()
				left = friend.salamander_t
			IDs.I.ICE_POTION:
				right = friend.is_penguin()
				left = friend.penguin_t
			IDs.I.MOUNTAIN_POTION:
				right = friend.is_mole()
				left = friend.mole_t
			IDs.I.MUSHROOM_POTION:
				right = friend.is_snail()
				left = friend.snail_t
			IDs.I.CITY_POTION:
				right = friend.is_ball()
				left = friend.ball_t
			IDs.I.FOREST_POTION:
				right = friend.is_squirrel()
				left = friend.squirrel_t
			IDs.I.SAND_POTION:
				right = friend.is_lizard()
				left = friend.lizard_t
		if not right or left > Balance.PRANK_TIME or left < Balance.PRANK_TIME - 1.0 or not friend.prank_short:
			bad.append("%s: %.1f" % [DB.item_name(int(potion)), left])
		_free_friends()
	ok("каждое зелье — своё превращение: мышка, саламандра, пингвин, крот, улитка, мячик, белка, ящерица — на срок чар",
			bad.is_empty(), str(bad))


# ------------------------------------------------------------------ СЕТЬ

func _net() -> void:
	var paints: bool = WaterFlask.paint_of(0) == 0 and WaterFlask.potion_of_paint(0) == 0
	for potion in Brew.FLASK_POTIONS:
		paints = paints and WaterFlask.potion_of_paint(WaterFlask.paint_of(int(potion))) == int(potion) \
				and WaterFlask.paint_of(int(potion)) > 0
	var flask: WaterFlask = WaterFlask.thrown_by(player, player.global_position, player.global_position + Vector2(60.0, 0.0))
	flask.potion = IDs.I.ICE_POTION
	var row: Dictionary = flask.net_row()
	var wire: Dictionary = NetCodec.decode_mobs(NetCodec.encode_mobs([], [row]))["stars"][0]
	var puppet: WaterFlask = WaterFlask.puppet(Vector2.ZERO, 7)
	puppet.net_apply(wire)
	ok("по сети в строке склянки — что в ней; у марионетки брызги того же цвета", paints and bool(wire["flask"])
			and puppet.potion == IDs.I.ICE_POTION and puppet.liquid() == DB.item_color(IDs.I.ICE_POTION)
			and WaterFlask.puppet(Vector2.ZERO, 8).liquid() == WaterFlask.WATER, str(wire))
	flask.free()
	puppet.free()
	# Владелец и марионетка: бит «заколдован» — срок чар, без него — срок выпитого зелья.
	await _stand(HERO)
	var own: Dictionary = player.net_own(0, 0, false)
	own["form"] = Player.FORM_BALL | NetCodec.FORM_SHORT
	var back: int = int(NetCodec.decode_own(NetCodec.encode_own(own))["form"])
	player._net_apply_form(back)
	var short_t: float = player.ball_t
	var short_flag: bool = player.prank_short
	player._net_apply_form(0)
	player._net_apply_form(Player.FORM_BALL)
	var full_t: float = player.ball_t
	player._net_apply_form(0)
	ok("форма из пакета с битом «заколдован» — срок чар, без бита — срок зелья",
			back == (Player.FORM_BALL | NetCodec.FORM_SHORT) and is_equal_approx(short_t, Balance.PRANK_TIME) and short_flag
			and is_equal_approx(full_t, Balance.POTION_TIME) and not player.prank_short,
			"с битом %.1f, без %.1f" % [short_t, full_t])
	await _stand(HERO)


func _ends() -> void:
	await _stand(HERO)
	var friend: Player = await _friend(HERO + 5, "Аня")
	UI.hud.clear_notes()
	var flask: WaterFlask = WaterFlask.thrown_by(friend, friend.global_position + Vector2(0.0, -6.0), player.global_position)
	flask.potion = IDs.I.MUSHROOM_POTION
	World.add_world_node(flask)
	flask.global_position = friend.global_position + Vector2(0.0, -6.0)
	await wait_until(func() -> bool: return player.is_snail(), 3.0)
	var was_short: bool = player.net_form() == (Player.FORM_SNAIL | NetCodec.FORM_SHORT)
	_free_friends()
	player.snail_t = 0.3
	var over: bool = await wait_until(func() -> bool: return not player.is_snail(), 2.0)
	await wait(0.1)
	ok("срок чар вышел — снова котик, чар больше нет", was_short and over and not player.prank_short
			and player.net_form() == 0 and note_has("снова котик"), _notes())
	await _stand(HERO)
	_hand(IDs.I.CITY_POTION, 1)
	aim(player.global_position + Vector2(60.0, -60.0))
	await _rmb()
	ok("следующее выпитое зелье — на свой срок и без чар", player.is_ball()
			and player.ball_t > Balance.POTION_TIME - 1.0 and player.net_form() == Player.FORM_BALL,
			"срок %.1f, форма %d" % [player.ball_t, player.net_form()])
	player.ball_reset()


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Друг — манекен-марионетка на полу зала в колонке col: в одиночной игре склянку считает сам
## процесс, друг — в Game.players, как герой по сети.
func _friend(col: int, nick: String) -> Player:
	var friend: Player = Player.new()
	friend.net_role = Player.NetRole.PUPPET
	friend.peer_id = 70 + _friends.size()
	friend.nick = nick
	player.get_parent().add_child(friend)
	friend.global_position = Vector2(float((_x0 + col) * World.TILE) + 8.0, float(_row * World.TILE) - Player.SIZE.y * 0.5 - 0.5)
	Game.players.append(friend)
	_friends.append(friend)
	await wait(0.1)
	return friend


func _free_friends() -> void:
	for f in _friends:
		Game.players.erase(f)
		if is_instance_valid(f):
			(f as Node).queue_free()
	_friends.clear()


## Склянка зелья potion, брошенная героем, разбилась в точке at.
func _splash_at(potion: int, at: Vector2) -> void:
	var flask: WaterFlask = WaterFlask.thrown_by(player, at, at)
	flask.potion = potion
	World.add_world_node(flask)
	flask.global_position = at
	flask.shatter(at)


## Герой-котик на полу зала в колонке col.
func _stand(col: int) -> void:
	clear_input()
	player.mouse_reset()
	player.salamander_reset()
	player.penguin_reset()
	player.mole_reset()
	player.snail_reset()
	player.ball_reset()
	player.squirrel_reset()
	player.lizard_reset()
	player.bird_end()
	player._prank_tick()   # чар и головы смеси больше нет
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	stand_at_cell(Vector2i(_x0 + col, _row - 1))
	player.vel = Vector2.ZERO
	player.on_ground = false
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.15)


func _give(id: int, n: int) -> void:
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(id, n)


func _hand(id: int, n: int) -> void:
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(id, n)
	player.inv.selected = slot


func _take_all() -> void:
	var ids: Array = [IDs.I.FLASK, IDs.I.FLASK_WATER, IDs.I.CITY_POTION, IDs.I.CURE_CANDY]
	ids.append_array(Brew.FLASK_POTIONS)
	for potion in Brew.FLASK_POTIONS:
		ids.append(Brew.flask_of(int(potion)))
	for id in ids:
		while player.inv.count_of(int(id)) > 0:
			player.inv.remove_id(int(id), 1)


func _rmb() -> void:
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.1)


## Число секунд в плашке HUD (−100 — числа нет): плашка обновляется раз в четверть секунды.
func _hint_seconds() -> int:
	var re: RegEx = RegEx.create_from_string("(\\d+) с")
	var m: RegExMatch = re.search(UI.hud.hint_text)
	return int(m.get_string(1)) if m != null else -100


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)
