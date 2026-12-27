extends ScenarioBase
## Хроника мира, этап К3в (docs/adr/0009-living-universe.md § 22): мир помнит, что в нём было.
##  * запись смены: гости без повторов, рекорд — один и лучший, рейсы и постройки не множатся,
##    чужой вид события не пишется; текст — заголовок «День 5 · в гостях: Кира, Тим» и
##    предложения по порядку: рейсы сюда, что сделал сосед, постройки, помощь, рекорды, налёты,
##    сигнал, рейсы отсюда; род имён нигде не нужен;
##  * история «Кто стучит?»: ответ на стук, сложенные письма Первой семёрки и имя рощи; чужое название
##    письма и невозможное имя не показываются;
##  * помощь соседу блоками: положил — записано, взял назад — меньше, взял больше, чем дал, —
##    записи нет, а вчерашняя помощь остаётся;
##  * смены сливаются в одну запись, если идут подряд и играли те же; сменились гости, пропуск
##    смены, слишком длинный отрезок или слишком много событий — новая запись; записей не
##    больше Chronicle.MAX, старые уходят;
##  * чужой список (сеть, файл) приводится в порядок: мусор пропущен, грубый ник заменён;
##  * название своей постройки соседа идёт в хронику только там, где в чате разрешён свой
##    текст, и только если его пускает фильтр имён;
##  * гость — тот, кто пробыл в мире полминуты; невидимый герой сервера — не гость;
##  * сосед починил и убрал — на рассвете это в записи смены; старое сохранение без хроники
##    не выливает в первую запись всё, что он сделал за жизнь мира;
##  * игрок положил в сундук соседа резину — имя в хронике; цветы ему не нужны — не помощь;
##    забрал положенное назад кнопкой «Забрать своё» — записи нет; блоки привезла постройка
##    (окно сундука ни у кого не открыто) — прибавка ничья;
##  * чего соседу не хватает и самому не добыть (резина), написано у таблички и в карточке мира —
##    предмет и число; клиенту это идёт в хвосте состояния таблички; камень он копает сам — его
##    в списке нет; принесли — список пуст;
##  * рекорды курорта, налёт и сигнал попадают в хронику сами;
##  * страница «Мир» журнала: карточка мира, записи новыми вверх, листание; E у таблички
##    соседа открывает её; на четырёх экранах вкладки, карточка и записи в окне и врозь;
##  * сохранение помнит хронику; файл сервера получает строку за смену, в которую что-то было.

const FILE: String = "res://worlds/keeper_glade.json"
const SLOT: String = "chronicle_test"
const LOG_FILE: String = "user://chronicle_test.txt"
const WAIT: float = 25.0
const SCREENS: Array = [[Vector2(1280, 720), false, "монитор 16:9"], [Vector2(1280, 960), false, "монитор 4:3"],
		[Vector2(1600, 720), true, "телефон лёжа"], [Vector2(1280, 2844), true, "экран стоя"]]

var _seed0: int = 0
var _post: KeeperPost = null
var _nick0: String = ""
var journal: JournalPanel = null


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	_nick0 = String(player.nick)
	journal = UI.journal
	var plain_hash: int = hash(World.tiles)
	var day0: int = Game.day_number
	_record()
	_story()
	_gifts()
	_merging()
	_cleaning()
	_names()
	_guests()
	var src: String = FileAccess.get_file_as_string(FILE)
	ok("файл мира с соседом применён", WorldPack.apply_text(src) == "" and WorldPack.has_keeper())
	_make()
	await wait(0.4)
	_post = World.keeper_post()
	if _post == null:
		ok("табличка соседа стоит", false)
	else:
		player.nick = "Кира"
		await _work()
		await _help()
		await _asks()
		_hooks()
		await _page()
		await _screens()
		await _saving()
		_file()
	player.nick = _nick0
	Chronicle.file_path = ""
	Chronicle.guests_offline = false
	WorldPack.clear()
	_make()
	Game.day_number = day0
	ok("файл мира снят — обычный мир, хроника пуста", not WorldPack.active() and hash(World.tiles) == plain_hash
			and Chronicle.list.is_empty())
	clear_input()
	finish()


func _make() -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.biome = WorldPack.biome() if WorldPack.active() else Biomes.MEADOW
	World.generate(pack_seed(_seed0))
	Game.reset_run()
	Threat.reset()
	Game.tasks_total = World.terminals.size()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO


## Последняя запись хроники ({} — записей нет).
func _last() -> Dictionary:
	return Chronicle.list[Chronicle.list.size() - 1] if not Chronicle.list.is_empty() else {}


## Событие вида kind в записи rec ([] — нет такого).
func _event(rec: Dictionary, kind: String, s1: String = "") -> Array:
	for e in rec.get("ev", []):
		if String(e[0]) == kind and (s1 == "" or String(e[1]) == s1):
			return e
	return []


## Закрыть смену: наступил рассвет следующей.
func _dawn() -> void:
	Game.day_number += 1
	Chronicle.on_day(Game.day_number)


# ------------------------------------------------------------------ ЗАПИСЬ И ТЕКСТ

