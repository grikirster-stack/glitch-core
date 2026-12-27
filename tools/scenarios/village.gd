extends ScenarioBase
## Мурград — деревня котиков (docs/cats.md). Только шов ввода, как у человека.
##  * в мире есть деревня: три домика из стеблей под медными крышами, шесть жителей;
##  * у жителя подсказка «[E] — поговорить», над головой метка задания «!»;
##  * E без нужного — житель говорит, что принести (облачко и уведомление);
##  * принёс часть — задание копится; принёс всё — награда в рюкзак и новое задание;
##  * хватает, чтобы сдать, — метка «?»;
##  * третье задание разведчика Уголька — элитры;
##  * состояние деревни переживает сохранение и загрузку;
##  * в гостях — отдельная карта домика: свои стены, лежанка лечит, у двухэтажного
##    дома лесенка через люк, секретик даёт рыбки один раз;
##  * домики процедурные, из блоков: все разные, участки не налезают друг на друга,
##    дверь ведёт в комнату, деревья и кусты садиков — настоящие растения мира.

const SMITH: int = 1      ## Рыжик-кузнец: первое задание — медная руда
const SCOUT: int = 2      ## Уголёк-разведчик: на третьем задании — элитры


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	var vc: Vector2i = World.village_cell
	ok("в мире есть Мурград", vc.x >= 0, str(vc))
	if vc.x < 0:
		finish()
		return
	ok("семь домиков: пять на улице, нора и обсерватория",
			World.village_houses.size() == 7, "%d" % World.village_houses.size())
	var hero_home: VillageHouse = null
	for h in World.village_houses:
		if (h as VillageHouse).owner_index() < 0:
			hero_home = h
	ok("розовый домик героя по рисунку ребёнка", hero_home != null)
	_check_blueprints(vc)
	var floating: String = ""
	for npc in World.village_npcs:
		var below: Vector2i = World.world_to_cell((npc as Node2D).global_position) + Vector2i(0, 1)
		if not World.is_protected(below) or Player.can_dig(below):
			floating += " %s" % str(below)
	ok("фундамент Мурграда не копается: под котиками и домиками", floating == ""
			and not Player.can_dig(Vector2i(vc.x, vc.y)) and not Player.can_dig(Vector2i(vc.x, vc.y + 2)), floating)
	ok("шесть жителей в деревне", World.village_npcs.size() == Village.count()
			and get_tree().get_nodes_in_group("village_cat").size() == Village.count(),
			"%d" % World.village_npcs.size())
	Game.village = Village.fresh_state()
	# Рука пустая: прошлый сценарий в прогоне оставляет предмет в руке и прицел где угодно —
	# «ПКМ — поставить» перебивала подсказку «поговорить».
	for i in player.inv.hotbar_size:
		if player.inv.slots[i].is_empty():
			player.inv.selected = i
			break

	# --- Рыжик: задание, часть, всё, награда.
	var smith: VillageCat = World.village_npcs[SMITH]
	await _stand_by(smith)
	await wait(0.4)
	ok("подсказка — поговорить с Рыжиком", UI.hud.hint_text == HUD.HINT_TALK % Village.npc_name(SMITH),
			"«%s»" % UI.hud.hint_text)
	ok("над жителем метка задания «!»", smith.marker == "!", smith.marker)
	await _press_e()
	var q0: Dictionary = Village.quest(SMITH, 0)
	ok("житель сказал, что принести (облачко и уведомление)", smith.say_t > 0.0
			and smith.say_text.contains(DB.item_name(int(q0["item"]))) and note_has("Принеси"),
			smith.say_text)
	player.inv.add(int(q0["item"]), 3)
	await _press_e()
	ok("принёс часть — задание копится", int(Game.village[SMITH][0]) == 0 and int(Game.village[SMITH][1]) == 3
			and player.inv.count_of(int(q0["item"])) == 0, str(Game.village[SMITH]))
	player.inv.add(int(q0["item"]), int(q0["need"]))
	await wait(0.4)
	ok("хватает, чтобы сдать, — метка «?»", smith.marker == "?", smith.marker)
	var r0: Dictionary = Village.reward(SMITH, 0)
	var had: int = player.inv.count_of(int(r0["item"]))
	Game.fish_in_scenario = true
	var fish0: int = Profile.read_fish()
	await _press_e()
	ok("за задание — рыбки в кошелёк профиля", Profile.read_fish() == fish0 + Game.FISH_QUEST,
			"%d → %d" % [fish0, Profile.read_fish()])
	Game.fish_in_scenario = false
	ok("принёс всё — награда в рюкзаке", player.inv.count_of(int(r0["item"])) == had + int(r0["count"]),
			"%s %d → %d" % [DB.item_name(int(r0["item"])), had, player.inv.count_of(int(r0["item"]))])
	ok("лишнее осталось у героя, задание следующее", int(Game.village[SMITH][0]) == 1
			and int(Game.village[SMITH][1]) == 0 and player.inv.count_of(int(q0["item"])) == 3,
			"%s, руды %d" % [str(Game.village[SMITH]), player.inv.count_of(int(q0["item"]))])
	ok("житель благодарит и даёт новое задание",
			smith.say_text.contains("Новое задание") and smith.say_text.contains(
					DB.item_name(int(Village.quest(SMITH, 1)["item"]))), smith.say_text)

	# --- Уголёк: за железо с глубины (четвёртое задание) — элитры.
	var scout: VillageCat = World.village_npcs[SCOUT]
	Game.village[SCOUT] = [3, 0]
	var q2: Dictionary = Village.quest(SCOUT, 3)
	player.inv.add(int(q2["item"]), int(q2["need"]))
	var wings: int = player.inv.count_of(IDs.I.ELYTRA)
	await _stand_by(scout)
	await wait(0.3)
	await _press_e()
	ok("за железо с глубины Уголёк даёт элитры", int(q2["item"]) == IDs.I.IRON_ORE
			and player.inv.count_of(IDs.I.ELYTRA) == wings + 1,
			"%d → %d" % [wings, player.inv.count_of(IDs.I.ELYTRA)])

	# --- В гости: у двери E — внутри, комната хозяина, хозяин дома; E — наружу.
	var smith_home: VillageHouse = World.house_of(SMITH)
	ok("у кузнеца свой домик", smith_home != null)
	if smith_home != null:
		player.global_position = smith_home.door_pos() + Vector2(0.0, 5.0)
		player.vel = Vector2.ZERO
		await wait(0.3)
		# В Снегу у кузнеца лавка (HouseInterior.HOME_SHOPS): подсказка говорит и о ней.
		var visit: String = HUD.HINT_HOUSE_SHOP if HouseInterior.home_shop(smith_home) != "" else HUD.HINT_HOUSE_IN
		ok("у двери подсказка — в гости", UI.hud.hint_text == visit % Village.npc_name(SMITH),
				"«%s»" % UI.hud.hint_text)
		await _press_e()
		var it: HouseInterior = smith_home.interior
		ok("E у двери — герой на отдельной карте домика", player.house == smith_home and smith_home.inside
				and it != null and player.global_position.distance_to(it.door_spawn()) < 4.0)
		if it != null:
			await wait(0.3)
			ok("хозяин дома: Рыжик у себя", smith.global_position.distance_to(it.host_pos()) < 2.0)
			hold(KEY_A)
			await wait(1.6)
			release(KEY_A)
			ok("внутри — свои стены: дальше левой не уйти", player.global_position.x >= it.global_position.x + 16.0 + 5.0,
					"%.0f ≥ %.0f" % [player.global_position.x, it.global_position.x + 21.0])
			ok("внутри мир не копается", player.dig_cell.x < 0)
			var bed: Dictionary = _item_of(it, "bed")
			ok("у кузнеца есть лежанка и наковальня", not bed.is_empty() and not _item_of(it, "anvil").is_empty())
			if not bed.is_empty():
				player.hp = 40.0
				player.global_position = it.item_pos(bed)
				player.vel = Vector2.ZERO
				await wait(0.3)
				ok("у лежанки подсказка", UI.hud.hint_text == "[E] — вздремнуть на лежанке", "«%s»" % UI.hud.hint_text)
				await _press_e()
				# Лежанка — сон (усталость и сон): котик ложится, лечится и просыпается сам.
				ok("на лежанке котик уснул", player.sleeping and player.sleep_bed)
				var rested: bool = await wait_until(func() -> bool: return not player.sleeping, 10.0)
				ok("вздремнул — здоровье полное", rested and is_equal_approx(player.hp, Player.MAX_HP), "%.0f" % player.hp)
			player.global_position = it.door_spawn()
			player.vel = Vector2.ZERO
			await wait(0.3)
			ok("внутри у двери подсказка — выйти", UI.hud.hint_text == HUD.HINT_HOUSE_OUT, "«%s»" % UI.hud.hint_text)
			await _press_e()
			ok("E у двери изнутри — снаружи у двери, Рыжик вернулся", player.house == null and not smith_home.inside
					and smith_home.interior == null
					and player.global_position.distance_to(smith_home.door_pos()) < 12.0
					and smith.global_position.distance_to(smith.home) < 2.0)
	await _check_two_floors()
	await _check_sky_island(vc)

	# --- Сохранение и загрузка.
	var saved: Dictionary = Game.save_state()
	var keep: Array = Game.village.duplicate(true)
	Game.village = Village.fresh_state()
	Game.load_state(saved)
	ok("задания деревни переживают сохранение", Game.village == keep, str(Game.village))
	ok("битое состояние — деревня с нуля", Village.clean_state("мур") == Village.fresh_state()
			and Village.clean_state([[3, 2]]).size() == Village.count())
	clear_input()
	finish()


