// Forma de la entrada de venta, compra y existencia inicial. Aquí solo se valida que los datos estén completos: precios, existencias y cuentas los decide la base.
import { conCaja } from "./cajas-cobro.ts";
import { aCentavos, parsearMonto } from "./dinero.ts";
import { UUID } from "./socios-entrada.ts";

export type EntradaVenta = { lineas: string; total: string; persona: string; vehiculo: string; caja: string; reposiciones: string };
export type EntradaCompra = { forma: string; lineas: string; persona: string; respaldo: string; cuenta: string; vencimiento: string; caja: string };
export type EntradaInicial = { articulo: string; cantidad: string; valor: string; cuenta: string; fondo: string };
// «que»: se corrigen las unidades (conteo) o el valor total de las que hay; «quedan» y «valen» son lo que mostraba la pantalla.
export type EntradaConteo = { que: string; valen: string; articulo: string; contadas: string; quedan: string; valor: string; cuenta: string; fondo: string; motivo: string; respaldo: string };
export type LineaCompra = { articulo: string; cantidad: string; importe: string };

export const VENTA_VACIA: EntradaVenta = { lineas: "{}", total: "", persona: "", vehiculo: "", caja: "", reposiciones: "[]" };
export const MAX_REPOSICIONES = 10;
export type Reposicion = { detalle: string; importe: string };
export const COMPRA_VACIA: EntradaCompra = { forma: "contado", lineas: "[]", persona: "", respaldo: "", cuenta: "", vencimiento: "", caja: "" };
export const INICIAL_VACIA: EntradaInicial = { articulo: "", cantidad: "", valor: "", cuenta: "", fondo: "" };
export const CONTEO_VACIO: EntradaConteo = { que: "unidades", valen: "", articulo: "", contadas: "", quedan: "", valor: "", cuenta: "", fondo: "", motivo: "", respaldo: "" };

type Valida = { ok: true; datos: Record<string, unknown> } | { ok: false; campo: string; error: string };
const mal = (campo: string, error: string) => ({ ok: false as const, campo, error });

export const cantidadEntera = (t: string): number | null => (/^\s*\d{1,6}\s*$/.test(t) && Number(t) > 0 ? Number(t) : null);
const centavos = (t: string): number | null => {
  const c = parsearMonto(t);
  return c !== null && c > 0 ? c : null;
};
function json(t: string): unknown {
  try {
    return JSON.parse(t);
  } catch {
    return null;
  }
}
const texto = (v: unknown) => (typeof v === "string" ? v : "");

// {codigo: "2"} -> lo escrito en la pantalla de venta. Lo vacío o en cero no cuenta.
export function leerCantidades(t: string): Record<string, string> {
  const o = json(t);
  if (typeof o !== "object" || o === null || Array.isArray(o)) return {};
  return Object.fromEntries(Object.entries(o).filter((e): e is [string, string] => typeof e[1] === "string"));
}

export function leerLineas(t: string): LineaCompra[] {
  const a = json(t);
  if (!Array.isArray(a)) return [];
  return a.map((x) => ({ articulo: texto(x?.articulo), cantidad: texto(x?.cantidad), importe: texto(x?.importe) }));
}

export function leerReposiciones(t: string): Reposicion[] {
  const a = json(t);
  return Array.isArray(a) ? a.map((x) => ({ detalle: texto(x?.detalle), importe: texto(x?.importe) })) : [];
}

// Una reposición de material: qué se repone y cuánto se cobra. El concepto, el precio y quién puede los decide la base.
export function validarReposicion(r: Reposicion): { ok: true; detalle: string; centavos: number } | { ok: false; campo: "detalle" | "importe"; error: string } {
  const detalle = r.detalle.trim(), c = parsearMonto(r.importe);
  if (!detalle || detalle.length > 200) return { ok: false, campo: "detalle", error: "Escribe qué se repone (hasta 200 caracteres)." };
  if (c === null || c < 10 || c > 99999999) return { ok: false, campo: "importe", error: "El importe de la reposición va de 0,10 a 999.999,99, como 20 o 20,50." };
  return { ok: true, detalle, centavos: c };
}

