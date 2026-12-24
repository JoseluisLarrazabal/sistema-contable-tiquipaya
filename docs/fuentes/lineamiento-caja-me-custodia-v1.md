# QUIVO | Caja en moneda extranjera, custodia y ajuste cambiario

**Proyecto:** Sistema Contable Integral del Sindicato Mixto de Transportistas Tiquipaya  
**Documento:** Lineamientos funcionales para desarrolladores  
**Versión:** 1.0 — 22/12/2026  
**Estado:** Propuesta para validación contable.

## 1. Contexto y objetivo

El sindicato puede recibir dólares estadounidenses como pago de operaciones propias, por ejemplo, por el ingreso de nuevas líneas. Estos dólares ingresan primero a caja en moneda extranjera y posteriormente pueden trasladarse a custodia propia, sin convertirlos en bolivianos ni depositarlos en un banco.

El sistema debe separar tres hechos económicos:

1. Recepción del efectivo y reconocimiento de la operación que origina el pago.
2. Traspaso interno del efectivo propio desde caja operativa a custodia.
3. Actualización de su valor contable en moneda nacional por diferencia de cambio.

**La custodia de efectivo propio no es un pasivo ni una cuenta de patrimonio.** El dinero sigue siendo propiedad del sindicato y constituye un activo. El cambio de ubicación no genera un ingreso adicional, un gasto ni una compra o venta de dólares.

## 2. Cuentas y auxiliares propuestos

| Código | Nombre | Naturaleza |
|---|---|---|
| 1.1.1.01.04 | Caja moneda extranjera | Activo, deudora |
| 1.1.1.01.04.0001 | Caja operativa M/E | Auxiliar de Caja M/E |
| 1.1.1.01.04.0002 | Efectivo propio M/E en custodia | Auxiliar de Caja M/E |
| 4.1.1.03.04 | Ingresos nuevos de líneas | Ingreso, acreedora |
| 4.2.1.02.02 | Ajuste por diferencia de cambio ganada al cierre | Ingreso por ajuste, acreedora |
| 6.3.1.02.02 | Ajuste por diferencia de cambio perdida al cierre | Gasto por ajuste, deudora |

Los auxiliares 0001 y 0002 son una propuesta nueva respecto del catálogo base. Se deben validar con la contadora y asignar códigos únicos, permanentes y consistentes con la estructura existente. Ambos auxiliares deben conciliar con la cuenta de control 1.1.1.01.04; no registrar el importe otra vez en la cuenta de control ni duplicar los saldos en reportes.

La custodia de dinero de terceros es un caso diferente y no debe mezclarse con custodia propia.

## 3. Ejemplo completo: pago en dólares por ingreso de nueva línea

### Supuestos didácticos

- Pago recibido: USD 1.000.
- Tipo de cambio aplicable al reconocimiento: Bs 6,96 por USD.
- Tipo de cambio aplicable al cierre: Bs 10,00 por USD.
- El pago constituye un ingreso propio, definitivo y devengado al recibirlo.
- Todo el efectivo se traslada a custodia y queda disponible al cierre.
- No se produjeron conversiones, retiros ni ajustes intermedios.

Los tipos de cambio son **hipotéticos**, no cotizaciones reales del BCB ni tasas predeterminadas que deban cargar los desarrolladores.

### 3.1 Asiento 1: recepción del efectivo

**Concepto:** ingreso de nueva línea pagado en moneda extranjera.

| Código | Cuenta / auxiliar | Debe Bs | Haber Bs |
|---|---|---:|---:|
| 1.1.1.01.04.0001 | Caja operativa M/E | 6.960,00 | — |
| 4.1.1.03.04 | Ingresos nuevos de líneas | — | 6.960,00 |
| | **Total** | **6.960,00** | **6.960,00** |

El sistema conserva simultáneamente:

- Moneda original: USD.
- Monto original: USD 1.000.
- Tipo de cambio aplicable: 6,96 Bs/USD.
- Equivalente contable: Bs 6.960,00.
- Fecha de reconocimiento y fecha de cobro.
- Identidad del socio, concepto, comprobante y auxiliar de caja.

**No se convierte físicamente el dinero.** La contabilidad expresa su equivalente en bolivianos y el control de caja/arqueo mantiene los dólares reales.

Si el pago no constituye un ingreso nuevo devengado, utilizar la contrapartida correcta: cobro de una CxC existente, anticipo, garantía reembolsable, aporte patrimonial u otra obligación según su sustancia y política aprobada. No reconocer ingresos dos veces.

### 3.2 Asiento 2: traspaso a custodia propia

**Concepto:** traslado efectivo de dólares propios de caja operativa a custodia.

