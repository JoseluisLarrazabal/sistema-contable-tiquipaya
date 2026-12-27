import Link from "next/link";
import { Suspense } from "react";
import { escribe, LECTURA } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { formatearFecha } from "@/lib/buscar";
import { ahoraEmision, textoEmision } from "@/lib/libros";
import { avisosPlan, type PlanArbol } from "@/lib/plan-arbol";
import { ArbolPlan } from "./arbol-plan";
import { Cabeza, Pendientes, PlanActivo } from "./comun";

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
  const { data, error } = await (await crearCliente()).rpc("plan_arbol");
  if (error) throw new Error(error.message);
  const d = data as PlanArbol;
  return (
    <section className="view rep" aria-labelledby="titulo">
      <Cabeza vista="/plan" cambia={cambia} />
      <PlanActivo plan={d.plan ?? undefined} cuentas={d.cuentas.length} />
      {cambia && <Pendientes />}
      {!d.plan && cambia && <p><Link href="/plan/nuevo" className="btn btn-primary">Agregar un plan</Link></p>}
      {d.plan && cambia && d.proximo && <p className="hint rep-ui">Otro plan rige desde el {formatearFecha(d.proximo)}: las cuentas que agregues aquí no pasan solas a ese plan.</p>}
      {d.plan && <ArbolPlan key={d.plan.id} plan={d.plan} cuentas={d.cuentas} avisos={avisosPlan(d)} hoy={d.hoy} cambia={cambia} org={ctx.orgNombre} emision={textoEmision(ahoraEmision(), ctx.nombre)} />}
    </section>
  );
}
