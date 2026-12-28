class_name NetLapse
extends RefCounted
## Заброшенная ферма (docs/adr/0018-farmilka-calls.md, § 3.3 и § 3.5, этап С2; docs/come-back.md,
## «Заброшенная ферма»).
##
## Мир на выделенном сервере помнит, когда каждого хозяина видели в нём последний раз (seen —
## в сохранении мира, рядом с героями). На этом стоят два правила:
##
##   * На сундук хозяин вешает замок со значками (LockSigns; решение владельца 25.12.2026, #984): кто
##     угадал три значка, тот и пользуется, пока хозяин их не сменит. Без замка сундук открыт всем. Ящики
##     червя и заказа, как и раньше, — только хозяина (Ф1, эпик #1516): положить в них можно, взять и
##     перенастроить — нет.
##   * Хозяина не было дольше Balance.FARM_LAPSE_DAYS дней — его хозяйство становится общим
##     (sweep): сундуки, ящики, копилки, рабочие места, норы, прилавок, площадка почты, прокат и
##     цветы света — ничьи. Работники уходят, червь возвращается к диким. Забрать, разобрать и
##     построить на этом месте своё может любой; об этом пишет хроника мира, а сосед мира
##     получает ничью ферму в своей просьбе к голове (spots, KeeperHead.ask).
##   * До этого чужую постройку не снять — ни при хозяине, ни без него (dismantle_barred; Ф5,
##     #984). Строить рядом можно: охраняется сама постройка, а не место вокруг неё.
##
## Герой и рюкзак ушедшего остаются: вернётся — прочтёт в карточке «С возвращением!», что
## хозяйство стало общим (take_note, NetAway.rows).
##
## Срок — настоящие дни, и идёт он, только пока в мир можно войти: спящий на паузе мир включён,
## а время, пока сервер был выключен, не считается (beat, skip_downtime).
##
## Хозяин сам выбирает, с кем делит хозяйство (friends; Ф2, #984): друг берёт из его сундуков и
## ящиков и настраивает их, снимает его постройки, постройки друга берут из его сундуков, а его
## хозяйство и без него кладёт в сундуки друга. Всё это — одна проверка may_take.
##
## Одиночной игры и своей игры по сети это не касается: там хозяева — друзья за одним столом,
## и мир без хоста не идёт. Считает только выделенный сервер (active).

## Секунд в настоящих сутках.
const DAY_SEC: int = 86400
## Хозяев в реестре, не больше: запись мира не должна расти без конца (старые уходят первыми —
## только те, у кого в мире ничего не осталось).
const SEEN_MAX: int = 512
## Клеток ничьих построек в памяти мира (для соседа), не больше.
const CELLS_MAX: int = 512
## Ничьи постройки ближе этого друг к другу, клеток, — одна ферма в списке соседа.
const SPOT_GAP: int = 24
## Ферм в списке соседа и видов построек в строке об одной ферме.
const SPOTS_MAX: int = 4
const SPOT_KINDS: int = 4
## Раз в столько секунд сервер отмечает на диске, что он жив (beat). После перезапуска мир
## знает, сколько сервер стоял, и это время хозяевам в срок не идёт (skip_downtime):
## выключенный на лето сервер никого не выселяет.
const ALIVE_EVERY: int = 300
## Простой короче этого — не простой: перезапуск при обновлении, промежуток между отметками.
const DOWN_MIN: int = 3600
## Цвет строки в ленте о хозяйстве, которое стало общим.
const NOTE_COLOR: Color = Color(0.8, 0.92, 1.0)

## uid хозяина → когда его видели в мире последний раз (секунды Unix).
static var seen: Dictionary = {}
## Чьё хозяйство стало общим, пока его не было: uid → {"at": когда стало, "seen": когда его
## видели, "n": сколько построек}. Хозяин вернулся и прочёл — запись стирается.
static var freed: Dictionary = {}
## Клетки построек, ставших ничьими: клетка → true. По ним сосед узнаёт, где ничья ферма.
## Постройку забрали или поставили свою — клетка из памяти уходит (spots).
static var cells: Dictionary = {}
## Срок, дней: дольше хозяина нет — хозяйство общее. Сервер меняет его флагом --farm-lapse=ДНЕЙ
## (docs/server.md); 0 — никогда: замок на сундуках ушедшего остаётся, общим ничего не становится.
static var days: int = Balance.FARM_LAPSE_DAYS
const FLAG: String = "--farm-lapse="
const DAYS_MAX: int = 3650
## Сценарии: считать и без выделенного сервера.
static var forced: bool = false
## Друзья хозяйства (Ф2, #984; решение владельца 19.12.2026: «Хозяин явно выбирает, с кем делит
## хозяйство»): uid хозяина → [uid друга, …], не больше FRIENDS_MAX. Делят направленно: друг берёт
## из сундуков хозяина и настраивает его ящики, постройки друга берут из его сундуков, а хозяйство
## хозяина и без него кладёт в сундуки друга. Постройки хозяина друг снимает, как он сам (Ф5,
## dismantle_barred, спрашивает ту же may_take). Пишется в запись мира рядом со сроками.
static var friends: Dictionary = {}
## Друзей хозяйства у одного хозяина — не больше: братья, класс, двор.
const FRIENDS_MAX: int = 8
## Клиент: что хост сказал о друзьях хозяйства этого игрока (Msg.FRIENDS). net_friends_on — хост
## считает хозяйства (выделенный сервер): на странице «Котики в игре» есть кнопки. net_mine — с кем
## игрок делит своё хозяйство: [[метка, ник], …]; net_me — чьи хозяйства открыты ему: метка → true.
static var net_friends_on: bool = false
static var net_mine: Array = []
static var net_me: Dictionary = {}
## Хост: что и когда каждому игроку отправлено о друзьях (peer → [байты, мс]).
static var _friends_sent: Dictionary = {}
## Раз в столько секунд список друзей уходит игроку снова, даже если не менялся.
const FRIENDS_RESEND: float = 10.0
## Файл отметки «сервер жив» ("" — отметку не ведём). Ставит main.gd выделенному серверу.
static var alive_file: String = ""
static var _alive_at: int = 0


## Новый мир: память пуста.
static func reset() -> void:
	seen = {}
	freed = {}
	cells = {}
	friends = {}
	_told = {}
	_friends_sent = {}
	_marked = {}
	_tried = {}


## Считает ли этот процесс сроки хозяев: выделенный сервер (сценарий — forced).
static func active() -> bool:
	return forced or (Net.is_host() and Net.dedicated)


## Срок, секунд: дольше хозяина нет — хозяйство общее (0 — срока нет).
static func term() -> int:
	return days * DAY_SEC


## Идёт ли срок вообще: сервер с --farm-lapse=0 ничьё хозяйство общим не делает.
static func lapses() -> bool:
	return days > 0


## Срок из флагов сервера: --farm-lapse=ДНЕЙ (0 — никогда). Флага нет или в нём не число —
## срок по умолчанию.
static func days_from(args: PackedStringArray) -> int:
	for a in args:
		if a.begins_with(FLAG) and a.substr(FLAG.length()).strip_edges().is_valid_int():
			return clampi(int(a.substr(FLAG.length()).strip_edges()), 0, DAYS_MAX)
	return Balance.FARM_LAPSE_DAYS


## Строка для журнала сервера: какой срок у этого мира.
static func rule_text() -> String:
	if not lapses():
		return "хозяйство ушедшего остаётся его навсегда"   # i18n: нет — журнал сервера
	return "хозяйство становится общим через %d дн. без хозяина" % days   # i18n: нет — журнал сервера


