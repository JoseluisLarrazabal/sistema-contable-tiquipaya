import Link from "next/link";
import { Icono } from "@/components/icono";
import { AvisoPagina } from "@/components/aviso-pagina";
import { FormAccion } from "@/components/form-accion";
import { formatearFecha } from "@/lib/buscar";
import { crearCliente } from "@/lib/supabase/server";
import { cambioPlan, cobrosSinAsiento, cuentasDelPlan } from "../configuracion/datos";
import { contabilizarPendientes } from "./acciones";
import { SoloAbierto, type Permiso } from "./llave";
import { PasarSaldos } from "./pasar-saldos";

// Título y las dos vistas. «Agregar un plan» es solo para quien cambia datos: a los demás no se les muestran pestañas.
export function Cabeza({ vista, cambia }: { vista: "/plan" | "/plan/nuevo"; cambia: boolean }) {
  return (
    <div className="rep-ui">
      <h1 id="titulo" className="h1-soc">Plan de cuentas</h1>
      {cambia && (
        <nav aria-label="Vistas del plan de cuentas" className="rep-tabs">
          {([["/plan", "Plan actual"], ["/plan/nuevo", "Agregar un plan"]] as const).map(([ruta, texto]) => (
            <Link key={ruta} href={ruta} aria-current={ruta === vista ? "page" : undefined}>{texto}</Link>
          ))}
        </nav>
      )}
      <AvisoPagina />
    </div>
  );
}

export function PlanActivo({ plan, cuentas }: { plan?: { nombre: string; codigo: string; vigente_desde: string | null }; cuentas: number }) {
  return (
    <p role="status" className="cfg-resumen rep-ui">
      {plan ? <>Plan activo: <b>{plan.nombre}</b> ({plan.codigo}), desde el {formatearFecha(plan.vigente_desde!)}, con {cuentas} cuentas.</>
        : "Ningún plan está activo todavía: los cobros se registran, pero su asiento contable queda pendiente hasta que haya uno vigente."}
    </p>
  );
}

// Si la base pide la contraseña para cambiar el plan, y si quien mira ya la dio (solo CON y ADM).
export async function permisoPlan(): Promise<Permiso> {
  const { data, error } = await (await crearCliente()).rpc("permiso_plan");
  if (error) throw new Error(error.message);
  return data as Permiso;
}

// Lo que queda por resolver tras activar un plan: sale en las dos vistas, solo cuando hay algo. Solo para quien cambia datos.
export async function Pendientes() {
  const [sinAsiento, cambio] = await Promise.all([cobrosSinAsiento(), cambioPlan()]);
  const pasar = !!cambio && (cambio.con_saldo > 0 || cambio.cambian.length > 0);
  return (
    <div className="rep-ui">
      {sinAsiento.total > 0 && (
        <>
          <h2 className="sec">Cobros sin asiento</h2>
          <div className="caja">
            <p className="cfg-aviso-linea"><Icono nombre="circle-alert" /><span>
              Hay <b>{sinAsiento.total}</b> cobros u operaciones registrados cuyo asiento contable está pendiente. Mientras sigan así, el periodo no se puede cerrar.
            </span></p>
            <ul className="cfg-detalle">{sinAsiento.motivos.map((m) => <li key={m.motivo ?? "-"}>{m.n} · {m.motivo ?? "Todavía no se intentó contabilizar."}</li>)}</ul>
            <FormAccion accion={contabilizarPendientes} boton="Contabilizar pendientes" aviso />
          </div>
        </>
      )}
      {pasar && (
        <SoloAbierto sino={<p className="warn"><Icono nombre="circle-alert" /><span>Hay saldos por pasar al plan {cambio.codigo}: abre «Cambiar el plan» para hacerlo.</span></p>}>
          <PasarSaldos c={cambio} cuentas={await cuentasDelPlan(cambio.plan)} />
        </SoloAbierto>
      )}
    </div>
  );
}
