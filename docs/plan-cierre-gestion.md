# Plan: ajustes, cierre de gestión y estados financieros

| | |
|---|---|
| Fecha | 22-dic-2026 |
| Origen | CEO, 21-dic por la noche: ciclo de cierre anual, ajustes, UFV y quién emite los estados financieros. Lineamiento V1.1, 22-dic |
| Historias | CTB-09 (apartado de ajustes y cierre), EF-32 (emisión), CTB-05, CTB-03, ACT-01/02, FX-02, EXT-03, EF-01 a EF-08 y EF-10. Consulta a la contadora: DEC-35 |
| Orden | Bloques 5, 7 y 8 de [`plan-28-dic.md`](plan-28-dic.md), después del cierre del día y del asiento manual |

## El ciclo que pide, contra lo que hay

| Paso | Estado |
|---|---|
| 1. Balance de comprobación preliminar | Existe: Sumas y Saldos. Falta poder verlo **sin** los ajustes de cierre |
| 2. Asientos de ajuste | A mano: construido en `feat/asiento-manual`. Depreciación (ACT-02) y diferencia de cambio (FX-02): por construir |
| 3. Balance ajustado | Falta: el mismo Sumas y Saldos, con los ajustes |
| 4. Estados financieros | Faltan (EF-01 a EF-05) |
| 5. Asientos de cierre | Falta (CTB-05). El libro ya admite el tipo `cierre` |
| 6. Asiento de apertura | Falta (CTB-03 y CTB-05). El libro ya admite el tipo `apertura` |

## Apartado «Ajustes y cierre de gestión» (CTB-09)

Una pantalla con los seis pasos en orden; cada uno dice qué falta y no deja pasar al siguiente si algo lo impide.

**El sistema calcula y propone; la contadora revisa y contabiliza.** Ningún ajuste se registra solo.

| Ajuste | Cómo |
|---|---|
| Depreciación y amortización | El sistema propone, desde el registro de activos (ACT-01/02). La amortización usa el mismo cálculo; sus cuentas del plan modelo están apagadas |
| Diferencia de cambio | El sistema propone (FX-02), con la tasa registrada de la fecha de cierre |
| Regularización de inventario | Sale del conteo físico (INV-03) |
| Mantenimiento de valor en UFV | Apagado. Solo si existe un contrato en UFV; necesita el valor diario (EXT-03) |
| Ajuste integral por inflación | Apagado y sin cálculo automático |
| Devengamientos, deterioro, incobrables y reclasificaciones | A mano, con el asiento manual, eligiendo el tipo de ajuste |

- Cada tipo se habilita o se apaga en Configuración, con fecha y motivo. Apagarlo no toca lo ya registrado.
- Cada asiento de ajuste guarda su tipo: con eso salen el balance preliminar y el ajustado.

**Inflación, verificado:** el Boletín Técnico 1/2026 del CTNAC no repone el ajuste de la NC 3. Dice que antes de reinstaurarlo hay que comprobar todos los criterios de hiperinflación y que la evidencia indica que no se cumplen. No se encontró un pronunciamiento posterior. Que la suspensión venga de la Resolución CTNAC 03/2020 se leyó en fuentes secundarias, no en la resolución. El efecto en impuestos (IUE) no se revisó. Lo confirma la contadora (DEC-35).

## Quién emite los estados financieros (EF-32)

Decisión del CEO, 21-dic: «solo el superadmin puede generar los EEFF revisados listos para exportar». La contadora cierra el año y ve los preliminares, solo en el sistema y sin validar.

Decisión del CTO, 22-dic: **QUIVO es a la vez el superadministrador y el profesional externo** que revisa y aprueba los estados financieros definitivos.

| | Contadora | QUIVO (superadministrador) |
|---|---|---|
| Ajustes, cierre y apertura | Sí | Sí |
| Estados financieros preliminares en pantalla | Sí, con la marca **PRELIMINAR, SIN VALIDAR** | Sí |
| PDF, Excel o impresión limpia de los estados financieros | No | Solo la versión emitida |
| Emitir la versión revisada | No | Sí |