## Хозяина uid видели в мире сейчас: вошёл, вышел или мир записали при нём.
static func touch(uid: int) -> void:
	if uid > 0:
		seen[uid] = Away.now()


## Герой хозяина uid, если он сейчас в мире (null — его нет).
static func hero_of(uid: int) -> Node:
	if uid <= 0:
		return null
	for h in Game.players:
		if h != null and is_instance_valid(h) and not bool(h.get("server_ghost")) and WormPets.uid_of(h) == uid:
			return h
	return null


## В мире ли сейчас хозяин uid. Счёт на бумаге (AwayFarm) идёт за время, когда мир спал без
## игроков: в нём не было никого — и того, кто своим входом этот мир разбудил.
static func online(uid: int) -> bool:
	return not Game.on_paper and hero_of(uid) != null


## Сколько полных дней хозяина uid нет в мире (0 — он тут или о нём ничего не известно).
static func days_away(uid: int) -> int:
	if uid <= 0 or not seen.has(uid) or online(uid):
		return 0
	return maxi(0, int((Away.now() - int(seen[uid])) / DAY_SEC))


## Хозяин постройки m (0 — её ставил не игрок сети, −1 — ничья или хозяина у таких нет).
static func owner_of(m) -> int:
	if m == null or not is_instance_valid(m):
		return -1
	var owner = m.get("owner_uid")
	return int(owner) if owner != null else -1


## Сундук m заперт для чужих: на выделенном сервере у него хозяин-игрок, а хозяйство не стало общим по
## сроку (у общего хозяина нет). Обычный сундук — если на нём висит замок со значками (Chest.lock), ящики
## червя и заказа — всегда (Ф1, #984). Ничьи сундуки — мира, лагеря, ставшие общими — без замка, сундук
## соседа по ярмарке заперт и без сервера.
static func guarded(m) -> bool:
	if not is_instance_valid(m) or not (m is Chest) or owner_of(m) <= 0:
		return false
	if Game.fair.sites.bot_id(owner_of(m)) != 0:
		return true
	return active() and ((m as Chest).kind != "Chest" or (m as Chest).lock > 0)


## Может ли игрок uid брать из хозяйства игрока owner: сундук, его вещи, его постройки рядом. Сам
## хозяин и тот, с кем он делит хозяйство (is_friend, Ф2). Одна проверка и для лап (locked), и для
## построек (locked_for), и для хозяйства без хозяина (stranger_to, вещи на земле, свой пруд), и для
## разбора построек (dismantle_barred, Ф5).
static func may_take(owner: int, uid: int) -> bool:
	return uid > 0 and (uid == owner or is_friend(owner, uid))


## Делит ли хозяин owner своё хозяйство с игроком uid (Ф2).
static func is_friend(owner: int, uid: int) -> bool:
	var list = friends.get(owner)
	return uid > 0 and list is Array and (list as Array).has(uid)


## С кем хозяин uid делит хозяйство: [uid, …] (копия).
static func friends_of(uid: int) -> Array:
	var list = friends.get(uid)
	return (list as Array).duplicate() if list is Array else []


## Заперт ли сундук m для героя hero: сундук под замком (guarded), а герой — не тот, кому можно брать
## (opens). Хозяин в мире или нет — всё равно (Ф1). Положить в такой сундук можно, взять из него,
## переложить в нём и забрать его самого — нет.
static func locked(m, hero) -> bool:
	if not guarded(m) or hero == null or not is_instance_valid(hero):
		return false
	return not opens(m, WormPets.uid_of(hero))


## Открыт ли запертый сундук m игроку uid: хозяину, другу хозяйства и тому, кто угадал значки.
static func opens(m, uid: int) -> bool:
	return may_take(owner_of(m), uid) or (m as Chest).solved.has(uid)


## Чья постройка m: её хозяин, а у построек без хозяина — тот, кто её поставил
## (MachineBase.placed_by). 0 — неизвестно: поставил мир или сборка старше отметки.
static func keeper_of(m) -> int:
	if m == null or not is_instance_valid(m):
		return 0
	var owner: int = owner_of(m)
	if owner > 0:
		return owner
	var by = m.get("placed_by")
	return int(by) if by != null and int(by) > 0 else 0


## Заперт ли сундук chest для постройки taker (раздатчик, горелка, огонёк, пресс, тележка,
## верстак, заводной котик): сундук хозяйский, а постройка — другого игрока. Хозяин в мире или нет
## — всё равно (Ф1, #984). Без этого замок обходился: чужой ставил раздатчик к запертому сундуку и
## опустошал его. Постройки самого хозяина работают и без него. Постройка, о которой неизвестно,
## чья она, — тоже: иначе у ушедшего встало бы хозяйство, поставленное до этой отметки.
static func locked_for(chest, taker) -> bool:
	if not guarded(chest):
		return false
	var keeper: int = keeper_of(taker)
	return keeper > 0 and not opens(chest, keeper)


## Груз из сундука from не идёт в постройку to: хозяина сундука нет в мире, а to — другого игрока.
## Тележка и заводной котик ушедшего хозяина возят его вещи только в его же постройки: иначе замок
## обходился бы чужим сундуком, подставленным им на пути (#959). Это правило «пока хозяина нет,
## хозяйство работает на него» (#969, stranger_to): при хозяине его постройки кладут, куда он их
## поставил.
static func cargo_barred(from, to) -> bool:
	return away(from) and locked_for(from, to)


## Зарыбленный пруд на любом хосте доступен хозяину и его друзьям.
## Ничейные водоёмы и дикие озёра открыты всем.
static func pond_locked(body: Dictionary, fisher: int) -> bool:
	var owner: int = Fishery.owner_of(body)
	if Game.fair.sites.bot_id(owner) != 0:
		return owner != fisher
	if not forced and not Net.is_host():
		return false
	return owner > 0 and not may_take(owner, fisher)


static func pond_pack(uid: int) -> String:
	var who: String = nick_of(uid)
	if who == "":
		return Tr.word("Этот пруд доступен только хозяину и его друзьям.")
	return Tr.pack("Пруд котика %s доступен только хозяину и его друзьям.", [who])


## Хозяина запертого сундука m нет в мире. Это и уходит клиентам в записи сети сундука (Chest.NF_AWAY):
## «его сейчас нет в мире» в словах о замке и срок до общего хозяйства. Что сундук заперт для чужих и при
## хозяине, клиент знает из другого бита (Chest.NF_GUARD). Сундук без замка открыт всем и без хозяина.
static func away(m) -> bool:
	if not active() or not (m is Chest) or not guarded(m):
		return false
	var owner: int = owner_of(m)
	return owner > 0 and not online(owner)


## Нет ли в мире хозяина uid: его хозяйство работает на него (stranger_to, hold).
static func gone(uid: int) -> bool:
	return uid > 0 and active() and not online(uid)


## Бережёт ли мир вещи хозяина uid, что лежат на земле (ItemEntity.kept_for): считает выделенный
## сервер, и срок, после которого его хозяйство становится общим, не вышел. Вышел — вещь берёт
## любой, даже если у хозяина не осталось построек, по которым срок проверяет sweep. Хозяин в
## мире — бережёт тоже: вещь берёт только он, иначе гость дождался бы у неё его входа.
static func keeps(uid: int) -> bool:
	if uid <= 0 or not active():
		return false
	return not (lapses() and seen.has(uid) and Away.now() - int(seen[uid]) > term() and not online(uid))


