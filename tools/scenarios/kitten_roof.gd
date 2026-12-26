extends ScenarioBase
## Котёнок на крыше (docs/adr/0027-roof-kitten.md): событие дня в Мурграде.
##  * у пятерых жителей есть малыш с именем и словами «помоги» и «спасибо» — у Звёздочки и
##    Зелёнчика тоже: на их дома ведёт приставная лестница (#1010); строка сети малыша —
##    хозяин, что он делает и куда смотрит — доходит до марионетки целой;
##  * событие бывает со второй смены, около двух дней из пяти, и только днём; чей малыш —
##    решают номер мира и смена: тот же день — тот же малыш;
##  * в сценариях котята дома, пока сценарий не разрешит; в мастерской их нет;
##  * малыш сидит на крыше дома хозяина — у самого высокого места, куда герой залезает с
##    земли, выше подоконника, рядом с гребнем;
##  * герой сам, вводом, лезет к каждому из пяти малышей: с земли прыжками с «вверх» с места и
##    шагами по уступам — на обсерваторию и капсулу по ступенькам лестницы;
##  * далеко от Мурграда малыша не слышно; подошёл — герою раз сказано, кто зовёт на помощь,
##    хозяин просит помочь, в журнале строка о малыше;
##  * дошёл до малыша — он на спине, герою сказано, куда нести; малыш едет вместе с героем;
##  * герой зашёл в гости — малыш ждёт у двери; вышел — снова на спине;
##  * донёс до хозяина — «спасибо» его словами, счёт, малыш убегает в дом; рыбок и вещей
##    столько же;
##  * в ту же смену малыш второй раз не лезет; счёт виден в журнале;
##  * пришла ночь — малыш слезает сам, упрёков нет;
##  * счёт и разыгранное событие переживают сохранение; неспасённый малыш после загрузки —
##    снова на крыше;
##  * в других краях (Снег, Горы, Грибной лес, Адский край, Город котиков) дома другие, а
##    правило то же: герой сам залезает с земли к малышу; в мире без Мурграда котят нет.

## Края котолёта, где у домов другой вид: малыш и там садится туда, куда залезают с земли.
const EDGES: Array = [Biomes.SNOW, Biomes.MOUNTAINS, Biomes.MUSHROOM, Biomes.HELL, Biomes.CITY]

var _day0: int = 1
var _time0: float = 0.3
var _seed0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	_day0 = Game.day_number
	_time0 = Game.time_of_day
	_seed0 = World.world_seed
	await wait(0.3)
	_data()
	_rolls()
	await _quiet()
	Game.kittens_in_scenario = true
	Game.time_of_day = 0.3
	var house: VillageHouse = World.house_of(Village.ELDER)
	var cat: VillageCat = World.village_npcs[Village.ELDER] as VillageCat if World.village_npcs.size() > Village.ELDER else null
	ok("в Мурграде стоит дом Бабушки Мурлыки, и она гуляет у него", house != null and cat != null)
	if house != null and cat != null:
		await _event()
		await _rescue(house, cat)
		await _others()
		await _night()
		await _saved()
		await _workshop()
		await _edges()
	_cleanup()
	finish()


func _cleanup() -> void:
	clear_input()
	for k in get_tree().get_nodes_in_group(Kitten.GROUP):
		k.queue_free()
	Game.kittens_in_scenario = false
	Game.kittens_saved = 0
	Game.kitten_key = ""
	Game.day_number = _day0
	Game.time_of_day = _time0
	player.invuln = 0.0
	UI.hud.clear_notes()


# ------------------------------------------------------------------ ДАННЫЕ

func _data() -> void:
	var whole: bool = true
	for owner in Village.KITTENS.keys():
		var name: String = String(Village.KITTENS[owner])
		var ask: String = String(Village.KITTEN_HELP.get(owner, ""))
		var thanks: String = String(Village.KITTEN_THANKS.get(owner, ""))
		if name == "" or not ask.contains(name) or not thanks.contains(name) or int(owner) >= Village.count():
			whole = false
	ok("у пятерых жителей есть малыш с именем, словами «помоги» и «спасибо» — у Звёздочки и Зелёнчика тоже (#1010)",
			Village.KITTENS.size() == 5 and whole and not Village.KITTENS.has(Village.SCOUT)
			and Village.KITTENS.has(Village.STARGAZER))
	ok("событие — со второй смены, реже чем через день; малыш берёт и отдаёт без клавиш — когда герой рядом",
			Balance.KITTEN_FROM_DAY >= 2 and Balance.KITTEN_CHANCE > 0.2 and Balance.KITTEN_CHANCE < 0.5
			and Balance.KITTEN_PICK >= 10.0 and Balance.KITTEN_HOME > Balance.KITTEN_PICK)
	_net_rows()


