// Lee la «Lista de socios» del sistema anterior del sindicato y decide qué se carga. Solo funciones puras: el programa es cargar-socios.mjs.
// Un socio o un vehículo cargado no se puede borrar: lo dudoso no se carga, sale en `dudas` con su fila y su motivo.
import { leerCsv } from "../src/lib/csv.ts";

export const LINEAS = {
  L16: "Línea 16", L17: "Línea 17", L120: "Línea 120", L127: "Línea 127", L250: "Línea 250", "L250-REDUCTO": "Línea 250 Reducto",
  "L250-CHALANCALLE": "Línea 250 Chalancalle", Z12: "Línea Z12", RADIOMOVIL: "Radiomóviles", CAMIONETAS: "Camionetas", VOLQUETAS: "Volquetas",
};
const COLUMNAS = { 0: "nro cli", 1: "nombre", 5: "codigo", 12: "direccion" };

// ID-05: el número de móvil y la doble herramienta van en sus campos. Estos son los textos que antes se escribían en la nota.
const esDoble = (t) => /^DOBLE HERRAMIENTA$/i.test(t);
const textoMovil = (n) => `Móvil ${n.replace(/^S/, "S-")}`;
const CODIGO_0 = /^Código 0 en la lista anterior/; // la nota de los que este programa cargó como historial

const limpio = (s) => (s ?? "").normalize("NFC").replace(/\s+/g, " ").trim();
const sinTildes = (s) => s.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toUpperCase();
// El sistema anterior exporta estos signos con la codificación de MS-DOS.
const signos = (s) => limpio(s).replace(/¥/g, "Ñ").replace(/¤/g, "ñ").replace(/§/g, "º").replace(/ø/g, "°");

// «( 0 ) 1234 ABC», «0 1234 ABC», «1234 ABC (0)» o solo «0», sin placa: bloqueado, se carga como historial. Si su placa la tiene otro, le vendió la herramienta (contadora, 26-dic).
export function leerPlaca(texto) {
  const marcada = /\(\s*\d[\d ]*\)/.test(texto) || /^\d{1,2}\s+\d{3,4}\s*-?\s*[A-Z]{3}\b/i.test(texto.trim());
  const cero = /^0[\s0]*$/.test(texto.trim()) || (marcada && (/\(\s*0\s*\)/.test(texto) || /^0\s/.test(texto.trim())));
  const t = texto.toUpperCase().replace(/\(\s*\d[\d ]*\)/g, " ");
  const nueva = /(?<!\d)(\d{3,4})\s*-?\s*([A-Z]{3})(?![A-Z])/.exec(t); // la de hoy
  const vieja = /(?<![A-Z])([A-Z]{3})\s*-?\s*(\d{3})(?!\d)/.exec(t); // la de antes: ABC-123
  const m = nueva ?? vieja;
  return { placa: m ? m[1] + m[2] : null, marcada, cero, vacia: !m && /^[\s0]*$/.test(t) };
}

export function leerLinea(linea, nota) {
  const n = sinTildes(limpio(nota));
  let l = sinTildes(limpio(linea));
  if (/^0?$/.test(l)) l = /RADIO MOVIL|CAMIONETA|VOLQUETA/.exec(n)?.[0].replace("RADIO ", "") ?? ""; // sin línea, la modalidad a veces está en la observación
  if (/VOLQ/.test(l)) return { modalidad: "volqueta", linea: "VOLQUETAS" };
  if (/CAMION/.test(l)) return { modalidad: "camioneta", linea: "CAMIONETAS" };
  if (/^M\s*-?\s*\d+$/.test(l)) return { modalidad: "camioneta", linea: "CAMIONETAS" }; // «M-104» es el número de una camioneta; el radiomóvil dice «MOVIL»
  if (/^(MOV|MOVIL)\b/.test(l) || /^MOVIL/.test(l)) return { modalidad: "radio_movil", linea: "RADIOMOVIL" };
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

// Con la misma placa, el del (0) le vendió al otro: son dos personas aunque se parezcan.
const vendio = (a, b) => a.placa && a.placa === b.placa && Boolean(a.bloqueada) !== Boolean(b.bloqueada);
// Pone `persona` a cada fila, o `motivo` si no se sabe de quién es.
function identificar(todas) {
  for (const b of todas) if (b.grupo) b.persona = `X:${b.grupo}`; // ya decidido a mano: no se compara con nadie
  const buenas = todas.filter((b) => !b.grupo);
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
      if (g.some((a) => h.some((b) => !vendio(a, b) && (dudosos(a, b) || desordenada(a.nombre) === desordenada(b.nombre))))) {
        for (const b of [...g, ...h]) b.motivo ??= `Hay dos nombres muy parecidos (filas ${g[0].fila} y ${h[0].fila}): ¿es una sola persona?`;
      }
    }
  });
}

// Lo que decidió el sindicato sobre las filas dudosas: «fila;grupo;documento;movil», sin cabecera. El mismo grupo es la misma persona.
// Documento y móvil: vacío, lo de la lista; «-», ninguno.
const leerDecisiones = (texto) => new Map(leerCsv(texto).filter((f) => f.some((x) => x.trim())).map((f) => {
  const [fila, grupo = "", documento = "", movil = ""] = f.map(limpio);
  if (!/^\d+$/.test(fila) || (documento && documento !== "-" && !documentoDe(documento)) || !/^(|-|00|S?[1-9]\d{0,5})$/.test(movil)) throw new Error(`decisión sin sentido en la fila ${fila}`);
  return [Number(fila), { grupo, documento, movil }];
}));

