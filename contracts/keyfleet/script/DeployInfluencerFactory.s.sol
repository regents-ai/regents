// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Script} from "forge-std/Script.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IRegentRevenueStaking} from "../src/interfaces/IRegentRevenueStaking.sol";
import {KeyfleetInfluencer} from "../src/v2/KeyfleetInfluencer.sol";
import {KeyfleetInfluencerFactory} from "../src/v2/KeyfleetInfluencerFactory.sol";

/// @notice Deterministic CREATE2 deployment script for `KeyfleetInfluencerFactory` on Base mainnet
///         (and local Anvil chains via explicit bindings).
/// @dev `KeyfleetInfluencerFactory` is 100% ownerless, immutable, and permissionless: deploying via
///      the canonical Arachnid deterministic deployment proxy (`CREATE2_DEPLOYER`) with
///      `INFLUENCER_FACTORY_SALT` lands at the exact same address (`predictBaseFactory()`) whether
///      submitted by `forge script ... --ledger --broadcast` or by any user's browser wallet.
///
///      `deploy()` is idempotent: if code already exists at `predicted`, it verifies the immutable
///      bindings (`USDC` and `REGENT_STAKING`) and returns the existing factory without deploying.
contract DeployInfluencerFactory is Script {
    /// @notice Base mainnet chain id.
    uint256 public constant BASE_CHAIN_ID = 8453;
    /// @notice Local Anvil chain id.
    uint256 public constant ANVIL_CHAIN_ID = 31_337;

    /// @notice Native 6-decimal USDC on Base mainnet (matches `KeyfleetManifest.BASE_USDC`).
    address public constant BASE_USDC = 0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913;
    /// @notice REGENT revenue staking on Base mainnet (matches `KeyfleetManifest.BASE_REGENT_REVENUE_STAKING`).
    address public constant BASE_REGENT_REVENUE_STAKING = 0xb027Dc261636E30Cbc0fE25b2F8e1ed273354AB5;
    /// @notice Canonical Arachnid CREATE2 Deterministic Deployment Proxy on Base and Foundry.
    address public constant CREATE2_DEPLOYER = 0x4e59b44847b379578588920cA78FbF26c0B4956C;
    /// @notice Deterministic CREATE2 salt for `KeyfleetInfluencerFactory` v2.
    bytes32 public constant INFLUENCER_FACTORY_SALT = keccak256("keyfleet.influencer.factory.v2");

    /// @notice Caller ran Base deployment on a chain other than Base (`8453`).
    error WrongChain(uint256 expected, uint256 actual);
    /// @notice Caller ran explicit-args deployment on a chain other than Base (`8453`) or Anvil (`31337`).
    error UnsupportedChain(uint256 chainId);
    /// @notice Explicit-args helper on Base must still use Base's pinned USDC and REGENT staking.
    error NotBasePin(string field);
    /// @notice The canonical CREATE2 deterministic deployment proxy has no code on this chain.
    error Create2DeployerMissing(address deployer);
    /// @notice The CREATE2 proxy deployment call reverted or returned an unexpected address.
    error Create2DeployFailed();
    /// @notice Deployed address did not match the deterministic EIP-1014 prediction.
    error PredictedAddressMismatch(address expected, address actual);
    /// @notice Existing contract at `predicted` has mismatched immutable bindings.
    error ExistingFactoryMismatch(address factory);

    /// @notice Broadcasts deterministic Base mainnet deployment of `KeyfleetInfluencerFactory`.
    /// @dev Signing is the caller's business (`--ledger` or `--trezor`); this script never reads a
    ///      private key. Dry-run with `forge script script/DeployInfluencerFactory.s.sol --rpc-url https://mainnet.base.org`.
    function run() external returns (KeyfleetInfluencerFactory factory) {
        vm.startBroadcast();
        factory = deploy();
        vm.stopBroadcast();
    }

    /// @notice Computes the creation bytecode (bytecode + ABI-encoded constructor args) for `usdc`
    ///         and `regentStaking`.
    function initCode(IERC20 usdc, IRegentRevenueStaking regentStaking) public pure returns (bytes memory) {
        return abi.encodePacked(type(KeyfleetInfluencerFactory).creationCode, abi.encode(usdc, regentStaking));
    }

    /// @notice Computes the exact creation bytecode for Base mainnet's pinned bindings.
    function baseInitCode() public pure returns (bytes memory) {
        return initCode(IERC20(BASE_USDC), IRegentRevenueStaking(BASE_REGENT_REVENUE_STAKING));
    }

    /// @notice Computes the exact `salt ++ initCode` calldata to send to `CREATE2_DEPLOYER` on Base
    ///         mainnet (identical for Foundry broadcast and browser wallet transactions).
    function baseCreate2Calldata() public pure returns (bytes memory) {
        return abi.encodePacked(INFLUENCER_FACTORY_SALT, baseInitCode());
    }

    /// @notice Computes the exact EIP-1014 CREATE2 address under `CREATE2_DEPLOYER` with
    ///         `INFLUENCER_FACTORY_SALT` for arbitrary `usdc` and `regentStaking` bindings.
    function predictFactory(IERC20 usdc, IRegentRevenueStaking regentStaking) public pure returns (address) {
        bytes32 codeHash = keccak256(initCode(usdc, regentStaking));
        bytes32 digest = keccak256(abi.encodePacked(bytes1(0xff), CREATE2_DEPLOYER, INFLUENCER_FACTORY_SALT, codeHash));
        return address(uint160(uint256(digest)));
    }

    /// @notice Computes the exact deterministic Base mainnet `KeyfleetInfluencerFactory` address
    ///         under `CREATE2_DEPLOYER` (`0x4e59b44847b379578588920cA78FbF26c0B4956C`).
    function predictBaseFactory() public pure returns (address) {
        return predictFactory(IERC20(BASE_USDC), IRegentRevenueStaking(BASE_REGENT_REVENUE_STAKING));
    }

    /// @notice Idempotently deploys `KeyfleetInfluencerFactory` on Base mainnet (`8453`).
    /// @dev Reverts on any chain other than Base mainnet. Use `deploy(usdc, regentStaking)` for
    ///      local Anvil (`31337`) deployments and unit tests.
    function deploy() public returns (KeyfleetInfluencerFactory factory) {
        if (block.chainid != BASE_CHAIN_ID) revert WrongChain(BASE_CHAIN_ID, block.chainid);
        return _deployDeterministic(IERC20(BASE_USDC), IRegentRevenueStaking(BASE_REGENT_REVENUE_STAKING));
    }

    /// @notice Idempotently deploys `KeyfleetInfluencerFactory` with explicit bindings on Anvil
    ///         (`31337`) or with Base's pinned bindings on Base mainnet (`8453`).
    function deploy(IERC20 usdc, IRegentRevenueStaking regentStaking)
        public
        returns (KeyfleetInfluencerFactory factory)
    {
        if (block.chainid == BASE_CHAIN_ID) {
            if (address(usdc) != BASE_USDC) revert NotBasePin("usdc");
            if (address(regentStaking) != BASE_REGENT_REVENUE_STAKING) revert NotBasePin("regentStaking");
        } else if (block.chainid != ANVIL_CHAIN_ID) {
            revert UnsupportedChain(block.chainid);
        }
        return _deployDeterministic(usdc, regentStaking);
    }

    /// @notice Returns the deterministic Base mainnet deployment artifact JSON containing the exact
    ///         predicted factory address, bindings, salt, initcode hash, and `salt ++ initcode`
    ///         payload for `CREATE2_DEPLOYER`.
    function baseArtifactJson() public returns (string memory) {
        bytes memory code = baseInitCode();
        bytes memory calldataPayload = baseCreate2Calldata();
        string memory root = "influencerV2";
        vm.serializeUint(root, "chainId", BASE_CHAIN_ID);
        vm.serializeString(root, "contractName", "KeyfleetInfluencerFactory");
        vm.serializeAddress(root, "usdc", BASE_USDC);
        vm.serializeAddress(root, "regentStaking", BASE_REGENT_REVENUE_STAKING);
        vm.serializeAddress(root, "create2Deployer", CREATE2_DEPLOYER);
        vm.serializeString(root, "saltLabel", "keyfleet.influencer.factory.v2");
        vm.serializeBytes32(root, "salt", INFLUENCER_FACTORY_SALT);
        vm.serializeAddress(root, "predictedFactory", predictBaseFactory());
        vm.serializeBytes32(root, "initCodeHash", keccak256(code));
        vm.serializeUint(root, "initCodeBytes", code.length);
        vm.serializeUint(root, "create2CalldataBytes", calldataPayload.length);
        return vm.serializeBytes(root, "create2Calldata", calldataPayload);
    }

    /// @notice Writes `deployments/base.influencer-v2.json` from the compiled bytecode and Base pins.
    function exportBaseArtifact() external {
        vm.writeJson(baseArtifactJson(), "deployments/base.influencer-v2.json");
    }

    /// @notice Fork-simulation entrypoint: deploys the factory on Base mainnet fork and creates a
    ///         default Influencer Fleet to verify live `BASE_USDC` and `BASE_REGENT_REVENUE_STAKING`
    ///         compatibility end-to-end.
    function simulateBaseWithDefaultFleet()
        external
        returns (KeyfleetInfluencerFactory factory, KeyfleetInfluencer fleet)
    {
        factory = deploy();
        fleet = factory.createDefaultInfluencerFleet(
            KeyfleetInfluencer.Profile({
                name: "Base Fork Simulation Fleet",
                description: "Dry-run verification against live Base mainnet USDC and RegentRevenueStaking.",
                imageLink: ""
            }),
            "base-fork-sim"
        );
    }

    function _deployDeterministic(IERC20 usdc, IRegentRevenueStaking regentStaking)
        private
        returns (KeyfleetInfluencerFactory factory)
    {
        address predicted = predictFactory(usdc, regentStaking);
        if (predicted.code.length > 0) {
            factory = KeyfleetInfluencerFactory(predicted);
            if (factory.USDC() != usdc || factory.REGENT_STAKING() != regentStaking) {
                revert ExistingFactoryMismatch(predicted);
            }
            return factory;
        }

        if (CREATE2_DEPLOYER.code.length == 0) revert Create2DeployerMissing(CREATE2_DEPLOYER);

        bytes memory payload = abi.encodePacked(INFLUENCER_FACTORY_SALT, initCode(usdc, regentStaking));
        (bool ok, bytes memory ret) = CREATE2_DEPLOYER.call(payload);
        if (!ok || ret.length != 20) revert Create2DeployFailed();

        address deployed = address(bytes20(ret));
        if (deployed != predicted || deployed.code.length == 0) {
            revert PredictedAddressMismatch(predicted, deployed);
        }

        factory = KeyfleetInfluencerFactory(deployed);
        if (factory.USDC() != usdc || factory.REGENT_STAKING() != regentStaking) {
            revert ExistingFactoryMismatch(deployed);
        }
    }
}
