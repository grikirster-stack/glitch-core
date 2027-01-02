//! Книги писем Первой семёрки, в которые можно войти (docs/adr/0039-answer-me.md, шестьдесят четвёртый проход). Письмо — это
//! маленькая глава минуты на три: котик становится тем, кто его написал, и делает ровно то, о чём в нём сказано. В Godot такого
//! нет. Сами письма лежат в [`crate::lore`].

use super::{
    Book, Chapter, Device, Episode, Spot,
    Station::{self, *},
};

/// Книга письма. `None` — это глава кампании.
pub(super) fn book(chapter: Chapter) -> Option<&'static Book> {
    Some(match chapter {
        Chapter::Blink => &BLINK,
        Chapter::Tea => &TEA,
        _ => return None,
    })
}

/// Что говорит рассказчик, когда дело на сцене письма сделано.
pub(super) fn after(station: Station) -> &'static str {
    match station {
        Tower => "Маяк стоит! Его видно на весь Снег.",
        Lantern => "Лампа горит. Теперь ею можно мигать.",
        Flash => "Точь-в-точь как стучат снизу! Подождём ответа.",
        Glint => "Вот тут! Светится прямо из-под сугроба.",
        Crust => "Тёплый свет — и стук: тук, тук, ту-у-ук. Тебе отвечают!",
        Herbs => "Ромашка, мята и земляничный лист. Пахнет летом!",
        Kettle => "Чай готов. Чашек две: вдруг кто-то зайдёт?",
        Sip => "Чай — мимо, а ей всё равно понравилось!",
        Mirror => "Ты прыг — и она прыг. Ты бегом — и она бегом!",
        _ => "",
    }
}

static BLINK: Book = Book {
    title: "Письмо из Снега",
    brief: "Фонарщик ставит маяк и мигает в темноту. Ответит ли ему кто-нибудь?",
    teaches: "азбука вспышек: два коротких и один длинный",
    minutes: 3,
    outro: "Фонарщику ответили! Только не с неба, а из-под снега.",
    spots: &[
        Spot {
            station: Tower,
            x: 13,
            height: 0,
            device: Device::Act,
            label: "Построй маяк",
            text: "Всё для маяка уже на горке. Нажми E — поставишь одну часть, ещё раз — следующую.",
            needs: &[],
        },
        Spot {
            station: Lantern,
            x: 13,
            height: 0,
            device: Device::Act,
            label: "Зажги лампу",
            text: "Лампа наверху, а верёвка от неё — внизу. Дёрни!",
            needs: &[&[Tower]],
        },
        Spot {
            station: Flash,
            x: 13,
            height: 0,
            device: Device::Act,
            label: "Помигай: тук, тук, ту-у-ук",
            text: "Держишь E — маяк светит, отпустишь — гаснет. Два раза коротко и один раз долго.",
            needs: &[],
        },
        Spot {
            station: Glint,
            x: -22,
            height: 0,
            device: Device::Bare,
            label: "Найди, где светится",
            text: "Небо молчит. А под снегом кто-то мигает в ответ! Иди туда.",
            needs: &[],
        },
        Spot {
            station: Crust,
            x: -22,
            height: 0,
            device: Device::Bare,
            label: "Раскопай сугроб",
            text: "Светится прямо под этим сугробом. Раскопай его лапами.",
            needs: &[&[Glint]],
        },
        Spot {
            station: Hush,
            x: -22,
            height: 0,
            device: Device::Bare,
            label: "Слушай",
            text: "Тс-с… Не с неба, а из-под снега!",
            needs: &[&[Crust]],
        },
    ],
    episodes: &[
        Episode {
            title: "Маяк в снегу",
            line: "Ночь, тишина, а снизу опять стучат. Поставь маяк — и ответь!",
            tasks: &[&[Tower], &[Lantern]],
        },
        Episode {
            title: "Мигаю в ответ",
            line: "Помигай тому, кто стучит: он ведь ждёт.",
            tasks: &[&[Flash]],
        },
        Episode {
            title: "Мне ответили!",
            line: "Тихо… С неба никто не мигает. А под снегом?",
            tasks: &[&[Glint], &[Crust], &[Hush]],
        },
    ],
};

static TEA: Book = Book {
    title: "Письмо из Грибного леса",
    brief: "На чай к лекарю зашла тень. Чем её угостить и как её зовут?",
    teaches: "как подружиться с тем, кто всё повторяет",
    minutes: 3,
    outro: "Тень только повторяет. Своего имени у неё нет.",
    spots: &[
        Spot {
            station: Herbs,
            x: -12,
            height: 0,
            device: Device::Bare,
            label: "Собери травы для чая",
            text: "Травы светятся, их видно издалека. Пробеги по ним — и они в сумке.",
            needs: &[],
        },
        Spot {
            station: Kettle,
            x: 12,
            height: 0,
            device: Device::Act,
            label: "Завари чай",
            text: "Чайник уже на огне. Подойди и нажми E.",
            needs: &[&[Herbs]],
        },
        Spot {
            station: Sip,
            x: 3,
            height: 0,
            device: Device::Act,
            label: "Покажи, как пьют чай",
            text: "Тень села напротив и смотрит на тебя. Отпей из чашки — и подожди.",
            needs: &[],
        },
        Spot {
            station: Mirror,
            x: 3,
            height: 0,
            device: Device::Bare,
            label: "Попрыгай вместе с тенью",
            text: "Она повторяет за тобой всё-всё! Побегай и попрыгай.",
            needs: &[&[Sip]],
        },
        Spot {
            station: Riddle,
            x: 3,
            height: 0,
            device: Device::Act,
            label: "Спроси, как её зовут",
            text: "Вернись к столу и спроси. А потом ещё раз.",
            needs: &[],
        },
        Spot {
            station: Hush,
            x: 3,
            height: 0,
            device: Device::Bare,
            label: "Слушай",
            text: "Повторяет! Выходит, своего имени у теней нет.",
            needs: &[&[Riddle]],
        },
    ],
    episodes: &[
        Episode {
            title: "Чай из трав",
            line: "Тихий вечер в Грибном лесу. Самое время для чая!",
            tasks: &[&[Herbs], &[Kettle]],
        },
        Episode {
            title: "Гостья",
            line: "Кто-то идёт на запах чая… Это тень! И совсем не страшная.",
            tasks: &[&[Sip], &[Mirror]],
        },
        Episode {
            title: "Как тебя зовут?",
            line: "Гостью пора звать по имени. А какое оно у неё?",
            tasks: &[&[Riddle], &[Hush]],
        },
    ],
};
