# 02_diagnostico.R
# Diagnóstico de factibilidad de un análisis causal distrital con la ENAHO.
#
#   1. Cobertura: qué distritos visita la ENAHO, cuántos años, antes y después.
#   2. Tamaño y precisión de las cifras distrito-año (hogares, conglomerados,
#      error estándar, coeficiente de variación).
#   3. Persistencia de los conglomerados entre años.
#   4. Cifras por grupo y año con error estándar según el diseño muestral.
#   5. Efecto mínimo detectable (EMD) de tres diseños de diferencias en
#      diferencias. Solo se guardan errores estándar y EMD: las estimaciones
#      puntuales no se guardan ni se imprimen, para fijar el diseño sin mirar
#      resultados (decisión F7).
#   6. Balance previo entre grupos.
#
# Uso (desde la raíz del repositorio): Rscript factibilidad/02_diagnostico.R
# Requiere: factibilidad/01_base.R ya ejecutado; paquetes fixest y ggplot2.
# Salidas: factibilidad/resultados/*.csv y *.png

source("factibilidad/funciones.R")
suppressPackageStartupMessages({
  library(fixest)
  library(ggplot2)
})
setFixest_notes(FALSE)

base <- arrow::read_parquet(file.path(PROCESADO, "distrito_anio_factibilidad.parquet"))
expo <- arrow::read_parquet(file.path(PROCESADO, "distritos_exposicion.parquet")) |>
  select(ubigeo_base, grupo)

# Contrastes de interés: cada grupo con oro antes de 2014 frente a los
# distritos sin oro; los prospectos se analizan por separado (decisión F2)
CONTRASTES <- c("mina_proyecto", "solo_prospectos")
Z <- qnorm(0.975) + qnorm(0.80)   # EMD con 5% de significancia y 80% de potencia

escribir <- function(d, nombre) {
  write_csv(d, file.path(RESULTADOS, paste0(nombre, ".csv")), na = "")
  cat("\n=== ", nombre, " ===\n", sep = "")
  print(as.data.frame(d), digits = 3, row.names = FALSE)
}

# ---------------------------------------------------------------------------
# 1. Cobertura por grupo
# ---------------------------------------------------------------------------
por_distrito <- base |>
  group_by(grupo, ubigeo_base) |>
  summarise(anios = sum(en_muestra),
            anios_pre = sum(en_muestra & periodo == "pre"),
            anios_post = sum(en_muestra & periodo == "post"),
            anios_fuertes = sum(en_muestra & !muestra_debil),
            .groups = "drop")

cobertura <- por_distrito |>
  group_by(grupo) |>
  summarise(
    distritos = n(),
    alguna_vez = sum(anios > 0),
    pct_alguna_vez = 100 * mean(anios > 0),
    anios_promedio_si_visitado = mean(anios[anios > 0]),
    pre_y_post = sum(anios_pre > 0 & anios_post > 0),
    tres_pre_y_tres_post = sum(anios_pre >= 3 & anios_post >= 3),
    los_12_anios = sum(anios == 12),
    pre_y_post_sin_debiles = sum(
      por_distrito$anios_fuertes[match(ubigeo_base, por_distrito$ubigeo_base)] > 0 &
        anios_pre > 0 & anios_post > 0),
    .groups = "drop")
escribir(cobertura, "t1_cobertura")

# Pre y post contando solo años con muestra no débil
fuertes <- base |>
  filter(en_muestra, !muestra_debil) |>
  group_by(grupo, ubigeo_base) |>
  summarise(pre = any(periodo == "pre"), post = any(periodo == "post"), .groups = "drop") |>
  group_by(grupo) |>
  summarise(pre_y_post_solo_anios_no_debiles = sum(pre & post), .groups = "drop")
cobertura <- cobertura |> select(-pre_y_post_sin_debiles) |> left_join(fuertes, by = "grupo")
escribir(cobertura, "t1_cobertura")

distritos_anio <- base |>
  filter(en_muestra) |>
  count(grupo, anio) |>
  pivot_wider(names_from = anio, values_from = n)
escribir(distritos_anio, "t2_distritos_con_muestra_por_anio")

