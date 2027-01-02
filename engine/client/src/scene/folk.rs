//! Жители Мурграда и горожане в кадре: сами котики, а над головой — имя, метка о задании и
//! облачко реплики (`_draw` из scripts/entities/village_cat.gd и city_cat.gd,
//! scripts/ui/speech_bubble.gd). Догадка, кто стучит снизу, в облачке ещё и нарисована (docs/adr/0039-answer-me.md, семьдесят первый
//! проход), а над строчкой сказки стоит её сцена из театра (семьдесят третий).
use super::{words, Scene};
use crate::{text, tr::Lang};
use mur_glitch_core::{
    afar::tales::line_of,
    art::SIZE,
    beast::Beast,
    body::cell_of,
    campaign::comic::{draw_guess, GUESS, STILL},
    canvas::{Canvas, Rect},
    cat::{self, Look, Mood, Outfit, Pose, Stance},
    catalog::Rgba,
    fog, hero, letters,
    math::Vec2,
    pixels::Image,
    shadow,
    theater::{snapshot, Show, SNAPSHOT},
    worker,
    world::{guess_of, Citizen, Mark, Picto, Speech, Token, Villager, Walker},
};
use std::rc::Rc;

/// Котик со всем, что над ним нарисовано, не выходит за эту рамку.
const REACH: Rect = Rect::new(-150., -170., 300., 190.);
/// Низ букв имени над головой. Метка и облачко стоят выше.
const NAME: i32 = -26;
/// Облачко горожанина, у которого имени нет.
const PASSERBY: i32 = -28;
/// Букв в строке облачка.
const COLUMNS: usize = 26;
const CITY_COLUMNS: usize = 22;
/// Секунд, за которые облачко вырастает и гаснет.
const GROW: f64 = 0.2;
const FADE: f64 = 0.4;
/// Непрозрачность облачка со словами, которых ещё никто не слышал.
const PALE: f64 = 0.55;
/// Ближе стольких точек к краю кадра облачко не подходит.
const MARGIN: f32 = 2.;

pub(super) const DARK: Rgba = Rgba::rgb(0.13, 0.10, 0.13);
pub(super) const CREAM: Rgba = Rgba::rgb(1., 0.95, 0.8);
const EDGE: Rgba = Rgba::rgb(0.16, 0.12, 0.16);
const PAPER: Rgba = Rgba::rgb(1., 0.97, 0.9);
const INK: Rgba = Rgba::rgb(0.2, 0.14, 0.18);
/// Ячейка рюкзака: на ней вещь узнают.
const SLOT: Rgba = Rgba::opaque(0x1B2740);
const QUEST: Rgba = Rgba::opaque(0xFFE27A);
const READY: Rgba = Rgba::opaque(0x8CF08C);

impl Scene {
    /// Жители, которых сейчас видно: на улице — все, в гостях — только хозяин.
    pub(super) fn villagers(&self) -> impl Iterator<Item = (usize, &Villager)> + Clone {
        let world = &self.world;
        let host = world.host();
        let shown = move |npc: usize| !world.hero.indoors || host == Some(npc);
        let villagers = world.villagers.iter().enumerate();
        villagers.filter(move |(npc, villager)| shown(*npc) && !villager.is_gone)
    }

    /// Имя над головой: заглавными и на языке игрока.
    fn villager_name(&self, npc: usize) -> String {
        self.lang.shout(self.lang.text(self.world.npc_name(npc)))
    }

    /// Имена, метки и облачка над жителями, мировые координаты.
    pub(super) fn headrooms(&self, frame: Rect) -> Vec<Rect> {
        let named = self.world.named_villager();
        let rooms = self.villagers().flat_map(|(npc, Villager { body, .. })| {
            let is_named = named == Some(npc);
            let low = above(is_named);
            let name = is_named.then(|| name_place(&self.villager_name(npc)).moved(body.at));
            let mark = Rect::new(-6., (low - 11) as f32, 12., 12.).moved(body.at);
            let over = match &body.speech {
                Some(speech) => Some(
                    self.villager_bubble(npc, speech, low - 2)
                        .place(body.at, frame),
                ),
                None => self.shows_marks().then_some(mark),
            };
            name.into_iter().chain(over)
        });
        rooms.collect()
    }

    /// Видно ли, у кого есть задание. В главе зовёт она сама: «!» над каждым жителем уводил бы от её стрелки.
    fn shows_marks(&self) -> bool {
        !self.world.is_story()
    }

    /// Горожане, которых сейчас видно.
    fn citizens(&self) -> impl Iterator<Item = &Citizen> {
        let outside = !self.world.hero.indoors;
        let citizens = self.world.citizens.iter();
        citizens.filter(move |citizen| outside && citizen.outside)
    }

    /// Все, кто сейчас рядом и виден в кадре.
    pub(super) fn draw_folk(&self, sketch: &mut Canvas, frame: Rect) {
        let world = &self.world;
        let outfit = Outfit::of(world.land.biome);
        let seen = |walker: &Walker| REACH.moved(walker.at).intersects(frame);
        let villagers = self.villagers();
        let villagers = villagers.filter(|(_, villager)| seen(&villager.body));
        let citizens = self.citizens().filter(|citizen| seen(&citizen.body));
        for (_, villager) in villagers.clone() {
            self.draw_cat(sketch, &villager.body, &outfit);
        }
        for citizen in citizens {
            self.draw_cat(sketch, &citizen.body, &outfit);
            if let Some((house, (x, y))) = citizen.balcony {
                // Перила — перед котиком, лапки видно сквозь них.
                let cell = world.land.houses[house].cell;
                let corner = Vec2::new((cell.x * 16).into(), (cell.y * 16).into());
                sketch.move_to(corner.offset(x.round().into(), y.round().into()));
                self.sights.street.draw_rail(sketch, house);
            }
        }
        let named = world.named_villager();
        for (npc, Villager { body, .. }) in villagers {
            let mark = &self.world.marks[npc];
            sketch.move_to(body.at);
            if named == Some(npc) {
                draw_name(sketch, &self.villager_name(npc));
            }
            let is_marked = self.shows_marks() && world.mail_to() != Some(npc);
            if is_marked && self.show.speech(npc, body).is_none() {
                draw_mark(sketch, *mark, above(named == Some(npc)), body.breath);
            }
        }
        sketch.move_to(Vec2::default());
    }

