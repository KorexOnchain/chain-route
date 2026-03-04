// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IStargate} from "@stargatefinance/stg-evm-v2/src/interfaces/IStargate.sol";
import {SendParam, MessagingFee, OFTReceipt} from "@layerzerolabs/lz-evm-oapp-v2/contracts/oft/interfaces/IOFT.sol";
import {OptionsBuilder} from "@layerzerolabs/lz-evm-oapp-v2/contracts/oapp/libs/OptionsBuilder.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/**
 * @author KorexOnChain
 * @title StargateAdapter
 * @notice Handles cross-chain token bridging via Stargate V2 in taxi mode with compose support
 * @dev Uses compose to pass swap instructions to ReceiverSwap on the destination chain
 */
contract StargateAdapter {
    using OptionsBuilder for bytes;

    // --- Errors ---
    error StargateAdapter__InsufficientMsgValue(uint256 required, uint256 provided);
    error StargateAdapter__ZeroAddress();

    // --- State ---

    /// @notice Stargate pool contract cached at deploy time
    IStargate public immutable stargate;

    // --- Events ---
    event BridgeInitiated(
        address indexed user,
        address indexed token,
        uint256 amount,
        uint32 dstEid,
        address dstReceiver
    );

    constructor(address _stargate) {
        if (_stargate == address(0)) {
            revert StargateAdapter__ZeroAddress();
        }
        stargate = IStargate(_stargate);
    }

    // --- Internal Functions ---

    /**
     * @notice Quotes the LayerZero messaging fee for a cross-chain send with compose
     * @param dstEid Destination endpoint ID (e.g OptimismY Sepolia = 40232)
     * @param amount Amount of tokens to bridge
     * @param receiver Address of ReceiverSwap on destination chain
     * @param composeMsg ABI encoded swap instructions for the destination (tokenOut, minAmountOut, dstReceiver)
     * @return fee The messaging fee struct (nativeFee is what user must send as msg.value)
     * @return sendParam The fully prepared SendParam struct
     */
    function quoteBridge(
        uint32 dstEid,
        uint256 amount,
        address receiver,
        bytes memory composeMsg
    ) public view returns (MessagingFee memory fee, SendParam memory sendParam) {
        bytes memory extraOptions = composeMsg.length > 0
            ? OptionsBuilder.newOptions().addExecutorLzComposeOption(0, 200_000, 0)
            : bytes("");

        sendParam = SendParam({
            dstEid: dstEid,
            to: _addressToBytes32(receiver),
            amountLD: amount,
            minAmountLD: amount,
            extraOptions: extraOptions,
            composeMsg: composeMsg,
            oftCmd: ""                      // empty = taxi mode
        });

        // Get real amount after Stargate fees and update minAmountLD
        (, , OFTReceipt memory receipt) = stargate.quoteOFT(sendParam);
        sendParam.minAmountLD = receipt.amountReceivedLD;

        // Get LZ native fee — user pays this as msg.value
        fee = stargate.quoteSend(sendParam, false);
    }

    /**
     * @notice Bridges tokens to the destination chain via Stargate V2 taxi mode
     * @param dstEid Destination endpoint ID
     * @param amount Amount of tokens to bridge
     * @param receiver Address of ReceiverSwap on destination chain
     * @param composeMsg ABI encoded swap instructions (tokenOut, minAmountOut, dstReceiver)
     * @param refundAddress Address to refund excess native fee to (usually the user)
     */
    function bridge(
        uint32 dstEid,
        uint256 amount,
        address receiver,
        bytes memory composeMsg,
        address refundAddress
    ) internal {
        (MessagingFee memory fee, SendParam memory sendParam) = quoteBridge(
            dstEid,
            amount,
            receiver,
            composeMsg
        );

        if (msg.value < fee.nativeFee) {
            revert StargateAdapter__InsufficientMsgValue(fee.nativeFee, msg.value);
        }

        // Approve Stargate to pull tokens if required
        address token = stargate.token();
        if (token != address(0) && stargate.approvalRequired()) {
            SafeERC20.safeIncreaseAllowance(IERC20(token), address(stargate), amount);
        }

        // Send tokens cross-chain
        stargate.send{ value: fee.nativeFee }(sendParam, fee, refundAddress);

        emit BridgeInitiated(refundAddress, token, amount, dstEid, receiver);
    }

    // --- Helpers ---

    /**
     * @notice Converts an address to bytes32 (required by Stargate/LZ)
     */
    function _addressToBytes32(address addr) internal pure returns (bytes32) {
        return bytes32(uint256(uint160(addr)));
    }
}
