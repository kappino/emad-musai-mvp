-- Dataset dimostrativo reale: MANN — Museo Archeologico Nazionale di Napoli (PostgreSQL / Supabase)
-- Eseguire nello SQL Editor di Supabase DOPO supabase_setup.sql.

insert into public.artworks (
    code, title, artist, period, floor, floor_label, room, room_order,
    map_x, map_y, status, status_note, summary, description, image_url, updated_at
) values
(
    'MANN-6001',
    'Ercole Farnese',
    'Glicone di Atene (da Lisippo)',
    'III sec. d.C. (originale IV sec. a.C.)',
    0, 'Livello 0', 'Sala 11 · Collezione Farnese', 11,
    0.915, 0.770, 'exhibited', '',
    'Statua colossale in marmo alta 3,17 metri raffigurante Ercole stanco dopo le dodici fatiche.',
    'Rinvenuto nel 1546 nelle Terme di Caracalla a Roma, l''Ercole Farnese è una copia marmorea firmata da Glicone di Atene da un originale bronzeo di Lisippo. L''eroe si appoggia pesantemente alla clava avvolta dalla pelle del leone Nemeo, mostrando la fatica umana più che il trionfo. Dietro la schiena, nella mano destra, stringe i pomi d''oro delle Esperidi, simbolo dell''ultima fatica compiuta.',
    'https://upload.wikimedia.org/wikipedia/commons/thumb/3/3e/Farnese_Hercules_MAN_Napoli_Inv6001_n01.jpg/480px-Farnese_Hercules_MAN_Napoli_Inv6001_n01.jpg',
    '2026-12-09T10:00:00+00:00'
),
(
    'MANN-6374',
    'Atlante Farnese',
    'Scultore romano (copia da originale ellenistico)',
    'II sec. d.C.',
    0, 'Livello 0', 'Sala 1 · Collezione Farnese', 1,
    0.665, 0.775, 'exhibited', '',
    'Celebre scultura del titano Atlante che sorregge il più antico globo celeste scolpito giunto fino a noi.',
    'L''Atlante Farnese raffigura il titano inginocchiato sotto il peso della volta celeste. Il globo, del diametro di circa 65 cm, riporta in bassorilievo oltre 40 costellazioni secondo il catalogo astronomico di Ipparco di Nicea, costituendo una testimonianza unica della scienza astronomica antica.',
    'https://upload.wikimedia.org/wikipedia/commons/thumb/5/5d/MANNapoli_6374_Farnese_Atlas.jpg/480px-MANNapoli_6374_Farnese_Atlas.jpg',
    '2026-12-09T10:00:00+00:00'
),
(
    'MANN-6033',
    'Busto di Caracalla',
    'Bottega imperiale romana',
    '212–217 d.C.',
    0, 'Livello 0', 'Sala 5 · Collezione Farnese', 5,
    0.740, 0.880, 'on_loan', 'In prestito temporaneo al Musée du Louvre (Parigi) fino al 15 marzo 2027.',
    'Uno dei ritratti più espressivi dell''arte romana, celebre per lo sguardo corrucciato dell''imperatore.',
    'Il busto ritrae l''imperatore Marco Aurelio Severo Antonino, noto come Caracalla, con la testa bruscamente ruotata verso sinistra e la fronte aggrottata. L''intenso realismo psicologico segna la rottura con la compostezza classica della ritrattistica antonina, trasmettendo energia militare e tensione.',
    'https://upload.wikimedia.org/wikipedia/commons/thumb/c/c8/Caracalla_MAN_Napoli_Inv6033_n01.jpg/480px-Caracalla_MAN_Napoli_Inv6033_n01.jpg',
    '2026-12-09T10:00:00+00:00'
),
(
    'MANN-6020',
    'Venere Callipigia',
    'Scultore romano (da originale ellenistico)',
    'I–II sec. d.C.',
    0, 'Livello 0', 'Sala 25 · Collezione Farnese', 25,
    0.740, 0.430, 'exhibited', '',
    'Statua marmorea di Afrodite che solleva il peplo volgendosi a osservare il proprio riflesso.',
    'Proveniente dalla collezione Farnese a Roma, la Venere Callipigia (letteralmente "dalle belle natiche") cattura un gesto giocoso e dinamico della dea. La torsione del busto e il panneggio leggero ne fanno uno dei vertici della grazia ellenistica, molto ammirato nel Settecento e nell''Ottocento.',
    'https://upload.wikimedia.org/wikipedia/commons/thumb/6/60/Venere_callipigia_MAN_Napoli_Inv6020_n02.jpg/480px-Venere_callipigia_MAN_Napoli_Inv6020_n02.jpg',
    '2026-12-09T10:00:00+00:00'
),
(
    'MANN-6009',
    'Gruppo dei Tirannicidi',
    'Copia romana da Crizio e Nesiote',
    'II sec. d.C. (originale 477 a.C.)',
    0, 'Livello 0', 'Sala 12 · Collezione Farnese', 12,
    0.915, 0.705, 'exhibited', '',
    'Armodio e Aristogitone, simbolo della nascita della democrazia ateniese contro la tirannide.',
    'Il gruppo scultoreo raffigura i due cittadini ateniesi Armodio (giovane, col braccio alzato) e Aristogitone (maturo, col mantello sul braccio) nell''atto di colpire il tiranno Ipparco. L''originale in bronzo era esposto nell''Agorà di Atene come monumento civico alla libertà.',
    'https://upload.wikimedia.org/wikipedia/commons/thumb/2/22/Harmodios_and_Aristogeiton_MAN_Napoli_Inv6009_6010_n01.jpg/480px-Harmodios_and_Aristogeiton_MAN_Napoli_Inv6009_6010_n01.jpg',
    '2026-12-09T10:00:00+00:00'
),
(
    'MANN-6011',
    'Doriforo (Portatore di lancia)',
    'Copia romana da Policleto',
    'I sec. a.C. (originale 450 a.C.)',
    0, 'Livello 0', 'Sala 33 · Campania Romana', 33,
    0.245, 0.880, 'exhibited', '',
    'L''incarnazione del Canone di Policleto: equilibrio perfetto tra tensione e riposo (chiasmo).',
    'Rinvenuto nella Palestra Sannitica di Pompei, il Doriforo è la copia marmorea meglio conservata del celebre bronzo di Policleto. La statua traduce in forma visibile le proporzioni matematiche del corpo umano ideale attraverso la ponderazione chiastica tra arti portanti e arti flessi.',
    'https://upload.wikimedia.org/wikipedia/commons/thumb/e/ec/Doryphoros_MAN_Napoli_Inv6011-2.jpg/480px-Doryphoros_MAN_Napoli_Inv6011-2.jpg',
    '2026-12-09T10:00:00+00:00'
),
(
    'MANN-6002',
    'Toro Farnese',
    'Apollonio e Taurisco di Tralle (copia severiana)',
    'III sec. d.C.',
    0, 'Livello 0', 'Sala 16 · Collezione Farnese', 16,
    0.915, 0.420, 'exhibited', '',
    'Il più grande gruppo scultoreo ricavato da un unico blocco di marmo dell''antichità classica.',
    'Alto 3,70 metri e pesante circa 24 tonnellate, raffigura il supplizio di Dirce, legata alle corna di un toro infuriato dai gemelli Anfione e Zeto per vendicare la madre Antiope. Scoperto nelle Terme di Caracalla, unisce drammaticità teatrale e virtuosismo tecnico ellenistico.',
    'https://upload.wikimedia.org/wikipedia/commons/thumb/1/10/Farnese_Bull_MAN_Napoli_Inv6002_n01.jpg/480px-Farnese_Bull_MAN_Napoli_Inv6002_n01.jpg',
    '2026-12-09T10:00:00+00:00'
),
(
    'MANN-9991',
    'Mosaico Cave Canem',
    'Bottega pompeiana',
    'I sec. d.C.',
    1, 'Livello 1', 'Sala 58 · Mosaici', 58,
    0.355, 0.340, 'exhibited', '',
    'Il celebre mosaico pavimentale con cane da guardia all''ingresso della Casa del Poeta Tragico.',
    'Realizzato con tessere bianche e nere, il mosaico accoglieva gli ospiti nel vestibolo della Casa del Poeta Tragico a Pompei con l''avvertimento "CAVE CANEM" ("Attenti al cane"). È uno degli esempi più noti della vita quotidiana e dell''ironia domestica romana.',
    'https://upload.wikimedia.org/wikipedia/commons/thumb/a/a1/Pompeii_Cave_Canem.jpg/480px-Pompeii_Cave_Canem.jpg',
    '2026-12-09T10:00:00+00:00'
),
(
    'MANN-10020',
    'Mosaico di Alessandro (Battaglia di Isso)',
    'Bottega ellenistica (da Filosseno di Eretria)',
    'Fine II sec. a.C.',
    1, 'Livello 1', 'Sala 61 · Mosaici', 61,
    0.160, 0.340, 'exhibited', '',
    'Capolavoro musivo di oltre 1,5 milioni di tessere raffigurante lo scontro tra Alessandro Magno e Dario III.',
    'Scoperto nel 1831 nella Casa del Fauno a Pompei, il mosaico (5,82 x 3,13 m) è realizzato in opus vermiculatum con minuscole tessere di 2–3 mm. Mostra il momento culminante della battaglia tra Alessandro Magno, a capo scoperto sulla sinistra, e il re persiano Dario III sul carro da guerra, colto nello sguardo attonito della ritirata.',
    'https://upload.wikimedia.org/wikipedia/commons/thumb/e/e1/Alexander_the_Great_mosaic_%28cropped%29.jpg/480px-Alexander_the_Great_mosaic_%28cropped%29.jpg',
    '2026-12-09T10:00:00+00:00'
),
(
    'MANN-9084',
    'Ritratto di fanciulla con stilo (cosiddetta Saffo)',
    'Pittore pompeiano',
    '55–79 d.C.',
    2, 'Livello 2', 'Sala 78 · Affreschi', 78,
    0.930, 0.680, 'exhibited', '',
    'Celebre affresco pompeiano di una giovane donna colta con tavolette cerate e stilo.',
    'Proveniente dall''Insula Occidentalis di Pompei, il tondo affrescato ritrae una giovane donna borghese con reticella d''oro tra i capelli, orecchini pendenti, tavolette cerate nella mano sinistra e lo stilo appoggiato pensosamente alle labbra. Sottolinea il prestigio sociale dell''alfabetizzazione femminile a Pompei.',
    'https://upload.wikimedia.org/wikipedia/commons/thumb/0/02/Pompeii_-_Sappho_-_MAN.jpg/480px-Pompeii_-_Sappho_-_MAN.jpg',
    '2026-12-09T10:00:00+00:00'
),
(
    'MANN-5626',
    'Corridori della Villa dei Papiri',
    'Fonderia greco-romana',
    'I sec. a.C.',
    2, 'Livello 2', 'Sala 117 · Villa dei Papiri', 117,
    0.175, 0.160, 'exhibited', '',
    'Coppia di statue bronzee di giovani atleti colti nell''istante prima dello scatto di partenza.',
    'Rinvenuti nel peristilio rettangolare della Villa dei Papiri a Ercolano, i due Corridori in bronzo con occhi intarsiati in pasta vitrea e pietra catturano la tensione muscolare del momento immediatamente precedente alla corsa, con i corpi protesi in avanti e lo sguardo concentrato.',
    'https://upload.wikimedia.org/wikipedia/commons/thumb/4/45/Corridori_MAN_Napoli_Inv5626_5627_n01.jpg/480px-Corridori_MAN_Napoli_Inv5626_5627_n01.jpg',
    '2026-12-09T10:00:00+00:00'
),
(
    'MANN-27611',
    'Tazza Farnese',
    'Bottega reale alessandrina',
    'II–I sec. a.C.',
    0, 'Livello 0', 'Sala 10 · Gemme Farnese', 10,
    0.945, 0.895, 'restoration', 'In laboratorio di restauro conservativo: riapertura prevista a gennaio 2027.',
    'Il più grande cammeo in agata sardonica dell''antichità, con allegoria della fertilità del Nilo.',
    'Coppa libatoria del diametro di 20 cm ricavata da un unico blocco di agata sardonica a quattro strati cromatici. All''interno raffigura un''allegoria tolemaica legata alle piene del Nilo, mentre all''esterno reca una spettacolare testa di Medusa (Gorgoneion). Appartenne a Federico II, Lorenzo il Magnifico e alla famiglia Farnese.',
    'https://upload.wikimedia.org/wikipedia/commons/thumb/7/7c/Tazza_Farnese_MAN_Napoli_Inv27611_n01.jpg/480px-Tazza_Farnese_MAN_Napoli_Inv27611_n01.jpg',
    '2026-12-09T10:00:00+00:00'
)
on conflict (code) do nothing;

