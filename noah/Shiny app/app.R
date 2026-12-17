library(shiny)
library(bslib)
library(tidyverse)
library(data.table)
library(sf)
library(leaflet)
library(plotly)
library(tidymodels)
library(ranger)

options(scipen = 999)

# 1. LOAD & CLEAN DATA ---------------------------------------------------------
csv_candidates <- c(
  "EPA_SDL_OmahaCouncilBluffs.csv",
  file.path(Sys.getenv("USERPROFILE"), "Downloads", "EPA_SDL_OmahaCouncilBluffs.csv"),
  "C:/Users/npier/Downloads/EPA_SDL_OmahaCouncilBluffs.csv"
)
csv_path <- csv_candidates[file.exists(csv_candidates)][1]
if (is.na(csv_path)) stop("Cannot find EPA_SDL_OmahaCouncilBluffs.csv")

raw_df <- fread(csv_path) %>% as_tibble()

get_num <- function(df, cols, default = NA_real_) {
  hit <- intersect(cols, names(df))
  if (length(hit) == 0) rep(default, nrow(df)) else as.numeric(df[[hit[1]]])
}

sld <- raw_df %>%
  filter(!is.na(HH) & HH > 0) %>%
  mutate(
    GEOID = paste0(
      str_pad(as.character(STATEFP), 2, "left", "0"),
      str_pad(as.character(COUNTYFP), 3, "left", "0"),
      str_pad(as.character(TRACTCE), 6, "left", "0"),
      str_pad(as.character(BLKGRPCE), 1, "left", "0")
    ),
    Tract_FIPS   = factor(substr(GEOID, 1, 11)),
    County_FIPS  = factor(substr(GEOID, 1, 5)),
    Jurisdiction = if_else(substr(GEOID, 1, 2) == "19", "Council Bluffs (IA)", "Omaha (NE)"),
    County_Name  = case_when(
      County_FIPS == "31055" ~ "Douglas County, NE",
      County_FIPS == "31153" ~ "Sarpy County, NE",
      County_FIPS == "19155" ~ "Pottawattamie County, IA",
      TRUE ~ "Other"
    ),
    Auto0        = coalesce(get_num(., c("AutoOwn0", "AUTOOWN0")), 0),
    Auto1        = coalesce(get_num(., c("AutoOwn1", "AUTOOWN1")), 0),
    Auto2p       = coalesce(get_num(., c("AutoOwn2p", "AUTOOWN2P")), 0),
    Avg_Vehicles = ((0 * Auto0) + (1 * Auto1) + (2 * Auto2p)) / as.numeric(HH),
    Pct_ZeroCar  = (Auto0 / as.numeric(HH)) * 100,
    D1A          = get_num(., "D1A"),
    D1B          = get_num(., "D1B"),
    D1C          = get_num(., "D1C"),
    D2A_JPHH     = get_num(., "D2A_JPHH"),
    D2A_EPHHM    = get_num(., "D2A_EPHHM"),
    D2B_E8MIX    = get_num(., "D2B_E8MIX"),
    D3A          = get_num(., "D3A"),
    D3B          = get_num(., "D3B"),
    NatWalkInd   = get_num(., c("NatWalkInd", "NATWALKIND")),
    D4A_raw      = get_num(., "D4A"),
    D4A_clean    = if_else(is.na(D4A_raw) | D4A_raw < 0, NA_real_, D4A_raw),
    D4A_capped   = if_else(is.na(D4A_raw) | D4A_raw < 0, 3000, D4A_raw),
    D4A_Ranked   = get_num(., c("D4A_Ranked", "D4A_RANKED")),
    D4C_raw      = get_num(., "D4C"),
    D4C_clean    = if_else(is.na(D4C_raw) | D4C_raw < 0, NA_real_, D4C_raw),
    D4D_raw      = get_num(., "D4D"),
    D4D_capped   = if_else(is.na(D4D_raw) | D4D_raw < 0, 0, D4D_raw),
    D5AR_raw     = get_num(., "D5AR"),
    D5AR_clean   = if_else(is.na(D5AR_raw) | D5AR_raw < 0, NA_real_, D5AR_raw),
    D5CR_raw     = get_num(., "D5CR"),
    D5CR_clean   = if_else(is.na(D5CR_raw) | D5CR_raw < 0, NA_real_, D5CR_raw),
    D5CRI        = get_num(., "D5CRI"),
    MedIncome    = get_num(., c("MedIncome", "MEDINCOME")),
    Pct_LowInc   = get_num(., c("Pct_LowInc", "PCT_LOWINC", "R_PCTLOWWAGE")) * 100,
    Transit_Disparity = MedIncome / (D4A_capped + 1)
  )

# 2. K-MEANS ARCHETYPES, RANDOM FOREST & PRECOMPUTED PDPs ----------------------
set.seed(402)
cl_in <- sld %>%
  select(GEOID, D1B, D1C, D2A_EPHHM, D3B, D4A_Ranked, D5CRI) %>%
  mutate(across(c(D1B, D1C, D3B), ~log1p(pmax(.x, 0)))) %>%
  drop_na()