## Небесный островок звездочёта (плейтест: «звездочёт висит в воздухе»): под дёрном
## каменный конус со светокристаллом, со шляпки свечника до площади свисает лиана —
## с площади W по лиане, наверху шаг влево, и герой на островке у звездочёта.
func _check_sky_island(vc: Vector2i) -> void:
	var sx: int = World.star_island.x
	var sy: int = World.star_island.y
	var sw: int = int(World.VILLAGE_SKY[3])
	var cone: int = 0
	var crystal: bool = false
	for y in range(sy + 2, sy + 10):
		var row: int = 0
		for x in range(sx, sx + sw):
			var t: int = World.get_tile(x, y)
			if World.is_solid_cell(Vector2i(x, y)):
				row += 1
			if t == IDs.T.LIGHT_CRYSTAL:
				crystal = true
		if row > 0:
			cone += 1
	ok("островок не плита: под дёрном конус из 3+ рядов, под кончиком фонарь",
			cone >= 3 and crystal, "рядов %d, кристалл %s" % [cone, str(crystal)])
	ok("конус островка не копается", not Player.can_dig(Vector2i(sx + sw / 2, sy + 3)))
	var rope: Vector3i = Vector3i(-1, -1, 0)
	for i in World.lianas.size():
		var l: Vector3i = World.lianas[i]
		if l.x > sx and l.x <= sx + sw + 3 and l.y + World.liana_len(i) >= vc.y - 1:
			rope = l
	ok("с островка до площади свисает лиана", rope.x >= 0, str(rope))
	if rope.x < 0:
		return
	stand_at_cell(Vector2i(rope.x, vc.y - 1))
	player.vel = Vector2.ZERO
	await wait(0.3)
	ok("под лианой подсказка — лезть", UI.hud.hint_text == HUD.HINT_LIANA, "«%s»" % UI.hud.hint_text)
	# Лапы чуть ниже края островка: через клетку от лианы — его бок. Шаг к островку отсюда бил
	# котика о бок, и он падал в щель с двадцати клеток (−84 здоровья, #1405) — теперь висит.
	var hp0: float = player.hp
	hold(KEY_W)
	var level: bool = await wait_until(func() -> bool:
		return player.global_position.y + player.body.y * 0.5 < float(sy * World.TILE) + 6.0, 12.0)
	release(KEY_W)
	hold(KEY_A)
	await wait(0.6)
	release(KEY_A)
	ok("лапы ниже края островка — шаг к нему не срывает с лианы, здоровье цело",
			level and player.on_liana() and World.world_to_cell(player.global_position).x == rope.x
			and is_equal_approx(player.hp, hp0),
			"котик в %s, на лиане %s, здоровье %.0f из %.0f" % [World.world_to_cell(player.global_position),
			player.on_liana(), player.hp, hp0])
	hold(KEY_W)
	var top: bool = await wait_until(func() -> bool:
		return World.world_to_cell(player.global_position).y <= sy - 3, 12.0)
	ok("по лиане — наверх, выше островка", top, str(World.world_to_cell(player.global_position)))
	hold(KEY_A)
	var landed: bool = await wait_until(func() -> bool:
		var c: Vector2i = World.world_to_cell(player.global_position)
		return player.on_ground and c.y == sy - 1 and c.x >= sx and c.x < sx + sw, 4.0)
	release(KEY_A)
	release(KEY_W)
	ok("шаг влево — герой стоит на островке у звездочёта", landed,
			str(World.world_to_cell(player.global_position)))
	clear_input()


