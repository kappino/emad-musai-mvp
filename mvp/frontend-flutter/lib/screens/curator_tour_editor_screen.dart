/// Modulo: undefined
///
/// La schermata coordina stato applicativo, caricamento e navigazione; i componenti figli
/// ricevono dati già preparati e comunicano gli eventi tramite callback.


import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/artwork.dart';
import '../providers/curator_auth_provider.dart';
import '../providers/visit_plan_provider.dart';
import '../repositories/museum_repository.dart';
import '../widgets/common/artwork_photo.dart';

class CuratorTourEditorScreen extends StatefulWidget {
  final List<Artwork> allArtworks;

  const CuratorTourEditorScreen({super.key, required this.allArtworks});

  @override
  State<CuratorTourEditorScreen> createState() =>
      _CuratorTourEditorScreenState();
}

class _CuratorTourEditorScreenState extends State<CuratorTourEditorScreen> {
  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  String _category = 'Collezione';
  int _minutes = 30;
  int? _floorFilter;
  String _query = '';
  final Set<int> _selectedIds = <int>{};
  final _aiPromptCtrl = TextEditingController();
  bool _generatingAi = false;
  bool _saving = false;

  @override
  void dispose() {
    _aiPromptCtrl.dispose();
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _generateWithAi() async {
    final p = _aiPromptCtrl.text.trim();
    if (p.length < 3 || _generatingAi) return;
    setState(() => _generatingAi = true);
    try {
      final res = await context.read<MuseumRepository>().aiDraftTour(p);
      if (!mounted) return;
      final ids = ((res['artwork_ids'] as List?) ?? const [])
          .map((e) => (e as num).toInt())
          .toList();
      setState(() {
        _titleCtrl.text = (res['title'] ?? '').toString();
        _descCtrl.text = (res['description'] ?? '').toString();
        _selectedIds
          ..clear()
          ..addAll(ids);
        _generatingAi = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _generatingAi = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Errore AI: $e')));
    }
  }

  Future<void> _save() async {
    if (_titleCtrl.text.trim().length < 2 || _selectedIds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Inserisci un titolo e seleziona almeno 1 opera.'),
        ),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final museumId =
          context.read<CuratorAuthProvider>().museumId ??
          context.read<VisitPlanProvider>().activeMuseumId;
      await context.read<MuseumRepository>().createTour(
        museumId: museumId,
        title: _titleCtrl.text.trim(),
        category: _category,
        description: _descCtrl.text.trim(),
        estimatedMinutes: _minutes,
        artworkIds: _selectedIds.toList(),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Errore salvataggio: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final filtered = widget.allArtworks.where((a) {
      if (_floorFilter != null && a.floor != _floorFilter) return false;
      if (q.isEmpty) return true;
      return a.title.toLowerCase().contains(q) ||
          a.room.toLowerCase().contains(q) ||
          a.artist.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Crea percorso tematico'),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: Text(
              _saving ? 'Salvo...' : 'Salva (${_selectedIds.length})',
              style: const TextStyle(
                color: Color(0xFF8C2D19),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _aiPromptCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Tema per bozza AI (es. Miti in 45 min)',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(
                      onPressed: _generatingAi ? null : _generateWithAi,
                      icon: _generatingAi
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.auto_awesome, size: 16),
                      label: const Text('Genera AI'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _titleCtrl,
                  decoration: const InputDecoration(
                    labelText:
                        'Nome percorso (es. Antico Egitto, Opere Romane)',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _descCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Descrizione breve (opzionale)',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: SegmentedButton<String>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: 'Collezione',
                            label: Text(
                              'Collezione',
                              style: TextStyle(fontSize: 11.5),
                            ),
                          ),
                          ButtonSegment(
                            value: 'Piano',
                            label: Text(
                              'Piano',
                              style: TextStyle(fontSize: 11.5),
                            ),
                          ),
                          ButtonSegment(
                            value: 'Tema',
                            label: Text(
                              'Tema',
                              style: TextStyle(fontSize: 11.5),
                            ),
                          ),
                        ],
                        selected: {_category},
                        onSelectionChanged: (s) =>
                            setState(() => _category = s.first),
                      ),
                    ),
                    const SizedBox(width: 8),
                    DropdownButton<int>(
                      value: _minutes,
                      underline: const SizedBox.shrink(),
                      items: const [
                        DropdownMenuItem(value: 15, child: Text('15 min')),
                        DropdownMenuItem(value: 25, child: Text('25 min')),
                        DropdownMenuItem(value: 30, child: Text('30 min')),
                        DropdownMenuItem(value: 45, child: Text('45 min')),
                        DropdownMenuItem(value: 60, child: Text('60 min')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _minutes = v);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: const InputDecoration(
                    hintText:
                        'Filtra opere da includere (es. Pompei, Bronzo, Sala 11)...',
                    prefixIcon: Icon(Icons.search, size: 19),
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final (int? f, String lbl) in [
                        (null, 'Tutti'),
                        (0, 'Livello 0'),
                        (1, 'Livello 1'),
                        (2, 'Livello 2'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(lbl),
                            selected: _floorFilter == f,
                            onSelected: (_) => setState(() => _floorFilter = f),
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              itemCount: filtered.length,
              itemBuilder: (context, i) {
                final art = filtered[i];
                final checked = _selectedIds.contains(art.id);
                return CheckboxListTile(
                  value: checked,
                  dense: true,
                  secondary: ArtworkPhoto(
                    artwork: art,
                    width: 38,
                    height: 38,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  title: Text(
                    art.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${art.floorLabel} · ${art.room}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  onChanged: (_) => setState(() {
                    if (!_selectedIds.remove(art.id)) {
                      _selectedIds.add(art.id);
                    }
                  }),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
