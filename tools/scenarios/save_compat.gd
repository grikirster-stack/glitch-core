extends ScenarioBase
## Сохранения прошлых релизов открываются в этой версии. В tools/fixtures/saves лежат настоящие
## файлы старых версий: каждую запускали со сценарием make_fixture.gd (команда
## python tools/save_compat_fixture.py <тег>). Та версия ставила в небе все свои постройки,
## клала в сундуки все свои предметы, ставила в ряд клетки всех видов, давала герою вещи и писала
## мир своим Save.save_game. Рядом с файлом — <тег>.expect: что было в мире по словам той версии.
## Здесь каждый файл открывается этой версией:
##  * загрузка проходит;
##  * клетки — те, что в файле: каждого вида не меньше 95 % на своих местах (новая версия
##    вправе дополнить старый мир — например, пробить колодец к Мурграду), а виды из MIGRATED
##    становятся своей заменой;
##  * постройки стоят на своих клетках (снятые виды заменяет Save.machine_refund — им можно
##    пропасть), в сундуках и у героя те же вещи, герой там же и с тем же здоровьем;
##  * мир живёт после загрузки, эта версия его пересохраняет и снова открывает.
## Сняли вид клетки, постройку или предмет нарочно — старым мирам нужна замена (MIGRATED здесь,
## Save.machine_refund, Save.convert_legacy), и ожидание правится вместе с ней.

const DIR: String = "res://tools/fixtures/saves/"
## Самая старая версия со сценариями, середина и последний релиз на 20.12.2026.
const TAGS: Array = ["v0.20.0", "v0.60.0", "v0.93.4"]
## Виды клеток, которые эта версия при загрузке переделывает нарочно: было → стало.
const MIGRATED: Dictionary = {
	"RELAY_CORE": "AIR",            # ядро релея — теперь постройка RainbowCore (Save._migrate_relay_tiles)
	"LIGHT_DOOR_OPEN": "LIGHT_DOOR",  # световая дверь открыта, только пока в неё бьёт луч
}
## Доля клеток вида, которая обязана остаться на месте.
const KEEP: float = 0.95


func run() -> void:
	player.invuln = 1.0e9
	for tag in TAGS:
		await _check(String(tag))
	finish()


