// Cuentas por cobrar y por pagar en Excel (CXC-05): la lista que se está viendo o, con una persona elegida, su estado de cuenta.
import type { Row } from "write-excel-file/node";
import type { FilaDeuda, Ficha, Lista } from "../app/(app)/cuentas/datos.ts";
import { formatearFecha } from "./buscar.ts";
import { aCentavos } from "./dinero.ts";
import { ESTADOS, TIPOS, type Tipo } from "./obligaciones-entrada.ts";
import { fecha, num, texto, type HojaExcel } from "./reportes-excel.ts";

const MONEDA = { BOB: "Bs", USD: "USD" };
const encabezado = (h: string[]): Row => h.map((x) => texto(x, true));
const filtro = (estado?: string) => (estado ? ` · Solo las deudas en estado «${ESTADOS[estado]}»` : "");
const totales = (l: Lista, columna: number): Row[] => l.totales.map((t) => [
  texto(`Saldo en ${t.moneda === "USD" ? "dólares" : "bolivianos"}`, true), ...Array.from({ length: columna - 1 }, () => texto("")), num(Number(t.saldo), undefined, true), texto(MONEDA[t.moneda])]);

export function hojaCuentas(l: Lista, org: string, tipo: Tipo, hoy: string, estado?: string): HojaExcel {
  const filas: Row[] = [[texto(`Cuentas ${TIPOS[tipo].titulo.toLowerCase()}`, true)], [texto(org)], [texto(`Al ${formatearFecha(hoy)}${filtro(estado)}`)], [],
    encabezado(["Código", "Fecha", "Persona", "Vehículo", "Descripción", "Vence", "Estado", "Importe", "Aplicado", "Saldo", "Moneda"])];
  const fila = (f: FilaDeuda): Row => [texto(f.codigo), fecha(f.fecha), texto(f.persona), texto(f.vehiculo), texto(f.descripcion), f.vence ? fecha(f.vence) : texto(""),
    texto(ESTADOS[f.estado]), num(Number(f.importe)), num(Number(f.aplicado)), num(Number(f.saldo)), texto(MONEDA[f.moneda])];
  filas.push(...l.filas.map(fila), [], ...totales(l, 9));
  return { nombre: TIPOS[tipo].titulo, filas, anchos: [24, 12, 30, 12, 40, 12, 12, 14, 14, 14, 9], horizontal: true };
}

// Cada deuda con sus movimientos vigentes y el saldo después de cada uno. Lo anulado no se entrega a la persona: sigue en la ficha.
export function hojaEstadoCuenta(l: Lista, fichas: Ficha[], org: string, persona: string, tipo: Tipo, hoy: string, estado?: string): HojaExcel {
  const filas: Row[] = [[texto("Estado de cuenta", true)], [texto(org)], [texto(`${tipo === "cobrar" ? "Nos debe" : "Le debemos a"}: ${persona}`, true)], [texto(`Al ${formatearFecha(hoy)}${filtro(estado)}`)], []];
  for (const f of fichas.filter((x) => x.estado !== "anulada")) {
    filas.push([texto(`${f.codigo} · ${f.descripcion}`, true)],
      [texto([ESTADOS[f.estado], f.vence && `vence el ${formatearFecha(f.vence)}`, f.vehiculo && `vehículo ${f.vehiculo}`, `en ${f.moneda === "USD" ? "dólares" : "bolivianos"}`].filter(Boolean).join(" · "))],
      encabezado(["Movimiento", "Fecha", "Comprobante", "Cargo", "Abono", "Saldo"]));
    let saldo = 0;
    for (const m of f.movimientos.filter((x) => !x.anulado)) {
      const origen = m.clase === "origen", c = aCentavos(Number(m.importe));
      saldo += origen ? c : -c;
      filas.push([texto(origen ? "Origen de la deuda" : m.operacion_id ? TIPOS[tipo].movimiento : "Rendición o condonación"), fecha(m.fecha),
        texto(m.serie ? `${m.serie} ${String(m.numero).padStart(6, "0")}` : `Asiento N.º ${m.asiento_numero ?? "—"}`),
        origen ? num(c / 100) : texto(""), origen ? texto("") : num(c / 100), num(saldo / 100)]);
    }
    filas.push([]);
  }
  filas.push(...totales(l, 5));
  return { nombre: "Estado de cuenta", filas, anchos: [30, 12, 20, 14, 14, 14, 9], horizontal: false };
}
