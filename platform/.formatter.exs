[
  import_deps: [:ash, :phoenix],
  plugins: [Phoenix.LiveView.HTMLFormatter, Spark.Formatter],
  inputs: [
    "*.{heex,ex,exs}",
    "{config,lib}/**/*.{heex,ex,exs}",
    "{autolaunch,keyfleet}/lib/**/*.{heex,ex,exs}"
  ]
]
