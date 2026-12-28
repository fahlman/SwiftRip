# Used by the two scripts in the folder above this one.

# macOS 27 runs only on Apple silicon, so arm64 is the only architecture.
TOOLS_ARCH="arm64"

# How fetch-swiftrip-tools.zsh exits when the pinned package could not be downloaded.
# Any other failure means that a package is there but cannot be trusted or used.
PACKAGE_UNAVAILABLE_STATUS=69

require_file() {
    local file_path="$1"
    local label="${2:-file}"

    if [[ ! -f "$file_path" ]]; then
        echo "ERROR: Missing $label:" >&2
        echo "$file_path" >&2
        exit 1
    fi
}

require_executable() {
    local executable_path="$1"

    if [[ ! -x "$executable_path" ]]; then
        echo "ERROR: Missing executable:" >&2
        echo "$executable_path" >&2
        exit 1
    fi
}

require_value() {
    local name="$1"
    local value="$2"

    if [[ -z "$value" ]]; then
        echo "ERROR: Missing required value: $name" >&2
        exit 1
    fi
}

json_value() {
    local plist_path="$1"
    local key="$2"

    /usr/bin/plutil -extract "$key" raw -o - "$plist_path"
}

sha256_file() {
    local file_path="$1"

    /usr/bin/shasum -a 256 "$file_path" | /usr/bin/awk '{print $1}'
}
