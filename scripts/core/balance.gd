class_name Balance
## Все числа игры в одном месте (ADR-001, решение D11).
##
## Ссылки «§ x.y» — на разделы docs/adr/0001-core-loop.md. Калибровочный PR (#33)
## меняет только этот файл; системные PR читают константы отсюда и не держат
## своих копий. Все значения положительные — это проверяет автотест.

# ---------------------------------------------------------------- § 4.1 Сутки
const DAY_LENGTH: float = 240.0        ## полный цикл день+ночь, с (было 150)
const NIGHT_START: float = 0.66        ## доля цикла, с которой начинается ночь
const NIGHT_END: float = 0.04          ## доля цикла, на которой ночь кончается (рассвет)
const DUSK_START: float = 0.60         ## сумерки: телеграф ночи, вентиляции «гудят»
const START_TIME: float = 0.04         ## старт забега на рассвете (ADR-005 § 6.1): до ночи полный день

# -------------------------------------------------------------- § 4.3 Питание
## Бюджет мощности снят (#170, ADR-005 § 7). Порог света дня остался у коллектора.

# --------------------------------------------------------- Луч (ADR-005 § 4–5)
## Горелка бьёт на BEAM_LEN клеток; белый (коллектор или смесь W) — длиннее.
## Зеркало и призма стоят свою клетку, отдельной платы нет.
## BEAM_BLOCK_COST — плата смесителя: он задаёт бюджет выхода сам.
## Свет клетки луча — BEAM_LIGHT; белый ярче. Топливо горелки: предмет → секунды.
## Вилка ночи 10–15 единиц (ADR-005 § 6). Замер 2026-11-20, `night_autopilot --fuel-cycle`:
## ночь средней базы (две горелки) — 10 единиц, 9 сидов, запас не исчерпан.
const BEAM_LEN: int = 24
const BEAM_LEN_WHITE: int = 32
const BEAM_BLOCK_COST: int = 2
## Свет клетки луча. Радиус источника — BEAM_LIGHT_RADIUS: при 20 px соседи
## складывались в 1.5, и полоска была забором не хуже маяка. При 10 px источник
## один на клетку, край чуть ярче середины (1.1 против 0.7): эхо (порог 0.55)
## отступает, копатель (0.80) — нет. Маяк жёлтый держит 2.0 (#B8).
const BEAM_LIGHT: float = 0.7
const BEAM_LIGHT_RADIUS: float = 10.0
const BEAM_LIGHT_WHITE: float = 1.5
const FUEL: Dictionary = {IDs.I.COAL: 22.0, IDs.I.COPPER_ORE: 15.0, IDs.I.CRYSTAL: 60.0}
## Запасная длительность угля, если предмет не в FUEL (шкала горелки, тень).
const COAL_BURN: float = 22.0
## Накопитель хранит столько секунд луча одного цвета (ADR-005 § 4, #166).
const ACCUMULATOR_CAP: float = 120.0
## Коллектор молчит, пока daylight() не выше этого (бывший порог солнечной панели).
const COLLECTOR_MIN_DAYLIGHT: float = 0.35

# ------------------------------------------------ логика на лучах (docs/logic.md)
## Огонёк — сигнальный: его луч тонкий (ниточка), не светит, маяк, ядро, грядку и
## накопитель не кормит — только логику (стекло, заслонка, рычаг, дверь, оптика). Потому
## и почти вечный: уголь горит 10 минут, днём под открытым небом — от солнца, бесплатно.
const EMBER_COAL_SECONDS: float = 600.0
const EMBER_FUEL_MAX: int = 8
const BEAM_LEN_EMBER: int = 16
## Кнопка пропускает луч столько секунд после нажатия.
const BUTTON_SECONDS: float = 2.0
## Логика, пакет 2 (docs/logic.md): датчик врага, цветная лампа, салютница.
const SENSOR_RANGE: float = 8.0          ## датчик «ВРАГ»: враг ближе стольких клеток
const SIGNAL_LAMP_RADIUS: float = 2.5    ## свет цветной лампы, клеток (слабый, как терминал)
const SIGNAL_LAMP_LIGHT: float = 0.25    ## сила света: фантомов не гонит, ночь не заменяет
const LAUNCHER_COOLDOWN: float = 0.6     ## салютница: не чаще раза в столько с
const LAUNCHER_HEIGHT: int = 7           ## салют рвётся на столько клеток выше салютницы
## Створка двери на луче: сколько клеток двери открываются вместе (связные соседи).
const LIGHT_DOOR_GROUP_MAX: int = 8

# ------------------------------------------------ споровая грядка (ADR-006 § 3.2, #313)
## Первый замер, не закон. Грядка копит свет в себе: обрыв луча прогресс не обнуляет.
## Ночная теплица — тот же белый от накопителя, отдельного правила нет.
const SPORE_BED_SECONDS: float = 12.0   ## секунд белого на одно волокно
const SPORE_BED_TRAY: int = 4           ## волокон в лотке, дальше «Выход полон»
const SPORE_BED_PANEL_IN: int = 2       ## волокон на ручной рецепт панелей
const SPORE_BED_PANEL_OUT: int = 4      ## панелей с этого рецепта (тот же выход, что у пресса)

