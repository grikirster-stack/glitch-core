extends SceneTree
## Каталог блоков и предметов для сверки консистентности (вид, баланс, имена):
##   godot --headless --path . --script res://tools/catalog_dump.gd -- [--out=res://.work/catalog/]
## Пишет tiles/<КЛЮЧ>_b<биом>.png (лицо тайла в биомах поверхности 0, 3, 4 и в пещерах),
## items/<КЛЮЧ>.png (иконка 16×16) и catalog.json: свойства, откуда берётся предмет
## (тайлы, рецепты, растения, тайники руин, награды жителей) и куда идёт (рецепты,
## задания, груз котолёта, еда, топливо, что ставит).
## В режиме --script автозагрузки берутся через get_node().

var _out: String = "res://.work/catalog/"


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
	_run.call_deferred()


func _run() -> void:
	var db: Node = root.get_node("DB")
	var world: Node = root.get_node("World")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out + "tiles"))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out + "items"))
	var tkeys: Array = IDs.T.keys()
	var ikeys: Array = IDs.I.keys()
	var tiles: Array = []
	for tid in range(1, IDs.TILE_COUNT):
		var d: Dictionary = db.tile_def(tid)
		var vk: int = db._tile_vkind(tid)
		var faces: Array = []
		var bios: Array = [0, 3, 4, 1, 2] if vk == db.VK.NAT else [0]
		for bio in bios:
			var mask: int = 1 if vk == db.VK.NAT or vk == db.VK.TOP else 0
			if vk == db.VK.FLORA:
				mask = db._flora_face(tid)
			var img: Image = db.variant_image(tid, bio, 0, mask)
			var fn: String = "tiles/%s_b%d.png" % [tkeys[tid], bio]
			img.save_png(ProjectSettings.globalize_path(_out + fn))
			faces.append(fn)
		tiles.append({"id": tid, "key": tkeys[tid], "name": d.get("name", "?"), "solid": d.get("solid", false),
				"hard": d.get("hard", 0.0), "drop": ikeys[int(d.get("drop", 0))] if int(d.get("drop", 0)) < ikeys.size() else str(d.get("drop")),
				"light": d.get("light", 0.0), "dig": d.get("dig", false), "vkind": ["ONE", "TOP", "NAT", "FLORA"][vk],
				"color": db.tile_color(tid).to_html(false), "faces": faces})
	# Откуда и куда.
	var src: Dictionary = {}
	var dst: Dictionary = {}
	var add = func(m: Dictionary, id: int, s: String) -> void:
		if not m.has(id):
			m[id] = []
		m[id].append(s)
	for tid in range(1, IDs.TILE_COUNT):
		var dr: int = int(db.tile_def(tid).get("drop", 0))
		if dr != 0:
			add.call(src, dr, "тайл %s (%.1f с)" % [tkeys[tid], float(db.tile_def(tid).get("hard", 0.0))])
	for r in db.recipes:
		var ins: PackedStringArray = PackedStringArray()
		for k in r["in"].keys():
			ins.append("%d %s" % [int(r["in"][k]), ikeys[int(k)]])
			add.call(dst, int(k), "рецепт → %d %s (%s)" % [int(r["amount"]), ikeys[int(r["out"])], r["station"]])
		add.call(src, int(r["out"]), "рецепт %s: %s → %d" % [r["station"], " + ".join(ins), int(r["amount"])])
	var plant: GDScript = load("res://scripts/entities/plant.gd")
	for k in plant.KINDS.keys():
		var pk: Dictionary = plant.KINDS[k]
		add.call(src, int(pk["item"]), "растение %s (плод)" % k)
		add.call(src, int(pk["seed"]), "растение %s (семечко)" % k)
		if int(pk.get("logs", 0)) > 0:
			add.call(src, int(pk.get("log_item", IDs.I.LOG)), "растение %s (рубка ×%d)" % [k, int(pk["logs"])])
	var loot: Dictionary = world.get("RUIN_LOOT")
	for role in loot.keys():
		for e in loot[role]:
			add.call(src, int(e[0]), "тайник руин %s" % role)
	var village: GDScript = load("res://scripts/world/village.gd")
	for i in village.NPCS.size():
		var npc: Dictionary = village.NPCS[i]
		for q in npc.get("quests", []):
			add.call(dst, int(q[0]), "задание %s ×%d" % [npc.get("name", i), int(q[1])])
		for rw in npc.get("rewards", []):
			add.call(src, int(rw[0]), "награда %s ×%d" % [npc.get("name", i), int(rw[1])])
	var biomes: GDScript = load("res://scripts/world/biomes.gd")
	for b in biomes.ORDER:
		var cg: Dictionary = biomes.cargo_full(b)
		for id in cg.keys():
			add.call(dst, int(id), "груз в %s ×%d" % [b, int(cg[id])])
	var items: Array = []
	for id in db.item_defs.keys():
		if int(id) == 0:
			continue
		var d2: Dictionary = db.item_def(int(id))
		var img2: Image = Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
		img2.fill(Color(0, 0, 0, 0))
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = 4242 + int(id) * 131
		db._paint_item(img2, String(d2.get("shape", "lump")), d2.get("color", Color.MAGENTA), rng)
		var tex: Texture2D = db.item_texture(int(id))
		var real: Image = tex.get_image() if tex != null else null
		if real != null and not real.is_empty():
			img2 = real
		var fn2: String = "items/%s.png" % ikeys[int(id)]
		img2.save_png(ProjectSettings.globalize_path(_out + fn2))
		items.append({"id": int(id), "key": ikeys[int(id)], "name": d2.get("name", "?"), "shape": d2.get("shape", ""),
				"color": (d2.get("color", Color.MAGENTA) as Color).to_html(false), "stack": d2.get("stack", 0),
				"place": d2.get("place", ""), "fuel": d2.get("fuel", 0), "legacy": d2.get("legacy", false),
				"food": db.item_food(int(id)), "icon": fn2,
				"from": src.get(int(id), []), "to": dst.get(int(id), [])})
	var out: Dictionary = {"tiles": tiles, "items": items}
	var f: FileAccess = FileAccess.open(_out + "catalog.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "  "))
	f.close()
	print("catalog: тайлов %d, предметов %d → %s" % [tiles.size(), items.size(), ProjectSettings.globalize_path(_out)])
	quit(0)
