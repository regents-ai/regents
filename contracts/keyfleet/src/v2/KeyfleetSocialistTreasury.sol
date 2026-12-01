// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuardTransient} from "@openzeppelin/contracts/utils/ReentrancyGuardTransient.sol";
import {TransientSlot} from "@openzeppelin/contracts/utils/TransientSlot.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {SafeCast} from "@openzeppelin/contracts/utils/math/SafeCast.sol";
import {KeyfleetManager} from "../KeyfleetManager.sol";
import {KeyfleetRewards} from "../KeyfleetRewards.sol";
import {FleetWiring, IKeyfleetFactory, KeyfleetWiring} from "../KeyfleetWiring.sol";
import {IRegentLBPStrategyV2} from "../interfaces/IRegentLBPStrategyV2.sol";
import {IRegentRevenueStaking} from "../interfaces/IRegentRevenueStaking.sol";
import {IRegentsAutolaunchFactoryV2} from "../interfaces/IRegentsAutolaunchFactoryV2.sol";

/// @title KeyfleetSocialistTreasury
/// @notice Governance-free Classic v2 Socialist Bleed treasury for one Keyfleet fleet.
/// @dev Drop-in replacement for v1 `KeyfleetTreasury` deployed through `KeyfleetFactory` via
/// `KeyfleetSocialistTreasuryDeployer`. Works with unmodified `KeyfleetManager` and
/// `KeyfleetRewards`.
///
/// Key properties:
/// - **Zero governance:** No proposal execution (`executeBatch`), no discretionary payments
///   (`pay`), no operator advances (`advance`/`returnAdvance`), no voted splits, no rate changes,
///   no OUSD admission, and no ERC-1271 signing.
/// - **Immutable 1% / day unconditional equal bleed:** Every mature key (`MANAGER.matureKeys()`,
///   `KEY_MATURITY = 2 days`) receives an identical `perKey` share across every bound asset
///   (`NATIVE` ETH, `REGENT`, `USDC`, and optionally one graduated `launchToken` bound once via
///   permissionless `bindLaunchToken`). No minimum balance floor: bleeds all the way down until
///   `perKey == 0`, and seamlessly resumes whenever agents or external revenue replenish balances.
/// - **Closed-form multi-day catch-up (`1 - 0.99^d`):** Missed days are never skipped. When `d`
///   whole days have elapsed since the anchor timestamp (capped at `MAX_CATCHUP_DAYS = 365` per
///   call), the treasury computes `retainedScale = ceil(0.99^d * 1e27)` in O(log d) fixed-point
///   arithmetic and `retainedBalance = ceil(balance * retainedScale / 1e27)`, so `bleedAmount =
///   balance - retainedBalance` always rounds down in favor of solvency (and for `d == 1`, equals
///   `(balance * 100) / 10_000` identically). `lastRunAt` advances by exact whole days
///   (`anchor + daysApplied * 1 days`) so keeper jitter never drifts the daily schedule, and gaps
///   exceeding 365 days catch up cleanly across multiple bounded-gas calls.
/// - **Pull-over-push solvency:** All distributions flow exclusively into `KeyfleetRewards`
///   (`fundSplitNative` / `fundSplit`) while the shared `SPLIT_IN_PROGRESS` transient storage flag
///   is set. Non-reverting `trySafeTransfer` with the EIP-150 63/64 gas guard and balance-delta
///   accounting ensure a reverting or fee-on-transfer token can never brick other bound assets.
contract KeyfleetSocialistTreasury is ReentrancyGuardTransient {
    using SafeERC20 for IERC20;
    using TransientSlot for *;

    /// @notice How native ETH is identified among bound split assets.
    address public constant NATIVE = address(0);
    /// @notice Immutable daily bleed rate in basis points: 1.00% per day.
    uint16 public constant DAILY_BLEED_BPS = 100;
    /// @notice Basis-point denominator (100% = 10,000 bps).
    uint256 public constant BPS_DENOMINATOR = 10_000;
    /// @notice Length of one bleed interval: 1 day.
    uint256 public constant SPLIT_INTERVAL = 1 days;
    /// @notice Maximum whole days applied in a single `runDailySplit` call (bounded gas).
    uint256 public constant MAX_CATCHUP_DAYS = 365;
    /// @notice Fixed-point scale (1e27) used for exact closed-form retention math.
    uint256 public constant RAY = 1e27;
    /// @notice Exact one-day retained fraction in 1e27 fixed-point: `(10_000 - 100) / 10_000 * 1e27`.
    uint256 public constant DAILY_RETENTION_RAY = 990_000_000_000_000_000_000_000_000;

    /// @notice Source tag attached to every protocol-share staking deposit:
    /// `keccak256("keyfleet.protocol_share")`.
    bytes32 public constant PROTOCOL_SHARE_TAG = keccak256("keyfleet.protocol_share");

    /// @dev Transient storage slot of the split-in-progress flag, matching `KeyfleetTreasury` so
    /// unmodified `KeyfleetRewards.onlySplit` accepts funding strictly from inside `runDailySplit`:
    /// `keccak256(abi.encode(uint256(keccak256("keyfleet.treasury.split_in_progress")) - 1)) & ~bytes32(uint256(0xff))`.
    bytes32 private constant SPLIT_IN_PROGRESS = 0xd9aca5cd3a42e97768814a58347bfab1c7bcba20bf1fb9c47c8b9d767310a900;

    /// @notice This fleet's `KeyfleetManager`.
    KeyfleetManager public immutable MANAGER;
    /// @notice This fleet's pull-based `KeyfleetRewards` ledger.
    KeyfleetRewards public immutable REWARDS;
    /// @notice This fleet's USDC token.
    IERC20 public immutable USDC;
    /// @notice REGENT revenue staking contract receiving the fleet's protocol share.
    IRegentRevenueStaking public immutable REGENT_STAKING;
    /// @notice REGENT token, a permanent bound asset of the daily bleed.
    IERC20 public immutable REGENT;
    /// @notice Pinned Autolaunch Revstake v2 factory whose graduated launches may be bound.
    IRegentsAutolaunchFactoryV2 public immutable AUTOLAUNCH;

    /// @notice Exact whole-day timestamp watermark of the last applied bleed; zero before first run.
    uint64 public lastRunAt;
    /// @notice The fleet's bound Autolaunch token once bound, zero until then.
    IERC20 public launchToken;
    /// @notice The Autolaunch launch id bound to `launchToken`, zero until then.
    uint256 public launchId;

    /// @notice Only this fleet's manager may deposit the protocol share.
    error OnlyManager();
    /// @notice A zero-amount protocol share deposit was attempted.
    error ZeroAmount();
    /// @notice Staking did not pull the exact approved USDC amount.
    error StakingDepositFailed(uint256 amount, uint256 received);
    /// @notice Less than one full day has elapsed since the current bleed anchor (or no key minted).
    error SplitNotDue(uint256 opensAt);
    /// @notice No mature keys exist yet; the bleed schedule does not burn days without recipients.
    error NoMatureKeys();
    /// @notice A bound token transfer ran out of gas (EIP-150 63/64 guard); retry with more gas.
    error SplitOutOfGas();
    /// @notice A launch token has already been bound for this treasury.
    error LaunchTokenAlreadyBound();
    /// @notice The Autolaunch does not name this treasury as its treasury.
    error NotOwnLaunch(uint256 launchId);
    /// @notice The Autolaunch has not graduated.
    error LaunchNotGraduated(uint256 launchId);
    /// @notice The launch subject token is zero or duplicates an already bound asset (USDC/REGENT).
    error LaunchTokenInvalid(address token);

    /// @notice The daily bleed ran for `daysApplied` whole days across `keys` mature keys at `bps`.
    event DailySplitRun(uint256 daysApplied, uint256 keys, uint256 bps, uint64 newLastRunAt);
    /// @notice One bound asset distributed `perKey` to each of `keys` mature keys from `balance`.
    event SplitAllocated(address indexed asset, uint256 balance, uint256 perKey, uint256 keys);
    /// @notice One bound asset had `perKey == 0` (either before transfer or after fee-on-transfer delta).
    event SplitSkipped(address indexed asset, uint256 balance);
    /// @notice One bound ERC-20 refused transfer to `REWARDS`, so it was skipped while others ran.
    event SplitTransferFailed(address indexed asset, uint256 amount);
    /// @notice A graduated Autolaunch token was permanently bound as the 4th daily bleed asset.
    event LaunchTokenBound(uint256 indexed launchId, address indexed token);

    /// @notice Binds this treasury to its fleet from the factory's transient wiring.
    constructor() {
        (IKeyfleetFactory factory, FleetWiring memory wiring) = KeyfleetWiring.read();
        KeyfleetWiring.requireSelf(wiring.treasury);
        MANAGER = KeyfleetManager(wiring.manager);
        REWARDS = KeyfleetRewards(wiring.rewards);
        USDC = factory.USDC();
        REGENT_STAKING = factory.REGENT_STAKING();
        REGENT = factory.REGENT();
        AUTOLAUNCH = factory.AUTOLAUNCH();
    }

    /// @notice Accepts native ETH directly from agents, revenue streams, or donors.
    receive() external payable {}

    /// @notice Whether this treasury is currently inside `runDailySplit`.
    /// @dev Checked by `KeyfleetRewards.onlySplit` to authorize split funding.
    function splitInProgress() external view returns (bool) {
        return SPLIT_IN_PROGRESS.asBoolean().tload();
    }

    /// @notice Deposits `amount` USDC forwarded by `MANAGER` into REGENT revenue staking.
    /// @dev Only `MANAGER` may call this, inside `KeyfleetManager.sendProtocolShare`. Approval is
    /// exact and verified fully consumed so no dangling allowance ever remains.
    function depositProtocolShare(uint256 amount) external nonReentrant {
        if (msg.sender != address(MANAGER)) revert OnlyManager();
        if (amount == 0) revert ZeroAmount();
        USDC.forceApprove(address(REGENT_STAKING), amount);
        uint256 received =
            REGENT_STAKING.depositUSDC(amount, PROTOCOL_SHARE_TAG, bytes32(uint256(uint160(address(MANAGER)))));
        if (received != amount || USDC.allowance(address(this), address(REGENT_STAKING)) != 0) {
            revert StakingDepositFailed(amount, received);
        }
    }

    /// @notice Permissionlessly binds one graduated Autolaunch token naming this treasury.
    /// @dev Bound once and immutable thereafter. Rejects zero address, `USDC`, and `REGENT` so no
    /// asset can ever be double-bled in a single split call.
    /// @param id The launch id on the pinned `AUTOLAUNCH` factory.
    function bindLaunchToken(uint256 id) external nonReentrant {
        if (address(launchToken) != address(0)) revert LaunchTokenAlreadyBound();
        IRegentsAutolaunchFactoryV2.Launch memory launched = AUTOLAUNCH.launches(id);
        if (launched.treasury != address(this)) revert NotOwnLaunch(id);
        if (AUTOLAUNCH.strategy().distribution(launched.auction).lifecycle != IRegentLBPStrategyV2.Lifecycle.Graduated)
        {
            revert LaunchNotGraduated(id);
        }
        IERC20 token = IERC20(launched.subject);
        if (address(token) == address(0) || token == USDC || token == REGENT) {
            revert LaunchTokenInvalid(address(token));
        }
        launchToken = token;
        launchId = id;
        emit LaunchTokenBound(id, address(token));
    }

    /// @notice Permissionlessly executes the unconditional 1%/day equal bleed across all mature keys.
    /// @dev Applies closed-form `1 - 0.99^daysApplied` decay for up to `MAX_CATCHUP_DAYS` (365)
    /// elapsed whole days per call, advancing `lastRunAt` by exact multiples of `1 days` so
    /// sub-day keeper jitter never drifts the schedule. Reverts if less than 1 day has elapsed
    /// since `anchorTimestamp()` or if zero keys are mature.
    function runDailySplit() external nonReentrant {
        uint256 anchor = anchorTimestamp();
        uint256 opensAt = anchor == 0 ? 0 : anchor + SPLIT_INTERVAL;
        if (opensAt == 0 || block.timestamp < opensAt) revert SplitNotDue(opensAt);

        uint256 keys = MANAGER.matureKeys();
        if (keys == 0) revert NoMatureKeys();

        uint256 elapsedDays = (block.timestamp - anchor) / SPLIT_INTERVAL;
        uint256 daysApplied = Math.min(elapsedDays, MAX_CATCHUP_DAYS);
        uint64 newLastRunAt = SafeCast.toUint64(anchor + daysApplied * SPLIT_INTERVAL);
        uint256 scale = retainedScale(daysApplied);

        // EFFECTS before INTERACTIONS.
        lastRunAt = newLastRunAt;

        TransientSlot.BooleanSlot flag = SPLIT_IN_PROGRESS.asBoolean();
        flag.tstore(true);

        emit DailySplitRun(daysApplied, keys, DAILY_BLEED_BPS, newLastRunAt);

        _splitAsset(NATIVE, address(this).balance, keys, scale);
        _splitAsset(address(REGENT), REGENT.balanceOf(address(this)), keys, scale);
        _splitAsset(address(USDC), USDC.balanceOf(address(this)), keys, scale);
        IERC20 launched = launchToken;
        if (address(launched) != address(0)) {
            _splitAsset(address(launched), launched.balanceOf(address(this)), keys, scale);
        }

        flag.tstore(false);
    }

    // --- views -----------------------------------------------------------

    /// @notice Bound assets distributed by `runDailySplit`, in execution order:
    /// `NATIVE` (ETH), `REGENT`, `USDC`, and `launchToken` once bound.
    function splitAssets() external view returns (address[] memory assets) {
        IERC20 launched = launchToken;
        uint256 count = address(launched) != address(0) ? 4 : 3;
        assets = new address[](count);
        assets[0] = NATIVE;
        assets[1] = address(REGENT);
        assets[2] = address(USDC);
        if (address(launched) != address(0)) assets[3] = address(launched);
    }

    /// @notice Timestamp anchor from which elapsed whole bleed days are measured.
    /// @dev Before the first run, anchored at `firstMintAt + KEY_MATURITY` so Day 1 begins once
    /// key 1 is mature and zero days are burned before maturity. Zero before any key is minted.
    function anchorTimestamp() public view returns (uint256) {
        uint256 last = lastRunAt;
        if (last != 0) return last;
        uint256 firstMintAt = MANAGER.firstMintAt();
        if (firstMintAt == 0) return 0;
        return firstMintAt + MANAGER.VOTES().KEY_MATURITY();
    }

    /// @notice Earliest timestamp when `runDailySplit` may next execute; zero before first mint.
    function nextRunAt() public view returns (uint256) {
        uint256 anchor = anchorTimestamp();
        if (anchor == 0) return 0;
        return anchor + SPLIT_INTERVAL;
    }

    /// @notice Total whole days currently eligible for catch-up bleed (uncapped).
    function pendingDays() public view returns (uint256) {
        uint256 anchor = anchorTimestamp();
        if (anchor == 0 || block.timestamp < anchor + SPLIT_INTERVAL) return 0;
        return (block.timestamp - anchor) / SPLIT_INTERVAL;
    }

    /// @notice Closed-form retained multiplier `(0.99)^daysCount` in 1e27 fixed-point, rounded UP
    /// at every squaring/multiplication step so distributed bleed always rounds down.
    function retainedScale(uint256 daysCount) public pure returns (uint256 result) {
        result = RAY;
        uint256 base = DAILY_RETENTION_RAY;
        while (daysCount != 0) {
            if ((daysCount & 1) != 0) {
                result = Math.mulDiv(result, base, RAY, Math.Rounding.Ceil);
            }
            daysCount >>= 1;
            if (daysCount != 0) {
                base = Math.mulDiv(base, base, RAY, Math.Rounding.Ceil);
            }
        }
    }

    /// @notice Exact bleed amount for `balance` over `daysCount` whole days, rounded down in favor
    /// of solvency: `balance - ceil(balance * retainedScale(daysCount) / RAY)`.
    /// @dev For `daysCount == 1`, identically equals `(balance * 100) / 10_000`.
    function previewBleed(uint256 balance, uint256 daysCount) public pure returns (uint256) {
        if (balance == 0 || daysCount == 0) return 0;
        uint256 retained = Math.mulDiv(balance, retainedScale(daysCount), RAY, Math.Rounding.Ceil);
        return balance - retained;
    }

    // --- internals -------------------------------------------------------

    /// @dev Computes `bleedAmount` and `perKey` for a single bound asset and funds `REWARDS`.
    /// A reverting ERC-20 transfer is skipped (unless starved of gas under EIP-150 63/64); a
    /// fee-on-transfer / short-delivering token scales `perKey` down to the actual unbacked delta
    /// held by `REWARDS` so solvency invariants always hold.
    function _splitAsset(address asset, uint256 balance, uint256 keys, uint256 scale) private {
        uint256 bleedAmount = balance == 0 ? 0 : balance - Math.mulDiv(balance, scale, RAY, Math.Rounding.Ceil);
        uint256 perKey = bleedAmount / keys;
        if (perKey == 0) {
            emit SplitSkipped(asset, balance);
            return;
        }
        uint256 allocated = perKey * keys;
        if (asset == NATIVE) {
            REWARDS.fundSplitNative{value: allocated}(perKey, keys);
        } else {
            uint256 gasBefore = gasleft();
            if (!IERC20(asset).trySafeTransfer(address(REWARDS), allocated)) {
                if (gasleft() < gasBefore / 63) revert SplitOutOfGas();
                emit SplitTransferFailed(asset, allocated);
                return;
            }
            uint256 held = IERC20(asset).balanceOf(address(REWARDS));
            uint256 owed = REWARDS.backed(asset);
            perKey = held > owed ? Math.min(perKey, (held - owed) / keys) : 0;
            if (perKey == 0) {
                emit SplitSkipped(asset, balance);
                return;
            }
            REWARDS.fundSplit(asset, perKey, keys);
        }
        emit SplitAllocated(asset, balance, perKey, keys);
    }
}
