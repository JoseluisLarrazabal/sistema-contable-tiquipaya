import Link from "next/link";
import { Icono } from "@/components/icono";
import { aCentavos, formatearBs } from "@/lib/dinero";
import type { DocInventario } from "@/lib/inventario-rpc";

export function Hecho({ doc, que, detalle, otra, otraTexto }: { doc: DocInventario; que: string; detalle: string; otra: () => void; otraTexto: string }) {
  return (
    <div className="caja cta-hecho" role="status">
      <p className={doc.anulado ? "ok-pagina avisomsg" : "ok-pagina okmsg"}>
        <Icono nombre={doc.anulado ? "triangle-alert" : "check"} />
        <span>{que} {doc.anulado ? "se registró y después se anuló" : "registrada"} por {formatearBs(aCentavos(Number(doc.importe)))}.</span>
      </p>
      <p>Documento <b className="num">{doc.referencia}</b>. {detalle}</p>
      <p><Link href="/materiales" className="btn btn-primary" autoFocus>Ver las existencias</Link>{" "}
        <button type="button" className="btn" onClick={otra}>{otraTexto}</button></p>
    </div>
  );
}
