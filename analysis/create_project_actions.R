# Load libraries ----

library(tidyverse)
library(yaml)
library(here)
library(glue)
library(readr)
library(dplyr)

# Define time frame

ystart <- 2020
yend <- 2023

# Define start age for cohort included in calculating lifetime risk
agestart <- c(18, 50, 65, 80)

# Source functions ----

source("analysis/func.R")

# Define dates ----

dates <- define_dates(start_year = ystart, end_year = yend)
dates_month <- define_dates(start_year = ystart, end_year = yend, year = FALSE)

# Add covid periods
cp <- 4
covid_dates <- data.frame(start_date=c('2019-11-01', '2021-04-01', '2021-08-01'), end_date=c('2019-12-31', '2021-07-31', '2022-03-31'))
covid_dates$dataset_name <- paste(gsub('-','',covid_dates$start_date),gsub('-','',covid_dates$end_date),sep='_')
covid_needs <- c(covid_dates$dataset_name, '20200101_20201231')

# Specify defaults ----

defaults_list <- list(
  version = "5.0"
)

# Create generic action function ----

action <- function(
  name,
  run,
  dummy_data_file = NULL,
  arguments = NULL,
  needs = NULL,
  highly_sensitive = NULL,
  moderately_sensitive = NULL
) {
  outputs <- list(
    moderately_sensitive = moderately_sensitive,
    highly_sensitive = highly_sensitive
  )
  outputs[sapply(outputs, is.null)] <- NULL

  actions <- list(
    run = paste(c(run, arguments), collapse = " "),
    dummy_data_file = dummy_data_file,
    needs = needs,
    outputs = outputs
  )
  actions[sapply(actions, is.null)] <- NULL

  action_list <- list(name = actions)
  names(action_list) <- name

  action_list
}

# Create generic comment function ----

comment <- function(...) {
  list_comments <- list(...)
  comments <- map(list_comments, ~ paste0("## ", ., " ##"))
  comments
}

# Create function to convert comment "actions" in a yaml string into proper comments ----

convert_comment_actions <- function(yaml.txt) {
  yaml.txt %>%
    str_replace_all("\\\n(\\s*)\\'\\'\\:(\\s*)\\'", "\n\\1") %>%
    #str_replace_all("\\\n(\\s*)\\'", "\n\\1") %>%
    str_replace_all("([^\\'])\\\n(\\s*)\\#\\#", "\\1\n\n\\2\\#\\#") %>%
    str_replace_all("\\#\\#\\'\\\n", "\n")
}

# Create function to generate study population ----

generate_dataset <- function(start_date, end_date, dataset_name) {
  splice(
    comment(glue("Generate dataset-{dataset_name}")),
    action(
      name = glue("generate_dataset-{dataset_name}"),
      run = glue(
        "ehrql:v1 generate-dataset analysis/dataset_definition/dataset_definition.py --output output/dataset_definition/dataset-{dataset_name}.csv.gz -- --start_date {start_date} --end_date {end_date}"
      ),
      highly_sensitive = list(
        dataset = glue(
          "output/dataset_definition/dataset-{dataset_name}.csv.gz"
        )
      )
    )
  )
}

# Create function to perform calculations ----

perform_calculations <- function(dataset_name) {
  splice(
    comment(glue("Perform calculations for dataset-{dataset_name}")),
    action(
      name = glue("calculations-{dataset_name}"),
      run = glue(
        "r:v2 analysis/calculations/calculation.R"
      ),
      arguments = list(glue("{dataset_name}")),
      needs = list(glue("generate_dataset-{dataset_name}")),
      moderately_sensitive = list(
        results = glue(
          "output/calculations/results-{dataset_name}.csv"
        ),
        results_byallg = glue(
          "output/calculations/results-byallg-{dataset_name}.csv"
        )
      )
    )
  )
}

