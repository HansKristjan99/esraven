// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {EscrowTestBase} from "../helpers/EscrowTestBase.sol";
import {InvoiceEscrow} from "../../src/InvoiceEscrow.sol";

contract FuzzEscrowTest is EscrowTestBase {
    function testFuzz_FundAndSettle_NoArbiter(uint256 amount, uint32 delay) public {
        amount = bound(amount, 1e6, 1_000_000e6);
        delay = uint32(bound(delay, 1 hours, 30 days));

        usdc.mint(payer, amount);
        vm.prank(payer);
        usdc.approve(address(escrow), amount);

        vm.prank(payee);
        uint256 id = escrow.createInvoice(payer, address(0), address(usdc), amount, delay, 0, bytes32(0));

        vm.prank(payer);
        escrow.fundInvoice(id);

        vm.prank(payee);
        escrow.claimDelivery(id);

        vm.prank(payer);
        escrow.releaseFunds(id);

        assertEq(usdc.balanceOf(payee), amount);
        assertEq(usdc.balanceOf(address(escrow)), 0);
        assertEq(escrow.totalLockedBalance(address(usdc)), 0);
    }

    function testFuzz_FundAndCancel(uint256 amount) public {
        amount = bound(amount, 1e6, 1_000_000e6);

        usdc.mint(payer, amount);
        vm.prank(payer);
        usdc.approve(address(escrow), amount);

        vm.prank(payee);
        uint256 id = escrow.createInvoice(payer, address(0), address(usdc), amount, 7 days, 0, bytes32(0));

        vm.prank(payer);
        escrow.fundInvoice(id);

        uint256 payerBefore = usdc.balanceOf(payer);

        vm.prank(payer);
        escrow.cancelInvoice(id);

        assertEq(usdc.balanceOf(payer), payerBefore + amount);
        assertEq(escrow.totalLockedBalance(address(usdc)), 0);
    }

    function testFuzz_ArbiterFeeCalculation(uint256 amount, uint256 bps) public {
        amount = bound(amount, 1e6, 1_000_000e6);
        bps = bound(bps, 0, escrow.MAX_FEE_BPS()); // bounded to MAX_FEE_BPS

        usdc.mint(payer, amount);
        vm.prank(payer);
        usdc.approve(address(escrow), amount);

        vm.prank(payee);
        uint256 id = escrow.createInvoice(payer, arbiter, address(usdc), amount, 0, bps, bytes32(0));

        vm.prank(payer);
        escrow.fundInvoice(id);

        vm.prank(payee);
        escrow.claimDelivery(id);

        vm.prank(payer);
        escrow.releaseFunds(id);

        uint256 expectedFee = (amount * bps) / 10_000;
        assertEq(usdc.balanceOf(payee), amount - expectedFee);
        assertEq(usdc.balanceOf(arbiter), expectedFee);
        assertEq(usdc.balanceOf(address(escrow)), 0);
    }

    function testFuzz_LockedBalanceTracking(uint256 amount1, uint256 amount2) public {
        amount1 = bound(amount1, 1e6, 100_000e6);
        amount2 = bound(amount2, 1e6, 100_000e6);

        usdc.mint(payer, amount1 + amount2);
        vm.prank(payer);
        usdc.approve(address(escrow), type(uint256).max);

        vm.prank(payee);
        uint256 id1 = escrow.createInvoice(payer, address(0), address(usdc), amount1, 0, 0, bytes32(0));
        vm.prank(payer);
        escrow.fundInvoice(id1);

        vm.prank(payee);
        uint256 id2 = escrow.createInvoice(payer, address(0), address(usdc), amount2, 0, 0, bytes32(0));
        vm.prank(payer);
        escrow.fundInvoice(id2);

        assertEq(escrow.totalLockedBalance(address(usdc)), amount1 + amount2);

        vm.prank(payee);
        escrow.claimDelivery(id1);
        vm.prank(payer);
        escrow.releaseFunds(id1);

        assertEq(escrow.totalLockedBalance(address(usdc)), amount2);
        assertEq(usdc.balanceOf(address(escrow)), amount2); // only id2 remains
    }
}
