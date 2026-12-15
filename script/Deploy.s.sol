// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console2} from "forge-std/Script.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {EscrowV1} from "../src/EscrowV1.sol";

contract Deploy is Script {
    function run() external returns (EscrowV1 implementation, ERC1967Proxy proxy) {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        vm.startBroadcast(deployerPrivateKey);
        implementation = new EscrowV1();
        bytes memory initializationData = abi.encodeCall(EscrowV1.initialize, (deployer));
        proxy = new ERC1967Proxy(address(implementation), initializationData);
        vm.stopBroadcast();

        console2.log("EscrowV1 implementation:", address(implementation));
        console2.log("Escrow proxy:", address(proxy));
    }
}
