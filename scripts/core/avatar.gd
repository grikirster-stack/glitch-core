class_name Avatar
extends RefCounted
## Шов рисования героя (ADR-002 § 4.6, D8; MP-B, #87): Avatar.draw(canvas,
## layout, look, state). Его зовут Player._draw, превью главного меню, товарищи по
## сети (их Player с чужим look) и двойник (Phantom._draw_doppel).
##
## Герой — котик (docs/cats.md): окрас CAT_COATS, голова, одёжка и рюкзачок. Скафандр
## прежней игры (ADR-003 § 4.1, V4; MP-L, #97: квадратный шлем, ранец-фильтр, боты)
## игроку больше не достаётся — «Случайно» и старые профили дают котика. Его раскладка и
## рисунок остались для старых значений look и для тестов шва.
##
## Раскладку частей считает layout() (шов #58: части «лицом вправо», при
## facing = -1 каждая отражается относительно оси героя x = 0). Её зовёт
## Player.body_layout() — героя, превью меню и двойника рисует одна раскладка.
## Раскладка зависит от look: шлем, аксессуар и ранец меняют геометрию.
## state — {"flash": 0..1 (покраснение после урона),
##          "breath": фаза (мерцание фонаря/антенны),
##          "impostor": bool (двойник: визор цвета опасности, фонарь погашен),
##          "lit": bool (визор двойника вспыхнул), "tint": Color, "tint_k": 0..1
##          (подмешать цвет — оглушение), "shadow": false — не рисовать тень у ступней
##          (её кладёт на землю GroundShadow), "stitch": полоски рисунка из ателье
##          (Atelier.runs), "hat_stitch": полоски шапки из ателье (Atelier.hat_runs; ADR-010,
##          А4), "amb": Color — чем мир сейчас затемнён (CanvasModulate): по нему
##          нитки света на рисунке не темнеют; в меню затемнения нет — ключа нет};
##          нет ключа — значение покоя.

## Размер корпуса героя — Player.SIZE (равенство проверяет menu_test). Своя
## константа, чтобы шов не тянул за собой player.gd и автозагрузки мира: превью
## меню и тесты в режиме --script грузят Avatar без них.
const SIZE: Vector2 = Vector2(12.0, 22.0)
## Рамка, в которой лежат все части при любом варианте и позе (антенна, ранец и
## вытянутая рука выступают за SIZE; коллизия — SIZE). Проверяют anim_test и menu_test.
const BOUNDS: Rect2 = Rect2(-12.0, -21.0, 24.0, 33.0)

## Позы на снаряжении курорта (docs/ski.md). На санках котик сидит: тело ниже, лапки
## вытянуты вперёд над сиденьем. На сноуборде стоит боком: лапки врозь на
## креплениях, колени согнуты, ближняя лапка впереди для равновесия. Ноги в этих позах
## не шагают и в полёте не болтаются. Лыжи — обычная стойка (POSE_STAND).
## На горке доска лежит на склоне, а котик наклонён вдвое меньше (Player.RIDE_LEAN):
## лапка ниже по склону длиннее, выше по склону — короче, обе стоят на доске.
const POSE_STAND: int = 0
const POSE_SIT: int = 1
const POSE_BOARD: int = 2
const POSE_BOARD_DOWN: int = 3   ## на доске, горка идёт вниз по ходу
const POSE_BOARD_UP: int = 4     ## на доске, горка идёт вверх по ходу
const POSE_BOARD_GRAB: int = 5   ## трюк на доске — грэб: лапки поджаты, ближняя лапка держит доску
const POSE_SKI_SPLIT: int = 6    ## трюк на лыжах — «ножницы»: одна лапка вперёд и выше, другая назад
const SIT_DROP: float = 3.0      ## сиденье санок выше ступней на столько px — тело садится на него
const BOARD_CROUCH: float = 2.0  ## на доске колени согнуты: тело ниже на столько px
const BOARD_REACH: float = 1.0   ## на горке лапка ниже по склону длиннее на столько px
const GRAB_TUCK: float = 4.0     ## в грэбе лапки поджаты: тело ниже на столько px
const SPLIT_LIFT: float = 2.0    ## в «ножницах» передняя лапка выше задней на столько px
const STANCE_X: float = 3.5      ## на доске и в «ножницах» середина лапки — на столько px от оси

## Сколько вариантов у каждой части Look (Profile.Look.COLOR..PACK) в этой сборке.
## «Случайно» в меню выбирает только из них; индекс вне — рисуется как 0.
const VARIANTS: PackedInt32Array = [16, 8, 5, 4]

## 16 цветов скафандра — из палитры и листа концепта A (ADR-003 § 4.1, решение
## владельца в #102). Индекс 0 — цвет концепта по умолчанию. Тёмные и светлые
## остаются читаемыми: шлем светлый, контур тёмный, визор — цвет концепта.
const SUIT_COLORS: Array[Color] = [
	Color("#E8743B"),   # оранжевый — скафандр концепта по умолчанию
	Color("#D84A5A"),   # красный (лист концепта)
	Color("#E0C040"),   # горчичный (лист концепта)
	Color("#2FA39A"),   # бирюзовый (лист концепта)
	Color("#8A5AC8"),   # фиолетовый (лист концепта)
	Color("#4A70C8"),   # синий
	Color("#6E9A3A"),   # мох
	Color("#E07AA8"),   # розовый
	Color("#5CC8B0"),   # мятный (тон свечения мицелия)
	Color("#94685A"),   # глина (тень поверхности)
	Color("#B08CA4"),   # сирень (дальние горы)
	Color("#5E6B78"),   # графит (рамы базы)
	Color("#E3DDCD"),   # эмаль (металл базы)
	Color("#94474A"),   # «плоть» глубины
	Color("#F2B8A0"),   # персик (флора)
	Color("#5D4A68"),   # слива (порода пещер)
]
## Подписи вариантов для меню, по частям. Переводит variant_name.
# i18n: таблица
const VARIANT_NAMES: Array = [
	["Оранжевый", "Красный", "Горчичный", "Бирюзовый", "Фиолетовый", "Синий", "Мох", "Розовый",
			"Мятный", "Глина", "Сирень", "Графит", "Эмаль", "Бордо", "Персик", "Слива"],
	["Квадратный", "Высокий", "Панорамный", "Щиток",
			"Котик: ушки", "Котик: усики", "Котик: кисточки", "Котик: вислоушки"],
	# «Ничего», а не «Нет»: строка «Нет» общая с фразой чата, и вариант был подписан «No», «Hayır».
	["Фонарь", "Антенна", "Ничего", "Два фонаря", "Грибная шляпка"],
	["Ранец-фильтр", "Удлинённый", "Два баллона", "Компактный"],
]

