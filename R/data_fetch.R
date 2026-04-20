# One-time Census ACS data pull for Dane County, WI.

library(tidycensus)
library(dplyr)
library(sf)

# Variable codes grouped by demographic category.
# Full list: https://api.census.gov/data/2022/acs/acs5/variables.html



race_vars <- c(
  "White"    = "B03002_003",
  "Black"    = "B03002_004",
  "Asian"    = "B03002_006",
  "Hispanic" = "B03002_012",
  "Other"    = "B03002_008"
)

education_vars <- c(
  "No HS"     = "B15003_002",
  "HS Grad"   = "B15003_017",
  "Some Coll" = "B15003_019",
  "Bachelors" = "B15003_022",
  "Graduate"  = "B15003_023"
)

income_vars <- c(
  "Median Income" = "B19013_001",
  "Total Pop"     = "B01003_001"
)

# Fetches a named vector of Census variables for Dane County tracts and
# returns a long-format sf data frame with human-readable variable names.
fetch_category <- function(vars, category_name) {
  message("Fetching ", category_name, " variables...")
  data <- get_acs(
    geography = "tract",
    variables = vars,
    state = "WI",
    county = "Dane",
    year = 2022,
    geometry = TRUE,
    survey = "acs5"
  )
  
  data %>%
    mutate(
      variable = names(vars)[match(variable, vars)],
      category = category_name
    )
}

# Pull each category, combine into one long-format data frame.
race_data      <- fetch_category(race_vars, "Race")
education_data <- fetch_category(education_vars, "Education")
income_data    <- fetch_category(income_vars, "Income")

all_data <- bind_rows(race_data, education_data, income_data)

# Persist to disk. RDS preserves the sf geometry column correctly.
dir.create("data", showWarnings = FALSE)
saveRDS(all_data, "data/dane_acs.rds")

message("Done. Saved ", nrow(all_data), " rows to data/dane_acs.rds")
message("Categories: ", paste(unique(all_data$category), collapse = ", "))