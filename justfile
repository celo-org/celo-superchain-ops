set dotenv-load := true

# Network selection (mainnet, sepolia); exported so nested `just` calls use the same network
export NETWORK := env_var_or_default("NETWORK", "mainnet")

# Safe tx fields: to, value, data, operation, safeTxGas, baseGas, gasPrice, gasToken, refundReceiver
export SAFE_TX := "address,uint256,bytes,uint8,uint256,uint256,uint256,address,address"
export VALUE := "0"
export TX_CALL := "0"
export SAFE_TX_GAS := "0"
export BASE_GAS := "0"
export GAS_PRICE := "0"
export GAS_TOKEN := "0x0000000000000000000000000000000000000000"

export CHAIN_ID := if NETWORK == "sepolia" { "11155111" } else { "1" }

# The parent Safe is a 2-of-2 of the cLabs and Council Safes
export PARENT_SAFE_ADDRESS := if NETWORK == "sepolia" { "0x009A6Ac23EeBe98488ED28A52af69Bf46F1C18cb" } \
    else { "0x4092A77bAF58fef0309452cEaCb09221e556E112" }
export CLABS_SAFE_ADDRESS := if NETWORK == "sepolia" { "0x769b480A8036873a2a5EB01FE39278e5Ab78Bb27" } \
    else { "0x9Eb44Da23433b5cAA1c87e35594D15FcEb08D34d" }
export COUNCIL_SAFE_ADDRESS := if NETWORK == "sepolia" { "0x3b00043E8C82006fbE5f56b47F9889a04c20c5d6" } \
    else { "0xC03172263409584f7860C25B6eB4985f0f6F4636" }
# `:-` so an empty RPC_URL in .env falls back to the public node
export RPC_URL := if NETWORK == "sepolia" { `echo ${SEPOLIA_RPC_URL:-https://ethereum-sepolia-rpc.publicnode.com}` } \
    else { `echo ${RPC_URL:-https://ethereum.publicnode.com}` }

default:
    just --list

install-eip712sign:
    #!/usr/bin/env bash
    set -euo pipefail
    REPO_ROOT=$(git rev-parse --show-toplevel)
    GOBIN="${REPO_ROOT}" go install github.com/base/eip712sign@v0.0.11

check-network network:
    #!/usr/bin/env bash
    set -euo pipefail

    NETWORK={{network}}
    case $NETWORK in
    "mainnet"|"sepolia")
        echo "Detected network: $NETWORK"
        ;;
    *)
        echo "Invalid network: $NETWORK" && exit 1
        ;;
    esac

check-version version:
    #!/usr/bin/env bash
    set -euo pipefail

    VERSION={{version}}
    if [[ $VERSION =~ ^[a-z0-9-]+$ ]] && ls upgrades/{{NETWORK}}/[0-9][0-9]-$VERSION.json >/dev/null 2>&1; then
        echo "Detected version: $VERSION"
    else
        echo "Invalid version: $VERSION" && exit 1
    fi

check-team team:
    #!/usr/bin/env bash
    set -euo pipefail

    TEAM={{team}}
    case $TEAM in
    "clabs"|"council")
        echo "Detected team: $TEAM"
        ;;
    *)
        echo "Invalid team: $TEAM" && exit 1
        ;;
    esac

# Silent if owner is an owner of safe; otherwise fail, naming the other team if owner is one of its owners
check-owner $safe $owner $rpc_url $other_safe='' $other_team='':
    #!/usr/bin/env bash
    set -euo pipefail
    is_owner() { cast call "$1" "isOwner(address)(bool)" "$owner" -r "$rpc_url" 2>/dev/null || echo "unknown"; }
    case $(is_owner "$safe") in
    "true")
        exit 0
        ;;
    "false")
        echo -e "\033[1;31mERROR: $owner is not an owner of $safe\033[0m"
        if [ -n "$other_safe" ] && [ "$(is_owner "$other_safe")" = "true" ]; then
            echo -e "\033[1;33mIt is an owner of the $other_team Safe ($other_safe). Did you mean team=$other_team?\033[0m"
        fi
        ;;
    *)
        echo -e "\033[1;31mERROR: could not check whether $owner is an owner of $safe (RPC error)\033[0m"
        ;;
    esac
    exit 1

