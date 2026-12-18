extends Node
## Сеть по локальной сети (ADR-002, § 4.1; D1, D2): роли процесса, транспорт ENet,
## рукопожатие через SceneMultiplayer.auth_callback, четыре канала сообщений.
##
## Роли: OFFLINE (одиночная — всё как раньше), HOST (хост — тоже игрок), CLIENT.
## Системы решают «считать или показывать» одной проверкой Net.is_authority().
##
## Сообщения — кадры NetCodec (тип u8 + полезная нагрузка) через четыре RPC:
##   канал 0 — надёжный упорядоченный, хост → клиенты (мир, события, список игроков);
##   канал 1 — ненадёжный упорядоченный, хост → клиенты (состояние 20 Гц, OWN);
##   канал 2 — надёжный, в обе стороны (личное: инвентарь, команды, барьеры харнесса);
##   канал 3 — ненадёжный упорядоченный, клиент → хост (ввод 30 Гц).
## Обработчики регистрируют системные PR: Net.on(NetCodec.Msg.X, func(sender, payload)).
##
## Сессия (Net.session) — словарь; пустой = игра не задана (main.gd тогда открывает меню):
##   одиночная из меню (MP-B): {mode: "single", seed: N (−1 — случайный), hardcore: bool};
##   хост: {mode: "host", seed, slot: 0, session_name, port, nick};
##   клиент: {mode: "client", seed, slot, session_name, nick, host_ip, port}.
##
## Скрипт не ссылается на другие автозагрузки по имени: его грузит и tools/net_test.gd
## (режим --script, несколько экземпляров Net на поддеревьях со своими SceneMultiplayer).

signal peer_joined(peer_id: int, info: Dictionary)
signal peer_left(peer_id: int, info: Dictionary)
## Сессия началась: хост поднял сервер или клиент прошёл рукопожатие.
signal session_started
## Сессия кончилась (хост вышел, связь потеряна, leave()).
signal session_ended(reason: String)
## Клиент не вошёл: отказ хоста с причиной или хост не отвечает.
signal connection_failed(reason: String)
signal roster_changed
## Узнали (или не узнали) адрес для друзей из интернета — см. public_address/public_note.
signal public_address_changed
## Хост: игроку закрыт вход (BanList), через KICK_LINGER_MS он будет отключён. Чат хоста по
## этому сигналу говорит ему почему (NetChat): сам Net про чат не знает.
signal peer_banned(peer_id: int)

enum Role { OFFLINE, HOST, CLIENT }

