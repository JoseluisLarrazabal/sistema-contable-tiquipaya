import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { ESCRIBE } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { hoyIso } from "@/lib/fechas";
import { formatearFecha } from "@/lib/buscar";
import { mensajeDeError } from "@/lib/errores";
import { rutaLibro } from "@/lib/libros";
import { dinero, sumarDias, validarPeriodo } from "@/lib/reportes";
import { Icono } from "@/components/icono";
import { AvisoPagina } from "@/components/aviso-pagina";
import { leerConciliacion } from "../conciliacion/datos";
import { DetalleFlujo, DetallePatrimonio, HojaFlujo, HojaPatrimonio, type Flujo, type Patrimonio } from "./complementarios";
import { Notas, type Nota } from "./notas";

export const metadata = { title: "Estados financieros" };

// Lo que devuelve public.estados_financieros. La base decide el contenido: a CON no le llegan rubros ni cuentas (ni grupos fuera de activo y pasivo).
type Cuenta = { codigo: string; nombre: string; plan: string; total: number; contrario: boolean };
type Grupo = { nombre?: string; total: number; rubros?: { nombre: string; total: number; cuentas: Cuenta[] }[] };
type Seccion = { total: number; grupos?: Grupo[] };
type Datos = {
  corte: string; desde: string; vacio: boolean; inicio_libro: string | null; cerrada: boolean;
  activo: Seccion; pasivo: Seccion; patrimonio: Seccion & { registrado: number; resultado_gestion: number; resultado_anterior: number };
  ingresos: Seccion; costos: Seccion; gastos: Seccion;
  excedente: number; pasivo_patrimonio: number; cuadra: boolean;
  avisos: {
    sin_rubro: number; contrarios: number; rubros_en_dos_grupos: number; rubros_repetidos?: string[];
    mezclan: number; cambio_plan: boolean; reversiones_anteriores: number; pendientes: { cantidad: number; atascadas: number };
  };
};

const RUTA = "/contabilidad/estados";
const MARCA = "PRELIMINAR, CONSULTA INTERNA";

export default function Page({ searchParams }: PageProps<"/contabilidad/estados">) {
  return (
    <Suspense fallback={null}>
      <Estados searchParams={searchParams} />
    </Suspense>
  );
}

function FilasGrupos({ grupos }: { grupos: Grupo[] }) {
  return grupos.map((g) => <tr key={g.nombre ?? ""}><th scope="row">{g.nombre ?? "Sin grupo"}</th><td className="num">{dinero(g.total)}</td></tr>);
}

function Bloque({ titulo, s }: { titulo: string; s: Seccion }) {
  return (
    <tbody>
      {s.grupos && <tr className="rep-grupo"><th scope="colgroup" colSpan={2}>{titulo}</th></tr>}
      {s.grupos && <FilasGrupos grupos={s.grupos} />}
      <tr className="rep-sub"><th scope="row">Total {titulo.toLowerCase()}</th><td className="num">{dinero(s.total)}</td></tr>
    </tbody>
  );
}

// Solo llega con rubros para Administración.
function Detalle({ titulo, s }: { titulo: string; s: Seccion }) {
  const grupos = s.grupos?.filter((g) => g.rubros) ?? [];
  if (grupos.length === 0) return null;
  // El mismo código puede ser otra cuenta en otra versión del plan: se dice el plan solo cuando hay dos.
  const varios = new Set(grupos.flatMap((g) => g.rubros!.flatMap((r) => r.cuentas.map((c) => c.plan)))).size > 1;
  return (
    <details className="acc">
      <summary>{titulo}: rubros y cuentas</summary>
      <div className="ef-detalle">
        <table className="rep-tbl">
          <caption className="sr">{titulo} por grupo, rubro y cuenta</caption>
          {grupos.map((g) => (
            <tbody key={g.nombre ?? ""}>
              <tr className="rep-grupo"><th scope="colgroup" colSpan={3}>{g.nombre ?? "Sin grupo"}</th></tr>
              {g.rubros!.flatMap((r) => [
                <tr key={r.nombre} className="rep-conc"><th scope="rowgroup" colSpan={2}>{r.nombre}</th><td className="num">{dinero(r.total)}</td></tr>,
                ...r.cuentas.map((c) => (
                  <tr key={`${c.plan}-${c.codigo}`}>
                    <td className="mono">{c.codigo}</td>
                    <td>{c.nombre}{varios && <small className="lib-glosa"> · plan {c.plan}</small>}{c.contrario && <span className="lib-contrario"> saldo al revés</span>}</td>
                    <td className="num">{dinero(c.total)}</td>
                  </tr>
                )),
              ])}
            </tbody>
          ))}
        </table>
      </div>
    </details>
  );
}

