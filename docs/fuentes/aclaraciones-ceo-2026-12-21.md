# Aclaraciones del CEO (21-dic-2026)

Documento de una página, «Aclaraciones sistema contable 21 dic». No tiene datos personales. Qué dice, qué cambia y qué falta preguntar.

| # | Qué dice | Contra lo construido | Qué se hace |
|---|---|---|---|
| 1 | Todo el efectivo del día se lleva al banco a la mañana siguiente y la caja empieza en cero | `/caja/traspasos` ya registra el depósito, pero hay que escribir el importe a mano | Proponer el depósito con el saldo del cierre anterior. Lo confirma una persona, con la boleta: nunca es automático (la contadora lo dejó pendiente el 17-dic) |
| 2 | La correlatividad y todos los comprobantes empiezan de cero cada 1 de enero | Las series son continuas | Series anuales: [`../plan-correlativos-anuales.md`](../plan-correlativos-anuales.md). Tiene que estar antes del 1-ene |
| 3 | La gestión cierra contablemente el 31-dic-2026, pero la semana 1 de hojas empieza el «28/10/26». Esas hojas se registran como anticipos | El calendario usa el **28-dic-2026** | Se toma «28/10» como error de tipeo: la contadora escribió «lunes 28-dic-2026» el 17-dic, el 28-oct es miércoles y un recibo del 3-nov es de la semana 45. **Confirmar.** Los anticipos resuelven DEC-24: cuenta `2150101` |
| 4 | La frecuencia no tiene distribución entre fondos, pero la contadora lo explica el 22-dic | Por defecto, completa a Administración | Sin cambio hasta su respuesta (DEC-25) |
| 5 | Nivelar es pagar todas las hojas del tiempo sin trabajar: un año y medio son 52 + 26. No da derecho al Canastón de gestiones pasadas | Se cobra solo la gestión anterior: 52 si no compró ninguna, o lo que falte para **48** si compró alguna | **Hay diferencia de dinero.** Con 26 hojas compradas, el CEO cobra 26 y el sistema 22 (48 − 26), y no se cobran gestiones más antiguas. Se pregunta antes de cambiarlo, porque la contadora fijó el mínimo de 48 el 17-dic |

## Respuestas de la misma noche (21-dic)

| Pregunta | Respuesta | Efecto |
|---|---|---|
| ¿28 de octubre o de diciembre? | **28-dic-2026**. «28/10» era un error (CTO) | Ninguno: el calendario ya es ese |
| ¿Compró 26 hojas y paga 26 o 22? ¿Y con 40? | Tiene que **llegar a 48**, para el Canastón y para seguir trabajando (CEO) | Ninguno: paga 22 y 8, como está construido. Reemplaza el «52 + 26» del documento cuando el vehículo compró alguna hoja; con cero hojas siguen siendo 52 (contadora, 17-dic) |
| Si faltó más de una gestión, ¿se cobran todas? | **Sí, sin límite** (CEO) | Cambia: hoy solo se exige la anterior. [`../plan-nivelacion-frecuencias-2.md`](../plan-nivelacion-frecuencias-2.md) |
| ¿A qué precio? | Sin consultar. Se pregunta el 22-dic | Mientras tanto, el precio vigente el día del pago |

Anett envió además un recibo real de frecuencia: **un solo recibo por cuatro semanas** (cantidad 4, «Semana 49, 50, 51 y 52»), con el mismo formato RECIBO-COBRO del ahorro. El sistema emite uno por semana: se corrige en el mismo plan. La foto tiene datos personales y no se versiona. Confirma además que el 21-dic-2026 es la semana 52.

## Preguntas que quedan para la contadora (22-dic)

1. Al nivelar gestiones pasadas, ¿se cobra el precio de hoy o el de cada año?
2. Radiomóviles y volquetas, ¿reciben Canastón si completan sus semanas? Anett dice que sí; la contadora escribió el 17-dic que al radiomóvil no se le aplican ni el Canastón ni el bloqueo.
3. La volqueta, ¿paga una vez al año, como se respondió el 17-dic, o por semanas?
4. La hoja de ruta, ¿sigue en su formulario preimpreso, una por semana, o sale también en el RECIBO-COBRO?
5. La frecuencia, ¿se reparte entre fondos?
6. El efectivo del ahorro, ¿también va al banco cada mañana? ¿A la misma cuenta o a otra?
7. Los anticipos de hojas, ¿pasan a ingreso todos juntos el 1 de enero o semana por semana?

Mientras no haya respuesta: precio de hoy; sin Canastón para radiomóviles y volquetas; volqueta anual; hoja preimpresa; frecuencia completa a Administración; el ahorro no se deposita con lo demás; pase único el 1 de enero.