## Встать рядом с жителем, лицом к нему.
func _stand_by(cat: VillageCat) -> void:
	var c: Vector2i = World.world_to_cell(cat.global_position)
	var side: int = 1 if World.get_tile(c.x + 1, c.y) == IDs.T.AIR else -1
	stand_at_cell(Vector2i(c.x + side, c.y))
	player.vel = Vector2.ZERO
	aim(cat.global_position)
	cat.home = cat.global_position
	await wait(0.3)


## Двухэтажный дом старейшины: по лесенке наверх и обратно, секретик — один раз.
func _check_two_floors() -> void:
	var home: VillageHouse = World.house_of(0)
	ok("дом старейшины двухэтажный", home != null and home.has_upper())
	if home == null or not home.has_upper():
		return
	player.global_position = home.door_pos() + Vector2(0.0, 5.0)
	player.vel = Vector2.ZERO
	await wait(0.2)
	await _press_e()
	var it: HouseInterior = home.interior
	ok("внутри два этажа и лесенка", it != null and it.floors == 2 and it.ladder_c >= 0)
	if it == null or it.ladder_c < 0:
		return
	player.global_position = Vector2(it.ladder_x(), it.door_spawn().y)
	player.vel = Vector2.ZERO
	await wait(0.2)
	ok("у лесенки подсказка", UI.hud.hint_text == "W / S — лезть по лесенке", "«%s»" % UI.hud.hint_text)
	hold(KEY_W)
	await wait(1.8)
	release(KEY_W)
	await wait(0.4)
	ok("W по лесенке — на втором этаже, стоит на полу", it.floor_of(player.global_position) == 1 and player.on_ground,
			"этаж %d, y %.0f" % [it.floor_of(player.global_position), player.global_position.y - it.global_position.y])
	var sec: Dictionary = _item_of(it, "secret")
	ok("секретик спрятан наверху", not sec.is_empty() and int(sec["f"]) == 1)
	if not sec.is_empty():
		Game.fish_in_scenario = true
		var fish0: int = Profile.read_fish()
		player.global_position = it.item_pos(sec)
		player.vel = Vector2.ZERO
		await wait(0.3)
		await _press_e()
		await _press_e()
		ok("секретик: +2 рыбки, второй раз — пусто", Profile.read_fish() == fish0 + 2
				and Profile.read_flag("secrets", it.secret_key()), "%d → %d" % [fish0, Profile.read_fish()])
		Game.fish_in_scenario = false
	player.global_position = Vector2(it.ladder_x(), it.global_position.y + it.floor_y(1) - 11.0)
	player.vel = Vector2.ZERO
	await wait(0.2)
	hold(KEY_S)
	await wait(1.8)
	release(KEY_S)
	await wait(0.4)
	ok("S по лесенке — снова внизу", it.floor_of(player.global_position) == 0 and player.on_ground,
			"этаж %d" % it.floor_of(player.global_position))
	player.global_position = it.door_spawn()
	player.vel = Vector2.ZERO
	await wait(0.2)
	await _press_e()
	ok("вышел из дома старейшины", player.house == null and home.interior == null)


