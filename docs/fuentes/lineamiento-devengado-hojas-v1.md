# QUIVO | Gestión operativa, gestión contable y devengado de hojas

**Proyecto:** Sistema Contable Integral — Sindicato Mixto de Transportistas Tiquipaya  
**Documento:** Lineamientos funcionales para desarrolladores  
**Versión:** 1.0 — 22/12/2026  
**Estado:** Criterio de implementación propuesto, sujeto a ratificación contable.

## 1. Contexto y objetivo

El sindicato organiza el trabajo de sus vehículos mediante 52 hojas semanales por gestión operativa. La semana 01 de la gestión operativa 2027 comienza el lunes 28 de diciembre de 2026.

Por ello, entre el 28 y el 31 de diciembre de 2026 se venden hojas que habilitan a los vehículos a trabajar inmediatamente, pero que en el kardex pertenecen a 2027.

El sistema debe reconocer que **una misma operación puede pertenecer a dos gestiones distintas, según el módulo y la finalidad del registro**. La gestión operativa no debe determinar automáticamente el ejercicio contable.

## 2. Dos calendarios independientes

| Característica | Gestión operativa | Gestión contable |
|---|---|---|
| Finalidad | Organizar el trabajo, las hojas, frecuencias y cumplimiento de los socios. | Reconocer, medir y reportar los hechos económicos del sindicato. |
| Base temporal | 52 semanas por gestión, según calendario aprobado. | Ejercicio del 1 de enero al 31 de diciembre. |
| Inicio de 2027 | 28/12/2026. | 01/01/2027. |
| Criterio de asignación | Gestión y semana de la hoja o frecuencia adquirida. | Fecha contable del asiento, con reconocimiento económico según devengado. |
| Ejemplo: hoja comprada y devengada el 28/12/2026 | Gestión 2027, semana 01. | Ingreso del ejercicio 2026. |
| Cierre | Finalización de las 52 semanas y cumplimiento de reglas operativas. | Conciliaciones, ajustes, EEFF y cierre patrimonial al 31/12. |

### Representación de la semana especial

| Fecha | 28/12/26 | 29/12/26 | 30/12/26 | 31/12/26 | 01/01/27 | 02/01/27 | 03/01/27 |
|---|---|---|---|---|---|---|---|
| Gestión operativa | 2027 | 2027 | 2027 | 2027 | 2027 | 2027 | 2027 |
| Semana operativa | 01 | 01 | 01 | 01 | 01 | 01 | 01 |
| Gestión contable por fecha | 2026 | 2026 | 2026 | 2026 | 2027 | 2027 | 2027 |

La tabla muestra el intervalo de una semana de lunes a domingo. La ventana efectiva de compra y las reglas de habilitación se configuran según las disposiciones del sindicato; no deben confundirse con el límite del ejercicio contable.

## 3. Principio de devengado y por qué no se trata automáticamente de anticipos

El principio de devengado establece que los ingresos y gastos se reconocen en el periodo en el que se generan económicamente, independientemente del momento del cobro o pago.

En este caso, la hoja de circulación no es simplemente una reserva para una actividad futura: la semana operativa ya inició el 28/12 y los vehículos pueden trabajar mediante la hoja adquirida.

**Criterio propuesto para QUIVO — reconocimiento íntegro al otorgar el derecho:** si al emitir la hoja el sindicato entrega íntegramente el derecho de circulación y no queda una prestación económica pendiente que deba reconocerse en otro periodo, el ingreso se devenga en esa fecha. Por tanto, las hojas emitidas y devengadas entre el 28 y el 31 de diciembre de 2026 se reconocen como ingresos de 2026, aun cuando pertenecen a la semana 01 de 2027 en el kardex.

No corresponde utilizar la cuenta de ingresos cobrados por anticipado solamente porque el campo de gestión operativa sea 2027.

La clasificación definitiva requiere ratificar la naturaleza de la obligación con la contadora. Si la hoja representara una prestación continua durante la semana, su devengo podría distribuirse entre ambos ejercicios; si existiera un cobro anterior al otorgamiento efectivo del derecho, podría corresponder un anticipo. Esas son excepciones que dependen del hecho económico, no del número de semana.

