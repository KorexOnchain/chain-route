// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IntentVerifier} from "./utils/IntentVerifier.sol";
import {StargateAdapter} from "./adapters/StargateAdapter.sol";
import {IDex} from "./interfaces/IDex.sol";

/**
 * @author KorexOnChain
 * @title BridgeSwap
 * @notice Main solver contract — verifies user intents, swaps on source, bridges to destination
 * @dev Inherits IntentVerifier (EIP712), StargateAdapter, and Ownable
 */
contract BridgeSwap is IntentVerifier, StargateAdapter, Ownable {

    // --- Errors ---
    error BridgeSwap__ZeroAddress();
    error BridgeSwap__NotSolver();
    error BridgeSwap__ExpiredIntent();
    error BridgeSwap__InvalidSignature();
    error BridgeSwap__NonceUsed();
    error BridgeSwap__InvalidFeeBps();
    error BridgeSwap__AlreadySet();

    // --- State ---

    /// @notice Solver address — only this address can execute intents
    address public solver;

    /// @notice Fee in basis points e.g 30 = 0.3%
    uint256 public feeBps;

    /// @notice UniswapAdapter address for source chain swaps
    IDex public uniswapAdapter;

    bool private uniswapAdapterSet;

    /// @notice ReceiverSwap address on destination chain
    address public immutable receiverSwap;

    /// @notice Destination chain endpoint ID (Arbitrum Sepolia = 40231)
    uint32 public immutable dstEid;

    /// @notice Tracks used nonces per user to prevent replay attacks
    mapping(address => mapping(uint256 => bool)) public usedNonces;

    // --- Events ---
    event IntentExecuted(
        address indexed user,
        address indexed tokenIn,
        address indexed tokenOut,
        uint256 amountIn,
        uint256 amountOut,
        uint256 nonce
    );
    event SolverUpdated(address indexed oldSolver, address indexed newSolver);
    event FeeBpsUpdated(uint256 oldFeeBps, uint256 newFeeBps);
    event UniswapAdapterSet(address indexed uniswapAdapter);

    // --- Modifiers ---
    modifier onlySolver() {
        if (msg.sender != solver) {
            revert BridgeSwap__NotSolver();
        }
        _;
    }

    constructor(
        address _stargate,
        address _receiverSwap,
        address _solver,
        uint32 _dstEid,
        uint256 _feeBps
    ) StargateAdapter(_stargate) Ownable(msg.sender) {
        if (_receiverSwap == address(0)) {
            revert BridgeSwap__ZeroAddress();
        }
        if (_solver == address(0)) {
            revert BridgeSwap__ZeroAddress();
        }
        if (_feeBps > 300) {
            revert BridgeSwap__InvalidFeeBps();
        }
     
        receiverSwap = _receiverSwap;
        solver = _solver;
        dstEid = _dstEid;
        feeBps = _feeBps;
    }

    
    function setUniswapAdapter(address _uniswapAdapter) external onlyOwner {
        if (uniswapAdapterSet) {
            revert BridgeSwap__AlreadySet();
        }
        if (_uniswapAdapter == address(0)) {
            revert BridgeSwap__ZeroAddress();
        }
        uniswapAdapter = IDex(_uniswapAdapter);
        uniswapAdapterSet = true;
        emit UniswapAdapterSet(_uniswapAdapter);
    }


    // --- Core ---

    /**
     * @notice Executes a user's signed cross-chain swap intent
     * @param intent The intent struct signed by the user (includes poolFee)
     * @param sig The user's EIP712 signature over the intent
     */
    function executeIntent(
        Intent memory intent,
        bytes memory sig
    ) external payable onlySolver {
        // 1. Check deadline
        if (block.timestamp > intent.deadline) {
            revert BridgeSwap__ExpiredIntent();
        }

        // 2. Check nonce hasn't been used
        if (usedNonces[intent.user][intent.nonce]) {
            revert BridgeSwap__NonceUsed();
        }

        // 3. Verify signature — recover signer and match against intent.user
        address signer = recoverSigner(intent, sig);
        if (signer != intent.user) {
            revert BridgeSwap__InvalidSignature();
        }
        // 4. Mark nonce as used
        usedNonces[intent.user][intent.nonce] = true;

        // 5. Pull tokenIn from user into this contract
        SafeERC20.safeTransferFrom(IERC20(intent.tokenIn), intent.user, address(this), intent.amountIn);

        // 6. Deduct solver fee from amountIn
        uint256 fee = (intent.amountIn * feeBps) / 10_000;
        uint256 amountAfterFee = intent.amountIn - fee;

        // 7. Approve uniswapAdapter to pull tokenIn
        SafeERC20.safeIncreaseAllowance(IERC20(intent.tokenIn), address(uniswapAdapter), amountAfterFee);

        // 8. Swap tokenIn → bridgeable token on source chain
        // tokenOut of the source swap is the Stargate bridgeable token (e.g USDC)
        // The final tokenOut (e.g WETH) is handled by ReceiverSwap on destination
        uint256 bridgeAmount = uniswapAdapter.swap(
            intent.tokenIn,
            stargate.token(),       // bridge token (e.g USDC)
            amountAfterFee,
            0,                      // no min here — Stargate minAmountLD handles slippage
            address(this),
            intent.poolFee
        );

        // 9. Build composeMsg — swap instructions for ReceiverSwap on destination
        bytes memory composeMsg = abi.encode(
            intent.tokenOut,
            intent.minAmountOut,
            intent.dstReceiver,
            intent.poolFee
        );

        // 10. Bridge to destination chain via Stargate taxi mode
        bridge(dstEid, bridgeAmount, receiverSwap, composeMsg, intent.user);

        emit IntentExecuted(
            intent.user,
            intent.tokenIn,
            intent.tokenOut,
            intent.amountIn,
            bridgeAmount,
            intent.nonce
        );
    }

    // --- Owner Functions ---

    /**
     * @notice Update the solver address
     * @param _solver New solver address
     */
    function setSolver(address _solver) external onlyOwner {
        if (_solver == address(0)) {
            revert BridgeSwap__ZeroAddress();
        }
        emit SolverUpdated(solver, _solver);
        solver = _solver;
    }

    /**
     * @notice Update the fee in basis points
     * @param _feeBps New fee in basis points (max 1000 = 10%)
     */
    function setFeeBps(uint256 _feeBps) external onlyOwner {
        if (_feeBps > 300) {
            revert BridgeSwap__InvalidFeeBps();
        }
        emit FeeBpsUpdated(feeBps, _feeBps);
        feeBps = _feeBps;
    }

    /**
     * @notice Withdraw accumulated solver fees
     * @param token Token address to withdraw
     * @param to Recipient address
     */
    function withdrawFees(address token, address to) external onlyOwner {
        if (to == address(0)) {
            revert BridgeSwap__ZeroAddress();
        }
        uint256 balance = IERC20(token).balanceOf(address(this));
        SafeERC20.safeTransfer(IERC20(token), to, balance);
    }
}
