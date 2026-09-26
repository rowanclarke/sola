import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import 'file_service.dart';

Future<FileService> createFileService() async {
  final storage = web.window.navigator.storage;

  // Rendered output for a whole Bible runs to ~100 MB. Without this the
  // browser is free to evict it under storage pressure, and the reader would
  // silently have to re-render every book.
  final persisted = await storage.persist().toDart;
  debugPrint('[FileService] OPFS persistent storage granted: ${persisted.toDart}');

  return OpfsFileService(await storage.getDirectory().toDart);
}

/// Storage on the Origin Private File System.
///
/// OPFS has real directory semantics, so the app's paths
/// (`rendered/<tid>/GEN-344-702-2/pages`) map onto handles one segment at a
/// time with no key mangling. Its API is asynchronous throughout, which the
/// [FileService] contract already is.
class OpfsFileService extends FileService {
  final web.FileSystemDirectoryHandle _root;

  OpfsFileService(this._root);

  @override
  String resolve(String path) => throw UnsupportedError(
    'resolve() has no meaning on web: there is no native path to hand out',
  );

  /// Walks to the directory holding [path], optionally creating it.
  ///
  /// Returns null when a segment is missing and [create] is false, which is how
  /// the "does not exist" cases stay cheap instead of throwing.
  Future<web.FileSystemDirectoryHandle?> _dirOf(
    List<String> segments, {
    required bool create,
  }) async {
    var dir = _root;
    for (final segment in segments) {
      try {
        dir = await dir
            .getDirectoryHandle(
              segment,
              web.FileSystemGetDirectoryOptions(create: create),
            )
            .toDart;
      } catch (_) {
        return null;
      }
    }
    return dir;
  }

  Future<web.FileSystemFileHandle?> _fileOf(
    String path, {
    required bool create,
  }) async {
    final segments = path.split('/').where((s) => s.isNotEmpty).toList();
    if (segments.isEmpty) return null;
    final name = segments.removeLast();
    final dir = await _dirOf(segments, create: create);
    if (dir == null) return null;
    try {
      return await dir
          .getFileHandle(name, web.FileSystemGetFileOptions(create: create))
          .toDart;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Uint8List> readBytes(String path) async {
    final handle = await _fileOf(path, create: false);
    if (handle == null) throw StateError('File not found: $path');
    final file = await handle.getFile().toDart;
    final buffer = await file.arrayBuffer().toDart;
    return buffer.toDart.asUint8List();
  }

  @override
  Future<void> writeBytes(String path, Uint8List data) async {
    final handle = await _fileOf(path, create: true);
    if (handle == null) throw StateError('Could not create: $path');
    final stream = await handle.createWritable().toDart;
    await stream.write(data.toJS).toDart;
    await stream.close().toDart;
  }

  @override
  Future<bool> fileExists(String path) async =>
      await _fileOf(path, create: false) != null;

  @override
  Future<List<String>> listDirectory(String path) async {
    final dir = await _dirOf(
      path.split('/').where((s) => s.isNotEmpty).toList(),
      create: false,
    );
    if (dir == null) return [];

    // `keys()` is an async iterator, which package:web does not surface as a
    // typed member, so it is driven by hand.
    final iterator = (dir as JSObject).callMethod<JSObject>('keys'.toJS);
    final names = <String>[];
    while (true) {
      final step = await iterator
          .callMethod<JSPromise<JSObject>>('next'.toJS)
          .toDart;
      if (step.getProperty<JSBoolean>('done'.toJS).toDart) break;
      names.add(step.getProperty<JSString>('value'.toJS).toDart);
    }
    return names;
  }

  @override
  Future<void> deleteFile(String path) async {
    final segments = path.split('/').where((s) => s.isNotEmpty).toList();
    if (segments.isEmpty) return;
    final name = segments.removeLast();
    final dir = await _dirOf(segments, create: false);
    if (dir == null) return;
    await dir.removeEntry(name).toDart;
  }

  @override
  Future<void> deleteDirectory(String path) async {
    final segments = path.split('/').where((s) => s.isNotEmpty).toList();
    if (segments.isEmpty) return;
    final name = segments.removeLast();
    final parent = await _dirOf(segments, create: false);
    if (parent == null) return;
    try {
      await parent
          .removeEntry(name, web.FileSystemRemoveOptions(recursive: true))
          .toDart;
    } catch (_) {
      // Already gone.
    }
  }

  @override
  Future<PageBlob> openBlob(String path) async =>
      MemoryPageBlob(await readBytes(path));
}
