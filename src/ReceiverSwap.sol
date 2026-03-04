// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ILayerZeroComposer} from "@layerzerolabs/lz-evm-protocol-v2/contracts/interfaces/ILayerZeroComposer.sol";
import {OFTComposeMsgCodec} from "@layerzerolabs/lz-evm-oapp-v2/contracts/oft/libs/OFTComposeMsgCodec.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IDex} from "./interfaces/IDex.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/**
 * @author KorexOnChain
 * @title ReceiverSwap
 * @notice Destination chain contract — receives bridged tokens from Stargate,
 *         decodes compose message, swaps to desired tokenOut, sends to dstReceiver
 * @dev Implements ILayerZeroComposer so LayerZero can call lzCompose() after token delivery
 */
contract ReceiverSwap is ILayerZeroComposer, Ownable {

    // --- Errors ---
    error ReceiverSwap__ZeroAddress();
    error ReceiverSwap__NotEndpoint();
    error ReceiverSwap__NotStargate();
    error ReceiverSwap__CannotWithdrawBridgeToken();
    error ReceiverSwap__AlreadySet();

    // --- State ---

    /// @notice LayerZero endpoint address on destination chain
    address public immutable endpoint;

    /// @notice Stargate pool address on destination chain
    address public immutable stargate;

    /// @notice UniswapAdapter for destination chain swaps
    IDex public uniswapAdapter;

    bool private uniswapAdapterSet;

    /// @notice Bridge token address on destination chain (e.g USDC on Optimism Sepolia)
    address public immutable bridgeToken;

    // --- Events ---
    event SwapCompleted(
        address indexed dstReceiver,
        address indexed tokenOut,
        uint256 amountIn,
        uint256 amountOut
    );
    event UniswapAdapterSet(address indexed uniswapAdapter);
    event StuckTokensWithdrawn(address indexed token, address indexed to, uint256 amount);

    constructor(
        address _endpoint,
        address _stargate,
        address _bridgeToken
    ) Ownable(msg.sender) {
        if (_endpoint == address(0)) {
            revert ReceiverSwap__ZeroAddress();
        }
        if (_stargate == address(0)) {
            revert ReceiverSwap__ZeroAddress();
        }
        if (_bridgeToken == address(0)) {
            revert ReceiverSwap__ZeroAddress();
        }

        endpoint = _endpoint;
        stargate = _stargate;
        bridgeToken = _bridgeToken;
    }

    // --- ILayerZeroComposer Implementation ---

    /**
     * @notice Called by LayerZero endpoint after Stargate delivers bridged tokens
     * @dev Decodes composeMsg, swaps bridgeToken → tokenOut, sends to dstReceiver
     * @param _from The address that sent the compose message (must be Stargate)
     * @param _message The encoded message from LayerZero containing our composeMsg
     */
    function lzCompose(
        address _from,
        bytes32, /* _guid */
        bytes calldata _message,
        address, /* _executor */
        bytes calldata /* _extraData */
    ) external payable override {
        // Only LZ endpoint can call this
        if (msg.sender != endpoint) {
            revert ReceiverSwap__NotEndpoint();
        }
        // Only Stargate can be the composer
        if (_from != stargate) {
            revert ReceiverSwap__NotStargate();
        }

        // Decode the amount of bridgeToken received from Stargate
        uint256 amountBridged = OFTComposeMsgCodec.amountLD(_message);

        // Extract our custom composeMsg from the LZ message
        bytes memory composeMsg = OFTComposeMsgCodec.composeMsg(_message);

        // Decode our swap instructions packed in BridgeSwap.executeIntent()
        (address tokenOut, uint256 minAmountOut, address dstReceiver, uint24 poolFee) = abi.decode(
            composeMsg,
            (address, uint256, address, uint24)
        );

        // Approve uniswapAdapter to pull bridgeToken
        SafeERC20.safeIncreaseAllowance(IERC20(bridgeToken), address(uniswapAdapter), amountBridged);

        // Swap bridgeToken → tokenOut and send directly to dstReceiver
        uint256 amountOut = uniswapAdapter.swap(
            bridgeToken,
            tokenOut,
            amountBridged,
            minAmountOut,
            dstReceiver,
            poolFee
        );

        emit SwapCompleted(dstReceiver, tokenOut, amountBridged, amountOut);
    }

    function setUniswapAdapter(address _uniswapAdapter) external onlyOwner {
        if (uniswapAdapterSet) {
            revert ReceiverSwap__AlreadySet();
        }
        if (_uniswapAdapter == address(0)) {
            revert ReceiverSwap__ZeroAddress();
        }
        uniswapAdapter = IDex(_uniswapAdapter);
        uniswapAdapterSet = true;
        emit UniswapAdapterSet(_uniswapAdapter);
    }

    function withdrawStuckTokens(address token, address to) external onlyOwner {
        if (to == address(0)) {
            revert ReceiverSwap__ZeroAddress();
        }
        if (token == bridgeToken) {
            revert ReceiverSwap__CannotWithdrawBridgeToken();
        }
        uint256 balance = IERC20(token).balanceOf(address(this));
        SafeERC20.safeTransfer(IERC20(token), to, balance);
        emit StuckTokensWithdrawn(token, to, balance);
    }
}
