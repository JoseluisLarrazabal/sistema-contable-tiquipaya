# QUIVO | Ajustes, estados financieros, cierre y apertura de gestión

**Proyecto:** Sistema Contable Integral — Sindicato Mixto de Transportistas Tiquipaya  
**Documento:** Lineamientos funcionales para desarrolladores  
**Versión:** 1.1 — Revisión del acceso a EEFF preliminares  
**Estado:** Propuesta funcional para implementación y validación contable.

## 1. Objetivo y alcance

Implementar un flujo de cierre anual que asegure la integridad de los registros, facilite los ajustes necesarios y separe la preparación contable, la revisión profesional y la emisión de estados financieros definitivos.

El sistema automatiza cálculos, registros y controles; no sustituye el criterio de la contadora ni del profesional responsable de la revisión.

### Decisión funcional principal

La contadora del sindicato tendrá una **vista general y resumida de los estados financieros (EEFF) preliminares**, únicamente de consulta interna. No tendrá acceso a su presentación detallada, descarga, impresión oficial, exportación PDF/Excel ni emisión como EEFF definitivos.

La restricción se aplica a la **vista de EEFF**, no a los libros contables, balances de comprobación, auxiliares ni registros de soporte que necesita utilizar para preparar y corregir la contabilidad.

El profesional externo autorizado tendrá acceso a los EEFF detallados para revisión, observación y validación, así como a los exportables definitivos una vez cumplido el flujo de aprobación. La intervención externa es una política funcional propuesta; se debe confirmar con el sindicato su alcance, obligatoriedad, designación y facultades de aprobación. No se presume una obligación legal general de auditoría externa.

## 2. Calendarios y corte de gestión

- Gestión contable: del 1 de enero al 31 de diciembre, con cierre anual al 31/12.
- Gestión operativa: 52 semanas; en el caso 2027, su semana 01 inicia el 28/12/2026.
- Ambos calendarios son independientes. La fecha de registro y la fecha de devengado determinan el periodo contable según la naturaleza del hecho; el kardex utiliza la gestión operativa y la semana correspondiente.
- Un cobro de hoja de 2027 en diciembre de 2026 no genera por sí solo un anticipo: debe evaluarse el momento de devengo conforme al criterio ratificado por la contadora.
- Ninguna venta, cobro, obligación o ajuste debe duplicarse al cambiar de gestión.

## 3. Flujo de cierre anual

```mermaid
flowchart TD
    A[Conciliaciones y balance preliminar] --> B[Asientos de ajuste]
    B --> C[Balance de comprobación ajustado]
    C --> D[EEFF preliminares: vista general contadora]
    D --> E[Revisión detallada: profesional externo]
    E --> F{¿Existen observaciones?}
    F -->|Sí| G[Ajustes autorizados por contadora]
    G --> C
    F -->|No| H[Validación de versión de EEFF]
    H --> I[Cierre definitivo y bloqueo]
    I --> J[EEFF definitivos: exportación autorizada]
    I --> K[Apertura de nueva gestión]
```

| Etapa | Resultado |
|---|---|
| 1. Conciliaciones | Verificar diario, mayor, caja, bancos, CxC, CxP, ahorros, inventarios y activos. |
| 2. Ajustes | Calcular, revisar y contabilizar ajustes autorizados. |
| 3. Balance ajustado | Validar partida doble, saldos finales y conciliación de auxiliares. |
| 4. EEFF preliminares | Vista resumida para la contadora, identificada como preliminar. |
| 5. Revisión externa | Vista detallada, soportes y observaciones; devolución para corrección si corresponde. |
| 6. Aprobación | Validar una versión específica de los saldos y EEFF; registrar responsable y fecha. |
| 7. Cierre definitivo | Generar asientos de cierre; bloquear la gestión y preservar la versión aprobada. |
| 8. Emisión y apertura | Habilitar exportación definitiva al profesional autorizado y trasladar saldos a la nueva gestión. |

Las cifras del resultado de gestión se obtienen del balance ajustado **antes** de cancelar las cuentas nominales. Los EEFF aprobados deben preservarse como una versión histórica; no reconstruir el Estado de Resultados a partir de cuentas ya saldadas.

## 4. Apartado de ajustes contables

Incorporar dentro de Contabilidad un apartado **Ajustes y cierre de gestión**, con registro manual de asientos y reglas de cálculo configurables.

