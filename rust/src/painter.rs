#[allow(dead_code)]
pub mod layout;
mod paint;
pub mod measure;
mod renderer;

use std::{ffi::c_char, mem};

pub use layout::{Alignment, ArchivedIndex, ArchivedIndices, Index, Indices};
pub use paint::Paint;
pub use renderer::{Renderer, StyleSpec, TextStyle};
use rkyv::{Archive, Deserialize, Serialize, rancor::Error};
use usfm::{ArchivedBookIdentifier, BookIdentifier};

use layout::{
    Page, Section, TextFragment,
    artefact::Artefact,
    container::{BufferEntry, StackDirection},
    inline::{ItemKind, StreamItem},
    scaffold::Scaffold,
    state::LayoutState,
    template::{ContainerFill, Template},
};
use measure::Measurer;
pub use measure::{
    FixedMeasurer, Measurer as MeasurerTrait, RecordingMeasurer, TableMeasurer, decode_table,
    encode_runs,
};
use renderer::shape_segments;

// ---------------------------------------------------------------------------
// Style enum
// ---------------------------------------------------------------------------

#[derive(Archive, Serialize, Deserialize, Debug, Hash, PartialEq, Eq, Clone, Copy)]
#[repr(i32)]
pub enum Style {
    Verse = 0,
    Normal = 1,
    Header = 2,
    Chapter = 3,
    Word = 4,

    Caller = 9,
    Footnote = 10,
    CrossRef = 11,
}

impl Style {
    /// The inverse of `as i32`, for ids arriving over the wire.
    pub fn from_i32(value: i32) -> Option<Self> {
        Some(match value {
            0 => Self::Verse,
            1 => Self::Normal,
            2 => Self::Header,
            3 => Self::Chapter,
            4 => Self::Word,
            9 => Self::Caller,
            10 => Self::Footnote,
            11 => Self::CrossRef,
            _ => return None,
        })
    }
}

#[derive(Debug)]
#[repr(C)]
pub struct Text(pub *const c_char, pub usize, pub Rectangle, pub TextStyle);

#[derive(Archive, Serialize, Deserialize, Debug, Clone, Copy)]
#[repr(C)]
pub struct Rectangle {
    pub top: f32,
    pub left: f32,
    pub width: f32,
    pub height: f32,
}

#[derive(Debug, Clone)]
#[repr(C)]
pub struct Dimensions {
    pub width: f32,
    pub height: f32,
    pub header_height: f32,
    pub drop_cap_padding: f32,
    /// Number of equal-width body columns per page. `1` is the single-column
    /// layout: it reproduces the pre-column output exactly.
    pub columns: u32,
    /// Horizontal space between adjacent columns.
    pub gutter: f32,
}

// ---------------------------------------------------------------------------
// Location tracking
// ---------------------------------------------------------------------------

#[derive(Default)]
struct LocationState {
    book: Option<BookIdentifier>,
    header: Option<String>,
    chapter: Option<u16>,
}

// ---------------------------------------------------------------------------
// Container config for paint_paragraph
// ---------------------------------------------------------------------------

struct ContainerConfig {
    max_lines: usize,
    available_width: f32,
    direction: StackDirection,
    line_height: f32,
    alignment: Alignment,
    indent: (f32, f32),
}

// ---------------------------------------------------------------------------
// Painter
// ---------------------------------------------------------------------------

/// What a paint traversal is for.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PainterMode {
    /// Shape everything, lay out nothing. Used to enumerate the runs that need
    /// measuring, before any widths exist.
    Collect,
    /// The real thing: break lines, pack columns, paginate.
    Layout,
}

pub struct Painter {
    renderer: Renderer,
    /// Where advance widths come from. The only text-engine dependency left in
    /// the layout path; swapping it is what lets this run on wasm.
    measurer: Box<dyn Measurer>,
    mode: PainterMode,
    dim: Dimensions,

    // Buffer: cross-container flat stream
    buffer: Vec<BufferEntry>,
    active_section: Section,

    // Style stack (per-section would be complex; keep simple: one stack)
    style_stack: Vec<Style>,

    // Index registry
    index_registry: Vec<Index>,
    location: LocationState,

    // Scaffold + pages
    scaffold: Scaffold,
    pages: Vec<Page>,
    indices: layout::Indices,

    // Pending artefact for next template
    pending_artefacts: Vec<(Section, Artefact)>,

    // Layout state (resets on page break)
    state: LayoutState,
}

