import { aCentavos } from "./dinero.ts";
import { montoMoneda } from "./arqueo.ts";

// Lo que devuelve cierre_estado(). Los importes y las reglas los decide la base; aquí solo se dicen.
export type CajaCierre = {
  caja_id: string; codigo: string; nombre: string; moneda: "BOB" | "USD"; saldo: number | string; requerida: boolean;
  conteo_id: string | null; contado: number | string | null; diferencia: number | string | null; sirve: boolean; cerrado: boolean;
  destino_id: string | null; destino_nombre: string | null; importe: number | string; posterior: number | string;
};
export type DiferenciaCierre = {
  conteo_id: string; caja_id: string; caja_nombre: string; moneda: "BOB" | "USD"; diferencia: number | string; fecha: string; dia: string | null; ajustable: boolean; razon: string | null; despues?: string | null; // quién contó después y le cuadró
  ajuste: { id: string; motivo: string; respaldo: string; preparado_por: string | null; es_mio: boolean } | null;
};
export type CierreHecho = { fecha: string; hora: string; usuario: string | null; cajas?: string[];
  arqueos?: string[]; sin_arqueo?: string[]; // para imprimirlos juntos, y las cajas sin arqueo; faltan si la base aún no tiene la migración
  pases: { caja: string; banco: string; moneda: "BOB" | "USD"; importe: number | string; recibo: string; fecha: string; anulado: boolean;
    id: string; antes: string | null; motivo: string | null; sugerida: string | null }[] };
export type EstadoCierre = {
  // Cierre por caja (faltan si la base aún no tiene la migración). alcance «parcial»: la auxiliar, solo sus cajas.
  alcance?: "general" | "parcial"; general?: string | null; bloqueo?: string | null; sin_caja?: boolean; fuera?: string[];
  barrera?: string | null; pase_pendiente?: { fecha: string; cajas: string } | null; // hasta dónde frena el general; el pase futuro de la auxiliar
  parciales?: { id: string; fecha: string; hora: string; usuario: string | null; manana: string; cajas: CajaCierre[] }[];
  cierres_parciales?: CierreHecho[];
  hoy: string; dia: string; manana: string;
  precierre: { id: string; fecha: string; hora: string; usuario: string | null } | null;
  fechas: string[]; sin_cerrar_desde: string | null;
  ultimo_cierre: CierreHecho | null;
  cajas: CajaCierre[]; diferencias: DiferenciaCierre[]; autoriza_ajustes: boolean;
};

// El arqueo abre en hoy; `dia`: uno anterior que quedó sin cerrar.
export const rutaArqueo = (caja: string, dia?: string) => `/caja/arqueo?caja=${caja}${dia ? `&dia=${dia}` : ""}`;

// `cierre`: la fecha que llevaba el pase al cerrar el día, si después se cambió. `sugerida`: el siguiente día hábil; null si ya no se puede mover.
export const dma = (f: string) => f.split("-").reverse().join("/");
export const centavos = (v: number | string) => aCentavos(Number(v));

export type PasoCaja = "sin_contar" | "sin_cerrar" | "listo" | "no_requiere";
export const pasoCaja = (c: Pick<CajaCierre, "requerida" | "sirve" | "cerrado">): PasoCaja =>
  c.sirve ? (c.cerrado ? "listo" : "sin_cerrar") : c.requerida ? "sin_contar" : "no_requiere";

// Una caja que no frena el cierre (la de ahorro) puede quedar sin contar con dinero dentro: se dice con su importe.
export const avisoSinContar = (c: CajaCierre) =>
  pasoCaja(c) === "no_requiere" && centavos(c.saldo) !== 0 ? `Sin contar: ${montoMoneda(centavos(c.saldo), c.moneda)}. No frena el cierre` : null;

// Los arqueos del día en precierre que ya se pueden imprimir, y por qué falta cada uno de los demás.
export function arqueosDelDia(cajas: CajaCierre[]): { arqueos: string[]; faltan: string[] } {
  const arqueos: string[] = [], faltan: string[] = [];
  for (const c of cajas) {
    const paso = pasoCaja(c);
    if (paso === "listo") arqueos.push(c.conteo_id!);
    else if (paso === "sin_cerrar") faltan.push(`${c.nombre} (falta cerrar el arqueo)`);
    else if (paso === "sin_contar" || avisoSinContar(c)) faltan.push(`${c.nombre} (falta contar)`);
  }
  return { arqueos, faltan };
}

// El libro ya iguala lo contado pero el conteo no cuadró: un ajuste autorizado. Si la caja sigue en la lista de diferencias
// (se anuló), no está regularizada. null: la tarjeta dice el resultado del conteo.
export const tarjetaAjustada = (c: CajaCierre, diferencias: Pick<DiferenciaCierre, "caja_id">[]) =>
  centavos(c.diferencia ?? 0) === 0 || centavos(c.contado ?? 0) !== centavos(c.saldo) ? null
    : diferencias.some((d) => d.caja_id === c.caja_id) ? "Sin regularizar" : "Regularizado";

