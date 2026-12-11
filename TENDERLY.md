# Manual Verification on Tenderly

To manually verify the upgrades, please follow these steps:
1. Open the Tenderly link for the specific version (v2, v3, succ-v2, succ-v201, succ-v210, eigenda-cert-v3, or succ-v220). The succ-v1 and succ-v102 virtual testnets have been retired and are no longer available.
2. Turn on "dev mode" in the Tenderly interface (top right corner).
3. Navigate to the "Storage changes" tab.
4. Search for the proxy address in the "Storage Changes" tab.
5. Click on "show raw state changes" for that proxy.
6. Verify that the "After:" value contains the new implementation address as listed in the tables below.

# v2 Implementation

Tenderly link for v2: https://dashboard.tenderly.co/explorer/vnet/4c92d88c-598f-42fd-bfdc-c837b8d697cc/tx/0x7c44fe8c5c48931a322f0b986957c677b8871922ab152307e06f7319cd85f639

| Contract                             | Contract to check                            | v2 Implementation                            |
| ------------------------------------ | -------------------------------------------- | -------------------------------------------- |
| DelayedWETHImpl                      | a316D42E8Fd98D2Ec364b8bF853d2623E768f95a   | 1e121e21e1a11ae47c0efe8a7e13ae3eb4923796   |
| OptimismPortal2Impl                  | c5c5D157928BDBD2ACf6d0777626b6C75a9EAEDC   | bed463769920dac19a7e2adf47b6c6bb6480bd97   |
| SystemConfigImpl                     | 89E31965D844a309231B1f17759Ccaf1b7c09861   | 911ea44d22eb903515378625da3a0e09d2e1b074   |
| L1CrossDomainMessengerImpl           | 55093104b76FAA602F9d6c35A5FFF576bE78d753   | 3d5a67747de7e09b0d71f5d782c8b45f6307b9fd   |
| L1ERC721BridgeImpl                   | 3C519816C5BdC0a0199147594F83feD4F5847f13   | 276d3730f219f7ec22274f7263180b8452b46d47   |
| L1StandardBridgeImpl                 | 9C4955b92F34148dbcfDCD82e9c9eCe5CF2badfe   | af38504abc62f28e419622506698c5fa3ca15eda   |
| OptimismMintableERC20FactoryImpl     | 6f0E4f1EB98A52EfaCF7BE11d48B9d9d6510A906   | 5493f4677a186f64805fe7317d6993ba4863988f   |
| DisputeGameFactoryImpl               | FbAC162162f4009Bb007C6DeBC36B1dAC10aF683   | 4bba758f006ef09402ef31724203f316ab74e4a0   |
| ProtocolVersionsImpl                 | 1b6dEB2197418075AB314ac4D52Ca1D104a8F663   | 37e15e4d6dffa9e5e320ee1ec036922e563cb76c   |

# v3 Implementation

Tenderly link for v3: https://dashboard.tenderly.co/explorer/vnet/4c92d88c-598f-42fd-bfdc-c837b8d697cc/tx/0x8d37735f7be725450d35187ea24f9050341a601817a2152c6fefa7a1192597da

| Contract                             | Contract to check                                 | v3 Implementation                            |
| ------------------------------------ | -------------------------------------------- | -------------------------------------------- |
| OptimismPortal2                  | c5c5D157928BDBD2ACf6d0777626b6C75a9EAEDC   | 215a5ff85308a72a772f09b520da71d3520e9ac7   |
| SystemConfig                     | 89E31965D844a309231B1f17759Ccaf1b7c09861   | 9c61c5a8ff9408b83ac92571278550097a9d2bb5   |
| L1CrossDomainMessenger           | 0x55093104b76FAA602F9d6c35A5FFF576bE78d753   | 807124f75ff2120b2f26d7e6f9e39c03ee9de212   |
| L1ERC721Bridge                   | 3C519816C5BdC0a0199147594F83feD4F5847f13   | 7ae1d3bd877a4c5ca257404ce26be93a02c98013   |
| L1StandardBridge                 | 9C4955b92F34148dbcfDCD82e9c9eCe5CF2badfe   | 28841965b26d41304905a836da5c0921da7dbb84   |