# ------------------------------------------------------------------ КОТИКИ
## Герой-котик — по рисунку ребёнка (ноябрь 2026): белый с коричневыми и бежевыми
## пятнами, большие голубые глаза, розовый нос и подушечки, хвост завитком. Зелёный
## котик-инопланетянин с усиками и жёлтым пятном на животе — его второй рисунок.
## Котик — это голова (часть HELMET) с индекса CAT_HEAD0; остальные части у котика
## читаются по-своему: цвет — окрас, аксессуар — одёжка, рюкзак — что за спиной.
const CAT_HEAD0: int = 4
## Окрас: base — шерсть, p1 — тёмные пятна или полоски, p2 — светлые пятна или
## живот, iris — радужка, pat — узор (spots пятна, stripes полоски, tuxedo «фрак»,
## points сиамские кончики, solid однотонный, stars звёздочки). Имя окраса переводит
## part_name.
# i18n: таблица
const CAT_COATS: Array = [
	{"name": "Пятныш", "base": Color("#FFFCF6"), "p1": Color("#7B4D33"), "p2": Color("#D3AD98"), "iris": Color("#00A2E8"), "pat": "spots"},
	{"name": "Зелёнчик", "base": Color("#B5E61D"), "p1": Color("#22B14C"), "p2": Color("#FFF200"), "iris": Color("#22B14C"), "pat": "stripes"},
	{"name": "Рыжик", "base": Color("#F09A4A"), "p1": Color("#C0602A"), "p2": Color("#FFF2E0"), "iris": Color("#E0B030"), "pat": "stripes"},
	{"name": "Уголёк", "base": Color("#3A3238"), "p1": Color("#2A2228"), "p2": Color("#F4EEE6"), "iris": Color("#F2D24A"), "pat": "tuxedo"},
	{"name": "Дымок", "base": Color("#A6A6B4"), "p1": Color("#74748A"), "p2": Color("#D8D8E2"), "iris": Color("#5CC870"), "pat": "stripes"},
	{"name": "Снежок", "base": Color("#FFFFFF"), "p1": Color("#F2D6E0"), "p2": Color("#F2D6E0"), "iris": Color("#4A90E8"), "pat": "solid"},
	{"name": "Трёшка", "base": Color("#FFFCF6"), "p1": Color("#2E2830"), "p2": Color("#E8954A"), "iris": Color("#5CC870"), "pat": "spots"},
	{"name": "Сиамка", "base": Color("#F2E6CC"), "p1": Color("#5A3E2E"), "p2": Color("#8A6A52"), "iris": Color("#3A8AE8"), "pat": "points"},
	{"name": "Полосатик", "base": Color("#B08A5E"), "p1": Color("#5E4430"), "p2": Color("#E8D2B0"), "iris": Color("#7AB84A"), "pat": "stripes"},
	{"name": "Лаванда", "base": Color("#CDB6E6"), "p1": Color("#9070C0"), "p2": Color("#F0E6FA"), "iris": Color("#8A5AC8"), "pat": "stripes"},
	{"name": "Мятка", "base": Color("#9EE6CF"), "p1": Color("#3FB492"), "p2": Color("#E8FFF6"), "iris": Color("#2FA39A"), "pat": "spots"},
	{"name": "Персик", "base": Color("#F6C6AE"), "p1": Color("#C47E78"), "p2": Color("#FFE6D6"), "iris": Color("#C05A7A"), "pat": "spots"},
	{"name": "Звёздочка", "base": Color("#3A4A7A"), "p1": Color("#2A365C"), "p2": Color("#FFE7A0"), "iris": Color("#FFE7A0"), "pat": "stars"},
	{"name": "Розочка", "base": Color("#F4B2CE"), "p1": Color("#E07AA8"), "p2": Color("#FFF0F6"), "iris": Color("#8A5AC8"), "pat": "tuxedo"},
	{"name": "Карамелька", "base": Color("#D49A5E"), "p1": Color("#9A6234"), "p2": Color("#F6E2C4"), "iris": Color("#5CC870"), "pat": "tuxedo"},
	{"name": "Глитч", "base": Color("#4E3F5C"), "p1": Color("#7FE6D2"), "p2": Color("#7FE6D2"), "iris": Color("#7FE6D2"), "pat": "stripes"},
]
## Подписи частей у котика: аксессуар — одёжка, рюкзак — что за спиной. Переводит part_name.
const CAT_ACC_NAMES: Array = ["Шарфик", "Бантик", "Без одёжки", "Очки-гогглы", "Грибная шляпка"]   # i18n: таблица
const CAT_PACK_NAMES: Array = ["Рюкзачок", "Сумка", "Плащ", "Ничего"]   # i18n: таблица
const CAT_PINK: Color = Color("#FFAEC9")
const CAT_EYE: Color = Color("#141018")
const CAT_BOW: Color = Color("#E03A5A")
const CAT_SCARF: Color = Color("#D84A5A")
const CAT_GOGGLE: Color = Color("#5E6B78")
const CAT_LENS: Color = Color("#8CF0E0")
const CAT_BAG: Color = Color("#8E623E")
const CAT_BAG_HI: Color = Color("#B08258")
const CAT_CAPE: Color = Color("#6A4AA8")
const CAT_ANT_TIP: Color = Color("#7AD85A")
const CAT_MUSH: Color = Color("#E0483E")     ## грибная шляпка (жители грибного леса)
const CAT_MUSH_SPOT: Color = Color("#FFF4EA")
## Одёжка биома (BiomeStyle.OUTFITS, state["outfit"]): ушанка, варежки, валенки, каска,
## огнеупорный шлем, респиратор, очки от песка.
const FUR_HAT: Color = Color("#6B4A34")      ## верх ушанки
const FUR_TRIM: Color = Color("#EFE4CF")     ## меховой отворот и ушки ушанки
const FUR_TRIM_D: Color = Color("#CDBB9C")
const BADGE: Color = Color("#FFD84A")        ## значок-рыбка на ушанке
const MITTEN: Color = Color("#D84A5A")
const MITTEN_CUFF: Color = Color("#F4EEE6")
const VALENKI: Color = Color("#8A8494")
const VALENKI_HI: Color = Color("#ABA5B6")
const MINER: Color = Color("#F2C230")        ## каска шахтёра
const MINER_D: Color = Color("#C0921E")
const FIRE_HELM: Color = Color("#D4D0C8")    ## огнеупорный шлем
const FIRE_HELM_D: Color = Color("#9A968E")
const FIRE_STRIPE: Color = Color("#FF8A2A")
const RESP: Color = Color("#6E7884")         ## респиратор
const RESP_D: Color = Color("#3A3F48")
const SAND_LENS: Color = Color("#F2B84A")    ## очки от песка
const SAND_STRAP: Color = Color("#5E4430")
const CAP: Color = Color("#3E6FB0")          ## кепка горожанина
const CAP_D: Color = Color("#2B4E80")
const FIR_HAT: Color = Color("#3E8A4E")      ## колпачок-ёлочка Ёлочного леса (#1245)
const FIR_HAT_D: Color = Color("#2A6438")
const FIR_CONE: Color = Color("#9A6A3E")
const APRON: Color = Color("#E8954A")        ## фартук работника (свой цвет — outfit["apron"])
## Шапки, под которыми ушек не видно.
const HATS_OVER_EARS: Array = ["ushanka", "miner", "fire"]


## Голова-котик (часть HELMET ≥ CAT_HEAD0 и известна этой сборке).
static func is_cat(look: int) -> bool:
	return resolve(look, Profile.Look.HELMET) >= CAT_HEAD0


## Окрас котика по look (неизвестный индекс — окрас 0).
static func cat_coat(look: int) -> Dictionary:
	return CAT_COATS[resolve(look, Profile.Look.COLOR)]


## Подпись варианта части i с учётом того, котик это или скафандр (меню) — на языке игрока.
static func part_name(look: int, i: int, idx: int) -> String:
	if is_cat(look):
		match i:
			Profile.Look.COLOR:
				return Tr.s(String(CAT_COATS[idx]["name"]) if idx >= 0 and idx < CAT_COATS.size() else String(CAT_COATS[0]["name"]))
			Profile.Look.ACCESSORY:
				return Tr.s(String(CAT_ACC_NAMES[idx]) if idx >= 0 and idx < CAT_ACC_NAMES.size() else String(CAT_ACC_NAMES[0]))
			Profile.Look.PACK:
				return Tr.s(String(CAT_PACK_NAMES[idx]) if idx >= 0 and idx < CAT_PACK_NAMES.size() else String(CAT_PACK_NAMES[0]))
	return variant_name(i, idx)


## Образец цвета для меню: окрас котика или цвет скафандра.
static func swatch_color(look: int) -> Color:
	if is_cat(look):
		return cat_coat(look)["base"]
	return suit_color(look)

## Цвета концепта (ADR-003 § 4.1, PAL.spore): игрок их не меняет.
const FABRIC: Color = Color("#EFE8D8")		## ткань шлема, ранца, нагрудника
const FABRIC_D: Color = Color("#B5AC9A")	## тень ткани: пояс, перчатки, ворот шлема
const VISOR: Color = Color("#2F4C5A")
const VISOR_TOP: Color = Color("#3D6474")	## верхняя строка визора
const VISOR_HI: Color = Color("#A8E6E0")	## блик визора
const LAMP: Color = Color("#FFE7A0")
const LAMP_OFF: Color = Color(0.22, 0.18, 0.20)	## погашенный фонарь двойника
const HAZARD: Color = Color("#E3B341")		## жёлтый патрон фильтра, полосы баллонов
const LED: Color = Color("#8CF0C8")			## огонёк на нагруднике
const ANT_TIP: Color = Color("#FF9A5C")		## мигающий кончик антенны
const OUTLINE: Color = Color("#2A1E24")
const DANGER: Color = Color("#F0306A")		## визор двойника — цвет опасности
const HURT: Color = Color(1.0, 0.74, 0.64)	## покраснение после урона
const HURT_LINE: Color = Color(1.0, 0.35, 0.32)
const SHADOW: Color = Color(0, 0, 0, 0.28)

## Кэш раскладок: ключ — вариант шлема/аксессуара/ранца, facing и целочисленная
## поза (шаг, подъём, прыжок, работа). Цвет на раскладку не влияет.
static var _cache: Dictionary = {}
const CACHE_MAX: int = 2048

## Части силуэта, обводимые контуром (порядок не важен: контур — первым проходом).
const OUTLINED: Array[StringName] = [&"backpack", &"tank", &"leg_back", &"boot_back", &"torso",
		&"helmet", &"crown", &"brim", &"leg_front", &"boot_front", &"arm", &"glove",
		&"antenna", &"antenna_tip", &"lamp", &"lamp2"]
const LAMPS: Array[StringName] = [&"lamp", &"lamp2"]


## Индекс части i для рисования: неизвестный этой сборке (≥ VARIANTS[i]) — 0.
## Скафандра больше нет (решение владельца, ноябрь 2026: «космонавт совсем не нужен»):
## головы-шлемы 0–3 из старых профилей и чужих сборок рисуются котиком той же по
## счёту головы.
static func resolve(look: int, i: int) -> int:
	var idx: int = Profile.Look.part(look, i)
	if i == Profile.Look.HELMET:
		if idx >= VARIANTS[i]:
			return CAT_HEAD0
		return idx + CAT_HEAD0 if idx < CAT_HEAD0 else idx
	return idx if idx < VARIANTS[i] else 0


## Сколько вариантов части i можно выбрать в меню и с какого индекса (голова — только
## котячьи).
static func pick_range(i: int) -> Vector2i:
	if i == Profile.Look.HELMET:
		return Vector2i(CAT_HEAD0, VARIANTS[i])
	return Vector2i(0, VARIANTS[i])


## Цвет скафандра по look (неизвестный индекс — цвет 0).
static func suit_color(look: int) -> Color:
	return SUIT_COLORS[resolve(look, Profile.Look.COLOR)]


