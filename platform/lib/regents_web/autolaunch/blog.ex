defmodule RegentsWeb.Autolaunch.Blog do
  @moduledoc false
  use RegentBlog.Catalog, root: Application.app_dir(:regents, "priv/autolaunch/blog")
end
