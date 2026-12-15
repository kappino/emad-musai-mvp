# Backend architecture and contribution guide

MusAI's backend is a FastAPI application with SQLite persistence and pluggable
LLM providers. The HTTP layer is organized by business capability so that a
new contributor can find an endpoint without reading one large router module.

## Request flow

    HTTP request
        |
        v
    FastAPI router (validation, authentication, HTTP status)
        |
        +----> SQLite access through app.database.get_db()
        |
        +----> Domain algorithms (for example app.routing)
        |
        +----> External integrations (LLM providers, Wikidata, Wikipedia)
        |
        v
    Pydantic response model

The current MVP still performs some SQL orchestration inside route handlers.
The modularization in this PR establishes clear HTTP/domain-capability
boundaries first; moving all persistence logic into repositories and all
business workflows into dedicated services is a separate, test-driven step.
That avoids changing transaction boundaries and API behavior during a
structural refactor.

## Curator capabilities

| Module | Responsibility |
|---|---|
| routers/curator.py | Composition root; exports the stable router used by main.py. |
| routers/curator_artworks.py | Artwork CRUD, availability updates, Wikipedia grounding, AI draft generation. |
| routers/curator_insights.py | Visitor questions, knowledge-gap summaries, curator reports, LLM metrics. |
| routers/curator_opendata.py | Wikidata discovery, QID validation, duplicate checks, controlled import. |
| routers/curator_map.py | Map graph reads and curator-managed node/edge operations. |

Each module has one primary reason to change. The composition root only wires
routers together and keeps the existing application import path stable.

## Design rules

1. **Single Responsibility:** add an endpoint to the module that owns its
   business capability. Do not grow a catch-all router.
2. **Dependency direction:** route modules may depend on shared infrastructure
   (database, deps, schemas, security) and domain algorithms; avoid importing
   another router to reuse its implementation.
3. **Transactions:** use the get_db() context manager for database work. It
   commits on success, rolls back on exceptions, and always closes the
   connection. Keep a multi-step write inside one context.
4. **Tenant isolation:** authenticate curator-only operations and validate
   curator.assert_museum(...) against every museum or record identifier
   supplied by a client before exposing or mutating tenant data.
5. **External services:** keep network calls asynchronous in async handlers,
   set explicit timeouts, validate external identifiers, and translate
   provider failures into stable HTTP errors. Never expose provider credentials.
6. **Validation and contracts:** use Pydantic request/response models; do not
   return raw database rows from public APIs.
7. **Reuse:** put a rule in one helper when multiple call sites must enforce
   the same invariant. For example, Wikidata QID normalization is shared by
   preview and import, so the two workflows cannot silently accept different
   identifier formats.
8. **Tests before optimization:** preserve endpoint contracts with the backend
   unittest suite. Add regression tests for observable behavior before
   changing SQL, caching, network concurrency, or route-planning algorithms.

## Checks

From mvp/backend-fastapi:

    python -m unittest discover -s tests -v

From mvp/frontend-flutter:

    flutter analyze --no-fatal-infos
    flutter test

The frontend is intentionally unchanged by this backend-focused refactor.
Its largest screens and repositories should be decomposed in separate,
behavior-preserving changes with widget tests around navigation and state.
