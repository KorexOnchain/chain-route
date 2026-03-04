// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {MockERC20} from "./MockERC20.sol";

contract MockDex {
    uint256 public amountOutOverride;
    bool public shouldRevert;

    function setAmountOut(uint256 amount) external { amountOutOverride = amount; }
    function setShouldRevert(bool _revert) external { shouldRevert = _revert; }

    function swap(
        address tokenIn,
        address tokenOut,
        uint256 amountIn,
        uint256 minAmountOut,
        address recipient,
        uint24
    ) external returns (uint256 amountOut) {
        require(!shouldRevert, "MockDex: revert");
        MockERC20(tokenIn).transferFrom(msg.sender, address(this), amountIn);
        amountOut = amountOutOverride == 0 ? amountIn : amountOutOverride;
        require(amountOut >= minAmountOut, "MockDex: insufficient output");
        MockERC20(tokenOut).transfer(recipient, amountOut);
    }
}
