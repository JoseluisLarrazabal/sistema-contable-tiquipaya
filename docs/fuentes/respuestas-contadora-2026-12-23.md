# Correcciones y respuestas de la contadora del 23-dic (en la capacitación, por medio de Anett)

El CTO las pasó el 23-dic y pidió anotarlas en el backlog y asignar todas las tareas a Anett. Las fotos que las acompañan tienen datos reales: no están en el repositorio.

## Correcciones al sistema

| Hora | Lo que pidió | Tarea |
|---|---|---|
| 10:57 | «Sin fondo por fondo auxiliar en otros ingresos» | OPE-03 (SIS-195) |
| 10:57 | Afiliación: que no sea fijo 150, que ella escriba el importe | CAT-04 (SIS-191) |
| 10:57 | En Cobrar, fijar el ahorro estándar de cada socio y recordarlo en el siguiente pago; también a mano, porque algunos varían | AHO-06 (SIS-197) |
| 11:06 | Al registrar un vehículo radiomóvil, su número de radiomóvil | ID-05 (SIS-194) |
| 11:32 | En egresos, quitar la elección de fondo | OPE-04 (SIS-196) |
| foto | Comprobantes con firma: Firma Interesado (Nombre y C.I.), Autorizado y Responsable, en lugar de las dos actuales | COM-04 (SIS-192) |
| foto | Arqueo: que el saldo baje hasta 0 a medida que se escriben los cortes | ARQ-08 (SIS-193) |
| 11:54 | Por cobrar: concepto «plan de pagos (amortización)»; y «amortización» en «Cuenta del ingreso» | CXC-06 (SIS-199) |
| 11:56 | Mayor contable de cada deudor | CXC-07 (SIS-200) |
| 12:02 | Pago único: cobrar una parte y poner nueva fecha al saldo | CXC-08 (SIS-201) |
| 12:06 | El ahorro pasa al banco solo, con asiento de glosa genérica; se pueden modificar glosa, fecha o concepto | AHO-07 (SIS-198) |

## Respuestas a las preguntas de la guía

Llegaron sin decir a qué pregunta corresponde cada una, salvo la 4. El emparejamiento es lectura nuestra.

| Pregunta | Respuesta | Qué se hace |
|---|---|---|
| ¿El ahorro debe estar contado para cerrar el día? | «Lo del ahorro es fuera de la contabilidad, solo como un asiento pero no va en la contabilidad» | No se cambia nada todavía: hay que aclarar si pide sacarlo del Balance (DEC-42) |
| ¿Quién supervisa el arqueo cuando el delegado lleva la caja? | «La 4, nunca lo hace, se quita» | Contradice que el delegado tenga caja propia por las hojas que vende. Se aclara en DEC-42 |
| Vehículo que entra a mitad de año | Si tenía permiso se le condonan 4 hojas y paga normal hasta fin de año, o se nivela a fin de año pero lo paga | KAR-09 (SIS-202), después de confirmar tres ejemplos |
| ¿Qué hiciste en papel que no encontraste? | Las frecuencias, a mano; se actualizan y se manejan por semana | Falta saber qué le faltó en la pantalla (DEC-42) |
| Conceptos y precios; columnas del extracto; quién deposita el ahorro | Sin respuesta directa | SIS-185 y DEC-42. El depósito pasa a ser automático (AHO-07) |

## Lo que hay que cuidar

- **Ahorro.** Está en el libro como pasivo (`2140101`), nunca como ingreso. Sacarlo escondería dinero que el sindicato debe devolver. Recomendación: dejarlo.
- **Amortización.** No es una cuenta de ingreso: baja una cuenta por cobrar. Por eso va como caso propio y no en «Cuenta del ingreso».
- **Egresos sin fondo.** Quitar el campo exige que cada concepto traiga su fondo; si no, el gasto falta en el informe por fondo.
- **Arqueo.** Mostrar el saldo mientras se cuenta quita el conteo a ciegas que había a propósito. Se hace porque lo pide la contadora.
- **Ahorro al banco.** Cambia la decisión del 22-dic (a mano, CAJ-01). Un asiento registrado no se edita: glosa y fecha se modifican antes de confirmar.

Todo lo que falta confirmar está en DEC-42 (SIS-190), hasta el 24-dic.
