// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {EscrowTestBase} from "../helpers/EscrowTestBase.sol";
import {InvoiceEscrow} from "../../src/InvoiceEscrow.sol";
import {MockERC20} from "../../src/mocks/MockERC20.sol";
import {Invoice, InvoiceState} from "../../src/Types.sol";

contract InvoiceEscrowTest is EscrowTestBase {
    function test_CreateInvoice_Success() public {
        vm.prank(payee);
        uint256 id = escrow.createInvoice(payer, address(0), address(usdc), AMOUNT, 7 days, 0, bytes32(0));

        assertEq(id, 0);
        assertEq(escrow.invoiceCount(), 1);

        Invoice memory inv = escrow.getInvoice(id);
        assertEq(inv.payer, payer);
        assertEq(inv.payee, payee);
        assertTrue(inv.state == InvoiceState.Created);
    }

    function test_CreateInvoice_RevertWhenPayerIsPayee() public {
        vm.prank(payer);
        vm.expectRevert("Payer cannot be payee");
        escrow.createInvoice(payer, address(0), address(usdc), AMOUNT, 7 days, 0, bytes32(0));
    }

    function test_CreateInvoice_RevertWhenTokenNotAllowed() public {
        MockERC20 unlisted = new MockERC20("Bad Token", "BAD", 18);
        vm.prank(payee);
        vm.expectRevert("Token not allowed");
        escrow.createInvoice(payer, address(0), address(unlisted), AMOUNT, 7 days, 0, bytes32(0));
    }

    function test_CreateInvoice_RevertWhenFeeTooHigh() public {
        vm.prank(payee);
        vm.expectRevert("Fee exceeds max");
        escrow.createInvoice(payer, arbiter, address(usdc), AMOUNT, 7 days, 2001, bytes32(0));
    }

    function test_FundInvoice_TransfersTokens() public {
        uint256 id = _createAndFundInvoice();
        assertEq(usdc.balanceOf(address(escrow)), AMOUNT);
    }

    function test_FundInvoice_EmitsFundsLocked() public {
        vm.prank(payee);
        uint256 id = escrow.createInvoice(payer, address(0), address(usdc), AMOUNT, 7 days, 0, bytes32(0));

        vm.expectEmit(true, true, true, true, address(escrow));
        emit InvoiceEscrow.FundsLocked(id, payer, address(usdc), AMOUNT);

        vm.prank(payer);
        escrow.fundInvoice(id);
    }

    function test_FundInvoice_UpdatesLockedBalance() public {
        _createAndFundInvoice();
        assertEq(escrow.totalLockedBalance(address(usdc)), AMOUNT);
    }

    function test_FundInvoice_RevertWhenNotPayer() public {
        vm.prank(payee);
        uint256 id = escrow.createInvoice(payer, address(0), address(usdc), AMOUNT, 7 days, 0, bytes32(0));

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
        assertTrue(inv.state == InvoiceState.Delivered);
        assertEq(inv.deliveredAt, block.timestamp);
    }

    function test_ClaimDelivery_RevertWhenNotPayee() public {
        uint256 id = _createAndFundInvoice();

        vm.prank(makeAddr("random"));
        vm.expectRevert("Not payee");
        escrow.claimDelivery(id);
    }

    function test_ReleaseFunds_PayerConfirms_NoArbiter() public {
        uint256 id = _createAndFundInvoice(); // no arbiter → no fee
        _deliverInvoice(id);

        uint256 payeeBefore = usdc.balanceOf(payee);

        vm.prank(payer);
        escrow.releaseFunds(id);

        assertEq(usdc.balanceOf(payee), payeeBefore + AMOUNT);
        assertEq(usdc.balanceOf(address(escrow)), 0);
        assertEq(escrow.totalLockedBalance(address(usdc)), 0);
    }

    function test_ReleaseFunds_PayerConfirms_WithArbiter() public {
        uint256 id = _createAndFundInvoiceWithArbiter(); // arbiter set, 2% fee
        _deliverInvoice(id);

        uint256 payeeBefore = usdc.balanceOf(payee);
        uint256 arbiterBefore = usdc.balanceOf(arbiter);
        uint256 expectedFee = (AMOUNT * 200) / 10_000; // 2% = 20 USDC

        vm.prank(payer);
        escrow.releaseFunds(id);

        assertEq(usdc.balanceOf(payee), payeeBefore + AMOUNT - expectedFee);
        assertEq(usdc.balanceOf(arbiter), arbiterBefore + expectedFee);
        assertEq(usdc.balanceOf(address(escrow)), 0);
    }

    function test_ReleaseFunds_AutoReleaseAfterDelay() public {
        uint256 id = _createAndFundInvoice();
        _deliverInvoice(id);

        vm.warp(block.timestamp + 7 days + 1);

        uint256 payeeBefore = usdc.balanceOf(payee);
        escrow.triggerAutoRelease(id);

        assertEq(usdc.balanceOf(payee), payeeBefore + AMOUNT); // no fee (no arbiter)
        assertEq(usdc.balanceOf(address(escrow)), 0);
    }

    function test_ReleaseFunds_RevertWhenWrongState() public {
        uint256 id = _createAndFundInvoice();

        vm.prank(payer);
        vm.expectRevert("Wrong state");
        escrow.releaseFunds(id);
    }

    function test_ReleaseFunds_RevertWhenCalledByStranger() public {
        uint256 id = _createAndFundInvoice();
        _deliverInvoice(id);

        vm.prank(makeAddr("random"));
        vm.expectRevert("Not payer");
        escrow.releaseFunds(id);
    }

    function test_TriggerAutoRelease_RevertBeforeDelay() public {
        uint256 id = _createAndFundInvoice();
        _deliverInvoice(id);

        vm.expectRevert("Auto-release not yet eligible");
        escrow.triggerAutoRelease(id);
    }

    function test_CancelInvoice_FromCreated() public {
        vm.prank(payee);
        uint256 id = escrow.createInvoice(payer, address(0), address(usdc), AMOUNT, 7 days, 0, bytes32(0));

        vm.prank(payer);
        escrow.cancelInvoice(id);

        Invoice memory inv = escrow.getInvoice(id);
        assertTrue(inv.state == InvoiceState.Cancelled);
    }

    function test_CancelInvoice_FromFundedRefunds() public {
        uint256 id = _createAndFundInvoice();

        uint256 payerBefore = usdc.balanceOf(payer);

        vm.prank(payer);
        escrow.cancelInvoice(id);

        assertEq(usdc.balanceOf(payer), payerBefore + AMOUNT);
        assertEq(usdc.balanceOf(address(escrow)), 0);
        assertEq(escrow.totalLockedBalance(address(usdc)), 0);
    }

    function test_RaiseDispute_Success() public {
        uint256 id = _createAndFundInvoice();
        _deliverInvoice(id);

        vm.prank(payer);
        escrow.raiseDispute(id, "Quality issue");

        Invoice memory inv = escrow.getInvoice(id);
        assertTrue(inv.state == InvoiceState.Disputed);
    }

    function test_ResolveDispute_InFavourOfPayer() public {
        uint256 id = _createAndFundInvoiceWithArbiter();
        _deliverInvoice(id);

        vm.prank(payer);
        escrow.raiseDispute(id, "Not delivered");

        uint256 payerBefore = usdc.balanceOf(payer);

        vm.prank(arbiter);
        escrow.resolveDispute(id, 0, AMOUNT);

        assertEq(usdc.balanceOf(payer), payerBefore + AMOUNT);
        assertEq(usdc.balanceOf(address(escrow)), 0);
        assertEq(escrow.totalLockedBalance(address(usdc)), 0);
    }

    function test_ResolveDispute_Split() public {
        uint256 id = _createAndFundInvoiceWithArbiter();
        _deliverInvoice(id);

        vm.prank(payer);
        escrow.raiseDispute(id, "Partial delivery");

        vm.prank(arbiter);
        escrow.resolveDispute(id, AMOUNT / 2, AMOUNT / 2);

        assertEq(usdc.balanceOf(payee), AMOUNT / 2);
        assertEq(usdc.balanceOf(payer), 10_000e6 - AMOUNT + AMOUNT / 2);
        assertEq(usdc.balanceOf(address(escrow)), 0);
    }

    function test_ResolveDispute_RevertWhenAmountsMismatch() public {
        uint256 id = _createAndFundInvoiceWithArbiter();
        _deliverInvoice(id);

        vm.prank(payer);
        escrow.raiseDispute(id, "Issue");

        vm.prank(arbiter);
        vm.expectRevert("Amounts must sum to total");
        escrow.resolveDispute(id, AMOUNT / 2, AMOUNT / 3);
    }

    function test_TotalLockedBalance_MultipleInvoices() public {
        uint256 id1 = _createAndFundInvoice();
        uint256 id2 = _createAndFundInvoice();

        assertEq(escrow.totalLockedBalance(address(usdc)), AMOUNT * 2);

        _deliverInvoice(id1);
        assertEq(escrow.totalLockedBalance(address(usdc)), AMOUNT * 2); // still locked after delivery

        vm.prank(payer);
        escrow.releaseFunds(id1);
        assertEq(escrow.totalLockedBalance(address(usdc)), AMOUNT); // id1 unlocked, id2 still locked
    }

    function test_Pause_BlocksCreateInvoice() public {
        vm.prank(admin);
        escrow.pause();

        vm.prank(payee);
        vm.expectRevert();
        escrow.createInvoice(payer, address(0), address(usdc), AMOUNT, 7 days, 0, bytes32(0));
    }
}
