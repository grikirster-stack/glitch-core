//! Итоги рассвета поверх игры (scripts/ui/day_recap.gd). Окна прерывают чтение.
use super::{
    hud::DAY_BOTTOM,
    now::{grow, holds, Area},
    Scene,
};
use crate::{render::Canvas, text, title};
use mur_glitch_core::world::recap::{goal, Report};

const SHOW: f64 = 12.;
/// Так ядро разделяет награду за рассвет и доход хозяйства.
const REWARD_GAP: &str = "   ·   ";
const PAD: i32 = 6;
const ROW: i32 = 11;

#[derive(Default)]
pub(super) struct Recap {
    left: f64,
    title: String,
    reward: String,
    facts: Vec<String>,
    busy: bool,
}

impl Recap {
    pub(super) fn begin(&mut self, report: Report, net: i64) {
        self.left = SHOW;
        self.title = report.title();
        self.reward = report.reward(net);
        self.facts = report.facts();
        // Если все рыбки за рассвет, они есть только в строке награды.
        let only_bonus = report.counts.fish > 0 && report.counts.fish <= report.bonus;
        self.busy = self.facts.len() + usize::from(only_bonus) > 3;
    }

    pub(super) fn dismiss(&mut self) {
        self.left = 0.;
    }
}

struct Sheet {
    area: Area,
    title_size: i32,
    lines: Vec<(String, u32)>,
}

impl Scene {
    pub(super) fn begin_recap(&mut self) {
        if self.world.is_workshop() {
            return;
        }
        let day = self.world.clock.day;
        let morning = if self.world.danger() <= 0. {
            format!("День {day}. Доброе утро!")
        } else {
            format!("День {day}. Тени стали хитрее.")
        };
        self.say_with_ink(&morning, Some(0xe6e6b3));
        // В главе итогов нет: она ведёт своим шагом.
        let Some(report) = self.world.day_report() else {
            return;
        };
        let net = self
            .world
            .household(self.world.uid)
            .map_or(0, |h| h.yesterday());
        self.recap.begin(report, net);
        let line = report.line();
        if !line.is_empty() {
            self.say_with_ink(&line, Some(0xd1f2ff));
        }
    }

    pub(super) fn reading_recap(&self) -> bool {
        self.recap.left > 0.
            && !self.has_window()
            && !self.world.is_workshop()
            && self.respite.is_none()
            && !self.world.hero.is_dead()
            && self.world.voyage.flight.is_none()
            && self.world.rainbow.concert.is_none()
            && self.waiting_words().is_none()
            && self.paper.is_none()
            && self.discovery.opacity() <= 0.
            && self.heading.is_away()
    }

    pub(super) fn age_recap(&mut self, dt: f64) {
        // Пока отчёт не помещается на экране, время чтения сохраняется.
        if self.reading_recap() && self.recap_room().is_some() {
            self.recap.left = (self.recap.left - dt).max(0.);
        }
    }

    fn recap_close(&self, [x, y, w, _]: Area) -> Area {
        let side = if self.by_touch() { 44 } else { 30 };
        [x + w - side - 3, y + 3, side, side]
    }

    /// Над героем, под часами. Пробуем встать рядом с «Сейчас», а также ниже
    /// каждой плашки. На низком экране у длинного итога больше места в ширину.
    fn recap_room(&self) -> Option<Area> {
        let (width, height) = self.shape.size;
        let [left, top, right, bottom] = self.shape.insets;
        let (start, end) = (left + PAD, width - right - PAD);
        let high = top + DAY_BOTTOM + PAD;
        let low = (height / 2 - 22).min(height - bottom - PAD);
        let max_width = if self.recap.busy && height < 440 {
            580
        } else {
            438
        };
        let mut busy = self.panels();
        busy.extend(self.pad_areas());
        for area in &mut busy {
            *area = grow(*area, 4);
        }
        busy.retain(|&[_, y, _, h]| y < low && y + h > high);
        busy.sort_unstable_by_key(|r| r[0]);
        let tops = std::iter::once(high).chain(busy.iter().map(|r| r[1] + r[3]));
        let mut best = None;
        let mut score = 0;
        for y in tops.filter(|&y| low - y >= 54) {
            let mut x = start;
            let obstacles = busy.iter().copied().filter(|r| r[1] + r[3] > y);
            for [u, _, w, _] in obstacles.chain([[end, y, 0, 0]]) {
                let edge = u.min(end);
                let wide = (edge - x).min(max_width);
                let space = (wide - 54) * (low - y - 20);
                if wide >= 176 && space > score {
                    let at = ((width - wide) / 2).clamp(x, edge - wide);
                    best = Some([at, y, wide, low - y]);
                    score = space;
                }
                x = x.max(u + w);
            }
        }
        best
    }

