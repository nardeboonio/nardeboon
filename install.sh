#!/bin/sh
# Install Nardeboon on Linux (D-101): adds Nardeboon's package repository,
# signed with Nardeboon's key, and installs the package from it, so updates
# come with the system's own (apt, dnf). On an OpenWrt router it installs the
# package for the router's processor, which updates itself (D-406).
#
#   curl -fsSL https://nardeboon.io/install.sh | sh
#   curl -fsSL https://raw.githubusercontent.com/nardeboonio/nardeboon/main/install.sh | sh
#
# Debian, Ubuntu and their relatives use the apt repository; Fedora, RHEL and
# theirs the rpm one. Everything is fetched over HTTPS from pkgs.nardeboon.io.
# Where pkgs can't be reached, as on networks that cut it by name, the
# package comes from Nardeboon's latest release on GitHub instead (D-402),
# checked against the release's SHA256SUMS, which Nardeboon's key, written
# below, must have signed; the node then updates itself (D-090).
# NARDEBOON_CHANNEL=beta takes the latest beta, from there too, since apt and
# dnf have only the stable, and keeps the node on the beta channel;
# NARDEBOON_FROM=github goes there at once.
set -eu

PKGS=https://pkgs.nardeboon.io
GITHUB=https://github.com/nardeboonio/nardeboon
GITHUB_API=https://api.github.com/repos/nardeboonio/nardeboon

say() { printf '%s\n' "$*"; }
fail() {
	printf 'nardeboon install: %s\n' "$*" >&2
	exit 1
}

# The whole script is read before anything runs, so a download cut short
# can't run half of it.
main() {
	if [ "$(uname -s)" != Linux ]; then
		fail "this installs the Linux client; other systems come later."
	fi
	if [ -r /etc/openwrt_release ]; then
		install_openwrt
		say ""
		say "Nardeboon is installed. To join your network:"
		say ""
		say "  nardeboon up"
		say ""
		return
	fi
	case "$(uname -m)" in
	x86_64 | amd64 | aarch64 | arm64) ;;
	*) fail "$(uname -m) isn't supported: Nardeboon runs on amd64 and arm64." ;;
	esac

	SUDO=
	if [ "$(id -u)" != 0 ]; then
		command -v sudo >/dev/null 2>&1 || fail "run this as root, or install sudo."
		SUDO=sudo
	fi

	[ -r /etc/os-release ] || fail "can't tell which Linux this is (no /etc/os-release)."
	# shellcheck disable=SC1091
	. /etc/os-release
	family=
	for id in ${ID:-} ${ID_LIKE:-}; do
		case "$id" in
		debian | ubuntu) family=apt; break ;;
		fedora | rhel | centos) family=rpm; break ;;
		esac
	done

	if [ -z "$family" ]; then
		fail "${PRETTY_NAME:-this system} isn't one the installer knows. The packages are at $PKGS and $GITHUB/releases: see https://nardeboon.io/docs/install/linux."
	fi
	[ "$family" != apt ] || takes_ours
	if [ "${NARDEBOON_FROM:-}" = github ] || [ "${NARDEBOON_CHANNEL:-}" = beta ]; then
		install_github
	elif ! reachable; then
		say "pkgs.nardeboon.io can't be reached from here."
		install_github
	else
		case "$family" in
		apt) install_apt ;;
		rpm) install_rpm ;;
		esac
	fi

	say ""
	say "Nardeboon is installed. To join your network:"
	say ""
	say "  sudo nardeboon up"
	say ""
}

