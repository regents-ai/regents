// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {KeyfleetDeployer, KeyfleetManagerDeployer, KeyfleetRewardsDeployer} from "../../../src/KeyfleetDeployers.sol";
import {KeyfleetFactory} from "../../../src/KeyfleetFactory.sol";
import {KeyfleetKeys} from "../../../src/KeyfleetKeys.sol";
import {KeyfleetManager} from "../../../src/KeyfleetManager.sol";
import {KeyfleetPresets} from "../../../src/KeyfleetPresets.sol";
import {KeyfleetRegentBuyer} from "../../../src/KeyfleetRegentBuyer.sol";
import {KeyfleetRewards} from "../../../src/KeyfleetRewards.sol";
import {IKeyfleetFactory} from "../../../src/KeyfleetWiring.sol";
import {IRegentsAutolaunchFactoryV2} from "../../../src/interfaces/IRegentsAutolaunchFactoryV2.sol";
import {V4PoolKey} from "../../../src/interfaces/IUniswapV4PoolManager.sol";
import {IVRFCoordinatorV2Plus} from "../../../src/vendor/chainlink/interfaces/IVRFCoordinatorV2Plus.sol";
import {KeyfleetNoGovernanceVotes} from "../../../src/v2/KeyfleetNoGovernanceVotes.sol";
import {
    KeyfleetNoGovernanceVotesDeployer,
    KeyfleetSocialistTreasuryDeployer
} from "../../../src/v2/KeyfleetSocialistDeployers.sol";
import {KeyfleetSocialistTreasury} from "../../../src/v2/KeyfleetSocialistTreasury.sol";
import {MockAutolaunchFactory, MockLaunchToken} from "../mocks/MockAutolaunchFactory.sol";
import {MockClubPass} from "../mocks/MockClubPass.sol";
import {MockPoolManager} from "../mocks/MockPoolManager.sol";
import {MockRegent} from "../mocks/MockRegent.sol";
import {MockRegentRevenueStaking} from "../mocks/MockRegentRevenueStaking.sol";
import {MockToken} from "../mocks/MockToken.sol";
import {MockUniswapV3Pool} from "../mocks/MockUniswapV3Pool.sol";
import {MockVRFCoordinatorV2Plus} from "../mocks/MockVRFCoordinatorV2Plus.sol";
import {MockWeth} from "../mocks/MockWeth.sol";

