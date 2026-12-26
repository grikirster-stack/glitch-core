extends RefCounted
## Формы двора (ADR-038, ADR-039). Первый результат остаётся у всей игры:
## смена может кончиться, постройку можно забрать, а цветок вырастить позже.

const GATE := 6
const SHAPES: Dictionary = {
	"Rod": 1, "Bench": 2, "Oven": 2, "Stall": 3, "Seller": 3, "WormBurrow": 4,
	"Cart": 5, "SignalLamp": 7, "Siren": 7, "Guard": 7, "Clockwork": 8,
}


## У работников и норы есть хозяин, у остальных построек — кто поставил.
## В старых одиночных мирах ноль означает свой двор. У соседей свои ключи.
## По сети история общая: годится постройка любого игрока, но не хранителя мира и не Снежка с Ириской.
static func _ours(m) -> bool:
	if m.kept or m.is_queued_for_deletion() or World.machines.get(m.cell) != m:
		return false
	if Net.is_online():
		var owner: int = m.owner_uid if "owner_uid" in m else 0
		return Game.fair.sites.bot_id(m.placed_by) == 0 and Game.fair.sites.bot_id(owner) == 0
	var uid: int = WormPets.uid_of(Game.local_player)
	if m.placed_by != 0 and m.placed_by != uid:
		return false
	return not ("owner_uid" in m) or m.owner_uid == uid or m.owner_uid == 0


## Дверь — тайл без хозяина. У неё проверяем, чьим лучом открыта створка.
static func record(machine, shape: int = 0) -> void:
	if Game.on_paper or not is_instance_valid(machine) or not Net.is_authority():
		return   # клиенту дела двора считает хост
	if shape == 0:
		shape = SHAPES.get(machine.kind, 0)
	if shape < 1 or shape > 8 or (Game.star_song.worked & (1 << shape)) != 0:
		return
	if is_instance_valid(Game.star_echo) and Game.star_echo.enabled() and _ours(machine):
		Game.star_song.remember(shape)
		Game.star_echo.share()


## При входе и перед выбором формы. В старом сохранении у некоторых машин
## видна лишь последняя смена. Из общих доходов не угадываем: рыбку ловят
## и вручную, а покупателю можно продать товар прямо из лап.
static func recover() -> void:
	if not is_instance_valid(Game.star_echo) or not Game.star_echo.enabled() or not Net.is_authority():
		return
	var was: int = Game.star_song.worked
	for machine in World.machines.values():
		if not is_instance_valid(machine):
			continue
		var shape: int = SHAPES.get(machine.kind, 0)
		if shape == 0 or (Game.star_song.worked & (1 << shape)) != 0:
			continue
		if _ours(machine) and _finished(machine):
			Game.star_song.remember(shape)
	if World.beams != null and (Game.star_song.worked & (1 << GATE)) == 0:
		for idx in World.beams.lit_doors:
			if World.tiles[idx] == IDs.T.LIGHT_DOOR_OPEN:
				for source in World.beams.lit_doors[idx]:
					record(source, GATE)
	if Game.star_song.worked != was:
		Game.star_echo.share()


static func _finished(m) -> bool:
	match m.kind:
		"Rod", "Bench", "Cart", "Seller", "Guard":
			return m.moved > 0
		"Oven":
			return m.made > 0
		"WormBurrow":
			return m.has_worm and m.trips > 0
		"SignalLamp":
			return m.lit_color != 0
		"Siren":
			return m.blasts > 0
		"Clockwork":
			return m.ran_tape()
	return false
