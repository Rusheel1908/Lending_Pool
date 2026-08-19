// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Test} from "forge-std/Test.sol";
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

contract SimpleLendingPoolTest is Test {
    SimpleLendingPool public simpleLendingPool;
    MockERC20 public token;
    CollateralToken public collateralToken;
    address public user = address(1);
    address public user2 = address(2);
    address public user3 = address(3);

    function setUp() public {
        token = new MockERC20();
        collateralToken = new CollateralToken();
        collateralToken.mint(user, 1000 ether);
        token.mint(user, 1000 ether);
        token.mint(user2, 1000 ether);
        token.mint(user3, 1000 ether);
        simpleLendingPool = new SimpleLendingPool(
            address(token),
            address(collateralToken)
        );
    }
    function _seedLiquidity(uint256 amount) internal {
        vm.startPrank(user2);
        token.approve(address(simpleLendingPool), amount);
        simpleLendingPool.deposit(amount);
        vm.stopPrank();
    }
    // =============================================================
    //                         DEPOSIT
    // =============================================================

    function test_Deposit_Success() public {
        vm.startPrank(user);
        token.approve(address(simpleLendingPool), 2);
        vm.expectEmit(true, false, false, true);
        emit SimpleLendingPool.Deposited(user, 2);
        simpleLendingPool.deposit(2);
        assertEq(simpleLendingPool.depositions(user), 2);
        assertEq(token.balanceOf(address(simpleLendingPool)), 2);
        vm.stopPrank();
    }
    function test_Deposit_RevertOnZeroAmount() public {
        vm.startPrank(user);
        token.approve(address(simpleLendingPool), 2);
        vm.expectRevert();
        simpleLendingPool.deposit(0);
        vm.stopPrank();
    }
    function test_Deposit_RevertWithoutApproval() public {
        vm.startPrank(user);
        vm.expectRevert();
        simpleLendingPool.deposit(2);
        vm.stopPrank();
    }
    function test_Deposit_UpdatesUserShares() public {
        vm.startPrank(user);
        token.approve(address(simpleLendingPool), 2);
        simpleLendingPool.deposit(2);
        assertEq(simpleLendingPool.depositions(user), 2);
        vm.stopPrank();
    }
    function test_Deposit_TransfersTokensToPool() public {
        vm.startPrank(user);
        token.approve(address(simpleLendingPool), 2);
        simpleLendingPool.deposit(2);
        assertEq(token.balanceOf(address(simpleLendingPool)), 2);
        vm.stopPrank();
    }
    function test_Deposit_NoInterestWithoutBorrower() public {
        uint256 amount = 100 ether;
        vm.startPrank(user);
        token.approve(address(simpleLendingPool), amount);
        simpleLendingPool.deposit(amount);
        vm.stopPrank();
        vm.warp(block.timestamp + 365 days);
        vm.startPrank(user2);
        token.approve(address(simpleLendingPool), amount);
        simpleLendingPool.deposit(amount);
        vm.stopPrank();
        assertEq(simpleLendingPool.depositions(user), amount);
        assertEq(simpleLendingPool.depositions(user2), amount);
        assertEq(simpleLendingPool.supplyIndex(), 1e18);
    }

    // =============================================================
    //                         WITHDRAW
    // =============================================================

    function test_Withdraw_Success() public {
        vm.startPrank(user);
        token.approve(address(simpleLendingPool), 6);
        simpleLendingPool.deposit(3);
        vm.expectEmit(true, false, false, true);
        emit SimpleLendingPool.Withdrawed(user, 3);
        simpleLendingPool.withdraw(3);
        assertEq(simpleLendingPool.depositions(user), 0);
        assertEq(token.balanceOf(address(simpleLendingPool)), 0);
        vm.stopPrank();
    }
    function test_Withdraw_RevertOnZeroAmount() public {
        vm.startPrank(user);
        vm.expectRevert();
        simpleLendingPool.withdraw(0);
        vm.stopPrank();
    }

    function test_Withdraw_RevertInsufficientFunds() public {
        vm.startPrank(user);
        vm.expectRevert();
        simpleLendingPool.withdraw(2);
        vm.stopPrank();
    }

    function test_Withdraw_UpdatesUserBalance() public {
        vm.startPrank(user);
        token.approve(address(simpleLendingPool), 2);
        simpleLendingPool.deposit(2);
        simpleLendingPool.withdraw(2);
        assertEq(simpleLendingPool.depositions(user), 0);
        vm.stopPrank();
    }
    function test_Withdraw_TransfersTokensToUser() public {
        vm.startPrank(user);
        token.approve(address(simpleLendingPool), 2);
        simpleLendingPool.deposit(2);
        simpleLendingPool.withdraw(2);
        assertEq(token.balanceOf(address(simpleLendingPool)), 0);
        assertEq(token.balanceOf(user), 1000 ether);
        vm.stopPrank();
    }
    function test_Withdraw_NoInterestWithoutBorrowers() public {
        uint256 depositAmount = 100 ether;
        uint256 withdrawAmount = 50 ether;
        vm.startPrank(user);
        token.approve(address(simpleLendingPool), depositAmount);
        simpleLendingPool.deposit(depositAmount);
        vm.warp(block.timestamp + 365 days);
        simpleLendingPool.withdraw(withdrawAmount);
        vm.stopPrank();
        assertEq(simpleLendingPool.supplyIndex(), 1e18);
        assertEq(
            simpleLendingPool.depositions(user),
            depositAmount - withdrawAmount
        );
        assertEq(token.balanceOf(address(simpleLendingPool)), 50 ether);
    }

    // =============================================================
    //                    COLLATERAL&BORROW
    // =============================================================

    function test_DepositCollateral_Success() public {
        vm.startPrank(user);
        collateralToken.approve(address(simpleLendingPool), 10);
        simpleLendingPool.depositCollateral(10);
        assertEq(simpleLendingPool.collateralBalances(user), 10);
        vm.stopPrank();
    }
    function test_Borrow_Success() public {
        simpleLendingPool.setPrice(1e18);
        _seedLiquidity(1000 ether);
        vm.startPrank(user);
        collateralToken.approve(address(simpleLendingPool), 10);
        simpleLendingPool.depositCollateral(10);
        simpleLendingPool.borrow(4);
        assertEq(simpleLendingPool.borrowBalances(user), 4);
        vm.stopPrank();
    }
    function test_DepositCollateral_RevertOnZeroAmount() public {
        vm.startPrank(user);
        vm.expectRevert();
        simpleLendingPool.depositCollateral(0);
        vm.stopPrank();
    }
    function test_Borrow_RevertOnZeroAmount() public {
        simpleLendingPool.setPrice(1e18);
        vm.startPrank(user);
        collateralToken.approve(address(simpleLendingPool), 10);
        simpleLendingPool.depositCollateral(10);
        vm.expectRevert();
        simpleLendingPool.borrow(0);
        vm.stopPrank();
    }
    function test_Borrow_RevertWithNoCollateral() public {
        simpleLendingPool.setPrice(1e18);
        vm.startPrank(user);
        vm.expectRevert();
        simpleLendingPool.borrow(4);
        vm.stopPrank();
    }
    function test_Borrow_RevertExceedsLTV() public {
        simpleLendingPool.setPrice(1e18);
        vm.startPrank(user);
        collateralToken.approve(address(simpleLendingPool), 10);
        simpleLendingPool.depositCollateral(10);
        vm.expectRevert();
        simpleLendingPool.borrow(10);
        vm.stopPrank();
    }
    function test_Borrow_RevertExceedsLTV_WithExistingDebt() public {
        simpleLendingPool.setPrice(1e18);
        _seedLiquidity(1000 ether);
        vm.startPrank(user);
        collateralToken.approve(address(simpleLendingPool), 10);
        simpleLendingPool.depositCollateral(10);
        simpleLendingPool.borrow(4);
        vm.expectRevert();
        simpleLendingPool.borrow(4);
        vm.stopPrank();
    }

    // =============================================================
    //                         REPAY
    // =============================================================

    function test_Repay_Success_Partial() public {
        simpleLendingPool.setPrice(1e18);
        _seedLiquidity(1000 ether);
        vm.startPrank(user);
        collateralToken.approve(address(simpleLendingPool), 10);
        simpleLendingPool.depositCollateral(10);
        simpleLendingPool.borrow(4);
        token.approve(address(simpleLendingPool), 2);
        vm.expectEmit(true, false, false, true);
        emit SimpleLendingPool.Repayed(user, 2);
        simpleLendingPool.repay(2);
        assertEq(simpleLendingPool.borrowBalances(user), 2);
        vm.stopPrank();
    }
    function test_Repay_Success_Full() public {
        simpleLendingPool.setPrice(1e18);
        _seedLiquidity(1000 ether);
        vm.startPrank(user);
        collateralToken.approve(address(simpleLendingPool), 10);
        simpleLendingPool.depositCollateral(10);
        simpleLendingPool.borrow(4);
        token.approve(address(simpleLendingPool), 4);
        vm.expectEmit(true, false, false, true);
        emit SimpleLendingPool.Repayed(user, 4);
        simpleLendingPool.repay(4);
        assertEq(simpleLendingPool.borrowBalances(user), 0);
        vm.stopPrank();
    }
    function test_Repay_RevertOnZeroAmount() public {
        simpleLendingPool.setPrice(1e18);
        _seedLiquidity(1000 ether);
        vm.startPrank(user);
        collateralToken.approve(address(simpleLendingPool), 10);
        simpleLendingPool.depositCollateral(10);
        simpleLendingPool.borrow(4);
        token.approve(address(simpleLendingPool), 2);
        vm.expectRevert();
        simpleLendingPool.repay(0);
        vm.stopPrank();
    }
    function test_Repay_RevertNoBalance() public {
        simpleLendingPool.setPrice(1e18);
        _seedLiquidity(1000 ether);
        vm.startPrank(user);
        collateralToken.approve(address(simpleLendingPool), 10);
        simpleLendingPool.depositCollateral(10);
        simpleLendingPool.borrow(4);
        token.approve(address(simpleLendingPool), 4);
        simpleLendingPool.repay(4);
        token.approve(address(simpleLendingPool), 4);
        vm.expectRevert();
        simpleLendingPool.repay(4);
        vm.stopPrank();
    }
    function test_Repay_RevertOverpay() public {
        simpleLendingPool.setPrice(1e18);
        _seedLiquidity(1000 ether);
        vm.startPrank(user);
        collateralToken.approve(address(simpleLendingPool), 10);
        simpleLendingPool.depositCollateral(10);
        simpleLendingPool.borrow(4);
        token.approve(address(simpleLendingPool), 6);
        vm.expectRevert();
        simpleLendingPool.repay(6);
        vm.stopPrank();
    }

    // =============================================================
    //                    WITHDRAWCOLLATERAL
    // =============================================================

    function test_WithdrawCollateral_Success_NoDebt() public {
        simpleLendingPool.setPrice(1e18);
        _seedLiquidity(1000 ether);
        vm.startPrank(user);
        collateralToken.approve(address(simpleLendingPool), 10);
        simpleLendingPool.depositCollateral(10);
        simpleLendingPool.borrow(4);
        token.approve(address(simpleLendingPool), 4);
        simpleLendingPool.repay(4);
        vm.expectEmit(true, false, false, true);
        emit SimpleLendingPool.CollateralWithdrawed(user, 10);
        simpleLendingPool.withdrawCollateral(10);
        assertEq(simpleLendingPool.collateralBalances(user), 0);
        vm.stopPrank();
    }
    function test_WithdrawCollateral_Success_PartialWithDebt() public {
        simpleLendingPool.setPrice(1e18);
        _seedLiquidity(1000 ether);
        vm.startPrank(user);
        collateralToken.approve(address(simpleLendingPool), 10);
        simpleLendingPool.depositCollateral(10);
        simpleLendingPool.borrow(4);
        token.approve(address(simpleLendingPool), 4);
        simpleLendingPool.repay(2);
        vm.expectEmit(true, false, false, true);
        emit SimpleLendingPool.CollateralWithdrawed(user, 2);
        simpleLendingPool.withdrawCollateral(2);
        assertEq(simpleLendingPool.collateralBalances(user), 8);
        assertEq(simpleLendingPool.borrowBalances(user), 2);
        vm.stopPrank();
    }
    function test_WithdrawCollateral_RevertExceedsDeposited() public {
        simpleLendingPool.setPrice(1e18);
        _seedLiquidity(1000 ether);
        vm.startPrank(user);
        collateralToken.approve(address(simpleLendingPool), 10);
        simpleLendingPool.depositCollateral(10);
        simpleLendingPool.borrow(4);
        token.approve(address(simpleLendingPool), 4);
        simpleLendingPool.repay(4);
        vm.expectRevert();
        simpleLendingPool.withdrawCollateral(12);
        vm.stopPrank();
    }
    function test_WithdrawCollateral_RevertBreaksLTV() public {
        simpleLendingPool.setPrice(1e18);
        _seedLiquidity(1000 ether);
        vm.startPrank(user);
        collateralToken.approve(address(simpleLendingPool), 10);
        simpleLendingPool.depositCollateral(10);
        simpleLendingPool.borrow(6);
        token.approve(address(simpleLendingPool), 4);
        simpleLendingPool.repay(2);
        vm.expectRevert();
        simpleLendingPool.withdrawCollateral(8);
        vm.stopPrank();
    }
    function test_WithdrawCollateral_RevertOnZeroAmount() public {
        simpleLendingPool.setPrice(1e18);
        _seedLiquidity(1000 ether);
        vm.startPrank(user);
        collateralToken.approve(address(simpleLendingPool), 10);
        simpleLendingPool.depositCollateral(10);
        simpleLendingPool.borrow(6);
        token.approve(address(simpleLendingPool), 6);
        simpleLendingPool.repay(6);
        vm.expectRevert();
        simpleLendingPool.withdrawCollateral(0);
        vm.stopPrank();
    }

    // =============================================================
    //                       LIQUIDITY
    // =============================================================

    function test_Liquidate_Success() public {
        _seedLiquidity(1000 ether);
        simpleLendingPool.setPrice(1e18);
        vm.startPrank(user);
        collateralToken.approve(address(simpleLendingPool), 10);
        simpleLendingPool.depositCollateral(10);
        simpleLendingPool.borrow(7);
        vm.stopPrank();
        simpleLendingPool.setPrice(0.7e18);
        uint256 currentDebt = simpleLendingPool.debtOf(user);
        vm.startPrank(user3);
        token.approve(address(simpleLendingPool), currentDebt);
        uint256 liquidatorCollateralBefore = collateralToken.balanceOf(user3);
        uint256 seizeValue = (currentDebt *
            (1e18 + simpleLendingPool.LIQUIDATION_BONUS())) / 1e18;
        uint256 expectedSeize = (seizeValue * 1e18) /
            simpleLendingPool.collateralPrice();
        vm.expectEmit(true, true, false, true);
        emit SimpleLendingPool.Liquidated(
            user,
            user3,
            currentDebt,
            expectedSeize
        );
        simpleLendingPool.liquidate(user, currentDebt);
        vm.stopPrank();
        assertEq(simpleLendingPool.debtOf(user), 0);
        assertEq(
            collateralToken.balanceOf(user3),
            liquidatorCollateralBefore + expectedSeize
        );
    }
    function test_Liquidate_RevertOnZeroAmount() public {
        _seedLiquidity(1000 ether);
        simpleLendingPool.setPrice(1e18);
        vm.startPrank(user);
        collateralToken.approve(address(simpleLendingPool), 10);
        simpleLendingPool.depositCollateral(10);
        simpleLendingPool.borrow(7);
        vm.stopPrank();
        simpleLendingPool.setPrice(0.7e18);
        uint256 currentDebt = simpleLendingPool.debtOf(user);
        vm.startPrank(user3);
        token.approve(address(simpleLendingPool), currentDebt);
        vm.expectRevert();
        simpleLendingPool.liquidate(user, 0);
        vm.stopPrank();
    }
    function test_Liquidate_RevertPositionHealthy() public {
        _seedLiquidity(1000 ether);
        simpleLendingPool.setPrice(1e18);
        vm.startPrank(user);
        collateralToken.approve(address(simpleLendingPool), 10);
        simpleLendingPool.depositCollateral(10);
        simpleLendingPool.borrow(7);
        vm.stopPrank();
        vm.startPrank(user3);
        token.approve(address(simpleLendingPool), 7);
        vm.expectRevert();
        simpleLendingPool.liquidate(user, 7);
        vm.stopPrank();
    }
    function test_Liquidate_RevertNoBalance() public {
        _seedLiquidity(1000 ether);
        simpleLendingPool.setPrice(1e18);
        vm.startPrank(user);
        collateralToken.approve(address(simpleLendingPool), 10);
        simpleLendingPool.depositCollateral(10);
        simpleLendingPool.borrow(7);
        token.approve(address(simpleLendingPool), 7);
        simpleLendingPool.repay(7);
        vm.stopPrank();
        vm.startPrank(user3);
        token.approve(address(simpleLendingPool), 7);
        vm.expectRevert();
        simpleLendingPool.liquidate(user, 7);
        vm.stopPrank();
    }
    function test_Liquidate_RevertDebtMismatch() public {
        _seedLiquidity(1000 ether);
        simpleLendingPool.setPrice(1e18);
        vm.startPrank(user);
        collateralToken.approve(address(simpleLendingPool), 10);
        simpleLendingPool.depositCollateral(10);
        simpleLendingPool.borrow(7);
        vm.stopPrank();
        simpleLendingPool.setPrice(0.7e18);
        vm.startPrank(user3);
        token.approve(address(simpleLendingPool), 10);
        vm.expectRevert();
        simpleLendingPool.liquidate(user, 10);
        vm.stopPrank();
    }

    // =============================================================
    //                          FUZZ
    // =============================================================

    function testFuzz_DepositWithdraw(uint256 amount) public {
        amount = bound(amount, 1, 1000 ether);
        vm.startPrank(user);
        token.approve(address(simpleLendingPool), amount);
        simpleLendingPool.deposit(amount);
        assertEq(simpleLendingPool.depositions(user), amount);
        assertEq(token.balanceOf(address(simpleLendingPool)), amount);
        simpleLendingPool.withdraw(amount);
        vm.stopPrank();
        assertEq(simpleLendingPool.depositions(user), 0);
        assertEq(token.balanceOf(address(simpleLendingPool)), 0);
    }
    function testFuzz_Revert_NoBorrowersInsolvent(uint256 amount) public {
        amount = bound(amount, 1 ether, 1000 ether);
        vm.startPrank(user);
        token.approve(address(simpleLendingPool), amount);
        simpleLendingPool.deposit(amount);
        vm.warp(block.timestamp + 365 days);
        uint256 fullBalance = simpleLendingPool.balanceOf(user);
        vm.expectRevert();
        simpleLendingPool.withdraw(fullBalance);
        vm.stopPrank();
    }
    function testFuzz_Borrow_NeverExceedsLTV(
        uint256 collateralAmt,
        uint256 price,
        uint256 borrowAmt
    ) public {
        collateralAmt = bound(collateralAmt, 1, 1000 ether);
        price = bound(price, 1e15, 1000e18);
        borrowAmt = bound(borrowAmt, 1, 1000 ether);
        simpleLendingPool.setPrice(price);

        _seedLiquidity(1000 ether);

        vm.startPrank(user);
        collateralToken.approve(address(simpleLendingPool), collateralAmt);
        simpleLendingPool.depositCollateral(collateralAmt);
        uint256 maxBorrow = (((collateralAmt * price) / 1e18) *
            simpleLendingPool.LTV()) / 1e18;
        if (borrowAmt > maxBorrow) {
            vm.expectRevert();
            simpleLendingPool.borrow(borrowAmt);
        } else {
            simpleLendingPool.borrow(borrowAmt);
            assertLe(simpleLendingPool.borrowBalances(user), maxBorrow);
        }

        vm.stopPrank();
    }
    function testFuzz_WithdrawCollateral_NeverBreaksLTV(
        uint256 collateralAmt,
        uint256 price,
        uint256 borrowAmt,
        uint256 repayAmt,
        uint256 withdrawCollateralAmt
    ) public {
        collateralAmt = bound(collateralAmt, 1, 1000 ether);
        price = bound(price, 1e15, 1000e18);
        borrowAmt = bound(borrowAmt, 1, 1000 ether);
        repayAmt = bound(repayAmt, 1, 1000 ether);
        withdrawCollateralAmt = bound(withdrawCollateralAmt, 1, 1000 ether);
        simpleLendingPool.setPrice(price);

        _seedLiquidity(1000 ether);

        vm.startPrank(user);
        collateralToken.approve(address(simpleLendingPool), collateralAmt);
        simpleLendingPool.depositCollateral(collateralAmt);
        uint256 maxBorrow = (((collateralAmt * price) / 1e18) *
            simpleLendingPool.LTV()) / 1e18;

        if (borrowAmt > maxBorrow) {
            vm.expectRevert();
            simpleLendingPool.borrow(borrowAmt);
        } else {
            simpleLendingPool.borrow(borrowAmt);
            assertLe(simpleLendingPool.borrowBalances(user), maxBorrow);
        }
        token.approve(address(simpleLendingPool), repayAmt);
        uint256 actualDebt = simpleLendingPool.borrowBalances(user);
        if (repayAmt > actualDebt) {
            vm.expectRevert();
            simpleLendingPool.repay(repayAmt);
        } else {
            simpleLendingPool.repay(repayAmt);
        }
        uint256 currentDebt = simpleLendingPool.borrowBalances(user);
        uint256 collateralBefore = simpleLendingPool.collateralBalances(user);
        if (withdrawCollateralAmt > collateralBefore) {
            vm.expectRevert();
            simpleLendingPool.withdrawCollateral(withdrawCollateralAmt);
        } else {
            uint256 remaining = collateralBefore - withdrawCollateralAmt;
            uint256 remainingValue = (remaining * price) / 1e18;
            uint256 maxDebtSupported = (remainingValue *
                simpleLendingPool.LTV()) / 1e18;
            if (currentDebt > maxDebtSupported) {
                vm.expectRevert();
                simpleLendingPool.withdrawCollateral(withdrawCollateralAmt);
            } else {
                simpleLendingPool.withdrawCollateral(withdrawCollateralAmt);
                uint256 finalDebt = simpleLendingPool.borrowBalances(user);
                uint256 finalCollateralValue = (simpleLendingPool
                    .collateralBalances(user) * price) / 1e18;
                assertLe(
                    finalDebt,
                    (finalCollateralValue * simpleLendingPool.LTV()) / 1e18
                );
            }
        }
    }
}
