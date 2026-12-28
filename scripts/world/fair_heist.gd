extends RefCounted
## Ночная вылазка игрока (docs/adr/0034-neighbor-rivalry.md, #1516): ответ лазутчику соседа (FairSpy).
## Во вражде со Снежком или Ириской копилка соседа ночью стоит под мигающим красным лучом
## (FairYards.build_lock). Замок погас — E снимает рыбку с крючка; нажал HEIST_NEED раза, по разу на
## каждую тёмную паузу, — рыбки твои. Нажал при красном — «Мяу!»: вылазка сорвана, а игрок
## откупается рыбкой из своей копилки.
##
## Сосед учится (поле книги двора wise): удалась — на замке крючком больше и рыбкой больше, попался —
## крючком меньше. Поэтому вылазка сама держится на той сложности, которая по лапам игроку.
##
## Одна вылазка за ночь. Рыбки только переходят от двора к двору и берутся сверх зарплат, очки
## ярмарки не меняются. Кто не враждует с соседом, видит обычную чужую копилку.
##
## Снять рыбку может и заводной котик (toy): команда «возьми» у копилки соседа — то же нажатие, а
## «жди» — пауза между ними. Котик железный и рыбкой не откупается: спугнул замок — можно поправить
## ленту и пустить его снова, HEIST_TOY_TRIES раза за ночь.
##
## Сколько раз котик спугнул замок этой ночью, помнит книга двора (toy_reds: [день, раз]): перезапуск
## игры новых попыток не даёт.
##
## Живёт у NeighborFair. Нажатия считает хост; клиент сам видит замок (FishPail.locked) и знает из
## своей таблицы, открыта ли вылазка (open_for).

const Spy = preload("res://scripts/world/fair_spy.gd")
const Marks = preload("res://scripts/world/fair_marks.gd")

const LOOK_EVERY: float = 1.0

## Чем кончилось «возьми» заводного котика (toy).
enum Toy { NOT_NOW, RED, HOOK, WON }

## uid игрока → вылазка: rival, n (снято), t (секунд с прошлого нажатия), fresh (замок с тех пор горел),
## toy (снимает заводной котик).
var runs: Dictionary = {}
## Номер соседа → сколько секунд подряд горит его замок; замок погас — записи нет.
var _red: Dictionary = {}
var _look_t: float = 0.0


func tick(delta: float) -> void:
	if not Net.is_authority():
		return
	for rival in [Game.fair.ANGLER, Game.fair.MERCHANT]:
		var bank: FishPail = Spy.rival_bank(rival)
		if bank != null and bank.locked:
			_red[rival] = float(_red.get(rival, 0.0)) + delta
		else:
			_red.erase(rival)
	for uid in runs.keys():
		var run: Dictionary = runs[uid]
		run["t"] += delta
		if _is_red(run["rival"]):
			run["fresh"] = true
		var hero: Node2D = Spy._hero(uid)
		var bank: FishPail = Spy.rival_bank(run["rival"])
		if hero == null or hero.dead or bank == null or run["t"] > Balance.HEIST_IDLE or not open_for(hero, bank.cell) \
				or hero.global_position.distance_to(bank.global_position) > _leash(run) * World.TILE:
			runs.erase(uid)
	_look_t -= delta
	if _look_t > 0.0:
		return
	_look_t = LOOK_EVERY
	var hour: float = Spy.night_hour()
	if hour < Balance.HEIST_CALL_FROM or hour > Balance.HEIST_CALL_TILL:
		return
	for uid in Game.fair._members:
		_call(uid)


static func _leash(run: Dictionary) -> float:
	return Balance.HEIST_TOY_REACH if run.get("toy", false) else Balance.HEIST_LEASH


## Замок горит по-настоящему. Первые доли секунды не в счёт: E клиента доходит до хоста с задержкой,
## и нажатие в темноте не должно обернуться тревогой.
func _is_red(rival: int) -> bool:
	return float(_red.get(rival, 0.0)) >= Balance.HEIST_GRACE


## Книга двора героя: у хоста — из ярмарки, у клиента — его личная таблица.
static func _book(hero) -> Dictionary:
	if Net.is_client():
		return Game.fair._remote
	return Game.fair._yards.get(Game.fair._members.get(WormPets.uid_of(hero), 0), {})


## Может ли герой сейчас снять рыбку с этой копилки: ночь вражды с её хозяином, замок стоит и
## вылазки этой ночью ещё не было. Одинаково у хоста и у клиента.
static func open_for(hero, cell: Vector2i) -> bool:
	if not Game.is_night() or not Game.fair.available() or WorldPack.night_danger() <= 0.0:
		return false
	var rival: int = 0
	for id in Game.fair.sites.lots:
		if Game.fair.sites.lots[id] == cell:
			rival = id
	if rival == 0:
		return false
	var y: Dictionary = _book(hero)
	return int(y.get("phase", 0)) == Game.fair.Phase.PLAY and int(y.get("target", 0)) == rival \
			and int(y.get("heist_day", 0)) != Game.day_number and Game.fair.sites.has_lock(rival)


