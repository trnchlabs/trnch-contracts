// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {TrnchExclusionRegistry} from "../src/TrnchExclusionRegistry.sol";

/// @dev Registre des exclusions : publieur seul, lots bornes, longueurs egales, revocation sans effacement, evenements.
contract TrnchExclusionRegistryTest is Test {
    TrnchExclusionRegistry internal reg;
    address internal owner = makeAddr("owner");
    address internal publisher = makeAddr("publisher");
    address internal stranger = makeAddr("stranger");
    address internal tokenA = address(0xA1);
    address internal tokenB = address(0xB2);

    uint256 internal constant NOW = 1795780800;

    function setUp() public {
        vm.warp(NOW);
        reg = new TrnchExclusionRegistry(owner, publisher);
    }

    function _one(address token, uint8 category) internal pure returns (address[] memory t, uint8[] memory c) {
        t = new address[](1);
        c = new uint8[](1);
        t[0] = token;
        c[0] = category;
    }

    function _batch(uint256 n, uint8 category) internal pure returns (address[] memory t, uint8[] memory c) {
        t = new address[](n);
        c = new uint8[](n);
        for (uint256 i = 0; i < n; i++) {
            t[i] = address(uint160(0x1000 + i));
            c[i] = category;
        }
    }

    function test_Constructor_SetsRoles() public view {
        assertEq(reg.owner(), owner);
        assertEq(reg.publisher(), publisher);
        assertEq(reg.MAX_BATCH(), 100);
        assertEq(reg.INFO_URL(), "https://trnch.fun/registry");
    }

    function test_Constructor_RevertsOnZero() public {
        vm.expectRevert(TrnchExclusionRegistry.ZeroAddress.selector);
        new TrnchExclusionRegistry(owner, address(0));
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableInvalidOwner.selector, address(0)));
        new TrnchExclusionRegistry(address(0), publisher);
    }

    function test_Flag_StoresAndEmitsPerToken() public {
        address[] memory t = new address[](2);
        uint8[] memory c = new uint8[](2);
        (t[0], t[1], c[0], c[1]) = (tokenA, tokenB, 1, 6);
        vm.expectEmit(true, true, false, true, address(reg));
        emit TrnchExclusionRegistry.Flagged(tokenA, 1, 0, 1);
        vm.expectEmit(true, true, false, true, address(reg));
        emit TrnchExclusionRegistry.Flagged(tokenB, 6, 0, 1);
        vm.prank(publisher);
        reg.flag(t, c);
        assertEq(reg.categoryOf(tokenA), 1);
        assertEq(reg.categoryOf(tokenB), 6);
        assertTrue(reg.isFlagged(tokenA));
        assertEq(reg.flaggedAt(tokenA), NOW);
        assertEq(reg.categoryOf(stranger), 0);
        assertEq(reg.flaggedAt(stranger), 0);
    }

    function test_Flag_OnlyPublisher() public {
        (address[] memory t, uint8[] memory c) = _one(tokenA, 1);
        vm.prank(stranger);
        vm.expectRevert(TrnchExclusionRegistry.NotPublisher.selector);
        reg.flag(t, c);
        vm.prank(owner);
        vm.expectRevert(TrnchExclusionRegistry.NotPublisher.selector);
        reg.flag(t, c);
    }

    function test_Flag_LengthMismatch() public {
        address[] memory t = new address[](2);
        uint8[] memory c = new uint8[](1);
        (t[0], t[1], c[0]) = (tokenA, tokenB, 1);
        vm.prank(publisher);
        vm.expectRevert(abi.encodeWithSelector(TrnchExclusionRegistry.LengthMismatch.selector, 2, 1));
        reg.flag(t, c);
    }

    function test_Flag_EmptyAndTooLarge() public {
        vm.startPrank(publisher);
        vm.expectRevert(TrnchExclusionRegistry.EmptyBatch.selector);
        reg.flag(new address[](0), new uint8[](0));
        (address[] memory t, uint8[] memory c) = _batch(101, 2);
        vm.expectRevert(abi.encodeWithSelector(TrnchExclusionRegistry.BatchTooLarge.selector, 101));
        reg.flag(t, c);
        (t, c) = _batch(100, 2);
        reg.flag(t, c);
        vm.stopPrank();
        assertEq(reg.categoryOf(address(0x1000 + 99)), 2);
    }

    function test_Flag_InvalidCategoryAndZeroToken() public {
        vm.startPrank(publisher);
        (address[] memory t, uint8[] memory c) = _one(tokenA, 0);
        vm.expectRevert(abi.encodeWithSelector(TrnchExclusionRegistry.InvalidCategory.selector, tokenA, 0));
        reg.flag(t, c);
        (t, c) = _one(tokenA, 10);
        vm.expectRevert(abi.encodeWithSelector(TrnchExclusionRegistry.InvalidCategory.selector, tokenA, 10));
        reg.flag(t, c);
        (t, c) = _one(address(0), 1);
        vm.expectRevert(TrnchExclusionRegistry.ZeroAddress.selector);
        reg.flag(t, c);
        vm.stopPrank();
    }

    function test_Flag_SameCategoryIsNoop_OtherCategoryUpdates() public {
        (address[] memory t, uint8[] memory c) = _one(tokenA, 3);
        vm.startPrank(publisher);
        reg.flag(t, c);
        vm.warp(NOW + 60);
        vm.recordLogs();
        reg.flag(t, c);
        assertEq(vm.getRecordedLogs().length, 0, "renvoi sans evenement");
        assertEq(reg.flaggedAt(tokenA), NOW);
        (t, c) = _one(tokenA, 8);
        vm.expectEmit(true, true, false, true, address(reg));
        emit TrnchExclusionRegistry.Flagged(tokenA, 8, 3, 2);
        reg.flag(t, c);
        vm.stopPrank();
        assertEq(reg.categoryOf(tokenA), 8);
        assertEq(reg.flaggedAt(tokenA), NOW + 60);
    }

    function test_Revoke_KeepsHistory() public {
        (address[] memory t, uint8[] memory c) = _one(tokenA, 4);
        vm.startPrank(publisher);
        reg.flag(t, c);
        vm.warp(NOW + 120);
        vm.expectEmit(true, true, false, true, address(reg));
        emit TrnchExclusionRegistry.Revoked(tokenA, 4, 1, 2);
        reg.revoke(tokenA, 1);
        vm.stopPrank();
        assertEq(reg.categoryOf(tokenA), 0);
        assertFalse(reg.isFlagged(tokenA));
        assertEq(reg.flaggedAt(tokenA), NOW, "la date du flag reste");
        TrnchExclusionRegistry.Entry memory e = reg.entryOf(tokenA);
        assertEq(e.lastCategory, 4);
        assertEq(e.revokeReason, 1);
        assertEq(e.revokedAt, NOW + 120);
        assertEq(e.revisions, 2);

        // Re-flag apres revocation : l'historique continue.
        vm.warp(NOW + 300);
        vm.expectEmit(true, true, false, true, address(reg));
        emit TrnchExclusionRegistry.Flagged(tokenA, 4, 0, 3);
        vm.prank(publisher);
        reg.flag(t, c);
        e = reg.entryOf(tokenA);
        assertEq(e.category, 4);
        assertEq(e.revisions, 3);
        // Audit 27/11 (A I-2, B I-1) : plus de revocation perimee a cote d'un drapeau actif ; l'evenement Revoked la garde.
        assertEq(e.revokedAt, 0, "revocation effacee au re-flag");
        assertEq(e.revokeReason, 0);
    }

    function test_Revoke_Guards() public {
        vm.startPrank(publisher);
        vm.expectRevert(abi.encodeWithSelector(TrnchExclusionRegistry.NotFlagged.selector, tokenA));
        reg.revoke(tokenA, 1);
        vm.expectRevert(abi.encodeWithSelector(TrnchExclusionRegistry.InvalidReason.selector, 0));
        reg.revoke(tokenA, 0);
        vm.expectRevert(abi.encodeWithSelector(TrnchExclusionRegistry.InvalidReason.selector, 3));
        reg.revoke(tokenA, 3);
        (address[] memory t, uint8[] memory c) = _one(tokenA, 1);
        reg.flag(t, c);
        reg.revoke(tokenA, 2);
        vm.expectRevert(abi.encodeWithSelector(TrnchExclusionRegistry.NotFlagged.selector, tokenA));
        reg.revoke(tokenA, 2);
        vm.stopPrank();
        vm.prank(stranger);
        vm.expectRevert(TrnchExclusionRegistry.NotPublisher.selector);
        reg.revoke(tokenA, 1);
    }

    function test_CategoryNames() public view {
        string[10] memory names =
            ["NONE", "SCAM_CONTRACT", "LINKED_TO_PAST_RUG", "HEAVY_SELL_TAX", "CANNOT_SELL", "COORDINATED_LAUNCH", "COPYCAT", "LIQUIDITY_PULLED", "DUMPED", "OTHER_RISK"];
        for (uint8 i = 0; i < 10; i++) assertEq(reg.categoryName(i), names[i]);
        assertEq(reg.categoryName(10), "UNKNOWN");
        assertEq(reg.revokeReasonName(1), "CLEARED_ON_REVIEW");
        assertEq(reg.revokeReasonName(2), "RECORDED_IN_ERROR");
        assertEq(reg.revokeReasonName(0), "UNKNOWN");
    }

    function test_SetPublisher_RotatesAndLocksOldKey() public {
        address next = makeAddr("next");
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, stranger));
        reg.setPublisher(next);
        vm.prank(owner);
        vm.expectRevert(TrnchExclusionRegistry.ZeroAddress.selector);
        reg.setPublisher(address(0));
        vm.expectEmit(true, true, false, false);
        emit TrnchExclusionRegistry.PublisherUpdated(publisher, next);
        vm.prank(owner);
        reg.setPublisher(next);
        (address[] memory t, uint8[] memory c) = _one(tokenA, 1);
        vm.prank(publisher);
        vm.expectRevert(TrnchExclusionRegistry.NotPublisher.selector);
        reg.flag(t, c);
        vm.prank(next);
        reg.flag(t, c);
    }

    function test_Ownership_TwoStepAndNoRenounce() public {
        vm.prank(owner);
        vm.expectRevert(TrnchExclusionRegistry.RenounceDisabled.selector);
        reg.renounceOwnership();
        address safe2 = makeAddr("safe2");
        vm.prank(owner);
        reg.transferOwnership(safe2);
        vm.prank(safe2);
        reg.acceptOwnership();
        assertEq(reg.owner(), safe2);
    }

    function test_HoldsNoFunds() public {
        vm.deal(stranger, 1 ether);
        vm.prank(stranger);
        (bool ok,) = address(reg).call{value: 1 ether}("");
        assertFalse(ok);
    }

    /// Le cout par lot (instruction de financement du publieur) : 1, 10 et 100 nouveaux jetons, et une revocation.
    function test_Gas_Batches() public {
        uint256[3] memory sizes = [uint256(1), 10, 100];
        for (uint256 k = 0; k < 3; k++) {
            (address[] memory t, uint8[] memory c) = _batch(sizes[k], 9);
            for (uint256 i = 0; i < t.length; i++) t[i] = address(uint160(0x100000 * (k + 1) + i));
            vm.prank(publisher);
            uint256 before = gasleft();
            reg.flag(t, c);
            emit log_named_uint(string.concat("flag execution gas, tokens=", vm.toString(sizes[k])), before - gasleft());
        }
        vm.prank(publisher);
        uint256 b2 = gasleft();
        reg.revoke(address(uint160(0x100000)), 1);
        emit log_named_uint("revoke execution gas", b2 - gasleft());
    }

    // Fuzz

    function testFuzz_Flag_AnyValidCategory(address token, uint8 category) public {
        vm.assume(token != address(0));
        category = uint8(bound(category, 1, 9));
        (address[] memory t, uint8[] memory c) = _one(token, category);
        vm.prank(publisher);
        reg.flag(t, c);
        assertEq(reg.categoryOf(token), category);
    }

    function testFuzz_Flag_InvalidCategoryRefused(address token, uint8 category) public {
        vm.assume(token != address(0));
        vm.assume(category == 0 || category > 9);
        (address[] memory t, uint8[] memory c) = _one(token, category);
        vm.prank(publisher);
        vm.expectRevert(abi.encodeWithSelector(TrnchExclusionRegistry.InvalidCategory.selector, token, category));
        reg.flag(t, c);
    }

    function testFuzz_Flag_LengthMismatch(uint8 a, uint8 b) public {
        a = uint8(bound(a, 0, 100));
        b = uint8(bound(b, 0, 100));
        vm.assume(a != b);
        vm.prank(publisher);
        vm.expectRevert(abi.encodeWithSelector(TrnchExclusionRegistry.LengthMismatch.selector, a, b));
        reg.flag(new address[](a), new uint8[](b));
    }

    function testFuzz_FlagRevoke_RevisionsOnlyGrow(address token, uint8 c1, uint8 c2, uint8 reason) public {
        vm.assume(token != address(0));
        c1 = uint8(bound(c1, 1, 9));
        c2 = uint8(bound(c2, 1, 9));
        reason = uint8(bound(reason, 1, 2));
        vm.startPrank(publisher);
        (address[] memory t, uint8[] memory c) = _one(token, c1);
        reg.flag(t, c);
        reg.revoke(token, reason);
        (t, c) = _one(token, c2);
        reg.flag(t, c);
        vm.stopPrank();
        TrnchExclusionRegistry.Entry memory e = reg.entryOf(token);
        assertEq(e.revisions, 3);
        assertEq(e.category, c2);
        assertEq(e.revokeReason, 0);
        assertEq(e.revokedAt, 0);
        assertGt(reason, 0);
    }

    function testFuzz_RejectsOtherCallers(address caller) public {
        vm.assume(caller != publisher);
        (address[] memory t, uint8[] memory c) = _one(tokenA, 1);
        vm.startPrank(caller);
        vm.expectRevert(TrnchExclusionRegistry.NotPublisher.selector);
        reg.flag(t, c);
        vm.expectRevert(TrnchExclusionRegistry.NotPublisher.selector);
        reg.revoke(tokenA, 1);
        vm.stopPrank();
    }

    // Audit du 27/11 (passes A et B), regressions

    /// A I-2 / B I-1 (PoC test_StaleRevokeFieldsAfterReflag) : re-flag apres revocation, plus de revocation perimee.
    function test_Audit_ReflagClearsRevokeFields() public {
        (address[] memory t, uint8[] memory c) = _one(tokenA, 3);
        vm.startPrank(publisher);
        reg.flag(t, c);
        vm.warp(NOW + 100);
        reg.revoke(tokenA, 2);
        vm.warp(NOW + 200);
        reg.flag(t, c);
        vm.stopPrank();
        TrnchExclusionRegistry.Entry memory e = reg.entryOf(tokenA);
        assertEq(e.category, 3);
        assertEq(e.revokeReason, 0);
        assertEq(e.revokedAt, 0);
        assertEq(e.flaggedAt, NOW + 200);
        assertEq(e.revisions, 3);
    }

    /// A L-6 : revocation par lot, un jeton non marque est saute (renvoi sans effet), un motif invalide revert.
    function test_Audit_RevokeBatch() public {
        address[] memory t = new address[](3);
        t[0] = tokenA;
        t[1] = tokenB;
        t[2] = makeAddr("never");
        uint8[] memory c = new uint8[](2);
        c[0] = 1;
        c[1] = 7;
        address[] memory t2 = new address[](2);
        t2[0] = tokenA;
        t2[1] = tokenB;
        uint8[] memory r = new uint8[](3);
        r[0] = 1;
        r[1] = 2;
        r[2] = 1;
        vm.startPrank(publisher);
        reg.flag(t2, c);
        vm.expectEmit(true, true, false, true, address(reg));
        emit TrnchExclusionRegistry.Revoked(tokenA, 1, 1, 2);
        vm.expectEmit(true, true, false, true, address(reg));
        emit TrnchExclusionRegistry.Revoked(tokenB, 7, 2, 2);
        reg.revokeBatch(t, r);
        assertEq(reg.categoryOf(tokenA), 0);
        assertEq(reg.categoryOf(tokenB), 0);
        assertEq(reg.entryOf(t[2]).revisions, 0);
        // Renvoye : rien ne bouge.
        reg.revokeBatch(t, r);
        assertEq(reg.entryOf(tokenA).revisions, 2);
        r[1] = 3;
        vm.expectRevert(abi.encodeWithSelector(TrnchExclusionRegistry.InvalidReason.selector, 3));
        reg.revokeBatch(t, r);
        vm.expectRevert(abi.encodeWithSelector(TrnchExclusionRegistry.LengthMismatch.selector, 3, 2));
        reg.revokeBatch(t, c);
        vm.expectRevert(TrnchExclusionRegistry.EmptyBatch.selector);
        reg.revokeBatch(new address[](0), new uint8[](0));
        vm.expectRevert(abi.encodeWithSelector(TrnchExclusionRegistry.BatchTooLarge.selector, 101));
        reg.revokeBatch(new address[](101), new uint8[](101));
        vm.stopPrank();
        vm.prank(makeAddr("stranger"));
        vm.expectRevert(TrnchExclusionRegistry.NotPublisher.selector);
        reg.revokeBatch(t, r);
    }

    /// Gaz d'un lot plein de 100 revocations (borne du cout du publieur).
    function test_Audit_GasFullRevokeBatch() public {
        address[] memory t = new address[](100);
        uint8[] memory c = new uint8[](100);
        uint8[] memory r = new uint8[](100);
        for (uint256 i; i < 100; ++i) {
            t[i] = address(uint160(0x10000 + i));
            c[i] = 1;
            r[i] = 1;
        }
        vm.startPrank(publisher);
        reg.flag(t, c);
        uint256 g = gasleft();
        reg.revokeBatch(t, r);
        emit log_named_uint("revokeBatch(100) gas", g - gasleft());
        vm.stopPrank();
    }
}
