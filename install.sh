#!/bin/bash
set -euo pipefail

export LC_ALL=C

usage() {
    cat <<'EOF'
Usage: bash install.sh --check INPUTS
       sudo bash install.sh --install INPUTS

INPUTS (one or both complete pairs):
  --ffmpeg-dir DIR --ffmpeg-sums-sha256 HEX
      DIR is the ffmpeg.py out/ffmpeg directory containing SHA256SUMS,
      payload/bin, payload/lib/hivxe-ffmpeg, metadata and licenses.
      HEX is the independently trusted SHA-256 of SHA256SUMS.
  --oscam-bin FILE --oscam-sha256 HEX
      FILE is a local regular OSCam binary; HEX is its independently trusted SHA-256.

--check verifies input paths and file contents without running the payloads or
checking runtime compatibility. --install requires Debian 12/13 arm64 and root.
EOF
}

fail() { printf 'Error: %s\n' "$*" >&2; exit 1; }
cli_error() { printf 'Error: %s\n\n' "$*" >&2; usage >&2; exit 2; }

mode=
declare -A options=()
while (( $# )); do
    case "$1" in
        -h|--help) usage; exit 0 ;;
        --check|--install)
            [[ -z $mode ]] || cli_error 'Choose one mode.'
            mode=$1; shift ;;
        --ffmpeg-dir|--ffmpeg-sums-sha256|--oscam-bin|--oscam-sha256)
            [[ ! ${options[$1]+set} ]] || cli_error "Duplicate option: $1"
            [[ -n ${2:-} && $2 != --* ]] || cli_error "Missing value for $1"
            options[$1]=$2; shift 2 ;;
        *) cli_error "Unknown option: $1" ;;
    esac
done

[[ -n $mode ]] || cli_error 'Specify --check or --install.'
ffmpeg_dir=${options[--ffmpeg-dir]:-}
ffmpeg_sum=${options[--ffmpeg-sums-sha256]:-}
oscam_bin=${options[--oscam-bin]:-}
oscam_sum=${options[--oscam-sha256]:-}
[[ -n $ffmpeg_dir || -n $oscam_bin ]] || cli_error 'Specify a local payload and its expected SHA-256.'
hex='[0-9a-fA-F]{64}'
if [[ -n $ffmpeg_dir || -n $ffmpeg_sum ]]; then
    [[ -n $ffmpeg_dir && $ffmpeg_sum =~ ^${hex}$ ]] || cli_error 'FFmpeg requires a directory and a 64-digit hex digest.'
fi
if [[ -n $oscam_bin || -n $oscam_sum ]]; then
    [[ -n $oscam_bin && $oscam_sum =~ ^${hex}$ ]] || cli_error 'OSCam requires a file and a 64-digit hex digest.'
fi

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

regular_file() { [[ -f $1 && ! -L $1 ]]; }
exists() { [[ -e $1 || -L $1 ]]; }
verify_digest() {
    local actual
    actual=$(sha256sum < "$1") || fail "Cannot hash $3"
    [[ ${actual%% *} == "${2,,}" ]] || fail "SHA-256 mismatch: $3"
}

