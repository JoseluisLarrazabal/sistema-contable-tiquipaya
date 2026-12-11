# Sistema Contable SMTT

Sistema contable del Sindicato Mixto de Transportistas Tiquipaya. Next.js (App Router) + Supabase.

Estado, plan y decisiones: [`docs/handoff.md`](docs/handoff.md).

## Desarrollo

Requisitos: Node LTS, pnpm (versión fijada en `package.json`), Docker.

```bash
pnpm install
pnpm db:start        # Supabase local (puertos 545xx, ver supabase/config.jsonc)
cp .env.example .env.local   # completar la clave con `pnpm supabase status`
pnpm dev
```

Verificación (lo mismo que corre CI):

```bash
pnpm typecheck && pnpm lint && pnpm build
pnpm test:db         # pruebas pgTAP en supabase/tests/database
```
