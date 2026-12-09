# 04_factibilidad_espacial.R
# Factibilidad del diseño espacial (centros poblados cerca o lejos de minas de
# oro, por el precio del oro). No calcula ni guarda estimaciones puntuales del
# efecto del precio (decisión F7): solo cobertura, tamaños de muestra, niveles
# previos al choque y errores estándar.
#
#   A. Coordenadas y código de centro poblado del módulo 100, 2014–2025.
#   B. Yacimientos: minas y proyectos de oro (y de cobre y polimetálicos)
#      clasificados como previos a 2014 con la fecha de campo (FECHA).
#   C. Distancia de cada punto de conglomerado a la mina de oro más cercana y
#      zonas mineras (minas de oro a menos de 20 km entre sí).
#   D. Gradiente del empleo minero en 2014–2019, para fijar el radio R.
#   E. Centros poblados, provincias y zonas con observaciones cerca y lejos.
#   F. Efecto mínimo detectable del modelo principal.
#
# Los microdatos del INEI y el IPC de EE.UU. (FRED) se descargan a
# factibilidad/cache/ (ignorada por git) y no se modifican.
#
# Uso (desde la raíz del repositorio): Rscript factibilidad/04_factibilidad_espacial.R
# Salidas: factibilidad/resultados/t13_*.csv a t18_*.csv

source("factibilidad/funciones.R")
suppressPackageStartupMessages({
  library(haven)
  library(sf)
  library(fixest)
})
setFixest_notes(FALSE)
sf_use_s2(TRUE)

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
rellenar <- function(x, n) formatC(as.integer(x), width = n, flag = "0")
desde_ms <- function(x) as.Date(as.POSIXct(as.numeric(x) / 1000, origin = "1970-01-01", tz = "UTC"))
escribir <- function(d, nombre) {
  write_csv(d, file.path(RESULTADOS, paste0(nombre, ".csv")), na = "")
  cat("\n=== ", nombre, " ===\n", sep = "")
  print(as.data.frame(d), digits = 3, row.names = FALSE)
}
Z <- qnorm(0.975) + qnorm(0.80)   # 2.80: efecto mínimo detectable con 80% de poder

# ---------------------------------------------------------------------------
# A. Coordenadas del módulo 100
# ---------------------------------------------------------------------------
# Las claves del hogar se rellenan con ceros: el módulo 100 de 2014 trae el
# conglomerado con 4 dígitos y la base de personas con 6.
hog <- bind_rows(lapply(ANIOS, function(a) {
  f <- list.files(descargar(a, "01"), "enaho01-.*-100\\.dta$", recursive = TRUE,
                  full.names = TRUE, ignore.case = TRUE)
  v <- read_dta(f)
  names(v) <- tolower(names(v))
  v |>
    filter(as.numeric(result) %in% 1:2) |>
    transmute(anio = a, conglome = rellenar(conglome, 6), vivienda = rellenar(vivienda, 3),
              hogar = rellenar(hogar, 2), ubigeo = as.character(zap_labels(ubigeo)),
              codccpp = na_if(trimws(as.character(zap_labels(codccpp))), ""),
              latitud = as.numeric(latitud), longitud = as.numeric(longitud))
}))

cobertura <- hog |>
  group_by(anio) |>
  summarise(hogares = n(),
            pct_con_coordenadas = 100 * mean(!is.na(latitud) & !is.na(longitud)),
            pct_con_codccpp = 100 * mean(!is.na(codccpp)),
            conglomerados = n_distinct(conglome),
            centros_poblados = n_distinct(paste(ubigeo, codccpp)[!is.na(codccpp)]),
            puntos_distintos = n_distinct(paste(latitud, longitud)[!is.na(latitud)]),
            .groups = "drop") |>
  left_join(hog |> filter(!is.na(latitud)) |> distinct(anio, conglome, latitud, longitud) |>
              count(anio, conglome) |> group_by(anio) |>
              summarise(pct_conglomerados_un_punto = 100 * mean(n == 1)), by = "anio")
escribir(cobertura, "t13_cobertura_coordenadas")

