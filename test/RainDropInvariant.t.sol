// SPDX-License-Identifier: AEL
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {RainDrop} from "../src/Raindrop.sol";
import {MockERC20} from "./RainDrop.t.sol";

// Random stakes, unstakes, transfers (including 0 and 1 wei), drops and claims by a few actors.
// The ghost state records every actor's balance at the moment of each drop.
contract RainDropHandler is Test {
    RainDrop public rainDrop;
    MockERC20 public stakeToken;
    MockERC20 public rewardToken;
    address public dropper = makeAddr("dropper");
    address[] public actors;

    mapping(uint256 => mapping(address => uint256)) public ghostBalanceAtDrop;
    mapping(uint256 => uint256) public ghostPaid;

    constructor(RainDrop _rainDrop, MockERC20 _stakeToken, MockERC20 _rewardToken) {
        rainDrop = _rainDrop;
        stakeToken = _stakeToken;
        rewardToken = _rewardToken;
        actors.push(makeAddr("alice"));
        actors.push(makeAddr("bob"));
        actors.push(makeAddr("carol"));
    }

    function actorCount() external view returns (uint256) {
        return actors.length;
    }

    function _actor(uint256 seed) internal view returns (address) {
        return actors[seed % actors.length];
    }

    function stake(uint256 actorSeed, uint256 amount) external {
        address a = _actor(actorSeed);
        amount = bound(amount, 1, 1e24);
        stakeToken.mint(a, amount);
        vm.startPrank(a);
        stakeToken.approve(address(rainDrop), amount);
        rainDrop.stake(amount);
        vm.stopPrank();
    }

    function unstake(uint256 actorSeed, uint256 amount) external {
        address a = _actor(actorSeed);
        uint256 balance = rainDrop.balanceOf(a);
        if (balance == 0) return;
        vm.prank(a);
        rainDrop.unstake(bound(amount, 1, balance));
    }

    function transfer(uint256 fromSeed, uint256 toSeed, uint256 amount, bool useTransferFrom) external {
        address from = _actor(fromSeed);
        address to = _actor(toSeed);
        amount = bound(amount, 0, rainDrop.balanceOf(from));
        if (amount > 1 && amount % 4 == 0) amount = amount % 8 == 0 ? 0 : 1; // often try 0 and 1 wei
        if (useTransferFrom) {
            vm.prank(from);
            rainDrop.approve(to, amount);
            vm.prank(to);
            assertTrue(rainDrop.transferFrom(from, to, amount));
        } else {
            vm.prank(from);
            assertTrue(rainDrop.transfer(to, amount));
        }
    }

    function drop(uint256 amount) external {
        if (rainDrop.dropCounter() >= 8) return;
        amount = bound(amount, 1e6, 1e24);
        uint256 dropId = rainDrop.dropCounter();
        for (uint256 i = 0; i < actors.length; i++) {
            ghostBalanceAtDrop[dropId][actors[i]] = rainDrop.balanceOf(actors[i]);
        }
        rewardToken.mint(dropper, amount);
        uint256 deadline = block.timestamp + 30 days;
        uint256 dateMidnight = deadline - (deadline % 1 days);
        vm.startPrank(dropper);
        rewardToken.approve(address(rainDrop), amount);
        rainDrop.drop(amount, address(rewardToken), dateMidnight, deadline - dateMidnight);
        vm.stopPrank();
    }

    function claim(uint256 actorSeed, uint256 dropSeed) external {
        uint256 count = rainDrop.dropCounter();
        if (count == 0) return;
        uint256 dropId = dropSeed % count;
        address a = _actor(actorSeed);
        if (rainDrop.hasClaimed(dropId, a) || ghostBalanceAtDrop[dropId][a] == 0) return;
        (, uint256 amount,, uint256 balanceStaked,,,) = rainDrop.drops(dropId);
        uint256 expected = (amount * ghostBalanceAtDrop[dropId][a]) / balanceStaked;
        uint256 before = rewardToken.balanceOf(a);
        vm.prank(a);
        rainDrop.claim(dropId);
        assertEq(rewardToken.balanceOf(a) - before, expected);
        ghostPaid[dropId] += expected;
    }
}

contract RainDropInvariantTest is Test {
    RainDrop public rainDrop;
    RainDropHandler public handler;

    function setUp() public {
        MockERC20 stakeToken = new MockERC20("Stake Token", "STK");
        MockERC20 rewardToken = new MockERC20("Reward Token", "RWD");
        rainDrop = new RainDrop("Rain Drop Vault", "RDV", address(stakeToken), makeAddr("vaultCreator"), 1000, 500);
        handler = new RainDropHandler(rainDrop, stakeToken, rewardToken);
        targetContract(address(handler));
    }

    // No transfer, stake or unstake after a drop changes what an actor can claim from it:
    // dust transfers cannot wipe it (issue #5), and received shares cannot claim a drop twice.
    /// forge-config: default.invariant.runs = 128
    /// forge-config: default.invariant.depth = 64
    /// forge-config: default.invariant.fail-on-revert = true
    function invariant_claimableMatchesBalanceAtDrop() public view {
        for (uint256 dropId = 0; dropId < rainDrop.dropCounter(); dropId++) {
            (, uint256 amount, uint256 amountRemaining, uint256 balanceStaked,,,) = rainDrop.drops(dropId);
            uint256 snapshotTotal;
            for (uint256 i = 0; i < handler.actorCount(); i++) {
                address a = handler.actors(i);
                uint256 snapshot = handler.ghostBalanceAtDrop(dropId, a);
                snapshotTotal += snapshot;
                assertEq(rainDrop.balanceAtDrop(dropId, a), snapshot);
                if (!rainDrop.hasClaimed(dropId, a)) {
                    uint256 expected = balanceStaked == 0 ? 0 : (amount * snapshot) / balanceStaked;
                    assertEq(rainDrop.claimable(dropId, a), expected);
                }
            }
            assertEq(snapshotTotal, balanceStaked);
            assertEq(amountRemaining, amount - handler.ghostPaid(dropId));
        }
    }
}
