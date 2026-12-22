#!/usr/bin/env bats
#
# Tests for the justfile. They fork mainnet and Sepolia, so they need network access:
#   RPC_URL=<mainnet RPC> ./test.sh
#
# Each @test runs in its own subshell, so a test can export NETWORK without affecting others.
# shellcheck disable=SC2030,SC2031

bats_require_minimum_version 1.5.0

# Throwaway keys that own no Safe on-chain. With TEST_PK set, `just sign` signs with it instead of a Ledger.
export TEST_PK=0xcf14463c272869f083e36ed4a221d3c0720a0288d813c33b90734dd3cde8d9b6
TEST_ACCOUNT=0xC2F43D252b2F3868061189F876EB215Cd78108f2
STRANGER_PK=0xf62b197572cd131d4624c9caeaa7711aecad967ea466e508eb9cbb0683247a0c
STRANGER=0x49052147F5D97A723DEBdf07680fFFaDAd29A5dC

CLABS_SAFE=0x9Eb44Da23433b5cAA1c87e35594D15FcEb08D34d
COUNCIL_SAFE=0xC03172263409584f7860C25B6eB4985f0f6F4636
GRAND_CHILD_SAFE=0xD1C635987B6Aa287361d08C6461491Fa9df087f2 # an owner of the Council Safe

# All tests run on forks where the test account also owns the Safes it signs for, so the Safes
# accept its signatures
setup_file() {
  fork "${RPC_URL:-https://ethereum.publicnode.com}" 8556 $CLABS_SAFE $COUNCIL_SAFE $GRAND_CHILD_SAFE
  fork "${SEPOLIA_RPC_URL:-https://ethereum-sepolia-rpc.publicnode.com}" 8557 \
    0x769b480A8036873a2a5EB01FE39278e5Ab78Bb27 0x3b00043E8C82006fbE5f56b47F9889a04c20c5d6 # cLabs, Council
  export RPC_URL=http://127.0.0.1:8556 SEPOLIA_RPC_URL=http://127.0.0.1:8557
}

teardown_file() { xargs kill <"$BATS_FILE_TMPDIR/anvil.pids"; }

# Fork <rpc> with anvil on <port>, and add the test account as an owner of each <safe>
fork() {
  local url=http://127.0.0.1:$2 safe
  # A few blocks back, so every node behind the RPC has the block; 3>&- so bats does not wait for anvil
  anvil --fork-url "$1" --fork-block-number $(($(cast block-number -r "$1") - 5)) --port "$2" \
    --auto-impersonate --silent 3>&- &
  echo $! >>"$BATS_FILE_TMPDIR/anvil.pids"
  until cast block-number -r "$url" &>/dev/null; do
    kill -0 $!
    sleep 0.5
  done
  for safe in "${@:3}"; do
    cast rpc anvil_setBalance "$safe" 0xde0b6b3a7640000 -r "$url" >/dev/null
    cast send --unlocked --from "$safe" "$safe" "addOwnerWithThreshold(address,uint256)" $TEST_ACCOUNT \
      "$(cast call "$safe" "getThreshold()(uint256)" -r "$url")" -r "$url" >/dev/null
  done
}

setup() {
  cd "$BATS_TEST_DIRNAME" || return
  export NETWORK=mainnet
}

# The value of the "<label>: <value>" line printed by the last `run`
printed() { sed -n "s/^$1: //p" <<<"$output"; }

# Assert the last `run` printed "<label>: <expected>"
expect() {
  local actual
  actual=$(printed "$1")
  [ "$actual" = "$2" ] || { echo "$1: expected $2, got ${actual:-nothing}"; return 1; }
}

# Run `just sign <version> <team> [hd_path] [grand_child]`, then check out.json, the file a
# signer sends: its data hashes to the Safe tx hash, and its signature is the test key's
# signature of that hash, recomputed with cast instead of eip712sign.
sign() {
  run -0 just sign "$@"
  local level="Child"
  [ -z "${4:-}" ] || level="Grand child"

  local hash
  hash=$(jq -r .hash out.json)
  expect "$level tx hash" "$hash"
  [ "$(cast keccak "$(jq -r .data out.json)")" = "$hash" ]
  [ "0x$(jq -r .sig out.json)" = "$(cast wallet sign --no-hash --private-key "$TEST_PK" "$hash")" ]
  [ "$(jq -r .account out.json)" = "$TEST_ACCOUNT" ]
  [ "$(jq -r .version out.json)" = "$1" ]
}

