//! Альбом истории (docs/adr/0039-answer-me.md, пятьдесят четвёртый проход): какие минуты «Отзовись!» стоит запомнить снимком
//! и что под ним написать. Здесь — только то, что уже случилось. Снимает экран, и у каждого игрока он свой.
//!
//! На снимке — то, что видно вокруг котика. Поэтому подарок и первый цветок запоминают, когда он к ним подошёл, а сказку —
//! когда она рассказана и гости хлопают. На перекличке снимают вопрос «А кто восьмой?»: в ответе назовут игрока, а снимок он,
//! может быть, отправит другу.

use super::{Part, Stage};
use crate::{
    afar::{tales::tale, Keepsake, Name},
    body::center,
    campaign::Chapter,
    echo::song::{title, Promise, Shape},
    lodge::{pair, MAIL},
    lore::{letter_title, LETTER_COUNT},
    math::Vec2,
    terrain::Biome,
    theater::OwnTale,
    world::{afar::Phase, farm::flower::herbarium, GameWorld, Work},
};
use alloc::{format, string::String, vec::Vec};

/// Ближе стольких точек котик стоит рядом, и на снимок попадёт и он, и то, к чему он пришёл.
const BESIDE: f64 = 88.0;
/// А к домику — ближе стольких: он большой, и хозяев слышно ещё от заборчика.
const HEARTH: f64 = 150.0;
/// Гостей на его крыше видно и подальше, а сидеть среди них — ещё выше.
const ROOF: f64 = 260.0;

/// Минута истории, которую запоминают снимком.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Moment {
    /// Глава кампании пройдена, или прожито письмо Первой семёрки. Снимают, пока не закрыли итог: в свободной игре об этом не
    /// спрашивают.
    Chapter(Chapter),
    /// Котик ответил на стук, и внизу его услышали.
    Answer,
    /// Утром там, где стучали, светится подарок.
    Gift,
    /// Раскрылся первый цветок света.
    Bloom,
    /// Место за озером получило имя.
    Named(Shape),
    /// Хор у озера спел слово на все миры, и в небе загорелась картинка, которой там ещё не было.
    Luminara(Keepsake),
    /// Письмо из этого края сложено.
    Letter(u8),
    /// На сигнал отозвались все семеро и котёнок, а восьмым стал котик.
    RollCall,
    /// Семеро ждали у рощи. Это видно только в телескоп.
    Meeting,
    /// Котолёт сел в новом мире.
    Cradle,
    /// Там построили первую дачу.
    Home,
    /// И там впервые стемнело.
    Evening,
    /// Котёнок отозвался на стук из дома.
    Reply,
    /// Подружились с котёнком этой звезды.
    Friend(Name),
    /// Семеро друзей рассказали сказку в театре: какую по счёту, от нуля.
    Tale(usize),
    /// Там показали сказку, которую сочинил котик, — с этим номером.
    OwnTale(i64),
    /// Мир с соседом поёт и имя котика.
    Sung,
    /// Котик в гостях, и его слово загорелось в здешнем небе.
    Word,
    /// Привет, который он возил, обошёл все «Наши миры».
    Round,
    /// Познакомились с теми, кто живёт у лагеря в этом краю.
    Hosts(Biome),
    /// К ним заглядывали столько дней, что их дело доделано. А в Снегу — разнесли все письма почты.
    Deed(Biome),
    /// Под крышей почты висят флажки всех шести краёв.
    Planet,
    /// Двенадцать друзей прилетели на вечер и сидят на её крыше.
    Party,
}

