// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract FabricCore {
    // Packed: 1 storage slot (128+64+64 = 256 bits)
    struct Partition {
        uint128 balance;
        uint64  nonce;
        uint64  lastUpdated;
    }

    // channel => account => Partition  (disjoint per channel, no thread collision)
    mapping(uint256 => mapping(address => Partition)) private _partitions;

    event PartitionUpdated(uint256 indexed channelId, address indexed account);

    error ZeroChannel();
    error ZeroAccount();

    function getPartition(uint256 channelId, address account)
        external
        view
        returns (uint128 balance, uint64 nonce, uint64 lastUpdated)
    {
        Partition storage p = _partitions[channelId][account];
        return (p.balance, p.nonce, p.lastUpdated);
    }

    function deposit(uint256 channelId, address account, uint128 amount) external {
        if (channelId == 0) revert ZeroChannel();
        if (account == address(0)) revert ZeroAccount();

        Partition storage p = _partitions[channelId][account];
        unchecked {
            p.balance      += amount;
            p.nonce        += 1;
            p.lastUpdated   = uint64(block.timestamp);
        }

        emit PartitionUpdated(channelId, account);
    }

    function withdraw(uint256 channelId, address account, uint128 amount) external {
        if (channelId == 0) revert ZeroChannel();
        if (account == address(0)) revert ZeroAccount();

        Partition storage p = _partitions[channelId][account];
        require(p.balance >= amount, "insufficient");
        unchecked {
            p.balance     -= amount;
            p.nonce       += 1;
            p.lastUpdated  = uint64(block.timestamp);
        }

        emit PartitionUpdated(channelId, account);
    }
}
