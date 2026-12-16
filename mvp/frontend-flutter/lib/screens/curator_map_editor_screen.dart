import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/map_graph.dart';
import '../repositories/museum_repository.dart';
import '../theme/museum_theme.dart';

enum _MapEditMode { addNode, linkNodes, deleteItem }

class CuratorMapEditorScreen extends StatefulWidget {
  final String museumId;

  const CuratorMapEditorScreen({super.key, required this.museumId});

  @override
  State<CuratorMapEditorScreen> createState() => _CuratorMapEditorScreenState();
}

class _CuratorMapEditorScreenState extends State<CuratorMapEditorScreen> {
  final _txCtrl = TransformationController();
  late int _floor = widget.museumId == 'uffizi' ? 2 : 0;
  _MapEditMode _mode = _MapEditMode.addNode;
  bool _loading = true;
  bool _busy = false;
  List<MapNode> _nodes = const [];
  List<MapEdge> _edges = const [];
  int? _selectedFromNodeId;

  @override
  void initState() {
    super.initState();
    _loadGraph();
  }

  @override
  void dispose() {
    _txCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadGraph() async {
    setState(() => _loading = true);
    try {
      final graph = await context.read<MuseumRepository>().getCuratorMapGraph();
      if (!mounted) return;
      setState(() {
        _nodes = graph.nodes;
        _edges = graph.edges;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      _snack('Errore caricamento grafo mappa: $e');
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _floorAsset() {
    if (widget.museumId == 'uffizi') {
      return _floor == 1
          ? 'assets/images/maps/uffizi_level_1.png'
          : 'assets/images/maps/uffizi_level_2.png';
    }
    return switch (_floor) {
      -1 => 'assets/images/maps/mann_level_-1.png',
      1 => 'assets/images/maps/mann_level_1.png',
      2 => 'assets/images/maps/mann_level_2.png',
      _ => 'assets/images/maps/mann_level_0.png',
    };
  }

  double _floorAspectRatio() {
    if (widget.museumId == 'uffizi') return 1713 / 1132;
    return switch (_floor) {
      -1 => 638 / 610,
      1 => 964 / 244,
      2 => 1219 / 656,
      _ => 1219 / 978,
    };
  }

  void _zoomBy(double factor) {
    final current = _txCtrl.value.getMaxScaleOnAxis();
    final next = (current * factor).clamp(1.0, 4.0);
    final ratio = next / current;
    _txCtrl.value = _txCtrl.value.clone()
      ..scaleByDouble(ratio, ratio, ratio, 1.0);
  }

  MapNode? _hitNode(double nx, double ny) {
    final floorNodes = _nodes.where((n) => n.floor == _floor);
    MapNode? best;
    var bestDist = 0.06;
    for (final n in floorNodes) {
      final d = math.sqrt(math.pow(n.x - nx, 2) + math.pow(n.y - ny, 2));
      if (d <= math.max(0.04, n.radius) && d < bestDist) {
        bestDist = d;
        best = n;
      }
    }
    return best;
  }

  MapEdge? _hitEdge(double nx, double ny) {
    final byId = {for (final n in _nodes) n.id: n};
    for (final e in _edges) {
      final a = byId[e.fromNodeId];
      final b = byId[e.toNodeId];
      if (a == null || b == null || a.floor != _floor || b.floor != _floor) {
        continue;
      }
      final mx = (a.x + b.x) / 2;
      final my = (a.y + b.y) / 2;
      final d = math.sqrt(math.pow(mx - nx, 2) + math.pow(my - ny, 2));
      if (d <= 0.045) return e;
    }
    return null;
  }

  Future<void> _handleMapTap(double nx, double ny) async {
    if (_busy) return;
    if (_mode == _MapEditMode.addNode) {
      await _promptCreateNode(nx, ny);
      return;
    }
    if (_mode == _MapEditMode.linkNodes) {
      final hit = _hitNode(nx, ny);
      if (hit == null) {
        setState(() => _selectedFromNodeId = null);
        return;
      }
      if (_selectedFromNodeId == null) {
        setState(() => _selectedFromNodeId = hit.id);
        _snack(
          'Nodo sorgente: ${hit.label}. Tocca il secondo nodo per collegare.',
        );
      } else if (_selectedFromNodeId == hit.id) {
        setState(() => _selectedFromNodeId = null);
      } else {
        final fromNode = _nodes.firstWhere((n) => n.id == _selectedFromNodeId);
        final dist = math.sqrt(
          math.pow(fromNode.x - hit.x, 2) + math.pow(fromNode.y - hit.y, 2),
        );
        final weight = (dist * 120).clamp(5.0, 120.0);
        await _createEdge(
          fromNodeId: fromNode.id,
          toNodeId: hit.id,
          weight: weight,
          requiresStairs:
              fromNode.nodeType == 'stairs' || hit.nodeType == 'stairs',
        );
        setState(() => _selectedFromNodeId = null);
      }
      return;
    }
    if (_mode == _MapEditMode.deleteItem) {
      final hitNode = _hitNode(nx, ny);
      if (hitNode != null) {
        await _deleteNode(hitNode);
        return;
      }
      final hitEdge = _hitEdge(nx, ny);
      if (hitEdge != null) {
        await _deleteEdge(hitEdge);
      }
    }
  }

  Future<void> _promptCreateNode(double nx, double ny) async {
    final labelCtrl = TextEditingController();
    var nodeType = 'room';
    var radius = 0.05;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text(
            'Nuovo nodo planimetria',
            style: TextStyle(fontSize: 16),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: nodeType,
                decoration: const InputDecoration(labelText: 'Tipo nodo'),
                items: const [
                  DropdownMenuItem(
                    value: 'room',
                    child: Text('Sala (area circolare)'),
                  ),
                  DropdownMenuItem(
                    value: 'entrance',
                    child: Text('Ingresso / Atrio'),
                  ),
                  DropdownMenuItem(
                    value: 'stairs',
                    child: Text('Scale / Scalone'),
                  ),
                  DropdownMenuItem(
                    value: 'elevator',
                    child: Text('Ascensore (accessibile)'),
                  ),
                ],
                onChanged: (v) => setDlg(() => nodeType = v ?? 'room'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: labelCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Nome (es. Sala 11 · Farnese)',
                ),
              ),
              if (nodeType == 'room') ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Text('Raggio area', style: TextStyle(fontSize: 12.5)),
                    Expanded(
                      child: Slider(
                        value: radius,
                        min: 0.02,
                        max: 0.15,
                        onChanged: (v) => setDlg(() => radius = v),
                      ),
                    ),
                    Text(
                      '${(radius * 100).round()}%',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annulla'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Salva nodo'),
            ),
          ],
        ),
      ),
    );
    final label = labelCtrl.text.trim();
    labelCtrl.dispose();
    if (ok != true || label.isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      final created = await context.read<MuseumRepository>().createMapNode(
        floor: _floor,
        label: label,
        nodeType: nodeType,
        x: nx,
        y: ny,
        radius: radius,
      );
      if (!mounted) return;
      setState(() {
        _nodes = [..._nodes, created];
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack('Errore creazione nodo: $e');
    }
  }

  Future<void> _createEdge({
    required int fromNodeId,
    required int toNodeId,
    required double weight,
    required bool requiresStairs,
  }) async {
    setState(() => _busy = true);
    try {
      final created = await context.read<MuseumRepository>().createMapEdge(
        fromNodeId: fromNodeId,
        toNodeId: toNodeId,
        weight: weight,
        requiresStairs: requiresStairs,
      );
      if (!mounted) return;
      setState(() {
        _edges = [..._edges, created];
        _busy = false;
      });
      _snack('Collegamento salvato.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack('Errore collegamento: $e');
    }
  }

  Future<void> _deleteNode(MapNode node) async {
    setState(() => _busy = true);
    try {
      await context.read<MuseumRepository>().deleteMapNode(node.id);
      if (!mounted) return;
      setState(() {
        _nodes = _nodes.where((n) => n.id != node.id).toList(growable: false);
        _edges = _edges
            .where((e) => e.fromNodeId != node.id && e.toNodeId != node.id)
            .toList(growable: false);
        _busy = false;
      });
      _snack('Nodo "${node.label}" eliminato.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack('Errore eliminazione nodo: $e');
    }
  }

  Future<void> _deleteEdge(MapEdge edge) async {
    setState(() => _busy = true);
    try {
      await context.read<MuseumRepository>().deleteMapEdge(edge.id);
      if (!mounted) return;
      setState(() {
        _edges = _edges.where((e) => e.id != edge.id).toList(growable: false);
        _busy = false;
      });
      _snack('Collegamento eliminato.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack('Errore eliminazione arco: $e');
    }
  }

  Future<void> _promptCrossFloorLink() async {
    final currentVerticals = _nodes
        .where(
          (n) =>
              n.floor == _floor &&
              (n.nodeType == 'stairs' || n.nodeType == 'elevator'),
        )
        .toList();
    final otherVerticals = _nodes
        .where(
          (n) =>
              n.floor != _floor &&
              (n.nodeType == 'stairs' || n.nodeType == 'elevator'),
        )
        .toList();
    if (currentVerticals.isEmpty || otherVerticals.isEmpty) {
      _snack(
        'Aggiungi almeno un nodo Scale o Ascensore su questo piano e su un altro piano.',
      );
      return;
    }
    var fromId = currentVerticals.first.id;
    var toId = otherVerticals.first.id;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text(
            'Collega tra piani diversi',
            style: TextStyle(fontSize: 16),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int>(
                initialValue: fromId,
                decoration: InputDecoration(labelText: 'Da piano $_floor'),
                items: [
                  for (final n in currentVerticals)
                    DropdownMenuItem(
                      value: n.id,
                      child: Text('${n.label} (${n.nodeType})'),
                    ),
                ],
                onChanged: (v) => setDlg(() => fromId = v ?? fromId),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<int>(
                initialValue: toId,
                decoration: const InputDecoration(
                  labelText: 'A nodo su altro piano',
                ),
                items: [
                  for (final n in otherVerticals)
                    DropdownMenuItem(
                      value: n.id,
                      child: Text(
                        'Liv. ${n.floor} · ${n.label} (${n.nodeType})',
                      ),
                    ),
                ],
                onChanged: (v) => setDlg(() => toId = v ?? toId),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annulla'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Collega'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final a = _nodes.firstWhere((n) => n.id == fromId);
    final b = _nodes.firstWhere((n) => n.id == toId);
    final isStairs = a.nodeType == 'stairs' || b.nodeType == 'stairs';
    await _createEdge(
      fromNodeId: fromId,
      toNodeId: toId,
      weight: isStairs ? 35.0 : 25.0,
      requiresStairs: isStairs,
    );
  }

  Future<void> _seedFromCatalog() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final graph = await context.read<MuseumRepository>().seedMapFromCatalog();
      if (!mounted) return;
      setState(() {
        _nodes = graph.nodes;
        _edges = graph.edges;
        _busy = false;
      });
      _snack(
        'Pre-caricati ${graph.nodes.length} nodi e ${graph.edges.length} collegamenti dal catalogo.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack('Errore pre-caricamento: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isUffizi = widget.museumId == 'uffizi';
    final floorNodes = _nodes
        .where((n) => n.floor == _floor)
        .toList(growable: false);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Editor Mappa & Nodi'),
        actions: [
          IconButton(
            tooltip: 'Pre-carica da catalogo',
            onPressed: _busy ? null : _seedFromCatalog,
            icon: const Icon(Icons.auto_fix_high_outlined),
          ),
          IconButton(
            tooltip: 'Collega ad altro piano',
            onPressed: _promptCrossFloorLink,
            icon: const Icon(Icons.elevator_outlined),
          ),
          IconButton(
            tooltip: 'Zoom +',
            onPressed: () => _zoomBy(1.4),
            icon: const Icon(Icons.zoom_in),
          ),
          IconButton(
            tooltip: 'Zoom -',
            onPressed: () => _zoomBy(1 / 1.4),
            icon: const Icon(Icons.zoom_out),
          ),
          IconButton(
            tooltip: 'Reset zoom',
            onPressed: () => _txCtrl.value = Matrix4.identity(),
            icon: const Icon(Icons.center_focus_strong),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              children: [
                SegmentedButton<int>(
                  segments: isUffizi
                      ? const [
                          ButtonSegment(value: 2, label: Text('2° Piano')),
                          ButtonSegment(value: 1, label: Text('1° Piano')),
                        ]
                      : const [
                          ButtonSegment(value: -1, label: Text('Liv. -1')),
                          ButtonSegment(value: 0, label: Text('Liv. 0')),
                          ButtonSegment(value: 1, label: Text('Liv. 1')),
                          ButtonSegment(value: 2, label: Text('Liv. 2')),
                        ],
                  selected: {_floor},
                  onSelectionChanged: (s) => setState(() {
                    _floor = s.first;
                    _selectedFromNodeId = null;
                    _txCtrl.value = Matrix4.identity();
                  }),
                ),
                SegmentedButton<_MapEditMode>(
                  segments: const [
                    ButtonSegment(
                      value: _MapEditMode.addNode,
                      icon: Icon(Icons.add_circle_outline, size: 16),
                      label: Text('Aggiungi'),
                    ),
                    ButtonSegment(
                      value: _MapEditMode.linkNodes,
                      icon: Icon(Icons.timeline, size: 16),
                      label: Text('Collega'),
                    ),
                    ButtonSegment(
                      value: _MapEditMode.deleteItem,
                      icon: Icon(Icons.delete_outline, size: 16),
                      label: Text('Elimina'),
                    ),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (s) => setState(() {
                    _mode = s.first;
                    _selectedFromNodeId = null;
                  }),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Text(switch (_mode) {
              _MapEditMode.addNode =>
                'Tocca un punto sulla planimetria per creare una Sala, Ingresso, Scale o Ascensore (${floorNodes.length} nodi su questo piano).',
              _MapEditMode.linkNodes =>
                _selectedFromNodeId == null
                    ? 'Tocca il primo nodo e poi il secondo per collegarli (o usa l\'icona Ascensore in alto per collegare tra piani).'
                    : 'Ora tocca il nodo di destinazione per completare il collegamento.',
              _MapEditMode.deleteItem => 'Tocca un nodo o il punto medio di un collegamento per eliminarlo.',
            }, style: const TextStyle(fontSize: 12, color: MuseumTheme.mutedInk)),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : Center(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: AspectRatio(
                        aspectRatio: _floorAspectRatio(),
                        child: LayoutBuilder(
                          builder: (_, box) {
                            final w = box.maxWidth;
                            final h = box.maxHeight;
                            return ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: InteractiveViewer(
                                transformationController: _txCtrl,
                                minScale: 1.0,
                                maxScale: 4.0,
                                child: GestureDetector(
                                  onTapDown: (d) {
                                    final nx = (d.localPosition.dx / w).clamp(
                                      0.01,
                                      0.99,
                                    );
                                    final ny = (d.localPosition.dy / h).clamp(
                                      0.01,
                                      0.99,
                                    );
                                    _handleMapTap(nx, ny);
                                  },
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      Image.asset(
                                        _floorAsset(),
                                        fit: BoxFit.fill,
                                      ),
                                      CustomPaint(
                                        painter: _MapGraphPainter(
                                          nodes: _nodes,
                                          edges: _edges,
                                          floor: _floor,
                                          selectedNodeId: _selectedFromNodeId,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _MapGraphPainter extends CustomPainter {
  final List<MapNode> nodes;
  final List<MapEdge> edges;
  final int floor;
  final int? selectedNodeId;

  _MapGraphPainter({
    required this.nodes,
    required this.edges,
    required this.floor,
    required this.selectedNodeId,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final byId = {for (final n in nodes) n.id: n};

    // 1. Disegna archi sullo stesso piano
    for (final e in edges) {
      final a = byId[e.fromNodeId];
      final b = byId[e.toNodeId];
      if (a == null || b == null || a.floor != floor || b.floor != floor)
        continue;
      final p1 = Offset(a.x * size.width, a.y * size.height);
      final p2 = Offset(b.x * size.width, b.y * size.height);
      final paint = Paint()
        ..color = e.requiresStairs
            ? const Color(0xFFE65100)
            : const Color(0xFF1565C0)
        ..strokeWidth = 2.4;
      canvas.drawLine(p1, p2, paint);
    }

    // 2. Disegna nodi del piano corrente
    for (final n in nodes.where((n) => n.floor == floor)) {
      final center = Offset(n.x * size.width, n.y * size.height);
      final isSelected = n.id == selectedNodeId;
      final color = switch (n.nodeType) {
        'entrance' => const Color(0xFF2E7D32),
        'stairs' => const Color(0xFFE65100),
        'elevator' => const Color(0xFF1565C0),
        _ => const Color(0xFF9B2B23),
      };

      if (n.nodeType == 'room') {
        final rPx = n.radius * size.width;
        canvas.drawCircle(
          center,
          rPx,
          Paint()..color = color.withValues(alpha: isSelected ? 0.28 : 0.14),
        );
        canvas.drawCircle(
          center,
          rPx,
          Paint()
            ..color = color.withValues(alpha: 0.7)
            ..style = PaintingStyle.stroke
            ..strokeWidth = isSelected ? 2.4 : 1.2,
        );
      }

      canvas.drawCircle(center, isSelected ? 8 : 6, Paint()..color = color);
      canvas.drawCircle(
        center,
        isSelected ? 8 : 6,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );

      final tp = TextPainter(
        text: TextSpan(
          text: n.label,
          style: const TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: Colors.black87,
            backgroundColor: Color(0xCCFFFFFF),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: 120);
      tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy + 8));
    }
  }

  @override
  bool shouldRepaint(covariant _MapGraphPainter old) =>
      old.nodes != nodes ||
      old.edges != edges ||
      old.floor != floor ||
      old.selectedNodeId != selectedNodeId;
}
