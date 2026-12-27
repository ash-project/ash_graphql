# SPDX-FileCopyrightText: 2020 ash_graphql contributors <https://github.com/ash-project/ash_graphql/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshGraphql.Test.ForbiddenFieldModeOrg do
  @moduledoc false

  use Ash.Resource,
    domain: AshGraphql.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshGraphql.Resource]

  graphql do
    type(:forbidden_field_mode_org)
  end

  actions do
    default_accept(:*)

    defaults([:create, :read])
  end

  attributes do
    uuid_primary_key(:id)
    attribute(:name, :string, public?: true, allow_nil?: false)
  end

  policies do
    policy action_type(:create) do
      authorize_if(always())
    end

    policy action_type(:read) do
      authorize_if(actor_attribute_equals(:can_read_org, true))
    end
  end
end

defmodule AshGraphql.Test.ForbiddenFieldMode do
  @moduledoc false

  use Ash.Resource,
    domain: AshGraphql.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshGraphql.Resource]

  graphql do
    type(:forbidden_field_mode)
    forbidden_field_mode(:materialized)

    queries do
      get(:get_forbidden_field_mode, :read)
    end
  end

  actions do
    default_accept(:*)

    defaults([:create, :read])
  end

  attributes do
    uuid_primary_key(:id)

    attribute :visible, :string do
      public?(true)
      allow_nil?(false)
      default("visible")
    end

    attribute :secret, :string do
      public?(true)
      allow_nil?(false)
      default("secret")
    end

    attribute(:maybe_secret, :string, public?: true)
  end

  relationships do
    belongs_to :org, AshGraphql.Test.ForbiddenFieldModeOrg do
      public?(true)
      allow_nil?(false)
      allow_forbidden_field?(true)
      authorize_read_with(:error)
    end
  end

  policies do
    policy always() do
      authorize_if(always())
    end
  end

  field_policies do
    field_policy :secret do
      forbid_if(always())
    end

    field_policy :maybe_secret do
      authorize_if(actor_attribute_equals(:can_read_secret, true))
    end

    field_policy :* do
      authorize_if(always())
    end
  end
end

defmodule AshGraphql.Test.ForbiddenFieldNullableMode do
  @moduledoc false

  use Ash.Resource,
    domain: AshGraphql.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshGraphql.Resource]

  graphql do
    type(:forbidden_field_nullable_mode)
    forbidden_field_mode(:nullable)

    queries do
      get(:get_forbidden_field_nullable_mode, :read)
      action(:first_forbidden_field_nullable_mode, :first)
      action(:all_forbidden_field_nullable_mode, :all)
    end
  end

  actions do
    default_accept(:*)

    defaults([:create, :read])

    action :first, :struct do
      constraints(instance_of: __MODULE__)
      run(fn _input, _context -> Ash.read_first(__MODULE__, authorize?: false) end)
    end

    action :all, {:array, :struct} do
      constraints(items: [instance_of: __MODULE__])
      run(fn _input, _context -> Ash.read(__MODULE__, authorize?: false) end)
    end
  end

  attributes do
    uuid_primary_key(:id)

    attribute :visible, :string do
      public?(true)
      allow_nil?(false)
      default("visible")
    end

    attribute :secret, :string do
      public?(true)
      allow_nil?(false)
      default("secret")
    end

    attribute :context_secret, :string do
      public?(true)
      default("context secret")
    end
  end

  policies do
    policy always() do
      authorize_if(always())
    end
  end

  field_policies do
    field_policy :secret do
      forbid_if(always())
    end

    field_policy :context_secret do
      authorize_if(context_equals([:shared, :role], :admin))
    end

    field_policy :* do
      authorize_if(always())
    end
  end
end
