class_name NetCodec
extends RefCounted
## Кодек сетевых сообщений (ADR-002, § 9.3; D2): упакованные PackedByteArray вместо
## var_to_bytes(Dictionary) — фантом 12 Б против ≈ 190, игрок 18 Б против ≈ 250.
##
## Сообщение на проводе — кадр: первый байт — тип (Msg), дальше полезная нагрузка.
## Кадры ходят через четыре RPC автозагрузки Net (каналы 0–3, § 4.1).
## Числа — little-endian. Позиции в мире — u16 в четвертях пикселя (POS_SCALE):
## мир 10240×2880 px помещается с запасом (40960 < 65535).
##
## Любая смена раскладки, порядка Msg или KEY_BITS меняет schema_sample() —
## tools/net_test.gd сверяет её хэш и требует поднять Net.PROTO.
##
## Скрипт не ссылается на автозагрузки по имени: он грузится и в режиме --script
## (net_test), где их имена при компиляции недоступны.

## Типы сообщений. Только дописывать в конец (иначе — поднять Net.PROTO).
const FAIR_FISHER_UID := 0x6E42000000000001
const FAIR_TRADER_UID := 0x6E42000000000002

enum Msg {
	NONE,
	ROSTER,        ## 0: список игроков сессии (хост → все)
	SNAPSHOT,      ## снимок мира Save.encode(gather_join()) частями: 3 — просьба клиента, 4 — часть от хоста (SnapFeed)
	TILES,         ## 0: батч тайлов
	FLUID,         ## 0: батч уровней воды
	MACHINE_ADD,   ## 0: var_to_bytes(save_state()) машины
	MACHINE_DEL,   ## 0: u32 клетка
	MACHINES,      ## 0: net_state() изменённых машин
	SPAWN,         ## 0: появление сущности
	DESPAWN,       ## 0: исчезновение сущности
	STATE,         ## 1: пакет состояния 20 Гц
	OWN,           ## 1: личное состояние героя владельцу
	INPUT,         ## 3: ввод и позиция клиента 30 Гц
	GLOBAL,        ## 0: время, угроза, цель 1 Гц
	EVENT,         ## 0 / 2: звук, FX, уведомление
	INV,           ## 2: инвентарь владельцу
	CMD,           ## 2: команда клиента (InvOps, MP-G)
	CMD_RESULT,    ## 2: ответ на команду
	BARRIER,       ## 2: харнесс mp_*: клиент дошёл до точки синхронизации
	BARRIER_PASS,  ## 2: харнесс mp_*: все дошли
	LOBBY,         ## 2: лобби до старта: готовность и старт (MP-H, #93)
	CHEST,         ## 2: открытый сундук — тем, у кого он открыт (MP-G, #91)
	TECH,          ## 0: исследования, главы, обрывки — всем (MP-G, #91)
	COOP,          ## 0 / 2: кооператив — смерть, вклад в релей, итоги (MP-I, #94)
	TEAM,          ## 2: команда — перекличка (G), маска и «глюк» двойника (MP-J, #95)
	MISSION,       ## 0: глава кампании — этап, задачи, итог (ADR-004)
	CAT,           ## 1: радужный кот, 20 Гц (#176). Не в STATE: длина фантома не растёт.
	BIRDS,         ## 1: ночные птицы, 20 Гц. Пустой кадр — птиц нет.
	VILLAGE,       ## 0: задания Мурграда — var_to_bytes([[уровень, принесено], …]) при изменении.
	FLORA,         ## 0: плоды растений — var_to_bytes([сколько висит, …]) при изменении.
	MOBS,          ## 1: котики-ниндзя, Большой Мур и звёздочки, 20 Гц. Пустой кадр — никого.
	ROCKET,        ## 0: котолёт и склад — var_to_bytes(Voyage.state_dict()) при изменении и раз в 2 с.
	TRAVEL,        ## 0: перелёт в мир биома — var_to_bytes({seed, biome}); клиент строит мир и просит снимок.
	GRAVES,        ## 0: могилки героев — var_to_bytes([запись Graves, …]) при изменении (новая, цветок).
	CABLE,         ## 0: канатка — var_to_bytes(Cableway.state_dict()) при изменении и раз в 0,5 с, пока гондола едет.
	SCHEMES,       ## 0: тетрадь этого мира — var_to_bytes([схема, …]) при изменении (хост → все).
	SCHEME_UP,     ## 2: клиент → хост: своя схема «В мир» — var_to_bytes(схема).
	CHAT,          ## 2: чат — готовая фраза или свой текст (docs/chat.md). Клиент → хост и хост → все.
	FARM,          ## 2: книга рыбок хозяйства — владельцу (Farm.led_bytes) при изменении и раз в 10 с.
	CHRONICLE,     ## 0: хроника мира — var_to_bytes([запись Chronicle, …]) при изменении (хост → все).
	CARDS,         ## 0: перфокарты этого мира — var_to_bytes([карта ClockworkCards, …]) при изменении (хост → все).
	CARD_UP,       ## 2: клиент → хост: своя перфокарта «В мир» — var_to_bytes(карта).
	GHOSTS,        ## 0: призраки схем команды — var_to_bytes([{peer, nick, title, anchor, cells}, …]) при изменении (хост → все).
	GHOST_UP,      ## 2: клиент → хост: свой призрак схемы — var_to_bytes({title, anchor, cells}); {} — убран.
	FRIENDS,       ## 2: друзья хозяйства (Ф2, #984) — игроку: encode_friends({on, mine, me}) при изменении и раз в 10 с.
	FAIR,          ## 2: хост → участнику ярмарки, таблица и собственное состояние.
}

## Типы событий EVENT. Только дописывать в конец.
enum Ev { NONE, SOUND, NOTIFY, FX, HIT, FISH, RENT, THREAD, ALBUM, TASKS }

## Позиция в мире: px · POS_SCALE → u16.
const POS_SCALE: float = 4.0
## Размер мира, px (World.W · World.TILE, World.H · World.TILE) — net_test сверяет.
const WORLD_PX: Vector2 = Vector2(10240.0, 2880.0)
## «Клетки нет» (копка не идёт) в 24-битном индексе клетки.
const NO_CELL: int = 0xFFFFFF
## Ширина мира в клетках: индекс клетки = y · WORLD_W_CELLS + x.
const WORLD_W_CELLS: int = 640

const PLAYER_BYTES: int = 21
const PHANTOM_BYTES: int = 12
const ITEM_BYTES: int = 8
const INPUT_BYTES: int = 26
const OWN_BYTES: int = 9        ## без поправки позиции; с поправкой — 13
const HELLO_MAX: int = 600      ## рукопожатие длиннее — мусор (с шапкой, PROTO 158, — 600 Б, было 512)
## Приветствие хоста несёт файл своего мира (gzip+base64) — до 64 КБ.
const WELCOME_MAX: int = 65536

## Биты клавиш пакета ввода (§ 4.2.3). Дописывать только в конец.
## V (бит 10) свободна: раньше — укрытие в вентиляции (#705). Клиент её не шлёт
## (Player.net_input_sample), хост не читает; место в маске и счётчик в PRESS_KEYS
## остаются — раскладка ввода PROTO 78 прежняя.
## X — явный забор своей машины (#309). Индекс 12: длина INPUT не растёт (маска u32).
## Номер бита — индекс в KEY_BITS. Прежние 12–14 (ЛКМ, ПКМ, окно) сдвинуты на 13–15:
## отдельный бит 15 для X совпал бы с ЛКМ.
const KEY_BITS: Array = [KEY_A, KEY_D, KEY_LEFT, KEY_RIGHT, KEY_W, KEY_UP, KEY_SPACE,
		KEY_SHIFT, KEY_E, KEY_Q, KEY_V, KEY_G, KEY_X]
const BIT_X: int = 12            ## место KEY_X в KEY_BITS (NetPlayers: фронт забора)
const BIT_LMB: int = 13
const BIT_RMB: int = 14
const BIT_WINDOW: int = 15      ## у клиента открыто окно (инвентарь, журнал)
## Клавиши после бита окна: F — фейерверк. Бит = KEY_BITS_HI_FROM + индекс.
const KEY_BITS_HI: Array = [KEY_F]
const KEY_BITS_HI_FROM: int = 16
## Старший бит маски: владелец в гостях — в домике Мурграда или в каюте котолёта (#949). Там
## у него своя карта поверх мира, и хосту надо знать, что на улице героя нет: тени его не
## видят, урон не идёт, клетки мира ему не стены. Во флагах ввода свободных битов нет, а маска
## клавиш — u32, клавиши растут снизу (KEY_BITS_HI). Старый клиент бит не ставит (хост считает
## его на улице, как раньше), старый хост его не читает: PROTO не растёт.
const BIT_INSIDE: int = 31
## Бит 30 маски: у владельца малое тело — он мышка (мышиное зелье, ADR-029, этап К2). Срок
## зелья считает хост, а вырасти обратно в котика решает владелец: в тесном лазе он остаётся
## мышкой, пока не выберется. Хост узнаёт об этом по биту: мышку без срока, у которой бит
## снят, он тоже считает котиком (Player.net_small).
const BIT_SMALL: int = 30

## Флаги игрока в STATE. Бит 2 (значение 4) — герой птичка: взмахнул пером ночной птицы
## (ADR-025, PROTO 106); раньше бит значил «в укрытии» (#705) и пустовал.
const PF_FACING_LEFT: int = 1
const PF_ON_GROUND: int = 2
const PF_BIRD: int = 4
const PF_DEAD: int = 8
const PF_SPRINT: int = 16
const PF_STUN: int = 32
const PF_HIT: int = 64
const PF_ROLLCALL: int = 128
## Второй байт флагов игрока в STATE (в первом свободен только бит 2): элитры.
const PF2_GLIDE: int = 1        ## крылья раскрыты — герой планирует
const PF2_ELYTRA: int = 2       ## элитры в рюкзаке — сложены за спиной
const PF2_BOOST: int = 4        ## летит на фейерверке — за спиной след искр
const PF2_SLEEP: int = 8        ## спит: лежит на боку, над ним «Zz»
const PF2_TIRED: int = 16       ## устал: зевает, глазки слипаются
## Герой в гостях (домик, каюта котолёта): с улицы его не рисуют, из того же домика — видно
## (#949). Последний свободный бит байта. Старый хост его не ставит, старый клиент не читает
## (видит героя «на улице», как раньше): PROTO не растёт.
const PF2_INSIDE: int = 128
## Кирка-коготь в рюкзаке: её ступень 1…3 (Balance.pick_tier) в двух старших свободных битах,
## 0 — кирки нет. Марионетка рисует кирку в лапе, пока герой копает (PROTO 78).
const PF2_PICK_SHIFT: int = 5
const PF2_PICK_MASK: int = 96
## Байт формы героя — последний в строке игрока STATE и в пакете OWN (PROTO 111): во что
## котик превращён зельем. 0 — котик, 1 — мышка, 2 — мышка, у которой срок зелья вышел, а
## вырасти негде (PROTO 112; мышиное зелье, ADR-029; числа — у Player: FORM_MOUSE,
## FORM_TIGHT). Птичка идёт своими битами (PF_BIRD, OF_BIRD): во флагах свободных битов
## не осталось ни в STATE, ни в OWN, а новым превращениям теперь есть куда встать. Зелья краёв
## (ADR-029 § 14–18, § 21–22): 3 и 4 — саламандра, 5 и 6 — пингвин, 7 — крот, 8 — улитка, 9 — мячик,
## 10 и 11 — ящерица-песчанка (PROTO 166; 11 — срок вышел в песке), 12 — белка (PROTO 164); с
## улиткой маска выросла до четырёх бит (PROTO 131).
const FORM_MASK: int = 15
## Бит над формой (PROTO 133): превращение от брызг склянки зелья (ADR-029 § 19) — герой заколдован,
## срок — Balance.PRANK_TIME, а не срок выпитого зелья. Форма со всеми битами в байте — FORM_WIRE.
const FORM_SHORT: int = 16
## Три старших бита (PROTO 197): голова смеси зелий (§ 24) — PotionMix.head_code, 0 — головы нет.
const FORM_HEAD_SHIFT: int = 5
const FORM_HEAD_MASK: int = 224
const FORM_WIRE: int = FORM_MASK | FORM_SHORT | FORM_HEAD_MASK
## Байт дома — последний в строке игрока STATE (PROTO 119, #1044): в каком доме герой в гостях.
## HOUSE_NONE — ни в каком (на улице или хост не знает), 1…254 — номер дома в World.village_houses
## плюс один, HOUSE_CABIN — каюта котолёта. Клиент, вошедший в мир, когда товарищ уже стоял в доме
## у стены соседа, угадывал его дом по месту — а карты соседних домов Города накрывают друг друга
## (#1037): товарищ оказывался «в доме соседа».
const HOUSE_NONE: int = 0
const HOUSE_CABIN: int = 255

## Флаги OWN. Бит 0 (значение 1) — «ты птичка» (ADR-025, PROTO 106): владелец летит, пока
## хост его держит; раньше бит значил «в укрытии» (#705) и пустовал.
const OF_BIRD: int = 1
const OF_DEAD: int = 2
const OF_STUN: int = 4
const OF_INVULN: int = 8
const OF_CORRECTION: int = 16   ## за флагами следует поправка позиции 2×u16
const OF_SLEEP: int = 128       ## герой спит (на лежанке или свалился с ног)
## Байт отдыха OWN: усталость 0..100 (7 бит) и бит «спит на лежанке».
const REST_BED: int = 0x80


# ------------------------------------------------------------------ КАДР

## Кадр: тип + полезная нагрузка.
static func frame(msg: int, payload: PackedByteArray) -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray([msg & 0xFF])
	out.append_array(payload)
	return out


## Тип кадра (Msg.NONE у пустого).
static func frame_type(data: PackedByteArray) -> int:
	return int(data[0]) if data.size() > 0 else Msg.NONE


## Полезная нагрузка кадра.
static func frame_payload(data: PackedByteArray) -> PackedByteArray:
	return data.slice(1) if data.size() > 1 else PackedByteArray()


# ------------------------------------------------------------------ РУКОПОЖАТИЕ (auth)
## hello: {proto, build, uid, nick, look, skills, chest, light, shine, crew, hat}; welcome: {ok, reason, seed,
## slot, session_name, nick}. Словари простых типов — var_to_bytes без объектов.

const HELLO_FIELDS: Dictionary = {"proto": TYPE_INT, "build": TYPE_STRING, "uid": TYPE_INT,
		"nick": TYPE_STRING, "look": TYPE_INT,
		"skills": TYPE_INT,     # навыки котика (Skills.pack, PROTO 43)
		"chest": TYPE_STRING,   # рисунок из ателье (Atelier.encode, "" — нет; PROTO 83)
		"light": TYPE_INT,      # нитки света на нём (маска Atelier.light_bit; PROTO 103)
		"shine": TYPE_INT,      # блестящие нитки на нём (маска Atelier.shine_bit; PROTO 154)
		"crew": TYPE_STRING,    # наряд работникам на фартуках (Atelier.encode, "" — нет; PROTO 157)
		"hat": TYPE_STRING,     # шапка из ателье (Atelier.encode_hat, "" — нет; PROTO 158)
		"book": TYPE_INT}       # книга рецептов: маска краёв RecipeAlbum.mask (Т1, PROTO 168)
## Поля приветствия, без которых хост его всё равно читает (значение — ноль): их нет у игры
## старше, чем они сами. Старая игра стучится в обновлённый мир и пробой «Наших миров», и входом —
## ей надо ответить «версии разные» (меню скажет «обнови игру»), а не «неверное рукопожатие».
## Новое поле приветствия дописывать и сюда.
const HELLO_OPTIONAL: Array = ["light", "shine", "crew", "hat", "book"]
const WELCOME_FIELDS: Dictionary = {"ok": TYPE_BOOL, "reason": TYPE_STRING, "seed": TYPE_INT,
		"slot": TYPE_INT, "session_name": TYPE_STRING, "nick": TYPE_STRING,
		"mission": TYPE_STRING,   # ADR-004: id главы кампании ("" — свободная игра)
		"biome": TYPE_STRING,     # котолёт: биом мира хоста (PROTO 33)
		"pack": TYPE_STRING,      # свой мир сервера: файл gzip+base64, "" — обычный (PROTO 38)
		"chat": TYPE_INT,         # режим чата этой игры (ChatRules.Mode, PROTO 57)
		"patterns": TYPE_INT,     # рисунки из ателье в этой игре: 1 — раздаются, 0 — нет (PROTO 83)
		"info": TYPE_STRING,      # ответ на пробу: JSON сведений о сервере (Net.server_info), "" — вход (PROTO 87)
		"handmade": TYPE_BOOL}    # карта из мастерской (Game.handmade): рыбки клиента — в кошелёк карты (PROTO 165)


static func encode_hello(d: Dictionary) -> PackedByteArray:
	return var_to_bytes(_pick(d, HELLO_FIELDS))


## {} — если байты не hello (размер, тип, поля). Полей из HELLO_OPTIONAL может не быть.
static func decode_hello(b: PackedByteArray) -> Dictionary:
	return _unpick(b, HELLO_FIELDS, HELLO_MAX, HELLO_OPTIONAL)


static func encode_welcome(d: Dictionary) -> PackedByteArray:
	return var_to_bytes(_pick(d, WELCOME_FIELDS))


static func decode_welcome(b: PackedByteArray) -> Dictionary:
	return _unpick(b, WELCOME_FIELDS, WELCOME_MAX)


## Ответ хоста на пробу (ServerProbe): тот же welcome, но сервер может быть старее или новее
## этой игры — полей у него может быть меньше или больше. Чего нет — по умолчанию; поле не
## того типа — {}. Обязательны только ok и reason: без них это не ответ хоста.
static func decode_welcome_loose(b: PackedByteArray) -> Dictionary:
	if b.size() < 4 or b.size() > WELCOME_MAX:
		return {}
	var v = bytes_to_var(b)
	if typeof(v) != TYPE_DICTIONARY:
		return {}
	var d: Dictionary = v
	if typeof(d.get("ok")) != TYPE_BOOL or typeof(d.get("reason")) != TYPE_STRING:
		return {}
	for k in WELCOME_FIELDS:
		if d.has(k) and typeof(d[k]) != int(WELCOME_FIELDS[k]):
			return {}
	return _pick(d, WELCOME_FIELDS)