| Ajuste | Modalidad propuesta | Control funcional |
|---|---|---|
| Depreciación de activos fijos | Semiautomática | Costo, fecha disponible para uso, vida útil, método y depreciación acumulada. No depreciar terrenos. |
| Amortización de intangibles | Semiautomática | Activos reconocidos, vida útil y política aprobada. |
| Diferencias de cambio | Semiautomática | Saldo original M/E, valor contable, tasa de cierre y diferencia. |
| Mantenimiento de valor | Semiautomática | Contratos o derechos indexados; índice pactado y fechas aplicables. |
| Ajuste integral por inflación | Configurable, inactivo por defecto | Activar solo con fundamento normativo y política aprobada. |
| Devengamiento de ingresos y gastos | Manual o semiautomática | Reconocer efectos económicos del periodo; distinguir anticipos y obligaciones. |
| Provisiones y obligaciones laborales | Manual o semiautomática | Reconocimiento respaldado; no asumir obligaciones inexistentes. |
| Diferencias de inventario | Semiautomática | Conteo físico, saldo del kardex, costo y acta de diferencia. |
| Deterioro y previsión por incobrabilidad | Manual o semiautomática | Evidencia, criterio profesional y autorización. |
| Reclasificaciones contables | Manual | Corrección de naturaleza o vencimientos; no duplicar saldos. |
| Otros ajustes | Manual | Cuenta imputable, contrapartida, glosa y soporte. |

**Semiautomático:** el sistema calcula y prepara una propuesta de asiento; la contadora revisa, modifica la propuesta cuando corresponda y autoriza su contabilización. No contabilizar dos veces una misma regla para el mismo periodo, partida y versión.

Los ajustes pueden realizarse durante la gestión cuando corresponda, no únicamente en el cierre anual.

### Validaciones de asientos

- Debe y Haber deben cuadrar.
- Solo cuentas imputables, activas y compatibles con el hecho.
- Fecha contable, gestión, concepto, identificación del auxiliar y moneda cuando corresponda.
- Ningún ajuste puede eliminar o modificar directamente un asiento contabilizado.
- Las correcciones se realizan con reversos o asientos de ajuste vinculados al asiento original.
- Conservar documento de respaldo, usuario y justificación.
- Usar aritmética decimal exacta; no utilizar números de punto flotante binario para saldos monetarios.

## 5. Tipo de cambio, UFV y mantenimiento de valor

El sistema debe separar tres tratamientos:

| Tratamiento | Base |
|---|---|
| Diferencias de cambio | Variación del tipo de cambio de saldos monetarios en moneda extranjera. |
| Mantenimiento de valor | Variación de un índice o referencia pactada contractualmente (por ejemplo UFV). |
| Ajuste integral por inflación | Reexpresión de EEFF conforme al marco contable aplicable. |

### Requisitos funcionales

- Mantener un histórico fechado de tipos de cambio del BCB, con serie identificada y fuente.
- Mantener un histórico diario de UFV, con valor y fuente BCB.
- Registrar moneda original, unidades, tasa de operación, equivalente en Bs y fecha.
- Preservar tasas históricas de amortizaciones y contratos anteriores.
- Obtener la tasa de cierre aprobada al 31/12; calcular la diferencia respecto del importe en libros de las partidas monetarias aplicables.
- No reexpresar automáticamente bienes no monetarios medidos al costo histórico por el solo cambio de cotización del dólar.
- No aplicar UFV a todas las cuentas indiscriminadamente. Las cláusulas de mantenimiento de valor requieren sustento.
- Los dólares en custodia deben conciliarse por titular y moneda; no convertirlos en efectivo propio ni depositarlos automáticamente.
- Mostrar la base de cálculo, valor anterior, valor actualizado, diferencia y asiento propuesto.
- Conservar el valor de cierre en la apertura, sin contabilizar nuevamente la misma diferencia.

En Bolivia, la Resolución CTNAC 03/2020 suspendió el ajuste integral por inflación de la NC 3 desde el 11/12/2020. La reactivación requiere pronunciamiento del CTNAC; el boletín técnico de enero de 2026 explica los criterios que deben evaluarse. No se ha confirmado una resolución posterior de reactivación en las fuentes consultadas. Verificar la normativa aplicable al cierre antes de habilitarlo. Esto es distinto del mantenimiento de valor contractual y de las diferencias de cambio contemplados en la NC 6.

## 6. Acceso a estados financieros

### 6.1 Contadora — EEFF preliminares resumidos

Vista exclusiva de consulta **general**, sin el formato detallado de los EEFF destinados a revisión o emisión formal.

Mostrar, como ejemplo:

