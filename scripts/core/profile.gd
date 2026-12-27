class_name Profile
extends RefCounted
## Профиль игрока (ADR-002 § 3 D8, § 4.6; MP-B, #87): ник, uid и параметры вида.
##
## Файл user://profile.cfg (ConfigFile; в тестовом прогоне — свой файл процесса,
## default_path(), #132):
##   [profile] uid  — случайные 64 бита, создаются один раз (по нему хост узнаёт
##                    вернувшегося игрока);
##             nick — ник (правила — nick_error());
##             look — параметры вида, Look (u16: 4 части по 4 бита);
##   [net]     recent_ips — последние адреса «Подключиться по IP» (MP-H, #93);
##             port       — порт игры;
##   [access]  less_glitch — «Меньше глитча и мерцания» (ADR-003 V7, #108): GlitchFx.calm;
##             ui_scale — «Размер интерфейса» (#159, UI.SCALES: 1.0…2.5); 0 — не выбирали,
##                    UI при первом запуске считает умолчание от экрана и записывает;
##             hotbar — «Хотбар: 6 / 10» (#161, Inventory.HOTBAR_MIN/MAX); 0 — не выбирали,
##                    игра при первом запуске берёт 6 на сенсорном экране (или --touch) и 10 иначе;
##             chat — «Чат по сети»: off / phrases / text (ChatRules.Mode, docs/chat.md);
##             sound — «Звук»: 0 выключен … 3 громко (Sfx.apply_volume); поля нет — громко;
##             color_marks — «Знаки цвета на лучах» (ColorMarks, ADR-030); поля нет — нет;
##   [view]    zoom — зум камеры (ViewZoom): его пишет сама игра, не меню, поэтому
##                    поля в профиле нет — read_zoom/write_zoom, save_to его сохраняет.
##
## Чужой или битый файл не валит игру: неверный ник и тип поля — значение по
## умолчанию, uid 0 — новый uid. Неизвестные индексы вида хранятся как есть,
## рисуются как 0 (Avatar.resolve).
##
## Правила ника — одни на игру: Net.nick_error() (их же проверяет хост в
## рукопожатии). Меню кладёт профиль в Net.local_profile (to_net()).

## Скрипт автозагрузки Net: его статические функции и константы. По имени
## автозагрузки не обращаемся — Profile грузят и инструменты в режиме --script.
const NetScript = preload("res://scripts/autoload/net.gd")

const PATH: String = "user://profile.cfg"
## Хвост временного файла безопасной записи (store).
const TMP: String = ".tmp"
## Отметки глав этого процесса. Файл профиля на общей машине могут снести чужие
## прогоны между главами (один user://); память переживает пересоздание файла.
static var done_memory: PackedStringArray = PackedStringArray()
## Ник по умолчанию (как у Net).
const DEFAULT_NICK: String = NetScript.DEFAULT_NICK
## Порт игры по умолчанию.
const DEFAULT_PORT: int = NetScript.GAME_PORT
## Сколько адресов помнит «Подключиться по IP».
const RECENT_IPS_MAX: int = 8
## Герой по умолчанию — котик по рисунку ребёнка: окрас «Пятныш» (0), голова
## «Котик: ушки» (4), без одёжки (2), рюкзачок (0). Скафандр — в меню, голова 0–3.
const DEFAULT_LOOK: int = 0x0240

var uid: int = 0
var nick: String = DEFAULT_NICK
var look: int = 0
var recent_ips: PackedStringArray = PackedStringArray()
var port: int = DEFAULT_PORT
## Меньше глитча и мерцания (доступность, ADR-003 V7): читает GlitchFx.
var less_glitch: bool = false
## Размер интерфейса (UI.SCALES); 0.0 — в файле поля нет (первый запуск).
var ui_scale: float = 0.0
## Размер хотбара (#161): 6 или 10; 0 — в файле поля нет (первый запуск).
var hotbar: int = 0
## Пройденные главы кампании (id из Campaign.CHAPTERS, ADR-004).
var campaign_done: PackedStringArray = PackedStringArray()