## Чужая ли постройка other для хозяйства ушедшего: хозяина постройки mine нет в мире выделенного
## сервера, а other — другого игрока. Пока хозяина нет, его хозяйство работает на него: работники
## и печка не кладут добычу в чужой сундук, мастер не смотрит на чужой ящик заказа, червь не носит
## в чужой ящик червя и не ест из чужой кормушки. Иначе гость ставил свой сундук ближе
## хозяйского — и всё, что наработано без хозяина, шло ему (#969). Ничьи постройки (мира, соседа,
## общие) и те, о которых неизвестно, чьи они, — не чужие. Хозяин в мире — как раньше:
## договариваются в чате.
static func stranger_to(mine, other) -> bool:
	if not active():
		return false
	var owner: int = keeper_of(mine)
	if owner <= 0 or online(owner):
		return false
	# У сундука, ящика и рабочего места спрашиваем хозяина: стало общим — уже не чужое, хотя
	# отметка «кто поставил» на нём осталась. У постройки без хозяина (кормушка) — кто поставил.
	var keeper: int = owner_of(other) if other != null and is_instance_valid(other) and other.get("owner_uid") != null \
			else keeper_of(other)
	# Друг хозяина (Ф2) не чужой: хозяйство и без хозяина кладёт в его сундуки и смотрит его ящики.
	return keeper > 0 and not may_take(owner, keeper)


## Вещь e положила на землю постройка m: раздатчик бросил, груз не влез обратно в сундук, добыча
## работника не влезла. Если хозяина в это время нет в мире, вещь ждёт его (ItemEntity.wait_for):
## берёт её только он, по сроку уборки она не рассыпается. При хозяине — вещь обычная: что
## делает его хозяйство, он видит сам. from — сундук, из которого вещь взята: она его хозяина
## (постройка, о которой неизвестно, чья она, берёт из запертого сундука — и вещь всё равно
## хозяйская). Возвращает ту же вещь.
static func hold(e, m, from = null):
	if e == null or not active():
		return e
	var uid: int = owner_of(from) if from is Chest and away(from) else keeper_of(m)
	if gone(uid):
		if not seen.has(uid):
			seen[uid] = Away.now()   # о хозяине мир ничего не знал: срок вещи — с этой минуты
		e.wait_for(uid)
	return e


## Через сколько дней запертый сундук m станет общим, если до этого меньше SOON_DAYS (иначе 0:
## не скоро, срока нет или сундук не заперт). Последний неполный день — «через день».
const SOON_DAYS: int = 10
static func days_left(m) -> int:
	return days_left_of(owner_of(m)) if away(m) else 0


## Через сколько дней хозяйство uid станет общим, если до этого меньше SOON_DAYS (иначе 0: не
## скоро, срока нет, хозяин в мире или о нём ничего не известно).
static func days_left_of(uid: int) -> int:
	if uid <= 0 or not lapses() or not seen.has(uid) or online(uid):
		return 0
	var left: int = int(seen[uid]) + term() - Away.now()
	if left <= 0 or left >= SOON_DAYS * DAY_SEC:
		return 0
	return clampi(ceili(float(left) / float(DAY_SEC)), 1, SOON_DAYS - 1)


## «Через 3 дня он станет общим.» — про запертый сундук, которому до общего хозяйства осталось
## left дней ("" — не скоро: days_left вернула 0).
static func soon_text(left: int) -> String:
	return Tr.shown(soon_pack(left))


## То же для Tr.pack: строку клиенту переведёт он сам ("" — не скоро).
static func soon_pack(left: int) -> String:
	if left <= 0:
		return ""
	return Tr.pack("Через {n} {days} он станет общим.", {"n": left, "days": Tr.plural(left, ["день", "дня", "дней"])})


## То же коротко — для окна сундука и плашки: «через 3 дня станет общим» ("" — не скоро).
static func soon_short(left: int) -> String:
	if left <= 0:
		return ""
	return Tr.f("через {n} {days} станет общим", {"n": left, "days": Tr.n(left, ["день", "дня", "дней"])})


# ------------------------------------------------------------------ ЗАМОК СО ЗНАЧКАМИ (#984, ADR-018 § 3.5)

## Пробовать значки не чаще, мс: 64 замка — это перебор на минуту, а не на миг.
const TRY_MS: int = 1000
## uid → когда он пробовал значки в последний раз (хост; в сохранение не идёт).
static var _tried: Dictionary = {}
## Клиент: сундуки, чьи значки этот игрок уже угадал (клетка → true), и замок сундука, чьё окно
## открыто, — номер и кто его угадал ({} — хост о нём не сказал). Слово хоста, личный кадр (Msg.FRIENDS).
static var net_open: Dictionary = {}
static var net_lock: Dictionary = {}


## Пора ли игроку uid пробовать значки снова. Да — отметка о попытке ставится сразу.
static func may_try(uid: int) -> bool:
	var now: int = Time.get_ticks_msec()
	if now - int(_tried.get(uid, -TRY_MS)) < TRY_MS:
		return false
	_tried[uid] = now
	return true


## Гость hero угадал значки сундука chest: хозяин узнаёт сразу, если он в мире. Нет его — имя угадавшего
## он увидит в окне сундука.
static func tell_solved(chest, hero) -> void:
	var owner: Node = hero_of(owner_of(chest))
	if owner == null or not owner.has_method("tell"):
		return
	var who: String = nick_of(WormPets.uid_of(hero))
	owner.tell(Tr.pack("Котик %s угадал значки твоего сундука! Смени их в его окне.", [who]) if who != "" \
			else Tr.word("Кто-то угадал значки твоего сундука! Смени их в его окне."), NOTE_COLOR)


## Первый сундук игрока в мире сервера: он открыт всем, и где поставить значки, новичок не знает.
static func tell_open(hero) -> void:
	if active() and _tell_once("o%d" % WormPets.uid_of(hero), hero):   # i18n: нет — ключ памяти
		hero.tell(Tr.word("Этот сундук открыт всем. Хочешь замок — нажми «Значки» в его окне."), NOTE_COLOR)


## Что игрок uid знает о замках: open — клетки сундуков, чьи значки он угадал; lock — замок сундука
## at, чьё окно у него открыто: номер и кто угадал. Номер идёт только тому, кому сундук и так открыт:
## остальным хост отвечает «подошло» или «нет», и разгадки в данных сети не видно.
static func lock_view(uid: int, at: Vector2i) -> Dictionary:
	var open: Array = []
	for m in World.machines.values():
		if m is Chest and is_instance_valid(m) and (m as Chest).solved.has(uid) and guarded(m) and open.size() < NetCodec.FRIENDS_WIRE_MAX:
			open.append(NetCodec.cell_idx((m as Chest).cell))
	var chest = World.machines.get(at)
	if not (chest is Chest) or not is_instance_valid(chest) or (chest as Chest).kind != "Chest" or owner_of(chest) <= 0 \
			or not opens(chest, uid):
		return {"open": open, "lock": {}}
	var who: Array = []
	for solver in (chest as Chest).solved:
		if nick_of(int(solver)) != "":
			who.append(nick_of(int(solver)))
	return {"open": open, "lock": {"at": NetCodec.cell_idx(at), "code": maxi(0, (chest as Chest).lock), "who": who}}


## Замок открытого сундука для того, кто на него смотрит: {code, who} или {} — номера этот игрок не знает.
static func lock_of(chest, hero) -> Dictionary:
	if Net.is_client():
		return net_lock if int(net_lock.get("at", -1)) == NetCodec.cell_idx(chest.cell) else {}
	return lock_view(WormPets.uid_of(hero), chest.cell)["lock"]


