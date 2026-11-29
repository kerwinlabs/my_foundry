// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {console} from "forge-std/Script.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import "./BaseScript.s.sol";
import {TokenVesting} from "../src/TokenVesting.sol";

/// @notice 部署 TokenVesting（OpenZeppelin VestingWalletCliff）并转入 100 万 MyERC20：
///         1. 部署 Vesting（构造函数中开始计算 12 个月悬崖期）；
///         2. 把 100 万 MyERC20 直接转给 Vesting，OZ 按其余额计算可释放量。
///
/// 环境变量：
///   PRIVATE_KEY    部署者私钥（必须持有 100 万 MyERC20）
///   TOKEN_ADDRESS  MyERC20 地址，未设置时读取 deployments/MyERC20_<chainId>.json
///   BENEFICIARY    受益人地址，默认是部署者
///
/// 用法：
///   PRIVATE_KEY=$PRIVATE_KEY \
///     forge script script/TokenVesting.s.sol:TokenVestingScript \
///     --rpc-url $RPC_URL --broadcast
contract TokenVestingScript is BaseScript {
    TokenVesting public vesting;
    IERC20 public token;

    function run() public broadcaster {
        address tokenAddress = _loadTokenAddress();
        address beneficiary = vm.envOr("BENEFICIARY", deployer);

        // 1. 部署 Vesting，部署时开始计算悬崖期
        vesting = new TokenVesting(tokenAddress, beneficiary);
        token = IERC20(tokenAddress);

        console.log("TokenVesting   : %s", address(vesting));
        console.log("token          : %s", tokenAddress);
        console.log("beneficiary    : %s", beneficiary);
        console.log("totalAmount    : %s", vesting.totalAmount());
        console.log("startTime      : %s", vesting.start());
        console.log("cliffTime      : %s", vesting.cliff());
        console.log("endTime        : %s", vesting.end());

        // 2. 转入 100 万 MyERC20
        token.transfer(address(vesting), vesting.totalAmount());

        console.log(
            "vesting balance: %s",
            token.balanceOf(address(vesting))
        );

        saveContract("TokenVesting", address(vesting));
    }

    /// @dev 先读环境变量，再回退到 deployments/MyERC20_<chainId>.json。
    function _loadTokenAddress() private view returns (address) {
        address addr = vm.envOr("TOKEN_ADDRESS", address(0));
        if (addr != address(0)) return addr;

        string memory path = string.concat(
            "deployments/MyERC20_",
            vm.toString(block.chainid),
            ".json"
        );
        addr = vm.parseJsonAddress(vm.readFile(path), ".address");
        require(addr != address(0), "MyERC20 address is zero");
        return addr;
    }
}
