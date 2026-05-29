// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script}   from "forge-std/Script.sol";
import {console2} from "forge-std/console2.sol";

import {FabricCore}     from "../src/core/FabricCore.sol";
import {PulseState}     from "../src/core/PulseState.sol";
import {GasAuditor}     from "../src/core/GasAuditor.sol";
import {AegisNet}       from "../src/core/AegisNet.sol";
import {FabricExecutor} from "../src/core/FabricExecutor.sol";

// Default gas budget allowed per operation (adjustable post-deploy via setMaxGasPerOp).
uint256 constant INITIAL_MAX_GAS_PER_OP = 50_000;

contract Deploy is Script {
    function run() external {
        // ── 1. Pre-compute FabricExecutor address ────────────────────────────
        //
        // Deploy order within broadcast (each increments sender nonce by 1):
        //   nonce + 0 → FabricCore
        //   nonce + 1 → PulseState
        //   nonce + 2 → GasAuditor
        //   nonce + 3 → AegisNet
        //   nonce + 4 → FabricExecutor  ← address we need in PulseState
        //
        // getNonce is read BEFORE broadcast so it reflects the next available nonce.
        uint64  nonce           = vm.getNonce(msg.sender);
        address expectedExecutor = vm.computeCreateAddress(msg.sender, nonce + 4);

        console2.log("=== FabricVM Deployment ===");
        console2.log("Deployer          :", msg.sender);
        console2.log("Deployer nonce    :", nonce);
        console2.log("Expected executor :", expectedExecutor);
        console2.log("---------------------------");

        // ── 2. Sequential deployment ─────────────────────────────────────────
        vm.startBroadcast(msg.sender);

        FabricCore core = new FabricCore();

        // PulseState stores executor as immutable — must receive the pre-computed
        // address now, before the executor contract exists on-chain.
        PulseState pulse = new PulseState(expectedExecutor);

        GasAuditor auditor = new GasAuditor(msg.sender, INITIAL_MAX_GAS_PER_OP);

        AegisNet aegis = new AegisNet(msg.sender);

        FabricExecutor executor = new FabricExecutor(
            address(core),
            address(pulse),
            address(auditor),
            address(aegis)
        );

        vm.stopBroadcast();

        // ── 3. Invariant check ───────────────────────────────────────────────
        // Ensures the nonce offset assumption held and the immutable is correct.
        require(
            address(executor) == expectedExecutor,
            "Deploy: executor address mismatch - nonce offset wrong"
        );
        require(
            pulse.executor() == address(executor),
            "Deploy: PulseState.executor does not match deployed FabricExecutor"
        );

        // ── 4. Summary ───────────────────────────────────────────────────────
        console2.log("=== Deployed Addresses ===");
        console2.log("FabricCore        :", address(core));
        console2.log("PulseState        :", address(pulse));
        console2.log("GasAuditor        :", address(auditor));
        console2.log("AegisNet          :", address(aegis));
        console2.log("FabricExecutor    :", address(executor));
        console2.log("---------------------------");
        console2.log("PulseState.executor (immutable):", pulse.executor());
        console2.log(
            "Executor == PulseState.executor:",
            address(executor) == pulse.executor()
        );
    }
}
