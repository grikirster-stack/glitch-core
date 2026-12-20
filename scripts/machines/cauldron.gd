class_name Cauldron
extends MachineBase
## Котёл (ADR-029): варит секретное зелье этого мира из трёх разных даров края.
##
##   * E с даром края в лапе — один предмет уходит в котёл. Дары края — кладовая этого мира
##     (Brew.larder): цветок, колосок, яйцо, уголь и плоды местных деревьев. Другое котёл не
##     берёт и говорит, что в него кладут. Один и тот же дар дважды не кладут.
##   * E пустой лапой — забрать последний дар обратно; у пустого котла — что с ним делать: по
##     строке ленты на каждую часть (status_packs), чтобы ни одна не ушла за «…».
##   * Третий дар — котёл закипает и варит BREW_TIME секунд. Все три из секретного рецепта мира
##     (Brew.recipe) — зелье края тому, кто варил (Brew.potion_of: в Адском краю — «Огненное»,
##     в Снегу — «Ледяное», в Горах — «Горное», в Грибном лесу — «Грибное», в Городе котиков —
##     «Городское», на лугу — «Мышиное»); мир запоминает, что рецепт найден, и котлы
##     показывают его всем. Иначе дары пропали, а над котлом столько искорок, сколько
##     даров было верных; столько же заклёпок на его боку горит до следующей варки.
##   * Сняли котёл — дары, что в нём лежали, падают рядом.
##   * Привезённые дары (Т1, #908; ADR-029 § 23): зелье края, который уже в книге рецептов котика,
##     варится и здесь — из даров того края, по его рецепту в этой вселенной (Brew.land_recipe).
##     Дар чужого края котёл берёт только у того, у кого этот край в книге; книгу по-прежнему пишет
##     только варка по рецепту в своём краю.
## Работники, тележки и раздатчики в котёл не носят (input_accepts — нет): зелье варят только
## своими лапами. Считает хост; клиенту — хвост net_state: что в котле, варится ли, чем
## кончилась прошлая варка и что мир уже знает.

const NET_TAIL: int = 4
## «Пусто» в полубайте хвоста сети: номера даров — места в кладовой края (0…14).
const NET_NONE: int = 15
## Сколько краёв из книги рецептов называет одна строка ленты (book_packs): два — около 115
## знаков, три ряда развёрнутой строки и на телефоне.
const BOOK_ROW: int = 2
const TONE: Color = Color(0.82, 0.92, 0.78)
const TONE_GOOD: Color = Color(0.75, 1.0, 0.7)
const TONE_WARN: Color = Color(1.0, 0.85, 0.6)
const TONE_FOUND: Color = Color(0.86, 0.72, 1.0)
const C_OUT: Color = Color("#3A2420")
const C_POT: Color = Color("#C8743A")
const C_POT_D: Color = Color("#8E4A24")
const C_POT_HI: Color = Color("#E8A06A")
const C_LEG: Color = Color("#6A6E78")
const C_BREW: Color = Color("#7ACB3A")
const C_BREW_HI: Color = Color("#B8F07A")
const C_FIRE: Color = Color("#FF8A2A")
const C_FIRE_HI: Color = Color("#FFE27A")
const C_STUD_ON: Color = Color("#FFE27A")
const C_STUD_OFF: Color = Color("#5A3420")
const C_SMOKE: Color = Color("#9A95AE")
const C_MAGIC: Color = Color("#C58CF0")

## Что лежит в котле, по порядку закладки: до Brew.PARTS разных даров.
var pot: Array = []
## Котёл варит; job — сколько секунд (0…BREW_TIME).
var brewing: bool = false
var job: float = 0.0
## Прошлая варка: что в ней было и сколько даров оказались верными (−1 — ещё не варили).
var last: Array = []
var last_hits: int = -1
## Сколько раз котёл варил и сколько раз вышло зелье (сценарии).
var brews: int = 0
var potions: int = 0
## Облачко итога над котлом: сколько секунд ещё висит и сколько в нём искорок.
var _puff: float = 0.0
var _puff_hits: int = 0
## Хост: кто положил третий дар (id узла героя) — ему зелье и слова об итоге; его книга рецептов
## маской краёв (Т1) — с ней варка кончится так же, если он отойдёт или выйдет из игры.
var _cook: int = 0
var _cook_book: int = 0
## Клиент: что мир уже знает (у хоста — Game.brew_state).
var _net_known: bool = false
var _net_hinted: bool = false
var _t: float = 0.0
var _interact_frame: int = -10


func _init() -> void:
	kind = "Cauldron"
	z_index = 3


# ------------------------------------------------------------------ РЕЦЕПТ МИРА

## Кладовая этого мира: что кладут в котёл.
static func larder() -> Array:
	return Brew.larder(World.biome, WorldPack.plant_kinds())


## Секретный рецепт этого мира.
static func world_recipe() -> Array:
	return Brew.recipe(int(World.world_seed), World.biome, WorldPack.plant_kinds())


## Дом, где на полке стоит старая книжка с рецептом этого мира (этап К4, Brew.book_owner), —
## null, если у этого жителя в мире нет дома (свой мир сервера без него).
static func book_house() -> VillageHouse:
	return World.house_of(Brew.book_owner(int(World.world_seed), World.biome))


