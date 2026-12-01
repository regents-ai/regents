// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuardTransient} from "@openzeppelin/contracts/utils/ReentrancyGuardTransient.sol";
import {IRegentRevenueStaking} from "../interfaces/IRegentRevenueStaking.sol";

/// @title KeyfleetInfluencer
/// @notice Sovereign creator Influencer Fleet with a shallow quadratic USDC bonding curve,
///         permanent non-sellable Creator Genesis Key, and exact 2% Creator / 2% Key Holders /
///         1% REGENT Stakers fee routing on every buy and sell.
/// @dev Zero DAO treasury, zero governance, zero pause, zero upgradeability. The creator owns
///      Genesis Key #1 (always present so `totalKeys() == 1 + paidSupply >= 1`), updates the
///      public profile, and may transfer creator sovereignty via 2-step `proposeCreator` /
///      `acceptCreator`. The creator can never touch `curveReserve`, alter curve/fee parameters,
///      or block subscriber sells.
///
///      Pricing & exact reserve:
///      For 0-indexed paid subscriber step `s = 0, 1, 2, ...`:
///          P(s) = BASE_PRICE + QUAD_SLOPE * s^2
///      Exact closed-form reserve for `n = paidSupply` paid keys:
///          R(n) = n * BASE_PRICE + QUAD_SLOPE * ((n - 1) * n * (2n - 1)) / 6
///      with R(0) = 0. `(n - 1) * n * (2n - 1)` is always an exact multiple of 6, so division
///      before multiplying by `QUAD_SLOPE` introduces zero rounding loss and preserves
///      `curveReserve == reserveAt(paidSupply)` identically across all batch sizes.
///
///      Rewards & pull-over-push solvency:
///      Holder fees are distributed via a `PRECISION`-scaled cumulative index (`rewardPerKeyIndex`).
///      Each account tracks a watermark (`userIndex`) and an unamplified sub-unit remainder
///      (`userRemainder < PRECISION`). Settling advances `userIndex` to `rewardPerKeyIndex` while
///      preserving `userRemainder`, guaranteeing exact conservation across arbitrary balance
///      changes and ensuring `rewardsBacking` can never be over-claimed.
contract KeyfleetInfluencer is ReentrancyGuardTransient {
    using SafeERC20 for IERC20;

    /// @notice Public metadata for an Influencer Fleet.
    /// @param name 1 to 100 bytes.
    /// @param description Up to 2,000 bytes.
    /// @param imageLink Up to 512 bytes.
    struct Profile {
        string name;
        string description;
        string imageLink;
    }

    /// @notice Decimals required on the USDC token.
    uint8 public constant USDC_DECIMALS = 6;
    /// @notice Permanent non-sellable Creator Genesis Key count.
    uint256 public constant MIN_TOTAL_KEYS = 1;
    /// @notice Minimum allowed base price (0.10 USDC).
    uint256 public constant MIN_BASE_PRICE = 100_000;
    /// @notice Maximum allowed base price (1,000 USDC).
    uint256 public constant MAX_BASE_PRICE = 1_000_000_000;
    /// @notice Minimum allowed quadratic slope (0.0001 USDC per s^2).
    uint256 public constant MIN_QUAD_SLOPE = 100;
    /// @notice Maximum allowed quadratic slope (1.00 USDC per s^2).
    uint256 public constant MAX_QUAD_SLOPE = 1_000_000;
    /// @notice Hard ceiling on paid subscriber keys to prevent any arithmetic overflow.
    uint256 public constant MAX_PAID_SUPPLY = 1_000_000;

    /// @notice Creator fee in basis points (2%).
    uint256 public constant CREATOR_FEE_BPS = 200;
    /// @notice Key holders fee in basis points (2%).
    uint256 public constant HOLDERS_FEE_BPS = 200;
    /// @notice REGENT stakers fee in basis points (1%).
    uint256 public constant STAKERS_FEE_BPS = 100;
    /// @notice Basis-point denominator (100%).
    uint256 public constant BPS_DENOMINATOR = 10_000;
    /// @notice Fixed-point scale for `rewardPerKeyIndex` and per-account remainders.
    uint256 public constant PRECISION = 1e27;

    /// @notice Maximum byte length of `Profile.name`.
    uint256 public constant MAX_NAME_BYTES = 100;
    /// @notice Maximum byte length of `Profile.description`.
    uint256 public constant MAX_DESCRIPTION_BYTES = 2000;
    /// @notice Maximum byte length of `Profile.imageLink`.
    uint256 public constant MAX_IMAGE_LINK_BYTES = 512;
    /// @notice Maximum byte length of `personalFleetSlug`.
    uint256 public constant MAX_SLUG_BYTES = 100;

    /// @notice Source tag passed to `IRegentRevenueStaking.depositUSDC`.
    bytes32 public constant INFLUENCER_STAKER_TAG = keccak256("keyfleet.influencer.staker_fee");

    /// @notice Factory that deployed this fleet (`address(0)` if deployed directly).
    address public immutable FACTORY;
    /// @notice Sequential factory id (`0` if deployed directly).
    uint256 public immutable INFLUENCER_ID;
    /// @notice 6-decimal USDC token used for curve liquidity and fees.
    IERC20 public immutable USDC;
    /// @notice REGENT revenue staking contract receiving the 1% staker fee.
    IRegentRevenueStaking public immutable REGENT_STAKING;
    /// @notice Immutable starting price P(0) in atomic USDC.
    uint256 public immutable BASE_PRICE;
    /// @notice Immutable quadratic slope coefficient in atomic USDC per s^2.
    uint256 public immutable QUAD_SLOPE;

    /// @notice Sovereign creator holding the permanent non-sellable Genesis Key.
    address public creator;
    /// @notice Proposed replacement creator awaiting `acceptCreator()`.
    address public pendingCreator;
    /// @notice Number of paid subscriber keys currently outstanding.
    uint256 public paidSupply;
    /// @notice Exact USDC reserve backing all outstanding paid keys (`== reserveAt(paidSupply)`).
    uint256 public curveReserve;
    /// @notice Total USDC earmarked for creator fees, settled credits, and unsettled holder accruals.
    uint256 public rewardsBacking;
    /// @notice Accumulated 1% staker fees awaiting permissionless `flushStakerFees()`.
    uint256 public stakersFeeOwed;
    /// @notice Cumulative holder fee per key, scaled by `PRECISION`.
    uint256 public rewardPerKeyIndex;

    /// @notice Paid subscriber keys held by each account (excludes the Creator Genesis Key).
    mapping(address account => uint256 keys) public paidKeysOf;
    /// @notice Settled USDC rewards ready for pull withdrawal.
    mapping(address account => uint256 amount) public claimableUsdc;
    /// @notice Last `rewardPerKeyIndex` settled for each account.
    mapping(address account => uint256 index) public userIndex;
    /// @notice Unamplified sub-unit reward remainder (`< PRECISION`) carried across settlements.
    mapping(address account => uint256 remainder) public userRemainder;
    /// @notice Agent delegation flags allowing an agent to read/participate or claim to `holder`.
    mapping(address holder => mapping(address agent => bool authorized)) public delegateOf;

    Profile private _profile;
    string private _personalFleetSlug;

    error ZeroAddress();
    error ZeroAmount();
    error SelfTransfer();
    error OnlyCreator();
    error OnlyPendingCreator();
    error NotAuthorizedDelegate(address holder, address caller);
    error BindingMissing(address binding);
    error UsdcDecimalsWrong(uint8 decimals);
    error BasePriceOutOfBounds(uint256 basePrice);
    error QuadSlopeOutOfBounds(uint256 quadSlope);
    error ProfileInvalid();
    error SlugTooLong(uint256 length);
    error Expired(uint256 deadline);
    error MaxSupplyExceeded(uint256 currentSupply, uint256 requestedAmount);
    error InsufficientSupply(uint256 availableSupply, uint256 requestedAmount);
    error InsufficientKeys(uint256 availableKeys, uint256 requestedAmount);
    error PriceAboveMax(uint256 totalCost, uint256 maxTotalCost);
    error PayoutBelowMin(uint256 netPayout, uint256 minNetPayout);
    error UnexpectedTransferAmount(uint256 expected, uint256 actual);
    error NothingToClaim();
    error NothingToFlush();
    error StakingDepositFailed(uint256 expected, uint256 received);

    event ProfileUpdated(string name, string description, string imageLink);
    event CreatorProposed(address indexed currentCreator, address indexed proposedCreator);
    event CreatorChanged(address indexed previousCreator, address indexed newCreator);
    event DelegateUpdated(address indexed holder, address indexed agent, bool authorized);
    event HolderFeesDistributed(uint256 amount, uint256 eligibleKeys, uint256 newIndex);
    event RewardsSettled(address indexed account, uint256 amount);
    event RewardsClaimed(address indexed holder, address indexed recipient, address indexed caller, uint256 amount);
    event StakerFeesFlushed(address indexed caller, uint256 amount);
    event PaidKeysTransferred(address indexed from, address indexed to, uint256 amount);
    event KeysBought(
        address indexed buyer,
        address indexed receiver,
        uint256 amount,
        uint256 principal,
        uint256 creatorFee,
        uint256 holdersFee,
        uint256 stakersFee,
        uint256 totalCost
    );
    event KeysSold(
        address indexed seller,
        address indexed recipient,
        uint256 amount,
        uint256 principal,
        uint256 creatorFee,
        uint256 holdersFee,
        uint256 stakersFee,
        uint256 netPayout
    );

    modifier onlyCreator() {
        if (msg.sender != creator) revert OnlyCreator();
        _;
    }

    /// @notice Deploys an Influencer Fleet with immutable curve parameters and Creator Genesis Key #1.
    /// @param factory_ Deploying factory (`address(0)` when deployed standalone).
    /// @param influencerId_ Factory-assigned id (`0` when deployed standalone).
    /// @param creator_ Sovereign creator receiving Genesis Key #1.
    /// @param usdc_ 6-decimal USDC token contract.
    /// @param regentStaking_ REGENT revenue staking contract.
    /// @param basePrice_ Starting price P(0) within `[MIN_BASE_PRICE, MAX_BASE_PRICE]`.
    /// @param quadSlope_ Quadratic slope within `[MIN_QUAD_SLOPE, MAX_QUAD_SLOPE]`.
    /// @param profile_ Initial fleet profile metadata.
    /// @param personalFleetSlug_ Optional slug of the Personal Fleet being graduated/forked.
    constructor(
        address factory_,
        uint256 influencerId_,
        address creator_,
        IERC20 usdc_,
        IRegentRevenueStaking regentStaking_,
        uint256 basePrice_,
        uint256 quadSlope_,
        Profile memory profile_,
        string memory personalFleetSlug_
    ) {
        if (creator_ == address(0)) revert ZeroAddress();
        if (address(usdc_).code.length == 0) revert BindingMissing(address(usdc_));
        if (address(regentStaking_).code.length == 0) revert BindingMissing(address(regentStaking_));
        uint8 usdcDecimals = IERC20Metadata(address(usdc_)).decimals();
        if (usdcDecimals != USDC_DECIMALS) revert UsdcDecimalsWrong(usdcDecimals);
        if (basePrice_ < MIN_BASE_PRICE || basePrice_ > MAX_BASE_PRICE) revert BasePriceOutOfBounds(basePrice_);
        if (quadSlope_ < MIN_QUAD_SLOPE || quadSlope_ > MAX_QUAD_SLOPE) revert QuadSlopeOutOfBounds(quadSlope_);
        if (bytes(personalFleetSlug_).length > MAX_SLUG_BYTES) revert SlugTooLong(bytes(personalFleetSlug_).length);

        FACTORY = factory_;
        INFLUENCER_ID = influencerId_;
        USDC = usdc_;
        REGENT_STAKING = regentStaking_;
        BASE_PRICE = basePrice_;
        QUAD_SLOPE = quadSlope_;
        creator = creator_;
        _personalFleetSlug = personalFleetSlug_;

        _setProfile(profile_);
    }

    // --- views -----------------------------------------------------------

    /// @notice Returns the fleet's public profile.
    function profile() external view returns (Profile memory) {
        return _profile;
    }

    /// @notice Optional Personal Fleet slug recorded at graduation/creation.
    function personalFleetSlug() external view returns (string memory) {
        return _personalFleetSlug;
    }

    /// @notice Total active keys: always `1 + paidSupply >= 1` because of the Creator Genesis Key.
    function totalKeys() public view returns (uint256) {
        return MIN_TOTAL_KEYS + paidSupply;
    }

    /// @notice Total keys held by `account` (paid subscriber keys plus Genesis Key if creator).
    function keysOf(address account) public view returns (uint256) {
        return paidKeysOf[account] + (account == creator ? MIN_TOTAL_KEYS : 0);
    }

    /// @notice Returns true if `account` holds the permanent Creator Genesis Key.
    function hasGenesisKey(address account) external view returns (bool) {
        return account == creator;
    }

    /// @notice Returns true if `account` holds at least one Key (paid or Genesis).
    function hasAccess(address account) public view returns (bool) {
        return keysOf(account) > 0;
    }

    /// @notice Returns true if `agent` can act for `holder` and `holder` currently has access.
    function hasDelegatedAccess(address holder, address agent) external view returns (bool) {
        return hasAccess(holder) && (agent == holder || delegateOf[holder][agent]);
    }

    /// @notice Marginal USDC price P(step) for 0-indexed paid subscriber step `step`.
    function priceAt(uint256 step) public view returns (uint256) {
        if (step >= MAX_PAID_SUPPLY) revert MaxSupplyExceeded(step, 1);
        return BASE_PRICE + QUAD_SLOPE * step * step;
    }

    /// @notice Current marginal USDC price for the next paid key (`P(paidSupply)`).
    function spotPrice() external view returns (uint256) {
        uint256 s = paidSupply;
        return BASE_PRICE + QUAD_SLOPE * s * s;
    }

    /// @notice Exact cumulative reserve R(supply) in atomic USDC for `supply` paid keys.
    /// @dev Computes `((n - 1) * n * (2n - 1)) / 6` before multiplying by `QUAD_SLOPE` so there
    ///      is zero rounding loss and zero overflow up to `MAX_PAID_SUPPLY`.
    function reserveAt(uint256 supply) public view returns (uint256) {
        if (supply > MAX_PAID_SUPPLY) revert MaxSupplyExceeded(MAX_PAID_SUPPLY, supply - MAX_PAID_SUPPLY);
        if (supply == 0) return 0;
        uint256 sumSquares = ((supply - 1) * supply * (2 * supply - 1)) / 6;
        return supply * BASE_PRICE + QUAD_SLOPE * sumSquares;
    }

    /// @notice Quotes exact principal, fee breakdown, and total USDC cost to buy `amount` keys.
    function quoteBuy(uint256 amount)
        public
        view
        returns (uint256 principal, uint256 creatorFee, uint256 holdersFee, uint256 stakersFee, uint256 totalCost)
    {
        if (amount == 0) {
            revert ZeroAmount();
        }
        uint256 currentSupply = paidSupply;
        if (amount > MAX_PAID_SUPPLY - currentSupply) revert MaxSupplyExceeded(currentSupply, amount);

        principal = reserveAt(currentSupply + amount) - reserveAt(currentSupply);
        (creatorFee, holdersFee, stakersFee) = _computeFees(principal);
        totalCost = principal + creatorFee + holdersFee + stakersFee;
    }

    /// @notice Quotes exact principal, fee breakdown, and net USDC payout to sell `amount` keys.
    function quoteSell(uint256 amount)
        public
        view
        returns (uint256 principal, uint256 creatorFee, uint256 holdersFee, uint256 stakersFee, uint256 netPayout)
    {
        if (amount == 0) {
            revert ZeroAmount();
        }
        uint256 currentSupply = paidSupply;
        if (amount > currentSupply) revert InsufficientSupply(currentSupply, amount);

        principal = reserveAt(currentSupply) - reserveAt(currentSupply - amount);
        (creatorFee, holdersFee, stakersFee) = _computeFees(principal);
        netPayout = principal - creatorFee - holdersFee - stakersFee;
    }

    /// @notice Exact USDC claimable right now by `account` (settled credits plus accrued index share).
    function pendingRewards(address account) public view returns (uint256) {
        uint256 accrued = claimableUsdc[account];
        uint256 keys = keysOf(account);
        if (keys == 0) return accrued;
        uint256 delta = rewardPerKeyIndex - userIndex[account];
        if (delta == 0) return accrued;
        return accrued + (userRemainder[account] + keys * delta) / PRECISION;
    }

    /// @notice Total USDC liabilities accounted for by this fleet.
    function accountedUsdc() public view returns (uint256) {
        return curveReserve + rewardsBacking + stakersFeeOwed;
    }

    /// @notice Any USDC held above `accountedUsdc()` (e.g., direct unsolicited transfers).
    function surplusUsdc() external view returns (uint256) {
        uint256 balance = USDC.balanceOf(address(this));
        uint256 accounted = accountedUsdc();
        return balance > accounted ? balance - accounted : 0;
    }

    // --- bonding curve trading -------------------------------------------

    /// @notice Buys `amount` whole paid subscriber keys for `receiver` using USDC.
    /// @dev Verifies exact balance delta on pull to defend against fee-on-transfer tokens.
    ///      Distributes `holdersFee` across pre-buy `totalKeys()` before minting so incoming keys
    ///      never dilute existing holders or capture their own entry fee.
    function buyKeys(uint256 amount, uint256 maxTotalCost, address receiver, uint256 deadline)
        external
        nonReentrant
        returns (uint256 totalCost)
    {
        if (block.timestamp > deadline) revert Expired(deadline);
        if (receiver == address(0)) revert ZeroAddress();

        uint256 principal;
        uint256 creatorFee;
        uint256 holdersFee;
        uint256 stakersFee;
        (principal, creatorFee, holdersFee, stakersFee, totalCost) = quoteBuy(amount);
        if (totalCost > maxTotalCost) revert PriceAboveMax(totalCost, maxTotalCost);

        uint256 balanceBefore = USDC.balanceOf(address(this));
        USDC.safeTransferFrom(msg.sender, address(this), totalCost);
        uint256 received = USDC.balanceOf(address(this)) - balanceBefore;
        if (received != totalCost) revert UnexpectedTransferAmount(totalCost, received);

        if (holdersFee != 0) {
            _distributeHoldersFee(holdersFee);
        }

        _settle(receiver);

        if (creatorFee != 0) {
            claimableUsdc[creator] += creatorFee;
            rewardsBacking += creatorFee;
        }
        if (stakersFee != 0) {
            stakersFeeOwed += stakersFee;
        }

        curveReserve += principal;
        paidSupply += amount;
        paidKeysOf[receiver] += amount;

        emit KeysBought(msg.sender, receiver, amount, principal, creatorFee, holdersFee, stakersFee, totalCost);
    }

    /// @notice Sells `amount` of the caller's paid subscriber keys and sends `netPayout` USDC to `recipient`.
    /// @dev Strictly CEI and non-reentrant. The Creator Genesis Key is never in `paidKeysOf` and
    ///      cannot be sold. Sold keys are settled and burned BEFORE distributing `holdersFee` across
    ///      post-burn `totalKeys() >= 1` so remaining loyal holders (and Genesis Key) earn the exit fee.
    ///      Never calls `creator` or `REGENT_STAKING`, so neither can ever block sells.
    function sellKeys(uint256 amount, uint256 minNetPayout, address recipient, uint256 deadline)
        external
        nonReentrant
        returns (uint256 netPayout)
    {
        if (block.timestamp > deadline) revert Expired(deadline);
        if (recipient == address(0)) revert ZeroAddress();
        if (amount == 0) revert ZeroAmount();

        uint256 heldPaid = paidKeysOf[msg.sender];
        if (amount > heldPaid) revert InsufficientKeys(heldPaid, amount);

        uint256 principal;
        uint256 creatorFee;
        uint256 holdersFee;
        uint256 stakersFee;
        (principal, creatorFee, holdersFee, stakersFee, netPayout) = quoteSell(amount);
        if (netPayout < minNetPayout) revert PayoutBelowMin(netPayout, minNetPayout);

        _settle(msg.sender);
        paidKeysOf[msg.sender] = heldPaid - amount;
        paidSupply -= amount;
        curveReserve -= principal;

        if (holdersFee != 0) {
            _distributeHoldersFee(holdersFee);
        }
        if (creatorFee != 0) {
            claimableUsdc[creator] += creatorFee;
            rewardsBacking += creatorFee;
        }
        if (stakersFee != 0) {
            stakersFeeOwed += stakersFee;
        }

        emit KeysSold(msg.sender, recipient, amount, principal, creatorFee, holdersFee, stakersFee, netPayout);

        USDC.safeTransfer(recipient, netPayout);
    }

    // --- transfers & delegation ------------------------------------------

    /// @notice Transfers `amount` paid subscriber keys from the caller to `to`.
    /// @dev Settles both `msg.sender` and `to` before updating balances so accrued rewards stay
    ///      with the wallet that earned them. Cannot transfer the Creator Genesis Key.
    function transferPaidKeys(address to, uint256 amount) external nonReentrant {
        if (to == address(0)) revert ZeroAddress();
        if (to == msg.sender) revert SelfTransfer();
        if (amount == 0) revert ZeroAmount();

        uint256 heldPaid = paidKeysOf[msg.sender];
        if (amount > heldPaid) revert InsufficientKeys(heldPaid, amount);

        _settle(msg.sender);
        _settle(to);

        paidKeysOf[msg.sender] = heldPaid - amount;
        paidKeysOf[to] += amount;

        emit PaidKeysTransferred(msg.sender, to, amount);
    }

    /// @notice Authorizes or revokes an agent delegate for `msg.sender`.
    /// @dev Delegates can read/participate and call `claimRewardsFor(holder)` (always paying
    ///      `holder`), but can never sell or transfer `holder`'s keys or redirect rewards.
    function setDelegate(address agent, bool authorized) external {
        if (agent == address(0)) revert ZeroAddress();
        delegateOf[msg.sender][agent] = authorized;
        emit DelegateUpdated(msg.sender, agent, authorized);
    }

    // --- pull rewards & staker fee flush ---------------------------------

    /// @notice Settles and withdraws all claimable USDC rewards for `msg.sender` to `recipient`.
    function claimRewards(address recipient) external nonReentrant returns (uint256 amount) {
        if (recipient == address(0)) revert ZeroAddress();
        amount = _claim(msg.sender, recipient);
    }

    /// @notice Settles and withdraws all claimable USDC rewards for `holder` strictly to `holder`.
    /// @dev Callable by `holder` or an active delegate in `delegateOf[holder]`.
    function claimRewardsFor(address holder) external nonReentrant returns (uint256 amount) {
        if (holder == address(0)) revert ZeroAddress();
        if (msg.sender != holder && !delegateOf[holder][msg.sender]) {
            revert NotAuthorizedDelegate(holder, msg.sender);
        }
        amount = _claim(holder, holder);
    }

    /// @notice Permissionlessly deposits all accumulated 1% staker fees into `REGENT_STAKING`.
    /// @dev Strictly CEI and verifies reported receipt, balance delta, and zero residual allowance.
    ///      If `REGENT_STAKING` is paused, only this function reverts; trading stays unaffected.
    function flushStakerFees() external nonReentrant returns (uint256 amount) {
        amount = stakersFeeOwed;
        if (amount == 0) revert NothingToFlush();

        stakersFeeOwed = 0;
        emit StakerFeesFlushed(msg.sender, amount);

        uint256 balanceBefore = USDC.balanceOf(address(this));
        USDC.forceApprove(address(REGENT_STAKING), amount);
        uint256 received =
            REGENT_STAKING.depositUSDC(amount, INFLUENCER_STAKER_TAG, bytes32(uint256(uint160(address(this)))));
        uint256 sent = balanceBefore - USDC.balanceOf(address(this));
        if (received != amount || sent != amount || USDC.allowance(address(this), address(REGENT_STAKING)) != 0) {
            revert StakingDepositFailed(amount, received);
        }
    }

    // --- creator sovereignty ---------------------------------------------

    /// @notice Updates the fleet's public profile. Callable only by `creator`.
    function setProfile(Profile calldata profile_) external onlyCreator {
        _setProfile(profile_);
    }

    /// @notice Starts 2-step rotation of the creator role (and its permanent Genesis Key).
    function proposeCreator(address newCreator) external onlyCreator {
        if (newCreator == address(0)) revert ZeroAddress();
        pendingCreator = newCreator;
        emit CreatorProposed(creator, newCreator);
    }

    /// @notice Completes 2-step creator rotation, settling both old and new creators before moving
    ///         Genesis Key #1 to `msg.sender`.
    function acceptCreator() external nonReentrant {
        if (msg.sender != pendingCreator) revert OnlyPendingCreator();
        address previousCreator = creator;

        _settle(previousCreator);
        _settle(msg.sender);

        creator = msg.sender;
        pendingCreator = address(0);

        emit CreatorChanged(previousCreator, msg.sender);
    }

    // --- internals -------------------------------------------------------

    function _computeFees(uint256 principal)
        private
        pure
        returns (uint256 creatorFee, uint256 holdersFee, uint256 stakersFee)
    {
        creatorFee = (principal * CREATOR_FEE_BPS) / BPS_DENOMINATOR;
        holdersFee = (principal * HOLDERS_FEE_BPS) / BPS_DENOMINATOR;
        stakersFee = (principal * STAKERS_FEE_BPS) / BPS_DENOMINATOR;
    }

    function _distributeHoldersFee(uint256 holdersFee) private {
        uint256 eligibleKeys = totalKeys();
        uint256 deltaIndex = (holdersFee * PRECISION) / eligibleKeys;
        uint256 newIndex = rewardPerKeyIndex + deltaIndex;
        rewardPerKeyIndex = newIndex;
        rewardsBacking += holdersFee;
        emit HolderFeesDistributed(holdersFee, eligibleKeys, newIndex);
    }

    function _settle(address account) private {
        uint256 currentIndex = rewardPerKeyIndex;
        uint256 keys = keysOf(account);
        if (keys == 0) {
            userIndex[account] = currentIndex;
            return;
        }
        uint256 prevIndex = userIndex[account];
        if (currentIndex > prevIndex) {
            uint256 totalScaled = userRemainder[account] + keys * (currentIndex - prevIndex);
            uint256 whole = totalScaled / PRECISION;
            userRemainder[account] = totalScaled % PRECISION;
            userIndex[account] = currentIndex;
            if (whole != 0) {
                claimableUsdc[account] += whole;
                emit RewardsSettled(account, whole);
            }
        }
    }

    function _claim(address holder, address recipient) private returns (uint256 amount) {
        _settle(holder);
        amount = claimableUsdc[holder];
        if (amount == 0) revert NothingToClaim();

        claimableUsdc[holder] = 0;
        rewardsBacking -= amount;

        emit RewardsClaimed(holder, recipient, msg.sender, amount);
        USDC.safeTransfer(recipient, amount);
    }

    function _setProfile(Profile memory profile_) private {
        uint256 nameLength = bytes(profile_.name).length;
        if (
            nameLength == 0 || nameLength > MAX_NAME_BYTES || bytes(profile_.description).length > MAX_DESCRIPTION_BYTES
                || bytes(profile_.imageLink).length > MAX_IMAGE_LINK_BYTES
        ) revert ProfileInvalid();
        _profile = profile_;
        emit ProfileUpdated(profile_.name, profile_.description, profile_.imageLink);
    }
}