/// @notice Stateful fuzz handler driving a Classic v2 Socialist fleet through purchases,
/// transfers, external revenue replenishment, Autolaunch binding, variable time warps (1h to
/// 450d), daily/catch-up bleeds, REGENT conversions, protocol share flushes, and reward claims.
contract SocialistTreasuryHandler is Test {
    address public constant NATIVE = address(0);
    uint256 public constant ACTORS = 10;
    uint256 public constant MAX_KEYS = 25;

    KeyfleetManager public immutable fleet;
    KeyfleetSocialistTreasury public immutable treasury;
    KeyfleetNoGovernanceVotes public immutable votes;
    KeyfleetRewards public immutable rewards;
    KeyfleetKeys public immutable keys;
    KeyfleetRegentBuyer public immutable regentBuyer;
    MockToken public immutable usdc;
    MockRegent public immutable regent;
    MockAutolaunchFactory public immutable autolaunch;

    address private constant BUYER = address(0xB0B0B0);
    address private constant AGENT = address(0xA6E0701);

    mapping(address asset => uint256 amount) public totalDeposited;
    mapping(address asset => uint256 amount) public totalClaimed;
    mapping(address asset => uint256 index) public highWaterSplitIndex;
    uint64 public highWaterLastRunAt;
    uint256 public splitRunCount;
    string public breach;

    constructor(
        KeyfleetManager fleet_,
        KeyfleetSocialistTreasury treasury_,
        KeyfleetNoGovernanceVotes votes_,
        KeyfleetRewards rewards_,
        KeyfleetKeys keys_,
        KeyfleetRegentBuyer regentBuyer_,
        MockToken usdc_,
        MockRegent regent_,
        MockAutolaunchFactory autolaunch_
    ) {
        fleet = fleet_;
        treasury = treasury_;
        votes = votes_;
        rewards = rewards_;
        keys = keys_;
        regentBuyer = regentBuyer_;
        usdc = usdc_;
        regent = regent_;
        autolaunch = autolaunch_;
    }

    function actor(uint256 index) public pure returns (address) {
        return address(uint160(0xA11CE00 + index));
    }

    function buyKey(uint256 actorSeed) external {
        if (fleet.totalMinted() >= MAX_KEYS) return;
        address to = actor(actorSeed % ACTORS);
        uint256 price = fleet.nextPrice();
        usdc.mint(BUYER, price);
        vm.startPrank(BUYER);
        usdc.approve(address(fleet), price);
        fleet.purchase(to, price, block.timestamp, new bytes32[](0));
        vm.stopPrank();
    }

    function transferKey(uint256 keySeed, uint256 toActorSeed) external {
        uint256 minted = fleet.totalMinted();
        if (minted == 0) return;
        uint256 keyNum = (keySeed % minted) + 1;
        uint256 tokenId = keys.tokenIdOf(fleet.FLEET_ID(), keyNum);
        address from = keys.ownerOf(tokenId);
        address to = actor(toActorSeed % ACTORS);
        if (from == to) return;

        vm.prank(from);
        keys.transferFrom(from, to, tokenId);
    }

    function depositRevenue(uint256 assetSeed, uint256 amountSeed) external {
        address[] memory assets = treasury.splitAssets();
        address asset = assets[assetSeed % assets.length];
        uint256 amount = bound(amountSeed, 1, asset == address(usdc) ? 10_000_000e6 : 10_000 ether);

        if (asset == NATIVE) {
            vm.deal(AGENT, AGENT.balance + amount);
            vm.prank(AGENT);
            (bool ok,) = address(treasury).call{value: amount}("");
            if (!ok) _breach("treasury rejected native ETH deposit");
        } else if (asset == address(usdc)) {
            usdc.mint(address(treasury), amount);
        } else if (asset == address(regent)) {
            regent.mint(address(treasury), amount);
        } else {
            MockLaunchToken(asset).mint(address(treasury), amount);
        }
        totalDeposited[asset] += amount;
    }

    function bindLaunchToken() external {
        if (address(treasury.launchToken()) != address(0)) return;
        vm.prank(AGENT);
        (uint256 id,,,) = autolaunch.launch(
            IRegentsAutolaunchFactoryV2.LaunchParams({
                name: "Fleet Launch",
                symbol: "FLTL",
                description: "Invariant test launch",
                website: "https://keyfleet.ai",
                image: "https://keyfleet.ai/img.png",
                treasury: address(treasury)
            })
        );
        autolaunch.graduate(id);
        treasury.bindLaunchToken(id);
    }

    function convertRegent() external {
        if (fleet.pendingConversion() == 0) return;
        if (block.timestamp < regentBuyer.nextPieceAt()) return;
        uint256 before = regent.balanceOf(address(treasury));
        regentBuyer.convert(regentBuyer.PIECE_USDC());
        uint256 afterBal = regent.balanceOf(address(treasury));
        if (afterBal > before) {
            totalDeposited[address(regent)] += (afterBal - before);
        }
    }

    function sendProtocolShare() external {
        if (fleet.protocolShareOwed() == 0) return;
        fleet.sendProtocolShare();
    }

    function warpTime(uint256 modeSeed, uint256 deltaSeed) external {
        uint256 mode = modeSeed % 4;
        uint256 delta;
        if (mode == 0) {
            // Sub-day jitter (1 minute to 23 hours).
            delta = bound(deltaSeed, 60, 23 hours);
        } else if (mode == 1) {
            // 1 to 7 days.
            delta = bound(deltaSeed, 1 days, 7 days);
        } else if (mode == 2) {
            // 8 to 90 days (multi-day catch-up).
            delta = bound(deltaSeed, 8 days, 90 days);
        } else {
            // 91 to 450 days (exercises MAX_CATCHUP_DAYS = 365 cap!).
            delta = bound(deltaSeed, 91 days, 450 days);
        }
        vm.warp(block.timestamp + delta);
    }

    function runDailySplit() external {
        uint256 opensAt = treasury.nextRunAt();
        if (opensAt == 0 || block.timestamp < opensAt) return;
        if (fleet.matureKeys() == 0) return;

        uint256 anchor = treasury.anchorTimestamp();
        uint256 expectedDays = Math.min((block.timestamp - anchor) / 1 days, treasury.MAX_CATCHUP_DAYS());
        address[] memory assets = treasury.splitAssets();
        uint256[] memory balBefore = new uint256[](assets.length);
        uint256[] memory idxBefore = new uint256[](assets.length);
        for (uint256 i = 0; i < assets.length; ++i) {
            balBefore[i] = _balanceOf(assets[i], address(treasury));
            idxBefore[i] = rewards.splitIndex(assets[i]);
        }

        treasury.runDailySplit();
        splitRunCount += 1;

        uint64 newLastRunAt = treasury.lastRunAt();
        if (newLastRunAt != uint64(anchor + expectedDays * 1 days)) {
            _breach("lastRunAt did not advance by exact anchor + daysApplied * 1 days");
        }
        if (newLastRunAt <= highWaterLastRunAt) {
            _breach("lastRunAt was not strictly increasing");
        }
        highWaterLastRunAt = newLastRunAt;

        if (treasury.splitInProgress()) {
            _breach("splitInProgress transient flag not cleared");
        }

        for (uint256 i = 0; i < assets.length; ++i) {
            address asset = assets[i];
            uint256 idxAfter = rewards.splitIndex(asset);
            if (idxAfter < idxBefore[i] || idxAfter < highWaterSplitIndex[asset]) {
                _breach("splitIndex decreased");
            }
            highWaterSplitIndex[asset] = idxAfter;

            uint256 balAfter = _balanceOf(asset, address(treasury));
            if (balAfter > balBefore[i]) {
                _breach("treasury balance grew during split");
            }
            uint256 actualBleed = balBefore[i] - balAfter;
            uint256 maxBleed = treasury.previewBleed(balBefore[i], expectedDays);
            if (actualBleed > maxBleed) {
                _breach("actual bleed exceeded previewBleed");
            }
        }
    }

    function claimRewards(uint256 actorSeed) external {
        address claimer = actor(actorSeed % ACTORS);
        uint256 minted = fleet.totalMinted();

        uint256 count;
        for (uint256 k = 1; k <= minted; ++k) {
            uint256 tokenId = keys.tokenIdOf(fleet.FLEET_ID(), k);
            if (keys.ownerOf(tokenId) == claimer) ++count;
        }
        uint256[] memory owned = new uint256[](count);
        uint256 idx;
        for (uint256 k = 1; k <= minted; ++k) {
            uint256 tokenId = keys.tokenIdOf(fleet.FLEET_ID(), k);
            if (keys.ownerOf(tokenId) == claimer) owned[idx++] = tokenId;
        }

        address[] memory assets = treasury.splitAssets();
        bool anyClaimable;
        for (uint256 a = 0; a < assets.length; ++a) {
            if (rewards.credits(assets[a], claimer) > 0) {
                anyClaimable = true;
                break;
            }
            for (uint256 j = 0; j < count; ++j) {
                if (rewards.accrued(assets[a], owned[j]) > 0) {
                    anyClaimable = true;
                    break;
                }
            }
            if (anyClaimable) break;
        }
        if (!anyClaimable) return;

        vm.prank(claimer);
        uint256[] memory paid = rewards.claim(owned, assets);
        for (uint256 a = 0; a < assets.length; ++a) {
            totalClaimed[assets[a]] += paid[a];
        }
    }

    function _balanceOf(address asset, address account) private view returns (uint256) {
        return asset == NATIVE ? account.balance : IERC20(asset).balanceOf(account);
    }

    function _breach(string memory reason) private {
        if (bytes(breach).length == 0) breach = reason;
    }
}

