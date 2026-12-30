//! Узор для друга: рисунок с грудки или с шапки одной строкой текста (ADR-033 § 4, `scripts/core/friend_share.gd`).
//! В ней одни клетки, без ника и названия. Присланный узор ложится на ткань точками: нарядов и ниток он не меняет.
use super::{encode, used, Atelier, Canvas, ConfigFile, HatPatch, Patch, Variant};
use crate::{base64, deflate, dna};
use alloc::{string::String, vec::Vec};

/// С чего начинается код.
pub const PREFIX: &str = "murcopy1:";
/// Столько присланных узоров помним для грудки и ещё столько же для шапки.
pub const MOST: usize = 12;
/// Раздел и поле профиля, где они лежат.
pub const FIELD: (&str, &str) = ("friend_share", "patches");

const MAGIC: [u8; 4] = *b"MURC";
const VERSION: u32 = 1;
/// Длиннее код не бывает и у схемы (`FriendShare.SCHEME_LIMIT`).
const LONGEST: usize = 22_000;

const MISSING: &str = "Скопируй сообщение друга с узором целиком и нажми ещё раз.";
const TORN: &str = "Код узора оборван. Скопируй сообщение друга целиком.";
const NEWER: &str = "Этот узор из новой версии игры. Сначала обнови её.";
const FOREIGN: &str = "В этом сообщении не узор для вышивки.";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Gift {
    Chest(Patch),
    Hat(HatPatch),
}

/// Что стало с узором друга.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Taken {
    New,
    /// Такой уже есть.
    Known,
    /// Место кончилось.
    Full,
}

impl Atelier {
    /// Рисунок с этого холста. Пустой отправлять незачем.
    pub fn gift(&self, canvas: Canvas) -> Option<Gift> {
        let gift = match canvas {
            Canvas::Chest => Gift::Chest(*self.chest()),
            Canvas::Hat => Gift::Hat(*self.hat()),
        };
        gift.drawn()
    }
}

impl Gift {
    pub fn canvas(&self) -> Canvas {
        match self {
            Self::Chest(_) => Canvas::Chest,
            Self::Hat(_) => Canvas::Hat,
        }
    }

    pub fn cells(&self) -> &[u8] {
        match self {
            Self::Chest(cells) => cells,
            Self::Hat(cells) => cells,
        }
    }

    fn drawn(self) -> Option<Self> {
        (used(self.cells()) > 0).then_some(self)
    }

    /// По цифре на клетку. Сколько их, такой и холст.
    fn read(cells: &str) -> Option<Self> {
        let chest = dna::patch(cells).map(Self::Chest);
        let hat = || dna::hat_patch(cells).map(Self::Hat);
        chest.or_else(hat)?.drawn()
    }

    /// Код узора одной строкой.
    pub fn code(&self) -> String {
        let kind = match self {
            Self::Chest(_) => "patch",
            // Шапок игра на Godot не отправляла и такой код не примет.
            Self::Hat(_) => "hat",
        };
        let mut copy = Variant::Nil;
        copy.set("cells", encode(self.cells()));
        copy.set("kind", kind);
        pack(&copy.to_json(), VERSION)
    }

    /// Узор из сообщения друга. Код узнаём и среди других слов.
    pub fn decode(message: &str) -> Result<Self, &'static str> {
        let (_, tail) = message.split_once(PREFIX).ok_or(MISSING)?;
        let is_digit = |letter: &char| letter.is_ascii_alphanumeric() || "+/".contains(*letter);
        let mut code: String = tail.chars().take_while(is_digit).take(LONGEST).collect();
        // Одна лишняя буква прилипла из слов вокруг, а знаки «=» в конце могли по дороге потеряться.
        if code.len() % 4 == 1 {
            code.pop();
        }
        while !code.len().is_multiple_of(4) {
            code.push('=');
        }
        let copy = base64::decode(&code).ok_or(TORN)?;
        let (magic, rest) = copy.split_first_chunk().ok_or(TORN)?;
        let (version, rest) = rest.split_first_chunk().ok_or(TORN)?;
        let (size, packed) = rest.split_first_chunk().ok_or(TORN)?;
        if *magic != MAGIC {
            return Err(TORN);
        }
        if u32::from_le_bytes(*version) > VERSION {
            return Err(NEWER);
        }
        let json = deflate::gunzip(packed)
            .filter(|json| json.len() == u32::from_le_bytes(*size) as usize)
            .and_then(|json| String::from_utf8(json).ok())
            .ok_or(TORN)?;
        let copy = Variant::from_json(&json).ok_or(TORN)?;
        match copy.text("kind", "") {
            "patch" | "hat" => Self::read(copy.text("cells", "")).ok_or(TORN),
            _ => Err(FOREIGN),
        }
    }
}

fn pack(json: &str, version: u32) -> String {
    let mut copy = MAGIC.to_vec();
    copy.extend(version.to_le_bytes());
    copy.extend((json.len() as u32).to_le_bytes());
    copy.extend(deflate::gzip(json.as_bytes()));
    String::from(PREFIX) + &base64::encode(&copy)
}

/// Узоры друзей в том порядке, в каком они пришли.
pub fn read(config: &ConfigFile) -> Vec<Gift> {
    let (section, field) = FIELD;
    let saved = config.get(section, field).and_then(Variant::as_array);
    let mut gifts = Vec::new();
    for copy in saved.unwrap_or_default() {
        if let Some(gift) = Gift::read(copy.text("cells", "")) {
            take(&mut gifts, gift);
        }
    }
    gifts
}

pub fn save(gifts: &[Gift]) -> Variant {
    let copies = gifts.iter().map(|gift| {
        let mut copy = Variant::Nil;
        copy.set("cells", encode(gift.cells()));
        copy
    });
    copies.collect()
}

