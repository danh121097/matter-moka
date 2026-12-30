//! Files of messages: what they are, and those that are still on their way to the server.

use std::path::Path;

use chat_api::models::FileInfo;

/// How a file is shown in a message.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, uniffi::Enum)]
pub enum FileKind {
    Image,
    Film,
    Sound,
    /// A document whose first page tells what it is.
    Pages,
    /// Plain words, such as code, whose first lines do.
    Words,
    #[default]
    Other,
}

impl FileKind {
    /// The ending decides where the type says nothing: servers do not know every film.
    fn of(mime_type: &str, name: &str) -> Self {
        let ending = Path::new(name)
            .extension()
            .map(|ending| ending.to_string_lossy().to_lowercase())
            .unwrap_or_default();
        match (
            mime_type.split('/').next().unwrap_or_default(),
            ending.as_str(),
        ) {
            (_, "svg") => Self::Pages,
            (_, "ts") => Self::Words,
            ("image", _)
            | (_, "png" | "jpg" | "jpeg" | "gif" | "webp" | "heic" | "bmp" | "tiff") => Self::Image,
            ("video", _) | (_, "mp4" | "mov" | "m4v") => Self::Film,
            ("audio", _) | (_, "mp3" | "m4a" | "wav" | "aac" | "aiff" | "flac") => Self::Sound,
            (
                _,
                "pdf" | "doc" | "docx" | "xls" | "xlsx" | "ppt" | "pptx" | "odt" | "rtf" | "pages"
                | "numbers" | "key" | "epub",
            ) => Self::Pages,
            // Endings first: to a server `.ts` is a film and most code is only bytes.
            _ if is_words(&ending) => Self::Words,
            _ => Self::Other,
        }
    }
}

/// Files that are nothing but words. A page of the web is shown as it is written, so that looking at
/// a message never runs or loads anything.
fn is_words(ending: &str) -> bool {
    matches!(
        ending,
        "txt"
            | "md"
            | "markdown"
            | "log"
            | "csv"
            | "tsv"
            | "json"
            | "jsonl"
            | "xml"
            | "yaml"
            | "yml"
            | "toml"
            | "ini"
            | "conf"
            | "cfg"
            | "properties"
            | "html"
            | "htm"
            | "css"
            | "scss"
            | "less"
            | "js"
            | "mjs"
            | "cjs"
            | "jsx"
            | "tsx"
            | "vue"
            | "svelte"
            | "swift"
            | "rs"
            | "go"
            | "py"
            | "rb"
            | "php"
            | "java"
            | "kt"
            | "kts"
            | "scala"
            | "dart"
            | "lua"
            | "r"
            | "c"
            | "h"
            | "cc"
            | "cpp"
            | "hpp"
            | "cs"
            | "m"
            | "mm"
            | "sh"
            | "bash"
            | "zsh"
            | "ps1"
            | "bat"
            | "sql"
            | "graphql"
            | "proto"
            | "gradle"
            | "tf"
            | "diff"
            | "patch"
            | "srt"
            | "vtt"
            | "ics"
            | "vcf"
            | "eml"
    )
}

#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct FileRow {
    /// `local:` and a path while the file is only on this Mac.
    pub id: String,
    pub name: String,
    pub size: i64,
    pub kind: FileKind,
    /// Zero when it is not known.
    pub width: i32,
    pub height: i32,
}

impl FileRow {
    pub(crate) fn of(file: &FileInfo) -> Self {
        Self {
            id: file.id.clone(),
            name: file.name.clone(),
            size: file.size,
            kind: FileKind::of(&file.mime_type, &file.name),
            width: i32::try_from(file.width).unwrap_or(0),
            height: i32::try_from(file.height).unwrap_or(0),
        }
    }

    fn local(file: &LocalFile) -> Self {
        let name = Path::new(&file.path)
            .file_name()
            .map(|name| name.to_string_lossy().into_owned())
            .unwrap_or_default();
        Self {
            id: format!("local:{}", file.path),
            kind: FileKind::of("", &name),
            name,
            size: file.size,
            width: file.width,
            height: file.height,
        }
    }
}

/// A file on this Mac that goes with a message.
#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct LocalFile {
    pub path: String,
    pub size: i64,
    /// Zero for what is no picture.
    pub width: i32,
    pub height: i32,
}

impl LocalFile {
    /// One that waited since the app was last open.
    pub(crate) fn at(path: &str) -> Self {
        let size = std::fs::metadata(path).map_or(0, |file| i64::try_from(file.len()).unwrap_or(0));
        Self {
            path: path.to_owned(),
            size,
            ..Default::default()
        }
    }
}

/// The files of one message that is on its way.
#[derive(Clone, Debug, Default)]
pub(crate) struct Attached {
    /// Where the message stands: a channel or a thread.
    pub place: String,
    pub files: Vec<FileRow>,
    paths: Vec<String>,
    /// How much of each is on the server, from 0 to 1.
    shares: Vec<f64>,
}

impl Attached {
    pub fn new(place: String, files: &[LocalFile]) -> Self {
        Self {
            place,
            files: files.iter().map(FileRow::local).collect(),
            paths: files.iter().map(|file| file.path.clone()).collect(),
            shares: vec![0.0; files.len()],
        }
    }

    /// One file moved on. Gives the share of the whole message, by size.
    pub fn moved(&mut self, path: &str, sent: u64, total: u64) -> f64 {
        if let Some(at) = self.paths.iter().position(|one| one == path) {
            #[allow(clippy::cast_precision_loss)] // Only for a ring on the screen.
            let share = if total == 0 {
                1.0
            } else {
                (sent as f64 / total as f64).min(1.0)
            };
            self.shares[at] = share;
            // They go one after another.
            self.shares[..at].fill(1.0);
        }
        let weight =
            |file: &FileRow| f64::from(i32::try_from(file.size / 1024).unwrap_or(i32::MAX)) + 1.0;
        let whole: f64 = self.files.iter().map(weight).sum();
        self.files
            .iter()
            .zip(&self.shares)
            .map(|(file, share)| weight(file) * share)
            .sum::<f64>()
            / whole.max(1.0)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_file_is_known_by_its_type_or_its_ending() {
        assert_eq!(FileKind::of("video/quicktime", "a"), FileKind::Film);
        assert_eq!(
            FileKind::of("application/octet-stream", "Song.MP3"),
            FileKind::Sound
        );
        assert_eq!(FileKind::of("application/pdf", "plan.pdf"), FileKind::Pages);
        assert_eq!(FileKind::of("image/svg+xml", "sign.svg"), FileKind::Pages);
        assert_eq!(
            FileKind::of("application/octet-stream", "coins.XLSX"),
            FileKind::Pages
        );
        assert_eq!(FileKind::of("video/mp2t", "store.ts"), FileKind::Words);
        assert_eq!(FileKind::of("text/plain", "a.txt"), FileKind::Words);
        assert_eq!(FileKind::of("application/zip", "a.zip"), FileKind::Other);
    }

    #[test]
    fn the_share_of_a_message_counts_large_files_for_more() {
        let file = |path: &str, size| LocalFile {
            path: path.into(),
            size,
            ..Default::default()
        };
        let mut attached = Attached::new(
            "c1".into(),
            &[file("/a/small.png", 1024), file("/a/large.mov", 7 * 1024)],
        );
        assert!(attached.moved("/a/small.png", 1, 2) < 0.2);
        let half = attached.moved("/a/large.mov", 50, 100);
        assert!((0.5..0.7).contains(&half), "{half}");
        assert!((attached.moved("/a/large.mov", 100, 100) - 1.0).abs() < 0.001);
    }
}