impl Painter {
    /// Lays out from the renderer's width table.
    ///
    /// Without one every run misses and `layout` refuses to return a page:
    /// nothing in this crate can shape text, so there is no fallback to give.
    pub fn new(renderer: &Renderer, dim: Dimensions) -> Self {
        let table = renderer.width_table().cloned().unwrap_or_default();
        Self::with_measurer(
            renderer,
            dim,
            Box::new(TableMeasurer::new(table)),
            PainterMode::Layout,
        )
    }

    /// A painter that only enumerates the runs needing measurement.
    pub fn collecting(renderer: &Renderer, dim: Dimensions) -> Self {
        Self::with_measurer(
            renderer,
            dim,
            Box::new(RecordingMeasurer::default()),
            PainterMode::Collect,
        )
    }

    /// A painter that shapes through `measurer` instead of measuring in-process.
    pub fn with_measurer(
        renderer: &Renderer,
        dim: Dimensions,
        measurer: Box<dyn Measurer>,
        mode: PainterMode,
    ) -> Self {
        let scaffold = Scaffold::new(
            dim.width,
            dim.height,
            dim.columns.max(1) as usize,
            dim.gutter,
        );
        Self {
            renderer: renderer.clone(),
            measurer,
            mode,
            dim,
            buffer: Vec::new(),
            active_section: Section::Body,
            style_stack: Vec::new(),
            index_registry: Vec::new(),
            location: LocationState::default(),
            scaffold,
            pages: Vec::new(),
            indices: layout::Indices::new(),
            pending_artefacts: Vec::new(),
            state: LayoutState::new(),
        }
    }

    /// The measurer, for its recorded runs or its misses.
    pub fn measurer(&self) -> &dyn Measurer {
        &*self.measurer
    }

    pub fn get_dimensions(&self) -> &Dimensions {
        &self.dim
    }

    /// Width of one body column. Every column is the same width, which is what
    /// lets a shaped, line-broken template sit in any of them unchanged.
    fn column_width(&self) -> f32 {
        let columns = self.dim.columns.max(1) as f32;
        (self.dim.width - (columns - 1.0) * self.dim.gutter) / columns
    }

    fn new_scaffold(&self) -> Scaffold {
        Scaffold::new(
            self.dim.width,
            self.dim.height,
            self.dim.columns.max(1) as usize,
            self.dim.gutter,
        )
    }

    /// Close the page under construction and start a fresh one.
    fn finish_page(&mut self) {
        let page =
            self.scaffold
                .finalize(&self.index_registry, self.pages.len(), &mut self.indices);
        self.pages.push(page);
        self.scaffold = self.new_scaffold();
        self.state.reset();
    }

    // --- Style management ---

    fn current_style(&self) -> Style {
        self.style_stack.last().copied().unwrap_or(Style::Normal)
    }

    pub fn push_properties(&mut self, style: Style, _section: Section) -> &mut Self {
        self.style_stack.push(style);
        self
    }

    pub fn pop_properties(&mut self) -> &mut Self {
        self.style_stack.pop();
        self
    }

    // --- Container management ---

    pub fn set_container(&mut self, section: Section) -> &mut Self {
        self.active_section = section;
        self
    }

    // --- Buffer filling ---

    pub fn add_text(&mut self, text: impl AsRef<str>) -> &mut Self {
        let text = text.as_ref();
        if text.is_empty() {
            return self;
        }
        let style = self.current_style();
        let section = self.active_section;
        self.buffer.push(BufferEntry::Segment {
            text: text.to_string(),
            style,
            section,
        });
        self
    }

    pub fn add_state_dependent(
        &mut self,
        f: Box<dyn Fn(&mut LayoutState) -> (String, Style)>,
    ) -> &mut Self {
        let section = self.active_section;
        self.buffer.push(BufferEntry::StateDep(f, section));
        self
    }

    pub fn begin_group(&mut self) -> &mut Self {
        self.buffer.push(BufferEntry::BeginGrouped);
        self
    }

    pub fn end_group(&mut self) -> &mut Self {
        self.buffer.push(BufferEntry::EndGrouped);
        self
    }

    pub fn begin_expanded(&mut self) -> &mut Self {
        self.buffer.push(BufferEntry::BeginExpanded);
        self
    }

    pub fn end_expanded(&mut self) -> &mut Self {
        self.buffer.push(BufferEntry::EndExpanded);
        self
    }

    pub fn add_index_marker(&mut self, index_id: usize) -> &mut Self {
        self.buffer.push(BufferEntry::IndexMarker(index_id));
        self
    }

