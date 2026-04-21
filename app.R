library(shiny)
library(dplyr)
library(ggplot2)
library(leaflet)
library(sf)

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
        column(6,
          h4("Selected tract distribution"),
          plotOutput("tract_chart", height = 300)
        ),
        column(6,
          h4("County-wide distribution"),
          plotOutput("county_chart", height = 300)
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

  
  output$tract_chart <- renderPlot({
  geoid <- selected_tract()
  if (is.null(geoid)) {
    return(
      ggplot() +
        annotate("text", x = 1, y = 1, label = "Click a tract on the map") +
        theme_void()
    )
  }
  
  chart_data <- data %>%
    filter(category == input$category, GEOID == geoid) %>%
    st_drop_geometry()
  
  # Drop the Total Pop helper row from Income view.
  if (input$category == "Income") {
    chart_data <- chart_data %>% filter(variable == "Median Income")
  }
  
  ggplot(chart_data, aes(x = variable, y = estimate)) +
    geom_col(fill = "#2c7fb8") +
    labs(x = NULL, y = "Estimate") +
    theme_minimal() +
    theme(axis.text.x = element_text(angle = 30, hjust = 1))
})

output$county_chart <- renderPlot({
  chart_data <- data %>%
    filter(category == input$category) %>%
    st_drop_geometry() %>%
    group_by(variable) %>%
    summarize(estimate = sum(estimate, na.rm = TRUE), .groups = "drop")
  
  if (input$category == "Income") {
    # County median isn't a sum. Use mean of tract medians as a rough baseline.
    chart_data <- data %>%
      filter(category == "Income", variable == "Median Income") %>%
      st_drop_geometry() %>%
      summarize(
        variable = "Median Income",
        estimate = mean(estimate, na.rm = TRUE)
      )
  }
  
  ggplot(chart_data, aes(x = variable, y = estimate)) +
    geom_col(fill = "#7fcdbb") +
    labs(x = NULL, y = "Estimate") +
    theme_minimal() +
    theme(axis.text.x = element_text(angle = 30, hjust = 1))
})
}

shinyApp(ui, server, options = list(port = 1234))