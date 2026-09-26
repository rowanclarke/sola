mod error;
mod ffi;
mod painter;
mod reference;
#[cfg(not(target_arch = "wasm32"))]
mod search;
#[cfg(target_arch = "wasm32")]
mod wasm;

use error::SolaError;
use ffi::{read_bytes, read_ref, read_str, run_ffi, write_bytes_out};
use painter::{
    Dimensions, FixedMeasurer, Index, Indices, MeasurerTrait, Paint, Painter, Renderer, Style,
    StyleSpec, Text, TextStyle, decode_table, encode_runs,
};
use rkyv::rancor::Error as RkyvError;
use std::ffi::{c_char, c_void};
use usfm::{ArchivedBook, parse};

use crate::painter::layout::{ArchivedPage, Page};

/// Magic and version of the offset table written alongside `pages`, so a
/// stale table from an older format is rejected rather than misread.
const PAGE_INDEX_MAGIC: &[u8; 4] = b"SOPI";
const PAGE_INDEX_VERSION: u32 = 1;

/// Holds the result of layout() for FFI access.
pub(crate) struct LayoutResult {
    pages: Vec<Page>,
    indices: Indices,
    verses: Vec<Index>,
}

impl LayoutResult {
    /// Serializes each page as its own self-contained archive, concatenated
    /// into one blob, plus an offset table over them.
    ///
    /// Splitting the archive per page is what lets a reader pull a single page
    /// off disk — seek to `offsets[n]`, read `offsets[n + 1] - offsets[n]`
    /// bytes, and access that slice on its own — instead of mapping the whole
    /// book to reach one page.
    ///
    /// The table is `SOPI`, a `u32` version, a `u32` page count, then
    /// `count + 1` little-endian `u32` offsets.
    fn serialize_pages(&self) -> Result<(Vec<u8>, Vec<u8>), SolaError> {
        let mut data = Vec::new();
        let mut offsets: Vec<u32> = Vec::with_capacity(self.pages.len() + 1);
        offsets.push(0);
        for page in &self.pages {
            let bytes = rkyv::to_bytes::<RkyvError>(page)
                .map_err(|e| SolaError::Serialization(e.to_string()))?;
            data.extend_from_slice(&bytes);
            let end = u32::try_from(data.len()).map_err(|_| {
                SolaError::Serialization("pages exceed the 4 GiB offset table limit".to_string())
            })?;
            offsets.push(end);
        }

        let mut index = Vec::with_capacity(12 + 4 * offsets.len());
        index.extend_from_slice(PAGE_INDEX_MAGIC);
        index.extend_from_slice(&PAGE_INDEX_VERSION.to_le_bytes());
        index.extend_from_slice(&(self.pages.len() as u32).to_le_bytes());
        for offset in offsets {
            index.extend_from_slice(&offset.to_le_bytes());
        }
        Ok((data, index))
    }

    fn compute_verse_ranges(&self) -> Vec<u8> {
        let num_pages = self.pages.len();
        let mut page_verses: Vec<Vec<(u16, u16)>> = vec![Vec::new(); num_pages];
        for (index, &page) in &self.indices {
            if let (Some(chapter), Some(verse)) = (index.chapter, index.verse) {
                if page < num_pages {
                    page_verses[page].push((chapter, verse));
                }
            }
        }

        let mut parts: Vec<String> = Vec::with_capacity(num_pages);
        for verses in &page_verses {
            if verses.is_empty() {
                parts.push(String::new());
                continue;
            }
            let mut sorted = verses.clone();
            sorted.sort();
            let (fc, fv) = sorted.first().unwrap();
            let (lc, lv) = sorted.last().unwrap();
            parts.push(format!("{}:{}\t{}:{}", fc, fv, lc, lv));
        }
        parts.join("\n").into_bytes()
    }
}

// ---------------------------------------------------------------------------
// Renderer setup (infallible)
// ---------------------------------------------------------------------------

#[unsafe(no_mangle)]
pub extern "C" fn renderer() -> *mut c_void {
    Box::into_raw(Box::new(Renderer::new())) as *mut c_void
}

/// Retained as a no-op so callers built against the old ABI keep linking.
///
/// Fonts were only ever needed to shape text, and nothing here shapes text any
/// more -- the host measures with the font it is already going to paint with.
#[unsafe(no_mangle)]
pub extern "C" fn register_font_family(
    _renderer: *mut c_void,
    _family: *const c_char,
    _family_len: usize,
    _data: *mut u8,
    _len: usize,
    _out_error: *mut *mut c_char,
    _out_error_len: *mut usize,
) {
}

#[unsafe(no_mangle)]
pub extern "C" fn register_style(renderer: *mut c_void, style: Style, text_style: *mut TextStyle) {
    let renderer = unsafe { &mut *(renderer as *mut Renderer) };
    let text_style = unsafe { &*text_style };
    renderer.insert_style(style, StyleSpec::from(text_style));
    match style {
        Style::Normal => {
            let mut chapter_style = StyleSpec::from(text_style);
            chapter_style.font_size *= 2.0 * chapter_style.height;
            chapter_style.height = 1.0;
            renderer.insert_style(Style::Chapter, chapter_style);
        }
        _ => (),
    }
}