# Stand in for the Ledger in a copy of the repo: ./eip712sign logs its arguments and signs with
# key $1. A .env sets TEST_PK, which sign_ledger must ignore.
fake_ledger() {
  cp -R justfile upgrades "$BATS_TEST_TMPDIR"
  cd "$BATS_TEST_TMPDIR" || return 1
  echo "TEST_PK=$TEST_PK" >.env
  export LEDGER_PK=$1
  cat >eip712sign <<'EOF'
#!/bin/bash
echo "$*" >>eip712sign.log
echo "Signer: $(cast wallet address $LEDGER_PK)"
[[ $* == *-address* ]] || echo "Signature: $(cast wallet sign --no-hash --private-key $LEDGER_PK $(cast keccak $(cat)) | cut -c3-)"
EOF
  chmod +x eip712sign
}

# --- Input checks ---

@test "just lists the recipes" {
  run -0 just
  [[ $output == *"Available recipes:"* ]]
}

@test "check-network accepts mainnet and sepolia" {
  for network in mainnet sepolia; do
    run -0 just check-network $network
    [ "$output" = "Detected network: $network" ]
  done
  run -1 just check-network goerli
  [ "${lines[0]}" = "Invalid network: goerli" ]
}

@test "check-team accepts clabs and council" {
  for team in clabs council; do
    run -0 just check-team $team
    [ "$output" = "Detected team: $team" ]
  done
  run -1 just check-team celo
  [ "${lines[0]}" = "Invalid team: celo" ]
}

