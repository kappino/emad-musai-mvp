import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../repositories/museum_repository.dart';
import '../../theme/museum_theme.dart';

/// Foglio modale per il curatore: interroga in tempo reale il portale Open Data
/// Wikidata (SPARQL) per il museo attivo e consente di importare nuove opere
/// nel catalogo in 1 tap.
Future<bool> showCuratorOpenDataSheet(
  BuildContext context, {
  required String museumId,
}) async {
  final imported = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.white,
    isScrollControlled: true,
    shape: MuseumTheme.sheetShape,
    builder: (_) => _CuratorOpenDataSheet(museumId: museumId),
  );
  return imported ?? false;
}

class _CuratorOpenDataSheet extends StatefulWidget {
  final String museumId;

  const _CuratorOpenDataSheet({required this.museumId});

  @override
  State<_CuratorOpenDataSheet> createState() => _CuratorOpenDataSheetState();
}

class _CuratorOpenDataSheetState extends State<_CuratorOpenDataSheet> {
  late final TextEditingController _qidCtrl = TextEditingController(
    text: widget.museumId == 'uffizi' ? 'Q51252' : 'Q637248',
  );
  final _searchCtrl = TextEditingController();
  String _query = '';
  bool _loading = false;
  bool _importing = false;
  String? _error;
  String _source = 'Wikidata SPARQL (query.wikidata.org)';
  List<Map<String, dynamic>> _candidates = const [];
  final Set<String> _selectedQids = {};

  @override
  void initState() {
    super.initState();
    _fetchPreview();
  }

  @override
  void dispose() {
    _qidCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchPreview() async {
    setState(() {
      _loading = true;
      _error = null;
      _selectedQids.clear();
    });
    try {
      final repo = context.read<MuseumRepository>();
      final res = await repo.previewOpenData(
        qid: _qidCtrl.text.trim(),
        limit: 500,
      );
      final raw = (res['candidates'] as List?) ?? const [];
      final list = raw
          .map((e) => (e as Map).cast<String, dynamic>())
          .toList(growable: false);
      if (!mounted) return;
      setState(() {
        _source = (res['source'] ?? _source).toString();
        _candidates = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _importSelected() async {
    if (_selectedQids.isEmpty || _importing) return;
    setState(() => _importing = true);
    try {
      final items = _candidates
          .where((c) => _selectedQids.contains(c['qid']))
          .map(
            (c) => {
              'qid': c['qid'],
              'title': c['title'],
              'artist': c['artist'] ?? '',
              'period': c['period'] ?? '',
              'description': c['description'] ?? '',
              'image_url': c['image_url'] ?? '',
            },
          )
          .toList(growable: false);
      final repo = context.read<MuseumRepository>();
      final res = await repo.importOpenData(items);
      if (!mounted) return;
      final count = (res['imported_count'] as num?)?.toInt() ?? 0;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Importate $count opere da Open Data. Ora puoi posizionarle sulla mappa.',
          ),
        ),
      );
      Navigator.pop(context, count > 0);
    } catch (e) {
      if (!mounted) return;
      setState(() => _importing = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Errore importazione: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final newCount = _candidates
        .where((c) => c['already_imported'] != true)
        .length;

    return SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.78,
        maxChildSize: 0.94,
        builder: (_, scrollCtrl) => Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(child: MuseumTheme.sheetHandle()),
              const SizedBox(height: 12),
              Text(
                'Connettore Open Data (Wikidata)',
                style: MuseumTheme.serifTitle(size: 19),
              ),
              const SizedBox(height: 4),
              Text(
                'Fonte live: $_source',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: MuseumTheme.mutedInk,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _qidCtrl,
                      decoration: const InputDecoration(
                        labelText: 'QID Museo Wikidata',
                        hintText: 'es. Q637248 (MANN) · Q51252 (Uffizi)',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _loading ? null : _fetchPreview,
                    icon: const Icon(Icons.sync_rounded, size: 17),
                    label: const Text('Interroga'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _searchCtrl,
                onChanged: (v) =>
                    setState(() => _query = v.trim().toLowerCase()),
                decoration: const InputDecoration(
                  hintText: 'Cerca per nome o autore...',
                  prefixIcon: Icon(Icons.search_rounded, size: 18),
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              if (_loading)
                const Expanded(
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null)
                Expanded(
                  child: Center(
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Colors.red),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              else ...[
                Text(
                  '${_candidates.length} opere trovate · $newCount nuove importabili',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: MuseumTheme.mutedInk,
                  ),
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: Builder(
                    builder: (_) {
                      final filtered = _query.isEmpty
                          ? _candidates
                          : _candidates
                                .where((c) {
                                  final t = (c['title'] ?? '')
                                      .toString()
                                      .toLowerCase();
                                  final a = (c['artist'] ?? '')
                                      .toString()
                                      .toLowerCase();
                                  return t.contains(_query) ||
                                      a.contains(_query);
                                })
                                .toList(growable: false);
                      return ListView.separated(
                        controller: scrollCtrl,
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final c = filtered[i];
                          final qid = (c['qid'] ?? '').toString();
                          final already = c['already_imported'] == true;
                          final checked = _selectedQids.contains(qid);
                          return CheckboxListTile(
                            dense: true,
                            value: already ? true : checked,
                            onChanged: already
                                ? null
                                : (v) => setState(() {
                                    if (v == true) {
                                      _selectedQids.add(qid);
                                    } else {
                                      _selectedQids.remove(qid);
                                    }
                                  }),
                            title: Text(
                              (c['title'] ?? '').toString(),
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              '${c['artist']} · ${c['period']} · $qid',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            secondary: already
                                ? const Chip(
                                    label: Text(
                                      'In catalogo',
                                      style: TextStyle(fontSize: 10.5),
                                    ),
                                  )
                                : null,
                          );
                        },
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: (_selectedQids.isEmpty || _importing)
                      ? null
                      : _importSelected,
                  child: Text(
                    _importing
                        ? 'Importazione in corso...'
                        : 'Importa ${_selectedQids.length} opere selezionate',
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