// ---------------------------------------------------------------------------
// USFM serialization
// ---------------------------------------------------------------------------

#[unsafe(no_mangle)]
pub extern "C" fn serialize_usfm(
    usfm: *const u8,
    usfm_len: usize,
    out: *mut *const u8,
    out_len: *mut usize,
    out_error: *mut *mut c_char,
    out_error_len: *mut usize,
) {
    log!("[FFI] serialize_usfm: {} bytes input", usfm_len);
    let Some(bytes) = run_ffi(
        || {
            let usfm = unsafe { read_str(usfm, usfm_len) };
            let book = parse(&usfm);
            rkyv::to_bytes::<RkyvError>(&book).map_err(|e| SolaError::Serialization(e.to_string()))
        },
        out_error,
        out_error_len,
    ) else {
        return;
    };
    log!("[FFI] serialize_usfm: output {} bytes", bytes.len());
    unsafe { write_bytes_out(bytes.into_vec(), out, out_len) };
}

#[unsafe(no_mangle)]
pub extern "C" fn archived_book(
    book: *const u8,
    book_len: usize,
    out_error: *mut *mut c_char,
    out_error_len: *mut usize,
) -> *const c_void {
    run_ffi(
        || {
            let bytes = unsafe { read_bytes(book, book_len) };
            let archived = rkyv::access::<ArchivedBook, RkyvError>(bytes)
                .map_err(|e| SolaError::Deserialization(e.to_string()))?;
            Ok(archived as *const ArchivedBook as *const c_void)
        },
        out_error,
        out_error_len,
    )
    .unwrap_or(std::ptr::null())
}

#[unsafe(no_mangle)]
pub extern "C" fn book_identifier(
    book: *const c_void,
    out: *mut *const u8,
    out_len: *mut usize,
    out_error: *mut *mut c_char,
    out_error_len: *mut usize,
) {
    let Some((ptr, len)) = run_ffi(
        || {
            use usfm::ArchivedBookContents as Content;
            let book = unsafe { read_ref::<ArchivedBook>(book) };
            if let Some(Content::Id { code, .. }) = book
                .contents
                .iter()
                .find(|c| matches!(c, Content::Id { .. }))
            {
                let id = code.to_identifier();
                Ok((id.as_ptr(), id.len()))
            } else {
                Err(SolaError::MissingIdentifier)
            }
        },
        out_error,
        out_error_len,
    ) else {
        return;
    };
    unsafe {
        *out = ptr;
        *out_len = len;
    }
}

// ---------------------------------------------------------------------------
// Layout & pages
// ---------------------------------------------------------------------------

/// Enumerates every run the layout pass will need measured.
///
/// Lays nothing out: no scaffold, so no page breaks, so footnote caller letters
/// run monotonically and what comes back is a superset of anything a real
/// pagination can ask for. That also makes the result independent of `dim`,
/// so one collection serves every page size.
#[unsafe(no_mangle)]
pub extern "C" fn collect_runs(
    renderer: *const c_void,
    book: *const c_void,
    dim: *mut Dimensions,
    out: *mut *const u8,
    out_len: *mut usize,
    out_error: *mut *mut c_char,
    out_error_len: *mut usize,
) {
    let Some(blob) = run_ffi(
        || {
            let renderer = unsafe { read_ref::<Renderer>(renderer) };
            let book = unsafe { read_ref::<ArchivedBook>(book) };
            let dim = unsafe { Box::from_raw(dim) };

            let mut painter = Painter::collecting(renderer, *dim);
            book.paint(&mut painter);
            Ok(encode_runs(painter.measurer().recorded()))
        },
        out_error,
        out_error_len,
    ) else {
        return;
    };
    log!("[FFI] collect_runs: {} bytes", blob.len());
    unsafe {
        write_bytes_out(blob, out, out_len);
    }
}

/// Installs widths measured by the host, keyed by the runs blob they answer.
#[unsafe(no_mangle)]
pub extern "C" fn set_width_table(
    renderer: *mut c_void,
    runs: *const u8,
    runs_len: usize,
    widths: *const f32,
    widths_len: usize,
    out_error: *mut *mut c_char,
    out_error_len: *mut usize,
) {
    run_ffi(
        || {
            let renderer = unsafe { &mut *(renderer as *mut Renderer) };
            let runs = unsafe { read_bytes(runs, runs_len) };
            let widths = if widths_len == 0 {
                &[][..]
            } else {
                unsafe { std::slice::from_raw_parts(widths, widths_len) }
            };
            let table = decode_table(runs, widths).map_err(SolaError::Deserialization)?;
            log!("[FFI] set_width_table: {} runs", table.len());
            renderer.set_width_table(table);
            Ok(())
        },
        out_error,
        out_error_len,
    );
}