# ------------------------------------------------ пресс (ADR-006 § 3.2, #314)
## Первый замер, не закон. Те же 2→4, что у ручного рецепта: пресс не выгоднее рук,
## он работает, пока игрок в шахте. 8 с — короче волокна (12 с), длиннее кадра:
## партия видна. Две партии в буфере — запас, пока выходной сундук полон.
const PRESS_FIBER_IN: int = SPORE_BED_PANEL_IN   ## волокон на партию
const PRESS_PANEL_OUT: int = SPORE_BED_PANEL_OUT ## панелей с партии
const PRESS_SECONDS: float = 8.0                 ## секунд работы на партию
const PRESS_QUEUE: int = 2                       ## партий волокна во внутреннем слоте
const PRESS_BUFFER: int = 2                      ## готовых партий панелей, дальше ждём

# ----------------------------------------- каркас пристройки (ADR-006 § 3.1, #312)
## Один стартовый набор собирает и открытый навес, и закрытую пристройку
## с другим входом. Дальше панели даёт рецепт волокна (#313) и пресс (#314).
const ROOM_KIT_PANELS: int = 12     ## панелей в стартовом наборе
const ROOM_KIT_DOORS: int = 1       ## одна дверь
const ROOM_KIT_SHEATH: int = 6      ## обшивки: фон, не стена
## Первое волокно без шахты (C3, #317). Коллектор — 1 слиток и 1 стекло,
## грядка — 1 слиток и 2 бревна, выходной сундук — ещё 3 слитка. Замер: сценарий
## guide_chain, Game.game_time до первого волокна ≤ 120 с.
const STARTER_COPPER_INGOT: int = 5
const STARTER_GLASS: int = 2
const STARTER_LOG: int = 4

# ---------------------------------------------------- Радужный кот (ADR-005 § 7, #176)
## Страж на 90 с: скорость полёта, след-свет, перезарядка от любого луча в ядро.
## Тишина 10 с без фантомов — кот возвращается, не ждёт конца срока.
const CAT_TIME: float = 90.0
const CAT_RECHARGE: float = 60.0
const CAT_SPEED: float = 320.0
const CAT_TRAIL_LIGHT: float = 1.5
const CAT_TRAIL_STEP: float = 0.05
const CAT_TRAIL_LIFE: float = 1.5
const CAT_TRAIL_POINTS: int = 30
const CAT_QUIET: float = 10.0

# ------------------------------------------------------- Маяк (ADR-005 § 5, #167)
## Красный жжёт как турель: 32 урона раз в 0.8 с (40 урона/с), дальность 7 клеток, прямая
## видимость. Жёлтый светит как прожектор (сила 2.0). Зелёный чинит +20 HP
## раз в 3 с всем постройкам в 3 клетках.
const PHAROS_HP: float = 100.0
const PHAROS_RED_DAMAGE: float = 32.0
const PHAROS_RED_PERIOD: float = 0.8
const PHAROS_RANGE_TILES: float = 7.0
const PHAROS_GREEN_PERIOD: float = 3.0
const PHAROS_GREEN_HEAL: float = 20.0
const PHAROS_GREEN_RADIUS: int = 3
## Сила и радиус жёлтого — те же числа, что у прожектора (46 + 2·60 px, сила 2.0).
const PHAROS_YELLOW_POWER: float = 2.0
## Синий морозит: в 4 клетках скорость × 0.5, 1 с без удара из каждых 3.
const PHAROS_BLUE_RADIUS: int = 4
const PHAROS_BLUE_SLOW: float = 0.5
const PHAROS_BLUE_STUN: float = 1.0
const PHAROS_BLUE_STUN_PERIOD: float = 3.0
## Голубой купол: 3 клетки, 200 урона (было 100 — 4 удара тени и тишина),
## потом 10 с тишины и снова 200. Зелёный HEAL этим PR не трогается.
const PHAROS_DOME_RADIUS: int = 3
const PHAROS_DOME_HP: float = 200.0
const PHAROS_DOME_DOWN: float = 10.0
## Пурпурный зовёт рой и тень на 640 px; сам маяк под ним крепче.
const PHAROS_LURE_PX: float = 640.0
const PHAROS_LURE_HP: float = 200.0
## Белый показывает руду в 8 клетках (квадрат Чебышёва), раз в секунду.
const PHAROS_WHITE_RADIUS: int = 8
const PHAROS_WHITE_PERIOD: float = 1.0
## Линза в маяке (#172): красный бьёт на 10 клеток, урон и жёлтый свет × 1.5,
## синий, купол и приманка + 2 клетки, белый — 12. Зелёный радиус не растёт.
## Без линзы числа выше не меняются.
const LENS_RANGE_TILES: float = 10.0
const LENS_MUL: float = 1.5
const LENS_RADIUS_BONUS: int = 2
const LENS_LURE_BONUS_PX: float = 32.0
const LENS_WHITE_RADIUS: int = 12

# ------------------------------------------------------- Сирена (ADR-005 § 7.2, #172)
## E при полном заряде гонит всех фантомов в 10 клетках, включая рой и тень.
## Заряд копится только под лучом: 20 с до готовности (было 60). Сумерки
## дают 14.4 с, первая волна — на 7.5 с ночи: 20 с успевают, 30 — нет.
## Гон длится 10 с.
const SIREN_RADIUS_TILES: float = 10.0
const SIREN_TIME: float = 10.0
const SIREN_RECHARGE: float = 20.0