impl Moment {
    /// Подпись под снимком, от лица того, кто снимал. Имена в ней — те, что дали котики.
    pub fn words(self, world: &GameWorld) -> String {
        let song = &world.echo.song;
        match self {
            Self::Chapter(Chapter::Blink) => "Мне ответили из-под снега!".into(),
            Self::Chapter(Chapter::Tea) => "Ко мне на чай зашла тень".into(),
            Self::Chapter(Chapter::Street) => "Целая улица домиков — для гостя".into(),
            Self::Chapter(Chapter::Peak) => "Мурра с самой высокой горы".into(),
            Self::Chapter(Chapter::Heart) => "Внутри Ядра кто-то живой!".into(),
            Self::Chapter(Chapter::Brood) => "Шесть котят и тень: все спят".into(),
            Self::Chapter(Chapter::Flank) => "Уши Мурры выше холмов!".into(),
            Self::Chapter(chapter) => chapter.head(),
            Self::Answer => "Мне постучали в ответ!".into(),
            Self::Gift => "Подарок от того, кто стучал".into(),
            Self::Bloom => "Мой первый цветок света".into(),
            Self::Named(Shape::Grove) => {
                format!("У рощи есть имя: «{}»", title(&song.tune(song.color)))
            }
            Self::Named(shape) => {
                let mut words = song.words.iter().chain(&song.late);
                let word = words.find(|word| word.shape == shape);
                let name = word.map(|word| title(&word.notes)).unwrap_or_default();
                format!("Новое имя: {} «{name}»", shape.name())
            }
            Self::Luminara(_) => {
                let word = song.said.word.map(Name::title).unwrap_or_default();
                format!("Моё слово на все миры: «{word}»")
            }
            Self::Letter(land) => letter_title(land).into(),
            Self::RollCall => "На перекличке нас восемь!".into(),
            Self::Meeting => "Точка сбора: все на месте!".into(),
            Self::Cradle => "Привет из нового мира!".into(),
            Self::Home => "Первая дача в новом мире".into(),
            Self::Evening => "Первый вечер нового мира".into(),
            Self::Reply => "Котёнок мне отозвался!".into(),
            Self::Friend(name) => format!("Мой друг со звезды «{}»", name.title()),
            Self::Tale(round) => format!("Сказка «{}»", tale(round).title),
            Self::OwnTale(number) => {
                format!("Моя сказка: «{}»", OwnTale::numbered(number).title())
            }
            Self::Sung => format!("Мир «{}» поёт моё имя!", world.host_title().unwrap_or("")),
            Self::Word => {
                let word = world.own_word().map(Name::title).unwrap_or_default();
                format!("Моё слово долетело и сюда: «{word}»")
            }
            Self::Round => "Мой привет облетел все наши миры!".into(),
            Self::Hosts(land) => {
                let both = pair(land).map_or("", |pair| pair.both);
                format!("Мои друзья: {both}")
            }
            Self::Deed(land) => deed(land).into(),
            Self::Planet => "Я — почтальон всей планеты!".into(),
            Self::Party => "Двенадцать друзей на крыше почты".into(),
        }
    }
}

/// Что доделали в домике этого края.
fn deed(land: Biome) -> &'static str {
    match land {
        Biome::Meadow => "",
        Biome::Snow => "Я — почтальон Снега!",
        Biome::Mushroom => "Суп готов! Пробую первую ложку",
        Biome::City => "У зонтика нашёлся хозяин",
        Biome::Mountains => "Пять флажков до самой вершины",
        Biome::Hell => "Ледышка наконец согрелась",
        Biome::Forest => "Пять шариков и звезда на ёлке",
        Biome::Bones => "Рыбозавр собран до косточки!",
    }
}