| Código | Cuenta / auxiliar | Debe Bs | Haber Bs |
|---|---|---:|---:|
| 1.1.1.01.04.0002 | Efectivo propio M/E en custodia | 6.960,00 | — |
| 1.1.1.01.04.0001 | Caja operativa M/E | — | 6.960,00 |
| | **Total** | **6.960,00** | **6.960,00** |

El movimiento traslada USD 1.000 y su valor contable existente de Bs 6.960,00.

- Caja operativa USD: disminuye en USD 1.000.
- Custodia propia USD: aumenta en USD 1.000.
- Total Caja M/E: permanece en USD 1.000.
- El asiento no afecta el Estado de Resultados ni el patrimonio.
- El traspaso se registra cuando se realiza y confirma físicamente, con comprobante y responsable; no por el solo cambio de ejercicio.
- Si ya se encuentra en custodia, no repetir el traspaso.
- Si corresponde una nueva medición cambiaria, registrarla como ajuste diferenciado conforme a la política contable; no ocultar una diferencia de cambio dentro del traspaso.

### 3.3 Asiento 3: ajuste cambiario al 31/12

Cálculo:

- Saldo físico: USD 1.000.
- Importe en libros antes del ajuste: Bs 6.960,00.
- Importe actualizado: USD 1.000 × Bs 10,00 = Bs 10.000,00.
- Diferencia de cambio ganada: Bs 10.000,00 − Bs 6.960,00 = Bs 3.040,00.

| Código | Cuenta / auxiliar | Debe Bs | Haber Bs |
|---|---|---:|---:|
| 1.1.1.01.04.0002 | Efectivo propio M/E en custodia | 3.040,00 | — |
| 4.2.1.02.02 | Ajuste por diferencia de cambio ganada al cierre | — | 3.040,00 |
| | **Total** | **3.040,00** | **3.040,00** |

El ajuste cambia el equivalente en moneda nacional, **sin modificar las unidades USD**. No debe generar recibos de cobro, pagos físicos ni movimientos bancarios.

Si la tasa de cierre fuera inferior al valor contable, por ejemplo Bs 6,50/USD, el saldo se actualizaría a Bs 6.500,00 y existiría una pérdida de Bs 460,00:

| Código | Cuenta / auxiliar | Debe Bs | Haber Bs |
|---|---|---:|---:|
| 6.3.1.02.02 | Ajuste por diferencia de cambio perdida al cierre | 460,00 | — |
| 1.1.1.01.04.0002 | Efectivo propio M/E en custodia | — | 460,00 |
| | **Total** | **460,00** | **460,00** |

Este último ejemplo es alternativo; no se contabiliza junto a la ganancia del ejemplo anterior.

## 4. Efecto contable y patrimonial

| Etapa | Unidades USD en caja operativa | Unidades USD en custodia | Valor total en libros Bs | Efecto en resultado Bs |
|---|---:|---:|---:|---:|
| Cobro | 1.000 | 0 | 6.960,00 | +6.960,00 |
| Traspaso | 0 | 1.000 | 6.960,00 | 0,00 |
| Ajuste al cierre | 0 | 1.000 | 10.000,00 | +3.040,00 |

El ingreso propio por nueva línea y la ganancia cambiaria afectan el resultado; este se incorpora posteriormente al patrimonio mediante los asientos de cierre de gestión. **No se registra una contrapartida directa contra patrimonio por el traslado a custodia ni por la diferencia de cambio ordinaria.**

El efecto positivo conjunto de las operaciones del ejemplo es Bs 10.000,00 antes de considerar otras operaciones de la gestión. Esto no representa necesariamente el excedente neto total del sindicato.

## 5. Flujo funcional del sistema

```mermaid
flowchart TD
    A[Pago propio en USD] --> B[Registrar cobro y equivalente Bs]
    B --> C[Caja operativa ME]
    C --> D{¿Traslado físico confirmado?}
    D -->|Sí| E[Custodia propia ME]
    D -->|No| F[Mantener caja operativa]
    E --> G[Arqueo y conciliación por moneda]
    F --> G
    G --> H[Calcular ajuste cambiario al cierre]
    H --> I[Revisión y autorización contadora]
    I --> J[Asiento de diferencia de cambio]
    J --> K[EEFF y cierre de gestión]
    K --> L[Apertura con unidades USD y equivalente de cierre]
```

## 6. Datos y reglas para los desarrolladores

### Datos mínimos por movimiento

