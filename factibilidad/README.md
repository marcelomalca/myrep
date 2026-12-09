# Factibilidad de un análisis causal distrital con la ENAHO

Pregunta: ¿se puede estimar el efecto del precio internacional del oro sobre los
distritos con yacimientos de oro usando la ENAHO, que solo es representativa a
nivel departamental?

Esta carpeta arma una base distrito-año con **solo** la exposición al oro y dos
resultados de la ENAHO, y la usa para diagnosticar cobertura, precisión y
potencia estadística. **No estima efectos**: las estimaciones puntuales no se
guardan ni se imprimen (decisión F7).

## Archivos

| Archivo | Contenido |
|---|---|
| `funciones.R` | Constantes, agrupación de sectores y errores estándar según el diseño muestral |
| `01_base.R` | Construye la base distrito-año y la tabla de exposición |
| `02_diagnostico.R` | Tablas `t1`–`t8` y gráficos `g1`–`g4` en `resultados/` |
| `04_factibilidad_espacial.R` | Tablas `t13`–`t18`: coordenadas y centros poblados del módulo 100 en 2014–2025, minas previas a 2014 según la fecha de campo, gradiente del empleo minero, muestra cerca y lejos de minas de oro y EMD del modelo espacial. Descarga el módulo 100 y el IPC de EE.UU. a `cache/` |
| `03_exploracion.R` | Tablas `t9`–`t12`: preguntas de institucionalidad del módulo 85 (disponibilidad, muestra y EMD) y hogares según su distancia a minas de oro, con las coordenadas del módulo 100. Descarga los microdatos a `cache/` (ignorada por git) |
| `documento/estrategia_metodologica.{tex,pdf}` | Estrategia metodológica, problemas de estimación y limitaciones de los datos |
| `datos_procesados/distrito_anio_factibilidad.{parquet,csv}` | 21,996 filas = 1,833 unidades distritales de 2014 × 12 años |
| `datos_procesados/distritos_exposicion.{parquet,csv}` | Una fila por unidad distrital: grupo de exposición, vecindad, número de yacimientos |

Uso, desde la raíz del repositorio (requiere dplyr, tidyr, readr, sf, arrow,
fixest y ggplot2):

```
Rscript factibilidad/01_base.R
Rscript factibilidad/02_diagnostico.R
Rscript factibilidad/03_exploracion.R
cd factibilidad/documento && latexmk -pdf estrategia_metodologica.tex
```

## Variables de la base distrito-año

| Variable | Descripción |
|---|---|
| `ubigeo_base`, `anio`, `departamento` | Unidad distrital de 2014, año y departamento |
| `grupo` | `mina_proyecto` (120), `solo_prospectos` (156), `oro_desde_2014` (82), `sin_oro` (1,475); categorías de `libro/R/comun.R` |
| `sub_control`, `vecino` | Subgrupo de los distritos sin oro, y si el distrito limita con uno con oro antes de 2014 |
| `n_yac_oro_pre2014`, `n_mina_proyecto_pre2014` | Yacimientos de oro principal registrados antes de 2014 |
| `region_natural` | Costa, sierra, selva o Lima Metropolitana (dominio más frecuente en la muestra del distrito) |
| `precio_oro_usd`, `ln_precio_oro` | Precio internacional promedio del año (USD por onza) y su logaritmo |
| `en_muestra`, `periodo`, `muestra_debil` | Si la ENAHO visitó el distrito ese año; `pre` (2014–2019) o `post` (2020–2025); muestra débil (menos de 2 conglomerados o menos de 15 hogares) |
| `n_hogares`, `n_conglomerados_hog`, `suma_factor_pob` | Muestra de hogares que sustenta las cifras de gasto |
| `gasto_real_pc`, `ee_gasto_real_pc`, `cv_gasto_real_pc` | Gasto real per cápita mensual (soles de 2025, ponderado por `factor07 × mieperho`), su error estándar y su coeficiente de variación |
| `prop_rural`, `prop_cuestionario_reducido` | Proporción de población rural y de hogares con cuestionario reducido (2020–2021) |
| `n_ocupados`, `n_conglomerados_ocu`, `n_ocupados_mineria_metalifera` | Muestra de ocupados |
| `prop_mineria_metalifera`, `ee_prop_mineria_metalifera` | Proporción de ocupados cuya actividad principal es minería metalífera (CIIU 07, incluye oro) y su error estándar |
| `prop_sector_*` | Proporción de ocupados por sector de la actividad principal: `agro` (A), `mineria` (B), `manufactura` (C), `construccion` (F), `comercio` (G), `transporte_alojamiento` (H, I), `otros_servicios` (resto). Suman 1 |

