// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test, console2} from "forge-std/Test.sol";
import {QuadraticFunding} from "../src/QuadraticFunding.sol";

contract QuadraticFundingTest is Test {
    QuadraticFunding public qf;

    address owner = address(this);
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address carol = makeAddr("carol");
    address dave = makeAddr("dave");
    
    address projectA = makeAddr("projectA");
    address projectB = makeAddr("projectB");
    address projectC = makeAddr("projectC");

    uint256 constant MATCHING_POOL = 100 ether;

    function setUp() public {
        qf = new QuadraticFunding();
        
        // Fund test accounts
        vm.deal(alice, 100 ether);
        vm.deal(bob, 100 ether);
        vm.deal(carol, 100 ether);
        vm.deal(dave, 100 ether);
    }

    /*//////////////////////////////////////////////////////////////
                              ROUND TESTS
    //////////////////////////////////////////////////////////////*/

    function test_CreateRound() public {
        uint256 start = block.timestamp + 1 hours;
        uint256 end = start + 7 days;

        uint256 roundId = qf.createRound{value: MATCHING_POOL}(
            "Grant Round 1",
            start,
            end
        );

        assertEq(roundId, 0);
        
        QuadraticFunding.Round memory round = qf.getRound(roundId);
        assertEq(round.name, "Grant Round 1");
        assertEq(round.matchingPool, MATCHING_POOL);
        assertEq(round.startTime, start);
        assertEq(round.endTime, end);
        assertFalse(round.finalized);
    }

    function test_FundMatchingPool() public {
        uint256 roundId = _createRound();
        
        vm.deal(alice, 50 ether);
        vm.prank(alice);
        qf.fundMatchingPool{value: 50 ether}(roundId);

        QuadraticFunding.Round memory round = qf.getRound(roundId);
        assertEq(round.matchingPool, MATCHING_POOL + 50 ether);
    }

    function test_RevertFundAfterFinalized() public {
        uint256 roundId = _createRoundAndFinalize();

        vm.deal(address(this), 1 ether);
        vm.expectRevert(QuadraticFunding.RoundAlreadyFinalized.selector);
        qf.fundMatchingPool{value: 1 ether}(roundId);
    }

    /*//////////////////////////////////////////////////////////////
                            PROJECT TESTS
    //////////////////////////////////////////////////////////////*/

    function test_RegisterProject() public {
        uint256 roundId = _createRound();

        uint256 projectId = qf.registerProject(
            roundId,
            payable(projectA),
            "Project A",
            "Building cool stuff"
        );

        assertEq(projectId, 0);

        QuadraticFunding.Project memory project = qf.getProject(roundId, projectId);
        assertEq(project.recipient, projectA);
        assertEq(project.name, "Project A");
        assertFalse(project.approved);
    }

    function test_ApproveProject() public {
        uint256 roundId = _createRound();
        uint256 projectId = qf.registerProject(roundId, payable(projectA), "A", "");
        
        qf.approveProject(roundId, projectId);

        QuadraticFunding.Project memory project = qf.getProject(roundId, projectId);
        assertTrue(project.approved);
    }

    function test_ApproveMultipleProjects() public {
        uint256 roundId = _createRound();
        qf.registerProject(roundId, payable(projectA), "A", "");
        qf.registerProject(roundId, payable(projectB), "B", "");
        qf.registerProject(roundId, payable(projectC), "C", "");

        uint256[] memory ids = new uint256[](3);
        ids[0] = 0;
        ids[1] = 1;
        ids[2] = 2;

        qf.approveProjects(roundId, ids);

        assertTrue(qf.getProject(roundId, 0).approved);
        assertTrue(qf.getProject(roundId, 1).approved);
        assertTrue(qf.getProject(roundId, 2).approved);
    }

    /*//////////////////////////////////////////////////////////////
                          CONTRIBUTION TESTS
    //////////////////////////////////////////////////////////////*/

    function test_Contribute() public {
        uint256 roundId = _createRoundWithProject();

        vm.warp(block.timestamp + 2 hours); // Move to active period

        vm.prank(alice);
        qf.contribute{value: 1 ether}(roundId, 0);

        QuadraticFunding.Project memory project = qf.getProject(roundId, 0);
        assertEq(project.contributionTotal, 1 ether);
        assertEq(project.contributorCount, 1);
        assertGt(project.sqrtSum, 0);
    }

    function test_MultipleContributions() public {
        uint256 roundId = _createRoundWithProject();
        vm.warp(block.timestamp + 2 hours);

        // Alice contributes 1 ether
        vm.prank(alice);
        qf.contribute{value: 1 ether}(roundId, 0);

        // Alice contributes again (should update sqrt, not add new contributor)
        vm.prank(alice);
        qf.contribute{value: 3 ether}(roundId, 0);

        QuadraticFunding.Project memory project = qf.getProject(roundId, 0);
        assertEq(project.contributionTotal, 4 ether);
        assertEq(project.contributorCount, 1); // Still just 1 contributor
        
        // sqrt(4 ether) = 2e9 (scaled)
        (uint256 amount, uint256 sqrtAmount) = qf.getContribution(roundId, 0, alice);
        assertEq(amount, 4 ether);
        assertEq(sqrtAmount, 2e18); // sqrt(4e18 * 1e18) = 2e18
    }

    function test_ContributeBatch() public {
        uint256 roundId = _createRound();
        qf.registerProject(roundId, payable(projectA), "A", "");
        qf.registerProject(roundId, payable(projectB), "B", "");
        
        uint256[] memory ids = new uint256[](2);
        ids[0] = 0;
        ids[1] = 1;
        qf.approveProjects(roundId, ids);

        vm.warp(block.timestamp + 2 hours);

        uint256[] memory amounts = new uint256[](2);
        amounts[0] = 1 ether;
        amounts[1] = 2 ether;

        vm.prank(alice);
        qf.contributeBatch{value: 3 ether}(roundId, ids, amounts);

        assertEq(qf.getProject(roundId, 0).contributionTotal, 1 ether);
        assertEq(qf.getProject(roundId, 1).contributionTotal, 2 ether);
    }

    function test_RevertContributeToUnapproved() public {
        uint256 roundId = _createRound();
        qf.registerProject(roundId, payable(projectA), "A", "");
        // Not approved!

        vm.warp(block.timestamp + 2 hours);

        vm.expectRevert(QuadraticFunding.ProjectNotApproved.selector);
        vm.prank(alice);
        qf.contribute{value: 1 ether}(roundId, 0);
    }

    function test_RevertContributeBeforeStart() public {
        uint256 roundId = _createRoundWithProject();
        // Don't warp - still before start

        vm.expectRevert(QuadraticFunding.RoundNotActive.selector);
        vm.prank(alice);
        qf.contribute{value: 1 ether}(roundId, 0);
    }

    function test_RevertContributeAfterEnd() public {
        uint256 roundId = _createRoundWithProject();
        vm.warp(block.timestamp + 10 days); // Past end

        vm.expectRevert(QuadraticFunding.RoundNotActive.selector);
        vm.prank(alice);
        qf.contribute{value: 1 ether}(roundId, 0);
    }

    /*//////////////////////////////////////////////////////////////
                      QUADRATIC FUNDING MATH TESTS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Demonstrates the power of quadratic funding
     * Project A: 4 contributors @ 1 ETH each = 4 ETH contributions
     * Project B: 1 contributor @ 4 ETH = 4 ETH contributions
     *
     * With linear matching, both get equal match.
     * With QF:
     *   A: (√1 + √1 + √1 + √1)² = 16 weight
     *   B: (√4)² = 4 weight
     *   
     * Project A gets 4x the matching despite equal contributions!
     */
    function test_QuadraticFundingMath() public {
        uint256 roundId = _createRoundWithTwoProjects();
        vm.warp(block.timestamp + 2 hours);

        // Project A: 4 contributors @ 1 ETH
        vm.prank(alice);
        qf.contribute{value: 1 ether}(roundId, 0);
        vm.prank(bob);
        qf.contribute{value: 1 ether}(roundId, 0);
        vm.prank(carol);
        qf.contribute{value: 1 ether}(roundId, 0);
        vm.prank(dave);
        qf.contribute{value: 1 ether}(roundId, 0);

        // Project B: 1 contributor @ 4 ETH
        vm.prank(alice);
        qf.contribute{value: 4 ether}(roundId, 1);

        // Finalize round
        vm.warp(block.timestamp + 8 days);
        qf.finalizeRound(roundId);

        QuadraticFunding.Project memory pA = qf.getProject(roundId, 0);
        QuadraticFunding.Project memory pB = qf.getProject(roundId, 1);

        // Both received same contributions
        assertEq(pA.contributionTotal, 4 ether);
        assertEq(pB.contributionTotal, 4 ether);

        // But A gets 4x the matching!
        // A's weight: (4 * 1e9)² = 16e18
        // B's weight: (2e9)² = 4e18
        // Total: 20e18
        // A's match: 100 * 16/20 = 80 ETH
        // B's match: 100 * 4/20 = 20 ETH
        assertEq(pA.matchAmount, 80 ether);
        assertEq(pB.matchAmount, 20 ether);

        console2.log("Project A (4 contributors @ 1 ETH):");
        console2.log("  Contributions:", pA.contributionTotal / 1e18, "ETH");
        console2.log("  Match amount:", pA.matchAmount / 1e18, "ETH");
        console2.log("  Total:", (pA.contributionTotal + pA.matchAmount) / 1e18, "ETH");

        console2.log("Project B (1 contributor @ 4 ETH):");
        console2.log("  Contributions:", pB.contributionTotal / 1e18, "ETH");
        console2.log("  Match amount:", pB.matchAmount / 1e18, "ETH");
        console2.log("  Total:", (pB.contributionTotal + pB.matchAmount) / 1e18, "ETH");
    }

    /**
     * @notice Test with varying contribution amounts
     */
    function test_QuadraticFundingVariedAmounts() public {
        uint256 roundId = _createRoundWithTwoProjects();
        vm.warp(block.timestamp + 2 hours);

        // Project A: 10 contributors @ 0.1 ETH = 1 ETH total
        for (uint256 i = 0; i < 10; i++) {
            address contributor = makeAddr(string(abi.encodePacked("c", i)));
            vm.deal(contributor, 1 ether);
            vm.prank(contributor);
            qf.contribute{value: 0.1 ether}(roundId, 0);
        }

        // Project B: 1 whale @ 1 ETH
        vm.prank(alice);
        qf.contribute{value: 1 ether}(roundId, 1);

        vm.warp(block.timestamp + 8 days);
        qf.finalizeRound(roundId);

        QuadraticFunding.Project memory pA = qf.getProject(roundId, 0);
        QuadraticFunding.Project memory pB = qf.getProject(roundId, 1);

        // A: (10 * √0.1)² ≈ (10 * 0.316)² ≈ 10 weight
        // B: (√1)² = 1 weight
        // A gets ~90.9% of matching pool!
        
        console2.log("Project A (10 x 0.1 ETH = 1 ETH):");
        console2.log("  Match:", pA.matchAmount / 1e18, "ETH");
        
        console2.log("Project B (1 x 1 ETH):");
        console2.log("  Match:", pB.matchAmount / 1e18, "ETH");

        // Project A should get significantly more matching
        assertGt(pA.matchAmount, pB.matchAmount * 8); // At least 8x more
    }

    /*//////////////////////////////////////////////////////////////
                          DISTRIBUTION TESTS
    //////////////////////////////////////////////////////////////*/

    function test_DistributeAll() public {
        uint256 roundId = _createRoundWithTwoProjects();
        vm.warp(block.timestamp + 2 hours);

        vm.prank(alice);
        qf.contribute{value: 1 ether}(roundId, 0);
        
        vm.prank(bob);
        qf.contribute{value: 2 ether}(roundId, 1);

        vm.warp(block.timestamp + 8 days);
        qf.finalizeRound(roundId);

        uint256 balanceA = projectA.balance;
        uint256 balanceB = projectB.balance;

        qf.distributeAll(roundId);

        // Projects received their contributions + matching
        assertGt(projectA.balance, balanceA);
        assertGt(projectB.balance, balanceB);

        // Contract should be empty (or nearly empty due to rounding)
        assertLe(address(qf).balance, 1 wei);
    }

    function test_DistributeSingleProject() public {
        uint256 roundId = _createRoundWithProject();
        vm.warp(block.timestamp + 2 hours);

        vm.prank(alice);
        qf.contribute{value: 5 ether}(roundId, 0);

        vm.warp(block.timestamp + 8 days);
        qf.finalizeRound(roundId);

        uint256 balanceBefore = projectA.balance;
        qf.distributeProject(roundId, 0);

        // Project received 5 ETH contributions + 100 ETH matching (only project)
        assertEq(projectA.balance - balanceBefore, 105 ether);
    }

    function test_RevertDistributeBeforeFinalize() public {
        uint256 roundId = _createRoundWithProject();
        
        vm.expectRevert(QuadraticFunding.RoundNotFinalized.selector);
        qf.distributeAll(roundId);
    }

    function test_RevertDoubleDistribute() public {
        uint256 roundId = _createRoundWithProject();
        vm.warp(block.timestamp + 2 hours);

        vm.prank(alice);
        qf.contribute{value: 1 ether}(roundId, 0);

        vm.warp(block.timestamp + 8 days);
        qf.finalizeRound(roundId);
        qf.distributeAll(roundId);

        vm.expectRevert(QuadraticFunding.AlreadyDistributed.selector);
        qf.distributeAll(roundId);
    }

    /*//////////////////////////////////////////////////////////////
                            PREVIEW TESTS
    //////////////////////////////////////////////////////////////*/

    function test_PreviewMatching() public {
        uint256 roundId = _createRoundWithProject();
        vm.warp(block.timestamp + 2 hours);

        vm.prank(alice);
        qf.contribute{value: 4 ether}(roundId, 0);

        // Preview before finalization
        uint256 preview = qf.previewMatching(roundId, 0);
        
        // Only project, should get full matching pool
        assertEq(preview, MATCHING_POOL);
    }

    /*//////////////////////////////////////////////////////////////
                            ADMIN TESTS
    //////////////////////////////////////////////////////////////*/

    function test_TransferOwnership() public {
        qf.transferOwnership(alice);
        assertEq(qf.owner(), alice);
    }

    function test_RevertNonOwnerCreateRound() public {
        vm.prank(alice);
        vm.expectRevert(QuadraticFunding.Unauthorized.selector);
        qf.createRound("Test", block.timestamp + 1, block.timestamp + 2);
    }

    function test_EmergencyWithdraw() public {
        uint256 roundId = _createRoundWithProject();
        vm.warp(block.timestamp + 2 hours);

        vm.prank(alice);
        qf.contribute{value: 10 ether}(roundId, 0);

        uint256 balanceBefore = owner.balance;
        qf.emergencyWithdraw();
        
        assertEq(owner.balance - balanceBefore, MATCHING_POOL + 10 ether);
    }

    /*//////////////////////////////////////////////////////////////
                              FUZZ TESTS
    //////////////////////////////////////////////////////////////*/

    function testFuzz_ContributionUpdatesCorrectly(uint96 amount1, uint96 amount2) public {
        vm.assume(amount1 > 0 && amount1 < 100 ether);
        vm.assume(amount2 > 0 && amount2 < 100 ether);

        uint256 roundId = _createRoundWithProject();
        vm.warp(block.timestamp + 2 hours);

        vm.deal(alice, uint256(amount1) + uint256(amount2));
        
        vm.prank(alice);
        qf.contribute{value: amount1}(roundId, 0);

        vm.prank(alice);
        qf.contribute{value: amount2}(roundId, 0);

        QuadraticFunding.Project memory p = qf.getProject(roundId, 0);
        assertEq(p.contributionTotal, uint256(amount1) + uint256(amount2));
        assertEq(p.contributorCount, 1);
    }

    /*//////////////////////////////////////////////////////////////
                              HELPERS
    //////////////////////////////////////////////////////////////*/

    function _createRound() internal returns (uint256) {
        vm.deal(address(this), MATCHING_POOL);
        return qf.createRound{value: MATCHING_POOL}(
            "Test Round",
            block.timestamp + 1 hours,
            block.timestamp + 8 days
        );
    }

    function _createRoundWithProject() internal returns (uint256 roundId) {
        roundId = _createRound();
        qf.registerProject(roundId, payable(projectA), "Project A", "Test project");
        qf.approveProject(roundId, 0);
    }

    function _createRoundWithTwoProjects() internal returns (uint256 roundId) {
        roundId = _createRound();
        qf.registerProject(roundId, payable(projectA), "Project A", "");
        qf.registerProject(roundId, payable(projectB), "Project B", "");
        
        uint256[] memory ids = new uint256[](2);
        ids[0] = 0;
        ids[1] = 1;
        qf.approveProjects(roundId, ids);
    }

    function _createRoundAndFinalize() internal returns (uint256 roundId) {
        roundId = _createRoundWithProject();
        vm.warp(block.timestamp + 8 days);
        qf.finalizeRound(roundId);
    }

    receive() external payable {}
}
