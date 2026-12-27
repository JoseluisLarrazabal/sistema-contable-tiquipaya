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
pnpm db:demo         # 6 usuarios y datos ficticios, solo en la base local
pnpm dev
```

Usuarios de prueba (contraseña `Demo-smtt-2026`): `aux@smtt.example` (Auxiliar), `con@smtt.example` (Contabilidad), `adm@smtt.example` (Administración), `ven@smtt.example` (Delegado), `sec@smtt.example` (Secretaría de ahorro) y `fis@smtt.example` (Fiscalización).
No hay registro público (`enable_signup = false`): las cuentas las crea el administrador. `db:demo` se niega a correr si la base tiene usuarios que no sean `@smtt.example`.

## Arranque de una base vacía y producción

El primer administrador no se crea desde la interfaz. Con las migraciones aplicadas (`supabase db push` en producción; sin `seed.sql`, que solo es de desarrollo):

1. En el servidor, define en el entorno (no en la línea de comandos ni en el repositorio): `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY` y `SUPABASE_SERVICE_ROLE_KEY` (Supabase → Project Settings → API; es la clave que salta la RLS: solo en el servidor, nunca con prefijo `NEXT_PUBLIC_`).
2. Crea la organización y el primer ADM, con sus datos también por entorno:
   ```bash
   read -rs -p 'Clave del ADM: ' ADM_CLAVE; echo      # no se muestra ni queda en el historial
   export ADM_CLAVE ADM_CORREO=nombre@dominio.com ORG_NOMBRE='Nombre del sindicato'
   node --env-file=.env.local scripts/crear-adm-inicial.mjs
   unset ADM_CLAVE ADM_CORREO ORG_NOMBRE
   ```
   `ORG_NOMBRE` solo hace falta si no existe ninguna organización. El script se niega si ya hay un ADM y no imprime ni la clave ni la URL. Si dice que no pudo confirmar el resultado, no borra nada: prueba primero entrar en `/entrar` con ese correo. Después de entrar, cambia esa clave en «Cambiar mi contraseña» (enlace bajo tu nombre, abajo a la izquierda).
3. Entra en `/entrar` y sigue la lista de `/configuracion`. Usuarios (solo ADM) y plan de cuentas (CON y ADM, desde un CSV; hay plantilla descargable) están ahí.
4. Sin `SUPABASE_SERVICE_ROLE_KEY` el sistema funciona, pero no se pueden crear usuarios, restablecer contraseñas ni, con un plan ya activo, abrir los cambios del plan de cuentas (la pantalla lo avisa).
5. Contraseñas: toda persona (AUX, CON, ADM) cambia la suya en «Cambiar mi contraseña»: pide la actual, la verifica en el servidor y cierra las demás sesiones (las ya emitidas siguen valiendo hasta que vence su token de acceso, hasta una hora). El sistema no obliga a cambiarla al primer ingreso: quien crea un usuario o restablece su clave conoce la temporal, así que hay que pedirle que la cambie (el aviso de alta lo dice). «Restablecer contraseña» (ADM) es solo para quien la olvidó. Cada cambio deja constancia en la bitácora, sin la contraseña. En Supabase alojado activa Authentication → Sign In / Providers → Email → «Secure password change»/«Require current password» (`require_current_password = true` en `config.jsonc` rige en local): así Auth también exige la actual aunque alguien salte la pantalla.
6. Alta que se cortó: si «Crear usuario» dice «No se pudo confirmar», recarga la lista. Si el correo aparece, ya está creado. Si no aparece y al repetirlo dice que el correo ya existe, quedó una cuenta de Auth sin rol. El sistema no toma cuentas ajenas; soporte, con la clave de servicio, la revisa en Authentication → Users y, solo si nunca inició sesión (`last_sign_in_at` vacío) y fue creada en esa hora, la borra; después se repite el alta. Si ya inició sesión, no se borra: se pide otro correo.
7. En el proyecto de Supabase alojado, desactiva el registro público (Authentication → Sign In / Providers → «Allow new users to sign up»): `enable_signup = false` de `config.jsonc` solo rige en local.

Verificación (lo mismo que corre CI):

```bash
pnpm typecheck && pnpm lint && pnpm build && pnpm test
pnpm test:db         # pruebas pgTAP en supabase/tests/database
```