    fn recap_sheet(&self) -> Option<Sheet> {
        if !self.reading_recap() {
            return None;
        }
        let room @ [x, top, w, h] = self.recap_room()?;
        let side = self.recap_close(room)[2];
        let width = w - 2 * PAD - side;
        let letters = text::fit(width);
        let title_size = if h >= 80 && text::width(&self.lang.shown(&self.recap.title), 2) <= width
        {
            2
        } else {
            1
        };
        let header = 2 * PAD + 7 * title_size + 2;
        let rows = ((h - header) / ROW) as usize;
        // Итоги собраны по-русски: на язык игрока их переводят здесь, по частям.
        let lang = self.lang;
        let today = self.now.card.as_ref().map_or_else(String::new, |card| {
            self.tell(&goal(&card.text, card.have.into(), card.need.into()))
        });
        let target = text::wrap(&today, letters);
        let reward = self.recap.reward.split(REWARD_GAP);
        let reward: Vec<_> = reward.map(|part| lang.shown(part).into_owned()).collect();
        let mut reward = text::wrap(&reward.join(REWARD_GAP), letters);
        let mut fair = text::wrap(&lang.shown(&self.world.fair_recap()), letters);
        // Оставим по строке под цель и место, даже если награда длинная.
        let room = rows.saturating_sub(usize::from(!target.is_empty()));
        reward.truncate(room.saturating_sub(usize::from(!fair.is_empty())));
        fair.truncate(room - reward.len());
        // Последние дела можно прочесть в ленте. Цель нового дня важнее.
        let facts: Vec<_> = self
            .recap
            .facts
            .iter()
            .map(|fact| lang.shown(fact))
            .collect();
        let mut n = facts.len();
        let facts = loop {
            let lines = text::wrap(&facts[..n].join("  ·  "), letters);
            if n == 0 || reward.len() + fair.len() + lines.len() + target.len() <= rows {
                break lines;
            }
            n -= 1;
        };
        let mut lines = Vec::new();
        for (group, ink) in [
            (reward, title::GOLD),
            (fair, title::GOLD),
            (facts, title::LIGHT),
            (target, title::TEXT),
        ] {
            for line in group {
                if lines.len() == rows {
                    break;
                }
                lines.push((text::cut(&line, letters), ink));
            }
        }
        let tall = (header + ROW * lines.len() as i32).max(side + 6);
        let y = (self.shape.insets[1] + 39).clamp(top, top + h - tall);
        Some(Sheet {
            area: [x, y, w, tall],
            title_size,
            lines,
        })
    }

    pub(super) fn recap_area(&self) -> Option<Area> {
        Some(self.recap_sheet()?.area)
    }

    pub(crate) fn press_recap(&mut self, at: (i32, i32), primary: bool) -> bool {
        let Some(area) = self.recap_area().filter(|&area| holds(area, at)) else {
            return false;
        };
        if primary && holds(self.recap_close(area), at) {
            self.recap.dismiss();
        }
        true
    }

    pub(super) fn draw_recap(&self, c: &mut Canvas) {
        let Some(sheet) = self.recap_sheet() else {
            return;
        };
        let [x, y, w, h] = sheet.area;
        title::panel(c, (x, y, w, h), title::BORDER, title::BACKGROUND);
        let [u, v, side, _] = self.recap_close(sheet.area);
        let pointed =
            self.device == crate::screen::Device::Keys && holds([u, v, side, side], self.pointer);
        title::control(c, (u, v, side, side), pointed);
        c.symbol(
            u + side / 2 - 5,
            v + side / 2 - 5,
            2,
            &[17, 10, 4, 10, 17],
            5,
            title::TEXT,
        );
        let size = sheet.title_size;
        let title = self.lang.shown(&self.recap.title);
        let title = text::cut(&title, text::fit((w - 2 * PAD - side) / size));
        c.label(x + PAD, y + PAD, size, &title, title::MINT);
        let mut row = y + PAD + 7 * size + 5;
        for (line, ink) in sheet.lines {
            c.label(x + PAD, row, 1, &line, ink);
            row += ROW;
        }
    }
}

#[test]
fn the_open_report_picks_up_the_fair_table_without_a_second_dawn() {
    use crate::scene::tests::terrace;
    use mur_glitch_core::{
        fair::Yard,
        godot::Variant,
        legacy_save::LegacySave,
        skills::Skills,
        world::{recap::Marks, work::Deal, Command, FairAct, FairRule, GameWorld, Outcome, Player},
    };
    let mut scene = terrace();
    scene.world.clock.day = 2;
    scene.world.set_fair_rule(FairRule::Fair);
    let joined = scene
        .world
        .fulfil(Command::Trade(Deal::Fair(FairAct::Join)));
    assert!(matches!(joined, Outcome::Trade(Some(Ok(_)))), "{joined:?}");
    scene.step_now();
    assert!(scene.now.card.is_some());
    scene.recap.begin(
        Report {
            day: 1,
            bonus: 3,
            counts: Marks {
                fish: 35,
                mined: 371,
                ore: 32,
                explored: 987,
                placed: 18,
                crafted: 6,
                kills: 14,
            },
        },
        3,
    );
    let shown = |scene: &Scene| scene.recap_sheet().unwrap().lines;
    let before = shown(&scene);
    assert!(!before.iter().any(|(s, _)| s.starts_with("Ярмарка")));
    let left = scene.recap.left;
    let mut data = scene.world.save();
    let fair = data
        .get_mut("game")
        .unwrap()
        .get_mut("neighbor_fair")
        .unwrap();
    let Some(Variant::Array(rows)) = fair.get_mut("yards") else {
        panic!("нет таблицы дворов")
    };
    for row in rows {
        let mut yard = Yard::read(row).unwrap();
        yard.history = vec![if yard.is_neighbor() { 15 } else { 18 }; 3];
        *row = yard.save();
    }
    let player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };
    scene.world = GameWorld::open(LegacySave { data }, player).unwrap();
    let after = shown(&scene);
    let expected = "Ярмарка: место 1 из 3 · за смену 18 очк.";
    assert_eq!(scene.world.fair_recap(), expected);
    assert!(
        after
            .iter()
            .any(|(s, ink)| s == expected && *ink == title::GOLD),
        "{after:?}"
    );
    assert!(
        after
            .iter()
            .any(|(s, ink)| s.starts_with("Сегодня") && *ink == title::TEXT),
        "{after:?}"
    );
    assert_eq!(scene.recap.left, left);
    scene.world.set_fair_rule(FairRule::Off);
    assert_eq!(shown(&scene), before);
}
