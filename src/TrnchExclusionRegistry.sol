// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";

/**
 * @title TrnchExclusionRegistry
 * @notice Public on-chain record of the Robinhood Chain tokens that Trnch keeps out of its Heat
 * (https://trnch.fun/heat), each with a public risk category. Other apps, bots, AI agents and contracts can query it
 * directly: `categoryOf(token)` returns 0 when the token is not flagged, otherwise its category code. The screening
 * itself runs off chain; this contract only records its public outcome (the category), never how it was reached.
 * It holds no funds and cannot be upgraded. Full guide: https://trnch.fun/registry
 *
 * Category codes (same names as the `category` field of the trnch_check MCP tool and /api/bot/v1/check):
 *   0 NONE                 not flagged (never flagged, or revoked)
 *   1 SCAM_CONTRACT        scam contract
 *   2 LINKED_TO_PAST_RUG   linked to a past rug
 *   3 HEAVY_SELL_TAX       heavy sell tax
 *   4 CANNOT_SELL          cannot sell (honeypot)
 *   5 COORDINATED_LAUNCH   coordinated launch
 *   6 COPYCAT              copycat
 *   7 LIQUIDITY_PULLED     liquidity pulled (rug)
 *   8 DUMPED               coordinated dump
 *   9 OTHER_RISK           other risk
 * `categoryName(code)` returns the name on chain.
 *
 * Revoke reason codes: 1 CLEARED_ON_REVIEW (the flag was lifted), 2 RECORDED_IN_ERROR (correction).
 *
 * History is append-only: a revoke never deletes anything. Each change emits one event per token (`Flagged`,
 * `Revoked`) with a revision number, and `entryOf(token)` keeps the last category, the last flag time, the revoke time
 * and reason, and the number of revisions. A revoked token can be flagged again later.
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
 * Advisory: do not hard-revert on it. The registry is a signal from an off-chain screen run by one publisher key; a
 * contract that makes `categoryOf` a hard `require` inherits any mistake or compromise of that key. Use it to warn, add
 * friction or route to review, never as the only gate on funds.
 *
 * @dev Examples:
 *   Solidity:  if (ITrnchExclusionRegistry(registry).categoryOf(token) != 0) emit Warning(token); // advisory
 *   viem:      await client.readContract({ address, abi, functionName: "categoryOf", args: [token] })
 *   cast:      cast call <registry> "categoryOf(address)(uint8)" <token> --rpc-url <Robinhood Chain RPC>
 *   history:   filter the `Flagged` and `Revoked` events by the indexed `token` topic.
 *
 * Roles: `publisher` (the backend hot key) is the only address that writes; the owner (the Trnch Safe) can replace it
 * with `setPublisher`. Two-step ownership, renounce disabled. `flag` and `revokeBatch` take at most `MAX_BATCH` tokens per
 * call.
 */
