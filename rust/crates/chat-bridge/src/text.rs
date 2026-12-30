//! A message's Markdown as flat blocks of spans, which AppKit draws without knowing Markdown.

use chat_markdown::{Block, Inline, link_entities, parse, to_plain};
use chat_model::emoji;

/// What a block is.
#[derive(Clone, Debug, Default, PartialEq, uniffi::Enum)]
pub enum BlockKind {
    #[default]
    Paragraph,
    Heading {
        level: u8,
    },
    /// A row of a list. `marker` is empty for a bullet, else the number.
    Item {
        marker: String,
        checked: Option<bool>,
    },
    Code {
        language: String,
        text: String,
    },
    /// Cells row by row, the header first.
    Table {
        columns: u32,
        cells: Vec<Vec<Span>>,
    },
    Rule,
}

/// One paragraph or its like.
#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct TextBlock {
    pub kind: BlockKind,
    /// How many quotes it is in.
    pub quote: u8,
    /// How many lists it is in.
    pub indent: u8,
    pub spans: Vec<Span>,
}

/// Text of one look.
#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct Span {
    pub text: String,
    pub bold: bool,
    pub italic: bool,
    pub strike: bool,
    pub code: bool,
    /// Where a click goes.
    pub link: Option<String>,
    /// It names a person or a channel.
    pub mention: bool,
    /// It names the reader.
    pub is_me: bool,
    /// An emoji of the server, by its id; `text` is its name.
    pub emoji: Option<String>,
}

/// Longer messages are cut until the person opens them.
const LONGEST: usize = 4_000;
const MOST_LINES: usize = 40;

/// What a message's names mean here.
pub(crate) struct Names<'a> {
    /// The reader's username.
    pub me: &'a str,
    /// The name to show for a username.
    pub person: &'a dyn Fn(&str) -> Option<String>,
    /// The name to show for a channel's short name.
    pub channel: &'a dyn Fn(&str) -> Option<String>,
    /// The id of the server's own emoji with this name.
    pub emoji: &'a dyn Fn(&str) -> Option<String>,
}

/// The message as blocks, and whether it was cut.
pub(crate) fn blocks(message: &str, names: &Names<'_>, whole: bool) -> (Vec<TextBlock>, bool) {
    let shown = if whole { message } else { shortened(message) };
    let mut document = parse(shown);
    link_entities(&mut document, &|name| {
        emoji::glyph(name).is_some() || (names.emoji)(name).is_some()
    });
    let mut out = Vec::new();
    walk(&document.blocks, 0, 0, names, &mut out);
    (out, shown.len() < message.len())
}

/// The message on one line, for lists and notifications.
pub(crate) fn plain(message: &str) -> String {
    let text = emoji::with_glyphs(&to_plain(&parse(shortened(message))));
    text.split_whitespace()
        .take(60)
        .collect::<Vec<_>>()
        .join(" ")
}

fn shortened(message: &str) -> &str {
    let lines = message
        .match_indices('\n')
        .nth(MOST_LINES - 1)
        .map(|(at, _)| at);
    let letters = message.char_indices().nth(LONGEST).map(|(at, _)| at);
    match (lines, letters) {
        (None, None) => message,
        (one, other) => &message[..one.unwrap_or(usize::MAX).min(other.unwrap_or(usize::MAX))],
    }
}

