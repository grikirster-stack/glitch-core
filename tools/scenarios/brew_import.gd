extends ScenarioBase
## Привезённые дары (Т1 эпика #1516, #908; docs/adr/0029-cauldron.md, § 23): зелье края, который уже
## в книге рецептов котика, варится в любом котле — из даров того края, по его рецепту в этой
## вселенной. Решение владельца 19.12.2026: «привезённые дары можно использовать для варки, когда
## соответствующий рецепт уже открыт; доставка ингредиентов сама по себе рецепт не открывает».
##  * общий список даров: любая кладовая — из него, даров меньше пустого полубайта сети; рецепт края
##    этой вселенной у своего края — тот же, что у мира;
##  * книга пуста — дар чужого края котёл не берёт и говорит, чей это дар и как его открыть;
##  * край в книге — его дар котёл берёт; рецепт того края — его зелье в рюкзак, слова «готово» и
##    «рецепт из книги»; книга не пополнилась, мир рецепт своего края не узнал, хроника молчит;
##  * не тот набор с привезённым даром — дары пропали, искорки — по рецепту края из книги; только
##    свои дары — искорки по рецепту этого мира, как всегда;
##  * дар края, которого нет в книге, котёл не берёт, даже когда другой край в книге;
##  * E пустой лапой — рецепт края из книги своей строкой ленты; вся книга — по два края в строке;
##    подсказки садовницы и книжки — тоже своей; каждая строка влезает в три ряда ленты;
##  * запись сети и сохранение котла с привезёнными дарами; свои дары — прежние номера;
##  * книга героя клиента у хоста — из приветствия; варка по рецепту своего края её пополняет.
## Зал вырезан в камне под землёй, как у сценария cauldron.

const HALL_W: int = 16
const HALL_H: int = 6

var _x0: int = 0
var _floor: int = 0
var _pot_cell: Vector2i = Vector2i.ZERO
var _pot: Cauldron = null
var _brew0: int = 0
## Край из книги, его рецепт в этой вселенной и привезённый дар из этого рецепта.
var _land: String = ""
var _recipe: Array = []
var _brought: int = IDs.I.NONE
## Дар края, которого в книге нет (и нет в кладовой этого мира).
var _stranger: int = IDs.I.NONE


func run() -> void:
	await wait(0.3)
	_brew0 = Game.brew_state
	Game.brew_state = 0
	_clear_book()
	_x0 = World.W / 2 - 110
	var low: int = 0
	for x in range(_x0 - 2, _x0 + HALL_W + 2):
		low = maxi(low, World.surface[x])
	_floor = mini(low + 30, World.H - 8)
	_carve_box(_x0, _x0 + HALL_W - 1, _floor - HALL_H, _floor)
	_gifts()
	if not _pick():
		_cleanup()
		finish()
		return
	_pot_cell = Vector2i(_x0 + 6, _floor - 1)
	_pot = put_machine("Cauldron", _pot_cell, 0) as Cauldron
	ok("котёл поставлен", _pot != null)
	if _pot == null:
		_cleanup()
		finish()
		return
	await _no_book()
	RecipeAlbum.note(_land)
	await _with_book()
	await _miss()
	await _status()
	_wire()
	_proxy_book()
	_cleanup()
	finish()


# ------------------------------------------------------------------ ДАРЫ И РЕЦЕПТЫ

func _gifts() -> void:
	var all: Array = Brew.all_gifts()
	var inside: bool = true
	var sizes: PackedStringArray = PackedStringArray()
	for b in Biomes.ORDER:
		var pool: Array = Brew.larder(String(b))
		sizes.append("%s %d" % [b, pool.size()])
		for id in pool:
			inside = inside and all.has(int(id))
	var uniq: Dictionary = {}
	for id in all:
		uniq[int(id)] = true
	ok("все кладовые краёв — из общего списка даров; даров меньше пустого полубайта сети", inside
			and uniq.size() == all.size() and all.size() < Cauldron.NET_NONE, "даров %d; %s" % [all.size(), ", ".join(sizes)])
	ok("рецепт края этой вселенной у своего края — тот же, что у мира", Cauldron.home_seed() >= 0
			and (World.biome != Biomes.MEADOW or Cauldron.land_recipe(World.biome) == Cauldron.world_recipe())
			and Cauldron.land_recipe("snow") == Brew.recipe(Biomes.world_seed(Cauldron.home_seed(), "snow"), "snow"),
			"%s | %s" % [str(Cauldron.land_recipe(World.biome)), str(Cauldron.world_recipe())])


