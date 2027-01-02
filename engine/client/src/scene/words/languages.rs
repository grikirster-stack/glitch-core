//! Всё, что говорят вещи и постройки, переведено. Строки берём у тех же функций, что и экран, а слова, для которых
//! нужен целый двор, записаны здесь такими, какими он их показывает.
use super::*;
use crate::{
    scene::{
        party::tests::hop::{port, WORLDS},
        tests::terrace,
    },
    screen::Device,
    tr::Lang,
};
use mur_glitch_core::{
    catalog::Form,
    hero::Plume,
    terrain::Biome,
    world::{Best, Haven, Lift, RainbowEvent, Shut, Snag},
    worm::Breed,
};

const FORMS: [Form; 8] = [
    Form::Mouse,
    Form::Salamander,
    Form::Penguin,
    Form::Mole,
    Form::Snail,
    Form::Ball,
    Form::Squirrel,
    Form::Lizard,
];

/// Проверить строки на всех языках: ни одной русской буквы остаться не должно.
fn check(lines: impl IntoIterator<Item = String>) {
    let is_russian = |line: &str| line.chars().any(|ch| matches!(ch, 'А'..='я' | 'Ё' | 'ё'));
    let mut left = Vec::new();
    for line in lines {
        for code in ["en", "es", "pt", "id", "tr"] {
            let shown = Lang::from_code(code).say(&line);
            if shown.as_deref().is_none_or(is_russian) {
                left.push(format!("{code}: {line} → {shown:?}"));
            }
        }
    }
    assert!(left.is_empty(), "{}", left.join("\n"));
}

#[test]
fn potions_and_flasks_speak_every_language() {
    let mut lines: Vec<String> = vec![potions::sand(9.), flasks::filled()];
    for touch in [false, true] {
        lines.extend(FORMS.map(|form| potions::drink(form, touch)));
        lines.extend(FORMS.map(|form| potions::beast(form, 9., touch)));
        lines.extend([false, true].map(|has_potion| flasks::throw(has_potion, touch)));
        lines.push(flasks::fill(touch).into());
    }
    for head in FORMS {
        let bodies = FORMS.into_iter().filter(|&body| body != head);
        lines.extend(bodies.map(|body| potions::blend(body, head, 9.)));
    }
    lines.extend(FORMS.map(|form| potions::stuck(form).into()));
    let refusals = [Refusal::Lava, Refusal::NotWater, Refusal::Shallow];
    lines.extend(refusals.map(|why| flasks::refusal(why).into()));
    let world = &mut terrace().world;
    for rock in [Item::CLAY, Item::SAND, Item::SNOW, Item::STONE] {
        lines.push(flasks::cure(world, rock, false));
    }
    check(lines);
}

#[test]
fn slopes_wings_and_birds_speak_every_language() {
    let mut lines: Vec<String> = vec![
        ski::eased(12),
        ski::best(Best::Jump(12)),
        ski::best(Best::Speed(40)),
        ski::status(&terrace().world),
        "Прыжок 12 м, Mia. Скорость 40 км/ч, Leo".into(),
        "Прыжок 12 м, скорость 40 км/ч: Mia".into(),
        wings::RECIPE.into(),
    ];
    for touch in [false, true] {
        lines.extend([ski::slide(touch), ski::roof(touch)].map(Into::into));
        lines.extend([wings::unfurl(touch), wings::first_wings(touch)].map(Into::into));
        lines.extend([birds::how(touch), birds::wave(touch), birds::net(touch)].map(Into::into));
        for has in [false, true] {
            let words = [
                wings::steer(has, touch),
                wings::launch(has, touch),
                wings::first_rocket(has, touch),
            ];
            lines.extend(words.map(Into::into));
            let gears = [
                None,
                Some(Item::SLED),
                Some(Item::SKIS),
                Some(Item::SNOWBOARD),
            ];
            lines.extend(gears.map(|gear| ski::launched(gear, has, touch)));
        }
    }
    lines.extend([Item::SLED, Item::SKIS, Item::SNOWBOARD].map(|gear| ski::find_snow(gear).into()));
    for land in Biome::ALL {
        lines.push(birds::netted(land));
        let name = mur_glitch_core::bird::name(land);
        lines.push(format!("В птичьем альбоме новая птичка: {name}, 3 из 8"));
        let land = crate::title::land_key(land);
        lines.push(format!("В книге рецептов новый край: {land}, 3 из 8"));
    }
    let known = [
        birds::FLOCK,
        birds::WINGS,
        birds::FEATHER,
        birds::ALBUM,
        birds::SOILED,
        birds::RINSED,
    ];
    lines.extend(known.map(Into::into));
    for device in [Device::Keys, Device::Touch, Device::Gamepad] {
        let plumes = [Plume::Waved, Plume::Spent, Plume::Floats];
        lines.extend(plumes.map(|plume| birds::plume(plume, device).into()));
    }
    check(lines);
}

