// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {BaseRouterTest, RouterModules} from "test/router/integrations/BaseRouterTest.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract RouterModuleRewardFetcherMultiMerkleStashFork is BaseRouterTest {
    function setUp() public override {
        vm.createSelectFork("mainnet", 23_689_151);
        super.setUp();
    }

    function test_fork_rewardsFromMultiMerkleStash() external {
        address account = 0x21777106355Ba506A31FF7984c0aE5C924deB77f;
        vm.label({account: account, newLabel: "account"});

        address distributor = 0x03E34b085C52985F6a5D27243F20C84bDdc01Db4;
        vm.label({account: distributor, newLabel: "distributor"});

        address token = 0xD1b5651E55D4CeeD36251c61c50C889B36F6abB5;
        vm.label({account: token, newLabel: "Reward"});

        bytes32[] memory merkleProof = new bytes32[](10);
        merkleProof[0] = 0x40f1dddb9d8bf554352e656c202e3cd21635ecaedf102ad04a75385a33c4cf92;
        merkleProof[1] = 0x16a4e70043b5771c4d007fe8d47a7dff322aaa8c61a7bdfb913a4bca3a6ef18f;
        merkleProof[2] = 0x5a4042d7675b2a9f0378c97fae87ff9203ae355642cfa9261532e11872bec547;
        merkleProof[3] = 0x7d3fcab162f03da49a9e57cf1537a545025af188c4588f7f8b6bb4dcb2645aa2;
        merkleProof[4] = 0x802c9f7c406edb7f7ae7f96a62070ca2bef695146f10b0a2fcafab58b055b903;
        merkleProof[5] = 0xbfad243eded8f2a55091ab20d819b00314f6e3ab14afe4e4dc7f7d0d3668aaa7;
        merkleProof[6] = 0x4495df78313fbf5894c18f57f86b1117377ecc94019805e0fab768eb8f13294e;
        merkleProof[7] = 0xb6b8d6bbcb9a9104ee9c8befb50e9f2b30bb97abd481d9508802d282745935ee;
        merkleProof[8] = 0x3918da5c3d4e8d5f81d8bf2fe15a6a5f6e61ab31a382adf4d8ff58f77b91c4e4;
        merkleProof[9] = 0x1b7f1135c184c5a4c23526885f1c0ac08b31c99d73b09b8680911cd6c669c78e;

        uint256 index = 194;
        uint256 amount = 16646144838718359096674;
        uint256 expectedBalance = IERC20(token).balanceOf(account) + amount;

        bytes memory dataRewardFetcherModule = _craftModuleCall(
            RouterIdentifierMapping.REWARDS_FETCHER,
            abi.encodeWithSelector(
                bytes4(keccak256("claim(address,address,uint256,address,uint256,bytes32[])")),
                distributor,
                token,
                index,
                account,
                amount,
                merkleProof
            )
        );
        bytes[] memory calls = _craftRouterCall(dataRewardFetcherModule);

        vm.prank(account);
        router.execute(calls);

        assertEq(IERC20(token).balanceOf(account), expectedBalance);
    }

    function test_fork_batchRewardsFromMultiMerkleStash() external {
        address account = 0x21777106355Ba506A31FF7984c0aE5C924deB77f;
        vm.label({account: account, newLabel: "account"});

        address[] memory distributors = new address[](1);
        distributors[0] = 0x03E34b085C52985F6a5D27243F20C84bDdc01Db4;
        vm.label({account: distributors[0], newLabel: "distributor"});

        address[] memory expectedRewards = new address[](4);
        expectedRewards[0] = 0xD1b5651E55D4CeeD36251c61c50C889B36F6abB5;
        expectedRewards[1] = 0xF24d8651578a55b0C119B9910759a351A3458895;
        expectedRewards[2] = 0x5Ea630e00D6eE438d3deA1556A110359ACdc10A9;
        expectedRewards[3] = 0xe19d1c837B8A1C83A56cD9165b2c0256D39653aD;

        uint256[] memory beforeBalances = new uint256[](4);
        for (uint256 i; i < expectedRewards.length; i++) {
            beforeBalances[i] = IERC20(expectedRewards[i]).balanceOf(account);
            vm.label({account: expectedRewards[i], newLabel: string.concat("Reward0", vm.toString(i))});
        }

        RouterModules.RewardsFetcher.MultiMerkleStashClaimParams[] memory claimParams =
            new RouterModules.RewardsFetcher.MultiMerkleStashClaimParams[](4);

        claimParams[0] = RouterModules.RewardsFetcher
            .MultiMerkleStashClaimParams({
                token: 0xD1b5651E55D4CeeD36251c61c50C889B36F6abB5,
                index: 194,
                amount: 16646144838718359096674,
                merkleProof: new bytes32[](10)
            });
        claimParams[0].merkleProof[0] = 0x40f1dddb9d8bf554352e656c202e3cd21635ecaedf102ad04a75385a33c4cf92;
        claimParams[0].merkleProof[1] = 0x16a4e70043b5771c4d007fe8d47a7dff322aaa8c61a7bdfb913a4bca3a6ef18f;
        claimParams[0].merkleProof[2] = 0x5a4042d7675b2a9f0378c97fae87ff9203ae355642cfa9261532e11872bec547;
        claimParams[0].merkleProof[3] = 0x7d3fcab162f03da49a9e57cf1537a545025af188c4588f7f8b6bb4dcb2645aa2;
        claimParams[0].merkleProof[4] = 0x802c9f7c406edb7f7ae7f96a62070ca2bef695146f10b0a2fcafab58b055b903;
        claimParams[0].merkleProof[5] = 0xbfad243eded8f2a55091ab20d819b00314f6e3ab14afe4e4dc7f7d0d3668aaa7;
        claimParams[0].merkleProof[6] = 0x4495df78313fbf5894c18f57f86b1117377ecc94019805e0fab768eb8f13294e;
        claimParams[0].merkleProof[7] = 0xb6b8d6bbcb9a9104ee9c8befb50e9f2b30bb97abd481d9508802d282745935ee;
        claimParams[0].merkleProof[8] = 0x3918da5c3d4e8d5f81d8bf2fe15a6a5f6e61ab31a382adf4d8ff58f77b91c4e4;
        claimParams[0].merkleProof[9] = 0x1b7f1135c184c5a4c23526885f1c0ac08b31c99d73b09b8680911cd6c669c78e;

        claimParams[1] = RouterModules.RewardsFetcher
            .MultiMerkleStashClaimParams({
                token: 0xF24d8651578a55b0C119B9910759a351A3458895,
                index: 26,
                amount: 194969150324517045192,
                merkleProof: new bytes32[](7)
            });
        claimParams[1].merkleProof[0] = 0x3cbb0bcd39e1b742b8b300c504322c256635c946db3034e7cf4d83e0890abdc8;
        claimParams[1].merkleProof[1] = 0x2297ed36699e93067d8fd74fc770976aeeb96a7cfb80d4bfa3e2b2c98b3878d6;
        claimParams[1].merkleProof[2] = 0xc8e0a87b3dd896be46aa57c125fae6d6353cc495d1af55e8aeb8dc706f79562f;
        claimParams[1].merkleProof[3] = 0xdfa0dfb96e4bca1722ca2b0aff63deb67263fcee7bc1d5aba507ff8ae4207f29;
        claimParams[1].merkleProof[4] = 0x5c5adf0e9846f4ef0f28eacecc2ed200170db22fe190acdef8ed03fa6c83b924;
        claimParams[1].merkleProof[5] = 0xaf68a05ab77f0647e612b9f595282ac04f4e072e1284b7c1af3126628962c47d;
        claimParams[1].merkleProof[6] = 0x9c234d1a7c3621bfe88b8eb3fd6412ca01e121ff11c2ea966c646b65558ee9b0;

        claimParams[2] = RouterModules.RewardsFetcher
            .MultiMerkleStashClaimParams({
                token: 0x5Ea630e00D6eE438d3deA1556A110359ACdc10A9,
                index: 10,
                amount: 1278027353406914244260,
                merkleProof: new bytes32[](8)
            });
        claimParams[2].merkleProof[0] = 0xaadb6d3cf63cf40ad272a6f121a87ad6a55e9e57ee278a5d44d6edcad7ed4993;
        claimParams[2].merkleProof[1] = 0x2ca415907a7a0d877839004cebb1c9524f0671d36503d32538c94634c583a408;
        claimParams[2].merkleProof[2] = 0x9080a9ad60b117d33d5c47fd376a9a812275ed70b1f4c419560e0b9e2efd0eaa;
        claimParams[2].merkleProof[3] = 0x6275aa7e7b3716300f55d34973ba427e0d52ecd4af6f56bc7fb2274f098ae279;
        claimParams[2].merkleProof[4] = 0x09cce45504f93f8fe54a0927694b606294333b83bc07231984795b81414ab2f5;
        claimParams[2].merkleProof[5] = 0x21ed5f58306090d64abb964be5deab55a92a0536a144d8467dcddadb95b165e6;
        claimParams[2].merkleProof[6] = 0x328067c6a14e67117b1e0179623ebd9973fae80a9b5fbc10632096beac2dc4e7;
        claimParams[2].merkleProof[7] = 0x984afc0b00bb9576122f93c0bb0265ed14564eb72b44bf89dd2187760e1e0e4f;

        claimParams[3] = RouterModules.RewardsFetcher
            .MultiMerkleStashClaimParams({
                token: 0xe19d1c837B8A1C83A56cD9165b2c0256D39653aD,
                index: 8,
                amount: 39975093152302420663,
                merkleProof: new bytes32[](6)
            });
        claimParams[3].merkleProof[0] = 0xecd7f173ad3e62f578cf80a6a67151dd568e112f6b001bd62e08c4c6f24d645b;
        claimParams[3].merkleProof[1] = 0xb80322b4d0b77c0c74b615d711e9f84c1e1fee630e73e500af33431ed9cfc1bc;
        claimParams[3].merkleProof[2] = 0xb46473dd2f2ea0f383318cc5c57aacd7749d2036aac7174a5b388af78236bda2;
        claimParams[3].merkleProof[3] = 0x5f6f029b97aca30626a26dfc4669e66dc677402f2434aaecc18bc63fece9e523;
        claimParams[3].merkleProof[4] = 0x4d7ed8eee5a8ed9ef8761e8754f098ca083d0946f0ff7cfb144b17155d0ad517;
        claimParams[3].merkleProof[5] = 0x96f29c0c339c019c9f95587507f9eb188b3e6fd2358caba6e1d05185508261a8;

        RouterModules.RewardsFetcher.MultiMerkleStashClaimData[] memory claimData =
            new RouterModules.RewardsFetcher.MultiMerkleStashClaimData[](1);
        claimData[0] =
            RouterModules.RewardsFetcher.MultiMerkleStashClaimData({account: account, claimParams: claimParams});

        bytes memory dataRewardFetcherModule = _craftModuleCall(
            RouterIdentifierMapping.REWARDS_FETCHER,
            abi.encodeWithSelector(
                bytes4(keccak256("claims(address[],(address,(address,uint256,uint256,bytes32[])[])[])")),
                distributors,
                claimData
            )
        );
        bytes[] memory calls = _craftRouterCall(dataRewardFetcherModule);

        vm.prank(account);
        router.execute(calls);

        for (uint256 i; i < expectedRewards.length; i++) {
            assertGt(IERC20(expectedRewards[i]).balanceOf(account), beforeBalances[i]);
        }
    }
}

