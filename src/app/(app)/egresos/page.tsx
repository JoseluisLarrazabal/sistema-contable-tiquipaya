import { Suspense } from "react";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { Icono } from "@/components/icono";
import { Egresos, type Caja, type Concepto, type Fondo, type Fila } from "./egresos";

export const metadata = { title: "Egresos" };

type CajaDiaria = { codigo: string; nombre: string; tipo: string; moneda: string; saldo_final: number | string };
type ConceptoV = { codigo: string; nombre: string; fondo: string | null; roles_habilitados: string[]; serie: string };
type FondoV = { codigo: string; nombre: string; vigente_desde: string; vigente_hasta: string | null };

// Suspense propio: leer la sesión es E/S sin caché (igual que /cobrar y /caja).
export default function Page() {
  return (
    <Suspense fallback={null}>
      <Pantalla />
    </Suspense>
  );
}

async function Pantalla() {
  const ctx = await exigirRol("CON", "ADM");
  const supabase = await crearCliente();
  // Solo para filtrar vigencias y «los de hoy»; el día contable lo fija la base (app.hoy) al registrar.
  const hoy = new Date().toLocaleDateString("en-CA", { timeZone: "America/La_Paz" });
  const [cajas, conceptos, fondos, lista] = await Promise.all([
    supabase.rpc("caja_diaria"),
    supabase.from("v_conceptos").select("codigo, nombre, fondo, roles_habilitados, serie").eq("naturaleza", "egreso").eq("activo", true).order("nombre"),
    supabase.from("v_centros_costo").select("codigo, nombre, vigente_desde, vigente_hasta").order("codigo"),
    supabase.from("v_egresos").select("operacion_id, serie, numero, beneficiario, concepto, total, anulado, created_at").eq("dia", hoy).order("created_at", { ascending: false }).limit(50),
  ]);
  const falla = [cajas.error, conceptos.error, fondos.error, lista.error].find(Boolean);
  if (falla) {
    console.error(`egresos: ${falla.code ?? ""} ${falla.message}`);
    return (
      <section className="view" aria-labelledby="titulo">
        <h1 id="titulo" className="h1-eg">Egresos</h1>
        <p className="err" role="alert"><Icono nombre="circle-alert" />No se pudo cargar la pantalla de egresos. Recarga la página; si se repite, avisa a soporte.</p>
      </section>
    );
  }
  // Los egresos salen de cajas de ingresos en bolivianos; la de ahorro tiene su propio registro y la de dólares no se ofrece en el MVP.
  const cajasOk: Caja[] = (cajas.data as CajaDiaria[]).filter((c) => c.tipo === "ingresos" && c.moneda === "BOB").map((c) => ({ codigo: c.codigo, nombre: c.nombre, saldo: Number(c.saldo_final) }));
  const conceptosOk: Concepto[] = (conceptos.data as ConceptoV[]).filter((c) => c.serie === "EG" && c.roles_habilitados.includes(ctx.rol)).map((c) => ({ codigo: c.codigo, nombre: c.nombre, fondo: c.fondo }));
  const fondosOk: Fondo[] = (fondos.data as FondoV[]).filter((f) => f.vigente_desde <= hoy && (f.vigente_hasta === null || f.vigente_hasta >= hoy)).map((f) => ({ codigo: f.codigo, nombre: f.nombre }));
  return (
    <section className="view" aria-labelledby="titulo">
      <h1 id="titulo" className="h1-eg">Egresos</h1>
      <Egresos cajas={cajasOk} conceptos={conceptosOk} fondos={fondosOk} lista={(lista.data ?? []) as Fila[]} />
    </section>
  );
}
