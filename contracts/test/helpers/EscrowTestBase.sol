// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {InvoiceEscrow} from "../../src/InvoiceEscrow.sol";
import {MockERC20} from "../../src/mocks/MockERC20.sol";

abstract contract EscrowTestBase is Test {
    InvoiceEscrow escrow;
    MockERC20 usdc;

    address admin = makeAddr("admin");
    address payer = makeAddr("payer");
    address payee = makeAddr("payee");
    address arbiter = makeAddr("arbiter");

    uint256 constant AMOUNT = 1000e6; // 1000 USDC (6 decimals)

    function setUp() public virtual {
        vm.startPrank(admin);
        usdc = new MockERC20("USD Coin", "USDC", 6);
        escrow = new InvoiceEscrow(admin);
        escrow.grantRole(escrow.ARBITER_ROLE(), arbiter);
        escrow.setAllowedToken(address(usdc), true);
        vm.stopPrank();

        usdc.mint(payer, 10_000e6);

        vm.prank(payer);
        usdc.approve(address(escrow), type(uint256).max);
    }

    // Creates invoice with no arbiter (arbiter = address(0), fee irrelevant, payee gets all)
    function _createAndFundInvoice() internal returns (uint256 id) {
        vm.prank(payee);
        id = escrow.createInvoice(payer, address(0), address(usdc), AMOUNT, 7 days, 0, bytes32(0));
        vm.prank(payer);
        escrow.fundInvoice(id);
    }

    // Creates invoice with arbiter and fee
    function _createAndFundInvoiceWithArbiter() internal returns (uint256 id) {
        vm.prank(payee);
        id = escrow.createInvoice(payer, arbiter, address(usdc), AMOUNT, 7 days, 200, bytes32(0));
        vm.prank(payer);
        escrow.fundInvoice(id);
    }

    function _deliverInvoice(uint256 id) internal {
        vm.prank(payee);
        escrow.claimDelivery(id);
    }
}
