# QUIVO | Respuestas consolidadas para la base de datos

**Sistema Contable Integral — Sindicato Mixto de Transportistas Tiquipaya**

Área Empresarial y Financiera · Dirección de QUIVO · 10 de diciembre de 2026 · Versión 2.0

**Destinatarios:** equipo de desarrollo y contadora del Sindicato.

## 0. Alcance y reglas de lectura

Este documento responde, en su orden original, los 18 bloques del formulario «Decisiones para la base de datos» del 9 de diciembre de 2026 y añade cuatro definiciones complementarias. Consolida la revisión del backlog, la cotización, la formación contable, la plantilla salarial y las respuestas de gerencia del 10 de diciembre. No equivale a una aprobación de la contadora de los puntos expresamente pendientes.

**Estados:** DEFINIDO = instrucción funcional de gerencia; PROPUESTA = criterio empresarial o financiero para validación; PENDIENTE = información o criterio que debe confirmar el Sindicato/contadora. No convertir supuestos por silencio en reglas definitivas. Las reglas nuevas aquí expresadas sustituyen las anteriores cuando exista contradicción.

**Cambios esenciales respecto al backlog y revisiones previas:** las 48 hojas condicionan el Canastón, no la compra de hojas de la nueva gestión; se elimina el bloqueo de nueva gestión por faltantes. La obligación operativa se identifica por vehículo, no por titular. Los fondos se gestionan como clasificaciones, salvo la separación del ahorro. Efectivo es el único medio actualmente utilizado en ventanilla; QR es una evolución prevista. Se solicita migrar 3 a 5 años, lo que amplía la previsión original de la cotización sobre históricos y requiere comprobar alcance, acceso y esfuerzo. Existe un solo plan oficial activo. Se mantienen tres roles operativos.

**Fechas propuestas por desarrollo:** 20/12/2026 para plan de cuentas, 28/12/2026 para ventanilla y 01/01/2027 para contabilidad (alternativa febrero). No quedan aprobadas por este documento; gerencia y desarrollo deben coordinar el corte, migración y puesta en marcha.

## 1. DEC-05 — Kardex de hojas de ruta (págs. 2–3)

**1.1. Periodo de la gestión:** año calendario, del 1 de enero al 31 de diciembre, con alta confianza según gerencia; confirmar con la contadora. Las fechas deben ser configurables por institución y gestión. La compra es semanal y un año ordinario tiene aproximadamente 52 semanas; el calendario real puede tener 53 según el criterio de numeración. El mínimo no depende automáticamente de ese número.

**1.2. Unidad de cumplimiento:** seleccionar «Al vehículo (placa)». La búsqueda principal es por placa; desde allí se accede al árbol o expediente económico del socio y a los demás vehículos vinculados. Cada vehículo tiene su Kardex independiente. Nombre, CI y placa son identificadores visibles, no claves primarias permanentes.

**1.3. Año de 53 semanas:** seleccionar «Siempre 48», con mínimo configurable por gestión. Precio actual Bs 90, también configurable por vigencia. No imponer un máximo de 48 compras ni inventar una deuda semanal si no se compra.

**Aclaraciones para desarrollo:** guardar gestión, semana, vehículo, socio/titular al momento del movimiento, precio vigente, recibo, fecha y responsable. Diferenciar hojas compradas, regularizadas, faltantes y elegibilidad del Canastón. Preservar histórico de placas y titularidades. No trasladar hojas faltantes al Kardex nuevo. Una obligación contable auténtica, si existe, no se elimina por el cambio de año: conservar su gestión de origen y aplicar el criterio validado por la contadora.

**Criterio de aceptación:** buscar una placa permite llegar al expediente del socio; dos vehículos del mismo socio tienen cómputos separados. Cambiar el mínimo o precio para otra gestión no altera el histórico.

## 2. DEC-04 — Regularización de hojas faltantes (págs. 3–4)

**2.1. Momento de registro:** se propone evaluar al cierre (o fecha límite de regularización) el reconocimiento de una CxC por los faltantes que sean efectivamente exigibles; consultar a la contadora. No generar deuda por semana omitida. Como las 48 hojas condicionan un premio, confirmar si el faltante es una obligación exigible o únicamente un importe para completar la elegibilidad. Si no existe derecho de cobro, no registrar CxC automáticamente. Ejemplo: 45 hojas compradas, faltan 3; a Bs 90, el importe para completar es Bs 270.

**2.2. Pagos parciales:** sí. Existe una fecha límite que varía cada año para organizar la compra de Canastones de fin de año. Configurar fecha límite por gestión, admitir abonos, identificar saldo y unidades efectivamente regularizadas, y consultar con la contadora el tratamiento de pagos que no cubren una unidad completa y el procedimiento posterior a la fecha límite.

**2.3. Exenciones:** no. Se requieren las 48 hojas para obtener el Canastón incluso si el vehículo está averiado, en taller o inactivo. No crear exenciones por esos motivos. El tratamiento específico de altas a mitad de gestión es una decisión distinta.

**2.4. Afiliación a mitad de gestión:** seleccionar «Otro»; consultar si corresponde la mitad, un prorrateo por semanas restantes u otra regla. Diseñar un mínimo individual autorizado cuando corresponda, sin activar una fórmula no aprobada.