#[test]
fn charges_and_the_core_speak_every_language() {
    let world = &terrace().world;
    let mut lines: Vec<String> = vec![
        blast::SNUFFED.into(),
        blast::BURNS.into(),
        blast::placed(false).into(),
        blast::placed(true).into(),
        blast::cushioned(12),
        rainbow::countdown(65.),
        rainbow::status(world),
        rainbow::help(world),
        // Заряд и ядро посреди дела.
        "Фитиль горит: 5 с".into(),
        "Взрыв через 6 с. Фитиль зажжёт и луч".into(),
        "Осторожно: волна до 61 клеток. Взрыв через 12 с".into(),
        "Фитиль горит! Отбеги: взрыв через 6 с".into(),
        "Фитиль горит! Взрыв через 6 с".into(),
        "Отсчёт идёт: держись у ядра".into(),
        "Радужное ядро: горят все дуги".into(),
        "Дуг 2 из 6. Дальше синяя: загрузи в горелку кристалл и направь луч в ядро. Кристаллы копают в глубине.".into(),
    ];
    let havens = [Haven::Homes, Haven::Tree, Haven::Yard];
    lines.extend(havens.map(|haven| blast::refusal(world, haven)));
    let events = [
        RainbowEvent::Launched,
        RainbowEvent::Left(30),
        RainbowEvent::Sent(1),
        RainbowEvent::Sent(2),
        RainbowEvent::CatOut,
        RainbowEvent::CatHome,
        RainbowEvent::CatReady,
    ];
    lines.extend(events.map(rainbow::event));
    let arcs = mur_glitch_core::world::ARCS;
    lines.extend(arcs.map(|color| rainbow::event(RainbowEvent::Lit(color, 2))));
    check(lines);
}

#[test]
fn the_cable_the_ball_and_the_fountain_speak_every_language() {
    let mut lines: Vec<String> = Vec::new();
    let snags = [
        Snag::Tied,
        Snag::Full,
        Snag::Looped,
        Snag::Far,
        Snag::Blocked,
    ];
    let lifts = [
        Lift::Boarded,
        Lift::Moving,
        Lift::Called,
        Lift::Bare,
        Lift::Empty,
        Lift::Roped(12, false),
        Lift::Roped(12, true),
        Lift::Loose(None),
        Lift::NoRope,
        Lift::Hung(false),
        Lift::Hung(true),
        Lift::Boxed,
        Lift::NoPylon,
        Lift::Far,
        Lift::Taken,
        Lift::Ridden,
    ];
    let lifts = lifts
        .into_iter()
        .chain(snags.map(|snag| Lift::Loose(Some(snag))));
    for lift in lifts {
        lines.extend([false, true].map(|rides| cable::lift(lift, rides)));
    }
    for (one, two) in [(false, false), (false, true), (true, false), (true, true)] {
        lines.push(balls::throw(one, two).into());
        lines.push(fountain::hint(one, two).into());
        lines.push(balls::take(one).into());
    }
    let yard = [
        balls::STUCK,
        "Ворота · забито 3",
        "Кольцо · попаданий 3",
        "Опора без каната",
        "Канат готов: повесь у опоры гондолу",
        "Груз: камень ×3",
        "Луч в опоре: гондола ходит сама",
        "Гондола. E - сесть",
        "Гондола едет, подожди её у опоры",
        "E - выйти, прыжок - выпрыгнуть",
        "E - выйти, пробел - выпрыгнуть",
        "Гондола едет. Прыжок - выпрыгнуть",
        "Гондола едет. Пробел - выпрыгнуть",
    ];
    lines.extend(yard.map(Into::into));
    check(lines);
}

