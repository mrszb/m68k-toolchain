#!/bin/bash
cd "$(dirname "$(realpath "$0")")" || exit 1

CONFIGURE="n"
CONFIG_FILE="ct-ng-m68k-config.txt"

# Default to the same crosstool-NG revision as the Docker build.
# Can be overridden through the environment.
CT_NG_VERSION="${CT_NG_VERSION:-f2fa51d9dbc47b5c1b8191af4eab003265c2812d}"

CROSSTOOL_BUILD_DIR=".crosstoolbuild"
CROSSTOOL_DIR=$(realpath ".crosstool")
CROSSCHAIN_BUILD_DIR=".crosschainbuild"


get_packager_used()
{
    PKG_MANAGER="none"

    if [ -x "$(command -v apt-get)" ]; then 
        PKG_MANAGER="apt-get"
    elif [ -x "$(command -v dnf)" ]; then
        PKG_MANAGER="dnf"
    fi 

    echo $PKG_MANAGER
}

need_package()
{
    REQUIRED_PKG=$1
    PKG_MANAGER=$(get_packager_used)

    if [ "$PKG_MANAGER" = "apt-get" ]; then
        PKG_OK=$(dpkg-query -W --showformat='${Status}\n' $REQUIRED_PKG|grep "install ok installed")

    elif [ "$PKG_MANAGER" = "dnf" ]; then
        # rpm -q only looks at installed packages, unlike "dnf list", which
        # also prints available ones (and dnf5 reads "installed" as a package
        # name). --whatprovides accepts virtual names, e.g. wget is provided
        # by wget2-wget on current Fedora.
        PKG_OK=$(rpm -q --whatprovides "$REQUIRED_PKG" 2>/dev/null | grep -v '^no package')
    fi 

    echo Checking for $REQUIRED_PKG: $PKG_OK
    if [ "" = "$PKG_OK" ]; then
        #echo "No $REQUIRED_PKG. Setting up $REQUIRED_PKG."
        sudo $PKG_MANAGER -y install $REQUIRED_PKG
    fi
}

prepare()
{
    # needed
    # INFO  :: Master packages: android-ndk autoconf automake avr-libc binutils bison cloog dtc duma elf2flt expat gcc gdb gettext glibc glibc-ports gmp gnuprumcu isl libelf libiconv libtool linux ltrace m4 make mingw-w64 moxiebox mpc mpfr musl ncurses newlib-nano newlib picolibc strace uClibc zlib

    tools=("autoconf" "automake" "flex" "bison" "gawk" "texinfo" "help2man" "unzip" "bzip2" "make" "patch" "git" "wget" "rsync")
    apt_libs=("libncurses-dev" "python3-dev")
    dnf_libs=("ncurses-devel" "python3-devel")
    apt_packages=("gcc" "g++" "xz-utils" "libtool-bin")
    dnf_packages=("gcc" "gcc-c++" "xz" "libtool" "curl")

    PKG_MANAGER=$(get_packager_used)
    if [ "$PKG_MANAGER" = "dnf" ]; then
        packages=("${tools[@]}" "${dnf_libs[@]}" "${dnf_packages[@]}")
    elif [ "$PKG_MANAGER" = "apt-get" ]; then
        packages=("${tools[@]}" "${apt_libs[@]}" "${apt_packages[@]}")
    else
        echo "No supported package manager (apt-get or dnf) found" >&2
        exit 1
    fi

    for i in "${packages[@]}"
    do
        need_package "$i"
    done
}

build_crosstool()
{
    prepare
    rm -rf ${CROSSTOOL_BUILD_DIR}
    git clone https://github.com/crosstool-ng/crosstool-ng ${CROSSTOOL_BUILD_DIR} || exit 1

    cd ${CROSSTOOL_BUILD_DIR} || exit 1
    git checkout "$CT_NG_VERSION" || exit 1
    ./bootstrap || exit 1
    ./configure --prefix=${CROSSTOOL_DIR} || exit 1

    make || exit 1
    make install || exit 1

    cd ..
    rm -rf ${CROSSTOOL_BUILD_DIR}
}

build_cross()
{
    rm -rf ${CROSSCHAIN_BUILD_DIR}
    mkdir ${CROSSCHAIN_BUILD_DIR}
    cp ct-ng-m68k-config.txt ${CROSSCHAIN_BUILD_DIR}/.config
    cp -a patches "${CROSSCHAIN_BUILD_DIR}/" || exit 1
    cd ${CROSSCHAIN_BUILD_DIR} || exit 1

    # Fedora 40+ ships wget2 as wget. It rejects --passive-ftp from
    # CT_DOWNLOAD_WGET_OPTIONS, so every download fails at once. Use curl
    # there; upgradeconfig below fills in CT_DOWNLOAD_CURL_OPTIONS.
    if wget --version 2>/dev/null | head -n1 | grep -q 'Wget2'; then
        echo "wget is wget2: downloading with curl"
        sed -i -e 's/^CT_DOWNLOAD_AGENT_WGET=y$/# CT_DOWNLOAD_AGENT_WGET is not set/' \
               -e 's/^# CT_DOWNLOAD_AGENT_CURL is not set$/CT_DOWNLOAD_AGENT_CURL=y/' .config
    fi

    ${CROSSTOOL_DIR}/bin/ct-ng upgradeconfig || exit 1

    if [[ "$CONFIGURE" =~ ^([yY][eE][sS]|[yY])$ ]]
    then
        ${CROSSTOOL_DIR}/bin/ct-ng help
        ${CROSSTOOL_DIR}/bin/ct-ng m68k-unknown-elf
        ${CROSSTOOL_DIR}/bin/ct-ng menuconfig
    else
        echo "using saved configuration"
    fi

    # crosstool-ng refuses to build with LD_LIBRARY_PATH set
    unset LD_LIBRARY_PATH
    ${CROSSTOOL_DIR}/bin/ct-ng build || exit 1
    cd ..
}

# ~/x-tools/m68k-elf -> ~/x-tools/m68k-elf-gcc-<version>-x64-linux
link_toolchain()
{
    GCC_VERSION=$(sed -n 's/^CT_GCC_VERSION="\(.*\)"$/\1/p' ${CROSSCHAIN_BUILD_DIR}/.config)
    TOOLCHAIN_NAME="m68k-elf-gcc-${GCC_VERSION}-x64-linux"
    XTOOLS_DIR="${HOME}/x-tools"

    if [ -z "$GCC_VERSION" ] || [ ! -d "${XTOOLS_DIR}/${TOOLCHAIN_NAME}" ]; then
        echo "Toolchain directory ${XTOOLS_DIR}/${TOOLCHAIN_NAME} not found" >&2
        exit 1
    fi

    ln -sfn "${TOOLCHAIN_NAME}" "${XTOOLS_DIR}/m68k-elf" || exit 1
    echo "${XTOOLS_DIR}/m68k-elf -> ${TOOLCHAIN_NAME}"
}

build_crosstool
build_cross
link_toolchain
echo "export PATH=${HOME}/x-tools/m68k-elf/bin:\$PATH"
