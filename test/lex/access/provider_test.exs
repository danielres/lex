defmodule Lex.Access.Telegram.ProviderTest do
  use ExUnit.Case, async: true
  alias Lex.Access.Telegram.Provider

  test "restricted members can still belong to a group" do
    assert :member == Provider.classify(%{"status" => "restricted", "is_member" => true})
    assert :absent == Provider.classify(%{"status" => "restricted", "is_member" => false})
    assert :unknown == Provider.classify(%{"status" => "restricted"})
  end

  test "only an explicit membership observation can confirm a departure" do
    assert :creator == Provider.classify(%{"status" => "creator"})
    assert :member == Provider.classify(%{"status" => "administrator"})
    assert :absent == Provider.classify(%{"status" => "kicked"})
    assert :unknown == Provider.classify(%{"ok" => false})
  end
end
