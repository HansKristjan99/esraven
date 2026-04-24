// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IInvoiceEscrow {
    function createInvoice(
        address payer,
        address token,
        uint256 amount,
        uint256 autoReleaseDelay,
        uint256 arbiterFeeBps,
        bytes32 metadataHash
    ) external returns (uint256 invoiceId);

    function fundInvoice(uint256 invoiceId) external;

    function claimDelivery(uint256 invoiceId) external;

    function releaseFunds(uint256 invoiceId) external;

    function triggerAutoRelease(uint256 invoiceId) external;

    function raiseDispute(uint256 invoiceId, string calldata reason) external;

    function resolveDispute(
        uint256 invoiceId,
        uint256 payeeAmount,
        uint256 payerRefund
    ) external;

    function cancelInvoice(uint256 invoiceId) external;

    function getInvoice(uint256 invoiceId) external view returns (
        address payer,
        address payee,
        address arbiter,
        address token,
        uint256 amount,
        uint256 createdAt,
        uint256 fundedAt,
        uint256 deliveredAt,
        uint256 autoReleaseDelay,
        uint256 arbiterFeeBps
    );

    function totalLockedBalance(address token) external view returns (uint256);

    function invoiceCount() external view returns (uint256);
}