func _record() -> void:
	Chronicle.reset()
	Game.day_number = 5
	ok("новый мир — хроника пуста, ведёт её тот, кто считает мир", Chronicle.list.is_empty() and Chronicle.recording())
	for nick in ["Кира", "Кира", "Тим", ""]:
		Chronicle.guest(nick)
	Chronicle.note("jump", "Кира", "", 24)
	Chronicle.note("jump", "Тим", "", 31)
	Chronicle.note("jump", "Кира", "", 28)
	Chronicle.note("in", "Тим", "Космосклон")
	Chronicle.note("in", "Тим", "Космосклон")
	Chronicle.note("own")
	Chronicle.note("own")
	Chronicle.note("own", "Маяк")
	Chronicle.note("own", "Маяк")
	Chronicle.note("lib", "Большой батут")
	Chronicle.note("lib", "Большой батут")
	Chronicle.note("raid")
	Chronicle.note("raid")
	Chronicle.note("hit")
	Chronicle.note("signal", "", "", 2)
	Chronicle.note("out", "Кира", "Заводной двор")
	Chronicle.note("бред", "что-то")
	Chronicle.note("gift", "Кира", "", 99)
	var rec: Dictionary = _last()
	ok("запись смены: гости без повторов и пустых; рекорд — один, лучший; рейсы и постройки не множатся; чужой вид не пишется",
			Chronicle.list.size() == 1 and int(rec["a"]) == 5 and int(rec["b"]) == 5 and rec["who"] == ["Кира", "Тим"]
			and (rec["ev"] as Array).size() == 9 and _event(rec, "jump") == ["jump", "Тим", "", 31]
			and int(_event(rec, "in")[3]) == 2 and int(_event(rec, "own")[3]) == 2 and _event(rec, "own", "Маяк").size() == 4
			and int(_event(rec, "raid")[3]) == 2 and int(_event(rec, "hit")[3]) == 1 and _event(rec, "gift").is_empty(),
			str(rec))
	ok("заголовок записи: у соседа — «в гостях», в мире без соседа — «играли»",
			Chronicle.head(rec, true) == "День 5 · в гостях: Кира, Тим" and Chronicle.head(rec, false) == "День 5 · играли: Кира, Тим",
			Chronicle.head(rec, true))
	var want: String = "Рейс из мира «Космосклон»: Тим. Новая постройка: «Большой батут». Придумано и построено: «Маяк» и ещё 2. " \
			+ "Рекорд прыжка: 31 м — Тим. Отбито налётов теней: 2. Налётов с поломками: 1. К звёздам ушёл сигнал №2. " \
			+ "Рейс в мир «Заводной двор»: Кира."
	ok("текст записи — предложениями по порядку: рейсы сюда, постройки, рекорды, налёты, сигнал, рейсы отсюда",
			Chronicle.body(rec, "Попрыгун") == want, Chronicle.body(rec, "Попрыгун"))
	ok("у кого свой текст в чате выключен, названий придуманных построек не видит — только счёт",
			Chronicle.body(rec, "Попрыгун", false).contains("Придумано и построено своих построек: 3.")
			and not Chronicle.body(rec, "Попрыгун", false).contains("Маяк"))
	var plain: Dictionary = {"a": 3, "b": 9, "who": [], "n": {"fix": 12, "tidy": 3, "dig": 5, "chop": 1, "fuel": 2}, "ev": []}
	ok("что сделал сосед — одной фразой без рода: «поставлено», «убрано», «выкопано», «срублено», «подкинуто»",
			Chronicle.head(plain, true) == "Дни 3–9" and Chronicle.body(plain, "Попрыгун")
			== "Попрыгун — поставлено блоков: 12, убрано лишних: 3, выкопано в шахте: 5, срублено деревьев: 1, подкинуто угля: 2."
			and Chronicle.line(plain, "Попрыгун").begins_with("Дни 3–9. Попрыгун — ")
			and Chronicle.line({"a": 4, "b": 4, "who": ["Кира"], "n": {}, "ev": []}, "") == "День 4 · играли: Кира.",
			Chronicle.body(plain, "Попрыгун"))
	var many: Array = []
	for i in 9:
		many.append("Кот%d" % i)
	ok("имён через запятую — не больше шести, остальные числом", Chronicle.names(many, Chronicle.WHO_SHOWN)
			== "Кот0, Кот1, Кот2, Кот3, Кот4, Кот5 и ещё 3")
	# За смену — не больше EV_DAY_MAX событий: лишнее не пишется.
	Chronicle.note("lib", "Беседка")
	Chronicle.note("lib", "Качели")
	ok("событий за смену — не больше десяти: одиннадцатое не пишется", (rec["ev"] as Array).size() == Chronicle.EV_DAY_MAX
			and _event(rec, "lib", "Беседка").size() == 4 and _event(rec, "lib", "Качели").is_empty())


## История «Отзовись!» (ADR-039) — тоже то, что было в этом мире.
func _story() -> void:
	Chronicle.reset()
	Game.day_number = 6
	Chronicle.note("knock", "Кира")
	Chronicle.note("grove", "", "", Beams.B * 10 + 2)
	for title in SevenLetters.TITLES:
		Chronicle.note("letter", "", title)
	Chronicle.note("seed", "Кира")
	var told: PackedStringArray = Chronicle.sentences(_last())
	ok("мир помнит, как ответили на стук, как назвали рощу и кто летал в новый мир", told.size() == 3 + SevenLetters.TITLES.size()
			and told[0] == "На стук снизу ответили — Кира" and told[1] == "За озером выросла роща «Ми-ми»"
			and told[-1] == "В новом мире посажено семечко — Кира", str(told))
	ok("названия всех семи писем доходят до записи целыми", SevenLetters.TITLES.all(func(title: String) -> bool:
		return told.has("Сложено: «%s»" % title)), str(told))
	var strange: Dictionary = {"a": 1, "b": 1, "ev": [["knock", "", "", 1], ["letter", "", "Письмо ниоткуда", 1],
			["grove", "", "", 99], ["grove", "", "", 0], ["seed", "", "", 1]]}
	ok("ника нет — фраза без него; чужое название письма и невозможное имя не показываются",
			Chronicle.body(strange) == "На стук снизу ответили. В новом мире посажено семечко.", Chronicle.body(strange))


func _gifts() -> void:
	Chronicle.reset()
	Game.day_number = 6
	var a: int = Chronicle.gift("Кира", 5)
	var b: int = Chronicle.gift("Кира", -2)
	var rec: Dictionary = _last()
	ok("помощь соседу: положил пять, забрал два — записано три", a == 5 and b == -2 and _event(rec, "gift") == ["gift", "Кира", "", 3])
	var c: int = Chronicle.gift("Кира", -10)
	var d: int = Chronicle.gift("Тим", -4)
	ok("забрал больше, чем положил, — записи нет; кто только брал — не записан", c == -3 and d == 0
			and _event(rec, "gift").is_empty())
	Chronicle.gift("Кира", 12)
	Chronicle.gift("Тим", 3)
	ok("помощь двоих — одной фразой", Chronicle.body(rec, "Попрыгун") == "Помощь соседу блоками: Кира — 12, Тим — 3.",
			Chronicle.body(rec, "Попрыгун"))
	_dawn()
	var e: int = Chronicle.gift("Кира", -5)
	ok("вчерашняя помощь остаётся в хронике: сегодня из неё не вычесть", e == 0 and Chronicle.list.size() == 1
			and int(_event(Chronicle.list[0], "gift", "Кира")[3]) == 12)


