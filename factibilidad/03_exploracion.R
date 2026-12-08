# 03_exploracion.R
# Exploración de dos fuentes nuevas para la estrategia metodológica:
#
#   A. Módulo 85 de la ENAHO (Gobernabilidad, Democracia y Transparencia),
#      2014–2025: disponibilidad de preguntas de confianza institucional,
#      democracia y corrupción, tamaño de muestra por grupo y efecto mínimo
#      detectable (mismo diseño A1 de 02_diagnostico.R, sin estimaciones
#      puntuales).
#   B. Coordenadas del centro poblado en el módulo 100 de la ENAHO
#      (2014, 2019, 2024): hogares encuestados según su distancia a minas y
#      proyectos de oro registrados antes de 2014.
#
# Los microdatos se descargan del portal del INEI a factibilidad/cache/
# (ignorada por git) y no se modifican.
#
# Uso (desde la raíz del repositorio): Rscript factibilidad/03_exploracion.R
# Salidas: factibilidad/resultados/t9_*.csv a t12_*.csv

source("factibilidad/funciones.R")
suppressPackageStartupMessages({
  library(haven)
  library(fixest)
  library(sf)
})
setFixest_notes(FALSE)

CACHE <- "factibilidad/cache"
dir.create(CACHE, showWarnings = FALSE, recursive = TRUE)
codigos <- read_csv("enaho/datos_brutos/manifiesto_descargas.csv", show_col_types = FALSE) |>
  distinct(anio, codigo_encuesta)
url_base <- "https://proyectos.inei.gob.pe/iinei/srienaho/descarga/STATA"

descargar <- function(anio, modulo) {
  cod <- codigos$codigo_encuesta[codigos$anio == anio]
  zip <- file.path(CACHE, sprintf("%d-Modulo%s.zip", cod, modulo))
  if (!file.exists(zip)) {
    ok <- download.file(sprintf("%s/%d-Modulo%s.zip", url_base, cod, modulo), zip,
                        mode = "wb", quiet = TRUE)
    if (ok != 0) stop("No se pudo descargar ", zip)
  }
  dir <- file.path(CACHE, anio, modulo)
  if (!dir.exists(dir)) unzip(zip, exdir = dir)
  dir
}
leer <- function(f, columnas) zap_labels(zap_formats(read_dta(f, col_select = any_of(columnas))))
rellenar <- function(x, n) formatC(as.integer(x), width = n, flag = "0")

correspondencia <- read_csv("enaho/geografia/correspondencia_ubigeo.csv",
                            col_types = cols(.default = "c")) |>
  distinct(ubigeo, ubigeo_base)
a_base <- function(u) coalesce(correspondencia$ubigeo_base[match(u, correspondencia$ubigeo)], u)
expo <- arrow::read_parquet(file.path(PROCESADO, "distritos_exposicion.parquet")) |>
  select(ubigeo_base, grupo)

escribir <- function(d, nombre) {
  write_csv(d, file.path(RESULTADOS, paste0(nombre, ".csv")), na = "")
  cat("\n=== ", nombre, " ===\n", sep = "")
  print(as.data.frame(d), digits = 3, row.names = FALSE)
}

# ---------------------------------------------------------------------------
# A. Módulo 85
# ---------------------------------------------------------------------------
# Indicadores (1 = sí). En confianza, "suficiente" o "bastante" = 1; "nada",
# "poco" y "no sabe" = 0. En democracia, "no sabe" = 0.
vars85 <- c("conglome", "vivienda", "hogar", "codperso", "ubigeo", "estrato",
            "p1_04", "p1_05", "p1_08", "p1_06", "p1_09", "p2_1_01", "p7", "p9",
            "p2b_01", "p2c_01", "p2f_01", "facgob07", "famiegob07")
m85 <- bind_rows(lapply(ANIOS, function(a) {
  f <- list.files(descargar(a, "85"), "enaho01b-.*-1\\.dta$", recursive = TRUE,
                  full.names = TRUE, ignore.case = TRUE)
  stopifnot(length(f) == 1)
  d <- leer(f, vars85)
  faltan <- setdiff(c("p2b_01", "p2c_01", "p2f_01"), names(d))
  for (v in faltan) d[[v]] <- NA_real_
  d |> mutate(anio = a,
              factor = if ("famiegob07" %in% names(d)) famiegob07 else facgob07) |>
    select(-any_of(c("facgob07", "famiegob07")))
})) |>
  mutate(conglome = rellenar(conglome, 6), ubigeo = rellenar(ubigeo, 6),
         ubigeo_base = a_base(ubigeo), departamento = substr(ubigeo_base, 1, 2),
         dpto = substr(ubigeo, 1, 2), estrato_dis = paste(dpto, estrato),
         post = anio >= 2020) |>
  filter(!is.na(factor), !is.na(p1_05)) |>
  left_join(expo, by = "ubigeo_base") |>
  mutate(
    confia_muni_distrital = as.integer(p1_05 %in% 3:4),
    confia_muni_provincial = as.integer(p1_04 %in% 3:4),
    confia_gob_regional = as.integer(p1_08 %in% 3:4),
    confia_pnp = as.integer(p1_06 %in% 3:4),
    confia_poder_judicial = as.integer(p1_09 %in% 3:4),
    corrupcion_problema = as.integer(p2_1_01 %in% 1),
    democracia_funciona = as.integer(p7 %in% 3:4),
    prefiere_democracia = as.integer(p9 %in% 1),
    tramite_muni_distrital = ifelse(is.na(p2b_01), NA, as.integer(p2b_01 == 1)),
    # Experiencia de soborno en la municipalidad distrital, entre quienes
    # hicieron trámites ahí: le pidieron (dio o no) o dio voluntariamente
    soborno_muni_distrital = ifelse(p2b_01 %in% 1 & !is.na(p2c_01),
                                    as.integer(p2c_01 %in% 1:3), NA)
  )
