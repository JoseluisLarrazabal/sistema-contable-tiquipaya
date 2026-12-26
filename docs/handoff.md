# Handoff — Sistema Contable SMTT

Documento vivo. Se actualiza al cerrar cada iteración o PR.

## Reanudación (leer primero)

Actualizado el 26-dic-2026. Con este archivo, los planes que enlaza, Linear y git alcanza para seguir sin el chat anterior.

| | |
|---|---|
| Hito activo | Entrega de **todo el alcance (P1, P2 y P3) el 28-dic**: nada queda para enero (CTO, 21-dic). El CTO dio potestad técnica: consultarle solo lo que exija su intervención (cuentas, accesos) |
| Plan | [`plan-28-dic.md`](plan-28-dic.md): orden de trabajo, riesgo de ritmo y fechas de terceros |
| Avance | **259 de 326 puntos (79 %)** al 25-dic, contando los puntos de `backlog.md`, con el cierre de gestión, la boleta del depósito, la conciliación bancaria, los activos fijos, el cambio de plan de cuentas, el ajuste por tipo de cambio, el resumen, las descargas en la bitácora y la búsqueda de recibos. No cuenta los pedidos posteriores al 21-dic, que no tienen puntos |
| Producción | Supabase `kdumwbowlnxkranahdtq`: **96** migraciones, hasta `20270206980000_vehiculo_historico`, igual que `main`. La última (socios con código «0») se aplicó el 26-dic hacia las 15:30 con permiso del CTO («autorizado»), con respaldo previo `~/respaldos-smtt/respaldo-2026-12-26-1512.tar.age` y 0 operaciones registradas; después, 843 personas y 847 vehículos, sin cambios. Las tres anteriores (libros V3, año anterior en los estados y ajuste de valor del inventario) se aplicaron el 25-dic hacia las 16:35 con permiso del CTO («autorizado»), con respaldo previo `~/respaldos-smtt/respaldo-2026-12-25-1629.tar.age` y 0 operaciones registradas; la web se publicó a la vez. La de antes se aplicó el 25-dic a las 15:19 con permiso del CTO («si autorizado», para publicar el precio editable con la auxiliar habilitada), con respaldo previo `~/respaldos-smtt/respaldo-2026-12-25-1507.tar.age` y 0 operaciones registradas. Las tres anteriores (ahorro habitual, pase con glosa, nombres para firmar) se aplicaron el 25-dic a las 14:00 con permiso del CTO («tienes mi permiso para subirlo todo junto por adelantado»), con respaldo previo `~/respaldos-smtt/respaldo-2026-12-25-1355.tar.age` y 0 operaciones registradas. Las 14 anteriores se aplicaron el 25-dic-2026, aprobadas de antemano por el CTO ese día («los apruebo de antemano»), con la base todavía vacía. Antes: respaldo manual cifrado `~/respaldos-smtt/respaldo-2026-12-25-0320.tar.age` (en la computadora del CTO). Después: 0 tablas sin RLS, 0 funciones abiertas a `anon` y la aplicación responde. Sin verificar: las pantallas nuevas con una sesión real. No hay marcha atrás por migración: se corrige con otra o se restaura ese respaldo |
| En curso | Planillas, aguinaldo y finiquito: hechos en `feat/finiquito`, esperan el registro de trabajadores (PLA-01, de Anett, 26-dic). SIS-175 y SIS-215 se reabrieron el 25-dic: estaban cerradas con preguntas sin responder. **Socios y configuración cargados en producción el 25-dic.** Configuración: los 238 pasos «listos» ([`plan-carga-configuracion.md`](plan-carga-configuracion.md)); quedan 52 filas por validar. Contadora y auxiliar tienen usuario y cajas: Configuración marca 18 de 18 listos. Falta resolver las 283 filas dudosas de socios, cargar los bancos y confirmar que los correos de los usuarios sean reales. Nadie hizo todavía una venta en producción. Respaldo anterior a la configuración: `respaldo-2026-12-25-1125.tar.age` |

### Siguiente paso concreto

**Retomar aquí (24-dic).** Los ajustes del CEO y las respuestas de la contadora del 24-dic están construidos, revisados y publicados (PR #98), junto con el estado de cuenta en Excel (#89) y el informe a las bases (#91). El único plan es [`plan-28-dic.md`](plan-28-dic.md): cómo quedó cada historia y qué sigue. Contraste con lo que pidió el CEO: [`fuentes/respuestas-ceo-2026-12-23-informe.md`](fuentes/respuestas-ceo-2026-12-23-informe.md). Tareas SIS-206 a SIS-216.

- **«El día del sindicato» en Resumen (26-dic):** construido en `feat/dia-sindicato`, migración `20270207200000`, prueba 203; sin PR y sin aplicar en producción. [`plan-dia-sindicato.md`](plan-dia-sindicato.md#cómo-quedó).