**2.5. Cambio de dueño:** seleccionar «Otro». El cumplimiento y el faltante operativo siguen al mismo vehículo; el Canastón se otorga por vehículo, independientemente del dueño. Los titulares deben resolver internamente sus diferencias. El sistema conserva titularidad y movimientos para el resumen económico. Si se reconoce una CxC personal, identificar al deudor jurídico según criterio de la contadora; no transferir automáticamente una deuda personal.

**2.6. Compra en enero:** sí, sin bloqueo por incumplimiento de las 48 hojas anteriores. Seleccionar «Sí, sin límite» respecto a esa condición. Las 48 hojas son requisito del Canastón, que es un premio, no un requisito de acceso a la nueva gestión. No arrastrar faltantes operativos como hojas de la nueva gestión.

**Aclaraciones para desarrollo:** separar el cierre del Kardex, la elegibilidad/entrega del premio y el reconocimiento contable. Configurar el mínimo, precio y fecha límite por gestión; no fijarlos en código. Propuesta: registrar entrega del Canastón por vehículo y gestión con control de duplicidad. La contadora debe confirmar reconocimiento, tratamiento después del plazo y reglas de altas. Cualquier CxC reconocida y pendiente conserva historial y saldo hasta su resolución autorizada, sin impedir compras nuevas por esta regla.

**Criterio de aceptación:** un vehículo con 45 hojas al cierre queda no elegible mientras no complete las 48 dentro del plazo aplicable; puede comprar la hoja de la nueva gestión. Con 45 + 3 regularizadas oportunamente, cumple el mínimo. Si cambia de dueño, el mismo vehículo conserva su Kardex.

## 3. DEC-13 — Fondos y proyectos (págs. 4–5)

**3.1. Modalidad:** seleccionar opción B. Los fondos/proyectos operan como clasificación económica de movimientos (centros de costo o dimensiones analíticas); no se requiere una caja/banco independiente por cada fondo. Debe poder consultarse y exportarse el informe por fondo/proyecto, con ingresos, egresos y resultado, y trazabilidad a operaciones y cuentas. La única caja físicamente separada indicada es la de AHORROS de socios: Bs 10 semanales como importe habitual junto a Bs 90 de hoja, sujeto a la regla de ahorro voluntario/variable ya definida; no imponer automáticamente Bs 10 a todos sin confirmación.

**3.2. Lista de fondos:** Administración, Pro-Canastón, Pro-Deporte, Pro-Festividad y FAS son referencias del informe existente. Consultar a la contadora si la lista está completa. No limitar a cinco: permitir crear, editar, activar/desactivar y asociar fondos/proyectos a una gestión. Las modificaciones no deben alterar la clasificación histórica.

**Aclaraciones:** catálogo configurable de fondos/centros de costo con código interno, nombre, vigencia, estado y cuentas o conceptos vinculados. La dimensión analítica no reemplaza el plan de cuentas ni convierte automáticamente un cobro en ingreso propio. Si posteriormente se requiere identificar recursos específicos por fondo, la relación podrá ampliarse previa aprobación.

**Criterio de aceptación:** generar reporte por Pro-Canastón para una gestión sin crear otra caja física; el total de movimientos clasificados concilia con los registros de origen.

## 4. DEC-14 — Ahorro de afiliados (págs. 5–6)

**4.1. Naturaleza:** sí, es un pasivo reembolsable del Sindicato, no ingreso propio. Se registra individualmente por socio, en recibo separado, aunque se cobre junto a la hoja. Bs 10 es la referencia habitual; mantener importe voluntario y variable salvo instrucción posterior confirmada.

**4.2. Fecha de devolución:** fin de año, en diciembre, sin fecha fija; preguntar a la contadora si se permiten adelantos durante el año y cómo se organiza el pago anual. La fecha concreta de 2026 queda pendiente.

**4.3. Retiro anticipado parcial:** se considera probable que sí; confirmar. El sistema debe admitir una devolución parcial autorizada si la política lo permite, impidiendo superar el saldo disponible.

**4.4. Intereses o premios sobre el ahorro:** no genera intereses. No incorporar rendimientos automáticos. El Canastón corresponde al cumplimiento de hojas, no a un interés sobre el ahorro.

**Aclaraciones:** cuenta auxiliar individual, saldo inicial, depósitos, devoluciones, recibos, caja separada y responsable. La devolución disminuye el pasivo (Debe: ahorros por devolver; Haber: caja/banco correspondiente), no constituye un nuevo gasto. Conciliar auxiliares contra cuenta de control y verificar separadamente los fondos que respaldan el ahorro. No compensar automáticamente ahorro contra deudas.

**Criterio de aceptación:** hoja de Bs 90 y ahorro de Bs 10 registrados conjuntamente generan recibos separados, ingreso propio de Bs 90 y pasivo de Bs 10, con separación de cajas y referencia común, conforme a las reglas aprobadas.

## 5. TAX-00 — Impuestos y retenciones (págs. 6–7)

**5.1. Cuenta 21304:** consultar a la contadora su naturaleza, movimientos y manual; no inferir por el código.

