"""Composition root for curator HTTP endpoints.

The public import path stays stable (app.routers.curator.router), while each
business capability is implemented in a focused module. This keeps the FastAPI
application wiring simple and avoids a single, multi-purpose router file.

httpx and _fetch_wikipedia_extract remain re-exported for compatibility with
existing integration tests and their patch targets.
"""

import httpx  # Re-exported to preserve the established test patch path.

from fastapi import APIRouter

from .curator_artworks import _fetch_wikipedia_extract, router as artworks_router
from .curator_insights import router as insights_router
from .curator_map import router as map_router
from .curator_opendata import router as opendata_router

router = APIRouter(tags=["curator"])

# Keep related endpoints grouped by capability rather than by URL prefix.
router.include_router(artworks_router)
router.include_router(insights_router)
router.include_router(opendata_router)
router.include_router(map_router)