## Мир на сервере загружен: сундукам из файла старше замков — замок наугад. До значков их не открывал никто,
## кроме хозяина, и сделать их разом открытыми нельзя. Хозяин сменит его или снимет.
static func adopt_locks() -> int:
	if not active():
		return 0
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var n: int = 0
	for m in World.machines.values():
		if m is Chest and is_instance_valid(m) and (m as Chest).kind == "Chest" and (m as Chest).lock < 0:
			var own: bool = owner_of(m) > 0 and Game.fair.sites.bot_id(owner_of(m)) == 0
			(m as Chest).lock = LockSigns.random(rng) if own else 0
			n += 1 if own else 0
	return n


## Что сказать о сундуке хозяина uid под замком со значками (Tr.pack: переведёт тот, кто прочтёт).
static func sign_pack(uid: int) -> String:
	var who: String = nick_of(uid)
	if who != "":
		return Tr.pack("На сундуке котика %s замок: угадай три значка — и он откроется.", [who])
	return Tr.word("На сундуке замок: угадай три значка — и он откроется.")


## Кому уже сказано, что его постройка не берёт из запертого сундука: «постройка:сундук» → true
## (номера узлов). Память хоста на время его работы: в сохранение не идёт.
static var _told: Dictionary = {}
const TOLD_MAX: int = 256


## Постройка taker не получила вещи из запертого сундука chest: сказать об этом тому, кто её
## поставил, — один раз на пару «постройка — сундук». Без строки раздатчик или тележка у чужого
## запертого сундука просто молчали бы: «сломалось». Хозяина постройки нет в мире — скажем,
## когда вернётся и постройка попробует снова.
static func tell_refused(chest, taker) -> void:
	if chest == null or taker == null or not is_instance_valid(chest) or not is_instance_valid(taker):
		return
	var key: String = "%d:%d" % [taker.get_instance_id(), chest.get_instance_id()]   # i18n: нет — ключ памяти
	if not _tell_once(key, hero_of(keeper_of(taker))):
		return
	hero_of(keeper_of(taker)).tell(sign_refused(String(taker.get("kind"))) if (chest as Chest).sign_lock() \
			else refused_text(owner_of(chest), String(taker.get("kind"))), NOTE_COLOR)


## Сказать герою hero строку под ключом key можно — и это отмечено: второй раз под тем же
## ключом нельзя. Героя нет в мире, или идёт счёт на бумаге (говорить некому), — нельзя, и
## ключ свободен: скажем, когда вернётся.
static func _tell_once(key: String, hero) -> bool:
	if Game.on_paper or _told.has(key) or hero == null or not is_instance_valid(hero) or not hero.has_method("tell"):
		return false
	if _told.size() >= TOLD_MAX:
		_told.clear()
	_told[key] = true
	return true


## Хозяйство ушедшего (постройка mine) пропустило чужую постройку other — сундук, ящик или
## кормушку, что стоит рядом (stranger_to). Сказать об этом тому, чья она, — один раз на пару:
## иначе он поставил сундук к чужой корзине и не понимает, почему котик в него не кладёт.
static func tell_skipped(mine, other) -> void:
	if mine == null or other == null or not is_instance_valid(mine) or not is_instance_valid(other):
		return
	var key: String = "s%d:%d" % [mine.get_instance_id(), other.get_instance_id()]   # i18n: нет — ключ памяти
	var hero: Node = hero_of(keeper_of(other))
	if _tell_once(key, hero):
		hero.tell(skipped_text(keeper_of(mine), String(mine.get("kind")), String(other.get("kind"))), NOTE_COLOR)


## Что сказать хозяину постройки вида other о хозяйстве ушедшего uid (его постройка — вида kind),
## которое её пропускает.
static func skipped_text(uid: int, kind: String, other: String) -> String:
	var item: int = MachineBase.machine_item_id(kind)
	var what: String = Tr.word(DB.item_name(item) if item != IDs.I.NONE else "Постройка")   # i18n: таблица
	var into: int = MachineBase.machine_item_id(other)
	var where: String = Tr.word(DB.item_name(into), true) if into != IDs.I.NONE else Tr.word("постройка")
	var who: String = nick_of(uid)
	if who != "":
		return Tr.pack("{what} котика {who} работает только с его постройками, пока его нет в мире. Твоя постройка рядом ({where}) не в счёт.",
				{"what": what, "who": who, "where": where})
	return Tr.pack("{what} работает только с постройками своего хозяина, пока его нет в мире. Твоя постройка рядом ({where}) не в счёт.",
			{"what": what, "where": where})


## Герой hero подошёл к вещи, что ждёт хозяина uid (ItemEntity.kept_for): в лапы она ему не
## идёт. Сказать почему — один раз на хозяина: у его кормушки раздатчик бросает лакомства одно
## за другим.
static func tell_waiting(hero, uid: int) -> void:
	if hero == null or not is_instance_valid(hero):
		return
	var key: String = "w%d:%d" % [hero.get_instance_id(), uid]   # i18n: нет — ключ памяти
	if _tell_once(key, hero):
		hero.tell(waiting_text(uid), NOTE_COLOR)


## Что сказать о вещи, что ждёт хозяина uid.
static func waiting_text(uid: int) -> String:
	var who: String = nick_of(uid)
	if who != "":
		return Tr.pack("Эта вещь — из хозяйства котика %s: она ждёт его, взять её может только он.", [who])
	return Tr.word("Эта вещь ждёт хозяина: взять её может только он.")


## То же, когда сундук под замком со значками: угадаешь — постройка возьмёт.
static func sign_refused(kind: String) -> String:
	var item: int = MachineBase.machine_item_id(kind)
	return Tr.pack("{what}: на сундуке рядом замок, из него не берёт. Угадай значки — и возьмёт.",
			{"what": Tr.word(DB.item_name(item) if item != IDs.I.NONE else "Постройка")})   # i18n: таблица


## Что сказать хозяину постройки вида kind о запертом сундуке хозяина uid, из которого она не берёт.
## Хозяин в мире — сундук всё равно чужой (Ф1): о том, что его нет, ни слова.
static func refused_text(uid: int, kind: String) -> String:
	var item: int = MachineBase.machine_item_id(kind)
	var what: String = Tr.word(DB.item_name(item) if item != IDs.I.NONE else "Постройка")   # i18n: таблица
	var who: String = nick_of(uid)
	if online(uid):
		if who != "":
			return Tr.pack("{what}: сундук котика {who} чужой — из него не берёт.", {"what": what, "who": who})
		return Tr.pack("{what}: сундук рядом чужой — из него не берёт.", {"what": what})
	if who != "":
		return Tr.pack("{what}: сундук котика {who} заперт, пока его нет в мире, — из него не берёт.", {"what": what, "who": who})
	return Tr.pack("{what}: сундук рядом заперт, пока его хозяина нет в мире, — из него не берёт.", {"what": what})


## Ник хозяина uid: из записи его героя, а если он сейчас в мире — с самого героя ("" — не знаем).
static func nick_of(uid: int) -> String:
	var e = Net.parked.get(uid)
	if e is Dictionary:
		return Chronicle.clean_text(String((e as Dictionary).get("nick", "")), Chronicle.NICK_MAX)
	var hero: Node = hero_of(uid)
	if hero != null and hero.get("nick") != null:
		return Chronicle.clean_text(String(hero.get("nick")), Chronicle.NICK_MAX)
	return ""


## Что сказать герою о запертом сундуке хозяина uid: pickup — он хотел забрать сам сундук,
## иначе — взять из него. Хозяин в мире или нет — хост знает сам.
static func locked_text(uid: int, pickup: bool = false) -> String:
	return Tr.shown(locked_pack(uid, pickup, not online(uid)))


