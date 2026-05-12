defmodule ISO20022.Camt053.GroupHeader do
  @moduledoc """
  Message-level metadata from `<GrpHdr>`.

  All fields except `message_id` and `created_at` are optional in the schema.
  """

  @type pagination :: %{page_number: String.t(), last_page: boolean()}

  @type message_recipient :: %{name: String.t() | nil, id: String.t() | nil}

  @type t :: %__MODULE__{
          message_id: String.t(),
          created_at: DateTime.t(),
          message_recipient: message_recipient() | nil,
          pagination: pagination() | nil
        }

  defstruct [:message_id, :created_at, :message_recipient, :pagination]
end
