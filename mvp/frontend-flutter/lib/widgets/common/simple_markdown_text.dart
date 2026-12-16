/// Modulo: undefined
///
/// I widget descrivono e presentano lo stato ricevuto; le modifiche vengono comunicate
/// al componente proprietario tramite callback, evitando fonti di stato parallele.


import 'package:flutter/material.dart';

/// Renderer Markdown essenziale per i testi della guida, limitato intenzionalmente a un sottoinsieme:
///
/// supporta **grassetto**, *corsivo*, `codice`, elenchi puntati (- / * / •),
/// elenchi numerati (1. 2.) e titoli (## / ###).
class SimpleMarkdownText extends StatelessWidget {
  final String text;
  final TextStyle style;

  const SimpleMarkdownText(this.text, {super.key, required this.style});

  static final RegExp _inlineRe = RegExp(
    r'(\*\*[^*]+\*\*|\*[^*\n]+\*|`[^`\n]+`)',
  );
  static final RegExp _bulletRe = RegExp(r'^\s*[-*•]\s+(.+)$');
  static final RegExp _numberedRe = RegExp(r'^\s*(\d+\.)\s+(.+)$');
  static final RegExp _headingRe = RegExp(r'^\s*#{1,3}\s+(.+)$');

  List<InlineSpan> _parseInline(String line, TextStyle base) {
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final m in _inlineRe.allMatches(line)) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: line.substring(cursor, m.start), style: base));
      }
      final token = m.group(0)!;
      if (token.startsWith('**') && token.endsWith('**') && token.length > 4) {
        spans.add(
          TextSpan(
            text: token.substring(2, token.length - 2),
            style: base.copyWith(fontWeight: FontWeight.w700),
          ),
        );
      } else if (token.startsWith('*') &&
          token.endsWith('*') &&
          token.length > 2) {
        spans.add(
          TextSpan(
            text: token.substring(1, token.length - 1),
            style: base.copyWith(fontStyle: FontStyle.italic),
          ),
        );
      } else if (token.startsWith('`') &&
          token.endsWith('`') &&
          token.length > 2) {
        spans.add(
          TextSpan(
            text: token.substring(1, token.length - 1),
            style: base.copyWith(
              fontFamily: 'monospace',
              backgroundColor: const Color(0xFFF1EFEA),
            ),
          ),
        );
      } else {
        spans.add(TextSpan(text: token, style: base));
      }
      cursor = m.end;
    }
    if (cursor < line.length) {
      spans.add(TextSpan(text: line.substring(cursor), style: base));
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    final children = <Widget>[];

    for (var i = 0; i < lines.length; i++) {
      final raw = lines[i];
      if (raw.trim().isEmpty) {
        if (children.isNotEmpty) {
          children.add(const SizedBox(height: 6));
        }
        continue;
      }

      final hMatch = _headingRe.firstMatch(raw);
      if (hMatch != null) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 2),
            child: RichText(
              text: TextSpan(
                children: _parseInline(
                  hMatch.group(1)!,
                  style.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
        );
        continue;
      }

      final bMatch = _bulletRe.firstMatch(raw);
      if (bMatch != null) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 7, top: 1),
                  child: Text(
                    '•',
                    style: style.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                Expanded(
                  child: RichText(
                    text: TextSpan(
                      children: _parseInline(bMatch.group(1)!, style),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        continue;
      }

      final nMatch = _numberedRe.firstMatch(raw);
      if (nMatch != null) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Text(
                    nMatch.group(1)!,
                    style: style.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                Expanded(
                  child: RichText(
                    text: TextSpan(
                      children: _parseInline(nMatch.group(2)!, style),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        continue;
      }

      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: RichText(text: TextSpan(children: _parseInline(raw, style))),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }
}