/// Дело клавиши E стоит на плашке по-разному: в одиночку, с «забрать», с «повернуть» и с именем постройки.
#[test]
fn every_deed_of_a_plate_speaks_every_language() {
    let deeds = [
        "вложить копилку: зона шире",
        "положить рыбки",
        "забрать рыбок",
        "спросить",
        "отдать",
        "что возить",
        "выбрать образец",
        "сделать образцом",
        "возить всё подряд",
        "возить только это",
        "погладить",
        "тянуть",
        "покормить рыбу: вырастет быстрее",
        "выпустить двух рыбок из копилки",
        "закинуть удочку",
        "натянуть канат",
        "сесть в гондолу",
        "позвать гондолу",
        "потушить",
        "поджечь",
        "что делать",
        "держать 3 с, запустить сигнал",
        "заложить",
        "заложить ещё",
        "положить дар",
        "чинить",
    ];
    let plates = |deed: &str| {
        [
            format!("E - {deed}"),
            format!("E - {deed}, X - забрать"),
            format!("Тележка. E - {deed}, ПКМ - повернуть, X - забрать"),
            format!("Забрать: Тележка. E - {deed}"),
        ]
    };
    let mut lines: Vec<String> = deeds.into_iter().flat_map(plates).collect();
    let yard = [
        "Просят: камень × 8",
        "В почтовом ящике 1 рыбка",
        "В почтовом ящике 3 рыбки",
        "В почтовом ящике 12 рыбок",
        "Нота СОЛЬ",
        "Нота СОЛЬ. Песенка «Мур-ви-лу»: ДО-РЕ-МИ",
        "Спеть «Мур-ви-лу» · Озеро",
        "Тапни призрак: Горелка",
        "ПКМ — поставить по схеме: Горелка",
    ];
    lines.extend(yard.map(Into::into));
    check(lines);
}

/// Подсказки котику под лапой: лиана и уступ, вода, ниндзя, батут, полёт, друзья, карточка «Сейчас» на геймпаде.
#[test]
fn words_under_the_paw_speak_every_language() {
    let lines = [
        "W и S - лезть по лиане, пробел - спрыгнуть",
        "Джойстик вверх и вниз - лезть, прыжок - спрыгнуть",
        "S - спрыгнуть ниже, держи W - выше",
        "Джойстик вниз - спрыгнуть ниже, вверх - выше",
        "Держи W - запрыгнуть на уступ",
        "Держи джойстик вверх - запрыгнуть на уступ",
        "E - поймать рачка",
        "E - поймать рыбку",
        "ПКМ по воде - зачерпнуть ведро",
        "Тап по воде - зачерпнуть ведро",
        "ПКМ - вылить воду",
        "Тап - вылить воду",
        "ПКМ по своему пруду - выпустить рыбку",
        "Тап по своему пруду - выпустить рыбку",
        "Мур сердится! Возьми вишню, яблоко или кокос - и E",
        "Пришли котики-ниндзя клана Тени — они забыли свои имена! Тапни, когда летит звёздочка: она полетит обратно и расколдует котика",
        "Пришли котики-ниндзя клана Тени — они забыли свои имена! Нажми на летящую звёздочку: она полетит обратно и расколдует котика",
        "Ниндзя рядом! Тап, когда летит звёздочка, её отобьёт",
        "Ниндзя рядом! ЛКМ по звёздочке её отобьёт",
        "Тап - бросить звёздочку, целься во врага",
        "ПКМ - бросить звёздочку в ниндзя или в тень",
        "Новый рекорд батута: 22 клетки! Прошлый — 9.",
        "Новый рекорд батута: 22 клетки! Прошлый — 9. Чем толще резина, тем выше подбросит.",
        "Полёт! Вверх и вниз — джойстиком. «Полёт» ещё раз — на землю.",
        "Полёт! Вверх и вниз — W и S. Прыжок дважды — на землю.",
        "Полёт! Вверх и вниз — левым стиком. Дважды A — на землю.",
        "T - сказать друзьям",
        "Сказать друзьям: пауза, «Друзья»",
        "Сказать друзьям: кнопка «чат»",
        "Мир открыт. Друзья жмут «Играть вместе»",
        "Хозяин мира пропал. Ждём ещё 20 с",
        "Сервер пропал. Ждём ещё 20 с",
        "Mia теперь играет с тобой",
        "Mia выходит из игры",
        "Не удалось сохранить нитку света. Лепестки остались в рюкзаке.",
        "Счёт показа не записался. При сохранении попробую ещё раз.",
        "Щёлкай по ней — бей лапой",
        "Бей лапой: RT",
        "Открой рюкзак (Y)",
    ];
    check(lines.map(Into::into));
}

