dane-demographics-explorer/
├── app.R                    # main Shiny app (UI + server in one file for simplicity)
├── R/
│   ├── data_fetch.R         # one-time Census data pull, saves to data/
│   ├── helpers.R            # utility functions (formatting, color palettes)
│   └── plots.R              # ggplot chart functions, keeps app.R clean
├── data/
│   └── dane_acs.rds         # cached Census data, committed to repo
├── www/
│   └── styles.css           # optional custom styling
├── README.md                # project description, setup, screenshots
├── .gitignore               # R-specific ignores
└── LICENSE                  # MIT is standard for open data tools