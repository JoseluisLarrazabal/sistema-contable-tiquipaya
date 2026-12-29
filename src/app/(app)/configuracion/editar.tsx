import Link from "next/link";

// «Editar» de cajas, cuentas de banco, líneas y fondos: ?editar=<código> rellena el formulario de arriba. Guarda la misma RPC (por código).
export function Editar({ ruta, codigo, nombre }: { ruta: string; codigo: string; nombre: string }) {
  return <Link href={`${ruta}?editar=${encodeURIComponent(codigo)}#editar`} className="btn">Editar<span className="sr-only"> {nombre}</span></Link>;
}

export function Editando({ ruta, que, nombre }: { ruta: string; que: string; nombre: string }) {
  return (
    <>
      <h2 className="sec">Editar {que} «{nombre}»</h2>
      <p><Link href={ruta} className="btn">Dejar de editar</Link></p>
    </>
  );
}

// Lo que no cambia se muestra, pero se envía igual.
export function Fijo({ etiqueta, name, valor, texto = valor }: { etiqueta: string; name: string; valor: string; texto?: string }) {
  return (
    <div className="field"><span className="etq-campo">{etiqueta}</span><input type="hidden" name={name} value={valor} /><p className="cfg-codigo"><b>{texto}</b></p></div>
  );
}
