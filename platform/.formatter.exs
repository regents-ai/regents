[
  import_deps: [:ash, :phoenix],
  plugins: [Phoenix.LiveView.HTMLFormatter, Spark.Formatter],
  inputs: ["*.{heex,ex,exs}", "{config,lib,autolaunch/lib,keyfleet/lib}/**/*.{heex,ex,exs}"]
]
