#!/bin/sh

# Check for config modification file
if [ ! -f "config_modification.json" ]; then
  echo "Error: config_modification.json not found!"
  exit 1
fi

# Platform list: use platforms.json if one was mounted into the container,
# otherwise build it from Synology's archive (archive.synology.com).
# Set DSM_VERSION (e.g. 7.2) to use sources for that DSM release instead of the newest.
if [ ! -f "platforms.json" ]; then
  echo "Discovering platforms from archive.synology.com${DSM_VERSION:+ for DSM $DSM_VERSION}..."
  if ! python3 discover_platforms.py ${DSM_VERSION:+--dsm "$DSM_VERSION"} > platforms.json; then
    rm -f platforms.json
    echo "Error: could not get the platform list from archive.synology.com"
    exit 1
  fi
fi

# Check for platform ENV variable
if [ -z "$PLATFORM" ]; then
  echo "Error: PLATFORM is not set!"
  echo "Use one of the following platforms:"
  echo
  jq -r 'keys[]' platforms.json
  exit 1
fi

if ! jq -e --arg PLATFORM "$PLATFORM" 'has($PLATFORM)' platforms.json > /dev/null; then
  echo "Error: unknown platform '$PLATFORM'${DSM_VERSION:+ for DSM $DSM_VERSION}"
  echo "Use one of the following platforms:"
  echo
  jq -r 'keys[]' platforms.json
  exit 1
fi

echo "PLATFORM is set to: $PLATFORM"
jq --arg PLATFORM "$PLATFORM" '.[$PLATFORM] | {kernel, toolchain}' platforms.json

# read all the values from the platforms file.
export $(jq -r --arg PLATFORM "$PLATFORM" '.[$PLATFORM] | to_entries | map("SYNO_\(.key)=\(.value)") | .[]' platforms.json)


# check we're running the correct image
if [ "$SYNO_VERSION" = "3" ]; then
    if [ "$IMAGE_TYPE" = "standard" ]; then
        echo
        echo "Running on [$IMAGE_TYPE] Docker Image"
        echo "Error: You need to use the LEGACY docker image for compiling on 3.x kernels"
        echo "re-build the image using the Dockerfile_legacy Dockerfile."
        echo "  docker build --no-cache -t compile_legacy_modules -f ./Dockerfile_legacy . "
        echo
        echo "then compile with the compile_legacy_modules image instead"
        echo
        exit 1
    fi
elif [ "$IMAGE_TYPE" = "legacy" ]; then
         echo
         echo "Running on [$IMAGE_TYPE] Docker Image"
         echo "Error: You need to use the STANDARD docker image for compiling on kernels other than 3.x"
         echo "re-build the image using the regular Dockerfile."
         echo "  docker build --no-cache -t compile_modules . "
         echo
         echo "then compile with the compile_modules image instead"
         echo
         exit 1
fi

#------------------------------------------------------

echo
echo "Setup toolkit..."
echo
git clone https://github.com/SynologyOpenSource/pkgscripts-ng
cd pkgscripts-ng || exit 1

# Use the build environment for the DSM release the sources came from (e.g. 7.4-90080 -> DSM7.4).
# Synology sometimes publishes sources before the matching pkgscripts-ng branch,
# so fall back to the newest DSM 7 branch when there isn't one yet.
# A mounted platforms.json may have no "release" field, so read it from the kernel URL then.
RELEASE=${SYNO_release:-$(echo "${SYNO_kernel:-}" | sed -n 's#.*/\([0-9][0-9.]*-[0-9][0-9]*\)/[^/]*/linux-[^/]*$#\1#p')}
DSM_ENV=$(echo "$RELEASE" | cut -d- -f1 | cut -d. -f1,2)
if [ -z "$DSM_ENV" ] || ! git rev-parse --verify -q "origin/DSM$DSM_ENV" > /dev/null; then
  NEWEST=$(git branch -r | sed -n 's#^ *origin/DSM\(7\.[0-9][0-9]*\)$#\1#p' | sort -t. -k2,2n | tail -n 1)
  echo "No pkgscripts-ng branch for DSM ${DSM_ENV:-(unknown)}, using DSM$NEWEST instead"
  DSM_ENV=$NEWEST
fi
echo "Using pkgscripts-ng DSM$DSM_ENV"
git checkout "DSM$DSM_ENV"
./EnvDeploy -v "$DSM_ENV" -p "$PLATFORM"
cd ..