**No confundir:** un anticipo real es dinero recibido antes de que se cumpla la prestación o se otorgue el derecho que permite reconocer el ingreso. La mera etiqueta de una gestión operativa futura no convierte un cobro devengado en anticipo.

## 4. Asiento contable: venta de una hoja el 28/12/2026

**Supuesto:** el socio compra la hoja semanal por Bs 90 de contado y queda habilitado inmediatamente; el derecho se devenga íntegramente con la emisión.

| Código | Cuenta | Debe (Bs) | Haber (Bs) |
|---|---|---:|---:|
| 1.1.1.01.01 | Caja moneda nacional (M/N) | 90,00 | — |
| 4.1.1.01.01 | Venta de hojas de circulación semanal | — | 90,00 |
| | **Total** | **90,00** | **90,00** |

**Fecha contable del asiento:** 28/12/2026.  
**Gestión contable:** 2026.  
**Gestión operativa:** 2027.  
**Semana operativa:** 01.

No se registra un pasivo por anticipo ni se utiliza una cuenta por cobrar, pues en este ejemplo el ingreso está devengado y el importe se cobra íntegramente al contado.

### Distribución analítica de la hoja

| Fondo / destino | Importe Bs |
|---|---:|
| Administración | 57,00 |
| Pro-Canastón | 18,00 |
| Pro-Deporte | 3,00 |
| Pro-Festividad | 6,00 |
| FAS | 6,00 |
| **Total** | **90,00** |

La distribución por fondos se conserva en las dimensiones analíticas asociadas al mismo evento (o en sus líneas de ingreso, si así se implementa), de acuerdo con la naturaleza de cada fondo validada con la contadora. No genera un segundo ingreso ni una segunda entrada de caja.

Se registra el reparto de una sola hoja; no se repite al cambiar el ejercicio contable ni se confunde con la cuota Pro-Canastón adicional o los ahorros reembolsables.

## 5. Una operación, dos módulos, sin duplicidad

```mermaid
flowchart TD
    A["Venta de hoja Bs 90 — 28/12/2026"] --> B["Evento único y comprobante"]
    B --> C["Módulo operativo: gestión 2027, semana 01"]
    B --> D["Módulo contable: ejercicio 2026"]
    C --> E["Kardex, habilitación, nivelación y Canastón"]
    D --> F["Caja, Libro Diario, Mayor y EEFF 2026"]
    D --> G["Reporte de fondos y conciliación de caja"]
```

El evento único vincula el movimiento de caja, el asiento contable y la actualización del kardex. Consultar, imprimir, reimprimir o exportar el mismo comprobante no crea nuevos asientos.

## 6. Reportes y criterios de filtrado

### Reportes operativos — por gestión y semana de la obligación

| Reporte / función | Criterio principal |
|---|---|
| Kardex de hojas por socio y vehículo | Gestión operativa + semana + vehículo. |
| Historial de hojas adquiridas | Gestión operativa, semana, fecha real de compra y comprobante. |
| Control de habilitación | Semana operativa y requisitos de nivelación aplicables. |
| Alertas de hojas faltantes y nivelación | Gestión operativa y cumplimiento de reglas. |
| Canastón completo o medio Canastón | Cantidad de hojas válidas de la gestión operativa; aplicar mínimos y demás requisitos aprobados. |
| Kardex y alertas de frecuencias | Calendario y periodicidad propios del concepto; no confundir frecuencias semanales y anuales. |
| Resumen de hojas por línea, sector o vehículo | Gestión operativa, semana y sector. |

La hoja emitida el 28/12/2026 debe aparecer en el kardex 2027 como semana 01 pagada. Debe contar para el cumplimiento operativo de 2027 y no aumentar el número de hojas pagadas de 2026.

### Reportes contables y de tesorería — por fecha del asiento o movimiento

| Reporte / función | Criterio principal |
|---|---|
| Libro Diario | Fecha contable y gestión del asiento. |
| Libro Mayor | Fecha contable, cuenta y auxiliar. |
| Balance de comprobación | Periodo contable y saldos iniciales/finales. |
| Estado de Resultados | Periodo de devengado de ingresos, costos y gastos. |
| Balance General | Saldos de activos, pasivos y patrimonio al corte contable. |
| Flujo de efectivo | Fecha del flujo de efectivo real. |
| Reporte general de ingresos y egresos | Fecha y naturaleza del movimiento según la finalidad del reporte; excluir ahorro si corresponde al reporte acordado. |
| Arqueo diario y conciliación de caja | Fecha real del cobro o pago y caja/moneda correspondiente. |
| Distribución financiera por fondo/proyecto | Fecha contable y dimensión de destino; permitir también consulta por gestión operativa claramente identificada. |

