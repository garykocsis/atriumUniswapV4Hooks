// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {Test} from "forge-std/Test.sol";
import {Deployers} from "@uniswap/v4-core/test/utils/Deployers.sol";
import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";
import {Currency, CurrencyLibrary} from "v4-core/types/Currency.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {TickMath} from "v4-core/libraries/TickMath.sol";
import {SimpleSwapRouter} from "../src/SimpleSwapRouter.sol";
import {SwapParams, ModifyLiquidityParams} from "v4-core/types/PoolOperation.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";

contract SimpleSwapRouterTest is Test, Deployers {
    using CurrencyLibrary for Currency;

    SimpleSwapRouter router;
    Currency token0;
    Currency token1;

    function setUp() public {
        deployFreshManagerAndRouters();

        router = new SimpleSwapRouter(manager);

        // Deploy test tokens
        (token0, token1) = deployMintAndApprove2Currencies();

        // Approve router to spend tokens
        MockERC20(Currency.unwrap(token0)).approve(address(router), type(uint256).max);
        MockERC20(Currency.unwrap(token1)).approve(address(router), type(uint256).max);

        // Initialize pool
        (key,) = initPool(
            token0,
            token1,
            IHooks(address(0)), // No hook
            3000, // 0.3% fee
            SQRT_PRICE_1_1
        );

        // Add liquidity
        modifyLiquidityRouter.modifyLiquidity(
            key,
            ModifyLiquidityParams({tickLower: -60, tickUpper: 60, liquidityDelta: 10 ether, salt: bytes32(0)}),
            ZERO_BYTES
        );
    }

    function test_swap() public {
        uint256 amountIn = 0.001 ether;
        uint256 balance0Before = token0.balanceOfSelf();
        uint256 balance1Before = token1.balanceOfSelf();

        // Swap token0 for token1
        router.swap(
            key,
            SwapParams({
                zeroForOne: true,
                amountSpecified: -int256(amountIn),
                sqrtPriceLimitX96: TickMath.MIN_SQRT_PRICE + 1
            }),
            ZERO_BYTES
        );

        uint256 balance0After = token0.balanceOfSelf();
        uint256 balance1After = token1.balanceOfSelf();

        // Verify token0 decreased
        assertEq(balance0Before - balance0After, amountIn);

        // Verify token1 increased
        assertGt(balance1After, balance1Before);
    }
}
