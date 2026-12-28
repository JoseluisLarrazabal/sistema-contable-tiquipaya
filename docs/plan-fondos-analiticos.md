# Plan: el traspaso entre fondos es analítico, sin asiento

**Pedido (CTO, 28-dic-2026):** «En traspaso de fondos es una acción analítica, no un movimiento contable. Lo que debe haber ahí es cajas como las que salen en arqueo, y tú analíticamente puedes mover el dinero de un fondo a otro. La tabla que sale en traspaso de fondos está bien, solo quitarías el campo asiento […] y sale de contabilidad al menú hamburguesa.»

Reemplaza a FON-01, que registraba un asiento manual con la misma cuenta en los dos lados. En producción no hay ningún traspaso registrado (comprobado el 28-dic), así que nada se convierte.

## Qué cambia

1. **Sin asiento.** Un traspaso no toca el libro, las cajas, los bancos ni los reportes contables. Ya no se elige una cuenta.
2. **Tarjetas por fondo**, como las del arqueo: nombre, código y saldo. Tocar una la pone en «Sale de».
3. **Saldo del fondo** = lo cobrado menos lo gastado en ese fondo, más lo recibido y menos lo entregado en traspasos. Lo cobrado y lo gastado salen de «Resultado por fondo» del informe de movimientos (`informe_bases`), sumado por gestión: es dinero, no devengado, y los dos números coinciden siempre. Lo que no lleva fondo se dice aparte.
4. **Un fondo puede quedar en negativo**: se avisa antes de guardar, no se impide. Los saldos arrancan en cero y puede faltar cargar algo.
5. **Tabla** igual, sin la columna «Asiento», con un número propio del traspaso. La constancia impresa sigue: la firman el responsable de caja y el delegado (contadora, 24-dic).
6. **Anular** desde la misma tabla, con motivo. No se borra ni se edita.
7. **Menú:** solo «Fondos» en el menú principal, en `/fondos`. Sale de Contabilidad; la dirección anterior redirige.

## Criterios

- Registrar y anular no crean asientos ni cambian Sumas y Saldos, cajas ni el informe.
- La suma de los saldos no cambia con un traspaso.
- Repetir un envío no duplica; dos registros a la vez no repiten número.
- Registran y anulan Contabilidad y Administración; Delegado y fiscalización miran; auxiliar y secretaría no entran.

## Cómo quedó (28-dic, sin unir ni aplicar en producción)

- Migración `20270210500000_fondos_analiticos`, prueba 169 (reescrita), ajustes en 124 y 202. Pantalla en `src/app/(app)/fondos/`; `/contabilidad/fondos` redirige.
- Número del traspaso: uno correlativo por sindicato, sin reinicio anual. El de un anulado no se reutiliza.
- Registrar exige abierto el mes de la fecha del traspaso; anular, el mes de hoy (como los asientos manuales), para poder corregir un error de un mes ya cerrado.
- El saldo suma el informe de movimientos gestión por gestión en cada visita: con muchos años habrá que guardar el saldo de cada gestión cerrada.
