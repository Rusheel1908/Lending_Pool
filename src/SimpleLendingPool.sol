// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

contract SimpleLendingPool {
    using SafeERC20 for IERC20;
    IERC20 public immutable token;
    IERC20 public immutable collateralToken;
    uint256 public collateralPrice;
    uint256 public constant LTV = 70e16;
    uint256 public constant WAD = 1e18;
    uint256 public constant SECONDS_PER_YEAR = 365 days;
    uint256 public supplyIndex = WAD;
    uint256 public borrowIndex = WAD;
    uint256 public lastUpdatedTime;
    uint256 public constant SUPPLY_RATE = 5e16;
    uint256 public constant BORROW_RATE = 8e16;
    uint256 public totalSupplyShares;
    uint256 public totalBorrowShares;
    uint256 public constant LIQUIDATION_THRESHOLD = 80e16;
    uint256 public constant LIQUIDATION_BONUS = 5e16;

    constructor(address _token, address _collateralToken) {
        token = IERC20(_token);
        collateralToken = IERC20(_collateralToken);
        lastUpdatedTime = block.timestamp;
    }

    mapping(address => uint256) public depositions;
    mapping(address => uint256) public collateralBalances;
    mapping(address => uint256) public borrowBalances;

    error ZeroAmount();
    error InsuficientFunds();
    error TransactionFailed();
    error InsuficientCollateral();
    error ExceedsLTV();
    error NoBalance();
    error HighRepay();
    error NoCollateral();
    error BorrowPending();
    error PositionHealthy();
    error DebtMismatch();

    event Deposited(address indexed depositor, uint256 amount);
    event CollateralDeposited(address indexed depositor, uint256 amount);
    event Withdrawed(address indexed withdrawer, uint256 amount);
    event Borrowed(address indexed borrower, uint256 amount);
    event Repayed(address indexed repayer, uint256 amount);
    event CollateralWithdrawed(address indexed withdrawer, uint256 amount);
    event Liquidated(
        address indexed borrower, address indexed liquidator, uint256 repayAmount, uint256 collateralSeized
    );

    function accrueInterest() internal {
        uint256 elapsed = block.timestamp - lastUpdatedTime;
        if (elapsed == 0) {
            return;
        }
        uint256 totalBorrowed = (totalBorrowShares * borrowIndex) / WAD;
        uint256 totalSupplied = (totalSupplyShares * supplyIndex) / WAD;
        uint256 borrowInterestFactor = (BORROW_RATE * elapsed) / SECONDS_PER_YEAR;
        borrowIndex += (borrowIndex * borrowInterestFactor) / WAD;
        if (totalSupplied > 0) {
            uint256 utilization = (totalBorrowed * WAD) / totalSupplied;
            uint256 supplyInterestFactor = (borrowInterestFactor * utilization) / WAD;
            supplyIndex += (supplyIndex * supplyInterestFactor) / WAD;
        }
        lastUpdatedTime = block.timestamp;
    }

    function deposit(uint256 amount) external {
        if (amount == 0) {
            revert ZeroAmount();
        }
        accrueInterest();
        uint256 shares = (amount * WAD) / supplyIndex;
        depositions[msg.sender] += shares;
        totalSupplyShares += shares;
        token.safeTransferFrom(msg.sender, address(this), amount);
        emit Deposited(msg.sender, amount);
    }

    function withdraw(uint256 amount) external {
        if (amount == 0) {
            revert ZeroAmount();
        }
        accrueInterest();
        uint256 shares = (amount * WAD) / supplyIndex;
        if (shares > depositions[msg.sender]) {
            revert InsuficientFunds();
        }
        depositions[msg.sender] -= shares;
        totalSupplyShares -= shares;
        token.safeTransfer(msg.sender, amount);
        emit Withdrawed(msg.sender, amount);
    }

    function balanceOf(address user) external view returns (uint256) {
        uint256 currentIndex = supplyIndex;
        uint256 elapsed = block.timestamp - lastUpdatedTime;
        if (elapsed > 0) {
            uint256 interestFactor = (SUPPLY_RATE * elapsed) / SECONDS_PER_YEAR;
            currentIndex += (currentIndex * interestFactor) / WAD;
        }
        return (depositions[user] * currentIndex) / WAD;
    }

    function setPrice(uint256 price) external {
        collateralPrice = price;
    }

    function depositCollateral(uint256 amount) external {
        if (amount == 0) {
            revert ZeroAmount();
        }
        collateralBalances[msg.sender] += amount;
        collateralToken.safeTransferFrom(msg.sender, address(this), amount);

        emit CollateralDeposited(msg.sender, amount);
    }

    function borrow(uint256 amount) external {
        if (amount == 0) {
            revert ZeroAmount();
        }
        if (collateralBalances[msg.sender] == 0) {
            revert InsuficientCollateral();
        }
        uint256 collateralValue = (collateralBalances[msg.sender] * collateralPrice) / WAD;
        uint256 maxBorrow = (collateralValue * LTV) / WAD;
        uint256 currentDebt = (borrowBalances[msg.sender] * borrowIndex) / WAD;
        if (currentDebt + amount > maxBorrow) {
            revert ExceedsLTV();
        }
        uint256 shares = (amount * WAD) / borrowIndex;
        borrowBalances[msg.sender] += shares;
        totalBorrowShares += shares;
        token.safeTransfer(msg.sender, amount);
        emit Borrowed(msg.sender, amount);
    }

    function repay(uint256 amount) external {
        if (amount == 0) {
            revert ZeroAmount();
        }
        if (borrowBalances[msg.sender] == 0) {
            revert NoBalance();
        }
        if (amount > borrowBalances[msg.sender]) {
            revert HighRepay();
        }
        uint256 shares = (amount * WAD) / borrowIndex;
        borrowBalances[msg.sender] -= shares;
        totalBorrowShares -= shares;
        token.safeTransferFrom(msg.sender, address(this), amount);
        emit Repayed(msg.sender, amount);
    }

    function withdrawCollateral(uint256 amount) external {
        if (amount == 0) {
            revert ZeroAmount();
        }
        if (amount > collateralBalances[msg.sender]) {
            revert InsuficientCollateral();
        }
        uint256 remainingCollateral = collateralBalances[msg.sender] - amount;
        if (borrowBalances[msg.sender] > 0) {
            uint256 collateralValue = (remainingCollateral * collateralPrice) / WAD;
            uint256 maxBorrow = (collateralValue * LTV) / WAD;
            if (borrowBalances[msg.sender] > maxBorrow) {
                revert BorrowPending();
            }
        }
        collateralBalances[msg.sender] -= amount;
        collateralToken.safeTransfer(msg.sender, amount);
        emit CollateralWithdrawed(msg.sender, amount);
    }

    function debtOf(address user) external view returns (uint256) {
        uint256 currentIndex = borrowIndex;
        uint256 elapsed = block.timestamp - lastUpdatedTime;
        if (elapsed > 0) {
            uint256 borrowInterestFactor = (BORROW_RATE * elapsed) / SECONDS_PER_YEAR;
            currentIndex += (currentIndex * borrowInterestFactor) / WAD;
        }
        return (borrowBalances[user] * currentIndex) / WAD;
    }

    function getCollaterBalance() external view returns (uint256) {
        return collateralBalances[msg.sender];
    }

    function liquidate(address borrower, uint256 repayAmount) external {
        if (repayAmount == 0) {
            revert ZeroAmount();
        }
        accrueInterest();
        uint256 currentDebt = (borrowBalances[borrower] * borrowIndex) / WAD;
        if (currentDebt == 0) {
            revert NoBalance();
        }
        uint256 collateralValue = (collateralBalances[borrower] * collateralPrice) / WAD;
        uint256 healthFactor = (collateralValue * LIQUIDATION_THRESHOLD) / currentDebt;
        if (healthFactor >= WAD) {
            revert PositionHealthy();
        }
        if (repayAmount != currentDebt) {
            revert DebtMismatch();
        }
        uint256 seizeValue = (repayAmount * (WAD + LIQUIDATION_BONUS)) / WAD;
        uint256 collateralToSeize = (seizeValue * WAD) / collateralPrice;
        if (collateralToSeize > collateralBalances[borrower]) {
            collateralToSeize = collateralBalances[borrower];
        }
        uint256 repayShares = (repayAmount * WAD) / borrowIndex;
        borrowBalances[borrower] -= repayShares;
        totalBorrowShares -= repayShares;
        collateralBalances[borrower] -= collateralToSeize;
        token.safeTransferFrom(msg.sender, address(this), repayAmount);
        collateralToken.safeTransfer(msg.sender, collateralToSeize);
        emit Liquidated(borrower, msg.sender, repayAmount, collateralToSeize);
    }
}
