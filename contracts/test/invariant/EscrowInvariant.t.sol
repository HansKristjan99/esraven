// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {InvoiceEscrow} from "../../src/InvoiceEscrow.sol";
import {MockERC20} from "../../src/mocks/MockERC20.sol";
import {InvoiceState} from "../../src/Types.sol";

contract EscrowInvariantTest is Test {
    InvoiceEscrow escrow;
    MockERC20 usdc;
    address admin = makeAddr("admin");
    address payer = makeAddr("payer");
    address payee = makeAddr("payee");
    address arbiter = makeAddr("arbiter");

    function setUp() public {
        vm.startPrank(admin);
        usdc = new MockERC20("USD Coin", "USDC", 6);
        escrow = new InvoiceEscrow(admin);
        escrow.grantRole(escrow.ARBITER_ROLE(), arbiter);
        escrow.setAllowedToken(address(usdc), true);
        vm.stopPrank();

        usdc.mint(payer, 1_000_000e6);
        vm.prank(payer);
        usdc.approve(address(escrow), type(uint256).max);
    }

    // Contract token balance must always cover what totalLockedBalance reports
    function test_ContractBalanceCoversFundedInvoices() public {
        vm.prank(payee);
        uint256 id1 = escrow.createInvoice(payer, address(0), address(usdc), 100e6, 7 days, 0, bytes32(0));

        vm.prank(payee);
        uint256 id2 = escrow.createInvoice(payer, arbiter, address(usdc), 200e6, 7 days, 200, bytes32(0));

        vm.prank(payer);
        escrow.fundInvoice(id1);
        vm.prank(payer);
        escrow.fundInvoice(id2);

        assertGe(usdc.balanceOf(address(escrow)), escrow.totalLockedBalance(address(usdc)));

        // Settle id1
        vm.prank(payee);
        escrow.claimDelivery(id1);
        vm.prank(payer);
        escrow.releaseFunds(id1);

        assertGe(usdc.balanceOf(address(escrow)), escrow.totalLockedBalance(address(usdc)));

        // Dispute and resolve id2
        vm.prank(payee);
        escrow.claimDelivery(id2);
        vm.prank(payer);
        escrow.raiseDispute(id2, "dispute");
        vm.prank(arbiter);
        escrow.resolveDispute(id2, 100e6, 100e6);

        assertGe(usdc.balanceOf(address(escrow)), escrow.totalLockedBalance(address(usdc)));
        assertEq(escrow.totalLockedBalance(address(usdc)), 0);
    }

    // After every settlement/cancel, locked balance should decrease exactly by invoice amount
    function test_LockedBalanceDecreasesOnSettle() public {
        vm.prank(payee);
        uint256 id = escrow.createInvoice(payer, address(0), address(usdc), 500e6, 0, 0, bytes32(0));

        vm.prank(payer);
        escrow.fundInvoice(id);
        assertEq(escrow.totalLockedBalance(address(usdc)), 500e6);

        vm.prank(payee);
        escrow.claimDelivery(id);

        vm.prank(payer);
        escrow.releaseFunds(id);
        assertEq(escrow.totalLockedBalance(address(usdc)), 0);
    }
}
