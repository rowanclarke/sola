//! The web face of the renderer.
//!
//! Deliberately not a port of the C ABI. That ABI is why the Dart side needs
//! 700 lines of malloc/out-param/free marshalling, and reproducing it in
//! JavaScript would recreate all of it. `wasm-bindgen` already does the
//! marshalling, so this exposes ordinary Rust types and lets it.
//!
//! Two things fall out. There is no book handle: a book crosses as bytes and
//! `rkyv::access` borrows them in place, which is zero-copy anyway and removes
//! a lifetime hazard. And there is no page-fragment struct array -- pages come
//! back as the same blob the native path uses, decoded by shared Dart code.

use wasm_bindgen::prelude::*;

use crate::painter::{
    Dimensions, Index, Paint, Painter, Renderer, Style, StyleSpec, decode_table, encode_runs,
};
use crate::{LayoutResult, page_blob};
use rkyv::rancor::Error as RkyvError;
use usfm::{ArchivedBook, parse};

fn js(error: impl std::fmt::Display) -> JsValue {
    JsValue::from_str(&error.to_string())
}

fn book_of(bytes: &[u8]) -> Result<&ArchivedBook, JsValue> {
    rkyv::access::<ArchivedBook, RkyvError>(bytes).map_err(js)
}

#[wasm_bindgen]
pub struct WasmRenderer {
    inner: Renderer,
}

#[wasm_bindgen]
impl WasmRenderer {
    #[wasm_bindgen(constructor)]
    pub fn new() -> WasmRenderer {
        WasmRenderer {
            inner: Renderer::new(),
        }
    }

    pub fn register_style(
        &mut self,
        style: i32,
        font_family: String,
        font_size: f32,
        height: f32,
        letter_spacing: f32,
        word_spacing: f32,
        underline: bool,
    ) -> Result<(), JsValue> {
        let style = Style::from_i32(style).ok_or_else(|| js("unknown style id"))?;
        let spec = StyleSpec {
            font_family,
            font_size,
            height,
            letter_spacing,
            word_spacing,
            underline: if underline { 1 } else { 0 },
        };
        self.inner.insert_style(style, spec.clone());
        // Mirrors `register_style` in lib.rs: the chapter drop cap is derived
        // from the body style unless something registers it explicitly later.
        if style == Style::Normal {
            let mut chapter = spec;
            chapter.font_size *= 2.0 * chapter.height;
            chapter.height = 1.0;
            self.inner.insert_style(Style::Chapter, chapter);
        }
        Ok(())
    }

    /// Every run the layout pass will need measured. Lays nothing out.
    pub fn collect_runs(&mut self, book: &[u8], dim: &WasmDimensions) -> Result<Vec<u8>, JsValue> {
        let archived = book_of(book)?;
        let mut painter = Painter::collecting(&self.inner, dim.to_native());
        archived.paint(&mut painter);
        Ok(encode_runs(painter.measurer().recorded()))
    }

    /// Installs widths measured by the host for the runs it was handed.
    pub fn set_width_table(&mut self, runs: &[u8], widths: &[f32]) -> Result<(), JsValue> {
        let table = decode_table(runs, widths).map_err(js)?;
        self.inner.set_width_table(table);
        Ok(())
    }

    pub fn layout(&mut self, book: &[u8], dim: &WasmDimensions) -> Result<WasmLayout, JsValue> {
        if self.inner.width_table().is_none() {
            return Err(js(
                "no width table: call collect_runs, measure, then set_width_table",
            ));
        }
        let archived = book_of(book)?;
        let mut painter = Painter::new(&self.inner, dim.to_native());
        archived.paint(&mut painter);

        let misses = painter.measurer().misses();
        if !misses.is_empty() {
            return Err(js(format!(
                "{} runs had no measured width, e.g. {:?}",
                misses.len(),
                &misses[..misses.len().min(3)]
            )));
        }

        let (pages, indices) = painter.layout();
        let verses: Vec<Index> = indices
            .keys()
            .filter(|index| index.verse.is_some())
            .cloned()
            .collect();
        let result = LayoutResult {
            pages,
            indices,
            verses,
        };

        let (pages, page_offsets) = result.serialize_pages().map_err(js)?;
        Ok(WasmLayout {
            pages,
            page_offsets,
            indices: rkyv::to_bytes::<RkyvError>(&result.indices)
                .map_err(js)?
                .to_vec(),
            verses: rkyv::to_bytes::<RkyvError>(&result.verses)
                .map_err(js)?
                .to_vec(),
            verse_ranges: result.compute_verse_ranges(),
        })
    }
}

