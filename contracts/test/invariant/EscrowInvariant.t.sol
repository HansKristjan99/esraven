// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {InvoiceEscrow} from "../../src/InvoiceEscrow.sol";
import {MockERC20} from "../../src/mocks/MockERC20.sol";

contract EscrowInvariantTest is Test {
    InvoiceEscrow escrow;
    MockERC20 usdc;
    address admin = makeAddr("admin");
    address payer = makeAddr("payer");
    address payee = makeAddr("payee");

    function setUp() public {
        vm.startPrank(admin);
        usdc = new MockERC20("USD Coin", "USDC", 6);
        escrow = new InvoiceEscrow(admin);
        vm.stopPrank();

        usdc.mint(payer, 1_000_000e6);
        vm.prank(payer);
        usdc.approve(address(escrow), type(uint256).max);
    }

    function test_ContractBalanceCoversFundedInvoices() public {
        vm.prank(payee);
        uint256 id1 = escrow.createInvoice(payer, address(usdc), 100e6, 7 days, 0, bytes32(0));

        vm.prank(payee);
        uint256 id2 = escrow.createInvoice(payer, address(usdc), 200e6, 7 days, 0, bytes32(0));

        vm.prank(payer);
        escrow.fundInvoice(id1);

        vm.prank(payer);
        escrow.fundInvoice(id2);

        uint256 locked = escrow.totalLockedBalance(address(usdc));
        uint256 balance = usdc.balanceOf(address(escrow));

        assertGe(balance, locked);

        // After settlement, balance should still be >= locked
        vm.prank(payee);
        escrow.claimDelivery(id1);

        vm.prank(payer);
        escrow.releaseFunds(id1);

        locked = escrow.totalLockedBalance(address(usdc));
        balance = usdc.balanceOf(address(escrow));

        assertGe(balance, locked);
    }
}
