/// Modulo: undefined
///
/// Separazione delle responsabilità: la UI consuma modelli e servizi condivisi;
/// le regole di dominio e le chiamate al backend restano nei rispettivi livelli.


class MapNode {
  final int id;
  final String museumId;
  final int floor;
  final String nodeKey;
  final String label;
  final String nodeType; // room | entrance | stairs | elevator
  final double x;
  final double y;
  final double radius;

  const MapNode({
    required this.id,
    required this.museumId,
    required this.floor,
    required this.nodeKey,
    required this.label,
    required this.nodeType,
    required this.x,
    required this.y,
    required this.radius,
  });

  factory MapNode.fromJson(Map<String, dynamic> j) => MapNode(
        id: (j['id'] as num).toInt(),
        museumId: (j['museum_id'] ?? 'mann').toString(),
        floor: (j['floor'] as num?)?.toInt() ?? 0,
        nodeKey: (j['node_key'] ?? '').toString(),
        label: (j['label'] ?? '').toString(),
        nodeType: (j['node_type'] ?? 'room').toString(),
        x: (j['x'] as num?)?.toDouble() ?? 0.5,
        y: (j['y'] as num?)?.toDouble() ?? 0.5,
        radius: (j['radius'] as num?)?.toDouble() ?? 0.05,
      );
}

class MapEdge {
  final int id;
  final String museumId;
  final int fromNodeId;
  final int toNodeId;
  final double weight;
  final bool requiresStairs;

  const MapEdge({
    required this.id,
    required this.museumId,
    required this.fromNodeId,
    required this.toNodeId,
    required this.weight,
    required this.requiresStairs,
  });

  factory MapEdge.fromJson(Map<String, dynamic> j) => MapEdge(
        id: (j['id'] as num).toInt(),
        museumId: (j['museum_id'] ?? 'mann').toString(),
        fromNodeId: (j['from_node_id'] as num).toInt(),
        toNodeId: (j['to_node_id'] as num).toInt(),
        weight: (j['weight'] as num?)?.toDouble() ?? 10.0,
        requiresStairs: j['requires_stairs'] == true,
      );
}

class MapGraph {
  final String museumId;
  final List<MapNode> nodes;
  final List<MapEdge> edges;

  const MapGraph({
    required this.museumId,
    required this.nodes,
    required this.edges,
  });

  factory MapGraph.fromJson(Map<String, dynamic> j) => MapGraph(
        museumId: (j['museum_id'] ?? 'mann').toString(),
        nodes: ((j['nodes'] as List?) ?? const [])
            .map((e) => MapNode.fromJson((e as Map).cast<String, dynamic>()))
            .toList(growable: false),
        edges: ((j['edges'] as List?) ?? const [])
            .map((e) => MapEdge.fromJson((e as Map).cast<String, dynamic>()))
            .toList(growable: false),
      );
}