# succinct (OpSuccinct v1.0.0) Upgrade

Tenderly link for succinct: retired — this virtual testnet is no longer available (upgrade executed on mainnet). The verification details below are kept for historical reference.

Verify the following changes:
- `initBonds[42]` is set to `10000000000000000` (0.01 ETH)
- `gameImpls[42]` points to `0x113f434f82FF82678AE7f69Ea122791FE1F6b73e` (OPSuccinctFaultDisputeGame)

| Contract                             | Address                                      |
| ------------------------------------ | -------------------------------------------- |
| AccessManager                        | 0xf59a19c5578291cb7fd22618d16281adf76f2816   |
| OPSuccinctFaultDisputeGame          | 0x113f434f82ff82678ae7f69ea122791fe1f6b73e   |

# succinct-v102 (OpSuccinct v1.0.2) Upgrade

Tenderly link for succinct-v102: retired — this virtual testnet is no longer available (upgrade executed on mainnet). The verification details below are kept for historical reference.

Verify the following change:
- `gameImpls[42]` is updated to `0xc5bd131ceaeb72f15c66418bc2668332ab99de37` (OPSuccinctFaultDisputeGame v1.0.2)

| Contract                             | Address                                      |
| ------------------------------------ | -------------------------------------------- |
| AccessManager                        | 0xf59a19c5578291cb7fd22618d16281adf76f2816   |
| OPSuccinctFaultDisputeGame          | 0xc5bd131ceaeb72f15c66418bc2668332ab99de37   |

# succ-v2 (OPSuccinct v2.0.0) Upgrade

Tenderly link for succ-v2: https://dashboard.tenderly.co/explorer/vnet/1baaac03-3928-48a7-99b6-2fdf0b2add6d/tx/0xce7dc169f6885f8ca937135a562068e3444e6c7fc299ffb7e2341372ed006dda

Verify the following changes on `DisputeGameFactory` (`0xFbAC162162f4009Bb007C6DeBC36B1dAC10aF683`):
- `gameImpls[42]` is updated to `0xE7bd695d6A17970A2D9dB55cfeF7F2024d630aE1` (OPSuccinctFaultDisputeGame v2.0.0)
- `owner` is transferred to the cLabs Safe `0x9Eb44Da23433b5cAA1c87e35594D15FcEb08D34d`

| Contract                             | Address                                      |
| ------------------------------------ | -------------------------------------------- |
| OPSuccinctFaultDisputeGame          | 0xE7bd695d6A17970A2D9dB55cfeF7F2024d630aE1   |

# succ-v201 (OPSuccinct v2.0.1) Upgrade

Tenderly link for succ-v201: https://dashboard.tenderly.co/explorer/vnet/6044ea35-ad95-4d0c-8440-135ccb38ba95/tx/0x0b1d4c6376df347fc937439862c65aebaa4dcb693ed785e3202f1591a4c88bcf

Verify the following change on `DisputeGameFactory` (`0xFbAC162162f4009Bb007C6DeBC36B1dAC10aF683`):
- `gameImpls[42]` is updated to `0xA35d2A7F365b42EcFCB7Db9240c3973Fc8e65139` (OPSuccinctFaultDisputeGame v2.0.1)

| Contract                             | Address                                      |
| ------------------------------------ | -------------------------------------------- |
| OPSuccinctFaultDisputeGame          | 0xA35d2A7F365b42EcFCB7Db9240c3973Fc8e65139   |

# succ-v210 (OPSuccinct v2.1.0 — Hypercube) Upgrade

Tenderly link for succ-v210: https://dashboard.tenderly.co/explorer/vnet/7682d855-f265-40df-abe0-b3b829eb824a/tx/0x96891cb8e0f89e77228ae0ca53ca4cf9c97c9bb162615eb11b506de1644734e4

Verify the following change on `DisputeGameFactory` (`0xFbAC162162f4009Bb007C6DeBC36B1dAC10aF683`):
- `gameImpls[42]` is updated to `0xfF1caC738a5263736AF258e4b3D6a4970C6351FF` (OPSuccinctFaultDisputeGame v2.1.0, adds Hypercube)