# takes_ours stops where apt wouldn't take Nardeboon's package, before
# anything is changed: on a 32-bit system whose kernel is a 64-bit one, so
# that uname names a processor it runs on, as with the 32-bit Raspberry Pi OS
# up to bullseye. apt says only that it can't find the package there. With the
# 64-bit architecture let in, as later ones have it, it installs and runs.
takes_ours() {
	case "$(uname -m)" in
	x86_64 | amd64) ours=amd64 ;;
	*) ours=arm64 ;;
	esac
	system=$(dpkg --print-architecture 2>/dev/null) || return 0
	for arch in $system $(dpkg --print-foreign-architectures 2>/dev/null); do
		[ "$arch" != "$ours" ] || return 0
	done
	fail "this system is a 32-bit one ($system) with a 64-bit kernel, and Nardeboon's packages are 64-bit. Let it take them too, then run this again: ${SUDO:+sudo }dpkg --add-architecture $ours"
}

fetch() {
	if command -v curl >/dev/null 2>&1; then
		curl -fsSL --connect-timeout 20 "$1"
	elif command -v uclient-fetch >/dev/null 2>&1; then
		uclient-fetch -q -T 30 -O - "$1" # OpenWrt's wget, which has no --tries
	elif command -v wget >/dev/null 2>&1; then
		wget -qO- --timeout 30 --tries 3 "$1"
	else
		fail "this needs curl or wget."
	fi
}

# reachable says whether pkgs answers from here, within half a minute: a
# network that cuts it by name resets the connection, or never answers.
reachable() {
	if command -v curl >/dev/null 2>&1; then
		curl -fsS --connect-timeout 15 --max-time 30 -o /dev/null "$PKGS/nardeboon.asc" 2>/dev/null
	elif command -v uclient-fetch >/dev/null 2>&1; then
		uclient-fetch -q -T 15 -O /dev/null "$PKGS/nardeboon.asc" 2>/dev/null
	elif command -v wget >/dev/null 2>&1; then
		wget -q -O /dev/null --timeout 15 --tries 1 "$PKGS/nardeboon.asc" 2>/dev/null
	else
		fail "this needs curl or wget."
	fi
}

# install_github installs the package of Nardeboon's latest release on GitHub
# (D-402), for where pkgs can't be reached, checked as github_package says.
install_github() {
	say "Installing from Nardeboon's releases on GitHub..."
	dir=$(mktemp -d)
	case "$family:$(uname -m)" in
	apt:x86_64 | apt:amd64) pattern='_amd64\.deb' ;;
	apt:aarch64 | apt:arm64) pattern='_arm64\.deb' ;;
	rpm:x86_64 | rpm:amd64) pattern='\.x86_64\.rpm' ;;
	*) pattern='\.aarch64\.rpm' ;;
	esac
	github_package "$pattern"
	say "Installing nardeboon $tag..."
	if [ "$family" = apt ]; then
		$SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$dir/$package" >/dev/null
	elif command -v dnf >/dev/null 2>&1; then
		$SUDO dnf install -y -q "$dir/$package"
	else
		$SUDO yum install -y -q "$dir/$package"
	fi
	rm -rf "$dir"
	if [ "${NARDEBOON_CHANNEL:-}" = beta ]; then
		keep_beta
	fi
}

