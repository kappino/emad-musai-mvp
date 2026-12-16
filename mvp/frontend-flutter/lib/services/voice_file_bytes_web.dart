/// Implementazione per browser della lettura dei file audio, compatibile con le API disponibili sul Web.


import 'dart:typed_data';

import 'package:http/http.dart' as http;

Future<String> buildRecordingPath() async => '';

Future<Uint8List> readRecordingBytes(String path) async {
  final res = await http.get(Uri.parse(path));
  return res.bodyBytes;
}
