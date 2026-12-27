# Словарь перевода

Для переводчика и модели: одни и те же вещи в игре называются одинаково на каждом экране.
Правила — в [ADR-013](../docs/adr/0013-localization.md). Перевод лежит в `i18n/<язык>.po`.

## Как пишем по-английски

- Игроку 6–10 лет: короткие слова и простые предложения. «Tap», а не «press the button».
- Написание американское: color, gray, favorite, neighbor.
- Кавычки-ёлочки «…» становятся “…”. Тире « — » и многоточие «…» остаются.
- Подстановки `%s`, `%d`, `{имя}` — те же и в том же порядке, что в русской строке: `%s` и `%d`
  переставлять нельзя (перестроить нужно фразу), `{имя}` — можно.
- Пробел в начале и в конце строки сохраняется: «Сеть: » склеивают с причиной.
- Строка маленькими буквами («мест нет») — хвост фразы «Ошибка: …»: в переводе тоже без
  заглавной буквы и без точки.
- Названия кнопок внутри текста — ровно как на кнопке: «Нажми “Ready”».
- Рыбки не склоняются: 1 fish, 5 fish — строке с числом форма не нужна.
- Названия предметов и блоков — как по-русски: с заглавной только первое слово («Медный
  слиток» — «Copper ingot», «Черепица» — «Roof tiles»). Имена из таблицы ниже — как в таблице
  («Rainbow Core»). Короткие: название стоит под значком в клетке шириной в слово-другое, и
  в середину фразы его ставят строчными («takes only: copper ingot»). У разных вещей названия
  разные — это сверяет проверка `i18n_items`.
- Заметки о вещах (`ItemNotes`) — как по-русски: без точки в конце, «что это» не длиннее
  80 знаков, «где взять» — 60, шаг «как пользоваться» — 90; клавиша E в начале остаётся
  клавишей: «E opens it». Число с дробью — с точкой: «в 1,25 раза» — «1.25 times faster».

## Имена и слова игры