/// Прогнал котика от мешка — и спит до рассвета. В каждом краю червь свой.
#[test]
fn a_worm_goes_to_bed_in_every_language() {
    let names = Biome::ALL.map(|land| Breed::of(land).name);
    let goes = |name| format!("{name} уполз спать до рассвета: за мешком можно идти спокойно.");
    check(names.map(goes));
}

/// Двор говорит своими словами: удочка, копилка, прилавок, ярмарка. Имена друзей не переводят, поэтому здесь они
/// латиницей.
#[test]
fn the_yard_speaks_every_language() {
    let lines = [
        "Жди: поплавок нырнёт — тяни",
        "Клюёт!",
        "Рыбы нет",
        "Копилка, уровень 2. Зона — 24 шага",
        "Копилка самая большая: зона — 40 шагов",
        "Копилка полна: 30 рыбок, на 3 смены",
        "В копилке 0 из 30, работников нет",
        "В копилке 5 из 30, на 3 смены",
        "В копилке 5 из 30, на смену мало",
        "Рыбак придёт сам — на рассвете.",
        "Тень бросила рыбки: 3 рыбки — тебе в кошелёк.",
        "Ночью тени унесли из копилки 3 рыбки. Замок не дал взять больше.",
        "Утром пришёл котик: «Мур! Помогу?» Сверчок остался работать: собирает плоды у корзины. Первая смена — даром, дальше — рыбка за смену из копилки. Кто чем занят и где затор — в журнале, вкладка «Хозяйство».",
        "Лапка ждёт покупателей",
        "Сверчок спит до заката. За смену: 5.",
        "Сверчок вышел в ночную смену: белый луч светит на место. Мастер ночью работает даром.",
        "Удочка: рыбачь своими лапами (E) или подожди: на рассвете придёт котик, останется рыбаком и будет носить рыбки в копилку. А пока: вне зон копилок.",
        "встал на команде 3 — сундук полон: загляни в сундук у пульта",
        "Прилавок лежит в рюкзаке",
        "За прилавком Лапка, ждём покупателя",
        "Урожай далеко: 12 клеток, а надо до 8",
        "Что спросят завтра",
        "Забрать рыбки из ящика: 5",
        "Ракета в пути, вернётся на рассвете",
        "Жители теперь знают тебя! В рюкзаке появился рецепт прилавка",
        "E - санки бесплатно",
        "E - лыжи за 1 рыбку",
        "E - сноуборд за 5 рыбок · ПКМ - выбрать",
        "Прокат: лыжи на 5 мин за 3 рыбки — катись с горки!",
        "Достигнут предел прокатов на карте.",
        "Ярмарка · 0 очк. за смену: у удочки нет рыбака. Котик придёт к ней на рассвете — и будет ловить сам.",
        "Пока тебя не было — вражда проиграна · Tim · победы 1–2, по сумме очков 40–52. Флажок — сопернику.",
        "Световой капкан захлопнулся! Ириска откупается: тебе 1 рыбка.",
        "Ночная вылазка! Копилка соседа · Снежок · шагов влево: 12. Снимай рыбок, пока красный замок погас.",
        "Повтори тап — вшить красную нитку (6 лепестков)",
        "Ещё раз ПКМ — вшить радужную нитку (6 лепестков)",
        "Копилка полна: новый улов класть некуда. Поможет схема «Копилка полна» (N).",
        "Копилка полна: новый улов класть некуда. Поможет схема «Копилка полна» (J → «Тетрадь схем»).",
        "В домике схему не поставить: выйди на улицу и открой тетрадь снова.",
        "Моя схема",
        "Моя схема 2",
        "Каменный зуб впору червю 2-го уровня: Бублик подрастёт через 1 рейс.",
        "Каменный зуб впору червю 2-го уровня: Бублик подрастёт через 3 рейса.",
        "Каменный зуб впору червю 2-го уровня: Бублик подрастёт через 5 рейсов.",
        "Нора пуста",
        "Мячик подлетел 3 раза подряд!",
        "Мячик подлетел 5 раз подряд!",
        "Рекорд прыжка: 14 м",
        "Рекорд скорости: 53 км/ч",
        "Свой блок 3",
        "Tim: перекличка! G - ответить",
        "Мир котика Tim",
    ];
    check(lines.map(Into::into));
}

