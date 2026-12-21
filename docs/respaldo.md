# Respaldo externo y restauración (SEG-03)

## Qué se respalda
Todos los días, a las 03:17 (hora de La Paz), un workflow del repo privado `sistema-contable-tiquipaya-respaldos` copia la base de producción. Guarda:
- Los datos del esquema `app` (todo el negocio).
- `auth.users` y `auth.identities`, y el resto de datos de `auth`. Los accesos sobreviven.
- La lista de versiones de migraciones aplicadas y, aparte, el historial completo `migraciones.sql` (`supabase_migrations.schema_migrations`; la columna `statements` trae el SQL de cada migración).
- El esquema (`app` y `public`) y los roles, solo como referencia. El esquema real se reconstruye con las migraciones.

El workflow pide TLS (`PGSSLMODE=require`). No está comprobado que la CLI pase esa variable a su `pg_dump`; para exigirlo desde el servidor, active «Enforce SSL» en Supabase. El respaldo falla, y GitHub avisa, si el volcado sale casi vacío o si las migraciones cambiaron mientras se volcaba.

No se respalda Storage ni las variables de Vercel. Hoy el sistema no usa Storage.

## Adónde va
Todo se cifra con `age` antes de salir de la base. Nada queda en claro.
1. **GitHub.** Un release `respaldo-AAAA-MM-DD-HHMM` (hora de La Paz) del repo privado de respaldos. Nunca pisa uno anterior.
2. **Cloudflare R2.** Una segunda copia en `diario/respaldo-AAAA-MM-DD-HHMM.tar.age` y, si en `mensual/` todavía no hay ninguna de ese mes, otra en `mensual/`.

## Retención
- Mínimo 5 años (DEC-11).
- GitHub: se conservan siempre los 90 releases más recientes y, además, el primero existente de cada mes para siempre (`podar.sh` en el repo de respaldos, con su autoprueba).
- R2: una regla de ciclo de vida del bucket borra `diario/` a los **90 días**. `mensual/` no se borra y se recomienda un bucket lock en `mensual/`. El workflow nunca borra en R2.

## La llave
- La llave pública (`AGE_RECIPIENT`) está en el repo de respaldos. Solo cifra.
- La llave privada la tiene el CTO. No está en GitHub, ni en R2, ni en este repo.
- **Si se pierde la llave privada, todos los respaldos quedan irrecuperables.** No hay forma de abrirlos.
- Guárdela en al menos dos lugares distintos y seguros (por ejemplo, un gestor de claves y una copia impresa en custodia). Anote quién más puede acceder.
- Si se sospecha que la llave se filtró: genere un par nuevo, cambie `AGE_RECIPIENT` y vuelva a cifrar lo que importe.

## Restaurar tras un desastre
Necesita: la llave privada, el respaldo `.tar.age` elegido, y este repo. Los datos de conexión y los ajustes de un proyecto nuevo están en [`plan-produccion.md`](plan-produccion.md) (secciones de conexión y de respaldo); aquí no se repiten.

1. **Elegir el respaldo.** Normalmente el más reciente. Si el problema es corrupción de datos, el último **anterior al incidente**, no el más reciente. Bájelo del repo de respaldos (`gh release download respaldo-AAAA-MM-DD-HHMM -R JoseluisLarrazabal/sistema-contable-tiquipaya-respaldos`) o de R2 (`aws s3 cp s3://BUCKET/diario/respaldo-AAAA-MM-DD-HHMM.tar.age . --endpoint-url ENDPOINT`).
2. **Crear un proyecto Supabase nuevo** (misma región; Postgres 17) y anotar la cadena del pooler de sesión (puerto 5432). Ciérrele el registro público, active «Require current password» y exponga solo `public`, como indica `plan-produccion.md`.
3. **Aplicar las migraciones.** Nada de `supabase link`: `supabase db push --db-url "$DB_URL"` con la cadena de conexión (el mismo comando de `plan-produccion.md`). No cargue `seed.sql` ni `demo.sql`. El destino debe quedar con exactamente las migraciones del respaldo: si `main` tiene migraciones posteriores al respaldo, haga checkout del commit cuyas migraciones coincidan con las del respaldo, restaure, y después aplique las demás.
4. **Restaurar los datos:**
   ```bash
   scripts/restaurar-respaldo.sh respaldo-AAAA-MM-DD-HHMM.tar.age ~/ruta/llave-age.txt "$DB_URL"
   ```
   El script descifra a un directorio temporal y lo borra al salir. Exige que el destino tenga exactamente las mismas migraciones que el respaldo. Se niega si `app.org` o `app.operacion` ya tienen filas. `--forzar` vacía `app` y todas las tablas de `auth` salvo `schema_migrations`, muestra el host y las filas que borrará y pide escribir el nombre del host (`CONFIRMAR=<host>` sin terminal). Todo entra en una sola transacción. Al final imprime las filas por tabla: revíselas.
