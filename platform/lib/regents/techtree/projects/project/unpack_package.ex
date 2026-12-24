defmodule Regents.Techtree.Projects.Project.UnpackPackage do
  @moduledoc """
  Verifies a delivered `uplift-package/1` or `uplift-package/2` archive inside
  the `:deliver` action and populates every stored Project attribute solely
  from the verified bytes.

  Accepts either raw `package_bytes` (verifying via `Package.read/2`) or a
  `%Package.Verified{}` proof already produced by `Package.read/2` outside the
  database transaction so large LoRA archives are never decompressed or hashed
  twice.
  """

  use Ash.Resource.Change

  alias Regents.Techtree.Projects.{Manifest, Package}
  alias Regents.Techtree.Projects.Package.Verified

  @impl true
  def change(changeset, _opts, _context) do
    expected_sha = Ash.Changeset.get_argument(changeset, :expected_sha256)
    expected_line = Ash.Changeset.get_argument(changeset, :expected_line)
    verified_arg = Ash.Changeset.get_argument(changeset, :verified_package)
    bytes_arg = Ash.Changeset.get_argument(changeset, :package_bytes)

    case resolve_verified(verified_arg, bytes_arg, expected_sha, expected_line) do
      {:ok, %Verified{} = unpacked} ->
        stored_manifest =
          unpacked.manifest
          |> maybe_put("rerun_test", unpacked.rerun_test)
          |> maybe_put("adoption_md", unpacked.adoption_md)
          |> maybe_put("skill_patch", unpacked.skill_patch)
          |> maybe_put("original_skill_md", unpacked.original_skill_md)
          |> maybe_put("selected_skill_md", unpacked.selected_skill_md)
          |> maybe_put("env_evolution", unpacked.env_evolution)
          |> maybe_put("specialization_verification", unpacked.specialization_verification)
          |> maybe_put("adoption_gate_v1", unpacked.adoption_gate)

        changeset
        |> Ash.Changeset.force_change_attribute(:title, unpacked.manifest["title"])
        |> Ash.Changeset.force_change_attribute(:line, unpacked.line)
        |> Ash.Changeset.force_change_attribute(:verdict, Manifest.verdict(unpacked.manifest))
        |> Ash.Changeset.force_change_attribute(:manifest, stored_manifest)
        |> Ash.Changeset.force_change_attribute(:report_md, unpacked.report)
        |> Ash.Changeset.force_change_attribute(:package, unpacked.bytes)
        |> Ash.Changeset.force_change_attribute(:package_sha256, unpacked.sha256)
        |> Ash.Changeset.force_change_attribute(:package_size, unpacked.size)

      {:error, message} ->
        Ash.Changeset.add_error(changeset, field: :package_bytes, message: message)
    end
  end

  defp resolve_verified(%Verified{} = verified, _bytes, expected_sha, expected_line) do
    cond do
      is_binary(expected_sha) and verified.sha256 != expected_sha ->
        {:error, "The package bytes do not match the declared sha256."}

      not is_nil(expected_line) and verified.line != expected_line ->
        {:error,
         "Delivered package line (#{verified.line}) does not match the ordered lane (#{expected_line})."}

      true ->
        {:ok, verified}
    end
  end

  defp resolve_verified(nil, bytes, expected_sha, expected_line) when is_binary(bytes) do
    Package.read(bytes, expected_sha256: expected_sha, expected_line: expected_line)
  end

  defp resolve_verified(_verified, _bytes, _expected_sha, _expected_line),
    do: {:error, "The package must be binary."}

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)
end
