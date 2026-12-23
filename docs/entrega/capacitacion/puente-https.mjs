// Puente HTTPS para usar la práctica desde otra computadora de la red: las cookies de sesión son «Secure» y por http solo funcionan en esta misma máquina.
import { readFileSync } from "node:fs";
import { request } from "node:http";
import { createServer } from "node:https";

const [puerto, destino, carpeta] = process.argv.slice(2);
createServer({ key: readFileSync(`${carpeta}/clave.pem`), cert: readFileSync(`${carpeta}/cert.pem`) }, (de, para) => {
  const r = request({ host: "127.0.0.1", port: destino, path: de.url, method: de.method, headers: { ...de.headers, "x-forwarded-proto": "https" } }, (s) => {
    para.writeHead(s.statusCode, s.headers);
    s.pipe(para);
  });
  r.on("error", () => { if (!para.headersSent) para.writeHead(502); para.end("El sistema de práctica no está encendido."); });
  de.pipe(r);
}).listen(puerto);
