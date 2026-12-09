import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/artwork.dart';
import '../providers/curator_auth_provider.dart';
import '../repositories/museum_repository.dart';
import '../widgets/status_badge.dart';

class CuratorDashboardScreen extends StatefulWidget {
  const CuratorDashboardScreen({super.key});

  @override
  State<CuratorDashboardScreen> createState() => _CuratorDashboardScreenState();
}

class _CuratorDashboardScreenState extends State<CuratorDashboardScreen> {
  int _tab = 0;
  List<Artwork> _artworks = [];
  List<ArtworkDoubts> _doubts = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = context.read<MuseumRepository>();
      final arts = await repo.getArtworks();
      final doubts = await repo.getCuratorDoubts();
      if (!mounted) return;
      setState(() {
        _artworks = arts;
        _doubts = doubts;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _openEditor({Artwork? existing}) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _CuratorArtworkEditorScreen(existing: existing),
      ),
    );
    if (saved == true) _load();
  }

  Future<void> _showAiDoubtsSynthesis(ArtworkDoubts item) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 16),
            Expanded(child: Text('Analisi AI dei dubbi dei visitatori...')),
          ],
        ),
      ),
    );
    try {
      final text = await context.read<MuseumRepository>().synthesizeDoubts(
        item.artworkId,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Sintesi AI · ${item.artworkTitle}'),
          content: SingleChildScrollView(child: Text(text)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Chiudi'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Errore sintesi AI: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_tab == 0 ? 'Catalogo Curatore' : 'Dubbi dei Visitatori'),
        actions: [
          IconButton(
            tooltip: 'Logout',
            icon: const Icon(Icons.logout),
            onPressed: () async {
              await context.read<CuratorAuthProvider>().logout();
              if (!context.mounted) return;
              Navigator.of(context).pop();
            },
          ),
        ],
      ),
      floatingActionButton: _tab == 0
          ? FloatingActionButton.extended(
              onPressed: () => _openEditor(),
              icon: const Icon(Icons.auto_awesome),
              label: const Text('Nuova opera + AI'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : _tab == 0
          ? _buildCatalogTab()
          : _buildDoubtsTab(),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.collections_bookmark_outlined),
            selectedIcon: Icon(Icons.collections_bookmark),
            label: 'Catalogo',
          ),
          NavigationDestination(
            icon: Icon(Icons.help_outline),
            selectedIcon: Icon(Icons.help),
            label: 'Dubbi Visitatori',
          ),
        ],
      ),
    );
  }

  Widget _buildCatalogTab() {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 90),
        itemCount: _artworks.length,
        itemBuilder: (context, i) {
          final art = _artworks[i];
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Text(
                art.title,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusBadge(artwork: art),
                    Text('${art.floorLabel} · ${art.room}'),
                  ],
                ),
              ),
              trailing: const Icon(Icons.edit),
              onTap: () => _openEditor(existing: art),
            ),
          );
        },
      ),
    );
  }

  Widget _buildDoubtsTab() {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: _doubts.length,
        itemBuilder: (context, i) {
          final d = _doubts[i];
          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: ExpansionTile(
              title: Text(
                d.artworkTitle,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(d.room),
              trailing: Chip(
                avatar: const Icon(Icons.question_answer, size: 15),
                label: Text('${d.questionsCount}'),
              ),
              children: [
                if (d.recentQuestions.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(14),
                    child: Text('Nessuna domanda registrata finora.'),
                  )
                else ...[
                  for (final q in d.recentQuestions)
                    ListTile(
                      dense: true,
                      leading: CircleAvatar(
                        radius: 14,
                        child: Text(
                          q.language.toUpperCase(),
                          style: const TextStyle(fontSize: 10),
                        ),
                      ),
                      title: Text(q.question),
                      subtitle: Text('Tono: ${q.tone}'),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                    child: FilledButton.tonalIcon(
                      onPressed: () => _showAiDoubtsSynthesis(d),
                      icon: const Icon(Icons.auto_awesome),
                      label: const Text(
                        'Sintetizza dubbi e suggerisci aggiornamenti',
                      ),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _CuratorArtworkEditorScreen extends StatefulWidget {
  final Artwork? existing;

  const _CuratorArtworkEditorScreen({this.existing});

  @override
  State<_CuratorArtworkEditorScreen> createState() =>
      _CuratorArtworkEditorScreenState();
}

class _CuratorArtworkEditorScreenState
    extends State<_CuratorArtworkEditorScreen> {
  late final TextEditingController _code;
  late final TextEditingController _title;
  late final TextEditingController _artist;
  late final TextEditingController _period;
  late final TextEditingController _room;
  late final TextEditingController _statusNote;
  late final TextEditingController _rawNotes;
  late final TextEditingController _summary;
  late final TextEditingController _description;

  int _floor = 0;
  String _status = 'exhibited';
  bool _generating = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _code = TextEditingController(text: e?.code ?? 'MANN-NEW');
    _title = TextEditingController(text: e?.title ?? '');
    _artist = TextEditingController(text: e?.artist ?? '');
    _period = TextEditingController(text: e?.period ?? '');
    _room = TextEditingController(text: e?.room ?? 'Sala 1 · Atrio Farnese');
    _statusNote = TextEditingController(text: e?.statusNote ?? '');
    _rawNotes = TextEditingController();
    _summary = TextEditingController(text: e?.summary ?? '');
    _description = TextEditingController(text: e?.description ?? '');
    _floor = e?.floor ?? 0;
    _status = e?.status ?? 'exhibited';
  }

  @override
  void dispose() {
    _code.dispose();
    _title.dispose();
    _artist.dispose();
    _period.dispose();
    _room.dispose();
    _statusNote.dispose();
    _rawNotes.dispose();
    _summary.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _generateDraft() async {
    if (_title.text.trim().isEmpty || _rawNotes.text.trim().length < 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Inserisci titolo e almeno 10 caratteri di appunti grezzi.',
          ),
        ),
      );
      return;
    }
    setState(() => _generating = true);
    try {
      final draft = await context.read<MuseumRepository>().generateCuratorDraft(
        title: _title.text.trim(),
        artist: _artist.text.trim(),
        period: _period.text.trim(),
        rawNotes: _rawNotes.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _summary.text = draft.summary;
        _description.text = draft.description;
        _generating = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Scheda generata da ${draft.llmProvider}/${draft.llmModel} in ${draft.latencyMs} ms!',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _generating = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Errore AI Copilot: $e')));
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final e = widget.existing;
      final art = Artwork(
        id: e?.id ?? 0,
        code: _code.text.trim(),
        title: _title.text.trim(),
        artist: _artist.text.trim().isEmpty ? 'Ignoto' : _artist.text.trim(),
        period: _period.text.trim().isEmpty
            ? 'Età classica'
            : _period.text.trim(),
        floor: _floor,
        floorLabel: _floor == 0 ? 'Piano Terra' : 'Primo Piano',
        room: _room.text.trim(),
        roomOrder: e?.roomOrder ?? 20,
        mapX: e?.mapX ?? 0.5,
        mapY: e?.mapY ?? 0.5,
        status: _status,
        statusNote: _statusNote.text.trim(),
        summary: _summary.text.trim(),
        description: _description.text.trim(),
        imageUrl: e?.imageUrl ?? '',
        updatedAt: DateTime.now(),
      );
      await context.read<MuseumRepository>().saveArtwork(
        art,
        isNew: widget.existing == null,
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
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? 'Nuova Opera' : 'Modifica Opera'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _code,
                  decoration: const InputDecoration(labelText: 'Codice'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<int>(
                  initialValue: _floor,
                  decoration: const InputDecoration(labelText: 'Piano'),
                  items: const [
                    DropdownMenuItem(value: 0, child: Text('Piano Terra')),
                    DropdownMenuItem(value: 1, child: Text('Primo Piano')),
                  ],
                  onChanged: (v) => setState(() => _floor = v ?? 0),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _title,
            decoration: const InputDecoration(labelText: 'Titolo opera'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _artist,
            decoration: const InputDecoration(labelText: 'Autore / Ambito'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _period,
            decoration: const InputDecoration(labelText: 'Periodo'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _room,
            decoration: const InputDecoration(labelText: 'Sala'),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _status,
            decoration: const InputDecoration(
              labelText: 'Stato esposizione live',
            ),
            items: const [
              DropdownMenuItem(
                value: 'exhibited',
                child: Text('Esposta in sala'),
              ),
              DropdownMenuItem(
                value: 'on_loan',
                child: Text('In prestito temporaneo'),
              ),
              DropdownMenuItem(
                value: 'restoration',
                child: Text('In restauro'),
              ),
            ],
            onChanged: (v) => setState(() => _status = v ?? 'exhibited'),
          ),
          if (_status != 'exhibited') ...[
            const SizedBox(height: 12),
            TextField(
              controller: _statusNote,
              decoration: const InputDecoration(
                labelText: 'Nota prestito / restauro (visibile ai visitatori)',
              ),
            ),
          ],
          const Divider(height: 28),
          Text(
            'AI Copilot Curatore',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _rawNotes,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Appunti grezzi (materiale, storia, curiosità)',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 10),
          FilledButton.tonalIcon(
            onPressed: _generating ? null : _generateDraft,
            icon: _generating
                ? const SizedBox(
                    height: 16,
                    width: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.auto_awesome),
            label: const Text('Genera riassunto e scheda con AI'),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _summary,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Riassunto breve'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _description,
            maxLines: 5,
            decoration: const InputDecoration(labelText: 'Scheda completa'),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.save),
            label: const Text('Salva opera'),
          ),
        ],
      ),
    );
  }
}