## По сети малыш идёт строкой моба (Msg.MOBS): чей он, что делает и куда смотрит — в флагах.
func _net_rows() -> void:
	var host: Kitten = Kitten.create(Vector2(812.0, 600.5), 3)
	var puppet: Kitten = Kitten.create(Vector2.ZERO, 0)
	var whole: bool = true
	var seen: String = ""
	for owner in Village.KITTENS.keys():
		for st in [Kitten.St.STUCK, Kitten.St.CARRIED, Kitten.St.LOST, Kitten.St.HOME]:
			for side in [-1, 1]:
				host.owner_i = int(owner)
				host.state = int(st)
				host.facing = int(side)
				var frame = NetCodec.decode_mobs(NetCodec.encode_mobs([host.net_row()], []))
				var row: Dictionary = (frame["mobs"] as Array)[0] if frame != null else {}
				if row.is_empty() or int(row["kind"]) != CatMob.Kind.KITTEN:
					whole = false
					continue
				puppet.net_apply(row)
				if puppet.owner_i != int(owner) or puppet.state != int(st) or puppet.facing != int(side) \
						or puppet.look != Village.npc_look(int(owner)) or (row["pos"] as Vector2).distance_to(host.position) > 0.5:
					whole = false
					seen = str(row)
	ok("строка сети: чей малыш, что он делает и куда смотрит — доходят до марионетки целыми", whole
			and Village.count() <= Kitten.OWNER_MASK + 1 and Kitten.St.size() <= Kitten.STATE_MASK + 1, seen)
	host.free()
	puppet.free()


func _rolls() -> void:
	var days: int = 0
	var first: Dictionary = {}
	var same: bool = true
	for d in range(2, 402):
		var order: Array = Game.kitten_order(World.world_seed, d)
		if order != Game.kitten_order(World.world_seed, d):
			same = false
		if order.is_empty():
			continue
		days += 1
		first[int(order[0])] = int(first.get(int(order[0]), 0)) + 1
		if order.size() != Village.KITTENS.size():
			same = false
	ok("за четыреста смен событие выпадает около двух дней из пяти, и у каждого малыша бывает свой день",
			days > 120 and days < 200 and first.size() == Village.KITTENS.size() and same,
			"дней %d, первым лезет: %s" % [days, str(first)])
	ok("в другом мире дни другие", _event_days(World.world_seed, 60) != _event_days(World.world_seed + 1, 60))


func _event_days(seed: int, n: int) -> Array:
	var out: Array = []
	for d in range(2, 2 + n):
		if not Game.kitten_order(seed, d).is_empty():
			out.append(d)
	return out


## Ближайшая смена не раньше from, в которую по номеру мира выпадает событие.
func _event_day(from: int) -> int:
	for d in range(from, from + 200):
		if not Game.kitten_order(World.world_seed, d).is_empty():
			return d
	return -1


# ------------------------------------------------------------------ КОТЯТА ДОМА

func _quiet() -> void:
	Game.kittens_in_scenario = false
	Game.kitten_key = ""
	Game.day_number = _event_day(2)
	Game.time_of_day = 0.3
	await wait(0.5)
	ok("в сценариях котята дома, пока сценарий сам не разрешит", get_tree().get_nodes_in_group(Kitten.GROUP).is_empty())


# ------------------------------------------------------------------ СОБЫТИЕ ДНЯ

func _event() -> void:
	# Первая смена — про лагерь: котят нет, даже если бы номер мира их позвал.
	Game.kitten_key = ""
	Game.day_number = 1
	await wait(0.4)
	ok("в первую смену котята на крыши не лезут", get_tree().get_nodes_in_group(Kitten.GROUP).is_empty())
	var day: int = _event_day(2)
	Game.kitten_key = ""
	Game.day_number = day
	await wait(0.4)
	var kittens: Array = get_tree().get_nodes_in_group(Kitten.GROUP)
	var k: Kitten = kittens[0] if kittens.size() == 1 else null
	var house: VillageHouse = World.house_of(k.owner_i) if k != null else null
	var order: Array = Game.kitten_order(World.world_seed, day)
	ok("в смену события на крыше сидит один малыш — из тех, чей сегодня день", k != null and order.has(k.owner_i)
			and k.state == Kitten.St.STUCK, "смена %d, порядок %s, малышей %d" % [day, str(order), kittens.size()])
	if k == null or house == null:
		return
	var t0: int = Time.get_ticks_usec()
	var spot: Vector2 = house.climb_spot()
	var took: float = float(Time.get_ticks_usec() - t0) / 1000.0
	var feet: float = k.global_position.y + Kitten.BODY.y * 0.5
	var seat: Vector2 = Game.kitten_seat(spot)
	ok("малыш сидит на крыше дома хозяина — у самого высокого места, куда герой залезает с земли, выше подоконника",
			spot.is_finite() and absf(feet - seat.y) < 0.5 and absf(k.global_position.x - seat.x) < 0.5
			and absf(seat.x - spot.x) <= Game.KITTEN_ASIDE + 0.5 and seat.y >= spot.y and seat.y - spot.y <= Game.KITTEN_ASIDE * 1.5
			and house.floor_left.y - feet >= Game.KITTEN_ROOF and absf(World.ledge_near(feet, k.global_position.x, 4.0, 1.0) - feet) < 0.5,
			"малыш %s, место %s, земля %.1f; место считается за %.1f мс" % [str(Vector2(k.global_position.x, feet)), str(spot),
			house.floor_left.y, took])
	# Тот же день — тот же малыш на том же месте.
	var owner0: int = k.owner_i
	var at0: Vector2 = k.global_position
	k.queue_free()
	await wait(0.4)
	var again: Kitten = Kitten.of_owner(owner0)
	ok("тот же день — тот же малыш на том же месте", again != null and again.global_position.distance_to(at0) < 0.5)
	if again != null:
		again.queue_free()
	Game.kitten_key = Game.kitten_event_key()
	await wait(0.2)


