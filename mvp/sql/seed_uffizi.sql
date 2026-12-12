-- Dataset reale calibrato: Galleria degli Uffizi — Firenze (Wikidata Q51252)
-- Sale allineate alla planimetria ufficiale: 2° Piano (Ala Est -> Sud -> Ala Ovest) e 1° Piano (Tiziano & Caravaggio).

INSERT OR IGNORE INTO artworks (
    museum_id, code, title, artist, period, floor, floor_label, room, room_order,
    map_x, map_y, status, status_note, summary, description, image_url, updated_at
) VALUES
(
    'uffizi', 'UFF-8344', 'Maestà di Ognissanti', 'Giotto', '1310 ca.',
    2, '2° Piano', 'Sala A4 · Giotto, Cimabue', 4,
    0.382, 0.255, 'exhibited', '',
    'Pala d''altare monumentale che segna il passaggio dalla pittura bizantina al naturalismo moderno.',
    'Dipinta da Giotto per la chiesa di Ognissanti a Firenze, la Maestà rompe con la bidimensionalità medievale grazie a un trono gotico in prospettiva intuitiva e a volumi corporei realistici sotto i panneggi. La Madonna e il Bambino dialogano con lo sguardo dell''osservatore circondati da angeli disposti in profondità.',
    'https://upload.wikimedia.org/wikipedia/commons/thumb/3/3b/Giotto_-_Ognissanti_Madonna_-_Uffizi.jpg/500px-Giotto_-_Ognissanti_Madonna_-_Uffizi.jpg',
    '2026-12-12T10:00:00+00:00'
),
(
    'uffizi', 'UFF-878', 'Nascita di Venere', 'Sandro Botticelli', '1485 ca.',
    2, '2° Piano', 'Sala A11–A12 · Botticelli', 11,
    0.542, 0.220, 'exhibited', '',
    'Icona assoluta del Rinascimento: Venere approda a Cipro su una conchiglia sospinta da Zefiro.',
    'Realizzata a tempera su tela per la famiglia Medici, la Nascita di Venere raffigura la dea dell''amore e della bellezza appena nata dalla spuma del mare. A sinistra Zefiro abbracciato a Clori soffia il vento primaverile, mentre a destra un''Ora le porge un manto fiorito. Le linee sinuose e l''eleganza ideale ne fanno uno dei dipinti più riconoscibili al mondo.',
    'https://upload.wikimedia.org/wikipedia/commons/thumb/0/0b/Sandro_Botticelli_-_La_nascita_di_Venere_-_Google_Art_Project_-_edited.jpg/640px-Sandro_Botticelli_-_La_nascita_di_Venere_-_Google_Art_Project_-_edited.jpg',
    '2026-12-12T10:00:00+00:00'
),
(
    'uffizi', 'UFF-8360', 'Primavera', 'Sandro Botticelli', '1480 ca.',
    2, '2° Piano', 'Sala A11–A12 · Botticelli', 12,
    0.562, 0.260, 'exhibited', '',
    'Allegoria mitologica della rinascita primaverile ambientata in un boschetto con oltre 500 specie botaniche.',
    'Composta da nove figure classiche che si leggono da destra verso sinistra (Zefiro, Clori, Flora, Venere al centro con Cupido, le Tre Grazie e Mercurio), la Primavera unisce cultura neoplatonica medicea e straordinaria precisione naturalistica nei fiori e negli aranci del giardino.',
    'https://upload.wikimedia.org/wikipedia/commons/thumb/3/3c/Botticelli-primavera.jpg/640px-Botticelli-primavera.jpg',
    '2026-12-12T10:00:00+00:00'
),
(
    'uffizi', 'UFF-1618', 'Annunciazione', 'Leonardo da Vinci', '1472–1475',
    2, '2° Piano', 'Sala A35 · Leonardo da Vinci', 35,
    0.735, 0.625, 'exhibited', '',
    'Uno dei primi capolavori autonomi di Leonardo, celebre per la prospettiva aerea e il realismo delle ali.',
    'Dipinta da un Leonardo appena ventenne nella bottega del Verrocchio, l''Annunciazione mostra l''Arcangelo Gabriele con vere ali d''uccello inginocchiato in un prato fiorito davanti alla Vergine. Sullo sfondo le montagne sfumano nell''azzurro grazie alla prospettiva aerea, innovazione tecnica fondamentale del maestro.',
    'https://upload.wikimedia.org/wikipedia/commons/thumb/9/9e/Leonardo_da_Vinci_-_Annunciazione_-_Google_Art_Project.jpg/640px-Leonardo_da_Vinci_-_Annunciazione_-_Google_Art_Project.jpg',
    '2026-12-12T10:00:00+00:00'
),
(
    'uffizi', 'UFF-1594', 'Adorazione dei Magi', 'Leonardo da Vinci', '1481–1482',
    2, '2° Piano', 'Sala A35 · Leonardo da Vinci', 36,
    0.755, 0.655, 'exhibited', '',
    'Tavola incompiuta di Leonardo che rivoluziona la composizione sacra con una piramide di figure in moto.',
    'Rimasta allo stadio di abbozzo monocromo quando Leonardo partì per Milano, l''Adorazione dei Magi rivela in modo unico il processo creativo del genio: i gesti agitati della folla, la battaglia di cavalli sullo sfondo e il recente restauro dell''Opificio delle Pietre Dure rendono visibili dettagli nascosti per secoli.',
    'https://upload.wikimedia.org/wikipedia/commons/thumb/7/7d/Leonardo_da_Vinci_-_Adorazione_dei_Magi_-_Google_Art_Project.jpg/500px-Leonardo_da_Vinci_-_Adorazione_dei_Magi_-_Google_Art_Project.jpg',
    '2026-12-12T10:00:00+00:00'
),
(
    'uffizi', 'UFF-1456', 'Tondo Doni (Sacra Famiglia)', 'Michelangelo Buonarroti', '1504–1506',
    2, '2° Piano', 'Sala A38 · Raffaello e Michelangelo', 38,
    0.592, 0.625, 'exhibited', '',
    'L''unico dipinto su tavola certamente completato da Michelangelo, celebre per la torsione scultorea e i colori cangianti.',
    'Commissionato dal mercante fiorentino Agnolo Doni per le nozze con Maddalena Strozzi, il Tondo Doni racchiude la Sacra Famiglia in una spirale plastica ispirata alla scultura antica. La cornice originale in legno dorato, probabilmente disegnata dallo stesso Michelangelo, ospita cinque teste scolpite. È il punto d''arrivo cercato da moltissimi visitatori nell''Ala Ovest del 2° piano.',
    'https://upload.wikimedia.org/wikipedia/commons/thumb/e/e1/Michelangelo_Buonarroti_-_Tondo_Doni_-_Google_Art_Project.jpg/500px-Michelangelo_Buonarroti_-_Tondo_Doni_-_Google_Art_Project.jpg',
    '2026-12-12T10:00:00+00:00'
),
(
    'uffizi', 'UFF-1447', 'Madonna del Cardellino', 'Raffaello Sanzio', '1506 ca.',
    2, '2° Piano', 'Sala A38 · Raffaello e Michelangelo', 39,
    0.612, 0.660, 'exhibited', '',
    'Armonia piramidale e dolcezza leonardesca in uno dei capolavori fiorentini di Raffaello.',
    'Dipinta per le nozze di Lorenzo Nasi, mostra la Vergine con Gesù Bambino e San Giovannino che porge un cardellino, simbolo premonitore della Passione. La composizione piramidale immersa in un paesaggio limpido unisce la grazia umbra allo sfumato appreso da Leonardo.',
    'https://upload.wikimedia.org/wikipedia/commons/thumb/1/1e/Raffaello_Sanzio_-_Madonna_del_Cardellino_-_Google_Art_Project.jpg/500px-Raffaello_Sanzio_-_Madonna_del_Cardellino_-_Google_Art_Project.jpg',
    '2026-12-12T10:00:00+00:00'
),
(
    'uffizi', 'UFF-1437', 'Venere di Urbino', 'Tiziano Vecellio', '1538',
    1, '1° Piano', 'Sala D23 · Tiziano', 83,
    0.875, 0.835, 'exhibited', '',
    'Capolavoro della pittura veneta: luce calda, intimità domestica e sguardo diretto verso chi osserva.',
    'Commissionata da Guidobaldo II della Rovere, la Venere di Urbino trasporta la dea classica dentro una camera patrizia rinascimentale, con un cagnolino (simbolo di fedeltà) ai suoi piedi e due ancelle sullo sfondo. La stesura tonale del colore di Tiziano influenzerà tutta la pittura europea fino a Manet.',
    'https://upload.wikimedia.org/wikipedia/commons/thumb/b/bb/Tiziano_-_Venere_di_Urbino_-_Google_Art_Project.jpg/640px-Tiziano_-_Venere_di_Urbino_-_Google_Art_Project.jpg',
    '2026-12-12T10:00:00+00:00'
),
(
    'uffizi', 'UFF-1351', 'Medusa', 'Caravaggio', '1597–1598',
    1, '1° Piano', 'Sala E4 · Caravaggio', 90,
    0.778, 0.250, 'exhibited', '',
    'Testa recisa della Gorgone dipinta su scudo di legno convesso da parata con realismo scioccante.',
    'Commissionata dal cardinale Francesco Maria del Monte come dono per Ferdinando I de'' Medici, la Medusa di Caravaggio congela l''istante esatto della decapitazione: la bocca spalancata, lo sguardo incredulo e i serpenti guizzanti sfruttano la curvatura convessa dello scudo per un effetto tridimensionale vertiginoso.',
    'https://upload.wikimedia.org/wikipedia/commons/thumb/1/15/Caravaggio_-_Medusa_-_Google_Art_Project.jpg/500px-Caravaggio_-_Medusa_-_Google_Art_Project.jpg',
    '2026-12-12T10:00:00+00:00'
),
(
    'uffizi', 'UFF-5312', 'Bacco', 'Caravaggio', '1596–1598',
    1, '1° Piano', 'Sala E5 · Caravaggio', 91,
    0.740, 0.250, 'on_loan', 'In prestito temporaneo alla mostra Caravaggio 2026 (National Gallery, Londra) fino al 20 febbraio 2027.',
    'Giovane Bacco coronato di pampini che offre un calice di vino davanti a una natura morta di straordinaria verità.',
    'Celebre per la natura morta di frutta matura e ammaccata in primo piano e per il riflesso miniaturizzato dello stesso Caravaggio nella caraffa di vino sul tavolo, il Bacco mostra il dio antico con il realismo diretto di un ragazzo di strada romano.',
    'https://upload.wikimedia.org/wikipedia/commons/thumb/3/3c/Caravaggio_-_Bacco_-_Google_Art_Project.jpg/500px-Caravaggio_-_Bacco_-_Google_Art_Project.jpg',
    '2026-12-12T10:00:00+00:00'
);