## Цвет героя для подписей и меток: ник над головой, точка на миникарте, строка в списке
## команды. У котика это окрас, а не цвет скафандра прежней игры — иначе у белого Пятныша
## метка оранжевая, а у чёрного Уголька красная, и друга по цвету не найти. Тёмные окрасы
## осветляются, чтобы метку было видно на тёмной карте.
static func tag_color(look: int) -> Color:
	var c: Color = swatch_color(look)
	if c.get_luminance() < 0.35:
		c = c.lightened(0.4)
	return c


static func variant_name(i: int, idx: int) -> String:
	var names: Array = VARIANT_NAMES[i]
	return Tr.s(String(names[idx]) if idx >= 0 and idx < names.size() else String(names[0]))


## Случайный вид из вариантов VARIANTS. rng — свой генератор вызывающего.
static func random_look(rng: RandomNumberGenerator) -> int:
	var parts: PackedInt32Array = PackedInt32Array()
	for i in Profile.Look.PARTS:
		parts.append(rng.randi_range(0, VARIANTS[i] - 1))
	return Profile.Look.pack(parts)


## Случайный котик: голова — одна из котячьих, остальное — любое. «Случайно» в
## меню даёт котика: герои Мурграда — котики (отзыв ребёнка: «жму рандом — а там
## человечек»). Скафандр по-прежнему выбирается стрелками головы.
static func random_cat_look(rng: RandomNumberGenerator) -> int:
	var parts: PackedInt32Array = PackedInt32Array()
	for i in Profile.Look.PARTS:
		if i == Profile.Look.HELMET:
			parts.append(rng.randi_range(CAT_HEAD0, VARIANTS[i] - 1))
		else:
			parts.append(rng.randi_range(0, VARIANTS[i] - 1))
	return Profile.Look.pack(parts)


# ------------------------------------------------------------------ РАСКЛАДКА

## Раскладка частей героя в его локальных координатах (центр корпуса 12×22 —
## начало координат, ступни на y = 11). Все части задаются «лицом вправо» и
## при facing < 0 отражаются относительно x = 0.
##   walk   — фаза шага (Player.walk_anim), breath — фаза дыхания;
##   move   — доля скорости бега 0..1 (|vel.x| / Player.SPEED);
##   air    — в прыжке/падении (ноги врозь, рука назад);
##   work   — копает/чинит перед собой (рука вытянута вперёд);
##   pose   — POSE_STAND, POSE_SIT (на санках), POSE_BOARD* (на сноуборде) или
##            POSE_SKI_SPLIT (трюк на лыжах): у котика.
## Ключи — Rect2: body (габарит фигуры), torso, helmet, visor, visor_top,
## visor_glint, arm, glove, backpack, tank (патрон/второй баллон), leg_back,
## leg_front, boot_back, boot_front, chest, chest_led; по варианту ещё crown
## (высокий шлем), brim (щиток), lamp, lamp2, antenna, antenna_tip.
## light — Vector2, место фонаря на шлеме (есть всегда); facing — ±1.
## Словарь общий (кэш) и только для чтения: дополнять — через duplicate().
static func layout(look: int, facing: int, walk: float, breath: float, move: float,
		air: bool, work: bool, pose: int = POSE_STAND) -> Dictionary:
	# Голова — через resolve: шлемы 0–3 старых профилей, чужих сборок и сценариев —
	# котик той же по счёту головы (по сети и в двойнике космонавт больше не рисуется).
	var helm: int = resolve(look, Profile.Look.HELMET)
	var acc: int = (look >> 8) & 0xF
	var pack: int = (look >> 12) & 0xF
	if acc >= VARIANTS[2]:
		acc = 0
	if pack >= VARIANTS[3]:
		pack = 0
	move = clampf(move, 0.0, 1.0)
	var idle: float = clampf(1.0 - move * 2.8, 0.0, 1.0)
	var sw: float = sin(walk)
	# Шаг — целыми пикселями: ведущая нога на 2 px вперёд и приподнята.
	# На 1 px фигура читалась стоящей: «скользит» (аудит анимаций, #juice).
	var stride: int = 0
	if move > 0.05:
		var st: float = sw * move
		stride = 1 if st > 0.35 else (-1 if st < -0.35 else 0)
	# Подъём корпуса на 1 px: на шаге — когда ноги проходят друг мимо друга,
	# в покое — на вдохе.
	var up: float = 0.0
	if not air:
		if move > 0.3:
			up = -1.0 if absf(sw) < 0.5 else 0.0
		elif sin(breath * 1.8) * idle > 0.5:
			up = -1.0
	if pose != POSE_STAND:
		# Едет сидя или на доске: ноги не шагают, в полёте поза та же; дышит — только стоя на месте.
		stride = 0
		air = false
		up = -1.0 if sin(breath * 1.8) * idle > 0.5 else 0.0
	var feet: float = SIZE.y * 0.5
	# Корпус кренится на 1 px в сторону ведущей ноги: вес переносится.
	var lean: float = float(stride) if not air else 0.0
	var yt: float = -2.0 + up		# верх корпуса
	var yh: float = yt - 9.0		# верх шлема
	var leg_top: float = yt + 8.0
	var fx: float = float(stride)
	var bx: float = -float(stride)
	var f_lift: float = 1.0 if stride > 0 else 0.0
	var b_lift: float = 1.0 if stride < 0 else 0.0
	if air:
		fx = 1.0
		bx = -1.0
		f_lift = 2.0
		b_lift = 1.0
	var f: int = -1 if facing < 0 else 1
	# Раскладка целочисленная: поз немного, их раскладки кэшируются.
	var key: int = (helm << 4) | (acc << 8) | (pack << 12) | ((f + 1) << 16) 			| ((0 if air else stride + 1) << 18) | (int(up < 0.0) << 20) | (int(air) << 21) | (int(work) << 22) | (pose << 23)
	var hit: Variant = _cache.get(key)
	if hit != null:
		return hit
	if helm >= CAT_HEAD0:
		var cl: Dictionary = _cat_layout(helm, pack, f, stride, up, air, work, pose)
		cl.make_read_only()
		if _cache.size() >= CACHE_MAX:
			_cache.clear()
		_cache[key] = cl
		return cl
	var lay: Dictionary = {}
	lay["facing"] = f
	lay["body"] = Rect2(-SIZE.x * 0.5, yh, SIZE.x, feet - yh)
	lay["torso"] = mirror(Rect2(-5.0 + lean, yt, 10.0, 8.0), f)
	lay["helmet"] = mirror(Rect2(-5.0 + lean, yh, 10.0, 9.0), f)
	lay["chest"] = mirror(Rect2(2.0 + lean, yt + 2.0, 3.0, 3.0), f)
	lay["chest_led"] = mirror(Rect2(3.0 + lean, yt + 3.0, 1.0, 1.0), f)
	# Ноги и боты: задняя — с пяткой назад, передняя — носком вперёд.
	lay["leg_back"] = mirror(Rect2(-4.0 + bx, leg_top, 4.0, feet - 2.0 - b_lift - leg_top), f)
	lay["boot_back"] = mirror(Rect2(-5.0 + bx, feet - 2.0 - b_lift, 4.0, 2.0), f)
	lay["leg_front"] = mirror(Rect2(1.0 + fx, leg_top, 4.0, feet - 2.0 - f_lift - leg_top), f)
	lay["boot_front"] = mirror(Rect2(1.0 + fx, feet - 2.0 - f_lift, 5.0, 2.0), f)
	# Рука: вытянута вперёд в работе, отведена назад в прыжке, на шаге — против ноги.
	if work:
		lay["arm"] = mirror(Rect2(1.0, yt + 2.0, 6.0, 3.0), f)
		lay["glove"] = mirror(Rect2(7.0, yt + 2.0, 2.0, 3.0), f)
	else:
		# На шаге рука в противофазе ноге: нога вперёд — рука назад, на 2 px.
		var ax: float = -3.0 if air else -2.0 * float(stride)
		lay["arm"] = mirror(Rect2(-1.0 + ax, yt + 1.0, 3.0, 5.0), f)
		lay["glove"] = mirror(Rect2(-1.0 + ax, yt + 6.0, 3.0, 2.0), f)
	# Шлем и визор по варианту.
	var visor: Rect2
	var top: float = yh
	match helm:
		1:	# высокий шлем с большим визором
			lay["crown"] = mirror(Rect2(-4.0, yh - 2.0, 8.0, 2.0), f)
			top = yh - 2.0
			visor = Rect2(-2.0, yh, 7.0, 6.0)
		2:	# панорамный визор во всю ширину
			visor = Rect2(-4.0, yh + 3.0, 9.0, 3.0)
		3:	# щиток над узкой щелью
			lay["brim"] = mirror(Rect2(-1.0, yh + 2.0, 8.0, 1.0), f)
			visor = Rect2(0.0, yh + 3.0, 5.0, 2.0)
		_:	# квадратный шлем, визор на передней половине
			visor = Rect2(-1.0, yh + 2.0, 6.0, 4.0)
	lay["visor"] = mirror(visor, f)
	lay["visor_top"] = mirror(Rect2(visor.position.x, visor.position.y, visor.size.x, 1.0), f)
	lay["visor_glint"] = mirror(Rect2(visor.position.x + 1.0, visor.position.y, 2.0, 1.0), f)
	# Аксессуар: фонарь на переднем углу шлема, антенна на заднем.
	lay["light"] = Vector2(5.0 * f, yh)
	match acc:
		0:
			lay["lamp"] = mirror(Rect2(4.0, yh - 1.0, 2.0, 2.0), f)
		1:
			lay["antenna"] = mirror(Rect2(-4.0, top - 4.0, 1.0, 4.0), f)
			lay["antenna_tip"] = mirror(Rect2(-5.0, top - 6.0, 2.0, 2.0), f)
		3:
			lay["lamp"] = mirror(Rect2(4.0, yh - 1.0, 2.0, 2.0), f)
			lay["lamp2"] = mirror(Rect2(1.0, top - 1.0, 2.0, 2.0), f)
	# Ранец за спиной; tank — жёлтый патрон фильтра или второй баллон.
	match pack:
		1:	# удлинённый ранец
			lay["backpack"] = mirror(Rect2(-9.0, yt - 1.0, 4.0, 11.0), f)
			lay["tank"] = mirror(Rect2(-10.0, yt + 2.0, 1.0, 6.0), f)
		2:	# два баллона
			lay["backpack"] = mirror(Rect2(-7.0, yt - 1.0, 2.0, 9.0), f)
			lay["tank"] = mirror(Rect2(-10.0, yt, 2.0, 8.0), f)
		3:	# компактный ранец, патрон сверху
			lay["backpack"] = mirror(Rect2(-8.0, yt + 1.0, 3.0, 5.0), f)
			lay["tank"] = mirror(Rect2(-8.0, yt, 3.0, 1.0), f)
		_:	# ранец-фильтр спор
			lay["backpack"] = mirror(Rect2(-9.0, yt, 4.0, 7.0), f)
			lay["tank"] = mirror(Rect2(-10.0, yt + 2.0, 1.0, 4.0), f)
	lay.make_read_only()
	if _cache.size() >= CACHE_MAX:
		_cache.clear()
	_cache[key] = lay
	return lay


