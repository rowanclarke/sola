import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:sola/domain/services/file_service.dart';
import 'package:sola/domain/services/render_isolate.dart';

class BibleRepository {
  final FileService _fileService;
  final Map<String, Uint8List> _serializationCache = {};

  BibleRepository({required FileService fileService})
    : _fileService = fileService;

  Future<Uint8List> getSerializedBook({
    required String translationId,
    required String bookId,
  }) async {
    final key = '$translationId/$bookId';
    if (_serializationCache.containsKey(key)) {
      debugPrint('[BibleRepo] Serialization cache hit: $key');
      return _serializationCache[key]!;
    }
    debugPrint('[BibleRepo] Reading serialized book from disk: $key');
    final bytes = await _fileService.readBytes(
      _getSerializedBookPath(translationId, bookId),
    );
    _serializationCache[key] = bytes;
    return bytes;
  }

  Future<Map<String, Uint8List>> getSerializedBooks({
    required String translationId,
  }) async {
    final books = <String, Uint8List>{};
    for (final bookId in await _fileService.listDirectory(
      'serialized/$translationId',
    )) {
      books[bookId] = await getSerializedBook(
        translationId: translationId,
        bookId: bookId,
      );
    }
    return books;
  }

  Future<void> saveSerializedBook({
    required String translationId,
    required String bookId,
    required Uint8List data,
  }) async {
    final key = '$translationId/$bookId';
    _serializationCache[key] = data;
    await _fileService.writeBytes(
      _getSerializedBookPath(translationId, bookId),
      data,
    );
  }

  Future<bool> hasSerializedTranslation(String translationId) async {
    final usfmCount = (await _fileService.listDirectory('library/$translationId'))
        .where((f) => f.endsWith('.usfm'))
        .length;
    if (usfmCount == 0) return false;
    final serializedCount = (await _fileService.listDirectory(
      'serialized/$translationId',
    )).length;
    return serializedCount >= usfmCount;
  }

  Future<void> serializeTranslation(
    String translationId, {
    void Function(double progress)? onProgress,
    Completer<void>? cancelSignal,
  }) async {
    final files = await _fileService.listDirectory('library/$translationId');
    debugPrint('Files: $files');
    final usfmFiles = files.where((f) => f.endsWith('.usfm')).toList();

    debugPrint(
      '[BibleRepo] Serializing ${usfmFiles.length} USFM files for $translationId',
    );
    // Check if already serialized (all books cached or on disk)
    if (usfmFiles.isEmpty) return;

    for (var i = 0; i < usfmFiles.length; i++) {
      if (cancelSignal?.isCompleted == true) throw const SerializationCancelled();
      final file = usfmFiles[i];
      final content = await _fileService.readFile(
        'library/$translationId/$file',
      );
      final bookId = _bookIdFromUsfm(content);
      if (bookId != null && await _hasSerializedBook(translationId, bookId)) {
        debugPrint('[BibleRepo] Serialization cache hit: $translationId/$bookId');
        onProgress?.call((i + 1) / usfmFiles.length);
        continue;
      }
      final output = await _serializeBook(content, cancelSignal);
      await saveSerializedBook(
        translationId: translationId,
        bookId: output.id,
        data: output.bytes,
      );
      onProgress?.call((i + 1) / usfmFiles.length);
    }
    debugPrint(
      '[BibleRepo] Serialization complete: ${usfmFiles.length} books',
    );
  }

  Future<SerializeBookOutput> _serializeBook(
    String usfm,
    Completer<void>? cancelSignal,
  ) async {
    final port = ReceivePort();
    final isolate = await Isolate.spawn(serializeBookInBackground, [
      port.sendPort,
      usfm,
    ]);
    try {
      final message = await Future.any<Object?>([
        port.first,
        if (cancelSignal != null) cancelSignal.future.then((_) => null),
      ]);
      if (message == null) throw const SerializationCancelled();
      if (message is List &&
          message.length == 3 &&
          message[0] == 'ok' &&
          message[1] is String &&
          message[2] is Uint8List) {
        return SerializeBookOutput(
          id: message[1] as String,
          bytes: message[2] as Uint8List,
        );
      }
      if (message is List && message.length == 3 && message[0] == 'error') {
        throw Exception('Serialization failed: ${message[1]}\n${message[2]}');
      }
      throw Exception('Serialization failed: $message');
    } finally {
      isolate.kill(priority: Isolate.immediate);
      port.close();
    }
  }

  void invalidateCache() {
    debugPrint('[BibleRepo] Cache invalidated');
    _serializationCache.clear();
  }

  String _getSerializedBookPath(String translationId, String bookId) {
    return 'serialized/$translationId/$bookId';
  }

  Future<bool> _hasSerializedBook(String translationId, String bookId) async {
    final key = '$translationId/$bookId';
    return _serializationCache.containsKey(key) ||
        await _fileService.fileExists(_getSerializedBookPath(translationId, bookId));
  }

  String? _bookIdFromUsfm(String usfm) {
    assert(RegExp(r'^\\id\s+(\S+)', multiLine: true).firstMatch(r'\id GEN')?.group(1) == 'GEN');
    return RegExp(r'^\\id\s+(\S+)', multiLine: true).firstMatch(usfm)?.group(1);
  }
}

class SerializationCancelled implements Exception {
  const SerializationCancelled();
}
