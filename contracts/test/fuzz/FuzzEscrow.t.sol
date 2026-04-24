// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {EscrowTestBase} from "../helpers/EscrowTestBase.sol";

contract FuzzEscrowTest is EscrowTestBase {
    function testFuzz_FundAndSettle(uint256 amount, uint32 delay) public {
        amount = bound(amount, 1e6, 1_000_000e6);
        delay = uint32(bound(delay, 1 hours, 30 days));

        usdc.mint(payer, amount);
        vm.prank(payer);
        usdc.approve(address(escrow), amount);

        vm.prank(payee);
        uint256 id = escrow.createInvoice(payer, address(usdc), amount, delay, 0, bytes32(0));

        vm.prank(payer);
        escrow.fundInvoice(id);

        vm.prank(payee);
        escrow.claimDelivery(id);

        vm.prank(payer);
        escrow.releaseFunds(id);

        assertEq(usdc.balanceOf(payee), amount);
        assertEq(usdc.balanceOf(address(escrow)), 0);
    }

    function testFuzz_FundAndCancel(uint256 amount) public {
        amount = bound(amount, 1e6, 1_000_000e6);

        usdc.mint(payer, amount);
        vm.prank(payer);
        usdc.approve(address(escrow), amount);

        vm.prank(payee);
        uint256 id = escrow.createInvoice(payer, address(usdc), amount, 7 days, 0, bytes32(0));

        vm.prank(payer);
        escrow.fundInvoice(id);

        uint256 payerBefore = usdc.balanceOf(payer);

        vm.prank(payer);
        escrow.cancelInvoice(id);

        assertEq(usdc.balanceOf(payer), payerBefore + amount);
    }

    function testFuzz_ArbiterFeeCalculation(uint256 amount, uint256 bps) public {
        amount = bound(amount, 1e6, 1_000_000e6);
        bps = bound(bps, 0, 10_000);

        usdc.mint(payer, amount);
        vm.prank(payer);
        usdc.approve(address(escrow), amount);

        vm.prank(payee);
        uint256 id = escrow.createInvoice(payer, address(usdc), amount, 0, bps, bytes32(0));

        vm.prank(payer);
        escrow.fundInvoice(id);

        vm.prank(payee);
        escrow.claimDelivery(id);

        vm.prank(payer);
        escrow.releaseFunds(id);

        uint256 expectedFee = (amount * bps) / 10_000;
        assertEq(usdc.balanceOf(payee), amount - expectedFee);
    }
}