# -------------------------------------------------------------- § 4.4 Оборона
## Прочность построек. Фабрика и турель сняты (#170): маяк держит свой PHAROS_HP.
const MACHINE_HP: float = 100.0
const STEEL_WALL_HARD: float = 4.0
const GRATE_HP: float = 40.0
const REPAIR_PER_SCRAP: float = 20.0   ## HP машины за единицу хлама
const BURROWER_DIG_MAX_HARD: float = 1.5 ## копатель роет тайлы не твёрже этого
# --- Оборона: поведение построек (#31) ---
## Шлюз снят (#170): тайлы старого мира становятся камнем при загрузке.
const GRATE_BREAK_TIME: float = 8.0      ## копатель ломает решётку (GRATE_HP) за столько секунд
const GRATE_REACH_PX: float = 24.0       ## копатель ближе — грызёт решётку
## Приоритет целей красного маяка: раньше в списке — важнее.
const TURRET_PRIORITY: Array[String] = ["shade", "swarm", "burrower", "doppel", "echo"]
const TURRET_SCAN_PERIOD: float = 0.1    ## маяк без цели ищет её не чаще, с
const VENTS_RANDOM: int = 14             ## случайных вентиляций в пещерах (§ 1.1)
const VENT_MIN_GAP: int = 16             ## клеток между соседними вентиляциями

# ---------------------------------------------------------------- § 4.5 Враги
## Таблица типов фантомов. light_flee — порог света, от которого фантом
## убегает; INF — свет ему безразличен. from_night — с какой ночи появляется.
## cost — цена в бюджете ночи у директора угрозы (#27).
const PHANTOMS: Dictionary = {
	"echo":     {"hp": 100.0, "speed": 160.0, "dmg": 24.0, "light_flee": 0.55, "from_night": 1, "cost": 1.0},
	"swarm":    {"hp": 30.0,  "speed": 200.0, "dmg": 8.0,  "light_flee": INF,  "from_night": 2, "cost": 2.0, "pack": 5},
	"shade":    {"hp": 180.0, "speed": 120.0, "dmg": 18.0, "light_flee": INF,  "from_night": 3, "cost": 3.0},
	"burrower": {"hp": 140.0, "speed": 90.0,  "dmg": 30.0, "light_flee": 0.80, "from_night": 4, "cost": 4.0},
	"doppel":   {"hp": 120.0, "speed": 168.0, "dmg": 40.0, "light_flee": INF,  "from_night": 6, "cost": 6.0, "max": 1},
}
## Угроза по мощности базы (ADR-005 § 6.2, #173). Смена в формуле не выше 3:
## кто ничего не строит, получает ту же ночь, что и раньше. Старые множители
## генератора и лампы сняты — их место у горелок, маяков и накопителей.
## Рыбок тому, кто рассеял, по силе тени (docs/economy.md); рой — с одного удара, за него
## только медная руда (в таблице его нет).
const PHANTOM_FISH: Dictionary = {"echo": 1, "shade": 2, "burrower": 3, "doppel": 5}
const THREAT_DAY_CAP: int = 3
## После сигнала смена в формуле растёт до 6 (#261, решение #254):
## бесконечная игра не застывает на ночи 3. До победы — THREAT_DAY_CAP.
const THREAT_DAY_CAP_POST_RELAY: int = 6
const THREAT_PER_BURNER: float = 0.5   ## горящая горелка
const THREAT_PER_PHAROS: float = 1.0   ## маяк под лучом (блока ещё нет — вклад 0)
const THREAT_PER_ACCUM: float = 0.25   ## накопитель
const THREAT_RELAY: float = 4.0        ## удержание сигнала, как раньше
const NIGHT_BUDGET_BASE: float = 1.0
const NIGHT_BUDGET_PER_T: float = 2.0
## Ночи 1–2 тихие: бюджет не больше 2, живых не больше 1, только эхо.
const QUIET_NIGHTS: int = 2
const QUIET_BUDGET_CAP: float = 2.0
const QUIET_ALIVE_CAP: int = 1
const CAP_BASE: int = 1                ## живых ночью: CAP_BASE + T, не больше CAP_MAX
const CAP_MAX: int = 10
const SPAWN_INTERVAL_MAX: float = 7.0
const SPAWN_INTERVAL_MIN: float = 2.5
const SPAWN_INTERVAL_PER_T: float = 0.5
const VENT_TELEGRAPH: float = 2.0      ## с от «пара из вентиляции» до появления
## Налёт на базу (ADR-006 § 4, #316). Предупреждение не короче 25 с
## до первого контакта: сумерки длятся ~14 с, одних их мало.
const RAID_WARN_LEAD: float = 25.0
## После появления фантома контакт не позже этого срока.
const RAID_CONTACT_MAX: float = 45.0
## Тело налёта не приблизилось к цели на 8 px за это окно — налёт
## кончается «не дошёл», а не висит весь бюджет контакта (#339).
const RAID_STALL_GIVE_UP: float = 5.0
## Нет прохода — попытка кончается, внутрь комнаты не спавним.
const RAID_GIVE_UP: float = 40.0
## Повреждённый участок сам встаёт за сутки производства.
const RAID_SECTION_RESTORE: float = 240.0
const BLACK_BOX_CHANCE: float = 0.25
const MAX_PHANTOMS: int = 16           ## поднято с 12 после замера freeze_probe в #27
# --- Бесконечная игра (ADR-005 § 6.4, #174) ---
## Доля начальной переписи, которую руда возвращает за рассвет (уголь ≈ 42 клетки).
const ORE_REGROW_RATE: float = 0.01
## Деревья тоже отрастают (котики, ноябрь 2026): до стольких за рассвет, не ближе
## TREE_REGROW_HERO_GAP клеток к герою — дерево не вырастает на глазах.
const TREE_REGROW_PER_DAWN: int = 4
const TREE_REGROW_HERO_GAP: int = 45
## Ближе к поверхности руда не растёт: только глубже стольких клеток, в тумане.
const ORE_REGROW_MIN_DEPTH: int = 10
## Тень при смерти отдаёт уголь (ела топливо; горелки ещё нет — #164).
const SHADE_DROP_COAL: int = 2
## Мотылёк роя при смерти отдаёт медную руду.
const SWARM_DROP_COPPER: int = 1
const BURROWER_DROP_IRON: int = 2     ## копатель живёт в породе — роняет железную руду

