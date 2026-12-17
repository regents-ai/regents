// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {KeyfleetDeployer} from "../KeyfleetDeployers.sol";
import {IKeyfleetFactory} from "../KeyfleetWiring.sol";
import {KeyfleetNoGovernanceVotes} from "./KeyfleetNoGovernanceVotes.sol";
import {KeyfleetSocialistTreasury} from "./KeyfleetSocialistTreasury.sol";

/// @title KeyfleetSocialistTreasuryDeployer
/// @notice CREATE2 deployer for Classic v2 `KeyfleetSocialistTreasury`, compatible with
/// `KeyfleetFactory.Config.treasuryDeployer`.
contract KeyfleetSocialistTreasuryDeployer is KeyfleetDeployer {
    constructor(IKeyfleetFactory factory) KeyfleetDeployer(factory) {}

    function _creationCode() internal pure override returns (bytes memory) {
        return type(KeyfleetSocialistTreasury).creationCode;
    }

    function _deploy(bytes32 salt) internal override returns (address) {
        return address(new KeyfleetSocialistTreasury{salt: salt}());
    }
}

/// @title KeyfleetNoGovernanceVotesDeployer
/// @notice CREATE2 deployer for Classic v2 `KeyfleetNoGovernanceVotes`, compatible with
/// `KeyfleetFactory.Config.votesDeployer`.
contract KeyfleetNoGovernanceVotesDeployer is KeyfleetDeployer {
    constructor(IKeyfleetFactory factory) KeyfleetDeployer(factory) {}

    function _creationCode() internal pure override returns (bytes memory) {
        return type(KeyfleetNoGovernanceVotes).creationCode;
    }

    function _deploy(bytes32 salt) internal override returns (address) {
        return address(new KeyfleetNoGovernanceVotes{salt: salt}());
    }
}
