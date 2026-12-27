# Correcciones del CEO en el grupo con Anett (23-dic-2026, 21:03 a 21:23)

El CTO las pasó el 25-dic: chat, 15 capturas (no se versionan) y la [especificación V3](especificacion-libros-ceo-v3.md). El CEO las llamó sus «correcciones finales» al [informe contable](../entrega/informe-logica-contable.md). Las que mandó por privado están en [`respuestas-ceo-2026-12-23-informe.md`](respuestas-ceo-2026-12-23-informe.md). Pedido del CTO: comparar, no rehacer lo hecho, y abrir una tarea por cada diferencia.

## En el orden en que llegaron

| # | Lo que dijo | Cómo estaba el 25-dic | Qué se hizo |
|---|---|---|---|
| 1 | La tabla «Cuentas que no admiten asiento manual» le preocupa: puede haber excepciones, como modificar el asiento automático si el país para dos días | Hecho: la fecha del pase a banco se cambia con motivo | Nada |
| 2 | La tabla pasa a llamarse «Cuentas de movimiento restringido y ajustes contables controlados», con una regla que no limita a la contadora | Hecho: el informe tiene ese título y su regla textual | Nada |
| 3 | Ajustes permitidos en ocho cuentas: caja, bancos, por cobrar, por pagar, ahorro, inventarios, garantías y activos fijos | Hecho, menos uno: el inventario no tenía **ajuste de valoración** (corregir cuánto vale, sin cambiar unidades) | INV-04 (SIS-223) |
| 4 | ¿Bastaría una alerta de que es un asiento manual de excepción? | Respondido: el Mayor cuadra, pero no diría qué socio o qué artículo cambió. El ajuste pide ese dato, y en el Diario los asientos manuales salen marcados | Nada |
| 5 | El Diario limitado a 31 días no va: auditores y fiscalizadores pueden pedir el año entero | Hecho: por mes, trimestre, gestión completa o fechas, con Excel e impresión | Nada |
| 6 | «Así» no se ve un asiento: faltaban fecha, número, tipo, comprobante y glosa | Hecho: diez columnas | Nada |
| 7 | El formato correcto del Diario: título, nombre, gestión, periodo y «Expresado en bolivianos (Bs)», «importante que se respete tal cual está»; cada asiento se tiene que distinguir | Los datos estaban, pero alineados a la izquierda y en una sola línea. La separación entre asientos sí estaba | REP-12 (SIS-221) |
| 8 | Propuesta de Sumas y Saldos en pantalla y exportable | Tenía seis columnas, niveles, fondo y enlace al Mayor. Faltaba lo demás, y los niveles superiores compensaban saldos | REP-10 (SIS-219) y REP-12 |
| 9 | Exportable del Mayor | Tenía saldo anterior, saldo corrido, naturaleza y totales. Faltaban la columna D/A, el resumen, las firmas y «Sin fondo» | REP-11 (SIS-220) y REP-12 |
| 10 | Los estados financieros son cinco, no dos | Hecho: los cinco, preliminares y emitidos | Nada |
| 11 | Falta el Reporte Económico Bimestral a las bases, «en Excel, como ya se quedó» | Hecho: Reportes, «Informe a las bases», con el atajo «Últimos 2 meses», resumen y detalle en Excel | Nada |
| 12 | «Los estados financieros definitivos deberán incorporar información comparativa cuando corresponda» | Faltaba | EF-34 (SIS-222) |

## La V3 frente a lo que hace el sistema

| Punto de la V3 | Decisión |
|---|---|
| Colores (§3, §7) | Se quedan los del sistema. La V3 se contradice: pide azul («corregida: azul», «UI azul oficial») y descarta «la paleta amarilla de los prototipos anteriores», pero también manda usar los colores oficiales del repositorio y no cambiar el tema, y los del repositorio son negro y amarillo. El CTO lo dejó para el final (25-dic: «al final, haremos un rediseño de colores, por ahora no es tu prioridad»). Los colores de los tres libros salen de unas pocas variables, así que cambiarlos es un solo cambio. El mismo 25-dic el CTO indicó la línea gráfica: la de QUIVO (morado y naranja), en RSK-05 |
| Seis niveles: clase, grupo, subgrupo, familia, cuenta y subcuenta (§7) | El plan tiene cinco niveles de código (1, 2, 3, 5 y 7 dígitos), que ahora llevan esos nombres. La subcuenta es la persona y su vehículo (CTB-11): se abre desde su cuenta y no agrega códigos al plan |
| «Subcuentas con 100 D y 40 A muestran subtotal 100 D y 40 A» (§7) | Así salen los niveles que agrupan cuentas. Dentro de una misma cuenta de movimiento, las personas sí se compensan: Sumas y Saldos debe dar el mismo saldo que el Mayor de esa cuenta. El detalle por persona está en «Subcuentas» |
| NIT en el encabezado, «si está disponible» (§2) | No está cargado en el sistema, así que no se imprime |
| Series de los ejemplos, `ING-2027-000001` y `EGR-…` | Son ilustrativas. Siguen las aprobadas: `HR`, `AH`, `EG`… |
| Hojas de 2027 cobradas del 28 al 31 de diciembre: «pertenecen a gestión 2027 según regla confirmada» | La gestión **operativa** es 2027 y la glosa lo dice. La fecha contable es la del cobro, así que están en el Diario de 2026, como confirmó la contadora ([lineamiento](lineamiento-devengado-hojas-v1.md)) |
| Firmas «según control interno, sin inventar responsables» | Solo cargos: «Elaborado por — Contadora» y «Revisado / autorizado por» |
| Modo oscuro | El sistema solo tiene tema claro |
| Exportar varias cuentas del Mayor en un archivo | Opcional en la V3. No se hizo |
| Certificación NIIF | No se afirma en ninguna parte |