| По-русски | English | Заметка |
|---|---|---|
| Мур-Глитч | Mur-Glitch | название игры |
| Мурра | Murra | планета |
| Мурград | Murgrad | город котиков, первый мир |
| Мур-Луна | Mur-Moon | |
| Снег | Snow | край, куда летят в кампании: «fly to Snow» |
| Космосклон | Cosmoslope | мир-курорт |
| Резиновый лес | Rubber Forest | мир |
| Заводной двор | Clockwork Yard | мир |
| Первый рейс Мурграда | Murgrad's First Flight | кампания |
| котик | kitty | герой и жители; «cat» — только в составных словах |
| котолёт | catcopter | |
| рыбки | fish | монеты игры |
| тень, тени | shadow, shadows | ночные враги |
| Большой Мур | Big Mur | кот-великан с луга: «Большой Мур шипит на тени» — «Big Mur hisses at the shadows» |
| котик-ниндзя, звёздочка ниндзя | ninja kitty, ninja star | заколдованные котики и то, что они бросают |
| ночная птица, перо ночной птицы, птичка | night bird, night bird feather, bird | птицы прилетают ночью; с пером котик сам летает птичкой: «Ты птичка!» — «You are a bird!» |
| птичий альбом | bird album | в каких птиц котик уже превращался; птицы краёв: snow owl, mushroom moth, pigeon, mountain eagle, firebird |
| Грибной лес, Горы, Адский край | Mushroom forest, the Mountains, Lava Land | края котолёта; слова «hell» в детской игре избегаем — край с лавой зовётся Lava Land |
| ворота, гол | goal | постройка для мячика и то, что кричат, когда мячик в ней: «ГОЛ!» — «GOAL!» |
| мир дня | daily world | мир, номер которого — сегодняшняя дата: «Мир дня · 13 декабря» — «Daily world · 13 December» |
| Звездочёт, секретик | the Stargazer, a secret | житель Мурграда с телескопом и тайник с рыбками в домике: «загляни в телескоп Звездочёта» — «look through the Stargazer's telescope» |
| телескоп, бортовой компьютер, падающая звезда | telescope, onboard computer, shooting star | подпись Звёздочки в окне — «Starry:»; «ЛЕТИМ ТУДА!» — «FLY THERE!»; «Далёкий мир» — «Distant world»; «Мы здесь — …» — «We're here — …»; «Открыт! Там …» — «Open! There you'll find …»; склад — storage, доска склада — storage board, трюм — hold; «Бип!» — «Beep!» |
| могилка, надпись | grave, inscription | «Здесь прилёг котик …» — «Here kitty … lay down for a rest»; «Смена 3» — «Day 3»; «Жизней осталось: 7 из 9» — «Lives left: 7 of 9»; места — «На дне озера» — «At the bottom of a lake», «В Адском краю» — «In Lava Land» |
| налёт (теней) | raid | «Налёт с востока, цель — база» — «Raid from the east, target — the base»; стороны — east, west, north, south; «отбит» — «beaten off»; шкатулка теней — little box, записка — note |
| задание дня | daily task | одна цель на мир дня: «Задание дня: переживи ночь.» — «Daily task: survive a night.» Цель пишется со строчной буквы и без точки: она встаёт после двоеточия |
| Радужное ядро | Rainbow Core | |
| Первая семёрка, дневник, двойник | the First Seven, diary, copycat | котики лора и их дневник; двойник — тень, что копирует котика: «двойник Чижика» — «Finch's copycat», о двойнике — «it»; Ядро Мурры — Murra's Core, Радужный кот — the Rainbow Cat; позывной — call sign. Роли: вожак — leader, мастер — crafter, лекарь — healer, рудокоп — miner, звонарь — bell-ringer, летун — flyer, фонарщик — lamplighter |
| названия вещей | — | маяк — lighthouse, горелка — burner, фонарь — lamp, пульт — console, копилка — fish bank, прилавок — stall (а счётчик — counter), печка — oven, лежанка — cat bed, канатка — cable car (опора — cable pylon, трос — cable), прокат — rental stand, накопитель — battery, обшивка — back wall, шкатулка — little box, колосок — wheat, хлам — scrap, свечник — candleshroom; ведро воды — water bucket, ведро с рыбкой — fish bucket; полублок — slab, горка — ramp; «(открыта)» — «(open)» |
| огонёк | ember | живой огонь-помощник |
| заметки о вещах | — | «Где взять: …» — «Where to get it: …», «Сделай лапками: …» — «Make by paw: …», «Копай: …» — «Dig: …», «Не хватает: …» — «Missing: …», «есть 2 / нужно 4» — «have 2 / need 4»; заголовки карточки «Находок» — HOW TO USE IT, WHERE TO GET IT, USED FOR; «ставится блоком» — «placed as a block», «постройкой» — «as a building», «фоном за блоками» — «as a back wall» |
| рабочее место, работник, котик-мастер, расколдовать | workplace, worker, crafter kitty, free | «расколдованный котик-ниндзя» — «a freed ninja kitty»; «первая смена — даром» — «first day free»; места: корзина — basket, тележка — cart, удочка — fishing rod, верстак — workbench, пенёк — stump, пост (сторожа) — guard post, прилавок — stall, копилка — fish bank; «место свободно» — «free spot»; «рыбка за смену» — «the day's fish»; «за смену: 12» — «today: 12» |
| что с работником | working, sleeping till dawn, waiting: the chest is full | состояние — причастием и со строчной: оно стоит и одно (доска, подпись), и после клички — шаблон «{кто} {что}» — «{кто} is {что}» («Sooty is sleeping till dawn»); причина «ждёт: …» — «waiting: …»; что работник делает (`job_text`) — глаголом: «ловит рыбу у удочки» — «fishes at the rod», «остался работать: …» — «stayed to work: he …»; подпись над головой — два-три слова: «жду рыбку» — «want my fish», «сундук полон» — «chest full». Подсказка с самой длинной кличкой и « · [X] — pick up» влезает в плашку ПК — это сверяет проверка `i18n_workers` |
| ручной червь, лакомство, рейс, чешуйка, каменный зуб, кристальный бур | pet worm, treat, trip, worm scale, stone tooth, crystal drill | «каждый 5-й рейс» — «every 5 trips»; «червь 2-го уровня» — «a level 2 worm»; нора — burrow, кормушка — feeder; «в рейсе» — «on a trip»; «Ням!» — «Yum!»; «Сердечко 1 из 3» — «Heart 1 of 3»; «рудный клубок» — «a lump of ore»; о ручном черве — «he», о диком в подсказке края — «it». Дикие черви краёв: Большой червь — Big worm, Ледяной — Ice worm, Грибной — Mushroom worm, Трубный — Pipe worm, Каменный — Stone worm, Огненный — Fire worm, Песчаный — Sand worm, «дикий червь» — wild worm; «Шуршит справа» — «Rustling on the right» |
| «Первый рейс Мурграда»: станция, пульт, путевой журнал | station, console, travel log | «Сейчас — …» — «Now — …», «Ещё в этом этапе» — «Also in this part»; огонёк в главах — «light» («белый огонёк» — «the white light»), не «ember»; луч «туда» и «обратно» — the “out” beam, the “back” beam; балки моста — planks (beam — только луч); почтовая сумка — mailbag; трещина — crack, переход — crossing, ленточка — ribbon; набор — kit: складной мост — folding bridge, фонари — lamps; сани — sled, тормоз — brake; ангар — hangar, люк — hatch; вышка — tower, заводь — creek, островок — little island |
| Ива, Тиша | Willow, Hush | котики-почтальоны Снега (Тиша — мальчик: «he»); Уголёк с ними — Sooty; голос глав — Бабушка Мурлыка: «МУРЛЫКА» — «GRANNY PURR», к игроку она обращается «little one» |
| итог главы | CHAPTER 1 COMPLETE, CHAPTER FAILED | «Глава 1 «…»» — «Chapter 1 “…”», «дальше — «…»» — «next — “…”»; звёзды — «completed», «no rests», «faster than 12:00» |
| слова клавиатуры в подсказке | hold W, Open the backpack (Tab), Pulse (Q), Click on it, Right-click the mirror, Plant a seed (right click) | на телефоне их меняет `HUD.touch_words` по переводу пары (`TOUCH_NOTE_WORDS`): в переводе подсказки левая часть пары стоит слово в слово — иначе телефон покажет клавишу |
| ящик червя, ящик заказа, кошелёк, казна | worm box, order box, purse, bank | ряды окна: «что носить» — “what to bring”, «что держать» — “what to keep” |
| покупатель, терпение, сердечко, звёзды хозяйства | shopper, patience, heart, farm stars | прилавок днём; «серия» — «streak»: «Серия 6: рыбок вдвое больше» — «Streak 6: twice as many fish», «в полтора раза» — «1.5 times as many»; «просят: Уголь × 5» — «they want: Coal × 5», «отдать» — «give»; «Завтра спросят: …» — «Tomorrow they'll want: …»; «Звёзд 2 из 5, до следующей — 7 сердечек» — «Stars 2 of 5, next one in 7 hearts»; прилавок ничей — «nobody's stall»; вывеска проката — RENTAL |
| носик, пунктир | nozzle, dots | у горелки, смесителя и раздатчика: «пунктир покажет путь луча» — «dots show the beam» |
| купол-щит, рой | dome shield, swarm | что делает маяк голубым и пурпурным лучом |
| разряд, перенос, основание | digit, carry, base | счётчик |
| режим «ДА» / «НЕ» | “YES” / “NOT” mode | заслонка: логика «да» и «не» |
| задачки котика | kitty puzzles | двенадцать целей заводного котика в журнале; «решена» — «solved» |
| заводной котик, пульт, лента | clockwork kitty, console, tape | исполнитель с лентой команд. Команды — одним словом, как на кнопке: step, turn, up, down, wait, take, put, paint, place, dig; блоки — repeat, while, if, else, end. Клетка ленты и клетка, по которой котик шагает, — square: «на клетку вперёд» — «one square forward» |
| «не могу», «не понимаю» | can't, don't understand | два разных отказа котика, их не смешиваем: «не могу» — команду не выполнить («Can't: wall»), «не понимаю» — блоки ленты не сходятся («Don't understand: no “end”»). Причина — хвост фразы, со строчной и без артикля в начале: котик заводной и говорит отрывисто — «сундук полон» — «chest is full», «далеко от пульта» — «too far from console», «клетка занята» — «spot is taken» |
| окно пульта | RUN, STOP, HOME, SLOW: ON / SLOW: OFF, remove, clear, cards, TAKES: ANY | подписи — в том же регистре, что по-русски; в тексте кнопку зовут тем же словом в кавычках: «нажми «пуск»» — «press “run”», ««На место» сотрёт» — «“Home” wipes it». Плашка — «Console: …»: «лента пуста» — «the tape is empty», «команд на ленте — 3» — «commands — 3» (число после тире: слову не нужна форма по числу) |
| перфокарты | punch cards | MINE, THIS WORLD'S, SAVE TAPE, PASTE CODE, TO TAPE, TO WORLD, TAKE IT, CODE, DELETE; «Карта 3» — «Card 3»; лента на карте — словами команд через запятую: «repeat 3, step, end» |
| пыхтун, пыхтуны | puffer, puffers | зверьки, что несут яйца: «гнездо пыхтунов» — «the puffers' nest» |
| Город котиков | Cat City | край котолёта; «в Городе» — «in the City» |
| ратуша, пекарня, лавка | town hall, bakery, shop | дома Города котиков: «рыбная лавка» — «fish shop» |
| уступ, крыша, труба, купол | ledge, roof, chimney, dome | на что котик залезает у домов: «Котик на уступе!» — «Your kitty is on a ledge!»; жители зовут котика с крыши «dearie», «little climber» |
| котёнок, малыш | kitten | малыш жителя, что залез на крышу: «Котят спасено: 3» — «Kittens rescued: 3». Малыши: Вареник — Dumpling, Шурупчик — Bolt, Лютик — Buttercup, Пылинка — Dusty, Бипик — Beepy; их хозяева в строках о них: Бабушка Мурлыка — Granny Purr, Рыжик — Ginger, Мятка — Minty, Звёздочка — Starry, Зелёнчик — Greenie. О малыше — «he», о Пылинке — «she» |
| поручение города, стол с печатью, печать ратуши | city errand, the desk with the seal, the town hall seal | доска ратуши: «Поручение города выполнено» — «City errand done»; мастера — the lamplighter, the baker, the gardener, the clockmaker, the carpenter, the glazier, the pastry chef, the mason; звания — a guest of the City, a friend of the City, an honorary citizen; салют — fireworks |
| ведро воды и лава, пар | a bucket of water and lava, steam | вода остужает лаву в камень и уходит паром: «Пш-ш!» — «Hiss!»; клетки мира — blocks: «ведра хватает на 4 клетки» — «one bucket is enough for 4 blocks» |
| Огнеупорные усы | Fireproof whiskers | подарок рассвета: «лава жжёт вдвое слабее» — «lava burns half as much» |
| котёл, дар края, мышиное зелье, мышка | cauldron, gift of the land, Mouse potion, mouse | котёл варит зелье из трёх даров края: «Дары этого края» — «Gifts of this land»; в плашке котёл коротко — «the pot»; «искорка» — «spark»; «бурда» — «slop»; садовница — «the gardener»; «Ты мышка!» — «You are a mouse!»; лаз в одну клетку — «a one-block gap», «Котику тут тесно» — «Too tight for a kitty», «на простор» — «into the open»; книга рецептов — «recipe book» («КНИГА РЕЦЕПТОВ: 2 ИЗ 6» — «RECIPE BOOK: 2 OF 6»); жители про мышку: «Ой, мышка!» — «Oh, a mouse!», «Попалась!» — «Gotcha!» |
| смена | day | счёт дней мира: «смена 4» — «day 4» |
| забег | game | одна игра в мире: «Забег сохранён» — «Game saved» |
| сохранение, запись | save | «Загрузить нельзя: сохранения нет» — «Can't load: there is no save»; причина — хвост фразы маленькими буквами; «Прежний мир» — «Previous world», «Мир друга» — «Friend's world»; имя файла — через подчёркивание: «world_4242_day_3» |
| пауза, «Управление» | pause, Controls | «Сохранить и выйти в меню» — «Save and exit to menu», «Выход из игры» — «Quit game»; причина, по которой сохранить нельзя, — хвост фразы «Can't save: …»: «хардкор — сохранений нет» — «hardcore — no saves» |
| справка «что нажать — что будет» | — | слева — что нажать («Left mouse button», «Tap a slot at the bottom»), справа — что будет, со строчной и глаголом без «to»: «идти» — «walk», «приблизить и отдалить» — «zoom in and out». Английская строка не длиннее русской: таблица видна без прокрутки |
| кнопки телефона | jump, run, action, hold, dig, build, throw, fly, pick up, pulse, backpack, journal, menu, chat, roll call, rocket, time, editor | подписи кнопок — со строчной, как по-русски; в тексте кнопку зовут ровно так же и в кавычках: «жми «прыжок»» — «tap “jump”», режим «строить» — “build” mode |
| взять вещь в лапу | hold an item | «в лапе» — «holding», «пустой лапой» — «empty paw» |
| импульс | pulse | клавиша Q: «оглушить тени» — «stun shadows» |
| сеть: проброс порта, список игр | port, router, “By IP” | «Открываем порт %d на роутере…» — «Opening port %d on the router…»; причина в списке игр — хвост строки маленькими буквами: «different protocol: the host has 121, you have 120», «the game has a password — a newer version is needed»; «Свой: …» — «Friend: …»; передышки в итогах — rests |
| перекличка | roll call | клавиша G в сетевой игре: «где друзья» |
| HUD: сутки, ночь, полосы, карта | Day 1 — DAY; MORNING, DUSK, EVENING, NIGHT; NIGHT IN 40 s; PULSE [Q]; TIREDNESS, SLEEP Zz; MAP; TEAM, ROLL CALL; NEW COLOR | «Смена» в верхней строке — «Day» (см. «смена»); время суток и подписи полос — заглавными, как по-русски |
| плашка HUD | [E] — open the chest, [X] — pick up: Lever, Right click — place, Tap a square — place | клавиша — в квадратных скобках первой, действие после тире со строчной; «ПКМ» — Right click, «ЛКМ» — click, «тап» — tap. Кнопка-плашка телефона «Забрать» — **Pick up**: каждая её строка начинается с этих слов («Pick up chest · [E] — open»), по ним телефон узнаёт кнопку |
| подсказка управления клавишами | SPACE — jump, A D — walk, E — action, TAB — backpack, wheel — next item, ESC — pause | надпись клавиши — заглавными, как на клавиатуре; подпись — со строчной, тем же словом, что на кнопке телефона |
| постройки логики: режимы и подписи | датчик: DAY, NIGHT, ENEMY; заслонка: “YES” / “NOT”; ноты пианино: C D E F G A B; ON / OFF; store / release (накопитель) | подписи на постройке и в подсказке — заглавными, как по-русски; «клетка» в мире — square, как у заводного котика: «12 squares» |
| журнал: дневник, находки, хозяйство | journal: diary, finds, farm | страницы журнала (J); «Находки» в кавычках — “Finds”. Доска «Хозяйства»: разделы — WORKERS, ORDERS, FISH BANKS, STALL, MAIL, FISH, WORMS (заглавными, как по-русски); «Эта смена: …» — «Today: …», «Прошлая смена: …» — «Yesterday: …»; «зарплата» — «wages»; «затор» — «jam»: «Заторов нет» — «No jams», «Нужна твоя лапа: 3» — «Your paw is needed: 3»; «место свободно» — «free spot»; «общая казна» — «shared bank» |
| ярмарка соседей: вражда, вызов, налёт, флажок, дело | the fair: feud, challenge, raid, flag, job | одно слово на всех экранах: «вызывает тебя на вражду» — «challenges you to a feud», не duel и не rivalry; дело ярмарки — job («Pick tomorrow’s job»), потому что Trade — кнопка обмена; дела — Pond, Stall, Mail; итог «Мир» — Peace (не World: у строки свой контекст); смена ярмарки — shift; соперник — rival; двор — farm, рекорд двора — farm record; копилка — fish bank, в длинной строке коротко — bank |
| код схемы | blueprint code | «Схема не вставилась: код оборван» — «…: the code is cut off» |
| тетрадь схем, чертёж | blueprint notebook, blueprint | клавиша N; схема тетради — blueprint, её призрак в мире — ghost («Нажимай на призраки» — «Tap the ghosts»), построенная схема в мире — circuit; «Моя схема 3» — «My blueprint 3», «Схема друга 2» — «Friend's blueprint 2», «Схема на 7 блоков» — «Blueprint with 7 blocks», «Схема котика Мурзик: 7 блоков.» — «Murzik's blueprint: 7 blocks.»; кнопки — Build from blueprint, Place blueprint, Remove ghost, Code, To world, Delete; подписи клеток — как на постройке: YES, NOT, DAY, NIGHT, ENEMY, ноты C D E…, «0,5 с» — «0.5 s», «осн. 2» — «base 2» |
| редактор карты: кисть, ластик, область, сеятель, рука, пипетка | map editor: brush, eraser, area, seeder, hand, picker | «мазок» — «stroke»: «отменить и вернуть мазок» — «undo and redo a stroke»; густота сеятеля — sparse, medium, thick; «Моя карта» — «My map», «Ровная площадка» — «Flat ground»; «Пройтись котиком» — «Walk as the kitty» |
| навыки котика | kitty skills | названия — как имена, с заглавных: Острые коготки — Sharp Claws, Быстрые лапки — Quick Paws, Крепкий котик — Tough Kitty, Бодрый котик — Peppy Kitty, Котячья удача — Kitty Luck, Заряд Зелёнчика — Greenie's Charge, Большой рюкзак — Big Backpack, Мастер червей — Worm Master. Проценты без пробела: «на 15 %» — «15% faster» |
| жители Мурграда | the kitties of Murgrad | имя с ремеслом: Рыжик-кузнец — Ginger the Blacksmith, Уголёк-разведчик — Sooty the Scout, Мятка-садовница — Minty the Gardener, Звёздочка-звездочёт — Starry the Stargazer, Бабушка Мурлыка — Granny Purr, Зелёнчик — Greenie; ремесло отдельно — со строчной: elder, blacksmith, scout, gardener, stargazer, guest from the stars |
| номер мира | world number | число, по которому строится мир; в строке списка — «мир № 4242» — «world #4242». Слова «сид» игрок не видит: оно осталось в коде и журналах |
| хотбар | hotbar | |
| рюкзак | backpack | |
| окно «Рюкзак и крафт» | BACKPACK AND CRAFTING | шапки — заглавными, как по-русски: CHEST, NO CHEST OPEN, STASH “…”, RECIPES, WORKSHOP (каталог мастерской), YOU, WORM BOX, ORDER BOX; кнопки — «Забрать всё» — Take all, «Сложить всё» — Put all, на телефоне «Забрать» — Take, «Сложить» — Put, «переложить» — move, «осмотр» — inspect, «закрыть» — close, «Сделать меткой базы» — Make base marker; «Скрафчено: …» — «Made: …». Подпись кнопки не длиннее русской: окно тесное |
| ЛКМ, ПКМ, наведи, тап | Click, Right click, hover, tap | строки управления окна: «ЛКМ — взять/положить» — «Click — take/put», «Shift+ЛКМ» — «Shift+click», «колесо мыши — листать» — «mouse wheel — scroll» |
| метка базы, тайник руины, станок | base marker, ruin stash, workbench | «Это метка базы» — «It's the base marker» |
| разделы рецептов | All, Basics, Beams, Logic, Farm, Worm, Resort, Raw | Всё, Основа, Лучи, Логика, Хозяйство, Червь, Курорт, Сырьё (только в мастерской) |
| груз червя, образец заказа | cargo, order sample | «без предела» — «no limit», «до 20 каждого» — «up to 20 each»; ответ ящика червя начинается с «The worm brings», ящика заказа — с «Order»: по этому началу окно узнаёт удачу |
| Свободная игра | Free Play | |
| Главы, глава | Chapters, chapter | |
| Вместе по сети | Play Together | |
| Наши миры | Our Worlds | |
| Мастерская | Workshop | редактор карты |
| схема (постройки) | blueprint | |
| Ателье | Sewing Room | |
| схема (вышивки) | pattern | |
| рисунок (на котике) | design | |
| нитки, катушка | thread, spool | |
| вышить, распороть | stitch, unpick | |
| нашивка | patch | рисунок на грудке как вещь: «нашивка котика» — «your patch» |
| цветок света, росток света | light flower, light sprout | |
| лепесток | petal | «красный лепесток» — «red petal»; голубой — sky blue, пурпурный — purple |
| фонарик-цветок | flower lamp | |
| нитка света | light thread | «вшить нитку» — «sew in the thread»; «светится» — «glows», «переливается» — «shimmers» |
| прокат | rental stand | курорт |
| лобби, хост | lobby, host | |
| взрослый | grown-up | «Для взрослого: …» — «For a grown-up: …» |
| крепость (котолёта) | fortress | сила базы против налёта: «Крепость: 45 — Каменный замок» — «Fortress: 45 — Stone castle»; бак — tank, трюм — hold, «Пристегнулся!» — «Buckled up!», красная кнопка — the red button |
| растения | sakura, apple tree, flower bush, palm, little fir tree, giant mushroom, rubber tree, wheat, puffer nest | названия видов — с заглавной только первое слово, как у вещей; «колосок» и «колоски» — wheat; «Срублено: …» — «Chopped: …», «Собрано: …» — «Picked: …» |
| клан ниндзя | the … clan | Тени — Shadow, Метели — Blizzard, Спор — Spore, Крыш — Rooftop, Скал — Cliff, Пепла — Ash, Барханов — Dune |
| «не слушать» | mute | кнопка в окне чата; «слушать» — unmute, «Не слушаешь:» — «Muted:», «Снова слушаем: …» — «Unmuted: …» |
| готовые фразы (чата) | ready-made phrases | кнопки окна чата: короткие, как на кнопке, и все разные («Привет!» — «Hi!»); «свой текст» — typing |
| жалоба | report | «Жалоба на игрока …» — «Reporting …»; причины: Грубит — Is being rude, Выспрашивает про меня — Asks things about me, Пугает — Scares me, Другое — Something else |
| мир в сети, спит | online, asleep | карточка «Наших миров»: «в сети, но …» — «online, but …» (хвост — причина маленькими буквами), «спрашиваю…» — «asking…» |
| замурлыкан | purred | слова игрока слышны мурчанием: «your words come out as purring» |
| «мяу», «мур» | “meow”, “purr” | на что фильтр чата меняет слова |

