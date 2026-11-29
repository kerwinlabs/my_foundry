// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";

import {MyERC20} from "../src/MyERC20.sol";
import {TokenVesting} from "../src/TokenVesting.sol";

/// @notice TokenVesting 测试（基于 OpenZeppelin VestingWalletCliff）：
///         - 部署后 12 个月悬崖期、之后 24 个月线性释放；
///         - release() 只转出当前已解锁的部分，且只转给受益人；
///         - 转入 100 万 MyERC20 后按余额计算可释放量。
contract TokenVestingTest is Test {
    MyERC20 public token;
    TokenVesting public vesting;

    address public beneficiary;
    address public outsider;

    uint256 internal constant TOTAL = 1_000_000 * 10 ** 18;
    uint256 internal constant MONTH = 30 days;
    uint256 internal constant CLIFF = 12 * MONTH;
    uint256 internal constant LINEAR = 24 * MONTH;

    function setUp() public {
        beneficiary = makeAddr("beneficiary");
        outsider = makeAddr("outsider");

        // MyERC20 部署时铸造 100 万给测试合约
        token = new MyERC20("MyToken", "MTK");
        vesting = new TokenVesting(address(token), beneficiary);
    }

    /// @dev 部署后转入 100 万 MyERC20。
    function _fund() internal {
        token.transfer(address(vesting), vesting.totalAmount());
    }

    // ---------------------------------------------------------------
    // 部署参数 / 时间轴
    // ---------------------------------------------------------------

    function test_ConstructorSetsParamsAndTimeline() public {
        assertEq(address(vesting.token()), address(token));
        assertEq(vesting.owner(), beneficiary, "beneficiary is owner");
        assertEq(vesting.totalAmount(), TOTAL);

        // VestingWallet 时间轴：start = 部署时间，duration = 12 + 24 个月
        assertEq(vesting.start(), block.timestamp, "start at deployment");
        assertEq(vesting.duration(), CLIFF + LINEAR);
        assertEq(vesting.end(), block.timestamp + CLIFF + LINEAR);

        // VestingWalletCliff：悬崖在部署后 12 个月
        assertEq(vesting.cliff(), block.timestamp + CLIFF, "cliff = 12 months");
    }

    function test_ConstructorRevertsOnZeroToken() public {
        vm.expectRevert(TokenVesting.ZeroAddress.selector);
        new TokenVesting(address(0), beneficiary);
    }

    function test_ConstructorRevertsOnZeroBeneficiary() public {
        // Ownable(beneficiary) 会拒绝零地址
        vm.expectRevert();
        new TokenVesting(address(token), address(0));
    }

    // ---------------------------------------------------------------
    // 转入 100 万 MyERC20
    // ---------------------------------------------------------------

    function test_FundingMovesOneMillionTokens() public {
        _fund();

        assertEq(token.balanceOf(address(vesting)), TOTAL);
        assertEq(token.balanceOf(address(this)), 0);
    }

    // ---------------------------------------------------------------
    // 悬崖期
    // ---------------------------------------------------------------

    function test_NothingVestedDuringCliff() public {
        _fund();

        // 悬崖期最后 1 秒
        vm.warp(vesting.start() + CLIFF - 1);
        assertEq(vesting.vestedAmount(address(token), uint64(block.timestamp)), 0);
        assertEq(vesting.releasable(address(token)), 0);

        // 悬崖结束的那一刻，线性释放刚起步，解锁数量仍为 0
        vm.warp(vesting.cliff());
        assertEq(vesting.vestedAmount(address(token), uint64(block.timestamp)), 0);
        assertEq(vesting.releasable(address(token)), 0);
    }

    // ---------------------------------------------------------------
    // 每月解锁 1/24
    // ---------------------------------------------------------------

    function test_MonthlyLinearUnlock() public {
        _fund();

        uint256 cliffTime = vesting.cliff();
        for (uint256 m = 1; m <= 24; m++) {
            vm.warp(cliffTime + m * MONTH);
            assertEq(
                vesting.vestedAmount(address(token), uint64(block.timestamp)),
                (TOTAL * m) / 24,
                "each month unlocks 1/24 of total"
            );
        }

        // 第 24 个月结束等于释放期结束，全部解锁
        assertEq(vesting.end(), cliffTime + LINEAR);
        assertEq(vesting.vestedAmount(address(token), uint64(block.timestamp)), TOTAL);
    }

    function test_ReleaseOneTwentyFourthAtMonth13() public {
        _fund();

        // 第 13 个月：可释放 1/24
        vm.warp(vesting.cliff() + MONTH);
        uint256 expected = TOTAL / 24;
        assertEq(vesting.releasable(address(token)), expected);

        vesting.release();

        assertEq(token.balanceOf(beneficiary), expected);
        assertEq(vesting.released(address(token)), expected);
        assertEq(vesting.releasable(address(token)), 0);
    }

    function test_CumulativeRelease() public {
        _fund();

        // 第一次：进入释放期 1 个月
        vm.warp(vesting.cliff() + MONTH);
        vesting.release();
        assertEq(token.balanceOf(beneficiary), TOTAL / 24);

        // 第二次：释放期结束，把剩余的全部释放
        vm.warp(vesting.end());
        vesting.release();

        assertEq(token.balanceOf(beneficiary), TOTAL);
        assertEq(vesting.released(address(token)), TOTAL);
        assertEq(token.balanceOf(address(vesting)), 0);
    }

    function test_ReleaseAfterEnd() public {
        _fund();

        vm.warp(vesting.end() + 365 days);
        assertEq(vesting.releasable(address(token)), TOTAL);

        vesting.release();
        assertEq(token.balanceOf(beneficiary), TOTAL);

        // 已全部释放，再调用只会释放 0，不会多转
        vesting.release();
        assertEq(token.balanceOf(beneficiary), TOTAL);
        assertEq(vesting.released(address(token)), TOTAL);
    }

    function test_AnyoneCanTriggerRelease() public {
        _fund();
        vm.warp(vesting.end());

        vm.prank(outsider);
        vesting.release();

        // 钱只会转给受益人，不会转给调用者
        assertEq(token.balanceOf(beneficiary), TOTAL);
        assertEq(token.balanceOf(outsider), 0);
    }
}
