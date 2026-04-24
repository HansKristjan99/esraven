// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

enum InvoiceState {
    Created,    // 0 — invoice registered, no funds locked
    Funded,     // 1 — payer deposited ERC-20 tokens into escrow
    Delivered,  // 2 — payee marked delivery complete
    Disputed,   // 3 — payer raised a dispute after delivery claim
    Settled,    // 4 — funds released to payee (or arbiter resolved)
    Cancelled   // 5 — voided, funds returned to payer
}

struct Invoice {
    address payer;
    address payee;
    address arbiter;
    IERC20 token;
    uint256 amount;
    uint256 createdAt;
    uint256 fundedAt;
    uint256 deliveredAt;
    uint256 autoReleaseDelay;
    uint256 arbiterFeeBps;
    InvoiceState state;
    bytes32 metadataHash;
}