## То же для Tr.pack: хост говорит это и герою клиента — переведёт тот, кто прочтёт. gone — хозяина
## сейчас нет в мире (у клиента — по слову хоста, Chest.owner_away): тогда об этом и сказано; при
## хозяине сундук всё равно заперт для чужих (Ф1) — «это сундук котика …». Ник знает только хост
## (uid 0 — клиент: «чужой сундук»).
static func locked_pack(uid: int, pickup: bool = false, gone: bool = true) -> String:
	var who: String = nick_of(uid)
	var whose: String
	if gone:
		whose = Tr.pack("Это сундук котика %s, а его сейчас нет в мире", [who]) if who != "" \
				else Tr.word("Хозяина этого сундука сейчас нет в мире")
	else:
		whose = Tr.pack("Это сундук котика %s", [who]) if who != "" else Tr.word("Это чужой сундук")
	return Tr.join([whose, Tr.word(": забрать его нельзя.") if pickup else Tr.word(": положить можно, взять — нет.")], "")


## Что сказать герою, который хотел поменять настройки запертого ящика хозяина uid (что носить
## червю, заказы, образец поворотом).
static func settings_text(uid: int) -> String:
	return Tr.shown(settings_pack(uid, 0, not online(uid)))


## То же для Tr.pack: ответ на команду окна клиента переведёт он сам (ADR-013, Л3з). left —
## через сколько дней ящик станет общим (0 — не скоро: про срок ни слова). gone — хозяина сейчас
## нет в мире; при нём ящик всё равно чужой (Ф1): настройки меняет только он.
static func settings_pack(uid: int, left: int = 0, gone: bool = true) -> String:
	var who: String = nick_of(uid)
	if not gone:
		return Tr.pack("Это ящик котика %s: настройки меняет только он.", [who]) if who != "" \
				else Tr.word("Это чужой ящик: настройки меняет только хозяин.")
	var line: String = Tr.pack("Это ящик котика %s, а его сейчас нет в мире: настройки менять нельзя.", [who]) if who != "" \
			else Tr.word("Хозяина этого ящика сейчас нет в мире: настройки менять нельзя.")
	var soon: String = soon_pack(left)
	return line if soon == "" else Tr.join([line, soon], " ")


# ------------------------------------------------------------------ ЧУЖАЯ ПОСТРОЙКА (Ф5)

## Чья постройка m — для охраны от разбора (dismantle_barred). У сундука, ящиков, рабочего места,
## копилки, норы, прилавка, почты и цветка света — хозяин (owner_uid): стала общей по сроку или
## ничья — ничья и есть. У проката и у построек без хозяина (раздатчик, горелка, пресс, кормушка…) —
## кто поставил (MachineBase.placed_by): хозяин проката — тот, кто его занял, он меняется, а
## поставил его один. 0 — ничья: поставил мир, сборка старше отметки или одиночная игра.
static func builder_of(m) -> int:
	if m == null or not is_instance_valid(m):
		return 0
	var owner = m.get("owner_uid")
	if owner != null and not (m is SkiRental):
		return maxi(0, int(owner))
	var by = m.get("placed_by")
	return maxi(0, int(by)) if by != null else 0


## Нельзя ли герою hero снять постройку m: она чужая (Ф5, #984; решение владельца 19.12.2026:
## «Защищаем чужие постройки от демонтажа. При этом можно строить рядом»). Снимает только тот,
## чья она (builder_of), — и при нём, и без него, — пока его хозяйство не стало общим по сроку
## (keeps): стало — снимает любой. Своя, ничья и постройка мира — как раньше. Охраняется сама
## постройка, а не место: ставить рядом и вплотную можно. Считает выделенный сервер; в одиночной
## игре и своей игре по сети правила прежние (active). Кому можно, решает та же may_take, что и
## у сундука (Ф1): друг хозяйства (Ф2) снимает постройки хозяина, как он сам.
static func dismantle_barred(m, hero) -> bool:
	if hero == null or not is_instance_valid(hero) or m == null or not is_instance_valid(m):
		return false
	if Net.is_client():
		return _marked_for(m, hero)
	if not active():
		return false
	var uid: int = builder_of(m)
	return uid > 0 and keeps(uid) and not may_take(uid, WormPets.uid_of(hero))


## Клиент: охраняется ли постройка m от героя hero — по метке из записи хоста (net_keeper,
## mark_for_client). Своя (метка героя) и постройка того, кто делит с ним хозяйство (Msg.FRIENDS,
## shares_with_me), — нет. Решает всё равно хост: метка только прячет «Забрать» заранее.
static func _marked_for(m, hero) -> bool:
	var tag = m.get("net_keeper")
	if tag == null or int(tag) < 0:
		return false
	return int(tag) != Chest.owner_tag(WormPets.uid_of(hero)) and not shares_with_me(int(tag))


## Хост: чьи постройки ушли клиентам с меткой охраны (mark_for_client): uid → true. Срок такого
## хозяина вышел — его постройки уходят клиентам заново, без метки (release, _unmark).
static var _marked: Dictionary = {}


## Хост: в запись постройки m для клиента (MachineBase.for_client, state — её save_state) — метка
## того, чья она, и его ник, пока выделенный сервер охраняет её от разбора (Ф5): клиент заранее
## знает, что постройка чужая, и не предлагает её забрать. Ключи в словаре записи MACHINE_ADD:
## прежний клиент их не читает, длина записи сети (net_state) прежняя — протокол тот же.
static func mark_for_client(state: Dictionary, m) -> void:
	if not active() or m == null or not is_instance_valid(m) or String(m.get("kind")) != String(state.get("kind", "")):
		return
	var uid: int = builder_of(m)
	if uid <= 0 or not keeps(uid):
		return
	state["kt"] = Chest.owner_tag(uid)
	var who: String = nick_of(uid)
	if who != "":
		state["kn"] = who
	_marked[uid] = true


## Хост: постройку m — клиентам заново (NetMachines.resend): метка охраны в её записи изменилась.
static func _resend(m) -> void:
	if Game.net_machines != null and is_instance_valid(m):
		Game.net_machines.resend(m)


## Хост: у кого из помеченных хозяев срок вышел (keeps), — их постройки клиентам заново, уже без
## метки: иначе у клиента над ничьей постройкой не было бы «Забрать». Постройки с хозяином
## (сундук, копилка) освобождает и шлёт заново release; здесь — те, что помнят, кто их поставил.
static func _unmark() -> void:
	var gone: Array = []
	for uid in _marked:
		if not keeps(int(uid)):
			gone.append(int(uid))
	if gone.is_empty():
		return
	for uid in gone:
		_marked.erase(uid)
	var met: Dictionary = {}
	for m in World.machines.values():
		if m == null or not is_instance_valid(m) or m.is_queued_for_deletion() or met.has(m.get_instance_id()):
			continue
		met[m.get_instance_id()] = true
		if gone.has(int(m.get("placed_by")) if m.get("placed_by") != null else 0):
			_resend(m)


## Что сказать герою hero, который хочет снять постройку m ("" — снять можно). Tr.pack: хост
## говорит это и герою клиента — переведёт тот, кто прочтёт. Хозяина нет в мире и до общего
## хозяйства меньше SOON_DAYS дней — и через сколько.
static func dismantle_pack(m, hero) -> String:
	if not dismantle_barred(m, hero):
		return ""
	# Клиент знает ник по метке из записи хоста, а срока не знает: о нём скажет хост.
	var uid: int = 0 if Net.is_client() else builder_of(m)
	var who: String = String(m.get("net_keeper_nick")) if Net.is_client() else nick_of(uid)
	var line: String = Tr.pack("Это постройка котика %s: забрать её может только он.", [who]) if who != "" \
			else Tr.word("Это чужая постройка: забрать её может только хозяин.")
	var left: int = days_left_of(uid)
	if left <= 0:
		return line
	return Tr.join([line, Tr.pack("Через {n} {days} она станет общей.",
			{"n": left, "days": Tr.plural(left, ["день", "дня", "дней"])})], " ")


