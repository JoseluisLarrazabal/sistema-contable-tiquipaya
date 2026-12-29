import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { montoMoneda } from "@/lib/arqueo";
import { formatearFecha } from "@/lib/buscar";
import type { Dia } from "@/lib/dia";
import type { EstadoCierre } from "@/lib/cierre";
import { aCentavos } from "@/lib/dinero";
import type { Estados } from "@/lib/eeff";
import { hoyIso } from "@/lib/fechas";
import { LIBROS } from "@/lib/libros";
import { ESCRIBE } from "@/lib/menu";
import { rutaCuentas } from "@/lib/obligaciones-entrada";
import type { Plazos } from "@/lib/plazos";
import { validarPeriodo } from "@/lib/reportes";
import { porAtender } from "@/lib/resumen";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { Icono } from "@/components/icono";
import { DiaSindicato } from "./dia";
import type { Item } from "../configuracion/datos";
import type { Lista } from "../cuentas/datos";
import type { Material } from "../materiales/datos";

export const metadata = { title: "Resumen" };

type Caja = { caja_id: string; codigo: string; nombre: string; tipo: string; moneda: string; saldo_final: number | string };
const monto = (v: number | string, moneda = "BOB") => montoMoneda(aCentavos(Number(v)), moneda);

// Suspense propio: leer la sesión es E/S sin caché (igual que /caja).
export default function Page({ searchParams }: PageProps<"/resumen">) {
  return (
    <Suspense fallback={null}>
      <Resumen searchParams={searchParams} />
    </Suspense>
  );
}

function Tarjeta({ ruta, titulo, nota, etiqueta, valor, negativo }: { ruta: string; titulo: string; nota: string; etiqueta: string; valor: string; negativo?: boolean }) {
  return (
    <li>
      <Link href={ruta} className="caja-card">
        <span className="caja-nom">{titulo}<small>{nota}</small></span>
        <span className={`caja-fin${negativo ? " neg" : ""}`}><span>{etiqueta}</span><b className="num">{valor}</b></span>
      </Link>
    </li>
  );
}

