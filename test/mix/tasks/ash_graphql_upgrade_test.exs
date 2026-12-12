# SPDX-FileCopyrightText: 2020 ash_graphql contributors <https://github.com/ash-project/ash_graphql/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule Mix.Tasks.AshGraphqlUpgradeTest do
  use ExUnit.Case

  import Igniter.Test

  test "1.13.3 swaps Absinthe.Phoenix.Endpoint for AshGraphql.Subscription.Endpoint" do
    phx_test_project()
    |> Igniter.Project.Module.find_and_update_module!(TestWeb.Endpoint, fn zipper ->
      with {:ok, zipper} <- Igniter.Code.Module.move_to_use(zipper, Phoenix.Endpoint) do
        {:ok, Igniter.Code.Common.add_code(zipper, "use Absinthe.Phoenix.Endpoint")}
      end
    end)
    |> apply_igniter!()
    |> Igniter.compose_task("ash_graphql.upgrade", ["1.13.2", "1.13.3"])
    |> assert_has_patch("lib/test_web/endpoint.ex", ~S'''
    - |  use Absinthe.Phoenix.Endpoint
    + |  use AshGraphql.Subscription.Endpoint
    ''')
  end

  test "upgrading from a version at or past the change leaves the endpoint alone" do
    phx_test_project()
    |> Igniter.Project.Module.find_and_update_module!(TestWeb.Endpoint, fn zipper ->
      with {:ok, zipper} <- Igniter.Code.Module.move_to_use(zipper, Phoenix.Endpoint) do
        {:ok, Igniter.Code.Common.add_code(zipper, "use Absinthe.Phoenix.Endpoint")}
      end
    end)
    |> apply_igniter!()
    |> Igniter.compose_task("ash_graphql.upgrade", ["1.13.3", "1.13.4"])
    |> assert_unchanged("lib/test_web/endpoint.ex")
  end
end