# --- транспорт (§ 9.2: не баланс — калибровочный PR их не трогает)
## 45 — главы Первого рейса и команды станций от клиента по надёжному каналу 2.
## 46 — глиняные пласты на глубине (генерация мира того же сида другая, #418).
## 47 — логика на лучах: тайлы двери на луче, предметы огонька, стекла, заслонки, рычага,
##      кнопки и двери; хвосты net_state этих построек.
## 48 — спрятанный Мурград: деревня на острове в небе или в пещере (мир того же сида другой).
## 49 — горнолыжный курорт: тайлы снега, горок и полублока, предметы снега, шейпера, санок,
##      лыж и сноуборда, их рецепты; герой ходит по горкам (позиция сверяется по World.move_hero).
## 50 — канатка: предметы опоры, троса и гондолы, их рецепты; Msg.CABLE, IF_RIDE во вводе.
## 51 — курорт: табло и прокат (предметы, рецепты), InvOp.RENT, звуки курорта, рекорды в CABLE.
## 72 — продавец за прилавком: запись продавца в хвосте net_state прилавка.
## 73 — образец груза у тележки: хвост net_state тележки.
## 74 — дорога в спрятанный Мурград: лианы с сакур у краёв острова и колодец с лианой в
##      пещеру (мир того же сида другой: клетки колодца, две сакуры, места лиан и табличек).
## 75 — уровень копилки: два старших бита байта рыбок в хвосте её net_state; вложить копилку
##      в копилку — команда ACT_GROW (InvOp.NEURON).
const PROTO: int = 154               ## версия протокола: поднимать при смене кодека, IDs, таблиц DB (2 — MP-D: HIT, звуки, Fx; 3 — MP-H: LOBBY; 4 — MP-E: net_state машин, запись предмета в SPAWN; 5 — MP-G: CHEST, TECH, InvOp; 6 — MP-F: фантомы, Ent; 7 — MP-I: COOP; 8 — MP-J: TEAM; 9 — #139: требование релея в COOP RELAY; 10 — ADR-004: MISSION, глава в приветствии; 11 — #164: предмет горелки и рецепт, байт пламени в net_state; 12 — #167: предмет маяка и рецепт; 13 — #165: зеркало, смеситель, призма; 14 — #171: хвост seen в INV, байт иконки в NOTIFY, ручной список на слитках и оптика по подбору; 15 — #166: предметы коллектора и накопителя и их рецепты, байт запаса и байт цвет+режим в net_state накопителя; 16 — #172: сирена, линза, звук сирены; 17 — #175: предмет Радужного ядра и рецепт, дуги u8 и клетка ядра u32 в global, событие COOP CORE; 18 — #176: Ent.CAT, Msg.CAT, звук cat_meow; 19 — #170: рецепты фабрики сняты, предметы остались legacy; 20 — #309: KEY_X в маске ввода, бит 12; ЛКМ/ПКМ/окно сдвинуты на 13–15; 21 — #313: споровое волокно, панель, грядка и её рецепты, хвост net_state грядки; 22 — #312: тайлы панели игрока и двери, предметы двери и обшивки; 23 — #312: обшивка в снимке LAN — x и y по u16, не по байту; 24 — резерв #315; 25 — #314: предмет пресса и его рецепт, хвост net_state пресса; 26 — #315: InvOp.MARK, клетка сундука u32, кнопка метки базы; GLOBAL 42 Б — передачи u16 и метка базы 2×u16, владелец сундука u16 в net_state; 27 — #316: GLOBAL 56 Б — налёт: фаза u8, номер u16, цель 2×u16, награда u16, pad u8, остаток f32; 28 — элитры: предмет ELYTRA, игрок в STATE 19 Б (PF2_*), IF_GLIDE во вводе, Msg.BIRDS; 29 — котики: голова HELMET 4–7, Msg.VILLAGE, Ev.FISH, Msg.FLORA, плоды; 30 — InvOp.TALK и NAP: с жителями Мурграда говорит и клиент; 31 — Msg.MOBS: котики-ниндзя, звёздочки, Большой Мур; 32 — Большой червь, вид WORM в Msg.MOBS; 33 — котолёт: предмет доски склада и рецепт, Msg.ROCKET и TRAVEL, InvOp.VOYAGE, биом в приветствии; 34 — биом «Снег»: тайл ICE, предметы льда и шишки; 35 — вселенная: порт сервера биома в TRAVEL — клиент перелетает переподключением; 36 — биом «Грибной лес»: тайл MUSH_CAP, предметы шляпки, гриба и споры, аксессуар «Грибная шляпка»; 37 — сверка блоков: предмет глины, дропы земли и стекла, рецепты горелки и решётки; 38 — свой мир сервера: файл мира в приветствии, восемь своих блоков и их предметов; 39 — могилки героев: Msg.GRAVES, могилки в снимке мира; 40 — фейерверки: предмет и рецепт, F в маске ввода (бит 16), PF2_BOOST, Fx.FIREWORK, звуки салюта; 41 — усталость и сон: байт отдыха и OF_SLEEP в OWN (7 Б), PF2_SLEEP и PF2_TIRED, предмет и рецепт лежанки; 42 — фонтан желаний: Fx.FOUNTAIN, цветы фонтана в снимке; 43 — навыки котика: поле skills в рукопожатии, InvOp.SKILLS; 44 — биомы Город, Горы, Адский край: предмет вишнёвого пирога, InvOp.BAKE (печь пекарни); 52 — канатка: Msg.CABLE в пути — только гондолы (без канатов и рекордов), остановки у площадок; 53 — логика, пакет 2: плитка, датчик, цветная лампа, мяу-пианино, салютница — предметы и рецепты; 54 — логика, пакет 3: защёлка, задержка, мигалка, раздатчик — предметы, рецепты, net_state; 55 — тетрадь схем: InvOp.SETUP (призрак схемы), Msg.SCHEMES и SCHEME_UP (схемы мира); 56 — логика, пакет 4: нейрон — предмет, рецепт, net_state, InvOp.NEURON; 57 — чат: Msg.CHAT, поле chat в welcome, готовые фразы ChatRules.PHRASES; 58 — ручной червь: предметы и рецепты норы, кормушки и ящика запроса, хвосты их net_state, сердечки червя во флагах Msg.MOBS; 59 — червь, этапы 2–4: предметы и рецепты чешуйки, Каменного зуба и Кристального бура, навык «Мастер червей», два образца ящика запроса, хвост норы 8 байт (рейсы, снаряжение, украшения), «жуёт» во флагах Msg.MOBS; 60 — хозяйство, этап 1: предметы и рецепты корзины, тележки и ведёрка, хвосты их net_state, команда ведёрка идёт как InvOp.NEURON, поле lk в ROCKET (облёт); 61 — рецепты двери и обшивки: число рецептов входит в схему; 62 — срок проката: прокатные копии санок, лыж и сноуборда, событие Ev.RENT, хвост net_state проката (хозяин, срок), занять прокат — InvOp.NEURON; 63 — хозяйство, этап 2: предмет и рецепт прилавка, хвост его net_state (хозяин, сердечки, серия, прогноз, очередь из трёх покупателей); 64 — хозяйство, этап 3: предмет и рецепт удочки, хвост её net_state (заброс, запас рыбы, где поплавок), команда InvOp.FISH — рыбка лапками из общего запаса озера; 65 — свой пруд: предметы и рецепты ведра (пустое, с водой, с рыбкой) и дождевой бочки, хвост её net_state, бит «подкормлена» в хвосте удочки; 66 — хозяйство, этап 4: предмет и рецепт почтовой площадки, хвост её net_state (хозяин, ракета в пути, рыбки в ящике, три заказа); 67 — доска хозяйства: Msg.FARM — книга рыбок хозяйства владельцу; 68 — хозяйство, этап 6: предмет и рецепт верстака, хвост его net_state (образец и чего не хватает); 69 — хозяйство, этап 7: предмет и рецепт поста сторожа; 70 — тени таскают рыбки из копилки: флаг PHF_LOOT в пакете фантома, пятая графа книги рыбок в Msg.FARM; 71 — работники сами берут работу: состояние St.COME («идёт к месту с прежнего») в хвосте net_state рабочего места; 76 — резина: тайлы резины и серной жилы, предметы сока каучука, серы, резинового блока и семечка каучука, рецепт резины, звук boing, Fx.RUBBER; 77 — звёздочка ниндзя в лапах и пирог своими лапами: предметы звёздочки ниндзя, колоска, муки, яйца и печки, рецепты муки и печки, флаг NIF_PINNED («воткнута») в записи предмета, хвост net_state печки (печётся ли пирог, на сколько пирогов припасов), колоски и гнёзда пыхтунов в списке растений мира, пирог у прилавка — товар «с полки»; 78 — кирка-коготь: предметы медной, железной и кристальной кирки и их рецепты, ступень кирки в записи героя STATE (PF2_PICK, два бита второго байта флагов); 79 — ящик заказа: предмет и рецепт, хвост его net_state (четыре заказа: вещь, число, сколько лежит), команды окна идут как InvOp.NEURON; байт «сколько держать» в хвосте ящика запроса; причины простоя DONE у рабочего места и ENOUGH у норы червя; 80 — логика, набор 5: счётчик — предмет и рецепт, хвост его net_state (цифра и байт нажатий); 81 — хозяйство, этап 9: пенёк лесоруба — предмет и рецепт; срубленное лесорубом дерево — росток в том же узле списка растений Msg.FLORA; 82 — заводной котик: предмет пульта и рецепт, хвост его net_state (где котик, куда смотрит, клетка ленты, отказ и сама лента), команды окна идут как InvOp.NEURON; 83 — ателье: рисунок котика — поле chest в приветствии и хвост записи игрока в ROSTER (байт длины и Atelier.WIRE_BYTES байт), поле patterns в welcome; 84 — хранитель мира: пост хранителя — постройка без предмета, хвост её net_state (состояние, цель ходки, что несёт, фраза); 85 — созвездие миров: адреса и название соседнего мира в TRAVEL (hosts, world), соседи и порт в ROCKET (ln, pt), цель «соседний мир» в InvOp.VOYAGE; 86 — сосед по миру говорит в чат: вид CHAT.NPC (слот адресата, случай, номер фразы), слот адресата в хвосте net_state поста; 87 — проба сервера: hello с протоколом 0 — не вход, а вопрос «кто тут»; поле info в welcome (сведения о сервере для меню «Наши миры»); 88 — сосед-изобретатель: машины в рисунке построек файла мира и библиотека «на вырост» (мир того же сида и файла другой), флаг kept у машин, хвост поста 13 байт (номер постройки библиотеки), CHAT.NPC — пять байт (число к фразе), случаи фраз new и fuel; 89 — заводной котик, ступеньки и лапы: команды ленты «вверх», «вниз», «возьми», «положи», хвост пульта 10 байт (причина отказа отдельным байтом, вещь в лапах u16 и сколько её); 90 — образец груза заводного котика: хвост пульта 12 байт (образец u16), команда окна ACT_WANT (InvOp.NEURON: ячейка рюкзака с образцом), причина отказа «нет такой вещи»; 91 — сосед строит своё и добывает блоки сам: случаи фраз idea («придумал») и dig («иду добывать»), занятие ходки (чинит, копает, рубит) — два бита в байте состояния хвоста поста; 92 — хроника мира: сообщение CHRONICLE (список записей смен) и раздел chronicle в снимке входа; хвост поста соседа 22 байта (чего он ждёт от игроков: три раза предмет u16 и число); 93 — блоки ленты заводного котика: команды «повтори», «пока», «если», «иначе», «конец», число кругов в старших битах байта «повтори», хвост пульта 13 байт (счётчики кругов), команда окна ACT_NUM, причины отказа «не понимаю»; 94 — перфокарты заводного котика: сообщения CARDS (карты этого мира) и CARD_UP (карта клиента «В мир»), раздел world_cards в снимке входа; 95 — чат: номер реплики в кадре CHAT.TEXT и вид CHAT.FIX — хост меняет уже показанную реплику (цензор, ADR-014 § 3.6); 96 — метка игрока в списке ROSTER («не слушать» переживает смену ника) и вид CHAT.REPORT — жалоба на игрока (ADR-014 § 3.7); 97 — двор у Большого дерева: тайлы коры, листвы, досок, черепицы и гирлянды, их предметы и предметы фонов — дощатой стенки и дупла, семь рецептов (доски, стенка, черепица, кора, дупло, листва, гирлянда), коды обшивки 2 и 3; 98 — цветок света: предметы ростка и семи лепестков, рецепт ростка, постройка LightBud с хвостом net_state 5 байт (рост, луч и цвет цветка, ведущий цвет, хозяин u16); 99 — фонарик-цветок: предмет и рецепт, постройка FlowerLamp с байтом цвета лепестка в хвосте net_state; 100 — радужный цветок: предмет радужного лепестка, цвет цветка 0–8 в четырёх битах хвоста LightBud, «хозяин видел» переехал в байт ведущего цвета; 101 — сетевой мир помнит уход игрока: вид COOP.AWAY — карточка «С возвращением!» (строки и значки), бит 6 состояния покупателя в записи прилавка — заказ лежит в сундуке; 102 — выброшенная вещь не идёт в лапы бросившему, пока он не отошёл: флаг NIF_HELD (16) в байте флагов записи предмета — клиент такую вещь «на глаз» не притягивает; 103 — нитки света на нашивке: поле light в приветствии, байт маски ниток в записи игрока после рисунка, событие EVENT.THREAD — хост говорит владельцу героя, что нитка вшита; 104 — мячик (ToyBall, ADR-022): предмет BALL и его рецепт из резины, строка звёздочки в MOBS несёт флаг 4 «это мячик» — у него «отражена» значит «плавает», «воткнулась» — «лежит»; 105 — ворота для мячика (ToyGoal, ADR-022, этап 2): предмет GOAL и его рецепт из досок и резины, постройка Goal — в хвосте её записи счёт и номер последнего гола; 106 — перо ночной птицы (ADR-025): предмет FEATHER, герой-птичка — бит 2 флагов игрока в STATE (PF_BIRD) и бит 0 флагов OWN (OF_BIRD), оба раньше пустовали; 107 — котёнок на крыше (ADR-027): в строках MOBS новый вид котика-моба KITTEN, биты его флагов значат своё — хозяин (номер жителя) и что малыш делает; новых сообщений и команд нет; 108 — поручение города (ADR-028): команда InvOp.ERRAND — сдать поручение у стола с печатью в ратуше; в пакете GLOBAL поле u16 по смещению 7, где была заглушка 0 снятого счётчика данных, несёт счёт выполненных поручений и бит «сегодняшнее выполнено»; 109 — дела заводного котика: команды ленты «покрась», «поставь», «копай» (номера 13–15), причины отказа «нет блоков», «клетка занята», «впереди пусто», «блок не копается», «сундук полон», в хвосте пульта за лентой — краска: число клеток и по два байта на клетку; 110 — подарок рассвета «Огнеупорные усы» (#1045, ADR-021): подарков стало восемь, и поле подарков пакета OWN выросло с байта до двух — пятнадцать бит маски и старший «подарок ждёт» (Perks.pack); пакет OWN — 8 или 12 Б вместо 7 или 11, поля за подарками сдвинулись на байт; 111 — котёл и мышиное зелье (ADR-029): два новых предмета — «Котёл» и «Мышиное зелье»; форма героя — новый последний байт строки игрока STATE (20 Б вместо 19) и пакета OWN (9 или 13 Б вместо 8 или 12): 0 — котик, 1 — мышка; хвост состояния котла — четыре байта; 112 — мышка пролезает в лаз (ADR-029, этап К2): форма героя 2 — «мышка без срока»: зелье кончилось, а котику тесно; бит 30 маски клавиш ввода — у владельца малое тело: вырасти обратно решает он, хост узнаёт по биту; 113 — книга рецептов (ADR-029, § 11): личное событие EVENT «запись в альбом» (Ev.ALBUM: какой альбом профиля и что в него записать) — хост говорит владельцу героя, что тот сварил зелье по рецепту края; 114 — элитры из перьев (ADR-025, § 10): в конце списка рецептов новая строка — дюжина перьев ночных птиц → элитры; команда CRAFT называет рецепт номером, у старой сборки этого номера нет; 115 — задачки заводного котика гостю: личное событие Ev.TASKS — u16, маска задачек, которые решил пуск гостя (ClockworkTasks.mask_of); 116 — тайл GEL: гель соседа в шахте; 117 — заказ почты от мира созвездия: старший бит номера края в хвосте почтовой площадки; 118 — хвост кадра CHEST у сундука соседа: что в нём числится за героем; 119 — байт дома в строке игрока STATE: в каком доме герой в гостях; 120 — байт цветов мячика в строке звёздочки Msg.MOBS: мячик в цветах нашивки бросившего; 121 — задание дня по сети: поле daily пакета GLOBAL и команда InvOp.DAILY; 122 — заводной котик пинает мячик: команда ленты «пни» — байт 0x10 (второй ряд команд), действие окна ACT_INSERT_X, причина отказа «нет мячика», тринадцатая задачка «Гол программой» в маске Ev.TASKS; 123 — склянка воды: предметы FLASK и FLASK_WATER, флаг «склянка» в строке звёздочки Msg.MOBS; 124 — трюм котолёта: отсеки игроков в кадре ROCKET (ключ hd), действия HOLD_PUT и HOLD_TAKE команды InvOp.VOYAGE; 125 — обмен излишками между мирами: в хвосте почтовой площадки у каждого заказа излишек соседа мира u16 и сколько его u8; 126 — семечко помнит дерево: хвост памяти (ДНК слота) в кадрах INV и CHEST, флаг CHEST_DNA; 127 — ответ команды на языке клиента: причина в CMD_RESULT — u16 длина (до 2048 байт): хост шлёт ключ или Tr.pack, переводит клиент; 128 — огненное зелье Адского края: предмет FIRE_POTION, формы героя «саламандра» (3) и «саламандра в лаве без срока» (4) в байте формы; 129 — ледяное зелье Снега: предмет ICE_POTION, формы героя «пингвин» (5) и «пингвин под водой без срока» (6) в байте формы; 130 — горное зелье Гор: предмет MOUNTAIN_POTION, форма героя «крот» (7) в байте формы; 131 — грибное зелье Грибного леса: предмет MUSHROOM_POTION, форма героя «улитка» (8); байт формы — четыре бита (FORM_MASK 15); 132 — городское зелье Города котиков: предмет CITY_POTION, форма героя «мячик» (9); пинок друга по мячику — событие HIT без оглушения; 133 — розыгрыш склянкой зелья: шесть предметов склянок зелий краёв и их рецепты в конце списка, бит FORM_SHORT (16) в байте формы героя — срок от брызг короткий, байт цветов строки склянки в Msg.MOBS — что в ней; 134 — пекарня: предметы хлеба, яблочного пирога и кокосового печенья, хвост net_state печки — два байта (второй: что печка печёт и что сейчас в печи); 135 — сачок: предмет и рецепт сачка, птичий альбом в личном событии Ev.ALBUM (альбом 2 — птица края, пойманная сачком); 136 — молоко и блинчики: предметы молока и блинчиков, коровка-котик — новый вид в списке растений мира (Msg.FLORA), блинчики — пятая выпечка печки в хвосте её net_state; 137 — фонарик-светлячок: предмет и рецепт; 138 — Ёлочный лес: седьмой край в цепочке котолёта (биом forest в приветствии и TRAVEL), боровики — новый вид в списке растений мира (Msg.FLORA), могилка вида forest; 139 — Костяной край: восьмой край в цепочке котолёта (биом bones), тайл окаменелой кости и предмет кости в конце списков, могилка вида bones; 140 — скелет мурозавра: в мире Костяного края пещера со скелетом и позвонки к ней — клиент строит мир по сиду, как хост; событие хроники muro; 141 — доля простоя рабочего места: байт в хвосте net_state Workplace (NET_TAIL 8); 142 — датчик «ЯЩИК»: четвёртый режим датчика (dir 3) — луч идёт, когда ящик рядом полон; 143 — обсидиан: тайл и предмет в конце списков, корка у лавы Адского края; 144 — Горы: друзы кристаллов на вершинах — клиент строит мир по сиду, как хост; 145 — склад хозяйства: в Msg.FARM за книгой рыбок — сундуки u16, строки склада по 9 байт; 146 — задания жителей по краям: в Грибном лесу садовница просит споры на грибной сад — номер задания у клиента читается по той же таблице; 147 — призрак схемы для всей команды: Msg.GHOSTS (хост → все: призраки игроков) и GHOST_UP (клиент → хост: свой призрак, {} — убран); в 144 без подъёма номера влит и замочек сундука (#1302): бит NF_STASH (128) в байте записи сундука, InvOp.NEURON у сундука (Chest.ACT_STASH); 148 — двор у Большого дерева, этап Д3а: батут, лужа с рыбкой и яблоня у лагеря — клиент строит мир по сиду, как хост; лужа — последняя запись World.lakes, у неё свой предел рыбы; 149 — образец верстака и тележки из окна (SamplePanel): команда InvOp.NEURON у верстака и тележки — действие Workplace.ACT_SAMPLE + старшие биты номера вещи, аргумент — младшие; действие ACT_PET (0) — окно открыто, погладить работника; 150 — ручной червь шипит на копателя (ADR-024): девятый байт хвоста норы — флаги, бит 0 «шипит»; 151 — Пушок-сосед и колокольчик двора (этап Д3б): байт 51 пакета GLOBAL (был пустым) — первое задание мира Game.neighbour_state, разговор — InvOp.TALK с номером Village.NEIGHBOUR (200); 152 — носильщик у ящика заказа (ADR-007, этап 2): за рядами заказов в хвосте ящика — запись носильщика WorkCarrier.NET_CARRIER (6 Б: состояние, работник, куда идёт, счёт, доля ходки); 153 — нехватка мастера — тоже заказ (ADR-007, этап 3): в записи ряда ящика заказа старший бит байта числа (OrderBox.NET_AUTO) — строку дописал сам ящик, число — младшие семь бит; 154 — блестящие нитки ателье (ADR-010, А3б; #1340): поле shine в приветствии (необязательное, как light) и байт блестящих ниток в записи игрока списка ROSTER — после ниток света)
const GAME_PORT: int = 24642
## Соседей по созвездию в ответе на пробу (server_info.links) — не больше.
const INFO_LINKS_MAX: int = 12
const DISCOVERY_PORT: int = 24643
const TICK_HZ: int = 20              ## пакет состояния
const INPUT_HZ: int = 30             ## ввод клиента
const MACHINE_HZ: int = 4
const GLOBAL_HZ: int = 1
const INTERP_DELAY: float = 0.10     ## марионетки рисуются в прошлом, с
const EXTRAP_MAX: float = 0.15
const AOI_HALF: Vector2 = Vector2(720, 420)  ## зона интереса, px
const LINK_WARN: float = 0.5         ## «связь прерывается», с
const PEER_TIMEOUT_LIMIT: int = 32
const PEER_TIMEOUT_MIN_MS: int = 3000
const PEER_TIMEOUT_MAX_MS: int = 8000
const SOFT_BUDGET: int = 48 * 1024   ## Б/с на клиента
const DISCOVERY_PERIOD: float = 1.5
const DISCOVERY_EXPIRE: float = 4.0
const WORLD_HASH_PERIOD: float = 30.0
const AUTH_TIMEOUT: float = 3.0      ## рукопожатие, с
const JOIN_TIMEOUT_MS: int = 5000    ## клиент: хост не ответил
## Запас соединений ENet сверх мест: лишний игрок получает внятный отказ
## «мест нет», а не молчаливый обрыв транспорта.
const SPARE_CONNECTIONS: int = 2
## Отказанный пир отключается через столько мс — чтобы ответ с причиной успел уйти.
const REJECT_LINGER_MS: int = 500
## Сколько кадров в секунду хост принимает от одного игрока и с каким запасом (аудит 2026-12,
## § 11: команды клиента не были ограничены по частоте). Ввод идёт 30 раз в секунду, команды —
## единицы: по сетевым сценариям ввод до 64 за секунду и до 196 за кадр, команды до 8 в секунду.
## Ввод сверх 30 в секунду и сотни кадров разом — это то, что клиент прислал, пока хост стоял
## (сборка мира, большой снимок): всё накопленное приходит одним кадром. Запас покрывает
## заминку в 20 с; лишнее сверх запаса и частоты хост отбрасывает (_within_rate).
const RATE_INPUT: float = 90.0
const BURST_INPUT: float = 600.0
const RATE_CMD: float = 60.0
const BURST_CMD: float = 300.0
## О том, что игрок шлёт слишком часто, журнал говорит не чаще раза в столько мс.
const RATE_NOTE_MS: int = 10000
## Выделенный сервер (--server): у хоста нет своего героя — запись в списке игроков
## с этим видом клиенты не рисуют и не считают (мир живёт, играют только клиенты).
const SERVER_LOOK: int = 0xFFFF
const SERVER_NICK: String = "Сервер"   # i18n: нет — ник выделенного сервера: данные списка игроков, по нему его узнают
const NICK_MIN: int = 2
const NICK_MAX: int = 16
const DEFAULT_NICK: String = "Игрок"   # i18n: таблица — новому игроку ник даёт Profile.default_nick

