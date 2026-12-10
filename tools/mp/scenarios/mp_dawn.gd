extends "res://tools/mp/scenarios/mp_coop_base.gd"
## mp_dawn: рассвет у клиента объявляется один раз и с номером смены хоста.
##
## Смену клиенту приносит пакет хоста (Game.net_apply_global). Свои часы клиента между
## пакетами идут сами и рассвет пересекают тоже — на долю секунды раньше или позже хоста.
## Раньше они шли со всем рассветом, и клиент слышал смену дважды: два раза один номер (свои
## часы первыми) или номер хоста и следом на единицу больше (первым пакет). Так было на
## живых серверах: в чате «Смена 2», следом «Смена 3», а на часах смена 2.
##
##  * два рассвета: перед первым часы клиента подведены вперёд, перед вторым — назад, оба
##    раза в пределах подстройки (Game.NET_CLOCK_SNAP): пакет хоста их не поправит;
##  * у клиента после каждого — одна строка «Смена N» с номером хоста, один сигнал
##    day_started, номер смены как у хоста; у хоста — тоже одна строка.

## На столько часы клиента подведены, доля цикла (0,29 с): меньше Game.NET_CLOCK_SNAP.
const LEAD: float = 0.0012
## За столько до рассвета хост ставит часы, доля цикла (3,8 с).
const BEFORE: float = 0.016
const ROUNDS: int = 2

## Клиент: сколько раз пришёл day_started.
var _dawns: int = 0


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var slot: String = Save.net_auto_slot(String(Net.session.get("session_name", "")))
	Game.day_number = 4
	for r in ROUNDS:
		Game.time_of_day = Balance.NIGHT_END - BEFORE
		var day0: int = Game.day_number
		await wait(1.3)   # пакет раз в секунду: часы и смена клиента уже как у хоста
		var before: int = notes.size()
		await barrier("arm%d" % r)
		var dawned: bool = await wait_until(func() -> bool: return Game.day_number == day0 + 1, 8.0)
		await wait(1.5)   # часы клиента, подведённые назад, рассвет тоже прошли
		var said: Array = notes.slice(before).filter(func(t) -> bool: return String(t).begins_with("Смена "))
		ok("хост: рассвет %d — смена %d, одна строка о ней" % [r + 1, day0 + 1], dawned
				and said == ["Смена %d. Тени стали хитрее." % (day0 + 1)], str(said))
		await barrier("dawn%d" % r)
	Save.remove(slot)
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	Game.day_started.connect(func(_d: int) -> void: _dawns += 1)
	for r in ROUNDS:
		await barrier("arm%d" % r)
		# Первый рассвет — свои часы впереди хоста, второй — позади.
		var lead: float = LEAD if r == 0 else -LEAD
		Game.time_of_day = fposmod(Game.time_of_day + lead, 1.0)
		var day0: int = Game.day_number
		var before: int = notes.size()
		var snaps0: int = Game.net_clock_snaps
		_dawns = 0
		await barrier("dawn%d" % r)
		var said: Array = notes.slice(before).filter(func(t) -> bool: return String(t).begins_with("Смена "))
		ok("c0: рассвет %d, свои часы %s хоста — одна строка «Смена %d», один сигнал, смена как у хоста"
				% [r + 1, "впереди" if lead > 0.0 else "позади", day0 + 1],
				said == ["Смена %d. Тени стали хитрее." % (day0 + 1)] and _dawns == 1 and Game.day_number == day0 + 1
				and Game.time_of_day >= Balance.NIGHT_END and Game.time_of_day < Balance.NIGHT_END + 0.05,
				"%s, сигналов %d, смена %d, поправок часов %d" % [str(said), _dawns, Game.day_number,
				Game.net_clock_snaps - snaps0])
	finish()