- Identificador del evento y comprobante.
- Fecha contable, fecha del hecho económico y gestión.
- Tipo de operación: cobro, traspaso, ajuste, egreso o reverso.
- Cuenta del plan de cuentas y auxiliar de origen/destino, cuando aplique.
- Moneda original, cantidad de unidades y equivalente en Bs.
- Tipo de cambio, serie, fecha de referencia y fuente.
- Identificación del socio o tercero, concepto, responsable y respaldo.
- Usuario que registra, autorización y estado.

### Reglas de integridad

1. Mantener por separado el saldo físico en USD y el valor contable en Bs.
2. Utilizar aritmética decimal exacta y guardar suficiente precisión en la tasa; los importes contables se expresan a dos decimales.
3. Obtener la cotización aplicable según la política aprobada por la contadora y conservar la fuente del BCB, fecha y serie exacta; no utilizar una tasa fija permanente ni cambiar retroactivamente las operaciones históricas.
4. El traslado entre auxiliares no debe alterar el saldo total de la cuenta de control ni registrar un ingreso o gasto.
5. Conciliar las unidades USD con los cortes de billetes del arqueo por caja/ubicación. Registrar responsables y constancia del traspaso.
6. Calcular diferencias cambiarias por cuenta, moneda y auxiliar monetario aplicable. Comparar el valor actualizado contra el importe efectivamente contabilizado antes del ajuste, no siempre contra el valor original de compra.
7. El módulo de cierre debe previsualizar el cálculo y el asiento propuesto; la contadora valida y autoriza antes de contabilizar.
8. Aplicar el principio de partida doble y bloquear duplicidades en cobros, traslados y ajustes. Un reintento técnico no debe crear un segundo asiento.
9. La apertura de nueva gestión conserva los USD existentes y su equivalente en Bs al cierre, sin repetir la diferencia ya contabilizada.
10. No permitir que el sistema envíe automáticamente a bancos el saldo en custodia propia. El depósito, retiro o conversión requiere operación real y confirmada.
11. Las correcciones se realizan mediante reversos o ajustes autorizados y trazables, sin alterar los asientos contabilizados.
12. Los reportes no suman la cuenta de control junto con los subtotales de sus auxiliares como si fueran saldos independientes.

## 7. Criterios de aceptación QA

- [ ] Al registrar el cobro del ejemplo, se visualizan USD 1.000 en caja y Bs 6.960,00 en contabilidad.
- [ ] El ingreso se reconoce únicamente una vez.
- [ ] El traslado confirmado reduce caja operativa y aumenta custodia por los mismos USD y Bs.
- [ ] La suma de ambos auxiliares concilia con Caja M/E; no existe doble contabilización.
- [ ] El ajuste a tasa 10,00 genera una ganancia de Bs 3.040,00 y mantiene intactas las unidades USD.
- [ ] El escenario alternativo a tasa 6,50 reconoce una pérdida de Bs 460,00.
- [ ] Los arqueos muestran USD por ubicación y cortes de billete; no confunden equivalentes en Bs con bolivianos físicos.
- [ ] Un ajuste cambiario no genera movimientos físicos ni modifica el importe original del recibo.
- [ ] El cierre y la apertura preservan las unidades USD y el equivalente en Bs sin duplicar resultados.
- [ ] El usuario autorizado puede revisar respaldos e historial de tasas, y el sistema bloquea cambios históricos no autorizados.

## 8. Referencias y asuntos por validar

- Plan de Cuentas Integral QUIVO — Tiquipaya, propuesta V1.0.
- Lineamientos Ajustes, Cierre y Apertura — V1.1.
- Norma de Contabilidad boliviana N.º 6: [Tratamiento contable de las diferencias de cambio y mantenimiento de valor](https://impuestos.com.bo/norma-de-contabilidad-6/).
- IAS 21, párrafos 21, 23 y 28: [The Effects of Changes in Foreign Exchange Rates](https://www.ifrs.org/content/dam/ifrs/publications/pdf-standards/english/2024/issued/part-a/ias-21-the-effects-of-changes-in-foreign-exchange-rates.pdf) (referencia técnica; no presume aplicación obligatoria para el sindicato).
- BCB: [Tipo de cambio oficial diario](https://www.bcb.gob.bo/bcb_tco_publico_ultima_cotizacion.php).

Validar con la contadora: auxiliares de caja/custodia, criterio específico del ingreso por nueva línea, serie cambiaria, fecha y método de medición, definición del responsable de custodia, frecuencia de los ajustes y política de cierre.

**Conclusión funcional:** ingreso propio → caja M/E → custodia propia si procede → ajuste cambiario autorizado → resultado de gestión → patrimonio mediante cierre. No confundir custodia con aporte patrimonial, ingreso adicional, pasivo de terceros ni depósito bancario.