# ---------------------------------------------------------------------------
# 2. Tamaño y precisión de las cifras distrito-año
# ---------------------------------------------------------------------------
obs <- base |> filter(en_muestra)
tamano <- obs |>
  group_by(grupo) |>
  summarise(
    distrito_anios = n(),
    hogares_p10 = quantile(n_hogares, .1), hogares_mediana = median(n_hogares),
    hogares_p90 = quantile(n_hogares, .9),
    conglomerados_mediana = median(n_conglomerados_hog),
    pct_un_conglomerado = 100 * mean(n_conglomerados_hog == 1),
    ocupados_mediana = median(n_ocupados),
    pct_muestra_debil = 100 * mean(muestra_debil),
    # Precisión del gasto: el CV solo existe con 2 o más conglomerados
    pct_cv_gasto_estimable = 100 * mean(!is.na(cv_gasto_real_pc)),
    cv_gasto_mediana = median(cv_gasto_real_pc, na.rm = TRUE),
    pct_cv_gasto_hasta_15 = 100 * mean(cv_gasto_real_pc <= 0.15, na.rm = TRUE),
    pct_cv_gasto_hasta_15_sobre_total = 100 * mean(coalesce(cv_gasto_real_pc <= 0.15, FALSE)),
    # Minería metalífera: error estándar en puntos porcentuales
    ee_mineria_pp_mediana = 100 * median(ee_prop_mineria_metalifera, na.rm = TRUE),
    pct_sin_mineros_en_muestra = 100 * mean(n_ocupados_mineria_metalifera == 0),
    .groups = "drop")
escribir(tamano, "t3_tamano_y_precision")

dist_conglomerados <- obs |>
  mutate(conglomerados = cut(n_conglomerados_hog, c(0, 1, 2, 4, 9, Inf),
                             labels = c("1", "2", "3-4", "5-9", "10 o más"))) |>
  count(grupo, conglomerados) |>
  group_by(grupo) |>
  mutate(pct = 100 * n / sum(n)) |>
  ungroup()
escribir(dist_conglomerados, "t4_conglomerados_por_distrito_anio")

# ---------------------------------------------------------------------------
# Microdatos para los puntos 3 a 6
# ---------------------------------------------------------------------------
hog <- arrow::read_parquet("enaho/datos_procesados/hogares.parquet",
                           col_select = c("anio", "conglome", "ubigeo_base", "dpto", "estrato",
                                          "factor_pob", "gasto_real_pc")) |>
  left_join(expo, by = "ubigeo_base") |>
  mutate(ln_gasto = log(gasto_real_pc), estrato_dis = paste(dpto, estrato),
         departamento = substr(ubigeo_base, 1, 2), post = anio >= 2020)

ocu <- arrow::read_parquet("enaho/datos_procesados/personas.parquet",
                           col_select = c("anio", "conglome", "ubigeo_base", "dpto", "estrato",
                                          "ocupado", "fac500a", "ciiu4_seccion",
                                          "mineria_metalifera")) |>
  filter(ocupado == 1) |>
  left_join(expo, by = "ubigeo_base") |>
  mutate(sector = sector_de(ciiu4_seccion), estrato_dis = paste(dpto, estrato),
         departamento = substr(ubigeo_base, 1, 2), post = anio >= 2020)
for (s in names(SECTORES)) ocu[[paste0("sector_", s)]] <- as.integer(ocu$sector == s)

# ---------------------------------------------------------------------------
# 3. Persistencia de los conglomerados entre años
# ---------------------------------------------------------------------------
cg <- hog |> distinct(grupo, ubigeo_base, anio, conglome)
persistencia <- cg |>
  left_join(cg |> transmute(ubigeo_base, conglome, anio = anio + 1L, estaba = TRUE),
            by = c("ubigeo_base", "conglome", "anio")) |>
  filter(anio > min(ANIOS)) |>
  group_by(grupo, anio) |>
  summarise(pct_conglomerados_del_anio_anterior = 100 * mean(!is.na(estaba)), .groups = "drop") |>
  pivot_wider(names_from = anio, values_from = pct_conglomerados_del_anio_anterior)
escribir(persistencia, "t5_persistencia_conglomerados")

