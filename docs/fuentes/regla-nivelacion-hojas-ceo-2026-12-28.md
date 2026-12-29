# QUIVO — Regla de contabilización de nivelación de hojas

**Proyecto:** Sistema Contable Integral del Sindicato Mixto de Transportistas Tiquipaya (SMTT)  
**Versión:** 1.0 — 28/12/2026  
**Destinatarios:** Equipo de desarrollo y contadora  
**Ubicación funcional:** Registro de ingresos → **Cobrar** (venta y regularización de hojas de circulación).

## 1. Objetivo

Actualizar la contabilización automática de la compra y nivelación de hojas de circulación, diferenciando tres operaciones:

1. Venta ordinaria de la hoja semanal.
2. Nivelación de hojas pendientes de semanas anteriores de la gestión operativa actual.
3. Nivelación de hojas pendientes de gestiones operativas pasadas.

Esta funcionalidad debe incorporarse al flujo existente de **Cobrar**, donde se gestionan las hojas, su pago y el kardex del socio/vehículo. **No debe incorporarse a Otros ingresos ni implementarse como un cobro genérico independiente.**

Reutilizar las funciones actuales de venta, calendario de gestión, tarifas, recibos, caja, medios de pago, kardex y contabilización; no reconstruir esos módulos ni crear registros paralelos.

## 2. Política operativa confirmada

Por política del sindicato, una hoja pendiente de compra o regularización **no genera un exigible contable ni una cuenta por cobrar**, tanto en la gestión actual como en gestiones anteriores.

- Las semanas pendientes son un control operativo del kardex.
- El paso del tiempo, el cierre semanal o el cierre de gestión no generan por sí mismos un ingreso ni una cuenta por cobrar por hojas.
- El ingreso correspondiente se reconoce al realizar el cobro efectivo de la hoja o nivelación, conforme a la política operativa informada para este proceso.
- Los asientos se registran en la fecha real del cobro y en el período contable que corresponda a esa fecha, no en la fecha antigua de la hoja.
- La gestión y semana de las hojas se mantienen como datos operativos de trazabilidad, aunque el cobro se haga después.
- No debe generarse un asiento mediante CxC de socios ni emplearse automáticamente la cuenta de nivelaciones por cobrar.
- Esta regla se limita a la venta y nivelación de hojas sin exigible. No modifica el tratamiento de otras deudas, préstamos o planes de pagos previamente reconocidos.

## 3. Actualización del Plan de Cuentas

Dentro de la familia **4.1.1.01 — Hojas de circulación y derechos de trabajo**, se propone la siguiente estructura:

| Código jerárquico | Código compacto | Cuenta contable | Acción |
|---|---|---|---|
| 4.1.1.01.01 | 4110101 | Venta de hojas de circulación semanal | Mantener existente |
| 4.1.1.01.02 | 4110102 | Ingresos por nivelación de hojas de la gestión actual | Precisar denominación de cuenta existente |
| 4.1.1.01.03 | 4110103 | Derecho de trabajo / hoja especial | Mantener existente, sin cambios |
| 4.1.1.01.04 | 4110104 | Ingresos por nivelación de hojas de gestiones pasadas | **Crear nueva cuenta imputable** |

### 3.1. Nueva cuenta: 4110104

- Clase: 4 — Ingresos.
- Grupo: 4.1 — Ingresos operativos.
- Subgrupo: 4.1.1 — Transporte y trámites.
- Familia: 4.1.1.01 — Hojas de circulación y derechos de trabajo.
- Código: 4.1.1.01.04.
- Nombre: Ingresos por nivelación de hojas de gestiones pasadas.
- Naturaleza: acreedora.
- Permite movimientos: sí, como cuenta de último nivel.
- Presentación: Estado de Resultados, ingresos operativos.
- Auxiliares: socio, vehículo, gestión y semana regularizada, identificador de cobro/recibo.

**Control previo:** comprobar que el código 4110104 continúa libre en el catálogo vigente del sistema y que los códigos existentes corresponden a estas cuentas. La creación y la precisión del nombre 4110102 deben aprobarse y registrarse por la contadora. Si existen movimientos históricos con 4110102, preservar su significado histórico, trazabilidad y denominación vigente al momento de su registro; no reclasificarlos ni reescribirlos automáticamente. Aplicar la nueva regla desde su fecha de vigencia.

