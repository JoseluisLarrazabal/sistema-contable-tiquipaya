# Rediseño QUIVO: qué se tomó del PR #140

| | |
|---|---|
| Fecha | 27-dic-2026 |
| Origen | PR #140 de la analista (rama `anett/entrega-uat`). El CTO aprobó su contenido; la rama no se unió porque chocaba con lo publicado y tenía defectos |
| Rama | `feat/reskin-quivo`, sin migraciones |

## Tomado

- Paleta, fuente Outfit, radios, título y textos de marca; emblema en la entrada, la barra y el papel.
- Fecha dd/mm/aaaa y listas con búsqueda, con componentes rehechos.
- Rótulos «CxC y CxP», «Unidades» y «Cuenta contable por pagar / por cobrar»; enlace a Plan de cuentas desde Configuración.
- Tarjeta «Ahorro total» en Resumen, bajo «Dinero hoy»: es lo acumulado en cajas y banco de ahorro, no lo de una gestión.
- Página `/pendientes`.
- Hoja de ruta sin rollo y sin la marca COPIA; desaparece «Ajustar impresión».

## Cambiado y por qué

- **Contraste:** su versión dejaba texto invisible (1:1) sobre fondos oscuros. Ese texto usa `--color-on-ink`; se oscureció `ink-mute` y los textos de ejemplo de los campos. Todo llega a 4,5:1.
- **Logo de los recibos no usado:** `logo-sindicato.png` trae errores de escritura («TIQUIAYA», «Resolizión», «160 DE ENERO DE 1955») y contradice al emblema (26-ene-1988). Se usa solo el emblema, reducido. **Pendiente:** confirmar la fecha de fundación.
- **Papel por puesto:** no se fuerza el rollo en los recibos. El CEO decidió rollo de 80 mm donde lo hay y carta con firmas donde no, así que quedó la lista «Papel de los recibos». **28-dic:** el rollo pasa a ser el papel por omisión (carta solo en el puesto que la eligió) y la lista salió de Cobrar; sigue en Ahorros, Otros ingresos, Vender material y Planillas. **29-dic:** la lista se quitó; el papel lo fija el documento ([`formatos-impresion.md`](formatos-impresion.md)).
- **Sin calibrado en la app:** se quitaron los desplazamientos en mm. Si la hoja preimpresa no calza, se corrige en el código.
- **Página pública:** `/pendientes` se ve sin sesión (ruta exacta). La aprobó el CTO el 27-dic. Su lista es del 24-dic y se actualiza a mano.
- **No integrado:** su configuración local (Supabase, IP, polyfill), guiones y skill, «Otro…» en conceptos, rollo forzado, compactación del egreso, columnas «Tipo» y «Responsable», casillas de modalidad en Cobrar, «Ventas por período» e indicadores.

## No verificado

- Papel físico: impresora térmica, carta y posición sobre la hoja preimpresa.
- Lectores de pantalla y móvil real.
- Impresión del arqueo y de la constancia de traspaso entre fondos (sin registros en la demo).

## Cómo revertir

Revertir los commits de la rama. No toca la base ni los datos.
