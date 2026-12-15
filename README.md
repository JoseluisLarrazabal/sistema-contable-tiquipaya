# Sistema Contable SMTT

Sistema contable del Sindicato Mixto de Transportistas Tiquipaya. Next.js (App Router) + Supabase.

Estado, plan y decisiones: [`docs/handoff.md`](docs/handoff.md).

## Desarrollo

Requisitos: Node LTS, pnpm (versión fijada en `package.json`), Docker.

```bash
pnpm install
pnpm db:start        # Supabase local (puertos 545xx, ver supabase/config.jsonc)
cp .env.example .env.local   # completar la clave con `pnpm supabase status`
pnpm db:reset        # aplica migraciones y seed (espera ~20 s a que arranque todo)
pnpm db:demo         # 3 usuarios y datos ficticios, solo en la base local
pnpm dev
```

Usuarios de prueba (contraseña `Demo-smtt-2026`): `aux@smtt.example` (Auxiliar), `con@smtt.example` (Contabilidad), `adm@smtt.example` (Administración).
No hay registro público (`enable_signup = false`): las cuentas las crea el administrador. `db:demo` se niega a correr si la base tiene usuarios que no sean `@smtt.example`.

Verificación (lo mismo que corre CI):

```bash
pnpm typecheck && pnpm lint && pnpm build && pnpm test
pnpm test:db         # pruebas pgTAP en supabase/tests/database
```
