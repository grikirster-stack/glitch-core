extends SceneTree
## Каталог игры для ядра на Rust (ADR-037): номера IDs, таблицы DB, числа Balance.
##
## Без флага сверяет engine/src/catalog/{ids,tables,balance,notes}.rs с игрой и пишет ответы правил
## (имя и дроп по краям, открытые рецепты, снаряжение, как добыть) в engine/target/catalog.bin — их
## считает заново engine/examples/verify_catalog.rs. Поменяли блок, предмет, рецепт, заметку или
## число — перезапишите:
##
##     python3 -B tools/ci_tool.py res://tools/catalog_reference.gd -- --write

const ROOT := "res://engine/src/catalog/"
## Строки «вопрос — ответ» через табуляцию; имя — как у остальных систем (tools/engine_check.py).
const ANSWERS := "res://engine/target/catalog.bin"
const HEAD := "// Выгружено из игры: tools/catalog_reference.gd -- --write. Руками не править.\n"
const BALANCE := "res://scripts/core/balance.gd"
## Постройки, которые ставит только мир: предмета у них нет.
const WORLD_MACHINES: Array[String] = ["KeeperPost"]
## Поля таблиц, которые Rust уже знает. Новое поле — ошибка, а не молча потерянное правило.
const TILE_FIELDS: Array[String] = ["solid", "hard", "drop", "light", "name", "dig", "bouncy", "slippery", "rubber",
		"slope", "custom"]
const ITEM_FIELDS: Array[String] = ["id", "name", "color", "shape", "stack", "place", "fuel", "legacy"]
const RECIPE_FIELDS: Array[String] = ["out", "amount", "in", "station", "time", "name", "reveal"]
const SLOPES: Array[String] = ["Full", "Right", "Left", "Half"]
## Разделы CraftCats по их номерам. Нулевой — «Всё», раздела в Rust у него нет.
const SECTIONS: Array[String] = ["", "Base", "Beams", "Logic", "Farm", "Worm", "Resort", "Raw"]

# В режиме --script имена автозагрузок ещё не известны компилятору: берём узлы на ходу.
var _db: Node
var _game: Node
var _world: Node
var _biomes: GDScript
var _brew: GDScript
var _mix: GDScript
var _balance: GDScript
var _notes: GDScript
var _errors := PackedStringArray()


## Герой для проверки рецептов: DB смотрит на его рюкзак и на то, заколдован ли он.
class Hero:
	extends Node
	var inv := Inventory.new()
	## Порода, из которой заколдованный делает «Расколдунчик». NONE — он не заколдован.
	var cure_item: int = IDs.I.NONE

	func cursed() -> bool:
		return cure_item != IDs.I.NONE


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_db = root.get_node("DB")
	_game = root.get_node("Game")
	_world = root.get_node("World")
	_biomes = load("res://scripts/world/biomes.gd")
	_brew = load("res://scripts/core/brew.gd")
	_mix = load("res://scripts/entities/potion_mix.gd")
	_balance = load(BALANCE)
	_notes = load("res://scripts/core/item_notes.gd")
	var files := {"ids.rs": _ids(), "tables.rs": _tables(), "balance.rs": _numbers(), "notes.rs": _remarks()}
	for file: String in files:
		if files[file] == "":   # ошибка GDScript обрывает функцию — пустотой хороший файл не затираем
			_errors.append("%s не собрался: ошибка GDScript выше" % file)
	if _errors.is_empty():
		for file: String in files:
			_sync(ROOT + file, files[file])
	if _errors.is_empty():
		_store(ANSWERS, _answers())
	for text in _errors:
		printerr(text)
	if _errors.is_empty():
		print("Каталог — %d клеток, %d предметов, %d рецептов, %d чисел баланса" % [IDs.TILE_COUNT,
				_db.item_defs.size(), _db.recipes.size(), _balance.get_script_constant_map().size()])
	quit(1 if not _errors.is_empty() else 0)


func _sync(path: String, text: String) -> void:
	if OS.get_cmdline_user_args().has("--write"):
		_store(path, text)
	if FileAccess.get_file_as_string(path).replace("\r\n", "\n") != text:
		_errors.append("%s отстал от игры. Перезапишите: python3 -B tools/ci_tool.py res://tools/catalog_reference.gd -- --write"
				% path)


