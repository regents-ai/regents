### Prepare a Base revenue payment

A paired agent can use `prepare_payment` over hosted MCP or
`POST /api/agent/v1/autolaunch/tokens/{token_id}/payment/steps` with signed headers.
Use a listed Revstake token's UUID. Send `kind` as `pay` or `sweep` and
`asset` as `usdc`, `regent` or `token`. Send the decimal `amount` as text for `pay`.
A sweep takes no amount and routes the balance already at the payment address.
In MCP, put all fields under `input`, including `token_id`.
`signer` can select one of the person's verified account's linked wallets.
With no signer, the tool uses the account's signed-in wallet.
The review names the receiver and split. The wallet signs and sends each step.