# ------------------------------------------------------------------ СНЯТЬ И ОТНЕСТИ

func _rescue(house: VillageHouse, cat: VillageCat) -> void:
	var owner: int = Village.ELDER
	# Герой далеко от Мурграда: малыша ему не слышно.
	var away: Vector2 = cat.home + Vector2(-(Balance.KITTEN_HEAR + 400.0), -300.0)
	player.global_position = away
	player.vel = Vector2.ZERO
	UI.hud.clear_notes()
	var k: Kitten = Game.spawn_kitten(owner)
	ok("малыш Бабушки Мурлыки — на её крыше", k != null and k.state == Kitten.St.STUCK and k.owner_i == owner)
	if k == null:
		return
	var fish0: int = Profile.read_fish()
	var bag0: int = _bag_total()
	var saved0: int = Game.kittens_saved
	for step in 4:
		player.global_position = away   # висит на месте: падать ему некуда и незачем
		player.vel = Vector2.ZERO
		await wait(0.25)
	ok("герой далеко от Мурграда — малыша не слышно, ему ничего не сказано", not note_has("Мяу-мяу"), _notes())
	# Герой у хозяйки: ему сказано, кто зовёт на помощь, и она сама просит помочь.
	cat.say_t = 0.0
	cat.say_text = ""
	player.global_position = cat.home + Vector2(-40.0, 0.0)
	player.vel = Vector2.ZERO
	var asked: bool = await wait_until(func() -> bool: return cat.say_text == String(Village.KITTEN_HELP[owner]), 2.0)
	await wait(0.5)
	ok("герой рядом с хозяйкой — она просит снять малыша; сам малыш сидит на крыше", asked and k.state == Kitten.St.STUCK
			and Game.kittens_saved == saved0, "«%s»" % cat.say_text)
	ok("герой подошёл — ему сказано, чей малыш зовёт на помощь", note_has("Мяу-мяу! Вареник залез на крышу и боится слезть.")
			and note_has("Бабушка Мурлыка зовёт на помощь"), _notes())
	ok("пока малыш на крыше, в журнале строка о нём", _card_has("Вареник сидит на крыше — Бабушка Мурлыка просит его снять"), _card())
	# Второй раз тому же герою не говорят.
	UI.hud.clear_notes()
	await wait(1.2)
	ok("второй раз тому же герою не говорят", not note_has("Мяу-мяу"), _notes())
	# Герой лезет к малышу сам — с земли, прыжками с «вверх» и шагами по уступам, как игрок.
	var why: String = await _climb_to(house, k)
	ok("с земли к малышу герой залезает сам: прыжки с «вверх» с места и шаги по уступам", why == "", _climb_report(why, house))
	if why != "":
		# Не залез — дальше проверяем то, что от лазанья не зависит.
		_put_at(k.global_position + Vector2(-6.0, Kitten.BODY.y * 0.5 - Player.SIZE.y * 0.5))
	var picked: bool = await wait_until(func() -> bool: return k.state == Kitten.St.CARRIED, 2.0)
	ok("дошёл до малыша — он прыгнул на спину, и герою сказано, куда его нести", picked and k.carrier == player
			and note_has("Вареник прыгнул к тебе на спину") and note_has("Бабушка Мурлыка ждёт внизу"), _notes())
	# Малыш едет с героем — и на земле, в стороне от хозяйки, остаётся на спине.
	var far: Vector2 = Vector2(cat.home.x - 120.0, house.floor_left.y - Player.SIZE.y * 0.5 - 0.5)
	_put_at(far)
	await wait(0.4)
	ok("малыш едет на спине героя", k.state == Kitten.St.CARRIED and k.global_position.distance_to(Kitten.ride_point(player)) < 1.0
			and Game.kittens_saved == saved0, "малыш %s, герой %s" % [str(k.global_position), str(player.global_position)])
	ok("малыш на спине — в журнале сказано, куда его нести", _card_has("Вареник хочет домой — Бабушка Мурлыка ждёт его у своего дома"),
			_card())
	# Зашёл в гости с малышом на спине: малыш ждёт у двери.
	player.call("_enter_house", house)
	await wait(0.4)
	var waits: bool = k.state == Kitten.St.LOST and absf(k.global_position.x - house.door_pos().x) < 24.0
	player.call("_leave_house")
	var back: bool = await wait_until(func() -> bool: return k.state == Kitten.St.CARRIED, 3.0)
	ok("герой зашёл в гости — малыш ждёт у двери; вышел — малыш снова на спине", waits and back,
			"ждал %s, вернулся %s" % [str(waits), str(back)])
	# Донёс до хозяйки.
	cat.say_t = 0.0
	cat.say_text = ""
	UI.hud.clear_notes()
	_put_at(cat.home + Vector2(-20.0, 0.0))
	var home: bool = await wait_until(func() -> bool: return k.state == Kitten.St.HOME, 3.0)
	await wait(0.4)
	ok("донёс до хозяйки — она благодарит, малыш дома, счёт вырос", home and Game.kittens_saved == saved0 + 1
			and cat.say_text == String(Village.KITTEN_THANKS[owner]) and note_has("Вареник дома! Котят спасено: %d." % (saved0 + 1)),
			"«%s» | %s" % [cat.say_text, _notes()])
	var rec: Dictionary = Chronicle.list[Chronicle.list.size() - 1] if not Chronicle.list.is_empty() else {}
	var told: String = Chronicle.body(rec)
	ok("хроника мира помнит, кто снял малыша: «Котёнок Вареник снят с крыши — герой дня: …»",
			told.contains("Котёнок Вареник снят с крыши — герой дня: %s" % _hero_nick()), told)
	ok("наград нет: рыбок и вещей столько же", Profile.read_fish() == fish0 and _bag_total() == bag0,
			"рыбок %d → %d, вещей %d → %d" % [fish0, Profile.read_fish(), bag0, _bag_total()])
	var gone: bool = await wait_until(func() -> bool: return Kitten.of_owner(owner) == null, Balance.KITTEN_BYE + 2.0)
	ok("малыш убегает в дом", gone)
	await wait(0.6)
	ok("в ту же смену малыш второй раз не лезет; в журнале — счёт, строки о малыше уже нет",
			get_tree().get_nodes_in_group(Kitten.GROUP).is_empty() and Game.kitten_key == Game.kitten_event_key()
			and _card_has("Котят спасено: %d" % (saved0 + 1)) and not _card().contains("Вареник"), _card())