function Avisos({ d, conEnlace }: { d: Datos; conEnlace: boolean }) {
  const a = d.avisos;
  const p = a.pendientes;
  const n = (c: number, uno: string, varios: string) => `${c} ${c === 1 ? uno : varios}`;
  const lista = [
    !d.vacio && d.inicio_libro !== null && d.inicio_libro > d.desde && (
      <>El sistema tiene asientos desde el {formatearFecha(d.inicio_libro)}: lo anterior no está en este Estado de Resultados.</>
    ),
    p.cantidad > 0 && (
      <>
        <b>{n(p.cantidad, "operación todavía no tiene", "operaciones todavía no tienen")} asiento contable</b> (con fecha hasta el {formatearFecha(d.corte)}): sus importes no están en estos estados.
        {p.atascadas > 0 && ` ${n(p.atascadas, "no se pudo contabilizar", "no se pudieron contabilizar")}.`} <Link href="/contabilidad">Revisar en Contabilidad</Link>
      </>
    ),
    a.mezclan > 0 && <>{n(a.mezclan, "asiento pasa", "asientos pasan")} importes entre resultados y patrimonio: el Estado de Resultados puede estar incompleto.</>,
    a.cambio_plan && <>El cambio de plan movió importes entre resultados y balance.</>,
    a.reversiones_anteriores > 0 && (
      <>{a.reversiones_anteriores === 1
        ? "1 anulación de este año corresponde a un asiento de un año anterior y puede cambiar este resultado."
        : `${a.reversiones_anteriores} anulaciones de este año corresponden a asientos de años anteriores y pueden cambiar este resultado.`}</>
    ),
    a.contrarios > 0 && (
      <>
        {n(a.contrarios, "cuenta tiene", "cuentas tienen")} el saldo al revés de lo normal (por ejemplo, una caja en negativo).{" "}
        {conEnlace ? <Link href={rutaLibro("sumas", { desde: d.desde, hasta: d.corte })}>Ver en Sumas y Saldos</Link> : "Revísalo en Sumas y Saldos."}
      </>
    ),
    a.sin_rubro > 0 && <>{n(a.sin_rubro, "cuenta con saldo no tiene", "cuentas con saldo no tienen")} rubro en el plan de cuentas. Sus importes sí están en los totales.</>,
    a.rubros_en_dos_grupos > 0 && (
      <>
        {n(a.rubros_en_dos_grupos, "rubro está usado", "rubros están usados")} en dos grupos distintos del plan de cuentas{a.rubros_repetidos ? `: ${a.rubros_repetidos.join(", ")}` : ""}.
      </>
    ),
  ].filter(Boolean);
  // Hasta dos, sueltos; más, en una sola lista para no empujar las cifras fuera de la vista.
  if (lista.length <= 2) return lista.map((texto, i) => <p key={i} className="lib-aviso lib-nota"><Icono nombre="triangle-alert" /><span>{texto}</span></p>);
  return (
    <div className="lib-aviso lib-nota ef-avisos">
      <Icono nombre="triangle-alert" />
      <div>
        <b>{lista.length} avisos sobre estas cifras</b>
        <ul>{lista.map((texto, i) => <li key={i}>{texto}</li>)}</ul>
      </div>
    </div>
  );
}

// Una línea: si el detalle (socios, deudas, materiales y cajas) coincide con el libro a la misma fecha. El desglose está en Conciliación.
function Auxiliares({ r, corte }: { r: Awaited<ReturnType<typeof leerConciliacion>>; corte: string }) {
  const n = "datos" in r ? r.datos.diferencias : null;
  const ver = <Link href={`/contabilidad/conciliacion?corte=${corte}`}>Ver en Conciliación</Link>;
  if (n === 0) return <p className="lib-aviso ef-comprueba ef-aux"><Icono nombre="check" /><span><b>Auxiliares</b>: coinciden con el libro al {formatearFecha(corte)}.</span></p>;
  return (
    <p className="lib-aviso lib-nota ef-aux">
      <Icono nombre="triangle-alert" />
      <span><b>Auxiliares</b>: {n === null ? "no se pudieron comparar con el libro." : `${n === 1 ? "1 cuenta no coincide" : `${n} cuentas no coinciden`} con el libro al ${formatearFecha(corte)}.`} {ver}</span>
    </p>
  );
}

