//! Where the renderer gets its advance widths.
//!
//! This is the whole of `painter/`'s dependency on a text engine. Line heights
//! are arithmetic (`Renderer::line_height`), line breaking, column packing and
//! pagination are arithmetic over the numbers a [`Measurer`] hands back. Nothing
//! else here needs to shape text, which is what lets the engine live outside
//! Rust entirely — in `dart:ui`, the same Skia that will paint the result.

use std::collections::{HashMap, HashSet};

use super::Style;
use super::layout::ItemKind;

/// One measured piece of a run: its text, its advance width, and whether it is
/// a word or the whitespace between words.
pub type Piece = (String, f32, ItemKind);

/// The source of horizontal advance widths.
pub trait Measurer {
    /// Split `text` into word/whitespace pieces and measure each one.
    ///
    /// Pieces must be measured *in the context of the whole run*, not
    /// standalone: measuring them separately loses shaping context and drifts
    /// by up to 0.06px against ~0.01px for the in-context measurement.
    fn measure(&mut self, text: &str, style: Style) -> Vec<Piece>;

    /// Runs this measurer was asked for, if it is recording.
    fn recorded(&self) -> &[(Style, String)] {
        &[]
    }

    /// Runs it could not serve. Must be empty after a layout pass -- a miss
    /// silently mis-lays out a page, so callers turn this into a hard error.
    fn misses(&self) -> &[(Style, String)] {
        &[]
    }
}

/// Byte ranges of `text` split at every word/whitespace boundary.
///
/// Pure — no measurement. Lifted verbatim out of the old `shape_segments` so
/// that both the recording pass and the layout pass segment identically.
pub fn split_runs(text: &str) -> Vec<(usize, usize)> {
    let mut ranges = Vec::new();
    let mut start = 0;

    for (i, ch) in text.char_indices() {
        let next = i + ch.len_utf8();
        if next >= text.len() {
            break;
        }
        let next_ws = text[next..]
            .chars()
            .next()
            .is_some_and(|c| c.is_whitespace());
        if ch.is_whitespace() != next_ws {
            if start < next {
                ranges.push((start, next));
            }
            start = next;
        }
    }
    if start < text.len() {
        ranges.push((start, text.len()));
    }
    ranges
}

/// Whitespace becomes glue the line breaker may stretch or drop; the rest is a
/// word that has to stay whole.
pub fn kind_of(piece: &str) -> ItemKind {
    if piece.chars().all(char::is_whitespace) {
        ItemKind::Glue
    } else {
        ItemKind::Word
    }
}

/// Records every run the paint traversal asks for, and measures nothing.
///
/// Used for the collecting pass. Because that pass never paginates, it never
/// calls `finish_page`, so `LayoutState` never resets and footnote caller
/// letters run monotonically `0..N_total`. Any real pagination can only ever
/// need a prefix of that, so what this records is a provable superset.
#[derive(Debug, Default)]
pub struct RecordingMeasurer {
    runs: Vec<(Style, String)>,
    seen: HashSet<(Style, String)>,
}

impl Measurer for RecordingMeasurer {
    fn measure(&mut self, text: &str, style: Style) -> Vec<Piece> {
        if text.is_empty() {
            return Vec::new();
        }
        let key = (style, text.to_string());
        if self.seen.insert(key.clone()) {
            self.runs.push(key);
        }
        split_runs(text)
            .into_iter()
            .map(|(start, end)| {
                let piece = &text[start..end];
                (piece.to_string(), 0.0, kind_of(piece))
            })
            .collect()
    }

    fn recorded(&self) -> &[(Style, String)] {
        &self.runs
    }
}

/// Deterministic synthetic widths: half the font size per character.
///
/// Nothing inside Rust measures real text any more. This exists so the layout
/// algorithm -- line breaking, column packing, pagination -- can be exercised
/// by tests and the dev CLI without a host to measure for them. It is not an
/// approximation of any font.
#[derive(Debug, Default)]
pub struct FixedMeasurer {
    sizes: HashMap<Style, f32>,
}

impl FixedMeasurer {
    pub fn new(sizes: HashMap<Style, f32>) -> Self {
        Self { sizes }
    }
}

impl Measurer for FixedMeasurer {
    fn measure(&mut self, text: &str, style: Style) -> Vec<Piece> {
        let size = self.sizes.get(&style).copied().unwrap_or(16.0);
        split_runs(text)
            .into_iter()
            .map(|(start, end)| {
                let piece = &text[start..end];
                let width = piece.chars().count() as f32 * size * 0.5;
                (piece.to_string(), width, kind_of(piece))
            })
            .collect()
    }
}

