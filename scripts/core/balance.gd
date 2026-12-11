class_name Balance
## Все числа игры в одном месте (ADR-001, решение D11).
##
## Ссылки «§ x.y» — на разделы docs/adr/0001-core-loop.md. Калибровочный PR (#33)
## меняет только этот файл; системные PR читают константы отсюда и не держат
## своих копий. Все значения положительные — это проверяет автотест.

# ---------------------------------------------------------------- § 4.1 Сутки
const DAY_LENGTH: float = 240.0        ## полный цикл день+ночь, с (было 150)
## Пока тебя не было (ADR-016, docs/come-back.md): игру закрыли дольше чем на AWAY_MIN секунд —
## мир успел отдохнуть: растения, плоды, вода в бочках, рыба и руда растут и без игрока. Не
## больше AWAY_MAX_DAYS смен: дольше — всё выросло и так. Хозяйство, тени и счёт смен стоят.
const AWAY_MIN: float = 600.0
const AWAY_MAX_DAYS: int = 12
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
## Логика, пакет 3 (docs/logic.md): память и время. Луч считается тактами LOGIC_HZ раз
## в секунду; номер такта — от часов забега (Game.game_time), поэтому у всех в сети
## один и тот же. Задержка — столько тактов (ПКМ по кругу), мигалка — столько тактов
## горит и столько же гаснет.
const LOGIC_HZ: int = 10
const DELAY_TICKS: Array[int] = [1, 2, 3, 5, 10, 20]
const BLINK_TICKS: Array[int] = [2, 5, 10, 20]
## Клиент: защёлка у себя не так, как у хоста, дольше стольких с — берёт хостовую.
const LATCH_SYNC_GRACE: float = 0.8
## Логика, набор 5 (docs/logic.md): счётчик — разряд числа. Основания по кругу (ПКМ): сколько
## цифр у разряда. Перенос — тонкий луч на столько тактов: соседний счётчик ловит его фронт,
## а до следующего переноса луч успевает погаснуть даже у двоичного разряда под мигалкой 0,2 с.
const COUNTER_BASES: Array[int] = [10, 2, 8, 16]
const COUNTER_CARRY_TICKS: int = 2
## Заводной котик (ADR-008, docs/clockwork.md): сколько клеток на ленте пульта, сколько секунд
## занимает команда (и сколько — в режиме «медленно»), на сколько клеток котик отходит от пульта.
const CLOCKWORK_TAPE: int = 16
const CLOCKWORK_TICK: float = 0.5
const CLOCKWORK_TICK_SLOW: float = 1.0
const CLOCKWORK_LEASH: int = 12
## «Возьми»: в лапах не больше стольких вещей одного вида — как ходка тележки (CART_LOAD).
## «Вниз»: с уступа котик спрыгивает не глубже стольких клеток; «вверх» — на ступеньку в один блок.
const CLOCKWORK_CARRY: int = 4
const CLOCKWORK_DROP: int = 3
## Раздатчик: не чаще раза в столько с; предмет вылетает вперёд с такой скоростью, px/с.
const DISPENSER_COOLDOWN: float = 0.3
const DISPENSER_TOSS: float = 90.0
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
	# Двойник бил на 40: три удара — и котик уже отдыхает (аудит декабря 2026, § 5). Он приходит
	# под видом товарища, первый удар почти всегда неожиданный, поэтому у ребёнка оставалось два
	# удара на то, чтобы понять и ответить. Теперь 30 — четыре удара, как у копателя.
	"doppel":   {"hp": 120.0, "speed": 168.0, "dmg": 30.0, "light_flee": INF,  "from_night": 6, "cost": 6.0, "max": 1},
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
## Доля начальной переписи, которую руда возвращает за рассвет (уголь ≈ 42 клетки) —
## наименьшая скорость. Чем больше выкопано, тем быстрее: ORE_REGROW_DEFICIT от
## нехватки. Шесть шахтёров (≈ 35 клеток за смену каждый) держат мир на 2/3 руды,
## десять — на половине; с прежней ровной скоростью шестеро выкапывали всё за 87 смен.
const ORE_REGROW_RATE: float = 0.01
const ORE_REGROW_DEFICIT: float = 0.06
## Разведанная порода тоже зарастает, если все герои дальше стольких клеток (по обеим
## осям): раньше руда росла только в тумане, и у обжитых мест она кончалась навсегда.
const ORE_REGROW_HERO_GAP: int = 45
## Жилу выкопали целиком — новых жил в глубине за рассвет, клеток на каждую руду.
const ORE_REGROW_SEEDS: int = 4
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
const BLACK_BOX_CRYSTALS: int = 2      ## кристаллов за шкатулку теней (ADR-005 § 7, #169)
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
## Роль места (вожак, мастер, …) выбирает, какие виды, как у тайников руин.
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
## Небесный чердак Первой семёрки: между верхом рельефа под ним (с деревьями и
## руинами) и днищем чердака — SKY_CLEARANCE_MIN..MAX пустых клеток. Прыжок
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
## Склон «лесенкой»: посадка мягкая, если ступень по ходу кончается не дальше стольких клеток.
const SKI_STAIR_LOOK: int = 3
## Канатка (docs/ski.md, пакет 2): опоры, трос, гондола, лифт.
const CABLE_RANGE: float = 64.0      ## канат между опорами — не длиннее, клеток (пролёт над трамплином)
const CABIN_SPEED: float = 80.0      ## гондола по канату, px/с (лифт — так же)
const CABIN_RIDE_WAIT: float = 2.0   ## сел в стоящую — через столько с едет
const CABIN_ARRIVE_WAIT: float = 4.0 ## приехал с седоком — стоит столько с (успеть выйти), потом назад
const CABIN_AUTO_WAIT: float = 2.5   ## автоматика (луч в опору): стоянка на конце, с
const CABIN_HALT_WAIT: float = 3.0   ## остановка по пути (опора у площадки): стоит столько с
## Грузовая гондола (docs/workers.md § 12): столько предметов кабинка берёт за рейс. Тележка —
## 4 предмета на 16 клеток и котик при ней; гондола — пролёт до 64 клеток и лифт, без котиков,
## но с лучом в опору.
const CABIN_CARGO: int = 24
const CABLE_SYNC: float = 2.0        ## хост шлёт поправку гондол в пути не реже, с (события — сразу)
## Курорт (docs/ski.md, пакет 3): прокат за рыбок и рекорды табло.
const RENT_PRICE: Dictionary = {IDs.I.SLED: 3, IDs.I.SKIS: 5, IDs.I.SNOWBOARD: 6}
const RENT_REACH: float = 40.0       ## прокат слышит героя ближе стольких px
## Прокат выдаёт не сам предмет, а его прокатную копию на срок: снаряжение → прокатное.
const RENT_ITEM: Dictionary = {IDs.I.SLED: IDs.I.RENT_SLED, IDs.I.SKIS: IDs.I.RENT_SKIS,
		IDs.I.SNOWBOARD: IDs.I.RENT_SNOWBOARD}
