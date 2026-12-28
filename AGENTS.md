# Repository notes for coding agents

- Flutter and Dart are available through Docker, not necessarily on the host PATH.
- Use the existing `flutter-cargokit` container shown in `build.sh`.
- Examples:
  - `docker exec -i flutter-cargokit dart format <files>`
  - `docker exec -i flutter-cargokit flutter test`
  - `docker exec -i flutter-cargokit flutter analyze`
- `./build.sh run` starts the app; `./build.sh gen` regenerates Rust FFI bindings.