# ------------------------------------------------------------------ МАЛЫШИ РЫЖИКА, МЯТКИ, ЗВЁЗДОЧКИ И ЗЕЛЁНЧИКА

## У каждого хозяина свой малыш и свои слова: к каждому герой залезает сам и приносит его.
func _others() -> void:
	for owner in Village.KITTENS.keys():
		if int(owner) == Village.ELDER:
			continue
		var house: VillageHouse = World.house_of(int(owner))
		var cat: VillageCat = World.village_npcs[int(owner)] as VillageCat
		var k: Kitten = Game.spawn_kitten(int(owner)) if house != null and cat != null else null
		var name: String = String(Village.KITTENS[owner])
		if k == null:
			ok("малыш %s — на крыше дома хозяина" % name, false, "дом %s, хозяин %s" % [str(house), str(cat)])
			continue
		var saved0: int = Game.kittens_saved
		UI.hud.clear_notes()
		var why: String = await _climb_to(house, k)
		var picked: bool = await wait_until(func() -> bool: return k.state == Kitten.St.CARRIED, 1.0)
		ok("%s: герой залезает к нему с земли сам, и малыш прыгает на спину" % name, why == "" and picked
				and note_has("%s прыгнул к тебе на спину" % name), _climb_report(why, house))
		if not picked:
			k.queue_free()
			await wait(0.2)
			continue
		cat.say_t = 0.0
		cat.say_text = ""
		_put_at(cat.home + Vector2(-20.0, 0.0))
		var home: bool = await wait_until(func() -> bool: return k.state == Kitten.St.HOME, 3.0)
		await wait(0.4)
		ok("%s: донёс — хозяин благодарит своими словами, счёт вырос" % name, home and Game.kittens_saved == saved0 + 1
				and cat.say_text == String(Village.KITTEN_THANKS[owner]), "«%s»" % cat.say_text)
		await wait_until(func() -> bool: return Kitten.of_owner(int(owner)) == null, Balance.KITTEN_BYE + 2.0)


# ------------------------------------------------------------------ НОЧЬ

