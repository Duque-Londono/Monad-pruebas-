// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Ownable} from "openzeppelin-contracts/contracts/access/Ownable.sol";

// Lightweight channel-permission registry.
// Hot path: single SLOAD via isAuthorized() — no branching, no storage writes.
contract AegisNet is Ownable {
    // user => channelId => authorized
    mapping(address => mapping(uint256 => bool)) private _perms;

    event Authorized(address indexed user,  uint256 indexed channelId);
    event Revoked   (address indexed user,  uint256 indexed channelId);

    error ZeroAddress();
    error ZeroChannel();

    constructor(address owner_) Ownable(owner_) {}

    function authorize(address user, uint256 channelId) external onlyOwner {
        if (user      == address(0)) revert ZeroAddress();
        if (channelId == 0)          revert ZeroChannel();
        _perms[user][channelId] = true;
        emit Authorized(user, channelId);
    }

    function revoke(address user, uint256 channelId) external onlyOwner {
        if (user      == address(0)) revert ZeroAddress();
        if (channelId == 0)          revert ZeroChannel();
        _perms[user][channelId] = false;
        emit Revoked(user, channelId);
    }

    // Called by FabricExecutor on every executeBatch — must be a pure SLOAD.
    function isAuthorized(address user, uint256 channelId) external view returns (bool) {
        return _perms[user][channelId];
    }
}
