// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/**
 * @author KorexOnChain
 * @title IDex
 * @notice Standardized interface that all DEX adapters must implement
 * @dev BridgeSwap interacts with any DEX through this interface, keeping swap logic modular
 */
interface IDex {
    /**
     * @notice Executes a token swap
     * @param tokenIn The input token address
     * @param tokenOut The output token address
     * @param amountIn The amount of tokenIn to swap
     * @param minAmountOut Minimum amount of tokenOut expected (slippage protection)
     * @param recipient Address that receives the tokenOut
     * @return amountOut Actual amount of tokenOut received
     */
    function swap(
        address tokenIn,
        address tokenOut,
        uint256 amountIn,
        uint256 minAmountOut,
        address recipient,
        uint24 poolFee
    ) external returns (uint256 amountOut);
}