## Край для книги: в его рецепте есть дар, которого нет в кладовой этого мира, — его и везут. И
## дар третьего края, которого в книге не будет.
func _pick() -> bool:
	var own: Array = Cauldron.larder()
	for b in Biomes.ORDER:
		if String(b) == World.biome:
			continue
		var r: Array = Cauldron.land_recipe(String(b))
		for id in r:
			if not own.has(int(id)):
				_land = String(b)
				_recipe = r
				_brought = int(id)
				break
		if _land != "":
			break
	for id in Brew.all_gifts():
		if not own.has(int(id)) and not Brew.larder(_land).has(int(id)) and not Brew.lands_with(int(id)).is_empty():
			_stranger = int(id)
			break
	ok("есть край, в рецепте которого привезённый дар, и дар края не из книги", _land != "" and _stranger != IDs.I.NONE,
			"%s %s, чужой %d" % [_land, str(_recipe), _stranger])
	return _land != "" and _stranger != IDs.I.NONE


# ------------------------------------------------------------------ БЕЗ КНИГИ

func _no_book() -> void:
	await _stand(4)
	aim(World.cell_to_world(_pot_cell))
	_hand(_brought, 1)
	UI.hud.clear_notes()
	await _tap_e()
	ok("книга пуста — привезённый дар котёл не берёт и говорит, чей он и как сварить его зелье здесь",
			_pot.pot.is_empty() and player.inv.count_of(_brought) == 1 and note_has("Это дар другого края")
			and note_has(RecipeAlbum.land_name(_land)) and note_has("книгу рецептов"), _notes())
	_hand(IDs.I.PLANKS, 1)
	UI.hud.clear_notes()
	await _tap_e()
	ok("не дар — как раньше: «это в котёл не кладут» и дары этого края", _pot.pot.is_empty()
			and note_has("Это в котёл не кладут") and note_has(Cauldron.names(Cauldron.larder())), _notes())
	_take_all()


# ------------------------------------------------------------------ КРАЙ В КНИГЕ

func _with_book() -> void:
	var book0: int = RecipeAlbum.mask()
	ok("край записан в книгу: маска — его бит", book0 == RecipeAlbum.bit(_land) and RecipeAlbum.in_mask(book0, _land)
			and player.recipe_book() == book0, "маска %d" % book0)
	await _stand(4)
	aim(World.cell_to_world(_pot_cell))
	_hand(_stranger, 1)
	UI.hud.clear_notes()
	await _tap_e()
	ok("дар края, которого нет в книге, котёл не берёт и тогда", _pot.pot.is_empty() and player.inv.count_of(_stranger) == 1
			and note_has("Это дар другого края"), _notes())
	_take_all()
	var chron0: int = _brew_events()
	UI.hud.clear_notes()
	await _brew(_recipe)
	var potion: int = Brew.potion_of(_land)
	ok("рецепт края из книги — его зелье в рюкзаке; сказано «готово» и откуда рецепт",
			player.inv.count_of(potion) == 1 and _pot.potions == 1 and note_has("Это рецепт края %s" % RecipeAlbum.land_name(_land))
			and note_has(Tr.shown(String(Cauldron.potion_lines(potion)[0]))), _notes())
	ok("ввоз рецепт не открывает: книга та же, мир рецепт своего края не узнал, хроника молчит",
			RecipeAlbum.mask() == book0 and (Game.brew_state & Game.BREW_KNOWN) == 0 and _brew_events() == chron0
			and not _pot.known(), "маска %d, мир %d" % [RecipeAlbum.mask(), Game.brew_state])
	_take_all()


# ------------------------------------------------------------------ НЕ ТОТ НАБОР

