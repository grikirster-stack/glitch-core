extends ScenarioBase
## «Апчхи!» (docs/adr/0029-cauldron.md, § 27): смесь с саламандрой или пингвином на Q ещё и чихает вперёд.
##  * чихают голова и тело, тирекс перебивает рыком, целые звери и котик — обычный импульс;
##  * огненный чих зажигает фитиль впереди: не сзади, не за стеной и не дальше SNEEZE_R; плавит лёд;
##  * ледяной тушит фитиль, морозит верх воды на SNEEZE_CELLS столбцов, лаву — в камень;
##  * целы фундамент, клетки с постройками, рыбный пруд и клетка, где стоит герой; воды не прибывает;
##  * тень рядом получает обычный импульс; мышка чихает, с открытым рюкзаком — нет; кнопка телефона;
##  * котики желают здоровья — не больше двух; слова на шести языках; наград нет.
## Зал вырезан в камне в глубине.

const WIDTH: int = 50
const HIGH: int = 7
const HERO: int = 20

var _x0: int = 0
var _row: int = 0


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	_x0 = World.W / 2 - 160
	_row = World.surface[_x0] + 46
	_hall()
	_who()
	await _fuse()
	await _snuffed()
	await _pond()
	await _kept()
	await _lava()
	await _melted()
	await _pulse()
	await _touch()
	await _village()
	_cat()
	clear_input()
	player.invuln = 0.0
	finish()


# ------------------------------------------------------------------ КТО ЧИХАЕТ

func _who() -> void:
	var wrong: Array = []
	for body in range(1, PotionMix.COUNT + 1):
		for head in range(0, PotionMix.COUNT + 1):
			if head == body:
				continue
			_turn(body, head)
			var want: int = 0
			if head != 0:
				if head == PotionMix.TREX or body == PotionMix.TREX:
					want = PotionMix.TREX
				elif head == PotionMix.FIRE or head == PotionMix.ICE:
					want = head
				elif body == PotionMix.FIRE or body == PotionMix.ICE:
					want = body
			if player.mix_voice() != want:
				wrong.append([body, head, player.mix_voice()])
	_cat()
	ok("чихает смесь с саламандрой или пингвином, тирекс рычит, целые звери и котик — нет", wrong.is_empty()
			and player.mix_voice() == 0, str(wrong))
	ok("подарок говорит про чих, только если голова чихает",
			PotionMix.gift(PotionMix.FIRE, PotionMix.FIRE).contains("чих")
			and not PotionMix.gift(PotionMix.FIRE, PotionMix.TREX).contains("чих")
			and PotionMix.gift(PotionMix.MOLE, PotionMix.ICE) == PotionMix.GIFTS[PotionMix.MOLE])


# ------------------------------------------------------------------ ФИТИЛИ

func _fuse() -> void:
	_hall()
	var ahead: Dynamite = _charge(4)
	var behind: Dynamite = _charge(-3)
	var far: Dynamite = _charge(9)
	await _stand()
	_turn(PotionMix.MOLE, PotionMix.FIRE)
	var sneezes: int = MixSneeze.count
	UI.hud.clear_notes()
	await _press_q()
	ok("Q — чих: заряд потрачен, рот открыт", MixSneeze.count == sneezes + 1 and player.emp_cd > 0.0 and player.roar_t > 0.0)
	ok("фитиль впереди загорелся, поджёг герой, и ему сказано отбежать", ahead.lit()
			and ahead.lit_by == WormPets.uid_of(player) and note_has("Фитиль горит"), "%.1f с" % ahead.fuse_left)
	ok("сзади и дальше семи клеток — нет", not behind.lit() and not far.lit())
	var burned: float = ahead.fuse_left
	await _press_q()
	ok("второй чих горящий фитиль не продлевает", ahead.lit() and ahead.fuse_left < burned)
	ahead.snuff()
	for y in range(_row - HIGH, _row):
		World.set_tile(_x0 + HERO + 2, y, IDs.T.STONE)
	await _press_q()
	ok("за стеной фитиль не загорелся", not ahead.lit())
	for y in range(_row - HIGH, _row):
		World.set_tile(_x0 + HERO + 2, y, IDs.T.AIR)
	player.facing = -1
	await _press_q()
	ok("обернулся — чих летит в другую сторону", behind.lit() and not ahead.lit())
	behind.snuff()
	_drop_charges()