No crear una cuenta nueva por cada año. Todas las gestiones pasadas utilizan 4110104; cada año se distingue mediante los datos auxiliares.

## 4. Selección automática de la cuenta

El sistema determina la cuenta por cada hoja incluida en el cobro, sin pedir a caja que elija manualmente una cuenta contable.

Utilizar la **gestión operativa y la semana vigentes según el calendario configurado del sindicato**, no simplemente el año calendario de la fecha de cobro. Una gestión operativa puede comenzar en diciembre del año calendario anterior.

| Condición | Concepto operativo | Cuenta de ingreso (Haber) |
|---|---|---|
| Hoja ordinaria de la semana operativa actual | Venta de hoja semanal | 4110101 |
| Hoja pendiente de una semana anterior de la misma gestión operativa | Nivelación gestión actual | 4110102 |
| Hoja pendiente de cualquier gestión operativa pasada | Nivelación gestiones pasadas | 4110104 |

Si el cobro está compuesto por hojas de distintas gestiones, clasificar cada línea por separado y acumular los importes por cuenta contable.

Las hojas correspondientes a semanas futuras, los cobros anticipados y el Derecho de trabajo no son nivelaciones; conservar sus reglas existentes. No reclasificar automáticamente esas operaciones como 4110102 o 4110104.

### Pseudológica funcional

```text
Por cada hoja seleccionada y válidamente cobrable:
    si gestión_hoja < gestión_operativa_actual:
        cuenta_ingreso = 4110104
    si gestión_hoja == gestión_operativa_actual:
        si semana_hoja < semana_operativa_actual:
            cuenta_ingreso = 4110102
        si semana_hoja == semana_operativa_actual:
            cuenta_ingreso = 4110101
        si semana_hoja > semana_operativa_actual:
            aplicar flujo existente de anticipos/hojas futuras
    si gestión_hoja > gestión_operativa_actual:
        aplicar flujo existente de anticipos/hojas futuras

Al confirmar el cobro:
    determinar el importe de cada hoja según la tarifa autorizada
    agrupar líneas por cuenta de ingreso
    generar Debe a la cuenta de caja/banco efectivamente utilizada
    generar Haber a las cuentas de ingresos correspondientes
    actualizar los registros del kardex por gestión y semana
    vincular recibo, movimiento de tesorería y asiento
```

El pseudocódigo establece la regla funcional; el equipo debe adaptarlo a la implementación existente. Las operaciones futuras deben seguir su propia regla de reconocimiento, que no se modifica en esta especificación.

## 5. Asientos automáticos

Los ejemplos usan Bs 90 por hoja de forma ilustrativa. La tarifa real aplicable se obtiene de las reglas de precio y vigencia ya autorizadas por la contadora; no asumir que todas las gestiones anteriores tienen el mismo precio ni habilitar modificaciones libres en caja.

### 5.1. Venta ordinaria de una hoja de la semana actual

| Código | Cuenta | Debe (Bs) | Haber (Bs) |
|---|---|---:|---:|
| 1110101 | Caja moneda nacional | 90,00 | |
| 4110101 | Venta de hojas de circulación semanal | | 90,00 |
| | **Total** | **90,00** | **90,00** |

### 5.2. Nivelación de 3 hojas de semanas anteriores de la gestión actual

| Código | Cuenta | Debe (Bs) | Haber (Bs) |
|---|---|---:|---:|
| 1110101 | Caja moneda nacional | 270,00 | |
| 4110102 | Ingresos por nivelación de hojas de la gestión actual | | 270,00 |
| | **Total** | **270,00** | **270,00** |

### 5.3. Nivelación de 10 hojas de una gestión pasada

| Código | Cuenta | Debe (Bs) | Haber (Bs) |
|---|---|---:|---:|
| 1110101 | Caja moneda nacional | 900,00 | |
| 4110104 | Ingresos por nivelación de hojas de gestiones pasadas | | 900,00 |
| | **Total** | **900,00** | **900,00** |