const RENT_MINUTES: int = 10         ## срок проката, минут (сервер и хост — флаг --rent-time=МИН)
const RENT_MINUTES_MAX: int = 120    ## больше флаг не даёт: секунды срока едут по сети в u16
const RENT_EXTEND_AT: float = 0.5    ## продлить можно, когда осталось не больше этой доли срока
const RENT_WARN: float = 60.0        ## за столько секунд до конца срока — напоминание
const RENT_GRACE: float = 20.0       ## срок вышел в заезде: дать докатиться, но не дольше, с
const RENT_COAST: float = 60.0       ## «в заезде» — в воздухе или быстрее стольких px/с
const RENT_SYNC: float = 10.0        ## хост напоминает клиенту остаток срока не реже, с
const RENTALS_MAX: int = 1           ## прокатов на карте (сервер — флаг --rentals=N, своя игра — настройка)
const RENTALS_CHOICES: Array = [1, 2, 3, 5]   ## что предлагает настройка «Прокатов на карте»
const RENTALS_LIMIT: int = 20        ## больше флаг не даёт


## Чем катается предмет id: для санок, лыж, доски и их прокатных копий — само снаряжение
## (ключ SKI_GEAR), для остального — 0.
static func ski_base(id: int) -> int:
	if SKI_GEAR.has(id):
		return id
	for gear in RENT_ITEM:
		if int(RENT_ITEM[gear]) == id:
			return int(gear)
	return 0


## Предмет id — прокатный: его срок ведёт хозяин рюкзака, хранить и передавать его нельзя.
static func rented(id: int) -> bool:
	return id != 0 and not SKI_GEAR.has(id) and ski_base(id) != 0


