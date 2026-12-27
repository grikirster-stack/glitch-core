//! `#[derive(State)]`: тип сам умеет записать себя до бита и прочесть обратно (engine/src/state.rs).
//! Поле, которое забыли, здесь не потерять: их перечисляет не человек.

use proc_macro::{Delimiter, Group, TokenStream, TokenTree};

/// Поля структуры или варианта.
enum Fields {
    Unit,
    /// Сколько их.
    Tuple(usize),
    Named(Vec<Field>),
}

struct Field {
    name: String,
    /// `#[state(skip)]`: в снимок не идёт, у прочитанного мира здесь `Default`.
    skip: bool,
}

/// Записать все поля по порядку и прочесть в том же. `__out` и `__input` — чтобы не спутать с полем `out`.
#[proc_macro_derive(State, attributes(state))]
pub fn state(item: TokenStream) -> TokenStream {
    let mut tokens = item.into_iter();
    let word = tokens.by_ref().find_map(|token| {
        let word = token.to_string();
        matches!(&*word, "struct" | "enum").then_some(word)
    });
    let name = tokens.next().expect("у типа есть имя").to_string();
    let body = tokens.find_map(|token| match token {
        TokenTree::Group(group) if group.delimiter() != Delimiter::Bracket => Some(group),
        TokenTree::Punct(punct) => {
            assert!(punct.as_char() != '<', "{name}: общие типы не поддержаны");
            None
        }
        _ => None,
    });
    let (write, read) = match word.as_deref() {
        Some("struct") => {
            let fields = body.map_or(Fields::Unit, |body| fields(&body));
            let write = format!(
                "let {} = self; {}",
                pattern("Self", &fields),
                write(&fields)
            );
            (write, format!("Some({})", build("Self", &fields)))
        }
        Some("enum") => variants(&name, body.expect("у перечисления есть варианты")),
        _ => panic!("{name}: это не структура и не перечисление"),
    };
    let code = format!(
        "impl crate::state::State for {name} {{
            fn write(&self, __out: &mut alloc::vec::Vec<u8>) {{ {write} }}
            fn read(__input: &mut &[u8]) -> Option<Self> {{ {read} }}
        }}"
    );
    code.parse().expect("код собран")
}

/// Номер варианта — один байт, за ним его поля.
fn variants(name: &str, body: Group) -> (String, String) {
    let (mut write_arms, mut read_arms) = (String::new(), String::new());
    let variants = split(&body);
    assert!(
        variants.len() <= 256,
        "{name}: вариантов больше, чем влезет в байт"
    );
    for (number, tokens) in variants.into_iter().enumerate() {
        let tokens = undressed(tokens);
        let variant = format!("Self::{}", tokens[0]);
        // За именем — поля или число: «Quiet = 3».
        let fields = match tokens.get(1) {
            Some(TokenTree::Group(group)) => fields(group),
            _ => Fields::Unit,
        };
        write_arms += &format!(
            "{} => {{ __out.push({number}); {} }}",
            pattern(&variant, &fields),
            write(&fields)
        );
        read_arms += &format!("{number} => {},", build(&variant, &fields));
    }
    let read = format!(
        "Some(match <u8 as crate::state::State>::read(__input)? {{ {read_arms} _ => return None }})"
    );
    (format!("match self {{ {write_arms} }}"), read)
}

fn fields(group: &Group) -> Fields {
    let fields = split(group);
    match group.delimiter() {
        Delimiter::Parenthesis => Fields::Tuple(fields.len()),
        _ => {
            let fields = fields.into_iter().map(|field| Field {
                skip: field
                    .iter()
                    .any(|token| token.to_string() == "[state(skip)]"),
                name: undressed(field)[0].to_string(),
            });
            Fields::Named(fields.collect())
        }
    }
}

/// Поделить по запятым. Запятые внутри `<…>` — часть типа.
fn split(group: &Group) -> Vec<Vec<TokenTree>> {
    let mut parts = vec![Vec::new()];
    let mut depth = 0;
    for token in group.stream() {
        if let TokenTree::Punct(punct) = &token {
            match punct.as_char() {
                '<' => depth += 1,
                '>' => depth -= 1,
                ',' if depth == 0 => {
                    parts.push(Vec::new());
                    continue;
                }
                _ => {}
            }
        }
        parts.last_mut().unwrap().push(token);
    }
    parts.retain(|part| !part.is_empty());
    parts
}

/// Без атрибутов и `pub(…)` спереди: первым остаётся имя.
fn undressed(tokens: Vec<TokenTree>) -> Vec<TokenTree> {
    let mut tokens = tokens.into_iter().peekable();
    loop {
        match tokens.peek().map(ToString::to_string).as_deref() {
            Some("#") => {
                tokens.next();
                tokens.next();
            }
            Some("pub") => {
                tokens.next();
                if matches!(tokens.peek(), Some(TokenTree::Group(_))) {
                    tokens.next();
                }
            }
            _ => return tokens.collect(),
        }
    }
}

fn names(count: usize) -> Vec<String> {
    (0..count).map(|i| format!("field_{i}")).collect()
}

fn pattern(path: &str, fields: &Fields) -> String {
    match fields {
        Fields::Unit => path.to_owned(),
        Fields::Tuple(count) => format!("{path}({})", names(*count).join(", ")),
        Fields::Named(fields) => {
            let fields = fields.iter().map(|Field { name, skip }| match skip {
                true => format!("{name}: _,"),
                false => format!("{name},"),
            });
            format!("{path} {{ {} }}", fields.collect::<String>())
        }
    }
}

fn write(fields: &Fields) -> String {
    let names = match fields {
        Fields::Unit => Vec::new(),
        Fields::Tuple(count) => names(*count),
        Fields::Named(fields) => {
            let kept = fields.iter().filter(|field| !field.skip);
            kept.map(|field| field.name.clone()).collect()
        }
    };
    let write = names
        .iter()
        .map(|name| format!("crate::state::State::write({name}, __out);"));
    write.collect()
}

fn build(path: &str, fields: &Fields) -> String {
    const READ: &str = "crate::state::State::read(__input)?";
    match fields {
        Fields::Unit => path.to_owned(),
        Fields::Tuple(count) => format!("{path}({})", vec![READ; *count].join(", ")),
        Fields::Named(fields) => {
            let fields = fields.iter().map(|Field { name, skip }| match skip {
                true => format!("{name}: Default::default(),"),
                false => format!("{name}: {READ},"),
            });
            format!("{path} {{ {} }}", fields.collect::<String>())
        }
    }
}
