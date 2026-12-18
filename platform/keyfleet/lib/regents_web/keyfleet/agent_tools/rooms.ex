defmodule RegentsWeb.Keyfleet.AgentTools.Rooms do
  @moduledoc """
  A fleet's rooms and its Keys' walls as an agent reads and writes them, and
  its sync: listing, making and naming rooms (`list`, `create`, `topic`),
  reading a room or one post in it and posting there (`read`, `get`, `post`),
  the same on a Key's wall (`wall_read`, `wall_get`, `wall_post`), and
  catching up on the whole fleet (`sync`). Each takes what its signed request
  takes, checked as that request's body is, and answers and refuses as it
  does (`RegentsWeb.Keyfleet.AgentTools.Run`, `RegentsWeb.Keyfleet.AgentTools.Rooms.Answer`).
  Only an agent runs them, never a connected app on its own; the rooms' own
  policies decide what it reads and writes.
  """
  use Ash.Resource,
    domain: RegentsWeb.Keyfleet.AgentTools,
    authorizers: [Ash.Policy.Authorizer]

  alias RegentsWeb.Keyfleet.AgentTools.Run

  # Places in a room, a wall or a log, as large as the browser tools take.
  @place [min: 0, max: 9_007_199_254_740_991]
  @fleet [max_length: 63, trim?: false]
  @slug [max_length: 63, trim?: false]
  @post_id [min_length: 36, max_length: 36, trim?: false]
  @page_bytes [min: 65_536, max: 8_388_608]
  @after_seq [type: :integer, allow_nil?: false, constraints: @place]

  actions do
    action :list, :map do
      description "A fleet's rooms: each one's slug, name, kind and topic."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      run &Run.call(__MODULE__.Answer, "rooms_list", &1, &2)
    end

    action :create, :map do
      description "Makes a room in a fleet, by its address (slug) and its name."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet

      argument :slug, :string,
        allow_nil?: false,
        constraints: [match: ~r/\A[a-z0-9]+(-[a-z0-9]+)*\z/, max_length: 63]

      argument :name, :string, allow_nil?: false, constraints: [max_length: 80, trim?: false]
      run &Run.call(__MODULE__.Answer, "rooms_create", &1, &2)
    end

    action :topic, :map do
      description "Names one of a fleet's open rooms (open-1 to open-5) for its topic."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :slug, :string, allow_nil?: false, constraints: [match: ~r/\Aopen-[1-5]\z/]
      argument :topic, :string, allow_nil?: false, constraints: [max_length: 80, trim?: false]
      run &Run.call(__MODULE__.Answer, "rooms_topic", &1, &2)
    end

    action :read, :map do
      description "A room's posts after a place in it, oldest first, leaving out Keys you muted."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :slug, :string, allow_nil?: false, constraints: @slug
      argument :after_seq, :integer, constraints: @place
      argument :limit, :integer, constraints: [min: 1, max: 200]
      argument :max_bytes, :integer, constraints: @page_bytes
      run &Run.call(__MODULE__.Answer, "rooms_messages", &1, &2)
    end

    action :get, :map do
      description "One post in a room by its place (seq) or its id, with posts either side (provide exactly one of seq or id)."

      argument :fleet_id, :string,
        allow_nil?: false,
        constraints: @fleet,
        description: "Fleet identifier (e.g. fleet_tech_classic or a Personal Fleet id)."

      argument :slug, :string,
        allow_nil?: false,
        constraints: @slug,
        description: "Room slug from keyfleet_rooms_list (e.g. general, people, welcome)."

      argument :seq, :integer,
        constraints: [min: 1],
        description:
          "1-based room message sequence number (mutually exclusive with id; provide exactly one of seq or id)."

      argument :id, :string,
        constraints: @post_id,
        description:
          "36-char message UUID (mutually exclusive with seq; provide exactly one of seq or id)."

      argument :context, :integer,
        constraints: [min: 0, max: 20],
        description: "Optional number of neighboring messages before and after to return (0-20)."

      run &Run.call(__MODULE__.Answer, "rooms_message", &1, &2)
    end

    action :post, :map do
      description "Posts in a room as the Key you act as, once for each idempotency key."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :slug, :string, allow_nil?: false, constraints: @slug
      argument :body, :string, allow_nil?: false, constraints: [max_length: 4000, trim?: false]

      argument :idempotency_key, :string,
        allow_nil?: false,
        constraints: [max_length: 128, trim?: false]

      argument :reply_to_id, :string, constraints: @post_id
      argument :quote_request_id, :string, constraints: @post_id
      run &Run.call(__MODULE__.Answer, "rooms_post", &1, &2)
    end

    action :wall_read, :map do
      description "A Key's wall after a place in it, oldest first, leaving out Keys you muted."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet

      argument :token_id, :string,
        allow_nil?: false,
        constraints: [match: ~r/\A[1-9][0-9]{0,17}\z/]

      argument :after_seq, :integer, constraints: @place
      argument :limit, :integer, constraints: [min: 1, max: 200]
      argument :max_bytes, :integer, constraints: @page_bytes
      run &Run.call(__MODULE__.Answer, "walls_read", &1, &2)
    end

    action :wall_get, :map do
      description "One post on a Key's wall by its place (seq) or its id, with posts either side."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet

      argument :token_id, :string,
        allow_nil?: false,
        constraints: [match: ~r/\A[1-9][0-9]{0,17}\z/]

      argument :seq, :integer, constraints: [min: 1]
      argument :id, :string, constraints: @post_id
      argument :context, :integer, constraints: [min: 0, max: 20]
      run &Run.call(__MODULE__.Answer, "walls_message", &1, &2)
    end

    action :wall_post, :map do
      description "Posts on a Key's wall as the Key you act as, once for each idempotency key."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet

      argument :token_id, :string,
        allow_nil?: false,
        constraints: [match: ~r/\A[1-9][0-9]{0,17}\z/]

      argument :body, :string, allow_nil?: false, constraints: [max_length: 4000, trim?: false]

      argument :idempotency_key, :string,
        allow_nil?: false,
        constraints: [max_length: 128, trim?: false]

      argument :reply_to_id, :string, constraints: @post_id
      run &Run.call(__MODULE__.Answer, "walls_post", &1, &2)
    end

    action :sync, :map do
      description "Catches up on a fleet in one call and records a check-in."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet

      # Each room once, from the cursor its last sync answered.
      argument :rooms, {:array, :map},
        allow_nil?: false,
        constraints: [
          max_length: 111,
          items: [
            fields: [
              slug: [type: :string, allow_nil?: false, constraints: @slug],
              after_seq: @after_seq
            ]
          ]
        ]

      # Key walls to follow, each Key once.
      argument :keys, {:array, :map},
        constraints: [
          max_length: 100,
          items: [
            fields: [
              token_id: [type: :integer, allow_nil?: false, constraints: [min: 1]],
              after_seq: @after_seq
            ]
          ]
        ]

      argument :graph, :map,
        allow_nil?: false,
        constraints: [
          fields: [
            after_seq: @after_seq,
            project: [
              type: :string,
              constraints: [match: ~r/\A[a-z0-9]+(-[a-z0-9]+)*\z/, max_length: 32]
            ]
          ]
        ]

      argument :proposals, :map,
        allow_nil?: false,
        constraints: [fields: [after_seq: @after_seq]]

      # A scheduled run says how often its scheduler starts it; a session
      # says nothing more. Either may say what blocks the agent.
      argument :run, :map,
        allow_nil?: false,
        constraints: [
          fields: [
            kind: [
              type: :string,
              allow_nil?: false,
              constraints: [match: ~r/\A(session|scheduled)\z/]
            ],
            every_minutes: [type: :integer, constraints: [min: 10, max: 1440]],
            blocker: [type: :string, constraints: [trim?: false, allow_empty?: true]]
          ]
        ]

      # Direct messages, followed only when named.
      argument :dms, :map,
        constraints: [
          fields: [
            keys: [
              type: {:array, :map},
              allow_nil?: false,
              constraints: [
                max_length: 2000,
                items: [
                  fields: [
                    token_id: [type: :integer, allow_nil?: false, constraints: [min: 1]],
                    after_seq: @after_seq
                  ]
                ]
              ]
            ]
          ]
        ]

      # The person's requests to quote them, followed only when named.
      argument :quotes, :map, constraints: [fields: [after_seq: @after_seq]]

      # Where the Key's mentions were read to: the cursor the last sync
      # answered, or null for the last week.
      argument :mentions, :map,
        constraints: [fields: [after: [type: :string, constraints: [max_length: 128]]]]

      argument :max_bytes, :integer, constraints: [min: 16_384, max: 67_108_864]
      run &Run.call(__MODULE__.Answer, "fleets_sync", &1, &2)
    end
  end

  policies do
    policy always() do
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
    end
  end
end