// Placas que el sindicato dio de baja, una por línea: su fila no se carga, y si el vehículo ya está en el sistema se da de baja.
// Sola, la placa es de un radiomóvil (la lista de frecuencias); de otra modalidad se escribe su línea: «1234ABC;L120».
const leerBajas = (texto) => new Map(texto.split(/\r?\n/).filter((l) => l.trim()).map((l) => {
  const [placa, linea = ""] = l.split(";").map(limpio);
  const p = leerPlaca(placa), suya = linea ? (LINEAS[linea] ? linea : leerLinea(linea, "")?.linea) : null;
  if (!p.placa || p.marcada) throw new Error(`baja sin placa reconocible: ${l.trim()}`);
  if (suya === undefined) throw new Error(`baja con una línea que no se reconoce: ${l.trim()}`);
  return [p.placa, suya];
}));

// La clasificación de las filas con código 0 que aprobó el CTO («socios-cero-*.csv»): con motivo, activo y bloqueado; sin él, inactivo y no se carga.
const soloLetras = (s) => sinTildes(s ?? "").replace(/[^A-Z0-9]/g, "");
function leerCeros(texto) {
  const [cab = [], ...filas] = leerCsv(texto).map((f) => f.map(limpio)).filter((f) => f.some(Boolean));
  if (!cab.length) return new Map();
  const col = ["FILA", "CODIGO", "NOMBRE", "COMO QUEDA", "RESPUESTA"].map((n) => cab.findIndex((x) => sinTildes(x) === n));
  if (col.includes(-1)) throw new Error("la clasificación de los código 0 necesita las columnas «Fila», «Código», «Nombre», «Cómo queda» y «Respuesta»");
  return new Map(filas.map((f) => {
    const [fila, codigo, nombre, queda, respuesta] = col.map((i) => f[i] ?? "");
    if (respuesta) throw new Error(`la fila ${fila} de la clasificación tiene algo escrito en «Respuesta»: pásalo a «Cómo queda» y borra la respuesta`);
    const activo = /^(IN)?ACTIVO/.exec(sinTildes(queda));
    if (!/^\d+$/.test(fila) || !activo) throw new Error(`clasificación sin sentido en la fila ${fila}`);
    return [Number(fila), { codigo, nombre, activo: !activo[1] }];
  }));
}