**5.2. Retenciones en pagos sin factura:** el Sindicato tiene un tratamiento tributario particular según gerencia. Actualmente la contadora introduce manualmente estos datos en el asiento contable y registro de compras. Confirmar operaciones, bases, tasas, formularios y obligaciones aplicables. Permitir captura manual respaldada, sin automatizar retenciones no aprobadas.

**5.3. Facturación:** según gerencia, el Sindicato no emite facturas actualmente. Registrar esta práctica operativa, no declarar una exención general sin documentación. Solicitar a la contadora confirmación de NIT/actividades, obligaciones tributarias registradas y, si existe, resolución de exención o reconocimiento correspondiente; no se necesita divulgar datos sensibles al equipo para diseñar el módulo.

**Verificación externa (10/12/2026):** el nombre del régimen de transporte es Sistema Tributario Integrado (STI), regulado entre otros por DS 23027. El SIN lo describe para personas naturales propietarias de hasta dos vehículos de transporte urbano/interprovincial, no automáticamente para el sindicato como persona jurídica [1, 2]. La Ley 843, art. 49.b, contempla exención del IUE para entidades no lucrativas que desarrollan actividades sindicales y cumplen requisitos, con formalización ante el SIN según normativa aplicable [3, 4]. Esto no demuestra que Tiquipaya esté reconocido como exento ni que esté dispensado de IVA, IT, facturación o retenciones. Debe verificarse el caso institucional.

**Aclaraciones:** el sistema tendrá catálogo de impuestos/retenciones con base, tasa, vigencia, cuenta, documento, importe y saldo por pagar; la contadora selecciona y registra el tratamiento autorizado. El módulo salarial RC-IVA es independiente de las retenciones sobre compras/servicios. No copiar sin revisión el tratamiento anterior ni exigir facturación electrónica sin confirmar obligación.

**Criterio de aceptación:** una compra con retención manual autorizada conserva importe bruto, retención, líquido pagado, respaldo y obligación tributaria, con asiento equilibrado. Una operación sin retención puede registrarse si corresponde a la regla aprobada.

## 6. DEC-03 — Precios y funciones de la auxiliar (pág. 7)

**6.1. Precios:** los precios de frecuencias, reposición, panters y letreros son variables; validar tarifario vigente. Los Bs 54 de frecuencia mencionados por desarrollo son una referencia, no precio confirmado. La hoja cuesta actualmente Bs 90 y el Sindicato evalúa aumentarla para la siguiente gestión. Ningún precio debe fijarse en código. Usar la lista de aproximadamente 104 conceptos recibida por desarrollo como insumo, previa revisión.

**6.2. Permisos:** seleccionar «Otra lista». Auxiliar únicamente: (1) venta de hoja de ruta, (2) cobro de frecuencias, (3) cobro de reposición de material, (4) venta de panters y (5) venta de letreros. Puede consultar los datos mínimos necesarios y emitir/reimprimir recibos de las operaciones autorizadas. No registra ahorros o aportes por separado, compras, egresos ni ajustes; no edita ni anula operaciones guardadas. Si el cobro conjunto de hoja y ahorro exige intervención de la contadora, confirmar el flujo de ventanilla sin ampliar tácitamente permisos de la auxiliar.

**Mejora aprobada:** catálogo de conceptos con permisos por acción, precio y vigencia, cuentas contables, moneda, fondo y efectos operativos (inventario, CxC, Kardex, etc.). Los cambios requieren usuario autorizado y auditoría. El cobro de una deuda preexistente por reposición no duplica el ingreso reconocido; una entrega de material afecta inventario si corresponde.

**Criterio de aceptación:** el servidor rechaza compras de inventario o registro autónomo de ahorro por auxiliar; acepta sus cinco operaciones autorizadas. Cambiar precio para una fecha futura conserva el importe de recibos anteriores.

## 7. DEC-06 — Arqueos y recibos impresos (págs. 7–8)

**7.1. Dólares:** sí se reciben en ventanilla. Los cortes operativos indicados son USD 100 y USD 50. Los arqueos deben mostrar ambos cortes; permitir configurar denominaciones si cambian. BOB: billetes 200, 100, 50, 20, 10; monedas 5, 2, 1, 0,50, 0,20 y 0,10 según formato original. Confirmar si existen otras denominaciones efectivamente utilizadas.

**7.2. Recibos:** formato actual probablemente 1/3 de carta; confirmar con Anett. Se propone cambiar a formato tipo ticket de los bancos (impresión térmica), validando medidas, impresora y campos. No asumir ancho de 58/80 mm sin revisar dispositivo. Mantener posibilidad de exportación e impresión configurable.

**Aclaraciones:** dos arqueos independientes (ingresos y ahorros), cada uno separado por moneda. Saldo inicial + entradas - salidas = saldo esperado; conteo por denominación; diferencia = contado - esperado. Incluir fecha/hora de corte, usuario, operaciones por responsable, recuento, justificación, cierre, reapertura autorizada y reporte. No incluir pagos bancarios en efectivo físico ni compensar diferencias entre monedas/cajas. No ajustar faltantes o sobrantes automáticamente.

