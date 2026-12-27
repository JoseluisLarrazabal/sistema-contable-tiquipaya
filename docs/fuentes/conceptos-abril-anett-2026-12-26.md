# Conceptos de la «hoja de trabajo abril» (Anett, 26-dic-2026, PR #140)

El PR cargaba 70 conceptos nuevos con importe libre y sin cuenta ni fondo. El CTO aprobó el contenido del PR el 27-dic. Se integra así: **un concepto que ya existe con otro nombre no se repite**, porque saldría dos veces al cobrar, un concepto usado no se borra y lo cobrado con el repetido quedaría sin asiento.

| De los 70 | Cantidad | Qué se hace |
|---|---|---|
| Ya están en el sistema con su cuenta y su fondo | 56 | Se usa el que hay (tabla de abajo) |
| Estaban en la configuración esperando el precio | 4 | Quedan «listo» con importe libre, solo Contabilidad y Administración |
| Esperan el precio y además encender su cuenta | 1 | `10007` Habilitación FAS: encender `4110406` en «Plan de cuentas» |
| Tienen su propia pantalla, no llevan concepto | 4 | Plan de pagos, viáticos, caja chica del Tribunal de Honor, elaboración de panters |
| Falta una respuesta de la contadora | 5 | Ver «Por responder» |

## Equivalencias

**Ingresos**

| Abril | En el sistema |
|---|---|
| Venta de hoja de circulación semanal | `10000` Hoja de ruta (Bs 90, marca la semana y reparte a los fondos) |
| Nivelación de hojas 2025 | `10010` Nivelación de hojas; nada de 2025 se carga |
| Venta de frecuencia radiomóvil | `10001` |
| Alquiler departamento, lavadero, auditorio | `10011`, `10033`, `10034` |
| Reposición de material | `10016` |
| Cambio de nombre, cambio de herramienta, afiliación radiomóvil, multa por inasistencia | `10004`, `10005`, `10006`, `10014`: importe libre desde este cambio |
| Habilitación FAS | `10007`: espera encender su cuenta |
| Amortización plan de pagos socios | Pantalla «CxC y CxP»: cobrar una cuota no es un ingreso (23-dic) |

**Egresos**

| Abril | En el sistema |
|---|---|
| Aportes sindicales y otros | `EG-6115008` |
| Beneficios sociales | `EG-6110102` |
| Bono de cumpleaños | `EG-6115005` |
| Colaboración a instituciones y OTB | `EG-6111102` |
| Deporte, habilitaciones, arbitrajes y tarjetas | `EG-6115006` |
| Dietas de directorio, de Tribunal de Honor | `EG-6110108`, `EG-6110109` |
| Gastos de representación, notariales, varios | `EG-6115001-10`, `EG-6110502`, `EG-6115001-5` |
| Intereses pagados de préstamos | `EG-6130101` |
| Mantenimientos y reparaciones | `EG-6110902` |
| Material de escritorio, de limpieza y bioseguridad | `EG-6110201`, `EG-6110203` |
| Órgano fiscalizador | `EG-6111101` |
| Pago de alquiler | `EG-6110601-2` |
| Servicio de transporte | `EG-6115001-7` |
| Refrigerios (oficina, autoridades, refrescos: tres filas) | `EG-6110208` |
| Resguardo de paradas y aportes a Tránsito | `EG-6111103` |
| Agua, asesoría legal, energía, telefonía | `EG-6110303`, `EG-6110402`, `EG-6110302`, `EG-6110301` |
| Controles y tiqueos, operador radiomóvil | `EG-6115001-8`, `EG-6115001-9` |
| Servicios dominicales | `EG-6110108-2` |
| Sistema contable | `EG-1250101` |
| Sueldos personal administrativo | `EG-6110101` |
| Viáticos directorio | Pantalla «CxC y CxP»: se rinde cuenta |
| Reembolso caja chica del Tribunal de Honor | Pantalla «Traspasos» |
| Elaboración de panters, letreros y logotipos | Pantalla «Comprar materiales» |

**Materiales:** los letreros, panters, logo radiomóvil y la libreta de abril (19) son los artículos que ya están, con su precio y existencia.

## Por responder (contadora)

1. **Venta prematura** (`10037`): ¿qué se vende y cuándo cuenta como ingreso?
2. **Derecho de trabajo** (`20000`): ¿se cobra aparte o es parte de la hoja? El CEO pidió no cargarlo hasta confirmarlo.
3. **Devolución del FAS** (`EG-6115007`): ¿de quién es ese dinero?
4. **Insumos y abarrotes del Canastón** (`EG-6115004`): ¿entran a inventario o son gasto directo?
5. **Adhesivos de libreta** (`10040`, `10050`): precio de cada uno. La fila de abril no dice cuál de los dos es.
6. **Habilitación FAS** (`10007`): precio, y confirmar que se enciende `4110406`.

## Otros conceptos con importe libre

La misma regla se aplicó a los demás que solo esperaban precio: `10009` tiquete de lavadero, `10013` venta de línea, `10020` ingreso de línea nueva, `10023` doble herramienta, `10024` certificación GNV, `10025` servicio de transporte, `10035` multa por retraso, `10038` cambio de modalidad, `10045` afiliación volquetas y `10051` multa por inasistencia de radiomóvil. Cuando la contadora dé un precio, se pone en Configuración y pasan a cobrarse también en ventanilla.