simulate version='':
    #!/usr/bin/env bash
    set -euo pipefail

    NETWORK={{NETWORK}}
    just check-network $NETWORK

    # The Tenderly link of an upgrade file, empty if it has none
    get_url() { jq -r '.simulation // empty' "$1"; }

    VERSION="{{version}}"

    if [ -z "$VERSION" ]; then
        echo "Tenderly Simulations (${NETWORK}):"
        echo ""
        for UPGRADE_FILE in upgrades/$NETWORK/[0-9][0-9]-*.json; do
            URL=$(get_url "$UPGRADE_FILE")
            if [ -n "$URL" ]; then
                VER=$(basename "$UPGRADE_FILE" .json)
                printf "  %-10s %s\n" "${VER#[0-9][0-9]-}:" "$URL"
            fi
        done
    else
        just check-version $VERSION
        URL=$(get_url upgrades/$NETWORK/[0-9][0-9]-$VERSION.json)
        if [ -n "$URL" ]; then
            echo "${VERSION}: ${URL}"
        else
            echo "Simulation URL inactive for ${NETWORK}/${VERSION}" && exit 0
        fi
    fi

# Decode a proposal call by call, down to every argument
decode $version:
    @./scripts/decode_calldata.sh "$version"

# Execute a proposal on a local fork, approved by its Safe's owners; needs no keys and sends nothing
simulate_fork version:
    #!/usr/bin/env bash
    set -euo pipefail
    just check-network {{NETWORK}}
    just check-version {{version}}
    UPGRADE_FILE=$(ls upgrades/{{NETWORK}}/[0-9][0-9]-{{version}}.json)
    proposal() { jq -er "$1" $UPGRADE_FILE; }

    # The parent Safe executes parent proposals, the cLabs Safe all others
    PARENT_NONCE=$(jq -r '.nonce.parent // empty' $UPGRADE_FILE)
    if [ -n "$PARENT_NONCE" ]; then
        SAFE=$PARENT_SAFE_ADDRESS
        NONCE=$PARENT_NONCE
    else
        SAFE=$CLABS_SAFE_ADDRESS
        NONCE=$(proposal .nonce.clabs)
    fi
    TX=($(proposal .target) $VALUE $(proposal .calldata) $(proposal .operation) \
        $SAFE_TX_GAS $BASE_GAS $GAS_PRICE $GAS_TOKEN $(proposal .refundReceiver))

    # Fork a few blocks back, so every node behind a load-balanced RPC has the fork block
    FORK=http://127.0.0.1:8555
    ! cast block-number -r $FORK >/dev/null 2>&1 || { echo "Port 8555 is in use; stop the process on it first" && exit 1; }
    anvil --fork-url $RPC_URL --fork-block-number $(($(cast block-number -r $RPC_URL) - 5)) --port 8555 --silent &
    ANVIL=$!
    trap "kill $ANVIL" EXIT
    until cast block-number -r $FORK >/dev/null 2>&1; do
        kill -0 $ANVIL # stop if anvil exited
        sleep 0.5
    done

    # Run at the proposal's nonce (storage slot 5), so the Safe tx hash is the one the signers sign
    cast rpc anvil_setStorageAt $SAFE 0x5 $(cast to-uint256 $NONCE) -r $FORK >/dev/null
    TX_HASH=$(cast call $SAFE "getTransactionHash($SAFE_TX,uint256)(bytes32)" "${TX[@]}" $NONCE -r $FORK)
    echo "Safe tx hash: $TX_HASH"

    # Threshold owners approve the hash on-chain. Each approval counts as a signature
    # (r = owner, s = 0, v = 1), and the Safe expects the signatures sorted by owner.
    THRESHOLD=$(cast call $SAFE "getThreshold()(uint256)" -r $FORK)
    OWNERS=$(cast call $SAFE "getOwners()(address[])" -r $FORK | tr -d '[] ' | tr ',' '\n' | tr A-F a-f | LC_ALL=C sort | head -n $THRESHOLD)
    SIGNATURES=0x
    for OWNER in $OWNERS; do
        cast rpc anvil_impersonateAccount $OWNER -r $FORK >/dev/null
        cast rpc anvil_setBalance $OWNER 0xde0b6b3a7640000 -r $FORK >/dev/null
        cast send --unlocked --from $OWNER $SAFE "approveHash(bytes32)" $TX_HASH -r $FORK >/dev/null
        SIGNATURES+=$(cast abi-encode "f(address,uint256)" $OWNER 0 | cut -c3-)01
    done
    cast send --unlocked --from $OWNER $SAFE "execTransaction($SAFE_TX,bytes)" "${TX[@]}" $SIGNATURES -r $FORK

