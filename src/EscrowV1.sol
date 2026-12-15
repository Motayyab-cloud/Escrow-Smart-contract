// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {AccessControlUpgradeable} from
    "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {ReentrancyGuardUpgradeable} from
    "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import {UUPSUpgradeable} from "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";

contract EscrowV1 is Initializable, AccessControlUpgradeable, ReentrancyGuardUpgradeable, UUPSUpgradeable {
    bytes32 public constant UPGRADER_ROLE = keccak256("UPGRADER_ROLE");

    enum EscrowStatus {
        Created,
        Funded,
        Accepted,
        Disputed,
        Released,
        Refunded
    }

    struct Escrow {
        address buyer;
        address seller;
        address arbitrator;
        uint256 amount;
        EscrowStatus status;
    }

    // Keep existing V1 storage in this order; new versions must only append storage.
    mapping(uint256 => Escrow) public escrows;
    uint256 public nextEscrowId;

    error InvalidAddress();
    error InvalidAmount();
    error EscrowNotFound(uint256 escrowId);
    error InvalidStatus(uint256 escrowId, EscrowStatus currentStatus);
    error UnauthorizedParticipant();
    error IncorrectDepositAmount(uint256 expected, uint256 received);
    error TransferFailed(address recipient, uint256 amount);

    event EscrowCreated(
        uint256 indexed escrowId,
        address indexed buyer,
        address indexed seller,
        address arbitrator,
        uint256 amount
    );
    event FundsDeposited(uint256 indexed escrowId, address indexed buyer, uint256 amount);
    event EscrowAccepted(uint256 indexed escrowId, address indexed seller);
    event DisputeRaised(uint256 indexed escrowId, address indexed raisedBy);
    event DisputeResolved(uint256 indexed escrowId, address indexed arbitrator, address recipient);
    event FundsReleased(uint256 indexed escrowId, address indexed seller, uint256 amount);
    event BuyerRefunded(uint256 indexed escrowId, address indexed buyer, uint256 amount);

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(address admin) external initializer {
        if (admin == address(0)) revert InvalidAddress();

        __AccessControl_init();
        __ReentrancyGuard_init();
        __UUPSUpgradeable_init();

        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(UPGRADER_ROLE, admin);
        nextEscrowId = 1;
    }

    /// @notice Create an escrow agreement; the caller becomes the buyer.
    function createEscrow(address seller, address arbitrator, uint256 amount) external returns (uint256 escrowId) {
        if (seller == address(0) || arbitrator == address(0)) revert InvalidAddress();
        if (seller == msg.sender || arbitrator == msg.sender || arbitrator == seller) revert InvalidAddress();
        if (amount == 0) revert InvalidAmount();

        escrowId = nextEscrowId;
        nextEscrowId = escrowId + 1;
        escrows[escrowId] = Escrow({
            buyer: msg.sender,
            seller: seller,
            arbitrator: arbitrator,
            amount: amount,
            status: EscrowStatus.Created
        });

        emit EscrowCreated(escrowId, msg.sender, seller, arbitrator, amount);
    }

    /// @notice Deposit the exact agreed amount into the escrow.
    function deposit(uint256 escrowId) external payable nonReentrant {
        Escrow storage escrow = _getEscrow(escrowId);
        if (msg.sender != escrow.buyer) revert UnauthorizedParticipant();
        _requireStatus(escrowId, escrow, EscrowStatus.Created);
        if (msg.value != escrow.amount) revert IncorrectDepositAmount(escrow.amount, msg.value);

        escrow.status = EscrowStatus.Funded;
        emit FundsDeposited(escrowId, msg.sender, msg.value);
    }

    /// @notice The seller confirms the agreement after the buyer has funded it.
    function acceptEscrow(uint256 escrowId) external {
        Escrow storage escrow = _getEscrow(escrowId);
        if (msg.sender != escrow.seller) revert UnauthorizedParticipant();
        _requireStatus(escrowId, escrow, EscrowStatus.Funded);

        escrow.status = EscrowStatus.Accepted;
        emit EscrowAccepted(escrowId, msg.sender);
    }

    /// @notice Release escrowed ETH to the seller after acceptance.
    function releaseFunds(uint256 escrowId) external nonReentrant {
        Escrow storage escrow = _getEscrow(escrowId);
        if (msg.sender != escrow.buyer) revert UnauthorizedParticipant();
        _requireStatus(escrowId, escrow, EscrowStatus.Accepted);

        uint256 amount = escrow.amount;
        address seller = escrow.seller;
        escrow.status = EscrowStatus.Released;
        emit FundsReleased(escrowId, seller, amount);
        _sendEther(seller, amount);
    }

    /// @notice Either party may raise a dispute while funds remain in escrow.
    function raiseDispute(uint256 escrowId) external {
        Escrow storage escrow = _getEscrow(escrowId);
        if (msg.sender != escrow.buyer && msg.sender != escrow.seller) {
            revert UnauthorizedParticipant();
        }
        if (escrow.status != EscrowStatus.Funded && escrow.status != EscrowStatus.Accepted) {
            revert InvalidStatus(escrowId, escrow.status);
        }

        escrow.status = EscrowStatus.Disputed;
        emit DisputeRaised(escrowId, msg.sender);
    }

    /// @notice The arbitrator decides whether the buyer or seller receives the funds.
    function resolveDispute(uint256 escrowId, bool releaseToSeller) external nonReentrant {
        Escrow storage escrow = _getEscrow(escrowId);
        if (msg.sender != escrow.arbitrator) revert UnauthorizedParticipant();
        _requireStatus(escrowId, escrow, EscrowStatus.Disputed);

        uint256 amount = escrow.amount;
        address recipient = releaseToSeller ? escrow.seller : escrow.buyer;
        escrow.status = releaseToSeller ? EscrowStatus.Released : EscrowStatus.Refunded;
        emit DisputeResolved(escrowId, msg.sender, recipient);
        _sendEther(recipient, amount);
    }

    /// @notice A buyer may reclaim funds only before the seller accepts the escrow.
    function refundBuyer(uint256 escrowId) external nonReentrant {
        Escrow storage escrow = _getEscrow(escrowId);
        if (msg.sender != escrow.buyer) revert UnauthorizedParticipant();
        _requireStatus(escrowId, escrow, EscrowStatus.Funded);

        uint256 amount = escrow.amount;
        address buyer = escrow.buyer;
        escrow.status = EscrowStatus.Refunded;
        emit BuyerRefunded(escrowId, buyer, amount);
        _sendEther(buyer, amount);
    }

    function _getEscrow(uint256 escrowId) internal view returns (Escrow storage escrow) {
        escrow = escrows[escrowId];
        if (escrow.buyer == address(0)) revert EscrowNotFound(escrowId);
    }

    function _requireStatus(uint256 escrowId, Escrow storage escrow, EscrowStatus requiredStatus) internal view {
        if (escrow.status != requiredStatus) revert InvalidStatus(escrowId, escrow.status);
    }

    function _sendEther(address recipient, uint256 amount) private {
        (bool success,) = payable(recipient).call{value: amount}("");
        if (!success) revert TransferFailed(recipient, amount);
    }

    function _authorizeUpgrade(address) internal override onlyRole(UPGRADER_ROLE) {}
}