**Criterio de aceptación:** al contar 2 billetes de USD 100 y 1 de USD 50, se obtiene USD 250 en la caja correspondiente; su diferencia se calcula en USD sin mezclar BOB. Reimprimir un ticket no genera otra venta ni otro asiento.

## 8. DEC-10 — Usuarios y responsables (págs. 8–9)

**8.1. Roles:** solo tres perfiles operativos: Administrador (antes Superadmin), Contadora y Auxiliar. No crear perfiles adicionales para directiva, secretarios o delegados en esta etapa. El administrador puede corresponder al delegado de Hacienda. Cualquier ampliación posterior requiere aprobación.

**8.2. Arqueo:** la contadora realiza y firma el arqueo. El administrador puede efectuar un arqueo de control a la contadora (supervisión). No exigir dos usuarios distintos para cada arqueo ordinario; permitir registrar quién cuenta, revisa o supervisa cuando corresponda.

**Aclaraciones:** administrador con acceso general y correcciones de cualquier fecha con seguimiento, respetando cierres mediante reapertura/ajuste controlado. Contadora puede editar datos y asientos del mismo día, incluso los creados por auxiliar, conservando historial; no edición directa de días anteriores. Auxiliar limitada a las cinco operaciones. La bitácora conserva creador, modificador, fecha/hora, valores anteriores/nuevos, motivo y referencia; no puede eliminarse desde administración ordinaria. Aplicar permisos en interfaz y servidor. La cotización mencionaba posibles accesos adicionales: la decisión actual es mantener tres perfiles.

**Criterio de aceptación:** una venta creada por auxiliar y corregida por contadora el mismo día conserva ambos usuarios; el administrador puede supervisar el arqueo e identificar quién registró cada cobro.

## 9. DEC-18 — Medios de pago (pág. 9)

**9.1. Actualidad:** seleccionar «Solo efectivo». El Sindicato considera incorporar QR a futuro gracias a la propuesta de QUIVO; interesa especialmente QR automático. Diseñar medios de pago configurables y permitir habilitar QR/transferencia cuando se autoricen, sin activar todavía una integración inexistente.

**9.2. Cuenta receptora:** cuando se implemente, el QR debe abonar a una cuenta bancaria institucional del Sindicato, nunca a cuentas personales o de terceros. Banco y cuenta específica pendientes.

**Aclaraciones:** separar efectivo físico de movimientos bancarios. Para QR futuro, contemplar referencia única, estado pendiente/confirmado/fallido, identificación de la cuenta, confirmación verificable, idempotencia y conciliación. La API/pasarela y condiciones comerciales se validarán como integración futura, no se presume contratada. Un pago pendiente no debe contabilizarse como recibido sin confirmación según la política aprobada.

**Criterio de aceptación:** en el arranque solo se habilita efectivo; cuando QR se habilite, un cobro confirmado no aumenta efectivo físico y queda vinculado a su cuenta institucional y referencia bancaria.

## 10. DEC-16 — Clasificación de cobros (pág. 10)

**10.1. Decisión:** no fijar ahora la clasificación definitiva de los seis conceptos. Crear un apartado donde la contadora pueda crear y clasificar cada tipo de transacción, según su naturaleza y cuentas vinculadas. Gerencia señala, como ejemplo, que la cuota mortuoria tiene destino obligado; esto no determina por sí solo si contablemente es ingreso propio restringido o pasivo de terceros. Los demás ejemplos del formulario son excedentes de cooperativa, Pro-Canastón, seguro social Bs 10, afiliaciones y garantías de departamentos.

**Criterios disponibles para configurar:** ingreso propio libre; ingreso propio con destino obligado/restringido; recurso administrado para tercero (pasivo); garantía reembolsable (pasivo); aporte patrimonial cuando corresponda; cobro de cuenta por cobrar existente; otros conceptos autorizados. El fondo/proyecto es una dimensión adicional, no sustituye la naturaleza contable. Permitir selección de cuentas Debe/Haber, contrapartidas, efectos relacionados, vigencia y permisos. Una garantía reembolsable, por ejemplo, aumenta caja y pasivo, no ingreso.

**Aclaraciones:** la contadora valida y modifica reglas mediante versiones, sin reclasificar automáticamente movimientos ya contabilizados. Un concepto puede generar un asiento compuesto. Registrar criterio económico y vinculación al plan oficial; no asumir que todos los cobros son ingresos ni copiar una clasificación no comprobada.

**Criterio de aceptación:** crear un concepto con destino obligado y asociarlo a un fondo; generar reporte por fondo y asiento conforme a su naturaleza aprobada. Cambiar su clasificación futura no altera la historia.

## 11. DEC-07 — Valorización de inventarios (págs. 10–11)

**11.1. Método:** seleccionar «Promedio ponderado» como propuesta, a confirmar con la contadora. Desde el Área Empresarial y Financiera se propone utilizar inventario permanente con el método de promedio ponderado móvil, sujeto a validación de la contadora.

Cada compra debe actualizar la cantidad, el valor del inventario y el costo promedio correspondiente. Cada venta debe generar automáticamente la salida de existencias y el reconocimiento del costo de venta.

El sistema debe mantener un Kardex por producto y permitir reconstruir sus movimientos y valorizaciones históricas.

El método aprobado deberá mantenerse de forma consistente, sin recalcular arbitrariamente operaciones anteriores ante cambios de costos.

