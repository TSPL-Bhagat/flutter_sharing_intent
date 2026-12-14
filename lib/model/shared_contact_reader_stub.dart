/// Platforms without `dart:io` (web): a shared file has no readable path.
Future<String?> readVCardFile(String path) async => null;