- Balance General: total activo corriente y no corriente, pasivo corriente y no corriente, patrimonio y comprobación de igualdad.
- Estado de Resultados: total de ingresos, costos, gastos y excedente o déficit.
- Flujo de efectivo: grandes categorías y efectivo inicial/final, cuando esté preparado.
- Patrimonio: saldo inicial, variación principal y saldo final, cuando esté preparado.
- Estado del cierre, alertas de inconsistencias y fecha del último cálculo.

No habilitar en esta vista:

- Desglose detallado por cuenta ni navegación desde los EEFF hacia el detalle.
- Notas completas, presentación oficial, firmas ni dictamen.
- Descarga PDF, Excel, impresión oficial, exportación masiva o acceso directo a los exportables definitivos.
- Aprobación final ni emisión oficial.

La vista deberá mostrar claramente **PRELIMINAR — CONSULTA INTERNA**, la gestión y el estado de revisión. El acceso restringido a EEFF no elimina el acceso autorizado de la contadora al libro diario, mayor, balance de comprobación, auxiliares, comprobantes, kardex, conciliaciones y reportes operativos.

### 6.2 Profesional externo autorizado — revisión completa

- Acceso a EEFF detallados: Balance General, Estado de Resultados, Flujo de Efectivo, Cambios en el Patrimonio y notas/soportes que correspondan al marco aplicado.
- Consulta detallada de saldos, cuentas, auxiliares y documentos dentro de los permisos de revisión.
- Registro de observaciones y devolución de la versión para ajustes.
- Validación o aprobación de la versión en el sistema conforme a las facultades que defina el sindicato.
- Emisión y exportación PDF/Excel de la versión definitiva únicamente después de su aprobación y cierre.
- Registro de identidad, fecha, versión aprobada y, cuando corresponda, documentos de firma o informe independiente.

La validación en el sistema no sustituye la firma formal ni un dictamen de auditoría. Si se contrata un auditor independiente, su trabajo y dictamen deben permanecer diferenciados de la responsabilidad de preparar y aprobar los EEFF.

### 6.3 Matriz de permisos propuesta

| Funcionalidad | Contadora | Profesional externo |
|---|---|---|
| Asientos manuales y de ajuste | Sí, con trazabilidad | No |
| Libros y auxiliares | Sí | Consulta autorizada |
| Balance de comprobación | Sí, detallado | Sí |
| EEFF preliminares resumidos | Sí | Sí |
| EEFF detallados | No | Sí |
| Formular observaciones | Sí | Sí |
| Solicitar correcciones | Sí | Sí |
| Aprobar versión de EEFF | No | Según facultades autorizadas |
| Emitir y exportar EEFF definitivos | No | Sí, después de aprobación y cierre |
| Modificar directamente asientos contabilizados | No | No |

El comité fiscalizador interno conserva sus permisos específicos de consulta de movimientos. El delegado mantiene los accesos acordados en los requisitos operativos. La auxiliar no adquiere permisos de validación ni ajuste por este flujo. El superadmin administra accesos y configuración; no tiene autorización contable automática.

Las restricciones deben aplicarse en servidor, API y generación de documentos; ocultar botones en la interfaz no es suficiente. Separar la administración técnica de la autorización profesional.

## 7. Estados de la gestión y control de versiones

Estados funcionales propuestos: ABIERTA → EN_AJUSTES → EN_REVISION → VALIDADA → CERRADA.

- EN_REVISION: congelar la versión remitida; el profesional externo observa sin modificar.
- Si existen observaciones: retornar a EN_AJUSTES mediante autorización y generar nueva versión.
- VALIDADA: aprobación vinculada a una versión de saldos y reportes. Cualquier cambio material invalida la aprobación y requerirá nueva revisión.
- CERRADA: bloquear registros ordinarios de la gestión; preservar los asientos, soportes, EEFF y documentos emitidos.

El cierre y apertura deben ejecutarse una sola vez por gestión, evitando duplicidades ante reintentos. Una reapertura excepcional exige autorización, justificación, auditoría y nueva validación cuando afecte cifras aprobadas. No sobrescribir versiones oficiales previas; identificarlas como sustituidas cuando corresponda.

## 8. Cierre contable definitivo

- Generar asientos especiales de cierre de las clases 4 (ingresos), 5 (costos) y 6 (gastos) del catálogo propuesto.
- Determinar el excedente o déficit y trasladarlo al rubro patrimonial correspondiente según política aprobada.
- Conservar resultados y EEFF aprobados sin duplicar su exposición patrimonial.
- Generar balance posterior al cierre.
- Bloquear el ejercicio anterior; mantener consulta histórica.
- Permitir emisión de exportables definitivos únicamente al rol autorizado.