**Aclaraciones:** promedio móvil = (valor de existencias previas + costo de nueva entrada) / (cantidad previa + cantidad entrante). No usar último costo como sustituto automático de valoración. Mantener entradas, salidas, ajustes, stock mínimo, alertas, conteos, responsables y comprobantes. Las correcciones históricas requieren evaluar efectos posteriores y cierres.

**Criterio de aceptación:** 10 unidades a Bs 20 y 10 a Bs 26 producen promedio Bs 23; vender una unidad reduce inventario Bs 23 y deja 19 unidades valorizadas en Bs 437, bajo el método propuesto.

## 12. DEC-08 — Tipo de cambio y UFV (pág. 11)

**12.1. Fuente:** Banco Central de Bolivia (BCB). Seleccionar la fuente oficial del BCB, dejando pendiente cuál serie concreta corresponde a la política contable.

**12.2. Compra o venta:** gerencia propone una única tasa BCB de referencia por fecha para registros contables, independientemente del precio real al que se compre o venda moneda. Consultar a la contadora cuál tasa/serie (compra, venta, oficial o referencial) y cómo reconocer diferencias de cambio/valoración. No confundir valor contable con el precio efectivo de la transacción.

**12.3. Integración aprobada como requerimiento:** contemplar servicio/API de indicadores del BCB para tipo de cambio y UFV; comprobar acceso, condiciones, series y disponibilidad. Guardar fecha, fuente, serie, valor, vigencia y momento de consulta; cada operación conserva moneda original, importe, tasa contable, tasa real de transacción si aplica, equivalente en Bs y referencia histórica. No sobrescribir históricos al actualizar la tasa. Alternativa manual autorizada y respaldada cuando la consulta no esté disponible. La UFV sirve, entre otros usos aplicables, para cálculos de actualización del RC-IVA de planillas. No inventar valores ni activar reglas cambiarias sin validación.

**Criterio de aceptación:** una operación en USD conserva la tasa contable aplicada aunque mañana cambie el BCB; si la tasa real difiere, se conserva por separado y se aplica la regla contable aprobada. Fallo del servicio muestra alerta y permite alternativa autorizada con respaldo.

## 13. DEC-01 — Plan de cuentas (pág. 12)

**13.1. Selección:** «Sí, pero con ajustes». Gerencia indicó a Anett tres pasos: 1) cargar y revisar el plan actual de ingresos y egresos; 2) corroborar las cuentas y saldos/rubros con los EEFF compartidos por el Sindicato; 3) elaborar una propuesta completa de plan de cuentas, con activos, pasivos, patrimonio, ingresos, costos y gastos, para revisión y aprobación de la contadora.

**13.2. Entrega:** el Sindicato ya entregó información base, según gerencia; QUIVO debe elaborar la propuesta. No volver a pedir el mismo material como si no existiera; verificar si falta el catálogo íntegro, manual o detalle específico. Fecha de finalización a coordinar internamente.

**Aclaraciones:** el software debe permitir a la contadora crear un plan desde cero, importar desde Excel un nuevo catálogo o agregar cuentas/subcuentas a uno existente. Mantener un único plan oficial activo por institución/periodo, versiones y trazabilidad; no reescribir códigos históricos ni borrar cuentas con movimientos. Validar jerarquía, naturaleza, código único, cuentas de agrupación vs movimiento, correspondencia con rubros EEFF y reglas contables. IDs internos de entidades y transacciones son independientes de los códigos contables, aunque se vinculan. Una importación debe prevalidar duplicados, jerarquía y errores antes de aplicar.

**Criterio de aceptación:** importar catálogo válido, agregar una subcuenta, configurar una operación y rastrear su asiento hasta el rubro del EEFF sin romper el historial.

## 14. DEC-02 — Saldos de apertura y migración (págs. 12–13)

**14.1. Saldos y migración:** gerencia solicita trasladar la información de Contabilidad Visual a QUIVO, de al menos los últimos 3 a 5 años (objetivo de 5, mínimo deseado 3), sujeto a disponibilidad y calidad de los datos. No confundir migración histórica con saldos de apertura: los primeros son movimientos y documentos de años anteriores; los segundos son saldos de cuentas patrimoniales y auxiliares a la fecha de corte para iniciar la nueva gestión. Ejemplo: CxC Bs 1.000 debe desglosarse por deudor y obligación; la suma auxiliar debe coincidir con el Mayor.

**14.2. Cierre 2026:** según gerencia, la gestión se cierra el 31 de diciembre y la contadora entrega la información en los primeros días de enero. Posteriormente el auditor dispone de un plazo de 120 días según la práctica indicada; confirmar fecha concreta, obligación y plazo aplicable. El SIN establece 120 días posteriores al cierre fiscal para liquidación/pago del IUE cuando corresponde [5]; no constituye por sí solo un plazo universal de auditoría o presentación de EEFF para este Sindicato.

**14.3. Saldos provisionales:** no se asume una apertura provisional obligatoria. Gerencia prefiere migrar al menos el último año para el arranque y disponer de saldos conciliados al 31/12/2026. Si por calendario se necesita apertura provisional, únicamente con autorización, identificación de versión, fecha de corte y procedimiento de ajuste posterior; no inventar saldos ni limitar la corrección a un único asiento si los auxiliares también cambian.