sign version team hd_path='' grand_child='':
    #!/usr/bin/env bash
    set -euo pipefail

    NETWORK={{NETWORK}}
    just check-network $NETWORK

    VERSION={{version}}
    just check-version $VERSION

    TEAM={{team}}
    just check-team $TEAM

    HD_PATH="{{hd_path}}"
    GRAND_CHILD="{{grand_child}}"

    UPGRADE_FILE=$(ls upgrades/${NETWORK}/[0-9][0-9]-${VERSION}.json)
    proposal() { jq -er "$1" $UPGRADE_FILE; }
    TARGET=$(proposal .target)
    CALLDATA=$(proposal .calldata)
    OPERATION=$(proposal .operation)
    REFUND_RECEIVER=$(proposal .refundReceiver)

    # <safe> <to> <data> <operation> <nonce>: the EIP-712 data of a Safe tx; its keccak is the Safe tx hash.
    # Built locally so the RPC cannot change what is signed, then checked against the Safe's own encoding.
    tx_data() {
        local domain struct data
        domain=$(cast keccak "$(cast abi-encode "f(bytes32,uint256,address)" \
            "$(cast keccak "EIP712Domain(uint256 chainId,address verifyingContract)")" $CHAIN_ID $1)")
        struct=$(cast keccak "$(cast abi-encode "f(bytes32,address,uint256,bytes32,uint8,uint256,uint256,uint256,address,address,uint256)" \
            "$(cast keccak "SafeTx(address to,uint256 value,bytes data,uint8 operation,uint256 safeTxGas,uint256 baseGas,uint256 gasPrice,address gasToken,address refundReceiver,uint256 nonce)")" \
            $2 $VALUE "$(cast keccak $3)" $4 $SAFE_TX_GAS $BASE_GAS $GAS_PRICE $GAS_TOKEN $REFUND_RECEIVER $5)")
        data=0x1901${domain#0x}${struct#0x}
        [ "$data" = "$(cast call $1 "encodeTransactionData($SAFE_TX,uint256)(bytes)" \
            $2 $VALUE $3 $4 $SAFE_TX_GAS $BASE_GAS $GAS_PRICE $GAS_TOKEN $REFUND_RECEIVER $5 -r $RPC_URL)" ] \
            || { echo "ERROR: Safe $1 on $RPC_URL disagrees with the local EIP-712 data" >&2; exit 1; }
        echo $data
    }

    case $TEAM in
    "clabs")
        CHILD_SAFE_ADDRESS=$CLABS_SAFE_ADDRESS
        OTHER_TEAM="council"
        OTHER_SAFE_ADDRESS=$COUNCIL_SAFE_ADDRESS
        ;;
    "council")
        CHILD_SAFE_ADDRESS=$COUNCIL_SAFE_ADDRESS
        OTHER_TEAM="clabs"
        OTHER_SAFE_ADDRESS=$CLABS_SAFE_ADDRESS
        ;;
    esac
    CHILD_NONCE=$(jq -r ".nonce.$TEAM // empty" $UPGRADE_FILE)
    [ -n "$CHILD_NONCE" ] || { echo "$VERSION is not signed by team $TEAM" && exit 1; }

    # With a parent nonce, the parent Safe executes the proposal and the team Safe approves it.
    # Without one, the team Safe executes it directly.
    PARENT_NONCE=$(jq -r '.nonce.parent // empty' $UPGRADE_FILE)
    if [ -n "$PARENT_NONCE" ]; then
        PARENT_TX_DATA=$(tx_data $PARENT_SAFE_ADDRESS $TARGET $CALLDATA $OPERATION $PARENT_NONCE)
        PARENT_TX_HASH=$(cast keccak $PARENT_TX_DATA)
        echo "Parent tx hash: $PARENT_TX_HASH"
        CHILD_TX=($PARENT_SAFE_ADDRESS $(cast calldata 'approveHash(bytes32)' $PARENT_TX_HASH) $TX_CALL $CHILD_NONCE)
    else
        CHILD_TX=($TARGET $CALLDATA $OPERATION $CHILD_NONCE)
    fi
    CHILD_TX_DATA=$(tx_data $CHILD_SAFE_ADDRESS "${CHILD_TX[@]}")
    CHILD_TX_HASH=$(cast keccak $CHILD_TX_DATA)
    echo "Child tx hash: $CHILD_TX_HASH"
    echo "Child tx data: $CHILD_TX_DATA"

    if [ -n "${TEST_PK:-}" ]; then
        echo -e "\033[1;33mWARNING: signing with TEST_PK, not a Ledger\033[0m"
        SIGNER_ARGS=(-private-key "${TEST_PK:2}")
    else
        HD_PATH=${HD_PATH:-"m/44'/60'/0'/0/0"}
        SIGNER_ARGS=(-ledger -hd-paths "$HD_PATH")
        echo "Signing Ledger wallet under $HD_PATH derivation path..."
        SIGNER=$(./eip712sign "${SIGNER_ARGS[@]}" -address)
        SIGNER="${SIGNER##*Signer: }"
        # Stop before the Ledger signs anything if its account cannot sign for the Safe
        stop_unless_owner() {
            just check-owner "$@" || { echo "Check the team, grand_child, Ledger app and account index (HD path $HD_PATH)"; exit 1; }
        }
        stop_unless_owner $CHILD_SAFE_ADDRESS ${GRAND_CHILD:-$SIGNER} $RPC_URL $OTHER_SAFE_ADDRESS $OTHER_TEAM
        [ -z "$GRAND_CHILD" ] || stop_unless_owner $GRAND_CHILD $SIGNER $RPC_URL
    fi

    if [ -z "$GRAND_CHILD" ]; then
        LEVEL="child"
        TX_HASH=$CHILD_TX_HASH
        TX_DATA=$CHILD_TX_DATA
    else
        echo "Attempting to generate payload for grand child at: $GRAND_CHILD"
        GRAND_CHILD_VERSION=$(cast call $GRAND_CHILD "VERSION()(string)" -r $RPC_URL)
        GRAND_CHILD_NONCE=$(proposal .nonce.grand_child)
        echo "Detected grand child at version: $GRAND_CHILD_VERSION with nonce: $GRAND_CHILD_NONCE"

        GRAND_CHILD_TX=($CHILD_SAFE_ADDRESS $(cast calldata 'approveHash(bytes32)' $CHILD_TX_HASH) $TX_CALL $GRAND_CHILD_NONCE)
        LEVEL="grand child"
        TX_DATA=$(tx_data $GRAND_CHILD "${GRAND_CHILD_TX[@]}")
        TX_HASH=$(cast keccak $TX_DATA)
        echo "Grand child tx hash: $TX_HASH"
        echo "Grand child tx data: $TX_DATA"
    fi

    SIGNED=$(echo $TX_DATA | ./eip712sign "${SIGNER_ARGS[@]}")
    ACCOUNT=$(grep Signer <<<"$SIGNED")
    ACCOUNT="${ACCOUNT#Signer: }"
    echo "Your account is $ACCOUNT"

    SIG=$(grep Signature <<<"$SIGNED")
    SIG="${SIG#Signature: }"
    echo "Your signature for $LEVEL tx hash: $SIG"

    # Write out.json only if the Safe accepts the signature as an owner's
    SAFE=${GRAND_CHILD:-$CHILD_SAFE_ADDRESS}
    cast call $SAFE "checkNSignatures(bytes32,bytes,bytes,uint256)" $TX_HASH 0x 0x$SIG 1 -r $RPC_URL >/dev/null \
        || { echo "ERROR: Safe $SAFE rejects the signature of $ACCOUNT"; exit 1; }

    just create_json $VERSION $TX_HASH $TX_DATA $SIG $ACCOUNT

