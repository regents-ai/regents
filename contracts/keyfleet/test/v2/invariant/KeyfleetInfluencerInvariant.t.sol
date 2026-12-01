// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IRegentRevenueStaking} from "../../../src/interfaces/IRegentRevenueStaking.sol";
import {KeyfleetInfluencer} from "../../../src/v2/KeyfleetInfluencer.sol";
import {KeyfleetInfluencerFactory} from "../../../src/v2/KeyfleetInfluencerFactory.sol";
import {MockRegentRevenueStaking} from "../mocks/MockRegentRevenueStaking.sol";
import {MockToken} from "../mocks/MockToken.sol";

/// @dev Drives arbitrary interleaved buys, sells, transfers, claims, delegated claims, creator
///      rotations, staking pauses/flushes, donations, and full liquidations on a `KeyfleetInfluencer`.
contract InfluencerHandler is Test {
    uint256 internal constant DEADLINE = 10_000_000;

    KeyfleetInfluencer public immutable fleet;
    MockToken public immutable usdc;
    MockRegentRevenueStaking public immutable staking;

    address[6] public actors;
    address public immutable agent;

    uint256 public ghostDonatedUsdc;
    uint256 public ghostTotalBuys;
    uint256 public ghostTotalSells;
    uint256 public ghostTotalClaims;
    uint256 public ghostTotalFlushes;
    uint256 public ghostTotalRotations;

    constructor(
        KeyfleetInfluencer fleet_,
        MockToken usdc_,
        MockRegentRevenueStaking staking_,
        address[6] memory actors_,
        address agent_
    ) {
        fleet = fleet_;
        usdc = usdc_;
        staking = staking_;
        actors = actors_;
        agent = agent_;
    }

    function _actor(uint256 seed) private view returns (address) {
        return actors[seed % actors.length];
    }

    function buy(uint256 buyerSeed, uint256 receiverSeed, uint256 amount) external {
        amount = bound(amount, 1, 15);
        if (fleet.paidSupply() + amount > 200) return;

        address buyer = _actor(buyerSeed);
        address receiver = _actor(receiverSeed);
        (,,,, uint256 totalCost) = fleet.quoteBuy(amount);

        usdc.mint(buyer, totalCost);
        vm.startPrank(buyer);
        usdc.approve(address(fleet), totalCost);
        fleet.buyKeys(amount, totalCost, receiver, DEADLINE);
        vm.stopPrank();

        ghostTotalBuys++;
    }

    function sell(uint256 sellerSeed, uint256 recipientSeed, uint256 amount) external {
        address seller = _actor(sellerSeed);
        uint256 held = fleet.paidKeysOf(seller);
        if (held == 0) return;

        amount = bound(amount, 1, held);
        address recipient = _actor(recipientSeed);
        (,,,, uint256 netPayout) = fleet.quoteSell(amount);

        vm.prank(seller);
        uint256 received = fleet.sellKeys(amount, netPayout, recipient, DEADLINE);
        assertEq(received, netPayout);

        ghostTotalSells++;
    }

    function transferKeys(uint256 fromSeed, uint256 toSeed, uint256 amount) external {
        address from = _actor(fromSeed);
        address to = _actor(toSeed);
        if (from == to) return;

        uint256 held = fleet.paidKeysOf(from);
        if (held == 0) return;

        amount = bound(amount, 1, held);
        vm.prank(from);
        fleet.transferPaidKeys(to, amount);
    }

    function claim(uint256 holderSeed, uint256 recipientSeed) external {
        address holder = _actor(holderSeed);
        address recipient = _actor(recipientSeed);
        uint256 expected = fleet.pendingRewards(holder);
        if (expected == 0) return;

        uint256 balBefore = usdc.balanceOf(recipient);
        vm.prank(holder);
        uint256 claimed = fleet.claimRewards(recipient);
        assertEq(claimed, expected);
        assertEq(usdc.balanceOf(recipient) - balBefore, expected);
        assertEq(fleet.pendingRewards(holder), 0);

        ghostTotalClaims++;
    }

    function delegateClaim(uint256 holderSeed) external {
        address holder = _actor(holderSeed);
        uint256 expected = fleet.pendingRewards(holder);
        if (expected == 0) return;

        vm.prank(holder);
        fleet.setDelegate(agent, true);

        uint256 holderBalBefore = usdc.balanceOf(holder);
        uint256 agentBalBefore = usdc.balanceOf(agent);

        vm.prank(agent);
        uint256 claimed = fleet.claimRewardsFor(holder);
        assertEq(claimed, expected);
        assertEq(usdc.balanceOf(holder) - holderBalBefore, expected);
        assertEq(usdc.balanceOf(agent), agentBalBefore);

        ghostTotalClaims++;
    }

    function flush() external {
        if (staking.paused()) return;
        uint256 owed = fleet.stakersFeeOwed();
        if (owed == 0) return;

        uint256 flushed = fleet.flushStakerFees();
        assertEq(flushed, owed);
        assertEq(fleet.stakersFeeOwed(), 0);
        ghostTotalFlushes++;
    }

    function toggleStakingPause() external {
        staking.setPaused(!staking.paused());
    }

    function rotateCreator(uint256 newCreatorSeed) external {
        address current = fleet.creator();
        address next = _actor(newCreatorSeed);
        if (next == current) return;

        vm.prank(current);
        fleet.proposeCreator(next);
        vm.prank(next);
        fleet.acceptCreator();

        assertEq(fleet.creator(), next);
        ghostTotalRotations++;
    }

    function donate(uint256 amount) external {
        amount = bound(amount, 1, 10_000);
        usdc.mint(address(fleet), amount);
        ghostDonatedUsdc += amount;
    }

    /// @dev Fully unwinds every subscriber's paid keys back to `paidSupply == 0`, claims all
    ///      rewards, and flushes staker fees if unpaused, proving zero stranded curve reserve.
    function fullUnwind() external {
        for (uint256 i = 0; i < actors.length; ++i) {
            uint256 held = fleet.paidKeysOf(actors[i]);
            if (held > 0) {
                (,,,, uint256 netOut) = fleet.quoteSell(held);
                vm.prank(actors[i]);
                fleet.sellKeys(held, netOut, actors[i], DEADLINE);
                ghostTotalSells++;
            }
        }
        assertEq(fleet.paidSupply(), 0);
        assertEq(fleet.curveReserve(), 0);

        for (uint256 i = 0; i < actors.length; ++i) {
            uint256 pending = fleet.pendingRewards(actors[i]);
            if (pending > 0) {
                vm.prank(actors[i]);
                uint256 claimed = fleet.claimRewards(actors[i]);
                assertEq(claimed, pending);
                ghostTotalClaims++;
            }
        }

        if (!staking.paused() && fleet.stakersFeeOwed() > 0) {
            fleet.flushStakerFees();
            ghostTotalFlushes++;
        }
    }
}

