//! «Играть вместе»: миры друзей рядом, вход по адресу и дорога в чужой мир.
use super::{button, centered, panel, Rect, BORDER, GOLD, INK, LIGHT, MINT, RULES, TEXT};
use crate::{atlas, render::Canvas, text, Action};
use mur_glitch_core::{
    chat::clean,
    world::{GameWorld, Guest, Input},
};
use mur_glitch_net::{
    own_address, parse, End, Found, Next, Refusal, Search, Status, Udp, Visit, Wire,
};
use std::net::SocketAddr;

/// Миров на странице. Дома столько разом и не откроют.
const ROWS: usize = 4;
/// Букв в названии мира.
const TITLE: usize = 48;
const BACK: Rect = (450, 312, 130, 34);
/// Клавиши адреса: по три в ряд.
const DIGITS: [char; 11] = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '.', '0'];

/// Что нажали.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(crate) enum Spot {
    World(usize),
    /// Набрать адрес.
    Address,
    /// Открыть друзьям свой мир.
    Host,
    /// Перечитать правила и согласиться с ними.
    Rules,
    Agree,
    Back,
    Digit(char),
    Erase,
    Go,
}

/// О чём страница просит игру: у неё нет ни профиля, ни миров.
#[derive(Debug, PartialEq)]
pub(crate) enum Plea {
    Close,
    /// Запомнить, что правила прочитаны.
    Agree,
    Host,
    Knock(SocketAddr),
}

#[derive(Default)]
pub(crate) struct Lobby {
    search: Option<Search>,
    /// Пока правил не прочли, на экране только они. Потом их открывают кнопкой.
    pub knows_rules: bool,
    reads_rules: bool,
    /// У какого друга играли в прошлый раз.
    recent: Option<String>,
    /// Адрес, который набирают.
    typed: Option<String>,
    /// Мир, в который стучимся.
    visit: Option<Visit>,
    focus: usize,
    told: String,
    remainder: u32,
}

/// Почему в мир не попали или больше в нём не играем.
fn why(end: End) -> &'static str {
    match end {
        End::Closed => "Хозяин закрыл мир. Твои вещи подождут тебя там",
        End::Silent | End::Refused(Refusal::Gone) => "Хозяин мира не отвечает",
        End::Refused(Refusal::Build) => "У друга другая версия игры. Обновите обе",
        End::Refused(Refusal::Full) => "В этом мире все места заняты",
        End::Refused(Refusal::Same) => "Этот котик уже там играет. Подожди десять секунд",
    }
}

/// Мир для списка: название, край и кто играет. Название придумал кто угодно, а читает ребёнок.
fn words(found: &Found) -> (String, String) {
    let Some(about) = &found.about else {
        return (found.at.ip().to_string(), "другая версия игры".into());
    };
    let place = format!("{}, день {}", atlas::name(about.biome), about.day);
    let who = format!("{} · {} из {}", about.host, about.players, about.seats);
    (clean(&about.title, TITLE).text, format!("{place} · {who}"))
}

impl Lobby {
    /// Открыть страницу и искать миры. С `end` — рассказать, чем кончилась прошлая игра.
    pub fn open(end: Option<End>, recent: Option<String>) -> Self {
        let wire = Udp::anywhere().ok();
        let told = match (end, &wire) {
            (Some(end), _) => why(end),
            (None, None) => "Сети нет. Проверь Wi-Fi",
            (None, Some(_)) => "",
        };
        Self {
            search: wire.map(|wire| Search::new(Box::new(wire))),
            recent,
            told: told.into(),
            ..Self::default()
        }
    }

    fn shows_rules(&self) -> bool {
        !self.knows_rules || self.reads_rules
    }

    pub fn is_typing(&self) -> bool {
        self.typed.is_some()
    }

    fn found(&self) -> Vec<&Found> {
        let found = self.search.as_ref().map(Search::found).unwrap_or_default();
        found.into_iter().take(ROWS).collect()
    }