// Sin días por precerrar. La fecha del pase solo se anuncia si el cierre fue antes de hoy (un viernes, visto el sábado):
// el pase de un cierre hecho hoy también lleva fecha posterior.
export const sinDiaPorPrecerrar = (e: Pick<EstadoCierre, "hoy" | "ultimo_cierre">) => {
  const pase = e.ultimo_cierre && e.ultimo_cierre.fecha < e.hoy ? e.ultimo_cierre.pases.find((x) => x.fecha > e.hoy)?.fecha : undefined;
  return pase
    ? `No hay ningún día por precerrar: el pase del último cierre lleva fecha ${dma(pase)}, y lo de hoy entra en el cierre de ese día.`
    : "No hay ningún día por precerrar: hoy ya está cerrado.";
};

// Lo mismo para la auxiliar, que mira solo sus cajas. `pase`: el de un cierre anterior que salió con fecha posterior a hoy.
export const sinDiaMisCajas = (pase: EstadoCierre["pase_pendiente"]) => pase
  ? `No hay ningún día por precerrar: el pase de un cierre anterior de tus cajas lleva fecha ${dma(pase.fecha)}, y lo de hoy entra en el cierre de ese día.`
  : "No hay ningún día por precerrar: tus cajas de hoy ya están cerradas.";

// Al reabrir un precierre propio: si el cierre general ya llegó a ese día, las cajas no vuelven a recibir operaciones de esa fecha.
export const avisoReapertura = (cajas: "tus cajas" | "esas cajas", dia: string, barrera: string | null | undefined) =>
  barrera && barrera >= dia
    ? `Se reabrió. El cierre general llega hasta el ${dma(barrera)}: en ${cajas} solo entran operaciones con fecha posterior.`
    : `Se reabrió: ${cajas} vuelven a recibir operaciones.`;

// Lo que impide cerrar, en palabras.
export const pendientesDeCierre = (cajas: CajaCierre[]) =>
  cajas.filter((c) => c.requerida && pasoCaja(c) !== "listo")
    .map((c) => (pasoCaja(c) === "sin_contar" ? `Falta contar ${c.nombre} después del precierre.` : `Falta cerrar el arqueo de ${c.nombre}.`));

// Lo que se le promete a la persona y se le manda a la base para que confirme que no cambió (punto 18).
export type Pases = Record<string, { importe: number; destino: string; fecha: string; glosa: string }>;
// La glosa que se propone; la base pone la misma si llega vacía.
export const glosaPase = (dia: string) => `Pase del cierre del día ${dma(dia)}`;
// Solo una caja de ahorro puede tener algo que pasar sin ser obligatoria: la contadora puede dejarla para otro día.
export const puedeQuedar = (c: CajaCierre) => !c.requerida && centavos(c.importe) > 0;
export const pasan = (cajas: CajaCierre[]) => cajas.filter((c) => centavos(c.importe) > 0);
export const pasesDe = (cajas: CajaCierre[], manana: string, glosaDe: (caja: string) => string): Pases =>
  Object.fromEntries(pasan(cajas).map((c) => [c.caja_id, { importe: Number(c.importe), destino: c.destino_id!, fecha: manana, glosa: glosaDe(c.caja_id) }]));

// Lo que entró o salió con fecha posterior al día que se cierra está en la caja física y no en el saldo de ese día.
export function avisoPosterior(posterior: number | string | null | undefined, moneda: "BOB" | "USD", dia: string): string | null {
  const c = centavos(posterior ?? 0);
  if (c > 0) return `${montoMoneda(c, moneda)} son de operaciones posteriores al ${dma(dia)}: apártalos antes de contar.`;
  if (c < 0) return `Después del ${dma(dia)} salieron ${montoMoneda(-c, moneda)} de esta caja: el conteo va a salir corto en ese importe.`;
  return null;
}

export function avisosDePase(cajas: CajaCierre[], manana: string): string[] {
  return cajas.flatMap((c) => {
    if (c.destino_id && c.requerida && pasoCaja(c) !== "listo") return []; // sin arqueo cerrado todavía no hay importe que prometer
    if (centavos(c.saldo) === 0) return [];
    // En una caja de ahorro cuenta lo que entró o salió después: el pase ya lo descuenta.
    const saldo = centavos(c.saldo) + (c.requerida ? 0 : centavos(c.posterior)), pasa = centavos(c.importe);
    if (pasa > 0) return [`Pasan ${montoMoneda(pasa, c.moneda)} de ${c.nombre} a ${c.destino_nombre} con fecha ${dma(manana)} y la caja queda en ${montoMoneda(saldo - pasa, c.moneda)}.`];
    return [`${c.nombre} no pasa nada a banco${c.destino_id ? "" : " (no tiene banco de destino)"}: queda con ${montoMoneda(saldo, c.moneda)}.`];
  });
}
