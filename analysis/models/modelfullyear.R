library(data.table)
library(ggplot2)
library(patchwork)

# Define output folder 
print("Define output folder")

fs::dir_create(here::here("output/models/"))
fs::dir_create(here::here("output/figs/"))

source('analysis/func.R')

# Specify arguments 
print('Specify arguments')

args <- commandArgs(trailingOnly = TRUE)

if (length(args) == 1) {
  cargs <- unlist(strsplit(args[[1]], "_"))
  ystart <- as.integer(cargs[1])
  yend <- as.integer(cargs[2])
} else {
  ystart <- 2020
  yend <- 2023
}

# Read dataset
print('Read dataset')
df <- data.table()
for (i in ystart:yend){
  dataset_name <- paste0(i,"0101_",i,"1231")
  df <- rbind(df, fread(file = paste0(
  "output/calculations/results-byallg-", dataset_name, ".csv"))
  )
}

# Clean dataset
print('Clean dataset')
df <- clean_byallg(df)

# Fit models fully adjusted
print('Fully adjusted models')
modelresults <- rbindlist(lapply(outcomes, function(o) {
  rbindlist(lapply(metrics, function(m) {
    print(paste(o, m))
    fitmodel(dt = df, out_arg = o, metric_arg = m)
  }))
}))

modelresults[, c("irr", "lcl", "hcl") := .(exp(estimate), exp(estimate - 1.96 *std_error), exp(estimate + 1.96 *std_error))]

fwrite(modelresults, file = paste0("output/models/tbl_modelfull_year_", ystart, "_", yend, ".csv"), na="NA")

# Extract prediction results for age, sex, cms, deprivation
print("Extract preds for age sex cms deprivation")

results <- modelresults[!is.na(term) & category %in% c('age', 'sex', 'imd', 'cms')]

results[metric %in% c('prevalence', 'fatality_1y'), pred := pred * 100]

results[, group := paste0(disease,metric,category)]

lvls <- c("age18-39", "age40-49", "age50-59", "age60-69", "age70-79", "age80-89", "age90-99", "age100-110", 
  "sexFemale", "sexMale", "imd9-10 (least deprived)", "imd7-8", "imd5-6", "imd3-4", 
  "imd1-2 (most deprived)", "cmsG1", "cmsG2", "cmsG3")

tmp <- rbindlist(lapply(outcomes, function(x) rbindlist(lapply(metrics, function(m) data.table(disease=x, metric=m, term=lvls)))))
results2  <- results[tmp,on=.(disease,metric,term)]
results2[is.na(category),category:=sub('^(age|cms|imd|sex).+','\\1',term)]
results2[is.na(group), group:= paste0(disease,metric,category)]
results2[, lab:=factor(term, levels=lvls, labels=sub('^(age|cms|imd|sex)', '', lvls))]

#Plot for preds
print("Generate plot for preds")
makesubplot <- function(data, label, ylog=FALSE){
ggplot(data,
       aes(
         x = lab,
         y = pred,
         colour = disease,
         group = group
       )
) +
  geom_line(linewidth = .8, show.legend=TRUE) +
  geom_point(size = 1, show.legend=FALSE) +
  scale_color_manual(
    values = colpal,
    drop = FALSE,
    limits = names(colpal)
    ) +
  labs(
    x = NULL,
    y = label,
    colour = "Disease"
  ) +
  theme_bw() +
  theme(
    axis.text.x = element_text(angle = 90, vjust = 0.5, hjust = 1),
    panel.border = element_blank(),
    axis.line.y = element_line(),
    panel.grid.major = element_blank()
    
  ) +
  annotate(
    "segment",
    x = 0, xend = 8,
    y = 0, yend = 0,
    linewidth = 1
  ) +
  annotate(
    "segment",
    x = 9, xend = 10,
    y = 0, yend = 0,
    linewidth = 1
  )+
  annotate(
    "segment",
    x = 11, xend = 15,
    y = 0, yend = 0,
    linewidth = 1
  )+
  annotate(
    "segment",
    x = 16, xend = 18,
    y = 0, yend = 0,
    linewidth = 1
  ) +
  scale_y_continuous(expand = expansion(mult = c(0,0.02))) +
  scale_x_discrete(drop=FALSE) +
  if (ylog) scale_y_log10()
}

p1 <-  makesubplot(results2[metric=='prevalence'],'Percentage (%)')
p2 <-  makesubplot(results2[metric=='incidence'],'Events per 100,000 person-years')
p3 <-  makesubplot(results2[metric=='fatality_1y'],'Fatality percentage (%)')

g_pred <- (p1 | p2| p3) +
  plot_layout(guides = 'collect')

ggsave(g_pred, filename = paste0("output/figs/fig_preds_modelfull_year_", ystart, "_", yend, ".png"), width = 16, units = "in")

