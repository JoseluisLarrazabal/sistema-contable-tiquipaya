<!-- Copia literal del documento del CEO, pasado por el CTO el 26-dic-2026. Propuesta que valida la contadora. El contraste con lo construido está en docs/plan-activos-reglas-ceo.md -->

# QUIVO | Sistema Contable Integral – Sindicato Mixto de Transportistas Tiquipaya

## Especificación funcional: activos fijos y depreciaciones

**Versión:** 1.0 — propuesta para validación de la contadora  
**Fecha:** 26/12/2026  
**Referencia:** Plan de Cuentas Tiquipaya V1.0, 18/12/2026, pp. 8–9, 19, 21, 27–28 y 30, y ajustes acordados en la revisión posterior.

## 1. Criterio contable

Los activos fijos del sindicato se encuentran identificados mediante cuentas de activo y registros individuales en el módulo de activos fijos. La estructura se organiza en tres niveles:

1. **Cuenta de activo fijo (1.2.3):** registra el costo o valor contable bruto del bien.
2. **Cuenta de depreciación acumulada (1.2.4.01):** específica para la cuenta de activo fijo depreciable que le corresponde. Es una cuenta correctora del activo, de naturaleza acreedora.
3. **Cuenta de gasto por depreciación (6.2.1.01):** genérica por categoría de activo, de naturaleza deudora. Puede recibir la depreciación de varios activos de la misma categoría.

La relación debe ser directa entre cada cuenta de activo fijo depreciable y su cuenta específica de depreciación acumulada. Varias cuentas de activo fijo pueden utilizar una misma cuenta de gasto por depreciación si pertenecen a la misma categoría.

La identificación contable individual de un inmueble o grupo de bienes no sustituye la ficha individual de cada activo físico. Varios bienes físicos de una misma categoría pueden compartir una cuenta contable y deben conservar su depreciación individual en el auxiliar.

## 2. Cuentas de gasto por depreciación

**Familia 6.2.1.01 – Depreciaciones y amortizaciones**

| Código | Cuenta genérica de gasto | Naturaleza |
|---|---|---|
| 6.2.1.01.01 | Depreciación de edificaciones | Deudora |
| 6.2.1.01.02 | Depreciación de obras complementarias | Deudora |
| 6.2.1.01.03 | Depreciación de muebles, enseres y equipos de oficina | Deudora |
| 6.2.1.01.04 | Depreciación de equipos de computación | Deudora |
| 6.2.1.01.05 | Depreciación de equipos de comunicación y radio | Deudora |
| 6.2.1.01.06 | Depreciación de maquinaria, herramientas y equipos | Deudora |
| 6.2.1.01.07 | Amortización de intangibles | Deudora |
| 6.2.1.01.08 | Depreciación de vehículos propios del sindicato | Deudora |
| 6.2.1.01.09 | Depreciación de otros activos fijos | Deudora |

La cuenta 6.2.1.01.06 deja de agrupar maquinaria, vehículos y otros activos. Se incorporan las cuentas 6.2.1.01.08 y 6.2.1.01.09 para separar estos conceptos. Se conserva el código 6.2.1.01.07 para amortización de intangibles, que no corresponde a depreciación de bienes tangibles.

## 3. Correspondencia entre cuentas

**Familia 1.2.4.01 – Depreciaciones acumuladas**

| Cuenta de activo fijo | Cuenta específica de depreciación acumulada | Cuenta genérica de gasto |
|---|---|---|
| 1.2.3.02.01 – Edificación Lavadero | 1.2.4.01.01 – Depreciación acumulada Edificación Lavadero | 6.2.1.01.01 |
| 1.2.3.02.02 – Edificación Edificio Múltiple | 1.2.4.01.02 – Depreciación acumulada Edificio Múltiple | 6.2.1.01.01 |
| 1.2.3.02.03 – Otras edificaciones | 1.2.4.01.03 – Depreciación acumulada de otras edificaciones | 6.2.1.01.01 |
| 1.2.3.03.01 – Obras complementarias Lavadero | 1.2.4.01.04 – Depreciación acumulada de obras complementarias Lavadero | 6.2.1.01.02 |
| 1.2.3.03.02 – Obras complementarias Edificio Múltiple | 1.2.4.01.11 – Depreciación acumulada de obras complementarias Edificio Múltiple | 6.2.1.01.02 |
| 1.2.3.08.01 – Muebles, enseres y equipos de oficina | 1.2.4.01.05 – Depreciación acumulada de muebles, enseres y equipos de oficina | 6.2.1.01.03 |
| 1.2.3.08.02 – Equipos de computación | 1.2.4.01.06 – Depreciación acumulada de equipos de computación | 6.2.1.01.04 |
| 1.2.3.08.03 – Equipos de comunicación y radio | 1.2.4.01.07 – Depreciación acumulada de equipos de comunicación y radio | 6.2.1.01.05 |
| 1.2.3.08.04 – Maquinaria, herramientas y equipos | 1.2.4.01.08 – Depreciación acumulada de maquinaria, herramientas y equipos | 6.2.1.01.06 |
| 1.2.3.08.05 – Vehículos propios del sindicato | 1.2.4.01.09 – Depreciación acumulada de vehículos propios del sindicato | 6.2.1.01.08 |
| 1.2.3.08.06 – Otros activos fijos | 1.2.4.01.10 – Depreciación acumulada de otros activos fijos | 6.2.1.01.09 |