export function validarVenta(e: EntradaVenta): Valida {
  const lineas: { articulo: string; cantidad: number }[] = [];
  for (const [articulo, t] of Object.entries(leerCantidades(texto(e?.lineas)))) {
    if (!t.trim() || t.trim() === "0") continue;
    const cantidad = cantidadEntera(t);
    if (cantidad === null) return mal("lineas", "La cantidad es un número entero, como 2.");
    lineas.push({ articulo, cantidad });
  }
  const reposiciones: { detalle: string; importe: number }[] = [];
  for (const r of leerReposiciones(texto(e.reposiciones))) {
    const v = validarReposicion(r);
    if (!v.ok) return mal("reposiciones", v.error);
    reposiciones.push({ detalle: v.detalle, importe: v.centavos / 100 });
  }
  if (reposiciones.length > MAX_REPOSICIONES) return mal("reposiciones", `Van hasta ${MAX_REPOSICIONES} reposiciones por recibo.`);
  if (lineas.length > 20 || lineas.length + reposiciones.length < 1) return mal("lineas", "Escribe cuántas unidades se venden (de 1 a 20 artículos) o agrega una reposición.");
  const total = Number(e.total);
  if (!/^\d{1,11}$/.test(texto(e.total)) || total <= 0) return mal("lineas", "Recarga la página e intenta de nuevo.");
  const persona = texto(e.persona), vehiculo = texto(e.vehiculo);
  if ((persona && !UUID.test(persona)) || (vehiculo && !UUID.test(vehiculo))) return mal("persona", "Elige de nuevo al comprador.");
  return { ok: true, datos: { lineas, total: total / 100, ...(reposiciones.length ? { reposiciones } : {}), ...(vehiculo ? { vehiculo_id: vehiculo } : persona ? { persona_id: persona } : {}), ...conCaja(e.caja) } };
}

export function validarCompra(e: EntradaCompra): Valida {
  if (e?.forma !== "contado" && e?.forma !== "credito") return mal("forma", "Elige si se pagó al contado o queda al crédito.");
  const escritas = leerLineas(texto(e.lineas)).filter((l) => l.articulo || l.cantidad.trim() || l.importe.trim());
  if (escritas.length < 1 || escritas.length > 20) return mal("lineas", "Agrega de 1 a 20 artículos.");
  const lineas: { articulo: string; cantidad: number; importe: number }[] = [];
  for (const [i, l] of escritas.entries()) {
    const cantidad = cantidadEntera(l.cantidad), importe = centavos(l.importe);
    if (!l.articulo) return mal("lineas", `Línea ${i + 1}: elige el artículo.`);
    if (cantidad === null) return mal("lineas", `Línea ${i + 1}: la cantidad es un número entero mayor que cero.`);
    if (importe === null) return mal("lineas", `Línea ${i + 1}: escribe cuánto costó, como 1500 o 1500,50.`);
    if (lineas.some((x) => x.articulo === l.articulo)) return mal("lineas", `Línea ${i + 1}: el artículo está repetido; junta las cantidades.`);
    lineas.push({ articulo: l.articulo, cantidad, importe: importe / 100 });
  }
  const persona = texto(e.persona);
  if (persona && !UUID.test(persona)) return mal("persona", "Elige de nuevo al proveedor.");
  const credito = e.forma === "credito";
  if (credito && !persona) return mal("persona", "Al crédito hay que elegir al proveedor de la lista.");
  const respaldo = texto(e.respaldo).trim();
  if (respaldo.length > 200) return mal("respaldo", "El respaldo admite hasta 200 caracteres.");
  if (credito && !e.cuenta) return mal("cuenta", "Elige la cuenta donde queda la deuda.");
  if (credito && e.vencimiento && !/^\d{4}-\d{2}-\d{2}$/.test(e.vencimiento)) return mal("vencimiento", "La fecha de vencimiento no es válida.");
  return {
    ok: true,
    datos: {
      forma: e.forma, lineas, ...(persona ? { persona_id: persona } : {}), ...(respaldo ? { respaldo } : {}),
      ...(credito ? { cuenta: e.cuenta, ...(e.vencimiento ? { vencimiento: e.vencimiento } : {}) } : conCaja(e.caja)),
    },
  };
}

