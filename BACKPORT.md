# Boruta 2.3.9

This directory contains the unmodified LICENSE, mix.exs, lib and priv from
[the published 2.3.9 package](https://repo.hex.pm/tarballs/boruta-2.3.9.tar)
except for lib/boruta/oauth/revoke.ex. The archive SHA-256 is
`331c90c36fd00f054e72b57ee254e0c71e78efaee289254c86e50b5b5b7a498b`.

The [ownership fix from PR 87](https://github.com/malach-it/boruta_auth/pull/87)
is adapted to the 2.3.9 token lookup and return values. Only a token belonging to
the authenticated client can be revoked. A missing or different owner produces
the same response as an unknown token.

Return to a published dependency when the compatible release includes the
fix for CVE-2026-49758. Remove the local copy and its Docker build entries together.
