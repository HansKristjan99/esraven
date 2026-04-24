// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {InvoiceEscrow} from "../src/InvoiceEscrow.sol";

contract DeployScript is Script {
    function run() external returns (InvoiceEscrow escrow) {
        address admin = vm.envAddress("ADMIN_ADDRESS");
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");

        vm.startBroadcast(deployerKey);

        escrow = new InvoiceEscrow(admin);

        console2.log("InvoiceEscrow deployed at:", address(escrow));
        console2.log("Admin:", admin);

        vm.stopBroadcast();
    }
}