# ---------------------------------------------------------------------------
# 4. Cifras por grupo y año con error estándar del diseño
# ---------------------------------------------------------------------------
por_grupo_anio <- function(d, var, peso) {
  d <- d |> mutate(y = .data[[var]], w = .data[[peso]])
  out <- list()
  for (a in ANIOS) {
    da <- d |> filter(anio == a)
    for (g in GRUPOS) {
      r <- media_dominio(da |> mutate(en_dominio = grupo == g))
      out[[length(out) + 1]] <- tibble(variable = var, grupo = g, anio = a,
                                       hogares_u_ocupados = sum(da$grupo == g),
                                       conglomerados = n_distinct(da$conglome[da$grupo == g]),
                                       distritos = n_distinct(da$ubigeo_base[da$grupo == g]),
                                       r)
    }
  }
  bind_rows(out)
}
grupo_anio <- bind_rows(
  por_grupo_anio(hog, "gasto_real_pc", "factor_pob"),
  por_grupo_anio(ocu, "mineria_metalifera", "fac500a"),
  bind_rows(lapply(paste0("sector_", names(SECTORES)), function(v) por_grupo_anio(ocu, v, "fac500a")))
) |>
  mutate(li95 = media - 1.96 * ee, ls95 = media + 1.96 * ee, cv = ee / media)
write_csv(grupo_anio, file.path(RESULTADOS, "t6_grupo_anio.csv"))
cat("\n=== t6_grupo_anio (resumen: CV máximo por variable y grupo) ===\n")
print(as.data.frame(grupo_anio |> group_by(variable, grupo) |>
                      summarise(cv_max = max(cv), distritos_min = min(distritos),
                                conglomerados_min = min(conglomerados), .groups = "drop")),
      digits = 3, row.names = FALSE)

# ---------------------------------------------------------------------------
# 5. Efecto mínimo detectable (EMD) de tres diseños
# ---------------------------------------------------------------------------
# Tratamiento: grupo con oro (mina o proyecto; solo prospectos) frente a sin oro.
# Después: 2020–2025 (decisión F3). Se guardan solo errores estándar y EMD.
emd_micro <- function(d, var, peso, g) {
  d <- d |> filter(grupo %in% c(g, "sin_oro")) |>
    mutate(trat = as.integer(grupo == g), y = .data[[var]], w = .data[[peso]],
           trat_post = trat * as.integer(post))
  # Distritos tratados con muestra antes y después (aportan identificación)
  tr <- d |> filter(trat == 1) |> group_by(ubigeo_base) |>
    summarise(ok = any(post) & any(!post), .groups = "drop")
  specs <- list(
    "A1 microdatos, ponderado, efectos fijos distrito y depto×año" =
      list(f = y ~ trat_post | ubigeo_base + departamento^anio, w = ~w),
    "A2 microdatos, sin ponderar, efectos fijos distrito y depto×año" =
      list(f = y ~ trat_post | ubigeo_base + departamento^anio, w = NULL),
    "A3 microdatos, ponderado, efectos fijos distrito y año" =
      list(f = y ~ trat_post | ubigeo_base + anio, w = ~w)
  )
  bind_rows(lapply(names(specs), function(n) {
    m <- if (is.null(specs[[n]]$w)) feols(specs[[n]]$f, data = d, cluster = ~ubigeo_base)
         else feols(specs[[n]]$f, data = d, weights = specs[[n]]$w, cluster = ~ubigeo_base)
    tibble(diseno = n, variable = var, contraste = g, ee = se(m)[[1]],
           conglomerados_tratados = sum(tr$ok), observaciones = nobs(m))
  }))
}

# Diseño C: diferencia larga con promedios distritales antes y después,
# ponderada por la inversa de la varianza muestral aproximada
emd_larga <- function(d, var, peso, g) {
  dl <- d |> filter(grupo %in% c(g, "sin_oro")) |>
    mutate(y = .data[[var]], w = .data[[peso]]) |>
    group_by(grupo, departamento, ubigeo_base, post) |>
    summarise(m = media_pond(y, w), n = n(), .groups = "drop") |>
    pivot_wider(names_from = post, values_from = c(m, n)) |>
    filter(!is.na(m_TRUE), !is.na(m_FALSE)) |>
    mutate(dif = m_TRUE - m_FALSE, peso = 1 / (1 / n_TRUE + 1 / n_FALSE),
           trat = as.integer(grupo == g))
  m <- feols(dif ~ trat | departamento, data = dl, weights = ~peso, vcov = "hetero")
  tibble(diseno = "C diferencia larga distrital (2014–19 vs 2020–25), efectos fijos depto",
         variable = var, contraste = g, ee = se(m)[[1]],
         conglomerados_tratados = sum(dl$trat), observaciones = nobs(m))
}

