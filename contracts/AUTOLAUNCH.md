# Autolaunch contracts

## Verify V1 in Regents

Use a clean checkout. Follow the [V1 setup](v1/README.md#setup) to restore
the 254 pinned dependencies and the original C4 capture. Run `bin/gate.sh`
from `contracts/v1`. The [Base deployment record](v1/deployments/base-mainnet/README.md)
has a separate offline check for the saved manifest and packet.

## Other projects

The remaining projects arrive in later branches. Until those branches land,
use the [original contract guide at e23a55c595bc](https://github.com/regents-ai/autolaunch/blob/e23a55c595bc76646937dd9b23b94ddc94d1a170/contracts/README.md)
in a checkout of that Autolaunch revision. Its paths and commands refer to that
checkout. Keep each project and its pinned build tools separate.

[Autolaunch license](AUTOLAUNCH-LICENSE)
