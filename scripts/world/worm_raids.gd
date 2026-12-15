class_name WormRaids
extends RefCounted
## Набеги диких червей на ящики запроса (docs/worms.md, этап 4). Считает хост: Game
## держит один WormRaids на забег и зовёт tick().
##
## Ночью к ящику, в который носит ручной червь, может прийти дикий: шанс PET_RAID_CHANCE,
## не больше одного набега на хозяина за ночь; хозяина нет в игре — его ящики не трогают
## (и если он вышел уже после заката, когда набег был разыгран);
## пустой ящик дикому не нужен. Свет у ящика, стена вокруг или сытый пирогом сторож
## (WormPets.box_guard) — и дикий уходит ни с чем, а хозяин слышит, что его спасло. Без
## защиты за PET_RAID_WARN с до него дрожит земля, потом он вылезает у ящика и жуёт
## PET_RAID_TIME с (GiantWorm.raider): ударь, посвети или угости — уползёт; дожевал —
## съедает половину и опрокидывает ящик (WormPets.raid_eat).

const SALT: int = 0x52414944

## Смена, на ночь которой набеги уже разыграны.
var night: int = -1
## Набеги этой ночи: {"cell": клетка ящика, "t": через сколько секунд, "warned": земля уже
## дрожит, "rumble": до следующей крошки}.
var plan: Array = []


## Жребий набега: от сида мира, смены и хозяина — одна и та же ночь всегда одинакова.
static func rng(seed: int, day: int, key: int) -> RandomNumberGenerator:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = (seed ^ SALT) + day * 7919 + key * 104729
	return r


## Выпал ли хозяину uid набег в ночь смены day.
static func rolls(seed: int, day: int, uid: int) -> bool:
	return rng(seed, day, uid).randf() < Balance.PET_RAID_CHANCE


func tick(dt: float) -> void:
	if Game.time_of_day >= Balance.NIGHT_START and night != Game.day_number:
		night = Game.day_number
		plan = plan_night()
	var k: int = plan.size() - 1
	while k >= 0:
		var r: Dictionary = plan[k]
		r["t"] = float(r["t"]) - dt
		if bool(r["warned"]):
			r["rumble"] = float(r["rumble"]) - dt
			if float(r["rumble"]) <= 0.0:
				r["rumble"] = 0.8
				_rumble(r["cell"])
		if float(r["t"]) <= 0.0 and not _step(r):
			plan.remove_at(k)
		k -= 1


## Набеги этой ночи: у каждого хозяина, который сейчас в игре, — жребий и один из его
## непустых ящиков запроса.
func plan_night() -> Array:
	var by_owner: Dictionary = {}
	for m in World.machines.values():
		var box: RequestBox = m as RequestBox
		if box == null or not is_instance_valid(box) or box.is_queued_for_deletion() or box.is_bare():
			continue
		var burrow: WormBurrow = WormPets.burrow_of(box)
		if burrow == null or burrow.owner_hero() == null:
			continue
		if not by_owner.has(burrow.owner_uid):
			by_owner[burrow.owner_uid] = []
		(by_owner[burrow.owner_uid] as Array).append(box.cell)
	var out: Array = []
	for uid in by_owner:
		var r: RandomNumberGenerator = rng(World.world_seed, Game.day_number, int(uid))
		if r.randf() >= Balance.PET_RAID_CHANCE:
			continue
		var cells: Array = by_owner[uid]
		cells.sort()
		out.append({"cell": cells[r.randi() % cells.size()], "warned": false, "rumble": 0.0,
				"t": r.randf_range(Balance.PET_RAID_DELAY.x, Balance.PET_RAID_DELAY.y)})
	return out


## Набег на ящик в клетке cell без жребия (сценарии и отладка): через delay секунд.
func raid_box(cell: Vector2i, delay: float = 0.0) -> void:
	plan.append({"cell": cell, "warned": false, "rumble": 0.0, "t": delay})


## Шаг набега: дикий пришёл к ящику — защищён ли он; нет — дрожит земля; после неё ещё
## раз нет — вылезает. true — набег продолжается.
func _step(r: Dictionary) -> bool:
	var box: RequestBox = World.machines.get(r["cell"]) as RequestBox
	if box == null or not is_instance_valid(box) or box.is_queued_for_deletion() or box.is_bare():
		return false   # ящик сняли или он пуст: дикому нечего есть
	# Хозяин вышел из мира, пока дикий полз (набеги разыгрывают на закате — тогда он ещё был
	# тут): защитить ящик некому, и дикий уходит ни с чем. Отсутствие ничего не стоит.
	var home: WormBurrow = WormPets.burrow_of(box)
	if home == null or home.owner_hero() == null:
		return false
	var guard: String = WormPets.box_guard(box)
	if guard != "":
		var who: String = Tr.s(String(BiomeStyle.worm(World.biome).get("name", "Дикий червь")))   # i18n: таблица — имя червя края
		WormPets.tell_box_owner(box, WormPets.raid_saved_text(guard, who), Color(0.75, 1.0, 0.7))
		return false
	if not bool(r["warned"]):
		r["warned"] = true
		r["t"] = Balance.PET_RAID_WARN
		WormPets.tell_box_owner(box,
				"Земля дрожит у ящика запроса! Ползёт дикий червь: поставь рядом фонарь или прогони его.",   # i18n: таблица — ключ, переводит показ (tell)
				Color(1.0, 0.6, 0.5))
		return true
	var seed: int = rng(World.world_seed, Game.day_number, box.cell.x * 4099 + box.cell.y).randi()
	World.add_world_node(GiantWorm.raider(box, seed))
	return false


## Земля дрожит у ящика: крошка породы под ним и глухой стук — и у клиентов рядом.
func _rumble(cell: Vector2i) -> void:
	var ground: Vector2i = cell + Vector2i(0, 1)
	var tid: int = World.get_tile_v(ground)
	var at: Vector2 = World.cell_to_world(ground)
	NetPlayers.play_fx(NetCodec.Fx.CHIP_TILE, at, tid)
	Sfx.play_at("break", at, -10.0, 0.5)
	if Net.is_host():
		NetPlayers.send_fx(NetCodec.Fx.CHIP_TILE, at, tid)
		NetPlayers.send_sound(at, "break", -10.0, 0.5)
