# Aclaraciones del CEO (21-dic-2026)

Documento de una página, «Aclaraciones sistema contable 21 dic». No tiene datos personales. Qué dice, qué cambia y qué falta preguntar.

| # | Qué dice | Contra lo construido | Qué se hace |
|---|---|---|---|
| 1 | Todo el efectivo del día se lleva al banco a la mañana siguiente y la caja empieza en cero | `/caja/traspasos` ya registra el depósito, pero hay que escribir el importe a mano | Proponer el depósito con el saldo del cierre anterior. Lo confirma una persona, con la boleta: nunca es automático (la contadora lo dejó pendiente el 17-dic) |
| 2 | La correlatividad y todos los comprobantes empiezan de cero cada 1 de enero | Las series son continuas | Series anuales: [`../plan-correlativos-anuales.md`](../plan-correlativos-anuales.md). Tiene que estar antes del 1-ene |
| 3 | La gestión cierra contablemente el 31-dic-2026, pero la semana 1 de hojas empieza el «28/10/26». Esas hojas se registran como anticipos | El calendario usa el **28-dic-2026** | Se toma «28/10» como error de tipeo: la contadora escribió «lunes 28-dic-2026» el 17-dic, el 28-oct es miércoles y un recibo del 3-nov es de la semana 45. **Confirmar.** Los anticipos resuelven DEC-24: cuenta `2150101` |
| 4 | La frecuencia no tiene distribución entre fondos, pero la contadora lo explica el 22-dic | Por defecto, completa a Administración | Sin cambio hasta su respuesta (DEC-25) |
| 5 | Nivelar es pagar todas las hojas del tiempo sin trabajar: un año y medio son 52 + 26. No da derecho al Canastón de gestiones pasadas | Se cobra solo la gestión anterior: 52 si no compró ninguna, o lo que falte para **48** si compró alguna | **Hay diferencia de dinero.** Con 26 hojas compradas, el CEO cobra 26 y el sistema 22 (48 − 26), y no se cobran gestiones más antiguas. Se pregunta antes de cambiarlo, porque la contadora fijó el mínimo de 48 el 17-dic |

## Respuestas de la misma noche (21-dic)

| Pregunta | Respuesta | Efecto |
|---|---|---|
| ¿28 de octubre o de diciembre? | **28-dic-2026**. «28/10» era un error (CTO) | Ninguno: el calendario ya es ese |
| ¿Compró 26 hojas y paga 26 o 22? ¿Y con 40? | Tiene que **llegar a 48**, para el Canastón y para seguir trabajando (CEO) | Ninguno: paga 22 y 8, como está construido. Reemplaza el «52 + 26» del documento cuando el vehículo compró alguna hoja; con cero hojas siguen siendo 52 (contadora, 17-dic) |
| Si faltó más de una gestión, ¿se cobran todas? | **Sí, sin límite** (CEO) | Cambia: hoy solo se exige la anterior. [`../plan-nivelacion-frecuencias-2.md`](../plan-nivelacion-frecuencias-2.md) |
| ¿A qué precio? | Sin consultar. Se pregunta el 22-dic | Mientras tanto, el precio vigente el día del pago |

Anett envió además un recibo real de frecuencia: **un solo recibo por cuatro semanas** (cantidad 4, «Semana 49, 50, 51 y 52»), con el mismo formato RECIBO-COBRO del ahorro. El sistema emite uno por semana: se corrige en el mismo plan. La foto tiene datos personales y no se versiona. Confirma además que el 21-dic-2026 es la semana 52.

### Frecuencias y Canastón (contadora, por Anett, 21-dic)

«Frecuencias de radiomóviles, volquetas y hoja de ruta manejan el mismo formato y se cobra el total de semanas para poder nivelarse para poder recibir su canastón». El CTO confirma que es **lo último acordado con la contadora**: reemplaza la respuesta del 17-dic, que excluía al radiomóvil del Canastón. **Es la misma regla para todas las modalidades**, volquetas incluidas: mínimo 48 semanas y todos pueden nivelarse (CTO, 21-dic). Diseño en [`../plan-nivelacion-frecuencias-2.md`](../plan-nivelacion-frecuencias-2.md), parte C.

