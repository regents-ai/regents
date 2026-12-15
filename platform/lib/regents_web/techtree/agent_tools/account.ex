defmodule RegentsWeb.Techtree.AgentTools.Account do
  @moduledoc """
  Paired-agent hosted MCP tool actions for Techtree at `/mcp`: reading delivered
  projects, private Model Climb proof reports, and creating/listing/reading/
  cancelling Uplift Factory orders.

  Every action is gated by `{RegentAgents.Checks.Paired, repo: Regents.Repo}`
  and delegates strictly to Ash domain code interfaces (`Projects`, `ModelClimb`,
  `Factory`), returning uniform `%{error: %{code, message, hint}}` refusals.
  """

  use Ash.Resource,
    domain: RegentsWeb.Techtree.AgentTools,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Techtree.{Factory, ModelClimb, Network, Projects}
  alias Regents.Techtree.Factory.Order
  alias Regents.Techtree.Network.{Document, Error, Ingest, Key}

  alias RegentsWeb.Techtree.{
    AccountOrdersController,
    AgentAccountController,
    Outage,
    ProjectPackageController
  }

  alias RegentsWeb.Techtree.AgentTools.Public.Refused

  @max_mcp_package_bytes 350_000
  actions do
    action :account_projects, :map do
      description "List delivered Techtree projects belonging to your paired person, newest first."

      run fn _input, context ->
        case Outage.read(fn -> Projects.list_my_projects!(actor: context.actor) end) do
          {:ok, projects} ->
            {:ok, %{projects: Enum.map(projects, &AgentAccountController.listed/1)}}

          :database_down ->
            unavailable()
        end
      end
    end

    action :account_project, :map do
      description "Read one delivered Techtree project with its verdict, deployment_recommendation, structured manifest, rerun_test receipt, scoring, signal_contract, adoption card, report_md, and package download links."

      argument :id, :uuid,
        allow_nil?: false,
        description:
          "Delivered project UUID (36 chars) from techtree_account_projects or order.delivered_project_id."

      run fn %{arguments: %{id: id}}, context ->
        with {:ok, uuid} <- Ecto.UUID.cast(id),
             {:ok, %{} = project} <-
               Outage.read(fn -> Projects.get_my_project!(uuid, actor: context.actor) end) do
          {:ok, AgentAccountController.whole(project)}
        else
          :database_down ->
            unavailable()

          _missing ->
            refused(
              "project_not_found",
              "Your person has no project with that id.",
              "Call techtree_account_projects to list delivered projects."
            )
        end
      end
    end

    action :account_project_package, :map do
      description "Inspect and verify a delivered Techtree project's .tar.gz package archive (returns download_url and alias browser_download_url, signed_api_download_url, project_url, id, filename, content_type, size_bytes, sha256, file_paths, verdict, deployment_recommendation, adoption, adoption_md, skill_patch, and extracted text_files; set include_base64: true only when raw base64 .tar.gz bytes <= 350 KiB are needed inline)."

      argument :id, :uuid,
        allow_nil?: false,
        description:
          "Delivered project UUID (36 chars) from techtree_account_projects or order.delivered_project_id."

      argument :include_base64, :boolean,
        allow_nil?: true,
        default: false,
        description:
          "Set true ONLY when your caller needs raw base64 .tar.gz bytes inline over MCP (<= 350 KiB). Leave false (default) to keep LLM context lean and use download_url (also returned as browser_download_url), signed_api_download_url, adoption_md, and text_files instead."

      run fn %{arguments: args}, context ->
        id = args.id
        include_base64? = args[:include_base64] == true

        with {:ok, uuid} <- Ecto.UUID.cast(id),
             {:ok, %{} = project} <-
               Outage.read(fn ->
                 ProjectPackageController.read_package(uuid, actor: context.actor)
               end) do
          {:ok, build_package_metadata(project, context.actor, include_base64?)}
        else
          :database_down ->
            unavailable()

          _missing ->
            refused(
              "project_not_found",
              "Your person has no project package with that id.",
              "Call techtree_account_projects to list delivered projects."
            )
        end
      end
    end

    action :publication_submit, :map do
      description "Submit an independently signed Techtree Result proof bundle or withdrawal request as exact raw JSON text."

      argument :raw_body, :string, allow_nil?: false, constraints: [min_length: 2, trim?: false]
      argument :contributor_address, :string, allow_nil?: true
      argument :skill_name, :string, allow_nil?: true
      argument :skill_github_url, :string, allow_nil?: true

      run fn %{arguments: args}, context ->
        bytes = args.raw_body

        if byte_size(bytes) > Network.maximum_body_bytes() do
          refused(
            "submission_too_large",
            "Submission exceeds the maximum #{Network.maximum_body_bytes()} byte limit.",
            "Keep proof bundles within the documented size limit."
          )
        else
          submit_publication(bytes, args, context.actor)
        end
      end
    end

    action :model_climb_submit, :map do
      description "Verify and store a signed private Model Climb proof report for your paired person."

      argument :proof, :map, allow_nil?: false

      argument :idempotency_key, :string,
        allow_nil?: true,
        constraints: [min_length: 1, max_length: 255]

      run fn %{arguments: args}, context ->
        key =
          args[:idempotency_key] ||
            Map.get(args.proof, "report_digest") ||
            "sha256:" <>
              (:crypto.hash(:sha256, Jason.encode!(args.proof)) |> Base.encode16(case: :lower))

        case Outage.read(fn ->
               ModelClimb.submit_report(args.proof, key, actor: context.actor)
             end) do
          {:ok, {:ok, report}} ->
            {:ok,
             %{
               schema_version: "techtree.model-climb.operation.v1alpha1",
               operation_id: "model_climb_report_submit",
               report: report_summary(report),
               next_actions: [
                 %{
                   operation_id: "model_climb_report",
                   path: "/api/v1/techtree/model-climb/reports/#{report.report_digest}"
                 }
               ]
             }}

          {:ok, {:error, error}} ->
            refuse_model_climb_submit(error)

          :database_down ->
            unavailable()
        end
      end
    end

    action :model_climb_list, :map do
      description "List private Model Climb proof reports stored for your paired person, newest first."

      run fn _input, context ->
        case Outage.read(fn -> ModelClimb.list_my_reports!(actor: context.actor) end) do
          {:ok, reports} ->
            {:ok, %{reports: Enum.map(reports, &report_summary/1)}}

          :database_down ->
            unavailable()
        end
      end
    end

    action :model_climb_show, :map do
      description "Read one private Model Climb proof report by digest for your paired person."

      argument :digest, :string, allow_nil?: false, constraints: [min_length: 10, max_length: 120]

      run fn %{arguments: %{digest: digest}}, context ->
        case Outage.read(fn -> ModelClimb.get_my_report(digest, actor: context.actor) end) do
          {:ok, {:ok, %{} = report}} ->
            {:ok,
             %{
               report:
                 report
                 |> report_summary()
                 |> Map.put(:proof, Jason.decode!(report.proof))
             }}

          {:ok, _missing} ->
            refused(
              "not_found",
              "No Model Climb report with that digest belongs to your paired person.",
              "Call techtree_model_climb_list to list available report digests."
            )

          :database_down ->
            unavailable()
        end
      end
    end

    action :orders_list, :map do
      description "List Techtree Uplift Factory orders belonging to your paired person, newest first, with active/past summary counts and live progress."

      run fn _input, context ->
        case Outage.read(fn -> Factory.list_my_orders!(actor: context.actor) end) do
          {:ok, orders} ->
            {:ok, AccountOrdersController.filter_and_serialize_orders(orders, %{}, context.actor)}

          :database_down ->
            unavailable()
        end
      end
    end

    action :orders_active, :map do
      description "List currently active / in-flight Techtree Uplift Factory orders belonging to your paired person, newest first, with live progress and counts."

      run fn _input, context ->
        case Outage.read(fn -> Factory.list_my_orders!(actor: context.actor) end) do
          {:ok, orders} ->
            {:ok,
             AccountOrdersController.filter_and_serialize_orders(
               orders,
               %{scope: "active"},
               context.actor
             )}

          :database_down ->
            unavailable()
        end
      end
    end

    action :orders_past, :map do
      description "List past / completed Techtree Uplift Factory orders (delivered, failed, cancelled) belonging to your paired person, newest first, with verdicts and delivered project links."

      run fn _input, context ->
        case Outage.read(fn -> Factory.list_my_orders!(actor: context.actor) end) do
          {:ok, orders} ->
            {:ok,
             AccountOrdersController.filter_and_serialize_orders(
               orders,
               %{scope: "past"},
               context.actor
             )}

          :database_down ->
            unavailable()
        end
      end
    end

    action :orders_show, :map do
      description "Read one Techtree Uplift Factory order's state, pricing terms, live progress, preflight, adoption plan/report, trace_url, delivered_project_id, delivered_project_package_url, and next_step."

      argument :id, :uuid,
        allow_nil?: false,
        description: "Order UUID (36 chars) from techtree_orders_list."

      run fn %{arguments: %{id: id}}, context ->
        with {:ok, uuid} <- Ecto.UUID.cast(id),
             {:ok, %Order{} = order} <-
               Outage.read(fn -> Factory.get_my_order!(uuid, actor: context.actor) end) do
          {:ok, AccountOrdersController.serialize_order(order)}
        else
          :database_down ->
            unavailable()

          _missing ->
            refused(
              "order_not_found",
              "Your person has no Techtree order with that id.",
              "Call techtree_orders_list to list your orders."
            )
        end
      end
    end

    action :orders_track, :map do
      description "Track live progress, round-by-round search plateau telemetry, preflight power checks, owner_order_url, and SSE events_url for one Techtree Uplift Factory order."

      argument :id, :uuid,
        allow_nil?: false,
        description: "Order UUID (36 chars) from techtree_orders_list or techtree_orders_active."

      run fn %{arguments: %{id: id}}, context ->
        with {:ok, uuid} <- Ecto.UUID.cast(id),
             {:ok, %Order{} = order} <-
               Outage.read(fn -> Factory.get_my_order!(uuid, actor: context.actor) end) do
          {:ok, AccountOrdersController.serialize_order_status(order)}
        else
          :database_down ->
            unavailable()

          _missing ->
            refused(
              "order_not_found",
              "Your person has no Techtree order with that id.",
              "Call techtree_orders_list or techtree_orders_active to list your orders."
            )
        end
      end
    end

    action :orders_trace, :map do
      description "Read the customer-safe JSON execution trace released on a delivered pilot order."

      argument :id, :uuid,
        allow_nil?: false,
        description: "Delivered pilot order UUID (36 chars) whose trace_url is non-null."

      run fn %{arguments: %{id: id}}, context ->
        case Outage.read(fn -> Factory.get_released_trace(id, actor: context.actor) end) do
          {:ok, {:ok, bytes}} when is_binary(bytes) ->
            {:ok, Jason.decode!(bytes)}

          :database_down ->
            unavailable()

          _missing ->
            refused(
              "trace_not_found",
              "No released execution trace is available for that order.",
              "Check techtree_orders_show to confirm state is delivered and trace_url is present."
            )
        end
      end
    end

    action :orders_create, :map do
      description "Request a managed Techtree Uplift Factory pilot order in lane skills ($149 USDC max; $129 refund / $20 diagnostic if >= 90% baseline, not improved, or inconclusive), evals ($399 USDC), environments ($899 USDC), models ($1,490 standard / $2,990 MoE USDC), forecasting ($1,790 USDC), or model_climb ($2,490 USDC). Note: /mcp caps total JSON payloads at 512 KiB (<= 500,000 base64 chars / ~370 KiB raw archive); for larger <= 5 MiB intake archives use POST /api/v1/techtree/account/orders or `regents techtree orders create --materials <dir-or-tar.gz>`."

      argument :lane, :atom,
        allow_nil?: false,
        constraints: [
          one_of: [:skills, :evals, :environments, :models, :forecasting, :model_climb]
        ],
        description:
          "Exact Techtree lane: skills, evals, environments, models, forecasting, or model_climb."

      argument :title, :string,
        allow_nil?: false,
        constraints: [min_length: 1, max_length: 200],
        description: "Short order title (1-200 chars)."

      argument :success, :string,
        allow_nil?: false,
        constraints: [min_length: 1, max_length: 2000],
        description: "Measurable acceptance criterion for the run."

      argument :project_name, :string,
        allow_nil?: true,
        constraints: [max_length: 63],
        description: "Optional lowercase slug (letters, digits, hyphens; <= 63 chars)."

      argument :customer_company, :string, allow_nil?: true, constraints: [max_length: 200]
      argument :customer_contact_name, :string, allow_nil?: true, constraints: [max_length: 200]
      argument :customer_contact_email, :string, allow_nil?: true, constraints: [max_length: 320]

      argument :adoption_workflow, :string,
        allow_nil?: true,
        constraints: [min_length: 1, max_length: 500],
        description: "Optional pre-run adoption plan: recurring workflow using this deliverable."

      argument :adoption_setup, :string,
        allow_nil?: true,
        constraints: [min_length: 1, max_length: 500],
        description: "Optional pre-run adoption plan: agent harness, runtime, and model setup."

      argument :adoption_owner, :string,
        allow_nil?: true,
        constraints: [min_length: 1, max_length: 200],
        description: "Optional pre-run adoption plan: person or team installing the result."

      argument :adoption_target, :string,
        allow_nil?: true,
        constraints: [min_length: 1, max_length: 500],
        description: "Optional pre-run adoption plan: measurable bar needed before adopting."

      argument :adoption_failure_cost, :string,
        allow_nil?: true,
        constraints: [max_length: 500],
        description:
          "Optional pre-run adoption plan: what failure costs today (retries, review time, bad actions, latency, or spend)."

      argument :adoption_blocker, :string,
        allow_nil?: true,
        constraints: [max_length: 500],
        description:
          "Optional pre-run adoption plan: what could still prevent deployment if the target bar is met (approval, diff format, agent harness, security review)."

      argument :runbook, :map,
        allow_nil?: true,
        description:
          "Optional automation policy object; ONLY keys allowed: mode ('supervised'|'auto'), auto_deliver (boolean), max_gpu_cents (integer 0..1000000), default_gpu ('auto'|'L4'|'G4'|'A100'|'H100'), default_learning_rate (number in (0, 1]), default_training_mode ('sft'|'rl'). Omit if unsure."

      argument :material_archive_base64, :string,
        allow_nil?: true,
        constraints: [max_length: 500_000],
        description:
          "Optional exact base64 .tar.gz string (<= 500,000 base64 chars / ~370 KiB raw over /mcp; up to 5 MiB via HTTP/CLI; check size limits first at POST /api/v1/techtree/upload-preflight) returned by packing your local directory on disk first, or omit this field — NEVER fabricate, guess, or type base64 bytes yourself."

      argument :material_archive_sha256, :string,
        allow_nil?: true,
        constraints: [min_length: 64, max_length: 64],
        description:
          "Optional lowercase 64-char hex SHA-256 of the raw .tar.gz bytes before base64 encoding; verified against decoded material_archive_base64 (rejected on mismatch)."

      run fn %{arguments: args}, context ->
        params =
          Map.new(args, fn
            {k, v} when is_atom(v) and not is_boolean(v) and not is_nil(v) ->
              {Atom.to_string(k), Atom.to_string(v)}

            {k, v} ->
              {Atom.to_string(k), v}
          end)

        with :ok <- AccountOrdersController.verify_optional_base64_digest(params),
             {:ok, input} <- AccountOrdersController.build_request_input(params) do
          create_order_from_input(input, context.actor)
        else
          {:error, code, message, hint} ->
            refused(code, message, hint)
        end
      end
    end

    action :orders_create_skills_promo, :map do
      description ~S|Upload a base64 .tar.gz Skill archive (SKILL.md plus cases/<id>.json >= 3 files at tar root or inside one top-level folder; each cases/<id>.json must contain ONLY {"prompt": "...", "answer": "...", "wrong": "..."}) to start an at-cost card-paid Skills promotion order ($20 diagnostic cap if >= 90% baseline, not improved, or inconclusive). Preflight archive size/digest limits first at POST /api/v1/techtree/upload-preflight. Note: /mcp caps total JSON payloads at 512 KiB (<= 500,000 base64 chars / ~370 KiB raw); for larger <= 5 MiB archives use POST /api/v1/techtree/account/orders/skills-promo or `regents techtree orders create-skills-promo`.|

      argument :material_archive_base64, :string,
        allow_nil?: false,
        sensitive?: true,
        constraints: [max_length: 500_000],
        description:
          ~S|Exact base64 .tar.gz string (<= 500,000 base64 chars over /mcp; <= 5 MiB over HTTP/CLI) returned by packing your local Skill directory on disk first, containing SKILL.md and >= 3 cases/<id>.json files with exact keys {"prompt", "answer", "wrong"}. NEVER synthesize, guess, or type base64 bytes yourself.|

      argument :material_archive_sha256, :string,
        allow_nil?: true,
        constraints: [min_length: 64, max_length: 64],
        description:
          "Optional lowercase 64-char hex SHA-256 of the raw .tar.gz bytes before base64 encoding; verified against decoded material_archive_base64 (rejected on mismatch)."

      argument :request_id, :uuid,
        allow_nil?: true,
        description:
          "Optional 36-char UUID v4 for idempotent retries. Omit this field to auto-generate a UUID (never pass non-UUID strings)."

      run fn %{arguments: args}, context ->
        params = %{
          "material_archive_base64" => args.material_archive_base64,
          "material_archive_sha256" => args[:material_archive_sha256],
          "request_id" => args[:request_id]
        }

        case AccountOrdersController.submit_skills_promo(params, context.actor) do
          {:ok, order} -> {:ok, AccountOrdersController.serialize_order(order)}
          {:error, code, message, hint} -> refused(code, message, hint)
          :database_down -> unavailable()
        end
      end
    end

    action :orders_plan_adoption, :map do
      description "Save pre-run adoption commitments (workflow, setup, owner, target, plus optional failure_cost and blocker) on an open pilot order across any lane (skills, evals, environments, models, forecasting, model_climb)."

      argument :id, :uuid,
        allow_nil?: false,
        description: "Open order UUID (36 chars) from techtree_orders_list or order creation."

      argument :adoption_workflow, :string,
        allow_nil?: false,
        constraints: [min_length: 1, max_length: 500],
        description: "Recurring workflow or gate using this deliverable."

      argument :adoption_setup, :string,
        allow_nil?: false,
        constraints: [min_length: 1, max_length: 500],
        description: "Agent harness, runtime, and model setup."

      argument :adoption_owner, :string,
        allow_nil?: false,
        constraints: [min_length: 1, max_length: 200],
        description: "Person or team responsible for installing the result."

      argument :adoption_target, :string,
        allow_nil?: false,
        constraints: [min_length: 1, max_length: 500],
        description: "Measurable bar needed before adopting the result."

      argument :adoption_failure_cost, :string,
        allow_nil?: true,
        constraints: [max_length: 500],
        description:
          "Optional: what failure costs today (retries, review time, bad actions, latency, or spend)."

      argument :adoption_blocker, :string,
        allow_nil?: true,
        constraints: [max_length: 500],
        description:
          "Optional: what could still prevent deployment if the target bar is met (approval, diff format, agent harness, security review)."

      run fn %{arguments: args}, context ->
        params = %{
          "adoption_workflow" => args.adoption_workflow,
          "adoption_setup" => args.adoption_setup,
          "adoption_owner" => args.adoption_owner,
          "adoption_target" => args.adoption_target,
          "adoption_failure_cost" => args[:adoption_failure_cost],
          "adoption_blocker" => args[:adoption_blocker]
        }

        case AccountOrdersController.save_adoption_plan(args.id, params, context.actor) do
          {:ok, order} ->
            {:ok, AccountOrdersController.serialize_order(order)}

          :not_found ->
            refused(
              "order_not_found",
              "Your person has no Techtree order with that id.",
              "Call techtree_orders_list to list your orders."
            )

          {:error, code, message, hint} ->
            refused(code, message, hint)

          :database_down ->
            unavailable()
        end
      end
    end

    action :orders_report_adoption, :map do
      description "Record post-delivery adoption status (revised, test, or none) and optional next-job trigger on a delivered pilot order across any lane (skills, evals, environments, models, forecasting, model_climb)."

      argument :id, :uuid,
        allow_nil?: false,
        description: "Delivered order UUID (36 chars) from techtree_orders_list."

      argument :adoption_status, :atom,
        allow_nil?: false,
        constraints: [one_of: [:revised, :test, :none]],
        description:
          "Adoption outcome: revised (using delivered result), test (using test only), or none."

      argument :return_trigger, :string,
        allow_nil?: true,
        constraints: [max_length: 500],
        description:
          "Optional event that would trigger a follow-up run, such as a model upgrade or new failure."

      run fn %{arguments: args}, context ->
        params = %{
          "adoption_status" => Atom.to_string(args.adoption_status),
          "return_trigger" => args[:return_trigger]
        }

        case AccountOrdersController.save_adoption_report(args.id, params, context.actor) do
          {:ok, order} ->
            {:ok, AccountOrdersController.serialize_order(order)}

          :not_found ->
            refused(
              "order_not_found",
              "Your person has no Techtree order with that id.",
              "Call techtree_orders_list to list your orders."
            )

          {:error, code, message, hint} ->
            refused(code, message, hint)

          :database_down ->
            unavailable()
        end
      end
    end

    action :orders_submit_materials, :map do
      description "Upload benchmark materials for an order Sean has invited the customer to complete (/mcp cap: <= 500,000 base64 chars / ~370 KiB raw; check limits first at POST /api/v1/techtree/upload-preflight; use HTTP or CLI for archives up to 5 MiB)."
      argument :id, :uuid, allow_nil?: false

      argument :material_archive_base64, :string,
        allow_nil?: false,
        sensitive?: true,
        constraints: [max_length: 500_000],
        description:
          "Base64 of a .tar.gz archive (<= 500,000 base64 chars over /mcp; <= 5 MiB over HTTP/CLI)."

      argument :material_archive_sha256, :string,
        allow_nil?: true,
        constraints: [min_length: 64, max_length: 64],
        description:
          "Optional lowercase 64-char hex SHA-256 of the raw .tar.gz bytes before base64 encoding; verified against decoded material_archive_base64 (rejected on mismatch)."

      run fn %{arguments: args}, context ->
        params = %{
          "material_archive_base64" => args.material_archive_base64,
          "material_archive_sha256" => args[:material_archive_sha256]
        }

        with :ok <- AccountOrdersController.verify_optional_base64_digest(params),
             {:ok, {:ok, order}} <-
               Outage.read(fn ->
                 Factory.submit_pilot_materials(args.id, args.material_archive_base64,
                   actor: context.actor
                 )
               end) do
          {:ok, AccountOrdersController.serialize_order(order)}
        else
          {:error, code, message, hint} ->
            refused(code, message, hint)

          {:ok, {:error, reason}} ->
            refused(
              "materials_invalid",
              Factory.format_error(reason, "Archive unavailable."),
              "Use the materials request from your open invoice."
            )

          :database_down ->
            unavailable()
        end
      end
    end

    action :orders_authorize_payment, :map do
      description "Save the paying wallet’s signed authorization for sponsored relay. Sean reviews payment and materials before he starts work."
      argument :id, :uuid, allow_nil?: false
      argument :signature, :string, allow_nil?: false, sensitive?: true
      argument :valid_before, :string, allow_nil?: false

      run fn %{arguments: args}, context ->
        case Outage.read(fn ->
               Factory.authorize_pilot_payment(args.id, args.signature, args.valid_before,
                 actor: context.actor
               )
             end) do
          {:ok, {:ok, order}} ->
            {:ok, AccountOrdersController.serialize_order(order)}

          {:ok, {:error, message}} ->
            refused(
              "invalid_authorization",
              message,
              "Sign the payment terms from your outstanding order."
            )

          :database_down ->
            unavailable()
        end
      end
    end

    action :orders_confirm_payment, :map do
      description "Check an existing sponsored factory invoice payment on Base. Never sends money."
      argument :id, :uuid, allow_nil?: false
      argument :transaction_hash, :string, allow_nil?: false, constraints: [max_length: 66]

      run fn %{arguments: args}, context ->
        case Outage.read(fn ->
               Factory.confirm_pilot_payment(args.id, args.transaction_hash, actor: context.actor)
             end) do
          {:ok, {:ok, order}} ->
            {:ok, AccountOrdersController.serialize_order(order)}

          {:ok, {:error, message}} ->
            refused(
              "unverified_payment",
              Factory.format_error(message, "Payment could not be recorded."),
              "Check the sponsored transaction for this invoice."
            )

          :database_down ->
            unavailable()
        end
      end
    end

    action :orders_cancel, :map do
      description "Cancel an unpaid Techtree Uplift Factory order."

      argument :id, :string, allow_nil?: false, constraints: [min_length: 36, max_length: 36]

      run fn %{arguments: %{id: id}}, context ->
        with {:ok, uuid} <- Ecto.UUID.cast(id),
             {:ok, %Order{} = order} <-
               Outage.read(fn -> Factory.get_my_order!(uuid, actor: context.actor) end),
             {:ok, result} <-
               Outage.read(fn -> Factory.cancel_order(order, actor: context.actor) end) do
          case result do
            {:ok, cancelled} ->
              {:ok, AccountOrdersController.serialize_order(cancelled)}

            {:error, _error} ->
              refused(
                "order_not_cancellable",
                "Order is in state #{order.state} and cannot be cancelled.",
                "You can cancel a pilot while payment is pending, or managed work before payment."
              )
          end
        else
          :database_down ->
            unavailable()

          _missing ->
            refused(
              "order_not_found",
              "Your person has no Techtree order with that id.",
              "Call techtree_orders_list to list your orders."
            )
        end
      end
    end
  end

  policies do
    policy always() do
      forbid_unless {RegentAgents.Checks.Paired, repo: Regents.Repo}
      authorize_if actor_attribute_equals(:role, :agent)
    end
  end

  defp submit_publication(bytes, args, actor) do
    origin = RegentsWeb.Endpoint.url()

    case Document.kind(bytes) do
      {:ok, :submission} ->
        submit_proof_bundle(bytes, args, actor, origin)

      {:ok, :withdrawal} ->
        submit_withdrawal(bytes, actor, origin)

      {:error, %Error{} = error} ->
        refused(
          error.code,
          error.message,
          "Send exact signed JSON proof bundle or withdrawal bytes; see /techtree/docs/publish."
        )
    end
  end

  defp submit_proof_bundle(bytes, args, actor, origin) do
    options = [
      actor: actor,
      contributor_address: args[:contributor_address],
      skill_name: args[:skill_name],
      skill_github_url: args[:skill_github_url],
      origin: origin
    ]

    accepted =
      case Key.load() do
        {:ok, key} -> Ingest.accept(bytes, key, options)
        :error -> Ingest.recall(bytes, options)
      end

    case accepted do
      {:ok, entry, _outcome} ->
        {:ok, Jason.decode!(entry.receipt_bytes)}

      :unrecorded ->
        refused(
          "network_key_unavailable",
          "This site cannot countersign a receipt right now; nothing was recorded.",
          "Send the same document again later."
        )

      {:error, %Error{} = error} ->
        refused(
          error.code,
          error.message,
          "Fix what the message names and resubmit; see /techtree/docs/publish."
        )
    end
  end

  defp submit_withdrawal(bytes, actor, origin) do
    withdrawn =
      case Key.load() do
        {:ok, key} -> Ingest.withdraw(bytes, key, origin, actor: actor)
        :error -> Ingest.recall_withdrawal(bytes, actor: actor)
      end

    case withdrawn do
      {:ok, entry, _outcome} ->
        {:ok, Jason.decode!(entry.withdrawal_receipt_bytes)}

      :unrecorded ->
        refused(
          "network_key_unavailable",
          "This site cannot countersign a withdrawal receipt right now; nothing was recorded.",
          "Send the same document again later."
        )

      {:error, %Error{} = error} ->
        refused(
          error.code,
          error.message,
          "Fix what the message names and resubmit; see /techtree/docs/publish."
        )
    end
  end

  defp refuse_model_climb_submit(error) do
    case Ash.Error.to_error_class(error) do
      %Ash.Error.Invalid{errors: errors} ->
        case Enum.find(errors, &(Map.get(&1, :field) in [:proof, :idempotency_key])) do
          %{field: :idempotency_key} ->
            refused(
              "idempotency_conflict",
              "This idempotency_key was already used for a different proof.",
              "Send this proof with its own key; resend the first proof with its original key."
            )

          %{field: :proof, message: message} ->
            refused(
              "validation_error",
              message,
              "`regents techtree proof verify` runs every check locally; fix the failing check and resubmit."
            )

          _other ->
            refused(
              "validation_error",
              "The proof could not be read.",
              "Send the proof document as proof."
            )
        end

      _other ->
        unavailable()
    end
  end

  defp report_summary(report) do
    %{
      report_digest: report.report_digest,
      signer_key_id: report.signer_key_id,
      results: report.results,
      paired_outcomes: report.paired_outcomes,
      received_at: report.inserted_at
    }
  end

  defp create_order_from_input(input, actor) do
    case Outage.read(fn -> Factory.request_order(input, actor: actor) end) do
      {:ok, {:ok, order}} ->
        {:ok, AccountOrdersController.serialize_order(order)}

      {:ok, {:error, error}} ->
        refused(
          "order_invalid",
          Factory.format_error(error, "Order fields or materials failed validation."),
          "Check lane (skills|evals|environments|models|forecasting|model_climb), title, success, runbook, and material_archive_base64 (pack the local folder into real base64 .tar.gz bytes first, or omit material_archive_base64 on orders_create)."
        )

      :database_down ->
        unavailable()
    end
  end

  @key_package_text_suffixes [
    "ADOPTION.md",
    "SKILL.md.patch",
    "selected/SKILL.md",
    "original/SKILL.md",
    "report.md",
    "env/initial/env_manifest.json",
    "env/final/env_manifest.json",
    "env/initial/skillevaluator_report.json",
    "env/final/skillevaluator_report.json",
    "rerun/README.md",
    "rerun/check.sh",
    "rerun/requalify.py",
    "serve/openshell_policy.yaml",
    "serve/nemoclaw_run.sh"
  ]

  @doc "Builds the canonical JSON metadata payload for a delivered Techtree project package."
  @spec build_package_metadata(map(), term(), boolean()) :: map()
  def build_package_metadata(project, actor, include_base64? \\ false) do
    bytes = project.package
    size = byte_size(bytes)
    origin = RegentsWeb.Endpoint.url()
    api_url = origin <> "/api/v1/techtree/account/projects/#{project.id}/package"
    browser_url = origin <> "/techtree/account/projects/#{project.id}/package"
    project_url = origin <> "/techtree/account/projects/#{project.id}"
    meta = Outage.read(fn -> Projects.get_my_project!(project.id, actor: actor) end)

    whole =
      case meta do
        {:ok, %{} = full} -> AgentAccountController.whole(full)
        _ -> %{}
      end

    {file_paths, adoption_md, skill_patch, text_files} = inspect_package_archive(bytes)

    base = %{
      id: project.id,
      filename: ProjectPackageController.file_name(project),
      content_type: "application/gzip",
      size_bytes: size,
      sha256: project.package_sha256,
      download_url: browser_url,
      browser_download_url: browser_url,
      signed_api_download_url: api_url,
      project_url: project_url,
      verdict: Map.get(whole, :verdict),
      deployment_recommendation: Map.get(whole, :deployment_recommendation),
      adoption: Map.get(whole, :adoption),
      adoption_md: adoption_md || Map.get(whole, :adoption_md),
      skill_patch: skill_patch || Map.get(whole, :skill_patch),
      env_evolution: Map.get(whole, :env_evolution),
      text_files: text_files,
      file_paths: file_paths
    }

    cond do
      not include_base64? ->
        base

      size <= @max_mcp_package_bytes ->
        Map.put(base, :package_base64, Base.encode64(bytes))

      true ->
        Map.merge(base, %{
          inline_omitted: true,
          hint:
            "Archive exceeds inline JSON size (#{size} bytes). Download raw gzip via signed HTTP GET #{api_url} or `regents techtree account project-package #{project.id}`, or share #{browser_url} with your person."
        })
    end
  end

  defp inspect_package_archive(bytes) when is_binary(bytes) do
    case :erl_tar.extract({:binary, bytes}, [:compressed, :memory]) do
      {:ok, entries} ->
        files =
          Enum.map(entries, fn {name, bin} -> {List.to_string(name), IO.iodata_to_binary(bin)} end)

        paths = Enum.map(files, &elem(&1, 0)) |> Enum.sort()
        adoption_md = find_suffix_text(files, "ADOPTION.md")
        skill_patch = find_suffix_text(files, "SKILL.md.patch")
        text_files = extract_key_text_files(files)
        {paths, adoption_md, skill_patch, text_files}

      _ ->
        {[], nil, nil, %{}}
    end
  end

  defp find_suffix_text(files, suffix) do
    Enum.find_value(files, fn {path, content} ->
      if (path == suffix or String.ends_with?(path, "/" <> suffix)) and String.valid?(content),
        do: content
    end)
  end

  defp extract_key_text_files(files) do
    for {path, content} <- files,
        byte_size(content) <= 16_384,
        String.valid?(content),
        suffix <- @key_package_text_suffixes,
        path == suffix or String.ends_with?(path, "/" <> suffix),
        into: %{} do
      {suffix, content}
    end
  end

  defp unavailable do
    refused("unavailable", "Techtree account data is unavailable.", "Try again in a moment.")
  end

  defp refused(code, message, hint) do
    body = %{error: %{code: to_string(code), message: message, hint: hint}}
    {:error, Refused.exception(body: body)}
  end
end