func _miss() -> void:
	# Привезённый дар и два дара края, которых нет в его рецепте: верный — один.
	var wrong: Array = [_brought]
	for id in Brew.larder(_land):
		if wrong.size() < Brew.PARTS and not _recipe.has(int(id)) and not wrong.has(int(id)):
			wrong.append(int(id))
	var expect: int = Brew.hits(_recipe, wrong)
	UI.hud.clear_notes()
	await _brew(wrong)
	ok("не тот набор с привезённым даром — дары пропали, искорки — по рецепту края из книги",
			wrong.size() == Brew.PARTS and _pot.last == wrong and _pot.last_hits == expect and _pot.potions == 1
			and note_has("Пуф"), "%s — верных %d, ждали %d | %s" % [str(_pot.last), _pot.last_hits, expect, _notes()])
	# Только свои дары: искорки — по рецепту этого мира, книга ни при чём.
	var own: Array = []
	for id in Cauldron.larder():
		if own.size() < Brew.PARTS and not Cauldron.world_recipe().has(int(id)):
			own.append(int(id))
	while own.size() < Brew.PARTS:
		for id in Cauldron.world_recipe():
			if own.size() < Brew.PARTS and not own.has(int(id)):
				own.append(int(id))
	if Brew.is_recipe(Cauldron.world_recipe(), own) or Cauldron.foreign_land(RecipeAlbum.mask(), own) != "":
		ok("свои дары: набор не рецепт (сид без такого набора — пропуск)", true)
		return
	await _brew(own)
	ok("только свои дары — искорки по рецепту этого мира, как всегда", _pot.last_hits == Brew.hits(Cauldron.world_recipe(), own),
			"верных %d" % _pot.last_hits)


# ------------------------------------------------------------------ СТРОКА КОТЛА

func _status() -> void:
	await _stand(4)
	aim(World.cell_to_world(_pot_cell))
	select_empty_slot()
	UI.hud.clear_notes()
	await _tap_e()
	ok("E пустой лапой — в строке котла рецепт края из книги", note_has("Из твоей книги рецептов здесь сваришь")
			and note_has(RecipeAlbum.land_name(_land)) and note_has(Cauldron.names(_recipe)), _notes())
	ok("без книги строки о ней нет", not Tr.shown(_pot.status_pack(null)).contains("книги рецептов"))
	# Рецепт из книги — своей строкой ленты: хвостом строки о котле он уходил за «…» (три ряда).
	var told: Array = _note_texts()
	var from_book: int = 0
	var cut: PackedStringArray = PackedStringArray()
	for line in told:
		if String(line).contains("Из твоей книги рецептов"):
			from_book += 1
		if not _fits_feed(String(line)):
			cut.append(String(line))
	ok("о котле и о книге — две строки ленты, обе влезают в три ряда на ПК и на телефоне",
			told.size() == 2 and from_book == 1 and cut.is_empty(), "строк %d, из книги %d, не влезли: %s | %s"
			% [told.size(), from_book, " | ".join(cut), _notes()])
	_full_book()
	_clues()
	_other_languages()


## Вся книга: рецепты всех краёв, кроме этого, — по Cauldron.BOOK_ROW в строке; каждая строка влезает
## в ленту, все края названы, а строк не больше, чем лента держит разом (шесть).
func _full_book() -> void:
	var book: int = 0
	var lands: Array = []
	for b in Biomes.ORDER:
		book |= RecipeAlbum.bit(String(b))
		if String(b) != World.biome:
			lands.append(String(b))
	var lines: Array = Cauldron.book_packs(book)
	var named: int = 0
	var cut: PackedStringArray = PackedStringArray()
	var wide: int = 0
	for raw in lines:
		var line: String = Tr.shown(String(raw))
		if not _fits_feed(line):
			cut.append(line)
		var here: int = 0
		for b in lands:
			if line.contains(RecipeAlbum.land_name(String(b)) + " — " + Cauldron.names(Cauldron.land_recipe(String(b)))):
				here += 1
		named += here
		wide = maxi(wide, here)
	@warning_ignore("integer_division")
	var want: int = (lands.size() + Cauldron.BOOK_ROW - 1) / Cauldron.BOOK_ROW
	ok("вся книга: каждый край с рецептом назван, в строке не больше %d краёв, все строки влезают в ленту" % Cauldron.BOOK_ROW,
			named == lands.size() and lines.size() == want and wide <= Cauldron.BOOK_ROW and cut.is_empty()
			and lines.size() + 2 <= 6, "краёв %d, названо %d, строк %d (ждали %d), не влезли: %s"
			% [lands.size(), named, lines.size(), want, " | ".join(cut)])