fn walk(blocks: &[Block], quote: u8, indent: u8, names: &Names<'_>, out: &mut Vec<TextBlock>) {
    for block in blocks {
        let mut push = |kind, spans| {
            out.push(TextBlock {
                kind,
                quote,
                indent,
                spans,
            })
        };
        match block {
            Block::Paragraph(inlines) => push(BlockKind::Paragraph, spans(inlines, names)),
            Block::Heading { level, content } => {
                push(BlockKind::Heading { level: *level }, spans(content, names));
            }
            Block::CodeBlock { language, code } => push(
                BlockKind::Code {
                    language: language.clone().unwrap_or_default(),
                    text: code.trim_end_matches('\n').to_owned(),
                },
                Vec::new(),
            ),
            Block::ThematicBreak => push(BlockKind::Rule, Vec::new()),
            Block::Table { header, rows, .. } => {
                let columns = header.len();
                let cells = std::iter::once(header).chain(rows).flat_map(|row| {
                    (0..columns)
                        .map(|at| row.get(at).map_or_else(Vec::new, |cell| spans(cell, names)))
                });
                push(
                    BlockKind::Table {
                        columns: columns as u32,
                        cells: cells.collect(),
                    },
                    Vec::new(),
                );
            }
            Block::BlockQuote(inner) => walk(inner, quote.saturating_add(1), indent, names, out),
            Block::List { start, items } => {
                for (at, item) in items.iter().enumerate() {
                    let marker =
                        start.map_or_else(String::new, |start| format!("{}.", start + at as u64));
                    let kind = BlockKind::Item {
                        marker,
                        checked: item.checked,
                    };
                    let (first, rest) = match item.blocks.split_first() {
                        Some((Block::Paragraph(inlines), rest)) => (spans(inlines, names), rest),
                        _ => (Vec::new(), &item.blocks[..]),
                    };
                    out.push(TextBlock {
                        kind,
                        quote,
                        indent,
                        spans: first,
                    });
                    walk(rest, quote, indent.saturating_add(1), names, out);
                }
            }
        }
    }
}

fn spans(inlines: &[Inline], names: &Names<'_>) -> Vec<Span> {
    let mut out: Vec<Span> = Vec::new();
    inline(inlines, &Span::default(), names, &mut out);
    out
}

fn inline(inlines: &[Inline], look: &Span, names: &Names<'_>, out: &mut Vec<Span>) {
    for piece in inlines {
        let with = |text: &str| Span {
            text: text.to_owned(),
            ..look.clone()
        };
        match piece {
            Inline::Text(text) => add(out, with(text)),
            Inline::Code(text) | Inline::Math(text) => add(
                out,
                Span {
                    code: true,
                    ..with(text)
                },
            ),
            Inline::SoftBreak | Inline::HardBreak => add(out, with("\n")),
            Inline::Image { url, alt, .. } => {
                let text = if alt.is_empty() { url } else { alt };
                add(
                    out,
                    Span {
                        link: Some(url.clone()),
                        ..with(text)
                    },
                );
            }
            Inline::Emphasis(inner) => inline(
                inner,
                &Span {
                    italic: true,
                    ..look.clone()
                },
                names,
                out,
            ),
            Inline::Strong(inner) => inline(
                inner,
                &Span {
                    bold: true,
                    ..look.clone()
                },
                names,
                out,
            ),
            Inline::Strikethrough(inner) => inline(
                inner,
                &Span {
                    strike: true,
                    ..look.clone()
                },
                names,
                out,
            ),
            Inline::Link { url, children, .. } => match entity(url, children, look, names) {
                Some(span) => out.push(span),
                None => inline(
                    children,
                    &Span {
                        link: Some(url.clone()),
                        ..look.clone()
                    },
                    names,
                    out,
                ),
            },
        }
    }
}

/// Text of the look before it joins the span before it.
fn add(out: &mut Vec<Span>, span: Span) {
    match out.last_mut() {
        _ if span.text.is_empty() => {}
        Some(last)
            if (Span {
                text: String::new(),
                ..last.clone()
            }) == (Span {
                text: String::new(),
                ..span.clone()
            }) =>
        {
            last.text.push_str(&span.text);
        }
        _ => out.push(span),
    }
}