### Cierre de caja (contadora, por Anett, 21-dic)

Después del arqueo del día se crea automáticamente el asiento que pasa el dinero a la cuenta de banco, y la caja empieza en 0,00. Reemplaza el punto 1 de arriba («nunca es automático»). Diseño en [`../plan-cierre-a-banco.md`](../plan-cierre-a-banco.md).

**CEO, 21-dic, 20:13:** «tiene que ser posible cerrar día», porque después se hace el arqueo, y «luego de validar el arqueo, el asiento automático de caja como primer asiento del día siguiente». Orden: cerrar el día, contar, validar, pase a banco con fecha del día siguiente. Motivo (20:14): sin cierre ni arqueo «podría aún anular y sacar plata».

**Flujo que envió a las 20:17:** 1) precierre diario: se bloquean las operaciones ordinarias y se congela el saldo; 2) arqueo contra el saldo congelado; 3) regularización de diferencias con asientos de ajuste autorizados, sin modificar los registros originales; 4) cierre definitivo: se bloquea el día y se conserva el historial. Ejemplo: sistema 10.000, contado 9.980, faltante 20. Si se corrige el arqueo se conservan el conteo original, la corrección, el motivo, la fecha y el usuario.

**Aprobó las cuatro reglas propuestas** (por medio del CTO, 21-dic): Contabilidad prepara el ajuste y Administración lo autoriza, y son dos personas distintas; el importe sale del arqueo; se puede cerrar el día con el faltante en investigación; después del cierre definitivo el día no se reabre y los errores se corrigen con una anulación en otro día, solo de Administración.

### Devengado y dos calendarios (CEO, 21-dic, lo último que envió)

- Los ingresos y gastos se registran en la gestión en que se generan, no en la que se cobran o pagan.
- **Gestión contable:** 1 de enero al 31 de diciembre. Diario, mayor, estados financieros, cierre y apertura. **Gestión operativa:** 52 semanas. Kardex de hojas y de frecuencias, nivelaciones y Canastón. Son independientes. Así está construido desde el 18-dic.
- Ejemplo: la hoja 01 de 2027 vendida el 28-dic-2026 por Bs 90 es **ingreso de 2026** y hoja de 2027. Una sola operación alimenta los dos módulos.
- El ejemplo aclara que falta la ratificación de la contadora. **Contradice el punto 3 de su documento** («se registran como anticipos»). Vale lo último, que además es lo que hace el sistema. Ver [`../plan-anticipos.md`](../plan-anticipos.md).

- Reglas generales que envió después: la gestión contable sale de la fecha de reconocimiento y la operativa, del calendario de 52 semanas; pueden ser distintas en una misma operación; los cobros anticipados son pasivo hasta que se devenguen; cambiar de gestión no duplica ingresos, gastos ni caja.
- Asiento de ejemplo de la hoja 01 de 2027, con fecha 28-dic-2026: Debe `1110101` 90, Haber `4110101` 90. El 1-ene no se vuelve a registrar el ingreso. Es el asiento que genera el sistema con la regla de la hoja del plan modelo. Sigue «sujeto a confirmación de la contadora».
- Las dos cosas son compatibles: si la hoja se devenga al emitirla, no es un cobro anticipado. La regla del pasivo queda para otros cobros, como un alquiler pagado por adelantado (`2150102`). Pasarlos a ingreso necesita un asiento de ajuste (CTB-04, enero).
- Si la contadora confirma, el caso `hoja_2027_anticipo_90` de `asientos_guia.csv` cambia a ingreso y se quita `reconocer_ingreso_anticipo_90`.

### Ahorro (CEO, 21-dic, por confirmar el 22-dic)

Dice que todo lo de caja va al banco, que «la cuenta del debe es la del ahorro» y que el ahorro lleva subcuentas por socio. Adjunta un ejemplo: caja `1110101` 100 al debe; ingreso por hojas `4110101` 90 y ahorros por devolver `2140101` 10 al haber.

