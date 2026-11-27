// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {TrnchTiaAnchor} from "../src/TrnchTiaAnchor.sol";

/// @dev Ancrage du track record TIA : publieur seul, une ecriture par jour, evenements, rotations.
contract TrnchTiaAnchorTest is Test {
    TrnchTiaAnchor internal anchorC;
    address internal owner = makeAddr("owner");
    address internal publisher = makeAddr("publisher");
    address internal stranger = makeAddr("stranger");

    uint32 internal constant DAY = 20261028;
    bytes32 internal constant ROOT = keccak256("day root");

    /// 2026-11-21 00:00 UTC : le 20/11 est termine, pas le 21/11.
    uint256 internal constant NOW = 1795219200;
    /// 3000-01-01 00:00 UTC : tous les jours valides sont termines (fuzz).
    uint256 internal constant FAR = 32503680000;

    function setUp() public {
        vm.warp(NOW);
        anchorC = new TrnchTiaAnchor(owner, publisher);
    }

    /// Un jour AAAAMMJJ valide a partir d'un entier quelconque.
    function _day(uint256 seed) internal pure returns (uint32) {
        uint32 y = uint32(bound(seed, 2000, 2999));
        uint32 m = uint32(bound(seed >> 16, 1, 12));
        uint32 d = uint32(bound(seed >> 32, 1, 28));
        return y * 10_000 + m * 100 + d;
    }

    // ------------------------------------------------------------------
    // Deploiement
    // ------------------------------------------------------------------

    function test_Constructor_SetsOwnerAndPublisher() public view {
        assertEq(anchorC.owner(), owner);
        assertEq(anchorC.publisher(), publisher);
        assertEq(anchorC.pendingOwner(), address(0));
    }

    function test_Constructor_EmitsPublisherUpdated() public {
        vm.expectEmit(true, true, false, false);
        emit TrnchTiaAnchor.PublisherUpdated(address(0), publisher);
        new TrnchTiaAnchor(owner, publisher);
    }

    function test_Constructor_RevertsOnZeroPublisher() public {
        vm.expectRevert(TrnchTiaAnchor.ZeroAddress.selector);
        new TrnchTiaAnchor(owner, address(0));
    }

    function test_Constructor_RevertsOnZeroOwner() public {
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableInvalidOwner.selector, address(0)));
        new TrnchTiaAnchor(address(0), publisher);
    }

    // ------------------------------------------------------------------
    // Ancrage
    // ------------------------------------------------------------------

    function test_Anchor_StoresAndEmits() public {
        vm.expectEmit(true, false, false, true, address(anchorC));
        emit TrnchTiaAnchor.Anchored(DAY, ROOT);
        vm.prank(publisher);
        anchorC.anchor(DAY, ROOT);
        assertEq(anchorC.rootOf(DAY), ROOT);
        assertEq(anchorC.rootOf(DAY + 1), bytes32(0));
    }

    function test_Anchor_OnlyPublisher() public {
        vm.prank(stranger);
        vm.expectRevert(TrnchTiaAnchor.NotPublisher.selector);
        anchorC.anchor(DAY, ROOT);
        vm.prank(owner);
        vm.expectRevert(TrnchTiaAnchor.NotPublisher.selector);
        anchorC.anchor(DAY, ROOT);
        assertEq(anchorC.rootOf(DAY), bytes32(0));
    }

    function test_Anchor_WriteOnce() public {
        vm.startPrank(publisher);
        anchorC.anchor(DAY, ROOT);
        vm.expectRevert(abi.encodeWithSelector(TrnchTiaAnchor.AlreadyAnchored.selector, DAY));
        anchorC.anchor(DAY, keccak256("rewritten"));
        vm.expectRevert(abi.encodeWithSelector(TrnchTiaAnchor.AlreadyAnchored.selector, DAY));
        anchorC.anchor(DAY, ROOT);
        vm.stopPrank();
        assertEq(anchorC.rootOf(DAY), ROOT);
    }

    function test_Anchor_RevertsOnZeroRoot() public {
        vm.prank(publisher);
        vm.expectRevert(TrnchTiaAnchor.ZeroRoot.selector);
        anchorC.anchor(DAY, bytes32(0));
    }

    function test_Anchor_RevertsOnMalformedDay() public {
        uint32[10] memory bad = [uint32(0), 20754, 20261300, 20261000, 20261132, 30000101, 19991231, 20260229, 20261131, 21000229];
        vm.startPrank(publisher);
        for (uint256 i = 0; i < bad.length; i++) {
            vm.expectRevert(abi.encodeWithSelector(TrnchTiaAnchor.InvalidDay.selector, bad[i]));
            anchorC.anchor(bad[i], ROOT);
        }
        vm.stopPrank();
    }

    function test_Anchor_OnlyFinishedDays() public {
        vm.startPrank(publisher);
        vm.expectRevert(abi.encodeWithSelector(TrnchTiaAnchor.DayNotOver.selector, uint32(20261121)));
        anchorC.anchor(20261121, ROOT);
        vm.expectRevert(abi.encodeWithSelector(TrnchTiaAnchor.DayNotOver.selector, uint32(20271028)));
        anchorC.anchor(20271028, ROOT);
        anchorC.anchor(20261120, ROOT);
        vm.stopPrank();
        assertEq(anchorC.rootOf(20261120), ROOT);
    }

    function test_Anchor_DayBoundaryIsUtcMidnight() public {
        // 2026-10-28 = jour 20754 depuis 1970 : ancrable a partir du 29/10 00:00:00 UTC, pas une seconde avant.
        vm.warp(20755 * 1 days - 1);
        vm.prank(publisher);
        vm.expectRevert(abi.encodeWithSelector(TrnchTiaAnchor.DayNotOver.selector, DAY));
        anchorC.anchor(DAY, ROOT);
        vm.warp(20755 * 1 days);
        vm.prank(publisher);
        anchorC.anchor(DAY, ROOT);
        assertEq(anchorC.rootOf(DAY), ROOT);
    }

    function test_Anchor_LeapDay() public {
        vm.warp(FAR);
        vm.startPrank(publisher);
        anchorC.anchor(20280229, ROOT);
        anchorC.anchor(20000229, ROOT);
        vm.stopPrank();
        assertEq(anchorC.rootOf(20280229), ROOT);
    }

    function test_Anchor_HoldsNoFunds() public {
        vm.deal(stranger, 1 ether);
        vm.prank(stranger);
        (bool ok,) = address(anchorC).call{value: 1 ether}("");
        assertFalse(ok, "pas de receive");
        assertEq(address(anchorC).balance, 0);
    }

    /// Le cout d'un ancrage (instruction de financement du publieur).
    function test_Anchor_Gas() public {
        vm.prank(publisher);
        uint256 before = gasleft();
        anchorC.anchor(DAY, ROOT);
        uint256 used = before - gasleft();
        emit log_named_uint("anchor execution gas", used);
        assertLt(used, 60_000);
    }

    // ------------------------------------------------------------------
    // Rotation du publieur et de l'owner
    // ------------------------------------------------------------------

    function test_SetPublisher_RotatesAndOldKeyIsLocked() public {
        address next = makeAddr("next");
        vm.expectEmit(true, true, false, false);
        emit TrnchTiaAnchor.PublisherUpdated(publisher, next);
        vm.prank(owner);
        anchorC.setPublisher(next);
        assertEq(anchorC.publisher(), next);

        vm.prank(publisher);
        vm.expectRevert(TrnchTiaAnchor.NotPublisher.selector);
        anchorC.anchor(DAY, ROOT);

        vm.prank(next);
        anchorC.anchor(DAY, ROOT);
        assertEq(anchorC.rootOf(DAY), ROOT);
    }

    function test_SetPublisher_OnlyOwner() public {
        vm.prank(publisher);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, publisher));
        anchorC.setPublisher(publisher);
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, stranger));
        anchorC.setPublisher(stranger);
    }

    function test_SetPublisher_RevertsOnZero() public {
        vm.prank(owner);
        vm.expectRevert(TrnchTiaAnchor.ZeroAddress.selector);
        anchorC.setPublisher(address(0));
    }

    function test_SetPublisher_DoesNotTouchAnchoredDays() public {
        vm.prank(publisher);
        anchorC.anchor(DAY, ROOT);
        vm.prank(owner);
        anchorC.setPublisher(stranger);
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(TrnchTiaAnchor.AlreadyAnchored.selector, DAY));
        anchorC.anchor(DAY, keccak256("rewritten"));
        assertEq(anchorC.rootOf(DAY), ROOT);
    }

    function test_Ownership_TwoStep() public {
        address safe2 = makeAddr("safe2");
        vm.prank(owner);
        anchorC.transferOwnership(safe2);
        assertEq(anchorC.owner(), owner, "rien ne change avant acceptation");
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, stranger));
        anchorC.acceptOwnership();
        vm.prank(safe2);
        anchorC.acceptOwnership();
        assertEq(anchorC.owner(), safe2);

        vm.prank(owner);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, owner));
        anchorC.setPublisher(owner);
    }

    function test_Ownership_RenounceDisabled() public {
        vm.prank(owner);
        vm.expectRevert(TrnchTiaAnchor.RenounceDisabled.selector);
        anchorC.renounceOwnership();
        assertEq(anchorC.owner(), owner);
    }

    // ------------------------------------------------------------------
    // Fuzz
    // ------------------------------------------------------------------

    function testFuzz_Anchor_AnyValidDayAndRoot(uint256 seed, bytes32 root) public {
        vm.warp(FAR);
        vm.assume(root != bytes32(0));
        uint32 day = _day(seed);
        vm.expectEmit(true, false, false, true, address(anchorC));
        emit TrnchTiaAnchor.Anchored(day, root);
        vm.prank(publisher);
        anchorC.anchor(day, root);
        assertEq(anchorC.rootOf(day), root);
    }

    function testFuzz_Anchor_NeverRewritten(uint256 seed, bytes32 root, bytes32 other) public {
        vm.warp(FAR);
        vm.assume(root != bytes32(0) && other != bytes32(0));
        uint32 day = _day(seed);
        vm.startPrank(publisher);
        anchorC.anchor(day, root);
        vm.expectRevert(abi.encodeWithSelector(TrnchTiaAnchor.AlreadyAnchored.selector, day));
        anchorC.anchor(day, other);
        vm.stopPrank();
        assertEq(anchorC.rootOf(day), root);
    }

    function testFuzz_Anchor_DaysAreIndependent(uint256 seedA, uint256 seedB, bytes32 rootA, bytes32 rootB) public {
        vm.warp(FAR);
        vm.assume(rootA != bytes32(0) && rootB != bytes32(0));
        uint32 a = _day(seedA);
        uint32 b = _day(seedB);
        vm.assume(a != b);
        vm.startPrank(publisher);
        anchorC.anchor(a, rootA);
        anchorC.anchor(b, rootB);
        vm.stopPrank();
        assertEq(anchorC.rootOf(a), rootA);
        assertEq(anchorC.rootOf(b), rootB);
    }

    function testFuzz_Anchor_RejectsAnyOtherCaller(address caller, uint256 seed, bytes32 root) public {
        vm.warp(FAR);
        vm.assume(caller != publisher);
        vm.prank(caller);
        vm.expectRevert(TrnchTiaAnchor.NotPublisher.selector);
        anchorC.anchor(_day(seed), root);
    }

    function testFuzz_Anchor_DayFormat(uint32 day) public {
        vm.warp(FAR);
        uint32 y = day / 10_000;
        uint32 m = (day / 100) % 100;
        uint32 d = day % 100;
        uint32 last = m == 2 ? ((y % 4 == 0 && (y % 100 != 0 || y % 400 == 0)) ? 29 : 28) : (m == 4 || m == 6 || m == 9 || m == 11) ? 30 : 31;
        bool valid = y >= 2000 && y <= 2999 && m >= 1 && m <= 12 && d >= 1 && d <= last;
        vm.prank(publisher);
        if (!valid) vm.expectRevert(abi.encodeWithSelector(TrnchTiaAnchor.InvalidDay.selector, day));
        anchorC.anchor(day, ROOT);
        assertEq(anchorC.rootOf(day), valid ? ROOT : bytes32(0));
    }

    /// Un jour valide n'est ancrable qu'une fois termine, a la seconde pres (minuit UTC suivant).
    function testFuzz_Anchor_NeverBeforeDayEnds(uint256 seed, uint256 offset) public {
        uint32 day = _day(seed);
        uint256 idx = _civil(day / 10_000, (day / 100) % 100, day % 100);
        offset = bound(offset, 0, 2 days);
        vm.warp(idx * 1 days + offset);
        vm.prank(publisher);
        if (offset < 1 days) vm.expectRevert(abi.encodeWithSelector(TrnchTiaAnchor.DayNotOver.selector, day));
        anchorC.anchor(day, ROOT);
    }

    /// Reference independante : jours depuis 1970 par comptage des annees et des mois.
    function _civil(uint256 y, uint256 m, uint256 d) internal pure returns (uint256 n) {
        for (uint256 i = 1970; i < y; i++) n += (i % 4 == 0 && (i % 100 != 0 || i % 400 == 0)) ? 366 : 365;
        uint8[12] memory len = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
        for (uint256 j = 1; j < m; j++) n += len[j - 1];
        if (m > 2 && y % 4 == 0 && (y % 100 != 0 || y % 400 == 0)) n += 1;
        n += d - 1;
    }
}
