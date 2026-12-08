# 01_base.R
# Base de análisis distrito-año (ubigeo_base × año, 2014–2025) para evaluar la
# factibilidad de un análisis causal con la ENAHO a nivel distrital.
#
# Contiene solo:
#   - la exposición al oro (grupos de libro/R/comun.R) y el precio del oro;
#   - dos resultados de la ENAHO: gasto real per cápita del hogar y sector de
#     la actividad principal de los ocupados (con la minería metalífera aparte);
#   - el tamaño de muestra que sustenta cada cifra (hogares, ocupados,
#     conglomerados) y su error estándar.
#
# La malla es completa: todas las unidades de la cartografía de 2014 en todos
# los años, con n = 0 cuando la ENAHO no visitó el distrito (decisión F1).
#
# Uso (desde la raíz del repositorio): Rscript factibilidad/01_base.R
# Salidas: factibilidad/datos_procesados/distrito_anio_factibilidad.{parquet,csv}
#          factibilidad/datos_procesados/distritos_exposicion.{parquet,csv}

source("factibilidad/funciones.R")

# --- Exposición: se reutiliza la clasificación del libro --------------------
raiz <- getwd()
setwd("libro")
source("R/comun.R")
setwd(raiz)

codigo_grupo <- setNames(names(ETIQUETAS), ETIQUETAS)

n_yac <- pre |>
  filter(!is.na(ubigeo_base)) |>
  group_by(ubigeo_base) |>
  summarise(n_yac_oro_pre2014 = n(),
            n_mina_proyecto_pre2014 = sum(COD_TIPO %in% c("Mina", "Proyecto")),
            .groups = "drop")

expo <- unidades |>
  mutate(grupo = factor(unname(codigo_grupo[as.character(categoria)]), levels = GRUPOS),
         sub_control = as.character(sub_control)) |>
  select(ubigeo_base, departamento, grupo, sub_control, vecino) |>
  left_join(n_yac, by = "ubigeo_base") |>
  mutate(across(starts_with("n_"), ~ coalesce(.x, 0L))) |>
  arrange(ubigeo_base)

stopifnot(!anyDuplicated(expo$ubigeo_base), !anyNA(expo$grupo))

# --- Precio del oro ----------------------------------------------------------
precio <- read_csv("precio_oro/datos_procesados/precio_oro_anual.csv",
                   show_col_types = FALSE) |>
  filter(anio %in% ANIOS) |>
  transmute(anio = as.integer(anio), precio_oro_usd = precio_promedio_usd_oz,
            ln_precio_oro = log(precio_promedio_usd_oz))
stopifnot(nrow(precio) == length(ANIOS))

# --- Hogares: gasto real per cápita -----------------------------------------
hog <- arrow::read_parquet("enaho/datos_procesados/hogares.parquet",
                           col_select = c("anio", "conglome", "ubigeo_base", "area", "dominio",
                                          "factor_pob", "gasto_real_pc", "cuestionario_reducido"))

agr_hog <- hog |>
  group_by(ubigeo_base, anio) |>
  summarise(
    n_hogares = n(),
    n_conglomerados_hog = n_distinct(conglome),
    suma_factor_pob = sum(factor_pob),
    # El error estándar va antes que la media: summarise() reemplaza la columna
    ee_gasto_real_pc = ee_media_conglomerados(gasto_real_pc, factor_pob, conglome),
    gasto_real_pc = media_pond(gasto_real_pc, factor_pob),
    prop_rural = media_pond(area == 2, factor_pob),
    prop_cuestionario_reducido = mean(cuestionario_reducido),
    .groups = "drop"
  ) |>
  mutate(cv_gasto_real_pc = ee_gasto_real_pc / gasto_real_pc)

# Región natural mayoritaria de la muestra de cada distrito (todos los años)
region <- hog |>
  mutate(region_natural = case_when(dominio %in% 1:3 ~ "costa", dominio %in% 4:6 ~ "sierra",
                                    dominio == 7 ~ "selva", dominio == 8 ~ "lima_metropolitana")) |>
  count(ubigeo_base, region_natural) |>
  group_by(ubigeo_base) |>
  slice_max(n, n = 1, with_ties = FALSE) |>
  ungroup() |>
  select(ubigeo_base, region_natural)

# --- Ocupados: sector de la actividad principal -----------------------------
ocu <- arrow::read_parquet("enaho/datos_procesados/personas.parquet",
                           col_select = c("anio", "conglome", "ubigeo_base", "ocupado",
                                          "fac500a", "ciiu4_seccion", "mineria_metalifera")) |>
  filter(ocupado == 1) |>
  mutate(sector = sector_de(ciiu4_seccion))
stopifnot(!anyNA(ocu$sector), !anyNA(ocu$mineria_metalifera))

agr_ocu <- ocu |>
  group_by(ubigeo_base, anio) |>
  summarise(
    n_ocupados = n(),
    n_conglomerados_ocu = n_distinct(conglome),
    n_ocupados_mineria_metalifera = sum(mineria_metalifera),
    prop_mineria_metalifera = media_pond(mineria_metalifera, fac500a),
    ee_prop_mineria_metalifera = ee_media_conglomerados(mineria_metalifera, fac500a, conglome),
    !!!setNames(lapply(names(SECTORES), function(s)
      rlang::expr(media_pond(sector == !!s, fac500a))), paste0("prop_sector_", names(SECTORES))),
    .groups = "drop"
  )

# --- Malla completa distrito × año ------------------------------------------
base <- expo |>
  left_join(region, by = "ubigeo_base") |>
  crossing(anio = ANIOS) |>
  left_join(precio, by = "anio") |>
  left_join(agr_hog, by = c("ubigeo_base", "anio")) |>
  left_join(agr_ocu, by = c("ubigeo_base", "anio")) |>
  mutate(across(c(n_hogares, n_conglomerados_hog, n_ocupados, n_conglomerados_ocu,
                  n_ocupados_mineria_metalifera), ~ coalesce(.x, 0L)),
         en_muestra = n_hogares > 0,
         periodo = ifelse(anio %in% ANIOS_PRE, "pre", "post"),
         # Muestra débil (umbral provisional acordado, decisión F4)
         muestra_debil = en_muestra & (n_conglomerados_hog < 2 | n_hogares < 15)) |>
  relocate(anio, .after = ubigeo_base) |>
  arrange(ubigeo_base, anio)

stopifnot(!anyDuplicated(base[c("ubigeo_base", "anio")]),
          nrow(base) == nrow(expo) * length(ANIOS))

# Todas las unidades de la ENAHO deben estar en la cartografía de 2014
fuera <- setdiff(unique(agr_hog$ubigeo_base), expo$ubigeo_base)
if (length(fuera) > 0) stop("ubigeo_base de la ENAHO fuera de la cartografía: ",
                            paste(fuera, collapse = ", "))
stopifnot(sum(base$n_hogares) == nrow(hog), sum(base$n_ocupados) == nrow(ocu))

guardar(base, "distrito_anio_factibilidad")
guardar(expo |> left_join(region, by = "ubigeo_base"), "distritos_exposicion")

cat("\nUnidades por grupo:\n"); print(table(expo$grupo))
cat("\nDistrito-años con muestra por grupo:\n"); print(table(base$grupo[base$en_muestra]))