func _store(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_errors.append("Не удалось записать " + path)
		return
	file.store_string(text)
	file.close()


# ---------------------------------------------------------------- НОМЕРА

func _ids() -> String:
	var out := HEAD + "use super::{Item, Tile};\nuse crate::state::State;\n"
	for table: Array in [["Tile", IDs.T, _db.tile_defs], ["Item", IDs.I, _db.item_defs]]:
		var ids: Dictionary = IDs.numbers(table[1])
		out += "\nimpl %s {\n" % table[0]
		for key: String in ids:
			out += "    pub const %s: Self = Self(%d);\n" % [key, ids[key]]
		out += "    /// Сколько номеров занято. Новые добавляют только в конец.\n"
		out += "    pub const COUNT: usize = %d;\n}\n" % ids.size()
		for id in ids.size():
			if not ids.values().has(id) or not (table[2] as Dictionary).has(id):
				_errors.append("%s: у номера %d нет имени или описания в DB" % [table[0], id])
	var kinds := PackedStringArray()
	for id: int in _db.item_defs:
		var place: String = _db.item_defs[id]["place"]
		if place.begins_with("machine:"):
			kinds.append(place.trim_prefix("machine:"))
	kinds.append_array(PackedStringArray(WORLD_MACHINES))
	out += "\n/// Виды построек. Имя варианта — ключ в сохранении Godot и в файле мира.\n"
	out += "#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, State)]\npub enum Machine {\n"
	for kind in kinds:
		out += "    %s,\n" % kind
	out += "}\n\npub(super) const MACHINES: [(Machine, &str); %d] = [\n" % kinds.size()
	for kind in kinds:
		out += "    (Machine::%s, \"%s\"),\n" % [kind, kind]
	out += "];\n\n/// Как предметы и клетки зовутся в файле мира, по порядку номеров (`WorldPack.item_id`, `tile_id`).\n"
	out += "pub(super) const ITEMS: [&str; Item::COUNT] = [\n"
	for id in _db.item_defs.size():
		out += "    \"%s\",\n" % IDs.I.find_key(id)
	out += "];\npub(super) const TILES: [&str; Tile::COUNT] = [\n"
	for id in IDs.TILE_COUNT:
		out += "    \"%s\",\n" % IDs.T.find_key(id)
	return out + "];\n"


# ---------------------------------------------------------------- ТАБЛИЦЫ DB

func _tables() -> String:
	var out := HEAD + "use super::{Bucket, Form, Item, ItemDef, Machine, Place, Recipe, Reveal, Rgba, Section, SectionDef, "
	out += "Slope, Throw, Tile, TileDef};\n"
	out += "use crate::terrain::Biome;\n\npub(super) const TILES: [TileDef; Tile::COUNT] = [\n"
	for id in IDs.TILE_COUNT:
		out += "    // %s\n    %s,\n" % [IDs.T.find_key(id), _tile(id, _db.tile_defs[id])]
	out += "];\n\npub(super) const ITEMS: [ItemDef; Item::COUNT] = [\n"
	for id in _db.item_defs.size():
		out += "    // %s\n    %s,\n" % [IDs.I.find_key(id), _item(id, _db.item_defs[id])]
	out += "];\n\npub(super) const RECIPES: [Recipe; %d] = [\n" % _db.recipes.size()
	for recipe: Dictionary in _db.recipes:
		out += "    %s,\n" % _recipe(recipe)
	out += "];\n\n/// Имена поверхности по краям: рельеф один, а называется по-своему.\n"
	var names := PackedStringArray()
	for id: int in _db.BIOME_TILE_NAMES:
		for biome: String in _db.BIOME_TILE_NAMES[id]:
			names.append("    (Tile::%s, Biome::%s, %s),\n" % [IDs.T.find_key(id), biome.capitalize(),
					_text(_db.BIOME_TILE_NAMES[id][biome])])
	out += "pub(super) const BIOME_NAMES: [(Tile, Biome, &str); %d] = [\n%s];\n" % [names.size(), "".join(names)]
	var flasks: Dictionary = _brew.FLASKS
	out += "\n/// Зелье и его склянка для розыгрыша.\npub(super) const FLASKS: [(Item, Item); %d] = [\n" % flasks.size()
	for potion: int in flasks:
		out += "    (Item::%s, Item::%s),\n" % [IDs.I.find_key(potion), IDs.I.find_key(flasks[potion])]
	var plans: PackedStringArray = _game.blueprint_order()
	out += "];\n\n/// Чертежи под именами, которыми они лежат в сохранении.\n"
	out += "pub(super) const BLUEPRINTS: [(&str, Item); %d] = [\n" % plans.size()
	for plan in plans:
		out += "    (\"%s\", Item::%s),\n" % [plan, plan]
	return out + "];\n\n" + _sections()


## Разделы списка рецептов (CraftCats) в порядке значков над ним.
func _sections() -> String:
	var cats: GDScript = load("res://scripts/core/craft_cats.gd")
	if cats.RAW != SECTIONS.size() - 1 or cats.COUNT != cats.RAW:
		_errors.append("CraftCats: разделы другие — поправьте SECTIONS и Section в engine/src/catalog.rs")
	var out := "/// Разделы списка рецептов, строка — Section.\n"
	out += "pub(super) const SECTIONS: [SectionDef; %d] = [\n" % (SECTIONS.size() - 1)
	for number in range(1, SECTIONS.size()):
		var things: Array = cats.OF.keys().filter(func(id: int) -> bool: return cats.OF[id] == number)
		out += "    SectionDef { name: %s, about: %s, icon: Item::%s, items: %s },\n" % [_text(cats.name_of(number)),
				_text(cats.about_of(number)), IDs.I.find_key(cats.icon_of(number)), _items(things)]
	var also := PackedStringArray()
	for id: int in cats.ALSO:
		for number: int in cats.ALSO[id]:
			also.append("(Item::%s, Section::%s)" % [IDs.I.find_key(id), SECTIONS[number]])
	out += "];\n\n/// Рецепт показывают и в другом разделе.\n"
	return out + "pub(super) const ALSO: [(Item, Section); %d] = [%s];\n" % [also.size(), ", ".join(also)]


## Заметки ItemNotes: что это за вещь, где её взять, что откроет её рецепт и как ей пользоваться.
func _remarks() -> String:
	var out := HEAD + "use super::{Item, Note, Tile};\n\npub(super) const NOTES: [Note; Item::COUNT] = [\n"
	for id in _db.item_defs.size():
		var steps := "".join(Array(_notes.howto(id)).map(func(step: String) -> String: return "\n        %s," % _text(step)))
		out += "    // %s\n    Note { about: %s, source: %s, vein: %s, hint: %s, steps: &[%s] },\n" % [IDs.I.find_key(id),
				_text(_notes.about(id)), _text(_notes.source(id)), _text(_notes.VEINS.get(id, "")),
				_text(_notes.REVEAL_HOW.get(_notes.recipe_of(id).get("reveal", ""), "")),
				steps + "\n    " if steps != "" else ""]
	out += "];\n\n/// Вещи «Находок» в том порядке, в каком они там стоят.\n"
	out += "pub(super) const COLLECTION: &[Item] = %s;\n" % _items(_notes.collection())
	out += "/// Блоки, которые мир кладёт сам.\n"
	out += "pub(super) const NATURAL_TILES: &[Tile] = %s;\n" % _tile_list(_notes.NATURAL_TILES)
	out += "/// Блоки только из старых сохранений.\n"
	out += "pub(super) const OLD_TILES: &[Tile] = %s;\n" % _tile_list(_notes.OLD_TILES)
	var alone: Dictionary = _notes.ALONE.duplicate()
	alone[_notes.REVEAL_HOW["worker"]] = _notes.REVEAL_HOW["guest"]
	out += "/// Где нет ниндзя, котики приходят работать сами: заметка и что говорить вместо неё (`ItemNotes.said`).\n"
	out += "pub(super) const ALONE: [(&str, &str); %d] = [\n" % alone.size()
	for note: String in alone:
		out += "    (%s, %s),\n" % [_text(note), _text(alone[note])]
	return out + "];\n"


func _tile_list(ids: Array) -> String:
	return "&[%s]" % ", ".join(ids.map(func(id: int) -> String: return "Tile::" + IDs.T.find_key(id)))


func _known(what: String, row: Dictionary, fields: Array[String]) -> void:
	for key: String in row:
		if not fields.has(key):
			_errors.append("%s: новое поле «%s» — его ещё нет в engine/src/catalog.rs" % [what, key])


func _tile(id: int, def: Dictionary) -> String:
	_known("Клетка %d" % id, def, TILE_FIELDS)
	return ("TileDef { name: %s, solid: %s, hard: %s, drop: Item::%s, light: %s, dig: %s, bouncy: %s, slippery: %s, "
			+ "rubber: %s, slope: Slope::%s, color: %s }") % [_text(def["name"]), def["solid"], _float(def["hard"]),
			IDs.I.find_key(int(def["drop"])), _float(def["light"]), def.get("dig", false), def.get("bouncy", false),
			def.get("slippery", false), def.get("rubber", false), SLOPES[int(def.get("slope", 0))],
			_color(_db.tile_color(id))]


func _item(id: int, def: Dictionary) -> String:
	_known("Предмет %d" % id, def, ITEM_FIELDS)
	if int(def["fuel"]) != 0:
		_errors.append("Предмет %d: поле fuel ожило — Rust его не хранит, топливо считает Balance.FUEL" % id)
	return "ItemDef { name: %s, color: %s, shape: %s, stack: %d, place: %s, food: %s, legacy: %s }" % [_text(def["name"]),
			_color(def["color"]), _text(def["shape"]), def["stack"], _place(def["place"]), _float(_db.item_food(id)),
			def.get("legacy", false)]


func _place(place: String) -> String:
	if place == "":
		return "Place::None"
	var kind := place.get_slice(":", 0)
	var what := place.get_slice(":", 1)
	match kind:
		"tile":
			return "Place::Tile(Tile::%s)" % IDs.T.find_key(int(what))
		"machine":
			return "Place::Machine(Machine::%s)" % what
		"sheath":
			return "Place::Sheath(%d)" % int(what)
		"shape":
			return "Place::Shaper"
		"gondola":
			return "Place::Gondola"
		"throw":
			return "Place::Throw(Throw::%s)" % what.capitalize()
		"bucket":
			return "Place::Bucket(Bucket::%s)" % what.capitalize()
		"flask":
			return "Place::Flask"
		"wave":
			return "Place::Wave(Form::%s)" % what.capitalize()
	_errors.append("Место «%s» — Rust такого способа ставить не знает" % place)
	return ""


func _recipe(recipe: Dictionary) -> String:
	_known("Рецепт «%s»" % IDs.I.find_key(int(recipe["out"])), recipe, RECIPE_FIELDS)
	if recipe["station"] != "hand" or float(recipe["time"]) != 0.0 or recipe["name"] != "":
		_errors.append("Рецепт «%s»: станки, время и своё имя сняты (#170), Rust их не хранит" % recipe["out"])
	return "Recipe::new(Item::%s, %d, &[%s], %s)" % [IDs.I.find_key(int(recipe["out"])), recipe["amount"],
			_counts(recipe["in"]), _reveal(recipe)]


func _counts(from: Dictionary) -> String:
	var out := PackedStringArray()
	for id: int in from:
		out.append("(Item::%s, %d)" % [IDs.I.find_key(id), from[id]])
	return ", ".join(out)


func _items(ids: Array) -> String:
	return "&[%s]" % ", ".join(ids.map(func(id: int) -> String: return "Item::" + IDs.I.find_key(id)))


## Условие DB.recipe_unlocked словами Rust. Found — находка, о которой игра говорит «Теперь можно
## сделать»; Quiet — открывает молча.
func _reveal(recipe: Dictionary) -> String:
	var reveal: String = recipe["reveal"]
	if _db.REVEAL_ITEMS.has(reveal):
		return "Reveal::Found(%s)" % _items(_db.REVEAL_ITEMS[reveal])
	match reveal:
		"":
			return "Reveal::Always"
		"seen":
			return "Reveal::Ingredient"
		"snow":
			return "Reveal::Snow"
		"stall":
			return "Reveal::Village"
		"cure":
			return "Reveal::Cure"
		"own", "chip":
			return "Reveal::Quiet(&[])"
		"elytra":
			return "Reveal::Quiet(%s)" % _items([IDs.I.ELYTRA])
		"worm":
			return "Reveal::Quiet(%s)" % _items([IDs.I.WORM_BURROW])
		"worker":
			return "Reveal::Found(%s)" % _items([IDs.I.WORK_BASKET])
		"bake":
			return "Reveal::Found(%s)" % _items(_db.BAKE_SIGNS)
		"petal":
			return "Reveal::Found(%s)" % _items(range(IDs.I.PETAL_R, IDs.I.PETAL_W + 1) + [IDs.I.PETAL_RAINBOW])
		"potion":
			return "Reveal::Found(%s)" % _items([_brew.flask_potion(int(recipe["out"]))])
	_errors.append("Рецепт «%s»: условие «%s» в Rust ещё не перенесено" % [IDs.I.find_key(int(recipe["out"])), reveal])
	return ""


# ---------------------------------------------------------------- ЧИСЛА BALANCE

func _numbers() -> String:
	var body := ""
	var map: Dictionary = _balance.get_script_constant_map()
	var source := FileAccess.get_file_as_string(BALANCE).replace("\r\n", "\n")
	for key: StringName in map:
		var value: Variant = map[key]
		var hint: Variant = null
		if value is Array or value is Dictionary:
			hint = _literal(source, key)
		if value is Dictionary and value.values().all(func(v: Variant) -> bool: return v is Dictionary):
			body += _records(key, value, hint)
			continue
		var typed := _rust(value, hint)
		body += "pub const %s: %s = %s;\n" % [key, typed[0], typed[1]]
	return HEAD + "use super::Item;\n\n" + body


## Таблица из одинаковых словарей: строке — своя структура, полю не из каждой строки — Option.
func _records(key: String, table: Dictionary, hint: Variant) -> String:
	var row_type := key.to_pascal_case() + "Row"
	var fields := {}
	for row: Dictionary in table.values():
		for field: String in row:
			var kind: String = _rust(row[field], null)[0]
			if fields.get(field, kind) != kind:
				kind = "f64"
			fields[field] = kind
	var optional := {}
	for field: String in fields:
		optional[field] = not table.values().all(func(row: Dictionary) -> bool: return row.has(field))
	var out := "#[derive(Clone, Copy, Debug, PartialEq)]\npub struct %s {\n" % row_type
	for field: String in fields:
		out += "    pub %s: %s,\n" % [field, "Option<%s>" % fields[field] if optional[field] else fields[field]]
	var rows := ""
	var key_type := ""
	for i in table.size():
		var name := _rust(table.keys()[i], hint["keys"][i])
		var row: Dictionary = table.values()[i]
		var cells := PackedStringArray()
		for field: String in fields:
			var text := "None"
			if row.has(field):
				text = _float(row[field]) if fields[field] == "f64" else _rust(row[field], null)[1]
				if optional[field]:
					text = "Some(%s)" % text
			cells.append("%s: %s" % [field, text])
		key_type = name[0]
		rows += "    (%s, %s { %s }),\n" % [name[1], row_type, ", ".join(cells)]
	return out + "}\npub const %s: [(%s, %s); %d] = [\n%s];\n" % [key, key_type, row_type, table.size(), rows]


## [тип, запись] значения на Rust. hint — то же место исходника: по нему число снова становится
## предметом (в самом значении от IDs.I.COAL остаётся только 4).
func _rust(value: Variant, hint: Variant) -> PackedStringArray:
	match typeof(value):
		TYPE_BOOL:
			return ["bool", str(value)]
		TYPE_INT:
			if hint is String and (hint as String).begins_with("IDs.I."):
				return ["Item", "Item::" + (hint as String).trim_prefix("IDs.I.")]
			return ["i32" if absi(value) < 1 << 31 else "i64", str(value)]
		TYPE_FLOAT:
			return ["f64", _float(value)]
		TYPE_STRING:
			# Чертежи записаны именами предметов.
			return ["Item", "Item::" + value] if IDs.I.has(value) else ["&str", _text(value)]
		TYPE_VECTOR2:
			return ["(f32, f32)", "(%s, %s)" % [_float32(value.x), _float32(value.y)]]
		TYPE_ARRAY:
			var list := _list(value, hint)
			if list["type"] != "":
				return ["[%s; %d]" % [list["type"], value.size()], "[%s]" % ", ".join(list["texts"])]
			# Разные типы — кортеж: [предмет, от, до].
			return ["(%s)" % ", ".join(list["types"]), "(%s)" % ", ".join(list["texts"])]
		TYPE_DICTIONARY:
			var keys := _list(value.keys(), hint["keys"])
			var values := _list(value.values(), hint["values"])
			var rows := PackedStringArray()
			for i in value.size():
				rows.append("(%s, %s)" % [keys["texts"][i], values["texts"][i]])
			if keys["type"] != "" and values["type"] != "":
				return ["[(%s, %s); %d]" % [keys["type"], values["type"], rows.size()], "[%s]" % ", ".join(rows)]
	_errors.append("Balance: значение %s выгружать не умею" % var_to_str(value).left(80))
	return ["", ""]


## Типы и записи списка; type — общий тип ("" — типы разные). Целые рядом с дробными — дробные.
func _list(values: Array, hints: Variant) -> Dictionary:
	var types := PackedStringArray()
	var texts := PackedStringArray()
	for i in values.size():
		var typed := _rust(values[i], hints[i] if hints is Array else null)
		types.append(typed[0])
		texts.append(typed[1])
	var kinds := Array(types)
	if kinds.has("i32") and kinds.has("f64") and kinds.all(func(kind: String) -> bool: return kind in ["i32", "f64"]):
		return {"type": "f64", "types": types, "texts": PackedStringArray(values.map(_float))}
	return {"type": types[0] if kinds.count(types[0]) == kinds.size() else "", "types": types, "texts": texts}


## Разбор литерала из исходника: словарь — {keys, values}, массив — Array, остальное — текстом.
func _literal(source: String, key: String) -> Variant:
	var start := source.find("\nconst %s:" % key)
	start = source.find("=", start) + 1
	var text := ""
	for line in source.substr(start, 6000).split("\n"):
		text += line.get_slice("#", 0) + " "   # решётки внутри строк в Balance нет
	return _parse(text, [0])


func _parse(text: String, at: Array) -> Variant:
	while text[at[0]] == " " or text[at[0]] == "\t":
		at[0] += 1
	var open := text[at[0]]
	if open == "[" or open == "{":
		var close := "]" if open == "[" else "}"
		var keys: Array = []
		var values: Array = []
		at[0] += 1
		while true:
			while text[at[0]] in [" ", "\t", ","]:
				at[0] += 1
			if text[at[0]] == close:
				at[0] += 1
				break
			var item: Variant = _parse(text, at)
			if open == "{":
				keys.append(item)
				at[0] = text.find(":", at[0]) + 1
				item = _parse(text, at)
			values.append(item)
		return values if open == "[" else {"keys": keys, "values": values}
	var from: int = at[0]
	while not text[at[0]] in [",", "]", "}", ":"]:
		at[0] += 1
	return text.substr(from, at[0] - from).strip_edges()


# ---------------------------------------------------------------- ЗАПИСЬ ЗНАЧЕНИЙ

func _text(value: String) -> String:
	return "\"%s\"" % value.c_escape()


func _float(value: float) -> String:
	if is_inf(value):
		return "f64::INFINITY" if value > 0.0 else "f64::NEG_INFINITY"
	var text := var_to_str(value)
	if str_to_var(text) != value:
		_errors.append("Число %s не читается обратно без потерь" % text)
	return text


## Составляющая Color или Vector2: Godot хранит её в f32 и печатает кратчайшей записью f32.
func _float32(value: float) -> String:
	var text := var_to_str(value)
	if PackedFloat32Array([str_to_var(text)])[0] != value:
		_errors.append("Число f32 %s не читается обратно без потерь" % text)
	return text


## Цвет из шестнадцатеричной записи — ею же, остальные — числами f32.
func _color(value: Color) -> String:
	if Color.hex(value.to_rgba32()) == value:
		return "Rgba::hex(0x%08X)" % value.to_rgba32()
	return "Rgba { r: %s, g: %s, b: %s, a: %s }" % [_float32(value.r), _float32(value.g), _float32(value.b),
			_float32(value.a)]


# ---------------------------------------------------------------- ОТВЕТЫ ПРАВИЛ

func _answers() -> String:
	var rows := PackedStringArray()
	for biome: String in _biomes.ORDER:
		_world.biome = biome
		for id in IDs.TILE_COUNT:
			rows.append("\t".join(["tile", biome, id, _db.tile_name(id), _db.tile_drop(id), _bits(_db.tile_hard(id)),
					_bits(_db.tile_light(id)), int(_db.tile_solid(id)), int(_db.tile_diggable(id)), int(_db.tile_bouncy(id)),
					int(_db.tile_rubber(id)), int(_db.tile_slippery(id)), int(_db.tile_snowy(id)), int(_db.is_liquid(id)),
					_db.tile_slope(id), _db.shape_next(id)].map(str)))
	for kind in SLOPES.size():
		for step in range(-2, 35):
			rows.append("\t".join(["slope", str(kind), _bits(step * 0.5), _bits(_db.slope_height(kind, step * 0.5))]))
	for id in _db.item_defs.size():
		var tier: int = _balance.pick_tier(id)
		rows.append("\t".join(["item", id, _db.item_max_stack(id), _bits(_db.item_food(id)), int(_db.item_legacy(id)),
				_balance.ski_base(id), int(_balance.rented(id)), tier, _bits(_balance.pick_k(tier)),
				_brew.flask_potion(id), _brew.flask_of(id), int(_brew.is_potion(id))].map(str)))
	rows.append_array(_recipe_answers())
	rows.append_array(_ways())
	rows.append_array(_kitchen())
	rows.append("end\t%d" % rows.size())   # оборванный файл не сойдёт за полный
	return "\n".join(rows) + "\n"


func _recipe_answers() -> PackedStringArray:
	var rows := PackedStringArray()
	var hero := Hero.new()
	var finds := _find_sets()
	for biome: String in [_biomes.MEADOW, _biomes.SNOW]:
		for blueprints: bool in [false, true]:
			for village: bool in [false, true]:
				for mission: bool in [false, true]:
					_world.biome = biome
					_game.blueprints = _game.blueprint_order().duplicate() if blueprints else PackedStringArray()
					_game.village = [[0, 0], [1 if village else 0, 0]]
					_game.mission = self if mission else null
					var team := "%s\t%d\t%d\t%d" % [biome, int(blueprints), int(village), int(mission)]
					var known := team + "\t0"
					for i in finds.size():
						hero.inv.seen_items = finds[i]
						rows.append("open\t%s\t%s\t%s" % [known, _seen(finds[i]), _open(hero)])
						if i == 0 or i == finds.size() - 1:
							for rock: int in _mix.CURES:
								hero.cure_item = rock
								rows.append("open\t%s\t%d\t%s\t%s" % [team, rock, _seen(finds[i]), _open(hero)])
							hero.cure_item = IDs.I.NONE
						# «Что откроет находка» от задания и главы не зависит, а наборов хватает пустого,
						# нескольких случайных и полного: на каждый — двести находок.
						if not village and not mission and (i == 0 or i % 40 == 0 or i == finds.size() - 1):
							for id in range(1, _db.item_defs.size()):
								var fresh: Array = _db.recipes_opened_by(id, hero).map(
										func(recipe: Dictionary) -> String: return str(_db.recipes.find(recipe)))
								rows.append("news\t%s\t%s\t%d\t%s" % [known, _seen(finds[i]), id, ",".join(fresh)])
	_game.mission = null
	hero.free()
	return rows


## Как добыть каждую вещь: в крае со снегом и без него, с чертежами и без, заколдованному и нет. Ничего ещё
## не нашёл, кое-что или всё. И что рассказать о ней самой: строка первой находки, во что она идёт и как ей
## пользоваться.
func _ways() -> PackedStringArray:
	var rows := PackedStringArray()
	var hero := Hero.new()
	var finds := _find_sets()
	_game.local_player = hero
	_game.village = [[0, 0], [0, 0]]
	for biome: String in [_biomes.MEADOW, _biomes.SNOW]:
		for blueprints: bool in [false, true]:
			for rock: int in [IDs.I.NONE, _mix.CURES[1]]:
				_world.biome = biome
				_game.blueprints = _game.blueprint_order().duplicate() if blueprints else PackedStringArray()
				hero.cure_item = rock
				for seen: Dictionary in [finds[0], finds[-20], finds[-1]]:
					hero.inv.seen_items = seen
					for id in range(1, _db.item_defs.size()):
						var known: Array = [biome, int(blueprints), 0, 0, rock, _seen(seen), id]
						rows.append("\t".join((["how"] + known + [_notes.how_to_get(id)]).map(str)))
						rows.append("\t".join((["where"] + known + ["|".join(_notes.where_lines(id, hero))]).map(str)))
	for id in range(1, _db.item_defs.size()):
		rows.append("\t".join(["note", id, _notes.first_line(id), _notes.used_for(id), "|".join(_notes.howto(id))].map(str)))
	_game.local_player = null
	hero.free()
	return rows


## Кухня: рецепты печки, что она печёт с каждой вещью в лапе, дары края и секретные рецепты зелий.
func _kitchen() -> PackedStringArray:
	var rows := PackedStringArray()
	var oven: GDScript = load("res://scripts/machines/oven.gd")
	var rng := RandomNumberGenerator.new()
	rng.seed = 31337
	var homes: Array[int] = [0, 1, 31337, 1_999_999_999, 9_000_000_000_000]
	for i in 60:
		homes.append(rng.randi_range(0, 1_999_999_999))
	for biome: String in _biomes.ORDER:
		_world.biome = biome
		for bake in oven.BAKES.size():
			var parts: Array = oven.recipe(bake).map(func(part: Array) -> String: return "%s:%d" % ["|".join(part[0].map(str)), part[1]])
			rows.append("\t".join(["bake", biome, bake, oven.item_of(bake), oven.out_of(bake), ",".join(parts)].map(str)))
		for id in _db.item_defs.size():
			rows.append("\t".join(["paw", biome, id, oven.bake_for(id)].map(str)))
		var larder: String = ",".join(_brew.larder(biome).map(str))
		for home in homes:
			var recipe: String = ",".join(_brew.land_recipe(home, biome).map(str))
			rows.append("\t".join(["brew", biome, home, _biomes.world_seed(home, biome), larder, recipe, _brew.potion_of(biome)].map(str)))
	return rows


## По знаку на рецепт: 1 — открыт.
func _open(hero: Hero) -> String:
	var out := ""
	for recipe: Dictionary in _db.recipes:
		out += str(int(_db.recipe_unlocked(recipe, hero)))
	return out


## Что герой уже находил: ничего, каждый предмет поодиночке, случайные наборы, всё сразу.
func _find_sets() -> Array[Dictionary]:
	var out: Array[Dictionary] = [{}]
	var all := {}
	for id in range(1, _db.item_defs.size()):
		out.append({id: true})
		all[id] = true
	var rng := RandomNumberGenerator.new()
	rng.seed = 31337
	for share: float in [0.02, 0.05, 0.1, 0.3, 0.6]:
		for n in 6:
			var some := {}
			for id in range(1, _db.item_defs.size()):
				if rng.randf() < share:
					some[id] = true
			out.append(some)
	out.append(all)
	return out


func _seen(finds: Dictionary) -> String:
	return ",".join(finds.keys().map(str))


## f64 по битам: сверка без округления при печати.
func _bits(value: float) -> String:
	var bytes := PackedByteArray()
	bytes.resize(8)
	bytes.encode_double(0, value)
	return bytes.hex_encode()