const JUMP_MIN_TILES: float = 2.0    ## прыжок короче — не считается (просто кочка)
const JUMP_MIN_AIR: float = 0.35     ## и в воздухе не меньше, с
const RUN_MIN_SPEED: float = 120.0   ## заезд для рекорда скорости: быстрее, px/с
const FALL_SAFE_TILES: float = 6.0
const FALL_DMG_PER_TILE: float = 6.0
const FALL_FREE_SPEED: float = 150.0
## Резина (docs/rubber.md). Сок каучука с серой — резиновый блок: RUBBER_CRAFT_LATEX сока и
## одна сера дают RUBBER_CRAFT_OUT блоков. Блок пружинит и смягчает падение; чем толще
## резина под лапами (сам блок и резина под ним, до RUBBER_LAYERS слоёв), тем сильнее — в
## таблицах ниже значения для одного, двух и трёх слоёв.
const RUBBER_CRAFT_LATEX: int = 2
const RUBBER_CRAFT_OUT: int = 2
const RUBBER_LAYERS: int = 3
## Отскок сам собой (ничего не нажато): доля скорости удара, что возвращается вверх.
## Слабее RUBBER_BOUNCE_MIN резина не подбрасывает — шаг со ступеньки не прыжок.
const RUBBER_BOUNCE_K: Array = [0.60, 0.70, 0.80]
const RUBBER_BOUNCE_MIN: float = 160.0
## Раскачка: с зажатым прыжком резина подбрасывает сильнее удара — во столько раз, но не
## выше RUBBER_BOUNCE_MAX, px/с: это 11, 15 и 19 клеток высоты (v² / 2g). Потолок ниже
## безопасной высоты той же толщины: батут сам по себе не ушибает.
const RUBBER_PUMP_K: Array = [1.14, 1.31, 1.46]
const RUBBER_BOUNCE_MAX: Array = [575.0, 668.0, 749.0]
## Прыжок с резины с места: во столько раз сильнее обычного — 7, 8,5 и 10 клеток против трёх.
const RUBBER_JUMP_K: Array = [1.5, 1.65, 1.8]
## Падение на резину: до RUBBER_SAFE_TILES клеток — не больно (на земле — FALL_SAFE_TILES),
## дальше урон за клетку — доля RUBBER_FALL_K от обычного.
const RUBBER_SAFE_TILES: Array = [12.0, 18.0, 24.0]
const RUBBER_FALL_K: float = 0.5
## Резиновая стена: влетел в неё боком быстрее RUBBER_WALL_MIN — отбросит назад с долей
## скорости RUBBER_WALL_K; RUBBER_WALL_FLY секунд котик летит сам (к этой стене руль не
## слушается). В воздухе с зажатым прыжком это толчок лапами: назад не слабее
## RUBBER_WALL_KICK и вверх на RUBBER_WALL_UP — по трубе из двух резиновых стенок (три
## клетки между ними) котик поднимается зигзагом, от стенки к стенке.
const RUBBER_WALL_MIN: float = 110.0
const RUBBER_WALL_K: float = 0.9
const RUBBER_WALL_KICK: float = 190.0
const RUBBER_WALL_FLY: float = 0.2
const RUBBER_WALL_GAP: float = 0.12   ## пауза до следующего отскока от стены, с
const RUBBER_WALL_UP: float = 265.0
## Резиновый потолок: прыгнул в него быстрее RUBBER_CEIL_MIN — отобьёт вниз с этой долей скорости.
const RUBBER_CEIL_MIN: float = 110.0
const RUBBER_CEIL_K: float = 0.8
## Предметы и котики-мобы (ниндзя, Большой Мур) на резине: доля скорости в отскок и удар,
## слабее которого лежат и стоят спокойно, px/с.
const RUBBER_THING_K: float = 0.55
const RUBBER_THING_MIN: float = 90.0
## Звёздочка ниндзя рикошетит от резины не больше стольких раз (потом втыкается).
const RUBBER_STAR_BOUNCES: int = 3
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
## Пирог своими лапами (хотелка детей, docs/cats.md): три колоска — мука; в печку (своя
## или печь пекарни Города котиков) идут мука, яйцо из гнезда, вишни и уголь — и через
## OVEN_BAKE_TIME секунд выходит пирог. Раньше пирог был только в пекарне: три вишни и уголь.
## Цена в секундах труда выросла с 12 до 19 — задание Бабушки, прилавок и пирог червю
## остаются в целях ревизии (docs/economy.md § 7).
const FLOUR_WHEAT: int = 3
const PIE_FLOUR: int = 1
const PIE_EGGS: int = 1
const PIE_CHERRIES: int = 2
const PIE_COAL: int = 1
const OVEN_BAKE_TIME: float = 6.0
## Припасов в печке — не больше чем на столько пирогов (тележка возит их из сундука).
const OVEN_SETS: int = 4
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
## Звёздочка в лапах (хотелка детей, docs/cats.md): воткнулась в стену или землю — торчит
## STAR_STUCK_TIME секунд (последние STAR_STUCK_WARN мигает), и её забирает герой, подошедший
## ближе STAR_PICK_DIST: издалека она не притягивается — за ней надо сходить. Разом в мире
## торчит не больше STAR_STUCK_MAX: отряд из пяти ниндзя бросает по шесть звёздочек в секунду.
## Бросок героя: STAR_THROW_SPEED px/с, STAR_THROW_LIFE секунд полёта (30 клеток), не чаще
## раза в STAR_THROW_CD. Урон STAR_THROW_DMG — слабее взмаха (38), зато издалека: ниндзя
## расколдуют две звёздочки (отбитая взмахом — по-прежнему одна), птицу сбивает одна.
const STAR_STUCK_TIME: float = 25.0
const STAR_STUCK_WARN: float = 6.0
const STAR_PICK_DIST: float = 30.0
const STAR_STUCK_MAX: int = 24
const STAR_THROW_SPEED: float = 300.0
const STAR_THROW_LIFE: float = 1.6
const STAR_THROW_DMG: float = 30.0
const STAR_THROW_CD: float = 0.45
## Вещь, брошенная из рюкзака (InvOps.drop, docs/kids-controls.md): летит вперёд от героя
## примерно на шесть с половиной клеток — дальше радиуса притяжения (ItemEntity.MAGNET_DIST,
## 70 px), иначе она тут же вернулась бы в лапы. DROP_PICKUP_DELAY секунд её не подбирает
## никто, потом — ближайший герой: другу, что стоит впереди, она ближе.
const DROP_THROW: Vector2 = Vector2(260.0, -180.0)
const DROP_PICKUP_DELAY: float = 1.5
## Кирка-коготь (docs/cats.md, «Инструменты и приспособления»; хотелка детей): лежит в
## рюкзаке — и котик копает быстрее, в лапу брать не надо (как элитры). Во сколько раз —
## по предмету; в рюкзаке несколько — считается лучшая. Прочности нет: игра детская. Рубку
## деревьев кирка не ускоряет. С навыком «Острые коготки» (до ×1,45) множители
## перемножаются: кристальная кирка у прокачанного котика — ×2,6, камень за полсекунды.
## Порядок — по ступеням: номер ступени (1…3) едет по сети в записи героя (PF2_PICK).
const CLAW_PICKS: Dictionary = {
	IDs.I.CLAW_PICK: 1.25,
	IDs.I.CLAW_PICK_IRON: 1.5,
	IDs.I.CLAW_PICK_CRYSTAL: 1.8,
}


