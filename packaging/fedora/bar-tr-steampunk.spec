%define mvp_version 0.1.0-mvp

Name:           bar-tr-steampunk
Version:        0.1.0
Release:        1%{?dist}
Summary:        BAR-TR-Steampunk (Turkce Steampunk Beyond All Reason topluluk catali)

License:        GPL-2.0-or-later
URL:            https://gitmuhammedalbayrak.github.io/Beyond-All-Reason/
Source0:        %{name}-%{mvp_version}.tar.gz

BuildArch:      noarch
Requires:       bash
Requires:       python3
Requires:       unzip

%description
BAR-TR-Steampunk, Beyond All Reason (BAR) tabanli, Turkce yerellestirmeli,
canli dil degisimi (tr <-> en) ve opsiyonel Steampunk renk paleti sunan
acik kaynakli bir topluluk catalidir.

Bu paket oyun motorunu (Recoil Engine) icermez; uyumlu Recoil/Spring
calistirilabilir dosyasinin ayrica kurulmasi gerekir.

%prep
%autosetup -n %{name}-%{mvp_version}

%build
# Veri paketi (noarch) oldugu icin derleme adimi gerekmez.

%install
rm -rf %{buildroot}

install -d -m 0755 %{buildroot}%{_datadir}/%{name}
install -d -m 0755 %{buildroot}%{_datadir}/%{name}/multiplayer
install -d -m 0755 %{buildroot}%{_bindir}
install -d -m 0755 %{buildroot}%{_datadir}/applications

install -m 0644 %{name}-%{mvp_version}.sdz %{buildroot}%{_datadir}/%{name}/%{name}-%{mvp_version}.sdz
install -m 0755 packaging/fedora/install-fedora.sh %{buildroot}%{_datadir}/%{name}/install-fedora.sh

if [ -d multiplayer ]; then
    cp -a multiplayer/. %{buildroot}%{_datadir}/%{name}/multiplayer/
fi
if [ -f scripts/host_match.sh ]; then
    install -m 0755 scripts/host_match.sh %{buildroot}%{_datadir}/%{name}/multiplayer/host_match.sh
fi
if [ -f scripts/host_match.ps1 ]; then
    install -m 0644 scripts/host_match.ps1 %{buildroot}%{_datadir}/%{name}/multiplayer/host_match.ps1
fi

cat > %{buildroot}%{_bindir}/bar-tr-steampunk-host <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
LAUNCHER="/usr/share/bar-tr-steampunk/multiplayer/host_match.sh"
if [ -f "${LAUNCHER}" ]; then
    exec bash "${LAUNCHER}" "$@"
fi
echo "BAR-TR-Steampunk: host_match.sh bulunamadi: ${LAUNCHER}" >&2
exit 1
EOF
chmod 0755 %{buildroot}%{_bindir}/bar-tr-steampunk-host

cat > %{buildroot}%{_datadir}/applications/%{name}.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=BAR-TR-Steampunk
GenericName=Gercek Zamanli Strateji (Turkce Steampunk)
Comment=Beyond All Reason tabanli Turkce Steampunk topluluk catali
Exec=/usr/bin/bar-tr-steampunk-host
Terminal=true
Categories=Game;StrategyGame;
EOF

%files
%license LICENSE.md
%doc THIRD_PARTY_NOTICES.md CHANGELOG.md
%{_datadir}/%{name}/
%{_bindir}/bar-tr-steampunk-host
%{_datadir}/applications/%{name}.desktop

%changelog
* Fri Jan 02 2027 BAR-TR-Steampunk Contributors - 0.1.0-1
- Ilk MVP RPM spec iskeleti (0.1.0-mvp)