# ---------------------------------------------------------------------------
# B. Yacimientos previos a 2014 según la fecha de campo
# ---------------------------------------------------------------------------
# Se clasifica con FECHA (fecha de campo); si falta, con CREATIONDATE.
clasificar_fecha <- function(d) {
  d |> mutate(fecha = desde_ms(FECHA), carga = desde_ms(CREATIONDATE),
              anio_ref = as.integer(format(coalesce(fecha, carga), "%Y")),
              pre2014 = anio_ref < 2014,
              lat = as.numeric(LATITUD), lon = as.numeric(LONGITUD))
}
todos <- read_csv("datos/yacimientos.csv", col_types = cols(.default = "c"), show_col_types = FALSE) |>
  clasificar_fecha() |>
  mutate(metal = sub(",.*", "", ELE_PRINC),
         grupo_metal = case_when(metal == "Au" ~ "oro",
                                 metal %in% c("Cu", "Mo") ~ "cobre",
                                 metal %in% c("Zn", "Pb", "Ag") ~ "polimetalicos"))
minas <- todos |>
  filter(COD_TIPO %in% c("Mina", "Proyecto"), pre2014, !is.na(grupo_metal), !is.na(lat), !is.na(lon)) |>
  mutate(id = row_number(), aluvial = ST_YACIM %in% c("Placer", "Aluviales"))

clasif <- todos |>
  filter(COD_TIPO %in% c("Mina", "Proyecto"), !is.na(grupo_metal)) |>
  mutate(pre2014_carga = as.integer(format(carga, "%Y")) < 2014) |>
  group_by(grupo_metal) |>
  summarise(minas_y_proyectos = n(), pre2014_fecha_campo = sum(pre2014, na.rm = TRUE),
            pre2014_fecha_carga = sum(pre2014_carga, na.rm = TRUE),
            sin_fecha_campo = sum(is.na(fecha)), .groups = "drop")
escribir(clasif, "t14_minas_previas_2014_por_fecha")

# ---------------------------------------------------------------------------
# C. Distancias y zonas mineras
# ---------------------------------------------------------------------------
puntos <- hog |> filter(!is.na(latitud), !is.na(longitud)) |> distinct(latitud, longitud)
sf_pts <- st_as_sf(puntos, coords = c("longitud", "latitud"), crs = 4326, remove = FALSE)
cercana <- function(grupo) {
  m <- minas |> filter(grupo_metal == grupo) |> st_as_sf(coords = c("lon", "lat"), crs = 4326)
  i <- st_nearest_feature(sf_pts, m)
  list(km = as.numeric(st_distance(sf_pts, m[i, ], by_element = TRUE)) / 1000, id = m$id[i])
}
au <- cercana("oro"); cu <- cercana("cobre"); po <- cercana("polimetalicos")
puntos <- puntos |>
  mutate(km_au = au$km, mina_au = au$id, km_cu = cu$km, km_poli = po$km)

# Zonas: minas de oro a menos de 20 km entre sí (enlace simple)
oro_sf <- minas |> filter(grupo_metal == "oro") |> st_as_sf(coords = c("lon", "lat"), crs = 4326)
dmat <- st_distance(oro_sf) |> units::drop_units()
zona_de_mina <- setNames(cutree(hclust(as.dist(dmat / 1000), method = "single"), h = 20), oro_sf$id)
puntos <- puntos |>
  mutate(zona = zona_de_mina[as.character(mina_au)],
         aluvial = minas$aluvial[match(mina_au, minas$id)])

# ---------------------------------------------------------------------------
# Personas ocupadas con coordenadas, distancias y resultados
# ---------------------------------------------------------------------------
precio <- read_csv("precio_oro/datos_procesados/precio_oro_mensual.csv", show_col_types = FALSE) |>
  select(anio, mes, precio = precio_promedio_usd_oz)
f_ipc <- file.path(CACHE, "fred_CPIAUCSL.csv")
if (!file.exists(f_ipc))
  download.file("https://fred.stlouisfed.org/graph/fredgraph.csv?id=CPIAUCSL&cosd=2013-01-01",
                f_ipc, quiet = TRUE)
ipc <- read_csv(f_ipc, show_col_types = FALSE) |>
  transmute(anio = as.integer(format(observation_date, "%Y")),
            mes = as.integer(format(observation_date, "%m")), ipc = CPIAUCSL)
real <- precio |> inner_join(ipc, by = c("anio", "mes")) |>
  mutate(t = anio * 12 + mes, p_real = precio / ipc * ipc[anio == 2019 & mes == 6])
# Precio de la entrevista: promedio real de los 12 meses previos (los meses
# sin IPC publicado se omiten del promedio). La serie
# empieza en enero de 2014, así que en 2014 la ventana se acorta (y en enero
# de 2014 se usa el mismo mes).
precio_ventana <- function(t0) {
  w <- real$p_real[real$t >= t0 - 12 & real$t <= t0 - 1]
  if (all(is.na(w))) w <- real$p_real[real$t == t0]
  mean(w, na.rm = TRUE)
}
ventanas <- tibble(t = sort(unique(real$t))) |>
  mutate(ln_p = log(vapply(t, precio_ventana, numeric(1))))
