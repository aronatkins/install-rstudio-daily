#!/usr/bin/env bash
#
# Installs the latest RStudio daily desktop build for OSX/macOS and Ubuntu
#
# https://support.rstudio.com/hc/en-us/articles/203842428-Getting-the-newest-RStudio-builds

set -e

# A version like 2022.01.0-daily+294 will have a filename/URL like
# RStudio-2022.01.0-daily-294.dmg. There was a brief period of time when the
# URL contained the plus (which required escaping).

# From URL-form to version-form.
# 2022.07.0-548 => 2022.07.0+548
# 2022.10.0-daily-9 => 2022.10.0-daily+9
dailyplus() {
    sed -e 's/-\([0-9]*\)$/+\1/'
}

# From version-form to URL-form.
# 2022.07.0+548 => 2022.07.0-548
# 2022.10.0-daily+9 => 2022.10.0-daily-9
dailyunplus() {
    sed -e 's/+\([0-9]*\)$/-\1/'
}

installed_macos_version() {
    PLIST="/Applications/RStudio.app/Contents/Info.plist"
    if [ -f "${PLIST}" ] ; then
        # Maybe CFBundleShortVersionString or CFBundleVersion?
        INSTALLED_VERSION=$(defaults read "${PLIST}" CFBundleLongVersionString)
        echo "${INSTALLED_VERSION}"
        return
    fi
    echo "none"
}