# ------------------------------------------------------------------ СЛИЯНИЕ СМЕН

func _merging() -> void:
	Chronicle.reset()
	Game.day_number = 10
	Chronicle.guest("Кира")
	Chronicle.note("jump", "Кира", "", 20)
	_dawn()
	Chronicle.guest("Кира")
	Chronicle.note("jump", "Кира", "", 25)
	_dawn()
	ok("две смены подряд с теми же гостями — одна запись; рекорд в ней один, лучший", Chronicle.list.size() == 1
			and Chronicle.head(_last(), true) == "Дни 10–11 · в гостях: Кира" and _event(_last(), "jump") == ["jump", "Кира", "", 25]
			and (_last()["ev"] as Array).size() == 1, str(Chronicle.list))
	Chronicle.guest("Кира")
	Chronicle.guest("Тим")
	_dawn()
	ok("пришёл ещё один гость — новая запись", Chronicle.list.size() == 2 and Chronicle.head(_last(), true)
			== "День 12 · в гостях: Кира, Тим")
	_dawn()
	ok("смена, в которую ничего не было, записи не даёт", Chronicle.list.size() == 2 and Game.day_number == 14)
	Chronicle.guest("Тим")
	Chronicle.guest("Кира")
	_dawn()
	ok("те же гости после пропуска смены — отдельная запись; порядок имён не важен", Chronicle.list.size() == 3
			and int(_last()["a"]) == 14 and int(_last()["b"]) == 14)
	Chronicle.guest("Кира")
	Chronicle.guest("Тим")
	_dawn()
	ok("а следующая смена с ними же — в ту же запись", Chronicle.list.size() == 3 and int(_last()["a"]) == 14
			and int(_last()["b"]) == 15)
	# Отрезок не длиннее SPAN_MAX смен.
	Chronicle.reset()
	Game.day_number = 20
	for i in Chronicle.SPAN_MAX + 3:
		Chronicle.guest("Кира")
		_dawn()
	ok("запись не длиннее двенадцати смен: дальше — новая", Chronicle.list.size() == 2
			and int(Chronicle.list[0]["a"]) == 20 and int(Chronicle.list[0]["b"]) == 20 + Chronicle.SPAN_MAX - 1
			and int(Chronicle.list[1]["a"]) == 20 + Chronicle.SPAN_MAX, str(Chronicle.list))
	# Событий в слитой записи — не больше EV_MAX.
	Chronicle.reset()
	Game.day_number = 30
	for nm in ["А", "Б", "В", "Г"]:
		Chronicle.note("lib", "Постройка %s" % nm)
	_dawn()
	for nm in ["Д", "Е", "Ж"]:
		Chronicle.note("lib", "Постройка %s" % nm)
	_dawn()
	Chronicle.note("lib", "Постройка З")
	_dawn()
	ok("много событий — смены не сливаются: четыре и три врозь, три и одно — вместе", Chronicle.list.size() == 2
			and (Chronicle.list[0]["ev"] as Array).size() == 4 and (Chronicle.list[1]["ev"] as Array).size() == 4
			and int(Chronicle.list[1]["a"]) == 31 and int(Chronicle.list[1]["b"]) == 32, str(Chronicle.list))
	# Память мира — MAX записей.
	Chronicle.reset()
	Game.day_number = 100
	for i in Chronicle.MAX + 6:
		Chronicle.guest("Кот%d" % i)
		_dawn()
	ok("записей в памяти мира — не больше сорока: старые уходят", Chronicle.list.size() == Chronicle.MAX
			and int(Chronicle.list[0]["a"]) == 106 and int(_last()["a"]) == 100 + Chronicle.MAX + 5,
			"%d, первая %s" % [Chronicle.list.size(), str(Chronicle.list[0])])


# ------------------------------------------------------------------ ЧУЖОЙ СПИСОК

func _cleaning() -> void:
	var long_nick: String = "ОченьДлинныйНикКотикаКоторыйНеВлезет"
	var dirty: Array = ["мусор", 5, {"a": "x"}, {"a": [1], "b": 2},
			{"a": 7, "b": 3, "who": ["Кира", "Кира", 12, long_nick, "сука"],
			"n": {"fix": -5, "tidy": 3, "бред": 9, "dig": "много"},
			"ev": [["jump", "Кира", "", 31], ["бред", "", "", 1], ["own"], "x", ["in", "Тим\nВася", "Космосклон", 1.0],
			["gift", "Кира", "", [1]]]}]
	var out: Array = Chronicle.clean(dirty)
	var rec: Dictionary = out[0] if out.size() == 1 else {}
	var who: Array = rec.get("who", [])
	ok("чужой список: мусор пропущен, смены по порядку, ники без повторов и не длиннее шестнадцати знаков",
			out.size() == 1 and int(rec.get("a", 0)) == 7 and int(rec.get("b", 0)) == 7 and who.size() == 3
			and who[0] == "Кира" and String(who[1]) == long_nick.substr(0, Chronicle.NICK_MAX), str(out))
	ok("грубое слово на месте ника заменено кошачьим звуком", who.size() == 3 and who[2] != "сука"
			and ChatFilter.MASKS.has(String(who[2])), str(who))
	ok("счёт соседа — только известные ключи и числа больше нуля; события — только известных видов, из четырёх полей",
			rec.get("n", {}) == {"tidy": 3} and (rec.get("ev", []) as Array).size() == 3
			and rec["ev"][0] == ["jump", "Кира", "", 31] and rec["ev"][1] == ["in", "Тим Вася", "Космосклон", 1]
			and rec["ev"][2] == ["gift", "Кира", "", 0], str(rec))
	var big: Array = []
	for i in Chronicle.MAX + 9:
		big.append({"a": i + 1, "b": i + 1, "who": [], "n": {}, "ev": []})
	ok("длинный список режется до сорока последних записей", Chronicle.clean(big).size() == Chronicle.MAX
			and int(Chronicle.clean(big)[0]["a"]) == 10 and Chronicle.clean("не список").is_empty())
	# Сохранение и снимок входа: туда и обратно — тот же список.
	Chronicle.reset()
	Game.day_number = 3
	Chronicle.guest("Кира")
	Chronicle.note("speed", "Кира", "", 54)
	var saved: Dictionary = Chronicle.to_save()
	var rev0: int = Chronicle.rev
	Chronicle.reset()
	Chronicle.from_save(saved)
	ok("запись хроники в сохранение и обратно — тот же список; номер правки растёт", Chronicle.list.size() == 1
			and Chronicle.head(_last(), false) == "День 3 · играли: Кира" and Chronicle.body(_last()) == "Рекорд скорости: 54 км/ч — Кира."
			and Chronicle.rev > rev0)
	Chronicle.from_net(var_to_bytes(saved["list"]))
	var from_bytes: bool = Chronicle.list.is_empty()
	var frame: PackedByteArray = NetWorld.pack_chronicle(saved["list"])
	var back = NetWorld.unpack_chronicle(frame)
	Chronicle.from_net(back)
	ok("кадр сети: список записей, сжатый; не список — пусто", from_bytes and back == saved["list"]
			and Chronicle.list.size() == 1 and _event(_last(), "speed") == ["speed", "Кира", "", 54],
			"кадр %d Б" % frame.size())
	var cut: PackedByteArray = frame.slice(0, frame.size() - 3)
	var huge: PackedByteArray = frame.duplicate()
	huge.encode_u32(0, NetWorld.CHRONICLE_MAX_BYTES + 1)
	ok("кривой кадр не разбирается: обрезанный, пустой, с длиной больше предела, не список внутри",
			NetWorld.unpack_chronicle(cut) == null and NetWorld.unpack_chronicle(PackedByteArray()) == null
			and NetWorld.unpack_chronicle(huge) == null and NetWorld.unpack_chronicle(NetWorld.pack_chronicle([]).slice(0, 4)) == null
			and NetWorld.unpack_chronicle(_frame_of("не список")) == null)