# Diseño B: diferencia en diferencias 2×2 de promedios de grupo, con el error
# estándar del diseño muestral (solo error muestral; supone independencia entre
# periodos y ningún choque propio de cada grupo)
emd_grupos <- function(d, var, peso, g) {
  d <- d |> mutate(y = .data[[var]], w = .data[[peso]],
                   estrato_dis = paste(anio, estrato_dis), conglome = paste(anio, conglome))
  v <- 0
  for (p in c(TRUE, FALSE)) for (gg in c(g, "sin_oro")) {
    r <- media_dominio(d |> filter(post == p) |> mutate(en_dominio = grupo == gg))
    v <- v + r$ee^2
  }
  tibble(diseno = "B diferencia 2×2 de promedios de grupo (solo error muestral)",
         variable = var, contraste = g, ee = sqrt(v),
         conglomerados_tratados = n_distinct(d$ubigeo_base[d$grupo == g]),
         observaciones = sum(d$grupo %in% c(g, "sin_oro")))
}

variables <- list(list(d = "hog", v = "ln_gasto", w = "factor_pob"),
                  list(d = "ocu", v = "mineria_metalifera", w = "fac500a"))
variables <- c(variables, lapply(paste0("sector_", names(SECTORES)),
                                 function(v) list(d = "ocu", v = v, w = "fac500a")))

emd <- bind_rows(lapply(variables, function(x) {
  d <- get(x$d)
  bind_rows(lapply(CONTRASTES, function(g) bind_rows(
    emd_micro(d, x$v, x$w, g), emd_grupos(d, x$v, x$w, g), emd_larga(d, x$v, x$w, g))))
}))

# Referencia: promedio 2014–2019 de cada grupo, para leer el EMD de las
# proporciones en relación con su nivel (en % de los ocupados)
ref <- bind_rows(lapply(c("mineria_metalifera", paste0("sector_", names(SECTORES))), function(v)
  ocu |> filter(!post, grupo %in% c(CONTRASTES, "sin_oro")) |>
    group_by(grupo) |>
    summarise(r = 100 * media_pond(.data[[v]], fac500a), .groups = "drop") |>
    mutate(variable = v))) |>
  pivot_wider(names_from = grupo, values_from = r, names_prefix = "pre_")
emd <- emd |>
  left_join(ref, by = "variable") |>
  mutate(emd = Z * ee,
         # ln_gasto: EMD en log puntos, expresado en %; proporciones: en puntos porcentuales
         emd_legible = ifelse(variable == "ln_gasto", 100 * (exp(emd) - 1), 100 * emd),
         unidad_emd_legible = ifelse(variable == "ln_gasto", "% del gasto", "puntos porcentuales"),
         nivel_pre_tratados = ifelse(contraste == "mina_proyecto", pre_mina_proyecto, pre_solo_prospectos),
         nivel_pre_sin_oro = pre_sin_oro,
         emd_pct_del_nivel_tratados = 100 * emd_legible / nivel_pre_tratados) |>
  select(variable, contraste, diseno, conglomerados_tratados, observaciones, ee, emd,
         emd_legible, unidad_emd_legible, nivel_pre_tratados, nivel_pre_sin_oro,
         emd_pct_del_nivel_tratados)
escribir(emd, "t7_efecto_minimo_detectable")

# ---------------------------------------------------------------------------
# 6. Balance previo (2014–2019) entre grupos
# ---------------------------------------------------------------------------
balance <- base |>
  filter(en_muestra, periodo == "pre") |>
  group_by(grupo) |>
  summarise(
    distritos = n_distinct(ubigeo_base),
    gasto_real_pc_mediana_distrital = median(gasto_real_pc, na.rm = TRUE),
    prop_rural_promedio = mean(prop_rural, na.rm = TRUE),
    prop_mineria_metalifera_promedio = mean(prop_mineria_metalifera, na.rm = TRUE),
    prop_agro_promedio = mean(prop_sector_agro, na.rm = TRUE),
    .groups = "drop") |>
  left_join(base |> distinct(grupo, ubigeo_base, region_natural) |>
              filter(!is.na(region_natural)) |>
              count(grupo, region_natural) |>
              group_by(grupo) |> mutate(pct = round(100 * n / sum(n), 1)) |>
              select(-n) |> pivot_wider(names_from = region_natural, values_from = pct,
                                        names_prefix = "pct_distritos_"),
            by = "grupo")
