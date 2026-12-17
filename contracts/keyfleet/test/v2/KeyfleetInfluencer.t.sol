// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ReentrancyGuardTransient} from "@openzeppelin/contracts/utils/ReentrancyGuardTransient.sol";
import {IRegentRevenueStaking} from "../../src/interfaces/IRegentRevenueStaking.sol";
import {KeyfleetInfluencer} from "../../src/v2/KeyfleetInfluencer.sol";
import {KeyfleetInfluencerFactory} from "../../src/v2/KeyfleetInfluencerFactory.sol";
import {MockRegentRevenueStaking} from "./mocks/MockRegentRevenueStaking.sol";
import {MockToken} from "./mocks/MockToken.sol";

/// @dev 18-decimal ERC-20 used to verify USDC decimal rejection.
contract WrongDecimalsToken is ERC20 {
    constructor() ERC20("Wrong", "WRG") {}
}

/// @dev Fee-on-transfer 6-decimal ERC-20 used to verify exact received-amount enforcement.
contract FeeOnTransferUsdc is ERC20 {
    constructor() ERC20("FeeUSDC", "FUSDC") {}

    function decimals() public pure override returns (uint8) {
        return 6;
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

    function _update(address from, address to, uint256 value) internal override {
        if (from != address(0) && to != address(0) && value > 1) {
            uint256 fee = 1;
            super._update(from, address(0xdead), fee);
            super._update(from, to, value - fee);
        } else {
            super._update(from, to, value);
        }
    }
}

/// @dev Malicious 6-decimal ERC-20 that attempts to re-enter a target on transfer/transferFrom.
contract ReentrantUsdc is ERC20 {
    address public attackTarget;
    bytes public attackCalldata;
    bool public armed;
    bool public reentryAttempted;
    bool public reentrySucceeded;
    bytes public reentryReturnData;

    constructor() ERC20("ReentUSDC", "RUSDC") {}

    function decimals() public pure override returns (uint8) {
        return 6;
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

    function arm(address target_, bytes calldata data_) external {
        attackTarget = target_;
        attackCalldata = data_;
        armed = true;
        reentryAttempted = false;
        reentrySucceeded = false;
    }

    function _update(address from, address to, uint256 value) internal override {
        super._update(from, to, value);
        if (armed && from != address(0) && to != address(0)) {
            armed = false;
            reentryAttempted = true;
            (bool ok, bytes memory ret) = attackTarget.call(attackCalldata);
            reentrySucceeded = ok;
            reentryReturnData = ret;
        }
    }
}

/// @dev Contract creator that rejects all direct calls and ETH transfers.
contract RevertingCreator {
    fallback() external payable {
        revert("NO_DIRECT_CALLS");
    }

    receive() external payable {
        revert("NO_ETH");
    }
}

contract KeyfleetInfluencerTest is Test {
    uint256 internal constant ONE_USDC = 1_000_000;
    uint256 internal constant DEADLINE = 10_000_000;

    MockToken internal usdc;
    MockRegentRevenueStaking internal staking;
    KeyfleetInfluencerFactory internal factory;
    KeyfleetInfluencer internal fleet;

    address internal creator = makeAddr("creator");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    address internal carol = makeAddr("carol");
    address internal agent = makeAddr("agent");

    function setUp() public {
        vm.warp(1_000_000);
        usdc = new MockToken("USD Coin", "USDC");
        staking = new MockRegentRevenueStaking(IERC20(address(usdc)));
        factory = new KeyfleetInfluencerFactory(IERC20(address(usdc)), IRegentRevenueStaking(address(staking)));

        vm.prank(creator);
        fleet = factory.createDefaultInfluencerFleet(_defaultProfile(), "creator-personal");
    }

    function _defaultProfile() internal pure returns (KeyfleetInfluencer.Profile memory) {
        return KeyfleetInfluencer.Profile({
            name: "Alpha Creator Fleet",
            description: "Sovereign influencer key curve",
            imageLink: "https://example.com/alpha.png"
        });
    }

    function _fundAndBuy(address buyer, address receiver, uint256 amount) internal returns (uint256 totalCost) {
        (,,,, totalCost) = fleet.quoteBuy(amount);
        usdc.mint(buyer, totalCost);
        vm.startPrank(buyer);
        usdc.approve(address(fleet), totalCost);
        uint256 paid = fleet.buyKeys(amount, totalCost, receiver, DEADLINE);
        vm.stopPrank();
        assertEq(paid, totalCost);
    }

    // --- factory & constructor -------------------------------------------

    function test_factoryDefaultDeploymentAndGenesisKey() public view {
        assertEq(fleet.FACTORY(), address(factory));
        assertEq(fleet.INFLUENCER_ID(), 1);
        assertEq(address(fleet.USDC()), address(usdc));
        assertEq(address(fleet.REGENT_STAKING()), address(staking));
        assertEq(fleet.BASE_PRICE(), 1_000_000);
        assertEq(fleet.QUAD_SLOPE(), 10_000);
        assertEq(fleet.creator(), creator);
        assertEq(fleet.pendingCreator(), address(0));
        assertEq(fleet.paidSupply(), 0);
        assertEq(fleet.totalKeys(), 1);
        assertEq(fleet.curveReserve(), 0);
        assertEq(fleet.rewardsBacking(), 0);
        assertEq(fleet.stakersFeeOwed(), 0);

        assertTrue(fleet.hasGenesisKey(creator));
        assertFalse(fleet.hasGenesisKey(alice));
        assertEq(fleet.paidKeysOf(creator), 0);
        assertEq(fleet.keysOf(creator), 1);
        assertTrue(fleet.hasAccess(creator));
        assertFalse(fleet.hasAccess(alice));

        assertEq(fleet.personalFleetSlug(), "creator-personal");
        KeyfleetInfluencer.Profile memory p = fleet.profile();
        assertEq(p.name, "Alpha Creator Fleet");
        assertEq(p.description, "Sovereign influencer key curve");
        assertEq(p.imageLink, "https://example.com/alpha.png");

        assertTrue(factory.isInfluencerFleet(address(fleet)));
        assertEq(factory.fleetCount(), 1);
        assertEq(factory.fleetAt(0), address(fleet));
        assertEq(factory.deployedFleetCount(creator), 1);
        assertEq(factory.deployedFleetAt(creator, 0), address(fleet));
    }

    function test_bytecodeUnderEip170Limit() public view {
        assertLt(address(fleet).code.length, 24_576);
        assertLt(address(factory).code.length, 24_576);
    }

    function test_factoryCustomCurveAndBoundsValidation() public {
        vm.startPrank(alice);
        KeyfleetInfluencer minFleet = factory.createInfluencerFleet(
            KeyfleetInfluencerFactory.CreateParams({
                basePrice: fleet.MIN_BASE_PRICE(),
                quadSlope: fleet.MIN_QUAD_SLOPE(),
                profile: _defaultProfile(),
                personalFleetSlug: ""
            })
        );
        KeyfleetInfluencer maxFleet = factory.createInfluencerFleet(
            KeyfleetInfluencerFactory.CreateParams({
                basePrice: fleet.MAX_BASE_PRICE(),
                quadSlope: fleet.MAX_QUAD_SLOPE(),
                profile: _defaultProfile(),
                personalFleetSlug: "alice-pro"
            })
        );
        vm.stopPrank();

        assertEq(minFleet.INFLUENCER_ID(), 2);
        assertEq(maxFleet.INFLUENCER_ID(), 3);
        assertEq(minFleet.BASE_PRICE(), 100_000);
        assertEq(minFleet.QUAD_SLOPE(), 100);
        assertEq(maxFleet.BASE_PRICE(), 1_000_000_000);
        assertEq(maxFleet.QUAD_SLOPE(), 1_000_000);
        assertEq(minFleet.personalFleetSlug(), "");
        assertEq(maxFleet.personalFleetSlug(), "alice-pro");
        assertEq(factory.fleetCount(), 3);
        assertEq(factory.deployedFleetCount(alice), 2);

        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencer.BasePriceOutOfBounds.selector, 99_999));
        factory.createInfluencerFleet(
            KeyfleetInfluencerFactory.CreateParams({
                basePrice: 99_999, quadSlope: 10_000, profile: _defaultProfile(), personalFleetSlug: ""
            })
        );

        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencer.BasePriceOutOfBounds.selector, 1_000_000_001));
        factory.createInfluencerFleet(
            KeyfleetInfluencerFactory.CreateParams({
                basePrice: 1_000_000_001, quadSlope: 10_000, profile: _defaultProfile(), personalFleetSlug: ""
            })
        );

        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencer.QuadSlopeOutOfBounds.selector, 99));
        factory.createInfluencerFleet(
            KeyfleetInfluencerFactory.CreateParams({
                basePrice: 1_000_000, quadSlope: 99, profile: _defaultProfile(), personalFleetSlug: ""
            })
        );

        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencer.QuadSlopeOutOfBounds.selector, 1_000_001));
        factory.createInfluencerFleet(
            KeyfleetInfluencerFactory.CreateParams({
                basePrice: 1_000_000, quadSlope: 1_000_001, profile: _defaultProfile(), personalFleetSlug: ""
            })
        );
    }

    function test_constructorAndFactoryInvalidBindingsRevert() public {
        address eoa = makeAddr("eoa");

        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencerFactory.BindingMissing.selector, eoa));
        new KeyfleetInfluencerFactory(IERC20(eoa), IRegentRevenueStaking(address(staking)));

        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencerFactory.BindingMissing.selector, eoa));
        new KeyfleetInfluencerFactory(IERC20(address(usdc)), IRegentRevenueStaking(eoa));

        WrongDecimalsToken wrong = new WrongDecimalsToken();
        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencerFactory.UsdcDecimalsWrong.selector, 18));
        new KeyfleetInfluencerFactory(IERC20(address(wrong)), IRegentRevenueStaking(address(staking)));

        vm.expectRevert(KeyfleetInfluencer.ZeroAddress.selector);
        new KeyfleetInfluencer(
            address(0),
            0,
            address(0),
            IERC20(address(usdc)),
            IRegentRevenueStaking(address(staking)),
            1_000_000,
            10_000,
            _defaultProfile(),
            ""
        );

        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencer.UsdcDecimalsWrong.selector, 18));
        new KeyfleetInfluencer(
            address(0),
            0,
            creator,
            IERC20(address(wrong)),
            IRegentRevenueStaking(address(staking)),
            1_000_000,
            10_000,
            _defaultProfile(),
            ""
        );

        string memory longSlug = new string(101);
        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencer.SlugTooLong.selector, 101));
        factory.createDefaultInfluencerFleet(_defaultProfile(), longSlug);

        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencerFactory.IndexOutOfBounds.selector, 1, 1));
        factory.fleetAt(1);

        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencerFactory.IndexOutOfBounds.selector, 0, 0));
        factory.deployedFleetAt(alice, 0);
    }

    // --- curve math & symmetry -------------------------------------------

    function test_exactDefaultCurvePrices() public view {
        // Key #1 -> s = 0: $1.00
        assertEq(fleet.priceAt(0), 1_000_000);
        assertEq(fleet.spotPrice(), 1_000_000);
        // Key #2 -> s = 1: $1.01
        assertEq(fleet.priceAt(1), 1_010_000);
        // Key #10 -> s = 9: $1.00 + $0.01 * 81 = $1.81
        assertEq(fleet.priceAt(9), 1_810_000);
        // Key #50 -> s = 49: $1.00 + $0.01 * 2401 = $25.01
        assertEq(fleet.priceAt(49), 25_010_000);
        // Key #100 -> s = 99: $1.00 + $0.01 * 9801 = $99.01
        assertEq(fleet.priceAt(99), 99_010_000);
    }

    function test_reserveAtMatchesIterativeSum() public view {
        uint256 runningSum;
        for (uint256 n = 0; n <= 150; ++n) {
            assertEq(fleet.reserveAt(n), runningSum);
            if (n < 150) {
                runningSum += fleet.priceAt(n);
            }
        }
    }

    function test_batchBuyAndSellPrincipalSymmetry() public {
        // Quote 3 keys in one batch vs 1 + 1 + 1 sequentially.
        (uint256 batchPrincipal,,,,) = fleet.quoteBuy(3);

        uint256 sequentialPrincipal;
        for (uint256 i = 0; i < 3; ++i) {
            (uint256 p,,,,) = fleet.quoteBuy(1);
            sequentialPrincipal += p;
            _fundAndBuy(alice, alice, 1);
        }

        assertEq(sequentialPrincipal, batchPrincipal);
        assertEq(fleet.curveReserve(), batchPrincipal);
        assertEq(fleet.curveReserve(), fleet.reserveAt(3));
        assertEq(fleet.paidSupply(), 3);

        // Compare selling 3 keys in one batch vs 1 + 1 + 1.
        (uint256 batchSellPrincipal,,,,) = fleet.quoteSell(3);
        assertEq(batchSellPrincipal, batchPrincipal);

        uint256 sequentialSellPrincipal;
        for (uint256 i = 0; i < 3; ++i) {
            (uint256 p,,,, uint256 netOut) = fleet.quoteSell(1);
            sequentialSellPrincipal += p;
            vm.prank(alice);
            uint256 received = fleet.sellKeys(1, netOut, alice, DEADLINE);
            assertEq(received, netOut);
        }

        assertEq(sequentialSellPrincipal, batchPrincipal);
        assertEq(fleet.paidSupply(), 0);
        assertEq(fleet.curveReserve(), 0);
        assertEq(fleet.curveReserve(), fleet.reserveAt(0));
    }

    function test_maxPaidSupplyReserveNoOverflowAndExceedReverts() public {
        KeyfleetInfluencer maxFleet = factory.createInfluencerFleet(
            KeyfleetInfluencerFactory.CreateParams({
                basePrice: fleet.MAX_BASE_PRICE(),
                quadSlope: fleet.MAX_QUAD_SLOPE(),
                profile: _defaultProfile(),
                personalFleetSlug: ""
            })
        );
        uint256 maxSupply = maxFleet.MAX_PAID_SUPPLY();
        uint256 maxReserve = maxFleet.reserveAt(maxSupply);
        assertGt(maxReserve, 0);

        (uint256 p,,,,) = maxFleet.quoteBuy(maxSupply);
        assertEq(p, maxReserve);

        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencer.MaxSupplyExceeded.selector, 0, maxSupply + 1));
        maxFleet.quoteBuy(maxSupply + 1);

        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencer.MaxSupplyExceeded.selector, 0, type(uint256).max));
        maxFleet.quoteBuy(type(uint256).max);
    }

    // --- fee split & anti-self-dealing -----------------------------------

    function test_exactFeeSplitAndAntiSelfDealingOnBuysAndSells() public {
        uint256 expectedStakers;
        uint256 expectedCreator;

        // 1. Alice (0 keys) buys 5 keys. Pre-buy totalKeys = 1 (Creator Genesis Key only).
        {
            (uint256 p1, uint256 cFee1, uint256 hFee1, uint256 sFee1, uint256 cost1) = fleet.quoteBuy(5);
            assertEq(cFee1, (p1 * 200) / 10_000);
            assertEq(hFee1, (p1 * 200) / 10_000);
            assertEq(sFee1, (p1 * 100) / 10_000);
            assertEq(cost1, p1 + cFee1 + hFee1 + sFee1);

            _fundAndBuy(alice, alice, 5);

            // Anti-self-dealing: Alice earns ZERO from her own entry fee!
            assertEq(fleet.pendingRewards(alice), 0);
            // Creator earns 100% of creatorFee + 100% of holdersFee (via Genesis Key #1).
            expectedCreator = cFee1 + hFee1;
            expectedStakers = sFee1;
            assertEq(fleet.pendingRewards(creator), expectedCreator);
            assertEq(fleet.stakersFeeOwed(), expectedStakers);
            assertEq(fleet.curveReserve(), p1);
        }

        // 2. Bob (0 keys) buys 3 keys. Pre-buy totalKeys = 6 (Creator 1 + Alice 5).
        {
            (, uint256 cFee2, uint256 hFee2, uint256 sFee2,) = fleet.quoteBuy(3);
            _fundAndBuy(bob, bob, 3);

            // Anti-self-dealing: Bob earns ZERO from his own buy.
            assertEq(fleet.pendingRewards(bob), 0);
            expectedCreator += cFee2 + (hFee2 * 1) / 6;
            expectedStakers += sFee2;
            assertEq(fleet.pendingRewards(creator), expectedCreator);
            assertEq(fleet.pendingRewards(alice), (hFee2 * 5) / 6);
            assertEq(fleet.stakersFeeOwed(), expectedStakers);
        }

        // 3. Alice (5 keys) buys 2 MORE keys. Pre-buy totalKeys = 9 (Creator 1 + Alice 5 + Bob 3).
        // Alice's 5 EXISTING keys earn 5/9 of hFee3; her 2 NEW keys earn 0.
        {
            uint256 alicePendingBefore = fleet.pendingRewards(alice);
            (,, uint256 hFee3, uint256 sFee3,) = fleet.quoteBuy(2);
            _fundAndBuy(alice, alice, 2);

            uint256 aliceDelta = fleet.pendingRewards(alice) - alicePendingBefore;
            assertApproxEqAbs(aliceDelta, (hFee3 * 5) / 9, 1);
            assertApproxEqAbs(fleet.pendingRewards(bob), (hFee3 * 3) / 9, 1);
            expectedStakers += sFee3;
            assertEq(fleet.stakersFeeOwed(), expectedStakers);
        }

        // 4. Alice sells 2 of her 7 keys. Post-burn totalKeys = 9 (Creator 1 + Alice 5 + Bob 3).
        // The 2 sold keys earn 0; remaining 5 keys earn 5/9.
        {
            uint256 aliceBeforeSell = fleet.pendingRewards(alice);
            uint256 bobBeforeSell = fleet.pendingRewards(bob);
            (uint256 sp1, uint256 scFee1, uint256 shFee1, uint256 ssFee1, uint256 netOut1) = fleet.quoteSell(2);
            assertEq(scFee1, (sp1 * 200) / 10_000);
            assertEq(shFee1, (sp1 * 200) / 10_000);
            assertEq(ssFee1, (sp1 * 100) / 10_000);
            assertEq(netOut1, sp1 - scFee1 - shFee1 - ssFee1);

            vm.prank(alice);
            fleet.sellKeys(2, netOut1, alice, DEADLINE);
            assertEq(usdc.balanceOf(alice), netOut1);
            assertApproxEqAbs(fleet.pendingRewards(alice) - aliceBeforeSell, (shFee1 * 5) / 9, 1);
            assertApproxEqAbs(fleet.pendingRewards(bob) - bobBeforeSell, (shFee1 * 3) / 9, 1);
        }

        // 5. Alice sells ALL remaining 5 keys. Post-burn totalKeys = 4 (Creator 1 + Bob 3).
        // Alice earns ZERO from this exit!
        {
            uint256 aliceBeforeFullExit = fleet.pendingRewards(alice);
            (,,,, uint256 netOut2) = fleet.quoteSell(5);
            vm.prank(alice);
            fleet.sellKeys(5, netOut2, alice, DEADLINE);
            assertEq(fleet.paidKeysOf(alice), 0);
            assertFalse(fleet.hasAccess(alice));
            assertEq(fleet.pendingRewards(alice), aliceBeforeFullExit);
        }

        // 6. Bob sells ALL 3 keys -> full sell-out to paidSupply == 0, curveReserve == 0!
        {
            uint256 bobBeforeFullExit = fleet.pendingRewards(bob);
            uint256 creatorBeforeFullExit = fleet.pendingRewards(creator);
            (, uint256 scFee3, uint256 shFee3,, uint256 netOut3) = fleet.quoteSell(3);
            vm.prank(bob);
            fleet.sellKeys(3, netOut3, bob, DEADLINE);

            assertEq(fleet.paidSupply(), 0);
            assertEq(fleet.totalKeys(), 1);
            assertEq(fleet.curveReserve(), 0);
            // Bob earned 0 from his own exit; Creator Genesis Key absorbed 100% of final holdersFee!
            assertEq(fleet.pendingRewards(bob), bobBeforeFullExit);
            assertEq(fleet.pendingRewards(creator), creatorBeforeFullExit + scFee3 + shFee3);
        }

        // Everyone claims + flush stakers -> zero reverts, exact backing!
        {
            uint256 claimCreator = fleet.pendingRewards(creator);
            uint256 claimAlice = fleet.pendingRewards(alice);
            uint256 claimBob = fleet.pendingRewards(bob);
            uint256 flushStakers = fleet.stakersFeeOwed();

            vm.prank(creator);
            assertEq(fleet.claimRewards(creator), claimCreator);
            vm.prank(alice);
            assertEq(fleet.claimRewards(alice), claimAlice);
            vm.prank(bob);
            assertEq(fleet.claimRewards(bob), claimBob);
            assertEq(fleet.flushStakerFees(), flushStakers);

            assertEq(staking.totalUsdcReceived(), flushStakers);
            assertEq(staking.lastSourceTag(), fleet.INFLUENCER_STAKER_TAG());
            assertEq(staking.lastSourceRef(), bytes32(uint256(uint160(address(fleet)))));
            assertEq(fleet.stakersFeeOwed(), 0);
            assertEq(fleet.curveReserve(), 0);
            // Only sub-unit division dust (at most 1 atomic unit per distribution) may remain in rewardsBacking.
            assertLe(fleet.rewardsBacking(), 6);
            assertEq(usdc.balanceOf(address(fleet)), fleet.accountedUsdc());
        }
    }

    // --- griefing immunity & security ------------------------------------

    function test_pausedStakingNeverBlocksTrading() public {
        staking.setPaused(true);

        _fundAndBuy(alice, alice, 4);
        assertGt(fleet.stakersFeeOwed(), 0);

        (,,,, uint256 netOut) = fleet.quoteSell(2);
        vm.prank(alice);
        fleet.sellKeys(2, netOut, alice, DEADLINE);
        assertEq(usdc.balanceOf(alice), netOut);

        // Flushing reverts while paused, leaving stakersFeeOwed intact.
        uint256 owed = fleet.stakersFeeOwed();
        vm.expectRevert("PAUSED");
        fleet.flushStakerFees();
        assertEq(fleet.stakersFeeOwed(), owed);

        // Unpausing allows permissionless flush by anyone.
        staking.setPaused(false);
        vm.prank(carol);
        uint256 flushed = fleet.flushStakerFees();
        assertEq(flushed, owed);
        assertEq(fleet.stakersFeeOwed(), 0);
        assertEq(staking.totalUsdcReceived(), owed);
        assertEq(usdc.allowance(address(fleet), address(staking)), 0);
    }

    function test_stakingShortPullOrShortReportReverts() public {
        _fundAndBuy(alice, alice, 2);
        uint256 owed = fleet.stakersFeeOwed();

        staking.setShort(1, 0);
        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencer.StakingDepositFailed.selector, owed, owed));
        fleet.flushStakerFees();
        assertEq(fleet.stakersFeeOwed(), owed);

        staking.setShort(0, 1);
        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencer.StakingDepositFailed.selector, owed, owed - 1));
        fleet.flushStakerFees();
        assertEq(fleet.stakersFeeOwed(), owed);

        staking.setShort(0, 0);
        assertEq(fleet.flushStakerFees(), owed);
    }

    function test_frozenOrRevertingCreatorNeverBlocksSubscriberSells() public {
        // 1. Freeze creator on USDC (simulating USDC blacklist).
        usdc.freeze(creator);

        _fundAndBuy(alice, alice, 3);
        (,,,, uint256 netOut) = fleet.quoteSell(3);
        vm.prank(alice);
        fleet.sellKeys(3, netOut, alice, DEADLINE);
        assertEq(usdc.balanceOf(alice), netOut);

        // Frozen creator cannot claim to self, but can still claim to an alternate recipient!
        uint256 creatorOwed = fleet.pendingRewards(creator);
        vm.prank(creator);
        vm.expectRevert("frozen");
        fleet.claimRewards(creator);

        vm.prank(creator);
        uint256 rescued = fleet.claimRewards(carol);
        assertEq(rescued, creatorOwed);
        assertEq(usdc.balanceOf(carol), creatorOwed);

        // 2. Reverting contract creator also never blocks buys or sells.
        RevertingCreator revCreator = new RevertingCreator();
        vm.prank(address(revCreator));
        KeyfleetInfluencer revFleet = factory.createDefaultInfluencerFleet(_defaultProfile(), "rev");

        (,,,, uint256 cost) = revFleet.quoteBuy(2);
        usdc.mint(bob, cost);
        vm.startPrank(bob);
        usdc.approve(address(revFleet), cost);
        revFleet.buyKeys(2, cost, bob, DEADLINE);
        (,,,, uint256 revNetOut) = revFleet.quoteSell(2);
        revFleet.sellKeys(2, revNetOut, bob, DEADLINE);
        vm.stopPrank();
        assertEq(usdc.balanceOf(bob), revNetOut);
    }

    function test_creatorCannotSellOrTransferGenesisKey() public {
        vm.startPrank(creator);
        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencer.InsufficientKeys.selector, 0, 1));
        fleet.sellKeys(1, 0, creator, DEADLINE);

        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencer.InsufficientKeys.selector, 0, 1));
        fleet.transferPaidKeys(alice, 1);
        vm.stopPrank();
    }

    function test_feeOnTransferTokenRevertsBuyKeys() public {
        FeeOnTransferUsdc fotUsdc = new FeeOnTransferUsdc();
        MockRegentRevenueStaking fotStaking = new MockRegentRevenueStaking(IERC20(address(fotUsdc)));
        KeyfleetInfluencerFactory fotFactory =
            new KeyfleetInfluencerFactory(IERC20(address(fotUsdc)), IRegentRevenueStaking(address(fotStaking)));

        vm.prank(creator);
        KeyfleetInfluencer fotFleet = fotFactory.createDefaultInfluencerFleet(_defaultProfile(), "");

        (,,,, uint256 cost) = fotFleet.quoteBuy(1);
        fotUsdc.mint(alice, cost);
        vm.startPrank(alice);
        fotUsdc.approve(address(fotFleet), cost);
        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencer.UnexpectedTransferAmount.selector, cost, cost - 1));
        fotFleet.buyKeys(1, cost, alice, DEADLINE);
        vm.stopPrank();
    }

    function test_reentrancyBlockedOnBuySellAndClaim() public {
        ReentrantUsdc rUsdc = new ReentrantUsdc();
        MockRegentRevenueStaking rStaking = new MockRegentRevenueStaking(IERC20(address(rUsdc)));
        KeyfleetInfluencerFactory rFactory =
            new KeyfleetInfluencerFactory(IERC20(address(rUsdc)), IRegentRevenueStaking(address(rStaking)));

        vm.prank(creator);
        KeyfleetInfluencer rFleet = rFactory.createDefaultInfluencerFleet(_defaultProfile(), "");

        (,,,, uint256 cost1) = rFleet.quoteBuy(2);
        rUsdc.mint(alice, cost1 * 2);
        vm.prank(alice);
        rUsdc.approve(address(rFleet), type(uint256).max);

        // Attempt re-entry during buyKeys
        rUsdc.arm(
            address(rFleet), abi.encodeWithSelector(KeyfleetInfluencer.buyKeys.selector, 1, cost1, alice, DEADLINE)
        );
        vm.prank(alice);
        rFleet.buyKeys(2, cost1, alice, DEADLINE);
        assertTrue(rUsdc.reentryAttempted());
        assertFalse(rUsdc.reentrySucceeded());
        assertEq(bytes4(rUsdc.reentryReturnData()), ReentrancyGuardTransient.ReentrancyGuardReentrantCall.selector);

        // Attempt re-entry during sellKeys
        rUsdc.arm(address(rFleet), abi.encodeWithSelector(KeyfleetInfluencer.sellKeys.selector, 1, 0, alice, DEADLINE));
        vm.prank(alice);
        rFleet.sellKeys(1, 0, alice, DEADLINE);
        assertTrue(rUsdc.reentryAttempted());
        assertFalse(rUsdc.reentrySucceeded());
        assertEq(bytes4(rUsdc.reentryReturnData()), ReentrancyGuardTransient.ReentrancyGuardReentrantCall.selector);

        // Attempt re-entry during claimRewards
        rUsdc.arm(address(rFleet), abi.encodeWithSelector(KeyfleetInfluencer.claimRewards.selector, creator));
        vm.prank(creator);
        rFleet.claimRewards(creator);
        assertTrue(rUsdc.reentryAttempted());
        assertFalse(rUsdc.reentrySucceeded());
        assertEq(bytes4(rUsdc.reentryReturnData()), ReentrancyGuardTransient.ReentrancyGuardReentrantCall.selector);
    }

    function test_slippageAndDeadlineReverts() public {
        (,,,, uint256 cost) = fleet.quoteBuy(2);
        usdc.mint(alice, cost);
        vm.startPrank(alice);
        usdc.approve(address(fleet), cost);

        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencer.Expired.selector, block.timestamp - 1));
        fleet.buyKeys(2, cost, alice, block.timestamp - 1);

        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencer.PriceAboveMax.selector, cost, cost - 1));
        fleet.buyKeys(2, cost - 1, alice, DEADLINE);

        vm.expectRevert(KeyfleetInfluencer.ZeroAddress.selector);
        fleet.buyKeys(2, cost, address(0), DEADLINE);

        fleet.buyKeys(2, cost, alice, DEADLINE);

        (,,,, uint256 netOut) = fleet.quoteSell(2);
        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencer.Expired.selector, block.timestamp - 1));
        fleet.sellKeys(2, netOut, alice, block.timestamp - 1);

        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencer.PayoutBelowMin.selector, netOut, netOut + 1));
        fleet.sellKeys(2, netOut + 1, alice, DEADLINE);

        vm.expectRevert(KeyfleetInfluencer.ZeroAddress.selector);
        fleet.sellKeys(2, netOut, address(0), DEADLINE);
        vm.stopPrank();
    }

    // --- transfers, delegation, profile, creator rotation ----------------

    function test_transferPaidKeysSettlesBothSides() public {
        _fundAndBuy(alice, alice, 4);
        // Bob buys 4 keys -> Alice accrues 4/5 of Bob's holdersFee.
        _fundAndBuy(bob, bob, 4);
        uint256 alicePreTransfer = fleet.pendingRewards(alice);
        assertGt(alicePreTransfer, 0);
        assertEq(fleet.pendingRewards(carol), 0);

        // Alice transfers 2 keys to Carol.
        vm.prank(alice);
        fleet.transferPaidKeys(carol, 2);

        assertEq(fleet.paidKeysOf(alice), 2);
        assertEq(fleet.paidKeysOf(carol), 2);
        assertTrue(fleet.hasAccess(carol));
        // Alice retains all pre-transfer rewards; Carol starts at 0.
        assertEq(fleet.claimableUsdc(alice), alicePreTransfer);
        assertEq(fleet.pendingRewards(carol), 0);

        // Next buy: totalKeys = 1 + 2 + 4 + 2 = 9. Alice and Carol now earn equal shares (2/9 each).
        (,, uint256 hFee3,,) = fleet.quoteBuy(3);
        _fundAndBuy(bob, bob, 3);
        assertApproxEqAbs(fleet.pendingRewards(alice) - alicePreTransfer, (hFee3 * 2) / 9, 1);
        assertApproxEqAbs(fleet.pendingRewards(carol), (hFee3 * 2) / 9, 1);

        // Invalid transfer checks.
        vm.startPrank(alice);
        vm.expectRevert(KeyfleetInfluencer.ZeroAddress.selector);
        fleet.transferPaidKeys(address(0), 1);

        vm.expectRevert(KeyfleetInfluencer.SelfTransfer.selector);
        fleet.transferPaidKeys(alice, 1);

        vm.expectRevert(KeyfleetInfluencer.ZeroAmount.selector);
        fleet.transferPaidKeys(carol, 0);

        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencer.InsufficientKeys.selector, 2, 3));
        fleet.transferPaidKeys(carol, 3);
        vm.stopPrank();
    }

    function test_delegationAccessAndClaimRewardsFor() public {
        _fundAndBuy(alice, alice, 3);
        _fundAndBuy(bob, bob, 3);

        assertFalse(fleet.hasDelegatedAccess(alice, agent));
        assertTrue(fleet.hasDelegatedAccess(alice, alice));

        // Unauthorized agent cannot claim.
        vm.prank(agent);
        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencer.NotAuthorizedDelegate.selector, alice, agent));
        fleet.claimRewardsFor(alice);

        // Alice authorizes agent.
        vm.prank(alice);
        fleet.setDelegate(agent, true);
        assertTrue(fleet.delegateOf(alice, agent));
        assertTrue(fleet.hasDelegatedAccess(alice, agent));

        // Agent claims for Alice -> USDC goes strictly to Alice, never agent!
        uint256 expected = fleet.pendingRewards(alice);
        assertGt(expected, 0);
        vm.prank(agent);
        uint256 claimed = fleet.claimRewardsFor(alice);
        assertEq(claimed, expected);
        assertEq(usdc.balanceOf(alice), expected);
        assertEq(usdc.balanceOf(agent), 0);

        // Agent cannot sell or transfer Alice's keys.
        vm.startPrank(agent);
        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencer.InsufficientKeys.selector, 0, 1));
        fleet.sellKeys(1, 0, agent, DEADLINE);
        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencer.InsufficientKeys.selector, 0, 1));
        fleet.transferPaidKeys(carol, 1);
        vm.stopPrank();

        // Revoking delegate removes access and blocks claimRewardsFor.
        vm.prank(alice);
        fleet.setDelegate(agent, false);
        assertFalse(fleet.hasDelegatedAccess(alice, agent));
        vm.prank(agent);
        vm.expectRevert(abi.encodeWithSelector(KeyfleetInfluencer.NotAuthorizedDelegate.selector, alice, agent));
        fleet.claimRewardsFor(alice);
    }

    function test_twoStepCreatorRotationSettlesGenesisKeyCleanly() public {
        _fundAndBuy(alice, alice, 3);
        uint256 oldCreatorAccrued = fleet.pendingRewards(creator);
        assertGt(oldCreatorAccrued, 0);

        // Non-creator cannot propose.
        vm.prank(alice);
        vm.expectRevert(KeyfleetInfluencer.OnlyCreator.selector);
        fleet.proposeCreator(bob);

        vm.prank(creator);
        vm.expectRevert(KeyfleetInfluencer.ZeroAddress.selector);
        fleet.proposeCreator(address(0));

        vm.prank(creator);
        fleet.proposeCreator(bob);
        assertEq(fleet.pendingCreator(), bob);

        // Non-pending cannot accept.
        vm.prank(alice);
        vm.expectRevert(KeyfleetInfluencer.OnlyPendingCreator.selector);
        fleet.acceptCreator();

        // Bob accepts creator sovereignty.
        vm.prank(bob);
        fleet.acceptCreator();

        assertEq(fleet.creator(), bob);
        assertEq(fleet.pendingCreator(), address(0));
        assertFalse(fleet.hasGenesisKey(creator));
        assertTrue(fleet.hasGenesisKey(bob));
        assertEq(fleet.keysOf(creator), 0);
        assertEq(fleet.keysOf(bob), 1);
        assertFalse(fleet.hasAccess(creator));
        assertTrue(fleet.hasAccess(bob));
        assertEq(fleet.totalKeys(), 4);

        // Old creator keeps previously accrued rewards and can still claim with 0 keys.
        assertEq(fleet.claimableUsdc(creator), oldCreatorAccrued);
        assertEq(fleet.pendingRewards(bob), 0);

        // Subsequent trade credits creatorFee and Genesis Key holder share to Bob, NOT old creator.
        (, uint256 cFee2, uint256 hFee2,,) = fleet.quoteBuy(2);
        _fundAndBuy(carol, carol, 2);

        assertEq(fleet.pendingRewards(creator), oldCreatorAccrued);
        assertApproxEqAbs(fleet.pendingRewards(bob), cFee2 + (hFee2 * 1) / 4, 1);

        // Old creator can claim prior balance; old creator loses profile update rights; Bob has them.
        vm.prank(creator);
        assertEq(fleet.claimRewards(creator), oldCreatorAccrued);

        KeyfleetInfluencer.Profile memory updated = KeyfleetInfluencer.Profile({
            name: "Renamed Fleet", description: "Updated by new creator", imageLink: "https://example.com/new.png"
        });
        vm.prank(creator);
        vm.expectRevert(KeyfleetInfluencer.OnlyCreator.selector);
        fleet.setProfile(updated);

        vm.prank(bob);
        fleet.setProfile(updated);
        assertEq(fleet.profile().name, "Renamed Fleet");
    }

    function test_directDonationReportedAsSurplusWithoutCorruptingAccounting() public {
        _fundAndBuy(alice, alice, 2);
        usdc.mint(address(fleet), 123_456);
        assertEq(fleet.surplusUsdc(), 123_456);
        assertEq(usdc.balanceOf(address(fleet)), fleet.accountedUsdc() + 123_456);
    }

    // --- fuzz tests ------------------------------------------------------

    function testFuzz_reserveAtMatchesSumAndNeverOverflows(uint256 basePrice, uint256 quadSlope, uint256 n) public {
        basePrice = bound(basePrice, fleet.MIN_BASE_PRICE(), fleet.MAX_BASE_PRICE());
        quadSlope = bound(quadSlope, fleet.MIN_QUAD_SLOPE(), fleet.MAX_QUAD_SLOPE());
        n = bound(n, 0, 80);

        KeyfleetInfluencer custom = factory.createInfluencerFleet(
            KeyfleetInfluencerFactory.CreateParams({
                basePrice: basePrice, quadSlope: quadSlope, profile: _defaultProfile(), personalFleetSlug: ""
            })
        );

        uint256 sum;
        for (uint256 s = 0; s < n; ++s) {
            sum += basePrice + quadSlope * s * s;
        }
        assertEq(custom.reserveAt(n), sum);
    }

    function testFuzz_roundTripBuySellAlwaysLosesFeesAndPreservesExactReserve(
        uint256 basePrice,
        uint256 quadSlope,
        uint256 preExisting,
        uint256 tradeAmount
    ) public {
        basePrice = bound(basePrice, fleet.MIN_BASE_PRICE(), fleet.MAX_BASE_PRICE());
        quadSlope = bound(quadSlope, fleet.MIN_QUAD_SLOPE(), fleet.MAX_QUAD_SLOPE());
        preExisting = bound(preExisting, 0, 20);
        tradeAmount = bound(tradeAmount, 1, 20);

        vm.prank(creator);
        KeyfleetInfluencer custom = factory.createInfluencerFleet(
            KeyfleetInfluencerFactory.CreateParams({
                basePrice: basePrice, quadSlope: quadSlope, profile: _defaultProfile(), personalFleetSlug: ""
            })
        );

        if (preExisting > 0) {
            (,,,, uint256 preCost) = custom.quoteBuy(preExisting);
            usdc.mint(bob, preCost);
            vm.startPrank(bob);
            usdc.approve(address(custom), preCost);
            custom.buyKeys(preExisting, preCost, bob, DEADLINE);
            vm.stopPrank();
        }

        // Alice buys `tradeAmount` keys, then immediately sells `tradeAmount` keys (including splitting 1 + rest).
        (uint256 buyPrincipal,,,, uint256 buyCost) = custom.quoteBuy(tradeAmount);
        usdc.mint(alice, buyCost);
        vm.startPrank(alice);
        usdc.approve(address(custom), buyCost);
        custom.buyKeys(tradeAmount, buyCost, alice, DEADLINE);

        assertEq(custom.curveReserve(), custom.reserveAt(preExisting + tradeAmount));

        uint256 totalReturned;
        uint256 firstLeg = tradeAmount > 1 ? 1 : tradeAmount;
        (,,,, uint256 out1) = custom.quoteSell(firstLeg);
        totalReturned += custom.sellKeys(firstLeg, out1, alice, DEADLINE);
        if (tradeAmount > firstLeg) {
            (,,,, uint256 out2) = custom.quoteSell(tradeAmount - firstLeg);
            totalReturned += custom.sellKeys(tradeAmount - firstLeg, out2, alice, DEADLINE);
        }
        vm.stopPrank();

        // Include any rewards Alice might have earned on remaining keys during partial exit.
        uint256 aliceRewards = custom.pendingRewards(alice);
        // Round-trip must ALWAYS be strictly negative EV (total returned + rewards < buyCost).
        assertLt(totalReturned + aliceRewards, buyCost);
        // Exact reserve symmetry after full round-trip.
        assertEq(custom.paidSupply(), preExisting);
        assertEq(custom.curveReserve(), custom.reserveAt(preExisting));
        assertEq(custom.reserveAt(preExisting + tradeAmount) - custom.reserveAt(preExisting), buyPrincipal);
        assertEq(usdc.balanceOf(address(custom)), custom.accountedUsdc());
    }

    function testFuzz_userRemainderNeverAmplifiesWhenBuyingMoreKeys(uint256 buyMore) public {
        buyMore = bound(buyMore, 1, 500);

        // Setup 3 holders (creator + alice + bob) so division by 3 produces non-zero sub-unit remainder.
        _fundAndBuy(alice, alice, 1);
        _fundAndBuy(bob, bob, 1);
        // Carol buys 1 key (principal = 1_040_000, holdersFee = 20_800; 20_800 % 3 == 1 -> fractional remainder!).
        _fundAndBuy(carol, carol, 1);

        // Alice settles by buying `buyMore` keys; remainder must NOT multiply by `buyMore`.
        uint256 alicePendingBefore = fleet.pendingRewards(alice);
        (,, uint256 hFee,,) = fleet.quoteBuy(buyMore);
        _fundAndBuy(alice, alice, buyMore);

        // Alice had 1 key out of 4 pre-buy keys, so she earns floor(hFee / 4) (+ at most 1 from prior remainder).
        uint256 alicePendingAfter = fleet.pendingRewards(alice);
        assertLe(alicePendingAfter - alicePendingBefore, (hFee / 4) + 1);

        // Everyone claims and check backing solvency.
        if (fleet.pendingRewards(creator) > 0) {
            vm.prank(creator);
            fleet.claimRewards(creator);
        }
        if (fleet.pendingRewards(alice) > 0) {
            vm.prank(alice);
            fleet.claimRewards(alice);
        }
        if (fleet.pendingRewards(bob) > 0) {
            vm.prank(bob);
            fleet.claimRewards(bob);
        }
        if (fleet.pendingRewards(carol) > 0) {
            vm.prank(carol);
            fleet.claimRewards(carol);
        }
        assertEq(usdc.balanceOf(address(fleet)), fleet.accountedUsdc());
    }
}
