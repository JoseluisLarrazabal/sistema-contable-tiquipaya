# DEC-06 — Impresora, arqueo y denominaciones

## Impresora de ventanilla

- Uso: **recibo de ahorro (AH)** en ticket térmico de 80 mm. La hoja de ruta y la venta de materiales siguen en hoja carta.
- Marca: **Epson**
- Modelo: **EcoTank L3310**
- Ancho de papel: **80 mm** (8 cm); largo 10 cm (confirmado en muestra)
- Tipo de papel: Rollo térmico
- Conexión: **Red**
- Sistema operativo: Pendiente
- Driver o utilidad de impresión: Pendiente
- Acceso físico: **No disponible al momento**. La prueba física de impresión queda pendiente.

## Alcance del reporte general

- El reporte general de ingresos y egresos del sindicato **NO incluye** los ahorros de los socios.
- Los depósitos y devoluciones de ahorro se gestionan de forma **independiente** (reporte de ahorro aparte).

## Campos del comprobante (recibo de ahorro)

- Formato: ticket térmico de 80 mm.
- Incluir el **usuario responsable** que registró la operación.
- Incluir el **origen de la operación** conforme a las definiciones existentes del sistema.
- Incluir **fecha realizada y hora**.
- Verificar los demás campos contra los formatos originales del sindicato.
- Obtener los datos desde los **registros reales de la operación**; no usar valores escritos manualmente ni asignados de forma ficticia.

## Preparación técnica (equipo)

- [x] Entorno de pruebas local con datos ficticios (DEMO-01).
- [x] Verificar previamente las funcionalidades implementadas.
- [x] Identificar las funcionalidades disponibles para la validación con la contadora.
- [x] Documentar las incidencias encontradas.
- [x] Preparar el acta de aceptación UAT con espacios para resultados, observaciones y firmas (`docs/entrega/uat/acta-aceptacion-uat.md`).
- [x] Diferenciar las pruebas técnicas del equipo de las pruebas de aceptación de la contadora.
- [ ] Ejecutar las pruebas de aceptación con la contadora. **No registrar como aprobada una UAT que todavía no se ejecutó.**

## Funcionalidades disponibles para validación con la contadora

Disponibles en `main`:

- Socios y vehículos (alta, consulta y edición).
- Cobro de hoja de ruta.
- Cobro de ahorro.
- Recibos HR y AH en hoja carta, con reimpresión y anulado. La hoja de ruta reimpresa no lleva COPIA; los recibos sí.
- Caja diaria: consulta de cajas y movimientos.

No disponibles todavía:

- Ticket térmico de 80 mm para el recibo de ahorro.
- Usuario responsable y origen en el recibo.
- Venta de materiales.
- Frecuencias (radiomóvil y volqueta).
- Egresos y pagos.
- Kardex / Canastón.
- CxC y CxP.
- Préstamo en USD.
- Reportes REP-04 y reporte de ahorro.
- Impresión por lotes.

## Incidencias técnicas documentadas

- Los recibos salen en rollo de 80 mm salvo en el puesto que elija hoja carta en la lista «Papel de los recibos» (COM-01, 24-dic; la lista reemplazó al diálogo el 27-dic; el 28-dic el rollo pasó a ser el papel por omisión y la lista salió de Cobrar). La hoja de ruta, los egresos y los arqueos van siempre en hoja.
- El recibo no muestra el usuario responsable ni el origen de la operación.
- La venta de materiales no está implementada.
- La impresión por lotes no está implementada.
- No hay acceso físico a la impresora; falta la prueba real de impresión.

## Muestras recibidas

- [x] Hoja de ruta (`docs/Sindicato_Archivos/REPORTES/FORMATO HOJA DE RUTA.pdf`).
- [x] Recibo de ahorro (`docs/Sindicato_Archivos/REPORTES/RECIBO DE AHORRO.pdf`).
- [x] Venta de materiales (`docs/Sindicato_Archivos/REPORTES/FORMATO VENTA DE MATERIALES  A DETALLE  ( VARIOS ITEMS).pdf`).
- [ ] Formato de arqueo (no aplica réplica física: el formato debe ser intuitivo en el sistema).

Todas las muestras deben tener nombres, carnets y datos personales tapados.

## Denominaciones para arqueo

- [x] Bs 200
- [x] Bs 100
- [x] Bs 50
- [x] Bs 20
- [x] Bs 10
- [x] Bs 5
- [x] Bs 2
- [x] Bs 1
- [x] Bs 0,50
- [x] Bs 0,20
- [x] Bs 0,10
- [x] USD 100
- [x] USD 50
- [x] Otros billetes USD: No (confirmado: solo se usan billetes de USD 100 y USD 50)

## Formato de arqueo

- Diseño: Intuitivo en el sistema (sin formato físico previo obligatorio).
- ¿Se firma por la contadora? Pendiente confirmar.
- ¿Supervisa el administrador? Opcional / Pendiente confirmar.
- ¿Banco y cheques se presentan aparte? Pendiente confirmar.
- Observaciones: Denominaciones USD cerradas en 100 y 50. Tamaño de papel confirmado: 80 mm de ancho × 10 cm de largo, rollo térmico. **El ticket térmico es solo para el recibo de ahorro (AH); hoja y ahorro siguen separados.** Formato de arqueo intuitivo en el sistema. Muestras de los 3 recibos en `docs/Sindicato_Archivos/REPORTES/`. AUX-06 ya imprime HR y AH en hoja carta según `docs/formatos-impresion.md`; queda pendiente la calibración contra el formulario físico y el modo ticket térmico para AH. Impresora confirmada: Epson EcoTank L3310 por red; sin acceso físico al momento.

## Series anuales

- Los asientos se reinician en 1 cada **1 de enero** (no el 28-dic). Los asientos de 2026 no cambian.
- Pendiente: la contadora no definió qué series de recibos deben ser anuales (HR, AH, MV, EG u otras). Anotar la definición cuando la confirme.

## Aprobación

- Respondido por: Contadora (información recibida)
- Fecha: 2026-12-18
- Evidencia adjunta: Pendiente acta de aceptación firmada
- Estado: Pendiente de ejecución de la UAT con la contadora
