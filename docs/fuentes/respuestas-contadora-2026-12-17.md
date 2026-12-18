# Respuestas de la contadora, entrega 02 (17-dic-2026)

Fuente: `QUIVO_Aclaraciones_Respuestas_Contadora_Tiquipaya_02.docx`, del 17-dic-2026 (consultas 27–38 y requerimientos adicionales). Lo entregó el CEO al CTO el 18-dic. El .docx queda fuera del repo. Este archivo resume lo que cambia el desarrollo y registra cómo lo aplica dirección técnica. Las «propuestas funcionales» del documento no son criterios aprobados.

## Lo que cambia el desarrollo

| Ref | Qué dice | Qué hacemos | Cuándo |
|---|---|---|---|
| RF-02.01 | Al 28-dic se piden 4 funciones P0: **venta de hojas**, **venta de frecuencias** (radiomóviles y volquetas), **egresos** y **pagos** | Nuevo orden del MVP (ver abajo). Arqueo, reportes y anulación siguen en el corte del 28-dic, después de las P0 | 28-dic |
| RF-02.02 | **La semana 01 de hojas de la gestión 2027 empieza el lunes 28-dic-2026** (y la entrega 01 fija exactamente 52 semanas por gestión). El ejercicio contable 2026 cierra el 31-dic. Fecha real y gestión/semana operativa son datos distintos | **Corrige la decisión del 14-dic (semanas ISO).** Con ISO, el 28-dic-2026 sería la semana 53 de 2026. Se pasa a un calendario operativo configurable por gestión: inicio (lunes) y cantidad de semanas. La regla por defecto es «la semana 1 es la semana de lunes a domingo que contiene el 1 de enero»; da el 28-dic-2026 para 2027 y conserva la semana 45 = 3-nov-2026 del recibo real. La fecha contable de la operación no cambia | Antes del 28-dic |
| RF-02.03 | Asientos, ítems y otras series se reinician en 1 cada 1 de enero, no el 28-dic. Falta definir qué series son anuales | Las series llevan un indicador «se reinicia cada año calendario». Los asientos se reinician por año. Las series de recibos (HR, AH, MV, EG) quedan configurables y, por defecto, continuas: el formulario preimpreso de HR trae numeración continua. La identidad de un documento pasa a ser serie + año + número | Antes del 1-ene |
| RF-02.04 | La impresora térmica pequeña es para los recibos de **ahorro**. Recibos de hoja y de ahorro separados | El recibo AH pasa a formato ticket térmico, con un ancho de 58 u 80 mm configurable. El ancho real lo cierra DEC-06 (Anett: modelo y marca de la impresora) | Antes del 28-dic |
| RF-02.06 | **Volquetas**: una frecuencia anual en diciembre, con importe que fija la contadora y un solo pago por gestión. **Radiomóviles**: frecuencia semanal de Bs 54, 52 por gestión. Taxis y minibuses: semanal según su régimen, sin extrapolar importes | Frecuencias como conceptos con periodicidad (semanal o anual) y kardex por vehículo, concepto y gestión. La anual bloquea un segundo pago de la misma gestión. Los importes son tarifas configurables; en demo y pruebas, ficticios | 28-dic (P0) |
| RF-02.01 «Pagos» | Registrar pagos sin duplicar obligaciones o gastos ya reconocidos. Alcance por confirmar | Para el 28-dic, un pago es un egreso cuyo concepto tiene una regla contable a pasivo (capital de un préstamo) o a gasto (intereses). El módulo de obligaciones con saldo por documento (CXP-01/02) llega en enero | 28-dic / enero |
| 33–34 | Préstamo en USD: capital pendiente estimado de USD 20.000, interés mensual de Bs 1.800, vencimiento agosto de 2027 y reprogramable. Es la única deuda financiera | Caso de prueba con datos ficticios: el interés no reduce el capital. El saldo real lo carga el sindicato en la apertura | Enero (CXP) |
| RF-02.05 | Mayor de CxC por socio: saldo inicial, debe, haber y saldo acumulado, con enlace al comprobante | Reporte en enero, sobre los auxiliares por persona que ya existen en el libro | Enero |
| 27–30 | Cierre al 31-dic; EEFF en enero; no hay fecha de entrega de saldos; validan auxiliares al corte | La apertura 2027 la carga la contadora en el sistema (CTB-03 / CFG-01) cuando tenga los saldos. No se asume que estén listos el 28-dic | Enero |
| 31–32, 38 | Conservar el histórico de Contabilidad Visual (desde mediados de 2022) en un respaldo aparte del sistema nuevo. Operar en limpio desde el 28-dic | Coincide con el 0 km: el histórico no entra al sistema. La extracción y el respaldo del sistema actual son un trabajo aparte, fuera de la cotización. Alcance, responsable y costo los define el CEO | Por decidir (CEO) |
| 35–37 | Planilla básica, sin impuestos nacionales ni bono de antigüedad. Hay formato de finiquito (enviado al grupo, no lo tenemos) | Proyecto 3 (planillas). Pedir el formato de finiquito | Febrero |
| P0 hojas | «Validación de nivelación anterior» | Bloqueo de la primera compra de la gestión si la anterior no llegó a 48 hojas (o 52 si hubo inactividad total). Lo fija la entrega 01 (consulta 03), que prevalece sobre la respuesta del CEO del 10-dic. Detalle en [`respuestas-contadora-2026-12-17-entrega01.md`](respuestas-contadora-2026-12-17-entrega01.md) | 28-dic |

## Nuevo orden hasta el 28-dic

1. Egresos (OPE-02), incluidos los pagos por concepto. En curso.
2. Calendario operativo de hojas (RF-02.02; 52 semanas fijas). Corrige el cobro de ventanilla ya mergeado.
2b. Nivelación de la gestión anterior: bloqueo de la primera hoja con carga inicial de «hojas 2026» por vehículo (entrega 01, consulta 03).
3. Frecuencias: radiomóvil semanal de Bs 54 con kardex propio y lista de pendientes de la semana; volqueta anual (RF-02.06).
4. Recibo de ahorro en ticket térmico (RF-02.04).
5. Correlativos anuales (RF-02.03), antes del 1-ene.
6. Configuración inicial (CFG-01): usuarios, conceptos, tarifas y cajas desde la interfaz. Sin ella el sindicato no puede cargar sus maestros (dependencia mínima de RF-02.01).
7. Apertura de caja y arqueo, anulación del mismo día, 4 reportes diarios, respaldo.

## Pendiente con la contadora

- Calendario de 2028 en adelante: confirmar que la regla por defecto («la semana que contiene el 1 de enero») es la del sindicato. En cualquier caso queda configurable.
- Qué series son anuales, además de los asientos.
- Ancho del ticket térmico (DEC-06).
- Tarifa de volquetas, fecha de cobro y qué pasa si no se paga. Régimen de taxis y minibuses.
- Qué se entiende por «pagos» en RF-02.01.