## Ступень кирки-когтя по предмету: 1…3 по порядку CLAW_PICKS, 0 — не кирка.
static func pick_tier(id: int) -> int:
	return CLAW_PICKS.keys().find(id) + 1


## Предмет ступени tier (IDs.I.NONE — такой ступени нет).
static func pick_item(tier: int) -> int:
	var ids: Array = CLAW_PICKS.keys()
	return int(ids[tier - 1]) if tier >= 1 and tier <= ids.size() else IDs.I.NONE


## Во сколько раз быстрее копает кирка ступени tier (без кирки — ×1).
static func pick_k(tier: int) -> float:
	return float(CLAW_PICKS.get(pick_item(tier), 1.0))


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
## Каждый третий удар не отгоняет, а злит: червь сразу замахивается (огрызается) —
## вдвоём его не «запинать» без ответа, у боя есть ритм «бей, бей, бей — отскочи».
const WORM_HP: float = 280.0
const WORM_SPEED: float = 45.0
const WORM_WANDER_SPEED: float = 22.0
const WORM_FALL_SPEED: float = 140.0      ## падает, если породу вокруг выкопали, px/с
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
const WORM_SNAP_HITS: int = 3             ## каждый такой удар — огрызается (сразу замах укуса)
## Охота толпой: каждый ещё один герой ближе WORM_PARTY_RADIUS при появлении — здоровья
## +WORM_PARTY_HP от WORM_HP. Вдвоём 490 (13 взмахов, ~6 на котика), втроём 700 —
## иначе двое выносят червя «с двух шалбанов» за 2–3 с (запись «Охота на червя»).
const WORM_PARTY_HP: float = 0.75
## После удара колечки сжаты столько с — следующий взмах не проходит (как кадры
## неуязвимости у боссов). Одному котику не мешает (взмах раз в 0,45 с), а вдвоём
## урон не удваивается: не чаще 2 ударов в секунду — бой вдвоём ≈ 7–9 с, а не 3.
const WORM_HIT_SHIELD: float = 0.5
const WORM_PARTY_RADIUS: float = 640.0
const WORM_DEPTH: int = 25                ## появляется, когда герой глубже стольких клеток
const WORM_FISH: int = 4
const WORM_SEGMENTS: int = 9

