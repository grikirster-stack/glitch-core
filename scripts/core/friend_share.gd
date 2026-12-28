class_name FriendShare
extends RefCounted
## Офлайн-копии по ADR-033. Конверт не содержит названий, ников или состояния профиля.
## При предпросмотре ничего не пишем. Импорт заново проверяет данные перед записью.

const VERSION: int = 1
const MAGIC: String = "MURC"
const HEADER: int = 12
const EXT: String = "murcopy"
const TEXT_PREFIX: String = "murcopy1:"
const MAP_LIMIT: int = 2 * 1024 * 1024
const RAW_LIMIT: int = 8 * 1024 * 1024
const SCHEME_LIMIT: int = 16 * 1024
const SCHEME_RAW_LIMIT: int = 64 * 1024
const PATCH_LIMIT: int = 1024
const MAP_MACHINES_MAX: int = 2048
const PROFILE_MAX: int = 24
const MAP_PREFIX: String = "s_MurCopy_"
const DRAFTS: String = "patches"
const MAP: String = "map"
const SCHEME: String = "scheme"
const PATCH: String = "patch"


static func shown_kind(kind: String) -> String:
	match kind:
		MAP: return Tr.s("Карта друга")
		SCHEME: return Tr.s("Схема друга")
		PATCH: return Tr.s("Нашивка друга")
	return ""


## Вид копии у того, кто её отправляет: своё, без «друга» (окно «Поделиться»).
static func sent_kind(kind: String) -> String:
	match kind:
		MAP: return Tr.s("Карта")
		SCHEME: return Tr.s("Схема")
		PATCH: return Tr.s("Нашивка")
	return ""


static func _whole(v: Variant, lo: int, hi: int) -> bool:
	return (v is int or (v is float and is_finite(v) and floor(v) == v)) and v >= lo and v <= hi


static func _xy(v: Variant, w: int, h: int) -> bool:
	return v is Array and v.size() == 2 and _whole(v[0], 0, w - 1) and _whole(v[1], 0, h - 1)


static func _ints(row: Array) -> Array:
	var clean: Array = []
	for n in row:
		clean.append(int(n))
	return clean


static func _scheme(payload: Dictionary) -> Dictionary:
	var raw: Variant = payload.get("cells")
	var rays: Variant = payload.get("beams", [])
	if not (raw is Array) or raw.is_empty() or raw.size() > SchemeBook.CELLS_MAX \
			or not (rays is Array) or rays.size() > 24:
		return {}
	var cells: Array = []
	var used: Dictionary = {}
	for c in raw:
		if not (c is Array) or c.size() != 5 or not _xy(c.slice(0, 2), 25, 17) \
				or not _whole(c[2], 1, IDs.I.size() - 1) or not _whole(c[3], -1, 7) \
				or not _whole(c[4], -1, 0xFFFFFF):
			return {}
		var at := Vector2i(int(c[0]), int(c[1]))
		if used.has(at) or not DB.item_defs.has(int(c[2])) or not (int(c[2]) == IDs.I.LIGHT_DOOR or GhostPlan.LOGIC_KINDS.has(GhostPlan.kind_of(int(c[2])))):
			return {}
		used[at] = true
		cells.append(_ints(c))
	var beams: Array = []
	for b in rays:
		if not (b is Array) or b.size() != 5 or not _xy(b.slice(0, 2), 25, 17) \
				or not _xy(b.slice(2, 4), 25, 17) or not _whole(b[4], 0, 7):
			return {}
		beams.append(_ints(b))
	return {"kind": SCHEME, "cells": cells, "beams": beams}


