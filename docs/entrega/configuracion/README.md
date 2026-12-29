# Configuración inicial del sistema

Lo que el sistema necesita para empezar a cobrar. El plan de cuentas está aparte, en [`plan_cuentas_modelo.csv`](../../plan-cuentas-modelo/plan_cuentas_modelo.csv).

| Archivo | Qué trae |
|---|---|
| [`conceptos.csv`](conceptos.csv) | Todo lo que se cobra y se paga: cuenta, fondo o reparto, precio, quién lo cobra |
| [`catalogos.csv`](catalogos.csv) | Gestiones, fondos, series, bancos, cajas, líneas, feriados de 2027 y cuentas de deudas |
| [`articulos.csv`](articulos.csv) | Los materiales que se venden (letreros, panters, logos, libreta, adhesivos): precio, fondo y cuentas. Se crean con existencia cero |

Las series empiezan cada año en cero. Los precios de `conceptos.csv` rigen desde el 1-ene-2026; el precio de un artículo rige desde el día en que se carga.

## Cómo revisarlos (contadora)

1. Abrir en Excel. Cada fila tiene un **estado**:
   - `listo`: se va a cargar tal como está. Revisar que sea correcto.
   - `por validar`: **no se carga**. La columna **falta** dice qué hay que responder.
   - `no se carga`: a propósito (repetido, traspaso o deuda que tiene su propia pantalla). La columna **falta** dice por qué. No hay nada que responder.
2. Para resolver una fila: completar lo que falta, poner `listo` y borrar la columna **falta**.
3. La columna **si_no_responde** dice cómo se cargaría la fila si el precio no llega a tiempo. El programa **no la aplica**: se decide el 26-dic y se escribe a mano en la fila (para «importe libre»: `precio` = `libre`, `quien_cobra` = `Solo Contabilidad`, estado `listo`).
4. Guardar como **CSV UTF-8**. El número de una cuenta bancaria **no va en el repositorio** (ver abajo) y se escribe como texto, para que Excel no lo convierta en `1,23E+12`.

Cómo se escriben las columnas de `conceptos.csv`:

| Columna | Valores |
|---|---|
| tipo | `Ingreso`, `Ingreso con fondo propio`, `Ahorro de afiliados`, `Egreso (gasto)`, `Dinero de terceros`, `Garantía`, `Aporte patrimonial`, `Cobro de una cuenta por cobrar`, `Traspaso entre cajas` |
| quien_cobra | `Solo Contabilidad`, `Contabilidad y Administración`, `También ventanilla` (la auxiliar; solo con precio fijo, salvo `10016`) |
| fondo | El código del fondo (`FON-ADM`), `al registrar` (lo elige quien registra), `sin fondo`, o un reparto `FON-ADM=57 + FON-PCA=33` que sume el precio |
| precio | El importe en Bs, o `libre` (se escribe al cobrar) |
| uso | Vacío, salvo los conceptos que usan las pantallas de cobro (`hoja`, `ahorro`, `nivelacion`, `frecuencia_…`) |
| requisito | Vacío, salvo el Canastón: `cuota_sindical` y `pro_canaston` se cobran indicando la gestión; `multa` impide la entrega mientras tenga saldo una deuda registrada contra su cuenta. Solo en ingresos sin `uso` |
| pide_persona, precio_estable | `si` o `no`. En egresos, persona registrada solo en pagos a personas; en los demás basta el beneficiario escrito |
| cuenta | En el traspaso, la de diferencia de cambio; en los dos conceptos de deudas, `ganancia + pérdida` |

No están en la lista, a propósito: 10008, 10030, 10031, 10032 y 10036 (repiten a otro); 10040 y 10050 (los dos adhesivos) y 10018 (llantas) van en `articulos.csv`.

Las cantidades en existencia y su costo no van en estos archivos: se cargan en la pantalla de existencia inicial.

## Cómo correrlo (CTO)

Parte de una base **vacía**: solo con la organización y el primer administrador. Antes, el administrador crea en Configuración → Usuarios una cuenta temporal con rol Contabilidad; se desactiva al terminar. Es la única que usa el programa.

```bash
export NEXT_PUBLIC_SUPABASE_URL=https://…            # la dirección del proyecto
export NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY=…        # la clave publicable, nunca la de servicio
export CON_CORREO=…
read -rsp "Clave: " CON_CLAVE; echo; export CON_CLAVE

pnpm cargar:configuracion              # solo revisa y muestra lo que haría
pnpm cargar:configuracion --aplicar    # escribe
```

En producción, primero el respaldo (`scripts/respaldar.sh`). Mirar que la línea `Proyecto:` sea el que se quiere.