    /// Голубой конверт над тем, кому несут письмо с почты Снега. Он стоит вместо метки о задании, и видно его и ночью.
    pub(super) fn draw_addressee(&self, sketch: &mut Canvas, frame: Rect) {
        let Some(to) = self.world.mail_to() else {
            return;
        };
        let is_named = self.world.named_villager() == Some(to);
        let mut villagers = self.villagers();
        let found = villagers.find(|(npc, Villager { body, .. })| {
            *npc == to
                && REACH.moved(body.at).intersects(frame)
                && self.show.speech(to, body).is_none()
        });
        if let Some((_, Villager { body, .. })) = found {
            sketch.move_to(body.at);
            letters::mail(sketch, above(is_named).into(), body.breath);
        }
    }

    /// Котик, а вместо заколдованного — зверь. Под конец чар рисунок мигает котиком, а тень под ним остаётся
    /// как у зверя: она ложится на землю, а не под лапы.
    fn draw_cat(&self, sketch: &mut Canvas, walker: &Walker, outfit: &Outfit) {
        let space = self.space();
        sketch.move_to(Vec2::default());
        if let Some((beast, at)) = Beast::of_walker(walker) {
            let beast = Beast {
                calm: self.less_glitch,
                ..beast
            };
            beast.draw_shadow(sketch, &space, at, at.y >= walker.at.y);
            return beast.draw(sketch, at, walker.look);
        }
        if walker.spell.is_some() {
            let feet = walker.at.offset(0., hero::SIZE.y() * 0.5);
            shadow::draw(sketch, &space, feet, true, shadow::CAT);
        }
        // Взмах по мячику: лапа вперёд и подскок.
        let work = walker.swings();
        sketch.move_to(walker.at.offset(0., if work { -2. } else { 0. }));
        let pose = Pose {
            work,
            ..pose(walker.facing, walker.stride, walker.breath)
        };
        if walker.spell.is_none() {
            worker::shadow(sketch);
        }
        cat::draw(sketch, walker.look, &pose, &Mood::default(), outfit);
    }

    /// Облачка с репликами. В игре те же слова повторяет лента, а здесь прочесть их больше негде,
    /// поэтому облачко светлое и ночью. В `shine` они ложатся поверх тумана: в пещере он закрывал бы им края. А кто сам ещё в
    /// тумане, у того и слова под ним.
    pub(super) fn draw_speech(
        &self,
        sketch: &mut Canvas,
        mut shine: Option<&mut Canvas>,
        frame: Rect,
    ) {
        let named = self.world.named_villager();
        let seen = |at: Vec2| REACH.moved(at).intersects(frame).then_some(at);
        let villagers = self.villagers().filter_map(|(npc, villager)| {
            let speech = self.show.speech(npc, &villager.body)?;
            let (at, low) = (seen(villager.body.at)?, above(named == Some(npc)) - 2);
            Some((at, self.villager_bubble(npc, speech, low)))
        });
        let citizens = self.citizens().filter_map(|citizen| {
            let speech = citizen.body.speech.as_ref()?;
            let at = seen(citizen.body.at)?;
            Some((at, self.bubble(speech, CITY_COLUMNS, PASSERBY)))
        });
        for (at, bubble) in villagers.chain(citizens) {
            let layer = match &mut shine {
                Some(shine) if !self.is_fogged(at) => &mut **shine,
                _ => &mut *sketch,
            };
            layer.move_to(at);
            bubble.draw(layer, at, frame);
            layer.move_to(Vec2::default());
        }
    }

    /// Закрыто ли это место туманом.
    pub(super) fn is_fogged(&self, at: Vec2) -> bool {
        let (x, y) = cell_of(at);
        self.is_foggy() && fog::hides(&self.world.explored, x, y)
    }

    /// Облачко жителя или горожанина. Ядро пишет реплику по-русски, а здесь она на языке игрока и с его
    /// кнопками, как в ленте (`say` из village_cat.gd).
    pub(super) fn bubble(&self, speech: &Speech, columns: usize, low: i32) -> Bubble {
        let mut bubble = Bubble::told(speech, &self.tell(&speech.text), columns, low, self.lang);
        bubble.picture = guess_of(&speech.text).map(|npc| Picture::Guess {
            npc,
            look: self.world.villagers[npc].body.look,
            home: self.world.home,
            time: if self.less_glitch { STILL } else { speech.age },
        });
        bubble
    }

    /// Облачко жителя: о чём он просит, то в нём и нарисовано.
    fn villager_bubble(&self, npc: usize, speech: &Speech, low: i32) -> Bubble {
        let mut bubble = self.bubble(speech, COLUMNS, low);
        if let Some((item, count)) = self.world.asked_for(npc, &speech.text) {
            bubble.picture = self.longed_for(item.into(), count);
        }
        bubble
    }