# Forest plot for relative estiamtes
print("Generate forest plot for relative estimates")
results2 <- results[results[term %in% c("age40-49", "sexMale", "imd9-10 (least deprived)", "cmsG2"), unique(group)], on="group"]
results2 <- results2[!term %in% c("age40-49", "sexMale", "imd9-10 (least deprived)", "cmsG2")]
lvls <- lvls[!lvls %in%c("age40-49", "sexMale", "imd9-10 (least deprived)", "cmsG2")]
lvls <- lvls[length(lvls):1]
results2[,lab:= factor(term, levels = lvls, labels=sub('^(age|cms|imd|sex)','',lvls))]
results2[,metric := factor(metric,levels = c('prevalence', 'incidence', 'fatality_1y'))]
g_forest <- ggplot(results2, aes(
  x = irr,
  y = lab,
  color = disease,
  shape = category
)) +
  geom_vline(xintercept = 1, linetype = "dashed") +
  geom_point(position = position_dodge(width = 0.5), show.legend = FALSE) +
  geom_errorbar(
    aes(xmin = lcl, xmax = hcl),
    position = position_dodge(width = 0.5),
    orientation = 'y',
    show.legend = TRUE
  ) +
  scale_color_manual(
    values = colpal,
    drop = FALSE,
    limits = names(colpal)
    ) +
  labs(x = NULL, y = NULL, color = 'Disease') +
  facet_wrap(~metric, labeller = as_labeller(
    c(prevalence = 'Prevalence', incidence = 'Incidence', fatality_1y = 'Fatality')
  )) +
  scale_x_log10() +
  theme_bw() +
  guides(shape = "none")
ggsave(g_forest, filename = paste0("output/figs/fig_forest_modelfull_year_", ystart, "_", yend, ".png"), width = 10, units = "in")

# Heatmap for ethnicity
print("Curate modelling results for ethnicity")
results3 <- modelresults[category == "ethnicity"]
results3[,group := paste0(disease,metric)]
results3 <- results3[results3[term=="ethnicityWhite British",unique(group)],on="group"]
results3 <- results3[term!="ethnicityWhite British"]
results3 <- results3[!is.na(estimate)&!is.na(p_value)]
results3[, "lab" := sub("^ethnicity", "", term)]
lvls <- c(         
          "White Irish",
          "Other White",
          "White and Caribbean",
          "White and African",
          "White and Asian",
          "Other Mixed",
          "Indian",
          "Pakistani",
          "Bangladeshi",
          "Other Asian",
          "Caribbean",
          "African",
          "Other Black",
          "Chinese",
          "All other ethnic groups"
          )
lvls <- lvls[order(substr(lvls,1,1))]
results3[, "lab" := factor(lab ,levels = lvls)]

print("Function to gen heatmap for ethnicity")
makeplot2 <- function(data) {
  data <- copy(data)
  data[, p_capped := pmin(p_value, 0.05)]
  data[, p_capped := pmax(p_capped, 0.001)]
  data[, irr_capped := pmin(irr, 10)]
  data[, irr_capped := pmax(irr_capped, 0.01)]
  data[, log_irr_capped := log10(irr_capped)]
  gen_plot <- function(data, title='None'){
    ggplot(data, aes(disease, lab)) +
      geom_tile(aes(fill=log_irr_capped), colour = "white") +
      scale_fill_gradient2(
        low = "#2166AC",
        mid = "#FFFFFF",
        high = "#B2182B",
        midpoint = 0,              # log10(1) = 0
        limits = c(-2, 1),         # ratio range: 0.01 to 10
        breaks = c(-2, -1, 0, 1),
        labels = c("<=0.01", "0.1", "1", ">=10"),
        name = "Ratio relative to\nWhite British"
) + 
      geom_point(aes(size = p_capped), shape = 21, fill = "black") +
      scale_size_continuous(
        limits = c(0.001, 0.05),
        breaks = c(0.001, 0.01, 0.025, 0.05),
        labels = c("<=0.001", "0.01", "0.025", ">=0.05"),
        range = c(6, 1),
        name = "P value"
      ) +
      coord_equal() +
      labs(title = title) +
      theme_minimal() +
      theme(
        axis.text.x = element_text(angle = 90, vjust = 0.5, hjust = 1),
        legend.position = "top",
        legend.box = "vertical",
        panel.grid = element_blank(),
        axis.title = element_blank()
      ) +
      guides(
        fill = guide_colourbar(order = 1),
        size = guide_legend(order = 2)
    ) 
  }
  
  p1 <- gen_plot(data[metric=="prevalence"], "Prevalence")
  p2 <- gen_plot(data[metric == "incidence"], "Incidence")
  p3 <- gen_plot(data[metric == "fatality_1y"], "1-year fatality")
  g_heat <- (p1 | p2 | p3) + plot_layout(widths = c(1, 1, 1))
  ggsave(g_heat, filename = paste0("output/figs/fig_heat_ethnicity_", ystart, "_", yend, ".png"), width=16, units="in")
}

print("Generate heat maps for ethnicity")
makeplot2(results3)