@test "check-version accepts every upgrade file" {
  for file in upgrades/*/*.json; do
    [[ $file =~ ^upgrades/([a-z]+)/[0-9]{2}-([a-z0-9-]+)\.json$ ]] || { echo "bad file name: $file"; return 1; }
    local network=${BASH_REMATCH[1]} version=${BASH_REMATCH[2]}
    NETWORK=$network run -0 just check-version "$version"
    [ "$output" = "Detected version: $version" ]
  done
}

@test "check-version rejects an unknown version" {
  run -1 just check-version v99
  [ "${lines[0]}" = "Invalid version: v99" ]
}

# --- Upgrade files ---

@test "upgrade files share one shape" {
  for file in upgrades/*/*.json; do
    jq -e '
      def address: test("^0x[0-9a-fA-F]{40}$");
      (keys - ["simulation"]) == ["calldata", "nonce", "operation", "refundReceiver", "target"]
      and (.target | address)
      and (.calldata | test("^0x([0-9a-fA-F]{2})+$"))
      and (.operation | IN(0, 1))
      and (.refundReceiver | address)
      and ((.simulation // "https://") | startswith("https://"))
      and ((.nonce | keys) == if .nonce | has("parent")
        then ["clabs", "council", "grand_child", "parent"]
        else ["clabs"] end)
      and all(.nonce[]; type == "number")
    ' "$file" >/dev/null || { echo "bad shape: $file"; return 1; }
  done
}

@test "version names are unique per network" {
  for network in mainnet sepolia; do
    [ -z "$(printf '%s\n' upgrades/$network/*.json | sed -E 's|.*/[0-9]{2}-||' | sort | uniq -d)" ]
  done
}

@test "Safe nonces increase with the file number" {
  for network in mainnet sepolia; do
    for safe in parent clabs council; do
      jq -se --arg safe $safe '[.[].nonce[$safe] | values] | . == (sort | unique)' upgrades/$network/*.json >/dev/null \
        || { echo "$network $safe nonces do not increase"; return 1; }
    done
  done
}

@test "every parent proposal has an address file" {
  for file in upgrades/*/*.json; do
    if jq -e '.nonce | has("parent")' "$file" >/dev/null; then
      [ -f "addresses/${file#upgrades/}" ] || { echo "missing addresses/${file#upgrades/}"; return 1; }
    fi
  done
}

# --- Tenderly links ---

@test "simulate prints the Tenderly link of the upgrade file" {
  local file version
  file=$(grep -l '"simulation"' upgrades/mainnet/*.json | tail -n 1)
  [ -n "$file" ] || skip "no upgrade file has a Tenderly link"
  version=$(basename "$file" .json)
  version=${version#[0-9][0-9]-}
  run -0 just simulate "$version"
  expect "$version" "$(jq -r .simulation "$file")"
}

@test "simulate says when a version has no link" {
  run -0 just simulate v2
  [[ $output == *"Simulation URL inactive for mainnet/v2" ]]
}

@test "simulate lists every link" {
  run -0 just simulate
  [ "$(grep -c https:// <<<"$output")" -eq "$(jq -s 'map(select(.simulation)) | length' upgrades/mainnet/*.json)" ]
}

# --- Calldata decoder ---

@test "decode decodes every upgrade file" {
  local file name
  for file in upgrades/*/*.json; do
    name=${file#upgrades/} # <network>/NN-<version>.json
    NETWORK=${name%%/*}
    name=${name#*/[0-9][0-9]-}
    run -0 just decode "${name%.json}"
  done
}

@test "decode names addresses from the addresses file" {
  run -0 just decode succ-v220
  [[ $output == *"_impl: 0x1736C1014BdcA32aBE1Bd67762bA97673701EDe7 (OPSuccinctFaultDisputeGame)"* ]] || return 1
  [[ $output == *"_impl: 0x0000000000000000000000000000000000000000 (zero address)"* ]]
}

@test "decode shows what dynamic-fee-zodiac lets the keeper do" {
  run -0 just decode dynamic-fee-zodiac
  [[ $output == *"deploys: 0x01d5E9Aa424a69eF624acd371Cd0Cf0dD12f98f9"* ]] || return 1
  [[ $output == *"_minBaseFee: Static GreaterThan 59999999999 (59.999999999 gwei)"* ]] || return 1
  [[ $output == *"_minBaseFee: Static LessThan 6000000000001 (6000.000000001 gwei)"* ]] || return 1
  [[ $output == *"memberOf[0]: Static EqualTo false"* ]] || return 1
  # Children print under their parent: roleKeys[0] under roleKeys, not under memberOf
  [[ $(grep -A1 '\[2\] roleKeys: Array Matches' <<<"$output") == *"[4] roleKeys[0]"* ]] || return 1
  [ "$(grep -c 'options: 0 (None)' <<<"$output")" -eq 2 ]
}

@test "decode fails on calldata it cannot fully decode" {
  cp -R justfile upgrades addresses scripts "$BATS_TEST_TMPDIR"
  cd "$BATS_TEST_TMPDIR" || return 1
  local file=upgrades/mainnet/13-remove-challenger.json
  jq '.calldata += "00"' "$file" >"$file.new" && mv "$file.new" "$file"
  run -1 just decode remove-challenger
  [[ $output == *"ERROR: setChallenger(address,bool) calldata has bytes that do not decode"* ]] || return 1
  jq '.calldata = "0xdeadbeef"' "$file" >"$file.new" && mv "$file.new" "$file"
  run -1 just decode remove-challenger
  [[ $output == *"ERROR: unknown selector 0xdeadbeef"* ]] || return 1
  # A Roles condition whose value it cannot interpret: Bitmask
  jq --arg calldata "$(cast calldata 'scopeFunction(bytes32,address,bytes4,(uint8,uint8,uint8,bytes)[],uint8)' \
    "$(cast format-bytes32-string KEY)" 0x89E31965D844a309231B1f17759Ccaf1b7c09861 0x7616f0e8 "[(0,5,5,0x),(0,1,21,0x01)]" 0)" \
    '.calldata = $calldata' "$file" >"$file.new" && mv "$file.new" "$file"
  run -1 just decode remove-challenger
  [[ $output == *"ERROR: condition 1: values of Bitmask are not supported"* ]]
}

# --- Signing ---
#
# Pinned Safe tx hashes. For executed proposals they match the Safe Transaction Service.
# The grand child Safe approved only v2, v3, succ-v1, succ-v102 and succ-v220 on-chain,
# so the other grand child hashes have no on-chain match.

@test "sign mainnet v2" {
  sign v2 clabs
  expect "Parent tx hash" 0xb9b86bcbb08ee905a1bd6f8cc28c864c482c929093bbd9abb6dab18266f79a68
  expect "Child tx hash" 0xd8881653e5714f3c3568c6a716cb6b45f5d77d8def039cdd9e6d52cbb302a262
  sign v2 council
  expect "Child tx hash" 0x734bd0744259664e99852c39383e03f2d939405e24d9a616bbd1ae58aa029c73
  sign v2 council "" $GRAND_CHILD_SAFE
  expect "Grand child tx hash" 0x865ad9f32b78d2185b83af29b1ec8aa71ba8272d935388e3a725b3c421a9f9cb
}

@test "sign mainnet v3" {
  sign v3 clabs
  expect "Parent tx hash" 0x45d0e967c5b926f70f41bdc885f05ebc149d5f696ce3344443a793bb37cd9658
  expect "Child tx hash" 0x2ba74f43c3cf09528c9c545847ba465a13d5f47c1ff0cb4c5b722ee3f2eb79d3
  sign v3 council
  expect "Child tx hash" 0xc04ff841e00b115a6668d57d340784fa2aa0fb0fb016410dbbbb4a8d0338a38a
  sign v3 council "" $GRAND_CHILD_SAFE
  expect "Grand child tx hash" 0xb94d0e63f30af57aa975181f20cd48734fe4d36ee83a3bfd113bee06c1b86620
}

@test "sign mainnet succ-v1" {
  sign succ-v1 clabs
  expect "Parent tx hash" 0xf51bc03017739d768a7f1b9d8ba6ad81a5e89ae658b46f8fc6762216d36961ef
  expect "Child tx hash" 0x9f4e59522154a98202b2aadba7e24c597a1bb8dec1b2a7ffe41c008104b72a74
  sign succ-v1 council
  expect "Child tx hash" 0x8020b47b8edb20d2e6885425941c6ec69cd96470267e3fcb5bb45b7a025d916b
  sign succ-v1 council "" $GRAND_CHILD_SAFE
  expect "Grand child tx hash" 0xc3b663c7bf84571cfe00a32600f75be9f347af9ffbfbfcf49c3e15b5a76c1586
}

@test "sign mainnet succ-v102" {
  sign succ-v102 clabs
  expect "Parent tx hash" 0xa17db5fb2aa052b03a49ed701483f37fa9e795b7ccbbe6f19905af99e358a54f
  expect "Child tx hash" 0x192686d012b9fb971127d9307e6aa72a632f9e6734225cb0b3f19c0b1c1db3ad
  sign succ-v102 council
  expect "Child tx hash" 0xb249f86c808e56add978b80a312200ab5895ae770bef40267bb98e624c6e568e
  sign succ-v102 council "" $GRAND_CHILD_SAFE
  expect "Grand child tx hash" 0xf55fb48d534eaf441b0b1941e742cc235a12abacec57e3330edfa759e7c9d06d
}

@test "sign mainnet v4" {
  sign v4 clabs
  expect "Parent tx hash" 0xe7dd2f018e5ab62df31a1cc0c102b829a872f8a85e032f1bc635878f9e7ef3ae
  expect "Child tx hash" 0xeb29110d67b6a92efbcff0d75eeb07d4291bcde69972483a79ce8590f90d1a79
  sign v4 council
  expect "Child tx hash" 0x44ec89171bad653c4668ec651d523c5a030651bc916f18f5317f9e1e514dbcc9
  sign v4 council "" $GRAND_CHILD_SAFE
  expect "Grand child tx hash" 0x2c11da2ae980fcffb3746c85fa74e4a346379ca37064a88f1e71fb7d91edb02a
}

@test "sign mainnet v5" {
  sign v5 clabs
  expect "Parent tx hash" 0x4ec4658f345c5f9a767a24ce5963903534cda8385ba208347fffa84ea6b60372
  expect "Child tx hash" 0x45ed492b9418637703c60b80a62ac195f9292d5ae5e43158d90127c6ae141ab4
  sign v5 council
  expect "Child tx hash" 0x37e3f4c413e01d24c70688f4d1c88cf99b8f34dd8c8a11b6aafc11a01fb3a724
  sign v5 council "" $GRAND_CHILD_SAFE
  expect "Grand child tx hash" 0x3c474fb15bcacd725c2ea002034d2ee0c509d0ebbfe2fd294dc0dd1aaf0b2bce
}

@test "sign mainnet succ-v2" {
  sign succ-v2 clabs
  expect "Parent tx hash" 0xb87fa55e7ec055bb6b4a4a2b4f46c30e671a3b41510e9b83b4e76dda427561e7
  expect "Child tx hash" 0x37645c36dfd556412f0e7ea4568851534d4b85ebbea50c16057d48ea1be25a1b
  sign succ-v2 council
  expect "Child tx hash" 0xe3619f852be1c3e7b8030cb7ff2ea613bead17d179e4428dc7995c59f42fe01f
  sign succ-v2 council "" $GRAND_CHILD_SAFE
  expect "Grand child tx hash" 0x68125bdde5167d54aef14258aab83c9ce5c4c3ec2120fcd4c09c13f857c00285
}

@test "sign mainnet succ-v201" {
  sign succ-v201 clabs
  expect "Parent tx hash" 0xe72a9df2f9b8b7d02f4c4168604ee55ac656d47da3c65731a622e5745274a8d0
  expect "Child tx hash" 0x806be9194f6046d417f8984aa9fd89443883cd6523593d664c46eb46f96f2c40
  sign succ-v201 council
  expect "Child tx hash" 0xd537124ecc2e5fe36baf4ddc57d88b018dd6b9f44f491cdaff76629585b98515
  sign succ-v201 council "" $GRAND_CHILD_SAFE
  expect "Grand child tx hash" 0x839239e39a4b6090911aa3e6bffee07bbe3108513e2dd89402ad3ab73b2c4d5d
}

@test "sign mainnet succ-v210" {
  sign succ-v210 clabs
  expect "Parent tx hash" 0xb9764747865fc50d1e9ee3ef2bbcd6b31819a116f249c79c76e485b3425d8603
  expect "Child tx hash" 0x555e055d2d028f797edb4c237f06c160ae88377653677c7aec80fa9738485a04
  sign succ-v210 council
  expect "Child tx hash" 0xfff6133825fc191f2a227e834961f36ee19e212d1f3752032710b45b91814ab2
  sign succ-v210 council "" $GRAND_CHILD_SAFE
  expect "Grand child tx hash" 0x469f006cb90b3a0a361a76209477e22f8e7c3b8effc32e4d90fddeb3aa56dab0
}

@test "sign mainnet eigenda-cert-v3" {
  sign eigenda-cert-v3 clabs
  expect "Parent tx hash" 0xdd089411bde8718db3604002098f9b461a0e26348a2af47b9c761af91f2e2b52
  expect "Child tx hash" 0x21c05a0a232988770d4a59fdbb810dbf684bc0fe471c0f82ffae7087a8a53f23
  sign eigenda-cert-v3 council
  expect "Child tx hash" 0x6ffa3c9e901ab99600aece3473f83efce8003bee6459cc07f04d8c51c77610c9
  sign eigenda-cert-v3 council "" $GRAND_CHILD_SAFE
  expect "Grand child tx hash" 0x534d853589d4a115294ed7a0d8da1f68821f70589dd163f3948bc06c3eb3ef39
}

@test "sign mainnet succ-v220" {
  sign succ-v220 clabs
  expect "Parent tx hash" 0x48851a6e5cd9df63879a71e7052d12f31c7e1fd5ebf40a2663d11b1535b55aab
  expect "Child tx hash" 0xfadfb07f55a72b9ccff3fa7d40b72bae40f26e4d6f2ae28a1563eff847270431
  sign succ-v220 council
  expect "Child tx hash" 0x32600ef092ee70b1129202850f4b41fb515949ce5c647dc3b41e4a819f6135e9
  sign succ-v220 council "" $GRAND_CHILD_SAFE
  expect "Grand child tx hash" 0x113aa7ec35cf8dafe24779cc05e1e34f3fa6fd08dbd443b225d8eaf646d521b3
}

# cLabs Safe proposals have no parent tx: the cLabs Safe executes them directly

@test "sign mainnet basefee" {
  sign basefee clabs
  [ -z "$(printed "Parent tx hash")" ]
  expect "Child tx hash" 0x1c998ca9a95fd488b6766325f68f0d4ec1dcf1513edd3a6232acdfb331d55ded
}

@test "sign mainnet remove-challenger" {
  sign remove-challenger clabs
  [ -z "$(printed "Parent tx hash")" ]
  expect "Child tx hash" 0xf86f26349c9c960fe49e41d3dc39cd6ae5597fca9f407bc5e9dda8d8fbbf090a
}

@test "sign mainnet dynamic-fee-zodiac" {
  sign dynamic-fee-zodiac clabs
  [ -z "$(printed "Parent tx hash")" ]
  expect "Child tx hash" 0x79cc436082b18191918ef65cc07a2dc67c9277360344c0eab1f5186ce1bc276e
}

@test "sign writes nothing when the Safe rejects the signature" {
  rm -f out.json
  TEST_PK=$STRANGER_PK run -1 just sign dynamic-fee-zodiac clabs
  [[ $output == *"ERROR: Safe $CLABS_SAFE rejects the signature of $STRANGER"* ]] || return 1
  [ ! -f out.json ]
}

@test "sign stops when the Safe disagrees with the local EIP-712 data" {
  # A mainnet proposal on a Sepolia RPC
  RPC_URL=$SEPOLIA_RPC_URL run -1 just sign dynamic-fee-zodiac clabs
  [[ $output == *"ERROR: Safe $CLABS_SAFE on $SEPOLIA_RPC_URL disagrees with the local EIP-712 data"* ]]
}

@test "sign refuses a team that does not sign the proposal" {
  run -1 just sign remove-challenger council
  [[ $output == *"remove-challenger is not signed by team council"* ]]
}

@test "sign rejects an unknown version" {
  run -1 just sign v99 clabs
  [[ $output == *"Invalid version: v99"* ]]
}

@test "sign_ledger signs with the Ledger at the app's HD path, never with TEST_PK" {
  fake_ledger $TEST_PK
  run -0 just sign_ledger dynamic-fee-zodiac clabs eth 3
  expect "Child tx hash" 0x79cc436082b18191918ef65cc07a2dc67c9277360344c0eab1f5186ce1bc276e
  [ "$(jq -r .account out.json)" = $TEST_ACCOUNT ] || return 1
  run -0 just sign_ledger dynamic-fee-zodiac clabs celo 3
  [ "$(cat eip712sign.log)" = "-ledger -hd-paths m/44'/60'/3'/0/0 -address
-ledger -hd-paths m/44'/60'/3'/0/0
-ledger -hd-paths m/44'/52752'/3'/0/0 -address
-ledger -hd-paths m/44'/52752'/3'/0/0" ]
}

@test "sign_ledger stops before signing when the account is not a Safe owner" {
  fake_ledger $STRANGER_PK
  run -1 just sign_ledger dynamic-fee-zodiac clabs eth 1
  [[ $output == *"ERROR: $STRANGER is not an owner of $CLABS_SAFE"* ]] || return 1
  [[ $output == *"Check the team, grand_child, Ledger app and account index (HD path m/44'/60'/1'/0/0)"* ]] || return 1
  [ "$(cat eip712sign.log)" = "-ledger -hd-paths m/44'/60'/1'/0/0 -address" ] || return 1
  [ ! -f out.json ]
}

@test "sign_ledger rejects an unknown Ledger app" {
  run -1 just sign_ledger succ-v220 clabs base
  [[ $output == *"Invalid ledger_app: base. Must be 'celo' or 'eth'."* ]]
}

@test "sign sepolia v4" {
  export NETWORK=sepolia
  sign v4 clabs
  expect "Parent tx hash" 0x5596eeb4559143b00bf03d5bc3c9865b8d79f0eb524ea95d2e19f4a38c56d63a
  expect "Child tx hash" 0x277254b44d20055d7fdc01d3daceb616e043ce32e7f4d87f2bebb2ab7e79a8ec
  sign v4 council
  expect "Child tx hash" 0xdd92ba01d36bfa15bba3e2da8d01c34bd857e458cc986a6fc8bda84c138d8fb1
}

@test "sign sepolia v5" {
  export NETWORK=sepolia
  sign v5 clabs
  expect "Parent tx hash" 0xfb9a4ff006153396dd05481ce534a5112a866bd2d8044e9c99fc6ead5457efd4
  expect "Child tx hash" 0xc5972b23f22e702a0149a6739f2ea304add2ef18f4b68171ba55c0e058d2e070
  sign v5 council
  expect "Child tx hash" 0x037b932d690879e954911a573a05a9011d046a7bd04772a765f7ef63cadb9a02
}

@test "sign sepolia succ-v2" {
  export NETWORK=sepolia
  sign succ-v2 clabs
  expect "Parent tx hash" 0xc44dab38d4befca24b2f1fdc0fa0acd6426aae34699cd1fe53b973de786d2348
  expect "Child tx hash" 0x0d1f7f43cc5719765f2af830a4e149de10f8176878795310d52d3c8d9ffeb56f
  sign succ-v2 council
  expect "Child tx hash" 0xdd73251c3f75d83cd0f51a80da35d9f03bb1d2a56f48d3693aac7fae75598d8a
}

@test "sign sepolia succ-v210" {
  export NETWORK=sepolia
  sign succ-v210 clabs
  expect "Parent tx hash" 0xe9c6363c2f2894ce09ede64e8123ea536c978741304106fb7ef9d73d8466ae95
  expect "Child tx hash" 0xd0dac870b6804424dfbd9e699a2fb365de2d0ed83507b0e647dd9f98f95f44ad
  sign succ-v210 council
  expect "Child tx hash" 0x49b8a0b7cf67dca65b91a064509dc601811e2d8b5c9076297e941761f7fe3217
}

@test "sign sepolia succ-v220" {
  export NETWORK=sepolia
  sign succ-v220 clabs
  expect "Parent tx hash" 0xd0c8b8be6530fc7393c4980f709f63f262d5f8b02e7282b92474d73a660f5f15
  expect "Child tx hash" 0x31d0326b9eafd8340131077479c16eaed9e48658fcde5e1df139687e1ddc2830
  sign succ-v220 council
  expect "Child tx hash" 0x062b948e07186421527c497fdd7a65a0f6b6e83f5e2229bab5f2280ffbe17155
}

# --- Owner check ---

@test "check-owner is silent for an owner" {
  run -0 just check-owner $COUNCIL_SAFE $GRAND_CHILD_SAFE "$RPC_URL"
  [ -z "$output" ]
}

@test "check-owner fails and hints the right team" {
  run -1 just check-owner $CLABS_SAFE $GRAND_CHILD_SAFE "$RPC_URL" $COUNCIL_SAFE council
  # bash 3.2 does not stop on a failed [[ ]] unless it is the last command
  [[ ${lines[0]} == *"ERROR: $GRAND_CHILD_SAFE is not an owner of $CLABS_SAFE"* ]] || return 1
  [[ ${lines[1]} == *"Did you mean team=council?"* ]]
}

@test "check-owner fails when it cannot check" {
  run -1 just check-owner $CLABS_SAFE $GRAND_CHILD_SAFE http://127.0.0.1:1
  [[ $output == *"ERROR: could not check whether $GRAND_CHILD_SAFE is an owner of $CLABS_SAFE (RPC error)"* ]]
}

# --- Fork simulation ---
#
# Both proposals were executed already and are idempotent, so they can run again on a fork.
# The Safe tx hash on the fork is the hash the signers sign.

@test "simulate_fork executes a cLabs Safe proposal" {
  run -0 just simulate_fork basefee
  expect "Safe tx hash" 0x1c998ca9a95fd488b6766325f68f0d4ec1dcf1513edd3a6232acdfb331d55ded
  [[ $output == *"1 (success)"* ]]
}

@test "simulate_fork executes a parent Safe proposal" {
  run -0 just simulate_fork succ-v220
  expect "Safe tx hash" 0x48851a6e5cd9df63879a71e7052d12f31c7e1fd5ebf40a2663d11b1535b55aab
  [[ $output == *"1 (success)"* ]]
}