# Check every intermediate component below the selected output directory.
artifact_path() {
    local rel=$1 parent=$ffmpeg_dir
    while [[ $rel == */* ]]; do
        parent+=/${rel%%/*}
        [[ -d $parent && ! -L $parent ]] || fail "Missing or symlinked directory: $parent"
        rel=${rel#*/}
    done
}

private_lib=payload/lib/hivxe-ffmpeg
families=(avcodec avformat avdevice avfilter avutil swresample swscale)
family_re='avcodec|avformat|avdevice|avfilter|avutil|swresample|swscale'
lib_re="lib($family_re)\\.so\\.[0-9]+(\\.[0-9]+)*"
soname_re="^lib($family_re)\\.so\\.[0-9]+$"
declare -a ffmpeg_files=()

verify_ffmpeg() {
    local line rel src target key name family
    local entry_re="^($hex)  (.+)$"
    local name_re='^([A-Za-z0-9_.+-]+/)*[A-Za-z0-9_.+-]+$'
    local -A sums=() found_family=()
    ffmpeg_dir=$(realpath -s -- "$ffmpeg_dir")
    [[ -d $ffmpeg_dir && ! -L $ffmpeg_dir ]] || fail 'Invalid FFmpeg output directory.'
    regular_file "$ffmpeg_dir/SHA256SUMS" || fail 'Expected a regular SHA256SUMS in the FFmpeg output directory.'
    cp -- "$ffmpeg_dir/SHA256SUMS" "$work/ffmpeg.sums"
    verify_digest "$work/ffmpeg.sums" "$ffmpeg_sum" 'FFmpeg SHA256SUMS'
    tr -d '\000' < "$work/ffmpeg.sums" | cmp -s "$work/ffmpeg.sums" - || fail 'NUL in FFmpeg SHA256SUMS.'

    while IFS= read -r line || [[ -n $line ]]; do
        [[ $line =~ $entry_re ]] || fail 'Malformed FFmpeg SHA256SUMS entry.'
        key=${BASH_REMATCH[1]}
        rel=${BASH_REMATCH[2]}
        [[ $rel =~ $name_re && /$rel/ != */../* && /$rel/ != */./* ]] || fail 'Unsafe FFmpeg manifest path.'
        [[ ! ${sums[$rel]+set} ]] || fail "Duplicate FFmpeg manifest path: $rel"
        sums[$rel]=$key

        case "$rel" in
            payload/bin/hivxe-ffmpeg|payload/bin/hivxe-ffprobe) ffmpeg_files+=("$rel") ;;
            "$private_lib/"*)
                [[ ${rel##*/} =~ ^${lib_re}$ && ${rel%/*} == "$private_lib" ]] || fail "Unexpected library path: $rel"
                found_family[${BASH_REMATCH[1]}]=1
                ffmpeg_files+=("$rel") ;;
            metadata/*|licenses/*) ;;
            *) fail "Unexpected FFmpeg manifest path: $rel" ;;
        esac
    done < "$work/ffmpeg.sums"

    for rel in payload/bin/hivxe-ffmpeg payload/bin/hivxe-ffprobe; do
        [[ ${sums[$rel]+set} ]] || fail "Missing FFmpeg manifest entry: $rel"
    done
    for family in "${families[@]}"; do
        [[ ${found_family[$family]+set} ]] || fail "Missing FFmpeg library family: lib$family"
    done

    mkdir -p -- "$work/payload/bin" "$work/$private_lib"
    for rel in "${!sums[@]}"; do
        artifact_path "$rel"
        src=$ffmpeg_dir/$rel
        if [[ -L $src && $rel == "$private_lib/"* ]]; then
            # Accept only a versioned SONAME alias to its listed full-version
            # regular sibling. Stage verified bytes, never install the link.
            name=${rel##*/}
            target=$(readlink -n -- "$src" && printf '.') || fail "Cannot read alias: $rel"
            target=${target%.}
            [[ $name =~ $soname_re && $target == "$name."* && $target =~ ^${lib_re}$ ]] ||
                fail "Unsafe FFmpeg library alias: $rel"
            [[ ${sums[$private_lib/$target]+set} ]] || fail "Unlisted FFmpeg library alias target: $rel"
            src=$ffmpeg_dir/$private_lib/$target
        fi
        regular_file "$src" || fail "Not a regular FFmpeg artifact: $rel"
        case "$rel" in
            payload/*)
                cp -- "$src" "$work/$rel"
                verify_digest "$work/$rel" "${sums[$rel]}" "$rel" ;;
            *) verify_digest "$src" "${sums[$rel]}" "$rel" ;;
        esac
    done
    printf 'Verified FFmpeg manifest and its listed files.\n'
}

if [[ -n $ffmpeg_dir ]]; then verify_ffmpeg; fi
if [[ -n $oscam_bin ]]; then
    regular_file "$oscam_bin" || fail 'Expected a local regular OSCam binary, not a symlink.'
    cp -- "$oscam_bin" "$work/oscam"
    verify_digest "$work/oscam" "$oscam_sum" 'OSCam binary'
    printf 'Verified OSCam binary.\n'
fi
if [[ $mode == --check ]]; then exit 0; fi

[[ $EUID == 0 ]] || fail 'Use root or sudo for --install.'
[[ $(uname -m) == aarch64 && $(dpkg --print-architecture) == arm64 ]] || fail 'Installation requires arm64/aarch64.'
# Read only the host fields we need; never evaluate configuration as shell code.
awk -F= '
    $1 == "ID" { id = $2 }
    $1 == "VERSION_ID" { version = $2 }
    END { exit !(id ~ /^(debian|"debian")$/ && version ~ /^(12|13|"12"|"13")$/) }
' /etc/os-release || fail 'Installation requires Debian 12 or 13.'

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
source_payload=$script_dir/payload
config_names=(oscam.conf oscam.server oscam.user oscam.dvbapi)
new_unit=false
new_config=false
if [[ -n $ffmpeg_dir ]]; then
    [[ ! -L /usr/local/lib/hivxe-ffmpeg ]] || fail 'Refusing to install into a symlinked private library directory.'
    regular_file "$source_payload/bin/hivxe-transcode" || fail 'Missing checkout helper: payload/bin/hivxe-transcode.'
fi
if [[ -n $oscam_bin ]]; then
    [[ -d /run/systemd/system ]] || fail 'OSCam installation requires a running systemd.'
    unit_paths=$(systemctl show --property=UnitPath --value) || fail 'Cannot read systemd unit search paths.'
    [[ -n $unit_paths ]] || fail 'Systemd returned no unit search paths.'
    new_unit=true
    # UnitPath includes vendor and runtime units; a mask is also an existing unit.
    read -r -a unit_dirs <<< "$unit_paths"
    for dir in "${unit_dirs[@]}"; do
        if exists "$dir/oscam.service"; then new_unit=false; fi
    done
    if [[ $new_unit == true ]]; then
        regular_file "$source_payload/oscam/oscam.service" || fail 'Missing checkout template: payload/oscam/oscam.service.'
        new_config=true
        # A previous install may have deliberately omitted some config files.
        for path in /usr/local/etc/oscam.* /etc/oscam /etc/oscam.*; do
            if exists "$path"; then new_config=false; fi
        done
        if [[ $new_config == true ]]; then
            for name in "${config_names[@]}"; do
                regular_file "$source_payload/oscam/config/$name" || fail "Missing checkout template: $name"
            done
        fi
    fi
fi

packages=(libc6)
if [[ -n $ffmpeg_dir ]]; then packages+=(libdrm2 libudev1); fi
if [[ -n $oscam_bin ]]; then packages+=(libpcsclite1 libusb-1.0-0); fi
missing=()
for package in "${packages[@]}"; do
    status=$(dpkg-query -W -f='${Status}' "$package:arm64" 2>/dev/null) || status=
    if [[ $status != *' ok installed' ]]; then missing+=("$package:arm64"); fi
done
if (( ${#missing[@]} )); then
    apt-get update
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${missing[@]}"
fi

# Publish new configs/unit without replacing any existing name, even a symlink.
install_new() {
    local source=$1 dest=$2 mode=$3 scratch
    scratch=$(mktemp -- "${dest%/*}/.extra-install.XXXXXXXX")
    if ! install -m "$mode" -T -- "$source" "$scratch"; then
        rm -f -- "$scratch"
        fail "Cannot stage $dest"
    fi
    if ! ln -T -- "$scratch" "$dest"; then
        rm -f -- "$scratch"
        fail "Cannot create $dest without overwriting it"
    fi
    rm -f -- "$scratch"
}

install -d /usr/local/bin
if [[ -n $ffmpeg_dir ]]; then
    install -d /usr/local/lib/hivxe-ffmpeg
    for rel in "${ffmpeg_files[@]}"; do
        permissions=0644
        if [[ $rel == payload/bin/* ]]; then permissions=0755; fi
        install -m "$permissions" -T -- "$work/$rel" "/usr/local/${rel#payload/}"
    done
    install -m 0755 -T -- "$source_payload/bin/hivxe-transcode" /usr/local/bin/hivxe-transcode
fi

if [[ -n $oscam_bin ]]; then
    install -m 0755 -T -- "$work/oscam" /usr/local/bin/oscam
    if [[ $new_config == true ]]; then
        install -d /usr/local/etc
        for name in "${config_names[@]}"; do
            install_new "$source_payload/oscam/config/$name" "/usr/local/etc/$name" 0600
        done
    fi
    if [[ $new_unit == true ]]; then
        install_new "$source_payload/oscam/oscam.service" /etc/systemd/system/oscam.service 0644
        systemctl daemon-reload
    fi
    cat <<'EOF'
OSCam was not enabled, started, stopped or restarted. Review your configuration
and unit (including ExecStart). For USB smartcard readers (such as SCR3310),
install pcscd and libccid if needed: sudo apt-get install -y pcscd libccid
For a first start run: sudo systemctl start oscam.service
If upgrading a running service, restart it when ready: sudo systemctl restart oscam.service
EOF
fi
printf 'Installation complete.\n'
