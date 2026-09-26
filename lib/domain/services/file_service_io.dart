import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'file_service.dart';

Future<FileService> createFileService() async =>
    IoFileService(await getApplicationSupportDirectory());

/// Storage on a real filesystem.
class IoFileService extends FileService {
  final Directory _baseDir;

  IoFileService(this._baseDir);

  @override
  String resolve(String path) => p.join(_baseDir.path, path);

  @override
  Future<Uint8List> readBytes(String path) => File(resolve(path)).readAsBytes();

  @override
  Future<void> writeBytes(String path, Uint8List data) async {
    final file = File(resolve(path));
    await file.parent.create(recursive: true);
    await file.writeAsBytes(data);
  }

  @override
  Future<bool> fileExists(String path) => File(resolve(path)).exists();

  @override
  Future<List<String>> listDirectory(String path) async {
    final dir = Directory(resolve(path));
    if (!await dir.exists()) return [];
    return dir.list().map((e) => p.basename(e.path)).toList();
  }

  @override
  Future<void> deleteFile(String path) => File(resolve(path)).delete();

  @override
  Future<void> deleteDirectory(String path) async {
    final dir = Directory(resolve(path));
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  @override
  Future<PageBlob> openBlob(String path) async {
    final file = await File(resolve(path)).open();
    debugPrint('[FileService] Opened blob $path');
    return _FilePageBlob(file);
  }
}

/// Seeks into the open file rather than holding it in memory.
class _FilePageBlob implements PageBlob {
  final RandomAccessFile _file;
  _FilePageBlob(this._file);

  @override
  Uint8List read(int offset, int length) {
    _file.setPositionSync(offset);
    return _file.readSync(length);
  }

  @override
  Future<void> close() => _file.close();
}
