import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/artwork.dart';
import '../repositories/museum_repository.dart';
import '../widgets/status_badge.dart';

class ArtworkDetailScreen extends StatefulWidget {
  final Artwork artwork;

  const ArtworkDetailScreen({super.key, required this.artwork});

  @override
  State<ArtworkDetailScreen> createState() => _ArtworkDetailScreenState();
}

class _ArtworkDetailScreenState extends State<ArtworkDetailScreen> {
  final _questionCtrl = TextEditingController();
  final List<GuideAnswer> _messages = [];
  String _language = 'it';
  String _tone = 'standard';
  bool _asking = false;
  String? _error;

  @override
  void dispose() {
    _questionCtrl.dispose();
    super.dispose();
  }

  Future<void> _ask([String? preset]) async {
    final q = (preset ?? _questionCtrl.text).trim();
    if (q.isEmpty || _asking) return;
    _questionCtrl.clear();
    setState(() {
      _asking = true;
      _error = null;
    });
    try {
      final repo = context.read<MuseumRepository>();
      final ans = await repo.askGuide(
        artwork: widget.artwork,
        question: q,
        language: _language,
        tone: _tone,
      );
      if (!mounted) return;
      setState(() {
        _messages.add(ans);
        _asking = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _asking = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final art = widget.artwork;
    return Scaffold(
      appBar: AppBar(title: Text(art.title)),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (art.imageUrl.isNotEmpty)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.network(
                      art.imageUrl,
                      height: 210,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                const SizedBox(height: 14),
                Text(
                  art.title,
                  style: Theme.of(context).textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text('${art.artist} · ${art.period}'),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusBadge(artwork: art),
                    Chip(
                      avatar: const Icon(Icons.place, size: 15),
                      label: Text('${art.floorLabel} · ${art.room}'),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                if (art.statusNote.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      art.statusNote,
                      style: const TextStyle(color: Color(0xFF92400E)),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  art.description,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const Divider(height: 28),
                Text(
                  'Chiedi alla Guida AI MusAI',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final entry in const {
                      'standard': 'Standard',
                      'kids': 'Bambini',
                      'expert': 'Esperto',
                    }.entries)
                      ChoiceChip(
                        label: Text(entry.value),
                        selected: _tone == entry.key,
                        onSelected: (_) => setState(() => _tone = entry.key),
                      ),
                    DropdownButton<String>(
                      value: _language,
                      underline: const SizedBox.shrink(),
                      items: const [
                        DropdownMenuItem(value: 'it', child: Text('🇮🇹 IT')),
                        DropdownMenuItem(value: 'en', child: Text('🇬🇧 EN')),
                        DropdownMenuItem(value: 'es', child: Text('🇪🇸 ES')),
                        DropdownMenuItem(value: 'fr', child: Text('🇫🇷 FR')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _language = v);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ActionChip(
                      label: const Text('Qual è il dettaglio nascosto?'),
                      onPressed: () => _ask(
                        'Qual è il dettaglio più curioso di questa opera?',
                      ),
                    ),
                    ActionChip(
                      label: const Text('Spiegamela in 30 secondi'),
                      onPressed: () => _ask(
                        'Spiegami questa opera in modo semplice in 30 secondi.',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                for (final msg in _messages) ...[
                  Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 6, left: 40),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(msg.question),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 12, right: 24),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(msg.answer),
                          const SizedBox(height: 6),
                          Text(
                            '${msg.llmProvider}/${msg.llmModel} · ${msg.latencyMs} ms',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: Colors.grey.shade600),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                if (_asking)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Center(child: CircularProgressIndicator()),
                  ),
              ],
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _questionCtrl,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _ask(),
                      decoration: const InputDecoration(
                        hintText: 'Fai una domanda su questa opera...',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _asking ? null : () => _ask(),
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
