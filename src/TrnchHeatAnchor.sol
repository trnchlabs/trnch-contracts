// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";

/**
 * @title TrnchHeatAnchor
 * @notice Public, append-only anchor of the Trnch Heat ranking (https://trnch.fun/heat). Every 5 minutes the Trnch
 * backend takes the Heat ranking as shown on trnch.fun, builds a Merkle tree of it and records the root here, once per
 * slot. Anyone can then check that a published ranking was not rewritten afterwards. The ranking itself is computed off
 * chain; this contract only records roots. It holds no funds and cannot be upgraded.
 *
 * What a root records: the live Heat ranking as served at slot start + 60 s (the backend snapshot), not a window
 * average. The root itself carries no timestamp: `anchoredAt(slot)` gives the block time the root was written, and a slot
 * older than `MAX_LAG` slots can no longer be anchored, so a root is always written within about an hour of its snapshot.
 *
 * How to use it: read `rootOf(slot)` and compare it with the root rebuilt from the leaves published at
 * https://trnch.fun/heat/proof?slot=<slot> (JSON: https://trnch.fun/api/heat/proof?slot=<slot>). A root of zero means the
 * slot was not anchored. The leaves and the slot salt are published about 15 minutes after the slot ends.
 *
 * About trnch: non-custodial trading terminal on Robinhood Chain, with best-of-8-router quotes, rug and honeypot checks
 * on every new token (the Heat), and Earn on Morpho.
 *   Site:            https://trnch.fun
 *   MCP server:      https://trnch.fun/api/mcp
 *   Agents:          https://trnch.fun/agents
 *   Bot API:         https://trnch.fun/bot
 *   A2A agent card:  https://trnch.fun/.well-known/agent-card.json
 *   Docs:            https://docs.trnch.fun
 *
 * @dev Slot: `slot = unixTime / 300` (5-minute slots, UTC). `slotAt(ts)` and `currentSlot()` compute it.
 *
 * Leaf, one per ranked token, in rank order (1 = hottest), version 1, OpenZeppelin double hash:
 *   leaf = keccak256(bytes.concat(keccak256(abi.encode(LEAF_DOMAIN, uint64 slot, uint32 rank, address token,
 *                                                       uint32 score, bytes32 salt))))
 *   LEAF_DOMAIN = keccak256("trnch.heat.leaf.v1")
 * `score` is the Heat score as displayed on trnch.fun (rounded to an integer). `salt` is a secret random 32-byte value
 * drawn once per slot and kept server side; it is published with the leaves, so the root reveals nothing before then.
 * `leafOf(...)` computes a leaf on chain.
 *
 * Tree: each parent is keccak256 of its two children sorted ascending (OpenZeppelin `MerkleProof` commutative hashing);
 * an odd node at the end of a level moves up unchanged. The JSON endpoint also gives a proof per leaf, so a contract can
 * check one leaf with OpenZeppelin `MerkleProof.verify(proof, rootOf(slot), leaf)`.
 *
 * Examples:
 *   Solidity:  bytes32 root = ITrnchHeatAnchor(anchor).rootOf(uint64(block.timestamp / 300) - 1);
 *   viem:      await client.readContract({ address, abi, functionName: "rootOf", args: [slot] })
 *   cast:      cast call <anchor> "rootOf(uint64)(bytes32)" <slot> --rpc-url <Robinhood Chain RPC>
 *
 * Roles: `publisher` (the backend hot key) is the only address that anchors; the owner (the Trnch Safe) can replace it
 * with `setPublisher`. Two-step ownership, renounce disabled. A root, once set, never changes.
 */
