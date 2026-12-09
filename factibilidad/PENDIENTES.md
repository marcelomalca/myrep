# Estado y pendientes (para retomar en una nueva sesión)

Rama de trabajo: `claude/libro-bases-datos`. Todo lo hecho está en `factibilidad/`.

## Hecho
- `01_base.R`, `02_diagnostico.R`: base distrito-año (exposición al oro, gasto
  real per cápita, sector de los ocupados) y diagnóstico de factibilidad
  (cobertura, precisión, EMD, balance). Ver `README.md`.
- `03_exploracion.R`: módulo 85 (confianza, democracia, corrupción; EMD) y
  coordenadas del centro poblado del módulo 100 (hogares por distancia a minas).
- `documento/estrategia_metodologica.{tex,pdf}`: estrategia preferida
  (shift-share multimetálico con microdatos + diseño espacial por distancia),
  problemas metodológicos, limitaciones, outcomes del módulo 85 y enfermedad
  holandesa.

## Conclusiones de la conversación posterior al documento
- Chávez (2023, SSRN 4364471) usa producción del MINEM de minas medianas y
  grandes + radio de 50 km. No es mejor para minería informal/ilegal: mide el
  sector formal y su tratamiento (producción) es endógeno al precio. Aportes
  útiles: radio de 50 km (ya cubierto), ENDES como fuente adicional
  (violencia, salud; verificar coordenadas) y aperturas de minas solo como
  prueba secundaria del canal formal (control: proyectos aún no abiertos).
- El precio sigue siendo la fuente principal de identificación.

## Hallazgo sobre GEOCATMIN (pendiente de corregir)
- Todos los registros vienen de un solo proyecto de INGEMMET (`CD_PROY` = PYM),
  cargados por lotes (2012 y 2021). La fecha de carga (`CREATIONDATE`) es
  administrativa, no de descubrimiento: no hay evidencia de que el precio
  induzca registros.
- Unos 140 registros de oro cargados desde 2021 tienen fecha de campo
  (`FECHA`) 2011–2013: el corte "pre-2014" por `CREATIONDATE` los clasifica mal.
  El grupo "oro desde 2014" mezcla nuevos y antiguos.
- `CATEGORIA` (MA artesanal, PM, MM, GM) existe casi solo en registros
  posteriores a 2014; útil para el contexto informal.
- La amenaza real a la exogeneidad no es precio→descubrimiento, sino la
  cobertura del inventario y la geografía (altura, lejanía, pobreza).

## Próximos pasos propuestos (esperan aprobación del usuario)
1. (Hecho en el documento) Parámetro = efecto de la exposición; marco teórico de mecanismos; orden de gravedad. Falta corregir la clasificación de la base con `FECHA`.
2. Correr pruebas: (a) registros de oro vs otros metales en el tiempo frente
   al precio; (b) predictores de la exposición condicionando en departamento y
   franja; (c) tendencias previas (estudio de eventos); (d) sensibilidad con
   `FECHA`, sin corte de fecha y solo franja; (e) cobertura del inventario por
   hoja de la carta geológica.
3. Decisiones abiertas: exposición multimetálica (precios del Banco Mundial),
   qué minas usar en anillos de distancia, datos administrativos para
   institucionalidad, y la tasa de denuncia de delincuencia con lista común.