/// `@ana`, `~town-square` or `:tada:`, which the parser made links of the app's own scheme.
fn entity(url: &str, children: &[Inline], look: &Span, names: &Names<'_>) -> Option<Span> {
    let (kind, name) = url.strip_prefix("matter-moka://")?.split_once('/')?;
    let written = match children {
        [Inline::Text(text)] => text.clone(),
        _ => name.to_owned(),
    };
    let link = Some(url.to_owned());
    let span = |text| Span {
        text,
        ..look.clone()
    };
    Some(match kind {
        "user" => match (names.person)(name) {
            Some(shown) => Span {
                mention: true,
                is_me: name == names.me,
                link,
                ..span(format!("@{shown}"))
            },
            None => span(written),
        },
        "special" => Span {
            mention: true,
            is_me: true,
            ..span(written)
        },
        "channel" => match (names.channel)(name) {
            Some(shown) => Span {
                mention: true,
                link,
                ..span(format!("~{shown}"))
            },
            None => span(written),
        },
        "emoji" => match emoji::glyph(name) {
            Some(glyph) => span(glyph.to_owned()),
            None => Span {
                emoji: (names.emoji)(name),
                ..span(format!(":{name}:"))
            },
        },
        "hashtag" => Span {
            link,
            ..span(written)
        },
        _ => return None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn read(message: &str) -> (Vec<TextBlock>, bool) {
        let names = Names {
            me: "an",
            person: &|name| match name {
                "an" => Some("An Nguyen".into()),
                "linh" => Some("Linh Tran".into()),
                _ => None,
            },
            channel: &|name| (name == "general").then(|| "General".into()),
            emoji: &|name| (name == "bufo").then(|| "e1".into()),
        };
        blocks(message, &names, false)
    }

    fn only(message: &str) -> TextBlock {
        let (mut all, _) = read(message);
        assert_eq!(all.len(), 1, "{all:?}");
        all.remove(0)
    }

    #[test]
    fn marks_become_spans() {
        let spans = only("a **b** _c_ ~~d~~ `e` [f](https://x.test)").spans;
        assert!(spans.iter().any(|s| s.text == "b" && s.bold));
        assert!(spans.iter().any(|s| s.text == "c" && s.italic));
        assert!(spans.iter().any(|s| s.text == "d" && s.strike));
        assert!(spans.iter().any(|s| s.text == "e" && s.code));
        assert!(
            spans
                .iter()
                .any(|s| s.text == "f" && s.link.as_deref() == Some("https://x.test"))
        );
    }

    #[test]
    fn names_show_as_people_see_them() {
        let spans = only("@an @linh @nobody @channel ~general :tada: :bufo:").spans;
        let of = |text: &str| {
            spans
                .iter()
                .find(|s| s.text == text)
                .unwrap_or_else(|| panic!("{text}: {spans:?}"))
        };
        assert!(of("@An Nguyen").is_me && of("@An Nguyen").mention);
        assert!(of("@Linh Tran").mention && !of("@Linh Tran").is_me);
        assert_eq!(
            of("@Linh Tran").link.as_deref(),
            Some("matter-moka://user/linh")
        );
        assert!(of("@channel").is_me);
        assert!(of("~General").mention);
        assert_eq!(of(":bufo:").emoji.as_deref(), Some("e1"));
        assert!(
            spans
                .iter()
                .any(|s| s.text.contains("@nobody") && !s.mention)
        );
        assert!(spans.iter().any(|s| s.text.contains('🎉')));
    }

    #[test]
    fn blocks_keep_their_place() {
        let (all, _) = read(
            "# T\n\n1. one\n   - two\n\n> said\n\n```rust\nlet x = 1;\n```\n\n|a|b|\n|-|-|\n|1|2|",
        );
        assert_eq!(all[0].kind, BlockKind::Heading { level: 1 });
        assert_eq!(
            all[1].kind,
            BlockKind::Item {
                marker: "1.".into(),
                checked: None
            }
        );
        assert_eq!(
            (all[2].indent, &all[2].kind),
            (
                1,
                &BlockKind::Item {
                    marker: String::new(),
                    checked: None
                }
            )
        );
        assert_eq!(all[3].quote, 1);
        assert_eq!(
            all[4].kind,
            BlockKind::Code {
                language: "rust".into(),
                text: "let x = 1;".into()
            }
        );
        assert!(matches!(&all[5].kind, BlockKind::Table { columns: 2, cells } if cells.len() == 4));
    }

    #[test]
    fn a_message_without_end_is_cut() {
        let (long, cut) = read(&"ư".repeat(16_000));
        assert!(cut && long[0].spans[0].text.chars().count() == LONGEST);
        let (code, cut) = read(&format!("```\n{}```", "x\n".repeat(200)));
        let BlockKind::Code { text, .. } = &code[0].kind else {
            panic!("{code:?}")
        };
        assert!(cut && text.lines().count() < MOST_LINES);
        assert!(!read("short").1);
    }
}