-- Seed domande iniziali per la Dashboard Dubbi (lookup per code così non dipende dagli ID)
insert into public.visitor_questions (
    artwork_id, question, answer, language, tone, llm_provider, llm_model, latency_ms, created_at
)
select a.id, v.question, v.answer, v.language, v.tone, 'seed', 'seed', 0, v.created_at::timestamptz
from (values
  ('MANN-6001', 'Cosa tiene nascosto Ercole dietro la schiena?', 'Nella mano destra dietro la schiena stringe i pomi d''oro delle Esperidi, trofeo dell''ultima delle sue dodici fatiche.', 'it', 'standard', '2026-12-08T14:15:00+00:00'),
  ('MANN-6001', 'Why does Hercules look so tired instead of victorious?', 'Lysippos chose to portray the human exhaustion after completing the Twelve Labors rather than triumph, leaning heavily on his club.', 'en', 'standard', '2026-12-08T15:02:00+00:00'),
  ('MANN-10020', 'Quante tessere ci sono nel Mosaico di Alessandro e quanto è grande?', 'Il mosaico misura 5,82 x 3,13 metri ed è composto da oltre 1,5 milioni di minuscole tessere di circa 2-3 millimetri.', 'it', 'standard', '2026-12-08T16:10:00+00:00'),
  ('MANN-10020', 'Dove si trova Dario III nel mosaico?', 'Dario III è sul carro da guerra nella parte destra del mosaico, raffigurato mentre si volge indietro verso Alessandro Magno durante la ritirata.', 'it', 'kids', '2026-12-08T16:40:00+00:00'),
  ('MANN-6033', 'Perché il Busto di Caracalla non è in sala oggi?', 'Il Busto di Caracalla risulta attualmente in prestito temporaneo al Musée du Louvre di Parigi fino al 15 marzo 2027.', 'it', 'standard', '2026-12-09T09:12:00+00:00')
) as v(code, question, answer, language, tone, created_at)
join public.artworks a on a.code = v.code;
