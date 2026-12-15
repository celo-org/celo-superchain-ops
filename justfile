set dotenv-load := true

# Network selection (mainnet, sepolia)
NETWORK := env_var_or_default("NETWORK", "mainnet")

export VALUE := "0"
export TX_CALL := "0"
export TX_DELEGATECALL := "1"
export SAFE_TX_GAS := "0"
export BASE_GAS := "0"
export GAS_PRICE := "0"
export GAS_TOKEN := "0x0000000000000000000000000000000000000000"
export REFUND_RECEIVER := "0x95ffac468e37ddeef407ffef18f0cc9e86d8f13b"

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
    case $VERSION in
    "v2"|"v3"|"v4"|"v5"|"succ-v1"|"succ-v102"|"succ-v2"|"succ-v201"|"succ-v210"|"eigenda-cert-v3"|"succ-v220")
        echo "Detected version: $VERSION"
        ;;
    *)
        echo "Invalid version: $VERSION" && exit 1
        ;;
    esac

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

# Silent if owner is an owner of safe; otherwise warn and ask to continue
check-owner $safe $owner $rpc_url $other_safe='' $other_team='':
    #!/usr/bin/env bash
    set -euo pipefail
    is_owner() { cast call "$1" "isOwner(address)(bool)" "$owner" -r "$rpc_url" 2>/dev/null || echo "unknown"; }
    case $(is_owner "$safe") in
    "true")
        ;;
    "false")
        echo -e "\033[1;31mWARNING: $owner is NOT an owner of $safe\033[0m"
        if [ -n "$other_safe" ] && [ "$(is_owner "$other_safe")" = "true" ]; then
            echo -e "\033[1;33mIt is an owner of the $other_team Safe ($other_safe). Did you mean team=$other_team?\033[0m"
        fi
        # Prompt only in interactive runs; elsewhere the warning is enough
        if [ -t 0 ]; then
            read -r -p "Continue signing anyway? [y/N] " ANSWER
            [[ "$ANSWER" =~ ^[yY]$ ]] || { echo "Aborted."; exit 1; }
        fi
        ;;
    *)
        echo -e "\033[1;33mWARNING: could not verify whether $owner is an owner of $safe (RPC error)\033[0m"
        ;;
    esac

simulate version='':
    #!/usr/bin/env bash
    set -euo pipefail

    NETWORK={{NETWORK}}
    just check-network $NETWORK

    get_url() {
        case "${NETWORK}/$1" in
        "mainnet/v4")       echo "https://dashboard.tenderly.co/explorer/vnet/1baaac03-3928-48a7-99b6-2fdf0b2add6d/tx/0x962ef321746bb075a44226bdd645b469e761fb7dbdeb42869902b6e7ebc3b7ef" ;;
        "mainnet/v5")       echo "https://dashboard.tenderly.co/explorer/vnet/1baaac03-3928-48a7-99b6-2fdf0b2add6d/tx/0x833bca6071ad1cf1c82acbb58fccefe75e06978454431c0597819cb743363bbb" ;;
        "mainnet/succ-v2")  echo "https://dashboard.tenderly.co/explorer/vnet/1baaac03-3928-48a7-99b6-2fdf0b2add6d/tx/0xce7dc169f6885f8ca937135a562068e3444e6c7fc299ffb7e2341372ed006dda" ;;
        "mainnet/succ-v201") echo "https://dashboard.tenderly.co/explorer/vnet/6044ea35-ad95-4d0c-8440-135ccb38ba95/tx/0x0b1d4c6376df347fc937439862c65aebaa4dcb693ed785e3202f1591a4c88bcf" ;;
        "mainnet/succ-v210") echo "https://dashboard.tenderly.co/explorer/vnet/7682d855-f265-40df-abe0-b3b829eb824a/tx/0x96891cb8e0f89e77228ae0ca53ca4cf9c97c9bb162615eb11b506de1644734e4" ;;
        "mainnet/eigenda-cert-v3") echo "https://dashboard.tenderly.co/explorer/vnet/7f58af78-e2ba-4ef2-8cd1-6dd329723aee/tx/0x2792faf8a438323dfd76844ef9f5d6b346c677fbf1951430cb458883073c6fd7" ;;
        "mainnet/succ-v220") echo "https://dashboard.tenderly.co/explorer/vnet/06033781-b88b-4942-b821-fd5450c45439/tx/0xb5864c68c41725af58188e14a66c4624c5aa9b637c10748eab27485acc20b62b" ;;
        "mainnet/remove-challenger") echo "https://dashboard.tenderly.co/explorer/vnet/22e16a69-2e8a-46de-9f59-8f81074ef915/tx/0x9f1f3952d44291f69d67f70d643814fabb6026f5d102e325b8ad6078d6c8ff16" ;;
        *) echo "" ;;
        esac
    }

    VERSION="{{version}}"

    if [ -z "$VERSION" ]; then
        echo "Tenderly Simulations (${NETWORK}):"
        echo ""
        for VER in v2 v3 succ-v1 succ-v102 v4 v5 succ-v2 succ-v201 succ-v210 eigenda-cert-v3 succ-v220 remove-challenger; do
            URL=$(get_url "$VER")
            if [ -n "$URL" ]; then
                printf "  %-10s %s\n" "$VER:" "$URL"
            fi
        done
    else
        # remove-challenger is signed with ./remove-challenger.sh, so it is not a `just sign` version
        [ "$VERSION" = "remove-challenger" ] || just check-version $VERSION
        URL=$(get_url "$VERSION")
        if [ -n "$URL" ]; then
            echo "${VERSION}: ${URL}"
        else
            echo "Simulation URL inactive for ${NETWORK}/${VERSION}" && exit 0
        fi
    fi

