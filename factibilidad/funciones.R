# funciones.R
# Funciones y constantes de la carpeta factibilidad/.
# No se ejecuta solo: cada script lo carga con source("factibilidad/funciones.R").

# Textos con tildes: la sesión debe usar UTF-8 aunque el sistema no lo tenga
invisible(Sys.setlocale("LC_CTYPE", "C.UTF-8"))

suppressPackageStartupMessages({
  library(dplyr)
  library(tidyr)
  library(readr)
})

ANIOS     <- 2014:2025
ANIOS_PRE <- 2014:2019   # antes de la subida del precio de 2020 (decisión F3)
PROCESADO <- "factibilidad/datos_procesados"
RESULTADOS <- "factibilidad/resultados"
dir.create(PROCESADO, showWarnings = FALSE, recursive = TRUE)
dir.create(RESULTADOS, showWarnings = FALSE, recursive = TRUE)

# Grupos de exposición (códigos cortos de las categorías de libro/R/comun.R)
GRUPOS <- c("mina_proyecto", "solo_prospectos", "oro_desde_2014", "sin_oro")
ETIQUETAS <- c(mina_proyecto   = "Con mina o proyecto antes de 2014",
               solo_prospectos = "Solo prospectos u ocurrencias antes de 2014",
               oro_desde_2014  = "Con oro registrado solo desde 2014",
               sin_oro         = "Sin yacimientos de oro registrados")

# Sectores de la actividad principal (secciones CIIU rev. 4) agrupados para
# medir el desplazamiento entre sectores (decisión F5)
SECTORES <- c(agro = "A", mineria = "B", manufactura = "C", construccion = "F",
              comercio = "G", transporte_alojamiento = "HI", otros_servicios = "resto")
sector_de <- function(seccion) {
  case_when(
    seccion == "A" ~ "agro",
    seccion == "B" ~ "mineria",
    seccion == "C" ~ "manufactura",
    seccion == "F" ~ "construccion",
    seccion == "G" ~ "comercio",
    seccion %in% c("H", "I") ~ "transporte_alojamiento",
    !is.na(seccion) ~ "otros_servicios"
  )
}

guardar <- function(d, nombre, dir = PROCESADO) {
  arrow::write_parquet(d, file.path(dir, paste0(nombre, ".parquet")))
  write_csv(d, file.path(dir, paste0(nombre, ".csv")), na = "")
  cat("Guardado:", nombre, "(", nrow(d), "filas ×", ncol(d), "columnas )\n")
}

media_pond <- function(x, w) {
  ok <- !is.na(x) & !is.na(w)
  if (!any(ok)) return(NA_real_)
  sum(x[ok] * w[ok]) / sum(w[ok])
}

# Error estándar de una media ponderada (estimador de razón) por linealización,
# con conglomerados como unidades primarias y sin estratos. Se usa dentro de
# un distrito-año: los estratos casi nunca dividen a un distrito, y omitirlos
# tiende a sobrestimar el error (es conservador). Devuelve NA con menos de
# 2 conglomerados, porque entonces la varianza no es estimable.
ee_media_conglomerados <- function(y, w, psu) {
  ok <- !is.na(y) & !is.na(w)
  y <- y[ok]; w <- w[ok]; psu <- psu[ok]
  k <- length(unique(psu))
  if (k < 2) return(NA_real_)
  m <- sum(w * y) / sum(w)
  z <- tapply(w * (y - m), psu, sum) / sum(w)
  sqrt(k / (k - 1) * sum((z - mean(z))^2))
}

# Media ponderada y error estándar de un dominio (p. ej., un grupo de distritos
# en un año) según el diseño muestral: estratos = departamento × estrato, y
# conglomerados como unidades primarias. La varianza se calcula sobre toda la
# muestra del año, con ceros fuera del dominio, como corresponde a la
# estimación por dominios (el tamaño de muestra del dominio es aleatorio).
# d: datos de un año con columnas y, w, estrato_dis, conglome y en_dominio.
media_dominio <- function(d) {
  dd <- d |> filter(en_dominio, !is.na(y), !is.na(w))
  if (nrow(dd) == 0) return(tibble(media = NA_real_, ee = NA_real_))
  W <- sum(dd$w)
  m <- sum(dd$w * dd$y) / W
  z <- d |>
    mutate(z = ifelse(en_dominio & !is.na(y) & !is.na(w), w * (y - m) / W, 0)) |>
    group_by(estrato_dis, conglome) |>
    summarise(z = sum(z), .groups = "drop") |>
    group_by(estrato_dis) |>
    summarise(k = n(), v = ifelse(k > 1, k / (k - 1) * sum((z - mean(z))^2), 0),
              .groups = "drop")
  tibble(media = m, ee = sqrt(sum(z$v)))
}