# --- причины отказа (§ 4.1). Строка — и код (её сравнивают), и надпись: переводит её тот,
# кто показывает, — tr(reason) в меню (docs/adr/0013-localization.md).
const R_FULL: String = "мест нет"   # i18n: таблица
const R_CLOSED: String = "игра закрыта"   # i18n: таблица
const R_BAD_HELLO: String = "неверное рукопожатие"   # i18n: таблица
const R_NO_HOST: String = "хост не отвечает"   # i18n: таблица
const R_HOST_LEFT: String = "хост завершил игру"   # i18n: таблица
## Тот же профиль уже в игре (второй компьютер с копией папки игры или связь первого
## ещё не оборвалась). Два героя с одним uid писались бы в одну запись парковки.
const R_SAME_HERO: String = "этот котик уже в игре — подожди десять секунд или выйди на втором компьютере"   # i18n: таблица
## Вход закрыт владельцем сервера (BanList, ADR-014, § 3.9). Слова — для ребёнка: кто решил и
## что это не навсегда. За что — он знает сам, а другим игрокам этого не говорят.
const R_BANNED: String = "вход в этот мир для тебя пока закрыт — так решили взрослые, которые его держат"   # i18n: таблица
## «Проба» (ServerProbe, меню «Наши миры»): клиент не входит, а спрашивает, кто тут. В hello
## номер протокола PROBE_PROTO — такого у игры не бывает; хост отвечает отказом с этой
## причиной и сведениями о себе (welcome.info, server_info) и места не занимает. Старый
## сервер про пробу не знает и отвечает «версии разные» — по этому ответу видно, что он жив.
const PROBE_PROTO: int = 0
const R_PROBE: String = "проба"   # i18n: нет
## Версии разные. Причину хост шлёт русской строкой с числами, как и раньше: её должна понять
## и игра другой версии — разные версии как раз тут и встречаются. Переводит её получатель:
## reason_shown узнаёт шаблон и ставит те же числа в свой перевод (этап Л3б).
const R_VERSION_PROTO: String = "версии разные: протокол хоста {host}, у вас {mine}"   # i18n: таблица
const R_VERSION_BUILD: String = "версии разные: хост {host}, у вас {mine}"   # i18n: таблица