#------------------------------------------------------

# Size of file $1 in bytes, or 0 if it doesn't exist.
size_of() {
  if [ -f "$1" ]; then
    echo $(($(wc -c < "$1")))
  else
    echo 0
  fi
}

# Download $2 to $1 and check that the archive is whole. Synology's server
# sometimes resets the connection part way through, and curl's own --retry
# doesn't cover that, so try again here, resuming where the last try stopped.
# A try that got more of the file doesn't count against the limit: give up
# only after 5 tries in a row that got nothing.
fetch() {
  fetch_out=$1
  fetch_url=$2
  fetch_try=1
  rm -f "$fetch_out"
  while :; do
    fetch_had=$(size_of "$fetch_out")
    curl -fL --progress-bar -C - -o "$fetch_out" "$fetch_url"
    fetch_rc=$?
    if [ "$fetch_rc" -eq 0 ]; then
      xz -t "$fetch_out" && return 0
      echo "$fetch_out is incomplete or damaged"
      rm -f "$fetch_out"
    elif [ "$fetch_rc" -eq 22 ] || [ "$fetch_rc" -eq 33 ]; then
      # An HTTP error, or a server that can't resume: start over.
      rm -f "$fetch_out"
    elif [ "$(size_of "$fetch_out")" -gt "$fetch_had" ]; then
      echo "Connection dropped at $(size_of "$fetch_out") bytes, resuming..."
      fetch_try=1
      sleep 5
      continue
    fi
    if [ "$fetch_try" -ge 5 ]; then
      echo "Error: could not download $fetch_url after $fetch_try tries in a row with no progress"
      return 1
    fi
    echo "Try $fetch_try of 5 failed, trying again in $((fetch_try * 15)) s..."
    sleep $((fetch_try * 15))
    fetch_try=$((fetch_try + 1))
  done
}

echo
echo "Downloads..."
echo
#download toolkit
echo "Downloading toolchain for $PLATFORM"
toolchain_fn=$(basename "$SYNO_toolchain")
fetch "$toolchain_fn" "$SYNO_toolchain" || exit 1
toolchain_folder=$(tar -Jtf "${toolchain_fn}" | cut -d/ -f1 | uniq | head -n 1)
echo "Downloaded toolchain: $toolchain_fn"
echo "Archive top-level folder name: $toolchain_folder"

#download kernel
echo "Downloading kernel source for $PLATFORM"
kernel_fn=$(basename "$SYNO_kernel")
fetch "$kernel_fn" "$SYNO_kernel" || exit 1
kernel_folder=$(tar -Jtf "${kernel_fn}" | cut -d/ -f1 | uniq | head -n 1)
echo "Downloaded kernel source: $kernel_fn"
echo "Archive top-level-folder name: $kernel_folder"


#------------------------------------------------------

echo
echo "Installs..."
echo
# install toolchain
tar -Jxvf ./${toolchain_fn} -C /usr/local/ || exit 1

# install kernel
tar -Jxvf ./${kernel_fn} -C /usr/local/$toolchain_folder/ || exit 1

#------------------------------------------------------

echo
echo "Configure Build..."
echo

# copy the kernel config for the platform
echo "Moving $PLATFORM config to .config"

if [ "$SYNO_VERSION" = "5" ]; then
	echo "copying config for Kernel v5.x..."
	cd /usr/local/$toolchain_folder/$kernel_folder || exit 1
	cp synology/synoconfigs/$PLATFORM .config || exit 1
else
	echo "copying config for Kernel v4 or below..."
	cd /usr/local/$toolchain_folder/$kernel_folder || exit 1
	cp synoconfigs/$PLATFORM .config || exit 1
fi

if [ "$SYNO_VERSION" = "3" ]; then
    echo "Using Synology cross toolchain for Linux 3.x"

    export CROSS_COMPILE="$SYNO_CROSS_COMPILE"
    export ARCH="$SYNO_ARCH"

    # Ensure kernel uses cross compiler
    export CC="${CROSS_COMPILE}gcc"

    # No -fno-plt: it turns every call into a GOT relocation (R_X86_64_GOTPCRELX), which
    # Linux 3.10 can't load. The PLT32 relocations gcc 12 emits instead are rewritten as
    # PC32 by fix_relocs.py after the build.
    export KCFLAGS="-fno-pic -fno-pie -mcmodel=kernel -mno-red-zone -fno-stack-protector"
    export HOSTCFLAGS="-fno-pie"

    sed -i 's/CONFIG_RETPOLINE=y/CONFIG_RETPOLINE=n/' .config || true