contract TrnchHeatAnchor is Ownable2Step {
    /// @notice What this contract is, in one sentence, for apps and agents reading the verified source.
    string public constant ABOUT =
        "trnch Heat anchor: one immutable Merkle root of the trnch Heat ranking per 5-minute slot (unix time / 300) on Robinhood Chain; verify at https://trnch.fun/heat/proof";
    /// @notice Where the leaves and the verification live.
    string public constant INFO_URL = "https://trnch.fun/heat/proof";
    /// @notice Length of a slot in seconds.
    uint256 public constant SLOT_SECONDS = 300;
    /// @notice Oldest slot accepted, in slots behind the current one (12 slots = 1 hour).
    uint64 public constant MAX_LAG = 12;
    /// @notice Domain and version tag of a leaf.
    bytes32 public constant LEAF_DOMAIN = keccak256("trnch.heat.leaf.v1");

    struct SlotAnchor {
        bytes32 root;
        uint40 anchoredAt;
    }

    /// @notice The only address allowed to anchor.
    address public publisher;

    mapping(uint64 slot => SlotAnchor) private _anchors;

    /// @notice A slot root was recorded.
    event Anchored(uint64 indexed slot, bytes32 root);
    /// @notice The publisher changed.
    event PublisherUpdated(address indexed previousPublisher, address indexed newPublisher);

    error NotPublisher();
    error ZeroAddress();
    error ZeroRoot();
    error SlotInFuture(uint64 slot);
    error SlotTooOld(uint64 slot);
    error AlreadyAnchored(uint64 slot);
    error RenounceDisabled();

    constructor(address initialOwner, address initialPublisher) Ownable(initialOwner) {
        if (initialPublisher == address(0)) revert ZeroAddress();
        publisher = initialPublisher;
        emit PublisherUpdated(address(0), initialPublisher);
    }

    /**
     * @notice Records the root of a slot. Once per slot: a second call for the same slot reverts.
     * @dev A slot after the current one is refused, so a stolen publisher key cannot reserve future slots; a slot more
     * than `MAX_LAG` slots behind is refused too, so no root can be written with hindsight.
     */
    function anchor(uint64 slot, bytes32 root) external {
        if (msg.sender != publisher) revert NotPublisher();
        if (root == bytes32(0)) revert ZeroRoot();
        uint64 current = uint64(block.timestamp / SLOT_SECONDS);
        if (slot > current) revert SlotInFuture(slot);
        if (uint256(slot) + MAX_LAG < current) revert SlotTooOld(slot);
        SlotAnchor storage a = _anchors[slot];
        if (a.root != bytes32(0)) revert AlreadyAnchored(slot);
        a.root = root;
        a.anchoredAt = uint40(block.timestamp);
        emit Anchored(slot, root);
    }

    /// @notice The root of a slot, or zero if the slot was not anchored.
    function rootOf(uint64 slot) external view returns (bytes32) {
        return _anchors[slot].root;
    }

    /// @notice Unix time of the block that anchored a slot, or zero if the slot was not anchored.
    function anchoredAt(uint64 slot) external view returns (uint40) {
        return _anchors[slot].anchoredAt;
    }

    /// @notice A leaf of the tree (see the leaf format above).
    function leafOf(uint64 slot, uint32 rank, address token, uint32 score, bytes32 salt) external pure returns (bytes32) {
        return keccak256(bytes.concat(keccak256(abi.encode(LEAF_DOMAIN, slot, rank, token, score, salt))));
    }

    /// @notice The slot that contains a unix time.
    function slotAt(uint256 timestamp) external pure returns (uint64) {
        return uint64(timestamp / SLOT_SECONDS);
    }

    /// @notice The slot of the current block.
    function currentSlot() external view returns (uint64) {
        return uint64(block.timestamp / SLOT_SECONDS);
    }

    /// @notice Replaces the publisher (lost or exposed key). The old key can no longer anchor.
    function setPublisher(address newPublisher) external onlyOwner {
        if (newPublisher == address(0)) revert ZeroAddress();
        emit PublisherUpdated(publisher, newPublisher);
        publisher = newPublisher;
    }

    function renounceOwnership() public pure override {
        revert RenounceDisabled();
    }
}