## Параметры вида: 4 индекса по 4 бита в одном u16 (в сети — как есть).
## Биты 0–3 — цвет скафандра, 4–7 — шлем/визор, 8–11 — аксессуар,
## 12–15 — рюкзак/баллоны. Что значит каждый индекс, решает Avatar.
class Look:
	const COLOR: int = 0
	const HELMET: int = 1
	const ACCESSORY: int = 2
	const PACK: int = 3
	const PARTS: int = 4
	const BITS: int = 4
	## Индексов на часть (0..15).
	const SIZE: int = 1 << BITS
	const MASK: int = SIZE - 1
	## Подписи частей для меню (подсказка строки вида: её переводит сама надпись).
	const NAMES: Array = ["Окрас котика", "Голова котика", "Одёжка или аксессуар", "За спиной"]   # i18n: таблица

	## Четыре индекса → u16. Лишние биты индексов отбрасываются.
	static func pack(parts: PackedInt32Array) -> int:
		var v: int = 0
		for i in mini(parts.size(), PARTS):
			v |= (parts[i] & MASK) << (i * BITS)
		return v

	## u16 → четыре индекса.
	static func unpack(v: int) -> PackedInt32Array:
		var out: PackedInt32Array = PackedInt32Array()
		out.resize(PARTS)
		for i in PARTS:
			out[i] = part(v, i)
		return out

	static func part(v: int, i: int) -> int:
		return (v >> (i * BITS)) & MASK

	## Тот же вид с другим индексом части i.
	static func with_part(v: int, i: int, idx: int) -> int:
		var shift: int = i * BITS
		return ((v & 0xFFFF) & ~(MASK << shift)) | ((idx & MASK) << shift)


# ------------------------------------------------------------------ НИК

## Вид из версии до котиков → котик. Нетронутый вид (0) — герой по умолчанию.
static func migrate_to_cat(v: int) -> int:
	if v == 0:
		return DEFAULT_LOOK
	if Look.part(v, Look.HELMET) >= 4:
		return v
	return Look.with_part(v, Look.HELMET, 4)


## Ник нового игрока на его языке: «Игрок», «Player» (docs/adr/0013-localization.md).
static func default_nick() -> String:
	var nick: String = Tr.s(DEFAULT_NICK)
	return nick if is_valid_nick(nick) else DEFAULT_NICK


## Годится ли ник (правила — Net.nick_error()).
static func is_valid_nick(raw: String) -> bool:
	return NetScript.nick_error(raw) == ""


## Профиль для рукопожатия: Net.local_profile = profile.to_net().
func to_net() -> Dictionary:
	return {"uid": uid, "nick": nick, "look": look & 0xFFFF, "skills": read_skills()}


# ------------------------------------------------------------------ ФАЙЛ

## Профиль по умолчанию: user://profile.cfg; в тестовом прогоне (TestEnv) — свой
## файл процесса profile~t<pid>.cfg.
static func default_path() -> String:
	return TestEnv.file(PATH) if TestEnv.active() else PATH


## Прочитать файл профиля в cfg. Обрыв записи в Windows может оставить один
## <файл>.tmp (переименование там в два шага) — тогда читаем его.
static func fetch(cfg: ConfigFile, path: String) -> Error:
	var err: Error = cfg.load(path)
	if err != OK and FileAccess.file_exists(path + TMP):
		cfg.clear()
		err = cfg.load(path + TMP)
	return err


## Сколько раз игра записала профиль с запуска. Кто показывает рыбки и навыки каждый кадр (звезда на
## кнопке рюкзака), сверяет счётчик и читает файл, только когда он вырос.
static var rev: int = 0


