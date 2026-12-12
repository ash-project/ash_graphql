# SPDX-FileCopyrightText: 2020 ash_graphql contributors <https://github.com/ash-project/ash_graphql/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshGraphql.Subscription.ManualPublishError do
  @moduledoc """
  Raised when `Absinthe.Subscription.publish/3` targets a subscription defined
  with the AshGraphql DSL.

  DSL-defined subscriptions are resolved from the notifications AshGraphql's
  notifier publishes, so they cannot resolve arbitrary payloads.
  `AshGraphql.Subscription.Runner` catches this error and drops the event,
  logging the message instead of delivering anything to the subscriber.
  """
  defexception [:message]
end
