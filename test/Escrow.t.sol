// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {EscrowV1} from "../src/EscrowV1.sol";
import {EscrowV2} from "../src/EscrowV2.sol";

contract EscrowTest is Test {
    address private constant BUYER = address(0xB0B);
    address private constant SELLER = address(0x5E11);
    address private constant ARBITRATOR = address(0xA8B1);
    address private constant OUTSIDER = address(0xBAD);
    uint256 private constant AMOUNT = 1 ether;

    EscrowV1 private escrow;
    address private proxyAddress;

    function setUp() public {
        EscrowV1 implementation = new EscrowV1();
        bytes memory initializationData = abi.encodeCall(EscrowV1.initialize, (address(this)));
        ERC1967Proxy proxy = new ERC1967Proxy(address(implementation), initializationData);
        proxyAddress = address(proxy);
        escrow = EscrowV1(payable(proxyAddress));

        vm.deal(BUYER, 10 ether);
    }

    function testEscrowCreation() public {
        uint256 escrowId = _createEscrow();
        (address buyer, address seller, address arbitrator, uint256 amount, EscrowV1.EscrowStatus status) =
            escrow.escrows(escrowId);

        assertEq(escrowId, 1);
        assertEq(buyer, BUYER);
        assertEq(seller, SELLER);
        assertEq(arbitrator, ARBITRATOR);
        assertEq(amount, AMOUNT);
        assertEq(uint256(status), uint256(EscrowV1.EscrowStatus.Created));
    }

    function testCorrectEthDeposit() public {
        uint256 escrowId = _createEscrow();
        _deposit(escrowId, AMOUNT);

        assertEq(proxyAddress.balance, AMOUNT);
        assertEq(uint256(_status(escrowId)), uint256(EscrowV1.EscrowStatus.Funded));
    }

    function testIncorrectDepositRejected() public {
        uint256 escrowId = _createEscrow();
        vm.prank(BUYER);
        vm.expectRevert(
            abi.encodeWithSelector(EscrowV1.IncorrectDepositAmount.selector, AMOUNT, AMOUNT / 2)
        );
        escrow.deposit{value: AMOUNT / 2}(escrowId);
    }

    function testSellerAcceptance() public {
        uint256 escrowId = _fundEscrow();
        vm.prank(SELLER);
        escrow.acceptEscrow(escrowId);

        assertEq(uint256(_status(escrowId)), uint256(EscrowV1.EscrowStatus.Accepted));
    }

    function testUnauthorizedSellerAcceptanceRejected() public {
        uint256 escrowId = _fundEscrow();
        vm.prank(BUYER);
        vm.expectRevert(EscrowV1.UnauthorizedParticipant.selector);
        escrow.acceptEscrow(escrowId);
    }

    function testSuccessfulFundRelease() public {
        uint256 escrowId = _acceptedEscrow();
        uint256 sellerBalanceBefore = SELLER.balance;

        vm.prank(BUYER);
        escrow.releaseFunds(escrowId);

        assertEq(SELLER.balance, sellerBalanceBefore + AMOUNT);
        assertEq(proxyAddress.balance, 0);
        assertEq(uint256(_status(escrowId)), uint256(EscrowV1.EscrowStatus.Released));
    }

    function testUnauthorizedFundReleaseRejected() public {
        uint256 escrowId = _acceptedEscrow();
        vm.prank(SELLER);
        vm.expectRevert(EscrowV1.UnauthorizedParticipant.selector);
        escrow.releaseFunds(escrowId);
    }

    function testDisputeCreationByParty() public {
        uint256 escrowId = _acceptedEscrow();
        vm.prank(SELLER);
        escrow.raiseDispute(escrowId);

        assertEq(uint256(_status(escrowId)), uint256(EscrowV1.EscrowStatus.Disputed));
    }

    function testUnauthorizedDisputeResolutionRejected() public {
        uint256 escrowId = _disputedEscrow();
        vm.prank(OUTSIDER);
        vm.expectRevert(EscrowV1.UnauthorizedParticipant.selector);
        escrow.resolveDispute(escrowId, true);
    }

    function testArbitratorResolvesInFavorOfSeller() public {
        uint256 escrowId = _disputedEscrow();
        uint256 sellerBalanceBefore = SELLER.balance;

        vm.prank(ARBITRATOR);
        escrow.resolveDispute(escrowId, true);

        assertEq(SELLER.balance, sellerBalanceBefore + AMOUNT);
        assertEq(uint256(_status(escrowId)), uint256(EscrowV1.EscrowStatus.Released));
    }

    function testArbitratorResolvesInFavorOfBuyer() public {
        uint256 escrowId = _disputedEscrow();
        uint256 buyerBalanceBefore = BUYER.balance;

        vm.prank(ARBITRATOR);
        escrow.resolveDispute(escrowId, false);

        assertEq(BUYER.balance, buyerBalanceBefore + AMOUNT);
        assertEq(uint256(_status(escrowId)), uint256(EscrowV1.EscrowStatus.Refunded));
    }

    function testBuyerCanRefundBeforeSellerAcceptance() public {
        uint256 escrowId = _fundEscrow();
        uint256 buyerBalanceBefore = BUYER.balance;

        vm.prank(BUYER);
        escrow.refundBuyer(escrowId);

        assertEq(BUYER.balance, buyerBalanceBefore + AMOUNT);
        assertEq(uint256(_status(escrowId)), uint256(EscrowV1.EscrowStatus.Refunded));
    }

    function testPreventsDoubleWithdrawal() public {
        uint256 escrowId = _acceptedEscrow();
        vm.prank(BUYER);
        escrow.releaseFunds(escrowId);

        vm.prank(BUYER);
        vm.expectRevert();
        escrow.releaseFunds(escrowId);
    }

    function testUpgradePreservesProxyEscrowAndEnablesV2() public {
        uint256 escrowId = _acceptedEscrow();
        EscrowV2 implementationV2 = new EscrowV2();

        escrow.upgradeToAndCall(address(implementationV2), bytes(""));
        EscrowV2 upgraded = EscrowV2(payable(proxyAddress));

        assertEq(address(upgraded), proxyAddress);
        assertEq(upgraded.version(), "V2");

        (address buyer, address seller,, uint256 amount, EscrowV1.EscrowStatus status) =
            upgraded.escrows(escrowId);
        assertEq(buyer, BUYER);
        assertEq(seller, SELLER);
        assertEq(amount, AMOUNT);
        assertEq(uint256(status), uint256(EscrowV1.EscrowStatus.Accepted));

        vm.prank(BUYER);
        upgraded.updateMetadata(escrowId, "ipfs://assignment-reference");
        assertEq(upgraded.metadataOf(escrowId), "ipfs://assignment-reference");
    }

    function testOnlyUpgradeRoleCanUpgrade() public {
        EscrowV2 implementationV2 = new EscrowV2();
        vm.prank(OUTSIDER);
        vm.expectRevert();
        escrow.upgradeToAndCall(address(implementationV2), bytes(""));
    }

    function _createEscrow() private returns (uint256 escrowId) {
        vm.prank(BUYER);
        escrowId = escrow.createEscrow(SELLER, ARBITRATOR, AMOUNT);
    }

    function _deposit(uint256 escrowId, uint256 amount) private {
        vm.prank(BUYER);
        escrow.deposit{value: amount}(escrowId);
    }

    function _fundEscrow() private returns (uint256 escrowId) {
        escrowId = _createEscrow();
        _deposit(escrowId, AMOUNT);
    }

    function _acceptedEscrow() private returns (uint256 escrowId) {
        escrowId = _fundEscrow();
        vm.prank(SELLER);
        escrow.acceptEscrow(escrowId);
    }

    function _disputedEscrow() private returns (uint256 escrowId) {
        escrowId = _acceptedEscrow();
        vm.prank(BUYER);
        escrow.raiseDispute(escrowId);
    }

    function _status(uint256 escrowId) private view returns (EscrowV1.EscrowStatus) {
        (,,,, EscrowV1.EscrowStatus status) = escrow.escrows(escrowId);
        return status;
    }
}