km <- kmeans(scale(cl_in[-1]), centers = 5, nstart = 50)
cl_in$cid <- km$cluster
cen <- as_tibble(km$centers) %>% mutate(cid = row_number())
c_per <- cen %>% arrange(D1B) %>% slice(1) %>% pull(cid)
c_cor <- cen %>% filter(cid != c_per) %>% arrange(desc(D1C + D4A_Ranked + D3B)) %>% slice(1) %>% pull(cid)
c_tre <- cen %>% filter(!cid %in% c(c_per, c_cor)) %>% arrange(desc(D4A_Ranked)) %>% slice(1) %>% pull(cid)
c_mix <- cen %>% filter(!cid %in% c(c_per, c_cor, c_tre)) %>% arrange(desc(D2A_EPHHM)) %>% slice(1) %>% pull(cid)
c_aut <- cen %>% filter(!cid %in% c(c_per, c_cor, c_tre, c_mix)) %>% pull(cid)

arch_map <- setNames(
  c("Transit-Accessible Mixed-Use Centers", "Transit-Served Residential Areas",
    "Transit-Poor Mixed-Use Areas", "Auto-Oriented Residential Areas", "Low-Density Peripheral Areas"),
  c(c_cor, c_tre, c_mix, c_aut, c_per)
)
sld <- sld %>%
  left_join(cl_in %>% transmute(GEOID, Archetype = factor(arch_map[as.character(cid)])), by = "GEOID")

set.seed(402)
mod_df <- sld %>%
  select(GEOID, Tract_FIPS, County_FIPS, Avg_Vehicles, D1A, D1C, D2B_E8MIX, D3B,
         D4A = D4A_capped, D4D = D4D_capped, MedIncome, Pct_LowInc, NatWalkInd, Transit_Disparity)
spl <- initial_split(mod_df, prop = 0.80, strata = County_FIPS)
train_df <- training(spl)
rec <- recipe(Avg_Vehicles ~ ., data = train_df) %>%
  update_role(GEOID, Tract_FIPS, County_FIPS, new_role = "ID") %>%
  step_impute_median(all_numeric_predictors()) %>%
  step_nzv(all_numeric_predictors())
wf <- workflow() %>%
  add_recipe(rec) %>%
  add_model(rand_forest(mtry = 4, trees = 500, min_n = 5) %>%
              set_engine("ranger", importance = "impurity") %>%
              set_mode("regression"))
fin_fit <- last_fit(wf, split = spl)
fit_wf  <- extract_workflow(fin_fit)
rf_imp  <- extract_fit_engine(fin_fit)$variable.importance

# Precompute Partial Dependence Plots once for fast tab switching
pdp_d1a <- map_dfr(
  seq(min(train_df$D1A, na.rm = TRUE), max(train_df$D1A, na.rm = TRUE), length.out = 25),
  function(v) {
    tmp <- train_df; tmp$D1A <- v
    tibble(x = v, y = mean(predict(fit_wf, tmp)$.pred, na.rm = TRUE))
  }
)

pdp_d4a <- map_dfr(
  seq(0, 3000, length.out = 25),
  function(v) {
    tmp <- train_df; tmp$D4A <- v
    tibble(x = v, y = mean(predict(fit_wf, tmp)$.pred, na.rm = TRUE))
  }
)

q75_zc   <- quantile(sld$Pct_ZeroCar, 0.75, na.rm = TRUE)
med_d5cr <- median(sld$D5CR_clean, na.rm = TRUE)

gap_levels <- c(
  "Flagged Gap Candidate: Low Job Access (47)",
  "Higher Car-Free: Missing Job Data (51)",
  "Higher Car-Free: Adequate Job Access (84)",
  "Not Higher Car-Free (<8.68%)"
)

sld <- sld %>%
  bind_cols(predict(fit_wf, mod_df) %>% rename(Pred_Vehicles = .pred)) %>%
  mutate(
    Vehicle_Residual = Avg_Vehicles - Pred_Vehicles,
    CarFree_Group = if_else(Pct_ZeroCar >= q75_zc, "Higher Car-Free (≥8.68%)", "Lower Car-Free (<8.68%)"),
    Gap_Candidate = factor(
      case_when(
        Pct_ZeroCar < q75_zc  ~ "Not Higher Car-Free (<8.68%)",
        is.na(D5CR_clean)     ~ "Higher Car-Free: Missing Job Data (51)",
        D5CR_clean < med_d5cr ~ "Flagged Gap Candidate: Low Job Access (47)",
        TRUE                  ~ "Higher Car-Free: Adequate Job Access (84)"
      ),
      levels = gap_levels
    ),
    need_c  = ntile(Pct_ZeroCar, 3),
    acc_c   = if_else(!is.na(D5CR_clean), ntile(rank(D5CR_clean, ties.method = "min"), 3), NA_integer_),
    Biv_Grp = if_else(!is.na(need_c) & !is.na(acc_c), paste0(need_c, "-", acc_c), NA_character_)
  )