## Кадр хроники с произвольным содержимым (как собрал бы его чужой хост).
func _frame_of(v) -> PackedByteArray:
	var raw: PackedByteArray = var_to_bytes(v)
	var out: PackedByteArray = PackedByteArray()
	out.resize(4)
	out.encode_u32(0, raw.size())
	out.append_array(raw.compress(FileAccess.COMPRESSION_ZSTD))
	return out


# ------------------------------------------------------------------ НАЗВАНИЕ СВОЕЙ ПОСТРОЙКИ

func _names() -> void:
	var text: int = ChatRules.Mode.TEXT
	ok("название придуманной постройки идёт в хронику там, где в чате разрешён свой текст",
			KeeperPost.shown_name("Маяк", text) == "Маяк" and KeeperPost.shown_name("  Светящийся   тоннель ", text) == "Светящийся тоннель"
			and KeeperPost.shown_name("Башня-2", text) == "Башня-2")
	ok("только готовые фразы, чат выключен или игра не в сети — постройка в хронике без названия",
			KeeperPost.shown_name("Маяк", ChatRules.Mode.PHRASES) == "" and KeeperPost.shown_name("Маяк", ChatRules.Mode.OFF) == ""
			and KeeperPost.shown_name("Маяк") == "")
	var refused: Array = []
	for nm in ["", "М", "Маяк!!!", "www.site.ru", "Звони 89161234567", "сука", "Дом <b>", "12345"]:
		if KeeperPost.shown_name(String(nm), text) == "":
			refused.append(nm)
	ok("знаки, ссылки, телефоны, грубые слова и голые числа в название не проходят", refused.size() == 8, str(refused))


# ------------------------------------------------------------------ ГОСТИ

func _guests() -> void:
	Chronicle.reset()
	Game.day_number = 40
	var players0: Array = Game.players.duplicate()
	Game.players.clear()
	Game.players.append(player)
	player.nick = "Кира"
	for i in 10:
		Chronicle.tick(Chronicle.TICK)
	ok("в одиночной игре гостей нет: свой герой в хронику гостем не пишется", Chronicle.list.is_empty())
	# Дальше — как в сетевой игре: гостей считаем и без сети.
	Chronicle.reset()
	Chronicle.guests_offline = true
	Chronicle.tick(Chronicle.TICK)
	var early: bool = Chronicle.list.is_empty()
	var ticks: int = 1
	while Chronicle.list.is_empty() and ticks < 20:
		Chronicle.tick(Chronicle.TICK)
		ticks += 1
	ok("гость — тот, кто пробыл в мире полминуты: заглянувший на пять секунд в хронику не попадает", early
			and ticks == 1 + int(Chronicle.GUEST_AFTER / Chronicle.TICK) and _last().get("who", []) == ["Кира"], "сверок %d" % ticks)
	_dawn()
	ok("кто встречает рассвет в мире — гость новой смены", Chronicle.list.size() == 2 and int(_last()["a"]) == 41
			and _last()["who"] == ["Кира"] and Game.day_number == 41, str(Chronicle.list))
	_dawn()
	ok("ещё рассвет: смены 40–41 слились в одну запись, новая смена — своя", Chronicle.list.size() == 2
			and int(Chronicle.list[0]["a"]) == 40 and int(Chronicle.list[0]["b"]) == 41 and int(_last()["a"]) == 42,
			str(Chronicle.list))
	Chronicle.reset()
	player.server_ghost = true
	for i in 10:
		Chronicle.tick(Chronicle.TICK)
	player.server_ghost = false
	ok("невидимый герой выделенного сервера — не гость", Chronicle.list.is_empty())
	Chronicle.guests_offline = false
	Game.players.clear()
	Game.players.append_array(players0)
	player.nick = _nick0


# ------------------------------------------------------------------ СОСЕД: РАБОТА

func _rect(i: int) -> Rect2i:
	return World.pack_structures[i]["rect"]


func _calm() -> bool:
	return _post.state == KeeperPost.St.HOME and KeeperRules.faults(_post.blueprint(), _post.cell, 1).is_empty()