## Отражение прямоугольника относительно оси героя, если он смотрит влево.
static func mirror(r: Rect2, f: int) -> Rect2:
	if f >= 0:
		return r
	return Rect2(-r.end.x, r.position.y, r.size.x, r.size.y)


# ------------------------------------------------------------------ РИСУНОК

## Рисует героя на canvas (внутри его _draw) в локальных координатах героя.
## Преобразование холста не трогает: двойник отражает рисунок своим.
## Присед перед прыжком: торс на 1 px ниже и на 1 px короче. Шлем, визор и
## фонарь остаются — сжимается только корпус. Раскладка должна быть копией:
## кэш layout общий.
static func squash(lay: Dictionary) -> void:
	for k in ["torso", "chest", "chest_led"]:
		var r: Rect2 = lay[k]
		r.position.y += 1.0
		if k == "torso":
			r.size.y -= 1.0
		lay[k] = r


## Тень у ступней: для превью, окон и тех, кто всегда стоит на земле. state.shadow == false —
## не рисовать: тень на земле положит GroundShadow.
static func _shadow(canvas: CanvasItem) -> void:
	var feet: float = SIZE.y * 0.5
	canvas.draw_rect(Rect2(-7.0, feet, 14.0, 1.0), SHADOW)
	canvas.draw_rect(Rect2(-5.0, feet + 1.0, 10.0, 1.0), SHADOW)


static func draw(canvas: CanvasItem, lay: Dictionary, look: int, state: Dictionary) -> void:
	if lay.has("cat"):
		_draw_cat(canvas, lay, look, state)
		return
	var flash: float = state.get("flash", 0.0)
	var breath: float = state.get("breath", 0.0)
	var impostor: bool = state.get("impostor", false)
	var tint_k: float = state.get("tint_k", 0.0)
	var ci: int = look & 0xF
	var pack: int = (look >> 12) & 0xF
	var pc: Color = SUIT_COLORS[ci if ci < VARIANTS[0] else 0]
	var c2: Color = FABRIC
	var c2d: Color = FABRIC_D
	var vis: Color = VISOR
	var out: Color = OUTLINE
	if tint_k > 0.0:
		var tint: Color = state.get("tint", Color.WHITE)
		pc = pc.lerp(tint, tint_k)
		c2 = c2.lerp(tint, tint_k * 0.6)
		c2d = c2d.lerp(tint, tint_k * 0.6)
	# Покраснение после урона: ткань теплеет, контур краснеет.
	if flash > 0.0:
		pc = pc.lerp(HURT, flash * 0.85)
		c2 = c2.lerp(HURT, flash * 0.6)
		out = out.lerp(HURT_LINE, flash)
	var pd: Color = pc.darkened(0.28)
	var boot: Color = c2d.darkened(0.35)

	# Тень — плоская, ступенькой. В мире её кладёт на землю сам хозяин рисунка
	# (GroundShadow): в прыжке она остаётся внизу, у края уступа обрезана.
	if state.get("shadow", true):
		_shadow(canvas)
	# Контур 1 px вокруг всего силуэта — первым проходом, под заливкой.
	for k in OUTLINED:
		var o: Variant = lay.get(k)
		if o != null:
			canvas.draw_rect((o as Rect2).grow(1.0), out)

	# Ранец и патрон / баллоны.
	var bp: Rect2 = lay["backpack"]
	var tk: Rect2 = lay["tank"]
	if pack == 2:
		for r: Rect2 in [bp, tk]:
			canvas.draw_rect(r, c2)
			canvas.draw_rect(Rect2(r.position.x, r.end.y - 2.0, r.size.x, 2.0), c2d)
			canvas.draw_rect(Rect2(r.position.x, r.position.y + 2.0, r.size.x, 1.0), HAZARD)
	else:
		canvas.draw_rect(bp, c2d)
		canvas.draw_rect(Rect2(bp.position.x, bp.position.y, bp.size.x, 1.0), c2)
		canvas.draw_rect(tk, HAZARD)
	# Задняя нога — темнее.
	canvas.draw_rect(lay["leg_back"], pd)
	canvas.draw_rect(lay["boot_back"], boot)
	# Корпус: светлая строка сверху, пояс, нагрудник с огоньком.
	var t: Rect2 = lay["torso"]
	canvas.draw_rect(t, pc)
	canvas.draw_rect(Rect2(t.position.x, t.position.y, t.size.x, 1.0), pc.lightened(0.2))
	canvas.draw_rect(Rect2(t.position.x, t.end.y - 2.0, t.size.x, 2.0), c2d)
	canvas.draw_rect(lay["chest"], c2)
	canvas.draw_rect(lay["chest_led"], LED)
	# Передняя нога.
	canvas.draw_rect(lay["leg_front"], pc)
	canvas.draw_rect(lay["boot_front"], boot)
	# Шлем: светлая ткань, ворот снизу.
	var h: Rect2 = lay["helmet"]
	var crown: Variant = lay.get(&"crown")
	if crown != null:
		canvas.draw_rect(crown, c2)
	canvas.draw_rect(h, c2)
	if crown == null:
		canvas.draw_rect(Rect2(h.position.x, h.position.y, h.size.x, 1.0), c2.lightened(0.1))
	canvas.draw_rect(Rect2(h.position.x, h.end.y - 1.0, h.size.x, 1.0), c2d)
	var brim: Variant = lay.get(&"brim")
	if brim != null:
		canvas.draw_rect(brim, c2d)
	# Визор. У двойника — цвет опасности, вспыхивает (state.lit).
	var vtop: Color = VISOR_TOP
	if impostor:
		var lit: bool = state.get("lit", true)
		vis = DANGER.lightened(0.15) if lit else DANGER.darkened(0.45)
		vtop = DANGER.lightened(0.45) if lit else DANGER.darkened(0.3)
	canvas.draw_rect(lay["visor"], vis)
	canvas.draw_rect(lay["visor_top"], vtop)
	canvas.draw_rect(lay["visor_glint"], VISOR_HI)
	# Рука поверх корпуса, перчатка — тканью.
	canvas.draw_rect(lay["arm"], pd)
	canvas.draw_rect(lay["glove"], c2d)
	# Аксессуар: фонарь светит ровно с лёгким ореолом, кончик антенны мигает.
	var pulse: float = 0.5 + 0.5 * sin(breath * 6.0)
	var ant: Variant = lay.get(&"antenna")
	if ant != null:
		canvas.draw_rect(ant, c2d)
		var tip: Rect2 = lay["antenna_tip"]
		canvas.draw_rect(tip, LAMP_OFF if impostor else ANT_TIP.lerp(Color.WHITE, pulse * 0.3))
		if not impostor:
			canvas.draw_rect(tip.grow(1.0), Color(ANT_TIP, 0.18 + 0.22 * pulse))
	for k in LAMPS:
		var l: Variant = lay.get(k)
		if l == null:
			continue
		if impostor:
			canvas.draw_rect(l, LAMP_OFF)
		else:
			canvas.draw_rect(l, LAMP)
			canvas.draw_rect((l as Rect2).grow(1.0), Color(LAMP, 0.16 + 0.12 * pulse))


# ------------------------------------------------------------------ РАСКЛАДКА КОТИКА

