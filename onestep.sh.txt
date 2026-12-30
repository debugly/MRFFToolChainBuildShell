#!/bin/zsh

# https://stackoverflow.com/questions/4916492/git-describe-fails-with-fatal-no-names-found-cannot-describe-anything
# git describe --tags --always | awk -F . '{printf "RELEASE_VERSION=%s.%d",$1,$2+1}' | xargs > constants.env
# git describe --tags --always | awk -F - '{printf "RELEASE_VERSION=V1.0-%s",$NF}' | xargs > constants.env

set -e
set -o pipefail

CONFIG_FILE="./configs/libs/${1}.sh"
if [[ -L "$CONFIG_FILE" ]]; then
    REAL_CONFIG_FILE=$(realpath "$CONFIG_FILE")
    CONFIG_BASE=$(basename "$REAL_CONFIG_FILE")
    export CONFIG_NAME="${CONFIG_BASE%.sh}"
else
    export CONFIG_NAME=$1
fi
export PLAT=$2
export MR_PLAT=$PLAT

if [[ -n $3 && "$3" == 'true' ]];then
    export DRAFT=1
else
    export DRAFT=
fi

if [[ -n $4 && "$4" == 'true' ]];then
    export VERBOSE=1 
else
    export VERBOSE=
fi

export HOMEBREW_NO_AUTO_UPDATE=1
export RELEASE_DATE=${MR_RELEASE_DATE:-$(TZ=UTC-8 date +'%y%m%d%H%M%S')}

source ./configs/libs/${CONFIG_NAME}.sh
export RELEASE_VERSION=$GIT_REPO_VERSION
export TAG=${CONFIG_NAME}-${RELEASE_VERSION}-${RELEASE_DATE}

export TITLE="👏👏${CONFIG_NAME}-${PLAT}-${RELEASE_VERSION}"

ROOT_DIR=$PWD
DIST_DIR=$ROOT_DIR/build/dist
mkdir -p $DIST_DIR

# Capture versions before compilation and upgrade can change config tags.
RELEASE_NOTES_FILE="$ROOT_DIR/build/${CONFIG_NAME}-${PLAT}-release-notes.md"
function generate_dependency_notes()
{
    local platforms
    case $PLAT in
        all) platforms=(ios macos tvos android ohos) ;;
        apple) platforms=(ios macos tvos) ;;
        *) platforms=("$PLAT") ;;
    esac

    local platform label records dependency_platform dependency tag key
    records=$(zsh .github/workflows/install-dependencies.sh "$CONFIG_NAME" "$PLAT" --list)
    : > "$RELEASE_NOTES_FILE"
    for platform in "${platforms[@]}"; do
        local heading_written=0
        while read -r dependency_platform dependency; do
            [[ -n "$dependency" && "$dependency_platform" == "$platform" ]] || continue
            key="PRE_COMPILE_TAG_${(U)platform}"
            tag=$(
                unset "$key"
                source "./configs/libs/${dependency}.sh"
                print -r -- "${(P)key}"
            )
            if [[ -z "$tag" ]]; then
                echo "Missing $key in configs/libs/${dependency}.sh" >&2
            fi
            if (( ! heading_written )); then
                case $platform in
                    ios) label=iOS ;;
                    macos) label=macOS ;;
                    tvos) label=tvOS ;;
                    android) label=Android ;;
                    ohos) label=OHOS ;;
                    *) label=$platform ;;
                esac
                printf '%s %s deps:\n' "$label" "$CONFIG_NAME" >> "$RELEASE_NOTES_FILE"
                heading_written=1
            fi
            if [[ -z "$tag" ]]; then
                printf -- '- %s (%s is not configured)\n' "$dependency" "$key" >> "$RELEASE_NOTES_FILE"
                continue
            fi
            printf -- '- [%s](https://github.com/debugly/MRFFToolChainBuildShell/releases/tag/%s)\n' "$tag" "$tag" >> "$RELEASE_NOTES_FILE"
        done <<< "$records"
        if (( heading_written )); then
            printf '\n' >> "$RELEASE_NOTES_FILE"
        fi
    done
}

generate_dependency_notes
zsh .github/workflows/toolchain-notes.sh "$PLAT" >> "$RELEASE_NOTES_FILE"

function init_platform
{
    local plat=$1
    echo "---init $plat src--------------------------------------"
    bash ./main.sh init -p $plat -l ${CONFIG_NAME}
    
    echo "---generate src log--------------------------------------"
    cd build/src/$plat
    ls | awk -F ' ' '{printf "echo %s\n echo -------------\ngit -C %s log -n 1 | cat\n",$0,$0}' | bash > "$DIST_DIR/compile-${CONFIG_NAME}-${plat}.log"
    cd $ROOT_DIR
}

