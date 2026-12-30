import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sola/core/models/page_index.dart';
import 'package:sola/data/repositories/bible_repository.dart';
import 'package:sola/domain/services/book_pages.dart';
import 'package:sola/domain/services/file_service.dart';
import 'package:sola/domain/services/render_isolate.dart';
import 'package:sola/domain/services/renderer_service.dart';
import 'package:sola/domain/rendering/page_render_config.dart';
import 'package:sola/domain/rendering/rendered_translation.dart';

const _canonicalBookOrder = [
  'GEN',
  'EXO',
  'LEV',
  'NUM',
  'DEU',
  'JOS',
  'JDG',
  'RUT',
  '1SA',
  '2SA',
  '1KI',
  '2KI',
  '1CH',
  '2CH',
  'EZR',
  'NEH',
  'EST',
  'JOB',
  'PSA',
  'PRO',
  'ECC',
  'SNG',
  'ISA',
  'JER',
  'LAM',
  'EZK',
  'DAN',
  'HOS',
  'JOL',
  'AMO',
  'OBA',
  'JON',
  'MIC',
  'NAM',
  'HAB',
  'ZEP',
  'HAG',
  'ZEC',
  'MAL',
  'MAT',
  'MRK',
  'LUK',
  'JHN',
  'ACT',
  'ROM',
  '1CO',
  '2CO',
  'GAL',
  'EPH',
  'PHP',
  'COL',
  '1TH',
  '2TH',
  '1TI',
  '2TI',
  'TIT',
  'PHM',
  'HEB',
  'JAS',
  '1PE',
  '2PE',
  '1JN',
  '2JN',
  '3JN',
  'JUD',
  'REV',
];

class RendererRepository {
  /// Version of the [_readManifest] payload; bump when its shape changes.
  static const _manifestVersion = 1;

  /// How many books stay open at once. The current book plus whatever was read
  /// just before it, so paging back to the previous book costs nothing; each
  /// one holds a file handle and its offset table.
  static const _maxOpenBooks = 2;

  final FileService _fileService;
  final RendererService _rendererService;
  final BibleRepository _bibleRepository;
  final List<_RenderJob> _renderQueue = [];
  final Map<String, _RenderJob> _renderJobs = {};
  final Map<String, Future<RenderedTranslation>> _renderingTranslations = {};
  bool _isDrainingRenderQueue = false;

  /// Open books, least recently used first.
  final LinkedHashMap<String, BookPages> _openBooks = LinkedHashMap();

  RendererRepository({
    required FileService fileService,
    required RendererService rendererService,
    required BibleRepository bibleRepository,
  }) : _fileService = fileService,
       _rendererService = rendererService,
       _bibleRepository = bibleRepository;

  String _bookDir(
    String translationId,
    String bookId,
    PageRenderConfig config,
  ) => 'rendered/$translationId/$bookId-${config.cacheKey}';

  String _manifestPath(String translationId, PageRenderConfig config) =>
      'rendered/$translationId/manifest-${config.cacheKey}.json';

  /// Lays a book out and writes it to disk, unless that has already been done.
  ///
  /// Presence of `page_offsets` is the marker: a directory left by an older
  /// build has no offset table, and its `pages` file is in a format this
  /// version cannot seek into, so it gets rendered again.
  Future<String> _renderBook(
    String translationId,
    String bookId,
    PageRenderConfig config, [
    Uint8List? bytes,
    bool priority = false,
  ]) async {
    final dir = _bookDir(translationId, bookId, config);
    if (await _fileService.fileExists('$dir/page_offsets')) {
      debugPrint('[RendererRepo] Disk cache hit: $dir');
      return dir;
    }

    final key = '$translationId/$bookId-${config.cacheKey}';
    final existing = _renderJobs[key];
    if (existing != null) {
      if (priority && !existing.started) {
        _renderQueue.remove(existing);
        _renderQueue.insert(0, existing);
      }
      return existing.completer.future;
    }

    final job = _RenderJob(
      key: key,
      translationId: translationId,
      bookId: bookId,
      config: config,
      bytes: bytes,
    );
    _renderJobs[key] = job;
    if (priority) {
      _renderQueue.insert(0, job);
    } else {
      _renderQueue.add(job);
    }
    _drainRenderQueue();
    return job.completer.future;
  }

  void _drainRenderQueue() {
    if (_isDrainingRenderQueue) return;
    _isDrainingRenderQueue = true;
    () async {
      while (_renderQueue.isNotEmpty) {
        final job = _renderQueue.removeAt(0);
        job.started = true;
        try {
          final dir = await _renderBookNow(
            job.translationId,
            job.bookId,
            job.config,
            job.bytes,
          );
          job.completer.complete(dir);
        } catch (e, stack) {
          job.completer.completeError(e, stack);
        } finally {
          _renderJobs.remove(job.key);
        }
      }
      _isDrainingRenderQueue = false;
      if (_renderQueue.isNotEmpty) _drainRenderQueue();
    }();
  }

