// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ReentrancyGuard} from "openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol";
import {FabricCore}  from "./FabricCore.sol";
import {PulseState}  from "./PulseState.sol";
import {GasAuditor}  from "./GasAuditor.sol";
import {AegisNet}    from "./AegisNet.sol";

contract FabricExecutor is ReentrancyGuard {
    FabricCore  public immutable core;
    PulseState  public immutable pulse;
    GasAuditor  public immutable auditor;
    AegisNet    public immutable aegis;

    event BatchPush(
        uint256 indexed channelId,
        uint256          opCount,
        bytes32          payloadRoot,
        uint256          timestamp
    );

    error LengthMismatch();
    error EmptyBatch();
    error ZeroChannel();
    error GasAuditFailed();
    error NotAuthorized();

    constructor(address core_, address pulse_, address auditor_, address aegis_) {
        core    = FabricCore(core_);
        pulse   = PulseState(pulse_);
        auditor = GasAuditor(auditor_);
        aegis   = AegisNet(aegis_);
    }

    /// @notice Process a batch of deposits atomically on a single channel.
    ///         Guard order: input validation → AegisNet auth → gas audit → storage.
    function executeBatch(
        uint256            channelId,
        address[] calldata accounts,
        uint128[] calldata amounts,
        bytes32[] calldata payloadHashes
    ) external nonReentrant {
        uint256 n = accounts.length;
        if (n == 0)                                            revert EmptyBatch();
        if (n != amounts.length || n != payloadHashes.length) revert LengthMismatch();
        if (channelId == 0)                                    revert ZeroChannel();

        // Authorization: single SLOAD — cheapest guard after pure input checks.
        if (!aegis.isAuthorized(msg.sender, channelId))        revert NotAuthorized();

        // Gas audit: must pass before any storage is touched.
        if (!auditor.auditBatch(channelId, n))                 revert GasAuditFailed();

        uint128 batchVolume;
        bytes32 root = bytes32(0);

        for (uint256 i; i < n; ) {
            core.deposit(channelId, accounts[i], amounts[i]);
            unchecked {
                batchVolume += amounts[i];
                root = keccak256(abi.encodePacked(root, payloadHashes[i]));
                ++i;
            }
        }

        pulse.record(channelId, batchVolume);

        emit BatchPush(channelId, n, root, block.timestamp);
    }
}
