# Requerimientos de Anett (21-dic-2026)

Documento «Sugerencias, aclaraciones, mejoras de interfaz y sistema», pedido por el CTO. Anett lo marca como **propuesta**, sujeta a la contadora. Todas las tareas están asignadas a Anett en Linear. Los ejemplos con nombres no se copian aquí.

| Qué pide | Contra lo construido | Seguimiento |
|---|---|---|
| Código visible del socio y su vehículo, `SOC-PLACA-APELLIDO`, y del proveedor, `PRO-…`. Se genera solo, el identificador interno no cambia, y un nombre repetido lleva correlativo | No existe. Hoy el código es interno y la placa identifica al vehículo | ID-03 (SIS-148) |
| Códigos para bancos, activos, inventario, inmuebles, trabajadores, préstamos y fondos | No existe | ID-04 (SIS-149) |
| No crear una cuenta contable por persona | Igual: las cuentas llevan auxiliar por persona | — |
| Crear un socio o proveedor no genera asiento ni deuda; tampoco las hojas pendientes | Igual | QA-06 (SIS-157) |
| Reporte del plan con saldos por clase, grupo, subgrupo y familia; A4 horizontal, PDF y Excel | Falta. Sumas y saldos existe por cuenta | REP-06 (SIS-144) |
| Las 52 semanas en cuadros seleccionables: verde, rojo y azul | Los cuadros existen, con otros colores. Al nivelar se cobra todo lo que falta, sin elegir semanas | KAR-06 (SIS-150) |
| Varias semanas en un solo recibo | Frecuencias: sí, en la rama de nivelación. Hoja de ruta: una por semana | AUX-07 (SIS-143) |
| Un solo cobro con hojas, multas y cuotas | No existe | AUX-07 (SIS-143) |
| Año y medio sin trabajar: 52 + 26 = 78 semanas, sin Canastones pasados | En la rama de nivelación | DEC-30 (SIS-151), decidido |
| Nivelar gestiones distintas en un único cobro | **Distinto:** un recibo por gestión, de la más antigua a la más nueva | KAR-06 (SIS-150) |
| Avisos: el ahorro ordinario termina el 30 de noviembre; el Canastón, el último sábado de la semana 52 | La fecha del Canastón ya decide el derecho. No hay avisos | AHO-04 (SIS-152) |
| La auxiliar registra ahorro solo y consulta el kardex de ahorro; devoluciones con otro permiso | Aprobado por el CEO. Hoy solo cobra ahorro junto con la hoja | DEC-31 (SIS-153) |
| Fondo Común separado de Administración | Ya existe como Bolsa Común. Falta confirmar que es el mismo | DEC-32 (SIS-154) |
| Distribución por fondo editable desde la pantalla | El reparto entre varios fondos ya se edita, concepto por concepto. Se construye una versión corta, para cambiar varios a la vez | CFG-02 (SIS-147) |
| Solo la contadora cambia tarifas, con precio anterior, nuevo, vigencia y usuario | Igual | QA-06 (SIS-157) |
| El asiento de caja a banco nace al confirmar el depósito | **Distinto:** nace al cerrar el día (CEO) | DEC-29 (SIS-145) |
| Número con año, `RC-2026-0001` | Se reinicia cada año; se escribe con serie y número, y con el año al citar otra gestión | NUM-03 (SIS-155) |
| Hojas de 2027 cobradas en diciembre como anticipo | **Distinto:** ingreso de 2026 (CEO) | DEC-24 (SIS-136) |
| Canastón: multas, cuota sindical de Bs 60 y Pro-Canastón de Bs 140, además de las 48 semanas | Solo se controlan las semanas | DEC-33 (SIS-156) |
| Orden de la capacitación | — | CAP-01 (SIS-47) |

El reparto 57/18/3/6/6 son **bolivianos de una hoja de Bs 90**, no porcentajes.
