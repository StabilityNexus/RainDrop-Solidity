// SPDX-License-Identifier: AEL
pragma solidity ^0.8.28;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {SafeCast} from "@openzeppelin/contracts/utils/math/SafeCast.sol";
import {Checkpoints} from "@openzeppelin/contracts/utils/structs/Checkpoints.sol";

contract RainDrop is ERC20 {
    using SafeERC20 for IERC20;
    using Checkpoints for Checkpoints.Trace208;

    IERC20 public immutable coin; // the token that users stake
    address public immutable vaultCreator;
    address public immutable treasury = 0xcE42288EDeE20b90d35ad33E41142A660a3A8Dd6;

    uint256 public immutable vaultCreatorFee; // Numerator for fee that is sent to the vault creator
    uint256 public immutable treasuryFee; // Numerator for fee that is sent to the treasury
    uint256 public constant DENOMINATOR = 100000;

    event Stake(address indexed staker, uint256 amount);
    event Unstake(address indexed unstaker, uint256 amount);
    event TransferE(address indexed from, address indexed to, uint256 amount);
    event DropE(address indexed dropper, uint256 amount, address token, uint256 deadlineDateMidnight, uint256 deadlineTimeSeconds);
    event Claim(address indexed claimer, uint256 dropId, uint256 amount);
    event Recover(address indexed recoverer, uint256 dropId, uint256 amount);

    struct Drop {
        address token; 
        uint256 amount; 
        uint256 amountRemaining; // amount that has not been claimed yet
        uint256 balanceStaked; // total amount of coin staked at the moment of the drop
        uint256 deadlineDateMidnight; // timestamp of the block after which recovering the Drop is allowed
        uint256 deadlineTimeSeconds; // seconds since midnight (0..86399)
        address recoverer; // address that is allowed to recover the drop after the deadline
    }

    uint256 public dropCounter = 0;
    mapping(uint256 => Drop) public drops;
    mapping(address => uint256) public stakerCounterstamp; // records the dropCounter at the moment when the staker staked. Informational only: claims use balanceAtDrop.
    mapping(address => Checkpoints.Trace208) private _balanceCheckpoints; // each holder's balance history, keyed by dropCounter
    mapping(uint256 => mapping(address => bool)) public hasClaimed;

    constructor(
        string memory name,
        string memory symbol,
        address _coin,
        address _vaultCreator,
        uint256 _vaultCreatorFee,
        uint256 _treasuryFee
    ) ERC20(name, symbol) {
        coin = IERC20(_coin); vaultCreator = _vaultCreator;
        vaultCreatorFee = _vaultCreatorFee; treasuryFee = max(max(_treasuryFee, 300), divUp(_vaultCreatorFee, 10)); // treasuryFee is max of 0.3%, 10% of other fees or _treasuryFee
    }

    function stake(uint256 amount) external {
        require(amount > 0, "Amount must be >0");
        coin.safeTransferFrom(msg.sender, address(this), amount);
        _mint(msg.sender, amount);
        stakerCounterstamp[msg.sender] = dropCounter;
        emit Stake(msg.sender, amount);
    }

    function unstake(uint256 amount) external {
        require(amount > 0, "Amount must be >0");
        _burn(msg.sender, amount);
        coin.safeTransfer(msg.sender, amount);
        emit Unstake(msg.sender, amount);
    }

    function transfer(address to, uint256 amount) public override returns (bool) {
        if (amount > 0) stakerCounterstamp[to] = dropCounter;
        bool success = super.transfer(to, amount);
        emit TransferE(msg.sender, to, amount);
        return success;
    }

    function transferFrom(address from, address to, uint256 amount) public override returns (bool) {
        if (amount > 0) stakerCounterstamp[to] = dropCounter;
        bool success = super.transferFrom(from, to, amount);
        emit TransferE(msg.sender, to, amount);
        return success;
    }

    function claim(uint256 dropId) external {
        require(dropId < dropCounter, "Invalid dropId");
        uint256 balance = balanceAtDrop(dropId, msg.sender);
        require(balance > 0, "Staker not eligible to claim this drop");
        require(!hasClaimed[dropId][msg.sender], "Already claimed this drop");
        
        Drop storage d = drops[dropId];
        uint256 amount = (d.amount * balance) / d.balanceStaked;
        d.amountRemaining -= amount;
        hasClaimed[dropId][msg.sender] = true;
        
        IERC20(d.token).transfer(msg.sender, amount);
        emit Claim(msg.sender, dropId, amount);
    }

    function drop(uint256 amount, address token, uint256 deadlineDateMidnight, uint256 deadlineTimeSeconds) external {
        require(amount > 0, "Amount must be >0");
        require(deadlineTimeSeconds < 86400, "Invalid time");
        uint256 dateMidnight = deadlineDateMidnight - (deadlineDateMidnight % 1 days);
        uint256 deadline = dateMidnight + deadlineTimeSeconds;
        require(deadline > block.timestamp, "Deadline must be in the future");

        uint256 stakedBalance = totalSupply(); // Use totalSupply() which represents actual staked tokens
        IERC20(token).safeTransferFrom(msg.sender, address(this), amount);
        (uint256 treasuryAmount, uint256 vaultCreatorAmount) = feeAmounts(amount);
        uint256 amountAfterFees = amount - treasuryAmount - vaultCreatorAmount;
        IERC20(token).safeTransfer(treasury, treasuryAmount);
        IERC20(token).safeTransfer(vaultCreator, vaultCreatorAmount);

        drops[dropCounter] = Drop(token, amountAfterFees, amountAfterFees, stakedBalance, deadlineDateMidnight, deadlineTimeSeconds, msg.sender);
        dropCounter++;
        emit DropE(msg.sender, amount, token, deadlineDateMidnight, deadlineTimeSeconds);
    }

    function recover(uint256 dropId) external {
        require(dropId < dropCounter, "Invalid dropId");
        Drop storage d = drops[dropId];
        require(d.recoverer == msg.sender, "Recoverer unauthorized");
        uint256 deadline = d.deadlineDateMidnight + d.deadlineTimeSeconds;
        require(block.timestamp > deadline, "Recovery only authorized after deadline");
        uint256 amount = d.amountRemaining;
        d.amountRemaining = 0;
        IERC20(d.token).safeTransfer(msg.sender, amount);
        emit Recover(msg.sender, dropId, amount);
    }

    function claimable(uint256 dropId, address user) external view returns (uint256) {
        if (dropId >= dropCounter || hasClaimed[dropId][user]) {
            return 0;
        }
        Drop storage d = drops[dropId];
        uint256 userBalance = balanceAtDrop(dropId, user);
        if (userBalance == 0 || d.balanceStaked == 0) return 0;
        uint256 amount = (d.amount * userBalance) / d.balanceStaked;
        return amount > d.amountRemaining ? d.amountRemaining : amount;
    }

    /// @notice Balance `user` held when drop `dropId` was made.
    function balanceAtDrop(uint256 dropId, address user) public view returns (uint256) {
        return _balanceCheckpoints[user].upperLookupRecent(SafeCast.toUint48(dropId));
    }

    /// @dev Records each balance change under the current dropCounter, so a drop only counts balances held before it.
    function _update(address from, address to, uint256 value) internal override {
        super._update(from, to, value);
        uint48 key = SafeCast.toUint48(dropCounter);
        if (from != address(0)) _balanceCheckpoints[from].push(key, SafeCast.toUint208(balanceOf(from)));
        if (to != address(0)) _balanceCheckpoints[to].push(key, SafeCast.toUint208(balanceOf(to)));
    }

    function feeAmounts(uint256 amount) public view returns (uint256 treasuryAmount, uint256 vaultCreatorAmount) {
        uint256 totalFee = _feeAmount(amount, treasuryFee + vaultCreatorFee);
        treasuryAmount = _feeAmount(amount, treasuryFee);
        vaultCreatorAmount = totalFee - treasuryAmount;
    }

    function _feeAmount(uint256 amount, uint256 feeNumerator) internal pure returns (uint256) {
        return divUp((amount * feeNumerator), DENOMINATOR);
    }

    function divUp(uint256 a, uint256 b) internal pure returns (uint256) { return (a + b - 1) / b; } // Rounding up division. (For example, `divUp(5, 2) = 3`.)
    function max(uint256 a, uint256 b) internal pure returns (uint256) { return (a > b) ? a : b; }
}
