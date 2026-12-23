# Configuración inicial del sistema

Dos archivos con lo que el sistema necesita para empezar a cobrar. El plan de cuentas está aparte, en [`plan_cuentas_modelo.csv`](../../plan-cuentas-modelo/plan_cuentas_modelo.csv).

| Archivo | Qué trae |
|---|---|
| [`conceptos.csv`](conceptos.csv) | Todo lo que se cobra y se paga: cuenta, fondo o reparto, precio, quién lo cobra |
| [`catalogos.csv`](catalogos.csv) | Gestiones, fondos, series, bancos, cajas, líneas, feriados de 2027 y cuentas de deudas |

Las series empiezan cada año en cero y los precios rigen desde el 1-ene-2026.

## Cómo revisarlos (contadora)

1. Abrir en Excel. Cada fila tiene un **estado**:
   - `listo`: se va a cargar tal como está. Revisar que sea correcto.
   - `por validar`: **no se carga**. La columna **falta** dice qué hay que responder.
2. Para resolver una fila: completar lo que falta, poner `listo` y borrar la columna **falta**.
3. Guardar como **CSV UTF-8**. El número de una cuenta bancaria se escribe como texto, para que Excel no lo convierta en `1,23E+12`.

Cómo se escriben las columnas de `conceptos.csv`:

| Columna | Valores |
|---|---|
| tipo | `Ingreso`, `Ingreso con fondo propio`, `Ahorro de afiliados`, `Egreso (gasto)`, `Dinero de terceros`, `Garantía`, `Aporte patrimonial` |
| quien_cobra | `Solo Contabilidad`, `Contabilidad y Administración`, `También ventanilla` (la auxiliar; solo con precio fijo) |
| fondo | El código del fondo (`FON-ADM`), `al registrar` (lo elige quien registra), `sin fondo`, o un reparto `FON-ADM=57 + FON-PCA=33` que sume el precio |
| precio | El importe en Bs, o `libre` (se escribe al cobrar) |
| uso | Vacío, salvo los conceptos que usan las pantallas de cobro (`hoja`, `ahorro`, `nivelacion`, `frecuencia_…`) |
| pide_persona, precio_estable | `si` o `no` |

No están en la lista, a propósito: 10008, 10030, 10031, 10032 y 10036 (repiten a otro) y 20000 «derecho de trabajo» (no se cobra por el sistema).

## Cómo correrlo (CTO)

Deja una base **vacía** lista: solo con la organización y el primer administrador. Antes hace falta una cuenta con rol Contabilidad (es temporal: se crea en Configuración → Usuarios y se desactiva al terminar).

```bash
export NEXT_PUBLIC_SUPABASE_URL=https://…            # la dirección del proyecto
export NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY=…        # la clave publicable, nunca la de servicio
export ADM_CORREO=…  CON_CORREO=…
read -rsp "Clave ADM: " ADM_CLAVE; echo; read -rsp "Clave CON: " CON_CLAVE; echo; export ADM_CLAVE CON_CLAVE

pnpm cargar:configuracion              # solo revisa y muestra lo que haría
pnpm cargar:configuracion --aplicar    # escribe
```

En producción, primero el respaldo (`scripts/respaldar.sh`). Mirar que la línea `Proyecto:` sea el que se quiere.

- Se puede repetir: lo que ya está igual se salta.
- Si algo ya existe **con otro valor**, no escribe nada y dice qué es. No pisa lo cargado ni lo cambiado en pantalla.
- Si la base rechaza un paso, se detiene y dice qué quedó cargado.
- Después de cargar, resolver filas `por validar` y volver a correr carga solo lo nuevo.
- Lo que no hace: usuarios, socios, vehículos, saldos, deudas, cuentas de sobrante y faltante del arqueo, ni los conceptos de traspasos y de deudas.