# ------------------------------------------ § 4.5 Враги: поведение типов (#27)
const SWARM_SEEK_PX: float = 300.0     ## рой видит горящую горелку в этом радиусе
## Рой открыт, когда горят столько горелок (было 2). Две — это R+G для жёлтого,
## и стая приходила раньше чертежа красного маяка (развилка 4, #239 D1).
const SWARM_BURNERS: int = 3
const SWARM_PACK_SPREAD: int = 1       ## стая = pack ± это число (4–6)
const SHADE_SEEK_PX: float = 640.0     ## тень чует горящую горелку в этом радиусе
const SHADE_DRAIN_PERIOD: float = 8.0  ## тень у горелки сжигает одну единицу топлива за столько секунд (было 3.0: ~30 за ночь, B2)
const BURROWER_DIG_PERIOD: float = 0.6 ## копатель роет 1 клетку за столько секунд
const BURROWER_HUNT_PX: float = 600.0  ## копатель чует игрока сквозь породу
const DOPPEL_GAZE_PX: float = 200.0    ## двойник замирает под взглядом ближе этого
## Пауза между ударами фантома по машине, с. Было 0.8 (калибровка #33): стая из
## 5–6 особей сносила машину за секунду — турели не успевали ответить.
const MACHINE_HIT_PERIOD: float = 2.0
const BLACK_BOX_CRYSTALS: int = 2      ## кристаллов за чёрный ящик (ADR-005 § 7, #169)
const VENT_SPAWN_COUNT: int = 3        ## из скольких ближайших вентиляций спавн
const VENT_SPAWN_MIN_PX: float = 160.0 ## ближе к игроку вентиляция не «выдыхает»
## Дальше — спавн в пещере, как раньше. Было 1600 (калибровка #33): стая из
## вентиляции за ~80 клеток видела базу, но не находила к ней пути и всю ночь
## висела в пещере — ночь 3 без обороны не стоила базе ни одной машины.
const VENT_SPAWN_MAX_PX: float = 1000.0

# --------------------------------------------------- чертежи (ADR-005 § 7.1, #169)
## Девять терминалов выдают чертежи по этому списку, в порядке прочтения — какой
## терминал ни найди. Имена предметов строками: тех, кого ещё нет в IDs.I (их
## заводят C*, E2, F1), в списке пока нет — Game.blueprint_order их пропускает
## с push_warning, и после слияния список заработает целиком без правок здесь.
const BLUEPRINT_ORDER: Array = [
	"MIXER", "PHAROS", "COLLECTOR", "ACCUMULATOR", "STEEL_WALL",
	"VENT_GRATE", "SIREN", "LENS", "RAINBOW_CORE", "SPORE_BED", "PRESS",
]
## Подарок терминала: 2–3 вида из этого набора, числа — [мин, макс] на вид.
## Роль места (капитан, инженер, …) выбирает, какие виды, как у тайников руин.
const TERMINAL_GIFT_POOL: Array = [
	[IDs.I.COAL, 4, 8],
	[IDs.I.GLASS, 2, 4],
	[IDs.I.COPPER_INGOT, 2, 4],
	[IDs.I.IRON_INGOT, 1, 3],
	[IDs.I.CRYSTAL, 1, 2],
]
const TERMINAL_GIFT_MIN: int = 2
const TERMINAL_GIFT_MAX: int = 3

# ---------------------------------------------------------------- § 4.7 Релей
## Релей до F1 (#175). Пластины и антенна — legacy: при загрузке станут слитками.
## Числа не меняем здесь — требование переписывает F1.
const RELAY_REQ: Dictionary = {
	IDs.I.IRON_PLATE: 48,
	IDs.I.STEEL_PLATE: 24,
	IDs.I.CIRCUIT: 24,
	IDs.I.POWER_CELL: 12,
	IDs.I.RELAY_ANTENNA: 1,
}
const RELAY_TIME: float = 90.0         ## удержание сигнала, этап 6 (#175, #212, #239 P1a): одна ночь, не три минуты полоски
const RELAY_HOLD_CAP: int = 10         ## живых фантомов во время удержания сигнала
## Цена запуска ядра в свободной игре (#212, ADR-005 § 6.3–6.4).
## Белый луч коллектора не заменяет шахту: до E нужно накопать руду и пережить ночь.
## 12 клеток — уголь с 4-й, медь с 8-й, не поверхность (хлам и глина не считаются).
const FREE_ORE_NEED: int = 12
const FREE_NIGHTS_NEED: int = 1
## Радужное ядро (#175): дороже правила 15 с — работает вечно и это цель игры
## (ADR-005 § 1.2, § 6.3). 4 жел. слитка (8×2,6) + 3 кристалла (3×3,4) ≈ 31 с копки.
const CORE_HP: float = 300.0

# --------------------------------------------------------------- § 4.8 Игрок
const HIDE_MAX: float = 6.0            ## с в вентиляции, потом выталкивает
const HIDE_COOLDOWN: float = 10.0
const RESPAWN_DELAY: float = 3.0

