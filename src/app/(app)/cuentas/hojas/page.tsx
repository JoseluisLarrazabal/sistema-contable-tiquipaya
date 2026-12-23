import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { Icono } from "@/components/icono";
import { formatearFecha } from "@/lib/buscar";
import { LECTURA } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { Lista, type Propuestas } from "./lista";

export const metadata = { title: "Deudas de hojas" };

export default function Page({ searchParams }: PageProps<"/cuentas/hojas">) {
  return (
    <Suspense fallback={null}>
      <Deudas searchParams={searchParams} />
    </Suspense>
  );
}

async function Deudas({ searchParams }: { searchParams: PageProps<"/cuentas/hojas">["searchParams"] }) {
  const ctx = await exigirRol(...LECTURA);
  const pedida = (await searchParams).gestion;
  const gestion = typeof pedida === "string" && /^\d{4}$/.test(pedida) ? Number(pedida) : null;
  const supabase = await crearCliente();
  const r = await supabase.rpc("deudas_hojas_propuestas", { p_gestion: gestion });
  // P0001: la gestión pedida no sirve (todavía no termina, fuera de rango): se dice en la página.
  if (r.error && r.error.code !== "P0001") {
    if (r.error.code === "42501") redirect("/sin-acceso");
    if (r.error.code?.startsWith("PGRST30")) redirect("/entrar");
    throw new Error(r.error.message);
  }
  const d = r.data as Propuestas | null;
  // Volver a registrar una deuda anulada va con otras fechas: se envía aparte.
  const primeras = d?.filas.filter((f) => !f.corrige) ?? [];
  const correcciones = d?.filas.filter((f) => f.corrige) ?? [];
  // Si la anulación fue el año pasado, se propone el 31-dic de ese año: con la fecha de hoy el ingreso caería en el año nuevo.
  const hasta = correcciones.find((f) => f.hasta)?.hasta ?? d?.fecha_sugerida;
  const ultima = correcciones.reduce((m, f) => (f.desde && f.desde > m ? f.desde : m), "");
  const finAnio = `${ultima.slice(0, 4)}-12-31`;

  return (
    <section className="view soc" aria-labelledby="hj-t">
      <p className="migas"><Link href="/cuentas">Cuentas</Link></p>
      <h1 id="hj-t" className="h1-soc">Deudas de hojas</h1>
      <p className="hint">Al terminar una gestión, lo que cada vehículo quedó debiendo de hojas o frecuencias se registra como deuda por cobrar. No entra dinero en caja.</p>
      {!d ? (
        <p className="err" role="alert"><Icono nombre="circle-alert" />{r.error?.message}. <Link href="/cuentas/hojas">Ver la última gestión terminada</Link></p>
      ) : d.gestion === null ? (
        <div className="caja"><p>Todavía no terminó ninguna gestión.</p></div>
      ) : (
        <>
          <form method="get" className="lib-form" aria-label="Elegir la gestión" key={d.gestion}>
            <div className="field"><label htmlFor="hj-gestion">Gestión</label>
              <select id="hj-gestion" name="gestion" className="input num" defaultValue={d.gestion}>
                {[...new Set([d.gestion, ...d.gestiones])].map((g) => <option key={g} value={g}>{g}</option>)}
              </select>
            </div>
            <button type="submit" className="btn">Ver</button>
          </form>
          <p className="hint">La gestión {d.gestion} terminó el {formatearFecha(d.fin!)}.</p>
          {d.motivo && primeras.length > 0 && <div className="warns"><div className="warn" role="status"><Icono nombre="triangle-alert" /><span>No se puede registrar: {d.motivo}.</span></div></div>}
          {d.filas.length === 0 ? (
            <div className="caja"><p>Ningún vehículo quedó debiendo de la gestión {d.gestion}.</p></div>
          ) : (
            <>
              {primeras.length > 0 && <Lista key={d.gestion} datos={{ ...d, filas: primeras }} registra={ctx.rol === "CON" && !d.motivo} />}
              {correcciones.length > 0 && (
                <>
                  <h2 className="sec">Correcciones de deudas anuladas</h2>
                  <p className="hint">Ya se registraron y se anularon. La nueva se fecha desde el día de la anulación hasta hoy, para no contar dos veces el ingreso del año anterior.</p>
                  <Lista key={`c${d.gestion}`} datos={{ ...d, filas: correcciones, hasta, fecha_sugerida: ultima && hasta && finAnio < hasta ? finAnio : hasta }} registra={ctx.rol === "CON"} />
                </>
              )}
            </>
          )}
        </>
      )}
    </section>
  );
}