**Aclaraciones:** apertura con caja y bancos por moneda, ahorros individuales, CxC/CxP por tercero y obligación, inventario valorizado, activos/depreciación y demás saldos. Las cuentas de resultados inician nueva gestión conforme al cierre contable. Migración controlada: inventariar tablas/exportaciones, mapear IDs y cuentas, respaldar fuente, importar en entorno de prueba, deduplicar, conciliar por gestión, registrar excepciones y validar con contadora. Definir corte para que no se dupliquen movimientos entre sistemas; si ventanilla arranca antes de contabilidad, conservar operaciones de origen pendientes de contabilizar con ID único y procesarlas una sola vez. Ajustar contabilidad y auxiliares en conjunto.

**Advertencia de alcance:** la cotización original, pág. 5, excluía migración histórica masiva y utilizaba 2026 como referencia de validación. La solicitud actual de 3–5 años amplía esa previsión. Gerencia/desarrollo deben validar acceso a datos, exportabilidad, calidad, alcance, costos y calendario antes de comprometerla. No se afirma que la migración ya esté realizada.

**Criterio de aceptación:** comparar saldos de cierre/apertura y totales por gestión contra la fuente; comprobar que no hay duplicados ni huérfanos; documentar diferencias y aprobar con la contadora antes de producción.

## 15. DEC-17 — Préstamos en dólares por USD 38.000 (pág. 13)

**15.1. Estado:** seleccionar «No sé, hay que averiguar». El formulario menciona USD 38.000 del informe 2025, con vencimientos en julio/agosto de 2026. Confirmar al migrar; no asumir que el saldo sigue vigente.

**15.2. Acreedor e interés:** desconocidos, consultar solo si son necesarios para cargar la obligación real y con autorización. Sirven para conciliar capital pendiente, intereses, vencimientos y pagos; no son necesarios para diseñar la base de datos. Desarrollo puede trabajar con datos ficticios/anonimizados; la contadora registra los reales en el sistema con permisos adecuados.

**15.3. Estructura aprobada:** integrar préstamos en CxP como tipo de obligación financiera, con ID, acreedor, moneda, capital original/pendiente, tasa y condiciones si aplican, cronograma, intereses reconocidos, amortizaciones, documentos, estados y reprogramaciones. No duplicar pasivos ni intereses ni crear un módulo bancario complejo innecesario.

**Criterio de aceptación:** consultar un préstamo en USD y distinguir amortización de capital, intereses, saldo y vencimiento; mostrar equivalente BOB conforme a la regla cambiaria aprobada.

## 16. DEC-11 — Respaldos y archivo (pág. 14)

**16.1. Retención:** política empresarial definida: conservar al menos 5 años de información en la nube QUIVO; luego entregar respaldo al Sindicato para almacenamiento local, sin pérdida de información por al menos 10 años. Es una política mínima propuesta por gerencia, no una afirmación del plazo legal máximo. Confirmar obligaciones de conservación tributaria/documental y quién custodia el archivo local. No eliminar información mientras exista obligación legal, auditoría, disputa o falta de respaldo verificado.

**16.2. Acceso:** seleccionar «Administrador y contadora». Ambos pueden solicitar copias y exportar datos contables según permisos; administrador gestiona respaldo completo y restauración mediante procedimiento autorizado. Proteger datos personales, credenciales y bitácoras.

**Aclaraciones:** respaldos automáticos diarios recomendados, almacenamiento protegido, control de acceso, prueba de restauración, registro de entregas y verificación de integridad. Archivar gestiones con documentos, relaciones, IDs y trazabilidad; conservar capacidad de consulta/restauración y no romper referencias de saldos abiertos. La eliminación operativa solo después de entrega verificada y autorización, conforme a retención aplicable.

**Criterio de aceptación:** restaurar una copia de prueba y comprobar que asientos, documentos, socios, Kardex y auxiliares mantienen sus relaciones; documentar entrega de respaldo histórico recuperable.

## 17. DEC-12 — Plan de cuentas «externos» (pág. 14)

**17.1. Decisión:** no se requiere un tercer plan ni planes contables paralelos. Un único plan oficial debe estar bien estructurado y correlacionarse con las clasificaciones/rubros y formatos exigibles del Servicio de Impuestos Nacionales para preparar EEFF. La contadora debe validar las exigencias concretas; no se presupone un catálogo universal obligatorio sin verificar. Mantener equivalencias de presentación cuando corresponda. Un entorno de pruebas puede utilizar una copia del plan oficial, aislado de producción, sin constituir otra contabilidad real. La posibilidad de crear/importar un plan nuevo en DEC-01 es una capacidad de configuración/versionado, no un mandato de mantener varios planes oficiales activos.

**Criterio de aceptación:** generar los reportes internos y EEFF mediante un solo plan oficial con agrupaciones o equivalencias de presentación, sin duplicar asientos.

## 18. DEC-09 — Planillas de sueldos (pág. 15)

