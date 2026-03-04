// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console} from "forge-std/Script.sol";
import {UniswapAdapter} from "../src/adapters/UniswapAdapter.sol";
import {BridgeSwap} from "../src/BridgeSwap.sol";

/**
 * @author KorexOnChain
 * @title DeploySource
 * @notice Deploys UniswapAdapter and BridgeSwap to Sepolia (source chain)
 * @dev Run AFTER DeployDestination.s.sol — needs ReceiverSwap address
 *      forge script scripts/DeploySource.s.sol --rpc-url $SEPOLIA_RPC --broadcast --verify
 */
contract DeploySource is Script {
    // --- Sepolia (Stargate V2) ---
    address constant STARGATE_USDC_POOL =
        0x4985b8fcEA3659FD801a5b857dA1D00e985863F0;

    // --- Sepolia (Uniswap V3) ---
    address constant UNISWAP_ROUTER = 0x3bFA4769FB09eefC5a80d6E87c3B9C650f7Ae48E;

    // --- LayerZero ---
    uint32 constant DST_EID = 40232; //Optimism Sepolia endpoint ID

    // --- Solver config ---
    uint256 constant FEE_BPS = 30; // 0.3%

    function run() external {
        address solver = vm.envAddress("SOLVER_ADDRESS");
        address receiverSwap = vm.envAddress("RECEIVER_SWAP_ADDRESS"); // from DeployDestination

        vm.startBroadcast();

        // Deploy BridgeSwap — no UniswapAdapter yet
        BridgeSwap bridgeSwap = new BridgeSwap(
            STARGATE_USDC_POOL,
            receiverSwap,
            solver,
            DST_EID,
            FEE_BPS
        );

        // Deploy UniswapAdapter with BridgeSwap as authorizedCaller
        UniswapAdapter uniswapAdapter = new UniswapAdapter(
            UNISWAP_ROUTER,
            address(bridgeSwap)
        );

        // Set UniswapAdapter on BridgeSwap — can only be called once, locked forever
        bridgeSwap.setUniswapAdapter(address(uniswapAdapter));

        vm.stopBroadcast();

        console.log("BridgeSwap deployed at:    ", address(bridgeSwap));
        console.log("UniswapAdapter deployed at:", address(uniswapAdapter));
        console.log("UniswapAdapter set on BridgeSwap: locked forever");
    }
}
