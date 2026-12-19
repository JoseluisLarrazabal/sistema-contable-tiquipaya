import { Suspense } from "react";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { Icono } from "@/components/icono";
import { Egresos, type Concepto, type Fondo } from "./egresos";
import { hoyContable, leerSaldosYLista } from "./datos";

export const metadata = { title: "Egresos" };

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
  const hoy = hoyContable();
  const [saldos, conceptos, fondos] = await Promise.all([
    leerSaldosYLista(supabase),
    supabase.from("v_conceptos").select("codigo, nombre, fondo, roles_habilitados, serie").eq("naturaleza", "egreso").eq("activo", true).order("nombre"),
    supabase.from("v_centros_costo").select("codigo, nombre, vigente_desde, vigente_hasta").order("codigo"),
  ]);
  const falla = !saldos.ok ? { code: saldos.codigo, message: saldos.mensaje } : (conceptos.error ?? fondos.error);
  if (falla || !saldos.ok) {
    console.error(`egresos: ${falla?.code ?? ""} ${falla?.message ?? ""}`);
    return (
      <section className="view" aria-labelledby="titulo">
        <h1 id="titulo" className="h1-eg">Egresos</h1>
        <p className="err" role="alert"><Icono nombre="circle-alert" />No se pudo cargar la pantalla de egresos. Recarga la página; si se repite, avisa a soporte.</p>
      </section>
    );
  }
  const conceptosOk: Concepto[] = (conceptos.data as ConceptoV[]).filter((c) => c.serie === "EG" && c.roles_habilitados.includes(ctx.rol)).map((c) => ({ codigo: c.codigo, nombre: c.nombre, fondo: c.fondo }));
  const fondosOk: Fondo[] = (fondos.data as FondoV[]).filter((f) => f.vigente_desde <= hoy && (f.vigente_hasta === null || f.vigente_hasta >= hoy)).map((f) => ({ codigo: f.codigo, nombre: f.nombre }));
  return (
    <section className="view" aria-labelledby="titulo">
      <h1 id="titulo" className="h1-eg">Egresos</h1>
      <Egresos cajas={saldos.cajas} conceptos={conceptosOk} fondos={fondosOk} lista={saldos.lista} />
    </section>
  );
}
