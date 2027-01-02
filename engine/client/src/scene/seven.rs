//! Та же перекличка на каждом экране: огоньки с лицами тех, кто отозвался, облачко над ядром и подсказка для устройства.
#[cfg(test)]
pub(super) mod tests;

use super::{folk::Bubble, Scene};
use crate::tr::Lang;
use mur_glitch_core::{
    canvas::{Canvas, Rect},
    hero,
    math::Vec2,
    world::{Phantom, Speech},
};

const ONE: &str = "Держи E у Радужного ядра — отзовётся «{name}»!";
const MANY: &str = "Держи E у Радужного ядра — новых голосов будет {n}!";
const SONG: &str = "Голосов теперь 7 из 7. Держи E у Радужного ядра — и слушай!";
const FINGER_ONE: &str = "Держи палец на ядре — отзовётся «{name}»!";
const FINGER_MANY: &str = "Держи палец на ядре — новых голосов будет {n}!";
const FINGER_SONG: &str = "Семь голосов! Держи палец на ядре и слушай.";

/// Единственная вставка в целом предложении. Позывной может быть словом каталога, ник — никогда.
fn field<'a>(line: &'a str, key: &str, token: &str) -> Option<&'a str> {
    let (before, after) = key.split_once(token)?;
    line.strip_prefix(before)?.strip_suffix(after)
}

impl Scene {
    pub(super) fn draw_seven(&self, sketch: &mut Canvas, shine: &mut Canvas, frame: Rect) {
        let world = &self.world;
        let Some(show) = &world.rainbow.concert else {
            return;
        };
        let heads = world.cats().enumerate().map(|(i, hero)| {
            let over = if i == world.seated() { 16. } else { 26. };
            hero.position.offset(0., -hero::SIZE.y() * 0.5 - over)
        });
        show.draw(sketch, shine, self.less_glitch, heads);
        show.draw_faces(sketch, world.home, self.less_glitch);
        if world.song_at().is_some() {
            show.draw_notes(sketch, self.less_glitch, self.listeners());
        }
        if let Some((words, at, age, left)) = show.speech() {
            let speech = Speech {
                text: self.seven_bubble(words),
                age,
                left,
            };
            let width = if show.is_solo_voice() { 24 } else { 12 };
            let bubble = Bubble::told(&speech, &speech.text, width, 0, self.lang);
            sketch.aside(at, |sketch| bubble.draw(sketch, at, frame));
        }
    }

