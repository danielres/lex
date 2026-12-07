defmodule Lex.Accounts.Privilege do
  use Ash.Type.Enum,
    values: [
      edit_own_member_page: "Edit own profile",
      edit_all_member_pages: "Edit any profile",
      edit_topics: "Topics: edit any description",
      edit_pages: "Wiki: create / edit any page",
      manage_members: "Members: invite / disable",
      manage_privileges: "Members: manage others’ privileges, including ones you don’t hold",
      manage_space: "Space: change settings",
      view_pending_memberships: "Members: view invited",
      view_disabled_memberships: "Members: view suspended"
    ]
end
