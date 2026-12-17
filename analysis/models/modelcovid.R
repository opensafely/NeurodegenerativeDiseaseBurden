library(data.table)
library(ggplot2)
library(patchwork)


# Define output folder 
print("Define output folder")

fs::dir_create(here::here("output/models/"))
fs::dir_create(here::here("output/figs/"))

# Source function
source("analysis/func.R")

# Specify arguments 
print('Specify arguments')

args <- commandArgs(trailingOnly = TRUE)

if (length(args) == 1) {
  iargs <- as.integer(args[[1]])
  cp <- paste0(iargs,'p')
} else {
  iargs <- 4
  cp <- '4p'
}

# Specify arguments 
print('Specify arguments')

if (iargs !=  4) stop('Check covid period setting') else {
  covid_dates <- data.frame(start_date=c('2019-11-01', '2020-01-01', '2021-04-01', '2021-08-01'), end_date=c('2019-12-31','2020-12-31', '2021-07-31', '2022-03-31'))
  covid_dates$dataset_name <- paste(gsub('-','',covid_dates$start_date),gsub('-','',covid_dates$end_date),sep='_')
}

# Read dataset
print('Read overall estimates')

df <- data.table()
for (i in covid_dates$dataset_name){
  tmp <- fread(file = paste0(
  "output/calculations/results-", i, ".csv"))
  tmp <- tmp[bygroup == "all" & category == "all"]
  period <- as.IDate(substr(i, 1, 8), format = "%Y%m%d")
  if (period == as.IDate("2019-11-01"))
    tmp[, "tp" := "Pre pandemic"]
  if (period == as.IDate("2020-01-01"))
    tmp[, "tp" := "COVID-19, no vaccination"]
  if (period == as.IDate("2021-04-01"))
    tmp[, "tp" := "Post widespread vaccination"]
  if (period == as.IDate("2021-08-01"))
    tmp[, "tp" := "After COVID-19 restrictions"]
  df <- rbind(df, tmp)
}

# Remove unused metrics
df <- df[metric!='fatality_5y']

# Apply sc rule
print('Apply sc rule')
rounded <- sc(df, 'numer', 'denom', 'metric', preserve=c('tp', 'metric', 'disease'))
fwrite(rounded, paste0('output/figs/tbl_round_covid_', cp, '.csv'), na='NA')

# Line plot for rounded rates
print('Plot overall estimates for covid')
rounded[,"tp" := factor(tp, levels = c("Pre pandemic", "COVID-19, no vaccination", 
    "Post widespread vaccination",
    "After COVID-19 restrictions"))]
g_overall <- covid_plot(rounded) 
ggsave(g_overall, filename = paste0("output/figs/fig_covid_overall", "_", cp, ".png"), width=16, units="in")

# Read dataset for subgroup characteristics
rm(df, rounded)
print('Read byallg dataset')
df <- data.table()
for (i in covid_dates$dataset_name){
  tmp <- fread(file = paste0(
  "output/calculations/results-byallg-", i, ".csv"))
  period <- as.IDate(substr(i, 1, 8), format = "%Y%m%d")
  if (period == as.IDate("2019-11-01"))
    tmp[, "tp" := "Pre pandemic"]
  if (period == as.IDate("2020-01-01"))
    tmp[, "tp" := "COVID-19, no vaccination"]
  if (period == as.IDate("2021-04-01"))
    tmp[, "tp" := "Post widespread vaccination"]
  if (period == as.IDate("2021-08-01"))
    tmp[, "tp" := "After COVID-19 restrictions"]
  df <- rbind(df, tmp)
}

# Clean dataset
print('Clean byallg dataset')
df <- clean_byallg(df)

#Fit model for outcome and metric
print('Fit models for covid')
modelresults <- rbindlist(lapply(outcomes, function(o) {
  rbindlist(lapply(metrics, function(m) {
    print(paste(o, m))
    fitmodel(dt = df, out_arg = o, metric_arg = m, covariates = c("tp", "age", "sex", "region", "imd", "ethnicity", "cms"))
  }))
}))

modelresults[, c("irr", "lcl", "hcl") := .(exp(estimate), exp(estimate - 1.96 *std_error), exp(estimate + 1.96 *std_error))]
modelresults[, c("percent", "lp", "hp") := .((irr-1)*100, (lcl-1)*100, (hcl-1)*100)]
fwrite(modelresults, file = paste0("output/models/tbl_modelcovid_", cp, ".csv"), na='NA')

# Extract results for tp 
results <- modelresults[!is.na(term) & category == 'tp']
results[metric %in% c('prevalence', 'fatality_1y'), pred := pred * 100]
results[, "tp" := sub('^tp','',term)]
lvls = c("Pre pandemic", "COVID-19, no vaccination", 
    "Post widespread vaccination",
    "After COVID-19 restrictions")
tmp <- rbindlist(lapply(outcomes, function(x) rbindlist(lapply(metrics, function(m) data.table(disease=x, metric=m,tp=lvls)))))
results2  <- results[tmp,on=.(disease,metric,tp)]
results2[, "tp" := factor(tp, levels = c("Pre pandemic", "COVID-19, no vaccination", 
    "Post widespread vaccination",
    "After COVID-19 restrictions"))
        ]
print('Plot covid estimates accounted for covs')
g_est <- covid_plot(results2, use='pred')
ggsave(g_est, filename = paste0("output/figs/fig_covid_modelpred", "_", cp, ".png"), width=16, units="in")


