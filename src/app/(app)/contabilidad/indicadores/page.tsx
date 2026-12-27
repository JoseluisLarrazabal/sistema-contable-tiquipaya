import { Suspense } from "react";
import { FechaTexto } from "@/components/fecha-texto";
import Link from "next/link";
import { redirect } from "next/navigation";
import { ESCRIBE } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { hoyIso } from "@/lib/fechas";
import { formatearFecha } from "@/lib/buscar";
import { dinero, sumarDias, validarPeriodo } from "@/lib/reportes";
import { Icono } from "@/components/icono";
import { AvisoPagina } from "@/components/aviso-pagina";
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
  const ctx = await exigirRol(...ESCRIBE);
  const hoy = hoyIso();
  const { corte: q } = await searchParams;
  const pedido = typeof q === "string" && q !== "" ? q : undefined;
  const p = validarPeriodo(pedido, pedido, hoy, 1);

  let d: Estados | null = null;
  let error: string | null = p.ok ? null : p.mensaje;
  if (p.ok) {
    const supabase = await crearCliente();
    const r = await supabase.rpc("estados_financieros", { p_corte: p.hasta });
    if (r.error) {
      if (r.error.code === "42501") redirect("/sin-acceso");
      if (r.error.code?.startsWith("PGRST30")) redirect("/entrar");
      error = "No se pudieron calcular los indicadores. Intenta de nuevo.";
    } else d = r.data as Estados;
  }

  const corte = p.ok ? p.hasta : pedido ?? "";
  const finMes = sumarDias(`${hoy.slice(0, 8)}01`, -1);
  const dic = `${Number(hoy.slice(0, 4)) - 1}-12-31`;
  const atajos = [{ etiqueta: "Hoy", href: RUTA }, ...(finMes === dic ? [] : [{ etiqueta: "Fin del mes pasado", href: `${RUTA}?corte=${finMes}` }]), { etiqueta: "31 de diciembre pasado", href: `${RUTA}?corte=${dic}` }];

  const activo = d?.activo.total ?? 0;
  const pasivo = d?.pasivo.total ?? 0;
  const patrimonio = d?.patrimonio.total ?? 0;
  const ingresos = d?.ingresos.total ?? 0;
  const gastos = (d?.costos.total ?? 0) + (d?.gastos.total ?? 0);
  const resultado = d?.excedente ?? 0;
  const pct = (n: number, den: number) => (den === 0 ? "—" : `${((n / den) * 100).toFixed(2)} %`);
  const ratio = (n: number, den: number) => (den === 0 ? "—" : (n / den).toFixed(2));

  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href="/contabilidad">← Contabilidad</Link></p>
      <h1 id="titulo" className="h1-soc">Indicadores financieros</h1>
      <p className="hint">Ratios globales calculados a partir del Balance General y el Estado de Resultados. Los indicadores que requieren clasificación de cuentas (liquidez corriente, cobertura de ahorros, cumplimiento de hojas) se definen con la contadora.</p>
      <form method="get" className="lib-form" aria-label="Fecha de corte" key={corte}>
        <div className="field"><label htmlFor="ind-corte">Fecha de corte</label><FechaTexto id="ind-corte" name="corte"   autoComplete="off" className="input" defaultValue={corte} max={hoy} required/></div>
        <button type="submit" className="btn btn-primary">Ver</button>
        <div className="rep-atajos">{atajos.map((a) => <Link key={a.etiqueta} className="btn" href={a.href}>{a.etiqueta}</Link>)}</div>
      </form>
      <AvisoPagina />
      {error && <p className="err" role="alert"><Icono nombre="circle-alert" />{error}</p>}
      {d && !d.vacio && (
        <div className="recent">
          <table className="tbl">
            <thead><tr><th scope="col">Indicador</th><th scope="col" className="num">Valor</th><th scope="col">Fórmula</th></tr></thead>
            <tbody>
              <tr><td>Activo total</td><td className="num">{dinero(activo)}</td><td>Balance General</td></tr>
              <tr><td>Pasivo total</td><td className="num">{dinero(pasivo)}</td><td>Balance General</td></tr>
              <tr><td>Patrimonio</td><td className="num">{dinero(patrimonio)}</td><td>Balance General</td></tr>
              <tr><td>Ingresos</td><td className="num">{dinero(ingresos)}</td><td>Estado de Resultados</td></tr>
              <tr><td>Gastos (costos + gastos)</td><td className="num">{dinero(gastos)}</td><td>Estado de Resultados</td></tr>
              <tr><td>Resultado (excedente)</td><td className="num">{dinero(resultado)}</td><td>Ingresos − Gastos</td></tr>
              <tr><td>Endeudamiento (pasivo / activo)</td><td className="num">{ratio(pasivo, activo)}</td><td>Pasivo ÷ Activo</td></tr>
              <tr><td>Patrimonio / activo</td><td className="num">{pct(patrimonio, activo)}</td><td>Patrimonio ÷ Activo</td></tr>
              <tr><td>Margen (resultado / ingresos)</td><td className="num">{pct(resultado, ingresos)}</td><td>Resultado ÷ Ingresos</td></tr>
            </tbody>
          </table>
          <p className="hint">Pendientes de definir con la contadora: liquidez corriente, cobertura de ahorros, cumplimiento de hojas (denominador y corte).</p>
        </div>
      )}
      {d?.vacio && <p className="rep-vacio">No hay asientos contables hasta el {formatearFecha(d.corte)}.</p>}
    </section>
  );
}