async function Estados({ searchParams }: { searchParams: PageProps<"/contabilidad/estados">["searchParams"] }) {
  const ctx = await exigirRol(...ESCRIBE);
  const hoy = hoyIso();
  const { corte: q } = await searchParams;
  const pedido = typeof q === "string" && q !== "" ? q : undefined;
  const p = validarPeriodo(pedido, pedido, hoy, 1);

  let d: Datos | null = null;
  let flujo: Flujo | null = null;
  let patrimonio: Patrimonio | null = null;
  let notas: Nota[] = [];
  let aux: Awaited<ReturnType<typeof leerConciliacion>> | null = null;
  let error = p.ok ? null : p.mensaje;
  if (p.ok) {
    const supabase = await crearCliente();
    const [c, ...rs] = await Promise.all([
      leerConciliacion(p.hasta),
      supabase.rpc("estados_financieros", { p_corte: p.hasta }), supabase.rpc("flujo_efectivo", { p_corte: p.hasta }),
      supabase.rpc("cambios_patrimonio", { p_corte: p.hasta }), supabase.rpc("notas_eeff", { p_gestion: Number(p.hasta.slice(0, 4)) }),
    ]);
    aux = c;
    // Los cinco juntos o ninguno: un estado suelto se leería como si los demás no tuvieran cifras.
    const falla = rs.find((r) => r.error)?.error;
    if (falla) {
      if (falla.code === "42501") redirect("/sin-acceso");
      if (falla.code?.startsWith("PGRST30")) redirect("/entrar");
      const m = mensajeDeError(falla);
      if (!m.esperado) console.error(`estados_financieros: ${falla.code ?? ""} ${falla.message}`);
      error = m.esperado ? m.mensaje : "No se pudieron calcular los estados. Intenta de nuevo; si sigue igual, avisa a soporte.";
    } else [d, flujo, patrimonio, notas] = rs.map((r) => r.data) as [Datos, Flujo, Patrimonio, Nota[]];
  }

  const corte = p.ok ? p.hasta : pedido ?? "";
  const finMes = sumarDias(`${hoy.slice(0, 8)}01`, -1);
  const dic = `${Number(hoy.slice(0, 4)) - 1}-12-31`;
  const atajos = [{ etiqueta: "Hoy", href: RUTA }, ...(finMes === dic ? [] : [{ etiqueta: "Fin del mes pasado", href: `${RUTA}?corte=${finMes}` }]), { etiqueta: "31 de diciembre pasado", href: `${RUTA}?corte=${dic}` }];
  const emitido = new Date().toLocaleString("es-BO", { timeZone: "America/La_Paz", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit", hour12: false });
  const gestion = d?.corte.slice(0, 4);

  const hoja = (titulo: string, periodo: string, children: React.ReactNode) => (
    <article className="rep-hoja" aria-label={titulo}>
      <header className="rep-cab">
        <div>
          <p className="rep-org">{ctx.orgNombre}</p>
          <h2 className="rep-titulo">{titulo}</h2>
          <p className="rep-periodo">{periodo} · Gestión {gestion} · En bolivianos (Bs)</p>
        </div>
        <p className="ef-sello">{MARCA}</p>
      </header>
      {children}
      <footer className="rep-pie">Calculado el {emitido} · {ctx.nombre} · Sin revisar ni aprobar.</footer>
    </article>
  );

  return (
    <section className="view soc" aria-labelledby="titulo">
      {/* Se repite en cada hoja si alguien imprime desde el navegador. */}
      <p className="ef-marca-papel" aria-hidden="true">{MARCA}</p>
      <p className="migas"><Link href="/contabilidad">← Contabilidad</Link></p>
      <h1 id="titulo" className="h1-soc">Estados financieros</h1>
      <p className="ef-marca"><strong>{MARCA}</strong><span>Sin revisar ni aprobar: no sirve para presentar ante terceros.</span></p>
      <form method="get" className="lib-form" aria-label="Fecha de corte" key={corte}>
        <div className="field"><label htmlFor="ef-corte">Fecha de corte</label><input id="ef-corte" name="corte" type="date" autoComplete="off" className="input" defaultValue={corte} max={hoy} required /></div>
        <button type="submit" className="btn btn-primary">Ver</button>
        <div className="rep-atajos">{atajos.map((a) => <Link key={a.etiqueta} className="btn" href={a.href}>{a.etiqueta}</Link>)}</div>
      </form>
      <AvisoPagina />
      {error && <p className="err" role="alert"><Icono nombre="circle-alert" />{error}</p>}
      {d && <Avisos d={d} conEnlace={ctx.rol === "ADM"} />}
      {d && aux && <Auxiliares r={aux} corte={d.corte} />}
      {d?.vacio && <p className="rep-vacio">No hay asientos contables hasta el {formatearFecha(d.corte)}: todavía no hay cifras que mostrar.</p>}
      {d && !d.vacio && (
        <div className="soc-cols">
          <div className="soc-col">
            {hoja("Balance General", `Al ${formatearFecha(d.corte)}`, (
              <>
                <table className="rep-tbl ef-tbl">
                  <caption className="sr">Balance General al {formatearFecha(d.corte)}: activo, pasivo y patrimonio</caption>
                  <thead><tr><th scope="col">Concepto</th><th scope="col" className="num">Bs</th></tr></thead>
                  <Bloque titulo="Activo" s={d.activo} />
                  <Bloque titulo="Pasivo" s={d.pasivo} />
                  <tbody>
                    <tr className="rep-grupo"><th scope="colgroup" colSpan={2}>Patrimonio</th></tr>
                    {d.patrimonio.grupos ? <FilasGrupos grupos={d.patrimonio.grupos} />
                      : <tr><th scope="row">Patrimonio registrado</th><td className="num">{dinero(d.patrimonio.registrado)}</td></tr>}
                    {d.cerrada && d.patrimonio.resultado_gestion === 0
                      ? <tr><th scope="row" colSpan={2}>Resultado de {gestion}: ya está en el patrimonio</th></tr>
                      : <tr><th scope="row">Resultado de {gestion} todavía sin cerrar</th><td className="num">{dinero(d.patrimonio.resultado_gestion)}</td></tr>}
                    {d.patrimonio.resultado_anterior !== 0 && <tr><th scope="row">Resultados de gestiones anteriores todavía sin cerrar</th><td className="num">{dinero(d.patrimonio.resultado_anterior)}</td></tr>}
                    <tr className="rep-sub"><th scope="row">Total patrimonio</th><td className="num">{dinero(d.patrimonio.total)}</td></tr>
                  </tbody>
                  <tfoot><tr className="rep-total"><th scope="row">Total pasivo y patrimonio</th><td className="num">{dinero(d.pasivo_patrimonio)}</td></tr></tfoot>
                </table>
                <p className={`lib-aviso ef-comprueba${d.cuadra ? "" : " lib-error"}`} role={d.cuadra ? undefined : "alert"}>
                  <Icono nombre={d.cuadra ? "check" : "circle-alert"} />
                  <span><b>Activo = Pasivo + Patrimonio</b>: {dinero(d.activo.total)} {d.cuadra ? "=" : "≠"} {dinero(d.pasivo.total)} + {dinero(d.patrimonio.total)}.{" "}
                    {d.cuadra ? "Cuadra. Esto no garantiza que los asientos estén completos ni bien clasificados." : "No cuadra: avisa a soporte y no uses estas cifras."}</span>
                </p>
                <p className="ef-nota">Solo incluye la depreciación y la diferencia de cambio que ya tengan asiento.</p>
              </>
            ))}
            <Detalle titulo="Activo" s={d.activo} />
            <Detalle titulo="Pasivo" s={d.pasivo} />
            <Detalle titulo="Patrimonio" s={d.patrimonio} />
          </div>
          <div className="soc-col">
            {hoja("Estado de Resultados", `Del ${formatearFecha(d.desde)} al ${formatearFecha(d.corte)}`, (
              <table className="rep-tbl ef-tbl">
                <caption className="sr">Estado de Resultados: ingresos, costos, gastos y excedente o déficit</caption>
                <thead><tr><th scope="col">Concepto</th><th scope="col" className="num">Bs</th></tr></thead>
                <Bloque titulo="Ingresos" s={d.ingresos} />
                <Bloque titulo="Costos" s={d.costos} />
                <Bloque titulo="Gastos" s={d.gastos} />
                <tfoot><tr className="rep-total"><th scope="row">{d.excedente < 0 ? "Déficit" : "Excedente"} (ingresos menos costos y gastos)</th><td className="num">{dinero(d.excedente)}</td></tr></tfoot>
              </table>
            ))}
            <Detalle titulo="Ingresos" s={d.ingresos} />
            <Detalle titulo="Costos" s={d.costos} />
            <Detalle titulo="Gastos" s={d.gastos} />
          </div>
        </div>
      )}
      {d && !d.vacio && flujo && patrimonio && (
        <div className="soc-cols">
          <div className="soc-col">
            {hoja("Flujo de Efectivo", `Del ${formatearFecha(d.desde)} al ${formatearFecha(d.corte)}`, <HojaFlujo f={flujo} />)}
            <DetalleFlujo f={flujo} />
          </div>
          <div className="soc-col">
            {hoja("Cambios en el Patrimonio", `Del ${formatearFecha(d.desde)} al ${formatearFecha(d.corte)}`, <HojaPatrimonio p={patrimonio} balance={d.patrimonio.total} />)}
            <DetallePatrimonio p={patrimonio} />
          </div>
        </div>
      )}
      {d && hoja("Notas a los Estados Financieros", `Al ${formatearFecha(d.corte)}`, <Notas gestion={d.corte.slice(0, 4)} notas={notas} />)}
    </section>
  );
}
