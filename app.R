library(shiny)
library(dplyr)
library(ggplot2)
library(leaflet)
library(sf)
library(scales)

# Load cached Census data at startup. Data fetched separately via R/data_fetch.R.
data <- readRDS("data/dane_acs.rds")

# computes one summary number per tract per category (non-White %, higher-ed %, median income)
build_map_data <- function(data) {
  race_summary <- data %>%
    filter(category == "Race") %>%
    st_drop_geometry() %>%
    group_by(GEOID, NAME) %>%
    summarize(
      total = sum(estimate, na.rm = TRUE),
      white = sum(estimate[variable == "White"], na.rm = TRUE),
      .groups = "drop"
    ) %>%
    mutate(
      map_value = ifelse(total > 0, (total - white) / total * 100, NA),
      category = "Race",
      label = "% Non-White population"
    ) %>%
    select(GEOID, NAME, map_value, category, label)
  
  edu_summary <- data %>%
    filter(category == "Education") %>%
    st_drop_geometry() %>%
    group_by(GEOID, NAME) %>%
    summarize(
      total = sum(estimate, na.rm = TRUE),
      higher_ed = sum(estimate[variable %in% c("Bachelors", "Graduate")], na.rm = TRUE),
      .groups = "drop"
    ) %>%
    mutate(
      map_value = ifelse(total > 0, higher_ed / total * 100, NA),
      category = "Education",
      label = "% with Bachelor's or higher"
    ) %>%
    select(GEOID, NAME, map_value, category, label)
  
  income_summary <- data %>%
    filter(category == "Income", variable == "Median Income") %>%
    st_drop_geometry() %>%
    mutate(
      map_value = estimate,
      category = "Income",
      label = "Median household income ($)"
    ) %>%
    select(GEOID, NAME, map_value, category, label)
  
  geoms <- data %>%
    select(GEOID, geometry) %>%
    distinct(GEOID, .keep_all = TRUE)
  
  combined <- bind_rows(race_summary, edu_summary, income_summary)
  
  left_join(combined, geoms, by = "GEOID") %>%
    st_as_sf()
}

map_data <- build_map_data(data)

# Category options for the sidebar selector.
category_choices <- c("Race", "Education", "Income")

ui <- fluidPage(
  titlePanel("Dane County Community Demographics Explorer"),
  
  sidebarLayout(
    sidebarPanel(
      width = 3,
      
      h4("Explore demographics"),
      p("Select a demographic category, then click any census tract on the map to compare it against the county baseline."),
      
      selectInput(
        inputId = "category",
        label = "Demographic category",
        choices = category_choices,
        selected = "Race"
      ),
      
      hr(),
      
      h5("Selected tract"),
      textOutput("tract_info"),
      
      hr(),
      
      h5("About"),
      p("Built as a learning project inspired by the UW-Madison Data Science Institute's Knowledge Map tool, which assesses survey representativeness across geographic units.")
    ),
    
    mainPanel(
      width = 9,
      
      leafletOutput("map", height = 450), # gives interactive maps
      
      br(),
      fluidRow(
  column(12,
    uiOutput("warning_card")
  ),
      fluidRow(
  column(12,
    h4("Distribution comparison"),
    plotOutput("comparison_chart", height = 350)
  )
)
)
    )
  )
)

