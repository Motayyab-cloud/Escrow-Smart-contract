// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {EscrowV1} from "./EscrowV1.sol";

contract EscrowV2 is EscrowV1 {
    // Appended after V1 storage to preserve all existing escrow data.
    mapping(uint256 => string) private _metadata;

    error NotEscrowParticipant();
    error MetadataTooLong();

    event MetadataUpdated(uint256 indexed escrowId, address indexed updatedBy, string metadata);

    function version() external pure returns (string memory) {
        return "V2";
    }

    /// @notice Let either party attach a short, off-chain reference or delivery note.
    function updateMetadata(uint256 escrowId, string calldata metadata) external {
        Escrow storage escrow = _getEscrow(escrowId);
        if (msg.sender != escrow.buyer && msg.sender != escrow.seller) {
            revert NotEscrowParticipant();
        }
        if (bytes(metadata).length > 256) revert MetadataTooLong();
        if (
            escrow.status == EscrowStatus.Released || escrow.status == EscrowStatus.Refunded
        ) {
            revert InvalidStatus(escrowId, escrow.status);
        }

        _metadata[escrowId] = metadata;
        emit MetadataUpdated(escrowId, msg.sender, metadata);
    }

    function metadataOf(uint256 escrowId) external view returns (string memory) {
        _getEscrow(escrowId);
        return _metadata[escrowId];
    }
}
