# Widget architecture

This directory contains UI components grouped by the visitor or curator workflow they support.

## Feature areas

- `assistant/`: the global conversational assistant.
- `catalog/`: catalogue cards, search and floor filters, the visitor home sections, and catalogue-related sheets.
- `common/`: small components shared across features, such as artwork photos, availability badges and Markdown rendering.
- `curator/`: dashboard panels, Open Data import and management reports.
- `route_map/`: map markers, route overlays, search panels and room-detail sheets.
- `tour_player/`: narration views, player controls, stop selection and tour confirmation.

## State and dependency boundaries

A useful rule when adding a widget is to decide which layer owns the state:

1. **Screens** coordinate a user journey. They select the active museum, load data, own navigation and connect providers/repositories.
2. **Feature widgets** present a part of that journey. Prefer immutable inputs and callbacks so the parent remains the single source of truth.
3. **Common widgets** contain presentation that is genuinely shared. They should not depend on feature-specific screens.
4. **Providers and repositories** own application state and data access. UI components should not duplicate HTTP details or persistence rules.

A widget may keep short-lived presentation state (for example, whether a local panel is expanded). It should not create a second owner for domain state such as the active tour, selected artwork IDs or the current museum.

## Dependency direction

Feature folders may reuse `common/` components. Keep dependencies between feature folders to a minimum; move a component to `common/` only when it is truly reusable, not merely because two files happen to import it.

When adding a file, update imports in both `lib/` and `test/`. Tests should import the same feature path as the application so folder moves remain visible to the compiler.