func _item_of(it: HouseInterior, kind: String) -> Dictionary:
	for x in it.items:
		if String(x["kind"]) == kind:
			return x
	return {}


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.2)


## Чертежи домиков: улица этого мира и сотня сидов генератора.
func _check_blueprints(vc: Vector2i) -> void:
	var street: Array = []
	var sigs: Dictionary = {}
	for h in World.village_houses:
		var vh: VillageHouse = h
		if absf(vh.floor_left.y - float(vc.y * World.TILE)) < 1.0:
			street.append(vh)
		sigs[vh.signature()] = true
	ok("пять домиков на улице, двух одинаковых нет", street.size() == 5
			and sigs.size() == World.village_houses.size(), "%d улица, %d разных" % [street.size(), sigs.size()])
	street.sort_custom(func(a: VillageHouse, b: VillageHouse) -> bool: return a.floor_left.x < b.floor_left.x)
	var overlap: String = ""
	var bad_door: String = ""
	for i in street.size():
		var a: VillageHouse = street[i]
		var a_left: int = int(round(a.floor_left.x / float(World.TILE)))
		if a.door_x() < float(a.main_c0) * VillageHouse.C or a.door_x() + VillageHouse.DOOR_W > float(a.main_c1) * VillageHouse.C:
			bad_door += " %d" % a.owner_index()
		if i + 1 < street.size():
			var b: VillageHouse = street[i + 1]
			var b_left: int = int(round(b.floor_left.x / float(World.TILE)))
			if a_left + a.footprint().y > b_left + b.footprint().x:
				overlap += " %d|%d" % [a.owner_index(), b.owner_index()]
	ok("участки домиков не налезают друг на друга", overlap == "", overlap)
	ok("дверь каждого дома — в его комнате", bad_door == "", bad_door)
	var missing: String = ""
	var garden_plants: int = 0
	for vh in street:
		var left: int = int(round((vh as VillageHouse).floor_left.x / float(World.TILE)))
		for gp in (vh as VillageHouse).garden_plants():
			garden_plants += 1
			var want: float = float((left + int(gp[1])) * World.TILE) + World.TILE * 0.5
			var found: bool = false
			for p in World.plants:
				if is_instance_valid(p) and absf((p as Plant).position.x - want) < 1.0 and (p as Plant).kind == String(gp[0]):
					found = true
			if not found:
				missing += " %s@%d" % [String(gp[0]), left + int(gp[1])]
	ok("кусты и деревья садиков — настоящие растения мира", missing == "", "%d в садах%s" % [garden_plants, missing])
	# Генератор сам по себе: сто сидов на каждую профессию улицы.
	var seen: Dictionary = {}
	var roofs: Dictionary = {}
	var trees: int = 0
	var wings: int = 0
	var two_floors: int = 0
	var gardens: int = 0
	var too_wide: int = 0
	var same_again: bool = true
	for st in [0, 1, 2, 3, 4]:
		for k in 100:
			var t: VillageHouse = VillageHouse.new()
			t.style = st
			var budget: int = 9 + k % 10
			t.generate(1000 + k * 31 + st, budget)
			var sig: String = t.signature()
			seen[sig] = true
			var fp: Vector2i = t.footprint()
			if fp.y - fp.x > budget + 2:
				too_wide += 1
			for p in t.parts:
				roofs[String(p["roof"])] = true
				if int(p["r0"]) > 0:
					two_floors += 1
				if not bool(p["main"]):
					wings += 1
			if not t.garden.is_empty():
				gardens += 1
				if String(t.garden.get("tree", "")) != "":
					trees += 1
			var again: VillageHouse = VillageHouse.new()
			again.style = st
			again.generate(1000 + k * 31 + st, budget)
			same_again = same_again and again.signature() == sig
			t.free()
			again.free()
	ok("генератор: тот же сид — тот же дом (по сети у всех одинаково)", same_again)
	ok("генератор: из 500 домов разных чертежей больше 300", seen.size() > 300, "%d" % seen.size())
	ok("генератор: все крыши в ходу", roofs.has("gable") and roofs.has("steep") and roofs.has("flat")
			and roofs.has("shed_l") and roofs.has("shed_r") and roofs.has("dome") and roofs.has("ledge"),
			str(roofs.keys()))
	ok("генератор: пристройки, вторые этажи, садики и деревья встречаются",
			wings > 30 and two_floors > 60 and gardens > 80 and trees > 50,
			"пристроек %d, этажей %d, садов %d, деревьев %d" % [wings, two_floors, gardens, trees])
	ok("генератор: дом с садом влезает в свой участок", too_wide == 0, "%d шире" % too_wide)
	_check_looks(street)