export function leerSocios(csv, hoy, decisiones = "", placasDeBaja = "", codigosCero = "") {
  const decidido = leerDecisiones(decisiones), bajas = leerBajas(placasDeBaja), ceros = leerCeros(codigosCero);
  const filas = leerCsv(csv).map((f) => f.map(limpio));
  const cab = filas.findIndex((f) => sinTildes(f[0] ?? "") === "NRO CLI");
  if (cab < 0 || Object.entries(COLUMNAS).some(([i, t]) => sinTildes(filas[cab][i] ?? "") !== t.toUpperCase())) {
    throw new Error("no es la lista de socios del sistema anterior: faltan las columnas «Nro Cli», «NOMBRE», «CODIGO» y «Direccion» en su lugar");
  }
  const dudas = [], enDuda = [], buenas = [], bloqueadas = [], inactivos = [], duenos = [], conCero = []; // duenos y conCero: las placas de toda fila sin y con «(0)», también las dudosas
  const anioHoy = Number(hoy.slice(0, 4));
  const conBaja = new Set();
  for (const fila of decidido.keys()) if (fila <= cab + 1 || !filas[fila - 1]?.some(Boolean)) throw new Error(`la decisión de la fila ${fila} no corresponde a nadie: ¿es la misma lista?`);
  for (const [fila, x] of ceros) {
    const f = fila > cab + 1 ? filas[fila - 1] : undefined;
    if (!f || limpio(x.codigo) !== f[5] || soloLetras(x.nombre) !== soloLetras(f[1])) throw new Error(`la clasificación de los código 0 no es de esta lista: revisa la fila ${fila}`);
  }
  filas.forEach((f, i) => {
    if (i <= cab || !f.some(Boolean)) return;
    const [codigo, crudo] = f, dec = decidido.get(i + 1);
    if (f.filter(Boolean).length === 1 && f.some((x) => /^\d+$/.test(x))) return; // el total del pie
    // «PEREZ JUAN 2», «PEREZ JUAN 2 DO T.»: el segundo título del mismo socio.
    const sinNotas = limpio(signos(crudo).replace(/\([^)]*(\)|$)/g, " ").replace(/\)/g, " ")).toUpperCase();
    const titulo = /[\s-]*([12])\s*(?:ER|RO|DO|DA)?\.?(?:\s*T[A-Z]*\.?)?$/.exec(sinNotas);
    const ci = (f[9] ?? "").replace(/^[0\s.-]*$/, "");
    const nombre = limpio((titulo ? sinNotas.slice(0, titulo.index) : sinNotas).replace(/[\s.-]+$/, ""));
    const enNombre = [...signos(crudo).matchAll(/\(([^)]*)/g)].map((m) => limpio(m[1].replace(/`/g, ""))).filter(Boolean);
    const observacion = signos(f[10] ?? "");
    const r = { fila: i + 1, codigo, nombre, observacion, grupo: dec?.grupo || null, documento: dec?.documento ? documentoDe(dec.documento) : documentoDe(f[9] ?? ""), direccion: signos(f[12] ?? "").replace(/^[0\s.-]*$/, "").slice(0, 200) || null };
    const p = leerPlaca(codigo), clasificada = ceros.get(i + 1), cero = Boolean(clasificada) || p.cero;
    if (bajas.has(p.placa) && !p.marcada && !cero) {
      conBaja.add(p.placa);
      const suya = bajas.get(p.placa), deQue = leerLinea(f[7] ?? "", observacion);
      if (!suya && deQue?.modalidad !== "radio_movil") throw new Error(`la fila ${i + 1} está en las bajas y no es un radiomóvil: escribe su línea en las bajas`);
      if (suya && deQue?.linea !== suya) throw new Error(`la fila ${i + 1} está en las bajas con otra línea: revísala`);
      return;
    }
    const duda = (motivo) => {
      dudas.push({ fila: r.fila, codigo, nombre: crudo, linea: f[7] ?? "", observacion: f[10] ?? "", motivo, cero });
      enDuda.push({ nombre, documento: r.documento, cero });
    };
    if (p.placa && cero && clasificada?.activo !== false) conCero.push(p.placa);
    if (p.placa && !p.marcada && !cero) duenos.push({ placa: p.placa, nombre: clave(nombre), documento: r.documento });
    if (cero) {
      if (!ceros.size) throw new Error("la lista tiene filas con código 0: falta su clasificación (SOCIOS_CEROS)");
      if (!clasificada) return duda("Tiene «0» en el código y no está en la clasificación de los código 0");
      if (!clasificada.activo) return inactivos.push({ fila: r.fila, nombre, documento: r.documento, placa: p.placa, linea: leerLinea(f[7] ?? "", observacion)?.linea ?? null });
    }
    if (clave(nombre).split(" ").length < 2 || /\d/.test(nombre)) return duda("El nombre no está completo o tiene números");
    if (p.marcada && !cero) return duda("Tiene un número entre paréntesis en el código que no es 0: ¿qué significa?");
    if (ci && !r.documento && !dec?.documento) return duda("El documento no se reconoce");
    if (/^(DEPTO?|DEP|CONSULTORIO|LAVADERO)\b/.test(sinTildes(f[7] ?? ""))) return cero ? duda("Es un inquilino con «0» en el código: ¿sigue alquilando?") : buenas.push({ ...r, tipo: "inquilino" });
    if (!cero && /\b(VEND(E|I|IO|IENDO)|BAJA|RETIRADO|DESVINCULADO)\b/.test(sinTildes(`${crudo} ${observacion}`))) return duda("Dice que vendió, se retiró o está de baja: ¿sigue activo?");
    const l = leerLinea(f[7] ?? "", observacion);
    if (!l) return duda("La línea está vacía o no se reconoce");
    if (!p.placa && !p.vacia) return duda("La placa no se reconoce");
    const anio = /^\d{4}$/.test(f[8] ?? "") && Number(f[8]) >= 1950 && Number(f[8]) <= anioHoy + 1 ? Number(f[8]) : null;
    const movil = l.modalidad === "radio_movil" ? /\d+/.exec(f[7].replace(/^0$/, ""))?.[0] : null;
    const leido = movil && (/^00+$/.test(movil) ? "00" : `${/\bS\s*-?\s*\d/i.test(f[7]) ? "S" : ""}${Number(movil)}`); // «00» y la serie «S» son números propios
    const escrito = leido && textoMovil(leido);
    const numero = dec?.movil ? (dec.movil === "-" ? null : dec.movil) : leido && /^(00|S?[1-9]\d{0,5})$/.test(leido) ? leido : null;
    if (/^\d/.test(dec?.movil ?? "") && l.modalidad !== "radio_movil") throw new Error(`la decisión de la fila ${i + 1} pone número de móvil y no es un radiomóvil`);
    const doble = esDoble(observacion);
    const camioneta = l.modalidad === "camioneta" ? /^M\s*-?\s*(\d+)$/i.exec(f[7])?.[1] : null;
    const resto = [camioneta && `Camioneta M-${camioneta}`, /^(TITULAR|RADIO MOVIL)?$/i.test(observacion) || doble ? null : observacion, titulo && `Título ${titulo[1]}`, ...enNombre];
    const unir = (partes) => partes.filter(Boolean).join(" · ").slice(0, 500) || null;
    // `nota` lo lleva todo (bloqueados y dudas); `aparte`, sin lo que un vehículo activo guarda en sus campos.
    const nota = unir([movil && escrito, doble ? observacion : null, ...resto]);
    const aparte = unir([movil && !numero && escrito, ...resto]);
    // El motivo está entre paréntesis junto al nombre; si no, en la observación. La base admite 300 letras.
    const porque = (enNombre.join(" · ") || observacion).slice(0, 300);
    if (cero && !porque) return duda("Está bloqueado y la lista no dice por qué");
    (cero ? bloqueadas : buenas).push({ ...r, ...l, tipo: "socio", placa: p.placa, anio, nota, aparte, movil: numero, doble, bloqueada: cero, porque });
  });

  // Una placa, un vehículo vigente.
  const porPlaca = Map.groupBy(buenas.filter((b) => b.placa), (b) => b.placa);
  for (const g of porPlaca.values()) if (g.length > 1) for (const b of g) b.motivo = `La placa está en ${g.length} filas: ¿cuál es la vigente?`;
  identificar(buenas);
  // Los bloqueados se comparan con todos, pero no cambian lo que se decidió de los activos.
  const todas = [...buenas.map((b) => ({ ...b, motivo: undefined, persona: undefined, activa: b })), ...bloqueadas];
  identificar(todas);
  for (const b of bloqueadas) if (!b.motivo) b.clave = todas.find((x) => x.activa?.persona && !x.activa.motivo && x.persona === b.persona)?.activa.persona ?? b.persona;
  for (const b of bloqueadas) b.persona = b.clave;
  const suyo = (b) => (x) => x !== b && x.placa === b.placa && (clave(x.nombre) === clave(b.nombre) || (x.documento && x.documento === b.documento));
  for (const b of bloqueadas) {
    if (!b.placa || b.motivo) continue;
    if (duenos.some(suyo(b))) b.motivo = "La misma persona tiene esa placa con «(0)» y sin «(0)»: ¿cuál vale?";
    else if (bloqueadas.some(suyo(b))) b.motivo = "La misma persona tiene esa placa dos veces con «(0)»: borrar una fila";
  }
  const listas = [...buenas, ...bloqueadas].filter((b) => {
    if (!b.motivo) return true;
    dudas.push({ fila: b.fila, codigo: b.codigo, nombre: b.nombre, linea: b.linea ?? "", observacion: b.nota ?? "", motivo: b.motivo, cero: Boolean(b.bloqueada) });
    enDuda.push({ nombre: b.nombre, documento: b.documento, cero: Boolean(b.bloqueada) });
    return false;
  });
  const personas = [...Map.groupBy(listas, (b) => b.persona)].map(([k, g]) => ({
    clave: k,
    nombre: (g.some((b) => !b.bloqueada) ? g.filter((b) => !b.bloqueada) : g).map((b) => b.nombre).sort((a, b) => b.length - a.length)[0], // el de los activos, que ya puede estar en el sistema
    nombres: [...new Set(g.map((b) => clave(b.nombre)))],
    documento: g.find((b) => b.documento)?.documento ?? null,
    direccion: g.find((b) => b.direccion)?.direccion ?? null,
    inquilino: g.some((b) => b.tipo === "inquilino"),
    lineas: [...new Set(g.filter((b) => b.tipo === "socio" && !b.bloqueada).map((b) => b.linea))], // las de sus filas bloqueadas, según lo que falte: planificar
  }));
  // La base rechazaría el segundo a mitad de la carga, y dos homónimos no se distinguen de lo ya cargado.
  for (const [d, g] of Map.groupBy(personas.filter((p) => p.documento), (p) => p.documento)) if (g.length > 1) throw new Error(`dos personas quedan con el mismo documento: filas ${listas.filter((b) => b.documento === d).map((b) => b.fila).join(", ")}`);
  const deNombre = Map.groupBy(personas.flatMap((p) => p.nombres.map((n) => [n, p.clave])), ([n]) => n);
  for (const [n, g] of deNombre) if (g.length > 1) throw new Error(`dos personas quedan con el mismo nombre: filas ${listas.filter((b) => clave(b.nombre) === n).map((b) => b.fila).join(", ")}`);
  // Bloqueado con placa propia: su vehículo, activo y bloqueado. Sin placa, o si la tiene otro, se bloquea la persona (`sin` dice por qué).
  const bloqueados = listas.filter((b) => b.bloqueada).map(({ fila, placa, modalidad, linea, anio, aparte, movil, doble, persona, porque }) => ({ fila, placa, modalidad, linea, anio, nota: aparte, movil, doble, persona, porque,
    sin: !placa ? "no tiene placa" : duenos.some((x) => x.placa === placa) ? "su placa la usa otro" : bajas.has(placa) ? "su placa está de baja" : conCero.filter((x) => x === placa).length > 1 ? "su placa está en otra fila bloqueada" : null }));
  const vehiculos = listas.filter((b) => b.placa && !b.bloqueada).map(({ placa, modalidad, linea, anio, aparte, movil, doble, persona }) => ({ placa, modalidad, linea, anio, nota: aparte, movil, doble, persona }));
  // Sin vehículo no hay dónde guardar su observación: se avisa, no se pierde.
  const avisos = listas.filter((b) => !b.placa && !b.bloqueada && b.observacion && !/^TITULAR$/i.test(b.observacion))
    .map((b) => ({ fila: b.fila, codigo: b.codigo, nombre: b.nombre, linea: b.linea ?? "", observacion: b.observacion, motivo: "Se carga, pero sin vehículo no se guarda su observación" }));
  const conVehiculo = new Set([...vehiculos, ...bloqueados.filter((b) => !b.sin)].map((v) => v.persona));
  const socio = new Set(listas.filter((b) => b.tipo === "socio").map((b) => b.persona));
  return { personas, vehiculos, bloqueados, inactivos, bajas, bajasSinFila: [...bajas.keys()].filter((x) => !conBaja.has(x)), enDuda, avisos, sinVehiculo: personas.filter((p) => socio.has(p.clave) && !conVehiculo.has(p.clave)).length, dudas: dudas.sort((a, b) => a.fila - b.fila) };
}

// Qué falta en el sistema. Lo que ya está no se toca, tampoco lo que después se dio de baja o cambió de placa o de titular: se informa en `choques`.
// `exentar`: { gestion, desde } o null. Solo exime a los vehículos que cargó este programa (los que empiezan en `desde`).
// `tope`: hasta ese día llegan los vehículos que este programa cargó antes como historial (duran un solo día): esos se reactivan.
// `hay.bloqueos`: los de las personas de filas bloqueadas, vigentes y levantados. Con uno, la fila ya está hecha y no se vuelve a tocar.
// `corte`: la fecha de la lista. Lo que en el sistema rige desde después lo puso una persona.
export function planificar(datos, hay, exentar, tope, corte = exentar?.desde) {
  const choques = [];
  const choque = (que, motivo) => choques.push({ que, motivo });
  const porDoc = new Map(hay.personas.filter((p) => p.documento).map((p) => [p.documento, p]));
  const porNombre = Map.groupBy(hay.personas, (p) => clave(p.nombre));
  // Las que este programa abrió el 25-dic a quienes tenían «0», y después cerró, duran un solo día: se vuelven a abrir si entra un vehículo suyo en esa línea.
  const cerradaAqui = (a) => a.vigente_hasta === a.vigente_desde && a.vigente_desde === exentar?.desde;
  const deLinea = (a) => `${a.persona_id}/${a.linea_codigo}`;
  const afiliadas = new Set(hay.afiliaciones.filter((a) => !cerradaAqui(a)).map(deLinea)); // también las cerradas: una baja no se reabre
  const cerradas = new Set(hay.afiliaciones.filter(cerradaAqui).map(deLinea)), reabiertas = new Set();
  const vehiculoDe = new Map(hay.vehiculos.map((v) => [v.id, v]));
  const historico = (h) => h.vigente_hasta === h.vigente_desde && h.vigente_desde <= tope;
  const placas = new Map(hay.placas.filter((h) => !historico(h)).map((h) => [h.valor, { ...vehiculoDe.get(h.vehiculo_id), desde: h.vigente_desde }])); // con las anteriores
  const titulares = Map.groupBy(hay.titulares, (h) => h.vehiculo_id);
  // Quiénes tuvieron esa placa: el del «(0)» y su comprador son dos personas aunque se parezcan.
  const tuvieron = (placa) => hay.placas.filter((h) => h.valor === placa).flatMap((h) => (titulares.get(h.vehiculo_id) ?? []).map((t) => t.persona_id));
  const previas = new Set(hay.previas.filter((h) => h.gestion === exentar?.gestion).map((h) => h.vehiculo_id));
  const ids = new Map(), usados = new Set(), unidas = [];
  const enLista = new Set([...datos.vehiculos.map((v) => v.placa), ...datos.bloqueados.map((b) => b.placa), ...datos.bajas.keys()]); // lo que se da de baja no se confunde con otro suyo
  const personas = [], vehiculos = [], exentos = [], reactivar = [], actualizar = [], completar = [], cambian = [];
  const sinTitular = "No se carga porque no se cargó su titular";
  const historica = new Map([...Map.groupBy(hay.placas, (h) => h.vehiculo_id)].map(([id, l]) => [id, l.every(historico)]));
  // Qué le falta a una fila bloqueada, con la persona que ya está en el sistema (`pid`) o sin ella.
  const estado = (b, pid) => {
    const actual = hay.vehiculos.find((v) => v.placa_actual === b.placa);
    const mios = b.sin || !pid ? [] : hay.placas.filter((h) => h.valor === b.placa && (titulares.get(h.vehiculo_id) ?? []).some((t) => t.persona_id === pid)).map((h) => h.vehiculo_id);
    const suyo = !b.sin && pid && actual?.titular_id === pid ? actual : null;
    // La base no admite una placa en dos vehículos a la vez: la de otro, hoy o después de la fecha de la lista, no se le puede registrar.
    const tomada = (h) => h.valor === b.placa && (h.vigente_hasta ?? "9999") >= corte;
    const deOtro = !suyo && b.placa && ((actual && !mios.includes(actual.id)) || hay.placas.some((h) => tomada(h) && !mios.includes(h.vehiculo_id)));
    const sin = b.sin ?? (deOtro ? "en el sistema su placa es de otro" : null);
    const suyos = hay.bloqueos?.filter((x) => x.persona_id === pid) ?? [];
    const hecho = (l) => ({ hecho: l.every((x) => x.levantado) ? "lo desbloqueó Contabilidad: no se toca" : "ya está bloqueado" });
    // La lista da la placa a otro y en el sistema el vehículo sigue siendo suyo: el bloqueo de persona no lo alcanzaría.
    if (b.sin && b.sin !== "su placa está de baja" && b.placa && pid && actual?.titular_id === pid) {
      const deEse = suyos.filter((x) => x.vehiculo_id === actual.id);
      return deEse.length ? hecho(deEse) : { choque: "En el sistema sigue a su nombre y la lista da la placa a otro: aclararlo y bloquearlo por pantalla" };
    }
    const sobre = sin ? [null] : [...mios, ...(suyo ? [suyo.id] : [])];
    const previos = suyos.filter((x) => sobre.includes(x.vehiculo_id));
    if (previos.length) return { ...hecho(previos), suyo };
    if (suyos.some((x) => x.levantado && (x.vehiculo_id === null) !== Boolean(sin))) return { choque: "Contabilidad ya la desbloqueó: decidir por pantalla" };
    if (sin) return { sin };
    if (suyo) return { suyo };
    if (mios.length) {
      const viejo = !hay.placas.some(tomada) && mios.find((id) => historica.get(id) && !hay.vehiculos.find((v) => v.id === id)?.placa_actual);
      return viejo ? { viejo: vehiculoDe.get(viejo) } : { choque: "En el sistema ese vehículo se dio de baja o cambió de titular: si sigue, reactivarlo por pantalla" };
    }
    const otra = pid && hay.vehiculos.find((x) => x.titular_id === pid && x.placa_actual && !enLista.has(x.placa_actual));
    return otra ? { choque: `¿Es el vehículo ${otra.placa_actual}, que su titular ya tiene en el sistema?` } : { nuevo: true };
  };
  const estados = new Map(), pendiente = (x) => x && !x.hecho && !x.choque;
  for (const p of datos.personas) {
    let ya = p.documento ? porDoc.get(p.documento) : undefined;
    if (ya && !contenido(ya.nombre, p.nombre)) { choque(p.nombre, `Su documento ya es de ${ya.nombre}`); continue; }
    if (!ya) {
      const mismos = p.nombres.flatMap((n) => porNombre.get(n) ?? []).filter((x) => !p.documento || !x.documento);
      if (mismos.length > 1) { choque(p.nombre, `Ya hay ${mismos.length} personas con ese nombre`); continue; }
      ya = mismos[0];
      if (ya && !p.documento && datos.bloqueados.some((b) => b.persona === p.clave)) unidas.push([p.nombre, ya.nombre, ya.documento]);
      const otraParte = new Set([...datos.bloqueados, ...datos.vehiculos.filter((v) => hay.placas.some((h) => h.valor === v.placa && historico(h)))].filter((b) => b.persona === p.clave && b.placa).flatMap((b) => tuvieron(b.placa)));
      // Y quien figura con «(0)» en la placa que la lista le da: aunque se bloqueara solo a la persona, son dos.
      const venden = datos.personas.filter((q) => q.clave !== p.clave && datos.bloqueados.some((b) => b.persona === q.clave && datos.vehiculos.some((v) => v.persona === p.clave && v.placa === b.placa)));
      for (const x of hay.personas) if (venden.some((q) => (q.documento && q.documento === x.documento) || q.nombres.includes(clave(x.nombre)))) otraParte.add(x.id);
      const otro = !ya && !p.clave.startsWith("X:") && hay.personas.find((x) => !otraParte.has(x.id) && (dudosos(x, p) || desordenada(x.nombre) === desordenada(p.nombre)));
      if (otro) { choque(p.nombre, `¿Es la misma persona que ${otro.nombre}, que ya está en el sistema?`); continue; }
    }
    if (ya && usados.has(ya.id)) { choque(p.nombre, `Otra persona de la lista ya corresponde a ${ya.nombre}`); continue; }
    if (ya) usados.add(ya.id);
    // Su vehículo ya está a nombre de alguien más: crear a la persona podría duplicarla con otro nombre.
    const ajena = !ya && datos.vehiculos.find((v) => v.persona === p.clave && placas.has(v.placa));
    if (ajena) { choque(p.nombre, `Su placa ${ajena.placa} ya está en el sistema con ${placas.get(ajena.placa).titular_nombre ?? "otro titular"}`); continue; }
    if (ya) ids.set(p.clave, ya.id);
    const bloqueadas = datos.bloqueados.filter((b) => b.persona === p.clave);
    for (const b of bloqueadas) estados.set(b, estado(b, ya?.id));
    const porBloqueo = new Set(bloqueadas.filter((b) => pendiente(estados.get(b))).map((b) => b.linea));
    const lineas = [...new Set([...p.lineas, ...porBloqueo])].filter((l) => {
      const k = `${ya?.id}/${l}`;
      if (afiliadas.has(k)) {
        if (porBloqueo.has(l) && !hay.afiliaciones.some((a) => deLinea(a) === k && !a.vigente_hasta)) choque(p.nombre, `Su afiliación a ${l} está cerrada: si sigue, afiliarlo por pantalla`);
        return false;
      }
      if (!cerradas.has(k)) return true;
      if (porBloqueo.has(l) || datos.vehiculos.some((v) => v.persona === p.clave && v.linea === l && !placas.has(v.placa))) return reabiertas.add(k);
      choque(p.nombre, `En la lista está activo y en el sistema su afiliación a ${l} está cerrada: si sigue, afiliarlo por pantalla`);
      return false;
    });
    if (!ya || lineas.length) personas.push({ ...p, id: ya?.id ?? null, lineas });
  }
  // Un «0» en duda no se toca: se avisa si ya entró como socio.
  for (const d of datos.enDuda.filter((x) => x.cero)) {
    const ya = (d.documento && porDoc.get(d.documento)) || (porNombre.get(clave(d.nombre)) ?? [])[0];
    if (ya && !usados.has(ya.id) && hay.afiliaciones.some((a) => a.persona_id === ya.id && !a.vigente_hasta)) choque(d.nombre, "Su fila con «0» está en duda y en el sistema sigue como socio: aclararla");
  }
  // Lo decidido a mano no se frena, pero se muestra a quién se parece: cargada una persona dos veces, no se borra.
  const parecidas = personas.filter((p) => !p.id && p.clave.startsWith("X:")).flatMap((p) => [...hay.personas, ...datos.personas.filter((x) => x.clave !== p.clave)].filter((x) => dudosos(x, p)).map((x) => [p.nombre, x.nombre]));
  const cargables = new Set([...ids.keys(), ...personas.map((p) => p.clave)]);
  for (const v of datos.vehiculos) {
    if (!cargables.has(v.persona)) { choque(v.placa, "No se carga porque no se cargó su titular"); continue; }
    const ya = placas.get(v.placa);
    // Su titular tiene en el sistema un vehículo que no está en la lista: puede ser este mismo con la placa corregida.
    const otra = !ya && ids.has(v.persona) && hay.vehiculos.find((x) => x.titular_id === ids.get(v.persona) && x.placa_actual && !enLista.has(x.placa_actual));
    if (otra) choque(v.placa, `¿Es el vehículo ${otra.placa_actual}, que su titular ya tiene en el sistema?`);
    else if (!ya) vehiculos.push(v);
    else if (ya.placa_actual !== v.placa || ya.titular_id !== ids.get(v.persona)) choque(v.placa, `En el sistema cambió: ${ya.placa_actual ? `placa ${ya.placa_actual}, ${ya.titular_nombre ?? "sin titular"}` : "está de baja"}`);
    else {
      if (exentar && ya.desde === exentar.desde && !previas.has(ya.id)) exentos.push(ya.id);
      // Una versión anterior leyó «M-104» como radiomóvil. Solo se corrige eso: otra diferencia la pudo poner una persona.
      if (exentar && ya.desde === exentar.desde && ya.modalidad === "radio_movil" && v.modalidad === "camioneta") cambian.push({ ...ya, modalidad: v.modalidad, linea: v.linea });
      // Cargado antes de que existieran los campos: se pasa lo que la nota trae tal como lo escribía este programa, si el campo sigue vacío.
      const partes = (ya.nota ?? "").split(" · ");
      const movil = v.movil && ya.modalidad === "radio_movil" && !ya.nro_movil && partes.includes(textoMovil(v.movil)) ? v.movil : null;
      const doble = v.doble && !ya.es_doble && partes.some(esDoble);
      if (movil || doble) completar.push({ id: ya.id, movil, doble, partes });
    }
  }
  // Los inactivos no se cargan ni se borran: los que ya están en el sistema se listan para que decida el CTO.
  const nombreDeId = new Map(hay.personas.map((p) => [p.id, p.nombre]));
  const inactivos = datos.inactivos.flatMap((x) => {
    const persona = (x.documento && porDoc.get(x.documento)) || (porNombre.get(clave(x.nombre)) ?? [])[0];
    const vehs = x.placa ? hay.placas.filter((h) => h.valor === x.placa && (titulares.get(h.vehiculo_id) ?? []).some((t) => contenido(nombreDeId.get(t.persona_id) ?? "", x.nombre))) : [];
    const que = [];
    if (vehs.length) que.push(vehs.some((h) => vehiculoDe.get(h.vehiculo_id)?.placa_actual) ? "vehículo activo" : "vehículo de baja");
    if (persona && !usados.has(persona.id)) que.push("persona");
    if (persona && hay.afiliaciones.some((a) => a.persona_id === persona.id && a.linea_codigo === x.linea && !a.vigente_hasta) && !datos.personas.some((p) => ids.get(p.clave) === persona.id && p.lineas.includes(x.linea))) que.push("afiliación abierta");
    return que.length ? [{ fila: x.fila, nombre: x.nombre, placa: x.placa ?? "", que: que.join(", ") }] : [];
  });
  // Los bloqueados van después de los activos. El bloqueo de la persona es uno: junta los motivos de sus filas.
  const bloqueos = new Map(), filasCero = [];
  for (const b of datos.bloqueados) {
    const x = estados.get(b), anota = (hace) => filasCero.push({ fila: b.fila, hace, motivo: b.porque });
    if (!x || x.choque) {
      anota(`no se carga: ${x?.choque ?? sinTitular}`);
      choque(b.placa ?? `fila ${b.fila}`, x?.choque ?? sinTitular);
      continue;
    }
    const exentarlo = (v) => { if (exentar && placas.get(b.placa)?.desde === exentar.desde && !previas.has(v.id)) exentos.push(v.id); };
    const conNotaVieja = (v) => { if (CODIGO_0.test(v.nota ?? "")) actualizar.push({ id: v.id, modalidad: b.modalidad, linea: b.linea, nota: b.nota ?? "", doble: b.doble, movil: b.movil }); };
    // El bloqueo se escribe apenas existe el vehículo: cortada ahí, su exención y su nota todavía faltan.
    if (x.suyo) { exentarlo(x.suyo); conNotaVieja(x.suyo); }
    if (x.hecho) { anota(x.hecho); continue; }
    const vid = x.suyo?.id ?? x.viejo?.id ?? null;
    if (x.viejo) { reactivar.push({ id: vid, persona: b.persona, placa: b.placa, exentar: !previas.has(vid) }); conNotaVieja(x.viejo); }
    if (x.nuevo) vehiculos.push({ placa: b.placa, modalidad: b.modalidad, linea: b.linea, anio: b.anio, nota: b.nota, movil: b.movil, doble: b.doble, persona: b.persona });
    const k = x.sin ? b.persona : `${b.persona}/${b.placa}`, ya = bloqueos.get(k);
    if (ya) ya.motivo = [...new Set([ya.motivo, b.porque])].join(" · ").slice(0, 300);
    else bloqueos.set(k, { persona: b.persona, vehiculo: vid, placa: x.sin ? null : b.placa, motivo: b.porque });
    anota([!ids.has(b.persona) && "crea a la persona", x.nuevo && "registra su vehículo", x.viejo && "reactiva su vehículo",
      x.sin ? `bloquea a la persona, sin vehículo (${x.sin})` : "bloquea el vehículo"].filter(Boolean).join("; "));
  }
  // Un vehículo que se registra ahora a quien ya tiene bloqueada la persona nace bloqueado: se avisa.
  const quedanBloqueados = vehiculos.filter((v) => (hay.bloqueos ?? []).some((x) => !x.levantado && x.vehiculo_id === null && x.persona_id === ids.get(v.persona))).map((v) => v.placa);
  // Quien se queda sin vehículo en esa línea, y tampoco tiene otra fila de ella en la lista, deja de estar afiliado a ella. Lo demás de la persona no cambia.
  // Una baja ya aplicada no se repite: si Contabilidad lo reactivó, lo transfirió o le puso la placa después de la fecha de la lista, lo decide ella.
  const cambioDespues = new Set([...hay.placas, ...hay.titulares].filter((h) => !h.vigente_hasta && h.vigente_desde > corte).map((h) => h.vehiculo_id));
  const posterior = (v) => cambioDespues.has(v.id);
  for (const v of hay.vehiculos.filter((v) => datos.bajas.has(v.placa_actual) && posterior(v))) choque(v.placa_actual, "Está en las bajas y en el sistema se reactivó, se transfirió o cambió de placa después de la lista: si ya no trabaja, darlo de baja por pantalla");
  const seVa = (v) => datos.bajas.has(v.placa_actual) && !posterior(v), decidida = (v) => Boolean(datos.bajas.get(v.placa_actual)), cambia = new Set(cambian.map((c) => c.id));
  const bajas = hay.vehiculos.filter(seVa);
  const codigoDe = new Map(hay.lineas.map((l) => [l.id, l.codigo]));
  const sigue = new Set([...hay.vehiculos.filter((v) => v.placa_actual && !seVa(v) && !cambia.has(v.id)).map((v) => `${v.titular_id}/${codigoDe.get(v.linea_id)}`), ...datos.personas.flatMap((p) => p.lineas.map((l) => `${ids.get(p.clave)}/${l}`)), ...datos.bloqueados.map((b) => `${ids.get(b.persona)}/${b.linea}`)]);
  const seVan = new Set([...bajas, ...cambian].map((v) => `${v.titular_id}/${codigoDe.get(v.linea_id)}`));
  const nombreDe = new Map(hay.personas.map((p) => [p.id, p])), delCambio = new Set(cambian.map((v) => `${v.titular_id}/${codigoDe.get(v.linea_id)}`));
  const desafiliar = hay.afiliaciones.filter((a) => {
    if (a.vigente_hasta || !seVan.has(deLinea(a)) || sigue.has(deLinea(a))) return false;
    const suya = nombreDe.get(a.persona_id);
    if (!datos.enDuda.some((d) => !d.cero && ((d.documento && d.documento === suya.documento) || dudosos(d, suya)))) return true;
    choque(suya.nombre, "Se queda sin vehículo en su línea y tiene otra fila en duda: sigue afiliado hasta aclararla");
    return false;
  }).map((a) => ({ id: a.id, desde: a.vigente_desde, nombre: nombreDe.get(a.persona_id).nombre, linea: a.linea_codigo, cambio: delCambio.has(deLinea(a)), decidida: bajas.some((v) => decidida(v) && `${v.titular_id}/${codigoDe.get(v.linea_id)}` === deLinea(a)) }));
  // El número no se repite entre vehículos activos: si dos lo piden, o uno ya lo tiene, no se pone y queda en la nota.
  const usos = new Map();
  for (const x of [...vehiculos, ...actualizar, ...completar, ...hay.vehiculos.map((v) => ({ movil: v.baja_fecha || seVa(v) || cambia.has(v.id) ? null : v.nro_movil }))]) if (x.movil) usos.set(x.movil, (usos.get(x.movil) ?? 0) + 1);
  const repetido = (x) => Boolean(x.movil) && usos.get(x.movil) > 1;
  const repetidos = [...vehiculos, ...actualizar, ...completar].filter(repetido).length;
  const sinRepetir = (v) => (repetido(v) ? { ...v, movil: null, nota: [textoMovil(v.movil), v.nota].filter(Boolean).join(" · ").slice(0, 500) } : v);
  const nuevos = vehiculos.map(sinRepetir);
  const completos = completar.map(({ id, movil, doble, partes }) => {
    const pone = repetido({ movil }) ? null : movil;
    return { id, movil: pone, doble, nota: partes.filter((p) => !(pone && p === textoMovil(pone)) && !(doble && esDoble(p))).join(" · ") };
  }).filter((x) => x.movil || x.doble);
  const usadas = new Set([...personas.flatMap((p) => p.lineas), ...vehiculos.map((v) => v.linea), ...actualizar.map((v) => v.linea)]);
  const codigos = new Set(hay.lineas.map((l) => l.codigo));
  return { unidas, placaDe: new Map(hay.vehiculos.map((v) => [v.id, v.placa_actual])), lineas: [...usadas].filter((l) => !codigos.has(l)), personas, vehiculos: nuevos, reactivar, actualizar: actualizar.map(sinRepetir), bloqueos: [...bloqueos.values()], filasCero, inactivos, quedanBloqueados, bajas: bajas.map((v) => ({ id: v.id, placa: v.placa_actual, titular: v.titular_nombre, decidida: decidida(v) })), parecidas, desafiliar, cambian: cambian.map(({ id, modalidad, linea, nota, placa_actual, titular_nombre }) => ({ id, modalidad, linea, placa: placa_actual, titular: titular_nombre, nota: nota?.replace(/^Móvil (\d+)/, "Camioneta M-$1") ?? null })), reabiertas, exentos, ids, choques, completar: completos, repetidos };
}