export function validarInicial(e: EntradaInicial): Valida {
  if (!texto(e?.articulo)) return mal("articulo", "Elige el artículo.");
  const cantidad = cantidadEntera(texto(e.cantidad)), valor = centavos(texto(e.valor));
  if (cantidad === null) return mal("cantidad", "Escribe cuántas unidades hay: un número entero mayor que cero.");
  if (valor === null) return mal("valor", "Escribe cuánto valen en total, como 1500 o 1500,50.");
  if (!texto(e.cuenta)) return mal("cuenta", "Elige la cuenta de contrapartida.");
  return { ok: true, datos: { articulo: e.articulo, cantidad, valor: valor / 100, cuenta: e.cuenta, ...(e.fondo ? { fondo: e.fondo } : {}) } };
}

// Cero también es un conteo: no queda ninguno. La base avisa si lo que mostraba la pantalla cambió mientras tanto.
export function validarConteo(e: EntradaConteo): Valida {
  if (!texto(e?.articulo)) return mal("articulo", "Elige el artículo.");
  const corrige = e.que === "valor" ? corregirValor(e) : contar(e);
  if (!corrige.ok) return corrige;
  if (!texto(e.cuenta)) return mal("cuenta", "Elige la cuenta del gasto o del ingreso.");
  if (!texto(e.fondo)) return mal("fondo", "Elige el fondo.");
  const motivo = texto(e.motivo).trim(), respaldo = texto(e.respaldo).trim();
  if (!motivo || motivo.length > 200) return mal("motivo", "Escribe el motivo (hasta 200 letras).");
  if (!respaldo || respaldo.length > 200) return mal("respaldo", "Escribe el respaldo: acta, nota o informe (hasta 200 letras).");
  return { ok: true, datos: { articulo: e.articulo, ...corrige.datos, cuenta: e.cuenta, fondo: e.fondo, motivo, respaldo } };
}

function contar(e: EntradaConteo): Valida {
  if (!/^\s*\d{1,6}\s*$/.test(texto(e.contadas))) return mal("contadas", "Escribe cuántas unidades contaste: un número entero, o 0 si no queda ninguna.");
  if (!/^\d{1,7}$/.test(texto(e.quedan))) return mal("articulo", "Recarga la página e intenta de nuevo.");
  const contadas = Number(e.contadas), quedan = Number(e.quedan);
  if (contadas === quedan) return mal("contadas", "El conteo coincide con el sistema: no hay nada que ajustar.");
  const valor = texto(e.valor).trim() ? centavos(e.valor) : undefined;
  if (valor === null || (quedan === 0 && valor === undefined)) return mal("valor", "Escribe cuánto valen en total, como 1500 o 1500,50.");
  return { ok: true, datos: { contadas, quedan, ...(valor === undefined ? {} : { valor: valor / 100 }) } };
}

// Las unidades no cambian: viaja cuántas y cuánto valían, y el valor total correcto.
function corregirValor(e: EntradaConteo): Valida {
  if (!/^\d{1,7}$/.test(texto(e.quedan)) || !/^\d{1,11}(\.\d{1,2})?$/.test(texto(e.valen))) return mal("articulo", "Recarga la página e intenta de nuevo.");
  const quedan = Number(e.quedan), valen = Number(e.valen), valor = centavos(texto(e.valor));
  if (quedan === 0) return mal("articulo", "No queda ninguna unidad de ese artículo: no hay nada que valorar.");
  if (valor === null) return mal("valor", "Escribe cuánto valen en total: un importe mayor que cero, como 1500 o 1500,50.");
  if (valor === aCentavos(valen)) return mal("valor", "Ese es el valor que ya tienen: no hay nada que ajustar.");
  return { ok: true, datos: { contadas: quedan, quedan, valen, valor: valor / 100 } };
}
