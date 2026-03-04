// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {EIP712} from "@openzeppelin/contracts/utils/cryptography/EIP712.sol";
import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";

/**
 * @author KorexOnChain
 * @title IntentVerifier
 * @notice Handles EIP-712 typed structured data hashing and signing for cross-chain intents
 * @dev Inherits OZ EIP712 — _hashTypedDataV4() handles domain separator internally
 */
abstract contract IntentVerifier is EIP712 {

    // --- Intent TypeHash ---
    bytes32 private constant INTENT_TYPE_HASH =
        keccak256(
            "Intent("
            "address user,"
            "address tokenIn,"
            "address tokenOut,"
            "uint256 amountIn,"
            "uint256 minAmountOut,"
            "uint256 srcChainId,"
            "uint256 dstChainId,"
            "uint256 deadline,"
            "uint256 nonce,"
            "address dstReceiver,"
            "uint24 poolFee"
            ")"
        );

    // --- Intent Struct ---
    struct Intent {
        address user;           // signer / originator
        address tokenIn;        // token user is sending
        address tokenOut;       // token user wants on destination
        uint256 amountIn;       // amount of tokenIn
        uint256 minAmountOut;   // minimum amount out (slippage protection)
        uint256 srcChainId;     // source chain ID (LZ: Sepolia = 40161)
        uint256 dstChainId;     // destination chain ID (LZ: Op Sepolia = 40232)
        uint256 deadline;       // intent expiry timestamp
        uint256 nonce;          // replay protection nonce
        address dstReceiver;    // recipient of tokenOut on destination chain
        uint24 poolFee;         // Uniswap pool fee tier for destination swap
    }

    constructor() EIP712("BridgeSwap", "1") {}

    // --- Internal Functions ---

    /**
     * @notice Hashes an Intent struct
     */
    function hashIntent(Intent memory intent) public pure returns (bytes32) {
        return keccak256(
            abi.encode(
                INTENT_TYPE_HASH,
                intent.user,
                intent.tokenIn,
                intent.tokenOut,
                intent.amountIn,
                intent.minAmountOut,
                intent.srcChainId,
                intent.dstChainId,
                intent.deadline,
                intent.nonce,
                intent.dstReceiver,
                intent.poolFee
            )
        );
    }

    /**
     * @notice Recovers the signer address from an intent and its EIP712 signature
     * @param intent The intent struct
     * @param sig The packed signature bytes
     * @return signer The recovered signer address
     */
    function recoverSigner(Intent memory intent, bytes memory sig) internal view returns (address signer) {
        bytes32 digest = _hashTypedDataV4(hashIntent(intent));
        signer = ECDSA.recover(digest, sig);
    }
}
