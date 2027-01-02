//! Какие бывают пакеты.

use crate::{
    code::{read_whole, whole},
    state::State,
};
use mur_glitch_core::{terrain::Biome, world::Bulletin};

/// С этого начинается каждый пакет игры.
const MARK: [u8; 2] = *b"MG";

/// Что за мир открыт друзьям.
#[derive(Clone, Debug, PartialEq, State)]
pub struct About {
    /// Случайный номер: один мир могут услышать с нескольких адресов.
    pub id: u32,
    pub title: String,
    /// Ник хозяина.
    pub host: String,
    pub biome: Biome,
    pub day: i64,
    pub players: u8,
    pub seats: u8,
    /// Что нового у здешнего соседа: об этом дома расскажет открытка.
    pub news: Bulletin,
}

/// Почему в мир не пустили.
#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd, State)]
pub enum Refusal {
    /// Версии игры разные.
    Build,
    /// Все места заняты.
    Full,
    /// Котик с этим профилем уже играет.
    Same,
    /// Хозяин этого гостя уже не помнит. Можно постучаться снова.
    Gone,
    /// Владелец сервера закрыл этому игроку вход.
    Barred,
    /// С этим номером профиля сюда уже приходили с другой тайной: котик не этого игрока.
    Stranger,
}

#[derive(Debug, PartialEq)]
pub(crate) enum Packet<'a> {
    /// «Кто тут играет?» Чужой прикладывает столько пустых байт, чтобы ответ не вышел длиннее вопроса: иначе
    /// сервером закидывали бы других, назвавшись их адресом.
    Ask {
        spare: usize,
    },
    /// Рассказ о мире чужая сборка может и не разобрать, но номер её увидит.
    Here {
        build: u32,
        about: Option<About>,
    },
    /// «Пусти поиграть». `session` — случайный номер этой встречи, `key` — ключ из приглашения, `pass` —
    /// пропуск. Ноль — их ещё нет.
    Knock {
        session: u32,
        build: u32,
        key: u32,
        pass: u64,
    },
    /// «Постучись ещё раз и верни этот пропуск». `realm` — какой это мир: тайна профиля для каждого своя.
    Pass {
        session: u32,
        pass: u64,
        realm: u64,
    },
    No {
        session: u32,
        why: Refusal,
    },
    /// Кусок потока с места `from`. `ack` — сколько байт встречного потока уже дошло.
    Data {
        session: u32,
        ack: u64,
        from: u64,
        bytes: &'a [u8],
    },
    Bye {
        session: u32,
    },
}

impl<'a> Packet<'a> {
    pub fn pack(&self) -> Vec<u8> {
        let mut out = MARK.to_vec();
        match self {
            Self::Ask { spare } => out.resize(out.len() + 1 + spare, 0),
            Self::Here { build, about } => {
                out.push(1);
                build.write(&mut out);
                about.iter().for_each(|about| about.write(&mut out));
            }
            Self::Knock {
                session,
                build,
                key,
                pass,
            } => {
                out.push(2);
                (*session, *build).write(&mut out);
                // Прежние сборки ни про ключ, ни про пропуск не знают. С первым стуком пропуска нет, а дома не
                // нужен и ключ: там они ответят, что версии разные.
                if (*key, *pass) != (0, 0) {
                    key.write(&mut out);
                }
                if *pass != 0 {
                    pass.write(&mut out);
                }
            }
            Self::No { session, why } => {
                out.push(3);
                (*session, *why).write(&mut out);
            }
            Self::Data {
                session,
                ack,
                from,
                bytes,
            } => {
                out.push(4);
                session.write(&mut out);
                whole(*ack, &mut out);
                whole(*from, &mut out);
                out.extend(*bytes);
            }
            Self::Bye { session } => {
                out.push(5);
                session.write(&mut out);
            }
            Self::Pass {
                session,
                pass,
                realm,
            } => {
                out.push(6);
                session.write(&mut out);
                (*pass, *realm).write(&mut out);
            }
        }
        out
    }

    /// `None` — пакет не наш или испорчен.
    pub fn unpack(bytes: &'a [u8]) -> Option<Self> {
        let mut input = bytes.strip_prefix(&MARK)?;
        let input = &mut input;
        let packet = match u8::read(input)? {
            0 => return Some(Self::Ask { spare: input.len() }),
            1 => {
                return Some(Self::Here {
                    build: State::read(input)?,
                    about: State::read(input).filter(|_| input.is_empty()),
                })
            }
            2 => Self::Knock {
                session: State::read(input)?,
                build: State::read(input)?,
                key: match input.is_empty() {
                    true => 0,
                    false => State::read(input)?,
                },
                pass: match input.is_empty() {
                    true => 0,
                    false => State::read(input)?,
                },
            },
            3 => Self::No {
                session: State::read(input)?,
                why: State::read(input)?,
            },
            4 => {
                return Some(Self::Data {
                    session: State::read(input)?,
                    ack: read_whole(input)?,
                    from: read_whole(input)?,
                    bytes: input,
                })
            }
            5 => Self::Bye {
                session: State::read(input)?,
            },
            6 => Self::Pass {
                session: State::read(input)?,
                pass: State::read(input)?,
                realm: State::read(input)?,
            },
            _ => return None,
        };
        input.is_empty().then_some(packet)
    }
}