# 3. SPATIAL BOUNDARIES (Direct Census ZIPs — Zero API Key Needed) ------------
ne_bg <- st_read("/vsizip//vsicurl/https://www2.census.gov/geo/tiger/GENZ2010/gz_2010_31_150_00_500k.zip", quiet = TRUE) %>%
  filter(COUNTY %in% c("055", "153"))
ia_bg <- st_read("/vsizip//vsicurl/https://www2.census.gov/geo/tiger/GENZ2010/gz_2010_19_150_00_500k.zip", quiet = TRUE) %>%
  filter(COUNTY == "155")

metro_sf <- bind_rows(ne_bg, ia_bg) %>%
  mutate(GEOID = paste0(STATE, COUNTY, TRACT, BLKGRP)) %>%
  st_transform(4326) %>%
  inner_join(sld, by = "GEOID")

# 4. CATALOG OF FIGURES (ORDERED: EDA -> 5 Ds -> SYNTHESIS) --------------------
figures_catalog <- list(
  # --- PART 1: PRELIMINARY EDA ---
  "eda1_walk" = list(
    type = "map", var = "NatWalkInd", title = "1. EDA — National Walkability Index (1–20)",
    pal_type = "num", colors = viridisLite::cividis(256),
    tip_label = "Walkability Index",
    desc = "National Walkability Index (NatWalkInd): Composite index evaluating overall pedestrian friendliness based on density, diversity, and design. Scale: 1 = Least Walkable (Auto-Dependent Car Suburb); 20 = Most Walkable (Pedestrian-Oriented Urban Core). Across the bi-state metropolitan area, Omaha block groups exhibit significantly superior walkability compared to Council Bluffs, peaking along Omaha's urban core corridors."
  ),
  "eda2_int" = list(
    type = "map", var = "D3A", title = "1. EDA — Total Street Intersection Density (D3A)",
    pal_type = "num", colors = viridisLite::viridis(256),
    tip_label = "Intersection Density (D3A)",
    desc = "Street Intersection Density, Total (D3A): Total multi-leg street intersections per square mile of unprotected land. Findings from these distributions show Council Bluffs has lower intersection density and a more dispersed street pattern consistent with car-based development, whereas well-connected street grids in East and Central Omaha allow more pedestrian pathways to nearby stops and commerce."
  ),
  "eda3_jphh" = list(
    type = "map", var = "D2A_JPHH", title = "1. EDA — Jobs-to-Housing Ratio (D2A_JPHH)",
    pal_type = "num", colors = viridisLite::plasma(256),
    tip_label = "Jobs-to-Housing Ratio (D2A_JPHH)",
    desc = "Employment Diversity / Jobs-to-Household Ratio (D2A_JPHH): Ratio of jobs to households within the block group, capturing localized mixed-use balance. Analysis across the bi-state area confirms inequity exists between Omaha and Council Bluffs across seven of the eight indicators; the only exception was an even number of jobs to households on both sides."
  ),
  "eda4_d4a" = list(
    type = "map", var = "D4A_clean", title = "1. EDA — Distance to Nearest Transit Stop (Meters)",
    pal_type = "num", colors = viridisLite::magma(256, direction = -1),
    tip_label = "Distance to Transit Stop (m)",
    desc = "Distance to Nearest Transit Stop (D4A): Distance (in meters) from the block group population centroid to the nearest transit stop (grey indicates no GTFS transit coverage). The SLD makes use of sentinel values ('-99999') for the 365 census block groups that have no reported regional transit coverage. Omaha block groups have far closer proximity to physical transit stops than Council Bluffs."
  ),
  "eda5_zc" = list(
    type = "map", var = "Pct_ZeroCar", title = "1. EDA — Zero-Vehicle Households (%)",
    pal_type = "num", colors = viridisLite::inferno(256),
    tip_label = "Zero-Vehicle Households (%)",
    desc = "Zero-Car Household Share (Pct_AO0): Proportion of households with no available vehicle. The distribution for car ownership shows the majority of households have at least one vehicle; however, a small collection of block groups in Downtown, Midtown, North Omaha, South Omaha, and central Council Bluffs have disproportionately high concentrations of zero-vehicle households."
  ),

  # --- PART 2: THE 5 Ds ---
  "d1_map_res" = list(
    type = "map", var = "D1A", title = "2. D1 Density — Gross Residential Density (Units/Acre)",
    pal_type = "num", colors = "YlGnBu",
    tip_label = "Residential Density (units/ac)",
    desc = "Gross Residential Density (D1A): Housing units per acre of unprotected land. Higher values indicate denser residential settlement. Compact residential clustering combined with physical proximity to public transit acts as the fundamental barrier to car dependency, whereas low-density single-family residential developments in West Omaha, Bellevue, and Sarpy require auto dependency due to the distance of daily destinations."
  ),
  "d1_pdp_res" = list(
    type = "plot", title = "2. D1 Density — Residential Density Tipping Point (PDP)",
    desc = "Across low-density suburban and exurban environments (<3.5 housing units per acre), predicted vehicle ownership remains high. The most interesting aspect of the plot occurs between approximately 4 and 7.5 housing units per acre, where predicted vehicle ownership drops significantly from 1.55 down to 1.25 vehicles per household. Across a standard block group of 500 households, this decline of about 0.30 vehicles per household removes roughly 150 personal automobiles from the local transportation network. Rather than requiring high-density high-rises, local municipalities can achieve significant reductions in auto dependency by enabling middle housing density at around 8 units per acre."
  ),
  "d2_map_arch" = list(
    type = "map", var = "Archetype", title = "2. D2 Diversity — Five Neighborhood Archetypes",
    pal_type = "cat_arch", colors = c("#1b9e77", "#7570b3", "#d95f02", "#e7298a", "#66a61e"),
    tip_label = "Archetype",
    desc = "Low-density peripheral areas dominate the outer portions of the study region, while transit-accessible mixed-use centers and transit-served residential areas are concentrated in the developed urban core. Auto-oriented residential areas and transit-poor mixed-use areas form important transition zones between these conditions. Transit-poor mixed-use areas may be promising candidates for improved fixed-route connections because housing and destinations are already present but transit access remains weak."
  ),
  "d2_plot_z" = list(
    type = "plot", title = "2. D2 Diversity — Standardized Archetype Z-Score Profiles",
    desc = "Values above zero indicate that a neighborhood type is above the regional average for that characteristic; values below zero indicate that it is below the regional average. The five types have different planning implications: (1) Transit-poor mixed-use areas contain a useful mix of housing and employment but have comparatively weak transit access; (2) Transit-served residential areas are relatively dense residential neighborhoods with better transit access; (3) Low-density peripheral areas have low density and weak transit access; (4) Auto-oriented residential areas have moderate-to-high density but limited land-use mix; and (5) Transit-accessible mixed-use centers combine employment, mixed land uses, street connectivity, and strong job access."
  ),
  "d2_plot_zc" = list(
    type = "plot", title = "2. D2 Diversity — Zero-Car Household Share by Archetype",
    desc = "Households without vehicles are not distributed evenly across the five neighborhood types. Transit-accessible mixed-use centers have the largest average share of households without a vehicle, approximately 9.7%, followed by transit-served residential areas at approximately 8.3%. The corresponding averages are approximately 4.8% in transit-poor mixed-use areas, 3.2% in auto-oriented residential areas, and 2.8% in low-density peripheral areas. For planners, this finding supports maintaining reliable service in transit-accessible centers and transit-served residential areas, where reductions could disproportionately affect households without vehicles."
  ),
  "d3_map_ped" = list(
    type = "map", var = "D3B", title = "2. D3 Design — Pedestrian Street Intersection Density (D3B)",
    pal_type = "num", colors = "Greens",
    tip_label = "Pedestrian Intersections (D3B)",
    desc = "Street Intersection Density (D3B): Pedestrian-oriented street grid density (intersections with 3 or more legs per square mile). Higher values reflect a tighter, more interconnected street grid conducive to walking. Well-connected street grids with frequent intersection density allow more pedestrian pathways to nearby stops and commerce, whereas cul-de-sac street layouts make automobile reliance the expected default."
  ),
  "d3_plot_scatter" = list(
    type = "plot", title = "2. D3 Design — Zero-Car Share vs. Walkability & Density",
    desc = "To see how neighborhood layout is related to car-free living, this figure compares the share of zero-car households against walkability and residential density. For both indicators, the percent of zero-car households increases as housing gets denser, and car ownership is lower in areas with a higher walkability index as individuals are less reliant on cars for transportation. Zero-car households are more common in the dense residential core of Omaha where walkability is high."
  ),
  "d4_map_freq" = list(
    type = "map", var = "D4C_clean", title = "2. D4 Distance — Evening Peak Transit Frequency (D4C)",
    pal_type = "num", colors = "Oranges",
    tip_label = "Peak Transit Frequency (D4C)",
    desc = "Peak-Period Transit Service Frequency (D4C): Scheduled transit service frequency during the weekday evening peak period for qualifying nearby stops. Higher-car-free neighborhoods tended to have greater evening peak service frequency (median 3.00 versus 1.33 in the available records), concentrated along Omaha's primary transit corridors."
  ),
  "d4_pdp_dist" = list(
    type = "plot", title = "2. D4 Distance — Transit Stop Walking Threshold (PDP)",
    desc = "For Distance to Nearest Transit Stop, the Partial Dependence Plot shows a sharp incline at 500 meters. 400 meters, or roughly 0.25 miles, represents a standard 5-minute walking distance, where predicted auto ownership reaches its lowest levels at around 1.38 to 1.42 vehicles per household. The sharp upward trajectory immediately following marks a behavioral threshold where physical distance exceeds pedestrian walking tolerance, plateauing around 1.58 vehicles per household. Expanding route coverage or micro-transit feeder systems within this 400 to 800 meter range yields the highest dividend in reducing forced car ownership."
  ),
  "d5_map_transit" = list(
    type = "map", var = "D5CR_clean", title = "2. D5 Destination — 45-Minute Transit Job Accessibility (D5CR)",
    pal_type = "num", colors = "YlOrRd",
    tip_label = "45-Min Transit Jobs (D5CR)",
    desc = "Transit Regional Job Accessibility (D5CR): Total regional employment accessible within a 45-minute commute via public transit. Higher-car-free neighborhoods with usable transit records had a substantially higher median modeled job-access score than other observed neighborhoods (29,142 versus 6,031). However, the 45-minute commute window applies a fixed ceiling that may not reflect Council Bluffs residents who must undertake daily interstate commutes beyond 45 minutes."
  ),
  "d5_map_gap" = list(
    type = "map", var = "Gap_Candidate", title = "2. D5 Destination — Transit-Gap Screening Candidates (47)",
    pal_type = "cat_gap", colors = c("#d73027", "#fc8d59", "#4575b4", "#e0e0e0"),
    tip_label = "Screening Status",
    desc = "To identify potential transit-to-employment mismatches, block groups had to have at least 8.68% car-free households (upper quartile) and a valid modeled transit job-access score below the study-area median (9,975). Forty-seven of the 131 higher-car-free block groups with available scores (about 36%) met both conditions, while 51 others could not be screened because data were missing. These 47 locations represent an initial review list for planners, not verified transit deserts."
  ),
  "d5_plot_cov" = list(
    type = "plot", title = "2. D5 Destination — Transit Job Data Coverage & Gap Breakdown",
    desc = "Transit job-access data were available for 341 of 497 block groups in Douglas County, 20 of 137 in Sarpy County, and only 1 of 93 in Pottawattamie County. Missing observations reflect an important limitation of the historical schedule-based source; they do not establish that transit service is absent. A regional planning agency should obtain current, consistent GTFS transit schedules for both sides of the state line before evaluating which jurisdiction is better served."
  ),

  # --- PART 3: SYNTHESIS & EQUITY OUTCOMES ---
  "syn_map_res" = list(
    type = "map", var = "Vehicle_Residual", title = "3. Synthesis — Car Ownership Gap (RF Residual)",
    pal_type = "div_res", colors = c("#2e7d32", "#ffffff", "#c62828"),
    tip_label = "Car Gap (Actual - Predicted)",
    desc = "This map illustrates the 'Car Ownership Gap.' Green blocks dominate East and Central Omaha (Midtown, Downtown, Creighton/UNMC), showing fewer cars than expected. Red blocks indicate more cars than expected, reflecting forced auto ownership. The prominent cluster of deep red around 72nd Street and Center Street represents the metro's primary transit gap, where auto reliance vastly exceeds neighborhood expectations and residents face a compulsory 'car tax.'"
  ),
  "syn_map_biv" = list(
    type = "map", var = "Biv_Grp", title = "3. Synthesis — Bivariate Transit Equity (Need vs. Access)",
    pal_type = "biv",
    colors = c("1-1"="#e8e8e8","1-2"="#b0d5df","1-3"="#64acbe",
               "2-1"="#e4acac","2-2"="#ad9ea5","2-3"="#627f8c",
               "3-1"="#c85a5a","3-2"="#985356","3-3"="#564249"),
    tip_label = "Need vs. Access",
    desc = "This figure cross-references percentage of households with no car against functional transit supply (jobs accessible via transit). Critical transit deserts are the bright red blocks (3-1) with high proportions of zero-car households and low transit-accessible jobs, seen in Council Bluffs neighborhoods bordering the river and portions of North and South Omaha. In contrast, dark plum blocks (3-3) along Omaha's Dodge Street represent low car ownership buffered by high transit job access."
  ),
  "syn_plot_imp" = list(
    type = "plot", title = "3. Synthesis — Random Forest Feature Importance",
    desc = "The Random Forest model demonstrated the strongest generalization across all metrics (test set RMSE = 0.212, R² = 0.374, MAE = 0.168). Leading the Gini impurity rankings are Gross Residential Density (9.88) and Distance to Nearest Transit Stop (9.67), followed by National Walkability Index (5.96), Gross Employment Density (5.19), Street Intersection Density (4.26), Transit Service Frequency (4.16), and Employment & Housing Mix (3.58). Rather than consumer choice driven by income, housing density and transit proximity govern regional mobility."
  ),
  "syn_plot_dist" = list(
    type = "plot", title = "3. Synthesis — Omaha vs. Council Bluffs Distributions",
    desc = "Rather than a smooth gradient peaking at the metropolitan core, connectivity and transit services drop off starkly at the Missouri River boundary. Two-tailed Mann-Whitney U tests with Bonferroni adjustment confirm statistically significant inequity between Omaha and Council Bluffs across seven of the eight indicators. Council Bluffs residents have lower walkability, longer walking distances to stops, and restricted access to jobs via transit, leaving car-free Iowa households even more vulnerable."
  )
)

