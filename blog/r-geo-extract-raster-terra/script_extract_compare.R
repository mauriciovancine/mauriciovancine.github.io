#################################################################
# Benchmark: tempo de extração vs número de camadas raster
# Rasters preenchidos com zeros e uns
# Compara: terra::extract | raster::extract (stack) | raster::extract (brick)
#################################################################

library(tidyverse)
library(sf)
library(raster)
library(terra)
library(geobr)
library(tictoc)

# ---------------------------------------------------------------
# 1. Dados base: polígono do Brasil e pontos amostrais
# ---------------------------------------------------------------
br <- geobr::read_country(year = 2025)

p <- sf::st_sample(x = br, size = 1e3) %>%
    sf::st_as_sf()

p_coords <- sf::st_coordinates(p)

# ---------------------------------------------------------------
# 2. Rasters base (1 camada) para cada cenário
# ---------------------------------------------------------------
template <- terra::rast(terra::vect(br), res = 300 / 3600)
n_cells  <- terra::ncell(template)

make_base <- function(values) {
    r <- template
    r[] <- values
    terra::crop(r, br, mask = TRUE)
}

set.seed(123)
base_list <- list(
    zeros  = make_base(rep(0, n_cells)),
    uns    = make_base(rep(1, n_cells)),
    misto  = make_base(rbinom(n_cells, 1, .3)),
    cont = make_base(rnorm(n_cells))
)

# ---------------------------------------------------------------
# 3. Função de benchmark para um cenário e um número de camadas
# ---------------------------------------------------------------
run_benchmark <- function(n_layers, scenario) {
    
    rt <- rep(base_list[[scenario]], n_layers)  # SpatRaster
    rs <- raster::stack(rt)                     # RasterStack
    rb <- raster::brick(rt)                     # RasterBrick
    
    t_terra <- system.time(terra::extract(rt, p_coords))["elapsed"]
    t_stack <- system.time(raster::extract(rs, p_coords))["elapsed"]
    t_brick <- system.time(raster::extract(rb, p_coords))["elapsed"]
    
    rm(rt, rs, rb); gc(verbose = FALSE)
    
    tibble::tibble(
        scenario = scenario,
        n_layers = n_layers,
        terra    = as.numeric(t_terra),
        stack    = as.numeric(t_stack),
        brick    = as.numeric(t_brick)
    )
}

# ---------------------------------------------------------------
# 4. Sequência de camadas
# (para ir até 2000, use c(..., 750, 1000, 1500, 2000);
#  atenção à memória: ~1,7 MB por camada em double)
# ---------------------------------------------------------------
n_seq <- unique(round(c(1, 2, 5, 10, 20, 50, 100, 200, 300, 500,
                        750, 1000, 1500, 2000)))

grid <- tidyr::expand_grid(scenario = names(base_list), n_layers = n_seq)

# ---------------------------------------------------------------
# 5. Executar benchmark
# ---------------------------------------------------------------
tictoc::tic("Benchmark completo")

results <- purrr::pmap_dfr(grid, function(scenario, n_layers) {
    message("Cenário: ", scenario, " | n_layers = ", n_layers)
    run_benchmark(n_layers, scenario)
})

tictoc::toc()
print(results)

# ---------------------------------------------------------------
# 6. Salvar resultados
# ---------------------------------------------------------------
readr::write_csv(results, "benchmark_raster_extract_zeros_uns.csv")
results <- readr::read_csv("benchmark_raster_extract_zeros_uns.csv")
results

# ---------------------------------------------------------------
# 7. Visualização
# ---------------------------------------------------------------
results_long <- results %>%
    tidyr::pivot_longer(
        cols = c(terra, stack, brick),
        names_to = "method",
        values_to = "time_sec"
    )

g <- ggplot(results_long, aes(x = n_layers, y = time_sec, color = method)) +
    geom_line(linewidth = 1) +
    geom_point(size = 2) +
    facet_wrap(~ scenario, labeller = as_labeller(
        c(zeros = "Só zeros", uns = "Só uns", misto = "Zeros e uns (aleatório)", cont = "Contínuo"))) +
    scale_x_continuous(breaks = n_seq) +
    scale_y_log10() +
    labs(
        title = "Tempo de extração vs número de camadas raster",
        subtitle = "terra::extract vs raster::extract (stack) vs raster::extract (brick)",
        x = "Número de camadas (layers)",
        y = "Tempo decorrido (segundos)",
        color = "Método"
    ) +
    theme_minimal() +
    theme(axis.text.x = element_text(angle = 45, hjust = 1))

print(g)

ggsave("benchmark_raster_extract_zeros_uns.png", plot = g,
       width = 11, height = 5, dpi = 150)

# end -------------------------------------------------------------