    /// Все кнопки страницы и их места.
    fn spots(&self) -> Vec<(Spot, Rect, &'static str)> {
        if self.visit.is_some() {
            return vec![(Spot::Back, (255, 250, 130, 34), "Отмена")];
        }
        if self.shows_rules() {
            return vec![
                (Spot::Agree, (60, 312, 180, 34), "Понятно"),
                (Spot::Back, BACK, "Назад"),
            ];
        }
        if self.typed.is_some() {
            let place = |i: usize| (224 + i as i32 % 3 * 66, 126 + i as i32 / 3 * 44, 60, 38);
            let digits = DIGITS.into_iter().enumerate();
            let mut spots: Vec<_> = digits
                .map(|(i, digit)| (Spot::Digit(digit), place(i), ""))
                .collect();
            spots.push((Spot::Erase, place(DIGITS.len()), "Стереть"));
            spots.push((Spot::Go, (60, 312, 180, 34), "Войти"));
            spots.push((Spot::Back, BACK, "Назад"));
            return spots;
        }
        let rows = (0..self.found().len()).map(|i| {
            let row = (60, 82 + i as i32 * 52, 520, 46);
            (Spot::World(i), row, "")
        });
        rows.chain([
            (Spot::Host, (60, 312, 180, 34), "Позвать к себе"),
            (Spot::Address, (250, 312, 190, 34), "Войти по адресу"),
            (Spot::Back, BACK, "Назад"),
            (Spot::Rules, (500, 16, 80, 26), "Правила"),
        ])
        .collect()
    }

    pub fn hit(&self, x: i32, y: i32) -> Option<Spot> {
        let mut spots = self.spots().into_iter();
        let hit = spots.find(|&(_, (left, top, wide, tall), _)| {
            (left..left + wide).contains(&x) && (top..top + tall).contains(&y)
        });
        hit.map(|(spot, ..)| spot)
    }

    /// Кнопка, на которой стоит рамка.
    fn focused(&self) -> Spot {
        let spots = self.spots();
        spots[self.focus.min(spots.len() - 1)].0
    }

    /// Ближайшая кнопка в эту сторону.
    fn beside(&self, (right, down): (i32, i32)) -> usize {
        let spots = self.spots();
        let middle = |i: usize| {
            let (x, y, wide, tall) = spots[i].1;
            (x + wide / 2, y + tall / 2)
        };
        let from = middle(self.focus.min(spots.len() - 1));
        let gaps = (0..spots.len()).filter_map(|i| {
            let (x, y) = (middle(i).0 - from.0, middle(i).1 - from.1);
            let along = x * right + y * down;
            let aside = (x * down + y * right).abs();
            (along > 0).then_some((along + 2 * aside, i))
        });
        gaps.min().map_or(self.focus, |(_, i)| i)
    }

    pub fn key(&mut self, action: Action) -> Option<Plea> {
        let way = match action {
            Action::Close => return self.press(Spot::Back),
            Action::Take => return self.press(Spot::Erase),
            Action::Enter | Action::Jump | Action::Use => return self.press(self.focused()),
            Action::Left => (-1, 0),
            Action::Right => (1, 0),
            Action::Up => (0, -1),
            Action::Down | Action::Save => (0, 1),
            _ => return None,
        };
        self.focus = self.beside(way);
        None
    }

    pub fn type_char(&mut self, letter: char) -> Option<Plea> {
        match letter {
            '\r' => self.press(Spot::Go),
            '\u{8}' => self.press(Spot::Erase),
            ',' => self.press(Spot::Digit('.')),
            '0'..='9' | '.' | ':' => self.press(Spot::Digit(letter)),
            _ => None,
        }
    }