server <- function(input, output, session) {

 selected_tract <- reactiveVal(NULL)

  selected_map_data <- reactive({
  map_data %>% filter(category == input$category)
  })


  # tract info
  output$tract_info <- renderText({
  geoid <- selected_tract()
  if (is.null(geoid)) {
    "Click a tract on the map to select it."
  } else {
    tract_row <- map_data %>%
      filter(GEOID == geoid, category == input$category)
    
    paste0(
      tract_row$NAME[1], "\n",
      "GEOID: ", geoid
    )
  }
})

# warning card

output$warning_card <- renderUI({
  geoid <- selected_tract()
  if (is.null(geoid)) return(NULL)
  
  # Get total population for the tract from the Income category (Total Pop variable).
  total_pop <- data %>%
    filter(category == "Income", variable == "Total Pop", GEOID == geoid) %>%
    st_drop_geometry() %>%
    pull(estimate)
  
  if (length(total_pop) == 0 || is.na(total_pop)) {
    return(NULL)
  }
  
  # Thresholds: under 1000 is a warning, under 500 is more serious.
  if (total_pop < 500) {
    div(
      style = "padding: 12px; background: #fff3cd; border-left: 4px solid #d9534f; margin-top: 16px;",
      strong("Low sample size: "),
      paste0("This tract has an estimated population of ", format(total_pop, big.mark = ","),
             ". Comparisons against the county baseline may be unreliable.")
    )
  } else if (total_pop < 1000) {
    div(
      style = "padding: 12px; background: #fff3cd; border-left: 4px solid #f0ad4e; margin-top: 16px;",
      strong("Note: "),
      paste0("This tract has a smaller population (", format(total_pop, big.mark = ","),
             "). Interpret comparisons with some caution.")
    )
  } else {
    div(
      style = "padding: 12px; background: #e8f4ea; border-left: 4px solid #5cb85c; margin-top: 16px;",
      strong("Sample size: "),
      paste0("Population of ", format(total_pop, big.mark = ","),
             " is adequate for reliable comparisons.")
    )
  }
})
  
  output$map <- renderLeaflet({
    leaflet() %>%
      addProviderTiles("CartoDB.Positron") %>%
      setView(lng = -89.4, lat = 43.05, zoom = 10)
  })

  # When category changes, redraw polygons on the existing map.
  observe({
  d <- selected_map_data()
  pal <- colorNumeric("viridis", domain = d$map_value, na.color = "#cccccc")
  
  leafletProxy("map", data = d) %>%
    clearShapes() %>%
    clearControls() %>%
    addPolygons(
      layerId = ~GEOID,
      fillColor = ~pal(map_value),
      fillOpacity = 0.75,
      color = "white",
      weight = 1,
      highlightOptions = highlightOptions(
        weight = 3,
        color = "#333",
        bringToFront = TRUE
      ),
      label = ~paste0(
  NAME, "<br>",
  unique(d$label), ": ",
  ifelse(d$category[1] == "Income",
         paste0("$", format(round(map_value), big.mark = ",")),
         paste0(round(map_value, 1), "%"))
) %>% lapply(htmltools::HTML)
    ) %>%
    addLegend(
      position = "bottomright",
      pal = pal,
      values = d$map_value,
      title = unique(d$label),
      opacity = 0.8
    )
  })

  observeEvent(input$map_shape_click, {
  click <- input$map_shape_click
  if (!is.null(click$id)) {
    selected_tract(click$id)
  }
})

  
output$comparison_chart <- renderPlot({
  geoid <- selected_tract()
  if (is.null(geoid)) {
    return(
      ggplot() +
        annotate("text", x = 1, y = 1, label = "Click a tract on the map to compare it with the county") +
        theme_void()
    )
  }
  
  category <- input$category

  tract_name <- data %>%
  filter(GEOID == geoid) %>%
  st_drop_geometry() %>%
  pull(NAME) %>%
  .[1]
  
  if (category == "Income") {
    tract_val <- data %>%
      filter(category == "Income", variable == "Median Income", GEOID == geoid) %>%
      st_drop_geometry() %>%
      pull(estimate)
    
    county_val <- data %>%
      filter(category == "Income", variable == "Median Income") %>%
      st_drop_geometry() %>%
      summarize(m = mean(estimate, na.rm = TRUE)) %>%
      pull(m)
    
    plot_data <- tibble(
      variable = c("Median Income", "Median Income"),
      source = c("Selected tract", "County average"),
      value = c(tract_val, county_val)
    )
    
    y_label <- "Dollars"
  } else {
    # Race and Education: compute percentages for both tract and county.
    tract_dist <- data %>%
      filter(category == !!category, GEOID == geoid) %>%
      st_drop_geometry() %>%
      mutate(value = estimate / sum(estimate, na.rm = TRUE) * 100,
             source = "Selected tract") %>%
      select(variable, source, value)
    
    county_dist <- data %>%
      filter(category == !!category) %>%
      st_drop_geometry() %>%
      group_by(variable) %>%
      summarize(total = sum(estimate, na.rm = TRUE), .groups = "drop") %>%
      mutate(value = total / sum(total, na.rm = TRUE) * 100,
             source = "County average") %>%
      select(variable, source, value)
    
    plot_data <- bind_rows(tract_dist, county_dist)
    y_label <- "Percent of population"
  }

var_order <- list(
  Race = c("White", "Black", "Asian", "Hispanic", "Other"),
  Education = c("Less than HS", "High School", "Some College", "Bachelor's", "Graduate"),
  Income = c("Median Income")
)

  label_map <- c(
  "No HS" = "Less than HS",
  "HS Grad" = "High School",
  "Some Coll" = "Some College",
  "Bachelors" = "Bachelor's",
  "Graduate" = "Graduate"
)

plot_data <- plot_data %>%
  mutate(variable = ifelse(variable %in% names(label_map), 
                           label_map[variable], 
                           variable))
  
plot_data <- plot_data %>%
mutate(variable = factor(variable, levels = var_order[[category]]))


  ggplot(plot_data, aes(x = variable, y = value, fill = source)) +
  geom_col(position = position_dodge(width = 0.8), width = 0.7) +
  scale_y_continuous(
    labels = if (category == "Income") scales::label_dollar() else scales::label_percent(scale = 1)
  ) +
    scale_fill_manual(values = c("Selected tract" = "#3c3c8f",
                                  "County average" = "#c8b99c")) +
    labs(
  title = paste0(category, " distribution"),
  subtitle = paste0("Tract: ", tract_name),
  x = NULL,
  y = y_label,
  fill = NULL
) +
    theme_minimal(base_size = 13) +
    theme(
  legend.position = "top",
  axis.text.x = element_text(size = 11, color = "#333333"),
  plot.title = element_text(face = "bold", size = 14),
  plot.subtitle = element_text(color = "#666666", size = 11)
)
})



}

shinyApp(ui, server, options = list(port = 1234))