No confundir el cierre anual con el **precierre y cierre operativo diario de caja**: este último congela movimientos antes del arqueo, documenta diferencias y bloquea operaciones del día; el cierre anual cancela cuentas de resultado y traslada saldos.

## 9. Apertura de nueva gestión

Al 01/01, trasladar los saldos conciliados de activos, pasivos y patrimonio y los auxiliares que los sustentan:

- Caja, bancos y partidas en tránsito.
- CxC por socio/vehículo/documento y CxP por acreedor/documento.
- Ahorros, garantías y otras obligaciones pendientes.
- Inventarios (cantidad y costo) y activos fijos (costo, depreciación acumulada y vida útil restante).
- Moneda extranjera original y equivalentes al cierre.
- Resultados acumulados según la política aprobada.

Las cuentas de ingreso, costo y gasto inician en cero. Los correlativos anuales de comprobantes y asientos acordados reinician desde 1; códigos de cuentas e identificadores de socios, vehículos, artículos y proveedores no se reinician.

Si el cierre anterior aún se encuentra en revisión, permitir el registro de las operaciones corrientes de la nueva gestión conforme al proceso de transición aprobado. Identificar cualquier apertura provisional como tal; regularizarla mediante procedimiento trazable sin duplicar saldos ni operaciones. El inicio del calendario operativo de hojas no depende de la apertura contable definitiva.

## 10. Control de seguridad y auditoría

Conservar en cada acción: usuario, rol, fecha/hora, gestión, tipo de operación, estado anterior/nuevo, versión, justificación, respaldo, aprobación y vínculos con comprobantes/asientos.

Toda emisión oficial identifica la gestión, fecha de emisión y versión aprobada. Los exportables anteriores deben conservarse y distinguirse si fueron sustituidos.

## 11. Criterios de aceptación (QA funcional)

- [ ] La contadora ve los EEFF preliminares solo en forma resumida, sin acceder al desglose de EEFF ni a exportables oficiales.
- [ ] La contadora sigue pudiendo consultar los libros y auxiliares detallados necesarios para trabajar.
- [ ] El profesional externo puede consultar EEFF detallados y devolver observaciones, sin alterar los asientos.
- [ ] Ningún usuario no autorizado obtiene el detalle restringido o exportable mediante URL, API o cambio de estado.
- [ ] Los asientos manuales y semiautomáticos respetan partida doble y se autorizan antes de contabilizar.
- [ ] Las tasas BCB y UFV guardan su fecha y fuente; los ajustes son reproducibles y no duplicados.
- [ ] El ajuste integral por inflación permanece inactivo hasta confirmación normativa y aprobación.
- [ ] Una corrección posterior a la aprobación invalida la versión y exige nueva revisión.
- [ ] Solo la versión aprobada y cerrada se puede emitir oficialmente por el rol autorizado.
- [ ] El cierre y la apertura no duplican asientos ni saldos, incluso ante reintentos.
- [ ] Los auxiliares de apertura concilian con sus cuentas de control.
- [ ] Los correlativos contables anuales se reinician sin reiniciar códigos de catálogo ni maestros.
- [ ] Las hojas del 28–31 de diciembre conservan su gestión operativa 2027 y su tratamiento contable según devengo aprobado.

## 12. Referencias de contexto y validaciones pendientes

- Plan de Cuentas Integral QUIVO — Tiquipaya, propuesta V1.0.
- Documentos de aclaraciones y respuestas de la contadora, entregas 01 y 02.
- BCB: [Unidad de Fomento de Vivienda (UFV)](https://www.bcb.gob.bo/?q=node%2F33).
- CTNAC: [Resolución 03/2020 — suspensión del ajuste integral por inflación](https://www.auditores.org.bo/static/uploads/00_Resolucion_CTNAC_003-2020_VF.pdf).
- CTNAC: [Boletín Técnico Informativo, enero de 2026](https://auditoresbolivia.com/wp-content/uploads/2026/01/1_CTNAC_Boletin_1_2026.pdf).
- NC 6: diferencias de cambio y mantenimiento de valor (referencia técnica; validar aplicación al marco del sindicato).

**Pendiente de ratificación:** criterio de devengo de hojas, política de tipo de cambio e indexación, saldos de apertura, tratamiento de custodia, alcance de la revisión externa, facultad de aprobación y firmas requeridas.

**Regla final:** preparación contable y revisión interna resumida por la contadora; revisión detallada, validación autorizada y emisión definitiva por el profesional externo designado, bajo la política que apruebe el sindicato.
