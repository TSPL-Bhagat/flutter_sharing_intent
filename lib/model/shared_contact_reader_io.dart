import 'dart:convert';
import 'dart:io';

// A contact card is a few KB; anything larger is not a vCard we should load.
const _maxBytes = 5 * 1024 * 1024;

Future<String?> readVCardFile(String path) async {
  try {
    final file = File(path);
    if (await file.length() > _maxBytes) return null;
    // vCards are UTF-8 in practice; tolerate bad bytes instead of failing.
    return utf8.decode(await file.readAsBytes(), allowMalformed: true);
  } on FileSystemException {
    return null;
  }
}
