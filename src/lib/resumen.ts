import { montoMoneda } from "./arqueo.ts";
import { formatearFecha } from "./buscar.ts";
import { aCentavos } from "./dinero.ts";
import { sinInternos } from "./errores.ts";
import { rutaKardex } from "./kardex.ts";
import { rutaCuentas } from "./obligaciones-entrada.ts";
import { avisosDePlazo, type Plazos } from "./plazos.ts";
import { sumarDias } from "./reportes.ts";
import type { EstadoCierre } from "./cierre.ts";

type Cierre = Pick<EstadoCierre, "hoy" | "precierre" | "sin_cerrar_desde" | "ultimo_cierre" | "diferencias" | "parciales"> & { cajas: Pick<EstadoCierre["cajas"][number], "saldo">[] };
type Deuda = { tipo: "cobrar" | "pagar"; moneda: string; saldo: number | string; estado: string };
type Material = { nombre: string; activo: boolean; cantidad: number; minimo: number | null };
type Paso = { titulo: string; ok: boolean; aviso: boolean };

// null: esa lectura falló; la pantalla lo dice aparte, para que no parezca que no hay nada.
export type Datos = {
  cierre: Cierre | null; sinAsiento: { cantidad: number; hasta: string } | null; deudas: Deuda[] | null;
  materiales: Material[] | null; plazos: Plazos | null; configuracion: Paso[] | null;
};
export type Pendiente = { texto: string; detalle?: string; ruta: string };

const plural = (n: number, uno: string, varios: string) => (n === 1 ? `1 ${uno}` : `${n} ${varios}`);
const importe = (v: number | string, moneda: string) => montoMoneda(aCentavos(Number(v)), moneda);
const nombres = (xs: string[]) => (xs.length > 4 ? `${xs.slice(0, 4).join(", ")} y ${xs.length - 4} más` : xs.join(", "));

// Lo que hay que atender, de lo más urgente a lo menos. Cada línea lleva a la pantalla donde se resuelve.
export function porAtender(d: Datos): Pendiente[] {
  const r: Pendiente[] = [];
  if (d.cierre) {
    const desde = d.cierre.precierre?.fecha ?? d.cierre.sin_cerrar_desde;
    if (desde && desde < d.cierre.hoy) r.push({ texto: `El ${formatearFecha(desde)} está sin cerrar`, detalle: d.cierre.precierre ? "Tiene precierre y falta el cierre." : undefined, ruta: "/caja/cierre" });
    // Antes del primer cierre la base no dice desde cuándo falta (sin_cerrar_desde viene vacío).
    else if (!d.cierre.ultimo_cierre && !d.cierre.precierre && d.cierre.cajas.some((c) => Number(c.saldo) !== 0))
      r.push({ texto: "Todavía no se hizo ningún cierre del día", detalle: "Hay dinero en las cajas.", ruta: "/caja/cierre" });
    // Cajas que alguien dejó en precierre: el cierre general no las incluye.
    for (const x of d.cierre.parciales ?? []) if (x.fecha < d.cierre.hoy)
      r.push({ texto: `Las cajas de ${x.usuario ?? "—"} del ${formatearFecha(x.fecha)} están sin cerrar`, detalle: "Quedan fuera del cierre general hasta que se cierren o se reabran.", ruta: "/caja/cierre" });
    for (const x of d.cierre.diferencias) {
      const n = Number(x.diferencia);
      r.push({ texto: `${x.caja_nombre}: diferencia de arqueo sin regularizar`,
        detalle: `${n === 0 ? "Se anuló su ajuste" : `${n < 0 ? "Faltan" : "Sobran"} ${importe(Math.abs(n), x.moneda)}`}, arqueo del ${formatearFecha(x.fecha)}.`, ruta: "/caja/cierre" });
    }
  }
  // La cantidad incluye años anteriores: el enlace abre los 366 días que admite el diario.
  if (d.sinAsiento && d.sinAsiento.cantidad > 0)
    r.push({ texto: `${plural(d.sinAsiento.cantidad, "operación", "operaciones")} sin asiento`, detalle: "Todavía no están en los libros.",
      ruta: `/contabilidad?desde=${sumarDias(d.sinAsiento.hasta, -365)}&hasta=${d.sinAsiento.hasta}` });
  for (const tipo of ["cobrar", "pagar"] as const) {
    const v = (d.deudas ?? []).filter((x) => x.tipo === tipo && x.estado === "vencida");
    if (v.length === 0) continue;
    const suma = (m: string) => v.filter((x) => x.moneda === m).reduce((s, x) => s + aCentavos(Number(x.saldo)), 0);
    r.push({ texto: `${plural(v.length, "deuda vencida", "deudas vencidas")} por ${tipo}`,
      detalle: `Saldo: ${["BOB", "USD"].filter((m) => suma(m) !== 0).map((m) => montoMoneda(suma(m), m)).join(" y ")}.`, ruta: rutaCuentas({ tipo, estado: "vencida" }) });
  }
  const pocos = (d.materiales ?? []).filter((m) => m.activo && m.minimo !== null && m.cantidad < m.minimo);
  if (pocos.length) r.push({ texto: `${plural(pocos.length, "material", "materiales")} por debajo del mínimo`, detalle: `${nombres(pocos.map((m) => m.nombre))}.`, ruta: "/materiales" });
  if (d.plazos) {
    const { ahorro, canaston } = d.plazos;
    for (const a of avisosDePlazo({ ahorro, canaston: null })) r.push({ texto: a, ruta: "/ahorros" });
    if (canaston) for (const a of avisosDePlazo({ ahorro: null, canaston })) r.push({ texto: a, detalle: "Se puede ver quiénes no llegan.", ruta: rutaKardex({ vista: "canaston", gestion: canaston.gestion }) });
  }
  const pasos = (d.configuracion ?? []).filter((x) => !x.ok || x.aviso);
  if (pasos.length) r.push({ texto: `${plural(pasos.length, "punto", "puntos")} de la configuración por revisar`, detalle: `${nombres(pasos.map((x) => sinInternos(x.titulo)))}.`, ruta: "/configuracion" });
  return r;
}