sign version team hd_path='' grand_child='':
    #!/usr/bin/env bash
    set -euo pipefail

    NETWORK={{NETWORK}}
    just check-network $NETWORK

    case $NETWORK in
    "mainnet")
        PARENT_SAFE_ADDRESS="0x4092A77bAF58fef0309452cEaCb09221e556E112"
        CLABS_SAFE_ADDRESS="0x9Eb44Da23433b5cAA1c87e35594D15FcEb08D34d"
        COUNCIL_SAFE_ADDRESS="0xC03172263409584f7860C25B6eB4985f0f6F4636"
        RPC_URL="${RPC_URL:-https://ethereum.publicnode.com}"
        REFUND_RECEIVER="0x95ffac468e37ddeef407ffef18f0cc9e86d8f13b"
        ;;
    "sepolia")
        PARENT_SAFE_ADDRESS="0x009A6Ac23EeBe98488ED28A52af69Bf46F1C18cb"
        CLABS_SAFE_ADDRESS="0x769b480A8036873a2a5EB01FE39278e5Ab78Bb27"
        COUNCIL_SAFE_ADDRESS="0x3b00043E8C82006fbE5f56b47F9889a04c20c5d6"
        RPC_URL="${SEPOLIA_RPC_URL:-https://ethereum-sepolia-rpc.publicnode.com}"
        REFUND_RECEIVER="0x5e60d897Cd62588291656b54655e98ee73f0aabF"
        ;;
    esac

    VERSION={{version}}
    just check-version $VERSION

    TEAM={{team}}
    just check-team $TEAM

    HD_PATH="{{hd_path}}"
    GRAND_CHILD="{{grand_child}}"

    UPGRADE_FILE=$(ls upgrades/${NETWORK}/[0-9][0-9]-${VERSION}.json 2>/dev/null)
    if [ -z "$UPGRADE_FILE" ]; then echo "No upgrade file found for $VERSION" && exit 1; fi

    TARGET=$(cat $UPGRADE_FILE | jq -r .target)
    PARENT_CALLDATA=$(cat $UPGRADE_FILE | jq -r .calldata)
    PARENT_NONCE=$(cat $UPGRADE_FILE | jq -r .nonce.parent)
    REFUND_RECEIVER=$(jq -r --arg d "$REFUND_RECEIVER" '.refundReceiver // $d' $UPGRADE_FILE)
    PARENT_TX_HASH=$(cast call $PARENT_SAFE_ADDRESS \
        "getTransactionHash(address,uint256,bytes,uint8,uint256,uint256,uint256,address,address,uint256)(bytes32)" \
        $TARGET $VALUE $PARENT_CALLDATA $TX_DELEGATECALL $SAFE_TX_GAS $BASE_GAS $GAS_PRICE $GAS_TOKEN $REFUND_RECEIVER $PARENT_NONCE \
        -r $RPC_URL
    )
    echo "Parent tx hash: $PARENT_TX_HASH"

    CHILD_CALLDATA=$(cast calldata 'approveHash(bytes32)' $PARENT_TX_HASH)
    case $TEAM in
    "clabs")
        CHILD_SAFE_ADDRESS=$CLABS_SAFE_ADDRESS
        CHILD_NONCE=$(cat $UPGRADE_FILE | jq -r .nonce.clabs)
        OTHER_TEAM="council"
        OTHER_SAFE_ADDRESS=$COUNCIL_SAFE_ADDRESS
        ;;
    "council")
        CHILD_SAFE_ADDRESS=$COUNCIL_SAFE_ADDRESS
        CHILD_NONCE=$(cat $UPGRADE_FILE | jq -r .nonce.council)
        OTHER_TEAM="clabs"
        OTHER_SAFE_ADDRESS=$CLABS_SAFE_ADDRESS
        ;;
    esac
    CHILD_TX_HASH=$(cast call $CHILD_SAFE_ADDRESS \
        "getTransactionHash(address,uint256,bytes,uint8,uint256,uint256,uint256,address,address,uint256)(bytes32)" \
        $PARENT_SAFE_ADDRESS $VALUE $CHILD_CALLDATA $TX_CALL $SAFE_TX_GAS $BASE_GAS $GAS_PRICE $GAS_TOKEN $REFUND_RECEIVER $CHILD_NONCE \
        -r $RPC_URL
    )
    CHILD_TX_DATA=$(cast call $CHILD_SAFE_ADDRESS \
        "encodeTransactionData(address,uint256,bytes,uint8,uint256,uint256,uint256,address,address,uint256)(bytes)" \
        $PARENT_SAFE_ADDRESS $VALUE $CHILD_CALLDATA $TX_CALL $SAFE_TX_GAS $BASE_GAS $GAS_PRICE $GAS_TOKEN $REFUND_RECEIVER $CHILD_NONCE \
        -r $RPC_URL
    )
    echo "Child tx hash: $CHILD_TX_HASH"
    echo "Child tx data: $CHILD_TX_DATA"

    if [ -n "${TEST_PK:-}" ]; then
        SIGNER_ARGS=(-private-key "${TEST_PK:2}")
    else
        HD_PATH=${HD_PATH:-"m/44'/60'/0'/0/0"}
        SIGNER_ARGS=(-ledger -hd-paths "$HD_PATH")
        echo "Signing Ledger wallet under $HD_PATH derivation path..."
        SIGNER=$(./eip712sign "${SIGNER_ARGS[@]}" -address)
        SIGNER="${SIGNER##*Signer: }"
        just check-owner $CHILD_SAFE_ADDRESS ${GRAND_CHILD:-$SIGNER} $RPC_URL $OTHER_SAFE_ADDRESS $OTHER_TEAM
        if [ -n "${GRAND_CHILD:-}" ]; then just check-owner $GRAND_CHILD $SIGNER $RPC_URL; fi
    fi

    if [ -z ${GRAND_CHILD:-} ]; then
        echo $CHILD_TX_DATA | ./eip712sign "${SIGNER_ARGS[@]}" > .tmp
    else
        echo "Attempting to generate payload for grand child at: $GRAND_CHILD"
        GRAND_CHILD_VERSION=$(cast call $GRAND_CHILD "VERSION()(string)" -r $RPC_URL)
        GRAND_CHILD_NONCE=$(cat $UPGRADE_FILE | jq -r .nonce.grand_child)
        echo "Detected grand child at version: $GRAND_CHILD_VERSION with nonce: $GRAND_CHILD_NONCE"

        GRAND_CHILD_CALLDATA=$(cast calldata 'approveHash(bytes32)' $CHILD_TX_HASH)
        GRAND_CHILD_TX_HASH=$(cast call $GRAND_CHILD \
            "getTransactionHash(address,uint256,bytes,uint8,uint256,uint256,uint256,address,address,uint256)(bytes32)" \
            $CHILD_SAFE_ADDRESS $VALUE $GRAND_CHILD_CALLDATA $TX_CALL $SAFE_TX_GAS $BASE_GAS $GAS_PRICE $GAS_TOKEN $REFUND_RECEIVER $GRAND_CHILD_NONCE \
            -r $RPC_URL
        )
        GRAND_CHILD_TX_DATA=$(cast call $GRAND_CHILD \
            "encodeTransactionData(address,uint256,bytes,uint8,uint256,uint256,uint256,address,address,uint256)(bytes)" \
            $CHILD_SAFE_ADDRESS $VALUE $GRAND_CHILD_CALLDATA $TX_CALL $SAFE_TX_GAS $BASE_GAS $GAS_PRICE $GAS_TOKEN $REFUND_RECEIVER $GRAND_CHILD_NONCE \
            -r $RPC_URL
        )
        echo "Grand child tx hash: $GRAND_CHILD_TX_HASH"
        echo "Grand child tx data: $GRAND_CHILD_TX_DATA"

        echo $GRAND_CHILD_TX_DATA | ./eip712sign "${SIGNER_ARGS[@]}" > .tmp
    fi
    
    ACCOUNT=$(cat .tmp | grep Signer)
    ACCOUNT="${ACCOUNT#Signer: }"
    echo "Your account is $ACCOUNT"

    SIG=$(cat .tmp | grep Signature)
    SIG="${SIG#Signature: }"
    if [ -z ${GRAND_CHILD:-} ]; then
        echo "Your signature for child tx hash: $SIG"
    else
        echo "Your signature for grand child tx hash: $SIG"
    fi

    # Verify signer is an owner of the correct Safe
    if [ -z "${SKIP_SIGNER_CHECK:-}" ]; then
        if [ -z ${GRAND_CHILD:-} ]; then
            VERIFY_SAFE="$CHILD_SAFE_ADDRESS"
            VERIFY_LABEL="$TEAM Safe"
        else
            VERIFY_SAFE="$GRAND_CHILD"
            VERIFY_LABEL="grand child Safe ($GRAND_CHILD)"
        fi
        ACCOUNT_LOWER=$(echo "$ACCOUNT" | tr '[:upper:]' '[:lower:]')
        OWNERS=$(cast call "$VERIFY_SAFE" "getOwners()(address[])" -r $RPC_URL)
        OWNERS_LOWER=$(echo "$OWNERS" | tr '[:upper:]' '[:lower:]')
        if echo "$OWNERS_LOWER" | grep -q "$ACCOUNT_LOWER"; then
            echo "Signer is an owner of $VERIFY_LABEL ✓"
        else
            echo ""
            echo "ERROR: Account $ACCOUNT is NOT an owner of $VERIFY_LABEL ($VERIFY_SAFE)."
            echo "  You may be signing with the wrong Ledger account or derivation path."
            echo "  Owners: $OWNERS"
            rm -f .tmp
            exit 1
        fi
    fi

    if [ -z ${GRAND_CHILD:-} ]; then
        just create_json $VERSION $CHILD_TX_HASH $CHILD_TX_DATA $SIG $ACCOUNT
    else
        just create_json $VERSION $GRAND_CHILD_TX_HASH $GRAND_CHILD_TX_DATA $SIG $ACCOUNT
    fi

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

    just sign {{version}} {{team}} "$HD_PATH" {{grand_child}}

create_json version hash data sig account:
    echo "{\"version\": \"{{version}}\", \"network\": \"{{NETWORK}}\", \"hash\": \"{{hash}}\", \"data\": \"{{data}}\", \"sig\": \"{{sig}}\", \"account\": \"{{account}}\"}" > out.json

sign_basefee ledger_app account_index='0' min_base_fee_wei='50000000000' da_scalar='1':
    ./sign-basefee.sh --ledger-app {{ledger_app}} --account-index {{account_index}} --min-base-fee {{min_base_fee_wei}} --da-scalar {{da_scalar}}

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


