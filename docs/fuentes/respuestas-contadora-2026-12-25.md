# Lo que pidió la contadora, contado por Anett (25-dic-2026)

Mensaje de voz de Anett al CTO, transcrito. El CTO pidió tomarlo como palabra de la contadora, separar lo que hay que hacer y dejar fuera lo de interfaz. Aquí va sin nombres de personas.

| Pedido | Estado al llegar | Qué se hace |
|---|---|---|
| No pedir datos de 2025 para vender | Resuelto el 25-dic (#120) | Nada |
| Radiomóvil: que se pueda vender; sale solo Bs 54 | Funciona así: es su tarifa semanal (contadora, 22-dic) | Nada. Paga solo eso: la hoja de ruta es la rotación semanal de paradas y líneas de los trufis, y los radiomóviles no trabajan así (CTO, 25-dic) |
| Camioneta que paga por mes: que no salgan las 52 semanas | Había un botón «Marcar el mes», con las 52 semanas a la vista | Se cobra por mes; las semanas sueltas quedan plegadas |
| Cada modalidad con lo suyo | Hecho: hoja de ruta, radiomóvil, camioneta y volqueta | Nada |
| Actualizar las líneas de la lista | Faltaban ocho en producción | Cargadas el 25-dic (CAT-05): 18 líneas en producción |
| Ahorro predeterminado al crear el socio, opcional, y visible al cobrar la hoja | Sin hacer en el repositorio (Anett dice tener una parte en su equipo) | AHO-06 (SIS-197) |
| El ahorro empieza el 4 de enero; sin validarlo en el sistema | El sistema lo habría propuesto desde el 28-dic | Hasta el 4-ene no se propone; se puede escribir |
| Cuota sindical de Bs 60 por socio, en otros ingresos | Hecho y cargado: concepto 10019, Bs 60, lo cobra también la auxiliar | Comprobar en el navegador que crea su asiento |
| Todo ingreso y egreso se ve como asiento en el Libro Diario | Hecho, con filtro de automáticos y manuales, y del recibo se llega a su asiento | Comprobar cada caso en el navegador |
| Imprimir juntos los arqueos de todas las cajas, con el nombre del responsable y firma del delegado | Se imprimían de a uno y sin nombre: el sistema solo guarda el correo | Botón en el cierre del día y nombre para firmar por usuario |
| Todo ingreso, en recibo térmico | Hecho (COM-01), se elige una vez en cada computadora | Falta probar con la impresora real |
| Todo pago, en hoja con las tres firmas | Salía con dos | COM-04 (SIS-192): Interesado, Autorizado y Responsable |

Para el lunes 28 lo que cuenta es que funcione, que se creen los asientos y que los cálculos no tengan errores; la interfaz, después.

## Cómo quedó (25-dic)

- **Construido:** ahorro habitual, camioneta por mes, arqueos juntos con nombres, tres firmas y pase a banco con glosa. Reglas en [`plan-28-dic.md`](../plan-28-dic.md).
- **Comprobado en el navegador con datos ficticios:** hoja con ahorro, radiomóvil, camioneta por mes, volqueta, cuota sindical, Pro-Canastón, garantía, material, ahorro solo, egreso, compra, cobro de deuda, deuda por pagar y su pago. Cada uno creó su asiento, los 51 asientos cuadran, ninguna operación quedó sin asiento y todos se ven en el Libro Diario.
- **Firmas con el cargo, sin nombres (CTO, 25-dic):** reemplaza el pedido del nombre del responsable. Es como sale si no se escribe ningún nombre.
- **Por confirmar con ella:** si el ahorro cuenta por la fecha en que se cobra o por la semana (hoy: desde el 4 de enero y solo por semanas desde ese día); si un socio con dos vehículos ahorra una vez o dos (hoy se propone en cada uno, con un aviso).