## Сколько крючков на замке и сколько рыбок за вылазку — для двора y. Видит и клиент (журнал).
static func hooks(y: Dictionary) -> int:
	return Balance.HEIST_NEED + int(y.get("wise", 0))


static func prize(y: Dictionary) -> int:
	return Balance.HEIST_FISH + int(y.get("wise", 0))


## Раз за вражду, в начале ночи: где копилка соседа и как с ней быть. Мирным не говорим ничего.
func _call(uid: int) -> void:
	var y: Dictionary = Spy._feud(uid)
	if y.is_empty() or y.get("heist_told", false):
		return
	var bank: FishPail = Spy.rival_bank(y["target"])
	var hero: Node2D = Spy._hero(uid)
	if bank == null or hero == null or hero.dead or not open_for(hero, bank.cell) or Game.fair._raid_surplus([bank]) <= 0:
		return
	y["heist_told"] = true
	Game.fair._dirty = true
	var steps: int = bank.cell.x - World.world_to_cell(hero.global_position).x
	var line: String = "Ночная вылазка! Копилка соседа · %s · шагов вправо: %d. Снимай рыбок, пока красный замок погас."   # i18n: таблица
	if steps < 0:
		line = "Ночная вылазка! Копилка соседа · %s · шагов влево: %d. Снимай рыбок, пока красный замок погас."   # i18n: таблица
	Game.fair._notify(y["id"], Tr.pack(line, [Game.fair._rival_name(y["target"]), absi(steps)]))


## E у копилки соседа (Player.ET_HEIST), считает хост.
func press(hero, bank: FishPail) -> void:
	if not Net.is_authority() or not is_instance_valid(bank) or hero.dead or not open_for(hero, bank.cell):
		return
	var y: Dictionary = _book(hero)
	var uid: int = WormPets.uid_of(hero)
	var rival: int = y["target"]
	if _is_red(rival):
		_alarm(hero, uid, y)
		return
	if Game.fair._raid_surplus([bank]) <= 0:
		hero.tell(Tr.pack("В копилке соседа только зарплаты · %s. Загляни позже.", [Game.fair._rival_name(rival)]), Game.fair.NOTE_COLOR)
		return
	var run: Dictionary = _run_of(uid, rival, false)
	# Одна тёмная пауза — одно нажатие. Огонёк погас совсем — хватит и времени.
	if not run["fresh"] and run["t"] < Balance.HEIST_GAP:
		hero.tell(Tr.word("Тише! Подожди, пока замок загорится и снова погаснет."), Game.fair.NOTE_COLOR)
		return
	_hook(hero, uid, y, bank, run)


## Вылазка игрока uid; своими лапами и заводным котиком счёт разный — сменил, начинай заново.
func _run_of(uid: int, rival: int, toy_run: bool) -> Dictionary:
	var run: Dictionary = runs.get(uid, {})
	if run.is_empty() or bool(run["toy"]) != toy_run:
		run = {"rival": rival, "n": 0, "t": 0.0, "fresh": true, "toy": toy_run}
		runs[uid] = run
	return run


## Рыбка снята с крючка; крючки кончились — вылазка удалась (true).
func _hook(hero, uid: int, y: Dictionary, bank: FishPail, run: Dictionary) -> bool:
	run["n"] += 1
	run["t"] = 0.0
	run["fresh"] = false
	if int(run["n"]) < hooks(y):
		Sfx.play_at("pickup", bank.global_position, -10.0, 1.0 + 0.2 * float(run["n"]))
		if run["toy"]:
			hero.tell(Tr.pack("Заводной котик снял рыбку с крючка: %d из %d.", [run["n"], hooks(y)]), Game.fair.NOTE_COLOR)
		else:
			hero.tell(Tr.pack("Есть! %d из %d. Замок загорится — замри и жди темноты.", [run["n"], hooks(y)]), Game.fair.NOTE_COLOR)
		return false
	var rival: int = y["target"]
	var n: int = mini(prize(y), mini(bank.fish, Game.fair._raid_surplus([bank])))
	if not bank.take(n):
		return false
	Game.give_fish(hero, n, "", 0, "back")
	hero._sfx_here("fanfare", -12.0, 1.3)
	hero.reactions.cheer()
	Game.fair._notify(y["id"], Tr.pack("Вылазка удалась! Из копилки соседа · %s — тебе %s.", [Game.fair._rival_name(rival), FishPail.fishes_word(n)]))
	if run["toy"]:
		Marks.give(y, Marks.TOY)
	var wise: int = int(y.get("wise", 0))
	if wise >= Balance.HEIST_WISE:
		Marks.give(y, Marks.PAWS)
	else:
		y["wise"] = wise + 1
		Game.fair._notify(y["id"], Tr.pack("Сосед поумнел: теперь на замке крючков — %d, зато и рыбок — %d.", [hooks(y), prize(y)]))
	_close(uid, y, 0)
	return true