    // --- Artefact ---

    pub fn add_artefact(&mut self, section: Section, artefact: Artefact) {
        self.pending_artefacts.push((section, artefact));
    }

    // --- Footnote convenience (group pattern) ---

    pub fn begin_footnote(&mut self) {
        self.begin_group();
        // Insert caller in body
        self.set_container(Section::Body);
        let section = self.active_section;
        self.buffer.push(BufferEntry::StateDep(
            Box::new(|state: &mut LayoutState| state.get_next_caller()),
            section,
        ));
        // Begin expanded for footer content
        self.begin_expanded();
        self.set_container(Section::Footer);
        // Insert caller in footer
        let section = self.active_section;
        self.buffer.push(BufferEntry::StateDep(
            Box::new(|state: &mut LayoutState| state.get_current_caller()),
            section,
        ));
    }

    pub fn end_footnote(&mut self) {
        self.end_expanded();
        self.set_container(Section::Body);
        self.end_group();
    }

    // --- Shape a single text+style for raw fragment creation ---

    pub fn raw(&mut self, text: &str, style: Style) -> TextFragment {
        let segments = vec![(text.to_string(), style)];
        let items = shape_segments(&mut *self.measurer, &segments, Section::Body);
        let width: f32 = items.iter().map(|i| i.width).sum();
        let line_height = self.renderer.line_height(&style);
        TextFragment::new(
            text.to_string(),
            Rectangle {
                top: 0.0,
                left: 0.0,
                width,
                height: line_height,
            },
            style,
            0.0,
        )
    }

    // --- Index methods ---

    pub fn index_book(&mut self, book: &ArchivedBookIdentifier) -> &mut Self {
        let book: BookIdentifier = rkyv::deserialize::<_, Error>(book).unwrap();
        self.location.book = Some(book);
        self
    }

    pub fn index_header(&mut self, header: &rkyv::string::ArchivedString) -> &mut Self {
        let header: String = rkyv::deserialize::<_, Error>(header).unwrap();
        self.location.header = Some(header.clone());
        let index = Index::new(self.location.book.clone().unwrap(), header, None, None);
        let id = self.index_registry.len();
        self.index_registry.push(index);
        self.add_index_marker(id);
        self
    }

    pub fn index_chapter(&mut self, chapter: u16) -> &mut Self {
        self.location.chapter = Some(chapter);
        let index = Index::new(
            self.location.book.clone().unwrap(),
            self.location.header.clone().unwrap(),
            self.location.chapter,
            None,
        );
        let id = self.index_registry.len();
        self.index_registry.push(index);
        self.add_index_marker(id);
        self
    }

    pub fn index_verse(&mut self, verse: u16) -> &mut Self {
        let index = Index::new(
            self.location.book.clone().unwrap(),
            self.location.header.clone().unwrap(),
            self.location.chapter,
            Some(verse),
        );
        let id = self.index_registry.len();
        self.index_registry.push(index);
        self.add_index_marker(id);
        self
    }

    // --- Paint paragraph variants ---

    pub fn paint_paragraph(&mut self) {
        self.do_paint_paragraph(Alignment::Justified, (20.0, 0.0));
    }

    pub fn paint_paragraph_with_indent(&mut self, first: f32, cont: f32) {
        self.do_paint_paragraph(Alignment::Left, (first, cont));
    }

    pub fn paint_heading(&mut self, text: impl AsRef<str>) {
        // Discard any text segments from buffer, keep index markers
        self.buffer
            .retain(|e| matches!(e, BufferEntry::IndexMarker(_)));

        // A heading is a band across the whole page, not a block inside one
        // column: it is centred on the full width and every column starts below
        // it. Columns only ever divide the running text.
        let padding = self.dim.header_height / 2.0;
        let mut centered = self.raw(text.as_ref(), Style::Header);
        if self.mode == PainterMode::Collect {
            self.buffer.clear();
            self.pending_artefacts.clear();
            return;
        }
        centered.rect.left = ((self.dim.width - centered.rect.width) / 2.0).max(0.0);
        centered.rect.top = padding;
        let span_height = centered.rect.height + self.dim.header_height;

        // The band only works at the top of a page, so close this one first if
        // it has already been started.
        if self
            .scaffold
            .push_span(vec![centered.clone()], span_height)
            .is_err()
        {
            self.finish_page();
            let _ = self.scaffold.push_span(vec![centered], span_height);
        }

        // Record the heading's index against the page it actually landed on.
        let buffer = mem::take(&mut self.buffer);
        for entry in &buffer {
            if let BufferEntry::IndexMarker(id) = entry {
                if *id < self.index_registry.len() {
                    self.indices
                        .insert(self.index_registry[*id].clone(), self.pages.len());
                }
            }
        }
        self.pending_artefacts.clear();
    }