Las proporciones van de 0 a 1 y se ponderan con `fac500a`. Los distrito-años
sin muestra tienen n = 0 y resultados vacíos.

## Decisiones de construcción

- **F1. Malla completa.** Se incluyen todas las unidades de la cartografía de 2014 en todos los años, también cuando la ENAHO no visitó el distrito, para medir la cobertura.
- **F2. Grupos.** Cada grupo con oro antes de 2014 se compara por separado con `sin_oro`:
  - `mina_proyecto` frente a `sin_oro`;
  - `solo_prospectos` frente a `sin_oro`.

  `oro_desde_2014` queda en la base pero fuera de los contrastes, porque su registro puede responder al propio precio.
- **F3. Periodo posterior: 2020–2025.** El precio promedio pasa de 1,160–1,393 USD en 2014–2019 a más de 1,700 USD desde 2020. Una versión con el logaritmo del precio como intensidad continua queda pendiente.
- **F4. Muestra débil (provisional).** Menos de 2 conglomerados o menos de 15 hogares, como acordamos, hasta tener criterios mejor fundamentados.
- **F5. Sectores.** Las secciones CIIU se agrupan en 7 sectores para medir el desplazamiento entre sectores. La minería metalífera (división 07) va aparte porque es la más cercana al oro: el 78% de los ocupados de la sección B están en la clase 0729.
- **F6. Errores estándar según el diseño.**
  - Por grupo y año: estratos = departamento × `estrato`, unidades primarias = `conglome`, con estimación por dominios.
  - Dentro de un distrito-año: solo conglomerados, porque los estratos casi nunca dividen a un distrito; esto es conservador. Con un solo conglomerado no hay error estándar ni CV.
- **F7. No se miran resultados.** Los modelos de diferencias en diferencias solo se usan para obtener errores estándar y efectos mínimos detectables (EMD = 2.80 × EE: 5% de significancia y 80% de potencia).
- **F8. Especificación de referencia (A1).** Microdatos de hogares u ocupados, con:
  - efectos fijos de distrito y de departamento × año;
  - ponderación con los factores de expansión;
  - errores agrupados por distrito.

  El gasto entra en logaritmo.
- **F9. Minas previas a 2014 según la fecha de campo.** En el diseño espacial (`04`), una mina o proyecto es previo a 2014 si su `FECHA` (fecha de campo) es anterior a 2014; si falta, se usa `CREATIONDATE`. Con este criterio hay 375 minas y proyectos de oro previos a 2014, frente a 276 con la fecha de carga (`t14`). La base distrito-año (`01`) todavía usa la fecha de carga.
- **F10. Exposición fija por centro poblado.** La distancia a la mina de oro más cercana se calcula para cada punto de conglomerado y año, y se fija por centro poblado (`ubigeo` + `codccpp`) como la mediana de sus distancias. La zona minera es la más frecuente. Las coordenadas de un mismo centro poblado cambian entre años (`t13`, `t18`): sin este paso, el 2% de centros poblados que cambian de "cerca" a "lejos" introduce variación espuria en el término cerca × precio.
- **F11. Precio de la entrevista.** Promedio del precio real del oro (dólares de junio de 2019, deflactados con el IPC de EE.UU., serie CPIAUCSL de FRED) en los 12 meses previos al mes de la entrevista. La serie de precios empieza en enero de 2014, así que en 2014 la ventana es más corta. Octubre de 2025 no tiene IPC publicado y se omite de los promedios.
- **F12. Modelo espacial para los EMD.** Ocupados de 14 años o más en provincias con centros poblados cerca y lejos; `cerca × ln(precio)` con efectos fijos de centro poblado, provincia × año, área × año y año × mes (este último absorbe el efecto común del precio, que varía dentro del año); ponderación con `fac500a`; errores agrupados por zona minera (minas de oro a menos de 20 km entre sí, enlace simple). Faltan los controles de cobre y polimetálicos por su propio precio.