# ------------------------------------------------------------------ ДРУЗЬЯ ХОЗЯЙСТВА (Ф2, #984)

## Включены ли друзья хозяйства на этом экране: у хоста — правило сервера (active), у клиента —
## слово хоста (Msg.FRIENDS приходит только с выделенного сервера).
static func friends_on() -> bool:
	return active() if Net.is_authority() else net_friends_on


## Что игрок uid знает о друзьях хозяйства (Msg.FRIENDS): {on, mine: [[метка, ник], …] — с кем он
## делит своё хозяйство, me: [метка, …] — кто делит хозяйство с ним}.
static func friends_view(uid: int, peer: int = 0) -> Dictionary:
	var mine: Array = []
	for f in friends_of(uid):
		mine.append([Chest.owner_tag(int(f)), nick_of(int(f))])
	var me: Array = []
	for owner in friends:
		if is_friend(int(owner), uid):
			me.append(Chest.owner_tag(int(owner)))
	return {"on": active(), "mine": mine, "me": me}.merged(lock_view(uid, InvOps.open_cell(peer)))


## С кем делит хозяйство герой этого экрана: [[метка, ник], …]. У хоста — из списка, у клиента — по
## слову хоста.
static func my_friends(hero) -> Array:
	if Net.is_authority():
		return friends_view(WormPets.uid_of(hero))["mine"]
	return net_mine.duplicate(true)


## Клиент: делит ли с этим игроком хозяйство хозяин с меткой tag (Chest.owner_tag) — тогда его
## сундуки у этого игрока на экране без замка.
static func shares_with_me(tag: int) -> bool:
	return net_me.has(tag & 0xFFFF)


## uid игрока с меткой tag: среди тех, с кем хозяин owner уже делит хозяйство (friends_first) или
## среди героев в мире. 0 — не нашли: такого котика нет в игре, а в друзьях его нет.
static func _uid_by_tag(owner: int, tag: int, friends_first: bool) -> int:
	var found: int = 0
	if friends_first:
		for f in friends_of(owner):
			if Chest.owner_tag(int(f)) == tag:
				return int(f)
	for h in Game.players:
		if h == null or not is_instance_valid(h) or bool(h.get("server_ghost")):
			continue
		var u: int = WormPets.uid_of(h)
		if u > 0 and Chest.owner_tag(u) == tag:
			found = u
			break
	if found == 0 and not friends_first:
		for f in friends_of(owner):
			if Chest.owner_tag(int(f)) == tag:
				return int(f)
	return found


## Хост: хозяин hero делит (on) или больше не делит хозяйство с котиком, у которого метка tag.
## {ok, text} — text ключом или Tr.pack: ответ команды клиенту переведёт он сам. Другу, если он в
## мире, — строка в ленту. Списки сразу уходят обоим (publish_friends).
static func set_friend(hero, tag: int, on: bool) -> Dictionary:
	if not active():
		return {"ok": false, "text": Tr.word("Делить хозяйство можно только в мире на сервере.")}
	var owner: int = WormPets.uid_of(hero)
	if owner <= 0:
		return {"ok": false, "text": Tr.word("Делить хозяйство можно только в мире на сервере.")}
	var uid: int = _uid_by_tag(owner, tag & 0xFFFF, not on)
	if uid <= 0:
		return {"ok": false, "text": Tr.word("Этого котика сейчас нет в игре.")}
	if uid == owner:
		return {"ok": false, "text": Tr.word("Своё хозяйство и так твоё.")}
	var list: Array = friends_of(owner)
	var who: String = nick_of(uid)
	var me: String = nick_of(owner)
	var friend_hero: Node = hero_of(uid)
	if on and not list.has(uid):
		if list.size() >= FRIENDS_MAX:
			return {"ok": false, "text": Tr.pack("Делить хозяйство можно не больше чем с %d котиками.", [FRIENDS_MAX])}
		list.append(uid)
		friends[owner] = list
		if friend_hero != null and friend_hero.has_method("tell"):
			friend_hero.tell(Tr.pack("Котик %s делит с тобой хозяйство: бери из его сундуков.", [me]), NOTE_COLOR)
	elif not on and list.has(uid):
		list.erase(uid)
		if list.is_empty():
			friends.erase(owner)
		else:
			friends[owner] = list
		if friend_hero != null and friend_hero.has_method("tell"):
			friend_hero.tell(Tr.pack("Котик %s больше не делит с тобой хозяйство.", [me]), NOTE_COLOR)
	publish_friends()
	if on:
		return {"ok": true, "text": Tr.pack("Хозяйство общее с котиком %s: он берёт из твоих сундуков, а твои работники без тебя кладут и в его.", [who])}
	return {"ok": true, "text": Tr.pack("Хозяйство больше не общее с котиком %s.", [who])}


## Хост: каждому игроку — что он знает о друзьях хозяйства (friends_view), когда это изменилось, и
## раз в FRIENDS_RESEND секунд на случай пакета, потерянного при входе. Зовёт Game раз в две
## секунды и set_friend сразу. Только выделенный сервер.
static func publish_friends() -> void:
	if not Net.is_host() or not active():
		return
	var now: int = Time.get_ticks_msec()
	var alive: Dictionary = {}
	for h in Game.players:
		if h == null or not is_instance_valid(h) or int(h.get("net_role")) != 1:   # Player.NetRole.PROXY
			continue
		var uid: int = WormPets.uid_of(h)
		if uid <= 0:
			continue
		var peer: int = int(h.get("peer_id"))
		alive[peer] = true
		var bytes: PackedByteArray = NetCodec.encode_friends(friends_view(uid, peer))
		var was: Array = _friends_sent.get(peer, [])
		if was.is_empty() or was[0] != bytes or float(now - int(was[1])) >= FRIENDS_RESEND * 1000.0:
			_friends_sent[peer] = [bytes, now]
			Net.send(NetCodec.Msg.FRIENDS, bytes, peer)
	for peer in _friends_sent.keys():
		if not alive.has(peer):
			_friends_sent.erase(peer)


## Клиент: друзья хозяйства с хоста (Msg.FRIENDS). true — что-то изменилось: замки сундуков и
## страницу «Котики в игре» пора перерисовать.
static func net_apply_friends(d: Dictionary) -> bool:
	if d.is_empty():
		return false
	var me: Dictionary = {}
	for tag in d.get("me", []):
		me[int(tag) & 0xFFFF] = true
	var open: Dictionary = {}
	for idx in d.get("open", []):
		open[NetCodec.idx_cell(int(idx))] = true
	var changed: bool = net_friends_on != bool(d.get("on", false)) or net_mine != d.get("mine", []) or net_me != me \
			or net_open != open or net_lock != d.get("lock", {})
	net_friends_on = bool(d.get("on", false))
	net_mine = (d.get("mine", []) as Array).duplicate(true)
	net_me = me
	net_open = open
	net_lock = (d.get("lock", {}) as Dictionary).duplicate(true)
	return changed


## Клиент: сессия кончилась — о друзьях хозяйства ничего не знаем.
static func net_reset_friends() -> void:
	net_friends_on = false
	net_mine = []
	net_me = {}
	net_open = {}
	net_lock = {}


