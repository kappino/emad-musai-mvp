/// Modulo: undefined
///
/// Le implementazioni specifiche della piattaforma restano isolate; i componenti condivisi
/// utilizzano queste interfacce senza conoscere i dettagli del dispositivo o del renderer.


import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:record/record.dart';

import '../config/app_config.dart';
import 'voice_file_bytes_io.dart'
    if (dart.library.js_interop) 'voice_file_bytes_web.dart'
    as audio_io;

/// Servizio di dettatura vocale ad alta precisione:
/// registra l'audio con `record` (non si interrompe mai mentre parli) e lo
/// trascrive lato server con Groq Whisper (`whisper-large-v3-turbo`, `POST /api/stt`).
class VoiceInputService {
  final AudioRecorder _recorder = AudioRecorder();
  bool _recording = false;
  bool _transcribing = false;

  bool get isListening => _recording;
  bool get isBusy => _transcribing;

  Future<String?> toggle({
    String language = 'it',
    required void Function(String recognizedText, bool isFinal) onText,
    required void Function(bool listening) onListeningChanged,
    void Function(String errorMessage)? onError,
  }) async {
    if (_transcribing) return null;

    // 2° tap: ferma registrazione e invia l'audio a /api/stt (Groq Whisper)
    if (_recording) {
      _recording = false;
      _transcribing = true;
      onListeningChanged(false);
      try {
        final path = await _recorder.stop();
        if (path == null || path.isEmpty) {
          _transcribing = false;
          return 'Nessun audio registrato.';
        }
        final bytes = await audio_io.readRecordingBytes(path);
        if (bytes.length < 400) {
          _transcribing = false;
          return 'Registrazione troppo breve, riprova parlando più vicino al microfono.';
        }

        final base = AppConfig.apiBaseUrl.replaceAll(RegExp(r'/+$'), '');
        final uri = base.isEmpty
            ? Uri.parse('/api/stt')
            : Uri.parse('$base/api/stt');
        final req = http.MultipartRequest('POST', uri)
          ..fields['language'] = language
          ..files.add(
            http.MultipartFile.fromBytes(
              'file',
              bytes,
              filename: kIsWeb ? 'voice.webm' : 'voice.m4a',
            ),
          );
        final streamed = await req.send().timeout(const Duration(seconds: 20));
        final resp = await http.Response.fromStream(streamed);
        _transcribing = false;

        if (resp.statusCode != 200) {
          final err = 'Errore trascrizione vocale (HTTP ${resp.statusCode}).';
          onError?.call(err);
          return err;
        }
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final text = (data['text'] as String? ?? '').trim();
        if (text.isEmpty) {
          return 'Non ho sentito parole chiare, riprova.';
        }
        onText(text, true);
        return null;
      } catch (_) {
        _transcribing = false;
        const err = 'Impossibile trascrivere l\'audio. Controlla la connessione.';
        onError?.call(err);
        return err;
      }
    }

    // 1° tap: avvia registrazione (resta attiva finché l'utente non tocca Stop)
    try {
      final hasPerm = await _recorder.hasPermission();
      if (!hasPerm) {
        return 'Permesso microfono negato. Abilitalo nelle impostazioni del browser o dell\'app.';
      }
      final path = await audio_io.buildRecordingPath();
      final config = kIsWeb
          ? const RecordConfig(
              encoder: AudioEncoder.opus,
              bitRate: 48000,
              sampleRate: 16000,
              numChannels: 1,
            )
          : const RecordConfig(
              encoder: AudioEncoder.aacLc,
              bitRate: 64000,
              sampleRate: 16000,
              numChannels: 1,
            );
      await _recorder.start(config, path: path);
      _recording = true;
      onListeningChanged(true);
      return null;
    } catch (_) {
      _recording = false;
      onListeningChanged(false);
      return 'Microfono non disponibile su questo dispositivo/browser.';
    }
  }

  Future<void> stop() async {
    _recording = false;
    try {
      await _recorder.stop();
    } catch (_) {}
  }

  void dispose() {
    _recorder.dispose();
  }
}

/// Icona microfono / stop vettoriale (CustomPaint): non dipende da MaterialIcons.otf né dalla cache font PWA.
class MicGlyphIcon extends StatelessWidget {
  final bool listening;
  final Color color;
  final double size;

  const MicGlyphIcon({
    super.key,
    required this.listening,
    required this.color,
    this.size = 19,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _MicGlyphPainter(listening: listening, color: color),
    );
  }
}

class _MicGlyphPainter extends CustomPainter {
  final bool listening;
  final Color color;

  const _MicGlyphPainter({required this.listening, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (listening) {
      final fill = Paint()..color = color;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(w / 2, h / 2),
            width: w * 0.48,
            height: h * 0.48,
          ),
          Radius.circular(w * 0.12),
        ),
        fill,
      );
      return;
    }

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.105
      ..strokeCap = StrokeCap.round;
    final fill = Paint()..color = color;

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.34, h * 0.10, w * 0.32, h * 0.46),
        Radius.circular(w * 0.16),
      ),
      fill,
    );
    canvas.drawArc(
      Rect.fromLTWH(w * 0.20, h * 0.28, w * 0.60, h * 0.42),
      0.15,
      2.84,
      false,
      stroke,
    );
    canvas.drawLine(
      Offset(w * 0.50, h * 0.70),
      Offset(w * 0.50, h * 0.88),
      stroke,
    );
    canvas.drawLine(
      Offset(w * 0.33, h * 0.88),
      Offset(w * 0.67, h * 0.88),
      stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _MicGlyphPainter oldDelegate) =>
      oldDelegate.listening != listening || oldDelegate.color != color;
}