impl GameWorld {
    /// Минуты истории, которые уже были, по порядку глав. Пусто — истории здесь нет: в мастерской, в главе кампании, в «Мире
    /// дня». О том, что котик прожил в другом краю, этот может и не знать.
    pub fn moments(&self) -> Vec<Moment> {
        let word = self.has_word_arrived().then_some(Moment::Word);
        if self.sings_name() {
            let sung = self.sings_me().then_some(Moment::Sung);
            let round = self.greets().is_sung.then_some(Moment::Round);
            return word.into_iter().chain(sung).chain(round).collect();
        }
        if !self.has_saga() && !self.is_beyond() || self.bell_only {
            return Vec::new();
        }
        let (song, theater) = (&self.echo.song, &self.afar.theater);
        // На звезде и в новом мире не стучат.
        let stage = Some(self.knock.stage).filter(|_| self.has_prologue());
        let concert = self.rainbow.concert.as_ref();
        let is_eight = self.heard_eighth() && concert.is_none_or(|show| show.has_asked());
        let found = self.afar.name().filter(|_| self.afar.phase == Phase::Found);

        let begins = [
            (Moment::Answer, stage >= Some(Stage::Answered)),
            (
                Moment::Gift,
                stage == Some(Stage::Done) || self.is_by_gift(),
            ),
            (Moment::Bloom, self.is_by_flower()),
            (Moment::Named(Shape::Grove), song.color != 0),
        ];
        let words = song.words.iter().chain(&song.late);
        let names = words.map(|word| Moment::Named(word.shape));
        // Картинку в небе снимают, когда она сложилась вся.
        let fresh = self.sky_word().filter(|&(_, share)| share < 1.0);
        let fresh = fresh.map(|(word, _)| word.keepsake());
        let lit = Keepsake::ALL.into_iter();
        let lit = lit.filter(|&what| song.said.has_seen(what) && fresh != Some(what));
        let names = names.chain(lit.map(Moment::Luminara));
        let letters = (0..LETTER_COUNT).filter(|&land| self.diary.is_whole(land));
        let grows = [
            (Moment::RollCall, is_eight),
            (Moment::Meeting, song.gift != 0),
            (Moment::Cradle, self.is_cradle() || song.visited),
            (Moment::Home, song.homes > 0),
            (Moment::Evening, song.promise != Promise::Unsaid),
            (Moment::Reply, song.promise == Promise::Kept),
        ];
        let friends = self.afar.friends().iter().copied().chain(found);
        let tales = (0..theater.shown() as usize).map(Moment::Tale);
        let own = theater
            .own_told()
            .map(|tale| Moment::OwnTale(tale.number()));
        let (land, lodge) = (self.land.biome, &self.lodge);
        let is_done = lodge.is_done() || usize::from(lodge.bag.stamps) == MAIL.len();
        let hosts = [
            (Moment::Hosts(land), lodge.has_met()),
            (Moment::Deed(land), is_done),
            (Moment::Planet, lodge.bag.far.is_done()),
            (
                Moment::Party,
                lodge.evening.is_memorable(self.hero.is_perched()),
            ),
        ];
        let been = |(moment, is_past): (Moment, bool)| is_past.then_some(moment);
        let story = begins.into_iter().filter_map(been).chain(names);
        let story = story.chain(letters.map(Moment::Letter));
        let story = story.chain(grows.into_iter().filter_map(been));
        story
            .chain(friends.map(Moment::Friend))
            .chain(tales)
            .chain(own)
            .chain(word)
            .chain(hosts.into_iter().filter_map(been))
            .collect()
    }

    /// Видна ли эта минута оттуда, где стоит котик. С хозяевами домика мог познакомиться друг, пока котик гулял далеко: на его
    /// снимке их бы не было.
    pub fn has_in_view(&self, moment: Moment) -> bool {
        let near = match moment {
            Moment::Hosts(_) | Moment::Deed(_) | Moment::Planet => HEARTH,
            Moment::Party => ROOF,
            _ => return true,
        };
        let site = self.lodge.site;
        site.is_some_and(|site| site.hearth().distance_to(self.hero.position) < near)
    }

    fn is_beside(&self, at: Vec2) -> bool {
        at.distance_to(self.hero.position) < BESIDE
    }

    /// Стоит ли котик у подарка, который ещё никто не взял.
    fn is_by_gift(&self) -> bool {
        let gift = self.gift_step(&mut None);
        let gift = gift.filter(|(part, _)| *part == Part::Gift && self.knock.stage == Stage::Gift);
        gift.and_then(|(_, step)| step.card.at)
            .is_some_and(|at| self.is_beside(at))
    }

    /// Видел ли котик свой первый цветок света: стоит рядом с ним или уже сорвал лепестки.
    fn is_by_flower(&self) -> bool {
        let is_open = |work: &Work| matches!(work, Work::Bud(bud) if bud.bloom != 0);
        let mut flowers = self.buildings.iter();
        herbarium(&self.bag) > 0
            || flowers.any(|building| {
                let at = center((building.cell.x, building.cell.y));
                is_open(&building.work) && !building.broken && self.is_beside(at)
            })
    }
}