## Канал каждого типа сообщения (у EVENT — 0, личное событие — send_on(2, ...)).
const CHANNEL_OF: Dictionary = {
	NetCodec.Msg.ROSTER: 0, NetCodec.Msg.SNAPSHOT: 0, NetCodec.Msg.TILES: 0,
	NetCodec.Msg.FLUID: 0, NetCodec.Msg.MACHINE_ADD: 0, NetCodec.Msg.MACHINE_DEL: 0,
	NetCodec.Msg.MACHINES: 0, NetCodec.Msg.SPAWN: 0, NetCodec.Msg.DESPAWN: 0,
	NetCodec.Msg.GLOBAL: 0, NetCodec.Msg.EVENT: 0,
	NetCodec.Msg.MISSION: 0, NetCodec.Msg.VILLAGE: 0, NetCodec.Msg.FLORA: 0,
	NetCodec.Msg.ROCKET: 0, NetCodec.Msg.TRAVEL: 0, NetCodec.Msg.GRAVES: 0, NetCodec.Msg.CABLE: 0,
	NetCodec.Msg.CHRONICLE: 0,   # хроника мира — после мира, тем же каналом
	NetCodec.Msg.CARDS: 0,   # перфокарты этого мира — после мира, тем же каналом
	NetCodec.Msg.CARD_UP: 2,
	NetCodec.Msg.GHOSTS: 0,   # призраки схем команды — после мира, тем же каналом
	NetCodec.Msg.GHOST_UP: 2,
	NetCodec.Msg.SCHEMES: 0,   # тетрадь этого мира — после мира, тем же каналом   # могилки — после мира   # котолёт: склад и перелёт — после мира, тем же каналом   # ADR-004; задания Мурграда — тем же каналом: тем же каналом, что GLOBAL, — итог главы раньше состояния забега
	NetCodec.Msg.STATE: 1, NetCodec.Msg.OWN: 1, NetCodec.Msg.CAT: 1, NetCodec.Msg.BIRDS: 1, NetCodec.Msg.MOBS: 1,
	NetCodec.Msg.INV: 2, NetCodec.Msg.CMD: 2, NetCodec.Msg.CMD_RESULT: 2, NetCodec.Msg.SCHEME_UP: 2,
	NetCodec.Msg.BARRIER: 2, NetCodec.Msg.BARRIER_PASS: 2,
	NetCodec.Msg.CHAT: 2, NetCodec.Msg.FARM: 2,
	NetCodec.Msg.INPUT: 3,
}

var role: int = Role.OFFLINE
var session: Dictionary = {}
## Игроки сессии: peer_id → {slot, uid, nick, look, peer, chest, light, shine, tag}. Хост — peer 1,
## слот 0. У клиента — из сообщения ROSTER. chest — рисунок из ателье (Atelier.encode, "" — нет);
## light — нитки света на этом рисунке (маска Atelier.light_bit; игра рисунки не раздаёт — 0);
## shine — блестящие нитки на нём (маска Atelier.shine_bit; так же);
## tag — метка игрока (PlayerTag): по ней устройство узнаёт его и под новым ником. У хоста в
## записи ещё threads — какие нитки у игрока есть на самом деле (из его приветствия): по ним
## хост решает, вшита ли уже нитка, и клиентам их не шлёт.
var peers: Dictionary = {}
## Хост: папка, где лежит тайна меток игроков ("" — папка данных игры). Миру в созвездии
## main.gd ставит сюда его общую папку: метка игрока одна во всех его мирах.
var tag_folder: String = ""
var _tag_secret: String = ""
var _tag_path: String = ""
## Хост в созвездии: кому вход закрыт — метка → до какого времени (BanList). Список пишет
## владелец сервера (constellation.py ban), лежит он рядом с тайной меток; мир перечитывает
## его раз в BANS_POLL_MS. У игры из меню (tag_folder пуст) списка нет.
var bans: Dictionary = {}
const BANS_POLL_MS: int = 3000
## Игроку с запретом сначала говорят почему (peer_banned), отключают — через столько мс.
const KICK_LINGER_MS: int = 2500
var _bans_at: int = -BANS_POLL_MS
var _kicks: Dictionary = {}
## Свой профиль для рукопожатия: {uid, nick, look, chest}. Меню (MP-B) кладёт сюда Profile.
var local_profile: Dictionary = {"uid": 0, "nick": DEFAULT_NICK, "look": 0}
## Что клиент шлёт как proto (харнесс подменяет флагом --mp-proto, чтобы проверить отказ).
var hello_proto: int = PROTO
## false — хост больше не принимает игроков («игра закрыта»).
var accepting: bool = true
var max_players: int = Balance.MP_MAX_PLAYERS
## Режим чата игры, которую поднимет host() (ChatRules.Mode; docs/chat.md). Ставит тот,
## кто поднимает игру (main.gd, меню) — ChatRules.mode_for_host; пока не поставили —
## только готовые фразы. Клиент узнаёт режим из welcome (session["chat"]).
var chat_mode: int = ChatRules.Mode.PHRASES
## Раздаёт ли рисунки из ателье игра, которую поднимет host() (docs/adr/0010-atelier.md).
## Ставит тот, кто поднимает игру, — Atelier.host_allows. Клиент узнаёт из welcome
## (session["patterns"]).
var patterns: bool = true
## Причина последнего отказа или обрыва.
var last_error: String = ""
## Клиент: подключение + рукопожатие, мс (замер; −1 — не входил).
var join_ms: int = -1
## Байт полезной нагрузки отправлено по типам сообщений (замеры трафика).
var sent_bytes: Dictionary = {}

var _peer: ENetMultiplayerPeer = null
## Пир, чей уход сейчас отыгрывает _on_peer_disconnected (0 — никто): ENet выписывает его из
## своего списка только после сигнала, и рассылка «всем» из обработчиков ухода шла бы и ему.
var _leaving: int = 0
## Выделенный сервер (--server): хост — только мир, без своего героя-игрока.
var dedicated: bool = false
## Что хост добавляет к ответу на пробу (server_info): {day, st, title, biome}. Ставит тот,
## кто знает мир (main.gd — игра идёт, NetLobby — лобби): автозагрузка Net про мир не знает.
var info_provider: Callable = Callable()
## Сервер без окна: звук и эффекты в мире здесь некому показывать — их получают клиенты
## событием, а у себя хост их не играет и не рисует (ставит main._hide_for_server).
var no_view: bool = false
## Клиент перелетает на сервер другого биома (вселенная): конец сессии — не выход в меню.
var hopping: bool = false
## Просить роутер открыть порт (UPnP): хост из меню и --server (кроме --no-upnp).
var upnp_wanted: bool = false
## Адрес для друзей из интернета ("" — не узнали) и что про него сказать.
var public_address: String = ""
var public_note: String = ""
var _opener: PortOpener = null
var _handlers: Dictionary = {}       ## Msg → Callable(sender: int, payload: PackedByteArray)
var _accepted: Dictionary = {}       ## хост: принятые, но ещё не вошедшие пиры (держат слот)
var _rejected: Dictionary = {}       ## хост: peer_id → мс отказа (отключим после REJECT_LINGER_MS)
var _join_t0: int = 0
var _welcome: Dictionary = {}
var _signals_wired: bool = false


func _ready() -> void:
	# Без сети автозагрузка ничего не делает: ни случайных чисел, ни кадровой работы.
	set_process(false)
	# Ник до меню — на языке игрока, как у нового профиля («Player»): меню кладёт сюда свой
	# профиль, а игра, начатая мимо меню (съёмочные инструменты), подписывает схему этим ником.
	if String(local_profile.get("nick", "")) == DEFAULT_NICK:
		local_profile["nick"] = Profile.default_nick()


# ------------------------------------------------------------------ РОЛИ

## Считает ли этот процесс мир (одиночная и хост) — или только показывает (клиент).
func is_authority() -> bool:
	return role != Role.CLIENT


func is_online() -> bool:
	return role != Role.OFFLINE


func is_host() -> bool:
	return role == Role.HOST


func is_client() -> bool:
	return role == Role.CLIENT


## Свой id пира (1 у хоста и в одиночной).
func my_id() -> int:
	return multiplayer.get_unique_id() if is_online() else 1


## Версия сборки: application/config/version (пишет релиз, #80) или "dev".
static func build_id() -> String:
	var v: String = String(ProjectSettings.get_setting("application/config/version", "")).strip_edges()
	return v if v != "" else "dev"


# ------------------------------------------------------------------ ХОСТ

## Поднять сервер. bind_ip "*" — все интерфейсы (LAN), "127.0.0.1" — только петля
## (тесты: окна брандмауэра Windows нет).
func host(port: int, bind_ip: String, p_seed: int, session_name: String,
		p_max_players: int = Balance.MP_MAX_PLAYERS) -> int:
	if is_online():
		leave()
	# Запись выделенного сервера в списке занимает слот 0 отдельно от игроков.
	var extra: int = 1 if dedicated else 0
	var limit: int = Balance.MP_DEDICATED_MAX_PLAYERS if dedicated else Balance.MP_MAX_PLAYERS
	max_players = clampi(p_max_players, 1 - extra, limit) + extra
	var p: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	p.set_bind_ip(bind_ip)
	var err: int = p.create_server(port, max_players - 1 + SPARE_CONNECTIONS)
	if err != OK:
		last_error = tr("порт %d занят или недоступен (%s)") % [port, error_string(err)]
		return err
	_peer = p
	_wire()
	multiplayer.multiplayer_peer = p
	role = Role.HOST
	accepting = true
	bans = {}
	_kicks.clear()
	_bans_at = -BANS_POLL_MS
	_ensure_uid()
	var nick: String = String(local_profile.get("nick", DEFAULT_NICK))
	session = {"mode": "host", "seed": p_seed, "slot": 0, "session_name": session_name,
			"port": port, "nick": nick, "chat": chat_mode, "patterns": patterns}
	peers.clear()
	peers[1] = {"peer": 1, "slot": 0, "uid": int(local_profile.get("uid", 0)), "nick": nick,
			"look": int(local_profile.get("look", 0)) & 0xFFFF, "chest": shared_chest(local_profile),
			"light": shared_light(local_profile), "shine": shared_shine(local_profile),
			"threads": Atelier.light_clean(int(local_profile.get("light", 0)))}
	if dedicated:
		peers[1]["nick"] = SERVER_NICK
		peers[1]["look"] = SERVER_LOOK
		peers[1]["chest"] = ""
		peers[1]["light"] = 0
		peers[1]["shine"] = 0
		peers[1]["threads"] = 0
		session["nick"] = SERVER_NICK
	set_process(true)
	session_started.emit()
	if upnp_wanted:
		_open_public(port)
	return OK