## Записать профиль без риска его потерять: сначала рядом <файл>.tmp, потом одно
## переименование на место. Игру закрывают и посреди записи (телефон выгрузил её из
## памяти, села батарея) — прежний файл при этом остаётся целым. В профиле рыбки,
## навыки, одёжка и схемы: запись «по месту» обрывала бы его на полуслове, и следующая
## запись одного поля стирала всё остальное.
static func store(cfg: ConfigFile, path: String) -> Error:
	rev += 1
	var tmp: String = path + TMP
	var err: Error = cfg.save(tmp)
	if err != OK:
		return err
	if DirAccess.rename_absolute(tmp, path) != OK:
		# Файл держит другой процесс — пишем по-прежнему, но данные не теряем.
		DirAccess.remove_absolute(tmp)
		return cfg.save(path)
	return OK


## Профиль из файла; нет файла или нет uid — создаёт и сразу записывает
## (uid появляется один раз). path — для тестов (временный путь); пусто — default_path().
static func load_or_create(path: String = "") -> Profile:
	if path == "":
		path = default_path()
	var p: Profile = Profile.new()
	var cfg: ConfigFile = ConfigFile.new()
	var dirty: bool = fetch(cfg, path) != OK
	var v_uid: Variant = cfg.get_value("profile", "uid", 0)
	p.uid = int(v_uid) if v_uid is int else 0
	var v_nick: Variant = cfg.get_value("profile", "nick", default_nick())
	p.nick = String(v_nick).strip_edges() if v_nick is String else default_nick()
	if not is_valid_nick(p.nick):
		p.nick = default_nick()
		dirty = true
	var v_look: Variant = cfg.get_value("profile", "look", DEFAULT_LOOK)
	p.look = (int(v_look) & 0xFFFF) if v_look is int else DEFAULT_LOOK
	# Котики (ноябрь 2026): главный герой — котик. Профиль из прежней версии один раз
	# получает голову котика; окрас и прочее — по тем же индексам, что были у скафандра.
	if not bool(cfg.get_value("profile", "cats", false)):
		p.look = migrate_to_cat(p.look)
		# Свой прежний вид не отнимаем: что в нём платное у котика — даром.
		Shop.grant(p.look, path)
		dirty = true
	var v_ips: Variant = cfg.get_value("net", "recent_ips", PackedStringArray())
	if v_ips is PackedStringArray or v_ips is Array:
		for ip in v_ips:
			if ip is String and p.recent_ips.size() < RECENT_IPS_MAX:
				p.recent_ips.append(ip)
	var v_port: Variant = cfg.get_value("net", "port", DEFAULT_PORT)
	p.port = int(v_port) if v_port is int and int(v_port) > 0 and int(v_port) < 65536 \
			else DEFAULT_PORT
	var v_lg: Variant = cfg.get_value("access", "less_glitch", false)
	p.less_glitch = v_lg if v_lg is bool else false
	var v_us: Variant = cfg.get_value("access", "ui_scale", 0.0)
	p.ui_scale = float(v_us) if (v_us is float or v_us is int) and float(v_us) > 0.0 else 0.0
	var v_hb: Variant = cfg.get_value("access", "hotbar", 0)
	p.hotbar = Inventory.clamp_hotbar(int(v_hb)) if v_hb is int and int(v_hb) > 0 else 0
	var v_done: Variant = cfg.get_value("campaign", "done", PackedStringArray())
	if v_done is PackedStringArray or v_done is Array:
		for c in v_done:
			if c is String and not p.campaign_done.has(c):
				p.campaign_done.append(c)
	for c in done_memory:
		if not p.campaign_done.has(c):
			p.campaign_done.append(c)
			dirty = true
	if p.uid == 0:
		p.uid = new_uid()
		dirty = true
	if dirty:
		p.save_to(path)
	return p