| Punto | Contra lo construido |
|---|---|
| 90 de ingreso y 10 de pasivo | Igual |
| Subcuenta por socio | Ya existe: `2140101` lleva auxiliar por persona, sin crear una cuenta por socio en el plan |
| Los 100 en una sola caja `1110101` | **Distinto.** El sistema pone 90 en `1110101` y 10 en la caja de ahorro `1110105`, en dos recibos y dos asientos. Así lo piden el plan V1.0 del CEO (pág. 25), su respuesta del 10-dic y el arqueo separado. No se cambia salvo confirmación |
| El ahorro va al banco | **Distinto.** Hoy la caja de ahorro no se traspasa. Lectura propuesta: Debe `1110303` (fondos bancarios de ahorro separados, hoy inactiva), Haber `1110105` |

## Decisiones de la noche del 21-dic

Se le mandaron al CEO y a Anett sus respuestas lado a lado. Prevalece la del CEO (CTO, 21-dic).

| Tema | Decisión | Falta |
|---|---|---|
| Hojas de 2027 cobradas del 28 al 31 de diciembre | **Ingreso de 2026**, el día de la venta. No es anticipo | La valida con la contadora el 22-dic |
| Pase de caja a banco | Automático al cerrar el día, con fecha del día siguiente. Si no se deposita, se anula el pase y se registra el depósito el día real | Feriados: con la contadora |
| Ahorro sin hoja | **Se aprueba lo de Anett:** la auxiliar puede registrar ahorro solo, emitir su recibo y consultar saldo y movimientos. Las devoluciones tienen permiso aparte. Reemplaza lo que el CEO respondió el 10-dic (punto 6.2) y DEC-03 | Construirlo (SIS-153) |
| Año y medio sin trabajar | 52 + 26 = **78 semanas**. Reemplaza «con cero hojas siguen siendo 52» de arriba | Confirmarlo con la contadora, que el 17-dic dijo otra cosa |

## Últimos mensajes del 21-dic

| Tema | Qué dijo el CEO | Qué se hace |
|---|---|---|
| Nivelación y hoja de ruta | «Cuando se nivele no se da hoja, solo cuando paga para trabajar» | Las semanas ya pasadas salen en un solo recibo, sin hoja de ruta. La actual y la siguiente, con su hoja |
| Cuánto paga quien vuelve | «Si no trabaja 2 años, 3 meses y 1 semana debe pagar el total de semanas» | Igual a lo construido: 52 + 52 + 14 = 118. Sin respuesta expresa: quien compró **alguna** hoja en el año anterior, ¿paga también las semanas ya pasadas del año en curso? Hoy no |
| Hoja y recibo | «Una cosa es la hoja y otra el recibo» (CTO) | Hoy la hoja de ruta lleva el número HR y no sale un recibo aparte. Falta separar los dos documentos (AUX-07) |
| Futuro de la hoja de ruta | QUIVO CONTROL la reemplazará, por acuerdo ya cerrado con el sindicato: más adelante no se imprimirá (CTO). Sin fecha | El cobro y su recibo no pueden depender de imprimir la hoja. No se construye la conexión todavía |
| Quién administra | No hay nadie de Administración en el sindicato: la única con ese papel es la contadora | [`../plan-roles.md`](../plan-roles.md) |
| Quién modifica | Contadora, auxiliar y secretaria extraordinaria de ahorro. El delegado solo ve y vende hojas. Los fiscalizadores solo ven. El superadministrador (QUIVO) también modifica | Reemplaza su respuesta del 10-dic (8.1, «solo tres perfiles») y coincide con la contadora del 17-dic |
| Banco | Hay una sola cuenta; todo pasa a esa. Tiene que poder configurarse, por si abren otras | Ya es así: cada caja tiene su banco de destino en Configuración. Lo podrá cambiar la contadora |
| Feriados | De acuerdo hasta consultarlo. Dentro del día se podría «modificar o borrar» el asiento automático | La contadora **anula** el pase ese mismo día: el dinero vuelve a la caja y queda el rastro. No se borra |