func _night() -> void:
	var saved0: int = Game.kittens_saved
	Game.day_number = _event_day(Game.day_number + 1)
	Game.kitten_key = ""
	Game.time_of_day = 0.3
	var up: bool = await wait_until(func() -> bool: return not get_tree().get_nodes_in_group(Kitten.GROUP).is_empty(), 2.0)
	await wait(0.8)   # герою сказано, кто зовёт на помощь: это не упрёк, убираем до ночи
	UI.hud.clear_notes()
	Game.time_of_day = Balance.NIGHT_START + 0.02
	var down: bool = await wait_until(func() -> bool: return get_tree().get_nodes_in_group(Kitten.GROUP).is_empty(), 2.0)
	await wait(0.5)
	ok("пришла ночь — малыш слез сам: событие разыграно, счёт прежний, герою никто не пеняет", up and down
			and Game.kitten_key == Game.kitten_event_key() and Game.kittens_saved == saved0 and UI.hud.notes.is_empty(), _notes())
	ok("ночью малыши на крыши не лезут", get_tree().get_nodes_in_group(Kitten.GROUP).is_empty())
	Game.time_of_day = 0.3


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func _saved() -> void:
	Game.day_number = _event_day(Game.day_number + 1)
	Game.kitten_key = ""
	Game.time_of_day = 0.3
	await wait_until(func() -> bool: return not get_tree().get_nodes_in_group(Kitten.GROUP).is_empty(), 2.0)
	var saved0: int = Game.kittens_saved
	var state: Dictionary = Game.save_state()
	Game.kittens_saved = 0
	Game.kitten_key = "чужой"
	Game.load_state(state)
	ok("счёт спасённых и разыгранное событие переживают сохранение", Game.kittens_saved == saved0 and saved0 >= 1
			and Game.kitten_key == "")
	# Файл до котят: полей нет — никого не спасали.
	for f in ["kittens_saved", "kitten_key"]:
		state.erase(f)
	Game.kittens_saved = 5
	Game.kitten_key = "чужой"
	Game.load_state(state)
	var old_file: bool = Game.kittens_saved == 0 and Game.kitten_key == ""
	Game.kittens_saved = saved0
	# Настоящая загрузка: неспасённый малыш снова сидит на крыше.
	var data: Dictionary = Save.decode(Save.encode(Save.gather()))
	Save.apply(data)
	var again: bool = await wait_until(func() -> bool:
		var all: Array = get_tree().get_nodes_in_group(Kitten.GROUP)
		return all.size() == 1 and (all[0] as Kitten).state == Kitten.St.STUCK, 3.0)
	ok("в файле до котят счёт пуст; после загрузки неспасённый малыш снова на крыше", old_file and again
			and Game.kittens_saved == saved0)
	for k in get_tree().get_nodes_in_group(Kitten.GROUP):
		k.queue_free()
	Game.kitten_key = Game.kitten_event_key()
	await wait(0.2)


# ------------------------------------------------------------------ МАСТЕРСКАЯ

func _workshop() -> void:
	Game.day_number = _event_day(Game.day_number + 1)
	Game.kitten_key = ""
	Game.creative = true
	await wait(0.5)
	var none: bool = get_tree().get_nodes_in_group(Kitten.GROUP).is_empty()
	Game.creative = false
	ok("в мастерской котят на крышах нет", none)
	Game.kitten_key = Game.kitten_event_key()


# ------------------------------------------------------------------ В ДРУГИХ КРАЯХ

## В каждом краю дома свои — сруб под снегом, базальт, грибные шляпки, кварталы Города. Малыш
## и там садится туда, куда герой залезает с земли: в каждом краю герой сам лезет к одному из
## малышей — в разных краях к разным.
func _edges() -> void:
	var owners: Array = Village.KITTENS.keys()
	owners.sort()
	var turn: int = 0
	for b in EDGES:
		make_biome(String(b), Biomes.world_seed(_seed0, String(b)))
		Game.time_of_day = 0.3
		Game.kitten_key = Game.kitten_event_key()   # малышей сажаем сами
		await wait(0.3)
		var tag: String = String(Biomes.NAMES[b])
		var seats: PackedStringArray = PackedStringArray()
		var climbed: bool = false
		for step in owners.size():
			var owner: int = int(owners[(turn + step) % owners.size()])
			var name: String = String(Village.KITTENS[owner])
			var house: VillageHouse = World.house_of(owner)
			var k: Kitten = Game.spawn_kitten(owner) if house != null else null
			if k == null:
				seats.append("%s — некуда (%s)" % [name, _no_seat(owner)])
				continue
			var feet: float = k.global_position.y + Kitten.BODY.y * 0.5
			seats.append("%s — %.0f px" % [name, house.floor_left.y - feet])
			if climbed:
				k.queue_free()
				await wait(0.1)
				continue
			var why: String = await _climb_to(house, k)
			var picked: bool = await wait_until(func() -> bool: return k.state == Kitten.St.CARRIED, 1.0)
			ok("%s: к малышу герой залезает с земли сам (%s)" % [tag, name], why == "" and picked
					and house.floor_left.y - feet >= Game.KITTEN_ROOF, _climb_report(why, house))
			climbed = true
			k.queue_free()
			await wait(0.2)
		# Бывает мир, где Мурград не поместился: там и лезть некуда — котята дома.
		var no_village: bool = World.village_houses.is_empty() and World.village_npcs.is_empty()
		ok("%s: есть дом, на крышу которого малыш залезает, — или Мурграда в этом мире нет" % tag, climbed or no_village,
				"домов %d, жителей %d: %s" % [World.village_houses.size(), World.village_npcs.size(), ", ".join(seats)])
		turn += 1
	make_biome(Biomes.MEADOW, _seed0)
	Game.time_of_day = 0.3
	await wait(0.2)