escribir(balance, "t8_balance_previo")

# ---------------------------------------------------------------------------
# Gráficos (paleta categórica validada: azul, naranja, aguamarina)
# ---------------------------------------------------------------------------
colores <- c(mina_proyecto = "#257de0", solo_prospectos = "#f47230", sin_oro = "#00b894")
etiq <- ETIQUETAS[names(colores)]
tema <- theme_minimal(base_size = 11) +
  theme(panel.grid.minor = element_blank(), legend.position = "top",
        legend.title = element_blank(), plot.title.position = "plot")

serie <- function(v, escala = 1, ylab, titulo, archivo) {
  d <- grupo_anio |> filter(variable == v, grupo %in% names(colores))
  p <- ggplot(d, aes(anio, media * escala, colour = grupo, fill = grupo)) +
    geom_vline(xintercept = 2019.5, colour = "grey60", linetype = "dashed") +
    geom_ribbon(aes(ymin = li95 * escala, ymax = ls95 * escala), alpha = 0.15, colour = NA) +
    geom_line(linewidth = 0.7) + geom_point(size = 1.8) +
    scale_colour_manual(values = colores, labels = etiq, breaks = names(colores)) +
    scale_fill_manual(values = colores, labels = etiq, breaks = names(colores)) +
    scale_x_continuous(breaks = ANIOS) +
    guides(colour = guide_legend(nrow = 3), fill = guide_legend(nrow = 3)) +
    labs(x = NULL, y = ylab, title = titulo,
         caption = "Promedios ponderados con intervalo de 95% según el diseño muestral de la ENAHO.") +
    tema
  ggsave(file.path(RESULTADOS, archivo), p, width = 7.5, height = 4.8, dpi = 150, bg = "white")
}
serie("gasto_real_pc", 1, "Soles de 2025 por persona al mes",
      "Gasto real per cápita por grupo de distritos", "g1_gasto_por_grupo.png")
serie("mineria_metalifera", 100, "% de los ocupados",
      "Ocupados en minería metalífera (CIIU 07) por grupo de distritos", "g2_mineria_por_grupo.png")

d <- grupo_anio |>
  filter(startsWith(variable, "sector_"), grupo %in% names(colores)) |>
  mutate(sector = factor(sub("sector_", "", variable), levels = names(SECTORES),
                         labels = c("Agropecuario", "Minería", "Manufactura", "Construcción",
                                    "Comercio", "Transporte y alojamiento", "Otros servicios")))
p <- ggplot(d, aes(anio, 100 * media, colour = grupo)) +
  geom_vline(xintercept = 2019.5, colour = "grey60", linetype = "dashed") +
  geom_line(linewidth = 0.6) + geom_point(size = 1.2) +
  facet_wrap(~sector, scales = "free_y", ncol = 4) +
  scale_colour_manual(values = colores, labels = etiq, breaks = names(colores)) +
  scale_x_continuous(breaks = c(2014, 2019, 2025)) +
  guides(colour = guide_legend(nrow = 3)) +
  labs(x = NULL, y = "% de los ocupados", title = "Sector de la actividad principal por grupo de distritos",
       caption = "Promedios ponderados (fac500a). Escalas verticales distintas por sector.") +
  tema
ggsave(file.path(RESULTADOS, "g3_sectores_por_grupo.png"), p, width = 10, height = 6, dpi = 150, bg = "white")

d <- dist_conglomerados |> filter(grupo %in% names(colores))
p <- ggplot(d, aes(conglomerados, pct, fill = grupo)) +
  geom_col(position = position_dodge(width = 0.8), width = 0.75) +
  scale_fill_manual(values = colores, labels = etiq, breaks = names(colores)) +
  guides(fill = guide_legend(nrow = 3)) +
  labs(x = "Conglomerados encuestados en el distrito-año", y = "% de los distrito-años con muestra",
       title = "Conglomerados por distrito-año") +
  tema
ggsave(file.path(RESULTADOS, "g4_conglomerados.png"), p, width = 7.5, height = 4.8, dpi = 150, bg = "white")

cat("\nListo. Resultados en", RESULTADOS, "\n")
