// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.13;

import {Script} from "forge-std/Script.sol";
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
    address public user = address(1);

    function run() public {
        vm.startBroadcast();
        token = new MockERC20();
        collateralToken = new CollateralToken();
        token.mint(user, 1000 ether);
        simpleLendingPool = new SimpleLendingPool(address(token),address(collateralToken));

        vm.stopBroadcast();
    }
}