## Подсказки садовницы и старой книжки — своей строкой, а не хвостом строки «котёл варит из…»:
## вместе это до 250 знаков, и дар садовницы уходил за «…».
func _clues() -> void:
	var state0: int = Game.brew_state
	var last0: Array = _pot.last
	var hits0: int = _pot.last_hits
	Game.brew_state = Game.BREW_HINT
	var cut: PackedStringArray = PackedStringArray()
	var shapes: PackedStringArray = PackedStringArray()
	var split: bool = true
	for was in [-1, 1]:
		_pot.last = [] if was < 0 else Cauldron.larder().slice(0, Brew.PARTS)
		_pot.last_hits = was
		var lines: Array = _pot.status_packs(null)
		shapes.append(str(lines.size()))
		split = split and lines.size() == 2 and Tr.shown(String(lines[1])).begins_with("Садовница назвала один дар рецепта")
		for raw in lines:
			if not _fits_feed(Tr.shown(String(raw))):
				cut.append(Tr.shown(String(raw)))
	_pot.last = last0
	_pot.last_hits = hits0
	Game.brew_state = state0
	ok("подсказки садовницы и книжки — отдельной строкой; с ними все строки котла влезают в ленту",
			split and cut.is_empty(), "строк %s, не влезли: %s" % ["/".join(shapes), " | ".join(cut)])


## На каждом языке каталога: что котёл говорит о себе (не варили, прошлая варка, рецепт найден),
## подсказки и вся книга рецептов — каждая строка влезает в ленту. Перевод длиннее русского на
## четверть, и в одну строку с книгой он не влезал ни на одном языке.
func _other_languages() -> void:
	var state0: int = Game.brew_state
	var last0: Array = _pot.last
	var hits0: int = _pot.last_hits
	var book: int = 0
	for b in Biomes.ORDER:
		book |= RecipeAlbum.bit(String(b))
	var cut: PackedStringArray = PackedStringArray()
	var seen: int = 0
	for lang in Tr.languages():
		Tr.set_language(String(lang), false)
		var lines: Array = Cauldron.book_packs(book)
		for state in [0, Game.BREW_HINT, Game.BREW_KNOWN]:
			Game.brew_state = int(state)
			for was in [-1, 1]:
				_pot.last = [] if was < 0 else Cauldron.larder().slice(0, Brew.PARTS)
				_pot.last_hits = was
				lines.append_array(_pot.status_packs(null))
		for raw in lines:
			seen += 1
			var line: String = Tr.shown(String(raw))
			if not _fits_feed(line):
				cut.append("%s: %s" % [lang, line])
	Tr.set_language(Tr.SOURCE, false)
	Game.brew_state = state0
	_pot.last = last0
	_pot.last_hits = hits0
	ok("на всех языках (%d) строки котла и книги влезают в ленту" % Tr.languages().size(), cut.is_empty()
			and Tr.languages().size() >= 6, "строк %d, не влезли: %s" % [seen, " | ".join(cut)])


# ------------------------------------------------------------------ СЕТЬ И СОХРАНЕНИЕ

func _wire() -> void:
	_pot.pot = [_brought, int(Cauldron.larder()[0])]
	_pot.last = [_stranger, _brought, int(Cauldron.larder()[1])]
	_pot.last_hits = 1
	var net: Cauldron = Cauldron.new()
	var read: int = net.apply_net_state(_pot.net_state())
	ok("запись сети: привезённые дары в котле и в прошлой варке доходят до клиента",
			read == MachineBase.NET_BASE_BYTES + Cauldron.NET_TAIL and net.pot == _pot.pot and net.last == _pot.last
			and net.last_hits == 1, "в котле %s, было %s" % [str(net.pot), str(net.last)])
	var pool: Array = Cauldron.net_pool()
	ok("свои дары — прежние номера: кладовая края первой, привезённые следом",
			pool.slice(0, Cauldron.larder().size()) == Cauldron.larder() and pool.size() == Brew.all_gifts().size(), str(pool))
	var copy: Cauldron = Cauldron.new()
	copy.load_state(_pot.save_state())
	ok("сохранение котла с привезёнными дарами", copy.pot == _pot.pot and copy.last == _pot.last and copy.last_hits == 1)
	# Варка идёт, а сервер перезапустили: книга того, кто варит, — в записи котла.
	_pot.pot = _recipe.duplicate()
	_pot.brewing = true
	_pot._cook_book = RecipeAlbum.bit(_land)
	var mid: Cauldron = Cauldron.new()
	mid.load_state(_pot.save_state())
	_pot.brewing = false
	_pot._cook_book = 0
	ok("варка с привезёнными дарами после загрузки помнит книгу того, кто варит", mid.brewing
			and mid._cook_book == RecipeAlbum.bit(_land) and mid.pot == _recipe)
	net.free()
	copy.free()
	mid.free()
	_pot.pot = []
	_pot.last = []
	_pot.last_hits = -1


