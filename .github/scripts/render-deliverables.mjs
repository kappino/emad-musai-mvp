import fs from 'node:fs/promises';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { chromium } from 'playwright';
import { PDFDocument } from 'pdf-lib';

const jobs = [
  {
    source: 'docs/lean_canvas.html',
    target: 'deliverables/CrescenzoEsposito_LeanCanvas.pdf',
    expectedPages: 1,
  },
  {
    source: 'docs/pitch_deck.html',
    target: 'deliverables/CrescenzoEsposito_PitchDeck.pdf',
    expectedPages: 10,
  },
];

await fs.mkdir('deliverables', { recursive: true });
const browser = await chromium.launch({ headless: true });
try {
  for (const job of jobs) {
    const page = await browser.newPage({
      viewport: { width: 1600, height: 1000 },
      deviceScaleFactor: 1,
    });
    await page.goto(pathToFileURL(resolve(job.source)).href, { waitUntil: 'load' });
    await page.emulateMedia({ media: 'print' });
    await page.evaluate(() => document.fonts.ready.then(() => true));
    await page.pdf({
      path: resolve(job.target),
      printBackground: true,
      preferCSSPageSize: true,
    });
    await page.close();

    const document = await PDFDocument.load(await fs.readFile(job.target));
    const actualPages = document.getPageCount();
    if (actualPages !== job.expectedPages) {
      throw new Error(
        job.target + ': attese ' + job.expectedPages + ' pagine, ottenute ' + actualPages,
      );
    }
    const stats = await fs.stat(job.target);
    if (stats.size < 1000) {
      throw new Error(job.target + ': PDF troppo piccolo (' + stats.size + ' byte)');
    }
    process.stdout.write(job.target + ': ' + actualPages + ' pagine, ' + stats.size + ' byte\n');
  }

  // Pubblica gli stessi materiali anche nella directory statica della landing.
  // Il Pitch Deck usa ../screenshots: dalla pagina /documents/ il percorso
  // risolve quindi nella cartella /screenshots servita dalla landing.
  const publicDocumentsDir = 'mvp/landing/documents';
  const publicScreenshotsDir = 'mvp/landing/screenshots';
  await fs.mkdir(publicDocumentsDir, { recursive: true });
  await fs.mkdir(publicScreenshotsDir, { recursive: true });

  for (const name of ['lean_canvas.html', 'pitch_deck.html']) {
    await fs.copyFile(resolve('docs', name), resolve(publicDocumentsDir, name));
  }

  for (const job of jobs) {
    const filename = job.target.split('/').pop();
    await fs.copyFile(resolve(job.target), resolve(publicDocumentsDir, filename));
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
} finally {
  await browser.close();
}