install_macos_daily() {
    FORCE="$1"
    REQUESTED_VERSION="$2"

    JSON=$(curl -s https://dailies.rstudio.com/rstudio/latest/index.json)
    LATEST_URL=$(echo "${JSON}" | jq -r .products.electron.platforms.macos.link)
    LATEST_VERSION=$(echo "${JSON}" | jq -r .products.electron.platforms.macos.version)
    LATEST_URL_VERSION=$(echo "${LATEST_VERSION}" | dailyunplus)

    echo "Latest version:    ${LATEST_VERSION}"

    REQUESTED_URL="${LATEST_URL}"
    if [ -z "${REQUESTED_VERSION}" ] ; then
        REQUESTED_VERSION="${LATEST_VERSION}"
    elif [ "${REQUESTED_VERSION}" != "${LATEST_VERSION}" ] ; then
        echo "Requested version: ${REQUESTED_VERSION}"
        REQUESTED_URL_VERSION=$(echo "${REQUESTED_VERSION}" | dailyunplus)
        # shellcheck disable=SC2001
        REQUESTED_URL=$(echo "${LATEST_URL}" | sed -e "s|${LATEST_URL_VERSION}|${REQUESTED_URL_VERSION}|")
    fi

    INSTALLED_VERSION=$(installed_macos_version)
    echo "Installed version: ${INSTALLED_VERSION}"
    if [ "${REQUESTED_VERSION}" == "${INSTALLED_VERSION}" ] ; then
        if [ "${FORCE}" == "yes" ] ; then
            echo "RStudio ${REQUESTED_VERSION} is already installed. Forcing re-installation."
        else
            echo "RStudio ${REQUESTED_VERSION} is already installed. Use '-f' to force re-installation."
            exit 0
        fi
    fi
    
    install_macos_url "${REQUESTED_URL}"
}

install_macos_url() {
    REQUESTED_URL="$1"

    echo "Downloading: ${REQUESTED_URL}"

    cd /tmp

    TARGET=$(basename "${REQUESTED_URL}")
    # Volume name mirrors the DMG filename without extension.
    # Simpler than parsing hdiutil output.
    VOLUME_NAME=$(basename "${TARGET}" .dmg)
    VOLUME_MOUNT="/Volumes/${VOLUME_NAME}"

    curl -L --fail -o "${TARGET}" "${REQUESTED_URL}"

    echo "Attaching to image: ${TARGET}"
    hdiutil attach -readonly -quiet "${TARGET}"

    echo "Removing existing installation (if any)."
    rm -rf /Applications/RStudio.app

    echo "Installing into: /Applications/RStudio.app"
    cp -R "${VOLUME_MOUNT}/RStudio.app" /Applications

    echo "Detaching from image: ${VOLUME_MOUNT}"
    hdiutil detach -quiet "${VOLUME_MOUNT}"

    echo "Removing download: ${TARGET}"
    rm "${TARGET}"

    echo
    echo "Installed RStudio from volume ${VOLUME_NAME} as /Applications/RStudio.app"
}

install_ubuntu() {
    DISTRIBUTION="$1"
    REQUESTED_VERSION="$2"

    JSON=$(curl -s https://dailies.rstudio.com/rstudio/latest/index.json)
    DIST_JSON=$(echo "${JSON}" | jq --arg distribution "${DISTRIBUTION}" '.products.electron.platforms[$distribution] // empty')
    if [ -z "${DIST_JSON}" ] ; then
        echo "No daily build is available for ${DISTRIBUTION}."
        exit 1
    fi
    LATEST_URL=$(echo "${DIST_JSON}" | jq -r '.link')
    LATEST_VERSION=$(echo "${DIST_JSON}" | jq -r '.version')
    LATEST_URL_VERSION=$(echo "${LATEST_VERSION}" | dailyunplus)

    echo "Latest version:    ${LATEST_VERSION}"

    REQUESTED_URL="${LATEST_URL}"
    if [ -z "${REQUESTED_VERSION}" ] ; then
        REQUESTED_VERSION="${LATEST_VERSION}"
    elif [ "${REQUESTED_VERSION}" != "${LATEST_VERSION}" ] ; then
        echo "Requested version: ${REQUESTED_VERSION}"
        REQUESTED_URL_VERSION=$(echo "${REQUESTED_VERSION}" | dailyunplus)
        # shellcheck disable=SC2001
        REQUESTED_URL=$(echo "${LATEST_URL}" | sed -e "s|${LATEST_URL_VERSION}|${REQUESTED_URL_VERSION}|")
    fi

    PACKAGE=$(basename "${REQUESTED_URL}")
    TARGET="/tmp/${PACKAGE}"
    
    echo "Downloading daily build from: ${REQUESTED_URL}"
    if [ -x /usr/bin/curl ] ; then
        curl -L --fail -o "${TARGET}" "${REQUESTED_URL}"
    elif [ -x /usr/bin/wget ] ; then
        wget -O "${TARGET}" "${REQUESTED_URL}"
    else
        echo "Unable to obtain the RStudio package: cannot find 'curl' or 'wget'"
        exit 1
    fi

    echo "Installing ${TARGET}"
    LAUNCH=""
    if [[ $(whoami) != "root" ]]; then
        LAUNCH="sudo"
    fi
    ${LAUNCH} apt install -y "${TARGET}"

    rm "${TARGET}"
}

help() {
    echo "$0 [-h] [-s] [-f]"
    echo ""
    echo "Install the most recent RStudio build. Supports macOS and Ubuntu."
    echo ""
    echo "Arguments:"
    echo "  -f, --force   Force installation when the same version is already"
    echo "                installed (macOS only)."
    echo "  -h, --help    Display this help text and exit."
}

FORCE="no"
ARGS=()
for arg in "$@"; do
    case $arg in
        -f|--force)
            FORCE="yes"
            ;;
        -h|--help)
            help
            exit
            ;;
        -*)
            echo "Unknown option: ${arg}"
            exit 1
            ;;
        *)
            ARGS+=("${arg}")
            ;;
    esac
done

VERSION=
if [[ ${#ARGS[@]} -eq 1 ]]; then
    VERSION="${ARGS[0]}"
elif [[ ${#ARGS[@]} -ne 0 ]]; then
    echo "Only one (optional) version argument is supported."
    exit 1
fi

if [[ $(uname -s) = "Darwin" ]]; then
    install_macos_daily "${FORCE}" "${VERSION}"
elif grep -qx "ID=ubuntu" /etc/os-release 2>/dev/null ; then
    CODENAME=$(grep "^VERSION_CODENAME=" /etc/os-release | cut -d= -f2)
    ARCH=$(dpkg --print-architecture)
    install_ubuntu "${CODENAME}-${ARCH}" "${VERSION}"
else
    echo "This script only works on OSX/macOS and Ubuntu Linux."
    exit 1
fi