static func _map(payload: Dictionary) -> Dictionary:
	var kind: Variant = payload.get("biome")
	var canvas: Variant = payload.get("canvas")
	var tiles: Variant = payload.get("tiles")
	var fluid: Variant = payload.get("fluid")
	var surface: Variant = payload.get("surface")
	var buildings: Variant = payload.get("buildings")
	var start: Variant = payload.get("start")
	var seed: Variant = payload.get("seed")
	var village: Variant = payload.get("village")
	var n: int = World.W * World.H
	var packed_chars: int = ceili(float(n) / 3.0) * 4
	if not (kind is String) or not Biomes.is_known(kind) or not (canvas is String) or not Creative.CANVASES.has(canvas) \
			or not (tiles is String) or tiles.length() != packed_chars or not (fluid is String) or fluid.length() != packed_chars \
			or not (surface is Array) or surface.size() != World.W or not (buildings is Array) \
			or buildings.size() > MAP_MACHINES_MAX or not _whole(seed, 0, 0xFFFFFFFF) \
			or not _whole(village, -1, World.V_DEEP) or not (start is Array) \
			or (not start.is_empty() and not _xy(start, World.W, World.H)):
		return {}
	if not base64_text(tiles) or not base64_text(fluid):
		return {}
	var tile_bytes: PackedByteArray = Marshalls.base64_to_raw(tiles)
	var water_bytes: PackedByteArray = Marshalls.base64_to_raw(fluid)
	if tile_bytes.size() != n or water_bytes.size() != n:
		return {}
	for i in n:
		if tile_bytes[i] >= IDs.T.size() or _omitted_tile(tile_bytes[i]) or water_bytes[i] > World.FLUID_MAX:
			return {}
	for h in surface:
		if not _whole(h, 0, World.H - 1):
			return {}
	var kept: Array = []
	var seen: Dictionary = {}
	for b in buildings:
		if not (b is Array) or b.size() != 5 or not _xy(b.slice(0, 2), World.W, World.H) \
				or not (b[2] is String) or not GhostPlan.LOGIC_KINDS.has(b[2]) \
				or not _whole(b[3], 0, 7) or not _whole(b[4], -1, 7):
			return {}
		var cell: int = int(b[1]) * World.W + int(b[0])
		if seen.has(cell) or not _building_setting(b[2], int(b[4])):
			return {}
		seen[cell] = true
		kept.append([int(b[0]), int(b[1]), b[2], int(b[3]), int(b[4])])
	return {"kind": MAP, "biome": kind, "canvas": canvas, "seed": int(seed), "village": int(village),
			"tiles": Marshalls.raw_to_base64(tile_bytes), "fluid": Marshalls.raw_to_base64(water_bytes),
			"surface": _ints(surface), "start": _ints(start), "buildings": kept}


static func _omitted_tile(id: int) -> bool:
	return id == IDs.T.TERMINAL or id == IDs.T.RELAY_CORE or (id >= IDs.T.CUSTOM_0 and id <= IDs.T.CUSTOM_7)


static func _building_setting(kind: String, setting: int) -> bool:
	if setting == -1:
		return true
	match kind:
		"Ember": return Ember.COLORS.has(setting)
		"Shutter": return setting == Shutter.MODE_YES or setting == Shutter.MODE_NOT
		"ColorGlass": return setting >= 1 and setting <= 7
		"Mirror": return setting == 1
	return false


static func normalize(payload: Variant) -> Dictionary:
	if not (payload is Dictionary):
		return {}
	match payload.get("kind", ""):
		MAP: return _map(payload)
		SCHEME: return _scheme(payload)
		PATCH:
			var code: Variant = payload.get("cells")
			if code is String and code.length() == Atelier.CELLS:
				var safe: String = Atelier.encode(Atelier.decode(code))
				if safe != "":
					return {"kind": PATCH, "cells": safe}
	return {}


static func patch(cells: PackedByteArray) -> Dictionary:
	if cells.size() != Atelier.CELLS:
		return {}
	for cell in cells:
		if cell >= Atelier.PALETTE.size():
			return {}
	return normalize({"kind": PATCH, "cells": Atelier.encode(cells)})


static func scheme(page: Dictionary) -> Dictionary:
	var safe: Dictionary = SchemeBook.clean(page)
	if safe.is_empty():
		return {}
	var cells: Array = []
	for c in safe["cells"]:
		# Что написано на экране — свой текст: в файл для друга идёт пустой экран.
		var blank: bool = int(c[2]) == IDs.I.SCREEN
		cells.append([c[0], c[1], c[2], -1 if blank else c[4], -1 if blank else c[5]])
	return normalize({"kind": SCHEME, "cells": cells, "beams": safe["beams"]})