# github_package downloads into $dir the package of Nardeboon's latest
# release on GitHub (D-402) whose name ends as a pattern says: the release's
# SHA256SUMS is checked against Nardeboon's key, written here, and the
# package against SHA256SUMS; it fails, and nothing is installed, unless both
# hold. It sets tag, version and package.
github_package() {
	if [ "$family" = openwrt ]; then
		openwrt_tools
	fi
	command -v curl >/dev/null 2>&1 || command -v uclient-fetch >/dev/null 2>&1 ||
		command -v wget >/dev/null 2>&1 || fail "this needs curl or wget."
	command -v sha256sum >/dev/null 2>&1 || fail "this needs sha256sum (coreutils)."
	command -v base64 >/dev/null 2>&1 || fail "this needs base64 (coreutils)."
	# The newest release for the channel by its version, not by where GitHub
	# lists it: a stable is vX.Y.Z, a beta vX.Y.Z-beta.N, older than vX.Y.Z.
	case "${NARDEBOON_CHANNEL:-stable}" in
	beta) want='^v[0-9]+\.[0-9]+\.[0-9]+(-beta\.[0-9]+)?$' ;;
	*) want='^v[0-9]+\.[0-9]+\.[0-9]+$' ;;
	esac
	tag=$(api_tags | newest)
	[ -n "$tag" ] || tag=$(page_tags | newest)
	[ -n "$tag" ] || fail "can't find Nardeboon's latest release on GitHub ($GITHUB/releases)."
	version=${tag#v}
	for file in SHA256SUMS SHA256SUMS.asc; do
		fetch "$GITHUB/releases/download/$tag/$file" >"$dir/$file" || fail "can't download $file of $tag from GitHub."
	done
	printf '%s\n' "$NARDEBOON_KEY" | base64 -d >"$dir/nardeboon.gpg"
	if ! signed "$dir"; then
		# None to check it with: apt's or dnf's own, from the system's mirrors.
		if [ "$family" = apt ]; then
			$SUDO apt-get update -qq >/dev/null 2>&1 || true
			$SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq gpgv >/dev/null 2>&1 || true
		elif command -v dnf >/dev/null 2>&1; then
			$SUDO dnf install -y -q gnupg2 >/dev/null 2>&1 || true
		fi
		signed "$dir" || fail "$tag's SHA256SUMS on GitHub isn't signed by Nardeboon's key (or nothing here can check it: install gpgv): nothing was installed."
	fi
	line=$(grep -E "^[0-9a-f]{64}  nardeboon[-_][^ /]*$1\$" "$dir/SHA256SUMS" | head -n 1)
	[ -n "$line" ] || fail "$tag on GitHub has no package for this system."
	package=${line##* }
	say "Downloading $package..."
	fetch "$GITHUB/releases/download/$tag/$package" >"$dir/$package" || fail "can't download $package from GitHub."
	(cd "$dir" && printf '%s\n' "$line" | sha256sum -c - >/dev/null 2>&1) ||
		fail "$package isn't the one Nardeboon signed: nothing was installed."
}

# newest prints the newest of the releases it's given that $want lets through.
# Each is given a key that sorts as text (busybox's sort can't sort by
# numbered fields): its numbers six digits wide, a stable after its betas.
newest() {
	grep -E "$want" |
		awk -F'[v.-]' '{ printf "%06d%06d%06d%d%06d %s\n", $2, $3, $4, ($5 == "" ? 1 : 0), $6, $0 }' |
		sort | tail -n 1 | cut -d' ' -f2
}

# api_tags lists Nardeboon's releases as GitHub's API has them. It answers an
# address 60 times an hour, and all behind a carrier's NAT share theirs.
api_tags() {
	fetch "$GITHUB_API/releases?per_page=30" 2>/dev/null | tr ',' '\n' |
		sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p'
}

# page_tags lists them as GitHub's own pages have them, which aren't counted
# like that: the feed of the last ten, and the page of the latest stable.
page_tags() {
	{
		fetch "$GITHUB/releases.atom" || true
		fetch "$GITHUB/releases/latest" || true
	} 2>/dev/null | tr '"' '\n' | sed -n 's|.*/nardeboonio/nardeboon/releases/tag/\(v[0-9][0-9a-z.-]*\)$|\1|p'
}

# keep_beta keeps the node on the beta channel, where it updates to each
# beta, and to a stable once one is newer. The package has started the
# service; it answers within a few seconds.
keep_beta() {
	tries=0
	until $SUDO nardeboon update channel beta >/dev/null 2>&1; do
		tries=$((tries + 1))
		if [ "$tries" -ge 10 ]; then
			say "To keep it on the beta channel once the service runs: ${SUDO:+sudo }nardeboon update channel beta"
			break
		fi
		sleep 1
	done
}

# install_openwrt installs Nardeboon on an OpenWrt router (D-406): the
# package for its processor, apk on OpenWrt 25.12 and later, ipk before,
# from pkgs or, where that can't be reached, from the latest release on
# GitHub, checked as github_package says. What it depends on (kmod-tun)
# comes from the router's own repositories. The node then updates itself.
install_openwrt() {
	[ "$(id -u)" = 0 ] || fail "run this as root."
	family=openwrt SUDO=
	# shellcheck disable=SC1091
	. /etc/openwrt_release
	case "${DISTRIB_ARCH:-}" in
	aarch64_*) cpu=arm64 ;;
	x86_64) cpu=amd64 ;;
	# ARMv7 (D-431): the build with the floating-point unit GOARM=7 takes
	# where OpenWrt's name says its programs use one (arm_cortex-a7_neon-vfpv4,
	# arm_cortex-a9_vfpv3-d16…); a bare name (arm_cortex-a9, arm_cortex-a7)
	# is a target whose kernel OpenWrt builds without it, where that build
	# can't start: the one that does floating point in software.
	arm_cortex-a*_*) cpu=armv7 ;;
	arm_cortex-a*) cpu=armv7-softfloat ;;
	mipsel_*) cpu=mipsle ;;
	mips_*) cpu=mips ;;
	*) fail "OpenWrt on ${DISTRIB_ARCH:-this processor} isn't supported yet: Nardeboon runs on routers with ARM64, ARMv7, x86-64 or 32-bit MIPS processors." ;;
	esac
	format=ipk
	if command -v apk >/dev/null 2>&1; then
		format=apk
	fi
	say "Updating the router's package lists..."
	if [ "$format" = apk ]; then
		apk update -q >/dev/null 2>&1 || true
	else
		opkg update >/dev/null 2>&1 || true
	fi
	dir=$(mktemp -d)
	if [ "${NARDEBOON_FROM:-}" != github ] && reachable; then
		version=$(fetch "$PKGS/releases/${NARDEBOON_CHANNEL:-stable}.json" | release_version)
		[ -n "$version" ] || fail "can't tell which release is the latest on $PKGS."
		package=nardeboon_${version}_openwrt-$cpu.$format
		say "Downloading $package..."
		fetch "$PKGS/releases/$package" >"$dir/$package" || fail "can't download $package from $PKGS."
	else
		[ "${NARDEBOON_FROM:-}" = github ] || say "pkgs.nardeboon.io can't be reached from here."
		say "Installing from Nardeboon's releases on GitHub..."
		github_package "_openwrt-$cpu\\.$format"
	fi
	say "Installing nardeboon $version..."
	# Not signed with a key the router trusts: it came over HTTPS, or was
	# checked against Nardeboon's signature.
	if [ "$format" = apk ]; then
		apk add -q --allow-untrusted "$dir/$package" >/dev/null || fail "apk couldn't install $package."
	else
		opkg install "$dir/$package" >/dev/null || fail "opkg couldn't install $package."
	fi
	rm -rf "$dir"
	if [ "${NARDEBOON_CHANNEL:-}" = beta ]; then
		keep_beta
	fi
}

