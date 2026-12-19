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

## Arranque de una base vacía y producción

El primer administrador no se crea desde la interfaz. Con las migraciones aplicadas (`supabase db push` en producción; sin `seed.sql`, que solo es de desarrollo):

1. En el servidor, define en el entorno (no en la línea de comandos ni en el repositorio): `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY` y `SUPABASE_SERVICE_ROLE_KEY` (Supabase → Project Settings → API; es la clave que salta la RLS: solo en el servidor, nunca con prefijo `NEXT_PUBLIC_`).
2. Crea la organización y el primer ADM, con sus datos también por entorno:
   ```bash
   ADM_CORREO=nombre@dominio.com ADM_CLAVE='una-clave-de-10-o-más' ORG_NOMBRE='Nombre del sindicato' \
     node --env-file=.env.local scripts/crear-adm-inicial.mjs
   ```
   `ORG_NOMBRE` solo hace falta si no existe ninguna organización. El script se niega si ya hay un ADM y no imprime ni la clave ni la URL. Después, cambia esa clave desde Configuración → Usuarios → Restablecer contraseña.
3. Entra en `/entrar` y sigue la lista de `/configuracion`. Usuarios (solo ADM) y plan de cuentas (CON y ADM, desde un CSV; hay plantilla descargable) están ahí.
4. Sin `SUPABASE_SERVICE_ROLE_KEY` el sistema funciona, pero no se pueden crear usuarios ni restablecer contraseñas (la pantalla lo avisa).
5. En el proyecto de Supabase alojado, desactiva el registro público (Authentication → Sign In / Providers → «Allow new users to sign up»): `enable_signup = false` de `config.jsonc` solo rige en local.

Verificación (lo mismo que corre CI):

```bash
pnpm typecheck && pnpm lint && pnpm build && pnpm test
pnpm test:db         # pruebas pgTAP en supabase/tests/database
```