## Почему малышу жителя owner сесть некуда (для отчёта).
func _no_seat(owner: int) -> String:
	var house: VillageHouse = World.house_of(owner)
	if house == null:
		return "дома нет"
	if owner >= World.village_npcs.size() or World.village_npcs[owner] == null:
		return "хозяина нет"
	var lines: Array = house.ledges()
	if lines.is_empty():
		return "у дома нет уступов"
	var lowest: float = -INF
	for l in lines:
		for pt in (l as PackedVector2Array):
			lowest = maxf(lowest, pt.y)
	var spot: Vector2 = house.climb_spot()
	if not spot.is_finite():
		return "с земли не залезть: нижний уступ в %.0f px над землёй, прыжок — %.1f; вид дома «%s», земля %.0f" % [
				house.floor_left.y - lowest, VillageHouse.CLIMB_HOP, String(house.s()["arch"]), house.floor_left.y]
	return "место в %.0f px над землёй — ниже крыши" % (house.floor_left.y - spot.y)


# ------------------------------------------------------------------ ЛЕЗЕМ САМИ
# Герой лезет к малышу так же, как игрок: стоит на опоре (земля или уступ), идёт по ней до
# места прыжка, прыгает с «вверх» с места — и садится на самый высокий уступ не выше вершины
# прыжка с подтягиванием (VillageHouse.CLIMB_HOP). С края уступа он и сходит шагом на соседний
# уступ пониже — так же, как VillageHouse.climb_spot (сид 7777, Горы: со ската крыльца — на
# карниз, оттуда — на крышу). После каждого шага смотрим, где он оказался на самом деле, и
# ищем дорогу оттуда.

## Уступы дома и их высоты по столбцам x (шаг 1 px): _ys[j][n] — уступ j в столбце _x0 + n;
## INF — тело над уступом не стоит.
var _lines: Array = []
var _ys: Array = []
var _x0: float = 0.0
var _cols: int = 0
var _ground: float = 0.0
## Сколько раз герой прыгнул и по каким опорам прошёл (для отчёта).
var _hops: int = 0
var _path: PackedStringArray = PackedStringArray()
## Место прыжка — не уже стольких px: в более узкое игрок не попадёт. То же число у игры
## (VillageHouse.CLIMB_ROOM): малыш садится только туда, куда так залезают.
const HOP_ROOM: int = VillageHouse.CLIMB_ROOM
## Сойти шагом на уступ ниже — не дальше стольких px вниз (выше — уже прыжок).
const STEP_DOWN: float = 48.0


func _survey(house: VillageHouse) -> void:
	_lines = house.ledges()
	var span: Vector2 = house.ledge_span()
	_x0 = floorf(span.x) - 8.0
	_cols = int(ceilf(span.y) - _x0) + 9
	_ground = house.floor_left.y
	_ys.clear()
	for l in _lines:
		var col: PackedFloat32Array = PackedFloat32Array()
		col.resize(_cols)
		for n in _cols:
			col[n] = World.ledge_y(l, _x0 + float(n), Player.SIZE.x * 0.5)
		_ys.append(col)


## Высота опоры i в столбце n: уступ или земля (i = −1).
func _y_of(i: int, n: int) -> float:
	return _ground if i < 0 else float(_ys[i][n])


## Куда сажает прыжок с «вверх» с места с опоры i в столбце n: на самый высокий уступ не выше
## вершины прыжка с подтягиванием, до которого в столбце нет клеток мира (фонарь под карнизом
## прыгнуть не даёт). −2 — никуда.
func _lands(i: int, n: int) -> int:
	var from: float = _y_of(i, n)
	if from == INF:
		return -2
	var best: int = -2
	var best_y: float = from - 2.0
	for j in _lines.size():
		var y: float = float(_ys[j][n])
		if j != i and y != INF and y < best_y and y >= from - VillageHouse.CLIMB_HOP \
				and VillageHouse.hop_clear(_x0 + float(n), from, y):
			best_y = y
			best = j
	return best


## С опоры i: уступ → x, где прыгать. Ряд столбцов, из которых прыжок поднимает хоть на
## какой-то уступ, — не уже HOP_ROOM: в более узкий игрок не попадёт. На какой именно уступ
## сажает прыжок, в ряду может меняться (край ряда — сразу на конёк): игрок прыгает в ряду, а
## куда попал — оттуда и лезет дальше (_climb_to смотрит заново). x — столбец уступа, ближний к
## середине ряда, но не ближе 2 px к его краю: шаг героя не точнее полутора пикселей.
func _hops_from(i: int) -> Dictionary:
	var out: Dictionary = {}
	var longest: Dictionary = {}
	var n: int = 0
	while n < _cols:
		if _lands(i, n) < 0:
			n += 1
			continue
		var start: int = n
		while n < _cols and _lands(i, n) >= 0:
			n += 1
		var length: int = n - start
		if length < HOP_ROOM:
			continue
		var mid: float = float(start) + float(length - 1) * 0.5
		var nearest: Dictionary = {}
		for m in range(start, n):
			var to: int = _lands(i, m)
			if not nearest.has(to) or absf(float(m) - mid) < absf(float(int(nearest[to])) - mid):
				nearest[to] = m
		for to in nearest.keys():
			if length <= int(longest.get(to, 0)):
				continue
			longest[to] = length
			out[to] = _x0 + clampf(float(int(nearest[to])), float(start) + 2.0, float(n - 1) - 2.0)
	return out