## Источник — локальный слот мастерской. Ни один словарь из сохранения не уходит в файл копии.
static func map_from_slot(slot: String) -> Dictionary:
	var f := FileAccess.open(Save.path_for(slot), FileAccess.READ)
	if f == null or f.get_length() < Save.HEADER_SIZE or f.get_length() > RAW_LIMIT:
		return {}
	var bytes: PackedByteArray = f.get_buffer(f.get_length())
	if bytes.size() < Save.HEADER_SIZE or bytes.decode_u32(8) > RAW_LIMIT:
		return {}
	var previous_error: String = Save.last_error
	var d: Dictionary = Save.decode(bytes)
	Save.last_error = previous_error
	var g: Variant = d.get("game", {})
	var w: Variant = d.get("world", {})
	if not (g is Dictionary) or not bool(g.get("creative", false)) or d.has("session") or d.has("players") \
			or not (w is Dictionary) or not (w.get("tiles") is PackedByteArray) \
			or not (w.get("fluid") is PackedByteArray) or not (w.get("surface") is PackedInt32Array):
		return {}
	var tiles: PackedByteArray = w["tiles"].duplicate()
	for i in tiles.size():
		if _omitted_tile(tiles[i]):
			tiles[i] = IDs.T.PANEL
	var buildings: Array = []
	var saved_buildings: Variant = d.get("machines", [])
	if not (saved_buildings is Array):
		return {}
	for b in saved_buildings:
		if not (b is Dictionary) or not GhostPlan.LOGIC_KINDS.has(String(b.get("kind", ""))) \
				or not (b.get("cell") is Vector2i):
			continue
		var kind: String = b["kind"]
		var cell: Vector2i = b["cell"]
		var setting: int = -1
		match kind:
			"Ember": setting = int(b.get("color", -1))
			"Shutter": setting = int(b.get("mode", -1))
			"ColorGlass": setting = int(b.get("filter", -1))
			"Mirror": setting = 1 if bool(b.get("half", false)) else -1
		if not _building_setting(kind, setting):
			setting = -1
		buildings.append([cell.x, cell.y, kind, clampi(int(b.get("dir", 0)), 0, 7), setting])
	var pack_text: String = String(d.get("world_pack", ""))
	var pack: Variant = JSON.parse_string(pack_text) if not pack_text.is_empty() else {}
	var canvas: String = "flat" if pack is Dictionary and pack.get("id") == "canvas_flat" else "world"
	var saved_start: Variant = w.get("start_cell")
	var start: Vector2i = saved_start if saved_start is Vector2i else World.NO_START
	return normalize({"kind": MAP, "biome": d.get("biome", Biomes.MEADOW), "canvas": canvas,
			"seed": d.get("seed", 0), "village": w.get("village_mode", -1),
			"tiles": Marshalls.raw_to_base64(tiles), "fluid": Marshalls.raw_to_base64(w["fluid"]),
			"surface": Array(w["surface"]), "start": [] if start == World.NO_START else [start.x, start.y],
			"buildings": buildings})


static func encode(payload: Dictionary) -> PackedByteArray:
	var clean: Dictionary = normalize(payload)
	if clean.is_empty():
		return PackedByteArray()
	var raw: PackedByteArray = JSON.stringify(clean).to_utf8_buffer()
	var out: PackedByteArray = MAGIC.to_ascii_buffer()
	out.resize(HEADER)
	out.encode_u32(4, VERSION)
	out.encode_u32(8, raw.size())
	out.append_array(raw.compress(FileAccess.COMPRESSION_GZIP))
	return out


