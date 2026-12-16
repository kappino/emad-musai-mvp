/// Modulo: undefined
///
/// I widget non eseguono operazioni di dominio autonome: ricevono dati e stato già risolti,
/// quindi notificano le interazioni al componente che governa la visita o la planimetria.


import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../models/artwork.dart';
import '../../services/voice_guide_service.dart';
import '../../services/voice_input_service.dart';
import '../../theme/museum_theme.dart';
import '../common/artwork_photo.dart';
import '../common/status_badge.dart';

/// Vista centrata sull'opera, mostrata prima che il visitatore passi alla trascrizione.
///
/// Non contiene intenzionalmente né stato di navigazione né stato di riproduzione: il player
/// sceglie l'opera attiva e determina quando mostrare questa modalità.
class TourPlayerArtworkView extends StatelessWidget {
  final Artwork artwork;

  const TourPlayerArtworkView({super.key, required this.artwork});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
      child: Column(
        children: [
          if (!artwork.isExhibited)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [StatusBadge(status: artwork.status)],
              ),
            ),
          Expanded(
            child: Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: ArtworkPhoto(
                  artwork: artwork,
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            artwork.title,
            textAlign: TextAlign.center,
            style: MuseumTheme.serifTitle(size: 19),
          ),
          const SizedBox(height: 3),
          Text(
            '${artwork.artist} · ${artwork.period}',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12.5,
              color: MuseumTheme.mutedInk,
            ),
          ),
        ],
      ),
    );
  }
}

/// Trascrizione editoriale e conversazione relative a una tappa del percorso.
///
/// Tutte le operazioni asincrone (generazione della narrazione, domande e risposte, TTS) sono coordinate
/// da TourPlayerScreen. Questo widget visualizza lo stato ricevuto e inoltra
/// le azioni del visitatore tramite callback.
/// Presentazione della trascrizione e delle domande relative all'opera attiva.
/// Riceve dati della conversazione già preparati e comunica le azioni del visitatore.
class TourPlayerConversationView extends StatelessWidget {
  final Artwork artwork;
  final Artwork? nextArtwork;
  final String? narration;
  final bool isNarrating;
  final bool isSpeaking;
  final bool isAsking;
  final List<GuideAnswer> answers;
  final int? speakingAnswerId;
  final ValueListenable<double?> speechProgress;
  final Color accent;
  final VoidCallback onGenerateNarration;
  final VoidCallback onOpenNext;
  final ValueChanged<GuideAnswer> onSpeakAnswer;

  const TourPlayerConversationView({
    super.key,
    required this.artwork,
    required this.nextArtwork,
    required this.narration,
    required this.isNarrating,
    required this.isSpeaking,
    required this.isAsking,
    required this.answers,
    required this.speakingAnswerId,
    required this.speechProgress,
    required this.accent,
    required this.onGenerateNarration,
    required this.onOpenNext,
    required this.onSpeakAnswer,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      children: [
        if (!artwork.isExhibited && artwork.statusNote.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF3C7),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              artwork.statusNote,
              style: const TextStyle(
                fontSize: 13,
                color: Color(0xFF78350F),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        if (isNarrating && narration == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: accent,
                  ),
                ),
                const SizedBox(width: 8),
                const Text(
                  'La guida sta preparando il racconto della tappa...',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: MuseumTheme.mutedInk,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ],
            ),
          )
        else if (!isNarrating && narration == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: onGenerateNarration,
                style: TextButton.styleFrom(
                  foregroundColor: accent,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.refresh_rounded, size: 15),
                label: const Text(
                  'Genera racconto guidato AI',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        SpokenHighlightText(
          text: narration ?? artwork.description,
          active: isSpeaking,
          progress: speechProgress,
          accent: accent,
          style: const TextStyle(
            fontSize: 16.2,
            height: 1.58,
            color: Color(0xFF232220),
          ),
        ),
        if (nextArtwork != null) ...[
          const SizedBox(height: 14),
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onOpenNext,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              decoration: BoxDecoration(
                color: const Color(0xFFF6F5F1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: MuseumTheme.border),
              ),
              child: Row(
                children: [
                  Icon(
                    nextArtwork!.floor != artwork.floor
                        ? Icons.stairs_rounded
                        : Icons.arrow_forward_rounded,
                    size: 17,
                    color: accent,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'Prossima tappa: ${nextArtwork!.title} · '
                      '${nextArtwork!.floorLabel}, '
                      '${nextArtwork!.room.split('·').first.trim()}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: MuseumTheme.ink,
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: MuseumTheme.mutedInk,
                  ),
                ],
              ),
            ),
          ),
        ],
        if (answers.isNotEmpty) ...[
          const SizedBox(height: 18),
          const Divider(),
          const SizedBox(height: 10),
          for (final answer in answers)
            _GuideAnswerCard(
              answer: answer,
              accent: accent,
              isSpeaking: speakingAnswerId == answer.hashCode,
              speechProgress: speechProgress,
              onSpeak: () => onSpeakAnswer(answer),
            ),
        ],
        if (isAsking)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 10),
                Text(
                  'Sto rispondendo...',
                  style: TextStyle(
                    fontSize: 13.5,
                    color: MuseumTheme.mutedInk,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _GuideAnswerCard extends StatelessWidget {
  final GuideAnswer answer;
  final Color accent;
  final bool isSpeaking;
  final ValueListenable<double?> speechProgress;
  final VoidCallback onSpeak;

  const _GuideAnswerCard({
    required this.answer,
    required this.accent,
    required this.isSpeaking,
    required this.speechProgress,
    required this.onSpeak,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            answer.question,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: accent,
            ),
          ),
          const SizedBox(height: 5),
          SpokenHighlightText(
            text: answer.answer,
            active: isSpeaking,
            progress: speechProgress,
            accent: accent,
            style: const TextStyle(
              fontSize: 15.5,
              height: 1.55,
              color: MuseumTheme.ink,
            ),
          ),
          const SizedBox(height: 6),
          SpeakReplyButton(
            speaking: isSpeaking,
            accent: accent,
            onTap: onSpeak,
          ),
        ],
      ),
    );
  }
}

