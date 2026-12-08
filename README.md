# m68k-toolchain

## Native Cross (Debian / Ubuntu / Fedora / WSL)

`./m68k_cross_on_debian.sh`

The script:
- installs the build dependencies with `apt-get` or `dnf` (uses `sudo` only for missing packages)
- clones and builds [crosstool-NG](https://github.com/crosstool-ng/crosstool-ng) into `.crosstool/`
- builds the toolchain from `ct-ng-m68k-config.txt` (GCC 13, binutils 2.41, newlib 4.3) in `.crosschainbuild/`

The toolchain (target `m68k-elf`, default CPU `cpu32`) is installed in
`~/x-tools/m68k-elf-gcc-<gcc version>-x64-linux`, and the script points the
symlink `~/x-tools/m68k-elf` at it:

`export PATH=$HOME/x-tools/m68k-elf/bin:$PATH`

`m68k-elf-gcc --version`

Notes:
- the script unsets `LD_LIBRARY_PATH` for the build because crosstool-NG refuses to run with it set
- crosstool-NG is cloned from master, so `ct-ng upgradeconfig` may move to a newer point release in the same GCC series (e.g. 13.2 -> 13.5)
- the installed toolchain is read-only (`CT_PREFIX_DIR_RO`); use `chmod -R u+w` before deleting it by hand
- create `~/src` to cache downloaded source tarballs between builds
- the full build takes about 10 minutes on a 24-core machine

## Vagrant Cross

build

`export VAGRANT_LOG='info'`

`vagrant up`


in powershell:
`>PS`

`[Environment]::SetEnvironmentVariable("VAGRANT_LOG", "info", "User")`

`vagrant up --debug 2>&1 | Tee-Object -FilePath ".\vagrant.log`


run
`vagrant ssh`

`[vagrant@localhost ~]$ $CC -v`

## Docker Cross
Docker on Windows using Vagrant and accessible via Ubuntu on Windows (WSL)
[GitHub vagrant-wsl-docker](https://github.com/haxorof/vagrant-wsl-docker)

test it:

windows

`set DOCKER_HOST=tcp://127.0.0.1:2375`

`docker info`

build

`docker build -t m68kcross .`

`docker buildx build -t m68kcross:11.2 . --load --builder "$(docker buildx create --driver-opt env.BUILDKIT_STEP_LOG_MAX_SIZE=100000000 --driver-opt env.BUILDKIT_STEP_LOG_MAX_SPEED=10000000)"`

push
`docker image push mrszb/m68kcross:VER m68kcross:11.2`

`docker tag HASH mrszb/m68kcross:VER`

`docker push mrszb/m68kcross:VER`

run
`docker run -i -t m68kcross`

`docker run -i -t m68kcross  /bin/bash ./entry-point.sh`

`docker run -i -v /c/Users:/data -t m68kcross /bin/bash`
