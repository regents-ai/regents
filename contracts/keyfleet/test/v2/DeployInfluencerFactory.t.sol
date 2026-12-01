// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IRegentRevenueStaking} from "../../src/interfaces/IRegentRevenueStaking.sol";
import {KeyfleetInfluencer} from "../../src/v2/KeyfleetInfluencer.sol";
import {KeyfleetInfluencerFactory} from "../../src/v2/KeyfleetInfluencerFactory.sol";
import {DeployInfluencerFactory} from "../../script/DeployInfluencerFactory.s.sol";
import {KeyfleetManifest} from "../../script/KeyfleetManifest.sol";
import {MockRegentRevenueStaking} from "./mocks/MockRegentRevenueStaking.sol";
import {MockToken} from "./mocks/MockToken.sol";

/// @dev Minimal concrete subclass exposing `KeyfleetManifest` constants for pin-parity assertions.
contract ManifestPinsProbe is KeyfleetManifest {}

contract DeployInfluencerFactoryTest is Test {
    address private constant EXPECTED_BASE_FACTORY = 0x63F298495a3eBdD5A1DEC757cD16dd6E50640505;
    bytes32 private constant EXPECTED_SALT = 0x1992de8ab239d148d1b6514602f517fd98f6b8d0a6fb931db12456a4e4b96f30;
    bytes32 private constant EXPECTED_BASE_INITCODE_HASH =
        0xc1759073808630c741ba80472ec46496129262f6c7642ad38ae57d21f55c901f;

    DeployInfluencerFactory private deployer;
    ManifestPinsProbe private manifestPins;
    MockToken private usdc;
    MockRegentRevenueStaking private staking;

    function setUp() external {
        deployer = new DeployInfluencerFactory();
        manifestPins = new ManifestPinsProbe();
        usdc = new MockToken("USD Coin", "USDC");
        staking = new MockRegentRevenueStaking(IERC20(address(usdc)));
    }

    function testBasePinsMatchKeyfleetManifest() external view {
        assertEq(deployer.BASE_CHAIN_ID(), manifestPins.BASE_CHAIN_ID());
        assertEq(deployer.ANVIL_CHAIN_ID(), manifestPins.ANVIL_CHAIN_ID());
        assertEq(deployer.BASE_USDC(), manifestPins.BASE_USDC());
        assertEq(deployer.BASE_REGENT_REVENUE_STAKING(), manifestPins.BASE_REGENT_REVENUE_STAKING());
        assertEq(deployer.CREATE2_DEPLOYER(), 0x4e59b44847b379578588920cA78FbF26c0B4956C);
        assertEq(deployer.INFLUENCER_FACTORY_SALT(), EXPECTED_SALT);
    }

    function testPredictBaseFactoryMatchesEip1014AndCommittedArtifact() external view {
        bytes memory code = deployer.baseInitCode();
        bytes32 codeHash = keccak256(code);
        assertEq(codeHash, EXPECTED_BASE_INITCODE_HASH);

        address predicted = deployer.predictBaseFactory();
        assertEq(predicted, EXPECTED_BASE_FACTORY);

        bytes memory calldataPayload = deployer.baseCreate2Calldata();
        assertEq(calldataPayload.length, 32 + code.length);
        assertEq(keccak256(calldataPayload), keccak256(abi.encodePacked(EXPECTED_SALT, code)));

        string memory committedJson = vm.readFile("deployments/base.influencer-v2.json");
        assertEq(vm.parseJsonUint(committedJson, ".chainId"), 8453);
        assertEq(vm.parseJsonAddress(committedJson, ".usdc"), deployer.BASE_USDC());
        assertEq(vm.parseJsonAddress(committedJson, ".regentStaking"), deployer.BASE_REGENT_REVENUE_STAKING());
        assertEq(vm.parseJsonAddress(committedJson, ".create2Deployer"), deployer.CREATE2_DEPLOYER());
        assertEq(vm.parseJsonBytes32(committedJson, ".salt"), EXPECTED_SALT);
        assertEq(vm.parseJsonAddress(committedJson, ".predictedFactory"), predicted);
        assertEq(vm.parseJsonBytes32(committedJson, ".initCodeHash"), codeHash);
        assertEq(keccak256(vm.parseJsonBytes(committedJson, ".create2Calldata")), keccak256(calldataPayload));
    }

    function testDeployOnAnvilIsDeterministicAndIdempotent() external {
        vm.chainId(31_337);

        address predicted = deployer.predictFactory(IERC20(address(usdc)), IRegentRevenueStaking(address(staking)));
        assertEq(predicted.code.length, 0);

        KeyfleetInfluencerFactory first =
            deployer.deploy(IERC20(address(usdc)), IRegentRevenueStaking(address(staking)));
        assertEq(address(first), predicted);
        assertGt(predicted.code.length, 0);
        assertEq(address(first.USDC()), address(usdc));
        assertEq(address(first.REGENT_STAKING()), address(staking));

        // Second call must return the existing factory cleanly without reverting.
        KeyfleetInfluencerFactory second =
            deployer.deploy(IERC20(address(usdc)), IRegentRevenueStaking(address(staking)));
        assertEq(address(second), address(first));

        // Verify deployed factory can create a working default Influencer Fleet.
        KeyfleetInfluencer fleet = first.createDefaultInfluencerFleet(
            KeyfleetInfluencer.Profile({name: "Alpha Fleet", description: "Unit test fleet", imageLink: ""}),
            "alpha-personal"
        );
        assertTrue(first.isInfluencerFleet(address(fleet)));
        assertEq(first.fleetCount(), 1);
        assertEq(fleet.creator(), address(this));
        assertEq(fleet.BASE_PRICE(), first.DEFAULT_BASE_PRICE());
        assertEq(fleet.QUAD_SLOPE(), first.DEFAULT_QUAD_SLOPE());
    }

    function testDeployBaseOnSimulatedBaseChainWithPinnedCode() external {
        vm.chainId(8453);

        // Place valid 6-decimal USDC and staking bytecode at Base's pinned addresses locally.
        vm.etch(deployer.BASE_USDC(), address(usdc).code);
        vm.etch(deployer.BASE_REGENT_REVENUE_STAKING(), address(staking).code);

        address predicted = deployer.predictBaseFactory();
        assertEq(predicted, EXPECTED_BASE_FACTORY);
        assertEq(predicted.code.length, 0);

        KeyfleetInfluencerFactory first = deployer.deploy();
        assertEq(address(first), predicted);
        assertEq(address(first.USDC()), deployer.BASE_USDC());
        assertEq(address(first.REGENT_STAKING()), deployer.BASE_REGENT_REVENUE_STAKING());

        // Idempotent second call on Base chain id.
        KeyfleetInfluencerFactory second = deployer.deploy();
        assertEq(address(second), predicted);
    }

    function testDeployBaseViaRawCreate2CalldataMatchesScript() external {
        vm.chainId(8453);
        vm.etch(deployer.BASE_USDC(), address(usdc).code);
        vm.etch(deployer.BASE_REGENT_REVENUE_STAKING(), address(staking).code);

        // Simulate a browser wallet sending raw `salt ++ initCode` to Arachnid CREATE2 proxy.
        (bool ok, bytes memory ret) = deployer.CREATE2_DEPLOYER().call(deployer.baseCreate2Calldata());
        assertTrue(ok);
        assertEq(ret.length, 20);
        assertEq(address(bytes20(ret)), EXPECTED_BASE_FACTORY);

        // Subsequent script deploy() must recognize the browser-deployed factory idempotently.
        KeyfleetInfluencerFactory existing = deployer.deploy();
        assertEq(address(existing), EXPECTED_BASE_FACTORY);
    }

    function testDeployRevertsOnWrongChain() external {
        vm.chainId(1);
        vm.expectRevert(abi.encodeWithSelector(DeployInfluencerFactory.WrongChain.selector, 8453, 1));
        deployer.deploy();

        vm.expectRevert(abi.encodeWithSelector(DeployInfluencerFactory.UnsupportedChain.selector, 1));
        deployer.deploy(IERC20(address(usdc)), IRegentRevenueStaking(address(staking)));
    }

    function testDeployWithExplicitArgsRejectsNonBasePinsOnBase() external {
        vm.chainId(8453);
        address baseUsdc = deployer.BASE_USDC();
        address baseStaking = deployer.BASE_REGENT_REVENUE_STAKING();

        vm.expectRevert(abi.encodeWithSelector(DeployInfluencerFactory.NotBasePin.selector, "usdc"));
        deployer.deploy(IERC20(address(usdc)), IRegentRevenueStaking(baseStaking));

        vm.expectRevert(abi.encodeWithSelector(DeployInfluencerFactory.NotBasePin.selector, "regentStaking"));
        deployer.deploy(IERC20(baseUsdc), IRegentRevenueStaking(address(staking)));
    }

    function testDeployRevertsIfCreate2ProxyMissing() external {
        vm.chainId(31_337);
        address create2Proxy = deployer.CREATE2_DEPLOYER();
        vm.etch(create2Proxy, "");

        vm.expectRevert(abi.encodeWithSelector(DeployInfluencerFactory.Create2DeployerMissing.selector, create2Proxy));
        deployer.deploy(IERC20(address(usdc)), IRegentRevenueStaking(address(staking)));
    }
}
