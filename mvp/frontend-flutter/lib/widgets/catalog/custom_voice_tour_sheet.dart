/// Modulo: undefined
///
/// I widget descrivono e presentano lo stato ricevuto; le modifiche vengono comunicate
/// al componente proprietario tramite callback, evitando fonti di stato parallele.


import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/artwork.dart';
import '../../providers/visit_plan_provider.dart';
import '../../repositories/museum_repository.dart';
import '../../services/voice_input_service.dart';
import '../../theme/museum_theme.dart';

/// Bottom sheet per generare un percorso su misura a voce o testo ("Ho 40 minuti, sono con un bambino...").
/// Il testo riconosciuto è solo una richiesta: il repository chiede al backend
/// una proposta strutturata e il foglio restituisce il piano alla schermata.
class CustomVoiceTourSheet extends StatefulWidget {
  final String museumId;
  final bool isUffizi;

  const CustomVoiceTourSheet({
    super.key,
    required this.museumId,
    required this.isUffizi,
  });

  @override
  State<CustomVoiceTourSheet> createState() => _CustomVoiceTourSheetState();
}

class _CustomVoiceTourSheetState extends State<CustomVoiceTourSheet> {
  final TextEditingController _ctrl = TextEditingController();
  final VoiceInputService _voiceInput = VoiceInputService();
  bool _listening = false;
  bool _loading = false;
  String? _error;

  List<String> get _presets => widget.isUffizi
      ? const [
          'Ho 40 minuti con un bambino, ci piacciono miti e colori vivaci',
          '30 minuti solo capolavori imperdibili del Rinascimento',
          '1 ora su ritratti medicei e Caravaggio',
        ]
      : const [
          'Ho 40 minuti con un bambino, ci piacciono miti ed eroi antichi',
          '30 minuti solo i capolavori più celebri del MANN',
          '1 ora tra Pompei, mosaici e vita quotidiana romana',
        ];

  @override
  void dispose() {
    _voiceInput.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _toggleMic() async {
    final err = await _voiceInput.toggle(
      language: 'it',
      onText: (text, _) {
        if (!mounted) return;
        setState(() {
          _ctrl.text = text;
          _ctrl.selection = TextSelection.collapsed(offset: text.length);
        });
      },
      onListeningChanged: (l) {
        if (mounted) setState(() => _listening = l);
      },
      onError: (msg) {
        if (mounted) setState(() => _error = msg);
      },
    );
    if (err != null && mounted) setState(() => _error = err);
  }

  Future<void> _generate([String? preset]) async {
    final text = (preset ?? _ctrl.text).trim();
    if (text.length < 4 || _loading) return;
    if (preset != null) _ctrl.text = text;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = context.read<MuseumRepository>();
      final plan = await repo.buildCustomVoiceTour(
        museumId: widget.museumId,
        requestText: text,
      );
      if (!mounted) return;
      // Un piano personalizzato MANN è vincolato alla sequenza E.LIS.A.,
      // ma non è la guida ufficiale completa: resta un piano modificabile.
      context.read<VisitPlanProvider>().setFocusIds(
        plan.artworkIds,
        officialGuide: false,
        preserveSourceOrder: true,
      );
      Navigator.of(context).pop<CustomTourPlan>(plan);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = MuseumTheme.accentFor(widget.isUffizi);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(18, 12, 18, 22 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(child: MuseumTheme.sheetHandle()),
          const SizedBox(height: 12),
          Text(
            'Percorso su misura a voce',
            style: MuseumTheme.serifTitle(size: 19),
          ),
          const SizedBox(height: 4),
          const Text(
            'Dimmi quanto tempo hai, con chi sei o cosa ti incuriosisce: compongo le tappe solo tra le opere oggi esposte.',
            style: TextStyle(fontSize: 12.8, color: MuseumTheme.mutedInk),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _ctrl,
                  minLines: 1,
                  maxLines: 3,
                  decoration: InputDecoration(
                    hintText: _listening
                        ? 'Registrazione attiva... tocca ■ per trascrivere'
                        : 'Es. Ho 40 minuti con un bambino, ci piacciono i miti...',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                  ),
                  onSubmitted: (_) => _generate(),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                borderRadius: BorderRadius.circular(22),
                onTap: _loading ? null : _toggleMic,
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: _listening ? accent : const Color(0xFFF3F2EE),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: _listening ? accent : MuseumTheme.border,
                    ),
                  ),
                  child: Center(
                    child: MicGlyphIcon(
                      listening: _listening,
                      size: 19,
                      color: _listening ? Colors.white : MuseumTheme.ink,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final p in _presets)
                ActionChip(
                  label: Text(p, style: const TextStyle(fontSize: 11.5)),
                  backgroundColor: const Color(0xFFF7F5F0),
                  onPressed: _loading ? null : () => _generate(p),
                ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: const TextStyle(fontSize: 12.5, color: Color(0xFF991B1B)),
            ),
          ],
          const SizedBox(height: 14),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              padding: const EdgeInsets.symmetric(vertical: 13),
            ),
            onPressed: _loading ? null : () => _generate(),
            child: _loading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text(
                    'Crea percorso e inizia visita',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
          ),
        ],
      ),
    );
  }
}
