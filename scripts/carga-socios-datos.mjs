// Lee la «Lista de socios» del sistema anterior del sindicato y decide qué se carga. Solo funciones puras: el programa es cargar-socios.mjs.
// Un socio o un vehículo cargado no se puede borrar: lo dudoso no se carga, sale en `dudas` con su fila y su motivo.
import { leerCsv } from "../src/lib/csv.ts";

export const LINEAS = {
  L16: "Línea 16", L17: "Línea 17", L120: "Línea 120", L127: "Línea 127", L250: "Línea 250", "L250-REDUCTO": "Línea 250 Reducto",
  "L250-CHALANCALLE": "Línea 250 Chalancalle", Z12: "Línea Z12", RADIOMOVIL: "Radiomóviles", CAMIONETAS: "Camionetas", VOLQUETAS: "Volquetas",
};
const COLUMNAS = { 0: "nro cli", 1: "nombre", 5: "codigo", 12: "direccion" };

const limpio = (s) => (s ?? "").normalize("NFC").replace(/\s+/g, " ").trim();
const sinTildes = (s) => s.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toUpperCase();
// El sistema anterior exporta estos signos con la codificación de MS-DOS.
const signos = (s) => limpio(s).replace(/¥/g, "Ñ").replace(/¤/g, "ñ").replace(/§/g, "º").replace(/ø/g, "°");

// «( 0 ) 1234 ABC», «0 1234 ABC», «1234 ABC (0)»: el sindicato marca así a los que tienen algo pendiente o ya no están.
export function leerPlaca(texto) {
  const marcada = /\(\s*\d[\d ]*\)/.test(texto) || /^\d{1,2}\s+\d{3,4}\s*-?\s*[A-Z]{3}\b/i.test(texto.trim());
  const t = texto.toUpperCase().replace(/\(\s*\d[\d ]*\)/g, " ");
  const nueva = /(?<!\d)(\d{3,4})\s*-?\s*([A-Z]{3})(?![A-Z])/.exec(t); // la de hoy
  const vieja = /(?<![A-Z])([A-Z]{3})\s*-?\s*(\d{3})(?!\d)/.exec(t); // la de antes: ABC-123
  const m = nueva ?? vieja;
  return { placa: m ? m[1] + m[2] : null, marcada, vacia: !m && /^[\s0]*$/.test(t) };
}

export function leerLinea(linea, nota) {
  const n = sinTildes(limpio(nota));
  let l = sinTildes(limpio(linea));
  if (/^0?$/.test(l)) l = /RADIO MOVIL|CAMIONETA|VOLQUETA/.exec(n)?.[0].replace("RADIO ", "") ?? ""; // sin línea, la modalidad a veces está en la observación
  if (/VOLQ/.test(l)) return { modalidad: "volqueta", linea: "VOLQUETAS" };
  if (/CAMION/.test(l)) return { modalidad: "camioneta", linea: "CAMIONETAS" };
  if (/^(M|MOV|MOVIL)\b/.test(l) || /^MOVIL/.test(l)) return { modalidad: "radio_movil", linea: "RADIOMOVIL" };
  if (/^Z\s*-?\s*12$/.test(l)) return { modalidad: "hoja_ruta", linea: "Z12" };
  const m = /^(?:L|LINEA)?\s*-?\s*(120|127|250|17|16)\b\s*-?\s*(.*)$/.exec(l);
  if (!m) return null;
  if (m[1] !== "250") return m[2] ? null : { modalidad: "hoja_ruta", linea: `L${m[1]}` };
  // El ramal de la 250 a veces está solo en la observación: «INGRESO NUEVO LINEA 250 REDUCTO».
  const ramal = m[2] || (/LINEA\s*250\s+(REDUCTO|CHALANCA)/.exec(n)?.[1] ?? "");
  if (/^REDUCTO/.test(ramal)) return { modalidad: "hoja_ruta", linea: "L250-REDUCTO" };
  if (/^CHALANCA/.test(ramal)) return { modalidad: "hoja_ruta", linea: "L250-CHALANCALLE" };
  return ramal ? null : { modalidad: "hoja_ruta", linea: "L250" };
}

