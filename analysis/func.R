library(viridisLite)

# set outcomes and metrics and col pal
outcomes <- c("osdmixed", "advdmixed", "ud",  "ad",  "cjd", "pd",  "ftd", "mnd", "psp", "vd",  "hd",  "msa", "cbd",
        "dlb", "dementia")
metrics <- c("prevalence", "incidence", "fatality_1y")

colpal <- setNames(
  viridisLite::turbo(length(outcomes)),
  outcomes[order(substr(outcomes,1,1))]
)

define_dates <- function(start_year = 2020, end_year = 2023, year =  TRUE) {
  # Monthly ranges
  month_start <- seq.Date(
    from = as.Date(sprintf("%d-01-01", start_year)),
    to = as.Date(sprintf("%d-12-01", end_year)),
    by = "month"
  )

  month_end <- seq.Date(
    from = as.Date(sprintf("%d-02-01", start_year)),
    to = as.Date(sprintf("%d-01-01", end_year + 1)),
    by = "month"
  ) -
    1

  if (year) {
    # Yearly ranges
    year_start <- as.Date(sprintf("%d-01-01", start_year:end_year))
    year_end <- as.Date(sprintf("%d-12-31", start_year:end_year))

    # Make data frame
    dates <- data.frame(
    start_date = c(year_start, month_start),
    end_date = c(year_end, month_end)
  )
  } else {
    dates <- data.frame(
    start_date = month_start,
    end_date = month_end
  )
  }

  # Add dataset name
  dates$dataset_name <- paste0(
    format(dates$start_date, "%Y%m%d"),
    "_",
    format(dates$end_date, "%Y%m%d")
  )

  return(dates)
}

# Round results
roundmid_any <- function(x, to=6){
  # like round_any, but centers on (integer) midpoint of the rounding points
  ceiling(x/to)*to - (floor(to/2)*(x!=0))
}

# Apply sc rules
sc <- function(dt, ncol='numer', dcol='denom', mcol='metric', preserve=c('metric', 'disease')) {
  tmp <- copy(dt)
  if (all(preserve %in% names(tmp))) tmp1 <- tmp[,..preserve] else stop('Check column names for preserve')
  tmp[, 'numer_midpoint6' := fifelse(get(ncol)>7, roundmid_any(get(ncol)),NA)]
  tmp[, 'denom_midpoint6' := fifelse(get(dcol)>7 & get(mcol) %in% c("prevalence", "fatality_1y"), 
  roundmid_any(get(dcol)), NA)]
  tmp[,'fu_100000_personyears' := fifelse(get(mcol) == 'incidence', get(dcol), NA)]
  tmp[get(mcol) %in% c("prevalence", "fatality_1y"), 'result_midpoint6_derived' := numer_midpoint6/denom_midpoint6*100]
  tmp[get(mcol) == "incidence", "result_midpoint6_derived" := numer_midpoint6 / fu_100000_personyears]
  cbind(tmp1,tmp[,.(numer_midpoint6, denom_midpoint6, fu_100000_personyears, result_midpoint6_derived)])
}

# Clean byallg dataset
clean_byallg <- function(dt) {
  # Remove unknown categories
  tmp <- dt[sex%in%c('Male', 'Female') & region!='Unknown' & imd!='Unknown']

  # Remove zero denom
  tmp <- tmp[denom!=0]

  # Set cov ref level
  tmp[,c("year", "age", "sex", "region", "imd", "ethnicity", "cms") := .(
    relevel(as.factor(year), ref = as.character(max(year))),
    relevel(as.factor(age), ref = "40-49"), 
    relevel(as.factor(sex), ref = "Male"), 
    relevel(as.factor(region), ref = "London"), 
    relevel(as.factor(imd), ref = "9-10 (least deprived)"), 
    relevel(as.factor(ethnicity), ref = "White British"),
    relevel(as.factor(cms), ref = "G2")
    )]
  if('tp' %in% names(tmp)) {
    tmp[,"tp" := factor(tp, levels = c("Pre pandemic", "COVID-19, no vaccination", 
    "Post widespread vaccination",
    "After COVID-19 restrictions"))]
  }

  # Add offset term
  tmp[, logdenom := log(denom)] 
  tmp 
}