## Раскладка котика: те же ключи, что у скафандра (helmet — голова, visor — глаза,
## glove — лапка, backpack — что за спиной: на него садятся элитры), плюс части
## котика: ear_back, ear_front (ступеньки к кончику), antenna (усики), tail
## (завиток), arm_back, eye_b, eye_f. Чиби-пропорции рисунка: голова 14×11 —
## почти половина роста, тело 8×10, короткие лапки, хвост завитком вверх.
static func _cat_layout(head: int, pack: int, f: int, stride: int, up: float, air: bool,
		work: bool, pose: int = POSE_STAND) -> Dictionary:
	var feet: float = SIZE.y * 0.5
	# Сидит на санках или присел на доске: голова, тело и хвост ниже на drop.
	var grab: bool = pose == POSE_BOARD_GRAB
	var board: bool = pose == POSE_BOARD or pose == POSE_BOARD_DOWN or pose == POSE_BOARD_UP or grab
	var drop: float = 0.0
	if pose == POSE_SIT:
		drop = SIT_DROP
	elif grab:
		drop = GRAB_TUCK
	elif board:
		drop = BOARD_CROUCH
	var hy: float = -15.0 + up + drop  # верх головы
	var by: float = hy + 10.0          # верх тела
	var leg: float = 4.0 + drop        # верх лапок (сидя — низ тела на сиденье)
	var fx: float = float(stride)
	var bx: float = -float(stride)
	var fl: float = 1.0 if stride > 0 else 0.0
	var bl: float = 1.0 if stride < 0 else 0.0
	if air:
		fx = 1.0
		bx = -1.0
		fl = 2.0
		bl = 1.0
	var lay: Dictionary = {}
	lay["facing"] = f
	lay["cat"] = true
	lay["body"] = Rect2(-SIZE.x * 0.5, hy - 4.0, SIZE.x, feet - hy + 4.0)
	lay["helmet"] = mirror(Rect2(-7.0, hy, 14.0, 11.0), f)
	lay["head_v"] = mirror(Rect2(-6.0, hy, 12.0, 11.0), f)
	lay["head_h"] = mirror(Rect2(-7.0, hy + 1.0, 14.0, 9.0), f)
	# Голова повёрнута туда же, куда тело (отзыв ребёнка: «голова и тело смотрят в
	# разные стороны»): носик-мордочка торчит вперёд, дальний глаз уже ближнего,
	# нос и рот — у переднего края.
	lay["snout"] = mirror(Rect2(7.0, hy + 5.0, 1.0, 4.0), f)
	lay["eye_b"] = mirror(Rect2(-2.0, hy + 3.0, 2.0, 4.0), f)
	lay["eye_f"] = mirror(Rect2(2.0, hy + 3.0, 3.0, 4.0), f)
	lay["visor"] = mirror(Rect2(-2.0, hy + 3.0, 7.0, 4.0), f)
	lay["visor_top"] = mirror(Rect2(-2.0, hy + 3.0, 7.0, 1.0), f)
	lay["visor_glint"] = mirror(Rect2(-2.0, hy + 3.0, 1.0, 1.0), f)
	lay["nose"] = mirror(Rect2(6.0, hy + 6.0, 2.0, 1.0), f)
	lay["mouth"] = mirror(Rect2(6.0, hy + 8.0, 1.0, 1.0), f)
	var ear_b: Array = []
	var ear_f: Array = []
	if head == CAT_HEAD0 + 3:
		# Вислоушки: ушки загнуты вниз по бокам головы.
		ear_b = [Rect2(-7.0, hy - 1.0, 4.0, 1.0), Rect2(-8.0, hy - 1.0, 1.0, 4.0)]
		ear_f = [Rect2(3.0, hy - 1.0, 4.0, 1.0), Rect2(7.0, hy - 1.0, 1.0, 4.0)]
	else:
		ear_b = [Rect2(-7.0, hy - 1.0, 5.0, 1.0), Rect2(-7.0, hy - 2.0, 4.0, 1.0),
				Rect2(-7.0, hy - 3.0, 3.0, 1.0), Rect2(-7.0, hy - 4.0, 2.0, 1.0)]
		ear_f = [Rect2(2.0, hy - 1.0, 5.0, 1.0), Rect2(3.0, hy - 2.0, 4.0, 1.0),
				Rect2(4.0, hy - 3.0, 3.0, 1.0), Rect2(5.0, hy - 4.0, 2.0, 1.0)]
		if head == CAT_HEAD0 + 2:
			# Кисточки на кончиках ушей, как у рыси.
			ear_b.append(Rect2(-7.0, hy - 5.0, 1.0, 1.0))
			ear_f.append(Rect2(6.0, hy - 5.0, 1.0, 1.0))
	lay["ear_back"] = _mirror_all(ear_b, f)
	lay["ear_front"] = _mirror_all(ear_f, f)
	if head == CAT_HEAD0 + 1:
		# Усики-антенны инопланетного котика с шариками на концах.
		lay["antenna"] = _mirror_all([Rect2(-2.0, hy - 3.0, 1.0, 3.0), Rect2(1.0, hy - 3.0, 1.0, 3.0)], f)
		lay["antenna_tip"] = mirror(Rect2(-3.0, hy - 5.0, 2.0, 2.0), f)
		lay["antenna_tip2"] = mirror(Rect2(1.0, hy - 5.0, 2.0, 2.0), f)
	var ty: float = up + drop
	lay["tail"] = _mirror_all([Rect2(-6.0, 1.0 + ty, 2.0, 2.0), Rect2(-8.0, -1.0 + ty, 2.0, 3.0),
			Rect2(-9.0, -4.0 + ty, 2.0, 3.0), Rect2(-8.0, -5.0 + ty, 2.0, 1.0)], f)
	lay["torso"] = mirror(Rect2(-4.0, by, 8.0, leg - by + 1.0), f)
	lay["chest"] = mirror(Rect2(0.0, by, 4.0, 2.0), f)
	lay["chest_led"] = mirror(Rect2(1.0, by, 1.0, 1.0), f)   # бубенчик на ошейнике
	if pose == POSE_SIT:
		# Сидит: лапки вытянуты вперёд над сиденьем, дальняя — на пиксель выше и дальше.
		lay["leg_back"] = mirror(Rect2(1.0, leg - 3.0, 8.0, 3.0), f)
		lay["boot_back"] = mirror(Rect2(7.0, leg - 3.0, 2.0, 3.0), f)
		lay["leg_front"] = mirror(Rect2(0.0, leg - 2.0, 8.0, 3.0), f)
		lay["boot_front"] = mirror(Rect2(6.0, leg - 2.0, 2.0, 3.0), f)
	elif board:
		# Стойка сноубордиста: лапки врозь, каждая на своём креплении доски, носками к зрителю.
		var reach: float = 0.0
		if pose == POSE_BOARD_DOWN:
			reach = BOARD_REACH
		elif pose == POSE_BOARD_UP:
			reach = -BOARD_REACH
		lay["leg_back"] = mirror(Rect2(-5.0, leg, 3.0, feet - reach - leg), f)
		lay["boot_back"] = mirror(Rect2(-5.0, feet - reach - 2.0, 3.0, 2.0), f)
		lay["leg_front"] = mirror(Rect2(2.0, leg, 3.0, feet + reach - leg), f)
		lay["boot_front"] = mirror(Rect2(2.0, feet + reach - 2.0, 3.0, 2.0), f)
	elif pose == POSE_SKI_SPLIT:
		# «Ножницы» лыжника: задняя лапка отведена назад, передняя вынесена вперёд и выше.
		lay["leg_back"] = mirror(Rect2(-5.0, leg, 3.0, feet - leg), f)
		lay["boot_back"] = mirror(Rect2(-5.0, feet - 2.0, 4.0, 2.0), f)
		lay["leg_front"] = mirror(Rect2(2.0, leg, 3.0, feet - SPLIT_LIFT - leg), f)
		lay["boot_front"] = mirror(Rect2(2.0, feet - SPLIT_LIFT - 2.0, 4.0, 2.0), f)
	else:
		# Ножки в профиль: ступни носками вперёд (на клетку длиннее вперёд).
		lay["leg_back"] = mirror(Rect2(-3.0 + bx, leg, 3.0, feet - leg - bl), f)
		lay["boot_back"] = mirror(Rect2(-3.0 + bx, feet - 2.0 - bl, 4.0, 2.0), f)
		lay["leg_front"] = mirror(Rect2(0.0 + fx, leg, 3.0, feet - leg - fl), f)
		lay["boot_front"] = mirror(Rect2(0.0 + fx, feet - 2.0 - fl, 4.0, 2.0), f)
	# Лапки (отзыв ребёнка: «руки странно выглядят»): ближняя — пухлая, свисает от
	# плеча и качается в такт шагу, внизу подушечка; дальняя — за телом, видна краем.
	# Как на рисунке ребёнка: лапки свисают по бокам тела, а не полоской по животу.
	if work:
		lay["arm"] = mirror(Rect2(2.0, by + 2.0, 5.0, 2.0), f)
		lay["glove"] = mirror(Rect2(7.0, by + 1.0, 2.0, 4.0), f)
		lay["arm_over"] = true
	elif grab:
		# Грэб: ближняя лапка тянется вниз между лапками и держит доску за край.
		lay["arm"] = mirror(Rect2(-1.0, by + 4.0, 3.0, feet - 2.0 - (by + 4.0)), f)
		lay["glove"] = mirror(Rect2(-1.0, feet - 2.0, 3.0, 2.0), f)
		lay["arm_over"] = true
		lay["arm_back"] = mirror(Rect2(-7.0, by + 1.0, 3.0, 6.0), f)
	elif board or pose == POSE_SKI_SPLIT:
		# Ближняя лапка впереди и чуть ниже плеча — держит равновесие.
		lay["arm"] = mirror(Rect2(3.0, by + 3.0, 4.0, 2.0), f)
		lay["glove"] = mirror(Rect2(7.0, by + 3.0, 2.0, 3.0), f)
		lay["arm_over"] = true
		lay["arm_back"] = mirror(Rect2(-7.0, by + 1.0, 3.0, 6.0), f)
	else:
		var ax: float = -1.0 if air else float(stride)
		lay["arm"] = mirror(Rect2(4.0 + ax, by + 1.0, 3.0, 4.0), f)
		lay["glove"] = mirror(Rect2(4.0 + ax, by + 5.0, 3.0, 2.0), f)
		var axb: float = 1.0 if air else -float(stride)
		lay["arm_back"] = mirror(Rect2(-7.0 + axb, by + 1.0, 3.0, 6.0), f)
	match pack:
		0:	# рюкзачок за спиной
			lay["backpack"] = mirror(Rect2(-7.0, by + 1.0, 3.0, 5.0), f)
			lay["tank"] = mirror(Rect2(-7.0, by + 1.0, 3.0, 1.0), f)
		1:	# сумка через плечо — у бедра
			lay["backpack"] = mirror(Rect2(-6.0, by + 5.0, 3.0, 3.0), f)
			lay["tank"] = mirror(Rect2(-6.0, by + 5.0, 3.0, 1.0), f)
		2:	# плащ за спиной
			lay["backpack"] = mirror(Rect2(-6.0, by, 3.0, 9.0), f)
			lay["tank"] = mirror(Rect2(-7.0, by + 3.0, 1.0, 6.0), f)
		_:	# ничего: элитры садятся прямо на спину
			lay["backpack"] = mirror(Rect2(-5.0, by + 1.0, 1.0, 4.0), f)
			lay["tank"] = mirror(Rect2(-5.0, by + 1.0, 1.0, 1.0), f)
	lay["light"] = Vector2(4.0 * f, hy)
	return lay


