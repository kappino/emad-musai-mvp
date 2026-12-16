import fs from 'node:fs/promises';
import { resolve } from 'node:path';

const publicDocumentsDir = 'mvp/landing/documents';
const publicScreenshotsDir = 'mvp/landing/screenshots';
await fs.mkdir(publicDocumentsDir, { recursive: true });
await fs.mkdir(publicScreenshotsDir, { recursive: true });

for (const name of ['lean_canvas.html', 'pitch_deck.html']) {
  await fs.copyFile(resolve('docs', name), resolve(publicDocumentsDir, name));
}

for (const name of ['CrescenzoEsposito_LeanCanvas.pdf', 'CrescenzoEsposito_PitchDeck.pdf']) {
  await fs.copyFile(resolve('deliverables', name), resolve(publicDocumentsDir, name));
}

for (const name of [
  '01-home-mann.png',
  'percorso-adattivo.png',
  '06-player-audioguida-ai.png',
  '08-curatore-dubbi.png',
]) {
  await fs.copyFile(resolve('screenshots', name), resolve(publicScreenshotsDir, name));
}

for (const name of [
  'lean_canvas.html',
  'pitch_deck.html',
  'CrescenzoEsposito_LeanCanvas.pdf',
  'CrescenzoEsposito_PitchDeck.pdf',
]) {
  const stats = await fs.stat(resolve(publicDocumentsDir, name));
  if (stats.size < 1000) {
    throw new Error('Documento pubblico mancante o incompleto: ' + name);
  }
}
process.stdout.write('Documenti statici e PDF sincronizzati senza rigenerazione.\n');