func _snuffed() -> void:
	var ahead: Dynamite = _charge(4)
	await _stand()
	ahead.ignite(WormPets.uid_of(player))
	_turn(PotionMix.ICE, PotionMix.MOLE)
	UI.hud.clear_notes()
	await _press_q()
	ok("ледяной чих тушит фитиль", not ahead.lit() and note_has("Фитиль потушен"))
	await _press_q()
	ok("и сам не поджигает", not ahead.lit())
	_drop_charges()


# ------------------------------------------------------------------ ВОДА, ЛАВА, ЛЁД

func _pond() -> void:
	_hall()
	_trench(1, 10, 2, IDs.T.WATER)
	await _stand()
	_turn(PotionMix.MOLE, PotionMix.ICE)
	var water: int = _water()
	var fish: int = Game.wallet()
	await _press_q()
	var frozen: Array = _tops(IDs.T.ICE)
	ok("верх воды впереди замёрз — шесть столбцов, дальше вода", frozen == [1, 2, 3, 4, 5, 6], str(frozen))
	ok("под льдом вода осталась, и её не прибыло", World.get_tile(_x0 + HERO + 3, _row + 1) == IDs.T.WATER
			and _water() <= water - 6 * World.FLUID_MAX + 1, "%d → %d" % [water, _water()])
	# По льду проходят.
	player.global_position = Vector2(_at(4).x, float(_row * World.TILE) - player.body.y * 0.5 - 2.0)
	player.vel = Vector2.ZERO
	await wait(0.4)
	ok("на льду можно стоять", player.on_ground and absf(player.global_position.y + player.body.y * 0.5
			- float(_row * World.TILE)) < 2.0)
	await _stand()
	var after: int = _water()
	_turn(PotionMix.MOLE, PotionMix.FIRE)
	await _press_q()
	ok("огненный чих растопил лёд, воды не больше, чем замёрзло", _tops(IDs.T.ICE).is_empty()
			and _water() > after and _water() <= water, "%d → %d, было %d" % [after, _water(), water])
	# Много раз туда и обратно: вода не копится.
	for i in 3:
		_turn(PotionMix.MOLE, PotionMix.ICE)
		await _press_q()
		_turn(PotionMix.MOLE, PotionMix.FIRE)
		await _press_q()
	ok("морозь и плавь сколько хочешь — воды не прибывает, наград нет", _water() <= water and Game.wallet() == fish,
			"%d, было %d" % [_water(), water])


func _kept() -> void:
	# Фундамент и постройка.
	_hall()
	_trench(1, 6, 1, IDs.T.WATER)
	var rect: Rect2i = Rect2i(_x0 + HERO + 2, _row, 1, 1)
	World.protected_rects.append(rect)
	World.set_fluid(Vector2i(_x0 + HERO + 4, _row), 0)
	var mirror: MachineBase = put_machine("Mirror", Vector2i(_x0 + HERO + 4, _row), 0)
	World.set_fluid(Vector2i(_x0 + HERO + 4, _row), World.FLUID_MAX)
	await _stand()
	_turn(PotionMix.MOLE, PotionMix.ICE)
	await _press_q()
	var frozen: Array = _tops(IDs.T.ICE)
	ok("фундамент и клетку с постройкой чих не тронул", mirror != null and frozen == [1, 3, 5, 6], str(frozen))
	World.protected_rects.erase(rect)
	remove_machine(Vector2i(_x0 + HERO + 4, _row))
	# Рыбный пруд с хозяином.
	_hall()
	_trench(1, 8, 3, IDs.T.WATER)
	await _stand()
	var pond: Dictionary = Fishery.body_at(Vector2i(_x0 + HERO + 2, _row))
	pond["fish"] = 3.0
	pond["owner"] = 12345
	await _press_q()
	ok("пруд, где хозяин развёл рыбу, не замёрз", _tops(IDs.T.ICE).is_empty() and Fishery.owner_of(pond) > 0)
	pond["fish"] = 0.0
	pond["owner"] = -1
	await _press_q()
	ok("ничейная вода замёрзла", _tops(IDs.T.ICE).size() == 6, str(_tops(IDs.T.ICE)))
	# Другой герой в воде: его клетка не замерзает.
	_hall()
	_trench(1, 6, 1, IDs.T.WATER)
	player.global_position = Vector2(_at(0).x + 8.0, float(_row * World.TILE) - player.body.y * 0.5 + 6.0)
	var free: bool = MixSneeze._hero_in(Vector2i(_x0 + HERO + 1, _row))
	player.global_position = _at(0)
	ok("клетка, в которой стоит герой, занята, соседняя — нет", free and not MixSneeze._hero_in(Vector2i(_x0 + HERO + 3, _row)))


