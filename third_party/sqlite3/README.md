# SQLite runtime for the Dart backend

`sqlite3.dll` is the SQLite library (public domain) loaded by `package:sqlite3`
through `dart:ffi` on Windows. It is copied next to the application executable by
the Windows build (`windows/CMakeLists.txt`), so no Flutter plugin (and no
Developer Mode / symlink support) is required.

- Any SQLite 3 build with FTS5 enabled can replace this file.
- During development and tests the loader also looks in this directory.
- If no file is found, the loader falls back to the Windows built-in
  `winsqlite3.dll`.