## С уступа i — шагом на уступ пониже: уступ → x, куда идти (уже над ним, за краем i). Уступы
## перекрываются хотя бы в одном столбце, j не выше i больше чем на 2 px и не ниже STEP_DOWN, и
## между ними нет клеток мира.
func _walks_from(i: int) -> Dictionary:
	var out: Dictionary = {}
	if i < 0:
		return out
	for j in _lines.size():
		if j == i:
			continue
		var joint: int = -1
		for n in _cols:
			var yi: float = float(_ys[i][n])
			var yj: float = float(_ys[j][n])
			if yi == INF or yj == INF or yj < yi - 2.0 or yj > yi + STEP_DOWN:
				continue
			if VillageHouse.hop_clear(_x0 + float(n), yj, yi):
				joint = n
				break
		if joint < 0:
			continue
		# Куда идти: ближний к стыку столбец, где под героем уже только j.
		var best: int = -1
		for n in _cols:
			if float(_ys[j][n]) == INF or float(_ys[i][n]) != INF:
				continue
			if best < 0 or absi(n - joint) < absi(best - joint):
				best = n
		if best >= 0:
			out[j] = _x0 + float(best + (4 if best > joint else -4))
	return out


## Первый шаг по кратчайшей дороге с опоры start к уступу goal: Vector3(x, уступ, 1 — сойти
## шагом / 0 — прыгнуть с «вверх» в столбце x). Vector3.INF — дороги нет.
func _first_hop(start: int, goal: int) -> Vector3:
	var parent: Dictionary = {}
	var seen: Dictionary = {start: true}
	var frontier: Array = [start]
	while not frontier.is_empty() and not seen.has(goal):
		var next: Array = []
		for i in frontier:
			var moves: Array = [[_hops_from(int(i)), 0.0], [_walks_from(int(i)), 1.0]]
			for mv in moves:
				var to: Dictionary = mv[0]
				for j in to.keys():
					if seen.has(j):
						continue
					seen[j] = true
					parent[j] = [int(i), float(to[j]), float(mv[1])]
					next.append(j)
		frontier = next
	if goal == start or not seen.has(goal):
		return Vector3.INF
	var j: int = goal
	while int(parent[j][0]) != start:
		j = int(parent[j][0])
	return Vector3(float(parent[j][1]), float(j), float(parent[j][2]))


## Опора под героем: номер уступа, −1 — земля, −2 — в воздухе.
func _standing() -> int:
	if not player.on_ground:
		return -2
	if not player.on_ledge:
		return -1
	var feet: float = player.global_position.y + Player.SIZE.y * 0.5
	var best: int = -1
	var best_d: float = 1.5
	for j in _lines.size():
		var y: float = World.ledge_y(_lines[j], player.global_position.x, Player.SIZE.x * 0.5)
		if y != INF and absf(y - feet) < best_d:
			best_d = absf(y - feet)
			best = j
	return best


## Уступ дома, на котором лежит точка p. −1 — такого нет.
func _line_at(p: Vector2) -> int:
	for j in _lines.size():
		var line: PackedVector2Array = _lines[j]
		if p.x >= line[0].x - 0.5 and p.x <= line[line.size() - 1].x + 0.5 and absf(VillageHouse.line_y(line, p.x) - p.y) < 0.5:
			return j
	return -1


## Дойти вводом по опоре до столбца x (k взял героя на спину раньше — тоже дошёл).
func _walk_to(x: float, k: Kitten) -> bool:
	for attempt in 3:
		var t0: float = now()
		while absf(player.global_position.x - x) > 1.5 and now() - t0 < 8.0 and k.state != Kitten.St.CARRIED:
			var right: bool = x > player.global_position.x
			release(KEY_A if right else KEY_D)
			hold(KEY_D if right else KEY_A)
			await get_tree().physics_frame
		release(KEY_A)
		release(KEY_D)
		await wait(0.2)
		if k.state == Kitten.St.CARRIED or absf(player.global_position.x - x) <= 3.0:
			return true
	return false


## Прыжок с «вверх» с места: клавиша зажата до посадки.
func _hop_up() -> void:
	release(KEY_W)
	await wait(0.1)
	hold(KEY_W)
	await wait(0.25)
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	release(KEY_W)
	await wait(0.1)