static func _mirror_all(rs: Array, f: int) -> Array:
	var out: Array = []
	for r in rs:
		out.append(mirror(r, f))
	return out


# ------------------------------------------------------------------ РИСУНОК КОТИКА

## Котик в Avatar.draw: каждая часть — контур 1 px и заливка, сзади наперёд.
## Узор окраса (пятна, полоски, «фрак», сиамские кончики) кладётся от частей
## раскладки — у присевшего котика пятна едут вместе с телом.
static func _draw_cat(canvas: CanvasItem, lay: Dictionary, look: int, state: Dictionary) -> void:
	var flash: float = state.get("flash", 0.0)
	var impostor: bool = state.get("impostor", false)
	var tint_k: float = state.get("tint_k", 0.0)
	var coat: Dictionary = cat_coat(look)
	var acc: int = resolve(look, Profile.Look.ACCESSORY)
	var pack: int = resolve(look, Profile.Look.PACK)
	var pat: String = String(coat["pat"])
	var base: Color = coat["base"]
	var p1: Color = coat["p1"]
	var p2: Color = coat["p2"]
	var iris: Color = coat["iris"]
	var out: Color = OUTLINE
	if tint_k > 0.0:
		var tint: Color = state.get("tint", Color.WHITE)
		base = base.lerp(tint, tint_k)
		p1 = p1.lerp(tint, tint_k * 0.6)
		p2 = p2.lerp(tint, tint_k * 0.6)
	if flash > 0.0:
		base = base.lerp(HURT, flash * 0.6)
		out = out.lerp(HURT_LINE, flash)
	var shade: Color = base.darkened(0.12)
	if impostor:
		var lit: bool = state.get("lit", true)
		iris = DANGER.lightened(0.15) if lit else DANGER.darkened(0.45)
	var f: int = int(lay.get("facing", 1))
	var h: Rect2 = lay["helmet"]
	var hy: float = h.position.y
	var t: Rect2 = lay["torso"]
	var by: float = t.position.y

	if state.get("shadow", true):
		_shadow(canvas)

	# Плащ — самым задним слоем.
	if pack == 2:
		_part(canvas, [lay["backpack"], lay["tank"]], CAT_CAPE, out)
	# Хвост завитком: цвет и кончик — по окрасу.
	var tail: Array = lay["tail"]
	var tail_c: Color = p2 if pat == "spots" else (p1 if pat == "points" else base)
	_part(canvas, tail, tail_c, out)
	match pat:
		"spots":
			_fill(canvas, [tail[2], tail[3]], p1)
		"stripes":
			_fill(canvas, [_row(tail[1], 1.0), _row(tail[2], 1.0)], p1)
		"tuxedo":
			_fill(canvas, [tail[3]], p2)
	# Одёжка биома на лапках: варежки и валенки (BiomeStyle.OUTFITS).
	var outfit: Dictionary = state.get("outfit", {})
	# Своя шапка из ателье (ADR-010, А4, § 7д): полоски Atelier.hat_runs. Она вместо шапки края —
	# ушки при ней видны, — и под ней не видно бантика и грибной шляпки.
	var hat_runs: Array = state.get("hat_stitch", [])
	var own_hat: bool = not hat_runs.is_empty()
	if own_hat and outfit.has("hat"):
		outfit = outfit.duplicate()
		outfit.erase("hat")
	var hat: String = String(outfit.get("hat", ""))
	var mittens: bool = String(outfit.get("paws", "")) == "mittens"
	var valenki: bool = String(outfit.get("feet", "")) == "valenki"
	# Дальняя лапка — тенью, за рюкзачком. Её могла поднять реакция (CatReactions.pose).
	if lay.has("limbs_back"):
		for limb: Array in lay["limbs_back"]:
			_cat_limb(canvas, limb, p1 if pat == "points" else shade, out, mittens, MITTEN.darkened(0.2))
	elif lay.has("arm_back"):
		_part(canvas, [lay["arm_back"]], p1 if pat == "points" else shade, out)
		if mittens:
			canvas.draw_rect(_row(lay["arm_back"], 2.0, true), MITTEN.darkened(0.2))
	# Рюкзачок за спиной.
	if pack == 0:
		_part(canvas, [lay["backpack"]], CAT_BAG, out)
		_fill(canvas, [lay["tank"]], CAT_BAG_HI)
	# Задняя нога — тенью.
	_part(canvas, [lay["leg_back"]], shade, out)
	_paw(canvas, lay["boot_back"], pat, p1, p2, true)
	if valenki:
		_valenok(canvas, lay["boot_back"], true)
	# Ближняя лапка висит сбоку груди — рисуем до тела: контур тела отделяет её.
	if not lay.get("arm_over", false) and not lay.has("limbs"):
		_cat_arm(canvas, lay, pat, base, p1, out, f, mittens)
	# Тело.
	_part(canvas, [t], base, out)
	match pat:
		"spots":
			_fill(canvas, [lay["chest"]], p1)
		"stripes":
			_fill(canvas, [mirror(Rect2(-1.0, by + 3.0, 3.0, 4.0), f)], p2)
			_fill(canvas, [mirror(Rect2(-4.0, by + 2.0, 2.0, 1.0), f), mirror(Rect2(-4.0, by + 5.0, 2.0, 1.0), f)], p1)
		"tuxedo":
			_fill(canvas, [mirror(Rect2(0.0, by, 3.0, 6.0), f)], p2)
		"stars":
			_fill(canvas, [mirror(Rect2(-2.0, by + 3.0, 1.0, 1.0), f), mirror(Rect2(1.0, by + 6.0, 1.0, 1.0), f)], p2)
	# Свой рисунок из ателье (Atelier): вышит на грудке — поверх узора окраса, под ремнём
	# сумки, бубенчиком и фартуком. state["stitch"] — полоски Atelier.runs. Нитки света на нём
	# не темнеют (state["amb"]) и дышат в такт фонарю (фаза breath).
	var stitched: Array = state.get("stitch", [])
	if not stitched.is_empty():
		Atelier.draw(canvas, t, f, stitched, flash, state.get("amb", Color.WHITE), float(state.get("breath", 0.0)))
	if pack == 1:
		# Ремень сумки наискосок через грудь и сама сумка у бедра.
		var strap: Array = []
		for i in 6:
			strap.append(mirror(Rect2(2.0 - float(i), by + float(i), 1.0, 1.0), f))
		_fill(canvas, strap, CAT_BAG)
		_part(canvas, [lay["backpack"]], CAT_BAG, out)
		_fill(canvas, [lay["tank"]], CAT_BAG_HI)
	_fill(canvas, [lay["chest_led"]], HAZARD)
	# Фартук работника (docs/workers.md): расколдованный котик-ниндзя у рабочего места.
	if String(outfit.get("body", "")) == "apron":
		_apron(canvas, f, by, outfit.get("apron", APRON), out)
		# Вышивка на фартуке (ADR-010, А4): наряд, который хозяин выбрал работникам, — полоски
		# Atelier.runs, по форме фартука; кайма, пояс и лямки — цвета фартука.
		var crew: Array = state.get("apron_stitch", [])
		if not crew.is_empty():
			Atelier.draw(canvas, t, f, crew, flash, Color.WHITE, float(state.get("breath", 0.0)), apron_rects(f, by))
	# Передняя нога.
	_part(canvas, [lay["leg_front"]], base, out)
	_paw(canvas, lay["boot_front"], pat, p1, p2, false)
	if valenki:
		_valenok(canvas, lay["boot_front"], false)
	# Ушки: у пятнистого переднее ушко — тёмным пятном, как на рисунке.
	var ear_f_c: Color = p1 if pat == "spots" or pat == "points" else base
	var ear_b_c: Color = p1 if pat == "points" else base
	var ears_hidden: bool = HATS_OVER_EARS.has(hat)
	if not ears_hidden:
		_part(canvas, lay["ear_back"], ear_b_c, out)
		_part(canvas, lay["ear_front"], ear_f_c, out)
	# Усики-антенны.
	if lay.has("antenna"):
		_part(canvas, lay["antenna"], p1 if pat == "stripes" else base.darkened(0.25), out)
		var tip_c: Color = CAT_ANT_TIP if not impostor else LAMP_OFF
		_part(canvas, [lay["antenna_tip"], lay["antenna_tip2"]], tip_c, out)
	# Голова — скруглённый квадрат: крест из двух прямоугольников.
	_part(canvas, [lay["head_v"], lay["head_h"], lay["snout"]], base, out)
	match pat:
		"spots":
			_fill(canvas, [mirror(Rect2(-2.0, hy, 5.0, 2.0), f), mirror(Rect2(3.0, hy, 3.0, 2.0), f),
					mirror(Rect2(-7.0, hy + 6.0, 3.0, 2.0), f)], p1)
			_fill(canvas, [mirror(Rect2(-2.0, hy, 4.0, 2.0), f), mirror(Rect2(3.0, hy + 7.0, 2.0, 2.0), f)], p2)
		"stripes":
			_fill(canvas, [mirror(Rect2(-2.0, hy, 1.0, 2.0), f), mirror(Rect2(0.0, hy, 1.0, 3.0), f),
					mirror(Rect2(2.0, hy, 1.0, 2.0), f), mirror(Rect2(-7.0, hy + 6.0, 2.0, 1.0), f),
					mirror(Rect2(-7.0, hy + 8.0, 2.0, 1.0), f), mirror(Rect2(3.0, hy + 8.0, 2.0, 1.0), f)], p1)
		"points":
			_fill(canvas, [mirror(Rect2(3.0, hy + 5.0, 5.0, 5.0), f)], p1)
		"tuxedo":
			_fill(canvas, [mirror(Rect2(3.0, hy + 7.0, 5.0, 3.0), f)], p2)
		"stars":
			_fill(canvas, [mirror(Rect2(-5.0, hy + 1.0, 1.0, 1.0), f), mirror(Rect2(3.0, hy + 1.0, 1.0, 1.0), f),
					mirror(Rect2(-6.0, hy + 8.0, 1.0, 1.0), f)], p2)
	# Хохолок пятнистого — три волоска над макушкой, как на рисунке.
	if pat == "spots" and hat == "" and not own_hat:
		_part(canvas, [mirror(Rect2(-1.0, hy - 1.0, 1.0, 1.0), f), mirror(Rect2(1.0, hy - 1.0, 1.0, 1.0), f)], p2, out)
	# Глаза: большие, блик сверху у края, радужка снизу с другой стороны.
	for k in ["eye_b", "eye_f"]:
		var e: Rect2 = lay[k]
		canvas.draw_rect(e, CAT_EYE if not impostor else DANGER.darkened(0.55))
		var ir: Rect2 = Rect2(e.end.x - 1.0, e.position.y + 2.0, 1.0, 2.0) if f > 0 \
				else Rect2(e.position.x, e.position.y + 2.0, 1.0, 2.0)
		canvas.draw_rect(ir, iris)
		var gl: Rect2 = Rect2(e.position.x, e.position.y, 1.0, 1.0) if f > 0 \
				else Rect2(e.end.x - 1.0, e.position.y, 1.0, 1.0)
		canvas.draw_rect(gl, Color.WHITE)
	canvas.draw_rect(lay["nose"], CAT_PINK)
	canvas.draw_rect(lay["mouth"], out)
	# Одёжка. Под шапкой биома своя шапочка, бантик и очки не видны (шарфик — на шее).
	if hat != "" and acc != 0:
		acc = 2
	if outfit.has("eyes") and acc == 3:
		acc = 2
	if own_hat and (acc == 1 or acc == 4):
		acc = 2
	match acc:
		0:	# шарфик с хвостиком
			_part(canvas, [mirror(Rect2(-5.0, by - 1.0, 10.0, 2.0), f), mirror(Rect2(-6.0, by, 2.0, 4.0), f)], CAT_SCARF, out)
		1:	# бантик на заднем ушке
			_part(canvas, [mirror(Rect2(-8.0, hy - 3.0, 2.0, 2.0), f), mirror(Rect2(-5.0, hy - 3.0, 2.0, 2.0), f),
					mirror(Rect2(-6.0, hy - 2.0, 1.0, 1.0), f)], CAT_BOW, out)
		3:	# очки-гогглы на лбу
			_part(canvas, [mirror(Rect2(-6.0, hy + 1.0, 12.0, 1.0), f)], CAT_GOGGLE, out)
			_part(canvas, [mirror(Rect2(-3.0, hy, 3.0, 2.0), f), mirror(Rect2(2.0, hy, 3.0, 2.0), f)], CAT_LENS, out)
		4:	# грибная шляпка: красный купол с белыми пятнышками между ушками
			_mush_hat(canvas, f, hy, out)
	if not outfit.is_empty():
		_draw_outfit(canvas, outfit, f, hy, out)
	if own_hat:
		Atelier.draw_hat(canvas, hy, f, hat_runs, out, flash, state.get("amb", Color.WHITE), float(state.get("breath", 0.0)))
	# Лапка вперёд (копает, чинит) — поверх тела. Туда же — те, что подняла реакция.
	if lay.has("limbs"):
		for limb: Array in lay["limbs"]:
			_cat_limb(canvas, limb, p1 if pat == "points" else base, out, mittens, MITTEN)
	elif lay.get("arm_over", false):
		_cat_arm(canvas, lay, pat, base, p1, out, f, mittens)