func save_to(path: String = "") -> Error:
	if path == "":
		path = default_path()
	# Пишем в уже существующий файл: новый ConfigFile затирал бы отметки глав,
	# которые записала игра, пока этот экземпляр (меню) был загружен раньше.
	var cfg: ConfigFile = ConfigFile.new()
	fetch(cfg, path)
	cfg.set_value("profile", "uid", uid)
	cfg.set_value("profile", "nick", nick)
	cfg.set_value("profile", "look", look & 0xFFFF)
	cfg.set_value("profile", "cats", true)
	cfg.set_value("net", "recent_ips", recent_ips)
	cfg.set_value("net", "port", port)
	cfg.set_value("access", "less_glitch", less_glitch)
	# Размер интерфейса: профиль меню мог загрузиться до первого запуска UI — не стираем
	# то, что UI записал (write_ui_scale).
	var us: float = ui_scale
	if us <= 0.0:
		us = read_ui_scale(path)
	if us > 0.0:
		cfg.set_value("access", "ui_scale", us)
	# Хотбар — так же: меню могло загрузиться до первого забега, не стираем записанное.
	var hb: int = hotbar
	if hb <= 0:
		hb = read_hotbar(path)
	if hb > 0:
		cfg.set_value("access", "hotbar", Inventory.clamp_hotbar(hb))
	# Главы отмечает и сама игра (Campaign.mark_done) — свой экземпляр, загруженный раньше
	# (меню, пауза), не должен стереть отметку: в файл — объединение.
	var old: ConfigFile = ConfigFile.new()
	if fetch(old, path) == OK:
		var v_done: Variant = old.get_value("campaign", "done", PackedStringArray())
		if v_done is PackedStringArray or v_done is Array:
			for c in v_done:
				if c is String and not campaign_done.has(c):
					campaign_done.append(c)
	cfg.set_value("campaign", "done", campaign_done)
	# Зум пишет игра (write_zoom) — профиль меню его не знает и не стирает.
	var v_zoom: Variant = old.get_value("view", "zoom", 0.0)
	if v_zoom is float:
		cfg.set_value("view", "zoom", v_zoom)
	return store(cfg, path)


## «Запись прогона» (#318): игра пишет user://playtest/*.md для взрослого.
static func read_playtest(path: String = "") -> bool:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	if fetch(cfg, path) != OK:
		return false
	var v: Variant = cfg.get_value("access", "playtest", false)
	return v if v is bool else false


static func write_playtest(on: bool, path: String = "") -> void:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	fetch(cfg, path)
	cfg.set_value("access", "playtest", on)
	store(cfg, path)


## «Усталость и сон» (хотелка детей): да — котику нужно спать. Для взрослого: можно выключить.
static func read_fatigue(path: String = "") -> bool:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	if fetch(cfg, path) != OK:
		return true
	var v: Variant = cfg.get_value("access", "fatigue", true)
	return v if v is bool else true


static func write_fatigue(on: bool, path: String = "") -> void:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	fetch(cfg, path)
	cfg.set_value("access", "fatigue", on)
	store(cfg, path)


## «Знаки цвета на лучах» (доступность, docs/adr/0030-color-marks.md): да — на лучах, цветном
## стекле и плашке нового цвета знак цвета (ColorMarks). Поля нет или битое — нет.
static func read_color_marks(path: String = "") -> bool:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	if fetch(cfg, path) != OK:
		return false
	var v: Variant = cfg.get_value("access", "color_marks", false)
	return v if v is bool else false


static func write_color_marks(on: bool, path: String = "") -> void:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	fetch(cfg, path)
	cfg.set_value("access", "color_marks", on)
	store(cfg, path)


## «Колесо мыши» (docs/kids-controls.md): нет — листает предметы хотбара, как в Minecraft;
## да — приближает и отдаляет, как было раньше. Поля нет — листает предметы.
static func read_wheel_zoom(path: String = "") -> bool:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	if fetch(cfg, path) != OK:
		return false
	var v: Variant = cfg.get_value("access", "wheel_zoom", false)
	return v if v is bool else false


static func write_wheel_zoom(on: bool, path: String = "") -> void:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	fetch(cfg, path)
	cfg.set_value("access", "wheel_zoom", on)
	store(cfg, path)