contract RouterModuleRewardFetcherUniversalRewardsDistributorFork is BaseRouterTest {
    function setUp() public override {
        vm.createSelectFork("mainnet", 21_019_645);
        super.setUp();
    }

    function test_fork_rewardsFromUniversalRewardsDistributor() external {
        address account = 0xC1aa82499Da8d37383F1E6d95De417ecF7514e7C;
        vm.label({account: account, newLabel: "account"});

        address distributor = 0x80fb103d6E4C48A4170eB5c37944aD15F116a401;
        vm.label({account: distributor, newLabel: "distributor"});

        address token = 0x8207c1FfC5B6804F6024322CcF34F29c3541Ae26;
        vm.label({account: token, newLabel: "Reward"});

        bytes32[] memory merkleProof = new bytes32[](1);
        merkleProof[0] = 0x0f794598743a8d9ab330e402cdce6a1f91207a7acdc05e528866effad6424046;

        uint256 claimable = 61929168039217831392307;
        uint256 expectedBalance = IERC20(token).balanceOf(account) + claimable;

        bytes memory dataRewardFetcherModule = _craftModuleCall(
            RouterIdentifierMapping.REWARDS_FETCHER,
            abi.encodeWithSelector(
                bytes4(keccak256("claim(address,address,address,uint256,bytes32[])")),
                distributor,
                account,
                token,
                claimable,
                merkleProof
            )
        );
        bytes[] memory calls = _craftRouterCall(dataRewardFetcherModule);

        vm.prank(account);
        router.execute(calls);

        assertEq(IERC20(token).balanceOf(account), expectedBalance);
    }

    function test_fork_batchRewardsFromUniversalRewardsDistributor() external {
        address[] memory distributors = new address[](2);
        distributors[0] = 0x80fb103d6E4C48A4170eB5c37944aD15F116a401;
        distributors[1] = 0x80fb103d6E4C48A4170eB5c37944aD15F116a401;
        vm.label({account: distributors[0], newLabel: "distributor"});

        RouterModules.RewardsFetcher.UniversalRewardsDistributorClaimData[] memory claimData =
            new RouterModules.RewardsFetcher.UniversalRewardsDistributorClaimData[](2);
        claimData[0] = RouterModules.RewardsFetcher
            .UniversalRewardsDistributorClaimData({
                account: 0xC1aa82499Da8d37383F1E6d95De417ecF7514e7C,
                reward: 0x8207c1FfC5B6804F6024322CcF34F29c3541Ae26,
                claimable: 61929168039217831392307,
                proof: new bytes32[](1)
            });
        claimData[0].proof[0] = 0x0f794598743a8d9ab330e402cdce6a1f91207a7acdc05e528866effad6424046;
        claimData[1] = RouterModules.RewardsFetcher
            .UniversalRewardsDistributorClaimData({
                account: 0x5180db0237291A6449DdA9ed33aD90a38787621c,
                reward: 0x73968b9a57c6E53d41345FD57a6E6ae27d6CDB2F,
                claimable: 455247889725237655512,
                proof: new bytes32[](1)
            });
        claimData[1].proof[0] = 0x5174425c52cbe34e2a09e5b965794a578420aef73252bdc83cfe1bcb63f61deb;

        uint256[] memory expectedBalances = new uint256[](2);
        for (uint256 i; i < claimData.length; i++) {
            expectedBalances[i] = IERC20(claimData[i].reward).balanceOf(claimData[i].account) + claimData[i].claimable;
            vm.label({account: claimData[i].reward, newLabel: string.concat("Reward0", vm.toString(i))});
        }

        bytes memory dataRewardFetcherModule = _craftModuleCall(
            RouterIdentifierMapping.REWARDS_FETCHER,
            abi.encodeWithSelector(
                bytes4(keccak256("claims(address[],(address,address,uint256,bytes32[])[])")), distributors, claimData
            )
        );
        bytes[] memory calls = _craftRouterCall(dataRewardFetcherModule);

        router.execute(calls);

        for (uint256 i; i < expectedBalances.length; i++) {
            assertEq(IERC20(claimData[i].reward).balanceOf(claimData[i].account), expectedBalances[i]);
        }
    }
}
