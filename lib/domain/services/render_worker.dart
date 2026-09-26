import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:rust/rust.dart' as rust;

import 'render_isolate.dart';
import 'renderer_service.dart' show registerDefaultStyles;
import 'text_measurer.dart';

/// Lays books out off the UI thread, measuring text on it.
///
/// Those two requirements pull in opposite directions: layout is seconds of
/// work that must not block a frame, and `dart:ui` measurement throws anywhere
/// but the root isolate. So a render is a round trip -- the worker enumerates
/// the runs it needs, the root isolate measures the ones it has not seen
/// before, and the worker lays out from the resulting table.
///
/// The worker is long-lived rather than one `compute` per book. `renderAll`
/// walks up to 66 books, and a fresh isolate for each would pay spawn cost 66
/// times; more importantly the measurement cache lives here, and roughly half
/// of each book's runs were already measured for an earlier one.
class RenderWorker {
  /// Null on web, where the work happens on the calling thread.
  final SendPort? _commands;
  final Isolate? _isolate;
  final TextMeasurer _measurer;

  /// Only used by the inline path; the isolate keeps its own.
  rust.RendererHandle? _renderer;
  var _nextId = 0;

  RenderWorker._(this._commands, this._isolate, this._measurer);

  int get cachedRuns => _measurer.cachedRuns;

  static Future<RenderWorker> spawn({TextMeasurer? measurer}) async {
    await rust.ensureInitialized();
    if (kIsWeb) {
      debugPrint('[RenderWorker] Ready (inline: web has no isolates)');
      return RenderWorker._(null, null, measurer ?? TextMeasurer());
    }

    final handshake = ReceivePort();
    final isolate = await Isolate.spawn(_entryPoint, handshake.sendPort);
    final commands = await handshake.first as SendPort;
    handshake.close();
    debugPrint('[RenderWorker] Ready');
    return RenderWorker._(commands, isolate, measurer ?? TextMeasurer());
  }

  Future<RenderOutput> render(RenderInput input) {
    // No isolates in a browser, so the render runs here. It is the same three
    // phases either way -- only where the measurement callback lands differs.
    if (_commands == null) {
      _renderer ??= _newRenderer();
      return _render(_renderer!, input, (runs) async =>
          _measurer.measure(rust.decodeRunsBlob(runs)));
    }

    final done = Completer<RenderOutput>();
    final replies = ReceivePort();

    replies.listen((message) {
      switch (message) {
        // The worker cannot measure; only the root isolate can.
        case _MeasureRequest(:final runs, :final reply):
          try {
            reply.send(_measurer.measure(rust.decodeRunsBlob(runs)));
          } catch (error, stack) {
            replies.close();
            if (!done.isCompleted) done.completeError(error, stack);
          }
        case _RenderDone(:final output):
          replies.close();
          done.complete(output);
        case _RenderFailed(:final error, :final stack):
          replies.close();
          done.completeError(StateError(error), StackTrace.fromString(stack));
      }
    });

    _commands.send(_RenderRequest(_nextId++, input, replies.sendPort));
    return done.future;
  }

  void dispose() {
    _commands?.send(const _Shutdown());
    _isolate?.kill(priority: Isolate.beforeNextEvent);
    debugPrint('[RenderWorker] Disposed');
  }
}

// ---------------------------------------------------------------------------
// Protocol
// ---------------------------------------------------------------------------

class _RenderRequest {
  final int id;
  final RenderInput input;
  final SendPort reply;
  const _RenderRequest(this.id, this.input, this.reply);
}

class _MeasureRequest {
  final Uint8List runs;
  final SendPort reply;
  const _MeasureRequest(this.runs, this.reply);
}

class _RenderDone {
  final RenderOutput output;
  const _RenderDone(this.output);
}

class _RenderFailed {
  final String error;
  final String stack;
  const _RenderFailed(this.error, this.stack);
}

class _Shutdown {
  const _Shutdown();
}

// ---------------------------------------------------------------------------
// Worker
// ---------------------------------------------------------------------------

void _entryPoint(SendPort handshake) {
  final commands = ReceivePort();
  handshake.send(commands.sendPort);

  // Held across requests so the style table is registered once.
  rust.RendererHandle? renderer;

  commands.listen((message) async {
    switch (message) {
      case _RenderRequest(:final input, :final reply):
        try {
          renderer ??= _newRenderer();
          reply.send(_RenderDone(await _render(renderer!, input, (runs) async {
            final widths = ReceivePort();
            reply.send(_MeasureRequest(runs, widths.sendPort));
            final measured = await widths.first as Float32List;
            widths.close();
            return measured;
          })));
        } catch (error, stack) {
          reply.send(_RenderFailed(error.toString(), stack.toString()));
        }
      case _Shutdown():
        commands.close();
    }
  });
}

rust.RendererHandle _newRenderer() {
  // No font: the renderer does not shape text. Measurement happens on the root
  // isolate with the font Flutter has already loaded in order to paint.
  final renderer = rust.getRenderer();
  registerDefaultStyles(renderer);
  return renderer;
}

typedef _Measure = Future<Float32List> Function(Uint8List runs);

Future<RenderOutput> _render(
  rust.RendererHandle renderer,
  RenderInput input,
  _Measure measure,
) async {
  final dim = rust.Dimensions(
    input.width,
    input.height,
    headerHeight: input.height / 5,
    dropCapPadding: 20,
    columns: input.columns,
    gutter: input.gutter,
  );
  final book = rust.getArchivedBook(input.bookBytes);

  // Phase 1 -- what needs measuring. Lays nothing out, so this is independent
  // of the page size and cheap relative to the real layout.
  final runs = rust.collectRuns(renderer, book, dim);

  // Phase 2 -- measured wherever `dart:ui` is reachable, which is the root
  // isolate on native and the only thread there is on web.
  final measured = await measure(runs);

  // Phase 3 -- lay out from the table. `layout` errors rather than returning a
  // page if any run went unmeasured.
  rust.setWidthTable(renderer, runs, measured);
  final painter = rust.layout(renderer, book, dim);
  final pages = rust.serializePages(painter);

  return RenderOutput(
    pages: pages.pages,
    pageOffsets: pages.offsets,
    indices: rust.serializeIndices(painter),
    verses: rust.serializeVerses(painter),
    verseRanges: rust.serializeVerseRanges(painter),
  );
}
