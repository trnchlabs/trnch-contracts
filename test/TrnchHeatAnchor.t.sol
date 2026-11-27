// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {MerkleProof} from "@openzeppelin/contracts/utils/cryptography/MerkleProof.sol";
import {TrnchHeatAnchor} from "../src/TrnchHeatAnchor.sol";

/// @dev Ancrage du Heat : publieur seul, une racine par creneau de 5 min, jamais de creneau futur, evenements, rotations.
contract TrnchHeatAnchorTest is Test {
    TrnchHeatAnchor internal anchorC;
    address internal owner = makeAddr("owner");
    address internal publisher = makeAddr("publisher");
    address internal stranger = makeAddr("stranger");

    /// 2026-11-27 12:00 UTC.
    uint256 internal constant NOW = 1795780800;
    uint64 internal constant SLOT = uint64(NOW / 300);
    bytes32 internal constant ROOT = keccak256("slot root");

    function setUp() public {
        vm.warp(NOW);
        anchorC = new TrnchHeatAnchor(owner, publisher);
    }

    function test_Constructor_SetsRoles() public view {
        assertEq(anchorC.owner(), owner);
        assertEq(anchorC.publisher(), publisher);
        assertEq(anchorC.SLOT_SECONDS(), 300);
        assertGt(bytes(anchorC.ABOUT()).length, 0);
        assertEq(anchorC.INFO_URL(), "https://trnch.fun/heat/proof");
    }

    function test_Constructor_RevertsOnZero() public {
        vm.expectRevert(TrnchHeatAnchor.ZeroAddress.selector);
        new TrnchHeatAnchor(owner, address(0));
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableInvalidOwner.selector, address(0)));
        new TrnchHeatAnchor(address(0), publisher);
    }

    function test_Anchor_StoresAndEmits() public {
        vm.expectEmit(true, false, false, true, address(anchorC));
        emit TrnchHeatAnchor.Anchored(SLOT, ROOT);
        vm.prank(publisher);
        anchorC.anchor(SLOT, ROOT);
        assertEq(anchorC.rootOf(SLOT), ROOT);
        assertEq(anchorC.rootOf(SLOT - 1), bytes32(0));
    }

    function test_Anchor_OnlyPublisher() public {
        vm.prank(stranger);
        vm.expectRevert(TrnchHeatAnchor.NotPublisher.selector);
        anchorC.anchor(SLOT, ROOT);
        vm.prank(owner);
        vm.expectRevert(TrnchHeatAnchor.NotPublisher.selector);
        anchorC.anchor(SLOT, ROOT);
    }

    function test_Anchor_Immutable() public {
        vm.startPrank(publisher);
        anchorC.anchor(SLOT, ROOT);
        vm.expectRevert(abi.encodeWithSelector(TrnchHeatAnchor.AlreadyAnchored.selector, SLOT));
        anchorC.anchor(SLOT, keccak256("rewritten"));
        vm.stopPrank();
        vm.prank(owner);
        anchorC.setPublisher(stranger);
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(TrnchHeatAnchor.AlreadyAnchored.selector, SLOT));
        anchorC.anchor(SLOT, keccak256("rewritten"));
        assertEq(anchorC.rootOf(SLOT), ROOT);
    }

    function test_Anchor_RevertsOnZeroRoot() public {
        vm.prank(publisher);
        vm.expectRevert(TrnchHeatAnchor.ZeroRoot.selector);
        anchorC.anchor(SLOT, bytes32(0));
    }

    function test_Anchor_NoFutureSlot() public {
        vm.prank(publisher);
        vm.expectRevert(abi.encodeWithSelector(TrnchHeatAnchor.SlotInFuture.selector, SLOT + 1));
        anchorC.anchor(SLOT + 1, ROOT);
        vm.warp((uint256(SLOT) + 1) * 300);
        vm.prank(publisher);
        anchorC.anchor(SLOT + 1, ROOT);
        assertEq(anchorC.currentSlot(), SLOT + 1);
        assertEq(anchorC.slotAt(NOW), SLOT);
    }

    function test_Anchor_HoldsNoFunds() public {
        vm.deal(stranger, 1 ether);
        vm.prank(stranger);
        (bool ok,) = address(anchorC).call{value: 1 ether}("");
        assertFalse(ok);
    }

    function test_SetPublisher_RotatesAndLocksOldKey() public {
        address next = makeAddr("next");
        vm.expectEmit(true, true, false, false);
        emit TrnchHeatAnchor.PublisherUpdated(publisher, next);
        vm.prank(owner);
        anchorC.setPublisher(next);
        vm.prank(publisher);
        vm.expectRevert(TrnchHeatAnchor.NotPublisher.selector);
        anchorC.anchor(SLOT, ROOT);
        vm.prank(next);
        anchorC.anchor(SLOT, ROOT);
    }

    function test_SetPublisher_OnlyOwnerNonZero() public {
        vm.prank(publisher);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, publisher));
        anchorC.setPublisher(publisher);
        vm.prank(owner);
        vm.expectRevert(TrnchHeatAnchor.ZeroAddress.selector);
        anchorC.setPublisher(address(0));
    }

    function test_Ownership_TwoStepAndNoRenounce() public {
        address safe2 = makeAddr("safe2");
        vm.prank(owner);
        anchorC.transferOwnership(safe2);
        assertEq(anchorC.owner(), owner);
        vm.prank(safe2);
        anchorC.acceptOwnership();
        assertEq(anchorC.owner(), safe2);
        vm.prank(safe2);
        vm.expectRevert(TrnchHeatAnchor.RenounceDisabled.selector);
        anchorC.renounceOwnership();
    }

    bytes32 internal constant SALT = 0x5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a;

    function _leaf(uint64 slot, uint32 rank, address token, uint32 score, bytes32 salt) internal pure returns (bytes32) {
        return keccak256(bytes.concat(keccak256(abi.encode(keccak256("trnch.heat.leaf.v1"), slot, rank, token, score, salt))));
    }

    /// Le format de feuille v1 (domaine, double hachage OZ, sel) et l'arbre se verifient avec OpenZeppelin.
    function test_LeafFormat_OpenZeppelinProof() public {
        bytes32 a = _leaf(SLOT, 1, address(0xA1), 87, SALT);
        bytes32 b = _leaf(SLOT, 2, address(0xB2), 64, SALT);
        bytes32 c = _leaf(SLOT, 3, address(0xC3), 12, SALT);
        assertEq(anchorC.leafOf(SLOT, 1, address(0xA1), 87, SALT), a, "leafOf = format documente");
        bytes32 ab = a < b ? keccak256(abi.encode(a, b)) : keccak256(abi.encode(b, a));
        bytes32 root = ab < c ? keccak256(abi.encode(ab, c)) : keccak256(abi.encode(c, ab));
        vm.prank(publisher);
        anchorC.anchor(SLOT, root);
        bytes32[] memory proofA = new bytes32[](2);
        proofA[0] = b;
        proofA[1] = c;
        assertTrue(MerkleProof.verify(proofA, anchorC.rootOf(SLOT), a));
        bytes32[] memory proofC = new bytes32[](1);
        proofC[0] = ab;
        assertTrue(MerkleProof.verify(proofC, anchorC.rootOf(SLOT), c));
    }

    /// Vecteurs partages avec le test node (`merkle.test.ts`) : les deux cotes calculent la meme feuille et la meme racine.
    function test_LeafFormat_SharedVector() public view {
        assertEq(anchorC.LEAF_DOMAIN(), 0xc1dd67b3dbe1725d3d99960a8d549b524ca0d7eb8b2658a2da6700c1fb315b08);
        bytes32 a = anchorC.leafOf(5985936, 1, 0x1111111111111111111111111111111111111111, 87, SALT);
        assertEq(a, 0x5b63af37049770b7fa086fa9793004c1eb353a527343dab951fcc3c566a22139);
        bytes32 b = anchorC.leafOf(5985936, 2, 0x2222222222222222222222222222222222222222, 64, SALT);
        bytes32 c = anchorC.leafOf(5985936, 3, 0x3333333333333333333333333333333333333333, 12, SALT);
        bytes32 ab = a < b ? keccak256(abi.encode(a, b)) : keccak256(abi.encode(b, a));
        bytes32 root = ab < c ? keccak256(abi.encode(ab, c)) : keccak256(abi.encode(c, ab));
        assertEq(root, 0xe470b4e2cf91f29b669359f27fe75c8b97019e5245b4d33856f51116223b84e9);
    }

    // Audit du 27/11 (passes A et B), regressions

    /// A M-1 / B L-4 (PoC test_LateBackfillAccepted, test_L1_anchorAnyPastSlot) : un creneau vieux de 30 jours, ou le creneau 1, est refuse.
    function test_Audit_LateBackfillRefused() public {
        uint64 old = uint64((NOW - 30 days) / 300);
        vm.startPrank(publisher);
        vm.expectRevert(abi.encodeWithSelector(TrnchHeatAnchor.SlotTooOld.selector, old));
        anchorC.anchor(old, ROOT);
        vm.expectRevert(abi.encodeWithSelector(TrnchHeatAnchor.SlotTooOld.selector, uint64(1)));
        anchorC.anchor(1, ROOT);
        vm.stopPrank();
        assertEq(anchorC.rootOf(old), bytes32(0));
    }

    /// MAX_LAG : slot + 12 == current passe, slot + 12 < current revert.
    function test_Audit_MaxLagBoundary() public {
        assertEq(anchorC.MAX_LAG(), 12);
        vm.startPrank(publisher);
        anchorC.anchor(SLOT - 12, ROOT);
        vm.expectRevert(abi.encodeWithSelector(TrnchHeatAnchor.SlotTooOld.selector, SLOT - 13));
        anchorC.anchor(SLOT - 13, ROOT);
        vm.stopPrank();
    }

    /// anchoredAt : l'heure du bloc d'ancrage, 0 avant.
    function test_Audit_AnchoredAtStored() public {
        assertEq(anchorC.anchoredAt(SLOT - 2), 0);
        vm.warp(NOW + 17);
        vm.prank(publisher);
        anchorC.anchor(SLOT - 2, ROOT);
        assertEq(anchorC.anchoredAt(SLOT - 2), uint40(NOW + 17));
    }

    /// A L-1 / B L-3 (PoC test_singleLeafRootIsLeaf, poc-root-bruteforce) : sans le sel, la recherche sur les candidats publics echoue.
    function test_Audit_SaltDefeatsBruteForce() public {
        address token = address(0x1234);
        bytes32 leaf = _leaf(SLOT, 1, token, 7, keccak256("secret salt"));
        vm.prank(publisher);
        anchorC.anchor(SLOT, leaf);
        bool found;
        for (uint160 t = 0x1200; t <= 0x1240 && !found; t++) {
            for (uint32 s = 0; s <= 200; s++) {
                if (anchorC.leafOf(SLOT, 1, address(t), s, bytes32(0)) == anchorC.rootOf(SLOT)) {
                    found = true;
                    break;
                }
                if (keccak256(abi.encode(SLOT, uint32(1), address(t), s)) == anchorC.rootOf(SLOT)) {
                    found = true;
                    break;
                }
            }
        }
        assertFalse(found);
    }

    function test_Anchor_Gas() public {
        vm.prank(publisher);
        uint256 before = gasleft();
        anchorC.anchor(SLOT, ROOT);
        emit log_named_uint("heat anchor execution gas", before - gasleft());
    }

    // Fuzz

    function testFuzz_Anchor_AnyRecentSlot(uint64 slot, bytes32 root) public {
        vm.assume(root != bytes32(0));
        slot = uint64(bound(slot, SLOT - 12, SLOT));
        vm.prank(publisher);
        anchorC.anchor(slot, root);
        assertEq(anchorC.rootOf(slot), root);
    }

    function testFuzz_Anchor_NeverRewritten(uint64 slot, bytes32 root, bytes32 other) public {
        vm.assume(root != bytes32(0) && other != bytes32(0));
        slot = uint64(bound(slot, SLOT - 12, SLOT));
        vm.startPrank(publisher);
        anchorC.anchor(slot, root);
        vm.expectRevert(abi.encodeWithSelector(TrnchHeatAnchor.AlreadyAnchored.selector, slot));
        anchorC.anchor(slot, other);
        vm.stopPrank();
        assertEq(anchorC.rootOf(slot), root);
    }

    function testFuzz_Anchor_FutureRefused(uint64 slot) public {
        slot = uint64(bound(slot, uint256(SLOT) + 1, type(uint64).max));
        vm.prank(publisher);
        vm.expectRevert(abi.encodeWithSelector(TrnchHeatAnchor.SlotInFuture.selector, slot));
        anchorC.anchor(slot, ROOT);
    }

    function testFuzz_Anchor_RejectsOtherCallers(address caller) public {
        vm.assume(caller != publisher);
        vm.prank(caller);
        vm.expectRevert(TrnchHeatAnchor.NotPublisher.selector);
        anchorC.anchor(SLOT, ROOT);
    }
}
