import { cuadro, moneda, type Estado } from "@/lib/conciliacion-banco";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { formatearFecha } from "@/lib/buscar";

// saldo en centavos; null mientras no se escribe el del extracto.
export function Cuadro({ e, corte, saldo }: { e: Pick<Estado, "saldo_libros" | "total_banco" | "total_libros"> & { caja: Pick<Estado["caja"], "moneda"> }; corte: string; saldo: number | null }) {
  const k = cuadro(e, (saldo ?? 0) / 100);
  const fila = (t: string, n: number | null, tot = false) => <tr className={tot ? "tot" : undefined}><th scope="row">{t}</th><td className="num">{n === null ? "—" : formatearMonto(n)}</td></tr>;
  return (
    <table className="rep-tbl bco-cuadro">
      <caption className="sr">Comparación de saldos al {formatearFecha(corte)}, en {moneda(e.caja.moneda)}</caption>
      <tbody>
        {fila("Saldo según los libros", aCentavos(e.saldo_libros))}
        {fila("Más lo del banco que falta en los libros", aCentavos(e.total_banco))}
        {fila("Libros ajustado", k.libros, true)}
        {fila("Saldo según el extracto", saldo)}
        {fila("Más lo de los libros que falta en el banco", aCentavos(e.total_libros))}
        {fila("Banco ajustado", saldo === null ? null : k.banco, true)}
        {fila("Diferencia", saldo === null ? null : k.diferencia, true)}
      </tbody>
    </table>
  );
}