stopifnot(!anyNA(m85$grupo))

ind85 <- c("confia_muni_distrital", "confia_muni_provincial", "confia_gob_regional",
           "confia_pnp", "confia_poder_judicial", "corrupcion_problema",
           "democracia_funciona", "prefiere_democracia", "tramite_muni_distrital",
           "soborno_muni_distrital")

# Disponibilidad por año: observaciones con dato
disp <- m85 |>
  group_by(anio) |>
  summarise(personas = n(), across(all_of(ind85), ~ sum(!is.na(.x)), .names = "{.col}"),
            .groups = "drop")
escribir(disp, "t9_modulo85_observaciones_por_anio")

# Muestra por grupo y año (promedio anual)
muestra85 <- m85 |>
  filter(grupo %in% c("mina_proyecto", "solo_prospectos", "sin_oro")) |>
  group_by(grupo, anio) |>
  summarise(personas = n(), tramite = sum(tramite_muni_distrital %in% 1),
            soborno = sum(soborno_muni_distrital %in% 1), .groups = "drop") |>
  group_by(grupo) |>
  summarise(personas_por_anio = mean(personas),
            con_tramite_muni_por_anio = mean(tramite[anio %in% unique(m85$anio[!is.na(m85$p2b_01)])]),
            reportan_soborno_por_anio = mean(soborno[anio %in% unique(m85$anio[!is.na(m85$p2b_01)])]),
            .groups = "drop")
escribir(muestra85, "t10_modulo85_muestra_por_grupo")

# Efecto mínimo detectable, diseño A1 (sin estimaciones puntuales)
Z <- qnorm(0.975) + qnorm(0.80)
emd85 <- bind_rows(lapply(setdiff(ind85, "soborno_muni_distrital"), function(v)
  bind_rows(lapply(c("mina_proyecto", "solo_prospectos"), function(g) {
    d <- m85 |> filter(grupo %in% c(g, "sin_oro"), !is.na(.data[[v]])) |>
      mutate(y = .data[[v]], trat_post = as.integer(grupo == g) * as.integer(post))
    if (length(unique(d$anio[d$post])) == 0 || length(unique(d$anio[!d$post])) == 0)
      return(NULL)
    m <- feols(y ~ trat_post | ubigeo_base + departamento^anio, data = d,
               weights = ~factor, cluster = ~ubigeo_base)
    nivel <- d |> filter(grupo == g, !post) |> summarise(n = 100 * media_pond(y, factor))
    tibble(variable = v, contraste = g, anios = paste(range(d$anio), collapse = "–"),
           ee = se(m)[[1]], emd_pp = 100 * Z * se(m)[[1]], nivel_pre_tratados = nivel$n)
  }))))
escribir(emd85, "t11_modulo85_efecto_minimo_detectable")

# ---------------------------------------------------------------------------
# B. Coordenadas del centro poblado y distancia a minas de oro
# ---------------------------------------------------------------------------
minas <- read_csv("datos/yacimientos_oro_principal_pre2014.csv",
                  col_types = cols(.default = "c"), show_col_types = FALSE) |>
  filter(COD_TIPO %in% c("Mina", "Proyecto")) |>
  mutate(lat = as.numeric(LATITUD), lon = as.numeric(LONGITUD)) |>
  filter(!is.na(lat), !is.na(lon)) |>
  st_as_sf(coords = c("lon", "lat"), crs = 4326)
cat("\nMinas y proyectos de oro antes de 2014 con coordenadas:", nrow(minas), "\n")

sf_use_s2(TRUE)
cortes <- c(0, 5, 10, 20, 50, Inf)
dist <- bind_rows(lapply(c(2014, 2019, 2024), function(a) {
  f <- list.files(descargar(a, "01"), "enaho01-.*-100\\.dta$", recursive = TRUE,
                  full.names = TRUE, ignore.case = TRUE)
  v <- leer(f, c("conglome", "ubigeo", "codccpp", "latitud", "longitud", "result", "factor07")) |>
    filter(result %in% 1:2, !is.na(latitud), !is.na(longitud))
  pts <- st_as_sf(v, coords = c("longitud", "latitud"), crs = 4326, remove = FALSE)
  cerca <- st_nearest_feature(pts, minas)
  km <- as.numeric(st_distance(pts, minas[cerca, ], by_element = TRUE)) / 1000
  tibble(anio = a, conglome = v$conglome, ccpp = paste(v$ubigeo, v$codccpp), km = km)
}))
tabla_dist <- dist |>
  mutate(rango_km = cut(km, cortes, right = FALSE,
                        labels = c("0–5", "5–10", "10–20", "20–50", "50 o más"))) |>
  group_by(anio, rango_km) |>
  summarise(hogares = n(), conglomerados = n_distinct(conglome),
            centros_poblados = n_distinct(ccpp), .groups = "drop")
escribir(tabla_dist, "t12_hogares_por_distancia_a_minas_de_oro")

cat("\nListo.\n")