## Игра через интернет: попросить роутер открыть порт и узнать внешний адрес.
func _open_public(port: int) -> void:
	public_address = ""
	public_note = tr("Открываем порт %d на роутере…") % port
	_opener = PortOpener.new()
	_opener.name = "PortOpener"
	add_child(_opener)
	_opener.finished.connect(func(ok: bool, ip: String, note: String) -> void:
		public_address = ("%s:%d" % [ip, port]) if ok and ip != "" and not PortOpener.is_private_or_cgnat(ip) else ""
		if note != "":
			public_note = tr("Через интернет: ") + note   # note — уже на языке игрока (PortOpener._done)
		elif public_address != "":
			public_note = tr("Друзья из интернета: «По IP» → %s") % public_address
		else:
			public_note = tr("Через интернет: внешний адрес не узнали — см. docs/server.md")
		print("СЕТЬ: " + public_note)
		public_address_changed.emit())
	public_address_changed.emit()
	_opener.open(port)


# ------------------------------------------------------------------ КЛИЕНТ

## Подключиться. Итог — сигнал session_started или connection_failed(причина).
func join(ip: String, port: int) -> int:
	if is_online():
		leave()
	var p: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var err: int = p.create_client(ip, port)
	if err != OK:
		last_error = tr("не удалось подключиться к %s:%d (%s)") % [ip, port, error_string(err)]
		return err
	_peer = p
	_wire()
	multiplayer.multiplayer_peer = p
	var server: ENetPacketPeer = p.get_peer(1)
	if server != null:
		server.set_timeout(PEER_TIMEOUT_LIMIT, PEER_TIMEOUT_MIN_MS, PEER_TIMEOUT_MAX_MS)
	role = Role.CLIENT
	_ensure_uid()
	session = {}
	peers.clear()
	_welcome = {}
	last_error = ""
	join_ms = -1
	_join_t0 = Time.get_ticks_msec()
	session["host_ip"] = ip
	session["port"] = port
	set_process(true)
	return OK


## Раздаются ли рисунки из ателье в этой игре. Вне сети — да: свой рисунок видишь сам.
func patterns_on() -> bool:
	return not is_online() or bool(session.get("patterns", true))


## Рисунок игрока для списка игроков (хост): запись из его профиля или приветствия,
## вычищенная Atelier.clean; игра рисунки не раздаёт — пусто.
func shared_chest(from: Dictionary) -> String:
	return Atelier.clean(String(from.get("chest", ""))) if bool(session.get("patterns", true)) else ""


## Нитки света игрока для списка игроков (хост): маска из его профиля или приветствия; игра
## рисунки не раздаёт — светиться нечему, ноль.
func shared_light(from: Dictionary) -> int:
	return Atelier.light_clean(int(from.get("light", 0))) if bool(session.get("patterns", true)) else 0


## Блестящие нитки игрока для списка игроков (хост): маска из его профиля или приветствия; игра
## рисунки не раздаёт — блестеть нечему, ноль.
func shared_shine(from: Dictionary) -> int:
	return Atelier.shine_clean(int(from.get("shine", 0))) if bool(session.get("patterns", true)) else 0


## Хост: игрок peer вшил нитку света kind (Player._thread_press). Запись в списке игроков и
## рассылка: остальные видят свечение на его нашивке сразу, без перезахода.
func grant_light(peer: int, kind: int) -> void:
	var bit: int = Atelier.light_bit(kind)
	if not is_host() or not peers.has(peer) or bit == 0:
		return
	peers[peer]["threads"] = int(peers[peer].get("threads", 0)) | bit
	if bool(session.get("patterns", true)):
		peers[peer]["light"] = int(peers[peer].get("light", 0)) | bit
	_broadcast_roster()
	roster_changed.emit()


## Закончить сессию (хост закрывает сервер, клиент отключается).
func leave(reason: String = "") -> void:
	if _opener != null and is_instance_valid(_opener):
		_opener.close()
		_opener.queue_free()
	_opener = null
	public_address = ""
	public_note = ""
	if _peer != null:
		_peer.close()
	_peer = null
	var was_online: bool = is_online() and session.has("mode")
	var api: SceneMultiplayer = multiplayer as SceneMultiplayer
	if api != null:
		api.auth_callback = Callable()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	role = Role.OFFLINE
	session = {}
	peers.clear()
	_accepted.clear()
	_rejected.clear()
	set_process(false)
	if reason != "":
		last_error = reason
	if was_online:
		session_ended.emit(reason)


func _ensure_uid() -> void:
	if int(local_profile.get("uid", 0)) != 0:
		return
	# uid — единственный ключ к герою на чужом сервере (парковка, рюкзак, сундуки): берём
	# случайные байты системы, а не генератор от времени запуска. Глобальный randi() не
	# трогаем — от него зависит сид одиночной игры. 62 бита, нечётный, больше нуля.
	var bytes: PackedByteArray = Crypto.new().generate_random_bytes(8)
	local_profile["uid"] = (bytes.decode_s64(0) & 0x3FFFFFFFFFFFFFFF) | 1


# ------------------------------------------------------------------ РУКОПОЖАТИЕ

## Решение хоста по hello (чистая функция — её таблицу проверяет net_test).
## host_state: {proto, build, open, free_slot (−1 — нет), nicks: Array, uids: Array;
## bans, secret, now — список запретов BanList, тайна меток и время: без них запретов нет}.
## Итог: {ok, reason, nick, slot}. Порядок проверок: формат, закрыта, протокол,
## сборка, запрет владельца, тот же герой, места, ник.
static func check_hello(hello: Dictionary, host_state: Dictionary) -> Dictionary:
	var res: Dictionary = {"ok": false, "reason": "", "nick": "", "slot": -1}
	if hello.is_empty():
		res["reason"] = R_BAD_HELLO
		return res
	if not bool(host_state.get("open", true)):
		res["reason"] = R_CLOSED
		return res
	var hp: int = int(host_state.get("proto", PROTO))
	if int(hello["proto"]) != hp:
		res["reason"] = R_VERSION_PROTO.format({"host": hp, "mine": int(hello["proto"])})
		return res
	var hb: String = String(host_state.get("build", "dev"))
	if String(hello["build"]) != hb:
		res["reason"] = R_VERSION_BUILD.format({"host": hb, "mine": String(hello["build"])})
		return res
	var closed: Dictionary = host_state.get("bans", {})
	if not closed.is_empty() and BanList.banned(closed, PlayerTag.of(String(host_state.get("secret", "")),
			int(hello["uid"])), float(host_state.get("now", 0.0))):
		res["reason"] = R_BANNED
		return res
	if int(hello["uid"]) != 0 and (host_state.get("uids", []) as Array).has(int(hello["uid"])):
		res["reason"] = R_SAME_HERO
		return res
	var slot: int = int(host_state.get("free_slot", -1))
	if slot < 0:
		res["reason"] = R_FULL
		return res
	var nick: String = String(hello["nick"]).strip_edges()
	var nerr: String = nick_problem(nick)
	if nerr != "":
		# До ника доходит только та же версия игры (протокол и сборка уже сверены): причину
		# можно слать упакованной — переведёт получатель (Tr.pack, этап Л3б).
		res["reason"] = Tr.pack("недопустимый ник: %s", [nerr])
		return res
	res["ok"] = true
	res["slot"] = slot
	res["nick"] = unique_nick(nick, host_state.get("nicks", []))
	return res


## Ошибка ника словами на языке игрока или "" (§ 4.6): после strip_edges 2–16 символов; буквы
## A–Z a–z А–Я а–я Ё ё и латиница с надстрочными знаками (ChatFilter.LAT_FOLD: «Íñigo», «Şule»,
## «João»), цифры, пробел, _ - .; первый и последний — буква или цифра; без двух пробелов подряд.
static func nick_error(nick: String) -> String:
	var problem: String = nick_problem(nick)
	return Tr.shown(problem) if problem != "" else ""


## Та же ошибка упакованной (Tr.pack) или "": её хост шлёт клиенту, а переводит получатель.
static func nick_problem(nick: String) -> String:
	var n: String = nick.strip_edges()
	if n.length() < NICK_MIN:
		return Tr.pack("короче %d символов", [NICK_MIN])
	if n.length() > NICK_MAX:
		return Tr.pack("длиннее %d символов", [NICK_MAX])
	if n.contains("  "):
		return Tr.pack("два пробела подряд")
	for i in n.length():
		var c: String = n[i]
		if not (_nick_alnum(c) or c == " " or c == "_" or c == "-" or c == "."):
			return Tr.pack("недопустимый символ «%s»", [c])
	if not _nick_alnum(n[0]) or not _nick_alnum(n[n.length() - 1]):
		return Tr.pack("начинаться и кончаться должен буквой или цифрой")
	# Ник видят все игроки: грубое слово, телефон или «тг» в нём не пройдут (ChatFilter).
	if not ChatFilter.name_ok(n):
		return Tr.pack("такое имя не подойдёт — придумай другое")
	return ""


## Причина отказа или конца сессии на языке игрока (меню, список игр): коды R_*, упакованные
## причины (Tr.pack) и строки хоста «версии разные…» — по шаблону, с теми же числами.
static func reason_shown(reason: String) -> String:
	for i in _VERSION_RE.size():
		var m: RegExMatch = (_VERSION_RE[i] as RegEx).search(reason)
		if m != null:
			return Tr.f([R_VERSION_PROTO, R_VERSION_BUILD][i], {"host": m.get_string(1), "mine": m.get_string(2)})
	return Tr.shown(reason)