# Create function to generate dataset for lifetime risk part1
generate_dataset_liferisk_p1 <- function(start_year = ystart, end_year = yend, sage) {
  splice(
    comment(glue("Generate dataset for lifetime risk calculation from age {sage} part1")),
    action(
      name = glue("generate_dataset_liferisk_age{sage}_p1"),
      run = glue(
        "ehrql:v1 generate-dataset analysis/dataset_definition/dataset_definition_lifetime_p1.py",
        " --output output/dataset_definition/dataset-lifetime-{start_year}0101_{end_year}1231_age{sage}_p1.csv.gz",
        " -- --start_date {start_year}-01-01 --end_date {end_year}-12-31 --start_age {sage}"
      ),
      highly_sensitive = list(
        dataset = glue(
          "output/dataset_definition/dataset-lifetime-{start_year}0101_{end_year}1231_age{sage}_p1.csv.gz"
        )
      )
    )
   )
}

# Create function to generate dataset for lifetime risk part2
generate_dataset_liferisk_p2 <- function(start_year = ystart, end_year = yend, sage) {
  splice(
    comment(glue("Generate dataset for lifetime risk calculation from age {sage} part2")),
    action(
      name = glue("generate_dataset_liferisk_age{sage}"),
      run = glue(
        "ehrql:v1 generate-dataset analysis/dataset_definition/dataset_definition_lifetime_p2.py",
        " --output output/dataset_definition/dataset-lifetime-{start_year}0101_{end_year}1231_age{sage}.csv.gz",
        " -- --start_date {start_year}-01-01 --end_date {end_year}-12-31 --start_age {sage}"
      ),
      needs = list(glue("generate_dataset_liferisk_age{sage}_p1")),
      highly_sensitive = list(
        dataset = glue(
          "output/dataset_definition/dataset-lifetime-{start_year}0101_{end_year}1231_age{sage}.csv.gz"
        )
      )
    )
   )
}

# Function to calculate lifetime risk
calculate_liferisk <- function(start_year = ystart, end_year = yend, sage) {
  splice(
    comment(glue("Calculate lifetime risk from age {sage}")),
    action(
      name = glue("calculate_liferisk_age{sage}"),
      run = glue(
        "r:v2 analysis/models/lifetimerisk.R"
      ),
      arguments = glue("{start_year}0101_{end_year}1231 {sage}"),
      needs = list(glue("generate_dataset_liferisk_age{sage}")),
      moderately_sensitive = list(
        liferiskall = glue(
          "output/models/tbl_liferisk_all_{start_year}0101_{end_year}1231_age{sage}.csv"
        ),
        g_life_all = glue(
          "output/figs/fig_liferisk_all_{start_year}0101_{end_year}1231_age{sage}.png"
      ),
        liferisksex = glue(
          "output/models/tbl_liferisk_sex_{start_year}0101_{end_year}1231_age{sage}.csv"
        ),
        g_life_sex = glue(
          "output/figs/fig_liferisk_sex_{start_year}0101_{end_year}1231_age{sage}.png"
      ),
        liferiskimd = glue(
          "output/models/tbl_liferisk_imd_{start_year}0101_{end_year}1231_age{sage}.csv"
        ),
        g_life_imd = glue(
          "output/figs/fig_liferisk_imd_{start_year}0101_{end_year}1231_age{sage}.png"
      ),
        liferisketh = glue(
          "output/models/tbl_liferisk_ethnicity_{start_year}0101_{end_year}1231_age{sage}.csv"
        ),
        g_life_eth = glue(
          "output/figs/fig_liferisk_ethnicity_{start_year}0101_{end_year}1231_age{sage}.png"
      ),
        dem_comp = glue(
          "output/models/tbl_liferisk_all_demcomp_{start_year}0101_{end_year}1231_age{sage}.csv"
        ),
        g_life_all_demcomp = glue(
            "output/figs/fig_liferisk_all_demcomp_{start_year}0101_{end_year}1231_age{sage}.png"
        )
    )
  )
  )
}

# Create function to convert comment "actions" in a yaml string into proper comments ----

convert_comment_actions <- function(yaml.txt) {
  yaml.txt %>%
    str_replace_all("\\\n(\\s*)\\'\\'\\:(\\s*)\\'", "\n\\1") %>%
    #str_replace_all("\\\n(\\s*)\\'", "\n\\1") %>%
    str_replace_all("([^\\'])\\\n(\\s*)\\#\\#", "\\1\n\n\\2\\#\\#") %>%
    str_replace_all("\\#\\#\\'\\\n", "\n")
}