contract TrnchExclusionRegistry is Ownable2Step {
    /// @notice What this contract is, in one sentence, for apps and agents reading the verified source.
    string public constant ABOUT =
        "trnch exclusion registry: Robinhood Chain tokens trnch keeps out of its Heat, with a public risk category; categoryOf(token) is 0 if not flagged. https://trnch.fun/registry";
    /// @notice The guide: category table, examples, address.
    string public constant INFO_URL = "https://trnch.fun/registry";
    /// @notice Most tokens a single `flag` call accepts.
    uint256 public constant MAX_BATCH = 100;
    /// @notice Highest category code (codes run from 1 to CATEGORY_COUNT; 0 means not flagged).
    uint8 public constant CATEGORY_COUNT = 9;
    /// @notice Highest revoke reason code.
    uint8 public constant REVOKE_REASON_COUNT = 2;

    /// @notice The state of one token. `category` is 0 when not flagged; the other fields are history.
    struct Entry {
        uint8 category;
        uint8 lastCategory;
        uint8 revokeReason;
        uint40 flaggedAt;
        uint40 revokedAt;
        uint32 revisions;
    }

    /// @notice The only address allowed to flag and revoke.
    address public publisher;

    mapping(address token => Entry) private _entries;

    /// @notice A token was flagged, or its category changed. `previousCategory` is 0 for a new flag.
    event Flagged(address indexed token, uint8 indexed category, uint8 previousCategory, uint32 revision);
    /// @notice A flag was lifted. Nothing is deleted: `entryOf` keeps the history.
    event Revoked(address indexed token, uint8 indexed previousCategory, uint8 reasonCode, uint32 revision);
    /// @notice The publisher changed.
    event PublisherUpdated(address indexed previousPublisher, address indexed newPublisher);

    error NotPublisher();
    error ZeroAddress();
    error EmptyBatch();
    error BatchTooLarge(uint256 length);
    error LengthMismatch(uint256 tokens, uint256 categories);
    error InvalidCategory(address token, uint8 category);
    error InvalidReason(uint8 reasonCode);
    error NotFlagged(address token);
    error RenounceDisabled();

    constructor(address initialOwner, address initialPublisher) Ownable(initialOwner) {
        if (initialPublisher == address(0)) revert ZeroAddress();
        publisher = initialPublisher;
        emit PublisherUpdated(address(0), initialPublisher);
    }

    /**
     * @notice Flags a batch of tokens, one category per token (1 to CATEGORY_COUNT). A token already flagged with the
     * same category is left as is (no event), so a resent batch is harmless; a different category updates it. Flagging
     * a revoked token clears its revoke time and reason (the `Revoked` event keeps them).
     */
    function flag(address[] calldata tokens, uint8[] calldata categories) external {
        if (msg.sender != publisher) revert NotPublisher();
        uint256 n = tokens.length;
        if (n != categories.length) revert LengthMismatch(n, categories.length);
        if (n == 0) revert EmptyBatch();
        if (n > MAX_BATCH) revert BatchTooLarge(n);
        for (uint256 i = 0; i < n; ++i) {
            address token = tokens[i];
            uint8 category = categories[i];
            if (token == address(0)) revert ZeroAddress();
            if (category == 0 || category > CATEGORY_COUNT) revert InvalidCategory(token, category);
            Entry storage e = _entries[token];
            uint8 previous = e.category;
            if (previous == category) continue;
            if (previous == 0) {
                e.revokeReason = 0;
                e.revokedAt = 0;
            }
            e.category = category;
            e.lastCategory = category;
            e.flaggedAt = uint40(block.timestamp);
            uint32 revision = e.revisions + 1;
            e.revisions = revision;
            emit Flagged(token, category, previous, revision);
        }
    }

    /// @notice Lifts the flag of a token (correction). The history stays; the token can be flagged again later.
    function revoke(address token, uint8 reasonCode) external {
        if (msg.sender != publisher) revert NotPublisher();
        if (reasonCode == 0 || reasonCode > REVOKE_REASON_COUNT) revert InvalidReason(reasonCode);
        if (!_revoke(token, reasonCode)) revert NotFlagged(token);
    }

    /**
     * @notice Lifts the flags of a batch of tokens, one reason per token. A token that is not flagged is left as is (no
     * event), so a resent batch is harmless.
     */
    function revokeBatch(address[] calldata tokens, uint8[] calldata reasonCodes) external {
        if (msg.sender != publisher) revert NotPublisher();
        uint256 n = tokens.length;
        if (n != reasonCodes.length) revert LengthMismatch(n, reasonCodes.length);
        if (n == 0) revert EmptyBatch();
        if (n > MAX_BATCH) revert BatchTooLarge(n);
        for (uint256 i = 0; i < n; ++i) {
            uint8 reasonCode = reasonCodes[i];
            if (reasonCode == 0 || reasonCode > REVOKE_REASON_COUNT) revert InvalidReason(reasonCode);
            _revoke(tokens[i], reasonCode);
        }
    }

    function _revoke(address token, uint8 reasonCode) private returns (bool) {
        Entry storage e = _entries[token];
        uint8 previous = e.category;
        if (previous == 0) return false;
        e.category = 0;
        e.revokeReason = reasonCode;
        e.revokedAt = uint40(block.timestamp);
        uint32 revision = e.revisions + 1;
        e.revisions = revision;
        emit Revoked(token, previous, reasonCode, revision);
        return true;
    }

    /// @notice The category code of a token: 0 when not flagged (never flagged, or revoked). Advisory: do not hard-revert on it.
    function categoryOf(address token) external view returns (uint8) {
        return _entries[token].category;
    }

    /// @notice True when the token is currently flagged.
    function isFlagged(address token) external view returns (bool) {
        return _entries[token].category != 0;
    }

    /// @notice Unix time of the latest flag of a token, 0 if it was never flagged. Kept after a revoke.
    function flaggedAt(address token) external view returns (uint256) {
        return _entries[token].flaggedAt;
    }

    /// @notice The whole state of a token, history included.
    function entryOf(address token) external view returns (Entry memory) {
        return _entries[token];
    }

    /// @notice The public name of a category code ("NONE" for 0, "UNKNOWN" outside the table).
    function categoryName(uint8 category) external pure returns (string memory) {
        if (category == 0) return "NONE";
        if (category == 1) return "SCAM_CONTRACT";
        if (category == 2) return "LINKED_TO_PAST_RUG";
        if (category == 3) return "HEAVY_SELL_TAX";
        if (category == 4) return "CANNOT_SELL";
        if (category == 5) return "COORDINATED_LAUNCH";
        if (category == 6) return "COPYCAT";
        if (category == 7) return "LIQUIDITY_PULLED";
        if (category == 8) return "DUMPED";
        if (category == 9) return "OTHER_RISK";
        return "UNKNOWN";
    }

    /// @notice The name of a revoke reason code ("UNKNOWN" outside the table).
    function revokeReasonName(uint8 reasonCode) external pure returns (string memory) {
        if (reasonCode == 1) return "CLEARED_ON_REVIEW";
        if (reasonCode == 2) return "RECORDED_IN_ERROR";
        return "UNKNOWN";
    }

    /// @notice Replaces the publisher (lost or exposed key). The old key can no longer write.
    function setPublisher(address newPublisher) external onlyOwner {
        if (newPublisher == address(0)) revert ZeroAddress();
        emit PublisherUpdated(publisher, newPublisher);
        publisher = newPublisher;
    }

    function renounceOwnership() public pure override {
        revert RenounceDisabled();
    }
}
