// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {KeyfleetKeys} from "../KeyfleetKeys.sol";
import {KeyfleetManager} from "../KeyfleetManager.sol";
import {KeyfleetTreasury} from "../KeyfleetTreasury.sol";
import {FleetWiring, IKeyfleetFactory, KeyfleetWiring} from "../KeyfleetWiring.sol";

/// @title KeyfleetNoGovernanceVotes
/// @notice Inert voting-controller stub for Classic v2 Socialist fleets.
/// @dev Deployed in the `votes` slot of `KeyfleetFactory` so existing `KeyfleetManager` and
/// `KeyfleetKeys` hooks (`KEY_MATURITY`, `enrollKey`, `onKeyMoved`) operate cleanly without
/// modification while permanently eliminating proposals, voting, and treasury execution.
///
/// There is no storage for proposals or presence queues, no external call path to the treasury,
/// no admin, no pause, and no upgrade path. Every governance entrypoint unconditionally reverts
/// with `GovernanceDisabled`.
contract KeyfleetNoGovernanceVotes {
    /// @notice How long after minting a key matures before sharing in daily bleeds: 2 days.
    uint64 public constant KEY_MATURITY = 2 days;
    /// @notice Proposal count is permanently zero because governance does not exist.
    uint256 public constant proposalCount = 0;

    /// @notice This fleet's id in the shared `KeyfleetKeys` collection.
    uint256 public immutable FLEET_ID;
    /// @notice This fleet's `KeyfleetManager`, the only caller allowed on key lifecycle hooks.
    KeyfleetManager public immutable MANAGER;
    /// @notice The shared `KeyfleetKeys` collection.
    KeyfleetKeys public immutable KEYS;
    /// @notice This fleet's treasury address (stored for wiring parity; never called).
    address public immutable TREASURY;

    /// @notice Only the fleet's manager may invoke key lifecycle hooks.
    error OnlyManager();
    /// @notice The key does not belong to this fleet.
    error ForeignKey(uint256 tokenId);
    /// @notice The key has not been minted.
    error KeyNotMinted(uint256 tokenId);
    /// @notice Governance is permanently disabled on Classic v2 Socialist fleets.
    error GovernanceDisabled();

    /// @notice Binds this inert controller to its fleet from the factory's transient wiring.
    constructor() {
        (IKeyfleetFactory factory, FleetWiring memory wiring) = KeyfleetWiring.read();
        KeyfleetWiring.requireSelf(wiring.votes);
        FLEET_ID = wiring.fleetId;
        MANAGER = KeyfleetManager(wiring.manager);
        KEYS = factory.KEYS();
        TREASURY = wiring.treasury;
    }

    // --- manager lifecycle hooks -----------------------------------------

    /// @notice No-op hook called by `KeyfleetManager` when a key is minted.
    function enrollKey(uint256 tokenId) external view {
        if (msg.sender != address(MANAGER)) revert OnlyManager();
        if (KEYS.fleetOf(tokenId) != FLEET_ID) revert ForeignKey(tokenId);
    }

    /// @notice No-op hook called by `KeyfleetManager` before a key changes hands.
    function onKeyMoved(uint256 tokenId) external view {
        if (msg.sender != address(MANAGER)) revert OnlyManager();
        if (KEYS.fleetOf(tokenId) != FLEET_ID) revert ForeignKey(tokenId);
    }

    // --- read-only parity views ------------------------------------------

    /// @notice Always true: on-chain treasury governance is permanently disabled.
    function governanceDisabled() external pure returns (bool) {
        return true;
    }

    /// @notice Always false: no proposal can restrict a key's edits.
    function editsRestricted(uint256) external pure returns (bool) {
        return false;
    }

    /// @notice The first timestamp at which `tokenId` is mature (`mintedAt + KEY_MATURITY`).
    function maturesAt(uint256 tokenId) external view returns (uint64) {
        if (KEYS.fleetOf(tokenId) != FLEET_ID) revert ForeignKey(tokenId);
        uint64 minted = KEYS.mintedAt(tokenId);
        if (minted == 0) revert KeyNotMinted(tokenId);
        return minted + KEY_MATURITY;
    }

    // --- permanently disabled governance entrypoints ---------------------

    /// @notice Permanently disabled: proposals cannot be created.
    function propose(uint256, bytes32, KeyfleetTreasury.Call[] calldata) external pure returns (uint256) {
        revert GovernanceDisabled();
    }

    /// @notice Permanently disabled: ballots cannot be cast.
    function castBallot(uint256, uint256[] calldata, uint8) external pure {
        revert GovernanceDisabled();
    }

    /// @notice Permanently disabled: signed ballots cannot be submitted.
    function castBallotBySig(uint256, uint256[] calldata, uint8, address, uint256, bytes calldata) external pure {
        revert GovernanceDisabled();
    }

    /// @notice Permanently disabled: proposals do not exist to cancel.
    function cancel(uint256) external pure {
        revert GovernanceDisabled();
    }

    /// @notice Permanently disabled: treasury batches cannot be executed.
    function execute(uint256, KeyfleetTreasury.Call[] calldata) external pure {
        revert GovernanceDisabled();
    }

    /// @notice Permanently disabled: key edit restrictions cannot be set.
    function setEditsRestricted(uint256, bool) external pure {
        revert GovernanceDisabled();
    }

    /// @notice Permanently disabled: presence renewal is unused without governance.
    function present(uint256[] calldata) external pure {
        revert GovernanceDisabled();
    }

    /// @notice Permanently disabled: signed presence renewal is unused without governance.
    function presentBySig(uint256[] calldata, address, uint256, bytes calldata) external pure {
        revert GovernanceDisabled();
    }

    /// @notice Permanently disabled: presence queues do not exist.
    function sweepExpired(uint256) external pure returns (uint256, bool) {
        revert GovernanceDisabled();
    }
}