# Cambio del logaritmo del precio real entre 2022–23 y 2024–25 (promedio de
# los meses), para expresar el efecto mínimo detectable del auge reciente
auge <- with(ventanas, mean(ln_p[t >= 2024 * 12 + 1 & t <= 2025 * 12 + 12]) -
                       mean(ln_p[t >= 2022 * 12 + 1 & t <= 2023 * 12 + 12]))
cat("\nCambio de ln(precio real, 12 meses previos), 2022–23 a 2024–25:", round(auge, 3), "\n")

SECT8 <- c("agro", "mineria_metalica", "manufactura", "construccion", "comercio",
           "alojamiento_restaurantes", "sector_publico", "otros")
per <- arrow::open_dataset("enaho/datos_procesados/personas.parquet") |>
  filter(ocupado == 1, edad >= 14) |>
  select(anio, mes, conglome, vivienda, hogar, ubigeo, area, fac500a, ciiu4_seccion,
         mineria_metalifera, empleo_informal, ingreso_hora_real) |>
  collect() |>
  mutate(conglome = rellenar(conglome, 6), vivienda = rellenar(vivienda, 3),
         hogar = rellenar(hogar, 2), anio = as.integer(anio), mes = as.integer(mes)) |>
  inner_join(hog |> select(anio, conglome, vivienda, hogar, codccpp, latitud, longitud),
             by = c("anio", "conglome", "vivienda", "hogar")) |>
  inner_join(puntos, by = c("latitud", "longitud")) |>
  mutate(t = anio * 12 + mes) |>
  left_join(ventanas, by = "t") |>
  mutate(ccpp = paste(ubigeo, coalesce(codccpp, paste0("c", conglome))),
         provincia = substr(ubigeo, 1, 4),
         sector = case_when(is.na(ciiu4_seccion) ~ NA_character_,
                            mineria_metalifera == 1 ~ "mineria_metalica",
                            ciiu4_seccion == "A" ~ "agro",
                            ciiu4_seccion == "C" ~ "manufactura",
                            ciiu4_seccion == "F" ~ "construccion",
                            ciiu4_seccion == "G" ~ "comercio",
                            ciiu4_seccion == "I" ~ "alojamiento_restaurantes",
                            ciiu4_seccion %in% c("O", "P", "Q") ~ "sector_publico",
                            TRUE ~ "otros"),
         informal = 100 * empleo_informal,
         informal_no_minero = ifelse(mineria_metalifera == 1, NA, 100 * empleo_informal),
         ln_salario_hora = ifelse(ingreso_hora_real > 0, 100 * log(ingreso_hora_real), NA))
for (s in SECT8) per[[s]] <- ifelse(is.na(per$sector), NA, 100 * (per$sector == s))

# La exposición debe ser fija por centro poblado. Las coordenadas de un mismo
# centro poblado cambian entre años (por vivienda en 2014, por conglomerado
# después), así que la distancia se fija como la mediana de sus distancias y
# la zona como la más frecuente. Sin esto, un centro poblado que cambia de
# "cerca" a "lejos" aporta variación espuria al término cerca × precio.
moda <- function(x) as.integer(names(which.max(table(x))))
por_ccpp <- per |>
  distinct(ccpp, anio, latitud, longitud, km_au, km_cu, km_poli, zona) |>
  group_by(ccpp) |>
  summarise(anios = n_distinct(anio), km_ccpp = median(km_au), km_min = min(km_au),
            km_max = max(km_au), km_cu_ccpp = median(km_cu), km_poli_ccpp = median(km_poli),
            zona_ccpp = moda(zona), .groups = "drop")
consistencia <- por_ccpp |>
  filter(anios >= 2) |>
  summarise(ccpp_en_2_o_mas_anios = n(),
            rango_km_mediana = median(km_max - km_min),
            rango_km_p90 = quantile(km_max - km_min, 0.9),
            pct_cambia_cerca_10km = 100 * mean((km_min < 10) != (km_max < 10)),
            pct_cambia_cerca_20km = 100 * mean((km_min < 20) != (km_max < 20)))
escribir(consistencia, "t18_consistencia_coordenadas_ccpp")
per <- per |> left_join(por_ccpp |> select(ccpp, km_ccpp, km_cu_ccpp, km_poli_ccpp, zona_ccpp),
                        by = "ccpp")