  Future<String> _renderBookNow(
    String translationId,
    String bookId,
    PageRenderConfig config, [
    Uint8List? bytes,
  ]) async {
    final dir = _bookDir(translationId, bookId, config);
    if (await _fileService.fileExists('$dir/page_offsets')) {
      debugPrint('[RendererRepo] Disk cache hit: $dir');
      return dir;
    }

    debugPrint(
      '[RendererRepo] Rendering $bookId at '
      '${config.pageSize.width.toInt()}x${config.pageSize.height.toInt()} '
      'in ${config.columns} column(s)',
    );
    // Gather inputs on main isolate
    final bookBytes =
        bytes ??
        await _bibleRepository.getSerializedBook(
          translationId: translationId,
          bookId: bookId,
        );
    final fontData = await rootBundle.load(
      // TODO cache fonts
      config.style.fontAsset,
    );

    // Run heavy rendering on background isolate.
    final output = await _renderInIsolate(
      RenderInput(
        bookBytes: bookBytes,
        fontBytes: fontData.buffer.asUint8List(),
        config: config,
      ),
    );

    // Write serialized results to disk on main isolate. The offset table is
    // written last: it is what marks the directory as complete.
    await _fileService.writeBytes('$dir/pages', output.pages);
    await _fileService.writeBytes('$dir/indices', output.indices);
    await _fileService.writeBytes('$dir/verses', output.verses);
    await _fileService.writeBytes('$dir/verse_ranges', output.verseRanges);
    await _fileService.writeBytes('$dir/page_offsets', output.pageOffsets);
    debugPrint('[RendererRepo] Render complete of $bookId, saved to disk');

    return dir;
  }

  /// Opens one book's pages for reading a page at a time.
  ///
  /// Nothing but the offset table is read here: the pages themselves come off
  /// disk as the reader asks for them.
  Future<BookPages> openBook({
    required String translationId,
    required String bookId,
    required PageRenderConfig config,
  }) async {
    final key = '$translationId/$bookId-${config.cacheKey}';

    final open = _openBooks.remove(key);
    if (open != null && !open.isClosed) {
      debugPrint('[RendererRepo] Already open: $key');
      _openBooks[key] = open;
      return open;
    }

    final dir = await _renderBook(translationId, bookId, config, null, true);
    final book = await BookPages.open(
      pagesPath: _fileService.resolve('$dir/pages'),
      offsets: await _fileService.readBytes('$dir/page_offsets'),
      renderer: _rendererService,
    );
    _openBooks[key] = book;

    // Evict the least recently used book; the one just opened is last, so it
    // is never the one that goes.
    while (_openBooks.length > _maxOpenBooks) {
      final evicted = _openBooks.remove(_openBooks.keys.first)!;
      debugPrint('[RendererRepo] Closing least recently used book');
      await evicted.close();
    }
    return book;
  }

  /// Every book a translation has been serialized into, in canonical order.
  ///
  /// Translations differ in what they contain — plenty are New Testament only —
  /// so this is what a caller consults before assuming a book exists.
  Future<List<String>> availableBooks(String translationId) async {
    return _inCanonicalOrder(
      await _fileService.listDirectory('serialized/$translationId'),
    );
  }

  /// Renders every book of a translation that is not on disk yet, and returns
  /// what the reader needs to know about all of them, in canonical order.
  ///
  /// The per-book totals are cached in one manifest so a warm start reads a
  /// single small file instead of reopening every book's output.
  Future<RenderedTranslation> renderAll({
    required String translationId,
    required PageRenderConfig config,
    void Function(double progress)? onProgress,
  }) async {
    final key = '$translationId/${config.cacheKey}';
    final inflight = _renderingTranslations[key];
    if (inflight != null) return inflight;

    final future = _renderAllUncached(
      translationId: translationId,
      config: config,
      onProgress: onProgress,
    );
    _renderingTranslations[key] = future;
    try {
      return await future;
    } finally {
      if (identical(_renderingTranslations[key], future)) {
        _renderingTranslations.remove(key);
      }
    }
  }

  Future<RenderedTranslation> _renderAllUncached({
    required String translationId,
    required PageRenderConfig config,
    void Function(double progress)? onProgress,
  }) async {
    final bookIds = await availableBooks(translationId);
    onProgress?.call(0);
    if (bookIds.isEmpty) {
      return RenderedTranslation(
        translationId: translationId,
        config: config,
        books: const [],
      );
    }

    final cached = await _readManifest(translationId, config, bookIds);
    if (cached != null) {
      debugPrint('[RendererRepo] Manifest hit: ${cached.books.length} books');
      return cached;
    }

    // No manifest: enqueue the whole translation. The queue is serial, and a
    // direct navigation can move its book ahead of work that has not started.
    final dirs = {
      for (final bookId in bookIds)
        bookId: _renderBook(translationId, bookId, config),
    };

    final books = <RenderedBookInfo>[];
    for (final bookId in bookIds) {
      final dir = await dirs[bookId]!;
      try {
        books.add(await _readRenderedBookInfo(dir, bookId));
      } catch (e) {
        debugPrint('[RendererRepo] Re-rendering unreadable $bookId cache: $e');
        await _fileService.deleteDirectory(dir);
        books.add(
          await _readRenderedBookInfo(
            await _renderBook(translationId, bookId, config),
            bookId,
          ),
        );
      }
      onProgress?.call(books.length / bookIds.length);
    }

    // The serialized USFM is only an input to rendering; nothing reads it once
    // the pages are on disk.
    _bibleRepository.invalidateCache();

    final rendered = RenderedTranslation(
      translationId: translationId,
      config: config,
      books: books,
    );
    await _writeManifest(rendered);
    return rendered;
  }

