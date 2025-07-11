// SPDX-License-Identifier: AEL
pragma solidity ^0.8.19;

import "forge-std/Test.sol";
import "../src/RaindropFactory.sol";
import "../src/Raindrop.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract MockERC20 is ERC20 {
    constructor(string memory name, string memory symbol) ERC20(name, symbol) {}
    
    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract RainDropFactoryTest is Test {
    RainDropFactory public factory;
    MockERC20 public token1;
    MockERC20 public token2;
    
    address public owner = makeAddr("owner");
    address public creator1 = makeAddr("creator1");
    address public creator2 = makeAddr("creator2");
    address public user1 = makeAddr("user1");
    address public user2 = makeAddr("user2");
    
    function setUp() public {
        // Deploy factory
        factory = new RainDropFactory(owner);
        
        // Deploy mock tokens
        token1 = new MockERC20("Token1", "TK1");
        token2 = new MockERC20("Token2", "TK2");
    }
    
    function testConstructor() public view {
        assertEq(factory.owner(), owner);
        assertEq(factory.vaultId(), 0);
    }
    
    function testCreateVault() public {
        vm.startPrank(creator1);
        
        vm.expectEmit(false, true, true, true);
        emit RainDropFactory.VaultCreated(address(0), creator1, address(token1));
        
        address vaultAddress = factory.createVault(
            "Test Vault",
            "TV",
            address(token1),
            creator1,
            1000,
            300
        );
        
        // Verify vault was created
        assertTrue(vaultAddress != address(0));
        assertTrue(factory.isValidVault(vaultAddress));
        assertEq(factory.vaultId(), 1);
        
        // Verify vault struct
        (address storedVaultAddress, string memory name, address coin, string memory symbol) = factory.vaults(1);
        assertEq(storedVaultAddress, vaultAddress);
        assertEq(name, "Test Vault");
        assertEq(coin, address(token1));
        assertEq(symbol, "TV");
        
        // Verify creator mappings
        address[] memory creatorVaults = factory.getVaults(creator1);
        assertEq(creatorVaults.length, 1);
        assertEq(creatorVaults[0], vaultAddress);
        assertEq(factory.creatorVaultCount(creator1), 1);
        
        vm.stopPrank();
    }
    
    function testCreateMultipleVaults() public {
        vm.startPrank(creator1);
        
        address vault1 = factory.createVault("Vault 1", "V1", address(token1), creator1, 1000, 300);
        address vault2 = factory.createVault("Vault 2", "V2", address(token2), creator1, 1500, 400);
        
        assertEq(factory.vaultId(), 2);
        assertEq(factory.creatorVaultCount(creator1), 2);
        
        address[] memory creatorVaults = factory.getVaults(creator1);
        assertEq(creatorVaults.length, 2);
        assertEq(creatorVaults[0], vault1);
        assertEq(creatorVaults[1], vault2);
        
        vm.stopPrank();
    }
    
    function testAddInteraction() public {
        // Create a vault first
        vm.startPrank(creator1);
        address vaultAddress = factory.createVault("Test Vault", "TV", address(token1), creator1, 1000, 300);
        vm.stopPrank();
        
        // Add interaction from the vault itself
        vm.startPrank(vaultAddress);
        
        vm.expectEmit(true, true, false, false);
        emit RainDropFactory.UserVaultInteracted(user1, vaultAddress);
        
        factory.addInteraction(user1, vaultAddress);
        
        assertTrue(factory.hasUserInteracted(user1, vaultAddress));
        
        uint256 historyLength = factory.getUserVaultHistoryLength(user1);
        assertEq(historyLength, 1);
        if (historyLength > 0) {
            address[] memory userHistory = factory.getUserVaultHistorySlice(user1, 0, historyLength - 1);
            assertEq(userHistory[0], vaultAddress);
        }
        
        vm.stopPrank();
    }
    
    function testAddInteractionFromUser() public {
        // Create a vault first
        vm.startPrank(creator1);
        address vaultAddress = factory.createVault("Test Vault", "TV", address(token1), creator1, 1000, 300);
        vm.stopPrank();
        
        // Add interaction from the user themselves
        vm.startPrank(user1);
        factory.addInteraction(user1, vaultAddress);
        
        assertTrue(factory.hasUserInteracted(user1, vaultAddress));
        vm.stopPrank();
    }
    
    function testAddInteractionUnauthorized() public {
        // Create a vault first
        vm.startPrank(creator1);
        address vaultAddress = factory.createVault("Test Vault", "TV", address(token1), creator1, 1000, 300);
        vm.stopPrank();
        
        // Try to add interaction from unauthorized address
        vm.startPrank(user2);
        vm.expectRevert(RainDropFactory.RainDropFactory_UnauthorizedInteraction.selector);
        factory.addInteraction(user1, vaultAddress);
        vm.stopPrank();
    }
    
    function testAddInteractionInvalidVault() public {
        vm.startPrank(user1);
        vm.expectRevert(RainDropFactory.RainDropFactory_InvalidVault.selector);
        factory.addInteraction(user1, makeAddr("fakeVault"));
        vm.stopPrank();
    }
    
    function testAddInteractionDuplicate() public {
        // Create a vault first
        vm.startPrank(creator1);
        address vaultAddress = factory.createVault("Test Vault", "TV", address(token1), creator1, 1000, 300);
        vm.stopPrank();
        
        // Add interaction twice
        vm.startPrank(user1);
        factory.addInteraction(user1, vaultAddress);
        factory.addInteraction(user1, vaultAddress); // Should not add duplicate
        
        uint256 historyLength = factory.getUserVaultHistoryLength(user1);
        assertEq(historyLength, 1); // Should still be 1
        vm.stopPrank();
    }
    
    function testRemoveInteraction() public {
        // Create a vault and add interaction
        vm.startPrank(creator1);
        address vaultAddress = factory.createVault("Test Vault", "TV", address(token1), creator1, 1000, 300);
        vm.stopPrank();
        
        vm.startPrank(user1);
        factory.addInteraction(user1, vaultAddress);
        
        // Remove interaction
        vm.expectEmit(true, true, false, false);
        emit RainDropFactory.UserVaultInteractionRemoved(user1, vaultAddress);
        
        factory.removeInteraction(vaultAddress);
        
        assertFalse(factory.hasUserInteracted(user1, vaultAddress));
        
        uint256 historyLength = factory.getUserVaultHistoryLength(user1);
        assertEq(historyLength, 0);
        
        vm.stopPrank();
    }
    
    function testRemoveInteractionInvalidVault() public {
        vm.startPrank(user1);
        vm.expectRevert(RainDropFactory.RainDropFactory_InvalidVault.selector);
        factory.removeInteraction(makeAddr("fakeVault"));
        vm.stopPrank();
    }
    
    function testRemoveInteractionNotInteracted() public {
        // Create a vault but don't add interaction
        vm.startPrank(creator1);
        address vaultAddress = factory.createVault("Test Vault", "TV", address(token1), creator1, 1000, 300);
        vm.stopPrank();
        
        // Try to remove interaction that doesn't exist
        vm.startPrank(user1);
        factory.removeInteraction(vaultAddress); // Should not revert, just do nothing
        
        assertFalse(factory.hasUserInteracted(user1, vaultAddress));
        vm.stopPrank();
    }
    
    function testGetCreatorVaultsSlice() public {
        vm.startPrank(creator1);
        
        address vault1 = factory.createVault("Vault 1", "V1", address(token1), creator1, 1000, 300);
        address vault2 = factory.createVault("Vault 2", "V2", address(token1), creator1, 1000, 300);
        address vault3 = factory.createVault("Vault 3", "V3", address(token1), creator1, 1000, 300);
        
        // Test valid slice
        address[] memory slice = factory.getCreatorVaultsSlice(creator1, 0, 1);
        assertEq(slice.length, 2);
        assertEq(slice[0], vault1);
        assertEq(slice[1], vault2);
        
        // Test single element slice
        address[] memory singleSlice = factory.getCreatorVaultsSlice(creator1, 2, 2);
        assertEq(singleSlice.length, 1);
        assertEq(singleSlice[0], vault3);
        
        // Test end beyond array length
        address[] memory fullSlice = factory.getCreatorVaultsSlice(creator1, 0, 10);
        assertEq(fullSlice.length, 3);
        
        vm.stopPrank();
    }
    
    function testGetCreatorVaultsSliceEmpty() public {
        address[] memory slice = factory.getCreatorVaultsSlice(creator1, 0, 0);
        assertEq(slice.length, 0); // Should return empty array when no vaults exist
    }
    
    function testGetCreatorVaultsSliceInvalidIndices() public {
        vm.startPrank(creator1);
        factory.createVault("Vault 1", "V1", address(token1), creator1, 1000, 300);
        
        vm.expectRevert(RainDropFactory.RainDropFactory_InvalidIndex.selector);
        factory.getCreatorVaultsSlice(creator1, 2, 1); // start > end
        vm.stopPrank();
    }
    
    function testGetUserVaultHistorySlice() public {
        // Create vaults
        vm.startPrank(creator1);
        address vault1 = factory.createVault("Vault 1", "V1", address(token1), creator1, 1000, 300);
        address vault2 = factory.createVault("Vault 2", "V2", address(token1), creator1, 1000, 300);
        address vault3 = factory.createVault("Vault 3", "V3", address(token1), creator1, 1000, 300);
        vm.stopPrank();
        
        // Add interactions
        vm.startPrank(user1);
        factory.addInteraction(user1, vault1);
        factory.addInteraction(user1, vault2);
        factory.addInteraction(user1, vault3);
        
        // Test slice
        address[] memory slice = factory.getUserVaultHistorySlice(user1, 0, 1);
        assertEq(slice.length, 2);
        assertEq(slice[0], vault1);
        assertEq(slice[1], vault2);
        
        vm.stopPrank();
    }
    
    function testGetVaultsSlice() public {
        vm.startPrank(creator1);
        
        address vault1 = factory.createVault("Vault 1", "V1", address(token1), creator1, 1000, 300);
        address vault2 = factory.createVault("Vault 2", "V2", address(token1), creator1, 1000, 300);
        address vault3 = factory.createVault("Vault 3", "V3", address(token1), creator1, 1000, 300);
        
        // Test slice (note: vaultId starts at 1)
        RainDropFactory.Vault[] memory slice = factory.getVaultsSlice(1, 2);
        assertEq(slice.length, 2);
        assertEq(slice[0].vaultAddress, vault1);
        assertEq(slice[1].vaultAddress, vault2);
        
        // Test end beyond vaultId
        RainDropFactory.Vault[] memory fullSlice = factory.getVaultsSlice(1, 10);
        assertEq(fullSlice.length, 3);
        
        vm.stopPrank();
    }
    
    function testGetVaultById() public {
        vm.startPrank(creator1);
        
        address vaultAddress = factory.createVault("Test Vault", "TV", address(token1), creator1, 1000, 300);
        
        RainDropFactory.Vault memory vault = factory.getVaultById(1);
        assertEq(vault.vaultAddress, vaultAddress);
        assertEq(vault.name, "Test Vault");
        assertEq(vault.coin, address(token1));
        assertEq(vault.symbol, "TV");
        
        vm.stopPrank();
    }
    
    function testGetVaultByIdInvalid() public {
        vm.expectRevert(RainDropFactory.RainDropFactory_InvalidIndex.selector);
        factory.getVaultById(999);
    }
    
    function testMultipleUsersInteractions() public {
        // Create vaults
        vm.startPrank(creator1);
        address vault1 = factory.createVault("Vault 1", "V1", address(token1), creator1, 1000, 300);
        address vault2 = factory.createVault("Vault 2", "V2", address(token1), creator1, 1000, 300);
        vm.stopPrank();
        
        // User1 interacts with vault1
        vm.startPrank(user1);
        factory.addInteraction(user1, vault1);
        vm.stopPrank();
        
        // User2 interacts with both vaults
        vm.startPrank(user2);
        factory.addInteraction(user2, vault1);
        factory.addInteraction(user2, vault2);
        vm.stopPrank();
        
        // Verify interactions
        assertTrue(factory.hasUserInteracted(user1, vault1));
        assertFalse(factory.hasUserInteracted(user1, vault2));
        
        assertTrue(factory.hasUserInteracted(user2, vault1));
        assertTrue(factory.hasUserInteracted(user2, vault2));
        
        // Verify history lengths
        assertEq(factory.getUserVaultHistoryLength(user1), 1);
        assertEq(factory.getUserVaultHistoryLength(user2), 2);
    }
    
    function testRemoveInteractionFromMiddle() public {
        // Create vaults
        vm.startPrank(creator1);
        address vault1 = factory.createVault("Vault 1", "V1", address(token1), creator1, 1000, 300);
        address vault2 = factory.createVault("Vault 2", "V2", address(token1), creator1, 1000, 300);
        address vault3 = factory.createVault("Vault 3", "V3", address(token1), creator1, 1000, 300);
        vm.stopPrank();
        
        // User interacts with all vaults
        vm.startPrank(user1);
        factory.addInteraction(user1, vault1);
        factory.addInteraction(user1, vault2);
        factory.addInteraction(user1, vault3);
        
        // Remove middle interaction
        factory.removeInteraction(vault2);
        
        // Verify removal
        assertFalse(factory.hasUserInteracted(user1, vault2));
        
        uint256 historyLength = factory.getUserVaultHistoryLength(user1);
        assertEq(historyLength, 2);
        
        // The order might change due to swap-and-pop removal
        if (historyLength > 0) {
            address[] memory userHistory = factory.getUserVaultHistorySlice(user1, 0, historyLength - 1);
            bool hasVault1 = false;
            bool hasVault3 = false;
            for (uint i = 0; i < userHistory.length; i++) {
                if (userHistory[i] == vault1) hasVault1 = true;
                if (userHistory[i] == vault3) hasVault3 = true;
            }
            assertTrue(hasVault1);
            assertTrue(hasVault3);
        }
        
        vm.stopPrank();
    }
} 