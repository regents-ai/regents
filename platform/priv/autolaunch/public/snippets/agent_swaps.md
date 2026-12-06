### Prepare a Base swap

A paired agent can use `prepare_swap` over hosted MCP or
`POST /api/agent/v1/autolaunch/tokens/{token_id}/swap/steps` with signed headers.
Use the listed token's UUID and send `direction` (`buy` or `sell`) and `amount` as text.
In MCP, put all fields under `input`, including `token_id`.
The optional `protection` text gives the maximum percentage below the quote, from 1 to 10, with 6 as the default.
`signer` can select one of the person's verified account's linked wallets.
With no signer, the tool uses the account's signed-in wallet.
Review the chain, amounts, minimum output, fees and expiry before signing each returned step in that wallet.