/// Serves widths measured outside Rust, keyed by the whole run.
///
/// Keyed by `(style, run)` rather than by individual piece because pieces have
/// to be measured in the context of their run; a per-piece table would imply
/// standalone measurement, which drifts ~6x further from Skia.
#[derive(Debug, Default)]
pub struct TableMeasurer {
    table: HashMap<(Style, String), Vec<f32>>,
    misses: Vec<(Style, String)>,
}

impl TableMeasurer {
    pub fn new(table: HashMap<(Style, String), Vec<f32>>) -> Self {
        Self {
            table,
            misses: Vec::new(),
        }
    }
}

impl Measurer for TableMeasurer {
    fn measure(&mut self, text: &str, style: Style) -> Vec<Piece> {
        if text.is_empty() {
            return Vec::new();
        }
        let ranges = split_runs(text);
        let widths = self.table.get(&(style, text.to_string()));

        match widths {
            Some(widths) if widths.len() == ranges.len() => ranges
                .into_iter()
                .zip(widths)
                .map(|((start, end), width)| {
                    let piece = &text[start..end];
                    (piece.to_string(), *width, kind_of(piece))
                })
                .collect(),
            _ => {
                self.misses.push((style, text.to_string()));
                ranges
                    .into_iter()
                    .map(|(start, end)| {
                        let piece = &text[start..end];
                        (piece.to_string(), 0.0, kind_of(piece))
                    })
                    .collect()
            }
        }
    }

    fn misses(&self) -> &[(Style, String)] {
        &self.misses
    }
}

// ---------------------------------------------------------------------------
// Wire format
// ---------------------------------------------------------------------------
//
// Runs cross the boundary already split into pieces, so the host never has to
// reimplement `split_runs`. Concatenating a run's pieces reproduces its text
// exactly, which is what lets the host derive each piece's range in whatever
// string encoding it uses -- UTF-16, for `dart:ui` -- without mapping byte
// offsets. Widths come back as one flat array in the same order.
//
// Runs blob, little-endian:
//   u32 run_count
//   per run: i32 style, u32 piece_count,
//            per piece: u32 utf8_len, bytes

/// Serializes `runs` with each run pre-split into its pieces.
pub fn encode_runs(runs: &[(Style, String)]) -> Vec<u8> {
    let mut out = Vec::new();
    out.extend_from_slice(&(runs.len() as u32).to_le_bytes());
    for (style, text) in runs {
        out.extend_from_slice(&(*style as i32).to_le_bytes());
        let ranges = split_runs(text);
        out.extend_from_slice(&(ranges.len() as u32).to_le_bytes());
        for (start, end) in ranges {
            let piece = text[start..end].as_bytes();
            out.extend_from_slice(&(piece.len() as u32).to_le_bytes());
            out.extend_from_slice(piece);
        }
    }
    out
}

/// Rebuilds a width table from the runs blob and the widths measured for it.
///
/// Fails rather than guessing: a short or misaligned width array means the host
/// measured something other than what was asked for, and laying out on that
/// would produce a plausible-looking wrong page.
pub fn decode_table(
    blob: &[u8],
    widths: &[f32],
) -> Result<HashMap<(Style, String), Vec<f32>>, String> {
    let mut at = 0usize;
    let u32_at = |at: &mut usize| -> Result<u32, String> {
        if *at + 4 > blob.len() {
            return Err("runs blob truncated".to_string());
        }
        let v = u32::from_le_bytes(blob[*at..*at + 4].try_into().unwrap());
        *at += 4;
        Ok(v)
    };

    let run_count = u32_at(&mut at)? as usize;
    let mut table = HashMap::with_capacity(run_count);
    let mut taken = 0usize;

    for _ in 0..run_count {
        let style = Style::from_i32(u32_at(&mut at)? as i32)
            .ok_or_else(|| "unknown style id in runs blob".to_string())?;
        let piece_count = u32_at(&mut at)? as usize;

        let mut text = String::new();
        for _ in 0..piece_count {
            let len = u32_at(&mut at)? as usize;
            if at + len > blob.len() {
                return Err("runs blob truncated mid-piece".to_string());
            }
            text.push_str(
                std::str::from_utf8(&blob[at..at + len]).map_err(|e| e.to_string())?,
            );
            at += len;
        }

        if taken + piece_count > widths.len() {
            return Err(format!(
                "only {} widths for {} pieces",
                widths.len(),
                taken + piece_count
            ));
        }
        table.insert(
            (style, text),
            widths[taken..taken + piece_count].to_vec(),
        );
        taken += piece_count;
    }

    if taken != widths.len() {
        return Err(format!(
            "{} widths supplied, {} pieces asked for",
            widths.len(),
            taken
        ));
    }
    Ok(table)
}