function compile_ios_platform
{
    echo "---do compile ios libs--------------------------------------"

    local log_file="$DIST_DIR/compile-${CONFIG_NAME}-ios.log"

    if [[ $VERBOSE ]];then
        bash ./main.sh compile -p ios -c build -l ${CONFIG_NAME} 2>&1 | tee -a "$log_file"
    else
        bash ./main.sh compile -p ios -c build -l ${CONFIG_NAME} >> "$log_file" 2>&1
    fi
         
    cd build/product/ios/universal
    zip -ryq $DIST_DIR/${CONFIG_NAME}-ios-universal-${RELEASE_VERSION}.zip ./*
    
    cd ../universal-simulator
    zip -ryq $DIST_DIR/${CONFIG_NAME}-ios-universal-simulator-${RELEASE_VERSION}.zip ./*
    cd $ROOT_DIR
}

function compile_macos_platform
{
    echo "---do compile macos libs--------------------------------------"
    
    local log_file="$DIST_DIR/compile-${CONFIG_NAME}-macos.log"

    local extra_args=""

    if [[ $VERBOSE ]];then
        bash ./main.sh compile -p macos -c build -l ${CONFIG_NAME} $extra_args 2>&1 | tee -a "$log_file"
    else
        bash ./main.sh compile -p macos -c build -l ${CONFIG_NAME} $extra_args >> "$log_file" 2>&1
    fi

    # Copy the architecture-specific binaries if they were compiled
    if [[ "$ENABLE_BIN" == "1" ]]; then
        mkdir -p build/product/macos/universal/${LIB_NAME}/bin
        for arch in arm64 x86_64; do
            local bin_dir="build/product/macos/${LIB_NAME}-${arch}/bin"
            if [ -d "$bin_dir" ]; then
                for bin_path in "$bin_dir"/*; do
                    if [ -f "$bin_path" ]; then
                        local bin=$(basename "$bin_path")
                        # 1. Copy to universal folder before zipping
                        cp "$bin_path" "build/product/macos/universal/${LIB_NAME}/bin/$bin-macos-${arch}"
                        echo "Copied $bin_path to build/product/macos/universal/${LIB_NAME}/bin/$bin-macos-${arch}"

                        # 2. Copy to release assets directory
                        cp "$bin_path" "$DIST_DIR/$bin-macos-${arch}"
                        echo "Copied $bin_path to $DIST_DIR/$bin-macos-${arch}"
                    fi
                done
            fi
        done
    fi

    cd build/product/macos/universal
    zip -ryq $DIST_DIR/${CONFIG_NAME}-macos-universal-${RELEASE_VERSION}.zip ./*
    cd $ROOT_DIR
}

function compile_tvos_platform
{
    echo "---do compile tvos libs--------------------------------------"

    local log_file="$DIST_DIR/compile-${CONFIG_NAME}-tvos.log"

    if [[ $VERBOSE ]];then
        bash ./main.sh compile -p tvos -c build -l ${CONFIG_NAME} 2>&1 | tee -a "$log_file"
    else
        bash ./main.sh compile -p tvos -c build -l ${CONFIG_NAME} >> "$log_file" 2>&1
    fi     

    cd build/product/tvos/universal
    zip -ryq $DIST_DIR/${CONFIG_NAME}-tvos-universal-${RELEASE_VERSION}.zip ./*
    
    cd ../universal-simulator
    zip -ryq $DIST_DIR/${CONFIG_NAME}-tvos-universal-simulator-${RELEASE_VERSION}.zip ./*
    cd $ROOT_DIR
}


function compile_android_platform
{
    echo "---do compile android libs--------------------------------------"
    
    local log_file="$DIST_DIR/compile-${CONFIG_NAME}-android.log"
    
    if [[ $VERBOSE ]];then
        bash ./main.sh compile -p android -c build -l ${CONFIG_NAME} 2>&1 | tee -a "$log_file"
    else
        bash ./main.sh compile -p android -c build -l ${CONFIG_NAME} >> "$log_file" 2>&1
    fi

    cd build/product/android/universal
    zip -ryq $DIST_DIR/${CONFIG_NAME}-android-universal-${RELEASE_VERSION}.zip ./*
    cd $ROOT_DIR
}

function compile_ohos_platform
{
    echo "---do compile ohos libs--------------------------------------"
    
    local log_file="$DIST_DIR/compile-${CONFIG_NAME}-ohos.log"
    
    if [[ $VERBOSE ]];then
        bash ./main.sh compile -p ohos -c build -l ${CONFIG_NAME} 2>&1 | tee -a "$log_file"
    else
        bash ./main.sh compile -p ohos -c build -l ${CONFIG_NAME} >> "$log_file" 2>&1
    fi

    cd build/product/ohos/universal
    zip -ryq $DIST_DIR/${CONFIG_NAME}-ohos-universal-${RELEASE_VERSION}.zip ./*
    cd $ROOT_DIR
}

function make_xcfmwk_bundle()
{
    echo "---skip apple xcframework--------------------------------------"
    # echo "---Zip apple xcframework--------------------------------------"
    # cd build/product/xcframework
    # zip -ryq $DIST_DIR/${CONFIG_NAME}-apple-xcframework-${RELEASE_VERSION}.zip ./*
    # cd $ROOT_DIR
}

# 定义跨平台sed函数（与 tools/export-*-host-env.sh 中一致）
my_sed_i() {
    if [[ "$(uname)" == "Darwin" ]]; then
        sed -i '' "$@"
    else
        sed -i "$@"
    fi
}

function replace_tag()
{
    local file=$1 key=$2
    if grep -q "^export $key=" "$file"; then
        my_sed_i "s/^export $key=.*/export $key=$TAG/" "$file"
    else
        [ -n "$(tail -c1 "$file")" ] && echo "" >> "$file"
        echo "export $key=$TAG" >> "$file"
    fi
}

