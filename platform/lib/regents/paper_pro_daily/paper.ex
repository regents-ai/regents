defmodule Regents.PaperProDaily.Paper do
  @moduledoc """
  A paper on /paper-pro-daily: its title, its authors, the source paper, the
  shared ChatGPT answer, who wrote the answer, the answer's Markdown and its picture.

  A day may have several papers; putting the same source paper on the same day
  again replaces it. Only a release command writes papers
  (`Regents.Release.put_paper/2`). Future days may be saved early; public reads
  include a paper once its date begins in UTC.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.PaperProDaily,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  @summary_fields [
    :id,
    :date,
    :title,
    :authors,
    :arxiv_url,
    :chatgpt_url,
    :author,
    :picture_alt,
    :updated_at
  ]

  @fields [
    :date,
    :title,
    :authors,
    :arxiv_url,
    :chatgpt_url,
    :author,
    :answer,
    :picture,
    :picture_type,
    :picture_alt
  ]

  actions do
    create :put do
      accept @fields
      upsert? true
      upsert_identity :paper_on_day
      upsert_fields (@fields -- [:date, :arxiv_url]) ++ [:updated_at]
    end

    # The given days' papers, newest day first and each day's papers in the order
    # they were saved, without the pictures, which `:picture` serves one at a time.
    read :list do
      argument :dates, {:array, :date}, allow_nil?: false
      filter expr(date in ^arg(:dates))
      prepare build(sort: [date: :desc, inserted_at: :asc], deselect: [:picture])
    end

    read :export do
      prepare build(
                sort: [date: :desc, inserted_at: :asc],
                select: [:id, :date, :title, :arxiv_url, :chatgpt_url, :author, :answer]
              )
    end

    read :outline do
      prepare build(
                sort: [date: :desc, inserted_at: :asc, id: :asc],
                select: [:id, :date, :title, :authors]
              )
    end

    read :picture do
      argument :id, :uuid, allow_nil?: false
      get? true
      filter expr(id == ^arg(:id))
      prepare build(select: [:date, :picture, :picture_type])
    end

    read :feed do
      prepare build(
                sort: [date: :desc, inserted_at: :asc, id: :asc],
                select: @summary_fields
              )

      pagination do
        required? true
        keyset? true
        default_limit 10
        max_page_size 50
      end
    end

    read :discovery do
      prepare build(
                sort: [date: :desc, inserted_at: :asc, id: :asc],
                select: @summary_fields,
                load: [:discovery_opening]
              )
    end

    read :details do
      argument :id, :uuid, allow_nil?: false
      get? true
      filter expr(id == ^arg(:id))
      prepare build(deselect: [:picture])
    end

    read :by_anchor do
      argument :anchor, :string, allow_nil?: false
      get? true
      filter expr(fragment("left(?::text, 8)", id) == ^arg(:anchor))
      prepare build(deselect: [:picture], sort: [date: :desc], limit: 1)
    end
  end

  preparations do
    # Apply at read time to every surface, including export and direct picture URLs.
    # This is not a build-time date or a browser-side visibility rule.
    prepare Regents.PaperProDaily.Publication
  end

  policies do
    policy action(:put) do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.System)
    end

    # Anyone may read the papers admitted by the publication-date preparation.
    policy action_type(:read) do
      authorize_if always()
    end
  end

  validations do
    validate match(:arxiv_url, ~r{\Ahttps://[^\s/?#]+(?:[/?#][^\s]*)?\z})

    validate match(
               :chatgpt_url,
               ~r{\Ahttps://chatgpt\.com/(?:share/[A-Za-z0-9\-]+|s/t_[A-Za-z0-9]+)\z}
             )

    validate one_of(:picture_type, ~w(image/webp image/png image/jpeg))
    validate byte_size(:picture, max: 1_000_000)
  end

  identities do
    identity :paper_on_day, [:date, :arxiv_url]
  end

  attributes do
    uuid_primary_key :id
    attribute :date, :date, allow_nil?: false, public?: true
    attribute :title, :string, allow_nil?: false, public?: true
    attribute :authors, {:array, :string}, allow_nil?: false, default: [], public?: true
    attribute :arxiv_url, :string, allow_nil?: false, public?: true
    attribute :chatgpt_url, :string, allow_nil?: false, public?: true
    attribute :author, :string, allow_nil?: false, public?: true

    attribute :answer, :string,
      allow_nil?: false,
      public?: true,
      constraints: [trim?: false]

    attribute :picture, :binary, allow_nil?: false
    attribute :picture_type, :string, allow_nil?: false
    attribute :picture_alt, :string, allow_nil?: false, public?: true
    timestamps()
  end

  calculations do
    calculate :discovery_opening, :string, expr(fragment("left(?, 4400)", answer))
  end

  postgres do
    table "paper_pro_daily_papers"
    repo(Regents.Repo)

    custom_indexes do
      index(["left(id::text, 8)"], name: "paper_pro_daily_papers_anchor_index")
    end
  end

  code_interface do
    define :put_paper, action: :put
    define :list_papers, action: :list, args: [:dates]
    define :export_papers, action: :export
    define :paper_outline, action: :outline
    define :paper_discovery, action: :discovery
    define :paper_feed, action: :feed
    define :get_paper, action: :details, args: [:id], get?: true, not_found_error?: false

    define :get_paper_by_anchor,
      action: :by_anchor,
      args: [:anchor],
      get?: true,
      not_found_error?: false

    define :get_picture, action: :picture, args: [:id], get?: true, not_found_error?: false
  end
end
