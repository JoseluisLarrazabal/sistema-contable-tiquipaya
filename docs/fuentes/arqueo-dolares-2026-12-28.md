# Arqueo de dólares y nombre de la caja en dólares (28-dic-2026)

**Quién:** Anett, en el PR #165; aprobado por el CTO el mismo día. Reemplaza el conteo de dólares aparte de las cajas en bolivianos (migración `20270208300000`).

1. Las cajas en bolivianos ya no cuentan dólares en el arqueo. Los dólares se cuentan solo en la caja en dólares.
2. Esa caja se llama «Caja general M/E» (antes «Caja moneda extranjera M/E»), y también su cuenta, `1110106`.

**Qué se construyó:** migración `20270210700000`. Los conteos guardados antes conservan sus dólares. En producción no había ninguno.

**Falta en producción:** la caja en dólares no existe todavía; solo está su cuenta. Hasta crearla en Configuración, «Cajas y bancos», y asignarla a quien cobra, no hay dónde contar dólares.

**Del PR #165 no se unió nada más:** cambia migraciones ya aplicadas en producción, algo que no tiene efecto allá y descuadra la base local, y trae archivos de una versión anterior.