## «Ступеньки» на телефоне (docs/kids-controls.md): да — котик сам запрыгивает на ступеньку
## в клетку высотой, как в Minecraft на телефоне; нет — только кнопкой «прыжок». Поля нет — да.
static func read_auto_step(path: String = "") -> bool:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	if fetch(cfg, path) != OK:
		return true
	var v: Variant = cfg.get_value("access", "auto_step", true)
	return v if v is bool else true


static func write_auto_step(on: bool, path: String = "") -> void:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	fetch(cfg, path)
	cfg.set_value("access", "auto_step", on)
	store(cfg, path)


## Язык игры (docs/adr/0013-localization.md): код языка — «ru», «en». Пусто — игрок языка
## не выбирал: его подберёт Tr.boot (тому, кто уже играл, — русский).
static func read_language(path: String = "") -> String:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	if fetch(cfg, path) != OK:
		return ""
	var v: Variant = cfg.get_value("ui", "language", "")
	return String(v).left(8) if v is String else ""


static func write_language(code: String, path: String = "") -> void:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	fetch(cfg, path)
	cfg.set_value("ui", "language", code)
	store(cfg, path)


## «Чат по сети» (docs/chat.md), ChatRules.Mode: выключен, только готовые фразы, фразы и
## свой текст. Для взрослого: что ребёнок на этом устройстве видит и пишет; для игры,
## созданной из меню, — ещё и режим чата всей игры. Нет поля — фразы и текст с фильтром.
static func read_chat(path: String = "") -> int:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	if fetch(cfg, path) != OK:
		return ChatRules.Mode.TEXT
	var v: Variant = cfg.get_value("access", "chat", "")
	var mode: int = ChatRules.parse_mode(v) if v is String else -1
	return mode if mode >= 0 else ChatRules.Mode.TEXT


static func write_chat(mode: int, path: String = "") -> void:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	fetch(cfg, path)
	cfg.set_value("access", "chat", ChatRules.mode_key(mode))
	store(cfg, path)


## «Прокатов на карте» (docs/ski.md): сколько прокатов курорта можно поставить в игре,
## которую создают с этого устройства (одиночная и своя сетевая). Серверу число задаёт
## флаг --rentals=N. Поля нет или мусор — Balance.RENTALS_MAX.
static func read_rentals(path: String = "") -> int:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	if fetch(cfg, path) != OK:
		return Balance.RENTALS_MAX
	var v: Variant = cfg.get_value("world", "rentals", Balance.RENTALS_MAX)
	if not (v is int) or not Balance.RENTALS_CHOICES.has(v):
		return Balance.RENTALS_MAX
	return int(v)


static func write_rentals(n: int, path: String = "") -> void:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	fetch(cfg, path)
	cfg.set_value("world", "rentals", n)
	store(cfg, path)


## «Звук»: 0 — выключен, 1 — тихо, 2 — средне, 3 — громко. Поля нет или мусор — громко.
const SOUND_MAX: int = 3


static func read_sound(path: String = "") -> int:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	if fetch(cfg, path) != OK:
		return SOUND_MAX
	var v: Variant = cfg.get_value("access", "sound", SOUND_MAX)
	return clampi(int(v), 0, SOUND_MAX) if v is int else SOUND_MAX


static func write_sound(level: int, path: String = "") -> void:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	fetch(cfg, path)
	cfg.set_value("access", "sound", clampi(level, 0, SOUND_MAX))
	store(cfg, path)


## Навыки котика (Skills): уровни, упакованные Skills.pack. Живут в профиле, как рыбки.
static func read_skills(path: String = "") -> int:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	if fetch(cfg, path) != OK:
		return 0
	var v: Variant = cfg.get_value("skills", "levels", 0)
	return int(v) if v is int else 0


static func write_skills(v: int, path: String = "") -> void:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	fetch(cfg, path)
	cfg.set_value("skills", "levels", v)
	store(cfg, path)


## Рыбки (котячьи монетки, Shop): сколько в кошельке. Живут в профиле — из забега в забег.
static func read_fish(path: String = "", account: String = "fish") -> int:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	if fetch(cfg, path) != OK:
		return 0
	var v: Variant = cfg.get_value("wallet", account, 0)
	return maxi(0, int(v)) if v is int else 0


