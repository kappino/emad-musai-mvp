import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

Future<String> buildRecordingPath() async {
  final dir = await getTemporaryDirectory();
  return '${dir.path}/musai_stt_${DateTime.now().millisecondsSinceEpoch}.m4a';
}

Future<Uint8List> readRecordingBytes(String path) async {
  final f = File(path);
  final bytes = await f.readAsBytes();
  try {
    await f.delete();
  } catch (_) {}
  return bytes;
}
