import 'package:web/web.dart' as web;

/// The few things [Store] needs from a file, kept in the browser's own storage.
class File {
  File(this.path);

  final String path;

  String? get _text => web.window.localStorage.getItem(path);
  String get _when => '$path.at';

  Future<bool> exists() async => _text != null;
  Future<String> readAsString() async => _text!;
  Future<DateTime> lastModified() async => DateTime.parse(web.window.localStorage.getItem(_when) ?? '2000-01-01');

  Future<File> writeAsString(String text, {bool flush = false}) async {
    web.window.localStorage.setItem(path, text);
    web.window.localStorage.setItem(_when, DateTime.now().toIso8601String());
    return this;
  }

  Future<File> copy(String to) async => File(to).writeAsString(_text!);

  Future<File> rename(String to) async {
    final moved = await copy(to);
    web.window.localStorage.removeItem(path);
    web.window.localStorage.removeItem(_when);
    return moved;
  }
}