## Поднятая лапка: рукав с ладошкой одним силуэтом, а на ладошке подушечка или варежка.
static func _cat_limb(canvas: CanvasItem, limb: Array, fur: Color, out: Color, mittens: bool, mitten: Color) -> void:
	_part(canvas, limb[0], fur, out)
	if mittens:
		canvas.draw_rect(limb[1], mitten)
	else:
		canvas.draw_rect(limb[2], CAT_PINK)


## Ближняя лапка одним силуэтом с подушечкой; розовое пятнышко — снизу спереди.
static func _cat_arm(canvas: CanvasItem, lay: Dictionary, pat: String, base: Color, p1: Color, out: Color,
		f: int, mittens: bool = false) -> void:
	var arm_c: Color = p1 if pat == "points" else base
	_part(canvas, [lay["arm"], lay["glove"]], arm_c, out)
	var g: Rect2 = lay["glove"]
	if mittens:
		# Варежка: красная вязаная, белый отворот сверху.
		canvas.draw_rect(g, MITTEN)
		canvas.draw_rect(_row(g, 1.0), MITTEN_CUFF)
		return
	var pad: Rect2 = Rect2(g.end.x - 2.0, g.end.y - 1.0, 2.0, 1.0) if f > 0 \
			else Rect2(g.position.x, g.end.y - 1.0, 2.0, 1.0)
	canvas.draw_rect(pad, CAT_PINK)


## Валенок на лапке: серый войлок, у ближнего — светлая кромка голенища.
static func _valenok(canvas: CanvasItem, r: Rect2, back: bool) -> void:
	canvas.draw_rect(r, VALENKI.darkened(0.2) if back else VALENKI)
	if not back:
		canvas.draw_rect(_row(r, 1.0), VALENKI_HI)


## Фартук поверх тела (тело 8×10 от by): нагрудник с лямками, юбочка с кармашком, пояс
## и бантик завязки за спиной — он один торчит из силуэта, поэтому с контуром.
## Где на фартуке вышивка (by — верх тела): нагрудник под светлой кромкой и полотнище под
## поясом. Края фартука остаются его цветом — работника по-прежнему узнают издали.
static func apron_rects(f: int, by: float) -> Array:
	return [mirror(Rect2(-1.0, by + 2.0, 5.0, 2.0), f), mirror(Rect2(-3.0, by + 5.0, 7.0, 5.0), f)]


static func _apron(canvas: CanvasItem, f: int, by: float, col: Color, out: Color) -> void:
	var dark: Color = col.darkened(0.28)
	_part(canvas, [mirror(Rect2(-6.0, by + 4.0, 2.0, 2.0), f)], dark, out)
	_fill(canvas, [mirror(Rect2(-1.0, by + 1.0, 5.0, 3.0), f), mirror(Rect2(-3.0, by + 4.0, 7.0, 6.0), f)], col)
	_fill(canvas, [mirror(Rect2(-4.0, by + 4.0, 8.0, 1.0), f), mirror(Rect2(0.0, by + 6.0, 3.0, 2.0), f),
			mirror(Rect2(-1.0, by, 1.0, 1.0), f), mirror(Rect2(3.0, by, 1.0, 1.0), f)], dark)
	_fill(canvas, [mirror(Rect2(-1.0, by + 1.0, 5.0, 1.0), f)], col.lightened(0.25))


## Грибная шляпка: красный купол с белыми пятнышками между ушками.
static func _mush_hat(canvas: CanvasItem, f: int, hy: float, out: Color) -> void:
	_part(canvas, [mirror(Rect2(-7.0, hy - 2.0, 14.0, 2.0), f), mirror(Rect2(-5.0, hy - 4.0, 10.0, 2.0), f),
			mirror(Rect2(-3.0, hy - 5.0, 6.0, 1.0), f)], CAT_MUSH, out)
	_fill(canvas, [mirror(Rect2(-4.0, hy - 3.0, 2.0, 1.0), f), mirror(Rect2(1.0, hy - 4.0, 2.0, 1.0), f),
			mirror(Rect2(4.0, hy - 2.0, 1.0, 1.0), f)], CAT_MUSH_SPOT)


