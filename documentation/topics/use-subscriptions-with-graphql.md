<!--
SPDX-FileCopyrightText: 2020 Zach Daniel

SPDX-License-Identifier: MIT
-->

# Using Subscriptions

You can do this with Absinthe directly, and use
`AshGraphql.Subscription.query_for_subscription/3`. Here is an example of how
you could do this for a subscription for a single record. This example could be
extended to support lists of records as well.

```elixir
# in your absinthe schema file
subscription do
  field :field, :type_name do
    config(fn
      _args, %{context: %{current_user: %{id: user_id}}} ->
        {:ok, topic: user_id, context_id: "user/#{user_id}"}

      _args, _context ->
        {:error, :unauthorized}
    end)

    resolve(fn args, _, resolution ->
      # loads all the data you need
      AshGraphql.Subscription.query_for_subscription(
        YourResource,
        YourDomain,
        resolution
      )
      |> Ash.Query.filter(id == ^args.id)
      |> Ash.read(actor: resolution.context.current_user)
    end)
  end
end
```

## Subscription DSL (beta)

The subscription DSL is currently in beta and before using it you have to enable
them in your config.

> ### Subscription response order {: .warning}
>
> The order in which the subscription responses are sent to the client is not
> guaranteed to be the same as the order in which the mutations were executed.

```elixir
config :ash_graphql, :subscriptions, true
```

First you'll need to do some setup, follow the the
[setup guide](https://hexdocs.pm/absinthe/subscriptions.html#absinthe-phoenix-setup)
in the absinthe docs, but instead of using `Absinthe.Phoenix.Endpoint` use
`AshGraphql.Subscription.Endpoint`.

> ### Endpoints created by older installers {: .warning}
>
> Versions of `mix ash_graphql.install` before 1.13.3 added
> `use Absinthe.Phoenix.Endpoint` to the endpoint. With that endpoint, events
> that a subscription's filter or the actor's policies exclude are still sent to
> the client as `null` results with a `not_found` error. Replace it with
> `use AshGraphql.Subscription.Endpoint`, or run
> `mix igniter.upgrade ash_graphql` which makes the change for you.

The endpoint publishes events from the two kinds of subscriptions differently:

- Subscriptions defined with the DSL below are resolved through
  `AshGraphql.Subscription.Batcher`: results the subscriber is not allowed to
  see (`forbidden` or `not_found`) are dropped instead of sent, and when the
  batcher runs as part of your supervision tree, events may be held back for up
  to its batch interval (one second by default).
- Hand-written subscriptions, like the one at the top of this guide, keep
  Absinthe's stock behavior: every published event is resolved and sent
  immediately, including error results.

Because one path batches and the other does not, the relative order of events
across the two kinds of subscriptions is not guaranteed. Publishing to a
DSL-defined subscription yourself with `Absinthe.Subscription.publish/3` is not
supported: its resolver only understands the notifications AshGraphql publishes,
so the event is dropped and an error is logged.

When you define your socket, reference the schema with `Module.concat/1`:

```elixir
defmodule MyAppWeb.GraphqlSocket do
  use Phoenix.Socket

  use Absinthe.Phoenix.Socket,
    schema: Module.concat(["MyAppWeb.GraphqlSchema"])

  ...
end
```

A direct reference makes the socket, and through it the endpoint and much of
your web layer, stale whenever any resource changes. See the
[compile times guide](/documentation/topics/compile-times.md) for details.

By default subscriptions are resolved synchronously as part of the mutation.
This means that a resolver is run for every subscriber that is not deduplicated.
If you have a lot of subscribers you can add the
`AshGraphql.Subscription.Batcher` to your supervision tree, which batches up
notifications and runs subscription resolution out-of-band.

```elixir
  @impl true
  def start(_type, _args) do
    children = [
      ...,
      {Absinthe.Subscription, MyAppWeb.Endpoint},
      AshGraphql.Subscription.Batcher
    ]

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: MyAppWeb.Supervisor]
    Supervisor.start_link(children, opts)
  end
```

Afterwards, add an empty subscription block to your schema module.

```elixir
defmodule MyAppWeb.Schema do
  ...

  subscription do
  end
end
```

Now you can define subscriptions on your resource or domain

```elixir
defmodule MyApp.Resource do
  use Ash.Resource,
  data_layer: Ash.DataLayer.Ets,
  extensions: [AshGraphql.Resource]

  graphql do
    subscriptions do
      subscribe :resource_created do
        action_types :create
      end
    end
  end
end
```

For further Details checkout the DSL docs for
[resource](/documentation/dsls/DSL-AshGraphql.Resource.md#graphql-subscriptions)
and [domain](/documentation/dsls/DSL-AshGraphql.Domain.md#graphql-subscriptions)

### Deduplication

By default, Absinthe will deduplicate subscriptions based on the `context_id`.
We use the some of the context like actor and tenant to create a `context_id`
for you.

If you want to customize the deduplication you can do so by adding a actor
function to your subscription. This function will be called with the actor that
subscribes and you can return a more generic actor, this way you can have one
actor for multiple users, which will lead to less resolver executions.

```elixir
defmodule MyApp.Resource do
  use Ash.Resource,
  data_layer: Ash.DataLayer.Ets,
  extensions: [AshGraphql.Resource]

  graphql do
    subscriptions do
      subscribe :resource_created do
        action_types :create
        actor fn actor ->
          if check_actor(actor) do
            %{id: "your generic actor", ...}
          else
            actor
          end
        end
      end
    end
  end
end
```