/// @notice Stateful invariant suite for Classic v2 `KeyfleetSocialistTreasury`,
/// `KeyfleetNoGovernanceVotes`, and `KeyfleetSocialistDeployers`.
/// forge-config: default.invariant.runs = 64
/// forge-config: default.invariant.depth = 60
/// forge-config: default.invariant.fail-on-revert = true
/// forge-config: deep.invariant.runs = 256
/// forge-config: deep.invariant.depth = 100
/// forge-config: deep.invariant.fail-on-revert = true
contract KeyfleetSocialistTreasuryInvariantTest is Test {
    address private constant NATIVE = address(0);
    uint256 private constant EIP170_LIMIT = 24_576;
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
    uint256 internal vrfSub;
    MockRegentRevenueStaking internal staking;
    MockAutolaunchFactory internal autolaunch;
    MockClubPass internal clubPass;

    KeyfleetFactory internal factory;
    KeyfleetKeys internal keys;
    KeyfleetManager internal fleet;
    KeyfleetSocialistTreasury internal treasury;
    KeyfleetNoGovernanceVotes internal votes;
    KeyfleetRewards internal rewards;
    KeyfleetSocialistTreasuryDeployer internal treasuryDeployer;
    KeyfleetNoGovernanceVotesDeployer internal votesDeployer;
    SocialistTreasuryHandler internal handler;

    address internal safe = makeAddr("safe");
    address internal keeper = makeAddr("keeper");

    function setUp() public {
        vm.warp(1_000_000);
        usdc = new MockToken("USD Coin", "USDC");
        weth = new MockWeth();
        regent = new MockRegent();
        v3Pool = new MockUniswapV3Pool(address(usdc), address(weth), WETH_PER_USDC, USDC_PER_WETH);
        poolManager = new MockPoolManager(address(weth), REGENT_PER_WETH, WETH_PER_REGENT);
        weth.mint(address(v3Pool), 1e36);
        regent.mint(address(poolManager), 1e45);
        vrf = new MockVRFCoordinatorV2Plus();
        vrfSub = vrf.createSubscription();
        staking = new MockRegentRevenueStaking(usdc);
        autolaunch = new MockAutolaunchFactory();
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
                autolaunch: autolaunch,
                clubPass: clubPass,
                collection: KeyfleetKeys.Collection({
                    name: "Keyfleet Socialist",
                    symbol: "KEYFLEET",
                    baseTokenURI: "https://keyfleet.ai/keys/",
                    contractURI: "https://keyfleet.ai/collection.json"
                }),
                randomness: KeyfleetKeys.Randomness({
                    coordinator: IVRFCoordinatorV2Plus(address(vrf)),
                    subscriptionId: vrfSub,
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
        vrf.addConsumer(vrfSub, address(keys));

        for (uint256 id = 1; id <= keys.FOUNDING_FLEETS(); ++id) {
            KeyfleetPresets.Preset preset = keys.foundingPreset(id);
            uint256 deckSize = preset == KeyfleetPresets.Preset.RegentsClub ? KeyfleetPresets.CLUB_SUPPLY : DECK_SIZE;
            vm.prank(safe);
            factory.createFoundingFleet(
                preset,
                keccak256(abi.encode("deck", id)),
                deckSize,
                KeyfleetManager.Profile({
                    name: "Classic Socialist",
                    description: "Invariant fleet",
                    imageLink: "https://keyfleet.ai/socialist"
                })
            );
        }
        for (uint256 p = 0; p < 3; ++p) {
            vm.prank(safe);
            keys.advancePhase(uint64(block.timestamp + 1));
            vm.warp(block.timestamp + 1);
        }

        fleet = KeyfleetManager(keys.managerOf(1));
        treasury = KeyfleetSocialistTreasury(payable(address(fleet.TREASURY())));
        votes = KeyfleetNoGovernanceVotes(address(fleet.VOTES()));
        rewards = fleet.REWARDS();

        handler = new SocialistTreasuryHandler(
            fleet, treasury, votes, rewards, keys, factory.REGENT_BUYER(), usdc, regent, autolaunch
        );
        targetContract(address(handler));
    }

    /// @notice `REWARDS` always holds at least `backed[asset]`, and exact sum of all key accruals
    /// plus all actor credits equals `backed[asset]` for every bound asset.
    function invariant_rewardsBackingSolvency() public view {
        address[] memory assets = treasury.splitAssets();
        uint256 minted = fleet.totalMinted();
        for (uint256 a = 0; a < assets.length; ++a) {
            address asset = assets[a];
            uint256 backed = rewards.backed(asset);
            uint256 held = _balanceOf(asset, address(rewards));
            assertGe(held, backed, "REWARDS balance must cover backed obligations");

            uint256 totalOwed;
            for (uint256 k = 1; k <= minted; ++k) {
                uint256 tokenId = keys.tokenIdOf(fleet.FLEET_ID(), k);
                totalOwed += rewards.accrued(asset, tokenId);
            }
            for (uint256 i = 0; i < handler.ACTORS(); ++i) {
                totalOwed += rewards.credits(asset, handler.actor(i));
            }
            assertEq(totalOwed, backed, "total unsettled accruals + actor credits must equal REWARDS.backed");
        }
    }

    /// @notice Exact conservation of every bound asset across treasury, rewards ledger, and claims:
    /// `treasuryBalance + rewardsBalance + totalClaimed == totalDeposited`.
    function invariant_exactConservationOfFunds() public view {
        address[] memory assets = treasury.splitAssets();
        for (uint256 a = 0; a < assets.length; ++a) {
            address asset = assets[a];
            uint256 inTreasury = _balanceOf(asset, address(treasury));
            uint256 inRewards = _balanceOf(asset, address(rewards));
            uint256 claimed = handler.totalClaimed(asset);
            uint256 deposited = handler.totalDeposited(asset);
            assertEq(
                inTreasury + inRewards + claimed,
                deposited,
                "treasury + rewards + claimed must equal totalDeposited exactly"
            );
        }
    }

    /// @notice Split index monotonicity, exact whole-day schedule progression, zero governance,
    /// and clean transient split flag.
    function invariant_monotonicSplitIndexAndScheduleIntegrity() public view {
        assertEq(bytes(handler.breach()).length, 0, handler.breach());
        assertLe(treasury.lastRunAt(), block.timestamp, "lastRunAt must never exceed block.timestamp");
        assertEq(treasury.DAILY_BLEED_BPS(), 100, "DAILY_BLEED_BPS immutable at 100");
        assertFalse(treasury.splitInProgress(), "splitInProgress must be false outside call");
        assertTrue(votes.governanceDisabled(), "governance must remain permanently disabled");
        assertEq(votes.proposalCount(), 0, "proposalCount must remain permanently zero");

        address[] memory assets = treasury.splitAssets();
        for (uint256 a = 0; a < assets.length; ++a) {
            assertGe(
                rewards.splitIndex(assets[a]),
                handler.highWaterSplitIndex(assets[a]),
                "splitIndex must be monotonically non-decreasing"
            );
        }
    }

    /// @notice All v2 contracts and deployers remain strictly below the 24,576-byte EIP-170 limit.
    function invariant_bytecodeSizesUnderEip170Limit() public view {
        assertLt(address(treasury).code.length, EIP170_LIMIT, "KeyfleetSocialistTreasury exceeds EIP-170");
        assertLt(address(votes).code.length, EIP170_LIMIT, "KeyfleetNoGovernanceVotes exceeds EIP-170");
        assertLt(address(treasuryDeployer).code.length, EIP170_LIMIT, "SocialistTreasuryDeployer exceeds EIP-170");
        assertLt(address(votesDeployer).code.length, EIP170_LIMIT, "NoGovernanceVotesDeployer exceeds EIP-170");
    }

    function _balanceOf(address asset, address account) private view returns (uint256) {
        return asset == NATIVE ? account.balance : IERC20(asset).balanceOf(account);
    }
}