    pub fn clean(&mut self) {
        self.buffer.clear();
        self.pending_artefacts.clear();
    }

    // --- The core: paint_paragraph ---

    fn do_paint_paragraph(&mut self, alignment: Alignment, indent: (f32, f32)) {
        let buffer = mem::take(&mut self.buffer);
        let artefacts = mem::take(&mut self.pending_artefacts);

        if self.mode == PainterMode::Collect {
            // Shape so the runs get recorded, then drop the result. Skipping
            // the scaffold means no page breaks, so `LayoutState` never resets
            // and caller letters run monotonically -- see `RecordingMeasurer`.
            let _ = self.resolve_and_shape(&buffer);
            return;
        }

        self.fill_paragraph(&buffer, &artefacts, alignment, indent, 0);
    }

    fn fill_paragraph(
        &mut self,
        buffer: &[BufferEntry],
        artefacts: &[(Section, Artefact)],
        alignment: Alignment,
        indent: (f32, f32),
        stream_offset: usize,
    ) {
        // 1. Resolve and shape: walk buffer entries, resolve state-deps, shape text
        let (stream, buf_map) = self.resolve_and_shape(buffer);

        if stream.is_empty() && artefacts.is_empty() {
            return;
        }

        // Handle artefact-only templates (e.g., headers with no text in stream)
        if stream.is_empty() {
            // Record any index markers directly
            for entry in buffer {
                if let BufferEntry::IndexMarker(id) = entry {
                    if *id < self.index_registry.len() {
                        self.indices
                            .insert(self.index_registry[*id].clone(), self.pages.len());
                    }
                }
            }

            let body_line_height = self.renderer.line_height(&Style::Normal);
            let column_width = self.column_width();
            let mut template = Template::new();
            template.ensure_container(
                Section::Body,
                ContainerFill::new(
                    1,
                    column_width,
                    StackDirection::TopDown,
                    body_line_height,
                    alignment,
                    indent,
                ),
            );
            for (section, artefact) in artefacts.iter() {
                template.add_artefact(*section, artefact.clone());
            }
            if let Some(fill) = template.containers.get_mut(&Section::Body) {
                fill.is_paragraph_end = true;
            }
            match self.scaffold.push(template) {
                Ok(()) => {}
                Err(rejected) => {
                    self.finish_page();
                    let _ = self.scaffold.push(rejected);
                }
            }
            return;
        }

        // 2. Build template and fill
        let body_line_height = self.renderer.line_height(&Style::Normal);
        let footer_line_height = self.renderer.line_height(&Style::Footnote);
        let column_width = self.column_width();

        let footer_config = ContainerConfig {
            max_lines: usize::MAX,
            available_width: self.dim.width,
            direction: StackDirection::BottomUp,
            line_height: footer_line_height,
            alignment: Alignment::Left,
            indent: (0.0, 0.0),
        };

        // 3. Walk stream, fill templates, push to scaffold
        let mut cursor = stream_offset;
        let mut template_idx = if stream_offset > 0 { 1 } else { 0 };
        while cursor < stream.len() {
            let mut template = Template::new();

            // Only the first template uses the first-line indent;
            // continuation templates use (indent.1, indent.1)
            let template_indent = if template_idx == 0 {
                indent
            } else {
                (indent.1, indent.1)
            };

            // Set up containers in the template
            template.ensure_container(
                Section::Body,
                ContainerFill::new(
                    1, // max_lines: one line per template for body
                    column_width,
                    StackDirection::TopDown,
                    body_line_height,
                    alignment,
                    template_indent,
                ),
            );

            // Add pending artefacts only to first template
            if template_idx == 0 {
                for (section, artefact) in artefacts.iter() {
                    template.add_artefact(*section, artefact.clone());
                }
            }

            // Fill the template using next_template algorithm
            let cursor_before = cursor;
            match self.next_template(&mut template, &stream, &mut cursor, &footer_config) {
                Ok(()) => {}
                Err(rollback_cursor) => {
                    cursor = rollback_cursor;
                }
            }

            if template.is_empty() {
                break;
            }

            // Mark the last template of this paragraph so justification works correctly
            let reached_end = cursor >= stream.len();
            if reached_end {
                if let Some(fill) = template.containers.get_mut(&Section::Body) {
                    fill.is_paragraph_end = true;
                }
            }

            // Push template to scaffold
            match self.scaffold.push(template) {
                Ok(()) => {}
                Err(_rejected) => {
                    // Page break: finalize current scaffold
                    self.finish_page();

                    // Find remaining buffer entries and recurse
                    let buf_start = buf_map[cursor_before];
                    let entry_first_stream =
                        buf_map.iter().position(|&b| b == buf_start).unwrap_or(0);
                    let items_to_skip = cursor_before - entry_first_stream;

                    // Recursive re-fill with remaining buffer + continuation indent
                    // Carry artefacts forward if the page break happened before they were placed
                    let carry_artefacts = if template_idx == 0 { artefacts } else { &[] };
                    self.fill_paragraph(
                        &buffer[buf_start..],
                        carry_artefacts,
                        alignment,
                        (indent.1, indent.1), // continuation indent
                        items_to_skip,
                    );
                    return;
                }
            }
            template_idx += 1;
        }
    }

