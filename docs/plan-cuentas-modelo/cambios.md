# Cambios del plan modelo y preguntas para la contadora

Plan modelo de QUIVO (DEC-01). Es una propuesta. La contadora lo revisa, lo ajusta y lo importa en el sistema vacío.
Esta lista es lo único que hay que revisar. El plan completo está en `plan_cuentas_modelo.csv`.

## Cómo está armado

- Código de 7 dígitos como el sistema actual: clase · grupo · subgrupo · cuenta (2) · subcuenta (2).
- Solo las cuentas del último nivel reciben movimientos.
- Los **fondos** (Administración, Pro-Canastón, Pro-Deporte, Pro-Festividad, FAS) **no son cuentas**. Son una marca aparte en cada movimiento.
- No hay retenciones ni NIT. No hay cuentas de impuestos nacionales.
- Clases: 1 Activo, 2 Pasivo, 3 Patrimonio, 4 Ingresos, 5 Costo de venta, 6 Gastos, 7 Otros ingresos y gastos (diferencia de cambio).
- Cuentas con auxiliar (hay que identificar a la persona u obligación): CxC, préstamos concedidos, proveedores, garantías, recaudaciones de terceros, ahorros de afiliados, préstamo en dólares.
- Cuentas en dólares: caja ingresos $us, caja ahorro $us, banco $us, ahorros por devolver $us, préstamo en dólares.

## Cambios frente al plan actual

| Antes | Ahora | Por qué |
|---|---|---|
| Honorarios en `122` (una agrupación de activo) | `6110201` gasto | Un gasto no puede ir a una agrupación de activo. `122` queda sin uso. |
| Impuestos e inmuebles en `21304` | Inmuebles `1210101` y `1210102` (activo). Impuesto por pagar `2130301`. Gasto del impuesto `6110901` | El código mezclaba activo, pasivo y gasto. `21304` no se reutiliza. |
| Derecho de uso de frecuencia en `61150` | `6110801` | Se imputaba a una agrupación. Ahora tiene cuenta propia. |
| Retiro de excedente de cooperativa en `61150` | Baja el pasivo `2120502` | Es dinero de terceros. No es gasto. |
| Neumáticos en `11309` (agrupación) | `1130901` (hoja) | Solo la cuenta del último nivel recibe movimientos. |
| `6115001` con radio móvil, representación, transporte, controles, seguro integrado y devoluciones de préstamos | Cuentas separadas: `6110304`, `6110701`, `6110601`, `6110602`, `6111101`. Devoluciones de préstamos bajan `2120201` | No se podía analizar el gasto. Devolver un préstamo no es gasto. |
| Devolución del FAS en gasto `6115007` | Baja el pasivo `2120504` | Si el FAS es dinero administrado, devolverlo baja una deuda. |
| Cuota mortuoria y comité consultivo juntos en `6110117` | Cuota mortuoria baja `2120501`. Ayudas `6115013` | Eran cosas distintas. `6110117` no se reutiliza. |
| `61150` | Ahora agrupa beneficios a afiliados (`6115005` bono de cumpleaños y cuentas nuevas desde `6115010`) | `6115001` a `6115007` no se reutilizan para otros usos. |
| Ahorros y fondos no separados | Ahorros de afiliados `2120401` y `2120402`, con auxiliar por afiliado | Es dinero por devolver. No es ingreso. |
| Dólares sin cuentas propias | Caja $us, banco $us, préstamo y ahorros en dólares | Se registra la moneda original y el tipo de cambio. |
| Sin cuenta de ajuste de cambio | `7110101` y `7210101` (diferencia en operaciones). `7110102` y `7210102` (ajuste al cierre) | La contadora pidió una cuenta de ajuste por moneda extranjera al cierre. |
| Sin depreciación acumulada | Grupo `12104`, una cuenta por clase de activo | Así se ve el valor neto. |
| Sin costo de venta | Grupo `511` | Para ver el margen de los materiales. |

Se conservan sin cambio: `1110102`, `11103`, `1110301`, `1120602`, `2120102`, `2120201`, `3110105`, `6110101`, `6130101`, `6115005`.

## Qué cuenta recibe cada concepto de ingreso

Códigos de concepto del catálogo actual. El detalle fino lo guarda el catálogo de conceptos, no el plan.

