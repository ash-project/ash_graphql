# SPDX-FileCopyrightText: 2020 ash_graphql contributors <https://github.com/ash-project/ash_graphql/graphs/contributors>
#
# SPDX-License-Identifier: MIT

if Code.ensure_loaded?(Igniter) do
  defmodule Mix.Tasks.AshGraphql.Upgrade do
    @moduledoc false

    use Igniter.Mix.Task

    @impl Igniter.Mix.Task
    def info(_argv, _composing_task) do
      %Igniter.Mix.Task.Info{
        group: :ash_graphql,
        positional: [:from, :to]
      }
    end

    @impl Igniter.Mix.Task
    def igniter(igniter) do
      positional = igniter.args.positional
      options = igniter.args.options

      upgrades =
        %{
          "1.13.3" => [&use_ash_graphql_subscription_endpoint/2]
        }

      Igniter.Upgrades.run(igniter, positional.from, positional.to, upgrades,
        custom_opts: options
      )
    end

    defp use_ash_graphql_subscription_endpoint(igniter, _opts) do
      {igniter, endpoints} =
        Igniter.Project.Module.find_all_matching_modules(igniter, fn _name, zipper ->
          match?({:ok, _}, Igniter.Code.Module.move_to_use(zipper, Absinthe.Phoenix.Endpoint))
        end)

      Enum.reduce(endpoints, igniter, fn endpoint, igniter ->
        Igniter.Project.Module.find_and_update_module!(igniter, endpoint, fn zipper ->
          with {:ok, zipper} <-
                 Igniter.Code.Module.move_to_use(zipper, Absinthe.Phoenix.Endpoint) do
            {:ok,
             Igniter.Code.Common.replace_code(zipper, "use AshGraphql.Subscription.Endpoint")}
          end
        end)
      end)
    end
  end
else
  defmodule Mix.Tasks.AshGraphql.Upgrade do
    @moduledoc false

    use Mix.Task

    def run(_argv) do
      Mix.shell().error("""
      The task 'ash_graphql.upgrade' requires igniter. Please install igniter and try again.

      For more information, see: https://hexdocs.pm/igniter/readme.html#installation
      """)

      exit({:shutdown, 1})
    end
  end
end