**18.1. Formato:** la propuesta de plantilla salarial ya fue enviada al equipo: QUIVO_Planillas_Salariales_Bolivia_2026.xlsx. La contadora debe completar/validar los datos y condiciones reales; no esperar una nueva plantilla para diseñar la estructura. No afirmar que el Excel está homologado para carga oficial OVT, Gestora o SIAT; verificar formatos y normativa antes de producción.

**18.2. Motor salarial:** separar parámetros normativos versionados (SMN por vigencia anual o cambio normativo, tasas laborales/patronales, topes, escalas, RC-IVA y UFV aplicable), datos contractuales por trabajador (ID, cargo, haber básico, fecha de ingreso, jornada y régimen) y novedades mensuales (días trabajados, bonos, horas extras, anticipos, descuentos y créditos fiscales). El SMN no reemplaza automáticamente el haber básico individual. La contadora introduce los datos y valida cálculos; el administrador supervisa cambios según permisos. No fijar fórmulas/tasas en código sin mecanismo de vigencia y respaldo normativo.

**Aclaraciones:** generar planilla salarial, aportes patronales, planilla tributaria y boletas; separar provisiones de beneficios sociales de aportes patronales; integrar gastos y obligaciones con plan de cuentas y CxP; el pago posterior disminuye obligación y caja/banco sin duplicar gasto. Guardar versión de parámetros aplicada por periodo, historial salarial, aprobación, comprobantes y exportaciones. Confirmar régimen específico del Sindicato, bases de antigüedad, novedades, formatos y reglas antes de liquidar salarios reales. Integración BCB suministra UFV cuando corresponda; no calcular con datos faltantes. Las actualizaciones normativas no alteran planillas históricas cerradas.

**Criterio de aceptación:** cambiar SMN para 2027 no modifica planilla 2026; un trabajador con sueldo contractual superior conserva su haber salvo cambio autorizado; la planilla aprobada genera obligaciones y asientos equilibrados, y el pago posterior cancela los saldos correspondientes.

## 19. DEC-19 — Identificadores y expediente económico integral (complementario)

**Definido:** búsqueda principal por placa, navegación hacia socio y árbol de vehículos; búsqueda alternativa por nombre, CI, ID y otros criterios. Usar ID permanente para socio, vehículo, obligación, operación, comprobante y asiento. Placa y nombre son visibles y pueden cambiar; guardar historial de titularidad/placa. No confundir estos IDs con códigos del plan de cuentas.

**Relaciones funcionales sugeridas:** SOC-001 → VEH-001 (placa A) / VEH-002 (placa B); cada vehículo → Kardex y cumplimiento por gestión; socio/tercero → CxC, CxP, ahorro, aportes, beneficios y pagos; obligación → abonos/documentos; operación → comprobante, asiento, caja/banco, inventario y fondos cuando corresponda. Cada relación permite navegación bidireccional según permisos. Los IDs ilustrativos no imponen formato técnico de claves primarias; el equipo puede elegir UUID u otra clave estable.

El expediente muestra qué debe el socio, qué le debe el Sindicato, por qué concepto, a qué vehículo se vincula, importes originales y pendientes, fechas, moneda, estado, documentos, responsables y saldos a fecha de corte. No netear ahorros contra deudas automáticamente. CxC/CxP también admiten terceros que no son socios; la suma de auxiliares debe coincidir con sus cuentas de control.

**Criterio de aceptación:** desde una CxC de reposición se navega al socio y vehículo, después al comprobante y asiento; desde el socio se ven todos sus vehículos y obligaciones, sin perder la titularidad histórica.

## 20. DEC-20 — Auditoría y trazabilidad (complementario)

**Definido:** toda creación, corrección, anulación, reversión, aprobación y modificación relevante conserva ID de registro, usuario/rol, fecha/hora real, fecha contable, valores anteriores/nuevos, motivo, referencia de origen y autorización si corresponde. Asientos automáticos conservan la identidad del usuario que originó la operación, además del origen automático. Filtros por usuario, fecha, módulo, importe, estado y operación. Prohibir eliminación física de evidencia desde permisos ordinarios; preservar bitácora incluso al desactivar usuarios.

Contadora edita datos/asientos del mismo día (hora de Bolivia), incluido lo hecho por auxiliar. Administrador puede corregir históricos con trazabilidad; periodos cerrados requieren procedimiento de reapertura o ajuste controlado. Las correcciones deben actualizar todos los efectos asociados (caja, Kardex, CxC/CxP, ahorro, stock, asiento y reportes), sin perder el original. No permitir a la auxiliar modificar registros guardados.

**Criterio de aceptación:** una corrección de Bs 900 a Bs 90 conserva antes/después, autores, motivo y referencias; no deja duplicidades ni descuadra auxiliares.

## 21. DEC-21 — Motor contable e integración (complementario)

**Definido:** una operación se registra una sola vez y produce efectos relacionados según reglas aprobadas. Admitir asientos simples y compuestos con múltiples líneas Debe/Haber, contrapartidas por medio de pago, moneda, concepto, fondo y vigencia. Validar Debe = Haber, cuentas de movimiento activas, periodo habilitado, permisos, existencia de fondos/stock cuando aplique y ausencia de duplicidad. La glosa es el texto libre ordinario; demás datos se seleccionan o calculan. Permitir ajustes/reclasificaciones especializados con respaldo.

