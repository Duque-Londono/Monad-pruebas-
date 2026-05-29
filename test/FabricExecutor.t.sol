// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/core/FabricCore.sol";
import "../src/core/PulseState.sol";
import "../src/core/GasAuditor.sol";
import "../src/core/AegisNet.sol";
import "../src/core/FabricExecutor.sol";

contract FabricExecutorTest is Test {
    FabricCore     core;
    PulseState     pulse;
    GasAuditor     auditor;
    AegisNet       aegis;
    FabricExecutor executor;

    uint256 constant CH1          = 1;
    uint256 constant CH2          = 2;
    uint256 constant DEFAULT_MAX_GAS = 1_000;

    address constant A        = address(0xAAAA);
    address constant B        = address(0xBBBB);
    address constant C        = address(0xCCCC);
    address constant STRANGER = address(0x5757);

    function setUp() public {
        // Pre-compute FabricExecutor's address so PulseState can store it as immutable.
        // Deploy order: core(N) → pulse(N+1) → auditor(N+2) → aegis(N+3) → executor(N+4)
        address expectedExecutor = vm.computeCreateAddress(
            address(this),
            vm.getNonce(address(this)) + 4
        );

        core     = new FabricCore();
        pulse    = new PulseState(expectedExecutor);
        auditor  = new GasAuditor(address(this), DEFAULT_MAX_GAS);
        aegis    = new AegisNet(address(this));
        executor = new FabricExecutor(address(core), address(pulse), address(auditor), address(aegis));

        assertEq(address(executor), expectedExecutor, "nonce offset wrong");

        aegis.authorize(address(this), CH1);
        aegis.authorize(address(this), CH2);
    }

    // ── Happy path ──────────────────────────────────────────────────────────

    function test_ExecuteBatch_SingleOp() public {
        executor.executeBatch(CH1, _accs1(A), _amts1(1000), _phs1("op0"));
        (uint128 bal,,) = core.getPartition(CH1, A);
        assertEq(bal, 1000);
    }

    function test_ExecuteBatch_MultipleOps() public {
        address[] memory accs = new address[](3);
        uint128[] memory amts = new uint128[](3);
        bytes32[] memory phs  = new bytes32[](3);
        accs[0] = A; amts[0] = 100; phs[0] = keccak256("op0");
        accs[1] = B; amts[1] = 200; phs[1] = keccak256("op1");
        accs[2] = C; amts[2] = 300; phs[2] = keccak256("op2");
        executor.executeBatch(CH1, accs, amts, phs);

        (uint128 bA,,) = core.getPartition(CH1, A);
        (uint128 bB,,) = core.getPartition(CH1, B);
        (uint128 bC,,) = core.getPartition(CH1, C);
        assertEq(bA, 100); assertEq(bB, 200); assertEq(bC, 300);
    }

    function test_PulseStateUpdated() public {
        address[] memory accs = new address[](2);
        uint128[] memory amts = new uint128[](2);
        bytes32[] memory phs  = new bytes32[](2);
        accs[0] = A; amts[0] = 500; phs[0] = keccak256("a");
        accs[1] = B; amts[1] = 300; phs[1] = keccak256("b");
        executor.executeBatch(CH1, accs, amts, phs);

        (uint128 vol, uint64 cnt,) = pulse.get(CH1);
        assertEq(vol, 800); assertEq(cnt, 1);
    }

    function test_DisjointChannelsNoInterference() public {
        executor.executeBatch(CH1, _accs1(A), _amts1(777), _phs1("x"));
        executor.executeBatch(CH2, _accs1(A), _amts1(333), _phs1("y"));

        (uint128 b1,,) = core.getPartition(CH1, A);
        (uint128 b2,,) = core.getPartition(CH2, A);
        assertEq(b1, 777); assertEq(b2, 333);
    }

    function test_MultipleBatchesSameChannel() public {
        executor.executeBatch(CH1, _accs1(A), _amts1(100), _phs1("b1"));
        executor.executeBatch(CH1, _accs1(A), _amts1(150), _phs1("b2"));

        (uint128 bal,,) = core.getPartition(CH1, A);
        (, uint64 cnt,) = pulse.get(CH1);
        assertEq(bal, 250); assertEq(cnt, 2);
    }

    // ── AegisNet authorization ───────────────────────────────────────────────

    function test_UnauthorizedCannotExecuteBatch() public {
        vm.prank(STRANGER);
        vm.expectRevert(FabricExecutor.NotAuthorized.selector);
        executor.executeBatch(CH1, _accs1(A), _amts1(1), _phs1("z"));
    }

    function test_AuthorizedOnOneChannelBlockedOnAnother() public {
        address caller = address(0xCAFE);
        aegis.authorize(caller, CH1);

        vm.prank(caller);
        executor.executeBatch(CH1, _accs1(A), _amts1(50), _phs1("ok"));

        vm.prank(caller);
        vm.expectRevert(FabricExecutor.NotAuthorized.selector);
        executor.executeBatch(CH2, _accs1(A), _amts1(50), _phs1("bad"));
    }

    function test_StorageUntouchedAfterUnauthorizedRevert() public {
        vm.prank(STRANGER);
        vm.expectRevert(FabricExecutor.NotAuthorized.selector);
        executor.executeBatch(CH1, _accs1(A), _amts1(999), _phs1("blocked"));

        (uint128 bal,,) = core.getPartition(CH1, A);
        assertEq(bal, 0);
    }

    function test_AfterRevokeCannotExecute() public {
        aegis.revoke(address(this), CH1);
        vm.expectRevert(FabricExecutor.NotAuthorized.selector);
        executor.executeBatch(CH1, _accs1(A), _amts1(1), _phs1("x"));
    }

    function test_ReAuthorizeAfterRevoke() public {
        aegis.revoke(address(this), CH1);
        aegis.authorize(address(this), CH1);
        executor.executeBatch(CH1, _accs1(A), _amts1(42), _phs1("back"));
        (uint128 bal,,) = core.getPartition(CH1, A);
        assertEq(bal, 42);
    }

    // ── Other revert cases ───────────────────────────────────────────────────

    function test_RevertOnEmptyBatch() public {
        vm.expectRevert(FabricExecutor.EmptyBatch.selector);
        executor.executeBatch(CH1, new address[](0), new uint128[](0), new bytes32[](0));
    }

    function test_RevertOnLengthMismatch() public {
        address[] memory accs = new address[](2);
        uint128[] memory amts = new uint128[](1);
        bytes32[] memory phs  = new bytes32[](2);
        accs[0] = A; accs[1] = B; amts[0] = 1; phs[0] = keccak256("x"); phs[1] = keccak256("y");
        vm.expectRevert(FabricExecutor.LengthMismatch.selector);
        executor.executeBatch(CH1, accs, amts, phs);
    }

    function test_RevertOnZeroChannel() public {
        vm.expectRevert(FabricExecutor.ZeroChannel.selector);
        executor.executeBatch(0, _accs1(A), _amts1(1), _phs1("z"));
    }

    function test_PulseStateOnlyExecutor() public {
        vm.expectRevert(PulseState.OnlyExecutor.selector);
        pulse.record(CH1, 100);
    }

    // Verify link() is gone: calling it should fail to compile / not exist.
    function test_PulseExecutorIsImmutableAndCorrect() public view {
        assertEq(pulse.executor(), address(executor));
    }

    function test_RevertWhenGasAuditFails() public {
        auditor.setMaxGasPerOp(type(uint256).max / 2);
        vm.expectRevert(FabricExecutor.GasAuditFailed.selector);
        executor.executeBatch(CH1, _accs1(A), _amts1(500), _phs1("blocked"));

        (uint128 bal,,) = core.getPartition(CH1, A);
        assertEq(bal, 0);
    }

    // ── Fuzz ─────────────────────────────────────────────────────────────────

    function testFuzz_BatchVolumeAccumulates(
        uint256 chId,
        uint128 amt1,
        uint128 amt2
    ) public {
        vm.assume(chId != 0);
        vm.assume(uint256(amt1) + uint256(amt2) <= type(uint128).max);

        aegis.authorize(address(this), chId);

        address[] memory accs = new address[](2);
        uint128[] memory amts = new uint128[](2);
        bytes32[] memory phs  = new bytes32[](2);
        accs[0] = A; amts[0] = amt1; phs[0] = keccak256("a");
        accs[1] = B; amts[1] = amt2; phs[1] = keccak256("b");
        executor.executeBatch(chId, accs, amts, phs);

        (uint128 vol,,) = pulse.get(chId);
        assertEq(vol, amt1 + amt2);
    }

    // ── Helpers ──────────────────────────────────────────────────────────────

    function _accs1(address a) internal pure returns (address[] memory r) {
        r = new address[](1); r[0] = a;
    }
    function _amts1(uint128 v) internal pure returns (uint128[] memory r) {
        r = new uint128[](1); r[0] = v;
    }
    function _phs1(bytes memory s) internal pure returns (bytes32[] memory r) {
        r = new bytes32[](1); r[0] = keccak256(s);
    }
}
