# Reskin QUIVO 2026 — aplicado (fundación)

Fecha: 25-dic-2026.

## Cambios hechos
- `src/app/layout.tsx`: fuente UI cambiada de IBM Plex Sans a **Outfit** (variable `--font-plex-sans` conservada para no tocar CSS). Mono sigue en IBM Plex Mono.
- `src/app/globals.css` (`@theme`): paleta actualizada a QUIVO 2026:
  - page `#f8f9fc`, ink `#101010`, ink-mute `#92939e`, rule `#e7e7ea`
  - accent (primario) `#fd9f16` (naranja), on-accent `#101010`
  - accent-2 (secundario) `#3226b5` (violeta), on-accent-2 `#ffffff`
  - radius base `8px`, radius-card `24px`, radius-pill `9999px`
- `.btn`: border-radius ahora píldora (`--radius-pill`).
- `.veh`, `.panel`, `.weeks-box`, `.recent`, `.eg-ben`, `.acc`: border-radius `--radius-card`.

## Verificación
- `pnpm typecheck` pasa.

## Pendiente (no verificado visualmente; no hay navegador disponible)
- Revisar contraste y legibilidad en pantallas reales (tablas densas, formularios).
- Ajustar componentes que usan colores hardcodeados (si los hay) para que sigan la paleta.
- Decidir si las tarjetas deben usar 24 px o un radio menor en pantallas pequeñas.
- Reskin de login, topbar y navegación secundaria (botones producto) según la guía.
- Confirmar con la contadora si el naranja/violeta son aceptables para un sistema contable.