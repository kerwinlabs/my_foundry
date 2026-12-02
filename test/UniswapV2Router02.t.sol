// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";

import {UniswapV2Factory} from "../src/uniswapv2/UniswapV2Factory.sol";
import {UniswapV2Pair} from "../src/uniswapv2/UniswapV2Pair.sol";
import {UniswapV2Router02} from "../src/uniswapv2/UniswapV2Router02.sol";
import {UniswapV2Library} from "../src/uniswapv2/libraries/UniswapV2Library.sol";
import {IUniswapV2Pair} from "../src/uniswapv2/interfaces/IUniswapV2Pair.sol";
import {ERC20} from "../src/uniswapv2/test/ERC20.sol";
import {WETH9} from "../src/uniswapv2/test/WETH9.sol";

/// @notice UniswapV2Factory / UniswapV2Router02 集成测试
///         - pairFor 使用 factory.pairCodeHash() 计算 CREATE2 地址，必须等于 factory.getPair 与实际部署地址
///         - 添加/移除流动性、Token 兑换、ETH 相关路径、协议手续费
contract UniswapV2Router02Test is Test {
    event PairCreated(address indexed token0, address indexed token1, address pair, uint);

    WETH9 internal weth;
    UniswapV2Factory internal factory;
    UniswapV2Router02 internal router;
    ERC20 internal tokenA;
    ERC20 internal tokenB;

    uint256 internal constant TOTAL_SUPPLY = 1_000_000 ether;

    function setUp() public {
        weth = new WETH9();
        factory = new UniswapV2Factory(address(this));
        router = new UniswapV2Router02(address(factory), address(weth));
        tokenA = new ERC20(TOTAL_SUPPLY);
        tokenB = new ERC20(TOTAL_SUPPLY);

        tokenA.approve(address(router), type(uint256).max);
        tokenB.approve(address(router), type(uint256).max);
    }

    receive() external payable {}

    // ------------------------------------------------------------------
    // 配置
    // ------------------------------------------------------------------

    function testRouterWiring() public view {
        assertEq(router.factory(), address(factory));
        assertEq(router.WETH(), address(weth));
        assertEq(factory.feeToSetter(), address(this));
        assertEq(factory.allPairsLength(), 0);
    }

    // ------------------------------------------------------------------
    // pairFor / CREATE2 / init code hash
    // ------------------------------------------------------------------

    function testPairForMatchesFactoryAndCreate2() public {
        // factory 暴露的 hash 就是当前编译出的 Pair creationCode 的 keccak256
        assertEq(factory.pairCodeHash(), keccak256(type(UniswapV2Pair).creationCode));

        address pair = factory.createPair(address(tokenA), address(tokenB));

        // 1. Library.pairFor 与 factory.getPair 一致（顺序无关）
        assertEq(UniswapV2Library.pairFor(address(factory), address(tokenA), address(tokenB)), pair);
        assertEq(UniswapV2Library.pairFor(address(factory), address(tokenB), address(tokenA)), pair);
        assertEq(factory.getPair(address(tokenA), address(tokenB)), pair);
        assertEq(factory.getPair(address(tokenB), address(tokenA)), pair);

        // 2. 手动按 CREATE2 公式算，也要得到同一个地址
        (address token0, address token1) = UniswapV2Library.sortTokens(address(tokenA), address(tokenB));
        address expected = address(
            uint160(
                uint256(
                    keccak256(
                        abi.encodePacked(
                            hex"ff",
                            address(factory),
                            keccak256(abi.encodePacked(token0, token1)),
                            factory.pairCodeHash()
                        )
                    )
                )
            )
        );
        assertEq(expected, pair);

        // 3. 部署出来的 pair 初始化正确
        IUniswapV2Pair p = IUniswapV2Pair(pair);
        assertEq(p.factory(), address(factory));
        assertEq(p.token0(), token0);
        assertEq(p.token1(), token1);
        assertEq(p.totalSupply(), 0);
    }

    function testLibraryGetReservesUsesPairFor() public {
        router.addLiquidity(address(tokenA), address(tokenB), 100 ether, 100 ether, 0, 0, address(this), block.timestamp);

        (uint256 reserveA, uint256 reserveB) =
            UniswapV2Library.getReserves(address(factory), address(tokenA), address(tokenB));
        assertEq(reserveA, 100 ether);
        assertEq(reserveB, 100 ether);
    }

    // ------------------------------------------------------------------
    // Factory
    // ------------------------------------------------------------------

    function testFactoryCreatePairGuardsAndEvent() public {
        (address token0, address token1) = UniswapV2Library.sortTokens(address(tokenA), address(tokenB));
        address predicted = UniswapV2Library.pairFor(address(factory), address(tokenA), address(tokenB));

        vm.expectEmit(true, true, true, true);
        emit PairCreated(token0, token1, predicted, 1);
        factory.createPair(address(tokenA), address(tokenB));

        assertEq(factory.allPairsLength(), 1);
        assertEq(factory.allPairs(0), predicted);

        vm.expectRevert("UniswapV2: IDENTICAL_ADDRESSES");
        factory.createPair(address(tokenA), address(tokenA));

        vm.expectRevert("UniswapV2: ZERO_ADDRESS");
        factory.createPair(address(0), address(tokenA));

        vm.expectRevert("UniswapV2: PAIR_EXISTS");
        factory.createPair(address(tokenB), address(tokenA));
    }

    function testFactorySetters() public {
        factory.setFeeTo(address(0xFEE));
        assertEq(factory.feeTo(), address(0xFEE));

        factory.setFeeToSetter(address(0xCAFE));
        assertEq(factory.feeToSetter(), address(0xCAFE));

        vm.prank(address(0xFEE));
        vm.expectRevert("UniswapV2: FORBIDDEN");
        factory.setFeeTo(address(0xDEAD));

        vm.prank(address(0xFEE));
        vm.expectRevert("UniswapV2: FORBIDDEN");
        factory.setFeeToSetter(address(0xFEE));
    }

    // ------------------------------------------------------------------
    // Router: token/token
    // ------------------------------------------------------------------

    function testAddLiquiditySwapAndRemove() public {
        uint256 amountA = 100 ether;
        uint256 amountB = 200 ether;

        (uint256 usedA, uint256 usedB, uint256 liquidity) = router.addLiquidity(
            address(tokenA), address(tokenB), amountA, amountB, 0, 0, address(this), block.timestamp
        );
        assertEq(usedA, amountA);
        assertEq(usedB, amountB);
        assertGt(liquidity, 0);

        address pair = factory.getPair(address(tokenA), address(tokenB));
        assertEq(tokenA.balanceOf(pair), amountA);
        assertEq(tokenB.balanceOf(pair), amountB);
        assertEq(IUniswapV2Pair(pair).balanceOf(address(0)), 1000, "minimum liquidity locked");
        assertEq(IUniswapV2Pair(pair).balanceOf(address(this)), liquidity);

        // swap A -> B，输出量与 library 预估一致
        uint256 amountIn = 10 ether;
        uint256 expectedOut = UniswapV2Library.getAmountOut(amountIn, amountA, amountB);
        uint256 balBBefore = tokenB.balanceOf(address(this));

        address[] memory path = new address[](2);
        path[0] = address(tokenA);
        path[1] = address(tokenB);

        uint256[] memory amounts =
            router.swapExactTokensForTokens(amountIn, expectedOut, path, address(this), block.timestamp);
        assertEq(amounts[0], amountIn);
        assertEq(amounts[1], expectedOut);
        assertEq(tokenB.balanceOf(address(this)) - balBBefore, expectedOut);

        assertEq(tokenA.balanceOf(pair), amountA + amountIn);
        assertEq(tokenB.balanceOf(pair), amountB - expectedOut);

        // 移除全部 LP
        IUniswapV2Pair(pair).approve(address(router), liquidity);
        (uint256 outA, uint256 outB) = router.removeLiquidity(
            address(tokenA), address(tokenB), liquidity, 0, 0, address(this), block.timestamp
        );
        assertGt(outA, 0);
        assertGt(outB, 0);
        assertEq(IUniswapV2Pair(pair).balanceOf(address(this)), 0);
    }

    // ------------------------------------------------------------------
    // Router: ETH 路径
    // ------------------------------------------------------------------

    function testETHLiquidityAndSwaps() public {
        vm.deal(address(this), 100 ether);

        uint256 tokenAmount = 100 ether;
        uint256 ethAmount = 10 ether;

        (uint256 usedToken, uint256 usedETH, uint256 liquidity) = router.addLiquidityETH{value: ethAmount}(
            address(tokenA), tokenAmount, 0, 0, address(this), block.timestamp
        );
        assertEq(usedToken, tokenAmount);
        assertEq(usedETH, ethAmount);
        assertGt(liquidity, 0);

        address pair = factory.getPair(address(tokenA), address(weth));
        assertEq(tokenA.balanceOf(pair), tokenAmount);
        assertEq(weth.balanceOf(pair), ethAmount);

        // ETH -> token
        address[] memory path = new address[](2);
        path[0] = address(weth);
        path[1] = address(tokenA);

        uint256 ethIn = 1 ether;
        uint256 expectedTokens = UniswapV2Library.getAmountOut(ethIn, ethAmount, tokenAmount);
        uint256 tokenBalBefore = tokenA.balanceOf(address(this));
        uint256[] memory amounts =
            router.swapExactETHForTokens{value: ethIn}(expectedTokens, path, address(this), block.timestamp);
        assertEq(amounts[1], expectedTokens);
        assertEq(tokenA.balanceOf(address(this)) - tokenBalBefore, expectedTokens);

        // token -> ETH（用交换后的实际储备计算预期）
        (uint112 r0, uint112 r1,) = IUniswapV2Pair(pair).getReserves();
        (address token0,) = UniswapV2Library.sortTokens(address(tokenA), address(weth));
        uint256 reserveToken = token0 == address(tokenA) ? uint256(r0) : uint256(r1);
        uint256 reserveWETH = token0 == address(weth) ? uint256(r0) : uint256(r1);

        uint256 tokenIn = 5 ether;
        uint256 expectedETH = UniswapV2Library.getAmountOut(tokenIn, reserveToken, reserveWETH);
        uint256 ethBalBefore = address(this).balance;

        address[] memory pathBack = new address[](2);
        pathBack[0] = address(tokenA);
        pathBack[1] = address(weth);
        router.swapExactTokensForETH(tokenIn, expectedETH, pathBack, address(this), block.timestamp);
        assertEq(address(this).balance - ethBalBefore, expectedETH);

        // 移除 ETH 流动性
        uint256 lp = IUniswapV2Pair(pair).balanceOf(address(this));
        IUniswapV2Pair(pair).approve(address(router), lp);
        uint256 tokensBefore = tokenA.balanceOf(address(this));
        ethBalBefore = address(this).balance;

        (uint256 gotToken, uint256 gotETH) =
            router.removeLiquidityETH(address(tokenA), lp, 0, 0, address(this), block.timestamp);
        assertEq(gotToken, tokenA.balanceOf(address(this)) - tokensBefore);
        assertEq(gotETH, address(this).balance - ethBalBefore);
        assertGt(gotToken, 0);
        assertGt(gotETH, 0);
    }

    // ------------------------------------------------------------------
    // 协议手续费
    // ------------------------------------------------------------------

    function testProtocolFeeMintedToFeeTo() public {
        address feeTo = address(0xFEE);
        factory.setFeeTo(feeTo);

        router.addLiquidity(address(tokenA), address(tokenB), 100 ether, 200 ether, 0, 0, address(this), block.timestamp);

        // 产生手续费
        address[] memory path = new address[](2);
        path[0] = address(tokenA);
        path[1] = address(tokenB);
        router.swapExactTokensForTokens(10 ether, 0, path, address(this), block.timestamp);

        // 再次添加流动性会触发 _mintFee
        router.addLiquidity(address(tokenA), address(tokenB), 1 ether, 10 ether, 0, 0, address(this), block.timestamp);

        address pair = factory.getPair(address(tokenA), address(tokenB));
        assertGt(IUniswapV2Pair(pair).balanceOf(feeTo), 0, "fee liquidity minted");
    }
}