La cuenta 1.2.4.01.11 es nueva: permite separar la depreciación acumulada de las obras complementarias del Edificio Múltiple respecto del Lavadero. No se modifica la numeración de las otras cuentas. Si la cuenta 1.2.4.01.04 ya contiene movimientos de ambos inmuebles, la contadora deberá conciliar y aprobar la distribución de saldos mediante los ajustes correspondientes, sin alterar registros históricos.

### 3.1. Activos no depreciables en esta estructura

- 1.2.3.01.01 – Terreno Lavadero.
- 1.2.3.01.02 – Terreno Apote.
- 1.2.3.01.03 – Terreno Edificio Múltiple.
- 1.2.3.03.03 – Construcciones y obras en curso, mientras no estén disponibles para el uso previsto.

Los terrenos no generan asientos de depreciación ordinaria. Las obras en curso no se deprecian hasta su puesta en condiciones de uso y su reclasificación a la cuenta de activo que corresponda. No se deben generar cuentas de depreciación acumulada para terrenos u obras todavía en curso.

## 4. Alta de nuevos activos fijos

El sistema debe distinguir dos casos.

### 4.1. Registro de un nuevo bien en una cuenta de activo existente

Ejemplo: la contadora registra una nueva computadora.

- Generar un identificador único y una ficha individual del bien.
- Seleccionar la cuenta de activo 1.2.3.08.02.
- Vincular automáticamente la cuenta de depreciación acumulada 1.2.4.01.06.
- Vincular automáticamente la cuenta genérica de gasto 6.2.1.01.04.
- No crear nuevas cuentas contables por cada computadora; el detalle individual vive en el módulo de activos fijos.

### 4.2. Creación de una nueva cuenta contable de activo fijo

Ejemplo: el sindicato incorpora un nuevo inmueble y requiere identificarlo mediante una cuenta propia.

Cuando se cree una cuenta contable nueva dentro de activos fijos, la contadora deberá definir si es depreciable o no y su categoría.

**Si es depreciable:**

1. Crear la cuenta de activo fijo con un código único disponible dentro de la familia correspondiente.
2. Crear su cuenta específica de depreciación acumulada dentro de 1.2.4.01, con un código único disponible y denominación que identifique el mismo activo o grupo.
3. Asociar una cuenta genérica de gasto por depreciación existente según la categoría del activo.
4. Si realmente no existe una categoría de gasto apropiada, permitir que la contadora apruebe una nueva cuenta genérica de gasto; no crear una por cada activo.
5. Guardar y validar la correspondencia de las tres cuentas antes de habilitar el cálculo y la contabilización de depreciaciones.

**Si no es depreciable:** registrar la cuenta de activo sin una cuenta de gasto por depreciación ni de depreciación acumulada.

Ejemplo ilustrativo de una nueva edificación (los códigos definitivos dependen de disponibilidad):

| Tipo | Código ilustrativo | Cuenta |
|---|---|---|
| Activo | 1.2.3.02.04 | Edificación nuevo inmueble |
| Depreciación acumulada | 1.2.4.01.12 | Depreciación acumulada Edificación nuevo inmueble |
| Gasto | 6.2.1.01.01 | Depreciación de edificaciones (existente) |

La creación podría asistirse automáticamente desde el sistema, pero requiere aprobación de la contadora. La creación de cuentas no debe alterar el catálogo sin autorización ni reutilizar códigos que tengan historial.

### 4.3. Datos mínimos de la ficha individual