# ------------------------------------------------------------------ ЗАВОДНОЙ КОТИК

## Чья это вылазка: ближний к копилке герой, у которого она сейчас открыта; null — ничья.
static func _boss(bank: FishPail) -> Node2D:
	var best: Node2D = null
	var near: float = Balance.HEIST_TOY_REACH * World.TILE
	for hero in Game.players:
		if not is_instance_valid(hero) or hero.dead or hero.server_ghost:
			continue
		var far: float = hero.global_position.distance_to(bank.global_position)
		if far <= near and open_for(hero, bank.cell):
			best = hero
			near = far
	return best


## «Возьми» заводного котика у копилки соседа. Тревоги считаем игроку: третья за ночь — сосед
## проснулся, но рыбкой за железного котика не платят.
func toy(bank: FishPail) -> int:
	var hero: Node2D = _boss(bank) if Net.is_authority() else null
	if hero == null:
		return Toy.NOT_NOW
	var y: Dictionary = _book(hero)
	var uid: int = WormPets.uid_of(hero)
	var rival: int = y["target"]
	if _is_red(rival):
		runs.erase(uid)
		var reds: Array = y.get("toy_reds", [0, 0])
		var n: int = (int(reds[1]) if int(reds[0]) == Game.day_number else 0) + 1
		y["toy_reds"] = [Game.day_number, n]
		Game.fair._dirty = true
		if n < Balance.HEIST_TOY_TRIES:
			hero.tell(Tr.pack("Замок горел! Поправь ленту и пусти котика снова · попыток: %d.", [Balance.HEIST_TOY_TRIES - n]), Game.fair.NOTE_COLOR)
			return Toy.RED
		Game.fair._notify(y["id"], Tr.pack("Заводной котик разбудил соседа · %s. Приходи следующей ночью.", [Game.fair._rival_name(rival)]))
		y["wise"] = maxi(0, int(y.get("wise", 0)) - 1)
		_close(uid, y, 1)
		return Toy.RED
	if Game.fair._raid_surplus([bank]) <= 0:
		hero.tell(Tr.pack("В копилке соседа только зарплаты · %s. Загляни позже.", [Game.fair._rival_name(rival)]), Game.fair.NOTE_COLOR)
		return Toy.NOT_NOW
	var run: Dictionary = _run_of(uid, rival, true)
	# Второе «возьми» в ту же тёмную паузу — вхолостую: лента идёт дальше.
	if not run["fresh"] and run["t"] < Balance.HEIST_GAP:
		return Toy.HOOK
	return Toy.WON if _hook(hero, uid, y, bank, run) else Toy.HOOK


## Нажал при красном: сосед проснулся. Откуп — рыбка из своей копилки сверх зарплат, нет её — даром.
func _alarm(hero, uid: int, y: Dictionary) -> void:
	hero._sfx_here("cat_meow", -4.0, 0.7)
	var rival: int = y["target"]
	var paid: int = 0
	var banks: Array = Game.fair._raid_pails(uid)
	if Game.fair._raid_surplus(banks) > 0:
		banks.sort_custom(func(a, b) -> bool: return a.fish > b.fish)
		var home: FishPail = Spy.rival_bank(rival)
		if home != null and home.room() > 0 and banks[0].take(Balance.HEIST_FINE):
			paid = home.put(Balance.HEIST_FINE)
			Farm.note(uid, "lost", paid)
	var name: String = Game.fair._rival_name(rival)
	Game.fair._notify(y["id"], Tr.pack("Мяу! Замок горел, и тебя заметили · %s. Из твоей копилки ушло: %s.", [name, FishPail.fishes_word(paid)])
			if paid > 0 else Tr.pack("Мяу! Замок горел, и тебя заметили · %s. Приходи следующей ночью.", [name]))
	y["wise"] = maxi(0, int(y.get("wise", 0)) - 1)
	_close(uid, y, 1)


## Вылазка этой ночи кончилась: 0 — удалась, 1 — попался.
func _close(uid: int, y: Dictionary, what: int) -> void:
	runs.erase(uid)
	var sum: Array = y.get("heists", [0, 0]).duplicate()
	sum[what] = mini(int(sum[what]) + 1, 9999)
	y["heists"] = sum
	y["heist_day"] = Game.day_number
	Game.fair._dirty = true
	Game.fair.publish()
