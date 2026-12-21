# Respaldo externo y restauración (SEG-03)

Estado: borrador para revisión del CTO.

## Qué se respalda
Todos los días, a las 03:00 (hora de La Paz), un workflow del repo privado `sistema-contable-tiquipaya-respaldos` copia la base de producción. Guarda:
- Los datos del esquema `app` (todo el negocio).
- `auth.users` y `auth.identities`, y el resto de datos de `auth`. Los accesos sobreviven.
- La lista de migraciones aplicadas (`supabase_migrations.schema_migrations`).
- El esquema y los roles, solo como referencia. El esquema real se reconstruye con las migraciones.

No se respalda Storage ni las variables de Vercel. Hoy el sistema no usa Storage.

## Adónde va
Todo se cifra con `age` antes de salir de la base. Nada queda en claro.
1. **GitHub.** Un release `respaldo-AAAA-MM-DD` del repo privado de respaldos.
2. **Cloudflare R2.** Una segunda copia en `diario/respaldo-AAAA-MM-DD.tar.age` y, el día 1 de cada mes, otra en `mensual/`.

## Retención
- Mínimo 5 años (DEC-11).
- GitHub: los diarios se borran a los 30 días. El del día 1 de cada mes se conserva para siempre.
- R2: una regla de ciclo de vida del bucket borra `diario/` a los 30 días. `mensual/` no se borra. El workflow nunca borra en R2.

## La llave
- La llave pública (`AGE_RECIPIENT`) está en el repo de respaldos. Solo cifra.
- La llave privada la tiene el CTO. No está en GitHub, ni en R2, ni en este repo.
- **Si se pierde la llave privada, todos los respaldos quedan irrecuperables.** No hay forma de abrirlos.
- Guárdela en al menos dos lugares distintos y seguros (por ejemplo, un gestor de claves y una copia impresa en custodia). Anote quién más puede acceder.
- Si se sospecha que la llave se filtró: genere un par nuevo, cambie `AGE_RECIPIENT` y vuelva a cifrar lo que importe.

## Restaurar tras un desastre
Necesita: la llave privada, el respaldo `.tar.age` más reciente, y este repo.

1. **Bajar el respaldo.** Del release más nuevo del repo de respaldos (`gh release download respaldo-AAAA-MM-DD -R JoseluisLarrazabal/sistema-contable-tiquipaya-respaldos`) o de R2 (`aws s3 cp s3://BUCKET/diario/respaldo-AAAA-MM-DD.tar.age . --endpoint-url ENDPOINT`).
2. **Crear un proyecto Supabase nuevo** (misma región; Postgres 17). Anote la URL de conexión del pooler de sesión (puerto 5432) y la contraseña.
3. **Aplicar las migraciones.** Desde este repo: `supabase link --project-ref REF` y `supabase db push`. No cargue `seed.sql` ni `demo.sql`.
4. **Restaurar los datos:**
   ```bash
   scripts/restaurar-respaldo.sh respaldo-AAAA-MM-DD.tar.age ~/ruta/llave-age.txt "$DB_URL"
   ```
   El script descifra a un directorio temporal y lo borra al salir. Exige que el destino tenga exactamente las mismas migraciones que el respaldo. Se niega si `app.org` o `app.operacion` ya tienen filas (use `--forzar` solo si quiere borrar esos datos). Todo entra en una sola transacción. Al final imprime las filas por tabla: revíselas.
5. **Revisar.** Entre con un usuario real. Mire la caja del día y un asiento.
6. **Vercel.** En el proyecto, cambie las variables de entorno al proyecto nuevo (URL de Supabase, llave anon y llave de servicio, y las demás que haya) y vuelva a desplegar. Revise también la URL de redirección de Auth en Supabase.
7. **Dejar constancia** en `docs/handoff.md`: fecha, qué respaldo se usó, cuántos datos se perdieron (desde el respaldo hasta la caída).

Se pierde, como máximo, lo hecho desde el último respaldo (hasta 24 horas).

## Simulacro de restauración
Es la prueba de que los respaldos sirven. Se corre **a mano, cada mes y antes de salir a producción**. No está en CI.

```bash
bash supabase/tests/restauracion.sh
```
Necesita docker, `age`, `psql` y `pnpm install`. Levanta dos pilas locales (`sc-respaldo-a` y `sc-respaldo-b`, puertos 600xx y 601xx) de a una, con una llave age desechable:
1. A: migraciones y datos de demostración. Se respalda con el mismo `respaldar.sh` del workflow.
2. B: solo migraciones. Se restaura con `restaurar-respaldo.sh`.
3. Compara A y B: filas y huella del contenido de cada tabla de `app` y de `auth.users`/`identities`, debe = haber por asiento, saldos de caja y movimientos de caja, un segundo `--forzar`, y el inicio de sesión de un usuario en B.

Sale con código distinto de 0 si algo no coincide. Al terminar apaga las pilas y borra las llaves y los archivos descifrados. Si usted cambia `scripts/respaldar.sh`, copie el cambio al repo de respaldos (son copias idénticas).

Además, una vez con el respaldo **real** de producción: descárguelo, descífrelo con la llave verdadera y restáurelo en un proyecto Supabase de prueba. El simulacro local solo prueba con datos ficticios.

## Costos
- GitHub Actions: unos 2 minutos al día en el repo privado, dentro de la cuota gratuita.
- GitHub Releases: sin costo por ahora (el respaldo pesa del orden de 1 MB cifrado).
- R2: el plan gratuito incluye 10 GB al mes. Para este tamaño no debería costar nada.

## Riesgos y lo que no cubre
- Si GitHub deshabilita el workflow por inactividad, no hay respaldo. La regla de los 60 días está documentada para repos públicos; no consta que aplique a privados. Aun así, revise de vez en cuando que haya un release reciente.
- Un respaldo diario puede perder hasta 24 horas de datos.
- Un respaldo que nunca se restauró no es un respaldo: haga el simulacro.