- Identificador, descripción, categoría, ubicación y estado del activo.
- Cuenta de activo fijo, cuenta de depreciación acumulada y cuenta genérica de gasto.
- Fecha y costo de adquisición o valor contable aprobado.
- Fecha de disponibilidad para uso.
- Método, vida útil, tasa anual y valor residual, cuando corresponda, aprobados por la contadora.
- Depreciación acumulada inicial (si procede de gestiones anteriores).
- Depreciación del periodo, depreciación acumulada total y valor neto contable.
- Historial de altas, mejoras, reclasificaciones, depreciaciones y bajas.

No asignar tasas ni vidas útiles por defecto sin validación de la contadora. El alta de la ficha y el alta de una nueva cuenta contable son procesos distintos.

## 5. Generación del asiento de depreciación

El gasto puede registrarse periódicamente (por ejemplo, mensual) o mediante el ajuste anual de cierre, según la política aprobada. No hace falta una cuenta especial denominada «depreciación anual».

Ejemplo ilustrativo: depreciación anual de dos edificaciones, Bs 3.000 para Lavadero y Bs 5.000 para Edificio Múltiple.

| Cuenta | Debe (Bs) | Haber (Bs) |
|---|---:|---:|
| 6.2.1.01.01 – Depreciación de edificaciones | 8.000 | |
| 1.2.4.01.01 – Depreciación acumulada Edificación Lavadero | | 3.000 |
| 1.2.4.01.02 – Depreciación acumulada Edificio Múltiple | | 5.000 |
| **Total** | **8.000** | **8.000** |

El gasto es genérico y se consolida por categoría. La depreciación acumulada es específica y se diferencia por cuenta de activo. El auxiliar identifica el importe correspondiente a cada bien físico, incluso si varias fichas comparten cuentas.

La depreciación no es una salida de efectivo: no debe afectar caja ni bancos. El costo bruto del activo permanece en su cuenta y su depreciación acumulada se presenta como contracuenta.

## 6. Cierre de gestión y controles

- Evitar la doble contabilización de depreciaciones para un mismo activo y periodo. Si ya hubo asientos mensuales, el ajuste anual solo registra la diferencia que corresponda.
- Incluir el gasto de la gestión en el Estado de Resultados; al cierre se liquida con las demás cuentas de resultado.
- Mantener el saldo de depreciación acumulada de cada activo en el Balance General para las siguientes gestiones.
- Calcular el valor neto contable a partir del valor bruto menos la depreciación acumulada y, cuando corresponda, el deterioro acumulado.
- Respetar la base depreciable y los parámetros aprobados; impedir importes que excedan el máximo depreciable aplicable sin un ajuste aprobado y documentado.
- Al dar de baja o vender un activo, cancelar su costo y su depreciación acumulada correspondiente y determinar el resultado de la operación según el valor en libros y los importes recuperados.
- Conciliar el auxiliar de activos fijos con los saldos del Libro Mayor.
- Preservar el historial y generar asientos auditables con fecha, gestión, periodo, activo, cuentas, importe y autorización.

### Saldos históricos

El plan V1.0 identifica Bs 3.274,48 de depreciación acumulada histórica al 15/01/2026 (p. 30). Este importe debe conciliarse y distribuirse por activo antes de establecer los saldos de apertura definitivos; no debe registrarse íntegramente como gasto de la nueva gestión.

## 7. Criterios de aceptación para desarrollo

- [ ] Cada cuenta de activo fijo depreciable tiene una cuenta específica de depreciación acumulada y una cuenta genérica de gasto asociada.
- [ ] Dos cuentas de activo distintas pueden compartir una cuenta genérica de gasto, pero conservan cuentas de depreciación acumulada diferenciadas.
- [ ] Una nueva ficha de activo en una categoría existente hereda sus vínculos contables sin crear cuentas duplicadas.
- [ ] Una nueva cuenta de activo depreciable no queda habilitada para depreciar hasta verificar sus tres relaciones contables.
- [ ] Un terreno o una obra en curso no genera depreciación ordinaria.
- [ ] Los asientos generados cuadran, no duplican periodos y no afectan caja ni bancos.
- [ ] El reporte por activo muestra valor bruto, depreciación del periodo, depreciación acumulada y valor en libros.
- [ ] Los saldos del auxiliar concilian con las cuentas de activo y depreciación acumulada.
- [ ] Las altas de cuentas, parámetros de depreciación, ajustes y bajas tienen autorización y trazabilidad.

**Pendiente de validación:** política de depreciación, tasas, vidas útiles, valores residuales, periodicidad, saldos de apertura y códigos futuros. Esta especificación documenta la estructura contable y funcional propuesta; no certifica el tratamiento tributario aplicable.