  Future<RenderedBookInfo> _readRenderedBookInfo(
    String dir,
    String bookId,
  ) async {
    final offsets = await _fileService.readBytes('$dir/page_offsets');
    final pageCount = PageIndex.parse(offsets).pageCount;

    final indicesBytes = await _fileService.readBytes('$dir/indices');
    final title = _rendererService.getBookTitle(indicesBytes);

    final verseRanges = await _fileService.fileExists('$dir/verse_ranges')
        ? utf8
              .decode(await _fileService.readBytes('$dir/verse_ranges'))
              .split('\n')
        : List.filled(pageCount, '');

    return RenderedBookInfo(
      bookId: bookId,
      pageCount: pageCount,
      title: title,
      verseRanges: verseRanges,
      indicesBytes: indicesBytes,
    );
  }

  List<String> _inCanonicalOrder(List<String> bookIds) {
    final present = bookIds.toSet();
    return [
      for (final id in _canonicalBookOrder)
        if (present.contains(id)) id,
    ];
  }

  /// The cached per-book totals, or null when there is no usable manifest for
  /// exactly [bookIds] — in which case the caller rebuilds it.
  Future<RenderedTranslation?> _readManifest(
    String translationId,
    PageRenderConfig config,
    List<String> bookIds,
  ) async {
    final path = _manifestPath(translationId, config);
    if (!await _fileService.fileExists(path)) return null;
    try {
      final decoded = json.decode(await _fileService.readFile(path));
      if (decoded is! Map || decoded['version'] != _manifestVersion) {
        return null;
      }

      final books = decoded['books'];
      if (books is! List) return null;

      final result = <RenderedBookInfo>[];
      for (final book in books) {
        final bookId = book['id'] as String;
        final dir = _bookDir(translationId, bookId, config);
        final indicesBytes = await _fileService.readBytes('$dir/indices');
        _rendererService.getBookTitle(indicesBytes);
        result.add(
          RenderedBookInfo(
            bookId: bookId,
            pageCount: book['pageCount'] as int,
            title: book['title'] as String,
            verseRanges: (book['verseRanges'] as List).cast<String>(),
            indicesBytes: indicesBytes,
          ),
        );
      }
      // A manifest for a different set of books says nothing about this one.
      final resultIds = {for (final book in result) book.bookId};
      if (resultIds.length != bookIds.length ||
          !bookIds.every(resultIds.contains)) {
        return null;
      }
      return RenderedTranslation(
        translationId: translationId,
        config: config,
        books: result,
      );
    } catch (e) {
      debugPrint('[RendererRepo] Ignoring unreadable manifest: $e');
      return null;
    }
  }

  Future<void> _writeManifest(RenderedTranslation rendered) async {
    await _fileService.writeFile(
      _manifestPath(rendered.translationId, rendered.config),
      json.encode({
        'version': _manifestVersion,
        'books': [
          for (final book in rendered.books)
            {
              'id': book.bookId,
              'title': book.title,
              'pageCount': book.pageCount,
              'verseRanges': book.verseRanges,
            },
        ],
      }),
    );
    debugPrint(
      '[RendererRepo] Manifest written for ${rendered.books.length} books',
    );
  }

  Future<RenderOutput> _renderInIsolate(RenderInput input) async {
    final port = ReceivePort();
    final isolate = await Isolate.spawn(renderBookInBackground, [
      port.sendPort,
      input,
    ]);
    try {
      await for (final message in port) {
        if (message is List &&
            message.length == 2 &&
            message[0] == 'ok' &&
            message[1] is RenderOutput) {
          return message[1] as RenderOutput;
        }
        if (message is List && message.length == 3 && message[0] == 'error') {
          throw Exception('Rendering failed: ${message[1]}\n${message[2]}');
        }
        throw Exception('Rendering failed: $message');
      }
      throw Exception('Rendering failed: isolate closed');
    } finally {
      isolate.kill(priority: Isolate.immediate);
      port.close();
    }
  }

  Future<void> invalidateCache() async {
    debugPrint('[RendererRepo] Cache invalidated');
    final open = _openBooks.values.toList();
    _openBooks.clear();
    for (final book in open) {
      await book.close();
    }
  }
}

class _RenderJob {
  final String key;
  final String translationId;
  final String bookId;
  final PageRenderConfig config;
  final Uint8List? bytes;
  final Completer<String> completer = Completer<String>();
  bool started = false;

  _RenderJob({
    required this.key,
    required this.translationId,
    required this.bookId,
    required this.config,
    this.bytes,
  });
}