    /// Чего ждут — картинкой. К тому, кто играет в догонялки, ничего не несут.
    pub(super) fn longed_for(&self, token: Token, count: u32) -> Option<Picture> {
        match token {
            Token::Item(item) => {
                let icon = self.gallery.album.icon(item);
                Some(Picture::Thing(icon.clone(), count))
            }
            Token::Picto(Picto::Friend) | Token::Letter(_) => None,
            Token::Picto(picto) => Some(Picture::Deed(picto)),
        }
    }

    /// Облачко котёнка со звезды или самой звезды: у строчки сказки — сцена, которую потом сыграют в театре.
    pub(super) fn line_bubble(&self, speech: &Speech, columns: usize, low: i32) -> Bubble {
        let mut bubble = self.bubble(speech, columns, low);
        bubble.picture = line_of(&speech.text).map(|(round, line)| Picture::Tale {
            round,
            line,
            fur: self.look.fur(),
            time: if self.less_glitch { 1. } else { speech.age },
        });
        bubble
    }

    /// Плашка: с кем поговорит клавиша E.
    pub(super) fn talk_words(&self) -> Option<String> {
        if self.target()?.deed == mur_glitch_core::world::Deed::Neighbour {
            return Some(words::talk(mur_glitch_core::yard::NAME));
        }
        let npc = self.companion()?;
        let name = self.world.npc_name(npc);
        Some(if self.world.mail_to() == Some(npc) {
            words::give_letter(name)
        } else {
            words::talk(name)
        })
    }
}

/// Где над головой кончается подпись и начинается метка или облачко.
fn above(is_named: bool) -> i32 {
    if is_named {
        NAME - 12
    } else {
        NAME
    }
}

/// Житель в плашке окна: стоит там, куда поставили холст, и дышит.
pub(super) fn draw_portrait(sketch: &mut Canvas, villager: &Villager, time: f64) {
    let (look, pose) = (villager.body.look, pose(1, 0., time));
    cat::draw(sketch, look, &pose, &Mood::default(), &Outfit::default());
}

pub(super) fn pose(facing: i32, walk: f64, breath: f64) -> Pose {
    Pose {
        facing,
        walk,
        breath,
        speed: if walk > 0. { 1. } else { 0. },
        air: false,
        work: false,
        crouch: false,
        stance: Stance::Free,
    }
}

/// Плашка имени вокруг середины котика.
pub(super) fn name_place(name: &str) -> Rect {
    let wide = text::width(name, 1);
    Rect::new(
        (-wide / 2 - 2) as f32,
        (NAME - 9) as f32,
        (wide + 3) as f32,
        11.,
    )
}

pub(super) fn draw_name(sketch: &mut Canvas, name: &str) {
    sketch.rect(name_place(name), DARK.alpha(0.75));
    text::write(sketch, (-text::width(name, 1) / 2, NAME - 7), name, CREAM);
}

/// Метка о задании: «!» — есть задание, «?» — хватит, чтобы сдать, «…» — часть уже принесли.
/// Точка рисунка — две точки мира, тёмная кайма видна и на светлом небе.
pub(super) fn draw_mark(sketch: &mut Canvas, mark: Mark, low: i32, breath: f64) {
    const SIDE: i32 = 5;
    let (color, rows): (_, [u8; SIDE as usize]) = match mark {
        Mark::Asks => (QUEST, [4, 4, 4, 0, 4]),
        Mark::Ready => (READY, [12, 2, 4, 0, 4]),
        Mark::Started => (QUEST, [0, 0, 0, 0, 21]),
    };
    let low = low + (breath * 3.).sin().round() as i32;
    let (left, top) = (-SIDE, low - 2 * SIDE);
    let mut print = |(dx, dy): (i32, i32), ink| {
        for (row, bits) in (0..).zip(rows) {
            for column in (0..SIDE).filter(|column| bits >> (SIDE - 1 - column) & 1 == 1) {
                let (x, y) = (left + 2 * column + dx, top + 2 * row + dy);
                sketch.rect(Rect::new(x as f32, y as f32, 2., 2.), ink);
            }
        }
    };
    for side in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
        print(side, DARK);
    }
    print((0, 0), color);
}

/// Облачко реплики: светлая плашка с хвостиком вниз, к говорящему.
pub(super) struct Bubble {
    lines: Vec<String>,
    /// Низ плашки, а у той, что висит под говорящим, — верх.
    low: i32,
    hangs: bool,
    /// Доля роста и непрозрачность.
    grown: f64,
    alpha: f64,
    /// Чьими заглавными буквами писать.
    lang: Lang,
    pub(super) picture: Option<Picture>,
}

/// Картинка над словами. `time` — сколько секунд на неё уже смотрят.
pub(super) enum Picture {
    /// Догадка жителя, кто стучит: его номер и шёрстка, сид дома.
    Guess {
        npc: usize,
        look: Look,
        home: i64,
        time: f64,
    },
    /// Сцена к строчке сказки звёзд. В одной из них играет и кукла с мехом самого котика.
    Tale {
        round: usize,
        line: usize,
        fur: Rgba,
        time: f64,
    },
    /// Чего ждут: вещь и сколько её. Одну не считают.
    Thing(Rc<Image>, u32),
    /// Или не вещь: залезть наверх, спеть имя.
    Deed(Picto),
}