#[unsafe(no_mangle)]
pub extern "C" fn layout(
    renderer: *const c_void,
    book: *const c_void,
    dim: *mut Dimensions,
    out_error: *mut *mut c_char,
    out_error_len: *mut usize,
) -> *mut c_void {
    log!("[FFI] layout starting...");
    run_ffi(
        || {
            let renderer = unsafe { read_ref::<Renderer>(renderer) };
            let book = unsafe { read_ref::<ArchivedBook>(book) };
            let dim = unsafe { Box::from_raw(dim) };

            if renderer.width_table().is_none() {
                return Err(SolaError::Deserialization(
                    "no width table: call collect_runs, measure, then set_width_table"
                        .to_string(),
                ));
            }

            let mut painter = Painter::new(renderer, *dim.clone());
            book.paint(&mut painter);

            // A run the collecting pass never recorded would be laid out at
            // width zero -- a page that looks plausible and is wrong. Refuse.
            let misses = painter.measurer().misses();
            if !misses.is_empty() {
                return Err(SolaError::Deserialization(format!(
                    "{} runs had no measured width, e.g. {:?}",
                    misses.len(),
                    &misses[..misses.len().min(3)]
                )));
            }

            let (pages, indices) = painter.layout();

            // Extract verses from indices (all entries with a verse field)
            let verses: Vec<Index> = indices
                .keys()
                .filter(|idx| idx.verse.is_some())
                .cloned()
                .collect();

            let result = LayoutResult {
                pages,
                indices,
                verses,
            };
            log!("[FFI] layout complete");
            Ok(Box::into_raw(Box::new(result)) as *mut c_void)
        },
        out_error,
        out_error_len,
    )
    .unwrap_or(std::ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "C" fn serialize_pages(
    layout_result: *const c_void,
    out: *mut *const u8,
    out_len: *mut usize,
    out_index: *mut *const u8,
    out_index_len: *mut usize,
    out_error: *mut *mut c_char,
    out_error_len: *mut usize,
) {
    let Some((data, index)) = run_ffi(
        || {
            let result = unsafe { read_ref::<LayoutResult>(layout_result) };
            result.serialize_pages()
        },
        out_error,
        out_error_len,
    ) else {
        return;
    };
    log!(
        "[FFI] serialize_pages: {} bytes, {} byte index",
        data.len(),
        index.len()
    );
    unsafe {
        write_bytes_out(data, out, out_len);
        write_bytes_out(index, out_index, out_index_len);
    }
}

/// Materializes one page from the bytes of its own archive — the slice of the
/// `pages` blob the offset table points at.
///
/// The returned [`Text`] values borrow their strings from `page`, so the caller
/// must keep that buffer alive until it has copied them out, then release the
/// list with [`page_free`].
#[unsafe(no_mangle)]
pub extern "C" fn page_from_bytes(
    renderer: *const c_void,
    page: *const u8,
    page_len: usize,
    out: *mut *const Text,
    out_len: *mut usize,
    out_error: *mut *mut c_char,
    out_error_len: *mut usize,
) {
    let Some((ptr, len)) = run_ffi(
        || {
            let renderer = unsafe { read_ref::<Renderer>(renderer) };
            let bytes = unsafe { read_bytes(page, page_len) };
            let archived = rkyv::access::<ArchivedPage, RkyvError>(bytes)
                .map_err(|e| SolaError::Deserialization(e.to_string()))?;
            let texts = renderer.page(archived).into_boxed_slice();
            let len = texts.len();
            Ok((Box::into_raw(texts) as *const Text, len))
        },
        out_error,
        out_error_len,
    ) else {
        return;
    };
    unsafe {
        *out = ptr;
        *out_len = len;
    }
}

/// One page's fragments as a flat blob, with styles left unresolved.
///
/// Replaces the `Text[]` array, whose `TextStyle` carried a `*const c_char`
/// into renderer memory. Emitting the style *id* and the per-fragment word
/// spacing delta instead means the caller resolves against its own style table
/// -- which it already owns -- so nothing points across the boundary and the
/// same path works on wasm, where there is no shared address space.
///
/// Layout, little-endian:
///   u32 count
///   per fragment: i32 style, f32 top, left, width, height,
///                 f32 word_spacing_delta, u32 text_len, text bytes
pub(crate) fn page_blob(page: &ArchivedPage) -> Vec<u8> {
    let mut out = Vec::new();
    out.extend_from_slice(&(page.len() as u32).to_le_bytes());
    for fragment in page.iter() {
        let style: Style = rkyv::deserialize::<_, RkyvError>(&fragment.style).unwrap();
        out.extend_from_slice(&(style as i32).to_le_bytes());
        for value in [
            fragment.rect.top.to_native(),
            fragment.rect.left.to_native(),
            fragment.rect.width.to_native(),
            fragment.rect.height.to_native(),
            fragment.word_spacing.to_native(),
        ] {
            out.extend_from_slice(&value.to_le_bytes());
        }
        let text = fragment.text.as_bytes();
        out.extend_from_slice(&(text.len() as u32).to_le_bytes());
        out.extend_from_slice(text);
    }
    out
}

#[unsafe(no_mangle)]
pub extern "C" fn page_fragments(
    page: *const u8,
    page_len: usize,
    out: *mut *const u8,
    out_len: *mut usize,
    out_error: *mut *mut c_char,
    out_error_len: *mut usize,
) {
    let Some(blob) = run_ffi(
        || {
            let bytes = unsafe { read_bytes(page, page_len) };
            let archived = rkyv::access::<ArchivedPage, RkyvError>(bytes)
                .map_err(|e| SolaError::Deserialization(e.to_string()))?;
            Ok(page_blob(archived))
        },
        out_error,
        out_error_len,
    ) else {
        return;
    };
    unsafe {
        write_bytes_out(blob, out, out_len);
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn page_free(page: *mut Text, len: usize) {
    if page.is_null() || len == 0 {
        return;
    }
    unsafe {
        drop(Box::from_raw(std::ptr::slice_from_raw_parts_mut(page, len)));
    }
}

// ---------------------------------------------------------------------------
// Indices & verses
// ---------------------------------------------------------------------------

#[unsafe(no_mangle)]
pub extern "C" fn serialize_indices(
    layout_result: *const c_void,
    out: *mut *const u8,
    out_len: *mut usize,
    out_error: *mut *mut c_char,
    out_error_len: *mut usize,
) {
    let Some(bytes) = run_ffi(
        || {
            let result = unsafe { read_ref::<LayoutResult>(layout_result) };
            rkyv::to_bytes::<RkyvError>(&result.indices)
                .map_err(|e| SolaError::Serialization(e.to_string()))
        },
        out_error,
        out_error_len,
    ) else {
        return;
    };
    unsafe { write_bytes_out(bytes.into_vec(), out, out_len) };
}

#[unsafe(no_mangle)]
pub extern "C" fn serialize_verses(
    layout_result: *const c_void,
    out: *mut *const u8,
    out_len: *mut usize,
    out_error: *mut *mut c_char,
    out_error_len: *mut usize,
) {
    let Some(bytes) = run_ffi(
        || {
            let result = unsafe { read_ref::<LayoutResult>(layout_result) };
            rkyv::to_bytes::<RkyvError>(&result.verses)
                .map_err(|e| SolaError::Serialization(e.to_string()))
        },
        out_error,
        out_error_len,
    ) else {
        return;
    };
    unsafe { write_bytes_out(bytes.into_vec(), out, out_len) };
}

#[unsafe(no_mangle)]
pub extern "C" fn serialize_verse_ranges(
    layout_result: *const c_void,
    out: *mut *const u8,
    out_len: *mut usize,
) {
    let result = unsafe { read_ref::<LayoutResult>(layout_result) };
    unsafe { write_bytes_out(result.compute_verse_ranges(), out, out_len) };
}

// ---------------------------------------------------------------------------
// Android logging
// ---------------------------------------------------------------------------

#[cfg(target_os = "android")]
#[link(name = "log")]
unsafe extern "C" {
    fn __android_log_print(prio: i32, tag: *const c_char, fmt: *const c_char, ...) -> i32;
}

#[cfg(target_os = "android")]
#[macro_export]
macro_rules! log {
    ($($arg:tt)*) => {{
        use std::ffi::{CString, c_char};
        let message = CString::new(format!($($arg)*)).unwrap();

        const ANDROID_LOG_INFO: i32 = 4;
        unsafe {
            crate::__android_log_print(
                ANDROID_LOG_INFO,
                b"bible\0".as_ptr() as *const c_char,
                b"%s\0".as_ptr() as *const c_char,
                message.as_ptr()
            );
        }
    }};
}

#[cfg(not(target_os = "android"))]
#[macro_export]
macro_rules! log {
    ($($arg:tt)*) => {{
        println!($($arg)*);
    }}
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ffi::{bytes_free, free_error};
    use std::ptr;

    /// (pages.len(), fnv1a(pages), offsets.len(), fnv1a(offsets)) for
    /// test.usfm at 344x702, 2 columns, gutter 16.
    ///
    /// Re-cut when `skia-safe` was removed. It no longer pins real font
    /// metrics -- it pins the layout algorithm and the two-phase protocol
    /// against [`FixedMeasurer`]'s synthetic widths, which is what this crate
    /// is still responsible for. Real metrics are checked on the Dart side,
    /// where the engine that measures is the one that paints.
    const BASELINE: (usize, u64, usize, u64) =
        (12076, 2624986246001958679, 32, 15680479921717328735);

    const STYLES: [(Style, f32, f32); 8] = [
        (Style::Normal, 16.0, 1.5),
        (Style::Header, 24.0, 1.0),
        (Style::Verse, 10.0, 1.0),
        (Style::Chapter, 48.0, 1.0),
        (Style::Word, 16.0, 1.5),
        (Style::Caller, 10.0, 1.0),
        (Style::Footnote, 12.0, 1.5),
        (Style::CrossRef, 12.0, 1.5),
    ];

    struct Out {
        error: *mut c_char,
        error_len: usize,
    }

    impl Out {
        fn new() -> Self {
            Self {
                error: ptr::null_mut(),
                error_len: 0,
            }
        }

        fn check(&self) {
            if self.error_len > 0 {
                let msg = unsafe { read_str(self.error as *const u8, self.error_len) };
                panic!("FFI error: {msg}");
            }
        }
    }

    /// Lays out the test book exactly as the app does, and returns the
    /// renderer and the `pages`/`page_offsets` pair written to disk.
    fn render() -> (*mut c_void, Vec<u8>, Vec<u8>) {
        let manifest = env!("CARGO_MANIFEST_DIR");
        let usfm = std::fs::read_to_string(format!("{manifest}/test.usfm")).unwrap();
        let font =
            std::fs::read(format!("{manifest}/../assets/fonts/AveriaSerifLibre-Regular.ttf"))
                .unwrap();

        let mut out = Out::new();
        let renderer = renderer();

        let family = "AveriaSerifLibre";
        register_font_family(
            renderer,
            family.as_ptr() as *const c_char,
            family.len(),
            font.as_ptr() as *mut u8,
            font.len(),
            &mut out.error,
            &mut out.error_len,
        );
        out.check();

        for (style, font_size, height) in STYLES {
            let mut text_style = TextStyle {
                font_family: family.as_ptr() as *const c_char,
                font_family_len: family.len(),
                font_size,
                height,
                letter_spacing: 0.0,
                word_spacing: 0.0,
                underline: 0,
            };
            register_style(renderer, style, &mut text_style);
        }

        let mut book_bytes: *const u8 = ptr::null();
        let mut book_len = 0;
        serialize_usfm(
            usfm.as_ptr(),
            usfm.len(),
            &mut book_bytes,
            &mut book_len,
            &mut out.error,
            &mut out.error_len,
        );
        out.check();

        let book = archived_book(book_bytes, book_len, &mut out.error, &mut out.error_len);
        out.check();
        install_widths(renderer, unsafe { read_ref::<ArchivedBook>(book) }, &mut out);

        let dim = Box::into_raw(Box::new(Dimensions {
            width: 344.0,
            height: 702.0,
            header_height: 702.0 / 5.0,
            drop_cap_padding: 20.0,
            columns: 2,
            gutter: 16.0,
        }));
        let result = layout(renderer, book, dim, &mut out.error, &mut out.error_len);
        out.check();

        let mut pages: *const u8 = ptr::null();
        let mut pages_len = 0;
        let mut offsets: *const u8 = ptr::null();
        let mut offsets_len = 0;
        serialize_pages(
            result,
            &mut pages,
            &mut pages_len,
            &mut offsets,
            &mut offsets_len,
            &mut out.error,
            &mut out.error_len,
        );
        out.check();

        let owned = (
            renderer,
            unsafe { read_bytes(pages, pages_len) }.to_vec(),
            unsafe { read_bytes(offsets, offsets_len) }.to_vec(),
        );
        bytes_free(book_bytes as *mut u8, book_len);
        bytes_free(pages as *mut u8, pages_len);
        bytes_free(offsets as *mut u8, offsets_len);
        owned
    }


    /// Decodes a runs blob and measures it, exactly as the host does:
    /// concatenate a run's pieces to recover its text, measure that as one
    /// unit, and emit one width per piece in order.
    fn measure_blob(blob: &[u8], m: &mut dyn MeasurerTrait) -> Vec<f32> {
        let mut at = 0usize;
        let mut u32_at = |at: &mut usize| {
            let v = u32::from_le_bytes(blob[*at..*at + 4].try_into().unwrap());
            *at += 4;
            v
        };
        let runs = u32_at(&mut at) as usize;
        let mut widths = Vec::new();
        for _ in 0..runs {
            let style = Style::from_i32(u32_at(&mut at) as i32).unwrap();
            let pieces = u32_at(&mut at) as usize;
            let mut text = String::new();
            for _ in 0..pieces {
                let len = u32_at(&mut at) as usize;
                text.push_str(std::str::from_utf8(&blob[at..at + len]).unwrap());
                at += len;
            }
            let measured = m.measure(&text, style);
            assert_eq!(measured.len(), pieces, "piece count disagrees for {text:?}");
            widths.extend(measured.into_iter().map(|(_, width, _)| width));
        }
        assert_eq!(at, blob.len(), "trailing bytes in runs blob");
        widths
    }

    /// Synthetic widths for the registered styles.
    fn fixed_measurer() -> FixedMeasurer {
        FixedMeasurer::new(STYLES.iter().map(|(s, size, _)| (*s, *size)).collect())
    }

    /// Runs the full two-phase protocol over `handle`, leaving a width table
    /// installed. Nothing in this crate can shape text, so every test that
    /// lays anything out goes through here.
    fn install_widths(handle: *mut c_void, archived: &ArchivedBook, out: &mut Out) {
        let mut blob: *const u8 = ptr::null();
        let mut blob_len = 0;
        collect_runs(
            handle,
            &raw const *archived as *const c_void,
            Box::into_raw(Box::new(test_dimensions())),
            &mut blob,
            &mut blob_len,
            &mut out.error,
            &mut out.error_len,
        );
        out.check();
        let blob = unsafe { read_bytes(blob, blob_len) }.to_vec();
        let widths = measure_blob(&blob, &mut fixed_measurer());
        set_width_table(
            handle,
            blob.as_ptr(),
            blob.len(),
            widths.as_ptr(),
            widths.len(),
            &mut out.error,
            &mut out.error_len,
        );
        out.check();
    }

    fn read_u32(bytes: &[u8], at: usize) -> u32 {
        u32::from_le_bytes(bytes[at..at + 4].try_into().unwrap())
    }

    #[test]
    fn offset_table_covers_every_page_exactly_once() {
        let (_, pages, offsets) = render();

        assert_eq!(&offsets[..4], PAGE_INDEX_MAGIC);
        assert_eq!(read_u32(&offsets, 4), PAGE_INDEX_VERSION);

        let count = read_u32(&offsets, 8) as usize;
        assert!(count > 1, "test book should span several pages, got {count}");
        assert_eq!(offsets.len(), 12 + 4 * (count + 1));

        assert_eq!(read_u32(&offsets, 12), 0, "first page starts at 0");
        for page in 0..count {
            let start = read_u32(&offsets, 12 + 4 * page);
            let end = read_u32(&offsets, 12 + 4 * (page + 1));
            assert!(start < end, "page {page} is empty");
        }
        assert_eq!(
            read_u32(&offsets, 12 + 4 * count) as usize,
            pages.len(),
            "offsets should end at the end of the blob"
        );
    }

    /// Reading one page's segment on its own is the whole point of the format:
    /// no page may depend on the bytes of any other.
    #[test]
    fn each_page_reads_back_from_its_own_segment() {
        let (renderer, pages, offsets) = render();
        let count = read_u32(&offsets, 8) as usize;

        let mut total_fragments = 0;
        for page in 0..count {
            let start = read_u32(&offsets, 12 + 4 * page) as usize;
            let end = read_u32(&offsets, 12 + 4 * (page + 1)) as usize;
            let segment = pages[start..end].to_vec();

            let mut out = Out::new();
            let mut fragments: *const Text = ptr::null();
            let mut len = 0;
            page_from_bytes(
                renderer,
                segment.as_ptr(),
                segment.len(),
                &mut fragments,
                &mut len,
                &mut out.error,
                &mut out.error_len,
            );
            out.check();
            assert!(len > 0, "page {page} came back with no fragments");

            for i in 0..len {
                let text = unsafe { &*fragments.add(i) };
                let string = unsafe { read_str(text.0 as *const u8, text.1) };
                assert!(
                    text.2.height > 0.0,
                    "fragment {i} of page {page} has no height: {string:?}"
                );
            }
            total_fragments += len;
            page_free(fragments as *mut Text, len);
        }
        assert!(total_fragments > count, "expected real text on every page");
    }

    /// A stale or wrong offset table hands `page_from_bytes` a segment that is
    /// not a whole archive. That has to come back as an error, not a crash.
    #[test]
    fn a_truncated_segment_is_an_error_not_a_crash() {
        let (renderer, pages, offsets) = render();
        let end = read_u32(&offsets, 16) as usize;
        let truncated = pages[..end / 2].to_vec();

        let mut out = Out::new();
        let mut fragments: *const Text = ptr::null();
        let mut len = 0;
        page_from_bytes(
            renderer,
            truncated.as_ptr(),
            truncated.len(),
            &mut fragments,
            &mut len,
            &mut out.error,
            &mut out.error_len,
        );
        assert!(out.error_len > 0, "expected an error message");
        free_error(out.error, out.error_len);
    }

    /// FNV-1a. Enough to pin a byte-exact blob without adding a dependency.
    fn fnv1a(bytes: &[u8]) -> u64 {
        let mut h: u64 = 0xcbf2_9ce4_8422_2325;
        for b in bytes {
            h ^= *b as u64;
            h = h.wrapping_mul(0x0000_0100_0000_01b3);
        }
        h
    }

    /// The regression oracle for the measurement seam.
    ///
    /// Pins the exact bytes `layout` produces for the test book, given fixed
    /// widths. Any change to line breaking, column packing, pagination or the
    /// page format moves it.
    #[test]
    fn rendered_pages_match_the_recorded_baseline() {
        let (_, pages, offsets) = render();
        let actual = (pages.len(), fnv1a(&pages), offsets.len(), fnv1a(&offsets));
        println!("BASELINE = {actual:?}");
        assert_eq!(actual, BASELINE, "rendered output moved");
    }


    /// Renderer and serialized book, set up exactly as the app does.
    ///
    /// `SOLA_TEST_USFM` swaps in a real book. `test.usfm` has only a handful of
    /// footnotes, and the caller-alphabet superset is the one part of the
    /// two-phase protocol that a small book cannot exercise.
    fn renderer_and_book() -> (Renderer, Vec<u8>) {
        let manifest = env!("CARGO_MANIFEST_DIR");
        let path = std::env::var("SOLA_TEST_USFM")
            .unwrap_or_else(|_| format!("{manifest}/test.usfm"));
        let usfm = std::fs::read_to_string(&path).unwrap();
        let font =
            std::fs::read(format!("{manifest}/../assets/fonts/AveriaSerifLibre-Regular.ttf"))
                .unwrap();

        let mut out = Out::new();
        let handle = renderer();
        let family = "AveriaSerifLibre";
        register_font_family(
            handle,
            family.as_ptr() as *const c_char,
            family.len(),
            font.as_ptr() as *mut u8,
            font.len(),
            &mut out.error,
            &mut out.error_len,
        );
        out.check();

        for (style, font_size, height) in STYLES {
            let mut text_style = TextStyle {
                font_family: family.as_ptr() as *const c_char,
                font_family_len: family.len(),
                font_size,
                height,
                letter_spacing: 0.0,
                word_spacing: 0.0,
                underline: 0,
            };
            register_style(handle, style, &mut text_style);
        }

        let mut book_bytes: *const u8 = ptr::null();
        let mut book_len = 0;
        serialize_usfm(
            usfm.as_ptr(),
            usfm.len(),
            &mut book_bytes,
            &mut book_len,
            &mut out.error,
            &mut out.error_len,
        );
        out.check();

        let owned = (
            unsafe { read_ref::<Renderer>(handle) }.clone(),
            unsafe { read_bytes(book_bytes, book_len) }.to_vec(),
        );
        bytes_free(book_bytes as *mut u8, book_len);
        owned
    }

    fn test_dimensions() -> Dimensions {
        Dimensions {
            width: 344.0,
            height: 702.0,
            header_height: 702.0 / 5.0,
            drop_cap_padding: 20.0,
            columns: 2,
            gutter: 16.0,
        }
    }

    /// The go/no-go gate for the web port.
    ///
    /// Proves the two-phase protocol -- enumerate the runs without laying
    /// anything out, measure them, then lay out from the resulting table --
    /// reproduces a direct render byte for byte. If this holds, moving
    /// measurement into `dart:ui` changes *who* measures, not what gets laid
    /// out; the remaining risk is confined to the engines disagreeing, which
    /// is separately bounded at 0.010px.
    #[test]
    fn collect_then_measure_then_layout_is_byte_identical() {
        use crate::painter::{PainterMode, RecordingMeasurer, TableMeasurer};
        use std::collections::HashMap;

        let (renderer, book) = renderer_and_book();
        let archived = rkyv::access::<ArchivedBook, RkyvError>(&book).unwrap();

        let blob = |mut painter: Painter| {
            archived.paint(&mut painter);
            let misses = painter.measurer().misses().to_vec();
            let (pages, indices) = painter.layout();
            let result = LayoutResult {
                pages,
                indices,
                verses: Vec::new(),
            };
            (result.serialize_pages().unwrap(), misses)
        };

        // Direct: measured inline, the way layout used to work.
        let (direct, _) = blob(Painter::with_measurer(
            &renderer,
            test_dimensions(),
            Box::new(fixed_measurer()),
            PainterMode::Layout,
        ));

        // Phase 1 -- collect the runs, laying nothing out.
        let mut collector = Painter::with_measurer(
            &renderer,
            test_dimensions(),
            Box::new(RecordingMeasurer::default()),
            PainterMode::Collect,
        );
        archived.paint(&mut collector);
        let runs: Vec<(Style, String)> = collector.measurer().recorded().to_vec();
        assert!(!runs.is_empty(), "the collecting pass recorded nothing");
        // The pass has to be genuinely layout-free, or the superset argument
        // for footnote callers -- which rests on `finish_page` never running --
        // does not hold, and this test would be passing for the wrong reason.
        assert!(
            collector.layout().0.is_empty(),
            "the collecting pass paginated; it must not"
        );

        // Phase 2 -- measure them. On web this is `dart:ui` across a message.
        let mut engine = fixed_measurer();
        let table: HashMap<(Style, String), Vec<f32>> = runs
            .iter()
            .map(|(style, text)| {
                let widths = engine
                    .measure(text, *style)
                    .into_iter()
                    .map(|(_, width, _)| width)
                    .collect();
                ((*style, text.clone()), widths)
            })
            .collect();

        // Phase 3 -- lay out from the table alone.
        let (tabled, misses) = blob(Painter::with_measurer(
            &renderer,
            test_dimensions(),
            Box::new(TableMeasurer::new(table)),
            PainterMode::Layout,
        ));

        assert!(
            misses.is_empty(),
            "{} runs the collecting pass did not record, e.g. {:?}",
            misses.len(),
            &misses[..misses.len().min(5)]
        );
        assert_eq!(
            direct.0.len(),
            tabled.0.len(),
            "pages blob length differs: two-phase layout diverged"
        );
        assert_eq!(direct, tabled, "two-phase layout diverged from direct");
    }


    /// The fragments blob has to carry exactly what the `Text[]` array did.
    /// Everything downstream of this -- position, spacing, which style each run
    /// is painted in -- is decoded from these bytes.
    #[test]
    fn page_blob_matches_the_struct_array() {
        let (renderer, pages, offsets) = render();
        let count = read_u32(&offsets, 8) as usize;

        for page in 0..count {
            let start = read_u32(&offsets, 12 + 4 * page) as usize;
            let end = read_u32(&offsets, 12 + 4 * (page + 1)) as usize;
            let segment = pages[start..end].to_vec();

            // Old path: array of structs.
            let mut out = Out::new();
            let mut fragments: *const Text = ptr::null();
            let mut len = 0;
            page_from_bytes(
                renderer,
                segment.as_ptr(),
                segment.len(),
                &mut fragments,
                &mut len,
                &mut out.error,
                &mut out.error_len,
            );
            out.check();

            // New path: flat blob.
            let mut blob: *const u8 = ptr::null();
            let mut blob_len = 0;
            page_fragments(
                segment.as_ptr(),
                segment.len(),
                &mut blob,
                &mut blob_len,
                &mut out.error,
                &mut out.error_len,
            );
            out.check();
            let blob = unsafe { read_bytes(blob, blob_len) }.to_vec();

            let mut at = 0;
            let take_u32 = |at: &mut usize, b: &[u8]| {
                let v = u32::from_le_bytes(b[*at..*at + 4].try_into().unwrap());
                *at += 4;
                v
            };
            let take_f32 = |at: &mut usize, b: &[u8]| {
                let v = f32::from_le_bytes(b[*at..*at + 4].try_into().unwrap());
                *at += 4;
                v
            };

            assert_eq!(take_u32(&mut at, &blob) as usize, len, "fragment count");
            for i in 0..len {
                let expected = unsafe { &*fragments.add(i) };
                let style = take_u32(&mut at, &blob) as i32;
                let (top, left, width, height) = (
                    take_f32(&mut at, &blob),
                    take_f32(&mut at, &blob),
                    take_f32(&mut at, &blob),
                    take_f32(&mut at, &blob),
                );
                let word_spacing = take_f32(&mut at, &blob);
                let text_len = take_u32(&mut at, &blob) as usize;
                let text = std::str::from_utf8(&blob[at..at + text_len]).unwrap();
                at += text_len;

                assert_eq!(text, unsafe { read_str(expected.0 as *const u8, expected.1) });
                assert_eq!(top, expected.2.top);
                assert_eq!(left, expected.2.left);
                assert_eq!(width, expected.2.width);
                assert_eq!(height, expected.2.height);
                // The array carries the style already resolved and the delta
                // already folded in; the blob carries both separately.
                assert_eq!(
                    expected.3.word_spacing,
                    word_spacing,
                    "page {page} fragment {i}: base word spacing is 0 for every \
                     registered style, so the delta must survive unchanged"
                );
                assert!((0..=11).contains(&style), "style id out of range: {style}");
            }
            assert_eq!(at, blob.len(), "trailing bytes in blob");
            page_free(fragments as *mut Text, len);
        }
    }


    /// The same gate as `collect_then_measure_then_layout_is_byte_identical`,
    /// but through the C ABI the host actually calls -- so it also pins the
    /// wire format. Decodes the runs blob the way Dart will: concatenate a
    /// run's pieces to recover its text, measure that as one paragraph, and
    /// hand back one width per piece in order.
    #[test]
    fn two_phase_through_the_ffi_is_byte_identical() {
        let (renderer, book) = renderer_and_book();
        let handle = Box::into_raw(Box::new(renderer.clone())) as *mut c_void;
        let archived = rkyv::access::<ArchivedBook, RkyvError>(&book).unwrap();

        let dim = || Box::into_raw(Box::new(test_dimensions()));
        let mut out = Out::new();

        // Phase 1 -- collect.
        let mut blob: *const u8 = ptr::null();
        let mut blob_len = 0;
        collect_runs(
            handle,
            &raw const *archived as *const c_void,
            dim(),
            &mut blob,
            &mut blob_len,
            &mut out.error,
            &mut out.error_len,
        );
        out.check();
        let blob = unsafe { read_bytes(blob, blob_len) }.to_vec();

        // Phase 2 -- measure, exactly as the host will.
        assert!(blob.len() > 4, "collect_runs returned nothing");
        let widths = measure_blob(&blob, &mut fixed_measurer());

        // Phase 3 -- install and lay out.
        set_width_table(
            handle,
            blob.as_ptr(),
            blob.len(),
            widths.as_ptr(),
            widths.len(),
            &mut out.error,
            &mut out.error_len,
        );
        out.check();

        let tabled = layout(
            handle,
            &raw const *archived as *const c_void,
            dim(),
            &mut out.error,
            &mut out.error_len,
        );
        out.check();
        assert!(!tabled.is_null(), "layout returned null");
        let tabled = unsafe { read_ref::<LayoutResult>(tabled) }
            .serialize_pages()
            .unwrap();

        // Direct, for comparison: measured in-process rather than over the wire.
        let mut painter = Painter::with_measurer(
            &renderer,
            test_dimensions(),
            Box::new(fixed_measurer()),
            crate::painter::PainterMode::Layout,
        );
        archived.paint(&mut painter);
        let (pages, indices) = painter.layout();
        let direct = LayoutResult {
            pages,
            indices,
            verses: Vec::new(),
        }
        .serialize_pages()
        .unwrap();

        assert_eq!(direct.0.len(), tabled.0.len(), "pages blob length differs");
        assert_eq!(direct, tabled, "two-phase layout diverged across the FFI");
    }

    /// Widths that do not line up with the runs they answer must be refused.
    #[test]
    fn a_short_width_array_is_an_error_not_a_wrong_page() {
        let (renderer, book) = renderer_and_book();
        let handle = Box::into_raw(Box::new(renderer)) as *mut c_void;
        let archived = rkyv::access::<ArchivedBook, RkyvError>(&book).unwrap();

        let mut out = Out::new();
        let mut blob: *const u8 = ptr::null();
        let mut blob_len = 0;
        collect_runs(
            handle,
            &raw const *archived as *const c_void,
            Box::into_raw(Box::new(test_dimensions())),
            &mut blob,
            &mut blob_len,
            &mut out.error,
            &mut out.error_len,
        );
        out.check();
        let blob = unsafe { read_bytes(blob, blob_len) }.to_vec();

        let widths = [1.0f32, 2.0, 3.0];
        set_width_table(
            handle,
            blob.as_ptr(),
            blob.len(),
            widths.as_ptr(),
            widths.len(),
            &mut out.error,
            &mut out.error_len,
        );
        assert!(out.error_len > 0, "expected a width-count mismatch error");
        free_error(out.error, out.error_len);
    }

}