## Строки хоста R_VERSION_PROTO и R_VERSION_BUILD — по порядку (их же разбирает
## MainMenu.version_hint: кому обновляться).
static var _VERSION_RE: Array = [
	RegEx.create_from_string("^версии разные: протокол хоста (-?[0-9]+), у вас (-?[0-9]+)$"),   # i18n: нет — разбирает строку хоста
	RegEx.create_from_string("^версии разные: хост (\\S+), у вас (\\S+)$"),   # i18n: нет — разбирает строку хоста
]


## Чужое название (игры, игрока), как его можно показать: без грубых слов и телефонов.
## Своё название хост хранит как есть — по нему называется файл сохранения.
static func shown_name(raw: String) -> String:
	return String(ChatFilter.clean(raw, 48)["text"])


static func _nick_alnum(c: String) -> bool:
	var u: int = c.unicode_at(0)
	# Буква с надстрочным знаком — только та, что фильтр читает простой латиницей (ADR-013, Л3).
	return (u >= 0x30 and u <= 0x39) or (u >= 0x41 and u <= 0x5A) or (u >= 0x61 and u <= 0x7A) \
			or (u >= 0x410 and u <= 0x44F) or u == 0x401 or u == 0x451 or ChatFilter.LAT_FOLD.has(u)


## Повтор ника в сессии: «Аня» → «Аня 2», «Аня 3»… (сравнение без регистра; длина ≤ NICK_MAX).
static func unique_nick(nick: String, taken: Array) -> String:
	var low: Array = []
	for t in taken:
		low.append(String(t).to_lower())
	if not low.has(nick.to_lower()):
		return nick
	for k in range(2, 100):
		var suffix: String = " %d" % k
		var cand: String = nick.substr(0, NICK_MAX - suffix.length()).strip_edges() + suffix
		if not low.has(cand.to_lower()):
			return cand
	return nick


func _host_state() -> Dictionary:
	var used: Dictionary = {}
	var nicks: Array = []
	var uids: Array = []
	for id in peers:
		used[int(peers[id]["slot"])] = true
		nicks.append(String(peers[id]["nick"]))
		uids.append(int(peers[id].get("uid", 0)))
	for id in _accepted:
		used[int(_accepted[id]["slot"])] = true
		nicks.append(String(_accepted[id]["nick"]))
		uids.append(int(_accepted[id].get("uid", 0)))
	var free: int = -1
	for s in max_players:
		if not used.has(s):
			free = s
			break
	var state: Dictionary = {"proto": PROTO, "build": build_id(), "open": accepting, "free_slot": free,
			"nicks": nicks, "uids": uids}
	if not bans.is_empty():
		state["bans"] = bans
		state["secret"] = tag_secret()
		state["now"] = Time.get_unix_time_from_system()
	return state


## Что хост говорит о себе пробе: версия, название игры, игроков и мест, идёт ли игра и
## что добавит info_provider (смена, название и биом мира). Игроки выделенного сервера —
## без записи самого сервера.
func server_info() -> Dictionary:
	var extra: int = 1 if dedicated else 0
	var out: Dictionary = {"v": 1, "proto": PROTO, "build": build_id(),
			"name": shown_name(String(session.get("session_name", ""))),
			"n": maxi(0, peers.size() - extra), "max": maxi(1, max_players - extra),
			"open": accepting, "day": 0, "st": "lobby", "title": "",
			"biome": String(session.get("biome", "meadow"))}
	if info_provider.is_valid():
		var more = info_provider.call()
		if more is Dictionary:
			for k in ["day", "st", "title", "biome"]:
				if more.has(k):
					out[k] = more[k]
			# Соседи по созвездию (Links.public_list): меню «Наши миры» покажет и их.
			if more.get("links") is Array:
				out["links"] = (more["links"] as Array).slice(0, INFO_LINKS_MAX)
	return out


func _on_auth(id: int, data: PackedByteArray) -> void:
	var api: SceneMultiplayer = multiplayer as SceneMultiplayer
	if is_host():
		if _accepted.has(id) or _rejected.has(id):
			return
		var hello: Dictionary = NetCodec.decode_hello(data)
		if not hello.is_empty() and int(hello["proto"]) == PROBE_PROTO:
			# Проба: не игрок. Ответ — отказ со сведениями о сервере; места и слота не занимает.
			api.send_auth(id, NetCodec.encode_welcome({"ok": false, "reason": R_PROBE,
					"session_name": shown_name(String(session.get("session_name", ""))),
					"biome": String(session.get("biome", "meadow")), "slot": -1,
					"info": JSON.stringify(server_info())}))
			_rejected[id] = Time.get_ticks_msec()
			return
		var res: Dictionary = check_hello(hello, _host_state())
		var welcome: Dictionary = {"ok": res["ok"], "reason": res["reason"],
				"seed": int(session.get("seed", 0)) if res["ok"] else 0,
				"slot": int(res["slot"]), "session_name": shown_name(String(session.get("session_name", ""))),
				"nick": String(res["nick"]), "mission": String(session.get("mission", "")),
				"biome": String(session.get("biome", "meadow")),
				"pack": String(session.get("pack", "")) if res["ok"] else "",
				"chat": int(session.get("chat", ChatRules.Mode.OFF)),
				"patterns": 1 if bool(session.get("patterns", true)) else 0}
		api.send_auth(id, NetCodec.encode_welcome(welcome))
		if bool(res["ok"]):
			_accepted[id] = {"peer": id, "slot": int(res["slot"]), "uid": int(hello["uid"]),
					"nick": String(res["nick"]), "look": int(hello["look"]) & 0xFFFF,
					"build": String(hello["build"]), "skills": int(hello["skills"]) & 0xFFFF,
					"chest": shared_chest(hello), "light": shared_light(hello), "shine": shared_shine(hello),
					"threads": Atelier.light_clean(int(hello["light"]))}
			api.complete_auth(id)
		else:
			_rejected[id] = Time.get_ticks_msec()
		return
	# Клиент: ответ хоста.
	if id != 1 or not _welcome.is_empty():
		return
	var w: Dictionary = NetCodec.decode_welcome(data)
	if w.is_empty():
		_fail(R_BAD_HELLO)
		return
	_welcome = w
	if not bool(w["ok"]):
		_fail(String(w["reason"]))
		return
	session["mode"] = "client"
	session["seed"] = int(w["seed"])
	session["slot"] = int(w["slot"])
	session["session_name"] = shown_name(String(w["session_name"]))
	session["nick"] = String(w["nick"])
	session["chat"] = clampi(int(w["chat"]), ChatRules.Mode.OFF, ChatRules.Mode.TEXT)
	session["patterns"] = int(w["patterns"]) != 0
	if String(w["mission"]) != "":   # ADR-004: глава кампании хоста
		session["mission"] = String(w["mission"])
	session["biome"] = String(w["biome"])   # котолёт: мир хоста может быть другим биомом
	session["pack"] = String(w["pack"])     # свой мир сервера (WorldPack.wire)
	api.complete_auth(1)


func _on_peer_authenticating(id: int) -> void:
	var api: SceneMultiplayer = multiplayer as SceneMultiplayer
	if is_host():
		var pp: ENetPacketPeer = _peer.get_peer(id) if _peer != null else null
		if pp != null:
			pp.set_timeout(PEER_TIMEOUT_LIMIT, PEER_TIMEOUT_MIN_MS, PEER_TIMEOUT_MAX_MS)
			_no_throttle(pp)   # MP-D (#89)
		return
	if id == 1:
		var hello: Dictionary = {"proto": hello_proto, "build": build_id(),
				"uid": int(local_profile.get("uid", 0)),
				"nick": String(local_profile.get("nick", DEFAULT_NICK)),
				"look": int(local_profile.get("look", 0)) & 0xFFFF,
				"skills": int(local_profile.get("skills", 0)) & 0xFFFF,
				"chest": Atelier.clean(String(local_profile.get("chest", ""))),
				"light": Atelier.light_clean(int(local_profile.get("light", 0))),
				"shine": Atelier.shine_clean(int(local_profile.get("shine", 0)))}
		api.send_auth(1, NetCodec.encode_hello(hello))


func _on_auth_failed(id: int) -> void:
	if is_host():
		_accepted.erase(id)
		_rejected.erase(id)
	elif id == 1 and last_error == "":
		_fail(R_NO_HOST)


func _on_peer_connected(id: int) -> void:
	if not is_host():
		return
	var info: Dictionary = _accepted.get(id, {})
	_accepted.erase(id)
	if info.is_empty():
		return
	peers[id] = info
	_broadcast_roster()
	peer_joined.emit(id, info)
	roster_changed.emit()


func _on_peer_disconnected(id: int) -> void:
	_accepted.erase(id)
	_rejected.erase(id)
	if not is_host() or not peers.has(id):
		return
	var info: Dictionary = peers[id]
	peers.erase(id)
	# Рассылки отсюда (список игроков, снятый герой, строка товарищам) — без ушедшего: см.
	# _live_peers.
	_leaving = id
	_broadcast_roster()
	peer_left.emit(id, info)
	roster_changed.emit()
	_leaving = 0


func _on_connected_to_server() -> void:
	join_ms = Time.get_ticks_msec() - _join_t0
	if _peer != null and _peer.get_peer(1) != null:
		_no_throttle(_peer.get_peer(1))   # MP-D (#89)
	session_started.emit()


func _on_connection_failed() -> void:
	_fail(R_NO_HOST)


func _on_server_disconnected() -> void:
	leave(R_HOST_LEFT)


func _fail(reason: String) -> void:
	var was_joined: bool = join_ms >= 0
	last_error = reason
	if _peer != null:
		_peer.close()
	_peer = null
	var api: SceneMultiplayer = multiplayer as SceneMultiplayer
	if api != null:
		api.auth_callback = Callable()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	role = Role.OFFLINE
	session = {}
	peers.clear()
	set_process(false)
	if was_joined:
		session_ended.emit(reason)
	else:
		connection_failed.emit(reason)