## Герой лезет к малышу k на дом house сам, с земли. "" — малыш у него на спине; иначе — на
## чём застрял.
func _climb_to(house: VillageHouse, k: Kitten) -> String:
	_survey(house)
	_hops = 0
	_path = PackedStringArray(["земля"])
	var spot: Vector2 = house.climb_spot()
	var goal: int = _line_at(spot)
	if goal < 0:
		return "место малыша %s — не на уступе дома" % str(spot)
	clear_input()
	player.bird_end()
	player.feather_fall = false
	player.inv.selected = empty_slot()
	var start: Vector3 = _first_hop(-1, goal)
	if not start.is_finite():
		return "с земли к месту малыша дороги нет"
	player.global_position = Vector2(start.x, _ground - Player.SIZE.y * 0.5 - 0.5)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	await wait(0.2)
	if _standing() != -1 or absf(player.global_position.y + Player.SIZE.y * 0.5 - _ground) > 1.0:
		return "у стены дома герой не стоит на земле: ступни %.1f, земля %.1f" % [player.global_position.y + Player.SIZE.y * 0.5, _ground]
	for step in 14:
		if k.state == Kitten.St.CARRIED:
			return ""
		var cur: int = _standing()
		if cur == -2:
			return "герой в воздухе"
		if cur == goal:
			if not await _walk_to(spot.x, k):
				return "по уступу до малыша не дошёл: герой %s, малыш %s" % [str(player.global_position), str(k.global_position)]
			await wait(0.3)
			continue
		var hop: Vector3 = _first_hop(cur, goal)
		if not hop.is_finite():
			return "с опоры %d к малышу дороги нет" % cur
		if hop.z > 0.5:
			# Шагом с края на уступ пониже: дошёл — смотрим, где стоит.
			await _walk_to(hop.x, k)
			await wait_until(func() -> bool: return player.on_ground, 1.5)
			_path.append("шаг %.0f" % (_ground - (player.global_position.y + Player.SIZE.y * 0.5)))
			continue
		if not await _walk_to(hop.x, k):
			return "до места прыжка x=%.0f не дошёл: герой %s" % [hop.x, str(player.global_position)]
		var feet0: float = player.global_position.y + Player.SIZE.y * 0.5
		await _hop_up()
		_hops += 1
		var feet: float = player.global_position.y + Player.SIZE.y * 0.5
		_path.append("%.0f" % (_ground - feet))
		if feet > feet0 - 4.0:
			return "прыжок с «вверх» в x=%.0f не поднял: ступни %.1f → %.1f, ждал уступ %d; %s" % [hop.x, feet0, feet,
					int(hop.y), _around(hop.x)]
	return "" if k.state == Kitten.St.CARRIED else "за четырнадцать прыжков не добрался"


## Как герой лез: на чём застрял (или «дошёл»), сколько прыгал, по каким высотам над землёй и
## как высоко сидит малыш — из всей высоты дома.
func _climb_report(why: String, house: VillageHouse) -> String:
	var roof: float = INF
	for l in house.ledges():
		roof = minf(roof, VillageHouse.line_top(l))
	return "%s; прыжков %d, путь %s; малыш на высоте %.0f px, дом — %.0f px" % [why if why != "" else "дошёл", _hops,
			" → ".join(_path), house.floor_left.y - house.climb_spot().y, house.floor_left.y - roof]


## Что вокруг героя в столбце x (для разбора провала): уступы над землёй и клетки мира.
func _around(x: float) -> String:
	var heights: PackedStringArray = PackedStringArray()
	for j in _lines.size():
		var y: float = World.ledge_y(_lines[j], x, Player.SIZE.x * 0.5)
		if y != INF:
			heights.append("%d: %.1f" % [j, _ground - y])
	var cells: PackedStringArray = PackedStringArray()
	var c: Vector2i = World.world_to_cell(player.global_position)
	for dx in range(-1, 2):
		var column: PackedStringArray = PackedStringArray()
		for dy in range(-5, 2):
			column.append(str(World.get_tile_v(c + Vector2i(dx, dy))))
		cells.append("[%d: %s]" % [dx, " ".join(column)])
	return "уступы над землёй {%s}; клетки от −5 до +1: %s; на земле %s, на уступе %s, под уступом %s, герой %s" % [
			", ".join(heights), " ".join(cells), str(player.on_ground), str(player.on_ledge), str(player.under_ledge()),
			str(player.global_position)]


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Строки карточки мира в журнале, где говорится о котятах.
func _card() -> String:
	var out: PackedStringArray = PackedStringArray()
	for row in UI.journal.world_card():
		var line: String = String(row[0])
		if line.contains("Котят") or line.contains("крыш") or line.contains("хочет домой"):
			out.append(line)
	return " | ".join(out)


func _card_has(line: String) -> bool:
	for row in UI.journal.world_card():
		if String(row[0]) == line:
			return true
	return false


func _bag_total() -> int:
	var n: int = 0
	for s in player.inv.slots:
		if not s.is_empty():
			n += s.count
	return n


## Поставить героя в точку at (середина тела), стоящим: уступ под ним ловит его тем же ходом.
func _put_at(at: Vector2) -> void:
	clear_input()
	player.global_position = at + Vector2(0.0, -0.1)
	player.vel = Vector2.ZERO
	player.on_ground = true
	player.on_ledge = false
	player.on_slope = false
	player.set("_ledge_from", -INF)


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)


## Ник героя — как его пишет хроника мира.
func _hero_nick() -> String:
	return Chronicle.nick_of(player)