# ------------------------------------------------------- Туман войны (#59)
## Обзор — простое правило: круг радиусом в клетках вокруг героя. Под землёй
## темно и тесно, на поверхности видно дальше. Круг открывается в битовой карте
## World.explored при смене клетки героя; внутри круга туман снят, за ним
## исследованное затемнено на FOG_DIM, неисследованное — чёрное.
const FOG_RADIUS: int = 8              ## клеток обзора под землёй
const FOG_RADIUS_SURFACE: int = 16     ## клеток обзора на поверхности
const FOG_SURFACE_DEPTH: int = 3       ## не глубже стольких клеток под рельефом — «на поверхности»
const FOG_EDGE: int = 3                ## ширина мягкого края обзора, клеток
const FOG_DIM: float = 0.55            ## затемнение исследованного вне обзора (1 — чёрное)

# ------------------------------------------------------ § 4.9 Небесный тайник (#60)
## Обломок «Кербер-9» в небе: между верхом рельефа под ним (с деревьями и
## руинами) и днищем обломка — SKY_CLEARANCE_MIN..MAX пустых клеток. Прыжок
## героя — 3.2 клетки (Player.JUMP_VELOCITY, GRAVITY), с ростом — 4.6: допрыгнуть
## нельзя, достроиться лестницей из блоков — можно (блоки ставятся в воздух).
const SKY_CLEARANCE_MIN: int = 9
const SKY_CLEARANCE_MAX: int = 12
const SKY_TOP_MARGIN: int = 2          ## клеток от верха мира до крыши обломка
const SKY_BASE_GAP: int = 40           ## клеток от релея: тайник не висит над лагерем
const SKY_EDGE_GAP: int = 32           ## клеток от левого края мира до носа: место под лестницу
const SKY_TRIES: int = 32              ## попыток найти колонку, где обломок помещается
const SKY_DEBRIS_CHANCE: float = 0.5   ## шанс второго, малого обломка рядом
const SKY_CACHE_MIN: int = 3           ## разных предметов в тайнике
const SKY_CACHE_MAX: int = 6
const SKY_REVEAL_TILES: float = 6.0    ## ближе — обломок проступает из силуэта
const SKY_HAZE_ALPHA: float = 0.82     ## насколько тёмен силуэт издалека
## Груз обломка: предмет → [мин, макс]. Позиций не меньше SKY_CACHE_MAX.
## Снятые предметы (пластины, панели, буры) в новый тайник не кладём (#170).
const SKY_LOOT: Dictionary = {
	IDs.I.IRON_INGOT: [2, 4],
	IDs.I.COPPER_INGOT: [2, 4],
	IDs.I.GLASS: [2, 4],
	IDs.I.CRYSTAL: [3, 6],
	IDs.I.COAL: [4, 8],
	IDs.I.COLLECTOR: [1, 1],
	IDs.I.PHAROS: [1, 1],
	IDs.I.BURNER: [1, 1],
	IDs.I.FIREWORK: [3, 6],   # небесный тайник — тем, кто долетел: есть чем подняться выше
}