    pub fn press(&mut self, spot: Spot) -> Option<Plea> {
        self.told.clear();
        match spot {
            Spot::World(i) => {
                let found = self.found();
                let (at, is_same) = found.get(i).map(|found| (found.at, found.is_same))?;
                if is_same {
                    return Some(Plea::Knock(at));
                }
                self.told = why(End::Refused(Refusal::Build)).into();
            }
            Spot::Host => return Some(Plea::Host),
            Spot::Rules => (self.reads_rules, self.focus) = (true, 0),
            Spot::Agree => {
                (self.knows_rules, self.reads_rules, self.focus) = (true, false, 0);
                return Some(Plea::Agree);
            }
            Spot::Address => {
                // Адреса дома отличаются только последним числом.
                let home = || {
                    let own = own_address()?.to_string();
                    Some(own.rsplit_once('.')?.0.to_owned() + ".")
                };
                let typed = self.recent.clone().or_else(home);
                (self.typed, self.focus) = (Some(typed.unwrap_or_default()), 0);
            }
            Spot::Digit(digit) => {
                const LONGEST: usize = "255.255.255.255:65535".len();
                let typed = self.typed.as_mut()?;
                if typed.len() < LONGEST {
                    typed.push(digit);
                }
            }
            Spot::Erase => {
                self.typed.as_mut()?.pop();
            }
            Spot::Go => match parse(self.typed.as_deref()?) {
                Some(at) => return Some(Plea::Knock(at)),
                None => self.told = "Адрес — это четыре числа, например 192.168.1.5".into(),
            },
            Spot::Back => {
                self.focus = 0;
                let read = std::mem::take(&mut self.reads_rules);
                if !read && self.visit.take().is_none() && self.typed.take().is_none() {
                    return Some(Plea::Close);
                }
            }
        }
        None
    }

    pub fn knock(&mut self, at: SocketAddr, me: Guest) {
        match Udp::anywhere() {
            Ok(wire) => self.knock_over(Box::new(wire), at, me),
            Err(_) => self.told = "Сети нет. Проверь Wi-Fi".into(),
        }
    }

    pub fn knock_over(&mut self, wire: Box<dyn Wire>, at: SocketAddr, me: Guest) {
        self.visit = Some(Visit::new(wire, at, me));
        self.focus = 0;
    }

    /// Прошло столько миллисекунд. В ответе мир друга, если он уже пришёл.
    pub fn advance(&mut self, ms: u32) -> Option<(GameWorld, Visit)> {
        self.remainder += ms.min(250) * 60;
        while self.remainder >= 1000 {
            self.remainder -= 1000;
            let Some(visit) = &mut self.visit else {
                self.search.iter_mut().for_each(Search::step);
                continue;
            };
            visit.step(Input::default(), Vec::new());
            if let Some(Next::World(bytes)) = visit.due() {
                let world = GameWorld::from_snapshot(&bytes);
                let visit = self.visit.take()?;
                self.told = why(End::Silent).into();
                return Some((world?, visit));
            }
            if let Status::Over(end) = visit.status() {
                self.told = why(end).into();
                self.visit = None;
            }
        }
        None
    }

