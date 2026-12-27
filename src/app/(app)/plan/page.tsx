import Link from "next/link";
import { Suspense } from "react";
import { escribe, LECTURA, ROLES, type Rol } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { formatearFecha } from "@/lib/buscar";
import { aCentavos, formatearBs } from "@/lib/dinero";
import { ahoraEmision, textoEmision } from "@/lib/libros";
import { avisosPlan, type PlanArbol } from "@/lib/plan-arbol";
import { cajas, conceptos, fondos, reglas, usuariosDeCaja } from "../configuracion/datos";
import { ArbolPlan } from "./arbol-plan";
import { Cabeza, Pendientes, permisoPlan, PlanActivo } from "./comun";
import { LlaveCambios } from "./llave";
import type { DatosUso } from "./uso";

export const metadata = { title: "Plan de cuentas" };

export default function Page() {
  return (
    <Suspense fallback={null}>
      <PlanActual />
    </Suspense>
  );
}

async function PlanActual() {
  const ctx = await exigirRol(...LECTURA);
  const cambia = escribe(ctx.rol);
  const [{ data, error }, permiso] = await Promise.all([(await crearCliente()).rpc("plan_arbol"), cambia ? permisoPlan() : null]);
  if (error) throw new Error(error.message);
  const d = data as PlanArbol;
  const usos = cambia && d.plan ? await datosUso(ctx.rol === "CON", !!d.proximo, d.hoy) : undefined;
  const cuerpo = (
    <>
      {cambia && <Pendientes />}
      {!d.plan && cambia && <p><Link href="/plan/nuevo" className="btn btn-primary">Agregar un plan</Link></p>}
      {d.plan && cambia && d.proximo && <p className="hint rep-ui">Otro plan rige desde el {formatearFecha(d.proximo)}: las cuentas que agregues aquí no pasan solas a ese plan.</p>}
      {d.plan && <ArbolPlan key={d.plan.id} plan={d.plan} cuentas={d.cuentas} avisos={avisosPlan(d)} hoy={d.hoy} cambia={cambia} usos={usos} org={ctx.orgNombre} emision={textoEmision(ahoraEmision(), ctx.nombre)} />}
    </>
  );
  return (
    <section className="view rep" aria-labelledby="titulo">
      <Cabeza vista="/plan" cambia={cambia} />
      <PlanActivo plan={d.plan ?? undefined} cuentas={d.cuentas.length} />
      {permiso ? <LlaveCambios permiso={permiso}>{cuerpo}</LlaveCambios> : cuerpo}
    </section>
  );
}

// Lo que el alta pregunta al poner una cuenta en uso: quién puede usar una caja, los fondos y los repartos que ya hay.
async function datosUso(con: boolean, otroPlan: boolean, hoy: string): Promise<DatosUso> {
  const [usuarios, hayCajas, losFondos, vigentes, losConceptos] = await Promise.all([usuariosDeCaja(), cajas(), fondos(), reglas(), conceptos()]);
  const repartos = new Map<string, string>(); // el mismo reparto en dos conceptos se ofrece una vez
  for (const l of vigentes) {
    const c = l.sentido === "entrada" && l.fondos && losConceptos.find((x) => x.codigo === l.concepto && x.activo);
    if (!c) continue;
    const valor = `r:${JSON.stringify(l.fondos!.map((x) => ({ fondo: x.fondo, importe: Number(x.importe) })))}`;
    if (!repartos.has(valor)) repartos.set(valor, `«${c.nombre}»: ${l.fondos!.map((x) => `${x.fondo} ${formatearBs(aCentavos(Number(x.importe)))}`).join(" + ")}`);
  }
  return {
    con, otroPlan,
    usuarios: usuarios.map((u) => ({ id: u.id, nombre: `${u.nombre || u.email}${u.rol ? ` (${ROLES[u.rol as Rol]})` : ""}` })),
    cajas: hayCajas.map((c) => ({ tipo: c.tipo, moneda: c.moneda })),
    fondos: losFondos.filter((x) => x.vigente_desde <= hoy && x.vigente_hasta === null).map((x) => ({ codigo: x.codigo, nombre: x.nombre })),
    repartos: [...repartos].map(([valor, etiqueta]) => ({ valor, etiqueta })),
  };
}