func _check(tag: String) -> void:
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(DIR + tag + ".sav")
	var expect = JSON.parse_string(FileAccess.get_file_as_string(DIR + tag + ".expect"))
	if bytes.is_empty() or not (expect is Dictionary):
		ok("%s: файл и ожидание на месте" % tag, false, "%d байт" % bytes.size())
		return
	var slot: String = "compat_" + tag.replace(".", "_")
	var f: FileAccess = FileAccess.open(Save.path_for(slot), FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()
	var world_in_file = Save.decode(bytes).get("world", {})
	var file_tiles: PackedByteArray = world_in_file.get("tiles", PackedByteArray()) if world_in_file is Dictionary \
			else PackedByteArray()
	var loaded: bool = Save.load_game(slot)
	ok("%s: сохранение открылось" % tag, loaded, Save.last_error)
	if not loaded:
		_remove(slot)
		return
	_tiles(tag, file_tiles)
	var now: Dictionary = JSON.parse_string(JSON.stringify(_state()))
	_machines(tag, expect["machines"], now["machines"])
	_counts("%s: в сундуках те же вещи" % tag, expect["chests"], now["chests"])
	_counts("%s: у героя те же вещи" % tag, expect["inv"], now["inv"])
	ok("%s: герой там же и с тем же здоровьем" % tag, str(expect["player"]) == str(now["player"])
			and is_equal_approx(float(expect["hp"]), float(now["hp"])),
			"клетка %s → %s, здоровье %s → %s" % [expect["player"], now["player"], expect["hp"], now["hp"]])
	await wait(3.0)
	ok("%s: мир живёт после загрузки" % tag, is_instance_valid(player) and not bool(player.get("dead")),
			"построек %d" % World.machines.size())
	var again: String = slot + "_again"
	var resaved: bool = Save.save_game(again)
	ok("%s: эта версия его пересохраняет и снова открывает" % tag, resaved and Save.load_game(again),
			Save.last_error)
	_remove(slot)
	_remove(again)


## Каждого вида клеток из файла на своих местах не меньше KEEP; виды из MIGRATED — своей заменой.
func _tiles(tag: String, file_tiles: PackedByteArray) -> void:
	if file_tiles.size() != World.tiles.size():
		ok("%s: клетки мира — те, что в файле" % tag, false, "в файле %d, в мире %d" % [file_tiles.size(),
				World.tiles.size()])
		return
	var names: Array = IDs.T.keys()
	var total: Dictionary = {}
	var kept: Dictionary = {}
	var moved: Dictionary = {}
	for i in file_tiles.size():
		var a: int = file_tiles[i]
		var b: int = World.tiles[i]
		total[a] = int(total.get(a, 0)) + 1
		var want: int = a
		var name: String = String(names[a]) if a < names.size() else str(a)
		if MIGRATED.has(name):
			want = IDs.T.id_of(MIGRATED[name], a)
		if b == want:
			kept[a] = int(kept.get(a, 0)) + 1
		elif a != b:
			var key: String = "%s>%s" % [name, String(names[b]) if b < names.size() else str(b)]
			moved[key] = int(moved.get(key, 0)) + 1
	var lost: Array = []
	for a in total.keys():
		var share: float = float(kept.get(a, 0)) / float(total[a])
		if share < KEEP:
			lost.append("%s %d из %d" % [String(names[a]) if int(a) < names.size() else str(a), int(kept.get(a, 0)),
					int(total[a])])
	ok("%s: клетки мира — те, что в файле" % tag, lost.is_empty(), "видов %d; не на месте: %s; переделано: %s"
			% [total.size(), lost, moved])


func _machines(tag: String, before: Array, after: Array) -> void:
	var missing: Array = []
	for rec in before:
		var kind: String = String(rec).get_slice("@", 0)
		if not after.has(rec) and Save.machine_refund(kind).is_empty():
			missing.append(rec)
	ok("%s: постройки на своих клетках" % tag, missing.is_empty(), "было %d, стало %d; пропали %s"
			% [before.size(), after.size(), missing.slice(0, 12)])


func _counts(label: String, before: Dictionary, after: Dictionary) -> void:
	var names: Array = IDs.I.keys()
	var diffs: Array = []
	for k in before.keys():
		if int(before[k]) != int(after.get(k, 0)):
			diffs.append("%s %d → %d" % [names[int(k)] if int(k) < names.size() else k, int(before[k]),
					int(after.get(k, 0))])
	for k in after.keys():
		if not before.has(k):
			diffs.append("%s 0 → %d" % [names[int(k)] if int(k) < names.size() else k, int(after[k])])
	ok(label, diffs.is_empty(), "отличий %d: %s" % [diffs.size(), diffs.slice(0, 12)])


## То же, что make_fixture.gd пишет в .expect: постройки по клеткам, вещи, где стоит герой.
func _state() -> Dictionary:
	var d: Dictionary = Save.gather()
	var machines: Array = []
	for rec in d.get("machines", []):
		if rec is Dictionary:
			var c: Vector2i = rec.get("cell", Vector2i(-1, -1))
			machines.append("%s@%d,%d" % [String(rec.get("kind", "?")), c.x, c.y])
	machines.sort()
	var chests: Dictionary = {}
	for c in World.machines.keys():
		var m = World.machines[c]
		if m is Chest:
			for st in m.slots:
				if st != null and st.count > 0:
					chests[str(st.id)] = int(chests.get(str(st.id), 0)) + st.count
	var inv: Dictionary = {}
	for id in range(1, IDs.I.keys().size()):
		var n: int = player.inv.count_of(id)
		if n > 0:
			inv[str(id)] = n
	var pc: Vector2i = World.world_to_cell(player.global_position)
	return {"machines": machines, "chests": chests, "inv": inv, "player": [pc.x, pc.y], "hp": player.hp}


func _remove(slot: String) -> void:
	var path: String = ProjectSettings.globalize_path(Save.path_for(slot))
	if FileAccess.file_exists(Save.path_for(slot)):
		DirAccess.remove_absolute(path)
