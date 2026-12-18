// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {ReentrancyGuardTransient} from "@openzeppelin/contracts/utils/ReentrancyGuardTransient.sol";
import {IRegentRevenueStaking} from "../interfaces/IRegentRevenueStaking.sol";
import {KeyfleetInfluencer} from "./KeyfleetInfluencer.sol";

/// @title KeyfleetInfluencerFactory
/// @notice Permissionless factory that deploys sovereign `KeyfleetInfluencer` fleets bound to
///         6-decimal USDC and `IRegentRevenueStaking`.
/// @dev Holds no funds and has no administrator, no pause, and no upgrade path. Every deployed
///      fleet enforces immutable shallow quadratic curve bounds and assigns Genesis Key #1 to
///      `msg.sender`.
contract KeyfleetInfluencerFactory is ReentrancyGuardTransient {
    /// @notice Parameters for creating a custom-curve Influencer Fleet.
    /// @param basePrice Starting price P(0) in atomic USDC (`100_000` to `1_000_000_000`).
    /// @param quadSlope Quadratic slope per s^2 in atomic USDC (`100` to `1_000_000`).
    /// @param profile Fleet name, description, and image link.
    /// @param personalFleetSlug Optional slug of a Personal Fleet graduating into an Influencer Fleet.
    struct CreateParams {
        uint256 basePrice;
        uint256 quadSlope;
        KeyfleetInfluencer.Profile profile;
        string personalFleetSlug;
    }

    /// @notice Decimals required on the USDC token.
    uint8 public constant USDC_DECIMALS = 6;
    /// @notice Default starting price P(0): 1.00 USDC.
    uint256 public constant DEFAULT_BASE_PRICE = 1_000_000;
    /// @notice Default quadratic slope: 0.01 USDC per s^2 (Key #10 = $1.81, #50 = $25.01, #100 = $99.01).
    uint256 public constant DEFAULT_QUAD_SLOPE = 10_000;

    /// @notice 6-decimal USDC token bound to every deployed fleet.
    IERC20 public immutable USDC;
    /// @notice REGENT revenue staking contract bound to every deployed fleet.
    IRegentRevenueStaking public immutable REGENT_STAKING;

    /// @notice True if `fleet` was deployed by this factory.
    mapping(address fleet => bool deployed) public isInfluencerFleet;

    address[] private _fleets;
    mapping(address deployer => address[] fleets) private _deployedBy;

    error BindingMissing(address binding);
    error UsdcDecimalsWrong(uint8 decimals);
    error IndexOutOfBounds(uint256 index, uint256 length);

    event InfluencerFleetCreated(
        uint256 indexed influencerId,
        address indexed fleet,
        address indexed creator,
        uint256 basePrice,
        uint256 quadSlope,
        string personalFleetSlug
    );

    /// @notice Binds the factory permanently to `usdc_` and `regentStaking_`.
    constructor(IERC20 usdc_, IRegentRevenueStaking regentStaking_) {
        if (address(usdc_).code.length == 0) revert BindingMissing(address(usdc_));
        if (address(regentStaking_).code.length == 0) revert BindingMissing(address(regentStaking_));
        uint8 usdcDecimals = IERC20Metadata(address(usdc_)).decimals();
        if (usdcDecimals != USDC_DECIMALS) revert UsdcDecimalsWrong(usdcDecimals);

        USDC = usdc_;
        REGENT_STAKING = regentStaking_;
    }

    /// @notice Deploys a new Influencer Fleet using the default shallow quadratic curve
    ///         (`1.00 USDC` base price, `0.01 USDC` quadratic slope).
    function createDefaultInfluencerFleet(
        KeyfleetInfluencer.Profile calldata profile_,
        string calldata personalFleetSlug_
    ) external nonReentrant returns (KeyfleetInfluencer fleet) {
        fleet = _deploy(DEFAULT_BASE_PRICE, DEFAULT_QUAD_SLOPE, profile_, personalFleetSlug_);
    }

    /// @notice Deploys a new Influencer Fleet with custom curve parameters within safe bounds.
    function createInfluencerFleet(CreateParams calldata params)
        external
        nonReentrant
        returns (KeyfleetInfluencer fleet)
    {
        fleet = _deploy(params.basePrice, params.quadSlope, params.profile, params.personalFleetSlug);
    }

    /// @notice Total number of Influencer Fleets deployed by this factory.
    function fleetCount() external view returns (uint256) {
        return _fleets.length;
    }

    /// @notice Returns the deployed fleet address at 0-based `index`.
    function fleetAt(uint256 index) external view returns (address) {
        uint256 len = _fleets.length;
        if (index >= len) revert IndexOutOfBounds(index, len);
        return _fleets[index];
    }

    /// @notice Number of Influencer Fleets initially deployed by `deployer`.
    function deployedFleetCount(address deployer) external view returns (uint256) {
        return _deployedBy[deployer].length;
    }

    /// @notice Returns the `index`-th Influencer Fleet initially deployed by `deployer`.
    function deployedFleetAt(address deployer, uint256 index) external view returns (address) {
        address[] storage list = _deployedBy[deployer];
        uint256 len = list.length;
        if (index >= len) revert IndexOutOfBounds(index, len);
        return list[index];
    }

    function _deploy(
        uint256 basePrice_,
        uint256 quadSlope_,
        KeyfleetInfluencer.Profile calldata profile_,
        string calldata personalFleetSlug_
    ) private returns (KeyfleetInfluencer fleet) {
        uint256 influencerId = _fleets.length + 1;
        fleet = new KeyfleetInfluencer(
            address(this),
            influencerId,
            msg.sender,
            USDC,
            REGENT_STAKING,
            basePrice_,
            quadSlope_,
            profile_,
            personalFleetSlug_
        );

        address fleetAddress = address(fleet);
        isInfluencerFleet[fleetAddress] = true;
        _fleets.push(fleetAddress);
        _deployedBy[msg.sender].push(fleetAddress);

        emit InfluencerFleetCreated(influencerId, fleetAddress, msg.sender, basePrice_, quadSlope_, personalFleetSlug_);
    }
}
