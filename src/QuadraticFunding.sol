// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title QuadraticFunding
 * @author Dragon Bot Z
 * @notice Quadratic funding for public goods — the mechanism behind Gitcoin Grants
 * @dev Matching funds distributed based on √contributions, rewarding broad support
 *
 * Formula: Match = (Σ√contributions)² - Σcontributions
 * This means projects with many small contributors get more than projects with few whales
 */
contract QuadraticFunding {
    /*//////////////////////////////////////////////////////////////
                                STRUCTS
    //////////////////////////////////////////////////////////////*/

    struct Round {
        string name;
        uint256 matchingPool;       // Total matching funds
        uint256 startTime;
        uint256 endTime;
        uint256 projectCount;
        bool finalized;
        bool distributed;
    }

    struct Project {
        address payable recipient;
        string name;
        string description;
        uint256 contributionTotal;
        uint256 contributorCount;
        uint256 sqrtSum;            // Sum of sqrt(contributions) scaled by 1e9
        uint256 matchAmount;        // Calculated after round ends
        bool approved;
    }

    struct Contribution {
        uint256 amount;
        uint256 sqrtAmount;         // Scaled by 1e9
    }

    /*//////////////////////////////////////////////////////////////
                                EVENTS
    //////////////////////////////////////////////////////////////*/

    event RoundCreated(uint256 indexed roundId, string name, uint256 matchingPool, uint256 startTime, uint256 endTime);
    event MatchingPoolIncreased(uint256 indexed roundId, address indexed donor, uint256 amount);
    event ProjectRegistered(uint256 indexed roundId, uint256 indexed projectId, address recipient, string name);
    event ProjectApproved(uint256 indexed roundId, uint256 indexed projectId);
    event Contributed(uint256 indexed roundId, uint256 indexed projectId, address indexed contributor, uint256 amount);
    event RoundFinalized(uint256 indexed roundId, uint256 totalSqrtSumSquared);
    event FundsDistributed(uint256 indexed roundId, uint256 indexed projectId, uint256 contributions, uint256 matching);
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);

    /*//////////////////////////////////////////////////////////////
                                ERRORS
    //////////////////////////////////////////////////////////////*/

    error Unauthorized();
    error RoundNotActive();
    error RoundNotEnded();
    error RoundAlreadyFinalized();
    error RoundNotFinalized();
    error AlreadyDistributed();
    error ProjectNotApproved();
    error InvalidProject();
    error InvalidTimes();
    error ZeroAmount();
    error TransferFailed();

    /*//////////////////////////////////////////////////////////////
                                STORAGE
    //////////////////////////////////////////////////////////////*/

    address public owner;

    uint256 public roundCount;
    mapping(uint256 => Round) public rounds;
    mapping(uint256 => mapping(uint256 => Project)) public projects;
    mapping(uint256 => mapping(uint256 => mapping(address => Contribution))) public contributions;

    // Precision for sqrt calculations (1e9 for 9 decimal places)
    uint256 private constant SQRT_PRECISION = 1e9;

    /*//////////////////////////////////////////////////////////////
                              CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    constructor() {
        owner = msg.sender;
        emit OwnershipTransferred(address(0), msg.sender);
    }

    /*//////////////////////////////////////////////////////////////
                              MODIFIERS
    //////////////////////////////////////////////////////////////*/

    modifier onlyOwner() {
        if (msg.sender != owner) revert Unauthorized();
        _;
    }

    /*//////////////////////////////////////////////////////////////
                           ROUND MANAGEMENT
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Create a new funding round
     * @param name Round name
     * @param startTime When contributions open
     * @param endTime When contributions close
     */
    function createRound(
        string calldata name,
        uint256 startTime,
        uint256 endTime
    ) external payable onlyOwner returns (uint256 roundId) {
        if (startTime >= endTime) revert InvalidTimes();
        if (startTime < block.timestamp) revert InvalidTimes();

        roundId = roundCount++;

        rounds[roundId] = Round({
            name: name,
            matchingPool: msg.value,
            startTime: startTime,
            endTime: endTime,
            projectCount: 0,
            finalized: false,
            distributed: false
        });

        emit RoundCreated(roundId, name, msg.value, startTime, endTime);
    }

    /**
     * @notice Add to the matching pool for a round
     * @param roundId The round to fund
     */
    function fundMatchingPool(uint256 roundId) external payable {
        if (msg.value == 0) revert ZeroAmount();
        
        Round storage round = rounds[roundId];
        if (round.finalized) revert RoundAlreadyFinalized();

        round.matchingPool += msg.value;
        
        emit MatchingPoolIncreased(roundId, msg.sender, msg.value);
    }

    /*//////////////////////////////////////////////////////////////
                          PROJECT MANAGEMENT
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Register a project for funding
     * @param roundId Round to join
     * @param recipient Address to receive funds
     * @param name Project name
     * @param description Project description
     */
    function registerProject(
        uint256 roundId,
        address payable recipient,
        string calldata name,
        string calldata description
    ) external returns (uint256 projectId) {
        Round storage round = rounds[roundId];
        if (block.timestamp >= round.endTime) revert RoundNotActive();

        projectId = round.projectCount++;

        projects[roundId][projectId] = Project({
            recipient: recipient,
            name: name,
            description: description,
            contributionTotal: 0,
            contributorCount: 0,
            sqrtSum: 0,
            matchAmount: 0,
            approved: false
        });

        emit ProjectRegistered(roundId, projectId, recipient, name);
    }

    /**
     * @notice Approve a project to receive contributions
     * @param roundId Round ID
     * @param projectId Project to approve
     */
    function approveProject(uint256 roundId, uint256 projectId) external onlyOwner {
        Project storage project = projects[roundId][projectId];
        if (project.recipient == address(0)) revert InvalidProject();
        
        project.approved = true;
        emit ProjectApproved(roundId, projectId);
    }

    /**
     * @notice Batch approve multiple projects
     */
    function approveProjects(uint256 roundId, uint256[] calldata projectIds) external onlyOwner {
        for (uint256 i = 0; i < projectIds.length; i++) {
            Project storage project = projects[roundId][projectIds[i]];
            if (project.recipient == address(0)) revert InvalidProject();
            project.approved = true;
            emit ProjectApproved(roundId, projectIds[i]);
        }
    }

    /*//////////////////////////////////////////////////////////////
                            CONTRIBUTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Contribute to a project
     * @param roundId Round ID
     * @param projectId Project to support
     */
    function contribute(uint256 roundId, uint256 projectId) external payable {
        if (msg.value == 0) revert ZeroAmount();

        Round storage round = rounds[roundId];
        if (block.timestamp < round.startTime || block.timestamp >= round.endTime) {
            revert RoundNotActive();
        }

        Project storage project = projects[roundId][projectId];
        if (!project.approved) revert ProjectNotApproved();

        Contribution storage contrib = contributions[roundId][projectId][msg.sender];
        
        // Calculate sqrt of new total contribution
        uint256 oldSqrt = contrib.sqrtAmount;
        uint256 newTotal = contrib.amount + msg.value;
        uint256 newSqrt = sqrt(newTotal * SQRT_PRECISION * SQRT_PRECISION);

        // Update contributor's record
        contrib.amount = newTotal;
        contrib.sqrtAmount = newSqrt;

        // Update project totals
        if (oldSqrt == 0) {
            project.contributorCount++;
        }
        project.contributionTotal += msg.value;
        project.sqrtSum = project.sqrtSum - oldSqrt + newSqrt;

        emit Contributed(roundId, projectId, msg.sender, msg.value);
    }

    /**
     * @notice Contribute to multiple projects in one tx
     * @param roundId Round ID
     * @param projectIds Projects to support
     * @param amounts Amount for each project
     */
    function contributeBatch(
        uint256 roundId,
        uint256[] calldata projectIds,
        uint256[] calldata amounts
    ) external payable {
        require(projectIds.length == amounts.length, "Length mismatch");

        Round storage round = rounds[roundId];
        if (block.timestamp < round.startTime || block.timestamp >= round.endTime) {
            revert RoundNotActive();
        }

        uint256 totalSent;
        for (uint256 i = 0; i < projectIds.length; i++) {
            if (amounts[i] == 0) continue;

            Project storage project = projects[roundId][projectIds[i]];
            if (!project.approved) revert ProjectNotApproved();

            Contribution storage contrib = contributions[roundId][projectIds[i]][msg.sender];

            uint256 oldSqrt = contrib.sqrtAmount;
            uint256 newTotal = contrib.amount + amounts[i];
            uint256 newSqrt = sqrt(newTotal * SQRT_PRECISION * SQRT_PRECISION);

            contrib.amount = newTotal;
            contrib.sqrtAmount = newSqrt;

            if (oldSqrt == 0) {
                project.contributorCount++;
            }
            project.contributionTotal += amounts[i];
            project.sqrtSum = project.sqrtSum - oldSqrt + newSqrt;

            totalSent += amounts[i];
            emit Contributed(roundId, projectIds[i], msg.sender, amounts[i]);
        }

        require(msg.value == totalSent, "Value mismatch");
    }

    /*//////////////////////////////////////////////////////////////
                        FINALIZATION & DISTRIBUTION
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Finalize a round and calculate matching amounts
     * @dev Calculates (sqrtSum)² for each project as their QF weight
     * @param roundId Round to finalize
     */
    function finalizeRound(uint256 roundId) external onlyOwner {
        Round storage round = rounds[roundId];
        if (block.timestamp < round.endTime) revert RoundNotEnded();
        if (round.finalized) revert RoundAlreadyFinalized();

        // Calculate total QF weight (sum of sqrtSum² for all projects)
        uint256 totalQfWeight;
        for (uint256 i = 0; i < round.projectCount; i++) {
            Project storage project = projects[roundId][i];
            if (project.approved && project.sqrtSum > 0) {
                // (sqrtSum)² / SQRT_PRECISION² gives us the QF weight
                uint256 qfWeight = (project.sqrtSum * project.sqrtSum) / (SQRT_PRECISION * SQRT_PRECISION);
                totalQfWeight += qfWeight;
            }
        }

        // Calculate matching amount for each project
        if (totalQfWeight > 0) {
            for (uint256 i = 0; i < round.projectCount; i++) {
                Project storage project = projects[roundId][i];
                if (project.approved && project.sqrtSum > 0) {
                    uint256 qfWeight = (project.sqrtSum * project.sqrtSum) / (SQRT_PRECISION * SQRT_PRECISION);
                    // match = matchingPool * (projectQfWeight / totalQfWeight)
                    project.matchAmount = (round.matchingPool * qfWeight) / totalQfWeight;
                }
            }
        }

        round.finalized = true;
        emit RoundFinalized(roundId, totalQfWeight);
    }

    /**
     * @notice Distribute funds to all projects in a round
     * @param roundId Finalized round to distribute
     */
    function distributeAll(uint256 roundId) external {
        Round storage round = rounds[roundId];
        if (!round.finalized) revert RoundNotFinalized();
        if (round.distributed) revert AlreadyDistributed();

        round.distributed = true;

        for (uint256 i = 0; i < round.projectCount; i++) {
            Project storage project = projects[roundId][i];
            if (!project.approved) continue;

            uint256 total = project.contributionTotal + project.matchAmount;
            if (total > 0) {
                (bool success,) = project.recipient.call{value: total}("");
                if (!success) revert TransferFailed();

                emit FundsDistributed(roundId, i, project.contributionTotal, project.matchAmount);
            }
        }
    }

    /**
     * @notice Distribute funds to a single project (in case distributeAll hits gas limit)
     * @param roundId Finalized round
     * @param projectId Project to pay
     */
    function distributeProject(uint256 roundId, uint256 projectId) external {
        Round storage round = rounds[roundId];
        if (!round.finalized) revert RoundNotFinalized();

        Project storage project = projects[roundId][projectId];
        if (!project.approved) revert ProjectNotApproved();

        uint256 total = project.contributionTotal + project.matchAmount;
        require(total > 0, "Nothing to distribute");

        // Zero out to prevent re-entrancy
        project.contributionTotal = 0;
        project.matchAmount = 0;

        (bool success,) = project.recipient.call{value: total}("");
        if (!success) revert TransferFailed();

        emit FundsDistributed(roundId, projectId, total, 0);
    }

    /*//////////////////////////////////////////////////////////////
                              VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Get round info
     */
    function getRound(uint256 roundId) external view returns (Round memory) {
        return rounds[roundId];
    }

    /**
     * @notice Get project info
     */
    function getProject(uint256 roundId, uint256 projectId) external view returns (Project memory) {
        return projects[roundId][projectId];
    }

    /**
     * @notice Get a contributor's contribution to a project
     */
    function getContribution(
        uint256 roundId,
        uint256 projectId,
        address contributor
    ) external view returns (uint256 amount, uint256 sqrtAmount) {
        Contribution storage c = contributions[roundId][projectId][contributor];
        return (c.amount, c.sqrtAmount);
    }

    /**
     * @notice Preview matching amount for a project (before finalization)
     * @dev This is an estimate — actual amounts depend on all contributions
     */
    function previewMatching(uint256 roundId, uint256 projectId) external view returns (uint256) {
        Round storage round = rounds[roundId];
        Project storage project = projects[roundId][projectId];

        if (project.sqrtSum == 0) return 0;

        // Calculate total QF weight
        uint256 totalQfWeight;
        for (uint256 i = 0; i < round.projectCount; i++) {
            Project storage p = projects[roundId][i];
            if (p.approved && p.sqrtSum > 0) {
                totalQfWeight += (p.sqrtSum * p.sqrtSum) / (SQRT_PRECISION * SQRT_PRECISION);
            }
        }

        if (totalQfWeight == 0) return 0;

        uint256 projectWeight = (project.sqrtSum * project.sqrtSum) / (SQRT_PRECISION * SQRT_PRECISION);
        return (round.matchingPool * projectWeight) / totalQfWeight;
    }

    /*//////////////////////////////////////////////////////////////
                                ADMIN
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Transfer ownership
     */
    function transferOwnership(address newOwner) external onlyOwner {
        emit OwnershipTransferred(owner, newOwner);
        owner = newOwner;
    }

    /**
     * @notice Emergency withdraw (only if something goes wrong)
     */
    function emergencyWithdraw() external onlyOwner {
        (bool success,) = owner.call{value: address(this).balance}("");
        if (!success) revert TransferFailed();
    }

    /*//////////////////////////////////////////////////////////////
                             INTERNAL
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Integer square root using Babylonian method
     * @dev From Solady/Solmate
     */
    function sqrt(uint256 x) internal pure returns (uint256 z) {
        assembly {
            // Start with z = 1
            z := 1

            // y = x
            let y := x

            // Check if x >= 2^128, if so start with z = 2^64
            if iszero(lt(y, 0x100000000000000000000000000000000)) {
                y := shr(128, y)
                z := shl(64, z)
            }
            if iszero(lt(y, 0x10000000000000000)) {
                y := shr(64, y)
                z := shl(32, z)
            }
            if iszero(lt(y, 0x100000000)) {
                y := shr(32, y)
                z := shl(16, z)
            }
            if iszero(lt(y, 0x10000)) {
                y := shr(16, y)
                z := shl(8, z)
            }
            if iszero(lt(y, 0x100)) {
                y := shr(8, y)
                z := shl(4, z)
            }
            if iszero(lt(y, 0x10)) {
                y := shr(4, y)
                z := shl(2, z)
            }
            if iszero(lt(y, 0x4)) {
                z := shl(1, z)
            }

            // Babylonian method iterations
            z := shr(1, add(z, div(x, z)))
            z := shr(1, add(z, div(x, z)))
            z := shr(1, add(z, div(x, z)))
            z := shr(1, add(z, div(x, z)))
            z := shr(1, add(z, div(x, z)))
            z := shr(1, add(z, div(x, z)))
            z := shr(1, add(z, div(x, z)))

            // Round down
            if lt(div(x, z), z) {
                z := div(x, z)
            }
        }
    }
}
