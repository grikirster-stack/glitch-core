//! «Котики в игре» на сервере: кто играет и с кем котик делит хозяйство (`PauseMenu.refresh_cats`). Что может друг —
//! engine/src/world/owners/friends.rs.
use super::{Area, Button, Page, Scene, Sheet, Wish, DIM, GOOD, STAGE, TEXT, WARN};
use crate::{
    render::Canvas,
    scene::talk::toggled,
    text::{self, wrap},
    title,
};
use mur_glitch_core::cat::Look;

const LEAD: &str =
    "Делить хозяйство с другом: он берёт из твоих сундуков, а твои работники без тебя кладут и в \
                    его.";
const NOBODY: &str = "Других котиков в игре пока нет.";
/// Место портрета перед ником.
const FACE: i32 = 36;

/// Лист под мышь и под палец.
struct Leaf {
    /// Сколько на нём котиков, ширина строки и её высота вместе с просветом.
    count: usize,
    wide: i32,
    tall: i32,
    /// Ширина кнопок «Делить хозяйство» и «Скрыть рисунок».
    button: i32,
    art: i32,
    /// Столько строк держим под слова: ответ бывает длиннее, и котики от него не прыгают.
    speech: i32,
}

static DESK: Leaf = Leaf {
    count: 5,
    wide: 470,
    tall: 38,
    button: 170,
    art: 130,
    speech: 3,
};
static THUMBS: Leaf = Leaf {
    count: 3,
    wide: 612,
    tall: 54,
    button: 240,
    art: 204,
    speech: 3,
};

/// Котик на странице.
struct Kitty {
    uid: i64,
    nick: String,
    /// Каков он собой. `None` — друг, которого сейчас нет в игре.
    look: Option<Look>,
    /// Он в другом краю. Хозяйство у каждого края своё, и позвать в него можно только того, кто рядом.
    is_far: bool,
    /// Общее ли с ним хозяйство.
    is_friend: bool,
    /// Вышил ли он что-нибудь в Ателье.
    has_art: bool,
}

/// Строка страницы, готовая к рисованию: где она, портрет и ник.
pub(super) struct Row(pub(super) Area, pub(super) Option<Look>, pub(super) String);

impl Scene {
    /// Кто играет здесь, за ними — кто в других краях, а потом друзья хозяйства, которых сейчас нет: убрать можно и их.
    fn kitties(&self) -> Vec<Kitty> {
        let world = &self.world;
        let friends = world.farm_friends();
        let others = (0..world.players()).filter(|&who| who != world.seated());
        let here = others.map(|who| {
            let uid = world.uid_of(who);
            Kitty {
                uid,
                nick: world.name_by(uid).into(),
                look: Some(Look(world.face_of(who))),
                is_far: false,
                is_friend: friends.contains(&uid),
                has_art: world.sewn_of(who).is_any(),
            }
        });
        let far = world.far_friends.iter().map(|friend| Kitty {
            uid: friend.uid,
            nick: format!("{} · {}", friend.nick, self.far_place(friend)),
            look: Some(Look(friend.face)),
            is_far: true,
            is_friend: friends.contains(&friend.uid),
            has_art: false,
        });
        let plays = |uid: i64| world.seat_of(uid).is_some() || world.far_friend(uid).is_some();
        let away = friends.iter().filter(|&&uid| !plays(uid));
        let away = away.map(|&uid| {
            let name = match world.nick_by(uid) {
                "" => self.lang.text("Котик"),
                nick => nick,
            };
            Kitty {
                uid,
                nick: self.lang.text("%s · не в игре").replace("%s", name),
                look: None,
                is_far: false,
                is_friend: true,
                has_art: false,
            }
        });
        here.chain(far).chain(away).collect()
    }

