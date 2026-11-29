// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {VestingWallet} from "@openzeppelin/contracts/finance/VestingWallet.sol";
import {VestingWalletCliff} from "@openzeppelin/contracts/finance/VestingWalletCliff.sol";

/// @title TokenVesting
/// @notice 基于 OpenZeppelin VestingWalletCliff 实现的 ERC20 线性释放（Vesting）合约。
///
///         释放规则（从部署时开始计时）：
///         - 悬崖期（Cliff）：12 个月，此期间解锁数量为 0；
///         - 线性释放期：悬崖结束后的 24 个月；
///         - 也就是从第 13 个月起，每过 1 个月解锁 1/24 的代币；
///         - 36 个月后全部解锁。
///
///         使用流程：
///         1. 部署本合约（锁定代币地址、受益人），部署时开始计算悬崖期；
///         2. 给本合约转入 100 万 MyERC20（ERC20.transfer 即可，OZ 按合约当前余额计算可释放量）。
///
///         任何人都可以调用 release()，把当前已解锁的代币转给受益人。
/// @dev OpenZeppelin 的 VestingWalletCliff 默认曲线是「从 start 开始线性、cliff 之前置零」，
///      这样 36 个月的合约在第 13 个月会一次解锁 13/36。而本需求要求线性期从悬崖结束后
///      才开始，因此重写了 _vestingSchedule：以 cliff() 为线性起点、end() 为终点（共 24 个月）。
contract TokenVesting is VestingWalletCliff {
    /// @notice 每月按 30 天计算。
    uint256 public constant MONTH = 30 days;

    /// @notice 悬崖期时长：12 个月。
    uint256 public constant CLIFF_DURATION = 12 * MONTH;

    /// @notice 线性释放时长：24 个月。
    uint256 public constant VESTING_DURATION = 24 * MONTH;

    /// @notice 锁定代币的数量：100 万个。
    uint256 public constant TOTAL_TOKENS = 1_000_000;

    /// @notice 锁定的 ERC20 代币（MyERC20）。
    IERC20 public immutable token;

    /// @notice 需要锁定的代币数量（按最小单位计，即 100 万 * 10**decimals）。
    uint256 public immutable totalAmount;

    error ZeroAddress();

    /// @param tokenAddress 锁定的 ERC20 地址（MyERC20）。
    /// @param beneficiaryAddress 受益人（同时是本合约的 owner）。
    /// @dev VestingWallet 的 start = 部署时间，duration = 12 + 24 = 36 个月；
    ///      VestingWalletCliff 的 cliff = 部署时间 + 12 个月。
    constructor(
        address tokenAddress,
        address beneficiaryAddress
    )
        VestingWallet(
            beneficiaryAddress,
            uint64(block.timestamp),
            uint64(CLIFF_DURATION + VESTING_DURATION)
        )
        VestingWalletCliff(uint64(CLIFF_DURATION))
    {
        if (tokenAddress == address(0)) revert ZeroAddress();

        token = IERC20(tokenAddress);
        totalAmount = TOTAL_TOKENS * 10 ** IERC20Metadata(tokenAddress).decimals();
    }

    /// @notice 把当前已解锁的 MyERC20 释放给受益人。
    /// @dev 底层调用 VestingWallet.release(address token)，任何人都可以触发，
    ///      代币始终转给 owner()（即受益人）。
    function release() public override {
        release(address(token));
    }

    /// @dev 线性起点改为 cliff()：悬崖期 0，之后按 24 个月线性解锁。
    ///      vestingEnd - cliffTime = VESTING_DURATION，所以每过 1 个月解锁 1/24。
    function _vestingSchedule(
        uint256 totalAllocation,
        uint64 timestamp
    ) internal view override returns (uint256) {
        uint256 cliffTime = cliff();
        if (timestamp < cliffTime) return 0;

        uint256 vestingEnd = end();
        if (timestamp >= vestingEnd) return totalAllocation;

        return (totalAllocation * (timestamp - cliffTime)) / (vestingEnd - cliffTime);
    }
}