# 5. UI ------------------------------------------------------------------------
ui <- page_sidebar(
  title = "Mapping the Transit Gap: Omaha–Council Bluffs",
  theme = bs_theme(version = 5, bootswatch = "flatly", primary = "#1A3B5C"),
  sidebar = sidebar(
    width = 410,
    selectInput(
      "fig_choice",
      "Select Figure:",
      choices = list(
        "1. Preliminary EDA" = c(
          "Walkability Index"                        = "eda1_walk",
          "Street Intersection Density"              = "eda2_int",
          "Jobs-to-Housing Ratio"                    = "eda3_jphh",
          "Distance to Transit Stop"                 = "eda4_d4a",
          "Zero-Vehicle Households %"                = "eda5_zc"
        ),
        "2A. D1 — Density" = c(
          "Map: Gross Residential Density"           = "d1_map_res",
          "Chart: Residential Density Tipping Point" = "d1_pdp_res"
        ),
        "2B. D2 — Diversity" = c(
          "Map: Five Neighborhood Archetypes"        = "d2_map_arch",
          "Chart: Archetype Z-Score Profiles"        = "d2_plot_z",
          "Chart: Zero-Car Share by Archetype"       = "d2_plot_zc"
        ),
        "2C. D3 — Design" = c(
          "Map: Pedestrian Intersections"            = "d3_map_ped",
          "Chart: Zero-Car vs. Walkability & Density"= "d3_plot_scatter"
        ),
        "2D. D4 — Distance to Transit" = c(
          "Map: Peak Transit Frequency"              = "d4_map_freq",
          "Chart: Stop Walking Threshold (PDP)"      = "d4_pdp_dist"
        ),
        "2E. D5 — Destination Accessibility" = c(
          "Map: 45-Min Transit Job Access"           = "d5_map_transit",
          "Map: Transit-Gap Candidates (47)"         = "d5_map_gap",
          "Chart: County Data Coverage Breakdown"    = "d5_plot_cov"
        ),
        "3. Synthesis & Equity Outcomes" = c(
          "Map: Car Ownership Gap"                   = "syn_map_res",
          "Map: Bivariate Transit Equity (3×3)"      = "syn_map_biv",
          "Chart: Random Forest Feature Importance"  = "syn_plot_imp",
          "Chart: Omaha vs. Council Bluffs Density"  = "syn_plot_dist"
        )
      ),
      selected = "eda1_walk"
    ),
    hr(),
    h6("Associated Findings & Interpretation"),
    uiOutput("finding_paragraph")
  ),
  card(
    full_screen = TRUE,
    card_header(uiOutput("visual_header")),
    uiOutput("visual_panel")
  )
)