const documentoDe = (s) => {
  const d = sinTildes(s).replace(/[^A-Z0-9]/g, "").replace(/^(\d+(?:\d[A-Z])?)(LP|CB|SC|OR|PT|CH|TJ|BE|BN|PD|PA)$/, "$1"); // como app.norm_documento
  return /^\d{5,}[A-Z0-9]{0,2}$/.test(d) ? d : null;
};
const palabras = (nombre) => sinTildes(nombre).replace(/[^A-Z0-9 ]/g, " ").split(/\s+/).filter(Boolean);
const clave = (nombre) => palabras(nombre).join(" "); // con su orden: PEREZ LOPEZ y LOPEZ PEREZ son dos familias
const desordenada = (nombre) => palabras(nombre).sort().join(" ");
// La misma palabra, con a lo sumo una letra cambiada, de más o de menos («GONZALES», «GONZALEZ»), o su inicial. Solo sirve para preguntar:
// MARIO y MARIA también lo cumplen.
const mismaPalabra = (a, b) => {
  if (a === b || (a.length === 1 && b.startsWith(a)) || (b.length === 1 && a.startsWith(b))) return true;
  if (Math.min(a.length, b.length) < 5 || Math.abs(a.length - b.length) > 1) return false;
  let i = 0, j = 0;
  while (a[i] && a[i] === b[i]) i++;
  while (j < Math.min(a.length, b.length) - i && a.at(-1 - j) === b.at(-1 - j)) j++;
  return Math.max(a.length, b.length) - i - j <= 1;
};
// Dos escrituras del mismo nombre: todas las palabras de la más corta (dos o más) están en la otra. Dos hermanos no lo cumplen.
const contenido = (a, b, igual = (p, q) => p === q) => {
  const [corta, larga] = [palabras(a), palabras(b)].sort((x, y) => x.length - y.length);
  return corta.length >= 2 && corta.every((p) => larga.some((q) => igual(p, q)));
};
// ¿Podría ser la misma persona? Con dos documentos distintos solo se pregunta si el nombre es el mismo.
const dudosos = (a, b) => (a.documento && b.documento ? desordenada(a.nombre) === desordenada(b.nombre) : contenido(a.nombre, b.nombre, mismaPalabra));

