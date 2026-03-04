// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console} from "forge-std/Script.sol";
import {UniswapAdapter} from "../src/adapters/UniswapAdapter.sol";
import {ReceiverSwap} from "../src/ReceiverSwap.sol";

/**
 * @author KorexOnChain
 * @title DeployDestination
 * @notice Deploys ReceiverSwap and UniswapAdapter to Optimism Sepolia (destination chain)
 * @dev Deploy this FIRST before DeploySource.s.sol since BridgeSwap needs ReceiverSwap address
 *      forge script scripts/DeployDestination.s.sol --rpc-url $OPTIMISM_SEPOLIA_RPC --broadcast --verify
 */
contract DeployDestination is Script {

    // --- Optimism Sepolia (Stargate V2) ---
    address constant STARGATE_USDC_POOL = 0x314B753272a3C79646b92A87dbFDEE643237033a;

    // --- Optimism Sepolia (LayerZero V2 Endpoint) ---
    address constant LZ_ENDPOINT = 0x6EDCE65403992e310A62460808c4b910D972f10f;

    // --- Optimism Sepolia (Uniswap V3) ---
    address constant UNISWAP_ROUTER = 0x94cC0AaC535CCDB3C01d6787D6413C739ae12bc4;

    // --- USDC on Optimism Sepolia (bridge token) ---
    address constant BRIDGE_TOKEN = 0x5fd84259d66Cd46123540766Be93DFE6D43130D7;

    function run() external {
        vm.startBroadcast();

        // Deploy ReceiverSwap — no UniswapAdapter yet
        ReceiverSwap receiverSwap = new ReceiverSwap(
            LZ_ENDPOINT,
            STARGATE_USDC_POOL,
            BRIDGE_TOKEN
        );

        // Deploy UniswapAdapter with ReceiverSwap as authorizedCaller
        UniswapAdapter uniswapAdapter = new UniswapAdapter(
            UNISWAP_ROUTER,
            address(receiverSwap)
        );

        // Set UniswapAdapter on ReceiverSwap — locked forever after this
        receiverSwap.setUniswapAdapter(address(uniswapAdapter));

        vm.stopBroadcast();

        console.log("ReceiverSwap deployed at:  ", address(receiverSwap));
        console.log("UniswapAdapter deployed at:", address(uniswapAdapter));
        console.log("UniswapAdapter set on ReceiverSwap: locked forever");
        console.log("");
        console.log("NEXT STEPS:");
        console.log("1. Copy ReceiverSwap address above");
        console.log("2. Set RECEIVER_SWAP_ADDRESS=", address(receiverSwap));
        console.log("3. Run DeploySource.s.sol on Sepolia");
    }
}