## Resultados del diagnóstico

### 1. Cobertura (`t1`, `t2`)

| Grupo | Distritos | Visitados alguna vez | Con muestra antes y después | ≥3 años antes y ≥3 después | Los 12 años | Antes y después sin contar años débiles |
|---|---|---|---|---|---|---|
| Mina o proyecto | 120 | 110 (92%) | 90 | 75 | 56 | 45 |
| Solo prospectos | 156 | 142 (91%) | 112 | 97 | 68 | 59 |
| Sin oro | 1,475 | 1,258 (85%) | 983 | 850 | 620 | 494 |

Cada año la ENAHO visita entre 81 y 91 distritos con mina o proyecto y entre 101
y 121 con solo prospectos.

### 2. Tamaño y precisión por distrito-año (`t3`, `t4`, `g4`)

- La mediana es de 14 hogares y 2 conglomerados por distrito-año, igual en todos los grupos.
- Alrededor del 40% de los distrito-años tiene **un solo conglomerado**, y la mitad tiene muestra débil.
- El CV del gasto solo se puede estimar en el 60% de los distrito-años. De esos, 62–69% tiene un CV de 15% o menos. En total, **solo el 38–40% de los distrito-años con muestra tiene una cifra de gasto razonablemente precisa**.
- En la minería es peor. Ningún ocupado de la muestra trabaja en minería metalífera en el 55% de los distrito-años con mina o proyecto ni en el 80% de los de solo prospectos.

**Conclusión:** las cifras distrito por distrito no sirven como unidad de análisis.

### 3. Persistencia de conglomerados (`t5`)

Entre el 80% y el 99% de los conglomerados de un distrito se repite del año
anterior. Por eso la variación dentro de un distrito refleja sobre todo las
mismas zonas, y no una rotación aleatoria. Esto es mejor de lo que yo esperaba.

**Excepción:** solo se repite el 67–69% en 2020 y el 57–61% en 2021. La
muestra cambió justo cuando empieza el periodo posterior. Hay que revisar en la
ficha técnica de la ENAHO si hubo un cambio de marco muestral.

### 4. Cifras por grupo y año (`t6`, `g1`–`g3`)

- Al agregar por grupo, la precisión es buena:
  - gasto: CV de 3.3% como máximo en mina o proyecto y de 3.1% en solo prospectos;
  - sectores grandes: CV menores a 15%.
- La minería metalífera es la excepción: CV de hasta 19% en mina o proyecto y de 41% en solo prospectos.
- Los gráficos muestran la caída de 2020 en todos los grupos y un salto del empleo agropecuario en 2020–2021, mayor en los distritos con oro (efecto del COVID).
- La participación de la minería metalífera en los distritos con mina o proyecto no muestra una tendencia visible entre 2014 y 2025. Esto es descriptivo y no causal, pero es relevante para una posible primera etapa.

### 5. Efecto mínimo detectable (`t7`)

EMD con la especificación A1, con 80% de potencia y 5% de significancia:

| Resultado | Mina o proyecto vs sin oro | Solo prospectos vs sin oro |
|---|---|---|
| Gasto real per cápita | 6.5% | 6.8% |
| Ocupados en minería metalífera | 1.6 pp (nivel previo 6.5%) | 0.7 pp (nivel previo 1.2%) |
| Agropecuario | 3.9 pp (nivel previo 33%) | 4.1 pp (49%) |
| Comercio | 2.4 pp (17%) | 2.2 pp (14%) |
| Transporte y alojamiento | 1.9 pp (13%) | 1.7 pp (11%) |
| Construcción | 1.2 pp (6.5%) | 0.9 pp (4.3%) |
| Manufactura | 1.6 pp (5.9%) | 1.3 pp (5.3%) |
| Otros servicios | 2.2 pp (17%) | 2.2 pp (15%) |

