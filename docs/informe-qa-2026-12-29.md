# Informe de QA del sistema completo (29-dic-2026)

Pedido por el CTO el 29-dic. Es una revisión: **no se cambió nada del sistema**. Se hizo en una copia local de `main` (`1254fce`) con datos inventados (unos 960 vehículos); en producción solo se leyó.

## Qué se probó

- 108 pantallas con los seis roles en computadora (1366 px) y, con Contabilidad y Auxiliar, en celular (390 px): errores, desbordes, accesibilidad, permisos y tiempos.
- Los formularios de las pantallas de Contabilidad enviados vacíos, mirando si la base escribía algo, y los principales con datos inválidos: ceros, negativos, letras, tres decimales, fechas imposibles o futuras, duplicados.
- De punta a punta: cobro, ahorro, devolución, otros ingresos, egreso, deudas, compra y venta de material, traspaso, movimiento del banco, anulación, arqueo, precierre y cierre del día, condonación, alta y baja de socio y vehículo, bloqueo, asiento manual, depreciación.
- Doble clic, dos pestañas cobrando la misma semana, sesión vencida a mitad de un cobro y botón atrás.

## Defectos

### Graves

| N.º | Dónde | Qué pasa |
|---|---|---|
| 1 | Ficha del vehículo, «Dar de baja el vehículo» | Se ejecuta con un clic, sin confirmar y sin motivo. **No se puede deshacer ese día:** reactivar exige una fecha posterior a la baja y no admite una futura (`reactivar_vehiculo`). El vehículo no puede comprar hasta el día siguiente |
| 2 | Ficha del socio, «Dar de baja al socio» | Pide motivo, pero tampoco se deshace el mismo día: volver a afiliarlo a la misma categoría se rechaza, y sus vehículos quedan como en el punto 1 |
| 3 | Arqueo | «Guardar conteo» sin escribir nada guarda un conteo de Bs 0,00 con todo como faltante, sin confirmar, y queda en el historial |
| 4 | Traspasos y Arqueo, 1366 px o menos | La tabla no entra: en Traspasos se corta la columna «Llega» y los importes («Bs 100» por 100,00); en Arqueo no se ve «Imprimir». Hay que desplazarla de lado y nada lo indica. En 1280 px pasa también en Cajas, Feriados, Activos y Libro Diario |

### Medios

| N.º | Dónde | Qué pasa |
|---|---|---|
| 5 | Alta de persona | Con el mismo nombre y sin documento crea otra persona sin avisar, y una persona no se borra. En producción ya hay 2 nombres repetidos y 324 personas sin documento |
| 6 | Alta de vehículo | Acepta una hoja de ruta sin categoría (línea) |
| 7 | Alta de vehículo | Acepta placas como «ABC» o «99999 ZZZZZ» |
| 8 | Configuración | «Quitar» una caja a un usuario, «Quitar» un feriado y «Desmarcar» una cuenta se ejecutan sin confirmar; «Desmarcar» tiene además el color de la acción principal |
| 9 | Conceptos | «Traspaso entre cajas» sale en rojo como incompleto («25 de 26 listos») y Configuración dice que todo está listo. Es una falsa alarma |
| 10 | `/pendientes` | Página pública, sin sesión, con tareas internas viejas del 22-dic. No tiene datos de nadie, pero ya no sirve |
| 11 | Alta de persona | Guarda los espacios de más («PRUEBA   QA») y acepta números o símbolos como nombre |

### Menores

12. Mensajes con otro formato: «saldo insuficiente en la caja ING al 2026-12-29», «la fecha debe ser posterior a la baja (2026-12-29)», «ahorrado Bs 35.00 por la placa 1010KAX».
13. No acepta «1.234,56», que es como el sistema muestra los importes, y el aviso no dice que se quite el punto.
14. Glosa «respaldo sin respaldo» al escribir «sin respaldo».
15. Cierre del día: con el nombre largo del banco, las etiquetas se parten en dos o tres renglones.
16. Cajas: los botones del encabezado se reparten en dos filas.
17. «Falta pagar» propone desde el 26/12/2022 y muestra más de 500 filas seguidas, sin páginas.
18. Dos avisos para el mismo error en Registrar ahorro y Nueva deuda.
19. Plan de cuentas: la depreciación acumulada se ve positiva aunque resta.
20. Ficha del socio: encabezados a la izquierda y datos a la derecha.
21. Reportes de ingresos, egresos y ventas por periodo: «Emitido por» sin fecha ni hora; los demás la llevan.
22. Conceptos con uso «Ninguno» muestran un aviso rojo sin que haya un problema.
23. Textos internos a la vista: «(uso «hoja»)», «REP-01».
24. Menú de 19 opciones: no entra en una pantalla de 768 px de alto. En celular, el nombre del sistema ocupa tres renglones y se aprieta.
25. El mes sale con el nombre que ponga el navegador.

## Flujos repetitivos

- **Corregir una caja, un banco o una línea:** no hay «Editar»; se vuelve a escribir todo con el mismo código.
- **Socios y vehículos:** solo hay buscador. No hay lista para recorrer, filtrar (activos, de baja, bloqueados, sin carnet) ni exportar.
- **Alta de un socio nuevo:** persona, vehículo y afiliación son pasos separados, y la afiliación se olvida fácil: la persona queda con vehículo y como «No es socio».
- **Arqueo antes del precierre:** no vale para cerrar; hay que contar otra vez. La pantalla lo avisa recién después.

## Lo que funciona bien

- Ninguna pantalla dio error ni salió con textos rotos; cada una carga en 0,6 a 1,7 s con unos 960 vehículos.
- Cada rol entra solo a lo suyo; sin sesión, las pantallas con datos llevan a la entrada.
- Doble clic en cobrar, anular o cerrar el día: un solo registro. Dos pestañas con la misma semana: cobra una y la otra avisa con el recibo.
- Sesión vencida a mitad de un cobro: no se registra nada y lo dice.
- No deja cobrar de más, devolver más que lo ahorrado, sacar más que el saldo, repetir un movimiento del banco ni registrar un asiento que no cuadra.
- Anular devuelve la caja a su saldo exacto; el ahorro se anula junto con su hoja.
- Un vehículo bloqueado o de baja no puede comprar.
- Al final: todos los asientos cuadran, ninguna operación sin asiento, numeración sin saltos y ninguna caja en negativo.
- **Producción (lectura):** cero asientos descuadrados y cero operaciones sin asiento. En siete días, un solo tipo de error: el Canastón que tardaba demasiado, 11 veces, la última el 28-dic a las 08:20; no volvió a salir.

## Lo que no se probó

- Impresión en papel en el Windows de la contadora.
- Contingencia hasta registrar un recibo del talonario; planilla y finiquito completos (la primera planilla es enero de 2027); conciliación con un extracto cargado; cierre de mes y de gestión; alta de un activo hasta guardar. Se abrieron y se enviaron vacíos, y tienen pruebas automáticas, pero en esta vuelta no se recorrieron.
- Crear usuarios: la copia local no tiene la clave de servicio.

## Orden propuesto para corregir

Primero 1 a 4. Después 5 a 10. El resto en una sola pasada. La corrección espera la decisión del CTO.