# Make actions list ----

actions_list <- splice(
  ## Post YAML disclaimer ----

  comment(
    "# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #",
    "DO NOT EDIT project.yaml DIRECTLY",
    "This file is created by create_project_actions.R",
    "Edit and run create_project_actions.R to update the project.yaml",
    "# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #"
  ),

  ## Generate datasets ----

  splice(
    unlist(
      lapply(
        1:nrow(dates),
        function(x) {
          generate_dataset(
            start_date = dates[x, ]$start_date,
            end_date = dates[x, ]$end_date,
            dataset_name = dates[x, ]$dataset_name
          )
        }
      ),
      recursive = FALSE
    )
  ),

  ## Perform calculations ----

  splice(
    unlist(
      lapply(
        1:nrow(dates),
        function(x) {
          perform_calculations(
            dataset_name = dates[x, ]$dataset_name
          )
        }
      ),
      recursive = FALSE
    )
  ),

  ## Fit models ----
  splice(
    comment("Fit models using yearly calculation results"),
    action(
      name = "model_full_year",
      run = glue(
        "r:v2 analysis/models/modelfullyear.R"
      ),
      arguments = glue("{ystart}_{yend}"),
      needs = lapply(ystart:yend, function(i) glue("calculations-{i}0101_{i}1231")),
      moderately_sensitive = list(
        modelresults = glue(
          "output/models/tbl_modelfull_year_{ystart}_{yend}.csv"
        ),
        g_pred = glue("output/figs/fig_preds_modelfull_year_{ystart}_{yend}.png"
        ),
        g_forest = glue("output/figs/fig_forest_modelfull_year_{ystart}_{yend}.png"
        ),
        g_heat = glue("output/figs/fig_heat_ethnicity_{ystart}_{yend}.png"
        )
      )
    )
  ),

  splice(
    comment("Fit models for covid periods"),
    action(
      name = "model_covid",
      run = glue(
        "r:v2 analysis/models/modelcovid.R"
      ),
      arguments = glue("{cp}"),
      needs = lapply(covid_needs, function(i) glue("calculations-{i}")),
      moderately_sensitive = list(
        overall = glue("output/figs/tbl_round_covid_{cp}p.csv"),
        g_covid_overall = glue("output/figs/fig_covid_overall_{cp}p.png"),
        modelresults = glue(
          "output/models/tbl_modelcovid_{cp}p.csv"
        ),
        g_est = glue("output/figs/fig_covid_modelpred_{cp}p.png"
        )      
        )
      )
    ),

  ## Plot results ----
  splice(
    comment("Plot monthly results"),
    action(
      name = "plot_month",
      run = glue(
        "r:v2 analysis/plots/plotmonth.R"
      ),
      arguments = list(paste0(ystart, "_", yend)),
      needs = lapply(dates_month$dataset_name, function(i) glue("calculations-{i}")),
      moderately_sensitive = list(
        g_round = glue(
          "output/figs/fig_round_month_{ystart}_{yend}.png"
        ),
        g_raw = glue(
          "output/figs/fig_raw_month_{ystart}_{yend}.png"
        ),
        raw_month = glue(
          "output/figs/tbl_raw_month_{ystart}_{yend}.csv"
        ),
        round_month = glue(
          "output/figs/tbl_round_month_{ystart}_{yend}.csv"
        )
      )
    )
  ),

  ## Generate annual bar plots
  splice(
    comment("Genenerate annual bar plots for dementia"),
    action(
      name = "plot_year_bar",
      run = glue(
        "r:v2 analysis/plots/plotyear.R"
      ),
      arguments = glue("{ystart}_{yend}"),
      needs = lapply(ystart:yend, function(i) glue("calculations-{i}0101_{i}1231")),
      moderately_sensitive = list(
        df = glue(
          "output/figs/tbl_round_year_{ystart}_{yend}.csv"
        ),
        g_bar = glue(
          "output/figs/fig_round_year_bar_{ystart}_{yend}.png"
        )
      )
    )
   ),

   ## Generate lifetime risk dataset part 1 ----
  splice(
    unlist(
      lapply(
        agestart,
        function(x) {
          generate_dataset_liferisk_p1(sage = x)
        }
      ),
      recursive = FALSE
    )
  ),

  ## Generate lifetime risk dataset part 2 ----
  splice(
    unlist(
      lapply(
        agestart,
        function(x) {
          generate_dataset_liferisk_p2(sage = x)
        }
      ),
      recursive = FALSE
    )
  ),

   ## Calculate lifetime risk ----
  splice(
    unlist(
      lapply(
        agestart,
        function(x) {
          calculate_liferisk(sage = x)
        }
      ),
      recursive = FALSE
    )
  ),

  ## Generate cohort summary table
  splice(
    comment("Generate cohort summary table"),
    action(
      name = "create_cohort_summary",
      run = glue(
        "r:v2 analysis/characteristics.R"
      ),
      arguments = glue("{ystart}0101_{yend}1231"),
      needs = list("generate_dataset_liferisk_age18"),
      moderately_sensitive = list(
        coh = glue(
          "output/coh/tbl_round_coh_subgroup_{ystart}0101_{yend}1231.csv"
        ),
        diag_source = glue(
          "output/coh/tbl_round_diag_source_{ystart}0101_{yend}1231.csv"
        ),
        g_source_all = glue(
          "output/figs/fig_bar_diagsource_all_{ystart}0101_{yend}1231.png"
        ),
        g_source_sex = glue(
          "output/figs/fig_bar_diagsource_sex_{ystart}0101_{yend}1231.png"
        ),
        g_source_age = glue(
          "output/figs/fig_bar_diagsource_age_{ystart}0101_{yend}1231.png"
        ),
        g_source_eth = glue(
          "output/figs/fig_bar_diagsource_ethnicity_{ystart}0101_{yend}1231.png"
        ),
        g_source_cms = glue(
          "output/figs/fig_bar_diagsource_cms_{ystart}0101_{yend}1231.png"
        ),
        g_source_imd = glue(
          "output/figs/fig_bar_diagsource_imd_{ystart}0101_{yend}1231.png"
        ),
        g_diagage_all = glue(
          "output/figs/fig_box_diagage_all_{ystart}0101_{yend}1231.png"
        ),
        g_diagage_sex = glue(
          "output/figs/fig_box_diagage_sex_{ystart}0101_{yend}1231.png"
        )
    )
    )
  ),

  # Generate datasets for COVID periods
  splice(
    unlist(
      lapply(
        1:nrow(covid_dates),
        function(x) {
          generate_dataset(
            start_date = covid_dates[x, ]$start_date,
            end_date = covid_dates[x, ]$end_date,
            dataset_name = covid_dates[x, ]$dataset_name
          )
        }
      ),
      recursive = FALSE
    )
  ),

  # Calculate metrics for COVID periods
  splice(
    unlist(
      lapply(
        1:nrow(covid_dates),
        function(x) {
          perform_calculations(
            dataset_name = covid_dates[x, ]$dataset_name
          )
        }
      ),
      recursive = FALSE
    )
  )
)



# Combine actions into project list ----

project_list <- splice(
  defaults_list,
  list(actions = actions_list)
)

# Convert list to yaml, reformat, and output a .yaml file ----

as.yaml(project_list, indent = 2) %>%
  # convert comment actions to comments
  convert_comment_actions() %>%
  # add one blank line before level 1 and level 2 keys
  str_replace_all("\\\n(\\w)", "\n\n\\1") %>%
  str_replace_all("\\\n\\s\\s(\\w)", "\n\n  \\1") %>%
  writeLines("project.yaml")

# Return number of actions ----

count_run_elements <- function(x) {
  if (!is.list(x)) {
    return(0)
  }

  # Check if any names of this list are "run"
  current_count <- sum(names(x) == "run", na.rm = TRUE)

  # Recursively check all elements in the list
  return(current_count + sum(sapply(x, count_run_elements)))
}

print(paste0(
  "YAML created with ",
  count_run_elements(actions_list),
  " actions."
))