# openwrt_tools installs from the router's own repositories what checks
# GitHub's files, where OpenWrt has none: base64, and gpgv.
openwrt_tools() {
	missing=
	command -v base64 >/dev/null 2>&1 || missing="$missing coreutils-base64"
	command -v sqv >/dev/null 2>&1 || command -v gpgv >/dev/null 2>&1 || command -v gpg >/dev/null 2>&1 ||
		missing="$missing gpgv"
	[ -n "$missing" ] || return 0
	say "Installing what checks the release's signature:$missing..."
	# shellcheck disable=SC2086 # a package a word
	if [ "$format" = apk ]; then
		apk add -q $missing >/dev/null 2>&1 || true
	else
		opkg install $missing >/dev/null 2>&1 || true
	fi
}

# release_version prints the version of the release a release file on pkgs
# describes (stable.json, beta.json): its release is in base64, which
# OpenWrt has no command for, and begins {"version":"…", which this decodes.
release_version() {
	sed -n 's/.*"release": *"\([A-Za-z0-9+/]*\).*/\1/p' | cut -c1-64 | awk '
	BEGIN { b64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/" }
	{
		out = ""; bits = 0; n = 0
		for (i = 1; i <= length($0); i++) {
			bits = bits * 64 + index(b64, substr($0, i, 1)) - 1; n += 6
			if (n >= 8) { n -= 8; c = int(bits / 2 ^ n); bits -= c * 2 ^ n; out = out sprintf("%c", c) }
		}
		print out
	}' | sed -n 's/^{"version":"\([^",]*\)".*/\1/p'
}