sign_ledger version team ledger_app account_index='0' grand_child='':
    #!/usr/bin/env bash
    set -euo pipefail

    LEDGER_APP="{{ledger_app}}"
    ACCOUNT_INDEX="{{account_index}}"

    case $LEDGER_APP in
    "celo")
        HD_PATH="m/44'/52752'/$ACCOUNT_INDEX'/0/0"
        ;;
    "eth")
        HD_PATH="m/44'/60'/$ACCOUNT_INDEX'/0/0"
        ;;
    *)
        echo "Invalid ledger_app: $LEDGER_APP. Must be 'celo' or 'eth'." && exit 1
        ;;
    esac

    # Empty TEST_PK, so neither the environment nor .env can replace the Ledger
    TEST_PK= just sign {{version}} {{team}} "$HD_PATH" {{grand_child}}

create_json version hash data sig account:
    echo "{\"version\": \"{{version}}\", \"network\": \"{{NETWORK}}\", \"hash\": \"{{hash}}\", \"data\": \"{{data}}\", \"sig\": \"{{sig}}\", \"account\": \"{{account}}\"}" > out.json

print_json grand_child='':
    #!/usr/bin/env bash
    set -euo pipefail
    GRAND_CHILD={{grand_child}}
    if [ -z ${GRAND_CHILD:-} ]; then
        echo -e "\033[1;33mCopy and forward following JSON to your facilitator:\033[0m"
    else
        echo -e \
            "\033[1;33mImportant! Your signer is a nested Gnosis Safe wallet.\n" \
            "Regular path supports structure: (Celo Multisig) > (Council Multisig) > (Hardware Wallet).\n" \
            "Your structure is as following: (Celo Multisig) > (Council Multisig) > (Nested Multisig) > (Your Wallet).\n" \
            "Ensure required number of members within your nested Gnosis Safe wallet will run this script.\n" \
            "Copy and forward full output of current script and following JSON to your facilitator:\033[0m"
    fi
    cat out.json | jq