- Se puede repetir: lo que ya está igual se salta.
- Los precios y repartos que se cambien después en pantalla no lo detienen: compara lo que rige desde la fecha `desde` (en un artículo, su primer precio).
- Si algo ya existe **con otro valor**, no escribe nada y dice qué es. No pisa lo cargado ni lo cambiado en pantalla.
- Las cuentas agregadas, renombradas o apagadas en pantalla con el plan ya activo no la detienen: salen como «aviso» y se dejan como están.
- **Quién usa cada caja no se carga** (son datos de personas): después de crear los usuarios, asignarlos en Configuración → Cajas. Hasta entonces, con más de una caja del mismo tipo, nadie sin asignar puede cobrar.
- En una fila «banco», `valor` es `general` o `ahorro`. No se puede cambiar cuando la cuenta ya tiene movimientos.
- En una fila «cuenta_deuda», `valor` es `cobrar`, `pagar` o `rendir`: `rendir` es una cuenta por cobrar de anticipos o fondos a rendir, la única cuyas deudas se pueden rendir.
- Si la base rechaza un paso, se detiene y dice qué quedó cargado.
- Después de cargar, resolver filas `por validar` y volver a correr carga solo lo nuevo.
- Lo que no hace: usuarios, saldos ni deudas; los socios y vehículos tienen su propio programa (abajo). Las cuentas de faltante y sobrante del arqueo no se cargan: el sistema ya usa `6410101` y `4310103` del plan.
- Sin nombre y número de cuenta del banco no hay pase al cierre. Se cargan por pantalla (Configuración → Cajas), o con una copia de la carpeta **fuera del repositorio**:

  ```bash
  cp -r docs/entrega/configuracion ~/carga-smtt      # completar ahí las filas «banco» y ponerlas «listo»
  CARGA_CARPETA=~/carga-smtt pnpm cargar:configuracion
  ```

  Antes de aplicar, cotejar con el extracto cada número que muestra la revisión. Borrar la copia al terminar.
- **Con el plan ya activo, cambiar una cuenta pide permiso.** El programa lo dice al revisar; para aplicar hace falta además `export SUPABASE_SERVICE_ROLE_KEY=…` (se escribe como la clave, sin que quede en el historial): con `CON_CLAVE` ya comprobada abre los cambios por 10 minutos y los cierra al terminar. Sin esa variable no escribe nada.
- **Activar una cuenta que está inactiva:** ponerla `true` en la columna `activa` de [`plan_cuentas_modelo.csv`](../../plan-cuentas-modelo/plan_cuentas_modelo.csv), junto con sus grupos si también están inactivos, y volver a correr. Con el plan ya activo solo se enciende si alguna fila de la carga la usa; si no, se enciende en «Plan de cuentas», en el menú. Nunca apaga una cuenta. El plan se lee siempre del repositorio, no de `CARGA_CARPETA`.

## Socios y vehículos (CTO)

`pnpm cargar:socios` carga la «Lista de socios» que imprime el sistema anterior del sindicato: personas, afiliación a su línea, vehículos con placa, año y notas, e inquilinos (como clientes). **La lista tiene datos personales: nunca entra al repositorio, a Linear ni a un documento.** El programa se niega a leerla desde aquí y solo imprime cantidades. El número de móvil y «DOBLE HERRAMIENTA» van a sus campos, no a la nota; al repetir, a lo ya cargado se le completan desde la nota si siguen vacíos. Si dos vehículos traen el mismo número, no se pone en ninguno: sale como cantidad.

Usa las mismas variables que el programa de arriba, y además:

```bash
mkdir -m 700 ~/carga-socios && cp "…/LISTA DE SOCIOS.xls" ~/carga-socios/socios.xls
cd ~/carga-socios && soffice --headless --convert-to 'csv:Text - txt - csv (StarCalc):59,34,76,1' socios.xls && cd -
export SOCIOS_CSV=~/carga-socios/socios.csv
export SOCIOS_DESDE=2026-12-23      # la fecha en que se imprimió la lista
export GESTION_EXENTA=2026          # deja escrito que 2026 no se debe; ponerla siempre
export SOCIOS_CEROS=~/carga-socios/codigo-0.csv          # qué es cada fila con código «0»; obligatorio si la lista las tiene
export SOCIOS_DECISIONES=~/carga-socios/decisiones.csv   # opcional: «fila;grupo;documento;movil», lo que decidió el sindicato
export SOCIOS_BAJAS=~/carga-socios/bajas.txt             # opcional: placas que ya no trabajan, una por línea («placa;línea» si no es radiomóvil)

pnpm cargar:socios                  # solo revisa
pnpm cargar:socios --aplicar        # escribe
```

- **Orden:** puede ir antes o después de la configuración. Ensayado el 25-dic en una base vacía, primero los socios y después la configuración, con una lista ficticia: los dos entran completos, repetirlos no agrega nada y ningún vehículo queda bloqueado para 2027.
- En la computadora del CTO, `bash ~/carga-socios/cargar.sh` hace todo: pide el correo y la clave, revisa y pregunta antes de escribir.
- **No se puede deshacer:** un socio o un vehículo no se borra. Primero el respaldo (`scripts/respaldar.sh`).
- **Lo dudoso no se carga.** Queda en `socios-por-revisar.csv`, junto a la lista, con la fila y qué falta: nota de que vendió o está de baja, placa en dos filas, mismo documento en dos personas, nombres muy parecidos, línea vacía. La contadora corrige la lista y se vuelve a correr: carga solo lo nuevo. Cómo se resuelve cada una:
  - dice que vendió o que está de baja y sigue activo: borrar esa nota; ya no está: poner «(0)» delante de la placa, o solo «0» si no tiene, y clasificar esa fila como inactiva;
  - es la misma persona: escribir el nombre y el documento iguales en sus filas; son dos: poner a cada una su documento;
  - dos personas con el mismo nombre y documentos distintos: borrar las filas y registrarlas por pantalla.