El ingreso de Bs 90 devengado el 28/12/2026 figura en el Libro Diario, Mayor y Estado de Resultados de **2026**. El efectivo recibido pertenece al arqueo real de ese día. No debe trasladarse el cobro al 01/01/2027 ni cambiar su fecha.

Si un reporte incorpora ambas perspectivas, debe indicar claramente qué calendario utiliza cada filtro, subtotal y cifra. No sumar valores de dos vistas como si fueran ingresos independientes.

## 7. Ejemplo de cuatro operaciones en la semana 01

Todos los vehículos del ejemplo son distintos y cada hoja se devenga íntegramente al emitirse.

| Vehículo | Fecha real de venta/devengado | Gestión operativa | Semana | Gestión contable | Importe Bs |
|---|---|---:|---|---:|---:|
| V-001 | 28/12/2026 | 2027 | 01 | 2026 | 90,00 |
| V-002 | 30/12/2026 | 2027 | 01 | 2026 | 90,00 |
| V-003 | 31/12/2026 | 2027 | 01 | 2026 | 90,00 |
| V-004 | 02/01/2027 | 2027 | 01 | 2027 | 90,00 |

**Resultado operativo:** cuatro hojas pagadas en la semana 01 de 2027, por Bs 360,00.

**Resultado contable:** ingresos de Bs 270,00 en el ejercicio 2026 y Bs 90,00 en el ejercicio 2027. El ingreso total de las cuatro operaciones es Bs 360,00, no Bs 720,00.

La distribución contable es consecuencia de la fecha de devengado; no de la fecha de inicio del calendario operativo.

## 8. Datos y reglas de implementación

### Campos mínimos

- Identificador permanente de operación y comprobante.
- Identificador del socio, vehículo y responsable del pago, si corresponde.
- Concepto: hoja, frecuencia, nivelación u otro.
- Fecha y hora real del cobro.
- Fecha efectiva de emisión y habilitación.
- Fecha o periodo de reconocimiento del ingreso (devengado).
- Fecha contable y gestión contable del asiento.
- Gestión operativa y semana o periodicidad de la obligación.
- Importe, moneda y versión de la tarifa vigente.
- Identificador del asiento o asientos vinculados.
- Detalle analítico por fondo/proyecto.
- Estado, usuario, autorización y trazabilidad de cualquier corrección.

### Reglas obligatorias

1. Mantener calendarios contable y operativo independientes. No calcular la gestión contable a partir de la gestión de la hoja.
2. Calcular el ejercicio del asiento según su fecha contable y el reconocimiento según el devengado aprobado.
3. Determinar la semana de la obligación con el calendario operativo configurado, no con la semana ISO automáticamente ni con el número de semana del servidor.
4. En zona horaria boliviana (America/La_Paz), respetar el corte contable del 31/12 y la fecha de operación real.
5. Cobrar el valor de la hoja completo, sin abonos parciales, conforme a reglas confirmadas del sindicato.
6. Bloquear el cobro duplicado de una misma hoja por vehículo, concepto, gestión y semana, incluso si paga primero el propietario y posteriormente el chofer. Permitir los cobros de obligaciones distintas válidas.
7. Generar un solo asiento para cada evento de caja en este supuesto, con partida doble; si se generan asientos separados por devengo o ajuste, vincularlos al evento original y evitar duplicidades.
8. No crear una CxC por la sola existencia de una hoja faltante en el kardex. La regularización operativa y la obligación contable reconocida son conceptos diferentes.
9. No volver a registrar en enero los ingresos devengados y contabilizados en diciembre.
10. Conservar la fecha real y los valores históricos del comprobante; no modificar retroactivamente registros cerrados.
11. Si una hoja efectivamente se cobra antes de su devengado, aplicar la regla de anticipos aprobada, sin considerar todos los cobros de diciembre como anticipos por defecto.

## 9. Cierre contable, correlativos y arranque del sistema

