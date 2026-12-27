import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { ESCRIBE } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { hoyIso } from "@/lib/fechas";
import { formatearFecha } from "@/lib/buscar";
import { dinero, sumarDias, validarPeriodo } from "@/lib/reportes";
import { Icono } from "@/components/icono";
import { FechaTexto } from "@/components/fecha-texto";
import type { Estados } from "@/lib/eeff";

export const metadata = { title: "Indicadores financieros" };

const RUTA = "/contabilidad/indicadores";

export default function Page({ searchParams }: PageProps<"/contabilidad/indicadores">) {
  return (
    <Suspense fallback={null}>
      <Pantalla searchParams={searchParams} />
    </Suspense>
  );
}

async function Pantalla({ searchParams }: { searchParams: PageProps<"/contabilidad/indicadores">["searchParams"] }) {
  await exigirRol(...ESCRIBE); // los mismos que ven los estados financieros
  const hoy = hoyIso();
  const { corte: q } = await searchParams;
  const pedido = typeof q === "string" && q !== "" ? q : undefined;
  const p = validarPeriodo(pedido, pedido, hoy, 1);

  let d: Estados | null = null;
  let error: string | null = p.ok ? null : p.mensaje;
  if (p.ok) {
    const supabase = await crearCliente();
    const r = await supabase.rpc("estados_financieros", { p_corte: p.hasta }); // la misma función que los estados y el Resumen
    if (r.error) {
      if (r.error.code === "42501") redirect("/sin-acceso");
      if (r.error.code?.startsWith("PGRST30")) redirect("/entrar");
      console.error(`indicadores: ${r.error.code ?? ""} ${r.error.message}`);
      error = "No se pudieron calcular los indicadores. Intenta de nuevo.";
    } else d = r.data as Estados;
  }

  const corte = p.ok ? p.hasta : pedido ?? "";
  const finMes = sumarDias(`${hoy.slice(0, 8)}01`, -1);
  const dic = `${Number(hoy.slice(0, 4)) - 1}-12-31`;
  const atajos = [{ etiqueta: "Hoy", href: RUTA }, ...(finMes === dic ? [] : [{ etiqueta: "Fin del mes pasado", href: `${RUTA}?corte=${finMes}` }]), { etiqueta: "31 de diciembre pasado", href: `${RUTA}?corte=${dic}` }];

  const pct = (n: number, den: number) => (den === 0 ? "—" : `${((n / den) * 100).toFixed(2).replace(".", ",")} %`);
  const filas: [string, string, string][] = d ? [
    ["Activo total", dinero(d.activo.total), "Balance General"],
    ["Pasivo total", dinero(d.pasivo.total), "Balance General"],
    ["Patrimonio", dinero(d.patrimonio.total), "Balance General"],
    ["Ingresos", dinero(d.ingresos.total), "Estado de Resultados"],
    ["Gastos (costos + gastos)", dinero(d.costos.total + d.gastos.total), "Estado de Resultados"],
    ["Resultado (excedente)", dinero(d.excedente), "Ingresos − Gastos"],
    ["Endeudamiento", pct(d.pasivo.total, d.activo.total), "Pasivo ÷ Activo"],
    ["Patrimonio sobre activo", pct(d.patrimonio.total, d.activo.total), "Patrimonio ÷ Activo"],
    ["Margen", pct(d.excedente, d.ingresos.total), "Resultado ÷ Ingresos"],
  ] : [];

  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href="/contabilidad">← Contabilidad</Link></p>
      <h1 id="titulo" className="h1-soc">Indicadores financieros</h1>
      <p className="hint">Salen del Balance General y del Estado de Resultados. Los que piden clasificar cuentas (liquidez corriente, cobertura de ahorros, cumplimiento de hojas) se definen con la contadora.</p>
      <form method="get" className="fecha-form rep-form" aria-label="Fecha de corte" key={corte}>
        <label htmlFor="ind-corte">Fecha de corte</label>
        <FechaTexto id="ind-corte" name="corte" className="input" defaultValue={corte} max={hoy} required />
        <button type="submit" className="btn btn-primary">Ver</button>
        <span className="rep-atajos">{atajos.map((a) => <Link key={a.etiqueta} className="btn" href={a.href}>{a.etiqueta}</Link>)}</span>
      </form>
      {error && <p className="err" role="alert"><Icono nombre="circle-alert" />{error}</p>}
      {d && !d.vacio && (
        <div className="recent" role="region" aria-label="Indicadores" tabIndex={0}>
          <table className="tbl">
            <thead><tr><th scope="col">Indicador</th><th scope="col" className="num">Valor</th><th scope="col">De dónde sale</th></tr></thead>
            <tbody>
              {filas.map(([nombre, valor, origen]) => <tr key={nombre}><td>{nombre}</td><td className="num">{valor}</td><td>{origen}</td></tr>)}
            </tbody>
          </table>
        </div>
      )}
      {d?.vacio && <p className="rep-vacio">No hay asientos contables hasta el {formatearFecha(d.corte)}.</p>}
    </section>
  );
}