# 6. SERVER --------------------------------------------------------------------
server <- function(input, output, session) {

  output$visual_header <- renderText({
    figures_catalog[[input$fig_choice]]$title
  })

  output$finding_paragraph <- renderUI({
    meta <- figures_catalog[[input$fig_choice]]
    div(
      style = "background-color: #f8f9fa; padding: 14px; border-left: 4px solid #1A3B5C; border-radius: 4px; font-size: 0.93rem; line-height: 1.55;",
      p(class = "mb-0", meta$desc)
    )
  })

  output$visual_panel <- renderUI({
    meta <- figures_catalog[[input$fig_choice]]
    if (meta$type == "map") {
      leafletOutput("active_map", height = "650px")
    } else {
      plotlyOutput("active_plot", height = "620px")
    }
  })

  output$active_map <- renderLeaflet({
    df   <- metro_sf
    meta <- figures_catalog[[input$fig_choice]]
    req(meta$type == "map")

    m_base <- leaflet(df) %>%
      addTiles() %>%
      setView(lng = -96.02, lat = 41.25, zoom = 11)

    if (nrow(df) == 0) return(m_base)

    vals <- df[[meta$var]]

    # Format ONLY the active figure's value for hover tooltips
    fmt_val <- if (is.numeric(vals)) {
      if (meta$var == "Pct_ZeroCar") {
        ifelse(is.na(vals), "No data", paste0(round(vals, 1), "%"))
      } else if (meta$var == "Vehicle_Residual") {
        ifelse(is.na(vals), "No data", sprintf("%+.2f veh/HH", vals))
      } else if (meta$var == "D4A_clean") {
        ifelse(is.na(vals), "No Stop / Missing", paste0(format(round(vals), big.mark = ","), " m"))
      } else if (meta$var == "D5CR_clean") {
        ifelse(is.na(vals), "Missing", format(round(vals), big.mark = ","))
      } else {
        ifelse(is.na(vals), "No data", format(round(vals, 2), big.mark = ","))
      }
    } else {
      ifelse(is.na(vals), "No data", as.character(vals))
    }

    tips <- sprintf(
      "<strong>GEOID: %s</strong> (%s)<br/><b>%s:</b> %s",
      df$GEOID, df$Jurisdiction, meta$tip_label, fmt_val
    ) %>% lapply(htmltools::HTML)

    lbl_opts <- labelOptions(
      noHide = FALSE,
      direction = "auto",
      opacity = 0.95
    )

    if (meta$pal_type == "num") {
      pal <- colorNumeric(meta$colors, domain = vals, na.color = "#d9d9d9")
      m_base %>%
        addPolygons(fillColor = ~pal(vals), fillOpacity = 0.78, color = "#555", weight = 0.5,
                    label = tips, labelOptions = lbl_opts,
                    highlightOptions = highlightOptions(weight = 2, color = "#000", bringToFront = TRUE)) %>%
        addLegend("bottomright", pal = pal, values = vals, title = meta$title, opacity = 0.85)
    } else if (meta$pal_type == "div_res") {
      lim <- max(abs(vals), na.rm = TRUE)
      pal <- colorNumeric(meta$colors, domain = c(-lim, lim))
      m_base %>%
        addPolygons(fillColor = ~pal(vals), fillOpacity = 0.78, color = "#555", weight = 0.5,
                    label = tips, labelOptions = lbl_opts,
                    highlightOptions = highlightOptions(weight = 2, color = "#000", bringToFront = TRUE)) %>%
        addLegend("bottomright", pal = pal, values = vals, title = "Actual - Predicted", opacity = 0.85)
    } else if (meta$pal_type == "cat_arch") {
      pal <- colorFactor(meta$colors, domain = levels(metro_sf$Archetype))
      m_base %>%
        addPolygons(fillColor = ~pal(vals), fillOpacity = 0.78, color = "#555", weight = 0.5,
                    label = tips, labelOptions = lbl_opts,
                    highlightOptions = highlightOptions(weight = 2, color = "#000", bringToFront = TRUE)) %>%
        addLegend("bottomright", pal = pal, values = vals, title = "Archetype", opacity = 0.85)
    } else if (meta$pal_type == "cat_gap") {
      pal <- colorFactor(meta$colors, levels = gap_levels)
      m_base %>%
        addPolygons(fillColor = ~pal(vals), fillOpacity = 0.78, color = "#555", weight = 0.5,
                    label = tips, labelOptions = lbl_opts,
                    highlightOptions = highlightOptions(weight = 2, color = "#000", bringToFront = TRUE)) %>%
        addLegend("bottomright", pal = pal, values = vals, title = "Screening Status", opacity = 0.85)
    } else if (meta$pal_type == "biv") {
      pal <- colorFactor(unname(meta$colors), levels = names(meta$colors), na.color = "#cccccc")
      m_base %>%
        addPolygons(fillColor = ~pal(vals), fillOpacity = 0.82, color = "#555", weight = 0.5,
                    label = tips, labelOptions = lbl_opts,
                    highlightOptions = highlightOptions(weight = 2, color = "#000", bringToFront = TRUE)) %>%
        addLegend("bottomright",
                  colors = c("#c85a5a", "#564249", "#64acbe", "#e8e8e8", "#cccccc"),
                  labels = c("3-1: Critical Transit Desert", "3-3: Well-Served Core",
                             "1-3: Low Need / High Access", "1-1: Low Need / Low Access", "Missing Data"),
                  title = "Need vs. Access", opacity = 0.85)
    }
  })

  output$active_plot <- renderPlotly({
    id <- input$fig_choice
    df <- sld

    if (id == "d1_pdp_res") {
      p <- ggplot(pdp_d1a, aes(x, y)) +
        annotate("rect", xmin = 4, xmax = 7.5, ymin = -Inf, ymax = Inf, alpha = 0.15, fill = "#2e7d32") +
        geom_line(color = "#2b5c8f", linewidth = 1.2) + geom_point(color = "#2b5c8f", size = 2.5) +
        labs(x = "Gross Residential Density (Housing Units / Acre)", y = "Predicted Avg Vehicles per Household") +
        theme_minimal(base_size = 12)
      ggplotly(p)

    } else if (id == "d2_plot_z") {
      z_df <- df %>%
        filter(!is.na(Archetype)) %>%
        mutate(
          `Pop Density` = as.numeric(scale(log1p(pmax(D1B, 0)))),
          `Emp Density` = as.numeric(scale(log1p(pmax(D1C, 0)))),
          `Job-HH Mix`  = as.numeric(scale(D2A_EPHHM)),
          `Grid Design` = as.numeric(scale(log1p(pmax(D3B, 0)))),
          `Transit Rank`= as.numeric(scale(D4A_Ranked)),
          `Auto Access` = as.numeric(scale(D5CRI))
        ) %>%
        group_by(Archetype) %>%
        summarise(across(c(`Pop Density`, `Emp Density`, `Job-HH Mix`, `Grid Design`, `Transit Rank`, `Auto Access`),
                         ~mean(.x, na.rm = TRUE)), .groups = "drop") %>%
        pivot_longer(-Archetype, names_to = "Feature", values_to = "Z")
      p <- ggplot(z_df, aes(Feature, Z, fill = Archetype)) +
        geom_col(position = "dodge") + geom_hline(yintercept = 0, linetype = "dashed") + coord_flip() +
        scale_fill_brewer(palette = "Dark2") +
        labs(x = NULL, y = "Mean Z-Score (Relative to Regional Mean)", fill = NULL) +
        theme_minimal(base_size = 11)
      ggplotly(p) %>% layout(legend = list(orientation = "h", y = -0.2))

    } else if (id == "d2_plot_zc") {
      p <- ggplot(df %>% filter(!is.na(Archetype)), aes(Archetype, Pct_ZeroCar, fill = Archetype)) +
        geom_boxplot(alpha = 0.8) + coord_flip() + scale_fill_brewer(palette = "Dark2") +
        labs(x = NULL, y = "Zero-Vehicle Households (%)") + theme_minimal(base_size = 12) + theme(legend.position = "none")
      ggplotly(p)

    } else if (id == "d3_plot_scatter") {
      sc <- df %>%
        select(Jurisdiction, Pct_ZeroCar, `Walkability Index (1-20)` = NatWalkInd, `Residential Density (D1A)` = D1A) %>%
        pivot_longer(-c(Jurisdiction, Pct_ZeroCar), names_to = "Metric", values_to = "Val") %>%
        filter(!is.na(Pct_ZeroCar), !is.na(Val))
      p <- ggplot(sc, aes(Val, Pct_ZeroCar, color = Jurisdiction, fill = Jurisdiction)) +
        geom_point(alpha = 0.28, size = 1.4) + geom_smooth(method = "loess", se = TRUE, alpha = 0.2) +
        facet_wrap(~ Metric, scales = "free_x") + scale_y_continuous(limits = c(0, 75)) +
        scale_color_manual(values = c("Council Bluffs (IA)" = "#8B0000", "Omaha (NE)" = "#1A3B5C")) +
        scale_fill_manual(values = c("Council Bluffs (IA)" = "#B24C4C", "Omaha (NE)" = "#3A6B88")) +
        labs(x = "Indicator Value", y = "Zero-Vehicle Households (%)", color = NULL, fill = NULL) +
        theme_minimal(base_size = 11)
      ggplotly(p) %>% layout(legend = list(orientation = "h", y = -0.15))

    } else if (id == "d4_pdp_dist") {
      p <- ggplot(pdp_d4a, aes(x, y)) +
        annotate("rect", xmin = 400, xmax = 800, ymin = -Inf, ymax = Inf, alpha = 0.15, fill = "#c62828") +
        geom_line(color = "#d95f02", linewidth = 1.2) + geom_point(color = "#d95f02", size = 2.5) +
        labs(x = "Distance to Nearest Transit Stop (Meters)", y = "Predicted Avg Vehicles per Household") +
        theme_minimal(base_size = 12)
      ggplotly(p)

    } else if (id == "d5_plot_cov") {
      cov_df <- df %>%
        group_by(County_Name) %>%
        summarise(`Valid Transit Job Score` = sum(!is.na(D5CR_clean)),
                  `Missing Schedule Data`     = sum(is.na(D5CR_clean)), .groups = "drop") %>%
        pivot_longer(-County_Name, names_to = "Status", values_to = "Blocks")
      p <- ggplot(cov_df, aes(County_Name, Blocks, fill = Status)) +
        geom_col(width = 0.55) +
        scale_fill_manual(values = c("Valid Transit Job Score" = "#2e7d32", "Missing Schedule Data" = "#bdbdbd")) +
        labs(x = NULL, y = "Number of Census Block Groups", fill = NULL) +
        theme_minimal(base_size = 12)
      ggplotly(p)

    } else if (id == "syn_plot_imp") {
      lbls <- c("D1A"="D1: Residential Density", "D1C"="D1: Employment Density",
                "D2B_E8MIX"="D2: Job-Housing Mix", "D3B"="D3: Intersection Density",
                "D4A"="D4: Stop Distance", "D4D"="D4: Transit Frequency",
                "NatWalkInd"="D3: Walkability Index", "MedIncome"="Median Income",
                "Pct_LowInc"="Low-Income Share", "Transit_Disparity"="Income-to-Transit Ratio")
      imp_df <- tibble(Feature = names(rf_imp), Imp = rf_imp) %>%
        mutate(Label = coalesce(lbls[Feature], Feature))
      p <- ggplot(imp_df, aes(reorder(Label, Imp), Imp)) +
        geom_col(fill = "#1A3B5C", width = 0.65) + coord_flip() +
        labs(x = NULL, y = "Relative Predictive Power (Gini Node Impurity)") +
        theme_minimal(base_size = 11)
      ggplotly(p)

    } else if (id == "syn_plot_dist") {
      dens_df <- df %>%
        select(Jurisdiction,
               `Stop Proximity (D4A, m)` = D4A_capped,
               `Transit Job Access (D5CR)` = D5CR_clean,
               `Walkability Index` = NatWalkInd,
               `Zero-Car Households (%)` = Pct_ZeroCar) %>%
        pivot_longer(-Jurisdiction, names_to = "Indicator", values_to = "Val") %>%
        filter(!is.na(Val))
      p <- ggplot(dens_df, aes(Val, fill = Jurisdiction, color = Jurisdiction)) +
        geom_density(alpha = 0.35, linewidth = 0.8) +
        facet_wrap(~ Indicator, scales = "free", ncol = 2) +
        scale_fill_manual(values = c("Council Bluffs (IA)" = "#B24C4C", "Omaha (NE)" = "#3A6B88")) +
        scale_color_manual(values = c("Council Bluffs (IA)" = "#8B0000", "Omaha (NE)" = "#1A3B5C")) +
        labs(x = "Indicator Value", y = "Density", fill = NULL, color = NULL) +
        theme_minimal(base_size = 11)
      ggplotly(p) %>% layout(legend = list(orientation = "h", y = -0.15))
    }
  })
}

shinyApp(ui, server)