function upgrade()
{
    local file="configs/libs/${CONFIG_NAME}.sh"
    local branch base attempt platform
    local -a platforms ignored
    case $PLAT in
        apple) platforms=(IOS MACOS TVOS) ;;
        all) platforms=(IOS MACOS TVOS ANDROID OHOS) ;;
        ios|macos|tvos|android|ohos) platforms=("${(U)PLAT}") ;;
        *) echo "Unknown platform: $PLAT" >&2; return 1 ;;
    esac

    # Only unrelated platform tags may change in this config during the build.
    for platform in IOS MACOS TVOS ANDROID OHOS; do
        if (( ! ${platforms[(Ie)$platform]} )); then
            ignored+=("-I^export PRE_COMPILE_TAG_${platform}=")
        fi
    done

    branch=$(git symbolic-ref --short HEAD)
    git diff --quiet HEAD -- "$file" || return 1
    for attempt in {1..5}; do
        base=$(git rev-parse HEAD)
        git fetch --no-tags origin "refs/heads/$branch"
        if ! git diff --quiet "${ignored[@]}" "$base" FETCH_HEAD -- "$file"; then
            echo "$file changed during build for $PLAT. Rebuild from the latest commit." >&2
            return 1
        fi
        git merge --ff-only FETCH_HEAD
        base=$(git rev-parse HEAD)
        for platform in "${platforms[@]}"; do
            replace_tag "$file" "PRE_COMPILE_TAG_$platform"
        done
        git commit --only -m "upgrade $CONFIG_NAME to $TAG for $PLAT by cd" -- "$file"
        if git push origin "HEAD:refs/heads/$branch"; then
            return 0
        fi

        # Discard only our generated commit. Reapply the keys on the new tip
        # instead of rebasing a patch across adjacent platform lines.
        git reset --keep "$base"
        if (( attempt < 5 )); then
            echo "Push failed, refreshing $branch before retrying ($attempt/5)" >&2
            sleep "$attempt"
        fi
    done
    return 1
}

function publish()
{
        # 并行编译 job 只产出 artifact，发布统一在 publish job 做
        if [[ -n "$MR_SKIP_PUBLISH" ]]; then
            echo "---Skip publish (MR_SKIP_PUBLISH)--------------------------------------"
            return 0
        fi
    echo "---Create Release--------------------------------------"
    local release_args=()
    if [[ $DRAFT ]]; then
        release_args+=(--draft)
    else
        upgrade
    fi
    local target_commit=$(git rev-parse HEAD)
    local changelog
    changelog=$(gh api --method POST 'repos/{owner}/{repo}/releases/generate-notes' \
        -f tag_name="$TAG" -f target_commitish="$target_commit" --jq '.body')
    local combined_notes_file="${RELEASE_NOTES_FILE%.md}-with-changelog.md"
    {
        cat "$RELEASE_NOTES_FILE"
        python3 .github/workflows/artifact-notes.py "$DIST_DIR" "$PLAT"
        printf '\n## Changelog\n\n%s\n' "$changelog"
    } > "$combined_notes_file"
    gh release create "$TAG" --target "$target_commit" -t "$TITLE" $DIST_DIR/* --notes-file "$combined_notes_file" "${release_args[@]}"
}

function main()
{
        # publish job：build/dist 已由 artifact 汇总，只发布不编译
        if [[ -n "$MR_PUBLISH_ONLY" ]]; then
            publish
            return 0
        fi
    case $PLAT in
        ios)
            init_platform $PLAT
            compile_ios_platform
            make_xcfmwk_bundle
            publish
        ;;
        macos)
            init_platform $PLAT
            compile_macos_platform
            make_xcfmwk_bundle
            publish
        ;;
        tvos)
            init_platform $PLAT
            compile_tvos_platform
            make_xcfmwk_bundle
            publish
        ;;
        apple)
            init_platform ios
            compile_ios_platform
            init_platform macos
            compile_macos_platform
            init_platform tvos
            compile_tvos_platform
            make_xcfmwk_bundle
            publish
        ;;
        android)
            init_platform $PLAT
            compile_android_platform
            publish
        ;;
        ohos)
            init_platform $PLAT
            compile_ohos_platform
            publish
        ;;
        all)
            init_platform ios
            compile_ios_platform
            init_platform macos
            compile_macos_platform
            init_platform tvos
            compile_tvos_platform
            make_xcfmwk_bundle

            init_platform android
            compile_android_platform

            init_platform ohos
            compile_ohos_platform

            publish
        ;;
    esac
}

main