| Concepto | Cuenta |
|---|---|
| 10000, 20000 Hoja de circulación (Bs 90 y derecho de trabajo) | `4110101` |
| 10001 Frecuencia radiomóvil (Bs 54) | `4110102` |
| 10002, 10008 Frecuencia camionetas | `4110103` |
| 10003 Frecuencia volquetas (anual) | `4110104` |
| 10019 Cuota sindical | `4110201` |
| 10013 Aporte de línea | `4110202` |
| 10042, 10043 Pro-Canastón | `4110203` (ver pregunta 6) |
| 10006, 10041, 10045 Afiliaciones | `4110301` |
| 10020, 10030, 10032 Ingreso de nuevas líneas | `4110302` |
| 10004, 10005, 10023, 10038 Cambio de nombre, herramienta, modalidad | `4110303` |
| 10007, 10024, 10039 Habilitación FAS, certificación GNV, certificaciones | `4110304` |
| 10011 Alquiler de departamento | `4110401` |
| 10033, 10034 Alquiler de lavadero y auditorio | `4110402` |
| 10025, 10009 Servicio de transporte, tiquet lavadero | `4110403` |
| Letreros, panters, logos, libretas, 10017, 10018, 10040, 10050 | `4110501` (y su costo en `5110101` o `5110102`) |
| 10016 Reposición de material | `4110601` |
| 10014, 10035 Multas por inasistencia y retrasos | `4110602` |
| 10027, 10031 Otros ingresos | `4110603` |
| 10010 Nivelación de hojas, 10012 Plan de pagos | No es ingreso. Baja la CxC `1120101` o `1120102` |
| 10015, 10036 Garantías de departamento | No es ingreso. Sube el pasivo `2120102` |
| 10021 Devolución de préstamo de institución | No es ingreso. Baja `1120603` |
| 30000 Seguro social | No es ingreso si se entrega a un tercero: `2120503` (ver pregunta 7) |
| 40000 Ahorro de afiliado | No es ingreso. Sube `2120401` |
| 10026, 60001 Caja chica, devolución a caja o bancos | Traspaso entre cajas y bancos |

## Preguntas para la contadora

1. **Numeración de ingresos.** El plan actual no mostraba en qué clase van los ingresos. ¿Le sirve la clase 4 para ingresos y la 5 para costo de venta?
2. **Cuentas sin uso.** ¿Qué significaban `2120101`, `21301` a `21303` y `6115002` a `6115004`, `6115006`? Esta propuesta no las usa para no mezclar significados.
3. **Hojas faltantes.** ¿Se reconoce una cuenta por cobrar por las hojas faltantes (`1120101`)? Si no hay derecho de cobro, la cuenta no se usa.
4. **Préstamo en dólares.** ¿Es corto o largo plazo? Hoy está en el pasivo corriente (`2120201`). Los Bs 1.800 de interés mensual van en `6130101`. ¿Hay intereses devengados sin pagar (`2120301`)?
5. **Ahorros.** ¿Confirma que el ahorro es pasivo por socio y que la caja de ahorro Bs y $us va separada?
6. **Pro-Canastón.** ¿Es ingreso restringido (`4110203`) o dinero por entregar (pasivo)? Igual para el FAS (`2120504`): ¿es dinero administrado?
7. **Seguro social, cuota mortuoria y excedentes de cooperativa.** ¿Son dinero de terceros (pasivo, `21205`) como se propone?
8. **Efectivo en tránsito.** ¿Aprueba la cuenta transitoria `1110401` para el traspaso de caja a banco, o prefiere pasar directo de caja a banco?
9. **Banco en dólares.** ¿Existe una cuenta bancaria en dólares? Si no, se elimina `1110302`. Los dólares en custodia quedan en `11102`.
10. **Tipo de cambio.** ¿Qué saldos en dólares se ajustan al cierre y con qué cotización oficial? ¿Cómo se registra la diferencia entre tasa contable y tasa real? Se propone `7110101`/`7210101` para operaciones y `7110102`/`7210102` para el cierre.
11. **Planilla.** ¿Hay aportes patronales (`6110102`), aguinaldo, provisión de beneficios sociales (`21302`)? La planilla es básica y sin impuestos nacionales. ¿Se pagan a algún ente (Gestora, CNS)?
12. **Seguro integrado.** ¿Es un seguro pagado por el sindicato (gasto `6111101`) o un aporte que se recauda a los afiliados?
13. **Impuesto municipal.** ¿Se paga cada año como impuesto a la propiedad de inmuebles? ¿El gasto va en `6110901` y se acumula en `2130301`?
14. **Inmuebles y depreciación.** ¿Cuáles inmuebles tiene el sindicato (sede, departamentos, lavadero, auditorio) y con qué vida útil se deprecian? ¿Se deprecian los vehículos y equipos?
15. **Neumáticos y llantas.** ¿Son inventario para la venta (`1130901`) o compra para uso propio (gasto)?
16. **Hojas de ruta impresas.** ¿Se lleva existencia de hojas (formularios) como inventario o se registra como gasto de imprenta?
17. **Reportes a las bases.** ¿Qué rubros y subtotales quiere ver? Los rubros del CSV (columna `rubro_eeff`) son una primera propuesta.
18. **Cuentas incobrables y reservas.** ¿Necesita una previsión de incobrables o reservas de patrimonio? No se incluyeron.
19. **Honorarios.** ¿Los pagos a profesionales y servicios técnicos van todos a `61102`?
