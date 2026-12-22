// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {UpgradeToV2} from "../script/UpgradeToV2.s.sol";
import {StableCoinV2} from "../src/StableCoinV2.sol";
import {BaseTest} from "./Base.t.sol";

/// @notice Runs the real upgrade script. In a test, its vm.startBroadcast() sends as DEFAULT_SENDER.
contract UpgradeScriptTest is BaseTest {
    UpgradeToV2 internal script;

    function setUp() public override {
        super.setUp();
        script = new UpgradeToV2();

        vm.prank(minter);
        coin.mint(alice, 250 * ONE_DOLLAR);
    }

    function test_ScriptUpgradesAndKeepsState() public {
        bytes32 upgraderRole = coin.UPGRADER_ROLE(); // read before vm.prank
        vm.prank(admin);
        coin.grantRole(upgraderRole, DEFAULT_SENDER);

        address implBefore = script.implementationOf(address(coin));

        StableCoinV2 coinV2 = script.upgrade(address(coin));

        assertEq(address(coinV2), address(coin));
        assertNotEq(script.implementationOf(address(coin)), implBefore);
        assertEq(coinV2.version(), "2");
        assertEq(coinV2.balanceOf(alice), 250_000_000);
        assertEq(coinV2.totalSupply(), 250_000_000);
    }

    function test_RevertWhen_SignerIsNotUpgrader() public {
        bytes32 upgraderRole = coin.UPGRADER_ROLE(); // read before vm.expectRevert

        vm.expectRevert(
            abi.encodeWithSelector(
                IAccessControl.AccessControlUnauthorizedAccount.selector, DEFAULT_SENDER, upgraderRole
            )
        );
        script.upgrade(address(coin));
    }
}