## Купленные варианты вида ("часть:индекс").
static func read_owned(path: String = "") -> PackedStringArray:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	var out: PackedStringArray = PackedStringArray()
	if fetch(cfg, path) != OK:
		return out
	var v: Variant = cfg.get_value("shop", "owned", PackedStringArray())
	if v is PackedStringArray or v is Array:
		for k in v:
			if k is String and not out.has(k):
				out.append(k)
	return out


static func write_shop(fish: int, owned: PackedStringArray, path: String = "") -> void:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	fetch(cfg, path)
	cfg.set_value("wallet", "fish", maxi(0, fish))
	cfg.set_value("shop", "owned", owned)
	store(cfg, path)


## Свои схемы тетради (SchemeBook «Мои схемы»): [схема, …] — из мира в мир.
static func read_schemes(path: String = "") -> Array:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	if fetch(cfg, path) != OK:
		return []
	# Проверку полей делает тетрадь (SchemeBook.clean): профиль не тянет автозагрузки —
	# его читают и инструменты --script.
	var v: Variant = cfg.get_value("schemes", "mine", [])
	var out: Array = []
	if v is Array:
		for s in v:
			if s is Dictionary:
				out.append(s)
	return out


static func write_schemes(list: Array, path: String = "") -> void:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	fetch(cfg, path)
	cfg.set_value("schemes", "mine", list)
	store(cfg, path)


## Свои перфокарты заводного котика (ClockworkCards «Мои карты»): [карта, …] — из мира в мир.
## Проверку полей делает ClockworkCards.clean: профиль не тянет автозагрузки.
static func read_cards(path: String = "") -> Array:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	if fetch(cfg, path) != OK:
		return []
	var v: Variant = cfg.get_value("clockwork", "cards", [])
	var out: Array = []
	if v is Array:
		for c in v:
			if c is Dictionary:
				out.append(c)
	return out


static func write_cards(list: Array, path: String = "") -> void:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	fetch(cfg, path)
	cfg.set_value("clockwork", "cards", list)
	store(cfg, path)


## «Не слушать» навсегда (docs/chat.md): метки игроков (PlayerTag) и ник, под которым игрока
## перестали слушать, — раздел [chat] muted. Настройка устройства: метку даёт сервер, и на
## другом сервере у того же игрока она другая. Не больше MUTED_MAX — самые давние забываются.
const MUTED_MAX: int = 200


static func read_muted(path: String = "") -> Dictionary:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	var out: Dictionary = {}
	if fetch(cfg, path) != OK:
		return out
	var saved = cfg.get_value("chat", "muted", {})
	if saved is Dictionary:
		for tag in saved:
			if tag is String and PlayerTag.valid(tag) and saved[tag] is String:
				out[tag] = String(saved[tag]).left(24)
	return out


static func write_muted(tags: Dictionary, path: String = "") -> void:
	if path == "":
		path = default_path()
	var kept: Dictionary = {}
	var keys: Array = tags.keys()
	for tag in keys.slice(maxi(0, keys.size() - MUTED_MAX)):
		if tag is String and PlayerTag.valid(tag):
			kept[tag] = String(tags[tag]).left(24)
	var cfg: ConfigFile = ConfigFile.new()
	fetch(cfg, path)
	cfg.set_value("chat", "muted", kept)
	store(cfg, path)


## Флажок профиля «уже было» (секретики в домиках Мурграда и т. п.).
static func read_flag(section: String, key: String, path: String = "") -> bool:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	if fetch(cfg, path) != OK:
		return false
	return bool(cfg.get_value(section, key, false))


static func write_flag(section: String, key: String, path: String = "") -> void:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	fetch(cfg, path)
	cfg.set_value(section, key, true)
	store(cfg, path)


