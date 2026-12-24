-- ROL-04: los tres roles nuevos (CEO, 21-dic). Va sola: Postgres no deja usar un valor de enum en la misma transacción que lo crea.
alter type app.rol add value 'SEC'; -- secretaria de ahorro
alter type app.rol add value 'VEN'; -- delegado
alter type app.rol add value 'FIS'; -- fiscalizador