static func _pick(d: Dictionary, fields: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in fields:
		var v = d.get(k, null)
		match int(fields[k]):
			TYPE_INT:
				out[k] = int(v) if v != null else 0
			TYPE_BOOL:
				out[k] = bool(v) if v != null else false
			_:
				out[k] = String(v) if v != null else ""
	return out


static func _unpick(b: PackedByteArray, fields: Dictionary, max_size: int = HELLO_MAX, optional: Array = []) -> Dictionary:
	if b.size() < 4 or b.size() > max_size:
		return {}
	var v = bytes_to_var(b)
	if typeof(v) != TYPE_DICTIONARY:
		return {}
	var d: Dictionary = v
	for k in fields:
		if not d.has(k) and optional.has(k):
			continue
		if not d.has(k) or typeof(d[k]) != int(fields[k]):
			return {}
	return _pick(d, fields)


# ------------------------------------------------------------------ СПИСОК ИГРОКОВ
## u8 n + n × (u8 slot, u32 peer, s64 uid, u16 look, u8 len, ник UTF-8, u8 m, m байт рисунка,
## u8 нитки света, u8 блестящие нитки, u8 m2, m2 байт наряда работникам, u16 метка хозяина,
## u8 m3, m3 байт шапки, u8 k, k знаков метки).
## list — массив {slot, peer, uid, look, nick, chest, light, shine, crew, otag, hat, tag}. Рисунок из
## ателье (PROTO 83): в списке — Atelier.pack, m = 0 (нет) или Atelier.WIRE_BYTES; в словаре —
## запись Atelier.encode, как в профиле и в приветствии. Нитки света на рисунке (PROTO 103) —
## маска Atelier.light_bit, блестящие (PROTO 154) — Atelier.shine_bit. Наряд работникам (PROTO
## 157) — как рисунок, m2 = 0 или WIRE_BYTES; метка хозяина otag — Chest.owner_tag(uid), та же,
## что постройки шлют в net_state (0xFFFF — нет): по ней клиент узнаёт хозяина работника, не
## зная его uid. Шапка (PROTO 158) — Atelier.pack_hat, m3 = 0 или Atelier.HAT_WIRE_BYTES; в словаре —
## запись Atelier.encode_hat. Метка игрока (PROTO 96, PlayerTag): k = 0 (нет) или PlayerTag.LEN.

static func encode_roster(list: Array) -> PackedByteArray:
	var s: StreamPeerBuffer = StreamPeerBuffer.new()
	s.put_u8(mini(list.size(), 255))
	for i in mini(list.size(), 255):
		var e: Dictionary = list[i]
		s.put_u8(int(e.get("slot", 0)) & 0xFF)
		s.put_u32(int(e.get("peer", 0)) & 0xFFFFFFFF)
		s.put_64(int(e.get("uid", 0)))
		s.put_u16(int(e.get("look", 0)) & 0xFFFF)
		_put_str8(s, String(e.get("nick", "")))
		var stitch: PackedByteArray = Atelier.pack(Atelier.decode(String(e.get("chest", ""))))
		s.put_u8(stitch.size())
		if not stitch.is_empty():
			s.put_data(stitch)
		s.put_u8(Atelier.light_clean(int(e.get("light", 0))))
		s.put_u8(Atelier.shine_clean(int(e.get("shine", 0))))
		var crew: PackedByteArray = Atelier.pack(Atelier.decode(String(e.get("crew", ""))))
		s.put_u8(crew.size())
		if not crew.is_empty():
			s.put_data(crew)
		s.put_u16(int(e.get("otag", 0xFFFF)) & 0xFFFF)
		var hat: PackedByteArray = Atelier.pack_hat(Atelier.decode_hat(String(e.get("hat", ""))))
		s.put_u8(hat.size())
		if not hat.is_empty():
			s.put_data(hat)
		var tag: String = String(e.get("tag", ""))
		_put_str8(s, tag if PlayerTag.valid(tag) else "")
	return s.data_array


## null — если байты битые.
static func decode_roster(b: PackedByteArray):
	var s: StreamPeerBuffer = _reader(b)
	if s.get_available_bytes() < 1:
		return null
	var n: int = s.get_u8()
	var out: Array = []
	for i in n:
		if s.get_available_bytes() < 17:
			return null
		var e: Dictionary = {}
		e["slot"] = s.get_u8()
		e["peer"] = s.get_u32()
		e["uid"] = s.get_64()
		e["look"] = s.get_u16()
		var nick = _get_str8(s)
		if nick == null:
			return null
		e["nick"] = nick
		if s.get_available_bytes() < 1:
			return null
		var m: int = s.get_u8()
		if (m != 0 and m != Atelier.WIRE_BYTES) or s.get_available_bytes() < m + 2:
			return null
		e["chest"] = Atelier.encode(Atelier.unpack(s.get_data(m)[1])) if m > 0 else ""
		e["light"] = Atelier.light_clean(s.get_u8())
		e["shine"] = Atelier.shine_clean(s.get_u8())
		if s.get_available_bytes() < 1:
			return null
		var m2: int = s.get_u8()
		if (m2 != 0 and m2 != Atelier.WIRE_BYTES) or s.get_available_bytes() < m2 + 2:
			return null
		e["crew"] = Atelier.encode(Atelier.unpack(s.get_data(m2)[1])) if m2 > 0 else ""
		e["otag"] = s.get_u16()
		if s.get_available_bytes() < 1:
			return null
		var m3: int = s.get_u8()
		if (m3 != 0 and m3 != Atelier.HAT_WIRE_BYTES) or s.get_available_bytes() < m3 + 1:
			return null
		e["hat"] = Atelier.encode_hat(Atelier.unpack_hat(s.get_data(m3)[1])) if m3 > 0 else ""
		var tag = _get_str8(s)
		if tag == null or (String(tag) != "" and not PlayerTag.valid(String(tag))):
			return null
		e["tag"] = String(tag)
		out.append(e)
	return out if s.get_available_bytes() == 0 else null


# ------------------------------------------------------------------ СНИМОК МИРА ЧАСТЯМИ (SnapFeed)
## Просьба клиента: u16 want (номер просьбы), u8 1 — «всё получено», u32 after + 1 (0 — ни одной
## части ещё нет), u16 сколько частей, битовая карта полученных.
## Часть хоста: u16 want, u32 after (номер последнего кадра каналов 0 и 2 до снимка), u16 номер части,
## u16 сколько частей, u32 размер снимка, байты.

const SNAP_ASK_HEAD: int = 9
const SNAP_PART_HEAD: int = 14
## Больше частей не бывает: снимок до 9 МБ (настоящие — десятки и сотни КБ).
const SNAP_PARTS_MAX: int = 8192


static func encode_snap_ask(want: int, after: int, parts: int, have: PackedByteArray, done: bool) -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	out.resize(SNAP_ASK_HEAD)
	out.encode_u16(0, want & 0xFFFF)
	out.encode_u8(2, 1 if done else 0)
	out.encode_u32(3, (after + 1) & 0xFFFFFFFF)
	out.encode_u16(7, parts)
	out.append_array(have)
	return out


## {want, done, after, parts, have} или {} у битого.
static func decode_snap_ask(b: PackedByteArray) -> Dictionary:
	if b.size() < SNAP_ASK_HEAD:
		return {}
	var parts: int = b.decode_u16(7)
	if parts > SNAP_PARTS_MAX or b.size() != SNAP_ASK_HEAD + (parts + 7) / 8:
		return {}
	return {"want": b.decode_u16(0), "done": b.decode_u8(2) == 1, "after": b.decode_u32(3) - 1,
			"parts": parts, "have": b.slice(SNAP_ASK_HEAD)}


static func encode_snap_part(want: int, after: int, i: int, parts: int, size: int, data: PackedByteArray) -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	out.resize(SNAP_PART_HEAD)
	out.encode_u16(0, want & 0xFFFF)
	out.encode_u32(2, after & 0xFFFFFFFF)
	out.encode_u16(6, i)
	out.encode_u16(8, parts)
	out.encode_u32(10, size)
	out.append_array(data)
	return out


## {want, after, i, parts, size, data} или {} у битого.
static func decode_snap_part(b: PackedByteArray) -> Dictionary:
	if b.size() <= SNAP_PART_HEAD:
		return {}
	var i: int = b.decode_u16(6)
	var parts: int = b.decode_u16(8)
	if parts == 0 or parts > SNAP_PARTS_MAX or i >= parts:
		return {}
	return {"want": b.decode_u16(0), "after": b.decode_u32(2), "i": i, "parts": parts,
			"size": b.decode_u32(10), "data": b.slice(SNAP_PART_HEAD)}


# ------------------------------------------------------------------ МИР: ТАЙЛЫ И ВОДА
## u16 n + n × u32 (idx << 8 | значение). idx — до 24 бит (мир 640×180 = 115 200).

static func encode_cells(idx: PackedInt32Array, val: PackedByteArray) -> PackedByteArray:
	var n: int = mini(mini(idx.size(), val.size()), 0xFFFF)
	var out: PackedByteArray = PackedByteArray()
	out.resize(2 + 4 * n)
	out.encode_u16(0, n)
	for i in n:
		out.encode_u32(2 + 4 * i, ((idx[i] & 0xFFFFFF) << 8) | (val[i] & 0xFF))
	return out


## {idx: PackedInt32Array, val: PackedByteArray} или {} у битого.
static func decode_cells(b: PackedByteArray) -> Dictionary:
	if b.size() < 2:
		return {}
	var n: int = b.decode_u16(0)
	if b.size() != 2 + 4 * n:
		return {}
	var idx: PackedInt32Array = PackedInt32Array()
	var val: PackedByteArray = PackedByteArray()
	idx.resize(n)
	val.resize(n)
	for i in n:
		var w: int = b.decode_u32(2 + 4 * i)
		idx[i] = w >> 8
		val[i] = w & 0xFF
	return {"idx": idx, "val": val}


# ------------------------------------------------------------------ МАШИНЫ
## MACHINE_ADD — var_to_bytes(save_state()); MACHINE_DEL — u32 клетка;
## MACHINES — u16 n + n × (u32 клетка, u8 длина, net_state).

static func encode_machine_add(state: Dictionary) -> PackedByteArray:
	return var_to_bytes(state)


static func decode_machine_add(b: PackedByteArray):
	var v = bytes_to_var(b) if b.size() >= 4 else null
	return v if typeof(v) == TYPE_DICTIONARY else null


static func encode_u32(v: int) -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	out.resize(4)
	out.encode_u32(0, v & 0xFFFFFFFF)
	return out


## -1 у битого.
static func decode_u32(b: PackedByteArray) -> int:
	return b.decode_u32(0) if b.size() == 4 else -1


## list — массив [клетка: int, net_state: PackedByteArray (≤ 255 Б)].
static func encode_machines(list: Array) -> PackedByteArray:
	var s: StreamPeerBuffer = StreamPeerBuffer.new()
	var n: int = mini(list.size(), 0xFFFF)
	s.put_u16(n)
	for i in n:
		var st: PackedByteArray = list[i][1]
		var len: int = mini(st.size(), 255)
		s.put_u32(int(list[i][0]))
		s.put_u8(len)
		s.put_data(st.slice(0, len))
	return s.data_array


static func decode_machines(b: PackedByteArray):
	var s: StreamPeerBuffer = _reader(b)
	if s.get_available_bytes() < 2:
		return null
	var n: int = s.get_u16()
	var out: Array = []
	for i in n:
		if s.get_available_bytes() < 5:
			return null
		var cell: int = s.get_u32()
		var len: int = s.get_u8()
		if s.get_available_bytes() < len:
			return null
		var r: Array = s.get_data(len)
		out.append([cell, r[1] as PackedByteArray])
	return out if s.get_available_bytes() == 0 else null


# ------------------------------------------------------------------ СУЩНОСТИ
## SPAWN — u8 вид, u16 id, var_to_bytes(данные появления); DESPAWN — u8 вид, u16 id.

static func encode_spawn(kind: int, id: int, data: Dictionary) -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	out.resize(3)
	out.encode_u8(0, kind & 0xFF)
	out.encode_u16(1, id & 0xFFFF)
	out.append_array(var_to_bytes(data))
	return out


static func decode_spawn(b: PackedByteArray) -> Dictionary:
	if b.size() < 7:
		return {}
	var v = bytes_to_var(b.slice(3))
	if typeof(v) != TYPE_DICTIONARY:
		return {}
	return {"kind": b.decode_u8(0), "id": b.decode_u16(1), "data": v}


static func encode_despawn(kind: int, id: int) -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	out.resize(3)
	out.encode_u8(0, kind & 0xFF)
	out.encode_u16(1, id & 0xFFFF)
	return out


static func decode_despawn(b: PackedByteArray) -> Dictionary:
	if b.size() != 3:
		return {}
	return {"kind": b.decode_u8(0), "id": b.decode_u16(1)}


# ------------------------------------------------------------------ СОСТОЯНИЕ 20 Гц
## u16 tick, u8 nP + nP × 21, u8 nF + nF × 12, u8 nI + nI × 8.
##
## Игрок (21 Б): slot u8 · x,y u16 · vx,vy s16 (px/с) · флаги u8 (PF_*) · hp u8 (доля) ·
##   клетка копки u24 (NO_CELL — нет) · прогресс копки u8 · предмет в руке u8 ·
##   фаза шага u8 · шум u8 · флаги-2 u8 (PF2_*: элитры) · форма u8 (FORM_MASK: мышка) ·
##   дом u8 (HOUSE_*: в каком доме в гостях).
## Фантом (12 Б): id u16 · x,y u16 · vx,vy s8 (/16) · вид(3)|состояние(2)<<3|
##   facing_left<<5|frozen<<6|stunned<<7 · hp u8 (доля) · оглушение u8 (×20) · флаги u8.
## Предмет в полёте (8 Б): id u16 · x,y u16 · vx,vy s8 (/16).

static func encode_state(tick: int, players: Array, phantoms: Array, items: Array) -> PackedByteArray:
	return encode_state_for_peer(encode_state_players(tick, players), phantoms, items)


## Заголовок и строки игроков одинаковы для всех получателей данного такта.
static func encode_state_players(tick: int, players: Array) -> PackedByteArray:
	var np: int = mini(players.size(), 255)
	var out: PackedByteArray = PackedByteArray()
	out.resize(3 + np * PLAYER_BYTES)
	out.encode_u16(0, tick & 0xFFFF)
	out.encode_u8(2, np)
	var o: int = 3
	for i in np:
		_put_player(out, o, players[i])
		o += PLAYER_BYTES
	return out


static func encode_state_for_peer(players: PackedByteArray, phantoms: Array, items: Array) -> PackedByteArray:
	var nf: int = mini(phantoms.size(), 255)
	var ni: int = mini(items.size(), 255)
	var out: PackedByteArray = players.duplicate()
	var o: int = out.size()
	out.resize(o + 2 + nf * PHANTOM_BYTES + ni * ITEM_BYTES)
	out.encode_u8(o, nf)
	o += 1
	for i in nf:
		_put_phantom(out, o, phantoms[i])
		o += PHANTOM_BYTES
	out.encode_u8(o, ni)
	o += 1
	for i in ni:
		_put_item(out, o, items[i])
		o += ITEM_BYTES
	return out


## {tick, players, phantoms, items} или {} у битого.
static func decode_state(b: PackedByteArray) -> Dictionary:
	if b.size() < 5:
		return {}
	var o: int = 2
	var np: int = b.decode_u8(o)
	o += 1
	if b.size() < o + np * PLAYER_BYTES + 2:
		return {}
	var players: Array = []
	for i in np:
		players.append(_get_player(b, o))
		o += PLAYER_BYTES
	var nf: int = b.decode_u8(o)
	o += 1
	if b.size() < o + nf * PHANTOM_BYTES + 1:
		return {}
	var phantoms: Array = []
	for i in nf:
		phantoms.append(_get_phantom(b, o))
		o += PHANTOM_BYTES
	var ni: int = b.decode_u8(o)
	o += 1
	if b.size() != o + ni * ITEM_BYTES:
		return {}
	var items: Array = []
	for i in ni:
		items.append(_get_item(b, o))
		o += ITEM_BYTES
	return {"tick": b.decode_u16(0), "players": players, "phantoms": phantoms, "items": items}


static func _put_player(out: PackedByteArray, o: int, p: Dictionary) -> void:
	var pos: Vector2 = p.get("pos", Vector2.ZERO)
	var vel: Vector2 = p.get("vel", Vector2.ZERO)
	out.encode_u8(o, int(p.get("slot", 0)) & 0xFF)
	out.encode_u16(o + 1, pos_u16(pos.x))
	out.encode_u16(o + 3, pos_u16(pos.y))
	out.encode_s16(o + 5, clampi(roundi(vel.x), -32768, 32767))
	out.encode_s16(o + 7, clampi(roundi(vel.y), -32768, 32767))
	out.encode_u8(o + 9, int(p.get("flags", 0)) & 0xFF)
	out.encode_u8(o + 10, frac_u8(float(p.get("hp", 1.0))))
	var cell: int = int(p.get("mine_cell", NO_CELL))
	if cell < 0 or cell > NO_CELL:
		cell = NO_CELL
	out.encode_u16(o + 11, cell & 0xFFFF)
	out.encode_u8(o + 13, (cell >> 16) & 0xFF)
	out.encode_u8(o + 14, frac_u8(float(p.get("mine", 0.0))))
	out.encode_u8(o + 15, int(p.get("held", 0)) & 0xFF)
	out.encode_u8(o + 16, frac_u8(float(p.get("anim", 0.0))))
	out.encode_u8(o + 17, clampi(roundi(float(p.get("noise", 0.0))), 0, 255))
	out.encode_u8(o + 18, int(p.get("flags2", 0)) & 0xFF)
	out.encode_u8(o + 19, int(p.get("form", 0)) & FORM_WIRE)
	out.encode_u8(o + 20, int(p.get("house", HOUSE_NONE)) & 0xFF)


static func _get_player(b: PackedByteArray, o: int) -> Dictionary:
	return {
		"slot": b.decode_u8(o),
		"pos": Vector2(u16_pos(b.decode_u16(o + 1)), u16_pos(b.decode_u16(o + 3))),
		"vel": Vector2(b.decode_s16(o + 5), b.decode_s16(o + 7)),
		"flags": b.decode_u8(o + 9),
		"hp": u8_frac(b.decode_u8(o + 10)),
		"mine_cell": b.decode_u16(o + 11) | (b.decode_u8(o + 13) << 16),
		"mine": u8_frac(b.decode_u8(o + 14)),
		"held": b.decode_u8(o + 15),
		"anim": u8_frac(b.decode_u8(o + 16)),
		"noise": float(b.decode_u8(o + 17)),
		"flags2": b.decode_u8(o + 18),
		"form": b.decode_u8(o + 19) & FORM_WIRE,
		"house": b.decode_u8(o + 20),
	}


static func _put_phantom(out: PackedByteArray, o: int, f: Dictionary) -> void:
	var pos: Vector2 = f.get("pos", Vector2.ZERO)
	var vel: Vector2 = f.get("vel", Vector2.ZERO)
	out.encode_u16(o, int(f.get("id", 0)) & 0xFFFF)
	out.encode_u16(o + 2, pos_u16(pos.x))
	out.encode_u16(o + 4, pos_u16(pos.y))
	out.encode_s8(o + 6, vel_s8(vel.x))
	out.encode_s8(o + 7, vel_s8(vel.y))
	var bits: int = (int(f.get("kind", 0)) & 7) | ((int(f.get("state", 0)) & 3) << 3)
	if bool(f.get("facing_left", false)):
		bits |= 32
	if bool(f.get("frozen", false)):
		bits |= 64
	if bool(f.get("stunned", false)):
		bits |= 128
	out.encode_u8(o + 8, bits)
	out.encode_u8(o + 9, frac_u8(float(f.get("hp", 1.0))))
	out.encode_u8(o + 10, clampi(roundi(float(f.get("stun", 0.0)) * 20.0), 0, 255))
	out.encode_u8(o + 11, int(f.get("flags", 0)) & 0xFF)


static func _get_phantom(b: PackedByteArray, o: int) -> Dictionary:
	var bits: int = b.decode_u8(o + 8)
	return {
		"id": b.decode_u16(o),
		"pos": Vector2(u16_pos(b.decode_u16(o + 2)), u16_pos(b.decode_u16(o + 4))),
		"vel": Vector2(b.decode_s8(o + 6) * 16.0, b.decode_s8(o + 7) * 16.0),
		"kind": bits & 7,
		"state": (bits >> 3) & 3,
		"facing_left": (bits & 32) != 0,
		"frozen": (bits & 64) != 0,
		"stunned": (bits & 128) != 0,
		"hp": u8_frac(b.decode_u8(o + 9)),
		"stun": b.decode_u8(o + 10) / 20.0,
		"flags": b.decode_u8(o + 11),
	}


static func _put_item(out: PackedByteArray, o: int, it: Dictionary) -> void:
	var pos: Vector2 = it.get("pos", Vector2.ZERO)
	var vel: Vector2 = it.get("vel", Vector2.ZERO)
	out.encode_u16(o, int(it.get("id", 0)) & 0xFFFF)
	out.encode_u16(o + 2, pos_u16(pos.x))
	out.encode_u16(o + 4, pos_u16(pos.y))
	out.encode_s8(o + 6, vel_s8(vel.x))
	out.encode_s8(o + 7, vel_s8(vel.y))


static func _get_item(b: PackedByteArray, o: int) -> Dictionary:
	return {
		"id": b.decode_u16(o),
		"pos": Vector2(u16_pos(b.decode_u16(o + 2)), u16_pos(b.decode_u16(o + 4))),
		"vel": Vector2(b.decode_s8(o + 6) * 16.0, b.decode_s8(o + 7) * 16.0),
	}


# ------------------------------------------------------------------ СВОЙ ГЕРОЙ (OWN)
## hp u8 (доля) · флаги u8 (OF_*) · подарки u16 · emp_cd u8 (×20) · seq_ack u16 ·
## отдых u8 (усталость 0..100 в 7 битах, REST_BED — на лежанке) · форма u8 (FORM_MASK: мышка)
## [+ поправка позиции 2×u16, если OF_CORRECTION]. 9 или 13 Б.
## Подарки (поле gifts) — подарки рассвета героя (Perks.pack: пятнадцать бит маски и старший —
## «подарок ждёт выбора»). До PROTO 110 это был один байт — семь подарков и «ждёт» (в нём же
## когда-то шёл таймер укрытия в вентиляции, #705): восьмому подарку, «Огнеупорным усам»
## (#1045), места не хватило.

static func encode_own(d: Dictionary) -> PackedByteArray:
	var flags: int = int(d.get("flags", 0)) & 0xFF & ~OF_CORRECTION
	var has_corr: bool = d.has("correction")
	if has_corr:
		flags |= OF_CORRECTION
	var out: PackedByteArray = PackedByteArray()
	out.resize(OWN_BYTES + (4 if has_corr else 0))
	out.encode_u8(0, frac_u8(float(d.get("hp", 1.0))))
	out.encode_u8(1, flags)
	out.encode_u16(2, int(d.get("gifts", 0)) & 0xFFFF)
	out.encode_u8(4, clampi(roundi(float(d.get("emp_cd", 0.0)) * 20.0), 0, 255))
	out.encode_u16(5, int(d.get("seq_ack", 0)) & 0xFFFF)
	var rest: int = clampi(roundi(float(d.get("fatigue", 0.0))), 0, 100)
	if bool(d.get("bed", false)):
		rest |= REST_BED
	out.encode_u8(7, rest)
	out.encode_u8(8, int(d.get("form", 0)) & FORM_WIRE)
	if has_corr:
		var c: Vector2 = d["correction"]
		out.encode_u16(9, pos_u16(c.x))
		out.encode_u16(11, pos_u16(c.y))
	return out


static func decode_own(b: PackedByteArray) -> Dictionary:
	if b.size() != OWN_BYTES and b.size() != OWN_BYTES + 4:
		return {}
	var flags: int = b.decode_u8(1)
	var has_corr: bool = (flags & OF_CORRECTION) != 0
	if has_corr != (b.size() == OWN_BYTES + 4):
		return {}
	var d: Dictionary = {
		"hp": u8_frac(b.decode_u8(0)),
		"flags": flags & ~OF_CORRECTION,
		"gifts": b.decode_u16(2),
		"emp_cd": b.decode_u8(4) / 20.0,
		"seq_ack": b.decode_u16(5),
		"fatigue": float(b.decode_u8(7) & 0x7F),
		"bed": (b.decode_u8(7) & REST_BED) != 0,
		"form": b.decode_u8(8) & FORM_WIRE,
	}
	if has_corr:
		d["correction"] = Vector2(u16_pos(b.decode_u16(9)), u16_pos(b.decode_u16(11)))
	return d


# ------------------------------------------------------------------ ВВОД КЛИЕНТА (26 Б)
## seq u16 · клавиши u32 (KEY_BITS 0–12, BIT_LMB 13, BIT_RMB 14, BIT_WINDOW 15, KEY_BITS_HI
## с 16: F) · мышь 2×u16 ·
## слот u8 · счётчики нажатий E/Q/V/G по 4 бита (u16; V свободна) · позиция 2×f32 ·
## скорость 2×s16 · флаги u8 (1 — facing_left, 2 — on_ground).

static func encode_input(d: Dictionary) -> PackedByteArray:
	var mouse: Vector2 = d.get("mouse", Vector2.ZERO)
	var pos: Vector2 = d.get("pos", Vector2.ZERO)
	var vel: Vector2 = d.get("vel", Vector2.ZERO)
	var out: PackedByteArray = PackedByteArray()
	out.resize(INPUT_BYTES)
	out.encode_u16(0, int(d.get("seq", 0)) & 0xFFFF)
	out.encode_u32(2, int(d.get("keys", 0)) & 0xFFFFFFFF)
	out.encode_u16(6, pos_u16(mouse.x))
	out.encode_u16(8, pos_u16(mouse.y))
	out.encode_u8(10, int(d.get("slot", 0)) & 0xFF)
	out.encode_u16(11, int(d.get("presses", 0)) & 0xFFFF)
	out.encode_float(13, pos.x)
	out.encode_float(17, pos.y)
	out.encode_s16(21, clampi(roundi(vel.x), -32768, 32767))
	out.encode_s16(23, clampi(roundi(vel.y), -32768, 32767))
	out.encode_u8(25, int(d.get("flags", 0)) & 0xFF)
	return out


static func decode_input(b: PackedByteArray) -> Dictionary:
	if b.size() != INPUT_BYTES:
		return {}
	return {
		"seq": b.decode_u16(0),
		"keys": b.decode_u32(2),
		"mouse": Vector2(u16_pos(b.decode_u16(6)), u16_pos(b.decode_u16(8))),
		"slot": b.decode_u8(10),
		"presses": b.decode_u16(11),
		"pos": Vector2(b.decode_float(13), b.decode_float(17)),
		"vel": Vector2(b.decode_s16(21), b.decode_s16(23)),
		"flags": b.decode_u8(25),
	}


## Бит клавиши в маске ввода (-1 — клавиша по сети не ходит).
static func key_bit(code: int) -> int:
	var i: int = KEY_BITS.find(code)
	if i >= 0:
		return i
	i = KEY_BITS_HI.find(code)
	return KEY_BITS_HI_FROM + i if i >= 0 else -1


## Маска клавиш из словаря {код: нажата} шва ввода Player (keys/mouse_buttons).
static func keys_mask(keys: Dictionary, buttons: Dictionary = {}, window_open: bool = false,
		inside: bool = false, small: bool = false) -> int:
	var m: int = 1 << BIT_INSIDE if inside else 0
	if small:
		m |= 1 << BIT_SMALL
	for code in keys:
		var bit: int = key_bit(int(code))
		if bit >= 0 and bool(keys[code]):
			m |= 1 << bit
	if bool(buttons.get(MOUSE_BUTTON_LEFT, false)):
		m |= 1 << BIT_LMB
	if bool(buttons.get(MOUSE_BUTTON_RIGHT, false)):
		m |= 1 << BIT_RMB
	if window_open:
		m |= 1 << BIT_WINDOW
	return m


## Обратно в шов ввода Player.test_input: {keys, mouse_buttons}.
static func mask_to_input(mask: int) -> Dictionary:
	var keys: Dictionary = {}
	for i in KEY_BITS.size():
		keys[KEY_BITS[i]] = (mask & (1 << i)) != 0
	for i in KEY_BITS_HI.size():
		keys[KEY_BITS_HI[i]] = (mask & (1 << (KEY_BITS_HI_FROM + i))) != 0
	return {"keys": keys, "mouse_buttons": {
		MOUSE_BUTTON_LEFT: (mask & (1 << BIT_LMB)) != 0,
		MOUSE_BUTTON_RIGHT: (mask & (1 << BIT_RMB)) != 0,
	}}


## Счётчик нажатий i (0 — E, 1 — Q, 2 — V, 3 — G) по 4 бита: фронт не теряется
## при потере пакета — хост сравнивает с прошлым значением.
static func presses_get(presses: int, i: int) -> int:
	return (presses >> (4 * i)) & 0xF


static func presses_bump(presses: int, i: int) -> int:
	var v: int = (presses_get(presses, i) + 1) & 0xF
	return (presses & ~(0xF << (4 * i))) | (v << (4 * i))


# ------------------------------------------------------------------ ГЛОБАЛЬНОЕ (1 Гц)
## time f32 · смена u16 · состояние u8 · поручение города u16 (CityBoard.net_bits: счёт
## выполненных и бит «сегодняшнее выполнено»; до PROTO 108 — заглушка 0 снятого счётчика данных)
## · этап u8 · релей u8 + f32 · задания 2×u8 · угроза u8 + f32 · браун-аут u8 ·
## hash мира u32 · game_time f32 · дуги ядра u8 · клетка ядра u32 (idx, нет ядра —
## 0xFFFFFFFF) · передачи u16 · метка базы 2×u16 (0xFFFF — метки нет).
## 56 Б (#316, PROTO 27). Хвост налёта — 14 Б после 42 Б #315:
## фаза u8, номер u16, цель 2×u16, награда u16, pad u8, остаток f32.
## Задание дня u16 (DailyTask.net_bits: номер задания + 1, «выполнено», счёт) — 58 Б, PROTO 121.
## Пушок-сосед u8 на месте pad после награды налёта (Game.neighbour_state: 0–2) — PROTO 151.

const GLOBAL_BYTES: int = 61


static func encode_global(d: Dictionary) -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	out.resize(GLOBAL_BYTES)
	out.encode_float(0, float(d.get("time", 0.0)))
	out.encode_u16(4, clampi(int(d.get("day", 0)), 0, 0xFFFF))
	out.encode_u8(6, int(d.get("state", 0)) & 0xFF)
	out.encode_u16(7, clampi(int(d.get("city", 0)), 0, 0xFFFF))
	out.encode_u8(9, int(d.get("stage", 0)) & 0xFF)
	out.encode_u8(10, 1 if bool(d.get("relay_active", false)) else 0)
	out.encode_float(11, float(d.get("relay_timer", 0.0)))
	out.encode_u8(15, clampi(int(d.get("tasks_done", 0)), 0, 255))
	out.encode_u8(16, clampi(int(d.get("tasks_total", 0)), 0, 255))
	out.encode_u8(17, int(d.get("threat", 0)) & 0xFF)
	out.encode_float(18, float(d.get("threat_budget", 0.0)))
	out.encode_u8(22, 1 if bool(d.get("brownout", false)) else 0)
	out.encode_u32(23, int(d.get("hash", 0)) & 0xFFFFFFFF)
	out.encode_float(27, float(d.get("game_time", 0.0)))
	out.encode_u8(31, int(d.get("core_arcs", 0)) & 0x7F)
	var cc: Vector2i = d.get("core_cell", Vector2i(-1, -1))
	var idx: int = 0xFFFFFFFF
	if cc.x >= 0 and cc.y >= 0:
		idx = cell_idx(cc)
	out.encode_u32(32, idx)
	out.encode_u16(36, clampi(int(d.get("signal_sends", 0)), 0, 0xFFFF))
	var mark: Vector2i = d.get("base_mark", Vector2i(-1, -1))
	var set: bool = bool(d.get("base_mark_set", false)) and mark.x >= 0 and mark.y >= 0
	out.encode_u16(38, clampi(mark.x, 0, 0xFFFF) if set else 0xFFFF)
	out.encode_u16(40, clampi(mark.y, 0, 0xFFFF) if set else 0xFFFF)
	# Налёт (#316, PROTO 27): фаза u8, номер u16, цель 2×u16 (0xFFFF — нет),
	# id награды u16, остаток f32. Хост считает, клиент только показывает.
	out.encode_u8(42, int(d.get("raid_phase", 0)) & 0xFF)
	out.encode_u16(43, clampi(int(d.get("raid_number", 0)), 0, 0xFFFF))
	var rt: Vector2i = d.get("raid_target", Vector2i(-1, -1))
	var has_t: bool = rt.x >= 0 and rt.y >= 0
	out.encode_u16(45, clampi(rt.x, 0, 0xFFFF) if has_t else 0xFFFF)
	out.encode_u16(47, clampi(rt.y, 0, 0xFFFF) if has_t else 0xFFFF)
	out.encode_u16(49, clampi(int(d.get("raid_reward_id", 0)), 0, 0xFFFF))
	# Пушок-сосед (ADR-012, этап Д3б): первое задание мира — байт, что был пустым.
	out.encode_u8(51, clampi(int(d.get("neighbour", 0)), 0, 0xFF))
	out.encode_float(52, float(d.get("raid_remain", 0.0)))
	# Задание дня (ADR-023, § 8): общее, считает хост.
	out.encode_u16(56, clampi(int(d.get("daily", 0)), 0, 0xFFFF))
	# PROTO 161. Реально пережитые ночи, пропуск после гибели и выплата этому герою.
	out.encode_u16(58, clampi(int(d.get("nights", 0)), 0, 0xFFFF))
	out.encode_u8(60, (128 if d.get("skipped", false) else 0) | clampi(int(d.get("bonus", 0)), 0, 127))
	return out


static func decode_global(b: PackedByteArray) -> Dictionary:
	if b.size() != GLOBAL_BYTES:
		return {}
	return {
		"time": b.decode_float(0), "day": b.decode_u16(4), "state": b.decode_u8(6),
		"city": b.decode_u16(7), "stage": b.decode_u8(9), "relay_active": b.decode_u8(10) != 0,
		"relay_timer": b.decode_float(11), "tasks_done": b.decode_u8(15),
		"tasks_total": b.decode_u8(16), "threat": b.decode_u8(17),
		"threat_budget": b.decode_float(18), "brownout": b.decode_u8(22) != 0,
		"hash": b.decode_u32(23), "game_time": b.decode_float(27),
		"core_arcs": b.decode_u8(31) & 0x7F, "core_cell": _cell_or_none(b.decode_u32(32)),
		"signal_sends": b.decode_u16(36),
		"base_mark": _mark_cell(b.decode_u16(38), b.decode_u16(40)),
		"base_mark_set": b.decode_u16(38) != 0xFFFF,
		"raid_phase": b.decode_u8(42),
		"raid_number": b.decode_u16(43),
		"raid_target": _mark_cell(b.decode_u16(45), b.decode_u16(47)),
		"raid_reward_id": b.decode_u16(49),
		"neighbour": b.decode_u8(51),
		"raid_remain": b.decode_float(52),
		"daily": b.decode_u16(56),
		"nights": b.decode_u16(58), "skipped": (b[60] & 128) != 0, "bonus": b[60] & 127,
	}


# ------------------------------------------------------------------ СОБЫТИЯ
## u8 тип (Ev) · координата 2×u16 · аргументы:
##   SOUND — id звука u8, громкость s8 (дБ), тон u8 (×100);
##   NOTIFY — u16 длина + текст UTF-8 + цвет u32 (RGBA8);
##   FX — вид u8 (Fx) + u8 аргумент; у атомной волны далее до 80 переносов (каждый 5 Б);
##   HIT — удар по своему герою (владельцу, канал 2): отбрасывание 2×s16 (px/с) +
##         оглушение u8 (×100 с) — MP-D;
##   RENT — срок проката владельцу героя (канал 2): снаряжение u8 (номер в
##         SkiRental.GEAR) + остаток u16, с (0 — прокат забрал снаряжение);
##   THREAD — нитка света вшита, владельцу героя (канал 2): номер нитки u8 (Atelier).

static func encode_event(type: int, pos: Vector2, args: PackedByteArray) -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	out.resize(5)
	out.encode_u8(0, type & 0xFF)
	out.encode_u16(1, pos_u16(pos.x))
	out.encode_u16(3, pos_u16(pos.y))
	out.append_array(args)
	return out


static func encode_sound(pos: Vector2, sound_id: int, volume_db: float, pitch: float) -> PackedByteArray:
	var a: PackedByteArray = PackedByteArray()
	a.resize(3)
	a.encode_u8(0, sound_id & 0xFF)
	a.encode_s8(1, clampi(roundi(volume_db), -128, 127))
	a.encode_u8(2, clampi(roundi(pitch * 100.0), 0, 255))
	return encode_event(Ev.SOUND, pos, a)


## icon — id предмета уведомления (0 — без картинки). Байт есть всегда (#171, PROTO 13):
## «Теперь можно сделать» едет с иконкой выхода, клиент без этого байта кадр не примет.
static func encode_notify(pos: Vector2, text: String, color: Color, icon: int = 0) -> PackedByteArray:
	var t: PackedByteArray = text.to_utf8_buffer()
	if t.size() > 0xFFFF:
		t = t.slice(0, 0xFFFF)
	var a: PackedByteArray = PackedByteArray()
	a.resize(2)
	a.encode_u16(0, t.size())
	a.append_array(t)
	var c: PackedByteArray = PackedByteArray()
	c.resize(5)
	c.encode_u32(0, color.to_rgba32())
	c.encode_u8(4, icon & 0xFF)
	a.append_array(c)
	return encode_event(Ev.NOTIFY, pos, a)


const BLAST_MOVE_BYTES: int = 5
const BLAST_ANIM_LIMIT: int = 80


static func encode_fx(pos: Vector2, kind: int, arg: int, rocks: PackedByteArray = PackedByteArray()) -> PackedByteArray:
	var args := PackedByteArray([kind & 0xFF, arg & 0xFF])
	args.append_array(rocks)
	return encode_event(Ev.FX, pos, args)


static func encode_hit(pos: Vector2, knock: Vector2, stun: float) -> PackedByteArray:
	var a: PackedByteArray = PackedByteArray()
	a.resize(5)
	a.encode_s16(0, clampi(roundi(knock.x), -32768, 32767))
	a.encode_s16(2, clampi(roundi(knock.y), -32768, 32767))
	a.encode_u8(4, clampi(roundi(stun * 100.0), 0, 255))
	return encode_event(Ev.HIT, pos, a)


## Рыбки (котячьи монетки, Shop) — владельцу героя (канал 2): u16 сколько. Кошелёк —
## в профиле клиента, хост его не видит.
static func encode_fish(pos: Vector2, n: int) -> PackedByteArray:
	var a: PackedByteArray = PackedByteArray()
	a.resize(2)
	a.encode_u16(0, clampi(n, 0, 0xFFFF))
	return encode_event(Ev.FISH, pos, a)


## Срок проката (docs/ski.md) — владельцу героя (канал 2): какое снаряжение и сколько
## секунд осталось. Срок ведёт хост; клиент между событиями тикает сам, для показа.
static func encode_rent(pos: Vector2, gear_index: int, sec: float) -> PackedByteArray:
	var a: PackedByteArray = PackedByteArray()
	a.resize(3)
	a.encode_u8(0, clampi(gear_index, 0, 255))
	a.encode_u16(1, clampi(ceili(sec), 0, 0xFFFF))
	return encode_event(Ev.RENT, pos, a)


## Нитка света (LightThreads) — владельцу героя (канал 2): какая нитка вшита. Лепестки хост
## уже списал; нашивка — в профиле клиента, туда нитку пишет он сам.
static func encode_thread(pos: Vector2, kind: int) -> PackedByteArray:
	return encode_event(Ev.THREAD, pos, PackedByteArray([clampi(kind, 0, 255)]))


## Запись в альбом профиля — владельцу героя (канал 2): какой альбом и что в него записать.
## Альбомы лежат в профиле клиента, хост их не видит: записывает сам владелец. Первый такой
## альбом — книга рецептов (RecipeAlbum, ADR-029): value — номер края в Biomes.ORDER, где
## герой сварил зелье по рецепту мира. Второй — птичий альбом (BirdAlbum, ADR-025 § 11): value —
## номер края, чью птицу герой поймал сачком (превращение пером владелец пишет сам). ALBUM_CURE —
## не альбом, а такое же слово владельцу: из какой породы (номер в PotionMix.CURES) ему делать
## «Расколдунчик» (ADR-029 § 24).
const ALBUM_RECIPES: int = 1
const ALBUM_BIRDS: int = 2
const ALBUM_CURE: int = 3


static func encode_album(pos: Vector2, album: int, value: int) -> PackedByteArray:
	return encode_event(Ev.ALBUM, pos, PackedByteArray([clampi(album, 0, 255), clampi(value, 0, 255)]))


## Задачки заводного котика (ClockworkTasks) — владельцу героя (канал 2): u16, маска задачек,
## которые решил его пуск (бит — номер задачки). Счёт пуска ведёт хост; решённое лежит в
## профиле клиента, туда задачки пишет он сам — и сам говорит о них на своём языке.
static func encode_tasks(pos: Vector2, mask: int) -> PackedByteArray:
	var a: PackedByteArray = PackedByteArray()
	a.resize(2)
	a.encode_u16(0, mask & 0xFFFF)
	return encode_event(Ev.TASKS, pos, a)


## {type, pos, ...} или {} у битого.
static func decode_event(b: PackedByteArray) -> Dictionary:
	if b.size() < 5:
		return {}
	var d: Dictionary = {"type": b.decode_u8(0),
			"pos": Vector2(u16_pos(b.decode_u16(1)), u16_pos(b.decode_u16(3)))}
	var a: PackedByteArray = b.slice(5)
	match int(d["type"]):
		Ev.SOUND:
			if a.size() != 3:
				return {}
			d["sound"] = a.decode_u8(0)
			d["volume_db"] = float(a.decode_s8(1))
			d["pitch"] = a.decode_u8(2) / 100.0
		Ev.NOTIFY:
			if a.size() < 7:
				return {}
			var n: int = a.decode_u16(0)
			if a.size() != 2 + n + 5:
				return {}
			d["text"] = a.slice(2, 2 + n).get_string_from_utf8()
			d["color"] = Color.hex(a.decode_u32(2 + n))
			d["icon"] = a.decode_u8(2 + n + 4)
		Ev.FX:
			if a.size() < 2:
				return {}
			if a.size() > 2:
				var tail: int = a.size() - 2
				if a[0] != Fx.BLAST or (a[1] & 128) == 0 or tail % BLAST_MOVE_BYTES != 0 or tail > BLAST_MOVE_BYTES * BLAST_ANIM_LIMIT:
					return {}
				d["rocks"] = a.slice(2)
			d["kind"] = a[0]
			d["arg"] = a[1]
		Ev.HIT:
			if a.size() != 5:
				return {}
			d["knock"] = Vector2(a.decode_s16(0), a.decode_s16(2))
			d["stun"] = a.decode_u8(4) / 100.0
		Ev.FISH:
			if a.size() != 2:
				return {}
			d["fish"] = a.decode_u16(0)
		Ev.RENT:
			if a.size() != 3:
				return {}
			d["gear"] = a.decode_u8(0)
			d["sec"] = float(a.decode_u16(1))
		Ev.THREAD:
			if a.size() != 1:
				return {}
			d["thread"] = a.decode_u8(0)
		Ev.ALBUM:
			if a.size() != 2:
				return {}
			d["album"] = a.decode_u8(0)
			d["value"] = a.decode_u8(1)
		Ev.TASKS:
			if a.size() != 2:
				return {}
			d["tasks"] = a.decode_u16(0)
		_:
			d["args"] = a
	return d


# ------------------------------------------------------------------ ИНВЕНТАРЬ
## u8 n + n × (u8 id, u16 count) + u8 selected + u8 seen_n + seen_n × u8 id
## [+ u8 k + k × (u8 слот, u32 и u8 — ДНК)]. 36 слотов без seen — 111 Б (раньше 110:
## счётчика seen не было). Хвост seen (#171, PROTO 13) везёт уже виденное, даже если
## предмет потрачен. Хвост памяти (ADR-019 § 4.6, PROTO 126) — только если в слотах есть
## семечко, которое помнит дерево (ItemStack.dna). slots — [id, count] или [id, count, dna].

static func encode_inv(slots: Array, selected: int, seen: Array = []) -> PackedByteArray:
	var n: int = mini(slots.size(), 255)
	var ids: PackedByteArray = PackedByteArray()
	for id in seen:
		var v: int = int(id) & 0xFF
		if v == 0 or ids.has(v):
			continue
		ids.append(v)
		if ids.size() >= 255:
			break
	var out: PackedByteArray = PackedByteArray()
	out.resize(3 + 3 * n + ids.size())
	out.encode_u8(0, n)
	for i in n:
		out.encode_u8(1 + 3 * i, int(slots[i][0]) & 0xFF)
		out.encode_u16(2 + 3 * i, clampi(int(slots[i][1]), 0, 0xFFFF))
	var at: int = 1 + 3 * n
	out.encode_u8(at, selected & 0xFF)
	out.encode_u8(at + 1, ids.size())
	for i in ids.size():
		out.encode_u8(at + 2 + i, ids[i])
	out.append_array(_dna_tail(slots, n))
	return out


static func decode_inv(b: PackedByteArray) -> Dictionary:
	if b.size() < 3:
		return {}
	var n: int = b.decode_u8(0)
	var at: int = 1 + 3 * n
	if b.size() < at + 2:
		return {}
	var seen_n: int = b.decode_u8(at + 1)
	var tail: int = at + 2 + seen_n
	if b.size() < tail:
		return {}
	var slots: Array = []
	for i in n:
		slots.append([b.decode_u8(1 + 3 * i), b.decode_u16(2 + 3 * i)])
	var seen: Array = []
	for i in seen_n:
		seen.append(b.decode_u8(at + 2 + i))
	if b.size() > tail and _read_dna_tail(b, tail, slots) != b.size():
		return {}
	return {"slots": slots, "selected": b.decode_u8(at), "seen": seen}


## Хвост памяти слотов (ItemStack.dna, PROTO 126): u8 k · k × (u8 слот · u32 младшие биты ДНК ·
## u8 старшие). Пусто — памяти ни у одного из первых n слотов нет.
const DNA_ROW: int = 6


static func _dna_tail(slots: Array, n: int) -> PackedByteArray:
	var rows: Array = []
	for i in mini(n, 255):
		var e: Array = slots[i]
		if e.size() > 2 and int(e[2]) > 0 and int(e[1]) > 0:
			rows.append([i, int(e[2])])
	if rows.is_empty():
		return PackedByteArray()
	var out: PackedByteArray = PackedByteArray()
	out.resize(1 + DNA_ROW * rows.size())
	out.encode_u8(0, rows.size())
	for k in rows.size():
		var dna: int = int(rows[k][1])
		out.encode_u8(1 + DNA_ROW * k, int(rows[k][0]))
		out.encode_u32(2 + DNA_ROW * k, dna & 0xFFFFFFFF)
		out.encode_u8(6 + DNA_ROW * k, (dna >> 32) & 0xFF)
	return out


## Прочесть хвост памяти с позиции at и дописать ДНК третьим полем слотов. Итог — позиция за
## хвостом; −1 — хвост битый (слот за пределами списка, не влезает).
static func _read_dna_tail(b: PackedByteArray, at: int, slots: Array) -> int:
	if b.size() < at + 1:
		return -1
	var k: int = b.decode_u8(at)
	var end: int = at + 1 + DNA_ROW * k
	if b.size() < end:
		return -1
	for r in k:
		var p: int = at + 1 + DNA_ROW * r
		var slot: int = b.decode_u8(p)
		if slot >= slots.size():
			return -1
		var dna: int = int(b.decode_u32(p + 1)) | (int(b.decode_u8(p + 5)) << 32)
		(slots[slot] as Array).append(dna)
	return end


# ------------------------------------------------------------------ КОМАНДЫ
## CMD — u8 команда · u16 номер запроса · аргументы;
## CMD_RESULT — u16 номер запроса · u8 ok · u16 длина + причина UTF-8 (не длиннее REASON_BYTES).
## Причина — ключ каталога или Tr.pack: на язык игрока её переводит клиент (ADR-013, Л3), а
## упакованная строка с шаблоном и подстановками бывает длиннее 255 байт прежней длины u8.
const REASON_BYTES: int = 2048

static func encode_cmd(op: int, req: int, args: PackedByteArray) -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	out.resize(3)
	out.encode_u8(0, op & 0xFF)
	out.encode_u16(1, req & 0xFFFF)
	out.append_array(args)
	return out


static func decode_cmd(b: PackedByteArray) -> Dictionary:
	if b.size() < 3:
		return {}
	return {"op": b.decode_u8(0), "req": b.decode_u16(1), "args": b.slice(3)}


static func encode_cmd_result(req: int, ok: bool, reason: String) -> PackedByteArray:
	var s: StreamPeerBuffer = StreamPeerBuffer.new()
	s.put_u16(req & 0xFFFF)
	s.put_u8(1 if ok else 0)
	_put_str16(s, reason, REASON_BYTES)
	return s.data_array


static func decode_cmd_result(b: PackedByteArray) -> Dictionary:
	var s: StreamPeerBuffer = _reader(b)
	if s.get_available_bytes() < 5:
		return {}
	var req: int = s.get_u16()
	var ok: bool = s.get_u8() != 0
	var reason = _get_str16(s, REASON_BYTES)
	if reason == null or s.get_available_bytes() != 0:
		return {}
	return {"req": req, "ok": ok, "reason": reason}


# ------------------------------------------------------------------ СТРОКА (харнесс, имена)

## u8 длина + UTF-8 (обрезается до 255 байт по границе символа).
static func encode_str8(text: String) -> PackedByteArray:
	var s: StreamPeerBuffer = StreamPeerBuffer.new()
	_put_str8(s, text)
	return s.data_array


static func decode_str8(b: PackedByteArray):
	var s: StreamPeerBuffer = _reader(b)
	var t = _get_str8(s)
	return t if t != null and s.get_available_bytes() == 0 else null


# ------------------------------------------------------------------ ЧИСЛА

static func pos_u16(px: float) -> int:
	return clampi(roundi(px * POS_SCALE), 0, 0xFFFF)


static func u16_pos(v: int) -> float:
	return float(v) / POS_SCALE


static func vel_s8(v: float) -> int:
	return clampi(roundi(v / 16.0), -128, 127)


static func frac_u8(f: float) -> int:
	return clampi(roundi(clampf(f, 0.0, 1.0) * 255.0), 0, 255)


static func u8_frac(v: int) -> float:
	return float(v) / 255.0


static func _reader(b: PackedByteArray) -> StreamPeerBuffer:
	var s: StreamPeerBuffer = StreamPeerBuffer.new()
	s.data_array = b
	return s


static func _put_str8(s: StreamPeerBuffer, text: String) -> void:
	var t: PackedByteArray = text.to_utf8_buffer()
	while t.size() > 255:
		text = text.substr(0, text.length() - 1)
		t = text.to_utf8_buffer()
	s.put_u8(t.size())
	s.put_data(t)


static func _get_str8(s: StreamPeerBuffer):
	if s.get_available_bytes() < 1:
		return null
	var n: int = s.get_u8()
	if s.get_available_bytes() < n:
		return null
	var r: Array = s.get_data(n)
	return (r[1] as PackedByteArray).get_string_from_utf8()


## u16 длина + UTF-8, не длиннее limit байт (обрезается по границе символа).
static func _put_str16(s: StreamPeerBuffer, text: String, limit: int) -> void:
	var t: PackedByteArray = text.to_utf8_buffer()
	while t.size() > limit:
		text = text.substr(0, text.length() - 1)
		t = text.to_utf8_buffer()
	s.put_u16(t.size())
	s.put_data(t)


static func _get_str16(s: StreamPeerBuffer, limit: int):
	if s.get_available_bytes() < 2:
		return null
	var n: int = s.get_u16()
	if n > limit or s.get_available_bytes() < n:
		return null
	var r: Array = s.get_data(n)
	return (r[1] as PackedByteArray).get_string_from_utf8()


# ------------------------------------------------------------------ СХЕМА

## Канонический набор всех сообщений: по одному образцу каждого. Хэш этих байтов
## (вместе с Msg, KEY_BITS и таблицами DB) хранит net_test: схема поменялась —
## поднимите Net.PROTO и обновите хэш.
static func schema_sample() -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	# i18n: нет — образцы кадров для хэша схемы (tools/net_test.gd): слова в них не для игрока
	var parts: Array = [
		encode_hello({"proto": 1, "build": "dev", "uid": 123456789012, "nick": "Аня", "look": 0x1234,
				"chest": "04400440414444444444444404444440004444000004400000000000", "light": 0x85, "shine": 0x15,
				"crew": "00066000000660006666666606666660006666000660066066000066",
				"hat": "60066006660660666666666666466466", "book": 0x06}),   # книга рецептов: Снег и Грибной лес (Т1)
		encode_welcome({"ok": true, "reason": "", "seed": 31337, "slot": 1,
				"session_name": "Экспедиция", "nick": "Аня 2", "mission": "siege", "biome": "snow"}),
		encode_rocket({"b": "snow", "rc": Vector2i(3, 4), "cd": 9.5}),
		encode_travel(31337, "snow"),
		encode_travel(0, "snow", 24652, ["kosmo.example.org:31337"], "Космосклон"),
		encode_roster([{"slot": 0, "peer": 1, "uid": -5, "look": 7, "nick": "Хост"},
				{"slot": 1, "peer": 2, "uid": 0, "look": 0x0240, "nick": "Аня",
				"chest": "04400440414444444444444404444440004444000004400000000000", "light": 0x85, "shine": 0x15,
				"crew": "00066000000660006666666606666660006666000660066066000066", "otag": 0x1234,
				"hat": "60066006660660666666666666466466", "tag": "0123456789ab"}]),
		encode_snap_ask(3, 70000, 9, PackedByteArray([0xFF, 0x01]), true),
		encode_snap_part(3, 70000, 8, 9, 8805, PackedByteArray([1, 2, 3])),
		encode_cells(PackedInt32Array([0, 115199]), PackedByteArray([3, 9])),
		encode_machine_add({"kind": "belt", "cell": Vector2i(3, 4)}),
		encode_u32(0x01020304),
		encode_machines([[77, PackedByteArray([1, 2, 3])]]),
		encode_spawn(2, 513, {"kind": "echo"}),
		encode_despawn(2, 513),
		encode_state(258, [{"slot": 1, "pos": Vector2(5000.25, 1400.5), "vel": Vector2(168, -305),
				"flags": PF_ON_GROUND | PF_SPRINT, "hp": 0.5, "mine_cell": 70000, "mine": 0.25,
				"held": 9, "anim": 0.75, "noise": 40.0, "form": 1, "house": 3}],
				[{"id": 17, "pos": Vector2(5123.5, 1402.25), "vel": Vector2(-64, 32), "kind": 3,
				"state": 2, "facing_left": true, "frozen": true, "stunned": false, "hp": 0.76,
				"stun": 1.5, "flags": 5}],
				[{"id": 300, "pos": Vector2(10.0, 20.0), "vel": Vector2(48, -96)}]),
		# Подарки героя — два байта (PROTO 110): в образце восьмой подарок и «подарок ждёт».
		# Форма героя — байт в конце OWN и строки игрока (PROTO 111): в образце мышка.
		encode_own({"hp": 0.9, "flags": 1, "gifts": 0x8085, "emp_cd": 4.0, "seq_ack": 999, "form": 1,
				"correction": Vector2(100.0, 200.0)}),
		encode_input({"seq": 65535, "keys": 0x5005, "mouse": Vector2(321.0, 654.0), "slot": 3,
				"presses": 0x4321, "pos": Vector2(5000.5, 1400.25), "vel": Vector2(-248, 520), "flags": 3}),
		encode_global({"time": 0.66, "day": 3, "state": 0, "city": 12, "stage": 2,
				"relay_active": true, "relay_timer": 90.5, "tasks_done": 2, "tasks_total": 5,
				"threat": 1, "threat_budget": 7.5, "brownout": true, "hash": 0xDEADBEEF, "game_time": 1234.5,
				"signal_sends": 2, "base_mark": Vector2i(12, 34), "base_mark_set": true, "raid_phase": 1, "raid_number": 2, "raid_target": Vector2i(8, 9), "raid_reward_id": 2, "raid_remain": 12.5,
				"daily": 0x0C45, "neighbour": 2}),
		encode_sound(Vector2(100, 200), 5, -6.0, 1.2),
		encode_notify(Vector2(0, 0), "Рядом нет вентиляции", Color(1.0, 0.5, 0.25), 0),
		encode_fx(Vector2(1, 2), 3, 4),
		encode_fx(Vector2(80, 112), Fx.BLAST, 128 | 7, PackedByteArray([254, 1, 5, 0, IDs.T.STONE])),
		encode_hit(Vector2(5, 6), Vector2(-120.0, -80.0), 0.12),
		encode_rent(Vector2(7, 8), 2, 600.0),
		encode_thread(Vector2(9, 10), 8),
		encode_album(Vector2(11, 12), ALBUM_RECIPES, 3),
		encode_tasks(Vector2(13, 14), 0x0805),
		encode_inv([[9, 99], [0, 0], [255, 65535]], 2, [9, 3]),
		encode_cmd(4, 77, PackedByteArray([1, 2])),
		encode_cmd_result(77, false, "далеко"),
		encode_str8("барьер"),
	]
	for p in parts:
		out.append_array(encode_u32((p as PackedByteArray).size()))
		out.append_array(p)
	out.append_array(var_to_bytes(Msg.keys()))
	out.append_array(var_to_bytes(Ev.keys()))
	out.append_array(var_to_bytes(KEY_BITS))
	out.append_array(var_to_bytes([POS_SCALE, WORLD_PX, WORLD_W_CELLS, BIT_LMB, BIT_RMB, BIT_WINDOW]))
	# MP-D (#89): звуки, FX, флаги ввода и эпоха поправки.
	out.append_array(var_to_bytes(SOUNDS))
	out.append_array(var_to_bytes(Fx.keys()))
	out.append_array(var_to_bytes([IF_FACING_LEFT, IF_ON_GROUND, IF_EPOCH_SHIFT, OF_EPOCH_SHIFT, PRESS_KEYS]))
	out.append_array(var_to_bytes([PF2_GLIDE, PF2_ELYTRA, IF_GLIDE]))   # элитры
	out.append_array(var_to_bytes([KEY_BITS_HI, KEY_BITS_HI_FROM, PF2_BOOST]))   # фейерверки
	out.append_array(var_to_bytes([OF_SLEEP, REST_BED, PF2_SLEEP, PF2_TIRED, OWN_BYTES]))   # усталость и сон
	out.append_array(var_to_bytes([PF_BIRD, OF_BIRD]))   # перо ночной птицы: герой птичка (ADR-025)
	out.append_array(var_to_bytes([FORM_MASK, PLAYER_BYTES]))   # мышиное зелье: байт формы (ADR-029)
	out.append_array(var_to_bytes([FORM_SHORT, FORM_WIRE]))   # брызги склянки зелья: чары (§ 19)
	out.append_array(var_to_bytes([FORM_HEAD_SHIFT, FORM_HEAD_MASK, ALBUM_CURE]))   # смесь зелий (§ 24)
	out.append_array(var_to_bytes([BIT_INSIDE, BIT_SMALL]))   # верхние биты маски ввода: в гостях, малое тело
	out.append_array(var_to_bytes([PF2_PICK_SHIFT, PF2_PICK_MASK]))   # кирка-коготь
	out.append_array(var_to_bytes([HOUSE_NONE, HOUSE_CABIN]))   # байт дома в строке игрока (#1044)
	out.append_array(encode_birds([{"id": 3, "pos": Vector2(2048.5, 600.25), "facing_left": true,
			"swoop": true, "hurt": false}]))   # ночные птицы
	out.append_array(encode_mobs([{"kind": 1, "id": 7, "pos": Vector2(1200.0, 640.5), "flags": 0x29},
			{"kind": 2, "id": 8, "pos": Vector2(1300.0, 1640.5), "flags": 0x0A}],
			[{"id": 9, "pos": Vector2(1180.25, 630.0), "vel": Vector2(-190.0, 12.0), "reflected": true, "stuck": false,
			"ball": true, "paint": 0xC6},
			{"id": 10, "pos": Vector2(1190.0, 620.0), "vel": Vector2(240.0, -90.0), "flask": true},
			{"id": 11, "pos": Vector2(1195.0, 610.0), "vel": Vector2(120.0, -200.0), "ball": true, "basket": true}]))   # мячик (#1047), склянка (#1058), баскетбольный мяч (#1533)
	# i18n: нет — образец кадра для хэша схемы
	out.append_array(encode_friends({"on": true, "mine": [[0x1234, "Борис"]], "me": [0x5678]}))   # друзья хозяйства (Ф2)
	out.append_array(schema_sample_phantoms())   # MP-F (#92)
	out.append_array(schema_sample_cat())   # #176: Msg.CAT
	out.append_array(encode_cat({}))   # пустой кадр — кота нет
	out.append_array(lobby_schema_sample())   # MP-H (#93)
	# MP-G (#91): команды InvOps, сундук, исследования.
	out.append_array(inv_schema_sample())
	out.append_array(coop_schema_sample())   # MP-I (#94)
	out.append_array(team_schema_sample())   # MP-J (#95)
	out.append_array(chat_schema_sample())   # чат (docs/chat.md)
	# i18n: нет — образец кадра для хэша схемы
	out.append_array(encode_mission({"id": "siege", "stage": 1, "stages": 2, "title": "Осада",
			"goals": [["Дожить до рассвета", 0, 1]], "hint": "Q — импульс", "result": 0,
			"rt": "", "rx": ""}))   # ADR-004
	return out


# ------------------------------------------------------------------ ИГРОКИ (MP-D, #89)

## Звуки EVENT.SOUND: id u8 — индекс здесь. Только дописывать в конец (иначе — PROTO).
const SOUNDS: Array = ["mine", "break", "place", "pickup", "craft", "place_machine", "hit",
		"alarm", "power", "step", "vent_hum", "turret_zap", "swarm", "doppel_whisper", "brownout",
		"siren", "cat_meow", "firework_whoosh", "firework_pop",
		"ski_swish", "ski_jump", "ski_land", "gondola_go", "gondola_bell", "coin", "fanfare",
		"boing",
		"blast"]

## Виды EVENT.FX (аргумент — в скобках). Только дописывать в конец.
enum Fx {
	NONE,
	CHIP_TILE,     ## крошка тайла в клетке точки (id тайла — цвет)
	CHIP_REPAIR,   ## крошка ремонта в клетке точки
	RING_EMP,      ## кольцо импульса Q (TrexRoar.FX_ARG — рык тирекса, MixSneeze.*_ARG — чих)
	SLASH,         ## удар по фантому
	FIREWORK,      ## салют: ракета вверх и разноцветный взрыв (сид цвета)
	FOUNTAIN,      ## фонтан желаний: вид события << 4 | цветов в чаше (VillageFountain.Ev)
	RUBBER,        ## отскок от резины: брызги из точки удара (куда отбросило — NetPlayers.RUBBER_PUSH)
	BLAST,         ## взрыв (ADR-035): радиус в клетках, старший бит — атомная бомба (Blast.on_fx)
	KNOCK,         ## «Кто стучит?»: состояние пролога и что показать (Knock.on_fx)
}

## Флаги пакета ввода (младшие биты u8): взгляд влево, на земле; биты 2–3 — эпоха
## поправки: клиент повторяет эпоху последней принятой поправки, хост до этого не
## верит позициям из пакетов (они отправлены до телепорта).
const IF_FACING_LEFT: int = 1
const IF_ON_GROUND: int = 2
const IF_EPOCH_SHIFT: int = 2
## Бит 4: владелец планирует на элитрах (биты 2–3 — эпоха).
const IF_GLIDE: int = 16
## Бит 5: владелец едет в гондоле канатки (хост считает седоков: гондола с седоком едет сама).
const IF_RIDE: int = 32
## Бит 6: владелец играет на сенсорном экране — хост называет ему кнопки телефона, а не
## клавиши («кнопка „Забрать“ внизу», а не «наведи и нажми X»). Старый клиент бит не
## ставит (подсказки как для клавиатуры), старый хост его не читает: PROTO не растёт.
const IF_TOUCH: int = 64
## Бит 7: у владельца хотбар в шесть ячеек (настройка «Хотбар: 6 / 10», на телефоне — по
## умолчанию), а не в десять. Хост ведёт границу хотбара прокси по нему: раньше она была
## хостова, и клиент с компьютера у хоста с телефона не мог взять в лапу ячейки 7–10 (слот
## обрезался до шестого), а клиент с телефона у хоста с компьютера терял при гибели десять
## ячеек вместо шести. Старый клиент бит не ставит — хост считает десять, как раньше;
## старый хост его не читает: PROTO не растёт. Свободных битов во флагах больше нет.
const IF_HOTBAR6: int = 128
## Эпоха поправки в флагах OWN (биты 5–6).
const OF_EPOCH_SHIFT: int = 5
## Счётчики нажатий пакета ввода по порядку (presses_get i): E, Q, V, G. Счётчик V
## свободен (см. KEY_BITS).
const PRESS_KEYS: Array = [KEY_E, KEY_Q, KEY_V, KEY_G]


## id звука по имени (−1 — по сети не ходит).
static func sound_id(name: String) -> int:
	return SOUNDS.find(name)


## Имя звука по id ("" — неизвестный).
static func sound_name(id: int) -> String:
	return String(SOUNDS[id]) if id >= 0 and id < SOUNDS.size() else ""


# ------------------------------------------------------------------ ФАНТОМЫ (MP-F, #92)

## Вид сущности в SPAWN/DESPAWN (первый байт). Только дописывать в конец.
## ITEM — предметы (MP-E, #90; = NetMachines.ENT_ITEM), PHANTOM — фантомы (MP-F): их
## принимает NetMachines и отдаёт по виду в entity_handlers.
## CAT — радужный кот (#176): позиция едет Msg.CAT, не строкой STATE.
enum Ent { NONE, ITEM, PHANTOM, CAT }

## Типы фантомов по сети: 3 бита «вид» пакета фантома — индекс здесь. Тот же порядок,
## что Phantom.KINDS (кодек не ссылается на классы сцены: его грузит net_test).
const PHANTOM_KINDS: Array = ["echo", "swarm", "shade", "burrower", "doppel"]
## Флаги пакета фантома (байт 11).
const PHF_ON_GROUND: int = 1    ## пеший фантом стоит на полу
const PHF_MACHINE: int = 2      ## цель — не герой: машина, налёт на базу, копилка
const PHF_LOOT: int = 4         ## тень несёт рыбки из копилки (рыбка над головой)


## Появление фантома (§ 4.2.5): SPAWN вида Ent.PHANTOM, данные {kind (индекс
## PHANTOM_KINDS), pack (стая роя), name (имя двойника), pos}.
static func encode_phantom_spawn(id: int, d: Dictionary) -> PackedByteArray:
	return encode_spawn(Ent.PHANTOM, id, {"kind": int(d.get("kind", 0)), "pack": int(d.get("pack", 0)),
			"name": String(d.get("name", "")), "pos": d.get("pos", Vector2.ZERO)})


## {id, kind, pack, name, pos} или {} у битого и чужого вида.
static func decode_phantom_spawn(b: PackedByteArray) -> Dictionary:
	var s: Dictionary = decode_spawn(b)
	if s.is_empty() or int(s["kind"]) != Ent.PHANTOM:
		return {}
	return phantom_spawn_data(int(s["id"]), s["data"])


## Данные появления фантома (уже разобранный SPAWN) → {id, kind, pack, name, pos} или {}.
static func phantom_spawn_data(id: int, d: Dictionary) -> Dictionary:
	var k: int = int(d.get("kind", -1))
	if k < 0 or k >= PHANTOM_KINDS.size() or typeof(d.get("pos")) != TYPE_VECTOR2:
		return {}
	return {"id": id, "kind": k, "pack": int(d.get("pack", 0)),
			"name": String(d.get("name", "")), "pos": d["pos"]}


## Образцы раздела для schema_sample (хэш в net_test): смена — поднять Net.PROTO.
static func schema_sample_phantoms() -> PackedByteArray:
	# i18n: нет — образец кадра для хэша схемы
	var out: PackedByteArray = encode_phantom_spawn(4097, {"kind": 4, "pack": 3, "name": "Ефим Л.",
			"pos": Vector2(5120.25, 1400.5)})
	out.append_array(var_to_bytes(Ent.keys()))
	out.append_array(var_to_bytes(PHANTOM_KINDS))
	out.append_array(var_to_bytes([PHF_ON_GROUND, PHF_MACHINE, PHF_LOOT]))
	return out


# ------------------------------------------------------------------ КОТ (#176)
## Msg.CAT, канал 1, 20 Гц — тем же тактом, что STATE, отдельным кадром.
## Пустой (0 Б) — кота нет. Иначе 8 Б: x,y u16 · состояние u8 · флаги u8 · запас u16.
## Флаги: бит 0 — смотрит влево. Состояние: 0 OUT, 1 летит домой.

const CAT_BYTES: int = 8
const CATF_LEFT: int = 1


static func encode_cat(row: Dictionary) -> PackedByteArray:
	if row.is_empty():
		return PackedByteArray()
	var pos: Vector2 = row.get("pos", Vector2.ZERO)
	var out: PackedByteArray = PackedByteArray()
	out.resize(CAT_BYTES)
	out.encode_u16(0, pos_u16(pos.x))
	out.encode_u16(2, pos_u16(pos.y))
	out.encode_u8(4, int(row.get("state", 0)) & 0xFF)
	var flags: int = CATF_LEFT if bool(row.get("facing_left", false)) else 0
	out.encode_u8(5, flags)
	out.encode_u16(6, int(row.get("id", 0)) & 0xFFFF)
	return out


## {} — кота нет или кадр битый. Иначе {pos, state, facing_left, id}.
static func decode_cat(b: PackedByteArray) -> Dictionary:
	if b.is_empty():
		return {}
	if b.size() != CAT_BYTES:
		return {"bad": true}
	var flags: int = b.decode_u8(5)
	return {
		"pos": Vector2(u16_pos(b.decode_u16(0)), u16_pos(b.decode_u16(2))),
		"state": b.decode_u8(4),
		"facing_left": (flags & CATF_LEFT) != 0,
		"id": b.decode_u16(6),
	}


static func schema_sample_cat() -> PackedByteArray:
	return encode_cat({"pos": Vector2(4000.5, 900.25), "state": 1, "facing_left": true, "id": 7})


# ------------------------------------------------------------------ НОЧНЫЕ ПТИЦЫ
## Msg.BIRDS, канал 1, 20 Гц — тем же тактом, что STATE. Появление и исчезновение —
## по самим строкам: новой птицы клиент заводит марионетку, пропавшую — снимает.
## Кадр: u8 n · n × 7 Б: id u16 · x,y u16 · флаги u8 (BF_*). Пустой кадр (n = 0) —
## птиц нет. Строк не больше BIRDS_MAX.

const BIRD_BYTES: int = 7
const BIRDS_MAX: int = 16
const BF_LEFT: int = 1          ## смотрит влево
const BF_SWOOP: int = 2         ## ныряет к герою
const BF_HURT: int = 4          ## вспышка удара


static func encode_birds(rows: Array) -> PackedByteArray:
	var n: int = mini(rows.size(), BIRDS_MAX)
	var out: PackedByteArray = PackedByteArray()
	out.resize(1 + n * BIRD_BYTES)
	out.encode_u8(0, n)
	for i in n:
		var r: Dictionary = rows[i]
		var o: int = 1 + i * BIRD_BYTES
		var pos: Vector2 = r.get("pos", Vector2.ZERO)
		out.encode_u16(o, int(r.get("id", 0)) & 0xFFFF)
		out.encode_u16(o + 2, pos_u16(pos.x))
		out.encode_u16(o + 4, pos_u16(pos.y))
		var flags: int = 0
		if bool(r.get("facing_left", false)):
			flags |= BF_LEFT
		if bool(r.get("swoop", false)):
			flags |= BF_SWOOP
		if bool(r.get("hurt", false)):
			flags |= BF_HURT
		out.encode_u8(o + 6, flags)
	return out


## Строки птиц [{id, pos, facing_left, swoop, hurt}] или null у битого кадра.
static func decode_birds(b: PackedByteArray):
	if b.size() < 1:
		return null
	var n: int = b.decode_u8(0)
	if n > BIRDS_MAX or b.size() != 1 + n * BIRD_BYTES:
		return null
	var rows: Array = []
	for i in n:
		var o: int = 1 + i * BIRD_BYTES
		var flags: int = b.decode_u8(o + 6)
		rows.append({
			"id": b.decode_u16(o),
			"pos": Vector2(u16_pos(b.decode_u16(o + 2)), u16_pos(b.decode_u16(o + 4))),
			"facing_left": (flags & BF_LEFT) != 0,
			"swoop": (flags & BF_SWOOP) != 0,
			"hurt": (flags & BF_HURT) != 0,
		})
	return rows


# ------------------------------------------------------------------ КОТИКИ-МОБЫ
## Msg.MOBS, канал 1, 20 Гц — тем же тактом, что STATE: котики-ниндзя, Большой Мур
## (CatMob) и летящие звёздочки (Shuriken). Новых клиент заводит марионетками,
## пропавших снимает. Кадр: u8 n · n × 8 Б (вид u8 · id u16 · x,y u16 · флаги u8
## CatMob.F_*) · u8 m · m × 10 Б (id u16 · x,y u16 · vx,vy i8 по 4 px/с · флаги u8:
## 1 — отражена, 2 — воткнулась, 4 — это мячик, 8 — это склянка воды, 16 — мячик баскетбольный
## (ADR-022, этап 7, PROTO 170) · цвета мячика u8). Пустой
## кадр (0, 0) — никого нет. Склянка воды (WaterFlask, #1058, PROTO 122) летит той же строкой; её
## номера — свои, марионетка разбивается у клиента, когда строки не стало.
## Мячик (ToyBall, ADR-022) идёт той же строкой, что звёздочка: у него «отражена» значит
## «плавает», «воткнулась» — «лежит». Номера мячиков и звёздочек — каждые свои. Последний байт —
## цвета мячика с нашивки бросившего (ToyBall.paint, #1047, PROTO 120): главный цвет палитры
## ателье в младших четырёх битах, второй — в старших, 0 — мячик прежний; у звёздочки — 0.
## Котёнок на крыше (Kitten, ADR-027) — строка моба вида CatMob.Kind.KITTEN; флаги у него
## свои: бит 0 — смотрит влево, биты 1–3 — номер жителя-хозяина, биты 4–5 — что он делает.

const MOB_BYTES: int = 8
const STAR_BYTES: int = 10
const MOBS_MAX: int = 16
const STARS_MAX: int = 48


static func encode_mobs(mobs: Array, stars: Array) -> PackedByteArray:
	var n: int = mini(mobs.size(), MOBS_MAX)
	var m: int = mini(stars.size(), STARS_MAX)
	var out: PackedByteArray = PackedByteArray()
	out.resize(2 + n * MOB_BYTES + m * STAR_BYTES)
	out.encode_u8(0, n)
	for i in n:
		var r: Dictionary = mobs[i]
		var o: int = 1 + i * MOB_BYTES
		var pos: Vector2 = r.get("pos", Vector2.ZERO)
		out.encode_u8(o, int(r.get("kind", 0)) & 0xFF)
		out.encode_u16(o + 1, int(r.get("id", 0)) & 0xFFFF)
		out.encode_u16(o + 3, pos_u16(pos.x))
		out.encode_u16(o + 5, pos_u16(pos.y))
		out.encode_u8(o + 7, int(r.get("flags", 0)) & 0xFF)
	var so: int = 1 + n * MOB_BYTES
	out.encode_u8(so, m)
	for i in m:
		var s: Dictionary = stars[i]
		var o2: int = so + 1 + i * STAR_BYTES
		var sp: Vector2 = s.get("pos", Vector2.ZERO)
		var sv: Vector2 = s.get("vel", Vector2.ZERO)
		out.encode_u16(o2, int(s.get("id", 0)) & 0xFFFF)
		out.encode_u16(o2 + 2, pos_u16(sp.x))
		out.encode_u16(o2 + 4, pos_u16(sp.y))
		out.encode_s8(o2 + 6, clampi(int(round(sv.x / 4.0)), -127, 127))
		out.encode_s8(o2 + 7, clampi(int(round(sv.y / 4.0)), -127, 127))
		var f: int = (1 if bool(s.get("reflected", false)) else 0) | (2 if bool(s.get("stuck", false)) else 0) \
				| (4 if bool(s.get("ball", false)) else 0) | (8 if bool(s.get("flask", false)) else 0) \
				| (16 if bool(s.get("basket", false)) else 0)
		out.encode_u8(o2 + 8, f)
		out.encode_u8(o2 + 9, int(s.get("paint", 0)) & 0xFF)
	return out


## {mobs: [{kind, id, pos, flags}], stars: [{id, pos, vel, reflected, stuck, ball, flask, basket, paint}]} или null у битого.
static func decode_mobs(b: PackedByteArray):
	if b.size() < 2:
		return null
	var n: int = b.decode_u8(0)
	if n > MOBS_MAX or b.size() < 2 + n * MOB_BYTES:
		return null
	var so: int = 1 + n * MOB_BYTES
	var m: int = b.decode_u8(so)
	if m > STARS_MAX or b.size() != 2 + n * MOB_BYTES + m * STAR_BYTES:
		return null
	var mobs: Array = []
	for i in n:
		var o: int = 1 + i * MOB_BYTES
		mobs.append({"kind": b.decode_u8(o), "id": b.decode_u16(o + 1),
				"pos": Vector2(u16_pos(b.decode_u16(o + 3)), u16_pos(b.decode_u16(o + 5))),
				"flags": b.decode_u8(o + 7)})
	var stars: Array = []
	for i in m:
		var o2: int = so + 1 + i * STAR_BYTES
		var f: int = b.decode_u8(o2 + 8)
		stars.append({"id": b.decode_u16(o2),
				"pos": Vector2(u16_pos(b.decode_u16(o2 + 2)), u16_pos(b.decode_u16(o2 + 4))),
				"vel": Vector2(float(b.decode_s8(o2 + 6)) * 4.0, float(b.decode_s8(o2 + 7)) * 4.0),
				"reflected": (f & 1) != 0, "stuck": (f & 2) != 0, "ball": (f & 4) != 0, "flask": (f & 8) != 0,
				"basket": (f & 16) != 0,
				"paint": b.decode_u8(o2 + 9)})
	return {"mobs": mobs, "stars": stars}


# ------------------------------------------------------------------ ЛОББИ (MP-H, #93)
## Кадр LOBBY (канал 2): u8 вид + данные.
##   LOBBY_STATE (хост → клиенты): u8 флаги (бит 0 — игра идёт) · u8 n · n × u32 peer
##     готовых игроков. Хост шлёт при каждом изменении и каждому вошедшему.
##   LOBBY_READY (клиент → хост): u8 0/1 — «Готов».
const LOBBY_STATE: int = 0
const LOBBY_READY: int = 1
const LOBBY_STARTED: int = 1


static func encode_lobby_state(started: bool, ready_peers: Array) -> PackedByteArray:
	var s: StreamPeerBuffer = StreamPeerBuffer.new()
	s.put_u8(LOBBY_STATE)
	s.put_u8(LOBBY_STARTED if started else 0)
	var n: int = mini(ready_peers.size(), 255)
	s.put_u8(n)
	for i in n:
		s.put_u32(int(ready_peers[i]) & 0xFFFFFFFF)
	return s.data_array


static func encode_lobby_ready(on: bool) -> PackedByteArray:
	return PackedByteArray([LOBBY_READY, 1 if on else 0])


## {kind: LOBBY_STATE, started, ready: Array[peer]} · {kind: LOBBY_READY, on} · {} у битого.
static func decode_lobby(b: PackedByteArray) -> Dictionary:
	if b.size() < 2:
		return {}
	match int(b[0]):
		LOBBY_STATE:
			if b.size() < 3 or b.size() != 3 + 4 * int(b[2]):
				return {}
			var s: StreamPeerBuffer = _reader(b.slice(3))
			var ready: Array = []
			for i in int(b[2]):
				ready.append(s.get_u32())
			return {"kind": LOBBY_STATE, "started": (int(b[1]) & LOBBY_STARTED) != 0, "ready": ready}
		LOBBY_READY:
			if b.size() != 2:
				return {}
			return {"kind": LOBBY_READY, "on": int(b[1]) != 0}
	return {}


static func lobby_schema_sample() -> PackedByteArray:
	var out: PackedByteArray = encode_lobby_state(true, [1, 2, 0xFFFFFFFF])
	out.append_array(encode_lobby_ready(true))
	return out


# ------------------------------------------------------------------ ИНВЕНТАРИ (MP-G, #91)
## Слой команд InvOps (ADR-002 § 4.2.7): CMD = u8 команда · u16 номер запроса · аргументы
## (encode_inv_args); итог — CMD_RESULT, свежий INV владельцу и CHEST подписчикам сундука.

## Команды CMD. Только дописывать в конец (иначе — поднять Net.PROTO).
## TALK — разговор с жителем Мурграда (клиент сам выбрал жителя: котики гуляют у каждого
## свои), NAP — вздремнуть на лежанке в домике (здоровье героя клиента считает хост).
## VOYAGE — котолёт: действие u8 (Voyage.Act: сесть, выйти, кнопка, построить, куда) · аргумент u8.
## FISH — поймал рыбку или рачка лапками: без аргументов, хост берёт рыбу из запаса озера у героя.
## ERRAND — сдать поручение города у стола с печатью в ратуше (CityBoard): номер поручения u8,
## которое герой читал на доске, — хост сверяет его с сегодняшним.
## DAILY — у героя клиента случилось задание дня (ADR-023, § 8: труба своего дома, телескоп,
## тайник): номер задания u8 в DailyWorld.TASKS — хост сверяет и засчитывает общий счёт.
## FRIEND — делить ли хозяйство с котиком (Ф2, #984; NetLapse.set_friend): метка хозяина u16 (tag,
## Chest.owner_tag его uid — та, что в списке игроков) · вкл u8 (on).
## FAIR — действие ярмарки u8 (act), номер двора или направление u32 (target).
## NAME — спеть лапе из озера имя (StarEcho.give_name): форма u8 (shape, 0 — роща) · цвет u8 (color) · второй
## голос u8 (second) · слогов u8 (size). Лепесток и место героя хост сверяет сам.
## Только дописывать в конец.
enum InvOp { NONE, MOVE, SPLIT, TAKE_ALL, PUT_ALL, CRAFT, DROP, SELECT, UNLOCK, CLOSE, MARK, TALK, NAP, VOYAGE, SKILLS, BAKE, RENT, SETUP, NEURON, FISH, ERRAND, DAILY, FRIEND, FAIR, NAME }
## Контейнеры команд: инвентарь героя, открытый сундук, «рука» (окно, по сети не ходит).
enum Box { INV, CHEST, HAND }
## События TECH. Только дописывать в конец.
enum TechEv { NONE, UNLOCK, CHAPTER, FRAGMENT }
## Слот «куда» = сам: стопка целиком по правилам Shift+ЛКМ панели.
const SLOT_AUTO: int = 0xFF
## Клетка сундука «нет».
const CELL_NONE: int = 0xFFFFFFFF
## Флаг MOVE: в «куда» другой предмет — обмен стопками (только если берётся вся стопка).
const MOVE_SWAP: int = 1
## Флаги CHEST: открыть окно сундука; окно закрыть (сундука больше нет); за слотами — хвост
## памяти семечек (ItemStack.dna, PROTO 126) — флаг ставит encode_chest сам.
const CHEST_OPEN: int = 1
const CHEST_CLOSED: int = 2
const CHEST_DNA: int = 4


## Клетка → u32 (y · WORLD_W_CELLS + x); клетка с минусом → CELL_NONE.
static func cell_idx(c: Vector2i) -> int:
	if c.x < 0 or c.y < 0:
		return CELL_NONE
	return c.y * WORLD_W_CELLS + c.x


static func idx_cell(i: int) -> Vector2i:
	if i == CELL_NONE or i < 0:
		return Vector2i(-1, -1)
	return Vector2i(i % WORLD_W_CELLS, i / WORLD_W_CELLS)


## Клетка из u32 или (−1, −1), если ядра нет.
static func _cell_or_none(i: int) -> Vector2i:
	if i == 0xFFFFFFFF or i < 0:
		return Vector2i(-1, -1)
	return idx_cell(i)


## Метка базы: 0xFFFF по x — метки нет. Иначе клетка как есть (мир уже в u16).
static func _mark_cell(x: int, y: int) -> Vector2i:
	if x == 0xFFFF:
		return Vector2i(-1, -1)
	return Vector2i(x, y)


## Аргументы команды по её виду (поля словаря — в скобках):
##   MOVE, SPLIT — откуда u8 (from, Box) · слот u8 (fslot) · куда u8 (to) · слот u8 (tslot,
##       SLOT_AUTO — сам) · ожидаемый предмет u8 (id) · n u16 · флаги u8 (MOVE_SWAP) ·
##       клетка сундука u32 (cell, индекс cell_idx) — 12 Б;
##   TAKE_ALL, PUT_ALL, CLOSE, MARK — клетка сундука u32 (cell);
##   CRAFT — рецепт u16 (recipe, индекс DB.recipes) · раз u8 (times);
##   DROP — откуда u8 · слот u8 · id u8 · n u16 · клетка u32;
##   SELECT — слот u8 (slot); UNLOCK — подарок рассвета u8 (node, номер в Perks.LIST;
##       раньше — узел дерева чертежей, #169);
##   TALK, NAP — житель u8 (npc, номер в Village.NPCS; у NAP — хозяин домика, 0xFF — дом героя);
##   NEURON — клетка u32 (cell) · команда u8 (act, Neuron.ACT_*) · аргумент u8 (arg);
##   ERRAND — номер поручения города u8 (n, место в CityBoard.ORDERS);
##   DAILY — номер задания дня u8 (task, место в DailyWorld.TASKS);
##   FRIEND — метка хозяина u16 (tag) · вкл u8 (on: 1 — делить хозяйство, 0 — не делить);
##   NAME — форма u8 (shape) · цвет u8 (color) · второй голос u8 (second) · слогов u8 (size).
static func encode_inv_args(op: int, d: Dictionary) -> PackedByteArray:
	var s: StreamPeerBuffer = StreamPeerBuffer.new()
	match op:
		InvOp.MOVE, InvOp.SPLIT:
			s.put_u8(int(d.get("from", 0)) & 0xFF)
			s.put_u8(int(d.get("fslot", 0)) & 0xFF)
			s.put_u8(int(d.get("to", 0)) & 0xFF)
			s.put_u8(int(d.get("tslot", 0)) & 0xFF)
			s.put_u8(int(d.get("id", 0)) & 0xFF)
			s.put_u16(clampi(int(d.get("n", 0)), 0, 0xFFFF))
			s.put_u8(int(d.get("flags", 0)) & 0xFF)
			s.put_u32(int(d.get("cell", CELL_NONE)) & 0xFFFFFFFF)
		InvOp.TAKE_ALL, InvOp.PUT_ALL, InvOp.CLOSE, InvOp.MARK:
			s.put_u32(int(d.get("cell", CELL_NONE)) & 0xFFFFFFFF)
		InvOp.CRAFT:
			s.put_u16(int(d.get("recipe", 0)) & 0xFFFF)
			s.put_u8(clampi(int(d.get("times", 1)), 0, 0xFF))
		InvOp.DROP:
			s.put_u8(int(d.get("from", 0)) & 0xFF)
			s.put_u8(int(d.get("fslot", 0)) & 0xFF)
			s.put_u8(int(d.get("id", 0)) & 0xFF)
			s.put_u16(clampi(int(d.get("n", 0)), 0, 0xFFFF))
			s.put_u32(int(d.get("cell", CELL_NONE)) & 0xFFFFFFFF)
		InvOp.SELECT:
			s.put_u8(int(d.get("slot", 0)) & 0xFF)
		InvOp.UNLOCK:
			s.put_u8(int(d.get("node", 0)) & 0xFF)
		InvOp.TALK, InvOp.NAP:
			s.put_u8(int(d.get("npc", 0)) & 0xFF)
		InvOp.VOYAGE:
			s.put_u8(int(d.get("act", 0)) & 0xFF)
			s.put_u8(int(d.get("arg", 0)) & 0xFF)
		InvOp.SKILLS:
			s.put_u16(int(d.get("v", 0)) & 0xFFFF)
		InvOp.RENT:
			s.put_u8(int(d.get("item", 0)) & 0xFF)
		InvOp.ERRAND:
			s.put_u8(int(d.get("n", 0)) & 0xFF)
		InvOp.DAILY:
			s.put_u8(int(d.get("task", 0)) & 0xFF)
		InvOp.FAIR:
			s.put_u8(int(d.get("act", 0)))
			s.put_u32(int(d.get("target", 0)))
		InvOp.FRIEND:
			s.put_u16(int(d.get("tag", 0)) & 0xFFFF)
			s.put_u8(1 if bool(d.get("on", false)) else 0)
		InvOp.NAME:
			for key in ["shape", "color", "second", "size"]:
				s.put_u8(int(d.get(key, 0)) & 0xFF)
		InvOp.SETUP:
			s.put_u32(int(d.get("cell", CELL_NONE)) & 0xFFFFFFFF)
			s.put_u8(int(d.get("dir", 0xFF)) & 0xFF)
			s.put_u8(int(d.get("mode", 0xFF)) & 0xFF)
		InvOp.NEURON:
			s.put_u32(int(d.get("cell", CELL_NONE)) & 0xFFFFFFFF)
			s.put_u8(int(d.get("act", 0)) & 0xFF)
			s.put_u8(int(d.get("arg", 0)) & 0xFF)
	return s.data_array


## Размер аргументов каждой команды, Б.
const INV_ARGS_SIZE: Dictionary = {InvOp.MOVE: 12, InvOp.SPLIT: 12, InvOp.TAKE_ALL: 4,
		InvOp.PUT_ALL: 4, InvOp.CLOSE: 4, InvOp.MARK: 4, InvOp.CRAFT: 3, InvOp.DROP: 9, InvOp.SELECT: 1,
		InvOp.UNLOCK: 1, InvOp.TALK: 1, InvOp.NAP: 1, InvOp.VOYAGE: 2, InvOp.SKILLS: 2, InvOp.BAKE: 0,
		InvOp.RENT: 1, InvOp.SETUP: 6, InvOp.NEURON: 6, InvOp.FISH: 0, InvOp.ERRAND: 1, InvOp.DAILY: 1,
		InvOp.FRIEND: 3, InvOp.FAIR: 5, InvOp.NAME: 4}


## {} — неизвестная команда или размер не тот.
static func decode_inv_args(op: int, b: PackedByteArray) -> Dictionary:
	if not INV_ARGS_SIZE.has(op) or b.size() != int(INV_ARGS_SIZE[op]):
		return {}
	var s: StreamPeerBuffer = _reader(b)
	match op:
		InvOp.MOVE, InvOp.SPLIT:
			return {"from": s.get_u8(), "fslot": s.get_u8(), "to": s.get_u8(), "tslot": s.get_u8(),
					"id": s.get_u8(), "n": s.get_u16(), "flags": s.get_u8(), "cell": s.get_u32()}
		InvOp.TAKE_ALL, InvOp.PUT_ALL, InvOp.CLOSE, InvOp.MARK:
			return {"cell": s.get_u32()}
		InvOp.CRAFT:
			return {"recipe": s.get_u16(), "times": s.get_u8()}
		InvOp.DROP:
			return {"from": s.get_u8(), "fslot": s.get_u8(), "id": s.get_u8(), "n": s.get_u16(),
					"cell": s.get_u32()}
		InvOp.SELECT:
			return {"slot": s.get_u8()}
		InvOp.TALK, InvOp.NAP:
			return {"npc": s.get_u8()}
		InvOp.VOYAGE:
			return {"act": s.get_u8(), "arg": s.get_u8()}
		InvOp.SKILLS:
			return {"v": s.get_u16()}
		InvOp.BAKE:
			return {"bake": true}   # печь пекарни: без аргументов
		InvOp.FISH:
			return {"fish": true}   # рыбка лапками: без аргументов, озеро — по месту героя
		InvOp.ERRAND:
			# Поручение города (CityBoard): какое поручение герой читал на доске.
			return {"n": s.get_u8()}
		InvOp.DAILY:
			# Задание дня (DailyTask): какое задание случилось у героя клиента.
			return {"task": s.get_u8()}
		InvOp.FAIR:
			return {"act": s.get_u8(), "target": s.get_u32()}
		InvOp.FRIEND:
			# Друзья хозяйства (NetLapse.set_friend): с кем делить хозяйство и делить ли.
			return {"tag": s.get_u16(), "on": s.get_u8() != 0}
		InvOp.NAME:
			return {"shape": s.get_u8(), "color": s.get_u8(), "second": s.get_u8(), "size": s.get_u8()}
		InvOp.RENT:
			# Вещь за рыбки — прокат курорта или лавка Города котиков: какой предмет (рыбки
			# клиент уже отдал из своего кошелька).
			return {"item": s.get_u8()}
		InvOp.SETUP:
			# Призрак схемы (GhostPlan): клетка постройки, направление и режим (0xFF — не трогать).
			return {"cell": s.get_u32(), "dir": s.get_u8(), "mode": s.get_u8()}
		InvOp.NEURON:
			# Окно нейрона (Neuron.net_cmd): клетка, команда (урок, вес, порог, сброс), аргумент.
			return {"cell": s.get_u32(), "act": s.get_u8(), "arg": s.get_u8()}
	return {"node": s.get_u8()}


# ------------------------------------------------------------------ ЯРМАРКА
## FAIR. Только хост строит снимок. Клиент проверяет поля перед показом (NeighborFair).
static func encode_fair(view: Dictionary) -> PackedByteArray:
	return var_to_bytes(view)


static func decode_fair(payload: PackedByteArray) -> Dictionary:
	if payload.size() > 32768:
		return {}
	var decoded: Variant = bytes_to_var(payload)
	return decoded if decoded is Dictionary else {}


# ------------------------------------------------------------------ ДРУЗЬЯ ХОЗЯЙСТВА (Ф2, #984)
## FRIENDS (хост → игроку, канал 2): var_to_bytes({on: bool, mine: [[метка u16, ник], …],
## me: [метка u16, …], open: [клетка, …], lock: {at, code, who}}). mine — с кем этот игрок делит своё
## хозяйство (кнопки в «Котиках в игре», и тех друзей, кого нет в игре), me — чьи хозяйства открыты ему: их
## сундуки у него на экране без замка. open — сундуки, чьи значки он угадал, lock — замок сундука,
## чьё окно у него открыто: номер и ники угадавших, только хозяину и тем, кому сундук открыт
## (NetLapse.lock_view). Нет ни того, ни другого — ключей нет. Метка — Chest.owner_tag(uid): uid игроков
## клиентам не идёт. Объекты не декодируются.

## Друзей в списке и хозяев, открытых игроку, в кадре не больше; ник — не длиннее.
const FRIENDS_WIRE_MAX: int = 64
const FRIENDS_NICK_MAX: int = 32


static func encode_friends(d: Dictionary) -> PackedByteArray:
	var mine: Array = []
	for row in d.get("mine", []):
		if row is Array and (row as Array).size() >= 2 and mine.size() < FRIENDS_WIRE_MAX:
			mine.append([int(row[0]) & 0xFFFF, String(row[1]).left(FRIENDS_NICK_MAX)])
	var me: Array = []
	for tag in d.get("me", []):
		if me.size() < FRIENDS_WIRE_MAX:
			me.append(int(tag) & 0xFFFF)
	var out: Dictionary = {"on": bool(d.get("on", false)), "mine": mine, "me": me}
	var open: Array = (d.get("open", []) as Array).slice(0, FRIENDS_WIRE_MAX)
	if not open.is_empty():
		out["open"] = open
	if not (d.get("lock", {}) as Dictionary).is_empty():
		out["lock"] = d["lock"]
	return var_to_bytes(out)


## {on, mine, me, open, lock} — или {} у битого кадра.
static func decode_friends(b: PackedByteArray) -> Dictionary:
	if b.size() < 4 or b.size() > 8192:
		return {}
	var v = bytes_to_var(b)
	if typeof(v) != TYPE_DICTIONARY or not (v.get("mine") is Array) or not (v.get("me") is Array):
		return {}
	var mine: Array = []
	for row in v["mine"]:
		if not (row is Array) or (row as Array).size() < 2 or mine.size() >= FRIENDS_WIRE_MAX:
			return {}
		mine.append([int(row[0]) & 0xFFFF, String(row[1]).left(FRIENDS_NICK_MAX)])
	var me: Array = []
	for tag in v["me"]:
		if me.size() >= FRIENDS_WIRE_MAX:
			return {}
		me.append(int(tag) & 0xFFFF)
	var open: Array = []
	var cells: Variant = v.get("open", [])
	if not cells is Array or cells.size() > FRIENDS_WIRE_MAX:
		return {}
	for idx in cells:
		if not idx is int or idx < 0:
			return {}
		open.append(idx)
	var lock: Dictionary = {}
	var hung: Variant = v.get("lock", {})
	if not hung is Dictionary:
		return {}
	if not hung.is_empty():
		if not hung.get("at") is int or not hung.get("code") is int or not hung.get("who") is Array \
				or hung["code"] < 0 or hung["code"] > LockSigns.CODES or hung["who"].size() > LockSigns.SOLVERS_MAX:
			return {}
		var who: Array = []
		for nick in hung["who"]:
			who.append(String(nick).left(FRIENDS_NICK_MAX) if nick is String else "")
		lock = {"at": hung["at"], "code": hung["code"], "who": who}
	return {"on": bool(v.get("on", false)), "mine": mine, "me": me, "open": open, "lock": lock}


# ------------------------------------------------------------------ КОТОЛЁТ (docs/rocket.md)
## ROCKET — словарь простых типов (Voyage.state_dict): склад, котолёт, отсчёт, кто на борту.
## TRAVEL — {seed: int, biome: String}. Объекты не декодируются (bytes_to_var без них).

const ROCKET_MAX: int = 4096


static func encode_rocket(d: Dictionary) -> PackedByteArray:
	return var_to_bytes(d)


static func decode_rocket(b: PackedByteArray) -> Dictionary:
	if b.size() < 4 or b.size() > ROCKET_MAX:
		return {}
	var v = bytes_to_var(b)
	return v if typeof(v) == TYPE_DICTIONARY else {}


## port > 0 — вселенная на своём сервере: переподключиться к этому порту того же адреса.
## after — это не рейс: герой игрока живёт в том биоме, а вошёл игрок сюда напрямую, и сервер
## отправляет его следом (#779). Ключ необязательный: клиент без него летит как в рейсе.
## hosts — созвездие миров (Links): рейс в соседний мир, его внешние адреса «узел:порт» и
## название world; клиент пробует адреса по порядку (Links.order_addrs), мир и биом берёт из
## приветствия того сервера.
static func encode_travel(world_seed: int, biome: String, port: int = 0, hosts: Array = [],
		world: String = "", after: bool = false) -> PackedByteArray:
	var d: Dictionary = {"seed": world_seed, "biome": biome}
	if port > 0:
		d["port"] = port
	if after:
		d["after"] = true
	if world != "":
		d["world"] = world.left(TRAVEL_WORLD_MAX)
		var list: Array = []
		for h in hosts:
			if list.size() < TRAVEL_HOSTS_MAX and String(h).length() <= TRAVEL_HOST_MAX:
				list.append(String(h))
		d["hosts"] = list
	return var_to_bytes(d)


const TRAVEL_MAX: int = 1024
const TRAVEL_HOSTS_MAX: int = 4
const TRAVEL_HOST_MAX: int = 80
const TRAVEL_WORLD_MAX: int = 40


## {} — кадр негодный. Рейс в соседний мир — с ключами world (String) и hosts (Array строк):
## чужой тип или лишняя длина — кадр отброшен целиком, а не «летим неизвестно куда».
static func decode_travel(b: PackedByteArray) -> Dictionary:
	if b.size() < 4 or b.size() > TRAVEL_MAX:
		return {}
	var v = bytes_to_var(b)
	if typeof(v) != TYPE_DICTIONARY or typeof(v.get("seed")) != TYPE_INT or typeof(v.get("biome")) != TYPE_STRING:
		return {}
	if v.has("port") and typeof(v["port"]) != TYPE_INT:
		return {}
	if v.has("after") and typeof(v["after"]) != TYPE_BOOL:
		return {}
	if v.has("world") or v.has("hosts"):
		if typeof(v.get("world")) != TYPE_STRING or typeof(v.get("hosts")) != TYPE_ARRAY:
			return {}
		if String(v["world"]).length() > TRAVEL_WORLD_MAX or (v["hosts"] as Array).size() > TRAVEL_HOSTS_MAX:
			return {}
		for h in v["hosts"]:
			if typeof(h) != TYPE_STRING or String(h).length() > TRAVEL_HOST_MAX:
				return {}
	return v


## CHEST: клетка u32 · флаги u8 (CHEST_OPEN, CHEST_CLOSED, CHEST_DNA) · u8 n · n × (u8 id, u16
## count) · [хвост памяти, если CHEST_DNA: как у INV — u8 k · k × (u8 слот · u32 · u8)] ·
## [u8 m · m × (u8 id, u16 count)] — последний хвост есть только у сундука соседа (ADR-009 § 21):
## что в нём числится за героем того, кому кадр (KeeperPost.mine_of). 24 слота — 78 Б. slots —
## массив [id, count] или [id, count, dna], mine — {id: count} (пусто — хвоста нет).
static func encode_chest(cell: int, flags: int, slots: Array, mine: Dictionary = {}, with_mine: bool = false) -> PackedByteArray:
	var n: int = mini(slots.size(), 255)
	var m: int = mini(mine.size(), 255) if with_mine else 0
	var memory: PackedByteArray = _dna_tail(slots, n)
	var out: PackedByteArray = PackedByteArray()
	out.resize(6 + 3 * n)
	out.encode_u32(0, cell & 0xFFFFFFFF)
	out.encode_u8(4, (flags & ~CHEST_DNA & 0xFF) | (CHEST_DNA if not memory.is_empty() else 0))
	out.encode_u8(5, n)
	for i in n:
		out.encode_u8(6 + 3 * i, int(slots[i][0]) & 0xFF)
		out.encode_u16(7 + 3 * i, clampi(int(slots[i][1]), 0, 0xFFFF))
	out.append_array(memory)
	if with_mine:
		var tail: PackedByteArray = PackedByteArray()
		tail.resize(1 + 3 * m)
		tail.encode_u8(0, m)
		var k: int = 0
		for id in mine:
			if k >= m:
				break
			tail.encode_u8(1 + 3 * k, int(id) & 0xFF)
			tail.encode_u16(2 + 3 * k, clampi(int(mine[id]), 0, 0xFFFF))
			k += 1
		out.append_array(tail)
	return out


## {cell, flags, slots, mine} или {} у битого. mine — {id: count}; null — хвоста не было (сундук
## не соседа).
static func decode_chest(b: PackedByteArray) -> Dictionary:
	if b.size() < 6:
		return {}
	var n: int = b.decode_u8(5)
	var o: int = 6 + 3 * n
	if b.size() < o:
		return {}
	var slots: Array = []
	for i in n:
		slots.append([b.decode_u8(6 + 3 * i), b.decode_u16(7 + 3 * i)])
	if (b.decode_u8(4) & CHEST_DNA) != 0:
		o = _read_dna_tail(b, o, slots)
		if o < 0:
			return {}
	var mine = null
	if b.size() > o:
		var m: int = b.decode_u8(o)
		if b.size() != o + 1 + 3 * m:
			return {}
		mine = {}
		for k in m:
			mine[b.decode_u8(o + 1 + 3 * k)] = b.decode_u16(o + 2 + 3 * k)
	return {"cell": int(b.decode_u32(0)), "flags": b.decode_u8(4), "slots": slots, "mine": mine}


## TECH: вид u8 (TechEv) · данные u16 (заглушка 0, #169: счётчик снят) · дальше по виду:
## UNLOCK — узел u8 (больше не применяется), CHAPTER — глава u8, FRAGMENT — u8 длина + UTF-8.
## Записка длиннее 255 байт теряет конец текста, но не хвост Tr.NOTE: по нему клиент соберёт её целиком.
## Битовая маска чертежей в global — после очереди PROTO (эпик #182), не здесь.
static func encode_tech(kind: int, research: int, arg: int, text: String = "") -> PackedByteArray:
	var s: StreamPeerBuffer = StreamPeerBuffer.new()
	s.put_u8(kind & 0xFF)
	s.put_u16(clampi(research, 0, 0xFFFF))
	if kind == TechEv.FRAGMENT:
		var at: int = text.find(Tr.NOTE)
		var tail: String = text.substr(at) if at >= 0 else ""
		var body: String = text.left(at) if at >= 0 else text
		while tail != "" and body.to_utf8_buffer().size() + tail.length() > 255:
			body = body.left(-1)
		_put_str8(s, body + tail)
	else:
		s.put_u8(arg & 0xFF)
	return s.data_array


## {kind, research, arg, text} или {} у битого.
static func decode_tech(b: PackedByteArray) -> Dictionary:
	var s: StreamPeerBuffer = _reader(b)
	if s.get_available_bytes() < 4:
		return {}
	var kind: int = s.get_u8()
	var research: int = s.get_u16()
	var d: Dictionary = {"kind": kind, "research": research, "arg": 0, "text": ""}
	if kind == TechEv.FRAGMENT:
		var t = _get_str8(s)
		if t == null:
			return {}
		d["text"] = t
	else:
		d["arg"] = s.get_u8()
	if s.get_available_bytes() != 0:
		return {}
	return d


## Образцы сообщений MP-G для schema_sample().
static func inv_schema_sample() -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	var parts: Array = [
		encode_cmd(InvOp.MOVE, 300, encode_inv_args(InvOp.MOVE, {"from": Box.CHEST, "fslot": 23,
				"to": Box.INV, "tslot": SLOT_AUTO, "id": 9, "n": 999, "flags": MOVE_SWAP, "cell": 115199})),
		encode_inv_args(InvOp.TAKE_ALL, {"cell": 77}),
		encode_inv_args(InvOp.CRAFT, {"recipe": 34, "times": 2}),
		encode_inv_args(InvOp.DROP, {"from": Box.INV, "fslot": 35, "id": 3, "n": 64, "cell": CELL_NONE}),
		encode_inv_args(InvOp.SELECT, {"slot": 9}),
		encode_inv_args(InvOp.UNLOCK, {"node": 5}),
		encode_inv_args(InvOp.MARK, {"cell": 4242}),
		encode_inv_args(InvOp.TALK, {"npc": 3}),
		encode_inv_args(InvOp.NAP, {"npc": 0xFF}),
		encode_inv_args(InvOp.FAIR, {"act": 4, "target": 123456}),
		encode_inv_args(InvOp.FAIR, {"act": 9, "target": 1}),
		encode_fair({"id": 3, "raid_mode": 1, "taken": 2, "raider": "A", "raid_day": 6, "rows": [{"id": 4, "away": true, "bank": Vector2i(16, 7)}]}),
		encode_fair({"sites": {1: Vector2i(12, 22), 2: Vector2i(99, 18)}}),
		encode_inv_args(InvOp.FRIEND, {"tag": 0x1234, "on": true}),   # друзья хозяйства (Ф2)
		encode_inv_args(InvOp.NAME, {"shape": 2, "color": 5, "second": 1, "size": 3}),   # имя для вещи за озером
		encode_chest(cell_idx(Vector2i(320, 90)), CHEST_OPEN, [[9, 99], [0, 0], [255, 65535]]),
		encode_chest(cell_idx(Vector2i(21, 34)), CHEST_OPEN, [[60, 2, 0x2A12345678], [0, 0]]),   # семечко с памятью (PROTO 126)
		encode_tech(TechEv.UNLOCK, 12, 1),
		encode_tech(TechEv.FRAGMENT, 0, 0, "…сигнал с глубины 40…"),   # i18n: нет — образец кадра для хэша схемы
	]
	for p in parts:
		out.append_array(encode_u32((p as PackedByteArray).size()))
		out.append_array(p)
	out.append_array(var_to_bytes([InvOp.keys(), Box.keys(), TechEv.keys(), SLOT_AUTO, CELL_NONE,
			MOVE_SWAP, CHEST_OPEN, CHEST_CLOSED, INV_ARGS_SIZE.values()]))
	return out


# ------------------------------------------------------------------ КООПЕРАТИВ (MP-I, #94)
## Кадр COOP (ADR-002 § 4.7, § 3 D11): u8 вид (CoopEv) + данные.
##   DEATH (хост → владельцу, канал 2): f32 секунд до респауна (< 0 — зритель до конца
##     забега, --hardcore) · u8 флаги (COOP_WIPE — погибла вся команда).
##   RELAY (хост → всем, канал 0): вклад деталей в релей-ядро и требование релея от N
##     (#139) — u8 n · n × (u8 id, u16 сдано, u16 нужно); 0 — нет в словаре.
##   CORE (хост → всем, канал 0, #175): дуги ядра u8 · клетка активного ядра u32
##     (idx, нет ядра — 0xFFFFFFFF). Дописан в конец CoopEv (PROTO 17).
##   STATS (хост → всем, канал 0, при конце забега): итоги команды 4 × u32 (добыто,
##     изготовлено, фантомов, смертей) · u8 n · n × (str8 ник, u16 смертей).
##   AWAY (хост → вошедшему, канал 2; PROTO 101): карточка «С возвращением!» сетевого мира —
##     u8 n · n × (str16 строка, u16 предмет-значок; 0 — без значка). Первая строка — приветствие
##     (NetAway.packs). PROTO 200: строка — Tr.pack, она длиннее 255 байт; пустая — место для зовов.
##   SONG (хост → всем, канал 0; PROTO 199): что выросло за озером (StarEchoSong) — u8 флаги (1 — звёздочка
##     упала, 2 — лапа проснулась, биты 2–4 — цвет семечка в новом мире, 0 — не посажено; прежняя сборка их не
##     читает) · u8 цвет рощи · u8 слогов в её имени · u16 дела двора (биты форм) · u8 n ·
##     n × (u8 форма, u8 цвет, u8 второй голос, u8 слогов). Имена — номерами слогов: каждый поёт их на своём языке.

## События COOP. Только дописывать в конец.
enum CoopEv { NONE, DEATH, RELAY, STATS, CORE, AWAY, SONG }
const COOP_WIPE: int = 1
## Строк в карточке «С возвращением!» и длина строки в байтах (AWAY).
const AWAY_ROWS_MAX: int = 12
const AWAY_ROW_MAX: int = 2048
## Имён за озером, кроме рощи (SONG; StarEchoSong.EXTRA).
const SONG_WORDS_MAX: int = 6


static func encode_coop_death(delay: float, wipe: bool) -> PackedByteArray:
	var s: StreamPeerBuffer = StreamPeerBuffer.new()
	s.put_u8(CoopEv.DEATH)
	s.put_float(delay)
	s.put_u8(COOP_WIPE if wipe else 0)
	return s.data_array


## have — {id: count} вклада в ядро, req — {id: count} требования (Game.relay_req). По
## возрастанию id: байты не зависят от порядка ключей. Глава и сеть (#139).
static func encode_coop_relay(have: Dictionary, req: Dictionary = {}) -> PackedByteArray:
	var s: StreamPeerBuffer = StreamPeerBuffer.new()
	s.put_u8(CoopEv.RELAY)
	var ids: Array = have.keys()
	for id in req.keys():
		if not ids.has(id):
			ids.append(id)
	ids.sort()
	var n: int = mini(ids.size(), 255)
	s.put_u8(n)
	for i in n:
		s.put_u8(int(ids[i]) & 0xFF)
		s.put_u16(clampi(int(have.get(ids[i], 0)), 0, 0xFFFF))
		s.put_u16(clampi(int(req.get(ids[i], 0)), 0, 0xFFFF))
	return s.data_array


## Дуги (7 бит) и клетка активного ядра. Нет ядра — 0xFFFFFFFF (#175).
static func encode_coop_core(arcs: int, cell: Vector2i) -> PackedByteArray:
	var s: StreamPeerBuffer = StreamPeerBuffer.new()
	s.put_u8(CoopEv.CORE)
	s.put_u8(arcs & 0x7F)
	var idx: int = 0xFFFFFFFF
	if cell.x >= 0 and cell.y >= 0:
		idx = cell_idx(cell)
	s.put_u32(idx)
	return s.data_array


## team — [добыто, изготовлено, фантомов, смертей]; players — [[ник, смертей], …].
static func encode_coop_stats(team: Array, players: Array) -> PackedByteArray:
	var s: StreamPeerBuffer = StreamPeerBuffer.new()
	s.put_u8(CoopEv.STATS)
	for i in 4:
		s.put_u32(clampi(int(team[i]) if i < team.size() else 0, 0, 0x7FFFFFFF))
	var n: int = mini(players.size(), 255)
	s.put_u8(n)
	for i in n:
		_put_str8(s, String(players[i][0]))
		s.put_u16(clampi(int(players[i][1]), 0, 0xFFFF))
	return s.data_array


## rows — [[текст, предмет-значок], …] (NetAway.packs): не больше AWAY_ROWS_MAX строк, строка — не
## длиннее AWAY_ROW_MAX байт (длинная режется по букве; упакованную такой длины хост переводит сам).
static func encode_coop_away(rows: Array) -> PackedByteArray:
	var s: StreamPeerBuffer = StreamPeerBuffer.new()
	s.put_u8(CoopEv.AWAY)
	var n: int = mini(rows.size(), AWAY_ROWS_MAX)
	s.put_u8(n)
	for i in n:
		var text: String = String(rows[i][0])
		if Tr.packed(text) and text.to_utf8_buffer().size() > AWAY_ROW_MAX:
			text = Tr.shown(text)   # обрезанную упаковку не разобрать
		_put_str16(s, text, AWAY_ROW_MAX)
		s.put_u16(clampi(int(rows[i][1]), 0, 0xFFFF))
	return s.data_array


## d — как в сохранении (StarEchoSong.save_state). Мелодию вещи игра собирает сама: цвет, второй голос, длина.
static func encode_coop_song(d: Dictionary) -> PackedByteArray:
	var s: StreamPeerBuffer = StreamPeerBuffer.new()
	s.put_u8(CoopEv.SONG)
	s.put_u8(int(bool(d.get("fallen", false))) | (int(bool(d.get("awake", false))) << 1) | ((int(d.get("gift", 0)) & 7) << 2))
	s.put_u8(int(d.get("color", 0)) & 0xFF)
	s.put_u8(int(d.get("beats", 0)) & 0xFF)
	s.put_u16(int(d.get("worked", 0)) & 0xFFFF)
	var words: Array = (d.get("words", []) as Array).slice(0, SONG_WORDS_MAX)
	s.put_u8(words.size())
	for word in words:
		s.put_u8(int(word["shape"]) & 0xFF)
		s.put_u8(int(word["color"]) & 0xFF)
		s.put_u8(int(word["notes"][1]) & 0xFF)
		s.put_u8((word["notes"] as Array).size() & 0xFF)
	return s.data_array


## {kind: DEATH, delay, wipe} · {kind: RELAY, have, req} · {kind: CORE, arcs, cell}
## · {kind: STATS, team, players} · {kind: AWAY, rows} · {kind: SONG, song} · {} у битого.
static func decode_coop(b: PackedByteArray) -> Dictionary:
	var s: StreamPeerBuffer = _reader(b)
	if s.get_available_bytes() < 1:
		return {}
	var kind: int = s.get_u8()
	var d: Dictionary = {"kind": kind}
	match kind:
		CoopEv.DEATH:
			if s.get_available_bytes() != 5:
				return {}
			d["delay"] = s.get_float()
			d["wipe"] = (s.get_u8() & COOP_WIPE) != 0
		CoopEv.RELAY:
			if s.get_available_bytes() < 1:
				return {}
			var n: int = s.get_u8()
			if s.get_available_bytes() != 5 * n:
				return {}
			var have: Dictionary = {}
			var req: Dictionary = {}
			for i in n:
				var id: int = s.get_u8()
				var h: int = s.get_u16()
				var r: int = s.get_u16()
				if h > 0:
					have[id] = h
				if r > 0:
					req[id] = r
			d["have"] = have
			d["req"] = req
		CoopEv.CORE:
			if s.get_available_bytes() != 5:
				return {}
			d["arcs"] = s.get_u8() & 0x7F
			d["cell"] = _cell_or_none(s.get_u32())
		CoopEv.STATS:
			if s.get_available_bytes() < 17:
				return {}
			var team: Array = []
			for i in 4:
				team.append(s.get_u32())
			var n: int = s.get_u8()
			var players: Array = []
			for i in n:
				var nick = _get_str8(s)
				if nick == null or s.get_available_bytes() < 2:
					return {}
				players.append([nick, s.get_u16()])
			if s.get_available_bytes() != 0:
				return {}
			d["team"] = team
			d["players"] = players
		CoopEv.AWAY:
			if s.get_available_bytes() < 1:
				return {}
			var count: int = s.get_u8()
			if count > AWAY_ROWS_MAX:
				return {}
			var rows: Array = []
			for i in count:
				var text = _get_str16(s, AWAY_ROW_MAX)
				if text == null or s.get_available_bytes() < 2:
					return {}
				rows.append([text, s.get_u16()])
			if s.get_available_bytes() != 0:
				return {}
			d["rows"] = rows
		CoopEv.SONG:
			if s.get_available_bytes() < 6:
				return {}
			var flags: int = s.get_u8()
			var song: Dictionary = {"fallen": (flags & 1) != 0, "awake": (flags & 2) != 0, "color": s.get_u8(),
					"beats": s.get_u8(), "worked": s.get_u16()}
			var n: int = s.get_u8()
			if n > SONG_WORDS_MAX or s.get_available_bytes() != 4 * n:
				return {}
			var words: Array = []
			for i in n:
				var shape: int = s.get_u8()
				var mask: int = s.get_u8()
				var second: int = s.get_u8()
				words.append({"shape": shape, "color": mask, "notes": [mask, second, mask] if s.get_u8() == 3 else [mask, second]})
			song["words"] = words
			var gift: int = (flags >> 2) & 7
			if gift != 0:
				song["gift"] = gift
			d["song"] = song
		_:
			return {}
	return d


## Образцы сообщений MP-I для schema_sample().
static func coop_schema_sample() -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	var parts: Array = [
		encode_coop_death(15.0, false),
		encode_coop_death(-1.0, true),
		encode_coop_relay({9: 24, 3: 48}, {9: 30, 3: 60}),
		encode_coop_core(0x7F, Vector2i(320, 90)),
		encode_coop_core(0x15, Vector2i(-1, -1)),
		encode_coop_stats([120, 30, 7, 2], [["Аня", 1], ["Борис", 0]]),   # i18n: нет — образец кадра для хэша схемы
		encode_coop_away([["С возвращением! Тебя не было 3 ч.", 0], ["В сундуках прибавилось: уголь × 48.", 9]]),   # i18n: нет — образец кадра для хэша схемы
		encode_coop_song({"fallen": true, "awake": true, "color": 1, "beats": 2, "worked": 6, "words": [{"shape": 1, "color": 4,
				"notes": [4, 1]}, {"shape": 2, "color": 2, "notes": [2, 1, 2]}]}),
	]
	for p in parts:
		out.append_array(encode_u32((p as PackedByteArray).size()))
		out.append_array(p)
	out.append_array(var_to_bytes([CoopEv.keys(), COOP_WIPE]))
	return out


# ------------------------------------------------------------------ КОМАНДА (MP-J, #95)
## Кадр TEAM (канал 2, хост → все): u8 вид (TeamEv) · аргументы:
##   CALL   — u8 слот: игрок начал перекличку (G); у всех на HUD «Аня: перекличка!»;
##   ANSWER — u8 слот: игрок ответил (G) — огонёк на шлеме зелёный MP_ROLLCALL_LIGHT;
##   MASK   — u16 номер фантома (NetPhantoms) · u8 слот товарища, чей ник и вид у двойника
##            (TEAM_NO_SLOT — маски нет, как в одиночной);
##   REVEAL — u16 номер фантома: двойника ударили — «глючит» MP_DOPPEL_REVEAL.
## Только дописывать в конец (иначе — поднять Net.PROTO).
enum TeamEv { CALL, ANSWER, MASK, REVEAL }
const TEAM_NO_SLOT: int = 0xFF


static func encode_team(kind: int, slot: int, id: int = 0) -> PackedByteArray:
	match kind:
		TeamEv.CALL, TeamEv.ANSWER:
			return PackedByteArray([kind & 0xFF, slot & 0xFF])
		TeamEv.MASK:
			return PackedByteArray([kind & 0xFF, id & 0xFF, (id >> 8) & 0xFF, slot & 0xFF])
	return PackedByteArray([kind & 0xFF, id & 0xFF, (id >> 8) & 0xFF])


## {kind, slot, id} или {} у битого (неизвестный вид, не тот размер).
static func decode_team(b: PackedByteArray) -> Dictionary:
	if b.size() < 2:
		return {}
	var kind: int = b[0]
	match kind:
		TeamEv.CALL, TeamEv.ANSWER:
			if b.size() == 2:
				return {"kind": kind, "slot": int(b[1]), "id": 0}
		TeamEv.MASK:
			if b.size() == 4:
				return {"kind": kind, "slot": int(b[3]), "id": b.decode_u16(1)}
		TeamEv.REVEAL:
			if b.size() == 3:
				return {"kind": kind, "slot": TEAM_NO_SLOT, "id": b.decode_u16(1)}
	return {}


## Образцы сообщений MP-J для schema_sample().
static func team_schema_sample() -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	for p in [encode_team(TeamEv.CALL, 2), encode_team(TeamEv.ANSWER, 3),
			encode_team(TeamEv.MASK, 1, 4097), encode_team(TeamEv.REVEAL, 0, 65535)]:
		out.append_array(encode_u32((p as PackedByteArray).size()))
		out.append_array(p)
	out.append_array(var_to_bytes([TeamEv.keys(), TEAM_NO_SLOT]))
	return out


# ------------------------------------------------------------------ ЧАТ (docs/chat.md)
## Кадр CHAT (канал 2): u8 вид (ChatEv) · u8 слот говорящего · дальше по виду:
##   PHRASE — u8 номер готовой фразы (ChatRules.PHRASES);
##   TEXT   — u16 номер реплики (0 — без номера: так шлёт клиент) · u8 длина · текст UTF-8,
##            не длиннее CHAT_TEXT_MAX байт. Номера раздаёт хост, по кругу 1…65535;
##   NPC    — строка соседа по миру (KeeperPost: котик, который живёт в мире и говорит фразами
##            его файла): слот — к кому он обращается (TEAM_NO_SLOT — ни к кому) · u8 случай
##            (WorldPack.KEEPER_CASES) · u8 номер фразы · u8 число к фразе (случай «new» —
##            номер постройки библиотеки, название которой встаёт на место «{thing}»). Слов
##            в кадре нет: клиент берёт их из своей копии файла мира. Только хост → клиенты.
##   FIX    — как TEXT: реплика игрока с этим номером теперь звучит так. Цензор счёл её
##            обидной уже после того, как её показали (ADR-014, § 3.6). Только хост → клиенты;
##            у кого такой реплики нет, тот кадр пропускает.
##   REPORT — жалоба (ADR-014, § 3.7): слот — на кого · u8 причина (ChatRules.Report) · u16
##            номер его реплики (0 — жалоба на игрока, а не на реплику). Только клиент → хост.
##   REST   — свой текст закрыт или снова открыт (ADR-014, § 3.12): u8 1 — кот-цензор отдыхает,
##            игроки говорят готовыми фразами; 0 — цензор вернулся. Слот не читается. Только
##            хост → клиенты: при смене и тому, кто вошёл, пока цензор отдыхает.
## Клиент → хост: слот не читается — хост знает отправителя по соединению. Хост → клиенты:
## сообщение, которое уже прошло проверку и фильтр (ChatRules.judge).
## Только дописывать в конец (иначе — поднять Net.PROTO).
enum ChatEv { PHRASE, TEXT, NPC, FIX, REPORT, REST }
const CHAT_TEXT_MAX: int = 240
## Номер реплики со своим текстом: u16, по кругу, 0 — «без номера».
const CHAT_N_MAX: int = 0xFFFF


## n — номер реплики (TEXT и FIX): по нему хост потом может её поправить.
static func encode_chat(kind: int, slot: int, phrase: int = 0, text: String = "", n: int = 0) -> PackedByteArray:
	var s: StreamPeerBuffer = StreamPeerBuffer.new()
	s.put_u8(kind & 0xFF)
	s.put_u8(slot & 0xFF)
	if kind == ChatEv.TEXT or kind == ChatEv.FIX:
		while text.to_utf8_buffer().size() > CHAT_TEXT_MAX:
			text = text.substr(0, text.length() - 1)
		s.put_u16(n & CHAT_N_MAX)
		_put_str8(s, text)
	else:
		s.put_u8(phrase & 0xFF)
	return s.data_array


## Строка соседа по миру: к кому обращается (слот), случай, номер фразы и число к ней.
static func encode_chat_npc(slot: int, case: int, index: int, arg: int = 0) -> PackedByteArray:
	return PackedByteArray([ChatEv.NPC, slot & 0xFF, case & 0xFF, index & 0xFF, arg & 0xFF])


## Жалоба на игрока в слоте slot: причина (ChatRules.Report) и номер его реплики (0 — нет).
static func encode_chat_report(slot: int, reason: int, n: int = 0) -> PackedByteArray:
	var s: StreamPeerBuffer = StreamPeerBuffer.new()
	s.put_u8(ChatEv.REPORT)
	s.put_u8(slot & 0xFF)
	s.put_u8(reason & 0xFF)
	s.put_u16(n & CHAT_N_MAX)
	return s.data_array


## Свой текст закрыт (closed — кот-цензор отдыхает) или снова открыт: хост → клиенты.
static func encode_chat_rest(closed: bool) -> PackedByteArray:
	return PackedByteArray([ChatEv.REST, 0, 1 if closed else 0])


## {kind, slot, phrase, text, n} или {} у битого (чужой вид, не тот размер, текст длиннее
## CHAT_TEXT_MAX). У NPC phrase — случай, а номер фразы — в index; n — номер реплики у TEXT,
## FIX и REPORT (у остальных 0). У REPORT phrase — причина, у REST — 1 (текст закрыт) или 0.
static func decode_chat(b: PackedByteArray) -> Dictionary:
	if b.size() < 3:
		return {}
	var kind: int = b[0]
	if kind == ChatEv.PHRASE:
		if b.size() == 3:
			return {"kind": kind, "slot": int(b[1]), "phrase": int(b[2]), "text": "", "n": 0}
	elif kind == ChatEv.TEXT or kind == ChatEv.FIX:
		if b.size() < 5:
			return {}
		var t = decode_str8(b.slice(4))
		if t != null and b.size() - 5 <= CHAT_TEXT_MAX:
			return {"kind": kind, "slot": int(b[1]), "phrase": 0, "text": String(t), "n": b.decode_u16(2)}
	elif kind == ChatEv.NPC:
		if b.size() == 5:
			return {"kind": kind, "slot": int(b[1]), "phrase": int(b[2]), "index": int(b[3]), "arg": int(b[4]), "text": "", "n": 0}
	elif kind == ChatEv.REPORT:
		if b.size() == 5:
			return {"kind": kind, "slot": int(b[1]), "phrase": int(b[2]), "text": "", "n": b.decode_u16(3)}
	elif kind == ChatEv.REST:
		if b.size() == 3 and int(b[2]) <= 1:
			return {"kind": kind, "slot": int(b[1]), "phrase": int(b[2]), "text": "", "n": 0}
	return {}


## Образцы сообщений чата для schema_sample().
static func chat_schema_sample() -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	for p in [encode_chat(ChatEv.PHRASE, 2, 5), encode_chat(ChatEv.TEXT, 3, 0, "Привет, я тут!", 513),   # i18n: нет — образец кадра
			encode_chat_npc(1, 0, 1, 2), encode_chat(ChatEv.FIX, 3, 0, "мур мяу!", 513),   # i18n: нет — образец кадра
			encode_chat_report(2, 1, 513), encode_chat_rest(true)]:
		out.append_array(encode_u32((p as PackedByteArray).size()))
		out.append_array(p)
	out.append_array(var_to_bytes([ChatEv.keys(), CHAT_TEXT_MAX, ChatRules.MODE_KEYS, ChatRules.PHRASES,
			ChatRules.REPORT_KEYS]))
	return out


# ------------------------------------------------------------------ КАМПАНИЯ (ADR-004)
## MISSION: состояние главы (Mission.state()) — словарь простых типов, var_to_bytes.
## Объекты bytes_to_var не декодирует: кадр не выполнит код. Больше MISSION_MAX — мусор.

const MISSION_MAX: int = 4096


static func encode_mission(d: Dictionary) -> PackedByteArray:
	return var_to_bytes(d)


static func decode_mission(b: PackedByteArray) -> Dictionary:
	if b.size() < 4 or b.size() > MISSION_MAX:
		return {}
	var v = bytes_to_var(b)
	return v if v is Dictionary else {}