impl Picture {
    /// Сцена вдвое крупнее, чем в балаганчике, и с рамкой.
    const SCENE: (i32, i32) = (2 * SNAPSHOT.0 as i32 + 2, 2 * SNAPSHOT.1 as i32 + 2);
    /// Плашка под вещью, как ячейка рюкзака, а сама вещь вдвое крупнее. Под ней, через столько точек, — счёт.
    const SLOT: i32 = 2 * SIZE + 4;
    const COUNT: i32 = 3;

    fn size(&self) -> (i32, i32) {
        match self {
            Self::Guess { .. } => GUESS,
            Self::Tale { .. } => Self::SCENE,
            Self::Thing(_, 2..) => (Self::SLOT, Self::SLOT + Self::COUNT + 14),
            Self::Thing(..) | Self::Deed(_) => (Self::SLOT, Self::SLOT),
        }
    }

    /// Стоит ли она слева от слов, а не над ними.
    fn is_beside(&self) -> bool {
        matches!(self, Self::Thing(..) | Self::Deed(_))
    }

    /// Начало координат — её левый верхний угол.
    fn draw(&self, sketch: &mut Canvas) {
        let slot = Rect::new(0., 0., Self::SLOT as f32, Self::SLOT as f32);
        let inside = slot.grow(-2.);
        match self {
            Self::Thing(icon, count) => {
                sketch.rect(slot, SLOT);
                let whole = Rect::new(0., 0., SIZE as f32, SIZE as f32);
                sketch.region(icon, inside, whole, Rgba::WHITE);
                if *count > 1 {
                    let count = format!("×{count}");
                    let left = (Self::SLOT - text::width(&count, 2)) / 2;
                    let corner = Vec2::new(left.into(), (Self::SLOT + Self::COUNT).into());
                    sketch.aside(corner, |sketch| {
                        sketch.enlarged(2., |sketch| text::write(sketch, (0, 0), &count, INK));
                    });
                }
            }
            Self::Deed(picto) => {
                sketch.rect(slot, SLOT);
                picto.draw(sketch, Vec2::new(2., 2.), 2.);
            }
            &Self::Guess {
                npc,
                look,
                home,
                time,
            } => draw_guess(sketch, npc, look, home, time),
            &Self::Tale {
                round,
                line,
                fur,
                time,
            } => {
                let (wide, tall) = Self::SCENE;
                sketch.rect(Rect::new(0., 0., wide as f32, tall as f32), INK);
                sketch.aside(Vec2::new(1., 1.), |sketch| {
                    snapshot(sketch, (Show::Stars(round), line), 2., time, fur);
                });
            }
        }
    }
}

/// Сколько места в плашке и где в ней картинка и слова.
struct Layout {
    size: (i32, i32),
    picture: (i32, i32),
    words: (i32, i32),
}

impl Bubble {
    const ROW: i32 = 9;
    /// От картинки до слов под ней и до слов справа.
    const UNDER: i32 = 4;
    const BESIDE: i32 = 5;

    #[cfg(test)]
    pub(super) fn new(speech: &Speech, columns: usize, low: i32) -> Self {
        Self::told(speech, &speech.text, columns, low, Lang::default())
    }

    /// Облачко со словами `words` вместо слов самой реплики: перевод или реплика друга как есть.
    pub(super) fn told(speech: &Speech, words: &str, columns: usize, low: i32, lang: Lang) -> Self {
        Self {
            lines: text::wrap(words, columns),
            low,
            hangs: false,
            grown: speech.age / GROW,
            alpha: (speech.left / FADE).clamp(0., 1.),
            lang,
            picture: None,
        }
    }

    /// Картинка стоит над словами. А чего ждут — слева от них, как на карточке: облачко остаётся невысоким и не лезет под
    /// полоски котика. Слева она и в плашке, что висит под говорящим.
    fn layout(&self) -> Layout {
        let longest = self.lines.iter().map(|line| text::width(line, 1)).max();
        let (long, rows) = (longest.unwrap_or(0), Self::ROW * self.lines.len() as i32);
        match self.picture.as_ref().map(Picture::size) {
            None => Layout {
                size: (long, rows),
                picture: (0, 0),
                words: (0, 0),
            },
            // Рамка картинки ложится на край самой плашки: поля вокруг неё заняли бы ещё три ряда точек.
            Some((wide, tall)) if self.hangs => {
                let high = (tall - 6).max(rows);
                let across = wide - 4 + Self::BESIDE;
                Layout {
                    size: (across + long, high),
                    picture: (-4, (high + 6 - tall) / 2 - 4),
                    words: (across, (high + 1 - rows) / 2),
                }
            }
            Some((wide, tall)) if self.picture.as_ref().is_some_and(Picture::is_beside) => {
                let (across, high) = (wide + Self::BESIDE, rows.max(tall + 2));
                Layout {
                    size: (across + long, high),
                    picture: (0, (high - 2 - tall) / 2),
                    words: (across, (high + 1 - rows) / 2),
                }
            }
            Some((wide, tall)) => {
                let across = long.max(wide + 1);
                Layout {
                    size: (across, tall + Self::UNDER + rows),
                    picture: ((across - wide) / 2, 0),
                    words: (0, tall + Self::UNDER),
                }
            }
        }
    }

    /// Бледное облачко: этих слов ещё никто, кроме самого котика, не слышал.
    pub(super) fn pale(&mut self) {
        self.alpha *= PALE;
    }

    /// Говорят сверху: плашка висит ниже, хвостиком вверх.
    pub(super) fn hang(&mut self) {
        self.hangs = true;
    }

    /// Поднять облачко, чтобы оно не легло на соседнее.
    pub(super) fn rise(&mut self, up: f32) {
        self.low -= up as i32;
    }

