# SPDX-FileCopyrightText: 2020 ash_graphql contributors <https://github.com/ash-project/ash_graphql/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshGraphql.Subscription.Runner do
  @moduledoc """
  Custom implementation if the run_docset function for the PubSub module used for Subscriptions

  Mostly a copy of https://github.com/absinthe-graphql/absinthe/blob/3d0823bd71c2ebb94357a5588c723e053de8c66a/lib/absinthe/subscription/local.ex#L40
  but this lets us decide if we want to send the data to the client or not in certain error cases
  """

  require Logger

  alias Absinthe.Pipeline.BatchResolver
  alias AshGraphql.Subscription.Batcher.Notification

  def run_docset(pubsub, docs_and_topics, %Notification{} = notification) do
    for {topic, key_strategy, doc} <- docs_and_topics do
      AshGraphql.Subscription.Batcher.publish(topic, notification, pubsub, key_strategy, doc)
    end
  end

  # Anything not published by `AshGraphql.Subscription.Notifier` belongs to a
  # hand-written Absinthe subscription, which expects Absinthe's default behaviour.
  # A doc here is only a source string plus pipeline phases, so whether its field
  # is DSL-defined is unknowable until resolution: a payload aimed at a DSL field
  # by mistake is caught by the resolver's guard clause and lands in this rescue.
  def run_docset(pubsub, docs_and_topics, mutation_result) do
    for {topic, key_strategy, doc} <- docs_and_topics do
      try do
        pipeline = Absinthe.Subscription.Local.pipeline(doc, mutation_result)

        {:ok, %{result: data}, _} = Absinthe.Pipeline.run(doc.source, pipeline)

        Logger.debug("""
        Absinthe Subscription Publication
        Field Topic: #{inspect(key_strategy)}
        Subscription id: #{inspect(topic)}
        Data: #{inspect(data)}
        """)

        :ok = pubsub.publish_subscription(topic, data)
      rescue
        e ->
          BatchResolver.pipeline_error(e, __STACKTRACE__)
      end
    end
  end
end
