// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console2} from "forge-std/Script.sol";
import {EscrowV1} from "../src/EscrowV1.sol";
import {EscrowV2} from "../src/EscrowV2.sol";

contract Upgrade is Script {
    function run() external returns (address proxyAddress, address implementationAddress) {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        proxyAddress = vm.envAddress("PROXY_ADDRESS");

        vm.startBroadcast(deployerPrivateKey);
        EscrowV2 implementation = new EscrowV2();
        EscrowV1 proxy = EscrowV1(payable(proxyAddress));
        proxy.upgradeToAndCall(address(implementation), bytes(""));
        vm.stopBroadcast();

        implementationAddress = address(implementation);
        string memory upgradedVersion = EscrowV2(payable(proxyAddress)).version();
        require(keccak256(bytes(upgradedVersion)) == keccak256(bytes("V2")), "V2 upgrade check failed");

        console2.log("Escrow proxy (unchanged):", proxyAddress);
        console2.log("EscrowV2 implementation:", implementationAddress);
        console2.log("Proxy version:", upgradedVersion);
    }
}
