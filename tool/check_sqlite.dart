// ignore_for_file: avoid_print

import 'dart:ffi';

import 'package:sqlite3/open.dart';
import 'package:sqlite3/sqlite3.dart';

void main(List<String> args) {
  final dll = args.isEmpty ? 'winsqlite3.dll' : args.first;
  open.overrideFor(OperatingSystem.windows, () => DynamicLibrary.open(dll));
  final db = sqlite3.openInMemory();
  print('$dll version: ${db.select('SELECT sqlite_version()').first.values.first}');
  try {
    db.execute('CREATE VIRTUAL TABLE t USING fts5(content)');
    db.execute("INSERT INTO t(content) VALUES ('hello world')");
    print('  fts5: OK (${db.select("SELECT * FROM t WHERE t MATCH 'hello'").length} rows)');
  } catch (error) {
    print('  fts5: FAILED ($error)');
  }
  db.dispose();
}