fi


echo "Modifying Makefile"
#replace values in Makefile
echo " version: $SYNO_VERSION"
sed -i "s/^VERSION.*/VERSION = $SYNO_VERSION/" Makefile
echo " patchlevel: $SYNO_PATCHLEVEL"
sed -i "s/^PATCHLEVEL.*/PATCHLEVEL = $SYNO_PATCHLEVEL/" Makefile
echo " sublevel: $SYNO_SUBLEVEL"
sed -i "s/^SUBLEVEL.*/SUBLEVEL = $SYNO_SUBLEVEL/" Makefile
echo " EXTRAVERSION: $SYNO_EXTRAVERSION"
sed -i "s/^EXTRAVERSION.*/EXTRAVERSION = $SYNO_EXTRAVERSION/" Makefile
echo " ARCH : $SYNO_ARCH"
sed -i "s/^ARCH.*/ARCH := $SYNO_ARCH/" Makefile
echo " CROSS_COMPILE: $SYNO_CROSS_COMPILE"
escaped_cc=$(printf '%s\n' "$SYNO_CROSS_COMPILE" | sed 's/[\/&]/\\&/g')
sed -i "s/^CROSS_COMPILE.*/CROSS_COMPILE := $escaped_cc/" Makefile

#------------------------------------------------------

echo
echo "Modifying module config"
echo
jq -r 'to_entries[] | "\(.key) \(.value)"' "/synology-toolkit/config_modification.json" | while read -r key value; do

    echo "Modifying $key..."

    # Uncomment or replace if it's in the file already, commented or not
    sed -i "s|[# ].*$key.*|$value|" .config


    # If the setting is not found at all, append it to the file
    if ! grep -q "^$key=" .config; then
        echo "$value" >> .config
    fi
done

#------------------------------------------------------
echo
echo "Running make oldconfig..."
echo

echo "Compiler:"
"${CROSS_COMPILE}gcc" --version || exit 1

yes "" | make oldconfig

#------------------------------------------------------

#------------------------------------------------------
echo
echo "Applying any patching..."
echo

/synology-toolkit/apply_patches.sh

#------------------------------------------------------

echo
echo "Compiling modules..."
echo

make prepare
make modules_prepare
# do not fully compile; generate Module.symvers
# make modules -j$(nproc) KBUILD_MODPOST_NOFINAL=1

# compile the modules needed.
make -j$(nproc) M=net/ipv4/netfilter modules
make -j$(nproc) M=net/ipv6/netfilter modules
# overlayfs joined Linux in 3.18; Synology's 3.10 kernels don't have it (they ship aufs instead).
if [ -d fs/overlayfs ]; then
  make -j$(nproc) M=fs/overlayfs modules
else
  echo "Skipping overlay.ko: this kernel has no fs/overlayfs"
fi

#------------------------------------------------------

FINAL_FOLDER="/compiled_modules/$SYNO_VERSION.$SYNO_PATCHLEVEL.$SYNO_SUBLEVEL$SYNO_EXTRAVERSION/$PLATFORM"
MODULES="net/ipv4/netfilter/iptable_raw.ko net/ipv6/netfilter/ip6table_raw.ko"
if [ -d fs/overlayfs ]; then
  MODULES="$MODULES fs/overlayfs/overlay.ko"
fi

# A failed make doesn't stop this script, so check that every module was built before copying any.
# Otherwise older modules already in the output folder would pass for this build's.
for module in $MODULES; do
  if [ ! -f "$module" ]; then
    echo "Error: ${module##*/} was not built. Look for the first error from make above."
    echo "No modules were copied. Any already in $FINAL_FOLDER are from an earlier build."
    exit 1
  fi
done

mkdir -p $FINAL_FOLDER
for module in $MODULES; do
  cp "$module" $FINAL_FOLDER/ || exit 1
done

# Linux 3.10's module loader predates R_X86_64_PLT32.
if [ "$SYNO_VERSION" = "3" ]; then
  python3 /synology-toolkit/fix_relocs.py $FINAL_FOLDER/*.ko || exit 1
fi

echo "Finished; Copied modules to $FINAL_FOLDER/"
exit 0