## Как зовут хозяина книжки — в строках садовницы и котла («у Бабушки Мурлыки»). "" — книжки нет.
static func book_keeper() -> String:
	if book_house() == null:
		return ""
	return Village.shown_name(Brew.book_owner(int(World.world_seed), World.biome))


## Дары словами, через запятую: «яблоко, цветок, уголь».
static func names(ids: Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for id in ids:
		parts.append(Tr.lower(Tr.s(DB.item_name(int(id)))))
	return ", ".join(parts)


## То же для строки другому (Tr.pack): котёл говорит и с героем клиента — названия даров
## переведёт тот, кто прочтёт.
static func names_pack(ids: Array) -> String:
	var parts: Array = []
	for id in ids:
		parts.append(Tr.word(DB.item_name(int(id)), true))
	return Tr.join(parts)


## Кто хранит книжку со вторым даром — словом для Tr.pack ("" — книжки в мире нет).
static func book_keeper_word() -> String:
	if book_house() == null:
		return ""
	return Tr.word(Village.npc_name(Brew.book_owner(int(World.world_seed), World.biome)))


# ------------------------------------------------------------------ ПРИВЕЗЁННЫЕ ДАРЫ (Т1)

## Сид стартового мира этой вселенной: от него сиды краёв (Biomes.world_seed) и их рецепты
## (Brew.land_recipe). −1 — неизвестно (котолёта нет, а мир не стартовый): рецептов других краёв
## котёл тогда не знает.
static func home_seed() -> int:
	if Game.voyage != null:
		return int(Game.voyage.home_seed)
	return int(World.world_seed) if World.biome == Biomes.MEADOW else -1


## Книга рецептов героя p маской краёв (Player.recipe_book); 0 — не герой.
static func book_of(p) -> int:
	if p == null or not is_instance_valid(p) or not p.has_method("recipe_book"):
		return 0
	return int(p.recipe_book())


## Края из книги book, кроме этого: их зелья котёл варит здесь из привезённых даров.
static func book_lands(book: int) -> Array:
	var out: Array = []
	if book == 0 or home_seed() < 0:
		return out
	for b in Biomes.ORDER:
		if String(b) != World.biome and RecipeAlbum.in_mask(book, String(b)):
			out.append(String(b))
	return out


## Края из книги book, в кладовой которых есть дар id: с такой книгой котёл его берёт.
static func gift_lands(book: int, id: int) -> Array:
	var out: Array = []
	for b in book_lands(book):
		if Brew.larder(String(b)).has(id):
			out.append(String(b))
	return out


## Рецепт края biome в этой вселенной.
static func land_recipe(biome: String) -> Array:
	return Brew.land_recipe(home_seed(), biome)


## Чьё зелье выходит из даров pot по книге book: край, чей рецепт они составляют ("" — ничей).
static func foreign_land(book: int, gifts: Array) -> String:
	for b in book_lands(book):
		if Brew.is_recipe(land_recipe(String(b)), gifts):
			return String(b)
	return ""


## Сколько даров неудачной варки верны (искорки): только свои дары — по рецепту этого мира, как
## всегда; есть привезённый — по лучшему из рецептов краёв книги. Рецепт, которого котик не открыл,
## искорки не подсказывают: ввоз рецепт не открывает.
static func miss_hits(book: int, gifts: Array) -> int:
	var own: Array = larder()
	var brought: bool = false
	for id in gifts:
		if not own.has(int(id)):
			brought = true
	if not brought:
		return Brew.hits(world_recipe(), gifts)
	var best: int = 0
	for b in book_lands(book):
		best = maxi(best, Brew.hits(land_recipe(String(b)), gifts))
	return best


## Имя края словом для строки другому (Tr.pack).
static func land_word(biome: String) -> String:
	return Tr.word(String(Biomes.NAMES.get(biome, Biomes.NAMES[Biomes.MEADOW])))


## Что сказать о вещи id, которую котёл не берёт (Tr.pack): дар другого края — какого и как сварить
## его зелье здесь; не дар — какие дары у этого края.
static func refusal_pack(id: int) -> String:
	var lands: Array = []
	for b in Brew.lands_with(id):
		if String(b) != World.biome:
			lands.append(land_word(String(b)))
	if lands.is_empty() or larder().has(id):
		return Tr.pack("Это в котёл не кладут. Дары этого края: %s.", [names_pack(larder())])
	return Tr.pack("Это дар другого края: {lands}. Найди там секретный рецепт — он запишется в книгу рецептов, и зелье того края можно будет варить и здесь.",
			{"lands": Tr.join(lands)})


## Рецепты краёв из книги героя, которые варит этот котёл, — строками для ленты (Tr.pack; пусто —
## таких нет): «Из твоей книги рецептов здесь сваришь: Снег — шишка, уголь, яйцо». В строке не
## больше BOOK_ROW краёв: развёрнутая строка ленты — три ряда, около 185 знаков на ПК и 160 на
## телефоне, а рецепт края — три дара и его имя.
static func book_packs(book: int) -> Array:
	var out: Array = []
	var parts: Array = []
	for b in book_lands(book):
		parts.append(Tr.pack("{land} — {gifts}", {"land": land_word(String(b)), "gifts": names_pack(land_recipe(String(b)))}))
		if parts.size() >= BOOK_ROW:
			out.append(Tr.pack("Из твоей книги рецептов здесь сваришь: %s.", [Tr.join(parts, "; ")]))
			parts = []
	if not parts.is_empty():
		out.append(Tr.pack("Из твоей книги рецептов здесь сваришь: %s.", [Tr.join(parts, "; ")]))
	return out


## Книга рецептов строками для журнала (#908): у каждого края, что уже в книге book, — его три дара,
## «Снег — шишка, уголь, яйцо». Котёл называет их только у себя (book_packs), и дома рецепт края
## было не вспомнить, не подходя к котлу (агентский прогон Т1/Т2, декабрь 2026). Свой край — по
## рецепту этого мира и только если его здесь уже нашли (книга одна на все миры, а рецепт у каждого
## мира свой); другие края — как их варит здешний котёл из привезённых даров (land_recipe). Мир
## без котолёта и не стартовый рецептов других краёв не знает: их строк нет.
static func book_lines(book: int) -> Array:
	var out: Array = []
	for b in RecipeAlbum.lands():
		var land: String = String(b)
		if not RecipeAlbum.in_mask(book, land):
			continue
		var gifts: Array = []
		if land == World.biome:
			if world_known():
				gifts = world_recipe()
		elif home_seed() >= 0:
			gifts = land_recipe(land)
		if not gifts.is_empty():
			out.append("%s — %s" % [RecipeAlbum.land_name(land), names(gifts)])
	return out


## Рецепт этого мира найден — не глядя на котёл (known у котла): у хоста — память мира, у клиента —
## снимок входа или то, что прислал любой котёл мира (рецепт могли найти и после входа).
static func world_known() -> bool:
	if (Game.brew_state & Game.BREW_KNOWN) != 0:
		return true
	if Net.is_client():
		for m in World.machines.values():
			if m is Cauldron and m.known():
				return true
	return false


## Рецепт края найден: мир его помнит.
func known() -> bool:
	if Net.is_authority():
		return (Game.brew_state & Game.BREW_KNOWN) != 0
	return _net_known


## Садовница уже назвала первый дар рецепта.
func hinted() -> bool:
	if Net.is_authority():
		return (Game.brew_state & Game.BREW_HINT) != 0
	return _net_hinted


# ------------------------------------------------------------------ E И ПОДСКАЗКИ

## E (хост и одиночная; клиенту ответит его герой у хоста). Вызов идёт каждый кадр, пока E
## зажата; срабатывает один раз на нажатие.
func interact(p) -> void:
	var f: int = Engine.get_physics_frames()
	var fresh: bool = f - _interact_frame > 1
	_interact_frame = f
	if not fresh or not Net.is_authority() or p == null or not is_instance_valid(p) or not p.has_method("tell"):
		return
	# Строки герою — ключ или Tr.pack: E жмёт и герой клиента, переведёт он сам.
	if raid_stopped:
		p.tell("Котёл помят после налёта. Почини камнем или хламом.", TONE_WARN)
		return
	if brewing:
		p.tell(Tr.pack("Котёл варит. Ещё %d с.", [ceili(Balance.BREW_TIME - job)]), TONE)
		return
	var st: ItemStack = p.inv.selected_stack()
	if st.is_empty():
		if pot.is_empty():
			# Каждая часть — своей строкой ленты: одной строкой они в три ряда не влезали.
			for line in status_packs(p):
				p.tell(String(line), TONE)
		else:
			_take_back(p)
		return
	var id: int = st.id
	# Дар чужого края — только у того, у кого этот край в книге рецептов (Т1).
	if not larder().has(id) and gift_lands(book_of(p), id).is_empty():
		p.tell(refusal_pack(id), TONE_WARN)
		return
	if pot.has(id):
		p.tell(Tr.pack("В котле уже есть %s. Нужны три разных дара.", [names_pack([id])]), TONE_WARN)
		return
	p.inv.remove_at(p.inv.selected, 1)
	pot.append(id)
	anim = 1.0
	_sound("place", -8.0, 0.75)
	if pot.size() >= Brew.PARTS:
		_start(p)
		p.tell(Tr.pack("Котёл закипел! Через %d секунд узнаем, что вышло.", [int(Balance.BREW_TIME)]), TONE_GOOD)
	else:
		p.tell(Tr.pack("В котле: %s. Нужно три разных дара — клади ещё.", [names_pack(pot)]), TONE)
	queue_redraw()


## Последний дар — обратно в рюкзак: положил не то — не беда.
func _take_back(p) -> void:
	var id: int = int(pot.pop_back())
	var left: int = p.inv.add(id, 1)
	if left > 0:
		ItemEntity.drop(id, left, p.global_position)
	_sound("pickup", -10.0, 1.1)
	p.tell(Tr.pack("Из котла снова в рюкзаке: %s.", [names_pack([id])]), TONE)
	queue_redraw()


## Что с котлом — одним текстом (E пустой лапой по пустому котлу), на языке игрока: и рецепты
## краёв из книги героя p, которые варит этот котёл (Т1). Герою это говорят по частям (status_packs).
func status_line(p = null) -> String:
	return Tr.shown(status_pack(p))


## То же одной строкой — Tr.pack (сценарии и переводы): части status_packs через пробел.
func status_pack(p = null) -> String:
	var parts: Array = status_packs(p)
	return String(parts[0]) if parts.size() == 1 else Tr.join(parts, " ")


## Что котёл говорит по E пустой лапой — строками для ленты (Tr.pack: хост говорит их и герою
## клиента, переведёт тот, кто прочтёт): что с котлом; подсказки садовницы и книжки, пока рецепт не
## найден; рецепты краёв из книги героя p (book_packs). Раньше это была одна строка — до 250 знаков,
## а развёрнутая строка ленты — три ряда: на ПК за «…» уходило имя последнего дара («Мурград —
## уголь, цветок, в…»), на телефоне — весь список из книги, а у подсказок — сам дар садовницы
## (прогон котла харнессом, #908, декабрь 2026). Длинные строки лента разворачивает по очереди.
func status_packs(p = null) -> Array:
	var out: Array = _status_own()
	out.append_array(book_packs(book_of(p)))
	return out


## Что с самим котлом: рецепт края, если мир его знает; иначе — из чего варить или чем кончилась
## прошлая варка, и отдельной строкой — что подсказали садовница и книжка.
func _status_own() -> Array:
	if known():
		return [Tr.pack(potion_lines(Brew.potion_of(World.biome))[2], [names_pack(world_recipe())])]
	var out: Array = [Tr.pack("Котёл варит из трёх разных даров этого края: %s. Какие три дают зелье — секрет этого мира.",
			[names_pack(larder())])]
	if last_hits >= 0:
		out = [Tr.pack("Прошлая варка: {pot} — верных даров {hits} из трёх. Замени дар и свари снова.",
				{"pot": names_pack(last), "hits": last_hits})]
	if hinted():
		var clue: Array = [Tr.pack("Садовница назвала один дар рецепта: %s.", [names_pack([world_recipe()[0]])])]
		if book_keeper_word() != "":
			clue.append(Tr.pack("Второй записан в старой книжке — на полке в доме, где живёт {who}.", {"who": book_keeper_word()}))
		out.append(String(clue[0]) if clue.size() == 1 else Tr.join(clue, " "))
	return out


## Подсказка над хотбаром (ET_LOGIC): читает и клиент — только то, что ходит по сети. Вместе
## с хвостом « · [X] — забрать» входит в плашку ПК (сценарий hint_fit).
func logic_hint() -> String:
	return hint_for(raid_stopped, brewing, int(round(progress * 100.0)), pot,
			world_recipe() if known() else [], last, last_hits)


## Строка плашки для котла в таком состоянии: stopped — помят налётом, brewing и pct — варит и
## на сколько процентов, in_pot — дары в котле, recipe — рецепт края, если мир его уже знает
## (иначе пусто), was и hits — прошлая варка и её счёт (−1 — не варили).
static func hint_for(stopped: bool, cooking: bool, pct: int, in_pot: Array, recipe: Array, was: Array,
		hits: int) -> String:
	if stopped:
		return Tr.s("Котёл помят: почини камнем или хламом")
	if cooking:
		return Tr.s("Котёл варит: %d %%") % pct
	if not in_pot.is_empty():
		return Tr.s("В котле: %s. [E] с даром — добавить") % names(in_pot)
	if not recipe.is_empty():
		return Tr.s("Рецепт: %s. [E] — класть") % names(recipe)
	if hits >= 0:
		return Tr.f("Было: {pot} — верных {hits} из 3", {"pot": names(was), "hits": hits})
	return Tr.s("Котёл пуст: [E] с даром края в лапе — положить")


# ------------------------------------------------------------------ ВАРКА

func _process(delta: float) -> void:
	super(delta)
	_t += delta
	if _puff > 0.0:
		_puff = maxf(0.0, _puff - delta)
		queue_redraw()
	# СЕТЬ (ADR-002): варит хост. Клиент рисует по net_state.
	if not Net.is_authority() or raid_stopped or not brewing:
		return
	job += delta
	progress = clampf(job / maxf(Balance.BREW_TIME, 0.001), 0.0, 1.0)
	if job >= Balance.BREW_TIME:
		_finish()


func _start(p) -> void:
	brewing = true
	job = 0.0
	progress = 0.0
	_cook = p.get_instance_id() if p != null and is_instance_valid(p) else 0
	_cook_book = book_of(p)
	_sound("craft", -10.0, 0.7)
	queue_redraw()


## Варка кончилась: рецепт мира — зелье; нет — дары пропали, а искорки говорят, сколько из
## них было верных.
func _finish() -> void:
	var right: bool = Brew.is_recipe(world_recipe(), pot)
	# Рецепт края из книги того, кто варил (Т1): зелье того края, но мир и книга о нём не узнают.
	var land: String = "" if right else foreign_land(_cook_book, pot)
	var hits: int = Brew.PARTS if right or land != "" else miss_hits(_cook_book, pot)
	last = pot.duplicate()
	last_hits = hits
	pot = []
	brewing = false
	job = 0.0
	progress = 0.0
	brews += 1
	_puff = Balance.BREW_PUFF
	_puff_hits = hits
	anim = 1.0
	var cook = instance_from_id(_cook) if _cook != 0 else null
	if cook != null and (not is_instance_valid(cook) or not cook.has_method("tell")):
		cook = null
	_cook = 0
	_cook_book = 0
	if land != "":
		_brewed_foreign(cook, land)
		return
	if not right:
		_sound("break", -8.0, 0.6)
		if cook != null:
			cook.tell(miss_line(hits), TONE_WARN)
		queue_redraw()
		return
	potions += 1
	var first: bool = not known()
	Game.brew_state |= Game.BREW_KNOWN
	_sound("fanfare", -8.0, 1.2)
	var spark: int = randi() & 0xFF
	NetPlayers.play_fx(NetCodec.Fx.FIREWORK, global_position + Vector2(0.0, -10.0), spark)
	if Net.is_host():
		NetPlayers.send_fx(NetCodec.Fx.FIREWORK, global_position + Vector2(0.0, -10.0), spark)
	var potion: int = Brew.potion_of(World.biome)   # своё зелье края (этап К3)
	var left: int = 1
	if cook != null and cook.get("inv") != null:
		left = cook.inv.add(potion, 1)
	if left > 0:
		ItemEntity.drop(potion, left, global_position + Vector2(0.0, -8.0))
	if first:
		# Хроника мира (страница «Мир» журнала): кто нашёл секретный рецепт края.
		Chronicle.note("brew", Chronicle.nick_of(cook))
	if cook != null and cook.has_method("brew_done"):
		cook.brew_done()   # край — в книгу рецептов того, кто варил (RecipeAlbum)
	var words: Array = potion_lines(potion)
	var line: String = String(words[0])
	if first:
		line = Tr.pack(words[1], [names_pack(last)])
	if cook != null:
		cook.tell(line, TONE_FOUND)
	if first:
		# Рецепт края — новость мира: о нём узнают все, кто сейчас в игре.
		for h in Game.players:
			if h != cook and h != null and is_instance_valid(h) and h.has_method("tell") \
					and not bool(h.get("server_ghost")):
				h.tell(Tr.pack("Секретный рецепт края найден: %s. Его покажет любой котёл.", [names_pack(last)]), TONE_FOUND)
	queue_redraw()


## Сварено зелье края land по рецепту из книги рецептов того, кто варил (Т1): зелье — ему (не
## поместилось или он ушёл — рядом на землю), слова — «готово» этого зелья и откуда рецепт. Мир
## рецепт своего края от этого не узнаёт, хроника молчит, книга не пополняется: край в ней уже есть.
func _brewed_foreign(cook, land: String) -> void:
	potions += 1
	_sound("fanfare", -8.0, 1.2)
	var spark: int = randi() & 0xFF
	NetPlayers.play_fx(NetCodec.Fx.FIREWORK, global_position + Vector2(0.0, -10.0), spark)
	if Net.is_host():
		NetPlayers.send_fx(NetCodec.Fx.FIREWORK, global_position + Vector2(0.0, -10.0), spark)
	var potion: int = Brew.potion_of(land)
	var left: int = 1
	if cook != null and cook.get("inv") != null:
		left = cook.inv.add(potion, 1)
	if left > 0:
		ItemEntity.drop(potion, left, global_position + Vector2(0.0, -8.0))
	if cook != null:
		cook.tell(String(potion_lines(potion)[0]), TONE_FOUND)
		cook.tell(Tr.pack("Это рецепт края %s из твоей книги рецептов.", [land_word(land)]), TONE_FOUND)
	queue_redraw()


## Слова котла о зелье края (этап К3, ADR-029 § 14–15) — у каждого зелья свои: «готово»; «рецепт
## найден» (Tr.pack, %s — дары); «рецепт этого края известен» (Tr.pack, %s — дары).
const DONE_MOUSE: String = "Готово: «Мышиное зелье»! Возьми в лапу и выпей — побегаешь мышкой."   # i18n: таблица
const DONE_FIRE: String = "Готово: «Огненное зелье»! Возьми в лапу и выпей — лава не будет жечься."   # i18n: таблица
const DONE_ICE: String = "Готово: «Ледяное зелье»! Возьми в лапу и выпей — под водой воздух не кончится."   # i18n: таблица
const DONE_MOUNTAIN: String = "Готово: «Горное зелье»! Возьми в лапу и выпей — почуешь руду сквозь камень."   # i18n: таблица
const DONE_MUSHROOM: String = "Готово: «Грибное зелье»! Возьми в лапу и выпей — поползёшь по стенам и потолку."   # i18n: таблица
const DONE_CITY: String = "Готово: «Городское зелье»! Возьми в лапу и выпей — поскачешь мячиком."   # i18n: таблица
const DONE_FOREST: String = "Готово: «Лесное зелье»! Возьми в лапу и выпей — полезешь белкой по ёлкам."   # i18n: таблица
const DONE_SAND: String = "Готово: «Песчаное зелье»! Возьми в лапу и выпей — поплывёшь сквозь песок."   # i18n: таблица
const FOUND_MOUSE: String = "Секретный рецепт края найден: %s! Вышло «Мышиное зелье» — выпей и побегай мышкой."   # i18n: таблица
const FOUND_FIRE: String = "Секретный рецепт края найден: %s! Вышло «Огненное зелье» — выпей и ныряй в лаву."   # i18n: таблица
const FOUND_ICE: String = "Секретный рецепт края найден: %s! Вышло «Ледяное зелье» — выпей и ныряй подо лёд."   # i18n: таблица
const FOUND_MOUNTAIN: String = "Секретный рецепт края найден: %s! Вышло «Горное зелье» — выпей и ищи руду."   # i18n: таблица
const FOUND_MUSHROOM: String = "Секретный рецепт края найден: %s! Вышло «Грибное зелье» — выпей и ползи по потолку."   # i18n: таблица
const FOUND_CITY: String = "Секретный рецепт края найден: %s! Вышло «Городское зелье» — выпей и скачи по крышам."   # i18n: таблица
const FOUND_FOREST: String = "Секретный рецепт края найден: %s! Вышло «Лесное зелье» — выпей и прыгай по ёлкам."   # i18n: таблица
const FOUND_SAND: String = "Секретный рецепт края найден: %s! Вышло «Песчаное зелье» — выпей и ищи кости в песчанике."   # i18n: таблица
const KNOWN_MOUSE: String = "Секретный рецепт этого края: %s. Клади дары по одному — котёл сварит «Мышиное зелье»."   # i18n: таблица
const KNOWN_FIRE: String = "Секретный рецепт этого края: %s. Клади дары по одному — котёл сварит «Огненное зелье»."   # i18n: таблица
const KNOWN_ICE: String = "Секретный рецепт этого края: %s. Клади дары по одному — котёл сварит «Ледяное зелье»."   # i18n: таблица
const KNOWN_MOUNTAIN: String = "Секретный рецепт этого края: %s. Клади дары по одному — котёл сварит «Горное зелье»."   # i18n: таблица
const KNOWN_MUSHROOM: String = "Секретный рецепт этого края: %s. Клади дары по одному — котёл сварит «Грибное зелье»."   # i18n: таблица
const KNOWN_CITY: String = "Секретный рецепт этого края: %s. Клади дары по одному — котёл сварит «Городское зелье»."   # i18n: таблица
const KNOWN_FOREST: String = "Секретный рецепт этого края: %s. Клади дары по одному — котёл сварит «Лесное зелье»."   # i18n: таблица
const KNOWN_SAND: String = "Секретный рецепт этого края: %s. Клади дары по одному — котёл сварит «Песчаное зелье»."   # i18n: таблица
const POTION_LINES: Dictionary = {
	IDs.I.MOUSE_POTION: [DONE_MOUSE, FOUND_MOUSE, KNOWN_MOUSE],
	IDs.I.FIRE_POTION: [DONE_FIRE, FOUND_FIRE, KNOWN_FIRE],
	IDs.I.ICE_POTION: [DONE_ICE, FOUND_ICE, KNOWN_ICE],
	IDs.I.MOUNTAIN_POTION: [DONE_MOUNTAIN, FOUND_MOUNTAIN, KNOWN_MOUNTAIN],
	IDs.I.MUSHROOM_POTION: [DONE_MUSHROOM, FOUND_MUSHROOM, KNOWN_MUSHROOM],
	IDs.I.CITY_POTION: [DONE_CITY, FOUND_CITY, KNOWN_CITY],
	IDs.I.FOREST_POTION: [DONE_FOREST, FOUND_FOREST, KNOWN_FOREST],
	IDs.I.SAND_POTION: [DONE_SAND, FOUND_SAND, KNOWN_SAND],
}


## Слова котла о зелье potion: [готово, рецепт найден, рецепт известен].
static func potion_lines(potion: int) -> Array:
	return POTION_LINES.get(potion, POTION_LINES[IDs.I.MOUSE_POTION])


## Строка о неудачной варке: сколько даров из трёх были верными. Ключ каталога: её слышит и
## герой клиента — переведёт сток (Player.tell).
static func miss_line(hits: int) -> String:
	match hits:
		0:
			return "Пуф! Вышла бурда: ни одного верного дара. Попробуй три других."   # i18n: таблица
		1:
			return "Пуф! Не то: из трёх даров верный один. Искорка над котлом — за него."   # i18n: таблица
	return "Пуф! Почти: из трёх даров верных два. Замени один — и получится."   # i18n: таблица


func _sound(id: String, db: float, pitch: float) -> void:
	Sfx.play_at(id, global_position, db, pitch)
	if Net.is_host():
		NetPlayers.send_sound(global_position, id, db, pitch)


## Сняли котёл — дары, что в нём лежали (и те, что варились), падают рядом.
func _on_destroyed() -> void:
	for id in pot:
		ItemEntity.drop(int(id), 1, global_position + Vector2(0.0, -4.0))
	pot = []
	brewing = false
	job = 0.0
	progress = 0.0


func has_time_animation() -> bool:
	return brewing or _puff > 0.0


# ------------------------------------------------------------------ РИСУНОК

func _draw() -> void:
	var icon: bool = has_meta("icon")
	var t: float = 0.0 if icon else _t
	# Ножки и огонь под дном: горит, пока котёл варит.
	draw_rect(Rect2(-6.0, 5.0, 3.0, 3.0), C_OUT)
	draw_rect(Rect2(3.0, 5.0, 3.0, 3.0), C_OUT)
	draw_rect(Rect2(-5.0, 6.0, 1.0, 2.0), C_LEG)
	draw_rect(Rect2(4.0, 6.0, 1.0, 2.0), C_LEG)
	if brewing and not icon:
		var lick: float = roundf(sin(t * 11.0))
		draw_rect(Rect2(-2.0, 6.0, 4.0, 2.0), C_FIRE)
		draw_rect(Rect2(-1.0, 5.0 - maxf(lick, 0.0), 2.0, 2.0), C_FIRE)
		draw_rect(Rect2(-1.0, 7.0, 2.0, 1.0), C_FIRE_HI)
	# Пузатый бок: шире посередине, с бликом слева и тенью справа.
	draw_rect(Rect2(-7.0, -2.0, 14.0, 7.0), C_OUT)
	draw_rect(Rect2(-6.0, 4.0, 12.0, 2.0), C_OUT)
	draw_rect(Rect2(-6.0, -1.0, 12.0, 5.0), C_POT)
	draw_rect(Rect2(-5.0, 4.0, 10.0, 1.0), C_POT_D)
	draw_rect(Rect2(-6.0, -1.0, 2.0, 4.0), C_POT_HI)
	draw_rect(Rect2(4.0, -1.0, 2.0, 5.0), C_POT_D)
	# Три заклёпки: сколько даров прошлой варки были верными; рецепт найден — горят все.
	var lit: int = maxi(last_hits, 0) if not brewing else 0
	if not icon and known():
		lit = Brew.PARTS
	for k in Brew.PARTS:
		draw_rect(Rect2(-3.0 + float(k) * 3.0 - 1.0, 1.0, 2.0, 2.0), C_STUD_ON if k < lit else C_STUD_OFF)
	# Ободок и варево в нём.
	draw_rect(Rect2(-8.0, -4.0, 16.0, 3.0), C_OUT)
	draw_rect(Rect2(-7.0, -3.0, 14.0, 1.0), C_POT_HI)
	draw_rect(Rect2(-6.0, -5.0, 12.0, 1.0), C_OUT)
	draw_rect(Rect2(-5.0, -5.0, 10.0, 1.0), C_BREW)
	draw_rect(Rect2(-4.0, -5.0, 3.0, 1.0), C_BREW_HI)
	# Дары в котле плавают сверху: по кубику цвета предмета.
	var shown: Array = [IDs.I.FLOWER, IDs.I.APPLE] if icon else pot
	for k in shown.size():
		var bob: float = 0.0 if icon else roundf(sin(t * 3.0 + float(k) * 2.1) * 0.6)
		var at: Vector2 = Vector2(-5.0 + float(k) * 4.0, -8.0 + bob)
		draw_rect(Rect2(at, Vector2(3.0, 3.0)), C_OUT)
		draw_rect(Rect2(at + Vector2(1.0, 0.0), Vector2(1.0, 1.0)), C_OUT)
		draw_rect(Rect2(at + Vector2(0.0, 1.0), Vector2(3.0, 2.0)), DB.item_color(int(shown[k])))
	# Пузыри: пока варит, всплывают и лопаются.
	if brewing and not icon and PixelCanvas.can_draw():
		for k in 3:
			var rise: float = fmod(t * 9.0 + float(k) * 4.0, 10.0)
			var drift: float = roundf(sin(t * 2.3 + float(k) * 1.9) * 1.5)
			draw_rect(Rect2(-4.0 + float(k) * 3.0 + drift, -9.0 - roundf(rise), 2.0, 2.0),
					Color(C_BREW_HI, 1.0 - rise / 10.0))
	# Облачко итога: серое — не то, сиреневое — зелье; над ним искорки — верные дары.
	if _puff > 0.0 and not icon and PixelCanvas.can_draw():
		var age: float = 1.0 - _puff / maxf(Balance.BREW_PUFF, 0.001)
		var tone: Color = C_MAGIC if _puff_hits >= Brew.PARTS else C_SMOKE
		var lift: float = roundf(age * 8.0)
		var fade: float = clampf(1.4 - age * 1.4, 0.0, 1.0)
		for blob in [Rect2(-6.0, -13.0, 5.0, 4.0), Rect2(-2.0, -15.0, 6.0, 5.0), Rect2(2.0, -12.0, 5.0, 4.0)]:
			draw_rect(Rect2((blob as Rect2).position + Vector2(0.0, -lift), (blob as Rect2).size), Color(tone, 0.85 * fade))
		for k in _puff_hits:
			var sx: float = -5.0 + float(k) * 5.0
			var sy: float = -19.0 - lift + roundf(sin(t * 8.0 + float(k)) * 1.0)
			# Тёмная подложка: искорку видно и на светлом небе, и на тёмной стене.
			draw_rect(Rect2(sx - 1.0, sy - 1.0, 3.0, 3.0), Color(C_OUT, 0.6 * fade))
			draw_rect(Rect2(sx, sy - 1.0, 1.0, 3.0), Color(C_STUD_ON, fade))
			draw_rect(Rect2(sx - 1.0, sy, 3.0, 1.0), Color(C_STUD_ON, fade))


# ------------------------------------------------------------------ СОХРАНЕНИЕ (#37)

func save_state() -> Dictionary:
	var d: Dictionary = super()
	if not pot.is_empty():
		d["pot"] = pot.duplicate()
	if brewing:
		d["brewing"] = true
		d["job"] = job
		if _cook_book != 0:
			d["cook_book"] = _cook_book   # книга того, кто варит (Т1): зелье края из неё выйдет и после загрузки
	if last_hits >= 0:
		d["last"] = last.duplicate()
		d["last_hits"] = last_hits
	if brews > 0:
		d["brews"] = brews
	return d


## Чужие предметы из файла не берём: только дары кладовой (любого края), не больше трёх разных.
func load_state(d: Dictionary) -> void:
	super(d)
	pot = _load_gifts(d.get("pot", []))
	last = _load_gifts(d.get("last", []))
	last_hits = clampi(int(d.get("last_hits", -1)), -1, Brew.PARTS) if not last.is_empty() else -1
	brewing = bool(d.get("brewing", false)) and pot.size() >= Brew.PARTS
	job = clampf(float(d.get("job", 0.0)), 0.0, Balance.BREW_TIME) if brewing else 0.0
	_cook_book = int(d.get("cook_book", 0)) & 0xFF if brewing else 0
	brews = maxi(0, int(d.get("brews", 0)))
	if not brewing:
		progress = 0.0
	queue_redraw()


static func _load_gifts(v) -> Array:
	var ok: Array = Brew.SPARE.duplicate()
	for row in Brew.COMMON + Brew.FRUITS:
		ok.append(int(row[1]))
	var out: Array = []
	if v is Array:
		for id in v:
			if ok.has(int(id)) and not out.has(int(id)) and out.size() < Brew.PARTS:
				out.append(int(id))
	return out


# ------------------------------------------------------------------ СЕТЬ (ADR-002)

## Номера даров в записи сети котла: сначала кладовая этого края — номера те же, что были до
## привезённых даров, — за ней остальные дары всех краёв (Brew.all_gifts; Т1). Всего даров меньше
## NET_NONE: полубайта хватает.
static func net_pool() -> Array:
	var pool: Array = larder()
	for id in Brew.all_gifts():
		if not pool.has(int(id)):
			pool.append(int(id))
	return pool


## Хвост после базы, четыре байта. Первый — флаги: бит 0 — варит, бит 1 — рецепт края найден,
## бит 2 — садовница подсказала, бит 3 — прошлая варка была, биты 4–5 — сколько в ней верных,
## биты 6–7 — сколько даров в котле. Дальше шесть полубайтов — номера даров (net_pool: своя
## кладовая, за ней привезённые; NET_NONE — пусто): три в котле и три прошлой варки.
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var flags: int = (1 if brewing else 0) | (2 if known() else 0) | (4 if hinted() else 0)
	if last_hits >= 0:
		flags |= 8 | (clampi(last_hits, 0, 3) << 4)
	flags |= clampi(pot.size(), 0, 3) << 6
	b.append(flags)
	var pool: Array = net_pool()
	var slots: Array = []
	for src in [pot, last]:
		for k in Brew.PARTS:
			var at: int = pool.find(int(src[k])) if k < (src as Array).size() else -1
			slots.append(at if at >= 0 and at < NET_NONE else NET_NONE)
	for k in 3:
		b.append(int(slots[k * 2]) | (int(slots[k * 2 + 1]) << 4))
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + NET_TAIL:
		return -1
	var flags: int = int(b[o])
	var pool: Array = net_pool()
	var slots: Array = []
	for k in 3:
		slots.append(int(b[o + 1 + k]) & 15)
		slots.append(int(b[o + 1 + k]) >> 4)
	var was_brewing: bool = brewing
	brewing = (flags & 1) != 0
	_net_known = (flags & 2) != 0
	_net_hinted = (flags & 4) != 0
	last_hits = ((flags >> 4) & 3) if (flags & 8) != 0 else -1
	pot = _net_gifts(slots.slice(0, 3), pool, (flags >> 6) & 3)
	last = _net_gifts(slots.slice(3, 6), pool, Brew.PARTS if last_hits >= 0 else 0)
	# Варка кончилась на глазах: облачко итога — как у хоста.
	if was_brewing and not brewing and last_hits >= 0:
		_puff = Balance.BREW_PUFF
		_puff_hits = last_hits
	queue_redraw()
	return o + NET_TAIL


static func _net_gifts(slots: Array, pool: Array, count: int) -> Array:
	var out: Array = []
	for k in mini(count, slots.size()):
		var at: int = int(slots[k])
		if at >= 0 and at < pool.size():
			out.append(int(pool[at]))
	return out