## Лор: дневник, записки, добрые слова

Шаблоны лора (`scripts/autoload/lore.gd`) переводятся своими шаблонами — тем же шаблонизатором:

- Подстановки `{имя}`, `{место}`, `{n}`… — как есть и столько же раз, сколько в русской строке.
  Падежные `{имя_р}`, `{имя_д}`, `{имя_в}`, `{имя_т}` (и `{тот_…}`) по-английски — та же кличка;
  притяжательная форма — в шаблоне: «двойник {имя_р}» — «{имя_р}'s copycat».
- Род — словами языка: героя записи — `{~he|she}`, `{~his|her}`, `{~him|her}`; автора — без значка:
  `{he|she}`; котика с двойником — `{^his|her}`. Слово по числу `{n}` — три формы, как в русском:
  `{#hour|hours|hours}`.
- Роль перед кличкой — с большой буквы, как звание: «{Роль} {имя}» — «Leader Murka»; в середине
  фразы — со строчной: «our {роль} {имя}», «the {автор_роль}».
- Названия мест — с большой буквы и без кавычек: «в точке «Почта 3-Б»» — «at Post Office 3-B»;
  «Кузница Барсика» — «Barsik's Forge» (`{тип} {кого}` — `{кого}'s {тип}`); буквы номера — по
  алфавиту: А, Б, В, Г, Д, Е — A, B, C, D, E, F.
- Клички — по смыслу, где выходит кошачье имя (Кексик — Cupcake, Батон — Loaf, Варежка — Mitten),
  иначе как есть (Мурзик — Murzik, Дуня — Dunya); фамилии — кошачьи на английский лад (Мурлыкин —
  Purrkins, Лапкин — Pawkins). Клички, позывные и фамилии в списках не повторяются — это сверяет
  проверка `i18n_lore`, она же следит, чтобы глава по-английски влезала в журнал (420 знаков). У семёрки
  нет тёзок ни среди жителей и котят, ни среди работников и покупателей, ни среди червей и хранителей наших
  миров — на каждом языке, и по кличке, и по позывному (`first_seven`).
- Письма семёрки (`scripts/core/seven_letters.gd`) — те же правила, кусочек не длиннее 140 знаков вместе с
  кличками. Кто стучит, до шестого письма не говорим: «who», «they», «someone»; потом это котёнок — «it».
  Мурра до седьмого письма — «it», в седьмом — «she»: она кошка. Стук — «two short, one long», ответ —
  «I'm here, answer me!», как в главе «Звоночки». Звук стука «тук, тук, ту-у-ук» — один на весь сюжет, от
  главы на Снегу до последнего сна: en «tap, tap, ta-a-ap», es и pt «toc, toc, to-o-oc», id «tuk, tuk,
  tu-u-uk», tr «tık, tık, tı-ı-ık». Терминал по-испански — «el terminal», мужского рода.

## Окрасы котика

Пятныш — Patches, Зелёнчик — Greenie, Рыжик — Ginger, Уголёк — Sooty, Дымок — Smoky,
Снежок — Snowball, Трёшка — Calico, Сиамка — Siamese, Полосатик — Tabby, Лаванда — Lavender,
Мятка — Minty, Персик — Peach, Звёздочка — Starry, Розочка — Rosie, Карамелька — Caramel,
Глитч — Glitch.

Жители с именами-окрасами (Рыжик, Уголёк) в тексте глав называются так же.

## Клички работников

Уголёк — Sooty, Тишка — Tishka, Шорох — Rustle, Сумрак — Dusk, Плюш — Plush, Мурзик — Murzik,
Кексик — Cupcake, Пончик — Donut, Дымок — Smoky, Лапка — Paws, Черныш — Blackie, Барсик — Barsik,
Орешек — Peanut, Сверчок — Cricket, Топтыжка — Stompy, Ниндзюк — Ninjy. Те, что совпали с окрасами
и кличками червей, переводятся так же (каталог общий); разные клички — разные слова.

## Клички покупателей

Сметанка — Creamy, Пузырёк — Bubbles, Вафелька — Waffle, Барон — Baron, Муся — Musya, Клубочек — Yarn,
Зефирка — Marshmallow, Васька — Vaska, Ватрушка — Cheesecake, Капелька — Droplet, Лучик — Sunny,
Карандашик — Pencil, Мармеладка — Jelly, Башмачок — Bootsie, Кисточка — Brushy, Чашечка — Teacup.

## Клички червей

Буся — Boo, Шнурок — Shoelace, Бублик — Bagel, Пончик — Donut, Макарон — Macaroni, Шуршик — Swishy,
Копуша — Slowpoke, Крендель — Pretzel, Усик — Feeler, Ириска — Toffee, Лапша — Noodle, Жужа — Buzzy,
Тянучка — Chewy, Кексик — Cupcake, Пружинка — Springy, Мармелад — Gummy. Украшения норы: цветы у входа —
flowers at the entrance, фонарик — lantern, флажок — flag, табличка с сердечком — sign with a heart.

## Наши миры: соседи, постройки, слова

Текст файлов `worlds/*.json` лежит в том же каталоге: `tools/i18n/extract.py` собирает его сам
(ADR-013, этап Л2т). Соседа зовут так же, как тёзку-работника или червя, — каталог общий.

| По-русски | English | Español | Português | Indonesia | Türkçe |
|---|---|---|---|---|---|
| Попрыгун | Hopper | Saltarín | Pula-Pula | Si Loncat | Zıpzıp |
| Винтик, Пончик, Иней | Sprocket, Donut, Frosty | Piñón, Buñuelo, Escarchita | Parafuso, Sonho, Geadinho | Baut, Donat, Si Beku | Vida, Lokma, Kırağı |
| Поляна Попрыгуна | Hopper's Glade | Claro de Saltarín | Clareira do Pula-Pula | Padang Si Loncat | Zıpzıp'ın Çayırı |
| Звёздный сад | Star Garden | Jardín Estelar | Jardim Estelar | Taman Bintang | Yıldız Bahçesi |
| батут, беседка | trampoline, gazebo | cama elástica, cenador | trampolim, gazebo | trampolin, gazebo | trambolin, çardak |
| табличка соседа | sign | cartel | placa | papan nama | tabela |
| порт котолётов | catcopter port | puerto de gatocópteros | porto dos gatocópteros | pelabuhan kucingkopter | kedikopter limanı |
| штука (у Винтика) | gadget | invento | engenhoca | alat | alet |
| трасса, выкат | run, run-out | pista, zona de frenado | pista, área de frenagem | lintasan, area pengereman | pist, duruş alanı |
| звёздная пыль | stardust | polvo de estrellas | poeira estelar | debu bintang | yıldız tozu |
| кафель, плитка (блоки) | tile, slab | azulejo, baldosa | azulejo, ladrilho | keramik, ubin | fayans, karo |
| лунный камень | moonstone | piedra lunar | pedra da lua | batu bulan | ay taşı |
| желе, медузы | jelly, jellyfish | gelatina, medusas | gelatina, águas-vivas | jeli, ubur-ubur | jöle, denizanaları |
| монах, настоятельница | monk, abbess | monje, abadesa | monge, abadessa | biarawan, kepala biara | keşiş, başrahibe |

Команды ленты в тексте главы — теми же словами, что на клетках пульта: «шаг, кругом, жди» —
«step, turn, wait». Сосед говорит о себе без рода там, где язык это позволяет; где нет — в мужском.

## Как пишем по-испански

Перевод — `i18n/es.po` (этап Л4а, [#830](https://github.com/grikirster-stack/glitch-core/issues/830)).
Пока его не вычитал носитель языка, в `i18n/languages.json` у испанского `ready: false`: выбрать
его можно в «Настройках», сам он не включается.

- Испанский нейтральный, на «tú»: без voseo и без vosotros. Где по-русски обращаются ко всем
  («Садитесь в кабину»), фраза строится без глагола во множественном числе: «A la cabina: volarán
  los que estén a bordo», «Todos a bordo».
- Род игрока не угадываем: «¡Hola de nuevo!», а не «Bienvenido»; «cariño» вместо «внучек».
- Кавычки — ёлочки «…», как по-русски; дробь — с запятой: «1,5 veces», «0,2 · 0,5 · 1 · 2 s»;
  проценты — с пробелом: «un 20 %». Восклицание и вопрос — с перевёрнутым знаком в начале: «¡Gol!»,
  «¿Dónde estás?».
- Слово по числу — две формы (`nplurals=2; plural=(n != 1)`): «1 viaje», «0 viajes», «21 viajes».
  Рыбки склоняются: «1 pez», «5 peces».
- Названия предметов — с заглавной только первое слово: «Lingote de cobre», «Pétalo magenta».
- Цвета дуг, лучей, ниток и лепестков — мужского рода (arco, rayo, hilo, pétalo): rojo, verde,
  azul, amarillo, celeste, magenta (пурпурный), blanco, arcoíris. Стекло — vidrio, кристалл — cristal.
- Края в письмах и заказах почты стоят с артиклем (la Tierra de Lava, las Montañas, la Ciudad
  Gatuna, el Bosque de setas; Nieve, Murgrad, el mundo «…»), поэтому в шаблонах — «Carta desde %s»
  и «Pedido para %s»: «de el…» не сливается само.
- Строки телефона. Слова действия, по которым плашка отличает «что нажать» от описания
  (`HUD.ACTION_WORDS`): cava, toca, mantén, quédate, espera, fabric, rayo, ve a, menú — короткая
  строка с действием содержит одно из них. Левая часть пары замен (`HUD.TOUCH_NOTE_WORDS`) стоит в
  подсказке слово в слово: «Planta una semilla (clic derecho)», «Come (clic derecho)», «pulsa Espacio
  otra vez para volar. W — arriba, S — en picado», «espacio — saltar fuera», «clic derecho en un poste
  con la góndola», «con la tecla X», «mantén W», «apunta al agua», «(clic derecho lo gira)», «a la
  puerta (clic derecho)». Это сверяет проверка `i18n_langs`.
- Подсказку дуги ядра плашка узнаёт по « Arco »: шаблон «El Arco {arc}: {how}» — «El Arco Rojo: …».

| По-русски | Español | Заметка |
|---|---|---|
| Мур-Глитч, Мурра, Мурград | Mur-Glitch, Murra, Murgrad | |
| Снег; Грибной лес, Горы, Адский край, Город котиков | Nieve; Bosque de setas, Montañas, Tierra de Lava, Ciudad Gatuna | края |
| Первый рейс Мурграда | El primer vuelo de Murgrad | кампания |
| котик; котёнок | gatito; minino | |
| котолёт | gatocóptero | |
| рыбки | pez, peces | монеты игры |
| тени; налёт | sombras; incursión | |
| Радужное ядро; дуга; луч | Núcleo Arcoíris; arco; rayo | |
| горелка, смеситель, коллектор, огонёк | quemador, mezclador, colector, brasa | |
| чертёж, схема; тетрадь схем | plano; cuaderno de planos | |
| журнал; вкладка «Дневник»; «Находки»; «Хозяйство» | diario; «Páginas»; «Hallazgos»; «Granja» | дневник Первой семёрки в тексте — «diario» |
| смена; забег; хост | día; partida; anfitrión | |
| жители; ратуша; поручение города | habitantes; ayuntamiento; encargo | |
| копилка, прилавок, прокат, канатка | alcancía, puesto, alquiler, teleférico | |
| ярмарка: вражда, вызвать, налёт на копилку, флажок, дело, место | feria: duelo, retar, asalto, bandera, actividad, lugar | налёт теней — incursión, налёт на копилку — asalto («Permitir asaltos»); место в таблице — lugar, потому что puesto — это прилавок; дела — Estanque, Puesto, Correo; бонус — bono; итог «Мир» — Paz; смена ярмарки — turno |
| ящик заказа; ящик червя | caja de pedidos; caja del gusano | |
| нора, кормушка, лакомство, рейс | madriguera, comedero, golosina, viaje | червь — gusano |
| хотбар; рюкзак; сундук | barra rápida; mochila; cofre | |
| ателье; нашивка; нитка света | Costurero; parche; hilo de luz | |
| Девять жизней | Nueve vidas | навык; 9 — как у счётчика жизней на могилке |
| Бабушка Мурлыка, Рыжик, Мятка, Зелёнчик, Уголёк | Abuela Ronrón, Canelo, Menta, Verdín, Carboncito | |
| Ива, Тиша; Звездочёт, Звёздочка | Sauce, Chito; el Miraestrellas, Estrellita | |
| Большой Мур, Радужный кот, Крылатая кошка | Gran Mur, Gato Arcoíris, Gata Alada | |
| пыхтуны | resoplones | |

Заводной котик (gatito de cuerda): команды — paso, gira, sube, baja, espera, toma, deja, pinta, pon,
cava, patea; блоки — repite, mientras, si, si no, fin. Пульт — consola, лента — cinta, перфокарта —
tarjeta perforada, кнопки — ARRANCAR, PARAR, A SU SITIO, «БЕРЁТ» — LLEVA. «За один пуск» — «en un
solo arranque». В кнопки «tarjetas» и «cualquiera» не входят: кнопка «карты» — «fichas», образец
«любое» — «todo» («LLEVA: TODO»). Причины отказа в плашке — короткие, без глагола: «consola lejos»,
«cofre vacío», «sin sitio». На табло курорта скорость — «VEL.».

## Как пишем по-португальски (Бразилия)

Перевод — `i18n/pt.po` (этап Л4б, [#830](https://github.com/grikirster-stack/glitch-core/issues/830)).
Пока его не вычитал носитель языка, в `i18n/languages.json` у португальского `ready: false`:
выбрать его можно в «Настройках», сам он не включается.

- Бразильский португальский, на «você»; где по-русски обращаются ко всем, — «vocês» или фраза без
  глагола («Todos a bordo»). Повелительное — на -e: Pegue, Coloque, Toque, Segure, Cave, Fique.
- Род игрока не угадываем: «Que bom que você voltou!», а не «Bem-vindo»; «meu bem» вместо
  «внучек»; «Valeu!» вместо «Obrigado/Obrigada» в готовых фразах чата.
- Кавычки — “…”, как в бразильских книгах; дробь — с запятой: «1,5», «0,2 · 0,5 · 1 · 2 s».
- Слово по числу — две формы, и 0 идёт с единственным (`nplurals=2; plural=(n > 1)`, как в
  CLDR): «0 viagem», «1 viagem», «2 viagens», «21 viagens». Рыбки: «1 peixe», «5 peixes».
- Названия предметов — с заглавной только первое слово: «Lingote de cobre», «Pétala magenta».
- Цвета дуг, лучей и ниток — мужского рода (arco, raio, fio): vermelho, verde, azul, amarelo,
  celeste, magenta (пурпурный), branco, arco-íris; к лепесткам (pétalas) — женского: vermelhas,
  amarelas, brancas. «Молния» — relâmpago: raio занят лучом.
- Края в письмах почты — с предлогом, слитым с артиклем («de Murgrad», «da Terra da Lava», «das
  Montanhas», «do mundo “…”»), поэтому шаблон — «Carta %s: “%s”»; в заказах — с артиклем («a Terra
  da Lava», «as Montanhas»): «Pedido para %s».
- Строки телефона. Слова действия (`HUD.ACTION_WORDS`): cave, toque, segure, fique, espere, fabri,
  raio, vá até, menu. Левая часть пары замен (`HUD.TOUCH_NOTE_WORDS`) стоит в подсказке слово в
  слово: «Plante uma semente (clique direito)», «Coma (clique direito)», «aperte Espaço de novo para
  voar. W — subir, S — mergulhar», «espaço — pular fora», «clique direito num poste com a gôndola»,
  «com a tecla X», «segure W», «mire na água», «(clique direito gira)», «para a porta (clique
  direito)». Правая часть встаёт в середину фразы, поэтому строки вокруг неё — такие, чтобы после
  замены фраза читалась: «Pulso (Q): ela fica atordoada.» → «O botão “pulso”: ela fica atordoada.»
- Заметки о предметах — в русских пределах длины (80, 60 и 90 знаков): их меряет `i18n_langs`.
- Подсказку дуги ядра плашка узнаёт по « Arco »: шаблон «O Arco {arc}: {how}» — «O Arco Vermelho: …».

| По-русски | Português | Заметка |
|---|---|---|
| Мур-Глитч, Мурра, Мурград | Mur-Glitch, Murra, Murgrad | |
| Снег; Грибной лес, Горы, Адский край, Город котиков | Neve; Floresta de Cogumelos, Montanhas, Terra da Lava, Cidade dos Gatos | края; Neve — без артикля |
| Первый рейс Мурграда | O primeiro voo de Murgrad | кампания |
| котик; котёнок | gatinho; filhote | |
| котолёт | gatocóptero | |
| рыбки | peixe, peixes | монеты игры |
| тени; налёт; двойник | sombras; ataque; sósia | |
| Радужное ядро; дуга; луч | Núcleo Arco-Íris; arco; raio | |
| горелка, смеситель, коллектор, огонёк | queimador, misturador, coletor, brasa | |
| чертёж, схема; тетрадь схем | projeto; caderno de projetos | |
| журнал; вкладка «Дневник»; «Находки»; «Хозяйство» | diário; «Páginas»; «Achados»; «Fazenda» | |
| смена; забег; хост | dia; partida; anfitrião | |
| ярмарка: вражда, вызвать, налёт на копилку, флажок, дело, место | feira: duelo, desafiar, saque, bandeira, atividade, posição | налёт теней — ataque, налёт на копилку — saque («Permitir saques»); дела — Lago, Barraca, Correio; итог «Мир» — Paz; смена ярмарки — turno; проба — teste; работник — trabalhador |
| жители; ратуша; поручение города; задание жителя | moradores; prefeitura; missão; tarefa | |
| копилка, прилавок, прокат, канатка | cofrinho, barraca, aluguel, teleférico | |
| ящик заказа; ящик червя | caixa de pedidos; caixa da minhoca | |
| нора, кормушка, лакомство, рейс | toca, comedouro, petisco, viagem | червь — minhoca |
| хотбар; рюкзак; сундук; клетка | barra rápida; mochila; baú; quadrado | |
| ателье; нашивка; нитка света; нитки | Ateliê; emblema; fio de luz; linha | |
| мастерская; верстак; работник; мастер | oficina; bancada; trabalhador; artesão | |
| Девять жизней | Nove vidas | подарок рассвета |
| Бабушка Мурлыка, Рыжик, Мятка, Зелёнчик, Уголёк | Vovó Ronrom, Canela, Hortelã, Verdinho, Carvãozinho | |
| Ива, Тиша; Звездочёт, Звёздочка | Salgueiro, Psiu; a Astrônoma, Estrelinha | Звёздочка — она |
| Большой Мур, Радужный кот, Крылатая кошка | Grande Mur, Gato Arco-Íris, Gata Alada | |
| пыхтуны; Первая семёрка | bufadores; os Primeiros Sete | |

Заводной котик (gatinho de corda): команды — passo, vire, suba, desça, espere, pegue, solte, pinte,
ponha, cave, chute; блоки — repita, enquanto, se, senão, fim. Пульт — console, лента — fita,
перфокарта — cartão, кнопки — INICIAR, PARAR, AO INÍCIO, «БЕРЁТ» — LEVA. «За один пуск» — «de uma
vez só». В кнопки «cartões» и «qualquer um» не входят: кнопка «карты» — «fichas», образец «любое» —
«tudo» («LEVA: TUDO»), «В МИР» — «AO MUNDO». Причины отказа в плашке — короткие, без глагола:
«console longe», «baú vazio», «sem lugar», «nada à frente». На табло курорта скорость — «VEL.».

## Как пишем по-индонезийски

Перевод — `i18n/id.po` (этап Л4в, [#830](https://github.com/grikirster-stack/glitch-core/issues/830)).
Пока его не вычитал носитель языка, в `i18n/languages.json` у индонезийского `ready: false`:
выбрать его можно в «Настройках», сам он не включается.

- Обращение — «kamu» и «-mu» (Ranselmu penuh), как в детских книгах и играх; повелительное — основой
  глагола, без «-lah»: Pasang, Ambil, Tekan, Ketuk, Tahan, Gali. Ко всем — без местоимения: «Semua naik».
- Рода нет: «ia» / «dia» — и кот, и кошка, поэтому формы {~|а} лора сходятся в одну.
- Множественного числа нет: слово по числу — одна форма на все числа (`nplurals=1; plural=0`):
  «1 perjalanan», «21 perjalanan»; рыбки — «ikan». Повтор слова («anak-anak kucing») — только где по
  смыслу важно «много».
- Кавычки — “…”; дробь — с запятой: «1,5», «0,2 · 0,5 · 1 · 2 dtk»; секунды — «dtk», скорость — «km/jam».
- Названия предметов — с заглавной только первое слово: «Batang tembaga», «Kelopak ungu».
- Прилагательное стоит после слова: «sinar merah», «Busur Merah». Поэтому «дуга» в подсказке ядра —
  первое слово («Busur {arc}: {how}»), и плашка ищет метку « Busur », поставив перед строкой пробел
  (`HUD.is_core_arc_hint`).
- Строки телефона. Слова действия (`HUD.ACTION_WORDS`): gali, ketuk, tahan, tetap, lewati, buat, sinar,
  pergi, menu. Левая часть пары замен (`HUD.TOUCH_NOTE_WORDS`) стоит в подсказке слово в слово:
  «Tanam biji (klik kanan)», «Makan (klik kanan)», «tekan spasi lagi untuk terbang. W — naik, S —
  menukik», «Spasi di udara», «spasi — lompat keluar», «klik kanan gondola di tiang», «Denyut (Q)»,
  «dengan tombol X», «tahan W», «(klik kanan memutar)», «Klik kanan lampu kedip», «(klik kanan —
  arah)», «ke pintu (klik kanan)». Кнопки телефона — одно слово: lompat, terbang, waktu, jurnal,
  ambil, denyut, roket, bangun, lari, obrolan, gali, ransel.
- Заметки о предметах — в русских пределах длины (80, 60 и 90 знаков): их меряет `i18n_langs`.
  «Потолок» — «plafon»: короче, чем «langit-langit».

| По-русски | Bahasa Indonesia | Заметка |
|---|---|---|
| Мур-Глитч, Мурград | Mur-Glitch, Murgrad | |
| Снег; Грибной лес, Горы, Адский край, Город котиков | Salju; Hutan jamur, Pegunungan, Negeri Lava, Kota Kucing | края |
| котик; котёнок | kucing; anak kucing | |
| котолёт; трюм; склад | kucingkopter; palka; gudang | |
| рыбки | ikan | монеты игры |
| тени; налёт; двойник | bayangan; serbuan; kembaran | |
| Радужное ядро; дуга; луч | Inti Pelangi; busur; sinar | |
| горелка, смеситель, коллектор, огонёк | pembakar, pencampur, pengumpul, bara | |
| чертёж, схема; тетрадь схем; схема на лучах | rancangan; buku rancangan; rangkaian | призрак схемы — hantu |
| журнал; вкладки «Дневник», «Находки», «Хозяйство» | jurnal; «Buku harian», «Temuan», «Kebun» | |
| смена; забег; хост | hari; permainan; tuan rumah | |
| жители; ратуша; поручение города; задание жителя | warga; balai kota; misi; tugas | |
| копилка, прилавок, прокат, канатка | celengan, lapak, penyewaan, kereta gantung | опора — tiang, трос — kabel |
| ярмарка: вражда, вызвать, налёт, флажок, дело, место | bazar: duel, tantang, serbuan, bendera, kegiatan, peringkat | ярмарка — bazar, не pekan raya; двор и хозяйство — kebun, как вкладка журнала; продавец — penjaga lapak; дела — Kolam, Lapak, Pos; итог «Мир» — Damai; смена ярмарки — giliran; keahlian — это навык, для дела ярмарки его не берём |
| ящик заказа; ящик червя | kotak pesanan; kotak cacing | |
| нора, кормушка, лакомство, рейс | liang, tempat makan, camilan, perjalanan | червь — cacing |
| хотбар; рюкзак; сундук; клетка | bilah cepat; ransel; peti; petak | |
| ателье; нашивка; нитка света | butik; lencana; benang cahaya | |
| мастерская; верстак; работник; мастер | bengkel; meja kerja; pekerja; perajin | |
| котёл; зелье; дар | kuali; ramuan; hadiah | |
| Девять жизней | Sembilan nyawa | подарок рассвета |
| Бабушка Мурлыка, Рыжик, Мятка, Зелёнчик, Уголёк | Nenek Dengkur, Oren, Mint, Ijo, Arang | «внучек» — «Nak» |
| Ива, Тиша; Звездочёт, Звёздочка | Dedalu, Senyap; Astronom, Bintang Kecil | |
| Большой Мур, Радужный кот, Крылатая кошка | Mur Besar, Kucing Pelangi, Kucing Bersayap | |
| пыхтуны; Первая семёрка; позывной | pendengus; Tujuh Pertama; kode panggil | |
| «Мур!» | «Mrr!» | |

Заводной котик (kucing mekanis): команды — langkah, putar, tunggu, naik, turun, ambil, taruh, cat,
pasang, gali, tendang; блоки — ulangi, selama, jika, jika tidak, selesai. Пульт — konsol, лента — pita,
перфокарта — kartu, кнопки — JALAN, BERHENTI, KE AWAL, «БЕРЁТ» — BAWA, «В МИР» — KE DUNIA. «За один
пуск» — «sekali jalan». Причины отказа в плашке — короткие: «tak bisa digali», «depan kosong», «jauh
dari konsol», «peti kosong». Хвост плашки ПК — « · [X] — ambil», кнопка телефона — «Ambil».

## Как пишем по-турецки

Перевод — `i18n/tr.po` (этап Л4г, [#830](https://github.com/grikirster-stack/glitch-core/issues/830)).
Пока его не вычитал носитель языка, в `i18n/languages.json` у турецкого `ready: false`:
выбрать его можно в «Настройках», сам он не включается.

- Обращение — «sen» (Çantan dolu), повелительное — основой глагола: Koy, Al, Bas, Dokun, Tut, Kaz. Ко
  всем — без местоимения: «Herkes içeri».
- Рода нет: «o» — и кот, и кошка, поэтому формы {~|а} лора сходятся в одну.
- После числа существительное не меняется: «1 sefer», «5 sefer», «3 kalp». В каталоге две формы
  (`nplurals=2; plural=(n != 1)`, как в CLDR), и обе одинаковые.
- Падеж приклеивается к слову: «Kar'a», «Murgrad'da». К тому, что подставляет игра (ник, место,
  тоннель, мир), окончание не клеим — строим фразу вокруг: «{имя_р} adlı kedinin …», «{место}
  noktasında», «{тоннель} tarafına», «“%s” dünyasına», «{имя_т} ile». К названию из каталога —
  можно, через апостроф: «Lav Diyarı'nda», «Kedi Şehri'nin».
- Две пары «i»: i — İ и ı — I. Регистр показанного текста код меняет через `Tr.upper`, `Tr.lower`
  и `Tr.cap`, не через `to_upper()` и `to_lower()`: «sipariş kutusu» — «SİPARİŞ KUTUSU», «Işık zinciri»
  посреди фразы — «ışık zinciri».
- Кавычки — “…”; дробь — с запятой: «1,5»; процент — знаком перед числом: «%35» (в строке с
  подстановкой — «%%%d»: «Yazı boyutu: %%%d» на кнопке «Размер надписей»); секунды — «sn», минуты —
  «dk», часы — «sa», скорость — «km/sa».
- Названия предметов — с заглавной только первое слово: «Bakır külçe», «Turkuaz taç yaprağı».
  Голубой — «turkuaz»: одно слово, и это смесь зелёного с синим, как в игре; синий — «mavi».
- Строки, из которых игра делает имя файла (название сохранения «Прежний мир», файл для друга), —
  латиницей без надстрочных знаков: «Eski oyun», «dunya_%d_gun_%d» (`Save._file_name` пропускает
  только латиницу, кириллицу и цифры).
- Строки телефона. Слова действия (`HUD.ACTION_WORDS`): kaz, dokun, tut, dur, bekle, yap, ışın, git,
  menü. Левая часть пары замен (`HUD.TOUCH_NOTE_WORDS`) стоит в подсказке слово в слово: «Tohum ek
  (sağ tık)», «Ye (sağ tık)», «boşluğa bir daha bas — uçarsın. W — yukarı, S — dalış», «Havada
  Boşluk», «boşluk — dışarı atla», «gondolla direğe sağ tık», «Darbe (Q)», «X tuşuyla», «W'yi basılı
  tut», «(sağ tık çevirir)», «Flaşöre sağ tık», «(sağ tık — yön)», «kapıya doğru (sağ tık)». Кнопки
  телефона — одно слово: zıpla, uç, zaman, defter, al, darbe, roket, inşa, koş, sohbet, çanta.
- Заметки о предметах — в русских пределах длины (80, 60 и 90 знаков): их меряет `i18n_langs`.

| По-русски | Türkçe | Заметка |
|---|---|---|
| Мур-Глитч, Мурград | Mur-Glitch, Murgrad | |
| Снег; Грибной лес, Горы, Адский край, Город котиков; Дюны | Kar; Mantar ormanı, Dağlar, Lav Diyarı, Kedi Şehri; Kumullar | край — diyar |
| котик; котёнок | kedi; yavru kedi | |
| котолёт; трюм; склад | kedikopter; ambar; depo | доска склада — depo panosu |
| рыбки | balık | монеты игры |
| тени; налёт; двойник | gölgeler; baskın; ikiz | |
| Радужное ядро; дуга; луч | Gökkuşağı Çekirdeği; yay; ışın | «{arc} yay: {how}» |
| горелка, смеситель, коллектор, огонёк | yakıcı, karıştırıcı, toplayıcı, kor | маяк — deniz feneri |
| чертёж, схема; тетрадь схем; схема на лучах | plan; plan defteri; devre | призрак схемы — hayalet |
| журнал; вкладки «Дневник», «Находки», «Хозяйство» | defter; «Sayfalar», «Bulunanlar», «Çiftlik» | дневник лора — günlük |
| смена; забег; хост | gün; oyun; ev sahibi | |
| жители; горожане; ратуша; поручение | sakinler; kasabalılar; belediye binası; görev | |
| копилка, прилавок, прокат, канатка | kumbara, tezgâh, kiralama, teleferik | опора — direk, трос — halat |
| ярмарка: вражда, вызвать, налёт, флажок, дело, место | panayır: düello, meydan oku, baskın, bayrak, iş, sıra | сторож — bekçi; работник — işçi; зарплата — ücret; дела — Gölet, Tezgâh, Posta; итог «Мир» — Barış; смена ярмарки — vardiya |
| ящик заказа; ящик червя | sipariş kutusu; solucan kutusu | |
| нора, кормушка, лакомство, рейс | yuva, yemlik, atıştırmalık, sefer | червь — solucan |
| хотбар; рюкзак; сундук; клетка | hızlı sıra; çanta; sandık; kare | |
| ателье; нашивка; нитка света | Terzihane; arma; ışık ipliği | |
| мастерская; верстак; работник; мастер | atölye; çalışma masası; işçi; usta | |
| котёл; зелье; дар | kazan; iksir; armağan | |
| Бабушка Мурлыка, Рыжик, Мятка, Зелёнчик, Уголёк | Mırmır Nine, Sarman, Nane, Yeşilcik, Karabaş | «внучек» — «yavrum» |
| Ива, Тиша; Звездочёт, Звёздочка; Бипик | Söğüt, Sus; Astronom, Yıldızcık; Bipçik | |
| Большой Мур, Радужный кот, Крылатая кошка | Koca Mır, Gökkuşağı Kedisi, Kanatlı Kedi | |
| пыхтуны; Первая семёрка; позывной | püfler; İlk Yedi; çağrı adı | |
| «Мур!»; Глюк | «Mır!»; Glitch | |

Заводной котик (kurmalı kedi): команды — adım, dön, bekle, yukarı, aşağı, al, koy, boya, kur, kaz,
tekmele; блоки — tekrarla, sürece, eğer, değilse, son. Пульт — konsol, лента — şerit, перфокарта —
kart, кнопки — BAŞLAT, DUR, BAŞA, «БЕРЁТ» — ALIR, «В МИР» — DÜNYAYA. «Не могу» — «yapamam», «не понимаю» —
«anlamadım», «за один пуск» — «tek çalıştırmada». Хвост плашки ПК — « · [X] — al», кнопка телефона — «Al».