## Имена за озером из своего мира (StarEchoSong.save_state): в наших мирах котик видит свою рощу на горизонте
## (StarEcho.visit). {} — имён ещё не давал.
static func read_grove(path: String = "") -> Dictionary:
	var cfg: ConfigFile = ConfigFile.new()
	if fetch(cfg, path if path != "" else default_path()) != OK:
		return {}
	var song: Variant = cfg.get_value("story", "grove", {})
	return song if song is Dictionary else {}


static func write_grove(song: Dictionary, path: String = "") -> void:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	fetch(cfg, path)
	cfg.set_value("story", "grove", song)
	store(cfg, path)


## Потратить n рыбок из кошелька (прокат курорта). false — не хватает, кошелёк не тронут.
static func spend_fish(n: int, path: String = "", account: String = "fish") -> bool:
	if path == "":
		path = default_path()
	var cfg := ConfigFile.new()
	if n <= 0 or fetch(cfg, path) != OK:
		return false
	var have: Variant = cfg.get_value("wallet", account, 0)
	if not (have is int) or have < n:
		return false
	cfg.set_value("wallet", account, have - n)
	return store(cfg, path) == OK


## Обычное начисление или возврат неудачной покупки.
static func add_fish(n: int, path: String = "", account: String = "fish") -> int:
	return credit_fish(maxi(0, n), account, "", 0, path)


## Остаток и отметку о получении пишем вместе. В файле мира отметку можно
## откатить, в профиле она остаётся. Отрицательный ответ — выплаты не было.
## Для удалённого героя хост ставит только отметку, кошелёк ведёт сам клиент.
static func credit_fish(n: int, account: String, key: String, serial: int, path: String = "") -> int:
	if path == "":
		path = default_path()
	var cfg := ConfigFile.new()
	var err: Error = fetch(cfg, path)
	if err != OK and err != ERR_FILE_NOT_FOUND:
		return -1
	if key != "":
		var last: Variant = cfg.get_value("paid", key, 0)
		if not (last is int) or serial <= last:
			return -1
		cfg.set_value("paid", key, serial)
	var balance: Variant = cfg.get_value("wallet", account, 0) if n > 0 else 0
	if not (balance is int):
		return -1
	var total: int = maxi(0, balance) + maxi(0, n)
	if n > 0:
		cfg.set_value("wallet", account, total)
	return total if store(cfg, path) == OK else -1


## Звёзды глав (ADR-005 § 12.2): лучший результат за всё время, id главы → 0..3.
static func read_stars(path: String = "") -> Dictionary:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	if fetch(cfg, path) != OK:
		return {}
	var v: Variant = cfg.get_value("campaign", "stars", {})
	var out: Dictionary = {}
	if v is Dictionary:
		for k in v:
			if k is String and (v[k] is int):
				out[k] = clampi(int(v[k]), 0, 3)
	return out


## Записать звёзды главы, если их больше прежних. true — новый рекорд.
static func write_best_stars(id: String, n: int, path: String = "") -> bool:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	fetch(cfg, path)
	var all: Dictionary = read_stars(path)
	if int(all.get(id, 0)) >= n:
		return false
	all[id] = clampi(n, 0, 3)
	cfg.set_value("campaign", "stars", all)
	store(cfg, path)
	return true


## Рекорд батута (docs/rubber.md): самый высокий прыжок с резины на этом устройстве, клеток.
## Поля нет или мусор — 0: рекорда ещё нет.
static func read_jump_best(path: String = "") -> int:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	if fetch(cfg, path) != OK:
		return 0
	var v: Variant = cfg.get_value("play", "trampoline_best", 0)
	return clampi(int(v), 0, 999) if v is int else 0


static func write_jump_best(n: int, path: String = "") -> void:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	fetch(cfg, path)
	cfg.set_value("play", "trampoline_best", clampi(n, 0, 999))
	store(cfg, path)


## Найденные цвета луча (плашка «Новый цвет!», HUD): бит 1 << маска Beams. Один раз за
## всю игру, а не за забег: праздник первого жёлтого не повторяется в каждой главе.
static func read_colors_seen(path: String = "") -> int:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	if fetch(cfg, path) != OK:
		return 0
	var v: Variant = cfg.get_value("play", "colors_seen", 0)
	return int(v) if v is int else 0


