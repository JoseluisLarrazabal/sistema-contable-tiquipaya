-- El texto del emblema bajo el nombre del sindicato en la boleta de pago y el finiquito (CTO, 31-dic). Solo si nadie lo escribió antes.
do $$
begin
  perform app.fijar_contexto_auditoria('Encabezado de la boleta: el texto del emblema, confirmado por el CTO el 31-dic-2026');
  update app.org set boleta_encabezado = E'FUNDADO EL 26 DE ENERO DE 1988\nPERSONERÍA JURÍDICA Nº 9/88'
  where id = 'fa43debd-70eb-4f39-8340-0942c2e6241b' and boleta_encabezado is null;
end $$;
