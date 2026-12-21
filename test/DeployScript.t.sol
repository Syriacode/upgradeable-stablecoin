// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {Deploy} from "../script/Deploy.s.sol";
import {StableCoin} from "../src/StableCoin.sol";

/// @notice Runs the real deploy script, so what goes to the live chain is what was tested.
contract DeployScriptTest is Test {
    // ERC-1967: keccak256("eip1967.proxy.implementation") - 1
    bytes32 internal constant IMPLEMENTATION_SLOT = bytes32(uint256(keccak256("eip1967.proxy.implementation")) - 1);

    function test_ScriptDeploysInitializedProxy() public {
        address admin = makeAddr("admin");
        vm.setEnv("ADMIN", vm.toString(admin));

        (StableCoin implementation, StableCoin coin) = new Deploy().run();

        address slotValue = address(uint160(uint256(vm.load(address(coin), IMPLEMENTATION_SLOT))));
        assertEq(slotValue, address(implementation));
        assertTrue(coin.hasRole(coin.DEFAULT_ADMIN_ROLE(), admin));
        assertEq(coin.name(), "Test USD");
        assertEq(coin.decimals(), 6);

        vm.expectRevert(Initializable.InvalidInitialization.selector);
        implementation.initialize("Test USD", "TUSD", admin);
    }
}
