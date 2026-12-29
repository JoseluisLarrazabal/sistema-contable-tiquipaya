// Pagar sueldos desde Planillas (también el finiquito): la misma acción y la misma clave guardada que la ficha de Cuentas, una persona a la vez.
import { borrarPendiente, guardarPendiente, leerPendiente, type Almacen } from "./envio-pendiente.ts";
import { PAGO_VACIO, textoMonto, type EntradaPago } from "./obligaciones-entrada.ts";

// La de la ficha de la deuda: lo que se quedó sin respuesta aquí lo recupera allí, y al revés.
export const llavePago = (obligacion: string) => `obl-pago-pendiente:${obligacion}`;
export const CABE = 10; // centavos: menos no entra en un recibo

// Lo que Cuentas sabe mandar y en Planillas no se ve: un envío guardado con algo de esto no se manda desde aquí.
const SOLO_DE_CUENTAS = ["ret_importe", "ret_cuenta", "ret_fondo", "ret_motivo", "nueva_fecha", "a_nombre_de", "glosa", "tc_real"] as const;
export const soloDeCuentas = (e: EntradaPago) => SOLO_DE_CUENTAS.some((k) => e[k]);
// El importe propuesto sigue al saldo. Lo escrito a mano no se toca, ni cuando ya no se debe nada: cambiarlo volvería a guardar el borrador de un envío que el lote ya resolvió.
export const seguirSaldo = (importe: string, antes: number, ahora: number) => (ahora > 0 && importe === textoMonto(antes) ? textoMonto(ahora) : importe);
export const EN_CUENTAS = "Hay un pago empezado en Cuentas con retención, otra fecha, otro nombre o glosa, que aquí no se ven: termínalo en Cuentas.";

// imprimir_recibos admite hasta 60 por vez.
export const porGrupos = <T>(lista: T[], n = 60): T[][] => Array.from({ length: Math.ceil(lista.length / n) }, (_, i) => lista.slice(i * n, (i + 1) * n));

export type PorPagar = { obligacion: string; nombre: string; saldo: number }; // saldo en centavos
export type DocPago = { operacion_id: string | null; serie: string | null; numero: number | null; anulado: boolean };
export type ResultadoPago<D extends DocPago> = PorPagar & (
  | { estado: "pagado"; doc: D; antes?: true } // antes: ya estaba registrado de un envío sin respuesta; ahora no se pagó nada más
  | { estado: "fallo" | "sin_saber" | "sin_intentar"; motivo: string; enCuentas?: true; sesion?: true } // sesion: aquí venció
);

type Registro<D> = { ok: true; doc: D } | { ok: false; motivo: string; mensaje?: string };
type Consulta<D> = { ok: true; doc: D | null } | { ok: false; motivo: string };

export const entradaDePago = (p: PorPagar, caja: string, respaldo: string): EntradaPago => ({ ...PAGO_VACIO, obligacion: p.obligacion, caja, importe: textoMonto(p.saldo), respaldo: respaldo.trim() });
// Lo que hace que un envío sea «el mismo»: con la misma clave, la base exige los mismos datos.
const mismo = (a: EntradaPago, b: EntradaPago) => (Object.keys(PAGO_VACIO) as (keyof EntradaPago)[]).every((k) => a[k] === b[k]);

export async function pagarATodos<D extends DocPago>(o: {
  pagos: (PorPagar & { entrada: EntradaPago })[];
  usuario: string;
  almacen: Almacen | null;
  registrar: (clave: string, e: EntradaPago) => Promise<Registro<D>>; // si lanza, es que no hubo respuesta
  consultar: (clave: string) => Promise<Consulta<D>>;
  nuevaClave: () => string;
  alAvanzar?: (hechos: number) => void;
}): Promise<ResultadoPago<D>[]> {
  const salida: ResultadoPago<D>[] = [];
  let corte = ""; // sin sesión o sin permiso no se sigue probando con los demás
  const SIN_SESION = "Tu sesión terminó o tu cuenta ya no tiene acceso.";
  for (const { entrada, ...p } of o.pagos) {
    o.alAvanzar?.(salida.length);
    salida.push(corte ? { ...p, estado: "sin_intentar", motivo: corte } : await uno(p, entrada));
  }
  return salida;

  async function uno(p: PorPagar, entrada: EntradaPago): Promise<ResultadoPago<D>> {
    const llave = llavePago(p.obligacion);
    const previo = leerPendiente(o.almacen, llave, o.usuario, PAGO_VACIO, Object.keys(PAGO_VACIO) as (keyof EntradaPago)[]);
    const preguntar = async (clave: string): Promise<Consulta<D>> => {
      try {
        const c = await o.consultar(clave);
        if (!c.ok && c.motivo === "sesion") corte = SIN_SESION;
        return c;
      } catch {
        return { ok: false, motivo: "servicio" };
      }
    };
    const registrado = (doc: D, antes?: true): ResultadoPago<D> => {
      borrarPendiente(o.almacen, llave);
      // La misma clave devuelve lo registrado aunque luego se anulara: la siguiente vez sale con clave nueva.
      return doc.anulado ? { ...p, estado: "fallo", motivo: "El pago anterior quedó anulado. Vuelve a intentarlo." } : { ...p, estado: "pagado", doc, ...(antes && { antes }) };
    };
    const sinSaber = (c: Consulta<D>): ResultadoPago<D> => ({ ...p, estado: "sin_saber", motivo: "No hubo respuesta: el pago puede haberse guardado. Vuelve a intentarlo y no se duplicará.", ...(!c.ok && c.motivo === "sesion" && { sesion: true }) });

    // Un envío anterior sin respuesta: primero se pregunta qué pasó con él.
    if (previo && !previo.editable) {
      const c = await preguntar(previo.clave);
      if (!c.ok) return sinSaber(c);
      if (c.doc) return registrado(c.doc, true);
    }
    // Ni se manda ni se pisa: lo guardado se termina (o se descarta) donde se ve entero.
    if (previo && soloDeCuentas(previo.entrada)) return { ...p, estado: "fallo", motivo: EN_CUENTAS, enCuentas: true };
    const clave = previo && mismo(previo.entrada, entrada) ? previo.clave : o.nuevaClave();
    guardarPendiente(o.almacen, llave, { usuario: o.usuario, clave, entrada, aceptado: false, persona: null });
    let r: Registro<D>;
    try {
      r = await o.registrar(clave, entrada);
    } catch {
      r = { ok: false, motivo: "servicio" };
    }
    if (r.ok) return registrado(r.doc);
    if (r.motivo === "servicio") {
      const c = await preguntar(clave);
      return c.ok && c.doc ? registrado(c.doc) : sinSaber(c); // la clave queda guardada
    }
    borrarPendiente(o.almacen, llave); // el servidor respondió: no se registró
    const motivo = r.mensaje ?? (r.motivo === "sesion" ? SIN_SESION : "No se pudo registrar.");
    if (r.motivo === "sesion" || r.motivo === "permiso") corte = motivo;
    return { ...p, estado: "fallo", motivo, ...(r.motivo === "sesion" && { sesion: true }) };
  }
}
