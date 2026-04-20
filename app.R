library(shiny)
library(dplyr)
library(ggplot2)
library(leaflet)
library(sf)

# Load cached Census data at startup. Data fetched separately via R/data_fetch.R.
data <- readRDS("data/dane_acs.rds")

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
  
  # Placeholder outputs. Real reactive logic comes in the next step.
  output$tract_info <- renderText({
    "Click a tract on the map to select it."
  })
  
  output$map <- renderLeaflet({
    leaflet() %>%
      addProviderTiles("CartoDB.Positron") %>%
      setView(lng = -89.4, lat = 43.05, zoom = 10)
  })
  
  output$tract_chart <- renderPlot({
    ggplot() + 
      annotate("text", x = 1, y = 1, label = "Select a tract to view") +
      theme_void()
  })
  
  output$county_chart <- renderPlot({
    ggplot() +
      annotate("text", x = 1, y = 1, label = "Chart loading...") +
      theme_void()
  })
}

shinyApp(ui, server)