cat("\nOcupados con coordenadas:", nrow(per), "\n")
print(per |> count(anio))

# ---------------------------------------------------------------------------
# D. Gradiente del empleo minero antes del choque (2014–2019)
# ---------------------------------------------------------------------------
cortes <- c(0, 2.5, 5, 7.5, 10, 15, 20, 30, 50, Inf)
etiq <- c("0-2.5", "2.5-5", "5-7.5", "7.5-10", "10-15", "15-20", "20-30", "30-50", "50+")
pre <- per |> filter(anio %in% ANIOS_PRE) |>
  mutate(rango = factor(cut(km_au, cortes, right = FALSE, labels = etiq), levels = rev(etiq)))
m_grad <- feols(mineria_metalica ~ i(rango, ref = "50+"), data = pre,
                weights = ~fac500a, cluster = ~conglome)
niveles <- pre |> group_by(rango) |>
  summarise(ocupados = n(), conglomerados = n_distinct(paste(anio, conglome)),
            pct_mineria = weighted.mean(mineria_metalica, fac500a), .groups = "drop")
dif <- tibble(rango = sub("rango::", "", names(coef(m_grad))[-1]),
              dif_vs_50mas_pp = coef(m_grad)[-1], ee = se(m_grad)[-1])
gradiente <- niveles |> mutate(rango = as.character(rango)) |>
  left_join(dif, by = "rango") |>
  mutate(rango = factor(rango, levels = etiq), z = dif_vs_50mas_pp / ee) |>
  arrange(rango)
escribir(gradiente, "t15_gradiente_mineria_2014_2019")

# ---------------------------------------------------------------------------
# E y F. Muestra y precisión para radios candidatos
# ---------------------------------------------------------------------------
resultados <- c(SECT8, "informal", "informal_no_minero", "ln_salario_hora")
muestra <- list(); emd <- list()
for (R in c(10, 15, 20)) {
  d <- per |> mutate(cerca = as.integer(km_ccpp < R), zona = zona_ccpp, periodo = case_when(
    anio %in% ANIOS_PRE ~ "pre", anio >= 2022 ~ "post", TRUE ~ "2020_21"))
  provs <- d |> group_by(provincia) |>
    summarise(c = any(cerca == 1), l = any(cerca == 0)) |> filter(c, l) |> pull(provincia)
  d <- d |> filter(provincia %in% provs)
  ccpp_cerca <- d |> filter(cerca == 1) |> group_by(ccpp) |>
    summarise(pre = any(periodo == "pre"), post = any(periodo == "post"), anios = n_distinct(anio))
  muestra[[length(muestra) + 1]] <- tibble(
    radio_km = R, provincias_cerca_y_lejos = length(provs),
    zonas_con_cerca = n_distinct(d$zona[d$cerca == 1]),
    ocupados_cerca = sum(d$cerca), ocupados_lejos = sum(d$cerca == 0),
    n_ccpp_cerca = nrow(ccpp_cerca), ccpp_cerca_pre_y_post = sum(ccpp_cerca$pre & ccpp_cerca$post),
    ccpp_cerca_2_o_mas_anios = sum(ccpp_cerca$anios >= 2),
    ocupados_cerca_pre = sum(d$cerca == 1 & d$periodo == "pre"),
    ocupados_cerca_post = sum(d$cerca == 1 & d$periodo == "post"))
  for (excl in c(FALSE, TRUE)) {
    dd <- if (excl) filter(d, periodo != "2020_21") else d
    for (v in resultados) {
      m <- feols(as.formula(sprintf("%s ~ cerca:ln_p | ccpp + provincia^anio + area^anio + anio^mes", v)),
                 data = dd, weights = ~fac500a, cluster = ~zona)
      ee <- se(m)[["cerca:ln_p"]]
      nivel <- with(dd[dd$cerca == 1 & dd$periodo == "pre", ], weighted.mean(get(v), fac500a, na.rm = TRUE))
      emd[[length(emd) + 1]] <- tibble(
        radio_km = R, sin_2020_21 = excl, resultado = v, n = nobs(m),
        grupos_cluster = length(unique(dd$zona[!is.na(dd[[v]])])),
        nivel_cerca_pre = nivel, ee_por_log = ee, emd_por_log = Z * ee,
        emd_auge_2022_23_a_2024_25 = auge * Z * ee)
    }
  }
}
escribir(bind_rows(muestra), "t16_muestra_cerca_lejos")
escribir(bind_rows(emd), "t17_efecto_minimo_detectable_espacial")