/// Почта между мирами: заказ, посылка и плата за неё.
#[test]
fn mail_between_worlds_speaks_every_language() {
    let letters = [
        "Frosty: спасибо! Посылка уже в деле.",
        "Сосед передаёт привет: всё пригодилось.",
        "Иней говорит «Мяу!» — это значит «спасибо».",
        "Твоя посылка уже на месте — прилетай посмотреть!",
    ];
    let letters = letters.map(|letter| {
        format!("Почтовая ракета вернулась: 2 рыбки. Письмо из мира «Snowhill»: «{letter}»")
    });
    let lines = [
        "Миру «Snowhill» нужно: Резиновый блок × 8 — заплатят 2 рыбки, положи в сундук рядом.",
        "Это настоящий мир: посылку получит его сосед.",
        "Это настоящий мир: посылку получит его сосед — Иней.",
        "И ещё пришлют из его излишков: Уголь × 5.",
        "Ракета улетела: Снегу — Бревно × 30, Миру «Snowhill» — Стекло × 8. Вернётся на рассвете с рыбками.",
        "Мир «Snowhill» доплатил за посылку: Уголь × 5. Ищи у почтовой площадки.",
        "Мир «Snowhill» доплатил за посылку рыбками: 1 рыбка — излишка у соседа не нашлось.",
        "Миру «Snowhill»",
        "2 рыбки + Уголь × 5",
        "5 рыбок ▲ + Резиновый блок × 5",
        "Ждут в других мирах:",
        "«Snowhill» — Резиновый блок ×8, Стекло ×20",
        "Это отправляют почтовой ракетой: заказ мира появится на её доске.",
        "Летим в соседний мир. Там ждут: Стекло ×20, Уголь ×5 — это отправляют почтовой ракетой. Летят те, кто в кабине; \
         рюкзак там свой.",
        "Посылки почтой из мира «Snowhill»: Mia — 10",
    ];
    check(lines.map(Into::into).into_iter().chain(letters));
}

