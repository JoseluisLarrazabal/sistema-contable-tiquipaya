# Plan: Balance General y Estado de Resultados preliminares (EF-01, EF-02, EF-10)

| | |
|---|---|
| Fecha | 23-dic-2026 |
| Historias | EF-01 (SIS-94), EF-02 (SIS-95) y la parte de EF-10 (SIS-133) que avisa de cuentas sin rubro |
| Rama | `feat/estados-financieros`, migración `20270111200000_estados_financieros.sql`, prueba `138_estados_financieros` |
| Decide | Dirección técnica, con potestad delegada por el CTO. Las reglas de acceso son del CEO y del lineamiento V1.1 ([`plan-cierre-gestion.md`](plan-cierre-gestion.md)) |
| Fuera | Emisión y exportación (EF-32), revisión y aprobación (EF-33), flujo de efectivo, cambios en el patrimonio y notas (EF-03 a EF-05), columna comparativa, cierre anual (CTB-05) |

## Objetivo

Ver en pantalla, a cualquier fecha, cuánto tiene y cuánto debe el sindicato y si la gestión va con excedente o déficit, con las cifras del libro.

## Decisiones

1. **Una sola función en la base**, de solo lectura: recibe la fecha de corte y devuelve los dos estados. El Estado de Resultados va del 1 de enero del año del corte a la fecha de corte.
2. **Quién ve qué, decidido en la base:**
   - Contadora: **solo totales** (activo, pasivo, corriente y no corriente; patrimonio; ingresos, costos, gastos; excedente o déficit; comprobación de igualdad y avisos). La respuesta no trae rubros ni cuentas.
   - Superadministrador (QUIVO): además, el detalle por rubro y por cuenta.
   - Delegado, fiscalizadores, auxiliar y secretaria: nada. Los estados que verán son los emitidos (EF-32).
3. **Nadie exporta ni imprime una versión limpia.** Sin Excel, sin PDF y sin botón de imprimir. La marca «PRELIMINAR, CONSULTA INTERNA» está en la pantalla y también sale si alguien imprime desde el navegador.
4. **Agrupación desde el plan de cuentas**, sin tabla nueva: clase, después el grupo de nivel 2 («Activo corriente», «Costos») y después `rubro_eeff`.
5. **Signos:** cada importe va con el signo de su clase. Una cuenta que resta (previsión, depreciación acumulada, contraingreso) sale en negativo dentro de su rubro. Costos son los de código `5`; gastos, los de código `6`.
6. **Resultado sin cerrar.** Mientras no exista el cierre anual, el saldo de las cuentas de ingreso y gasto se muestra en el patrimonio en dos renglones calculados: «Resultado de la gestión AAAA» y, si lo hay, «Resultados de gestiones anteriores sin cerrar». Con eso el balance cuadra siempre que el libro cuadre.
7. **Preparado para el cierre:** el Estado de Resultados no cuenta los asientos de tipo `cierre` (si no, el 31-dic daría cero); el balance sí los cuenta. Los de `traspaso_plan` tampoco son resultado del año.
8. **Avisos, no bloqueos:** cuentas con saldo sin rubro (salen en «Sin rubro», y el total las incluye), un mismo rubro usado en dos grupos, saldos contrarios a su naturaleza (solo cuántos, para la contadora), operaciones sin asiento, y corte posterior a hoy rechazado.

## Verificación

- Activo igual a pasivo más patrimonio en cada caso, y cada total igual a Sumas y Saldos al mismo corte.
- Con un asiento de cierre: el Estado de Resultados no cambia y el balance sigue cuadrando.
- Cambio de plan de cuentas a mitad de año: nada se duplica ni se pierde.
- Matriz de roles: la contadora no recibe detalle por ningún camino, tampoco llamando a la función directamente.

## Cómo quedó (23-dic)

Migración `20270111200000_estados_financieros.sql` (`public.estados_financieros(p_corte)`), pantalla `/contabilidad/estados` (enlace en Contabilidad para ADM y CON) y prueba `138_estados_financieros`.

Precisiones al construirlo:

- **Grupo:** la cuenta de nivel 2 **no imputable** que está sobre la cuenta, en su mismo plan. Una cuenta imputable de nivel 1 o 2 no tiene grupo y sale en «Sin grupo»: así su nombre nunca llega a la contadora como si fuera un grupo. El plan de demostración es así; el plan modelo no.
- **Contadora:** recibe grupos solo en activo y pasivo (corriente y no corriente). En patrimonio recibe el total, el patrimonio registrado y los dos renglones de resultado; en ingresos, costos y gastos, los totales.
- **Dos versiones del plan:** los grupos se juntan por su nombre (sin distinguir mayúsculas) y los rubros por su texto exacto.
- **Costos y gastos:** costos son las cuentas de gasto de código `5`; cualquier otra cuenta de gasto va en gastos. El plan de demostración usa el `5` para gastos y en la demo salen como costos.
- **Rubro en dos grupos:** se avisa tal como está en la decisión 8. En el plan modelo, «Diferencias de cambio» está en `42` y en `63`: cuando las dos tengan saldo, el aviso saldrá.
- **Operaciones sin asiento:** la respuesta trae solo cuántas; los motivos pueden nombrar cuentas.
- **Impresión:** no hay botón. Con Ctrl+P sale la pantalla tal cual (con el menú, y puede cortarse en la primera hoja), con la marca cruzada en cada hoja.

Medido en local con 100.000 líneas en el libro (50.000 asientos en dos años, plan modelo): 63 a 73 ms por llamada, ADM y CON; Sumas y Saldos de un año sobre los mismos datos, 142 ms.
