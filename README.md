# Nardeboon

[Nardeboon](https://nardeboon.io) is a mesh VPN: it puts your computers, servers and phones on one private network, wherever they are, and keeps them reaching each other directly whenever the network allows it.

This repository holds Nardeboon's releases: the installers for Linux, Windows, macOS and Android, the same as on [nardeboon.io/download](https://nardeboon.io/download), for wherever nardeboon.io can't be reached. Nardeboon's source isn't public.

## Install

**Linux** (Debian, Ubuntu, Fedora, RHEL and their relatives, amd64 and arm64):

```sh
curl -fsSL https://nardeboon.io/install.sh | sh
```

If nardeboon.io can't be reached from your network, the same installer from here:

```sh
curl -fsSL https://raw.githubusercontent.com/nardeboonio/nardeboon/main/install.sh | sh
```

It uses Nardeboon's package repository when it can reach it, and this repository's [latest release](https://github.com/nardeboonio/nardeboon/releases/latest) when it can't. `NARDEBOON_CHANNEL=beta` before `sh` takes the latest beta.

**Windows, macOS and Android**: the `.msi`, `.pkg` and `.apk` of the [latest release](https://github.com/nardeboonio/nardeboon/releases/latest).

Once installed, Nardeboon updates itself, and installs only what Nardeboon signed. The docs are at [nardeboon.io/docs](https://nardeboon.io/docs).

## Check a download

Every release has `SHA256SUMS`, the list of its files' hashes, and `SHA256SUMS.asc`, its signature by Nardeboon's key, [nardeboon.asc](nardeboon.asc). The installer checks both before it installs anything. By hand:

```sh
gpg --import nardeboon.asc
gpg --verify SHA256SUMS.asc SHA256SUMS
sha256sum --check --ignore-missing SHA256SUMS
```

---

## نردبون

نردبون کامپیوترها، سرورها و گوشی‌هایتان را، هر جا که باشند، در یک شبکه‌ی خصوصی کنار هم می‌گذارد و تا جایی که شبکه اجازه بدهد، آن‌ها را مستقیم به هم وصل می‌کند.

این مخزن نسخه‌های منتشرشده‌ی نردبون را نگه می‌دارد: فایل‌های نصب برای لینوکس، ویندوز، macOS و اندروید، همان‌هایی که در [nardeboon.io/download](https://nardeboon.io/download) هست، برای جاهایی که nardeboon.io باز نمی‌شود. کد نردبون عمومی نیست.

**نصب روی لینوکس**، اگر nardeboon.io از شبکه‌تان باز نمی‌شود:

```sh
curl -fsSL https://raw.githubusercontent.com/nardeboonio/nardeboon/main/install.sh | sh
```

این اسکریپت اگر به مخزن بسته‌های نردبون برسد از آن نصب می‌کند، و اگر نرسد از [آخرین نسخه‌ی](https://github.com/nardeboonio/nardeboon/releases/latest) همین‌جا. برای نسخه‌ی بتا، قبل از `sh` بنویسید `NARDEBOON_CHANNEL=beta`.

**ویندوز، macOS و اندروید**: فایل‌های `.msi`، `.pkg` و `.apk` در [آخرین نسخه](https://github.com/nardeboonio/nardeboon/releases/latest).

هر نسخه فایل `SHA256SUMS` دارد (فهرست hash فایل‌ها) و `SHA256SUMS.asc` (امضای آن با کلید نردبون، [nardeboon.asc](nardeboon.asc)). اسکریپت نصب پیش از نصب هر دو را چک می‌کند. نردبون بعد از نصب خودش را به‌روز می‌کند و فقط چیزی را نصب می‌کند که نردبون امضا کرده باشد.