**Módulos conectados:** recaudación, Kardex, ahorro, aportes, CxC/CxP, caja/bancos, conciliaciones, inventarios, activos y depreciaciones, planillas y contabilidad. Diario, Mayor, Balance de Comprobación y EEFF se derivan de los mismos movimientos, no de registros paralelos. Conciliar CxC, CxP, ahorros e inventarios con cuentas de control y realizar conciliación bancaria por cuenta y periodo, registrando partidas en tránsito, diferencias, respaldo y cierre. No crear ajustes por diferencias temporales ya contabilizadas. Mantener comprobantes, reportes PDF/Excel y trazabilidad a sus fuentes.

**Criterio de aceptación:** venta de letrero por Bs 50 con costo Bs 30 (ejemplo sin impuestos) genera ingreso Bs 50, salida de stock, costo Bs 30 y asiento equilibrado; el cobro posterior de una CxC ya reconocida no crea otro ingreso. Un fallo de conexión no deja efectos parciales ni duplicados.

## 22. DEC-22 — Parametrización por institución (complementario)

**Aprobado:** evitar reglas rígidas de Tiquipaya. Configurar por institución y vigencia: fechas de gestión; semanas/calendario; mínimo de hojas; precio; fecha límite y regla de Canastón; conceptos, permisos, fondos/proyectos; moneda y denominaciones; medios de pago y cuentas receptoras; plan de cuentas y reglas contables; formatos de comprobantes/reportes; parámetros salariales/tributarios; fuente de cambio y UFV; políticas de respaldo. Mantener historia y responsable de cada cambio. La posibilidad de reutilizar el producto no obliga a implementar multiempresa completo ahora; aislar datos si se incorpora esa capacidad.

**Criterio de aceptación:** configurar una futura institución con mínimo y precio distintos sin modificar el código ni los registros de Tiquipaya. Mantener los parámetros de cada gestión reproducibles.

## 23. Validaciones pendientes y próximos pasos

**Contadora/Sindicato:** confirmar fechas exactas de gestión, regularización y devolución anual; reconocimiento de CxC por faltantes del Canastón, pagos parciales y altas a mitad de gestión; lista de fondos, retiros anticipados y flujo de ahorro junto a hoja; situación tributaria, cuenta 21304 y retenciones; tarifas actuales; formato de recibo con Anett; método de inventario; tasa BCB aplicable y diferencias de cambio; aprobación del plan de cuentas, saldos y apertura; estado real de préstamos; plazos legales de conservación y auditoría; validación de planilla salarial y formatos oficiales.

**Desarrollo/QUIVO:** actualizar backlog y modelo de datos con DEC-19 a DEC-22, corregir regla de bloqueo de nueva gestión, permisos y fondos; validar API BCB, dimensionar migración de 3–5 años y acordar fechas con gerencia; demostrar criterios de aceptación y restauración. No requiere preguntar nuevamente reglas ya definidas ni solicitar datos sensibles reales para modelar la base de datos.

**Control de cambios:** este documento corrige las respuestas previas que indicaban bloqueo de nueva gestión hasta regularizar y ausencia de migración masiva. La primera regla queda reemplazada por la elegibilidad del Canastón; la segunda requiere acuerdo de alcance. Los datos pendientes se conservan como tales, no se interpretan como aprobación automática.

## 24. Referencias y documentos de trabajo

- Formulario «Decisiones para la base de datos», equipo de desarrollo, 9/12/2026, 15 páginas.
- Cotización técnica y comercial QUIVO QV-TIQ-CONT-2026-11, 4/11/2026, especialmente módulos 1–12 y condiciones de migración, pág. 5.
- Backlog funcional original y Especificación funcional QUIVO Tiquipaya V2.0; capítulos 1–9 de formación contable; plantilla QUIVO_Planillas_Salariales_Bolivia_2026.xlsx.
- Respuestas de gerencia del 10/12/2026, fuente de las decisiones operativas aquí consolidadas.

**Fuentes oficiales bolivianas consultadas el 10/12/2026:**

- [1] SIN, Sistema Tributario Integrado (STI): https://siatanexo.impuestos.gob.bo/index.php/regimenes-tributarios/regimenes-especiales/sistema-tributario-integrado-sti
- [2] Gaceta Oficial, Decreto Supremo 23027: https://gacetaoficialdebolivia.gob.bo/normas/verGratis_gob/9799
- [3] Gaceta Oficial, Ley 2493 (modificación art. 49.b Ley 843): https://gacetaoficialdebolivia.gob.bo/normas/verGratis_gob/17890
- [4] SIN, consultas sobre exención IUE y formalización: https://siatinfo.impuestos.gob.bo/index.php/impuesto-asunto/exencion-iue
- [5] SIN, obligaciones tributarias y plazo IUE: https://siatinfo.impuestos.gob.bo/index.php/obligaciones-tributarias

**Nota final:** las fuentes externas sustentan el marco normativo general, no acreditan el régimen particular ni los saldos del Sindicato. El documento es una respuesta funcional de gerencia para desarrollo y revisión profesional; no certifica cumplimiento tributario, implementación técnica ni aceptación contractual de ampliaciones.