# ---------------------------------------- Ручной червь (docs/worms.md)
## Приручение: три угощения из лапы (E рядом с червём, лакомство в руке). Пока червь чует
## лакомство, он не кусает, но ждёт недолго: не угостили за PET_SNIFF с — обижается на
## PET_TEASE с (иначе яблоко в лапе делало бы его безобидным навсегда).
## Работа: рейс PET_TRIPS с под землю, одно лакомство из кормушки за рейс; груз — на ~12 с
## копки (tools/economy_audit.py, § 7): за смену 4 рейса — около трети дня копки, еда —
## четверть принесённого. Голод считается рейсами: нет еды — червь спит и не пропадает.
const PET_HEARTS: int = 3                 ## угощений до дружбы
const PET_EAT_TIME: float = 2.0           ## жуёт угощение, с
const PET_CALM_TIME: float = 6.0          ## после угощения не кусает, с
const PET_SMELL: float = 150.0            ## чует лакомство в лапе героя ближе этого, px
const PET_SNIFF: float = 10.0             ## столько ждёт угощения, с
const PET_TEASE: float = 12.0             ## не дождался — столько не верит лакомству, с
const PET_FEED_REACH: float = 64.0        ## E — угостить: до головы или колечка, px
const PET_HEART_LOSS_CD: float = 4.0      ## свет отнимает сердечко не чаще, с
const PET_REST: float = 4.0               ## отдых дома между рейсами, с
const PET_FEEDER_CAP: int = 8             ## лакомств в кормушке
const PET_LINK_CELLS: int = 6             ## кормушка и ящик запроса — не дальше от норы, клеток
const PET_WORLD_MAX: int = 60             ## ручных червей на мир (сервер на 40 игроков)
## Хозяйство, этап 1 (docs/workers.md): работники — расколдованные котики-ниндзя. Работу
## задаёт постройка, у которой работник стоит; зарплата — рыбка за смену из копилки.
const WORKERS_PER_HERO: int = 4           ## работников у одного игрока в мире (ещё по одному — за звёзды прилавка)
const WORKERS_PER_WORLD: int = 60         ## работников на мир (сервер на 40 игроков)
const WORKER_HIRE_CELLS: int = 80         ## расколдованный идёт к свободному месту хозяина не дальше, клеток
const WORKER_PAY: int = 1                 ## рыбок работнику за смену
const WORKER_PAY_CHECK: float = 3.0       ## голодный работник заглядывает в копилку раз в столько секунд
const PAIL_CAP: int = 30                  ## рыбок в копилке
const PAIL_STEP: int = 5                  ## рыбок кладёт одно нажатие E
## Копилки хозяина — одна казна: рыбку за смену работник берёт из копилки, в зоне которой
## стоит его место, а если она пуста — из любой другой копилки хозяина. Место в зоне хоть
## одной копилки — в хозяйстве, работники ходят туда за делом; вне зон — нет (раньше каждой
## корзине вдали нужна была своя копилка с рыбками: «для каждого кота своя копилка»,
## владелец, декабрь 2026).
## Зона течёт по клеткам (FishPail.flood): в неё входят клетки, до которых от копилки можно
## дойти не больше чем за PAIL_REACH шагов — шаг на соседнюю клетку по стороне, сквозь
## твёрдое зона не идёт, двери её пускают («область влияния должна распространяться по
## клеткам: радиус есть, но он идёт по клеткам», владелец). На открытом месте это ромб, в
## постройке зона течёт по комнатам и шахтам: этаж за глухим перекрытием — вне зоны, пока к
## нему нет прохода. Копилку можно вырастить (FishPail.grow): уровень — шире зона.
const PAIL_REACH: Array[int] = [12, 18, 24]   ## зона копилки по уровням: шагов по клеткам от неё
## Ночью тень (с третьей ночи; света она не боится) тянется к копилке и тащит по рыбке раз в
## SHADE_DRAIN_PERIOD секунд. Прогонишь или рассеешь — бросит. Сторож у копилки стоит рыбку за
## смену и гонит её звоном: без него пропадает до PAIL_NIGHT_LOSS рыбок за ночь.
const PAIL_NIGHT_LOSS: int = 5            ## тени за ночь вытащат из одной копилки не больше
const SHADE_FISH_CARRY: int = 2           ## рыбок уносит одна тень
## Сундук рабочего места, прилавка и почты — не дальше стольких клеток. Было 2: сундук в трёх
## клетках от корзины «не видели», и работник стоял без дела (плейтест, декабрь 2026).
const WORK_CHEST_CELLS: int = 6
## Работники сами берут работу (docs/workers.md § 2): у места нет дела WORKER_SWITCH_WAIT
## секунд — работник уходит на свободное место хозяина, где дело есть (не дальше
## WORKER_SWITCH_CELLS клеток — столько же, сколько идёт к месту расколдованный; было 40: с
## копилками по всему хозяйству работники берут работу «везде»). Свободное место, где дело ждёт
## дольше WORKER_FAIR_WAIT
## секунд, забирает работника и у занятого — после ходки: один котик на два места ходит
## между ними по очереди. Идёт он по дороге (WorkerPath), клетка — за WORKER_STEP секунд.
const WORKER_SWITCH_WAIT: float = 3.0
const WORKER_FAIR_WAIT: float = 15.0
## Вахта: пришёл на место — работает там не меньше WORKER_WATCH секунд, пока дело есть, и только
## потом уходит туда, где оно заждалось. Без вахты котик уходил после каждой ходки: мест больше,
## чем работников, заждавшееся находилось всегда — и четверть светового дня хозяйство шло, а не
## работало (стенд farm_factory: «в пути» 24–27 %, на заводе из четырёх работников — 44 %).
const WORKER_WATCH: float = 30.0
## Дорога в счёт: секунда ходу до свободного места стоит стольких секунд его ожидания. Место в
## 40 клетках (10 с ходу) должно прождать на 30 с дольше соседнего, чтобы работник выбрал его.
const WORKER_WALK_WEIGHT: float = 3.0
const WORKER_SWITCH_CELLS: int = 80
const WORKER_STEP: float = 0.25
## Подписи над работниками на телефоне крупнее во столько раз (Workers.label_scale).
const WORLD_LABEL_TOUCH: float = 1.5
const BASKET_REACH: int = 8               ## корзина трясёт деревья и кусты не дальше, клеток
const BASKET_EVERY: float = 6.0           ## ходка корзины, секунд (и секунда передышки): около 21 за день
const CART_REACH: int = 16                ## тележка возит по прямой не дальше, клеток
const CART_LOAD: int = 4                  ## предметов за ходку
const CART_BASE: float = 3.0              ## ходка тележки: столько секунд…
const CART_PER_CELL: float = 0.4          ## …и столько на клетку пути
## Хозяйство, этап 6: верстак. Котик-мастер делает вещь по образцу из сундука рядом. Лапками
## герой делает вещь мгновенно, поэтому верстак бережёт не время, а внимание: цепочка
## «черви и сад → сундук → верстак → прилавок и ракета» работает без хозяина.
## Хозяйство, этап 7: пост сторожа. Ночью сторож раз в GUARD_EVERY секунд (и секунда передышки)
## звонит — тени ближе GUARD_RADIUS клеток убегают на GUARD_FLEE секунд. Между звонами они
## успевают подойти: пост слабее сирены (10 клеток, 10 с) и света не заменяет.
const GUARD_RADIUS: int = 7               ## звон слышен теням не дальше, клеток
const GUARD_EVERY: float = 8.0            ## обход, секунд: звон — на его середине
const GUARD_FLEE: float = 5.0             ## тени бегут от поста, секунд
const GUARD_WALK: int = 3                 ## сторож отходит от поста на столько клеток
const GUARD_LIGHT: float = 1.0            ## фонарь на столбе светит, как обычный фонарь (пока сторож на дежурстве)
const BENCH_EVERY: float = 10.0           ## одна вещь, секунд (и секунда передышки): около 14 за день
## Хозяйство, этап 9: пенёк лесоруба. Котик-лесоруб рубит взрослое дерево не дальше LUMBER_REACH
## клеток от пенька и тут же сажает на его месте семечко: росток вырастает за 200–260 с — за
## смену. Дерево — 2–4 бревна, поэтому бревно стоит рощи: пять деревьев дают около 15 брёвен за
## смену, заказу почты на 30 брёвен нужны десять. До пенька брёвна рубил только герой, и
## хозяйство не могло ни продать бревно и дверь, ни построить себе новую тележку (стенд
## farm_factory, декабрь 2026: бревно — в каждом четвёртом заказе краёв, из 113 предметов
## хозяйство делало само 60).
const LUMBER_REACH: int = 8               ## лесоруб рубит деревья не дальше, клеток (как корзина — BASKET_REACH)
const LUMBER_EVERY: float = 10.0          ## одно дерево, секунд (и секунда передышки): около 14 за день
## Хозяйство, этап 2 (docs/workers.md § 8): прилавок. Днём приходят покупатели — по одному,
## до STALL_QUEUE в очереди, STALL_DAY за день. Товар берут из сундука рядом или из лап героя.
## Зелёная полоска терпения — рыбки, сердечко и серия; жёлтая — только рыбки; ушёл — серия
## обрывается. Доход: до 7 рыбок за смену без серии и до 14 с серией вдвое — не больше 75 %
## обычного дохода (19 рыбок, docs/economy.md § 4; метрики — tools/economy_audit.py).
const STALL_REACH: int = 40               ## прилавок открыт, пока хозяин не дальше, клеток
## «У прилавка»: хозяин ближе стольких клеток встречает покупателей сам. Дальше (в шахте под
## прилавком, на другом этаже башни) приходят только те, чей заказ уже лежит в сундуках рядом:
## раньше приходили все, ждали и уходили обиженными, пока хозяин копал по соседству.
const STALL_AT_CELLS: int = 10
## С продавцом (работник за прилавком или придёт сам) «у прилавка» — это у самого прилавка:
## ближе стольких клеток хозяин торгует сам, и приходят все покупатели дня. Дальше торгует
## продавец — тем, что лежит в сундуках. Раньше и тут было STALL_AT_CELLS: хозяин чинил верстак
## в восьми клетках от своего прилавка, покупатели шли за товаром, которого нет, ждали и
## уходили обиженными — серия не росла, сердечки таяли, а стоило уйти подальше, и тот же
## прилавок с продавцом торговал без единой обиды (стенд farm_factory, декабрь 2026: хозяин
## рядом — уходят трое в день, хозяин далеко — никто).
const STALL_SELF_CELLS: int = 3
const STALL_QUEUE: int = 3                ## покупателей в очереди
const STALL_DAY: int = 4                  ## покупателей за день (Farm.PLANS)
const STALL_FIRST: Array = [6.0, 12.0]    ## первый покупатель — через столько секунд после открытия
const STALL_EVERY: Array = [35.0, 50.0]   ## следующий — раз в столько секунд
const STALL_PATIENCE: Array = [60.0, 90.0]  ## терпение покупателя, с
const STALL_GREEN: float = 0.5            ## доля терпения, выше которой полоска зелёная
const STALL_STREAK: Array = [3, 6]        ## довольных подряд: в полтора раза и вдвое больше рыбок
const STALL_LEFT_PENALTY: int = 3         ## каждый третий ушедший за день уносит сердечко
const STALL_ARRIVE: float = 1.4           ## покупатель подходит к прилавку, с
const STALL_LEAVE: float = 1.8            ## и уходит, с
const STALL_SERVE: float = 1.0            ## из сундука берёт сам не раньше, чем через столько секунд
const STALL_SELLER_SERVE: float = 1.0     ## продавец-работник отдаёт заказ из сундука за столько секунд
## Хозяйство, этап 3 (docs/workers.md § 4): рыбалка. Рыба в озере — живой запас: прирост за
## смену = FISH_GROWTH × рыб × (1 − рыб / предел). Рыбак у удочки берёт за световой день долю
## ROD_SHARE того, что есть: один на озере в 12 рыб держит запас на 8 и ловит 4 рыбки за
## смену (21 % обычного дохода), двое ловят те же 4 на двоих, трое выбирают озеро до дна.
const FISH_GROWTH: float = 1.5            ## прирост за смену на рыбу в почти пустом озере
const FISH_LAKE_CAP: int = 12             ## рыб в диком озере
const FISH_LAKE_START: float = 0.67       ## дикое озеро нового мира заселено на такую долю
const FISH_POND_CAP: int = 24             ## рыб в самом большом своём пруду
const FISH_CELLS_PER: int = 2             ## клеток воды на одну рыбу в своём пруду
const POND_MIN_CELLS: int = 6             ## водоём мельче рыбу не держит
const FISH_MIN: float = 2.0               ## рыб меньше — не клюёт: последним надо размножиться
const ROD_REACH: int = 3                  ## вода — не дальше от удочки, клеток
const ROD_SHARE: float = 0.5              ## рыбак вылавливает за световой день такую долю запаса
const ROD_TRIP: Array = [10.0, 120.0]     ## рыбак ловит одну рыбу не быстрее и не дольше, с
const ROD_BITE_K: float = 40.0            ## у героя клюёт через ROD_BITE_K / рыб секунд…
const ROD_BITE: Array = [3.0, 20.0]       ## …но не раньше и не позже, с
const ROD_BITE_WINDOW: float = 2.5        ## поплавок нырнул — успей нажать E за столько секунд
const ROD_HERO_CELLS: int = 5             ## герой отошёл дальше — леска смотана
## Свой пруд: ведро носит одну клетку воды; бочка под открытым небом копит дождь —
## BARREL_PER_SHIFT вёдер за смену (в Снегу вдвое: снег тает; в Адском краю дождя нет).
## Подкормленный пруд смену растёт вдвое быстрее.
const BARREL_CAP: int = 4                 ## вёдер воды в бочке
const BARREL_PER_SHIFT: float = 1.0       ## вёдер за смену
const BARREL_SKY_CELLS: int = 12          ## столько клеток над бочкой должно быть пусто
const POND_FEED_TIME: float = 240.0       ## корм действует столько секунд (смена)
const POND_FEED_K: float = 2.0            ## во столько раз быстрее растёт подкормленная рыба
## Хозяйство, этап 4 (docs/workers.md § 5): почтовая ракета. Три заказа других краёв в день,
## по рыбке за ~15 с труда в товаре; ракета улетает на рассвете и возвращается на следующем.
## Все три заказа каждый день при полном доверии — 18 рыбок, 95 % обычного дохода.
const MAIL_ORDERS: int = 3                ## заказов на площадке
const MAIL_FUEL: int = 2                  ## угля на старт ракеты
const MAIL_TILL: int = 99                 ## рыбок в почтовом ящике
const MAIL_DEMAND_DROP: float = 0.8       ## привёз товар — завтра за него платят такую долю
const MAIL_DEMAND_RISE: float = 0.1       ## не возил — цена растёт на столько в день
const MAIL_DEMAND_MIN: float = 0.6        ## ниже цена не падает
const MAIL_DEMAND_MAX: float = 1.5        ## выше не растёт
const MAIL_TRUST: Array = [3, 8]          ## выполненных заказов края до крупных заказов
const MAIL_TRUST_K: Array = [1.0, 1.25, 1.5]  ## во сколько раз крупнее заказ и плата
const MAIL_FLY_TIME: float = 2.4          ## ракета взлетает и садится, с
const MAIL_BOARD_CELLS: int = 12          ## доску заказов видно ближе стольких клеток
## «Сундуки хозяйства» вокруг площадки: дальше WORK_CHEST_CELLS ракета товар не берёт, но доска
## говорит, что он есть и его нужно только донести (MailPad.OF_STOCK). Клеток по каждой оси.
const MAIL_STOCK_CELLS: int = 40
## Этап 2 — рост и мастерство. Червь растёт рейсами: с PET_LEVEL_TRIPS[0] рейсов —
## второй уровень, с PET_LEVEL_TRIPS[1] — третий; груз по уровням — в WormPets.CARGO
## (на 12, 16 и 18 с копки). Навык «Мастер червей» (Skills.WORMS): червей по уровням
## навыка и сколько рейсов своих червей в этом мире нужно, чтобы его выучить.
const PET_LEVEL_TRIPS: Array = [20, 60]
const PET_LIMITS: Array = [1, 2, 3, 5]
const PET_MASTER_TRIPS: Array = [40, 150, 400]
## Этап 3 — глубина. Рейс по слоям: верхний, средние пещеры (Каменный зуб), глубина
## (Кристальный бур): чем глубже, тем дольше, а груз дороже ровно настолько. Каждый
## PET_SCALE_EVERY-й рейс червь приносит чешуйку.
const PET_TRIPS: Array = [60.0, 75.0, 90.0]
const PET_GEAR_LEVEL: Array = [1, 2, 3]   ## уровень червя для снаряжения слоя
const PET_SCALE_EVERY: int = 12
## Этап 4 — пирог, набеги, украшения. Пирог из кормушки: PET_PIE_TRIPS рейсов груз
## больше в PET_PIE_K раза (вниз до целого), и всё это время червь сам прогоняет диких
## от своего ящика. Пирог возвращает грузом вдвое больше своей цены (economy_audit, § 7):
## четыре рейса и округление вверх давали вчетверо — обычные лакомства теряли смысл.
## Набег: ночью к незащищённому ящику запроса с шансом PET_RAID_CHANCE приходит дикий
## червь — за PET_RAID_WARN с до этого дрожит земля; съедает половину и опрокидывает ящик.
const PET_PIE_TRIPS: int = 3
const PET_PIE_K: float = 1.5
const PET_RAID_CHANCE: float = 0.4        ## на ночь: набег раз в 2–3 ночи
const PET_RAID_WARN: float = 5.0
const PET_RAID_TIME: float = 4.0          ## столько жуёт ящик: ударь, посвети или угости — уползёт
const PET_RAID_DELAY: Vector2 = Vector2(8.0, 40.0)   ## через сколько секунд ночи, от и до
const PET_DECOR_MAX: int = 4              ## украшений норы (по чешуйке за каждое)

