// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.13;

import {Script, console} from "forge-std/Script.sol";
import {SimpleLendingPool} from "../src/SimpleLendingPool.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract MockERC20 is ERC20 {
    constructor() ERC20("Mock Token", "MOCK") {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract CollateralToken is ERC20 {
    constructor() ERC20("Collateral Token", "CTOK") {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract SimpleLendingPoolScript is Script {
    SimpleLendingPool public simpleLendingPool;
    MockERC20 public token;
    CollateralToken public collateralToken;

    function run() public {
        vm.startBroadcast();

        token = new MockERC20();
        collateralToken = new CollateralToken();
        simpleLendingPool = new SimpleLendingPool(address(token), address(collateralToken));

        token.mint(msg.sender, 10_000 ether);
        collateralToken.mint(msg.sender, 10_000 ether);
        simpleLendingPool.setPrice(1e18);

        vm.stopBroadcast();

        console.log("MockERC20 (borrow token):", address(token));
        console.log("CollateralToken:", address(collateralToken));
        console.log("SimpleLendingPool:", address(simpleLendingPool));
    }
}
