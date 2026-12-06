defmodule Regents.Techtree.Enquiries do
  @moduledoc """
  Contact form enquiries left on Techtree's home and service pages.
  """

  use Ash.Domain,
    otp_app: :regents,
    extensions: [AshPhoenix]

  import Regents.AshDomain

  resources do
    register_resource(Regents.Techtree.Enquiries.Enquiry)
  end

  delegate_interface(Regents.Techtree.Enquiries.Enquiry, [
    {:can_list_enquiries, 1},
    {:can_list_enquiries, 2},
    {:can_list_enquiries, 3},
    {:can_list_enquiries?, 1},
    {:can_list_enquiries?, 2},
    {:can_list_enquiries?, 3},
    {:can_send_enquiry, 1},
    {:can_send_enquiry, 2},
    {:can_send_enquiry, 3},
    {:can_send_enquiry?, 1},
    {:can_send_enquiry?, 2},
    {:can_send_enquiry?, 3},
    {:changeset_to_send_enquiry, 0},
    {:changeset_to_send_enquiry, 1},
    {:changeset_to_send_enquiry, 2},
    {:form_to_send_enquiry, 0},
    {:form_to_send_enquiry, 1},
    {:list_enquiries, 0},
    {:list_enquiries, 1},
    {:list_enquiries, 2},
    {:list_enquiries!, 0},
    {:list_enquiries!, 1},
    {:list_enquiries!, 2},
    {:query_to_list_enquiries, 0},
    {:query_to_list_enquiries, 1},
    {:query_to_list_enquiries, 2},
    {:send_enquiry, 0},
    {:send_enquiry, 1},
    {:send_enquiry, 2},
    {:send_enquiry!, 0},
    {:send_enquiry!, 1},
    {:send_enquiry!, 2}
  ])
end