## Облик срубов (VillageHouse.CABIN_LOOKS): по дому видно, чей он. Раньше четыре сруба на
## улице были одного цвета с одной крышей; теперь у каждого свои брёвна, крыша и краска
## наличников, а чертёж (двери, окна, участок) от облика не зависит.
func _check_looks(street: Array) -> void:
	var woods: Dictionary = {}
	var roofs: Dictionary = {}
	var trims: Dictionary = {}
	var cabins: int = 0
	for h in street:
		var vh: VillageHouse = h
		if not vh.cabin():
			continue
		cabins += 1
		woods[(vh.pal["wall"] as Color).to_html(false)] = true
		roofs[(vh.pal["roof"] as Color).to_html(false)] = true
		trims[vh.trim().to_html(false)] = true
	# В грибном, адском и костяном краю срубов нет; сам генератор проверяем на домах Мурграда.
	var here: String = Village.biome
	if here in VillageHouse.CABIN_BIOMES:
		ok("срубы улицы: у каждого свои брёвна, своя крыша и своя краска наличников",
				cabins == 4 and woods.size() == cabins and roofs.size() == cabins and trims.size() == cabins,
				"срубов %d: брёвен %d, крыш %d, красок %d" % [cabins, woods.size(), roofs.size(), trims.size()])
	Village.biome = Biomes.MEADOW
	# Генератор: сто сидов на каждую профессию-сруб.
	var lines: Dictionary = {}
	var same_again: bool = true
	var bad_prop: String = ""
	var bad_shutter: String = ""
	var no_props: int = 0
	var seen: Dictionary = {"porch": 0, "balcony": 0, "cat": 0, "vane": 0, "forge": 0, "greenhouse": 0, "shutters": 0}
	var wrong_wing: int = 0
	for st in [0, 1, 2, 3, 6]:
		for k in 100:
			var t: VillageHouse = VillageHouse.new()
			t.style = st
			var budget: int = 9 + k % 10
			t.generate(1000 + k * 31 + st, budget)
			var kind: String = String(t.s()["kind"])
			var line: String = t.look_line()
			lines[line] = true
			var again: VillageHouse = VillageHouse.new()
			again.style = st
			again.generate(1000 + k * 31 + st, budget)
			same_again = same_again and again.look_line() == line and again.signature() == t.signature()
			again.free()
			var busy: Array = t._facade_busy()
			var props: Array = t.deco.get("props", [])
			if props.is_empty():
				no_props += 1
			for pr in props:
				var spec: Array = VillageHouse.PROPS[String(pr[0])]
				var box: Rect2 = Rect2(float(pr[1]), -float(spec[1]), float(spec[0]), float(spec[1]))
				if box.position.x < 0.0 or box.end.x > t.wall_w():
					bad_prop += " %s:%d за стеной" % [kind, k]
				for b in busy:
					if (b as Rect2).intersects(box):
						bad_prop += " %s:%d %s на окне или двери" % [kind, k, String(pr[0])]
			for sh in t.deco.get("shutters", []):
				var door: Rect2 = Rect2(t.door_x() - 2.0, -t.door_h - 3.0, VillageHouse.DOOR_W + 4.0, t.door_h + 3.0)
				if door.intersects(sh):
					bad_shutter += " %s:%d" % [kind, k]
			for key in ["porch", "balcony"]:
				if bool(t.deco.get(key, false)):
					seen[key] = int(seen[key]) + 1
			if String(t.deco.get("ridge", "")) != "":
				seen[String(t.deco["ridge"])] = int(seen[String(t.deco["ridge"])]) + 1
			if not (t.deco.get("shutters", []) as Array).is_empty():
				seen["shutters"] = int(seen["shutters"]) + 1
			var wing: String = String(t.deco.get("wing_look", ""))
			if wing != "":
				seen[wing] = int(seen[wing]) + 1
			var want_wing: String = {"smith": "forge", "garden": "greenhouse"}.get(kind, "") if t.wing_side() != 0 else ""
			if wing != want_wing:
				wrong_wing += 1
			t.free()
	ok("облик: тот же сид — тот же облик и тот же чертёж (по сети у всех одинаково)", same_again)
	ok("облик: из 500 срубов разных нарядов больше 250", lines.size() > 250, "%d" % lines.size())
	ok("облик: вещи у стены стоят у стены и не закрывают окна и дверь", bad_prop == "" and no_props < 25,
			"без вещей %d%s" % [no_props, bad_prop.substr(0, 200)])
	ok("облик: ставни не лезут на дверь", bad_shutter == "", bad_shutter.substr(0, 200))
	ok("облик: крыльцо, балкон, конёк-котик, флюгер и ставни встречаются",
			int(seen["porch"]) > 40 and int(seen["balcony"]) > 20 and int(seen["cat"]) > 20 and int(seen["vane"]) > 20
			and int(seen["shutters"]) > 100, str(seen))
	ok("облик: пристройка кузнеца — горн, садовницы — теплица, у прочих — обычная",
			wrong_wing == 0 and int(seen["forge"]) > 20 and int(seen["greenhouse"]) > 0,
			"горнов %d, теплиц %d, не тех %d" % [int(seen["forge"]), int(seen["greenhouse"]), wrong_wing])
	# В краях без срубов (грибной лес) наряда нет: дома рисуются по-прежнему.
	var was: String = Village.biome
	Village.biome = "mushroom"
	var plain: VillageHouse = VillageHouse.new()
	plain.style = 1
	plain.generate(1234, 14)
	var untouched: bool = not plain.cabin() and not plain.deco.has("props") and not plain.pal.has("trim")
	plain.free()
	Village.biome = was
	ok("облик: в грибном лесу срубов нет — наряд не трогает чужие дома", untouched)
	Village.biome = here