func _work() -> void:
	ok("мир с соседом: хроника пуста, смена первая", Chronicle.list.is_empty() and Game.day_number == 1
			and Chronicle.base.is_empty())
	var log_cell: Vector2i = _rect(0).position + Vector2i(0, 3)
	var mid: Vector2i = _rect(0).position + Vector2i(4, 3)
	World.set_tile(log_cell.x, log_cell.y, IDs.T.AIR)
	var fixed: bool = await wait_until(func() -> bool: return World.get_tile_v(log_cell) == IDs.T.LOG, WAIT)
	await wait_until(_calm, WAIT)
	World.set_tile(mid.x, mid.y, IDs.T.STONE)
	var tidied: bool = await wait_until(func() -> bool: return World.get_tile_v(mid) == IDs.T.AIR, WAIT)
	await wait_until(_calm, WAIT)
	ok("сосед починил бревно и убрал чужой камень; до рассвета в хронике об этом ничего", fixed and tidied
			and _post.fixed == 1 and _post.tidied == 1 and Chronicle.list.is_empty())
	_dawn()
	var rec: Dictionary = _last()
	ok("рассвет: что он сделал за смену — в её записи", Chronicle.list.size() == 1 and int(rec["a"]) == 1
			and rec["n"] == {"fix": 1, "tidy": 1} and Chronicle.body(rec, "Попрыгун") == "Попрыгун — поставлено блоков: 1, убрано лишних: 1."
			and Chronicle.base.get("fix", 0) == 1, str(rec))
	World.set_tile(log_cell.x, log_cell.y, IDs.T.AIR)
	await wait_until(func() -> bool: return World.get_tile_v(log_cell) == IDs.T.LOG, WAIT)
	await wait_until(_calm, WAIT)
	_dawn()
	ok("ещё смена с работой — та же запись, счёт сложен", Chronicle.list.size() == 1 and int(_last()["b"]) == 2
			and _last()["n"] == {"fix": 2, "tidy": 1}, str(Chronicle.list))
	_dawn()
	ok("смена без работы — записи нет: счёт идёт разницей с прошлым рассветом", Chronicle.list.size() == 1
			and Game.day_number == 4 and int(Chronicle.base.get("fix", 0)) == 2)


# ------------------------------------------------------------------ СОСЕД: ПОМОЩЬ ИГРОКОВ

## Сколько записано помощи игроку nick в этой смене.
func _gift_of(nick: String) -> int:
	var rec: Dictionary = _last()
	if rec.is_empty() or int(rec["b"]) != Game.day_number:
		return 0
	var e: Array = _event(rec, "gift", nick)
	return int(e[3]) if not e.is_empty() else 0


func _help() -> void:
	var box: Chest = _post.chest()
	var need: Dictionary = _post.wanted()
	ok("что соседу пригодится — блоки его построек: резина, брёвна, стекло; цветы — нет", need.has(IDs.I.RUBBER)
			and need.has(IDs.I.LOG) and need.has(IDs.I.GLASS) and not need.has(IDs.I.FLOWER), str(need.keys()))
	player.inv.add(IDs.I.RUBBER, 9)
	player.inv.add(IDs.I.FLOWER, 4)
	await wait(1.2)
	UI.open_chest(box)
	var rubber0: int = chest_count(box, IDs.I.RUBBER)
	UI.panel.quick_move_inv(slot_of(IDs.I.RUBBER))
	var noted: bool = await wait_until(func() -> bool: return _gift_of("Кира") == 9, 4.0)
	ok("игрок положил в сундук соседа девять резины — имя и число в хронике этой смены", noted
			and chest_count(box, IDs.I.RUBBER) == rubber0 + 9
			and Chronicle.body(_last(), "Попрыгун") == "Помощь соседу блоками: Кира — 9.", Chronicle.body(_last(), "Попрыгун"))
	UI.panel.quick_move_inv(slot_of(IDs.I.FLOWER))
	await wait(1.2)
	ok("цветы соседу не нужны: положил — не помощь", chest_count(box, IDs.I.FLOWER) == 4 and _gift_of("Кира") == 9)
	# Сундук соседа закрыт (сценарий keeper_chest): взять из него можно только своё — кнопкой
	# «Забрать своё». Забрал назад — это уже не помощь; запас соседа при этом цел.
	var rubber_mine: int = player.inv.count_of(IDs.I.RUBBER)
	var back: int = UI.panel.take_all()
	var none: bool = await wait_until(func() -> bool: return _gift_of("Кира") == 0, 4.0)
	ok("«Забрать своё» вернуло резину и цветы: записи о помощи нет, запас соседа цел", back == 13 and none
			and chest_count(box, IDs.I.RUBBER) == rubber0 and chest_count(box, IDs.I.FLOWER) == 0
			and player.inv.count_of(IDs.I.RUBBER) == rubber_mine + 9,
			"вернулось %d, резины в сундуке %d, было %d" % [back, chest_count(box, IDs.I.RUBBER), rubber0])
	# Шесть из девяти — снова в сундук (три на время убраны из рюкзака: окно кладёт стопку целиком).
	player.inv.remove_id(IDs.I.RUBBER, 3)
	UI.panel.quick_move_inv(slot_of(IDs.I.RUBBER))
	player.inv.add(IDs.I.RUBBER, 3)
	var again: bool = await wait_until(func() -> bool: return _gift_of("Кира") == 6, 4.0)
	ok("положил снова шесть — записано шесть", again and chest_count(box, IDs.I.RUBBER) == rubber0 + 6,
			"записано %d" % _gift_of("Кира"))
	UI.panel.close()
	await wait(0.2)
	box.receive_item(IDs.I.RUBBER, 5)
	await wait(1.2)
	ok("сундук ни у кого не открыт (блок привёз заводной котик или работник) — прибавка ничья", _gift_of("Кира") == 6
			and chest_count(box, IDs.I.RUBBER) == rubber0 + 11, "резины %d, было %d" % [chest_count(box, IDs.I.RUBBER), rubber0])
	# Свои дела соседа с сундуком — не помощь: взял бревно на починку, принёс находку.
	UI.open_chest(box)
	var log_cell: Vector2i = _rect(0).position + Vector2i(0, 3)
	World.set_tile(log_cell.x, log_cell.y, IDs.T.AIR)
	await wait_until(func() -> bool: return World.get_tile_v(log_cell) == IDs.T.LOG, WAIT)
	await wait_until(_calm, WAIT)
	await wait(1.2)
	ok("сосед сам взял бревно из открытого игроком сундука — помощь игрока не изменилась", _gift_of("Кира") == 6
			and _post.fixed == 3)
	UI.panel.close()