# ------------------------------------------------ Элитры и ночные птицы
## Элитры (как в Minecraft): лежат в рюкзаке — второй прыжок в воздухе раскрывает
## крылья, герой планирует. ↑ — нос вверх (скорость → высота), ↓ — пике (высота →
## скорость). Сил своих нет: полёт идёт на высоте и скорости, как у Minecraft без ракет.
## Ровное планирование: тангаж GLIDE_PITCH, установившаяся скорость
## g·sin(тангаж)/сопротивление ≈ 250 px/с, качество ≈ 4.7 — с 20 клеток высоты
## пролетаешь ≈ 90 клеток.
const GLIDE_GRAVITY: float = 900.0      ## ускорение вдоль траектории: g·sin(тангаж), px/с²
const GLIDE_DRAG: float = 0.75          ## линейное сопротивление, 1/с
const GLIDE_PITCH: float = 0.21         ## ровное планирование, рад (≈ 12° вниз)
const GLIDE_PITCH_DIVE: float = 1.13    ## пике, рад (≈ 65° вниз)
const GLIDE_PITCH_CLIMB: float = 0.61   ## задрать нос, рад (≈ 35° вверх; знак — в коде)
const GLIDE_PITCH_RATE: float = 3.5     ## как быстро нос доходит до цели, рад/с
## Урон от падения (отзыв: «падая с высоты, герой не получает урон»). Считается падение
## «камнем» — быстрее FALL_FREE_SPEED (спуск по лиане и лесенке медленнее, 84 px/с). До
## FALL_SAFE_TILES клеток — не больно (прыжок ≈ 3 клетки, уступ 5 — без урона), дальше —
## FALL_DMG_PER_TILE за клетку: 10 клеток — 24, 15 — 54, ≈ 23 клетки — 100 (насмерть
## с полного здоровья). Вода, элитры, лиана и лесенка — без урона.
## Горнолыжный курорт (docs/ski.md): санки, лыжи и сноуборд в руке — катание по снегу.
##   max — предел скорости, px/с (с бегом и падением — в допуске позиции сети, NetPlayers);
##   push — разгон своими силами (толчок палками, ногой), px/с², до push_max px/с;
##   slope — разгон с горки вниз, px/с²; launch — доля скорости подъёма в подброс с
##   трамплина. Санки — устойчивые и медленные, лыжи — быстрые, доска — выше всех прыгает.
const SKI_GEAR: Dictionary = {
	IDs.I.SLED: {"max": 380.0, "push": 160.0, "push_max": 150.0, "slope": 520.0, "launch": 0.8},
	IDs.I.SKIS: {"max": 440.0, "push": 320.0, "push_max": 230.0, "slope": 560.0, "launch": 0.85},
	IDs.I.SNOWBOARD: {"max": 420.0, "push": 220.0, "push_max": 180.0, "slope": 560.0, "launch": 1.0},
}
const SKI_FRICTION: float = 90.0     ## трение по ровному снегу, px/с²
const SKI_BRAKE: float = 700.0       ## S или стрелка против хода, px/с²
const SKI_AIR_BRAKE: float = 160.0   ## стрелка против хода в полёте, px/с²
const SKI_LAUNCH_MIN: float = 140.0  ## медленнее этого с горки не подбрасывает, px/с
## Канатка (docs/ski.md, пакет 2): опоры, трос, гондола, лифт.
const CABLE_RANGE: float = 64.0      ## канат между опорами — не длиннее, клеток (пролёт над трамплином)
const CABIN_SPEED: float = 80.0      ## гондола по канату, px/с (лифт — так же)
const CABIN_RIDE_WAIT: float = 2.0   ## сел в стоящую — через столько с едет
const CABIN_ARRIVE_WAIT: float = 4.0 ## приехал с седоком — стоит столько с (успеть выйти), потом назад
const CABIN_AUTO_WAIT: float = 2.5   ## автоматика (луч в опору): стоянка на конце, с
const CABIN_HALT_WAIT: float = 3.0   ## остановка по пути (опора у площадки): стоит столько с
const CABLE_SYNC: float = 2.0        ## хост шлёт поправку гондол в пути не реже, с (события — сразу)
## Курорт (docs/ski.md, пакет 3): прокат за рыбок и рекорды табло.
const RENT_PRICE: Dictionary = {IDs.I.SLED: 3, IDs.I.SKIS: 5, IDs.I.SNOWBOARD: 6}
const RENT_REACH: float = 40.0       ## прокат слышит героя ближе стольких px
const JUMP_MIN_TILES: float = 2.0    ## прыжок короче — не считается (просто кочка)
const JUMP_MIN_AIR: float = 0.35     ## и в воздухе не меньше, с
const RUN_MIN_SPEED: float = 120.0   ## заезд для рекорда скорости: быстрее, px/с
const FALL_SAFE_TILES: float = 6.0
const FALL_DMG_PER_TILE: float = 6.0
const FALL_FREE_SPEED: float = 150.0
const GLIDE_STALL: float = 90.0         ## медленнее — сваливание: нос сам идёт вниз, px/с
const GLIDE_MAX_SPEED: float = 560.0    ## потолок скорости (позиция в сети: ≤ бег + падение)
const GLIDE_TURN_KEEP: float = 0.6      ## доля скорости после разворота A/D
## Фейерверк (F или ПКМ с ним в руке): на элитрах — рывок, как ракета в Minecraft.
## Тяга FIREWORK_THRUST вдоль носа FIREWORK_TIME секунд; нос сам идёт вверх на
## FIREWORK_PITCH (≈ 26°), с ↑ — круче, до FIREWORK_PITCH_CLIMB (≈ 63°), без сваливания.
## Установившаяся скорость на подъёме (тяга − g·sin − сопротивление = 0):
## ≈ 260 px/с при 63°. Один фейерверк с ↑ поднимает ≈ на 23 клетки (с разгоном после
## рывка), без клавиш ≈ на 15 и далеко вперёд; с земли с ↑ — ≈ 19. С земли —
## сам прыжок и крылья носом вверх. Выше FIREWORK_CEILING клеток над миром тяги нет.
const FIREWORK_THRUST: float = 1000.0   ## px/с² вдоль носа
const FIREWORK_TIME: float = 1.2        ## с одной ракеты (новая — продлевает до этого)
const FIREWORK_MAX_SPEED: float = 640.0 ## потолок скорости в рывке, px/с
const FIREWORK_PITCH: float = 0.45      ## нос в рывке без клавиш, рад (вверх)
const FIREWORK_PITCH_CLIMB: float = 1.1 ## нос в рывке с ↑, рад (вверх)
const FIREWORK_CEILING: float = 12.0    ## клеток выше верхнего края мира — тяга гаснет
const FIREWORK_COOLDOWN: float = 0.35   ## с между ракетами (держишь F — не съест все)
const FIREWORK_CRAFT_OUT: int = 2       ## уголь + цветок → столько фейерверков

# ------------------------------------------------ Усталость и сон
## Хотелка детей: герою нужно спать. Усталость 0..FATIGUE_MAX копится, пока котик не
## спит: просто так FATIGUE_BASE в секунду, на ходу ещё FATIGUE_MOVE, за работой (бег,
## копка, рубка, плавание, лиана, взмах) ещё FATIGUE_WORK, ночью ×FATIGUE_NIGHT_K.
## Обычная игра (половина — ходьба, 40 % — работа) — ≈ 0,21 в секунду днём: со свежих
## сил до «устал» (FATIGUE_TIRED) ≈ 5,5 мин, до «валится с ног» ≈ 8 мин — две смены.
## Устал — зевает, подсказка «пора спать». Очень устал (FATIGUE_EXHAUSTED) — бег и копка
## медленнее (×FATIGUE_SLOW), бега нет. На FATIGUE_MAX котик сам валится и спит на земле:
## SLEEP_GROUND_RATE в секунду, встаёт на SLEEP_GROUND_WAKE (≈ 19 с, не выспавшись).
## Лежанка (своя, в домике Мурграда) — SLEEP_BED_RATE: со 100 до 0 за ≈ 7 с и лечит.
## Еда чуть бодрит: FATIGUE_FOOD (вишня — больше всех).
const FATIGUE_MAX: float = 100.0
const FATIGUE_BASE: float = 0.10
const FATIGUE_MOVE: float = 0.06
const FATIGUE_WORK: float = 0.20
const FATIGUE_NIGHT_K: float = 1.3
const FATIGUE_TIRED: float = 70.0
const FATIGUE_EXHAUSTED: float = 90.0
const FATIGUE_SLOW: float = 0.8
const SLEEP_GROUND_RATE: float = 4.0
const SLEEP_GROUND_WAKE: float = 25.0
const SLEEP_BED_RATE: float = 14.0
const SLEEP_BED_HEAL: float = 12.0      ## здоровья в секунду на лежанке
const SLEEP_TIP_TIME: float = 0.45      ## котик валится с ног — столько длится падение
## Лежанке хватает усталости меньше этого и полного здоровья — «ещё не хочется спать».
const SLEEP_MIN: float = 8.0
## Фонтан желаний в Мурграде: попить — раз за смену бодрит и лечит.
const FOUNTAIN_DRINK_FATIGUE: float = 30.0
const FOUNTAIN_DRINK_HEAL: float = 15.0
const FATIGUE_FOOD: Dictionary = {IDs.I.CHERRY: 12.0, IDs.I.COCONUT: 8.0, IDs.I.APPLE: 5.0, IDs.I.MUSHROOM: 5.0,
		IDs.I.PIE: 35.0}
