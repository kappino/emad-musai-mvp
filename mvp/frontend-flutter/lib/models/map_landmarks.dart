/// Modulo: undefined
///
/// Separazione delle responsabilità: la UI consuma modelli e servizi condivisi;
/// le regole di dominio e le chiamate al backend restano nei rispettivi livelli.


/// Punti di partenza (scale, ingressi, atrii) usati sulla planimetria interattiva.
class StartLandmark {
  final String id;
  final String label;
  final int floor;
  final double x;
  final double y;

  const StartLandmark(this.id, this.label, this.floor, this.x, this.y);
}

const List<StartLandmark> mannLandmarks = [
  StartLandmark('entrance', 'Ingresso (Livello 0)', 0, 0.145, 0.91),
  StartLandmark('atrio', 'Atrio Centrale (Livello 0)', 0, 0.495, 0.64),
  StartLandmark('stairs_1', 'Scalone (Livello 1 · Mosaici)', 1, 0.48, 0.62),
  StartLandmark(
    'meridiana',
    'Salone della Meridiana (Livello 2)',
    2,
    0.50,
    0.50,
  ),
];

const List<StartLandmark> uffiziLandmarks = [
  StartLandmark(
    'uff_start',
    'Scalone Granducale · Inizio (2° Piano)',
    2,
    0.272,
    0.140,
  ),
  StartLandmark(
    'uff_arno',
    'Corridoio di Mezzogiorno (2° Piano)',
    2,
    0.940,
    0.440,
  ),
  StartLandmark(
    'uff_buon',
    'Scalone Buontalenti · Arrivo (1° Piano)',
    1,
    0.605,
    0.790,
  ),
  StartLandmark('uff_lanzi', 'Scalone dei Lanzi (1° Piano)', 1, 0.138, 0.790),
];

/// Coordinate normalizzate (0..1) dello scalone/ascensore di cambio piano per ciascun livello.
({double x, double y, String label}) floorTransitionFor({
  required bool isUffizi,
  required int floor,
}) {
  if (isUffizi) {
    return floor == 2
        ? (x: 0.272, y: 0.140, label: 'Scalone Granducale')
        : (x: 0.605, y: 0.790, label: 'Scalone Buontalenti');
  }
  return switch (floor) {
    0 => (x: 0.815, y: 0.375, label: 'Scalone Monumentale'),
    1 => (x: 0.480, y: 0.620, label: 'Scalone · Livello 1'),
    _ => (x: 0.500, y: 0.280, label: 'Scalone · Livello 2'),
  };
}

String shortFloorName({required bool isUffizi, required int floor}) {
  if (isUffizi) return floor == 2 ? '2° P.' : '1° P.';
  return 'Liv. $floor';
}