# ------------------------------------------------------------------ СОСЕД: ЧЕГО ОН ЖДЁТ

## Вынуть из сундука весь предмет id (мимо окна сундука: это не игрок берёт).
func _take_out(box: Chest, id: int) -> void:
	for s in box.slots:
		if not s.is_empty() and s.id == id:
			s.take(s.count)


func _card_line(part: String) -> Array:
	for s in journal.world_card():
		if String(s[0]).contains(part):
			return s
	return []


func _asks() -> void:
	var box: Chest = _post.chest()
	var rubber: String = DB.item_name(IDs.I.RUBBER)
	ok("всё в порядке — сосед ничего не ждёт: подсказка у таблички зовёт читать хронику", _post.asks.is_empty()
			and _post.asks_text() == "" and _post.logic_hint() == "Попрыгун. [E] — хроника мира. Блоки — в сундук рядом"
			and _card_line("Соседу не хватает").is_empty() and not _card_line("Помочь соседу").is_empty())
	# Резину ему самому не добыть: без неё он ждёт игроков — и говорит, чего и сколько принести.
	_take_out(box, IDs.I.RUBBER)
	var pad: Vector2i = _rect(1).position
	World.set_tile(pad.x + 2, pad.y + 1, IDs.T.AIR)
	World.set_tile(pad.x + 3, pad.y + 1, IDs.T.AIR)
	var waits: bool = await wait_until(func() -> bool: return _post.state == KeeperPost.St.WAIT and not _post.asks.is_empty(), 8.0)
	ok("резины в сундуке нет, а самому её не добыть: ждёт два блока — это написано у таблички и в карточке мира", waits
			and _post.asks == [[IDs.I.RUBBER, 2]] and _post.asks_text() == "%s ×2" % rubber
			and _post.logic_hint() == "Попрыгун ждёт: %s ×2 — в сундук рядом" % rubber
			and _card_line("Соседу не хватает") == ["Соседу не хватает: %s ×2" % rubber, "ask"]
			and _card_line("Помочь соседу").is_empty() and not _card_line("Положи это в сундук").is_empty()
			and _post.now_line() == "ждёт блоки: нужных в сундуке нет", "%s | %s" % [str(_post.asks), _post.logic_hint()])
	var frame: PackedByteArray = _post.net_state()
	var asks0: Array = _post.asks.duplicate(true)
	_post.asks = []
	var read: int = _post.apply_net_state(frame)
	ok("клиенту то же идёт в хвосте состояния таблички: предмет и число", read == frame.size() and _post.asks == asks0
			and KeeperPost.NET_TAIL == 22, "хвост %d, прочитано %d из %d" % [KeeperPost.NET_TAIL, read, frame.size()])
	# Камень он добудет сам — его в списке нет.
	var stone: Vector2i = _rect(0).position + Vector2i(4, 5)
	_take_out(box, IDs.I.STONE)
	World.set_tile(stone.x, stone.y, IDs.T.AIR)
	var digs: bool = await wait_until(func() -> bool: return _post.job == KeeperPost.Job.DIG and _post.state != KeeperPost.St.HOME, 8.0)
	ok("камня тоже нет, но камень он накопает сам: в списке по-прежнему только резина", digs and _post.asks == [[IDs.I.RUBBER, 2]],
			str(_post.asks))
	var laid: bool = await wait_until(func() -> bool: return World.get_tile_v(stone) == IDs.T.STONE, 40.0)
	await wait_until(func() -> bool: return _post.state == KeeperPost.St.WAIT, WAIT)
	# Игрок приносит резину: сосед чинит, список пуст, имя — в хронике.
	var gift0: int = _gift_of("Кира")
	player.inv.add(IDs.I.RUBBER, 5)
	var brought: int = player.inv.count_of(IDs.I.RUBBER)
	UI.open_chest(box)
	UI.panel.quick_move_inv(slot_of(IDs.I.RUBBER))
	var fixed: bool = await wait_until(func() -> bool:
		return World.get_tile(pad.x + 2, pad.y + 1) == IDs.T.RUBBER and World.get_tile(pad.x + 3, pad.y + 1) == IDs.T.RUBBER, WAIT)
	await wait_until(_calm, WAIT)
	await wait(2.5)
	UI.panel.close()
	ok("игрок принёс резину — сосед починил батут и больше ничего не ждёт; помощь записана", laid and fixed
			and _post.asks.is_empty() and _card_line("Соседу не хватает").is_empty() and brought >= 5
			and _gift_of("Кира") == gift0 + brought and chest_count(box, IDs.I.RUBBER) == brought - 2,
			"ждёт %s, помощь %d, резины %d" % [str(_post.asks), _gift_of("Кира"), chest_count(box, IDs.I.RUBBER)])


# ------------------------------------------------------------------ СОБЫТИЯ МИРА

func _hooks() -> void:
	var rec: Dictionary = _last()
	World.cableway.rec_jump = [0.0, ""]
	World.cableway.rec_speed = [0, ""]
	World.cableway.note_jump(player, 31.4, false)
	World.cableway.note_jump(player, 40.0, true)
	World.cableway.note_speed(player, 54)
	ok("рекорды курорта — в хронике: прыжок и скорость с ником; разбился — не рекорд",
			_event(rec, "jump") == ["jump", "Кира", "", 31] and _event(rec, "speed") == ["speed", "Кира", "", 54], str(rec["ev"]))
	Game.raid_damage = ""
	Threat._raid_finish(true)
	Game.raid_damage = "device"
	Threat._raid_finish(true)
	Game.raid_damage = ""
	Threat._raid_finish(false)
	Threat._raid_clear()
	ok("налёт теней — в хронике: отбит (или не дошёл) и налёт с поломками считаются врозь",
			int(_event(rec, "raid")[3]) == 2 and int(_event(rec, "hit")[3]) == 1, str(rec["ev"]))
	Game._signal_finish()
	ok("сигнал ушёл к звёздам — в хронике, с номером", _event(rec, "signal") == ["signal", "", "", 1]
			and Chronicle.body(rec, "Попрыгун").contains("К звёздам ушёл сигнал №1."), Chronicle.body(rec, "Попрыгун"))
	Game.signal_sent = false
	Game.signal_sends = 0