5. **Revisar.** Entre con un usuario real. Mire la caja del día y un asiento. **Revise los accesos:** la restauración revive a los usuarios que se dieron de baja después del respaldo; vuelva a darlos de baja.
6. **Vercel.** En el proyecto, cambie las variables de entorno al proyecto nuevo (URL de Supabase, llave anon y llave de servicio, y las demás que haya) y vuelva a desplegar. Revise también la URL de redirección de Auth en Supabase.
7. **Respaldos.** En el repo de respaldos, cambie el secreto `SUPABASE_DB_URL` a la base nueva.
8. **Dejar constancia** en `docs/handoff.md`: fecha, qué respaldo se usó, cuántos datos se perdieron (desde el respaldo hasta la caída).

Se pierde, como máximo, lo hecho desde el último respaldo (hasta 24 horas).

**Si se perdió el repo de código.** El respaldo trae `migraciones.sql`: son filas de `supabase_migrations.schema_migrations` y la columna `statements` tiene el SQL de cada migración. Cargue ese archivo en una base vacía de pruebas y extraiga de ahí las migraciones, en orden de `version`, para aplicarlas a la base nueva antes de restaurar. El restaurador no aplica este archivo: solo compara versiones.

## Simulacro de restauración
Es la prueba de que los respaldos sirven. Se corre **a mano, cada mes y antes de salir a producción**. No está en CI.

```bash
bash supabase/tests/restauracion.sh
```
Necesita docker, `age`, `psql` y `pnpm install`. Levanta dos pilas locales (`sc-respaldo-a` y `sc-respaldo-b`, puertos 600xx y 601xx) de a una, con una llave age desechable:
1. A: migraciones y datos de demostración. Se respalda con el mismo `respaldar.sh` del workflow.
2. B: solo migraciones. Se restaura con `restaurar-respaldo.sh`.
3. Hay un inicio de sesión en A antes del respaldo y otro en B antes del segundo `--forzar`, para probar que `--forzar` vacía también `auth` (registro de auditoría de auth incluido).
4. Compara A y B: filas y huella del contenido de cada tabla de `app` y de `auth.users`/`identities`, debe = haber por asiento, saldos de caja y movimientos de caja, un segundo `--forzar`, y el inicio de sesión de un usuario en B.

Sale con código distinto de 0 si algo no coincide. Al terminar apaga las pilas y borra las llaves y los archivos descifrados. Si usted cambia `scripts/respaldar.sh`, copie el cambio al repo de respaldos (son copias idénticas).

Además, **ahora y en cada simulacro mensual**, pruebe la llave real: descargue un respaldo real, descífrelo con la llave verdadera y, de preferencia, restáurelo en un proyecto Supabase de prueba. El simulacro local solo prueba con datos ficticios y una llave desechable.

## Decisión registrada: no se restaura antes de subir
`plan-produccion.md` pedía restaurar y comparar el volcado antes de cada subida. No se hace: exigiría poner la llave privada en GitHub. Lo reemplazan las validaciones del volcado (tamaño, filas clave, función pública conocida, `migraciones.sql` con filas, migraciones sin cambios durante el volcado) y el simulacro mensual.

## Costos
- GitHub Actions: unos 2 minutos al día en el repo privado, dentro de la cuota gratuita.
- GitHub Releases: sin costo por ahora (el respaldo pesa del orden de 1 MB cifrado).
- R2: el plan gratuito incluye 10 GB al mes. Para este tamaño no debería costar nada.

## Riesgos y lo que no cubre
- Si GitHub deshabilita el workflow por inactividad, no hay respaldo. La regla de los 60 días está documentada para repos públicos; no consta que aplique a privados. Aun así, revise de vez en cuando que haya un release reciente.
- Un respaldo diario puede perder hasta 24 horas de datos.
- Un respaldo que nunca se restauró no es un respaldo: haga el simulacro.
