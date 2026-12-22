// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {StableCoin} from "../src/StableCoin.sol";
import {StableCoinV2} from "../src/StableCoinV2.sol";

/// @notice Upgrades an existing StableCoin proxy to StableCoinV2.
/// @dev The signing key is NOT read here. Pass it on the command line, as with Deploy.s.sol.
contract UpgradeToV2 is Script {
    // ERC-1967: bytes32(uint256(keccak256("eip1967.proxy.implementation")) - 1)
    bytes32 internal constant IMPLEMENTATION_SLOT = 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;

    function run() external returns (StableCoinV2) {
        return upgrade(vm.envAddress("PROXY"));
    }

    function upgrade(address proxy) public returns (StableCoinV2 coinV2) {
        StableCoin coin = StableCoin(proxy);
        address oldImpl = implementationOf(proxy);
        uint256 supplyBefore = coin.totalSupply();

        vm.startBroadcast();
        StableCoinV2 newImpl = new StableCoinV2();
        coin.upgradeToAndCall(address(newImpl), "");
        vm.stopBroadcast();

        coinV2 = StableCoinV2(proxy);
        require(implementationOf(proxy) == address(newImpl), "slot not updated");
        require(implementationOf(proxy) != oldImpl, "implementation did not change");
        require(coinV2.totalSupply() == supplyBefore, "supply changed");
        require(keccak256(bytes(coinV2.version())) == keccak256("2"), "not V2");

        console.log("Old implementation:", oldImpl);
        console.log("New implementation:", address(newImpl));
        console.log("Proxy (unchanged): ", proxy);
    }

    function implementationOf(address proxy) public view returns (address) {
        return address(uint160(uint256(vm.load(proxy, IMPLEMENTATION_SLOT))));
    }
}