- El Libro Diario de 2026 debe incluir las operaciones contables reales del 28 al 31 de diciembre, aunque correspondan a hojas operativas de 2027.
- Al cerrar 2026, los ingresos devengados de esas hojas se incluyen en el resultado de 2026; el efectivo propio pendiente permanece en el activo y se traslada a través del asiento de apertura según los saldos conciliados.
- Al abrir 2027, las cuentas nominales de ingresos, costos y gastos comienzan en cero. No se vuelve a reconocer el ingreso de una hoja ya contabilizada.
- Los correlativos contables aprobados reinician desde 1 el 01/01/2027. La numeración operativa de hojas 2027 inicia conforme al calendario del 28/12/2026. Las series no deben confundirse.
- El kardex 2027 conserva las hojas de la semana 01 ya pagadas, incluidos los comprobantes de diciembre.
- El arranque operativo en limpio del nuevo sistema el 28/12/2026 no equivale a cambiar el cierre contable al 27/12.
- La transición con el sistema anterior requiere respaldo y delimitación de operaciones del 28–31/12, conciliación y exclusión de registros duplicados. Los saldos de apertura deben aprobarse por separado; no inventar un asiento para cuadrar el corte.
- Mantener el precierre diario y el arqueo con bloqueo operativo; estos controles no sustituyen el cierre anual.

## 10. Criterios de aceptación QA

- [ ] La semana 01 operativa de 2027 comienza el 28/12/2026.
- [ ] Una hoja de Bs 90 emitida y devengada el 28/12 aparece en el kardex 2027, semana 01.
- [ ] Su asiento es fechado el 28/12/2026, con Debe Caja M/N y Haber Ingresos por hojas, usando los códigos indicados.
- [ ] El sistema no registra ese cobro devengado como anticipo por la etiqueta 2027.
- [ ] El arqueo del 28/12 presenta el efectivo real recibido y conserva su fecha.
- [ ] El Estado de Resultados de 2026 incluye el ingreso; el de 2027 no lo duplica.
- [ ] Una hoja emitida y devengada el 02/01/2027 pertenece a la semana 01 operativa y al ejercicio contable 2027.
- [ ] Las cuatro operaciones del ejemplo producen cuatro hojas operativas, Bs 270 de ingresos contables 2026 y Bs 90 de 2027.
- [ ] El reporte por fondos suma Bs 90 por cada hoja incluida, no Bs 180; la distribución no duplica el resultado.
- [ ] No se permite registrar dos veces la misma obligación al cambiar el pagador o reintentar una operación.
- [ ] El cierre y apertura no duplican cobros ni eliminan hojas del kardex.
- [ ] Los filtros y exportables identifican explícitamente el calendario aplicado.
- [ ] Si se registra un cobro antes del otorgamiento del derecho, el motor permite aplicar la política de anticipos autorizada.

## 11. Referencias y decisión pendiente

- Plan de Cuentas Integral QUIVO — Tiquipaya, propuesta V1.0.
- Aclaraciones de la contadora sobre el calendario de 52 semanas y el arranque operativo del 28/12/2026.
- Lineamientos QUIVO de ajustes, cierre y apertura de gestión V1.1.
- IFRS Foundation: [IFRS 15 — Revenue from Contracts with Customers](https://www.ifrs.org/issued-standards/list-of-standards/ifrs-15-revenue-from-contracts-with-customers/), como referencia técnica general del reconocimiento de ingresos al satisfacer una obligación, en un momento determinado o a lo largo del tiempo. Su cita no presume aplicación normativa obligatoria al sindicato.

**Ratificar con la contadora:** que la emisión de la hoja cumple íntegramente la obligación que origina el ingreso y que el reconocimiento no requiere distribución por días de prestación. La pertenencia de las hojas a la gestión operativa 2027 queda separada del tratamiento contable. Si la contadora determina otra política de devengado conforme al marco aplicable, se ajustará la regla contable sin modificar la gestión del kardex.

**Regla fundamental para los desarrolladores:** la gestión operativa determina a qué semana y año de cumplimiento pertenece una hoja; la gestión contable determina cuándo se reconoce su efecto económico. La venta de una hoja devengada en diciembre no se convierte en anticipo solo porque su semana operativa corresponda a enero del año siguiente.
