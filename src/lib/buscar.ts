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
};

// Con menos de 3 letras solo se busca un número: el de móvil puede ser de una o dos cifras.
export const buscable = (t: string) => t.length >= 3 || /^([1-9]\d?|00|s[1-9])$/i.test(t);

export const MAX_FILAS = 30; // la función devuelve hasta 31: la 31 solo avisa que hay más

// "4821KTR" -> "4821 KTR"
export const formatearPlaca = (p: string) => p.replace(/^(\d+)([A-Z]+)$/, "$1 $2");
export const placaDe = (f: Fila) => (f.placa_actual ? formatearPlaca(f.placa_actual) : "Sin placa");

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
export function avisos(elegida: Fila, filas: Fila[]) {
  const homonimos = new Map<string, Fila>();
  for (const f of filas) {
    if (f.persona_id !== elegida.persona_id && clave(f.nombre) === clave(elegida.nombre) && !homonimos.has(f.persona_id)) homonimos.set(f.persona_id, f);
  }
  const otrosVehiculos = filas.filter(
    (f) => f.persona_id === elegida.persona_id && f.vehiculo_id !== null && f.vehiculo_id !== elegida.vehiculo_id && !f.baja_fecha,
  );
  return { homonimos: [...homonimos.values()], otrosVehiculos };
}

// "1234567" -> "****567": en listas y fichas el documento nunca sale completo; solo el formulario de edición lo muestra.
export const enmascarar = (d: string) => (d.length > 3 ? "*".repeat(d.length - 3) + d.slice(-3) : "*".repeat(d.length));

// hayMas se mide con las filas crudas: la función devuelve MAX_FILAS + 1 para avisar el corte, aunque luego se quiten repetidas.
export function prepararFilas(crudas: Fila[], unaPorPersona: boolean) {
  const filas = unaPorPersona ? crudas.filter((f, i) => crudas.findIndex((g) => g.persona_id === f.persona_id) === i) : crudas;
  return { filas: filas.slice(0, MAX_FILAS), hayMas: crudas.length > MAX_FILAS };
}
