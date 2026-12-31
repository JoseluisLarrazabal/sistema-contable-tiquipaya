export type Fila = {
  persona_id: string;
  persona_codigo: string;
  nombre: string;
  documento_enmascarado: string | null; // null para AUX
  es_socio: boolean;
  vehiculo_id: string | null;
  vehiculo_codigo: string | null;
  linea: string | null;
  modalidad: string | null;
  baja_fecha: string | null;
  placa_actual: string | null;
  placa_coincidente: string | null;
  placa_historica: boolean | null;
  coincidencia: string;
  nro_movil?: string | null;
  bloqueado?: boolean;
  es_doble?: boolean | null; // doble herramienta, como en la ficha; null: sin vehículo, o quien busca no la ve
};

// Un vehículo en servicio del titular, como lo trae cobro_vehiculo.
export type Suyo = Pick<Fila, "vehiculo_id" | "vehiculo_codigo" | "linea" | "modalidad" | "placa_actual" | "nro_movil" | "es_doble">;
export type Suyos = { de: string; suyos: Suyo[] }; // de: el vehículo con el que se leyeron

// Con menos de 3 letras solo se busca un número: el de móvil puede ser de una o dos cifras.
export const buscable = (t: string) => t.length >= 3 || /^([1-9]\d?|00|s[1-9])$/i.test(t);

export const MAX_FILAS = 30; // la función devuelve hasta 31: la 31 solo avisa que hay más

// "4821KTR" -> "4821 KTR"
export const formatearPlaca = (p: string) => p.replace(/^(\d+)([A-Z]+)$/, "$1 $2");
export const placaDe = (f: Pick<Fila, "placa_actual">) => (f.placa_actual ? formatearPlaca(f.placa_actual) : "Sin placa");

// "2025-06-30" -> "30/06/2025", sin pasar por Date (evita desfases de zona horaria)
export const formatearFecha = (iso: string) => iso.split("-").reverse().join("/");

export const clave = (n: string) => n.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase().replace(/\s+/g, " ").trim();

// Todas las palabras del filtro están en el texto, sin importar tildes, mayúsculas ni orden.
export const coincide = (texto: string, filtro: string) => clave(filtro).split(" ").every((p) => clave(texto).includes(p));

// La opción que alguien escribió entera al salir de un buscador, sin importar tildes, mayúsculas ni espacios (placa «4821 KTR»).
// Manda la etiqueta completa; si ninguna lo es, sus claves (código, placa o nombre: nunca un precio). Con dos que valgan, ninguna.
export function opcionExacta<T extends { label: string; claves?: string[] }>(opciones: T[], escrito: string): T | undefined {
  const igualar = (t: string) => clave(t).replace(/ /g, "");
  const q = igualar(escrito);
  let van = opciones.filter((o) => igualar(o.label) === q);
  if (van.length === 0) van = opciones.filter((o) => o.claves?.some((c) => igualar(c) === q));
  return van.length === 1 ? van[0] : undefined;
}

// Avisos solo con las filas que la búsqueda devolvió: no se consulta nada más.
export function homonimosDe(elegida: Fila, filas: Fila[]) {
  const homonimos = new Map<string, Fila>();
  for (const f of filas) {
    if (f.persona_id !== elegida.persona_id && clave(f.nombre) === clave(elegida.nombre) && !homonimos.has(f.persona_id)) homonimos.set(f.persona_id, f);
  }
  return [...homonimos.values()];
}

// Los vehículos del titular del elegido. La lista sale si tiene algo más que el elegido; titulares: a cuál pasar desde una doble herramienta.
// Lo leído con otro vehículo vale mientras el elegido esté en esa lista (al pasar de uno a otro no parpadea).
export function delTitular(f: Fila, leidos: Suyos | null) {
  const suyos = leidos && (leidos.de === f.vehiculo_id || leidos.suyos.some((s) => s.vehiculo_id === f.vehiculo_id)) ? leidos.suyos : [];
  const otros = suyos.filter((s) => s.vehiculo_id !== f.vehiculo_id);
  return { lista: otros.length ? suyos : [], titulares: f.es_doble ? otros.filter((s) => !s.es_doble) : [] };
}

// La fila de otro vehículo del mismo titular, como si se hubiera buscado.
export const filaDe = (f: Fila, s: Suyo): Fila => ({ ...f, ...s, baja_fecha: null, placa_coincidente: null, placa_historica: null, bloqueado: undefined });

// "1234567" -> "****567": en listas y fichas el documento nunca sale completo; solo el formulario de edición lo muestra.
export const enmascarar = (d: string) => (d.length > 3 ? "*".repeat(d.length - 3) + d.slice(-3) : "*".repeat(d.length));

// hayMas se mide con las filas crudas: la función devuelve MAX_FILAS + 1 para avisar el corte, aunque luego se quiten repetidas.
export function prepararFilas(crudas: Fila[], unaPorPersona: boolean) {
  const filas = unaPorPersona ? crudas.filter((f, i) => crudas.findIndex((g) => g.persona_id === f.persona_id) === i) : crudas;
  return { filas: filas.slice(0, MAX_FILAS), hayMas: crudas.length > MAX_FILAS };
}