// No calcula nada: cada cifra sale de la base, con las reglas de su pantalla de detalle.
async function Resumen({ searchParams }: { searchParams: PageProps<"/resumen">["searchParams"] }) {
  const ctx = await exigirRol(...ESCRIBE);
  const sp = await searchParams;
  const uno = (v: string | string[] | undefined) => (Array.isArray(v) ? v[0] : v);
  // «dia» es el último del rango (o el único); el tope es el del Diario, adonde llevan los enlaces.
  const periodo = validarPeriodo(uno(sp.desde), uno(sp.dia), hoyIso(), LIBROS.diario.maxDias);
  const rango = periodo.ok && periodo.explicito ? { p_fecha: periodo.hasta, ...(periodo.desde !== periodo.hasta && { p_desde: periodo.desde }) } : {};
  const supabase = await crearCliente();
  const fallidas: string[] = [];
  const leer = async <T,>(rpc: string, que: string, args = {}): Promise<T | null> => {
    const { data, error } = await supabase.rpc(rpc, args);
    if (!error) return data as T;
    if (error.code === "42501") redirect("/sin-acceso");
    if (error.code?.startsWith("PGRST30")) redirect("/entrar");
    console.error(`resumen ${rpc}: ${error.code ?? ""} ${error.message}`);
    fallidas.push(que);
    return null;
  };
  const [cajas, cierre, deudas, materiales, plazos, configuracion, estados, dia, ahorro] = await Promise.all([
    leer<Caja[]>("caja_diaria", "las cajas"),
    leer<EstadoCierre>("cierre_estado", "el cierre del día"),
    leer<Lista>("lista_obligaciones", "las deudas", { p_filtros: {} }),
    leer<Material[]>("materiales", "los materiales"),
    leer<Plazos>("avisos_plazo", "los plazos"),
    leer<Item[]>("estado_configuracion", "la configuración"),
    leer<Estados>("estados_financieros", "los libros"),
    leer<Dia>("resumen_dia", "el día", rango),
    leer<{ moneda: string; dinero_ahorro: number | string }[]>("ahorro_cobertura", "el ahorro"),
  ]);
  const pendientes = porAtender({
    cierre, deudas: deudas?.filas ?? null, materiales, plazos, configuracion,
    sinAsiento: estados && { cantidad: estados.avisos.pendientes.cantidad, hasta: estados.corte },
  });

  const atender = (
    <>
      <h2 className="sec">Por atender</h2>
      {pendientes.length === 0 ? (fallidas.length === 0 && <p>No hay nada pendiente.</p>) : (
        <ul className="cfg-lista">
          {pendientes.map((p) => (
            <li key={p.texto + p.detalle} className="cfg-item">
              <Icono nombre="triangle-alert" />
              <div className="cfg-txt"><b>{p.texto}</b>{p.detalle && <span className="hint">{p.detalle}</span>}</div>
              <Link href={p.ruta} className="cfg-rev" aria-label={`Ver: ${p.texto}`}>Ver</Link>
            </li>
          ))}
        </ul>
      )}
    </>
  );

  return (
    <section className="view soc" aria-labelledby="titulo">
      <h1 id="titulo" className="h1-soc rep-ui">Resumen</h1>
      {fallidas.length > 0 && <p className="err" role="alert"><Icono nombre="circle-alert" />No se pudieron leer: {fallidas.join(", ")}. Lo que sigue está incompleto; recarga la página.</p>}
      {!periodo.ok && <p className="err" role="alert"><Icono nombre="circle-alert" />{periodo.mensaje} Se muestra hoy.</p>}

      {/* Si el día no se pudo leer, «Por atender» sale solo. */}
      {dia ? <DiaSindicato d={dia} org={ctx.orgNombre} usuario={ctx.nombre}><div className="rep-ui soc dia-atender">{atender}</div></DiaSindicato> : atender}

      <div className="rep-ui soc">
        {cajas && cajas.length > 0 && (
          <>
            <h2 className="sec">Dinero hoy</h2>
            <ul className="cajas">
              {cajas.map((c) => (
                <Tarjeta key={c.caja_id} ruta={`/caja?caja=${c.caja_id}`} titulo={c.nombre} nota={c.tipo === "banco" ? "Banco" : `Caja de ${c.tipo}`} etiqueta="Saldo" valor={monto(c.saldo_final, c.moneda)} negativo={Number(c.saldo_final) < 0} />
              ))}
              {ahorro && ahorro.length > 0 && (
                <Tarjeta ruta="/ahorros/consulta" titulo="Ahorro total" nota="En caja y banco, hoy" etiqueta="Saldo" valor={ahorro.map((a) => monto(a.dinero_ahorro, a.moneda)).join(" · ")} />
              )}
            </ul>
          </>
        )}

        {deudas && deudas.totales.length > 0 && (
          <>
            <h2 className="sec">Deudas</h2>
            <ul className="cajas">
              {deudas.totales.map((t) => (
                <Tarjeta key={t.tipo + t.moneda} ruta={rutaCuentas({ tipo: t.tipo })} titulo={t.tipo === "cobrar" ? "Por cobrar" : "Por pagar"} nota={`${t.tipo === "cobrar" ? "Nos deben" : "Debemos"}, en ${t.moneda === "USD" ? "dólares" : "bolivianos"}`} etiqueta="Saldo" valor={monto(t.saldo, t.moneda)} />
              ))}
            </ul>
          </>
        )}

        {estados && !estados.vacio && (
          <>
            <h2 className="sec">Gestión {estados.corte.slice(0, 4)}, al {formatearFecha(estados.corte)}</h2>
            <p className="hint">Según los libros hasta hoy. Es una guía rápida: no reemplaza los estados financieros.</p>
            <ul className="cajas">
              <Tarjeta ruta="/contabilidad/estados" titulo="Ingresos" nota="Del año" etiqueta="Total" valor={monto(estados.ingresos.total)} />
              <Tarjeta ruta="/contabilidad/estados" titulo="Costos y gastos" nota="Del año" etiqueta="Total" valor={monto((aCentavos(Number(estados.costos.total)) + aCentavos(Number(estados.gastos.total))) / 100)} />
              <Tarjeta ruta="/contabilidad/estados" titulo={estados.excedente < 0 ? "Déficit" : "Excedente"} nota="Ingresos menos costos y gastos" etiqueta="Total" valor={monto(estados.excedente)} negativo={estados.excedente < 0} />
            </ul>
          </>
        )}
      </div>
    </section>
  );
}