## Друзья хозяйства для записи мира: {uid хозяина: [uid друга, …]}.
static func _friends_save() -> Dictionary:
	var out: Dictionary = {}
	for owner in friends:
		var list: Array = friends_of(int(owner))
		if not list.is_empty():
			out[int(owner)] = list
	return out


## Друзья хозяйства из записи мира: чужое и лишнее отброшено.
static func _friends_load(v) -> void:
	friends = {}
	if not (v is Dictionary):
		return
	for owner in v:
		var list = v[owner]
		if int(owner) <= 0 or not (list is Array) or friends.size() >= SEEN_MAX:
			continue
		var clean: Array = []
		for f in list:
			if int(f) > 0 and int(f) != int(owner) and not clean.has(int(f)) and clean.size() < FRIENDS_MAX:
				clean.append(int(f))
		if not clean.is_empty():
			friends[int(owner)] = clean


## Почему герою hero нельзя повязать на раздатчик m цветок или снять его ("" — можно). Цветок
## делает раздатчик подарочным (Dispenser.gift, Ф3, #984): то, что он бросает из сундука хозяина,
## берёт любой, и без хозяина. Поэтому решает тот, кому открыто хозяйство поставившего раздатчик
## (may_take): хозяин и его друзья. Раздатчик мира и тот, о котором неизвестно, чей он, украшает
## любой — из хозяйского сундука такой всё равно не дарит (Dispenser.gifts_from). Хозяйство стало
## общим по сроку — решает любой. Tr.pack: хост говорит это и герою клиента.
static func gift_denied_pack(m, hero) -> String:
	if not active() or hero == null or not is_instance_valid(hero):
		return ""
	var uid: int = keeper_of(m)
	if uid <= 0 or not keeps(uid) or may_take(uid, WormPets.uid_of(hero)):
		return ""
	var who: String = nick_of(uid)
	if who != "":
		return Tr.pack("Это раздатчик котика %s: дарить из него или нет, решает он.", [who])
	return Tr.word("Это чужой раздатчик: дарить из него или нет, решает хозяин.")


# ------------------------------------------------------------------ СЕРВЕР СТОЯЛ

## Где лежит отметка «сервер жив» мира со слотом slot: рядом с его сохранением.
static func alive_path(slot: String) -> String:
	return "user://alive_%s%s.txt" % [slot, TestEnv.suffix()]


## Когда сервер был жив в последний раз по отметке path (секунды Unix; 0 — отметки нет).
static func alive_stamp(path: String) -> int:
	if path == "" or not FileAccess.file_exists(path):
		return 0
	return maxi(0, FileAccess.get_file_as_string(path).strip_edges().to_int())


## Отметить на диске «сервер жив» — не чаще раза в ALIVE_EVERY секунд (force — сейчас: сервер
## останавливают). Зовёт ServerKeeper каждый кадр, и на паузе пустого мира тоже.
static func beat(force: bool = false) -> void:
	if alive_file == "" or not active():
		return
	var now: int = Away.now()
	if not force and absi(now - _alive_at) < ALIVE_EVERY:
		return
	_alive_at = now
	var f: FileAccess = FileAccess.open(alive_file, FileAccess.WRITE)
	if f != null:
		f.store_string(str(now))
		f.close()


## Мир загружен, а сервер стоял с alive_at: войти в мир было нельзя, и это время хозяевам в
## срок не идёт — их «видели» на столько же позже. Сколько секунд простоя зачтено (0 —
## простоя не было или он короче DOWN_MIN).
static func skip_downtime(alive_at: int) -> int:
	if not active() or alive_at <= 0:
		return 0
	var now: int = Away.now()
	var down: int = now - alive_at
	if down < DOWN_MIN:
		return 0
	for uid in seen:
		seen[uid] = mini(now, int(seen[uid]) + down)
	return down


# ------------------------------------------------------------------ СРОК ВЫШЕЛ

## Проверить сроки (рассвет, вход игрока, загрузка мира): хозяйства тех, кого нет дольше срока,
## становятся общими. Сколько хозяйств освободилось.
static func sweep() -> int:
	if not active() or Game.in_mission():
		return 0
	var owners: Dictionary = _owners()
	# Хозяин, у которого в мире остался только пруд с рыбой, — тоже хозяин.
	for uid in Fishery.owners():
		if not owners.has(uid):
			owners[uid] = []
	var now: int = Away.now()
	var n: int = 0
	for uid in owners:
		if Game.fair.sites.bot_id(int(uid)) != 0:
			continue
		if online(int(uid)):
			touch(int(uid))
			continue
		if not seen.has(uid):
			# Хозяин, о котором мир ничего не знает (постройки старше реестра): срок — с этой минуты.
			seen[uid] = now
			continue
		if lapses() and now - int(seen[uid]) > term() and release(int(uid), owners[uid]) > 0:
			n += 1
	# Кто ставил постройки без хозяина (раздатчик, горелка), — его постройки тоже охраняются, пока
	# не вышел его срок (dismantle_barred). Мир о нём ничего не знает — срок с этой минуты: иначе
	# его постройки охранялись бы вечно.
	var builders: Dictionary = _builders()
	for uid in builders:
		if not owners.has(uid) and not seen.has(uid):
			seen[uid] = now
	_trim(owners.merged(builders))
	_unmark()
	return n


## Хозяин uid входит в мир (хост, до отметки «его видели»): опоздал — его хозяйство уже общее.
## Срок идёт и пока пустой мир спит, а проверить его там некому: проверяем у двери. Заодно —
## сроки остальных.
static func sweep_before(uid: int) -> void:
	if not active() or uid <= 0 or Game.in_mission():
		return
	if lapses() and seen.has(uid) and Away.now() - int(seen[uid]) > term():
		release(uid)
	touch(uid)
	sweep()


## Хозяева построек мира: uid → [постройки].
static func _owners() -> Dictionary:
	var out: Dictionary = {}
	var met: Dictionary = {}
	for m in World.machines.values():
		if m == null or not is_instance_valid(m) or m.is_queued_for_deletion() or met.has(m.get_instance_id()):
			continue
		met[m.get_instance_id()] = true
		var owner: int = owner_of(m)
		if owner <= 0:
			continue
		if not out.has(owner):
			out[owner] = []
		(out[owner] as Array).append(m)
	return out


## Чьи постройки стоят в мире (builder_of): uid → true. Это и хозяева сундуков и мест, и те, кто
## ставил постройки без хозяина: их срок тоже нужен (dismantle_barred), и из реестра они не уходят.
static func _builders() -> Dictionary:
	var out: Dictionary = {}
	for m in World.machines.values():
		if m == null or not is_instance_valid(m) or m.is_queued_for_deletion():
			continue
		var uid: int = builder_of(m)
		if uid > 0:
			out[uid] = true
	return out


