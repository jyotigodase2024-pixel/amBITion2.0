// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/security/ReentrancyGuard.sol";

contract DAOTreasury is Ownable, ReentrancyGuard {
    struct Proposal {
        uint256 id;
        address proposer;
        string title;
        string description;
        uint256 amount;
        address recipient;
        uint256 deadline;
        uint256 yesVotes;
        uint256 noVotes;
        bool executed;
        bool cancelled;
    }

    struct Member {
        address memberAddress;
        uint256 votingPower;
        bool isActive;
        uint256 joinDate;
    }

    mapping(uint256 => Proposal) public proposals;
    mapping(address => Member) public members;
    mapping(address => mapping(uint256 => bool)) public hasVoted;
    mapping(address => uint256) public memberShares;
    
    uint256 public proposalCount;
    uint256 public totalShares;
    uint256 public constant VOTING_DURATION = 7 days;
    uint256 public constant QUORUM_PERCENTAGE = 30; // 30%
    uint256 public constant MAJORITY_PERCENTAGE = 51; // 51%

    event MemberAdded(address indexed member, uint256 votingPower);
    event MemberRemoved(address indexed member);
    event ProposalCreated(uint256 indexed proposalId, address indexed proposer, string title, uint256 amount);
    event VoteCast(address indexed voter, uint256 indexed proposalId, bool support, uint256 votingPower);
    event ProposalExecuted(uint256 indexed proposalId, bool passed);
    event ProposalCancelled(uint256 indexed proposalId);
    event FundsWithdrawn(address indexed recipient, uint256 amount);

    modifier onlyMember() {
        require(members[msg.sender].isActive, "Not a DAO member");
        _;
    }

    modifier onlyProposer(uint256 proposalId) {
        require(proposals[proposalId].proposer == msg.sender, "Not the proposer");
        _;
    }

    constructor() Ownable(msg.sender) {
        members[msg.sender] = Member({
            memberAddress: msg.sender,
            votingPower: 100,
            isActive: true,
            joinDate: block.timestamp
        });
        memberShares[msg.sender] = 100;
        totalShares = 100;
    }

    receive() external payable {}

    function addMember(address newMember, uint256 votingPower) external onlyOwner {
        require(newMember != address(0), "Invalid member address");
        require(!members[newMember].isActive, "Member already exists");
        require(votingPower > 0, "Voting power must be greater than 0");

        members[newMember] = Member({
            memberAddress: newMember,
            votingPower: votingPower,
            isActive: true,
            joinDate: block.timestamp
        });
        memberShares[newMember] = votingPower;
        totalShares += votingPower;

        emit MemberAdded(newMember, votingPower);
    }

    function removeMember(address member) external onlyOwner {
        require(members[member].isActive, "Member does not exist");
        require(member != owner(), "Cannot remove owner");

        members[member].isActive = false;
        totalShares -= memberShares[member];
        memberShares[member] = 0;

        emit MemberRemoved(member);
    }

    function createProposal(
        string memory title,
        string memory description,
        uint256 amount,
        address recipient
    ) external onlyMember returns (uint256) {
        require(amount > 0, "Amount must be greater than 0");
        require(recipient != address(0), "Invalid recipient");
        require(address(this).balance >= amount, "Insufficient treasury funds");

        proposalCount++;
        proposals[proposalCount] = Proposal({
            id: proposalCount,
            proposer: msg.sender,
            title: title,
            description: description,
            amount: amount,
            recipient: recipient,
            deadline: block.timestamp + VOTING_DURATION,
            yesVotes: 0,
            noVotes: 0,
            executed: false,
            cancelled: false
        });

        emit ProposalCreated(proposalCount, msg.sender, title, amount);
        return proposalCount;
    }

    function vote(uint256 proposalId, bool support) external onlyMember {
        Proposal storage proposal = proposals[proposalId];
        require(proposal.id > 0, "Proposal does not exist");
        require(block.timestamp <= proposal.deadline, "Voting period ended");
        require(!proposal.executed, "Proposal already executed");
        require(!proposal.cancelled, "Proposal cancelled");
        require(!hasVoted[msg.sender][proposalId], "Already voted");

        hasVoted[msg.sender][proposalId] = true;

        if (support) {
            proposal.yesVotes += members[msg.sender].votingPower;
        } else {
            proposal.noVotes += members[msg.sender].votingPower;
        }

        emit VoteCast(msg.sender, proposalId, support, members[msg.sender].votingPower);
    }

    function executeProposal(uint256 proposalId) external onlyProposer(proposalId) nonReentrant {
        Proposal storage proposal = proposals[proposalId];
        require(block.timestamp > proposal.deadline, "Voting period not ended");
        require(!proposal.executed, "Already executed");
        require(!proposal.cancelled, "Proposal cancelled");

        proposal.executed = true;

        uint256 totalVotes = proposal.yesVotes + proposal.noVotes;
        uint256 quorumRequired = (totalShares * QUORUM_PERCENTAGE) / 100;
        uint256 majorityRequired = (totalVotes * MAJORITY_PERCENTAGE) / 100;

        bool passed = totalVotes >= quorumRequired && proposal.yesVotes >= majorityRequired;

        if (passed) {
            payable(proposal.recipient).transfer(proposal.amount);
            emit FundsWithdrawn(proposal.recipient, proposal.amount);
        }

        emit ProposalExecuted(proposalId, passed);
    }

    function cancelProposal(uint256 proposalId) external onlyProposer(proposalId) {
        Proposal storage proposal = proposals[proposalId];
        require(!proposal.executed, "Already executed");
        require(!proposal.cancelled, "Already cancelled");

        proposal.cancelled = true;
        emit ProposalCancelled(proposalId);
    }

    function getProposal(uint256 proposalId) external view returns (
        uint256 id,
        address proposer,
        string memory title,
        string memory description,
        uint256 amount,
        address recipient,
        uint256 deadline,
        uint256 yesVotes,
        uint256 noVotes,
        bool executed,
        bool cancelled
    ) {
        Proposal storage proposal = proposals[proposalId];
        return (
            proposal.id,
            proposal.proposer,
            proposal.title,
            proposal.description,
            proposal.amount,
            proposal.recipient,
            proposal.deadline,
            proposal.yesVotes,
            proposal.noVotes,
            proposal.executed,
            proposal.cancelled
        );
    }

    function getMember(address member) external view returns (
        address memberAddress,
        uint256 votingPower,
        bool isActive,
        uint256 joinDate
    ) {
        Member storage m = members[member];
        return (
            m.memberAddress,
            m.votingPower,
            m.isActive,
            m.joinDate
        );
    }

    function getTreasuryBalance() external view returns (uint256) {
        return address(this).balance;
    }

    function getTotalShares() external view returns (uint256) {
        return totalShares;
    }

    function getProposalCount() external view returns (uint256) {
        return proposalCount;
    }

    function deposit() external payable {
        require(msg.value > 0, "Amount must be greater than 0");
    }
}
