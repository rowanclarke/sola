import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'file_service_io.dart'
    if (dart.library.js_interop) 'file_service_web.dart';

export 'file_service_io.dart'
    if (dart.library.js_interop) 'file_service_web.dart'
    show createFileService;

/// Random access to one book's `pages` blob.
///
/// [read] is synchronous because [BookPages.page] is: the reader materializes a
/// page inside `initState`, before its first build, and making that async would
/// mean a placeholder frame on every swipe.
abstract class PageBlob {
  Uint8List read(int offset, int length);
  Future<void> close();
}

/// A whole blob held in memory, sliced on demand.
///
/// What the web backend uses. Nothing there offers synchronous random access
/// off a worker thread, and a book's `pages` is only a couple of MB -- Genesis
/// measures 1.96 MB -- against at most two books open at once.
class MemoryPageBlob implements PageBlob {
  final Uint8List _bytes;
  MemoryPageBlob(this._bytes);

  @override
  Uint8List read(int offset, int length) =>
      Uint8List.sublistView(_bytes, offset, offset + length);

  @override
  Future<void> close() async {}
}

/// The app's storage, over whatever the platform actually provides.
///
/// Paths are relative and `/`-separated throughout; each backend maps them onto
/// its own namespace. Only the primitives differ, so everything built on top of
/// them -- downloads, archive extraction, text encoding -- is written once here.
abstract class FileService {
  // --- Primitives, per platform ---

  /// An absolute native path, for the few consumers that need one.
  ///
  /// Web has no such thing and throws. Only the semantic search tier still
  /// depends on this, and that tier does not run on web.
  String resolve(String path);

  Future<Uint8List> readBytes(String path);
  Future<void> writeBytes(String path, Uint8List data);
  Future<bool> fileExists(String path);
  Future<List<String>> listDirectory(String path);
  Future<void> deleteFile(String path);
  Future<void> deleteDirectory(String path);

  /// Opens a blob for random access, for `BookPages`.
  Future<PageBlob> openBlob(String path);

  // --- Shared ---

  Future<String> readFile(String path) async => utf8.decode(await readBytes(path));

  Future<void> writeFile(String path, String data) =>
      writeBytes(path, Uint8List.fromList(utf8.encode(data)));

  Future<dynamic> deserializeAsset(String assetPath) async =>
      json.decode(await rootBundle.loadString(assetPath));

  /// Marker written once an archive is fully extracted.
  ///
  /// The old check was "does the directory exist", which treats an interrupted
  /// download as finished. A directory that has content but no marker is one of
  /// those older extractions, and is left alone rather than re-downloaded.
  static const _extractedMarker = '.extracted';

  Future<void> extractRemote(
    String url,
    String path, {
    CancelToken? cancelToken,
    void Function(double progress)? onProgress,
  }) async {
    if (await fileExists('$path/$_extractedMarker') ||
        (await listDirectory(path)).isNotEmpty) {
      debugPrint('[FileService] Already extracted: $path');
      return;
    }

    debugPrint('[FileService] Downloading $url ...');
    final response = await Dio().get<List<int>>(
      url,
      options: Options(responseType: ResponseType.bytes),
      cancelToken: cancelToken,
      onReceiveProgress: (received, total) {
        if (total > 0 && onProgress != null) onProgress(received / total);
      },
    );

    final bytes = response.data!;
    debugPrint('[FileService] Downloaded ${bytes.length} bytes, extracting...');
    final archive = ZipDecoder().decodeBytes(bytes);
    for (final file in archive) {
      if (!file.isFile) continue;
      await writeBytes(
        '$path/${file.name}',
        Uint8List.fromList(file.content as List<int>),
      );
    }
    await writeBytes('$path/$_extractedMarker', Uint8List(0));
    debugPrint('[FileService] Extracted ${archive.length} entries to $path');
  }
}