- **Código «0»** (CTO, 28-dic-2026; reemplaza a la regla del 26-dic). Con un motivo escrito al lado, la persona está **activa y bloqueada**; sin motivo, inactiva. Lo dice `SOCIOS_CEROS`, un CSV con las columnas «Fila», «Código», «Nombre», «Cómo queda» («Activo…» o «Inactivo…») y «Respuesta» (vacía: si alguien escribió ahí, pasarlo a «Cómo queda»). El programa comprueba que cada fila sea de esta lista.
  - **Activa y bloqueada:** entra la persona, afiliada a su línea, y si tiene placa propia su vehículo, activo y con ese bloqueo; si la placa la usa otra persona o no tiene, se bloquea la persona, sin vehículo. El motivo es lo escrito entre paréntesis junto al nombre o, si no, la observación (hasta 300 letras). No compra semanas desde la actual hasta que Contabilidad la desbloquee; lo atrasado sí se cobra.
  - **Inactiva:** no se carga. Si ya está en el sistema no se borra: sale en `-inactivos-ya-cargados.csv` para que lo apruebe el CTO.
  - A lo que una carga anterior dio de baja como «código 0» se lo reactiva (no se crea otro). Lo que Contabilidad ya desbloqueó no se vuelve a bloquear. Lo dado de baja o cambiado por pantalla no se toca.
  - Se pregunta, sin tocar nada: si Contabilidad ya desbloqueó a la persona y ahora tocaría el otro tipo de bloqueo; si la lista da la placa a otro y en el sistema sigue siendo de la persona con «0»; y si una placa de las bajas se reactivó o cambió después de `SOCIOS_DESDE`. Sale en `-ya-en-el-sistema.csv`.
  - Cada vehículo se bloquea apenas se registra o reactiva; los bloqueos de persona, al final. Las hojas de la gestión exenta que ya estén anotadas no se pisan.
  - `-detalle.csv` lleva además con quién del sistema se unió cada persona «0» sin carnet que coincidió solo por el nombre: mirarlo antes de aplicar.
  - Antes de aplicar, leer `-bloqueados-a-cargar.csv`: fila, qué hará y motivo.
- **Al repetir, usar siempre la misma `SOCIOS_DESDE` y `GESTION_EXENTA` de la primera carga** (2026-12-23 y 2026). El programa no lo comprueba. Una carga cortada se retoma repitiéndola.
- **Antes de cargar en producción** tienen que estar aplicadas las migraciones hasta `20270220000000_socios_bloqueados`. El `cargar.sh` de la computadora del CTO necesita la línea de `SOCIOS_CEROS`.
- **Lo que se corrija por pantalla se corrige también en la lista** antes de repetir.
- Lo que ya está en el sistema no se toca: si una placa o un documento es de otra persona, o un vehículo se dio de baja o cambió después, se salta y queda en `socios-ya-en-el-sistema.csv`.
- Una persona con dos vehículos es una sola: se reconoce por su documento o, si no tiene, por su nombre completo.
- **Decisiones y bajas.** Las filas con el mismo grupo son la misma persona; en documento y móvil, vacío deja lo de la lista y «-» es ninguno. Una placa de baja no se carga, y si ya está en el sistema se da de baja; su titular deja la línea solo si no tiene otro vehículo en ella. La lista de frecuencias 2027 es solo de radiomóviles: una baja de otra modalidad detiene el programa, salvo que se escriba su línea en las bajas (`placa;VOLQUETAS`, `placa;L16`), que es como se anota una baja decidida de un vehículo concreto. Antes de aplicar, leer el archivo `-detalle.csv`.
- `GESTION_EXENTA` marca 2026 como exento, con el motivo «Cargado de la lista de socios del sistema anterior». Contabilidad puede poner después las semanas reales en la ficha del vehículo, mientras no haya comprado su primera hoja de 2027.
- Los archivos que deja el programa llevan nombres: se crean solo para quien lo corre (600). Al terminar, con las filas dudosas ya resueltas, borrar `~/carga-socios`.

## Motivos de reposición

La auxiliar cobra «Reposición de material» (`10016`) en «Vender material»: escribe qué se repuso y el importe. Es el único concepto de importe libre que puede cobrar. Un motivo con precio fijo puede ser un concepto propio, y la contadora agrega los que quiera sin programar: Configuración, Conceptos, «Nuevo concepto»; ingreso, serie MV, precio fijo, quién puede cobrarlo «También ventanilla», cuenta `4130106`, fondo Bolsa Común. Aparece solo en «Otros ingresos» de la auxiliar. Los motivos ya conocidos entran como filas nuevas de `conceptos.csv`, con código `10016-1`, `10016-2`, etc.