# ------------------------------------------------------------------ СТРАНИЦА «МИР»

## Фразы записи страницы, как они стоят строками.
func _rows(rec: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for row in rec.get("rows", []):
		out.append(String(row[0]))
	return out


## Страница уже показывает новую постройку и новое занятие соседа.
func _page_fresh() -> bool:
	journal.world_placed()   # раскладка — как перед рисунком: без окна кадр не рисуется
	return _rows(journal._world_recs[0]).has("Новая постройка: «Качели»") \
			and String(journal._world_card[2][0]).contains("чинит и строит")


func _page() -> void:
	journal.open()
	journal._click(journal.tab_rect(JournalPanel.PAGE_WORLD).get_center())
	var card: Array = journal.world_card()
	var texts: PackedStringArray = PackedStringArray()
	for s in card:
		texts.append(String(s[0]))
	ok("вкладка «Мир» открывает страницу; карточка мира: название, смена, сосед и чем он занят, подсказка про помощь",
			journal.page == JournalPanel.PAGE_WORLD and texts[0] == "МИР «ПОЛЯНА ПОПРЫГУНА»" and texts[1] == "День %d" % Game.day_number
			and texts[2] == "Сосед: Попрыгун — следит за порядком" and texts[texts.size() - 1].contains("сундук у таблички")
			and journal.header_stats() == "день %d" % Game.day_number, str(texts))
	var placed: Array = journal.world_placed()
	var top: Dictionary = journal._world_recs[0] if not journal._world_recs.is_empty() else {}
	var rows: PackedStringArray = _rows(top)
	ok("записи хроники — новыми вверх: сегодняшняя смена первая, под ней — прошлые; каждая фраза записи — своей строкой",
			journal._world_recs.size() == Chronicle.list.size() and placed.size() == Chronicle.list.size()
			and String(top.get("head", "")) == "День %d" % Game.day_number and rows.size() == 6
			and rows[0] == "Помощь соседу блоками: Кира — %d" % _gift_of("Кира") and rows[1] == "Рекорд прыжка: 31 м — Кира"
			and rows[5] == "К звёздам ушёл сигнал №1" and String(journal._world_recs[1]["head"]) == "Дни 1–2"
			and _rows(journal._world_recs[1]) == PackedStringArray(["Попрыгун — поставлено блоков: 2, убрано лишних: 1"]), str(top))
	# Страница сама видит правку хроники и новое занятие соседа.
	Chronicle.note("lib", "Качели")
	var c: Vector2i = _rect(1).position + Vector2i(2, 1)
	World.set_tile(c.x, c.y, IDs.T.AIR)
	var seen: bool = await wait_until(_page_fresh, 8.0)
	ok("открытая страница сама замечает новую запись и новое занятие соседа", seen, str(journal._world_card))
	await wait_until(func() -> bool: return World.get_tile_v(c) == IDs.T.RUBBER, WAIT)
	await wait_until(_calm, WAIT)
	key_event(KEY_J)
	await wait(0.2)
	ok("J закрыл журнал", not journal.visible)
	# E у таблички соседа — журнал на странице «Мир».
	journal.show_page(JournalPanel.PAGE_DIARY)
	player.global_position = World.cell_to_world(_post.cell) + Vector2(-12.0, -3.0)
	player.vel = Vector2.ZERO
	select_empty_slot()
	aim(_post.global_position)
	await wait(0.4)
	var tg: Dictionary = player.interact_target()
	hold(KEY_E)
	await wait(0.3)
	release(KEY_E)
	ok("E у таблички соседа открывает журнал на странице «Мир»; подсказка у таблички говорит о хронике",
			tg.get("node") == _post and journal.visible and journal.page == JournalPanel.PAGE_WORLD
			and _post.logic_hint() == "Попрыгун. [E] — хроника мира. Блоки — в сундук рядом",
			"цель E: %s, страница %s" % [str(tg.get("kind", "")), journal.page])
	journal.close()
	await wait(0.2)


func _screens() -> void:
	# Длинная хроника: сорок записей с разными гостями — на телефоне её придётся листать.
	var keep: Dictionary = Chronicle.to_save()
	Chronicle.reset()
	Game.day_number = 200
	for i in Chronicle.MAX:
		Chronicle.guest("Котик%d" % (i % 7))
		Chronicle.guest("Гость%d" % (i % 3))
		if i % 2 == 0:
			Chronicle.note("jump", "Котик%d" % (i % 7), "", 20 + i)
			Chronicle.note("in", "Гость%d" % (i % 3), "Космосклон")
			Chronicle.note("own", "Светящийся тоннель")
		# В каждой записи — ещё и работа соседа: счёт с нуля даёт её на каждом рассвете.
		Chronicle.base = {}
		_dawn()
	var touch0: bool = UI.touch_on
	var fails: Array = []
	var scrolled: int = 0
	var font: Font = ThemeDB.fallback_font
	for screen in SCREENS:
		UI.touch_on = bool(screen[1])
		UI.force_canvas = screen[0]
		journal.open()
		journal.show_page(JournalPanel.PAGE_WORLD)
		journal._lay_key = []
		var label: String = String(screen[2])
		var win: Rect2 = Rect2(journal._panel_pos(), journal._panel_size()).grow(0.5)
		var k: float = journal.scale.x * UI.ui_scale
		if not UI.window_room().grow(1.5).encloses(Rect2(journal._panel_pos() * k, journal._panel_size() * k)):
			fails.append("%s: окно за краем места" % label)
		# Шапка: четыре вкладки, тетрадь и «✕» — в окне, врозь, подпись вкладки влезает.
		var head: Array = [["схемы", journal._schemes_rect()], ["закрыть", journal._close_rect()]]
		for p_page in JournalPanel.PAGES:
			var t: Rect2 = journal.tab_rect(p_page)
			head.append([String(JournalPanel.PAGE_TABS[p_page]), t])
			if font.get_string_size(String(JournalPanel.PAGE_TABS[p_page]), HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["small"]).x > t.size.x - 6.0:
				fails.append("%s: подпись вкладки «%s» шире вкладки" % [label, String(JournalPanel.PAGE_TABS[p_page])])
			if bool(screen[1]) and t.size.y < 40.0:
				fails.append("%s: вкладка ниже 40 px под пальцем" % label)
		for i in head.size():
			if not win.encloses(head[i][1]):
				fails.append("%s: «%s» за краем окна" % [label, head[i][0]])
			for j in range(i + 1, head.size()):
				if (head[i][1] as Rect2).intersects(head[j][1]):
					fails.append("%s: «%s» и «%s» налезают" % [label, head[i][0], head[j][0]])
		# Карточка мира и записи: в окне, под шапкой, врозь; карточка видна целиком.
		var card: Rect2 = journal._block("card")
		var area: Rect2 = journal._block("log")
		if not win.encloses(card) or not win.encloses(area) or card.intersects(area) \
				or card.position.y < (head[2][1] as Rect2).end.y or area.size.x < 300.0 or area.size.y < 120.0:
			fails.append("%s: карточка %s и записи %s" % [label, str(card), str(area)])
		var card_w: float = card.size.x - (0.0 if journal._tall else 20.0)
		var need_h: float = journal._world_card_h(card_w) + (0.0 if journal._tall else 8.0)
		if need_h > card.size.y + 1.0:
			fails.append("%s: карточка мира не влезла: нужно %.0f, есть %.0f" % [label, need_h, card.size.y])
		# Записи: каждая на своём месте, не налезают, все долистываются.
		var seen: Dictionary = {}
		for s in range(0, journal.world_max_scroll() + 1):
			journal.world_scroll = s
			var placed: Array = journal.world_placed()
			for a in placed.size():
				seen[int(placed[a]["i"])] = true
				var ra: Rect2 = placed[a]["rect"]
				if not area.grow(0.5).encloses(ra):
					fails.append("%s: запись %d за краем места записей" % [label, int(placed[a]["i"])])
				for b in range(a + 1, placed.size()):
					if ra.intersects(placed[b]["rect"]):
						fails.append("%s: записи %d и %d налезают" % [label, int(placed[a]["i"]), int(placed[b]["i"])])
		if seen.size() != journal._world_recs.size():
			fails.append("%s: долистать можно %d записей из %d" % [label, seen.size(), journal._world_recs.size()])
		if journal.world_max_scroll() > 0:
			scrolled += 1
			journal.world_scroll = 0
			journal._scroll_at(area.get_center(), journal.world_max_scroll() + 5)
			var last: Array = journal.world_placed()
			if journal.world_scroll != journal.world_max_scroll() or last.is_empty() \
					or int(last[last.size() - 1]["i"]) != journal._world_recs.size() - 1:
				fails.append("%s: прокрутка не доходит до последней записи" % label)
	UI.force_canvas = Vector2.ZERO
	UI.touch_on = touch0
	journal.open()
	journal.show_page(JournalPanel.PAGE_WORLD)
	await wait(0.1)
	ok("четыре экрана: четыре вкладки, карточка мира и записи в окне и врозь; карточка видна целиком, записи долистываются",
			fails.is_empty(), "; ".join(PackedStringArray(fails.slice(0, 5))))
	ok("сорок записей листаются на каждом экране", scrolled == SCREENS.size(), "листается на %d из %d" % [scrolled, SCREENS.size()])
	journal.show_page(JournalPanel.PAGE_DIARY)
	journal.close()
	Chronicle.from_save(keep)
	Game.day_number = 4


# ------------------------------------------------------------------ СОХРАНЕНИЕ И ФАЙЛ СЕРВЕРА

func _saving() -> void:
	var list0: Array = Chronicle.list.duplicate(true)
	var base0: Dictionary = Chronicle.base.duplicate()
	var fixed0: int = _post.fixed
	ok("сохранение записано", Save.save_game(SLOT))
	Chronicle.reset()
	ok("загрузка вернула мир", Save.load_game(SLOT))
	await wait(0.3)
	_post = World.keeper_post()
	ok("сохранение помнит хронику: те же записи и счёт соседа на прошлом рассвете", Chronicle.list == list0
			and Chronicle.base == base0 and not list0.is_empty() and _post != null and _post.fixed == fixed0, str(Chronicle.list))
	# Сохранение старше хроники: раздела chronicle в нём нет.
	var d: Dictionary = Save.gather()
	(d["game"] as Dictionary).erase("chronicle")
	ok("старое сохранение (без хроники) применено", Save.apply(d))
	await wait(0.3)
	_post = World.keeper_post()
	ok("в старом сохранении хроники нет: записи пусты, а счёт соседа взят нынешний", Chronicle.list.is_empty()
			and _post != null and int(Chronicle.base.get("fix", -1)) == _post.fixed and _post.fixed == fixed0, str(Chronicle.base))
	_dawn()
	ok("поэтому первый рассвет не выливает в хронику всё, что он сделал за жизнь мира", Chronicle.list.is_empty())
	Save.remove(SLOT)


func _file() -> void:
	var path: String = LOG_FILE
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	Chronicle.file_path = path
	_dawn()
	ok("смена, в которую ничего не было, строки в файл сервера не даёт", not FileAccess.file_exists(path))
	Chronicle.guest("Кира")
	Chronicle.note("jump", "Кира", "", 33)
	var day: int = Game.day_number
	_dawn()
	Chronicle.guest("Кира")
	Chronicle.note("lib", "Качели")
	_dawn()
	var text: String = FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
	var lines: PackedStringArray = text.strip_edges().split("\n")
	ok("файл сервера: строка на каждую смену, в которую что-то было, — даже когда в игре смены слились в одну запись",
			lines.size() == 2 and lines[0] == "День %d · в гостях: Кира. Рекорд прыжка: 33 м — Кира." % day
			and lines[1] == "День %d · в гостях: Кира. Новая постройка: «Качели»." % (day + 1)
			and Chronicle.list.size() == 1 and int(_last()["a"]) == day and int(_last()["b"]) == day + 1, text)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	Chronicle.file_path = ""