# ---------------------------------------- Мастерская, режим «креатив» (docs/adr/0011-workshop.md)
## Полёт (этап М2): прыжок дважды подряд — взлететь, ещё дважды — сложить лапки и упасть.
const FLY_DOUBLE_TAP: float = 0.35         ## окно второго нажатия прыжка, с (как в Minecraft)
const FLY_SPEED: float = 240.0             ## px/с — в полтора раза быстрее шага (Player.SPEED 168)
const FLY_FAST_K: float = 2.0              ## с бегом (Shift, кнопка «бег») — вдвое быстрее
const FLY_ACCEL: float = 2200.0            ## разгон и остановка, px/с²: встаёт в клетку без заноса
## Быстрая копка: клик — клетка сразу; с зажатой кнопкой — не чаще раза в столько секунд.
## Без паузы взмах курсора стирал бы по клетке за кадр — и свою постройку заодно.
const CREATIVE_DIG_GAP: float = 0.1
## Рубка растения в мастерской: не дольше стольких секунд.
const CREATIVE_CHOP: float = 0.15
## Положения кнопки времени и время суток каждого — Creative.CLOCK_*: это перечень, а не числа
## баланса.

# ---------------------------------------- ADR-002 Сеть и кооператив (docs/adr/0002-multiplayer.md)
## Секция зарезервирована MP-A (#86, § 9.2). Транспортные числа (порты, частоты,
## таймауты) — константы Net, а не Balance: калибровочный PR (MP-K) их не трогает.
const MP_MAX_PLAYERS: int = 4                ## хост + 3 клиента (§ 4.1)
const MP_DEDICATED_MAX_PLAYERS: int = 40      ## клиенты выделенного сервера, без его записи в списке
## Трудность растёт с числом игроков до этого порога, дальше — нет. Формулы ниже считались
## на отряд из четверых; на сервере на сорок мест бюджет ночи вырос бы в 20 раз при том же
## пределе теней (MAX_PHANTOMS), ядру нужно было бы в 10.75 раза больше деталей, а к котолёту
## пришло бы 39 лишних ниндзя. Восемь — цель «игроков на биом» из docs/rocket.md.
const MP_SCALE_PLAYERS: int = 8
const MP_BUDGET_PER_PLAYER: float = 0.5      ## бюджет ночи × (1 + k·(N−1)) (§ 4.7)
const MP_CAP_PER_PLAYER: int = 2             ## + к cap за каждого игрока сверх первого, не выше MAX_PHANTOMS
const MP_INTERVAL_PER_PLAYER: float = 0.35   ## интервал спавна ÷ (1 + k·(N−1))
const MP_SPAWN_INTERVAL_MIN: float = 1.5     ## нижняя граница интервала в сети, с
const MP_RESPAWN_DELAY: float = 15.0         ## респаун в сети без сдвига времени, с
const MP_BAG_OWNER_LOCK: float = 120.0       ## мешок поднимает только владелец, с
const MP_RELAY_HOLD_RADIUS_TILES: float = 12.0 ## отсчёт релея идёт, пока герой ближе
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


## Число игроков для формул трудности: от 1 до MP_SCALE_PLAYERS.
static func mp_scale_n(n: int) -> int:
	return clampi(n, 1, MP_SCALE_PLAYERS)