| Contable y operativo (22:31) | El dinero entra contablemente a caja y operativamente va a un proyecto o a la Bolsa Común | Es la diferencia entre cuenta y fondo. Ya está en el diseño |
| Estados financieros (22:42) | Solo el superadministrador genera los revisados, listos para exportar. La contadora cierra el año y ve los preliminares, solo en el sistema y sin validar por el auditor externo. «Por fines estratégicos» | [`../plan-cierre-gestion.md`](../plan-cierre-gestion.md) (EF-32) |
| Cierre de año (22:46) | Envió tres imágenes: ciclo de seis pasos, tipos de ajuste, uso de la UFV y un apartado «Ajustes y cierre de gestión» | [`../plan-cierre-gestion.md`](../plan-cierre-gestion.md) (CTB-09) |

**Lo consulta con la contadora el 22-dic** (SIS-141). No se cambia nada hasta la respuesta:

- Si las semanas pagadas atrasadas cuentan para el Canastón. Hoy las del año en curso suman para las 48.
- Cuántas hojas hay que haber comprado en el año para completar solo hasta 48. Hoy basta una; con ninguna son 52. **Hace falta antes del 28-dic:** ese día se empieza a cobrar la nivelación de 2026 y el recibo no se edita.

## Lo que Anett anotó en Linear en la madrugada del 22-dic

Cerró varias consultas. Coincide con lo decidido, salvo esto. **No se cambia nada hasta que el CTO lo resuelva:** lo del CEO prevalece y sus notas no dicen quién dio el dato ni cuándo.

| Tema | Lo que anotó | Lo decidido y construido |
|---|---|---|
| Volqueta (SIS-141) | Bs 50 **anuales**, un solo cobro en diciembre | Paga por semana, como todos (CTO, 21-dic). Si se carga 50 como precio semanal, se cobrarían Bs 2.600 al año |
| Hojas de 2027 cobradas del 28 al 31 de diciembre (SIS-136) | **Anticipo**, no ingreso de 2026 | Ingreso de 2026 (CEO, 21-dic) |
| Ajuste de caja (SIS-145) | Lo autoriza **solo la contadora**; QUIVO no | Prepara la contadora y autoriza QUIVO. Era una pregunta abierta al CEO |
| Caja por persona (SIS-142, SIS-161) | Cada responsable cuenta su caja y la entrega con constancia firmada | Una caja compartida por moneda |

Nuevo y sin choque: medio Canastón con 27 hojas para el vehículo nuevo y la segunda herramienta (SIS-113), avisos de fechas límite y ahorro fuera de plazo con autorización (SIS-152, SIS-164), Bolsa Común (SIS-154, SIS-166), número de boleta del depósito (SIS-162) y anulación parcial del recibo único (SIS-163).

## Preguntas que quedan para la contadora (22-dic)

1. Al nivelar gestiones pasadas, ¿se cobra el precio de hoy o el de cada año?
2. Si a un radiomóvil o a una volqueta le faltan semanas de la gestión anterior, ¿tiene que nivelar antes de pagar la nueva, igual que la hoja de ruta?
3. ¿Cuánto paga la volqueta por semana?
4. La hoja de ruta, ¿sigue en su formulario preimpreso, una por semana, o sale también en el RECIBO-COBRO?
5. La frecuencia, ¿se reparte entre fondos?
6. Al cerrar el arqueo, el ahorro ¿pasa a una cuenta de banco propia (`1110303`) o a la misma que lo demás? ¿También los dólares? Si el arqueo no cuadra, ¿a qué cuenta va la diferencia? ¿Se registra la boleta del depósito al día siguiente?
7. Una hoja de 2027 vendida entre el 28 y el 31 de diciembre de 2026, ¿es ingreso de 2026, por la fecha de venta, o un anticipo que pasa a ingreso en 2027? Y si en 2027 alguien nivela semanas de 2026, ¿es ingreso de 2027?

Mientras no haya respuesta: precio de hoy; la misma regla para todas las modalidades, con bloqueo, y la volqueta por semana; hoja preimpresa; frecuencia completa a Administración; el ahorro no se deposita con lo demás; las hojas son ingreso por su fecha de venta.
