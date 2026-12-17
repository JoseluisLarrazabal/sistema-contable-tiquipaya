# Entrega y validación — Anett

Este directorio centraliza los entregables de los 9 issues asignados en Linear. Los entregables se versionan aquí y el CTO registra los enlaces en los issues correspondientes.

## Reglas de evidencia

- Usar únicamente datos ficticios. No incluir nombres, carnets, placas, correos ni teléfonos reales.
- No incluir precios reales ni tarifario vigente; los precios de prueba se inventan para DEMO-01.
- Cada caso UAT debe tener resultado, evidencia y fecha.
- Un caso fallido se vuelve a probar después de la corrección.
- Las actas se firman después de ejecutar las pruebas, no antes.

## Estado de los issues

| Issue | Tarea | Estado actual | Pendiente principal |
|---|---|---|---|
| SIS-117 | DEC-03 Tarifas y conceptos habilitados | Estructura y lista de conceptos ficticios corregidas; sin precios reales | Publicar la lista en Linear (se hace en el comentario de revisión) |
| SIS-115 | DEC-14 Ahorro y devolución anual | Cumple criterios | Solo firmas de aprobación en el documento |
| SIS-118 | DEC-06 Impresora, arqueo y denominaciones | Parcial; AUX-06 ya imprime HR/AH según formato | Modelo de impresora, firmas y aprobación |
| SIS-134 | DEMO-01 Datos ficticios | Cumple criterios: cargador verificado, limpiador, escenarios documentados y datos solo ficticios | Crecer con los datos de módulos que se implementen |
| SIS-56 | QA-03 Día completo ficticio | Día y totales esperados listos; DEMO-01 coincide al cargar | Conciliar contra REP-04 y confirmar con la contadora si el reporte general incluye el ahorro |
| SIS-23 | COM-01 Recibos y comprobantes | Matriz actualizada contra AUX-06 | Mostrar usuario y origen, ticket térmico, venta de materiales y prueba con impresora |
| SIS-57 | IMP-01 UAT incremental | Plantillas creadas | Ejecutar la UAT desde la demo del 18-dic y firmar actas |
| SIS-47 | CAP-01 Capacitación | Guion creado | ARQ-05, agendar y ejecutar el día simulado; dejar firmas |
| SIS-111 | IMP-02 Manual y acta | Índice y plantilla | Manual completo con capturas, capacitación y acta firmada |

## Entregables DEMO-01

- [`demo/README.md`](demo/README.md): comandos y estado.
- [`demo/escenarios.md`](demo/escenarios.md): escenario documentado por funcionalidad con resultado esperado.
- [`demo/cargar-demo.sh`](demo/cargar-demo.sh): un comando deja la base local con datos ficticios.
- [`demo/limpiar-demo.sh`](demo/limpiar-demo.sh): segundo comando deja la base local vacía otra vez.
- [`qa/QA-03-dia-esperado.csv`](qa/QA-03-dia-esperado.csv): cálculo a mano del día ficticio.
- [`qa/QA-03-conciliacion.csv`](qa/QA-03-conciliacion.csv): totales esperados por caja y estado de conciliación.
- [`decisiones/DEC-03-tarifario.csv`](decisiones/DEC-03-tarifario.csv): estructura de conceptos y precios ficticios (sin datos reales).
- [`comprobantes/COM-01-comparacion.csv`](comprobantes/COM-01-comparacion.csv): comparación campo a campo del formato contra AUX-06.

## Orden de trabajo

1. Cerrar DEC-06 con la contadora (modelo de impresora y aprobación).
2. Completar DEMO-01 con los escenarios de los módulos a medida que se implementen.
3. Ejecutar UAT desde la demo del 18-dic.
4. Validar QA-03 y COM-01 cuando existan reportes (REP-04) y prueba con impresora.
5. Ejecutar CAP-01 y finalizar IMP-02 antes del go-live.
