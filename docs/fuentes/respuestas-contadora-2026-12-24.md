# Respuestas de la contadora, 24-dic-2026

Las pasó Anett en Linear: SIS-190 (DEC-42) a las 04:24 y SIS-215 (DEC-43) a las 04:30. Sin nombres de personas.

## Sus correcciones del 23-dic (SIS-190)

| Tema | Respuesta | En el sistema |
|---|---|---|
| Ahorro | Queda como pasivo y no sale del Balance. Solo que no se mezcle con los ingresos | Ya era así |
| Plan de pagos | Puede nacer de nivelar hojas, de multas o de frecuencias. La cuenta del Haber sale del origen | CXC-06. Las hojas y frecuencias atrasadas siguen en «Deudas de hojas», que marca las semanas y acepta pagos parciales; el plan de pagos sirve para multas y otros cobros |
| Egresos | «No hay fondos en egresos. Quitar el campo» | OPE-04. Ya no se elige. Si el concepto tiene fondo configurado se usa ese; si no, ninguno |
| «Fondo auxiliar» | Se quita de los egresos; no se usa | Igual que la fila anterior |
| Ingreso a medio año | Autoriza la contadora, fuera del sistema. Las 4 hojas condonadas cuentan para las 48. Sin permiso, paga todas las semanas | KAR-09. Se anota como «hojas previas: 4» con el motivo (ver abajo) |

**Consecuencia de quitar el fondo en egresos.** El informe por fondo mostrará lo que entró a cada fondo, y los gastos aparte como «sin fondo». No podrá decir cuánto le queda a cada uno. Si las bases lo piden, basta con asignar un fondo a cada concepto de egreso en Configuración: la pantalla no cambia.

**Ingreso a medio año, con la regla actual.** Entra en la semana 26 y paga las 27 que quedan (26 a 52):

| Caso | Paga después | Total pagado | Condonadas |
|---|---:|---:|---:|
| Con permiso | 21 | 48 | 4 |
| Sin permiso | 25 | 52 | 0 |

Falta que la contadora confirme estos números (SIS-202).

**Cuántas cuotas admite un plan de pagos.** Máximo 10, para toda deuda en cuotas, también préstamos. Lo trae Anett en el PR #93 (24-dic) y el CTO lo confirmó el mismo día. Reemplaza el ejemplo del kardex de cuentas por cobrar que envió el CEO el 20-dic, un préstamo de 19 cuotas. De ese kardex sigue vigente lo demás: deuda en dólares, cobro en bolivianos a la tasa acordada y saldo después de cada cuota.

## Correcciones del CEO al informe (SIS-215)

| Tema | Respuesta |
|---|---|
| Supervisor del arqueo | Firma el delegado, en el papel. El responsable de la caja es la contadora o la auxiliar |
| Traspasos entre fondos | Los sigue firmando el delegado |
| Garantía retenida por daños | Fondo Bolsa Común, en una cuenta de ingreso en bolivianos. No dijo cuál: se propone `4310101` |
| Formato, numeración y fecha del Diario | Según un documento «V3». **No está en el repositorio ni en este equipo**; se pidió. Hasta entonces vale la especificación V2 del CEO |
| Comisiones e intereses del banco | No entendió la pregunta. Criterio técnico: la comisión es gasto y el interés es ingreso. Falta que indique las cuentas |

## Resuelto con la última información

**Regla del CTO (24-dic-2026):** lo que dicen Anett y el CEO ya está confirmado con la contadora, que a veces cambia de opinión. Si dos respuestas se contradicen, vale la más reciente, venga de quien venga. Reemplaza la regla anterior, «lo del CEO prevalece».

| Duda | Queda | Última fuente |
|---|---|---|
| Venta y reposición de materiales | **Bolsa Común.** Antes, Administración (22-dic, SIS-147) | Apuntes de Anett, 23-dic por la tarde |
| Fondo de asistencia social en la hoja | Sigue: 57 / 18 / 3 / 6 / 6 | Especificación V2 del CEO, 23-dic por la noche |
| Cuota sindical | Administración, sin cambio | Especificación V2 del CEO |
| Rol del delegado | Solo mira, y firma el arqueo y los traspasos en papel | Respuesta del 24-dic (SIS-215) |
| Cuotas de un plan de pagos | Máximo 10 | Anett, 24-dic |