static func write_colors_seen(mask: int, path: String = "") -> void:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	fetch(cfg, path)
	cfg.set_value("play", "colors_seen", mask)
	store(cfg, path)


## «Меньше глитча» из файла, не создавая профиль (игра запущена без меню: --test,
## --scenario, сеть). Нет файла или битое поле — false.
## В тестовом прогоне по умолчанию — файл теста (нет — false): итог не зависит от
## настроек игрока.
static func read_less_glitch(path: String = "") -> bool:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	if fetch(cfg, path) != OK:
		return false
	var v: Variant = cfg.get_value("access", "less_glitch", false)
	return v if v is bool else false


## «Размер интерфейса» из файла, не создавая профиль (#159). 0.0 — не выбирали, нет файла
## или битое поле; значение до снапа к UI.SCALES — снапает вызывающий.
static func read_ui_scale(path: String = "") -> float:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	if fetch(cfg, path) != OK:
		return 0.0
	var v: Variant = cfg.get_value("access", "ui_scale", 0.0)
	return float(v) if (v is float or v is int) and float(v) > 0.0 else 0.0


## «Хотбар: 6 / 10» из файла, не создавая профиль (#161). 0 — не выбирали, нет файла
## или битое поле; вызывающий тогда берёт Inventory.default_hotbar.
static func read_hotbar(path: String = "") -> int:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	if fetch(cfg, path) != OK:
		return 0
	var v: Variant = cfg.get_value("access", "hotbar", 0)
	return Inventory.clamp_hotbar(int(v)) if v is int and int(v) > 0 else 0


## Записать размер хотбара в файл, не трогая остальное (как write_ui_scale).
static func write_hotbar(n: int, path: String = "") -> Error:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	fetch(cfg, path)
	cfg.set_value("access", "hotbar", Inventory.clamp_hotbar(n))
	return store(cfg, path)


## Записать «Размер интерфейса» в файл, не трогая остальное (как write_zoom).
static func write_ui_scale(s: float, path: String = "") -> Error:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	fetch(cfg, path)
	cfg.set_value("access", "ui_scale", s)
	return store(cfg, path)


## Зум камеры из файла (ViewZoom); 0.0 — не выбирали, нет файла или битое поле.
static func read_zoom(path: String = "") -> float:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	if fetch(cfg, path) != OK:
		return 0.0
	var v: Variant = cfg.get_value("view", "zoom", 0.0)
	return float(v) if v is float or v is int else 0.0


## Записать зум в файл, не трогая остальное. Файла нет — создаётся только с зумом
## (uid и прочее досоздаст load_or_create).
static func write_zoom(z: float, path: String = "") -> Error:
	if path == "":
		path = default_path()
	var cfg: ConfigFile = ConfigFile.new()
	fetch(cfg, path)
	cfg.set_value("view", "zoom", z)
	return store(cfg, path)


## «Подключиться по IP» (MP-H, #93): адрес — в начало списка последних, без повторов,
## не больше RECENT_IPS_MAX.
func remember_ip(addr: String) -> void:
	var a: String = addr.strip_edges()
	if a == "":
		return
	var out: PackedStringArray = PackedStringArray([a])
	for ip in recent_ips:
		if ip != a and out.size() < RECENT_IPS_MAX:
			out.append(ip)
	recent_ips = out


## Случайные 64 бита, не 0. Свой генератор: общий randi() не трогаем.
static func new_uid() -> int:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.randomize()
	var v: int = 0
	while v == 0:
		v = (int(rng.randi()) << 32) | int(rng.randi())
	return v


## Номер версии для меню: application/config/version (пишет релиз, #80) или "dev".
static func build_version() -> String:
	var v: String = str(ProjectSettings.get_setting("application/config/version", ""))
	return v if v != "" else "dev"