| Contract                             | Address                                      |
| ------------------------------------ | -------------------------------------------- |
| OPSuccinctFaultDisputeGame          | 0xfF1caC738a5263736AF258e4b3D6a4970C6351FF   |

# eigenda-cert-v3 (EigenDA Cert Verifier activation) Upgrade

Tenderly link for eigenda-cert-v3: https://dashboard.tenderly.co/explorer/vnet/7f58af78-e2ba-4ef2-8cd1-6dd329723aee/tx/0x2792faf8a438323dfd76844ef9f5d6b346c677fbf1951430cb458883073c6fd7

Cross-network reference: the analogous registration was executed on Sepolia in tx [0x4b87a3…16a6](https://sepolia.etherscan.io/tx/0x4b87a3680430af092c060c2b7f7ea96c058c9d7e79c95ea26fe6cc85d38116a6).

Verify the following change on `EigenDACertVerifierRouter` (`0x2ea418AE1852bfC79e18B37E55F278F9c598AA08`):
- A new activation-block-number entry is appended: `certVerifiers[25624000]` is set to `0xd9C4dA492c60e92e2B53abB5Bea7Aa4b8aA5b181` (new `EigenDACertVerifier`), and `25624000` is appended to `certVerifierABNs`.

| Contract                             | Address                                      |
| ------------------------------------ | -------------------------------------------- |
| EigenDACertVerifier                 | 0xd9C4dA492c60e92e2B53abB5Bea7Aa4b8aA5b181   |

# succ-v220 (OPSuccinct v2.2.0) Upgrade

Tenderly link for succ-v220: https://dashboard.tenderly.co/explorer/vnet/06033781-b88b-4942-b821-fd5450c45439/tx/0xb5864c68c41725af58188e14a66c4624c5aa9b637c10748eab27485acc20b62b

Cross-network reference: the same two calls were executed on Sepolia in tx [0x2dbd82…540a](https://sepolia.etherscan.io/tx/0x2dbd8242cabc248f4ca0f65f230a4ff09e25295224ec1a22459e73c1aab6540a).

Verify the following changes on `DisputeGameFactory` (`0xFbAC162162f4009Bb007C6DeBC36B1dAC10aF683`):
- `gameImpls[42]` is set to `0x1736C1014BdcA32aBE1Bd67762bA97673701EDe7` (new `OPSuccinctFaultDisputeGame`); an `ImplementationSet` event is emitted for game type `42`.
- `gameImpls[0]` is set to `0x0000000000000000000000000000000000000000`; an `ImplementationSet` event is emitted for game type `0`.
- No other storage changes on the factory (init bonds, owner and game type `1` are unchanged).

| Contract                             | Address                                      |
| ------------------------------------ | -------------------------------------------- |
| OPSuccinctFaultDisputeGame           | 0x1736C1014BdcA32aBE1Bd67762bA97673701EDe7   |
| AccessManager                        | 0x2c4e8F333224139193790fB27Fc99b926061d889   |

# remove-challenger (compromised challenger key removal)

Tenderly link for remove-challenger: https://dashboard.tenderly.co/explorer/vnet/22e16a69-2e8a-46de-9f59-8f81074ef915/tx/0x9f1f3952d44291f69d67f70d643814fabb6026f5d102e325b8ad6078d6c8ff16

The simulation runs the cLabs Safe transaction with the Safe threshold overridden to `1` and one owner as the sender. The Safe transaction hash in the `ExecutionSuccess` event is `0xf86f26349c9c960fe49e41d3dc39cd6ae5597fca9f407bc5e9dda8d8fbbf090a`.

Verify the following changes on `AccessManager` (`0x2c4e8F333224139193790fB27Fc99b926061d889`):
- `challengers[0x77E831A0A6a680335BB54937E085fF625dfE3f6F]` changes from `true` to `false`; a `ChallengerPermissionUpdated` event is emitted for that address with `allowed = false`.
- No other storage changes on the `AccessManager` (owner, the other five challengers and both proposers are unchanged).

The only other storage change is the cLabs Safe nonce (`35` to `36`).