## Книга героя клиента у хоста: из приветствия (Net.peers), варка по рецепту своего края её пополняет.
func _proxy_book() -> void:
	const PEER: int = 7777
	var role: int = player.net_role
	var peer0: int = player.peer_id
	var had: bool = Net.peers.has(PEER)
	Net.peers[PEER] = {"peer": PEER, "book": RecipeAlbum.bit("snow")}
	player.net_role = Player.NetRole.PROXY
	player.peer_id = PEER
	var from_hello: int = player.recipe_book()
	player.brew_done()
	var after: int = player.recipe_book()
	player.net_role = role
	player.peer_id = peer0
	if not had:
		Net.peers.erase(PEER)
	ok("книга героя клиента у хоста — из приветствия; варка по рецепту своего края её пополняет",
			from_hello == RecipeAlbum.bit("snow") and after == RecipeAlbum.bit("snow") | RecipeAlbum.bit(World.biome),
			"%d → %d" % [from_hello, after])


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _brew(ids: Array) -> void:
	await _stand(4)
	aim(World.cell_to_world(_pot_cell))
	for id in ids:
		_hand(int(id), 1)
		await wait(0.1)
		await _tap_e()
	if _pot.brewing:
		_pot.job = Balance.BREW_TIME - 0.2
	await wait_until(func() -> bool: return not _pot.brewing, 3.0)
	await wait(0.2)


func _brew_events() -> int:
	var n: int = 0
	for rec in Chronicle.list:
		for e in (rec as Dictionary).get("ev", []):
			if String(e[0]) == "brew":
				n += 1
	return n


func _hand(id: int, n: int) -> void:
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(id, n)
	player.inv.selected = slot


func _tap_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.15)


func _stand(k: int) -> void:
	clear_input()
	player.mouse_reset()
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	player.global_position = Vector2(float((_x0 + k) * World.TILE) + 8.0, float(_floor * World.TILE) - Player.SIZE.y * 0.5 - 0.5)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.15)


func _take_all() -> void:
	var ids: Array = Brew.all_gifts()
	ids.append_array([IDs.I.PLANKS, IDs.I.MOUSE_POTION])
	for potion in Brew.POTIONS.values():
		ids.append(int(potion))
	for id in ids:
		while player.inv.count_of(int(id)) > 0:
			player.inv.remove_id(int(id), 1)


func _carve_box(x0: int, x1: int, y0: int, y1: int) -> void:
	for x in range(x0 - 1, x1 + 2):
		for y in range(y0 - 1, y1 + 1):
			var edge: bool = x == x0 - 1 or x == x1 + 1 or y == y0 - 1 or y == y1
			World.set_tile(x, y, IDs.T.STONE if edge else IDs.T.AIR)


func _clear_book() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	var path: String = Profile.default_path()
	if Profile.fetch(cfg, path) == OK and cfg.has_section(RecipeAlbum.SECTION):
		cfg.erase_section(RecipeAlbum.SECTION)
		Profile.store(cfg, path)
	RecipeAlbum.forget()


func _cleanup() -> void:
	clear_input()
	_take_all()
	if _pot != null and is_instance_valid(_pot):
		remove_machine(_pot_cell)
	_clear_book()
	Game.brew_state = _brew0


func _notes() -> String:
	return " | ".join(PackedStringArray(_note_texts()))


func _note_texts() -> Array:
	var out: Array = []
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return out


## Влезает ли строка в ленту развёрнутой, без «…»: три ряда на ПК (основной кегль, до 620 px) и на
## телефоне (мелкий кегль, до HUD.TOP_NOTE_WIDE_MAX px; экран 1600 px при 250 % — 640 логических).
func _fits_feed(text: String) -> bool:
	var hud: HUD = UI.hud
	var pc: int = hud._wrap_text(text, UI.FONT["body"], 620.0, HUD.NOTE_ROWS_FULL + 1).size()
	var phone: int = hud._wrap_text(text, UI.FONT["small"], minf(640.0 * HUD.TOP_NOTE_WIDE, HUD.TOP_NOTE_WIDE_MAX), 4).size()
	return pc <= HUD.NOTE_ROWS_FULL and phone <= 3