# Fit quasi binomial/poisson model
fitmodel <- function(dt, out_arg, metric_arg,
  covariates=c("year", "age", "sex", "region", "imd", "ethnicity", "cms")) {
  if (!is.character(covariates) || anyNA(covariates)
      || !length(covariates) || !all(covariates %in% names(dt))) {
    stop("covariates must be a non-empty character vector of column names in dt.")
  }
  data <- dt[disease == out_arg & metric == metric_arg]
  is_proportion <- grepl("prev|fatal", metric_arg)
  rhs <- paste(covariates, collapse = " + ")
  f <- if (is_proportion) {
    as.formula(paste("cbind(numer, denom - numer) ~", rhs))
  } else {
    as.formula(paste("numer ~", rhs))
  }

  empty_result <- function(message) {
    data.table(
      disease = out_arg, metric = metric_arg, category = NA_character_,
      term = NA_character_, estimate = NA_real_, std_error = NA_real_,
      statistic = NA_real_, p_value = NA_real_, pred = NA_real_,
      irr = NA_real_, lcl = NA_real_, hcl = NA_real_,
      model_r2 = NA_real_, model_deviance = NA_real_,
      model_null_deviance = NA_real_, model_dispersion = NA_real_,
      error = message
    )
  }

  tryCatch(withCallingHandlers({

    fit <- if (is_proportion) {
      glm(f, data = data, family = quasibinomial(link = "logit"))
    } else {
      glm(f, offset = logdenom, data = data,
          family = quasipoisson(link = "log"))
    }

    coefs <- summary(fit)$coefficients
    coef_dt <- as.data.table(coefs, keep.rownames = "term")
    setnames(
      coef_dt,
      c("Estimate", "Std. Error", "t value", "Pr(>|t|)"),
      c("estimate", "std_error", "statistic", "p_value")
    )
    model_r2 <- if (is.finite(fit$null.deviance) && fit$null.deviance > 0) {
      1 - fit$deviance / fit$null.deviance
    } else {
      NA_real_
    }
    model_dispersion <- if (fit$df.residual > 0) {
      sum(residuals(fit, type = "pearson")^2) / fit$df.residual
    } else {
      NA_real_
    }
    ratio_critical <- if (fit$df.residual > 0) {
      qt(0.975, df = fit$df.residual)
    } else {
      NA_real_
    }

    # Predict each level over the observed profiles of all other covariates.
    mf <- model.frame(fit)
    prediction_weights <- if (is_proportion) {
      # The binomial response columns are successes and failures.
      rowSums(mf[[1L]])
    } else {
      exp(mf[["(offset)"]])
    }
    vars <- all.vars(f[[3]])
    pred_list <- lapply(vars, function(v) {
      x <- mf[[v]]
      levs <- if (is.factor(x)) levels(droplevels(x)) else sort(unique(x))
      levs <- levs[!is.na(levs)]
      do.call(rbind, lapply(levs, function(z) {
        nd <- mf
        nd[[v]] <- if (is.factor(x)) factor(z, levels = levels(x)) else z
        if (!is_proportion) nd$logdenom <- 0
        values <- predict(fit, newdata = nd, type = "response")
        data.frame(
          category = v,
          term = paste0(v, z),
          pred = weighted.mean(values, prediction_weights, na.rm = TRUE)
        )
      }))
    })
    pred_dt <- do.call(rbind, pred_list)
    rownames(pred_dt) <- NULL

    tmpc <- merge(coef_dt, pred_dt, by = "term", all = TRUE)
    tmpc[, `:=`(
      disease = out_arg,
      metric = metric_arg,
      model_r2 = model_r2,
      model_deviance = fit$deviance,
      model_null_deviance = fit$null.deviance,
      model_dispersion = model_dispersion,
      irr = exp(estimate),
      lcl = exp(estimate - ratio_critical * std_error),
      hcl = exp(estimate + ratio_critical * std_error),
      error = NA_character_
    )]
    setcolorder(tmpc, c(
      "disease", "metric", "category", "term", "estimate", "std_error",
      "statistic", "p_value", "pred", "irr", "lcl", "hcl", 
      "model_r2", "model_deviance",
      "model_null_deviance", "model_dispersion", "error"
    ))
    tmpc
    }, warning = function(w) {
    message("Warning: ", conditionMessage(w))
    invokeRestart("muffleWarning")
   }), error = function(e) {
    error_call <- conditionCall(e)
    error_message <- conditionMessage(e)
    if (!is.null(error_call)) {
      error_message <- paste0(
        paste(deparse(error_call), collapse = ""), ": ", error_message
      )
    }
    empty_result(error_message)
  })
}

# line plot for covid periods
covid_plot <- function(dt, use = "result_midpoint6_derived") { 
  gen_plot <- function(data, ylab, ylog = FALSE){
  ggplot(data, aes(x = tp, y = y, group = disease, color = disease)) +
    geom_point(show.legend = FALSE) +
    geom_line(linewidth = .8, show.legend = TRUE) +
    geom_vline(xintercept = c(1.5, 2.5, 3.5), linetype = "dashed", color = "grey") + 
    annotate(
      "text",
      x = c(1, 2,3,4),
      y = Inf,
      label = c("Pre\npandemic",
      "COVID-19,\nno vaccination", 
        "Post widespread\nvaccination",
        "After COVID-19\nrestrictions"),
      vjust = 1.5,
      size = 2
    ) +
    scale_x_discrete(expand = expansion(mult=0.2), drop=FALSE) +
    scale_color_manual(
      values = colpal,
      drop = FALSE,
      limits = names(colpal)
    ) +
    labs(x = NULL, y = ylab, color = "Disease") +
    theme_bw() +
    theme(
        axis.text.x = element_blank(),
        panel.grid.major = element_blank(),
        ) +
    if (ylog) scale_y_log10()
  } 
  data <- copy(dt)
  setnames(data, use, "y")
  p1 <- gen_plot(data[data$metric == "prevalence"], "Prevalence(%)") 
  p2 <- gen_plot(data[data$metric == "incidence"], "Incidence(per 100,000 person-years)")
  p3 <- gen_plot(data[data$metric == "fatality_1y" & !disease %in% c("cbd", "cjd")], "1-year fatality(%)")
  g_covid <- (p1 | p2 | p3) +
     plot_layout(guides = "collect")
  
}