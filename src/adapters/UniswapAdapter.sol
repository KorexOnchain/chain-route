// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ISwapRouter} from "@uniswap/v3-periphery/contracts/interfaces/ISwapRouter.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IDex} from "../interfaces/IDex.sol";

/**
 * @author KorexOnChain
 * @title UniswapAdapter
 * @notice Wraps Uniswap V3 swap logic and exposes it through the IDex interface
 * @dev Used by BridgeSwap (source) and ReceiverSwap (destination) for token swaps
 */
contract UniswapAdapter is IDex {

    // --- Errors ---
    error UniswapAdapter__ZeroAddress();
    error UniswapAdapter__NotAuthorized();
    error UniswapAdapter__InsufficientOutput(uint256 amountOut, uint256 minAmountOut);

    // --- State ---

    /// @notice Uniswap V3 SwapRouter cached at deploy time
    ISwapRouter public immutable swapRouter;

    /// @notice Addresses allowed to call swap() — set once at deploy, never changeable
    address public immutable authorizedCaller;
    // --- Events ---
    event Swapped(
        address indexed tokenIn,
        address indexed tokenOut,
        uint256 amountIn,
        uint256 amountOut,
        address indexed recipient
    );

   // --- Modifiers ---
    modifier onlyAuthorized() {
        if (msg.sender != authorizedCaller) revert UniswapAdapter__NotAuthorized();
        _;
    }

    constructor(address _swapRouter, address _authorizedCaller) {
        if (_swapRouter == address(0)) revert UniswapAdapter__ZeroAddress();
        if (_authorizedCaller == address(0)) revert UniswapAdapter__ZeroAddress();

        swapRouter = ISwapRouter(_swapRouter);
        authorizedCaller = _authorizedCaller;
    }

    // --- IDex Implementation ---

    /**
     * @notice Executes an exact input single hop swap via Uniswap V3
     * @param tokenIn The input token address
     * @param tokenOut The output token address
     * @param amountIn The amount of tokenIn to swap
     * @param minAmountOut Minimum amount of tokenOut expected (slippage protection)
     * @param recipient Address that receives tokenOut
     * @param poolFee Uniswap pool fee tier (100, 500, 3000, 10000)
     * @return amountOut Actual amount of tokenOut received
     */
    function swap(
        address tokenIn,
        address tokenOut,
        uint256 amountIn,
        uint256 minAmountOut,
        address recipient,
        uint24 poolFee
    ) external onlyAuthorized returns (uint256 amountOut) {
        // Pull tokenIn from caller into this contract
        SafeERC20.safeTransferFrom(IERC20(tokenIn), msg.sender, address(this), amountIn);

        // Approve Uniswap router to spend tokenIn
        SafeERC20.safeIncreaseAllowance(IERC20(tokenIn), address(swapRouter), amountIn);

        // Build swap params
        ISwapRouter.ExactInputSingleParams memory params = ISwapRouter.ExactInputSingleParams({
            tokenIn: tokenIn,
            tokenOut: tokenOut,
            fee: poolFee,
            recipient: recipient,
            deadline: block.timestamp,
            amountIn: amountIn,
            amountOutMinimum: minAmountOut,
            sqrtPriceLimitX96: 0            // no price limit
        });

        // Execute swap
        amountOut = swapRouter.exactInputSingle(params);

        if (amountOut < minAmountOut) {
            revert UniswapAdapter__InsufficientOutput(amountOut, minAmountOut);
        }

        emit Swapped(tokenIn, tokenOut, amountIn, amountOut, recipient);
    }
}