## Контур 1 px вокруг всех прямоугольников, потом заливка каждого своим цветом
## (части одной вещи разного цвета — один силуэт).
static func _parts(canvas: CanvasItem, rs: Array, cols: Array, out: Color) -> void:
	for r in rs:
		canvas.draw_rect((r as Rect2).grow(1.0), out)
	for i in rs.size():
		canvas.draw_rect(rs[i], cols[i])


## Одёжка биома поверх головы (BiomeStyle.OUTFITS): шапка, респиратор, очки.
static func _draw_outfit(canvas: CanvasItem, outfit: Dictionary, f: int, hy: float, out: Color) -> void:
	match String(outfit.get("hat", "")):
		"ushanka":
			# Ушанка: меховой верх, светлый отворот на лбу, ушко-клапан сбоку с завязкой,
			# на отвороте — значок-рыбка.
			_parts(canvas, [mirror(Rect2(-5.0, hy - 5.0, 10.0, 1.0), f), mirror(Rect2(-6.0, hy - 4.0, 12.0, 3.0), f),
					mirror(Rect2(-7.0, hy - 1.0, 14.0, 2.0), f), mirror(Rect2(-7.0, hy + 1.0, 3.0, 5.0), f)],
					[FUR_HAT, FUR_HAT, FUR_TRIM, FUR_TRIM], out)
			_fill(canvas, [mirror(Rect2(-5.0, hy - 1.0, 1.0, 1.0), f), mirror(Rect2(0.0, hy, 1.0, 1.0), f),
					mirror(Rect2(-6.0, hy + 3.0, 1.0, 1.0), f), mirror(Rect2(-3.0, hy - 3.0, 1.0, 1.0), f),
					mirror(Rect2(2.0, hy - 4.0, 1.0, 1.0), f)], FUR_TRIM_D)
			_fill(canvas, [mirror(Rect2(-6.0, hy + 6.0, 1.0, 2.0), f)], FUR_HAT)
			_fill(canvas, [mirror(Rect2(3.0, hy - 1.0, 2.0, 2.0), f)], BADGE)
		"miner":
			# Каска шахтёра с фонариком спереди.
			_parts(canvas, [mirror(Rect2(-1.0, hy - 5.0, 2.0, 1.0), f), mirror(Rect2(-5.0, hy - 4.0, 10.0, 2.0), f),
					mirror(Rect2(-6.0, hy - 2.0, 12.0, 2.0), f), mirror(Rect2(-7.0, hy, 15.0, 1.0), f),
					mirror(Rect2(5.0, hy - 4.0, 2.0, 2.0), f)],
					[MINER_D, MINER, MINER, MINER_D, LAMP], out)
		"fire":
			# Огнеупорный шлем: серебристый купол с оранжевой полосой, сзади — щиток на шею.
			_parts(canvas, [mirror(Rect2(-5.0, hy - 4.0, 10.0, 2.0), f), mirror(Rect2(-6.0, hy - 2.0, 12.0, 2.0), f),
					mirror(Rect2(-8.0, hy - 1.0, 3.0, 7.0), f), mirror(Rect2(-6.0, hy, 14.0, 1.0), f)],
					[FIRE_HELM, FIRE_HELM, FIRE_HELM_D, FIRE_HELM_D], out)
			_fill(canvas, [mirror(Rect2(-6.0, hy - 2.0, 12.0, 1.0), f)], FIRE_STRIPE)
		"mushroom":
			_mush_hat(canvas, f, hy, out)
		"cap":
			# Кепка горожанина: тулья между ушек, козырёк вперёд, пуговка на макушке.
			_parts(canvas, [mirror(Rect2(-4.0, hy - 4.0, 8.0, 2.0), f), mirror(Rect2(-5.0, hy - 2.0, 10.0, 2.0), f),
					mirror(Rect2(3.0, hy, 6.0, 1.0), f)],
					[CAP, CAP, CAP_D], out)
			_fill(canvas, [mirror(Rect2(-1.0, hy - 5.0, 2.0, 1.0), f)], CAP_D)
		"fir":
			# Колпачок-ёлочка Ёлочного леса (#1245): острый зелёный колпак между ушками, ярусы —
			# тёмными полосками, на макушке — шишечка.
			_parts(canvas, [mirror(Rect2(-4.0, hy - 3.0, 8.0, 2.0), f), mirror(Rect2(-3.0, hy - 5.0, 6.0, 2.0), f),
					mirror(Rect2(-2.0, hy - 7.0, 4.0, 2.0), f), mirror(Rect2(-1.0, hy - 9.0, 2.0, 2.0), f)],
					[FIR_HAT, FIR_HAT, FIR_HAT, FIR_HAT], out)
			_fill(canvas, [mirror(Rect2(-4.0, hy - 2.0, 8.0, 1.0), f), mirror(Rect2(-3.0, hy - 4.0, 6.0, 1.0), f),
					mirror(Rect2(-2.0, hy - 6.0, 4.0, 1.0), f)], FIR_HAT_D)
			_fill(canvas, [mirror(Rect2(-1.0, hy - 10.0, 2.0, 1.0), f)], FIR_CONE)
	if String(outfit.get("eyes", "")) == "goggles":
		# Очки от песка подняты на лоб: ремешок и два янтарных стекла.
		_part(canvas, [mirror(Rect2(-6.0, hy + 1.0, 12.0, 1.0), f)], SAND_STRAP, out)
		_part(canvas, [mirror(Rect2(-3.0, hy, 3.0, 2.0), f), mirror(Rect2(2.0, hy, 3.0, 2.0), f)], SAND_LENS, out)
	if String(outfit.get("face", "")) == "respirator":
		# Респиратор на мордочке под глазами: маска, фильтр с жёлтой полосой, ремешок назад.
		_part(canvas, [mirror(Rect2(-6.0, hy + 8.0, 9.0, 1.0), f)], RESP_D, out)
		_parts(canvas, [mirror(Rect2(3.0, hy + 7.0, 5.0, 3.0), f), mirror(Rect2(7.0, hy + 6.0, 2.0, 4.0), f)],
				[RESP, RESP_D], out)
		_fill(canvas, [mirror(Rect2(7.0, hy + 8.0, 2.0, 1.0), f)], HAZARD)


## Часть котика: контур 1 px вокруг каждого прямоугольника, потом заливка.
static func _part(canvas: CanvasItem, rs: Array, col: Color, out: Color) -> void:
	for r in rs:
		canvas.draw_rect((r as Rect2).grow(1.0), out)
	for r in rs:
		canvas.draw_rect(r, col)


static func _fill(canvas: CanvasItem, rs: Array, col: Color) -> void:
	for r in rs:
		canvas.draw_rect(r, col)


## Нижняя (bottom) или верхняя строка прямоугольника высотой h.
static func _row(r: Rect2, h: float, bottom: bool = false) -> Rect2:
	if bottom:
		return Rect2(r.position.x, r.end.y - h, r.size.x, h)
	return Rect2(r.position.x, r.position.y, r.size.x, h)


## Лапка внизу ноги: у пятнистого — пятна, у «фрака» — белые носочки, у сиамки — тёмные.
static func _paw(canvas: CanvasItem, r: Rect2, pat: String, p1: Color, p2: Color, back: bool) -> void:
	match pat:
		"spots":
			canvas.draw_rect(Rect2(r.position.x, r.position.y, 2.0, r.size.y), p1 if back else p2)
		"tuxedo":
			canvas.draw_rect(r, p2)
		"points":
			canvas.draw_rect(r, p1)


# ------------------------------------------------------------------ ПЕРЕКЛИЧКА (ADR-002 § 4.8, MP-J #95)
## Огонёк переклички — квадрат 2×2 на макушке шлема, чуть за серединой (фонарь —
## на переднем углу, антенна — на заднем; огонёк не спорит ни с тем, ни с другим).
## Зелёный — ответил на перекличку (MP_ROLLCALL_LIGHT), красный — идёт перекличка,
## а ответа нет; у двойника огонёк всегда красный. Рисуют NetTeam.RollcallLamp (герои)
## и Phantom._draw_doppel той же раскладкой lay, что и скафандр.
const ROLLCALL_GREEN: Color = Color("#5CF08C")
const ROLLCALL_RED: Color = Color("#F0306A")


## Место огонька в раскладке lay (локальные координаты героя).
static func rollcall_rect(lay: Dictionary) -> Rect2:
	var h: Rect2 = lay["helmet"]
	var crown: Variant = lay.get(&"crown")
	var top: float = (crown as Rect2).position.y if crown != null else h.position.y
	var f: int = int(lay.get("facing", 1))
	return Rect2(roundf(h.get_center().x) - 1.0 - float(f), top - 2.0, 2.0, 2.0)


static func draw_rollcall(canvas: CanvasItem, lay: Dictionary, green: bool) -> void:
	var r: Rect2 = rollcall_rect(lay)
	var c: Color = ROLLCALL_GREEN if green else ROLLCALL_RED
	canvas.draw_rect(r.grow(1.0), Color(c, 0.28))
	canvas.draw_rect(r, c)