export function leerSocios(csv, hoy) {
  const filas = leerCsv(csv).map((f) => f.map(limpio));
  const cab = filas.findIndex((f) => sinTildes(f[0] ?? "") === "NRO CLI");
  if (cab < 0 || Object.entries(COLUMNAS).some(([i, t]) => sinTildes(filas[cab][i] ?? "") !== t.toUpperCase())) {
    throw new Error("no es la lista de socios del sistema anterior: faltan las columnas «Nro Cli», «NOMBRE», «CODIGO» y «Direccion» en su lugar");
  }
  const dudas = [], buenas = [];
  const anioHoy = Number(hoy.slice(0, 4));
  filas.forEach((f, i) => {
    if (i <= cab || !f.some(Boolean)) return;
    const [codigo, crudo] = f;
    if (f.filter(Boolean).length === 1 && f.some((x) => /^\d+$/.test(x))) return; // el total del pie
    // «PEREZ JUAN 2», «PEREZ JUAN 2 DO T.»: el segundo título del mismo socio.
    const sinNotas = limpio(signos(crudo).replace(/\([^)]*(\)|$)/g, " ").replace(/\)/g, " ")).toUpperCase();
    const titulo = /[\s-]*([12])\s*(?:ER|RO|DO|DA)?\.?(?:\s*T[A-Z]*\.?)?$/.exec(sinNotas);
    const ci = (f[9] ?? "").replace(/^[0\s.-]*$/, "");
    const nombre = limpio((titulo ? sinNotas.slice(0, titulo.index) : sinNotas).replace(/[\s.-]+$/, ""));
    const enNombre = [...signos(crudo).matchAll(/\(([^)]*)/g)].map((m) => limpio(m[1].replace(/`/g, ""))).filter(Boolean);
    const observacion = signos(f[10] ?? "");
    const r = { fila: i + 1, codigo, nombre, observacion, documento: documentoDe(f[9] ?? ""), direccion: signos(f[12] ?? "").replace(/^[0\s.-]*$/, "").slice(0, 200) || null };
    const duda = (motivo) => dudas.push({ fila: r.fila, codigo, nombre: crudo, linea: f[7] ?? "", observacion: f[10] ?? "", motivo });
    if (clave(nombre).split(" ").length < 2 || /\d/.test(nombre)) return duda("El nombre no está completo o tiene números");
    const p = leerPlaca(codigo);
    if (p.marcada) return duda("Tiene «(0)» en el código: ¿sigue activo?");
    if (ci && !r.documento) return duda("El documento no se reconoce");
    if (/^(DEPTO?|DEP|CONSULTORIO|LAVADERO)\b/.test(sinTildes(f[7] ?? ""))) return buenas.push({ ...r, tipo: "inquilino" });
    if (/\b(VEND(E|I|IO|IENDO)|BAJA|RETIRADO|DESVINCULADO)\b/.test(sinTildes(`${crudo} ${observacion}`))) return duda("Dice que vendió, se retiró o está de baja: ¿sigue activo?");
    const l = leerLinea(f[7] ?? "", observacion);
    if (!l) return duda("La línea está vacía o no se reconoce");
    if (!p.placa && !p.vacia) return duda("La placa no se reconoce");
    const anio = /^\d{4}$/.test(f[8] ?? "") && Number(f[8]) >= 1950 && Number(f[8]) <= anioHoy + 1 ? Number(f[8]) : null;
    const movil = l.modalidad === "radio_movil" ? /\d+/.exec(f[7].replace(/^0$/, ""))?.[0] : null;
    const nota = [movil && `Móvil ${Number(movil)}`, /^(TITULAR|RADIO MOVIL)?$/i.test(observacion) ? null : observacion, titulo && `Título ${titulo[1]}`, ...enNombre].filter(Boolean).join(" · ").slice(0, 500) || null;
    buenas.push({ ...r, ...l, tipo: "socio", placa: p.placa, anio, nota });
  });

  // Una placa, un vehículo vigente.
  const porPlaca = Map.groupBy(buenas.filter((b) => b.placa), (b) => b.placa);
  for (const g of porPlaca.values()) if (g.length > 1) for (const b of g) b.motivo = `La placa está en ${g.length} filas: ¿cuál es la vigente?`;
  // Una persona por documento; sin documento, por nombre.
  for (const g of Map.groupBy(buenas.filter((b) => b.documento), (b) => b.documento).values()) {
    if (g.some((a) => g.some((b) => !contenido(a.nombre, b.nombre)))) for (const b of g) b.motivo ??= "El mismo documento está en personas distintas";
    else for (const b of g) b.persona = `D:${b.documento}`;
  }
  for (const g of Map.groupBy(buenas, (b) => clave(b.nombre)).values()) {
    const docs = new Set(g.map((b) => b.documento).filter(Boolean));
    if (docs.size > 1) for (const b of g) b.motivo ??= "El mismo nombre está con documentos distintos: ¿es una sola persona?";
    else for (const b of g) b.persona ??= docs.size ? `D:${[...docs][0]}` : `N:${clave(b.nombre)}`;
  }
  // shortcut: compara todos con todos; alcanza para unas mil personas
  const unicas = [...Map.groupBy(buenas.filter((b) => b.persona), (b) => b.persona).values()];
  unicas.forEach((g, i) => {
    for (const h of unicas.slice(i + 1)) {
      if (g.some((a) => h.some((b) => dudosos(a, b) || desordenada(a.nombre) === desordenada(b.nombre)))) {
        for (const b of [...g, ...h]) b.motivo ??= `Hay dos nombres muy parecidos (filas ${g[0].fila} y ${h[0].fila}): ¿es una sola persona?`;
      }
    }
  });
  const listas = buenas.filter((b) => {
    if (b.motivo) dudas.push({ fila: b.fila, codigo: b.codigo, nombre: b.nombre, linea: b.linea ?? "", observacion: b.nota ?? "", motivo: b.motivo });
    return !b.motivo;
  });
  const personas = [...Map.groupBy(listas, (b) => b.persona)].map(([k, g]) => ({
    clave: k,
    nombre: g.map((b) => b.nombre).sort((a, b) => b.length - a.length)[0],
    documento: g.find((b) => b.documento)?.documento ?? null,
    direccion: g.find((b) => b.direccion)?.direccion ?? null,
    inquilino: g.some((b) => b.tipo === "inquilino"),
    lineas: [...new Set(g.filter((b) => b.tipo === "socio").map((b) => b.linea))],
  }));
  const vehiculos = listas.filter((b) => b.placa).map(({ placa, modalidad, linea, anio, nota, persona }) => ({ placa, modalidad, linea, anio, nota, persona }));
  // Sin vehículo no hay dónde guardar su observación: se avisa, no se pierde.
  const avisos = listas.filter((b) => !b.placa && b.observacion && !/^TITULAR$/i.test(b.observacion))
    .map((b) => ({ fila: b.fila, codigo: b.codigo, nombre: b.nombre, linea: b.linea ?? "", observacion: b.observacion, motivo: "Se carga, pero sin vehículo no se guarda su observación" }));
  return { personas, vehiculos, avisos, sinVehiculo: personas.filter((p) => !p.inquilino && !vehiculos.some((v) => v.persona === p.clave)).length, dudas: dudas.sort((a, b) => a.fila - b.fila) };
}

// Qué falta en el sistema. Lo que ya está no se toca, tampoco lo que después se dio de baja o cambió de placa o de titular: se informa en `choques`.
// `exentar`: { gestion, desde } o null. Solo exime a los vehículos que cargó este programa (los que empiezan en `desde`).
export function planificar(datos, hay, exentar) {
  const choques = [];
  const choque = (que, motivo) => choques.push({ que, motivo });
  const porDoc = new Map(hay.personas.filter((p) => p.documento).map((p) => [p.documento, p]));
  const porNombre = Map.groupBy(hay.personas, (p) => clave(p.nombre));
  const afiliadas = new Set(hay.afiliaciones.map((a) => `${a.persona_id}/${a.linea_codigo}`)); // también las cerradas: una baja no se reabre
  const vehiculoDe = new Map(hay.vehiculos.map((v) => [v.id, v]));
  const placas = new Map(hay.placas.map((h) => [h.valor, { ...vehiculoDe.get(h.vehiculo_id), desde: h.vigente_desde }])); // con las anteriores
  const previas = new Set(hay.previas.filter((h) => h.gestion === exentar?.gestion).map((h) => h.vehiculo_id));
  const ids = new Map(), usados = new Set();
  const enLista = new Set(datos.vehiculos.map((v) => v.placa));
  const personas = [], vehiculos = [], exentos = [];
  for (const p of datos.personas) {
    let ya = p.documento ? porDoc.get(p.documento) : undefined;
    if (ya && !contenido(ya.nombre, p.nombre)) { choque(p.nombre, `Su documento ya es de ${ya.nombre}`); continue; }
    if (!ya) {
      const mismos = (porNombre.get(clave(p.nombre)) ?? []).filter((x) => !p.documento || !x.documento);
      if (mismos.length > 1) { choque(p.nombre, `Ya hay ${mismos.length} personas con ese nombre`); continue; }
      ya = mismos[0];
      const otro = !ya && hay.personas.find((x) => dudosos(x, p) || desordenada(x.nombre) === desordenada(p.nombre));
      if (otro) { choque(p.nombre, `¿Es la misma persona que ${otro.nombre}, que ya está en el sistema?`); continue; }
    }
    if (ya && usados.has(ya.id)) { choque(p.nombre, `Otra persona de la lista ya corresponde a ${ya.nombre}`); continue; }
    if (ya) usados.add(ya.id);
    // Su vehículo ya está a nombre de alguien más: crear a la persona podría duplicarla con otro nombre.
    const ajena = !ya && datos.vehiculos.find((v) => v.persona === p.clave && placas.has(v.placa));
    if (ajena) { choque(p.nombre, `Su placa ${ajena.placa} ya está en el sistema con ${placas.get(ajena.placa).titular_nombre ?? "otro titular"}`); continue; }
    if (ya) ids.set(p.clave, ya.id);
    const lineas = p.lineas.filter((l) => !ya || !afiliadas.has(`${ya.id}/${l}`));
    if (!ya || lineas.length) personas.push({ ...p, id: ya?.id ?? null, lineas });
  }
  const cargables = new Set([...ids.keys(), ...personas.map((p) => p.clave)]);
  for (const v of datos.vehiculos) {
    if (!cargables.has(v.persona)) { choque(v.placa, "No se carga porque no se cargó su titular"); continue; }
    const ya = placas.get(v.placa);
    // Su titular tiene en el sistema un vehículo que no está en la lista: puede ser este mismo con la placa corregida.
    const otra = !ya && ids.has(v.persona) && hay.vehiculos.find((x) => x.titular_id === ids.get(v.persona) && x.placa_actual && !enLista.has(x.placa_actual));
    if (otra) choque(v.placa, `¿Es el vehículo ${otra.placa_actual}, que su titular ya tiene en el sistema?`);
    else if (!ya) vehiculos.push(v);
    else if (ya.placa_actual !== v.placa || ya.titular_id !== ids.get(v.persona)) choque(v.placa, `En el sistema cambió: ${ya.placa_actual ? `placa ${ya.placa_actual}, ${ya.titular_nombre ?? "sin titular"}` : "está de baja"}`);
    else if (exentar && ya.desde === exentar.desde && !previas.has(ya.id)) exentos.push(ya.id);
  }
  const usadas = new Set([...personas.flatMap((p) => p.lineas), ...vehiculos.map((v) => v.linea)]);
  const codigos = new Set(hay.lineas.map((l) => l.codigo));
  return { lineas: [...usadas].filter((l) => !codigos.has(l)), personas, vehiculos, exentos, ids, choques };
}