func _wire() -> void:
	var api: SceneMultiplayer = multiplayer as SceneMultiplayer
	api.auth_callback = _on_auth
	api.auth_timeout = AUTH_TIMEOUT
	api.server_relay = false        # клиенты друг другу не шлют: всё через хост
	if _signals_wired:
		return
	_signals_wired = true
	api.peer_authenticating.connect(_on_peer_authenticating)
	api.peer_authentication_failed.connect(_on_auth_failed)
	api.peer_connected.connect(_on_peer_connected)
	api.peer_disconnected.connect(_on_peer_disconnected)
	api.connected_to_server.connect(_on_connected_to_server)
	api.connection_failed.connect(_on_connection_failed)
	api.server_disconnected.connect(_on_server_disconnected)


func _process(_delta: float) -> void:
	var now: int = Time.get_ticks_msec()
	if is_host():
		_watch_bans(now)
	if is_host() and not _rejected.is_empty():
		for id in _rejected.keys():
			if now - int(_rejected[id]) >= REJECT_LINGER_MS:
				_rejected.erase(id)
				if _peer != null:
					_peer.disconnect_peer(id)
	elif is_client() and join_ms < 0 and now - _join_t0 > JOIN_TIMEOUT_MS:
		_fail(R_NO_HOST)


## Хост в созвездии: перечитать список запретов и отключить тех, кому вход закрыт. Решение —
## владельца сервера (constellation.py ban): сама игра никого не выгоняет. Игроку сначала
## сказано почему (сигнал peer_banned), через KICK_LINGER_MS он отключён; войти снова ему не
## даст check_hello.
func _watch_bans(now: int) -> void:
	if tag_folder != "" and now - _bans_at >= BANS_POLL_MS:
		_bans_at = now
		var unix: float = Time.get_unix_time_from_system()
		bans = BanList.load(tag_folder + BanList.FILE, unix)
		for id in peers:
			if int(id) == 1 or _kicks.has(id) or bans.is_empty():
				continue
			var tag: String = PlayerTag.of(tag_secret(), int(peers[id].get("uid", 0)))
			if BanList.banned(bans, tag, unix):
				_kicks[id] = now + KICK_LINGER_MS
				print("МОДЕРАЦИЯ: вход закрыт владельцем сервера — игрок %s (метка %s) отключён" % [
						String(peers[id].get("nick", "?")), tag])
				peer_banned.emit(int(id))
	for id in _kicks.keys():
		if now >= int(_kicks[id]):
			_kicks.erase(id)
			if _peer != null and peers.has(id):
				_peer.disconnect_peer(id)


# ------------------------------------------------------------------ СПИСОК ИГРОКОВ

func roster() -> Array:
	var list: Array = []
	for id in peers:
		list.append(peers[id])
	list.sort_custom(func(a, b): return int(a["slot"]) < int(b["slot"]))
	return list


## Каждому, кто на связи: соседи, которые сами в этот момент отключаются, пропускаются
## (ENet не шлёт в закрывающийся канал).
func _broadcast_roster() -> void:
	if _peer == null:
		return
	_tag_peers()
	var list: Array = roster()
	for id in peers:
		if int(id) == 1:
			continue
		var pp: ENetPacketPeer = _peer.get_peer(int(id))
		if pp != null and pp.get_state() == ENetPacketPeer.STATE_CONNECTED:
			send(NetCodec.Msg.ROSTER, NetCodec.encode_roster(roster_for(list, int(id))), int(id))


## Тайна сервера для меток игроков (PlayerTag). У мира в созвездии она лежит в его общей
## папке — метка игрока одна во всех его мирах; иначе — в папке данных игры (в тестовом
## прогоне — в своём файле). Читается при первом списке игроков: созвездие к этому времени
## уже настроено.
func tag_secret() -> String:
	var path: String = (tag_folder if tag_folder != "" else "user://") + PlayerTag.SECRET_FILE
	if tag_folder == "" and TestEnv.active():
		path = TestEnv.file(path)
	if path != _tag_path:
		_tag_path = path
		_tag_secret = PlayerTag.load_secret(path)
	return _tag_secret


## Хост: дать метки игрокам, у которых её ещё нет.
func _tag_peers() -> void:
	if not is_host():
		return
	for id in peers:
		if not peers[id].has("tag"):
			peers[id]["tag"] = PlayerTag.of(tag_secret(), int(peers[id].get("uid", 0)))


## Список игроков для клиента peer: чужие uid обнулены. uid — ключ к герою на сервере
## (парковка, рюкзак); раньше список раздавал его всем, и любой игрок мог войти чужим
## героем. Клиенту чужой uid не нужен: всё, что его касается, решает хост.
static func roster_for(list: Array, peer: int) -> Array:
	var out: Array = []
	for e in list:
		if int(e.get("peer", 0)) == peer:
			out.append(e)
		else:
			var masked: Dictionary = (e as Dictionary).duplicate()
			masked["uid"] = 0
			out.append(masked)
	return out


func _on_roster(sender: int, payload: PackedByteArray) -> void:
	if sender != 1:
		return
	var list = NetCodec.decode_roster(payload)
	if list == null:
		return
	var old: Dictionary = peers
	peers = {}
	for e in list:
		e["nick"] = shown_name(String(e.get("nick", "")))   # хост проверил, но хост бывает и чужой
		peers[int(e["peer"])] = e
	for id in peers:
		if not old.has(id):
			peer_joined.emit(id, peers[id])
	for id in old:
		if not peers.has(id):
			peer_left.emit(id, old[id])
	roster_changed.emit()


# ------------------------------------------------------------------ СООБЩЕНИЯ

## Обработчик сообщения: fn(sender: int, payload: PackedByteArray). Один на тип.
func on(msg: int, fn: Callable) -> void:
	_handlers[msg] = fn


## Отправить кадр по каналу его типа. peer 0 — всем (хост) / хосту (клиент).
func send(msg: int, payload: PackedByteArray, peer: int = 0) -> void:
	send_on(int(CHANNEL_OF.get(msg, 2)), msg, payload, peer)


## Отправить кадр по явному каналу 0–3 (например, личное событие — по каналу 2).
func send_on(channel: int, msg: int, payload: PackedByteArray, peer: int = 0) -> void:
	if not is_online() or _peer == null:
		return
	if is_client():
		peer = 1
		if channel < 2:
			return           # каналы 0–1 — только от хоста
	var data: PackedByteArray = NetCodec.frame(msg, payload)
	sent_bytes[msg] = int(sent_bytes.get(msg, 0)) + data.size()
	if peer == 0 and _leaving != 0 and is_host():
		# Уход отыгрывается: «всем» — поштучно тем, кто на связи (_live_peers).
		for target in _live_peers():
			_rx_send(channel, target, data)
		return
	_rx_send(channel, peer, data)


func _rx_send(channel: int, peer: int, data: PackedByteArray) -> void:
	match channel:
		0:
			if peer == 0:
				_rx0.rpc(data)
			else:
				_rx0.rpc_id(peer, data)
		1:
			if peer == 0:
				_rx1.rpc(data)
			else:
				_rx1.rpc_id(peer, data)
		2:
			if peer == 0:
				_rx2.rpc(data)
			else:
				_rx2.rpc_id(peer, data)
		_:
			if peer == 0:
				_rx3.rpc(data)
			else:
				_rx3.rpc_id(peer, data)


## Кто на связи из вошедших. Рассылка «всем» идёт через ENet каждому пиру его списка, а
## ушедшего он выписывает только после сигнала ухода. Когда выходят многие сразу, выход всех
## принят за один опрос сети, и каналов нет уже у каждого из них: рассылка из обработчиков
## ухода сыпала в журнал «Unable to send packet on channel 0, max channels: 0» со стеком на
## каждого (аудит 2026-12, § 11). Поэтому, пока уход отыгрывается, send_on шлёт «всем»
## поштучно — этим. В остальное время ушедших в списке ENet нет: их сигналы идут в том же опросе.
func _live_peers() -> Array[int]:
	var live: Array[int] = []
	if _peer == null:
		return live
	for id in multiplayer.get_peers():
		var p: ENetPacketPeer = _peer.get_peer(id)
		if p != null and p.get_state() == ENetPacketPeer.STATE_CONNECTED:
			live.append(id)
	return live


@rpc("authority", "call_remote", "reliable", 0)
func _rx0(data: PackedByteArray) -> void:
	_dispatch(data)


@rpc("authority", "call_remote", "unreliable_ordered", 1)
func _rx1(data: PackedByteArray) -> void:
	_dispatch(data)


@rpc("any_peer", "call_remote", "reliable", 2)
func _rx2(data: PackedByteArray) -> void:
	_dispatch(data)


@rpc("any_peer", "call_remote", "unreliable_ordered", 3)
func _rx3(data: PackedByteArray) -> void:
	if is_host():            # ввод — только хосту
		_dispatch(data)


func _dispatch(data: PackedByteArray) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	# Клиент слушает только хост; хост — только вошедших игроков.
	if is_client() and sender != 1:
		return
	if is_host() and not peers.has(sender):
		return
	var msg: int = NetCodec.frame_type(data)
	if is_host() and not _within_rate(sender, msg):
		return
	if msg == NetCodec.Msg.ROSTER:
		_on_roster(sender, NetCodec.frame_payload(data))
		return
	var fn: Callable = _handlers.get(msg, Callable())
	if fn.is_valid():
		fn.call(sender, NetCodec.frame_payload(data))


## Частота кадров от игроков (хост): peer -> {in, cmd — запас кадров ввода и команд, t — когда
## запас пересчитан, мкс; drop — отброшено с последней строки журнала, said — когда она была, мс}.
var _rate: Dictionary = {}


## Принять ли кадр типа msg от игрока sender: у ввода и у команд — свой запас (RATE_*, BURST_*).
## Отброшенное считается, и раз в RATE_NOTE_MS журнал сервера говорит, кто и сколько прислал.
func _within_rate(sender: int, msg: int) -> bool:
	var now: int = Time.get_ticks_usec()
	var b: Dictionary = _rate.get(sender, {})
	if b.is_empty():
		# Записи ушедших игроков: новый игрок — повод их убрать.
		for id in _rate.keys():
			if not peers.has(id):
				_rate.erase(id)
		b = rate_bucket(now)
		_rate[sender] = b
	if rate_take(b, msg == NetCodec.Msg.INPUT, now):
		return true
	b["drop"] = int(b["drop"]) + 1
	var now_ms: int = now / 1000
	if now_ms - int(b["said"]) >= RATE_NOTE_MS:
		var who: String = "%s (пир %d)" % [String(peers.get(sender, {}).get("nick", "?")), sender]   # i18n: нет — журнал сервера
		if int(b["said"]) < 0:
			print("СЕТЬ: %s шлёт слишком часто — лишние кадры отбрасываются" % who)
		else:
			print("СЕТЬ: %s шлёт слишком часто — отброшено кадров за %d с: %d" % [who,
					(now_ms - int(b["said"])) / 1000, int(b["drop"])])
		b["said"] = now_ms
		b["drop"] = 0
	return false