# signed says whether SHA256SUMS in a directory is as Nardeboon's key signed
# it, by whichever checker the system has: sqv (apt's own from Debian 13),
# gpgv, or gpg.
signed() {
	if command -v sqv >/dev/null 2>&1; then
		sqv --keyring "$1/nardeboon.gpg" "$1/SHA256SUMS.asc" "$1/SHA256SUMS" >/dev/null 2>&1
	elif command -v gpgv >/dev/null 2>&1; then
		gpgv --keyring "$1/nardeboon.gpg" "$1/SHA256SUMS.asc" "$1/SHA256SUMS" >/dev/null 2>&1
	elif command -v gpg >/dev/null 2>&1; then
		GNUPGHOME=$1 gpg --batch --quiet --no-default-keyring --keyring "$1/nardeboon.gpg" \
			--verify "$1/SHA256SUMS.asc" "$1/SHA256SUMS" >/dev/null 2>&1
	else
		return 1
	fi
}

install_apt() {
	say "Adding Nardeboon's apt repository..."
	# apt checks the repository's certificate, and needs the CA list to.
	if [ ! -e /etc/ssl/certs/ca-certificates.crt ]; then
		$SUDO apt-get update -qq
		$SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq ca-certificates >/dev/null
	fi
	key=$(mktemp)
	fetch "$PKGS/nardeboon.gpg" >"$key" || fail "can't download the repository key from $PKGS."
	$SUDO install -d -m 0755 /usr/share/keyrings
	$SUDO install -m 0644 "$key" /usr/share/keyrings/nardeboon.gpg
	rm -f "$key"
	echo "deb [signed-by=/usr/share/keyrings/nardeboon.gpg] $PKGS/deb stable main" |
		$SUDO tee /etc/apt/sources.list.d/nardeboon.list >/dev/null
	say "Installing nardeboon..."
	# Another repository this network can't reach mustn't stop this one: ours
	# has to work, the rest is only for what the package depends on.
	$SUDO apt-get update -qq || true
	$SUDO apt-get update -qq -o Dir::Etc::sourcelist=/etc/apt/sources.list.d/nardeboon.list \
		-o Dir::Etc::sourceparts=- -o APT::Get::List-Cleanup=0
	$SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq nardeboon >/dev/null
}

install_rpm() {
	if command -v dnf >/dev/null 2>&1; then
		manager=dnf
	elif command -v yum >/dev/null 2>&1; then
		manager=yum
	else
		fail "this needs dnf or yum."
	fi
	say "Adding Nardeboon's rpm repository..."
	repo=$(mktemp)
	fetch "$PKGS/rpm/nardeboon.repo" >"$repo" || fail "can't download the repository file from $PKGS."
	$SUDO install -m 0644 "$repo" /etc/yum.repos.d/nardeboon.repo
	rm -f "$repo"
	say "Installing nardeboon..."
	# The first install asks to trust the repository's key; -y says yes to the
	# one the repository file names, which came over HTTPS from pkgs.
	$SUDO "$manager" install -y -q nardeboon
}

