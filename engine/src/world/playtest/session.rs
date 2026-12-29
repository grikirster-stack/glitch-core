//! Тот же прогон одной записью: её пишет в дневник сессий сервер (docs/server.md). Читает дневник
//! tools/server/diary_report.py, поэтому ключи здесь те же, что у сервера на Godot (`PlayDiary.record`).

use super::{super::grave::cause, Busy, Chore, GameWorld, Record, Run, Sum, SECOND};
use crate::{
    godot::{Dictionary, Variant},
    hash,
};
use alloc::{format, string::String, vec, vec::Vec};

/// Дела записи по порядку. С кем он говорил, стоит отдельно, а переложенные рыбки — не доход и не трата.
const DONE: [Chore; 16] = [
    Chore::Dig,
    Chore::Chop,
    Chore::Place,
    Chore::Build,
    Chore::Sow,
    Chore::Make,
    Chore::Dispel,
    Chore::Eat,
    Chore::Store,
    Chore::Teach,
    Chore::Feast,
    Chore::Read,
    Chore::Story,
    Chore::Full,
    Chore::Earn,
    Chore::Spend,
];

/// Как дело зовётся в записи.
const fn key(chore: Chore) -> &'static str {
    match chore {
        Chore::Dig => "dig",
        Chore::Chop => "chop",
        Chore::Place => "place",
        Chore::Build => "build",
        Chore::Sow => "plant",
        Chore::Make => "craft",
        Chore::Dispel => "kill",
        Chore::Eat => "eat",
        Chore::Store => "cargo",
        Chore::Teach => "teach",
        Chore::Feast => "feast",
        Chore::Talk => "talk",
        Chore::Read => "read",
        Chore::Story => "story",
        Chore::Full => "full",
        Chore::Earn => "fish",
        Chore::Spend => "spend",
        Chore::Move => "move",
    }
}

fn fields<'a>(rows: impl IntoIterator<Item = (&'a str, Variant)>) -> Variant {
    let rows = rows.into_iter();
    let rows = rows.map(|(name, value)| (Variant::from(name), value));
    Variant::Dictionary(Dictionary(rows.collect()))
}

/// «Имя → сколько», самое частое первым.
fn table(sum: &Sum) -> Variant {
    let rows = sum.ranked().into_iter();
    fields(rows.map(|(name, count)| (name, count.into())))
}

impl Record {
    /// Короткая запись: ни строк, ни карты пути. На сервере их никто не спросит, а котиков там много.
    pub fn brief(world: &mut GameWorld) -> Self {
        Self {
            is_brief: true,
            ..Self::new(world)
        }
    }

    /// Метка игрока в дневнике: по ней видно, что пришёл тот же котик, а его номера профиля в ней нет.
    pub fn tag(uid: i64) -> String {
        format!("{:08x}", hash::list([hash::int(uid), hash::text("diary")]))
    }

    /// Сколько секунд он играл.
    pub fn seconds(&self) -> i64 {
        self.now / SECOND
    }

    /// Чем он был занят, где был и что сделал.
    pub fn session(&self) -> Variant {
        let done = DONE.into_iter().map(|chore| (chore, self.total.of(chore)));
        let done = done.filter(|(_, sum)| !sum.is_empty());
        let mut deaths = Sum::default();
        for (hurt, _) in &self.deaths {
            deaths.add(cause(*hurt), 1);
        }
        let finds = self.finds.iter();
        let finds = finds.map(|(at, name)| {
            let row = vec![(at / SECOND).into(), name.as_str().into()];
            Variant::Array(row)
        });
        let busy = self.busy().into_iter();
        let busy = busy.map(|(busy, seconds)| (busy.word(), seconds.into()));
        let Run {
            busy: longest,
            seconds,
            since,
        } = self.longest;
        let longest = if seconds > 0 { longest.word() } else { "" };
        let longest = vec![longest.into(), seconds.into(), (since / SECOND).into()];
        fields([
            ("sec", self.seconds().into()),
            ("activity", fields(busy)),
            ("areas", table(&self.places)),
            (
                "did",
                fields(done.map(|(chore, sum)| (key(chore), table(sum)))),
            ),
            ("talked", table(self.total.of(Chore::Talk))),
            ("firsts", Variant::Array(finds.collect::<Vec<_>>())),
            ("deaths", table(&deaths)),
            ("walked", (self.path as i64).into()),
            ("deepest", self.deepest.into()),
            ("longest", Variant::Array(longest)),
        ])
    }

    /// То же одной строкой, для журнала: «больше всего — строил (40 %) и копал (25 %); дольше всего подряд — …».
    pub fn headline(&self) -> String {
        let gist = self.gist();
        gist.unwrap_or_else(|| Busy::Stood.word().into())
    }
}
