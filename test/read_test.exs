# SPDX-FileCopyrightText: 2020 ash_graphql contributors <https://github.com/ash-project/ash_graphql/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshGraphql.ReadTest do
  use ExUnit.Case, async: false

  setup do
    on_exit(fn ->
      AshGraphql.TestHelpers.stop_ets()
    end)
  end

  test "float fields works correctly" do
    AshGraphql.Test.Post
    |> Ash.Changeset.for_create(:create, text: "foo", published: true, score: 9.8)
    |> Ash.create!()

    AshGraphql.Test.Post
    |> Ash.Changeset.for_create(:create, text: "bar", published: true, score: 9.85)
    |> Ash.create!()

    resp =
      """
      query PostScore($score: Float) {
        postScore(score: $score) {
          text
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema,
        variables: %{
          "score" => 9.8
        }
      )

    assert {:ok, result} = resp

    refute Map.has_key?(result, :errors)
    assert %{data: %{"postScore" => [%{"text" => "foo"}]}} = result
  end

  test "union fields works correctly" do
    AshGraphql.Test.Post
    |> Ash.Changeset.for_create(:create, text: "foo", published: true, simple_union: 10)
    |> Ash.create!()

    AshGraphql.Test.Post
    |> Ash.Changeset.for_create(:create, text: "bar", published: true, simple_union: "foo")
    |> Ash.create!()

    resp =
      """
      query postLibrary {
        postLibrary {
          text
          simpleUnion {
            ... on SimpleUnionString {
              value
            }
            ... on SimpleUnionInt {
              value
            }
          }
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema)

    assert {:ok,
            %{
              data: %{
                "postLibrary" => [
                  %{"simpleUnion" => %{"value" => value1}},
                  %{"simpleUnion" => %{"value" => value2}}
                ]
              }
            }} = resp

    assert Enum.sort([10, "foo"]) == Enum.sort([value1, value2])
  end

  test "metadata fields are rendered" do
    AshGraphql.Test.User
    |> Ash.Changeset.for_create(:create,
      name: "My Name"
    )
    |> Ash.create!()

    resp =
      """
      query CurrentUserWithMetadata {
        currentUserWithMetadata {
          bar
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema)

    assert {:ok, result} = resp

    refute Map.has_key?(result, :errors)
    assert %{data: %{"currentUserWithMetadata" => %{"bar" => "bar"}}} = result
  end

  test "forbidden fields show errors for just the forbidden field" do
    user =
      AshGraphql.Test.User
      |> Ash.Changeset.for_create(:create,
        name: "My Name"
      )
      |> Ash.create!()

    resp =
      """
      query CurrentUserWithMetadata {
        currentUserWithMetadata {
          bar
          secret
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema, context: %{actor: user})

    assert {:ok, result} = resp

    assert %{
             data: %{"currentUserWithMetadata" => %{"bar" => "bar"}},
             errors: [%{code: "forbidden_field"}]
           } = result
  end

  test "forbidden fields are not exposed in filters" do
    user =
      AshGraphql.Test.User
      |> Ash.Changeset.for_create(:create,
        name: "My Name",
        secret: "a secret"
      )
      |> Ash.create!()

    resp =
      """
      query CurrentUserWithMetadata {
        currentUserWithMetadata(filter: {secret: {eq: "a secret"}}) {
          bar
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema, context: %{actor: user})

    assert {:ok, result} = resp

    assert %{data: %{"currentUserWithMetadata" => nil}} = result
  end

  test "materialized field policy fields are exposed as value-or-forbidden unions" do
    org =
      AshGraphql.Test.ForbiddenFieldModeOrg
      |> Ash.Changeset.for_create(:create, name: "Org")
      |> Ash.create!()

    record =
      AshGraphql.Test.ForbiddenFieldMode
      |> Ash.Changeset.for_create(:create, org_id: org.id, maybe_secret: "maybe")
      |> Ash.create!()

    doc = """
    query GetForbiddenFieldMode($id: ID!) {
      getForbiddenFieldMode(id: $id) {
        visible
        secret {
          __typename
          ... on ForbiddenField {
            field
            message
          }
          ... on ForbiddenFieldModeSecretFieldPolicyValue {
            value
          }
        }
        maybeSecret {
          __typename
          ... on ForbiddenField {
            message
          }
          ... on ForbiddenFieldModeMaybeSecretFieldPolicyValue {
            value
          }
        }
      }
    }
    """

    assert {:ok, result} =
             Absinthe.run(doc, AshGraphql.Test.Schema,
               context: %{actor: %{can_read_secret: true}},
               variables: %{"id" => record.id}
             )

    refute Map.has_key?(result, :errors)
    data = result.data

    assert %{
             "getForbiddenFieldMode" => %{
               "visible" => "visible",
               "secret" => %{
                 "__typename" => "ForbiddenField",
                 "field" => "secret",
                 "message" => "forbidden field"
               },
               "maybeSecret" => %{
                 "__typename" => "ForbiddenFieldModeMaybeSecretFieldPolicyValue",
                 "value" => "maybe"
               }
             }
           } = data
  end

  test "materialized singular relationships are exposed as related-or-forbidden unions" do
    org =
      AshGraphql.Test.ForbiddenFieldModeOrg
      |> Ash.Changeset.for_create(:create, name: "Org")
      |> Ash.create!()

    record =
      AshGraphql.Test.ForbiddenFieldMode
      |> Ash.Changeset.for_create(:create, org_id: org.id)
      |> Ash.create!()

    doc = """
    query GetForbiddenFieldMode($id: ID!) {
      getForbiddenFieldMode(id: $id) {
        org {
          __typename
          ... on ForbiddenFieldModeOrg {
            id
            name
          }
          ... on ForbiddenField {
            field
            message
          }
        }
      }
    }
    """

    assert {:ok, forbidden_result} =
             Absinthe.run(doc, AshGraphql.Test.Schema,
               context: %{actor: %{}},
               variables: %{"id" => record.id}
             )

    refute Map.has_key?(forbidden_result, :errors)

    assert %{
             data: %{
               "getForbiddenFieldMode" => %{
                 "org" => %{
                   "__typename" => "ForbiddenField",
                   "field" => "org",
                   "message" => "forbidden field"
                 }
               }
             }
           } = forbidden_result

    assert {:ok, authorized_result} =
             Absinthe.run(doc, AshGraphql.Test.Schema,
               context: %{actor: %{can_read_org: true}},
               variables: %{"id" => record.id}
             )

    refute Map.has_key?(authorized_result, :errors)

    assert %{
             data: %{
               "getForbiddenFieldMode" => %{
                 "org" => %{
                   "__typename" => "ForbiddenFieldModeOrg",
                   "id" => _,
                   "name" => "Org"
                 }
               }
             }
           } = authorized_result
  end

  test "forbidden field materialization does not expose Ash internal field type" do
    doc = """
    query {
      __type(name: "ForbiddenField") {
        fields {
          name
        }
      }
    }
    """

    assert {:ok, %{data: data}} = Absinthe.run(doc, AshGraphql.Test.Schema)

    field_names = Enum.map(data["__type"]["fields"], & &1["name"])

    assert "field" in field_names
    assert "message" in field_names
    refute "type" in field_names
  end

  test "materialized field policy unions keep always-authorized field policies out of the type" do
    doc = """
    query {
      __type(name: "ForbiddenFieldMode") {
        fields {
          name
          type {
            kind
            name
            ofType {
              kind
              name
            }
          }
        }
      }
    }
    """

    assert {:ok, %{data: data}} = Absinthe.run(doc, AshGraphql.Test.Schema)

    fields = Map.new(data["__type"]["fields"], &{&1["name"], &1["type"]})

    assert fields["visible"] == %{
             "kind" => "NON_NULL",
             "name" => nil,
             "ofType" => %{"kind" => "SCALAR", "name" => "String"}
           }

    assert fields["secret"] == %{
             "kind" => "NON_NULL",
             "name" => nil,
             "ofType" => %{"kind" => "UNION", "name" => "ForbiddenFieldModeSecretFieldPolicy"}
           }

    assert fields["org"] == %{
             "kind" => "NON_NULL",
             "name" => nil,
             "ofType" => %{"kind" => "UNION", "name" => "ForbiddenFieldModeOrgRelationship"}
           }
  end

  test "nullable forbidden field mode only overrides fields with non-trivial field policies" do
    doc = """
    query {
      __type(name: "ForbiddenFieldNullableMode") {
        fields {
          name
          type {
            kind
            name
            ofType {
              kind
              name
            }
          }
        }
      }
    }
    """

    assert {:ok, %{data: data}} = Absinthe.run(doc, AshGraphql.Test.Schema)

    fields = Map.new(data["__type"]["fields"], &{&1["name"], &1["type"]})

    assert fields["visible"] == %{
             "kind" => "NON_NULL",
             "name" => nil,
             "ofType" => %{"kind" => "SCALAR", "name" => "String"}
           }

    assert fields["secret"] == %{
             "kind" => "SCALAR",
             "name" => "String",
             "ofType" => nil
           }
  end

  test "loading relationships with fragment works" do
    user =
      AshGraphql.Test.User
      |> Ash.Changeset.for_create(:create, %{name: "My Name"})
      |> Ash.create!()

    post =
      AshGraphql.Test.Post
      |> Ash.Changeset.for_create(
        :create,
        %{
          author_id: user.id,
          text: "a",
          published: true
        }
      )
      |> Ash.create!()

    post
    |> Ash.Changeset.for_update(
      :update_with_comments,
      %{
        comments: [%{text: "comment", author_id: user.id}]
      }
    )
    |> Ash.update!()

    resp =
      """
      query postLibrary {
        postLibrary(sort: {field: TEXT}) {
          id
          comments {
            ...User
          }
        }
      }

      fragment User on Comment {
        id
        author {
          name
        }
      }

      """
      |> Absinthe.run(AshGraphql.Test.Schema)

    assert {:ok, result} = resp

    refute Map.has_key?(result, :errors)

    assert %{
             data: %{
               "postLibrary" => [
                 %{
                   "comments" => [
                     %{
                       "author" => %{"name" => "My Name"}
                     }
                   ]
                 }
               ]
             }
           } = result
  end

  test "a read with arguments works" do
    AshGraphql.Test.Post
    |> Ash.Changeset.for_create(:create, text: "foo", published: true)
    |> Ash.create!()

    AshGraphql.Test.Post
    |> Ash.Changeset.for_create(:create, text: "bar", published: false)
    |> Ash.create!()

    resp =
      """
      query PostLibrary($published: Boolean) {
        postLibrary(published: $published) {
          text
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema,
        variables: %{
          "published" => true
        }
      )

    assert {:ok, result} = resp

    refute Map.has_key?(result, :errors)
    assert %{data: %{"postLibrary" => [%{"text" => "foo"}]}} = result
  end

  test "a read with custom set types works" do
    AshGraphql.Test.Post
    |> Ash.Changeset.for_create(:create,
      text: "foo",
      integer_as_string_in_domain: 1,
      published: true
    )
    |> Ash.create!()

    resp =
      """
      query PostLibrary {
        postLibrary {
          text
          integerAsStringInDomain
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema)

    assert {:ok, result} = resp

    refute Map.has_key?(result, :errors)
    assert %{data: %{"postLibrary" => [%{"integerAsStringInDomain" => "1"}]}} = result
  end

  test "reading relationships works, without selecting the id field" do
    post =
      AshGraphql.Test.Post
      |> Ash.Changeset.for_create(:create, text: "foo", published: true)
      |> Ash.create!()

    AshGraphql.Test.Comment
    |> Ash.Changeset.for_create(:create, %{text: "stuff"})
    |> Ash.Changeset.force_change_attribute(:post_id, post.id)
    |> Ash.create!()

    resp =
      """
      query PostLibrary($published: Boolean) {
        postLibrary(published: $published) {
          text
          comments{
            text
          }
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema,
        variables: %{
          "published" => true
        }
      )

    assert {:ok, result} = resp

    refute Map.has_key?(result, :errors)

    assert %{data: %{"postLibrary" => [%{"text" => "foo", "comments" => [%{"text" => "stuff"}]}]}} =
             result
  end

  test "reading relationships works with fragments, without selecting the id field" do
    post =
      AshGraphql.Test.Post
      |> Ash.Changeset.for_create(:create, text: "foo", published: true)
      |> Ash.create!()

    AshGraphql.Test.Comment
    |> Ash.Changeset.for_create(:create, %{text: "stuff"})
    |> Ash.Changeset.force_change_attribute(:post_id, post.id)
    |> Ash.create!()

    resp =
      """
      query PostLibrary($published: Boolean) {
        postLibrary(published: $published) {
          text
          id
          ...PostFragment
        }
      }

      fragment PostFragment on Post {
        comments{
          id
          text
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema,
        variables: %{
          "published" => true
        }
      )

    assert {:ok, result} = resp

    refute Map.has_key?(result, :errors)

    assert %{data: %{"postLibrary" => [%{"text" => "foo", "comments" => [%{"text" => "stuff"}]}]}} =
             result
  end

  test "the same relationship can be fetched with different parameters" do
    post =
      AshGraphql.Test.Post
      |> Ash.Changeset.for_create(:create, text: "foo", published: true)
      |> Ash.create!()

    for _ <- 0..1 do
      AshGraphql.Test.Comment
      |> Ash.Changeset.for_create(:create, %{text: "stuff"})
      |> Ash.Changeset.force_change_attribute(:post_id, post.id)
      |> Ash.create!()
    end

    resp =
      """
      query PostLibrary($published: Boolean) {
        postLibrary(published: $published) {
          text
          foo: comments(limit: 1){
            text
          }
          bar: comments(limit: 2){
            text
          }
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema,
        variables: %{
          "published" => true
        }
      )

    assert {:ok, result} = resp

    refute Map.has_key?(result, :errors)

    assert %{
             data: %{
               "postLibrary" => [
                 %{
                   "text" => "foo",
                   "foo" => [%{"text" => "stuff"}],
                   "bar" => [%{"text" => "stuff"}, %{"text" => "stuff"}]
                 }
               ]
             }
           } = result
  end

  test "complexity is calculated for relationships" do
    query = """
    query PostLibrary {
      paginatedPosts(limit: 2) {
        results{
          text
          comments(limit: 2){
            text
            post {
              comments(limit: 2) {
                text
                post {
                  text
                }
              }
            }
          }
        }
      }
    }
    """

    query
    |> Absinthe.run(AshGraphql.Test.Schema,
      analyze_complexity: true,
      max_complexity: 36
    )

    resp =
      query
      |> Absinthe.run(AshGraphql.Test.Schema,
        analyze_complexity: true,
        max_complexity: 35
      )

    assert {:ok, %{errors: errors}} = resp

    assert errors |> Enum.map(& &1.message) |> Enum.sort() == [
             "Field paginatedPosts is too complex: complexity is 36 and maximum is 35",
             "Operation PostLibrary is too complex: complexity is 36 and maximum is 35"
           ]
  end

  test "complexity analysis does not crash on an explicit null limit" do
    query = """
    query {
      paginatedPosts(limit: null) {
        results {
          text
        }
      }
    }
    """

    # Before the fix this raised an ArithmeticError (nil * child_complexity) during
    # complexity analysis, escaping Absinthe.run as a 500.
    assert {:ok, _} =
             Absinthe.run(query, AshGraphql.Test.Schema,
               analyze_complexity: true,
               max_complexity: 1000
             )
  end

  test "complexity limit applies to first-based (keyset/relay) pagination" do
    query = """
    query {
      keysetPaginatedPosts(first: 500) {
        results {
          text
        }
      }
    }
    """

    # Before the fix, `first` was not multiplied into the score (it fell through to
    # child_complexity + 1), so this bypassed the complexity limit entirely.
    resp =
      Absinthe.run(query, AshGraphql.Test.Schema,
        analyze_complexity: true,
        max_complexity: 100
      )

    assert {:ok, %{errors: errors}} = resp
    assert Enum.any?(errors, &(&1.message =~ "is too complex"))
  end

  test "custom complexity calculation" do
    query = """
    query PostLibrary {
      paginatedPosts(limit: 2) {
        results{
          text
          sponsoredComments(limit: 5) {
            text
          }
        }
      }
    }
    """

    resp =
      query
      |> Absinthe.run(AshGraphql.Test.Schema,
        analyze_complexity: true,
        max_complexity: 300
      )

    assert {:ok, %{errors: errors}} = resp

    assert errors |> Enum.map(& &1.message) |> Enum.sort() == [
             "Field paginatedPosts is too complex: complexity is 1014 and maximum is 300",
             "Field results is too complex: complexity is 507 and maximum is 300",
             "Field sponsoredComments is too complex: complexity is 505 and maximum is 300",
             "Operation PostLibrary is too complex: complexity is 1014 and maximum is 300"
           ]
  end

  test "complexity calculation for aliased top-level queries" do
    query = """
    query SponsoredComments {
      c1: getSponsoredComment(id: "abc-123") {
        text
      }
      c2: getSponsoredComment(id: "def-456") {
        text
      }
      c3: getSponsoredComment(id: "fed-789") {
        text
      }
      c4: getSponsoredComment(id: "cba-012") {
        text
      }
    }
    """

    resp =
      query
      |> Absinthe.run(AshGraphql.Test.Schema,
        analyze_complexity: true,
        max_complexity: 300
      )

    assert {:ok, %{errors: errors}} = resp

    assert errors |> Enum.map(& &1.message) |> Enum.sort() == [
             "Operation SponsoredComments is too complex: complexity is 404 and maximum is 300"
           ]
  end

  test "a read with a loaded field works" do
    AshGraphql.Test.Post
    |> Ash.Changeset.for_create(:create, text: "bar", published: true)
    |> Ash.create!()

    resp =
      """
      query PostLibrary($published: Boolean) {
        postLibrary(published: $published) {
          text
          staticCalculation
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema,
        variables: %{
          "published" => true
        }
      )

    assert {:ok, result} = resp

    refute Map.has_key?(result, :errors)

    assert %{data: %{"postLibrary" => [%{"text" => "bar", "staticCalculation" => "static"}]}} =
             result
  end

  test "field?: false calculations are not exposed as response fields by default" do
    resp =
      """
      query {
        __type(name: "Post") {
          fields {
            name
          }
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema)

    assert {:ok, %{data: %{"__type" => %{"fields" => fields}}}} = resp
    refute Enum.any?(fields, &(&1["name"] == "nonFieldCalc"))
  end

  test "include_non_field_calculations exposes listed field?: false calculations" do
    resp =
      """
      query {
        __type(name: "Post") {
          fields {
            name
          }
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema)

    assert {:ok, %{data: %{"__type" => %{"fields" => fields}}}} = resp
    assert Enum.any?(fields, &(&1["name"] == "includedNonFieldCalc"))
  end

  test "included non-field calculations resolve from loaded calculations" do
    AshGraphql.Test.Post
    |> Ash.Changeset.for_create(:create, text: "bar", text1: "hello", published: true)
    |> Ash.create!()

    resp =
      """
      query PostLibrary($published: Boolean) {
        postLibrary(published: $published) {
          includedNonFieldCalc
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema,
        variables: %{
          "published" => true
        }
      )

    assert {:ok, result} = resp

    refute Map.has_key?(result, :errors)

    assert %{data: %{"postLibrary" => [%{"includedNonFieldCalc" => "included_non_field: hello"}]}} =
             result
  end

  test "the same calculation can be loaded twice with different arguments via aliases" do
    AshGraphql.Test.Post
    |> Ash.Changeset.for_create(:create, text: "bar", text1: "1", text2: "2", published: true)
    |> Ash.create!()

    resp =
      """
      query PostLibrary($published: Boolean) {
        postLibrary(published: $published) {
          foo: text1And2(separator: "foo")
          bar: text1And2(separator: "bar")
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema)

    assert {:ok, result} = resp

    refute Map.has_key?(result, :errors)

    assert %{data: %{"postLibrary" => [%{"foo" => "1foo2", "bar" => "1bar2"}]}} = result
  end

  test "the same calculation can be sorted on twice with different arguments via aliases" do
    AshGraphql.Test.Post
    |> Ash.Changeset.for_create(:create, text: "bar", text1: "1", text2: "2", published: true)
    |> Ash.create!()

    AshGraphql.Test.Post
    |> Ash.Changeset.for_create(:create, text: "bar", text1: "1", text2: "2", published: true)
    |> Ash.create!()

    resp =
      """
      query PostLibrary($published: Boolean) {
        postLibrary(published: $published, sort: [{field: TEXT1_AND2, order: DESC, text1And2Input: {separator: "a"}}, {field: TEXT1_AND2, order: DESC, text1And2Input: {separator: "b"}}]) {
          a: text1And2(separator: "a")
          b: text1And2(separator: "b")
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema)

    assert {:ok, result} = resp

    refute Map.has_key?(result, :errors)

    assert %{
             data: %{
               "postLibrary" => [%{"a" => "1a2", "b" => "1b2"}, %{"a" => "1a2", "b" => "1b2"}]
             }
           } = result
  end

  test "a read with a non-id primary key fills in the id field" do
    record =
      AshGraphql.Test.NonIdPrimaryKey
      |> Ash.Changeset.for_create(:create, %{})
      |> Ash.create!()

    resp =
      """
      query GetNonIdPrimaryKey($id: ID!) {
        getNonIdPrimaryKey(id: $id) {
          id
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema,
        variables: %{
          "id" => record.other
        }
      )

    assert {:ok, result} = resp

    refute Map.has_key?(result, :errors)
    id = record.other

    assert %{data: %{"getNonIdPrimaryKey" => %{"id" => ^id}}} = result
  end

  test "get requests against non-encoded primary key fields accept both fields and display both fields" do
    record =
      AshGraphql.Test.CompositePrimaryKeyNotEncoded
      |> Ash.Changeset.for_create(:create, %{})
      |> Ash.create!()

    resp =
      """
      query GetCompositePrimaryKeyNotEncoded($first: ID!, $second: ID!) {
        getCompositePrimaryKeyNotEncoded(first: $first, second: $second) {
          first
          second
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema,
        variables: %{
          "first" => record.first,
          "second" => record.second
        }
      )

    assert {:ok, result} = resp

    refute Map.has_key?(result, :errors)
    first = record.first
    second = record.second

    assert %{
             data: %{
               "getCompositePrimaryKeyNotEncoded" => %{"first" => ^first, "second" => ^second}
             }
           } = result
  end

  test "a read with a composite primary key fills in the id field" do
    record =
      AshGraphql.Test.CompositePrimaryKey
      |> Ash.Changeset.for_create(:create, %{})
      |> Ash.create!()

    resp =
      """
      query GetCompositePrimaryKey($id: ID!) {
        getCompositePrimaryKey(id: $id) {
          id
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema,
        variables: %{
          "id" => AshGraphql.Resource.encode_primary_key(record)
        }
      )

    assert {:ok, result} = resp

    refute Map.has_key?(result, :errors)
    id = AshGraphql.Resource.encode_primary_key(record)

    assert %{data: %{"getCompositePrimaryKey" => %{"id" => ^id}}} = result
  end

  test "aggregate of a calculation" do
    AshGraphql.Test.Post
    |> Ash.Changeset.for_create(:create,
      text: "foo",
      published: true,
      score: 9.8
    )
    |> Ash.create!()

    post =
      AshGraphql.Test.Post
      |> Ash.Changeset.for_create(:create, text: "foo", published: true)
      |> Ash.create!()

    AshGraphql.Test.Comment
    |> Ash.Changeset.for_create(:create, %{text: "stuff"})
    |> Ash.Changeset.force_change_attribute(:post_id, post.id)
    |> Ash.create!()

    resp =
      """
      query Post($id: ID!) {
        getPost(id: $id) {
          latestCommentAt
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema,
        variables: %{
          "id" => post.id
        }
      )

    assert {:ok, result} = resp
    assert result[:data]["getPost"]["latestCommentAt"]
  end

  test "custom queries can load fields" do
    AshGraphql.Test.Post
    |> Ash.Changeset.for_create(:create,
      text: "foo",
      published: true,
      score: 9.8
    )
    |> Ash.create!()

    post =
      AshGraphql.Test.Post
      |> Ash.Changeset.for_create(:create, text: "foo", published: true)
      |> Ash.create!()

    AshGraphql.Test.Comment
    |> Ash.Changeset.for_create(:create, %{text: "stuff"})
    |> Ash.Changeset.force_change_attribute(:post_id, post.id)
    |> Ash.create!()

    resp =
      """
      query Post($id: ID!) {
        customGetPost(id: $id) {
          latestCommentAt
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema,
        variables: %{
          "id" => post.id
        }
      )

    assert {:ok, result} = resp
    assert result[:data]["customGetPost"]["latestCommentAt"]
  end

  test "custom queries that use `load_fields` authorize fields as the actor" do
    post =
      AshGraphql.Test.Post
      |> Ash.Changeset.for_create(:create, text: "foo", text2: "hidden", published: true)
      |> Ash.create!()

    resp =
      """
      query Post($id: ID!) {
        customGetPost(id: $id) {
          text
          text2
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema,
        variables: %{"id" => post.id},
        context: %{actor: %{hide_text2?: true}}
      )

    assert {:ok, result} = resp
    assert %{"text" => "foo", "text2" => nil} = result[:data]["customGetPost"]
    assert [%{code: "forbidden_field", path: ["customGetPost", "text2"]}] = result[:errors]
  end

  test "custom queries can load fields with `load_fields_on_query`" do
    AshGraphql.Test.Post
    |> Ash.Changeset.for_create(:create,
      text: "foo",
      published: true,
      score: 9.8
    )
    |> Ash.create!()

    post =
      AshGraphql.Test.Post
      |> Ash.Changeset.for_create(:create, text: "foo", published: true)
      |> Ash.create!()

    AshGraphql.Test.Comment
    |> Ash.Changeset.for_create(:create, %{text: "stuff"})
    |> Ash.Changeset.force_change_attribute(:post_id, post.id)
    |> Ash.create!()

    resp =
      """
      query Post($id: ID!) {
        customGetPostQuery(id: $id) {
          latestCommentAt
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema,
        variables: %{
          "id" => post.id
        }
      )

    assert {:ok, result} = resp
    assert result[:data]["customGetPostQuery"]["latestCommentAt"]
  end

  test "custom queries can handle errors" do
    resp =
      """
      query Post($id: ID!) {
        customGetPost(id: $id) {
          id
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema,
        variables: %{
          "id" => Ash.UUID.generate()
        }
      )

    assert {:ok, result} = resp

    assert [
             %{
               code: "not_found",
               message: "could not be found",
               path: ["customGetPost"],
               short_message: "could not be found"
             }
           ] = result[:errors]
  end

  test "a read with custom types works" do
    AshGraphql.Test.Post
    |> Ash.Changeset.for_create(:create,
      text: "bar",
      published: true,
      foo: %{foo: "foo", bar: "bar"}
    )
    |> Ash.create!()

    resp =
      """
      query PostLibrary($published: Boolean) {
        postLibrary(published: $published) {
          text
          staticCalculation
          foo{
            foo
            bar
          }
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema,
        variables: %{
          "published" => true
        }
      )

    assert {:ok, result} = resp

    refute Map.has_key?(result, :errors)

    assert %{
             data: %{
               "postLibrary" => [
                 %{
                   "text" => "bar",
                   "staticCalculation" => "static",
                   "foo" => %{"foo" => "foo", "bar" => "bar"}
                 }
               ]
             }
           } = result
  end

  test "a read without an argument works" do
    user =
      AshGraphql.Test.User
      |> Ash.Changeset.for_create(:create,
        name: "My Name"
      )
      |> Ash.create!()

    doc = """
    query CurrentUser {
      currentUser {
        name
      }
    }
    """

    assert {:ok,
            %{
              data: %{
                "currentUser" => %{
                  "name" => "My Name"
                }
              }
            }} == Absinthe.run(doc, AshGraphql.Test.Schema, context: %{actor: user})
  end

  test "a read with a relationship filtered by an actor" do
    user =
      AshGraphql.Test.User
      |> Ash.Changeset.for_create(:create,
        name: "My Name"
      )
      |> Ash.create!()

    user2 =
      AshGraphql.Test.User
      |> Ash.Changeset.for_create(:create,
        name: "My Name"
      )
      |> Ash.create!()

    user_id = user.id

    post =
      AshGraphql.Test.Post
      |> Ash.Changeset.for_create(
        :create,
        %{
          author_id: user.id,
          text: "a",
          published: true
        }
      )
      |> Ash.create!()

    doc = """
    query {
      getPost(id: "#{post.id}") {
        authorThatIsActor{
          id
        }
      }
    }
    """

    assert {:ok,
            %{
              data: %{
                "getPost" => %{
                  "authorThatIsActor" => %{
                    "id" => ^user_id
                  }
                }
              }
            }} = Absinthe.run(doc, AshGraphql.Test.Schema, context: %{actor: user})

    assert {:ok,
            %{
              data: %{
                "getPost" => %{
                  "authorThatIsActor" => nil
                }
              }
            }} = Absinthe.run(doc, AshGraphql.Test.Schema, context: %{actor: user2})
  end

  test "a multitenant object can be read if tenant is set" do
    tenant = "Some Tenant"

    tag =
      AshGraphql.Test.MultitenantTag
      |> Ash.Changeset.for_create(
        :create,
        [name: "My Tag1"],
        tenant: tenant
      )
      |> Ash.create!()

    doc = """
    query MultitenantTag($id: ID!) {
      getMultitenantTag(id: $id) {
        name
      }
    }
    """

    assert {:ok,
            %{
              data: %{
                "getMultitenantTag" => %{
                  "name" => "My Tag1"
                }
              }
            }} ==
             Absinthe.run(doc, AshGraphql.Test.Schema,
               context: %{tenant: tenant},
               variables: %{"id" => tag.id}
             )
  end

  test "a multitenant relation can be read if tenant is set" do
    tenant = "Some Tenant"

    tag =
      AshGraphql.Test.MultitenantTag
      |> Ash.Changeset.for_create(
        :create,
        [name: "My Tag"],
        tenant: tenant
      )
      |> Ash.create!()

    post =
      AshGraphql.Test.Post
      |> Ash.Changeset.for_create(:create, text: "foo", published: true)
      |> Ash.Changeset.manage_relationship(
        :multitenant_tags,
        [tag],
        on_no_match: {:create, :create_action},
        on_lookup: :relate
      )
      |> Ash.create!()

    doc = """
    query MultitenantPostTag($id: ID!) {
      getPost(id: $id) {
        text
        published
        multitenantTags {
          name
        }
      }
    }
    """

    assert {:ok,
            %{
              data: %{
                "getPost" => %{
                  "published" => true,
                  "text" => "foo",
                  "multitenantTags" => [
                    %{
                      "name" => "My Tag"
                    }
                  ]
                }
              }
            }} ==
             Absinthe.run(doc, AshGraphql.Test.Schema,
               context: %{tenant: tenant},
               variables: %{"id" => post.id}
             )
  end

  test "manual relationships can be read" do
    tag =
      AshGraphql.Test.Tag
      |> Ash.Changeset.for_create(
        :create,
        name: "My Tag"
      )
      |> Ash.create!()

    post_1 =
      AshGraphql.Test.Post
      |> Ash.Changeset.for_create(:create, text: "foo", published: true)
      |> Ash.Changeset.manage_relationship(
        :tags,
        [tag],
        on_no_match: {:create, :create_action},
        on_lookup: :relate
      )
      |> Ash.create!()

    AshGraphql.Test.Post
    |> Ash.Changeset.for_create(:create, text: "bar", published: true)
    |> Ash.Changeset.manage_relationship(
      :tags,
      [tag],
      on_no_match: {:create, :create_action},
      on_lookup: :relate
    )
    |> Ash.create!()

    doc = """
    query ($id: ID!) {
      getPost(id: $id) {
        text
        relatedPosts {
          text
        }
      }
    }
    """

    assert {:ok,
            %{
              data: %{
                "getPost" => %{
                  "relatedPosts" => [%{"text" => "bar"}],
                  "text" => "foo"
                }
              }
            }} ==
             Absinthe.run(doc, AshGraphql.Test.Schema, variables: %{"id" => post_1.id})
  end

  test "manual relationships aren't offered limit or offset" do
    doc = """
    query ($id: ID!) {
      getPost(id: $id) {
        relatedPosts(limit: 1, offset: 1) {
          text
        }
      }
    }
    """

    assert {:ok, %{errors: errors}} =
             Absinthe.run(doc, AshGraphql.Test.Schema, variables: %{"id" => Ash.UUID.generate()})

    assert Enum.map(errors, & &1.message) == [
             ~s|Unknown argument "limit" on field "relatedPosts" of type "Post".|,
             ~s|Unknown argument "offset" on field "relatedPosts" of type "Post".|
           ]
  end

  describe "loading through types" do
    test "loading through an embed works" do
      AshGraphql.Test.Post
      |> Ash.Changeset.for_create(:create,
        embed_foo: %{foo: "fred"},
        published: true
      )
      |> Ash.create!()

      resp =
        """
        query postLibrary {
          postLibrary {
            embedFoo{
              alwaysTrue
            }
          }
        }
        """
        |> Absinthe.run(AshGraphql.Test.Schema)

      assert {:ok, result} = resp

      refute Map.has_key?(result, :errors)

      assert %{
               data: %{
                 "postLibrary" => [
                   %{
                     "embedFoo" => %{
                       "alwaysTrue" => true
                     }
                   }
                 ]
               }
             } = result
    end

    test "loading through a union works" do
      AshGraphql.Test.Post
      |> Ash.Changeset.for_create(:create,
        text: "a",
        embed_union_new_type: %{type: :foo, foo: "fred"},
        published: true
      )
      |> Ash.create!()

      AshGraphql.Test.Post
      |> Ash.Changeset.for_create(:create,
        text: "b",
        embed_union_new_type: %{type: :bar, bar: "george"},
        published: true
      )
      |> Ash.create!()

      resp =
        """
        query postLibrary {
          postLibrary(sort: {field: TEXT}) {
            embedUnionNewType{
              ...on EmbedUnionNewTypeFoo {
                value {
                  alwaysNil
                }
              }
              ...on EmbedUnionNewTypeBar {
                value {
                  alwaysFalse
                }
              }
            }
          }
        }
        """
        |> Absinthe.run(AshGraphql.Test.Schema)

      assert {:ok, result} = resp

      refute Map.has_key?(result, :errors)

      assert %{
               data: %{
                 "postLibrary" => [
                   %{
                     "embedUnionNewType" => %{
                       "value" => %{
                         "alwaysNil" => nil
                       }
                     }
                   },
                   %{
                     "embedUnionNewType" => %{
                       "value" => %{
                         "alwaysFalse" => false
                       }
                     }
                   }
                 ]
               }
             } = result
    end

    test "loading through an unnested union works" do
      AshGraphql.Test.Post
      |> Ash.Changeset.for_create(:create,
        text: "a",
        embed_union_unnested: %{type: :foo, foo: "fred"},
        published: true
      )
      |> Ash.create!()

      AshGraphql.Test.Post
      |> Ash.Changeset.for_create(:create,
        text: "b",
        embed_union_unnested: %{type: :bar, bar: "george"},
        published: true
      )
      |> Ash.create!()

      resp =
        """
        query postLibrary {
          postLibrary(sort: {field: TEXT}) {
            embedUnionUnnested{
              ...on FooEmbed {
                alwaysNil
              }
              ...on BarEmbed {
                alwaysFalse
              }
            }
          }
        }
        """
        |> Absinthe.run(AshGraphql.Test.Schema)

      assert {:ok, result} = resp

      refute Map.has_key?(result, :errors)

      assert %{
               data: %{
                 "postLibrary" => [
                   %{
                     "embedUnionUnnested" => %{
                       "alwaysNil" => nil
                     }
                   },
                   %{
                     "embedUnionUnnested" => %{
                       "alwaysFalse" => false
                     }
                   }
                 ]
               }
             } = result
    end

    test "loading through a list of unnested union with aliases works" do
      AshGraphql.Test.Post
      |> Ash.Changeset.for_create(:create,
        text: "a",
        embed_union_new_type_list: [%{type: :foo, foo: "fred"}],
        published: true
      )
      |> Ash.create!()

      AshGraphql.Test.Post
      |> Ash.Changeset.for_create(:create,
        text: "b",
        embed_union_new_type_list: [%{type: :bar, bar: "george"}],
        published: true
      )
      |> Ash.create!()

      resp =
        """
        query postLibrary {
          postLibrary(sort: {field: TEXT}) {
            foo: embedUnionNewTypeList{
              ...on FooEmbed {
                alwaysNil
              }
              ...on BarEmbed {
                alwaysFalse
              }
            }
            bar: embedUnionNewTypeList{
              ...on FooEmbed {
                alwaysTrue
              }
              ...on BarEmbed {
                alwaysTrue
              }
            }
          }
        }
        """
        |> Absinthe.run(AshGraphql.Test.Schema)

      assert {:ok, result} = resp

      refute Map.has_key?(result, :errors)

      assert %{
        data: %{
          "postLibrary" => [
            %{
              "bar" => [%{"alwaysTrue" => true}],
              "foo" => [%{"alwaysNil" => nil}]
            },
            %{
              "bar" => [%{"alwaysTrue" => true}],
              "foo" => [%{"alwaysFalse" => false}]
            }
          ]
        }
      }
    end

    test "loading through an unnested union with aliases works" do
      AshGraphql.Test.Post
      |> Ash.Changeset.for_create(:create,
        text: "a",
        embed_union_unnested: %{type: :foo, foo: "fred"},
        published: true
      )
      |> Ash.create!()

      AshGraphql.Test.Post
      |> Ash.Changeset.for_create(:create,
        text: "b",
        embed_union_unnested: %{type: :bar, bar: "george"},
        published: true
      )
      |> Ash.create!()

      resp =
        """
        query postLibrary {
          postLibrary(sort: {field: TEXT}) {
            foo: embedUnionUnnested{
              ...on FooEmbed {
                alwaysNil
              }
              ...on BarEmbed {
                alwaysFalse
              }
            }
            bar: embedUnionUnnested{
              ...on FooEmbed {
                alwaysTrue
              }
              ...on BarEmbed {
                alwaysTrue
              }
            }
          }
        }
        """
        |> Absinthe.run(AshGraphql.Test.Schema)

      assert {:ok, result} = resp

      refute Map.has_key?(result, :errors)

      assert %{
               data: %{
                 "postLibrary" => [
                   %{
                     "bar" => %{"alwaysTrue" => true},
                     "foo" => %{"alwaysNil" => nil}
                   },
                   %{
                     "bar" => %{"alwaysTrue" => true},
                     "foo" => %{"alwaysFalse" => false}
                   }
                 ]
               }
             } = result
    end

    test "loading through an unnested union with aliases works when one is nil" do
      AshGraphql.Test.Post
      |> Ash.Changeset.for_create(:create,
        text: "a",
        embed_union_unnested: %{type: :foo, foo: "fred"},
        published: true
      )
      |> Ash.create!()

      AshGraphql.Test.Post
      |> Ash.Changeset.for_create(:create,
        text: "b",
        published: true
      )
      |> Ash.create!()

      resp =
        """
        query postLibrary {
          postLibrary(sort: {field: TEXT}) {
            foo: embedUnionUnnested{
              ...on FooEmbed {
                alwaysNil
              }
              ...on BarEmbed {
                alwaysFalse
              }
            }
            bar: embedUnionUnnested{
              ...on FooEmbed {
                alwaysTrue
              }
              ...on BarEmbed {
                alwaysTrue
              }
            }
          }
        }
        """
        |> Absinthe.run(AshGraphql.Test.Schema)

      assert {:ok, result} = resp

      refute Map.has_key?(result, :errors)

      assert %{
               data: %{
                 "postLibrary" => [
                   %{
                     "bar" => %{"alwaysTrue" => true},
                     "foo" => %{"alwaysNil" => nil}
                   },
                   %{
                     "bar" => nil,
                     "foo" => nil
                   }
                 ]
               }
             } = result
    end

    test "loading relationships through a union with fragments works" do
      user1 =
        AshGraphql.Test.User
        |> Ash.Changeset.for_create(:create, %{name: "fred"})
        |> Ash.create!(authorize?: false)

      user2 =
        AshGraphql.Test.User
        |> Ash.Changeset.for_create(:create, %{name: "barney"})
        |> Ash.create!(authorize?: false)

      post1 =
        AshGraphql.Test.Post
        |> Ash.Changeset.for_create(
          :create,
          %{
            author_id: user1.id,
            text: "a",
            published: true
          }
        )
        |> Ash.create!()

      post1 =
        post1
        |> Ash.Changeset.for_update(
          :update_with_comments,
          %{
            comments: [%{text: "comment", author_id: user2.id}],
            sponsored_comments: [%{text: "sponsored"}]
          }
        )
        |> Ash.update!()

      resp =
        """
        query postLibrary {
          getPost(id: "#{post1.id}") {
            postComments {
              ...on Comment {
                __typename
                post {
                  ...Author
                }
              }
            }
          }
        }

        fragment Author on Post {
          author {
            name
          }
        }

        """
        |> Absinthe.run(AshGraphql.Test.Schema)

      assert {:ok, result} = resp

      refute Map.has_key?(result, :errors)

      assert %{
               data: %{
                 "getPost" => %{
                   "postComments" => [
                     %{},
                     %{"__typename" => "Comment", "post" => %{"author" => %{"name" => "fred"}}}
                   ]
                 }
               }
             } = result
    end

    test "loading relationships through an unnested union with aliases works" do
      user =
        AshGraphql.Test.User
        |> Ash.Changeset.for_create(:create, %{name: "My Name"})
        |> Ash.create!()

      post =
        AshGraphql.Test.Post
        |> Ash.Changeset.for_create(
          :create,
          %{
            author_id: user.id,
            text: "a",
            published: true
          }
        )
        |> Ash.create!()

      post =
        post
        |> Ash.Changeset.for_update(
          :update_with_comments,
          %{
            comments: [%{text: "comment", author_id: user.id}],
            sponsored_comments: [%{text: "sponsored"}]
          }
        )
        |> Ash.update!()

      resp =
        """
        query postLibrary {
          postLibrary(sort: {field: TEXT}) {
            postComments {
              ...on Comment {
                __typename
                text
                author {
                 name
                }
              }
              ...on SponsoredComment {
                __typename
                text
                p: post {
                  id
                  user: author {
                    name
                    posts {
                      id
                    }
                  }
                }
              }
            }
            bar: postComments {
              ...on Comment {
                __typename
                text
                author {
                 name
                }
              }
              ...on SponsoredComment {
                __typename
                text
                post {
                  id
                }
              }
            }
          }
        }
        """
        |> Absinthe.run(AshGraphql.Test.Schema)

      assert {:ok, result} = resp

      refute Map.has_key?(result, :errors)

      post_id = post.id

      assert %{
               data: %{
                 "postLibrary" => [
                   %{
                     "postComments" => [
                       %{
                         "__typename" => "SponsoredComment",
                         "text" => "sponsored",
                         "p" => %{"id" => ^post_id, "user" => %{"name" => "My Name"}}
                       },
                       %{
                         "__typename" => "Comment",
                         "text" => "comment",
                         "author" => %{"name" => "My Name"}
                       }
                     ],
                     "bar" => [
                       %{
                         "__typename" => "SponsoredComment",
                         "text" => "sponsored",
                         "post" => %{"id" => ^post_id}
                       },
                       %{
                         "__typename" => "Comment",
                         "text" => "comment",
                         "author" => %{"name" => "My Name"}
                       }
                     ]
                   }
                 ]
               }
             } = result
    end
  end

  test "a get query with an identity made up of a calculation works" do
    tag =
      AshGraphql.Test.Tag
      |> Ash.Changeset.for_create(:create, %{name: "foo", popularity: 1})
      |> Ash.create!()

    tag_id = tag.id

    resp =
      """
      query GetTagByOtherId($otherId: ID!) {
        getTagByOtherId(otherId: $otherId) {
          id
          name
        }
      }
      """
      |> Absinthe.run(AshGraphql.Test.Schema, variables: %{"otherId" => tag_id})

    assert {:ok, result} = resp

    refute Map.has_key?(result, :errors)

    assert %{data: %{"getTagByOtherId" => %{"id" => ^tag_id, "name" => "foo"}}} = result
  end

  test "domain tracer configuration is correctly retrieved" do
    # Create a test domain with tracer configuration
    defmodule TestDomainWithTracer do
      use Ash.Domain,
        extensions: [AshGraphql.Domain]

      graphql do
        tracer MyApp.Tracer
      end
    end

    # Verify that the tracer configuration is correctly retrieved
    assert AshGraphql.Domain.Info.tracer(TestDomainWithTracer) == [MyApp.Tracer]
  end

  describe "boolean filter combinators" do
    setup do
      for text <- ["foo", "bar"] do
        AshGraphql.Test.Post
        |> Ash.Changeset.for_create(:create, text: text, published: true)
        |> Ash.create!()
      end

      :ok
    end

    test "a null `and`, `or` or `not` is ignored" do
      for key <- ["and", "or", "not"] do
        resp =
          """
          query {
            postLibrary(filter: {#{key}: null}) {
              text
            }
          }
          """
          |> Absinthe.run(AshGraphql.Test.Schema)

        assert {:ok, %{data: %{"postLibrary" => posts}}} = resp
        refute Map.has_key?(elem(resp, 1), :errors)
        assert Enum.sort(Enum.map(posts, & &1["text"])) == ["bar", "foo"]
      end
    end

    test "an empty `not` list is ignored" do
      resp =
        """
        query {
          postLibrary(filter: {not: []}) {
            text
          }
        }
        """
        |> Absinthe.run(AshGraphql.Test.Schema)

      assert {:ok, %{data: %{"postLibrary" => posts}}} = resp
      refute Map.has_key?(elem(resp, 1), :errors)
      assert Enum.sort(Enum.map(posts, & &1["text"])) == ["bar", "foo"]
    end

    test "a `not` list with several entries negates their conjunction" do
      resp =
        """
        query {
          postLibrary(filter: {not: [{text: {eq: "foo"}}, {published: {eq: true}}]}) {
            text
          }
        }
        """
        |> Absinthe.run(AshGraphql.Test.Schema)

      assert {:ok, %{data: %{"postLibrary" => [%{"text" => "bar"}]}}} = resp
    end

    test "a `not` list with one entry still negates it" do
      resp =
        """
        query {
          postLibrary(filter: {not: [{text: {eq: "foo"}}]}) {
            text
          }
        }
        """
        |> Absinthe.run(AshGraphql.Test.Schema)

      assert {:ok, %{data: %{"postLibrary" => [%{"text" => "bar"}]}}} = resp
    end
  end
end