    /// Walk the stream from `cursor`, filling `template`.
    /// Returns Ok(()) when template is full (one line in active container filled).
    /// Returns Err(rollback_cursor) if we need to back up.
    fn next_template(
        &self,
        template: &mut Template,
        stream: &[StreamItem],
        cursor: &mut usize,
        footer_config: &ContainerConfig,
    ) -> Result<(), usize> {
        let mut index = *cursor; // last break point
        let mut committed = 0usize; // items in template at last break point
        let mut in_group = false;
        let mut in_expanded = false;
        let mut active_section = Section::Body;

        while *cursor < stream.len() {
            let item = &stream[*cursor];

            match item {
                StreamItem::BeginGrouped => {
                    in_group = true;
                    *cursor += 1;
                }
                StreamItem::EndGrouped => {
                    in_group = false;
                    // Update break point at end of group
                    index = *cursor + 1;
                    committed = template.item_count(active_section);
                    *cursor += 1;
                }
                StreamItem::BeginExpanded => {
                    in_expanded = true;
                    *cursor += 1;
                }
                StreamItem::EndExpanded => {
                    in_expanded = false;
                    // Restore active section to Body after expanded ends
                    active_section = Section::Body;
                    *cursor += 1;
                }
                StreamItem::Inline(inline_item) => {
                    active_section = inline_item.section;

                    if in_expanded {
                        // Expanded items: ensure footer container exists, force push
                        let default_fill = ContainerFill::new(
                            footer_config.max_lines,
                            footer_config.available_width,
                            footer_config.direction,
                            footer_config.line_height,
                            footer_config.alignment,
                            footer_config.indent,
                        );
                        template.force_push(inline_item, &default_fill);
                        *cursor += 1;
                    } else {
                        // Normal fill
                        if matches!(inline_item.kind, ItemKind::Glue) && !in_group {
                            // Glue outside group: update break point
                            index = *cursor;
                            committed = template.item_count(active_section);
                        }

                        match template.push(inline_item) {
                            Ok(()) => {
                                *cursor += 1;
                            }
                            Err(()) => {
                                // Template full
                                if in_group {
                                    // Roll back to last break point
                                    template.truncate(active_section, committed);
                                    *cursor = index;
                                    return Err(index);
                                }
                                // Not in group: truncate to last break point
                                template.truncate(active_section, committed);
                                *cursor = index + 1; // skip the glue at break point
                                return Ok(());
                            }
                        }
                    }
                }
            }
        }

        // Reached end of stream
        Ok(())
    }