/// Положить узор друга к остальным.
pub fn take(gifts: &mut Vec<Gift>, gift: Gift) -> Taken {
    if gifts.contains(&gift) {
        return Taken::Known;
    }
    let same = gifts.iter().filter(|other| other.canvas() == gift.canvas());
    if same.count() == MOST {
        return Taken::Full;
    }
    gifts.push(gift);
    Taken::New
}

#[cfg(test)]
mod tests {
    use super::*;
    use alloc::{format, vec};
    use Canvas::{Chest, Hat};

    const HEART: &str = "0440044041444444444444440444444000444400000440000000000f";
    /// Его написала игра на Godot: `FriendShare.to_text(FriendShare.patch(cells))`.
    const CODE: &str = "murcopy1:TVVSQwEAAABTAAAAH4sIAAAAAAAACqtWSk7NySlWslIyMDExAGETQxMUYAClDAygFFgVHKQp6ShlZ+alAE0oSCxJzlCqBQD1hxm9UwAAAA==";

    fn chest(first: u8) -> Gift {
        let mut cells = [0; 56];
        (cells[0], cells[55]) = (first, 1);
        Gift::Chest(cells)
    }

    #[test]
    fn a_pattern_from_either_version_reaches_a_friend_inside_a_letter() {
        let heart = Gift::read(HEART).unwrap();
        assert_eq!(Gift::decode(CODE), Ok(heart));
        let mut hat = [0; 32];
        hat[31] = 15;
        for gift in [heart, chest(4), Gift::Hat(hat)] {
            let code = gift.code();
            assert!(code.len() < 180, "{code}");
            for letter in [
                format!("Вышей мой узор!\n{code}"),
                format!("«{code}» — лови"),
                format!("{} спасибо", code.trim_end_matches('=')),
            ] {
                assert_eq!(Gift::decode(&letter), Ok(gift), "{letter}");
            }
        }
    }

    #[test]
    fn a_torn_or_foreign_message_says_what_to_do() {
        for text in ["", "привет", "murschema1:H4sI", "murcopy2:TVVS"] {
            assert_eq!(Gift::decode(text), Err(MISSING), "{text}");
        }
        for end in PREFIX.len()..CODE.len() - 2 {
            assert_eq!(Gift::decode(&CODE[..end]), Err(TORN), "{end}");
        }
        let empty = "0".repeat(56);
        for (json, why) in [
            (
                format!("{{\"cells\":\"{empty}\",\"kind\":\"patch\"}}"),
                TORN,
            ),
            (
                format!("{{\"cells\":\"{HEART}0\",\"kind\":\"patch\"}}"),
                TORN,
            ),
            ("{\"cells\":7,\"kind\":\"hat\"}".into(), TORN),
            (
                "{\"beams\":[],\"cells\":[],\"kind\":\"scheme\"}".into(),
                FOREIGN,
            ),
            ("[]".into(), FOREIGN),
            ("узор".into(), TORN),
        ] {
            assert_eq!(Gift::decode(&pack(&json, VERSION)), Err(why), "{json}");
        }
        assert_eq!(Gift::decode(&pack("{}", VERSION + 1)), Err(NEWER));
    }

    #[test]
    fn a_gift_comes_once_and_never_pushes_out_another() {
        let mut gifts = vec![];
        for first in 1..=MOST as u8 {
            assert_eq!(take(&mut gifts, chest(first)), Taken::New);
        }
        assert_eq!(take(&mut gifts, chest(3)), Taken::Known);
        assert_eq!(take(&mut gifts, chest(15)), Taken::Full);
        // У шапки свой счёт.
        let hat = Gift::Hat([4; 32]);
        assert_eq!(take(&mut gifts, hat), Taken::New);
        assert_eq!((gifts.len(), gifts[MOST]), (MOST + 1, hat));
        gifts.remove(4);
        assert_eq!(take(&mut gifts, chest(15)), Taken::New);

        let mut config = ConfigFile::default();
        config.set(FIELD.0, FIELD.1, save(&gifts));
        assert_eq!(read(&config), gifts);
        assert_eq!(
            read(&ConfigFile::parse(config.text().as_bytes()).unwrap()),
            gifts
        );
    }

    #[test]
    fn the_list_of_the_godot_version_opens_without_its_broken_entries() {
        let file = format!(
            "[friend_share]\n\npatches=[{{\n\"cells\": \"{HEART}\",\n\"offline_copy\": \"5e\",\n\"title\": \"Нашивка друга\"\n}}, {{\n\"cells\": \"04\"\n}}, {{}}, 7, {{\n\"cells\": \"{HEART}\"\n}}]\n"
        );
        let config = ConfigFile::parse(file.as_bytes()).unwrap();
        assert_eq!(read(&config), [Gift::read(HEART).unwrap()]);
        for other in ["[friend_share]\npatches=3\n", ""] {
            assert_eq!(read(&ConfigFile::parse(other.as_bytes()).unwrap()), []);
        }
    }

    #[test]
    fn only_a_drawn_canvas_can_be_sent() {
        let mut state = Atelier::read(&ConfigFile::default());
        assert_eq!((state.gift(Chest), state.gift(Hat)), (None, None));
        state.paint(Chest, 55, 15).unwrap();
        assert_eq!(state.gift(Chest).unwrap().cells()[55], 15);
        assert_eq!(state.gift(Hat), None);
        state.paint(Hat, 1, 4).unwrap();
        let hat = state.gift(Hat).unwrap();
        assert_eq!((hat.canvas(), hat.cells().len()), (Hat, 32));
    }
}
