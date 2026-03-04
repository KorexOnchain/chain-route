// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20; // Match version with your imports

import {SendParam, MessagingFee, OFTReceipt, MessagingReceipt} from "@layerzerolabs/lz-evm-oapp-v2/contracts/oft/interfaces/IOFT.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract MockStargate {
    address public token;
    bool public approvalRequired;
    uint256 public nativeFeeQuote = 0.01 ether;
    uint256 public amountReceived;

    constructor(address _token, bool _approvalRequired) {
        token = _token;
        approvalRequired = _approvalRequired;
    }

    function setNativeFeeQuote(uint256 _fee) external { nativeFeeQuote = _fee; }
    function setAmountReceived(uint256 _amount) external { amountReceived = _amount; }

    function quoteOFT(SendParam calldata sendParam)
        external
        view
        returns (uint256, uint256, OFTReceipt memory receipt)
    {
        receipt = OFTReceipt({
            amountSentLD: sendParam.amountLD,
            amountReceivedLD: amountReceived == 0 ? sendParam.amountLD : amountReceived
        });
        return (0, 0, receipt);
    }

    function quoteSend(SendParam calldata, bool)
        external
        view
        returns (MessagingFee memory fee)
    {
        fee = MessagingFee({ nativeFee: nativeFeeQuote, lzTokenFee: 0 });
    }

    function send(SendParam calldata sendParam, MessagingFee calldata fee, address)
        external
        payable
        returns (MessagingReceipt memory msgReceipt, OFTReceipt memory oftReceipt)
    {
        if (approvalRequired) {
            IERC20(token).transferFrom(msg.sender, address(this), sendParam.amountLD);
        }
        msgReceipt = MessagingReceipt({
            guid: bytes32(0),
            nonce: 0,
            fee: MessagingFee({ nativeFee: fee.nativeFee, lzTokenFee: 0 })
        });
        oftReceipt = OFTReceipt({
            amountSentLD: sendParam.amountLD,
            amountReceivedLD: sendParam.minAmountLD
        });
    }
}