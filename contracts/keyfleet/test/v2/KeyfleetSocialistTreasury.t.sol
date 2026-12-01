// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {KeyfleetDeployer, KeyfleetManagerDeployer, KeyfleetRewardsDeployer} from "../../src/KeyfleetDeployers.sol";
import {KeyfleetFactory} from "../../src/KeyfleetFactory.sol";
import {KeyfleetKeys} from "../../src/KeyfleetKeys.sol";
import {KeyfleetManager} from "../../src/KeyfleetManager.sol";
import {KeyfleetPresets} from "../../src/KeyfleetPresets.sol";
import {KeyfleetRegentBuyer} from "../../src/KeyfleetRegentBuyer.sol";
import {KeyfleetRewards} from "../../src/KeyfleetRewards.sol";
import {KeyfleetShards} from "../../src/KeyfleetShards.sol";
import {KeyfleetTreasury} from "../../src/KeyfleetTreasury.sol";
import {KeyfleetVotes} from "../../src/KeyfleetVotes.sol";
import {IKeyfleetFactory, KeyfleetWiring} from "../../src/KeyfleetWiring.sol";
import {IRegentLBPStrategyV2} from "../../src/interfaces/IRegentLBPStrategyV2.sol";
import {IRegentsAutolaunchFactoryV2} from "../../src/interfaces/IRegentsAutolaunchFactoryV2.sol";
import {V4PoolKey} from "../../src/interfaces/IUniswapV4PoolManager.sol";
import {IVRFCoordinatorV2Plus} from "../../src/vendor/chainlink/interfaces/IVRFCoordinatorV2Plus.sol";
import {KeyfleetNoGovernanceVotes} from "../../src/v2/KeyfleetNoGovernanceVotes.sol";
import {
    KeyfleetNoGovernanceVotesDeployer,
    KeyfleetSocialistTreasuryDeployer
} from "../../src/v2/KeyfleetSocialistDeployers.sol";
import {KeyfleetSocialistTreasury} from "../../src/v2/KeyfleetSocialistTreasury.sol";
import {MockAutolaunchFactory, MockLaunchToken} from "./mocks/MockAutolaunchFactory.sol";
import {MockClubPass} from "./mocks/MockClubPass.sol";
import {MockPoolManager} from "./mocks/MockPoolManager.sol";
import {MockRegent} from "./mocks/MockRegent.sol";
import {MockRegentRevenueStaking} from "./mocks/MockRegentRevenueStaking.sol";
import {MockToken} from "./mocks/MockToken.sol";
import {MockUniswapV3Pool} from "./mocks/MockUniswapV3Pool.sol";
import {MockVRFCoordinatorV2Plus} from "./mocks/MockVRFCoordinatorV2Plus.sol";
import {MockWeth} from "./mocks/MockWeth.sol";

