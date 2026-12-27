# Plan: ajustes, cierre de gestión y estados financieros

| | |
|---|---|
| Fecha | 22-dic-2026 |
| Origen | CEO, 21-dic por la noche: ciclo de cierre anual, ajustes, UFV y quién emite los estados financieros. Lineamiento V1.1, 22-dic |
| Historias | CTB-09 (apartado de ajustes y cierre), EF-32 (emisión), CTB-05, CTB-03, ACT-01/02, FX-02, EXT-03, EF-01 a EF-08 y EF-10. Consulta a la contadora: DEC-35 |
| Orden | Bloques 5, 7 y 8 de [`plan-28-dic.md`](plan-28-dic.md), después del cierre del día y del asiento manual |

## Cómo quedó (24-dic, `feat/cierre-gestion`)

Contabilidad, «Cierre de gestión»: una pantalla con seis pasos. Migración `20270204100000`, prueba 170 y `concurrencia_cierre_gestion.sh`.

| Paso | Quién | Qué hace |
|---|---|---|
| 1. Balance preliminar | Contabilidad | Enlaces a Sumas y Saldos, Conciliación y Cierre de mes. Desde el último día del año, «Empezar los ajustes» |
| 2. Asientos de ajuste | Contabilidad | Los asientos manuales con fecha del cierre; a cada uno se le dice de qué tipo es |
| 3. Balance ajustado | Contabilidad | Preliminar, ajustes y ajustado, por cuenta |
| 4. Revisión y aprobación | Contabilidad envía y responde; Administración observa y aprueba | Al enviar tienen que estar cerrados los doce meses y no quedar depreciación pendiente ni activos sin vida útil; desde ahí no se tocan los meses ni las notas. Aprobar guarda la copia fija |
| 5. Cierre y apertura | Contabilidad cierra; Administración reabre | Un asiento al 31-dic deja en cero ingresos y gastos, por cuenta, fondo y persona. Otro, en el año nuevo, pasa el resultado a los acumulados |
| 6. Emisión | Administración | Emite la copia aprobada, con número, firmante y matrícula. Se imprime o se baja en Excel |

- **No hay asiento de apertura de todas las cuentas.** El libro es continuo: los saldos del balance pasan solos al año nuevo. Un asiento que los repitiera los duplicaría. Solo se traslada el resultado.
- **El asiento de cierre entra con el año cerrado** y solo en ese momento: la base lo admite con la gestión aprobada y su reversión con la gestión cerrada.
- **Reabrir** revierte los dos asientos y devuelve la gestión a ajustes. Lo emitido no cambia: se aprueba y se emite otra versión, y la anterior queda como reemplazada.
- **Configuración, «Cierre de gestión»:** las tres cuentas del cierre (se proponen `3310101`, `3210101` y `3210102`, y rigen al guardarlas) y los tipos de ajuste, con motivo. UFV e inflación empiezan apagados.
- **El traslado no sale del año siguiente:** si sus doce meses ya están cerrados, hay que reabrir uno. Con fecha posterior, el cierre siguiente lo repetiría.
- **Plan de cuentas cambiado a mitad de año:** se cierra igual. Las tres cuentas del cierre tienen que existir en el plan del 31-dic y en el del traslado.
- **Mientras está en revisión** tampoco cambian los nombres ni los rubros de las cuentas. Solo se aprueba si el balance, el flujo y el patrimonio cuadran entre sí.
- **Corregir un ajuste ya pasado el 31-dic:** con el asiento contrario de esa misma fecha. Anularlo lleva la fecha del día y no lo saca del año.
- **Límite, inventario:** el ajuste por conteo físico lleva siempre la fecha del día. El conteo del cierre tiene que registrarse a más tardar el 31-dic; después ninguna pantalla lo mete en ese año.
- **Revisado:** `/code-review high`, ponytail y seguridad con un Opus de contexto limpio, y gate de interfaz. Los hallazgos están corregidos y con prueba.
- **No verificado:** impresora real, Excel de Windows, lector de pantalla y tiempo en la base alojada.
- **Depreciación:** la calcula el sistema ([`plan-activos.md`](plan-activos.md)); la del 31-dic queda marcada como ajuste de cierre.
- La diferencia de cambio la propone el sistema: «Contabilidad», «Ajuste por tipo de cambio» ([`plan-ajuste-cambio.md`](plan-ajuste-cambio.md)).
- **Límite:** una cuenta de ingreso o gasto en dólares se saldaría solo en bolivianos. El plan modelo no tiene ninguna.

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