## Пекарня Города котиков: вишнёвый пирог из стольких вишен и угля для печки.
const PIE_CHERRIES: int = 3
const PIE_COAL: int = 1
## Где взять: тайник подземной руины (шанс на каждый тайник) и ночные птицы.
const ELYTRA_RUIN_CHANCE: float = 0.05
const BIRD_NIGHT_CHANCE: float = 0.30   ## шанс, что этой ночью прилетит стая
const BIRD_DROP_ELYTRA: float = 0.10    ## шанс элитр с одной сбитой птицы
const BIRD_FLOCK_MIN: int = 3
const BIRD_FLOCK_MAX: int = 5
const BIRD_HP: float = 30.0             ## один взмах (38) сбивает
const BIRD_SPEED: float = 120.0         ## крейсерская скорость, px/с
const BIRD_SWOOP_SPEED: float = 210.0   ## нырок к герою, px/с
const BIRD_SWOOP_GAP: float = 7.0       ## пауза между нырками одной птицы, с (±40 %)
const BIRD_ALT_MIN: float = 4.0         ## высота круга над поверхностью, клеток
const BIRD_ALT_MAX: float = 9.0

# ---------------------------------------- Котики-ниндзя и Большой Мур (хотелка детей, docs/cats.md)
## Расчёт (docs/cats.md, «Враги-котики»): взмах героя 38 раз в 0,45 с (≈ 84 урона/с),
## здоровье героя 100, после удара 0,6 с неуязвимости.
## Ниндзя: 2 взмаха или 1 отражённая звёздочка. Звёздочка 7 урона раз в ~2,4 с — пара
## ниндзя без увёрток снимает ~5,8 ед./с (≈ 17 с до нуля), а заметить бросок можно
## за ~1,3 с (замах 0,6 с + полёт 130 px при 190 px/с) — прыжок или взмах спасают.
const NINJA_HP: float = 60.0
const NINJA_SPEED: float = 150.0          ## бег, px/с — медленнее героя (168)
const NINJA_JUMP: float = 330.0           ## скорость прыжка ниндзя вверх — выше геройского (305)
const NINJA_KEEP_MIN: float = 90.0        ## держится не ближе к герою, px
const NINJA_KEEP_MAX: float = 170.0       ## и не дальше
const NINJA_WINDUP: float = 0.6           ## замах перед броском (блик на лапке), с
const NINJA_THROW_GAP: float = 2.4        ## между бросками, с (±0,4)
const NINJA_SMOKE_CD: float = 4.0         ## «дымовой шаг» прочь от героя не чаще, с
const NINJA_NIGHT_FROM: int = 2           ## с какой смены приходят
const NINJA_NIGHT_CHANCE: float = 0.5     ## шанс, что этой ночью придёт отряд
const NINJA_SQUAD: int = 2                ## отряд: 2 + по одному на каждого игрока сверх первого
const NINJA_SQUAD_MAX: int = 5
const NINJA_FISH: int = 3                 ## рыбок тому, кто расколдовал
const SHURIKEN_SPEED: float = 190.0
const SHURIKEN_DMG: float = 7.0
const SHURIKEN_KNOCK: float = 80.0
const SHURIKEN_LIFE: float = 2.5
const SHURIKEN_REFLECT_DMG: float = 60.0  ## отражённая взмахом звёздочка расколдовывает сразу
## Большой Мур: добрый великан. Обидели (взмах, импульс) — медленно идёт за обидчиком
## и бьёт лапой: 14 урона раз в ~2,1 с (замах 0,5 + пауза 1,6) — стоять рядом ≈ 15 с до
## нуля; идёт 58 px/с — от него легко уйти (герой 168), но он не отстаёт сам.
const GIANT_WANDER_SPEED: float = 22.0
const GIANT_CHASE_SPEED: float = 58.0
const GIANT_WANDER: float = 160.0         ## гуляет у дома ± px
const GIANT_PAW_DMG: float = 14.0
const GIANT_PAW_KNOCK: float = 260.0
const GIANT_PAW_REACH: float = 30.0
const GIANT_PAW_WINDUP: float = 0.5
const GIANT_PAW_GAP: float = 1.6
const GIANT_ANGER: float = 30.0           ## сколько дуется после обиды, с (каждый удар +10, не больше 60)
const GIANT_ANGER_MAX: float = 60.0
const GIANT_GIVE_UP_PX: float = 640.0     ## обидчик дальше 40 клеток 8 с — Мур идёт домой
const GIANT_PET_HEAL: float = 25.0        ## погладить спокойного Мура — столько здоровья
const GIANT_PET_CD: float = 40.0          ## одному герою — не чаще, с
## Преграда (отзыв: «Мура можно перегородить, и он застрянет»): упёрся в стену, которую не
## перепрыгнуть, — замах и «БАМ!» по стене перед собой (во весь рост, 3 клетки). Сердитый
## и идущий домой ломает сразу; гуляющий — только если его заперли с обеих сторон.
## Сила удара — в единицах твёрдости тайла: камень (1,4) и стекло — с одного удара, руда —
## с двух, стальная стена (4,0) — с двух. Блоки не пропадают: выпадают предметом.
const GIANT_SMASH_STUCK: float = 0.7      ## упирается столько, с, — и замахивается
const GIANT_SMASH_WINDUP: float = 0.6
const GIANT_SMASH_POWER: float = 2.0
const GIANT_SMASH_TRIES: int = 4          ## столько ударов по несокрушимому — и сдаётся
const GIANT_CAGED: float = 12.0           ## гуляющий упёрся слева и справа за столько с — заперт
## Большой червь (подземный, хотелка детей). Минусы для героя: роет мягкую породу (глину,
## песок, лишайник, брёвна) и может прорыть путь в землянку, кусает на 12, крепкий —
## 8 взмахов. Плюсы: медленный (45 px/с против 168 у героя), слепой — идёт на шум
## (копка 46, бег 40; шаг 14 — не слышит дальше 140 px), боится света, камень и руду не
## прогрызает — каменная стена его останавливает; оставляет готовые тоннели, а
## побеждённый уползает и оставляет рудный клубок и рыбки.
## Расчёт: укус 12 раз в ~1,8 с (замах 0,4 + пауза 1,4) — стоять рядом ≈ 6,7 ед./с;
## каждый удар героя отгоняет червя на 1,5 с — бой «ударил — отошёл» ≈ 8 заходов.
const WORM_HP: float = 280.0
const WORM_SPEED: float = 45.0
const WORM_WANDER_SPEED: float = 22.0
const WORM_DIG_TIME: float = 0.25         ## грызёт клетку мягкой породы, с
const WORM_DIG_MAX_HARD: float = 1.0      ## твёрже (камень 1,4, руда) — не прогрызает
const WORM_BITE: float = 12.0
const WORM_BITE_KNOCK: float = 220.0
const WORM_BITE_WINDUP: float = 0.4
const WORM_BITE_GAP: float = 1.4
const WORM_HEAR_NEAR: float = 140.0       ## тихий герой слышен ближе этого, px
const WORM_HEAR_FAR: float = 380.0        ## шумный (копает, бежит) — дальше
const WORM_HEAR_NOISE: float = 20.0       ## шум героя, с которого он «шумный»
const WORM_LIGHT_FEAR: float = 0.6        ## свет ярче — червь уползает
const WORM_RECOIL: float = 1.5            ## после удара пятится, с
const WORM_DEPTH: int = 25                ## появляется, когда герой глубже стольких клеток
const WORM_FISH: int = 4
const WORM_SEGMENTS: int = 9