- **Emitir** exige la revisión aprobada, la gestión cerrada y los datos de quien firma por QUIVO: nombre, matrícula y fecha. Firma una persona, no la empresa.
- La versión emitida guarda una copia fija de los importes, con número, fecha y quién la emitió. Reabrir la gestión no la cambia: se emite otra y la anterior queda como reemplazada.
- El control va en la base: la función que devuelve la versión para exportar solo admite ADM.
- **Límite:** los datos que se ven en pantalla se pueden copiar o fotografiar. La marca evita que pasen por definitivos, no que salgan.
- **Supuesto:** el Diario, el Mayor, Sumas y Saldos, los reportes diarios y el informe a las bases (CC-02) los sigue exportando la contadora.

**Riesgo avisado al CTO:** si solo QUIVO puede sacar los estados financieros, el sindicato depende de QUIVO para presentar los suyos ante terceros. Conviene que el contrato lo diga, con un plazo de entrega. Además, el superadministrador puede registrar asientos: si la misma persona que los registra aprueba los estados, se revisa a sí misma. Conviene que quien firma no use la cuenta con la que se corrigen asientos; la bitácora deja ver ambos casos.

## Lo que cambia con el lineamiento V1.1 (22-dic)

Lo reenvió Anett por el CTO: [`fuentes/lineamiento-cierre-apertura-v1.1.md`](fuentes/lineamiento-cierre-apertura-v1.1.md). Se declara **propuesta**, pendiente de ratificar. Coincide con este plan en los ajustes que el sistema propone y la contadora autoriza, la inflación y la UFV apagadas, la copia fija de lo emitido y el cierre y la apertura sin duplicar.

| Tema | Este plan (CEO, 21-dic) | V1.1 | Qué se hace |
|---|---|---|---|
| Quién emite y exporta los estados definitivos | Solo el superadministrador | Un **profesional externo**, después de aprobar. El superadministrador no tiene autorización contable automática | **QUIVO es ese profesional** (CTO, 22-dic): emite el superadministrador, después de aprobar |
| Qué ve la contadora | Los preliminares, en pantalla | Solo **totales** por grupo, sin detalle por cuenta | Se adopta V1.1: restringe más y no contradice al CEO |
| Orden | Cerrar y después emitir | Revisar y aprobar, **después** cerrar y emitir | Se adopta V1.1 |
| Estados de la gestión | Abierta o cerrada | Abierta, en ajustes, en revisión, validada, cerrada. Un cambio después de aprobar anula la aprobación | Se adopta con CTB-09 |
| Asientos del superadministrador | Los puede registrar | «No tiene autorización contable automática» | Queda como está: el CEO dijo el 21-dic que también puede modificar |
| Año nuevo con el anterior en revisión | Sin definir | Se trabaja igual en el nuevo; la apertura puede ser provisional | Se adopta |

**Sin rol nuevo:** la revisión, las observaciones y la aprobación se hacen con el rol de superadministrador.

**Límite de «solo totales»:** la contadora conserva Sumas y Saldos con todas las cuentas y lo exporta. Con eso puede armar los estados fuera del sistema. La restricción evita que circule una versión con aspecto oficial, no que conozca los números.

**Dólares en custodia:** V1.1 dice que no se conviertan en efectivo propio; el lineamiento de caja en dólares dice que la custodia es dinero propio. Son dos casos: dólares **del sindicato** guardados (activo propio) y dólares **de terceros** (con su pasivo, `1110108` y `2140106`). No se mezclan en una misma caja.

**Nada de esto hace falta el 28-dic.** Entra con los bloques 5, 7 y 8.

## Contable y operativo son dos cosas

CEO, 21-dic: cuando entra dinero, contablemente va a la caja y operativamente a un proyecto o a la Bolsa Común. Coincide con el diseño: la cuenta dice qué es y el fondo, para qué es. Anett registra que la contadora aprobó la Bolsa Común como sexto fondo (SIS-154); los fondos ya se crean en Configuración. El traspaso entre fondos no existe: es SIS-166 y falta saber quién lo autoriza.

## Verificación

- pgTAP: el resultado del año es igual a ingresos menos gastos; tras el cierre las cuentas de resultado quedan en cero; la apertura es igual al balance de cierre; repetir no duplica; reabrir revierte.
- Matriz de roles: la contadora no obtiene la versión para exportar por ningún camino (pantalla, ruta de Excel ni función de la base).
- Balance preliminar más ajustes igual a balance ajustado, por cuenta.
- El caso completo de QA-04.