Los distritos tratados que aportan identificación (con muestra antes y después)
son 90 con mina o proyecto y 112 con solo prospectos. Son suficientes
conglomerados para agrupar errores por distrito.

**Comparación de diseños:**
- **Sin ponderar (A2):** el EMD baja, típicamente en cerca de 30% (entre 2% y 43%).
- **Diferencia larga distrital (C):** da cifras parecidas a A1.
- **Diferencia 2×2 de promedios de grupo (B):** da cifras parecidas o menores, pero su error estándar solo incluye el error muestral. Supone que no hay choques propios de cada grupo, y por eso subestima la incertidumbre. Sirve para describir, no para inferir.

### 6. Balance previo (`t8`)

| Grupo | Población rural | Distritos de la sierra | Ocupados en minería metalífera (promedio distrital) |
|---|---|---|---|
| Mina o proyecto | 65% | 69% | 8.7% |
| Solo prospectos | 73% | 80% | 2.0% |
| Sin oro | 61% | 62% | 0.8% |

Los distritos de solo prospectos son además los más pobres. Los grupos no son
comparables en niveles. El diseño de diferencias en diferencias lo tolera, pero
hace indispensable revisar las tendencias previas y comparar dentro del mismo
departamento.

## Factibilidad del diseño espacial (`04_factibilidad_espacial.R`)

- **Coordenadas (`t13`, `t18`).** Todos los hogares tienen coordenadas y código de centro poblado en 2014–2025. En 2014 son casi siempre por vivienda; de 2015 a 2023, un punto por conglomerado; en 2024–2025, un punto en el 82% de los conglomerados. Un mismo centro poblado varía en una mediana de 1.1 km entre años (4.9 km en el percentil 90).
- **Gradiente del empleo minero, 2014–2019 (`t15`).** 19.0% a 0–2.5 km, 4.2% a 2.5–5 km, 2.3% a 5–7.5 km, 1.7% a 7.5–10 km, 2.0% a 10–15 km, 1.3% a 15–20 km, 1.0% a 20–30 km, 0.7% a 30–50 km y 0.4% a más de 50 km. El exceso sobre los pueblos lejanos cae por debajo de 1 punto a partir de 15 km.
- **Muestra (`t16`).** Con un radio de 15 km: 81 provincias con centros poblados cerca y lejos, 91 zonas mineras, 96,839 ocupados cerca y 218,161 lejos; 1,784 centros poblados cerca, 1,103 de ellos observados en 2 años o más.
- **EMD (`t17`), radio de 15 km, por cada punto logarítmico del precio real:** minería metálica 3.0 pp; agro 7.8 pp; manufactura 5.1; construcción 5.2; comercio 6.9; alojamiento y restaurantes 3.8; sector público 5.7; otros 5.3; informalidad 10.2 pp; salario por hora 17%. El precio real de la entrevista sube 0.20 en logaritmos entre 2022–23 y 2024–25: para ese auge, los EMD son la quinta parte (minería 0.6 pp, agro 1.6 pp, informalidad 2.0 pp, salario 3.4%). Excluir 2020–21 casi no cambia la precisión. Con 10 km la precisión es peor; con 20 km, parecida a la de 15 km.

## Conclusión provisional

1. **Distrito por distrito: no es factible.** La mitad de los distrito-años tiene muestra débil, y la minería no aparece en la muestra en la mayoría de ellos.
2. **Comparación de grupos con microdatos y errores agrupados por distrito: estadísticamente factible** para el gasto (EMD de unos 6.5%) y para la composición sectorial (EMD de 1 a 4 puntos porcentuales).
   - Para la minería metalífera en los distritos de solo prospectos, el EMD es de cerca de la mitad del nivel previo, así que solo se detectaría un efecto grande.
   - Si estos EMD son suficientemente pequeños depende del tamaño de efecto que se considere plausible.
3. **La restricción principal es de identificación, no de tamaño de muestra.** El periodo posterior coincide con:
   - el COVID, que afectó de forma distinta a los grupos (la caída del gasto y el salto agropecuario de 2020);
   - el cambio de muestra de 2020–2021.

   Lo siguiente es un estudio de eventos con tendencias previas formales y la versión con el precio como intensidad continua.