/// @notice Stateful invariant suite proving exact curve reserve equality, Genesis Key supply
///         conservation, USDC solvency, and zero reward over-claims under arbitrary sequences.
/// forge-config: default.invariant.runs = 128
/// forge-config: default.invariant.depth = 64
/// forge-config: deep.invariant.runs = 256
/// forge-config: deep.invariant.depth = 100
contract KeyfleetInfluencerInvariantTest is Test {
    MockToken internal usdc;
    MockRegentRevenueStaking internal staking;
    KeyfleetInfluencerFactory internal factory;
    KeyfleetInfluencer internal fleet;
    InfluencerHandler internal handler;

    address[6] internal actors;

    function setUp() public {
        vm.warp(1_000_000);
        usdc = new MockToken("USD Coin", "USDC");
        staking = new MockRegentRevenueStaking(IERC20(address(usdc)));
        factory = new KeyfleetInfluencerFactory(IERC20(address(usdc)), IRegentRevenueStaking(address(staking)));

        actors = [
            makeAddr("creator"),
            makeAddr("alice"),
            makeAddr("bob"),
            makeAddr("carol"),
            makeAddr("dave"),
            makeAddr("erin")
        ];

        vm.prank(actors[0]);
        fleet = factory.createDefaultInfluencerFleet(
            KeyfleetInfluencer.Profile({
                name: "Invariant Fleet",
                description: "Stateful invariant test",
                imageLink: "https://example.com/inv.png"
            }),
            "invariant-personal"
        );

        handler = new InfluencerHandler(fleet, usdc, staking, actors, makeAddr("agent"));
        targetContract(address(handler));
    }

    function invariant_exactCurveReserveMatchesClosedFormIntegral() public view {
        uint256 supply = fleet.paidSupply();
        assertLe(supply, fleet.MAX_PAID_SUPPLY());
        assertEq(fleet.curveReserve(), fleet.reserveAt(supply));
    }

    function invariant_genesisKeyAndTotalKeyConservation() public view {
        uint256 sumPaid;
        uint256 sumTotal;
        uint256 genesisHolders;
        address currentCreator = fleet.creator();

        for (uint256 i = 0; i < actors.length; ++i) {
            address actor = actors[i];
            sumPaid += fleet.paidKeysOf(actor);
            sumTotal += fleet.keysOf(actor);
            if (fleet.hasGenesisKey(actor)) {
                genesisHolders++;
                assertEq(actor, currentCreator);
                assertTrue(fleet.hasAccess(actor));
            }
        }

        assertEq(genesisHolders, 1);
        assertEq(sumPaid, fleet.paidSupply());
        assertEq(sumTotal, fleet.totalKeys());
        assertEq(fleet.totalKeys(), 1 + fleet.paidSupply());
        assertGe(fleet.totalKeys(), 1);
    }

    function invariant_usdcSolvencyAndExactAccounting() public view {
        uint256 balance = usdc.balanceOf(address(fleet));
        uint256 accounted = fleet.curveReserve() + fleet.rewardsBacking() + fleet.stakersFeeOwed();

        assertEq(accounted, fleet.accountedUsdc());
        assertGe(balance, accounted);
        assertEq(balance, accounted + handler.ghostDonatedUsdc());
        assertEq(fleet.surplusUsdc(), handler.ghostDonatedUsdc());
    }

    function invariant_rewardsBackingNeverUnderfundedAndScaledConservation() public view {
        uint256 precision = fleet.PRECISION();
        uint256 currentIndex = fleet.rewardPerKeyIndex();

        uint256 sumPending;
        uint256 totalScaledLiability;

        for (uint256 i = 0; i < actors.length; ++i) {
            address actor = actors[i];
            sumPending += fleet.pendingRewards(actor);

            uint256 rem = fleet.userRemainder(actor);
            assertLt(rem, precision);

            uint256 uIndex = fleet.userIndex(actor);
            assertLe(uIndex, currentIndex);

            totalScaledLiability += fleet.claimableUsdc(actor) * precision + rem + fleet.keysOf(actor)
            * (currentIndex - uIndex);
        }

        assertLe(sumPending, fleet.rewardsBacking());
        assertLe(totalScaledLiability, fleet.rewardsBacking() * precision);
    }

    function invariant_bytecodeWithinEip170() public view {
        assertLt(address(fleet).code.length, 24_576);
        assertLt(address(factory).code.length, 24_576);
    }
}