static func decode(bytes: PackedByteArray, allow_map: bool = true) -> Dictionary:
	if bytes.size() <= HEADER or bytes.size() > (MAP_LIMIT if allow_map else SCHEME_LIMIT) \
			or bytes.slice(0, 4).get_string_from_ascii() != MAGIC:
		return {}
	if bytes.decode_u32(4) != VERSION:
		return {"new_version": bytes.decode_u32(4) > VERSION}
	var raw_size: int = bytes.decode_u32(8)
	if raw_size == 0 or raw_size > (RAW_LIMIT if allow_map else SCHEME_RAW_LIMIT):
		return {}
	# Не decompress_dynamic: байт после конца потока крутил бы его вечно, а копия пришла из чужих рук.
	var raw: PackedByteArray = bytes.slice(HEADER).decompress(raw_size, FileAccess.COMPRESSION_GZIP)
	if raw.size() != raw_size:
		return {}
	var v: Variant = JSON.parse_string(raw.get_string_from_utf8())
	if not (v is Dictionary):
		return {}
	match v.get("kind", ""):
		MAP:
			if not allow_map:
				return {}
		SCHEME:
			if raw.size() > SCHEME_RAW_LIMIT or bytes.size() > SCHEME_LIMIT:
				return {}
		PATCH:
			if raw.size() > PATCH_LIMIT or bytes.size() > PATCH_LIMIT:
				return {}
	var clean: Dictionary = normalize(v)
	if clean.size() != v.size():
		return {}
	for field in v:
		if not clean.has(field):
			return {}
	return clean


static func to_text(payload: Dictionary) -> String:
	if payload.get("kind") not in [SCHEME, PATCH]:
		return ""
	var bytes: PackedByteArray = encode(payload)
	if bytes.is_empty() or bytes.size() > SCHEME_LIMIT:
		return ""
	return TEXT_PREFIX + Marshalls.raw_to_base64(bytes)


static func from_text(input: String) -> Dictionary:
	if input.length() > TEXT_PREFIX.length() + ceili(float(SCHEME_LIMIT) / 3.0) * 4 + 64:
		return {}
	var clean: String = input.strip_edges()
	if not clean.begins_with(TEXT_PREFIX):
		return {}
	var body: String = clean.substr(TEXT_PREFIX.length())
	if not base64_text(body):
		return {}
	return decode(Marshalls.base64_to_raw(body), false)


static func base64_text(body: String) -> bool:
	return not body.is_empty() and body.length() % 4 == 0 and _base64().search(body) != null


static var _base_pattern: RegEx


static func _base64() -> RegEx:
	if _base_pattern == null:
		_base_pattern = RegEx.create_from_string("\\A[A-Za-z0-9+/]+={0,2}\\z")
	return _base_pattern