# ---------------------------------------- ADR-002 Сеть и кооператив (docs/adr/0002-multiplayer.md)
## Секция зарезервирована MP-A (#86, § 9.2). Транспортные числа (порты, частоты,
## таймауты) — константы Net, а не Balance: калибровочный PR (MP-K) их не трогает.
const MP_MAX_PLAYERS: int = 4                ## хост + 3 клиента (§ 4.1)
const MP_BUDGET_PER_PLAYER: float = 0.5      ## бюджет ночи × (1 + k·(N−1)) (§ 4.7)
const MP_CAP_PER_PLAYER: int = 2             ## + к cap за каждого игрока сверх первого, не выше MAX_PHANTOMS
const MP_INTERVAL_PER_PLAYER: float = 0.35   ## интервал спавна ÷ (1 + k·(N−1))
const MP_SPAWN_INTERVAL_MIN: float = 1.5     ## нижняя граница интервала в сети, с
const MP_RESPAWN_DELAY: float = 15.0         ## респаун в сети без сдвига времени, с
const MP_BAG_OWNER_LOCK: float = 120.0       ## мешок поднимает только владелец, с
const MP_RELAY_HOLD_RADIUS_TILES: float = 12.0 ## отсчёт релея идёт, пока герой ближе
const MP_TEAM_RADIO_TILES: float = 20.0      ## товарищ на миникарте без питания ближе этого
const MP_ROLLCALL_COOLDOWN: float = 20.0     ## перекличка (G), с
## Было 4 (калибровка MP-K, #96): окно ответа NetTeam.ANSWER_WINDOW = 6 с, и у ответившего
## в первые 2 с огонёк гас раньше конца переклички — 17–28 % окна настоящий товарищ горел
## красным, как двойник (mp_balance_doppel). Огонёк не короче окна — ложного красного нет.
const MP_ROLLCALL_LIGHT: float = 6.0         ## зелёный огонёк ответившего, с
const MP_DOPPEL_REVEAL: float = 1.5          ## двойник «глючит» после удара, с
const MP_FRIENDLY_SLASH_CD: float = 1.0      ## кулдаун удара по своему, с
## Требование релея от N (#139; ADR-002 § 8 вопрос 3): RELAY_REQ × (1 + k·(N−1)),
## по детали — до целого. Зонд MP-K оценил первую победу вчетвером в 29.4 мин при цели
## 30–45: вчетвером копают вчетверо быстрее, а сырья релея нужно столько же.
const MP_RELAY_REQ_PER_PLAYER: float = 0.25
