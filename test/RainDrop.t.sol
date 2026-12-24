// SPDX-License-Identifier: AEL
pragma solidity ^0.8.28;

import "forge-std/Test.sol";
import "../src/Raindrop.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract MockERC20 is ERC20 {
    constructor(string memory name, string memory symbol) ERC20(name, symbol) {}
    
    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract RainDropTest is Test {
    RainDrop public rainDrop;
    MockERC20 public stakeToken;
    MockERC20 public rewardToken;
    
    address public vaultCreator = makeAddr("vaultCreator");
    address public treasury = 0xcE42288EDeE20b90d35ad33E41142A660a3A8Dd6;
    address public user1 = makeAddr("user1");
    address public user2 = makeAddr("user2");
    address public user3 = makeAddr("user3");
    
    uint256 public constant VAULT_CREATOR_FEE = 1000; // 1%
    uint256 public constant TREASURY_FEE = 500; // 0.5%
    uint256 public constant DENOMINATOR = 100000;
    
    function setUp() public {
        // Deploy mock tokens
        stakeToken = new MockERC20("Stake Token", "STK");
        rewardToken = new MockERC20("Reward Token", "RWD");
        
        // Deploy RainDrop contract
        rainDrop = new RainDrop(
            "Rain Drop Vault",
            "RDV",
            address(stakeToken),
            vaultCreator,
            VAULT_CREATOR_FEE,
            TREASURY_FEE
        );
        
        // Mint tokens to users
        stakeToken.mint(user1, 1000e18);
        stakeToken.mint(user2, 2000e18);
        stakeToken.mint(user3, 500e18);
        
        rewardToken.mint(user1, 10000e18);
        rewardToken.mint(user2, 10000e18);
        rewardToken.mint(user3, 10000e18);
    }
    
    function testConstructor() public view {
        assertEq(address(rainDrop.coin()), address(stakeToken));
        assertEq(rainDrop.vaultCreator(), vaultCreator);
        assertEq(rainDrop.treasury(), treasury);
        assertEq(rainDrop.vaultCreatorFee(), VAULT_CREATOR_FEE);
        assertEq(rainDrop.treasuryFee(), max(max(TREASURY_FEE, 300), divUp(VAULT_CREATOR_FEE, 10)));
        assertEq(rainDrop.DENOMINATOR(), DENOMINATOR);
    }
    
    function testStake() public {
        uint256 stakeAmount = 100e18;
        
        vm.startPrank(user1);
        stakeToken.approve(address(rainDrop), stakeAmount);
        
        vm.expectEmit(true, false, false, true);
        emit RainDrop.Stake(user1, stakeAmount);
        
        rainDrop.stake(stakeAmount);
        
        assertEq(rainDrop.balanceOf(user1), stakeAmount);
        assertEq(stakeToken.balanceOf(address(rainDrop)), stakeAmount);
        assertEq(rainDrop.stakerCounterstamp(user1), 0);
        vm.stopPrank();
    }
    
    function testStakeZeroAmount() public {
        vm.startPrank(user1);
        stakeToken.approve(address(rainDrop), 100e18);
        
        vm.expectRevert("Amount must be >0");
        rainDrop.stake(0);
        vm.stopPrank();
    }
    
    function testUnstake() public {
        uint256 stakeAmount = 100e18;
        uint256 unstakeAmount = 50e18;
        
        // First stake
        vm.startPrank(user1);
        stakeToken.approve(address(rainDrop), stakeAmount);
        rainDrop.stake(stakeAmount);
        
        vm.expectEmit(true, false, false, true);
        emit RainDrop.Unstake(user1, unstakeAmount);
        
        rainDrop.unstake(unstakeAmount);
        
        assertEq(rainDrop.balanceOf(user1), stakeAmount - unstakeAmount);
        assertEq(stakeToken.balanceOf(address(rainDrop)), stakeAmount - unstakeAmount);
        assertEq(stakeToken.balanceOf(user1), 1000e18 - stakeAmount + unstakeAmount);
        vm.stopPrank();
    }
    
    function testUnstakeZeroAmount() public {
        vm.startPrank(user1);
        vm.expectRevert("Amount must be >0");
        rainDrop.unstake(0);
        vm.stopPrank();
    }
    
    function testUnstakeInsufficientBalance() public {
        vm.startPrank(user1);
        vm.expectRevert(); // Just expect any revert since the error format varies by OpenZeppelin version
        rainDrop.unstake(100e18);
        vm.stopPrank();
    }
    
    function testTransfer() public {
        uint256 stakeAmount = 100e18;
        uint256 transferAmount = 30e18;
        
        // User1 stakes
        vm.startPrank(user1);
        stakeToken.approve(address(rainDrop), stakeAmount);
        rainDrop.stake(stakeAmount);
        vm.stopPrank();
        
        // Simulate a drop to increase counter
        vm.startPrank(user2);
        rewardToken.approve(address(rainDrop), 1000e18);
        uint256 futureTime = block.timestamp + 1000;
        uint256 dateMidnight = futureTime - (futureTime % 1 days);
        uint256 timeSeconds = futureTime - dateMidnight;
        rainDrop.drop(1000e18, address(rewardToken), dateMidnight, timeSeconds);
        vm.stopPrank();
        
        // Transfer from user1 to user2
        vm.startPrank(user1);
        vm.expectEmit(true, true, false, true);
        emit RainDrop.TransferE(user1, user2, transferAmount);
        
        rainDrop.transfer(user2, transferAmount);
        
        assertEq(rainDrop.balanceOf(user1), stakeAmount - transferAmount);
        assertEq(rainDrop.balanceOf(user2), transferAmount);
        assertEq(rainDrop.stakerCounterstamp(user2), 1); // Should be updated to current dropCounter
        vm.stopPrank();
    }
    
    function testDrop() public {
        uint256 stakeAmount = 100e18;
        uint256 dropAmount = 1000e18;
        
        // User1 stakes first
        vm.startPrank(user1);
        stakeToken.approve(address(rainDrop), stakeAmount);
        rainDrop.stake(stakeAmount);
        vm.stopPrank();
        
        // User2 makes a drop
        vm.startPrank(user2);
        rewardToken.approve(address(rainDrop), dropAmount);
        
        uint256 futureTime = block.timestamp + 1000;
        uint256 dateMidnight = futureTime - (futureTime % 1 days);
        uint256 timeSeconds = futureTime - dateMidnight;
        
        vm.expectEmit(true, false, false, true);
        emit RainDrop.DropE(user2, dropAmount, address(rewardToken), dateMidnight, timeSeconds);
        
        rainDrop.drop(dropAmount, address(rewardToken), dateMidnight, timeSeconds);
        
        (address token, uint256 amount, uint256 amountRemaining, uint256 balanceStaked, uint256 deadlineDateMidnight, uint256 deadlineTimeSeconds, address recoverer) = rainDrop.drops(0);
        
        assertEq(token, address(rewardToken));
        assertEq(balanceStaked, stakeAmount);
        assertEq(recoverer, user2);
        
        // Check fees were deducted
        (uint256 treasuryAmount, uint256 vaultCreatorAmount) = rainDrop.feeAmounts(dropAmount);
        uint256 expectedAmount = dropAmount - treasuryAmount - vaultCreatorAmount;
        assertEq(amount, expectedAmount);
        assertEq(amountRemaining, expectedAmount);
        
        vm.stopPrank();
    }
    
    function testDropInvalidAmount() public {
        vm.startPrank(user1);
        rewardToken.approve(address(rainDrop), 1000e18);
        
        vm.expectRevert("Amount must be >0");
        uint256 futureTime = block.timestamp + 1000;
        uint256 dateMidnight = futureTime - (futureTime % 1 days);
        uint256 timeSeconds = futureTime - dateMidnight;
        rainDrop.drop(0, address(rewardToken), dateMidnight, timeSeconds);
        vm.stopPrank();
    }
    
    function testDropInvalidDeadline() public {
        vm.startPrank(user1);
        rewardToken.approve(address(rainDrop), 1000e18);
        
        vm.expectRevert("Deadline must be in the future");
        rainDrop.drop(1000e18, address(rewardToken), block.timestamp, 0);
        vm.stopPrank();
    }
    
    function testClaim() public {
        uint256 stakeAmount = 100e18;
        uint256 dropAmount = 1000e18;
        
        // User1 stakes
        vm.startPrank(user1);
        stakeToken.approve(address(rainDrop), stakeAmount);
        rainDrop.stake(stakeAmount);
        vm.stopPrank();
        
        // User2 makes a drop
        vm.startPrank(user2);
        rewardToken.approve(address(rainDrop), dropAmount);
        uint256 futureTime = block.timestamp + 1000;
        uint256 dateMidnight = futureTime - (futureTime % 1 days);
        uint256 timeSeconds = futureTime - dateMidnight;
        rainDrop.drop(dropAmount, address(rewardToken), dateMidnight, timeSeconds);
        vm.stopPrank();
        
        // User1 claims
        vm.startPrank(user1);
        uint256 claimableAmount = rainDrop.claimable(0, user1);
        assertTrue(claimableAmount > 0);
        
        vm.expectEmit(true, false, false, true);
        emit RainDrop.Claim(user1, 0, claimableAmount);
        
        rainDrop.claim(0);
        
        assertTrue(rainDrop.hasClaimed(0, user1));
        assertEq(rewardToken.balanceOf(user1), 10000e18 + claimableAmount);
        vm.stopPrank();
    }
    
    function testClaimInvalidDropId() public {
        vm.startPrank(user1);
        vm.expectRevert("Invalid dropId");
        rainDrop.claim(999);
        vm.stopPrank();
    }
    
    function testClaimAlreadyClaimed() public {
        uint256 stakeAmount = 100e18;
        uint256 dropAmount = 1000e18;
        
        // Setup stake and drop
        vm.startPrank(user1);
        stakeToken.approve(address(rainDrop), stakeAmount);
        rainDrop.stake(stakeAmount);
        vm.stopPrank();
        
        vm.startPrank(user2);
        rewardToken.approve(address(rainDrop), dropAmount);
        uint256 futureTime = block.timestamp + 1000;
        uint256 dateMidnight = futureTime - (futureTime % 1 days);
        uint256 timeSeconds = futureTime - dateMidnight;
        rainDrop.drop(dropAmount, address(rewardToken), dateMidnight, timeSeconds);
        vm.stopPrank();
        
        // First claim
        vm.startPrank(user1);
        rainDrop.claim(0);
        
        // Second claim should fail
        vm.expectRevert("Already claimed this drop");
        rainDrop.claim(0);
        vm.stopPrank();
    }
    
    function testRecover() public {
        uint256 dropAmount = 1000e18;
        uint256 deadline = block.timestamp + 1000;
        
        // User1 makes a drop
        vm.startPrank(user1);
        rewardToken.approve(address(rainDrop), dropAmount);
        uint256 dateMidnight = deadline - (deadline % 1 days);
        uint256 timeSeconds = deadline - dateMidnight;
        rainDrop.drop(dropAmount, address(rewardToken), dateMidnight, timeSeconds);
        vm.stopPrank();
        
        // Fast forward past deadline
        vm.warp(deadline + 1);
        
        // User1 recovers
        vm.startPrank(user1);
        (, , uint256 amountRemaining, , , ,) = rainDrop.drops(0);
        
        vm.expectEmit(true, false, false, true);
        emit RainDrop.Recover(user1, 0, amountRemaining);
        
        rainDrop.recover(0);
        
        (, , uint256 newAmountRemaining, , , ,) = rainDrop.drops(0);
        assertEq(newAmountRemaining, 0);
        vm.stopPrank();
    }
    
    function testRecoverUnauthorized() public {
        uint256 dropAmount = 1000e18;
        uint256 deadline = block.timestamp + 1000;
        
        // User1 makes a drop
        vm.startPrank(user1);
        rewardToken.approve(address(rainDrop), dropAmount);
        uint256 dateMidnight = deadline - (deadline % 1 days);
        uint256 timeSeconds = deadline - dateMidnight;
        rainDrop.drop(dropAmount, address(rewardToken), dateMidnight, timeSeconds);
        vm.stopPrank();
        
        // Fast forward past deadline
        vm.warp(deadline + 1);
        
        // User2 tries to recover (should fail)
        vm.startPrank(user2);
        vm.expectRevert("Recoverer unauthorized");
        rainDrop.recover(0);
        vm.stopPrank();
    }
    
    function testRecoverBeforeDeadline() public {
        uint256 dropAmount = 1000e18;
        uint256 deadline = block.timestamp + 1000;
        
        // User1 makes a drop
        vm.startPrank(user1);
        rewardToken.approve(address(rainDrop), dropAmount);
        uint256 dateMidnight = deadline - (deadline % 1 days);
        uint256 timeSeconds = deadline - dateMidnight;
        rainDrop.drop(dropAmount, address(rewardToken), dateMidnight, timeSeconds);
        vm.stopPrank();
        
        // Try to recover before deadline
        vm.startPrank(user1);
        vm.expectRevert("Recovery only authorized after deadline");
        rainDrop.recover(0);
        vm.stopPrank();
    }
    
    function testClaimableCalculation() public {
        uint256 stakeAmount1 = 100e18;
        uint256 stakeAmount2 = 200e18;
        uint256 dropAmount = 1000e18;
        
        // User1 stakes 100, User2 stakes 200
        vm.startPrank(user1);
        stakeToken.approve(address(rainDrop), stakeAmount1);
        rainDrop.stake(stakeAmount1);
        vm.stopPrank();
        
        vm.startPrank(user2);
        stakeToken.approve(address(rainDrop), stakeAmount2);
        rainDrop.stake(stakeAmount2);
        vm.stopPrank();
        
        // User3 makes a drop
        vm.startPrank(user3);
        rewardToken.approve(address(rainDrop), dropAmount);
        uint256 futureTime = block.timestamp + 1000;
        uint256 dateMidnight = futureTime - (futureTime % 1 days);
        uint256 timeSeconds = futureTime - dateMidnight;
        rainDrop.drop(dropAmount, address(rewardToken), dateMidnight, timeSeconds);
        vm.stopPrank();
        
        // Calculate expected claimable amounts
        (uint256 treasuryAmount, uint256 vaultCreatorAmount) = rainDrop.feeAmounts(dropAmount);
        uint256 totalAfterFees = dropAmount - treasuryAmount - vaultCreatorAmount;
        uint256 totalStaked = stakeAmount1 + stakeAmount2;
        
        uint256 expectedClaimable1 = (totalAfterFees * stakeAmount1) / totalStaked;
        uint256 expectedClaimable2 = (totalAfterFees * stakeAmount2) / totalStaked;
        
        assertEq(rainDrop.claimable(0, user1), expectedClaimable1);
        assertEq(rainDrop.claimable(0, user2), expectedClaimable2);
        assertEq(rainDrop.claimable(0, user3), 0); // User3 didn't stake
    }
    
    function testFeeAmounts() public view {
        uint256 amount = 1000e18;
        (uint256 treasuryAmount, uint256 vaultCreatorAmount) = rainDrop.feeAmounts(amount);
        
        uint256 expectedTreasuryFee = divUp(amount * rainDrop.treasuryFee(), DENOMINATOR);
        uint256 expectedVaultCreatorFee = divUp(amount * VAULT_CREATOR_FEE, DENOMINATOR);
        
        assertEq(treasuryAmount, expectedTreasuryFee);
        assertEq(vaultCreatorAmount, expectedVaultCreatorFee);
    }
    
    // Helper functions
    function max(uint256 a, uint256 b) internal pure returns (uint256) {
        return (a > b) ? a : b;
    }
    
    function divUp(uint256 a, uint256 b) internal pure returns (uint256) {
        return (a + b - 1) / b;
    }
    
    function testDropSameTokenAsStaked() public {
        uint256 stakeAmount = 100e18;
        uint256 dropAmount = 50e18;
        
        // User1 stakes tokens
        vm.startPrank(user1);
        stakeToken.approve(address(rainDrop), stakeAmount);
        rainDrop.stake(stakeAmount);
        vm.stopPrank();
        
        // User1 drops the same token type as staked
        vm.startPrank(user1);
        stakeToken.mint(user1, dropAmount); // Mint more tokens for dropping
        stakeToken.approve(address(rainDrop), dropAmount);
        
        uint256 futureTime = block.timestamp + 1000;
        uint256 dateMidnight = futureTime - (futureTime % 1 days);
        uint256 timeSeconds = futureTime - dateMidnight;
        rainDrop.drop(dropAmount, address(stakeToken), dateMidnight, timeSeconds);
        vm.stopPrank();
        
        // Calculate expected claimable amount
        (uint256 treasuryAmount, uint256 vaultCreatorAmount) = rainDrop.feeAmounts(dropAmount);
        uint256 expectedClaimable = dropAmount - treasuryAmount - vaultCreatorAmount;
        
        // User1 should be able to claim the full amount after fees since they're the only staker
        uint256 claimableAmount = rainDrop.claimable(0, user1);
        assertEq(claimableAmount, expectedClaimable);
        
        // Actually claim and verify
        vm.startPrank(user1);
        uint256 balanceBefore = stakeToken.balanceOf(user1);
        rainDrop.claim(0);
        uint256 balanceAfter = stakeToken.balanceOf(user1);
        
        assertEq(balanceAfter - balanceBefore, expectedClaimable);
        vm.stopPrank();
    }

    function _stake(address user, uint256 amount) internal {
        vm.startPrank(user);
        stakeToken.approve(address(rainDrop), amount);
        rainDrop.stake(amount);
        vm.stopPrank();
    }

    function _drop(address dropper, uint256 amount) internal {
        uint256 futureTime = block.timestamp + 30 days;
        uint256 dateMidnight = futureTime - (futureTime % 1 days);
        vm.startPrank(dropper);
        rewardToken.approve(address(rainDrop), amount);
        rainDrop.drop(amount, address(rewardToken), dateMidnight, futureTime - dateMidnight);
        vm.stopPrank();
    }

    // Issue #5: a zero-amount transfer must not take away a staker's unclaimed drops.
    function testZeroAmountTransferDoesNotResetStamp() public {
        _stake(user1, 100e18);
        _stake(user2, 100e18);
        _drop(user3, 1000e18);

        uint256 claimable1 = rainDrop.claimable(0, user1);
        uint256 claimable2 = rainDrop.claimable(0, user2);
        assertGt(claimable1, 0);

        address attacker = makeAddr("attacker"); // holds no vault shares
        vm.startPrank(attacker);
        assertTrue(rainDrop.transfer(user1, 0));
        assertTrue(rainDrop.transferFrom(attacker, user2, 0));
        vm.stopPrank();

        assertEq(rainDrop.stakerCounterstamp(user1), 0);
        assertEq(rainDrop.stakerCounterstamp(user2), 0);
        assertEq(rainDrop.claimable(0, user1), claimable1);
        assertEq(rainDrop.claimable(0, user2), claimable2);

        vm.prank(user1);
        rainDrop.claim(0);
        vm.prank(user2);
        rainDrop.claim(0);
        assertEq(rewardToken.balanceOf(user1), 10000e18 + claimable1);
        assertEq(rewardToken.balanceOf(user2), 10000e18 + claimable2);
    }

    // Shares moved after a claim must still not be able to claim the same drop again.
    function testTransferredSharesCannotClaimSameDropTwice() public {
        address fresh1 = makeAddr("fresh1");
        address fresh2 = makeAddr("fresh2");
        _stake(user1, 100e18);
        _drop(user3, 1000e18);

        vm.startPrank(user1);
        rainDrop.claim(0);
        assertTrue(rainDrop.transfer(fresh1, 50e18));
        rainDrop.approve(user1, 50e18);
        assertTrue(rainDrop.transferFrom(user1, fresh2, 50e18));
        vm.stopPrank();

        assertEq(rainDrop.claimable(0, fresh1), 0);
        assertEq(rainDrop.claimable(0, fresh2), 0);
        vm.prank(fresh1);
        vm.expectRevert("Staker not eligible to claim this drop");
        rainDrop.claim(0);
        vm.prank(fresh2);
        vm.expectRevert("Staker not eligible to claim this drop");
        rainDrop.claim(0);
    }

    // Issue #5: a 1 wei transfer of vault shares must not take away a staker's unclaimed drops either.
    function testDustTransferDoesNotTakeAwayUnclaimedDrops() public {
        _stake(user1, 100e18);
        _stake(user2, 100e18);
        _drop(user3, 1000e18);
        uint256 claimable1 = rainDrop.claimable(0, user1);

        address attacker = makeAddr("attacker");
        stakeToken.mint(attacker, 1);
        _stake(attacker, 1);
        vm.prank(attacker);
        assertTrue(rainDrop.transfer(user1, 1));

        assertEq(rainDrop.claimable(0, user1), claimable1);
        vm.prank(user1);
        rainDrop.claim(0);
        assertEq(rewardToken.balanceOf(user1), 10000e18 + claimable1);
    }

    // A holder who receives shares that were already claimed with still gets only their own share.
    function testReceivedSharesDoNotIncreaseClaim() public {
        _stake(user1, 100e18);
        _stake(user2, 100e18);
        _drop(user3, 1000e18);
        uint256 claimable2 = rainDrop.claimable(0, user2);

        vm.startPrank(user1);
        rainDrop.claim(0);
        assertTrue(rainDrop.transfer(user2, 100e18));
        vm.stopPrank();

        assertEq(rainDrop.claimable(0, user2), claimable2);
        vm.prank(user2);
        rainDrop.claim(0);
        assertEq(rewardToken.balanceOf(user2), 10000e18 + claimable2);
    }
} 