    pub(super) fn lay_cats(&self, leaf: usize) -> Sheet {
        let (sizes, plan) = (self.sizes(), if self.phone { &THUMBS } else { &DESK });
        let all = self.kitties();
        let leaves = all.len().div_ceil(plan.count).max(1);
        let leaf = leaf % leaves;
        let rows = if leaves > 1 { plan.count } else { all.len() } as i32;

        // Первая строка слов стоит там, где у других страниц строка под названием.
        let line = sizes.line();
        let foot = sizes.gap + sizes.tall;
        let high = (plan.speech - 1) * line + rows * plan.tall + foot;
        let (frame, top) = self.lay((plan.wide, high));
        let told = self.pause.as_ref().map_or("", |pause| &pause.told.0);
        let words = match told {
            "" if all.is_empty() => NOBODY,
            "" => LEAD,
            told => told,
        };
        let words = wrap(&self.in_lang(words), text::fit(plan.wide / sizes.big));
        let speech = (0..).zip(words).map(|(n, words)| {
            let y = top - line - 6 + n * line;
            (Area(frame.0, y, frame.2, 7 * sizes.big), words)
        });

        let left = (STAGE.size.0 - plan.wide) / 2;
        let first = top + (plan.speech - 1) * line;
        let (mut buttons, mut cats) = (Vec::new(), Vec::new());
        for (n, kitty) in (0..).zip(all.into_iter().skip(leaf * plan.count).take(plan.count)) {
            let row = Area(left, first + n * plan.tall, plan.wide, plan.tall);
            let button = Area(
                left + plan.wide - plan.button,
                row.1 + (row.3 - sizes.tall) / 2,
                plan.button,
                sizes.tall,
            );
            let words = if kitty.is_friend {
                "Не делить хозяйство"
            } else {
                "Делить хозяйство"
            };
            let deed = Button::Farm {
                with: kitty.uid,
                shares: !kitty.is_friend,
            };
            let mut room = plan.wide;
            if kitty.is_friend || !kitty.is_far {
                buttons.push((deed, button, words.into()));
                room -= plan.button + sizes.gap;
            }
            // Настройка «Рисунки других котиков» прячет сразу все, и тогда выбирать не из чего.
            if kitty.has_art && self.shows_drawings {
                let words = if self.hidden.contains_key(&kitty.uid) {
                    "Показать рисунок"
                } else {
                    "Скрыть рисунок"
                };
                let place = Area(
                    button.0 - sizes.gap - plan.art,
                    button.1,
                    plan.art,
                    button.3,
                );
                buttons.push((Button::Drawing(kitty.uid), place, words.into()));
                room -= plan.art + sizes.gap;
            }
            cats.push(Row(Area(row.0, row.1, room, row.3), kitty.look, kitty.nick));
        }

        let mut list = Vec::new();
        if self.has_company() {
            list.push((Button::Call, "Перекличка"));
        }
        if self.can_chat() {
            list.push((Button::Talk, "Чат"));
        }
        if leaves > 1 {
            let next = (leaf + 1) % leaves;
            let words = if next == 0 {
                "К началу"
            } else {
                "Дальше"
            };
            list.push((Button::Turn(Page::Cats(next)), words));
        }
        list.push((Button::Turn(Page::Menu), "Назад"));
        buttons.extend(self.foot(frame, list));
        Sheet {
            frame: Some(frame),
            title: "Котики в игре",
            speech: speech.collect(),
            buttons,
            cats,
            ..Sheet::default()
        }
    }

    /// Скрыть рисунок этого котика на своём экране или вернуть его. Запомнит это профиль.
    pub(super) fn turn_eye(&mut self, uid: i64) -> Wish {
        let nick = self.world.name_by(uid).to_owned();
        let words = if self.hidden.contains_key(&uid) {
            format!("Рисунок котика {nick} снова виден.")
        } else {
            format!("Рисунок котика {nick} скрыт — только у тебя на экране.")
        };
        if let Some(pause) = &mut self.pause {
            pause.told = (words, true);
        }
        Wish::Set("access", "hidden", toggled(&self.hidden, uid, &nick))
    }

    /// Ответ мира на «Делить хозяйство».
    pub(in crate::scene) fn tell_farm(&mut self, answer: Result<String, String>) {
        let is_good = answer.is_ok();
        let (Ok(words) | Err(words)) = answer;
        match &mut self.pause {
            Some(pause) => pause.told = (words, is_good),
            None => self.say(&words),
        }
    }

    pub(super) fn draw_cats(&self, canvas: &mut Canvas, sheet: &Sheet) {
        let big = self.sizes().big;
        let told = self.pause.as_ref().map(|pause| &pause.told);
        let color = match told {
            Some((words, is_good)) if !words.is_empty() => [WARN, GOOD][usize::from(*is_good)],
            _ => DIM,
        };
        for (area, words) in &sheet.speech {
            canvas.centred(*area, big, words, color);
        }
        for Row(Area(x, y, wide, tall), look, nick) in &sheet.cats {
            if let Some(look) = *look {
                title::kitty(canvas, (x + FACE / 2 - 2, y + tall / 2), look);
            }
            let room = wide - FACE;
            let size = if text::width(nick, big) <= room {
                big
            } else {
                1
            };
            let color = if look.is_some() { TEXT } else { DIM };
            canvas.label(x + FACE, y + (tall - 7 * size) / 2, size, nick, color);
        }
    }
}