/// Selettore scorrevole delle modalità e suggerimenti di domande contestuali.
class TourPlayerQuickActions extends StatelessWidget {
  final bool showText;
  final List<String> hooks;
  final bool isAsking;
  final VoidCallback onToggleText;
  final ValueChanged<String> onAsk;

  const TourPlayerQuickActions({
    super.key,
    required this.showText,
    required this.hooks,
    required this.isAsking,
    required this.onToggleText,
    required this.onAsk,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        children: [
          ActionChip(
            avatar: Icon(
              showText ? Icons.image_outlined : Icons.subject_rounded,
              size: 16,
              color: MuseumTheme.ink,
            ),
            label: Text(
              showText ? 'Mostra opera' : 'Leggi testo',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            backgroundColor: const Color(0xFFF3F2EE),
            onPressed: onToggleText,
          ),
          const SizedBox(width: 6),
          for (final hook in hooks) ...[
            ActionChip(
              label: Text(hook, style: const TextStyle(fontSize: 12)),
              backgroundColor: Colors.white,
              onPressed: isAsking ? null : () => onAsk(hook),
            ),
            const SizedBox(width: 6),
          ],
        ],
      ),
    );
  }
}

/// Area di inserimento e controlli di navigazione della tappa corrente.
///
/// Il widget non possiede stato applicativo: controller, acquisizione audio, avanzamento del percorso
/// e navigazione vengono forniti dalla schermata genitore.
/// Campo per domande testuali o vocali; l'esecuzione delle richieste è delegata al riproduttore.
class TourPlayerComposer extends StatelessWidget {
  final TextEditingController controller;
  final Color accent;
  final bool isListening;
  final bool isAsking;
  final int currentStep;
  final int totalSteps;
  final Artwork? nextArtwork;
  final bool isLastStep;
  final VoidCallback onToggleDictation;
  final VoidCallback onSend;
  final VoidCallback onInputChanged;
  final ValueChanged<String> onSubmit;
  final VoidCallback onOpenStops;
  final VoidCallback onOpenMap;
  final VoidCallback onAdvance;

  const TourPlayerComposer({
    super.key,
    required this.controller,
    required this.accent,
    required this.isListening,
    required this.isAsking,
    required this.currentStep,
    required this.totalSteps,
    required this.nextArtwork,
    required this.isLastStep,
    required this.onToggleDictation,
    required this.onSend,
    required this.onInputChanged,
    required this.onSubmit,
    required this.onOpenStops,
    required this.onOpenMap,
    required this.onAdvance,
  });

  bool get _canSend => controller.text.trim().length >= 3;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: Color(0xFFECEAE4))),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: controller,
              style: const TextStyle(fontSize: 14),
              decoration: InputDecoration(
                hintText: isListening
                    ? 'Registrazione attiva... tocca ■ per trascrivere'
                    : 'Chiedi qualsiasi cosa su quest\'opera...',
                hintStyle: TextStyle(
                  color: isListening ? accent : const Color(0xFF9C9992),
                  fontSize: 13.5,
                ),
                filled: true,
                fillColor: const Color(0xFFF6F5F2),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: isListening
                      ? BorderSide(color: accent, width: 1.2)
                      : BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide(color: accent, width: 1.2),
                ),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 11,
                ),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: isListening
                          ? 'Ferma dettatura'
                          : 'Detta domanda a voce',
                      icon: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: isListening
                              ? accent
                              : const Color(0xFFEBE9E3),
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: MicGlyphIcon(
                            listening: isListening,
                            size: 16,
                            color: isListening
                                ? Colors.white
                                : MuseumTheme.ink,
                          ),
                        ),
                      ),
                      onPressed: isAsking ? null : onToggleDictation,
                    ),
                    IconButton(
                      tooltip: 'Invia domanda',
                      icon: Icon(
                        Icons.arrow_upward_rounded,
                        size: 20,
                        color: _canSend
                            ? MuseumTheme.ink
                            : const Color(0xFFB5B2AA),
                      ),
                      onPressed: _canSend ? onSend : null,
                    ),
                  ],
                ),
              ),
              onChanged: (_) => onInputChanged(),
              onSubmitted: onSubmit,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: onOpenStops,
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                  ),
                  icon: const Icon(Icons.alt_route_rounded, size: 17),
                  label: Text(
                    '$currentStep/$totalSteps',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: onOpenMap,
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                  ),
                  icon: const Icon(Icons.map_outlined, size: 17),
                  label: const Text(
                    'Mappa',
                    style: TextStyle(fontSize: 12.5),
                  ),
                ),
                const Spacer(),
                FilledButton(
                  onPressed: onAdvance,
                  style: FilledButton.styleFrom(
                    backgroundColor: MuseumTheme.ink,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(24),
                    ),
                    padding: const EdgeInsets.fromLTRB(16, 7, 8, 7),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        isLastStep ? 'Fine ✓' : 'Prossima',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (nextArtwork != null) ...[
                        const SizedBox(width: 8),
                        ClipOval(
                          child: ArtworkPhoto(
                            artwork: nextArtwork!,
                            width: 26,
                            height: 26,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
