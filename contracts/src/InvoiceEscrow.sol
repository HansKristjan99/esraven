// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {Invoice, InvoiceState} from "./Types.sol";

contract InvoiceEscrow is ReentrancyGuard, AccessControl, Pausable {
    using SafeERC20 for IERC20;

    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant ARBITER_ROLE = keccak256("ARBITER_ROLE");

    mapping(uint256 invoiceId => Invoice) public invoices;
    uint256 public invoiceCount;

    mapping(address token => bool) public allowedTokens;

    event InvoiceCreated(
        uint256 indexed invoiceId,
        address indexed payer,
        address indexed payee,
        address token,
        uint256 amount,
        bytes32 metadataHash
    );

    event FundsLocked(
        uint256 indexed invoiceId,
        address indexed payer,
        address token,
        uint256 amount
    );

    event DeliveryConfirmed(
        uint256 indexed invoiceId,
        address indexed payee,
        uint256 timestamp
    );

    event DisputeRaised(
        uint256 indexed invoiceId,
        address indexed payer,
        string reason
    );

    event FundsReleased(
        uint256 indexed invoiceId,
        address indexed payee,
        uint256 amountToPayee,
        uint256 arbiterFee
    );

    event DisputeResolved(
        uint256 indexed invoiceId,
        address indexed arbiter,
        address winner,
        uint256 payeeAmount,
        uint256 payerRefund
    );

    event InvoiceCancelled(
        uint256 indexed invoiceId,
        address indexed cancelledBy,
        uint256 refundAmount
    );

    constructor(address admin) {
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
    }

    function createInvoice(
        address payer,
        address token,
        uint256 amount,
        uint256 autoReleaseDelay,
        uint256 arbiterFeeBps,
        bytes32 metadataHash
    ) external whenNotPaused returns (uint256 invoiceId) {
        require(payer != address(0), "Invalid payer");
        require(token != address(0), "Invalid token");
        require(amount > 0, "Invalid amount");

        invoiceId = invoiceCount++;
        Invoice storage inv = invoices[invoiceId];

        inv.payer = payer;
        inv.payee = msg.sender;
        inv.arbiter = address(0);
        inv.token = IERC20(token);
        inv.amount = amount;
        inv.createdAt = block.timestamp;
        inv.fundedAt = 0;
        inv.deliveredAt = 0;
        inv.autoReleaseDelay = autoReleaseDelay;
        inv.arbiterFeeBps = arbiterFeeBps;
        inv.state = InvoiceState.Created;
        inv.metadataHash = metadataHash;

        emit InvoiceCreated(invoiceId, payer, msg.sender, token, amount, metadataHash);
    }

    function fundInvoice(uint256 invoiceId) external nonReentrant whenNotPaused {
        Invoice storage inv = invoices[invoiceId];
        require(msg.sender == inv.payer, "Not payer");
        require(inv.state == InvoiceState.Created, "Wrong state");

        inv.state = InvoiceState.Funded;
        inv.fundedAt = block.timestamp;

        inv.token.safeTransferFrom(msg.sender, address(this), inv.amount);

        emit FundsLocked(invoiceId, msg.sender, address(inv.token), inv.amount);
    }

    function claimDelivery(uint256 invoiceId) external whenNotPaused {
        Invoice storage inv = invoices[invoiceId];
        require(msg.sender == inv.payee, "Not payee");
        require(inv.state == InvoiceState.Funded, "Wrong state");

        inv.state = InvoiceState.Delivered;
        inv.deliveredAt = block.timestamp;

        emit DeliveryConfirmed(invoiceId, msg.sender, block.timestamp);
    }

    function releaseFunds(uint256 invoiceId) external nonReentrant whenNotPaused {
        Invoice storage inv = invoices[invoiceId];
        require(
            msg.sender == inv.payer || _autoReleaseEligible(inv),
            "Not authorized"
        );
        require(inv.state == InvoiceState.Delivered, "Wrong state");

        inv.state = InvoiceState.Settled;

        uint256 fee = _calculateArbiterFee(inv);
        uint256 payeeAmount = inv.amount - fee;

        inv.token.safeTransfer(inv.payee, payeeAmount);
        if (fee > 0 && inv.arbiter != address(0)) {
            inv.token.safeTransfer(inv.arbiter, fee);
        }

        emit FundsReleased(invoiceId, inv.payee, payeeAmount, fee);
    }

    function triggerAutoRelease(uint256 invoiceId) external nonReentrant {
        Invoice storage inv = invoices[invoiceId];
        require(_autoReleaseEligible(inv), "Auto-release not yet eligible");
        require(inv.state == InvoiceState.Delivered, "Wrong state");

        inv.state = InvoiceState.Settled;

        uint256 fee = _calculateArbiterFee(inv);
        uint256 payeeAmount = inv.amount - fee;

        inv.token.safeTransfer(inv.payee, payeeAmount);
        if (fee > 0 && inv.arbiter != address(0)) {
            inv.token.safeTransfer(inv.arbiter, fee);
        }

        emit FundsReleased(invoiceId, inv.payee, payeeAmount, fee);
    }

    function raiseDispute(uint256 invoiceId, string calldata reason)
        external
        whenNotPaused
    {
        Invoice storage inv = invoices[invoiceId];
        require(msg.sender == inv.payer, "Not payer");
        require(inv.state == InvoiceState.Delivered, "Wrong state");

        inv.state = InvoiceState.Disputed;

        emit DisputeRaised(invoiceId, msg.sender, reason);
    }

    function resolveDispute(
        uint256 invoiceId,
        uint256 payeeAmount,
        uint256 payerRefund
    ) external nonReentrant onlyRole(ARBITER_ROLE) {
        Invoice storage inv = invoices[invoiceId];
        require(inv.state == InvoiceState.Disputed, "Wrong state");
        require(payeeAmount + payerRefund == inv.amount, "Amounts must sum to total");

        inv.state = InvoiceState.Settled;

        address winner = payeeAmount > 0 ? inv.payee : inv.payer;

        if (payeeAmount > 0) {
            inv.token.safeTransfer(inv.payee, payeeAmount);
        }
        if (payerRefund > 0) {
            inv.token.safeTransfer(inv.payer, payerRefund);
        }

        emit DisputeResolved(invoiceId, msg.sender, winner, payeeAmount, payerRefund);
    }

    function cancelInvoice(uint256 invoiceId) external nonReentrant whenNotPaused {
        Invoice storage inv = invoices[invoiceId];
        require(
            msg.sender == inv.payer || msg.sender == inv.payee,
            "Not authorized"
        );
        require(
            inv.state == InvoiceState.Created || inv.state == InvoiceState.Funded,
            "Cannot cancel in this state"
        );

        uint256 refundAmount = 0;
        if (inv.state == InvoiceState.Funded) {
            refundAmount = inv.amount;
        }

        inv.state = InvoiceState.Cancelled;

        if (refundAmount > 0) {
            inv.token.safeTransfer(inv.payer, refundAmount);
        }

        emit InvoiceCancelled(invoiceId, msg.sender, refundAmount);
    }

    function getInvoice(uint256 invoiceId)
        external
        view
        returns (Invoice memory)
    {
        return invoices[invoiceId];
    }

    function totalLockedBalance(address token) external view returns (uint256) {
        uint256 locked = 0;
        for (uint256 i = 0; i < invoiceCount; i++) {
            Invoice storage inv = invoices[i];
            if (
                address(inv.token) == token
                && (inv.state == InvoiceState.Funded
                    || inv.state == InvoiceState.Delivered
                    || inv.state == InvoiceState.Disputed)
            ) {
                locked += inv.amount;
            }
        }
        return locked;
    }

    function setAllowedToken(address token, bool allowed)
        external
        onlyRole(ADMIN_ROLE)
    {
        allowedTokens[token] = allowed;
    }

    function pause() external onlyRole(ADMIN_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(ADMIN_ROLE) {
        _unpause();
    }

    function _calculateArbiterFee(Invoice storage inv)
        internal
        view
        returns (uint256)
    {
        return (inv.amount * inv.arbiterFeeBps) / 10_000;
    }

    function _autoReleaseEligible(Invoice storage inv)
        internal
        view
        returns (bool)
    {
        return
            inv.state == InvoiceState.Delivered
            && block.timestamp >= inv.deliveredAt + inv.autoReleaseDelay;
    }
}