## Полный запас нового игрока на момент now (мкс).
static func rate_bucket(now: int) -> Dictionary:
	return {"in": BURST_INPUT, "cmd": BURST_CMD, "t": now, "drop": 0, "said": -RATE_NOTE_MS}


## Взять из запаса b один кадр ввода (input) или команды на момент now (мкс): запас сначала
## пополняется за прошедшее время по своей частоте, не выше своего потолка. false — запас пуст.
static func rate_take(b: Dictionary, input: bool, now: int) -> bool:
	var dt: float = maxf(0.0, float(now - int(b["t"])) / 1000000.0)
	b["t"] = now
	b["in"] = minf(BURST_INPUT, float(b["in"]) + dt * RATE_INPUT)
	b["cmd"] = minf(BURST_CMD, float(b["cmd"]) + dt * RATE_CMD)
	var lane: String = "in" if input else "cmd"
	if float(b[lane]) < 1.0:
		return false
	b[lane] = float(b[lane]) - 1.0
	return true


# ------------------------------------------------------------------ МАРИОНЕТКИ

## Марионетка в момент rt по буферу строк b = [{t, pos, vel, row}] (не пустому): между
## строками — интерполяция, за последней — экстраполяция не дальше EXTRAP_MAX (кто стоит
## на земле — бит ground_flag в row.flags, — тот не падает), скачок дальше snap_dist —
## без интерполяции. Одна на героев (NetPlayers) и фантомов (NetPhantoms).
## Возвращает [pos, vel, row].
static func sample(b: Array, rt: float, ground_flag: int, snap_dist: float) -> Array:
	var last: Dictionary = b[b.size() - 1]
	if rt >= float(last["t"]):
		var vel: Vector2 = last["vel"]
		if (int(last["row"]["flags"]) & ground_flag) != 0:
			vel.y = 0.0
		return [last["pos"] + vel * minf(rt - float(last["t"]), EXTRAP_MAX), vel, last["row"]]
	if rt <= float(b[0]["t"]):
		return [b[0]["pos"], b[0]["vel"], b[0]["row"]]
	var i: int = 0
	while i < b.size() - 2 and float(b[i + 1]["t"]) <= rt:
		i += 1
	var a: Dictionary = b[i]
	var c: Dictionary = b[i + 1]
	var f: float = (rt - float(a["t"])) / maxf(float(c["t"]) - float(a["t"]), 0.0001)
	var pa: Vector2 = a["pos"]
	var pc: Vector2 = c["pos"]
	var pos: Vector2 = pa.lerp(pc, f)
	if pa.distance_to(pc) > snap_dist:
		pos = pc if f >= 0.5 else pa
	return [pos, (a["vel"] as Vector2).lerp(c["vel"], f), c["row"] if f >= 0.5 else a["row"]]


# ------------------------------------------------------------------ КОМАНДНАЯ СТРОКА

## Флаги сети (§ 4.6): --mp-host[=порт], --mp-join=ip[:порт], --nick=, --look=,
## --server[=порт] (выделенный сервер, см. docs/server.md), --name=, --max=N, --no-upnp,
## --mp-bind=ip, --mp-scenario=<имя|all>, --mp-clients=N, --mp-role=i,
## --mp-uid=N, --mp-proto=N (два последних — для тестов). Неизвестное игнорируется.
static func parse_args(args: PackedStringArray) -> Dictionary:
	var o: Dictionary = {}
	for a in args:
		if a == "--mp-host":
			o["host_port"] = GAME_PORT
		elif a.begins_with("--mp-host="):
			o["host_port"] = _port_or(a.substr(10), GAME_PORT)
		elif a == "--server":
			# Выделенный сервер: хост без своего героя, порт открывается через UPnP.
			o["dedicated"] = true
			if not o.has("host_port"):
				o["host_port"] = GAME_PORT
		elif a.begins_with("--server="):
			o["dedicated"] = true
			o["host_port"] = _port_or(a.substr(9), GAME_PORT)
		elif a.begins_with("--name="):
			o["name"] = a.substr(7).strip_edges()
		elif a.begins_with("--max="):
			o["max"] = clampi(int(a.substr(6)), 1, Balance.MP_DEDICATED_MAX_PLAYERS)
		elif a == "--no-upnp":
			o["no_upnp"] = true
		elif a.begins_with("--mp-join="):
			var addr: String = a.substr(10).strip_edges()
			var port: int = GAME_PORT
			var colon: int = addr.rfind(":")
			if colon > 0:
				port = _port_or(addr.substr(colon + 1), GAME_PORT)
				addr = addr.substr(0, colon)
			if addr != "":
				o["join_ip"] = addr
				o["join_port"] = port
		elif a.begins_with("--nick="):
			o["nick"] = a.substr(7).strip_edges()
		elif a.begins_with("--look="):
			var s: String = a.substr(7).strip_edges()
			if s.is_valid_int():
				o["look"] = clampi(int(s), 0, 0xFFFF)
			elif s.begins_with("0x") and s.substr(2).is_valid_hex_number():
				o["look"] = clampi(s.substr(2).hex_to_int(), 0, 0xFFFF)
		elif a.begins_with("--chest="):
			o["chest"] = a.substr(8).strip_edges()   # рисунок из ателье: запись Atelier.encode
		elif a.begins_with("--light="):
			o["light"] = int(a.substr(8))   # нитки света на рисунке: маска Atelier.light_bit
		elif a.begins_with("--shine="):
			o["shine"] = int(a.substr(8))   # блестящие нитки на нём: маска Atelier.shine_bit
		elif a.begins_with("--mp-bind="):
			o["bind"] = a.substr(10).strip_edges()
		elif a.begins_with("--mp-scenario="):
			o["scenario"] = a.substr(14).strip_edges()
		elif a.begins_with("--mp-clients="):
			o["clients"] = maxi(0, int(a.substr(13)))
		elif a.begins_with("--mp-role="):
			o["role"] = int(a.substr(10))
		elif a.begins_with("--mp-uid="):
			o["uid"] = int(a.substr(9))
		elif a.begins_with("--mp-proto="):
			o["proto"] = int(a.substr(11))
	return o


static func _port_or(s: String, fallback: int) -> int:
	s = s.strip_edges()
	if not s.is_valid_int():
		return fallback
	var p: int = int(s)
	return p if p > 0 and p < 65536 else fallback


## Профиль из разобранных флагов (--nick, --look, --chest, --light, --shine, --mp-uid, --mp-proto).
func apply_args(o: Dictionary) -> void:
	if o.has("nick") and String(o["nick"]) != "":
		local_profile["nick"] = String(o["nick"])
	if o.has("look"):
		local_profile["look"] = int(o["look"])
	if o.has("chest"):
		local_profile["chest"] = Atelier.clean(String(o["chest"]))
	if o.has("light"):
		local_profile["light"] = Atelier.light_clean(int(o["light"]))
	if o.has("shine"):
		local_profile["shine"] = Atelier.shine_clean(int(o["shine"]))
	if o.has("uid"):
		local_profile["uid"] = int(o["uid"])
	if o.has("proto"):
		hello_proto = int(o["proto"])


# ------------------------------------------------------------------ MP-D (#89): ДРОССЕЛЬ ENet
## ENet по умолчанию «дросселирует» ненадёжные пакеты: стоит RTT подскочить (клиент
## секунду строит мир после входа, машина занята), он выбрасывает до 100 % пакетов
## состояния и ввода и возвращает их по 2/32 за интервал — замер mp_move: после входа
## RTT 420 мс, дроссель 0/32, до нормы ≈ 5 с, ввод доходил через раз. Состоянию и вводу
## (новое затирает старое) дроссель не нужен: снижение запрещаем (deceleration 0),
## возврат — сразу (acceleration = PACKET_THROTTLE_SCALE). Команда уходит и второй
## стороне соединения.
const THROTTLE_INTERVAL_MS: int = 1000
const THROTTLE_SCALE: int = 32       ## ENET_PEER_PACKET_THROTTLE_SCALE


func _no_throttle(pp: ENetPacketPeer) -> void:
	pp.throttle_configure(THROTTLE_INTERVAL_MS, THROTTLE_SCALE, 0)


## Котолёт: перелёт строит новый мир — у хоста и у клиентов кадр стоит секунды (на
## слабом телефоне — дольше обычного таймаута). На время полёта связь терпеливая.
const PATIENT_MIN_MS: int = 20000
const PATIENT_MAX_MS: int = 40000


func patient_peers(on: bool) -> void:
	if _peer == null or not is_online():
		return
	var ids: Array = peers.keys() if is_host() else [1]
	for id in ids:
		if int(id) == multiplayer.get_unique_id():
			continue
		var pp: ENetPacketPeer = _peer.get_peer(int(id))
		if pp == null:
			continue
		if on:
			pp.set_timeout(PEER_TIMEOUT_LIMIT, PATIENT_MIN_MS, PATIENT_MAX_MS)
		else:
			pp.set_timeout(PEER_TIMEOUT_LIMIT, PEER_TIMEOUT_MIN_MS, PEER_TIMEOUT_MAX_MS)


# ------------------------------------------------------------------ MP-I (#94): ПАРКОВКА
## Хост: игроки, которых сейчас нет в сессии, по uid профиля (§ 4.4, § 4.9):
## uid → {nick, look, state = Player.save_state(), stats, dead}. Обрыв или выход кладёт
## сюда героя, загрузка сетевого сохранения — всех из файла; вернувшийся uid получает
## своё (scripts/net/net_coop.gd).
var parked: Dictionary = {}
