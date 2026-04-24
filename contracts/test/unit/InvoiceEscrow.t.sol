// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {EscrowTestBase} from "../helpers/EscrowTestBase.sol";
import {InvoiceEscrow} from "../../src/InvoiceEscrow.sol";
import {Invoice} from "../../src/Types.sol";

contract InvoiceEscrowTest is EscrowTestBase {
    function test_CreateInvoice_Success() public {
        vm.prank(payee);
        uint256 id = escrow.createInvoice(payer, address(usdc), AMOUNT, 7 days, 200, bytes32(0));

        assertEq(id, 0);
        assertEq(escrow.invoiceCount(), 1);

        Invoice memory inv = escrow.getInvoice(id);
        assertEq(inv.payer, payer);
        assertEq(inv.payee, payee);
        assertEq(uint8(inv.state), uint8(0)); // Created
    }

    function test_FundInvoice_TransfersTokens() public {
        uint256 id = _createAndFundInvoice();
        assertEq(usdc.balanceOf(address(escrow)), AMOUNT);
    }

    function test_FundInvoice_EmitsFundsLocked() public {
        vm.prank(payee);
        uint256 id = escrow.createInvoice(payer, address(usdc), AMOUNT, 7 days, 200, bytes32(0));

        vm.expectEmit(true, true, true, true, address(escrow));
        emit InvoiceEscrow.FundsLocked(id, payer, address(usdc), AMOUNT);

        vm.prank(payer);
        escrow.fundInvoice(id);
    }

    function test_FundInvoice_RevertWhenNotPayer() public {
        vm.prank(payee);
        uint256 id = escrow.createInvoice(payer, address(usdc), AMOUNT, 7 days, 200, bytes32(0));

        vm.prank(makeAddr("random"));
        vm.expectRevert("Not payer");
        escrow.fundInvoice(id);
    }

    function test_FundInvoice_RevertWhenWrongState() public {
        uint256 id = _createAndFundInvoice();

        vm.prank(payer);
        vm.expectRevert("Wrong state");
        escrow.fundInvoice(id);
    }

    function test_ClaimDelivery_Success() public {
        uint256 id = _createAndFundInvoice();

        vm.prank(payee);
        escrow.claimDelivery(id);

        Invoice memory inv = escrow.getInvoice(id);
        assertEq(uint8(inv.state), uint8(2)); // Delivered
        assertEq(inv.deliveredAt, block.timestamp);
    }

    function test_ClaimDelivery_RevertWhenNotPayee() public {
        uint256 id = _createAndFundInvoice();

        vm.prank(makeAddr("random"));
        vm.expectRevert("Not payee");
        escrow.claimDelivery(id);
    }

    function test_ReleaseFunds_PayerConfirms() public {
        uint256 id = _createAndFundInvoice();
        _createAndDeliver(id);

        uint256 payeeBefore = usdc.balanceOf(payee);
        uint256 fee = (AMOUNT * 200) / 10_000; // 2% fee, but arbiter is address(0) so not transferred

        vm.prank(payer);
        escrow.releaseFunds(id);

        // Since arbiter is address(0), fee stays in contract
        assertEq(usdc.balanceOf(payee), payeeBefore + AMOUNT - fee);
        assertEq(usdc.balanceOf(address(escrow)), fee);
    }

    function test_ReleaseFunds_AutoReleaseAfterDelay() public {
        uint256 id = _createAndFundInvoice();
        _createAndDeliver(id);

        // Fast-forward past auto-release window
        vm.warp(block.timestamp + 7 days + 1);

        uint256 payeeBefore = usdc.balanceOf(payee);
        uint256 expectedFee = (AMOUNT * 200) / 10_000; // 2% fee
        escrow.triggerAutoRelease(id);

        assertEq(usdc.balanceOf(payee), payeeBefore + AMOUNT - expectedFee);
    }

    function test_ReleaseFunds_RevertWhenWrongState() public {
        uint256 id = _createAndFundInvoice();

        vm.prank(payer);
        vm.expectRevert("Wrong state");
        escrow.releaseFunds(id);
    }

    function test_ReleaseFunds_WithArbiterFee() public {
        vm.prank(payee);
        uint256 id = escrow.createInvoice(payer, address(usdc), 1000e6, 7 days, 500, bytes32(0)); // 5% fee

        vm.prank(payer);
        escrow.fundInvoice(id);

        vm.prank(payee);
        escrow.claimDelivery(id);

        vm.prank(payer);
        escrow.releaseFunds(id);

        uint256 expectedFee = (1000e6 * 500) / 10_000; // 50e6
        assertEq(usdc.balanceOf(payee), 1000e6 - expectedFee);
    }

    function test_CancelInvoice_FromCreated() public {
        vm.prank(payee);
        uint256 id = escrow.createInvoice(payer, address(usdc), AMOUNT, 7 days, 200, bytes32(0));

        vm.prank(payer);
        escrow.cancelInvoice(id);

        Invoice memory inv = escrow.getInvoice(id);
        assertEq(uint8(inv.state), uint8(5)); // Cancelled
    }

    function test_CancelInvoice_FromFundedRefunds() public {
        uint256 id = _createAndFundInvoice();

        uint256 payerBefore = usdc.balanceOf(payer);

        vm.prank(payer);
        escrow.cancelInvoice(id);

        assertEq(usdc.balanceOf(payer), payerBefore + AMOUNT);
        assertEq(usdc.balanceOf(address(escrow)), 0);
    }

    function test_RaiseDispute_Success() public {
        uint256 id = _createAndFundInvoice();
        _createAndDeliver(id);

        vm.prank(payer);
        escrow.raiseDispute(id, "Quality issue");

        Invoice memory inv = escrow.getInvoice(id);
        assertEq(uint8(inv.state), uint8(3)); // Disputed
    }

    function test_ResolveDispute_ArbiterWins() public {
        uint256 id = _createAndFundInvoice();
        _createAndDeliver(id);

        vm.prank(payer);
        escrow.raiseDispute(id, "Quality issue");

        uint256 payerBefore = usdc.balanceOf(payer);

        vm.prank(arbiter);
        escrow.resolveDispute(id, 0, AMOUNT); // All back to payer

        assertEq(usdc.balanceOf(payer), payerBefore + AMOUNT);
        assertEq(usdc.balanceOf(address(escrow)), 0);
    }

    function test_TotalLockedBalance() public {
        uint256 id1 = _createAndFundInvoice();
        uint256 id2 = _createAndFundInvoice();

        assertEq(escrow.totalLockedBalance(address(usdc)), AMOUNT * 2);

        _createAndDeliver(id1);
        assertEq(escrow.totalLockedBalance(address(usdc)), AMOUNT * 2); // Still locked in Delivered state
    }
}
