# Vidas útiles de los activos fijos (28-dic-2026)

Entregó: el CTO, por chat. Fuente que cita: D.S. 24051 (tabla fiscal). El documento la propone como «catálogo inicial configurable, sujeto a la validación de la contadora».

| Activo fijo | Vida útil | Tasa anual |
|---|---|---|
| Terrenos y lotes | No se deprecia | 0 % |
| Edificaciones | 40 años | 2,5 % |
| Muebles y enseres de oficina | 10 años | 10 % |
| Maquinaria en general | 8 años | 12,5 % |
| Equipos e instalaciones | 8 años | 12,5 % |
| Vehículos automotores | 5 años | 20 % |
| Equipos de computación | 4 años | 25 % |
| Herramientas en general | 4 años | 25 % |
| Silos, almacenes y galpones | 20 años | 5 % |
| Tinglados y cobertizos de madera | 5 años | 20 % |
| Tinglados y cobertizos de metal | 10 años | 10 % |
| Viviendas para el personal | 20 años | 5 % |
| Alambrados, tranqueras y vallas | 10 años | 10 % |
| Caminos interiores | 10 años | 10 % |

La segunda lista del documento (barcos, aviones, agricultura, ganado, petróleo) no tiene categoría en el plan del sindicato y no se cargó.

## Cómo se aplicó

| Categoría del sistema | Vida cargada | Fila de la tabla |
|---|---|---|
| `1230201`, `1230202`, `1230203` Edificaciones | 40 | Edificaciones |
| `1230801` Muebles, enseres y equipos de oficina | 10 | Muebles y enseres de oficina |
| `1230802` Equipos de computación | 4 | Equipos de computación |
| `1230803` Equipos de comunicación y radio | 8 | Equipos e instalaciones |
| `1230804` Maquinaria, herramientas y equipos | 8 | Maquinaria en general. Una herramienta suelta: 4 años en su ficha |
| `1230805` Vehículos propios del sindicato | 5 | Vehículos automotores |
| `1230301`, `1230302` Obras complementarias | vacía | Depende de la obra: va en la ficha de cada activo |
| `1230806` Otros activos fijos | vacía | Depende del bien: va en la ficha de cada activo |

- La migración llena solo lo vacío; no cambia una vida ya escrita.
- El sistema ya calcula por meses sobre el saldo pendiente, sin redondear la tasa mensual, como pide el documento.
- El ejemplo del documento (cuota anual de Bs 1.500 a 4 años) coincide con el cálculo: Bs 125 al mes.
- El fondo que paga el gasto de cada categoría se puso el 31-dic (#226, elección delegada por el CTO). Sin fondo la depreciación no se registra; la contadora puede cambiarlo.
- La tasa fiscal puede no ser la vida contable (NIC 16): la contadora puede cambiarla en «Configuración», «Activos fijos».

## Al crear una cuenta de bien en el plan (CEO, 28-dic)

«En categoría dice el CEO que uses la vida útil del decreto supremo […] pero al crear la cuenta en el plan de cuentas, que la añadas donde corresponde, según la agrupación que hemos hecho.»

Al agregar una cuenta dentro de `12302`, `12303` o `12308`, el formulario pregunta qué bien es y propone los años de la tabla y la cuenta de gasto del grupo; se crean juntas la depreciación acumulada y la categoría. Así una obra complementaria nueva (tinglado, galpón, alambrado) tiene cuenta propia con sus años. Las categorías que mezclan bienes (`1230301`, `1230302`, `1230806`) siguen con los años en la ficha de cada activo.
