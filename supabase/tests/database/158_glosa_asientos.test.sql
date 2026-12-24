begin;
select plan(17);

-- CTB-12: piezas de la glosa. Cada tipo de operación se prueba con sus datos en 100, 107, 113, 115, 120, 121 y 154.
select is(app.comprobante('HR', 1, '2027-01-04'), 'HR-2027-000001', 'serie, año y seis cifras');
select is(app.comprobante('HR', 1234567, '2027-01-04'), 'HR-2027-1234567', 'más de seis cifras no se cortan');
select is(app.semanas_texto('{2}'), 'semana 2', 'una');
select is(app.semanas_texto('{3,2}'), 'semanas 2 y 3', 'dos seguidas, en orden');
select is(app.semanas_texto('{1,2,3,4,5}'), 'semanas 1 a 5', 'un rango');
select is(app.semanas_texto('{8,1,2,3,4,5}'), 'semanas 1 a 5 y 8', 'un rango y una suelta');
select is(app.semanas_texto('{1,3,5}'), 'semanas 1, 3 y 5', 'sueltas');
select is(app.semanas_texto('{1,2,3,7,9,10,11}'), 'semanas 1 a 3, 7 y 9 a 11', 'dos rangos y una suelta');
select is(app.semanas_texto('{2,2}'), 'semana 2', 'repetida cuenta una');
select is(app.semanas_texto('{}'), null, 'ninguna');
select is(app.semanas_texto(null), null, 'nada');
select is(app.en_frase('Cuota sindical'), 'cuota sindical', 'minúscula dentro de la frase');
select is(app.en_frase('Ahorro'), 'ahorro', 'una sola palabra');
select is(app.en_frase('Pro-Canastón'), 'Pro-Canastón', 'un nombre propio queda');
select is(app.en_frase('FAS'), 'FAS', 'una sigla queda');
select ok(not has_function_privilege('authenticated', 'app.glosa_operacion(app.operacion)', 'execute'), 'la glosa no se arma desde afuera');
select ok(not has_function_privilege('anon', 'app.glosa_operacion(app.operacion)', 'execute'), 'ni sin sesión');

select * from finish();
rollback;