static func from_file(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() > MAP_LIMIT:
		return {}
	return decode(f.get_buffer(f.get_length()))


## Идентификатор содержимого нужен только для поиска уже принятой копии.
static func _key(clean: Dictionary) -> String:
	return JSON.stringify(clean).sha256_text()


static func drafts(path: String = "") -> Array:
	var cfg := ConfigFile.new()
	if Profile.fetch(cfg, Profile.default_path() if path == "" else path) != OK:
		return []
	var v: Variant = cfg.get_value("friend_share", DRAFTS, [])
	return v if v is Array else []


static func remove_draft(index: int, path: String = "") -> bool:
	if path == "":
		path = Profile.default_path()
	var cfg := ConfigFile.new()
	if Profile.fetch(cfg, path) != OK:
		return false
	var list: Variant = cfg.get_value("friend_share", DRAFTS, [])
	if not (list is Array) or index < 0 or index >= list.size():
		return false
	list.remove_at(index)
	cfg.set_value("friend_share", DRAFTS, list)
	return Profile.store(cfg, path) == OK


static func take(payload: Dictionary, path: String = "") -> Dictionary:
	var clean: Dictionary = normalize(payload)
	if clean.is_empty():
		return {}
	var digest: String = _key(clean)
	var kind: String = clean["kind"]
	if kind == MAP:
		return _take_map(clean, digest)
	if path == "":
		path = Profile.default_path()
	var cfg := ConfigFile.new()
	var err: Error = Profile.fetch(cfg, path)
	if err != OK and err != ERR_FILE_NOT_FOUND:
		return {}
	var section: String = "schemes" if kind == SCHEME else "friend_share"
	var field: String = "mine" if kind == SCHEME else DRAFTS
	var list: Variant = cfg.get_value(section, field, [])
	if not (list is Array):
		return {}
	var names: Array = []
	for i in list.size():
		if not (list[i] is Dictionary):
			continue
		if list[i].get("offline_copy") == digest:
			return {"kind": kind, "title": list[i].get("title", shown_kind(kind)), "existing": true, "index": i}
		names.append(list[i].get("title", ""))
	if list.size() >= (SchemeBook.MINE_MAX if kind == SCHEME else PROFILE_MAX):
		return {"full": true}
	var title: String = _unused_name(shown_kind(kind), names)
	var entry: Dictionary = {"title": title, "offline_copy": digest}
	if kind == SCHEME:
		var cells: Array = []
		for c in clean["cells"]:
			cells.append([c[0], c[1], c[2], "", c[3], c[4]])
		entry.merge({"cells": cells, "beams": clean["beams"], "steps": [], "line": "", "by": ""})
	else:
		entry["cells"] = clean["cells"]
	list.append(entry)
	cfg.set_value(section, field, list)
	if Profile.store(cfg, path) != OK:
		return {}
	return {"kind": kind, "title": title, "existing": false, "index": list.size() - 1}


static func _unused_name(base: String, names: Array) -> String:
	var title: String = base
	var n: int = 1
	while names.has(title):
		n += 1
		title = "%s %d" % [base, n]
	return title


static func _take_map(clean: Dictionary, digest: String) -> Dictionary:
	var slot: String = MAP_PREFIX + digest
	if Save.exists(slot):
		var known: Dictionary = Save.slot_info(slot)
		return {"kind": MAP, "title": known["title"], "existing": true, "slot": slot} if known["ok"] else {}
	var names: Array = []
	var received: int = 0
	for s in Save.slots():
		if s.begins_with(MAP_PREFIX):
			received += 1
			names.append(Save.slot_info(s)["title"])
	if received >= PROFILE_MAX:
		return {"full": true}
	var title: String = _unused_name(shown_kind(MAP), names)
	var suffix: int = names.size() + 2
	while Save.exists(Save.title_slot(title)) or names.has(title):
		title = "%s %d" % [shown_kind(MAP), suffix]
		suffix += 1
	var n: int = World.W * World.H
	var explored := PackedByteArray()
	explored.resize(n)
	explored.fill(1)
	var start: Array = clean["start"]
	var world: Dictionary = {"w": World.W, "h": World.H, "tiles": Marshalls.base64_to_raw(clean["tiles"]),
			"fluid": Marshalls.base64_to_raw(clean["fluid"]), "surface": PackedInt32Array(clean["surface"]),
			"explored": explored, "village_mode": clean["village"], "village_way": World.VILLAGE_WAY,
			"city": World.CITY_LAYOUT if clean["biome"] == Biomes.CITY else 0}
	if not start.is_empty():
		var cell := Vector2i(start[0], start[1])
		world["start_cell"] = cell
		world["spawn_point"] = World.cell_to_world(cell) + Vector2(0, -4)
	var machines: Array = []
	for b in clean["buildings"]:
		var state: Dictionary = {"cell": Vector2i(b[0], b[1]), "kind": b[2], "dir": b[3]}
		if b[4] >= 0:
			match b[2]:
				"Ember": state["color"] = b[4]
				"Shutter": state["mode"] = b[4]
				"ColorGlass": state["filter"] = b[4]
				"Mirror": state["half"] = b[4] == 1
		machines.append(state)
	var d: Dictionary = {"version": Save.VERSION, "title": title, "seed": clean["seed"], "biome": clean["biome"],
			"world_pack": Creative.canvas_text(clean["canvas"], clean["biome"]), "world": world, "machines": machines,
			"game": {"creative": true, "handmade": true, "offline_friend_map": true}}
	if Save.exists(slot) or not Save._write_slot(slot, Save.encode(d)):
		return {}
	return {"kind": MAP, "title": title, "existing": false, "slot": slot}