    /// Головы тех, кто слушает: теней и заколдованных ниндзя. Мотыльков в стае много, и нотка у них одна на всех.
    pub(super) fn listeners(&self) -> impl Iterator<Item = Vec2> + '_ {
        let phantoms = &self.world.phantoms;
        let leads = move |(i, shade): &(usize, &Phantom)| {
            let mut others = phantoms[..*i].iter();
            !shade.flies() || !others.any(|other| other.pack == shade.pack)
        };
        let shades = phantoms.iter().enumerate().filter(leads);
        let shades = shades.map(|(_, shade)| (shade.position, shade.size().y()));
        let ninjas = self.world.ninjas.iter();
        let ninjas = ninjas.filter(|ninja| ninja.is_spelled());
        let ninjas = ninjas.map(|ninja| (ninja.position, hero::SIZE.y()));
        let heads = shades.chain(ninjas);
        heads.map(|(at, tall)| at.offset(0., -0.5 * tall))
    }

    /// Сначала надпись и клавиша, потом позывной: позывной не может превратиться в кнопку стика.
    pub(super) fn seven_advice(&self, line: &str) -> String {
        let (way, detail) = line
            .rsplit_once(" · ")
            .map_or((None, line), |(a, b)| (Some(a), b));
        let lang = self.lang;
        let button = |key, touch| {
            if self.by_touch() {
                lang.text(touch).to_owned()
            } else {
                self.labels().line_in(lang, key, lang.text(key))
            }
        };
        let mut hint = if let Some(name) = field(detail, ONE, "{name}") {
            button(ONE, FINGER_ONE).replace("{name}", lang.text(name))
        } else if let Some(n) = field(detail, MANY, "{n}") {
            button(MANY, FINGER_MANY).replace("{n}", n)
        } else if detail == SONG {
            button(SONG, FINGER_SONG)
        } else {
            return self.tell(line);
        };
        if let Some(way) = way {
            hint = format!("{} · {hint}", self.tell(way));
        }
        hint
    }

    pub(super) fn seven_bubble(&self, line: &str) -> String {
        let lang = self.lang;
        if lang == Lang::default() {
            return line.into();
        }
        if let Some(name) = field(line, "Я — {name}!", "{name}") {
            return lang.fill("Я — {name}!", &[("name", lang.text(name))]);
        }
        // Двойник, у которого теперь есть своё имя.
        if let Some(name) = field(line, "А я — {name}!", "{name}") {
            let name = lang.song(name).unwrap_or_else(|| name.into());
            return lang.fill("А я — {name}!", &[("name", &name)]);
        }
        if let Some(name) = line
            .strip_prefix('…')
            .and_then(|name| name.strip_suffix('…'))
        {
            return format!("…{}…", lang.text(name));
        }
        if let Some(who) = field(line, "Мур, {who}!", "{who}") {
            let fallback;
            let who = if who == "это ты" && !self.named_eighth() {
                fallback = lang.lower_first(lang.text("Это ты"));
                &fallback
            } else {
                who
            };
            return lang.fill("Мур, {who}!", &[("who", who)]);
        }
        for end in ['!', '…'] {
            if let Some(sung) = line.strip_suffix(end).and_then(|name| lang.song(name)) {
                return format!("{sung}{end}");
            }
        }
        lang.text(line).into()
    }

    fn named_eighth(&self) -> bool {
        (0..self.world.players())
            .map(|i| self.world.nick_of(i))
            .any(|nick| !nick.is_empty() && nick != mur_glitch_core::profile::DEFAULT_NICK)
    }

    /// Только строки этой главы. Они не содержат клавиш: даже ник «E» должен остаться «E» на геймпаде.
    pub(super) fn seven_news(&self, line: &str) -> Option<String> {
        let lang = self.lang;
        const FLY: &str = "Мы ждём тебя у рощи «{name}»! Ночью загляни в телескоп, коснись наших огоньков и лети.";
        if let Some(name) = field(line, FLY, "{name}") {
            return Some(lang.fill(FLY, &[("name", &lang.song(name)?)]));
        }
        const ROAD: &str = "Коснись огоньков и лети к роще «{name}»";
        if let Some(name) = field(line, ROAD, "{name}") {
            return Some(lang.fill(ROAD, &[("name", &lang.song(name)?)]));
        }
        // Сначала отделить конец с заданным именем рощи, затем ник: он может содержать даже кавычки.
        const GIFT: &str = "{who} сажает семечко у рощи «{name}»! Ночью загляни в телескоп, коснись огоньков и лети туда же.";
        let (_, tail) = GIFT.split_once("{who}")?;
        let (middle, end) = tail.split_once("{name}")?;
        if let Some((who, name)) = line.strip_suffix(end).and_then(|s| s.rsplit_once(middle)) {
            let translated = lang.song(name)?;
            return Some(lang.fill(GIFT, &[("who", who), ("name", &translated)]));
        }
        const EIGHTH: &str = "«А кто восьмой?» — спрашивает семёрка. {who}!";
        if let Some(who) = field(line, EIGHTH, "{who}") {
            let who = if who == "Это ты" && !self.named_eighth() {
                lang.text("Это ты")
            } else {
                who
            };
            return Some(lang.fill(EIGHTH, &[("who", who)]));
        }
        if lang == Lang::default() {
            return None;
        }
        if let Some(n) = field(
            line,
            "На перекличке {n} из 7! Кто молчит, видно в журнале: его письмо ещё не сложено.",
            "{n}",
        ) {
            return Some(lang.fill(
                "На перекличке {n} из 7! Кто молчит, видно в журнале: его письмо ещё не сложено.",
                &[("n", n)],
            ));
        }
        let key = "«{name}!» Котёнок запел первым, сам! Это имя твоей рощи.";
        if let Some(name) = field(line, key, "{name}") {
            return Some(lang.fill(key, &[("name", &lang.song(name)?)]));
        }
        if line == "Зелёнчик: Бип! Я понял, что передать: «Я здесь, отзовись!»"
        {
            return Some(format!(
                "{}: {}",
                lang.text("Зелёнчик"),
                lang.text("Бип! Я понял, что передать: «Я здесь, отзовись!»")
            ));
        }
        None
    }
}