/// Рейсы к соседям. Имена миров придумали хозяева серверов: их словарь не знает, и они остаются, какими были.
#[test]
fn flights_between_worlds_speak_every_language() {
    let mut lines: Vec<String> = [
        "Кошелёк не записался — котолёт улетел без тебя",
        "Рейсы",
        "ПОРТ — билет на котолёт",
        "Порт: куда летит котолёт",
        "Порт: билет на котолёт 0/1",
        "Посадка! Это мир «Snowhill».",
        "Рюкзак тут свой: у каждого мира — свои вещи. Рыбки, навыки и наряд — с тобой.",
        "Соседний мир не ответил — котолёт вернулся.",
        "Mia летит в мир «Snowhill».",
        "Гость из мира «Harbour»: Mia!",
        "Летим в мир «Snowhill»…",
        "Возвращаемся в мир «Harbour»…",
        "Садимся…",
        "Котолёт → «Snowhill»",
        "Рейса пока нет",
        "Неси билет в сундук порта",
        "В сундук · Бревно ×4",
        "Отсюда котолёт летает в соседние миры: «Snowhill», «Harbour». Куда — выбирают стрелками на доске склада у котолёта.",
        "БИЛЕТ НЕ НУЖЕН",
        "БИЛЕТ В ТРЮМЕ",
        "ОТДАТЬ БИЛЕТ!",
        "Котолёт порта заправлен. Садись в кабину — и красная кнопка.",
        "Билет — то, что в списке. Клади в сундук у доски: кто принёс, тот и везёт всех, кто в кабине.",
        "Садитесь в кабину — улетят те, кто на борту.",
        "Нужен билет до мира «Snowhill»: положи его в сундук у доски склада и загрузи котолёт.",
        "Билет в трюме! Котолёт летит в мир «Snowhill»: садитесь в кабину — и красная кнопка.",
        "Груз в трюме котолёта! Летим в мир «Snowhill».",
        "Рейс в мир «Snowhill»! Кто в кабине — летит. 10… 9… 8…",
        "Летим в мир «Snowhill»! Билет не нужен.",
        "Летим в мир «Snowhill»! Билет: бревно 0/4.",
        "[E] — другой мир (сейчас — «Snowhill»)",
        "[E] — красная кнопка: летим в мир «Snowhill»!",
        "[E] — другой мир (сейчас — «Дом»)",
        "Котолёт → «Дом»",
        "Бак: 100%. Трюм: груз для «Snowhill». Крепость: 12 — Палатка.",
        "Рейс из мира «Harbour»: Mia",
        "Рейс в мир «Snowhill»: Mia",
        "Трюм пуст. Возьми в лапу то, что повезёшь в другой мир, — и E",
        "Трюм пуст. Возьми в лапу то, что повезёшь в другой мир, — и E у трюма.",
        "[E] — положить в трюм: Бревно ×4",
        "[E] — забрать из трюма: Бревно ×4",
        "[E] — забрать из трюма всё: 2 стопки",
        "В трюме: Бревно ×4. Полетишь в другой мир — груз полетит с тобой.",
        "Трюм полон: 4 стопки. Забери что-нибудь — E с пустой лапой.",
        "Из трюма — всё тебе: 1 стопка.",
        "Рюкзак полон — часть груза осталась в трюме.",
        "Блоки этого мира в других мирах — другие: их в трюм не берут.",
        "Это в другой мир не возят.",
        "Это мир дарит новичкам — отсюда его не вывозят.",
        "В трюме котолёта твой груз: 5 стопок. Зайди в кабину — E у ящика «Трюм».",
    ]
    .map(Into::into)
    .into();
    let whys = [Shut::Asleep, Shut::Updating, Shut::Full, Shut::Silent];
    for why in whys.map(Shut::words) {
        lines.extend([
            format!("мир «Snowhill» сейчас {why} · выбери другой на доске склада"),
            format!("Соседний мир сейчас {why} — рейса пока нет. Выбери другой стрелками или загляни позже."),
            format!("Мир «Snowhill» сейчас {why} — рейса пока нет."),
            format!("Мир «Snowhill» сейчас {why} — котолёт вернулся. Билет остался в трюме."),
            format!("Летим в мир «Snowhill»! Билет не нужен. Сейчас он {why} — рейса пока нет."),
            format!("Летим в мир «Snowhill»! Билет: бревно 0/4. Сейчас он {why} — рейса пока нет."),
            format!("Летим в мир «Snowhill»! Гостинец: яблоко 0/3. Сейчас он {why} — рейса пока нет."),
            format!("Мир «Snowhill» сейчас {why} — котолёт вернулся домой. Гостинец цел."),
        ]);
    }
    let mut world = port(false);
    world.pass_turn(0);
    for _ in WORLDS {
        let to = world.turn_course(1).unwrap();
        lines.push(world.set_course(to).words(&world));
        let [_, about] = world.course_words();
        lines.push(about);
    }
    let latin = |line: String| {
        WORLDS
            .iter()
            .fold(line, |line, name| line.replace(name, "Snowhill"))
    };
    check(lines.into_iter().map(latin));
}