El kardex debe regularizar las diez semanas identificadas de la gestión correspondiente, no diez semanas indistintas de la gestión presente.

### 5.4. Cobro combinado

Ejemplo, si el flujo de Cobrar existente permite seleccionar conjuntamente una hoja corriente, dos hojas pendientes de la misma gestión y tres hojas de gestiones pasadas:

| Código | Cuenta | Debe (Bs) | Haber (Bs) |
|---|---|---:|---:|
| 1110101 | Caja moneda nacional | 540,00 | |
| 4110101 | Venta de hojas de circulación semanal | | 90,00 |
| 4110102 | Ingresos por nivelación de hojas de la gestión actual | | 180,00 |
| 4110104 | Ingresos por nivelación de hojas de gestiones pasadas | | 270,00 |
| | **Total** | **540,00** | **540,00** |

Si el flujo actual emite comprobantes separados por gestión, conservarlo y aplicar la misma clasificación por cada cobro. No es obligatorio desarrollar cobro combinado como nueva funcionalidad.

### 5.5. Medio de pago

Para efectivo en bolivianos utilizar 1110101 — Caja M/N. Para transferencia o QR ya acreditado, si el medio está habilitado en el sistema, utilizar 1110301 — Bancos y cooperativas M/N, con su auxiliar bancario correspondiente. Reutilizar la lógica existente para otros medios ya autorizados.

No registrar IVA ni retenciones automáticas en este flujo, conforme a la operativa informada del sindicato.

## 6. Experiencia de usuario: Registro de ingresos → Cobrar

Mantener la pantalla actual y adaptar únicamente las opciones y el resumen de cobro donde corresponda.

1. Seleccionar socio o vehículo.
2. Consultar las hojas y semanas pendientes en el kardex y su gestión.
3. Seleccionar las hojas que realmente se van a pagar. Distinguir semana ordinaria, nivelación de la gestión actual y nivelación de gestiones pasadas.
4. Mostrar los importes calculados según tarifa autorizada.
5. Mostrar el resumen del cobro por tipo y, cuando se trate de gestiones pasadas, por año.
6. Confirmar el medio de pago y el cobro.
7. Generar el comprobante, aplicar la actualización del kardex y contabilizar automáticamente.

### Ejemplo de resumen en Cobrar

| Detalle | Hojas | Total (Bs) |
|---|---:|---:|
| Venta semanal — gestión actual | 1 | 90,00 |
| Nivelación — gestión actual | 2 | 180,00 |
| Nivelación — gestión anterior | 3 | 270,00 |
| **Total a cobrar** | **6** | **540,00** |

La cuenta contable se resuelve internamente. Puede mostrarse en el detalle de auditoría o contabilidad, pero no se requiere un ComboBox de cuentas en el flujo ordinario de caja.

Los códigos operativos históricos 10000 (venta) y 10010 (nivelación; también se utilizó el alias 10000-01 en informes históricos) deben conservarse según el catálogo existente; no confundirlos con los códigos contables. No es necesario crear otro concepto genérico en Otros ingresos.

## 7. Kardex y reportes

### Kardex operativo

- Conservar el socio, vehículo, gestión, semana, tarifa aplicada, importe, fecha real de pago y referencia al recibo.
- Identificar las hojas vendidas ordinariamente y las regularizadas.
- Evitar contar una misma semana dos veces o cambiar la gestión original de la hoja.
- Diferenciar 45 hojas compradas + 3 regularizadas, en lugar de presentar el conjunto indistintamente como 48 hojas compradas.
- Las pendientes se mantienen como pendientes operativas, sin trasladarlas automáticamente a CxC.

### Reportes contables y económicos

En el reporte de ingresos del período de cobro, separar:

- Venta de hojas de circulación semanal — 4110101.
- Nivelación de hojas de la gestión actual — 4110102.
- Nivelación de hojas de gestiones pasadas — 4110104.

Dentro del último rubro, permitir identificar cada gestión de origen con los datos ya almacenados. No modificar los reportes contables cerrados de años anteriores.

### Ejemplo de reporte económico