func _lava() -> void:
	_hall()
	_trench(1, 8, 2, IDs.T.LAVA)
	await _stand()
	_turn(PotionMix.MOLE, PotionMix.ICE)
	await _press_q()
	var stone: Array = []
	for k in range(1, 9):
		if World.get_tile(_x0 + HERO + k, _row) == IDs.T.STONE:
			stone.append(k)
	ok("верх лавы стал камнем на шесть клеток, под ним и дальше — лава", stone == [1, 2, 3, 4, 5, 6]
			and World.get_tile(_x0 + HERO + 3, _row + 1) == IDs.T.LAVA, str(stone))
	# Огненный по лаве — ничего.
	_turn(PotionMix.MOLE, PotionMix.FIRE)
	await _press_q()
	ok("огненный чих лаву и камень не трогает", World.get_tile(_x0 + HERO + 3, _row) == IDs.T.STONE)


func _melted() -> void:
	_hall()
	for y in [_row - 2, _row - 1]:
		World.set_tile(_x0 + HERO + 3, y, IDs.T.ICE)
		World.set_tile(_x0 + HERO + 5, y, IDs.T.ICE)
	await _stand()
	_turn(PotionMix.ICE, PotionMix.FIRE)
	await _press_q()
	ok("ледяная стенка растаяла — проход в рост героя, вторая за ней тоже",
			not World.is_solid_cell(Vector2i(_x0 + HERO + 3, _row - 1)) and not World.is_solid_cell(Vector2i(_x0 + HERO + 3, _row - 2))
			and not World.is_solid_cell(Vector2i(_x0 + HERO + 5, _row - 1)))
	_hall()
	for y in [_row - 2, _row - 1]:
		World.set_tile(_x0 + HERO + 3, y, IDs.T.STONE)
		World.set_tile(_x0 + HERO + 5, y, IDs.T.ICE)
	await _press_q()
	ok("за каменной стеной лёд цел", World.get_tile(_x0 + HERO + 5, _row - 1) == IDs.T.ICE)
	_hall()


# ------------------------------------------------------------------ ИМПУЛЬС, ЛАПЫ, ТЕЛЕФОН

func _pulse() -> void:
	await _stand()
	_turn(PotionMix.MOLE, PotionMix.FIRE)
	var near: Phantom = _shade(-4)
	near.hp = 1000.0
	await _press_q()
	ok("тень рядом, хоть и за спиной, получает обычный импульс", near.stun > 0.0 and near.hp < 1000.0)
	_drop_shades()
	var sneezes: int = MixSneeze.count
	for body in [PotionMix.MOUSE, PotionMix.SNAIL, PotionMix.BALL]:
		_turn(body, PotionMix.ICE)
		await _stand()
		await _press_q()
	ok("мышка, улитка и мячик с чужой головой чихают", MixSneeze.count == sneezes + 3, "%d из 3" % (MixSneeze.count - sneezes))
	UI.toggle_inventory()
	await wait(0.2)
	await _press_q()
	ok("рюкзак открыт — чиха нет", MixSneeze.count == sneezes + 3 and player.emp_cd <= 0.0)
	UI.toggle_inventory()
	await wait(0.2)
	var charge: Dynamite = _charge(3)
	for body in [PotionMix.FIRE, PotionMix.ICE]:
		_turn(body, 0)
		await _stand()
		await _press_q()
	_cat()
	await _stand()
	await _press_q()
	ok("целая саламандра, пингвин и котик не чихают — у них импульс, фитиль цел", MixSneeze.count == sneezes + 3
			and player.emp_cd > 0.0 and not charge.lit())
	_drop_charges()


func _touch() -> void:
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls") as TouchControls
	if tc == null:
		ok("сенсорный слой есть", false)
		return
	clear_input()
	var was_on: bool = tc.enabled
	tc.set_enabled(true)
	_turn(PotionMix.BALL, PotionMix.FIRE)
	await _stand()
	await wait(0.2)
	var look: int = int(tc._key[9]) & 224
	var sneezes: int = MixSneeze.count
	player.emp_cd = 0.0
	var tap: Vector2 = tc.btn_center["q"]
	touch_event(0, tap, true)
	await wait(0.15)
	touch_event(0, tap, false)
	await wait(0.2)
	ok("на телефоне у кнопки Q свой рисунок, тап чихает", look == 128 and MixSneeze.count == sneezes + 1, str(look))
	tc.set_enabled(was_on)
	clear_input()