impl Default for WasmRenderer {
    fn default() -> Self {
        Self::new()
    }
}

#[wasm_bindgen]
pub struct WasmDimensions {
    width: f32,
    height: f32,
    header_height: f32,
    drop_cap_padding: f32,
    columns: u32,
    gutter: f32,
}

#[wasm_bindgen]
impl WasmDimensions {
    #[wasm_bindgen(constructor)]
    pub fn new(
        width: f32,
        height: f32,
        header_height: f32,
        drop_cap_padding: f32,
        columns: u32,
        gutter: f32,
    ) -> WasmDimensions {
        WasmDimensions {
            width,
            height,
            header_height,
            drop_cap_padding,
            columns,
            gutter,
        }
    }
}

impl WasmDimensions {
    fn to_native(&self) -> Dimensions {
        Dimensions {
            width: self.width,
            height: self.height,
            header_height: self.header_height,
            drop_cap_padding: self.drop_cap_padding,
            columns: self.columns,
            gutter: self.gutter,
        }
    }
}

/// Everything one render produces, in the same formats the native path writes.
#[wasm_bindgen]
pub struct WasmLayout {
    pages: Vec<u8>,
    page_offsets: Vec<u8>,
    indices: Vec<u8>,
    verses: Vec<u8>,
    verse_ranges: Vec<u8>,
}

#[wasm_bindgen]
impl WasmLayout {
    #[wasm_bindgen(getter)]
    pub fn pages(&self) -> Vec<u8> {
        self.pages.clone()
    }

    #[wasm_bindgen(getter)]
    pub fn page_offsets(&self) -> Vec<u8> {
        self.page_offsets.clone()
    }

    #[wasm_bindgen(getter)]
    pub fn indices(&self) -> Vec<u8> {
        self.indices.clone()
    }

    #[wasm_bindgen(getter)]
    pub fn verses(&self) -> Vec<u8> {
        self.verses.clone()
    }

    #[wasm_bindgen(getter)]
    pub fn verse_ranges(&self) -> Vec<u8> {
        self.verse_ranges.clone()
    }
}

#[wasm_bindgen]
pub fn serialize_usfm_wasm(usfm: &str) -> Result<Vec<u8>, JsValue> {
    let book = parse(usfm);
    Ok(rkyv::to_bytes::<RkyvError>(&book).map_err(js)?.to_vec())
}

#[wasm_bindgen]
pub fn book_identifier_wasm(book: &[u8]) -> Result<String, JsValue> {
    use usfm::ArchivedBookContents as Content;
    let archived = book_of(book)?;
    archived
        .contents
        .iter()
        .find_map(|c| match c {
            Content::Id { code, .. } => Some(code.to_identifier().to_string()),
            _ => None,
        })
        .ok_or_else(|| js("book has no \\id"))
}

#[wasm_bindgen]
pub fn indices_book_title_wasm(indices: &[u8]) -> Result<String, JsValue> {
    let archived =
        rkyv::access::<crate::painter::ArchivedIndices, RkyvError>(indices).map_err(js)?;
    Ok(archived
        .keys()
        .find(|i| i.chapter.is_none() && i.verse.is_none())
        .map(|i| i.header.as_str().to_string())
        .unwrap_or_default())
}

/// One page's fragments, in the blob format `decodePageBlob` reads.
#[wasm_bindgen]
pub fn page_fragments_wasm(page: &[u8]) -> Result<Vec<u8>, JsValue> {
    let archived =
        rkyv::access::<crate::painter::layout::ArchivedPage, RkyvError>(page).map_err(js)?;
    Ok(page_blob(archived))
}