## Хозяйство хозяина uid становится общим (хост). own — его постройки, если уже собраны.
## Сколько построек освободилось.
static func release(uid: int, own: Array = []) -> int:
	if uid <= 0:
		return 0
	if own.is_empty():
		own = _owners().get(uid, [])
	var who: String = nick_of(uid)
	var n: int = 0
	for m in own:
		if m == null or not is_instance_valid(m) or owner_of(m) != uid:
			continue
		if who == "" and m.get("owner_nick") != null:
			who = Chronicle.clean_text(String(m.get("owner_nick")), Chronicle.NICK_MAX)
		_free(m)
		_resend(m)   # у клиента — без метки охраны (mark_for_client) и без хозяина
		n += 1
	n += Fishery.release_owner(uid)   # и его пруды: рыбачить в них может любой
	if n == 0:
		return 0
	ItemEntity.release_owner(uid)   # и вещи, что ждали его на земле, больше никого не ждут
	freed[uid] = {"at": Away.now(), "seen": int(seen.get(uid, 0)), "n": n}
	Chronicle.note("free", who, "", n)
	# Тем, кто сейчас в мире, — строка в ленту: ферму можно разобрать. Остальные прочтут в хронике.
	# Строку слышит вся команда, и каждый — на своём языке (NetCoop.team_notify → Game.notify).
	var line: String = "Давно оставленное хозяйство стало общим: его можно разобрать и построить своё."   # i18n: таблица
	if who != "":
		line = Tr.pack("Хозяйство котика %s стало общим: его можно разобрать и построить своё.", [who])
	NetCoop.team_notify(line, NOTE_COLOR)
	print("СЕРВЕР: хозяина %s нет больше %d дней — его хозяйство стало общим: построек %d" % [
			"«%s»" % who if who != "" else "без имени", days, n])
	return n


## Постройка m — ничья. У кого есть свои дела на этот случай (работник, червь), делает их сама.
static func _free(m) -> void:
	if m.has_method("lapse"):
		m.lapse()
	m.set("owner_uid", -1)
	if m is Chest:
		(m as Chest).lock = 0
		(m as Chest).solved = []
	if m.get("owner_nick") != null:
		m.set("owner_nick", "")
	if cells.size() < CELLS_MAX:
		cells[m.cell] = true
	m.queue_redraw()


## Реестр не растёт без конца: сверх SEEN_MAX уходят самые давние из тех, у кого в мире ничего нет.
static func _trim(owners: Dictionary) -> void:
	if seen.size() <= SEEN_MAX:
		return
	var idle: Array = []
	for uid in seen:
		if not owners.has(uid) and not online(int(uid)):
			idle.append([int(seen[uid]), int(uid)])
	idle.sort()
	for pair in idle:
		if seen.size() <= SEEN_MAX:
			break
		seen.erase(int(pair[1]))
		friends.erase(int(pair[1]))   # о хозяине мир забыл — и с кем он делил хозяйство


## Хозяин uid вернулся: что стало с его хозяйством, пока его не было ({} — ничего). Читается
## один раз: запись стирается.
static func take_note(uid: int) -> Dictionary:
	var note = freed.get(uid, {})
	freed.erase(uid)
	return (note as Dictionary).duplicate() if note is Dictionary else {}


# ------------------------------------------------------------------ НИЧЬЯ ФЕРМА ДЛЯ СОСЕДА

## Ничья ли это постройка из тех, что остались от ушедшего хозяина.
static func is_free(m) -> bool:
	return m != null and is_instance_valid(m) and not m.is_queued_for_deletion() and cells.has(m.cell) \
			and m.get("owner_uid") != null and int(m.get("owner_uid")) < 0


## Ничьи фермы мира — для соседа (KeeperHead.ask): [{"dx", "dy" — где от клетки from, "n" —
## построек, "what" — «сундук ×3, копилка»}], ближние первыми, не больше SPOTS_MAX. Клетки, где
## постройку забрали или поставили свою, из памяти уходят.
static func spots(from: Vector2i) -> Array:
	var alive: Array = []
	for c in cells.keys():
		if is_free(World.machines.get(c)):
			alive.append(c)
		else:
			cells.erase(c)
	alive.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x < b.x if a.x != b.x else a.y < b.y)
	var groups: Array = []
	for c in alive:
		var put: bool = false
		for g in groups:
			var box: Rect2i = g["box"]
			if box.grow(SPOT_GAP).has_point(c):
				g["box"] = box.expand(c)
				(g["cells"] as Array).append(c)
				put = true
				break
		if not put:
			groups.append({"box": Rect2i(c, Vector2i.ONE), "cells": [c]})
	var out: Array = []
	for g in groups:
		var box: Rect2i = g["box"]
		var mid: Vector2i = box.position + box.size / 2
		out.append({"dx": mid.x - from.x, "dy": mid.y - from.y, "n": (g["cells"] as Array).size(), "what": _what(g["cells"])})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return absi(int(a["dx"])) + absi(int(a["dy"])) < absi(int(b["dx"])) + absi(int(b["dy"])))
	return out.slice(0, SPOTS_MAX)


## «сундук ×3, копилка» — что стоит на ферме, самое частое первым.
static func _what(at: Array) -> String:
	var count: Dictionary = {}
	for c in at:
		var m = World.machines.get(c)
		var item: int = MachineBase.machine_item_id(String(m.kind))
		var name: String = DB.item_name(item).to_lower() if item != IDs.I.NONE else String(m.kind)
		count[name] = int(count.get(name, 0)) + 1
	var names: Array = count.keys()
	names.sort_custom(func(a: String, b: String) -> bool:
		return int(count[a]) > int(count[b]) if int(count[a]) != int(count[b]) else a < b)
	var parts: PackedStringArray = PackedStringArray()
	for name in names.slice(0, SPOT_KINDS):
		parts.append("%s ×%d" % [name, int(count[name])] if int(count[name]) > 1 else String(name))
	return ", ".join(parts) + (" и другое" if names.size() > SPOT_KINDS else "")   # i18n: нет — строка голове соседа


# ------------------------------------------------------------------ СОХРАНЕНИЕ

## В запись мира (Save._net_gather): только выделенный сервер; пусто — писать нечего.
static func to_save() -> Dictionary:
	if seen.is_empty() and freed.is_empty() and cells.is_empty() and friends.is_empty():
		return {}
	var at: PackedInt32Array = PackedInt32Array()
	for c in cells:
		at.append(int(c.y) * World.W + int(c.x))
	var d: Dictionary = {"v": 1, "seen": seen.duplicate(), "freed": freed.duplicate(true), "cells": at}
	# Друзья хозяйства (Ф2): только когда есть — старый файл без ключа читается как «ни с кем».
	var shared: Dictionary = _friends_save()
	if not shared.is_empty():
		d["friends"] = shared
	return d


## Из записи мира (Save._net_apply), когда постройки уже стоят. players — герои из файла: у
## хозяина без строки в реестре срок идёт от отметки его ухода (этап С1), а нет и её — с этой
## минуты: мир, записанный до реестра, никого не выселяет задним числом.
static func from_save(v, players: Dictionary = {}) -> void:
	reset()
	if v is Dictionary:
		var was = v.get("seen", {})
		if was is Dictionary:
			for uid in was:
				if int(uid) > 0 and int(was[uid]) > 0 and seen.size() < SEEN_MAX * 2:
					seen[int(uid)] = int(was[uid])
		var gone = v.get("freed", {})
		if gone is Dictionary:
			for uid in gone:
				var note = gone[uid]
				if int(uid) > 0 and note is Dictionary:
					freed[int(uid)] = {"at": int(note.get("at", 0)), "seen": int(note.get("seen", 0)),
							"n": clampi(int(note.get("n", 0)), 0, 9999)}
		var at = v.get("cells", PackedInt32Array())
		if at is PackedInt32Array:
			for idx in at:
				if int(idx) >= 0 and int(idx) < World.W * World.H and cells.size() < CELLS_MAX:
					cells[Vector2i(int(idx) % World.W, int(idx) / World.W)] = true
		_friends_load(v.get("friends", {}))
	if not active():
		return
	var now: int = Away.now()
	for uid in _owners().merged(_builders()):
		if seen.has(uid):
			continue
		var e = players.get(uid)
		var left: int = int(NetAway.clean((e as Dictionary).get("away")).get("at", 0)) if e is Dictionary else 0
		seen[uid] = left if left > 0 and left <= now else now
	adopt_locks()
