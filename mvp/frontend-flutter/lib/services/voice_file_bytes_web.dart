/// Modulo: undefined
///
/// Le implementazioni specifiche della piattaforma restano isolate; i componenti condivisi
/// utilizzano queste interfacce senza conoscere i dettagli del dispositivo o del renderer.


import 'dart:typed_data';

import 'package:http/http.dart' as http;

Future<String> buildRecordingPath() async => '';

Future<Uint8List> readRecordingBytes(String path) async {
  final res = await http.get(Uri.parse(path));
  return res.bodyBytes;
}
