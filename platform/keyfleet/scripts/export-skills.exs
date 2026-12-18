# Export the public joining guide and hourly MCP downloads without running the site.
Application.ensure_all_started(:phoenix)
endpoint = RegentsWeb.Endpoint
config = Application.fetch_env!(:regents, endpoint)

Application.put_env(
  :regents,
  endpoint,
  Keyword.put(config, :url, scheme: "https", host: "regents.sh", port: 443)
)

{:ok, _} = Phoenix.PubSub.Supervisor.start_link(name: Regents.PubSub)
{:ok, _} = endpoint.start_link(server: false)
alias Regents.Keyfleet.SkillPacks

write = fn name, content ->
  path = Path.expand("../skills/#{name}", __DIR__)
  File.mkdir_p!(path)
  File.write!(Path.join(path, "SKILL.md"), content)
end

write.("keyfleet", RegentsWeb.Keyfleet.AgentFilesController.guide())

for pack <- SkillPacks.all() do
  name = "regents-#{pack.slug}"
  write.(name, SkillPacks.markdown(pack))
end

write.(
  "regents-influencer",
  SkillPacks.get("influencer")
  |> SkillPacks.markdown()
  |> String.replace("name: regents-leader", "name: regents-influencer")
)
