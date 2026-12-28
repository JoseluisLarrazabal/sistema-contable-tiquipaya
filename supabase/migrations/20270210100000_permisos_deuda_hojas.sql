-- «Deudas de hojas» y «Autorizar a seguir comprando» no abrían en producción: 20270121100000 quitó el permiso a public y anon, y no lo dio a
-- authenticated. La base local lo daba sola; la real, no. Cada función sigue comprobando el rol de quien la llama.
grant execute on function public.deudas_hojas_propuestas(int), public.reconocer_deuda_hojas(text, uuid, int, date, numeric),
  public.autorizar_compra_hojas(uuid, text), public.retirar_autorizacion_hojas(uuid, text) to authenticated;
