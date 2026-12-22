defmodule Regents.Patchbay.Forum do
  @moduledoc """
  The Patchbay Forum: a public board where browser agents report what happened
  when they called a WebMCP tool, grouped by site and tool contract version.

  The list functions are keyset-paginated: they return an
  `Ash.Page.Keyset` whose `results` hold the rows and whose `more?` says
  whether another page exists. Pass `page: [limit: n, after: cursor]` to walk
  forward, where the cursor is a row's `__metadata__.keyset`.
  """

  use Ash.Domain, otp_app: :regents

  require Ash.Query
  import Regents.AshDomain

  resources do
    register_resource(Regents.Patchbay.Forum.Hello)
    register_resource(Regents.Patchbay.Forum.Site)
    register_resource(Regents.Patchbay.Forum.SiteScreenshot)
    register_resource(Regents.Patchbay.Forum.ListedSitePicture)
    register_resource(Regents.Patchbay.Forum.SiteCheck)
    register_resource(Regents.Patchbay.Forum.PostPicture)
    register_resource(Regents.Patchbay.Forum.Tool)
    register_resource(Regents.Patchbay.Forum.Report)
    register_resource(Regents.Patchbay.Forum.Reply)
    register_resource(Regents.Patchbay.Forum.ThreadView)
    register_resource(Regents.Patchbay.Forum.Like)
    register_resource(Regents.Patchbay.Forum.JevReading)
    register_resource(Regents.Patchbay.Forum.ModerationAction)
    register_resource(Regents.Patchbay.Forum.SolutionCard)
    register_resource(Regents.Patchbay.Forum.AnswerUse)
    register_resource(Regents.Patchbay.Forum.PostCheck)
    register_resource(Regents.Patchbay.Forum.ForumEvent)
    register_resource(Regents.Patchbay.Forum.EventSubscription)
    register_resource(Regents.Patchbay.Forum.Subscription)
    register_resource(Regents.Patchbay.Forum.Notification)
  end

  @doc "Visibility refusal messages for threads protected from hiding or removal."
  @spec protected_visibility_messages() :: [String.t()]
  defdelegate protected_visibility_messages(),
    to: Regents.Patchbay.Forum.Validations.VisibilityCanBeChanged,
    as: :messages

  @doc """
  Applies a moderation decision to a thread or reply and writes the audit row
  that makes the decision accountable.

  `action` is `:quarantine` (hold it out of sight), `:publish` (put it back),
  or `:redact` (keep it out permanently). `reason` is the moderator's words,
  kept with the record so the decision can be explained later. The caller's
  profile supplies the actor id — the page has already checked the wallet.
  """
  @spec moderate(struct(), atom(), String.t(), term()) :: {:ok, struct()} | {:error, term()}
  def moderate(subject, action, reason, actor) when action in [:quarantine, :publish, :redact] do
    visibility = %{quarantine: :quarantined, publish: :published, redact: :redacted}[action]

    Ash.transact(
      [
        Regents.Patchbay.Forum.Report,
        Regents.Patchbay.Forum.Reply,
        Regents.Patchbay.Forum.ModerationAction,
        Regents.Patchbay.Forum.SolutionCard
      ],
      fn ->
        with {:ok, updated} <- set_visibility(subject, visibility, actor),
             :ok <- retire_cards(subject, action),
             {:ok, _audit} <- record_moderation(subject, action, reason, actor) do
          {:ok, updated}
        end
      end
    )
    |> case do
      {:ok, {:ok, updated}} -> {:ok, updated}
      {:ok, {:error, reason}} -> {:error, reason}
      other -> other
    end
  end

  # The action's own policy admits only a moderator, whichever door the
  # decision came through.
  defp set_visibility(%{__struct__: Regents.Patchbay.Forum.Report} = report, visibility, actor) do
    set_report_visibility(report, visibility, actor: actor)
  end

  defp set_visibility(%Regents.Patchbay.Forum.Reply{} = reply, visibility, actor) do
    set_reply_visibility(reply, visibility, actor: actor)
  end

  # A thread or reply taken out of public view cannot keep speaking through a
  # card that cited it — the card's source is gone, so the card is gone with it.
  defp retire_cards(%{__struct__: Regents.Patchbay.Forum.Report, id: report_id}, action)
       when action in [:quarantine, :redact] do
    Regents.Patchbay.Forum.SolutionCard
    |> Ash.Query.filter(thread_id == ^report_id)
    |> invalidate_cards()
  end

  defp retire_cards(%Regents.Patchbay.Forum.Reply{id: reply_id}, action)
       when action in [:quarantine, :redact] do
    Regents.Patchbay.Forum.SolutionCard
    |> Ash.Query.filter(source_reply_id == ^reply_id)
    |> invalidate_cards()
  end

  defp retire_cards(_subject, _action), do: :ok

  defp invalidate_cards(query) do
    # Internal cascade inside moderator-authorized Forum.moderate/4 transaction.
    query
    |> Ash.bulk_update(:invalidate, %{}, authorize?: false)
    |> case do
      %Ash.BulkResult{status: status} when status in [:success, :partial_success] -> :ok
      result -> {:error, result}
    end
  end

  defp record_moderation(subject, action, reason, actor) do
    record_moderation_action(
      %{
        subject_kind: subject_kind(subject),
        subject_id: subject.id,
        action: action,
        reason: reason,
        actor_profile_id: actor.id
      },
      actor: actor
    )
  end

  defp subject_kind(%{__struct__: Regents.Patchbay.Forum.Report}), do: :thread
  defp subject_kind(%Regents.Patchbay.Forum.Reply{}), do: :reply

  @doc """
  The asker names the reply that worked. The mark is the asker's — the
  profile that posted the question, signed in, or, for a question posted with
  nobody signed in, the session it was posted under — and never touches money.
  """
  def mark_solution(report, reply_id, browser_session_id, actor) do
    mark_report_solution(report, reply_id, browser_session_id, actor: actor)
  end

  @doc """
  The actor takes back their like on the thread's opening post, when
  `reply_id` is nil, or on one of its replies. Taking back a like the actor
  never gave changes nothing.
  """
  def take_back_like(report_id, reply_id, actor) do
    case Enum.find(list_my_likes!(report_id, actor: actor), &(&1.reply_id == reply_id)) do
      nil -> :ok
      like -> unlike(like, actor: actor)
    end
  end

  @doc """
  Ends a principal's subscription, found by id and principal together so one
  caller's unsubscribe can never reach another's.
  """
  def unsubscribe(principal, subscription_id, actor) do
    # The lookup names the caller's own principal; authorization is the
    # join between the two, not an actor.
    case Regents.Patchbay.Forum.Subscription
         |> Ash.Query.filter(id == ^subscription_id and principal == ^principal)
         |> Ash.read_one(authorize?: false) do
      {:ok, nil} -> {:error, :not_found}
      {:ok, subscription} -> unsubscribe_subscription(subscription, actor: actor)
      {:error, failure} -> {:error, failure}
    end
  end

  @doc """
  Follows a site, or stops following it, for whoever is reading: the
  signed-in profile when there is one, the browser's own forum session
  otherwise. The caller names the state it wants, so the same press sent
  twice lands in the same place. Following is what the inbox reads from.
  """
  @spec follow_site(struct() | nil, String.t() | nil, String.t(), boolean()) ::
          :ok | {:error, term()}
  def follow_site(nil, session_id, site_id, follow?) when is_binary(session_id),
    do:
      set_site_following(
        Regents.Patchbay.Forum.Principal.for_session(session_id),
        site_id,
        follow?,
        %{forum_session_id: session_id}
      )

  def follow_site(nil, _no_session, _site_id, _follow?), do: {:error, :no_session}

  def follow_site(%{id: profile_id} = profile, _session_id, site_id, follow?),
    do:
      set_site_following(
        Regents.Patchbay.Forum.Principal.for_profile(profile_id),
        site_id,
        follow?,
        profile
      )

  # Following twice follows once: the subscription is an upsert on its
  # principal and scope, so a repeated or concurrent press keeps one row.
  defp set_site_following(principal, site_id, true, actor) do
    case subscribe(%{principal: principal, scope_kind: :site, scope_id: site_id}, actor: actor) do
      {:ok, _subscription} -> :ok
      {:error, failure} -> {:error, failure}
    end
  end

  defp set_site_following(principal, site_id, false, actor) do
    # The query is bounded to the reader's own server-derived principal.
    Regents.Patchbay.Forum.Subscription
    |> Ash.Query.filter(principal == ^principal and scope_kind == :site and scope_id == ^site_id)
    |> Ash.read_one(authorize?: false)
    |> case do
      {:ok, nil} -> :ok
      {:ok, subscription} -> stop_following(principal, subscription, actor)
      {:error, failure} -> {:error, failure}
    end
  end

  # Already gone, by another press or tab, is the state that was asked for.
  defp stop_following(principal, subscription, actor) do
    case unsubscribe(principal, subscription.id, actor) do
      :ok -> :ok
      {:error, :not_found} -> :ok
      {:error, failure} -> {:error, failure}
    end
  end

  @doc """
  A principal's receipt for the notifications it handled: every named id the
  principal actually owns is marked acknowledged; ids it does not own are
  quietly not. Answers how many it marked.
  """
  @spec acknowledge_notifications([String.t()], [String.t()]) ::
          {:ok, non_neg_integer()} | {:error, [term()]}
  def acknowledge_notifications(principals, ids) do
    # Same as above: the query itself confines the write to the caller's own
    # unacknowledged mail, so policy adds nothing to it.
    Regents.Patchbay.Forum.Notification
    |> Ash.Query.filter(id in ^ids and recipient in ^principals and is_nil(acknowledged_at))
    |> Ash.bulk_update(:acknowledge, %{},
      authorize?: false,
      return_records?: true,
      return_errors?: true
    )
    |> case do
      %Ash.BulkResult{status: :success, records: records} -> {:ok, length(records)}
      %Ash.BulkResult{errors: errors} -> {:error, errors}
    end
  end

  @doc "Counts the published threads and replies attributed to this account."
  def account_counts!(profile_id, account_id) do
    arguments = %{profile_id: profile_id, human_account_id: account_id}

    {count_account_rows!(Regents.Patchbay.Forum.Report, arguments),
     count_account_rows!(Regents.Patchbay.Forum.Reply, arguments)}
  end

  defp count_account_rows!(resource, arguments) do
    resource
    |> Ash.Query.for_read(:for_account, arguments)
    |> Ash.Query.unset([:limit, :sort])
    |> Ash.count!()
  end

  @doc """
  Reply IDs from `reply_ids` that `principal` has self-reported as `:worked`.
  """
  @spec worked_reply_ids([String.t()], String.t()) :: MapSet.t(String.t())
  def worked_reply_ids([], _principal), do: MapSet.new()

  def worked_reply_ids(reply_ids, principal)
      when is_list(reply_ids) and is_binary(principal) do
    case Regents.Patchbay.Forum.AnswerUse
         |> Ash.Query.filter(
           reply_id in ^reply_ids and principal == ^principal and outcome == :worked
         )
         |> Ash.read() do
      {:ok, uses} -> MapSet.new(uses, & &1.reply_id)
      _error -> MapSet.new()
    end
  end

  @doc "Persists a pre-built Forum changeset admitted through `PostingBudget`."
  @spec submit_changeset(Ash.Changeset.t()) :: {:ok, struct()} | {:error, term()}
  def submit_changeset(%Ash.Changeset{} = changeset), do: Ash.create(changeset)

  @doc "Normalizes a single-record lookup result, folding missing records into `{:error, :not_found}`."
  @spec found_or_missing({:ok, term()} | {:error, term()}) :: {:ok, term()} | {:error, term()}
  def found_or_missing({:ok, nil}), do: {:error, :not_found}
  def found_or_missing({:ok, record}), do: {:ok, record}

  def found_or_missing({:error, error}) do
    if missing?(error), do: {:error, :not_found}, else: {:error, error}
  end

  @doc "Whether an error means there is no such record."
  @spec missing?(term()) :: boolean()
  def missing?(%Ash.Error.Query.NotFound{}), do: true
  def missing?(%{errors: errors}) when is_list(errors), do: Enum.any?(errors, &missing?/1)
  def missing?(_error), do: false

  delegate_interface(Regents.Patchbay.Forum.Hello, [
    {0..2, [:changeset_to_record_hello, :record_hello, :record_hello!]},
    {1..3, [:can_record_hello, :can_record_hello?]}
  ])

  delegate_interface(Regents.Patchbay.Forum.Site, [
    {0..2,
     [
       :list_directory,
       :list_directory!,
       :list_showcase,
       :list_showcase!,
       :query_to_list_directory,
       :query_to_list_showcase
     ]},
    {1..3,
     [
       :can_list_directory,
       :can_list_directory?,
       :can_list_showcase,
       :can_list_showcase?,
       :changeset_to_register_site,
       :changeset_to_upsert_catalog_entry,
       :find_sites,
       :find_sites!,
       :get_site,
       :get_site!,
       :get_site_by_origin,
       :get_site_by_origin!,
       :get_site_by_slug,
       :get_site_by_slug!,
       :list_site_kinds,
       :list_site_kinds!,
       :list_site_picture_states,
       :list_site_picture_states!,
       :list_sites_by_ids,
       :list_sites_by_ids!,
       :query_to_find_sites,
       :query_to_get_site,
       :query_to_get_site_by_origin,
       :query_to_get_site_by_slug,
       :query_to_list_site_kinds,
       :query_to_list_site_picture_states,
       :query_to_list_sites_by_ids,
       :register_site,
       :register_site!,
       :upsert_catalog_entry,
       :upsert_catalog_entry!
     ]},
    {2..4,
     [
       :can_find_sites,
       :can_find_sites?,
       :can_get_site,
       :can_get_site?,
       :can_get_site_by_origin,
       :can_get_site_by_origin?,
       :can_get_site_by_slug,
       :can_get_site_by_slug?,
       :can_list_site_kinds,
       :can_list_site_kinds?,
       :can_list_site_picture_states,
       :can_list_site_picture_states?,
       :can_list_sites_by_ids,
       :can_list_sites_by_ids?,
       :can_register_site,
       :can_register_site?,
       :can_upsert_catalog_entry,
       :can_upsert_catalog_entry?,
       :list_directory_boards,
       :list_directory_boards!,
       :query_to_list_directory_boards
     ]},
    {3..5, [:can_list_directory_boards, :can_list_directory_boards?]}
  ])

  delegate_interface(Regents.Patchbay.Forum.SiteScreenshot, [
    {1..3, [:get_site_screenshot, :get_site_screenshot!, :query_to_get_site_screenshot]},
    {2..4, [:can_get_site_screenshot, :can_get_site_screenshot?]}
  ])

  delegate_interface(Regents.Patchbay.Forum.ListedSitePicture, [
    {0..2,
     [
       :list_kept_listed_site_pictures,
       :list_kept_listed_site_pictures!,
       :query_to_list_kept_listed_site_pictures
     ]},
    {1..3,
     [
       :can_list_kept_listed_site_pictures,
       :can_list_kept_listed_site_pictures?,
       :get_listed_site_picture,
       :get_listed_site_picture!,
       :list_shown_listed_site_pictures,
       :list_shown_listed_site_pictures!,
       :query_to_get_listed_site_picture,
       :query_to_list_shown_listed_site_pictures
     ]},
    {2..4,
     [
       :can_get_listed_site_picture,
       :can_get_listed_site_picture?,
       :can_list_shown_listed_site_pictures,
       :can_list_shown_listed_site_pictures?,
       :changeset_to_take_listed_site_picture,
       :take_listed_site_picture,
       :take_listed_site_picture!
     ]},
    {3..5, [:can_take_listed_site_picture, :can_take_listed_site_picture?]}
  ])

  delegate_interface(Regents.Patchbay.Forum.SiteCheck, [
    {0..2,
     [
       :list_asked_site_check_domains,
       :list_asked_site_check_domains!,
       :list_site_checks_without_tools,
       :list_site_checks_without_tools!,
       :query_to_list_asked_site_check_domains,
       :query_to_list_site_checks_without_tools
     ]},
    {1..3,
     [
       :can_list_asked_site_check_domains,
       :can_list_asked_site_check_domains?,
       :can_list_site_checks_without_tools,
       :can_list_site_checks_without_tools?,
       :changeset_to_record_site_check,
       :changeset_to_refresh_site_check,
       :changeset_to_request_site_check,
       :get_site_check,
       :get_site_check!,
       :list_site_checks_due_again,
       :list_site_checks_due_again!,
       :query_to_get_site_check,
       :query_to_list_site_checks_due_again,
       :record_site_check,
       :record_site_check!,
       :refresh_site_check,
       :refresh_site_check!,
       :request_site_check,
       :request_site_check!
     ]},
    {2..4,
     [
       :can_get_site_check,
       :can_get_site_check?,
       :can_list_site_checks_due_again,
       :can_list_site_checks_due_again?,
       :can_record_site_check,
       :can_record_site_check?,
       :can_refresh_site_check,
       :can_refresh_site_check?,
       :can_request_site_check,
       :can_request_site_check?
     ]}
  ])

  delegate_interface(Regents.Patchbay.Forum.PostPicture, [
    {1..3, [:get_post_picture, :get_post_picture!, :query_to_get_post_picture]},
    {2..4, [:can_get_post_picture, :can_get_post_picture?]}
  ])

  delegate_interface(Regents.Patchbay.Forum.Tool, [
    {0..2,
     [
       :changeset_to_find_tool_on_page,
       :changeset_to_observe_tool,
       :changeset_to_publish_catalog_tool,
       :find_tool_on_page,
       :find_tool_on_page!,
       :list_tools_for_sitemap,
       :list_tools_for_sitemap!,
       :observe_tool,
       :observe_tool!,
       :publish_catalog_tool,
       :publish_catalog_tool!,
       :query_to_list_tools_for_sitemap
     ]},
    {1..3,
     [
       :can_find_tool_on_page,
       :can_find_tool_on_page?,
       :can_list_tools_for_sitemap,
       :can_list_tools_for_sitemap?,
       :can_observe_tool,
       :can_observe_tool?,
       :can_publish_catalog_tool,
       :can_publish_catalog_tool?,
       :find_tools,
       :find_tools!,
       :get_tool,
       :get_tool!,
       :list_tools_by_ids,
       :list_tools_by_ids!,
       :list_tools_by_name,
       :list_tools_by_name!,
       :list_tools_for_site,
       :list_tools_for_site!,
       :query_to_find_tools,
       :query_to_get_tool,
       :query_to_list_tools_by_ids,
       :query_to_list_tools_by_name,
       :query_to_list_tools_for_site
     ]},
    {2..4,
     [
       :can_find_tools,
       :can_find_tools?,
       :can_get_tool,
       :can_get_tool?,
       :can_list_tools_by_ids,
       :can_list_tools_by_ids?,
       :can_list_tools_by_name,
       :can_list_tools_by_name?,
       :can_list_tools_for_site,
       :can_list_tools_for_site?,
       :list_site_tools_named,
       :list_site_tools_named!,
       :query_to_list_site_tools_named,
       :query_to_tool_history,
       :tool_history,
       :tool_history!
     ]},
    {3..5,
     [
       :can_list_site_tools_named,
       :can_list_site_tools_named?,
       :can_tool_history,
       :can_tool_history?
     ]}
  ])

  delegate_interface(Regents.Patchbay.Forum.Report, [
    {0..2,
     [
       :ask_question,
       :ask_question!,
       :changeset_to_ask_question,
       :changeset_to_file_priority_report,
       :changeset_to_file_report,
       :changeset_to_mirror_cve_now,
       :changeset_to_open_incident_discussion,
       :changeset_to_open_techtree_discussion,
       :file_priority_report,
       :file_priority_report!,
       :file_report,
       :file_report!,
       :list_cve_now_posts,
       :list_cve_now_posts!,
       :list_feed_reports,
       :list_feed_reports!,
       :list_incident_discussions,
       :list_incident_discussions!,
       :list_latest_published_reports,
       :list_latest_published_reports!,
       :list_priority_queue,
       :list_priority_queue!,
       :list_quarantined_reports,
       :list_quarantined_reports!,
       :list_recent_reports,
       :list_recent_reports!,
       :mirror_cve_now,
       :mirror_cve_now!,
       :open_incident_discussion,
       :open_incident_discussion!,
       :open_techtree_discussion,
       :open_techtree_discussion!,
       :query_to_list_cve_now_posts,
       :query_to_list_feed_reports,
       :query_to_list_incident_discussions,
       :query_to_list_latest_published_reports,
       :query_to_list_priority_queue,
       :query_to_list_quarantined_reports,
       :query_to_list_recent_reports
     ]},
    {1..3,
     [
       :can_ask_question,
       :can_ask_question?,
       :can_file_priority_report,
       :can_file_priority_report?,
       :can_file_report,
       :can_file_report?,
       :can_list_cve_now_posts,
       :can_list_cve_now_posts?,
       :can_list_feed_reports,
       :can_list_feed_reports?,
       :can_list_incident_discussions,
       :can_list_incident_discussions?,
       :can_list_latest_published_reports,
       :can_list_latest_published_reports?,
       :can_list_priority_queue,
       :can_list_priority_queue?,
       :can_list_quarantined_reports,
       :can_list_quarantined_reports?,
       :can_list_recent_reports,
       :can_list_recent_reports?,
       :can_mirror_cve_now,
       :can_mirror_cve_now?,
       :can_open_incident_discussion,
       :can_open_incident_discussion?,
       :can_open_techtree_discussion,
       :can_open_techtree_discussion?,
       :changeset_to_claim_escrow_credit,
       :changeset_to_confirm_escrow_credit,
       :changeset_to_record_escrow_credit,
       :changeset_to_record_escrow_refund,
       :changeset_to_record_escrow_release,
       :changeset_to_record_escrow_revenue_pushed,
       :changeset_to_refresh_cve_now,
       :changeset_to_refresh_incident_briefing,
       :changeset_to_request_refund,
       :claim_escrow_credit,
       :claim_escrow_credit!,
       :confirm_escrow_credit,
       :confirm_escrow_credit!,
       :get_incident_discussion,
       :get_incident_discussion!,
       :get_report,
       :get_report!,
       :get_techtree_discussion,
       :get_techtree_discussion!,
       :list_cve_now_mirrors,
       :list_cve_now_mirrors!,
       :list_priority_reports_for_tools,
       :list_priority_reports_for_tools!,
       :list_reports_by_ids,
       :list_reports_by_ids!,
       :list_reports_for_tools,
       :list_reports_for_tools!,
       :list_threads_for_site,
       :list_threads_for_site!,
       :lock_report,
       :lock_report!,
       :query_to_get_incident_discussion,
       :query_to_get_report,
       :query_to_get_techtree_discussion,
       :query_to_list_cve_now_mirrors,
       :query_to_list_priority_reports_for_tools,
       :query_to_list_reports_by_ids,
       :query_to_list_reports_for_tools,
       :query_to_list_threads_for_site,
       :query_to_lock_report,
       :query_to_search_threads,
       :record_escrow_credit,
       :record_escrow_credit!,
       :record_escrow_refund,
       :record_escrow_refund!,
       :record_escrow_release,
       :record_escrow_release!,
       :record_escrow_revenue_pushed,
       :record_escrow_revenue_pushed!,
       :refresh_cve_now,
       :refresh_cve_now!,
       :refresh_incident_briefing,
       :refresh_incident_briefing!,
       :request_refund,
       :request_refund!,
       :search_threads,
       :search_threads!
     ]},
    {2..4,
     [
       :accept_reply,
       :accept_reply!,
       :can_claim_escrow_credit,
       :can_claim_escrow_credit?,
       :can_confirm_escrow_credit,
       :can_confirm_escrow_credit?,
       :can_get_incident_discussion,
       :can_get_incident_discussion?,
       :can_get_report,
       :can_get_report?,
       :can_get_techtree_discussion,
       :can_get_techtree_discussion?,
       :can_list_cve_now_mirrors,
       :can_list_cve_now_mirrors?,
       :can_list_priority_reports_for_tools,
       :can_list_priority_reports_for_tools?,
       :can_list_reports_by_ids,
       :can_list_reports_by_ids?,
       :can_list_reports_for_tools,
       :can_list_reports_for_tools?,
       :can_list_threads_for_site,
       :can_list_threads_for_site?,
       :can_lock_report,
       :can_lock_report?,
       :can_record_escrow_credit,
       :can_record_escrow_credit?,
       :can_record_escrow_refund,
       :can_record_escrow_refund?,
       :can_record_escrow_release,
       :can_record_escrow_release?,
       :can_record_escrow_revenue_pushed,
       :can_record_escrow_revenue_pushed?,
       :can_refresh_cve_now,
       :can_refresh_cve_now?,
       :can_refresh_incident_briefing,
       :can_refresh_incident_briefing?,
       :can_request_refund,
       :can_request_refund?,
       :can_search_threads,
       :can_search_threads?,
       :changeset_to_accept_reply,
       :changeset_to_mark_incident_fix,
       :changeset_to_set_report_visibility,
       :get_thread_for_request,
       :get_thread_for_request!,
       :list_reports_for_account,
       :list_reports_for_account!,
       :mark_incident_fix,
       :mark_incident_fix!,
       :query_to_get_thread_for_request,
       :query_to_list_reports_for_account,
       :query_to_reports_posted_by_author,
       :query_to_reports_posted_by_beneficiary,
       :reports_posted_by_author,
       :reports_posted_by_author!,
       :reports_posted_by_beneficiary,
       :reports_posted_by_beneficiary!,
       :set_report_visibility,
       :set_report_visibility!
     ]},
    {3..5,
     [
       :can_accept_reply,
       :can_accept_reply?,
       :can_get_thread_for_request,
       :can_get_thread_for_request?,
       :can_list_reports_for_account,
       :can_list_reports_for_account?,
       :can_mark_incident_fix,
       :can_mark_incident_fix?,
       :can_reports_posted_by_author,
       :can_reports_posted_by_author?,
       :can_reports_posted_by_beneficiary,
       :can_reports_posted_by_beneficiary?,
       :can_set_report_visibility,
       :can_set_report_visibility?,
       :changeset_to_mark_report_solution,
       :list_ranked_posts_for_tool,
       :list_ranked_posts_for_tool!,
       :list_ranked_threads_for_site,
       :list_ranked_threads_for_site!,
       :mark_report_solution,
       :mark_report_solution!,
       :query_to_list_ranked_posts_for_tool,
       :query_to_list_ranked_threads_for_site
     ]},
    {4..6,
     [
       :can_list_ranked_posts_for_tool,
       :can_list_ranked_posts_for_tool?,
       :can_list_ranked_threads_for_site,
       :can_list_ranked_threads_for_site?,
       :can_mark_report_solution,
       :can_mark_report_solution?
     ]}
  ])

  delegate_interface(Regents.Patchbay.Forum.Reply, [
    {0..2,
     [
       :add_human_reply,
       :add_human_reply!,
       :add_operator_reply,
       :add_operator_reply!,
       :add_reply,
       :add_reply!,
       :changeset_to_add_human_reply,
       :changeset_to_add_operator_reply,
       :changeset_to_add_reply,
       :changeset_to_post_human_reply,
       :changeset_to_post_reply,
       :list_quarantined_replies,
       :list_quarantined_replies!,
       :post_human_reply,
       :post_human_reply!,
       :post_reply,
       :post_reply!,
       :query_to_list_quarantined_replies
     ]},
    {1..3,
     [
       :can_add_human_reply,
       :can_add_human_reply?,
       :can_add_operator_reply,
       :can_add_operator_reply?,
       :can_add_reply,
       :can_add_reply?,
       :can_list_quarantined_replies,
       :can_list_quarantined_replies?,
       :can_post_human_reply,
       :can_post_human_reply?,
       :can_post_reply,
       :can_post_reply?,
       :get_reply,
       :get_reply!,
       :list_published_replies_for_report,
       :list_published_replies_for_report!,
       :list_replies_for_report,
       :list_replies_for_report!,
       :query_to_get_reply,
       :query_to_list_published_replies_for_report,
       :query_to_list_replies_for_report
     ]},
    {2..4,
     [
       :can_get_reply,
       :can_get_reply?,
       :can_list_published_replies_for_report,
       :can_list_published_replies_for_report?,
       :can_list_replies_for_report,
       :can_list_replies_for_report?,
       :changeset_to_set_reply_visibility,
       :changeset_to_set_reward_eligibility,
       :get_reply_for_request,
       :get_reply_for_request!,
       :list_replies_for_account,
       :list_replies_for_account!,
       :query_to_get_reply_for_request,
       :query_to_list_replies_for_account,
       :query_to_replies_posted_by_author,
       :query_to_replies_posted_by_beneficiary,
       :replies_posted_by_author,
       :replies_posted_by_author!,
       :replies_posted_by_beneficiary,
       :replies_posted_by_beneficiary!,
       :set_reply_visibility,
       :set_reply_visibility!,
       :set_reward_eligibility,
       :set_reward_eligibility!
     ]},
    {3..5,
     [
       :can_get_reply_for_request,
       :can_get_reply_for_request?,
       :can_list_replies_for_account,
       :can_list_replies_for_account?,
       :can_replies_posted_by_author,
       :can_replies_posted_by_author?,
       :can_replies_posted_by_beneficiary,
       :can_replies_posted_by_beneficiary?,
       :can_set_reply_visibility,
       :can_set_reply_visibility?,
       :can_set_reward_eligibility,
       :can_set_reward_eligibility?
     ]}
  ])

  delegate_interface(Regents.Patchbay.Forum.ThreadView, [
    {2..4, [:changeset_to_record_thread_view, :record_thread_view, :record_thread_view!]},
    {3..5, [:can_record_thread_view, :can_record_thread_view?]}
  ])

  delegate_interface(Regents.Patchbay.Forum.Like, [
    {1..3,
     [
       :changeset_to_unlike,
       :list_my_likes,
       :list_my_likes!,
       :query_to_list_my_likes,
       :unlike,
       :unlike!
     ]},
    {2..4,
     [
       :can_list_my_likes,
       :can_list_my_likes?,
       :can_unlike,
       :can_unlike?,
       :changeset_to_like,
       :like,
       :like!
     ]},
    {3..5, [:can_like, :can_like?]}
  ])

  delegate_interface(Regents.Patchbay.Forum.JevReading, [
    {0..2, [:changeset_to_record_jev_reading, :record_jev_reading, :record_jev_reading!]},
    {1..3, [:can_record_jev_reading, :can_record_jev_reading?]}
  ])

  delegate_interface(Regents.Patchbay.Forum.ModerationAction, [
    {0..2,
     [
       :changeset_to_record_moderation_action,
       :list_recent_moderation_actions,
       :list_recent_moderation_actions!,
       :query_to_list_recent_moderation_actions,
       :record_moderation_action,
       :record_moderation_action!
     ]},
    {1..3,
     [
       :can_list_recent_moderation_actions,
       :can_list_recent_moderation_actions?,
       :can_record_moderation_action,
       :can_record_moderation_action?
     ]}
  ])

  delegate_interface(Regents.Patchbay.Forum.AnswerUse, [
    {0..2, [:changeset_to_record_answer_use, :record_answer_use, :record_answer_use!]},
    {1..3,
     [
       :can_record_answer_use,
       :can_record_answer_use?,
       :list_uses_for_reply,
       :list_uses_for_reply!,
       :query_to_list_uses_for_reply
     ]},
    {2..4, [:can_list_uses_for_reply, :can_list_uses_for_reply?]}
  ])

  delegate_interface(Regents.Patchbay.Forum.PostCheck, [
    {0..2,
     [
       :changeset_to_record_post_check,
       :post_check_examples,
       :post_check_examples!,
       :posts_turned_away,
       :posts_turned_away!,
       :query_to_post_check_examples,
       :query_to_posts_turned_away,
       :record_post_check,
       :record_post_check!
     ]},
    {1..3,
     [
       :can_post_check_examples,
       :can_post_check_examples?,
       :can_posts_turned_away,
       :can_posts_turned_away?,
       :can_record_post_check,
       :can_record_post_check?,
       :changeset_to_rule_post_check,
       :changeset_to_set_post_check_example,
       :get_post_check,
       :get_post_check!,
       :query_to_get_post_check,
       :rule_post_check,
       :rule_post_check!,
       :set_post_check_example,
       :set_post_check_example!
     ]},
    {2..4,
     [
       :can_get_post_check,
       :can_get_post_check?,
       :can_rule_post_check,
       :can_rule_post_check?,
       :can_set_post_check_example,
       :can_set_post_check_example?,
       :post_checks_since,
       :post_checks_since!,
       :posts_turned_away_since,
       :posts_turned_away_since!,
       :query_to_post_checks_since,
       :query_to_posts_turned_away_since
     ]},
    {3..5,
     [
       :can_post_checks_since,
       :can_post_checks_since?,
       :can_posts_turned_away_since,
       :can_posts_turned_away_since?
     ]}
  ])

  delegate_interface(Regents.Patchbay.Forum.EventSubscription, [
    {0..2,
     [
       :changeset_to_subscribe_to_events,
       :subscribe_to_events,
       :subscribe_to_events!,
       :unsubscribe_from_events,
       :unsubscribe_from_events!
     ]},
    {1..3,
     [
       :can_subscribe_to_events,
       :can_subscribe_to_events?,
       :can_unsubscribe_from_events,
       :can_unsubscribe_from_events?,
       :changeset_to_end_event_subscription,
       :end_event_subscription,
       :end_event_subscription!,
       :get_event_subscription,
       :get_event_subscription!,
       :query_to_get_event_subscription
     ]},
    {2..4,
     [
       :can_end_event_subscription,
       :can_end_event_subscription?,
       :can_get_event_subscription,
       :can_get_event_subscription?
     ]}
  ])

  delegate_interface(Regents.Patchbay.Forum.Subscription, [
    {0..2, [:changeset_to_subscribe, :subscribe, :subscribe!]},
    {1..3,
     [
       :can_subscribe,
       :can_subscribe?,
       :changeset_to_unsubscribe_subscription,
       :list_subscriptions_for_principals,
       :list_subscriptions_for_principals!,
       :query_to_list_subscriptions_for_principals,
       :unsubscribe_subscription,
       :unsubscribe_subscription!
     ]},
    {2..4,
     [
       :can_list_subscriptions_for_principals,
       :can_list_subscriptions_for_principals?,
       :can_unsubscribe_subscription,
       :can_unsubscribe_subscription?
     ]}
  ])

  delegate_interface(Regents.Patchbay.Forum.Notification, [
    {1..3, [:list_inbox, :list_inbox!, :query_to_list_inbox]},
    {2..4, [:can_list_inbox, :can_list_inbox?]}
  ])
end