    pub fn draw(&self, c: &mut Canvas<'_>, steered: bool, pointed: Option<Spot>, held: bool) {
        let (size, title) = if self.shows_rules() {
            (2, "Прежде чем играть по сети")
        } else {
            (3, "Играть вместе")
        };
        centered(c, 320, 20, size, title, MINT);
        let chosen = if steered {
            Some(self.focused())
        } else {
            pointed
        };
        let shade = |on: bool| match (on, held) {
            (true, true) => 0x0d393e,
            (true, false) => 0x25445b,
            (false, _) => INK,
        };
        let found = self.found();
        if self.shows_rules() {
            let mut y = 76;
            for (i, rule) in RULES.into_iter().enumerate() {
                let ink = if i + 1 < RULES.len() { TEXT } else { LIGHT };
                for row in text::wrap(rule, 43) {
                    c.label(60, y, 2, &row, ink);
                    y += 18;
                }
                y += 12;
            }
        } else if let Some(visit) = &self.visit {
            let words = match visit.status() {
                Status::Loading(share) => format!("Мир в пути: {:.0} %", share * 100.),
                _ => "Стучимся к другу…".into(),
            };
            centered(c, 320, 150, 2, &words, TEXT);
        } else if let Some(typed) = &self.typed {
            let (words, ink) = match &*self.told {
                "" => ("Адрес друг видит в паузе своего мира", LIGHT),
                told => (told, GOLD),
            };
            centered(c, 320, 58, 1, words, ink);
            panel(c, (160, 74, 320, 36), MINT, 0x0b121e);
            centered(c, 320, 85, 2, &format!("{typed}_"), TEXT);
        } else if found.is_empty() {
            let hint = [
                "Ищем миры рядом. Нужна одна сеть Wi-Fi на всех.",
                "",
                "Друг открывает свой мир, нажимает паузу",
                "и «Позвать друзей» — и мир появится здесь.",
            ];
            for (i, line) in (0..).zip(hint) {
                centered(c, 320, 130 + i * 16, 1, line, LIGHT);
            }
        } else {
            c.label(60, 66, 1, "Миры рядом", MINT);
        }
        for (spot, rect, label) in self.spots() {
            let on = chosen == Some(spot);
            let (x, y, wide, tall) = rect;
            match spot {
                Spot::World(i) => {
                    let (title, about) = words(found[i]);
                    panel(c, rect, if on { MINT } else { BORDER }, shade(on));
                    let ink = if found[i].is_same { TEXT } else { BORDER };
                    c.label(x + 12, y + 8, 2, &text::cut(&title, 40), ink);
                    c.label(x + 12, y + 30, 1, &text::cut(&about, 82), LIGHT);
                }
                Spot::Digit(digit) => {
                    panel(c, rect, if on { MINT } else { BORDER }, shade(on));
                    let digit = digit.to_string();
                    centered(c, x + wide / 2, y + (tall - 14) / 2, 2, &digit, TEXT);
                }
                _ => button(c, rect, label, on, shade(on)),
            }
        }
        if self.typed.is_none() {
            centered(c, 320, 296, 1, &self.told, GOLD);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_address_is_typed_with_fingers_keys_and_arrows() {
        let mut lobby = Lobby {
            knows_rules: true,
            recent: Some("192.168.1.5".into()),
            ..Lobby::default()
        };
        assert_eq!(lobby.press(Spot::Address), None);
        let last = "192.168.1.5:24662".parse().unwrap();
        assert_eq!(lobby.press(Spot::Go), Some(Plea::Knock(last)));
        lobby.typed = Some(String::new());
        for letter in "10,0.0.x7".chars() {
            assert_eq!(lobby.type_char(letter), None);
        }
        // Стрелками: «1», вправо «2», вниз «5».
        for action in [Action::Enter, Action::Right, Action::Down, Action::Enter] {
            assert_eq!(lobby.key(action), None);
        }
        assert_eq!(lobby.typed.as_deref(), Some("10.0.0.715"));
        assert_eq!(lobby.press(Spot::Go), None);
        assert!(lobby.told.starts_with("Адрес"));
        lobby.type_char('\u{8}');
        lobby.key(Action::Take);
        let at = "10.0.0.7:24662".parse().unwrap();
        assert_eq!(lobby.type_char('\r'), Some(Plea::Knock(at)));
        assert_eq!(parse("10.0.0.7:5"), Some("10.0.0.7:5".parse().unwrap()));
        // «Назад» закрывает сначала адрес, потом страницу.
        assert_eq!(lobby.key(Action::Close), None);
        assert_eq!(lobby.key(Action::Close), Some(Plea::Close));
    }

    #[test]
    fn rules_come_first_and_can_be_read_again() {
        let mut lobby = Lobby::default();
        assert_eq!(lobby.key(Action::Close), Some(Plea::Close));
        assert_eq!(lobby.key(Action::Enter), Some(Plea::Agree));
        assert_eq!(lobby.press(Spot::Rules), None);
        assert!(lobby.shows_rules());
        assert_eq!(lobby.key(Action::Close), None);
        assert!(!lobby.shows_rules());
        assert_eq!(lobby.key(Action::Close), Some(Plea::Close));
    }

    #[test]
    fn every_button_is_hit_in_the_middle_and_fits_the_page() {
        let mut lobby = Lobby::default();
        for (knows, typing) in [(false, false), (true, false), (true, true)] {
            lobby.knows_rules = knows;
            lobby.typed = typing.then(String::new);
            for (spot, (x, y, wide, tall), label) in lobby.spots() {
                assert_eq!(lobby.hit(x + wide / 2, y + tall / 2), Some(spot));
                assert!(x >= 0 && y >= 0 && x + wide <= 640 && y + tall <= 360);
                assert!(text::width(label, 1) < wide, "{label}");
            }
        }
    }
}