/// @dev Adversarial ERC-20 that can revert on transfer or burn all forwarded gas.
contract AdversarialLaunchToken is ERC20 {
    bool public refusing;
    bool public burning;

    constructor() ERC20("Adversarial", "ADV") {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

    function setRefusing(bool value) external {
        refusing = value;
    }

    function setBurning(bool value) external {
        burning = value;
    }

    function _update(address from, address to, uint256 value) internal override {
        require(!refusing, "TRANSFER_REFUSED");
        if (burning) {
            while (true) {}
        }
        super._update(from, to, value);
    }
}

/// @dev ERC-20 that burns a 10% fee on transfers to a designated target (simulating fee-on-transfer).
contract FeeOnTransferLaunchToken is ERC20 {
    address public taxedRecipient;

    constructor() ERC20("TaxToken", "TAX") {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

    function setTaxedRecipient(address recipient) external {
        taxedRecipient = recipient;
    }

    function _update(address from, address to, uint256 value) internal override {
        if (from != address(0) && to == taxedRecipient && value > 0) {
            uint256 fee = value / 10;
            if (fee > 0) {
                super._update(from, address(0), fee);
                value -= fee;
            }
        }
        super._update(from, to, value);
    }
}

/// @dev ERC-20 that attempts to reenter the treasury and rewards ledger inside `transfer`.
contract ReentrantLaunchToken is ERC20 {
    KeyfleetSocialistTreasury public targetTreasury;
    KeyfleetRewards public targetRewards;
    bool public armed;
    bool public reenterSplitBlocked;
    bool public reenterBindBlocked;
    bool public reenterRewardsBlocked;

    constructor() ERC20("Reentrant", "REENT") {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

    function arm(KeyfleetSocialistTreasury treasury_, KeyfleetRewards rewards_) external {
        targetTreasury = treasury_;
        targetRewards = rewards_;
        armed = true;
    }

    function _update(address from, address to, uint256 value) internal override {
        super._update(from, to, value);
        if (armed && to == address(targetRewards)) {
            armed = false;
            (bool okSplit,) = address(targetTreasury).call(abi.encodeCall(KeyfleetSocialistTreasury.runDailySplit, ()));
            reenterSplitBlocked = !okSplit;

            (bool okBind,) =
                address(targetTreasury).call(abi.encodeCall(KeyfleetSocialistTreasury.bindLaunchToken, (999)));
            reenterBindBlocked = !okBind;

            (bool okRewards,) =
                address(targetRewards).call(abi.encodeCall(KeyfleetRewards.fundSplit, (address(this), 1, 1)));
            reenterRewardsBlocked = !okRewards;
        }
    }
}

/// @dev Minimal Autolaunch factory double allowing tests to register arbitrary subject tokens.
contract CustomAutolaunchFactory is IRegentsAutolaunchFactoryV2 {
    mapping(uint256 => Launch) private _launches;
    mapping(address => IRegentLBPStrategyV2.Distribution) private _distributions;
    uint256 public nextId = 1;

    function register(address launcher, address subject, address auction, address treasury, bool graduated)
        external
        returns (uint256 id)
    {
        id = nextId++;
        _launches[id] =
            Launch({launcher: launcher, subject: subject, auction: auction, escrow: address(0), treasury: treasury});
        _distributions[auction].lifecycle =
            graduated ? IRegentLBPStrategyV2.Lifecycle.Graduated : IRegentLBPStrategyV2.Lifecycle.Active;
    }

    function launch(LaunchParams calldata) external pure returns (uint256, address, address, address) {
        revert("unused");
    }

    function launches(uint256 id) external view returns (Launch memory) {
        return _launches[id];
    }

    function strategy() external view returns (IRegentLBPStrategyV2) {
        return IRegentLBPStrategyV2(address(this));
    }

    function distribution(address auction) external view returns (IRegentLBPStrategyV2.Distribution memory) {
        return _distributions[auction];
    }
}

/// @dev Wallet that refuses native ETH transfers to verify pull-over-push claim isolation.
contract RejectEthWallet {
    function claim(KeyfleetRewards rewards, uint256[] calldata tokenIds, address[] calldata assets)
        external
        returns (uint256[] memory)
    {
        return rewards.claim(tokenIds, assets);
    }

    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return this.onERC721Received.selector;
    }

    receive() external payable {
        revert("NO_ETH");
    }
}

/// @notice Comprehensive unit & fuzz tests for Classic v2 Socialist Bleed contracts:
/// `KeyfleetSocialistTreasury`, `KeyfleetNoGovernanceVotes`, and `KeyfleetSocialistDeployers`.
contract KeyfleetSocialistTreasuryTest is Test {
    address private constant NATIVE = address(0);
    uint256 private constant WETH_PER_USDC = 4e8 * 1e18;
    uint256 private constant USDC_PER_WETH = 1e18 / 4e8;
    uint256 private constant REGENT_PER_WETH = 2500e18;
    uint256 private constant WETH_PER_REGENT = 1e18 / 2500;
    uint24 private constant DYNAMIC_FEE = 0x800000;
    int24 private constant TICK_SPACING = 200;
    uint256 private constant DECK_SIZE = 1000;

    MockToken internal usdc;
    MockWeth internal weth;
    MockRegent internal regent;
    MockUniswapV3Pool internal v3Pool;
    MockPoolManager internal poolManager;
    MockVRFCoordinatorV2Plus internal vrf;
    uint256 internal vrfSubscription;
    MockRegentRevenueStaking internal staking;
    MockAutolaunchFactory internal autolaunch;
    MockClubPass internal clubPass;

    KeyfleetFactory internal factory;
    KeyfleetKeys internal keys;
    KeyfleetShards internal shards;
    KeyfleetRegentBuyer internal regentBuyer;
    KeyfleetSocialistTreasuryDeployer internal treasuryDeployer;
    KeyfleetNoGovernanceVotesDeployer internal votesDeployer;

    KeyfleetManager internal fleet;
    KeyfleetSocialistTreasury internal treasury;
    KeyfleetNoGovernanceVotes internal votes;
    KeyfleetRewards internal rewards;

    address internal safe = makeAddr("safe");
    address internal keeper = makeAddr("keeper");
    address internal buyer = makeAddr("buyer");
    address internal runner = makeAddr("runner");
    address internal agent = makeAddr("agent");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    address internal charlie = makeAddr("charlie");

    uint256 internal startTs;

    event DailySplitRun(uint256 daysApplied, uint256 keys, uint256 bps, uint64 newLastRunAt);
    event SplitAllocated(address indexed asset, uint256 balance, uint256 perKey, uint256 keys);
    event SplitSkipped(address indexed asset, uint256 balance);
    event SplitTransferFailed(address indexed asset, uint256 amount);
    event LaunchTokenBound(uint256 indexed launchId, address indexed token);

    function setUp() public {
        vm.warp(1_000_000);
        startTs = block.timestamp;
        _deploySystem(IRegentsAutolaunchFactoryV2(address(new MockAutolaunchFactory())));
        autolaunch = MockAutolaunchFactory(address(factory.AUTOLAUNCH()));
        _createFoundingFleetsAndOpenClassic();
    }

    function _deploySystem(IRegentsAutolaunchFactoryV2 autolaunch_) internal {
        usdc = new MockToken("USD Coin", "USDC");
        weth = new MockWeth();
        regent = new MockRegent();
        v3Pool = new MockUniswapV3Pool(address(usdc), address(weth), WETH_PER_USDC, USDC_PER_WETH);
        poolManager = new MockPoolManager(address(weth), REGENT_PER_WETH, WETH_PER_REGENT);
        weth.mint(address(v3Pool), 1e36);
        regent.mint(address(poolManager), 1e45);
        vrf = new MockVRFCoordinatorV2Plus();
        vrfSubscription = vrf.createSubscription();
        staking = new MockRegentRevenueStaking(usdc);
        clubPass = new MockClubPass();

        IKeyfleetFactory predicted =
            IKeyfleetFactory(vm.computeCreateAddress(address(this), vm.getNonce(address(this)) + 4));
        KeyfleetDeployer managerDeployer = new KeyfleetManagerDeployer(predicted);
        votesDeployer = new KeyfleetNoGovernanceVotesDeployer(predicted);
        treasuryDeployer = new KeyfleetSocialistTreasuryDeployer(predicted);
        KeyfleetDeployer rewardsDeployer = new KeyfleetRewardsDeployer(predicted);

        factory = new KeyfleetFactory(
            KeyfleetFactory.Config({
                safe: safe,
                keeper: keeper,
                staking: staking,
                autolaunch: autolaunch_,
                clubPass: clubPass,
                collection: KeyfleetKeys.Collection({
                    name: "Keyfleet Socialist",
                    symbol: "KEYFLEET",
                    baseTokenURI: "https://keyfleet.ai/keys/",
                    contractURI: "https://keyfleet.ai/collection.json"
                }),
                randomness: KeyfleetKeys.Randomness({
                    coordinator: IVRFCoordinatorV2Plus(address(vrf)),
                    subscriptionId: vrfSubscription,
                    keyHash: keccak256("key hash")
                }),
                traitTableHash: keccak256("trait table"),
                route: KeyfleetRegentBuyer.Route({
                    usdc: address(usdc),
                    weth: address(weth),
                    regent: address(regent),
                    v3Pool: address(v3Pool),
                    poolManager: address(poolManager),
                    v4Pool: V4PoolKey({
                        currency0: address(weth),
                        currency1: address(regent),
                        fee: DYNAMIC_FEE,
                        tickSpacing: TICK_SPACING,
                        hooks: address(0)
                    })
                }),
                managerDeployer: managerDeployer,
                votesDeployer: votesDeployer,
                treasuryDeployer: treasuryDeployer,
                rewardsDeployer: rewardsDeployer
            })
        );

        keys = factory.KEYS();
        shards = factory.SHARDS();
        regentBuyer = factory.REGENT_BUYER();
        vrf.addConsumer(vrfSubscription, address(keys));
    }

    function _createFoundingFleetsAndOpenClassic() internal {
        for (uint256 id = 1; id <= keys.FOUNDING_FLEETS(); ++id) {
            KeyfleetPresets.Preset preset = keys.foundingPreset(id);
            uint256 deckSize = preset == KeyfleetPresets.Preset.RegentsClub ? KeyfleetPresets.CLUB_SUPPLY : DECK_SIZE;
            vm.prank(safe);
            factory.createFoundingFleet(
                preset,
                keccak256(abi.encode("deck", id)),
                deckSize,
                KeyfleetManager.Profile({
                    name: "Classic Socialist Fleet",
                    description: "Governance-free 1% daily bleed.",
                    imageLink: "https://media.regents.sh/ipfs/classic-v2"
                })
            );
        }
        // Advance to phase 3 so Classic (fleet 1) sales are open.
        for (uint256 p = 0; p < 3; ++p) {
            vm.prank(safe);
            keys.advancePhase(uint64(block.timestamp + 1));
            vm.warp(block.timestamp + 1);
        }

        fleet = KeyfleetManager(keys.managerOf(1));
        treasury = KeyfleetSocialistTreasury(payable(address(fleet.TREASURY())));
        votes = KeyfleetNoGovernanceVotes(address(fleet.VOTES()));
        rewards = fleet.REWARDS();
    }

    function _buyKey(KeyfleetManager targetFleet, address to) internal returns (uint256 tokenId) {
        uint256 price = targetFleet.nextPrice();
        usdc.mint(buyer, price);
        vm.startPrank(buyer);
        usdc.approve(address(targetFleet), price);
        tokenId = targetFleet.purchase(to, price, block.timestamp, new bytes32[](0));
        vm.stopPrank();
    }

    function _fundTreasury(uint256 ethAmount, uint256 regentAmount, uint256 usdcAmount) internal {
        if (ethAmount > 0) vm.deal(address(treasury), address(treasury).balance + ethAmount);
        if (regentAmount > 0) regent.mint(address(treasury), regentAmount);
        if (usdcAmount > 0) usdc.mint(address(treasury), usdcAmount);
    }

    function _launchAndBindExternal(address launcher) internal returns (uint256 id, MockLaunchToken token) {
        vm.prank(launcher);
        (uint256 lid, address subject,,) = autolaunch.launch(
            IRegentsAutolaunchFactoryV2.LaunchParams({
                name: "Fleet Token",
                symbol: "FLT",
                description: "Launched for socialist fleet",
                website: "https://keyfleet.ai",
                image: "https://keyfleet.ai/flt.png",
                treasury: address(treasury)
            })
        );
        autolaunch.graduate(lid);
        vm.prank(runner);
        treasury.bindLaunchToken(lid);
        return (lid, MockLaunchToken(subject));
    }

    // --- 1. Factory Wiring & Protocol Share Tests ------------------------

    function test_factoryDeploymentWiringAndConstants() public view {
        (address predManager, address predVotes, address predTreasury, address predRewards) = factory.predict(1);
        assertEq(address(fleet), predManager);
        assertEq(address(votes), predVotes);
        assertEq(address(treasury), predTreasury);
        assertEq(address(rewards), predRewards);

        assertEq(address(treasury.MANAGER()), address(fleet));
        assertEq(address(treasury.REWARDS()), address(rewards));
        assertEq(address(treasury.USDC()), address(usdc));
        assertEq(address(treasury.REGENT()), address(regent));
        assertEq(address(treasury.REGENT_STAKING()), address(staking));
        assertEq(address(treasury.AUTOLAUNCH()), address(autolaunch));

        assertEq(treasury.DAILY_BLEED_BPS(), 100);
        assertEq(treasury.BPS_DENOMINATOR(), 10_000);
        assertEq(treasury.SPLIT_INTERVAL(), 1 days);
        assertEq(treasury.MAX_CATCHUP_DAYS(), 365);
        assertEq(treasury.RAY(), 1e27);
        assertEq(treasury.DAILY_RETENTION_RAY(), 990_000_000_000_000_000_000_000_000);
        assertFalse(treasury.splitInProgress());

        address[] memory assets = treasury.splitAssets();
        assertEq(assets.length, 3);
        assertEq(assets[0], NATIVE);
        assertEq(assets[1], address(regent));
        assertEq(assets[2], address(usdc));

        assertEq(votes.FLEET_ID(), 1);
        assertEq(address(votes.MANAGER()), address(fleet));
        assertEq(address(votes.KEYS()), address(keys));
        assertEq(votes.TREASURY(), address(treasury));
        assertEq(votes.KEY_MATURITY(), 2 days);
        assertEq(votes.proposalCount(), 0);
        assertTrue(votes.governanceDisabled());
    }

    function test_openFleetCreationInPhase4UsesSocialistContracts() public {
        vm.prank(safe);
        keys.advancePhase(uint64(block.timestamp + 1));
        vm.warp(block.timestamp + 1);

        uint256 startPrice = 25e6;
        usdc.mint(alice, startPrice);
        vm.startPrank(alice);
        usdc.approve(address(factory), startPrice);
        (uint256 fleetId, uint256 tokenId) = factory.createFleet(
            KeyfleetFactory.FleetTerms({
                preset: KeyfleetPresets.Preset.FleetTechClassic,
                startPrice: startPrice,
                accelerantStepPercent: 0,
                profile: KeyfleetManager.Profile({
                    name: "Open Socialist Fleet",
                    description: "Created permissionlessly in phase 4",
                    imageLink: "https://keyfleet.ai/open"
                }),
                requirements: KeyfleetManager.Requirements({
                    merkleRoot: bytes32(0), nft: address(0), token: address(0), tokenMin: 0
                }),
                deadline: block.timestamp
            })
        );
        vm.stopPrank();

        KeyfleetManager openFleet = KeyfleetManager(keys.managerOf(fleetId));
        KeyfleetSocialistTreasury openTreasury = KeyfleetSocialistTreasury(payable(address(openFleet.TREASURY())));
        KeyfleetNoGovernanceVotes openVotes = KeyfleetNoGovernanceVotes(address(openFleet.VOTES()));

        assertEq(keys.ownerOf(tokenId), alice);
        assertTrue(openVotes.governanceDisabled());
        assertEq(openTreasury.DAILY_BLEED_BPS(), 100);
        assertEq(openVotes.maturesAt(tokenId), uint64(block.timestamp + 2 days));
    }

    function test_cannotDeployOutsideFactoryOrCallDeployersDirectly() public {
        vm.expectRevert(abi.encodeWithSelector(KeyfleetDeployer.OnlyFactory.selector, alice));
        vm.prank(alice);
        treasuryDeployer.deploy(99);

        vm.expectRevert(abi.encodeWithSelector(KeyfleetDeployer.OnlyFactory.selector, alice));
        vm.prank(alice);
        votesDeployer.deploy(99);

        // Constructing directly outside factory wiring fails on IKeyfleetDeployer(msg.sender).FACTORY().
        vm.expectRevert();
        new KeyfleetSocialistTreasury();

        vm.expectRevert();
        new KeyfleetNoGovernanceVotes();
    }

    function test_protocolShareDepositsToRegentStakingAndPausedStakingDoesNotBlockBleed() public {
        _buyKey(fleet, alice);
        uint256 owed = fleet.protocolShareOwed();
        assertGt(owed, 0);

        // Non-manager cannot call depositProtocolShare.
        vm.expectRevert(KeyfleetSocialistTreasury.OnlyManager.selector);
        vm.prank(alice);
        treasury.depositProtocolShare(owed);

        // Manager calling with zero reverts ZeroAmount.
        vm.expectRevert(KeyfleetSocialistTreasury.ZeroAmount.selector);
        vm.prank(address(fleet));
        treasury.depositProtocolShare(0);

        // Normal deposit routes through treasury into staking with exact zero leftover allowance.
        uint256 stakingBefore = usdc.balanceOf(address(staking));
        vm.prank(runner);
        uint256 sent = fleet.sendProtocolShare();
        assertEq(sent, owed);
        assertEq(fleet.protocolShareOwed(), 0);
        assertEq(usdc.balanceOf(address(staking)), stakingBefore + owed);
        assertEq(usdc.allowance(address(treasury), address(staking)), 0);

        // Buy another key, pause staking -> sendProtocolShare reverts while daily bleed still succeeds.
        _buyKey(fleet, bob);
        staking.setPaused(true);
        vm.expectRevert("PAUSED");
        fleet.sendProtocolShare();
        assertGt(fleet.protocolShareOwed(), 0);

        _fundTreasury(1 ether, 100e18, 100e6);
        vm.warp(treasury.nextRunAt());
        vm.prank(runner);
        treasury.runDailySplit();
        assertGt(rewards.splitIndex(NATIVE), 0);
    }

    function test_regentBuyerConvertsPrimaryPurchaseCapitalIntoSocialistTreasury() public {
        _buyKey(fleet, alice);
        uint256 pending = fleet.pendingConversion();
        assertGt(pending, 0);
        assertEq(regent.balanceOf(address(treasury)), 0);

        regentBuyer.convert(regentBuyer.PIECE_USDC());
        uint256 regentReceived = regent.balanceOf(address(treasury));
        assertGt(regentReceived, 0);

        vm.warp(treasury.nextRunAt());
        vm.prank(runner);
        treasury.runDailySplit();

        uint256 expectedPerKey = Math.mulDiv(regentReceived, 100, 10_000);
        assertEq(rewards.splitIndex(address(regent)), expectedPerKey);
    }

    // --- 2. Complete Removal of Treasury Governance ----------------------

    function test_allGovernanceVectorsDisabledOnVotesAndAbsentOnTreasury() public {
        uint256 tokenId = _buyKey(fleet, alice);
        vm.warp(block.timestamp + 2 days);

        KeyfleetTreasury.Call[] memory emptyCalls = new KeyfleetTreasury.Call[](0);
        uint256[] memory tokenIds = new uint256[](1);
        tokenIds[0] = tokenId;

        KeyfleetVotes v1Votes = KeyfleetVotes(address(votes));

        vm.expectRevert(KeyfleetNoGovernanceVotes.GovernanceDisabled.selector);
        v1Votes.propose(tokenId, bytes32(0), emptyCalls);

        vm.expectRevert(KeyfleetNoGovernanceVotes.GovernanceDisabled.selector);
        v1Votes.castBallot(1, tokenIds, KeyfleetVotes.Choice.Yes);

        vm.expectRevert(KeyfleetNoGovernanceVotes.GovernanceDisabled.selector);
        v1Votes.castBallotBySig(1, tokenIds, KeyfleetVotes.Choice.Yes, alice, block.timestamp + 100, "");

        vm.expectRevert(KeyfleetNoGovernanceVotes.GovernanceDisabled.selector);
        v1Votes.cancel(1);

        vm.expectRevert(KeyfleetNoGovernanceVotes.GovernanceDisabled.selector);
        v1Votes.execute(1, emptyCalls);

        vm.expectRevert(KeyfleetNoGovernanceVotes.GovernanceDisabled.selector);
        v1Votes.setEditsRestricted(tokenId, true);

        vm.expectRevert(KeyfleetNoGovernanceVotes.GovernanceDisabled.selector);
        v1Votes.present(tokenIds);

        vm.expectRevert(KeyfleetNoGovernanceVotes.GovernanceDisabled.selector);
        v1Votes.presentBySig(tokenIds, alice, block.timestamp + 100, "");

        vm.expectRevert(KeyfleetNoGovernanceVotes.GovernanceDisabled.selector);
        v1Votes.sweepExpired(10);

        assertFalse(votes.editsRestricted(tokenId));
        assertEq(votes.proposalCount(), 0);

        // Manager hooks reject non-manager callers and foreign keys.
        vm.expectRevert(KeyfleetNoGovernanceVotes.OnlyManager.selector);
        vm.prank(alice);
        votes.enrollKey(tokenId);

        vm.expectRevert(KeyfleetNoGovernanceVotes.OnlyManager.selector);
        vm.prank(alice);
        votes.onKeyMoved(tokenId);

        uint256 foreignId = keys.tokenIdOf(2, 1);
        vm.expectRevert(abi.encodeWithSelector(KeyfleetNoGovernanceVotes.ForeignKey.selector, foreignId));
        vm.prank(address(fleet));
        votes.enrollKey(foreignId);

        vm.expectRevert(abi.encodeWithSelector(KeyfleetNoGovernanceVotes.ForeignKey.selector, foreignId));
        votes.maturesAt(foreignId);

        uint256 unmintedId = keys.tokenIdOf(1, 999);
        vm.expectRevert(abi.encodeWithSelector(KeyfleetNoGovernanceVotes.KeyNotMinted.selector, unmintedId));
        votes.maturesAt(unmintedId);

        // Every removed v1 treasury governance selector fails on KeyfleetSocialistTreasury.
        bytes[10] memory removedCalls = [
            abi.encodeCall(KeyfleetTreasury.executeBatch, (emptyCalls)),
            abi.encodeCall(KeyfleetTreasury.pay, (NATIVE, alice, 1000)),
            abi.encodeCall(KeyfleetTreasury.advance, (1, alice, NATIVE, 1000, bytes32(0))),
            abi.encodeCall(KeyfleetTreasury.returnAdvance, (1, 0)),
            abi.encodeCall(KeyfleetTreasury.runVotedSplit, ()),
            abi.encodeCall(KeyfleetTreasury.setDailySplitBps, (50)),
            abi.encodeCall(KeyfleetTreasury.admitOusd, (usdc)),
            abi.encodeCall(KeyfleetTreasury.approveLitCreateWallet, (block.timestamp)),
            abi.encodeCall(KeyfleetTreasury.revokeLitCreateWallet, (block.timestamp)),
            abi.encodeCall(KeyfleetTreasury.isValidSignature, (bytes32(uint256(1)), ""))
        ];
        for (uint256 i = 0; i < removedCalls.length; ++i) {
            (bool ok,) = address(treasury).call(removedCalls[i]);
            assertFalse(ok, "removed governance selector must fail");
        }

        // Direct funding of REWARDS outside runDailySplit reverts.
        vm.expectRevert(KeyfleetRewards.OnlyTreasury.selector);
        vm.prank(alice);
        rewards.fundSplit(address(usdc), 1, 1);

        vm.expectRevert(KeyfleetRewards.NotSplitting.selector);
        vm.prank(address(treasury));
        rewards.fundSplit(address(usdc), 1, 1);
    }

    // --- 3. Maturity Clock & Zero Mature Keys Guard ----------------------

    function test_beforeFirstMintAndBeforeMaturityRevertsSplitNotDue() public {
        assertEq(treasury.anchorTimestamp(), 0);
        assertEq(treasury.nextRunAt(), 0);
        assertEq(treasury.pendingDays(), 0);

        vm.expectRevert(abi.encodeWithSelector(KeyfleetSocialistTreasury.SplitNotDue.selector, 0));
        treasury.runDailySplit();

        uint256 mintTs = block.timestamp;
        _buyKey(fleet, alice);

        uint256 expectedAnchor = mintTs + 2 days;
        uint256 expectedNextRun = expectedAnchor + 1 days;
        assertEq(treasury.anchorTimestamp(), expectedAnchor);
        assertEq(treasury.nextRunAt(), expectedNextRun);
        assertEq(treasury.pendingDays(), 0);

        // During maturity window (Day +1) and exact maturity moment (Day +2), split is not due yet.
        vm.warp(mintTs + 1 days);
        assertEq(fleet.matureKeys(), 0);
        vm.expectRevert(abi.encodeWithSelector(KeyfleetSocialistTreasury.SplitNotDue.selector, expectedNextRun));
        treasury.runDailySplit();

        vm.warp(mintTs + 2 days);
        assertEq(fleet.matureKeys(), 1);
        vm.expectRevert(abi.encodeWithSelector(KeyfleetSocialistTreasury.SplitNotDue.selector, expectedNextRun));
        treasury.runDailySplit();

        vm.warp(expectedNextRun - 1);
        vm.expectRevert(abi.encodeWithSelector(KeyfleetSocialistTreasury.SplitNotDue.selector, expectedNextRun));
        treasury.runDailySplit();
        assertEq(treasury.lastRunAt(), 0);

        // Exact Day 1 boundary (firstMintAt + 2d + 1d = firstMintAt + 3d) succeeds.
        vm.warp(expectedNextRun);
        assertEq(treasury.pendingDays(), 1);
        _fundTreasury(1 ether, 0, 0);
        treasury.runDailySplit();
        assertEq(treasury.lastRunAt(), uint64(expectedNextRun));
        assertEq(treasury.nextRunAt(), expectedNextRun + 1 days);
    }

    function test_revertsNoMatureKeysWithoutAdvancingLastRunAt() public {
        _buyKey(fleet, alice);
        vm.warp(treasury.nextRunAt());
        assertEq(treasury.lastRunAt(), 0);

        // Defensive invariant check: if matureKeys() ever returns 0, revert without burning days.
        vm.mockCall(address(fleet), abi.encodeCall(KeyfleetManager.matureKeys, ()), abi.encode(uint256(0)));
        vm.expectRevert(KeyfleetSocialistTreasury.NoMatureKeys.selector);
        treasury.runDailySplit();
        assertEq(treasury.lastRunAt(), 0);
        vm.clearMockedCalls();
    }

    // --- 4. Exact 1-Day 1% Bleed Across All 4 Assets ---------------------

    function test_singleDayExactOnePercentBleedAcrossAllFourAssetsNoFloor() public {
        address[5] memory holders = [alice, bob, charlie, makeAddr("dave"), makeAddr("eve")];
        uint256[5] memory tids;
        for (uint256 i = 0; i < 5; ++i) {
            tids[i] = _buyKey(fleet, holders[i]);
        }

        // Bind launch token permissionlessly after external agent launches & graduates it.
        (uint256 lid, MockLaunchToken launchTok) = _launchAndBindExternal(agent);
        assertEq(treasury.launchId(), lid);
        assertEq(address(treasury.launchToken()), address(launchTok));
        address[] memory assets = treasury.splitAssets();
        assertEq(assets.length, 4);
        assertEq(assets[3], address(launchTok));

        // Intentionally use sub-v1-threshold balances (0.001 ETH < 0.05 ETH, 10 USDC < 100 USDC,
        // 50 REGENT < 100 REGENT, 25 FLT < 100 FLT) to prove v1 minimum floors are completely gone!
        uint256[4] memory bals = [uint256(0.001 ether), uint256(50 ether), uint256(10e6), uint256(25 ether)];
        _fundTreasury(bals[0], bals[1], bals[2]);
        launchTok.mint(address(treasury), bals[3]);

        vm.warp(treasury.nextRunAt());
        vm.prank(runner);
        treasury.runDailySplit();

        uint256[4] memory expectedPerKey;
        for (uint256 a = 0; a < 4; ++a) {
            expectedPerKey[a] = Math.mulDiv(bals[a], 100, 10_000) / 5;
            assertGt(expectedPerKey[a], 0);
            assertEq(rewards.splitIndex(assets[a]), expectedPerKey[a]);
        }

        assertEq(address(treasury).balance, bals[0] - expectedPerKey[0] * 5);
        assertEq(regent.balanceOf(address(treasury)), bals[1] - expectedPerKey[1] * 5);
        assertEq(usdc.balanceOf(address(treasury)), bals[2] - expectedPerKey[2] * 5);
        assertEq(launchTok.balanceOf(address(treasury)), bals[3] - expectedPerKey[3] * 5);

        // Every holder claims exact equal share across all 4 assets.
        for (uint256 i = 0; i < 5; ++i) {
            uint256[] memory claimIds = new uint256[](1);
            claimIds[0] = tids[i];
            vm.prank(holders[i]);
            uint256[] memory paid = rewards.claim(claimIds, assets);
            for (uint256 a = 0; a < 4; ++a) {
                assertEq(paid[a], expectedPerKey[a]);
            }
            assertEq(holders[i].balance, expectedPerKey[0]);
            assertEq(regent.balanceOf(holders[i]), expectedPerKey[1]);
            assertEq(usdc.balanceOf(holders[i]), expectedPerKey[2]);
            assertEq(launchTok.balanceOf(holders[i]), expectedPerKey[3]);
        }

        // All rewards backed balances drop to zero after all 5 holders claim.
        for (uint256 a = 0; a < 4; ++a) {
            assertEq(rewards.backed(assets[a]), 0);
        }
    }

    function testFuzz_singleDayBleedMatchesExact100Bps(uint256 balance) public view {
        uint256 expected = Math.mulDiv(balance, 100, 10_000);
        assertEq(treasury.previewBleed(balance, 1), expected);
    }

    // --- 5. Multi-Day Catch-Up Math & Schedule Non-Drift -----------------

    function test_multiDayCatchUpMatchesSequentialDailyCompounding() public view {
        uint256[4] memory dayCounts = [uint256(2), uint256(7), uint256(30), uint256(100)];
        uint256 initial = 1_000_000_000e6; // 1B USDC

        for (uint256 i = 0; i < dayCounts.length; ++i) {
            uint256 d = dayCounts[i];
            uint256 closedBleed = treasury.previewBleed(initial, d);
            uint256 closedRemaining = initial - closedBleed;

            // Sequential exact integer daily 1% bleed (floor bleed each day).
            uint256 seqRemaining = initial;
            for (uint256 day = 0; day < d; ++day) {
                seqRemaining -= Math.mulDiv(seqRemaining, 100, 10_000);
            }

            // Closed-form with ceil retention vs sequential floor bleed differ by at most `d` atomic units
            // (sequential rounds bleed down by <1 unit per day, so sequential retains >= exact real 0.99^d,
            // while closed-form retains ceil(T0 * ceil(0.99^d * 1e27) / 1e27)).
            uint256 diff =
                closedRemaining > seqRemaining ? closedRemaining - seqRemaining : seqRemaining - closedRemaining;
            assertLe(diff, d, "closed-form must track sequential daily compounding within <= d atomic units");

            // Verify strict solvency: retained >= exact continuous 0.99^d * initial (checked via 1e27 lower bound).
            uint256 exactLowerScale = 1e27;
            for (uint256 day = 0; day < d; ++day) {
                exactLowerScale = Math.mulDiv(exactLowerScale, 9900, 10_000, Math.Rounding.Floor);
            }
            uint256 lowerRetained = Math.mulDiv(initial, exactLowerScale, 1e27, Math.Rounding.Floor);
            assertGe(closedRemaining, lowerRetained, "retained must never undershoot exact 0.99^d");
        }
    }

    function test_400DayCatchUpSplitsAcrossTwoBoundedCallsAndPreservesSubDayRemainder() public {
        _buyKey(fleet, alice);
        uint256 anchor = treasury.anchorTimestamp();
        uint256 initialUsdc = 10_000_000e6; // 10M USDC
        _fundTreasury(0, 0, initialUsdc);

        uint256 subDayOffset = 7 hours + 13 minutes + 42 seconds;
        vm.warp(anchor + 400 days + subDayOffset);
        assertEq(treasury.pendingDays(), 400);

        // Call 1: capped at MAX_CATCHUP_DAYS = 365.
        uint256 expectedBleed1 = treasury.previewBleed(initialUsdc, 365);
        vm.expectEmit(true, true, true, true, address(treasury));
        emit DailySplitRun(365, 1, 100, uint64(anchor + 365 days));
        vm.prank(runner);
        treasury.runDailySplit();

        assertEq(treasury.lastRunAt(), uint64(anchor + 365 days));
        assertEq(treasury.pendingDays(), 35);
        uint256 afterCall1 = usdc.balanceOf(address(treasury));
        assertEq(afterCall1, initialUsdc - expectedBleed1);

        // Call 2 in the SAME block: catches up remaining 35 days!
        uint256 expectedBleed2 = treasury.previewBleed(afterCall1, 35);
        vm.expectEmit(true, true, true, true, address(treasury));
        emit DailySplitRun(35, 1, 100, uint64(anchor + 400 days));
        vm.prank(runner);
        treasury.runDailySplit();

        assertEq(treasury.lastRunAt(), uint64(anchor + 400 days));
        assertEq(treasury.pendingDays(), 0);
        // Sub-day remainder (7h13m42s) preserved: nextRunAt is anchor + 401 days (NOT block.timestamp + 1 day)!
        assertEq(treasury.nextRunAt(), anchor + 401 days);

        // Call 3 in same block reverts SplitNotDue(anchor + 401 days).
        vm.expectRevert(abi.encodeWithSelector(KeyfleetSocialistTreasury.SplitNotDue.selector, anchor + 401 days));
        treasury.runDailySplit();

        // Combined 365 + 35 catch-up matches single 400-day formula within 2 atomic units of ceil rounding.
        uint256 remainingAfter400 = usdc.balanceOf(address(treasury));
        uint256 single400Remaining = initialUsdc - treasury.previewBleed(initialUsdc, 400);
        uint256 diff = remainingAfter400 > single400Remaining
            ? remainingAfter400 - single400Remaining
            : single400Remaining - remainingAfter400;
        assertLe(diff, 2, "365 + 35 catch-up must match 400-day closed form within 2 atomic units");
        assertEq(rewards.splitIndex(address(usdc)), expectedBleed1 + expectedBleed2);
        assertEq(usdc.balanceOf(address(treasury)) + usdc.balanceOf(address(rewards)), initialUsdc);
    }

    function test_keeperJitterNeverDriftsSchedule() public {
        _buyKey(fleet, alice);
        uint256 anchor = treasury.anchorTimestamp();
        _fundTreasury(10 ether, 0, 0);

        // Day 1 called 5 hours late.
        vm.warp(anchor + 1 days + 5 hours);
        treasury.runDailySplit();
        assertEq(treasury.lastRunAt(), uint64(anchor + 1 days));
        assertEq(treasury.nextRunAt(), anchor + 2 days);

        // Day 2 called 23 hours late (just 1 hour before Day 3).
        vm.warp(anchor + 2 days + 23 hours);
        treasury.runDailySplit();
        assertEq(treasury.lastRunAt(), uint64(anchor + 2 days));
        assertEq(treasury.nextRunAt(), anchor + 3 days);

        // Day 3 called right on time (1 hour later!).
        vm.warp(anchor + 3 days);
        treasury.runDailySplit();
        assertEq(treasury.lastRunAt(), uint64(anchor + 3 days));
        assertEq(treasury.nextRunAt(), anchor + 4 days);
    }

    function testFuzz_retainedScaleAndPreviewBleedSolvencyAndMonotonicity(uint256 balance, uint16 d1, uint16 d2)
        public
        view
    {
        uint256 daysA = bound(d1, 0, 2000);
        uint256 daysB = bound(d2, daysA, 2000);

        uint256 scaleA = treasury.retainedScale(daysA);
        uint256 scaleB = treasury.retainedScale(daysB);

        assertLe(scaleA, treasury.RAY());
        assertLe(scaleB, scaleA, "retainedScale must be monotonically non-increasing");

        uint256 bleedA = treasury.previewBleed(balance, daysA);
        uint256 bleedB = treasury.previewBleed(balance, daysB);

        assertLe(bleedA, balance, "bleed must never exceed balance");
        assertLe(bleedB, balance, "bleed must never exceed balance");
        assertGe(bleedB, bleedA, "bleed must be monotonically non-decreasing in days");
    }

    // --- 6. Late-Key Fairness, Transfers, Replenishment & Depletion ------

    function test_lateMaturingKeysNeverEarnPriorBleed() public {
        uint256 key1 = _buyKey(fleet, alice);
        uint256 anchor = treasury.anchorTimestamp(); // mint1 + 2d
        _fundTreasury(0, 0, 1_000_000e6);

        // Day 1: only key1 is mature.
        vm.warp(anchor + 1 days);
        treasury.runDailySplit();
        uint256 day1PerKey = rewards.splitIndex(address(usdc));
        assertEq(day1PerKey, 10_000e6);

        // Mint key2 right after Day 1; it won't mature until anchor + 3 days!
        uint256 key2 = _buyKey(fleet, bob);

        // Day 2: key2 is still immature (only 1 day old), so ONLY key1 earns Day 2!
        vm.warp(anchor + 2 days);
        assertEq(fleet.matureKeys(), 1);
        treasury.runDailySplit();
        uint256 day2PerKey = rewards.splitIndex(address(usdc)) - day1PerKey;
        assertEq(day2PerKey, 9_900e6);
        assertEq(rewards.accrued(address(usdc), key2), 0, "immature key2 must earn zero");

        // Day 3: key2 is NOW mature (2 days old), so key1 and key2 split Day 3 equally!
        vm.warp(anchor + 3 days);
        assertEq(fleet.matureKeys(), 2);
        uint256 balBeforeDay3 = usdc.balanceOf(address(treasury));
        treasury.runDailySplit();
        uint256 day3PerKey = Math.mulDiv(balBeforeDay3, 100, 10_000) / 2;

        assertEq(rewards.accrued(address(usdc), key1), day1PerKey + day2PerKey + day3PerKey);
        assertEq(rewards.accrued(address(usdc), key2), day3PerKey);

        // Both claim and receive exact amounts.
        address[] memory assets = new address[](1);
        assets[0] = address(usdc);

        uint256[] memory ids1 = new uint256[](1);
        ids1[0] = key1;
        vm.prank(alice);
        rewards.claim(ids1, assets);
        assertEq(usdc.balanceOf(alice), day1PerKey + day2PerKey + day3PerKey);

        uint256[] memory ids2 = new uint256[](1);
        ids2[0] = key2;
        vm.prank(bob);
        rewards.claim(ids2, assets);
        assertEq(usdc.balanceOf(bob), day3PerKey);
    }

    function test_keyTransferSettlesRewardsToOutgoingOwner() public {
        uint256 key1 = _buyKey(fleet, alice);
        uint256 anchor = treasury.anchorTimestamp();
        _fundTreasury(10 ether, 1_000 ether, 100_000e6);

        // Days 1 & 2 accrue while Alice owns key1.
        vm.warp(anchor + 1 days);
        treasury.runDailySplit();
        vm.warp(anchor + 2 days);
        treasury.runDailySplit();

        uint256 aliceExpectedEth = rewards.accrued(NATIVE, key1);
        uint256 aliceExpectedRegent = rewards.accrued(address(regent), key1);
        uint256 aliceExpectedUsdc = rewards.accrued(address(usdc), key1);
        assertGt(aliceExpectedEth, 0);

        // Alice transfers key1 to Bob -> KeyfleetKeys._update -> MANAGER.onKeyMoved -> REWARDS.settleKey + VOTES.onKeyMoved!
        vm.prank(alice);
        keys.transferFrom(alice, bob, key1);

        assertEq(keys.ownerOf(key1), bob);
        assertEq(rewards.credits(NATIVE, alice), aliceExpectedEth);
        assertEq(rewards.credits(address(regent), alice), aliceExpectedRegent);
        assertEq(rewards.credits(address(usdc), alice), aliceExpectedUsdc);
        assertEq(rewards.accrued(NATIVE, key1), 0);

        // Day 3 accrues to Bob.
        vm.warp(anchor + 3 days);
        treasury.runDailySplit();
        uint256 bobExpectedEth = rewards.accrued(NATIVE, key1);
        uint256 bobExpectedRegent = rewards.accrued(address(regent), key1);
        uint256 bobExpectedUsdc = rewards.accrued(address(usdc), key1);
        assertGt(bobExpectedEth, 0);

        address[] memory assets = treasury.splitAssets();

        // Former holder Alice claims with empty tokenIds array!
        vm.prank(alice);
        rewards.claim(new uint256[](0), assets);
        assertEq(alice.balance, aliceExpectedEth);
        assertEq(regent.balanceOf(alice), aliceExpectedRegent);
        assertEq(usdc.balanceOf(alice), aliceExpectedUsdc);

        // New holder Bob claims key1!
        uint256[] memory bobIds = new uint256[](1);
        bobIds[0] = key1;
        vm.prank(bob);
        rewards.claim(bobIds, assets);
        assertEq(bob.balance, bobExpectedEth);
        assertEq(regent.balanceOf(bob), bobExpectedRegent);
        assertEq(usdc.balanceOf(bob), bobExpectedUsdc);
    }

    function test_agentReplenishmentAndBleedToDepletion() public {
        for (uint256 i = 0; i < 5; ++i) {
            _buyKey(fleet, makeAddr(string.concat("holder", vm.toString(i))));
        }
        uint256 anchor = treasury.anchorTimestamp();

        // Start with just 1,000 atomic USDC (0.001 USDC — far below v1's 100 USDC floor).
        usdc.mint(address(treasury), 1_000);

        // Day 1: 1% of 1000 = 10 -> perKey = 2 -> allocated = 10 -> remaining = 990.
        vm.warp(anchor + 1 days);
        treasury.runDailySplit();
        assertEq(rewards.splitIndex(address(usdc)), 2);
        assertEq(usdc.balanceOf(address(treasury)), 990);

        // Day 2: 1% of 990 = 9 -> 9 / 5 = 1 -> allocated = 5 -> remaining = 985.
        vm.warp(anchor + 2 days);
        treasury.runDailySplit();
        assertEq(rewards.splitIndex(address(usdc)), 3);
        assertEq(usdc.balanceOf(address(treasury)), 985);

        // Warp 365 days at once to bleed down to sub-key dust!
        vm.warp(anchor + 367 days);
        treasury.runDailySplit();
        // Repeat another 365-day catch-up so balance reaches < 5 atomic units (depleted!).
        vm.warp(anchor + 732 days);
        treasury.runDailySplit();
        uint256 dust = usdc.balanceOf(address(treasury));
        assertLe(dust, 5, "treasury should bleed all the way down to depleted dust");
        assertEq(treasury.previewBleed(dust, 365) / 5, 0, "even 365-day bleed yields 0 per key at dust floor");

        // Next day with dust < keys emits SplitSkipped without reverting.
        uint256 indexBeforeDust = rewards.splitIndex(address(usdc));
        vm.warp(anchor + 733 days);
        vm.expectEmit(true, true, true, true, address(treasury));
        emit SplitSkipped(address(usdc), dust);
        treasury.runDailySplit();
        assertEq(rewards.splitIndex(address(usdc)), indexBeforeDust);

        // Agent replenishes treasury directly with fresh USDC & ETH -> bleeding immediately resumes!
        usdc.mint(agent, 50_000e6);
        vm.prank(agent);
        usdc.transfer(address(treasury), 50_000e6);
        vm.deal(agent, 5 ether);
        vm.prank(agent);
        (bool sentEth,) = address(treasury).call{value: 5 ether}("");
        assertTrue(sentEth);

        vm.warp(anchor + 734 days);
        treasury.runDailySplit();
        assertGt(rewards.splitIndex(address(usdc)), indexBeforeDust);
        assertEq(rewards.splitIndex(NATIVE), Math.mulDiv(5 ether, 100, 10_000) / 5);
    }

    // --- 7. bindLaunchToken Validation & Adversarial Token Defenses ------

    function test_bindLaunchTokenValidationGuards() public {
        // Non-existent launch id -> NotOwnLaunch.
        vm.expectRevert(abi.encodeWithSelector(KeyfleetSocialistTreasury.NotOwnLaunch.selector, 999));
        treasury.bindLaunchToken(999);

        // Launch naming a different treasury -> NotOwnLaunch.
        vm.prank(agent);
        (uint256 otherId,,,) = autolaunch.launch(
            IRegentsAutolaunchFactoryV2.LaunchParams({
                name: "Other",
                symbol: "OTH",
                description: "Wrong treasury",
                website: "https://example.com",
                image: "https://example.com/o.png",
                treasury: alice
            })
        );
        autolaunch.graduate(otherId);
        vm.expectRevert(abi.encodeWithSelector(KeyfleetSocialistTreasury.NotOwnLaunch.selector, otherId));
        treasury.bindLaunchToken(otherId);

        // Active (ungraduated) launch naming this treasury -> LaunchNotGraduated.
        vm.prank(agent);
        (uint256 activeId,,,) = autolaunch.launch(
            IRegentsAutolaunchFactoryV2.LaunchParams({
                name: "Pending",
                symbol: "PND",
                description: "Not graduated yet",
                website: "https://example.com",
                image: "https://example.com/p.png",
                treasury: address(treasury)
            })
        );
        vm.expectRevert(abi.encodeWithSelector(KeyfleetSocialistTreasury.LaunchNotGraduated.selector, activeId));
        treasury.bindLaunchToken(activeId);

        // Failed launch -> LaunchNotGraduated.
        autolaunch.fail(activeId);
        vm.expectRevert(abi.encodeWithSelector(KeyfleetSocialistTreasury.LaunchNotGraduated.selector, activeId));
        treasury.bindLaunchToken(activeId);

        // Valid graduated launch binds once; second bind reverts LaunchTokenAlreadyBound.
        (uint256 validId, MockLaunchToken tok) = _launchAndBindExternal(agent);
        assertEq(treasury.launchId(), validId);
        assertEq(address(treasury.launchToken()), address(tok));

        vm.expectRevert(KeyfleetSocialistTreasury.LaunchTokenAlreadyBound.selector);
        treasury.bindLaunchToken(validId);
    }

    function test_bindLaunchTokenRejectsZeroUsdcAndRegent() public {
        CustomAutolaunchFactory customAuto = new CustomAutolaunchFactory();
        _deploySystem(customAuto);
        _createFoundingFleetsAndOpenClassic();

        uint256 zeroId = customAuto.register(agent, address(0), address(0x1111), address(treasury), true);
        vm.expectRevert(abi.encodeWithSelector(KeyfleetSocialistTreasury.LaunchTokenInvalid.selector, address(0)));
        treasury.bindLaunchToken(zeroId);

        uint256 usdcId = customAuto.register(agent, address(usdc), address(0x2222), address(treasury), true);
        vm.expectRevert(abi.encodeWithSelector(KeyfleetSocialistTreasury.LaunchTokenInvalid.selector, address(usdc)));
        treasury.bindLaunchToken(usdcId);

        uint256 regentId = customAuto.register(agent, address(regent), address(0x3333), address(treasury), true);
        vm.expectRevert(abi.encodeWithSelector(KeyfleetSocialistTreasury.LaunchTokenInvalid.selector, address(regent)));
        treasury.bindLaunchToken(regentId);
    }

    function test_revertingLaunchTokenSkippedWithoutBrickingOtherAssets() public {
        CustomAutolaunchFactory customAuto = new CustomAutolaunchFactory();
        _deploySystem(customAuto);
        _createFoundingFleetsAndOpenClassic();
        _buyKey(fleet, alice);

        AdversarialLaunchToken badTok = new AdversarialLaunchToken();
        uint256 lid = customAuto.register(agent, address(badTok), address(0x4444), address(treasury), true);
        treasury.bindLaunchToken(lid);

        _fundTreasury(1 ether, 100 ether, 1_000e6);
        badTok.mint(address(treasury), 10_000 ether);
        badTok.setRefusing(true);

        vm.warp(treasury.nextRunAt());
        vm.expectEmit(true, true, true, true, address(treasury));
        emit SplitTransferFailed(address(badTok), 100 ether);
        treasury.runDailySplit();

        // ETH, REGENT, and USDC all succeeded despite badTok reverting!
        assertEq(rewards.splitIndex(NATIVE), 0.01 ether);
        assertEq(rewards.splitIndex(address(regent)), 1 ether);
        assertEq(rewards.splitIndex(address(usdc)), 10e6);
        assertEq(rewards.splitIndex(address(badTok)), 0);
    }

    function test_gasStarvationAttackRevertsSplitOutOfGas() public {
        CustomAutolaunchFactory customAuto = new CustomAutolaunchFactory();
        _deploySystem(customAuto);
        _createFoundingFleetsAndOpenClassic();
        _buyKey(fleet, alice);

        AdversarialLaunchToken gasBurner = new AdversarialLaunchToken();
        uint256 lid = customAuto.register(agent, address(gasBurner), address(0x5555), address(treasury), true);
        treasury.bindLaunchToken(lid);
        gasBurner.mint(address(treasury), 10_000 ether);
        gasBurner.setBurning(true);

        vm.warp(treasury.nextRunAt());
        vm.expectRevert(KeyfleetSocialistTreasury.SplitOutOfGas.selector);
        treasury.runDailySplit{gas: 600_000}();
    }

    function test_feeOnTransferLaunchTokenUsesActualRewardsDeltaForSolvency() public {
        CustomAutolaunchFactory customAuto = new CustomAutolaunchFactory();
        _deploySystem(customAuto);
        _createFoundingFleetsAndOpenClassic();
        uint256 key1 = _buyKey(fleet, alice);
        uint256 key2 = _buyKey(fleet, bob);

        FeeOnTransferLaunchToken taxTok = new FeeOnTransferLaunchToken();
        taxTok.setTaxedRecipient(address(rewards));
        uint256 lid = customAuto.register(agent, address(taxTok), address(0x6666), address(treasury), true);
        treasury.bindLaunchToken(lid);
        taxTok.mint(address(treasury), 10_000 ether);

        vm.warp(treasury.nextRunAt());
        treasury.runDailySplit();

        // 1% of 10,000 = 100 ether sent -> 10% burned on transfer -> 90 ether arrives -> 45 ether/key!
        assertEq(taxTok.balanceOf(address(rewards)), 90 ether);
        assertEq(rewards.splitIndex(address(taxTok)), 45 ether);
        assertEq(rewards.backed(address(taxTok)), 90 ether);
        assertEq(rewards.accrued(address(taxTok), key1), 45 ether);
        assertEq(rewards.accrued(address(taxTok), key2), 45 ether);
    }

    function test_reentrantLaunchTokenCannotReenterTreasuryOrRewards() public {
        CustomAutolaunchFactory customAuto = new CustomAutolaunchFactory();
        _deploySystem(customAuto);
        _createFoundingFleetsAndOpenClassic();
        _buyKey(fleet, alice);

        ReentrantLaunchToken reentTok = new ReentrantLaunchToken();
        uint256 lid = customAuto.register(agent, address(reentTok), address(0x7777), address(treasury), true);
        treasury.bindLaunchToken(lid);
        reentTok.mint(address(treasury), 10_000 ether);
        reentTok.arm(treasury, rewards);

        vm.warp(treasury.nextRunAt());
        treasury.runDailySplit();

        assertTrue(reentTok.reenterSplitBlocked(), "reentering runDailySplit must fail");
        assertTrue(reentTok.reenterBindBlocked(), "reentering bindLaunchToken must fail");
        assertTrue(reentTok.reenterRewardsBlocked(), "spoofing REWARDS.fundSplit must fail");
        assertFalse(treasury.splitInProgress(), "transient flag must be cleared after run");
        assertEq(rewards.splitIndex(address(reentTok)), 100 ether);
    }

    function test_pullOverPushRejectingEthHolderDoesNotBlockOtherHoldersOrErc20Claims() public {
        RejectEthWallet rejector = new RejectEthWallet();
        uint256 key1 = _buyKey(fleet, address(rejector));
        uint256 key2 = _buyKey(fleet, alice);

        _fundTreasury(2 ether, 200 ether, 2_000e6);
        vm.warp(treasury.nextRunAt());
        treasury.runDailySplit();

        // Alice claims ETH + REGENT + USDC cleanly.
        address[] memory allAssets = treasury.splitAssets();
        uint256[] memory aliceIds = new uint256[](1);
        aliceIds[0] = key2;
        vm.prank(alice);
        rewards.claim(aliceIds, allAssets);
        assertEq(alice.balance, 0.01 ether);
        assertEq(regent.balanceOf(alice), 1 ether);
        assertEq(usdc.balanceOf(alice), 10e6);

        // RejectEthWallet fails if claiming ETH, but succeeds claiming REGENT + USDC!
        uint256[] memory rejIds = new uint256[](1);
        rejIds[0] = key1;
        vm.expectRevert();
        rejector.claim(rewards, rejIds, allAssets);

        address[] memory erc20Only = new address[](2);
        erc20Only[0] = address(regent);
        erc20Only[1] = address(usdc);
        rejector.claim(rewards, rejIds, erc20Only);
        assertEq(regent.balanceOf(address(rejector)), 1 ether);
        assertEq(usdc.balanceOf(address(rejector)), 10e6);
        // Its ETH credit stays safely backed in REWARDS.
        assertEq(rewards.credits(NATIVE, address(rejector)), 0.01 ether);
        assertEq(rewards.backed(NATIVE), 0.01 ether);
    }
}
