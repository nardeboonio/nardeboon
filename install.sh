#!/bin/sh
# Install Nardeboon on Linux (D-101): adds Nardeboon's package repository,
# signed with Nardeboon's key, and installs the package from it, so updates
# come with the system's own (apt, dnf).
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
	if [ "${NARDEBOON_FROM:-}" = github ] || [ "${NARDEBOON_CHANNEL:-}" = beta ] || ! reachable; then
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

fetch() {
	if command -v curl >/dev/null 2>&1; then
		curl -fsSL --connect-timeout 20 "$1"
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
	elif command -v wget >/dev/null 2>&1; then
		wget -q -O /dev/null --timeout 15 --tries 1 "$PKGS/nardeboon.asc" 2>/dev/null
	else
		fail "this needs curl or wget."
	fi
}

# install_github installs the package of Nardeboon's latest release on GitHub
# (D-402), for where pkgs can't be reached: the release's SHA256SUMS is
# checked against Nardeboon's key, written here, and the package against
# SHA256SUMS; nothing is installed unless both hold.
install_github() {
	say "pkgs.nardeboon.io can't be reached from here: installing from Nardeboon's releases on GitHub..."
	command -v sha256sum >/dev/null 2>&1 || fail "this needs sha256sum (coreutils)."
	command -v base64 >/dev/null 2>&1 || fail "this needs base64 (coreutils)."
	# The newest release for the channel by its version, not by where GitHub
	# lists it: a stable is vX.Y.Z, a beta vX.Y.Z-beta.N, older than vX.Y.Z.
	case "${NARDEBOON_CHANNEL:-stable}" in
	beta) want='^v[0-9]+\.[0-9]+\.[0-9]+(-beta\.[0-9]+)?$' ;;
	*) want='^v[0-9]+\.[0-9]+\.[0-9]+$' ;;
	esac
	tag=$(fetch "$GITHUB_API/releases?per_page=30" | tr ',' '\n' |
		sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | grep -E "$want" |
		sed 's/^v\([0-9]*\)\.\([0-9]*\)\.\([0-9]*\)$/\1 \2 \3 1 0 &/; s/^v\([0-9]*\)\.\([0-9]*\)\.\([0-9]*\)-beta\.\([0-9]*\)$/\1 \2 \3 0 \4 &/' |
		sort -k1,1n -k2,2n -k3,3n -k4,4n -k5,5n | tail -n 1 | cut -d' ' -f6)
	[ -n "$tag" ] || fail "can't find Nardeboon's latest release on GitHub ($GITHUB/releases)."
	dir=$(mktemp -d)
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
	case "$family:$(uname -m)" in
	apt:x86_64 | apt:amd64) pattern='_amd64\.deb' ;;
	apt:aarch64 | apt:arm64) pattern='_arm64\.deb' ;;
	rpm:x86_64 | rpm:amd64) pattern='\.x86_64\.rpm' ;;
	*) pattern='\.aarch64\.rpm' ;;
	esac
	line=$(grep -E "^[0-9a-f]{64}  nardeboon[-_][^ /]*$pattern\$" "$dir/SHA256SUMS" | head -n 1)
	[ -n "$line" ] || fail "$tag on GitHub has no package for this system."
	package=${line##* }
	say "Downloading $package..."
	fetch "$GITHUB/releases/download/$tag/$package" >"$dir/$package" || fail "can't download $package from GitHub."
	(cd "$dir" && printf '%s\n' "$line" | sha256sum -c - >/dev/null 2>&1) ||
		fail "$package isn't the one Nardeboon signed: nothing was installed."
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
		# On the beta channel, the node updates to each beta, and to a stable
		# once one is newer. The package has started the service; it answers
		# within a few seconds.
		tries=0
		until $SUDO nardeboon update channel beta >/dev/null 2>&1; do
			tries=$((tries + 1))
			if [ "$tries" -ge 10 ]; then
				say "To keep it on the beta channel once the service runs: sudo nardeboon update channel beta"
				break
			fi
			sleep 1
		done
	fi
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