# NARDEBOON_KEY is Nardeboon's repository key, as /usr/share/keyrings/
# nardeboon.gpg has it (pkgs: nardeboon.gpg), in base64.
NARDEBOON_KEY='
mQINBGrYiIsBEADQXSCsMIMthPNQyqzgydXuLlIpbeS3cw7nC7XLegBXEewPA837JGoeVje7P8j2
rPQC9g8lmSgKzLlXZGEHlps9rJKxrNwxrQEeXZLTM59/O3NMpWBI7jaTsehNTAAC/g7i74fqaxAx
9VooLm/uM49nddI2cpqh9i5tUlsvzGr6ajc4W8lt2f/v1yriW/uzbPTZy3R8NeE2LIEXccdjUhxl
2C6a4933U5UTVUurtQSsTyZ/yogo2FAuAiKHo2/INE8AmFnOEy1DvULgCzLqPN+GWocakAfR0CzM
h5Yj/KjEfUlRRnd704o1eQ9ju7nuel+z14zDiG0bh4g46yP/VzGcHFBisprARIbBcqsDQzl/oR0Y
pjn0/+mpMnaO7WZtA0uCqviKa8hXdcLm7IjdOnk4S2UaxFQwJbU0+SKOfOhZ20x4auiMG3UJ39I3
7yffb9hSfBOUnQQd++Fc2HC0ZmDerqI2Uak7ZV9hGM1RSsDM/xPDJgDEfwXHunrFtciQcL/SWpMD
WS+hfy0QgiAq7VA+W1pKMlgSdd4WkGmVCKEaNF7UEKWLH3mcPOCSlNouUhgCCvHJBKxkWjfWSsw1
KkbEV5ELh2yFII9A6LQZ8TzTHyPuRHBNN9yUb261EtyJxymCaZdebh0EzQ+Ry9+/GcrDigzOZeNa
1tO+ZD4vVSb+xQARAQABtCpOYXJkZWJvb24gUGFja2FnZXMgPHBhY2thZ2VzQG5hcmRlYm9vbi5p
bz6JAk4EEwEKADgWIQR1K7Q/nkDAFOYWSnMKZRLYHQRDrwUCatiIiwIbAwULCQgHAgYVCgkICwIE
FgIDAQIeAQIXgAAKCRAKZRLYHQRDr+8BD/9GAP83VmOz8hSqfrwER+DxpG52cXuz1s2hT1SvkAOv
vrTnDCFehI3JjBdrZ/5H8tZ15rnhS8Gwhyf2YT+5XDy0S2h4PLXq21TPdSr1IVGWxiTMWKiXZErS
53j+yG4XgQmwPxsjYS/cq8ZAPBa4NzCfbuO7IMlRb/yaoo2O7iQM6bGn+zJJDowlqWACIriMOEj/
T1dXnC2lKumXAldb2/dG25Zr6cZIlD4duI0rZNVrr8BLdP2mfVVxYo9OGGhg4Pl/EOaXQpjZ6YMz
xJLNROebO6GFQ9i7PF1ZmzLEH0rAH5Z0sNX0Ou/7ClRiRX1WdEz/7HpYrYEl9mbcoXLMnoJZPRPf
Cw+/gl0wtApBfWV0s3NXkKXR+uwAQA/VeshR462/qCHEErkmCK9MMc6YBxm+F835dZQjyO3dYZ3V
B5rAOiDC+zRkPgBb2AKXObwiV6QtSHVsu3c2ef5BDaIttC4Vq6OqVvb7a8RXBZ53AjlpfJWJYlvm
2sOjrp7a+C8S81c0RP5gsPXRpW3/BtcfxpAAfoG1UhSrPrDkFAlp1DSc3r0BwxSmDu3FHrB7jGBw
YozcxcUXeiHsqxtV4xLkoaZTD5mJuIK1/UuPZCOasEdh+Vd8xrHMe8OgvWAXtK5KuJBduw5zsykX
3z/W1m03KsR1QYNeAo0p5Av8oxPNIuaduw=='

main "$@"
