"""Punto di composizione delle API del curatore. Riunisce router separati per opere, analisi, planimetria e importazione Open Data, mantenendo stabile il percorso pubblico.

Confini del modulo: le operazioni specifiche restano qui; autenticazione, accesso ai dati
ed elaborazione condivisa sono delegate ai componenti comuni quando disponibili.
"""

import httpx  # Riesportato per mantenere compatibile il punto di patch dei test.

from fastapi import APIRouter

from .curator_artworks import _fetch_wikipedia_extract, router as artworks_router
from .curator_insights import router as insights_router
from .curator_map import router as map_router
from .curator_opendata import router as opendata_router

router = APIRouter(tags=["curator"])

# Raggruppa gli endpoint per responsabilità funzionale, non per prefisso URL.
router.include_router(artworks_router)
router.include_router(insights_router)
router.include_router(opendata_router)
router.include_router(map_router)