| Concepto | Cantidad | Total (Bs) |
|---|---:|---:|
| Venta de hojas semanales | 100 | 9.000,00 |
| Nivelación de la gestión actual | 3 | 270,00 |
| Nivelación de la gestión anterior | 10 | 900,00 |
| **Total** | **113** | **10.170,00** |

## 8. Controles de implementación

- Revisar previamente las reglas actuales de Cobrar, el calendario operativo, el kardex y la generación de asientos. No modificar arquitectura o procesos ajenos a esta regla.
- Validar que la hoja esté pendiente y no se haya registrado ya un cobro válido para la misma unidad de control.
- Validar las cuentas imputables y activas y las tarifas autorizadas antes de confirmar.
- Mantener consistencia entre recibo, caja/banco, libro diario y kardex; evitar que un error o reintento registre un cobro o asiento doble/incompleto.
- Reutilizar la reversión/anulación existente. Si un cobro se anula, revertir el asiento y restablecer el estado operativo que correspondía a las hojas, conservando historial.
- Si se detecta una CxC histórica efectivamente contabilizada por estas hojas, no crear un segundo ingreso ni cancelar el saldo automáticamente: remitir a la contadora para conciliación antes de aplicar la regla a ese registro. La regla nueva no crea exigibles.
- La creación, vinculación y cambios de cuentas o tarifas quedan bajo los permisos existentes de la contadora.
- No alterar asientos históricos, saldos iniciales ni cierres anteriores.

## 9. Casos de prueba y criterios de aceptación

| Caso | Resultado esperado |
|---|---|
| Hoja actual, Bs 90 | Debe caja 90 / Haber 4110101 por 90. |
| Tres hojas de semanas anteriores de la misma gestión, Bs 270 | Debe caja 270 / Haber 4110102 por 270. |
| Diez hojas de una gestión pasada, Bs 900 | Debe caja 900 / Haber 4110104 por 900. |
| Pendiente sin pago, de cualquier gestión | Sin asiento, sin movimiento de caja y sin CxC. |
| Cambio de gestión operativa en diciembre | Clasificar con el calendario operativo vigente, aunque el año calendario sea distinto. |
| Nivelación de dos gestiones pasadas distintas | Misma cuenta 4110104; detalle separado por gestión y semana. |
| Cobro combinado, si ya está soportado | Cada tipo de hoja afecta su propia cuenta; total Debe = total Haber. |
| Cobro por banco acreditado, si habilitado | Debe a la cuenta bancaria correspondiente, no a caja. |
| Reintento o intento de cobrar hoja ya pagada | No duplicar recibo, asiento, ingreso ni regularización. |
| Anulación autorizada | Reversión trazable del movimiento original y actualización consistente del kardex. |
| Derecho de trabajo excepcional | Mantener cuenta 4110103 y flujo existente, sin clasificarlo como nivelación. |
| CxC histórica efectivamente encontrada | Bloquear la aplicación automática de un nuevo ingreso hasta conciliar. |
| Hoja de semana futura | Mantener la política previa aplicable a anticipos; no clasificar como nivelación. |
| Reporte de ingresos del período | Ventas, nivelaciones actuales y pasadas separadas; suma conciliable con caja/bancos y contabilidad. |

## 10. Alcance de la modificación

Crear únicamente la nueva cuenta 4110104 y precisar la cuenta existente 4110102; actualizar las reglas contables automáticas y la presentación pertinente dentro de **Registro de ingresos → Cobrar**. Mantener el resto del sistema y sus procesos existentes.

El criterio de clasificación por semana/gestión operativa y la nueva cuenta deben ratificarse en la configuración de la contadora antes de producción. La ausencia de exigible es la política operativa confirmada por el usuario; esta especificación no pretende pronunciarse sobre obligaciones legales o tributarias generales.

**Referencia interna:** Plan de Cuentas Tiquipaya V1.0, familia 4.1.1.01 (pág. 13) y equivalencias operativas de hojas/nivelaciones (págs. 31 y 33), actualizado por la decisión de separar las nivelaciones de gestiones pasadas de las correspondientes a la gestión actual.
