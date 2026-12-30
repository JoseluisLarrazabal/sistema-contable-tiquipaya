import type { SupabaseClient } from "@supabase/supabase-js";
import type { Tipo } from "@/lib/obligaciones-entrada";
import { propiaPrimero } from "@/lib/caja-propia";
import { crearCliente } from "@/lib/supabase/server";
import { hoyIso } from "@/lib/fechas";
import type { Tasa } from "../ahorros/datos";
import { cajas, cuentasDeuda, cuentasImputables, noEsDinero, fondos, tasaDeHoy, type Caja, type CuentaDeuda, type CuentaImputable, type Fondo } from "../configuracion/datos";

export type Moneda = "BOB" | "USD";
export type Estado = "pendiente" | "parcial" | "vencida" | "pagada" | "anulada";

export type FilaDeuda = {
  id: string; codigo: string; tipo: Tipo; persona_id: string; persona: string; vehiculo: string | null; cuenta: string; moneda: Moneda;
  importe: number; fecha: string; descripcion: string; saldo: number; saldo_bs: number; aplicado: number; estado: Estado; vence: string | null;
  cuotas: number; cuotas_pagadas: number;
};
export type Total = { tipo: Tipo; moneda: Moneda; cantidad: number; importe: number; saldo: number; saldo_bs: number };
export type Lista = { filas: FilaDeuda[]; totales: Total[] };

export type CuotaFicha = { n: number; vencimiento: string | null; importe: number; aplicado: number; pendiente: number; vencida: boolean };
export type Movimiento = {
  id: string; clase: "origen" | "aplicacion"; importe: number; fecha: string; created_at: string; operacion_id: string | null; serie: string | null; numero: number | null;
  asiento_id: string | null; asiento_numero: number | null; anulado: boolean; creado_por: string | null;
};
export type Ficha = Omit<FilaDeuda, "vehiculo" | "cuotas" | "cuotas_pagadas"> & {
  vehiculo_id: string | null; vehiculo: string | null; tasa_pactada: number | null; se_rinde: boolean; respaldo: string | null; cuotas: CuotaFicha[]; movimientos: Movimiento[];
};

// Lo que hace falta para registrar: cajas de ingresos, bancos generales (solo para pagar), cuentas marcadas, contrapartidas posibles, fondos vigentes y la tasa de hoy.
export type Catalogos = { hoy: string; cajas: Caja[]; bancos: Caja[]; deuda: CuentaDeuda[]; contrapartidas: CuentaImputable[]; fondos: Fondo[]; tasa: Tasa };
export type LecturaFicha = { ficha: Ficha; catalogos: Catalogos };

export async function leerCatalogos(): Promise<Catalogos> {
  const hoy = hoyIso();
  const [listaCajas, deuda, cuentas, listaFondos, tasa] = await Promise.all([cajas(), cuentasDeuda(), cuentasImputables(), fondos(), tasaDeHoy()]);
  return {
    hoy,
    cajas: await propiaPrimero(await crearCliente(), listaCajas.filter((c) => c.tipo === "ingresos")),
    bancos: listaCajas.filter((c) => c.tipo === "banco" && c.uso === "general"),
    deuda,
    // Lo mismo que admite app.obl_contrapartida (la base lo vuelve a comprobar): en Bs, sin persona y que no sea cuenta de deudas ni de cajas y bancos.
    contrapartidas: cuentas.filter((c) => c.moneda === "BOB" && !c.requiere_auxiliar && noEsDinero(c) && !deuda.some((d) => d.cuenta_codigo === c.codigo)),
    fondos: listaFondos.filter((f) => f.vigente_desde <= hoy && (!f.vigente_hasta || f.vigente_hasta >= hoy)),
    tasa,
  };
}

// null = la deuda no existe (o no es de esta organización).
export async function leerFicha(supabase: SupabaseClient, id: string): Promise<LecturaFicha | null> {
  const r = await supabase.rpc("ficha_obligacion", { p_id: id });
  if (r.error) {
    if (r.error.code === "P0002") return null;
    throw r.error;
  }
  const ficha = r.data as Ficha;
  return { ficha, catalogos: await leerCatalogos() };
}
