use std::{
    collections::HashMap,
    ffi::c_char,
    slice::from_raw_parts,
    str::from_utf8_unchecked,
};

use rkyv::{api::low::deserialize, rancor::Error};

use super::{Style, Text, layout::ArchivedPage};
use super::layout::{InlineItem, Section};
use super::measure::Measurer;

#[derive(Debug, Clone, Copy)]
#[repr(C)]
pub struct TextStyle {
    pub font_family: *const c_char,
    pub font_family_len: usize,
    pub font_size: f32,
    pub height: f32,
    pub letter_spacing: f32,
    pub word_spacing: f32,
    pub underline: i32,
}

/// A style as the renderer holds it: owned, with no borrowed pointers.
///
/// The FFI boundary type [`TextStyle`] carries a `*const c_char` into caller
/// memory that nothing ever frees, so the renderer's styles were only valid for
/// as long as Dart happened to keep the family name alive. It also cannot exist
/// on wasm, where there is no shared address space to point into. This owns its
/// copy; `TextStyle` stays exactly as it is, purely as the C boundary type.
#[derive(Debug, Clone)]
pub struct StyleSpec {
    pub font_family: String,
    pub font_size: f32,
    pub height: f32,
    pub letter_spacing: f32,
    pub word_spacing: f32,
    pub underline: i32,
}

impl From<&TextStyle> for StyleSpec {
    fn from(c: &TextStyle) -> Self {
        Self {
            font_family: c.font_family().to_string(),
            font_size: c.font_size,
            height: c.height,
            letter_spacing: c.letter_spacing,
            word_spacing: c.word_spacing,
            underline: c.underline,
        }
    }
}

impl TextStyle {
    fn font_family(&self) -> &str {
        unsafe {
            from_utf8_unchecked(from_raw_parts(
                self.font_family as *const u8,
                self.font_family_len,
            ))
        }
    }

}

#[derive(Debug, Clone)]
pub struct Renderer {
    style_collection: HashMap<Style, StyleSpec>,
    /// Widths measured by the host. Layout cannot run without it: nothing in
    /// this crate can shape text any more.
    width_table: Option<HashMap<(Style, String), Vec<f32>>>,
}

impl Renderer {
    pub fn new() -> Self {
        Self {
            style_collection: HashMap::new(),
            width_table: None,
        }
    }


    pub fn width_table(&self) -> Option<&HashMap<(Style, String), Vec<f32>>> {
        self.width_table.as_ref()
    }

    pub fn set_width_table(&mut self, table: HashMap<(Style, String), Vec<f32>>) {
        self.width_table = Some(table);
    }

    pub fn insert_style(&mut self, style: Style, spec: StyleSpec) {
        self.style_collection.insert(style, spec);
    }

    pub fn line_height(&self, style: &Style) -> f32 {
        let text_style = &self.style_collection[style];
        text_style.height * text_style.font_size
    }






    pub fn page(&self, page: &ArchivedPage) -> Vec<Text> {
        page.iter()
            .map(|fragment| {
                let spec =
                    &self.style_collection[&deserialize::<_, Error>(&fragment.style).unwrap()];
                // Borrowed back out of the renderer, which outlives the page.
                let style = TextStyle {
                    font_family: spec.font_family.as_ptr() as *const c_char,
                    font_family_len: spec.font_family.len(),
                    font_size: spec.font_size,
                    height: spec.height,
                    letter_spacing: spec.letter_spacing,
                    word_spacing: spec.word_spacing + fragment.word_spacing.to_native(),
                    underline: spec.underline,
                };
                let text = fragment.text.as_bytes();
                let len = text.len();
                let ptr = text.as_ptr() as *const c_char;
                Text(
                    ptr,
                    len,
                    deserialize::<_, Error>(&fragment.rect).unwrap(),
                    style,
                )
            })
            .collect()
    }
}

/// Turn `(text, style)` segments into inline items with measured widths.
///
/// Segmentation and measurement both come out of `m`; everything here is
/// bookkeeping. Each segment is measured as its own run, which is what the
/// two live call sites already ask for -- both pass a single pair.
pub fn shape_segments(
    m: &mut dyn Measurer,
    segments: &[(String, Style)],
    section: Section,
) -> Vec<InlineItem> {
    let mut items = Vec::new();
    for (text, style) in segments {
        for (text, width, kind) in m.measure(text, *style) {
            items.push(InlineItem {
                text,
                style: *style,
                width,
                kind,
                section,
                index_id: None,
            });
        }
    }
    items
}
