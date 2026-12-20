# Plan: calendario operativo de hojas (RF-02.02)

| | |
|---|---|
| Fecha | 18-dic-2026 |
| Origen | Respuestas de la contadora, entregas 01 y 02 ([`fuentes/respuestas-contadora-2026-12-17-entrega01.md`](fuentes/respuestas-contadora-2026-12-17-entrega01.md), [`fuentes/respuestas-contadora-2026-12-17.md`](fuentes/respuestas-contadora-2026-12-17.md)) |
| Estado | Implementado; en revisión (18-dic) |
| Rama | `feat/calendario-operativo` (worktree `.claude/worktrees/calendario`) |
| Corrige | Decisión del 14-dic: «semanas ISO; gestión = año ISO» (AUX-01, PR #18 y #19) |
| Decisión | Dirección técnica, con potestad delegada por el CTO (18-dic) |

## Problema

La contadora fijó que la semana 01 de hojas de la gestión 2027 empieza el **lunes 28-dic-2026**. Con semanas ISO, esa semana es la 53 de 2026, y la semana 1 de 2027 empezaría el 4-ene-2027. Si no se corrige, desde el día del arranque la ventanilla vende hojas con gestión y semana equivocadas.

## Decisión

1. **Calendario operativo configurable por gestión.** Tabla `app.gestion_hojas (org_id, gestion int, inicio date)`.
   - `inicio` es un lunes. Toda gestión tiene **52 semanas**, sin excepción (entrega 01 de la contadora).
   - Las gestiones no se solapan, pero puede haber días sin semana entre dos. El primer caso es del 25 al 31-dic-2028. Qué hacer con esos días está pendiente con la contadora.
   - La semana n de G va de `inicio + 7(n−1)` a `inicio + 7n − 1`.
2. **Regla por defecto** cuando la gestión no está configurada: la semana 1 de G es la semana de lunes a domingo que contiene el 1-ene de G. Así `inicio(G)` es el lunes en o antes del 1-ene de G.
   - Da el 28-dic-2026 para 2027 (52 semanas, hasta el 26-dic-2027) y el 29-dic-2025 para 2026 (52 semanas, hasta el 27-dic-2026).
   - Conserva el dato real verificado: 3-nov-2026 = semana 45 de 2026.
   - Es una propuesta para 2028 en adelante, pendiente de confirmar con la contadora. Por eso la tabla puede sobrescribirla.
3. **Configuración.** `public.configurar_gestion_hojas(p_gestion, p_inicio)`, solo para CON y ADM.
   - Se rechaza si ya hay hojas vendidas (kardex vivo) en esa gestión, si el inicio no es lunes o si se solapa con una gestión vecina.
   - Queda auditada.
   - La pantalla de configuración llega con CFG-01: por ahora es RPC más prueba.
4. **Funciones únicas**, sin repetir la aritmética en otros lados:
   - `app.semana_operativa(p_org, p_fecha) → (gestion, semana, lunes)`, nula en un día sin semana;
   - `app.lunes_de(p_org, p_gestion, p_semana) → date`;
   - `app.inicio_gestion(p_org, p_gestion) → date`.
   - Si se llaman por fila en lecturas masivas, se usa una vista o se calculan una vez por consulta. No se llaman por fila con `SET search_path` (lección de la caja diaria).
5. **Se reemplaza ISO** en `20261216100000_cobro_hoja.sql`:
   - el tope de semanas de la gestión en el trigger del kardex (hoy `extract(week from make_date(g,12,28))`);
   - `app.semanas_cobrables`, que pasa a las semanas de la gestión operativa actual hasta la actual más la siguiente; el máximo es 53. En un día sin semana se ofrecen la 52 de la gestión que terminó y la 1 de la siguiente;
   - `cobrar_hojas`, que pasa del lunes a gestión y semana con `app.semana_operativa` y valida que el lunes sea el inicio de una semana operativa;
   - `semanas_vehiculo` y `kardex_hoja`.
   - Va en una migración nueva con `create or replace`, sin editar la migración ya aplicada.
   - Las filas de kardex ya guardadas no cambian. En 0 km no hay datos reales, y las de la demo se regeneran.
6. **Fecha real y semana son datos distintos** (ya lo son: `operacion.fecha` y `operacion_linea.gestion/semana`). La fecha contable no se mueve a 2027 por ser una hoja de 2027 (RF-02.02).
7. **UI.** `/cobrar` y el recibo impreso muestran la gestión y la semana operativas. En `src/lib` se reemplaza todo cálculo ISO por el de la base: la UI recibe gestión, semana y lunes desde la RPC y no recalcula. Se buscan y eliminan los usos de semana ISO en TypeScript.

## Pasos

1. Migración `20261220100000_calendario_hojas.sql`: tabla, regla por defecto, funciones, RPC de configuración y reemplazo de los usos ISO.
2. pgTAP `101_calendario_hojas.test.sql`:
   - regla por defecto: 28-dic-2026 = 2027/1; 27-dic-2026 = 2026/52; 3-nov-2026 = 2026/45; 1-ene-2027 = 2027/1; 26-dic-2027 = 2027/52; 2026 y 2027 tienen 52 semanas;
   - el primer año con días sin semana antes de empezar (2029);
   - configuración que sobrescribe, rechazo de solapes, rechazo con hojas vendidas, AUX → 42501;
   - `cobrar_hojas` el 28-dic-2026 (con `app.hoy` simulado) cobra la semana 1 de 2027.
3. Actualizar `97_cobro_hoja` y los demás tests que asumen ISO. Siguen pasando en las 13 fechas simuladas de AUX-01 (semana 53, semana 1, fin e inicio de año).
4. `demo.sql`, si depende de ISO.
5. UI: `src/lib/` (tipo `Semana`, cálculos), `/cobrar` y el recibo impreso.
6. Revisión: Opus, porque es dinero y corrige una regla ya en producción local. Más `/code-review`, ponytail y seguridad.

## Verificación

- `supabase test db` completo, scripts de concurrencia, `db lint` e `issues`.
- `pnpm typecheck`, `lint`, `test` y `build`.
- Chrome sin cabeza con la fecha simulada del 28-dic-2026: `/cobrar` ofrece la semana 1 de 2027 y el recibo dice «Semana 01 · Gestión 2027».

## Trampas

- `app.hoy()` y la zona de la org: la semana se calcula sobre la fecha en La Paz, no en UTC.
- El tope es de 53 semanas cobrables: las 52 de la gestión y la 1 de la siguiente.
- No duplicar la regla en TypeScript.
