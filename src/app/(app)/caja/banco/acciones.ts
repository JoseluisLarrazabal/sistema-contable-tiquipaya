"use server";

import { randomUUID } from "node:crypto";
import { crearAccion } from "@/lib/accion";
import { parsearMonto } from "@/lib/dinero";
import { fecha, Invalida, texto, uuid } from "@/lib/socios-entrada";

// La clave es nueva en cada envío: lo que evita registrar dos veces el mismo cargo del extracto es la base (misma cuenta, concepto, fecha, importe y referencia).
export const registrar = crearAccion("banco", "/caja", "CON")(async (f, rpc) => {
  const banco = texto(f, "banco", "Cuenta", 20), concepto = texto(f, "concepto", "Movimiento", 20);
  if (!banco) throw new Invalida("Elige la cuenta del banco.", "banco");
  if (!concepto) throw new Invalida("Elige qué hizo el banco.", "concepto");
  const importe = parsearMonto(String(f.get("importe") ?? ""));
  if (importe === null || importe <= 0) throw new Invalida("Escribe el importe en Bs, como 15, 15,50 o 1.234,00.", "importe");
  const r = (await rpc("registrar_movimiento_banco", {
    p_clave: randomUUID(),
    p_datos: {
      banco, concepto, importe: importe / 100, fecha: fecha(f, "fecha"),
      referencia: texto(f, "referencia", "Referencia", 200, true), detalle: texto(f, "detalle", "Detalle", 500), depositante: texto(f, "depositante", "Quién depositó", 200), fondo: texto(f, "fondo", "Fondo", 20),
    },
  }).catch((e) => {
    if (e instanceof Invalida && /^saldo insuficiente/i.test(e.message)) throw new Invalida("La cuenta no tenía ese saldo en esa fecha. Registra antes el depósito o el traspaso que falta.", "importe");
    const campo = e instanceof Invalida && Object.entries({ "Escribe quién hizo": "depositante", "Elige el fondo": "fondo", "Ese movimiento es anterior": "fecha" }).find(([t]) => e.message.startsWith(t))?.[1];
    if (campo) throw new Invalida((e as Invalida).message, campo);
    throw e;
  })) as { comprobante: string };
  return { ok: `Registrado con el comprobante ${r.comprobante}.` };
});

export const anotarBoleta = crearAccion("banco", "/caja", "CON", "ADM")(async (f, rpc) => {
  await rpc("anotar_boleta", { p_operacion: uuid(f, "operacion", "Recarga la página y vuelve a intentar."), p_boleta: texto(f, "boleta", "Número de boleta", 60, true) });
  return { ok: "Boleta anotada." };
});