    /// Resolve buffer entries: evaluate state-deps, shape each entry independently.
    /// Returns (stream, buf_map) where buf_map[i] is the buffer entry index that
    /// produced stream[i].
    fn resolve_and_shape(&mut self, buffer: &[BufferEntry]) -> (Vec<StreamItem>, Vec<usize>) {
        let mut stream: Vec<StreamItem> = Vec::new();
        let mut buf_map: Vec<usize> = Vec::new();
        let mut pending_index_id: Option<usize> = None;

        // First pass: resolve all entries into (text, style, section) segments + markers
        struct ResolvedSegment {
            text: String,
            style: Style,
            section: Section,
            index_id: Option<usize>,
            buf_idx: usize,
        }
        enum ResolvedEntry {
            Segment(ResolvedSegment),
            BeginGrouped(usize),
            EndGrouped(usize),
            BeginExpanded(usize),
            EndExpanded(usize),
        }

        let mut resolved: Vec<ResolvedEntry> = Vec::new();

        for (buf_idx, entry) in buffer.iter().enumerate() {
            match entry {
                BufferEntry::Segment {
                    text,
                    style,
                    section,
                } => {
                    let idx = pending_index_id.take();
                    resolved.push(ResolvedEntry::Segment(ResolvedSegment {
                        text: text.clone(),
                        style: *style,
                        section: *section,
                        index_id: idx,
                        buf_idx,
                    }));
                }
                BufferEntry::StateDep(f, section) => {
                    let (text, style) = f(&mut self.state);
                    if !text.is_empty() {
                        let idx = pending_index_id.take();
                        resolved.push(ResolvedEntry::Segment(ResolvedSegment {
                            text,
                            style,
                            section: *section,
                            index_id: idx,
                            buf_idx,
                        }));
                    }
                }
                BufferEntry::BeginGrouped => {
                    resolved.push(ResolvedEntry::BeginGrouped(buf_idx));
                }
                BufferEntry::EndGrouped => {
                    resolved.push(ResolvedEntry::EndGrouped(buf_idx));
                }
                BufferEntry::BeginExpanded => {
                    resolved.push(ResolvedEntry::BeginExpanded(buf_idx));
                }
                BufferEntry::EndExpanded => {
                    resolved.push(ResolvedEntry::EndExpanded(buf_idx));
                }
                BufferEntry::IndexMarker(id) => {
                    pending_index_id = Some(*id);
                }
            }
        }

        // Second pass: shape each segment independently (no batching)
        let mut i = 0;
        while i < resolved.len() {
            match &resolved[i] {
                ResolvedEntry::BeginGrouped(bi) => {
                    buf_map.push(*bi);
                    stream.push(StreamItem::BeginGrouped);
                    i += 1;
                }
                ResolvedEntry::EndGrouped(bi) => {
                    buf_map.push(*bi);
                    stream.push(StreamItem::EndGrouped);
                    i += 1;
                }
                ResolvedEntry::BeginExpanded(bi) => {
                    buf_map.push(*bi);
                    stream.push(StreamItem::BeginExpanded);
                    i += 1;
                }
                ResolvedEntry::EndExpanded(bi) => {
                    buf_map.push(*bi);
                    stream.push(StreamItem::EndExpanded);
                    i += 1;
                }
                ResolvedEntry::Segment(seg) => {
                    let segments = vec![(seg.text.clone(), seg.style)];
                    let mut items = shape_segments(&mut *self.measurer, &segments, seg.section);
                    // Assign index_id to first item if present
                    if let Some(idx_id) = seg.index_id {
                        if let Some(first) = items.first_mut() {
                            first.index_id = Some(idx_id);
                        }
                    }
                    for item in items {
                        buf_map.push(seg.buf_idx);
                        stream.push(StreamItem::Inline(item));
                    }
                    i += 1;
                }
            }
        }

        (stream, buf_map)
    }

    // --- Final layout ---

    pub fn layout(&mut self) -> (Vec<Page>, Indices) {
        // Finalize last scaffold
        if !self.scaffold.is_empty() {
            // Every earlier page is balanced by construction; only this one can
            // be short.
            self.scaffold.balance();
            let page =
                self.scaffold
                    .finalize(&self.index_registry, self.pages.len(), &mut self.indices);
            self.pages.push(page);
        }

        (mem::take(&mut self.pages), mem::take(&mut self.indices))
    }
}

#[cfg(test)]
mod abi {
    use super::Dimensions;
    use std::mem::{align_of, offset_of, size_of};

    /// `Dimensions` crosses the FFI boundary by value, so its layout must match
    /// the `Dimensions` struct in `src/rust.h` that ffigen reads.
    #[test]
    fn dimensions_matches_c_header() {
        assert_eq!(size_of::<Dimensions>(), 24);
        assert_eq!(align_of::<Dimensions>(), 4);
        assert_eq!(offset_of!(Dimensions, width), 0);
        assert_eq!(offset_of!(Dimensions, height), 4);
        assert_eq!(offset_of!(Dimensions, header_height), 8);
        assert_eq!(offset_of!(Dimensions, drop_cap_padding), 12);
        assert_eq!(offset_of!(Dimensions, columns), 16);
        assert_eq!(offset_of!(Dimensions, gutter), 20);
    }
}