# ------------------------------------------------------------------ ЖИТЕЛИ

func _village() -> void:
	ok("в мире есть жители", World.village_npcs.size() >= 4)
	if World.village_npcs.size() < 4:
		return
	Game.time_of_day = 0.3
	var first: VillageCat = World.village_npcs[0]
	var homes: Array = []
	for i in 4:
		var n: VillageCat = World.village_npcs[i]
		homes.append(n.position)
		n.position = first.position + Vector2(26.0 * float(i), 0.0)
	for n in World.village_npcs + World.village_decor:
		if is_instance_valid(n):
			n.set("say_t", 0.0)
	var blessed: int = NpcSpell.blessed
	_turn(PotionMix.MOLE, PotionMix.FIRE)
	player.global_position = first.global_position + Vector2(-30.0, 0.0)
	player.vel = Vector2.ZERO
	await wait(0.1)
	await _press_q()
	var said: Array = []
	for n in World.village_npcs + World.village_decor:
		if is_instance_valid(n) and n.get("say_t") != null and float(n.get("say_t")) > 0.0 \
				and NpcSpell.BLESS.has(String(n.get("say_text"))):
			said.append(String(n.get("say_text")))
	ok("котики рядом желают здоровья — двое, разными словами", NpcSpell.blessed == blessed + 2 and said.size() == 2
			and said[0] != said[1], str(said))
	var was: String = TranslationServer.get_locale()
	var bad: Array = []
	for locale in ["en", "es", "id", "pt", "tr"]:
		TranslationServer.set_locale(locale)
		for line in NpcSpell.BLESS + PotionMix.SNEEZE_GIFTS.values() + [MixSneeze.WORD, "ЧИХ [Q]", "ЧИХ", "чих"]:
			var shown: String = Tr.s(String(line))
			if shown == "" or RegEx.create_from_string("[А-Яа-я]").search(shown) != null:
				bad.append("%s: %s" % [locale, shown])
	TranslationServer.set_locale(was)
	ok("слова чиха — на всех языках", bad.is_empty(), str(bad))
	for i in 4:
		World.village_npcs[i].position = homes[i]


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Зал заново: камень вокруг, внутри пусто.
func _hall() -> void:
	for x in range(_x0 - 3, _x0 + WIDTH + 4):
		for y in range(_row - HIGH - 3, _row + 6):
			var inside: bool = x >= _x0 and x < _x0 + WIDTH and y >= _row - HIGH and y < _row
			World.set_fluid(Vector2i(x, y), 0)
			World.set_tile(x, y, IDs.T.AIR if inside else IDs.T.STONE)


## Яма в полу перед героем: столбцы from…to, глубина deep, налита доверху.
func _trench(from: int, to: int, deep: int, id: int) -> void:
	for k in range(from, to + 1):
		for y in range(_row, _row + deep):
			World.set_tile(_x0 + HERO + k, y, IDs.T.AIR)
			World.set_tile(_x0 + HERO + k, y, id)


## Вода зала, порций.
func _water() -> int:
	var sum: int = 0
	for x in range(_x0, _x0 + WIDTH):
		for y in range(_row - HIGH, _row + 5):
			sum += World.fluid_level(Vector2i(x, y))
	return sum


## Столбцы перед героем, где в верхней клетке ямы лежит id.
func _tops(id: int) -> Array:
	var out: Array = []
	for k in range(1, 12):
		if World.get_tile(_x0 + HERO + k, _row) == id:
			out.append(k)
	return out


func _charge(cells: int) -> Dynamite:
	return put_machine("Dynamite", Vector2i(_x0 + HERO + cells, _row - 1), 0) as Dynamite


func _drop_charges() -> void:
	for cells in range(-HERO, WIDTH - HERO):
		var c: Vector2i = Vector2i(_x0 + HERO + cells, _row - 1)
		if World.machines.get(c) is Dynamite:
			remove_machine(c)


func _at(cells: int) -> Vector2:
	return Vector2(float((_x0 + HERO + cells) * World.TILE) + 8.0, float(_row * World.TILE) - 12.0)


func _stand() -> void:
	player.global_position = Vector2(_at(0).x, float(_row * World.TILE) - player.body.y * 0.5)
	player.vel = Vector2.ZERO
	player.facing = 1
	await wait(0.2)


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