    /// Где в мире стоит выросшее облачко котика в `at`. У края кадра оно сдвигается внутрь.
    pub(super) fn place(&self, at: Vec2, frame: Rect) -> Rect {
        let (wide, tall) = self.layout().size;
        let (wide, tall) = ((wide + 5) as f32, (tall + 4) as f32);
        let most = (wide * 0.5 - 4.).max(0.);
        let (left, right) = (at.x - wide * 0.5, at.x + wide * 0.5);
        let over = (frame.x + MARGIN - left).max(0.) - (right - frame.right() + MARGIN).max(0.);
        let shift = over.round().clamp(-most, most);
        let rise = if self.hangs { 0. } else { tall };
        Rect::new(left + shift, at.y + self.low as f32 - rise, wide, tall)
    }

    /// Рисует облачко над котиком в `at`. Хвостик всегда над котиком.
    pub(super) fn draw(&self, sketch: &mut Canvas, at: Vec2, frame: Rect) {
        let place = self.place(at, frame);
        let (wide, tall, low) = (place.w, place.h, self.low as f32);
        let shift = place.x + wide * 0.5 - at.x;
        // Растёт из хвостика с небольшим перелётом, низ стоит на месте.
        let k = (self.grown.min(1.) - 1.) as f32;
        let share = 0.3 + 0.7 * (1. + 2.7 * k * k * k + 1.7 * k * k);
        let (w, h) = ((wide * share).round(), (tall * share).round());
        let x = (shift * share - w * 0.5).round();
        let (top, tail) = if self.hangs {
            (low, low - 2.)
        } else {
            (low - h, low)
        };
        let paper = Rect::new(x, top, w, h);
        sketch.rect(paper.grow(1.), EDGE.alpha(self.alpha));
        sketch.rect(paper, PAPER.alpha(self.alpha));
        sketch.rect(Rect::new(-1., tail, 3., 2.), PAPER.alpha(self.alpha));
        if self.grown < 0.8 {
            return;
        }
        let left = (shift - wide * 0.5).round() as i32 + 3;
        let top = (place.y - at.y).round() as i32 + 3;
        let Layout { picture, words, .. } = self.layout();
        // Гаснет облачко — картинка уходит раньше него: она не просвечивает.
        if let Some(drawn) = self.picture.as_ref().filter(|_| self.alpha > 0.6) {
            let corner = Vec2::new((left + picture.0).into(), (top + picture.1).into());
            sketch.aside(corner, |sketch| drawn.draw(sketch));
        }
        for (row, line) in (0..).zip(&self.lines) {
            let place = (left + words.0, top + words.1 + Self::ROW * row);
            text::write_in(sketch, self.lang, place, line, INK.alpha(self.alpha));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{
        super::{Gallery, Press},
        *,
    };
    use crate::{screen::Device, worlds, Action};
    use mur_glitch_core::{
        canvas::Draw,
        cat::Look,
        catalog::Item,
        godot::ConfigFile,
        inventory::Stack,
        profile::Profile,
        terrain::Biome,
        world::{GameWorld, KnockStage, WorldFile, WELCOMED},
    };
    use std::rc::Rc;

    const ELDER: usize = 0;
    const GARDENER: usize = 3;

    /// Котик рядом с жителем Мурграда. Дорогу туда он уже знает.
    fn visit(npc: usize) -> Scene {
        let player = worlds::player(&Profile::read(&ConfigFile::default()), Device::Keys);
        beside(GameWorld::new(31337, Biome::Meadow, player), npc)
    }

    /// То же в «Звёздном саду»: имена, просьбы и слова жителей придумал автор мира.
    fn visit_garden(npc: usize) -> Scene {
        let player = worlds::player(&Profile::read(&ConfigFile::default()), Device::Keys);
        let file = include_str!("../../../../worlds/star_garden.json");
        let file = WorldFile::read(file).unwrap();
        beside(file.found(31337, player), npc)
    }

    fn beside(mut world: GameWorld, npc: usize) -> Scene {
        world.explored.fill(1);
        world.hero.position = world.villagers[npc].home.offset(-26., 0.);
        let mut scene = Scene::new(Rc::new(Gallery::new()), world, Look(0), None);
        live(&mut scene, 0.5);
        scene
    }

    fn live(scene: &mut Scene, seconds: f64) {
        for _ in 0..(seconds * 60.) as usize {
            scene.step(|_| false, Press::default());
        }
    }

    fn ask(scene: &mut Scene) {
        scene.step(|action| action == Action::Use, Press::default());
    }

    /// Плашка облачка, если его видно.
    fn paper(list: &[Draw]) -> Option<Rect> {
        list.iter().find_map(|draw| match draw {
            Draw::Rect(rect, color) if *color == PAPER && rect.w > 10. => Some(*rect),
            _ => None,
        })
    }

    #[test]
    fn a_villager_answers_in_a_bubble_over_his_head() {
        let mut scene = visit(ELDER);
        let plate = scene.plate_words().map(|(lines, _)| lines.join(" "));
        assert_eq!(plate.as_deref(), Some("Бабушка Мурлыка. E - поговорить"));
        let place = scene.world.villagers[ELDER].body.at;
        let bubble = |scene: &mut Scene| {
            scene.settle();
            paper(&scene.shine.list)
        };
        assert_eq!(bubble(&mut scene), None);
        ask(&mut scene);
        assert!(scene.notes.notes().is_empty() && scene.lines.lines.is_empty() && !scene.touched);
        let sprout = bubble(&mut scene).unwrap();
        live(&mut scene, 0.5);
        let grown = bubble(&mut scene).unwrap();
        assert!(sprout.w < grown.w && sprout.bottom() == grown.bottom());
        assert!(
            grown.bottom() < place.y + NAME as f32,
            "имя под облачком видно"
        );
        live(&mut scene, 7.);
        assert_eq!(bubble(&mut scene), None);
    }

    /// Ответ жителя в облачке — на языке игрока, как в Godot (`say` переводит реплику). Каждого жителя
    /// спрашиваем по разу, а его ответ читаем на каждом языке.
    #[test]
    fn every_villager_answers_in_the_players_language() {
        let russian = |words: &str| words.chars().any(|ch| matches!(ch, 'А'..='я' | 'Ё' | 'ё'));
        let villagers = visit(ELDER).world.villagers.len();
        let places = [visit, visit_garden];
        let mut heard = Vec::new();
        for (npc, place) in (0..villagers).flat_map(|npc| places.map(|place| (npc, place))) {
            let mut scene = place(npc);
            if scene.world.villagers[npc].is_gone {
                continue;
            }
            ask(&mut scene);
            live(&mut scene, 0.5);
            let Some(said) = scene.world.villagers[npc].body.speech.clone() else {
                continue;
            };
            heard.push(scene.world.npc_name(npc).to_owned());
            for code in ["en", "es", "pt", "id", "tr"] {
                scene.lang = crate::tr::Lang::from_code(code);
                let drawn = text::shown(|| scene.settle());
                let told = scene.tell(&said.text);
                assert!(
                    drawn.iter().any(|words| told.contains(words.as_str())),
                    "{code}: облачка «{told}» не видно"
                );
                let left: Vec<_> = drawn.iter().filter(|words| russian(words)).collect();
                assert!(
                    left.is_empty(),
                    "{code}, {}: «{}» → {left:?}",
                    scene.world.npc_name(npc),
                    said.text
                );
            }
        }
        assert!(heard.len() >= 8, "ответили только {heard:?}");
        assert!(
            heard.contains(&"Настоятельница Мурлыка".into()),
            "{heard:?}"
        );
    }

    /// Новости деревни есть на каждом языке, и имя в них — на нём же.
    #[test]
    fn the_village_gossips_in_the_players_language() {
        use mur_glitch_core::{afar::Name, theater::OwnTale, world::Tiding};
        let russian = |words: &str| words.chars().any(|ch| matches!(ch, 'А'..='я' | 'Ё' | 'ё'));
        let star = Name::numbered(7).unwrap().title();
        for code in ["en", "es", "pt", "id", "tr"] {
            let lang = crate::tr::Lang::from_code(code);
            for tiding in Tiding::ALL {
                let name = match tiding {
                    Tiding::OwnTale => OwnTale::numbered(0).title(),
                    _ => star.as_str(),
                };
                for line in tiding.lines() {
                    let shown = lang.shown(&line.replace("{name}", name)).into_owned();
                    assert!(!russian(&shown), "{code}: {shown}");
                    let own = lang.shown(name);
                    assert_eq!(shown.contains(&*own), line.contains("{name}"), "{shown}");
                }
            }
        }
    }

    /// Роща за озером уже с именем, и наутро житель, к которому подошёл котик, говорит об этом сам.
    #[test]
    fn a_villager_brings_up_the_news_himself() {
        let mut scene = visit(GARDENER);
        let song = &mut scene.world.echo.song;
        (song.color, song.beats, song.awake) = (1, 2, true);
        live(&mut scene, 1.);
        let said = |scene: &Scene| {
            let speech = scene.world.villagers[GARDENER].body.speech.as_ref();
            speech.map(|speech| speech.text.clone())
        };
        assert_eq!(said(&scene), None);
        scene.world.clock.day += 1;
        let mut heard = Vec::new();
        for _ in 0..40 {
            live(&mut scene, 1.);
            scene.world.clock.time = 0.3;
            heard.extend(said(&scene));
        }
        heard.dedup();
        let news = heard
            .iter()
            .filter(|line| line.contains("роща — за одно имя"));
        assert_eq!(news.count(), 1, "{heard:?}");
    }

    /// Котик, которого спросили, кто стучит снизу: его догадка висит над ним.
    fn guessing(npc: usize, device: Device) -> Scene {
        let player = worlds::player(&Profile::read(&ConfigFile::default()), device);
        let mut world = GameWorld::new(31337, Biome::Meadow, player);
        world.knock.stage = KnockStage::Done;
        let mut scene = beside(world, npc);
        ask(&mut scene);
        live(&mut scene, 1.);
        scene
    }

    /// Сколько всего нарисовано на бумаге облачка. За её край не выходит ничего.
    fn on_paper(bubble: &Bubble, at: Vec2, frame: Rect) -> usize {
        let paper = bubble.place(at, frame);
        let mut sketch = Canvas::default();
        sketch.move_to(at);
        bubble.draw(&mut sketch, at, frame);
        let parts = sketch.list.iter().map(Draw::bounds);
        // Хвостик показывает вниз, на котика.
        let parts = parts.filter(|part| part.w > 3. || part.y < paper.bottom() - 2.);
        // Контур вокруг бумаги и полточки на округление.
        let edge = paper.grow(1.6);
        let out: Vec<_> = parts.clone().filter(|part| !edge.encloses(*part)).collect();
        assert!(out.is_empty(), "{out:?} и {paper:?}");
        parts.count()
    }

    /// О чём житель просит, то в облачке и нарисовано: вещь и сколько её ещё нести.
    #[test]
    fn a_request_is_drawn_beside_its_words() {
        for npc in 0..6 {
            let mut scene = visit(npc);
            ask(&mut scene);
            live(&mut scene, 0.5);
            let asked = |scene: &Scene| {
                let body = &scene.world.villagers[npc].body;
                let speech = body.speech.clone().expect("отвечает");
                let bubble = scene.villager_bubble(npc, &speech, -28);
                let plain = scene.bubble(&speech, COLUMNS, -28);
                let frame = Rect::new(body.at.x - 320., body.at.y - 180., 640., 360.);
                let (paper, without) = (bubble.place(body.at, frame), plain.place(body.at, frame));
                let wider = (Picture::SLOT + Bubble::BESIDE) as f32;
                assert_eq!(paper.w - without.w, wider, "{npc}: {}", speech.text);
                match bubble.picture {
                    Some(Picture::Thing(_, count)) => count,
                    _ => panic!("{npc}: {}", speech.text),
                }
            };
            let (item, need) = scene.world.quest(npc, 0);
            assert_eq!(asked(&scene), need as u32, "{npc}");
            scene.world.bag.slots[4] = Stack::new(item, 1);
            scene.world.talk_to(npc);
            assert_eq!(asked(&scene), need as u32 - 1, "{npc}");
            let body = &scene.world.villagers[npc].body;
            let grown = Speech {
                age: 1.,
                ..body.speech.clone().unwrap()
            };
            let bubble = scene.villager_bubble(npc, &grown, -28);
            let frame = Rect::new(body.at.x - 320., body.at.y - 180., 640., 360.);
            assert!(on_paper(&bubble, body.at, frame) > 10);
            // Говорит о другом — и рисовать нечего.
            let other = Speech {
                text: "Мур! С балкона весь город видно.".into(),
                ..grown
            };
            assert!(scene.villager_bubble(npc, &other, -28).picture.is_none());
        }
    }

    /// Догадка ещё и нарисована: картинка стоит в облачке над словами и за бумагу не выходит. У прочих реплик её нет.
    #[test]
    fn a_guess_is_drawn_above_its_words() {
        for npc in 0..6 {
            let scene = guessing(npc, Device::Keys);
            let body = &scene.world.villagers[npc].body;
            let speech = body.speech.as_ref().expect("отвечает");
            assert_eq!(guess_of(&speech.text), Some(npc), "{}", speech.text);
            let frame = Rect::new(body.at.x - 320., body.at.y - 180., 640., 360.);
            let bubble = scene.bubble(speech, COLUMNS, -28);
            let plain = Bubble::told(speech, &speech.text, COLUMNS, -28, scene.lang);
            let (paper, without) = (bubble.place(body.at, frame), plain.place(body.at, frame));
            assert_eq!(paper.h - without.h, (GUESS.1 + Bubble::UNDER) as f32);
            assert!(paper.w >= (GUESS.0 + 5) as f32);
            assert!(on_paper(&bubble, body.at, frame) > 20, "{npc}");
        }
        let mut scene = visit(ELDER);
        ask(&mut scene);
        let speech = scene.world.villagers[ELDER].body.speech.clone().unwrap();
        assert!(scene.bubble(&speech, COLUMNS, -28).picture.is_none());
    }

    /// Слова того, кого видно, лежат поверх тумана, а кто сам в тумане, у того и они под ним.
    #[test]
    fn words_lie_above_the_fog_only_when_the_speaker_is_seen() {
        let scene = guessing(2, Device::Keys);
        let (mut sketch, mut shine) = (Canvas::default(), Canvas::default());
        scene.draw_speech(&mut sketch, Some(&mut shine), scene.frame());
        assert!(sketch.list.is_empty() && !shine.list.is_empty());
        let mut scene = scene;
        scene.world.explored.fill(0);
        let (mut sketch, mut shine) = (Canvas::default(), Canvas::default());
        scene.draw_speech(&mut sketch, Some(&mut shine), scene.frame());
        assert!(!sketch.list.is_empty() && shine.list.is_empty());
    }

    /// Кадры для глаз человека: `MUR_FRAMES=папка cargo test frames_of_guesses -- --ignored`.
    #[test]
    #[ignore = "пишет кадры на диск для глаз человека"]
    fn frames_of_guesses() {
        let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
        for npc in 0..6 {
            let mut scene = guessing(npc, Device::Keys);
            live(&mut scene, 0.6);
            let bytes = scene.shot().into_iter().flat_map(u32::to_le_bytes);
            let (wide, tall) = scene.shape.size;
            let file = format!("guess-{npc}-{wide}x{tall}.bgra");
            std::fs::write(folder.join(file), bytes.collect::<Vec<u8>>()).unwrap();
        }
    }

    /// Кадры для глаз человека: `MUR_FRAMES=папка cargo test frames_of_requests -- --ignored`.
    #[test]
    #[ignore = "пишет кадры на диск для глаз человека"]
    fn frames_of_requests() {
        use crate::screen::Screen;
        let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
        let phone = Screen {
            size: (2400, 1080),
            dpi: 420,
            insets: [96, 0, 0, 0],
        };
        for (screen, home) in [(Screen::default(), Device::Keys), (phone, Device::Touch)] {
            for npc in 0..6 {
                let mut scene = visit(npc);
                scene.fit(screen.frame(), home);
                ask(&mut scene);
                live(&mut scene, 0.8);
                let bytes = scene.shot().into_iter().flat_map(u32::to_le_bytes);
                let (wide, tall) = scene.shape.size;
                let file = format!("request-{home:?}-{npc}-{wide}x{tall}.bgra");
                std::fs::write(folder.join(file), bytes.collect::<Vec<u8>>()).unwrap();
            }
        }
    }

    /// Кадры для глаз человека: `MUR_FRAMES=папка cargo test frames_of_town_news -- --ignored`.
    #[test]
    #[ignore = "пишет кадры на диск для глаз человека"]
    fn frames_of_town_news() {
        use crate::screen::Screen;
        use mur_glitch_core::{godot::Variant, legacy_save::LegacySave};
        let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
        for (name, home) in [("phone", Device::Touch), ("desk", Device::Keys)] {
            for (code, has_star) in [("ru", false), ("ru", true), ("tr", true)] {
                let player = worlds::player(&Profile::read(&ConfigFile::default()), home);
                let mut world = GameWorld::new(31337, Biome::Meadow, player);
                let song = &mut world.echo.song;
                (song.color, song.beats, song.awake) = (1, 2, true);
                if has_star {
                    let mut afar = Variant::Nil;
                    afar.set(
                        "friends",
                        [Variant::Int(41)].into_iter().collect::<Variant>(),
                    );
                    let mut data = world.save();
                    data.get_mut("game").unwrap().set("afar", afar);
                    world = GameWorld::open(LegacySave { data }, player).unwrap();
                }
                let mut scene = beside(world, ELDER);
                let screen = match home {
                    Device::Touch => Screen {
                        size: (2400, 1080),
                        dpi: 420,
                        insets: [96, 0, 0, 0],
                    },
                    _ => Screen::default(),
                };
                scene.fit(screen.frame(), home);
                scene.lang = crate::tr::Lang::from_code(code);
                scene.world.clock.day += 1;
                for npc in 0..scene.world.villagers.len() {
                    let at = scene.world.villagers[npc].body.at;
                    scene.world.hero.teleport(at.offset(-26., 0.));
                    for _ in 0..40 {
                        scene.world.clock.time = 0.3;
                        live(&mut scene, 0.25);
                        let speech = scene.world.villagers[npc].body.speech.as_ref();
                        let game = scene.world.rest.get("game").unwrap();
                        let told = game.int("town_told", 0) >> npc & 1 == 1;
                        if told && speech.is_some_and(|speech| speech.age > 1.) {
                            break;
                        }
                    }
                    let dots = scene.shot();
                    let bytes: Vec<u8> = dots.iter().flat_map(|dot| dot.to_le_bytes()).collect();
                    let (wide, tall) = scene.shape.size;
                    let kind = if has_star { "star" } else { "grove" };
                    let file = format!("{name}_{code}_{kind}_{npc}-{wide}x{tall}.bgra");
                    std::fs::write(folder.join(file), bytes).unwrap();
                }
            }
        }
    }

    #[test]
    fn a_flask_turns_the_villager_under_the_pointer_into_a_beast() {
        let mut scene = visit(ELDER);
        scene.world.bag.selected = 1;
        scene.world.bag.slots[1] = Stack::new(Item::FLASK_MOUSE, 2);
        let plate = |scene: &Scene| scene.plate_words().map(|(lines, _)| lines.join(" "));
        let talks = Some("Бабушка Мурлыка. E - поговорить");
        assert_eq!(plate(&scene).as_deref(), talks);
        let ((left, top), at) = (scene.corner(), scene.world.villagers[ELDER].body.at);
        scene.pointer = (at.x as i32 - left, at.y as i32 - top);
        let throws = Some("ПКМ — бросить склянку: облить друга или жителя");
        assert_eq!(plate(&scene).as_deref(), throws);
        assert!(!scene.click(scene.pointer, true), "правая кнопка бросает");
        let drawn = |scene: &Scene| {
            let mut sketch = Canvas::default();
            scene.draw_cat(
                &mut sketch,
                &scene.world.villagers[ELDER].body,
                &Outfit::default(),
            );
            sketch.list.len()
        };
        let cat = drawn(&scene);
        let press = Press {
            at: scene.pointer,
            second: true,
            ..Press::default()
        };
        scene.step(|_| false, press);
        live(&mut scene, 1.);
        assert!(scene.world.villagers[ELDER].body.spell.is_some());
        assert!(drawn(&scene) < cat / 2, "{} и {cat}", drawn(&scene));
        assert!(scene.touched);
    }

    #[test]
    fn a_bubble_does_not_leave_the_frame() {
        let speech = Speech {
            text: "Мур! С балкона весь город видно.".into(),
            age: 1.,
            left: 1.,
        };
        let frame = Rect::new(1000., 500., 640., 360.);
        for x in [1012., 1300., 1628.] {
            let (mut sketch, at) = (Canvas::default(), Vec2::new(x, 700.));
            sketch.move_to(at);
            Bubble::new(&speech, CITY_COLUMNS, PASSERBY).draw(&mut sketch, at, frame);
            let paper = paper(&sketch.list).unwrap();
            assert!(
                paper.x > frame.x && paper.right() < frame.right(),
                "{x}: {paper:?}"
            );
            assert!(
                paper.x < at.x - 3. && paper.right() > at.x + 3.,
                "хвостик под плашкой"
            );
        }
    }

    #[test]
    fn both_first_quest_messages_are_readable() {
        let mut scene = visit(GARDENER);
        scene.world.bag.slots[4] = Stack::new(Item::FLOWER, 5);
        ask(&mut scene);
        assert!(scene.touched);
        let gift = scene.notes.notes().first().unwrap().original().to_owned();
        assert!(gift.starts_with("Мятка дарит росток света!"));
        scene.check_news(&gift, WELCOMED);
    }
}
