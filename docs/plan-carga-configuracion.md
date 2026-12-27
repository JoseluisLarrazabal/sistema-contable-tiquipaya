# Plan: cargar la configuración del sindicato con un programa (SIS-184, parte 1)

| | |
|---|---|
| Fecha | 22-dic-2026 |
| Aprobado por | CTO, 22-dic-2026: la configuración de producción se carga con un programa el 26 o 27-dic, en lugar de a mano el 28 |
| Rama | `feat/carga-configuracion`. Sin migración |
| Motivo | Producción tiene una organización y un administrador, nada más (comprobado el 22-dic). Son casi 400 cuentas y más de 100 conceptos: a mano, el mismo día en que se empieza a cobrar, no alcanza el tiempo |
| Quién lo ejecuta | El CTO, en su terminal, después de que la contadora apruebe SIS-185. Ella revisa el resultado. **Cambió el 25-dic:** el CTO autorizó que lo corra el equipo técnico, solo con lo que ya está listo |
| Corrido en producción | 25-dic-2026, 11:50. 238 pasos: gestiones 2026 y 2027, plan de 397 cuentas, 6 fondos, 7 series, 6 cajas, 12 feriados, 22 cuentas de deudas, 62 conceptos y 46 artículos sin existencia. Repetido en modo revisión: 0 por crear, 0 distintos. Estado: 18 de 18 listos, después de crear el usuario auxiliar y asignar las cajas de los dos. No hay asientos ni operaciones |
| Falta cargar | 24 filas `por validar` (bancos, líneas, adhesivos y llantas, conceptos con cuenta dudosa), y repetir el programa para los 14 conceptos que el 27-dic pasaron a importe libre. Se completan en los CSV y se repite el programa. Las cajas no pasan dinero al banco hasta cargar los bancos. Las series empiezan en 1, decidido por el CTO el 25-dic |

## Alcance

Un script que deja una base vacía lista para cobrar: plan de cuentas, gestiones 2026 y 2027, fondos, cajas, series, líneas, feriados, conceptos, reglas con reparto, precios y usos.

**Fuera:** socios, vehículos, usuarios, saldos y deudas (los carga el sindicato, SIS-186) y los datos ficticios de la demo (parte 2).

## Decisiones

1. **Mismas funciones que la pantalla.** El script entra con un usuario y su contraseña y llama a las funciones públicas. No usa la clave de servicio ni escribe en las tablas: la base valida todo y la bitácora dice quién lo hizo.
2. **Un solo usuario, de Contabilidad** (corregido el 22-dic). Puede llamar a todas las funciones que la carga necesita, y los precios solo los pone ese rol; no hay ninguna exclusiva de administrador. El administrador crea una cuenta temporal de contadora de QUIVO, que se desactiva al terminar.
3. **Los datos viven en CSV** en `docs/entrega/configuracion/`, para que la contadora los revise sin leer código. El plan de cuentas sigue en `docs/plan-cuentas-modelo/plan_cuentas_modelo.csv`. Los artículos van en `articulos.csv` y se crean con `crear_articulo`; el conteo y el costo van por la pantalla de existencia inicial.
4. **Una fila «por validar» no se carga.** El script la lista. Nunca completa un dato que falta con una suposición.
5. **Sin `--aplicar` no escribe nada:** valida los archivos y muestra lo que haría.
6. **Se puede repetir.** Lo que ya está igual se salta. Si algo existe con otro valor, se detiene y lo dice; no lo pisa. No cuentan como diferencia los precios y repartos puestos después en pantalla, ni las cuentas agregadas, renombradas o apagadas en un plan activo (salen como aviso). Una cuenta que el archivo activa se enciende solo si la carga la usa (corregido el 23-dic, con CTB-10).
7. **Orden en los conceptos que reparten:** la regla con fecha 1-ene-2026 y el reparto que suma el precio, y después el precio. Al revés, el precio de 2026 puede perder su reparto cuando entre uno de 2027 (`plan-reglas-hojas.md`).

## Cómo se corre en producción

1. Respaldo (`scripts/respaldar.sh`), aunque la base esté vacía.
2. Sin `--aplicar`: leer la lista de lo que hará y de lo que falta.
3. Con `--aplicar`.
4. `Configuración` muestra como pendientes los usuarios y lo que aún no tiene datos: las líneas, mientras su fila siga «por validar». El banco y el pase al cierre no figuran como pendientes aunque falten: se completan cuando haya nombre y número de cuenta, que no se guardan en el repositorio (`CARGA_CARPETA` o la pantalla).
5. La contadora revisa cuentas, repartos y precios en pantalla.
6. Desactivar la cuenta temporal.

**Cómo revertir:** mientras no haya operaciones, se restaura el respaldo o se corrige desde la pantalla. Después del primer cobro, solo desde la pantalla.

## Verificación

- Base local vacía con el administrador creado por `crear-adm-inicial.mjs`: cargar, repetir (no cambia nada), y cobrar una hoja, una frecuencia de cada modalidad, una nivelación de 2026, un ahorro y un egreso. Cada uno queda con su asiento y sus fondos.
- Un CSV con un reparto que no suma, una cuenta que no existe y una fila «por validar».
- Ninguna contraseña aparece en pantalla, en los argumentos ni en un error.
