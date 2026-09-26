/// Dart bindings for the Sola renderer.
///
/// The types are platform-free; the implementation is chosen at compile time.
/// Nothing outside this package names `dart:ffi` or the generated bindings, so
/// the same call sites drive the native library and the wasm module.
export 'src/types.dart';
export 'src/native.dart' if (dart.library.js_interop) 'src/web.dart';
